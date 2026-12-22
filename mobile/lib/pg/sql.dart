/// SQL text tools: splitting, classifying, quoting and formatting. Nothing here talks to a server.
library;

enum TokenKind { space, comment, string, quotedName, number, word, param, symbol }

class SqlToken {
  const SqlToken(this.kind, this.text, this.start);
  final TokenKind kind;
  final String text;
  final int start;
  int get end => start + text.length;
  String get upper => text.toUpperCase();
}

final _space = RegExp(r'\s+');
final _word = RegExp(r'[\p{L}_][\p{L}\p{N}_$]*', unicode: true);
final _number = RegExp(r'(?:\d[\w]*(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?');
final _dollar = RegExp(r'\$(?:[\p{L}_][\p{L}\p{N}_]*)?\$', unicode: true);
final _param = RegExp(r'\$\d+');

/// Cuts SQL into tokens that together are exactly the input. [open] tells that a quote or comment never ends.
({List<SqlToken> tokens, bool open}) scanSql(String s) {
  final out = <SqlToken>[];
  var i = 0, open = false;
  int quoted(int from, String q, {bool escapes = false}) {
    for (var j = from; j < s.length; j++) {
      if (escapes && s[j] == r'\') {
        j++;
      } else if (s[j] == q) {
        if (j + 1 < s.length && s[j + 1] == q) {
          j++;
        } else {
          return j + 1;
        }
      }
    }
    open = true;
    return s.length;
  }

  while (i < s.length) {
    final c = s[i], two = i + 1 < s.length ? s.substring(i, i + 2) : c;
    late int end;
    late TokenKind kind;
    Match? m;
    if ((m = _space.matchAsPrefix(s, i)) != null) {
      (kind, end) = (TokenKind.space, m!.end);
    } else if (two == '--') {
      final n = s.indexOf('\n', i);
      (kind, end) = (TokenKind.comment, n < 0 ? s.length : n);
    } else if (two == '/*') {
      var depth = 1, j = i + 2;
      while (j < s.length && depth > 0) {
        if (s.startsWith('/*', j)) {
          depth++;
          j += 2;
        } else if (s.startsWith('*/', j)) {
          depth--;
          j += 2;
        } else {
          j++;
        }
      }
      if (depth > 0) open = true;
      (kind, end) = (TokenKind.comment, j);
    } else if (two == "e'" || two == "E'") {
      (kind, end) = (TokenKind.string, quoted(i + 2, "'", escapes: true));
    } else if (c == "'") {
      (kind, end) = (TokenKind.string, quoted(i + 1, "'"));
    } else if (c == '"') {
      (kind, end) = (TokenKind.quotedName, quoted(i + 1, '"'));
    } else if ((m = _dollar.matchAsPrefix(s, i)) != null) {
      final close = s.indexOf(m![0]!, m.end);
      if (close < 0) open = true;
      (kind, end) = (TokenKind.string, close < 0 ? s.length : close + m[0]!.length);
    } else if ((m = _param.matchAsPrefix(s, i)) != null) {
      (kind, end) = (TokenKind.param, m!.end);
    } else if ((m = _word.matchAsPrefix(s, i)) != null) {
      (kind, end) = (TokenKind.word, m!.end);
    } else if ((m = _number.matchAsPrefix(s, i)) != null) {
      (kind, end) = (TokenKind.number, m!.end);
    } else {
      (kind, end) = (TokenKind.symbol, i + 1);
    }
    out.add(SqlToken(kind, s.substring(i, end), i));
    i = end;
  }
  return (tokens: out, open: open);
}

class SqlStatement {
  SqlStatement(this.text, this.start, this.tokens);
  final String text;

  /// Offset of [text] in the editor.
  final int start;

  /// Without spaces and comments.
  final List<SqlToken> tokens;

  List<String> get words => [
    for (final t in tokens)
      if (t.kind == TokenKind.word) t.upper,
  ];
  String get first => words.isEmpty ? '' : words.first;
}

/// The statements of [s]; blank and comment-only parts are left out. Bodies written as BEGIN ATOMIC ... END and
/// rules with several actions stay in one piece.
List<SqlStatement> splitSql(String s) {
  final scan = scanSql(s);
  if (scan.open) throw const FormatException('A quote or comment is not closed.');
  final out = <SqlStatement>[];
  var cur = <SqlToken>[], depth = 0, parens = 0, routine = false;
  void finish(int end) {
    if (cur.isNotEmpty) out.add(SqlStatement(s.substring(cur.first.start, end), cur.first.start, cur));
    cur = [];
    depth = 0;
    parens = 0;
    routine = false;
  }

  for (final t in scan.tokens) {
    if (t.kind == TokenKind.space || t.kind == TokenKind.comment) continue;
    if (t.text == ';' && depth <= 0 && parens <= 0) {
      finish(t.start);
      continue;
    }
    cur.add(t);
    if (t.text == '(') parens++;
    if (t.text == ')') parens--;
    if (t.kind != TokenKind.word) continue;
    if (cur.length <= 4 && cur.first.upper == 'CREATE' && (t.upper == 'FUNCTION' || t.upper == 'PROCEDURE')) routine = true;
    if (routine) {
      if (t.upper == 'BEGIN' || t.upper == 'CASE') depth++;
      if (t.upper == 'END') depth--;
    }
  }
  finish(s.trimRight().length);
  return out;
}

const _changing = {
  'INSERT', 'UPDATE', 'DELETE', 'MERGE', 'DROP', 'TRUNCATE', 'ALTER', 'CREATE', 'GRANT', 'REVOKE', 'COMMENT', //
  'REINDEX', 'CLUSTER', 'VACUUM', 'REFRESH', 'CALL', 'DO', 'IMPORT', 'REASSIGN', 'SECURITY', 'LOCK', 'ANALYZE',
};

/// Whether a statement is meant to change something. This only decides which question the app asks first; the
/// lock itself is kept by the server, which runs everything else in a read-only transaction.
bool isWrite(SqlStatement st) {
  final w = st.words;
  if (w.isEmpty) return false;
  if (_changing.contains(w.first)) return true;
  if (w.first == 'COPY') return w.contains('FROM');
  if (w.first == 'WITH') return w.any(const {'INSERT', 'UPDATE', 'DELETE', 'MERGE'}.contains);
  if (w.first == 'EXPLAIN') return w.contains('ANALYZE') && w.any(const {'INSERT', 'UPDATE', 'DELETE', 'MERGE'}.contains);
  if (w.first == 'SELECT') return _topLevel(st).contains('INTO');
  return false;
}

/// Words outside parentheses.
List<String> _topLevel(SqlStatement st) {
  var depth = 0;
  final out = <String>[];
  for (final t in st.tokens) {
    if (t.text == '(') depth++;
    if (t.text == ')') depth--;
    if (depth == 0 && t.kind == TokenKind.word) out.add(t.upper);
  }
  return out;
}

/// Why a statement needs the typed confirmation everywhere, or null.
String? riskOf(SqlStatement st) {
  final w = st.words;
  if (w.isEmpty) return null;
  if (w.first == 'DROP') return 'This removes it for good, with everything in it.';
  if (w.first == 'TRUNCATE') return 'This removes every row in the table.';
  if (w.first == 'ALTER' && w.contains('DROP')) return 'This removes part of the database and what is stored in it.';
  for (var i = 0; i < w.length; i++) {
    // FOR UPDATE and ON CONFLICT DO UPDATE are not statements of their own.
    if (w[i] == 'UPDATE' && i > 0 && const {'FOR', 'DO', 'KEY', 'THEN', 'ON', 'BEFORE', 'AFTER', 'OR'}.contains(w[i - 1])) continue;
    if (w[i] == 'DELETE' && i > 0 && const {'THEN', 'ON', 'BEFORE', 'AFTER', 'OR'}.contains(w[i - 1])) continue;
    if ((w[i] == 'UPDATE' || w[i] == 'DELETE') && (i == 0 || w.first == 'WITH' || w.first == 'EXPLAIN')) {
      final rest = w.sublist(i);
      if (!rest.contains('WHERE')) return 'There is no WHERE, so the whole table changes.';
    }
  }
  return null;
}

const _txWords = {'BEGIN', 'START', 'COMMIT', 'END', 'ROLLBACK', 'ABORT', 'SAVEPOINT', 'RELEASE'};

/// Transaction commands, which belong to the Commit and Undo buttons; also the settings that would lift read only.
bool isTxControl(SqlStatement st) {
  final w = st.words;
  if (st.first == 'PREPARE') return w.contains('TRANSACTION');
  if (st.first == 'SET' || st.first == 'RESET') {
    return w.any(const {'TRANSACTION', 'CHARACTERISTICS', 'TRANSACTION_READ_ONLY'}.contains);
  }
  return _txWords.contains(st.first);
}

/// Statements PostgreSQL refuses inside a transaction, so they cannot be undone.
bool runsAlone(SqlStatement st) {
  final w = st.words;
  if (w.isEmpty) return false;
  if (w.first == 'VACUUM') return true;
  if (w.length > 1 && w.first == 'ALTER' && w[1] == 'SYSTEM') return true;
  if (w.length > 1 && (w.first == 'CREATE' || w.first == 'DROP') && (w[1] == 'DATABASE' || w[1] == 'TABLESPACE')) return true;
  if (w.first == 'REINDEX' && w.any(const {'DATABASE', 'SYSTEM'}.contains)) return true;
  return const {'CREATE', 'DROP', 'REINDEX', 'ALTER', 'REFRESH'}.contains(w.first) && w.contains('CONCURRENTLY') && w.first != 'REFRESH';
}

const keywords = {
  'SELECT', 'FROM', 'WHERE', 'JOIN', 'LEFT', 'RIGHT', 'INNER', 'OUTER', 'FULL', 'CROSS', 'ON', 'USING', 'GROUP', 'BY', //
  'ORDER', 'LIMIT', 'OFFSET', 'AS', 'AND', 'OR', 'NOT', 'NULL', 'IS', 'IN', 'DESC', 'ASC', 'INSERT', 'INTO', 'UPDATE',
  'SET', 'DELETE', 'VALUES', 'HAVING', 'DISTINCT', 'INTERVAL', 'DROP', 'TRUNCATE', 'ALTER', 'TABLE', 'CREATE', 'INDEX',
  'VIEW', 'UNIQUE', 'PRIMARY', 'KEY', 'REFERENCES', 'DEFAULT', 'WITH', 'RECURSIVE', 'UNION', 'ALL', 'EXCEPT', 'INTERSECT',
  'CASE', 'WHEN', 'THEN', 'ELSE', 'END', 'LIKE', 'ILIKE', 'BETWEEN', 'EXISTS', 'RETURNING', 'EXPLAIN', 'ANALYZE', 'COLUMN',
  'ADD', 'RENAME', 'TO', 'TRUE', 'FALSE', 'OVER', 'PARTITION', 'NULLS', 'FIRST', 'LAST', 'ANY', 'CAST', 'GRANT', 'REVOKE',
  'CONFLICT', 'DO', 'NOTHING', 'LATERAL', 'FOR', 'BEGIN', 'COMMIT', 'ROLLBACK', 'FILTER', 'FUNCTION', 'SCHEMA', 'DATABASE',
};

const _reserved = {
  'all', 'analyse', 'analyze', 'and', 'any', 'array', 'as', 'asc', 'asymmetric', 'authorization', 'binary', 'both', //
  'case', 'cast', 'check', 'collate', 'collation', 'column', 'concurrently', 'constraint', 'create', 'cross',
  'current_catalog', 'current_date', 'current_role', 'current_schema', 'current_time', 'current_timestamp',
  'current_user', 'default', 'deferrable', 'desc', 'distinct', 'do', 'else', 'end', 'except', 'false', 'fetch', 'for',
  'foreign', 'freeze', 'from', 'full', 'grant', 'group', 'having', 'ilike', 'in', 'initially', 'inner', 'intersect',
  'into', 'is', 'isnull', 'join', 'lateral', 'leading', 'left', 'like', 'limit', 'localtime', 'localtimestamp',
  'natural', 'not', 'notnull', 'null', 'offset', 'on', 'only', 'or', 'order', 'outer', 'overlaps', 'placing', 'primary',
  'references', 'returning', 'right', 'select', 'session_user', 'similar', 'some', 'symmetric', 'system_user', 'table',
  'tablesample', 'then', 'to', 'trailing', 'true', 'union', 'unique', 'user', 'using', 'variadic', 'verbose', 'when',
  'where', 'window', 'with',
  // Not reserved, but not usable as a bare column or function name everywhere.
  'between', 'bigint', 'bit', 'boolean', 'char', 'character', 'coalesce', 'dec', 'decimal', 'exists', 'extract', 'float',
  'greatest', 'grouping', 'inout', 'int', 'integer', 'interval', 'least', 'national', 'nchar', 'none', 'normalize',
  'nullif', 'numeric', 'out', 'overlay', 'position', 'precision', 'real', 'row', 'setof', 'smallint', 'substring',
  'time', 'timestamp', 'treat', 'trim', 'values', 'varchar', 'xmlattributes', 'xmlconcat', 'xmlelement', 'xmlexists',
  'xmlforest', 'xmlnamespaces', 'xmlparse', 'xmlpi', 'xmlroot', 'xmlserialize', 'xmltable',
};

final _plainName = RegExp(r'^[a-z_][a-z0-9_]*$');

/// A name as it must be written in SQL; quoted only when needed.
String ident(String name) => _plainName.hasMatch(name) && !_reserved.contains(name) ? name : '"${name.replaceAll('"', '""')}"';

/// A text literal. Connections always run with standard_conforming_strings on.
String literal(String? v) => v == null ? 'NULL' : "'${v.replaceAll("'", "''")}'";

final _clauses = RegExp(r'^(SELECT|FROM|WHERE|GROUP|ORDER|HAVING|LIMIT|OFFSET|UNION|EXCEPT|INTERSECT|VALUES|SET|RETURNING|WINDOW)$');
const _joinLead = {'LEFT', 'RIGHT', 'INNER', 'FULL', 'CROSS', 'NATURAL'};

/// Puts each clause on its own line and writes keywords in capitals. Only spacing and keyword case change.
String formatSql(String sql) {
  final scan = scanSql(sql);
  if (scan.open) return sql;
  final out = StringBuffer();
  var depth = 0, between = false, first = true, gap = false, lineComment = false, select = false;
  SqlToken? prev;
  for (final t in scan.tokens) {
    if (t.kind == TokenKind.space) {
      gap = true;
      continue;
    }
    final up = t.kind == TokenKind.word ? t.upper : '';
    final prevUp = prev?.kind == TokenKind.word ? prev!.upper : '';
    var breakBefore = '';
    if (t.text == ')') depth--;
    if (depth == 0 && !first) {
      if (_clauses.hasMatch(up) && !(up == 'FROM' && prevUp == 'DISTINCT') && !(up == 'SET' && prevUp == 'DO')) {
        // INSERT INTO t SELECT, UPDATE t SET, DELETE FROM: DELETE FROM stays together.
        breakBefore = up == 'FROM' && prevUp == 'DELETE' ? '' : '\n';
      } else if ((_joinLead.contains(up) && !_joinLead.contains(prevUp)) || (up == 'JOIN' && !_joinLead.contains(prevUp) && prevUp != 'OUTER')) {
        breakBefore = '\n';
      } else if (up == 'ON' && prev != null && _afterJoin(out.toString())) {
        breakBefore = '\n  ';
      } else if ((up == 'AND' || up == 'OR') && !between) {
        breakBefore = '\n  ';
      } else if (select && prev!.text == ',') {
        breakBefore = '\n       ';
      }
    }
    if (depth == 0) {
      if (up == 'SELECT') select = true;
      if (up == 'FROM' || t.text == ';') select = false;
    }
    if (up == 'BETWEEN') between = true;
    if (up == 'AND') between = false;
    if (lineComment) {
      out.write(breakBefore.isEmpty ? '\n' : breakBefore);
    } else if (breakBefore.isNotEmpty) {
      out.write(breakBefore);
    } else if (prev?.text == ';') {
      out.write('\n\n');
    } else if (gap && !first && t.text != ';' && t.text != ',') {
      out.write(' ');
    }
    out.write(keywords.contains(up) ? up : t.text);
    if (t.text == '(') depth++;
    lineComment = t.kind == TokenKind.comment && t.text.startsWith('--');
    prev = t;
    gap = false;
    first = false;
  }
  return out.toString();
}

bool _afterJoin(String soFar) {
  final line = soFar.substring(soFar.lastIndexOf('\n') + 1);
  return line.contains('JOIN');
}
