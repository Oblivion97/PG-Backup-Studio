/// The query console's connection: runs what is typed, keeps "read only" true on the server, and holds changes
/// in an open transaction until they are committed or undone.
library;

import 'sql.dart';
import 'wire.dart';

class StatementResult {
  StatementResult(this.sql, this.ms, {this.result, this.error, this.errorOffset});
  final String sql;
  final int ms;
  final PgResult? result;
  final PgError? error;

  /// Where the error is, as an offset in the text that was run.
  final int? errorOffset;
}

class RunOutcome {
  RunOutcome({this.results = const [], this.refused, this.needsUnlock = false, this.wrote = false, this.savedNow = false, this.ms = 0});
  final List<StatementResult> results;

  /// Why nothing was run.
  final String? refused;

  /// The text changes data while the connection is read only.
  final bool needsUnlock;
  final bool wrote;

  /// The statement cannot run in a transaction, so it is final already.
  final bool savedNow;
  final int ms;

  PgError? get error => results.isEmpty ? null : results.last.error;
  int get changedRows => results.fold(0, (n, r) => n + (r.result?.changed ?? 0));
}

class Console {
  Console(this.config, {Future<PgConnection> Function(PgConfig)? connect, this.forgotten = const Duration(minutes: 15)}) : _connect = connect ?? PgConnection.connect;

  /// A phone that is put away must not keep rows locked: after this long the server undoes open changes itself.
  final Duration forgotten;

  final PgConfig config;
  final Future<PgConnection> Function(PgConfig) _connect;
  PgConnection? _conn;
  bool _pending = false;
  bool running = false;
  Duration? _timeoutSet;

  /// Changes wait for Commit or Undo.
  bool get pending => _pending;

  Future<PgConnection> _open() async {
    final c = _conn;
    if (c != null && !c.isClosed) return c;
    _conn = null;
    _pending = false;
    _timeoutSet = null;
    final fresh = await _connect(config);
    await fresh.run('SET idle_in_transaction_session_timeout = ${forgotten.inMilliseconds}');
    return _conn = fresh;
  }

  /// With [oneRow] a statement that does not change exactly one row counts as an error and is undone.
  Future<RunOutcome> run(String sql, {required bool canEdit, int maxRows = 1000, Duration timeout = Duration.zero, bool oneRow = false}) async {
    if (running) return RunOutcome(refused: 'A query is still running.');
    final List<SqlStatement> list;
    try {
      list = splitSql(sql);
    } on FormatException catch (e) {
      return RunOutcome(refused: e.message);
    }
    if (list.isEmpty) return RunOutcome(refused: 'Type a query first.');
    if (list.any(isTxControl)) {
      return RunOutcome(refused: 'Leave out BEGIN, COMMIT and ROLLBACK. The app keeps your changes open until you tap Commit or Undo changes.');
    }
    final writes = list.any(isWrite);
    if (writes && !canEdit) return RunOutcome(needsUnlock: true);
    final alone = list.any(runsAlone);
    if (alone && list.length > 1) return RunOutcome(refused: 'PostgreSQL runs ${list.firstWhere(runsAlone).first} only on its own. Run it as a separate query.');
    if (alone && _pending) return RunOutcome(refused: 'Commit or undo your open changes first.');
    running = true;
    final clock = Stopwatch()..start();
    try {
      final hadChanges = _pending;
      final conn = await _open();
      if (hadChanges && !_pending) throw PgLost('The connection was lost.');
      if (_timeoutSet != timeout) {
        await conn.run('SET statement_timeout = ${timeout.inMilliseconds}');
        _timeoutSet = timeout;
      }
      if (alone) {
        final r = await _each(conn, list, maxRows, oneRow);
        return RunOutcome(results: r, wrote: true, savedNow: true, ms: clock.elapsedMilliseconds);
      }
      if (_pending) {
        await conn.run('SAVEPOINT pgbs_run');
        final r = await _each(conn, list, maxRows, oneRow);
        if (r.last.error != null) await conn.run('ROLLBACK TO SAVEPOINT pgbs_run');
        await conn.run('RELEASE SAVEPOINT pgbs_run');
        return RunOutcome(results: r, wrote: writes, ms: clock.elapsedMilliseconds);
      }
      for (var write = writes; ; write = true) {
        await conn.run(write ? 'BEGIN' : 'BEGIN READ ONLY');
        final r = await _each(conn, list, maxRows, oneRow);
        final e = r.last.error;
        if (e != null) {
          await conn.run('ROLLBACK');
          _timeoutSet = null;
          // A SELECT that calls a function which changes data: the server stopped it before anything happened.
          if (e.code == '25006' && !write) {
            if (!canEdit) return RunOutcome(needsUnlock: true);
            continue;
          }
          return RunOutcome(results: r, wrote: write, ms: clock.elapsedMilliseconds);
        }
        if (write) {
          _pending = true;
        } else {
          await conn.run('COMMIT');
        }
        return RunOutcome(results: r, wrote: write, ms: clock.elapsedMilliseconds);
      }
    } on PgLost {
      final lost = _pending;
      await _reset();
      if (lost) throw PgLost('The connection was lost, so the server undid the changes you had not committed.');
      rethrow;
    } finally {
      running = false;
    }
  }

  Future<List<StatementResult>> _each(PgConnection conn, List<SqlStatement> list, int maxRows, bool oneRow) async {
    final out = <StatementResult>[];
    for (final st in list) {
      final clock = Stopwatch()..start();
      try {
        final r = await conn.run(st.text, maxRows: maxRows);
        if (oneRow && r.changed != 1) throw PgError.message('The row was changed or deleted by someone else since you opened it. Nothing was saved.');
        out.add(StatementResult(st.text, clock.elapsedMilliseconds, result: r));
      } on PgError catch (e) {
        final at = e.position;
        out.add(StatementResult(st.text, clock.elapsedMilliseconds, error: e, errorOffset: at == null ? null : st.start + _utf16(st.text, at - 1)));
        break;
      }
    }
    return out;
  }

  /// The server counts characters, Dart counts UTF-16 units.
  static int _utf16(String s, int chars) => String.fromCharCodes(s.runes.take(chars)).length;

  /// The plan of one statement. With [analyze] it really runs, in a read-only transaction.
  Future<String> explain(String sql, {bool analyze = false}) async {
    final list = splitSql(sql);
    if (list.length != 1) throw PgError.message('Explain works on one statement at a time. Select it first.');
    if (list.first.first == 'EXPLAIN') throw PgError.message('This already starts with EXPLAIN. Tap Run.');
    if (analyze && isWrite(list.first)) throw PgError.message('Timing would run this change. Use Explain without timing.');
    if (running) throw PgError.message('A query is still running.');
    running = true;
    try {
      final conn = await _open();
      final own = !_pending;
      await conn.run(own ? 'BEGIN READ ONLY' : 'SAVEPOINT pgbs_run');
      try {
        final r = await conn.run('EXPLAIN ${analyze ? '(ANALYZE, BUFFERS) ' : ''}${list.first.text}');
        return r.rows.map((x) => x.first ?? '').join('\n');
      } finally {
        if (!conn.isClosed) await conn.run(own ? 'ROLLBACK' : 'ROLLBACK TO SAVEPOINT pgbs_run');
      }
    } on PgLost {
      await _reset();
      rethrow;
    } finally {
      running = false;
    }
  }

  Future<void> cancel() async => _conn?.cancel();

  Future<void> commit() => _end('COMMIT');
  Future<void> undo() => _end('ROLLBACK');

  Future<void> _end(String word) async {
    if (!_pending) return;
    try {
      final r = await _conn!.run(word);
      _timeoutSet = null;
      _pending = false;
      if (word == 'COMMIT' && r.tag == 'ROLLBACK') throw PgError.message('The server undid the changes instead of saving them.');
    } on PgLost {
      await _reset();
      throw PgLost(word == 'COMMIT' ? 'The connection was lost during Commit. Check the data before you run it again.' : 'The connection was lost. The server undid the changes.');
    } on PgError {
      // A deferred check failed at COMMIT: the server has rolled everything back.
      _pending = false;
      rethrow;
    }
  }

  Future<void> _reset() async {
    final c = _conn;
    _conn = null;
    _pending = false;
    _timeoutSet = null;
    await c?.close();
  }

  Future<void> close() => _reset();
}
