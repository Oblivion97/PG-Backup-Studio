/// What the app remembers on the phone. Passwords go to the phone's secure storage, never here.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';

import '../pg/wire.dart';
import 'vpn.dart';

/// The few things only the platform can do.
class Native {
  const Native();
  static const _channel = MethodChannel('pgbs/native');

  Future<String> filesDir() async => (await _channel.invokeMethod<String>('filesDir'))!;
  Future<String?> readSecret(String key) => _channel.invokeMethod<String>('readSecret', {'key': key});

  /// Null removes it.
  Future<void> writeSecret(String key, String? value) => _channel.invokeMethod('writeSecret', {'key': key, 'value': value});

  /// The app lock and the hidden screen exist only on Android so far.
  bool get canProtect => Platform.isAndroid;

  Future<bool> hasScreenLock() async => (await _channel.invokeMethod<bool>('hasScreenLock'))!;

  /// The phone's own fingerprint or PIN question; false when it was cancelled.
  Future<bool> confirmOwner(String title) async => (await _channel.invokeMethod<bool>('confirmOwner', {'title': title}))!;

  /// No screenshots, and nothing to see in the list of recent apps.
  Future<void> hideScreen(bool on) => _channel.invokeMethod('hideScreen', {'on': on});

  /// The VPN needs Android code.
  bool get canVpn => Platform.isAndroid;

  /// Android's own question before the first VPN; false when it was refused.
  Future<bool> vpnPrepare() async => (await _channel.invokeMethod<bool>('vpnPrepare'))!;

  /// Ends when the tunnel is up. Returns a remark for the user, if there is one.
  Future<String?> vpnStart(Map<String, Object?> args) async {
    try {
      return await _channel.invokeMethod<String>('vpnStart', args);
    } on PlatformException catch (e) {
      throw VpnError(e.message ?? 'The VPN did not start.');
    }
  }

  Future<void> vpnStop() => _channel.invokeMethod('vpnStop');

  /// Minutes in the background before the VPN ends; 0 keeps it.
  Future<void> vpnIdle(int minutes) => _channel.invokeMethod('vpnIdle', {'minutes': minutes});

  /// The tunnel ended without the app asking for it, with the reason.
  void onVpnDown(void Function(String why) f) => _channel.setMethodCallHandler((call) async {
    if (call.method == 'vpnDown') f(call.arguments as String? ?? '');
  });

  /// Opens the share sheet with a file of this content.
  Future<void> share(String name, String mime, String content) => _channel.invokeMethod('share', {'name': name, 'mime': mime, 'content': content});
}

enum Env {
  production('Production'),
  staging('Staging'),
  development('Development');

  const Env(this.label);
  final String label;
}

enum Look {
  system('System'),
  light('Light'),
  dark('Dark'),
  black('Black');

  const Look(this.label);
  final String label;
}

class Server {
  Server({required this.id, required this.name, required this.env, required this.host, this.port = 5432, required this.user, required this.database, this.ssl = SslMode.prefer});

  final String id, name, host, user, database;
  final Env env;
  final int port;
  final SslMode ssl;

  PgConfig config(String? password) => PgConfig(host: host, port: port, user: user, password: password, database: database, ssl: ssl);

  Server withDatabase(String db) => Server(id: id, name: name, env: env, host: host, port: port, user: user, database: db, ssl: ssl);

  Map<String, Object> toJson() => {'id': id, 'name': name, 'env': env.name, 'host': host, 'port': port, 'user': user, 'database': database, 'ssl': ssl.code};

  static Server fromJson(Map<String, dynamic> j) => Server(
    id: j['id'] as String,
    name: j['name'] as String,
    // Anything unknown is treated as the environment with the most protection.
    env: Env.values.asNameMap()[j['env']] ?? Env.production,
    host: j['host'] as String,
    port: j['port'] as int,
    user: j['user'] as String,
    database: j['database'] as String,
    ssl: SslMode.parse(j['ssl'] as String?),
  );
}

typedef Link = ({String host, int port, String user, String? password, String database, SslMode ssl});

/// Reads `postgresql://user:password@host:5432/db?sslmode=require`, the same with jdbc:, or `host=... user=...`.
Link? parseLink(String text) {
  var s = text.trim();
  if (s.startsWith('jdbc:')) s = s.substring(5);
  final map = <String, String>{};
  if (RegExp(r'^postgres(ql)?://', caseSensitive: false).hasMatch(s)) {
    try {
      final u = Uri.parse(s);
      map.addAll(u.queryParameters);
      if (u.host.isNotEmpty) map['host'] = Uri.decodeComponent(u.host);
      if (u.hasPort) map['port'] = '${u.port}';
      if (u.path.length > 1) map['dbname'] = Uri.decodeComponent(u.path.substring(1));
      if (u.userInfo.isNotEmpty) {
        final i = u.userInfo.indexOf(':');
        map['user'] = Uri.decodeComponent(i < 0 ? u.userInfo : u.userInfo.substring(0, i));
        if (i >= 0) map['password'] = Uri.decodeComponent(u.userInfo.substring(i + 1));
      }
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
  } else {
    for (final m in RegExp(r"(\w+)\s*=\s*(?:'((?:[^'\\]|\\.)*)'|(\S+))").allMatches(s)) {
      map[m[1]!.toLowerCase()] = m[2]?.replaceAllMapped(RegExp(r'\\(.)'), (x) => x[1]!) ?? m[3]!;
    }
  }
  final host = map['host'], port = int.tryParse(map['port'] ?? '5432');
  if (host == null || host.isEmpty || port == null || port < 1 || port > 65535) return null;
  final user = map['user'] ?? 'postgres';
  return (host: host, port: port, user: user, password: map['password'], database: map['dbname'] ?? map['database'] ?? user, ssl: SslMode.parse(map['sslmode']));
}

class HistoryItem {
  HistoryItem(this.sql, this.at, this.ms, this.ok);
  final String sql;
  final DateTime at;
  final int ms;
  final bool ok;
}

class SavedQuery {
  SavedQuery(this.title, this.sql);
  String title, sql;
}

String newId() => List.generate(12, (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0')).join();

class Store {
  Store._(this._file, this.native);
  final File _file;
  final Native native;

  final List<Server> servers = [];
  final List<VpnProfile> vpns = [];
  final List<SavedQuery> saved = [];
  final List<HistoryItem> history = [];
  int rowLimit = 1000, timeoutS = 30, pageSize = 100, editMinutes = 10, textSize = 14, vpnIdle = 30;
  bool glass = true, ideas = true, keepHistory = true, compact = false, reopen = false, appLock = false, hideScreen = false, vpnAtStart = true, vpnWholePhone = false;
  Look look = Look.dark;
  String? lastServer;
  Future<void> _writing = Future.value();

  static const maxHistory = 500;

  static Future<Store> open(Native native) async {
    final file = File('${await native.filesDir()}/studio.json');
    final s = Store._(file, native);
    if (await file.exists()) {
      try {
        s._read(jsonDecode(await file.readAsString()) as Map<String, dynamic>);
      } catch (_) {
        // Keep the unreadable file for rescue and start empty.
        await file.rename('${file.path}.damaged');
      }
    }
    // Versions up to 0.2.0 could keep an API key for a feature that is gone.
    await native.writeSecret('ask.key', null).catchError((_) {});
    return s;
  }

  void _read(Map<String, dynamic> j) {
    servers.addAll([for (final x in j['servers'] as List? ?? []) Server.fromJson(x as Map<String, dynamic>)]);
    vpns.addAll([for (final x in j['vpns'] as List? ?? []) ?VpnProfile.fromJson(x as Map<String, dynamic>)]);
    saved.addAll([for (final x in j['saved'] as List? ?? []) SavedQuery(x['title'] as String, x['sql'] as String)]);
    history.addAll([for (final x in j['history'] as List? ?? []) HistoryItem(x['sql'] as String, DateTime.parse(x['at'] as String), x['ms'] as int, x['ok'] as bool)]);
    rowLimit = j['rowLimit'] as int? ?? rowLimit;
    timeoutS = j['timeoutS'] as int? ?? timeoutS;
    pageSize = j['pageSize'] as int? ?? pageSize;
    editMinutes = j['editMinutes'] as int? ?? editMinutes;
    textSize = j['textSize'] as int? ?? textSize;
    ideas = j['ideas'] as bool? ?? ideas;
    keepHistory = j['keepHistory'] as bool? ?? keepHistory;
    glass = j['glass'] as bool? ?? glass;
    compact = j['compact'] as bool? ?? compact;
    reopen = j['reopen'] as bool? ?? reopen;
    appLock = j['appLock'] as bool? ?? appLock;
    hideScreen = j['hideScreen'] as bool? ?? hideScreen;
    vpnIdle = j['vpnIdle'] as int? ?? vpnIdle;
    vpnWholePhone = j['vpnWholePhone'] as bool? ?? vpnWholePhone;
    vpnAtStart = j['vpnAtStart'] as bool? ?? vpnAtStart;
    look = Look.values.asNameMap()[j['look']] ?? look;
    lastServer = j['lastServer'] as String?;
  }

  /// Writes to a second file first, so a crash never leaves half a file.
  Future<void> save() {
    final text = jsonEncode({
      'servers': servers,
      'vpns': vpns,
      'saved': [
        for (final q in saved) {'title': q.title, 'sql': q.sql},
      ],
      'history': [
        for (final h in history) {'sql': h.sql, 'at': h.at.toIso8601String(), 'ms': h.ms, 'ok': h.ok},
      ],
      'rowLimit': rowLimit,
      'timeoutS': timeoutS,
      'pageSize': pageSize,
      'editMinutes': editMinutes,
      'textSize': textSize,
      'ideas': ideas,
      'keepHistory': keepHistory,
      'glass': glass,
      'compact': compact,
      'reopen': reopen,
      'appLock': appLock,
      'hideScreen': hideScreen,
      'vpnIdle': vpnIdle,
      'vpnAtStart': vpnAtStart,
      'vpnWholePhone': vpnWholePhone,
      'look': look.name,
      'lastServer': lastServer,
    });
    return _writing = _writing.catchError((_) {}).then((_) async {
      final next = File('${_file.path}.new');
      await next.writeAsString(text, flush: true);
      await next.rename(_file.path);
    });
  }

  void remember(HistoryItem h) {
    if (!keepHistory) return;
    // Statements that set a password are not kept.
    if (RegExp(r'\bPASSWORD\b', caseSensitive: false).hasMatch(h.sql)) return;
    history.removeWhere((x) => x.sql == h.sql);
    history.insert(0, h);
    if (history.length > maxHistory) history.length = maxHistory;
    save();
  }

  Future<void> forgetPasswords() async {
    for (final s in servers) {
      await native.writeSecret('server.${s.id}', null);
    }
    // A WireGuard configuration is no password: without it the connection could not be used again.
    for (final v in vpns.where((v) => v.kind == VpnKind.fortinet)) {
      await native.writeSecret(v.secret, null);
    }
  }

  Future<void> putVpn(VpnProfile v) async {
    final i = vpns.indexWhere((x) => x.id == v.id);
    i < 0 ? vpns.add(v) : vpns[i] = v;
    await save();
  }

  Future<void> removeVpn(VpnProfile v) async {
    vpns.removeWhere((x) => x.id == v.id);
    await native.writeSecret(v.secret, null);
    await save();
  }

  Future<String?> password(Server s) => native.readSecret('server.${s.id}');

  Future<void> putServer(Server s, String? password) async {
    final i = servers.indexWhere((x) => x.id == s.id);
    i < 0 ? servers.add(s) : servers[i] = s;
    await native.writeSecret('server.${s.id}', password);
    await save();
  }

  Future<void> removeServer(Server s) async {
    servers.removeWhere((x) => x.id == s.id);
    if (lastServer == s.id) lastServer = null;
    await native.writeSecret('server.${s.id}', null);
    await save();
  }
}

/// RFC 4180. NULL is an empty field, as in PostgreSQL's own CSV.
String toCsv(List<PgColumn> cols, List<List<String?>> rows) {
  String f(String? v) => v == null
      ? ''
      : v.isEmpty || v.contains(RegExp(r'[",\r\n]'))
      ? '"${v.replaceAll('"', '""')}"'
      : v;
  return [cols.map((c) => f(c.name)).join(','), for (final r in rows) r.map(f).join(',')].join('\r\n');
}

Object? jsonValue(PgColumn c, String? v) {
  if (v == null) return null;
  if (c.typeOid == 16) return v == 't';
  // Whole numbers beyond 2^53 and decimals stay text, so no digit is lost.
  if (const {20, 21, 23}.contains(c.typeOid) && v.length < 16) return int.parse(v);
  if (const {114, 3802}.contains(c.typeOid)) {
    try {
      return jsonDecode(v);
    } on FormatException {
      return v;
    }
  }
  return v;
}

String toJsonText(List<PgColumn> cols, List<List<String?>> rows) => const JsonEncoder.withIndent('  ').convert([
  for (final r in rows) {for (final (i, c) in cols.indexed) c.name: jsonValue(c, r[i])},
]);

const snippets = [
  ('Select', 'SELECT * FROM table_name LIMIT 100;'),
  ('Join', 'SELECT *\nFROM a\nJOIN b ON b.a_id = a.id\nLIMIT 100;'),
  ('Count by group', 'SELECT col, count(*)\nFROM table_name\nGROUP BY col\nORDER BY count(*) DESC;'),
  ('Update', 'UPDATE table_name\nSET col = value\nWHERE id = 1;'),
  ('Find duplicates', 'SELECT col, count(*)\nFROM table_name\nGROUP BY col\nHAVING count(*) > 1;'),
  ('Last 7 days', "SELECT *\nFROM table_name\nWHERE created_at >= now() - interval '7 days'\nORDER BY created_at DESC;"),
  ('Table sizes', "SELECT relname, pg_size_pretty(pg_total_relation_size(oid)) AS size\nFROM pg_class\nWHERE relkind = 'r'\nORDER BY pg_total_relation_size(oid) DESC\nLIMIT 20;"),
  ('Unused indexes', 'SELECT relname, indexrelname, idx_scan\nFROM pg_stat_user_indexes\nORDER BY idx_scan\nLIMIT 20;'),
];
