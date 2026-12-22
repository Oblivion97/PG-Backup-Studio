/// The query console: tabs, editor, suggestions, results.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app.dart';
import '../core/draft.dart';
import '../core/origin.dart';
import '../core/store.dart';
import '../core/suggest.dart';
import '../pg/catalog.dart';
import '../pg/sql.dart';
import '../pg/wire.dart';
import 'editor.dart';
import 'grid.dart';
import 'glass.dart';
import 'icons.dart';
import 'kit.dart';
import 'liquid.dart';
import 'row_fields.dart';
import 'settings.dart';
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
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
      child: Column(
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
            child: Tide(
              t.showResults ? 1 : 0,
              upright: true,
              child: t.showResults
                  ? _results(t)
                  : Solid(
                      whole: tight || low,
                      child: SqlEditor(key: ObjectKey(t), controller: t.text, focus: focus),
                    ),
            ),
          ),
          if (app.pending && !app.typing)
            Container(
              decoration: BoxDecoration(color: C.txBg, borderRadius: BorderRadius.circular(low ? 0 : Glass.round(24, 0))),
              margin: low ? EdgeInsets.zero : const EdgeInsets.fromLTRB(10, 8, 10, 0),
              padding: EdgeInsets.symmetric(horizontal: 10, vertical: low ? 4 : 8),
              child: Row(
                children: [
                  Expanded(
                    child: Btn('Undo changes', app.running ? null : app.undo, color: C.bg, icon: Ic.undo),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Btn('Commit', app.running ? null : app.commit, color: C.commit, textColor: Colors.white, icon: Ic.check),
                  ),
                ],
              ),
            ),
          if (app.typing) ListenableBuilder(listenable: t.text, builder: (_, _) => _typingPanel(t)) else if (!low) _actions(t),
        ],
      ),
    );
  }

  Widget _tabs() => SizedBox(
    height: 46,
    child: ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      children: [
        for (final (i, t) in app.tabs.indexed)
          Semantics(
            selected: i == app.tabIndex,
            button: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(Glass.round(19, 8)),
              onTap: () => i == app.tabIndex ? _tabMenu(i) : app.update(() => app.tabIndex = i),
              onLongPress: () => _tabMenu(i),
              child: Container(
                constraints: const BoxConstraints(maxWidth: 200),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                margin: const EdgeInsets.symmetric(vertical: 4),
                decoration: BoxDecoration(color: i == app.tabIndex ? C.button : null, borderRadius: BorderRadius.circular(Glass.round(19, 8))),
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
        IconBtn(
          tooltip: 'New query',
          onPressed: () => app.update(() {
            app.tabs.add(QueryTab('Query ${app.tabs.length + 1}', ''));
            app.tabIndex = app.tabs.length - 1;
          }),
          icon: const AppIcon(Ic.add),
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
    width: low ? 260 : null,
    padding: low ? const EdgeInsets.fromLTRB(8, 0, 8, 0) : const EdgeInsets.fromLTRB(12, 10, 12, 10),
    child: Row(
      children: [
        Btn('Tools', () => openTools(context, app), height: low ? 44 : 52, icon: Ic.tools),
        const SizedBox(width: 8),
        Expanded(
          child: app.running
              ? Btn('Cancel', app.cancel, icon: Ic.stop, color: C.red, textColor: Colors.white, height: low ? 44 : 52, size: 17)
              : Btn.main(t.showResults ? 'Run again' : 'Run', () => runQuery(context, app), height: low ? 44 : 52, size: 17, icon: Ic.play),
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
          color: Glass.on ? null : C.panel,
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
        color: Glass.on ? null : C.panel,
        padding: const EdgeInsets.only(top: 6, bottom: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (ideas.isNotEmpty)
              Container(
                margin: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(color: C.ideaBg, borderRadius: BorderRadius.circular(Glass.round(14, 8))),
                foregroundDecoration: BoxDecoration(
                  border: Border.all(color: C.line2),
                  borderRadius: BorderRadius.circular(Glass.round(14, 8)),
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
                            border: Border(bottom: BorderSide(color: C.line)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(q.label, style: TextStyle(fontSize: 13, color: C.ideaLabel)),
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
                  Expanded(child: Btn.main('Run', run, height: 46, icon: Ic.play)),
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
              decoration: BoxDecoration(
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
                  Text(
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
              ? Center(
                  child: Text('Running…', style: TextStyle(color: C.dim)),
                )
              : t.failure != null
              ? _message('Did not run', [Text(t.failure!, style: TextStyle(color: C.error))])
              : t.plan != null
              ? _plan(t.plan!)
              : cur == null
              ? _message('Not run yet', [Text('Tap Run.', style: TextStyle(color: C.dim))])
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
      SelectableText(e.message, style: TextStyle(color: C.error, fontSize: 16)),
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
          if (app.pending && o.wrote)
            'Check the result with another query, then commit or undo. After 15 idle minutes the server undoes it.'
          else if (o.savedNow)
            'This kind of statement is saved at once.',
        ].join(' '),
        style: TextStyle(color: C.dim),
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
              Expanded(
                child: Text('${r.truncated ? 'First ' : ''}${count(r.rows.length)}, ${digits(cur.ms)} ms', maxLines: 2, overflow: TextOverflow.ellipsis, style: dim14),
              ),
              if (lowScreen(context)) LinkBtn('Edit SQL', () => app.update(() => t.showResults = false)),
              LinkBtn('Share', () => openShare(context, app, t), icon: Ic.share),
            ],
          ),
        ),
        Expanded(
          child: Solid(
            whole: lowScreen(context),
            child: Tide(
              t.chart ? 1 : 0,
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
                          ? Padding(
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
                              child: Text('There are more rows. Change the row limit in Settings to see up to 10,000.', style: dim14),
                            )
                          : null,
                    ),
            ),
          ),
        ),
      ],
    );
  }

  void _openRow(QueryTab t, List<int> order, int start) {
    final r = t.current!.result!, sources = rowSources(r, app.catalog);
    var i = start, busy = false;
    RowSource? from;
    RowForm? form;
    String? error;
    var differs = false;

    Future<void> edit(BuildContext context, StateSetter set, RowSource s) async {
      if (!app.canEdit && !(await _askUnlock(context, app, 'Turn on editing for this connection first.'))) return;
      if (!context.mounted) return;
      set(() {
        busy = true;
        error = null;
      });
      try {
        final shown = r.rows[order[i]], now = await app.runForRow(s.select(shown));
        if (now.rows.isEmpty) throw PgError.message('This row is no longer in ${s.table.label}.');
        final draft = TableDraft(s.table, const []), row = now.rows.single;
        final orig = {for (final (n, c) in draft.columns.indexed) c.id: row[n]};
        differs = s.cells.entries.any((x) => shown[x.key] != row[s.table.columns.indexWhere((c) => c.name == x.value)]);
        from = s;
        form = RowForm(draft, orig, orig: orig);
      } catch (e) {
        error = '$e';
      }
      busy = false;
      if (context.mounted) set(() {});
    }

    Future<void> save(BuildContext context, StateSetter set) async {
      final s = from!, f = form!, p = f.problem();
      if (p != null) return set(() => error = p);
      final row = DraftRow('r', f.values, orig: f.orig);
      f.draft.rows
        ..clear()
        ..add(row);
      final changes = f.draft.changes();
      if (changes.isEmpty) return set(() => form = null);
      final sql = '${changes.single.sql}\nRETURNING *';
      if (!await _allowed(context, app, sql) || !context.mounted) return;
      set(() {
        busy = true;
        error = null;
      });
      try {
        final now = await app.runForRow(sql, oneRow: true);
        final after = {for (final (n, c) in now.columns.indexed) c.name: now.rows.single[n]};
        final before = {for (final c in f.columns) c.name: f.orig![c.id]};
        for (final (n, x) in r.rows.indexed.toList()) {
          if (s.keys.entries.any((k) => x[k.value] != before[k.key])) continue;
          // A cell that did not match the row belongs to another row of the same table.
          app.showEdited(r, n, [for (final (c, v) in x.indexed) s.cells.containsKey(c) && v == before[s.cells[c]] ? after[s.cells[c]] : v]);
        }
        if (context.mounted) Navigator.pop(context);
        app.say('Row changed. Commit to keep it.');
      } catch (e) {
        error = '$e';
        busy = false;
        if (context.mounted) set(() {});
      }
    }

    openSheet<void>(
      context,
      'Row',
      (context, set) => form != null
          ? [
              Text('From ${from!.table.label}', style: dim14),
              if (differs)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('Some values differ from the result: the row has changed since, or the query mixes rows. This is the row as it is now.', style: TextStyle(fontSize: 14, color: C.amber)),
                ),
              const SizedBox(height: 12),
              ...form!.fields(
                editable: !busy,
                change: (f) => set(() {
                  f();
                  error = null;
                }),
              ),
            ]
          : [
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
      foot: (context, set) {
        if (form != null) {
          return [
            ErrorLine(error),
            Row(
              children: [
                Expanded(
                  child: Btn(
                    'Cancel',
                    busy
                        ? app.cancel
                        : () => set(() {
                            form = null;
                            error = null;
                          }),
                    height: 52,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(child: Btn.main(busy ? 'Saving…' : 'Save', busy ? null : () => save(context, set))),
              ],
            ),
          ];
        }
        final here = [
          for (final s in sources.found)
            if (s.has(r.rows[order[i]])) s,
        ];
        return [
          ErrorLine(error),
          if (here.isEmpty)
            Text(sources.found.isEmpty ? sources.why : 'There is no ${sources.found.first.table.label} row behind this line.', style: dim14)
          else
            for (final (n, s) in here.indexed) ...[
              if (n > 0) const SizedBox(height: 8),
              Btn.main(
                busy
                    ? 'Loading…'
                    : here.length == 1
                    ? 'Edit row'
                    : 'Edit ${s.table.label}',
                busy || app.running ? null : () => edit(context, set, s),
              ),
            ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: Btn('Previous', i == 0 || busy ? null : () => set(() => i--), height: 50, padding: 6)),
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
              Expanded(child: Btn('Next', i == order.length - 1 || busy ? null : () => set(() => i++), height: 50, padding: 6)),
            ],
          ),
        ];
      },
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({required this.onTap, required this.child});
  final VoidCallback onTap;
  final Widget child;
  @override
  Widget build(BuildContext context) => Pressable(
    builder: (down) => Gloss(
      shape: BorderRadius.circular(14),
      strength: .7,
      sheen: .6,
      child: Material(
        color: C.button,
        borderRadius: BorderRadius.circular(Glass.round(14, 8)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onHighlightChanged: down,
          child: Container(constraints: const BoxConstraints(minWidth: 42), padding: const EdgeInsets.symmetric(horizontal: 10), alignment: Alignment.center, child: child),
        ),
      ),
    ),
  );
}

// ------------------------------------------------------------------ running, with the questions it may need

Future<void> runQuery(BuildContext context, AppState app, {String? sql}) async {
  final text = sql ?? app.runText;
  if (!await _allowed(context, app, text)) return;
  // The server found a change that the text did not show, such as a function that writes.
  if (await app.run(text) && context.mounted && await _askUnlock(context, app)) await app.run(text);
}

/// Asks what must be asked before [text] runs; false when it must not run.
Future<bool> _allowed(BuildContext context, AppState app, String text) async {
  List<SqlStatement> list;
  try {
    list = splitSql(text);
  } on FormatException catch (e) {
    app.say(e.message);
    return false;
  }
  if (list.isEmpty) {
    app.say('Type a query first');
    return false;
  }
  final writes = list.where(isWrite).toList();
  if (writes.isEmpty || list.any(isTxControl)) return true;
  if (!app.canEdit && !(await _askUnlock(context, app))) return false;
  if (!context.mounted) return false;
  final risks = {for (final s in writes) riskOf(s)}.nonNulls.toList();
  return (app.env != Env.production && risks.isEmpty) || await _guard(context, app, text.trim(), risks, list.any(runsAlone));
}

Future<bool> _askUnlock(BuildContext context, AppState app, [String why = 'This statement changes data. Turn on editing for this connection first.']) async =>
    await openSheet<bool>(
      context,
      '${app.env.label} is read only',
      (_, _) => [Text(why, style: TextStyle(color: C.dim)), SizedBox(height: 8)],
      foot: (context, _) => [
        Btn(
          app.env == Env.production ? 'Allow changes for ${app.store.editMinutes} minutes' : 'Allow changes',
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
            style: TextStyle(color: C.dim),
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
  Widget row(Ic icon, String label, Future<void> Function() go, String done) => ListRow(
    onTap: () async {
      Navigator.pop(context);
      try {
        await go();
        if (done.isNotEmpty) app.say(done);
      } catch (e) {
        app.say('Sharing did not work: $e');
      }
    },
    child: Row(
      children: [
        IconTile(icon),
        Expanded(
          child: Text(label, style: const TextStyle(fontWeight: FontWeight.w500)),
        ),
      ],
    ),
  );
  openSheet<void>(
    context,
    'Share ${count(rows.length)}',
    (_, _) => [
      if (r.truncated) Text('Only the rows shown here are shared, not the whole result.', style: dim14),
      row(Ic.share, 'CSV file', () => app.store.native.share('$name.csv', 'text/csv', toCsv(r.columns, rows)), ''),
      row(Ic.share, 'JSON file', () => app.store.native.share('$name.json', 'application/json', toJsonText(r.columns, rows)), ''),
      row(Ic.copy, 'Copy as CSV', () => Clipboard.setData(ClipboardData(text: toCsv(r.columns, rows))), 'Copied as CSV'),
      row(Ic.copy, 'Copy the SQL', () => Clipboard.setData(ClipboardData(text: t.text.text)), 'SQL copied'),
    ],
  );
}

void openTools(BuildContext context, AppState app) {
  final s = app.store;
  T next<T>(List<T> list, T v) => list[(list.indexOf(v) + 1) % list.length];
  openSheet<void>(context, 'Query tools', (context, set) {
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
      SettingRow(icon: Ic.saved, 'Save this query', '', () => close(() => _save(context, app))),
      SettingRow(icon: Ic.plan, 'Explain plan', '', () => close(() => app.explain(analyze: false))),
      SettingRow(icon: Ic.clock, 'Explain and time it', '', () => close(() => app.explain(analyze: true))),
      SettingRow(
        icon: Ic.text,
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
      SettingRow(icon: Ic.idea, 'Suggest queries while typing', s.ideas ? 'On' : 'Off', () => change(() => s.ideas = !s.ideas)),
      SettingRow(icon: Ic.lines, 'Row limit', count(s.rowLimit), () => change(() => s.rowLimit = next(rowLimits, s.rowLimit))),
      SettingRow(icon: Ic.stop, 'Stop queries after', timeLabel(s.timeoutS), () => change(() => s.timeoutS = next(timeLimits, s.timeoutS))),
      SettingRow(icon: Ic.settings, 'All settings', '', () => close(() => app.update(() => app.nav = Nav.settings))),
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
      ('Settings', 'Action', () => app.update(() => app.nav = Nav.settings)),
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
              IconTile(switch (where) {
                'Table' => Ic.tables,
                'View' => Ic.view,
                'Column' => Ic.rows,
                'Saved query' => Ic.saved,
                'History' => Ic.history,
                'Action' => Ic.chevron,
                _ => Ic.servers,
              }),
              Expanded(
                child: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: mono),
              ),
              const SizedBox(width: 12),
              Text(where, style: dim14),
            ],
          ),
        ),
      if (found.isEmpty)
        Padding(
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
