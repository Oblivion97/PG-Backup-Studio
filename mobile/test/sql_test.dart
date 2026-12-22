import 'package:flutter_test/flutter_test.dart';
import 'package:pgbs_mobile/pg/scram.dart';
import 'package:pgbs_mobile/pg/sql.dart';

List<String> split(String s) => splitSql(s).map((x) => x.text).toList();
SqlStatement one(String s) => splitSql(s).single;

void main() {
  test('scram answers a well-formed challenge', () {
    final c = _Rfc();
    expect(c.answer(r'r=rOprNGfwEbeRWgbNEkqO%hvYDpWUa2RaTCAfuxFIlj)hNlF$k0,s=W22ZaJ0SNY7soEsUEjb6gQ==,i=4096'), contains('p='));
  });

  test('statements that hold semicolons stay whole', () {
    for (final s in [
      "SELECT 'a;b''c;'",
      r"SELECT E'it\'s; \\'",
      'SELECT "a;""b" FROM t',
      r'SELECT $$ ; $$',
      r'SELECT $f$ $$ ; $f$',
      'SELECT /* a /* nested ; */ still ; */ 1',
      'SELECT 1 -- comment ; here\n + 2',
      r"SELECT U&'d\0061t; '",
      'CREATE RULE r AS ON INSERT TO t DO ALSO (INSERT INTO a VALUES (1); INSERT INTO b VALUES (2))',
      'CREATE OR REPLACE FUNCTION f(x int) RETURNS int LANGUAGE sql BEGIN ATOMIC SELECT CASE WHEN x > 0 THEN 1 END; SELECT 2; END',
    ]) {
      expect(split('$s;'), [s]);
    }
    expect(split(r'SELECT a$b$ FROM t; SELECT 2;'), [r'SELECT a$b$ FROM t', 'SELECT 2']);
    expect(split("SELECT 'üñ 日本';\r\n-- only a comment\n;;SELECT 2\n"), ["SELECT 'üñ 日本'", 'SELECT 2']);
    expect(split('  -- nothing\n'), isEmpty);
    for (final s in ["SELECT 'abc", r'SELECT $$ x', 'SELECT /* x', 'SELECT "x']) {
      expect(() => splitSql(s), throwsFormatException);
    }
  });

  test('tokens are exactly the input', () {
    for (final s in ["a.b=1.5e3::x '' \$1 é", "'open", '1..2 "q""', r'$x$ $y$ $x$z']) {
      expect(scanSql(s).tokens.map((t) => t.text).join(), s);
    }
  });

  test('what counts as a change', () {
    for (final s in [
      'insert into t values (1)',
      '/* x */ UPDATE t SET a=1',
      'WITH x AS (DELETE FROM t RETURNING *) SELECT * FROM x',
      'DO \$\$ begin end \$\$',
      'SELECT * INTO n FROM t',
      'EXPLAIN ANALYZE DELETE FROM t',
      'COPY t FROM STDIN',
      'CALL p()',
      'VACUUM',
    ]) {
      expect(isWrite(one(s)), true, reason: s);
    }
    for (final s in ["SELECT 'delete'", 'SELECT extract(epoch from now())', 'SHOW all', 'EXPLAIN DELETE FROM t', 'COPY t TO STDOUT', 'TABLE t', 'SELECT * FROM t FOR UPDATE']) {
      expect(isWrite(one(s)), false, reason: s);
    }
  });

  test('risky statements', () {
    for (final s in [
      'UPDATE t SET a=1',
      'delete from t',
      "DELETE FROM t -- WHERE x",
      "UPDATE t SET a='where'",
      'DROP TABLE t',
      'TRUNCATE t',
      'ALTER TABLE t DROP COLUMN a',
      'WITH x AS (SELECT 1) DELETE FROM t',
    ]) {
      expect(riskOf(one(s)), isNotNull, reason: s);
    }
    for (final s in [
      'UPDATE t SET a=1 WHERE id=1',
      'SELECT 1 FOR UPDATE',
      'INSERT INTO t VALUES (1) ON CONFLICT (a) DO UPDATE SET a=1',
      'ALTER TABLE t ADD a int',
      'WITH x AS (SELECT 1) SELECT * FROM x FOR UPDATE',
    ]) {
      expect(riskOf(one(s)), null, reason: s);
    }
  });

  test('transaction words and lock-lifting settings are refused', () {
    for (final s in [
      'BEGIN',
      'commit',
      'ROLLBACK',
      'SET TRANSACTION READ WRITE',
      'SET SESSION CHARACTERISTICS AS TRANSACTION READ WRITE',
      'SET transaction_read_only = off',
      "PREPARE TRANSACTION 'x'",
    ]) {
      expect(isTxControl(one(s)), true, reason: s);
    }
    expect(isTxControl(one("SET search_path = 'x'")), false);
    expect(isTxControl(one('PREPARE p AS SELECT 1')), false);
  });

  test('names and literals', () {
    expect([ident('orders'), ident('Log'), ident('when'), ident('a"b'), ident('user')], ['orders', '"Log"', '"when"', '"a""b"', '"user"']);
    expect(literal("it's"), "'it''s'");
  });

  test('format changes only spacing and keyword case', () {
    const q =
        "select c.name, count(*) as n from orders o left join customers c on c.id=o.customer_id where a between 1 and 2 and s='from x' group by c.name order by n desc limit 10; -- end\ndelete from t where id=1";
    final f = formatSql(q);
    expect(
      f,
      "SELECT c.name,\n       count(*) AS n\nFROM orders o\nLEFT JOIN customers c\n  ON c.id=o.customer_id\nWHERE a BETWEEN 1 AND 2\n  AND s='from x'\nGROUP BY c.name\nORDER BY n DESC\nLIMIT 10;\n\n-- end\nDELETE FROM t\nWHERE id=1",
    );
    List<String> solid(String s) => [
      for (final t in scanSql(s).tokens)
        if (t.kind != TokenKind.space) t.kind == TokenKind.word ? t.upper : t.text,
    ];
    expect(solid(f), solid(q));
    expect(formatSql(f), f);
    expect(formatSql("select 'open"), "select 'open");
  });
}

/// The RFC example names the user, which PostgreSQL clients leave empty, so only the shape is checked here;
/// the live test checks the exchange against a real server.
class _Rfc extends ScramClient {
  _Rfc() : super('pencil', nonce: 'rOprNGfwEbeRWgbNEkqO');
}
