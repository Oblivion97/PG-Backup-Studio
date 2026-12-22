/// Finds the table rows behind a query result, so that a row can be edited where it is shown.
library;

import '../pg/catalog.dart';
import '../pg/sql.dart';
import '../pg/wire.dart';
import 'draft.dart';

/// A table whose whole primary key is in the result.
class RowSource {
  RowSource(this.table, this.keys, this.cells);
  final TableInfo table;

  /// Key column name to place in the result.
  final Map<String, int> keys;

  /// Place in the result to column name, for everything that comes from [table].
  final Map<int, String> cells;

  /// An outer join leaves the key empty when there is no such row.
  bool has(List<String?> row) => keys.values.every((i) => row[i] != null);

  /// Reads the row again: the result may be old, or mix two rows of the same table.
  String select(List<String?> row) {
    final d = TableDraft(table, const []);
    return 'SELECT ${table.columns.map((c) => ident(c.name)).join(', ')}\nFROM ${table.sql}'
        '\nWHERE ${d.keys.map((c) => '${ident(c.name)} = ${d.value(row[keys[c.name]!], c)}').join('\n  AND ')}';
  }
}

/// The tables that can be edited from this result, or [why] there are none.
({List<RowSource> found, String why}) rowSources(PgResult r, Catalog catalog) {
  final byTable = <int, List<int>>{};
  for (final (i, c) in r.columns.indexed) {
    if (c.tableOid != 0 && c.tableColumn > 0) (byTable[c.tableOid] ??= []).add(i);
  }
  final found = <RowSource>[];
  var why = 'These values are calculated, so they cannot be edited here.';
  for (final e in byTable.entries) {
    final t = catalog.tables.where((t) => t.oid == e.key).firstOrNull;
    if (t == null) {
      why = 'This table is not in the list on the Tables tab, so its rows cannot be edited here.';
      continue;
    }
    if (!t.isTable) {
      why = '${t.label} is a view. Query its table to edit the data.';
      continue;
    }
    final cells = {
      for (final i in e.value)
        if (t.columns.where((c) => c.number == r.columns[i].tableColumn).firstOrNull case final c?) i: c.name,
    };
    final keys = [
      for (final c in t.columns)
        if (c.pk) c.name,
    ];
    final places = {for (final k in keys) k: cells.entries.where((x) => x.value == k).map((x) => x.key).toList()};
    if (keys.isEmpty) {
      why = '${t.label} has no primary key, so its rows cannot be edited one by one.';
    } else if (places.values.any((p) => p.isEmpty)) {
      why = 'To edit ${t.label} here, add ${keys.where((k) => places[k]!.isEmpty).join(' and ')} to the query.';
    } else if (places.values.any((p) => p.length > 1)) {
      why = 'The query shows ${t.label} more than once, so it is not clear which row to edit.';
    } else {
      found.add(RowSource(t, {for (final k in keys) k: places[k]!.single}, cells));
    }
  }
  return (found: found, why: why);
}
