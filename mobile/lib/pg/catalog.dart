/// What is in the database: tables, views, columns, links, indexes, sessions and roles.
library;

import 'sql.dart';
import 'wire.dart';

class ColumnInfo {
  ColumnInfo(
    this.name,
    this.type, {
    this.required = false,
    this.def = '',
    this.pk = false,
    this.auto = false,
    this.generated = false,
    this.number = 0,
    this.ref,
    this.refTable,
    this.refColumn,
    this.options,
  });
  final String name, type, def;
  final bool required, pk, generated;

  /// Its place in the table, as results report it.
  final int number;

  /// Numbered by the database.
  final bool auto;

  /// The linked table: as shown, and its key for look-up.
  String? ref, refTable, refColumn;
  final List<String>? options;

  bool get isNumber => isNumberType(type);
  bool get isTime => type.startsWith('timestamp') || type == 'date';
  bool get isText => type == 'text' || type.startsWith('varchar') || type.startsWith('char');
}

bool isNumberType(String t) => const {'smallint', 'integer', 'bigint', 'real', 'double precision'}.contains(t) || t.startsWith('numeric');

String shortType(String t) => t
    .replaceFirst('timestamp with time zone', 'timestamptz')
    .replaceFirst('timestamp without time zone', 'timestamp')
    .replaceFirst('character varying', 'varchar')
    .replaceFirst(RegExp(r'^character\b'), 'char');

class TableInfo {
  TableInfo(this.oid, this.schema, this.name, this.kind, this.rows, this.visible);
  final int oid;
  final String schema, name, kind;

  /// The planner's estimate; null when the table was never analyzed.
  final int? rows;
  final bool visible;
  final List<ColumnInfo> columns = [];

  bool get isTable => kind == 'r' || kind == 'p';
  String get label => visible ? name : '$schema.$name';
  String get sql => visible ? ident(name) : '${ident(schema)}.${ident(name)}';
  String get rowsLabel => !isTable && kind != 'm'
      ? (kind == 'f' ? 'foreign table' : 'view')
      : rows == null
      ? ''
      : 'about ${count(rows!)}';
}

/// `1 row`, `12,480 rows`.
String count(int n, [String word = 'row']) => '${digits(n)} $word${n == 1 ? '' : 's'}';
String digits(int n) => n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');

const maxTables = 5000;

class Catalog {
  Catalog(this.tables, {this.truncated = false});
  final List<TableInfo> tables;
  final bool truncated;

  TableInfo? find(String label) {
    for (final t in tables) {
      if (t.label == label) return t;
    }
    return null;
  }

  static Future<Catalog> load(PgConnection c) async {
    const scope =
        "c.relkind IN ('r', 'p', 'v', 'm', 'f') AND NOT c.relispartition "
        "AND n.nspname !~ '^pg_' AND n.nspname <> 'information_schema'";
    final rels = await c.run(
      'SELECT c.oid, n.nspname, c.relname, c.relkind, c.reltuples::int8, pg_table_is_visible(c.oid)'
      ' FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE $scope'
      ' ORDER BY NOT pg_table_is_visible(c.oid), n.nspname, c.relname LIMIT ${maxTables + 1}',
    );
    final byOid = <int, TableInfo>{};
    for (final r in rels.rows.take(maxTables)) {
      final n = int.parse(r[4]!);
      byOid[int.parse(r[0]!)] = TableInfo(int.parse(r[0]!), r[1]!, r[2]!, r[3]!, n < 0 ? null : n, r[5] == 't');
    }
    final oids = '{${byOid.keys.join(',')}}';
    final cols = await c.run(
      'SELECT a.attrelid, a.attname, format_type(a.atttypid, a.atttypmod), a.attnotnull, pg_get_expr(d.adbin, d.adrelid),'
      ' COALESCE(a.attnum = ANY(k.conkey), false), a.attidentity, a.attgenerated,'
      " CASE WHEN t.typtype = 'e' THEN (SELECT string_agg(e.enumlabel, E'\\x01' ORDER BY e.enumsortorder) FROM pg_enum e WHERE e.enumtypid = t.oid) END, a.attnum"
      ' FROM pg_attribute a JOIN pg_type t ON t.oid = a.atttypid'
      ' LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum'
      " LEFT JOIN pg_constraint k ON k.conrelid = a.attrelid AND k.contype = 'p'"
      r' WHERE a.attrelid = ANY($1::oid[]) AND a.attnum > 0 AND NOT a.attisdropped ORDER BY a.attrelid, a.attnum',
      params: [oids],
    );
    for (final r in cols.rows) {
      final generated = (r[7] ?? '').isNotEmpty, serial = (r[4] ?? '').startsWith('nextval(');
      byOid[int.parse(r[0]!)]!.columns.add(
        ColumnInfo(
          r[1]!,
          shortType(r[2]!),
          required: r[3] == 't',
          def: generated || serial ? '' : r[4] ?? '',
          pk: r[5] == 't',
          auto: (r[6] ?? '').isNotEmpty || serial,
          generated: generated,
          options: r[8]?.split('\x01'),
          number: int.parse(r[9]!),
        ),
      );
    }
    final links = await c.run(
      'SELECT k.conrelid, a.attname, k.confrelid, b.attname FROM pg_constraint k'
      ' JOIN pg_attribute a ON a.attrelid = k.conrelid AND a.attnum = k.conkey[1]'
      ' JOIN pg_attribute b ON b.attrelid = k.confrelid AND b.attnum = k.confkey[1]'
      r" WHERE k.contype = 'f' AND cardinality(k.conkey) = 1 AND k.conrelid = ANY($1::oid[])",
      params: [oids],
    );
    for (final r in links.rows) {
      final to = byOid[int.parse(r[2]!)], from = byOid[int.parse(r[0]!)]!;
      if (to == null) continue;
      for (final col in from.columns.where((x) => x.name == r[1])) {
        col
          ..ref = to.label
          ..refTable = to.label
          ..refColumn = r[3];
      }
    }
    return Catalog(byOid.values.toList(), truncated: rels.rows.length > maxTables);
  }
}

class IndexInfo {
  IndexInfo(this.name, this.columns, this.unique, this.primary, this.constraint, this.definition);
  final String name, definition;

  /// Empty when the index is on an expression.
  final List<String> columns;
  final bool unique, primary;

  /// Belongs to a constraint, so it cannot be dropped as an index.
  final bool constraint;
}

Future<List<IndexInfo>> loadIndexes(PgConnection c, TableInfo t) async {
  final r = await c.run(
    'SELECT i.relname, x.indisunique, x.indisprimary,'
    ' EXISTS (SELECT 1 FROM pg_constraint k WHERE k.conindid = x.indexrelid),'
    " pg_get_indexdef(x.indexrelid), CASE WHEN x.indexprs IS NULL THEN (SELECT string_agg(a.attname, E'\\x01' ORDER BY o.n)"
    ' FROM unnest(x.indkey::int2[]) WITH ORDINALITY o(num, n) JOIN pg_attribute a ON a.attrelid = x.indrelid AND a.attnum = o.num) END'
    ' FROM pg_index x JOIN pg_class i ON i.oid = x.indexrelid WHERE x.indrelid = ${t.oid} ORDER BY NOT x.indisprimary, i.relname',
  );
  return [for (final x in r.rows) IndexInfo(x[0]!, x[5]?.split('\x01') ?? const [], x[1] == 't', x[2] == 't', x[3] == 't', x[4]!.replaceFirst(RegExp(r'^.* USING '), ''))];
}

class SessionInfo {
  SessionInfo(List<String?> r)
    : pid = int.parse(r[0]!),
      user = r[1] ?? '',
      database = r[2] ?? '',
      app = r[3] ?? '',
      state = r[4] ?? '',
      seconds = double.tryParse(r[5] ?? '')?.round() ?? 0,
      query = r[6] ?? '',
      canStop = r[7] == 't',
      waiting = r[8] == 't';
  final int pid, seconds;
  final String user, database, app, state, query;
  final bool canStop, waiting;
}

Future<List<SessionInfo>> loadSessions(PgConnection c) async {
  final r = await c.run(
    'SELECT a.pid, a.usename, a.datname, a.application_name, a.state, extract(epoch FROM now() - a.state_change)::float8,'
    " a.query, me.rolsuper OR (NOT COALESCE(r.rolsuper, false) AND (pg_has_role('pg_signal_backend', 'MEMBER') OR pg_has_role(a.usesysid, 'MEMBER'))),"
    " a.wait_event_type = 'Lock'"
    ' FROM pg_stat_activity a LEFT JOIN pg_roles r ON r.oid = a.usesysid CROSS JOIN (SELECT rolsuper FROM pg_roles WHERE rolname = current_user) me'
    " WHERE a.backend_type = 'client backend' AND a.pid <> pg_backend_pid()"
    " ORDER BY a.state = 'active' DESC NULLS LAST, a.state_change DESC NULLS LAST",
  );
  return r.rows.map(SessionInfo.new).toList();
}

/// Stops the query of a session, or with [disconnect] the whole session. False when it had already ended.
Future<bool> stopSession(PgConnection c, int pid, {bool disconnect = false}) async {
  final r = await c.run('SELECT ${disconnect ? 'pg_terminate_backend' : 'pg_cancel_backend'}($pid)');
  return r.rows.first.first == 't';
}

class RoleInfo {
  RoleInfo(List<String?> r) : name = r[0]!, superuser = r[1] == 't', login = r[2] == 't', createDb = r[3] == 't', createRole = r[4] == 't', memberOf = r[5] ?? '', expires = r[6];
  final String name, memberOf;
  final bool superuser, login, createDb, createRole;
  final String? expires;

  String get detail => [
    login ? 'can log in' : 'group',
    if (superuser) 'superuser',
    if (createDb) 'can create databases',
    if (createRole) 'can create users',
    if (memberOf.isNotEmpty) 'member of $memberOf',
    if (expires != null) 'password valid until $expires',
  ].join(', ');
}

Future<List<RoleInfo>> loadRoles(PgConnection c) async {
  final r = await c.run(
    'SELECT r.rolname, r.rolsuper, r.rolcanlogin, r.rolcreatedb, r.rolcreaterole,'
    " (SELECT string_agg(g.rolname, ', ' ORDER BY g.rolname) FROM pg_auth_members m JOIN pg_roles g ON g.oid = m.roleid WHERE m.member = r.oid),"
    " CASE WHEN r.rolvaliduntil < 'infinity' THEN r.rolvaliduntil::date END"
    r" FROM pg_roles r WHERE r.rolname !~ '^pg_' ORDER BY NOT r.rolcanlogin, r.rolname",
  );
  return r.rows.map(RoleInfo.new).toList();
}

Future<List<String>> loadDatabases(PgConnection c) async {
  final r = await c.run("SELECT datname FROM pg_database WHERE datallowconn AND NOT datistemplate AND has_database_privilege(oid, 'CONNECT') ORDER BY datname");
  return [for (final x in r.rows) x.first!];
}
