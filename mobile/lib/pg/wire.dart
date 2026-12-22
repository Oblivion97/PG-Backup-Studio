/// A small PostgreSQL client (protocol 3.0) in plain Dart, so the app needs no C library on Android or iOS.
///
/// Every statement goes through the extended protocol: the server then accepts exactly one statement per
/// call, whatever the text contains, and the row limit is applied by the server. Values are PostgreSQL's own
/// text output, as in psql.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'scram.dart';

enum SslMode {
  disable('disable', 'Off'),
  prefer('prefer', 'If the server has it'),
  require('require', 'Always'),
  verifyFull('verify-full', 'Always, and check the certificate');

  const SslMode(this.code, this.label);
  final String code, label;

  static SslMode parse(String? s) => switch (s) {
    'disable' => disable,
    'require' => require,
    'verify-ca' || 'verify-full' => verifyFull,
    _ => prefer,
  };
}

class PgConfig {
  const PgConfig({required this.host, this.port = 5432, required this.user, this.password, required this.database, this.ssl = SslMode.prefer, this.timeout = const Duration(seconds: 12)});

  final String host, user, database;
  final int port;
  final String? password;
  final SslMode ssl;
  final Duration timeout;

  PgConfig withDatabase(String name) => PgConfig(host: host, port: port, user: user, password: password, database: name, ssl: ssl, timeout: timeout);
}

/// An error the server reported for a statement or a login.
class PgError implements Exception {
  PgError(this.fields);
  PgError.message(String text, {String code = ''}) : fields = {'M': text, 'C': code};

  final Map<String, String> fields;

  String get message => fields['M'] ?? 'Unknown error';
  String get code => fields['C'] ?? '';
  String? get detail => fields['D'];
  String? get hint => fields['H'];

  /// 1-based character position in the statement.
  int? get position => int.tryParse(fields['P'] ?? '');

  @override
  String toString() => message;
}

/// The connection is gone, or could never be made.
class PgLost implements Exception {
  PgLost(this.message);
  final String message;
  @override
  String toString() => message;
}

class PgColumn {
  const PgColumn(this.name, this.typeOid, this.tableOid, this.tableColumn);
  final String name;
  final int typeOid, tableOid, tableColumn;

  static const _numbers = {20, 21, 23, 26, 700, 701, 790, 1700};
  bool get isNumber => _numbers.contains(typeOid);
}

class PgResult {
  PgResult(this.columns, this.rows, this.tag, this.truncated, this.notices);
  final List<PgColumn> columns;
  final List<List<String?>> rows;

  /// The command tag, e.g. `UPDATE 3`; empty when the row limit cut the result.
  final String tag;
  final bool truncated;
  final List<String> notices;

  bool get hasRows => columns.isNotEmpty;

  /// Rows changed by INSERT / UPDATE / DELETE / MERGE, else null.
  int? get changed {
    final m = RegExp(r'^(?:INSERT \d+|UPDATE|DELETE|MERGE) (\d+)$').firstMatch(tag);
    return m == null ? null : int.parse(m[1]!);
  }
}

enum TxStatus { idle, open, failed }

class PgConnection {
  PgConnection._(this.config);

  final PgConfig config;
  late Socket _socket;
  bool encrypted = false;
  int _pid = 0, _secret = 0;
  TxStatus tx = TxStatus.idle;
  final Map<String, String> parameters = {};

  final _inbox = StreamController<(int, Uint8List)>();
  late final StreamIterator<(int, Uint8List)> _messages = StreamIterator(_inbox.stream);
  final _reader = _Frames();
  bool _closed = false;
  Future<void> _queue = Future.value();

  bool get isClosed => _closed;

  static Future<PgConnection> connect(PgConfig config) async {
    final c = PgConnection._(config);
    try {
      return await c._open().timeout(
        config.timeout + const Duration(seconds: 3),
        onTimeout: () {
          throw PgLost('${config.host} did not answer in time. Check the address, the port and your network.');
        },
      );
    } catch (_) {
      c._drop();
      rethrow;
    }
  }

  Future<PgConnection> _open() async {
    final (socket, bytes, secure) = await _dial(config);
    _socket = socket;
    encrypted = secure;
    bytes.listen(
      (d) {
        try {
          _reader.add(d).forEach(_inbox.add);
        } on FormatException {
          _drop();
        }
      },
      onError: (_) => _drop(),
      onDone: _drop,
    );
    final out = _Out()..int32(196608);
    for (final p in {'user': config.user, 'database': config.database, 'client_encoding': 'UTF8', 'application_name': 'PG Backup Studio', 'standard_conforming_strings': 'on'}.entries) {
      out
        ..text(p.key)
        ..text(p.value);
    }
    out.byte(0);
    _send(out.packet());
    await _login();
    return this;
  }

  static Future<(Socket, Stream<Uint8List>, bool)> _dial(PgConfig config) async {
    Socket raw;
    try {
      raw = await Socket.connect(config.host, config.port, timeout: config.timeout);
    } on SocketException catch (e) {
      throw PgLost('Could not reach ${config.host}:${config.port}. ${e.osError?.message ?? e.message}');
    }
    raw.setOption(SocketOption.tcpNoDelay, true);
    // Writes fail after the other side closes; the reader reports that, so the write error itself is not needed.
    raw.done.ignore();
    if (config.ssl == SslMode.disable) return (raw, raw, false);
    final reply = Completer<Uint8List>();
    final sub = raw.listen(
      (d) {
        if (!reply.isCompleted) reply.complete(d);
      },
      onError: (Object e) {
        if (!reply.isCompleted) reply.completeError(PgLost('The connection to ${config.host} was cut.'));
      },
      onDone: () {
        if (!reply.isCompleted) reply.completeError(PgLost('${config.host} closed the connection.'));
      },
    );
    raw.add((_Out()..int32(80877103)).packet());
    final Uint8List answer;
    try {
      answer = await reply.future.timeout(config.timeout);
    } catch (e) {
      raw.destroy();
      if (e is TimeoutException) throw PgLost('${config.host} did not answer in time.');
      rethrow;
    }
    // Anything after the single answer byte was injected before encryption started.
    if (answer.length != 1) {
      raw.destroy();
      throw PgLost('${config.host} sent an unexpected answer. Is this a PostgreSQL server?');
    }
    if (answer[0] == 0x53) {
      try {
        final s = await SecureSocket.secure(raw, host: config.host, onBadCertificate: (_) => config.ssl != SslMode.verifyFull);
        s.done.ignore();
        return (s, s, true);
      } on TlsException catch (e) {
        raw.destroy();
        throw PgLost(
          config.ssl == SslMode.verifyFull
              ? 'The certificate of ${config.host} could not be verified. ${e.osError?.message ?? e.message}'
              : 'The encrypted connection failed. ${e.osError?.message ?? e.message}',
        );
      }
    }
    await sub.cancel();
    raw.destroy();
    if (answer[0] != 0x4e) throw PgLost('${config.host} does not answer like a PostgreSQL server.');
    if (config.ssl != SslMode.prefer) {
      throw PgLost('${config.host} does not offer encryption. Change the encryption setting to connect anyway.');
    }
    return _dial(PgConfig(host: config.host, port: config.port, user: config.user, database: config.database, ssl: SslMode.disable, timeout: config.timeout));
  }

  Future<void> _login() async {
    ScramClient? scram;
    String password() {
      final p = config.password;
      if (p == null || p.isEmpty) throw PgError.message('The server asks for a password.', code: '28P01');
      return p;
    }

    void reply(void Function(_Out) fill) {
      final o = _Out();
      fill(o);
      _send(o.packet(0x70));
    }

    while (true) {
      final (type, data) = await _next();
      final r = _In(data);
      switch (type) {
        case 0x45: // E
          throw PgError(r.fields());
        case 0x53: // S
          parameters[r.text()] = r.text();
        case 0x4b: // K
          _pid = r.int32();
          _secret = r.int32();
        case 0x5a: // Z
          tx = TxStatus.idle;
          return;
        case 0x52: // R
          switch (r.int32()) {
            case 0:
              break;
            case 3:
              if (!encrypted) {
                throw PgLost(
                  'The server wants the password unencrypted over an unencrypted connection. '
                  'The app does not send it.',
                );
              }
              reply((o) => o.text(password()));
            case 5:
              reply((o) => o.text(md5Password(config.user, password(), r.rest())));
            case 10:
              final offered = <String>[];
              for (var m = r.text(); m.isNotEmpty; m = r.text()) {
                offered.add(m);
              }
              if (!offered.contains('SCRAM-SHA-256')) throw PgLost('The server uses a login method the app does not know.');
              scram = ScramClient(password());
              final first = utf8.encode(scram.first());
              reply(
                (o) => o
                  ..text('SCRAM-SHA-256')
                  ..int32(first.length)
                  ..bytes(first),
              );
            case 11:
              reply((o) => o.bytes(utf8.encode(_scram(() => scram!.answer(utf8.decode(r.rest()))))));
            case 12:
              _scram(() {
                scram!.verify(utf8.decode(r.rest()));
                return '';
              });
            default:
              throw PgLost('The server uses a login method the app does not know (GSSAPI, SSPI or a certificate).');
          }
        default: // notices and protocol negotiation
          break;
      }
    }
  }

  static String _scram(String Function() step) {
    try {
      return step();
    } on FormatException catch (e) {
      throw PgLost(e.message);
    }
  }

  /// Runs exactly one statement; at most [maxRows] rows are read (0: all of them).
  Future<PgResult> run(String sql, {int maxRows = 0, List<String?> params = const []}) {
    final done = Completer<PgResult>();
    _queue = _queue.then((_) async {
      try {
        done.complete(await _run(sql, maxRows, params));
      } catch (e, st) {
        done.completeError(e, st);
      }
    });
    return done.future;
  }

  Future<PgResult> _run(String sql, int maxRows, List<String?> params) async {
    if (_closed) throw PgLost('The connection was lost.');
    if (sql.contains('\x00')) throw PgError.message('The SQL contains a NUL character.');
    final parse = _Out()
      ..text('')
      ..text(sql)
      ..int16(0);
    final bind = _Out()
      ..text('')
      ..text('')
      ..int16(0)
      ..int16(params.length);
    for (final p in params) {
      if (p == null) {
        bind.int32(-1);
      } else {
        final b = utf8.encode(p);
        bind
          ..int32(b.length)
          ..bytes(b);
      }
    }
    bind.int16(0);
    _send(parse.packet(0x50));
    _send(bind.packet(0x42));
    _send(
      (_Out()
            ..byte(0x50)
            ..text(''))
          .packet(0x44),
    );
    // One row more than shown tells whether there is more.
    _send(
      (_Out()
            ..text('')
            ..int32(maxRows == 0 ? 0 : maxRows + 1))
          .packet(0x45),
    );
    _send(_Out().packet(0x53));

    var columns = const <PgColumn>[];
    final rows = <List<String?>>[];
    final notices = <String>[];
    var tag = '';
    var suspended = false;
    PgError? error;
    while (true) {
      final (type, data) = await _next();
      final r = _In(data);
      switch (type) {
        case 0x54: // T
          columns = List.generate(r.int16(), (_) {
            final name = r.text(), table = r.int32(), col = r.int16(), oid = r.int32();
            r
              ..int16()
              ..int32()
              ..int16();
            return PgColumn(name, oid, table, col);
          });
        case 0x44: // D
          rows.add(List.generate(r.int16(), (_) => r.value()));
        case 0x43: // C
          tag = r.text();
        case 0x73: // s
          suspended = true;
        case 0x45: // E
          error = PgError(r.fields());
        case 0x4e: // N
          final f = r.fields();
          if (notices.length < 200) notices.add('${f['S'] ?? 'NOTICE'}: ${f['M'] ?? ''}');
        case 0x53: // S
          parameters[r.text()] = r.text();
        case 0x47: // G: COPY FROM STDIN has nothing to read here
          _send((_Out()..text('COPY FROM STDIN needs a file, which this console does not have.')).packet(0x66));
          _send(_Out().packet(0x53));
        case 0x64: // d: COPY TO STDOUT, one line of text each
          if (maxRows == 0 || rows.length <= maxRows) {
            rows.add([utf8.decode(data, allowMalformed: true).replaceAll(RegExp(r'\n$'), '')]);
          }
        case 0x48: // H
          columns = const [PgColumn('copy', 25, 0, 0)];
        case 0x5a: // Z
          tx = switch (r.byte()) {
            0x54 => TxStatus.open,
            0x45 => TxStatus.failed,
            _ => TxStatus.idle,
          };
          if (error != null) throw error;
          final more = maxRows > 0 && rows.length > maxRows;
          if (more) rows.removeRange(maxRows, rows.length);
          return PgResult(columns, rows, tag, more || (suspended && more), notices);
        default:
          break;
      }
    }
  }

  /// Asks the server to stop the running statement, over a second connection as the protocol requires.
  Future<void> cancel() async {
    if (_closed || _pid == 0) return;
    final (s, bytes, _) = await _dial(config);
    final gone = bytes.drain<void>().catchError((_) {});
    s.add(
      (_Out()
            ..int32(80877102)
            ..int32(_pid)
            ..int32(_secret))
          .packet(),
    );
    await s.flush();
    await gone.timeout(const Duration(seconds: 5), onTimeout: () {});
    s.destroy();
  }

  Future<void> close() async {
    if (_closed) return;
    try {
      _send(_Out().packet(0x58));
      await _socket.flush().timeout(const Duration(seconds: 2));
    } catch (_) {
      // Already gone.
    }
    _drop();
  }

  void _send(Uint8List packet) {
    if (_closed) throw PgLost('The connection was lost.');
    _socket.add(packet);
  }

  Future<(int, Uint8List)> _next() async {
    if (await _messages.moveNext()) return _messages.current;
    throw PgLost('The connection was lost.');
  }

  void _drop() {
    if (_closed) return;
    _closed = true;
    try {
      _socket.destroy();
    } catch (_) {
      // Never connected.
    }
    _inbox.close();
  }
}

/// Cuts the byte stream into messages.
class _Frames {
  final _parts = <Uint8List>[];
  int _have = 0, _need = 5;

  List<(int, Uint8List)> add(Uint8List data) {
    _parts.add(data);
    _have += data.length;
    if (_have < _need) return const [];
    final all = Uint8List(_have);
    var at = 0;
    for (final p in _parts) {
      all.setAll(at, p);
      at += p.length;
    }
    _parts.clear();
    final view = ByteData.sublistView(all);
    final out = <(int, Uint8List)>[];
    var pos = 0;
    _need = 5;
    while (all.length - pos >= 5) {
      final len = view.getInt32(pos + 1);
      if (len < 4 || len > 0x40000000) throw const FormatException('bad message length');
      if (all.length - pos < len + 1) {
        _need = len + 1;
        break;
      }
      out.add((all[pos], Uint8List.sublistView(all, pos + 5, pos + 1 + len)));
      pos += len + 1;
    }
    _have = all.length - pos;
    if (_have > 0) _parts.add(Uint8List.sublistView(all, pos));
    return out;
  }
}

class _In {
  _In(this._b) : _v = ByteData.sublistView(_b);
  final Uint8List _b;
  final ByteData _v;
  int _at = 0;

  int byte() => _b[_at++];
  int int16() => _v.getInt16((_at += 2) - 2);
  int int32() => _v.getInt32((_at += 4) - 4);
  Uint8List rest() => Uint8List.sublistView(_b, _at);

  String text() {
    final end = _b.indexOf(0, _at);
    final s = utf8.decode(Uint8List.sublistView(_b, _at, end), allowMalformed: true);
    _at = end + 1;
    return s;
  }

  String? value() {
    final n = int32();
    if (n < 0) return null;
    _at += n;
    return utf8.decode(Uint8List.sublistView(_b, _at - n, _at), allowMalformed: true);
  }

  Map<String, String> fields() {
    final out = <String, String>{};
    for (var k = byte(); k != 0; k = byte()) {
      out[String.fromCharCode(k)] = text();
    }
    return out;
  }
}

class _Out {
  final _b = BytesBuilder();
  void byte(int v) => _b.addByte(v);
  void int16(int v) => _b.add([v >> 8 & 255, v & 255]);
  void int32(int v) => _b.add([v >> 24 & 255, v >> 16 & 255, v >> 8 & 255, v & 255]);
  void bytes(List<int> v) => _b.add(v);
  void text(String v) {
    _b.add(utf8.encode(v));
    _b.addByte(0);
  }

  Uint8List packet([int? type]) {
    final body = _b.toBytes(), head = type == null ? 0 : 1, len = body.length + 4;
    final out = Uint8List(head + len);
    if (type != null) out[0] = type;
    ByteData.sublistView(out).setInt32(head, len);
    out.setAll(head + 4, body);
    return out;
  }
}
