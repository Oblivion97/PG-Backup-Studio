/// The state behind the screens: which server is open, the query tabs, the lock, and what is running.
library;

import 'dart:async';

import 'package:flutter/widgets.dart';

import 'core/store.dart';
import 'core/suggest.dart';
import 'core/vpn.dart';
import 'pg/catalog.dart';
import 'pg/console.dart';
import 'pg/sql.dart';
import 'pg/wire.dart';

enum Nav { query, tables, saved, servers, settings }

class QueryTab {
  QueryTab(this.title, String sql) : text = TextEditingController(text: sql);
  String title;
  final TextEditingController text;
  RunOutcome? outcome;
  String? failure, plan;
  bool showResults = false, chart = false, desc = false;
  int shown = 0;

  /// Where the text that ran starts in the editor; it is a selection when not 0.
  int runStart = 0;
  int? sort, chartColumn;

  StatementResult? get current => outcome == null || outcome!.results.isEmpty ? null : outcome!.results[shown];
}

/// The server wants a password that is not stored on the phone.
class PasswordNeeded implements Exception {
  PasswordNeeded(this.server, this.wrong);
  final Server server;
  final bool wrong;
}

class AppState extends ChangeNotifier {
  AppState(this.store) {
    tabs.add(QueryTab('Query 1', ''));
  }

  final Store store;
  late final vpn = Vpn(store, ([text]) => text == null ? notifyListeners() : say(text));

  /// The network screen comes before the studio, until Next.
  late bool atNetwork = store.vpnAtStart && store.native.canVpn;
  final navigator = GlobalKey<NavigatorState>();
  Nav nav = Nav.servers;
  Server? server;
  String? _password;
  Catalog catalog = Catalog(const []);
  List<String> databases = [];
  Console? console;
  PgConnection? _meta;
  bool connecting = false;
  String? connectError;

  final List<QueryTab> tabs = [];
  int tabIndex = 0;
  bool typing = false;
  QueryTab get tab => tabs[tabIndex];

  bool canEdit = false;
  Timer? _lockTimer;
  bool _lockDue = false;
  Duration get editTime => Duration(minutes: store.editMinutes);

  /// The phone is asking for the fingerprint or PIN, which looks like leaving the app.
  bool asking = false;

  String? note;
  Timer? _noteTimer;

  bool get running => console?.running ?? false;
  bool get pending => console?.pending ?? false;
  Env get env => server?.env ?? Env.development;

  void say(String text) {
    note = text;
    _noteTimer?.cancel();
    _noteTimer = Timer(Duration(milliseconds: 2200 + text.length * 25), () {
      note = null;
      notifyListeners();
    });
    notifyListeners();
  }

  void update([VoidCallback? f]) {
    f?.call();
    notifyListeners();
  }

  // ---------------------------------------------------------------- connection

  Future<void> connect(Server s, {String? password}) async {
    if (connecting) return;
    connecting = true;
    connectError = null;
    notifyListeners();
    PgConnection? meta;
    try {
      final pw = password ?? (server?.id == s.id ? _password : null) ?? await store.password(s);
      try {
        meta = await PgConnection.connect(s.config(pw));
      } on PgError catch (e) {
        if (e.code == '28P01' || e.code == '28000') throw PasswordNeeded(s, pw != null && pw.isNotEmpty);
        rethrow;
      }
      await _prepare(meta);
      final cat = await Catalog.load(meta), dbs = await loadDatabases(meta);
      await disconnect(quiet: true);
      server = s;
      _password = pw;
      _meta = meta;
      catalog = cat;
      databases = dbs;
      console = Console(s.config(pw));
      canEdit = s.env != Env.production;
      nav = Nav.query;
      store.lastServer = s.id;
      unawaited(store.save());
    } on PasswordNeeded {
      await meta?.close();
      rethrow;
    } catch (e) {
      await meta?.close();
      connectError = '$e';
    } finally {
      connecting = false;
      notifyListeners();
    }
  }

  /// The connection for lists and table pages never changes anything, except when reviewed edits are applied.
  static Future<void> _prepare(PgConnection c) => c.run("SET default_transaction_read_only = on");

  Future<void> disconnect({bool quiet = false}) async {
    _lockTimer?.cancel();
    _lockDue = false;
    canEdit = false;
    final c = console, m = _meta;
    console = null;
    _meta = null;
    server = null;
    catalog = Catalog(const []);
    for (final t in tabs) {
      t
        ..outcome = null
        ..failure = null
        ..plan = null
        ..showResults = false;
    }
    await c?.close();
    await m?.close();
    if (!quiet) notifyListeners();
  }

  /// Runs [f] on the browsing connection, which is reopened when the phone dropped it in the background.
  Future<T> meta<T>(Future<T> Function(PgConnection) f) async {
    final s = server;
    if (s == null) throw PgLost('Connect to a server first.');
    var c = _meta;
    if (c == null || c.isClosed) {
      c = await PgConnection.connect(s.config(_password));
      await _prepare(c);
      if (server != s) {
        await c.close();
        throw PgLost('Connect to a server first.');
      }
      _meta = c;
    }
    return f(c);
  }

  Future<void> reload() async {
    try {
      catalog = await meta(Catalog.load);
    } catch (e) {
      say('$e');
    }
    notifyListeners();
  }

  // ---------------------------------------------------------------- the lock

  void unlock() {
    canEdit = true;
    _lockDue = false;
    _lockTimer?.cancel();
    if (env == Env.production) {
      _lockTimer = Timer(editTime, () {
        _lockDue = true;
        _lockIfDue();
      });
    }
    notifyListeners();
  }

  void lock() {
    if (pending) return say('Commit or undo your changes first');
    _lockTimer?.cancel();
    _lockDue = false;
    canEdit = false;
    notifyListeners();
  }

  /// Open changes keep the lock open until they are committed or undone.
  void _lockIfDue() {
    if (!_lockDue || pending || running) return;
    lock();
    say('Read only again');
  }

  // ---------------------------------------------------------------- queries

  void openTab(String title, String sql) {
    if (tabs.length == 1 && tab.text.text.trim().isEmpty && tab.outcome == null) {
      tab
        ..title = title
        ..text.text = sql;
    } else {
      tabs.add(QueryTab(title, sql));
      tabIndex = tabs.length - 1;
    }
    nav = Nav.query;
    notifyListeners();
  }

  void closeTab(int i) {
    final gone = tabs.removeAt(i);
    if (tabs.isEmpty) tabs.add(QueryTab('Query 1', ''));
    if (tabIndex > i || tabIndex >= tabs.length) tabIndex = (tabIndex - 1).clamp(0, tabs.length - 1);
    notifyListeners();
    WidgetsBinding.instance.addPostFrameCallback((_) => gone.text.dispose());
  }

  /// The selected part, or everything.
  String get runText {
    final v = tab.text.value;
    final picked = v.selection.isValid && !v.selection.isCollapsed ? v.selection.textInside(v.text) : '';
    return picked.trim().isEmpty ? v.text : picked;
  }

  /// Runs [sql] in the current tab; true when it needs the lock opened first.
  Future<bool> run(String sql) async {
    final c = console, t = tab;
    if (c == null) {
      say('Connect to a server first');
      return false;
    }
    if (c.running) return false;
    _runs++;
    final future = c.run(
      sql,
      canEdit: canEdit,
      maxRows: store.rowLimit,
      timeout: Duration(seconds: store.timeoutS),
    );
    t
      ..showResults = true
      ..outcome = null
      ..plan = null
      ..failure = null
      ..sort = null
      ..chartColumn = null
      ..runStart = t.text.text.indexOf(sql)
      ..shown = 0;
    notifyListeners();
    final clock = Stopwatch()..start();
    try {
      final r = await future;
      if (r.needsUnlock || r.refused != null) {
        t.showResults = false;
        if (r.refused != null) say(r.refused!);
        return r.needsUnlock;
      }
      t
        ..outcome = r
        ..shown = _bestResult(r);
      store.remember(HistoryItem(sql.trim(), DateTime.now(), r.ms, r.error == null));
      if (r.error == null && splitSql(sql).any((s) => const {'CREATE', 'ALTER', 'DROP'}.contains(s.first)) && r.savedNow) unawaited(reload());
    } catch (e) {
      t.failure = '$e';
      store.remember(HistoryItem(sql.trim(), DateTime.now(), clock.elapsedMilliseconds, false));
    } finally {
      _restoreCells();
      notifyListeners();
      _lockIfDue();
    }
    return false;
  }

  /// Runs one statement for a row popup, on the connection of the query console so that open changes are seen.
  /// The result on the screen stays. A change waits for Commit or Undo like any other.
  Future<PgResult> runForRow(String sql, {bool oneRow = false}) async {
    final c = console;
    if (c == null) throw PgLost('Connect to a server first.');
    _runs++;
    final future = c.run(
      sql,
      canEdit: canEdit,
      maxRows: 2,
      timeout: Duration(seconds: store.timeoutS),
      oneRow: oneRow,
    );
    notifyListeners();
    try {
      final r = await future;
      if (r.refused != null) throw PgError.message(r.refused!);
      if (r.needsUnlock) throw PgError.message('Turn on editing first.');
      if (r.error != null) throw r.error!;
      if (r.wrote) store.remember(HistoryItem(sql, DateTime.now(), r.ms, true));
      return r.results.single.result!;
    } finally {
      _restoreCells();
      notifyListeners();
      _lockIfDue();
    }
  }

  final List<VoidCallback> _cells = [];

  /// Shows an edited row in [r]; Undo, or a lost connection, brings the old one back.
  void showEdited(PgResult r, int row, List<String?> now) {
    final old = r.rows[row];
    r.rows[row] = now;
    _cells.add(() => r.rows[row] = old);
    notifyListeners();
  }

  /// Without open changes on the server, edited cells would show what is not there.
  void _restoreCells() {
    if (pending) return;
    for (final back in _cells.reversed) {
      back();
    }
    _cells.clear();
  }

  static int _bestResult(RunOutcome r) {
    if (r.error != null) return r.results.length - 1;
    final i = r.results.lastIndexWhere((x) => x.result!.hasRows);
    return i < 0 ? r.results.length - 1 : i;
  }

  int _runs = 0;
  bool _stopping = false;

  /// The server drops a cancel that arrives before the statement starts, so this asks again until it stops.
  Future<void> cancel() async {
    final c = console, mine = _runs;
    if (c == null || _stopping) return;
    _stopping = true;
    try {
      for (var i = 0; i < 20 && c.running && mine == _runs; i++) {
        await c.cancel();
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }
    } catch (e) {
      if (c.running) say('The query could not be stopped: $e');
    } finally {
      _stopping = false;
    }
  }

  Future<void> explain({required bool analyze}) async {
    final c = console, t = tab;
    if (c == null || c.running) return;
    _runs++;
    t
      ..showResults = true
      ..outcome = null
      ..failure = null
      ..plan = null;
    final f = c.explain(runText, analyze: analyze);
    notifyListeners();
    try {
      t.plan = await f;
    } on FormatException catch (e) {
      t.failure = e.message;
    } catch (e) {
      t.failure = '$e';
    }
    notifyListeners();
  }

  Future<void> commit() => _end((c) async {
    await c.commit();
    _cells.clear();
  }, 'Changes committed');
  Future<void> undo() => _end((c) => c.undo(), 'Changes undone');

  Future<void> _end(Future<void> Function(Console) f, String done) async {
    final c = console;
    if (c == null || c.running) return;
    try {
      await f(c);
      say(done);
      for (final t in tabs) {
        if (t.outcome?.wrote ?? false) t.showResults = false;
      }
      unawaited(reload());
    } catch (e) {
      tab
        ..failure = '$e'
        ..outcome = null
        ..showResults = true;
    }
    _restoreCells();
    notifyListeners();
    _lockIfDue();
  }

  List<(String, String)> get savedPairs => [for (final q in store.saved) (q.title, q.sql)];
  List<String> get goodHistory => [
    for (final h in store.history.take(100))
      if (h.ok) h.sql,
  ];

  String get word {
    final v = tab.text.value, at = cursor;
    return RegExp(r'[A-Za-z_]\w*$').stringMatch(v.text.substring(0, at)) ?? '';
  }

  int get cursor {
    final v = tab.text.value;
    return v.selection.isValid ? v.selection.extentOffset : v.text.length;
  }

  List<Idea> get ideas {
    final text = tab.text.text;
    if (!store.ideas || text.length > 5000 || text.substring(cursor).trim().isNotEmpty) return const [];
    return ideasFor(text, word, catalog, saved: savedPairs, history: goodHistory);
  }

  List<WordHint> get words => tab.text.text.length > 20000 ? const [] : wordsFor(tab.text.text, cursor, word, catalog.tables);

  /// Puts [text] at the cursor in place of [back] typed characters; `()` and `''` leave the cursor inside.
  void insert(String text, {int back = 0}) {
    final v = tab.text.value, at = cursor;
    final start = v.selection.isValid && !v.selection.isCollapsed ? v.selection.start : at - back;
    final end = v.selection.isValid && !v.selection.isCollapsed ? v.selection.end : at;
    final inside = text == '()' || text == "''" ? 1 : text.length;
    tab.text.value = TextEditingValue(
      text: v.text.replaceRange(start, end, text),
      selection: TextSelection.collapsed(offset: start + inside),
    );
    notifyListeners();
  }
}
