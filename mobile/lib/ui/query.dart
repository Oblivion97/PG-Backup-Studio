/// The query console: tabs, editor, suggestions, results.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app.dart';
import '../core/ask.dart';
import '../core/store.dart';
import '../core/suggest.dart';
import '../pg/catalog.dart';
import '../pg/sql.dart';
import 'editor.dart';
import 'grid.dart';
import 'kit.dart';
import 'table.dart';

const _keys = ['SELECT ', 'FROM ', 'WHERE ', 'JOIN ', '*', ',', '.', '()', "''", '=', '<', '>', ';', '_', 'GROUP BY ', 'ORDER BY ', 'LIMIT '];

class QueryPage extends StatefulWidget {
  const QueryPage(this.app, {super.key});
  final AppState app;
  @override
  State<QueryPage> createState() => _QueryPageState();
}

class _QueryPageState extends State<QueryPage> {
  AppState get app => widget.app;
  final focus = FocusNode();

  @override
  void initState() {
    super.initState();
    focus.addListener(() => app.update(() => app.typing = focus.hasFocus));
  }

  @override
  void dispose() {
    focus.dispose();
    app.typing = false;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = app.tab, low = lowScreen(context), tight = app.typing && roomAboveKeyboard(context) < 480;
    return Column(
      children: [
        // On its side a phone has little height, so the tabs and the buttons share one row.
        if (!low && !tight)
          _tabs()
        else if (!app.typing)
          Row(
            children: [
              Expanded(child: _tabs()),
              _actions(t, low: true),
            ],
          ),
        Expanded(
          key: const ValueKey('work'),
          child: t.showResults ? _results(t) : SqlEditor(key: ObjectKey(t), controller: t.text, focus: focus),
        ),
        if (app.pending && !app.typing)
          Container(
            color: C.txBg,
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: low ? 4 : 10),
            child: Row(
              children: [
                Expanded(child: Btn('Undo changes', app.running ? null : app.undo, color: C.bg)),
                const SizedBox(width: 8),
                Expanded(
                  child: Btn('Commit', app.running ? null : app.commit, color: C.commit, textColor: Colors.white),
                ),
              ],
            ),
          ),
        if (app.typing) ListenableBuilder(listenable: t.text, builder: (_, _) => _typingPanel(t)) else if (!low) _actions(t),
      ],
    );
  }

  Widget _tabs() => Container(
    height: 46,
    decoration: const BoxDecoration(
      color: C.panel,
      border: Border(bottom: BorderSide(color: C.line)),
    ),
    child: ListView(
      scrollDirection: Axis.horizontal,
      children: [
        for (final (i, t) in app.tabs.indexed)
          Semantics(
            selected: i == app.tabIndex,
            button: true,
            child: InkWell(
              onTap: () => i == app.tabIndex ? _tabMenu(i) : app.update(() => app.tabIndex = i),
              onLongPress: () => _tabMenu(i),
              child: Container(
                constraints: const BoxConstraints(maxWidth: 200),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: i == app.tabIndex ? C.bg : null,
                  border: Border(bottom: BorderSide(width: 2, color: i == app.tabIndex ? C.link : Colors.transparent)),
                ),
                child: Center(
                  widthFactor: 1,
                  child: Text(
                    t.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, fontWeight: i == app.tabIndex ? FontWeight.w600 : FontWeight.w500, color: i == app.tabIndex ? C.text : C.dim),
                  ),
                ),
              ),
            ),
          ),
        IconButton(
          tooltip: 'New query',
          onPressed: () => app.update(() {
            app.tabs.add(QueryTab('Query ${app.tabs.length + 1}', ''));
            app.tabIndex = app.tabs.length - 1;
          }),
          icon: const Icon(Icons.add, color: C.dim, size: 22),
        ),
      ],
    ),
  );

  void _tabMenu(int i) {
    final name = TextEditingController(text: app.tabs[i].title);
    openSheet<void>(
      context,
      'Query tab',
      (_, _) => [Field('Name', controller: name, code: false)],
      foot: (context, _) => [
        Row(
          children: [
            Btn.danger('Close tab', () {
              Navigator.pop(context);
              app.closeTab(i);
            }, height: 52),
            const SizedBox(width: 8),
            Expanded(
              child: Btn.main('Keep name', () {
                if (name.text.trim().isNotEmpty) app.update(() => app.tabs[i].title = name.text.trim());
                Navigator.pop(context);
              }),
            ),
          ],
        ),
      ],
    );
  }

  Widget _actions(QueryTab t, {bool low = false}) => Container(
    width: low ? 330 : null,
    padding: low ? const EdgeInsets.fromLTRB(8, 0, 8, 0) : const EdgeInsets.fromLTRB(12, 10, 12, 10),
    decoration: low
        ? null
        : const BoxDecoration(
            border: Border(top: BorderSide(color: C.line)),
          ),
    child: Row(
      children: [
        Btn('Ask', () => openAsk(context, app), height: low ? 44 : 52),
        const SizedBox(width: 8),
        Btn('Tools', () => openTools(context, app), height: low ? 44 : 52),
        const SizedBox(width: 8),
        Expanded(
          child: app.running
              ? Btn('Cancel', app.cancel, color: C.red, textColor: Colors.white, height: low ? 44 : 52, size: 17)
              : Btn.main(t.showResults ? 'Run again' : 'Run', () => runQuery(context, app), height: low ? 44 : 52, size: 17),
        ),
      ],
    ),
  );

  Widget _typingPanel(QueryTab t) {
    final ideas = app.ideas, words = app.words;
    // The less room the keyboard leaves, the fewer ideas: the editor comes first.
    final room = roomAboveKeyboard(context),
        most = room < 480
            ? 0
            : room < 520
            ? 1
            : room < 600
            ? 2
            : 3;
    final wordKeys = [
      for (final h in words)
        _Key(
          onTap: () => app.insert(h.kind == 'function' ? '${h.text}(' : '${h.text} ', back: h.text.startsWith(' ') ? 0 : app.word.length),
          child: Row(
            children: [
              Letter(h.kind),
              const SizedBox(width: 8),
              Text(h.text.trim(), style: mono),
            ],
          ),
        ),
    ];
    final signKeys = [
      for (final k in _keys)
        _Key(
          onTap: () => app.insert(k),
          child: Text(
            k == '()'
                ? '( )'
                : k == "''"
                ? "' '"
                : k.trim(),
            style: mono,
          ),
        ),
    ];
    void run() {
      focus.unfocus();
      runQuery(context, app);
    }

    if (room < 480) {
      return TextFieldTapRegion(
        child: Container(
          color: C.panel,
          padding: const EdgeInsets.only(top: 6),
          child: Row(
            children: [
              Expanded(child: _strip([...wordKeys, ...signKeys])),
              Padding(padding: const EdgeInsets.only(bottom: 6), child: Btn('Done', focus.unfocus, height: 44)),
              const SizedBox(width: 6),
              Padding(padding: const EdgeInsets.only(right: 8, bottom: 6), child: Btn.main('Run', run, height: 44)),
            ],
          ),
        ),
      );
    }
    return TextFieldTapRegion(
      child: Container(
        color: C.panel,
        padding: const EdgeInsets.only(top: 6, bottom: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (ideas.isNotEmpty)
              Container(
                margin: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(color: C.ideaBg, borderRadius: BorderRadius.circular(8)),
                foregroundDecoration: BoxDecoration(
                  border: Border.all(color: C.line2),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  children: [
                    for (final (i, q) in ideas.take(most).indexed)
                      InkWell(
                        onTap: () => _take(t, q),
                        child: Container(
                          width: double.infinity,
                          constraints: const BoxConstraints(minHeight: 50),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                          decoration: BoxDecoration(
                            color: i == 0 ? C.idea : null,
                            border: const Border(bottom: BorderSide(color: C.line)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(q.label, style: const TextStyle(fontSize: 13, color: Color(0xffbcc2cd))),
                              Text(q.show, maxLines: 1, overflow: TextOverflow.ellipsis, style: mono.copyWith(height: 1.4)),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            if (words.isNotEmpty) _strip(wordKeys),
            _strip(signKeys),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  SizedBox(width: 96, child: Btn('Done', focus.unfocus, height: 46)),
                  const SizedBox(width: 8),
                  Expanded(child: Btn.main('Run', run, height: 46)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _take(QueryTab t, Idea q) {
    final end = q.full.length - (q.full.endsWith("''") ? 1 : 0);
    t.text.value = TextEditingValue(
      text: q.full,
      selection: TextSelection.collapsed(offset: end),
    );
    app.update();
  }

  Widget _strip(List<Widget> items) => SizedBox(
    height: 50 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6),
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(width: 6),
      itemBuilder: (_, i) => items[i],
    ),
  );

  // ---------------------------------------------------------------- results

  Widget _results(QueryTab t) {
    final cur = t.current, r = cur?.result, many = t.outcome?.results.length ?? 0;
    final low = lowScreen(context);
    return Column(
      children: [
        if (!low || r == null || !r.hasRows)
          InkWell(
            onTap: () => app.update(() => t.showResults = false),
            child: Container(
              constraints: BoxConstraints(minHeight: low ? 44 : 56),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: C.line)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      flat(t.text.text),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: mono.copyWith(fontSize: 13, color: C.dim),
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Text(
                    'Edit SQL',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.link),
                  ),
                ],
              ),
            ),
          ),
        if (many > 1)
          SizedBox(
            height: 52,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              children: [
                for (var i = 0; i < many; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Choice(
                      '${i + 1}  ${splitSql(t.outcome!.results[i].sql).first.first}',
                      i == t.shown,
                      () => app.update(() {
                        t
                          ..shown = i
                          ..sort = null
                          ..chartColumn = null;
                      }),
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: app.running
              ? const Center(
                  child: Text('Running…', style: TextStyle(color: C.dim)),
                )
              : t.failure != null
              ? _message('Did not run', [Text(t.failure!, style: const TextStyle(color: C.error))])
              : t.plan != null
              ? _plan(t.plan!)
              : cur == null
              ? _message('Not run yet', const [Text('Tap Run.', style: TextStyle(color: C.dim))])
              : cur.error != null
              ? _error(t)
              : r!.hasRows
              ? _table(t)
              : _done(t),
        ),
      ],
    );
  }

  Widget _message(String title, List<Widget> more) => LayoutBuilder(
    builder: (_, box) => SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: box.maxHeight),
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontSize: 24, height: 1.2, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              ...more,
            ],
          ),
        ),
      ),
    ),
  );

  Widget _error(QueryTab t) {
    final cur = t.current!, e = cur.error!, at = cur.errorOffset;
    return _message('Error', [
      SelectableText(e.message, style: const TextStyle(color: C.error, fontSize: 16)),
      if (e.detail != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(e.detail!, style: dim14),
        ),
      if (e.hint != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(e.hint!, style: dim14),
        ),
      const SizedBox(height: 12),
      Text(
        '${app.pending
            ? 'This run changed nothing. Your earlier changes are still open.'
            : t.outcome!.savedNow
            ? 'The statement did not finish.'
            : 'Nothing was changed.'} Code ${e.code}.',
        style: dim14,
      ),
      if (at != null)
        LinkBtn('Show in the SQL', () {
          final base = (t.runStart < 0 ? 0 : t.runStart) + at;
          app.update(() => t.showResults = false);
          t.text.selection = TextSelection.collapsed(offset: base.clamp(0, t.text.text.length));
          WidgetsBinding.instance.addPostFrameCallback((_) => focus.requestFocus());
        }),
    ]);
  }

  Widget _done(QueryTab t) {
    final o = t.outcome!, n = o.changedRows;
    final notices = [for (final r in o.results) ...?r.result?.notices];
    return _message(app.pending && o.wrote ? 'Changed, not saved yet' : 'Done', [
      Text(
        [
          if (n > 0 || t.current!.result!.changed != null) '${count(n)} changed.' else '${t.current!.result!.tag}.',
          if (app.pending && o.wrote) 'Check the result with another query, then commit or undo. After 15 idle minutes the server undoes it.' else if (o.savedNow) 'This kind of statement is saved at once.',
        ].join(' '),
        style: const TextStyle(color: C.dim),
      ),
      for (final x in notices)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(x, style: mono.copyWith(fontSize: 13, color: C.dim)),
        ),
    ]);
  }

  Widget _plan(String text) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
        child: Row(
          children: [
            const Expanded(child: Text('Plan', style: bold)),
            LinkBtn('Copy', () {
              Clipboard.setData(ClipboardData(text: text));
              app.say('Plan copied');
            }),
          ],
        ),
      ),
      Expanded(
        child: SingleChildScrollView(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Text(text, style: mono.copyWith(fontSize: 13)),
          ),
        ),
      ),
    ],
  );

  Widget _table(QueryTab t) {
    final cur = t.current!, r = cur.result!, order = sortRows(r, t.sort, t.desc);
    return Column(
      children: [
        Padding(
          padding: lowScreen(context) ? const EdgeInsets.fromLTRB(12, 0, 8, 2) : const EdgeInsets.fromLTRB(12, 8, 8, 8),
          child: Row(
            children: [
              Segments(const ['Table', 'Chart'], t.chart ? 1 : 0, (i) => app.update(() => t.chart = i == 1)),
              const SizedBox(width: 10),
              Expanded(child: Text('${r.truncated ? 'First ' : ''}${count(r.rows.length)}, ${digits(cur.ms)} ms', style: dim14)),
              if (lowScreen(context)) LinkBtn('Edit SQL', () => app.update(() => t.showResults = false)),
              LinkBtn('Share', () => openShare(context, app, t)),
            ],
          ),
        ),
        const Divider(height: 1, color: C.line),
        Expanded(
          child: t.chart
              ? ResultChart(result: r, order: order, column: t.chartColumn, onColumn: (i) => app.update(() => t.chartColumn = i))
              : DataGrid(
                  key: ObjectKey(r),
                  heads: [for (final c in r.columns) c.name],
                  right: [for (final c in r.columns) c.isNumber],
                  rows: order.length,
                  cell: (row, col) => GridCell(r.rows[order[row]][col], color: col == 0 ? C.link : C.text, strong: col == 0),
                  arrow: (c) => c != t.sort ? '' : (t.desc ? ' ↓' : ' ↑'),
                  onHead: (c) => app.update(() {
                    // Highest first, then lowest first, then the server's order.
                    if (t.sort != c) {
                      t.desc = r.columns[c].isNumber;
                      t.sort = c;
                    } else if (t.desc == r.columns[c].isNumber) {
                      t.desc = !t.desc;
                    } else {
                      t.sort = null;
                    }
                  }),
                  onRow: (i) => _openRow(t, order, i),
                  footer: order.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.all(28),
                          child: Text(
                            'No rows match.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: C.dim),
                          ),
                        )
                      : r.truncated
                      ? Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text('There are more rows. Change the row limit in Tools to see up to 10,000.', style: dim14),
                        )
                      : null,
                ),
        ),
      ],
    );
  }

  void _openRow(QueryTab t, List<int> order, int start) {
    final r = t.current!.result!;
    var i = start;
    openSheet<void>(
      context,
      'Row',
      (context, set) => [
        Text('${digits(i + 1)} of ${digits(order.length)}', style: dim14),
        for (final (c, col) in r.columns.indexed)
          ListRow(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(col.name, style: mono.copyWith(fontSize: 13, color: C.dim)),
                SelectableText(r.rows[order[i]][c] ?? 'NULL', style: TextStyle(fontSize: 17, color: r.rows[order[i]][c] == null ? C.faint : C.text)),
              ],
            ),
          ),
      ],
      foot: (context, set) => [
        Row(
          children: [
            Expanded(child: Btn('Previous', i == 0 ? null : () => set(() => i--), height: 50, padding: 6)),
            const SizedBox(width: 8),
            Expanded(
              child: Btn(
                'Copy JSON',
                () {
                  final list = toJsonText(r.columns, [r.rows[order[i]]]);
                  Clipboard.setData(ClipboardData(text: list));
                  Navigator.pop(context);
                  app.say('Row copied as JSON');
                },
                height: 50,
                padding: 6,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: Btn('Next', i == order.length - 1 ? null : () => set(() => i++), height: 50, padding: 6)),
          ],
        ),
      ],
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({required this.onTap, required this.child});
  final VoidCallback onTap;
  final Widget child;
  @override
  Widget build(BuildContext context) => Material(
    color: C.button,
    borderRadius: BorderRadius.circular(8),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Container(constraints: const BoxConstraints(minWidth: 42), padding: const EdgeInsets.symmetric(horizontal: 10), alignment: Alignment.center, child: child),
    ),
  );
}

// ------------------------------------------------------------------ running, with the questions it may need

Future<void> runQuery(BuildContext context, AppState app, {String? sql}) async {
  final text = sql ?? app.runText;
  List<SqlStatement> list;
  try {
    list = splitSql(text);
  } on FormatException catch (e) {
    return app.say(e.message);
  }
  if (list.isEmpty) return app.say('Type a query first');
  final writes = list.where(isWrite).toList();
  if (writes.isNotEmpty && !list.any(isTxControl)) {
    if (!app.canEdit && !(await _askUnlock(context, app))) return;
    if (!context.mounted) return;
    final risks = {for (final s in writes) riskOf(s)}.nonNulls.toList();
    if ((app.env == Env.production || risks.isNotEmpty) && !(await _guard(context, app, text.trim(), risks, list.any(runsAlone)))) return;
  }
  // The server found a change that the text did not show, such as a function that writes.
  if (await app.run(text) && context.mounted && await _askUnlock(context, app)) await app.run(text);
}

Future<bool> _askUnlock(BuildContext context, AppState app) async =>
    await openSheet<bool>(
      context,
      '${app.env.label} is read only',
      (_, _) => const [Text('This statement changes data. Turn on editing for this connection first.', style: TextStyle(color: C.dim)), SizedBox(height: 8)],
      foot: (context, _) => [
        Btn(
          app.env == Env.production ? 'Allow changes for 10 minutes' : 'Allow changes',
          () {
            app.unlock();
            Navigator.pop(context, true);
          },
          color: C.red,
          textColor: Colors.white,
          height: 52,
        ),
      ],
    ) ??
    false;

Future<bool> _guard(BuildContext context, AppState app, String sql, List<String> risks, bool alone) async {
  var typed = '';
  final all = risks.any((r) => r.startsWith('There is no WHERE'));
  return await openSheet<bool>(
        context,
        all ? 'This affects every row' : 'Run this change?',
        (context, set) => [
          Text(
            [...risks, if (risks.isEmpty) 'It changes ${app.env.label}.', alone ? 'It is saved at once and cannot be undone.' : 'You can still undo before you commit.'].join(' '),
            style: const TextStyle(color: C.dim),
          ),
          const SizedBox(height: 12),
          CodeBox(sql, danger: true),
          const SizedBox(height: 14),
          Field('Type ${app.server!.database} to run it', onChanged: (v) => set(() => typed = v)),
        ],
        foot: (context, _) => [Btn('Run on ${app.env.label}', typed.trim() == app.server!.database ? () => Navigator.pop(context, true) : null, color: C.red, textColor: Colors.white, height: 52)],
      ) ??
      false;
}

// ------------------------------------------------------------------ sheets

void openShare(BuildContext context, AppState app, QueryTab t) {
  final r = t.current!.result!, rows = [for (final i in sortRows(r, t.sort, t.desc)) r.rows[i]];
  final name = t.title.replaceAll(RegExp(r'[^\w-]+'), '_');
  Widget row(String label, Future<void> Function() go, String done) => ListRow(
    onTap: () async {
      Navigator.pop(context);
      try {
        await go();
        if (done.isNotEmpty) app.say(done);
      } catch (e) {
        app.say('Sharing did not work: $e');
      }
    },
    child: Text(label, style: const TextStyle(fontWeight: FontWeight.w500)),
  );
  openSheet<void>(
    context,
    'Share ${count(rows.length)}',
    (_, _) => [
      if (r.truncated) const Text('Only the rows shown here are shared, not the whole result.', style: dim14),
      row('CSV file', () => app.store.native.share('$name.csv', 'text/csv', toCsv(r.columns, rows)), ''),
      row('JSON file', () => app.store.native.share('$name.json', 'application/json', toJsonText(r.columns, rows)), ''),
      row('Copy as CSV', () => Clipboard.setData(ClipboardData(text: toCsv(r.columns, rows))), 'Copied as CSV'),
      row('Copy the SQL', () => Clipboard.setData(ClipboardData(text: t.text.text)), 'SQL copied'),
    ],
  );
}

void openTools(BuildContext context, AppState app) {
  const limits = [100, 1000, 10000], times = [30, 60, 300, 0];
  final s = app.store;
  T next<T>(List<T> list, T v) => list[(list.indexOf(v) + 1) % list.length];
  openSheet<void>(context, 'Query tools', (context, set) {
    Widget row(String label, String value, VoidCallback go) => ListRow(
      onTap: go,
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: const TextStyle(fontWeight: FontWeight.w500)),
          ),
          Text(
            value,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.link),
          ),
        ],
      ),
    );
    void close(VoidCallback go) {
      Navigator.pop(context);
      go();
    }

    void change(VoidCallback go) {
      set(go);
      s.save();
      app.update();
    }

    return [
      row('Save this query', '', () => close(() => _save(context, app))),
      row('Explain plan', '', () => close(() => app.explain(analyze: false))),
      row('Explain and time it', '', () => close(() => app.explain(analyze: true))),
      row(
        'Format SQL',
        '',
        () => close(
          () => app.update(() {
            final t = app.tab;
            t.text.value = TextEditingValue(text: formatSql(t.text.text), selection: const TextSelection.collapsed(offset: 0));
            t.showResults = false;
          }),
        ),
      ),
      row('Suggest queries while typing', s.ideas ? 'On' : 'Off', () => change(() => s.ideas = !s.ideas)),
      row('Row limit', count(s.rowLimit), () => change(() => s.rowLimit = next(limits, s.rowLimit))),
      row('Stop queries after', switch (s.timeoutS) {
        0 => 'Never',
        30 => '30 s',
        final x => '${x ~/ 60} min',
      }, () => change(() => s.timeoutS = next(times, s.timeoutS))),
      row(
        'Clear history',
        '',
        () => close(() {
          s.history.clear();
          s.save();
          app.say('History cleared');
        }),
      ),
    ];
  });
}

void _save(BuildContext context, AppState app) {
  final t = app.tab;
  if (t.text.text.trim().isEmpty) return app.say('Type a query first');
  final name = TextEditingController(text: t.title);
  openSheet<void>(
    app.navigator.currentContext!,
    'Save query',
    (_, _) => [Field('Name', controller: name, code: false, autofocus: true)],
    foot: (context, _) => [
      Btn.main('Save', () {
        final title = name.text.trim();
        if (title.isEmpty) return;
        final old = app.store.saved.where((q) => q.title == title).firstOrNull;
        old == null ? app.store.saved.add(SavedQuery(title, t.text.text)) : old.sql = t.text.text;
        app.store.save();
        t.title = title;
        Navigator.pop(context);
        app.say(old == null ? 'Saved' : 'Saved again');
      }),
    ],
  );
}

void openAsk(BuildContext context, AppState app, {String question = ''}) {
  final q = TextEditingController(text: question), key = TextEditingController();
  String? error;
  var busy = false;
  bool? hasKey;
  final from = app.server;
  openSheet<void>(
    context,
    'Ask in plain words',
    (context, set) {
      if (hasKey == null) {
        app.store.native.readSecret(askSecret).then((k) {
          if (context.mounted) set(() => hasKey = k != null);
        });
      }
      return [
        Field('What do you want to know?', controller: q, lines: 3, code: false),
        const SizedBox(height: 10),
        if (hasKey == false) ...[
          Field('Your Claude API key', controller: key, secret: true, hint: 'sk-ant-…'),
          const SizedBox(height: 10),
          const Text('The key is kept in the phone’s secure storage. Your Claude Console account pays for each question.', style: dim14),
          const SizedBox(height: 10),
        ],
        const Text('Sends your question with table and column names to Anthropic. Rows never leave the phone. You review the SQL before it runs.', style: dim14),
        if (hasKey ?? false)
          Align(
            alignment: Alignment.centerLeft,
            child: LinkBtn('Remove the API key', () async {
              await app.store.native.writeSecret(askSecret, null);
              if (context.mounted) set(() => hasKey = false);
            }),
          ),
      ];
    },
    foot: (context, set) => [
      ErrorLine(error),
      Btn.main(
        busy ? 'Writing…' : 'Write the SQL',
        busy || hasKey == null
            ? null
            : () async {
                if (app.server == null) return set(() => error = 'Connect to a server first.');
                if (q.text.trim().isEmpty) return set(() => error = 'Type a question first.');
                if (hasKey == false && key.text.trim().isEmpty) return set(() => error = 'Enter an API key first.');
                set(() {
                  busy = true;
                  error = null;
                });
                try {
                  final k = hasKey! ? (await app.store.native.readSecret(askSecret))! : key.text.trim();
                  final sql = await askForSql(k, q.text.trim(), app.catalog);
                  if (!hasKey!) await app.store.native.writeSecret(askSecret, k);
                  if (!context.mounted || app.server != from) return;
                  Navigator.pop(context);
                  app.openTab('From question', sql);
                } catch (e) {
                  if (context.mounted) {
                    set(() {
                      busy = false;
                      error = '$e';
                    });
                  }
                }
              },
      ),
    ],
  );
}

void openSearch(BuildContext context, AppState app) {
  var q = '';
  openSheet<void>(context, 'Find anything', (context, set) {
    void close(VoidCallback go) {
      Navigator.pop(context);
      go();
    }

    final nav = app.navigator;
    final all = <(String, String, VoidCallback)>[
      for (final t in app.catalog.tables) (t.label, t.isTable ? 'Table' : 'View', () => openTable(nav.currentContext!, app, t)),
      for (final t in app.catalog.tables)
        for (final c in t.columns) ('${t.label}.${c.name}', 'Column', () => openTable(nav.currentContext!, app, t, structure: true)),
      for (final x in app.store.saved) (x.title, 'Saved query', () => app.openTab(x.title, x.sql)),
      for (final x in app.store.history) (flat(x.sql), 'History', () => app.openTab('From history', x.sql)),
      ('Start a new table', 'Action', () => openNewTable(nav.currentContext!, app)),
      ('Ask in plain words', 'Action', () => openAsk(nav.currentContext!, app)),
      ('Query tools', 'Action', () => openTools(nav.currentContext!, app)),
      for (final s in app.store.servers) ('Connect to ${s.name}', s.env.label, () => connectTo(nav.currentContext!, app, s)),
    ];
    final low = q.trim().toLowerCase();
    final found = all.where((x) => x.$1.toLowerCase().contains(low)).take(30).toList();
    return [
      Field('Tables, columns, queries and actions', autofocus: true, onChanged: (v) => set(() => q = v)),
      const SizedBox(height: 8),
      for (final (name, where, go) in found)
        ListRow(
          minHeight: 50,
          onTap: () => close(go),
          child: Row(
            children: [
              Expanded(
                child: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: mono),
              ),
              const SizedBox(width: 12),
              Text(where, style: dim14),
            ],
          ),
        ),
      if (found.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Text('Nothing matches. Try part of a table or column name.', style: TextStyle(color: C.dim)),
        ),
    ];
  });
}

// ------------------------------------------------------------------ connecting

Future<void> connectTo(BuildContext context, AppState app, Server s) async {
  if (app.pending) return app.say('Commit or undo your changes first');
  String? typed;
  while (true) {
    try {
      return await app.connect(s, password: typed);
    } on PasswordNeeded catch (e) {
      if (!context.mounted) return;
      typed = await _askPassword(context, app, e);
      if (typed == null) return;
    }
  }
}

Future<String?> _askPassword(BuildContext context, AppState app, PasswordNeeded need) {
  final pw = TextEditingController();
  var keep = false;
  return openSheet<String>(
    context,
    'Password for ${need.server.name}',
    (context, set) => [
      if (need.wrong) const ErrorLine('The server did not accept the password.'),
      Field('Password of ${need.server.user}', controller: pw, secret: true, autofocus: true),
      Tick('Remember it on this phone', keep, (v) => set(() => keep = v)),
    ],
    foot: (context, _) => [
      Btn.main('Connect', () async {
        if (keep) await app.store.native.writeSecret('server.${need.server.id}', pw.text);
        if (context.mounted) Navigator.pop(context, pw.text);
      }),
    ],
  );
}
