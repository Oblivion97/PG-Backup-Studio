/// Suggestions while typing: whole queries and next clauses ("ideas"), and single words for the cursor.
library;

import '../pg/catalog.dart';
import '../pg/sql.dart';

class Idea {
  const Idea(this.label, this.show, this.full);
  final String label, show;

  /// The whole text that a tap leaves in the editor.
  final String full;
}

class WordHint {
  const WordHint(this.text, this.kind);
  final String text;

  /// keyword, table, column or function
  final String kind;
}

class TableRef {
  const TableRef(this.table, this.alias);
  final String table, alias;
  String get used => alias.isEmpty ? table : alias;
}

String flat(String q) => q.replaceAll(RegExp(r'\s+'), ' ').trim();

const _name = r'(?:"(?:[^"]|"")+"|[A-Za-z_][\w$]*)';
final _refs = RegExp(r'\b(?:from|join|update|into)\s+(' + _name + r'(?:\.' + _name + r')?)(?:\s+(?:as\s+)?([A-Za-z_]\w*))?', caseSensitive: false);

List<TableRef> refsIn(String sql) => [for (final m in _refs.allMatches(sql)) TableRef(m[1]!, m[2] != null && !keywords.contains(m[2]!.toUpperCase()) && m[2]!.toUpperCase() != 'NATURAL' ? m[2]! : '')];

TableInfo? _table(List<TableInfo> list, String written) {
  for (final t in list) {
    if (t.sql == written || (written == written.toLowerCase() && t.label == written)) return t;
  }
  final low = written.toLowerCase();
  for (final t in list) {
    if (t.sql == low) return t;
  }
  return null;
}

ColumnInfo? _sortColumn(TableInfo t) {
  ColumnInfo? pick(bool Function(ColumnInfo) f) {
    for (final c in t.columns) {
      if (f(c)) return c;
    }
    return null;
  }

  return pick((c) => c.isTime && c.name.startsWith('creat')) ?? pick((c) => c.isTime) ?? pick((c) => c.pk);
}

String? _filter(TableInfo t, String prefix) {
  for (final test in <bool Function(ColumnInfo)>[
    (c) => c.options != null,
    (c) => c.name == 'status' || c.name == 'state' || c.name == 'type',
    (c) => c.type == 'boolean',
    (c) => c.isTime,
    (c) => c.isText,
  ]) {
    for (final c in t.columns.where(test)) {
      final n = prefix + ident(c.name);
      if (c.options != null) return '$n = ${literal(c.options!.first)}';
      if (c.type == 'boolean') return n;
      if (c.isTime) return "$n >= now() - interval '7 days'";
      return "$n = ''";
    }
  }
  return null;
}

String latest(TableInfo t) {
  final by = _sortColumn(t);
  return 'SELECT * FROM ${t.sql}${by == null ? '' : '\nORDER BY ${ident(by.name)} DESC'}\nLIMIT 100;';
}

/// At most three whole queries or next clauses for what is typed so far.
List<Idea> ideasFor(String sql, String word, Catalog cat, {List<(String, String)> saved = const [], List<String> history = const []}) {
  final list = cat.tables, text = flat(sql), low = text.toLowerCase(), out = <Idea>[], seen = <String>{};
  void add(String label, String show, String full) {
    if (out.length < 3 && flat(full) != text && seen.add(flat(full))) out.add(Idea(label, flat(show), full));
  }

  if (text.isEmpty) {
    if (saved.isNotEmpty) add('Saved: ${saved.first.$1}', saved.first.$2, saved.first.$2);
    if (history.isNotEmpty) add('From history', history.first, history.first);
    final big = [...list.where((t) => t.isTable)]..sort((a, b) => (b.rows ?? 0).compareTo(a.rows ?? 0));
    for (final t in big.take(3)) {
      add('Latest ${t.label}', latest(t), latest(t));
    }
    return out;
  }
  bool starts(String q) => flat(q).toLowerCase().startsWith(low);
  for (final (name, q) in saved) {
    if (starts(q)) add('Saved: $name', q, q);
  }
  for (final q in history) {
    if (starts(q)) add('From history', q, q);
  }
  if ('select * from '.startsWith(low) || low.startsWith('select * from ')) {
    for (final t in list) {
      if (out.length >= 3) break;
      if (starts(latest(t))) add('Latest ${t.label}', latest(t), latest(t));
    }
  }
  if ('select count(*) from '.startsWith(low) || low.startsWith('select count(*) from ')) {
    for (final t in list) {
      if (out.length >= 3) break;
      final q = 'SELECT count(*) FROM ${t.sql};';
      if (starts(q)) add('Count ${t.label}', q, q);
    }
  }
  if (RegExp(r';\s*$').hasMatch(sql)) return out;

  // Finish a half-typed column first, then offer what can follow it.
  var base = sql.trimRight(), done = '';
  final refs = refsIn(sql);
  final dot = RegExp(r'([A-Za-z_]\w*)\.([A-Za-z_]\w*)$').firstMatch(base);
  if (dot != null && word.isNotEmpty) {
    final r = refs.where((x) => x.used == dot[1]).firstOrNull, t = r == null ? null : _table(list, r.table);
    final hits = t?.columns.map((c) => ident(c.name)).where((c) => c.startsWith(dot[2]!.toLowerCase())).toList() ?? [];
    if (hits.isNotEmpty && !hits.contains(dot[2])) {
      done = hits.first;
      base = base.substring(0, base.length - dot[2]!.length) + done;
    }
  }
  if (refs.isEmpty) return out;
  final ref = refs.first, last = refs.last, up = flat(base).toUpperCase();
  final table = _table(list, ref.table), lastTable = _table(list, last.table);
  if (table == null || lastTable == null) return out;
  final prefix = refs.length > 1 ? '${ref.used}.' : '';
  void put(String label, String part) => add(label, (done.isEmpty ? '' : '$done ') + part, '$base${base.contains('\n') || base.length < 25 || part.length > 12 ? '\n' : ' '}$part');
  final filter = _filter(table, prefix);
  final from = RegExp.escape(ref.table.toUpperCase());

  if (RegExp('^UPDATE $from\$').hasMatch(up)) {
    final c = table.columns.where((x) => !x.pk && x.ref == null && !x.generated).firstOrNull;
    if (c != null) put('Choose what changes', "SET ${ident(c.name)} = ''");
    return out;
  }
  if (RegExp('^(UPDATE $from SET .+[^=,\\s]|DELETE FROM $from)\$').hasMatch(up) && !up.contains(RegExp(r'\bWHERE\b'))) {
    final key = table.columns.where((c) => c.pk).firstOrNull;
    if (key != null) put('Only one row', 'WHERE ${ident(key.name)} = ');
    if (filter != null) put('Only matching rows', 'WHERE $filter;');
    return out;
  }
  if (!up.startsWith('SELECT')) return out;
  if (RegExp(r'\bJOIN \S+(?: (?:AS )?\w+)?$').hasMatch(up) && refs.length > 1) {
    for (final a in refs.sublist(0, refs.length - 1)) {
      final at = _table(list, a.table);
      if (at == null) continue;
      for (final c in at.columns.where((c) => c.refTable == lastTable.label)) {
        put('Join on the link', 'ON ${last.used}.${ident(c.refColumn!)} = ${a.used}.${ident(c.name)}');
      }
      for (final c in lastTable.columns.where((c) => c.refTable == at.label)) {
        put('Join on the link', 'ON ${last.used}.${ident(c.name)} = ${a.used}.${ident(c.refColumn!)}');
      }
    }
    return out;
  }
  if (up.endsWith(' WHERE')) {
    if (filter != null) put('Common filter', filter);
    return out;
  }
  if (RegExp(r'(\b(SELECT|FROM|JOIN|ON|AND|OR|BY|SET|IN|NOT|LIKE|LIMIT|AS)|[=<>,(+*/.-])$').hasMatch(up)) return out;
  bool has(String w) => RegExp('\\b$w\\b').hasMatch(up);
  final by = _sortColumn(table);
  if (!has('WHERE') && !has('GROUP') && !has('ORDER') && !has('LIMIT')) {
    if (filter != null) put('Filter', 'WHERE $filter');
    if (refs.length == 1) {
      final c = table.columns.where((c) => c.ref != null).firstOrNull;
      if (c != null) {
        final to = _table(list, c.refTable!) ?? cat.find(c.refTable!);
        if (to != null) put('Join ${to.label}', 'JOIN ${to.sql} ON ${to.sql}.${ident(c.refColumn!)} = ${ref.used}.${ident(c.name)}');
      }
    }
  }
  if (by != null && !has('ORDER') && !has('GROUP') && !has('LIMIT')) put('Newest or highest first', 'ORDER BY $prefix${ident(by.name)} DESC LIMIT 100;');
  if (!has('LIMIT')) put('Limit the rows', 'LIMIT 100;');
  return out;
}

const _functions = ['count', 'sum', 'max', 'min', 'avg', 'now', 'coalesce', 'date_trunc', 'round', 'lower', 'upper', 'length', 'string_agg'];

/// Words that fit at the cursor: columns after an alias, tables after FROM, clauses after a table.
List<WordHint> wordsFor(String sql, int at, String word, List<TableInfo> list) {
  final before = sql.substring(0, at - word.length), refs = refsIn(sql), low = word.toLowerCase();
  List<WordHint> hints(Iterable<String> a, String kind) => [for (final x in a) WordHint(x, kind)];
  List<WordHint> keys(String a) => hints(a.split(','), 'keyword');
  if (word.isNotEmpty && refs.isNotEmpty && refs.last.alias == word) {
    return [for (final h in wordsFor('$sql ', at + 1, '', list)) WordHint(' ${h.text}', h.kind)];
  }
  final dot = RegExp(r'([A-Za-z_]\w*)\.$').firstMatch(before);
  List<WordHint> pool;
  if (dot != null) {
    final r = refs.where((x) => x.used == dot[1]).firstOrNull, t = r == null ? null : _table(list, r.table);
    pool = t != null ? hints(t.columns.map((c) => ident(c.name)), 'column') : hints(list.where((x) => x.schema == dot[1]).map((x) => ident(x.name)), 'table');
  } else if (before.trim().isEmpty || RegExp(r';\s*$').hasMatch(before)) {
    pool = keys('SELECT,INSERT INTO,UPDATE,DELETE FROM,CREATE TABLE,WITH');
  } else if (RegExp(r'\b(from|join|update|into)\s+$', caseSensitive: false).hasMatch(before)) {
    pool = hints(list.map((t) => t.sql), 'table');
  } else if (RegExp(r'^\s*update\s+\S+\s+$', caseSensitive: false).hasMatch(before)) {
    pool = keys('SET');
  } else if (RegExp(r'^\s*delete\s+from\s+\S+\s+$', caseSensitive: false).hasMatch(before)) {
    pool = keys('WHERE');
  } else {
    final used = refs.map((r) => _table(list, r.table)).nonNulls.toList();
    final cols = hints({for (final t in used) ...t.columns.map((c) => ident(c.name))}, 'column');
    final k = keys('WHERE,JOIN,LEFT JOIN,ON,AND,OR,GROUP BY,ORDER BY,LIMIT,FROM,AS,IS NULL,IN,DESC,SET,VALUES,HAVING,DISTINCT');
    final f = hints(_functions, 'function');
    final wantsColumn = RegExp(r'(\b(select|where|and|or|on|by|set|distinct)|[,(=<>])\s*$', caseSensitive: false).hasMatch(before);
    pool = wantsColumn ? [...cols, ...f, ...k] : [...k, ...cols, ...f];
  }
  final hits = pool.where((h) => h.text.toLowerCase().startsWith(low) && h.text.toLowerCase() != low).take(8).toList();
  if (hits.isEmpty && word.isNotEmpty && pool.any((h) => h.text.toLowerCase() == low)) {
    return [for (final h in wordsFor('$sql ', at + 1, '', list)) WordHint(' ${h.text}', h.kind)];
  }
  return hits;
}
