/// One table: its rows and its structure. Edits wait here, marked like a diff, until they are reviewed.
library;

import 'package:flutter/material.dart';

import '../app.dart';
import '../core/draft.dart';
import '../core/store.dart';
import '../pg/catalog.dart';
import '../pg/sql.dart';
import '../pg/wire.dart';
import 'grid.dart';
import 'kit.dart';

void openTable(BuildContext context, AppState app, TableInfo t, {bool structure = false}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => TablePage(app, table: t, structure: structure),
  ),
);

void openNewTable(BuildContext context, AppState app) {
  if (app.server == null) return app.say('Connect to a server first');
  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TablePage(app)));
}

const _types = ['text', 'integer', 'bigint', 'numeric', 'boolean', 'date', 'timestamptz', 'uuid', 'jsonb'];
const _page = 100;

class TablePage extends StatefulWidget {
  const TablePage(this.app, {super.key, this.table, this.structure = false});
  final AppState app;
  final TableInfo? table;
  final bool structure;
  @override
  State<TablePage> createState() => _TablePageState();
}

class _TablePageState extends State<TablePage> {
  AppState get app => widget.app;
  late final Server server = app.server!;
  late TableInfo? table = widget.table;
  late TableDraft draft = table == null ? TableDraft.create() : TableDraft(table, const []);
  late bool onRows = table != null && !widget.structure;
  final List<Filter> filters = [];
  String? sortBy, loadError, note;
  bool sortDesc = false, loading = false, more = false, applying = false;
  int? total;
  int _load = 0;

  @override
  void initState() {
    super.initState();
    app.addListener(_changed);
    if (table != null) _reload();
  }

  @override
  void dispose() {
    app.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _say(String s) => app.say(s);

  // ---------------------------------------------------------------- reading

  String get _where => filters.isEmpty ? '' : '\nWHERE ${filters.map((f) => f.sql).join('\n  AND ')}';
  String get _order {
    if (sortBy != null) return '\nORDER BY ${ident(sortBy!)}${sortDesc ? ' DESC' : ''}';
    final keys = table!.columns.where((c) => c.pk);
    return keys.isEmpty ? '' : '\nORDER BY ${keys.map((c) => ident(c.name)).join(', ')}';
  }

  Future<void> _reload() async {
    final mine = ++_load, t = table!;
    setState(() {
      loading = true;
      loadError = null;
      // Never show old rows under a new filter.
      draft = TableDraft(t, const []);
      total = null;
      more = false;
    });
    try {
      final idx = t.isTable ? await app.meta((c) => loadIndexes(c, t)) : const <IndexInfo>[];
      final rows = await app.meta((c) => c.run('SELECT * FROM ${t.sql}$_where$_order\nLIMIT ${_page + 1}'));
      if (!mounted || mine != _load) return;
      setState(() {
        draft = TableDraft(t, idx);
        _addRows(rows);
        total = filters.isEmpty ? null : (more ? null : draft.rows.length);
        loading = false;
      });
      if (filters.isEmpty && (t.rows == null || t.rows! < 1000000)) await _count(mine);
    } catch (e) {
      if (mounted && mine == _load) {
        setState(() {
          loading = false;
          loadError = '$e';
        });
      }
    }
  }

  /// The exact count is nice to have; a big table must not keep the phone waiting for it.
  Future<void> _count(int mine) async {
    try {
      final n = await app.meta((c) async {
        await c.run("SET statement_timeout = '3s'");
        try {
          return (await c.run('SELECT count(*) FROM ${table!.sql}')).rows.single.single;
        } finally {
          await c.run('SET statement_timeout = 0');
        }
      });
      if (mounted && mine == _load) setState(() => total = int.parse(n!));
    } catch (_) {
      // The estimate stays.
    }
  }

  void _addRows(PgResult r) {
    more = r.rows.length > _page;
    final ids = [for (final c in r.columns) draft.columns.where((d) => d.orig?.name == c.name).firstOrNull?.id];
    for (final x in r.rows.take(_page)) {
      final v = {for (final (i, id) in ids.indexed) ?id: x[i]};
      draft.rows.add(DraftRow(draft.nextId(), {...v}, orig: v));
    }
  }

  Future<void> _more() async {
    final mine = _load, have = draft.rows.where((r) => !r.isNew).length;
    setState(() => loading = true);
    try {
      final rows = await app.meta((c) => c.run('SELECT * FROM ${table!.sql}$_where$_order\nLIMIT ${_page + 1} OFFSET $have'));
      if (mounted && mine == _load) setState(() => _addRows(rows));
    } catch (e) {
      _say('$e');
    }
    if (mounted) setState(() => loading = false);
  }

  // ---------------------------------------------------------------- the page

  bool get canEdit => app.canEdit && app.server?.id == server.id;
  bool get isView => table != null && !table!.isTable;
  bool get rowsEditable => canEdit && !isView && draft.hasKey;

  void _lock() {
    if (!canEdit) return app.unlock();
    if (draft.isNew || draft.changes().isNotEmpty) return _say('Apply or undo your changes first');
    app.lock();
  }

  @override
  Widget build(BuildContext context) {
    final list = draft.isNew ? const <Change>[] : draft.changes(), n = list.length;
    final started = draft.isNew && (draft.name.isNotEmpty || draft.columns.length > 1);
    return PopScope(
      canPop: n == 0 && !started && !applying,
      onPopInvokedWithResult: (did, _) {
        if (!did && !applying) _review(error: 'Apply or discard these changes before leaving.');
      },
      child: Scaffold(
        body: Stack(
          children: [
            Column(
              children: [
                TopBar(
                  title: table?.label ?? 'New table',
                  line: '${server.database}, ${server.env.label.toLowerCase()}',
                  env: server.env,
                  canEdit: canEdit,
                  onLock: isView ? null : _lock,
                  onBack: () => Navigator.maybePop(context),
                ),
                if (table != null)
                  Row(
                    children: [
                      for (final (i, l) in const ['Rows', 'Structure'].indexed)
                        Expanded(
                          child: Semantics(
                            selected: (i == 0) == onRows,
                            button: true,
                            child: Material(
                              color: (i == 0) == onRows ? C.bg : C.panel,
                              child: InkWell(
                                onTap: () => setState(() => onRows = i == 0),
                                child: Container(
                                  height: 46,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    border: Border(bottom: BorderSide(width: 2, color: (i == 0) == onRows ? C.link : C.line)),
                                  ),
                                  child: Text(
                                    l,
                                    style: TextStyle(fontWeight: FontWeight.w600, color: (i == 0) == onRows ? C.text : C.dim),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                Expanded(child: onRows ? _rows() : _structure()),
                _buttons(n),
              ],
            ),
            NoteBar(app.note),
          ],
        ),
      ),
    );
  }

  Widget _buttons(int n) {
    final review = draft.isNew || n > 0;
    final add = Btn.soft(onRows ? 'Add row' : 'Add column', onRows ? () => _openRow(null) : () => _openColumn(null), height: 54, size: 16);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: C.line)),
      ),
      child: SafeArea(
        top: false,
        child: isView
            ? const Text('A view shows data from other tables. It cannot be edited here.', style: dim14)
            : !canEdit
            ? SizedBox(width: double.infinity, child: Btn.soft('Turn on editing', app.unlock, height: 54, size: 17))
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (onRows && !draft.hasKey)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: Text('This table has no primary key, so its rows cannot be changed one by one. You can still add rows.', style: dim14),
                    ),
                  Row(
                    children: [
                      if (review) add else Expanded(child: add),
                      if (review) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: Btn.main(
                            draft.isNew
                                ? 'Review SQL'
                                : n == 1
                                ? 'Review 1 change'
                                : 'Review $n changes',
                            _review,
                            height: 54,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
      ),
    );
  }

  String get _countLabel {
    if (total != null) return count(total!);
    if (loading && draft.rows.isEmpty) return '';
    if (filters.isNotEmpty) return more ? 'More than ${count(draft.rows.where((r) => !r.isNew).length)}' : '';
    return table!.rowsLabel;
  }

  Widget _rows() {
    final cols = draft.columns, rows = draft.rows;
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
                child: Row(
                  children: [
                    Material(
                      color: C.soft,
                      borderRadius: BorderRadius.circular(8),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: _openFilter,
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 44),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: const Row(
                            children: [
                              Icon(Icons.filter_list, size: 18, color: C.softText),
                              SizedBox(width: 8),
                              Text(
                                'Filter',
                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.softText),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    for (final f in filters)
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Semantics(
                          button: true,
                          label: 'Remove filter: ${f.label}',
                          child: InkWell(
                            onTap: () => _refilter(() => filters.remove(f)),
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 44),
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              decoration: BoxDecoration(
                                border: Border.all(color: C.field),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                children: [
                                  Text(f.label, style: const TextStyle(fontSize: 14)),
                                  const SizedBox(width: 8),
                                  const Icon(Icons.close, size: 16, color: C.dim),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(left: 12),
                      child: Text(_countLabel, style: dim14),
                    ),
                  ],
                ),
              ),
            ),
            LinkBtn('Open as SQL', () {
              if (draft.changes().isNotEmpty) return _say('Apply or undo your changes first');
              Navigator.pop(context);
              app.openTab(table!.label, 'SELECT *\nFROM ${table!.sql}$_where$_order\nLIMIT 100;');
            }),
            const SizedBox(width: 6),
          ],
        ),
        const Divider(height: 1, color: C.line),
        Expanded(
          child: loadError != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          loadError!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: C.error),
                        ),
                        LinkBtn('Try again', _reload),
                      ],
                    ),
                  ),
                )
              : loading && rows.isEmpty
              ? const Center(
                  child: Text('Loading…', style: TextStyle(color: C.dim)),
                )
              : DataGrid(
                  fontFamily: 'JetBrains Mono',
                  heads: [for (final c in cols) c.name],
                  right: [for (final c in cols) c.isNumber],
                  rows: rows.length,
                  arrow: (c) => cols[c].orig?.name != sortBy || sortBy == null ? '' : (sortDesc ? ' ↓' : ' ↑'),
                  onHead: (c) {
                    final n = cols[c].orig?.name;
                    if (n == null) return;
                    _refilter(() {
                      if (sortBy != n) {
                        sortBy = n;
                        sortDesc = false;
                      } else if (!sortDesc) {
                        sortDesc = true;
                      } else {
                        sortBy = null;
                      }
                    });
                  },
                  mark: (i) {
                    final r = rows[i];
                    if (r.deleted) return ('−', C.error);
                    if (r.isNew) return ('+', C.green);
                    if (cols.any((c) => c.orig != null && r.values[c.id] != r.orig![c.id])) return ('~', C.amber);
                    return ('${i + 1}', C.faint);
                  },
                  cell: (i, j) {
                    final r = rows[i], c = cols[j], v = r.values[c.id], gone = r.deleted || c.dropped;
                    final changed = !r.isNew && c.orig != null && v != r.orig![c.id];
                    final unset = !r.values.containsKey(c.id);
                    return GridCell(
                      unset
                          ? (c.filled
                                ? 'auto'
                                : c.def.isNotEmpty
                                ? c.def
                                : null)
                          : v,
                      color: gone
                          ? C.redText
                          : unset
                          ? C.faint
                          : C.text,
                      bg: gone
                          ? C.redBg
                          : r.isNew
                          ? C.greenBg
                          : changed
                          ? C.amberBg
                          : null,
                      strong: changed,
                      struck: gone,
                    );
                  },
                  onRow: (i) => _openRow(rows[i]),
                  footer: rows.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(28),
                          child: Text(
                            filters.isNotEmpty ? 'No rows match. Remove a filter to see more.' : 'No rows yet.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: C.dim),
                          ),
                        )
                      : more
                      ? Padding(padding: const EdgeInsets.all(12), child: Btn(loading ? 'Loading…' : 'Show $_page more', loading ? null : _more))
                      : null,
                ),
        ),
      ],
    );
  }

  /// Filters and sorting read the table again, which would lose edits that were not applied.
  void _refilter(VoidCallback f) {
    if (draft.changes().isNotEmpty) return _say('Apply or undo your changes first');
    f();
    _reload();
  }

  Widget _structure() {
    Widget line(String name, String detail, Widget? end, {bool struck = false, VoidCallback? onTap}) => ListRow(
      onTap: onTap,
      minHeight: 60,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: bold.copyWith(decoration: struck ? TextDecoration.lineThrough : null)),
                Text(detail, style: dim14),
              ],
            ),
          ),
          ?end,
        ],
      ),
    );
    Widget tag(String t, Color fg, Color bg) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Text(
        t,
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: fg),
      ),
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
      children: [
        if (draft.isNew) ...[const SizedBox(height: 16), Field('Table name', initial: draft.name, onChanged: (v) => draft.name = v.trim())],
        const Heading('Columns'),
        for (final c in draft.columns)
          line(
            c.name,
            c.detail,
            c.dropped
                ? tag('Drop', C.redText, C.redBg)
                : c.orig == null && !draft.isNew
                ? tag('New', C.green, C.greenBg)
                : c.changed
                ? tag('Changed', const Color(0xfff2d594), C.amberBg)
                : c.pk
                ? tag('Primary key', C.text, C.button)
                : null,
            struck: c.dropped,
            onTap: isView ? null : () => canEdit ? _openColumn(c) : _say('Turn on editing to change columns'),
          ),
        if (table != null && !isView) ...[
          const Heading('Indexes'),
          if (draft.indexes.isEmpty) Text(loading ? 'Loading…' : 'None', style: dim14),
          for (final x in draft.indexes)
            line(
              x.name,
              '${x.columns.isEmpty ? x.definition : x.columns.map((i) => draft.columns.where((c) => c.id == i).firstOrNull?.name ?? '').join(', ')}${x.unique ? ', unique' : ''}',
              canEdit && !x.primary && !x.fixed
                  ? LinkBtn(
                      x.dropped
                          ? 'Keep'
                          : x.fresh
                          ? 'Remove'
                          : 'Drop',
                      () => setState(() => x.fresh ? draft.indexes.remove(x) : x.dropped = !x.dropped),
                      color: x.dropped ? C.link : C.error,
                    )
                  : null,
              struck: x.dropped,
            ),
          if (canEdit) ...[
            LinkBtn('Add index', _openIndex, size: 15),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(child: Btn('Rename table', _openRename)),
                const SizedBox(width: 8),
                Expanded(
                  child: Btn.danger(draft.dropTable ? 'Keep table' : 'Drop table', () {
                    if (draft.dropTable) return setState(() => draft.dropTable = false);
                    if (draft.changes().isNotEmpty) return _say('Apply or undo your changes first');
                    setState(() => draft.dropTable = true);
                    _review();
                  }),
                ),
              ],
            ),
          ],
        ],
      ],
    );
  }

  // ---------------------------------------------------------------- sheets

  void _openRow(DraftRow? row) {
    var source = row;
    var values = <String, String?>{...?row?.values};
    var controllers = <String, TextEditingController>{};
    String? error;
    final live = draft.live.toList();
    void fill() => controllers = {for (final c in live) c.id: TextEditingController(text: values[c.id] ?? '')};
    fill();
    openSheet<void>(
      context,
      row == null
          ? 'New row'
          : rowsEditable
          ? 'Edit row'
          : 'Row',
      (context, set) {
        final fresh = source == null || source!.isNew, editable = canEdit && !isView && (fresh || draft.hasKey) && !(source?.deleted ?? false);
        return [
          for (final c in live)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: () {
                final off = !editable || c.filled || (c.pk && !fresh);
                final v = values[c.id], has = values.containsKey(c.id);
                final bad = off || !has ? null : draft.problem(c, v);
                final old = !fresh && c.orig != null && v != source!.orig![c.id] ? 'Was ${source!.orig![c.id] ?? 'NULL'}' : null;
                void put(String? x) => set(() {
                  values[c.id] = x;
                  error = null;
                  if (controllers[c.id]!.text != (x ?? '')) controllers[c.id]!.text = x ?? '';
                });
                final options = c.options ?? (c.type == 'boolean' ? const ['true', 'false'] : null);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Field(
                            c.name,
                            extra: c.type,
                            controller: controllers[c.id],
                            enabled: !off,
                            number: c.isNumber,
                            lines: c.type == 'text' && (v?.contains('\n') ?? false) || c.type.startsWith('json') ? 3 : 1,
                            hint: has && v == null
                                ? 'NULL'
                                : c.filled
                                ? 'Filled in by the database'
                                : c.def.isNotEmpty
                                ? 'Default: ${c.def}'
                                : c.nullable
                                ? 'NULL'
                                : null,
                            onChanged: (x) => set(() {
                              values[c.id] = x;
                              error = null;
                            }),
                          ),
                        ),
                        if (c.nullable && !off) ...[const SizedBox(width: 8), Choice('NULL', has && v == null, () => put(null))],
                      ],
                    ),
                    if (options != null && !off)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Wrap(spacing: 6, runSpacing: 6, children: [for (final o in options) Choice(o, v == o || (c.type == 'boolean' && v == o[0]), () => put(o))]),
                      ),
                    if (bad != null || old != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(bad ?? old!, style: TextStyle(fontSize: 14, color: bad != null ? C.error : C.amber)),
                      ),
                  ],
                );
              }(),
            ),
        ];
      },
      foot: (context, set) {
        void done(VoidCallback f) {
          setState(f);
          Navigator.pop(context);
        }

        final fresh = source == null || source!.isNew;
        if (isView || (!fresh && !draft.hasKey)) return [Btn.main('Close', () => Navigator.pop(context))];
        if (!canEdit) {
          return [
            Btn.main('Turn on editing', () {
              app.unlock();
              set(() {});
            }),
          ];
        }
        if (source?.deleted ?? false) return [Btn.main('Keep this row', () => done(() => source!.deleted = false))];
        return [
          ErrorLine(error),
          Row(
            children: [
              if (source != null) ...[
                Btn.danger('Delete', () => done(() => source!.isNew ? draft.rows.remove(source) : source!.deleted = true), height: 52),
                const SizedBox(width: 8),
                Btn(
                  'Duplicate',
                  () => set(() {
                    source = null;
                    error = null;
                    for (final c in live.where((c) => c.filled)) {
                      values.remove(c.id);
                    }
                    fill();
                  }),
                  height: 52,
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Btn.main(source == null ? 'Keep row' : 'Keep edit', () {
                  for (final c in live) {
                    if (c.pk && !fresh) continue;
                    final p = draft.problem(c, values[c.id], missing: fresh && !values.containsKey(c.id));
                    if (p != null) return set(() => error = '${c.name}: $p');
                  }
                  done(() => source == null ? draft.rows.insert(0, DraftRow(draft.nextId(), values)) : source!.values = values);
                }),
              ),
            ],
          ),
        ];
      },
    );
  }

  void _openFilter() {
    if (draft.changes().isNotEmpty) return _say('Apply or undo your changes first');
    final live = draft.columns;
    var col = live[live.length > 1 ? 1 : 0], op = 0, value = '';
    String? error;
    openSheet<void>(
      context,
      'Filter rows',
      (context, set) => [
        const Heading('Column'),
        Wrap(spacing: 6, runSpacing: 6, children: [for (final c in live) Choice(c.name, c == col, () => set(() => col = c))]),
        const Heading('Condition'),
        Wrap(spacing: 6, runSpacing: 6, children: [for (final (i, o) in Filter.ops.indexed) Choice(o, i == op, () => set(() => op = i))]),
        const SizedBox(height: 16),
        if (op != 5) Field('Value', initial: value, number: col.isNumber && op != 2, onChanged: (v) => set(() => value = v)),
        const SizedBox(height: 16),
        CodeBox('WHERE ${Filter(col, op, value).sql}'),
      ],
      foot: (context, set) => [
        ErrorLine(error),
        Btn.main('Show rows', () {
          if (op != 5 && value.isEmpty) return set(() => error = 'Enter a value to compare with.');
          if (op != 5 && op != 2 && col.isNumber && double.tryParse(value) == null) return set(() => error = '${col.name} holds numbers. Enter a number.');
          Navigator.pop(context);
          _refilter(() => filters.add(Filter(col, op, value)));
        }),
      ],
    );
  }

  void _openColumn(DraftColumn? old) {
    final c = old?.copy() ?? DraftColumn(draft.nextId(), '', 'text');
    if (old?.dropped ?? false) {
      setState(() => old!.dropped = false);
      return;
    }
    String? error;
    final types = [if (!_types.contains(c.type)) c.type, ..._types];
    openSheet<void>(
      context,
      old == null ? 'New column' : 'Edit column',
      (context, set) => [
        Field('Name', initial: c.name, autofocus: old == null, onChanged: (v) => c.name = v.trim()),
        if (!c.generated) ...[
          const Heading('Type'),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final t in types)
                Choice(
                  t,
                  t == c.type,
                  () => set(() {
                    c.type = t;
                    if (old == null || draft.isNew) c.auto = c.auto && const ['integer', 'bigint'].contains(t);
                  }),
                ),
            ],
          ),
          const SizedBox(height: 18),
          if (!c.auto) Field('Default value', initial: c.def, hint: 'None', onChanged: (v) => c.def = v.trim()),
          const SizedBox(height: 8),
          if (!c.pk) Tick('Allow NULL', c.nullable, (v) => set(() => c.nullable = v)),
          if (draft.isNew)
            Tick(
              'Primary key',
              c.pk,
              (v) => set(() {
                c.pk = v;
                if (v) c.nullable = false;
              }),
            ),
        ],
      ],
      foot: (context, set) => [
        ErrorLine(error),
        Row(
          children: [
            if (old != null && draft.columns.length > 1 && !(old.pk && !draft.isNew)) ...[
              Btn.danger(old.orig == null ? 'Remove' : 'Drop column', () {
                setState(() => old.orig == null ? draft.removeColumn(old) : old.dropped = true);
                Navigator.pop(context);
              }, height: 52),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Btn.main(old == null ? 'Keep column' : 'Keep edit', () {
                String? bad;
                if (c.name.isEmpty) {
                  bad = 'Enter a name.';
                } else if (draft.columns.any((x) => x.id != c.id && x.name == c.name)) {
                  bad = 'There is already a column called ${c.name}.';
                } else if (old == null && !draft.isNew && !c.nullable && c.def.isEmpty && (draft.rows.isNotEmpty || filters.isNotEmpty)) {
                  bad = 'Existing rows need a value: set a default or allow NULL.';
                }
                if (bad != null) return set(() => error = bad);
                setState(() {
                  if (old == null) {
                    draft.columns.add(c);
                  } else {
                    old
                      ..name = c.name
                      ..type = c.type
                      ..def = c.def
                      ..nullable = c.nullable
                      ..pk = c.pk
                      ..auto = c.auto;
                  }
                });
                Navigator.pop(context);
              }),
            ),
          ],
        ),
      ],
    );
  }

  void _openIndex() {
    final picked = <String>[];
    var unique = false;
    String? error;
    openSheet<void>(
      context,
      'New index',
      (context, set) => [
        const Text('The order you tick the columns is their order in the index.', style: dim14),
        for (final c in draft.live)
          Tick(picked.contains(c.id) ? '${c.name}  (${picked.indexOf(c.id) + 1})' : c.name, picked.contains(c.id), (v) => set(() => v ? picked.add(c.id) : picked.remove(c.id))),
        const Divider(color: C.line),
        Tick('No duplicate values (unique)', unique, (v) => set(() => unique = v)),
      ],
      foot: (context, set) => [
        ErrorLine(error),
        Btn.main('Keep index', () {
          if (picked.isEmpty) return set(() => error = 'Choose at least one column.');
          var name = '${table!.name}_${picked.map((i) => draft.column(i).name).join('_')}_idx';
          // PostgreSQL cuts longer names, which could then clash.
          if (name.length > 60) name = '${name.substring(0, 56)}_idx';
          if (draft.indexes.any((x) => x.name == name)) return set(() => error = 'That index already exists.');
          setState(() => draft.indexes.add(DraftIndex(name, picked, unique: unique, fresh: true)));
          Navigator.pop(context);
        }),
      ],
    );
  }

  void _openRename() {
    var name = draft.name;
    openSheet<void>(
      context,
      'Rename table',
      (_, _) => [Field('New name', initial: name, autofocus: true, onChanged: (v) => name = v.trim())],
      foot: (context, _) => [
        Btn.main('Keep name', () {
          if (name.isEmpty) return;
          setState(() => draft.name = name);
          Navigator.pop(context);
        }),
      ],
    );
  }

  void _review({String? error}) {
    var typed = '';
    openSheet<void>(
      context,
      draft.isNew ? 'Review new table' : 'Review changes',
      (context, set) {
        final list = draft.changes(), danger = list.any((c) => c.danger);
        return [
          const Text('Runs as one transaction. If any line fails, nothing changes.', style: dim14),
          for (final c in list)
            Container(
              padding: const EdgeInsets.only(top: 6, bottom: 12),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: C.line)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          c.label,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: switch (c.kind) {
                              ChangeKind.add => C.green,
                              ChangeKind.change => C.amber,
                              ChangeKind.remove => C.error,
                            },
                          ),
                        ),
                      ),
                      if (!draft.isNew)
                        LinkBtn('Undo', () {
                          setState(c.undo);
                          if (draft.changes().isEmpty) return Navigator.pop(context);
                          set(() => error = null);
                        }),
                    ],
                  ),
                  Text('${c.sql};', style: mono),
                ],
              ),
            ),
          if (danger)
            Container(
              margin: const EdgeInsets.only(top: 16),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: C.redBg, borderRadius: BorderRadius.circular(8)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${draft.dropTable ? 'This deletes the table and every row in it.' : 'This deletes the column and its value in every row.'} It cannot be undone after you apply it.',
                    style: bold.copyWith(color: C.redSoft),
                  ),
                  const SizedBox(height: 8),
                  Field('Type ${table!.name} to continue', onChanged: (v) => set(() => typed = v.trim())),
                ],
              ),
            ),
        ];
      },
      foot: (context, set) {
        final list = draft.changes(), danger = list.any((c) => c.danger);
        return [
          ErrorLine(error),
          Row(
            children: [
              ...[
                Btn(
                  'Discard all',
                  applying
                      ? null
                      : () {
                          if (draft.isNew) {
                            Navigator.pop(context);
                            return Navigator.pop(this.context);
                          }
                          setState(draft.discard);
                          Navigator.pop(context);
                        },
                  height: 52,
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Btn(
                  applying
                      ? 'Applying…'
                      : draft.isNew
                      ? 'Create table'
                      : 'Apply to ${server.env.label.toLowerCase()}',
                  applying || (danger && typed != table!.name)
                      ? null
                      : () async {
                          if (draft.isNew && draft.name.isEmpty) return set(() => error = 'Name the table first.');
                          if (!canEdit) return set(() => error = 'Editing is off again. Close this and tap “Turn on editing”.');
                          set(() {
                            applying = true;
                            error = null;
                          });
                          try {
                            await app.meta((c) => applyChanges(c, list));
                            if (context.mounted) Navigator.pop(context);
                            await _applied(list.length);
                          } catch (e) {
                            applying = false;
                            if (context.mounted) set(() => error = e is PgLost ? 'The connection was lost. Reload the table to see whether the changes were saved.' : '$e');
                            if (mounted) setState(() {});
                          }
                        },
                  color: danger ? C.red : C.blue,
                  textColor: Colors.white,
                  height: 52,
                ),
              ),
            ],
          ),
        ];
      },
    );
  }

  Future<void> _applied(int n) async {
    final name = draft.name, dropped = draft.dropTable, schema = table?.schema, made = draft.isNew;
    await app.reload();
    applying = false;
    if (!mounted) return;
    if (dropped) {
      setState(() => draft = TableDraft(table, const []));
      Navigator.pop(context);
      return app.say('Dropped $name');
    }
    final now = app.catalog.tables.where((t) => t.name == name && (schema == null ? t.visible : t.schema == schema)).firstOrNull;
    app.say(
      made
          ? 'Created $name'
          : n == 1
          ? '1 change applied'
          : '$n changes applied',
    );
    if (now == null) return Navigator.pop(context);
    setState(() {
      table = now;
      if (made) onRows = true;
      filters.removeWhere((f) => !now.columns.any((c) => c.name == f.column.name));
      if (!now.columns.any((c) => c.name == sortBy)) sortBy = null;
      draft = TableDraft(now, const []);
    });
    await _reload();
  }
}
