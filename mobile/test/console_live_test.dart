import 'package:flutter_test/flutter_test.dart';
import 'package:pgbs_mobile/core/draft.dart';
import 'package:pgbs_mobile/pg/catalog.dart';
import 'package:pgbs_mobile/pg/console.dart';
import 'package:pgbs_mobile/pg/wire.dart';

import 'live.dart';

const setup = [
  'CREATE TABLE t (id int PRIMARY KEY, v text)',
  "INSERT INTO t VALUES (1,'a'),(2,'b')",
  'CREATE SEQUENCE s',
  "CREATE FUNCTION sneaky() RETURNS int LANGUAGE plpgsql AS \$\$ BEGIN DELETE FROM t; RETURN 1; END \$\$",
];

void main() {
  test(
    'forgotten changes are undone by the server',
    () => withDatabase('pgbs_test_m_idle', setup, (cfg) async {
      final c = Console(cfg, forgotten: const Duration(milliseconds: 300)), eye = await PgConnection.connect(cfg);
      expect((await c.run('DELETE FROM t', canEdit: true)).changedRows, 2);
      await Future<void>.delayed(const Duration(milliseconds: 900));
      // The rows are free again for everybody else.
      expect((await eye.run('UPDATE t SET v = v')).changed, 2);
      await expectLater(c.commit(), throwsA(isA<Exception>()));
      expect(c.pending, false);
      expect((await eye.run('SELECT count(*) FROM t')).rows.single.single, '2');
      expect((await c.run('SELECT 1', canEdit: true)).error, null, reason: 'it connects again');
      await c.close();
      await eye.close();
    }),
    skip: skipLive,
  );

  test(
    'read only is kept by the server',
    () => withDatabase('pgbs_test_m_ro', setup, (cfg) async {
      final c = Console(cfg), eye = await PgConnection.connect(cfg);
      Future<String?> rows() async => (await eye.run('SELECT count(*) FROM t')).rows.single.single;
      Future<RunOutcome> locked(String s) => c.run(s, canEdit: false);
      expect((await locked('SELECT * FROM t')).error, null);
      for (final s in ['DELETE FROM t', 'SELECT sneaky()', "SELECT nextval('s')", 'SELECT 1; SELECT sneaky()']) {
        expect((await locked(s)).needsUnlock, true, reason: s);
      }
      for (final s in ['COMMIT; DELETE FROM t', 'BEGIN; SELECT sneaky()', 'SET TRANSACTION READ WRITE; SELECT sneaky()', 'SET transaction_read_only = off; SELECT sneaky()']) {
        final r = await locked(s);
        expect(r.refused != null || r.needsUnlock, true, reason: s);
      }
      await locked('SET default_transaction_read_only = off');
      await locked("SELECT set_config('transaction_read_only', 'off', true)");
      expect((await locked("SELECT set_config('transaction_read_only', 'off', false), sneaky()")).error, isNotNull);
      expect((await locked('SELECT sneaky()')).needsUnlock, true);
      expect(await rows(), '2');
      await c.close();
      await eye.close();
    }),
    skip: skipLive,
  );

  test(
    'changes wait for commit or undo',
    () => withDatabase('pgbs_test_m_tx', setup, (cfg) async {
      final c = Console(cfg), eye = await PgConnection.connect(cfg);
      Future<String?> rows() async => (await eye.run('SELECT count(*) FROM t')).rows.single.single;
      Future<RunOutcome> run(String s) => c.run(s, canEdit: true);
      expect((await run('SELECT 1')).wrote, false);
      expect(c.pending, false);
      var r = await run("INSERT INTO t VALUES (3,'c'),(4,'d')");
      expect((r.wrote, r.changedRows, c.pending, await rows()), (true, 2, true, '2'));
      // An error undoes only its own run.
      r = await run('DELETE FROM t WHERE id = 3; SELECT nope');
      expect((r.error!.code, r.results.last.errorOffset, c.pending), ('42703', 35, true));
      expect((await run('SELECT count(*) FROM t')).results.single.result!.rows.single.single, '4');
      await c.commit();
      expect((c.pending, await rows()), (false, '4'));
      await run('SELECT sneaky()');
      expect((c.pending, await rows()), (true, '4'));
      expect((await run('VACUUM t')).refused, isNotNull);
      await c.undo();
      expect((c.pending, await rows()), (false, '4'));
      r = await run('VACUUM t');
      expect((r.error, r.savedNow, c.pending), (null, true, false));
      r = await run("INSERT INTO t VALUES (9,'x'); INSERT INTO t VALUES (1,'dup')");
      expect((r.error!.code, c.pending, await rows()), ('23505', false, '4'));
      r = await c.run('SELECT pg_sleep(5)', canEdit: true, timeout: const Duration(milliseconds: 200));
      expect(r.error!.code, '57014');
      // Lost while changes are open.
      await run('DELETE FROM t');
      await eye.run("SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname = current_database() AND pid <> pg_backend_pid()");
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await expectLater(run('SELECT 1'), throwsA(isA<PgLost>()));
      expect((await run('SELECT 1')).error, null, reason: 'reconnects');
      expect(await rows(), '4');
      expect(await c.explain('SELECT * FROM t', analyze: true), contains('actual'));
      await expectLater(c.explain('DELETE FROM t', analyze: true), throwsA(isA<PgError>()));
      await c.close();
      await eye.close();
    }),
    skip: skipLive,
  );

  test(
    'a deferred check that fails at commit is reported',
    () => withDatabase('pgbs_test_m_def', [...setup, 'CREATE TABLE k (t int REFERENCES t DEFERRABLE INITIALLY DEFERRED)'], (cfg) async {
      final c = Console(cfg);
      await c.run('INSERT INTO k VALUES (99)', canEdit: true);
      await expectLater(c.commit(), throwsA(isA<PgError>()));
      expect(c.pending, false);
      await c.close();
    }),
    skip: skipLive,
  );

  test(
    'catalog, and every kind of table edit against a real table',
    () => withDatabase(
      'pgbs_test_m_edit',
      [
        "CREATE TYPE mood AS ENUM ('ok','bad')",
        'CREATE TABLE "Main" (id bigserial PRIMARY KEY, m mood DEFAULT \'ok\')',
        'CREATE TABLE p (id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, main bigint REFERENCES "Main", name varchar(20) NOT NULL, price numeric(8,2) DEFAULT 1, at timestamptz DEFAULT now(), up text GENERATED ALWAYS AS (upper(name)) STORED)',
        'CREATE INDEX p_name ON p (name)',
        'CREATE INDEX p_expr ON p (lower(name))',
        "INSERT INTO p (name) VALUES ('a'),('b'),('c')",
        'CREATE SCHEMA x',
        'CREATE TABLE x."Odd one" ("the key" int PRIMARY KEY)',
        'CREATE VIEW v AS SELECT 1 AS one',
      ],
      (cfg) async {
        final c = await PgConnection.connect(cfg);
        var cat = await Catalog.load(c);
        expect(cat.tables.map((t) => t.label), ['Main', 'p', 'v', 'x.Odd one']);
        expect(cat.find('Main')!.columns.last.options, ['ok', 'bad']);
        final p = cat.find('p')!;
        expect(p.columns.map((x) => (x.name, x.type, x.auto, x.generated, x.ref)), [
          ('id', 'bigint', true, false, null),
          ('main', 'bigint', false, false, 'Main'),
          ('name', 'varchar(20)', false, false, null),
          ('price', 'numeric(8,2)', false, false, null),
          ('at', 'timestamptz', false, false, null),
          ('up', 'text', false, true, null),
        ]);
        final idx = await loadIndexes(c, p);
        expect(idx.map((x) => (x.name, x.columns.join(), x.constraint)), [('p_pkey', 'id', true), ('p_expr', '', false), ('p_name', 'name', false)]);

        Future<TableDraft> draft() async {
          final d = TableDraft(p, idx);
          final r = await c.run('SELECT * FROM p ORDER BY id');
          for (final row in r.rows) {
            final v = {for (final (i, x) in row.indexed) 'c$i': x};
            d.rows.add(DraftRow('r${row.first}', {...v}, orig: v));
          }
          return d;
        }

        var d = await draft();
        d.rows[0].values = {...d.rows[0].values, 'c2': "it's", 'c3': '2.5', 'c4': null};
        d.rows[1].deleted = true;
        d.rows.add(DraftRow('n', {'c2': 'new'}));
        d.columns.add(DraftColumn('k', 'note', 'text', nullable: false, def: 'none'));
        d.column('c2').type = 'text';
        d.column('c3')
          ..def = '3'
          ..name = 'Cost';
        d.indexes.firstWhere((x) => x.name == 'p_expr').dropped = true;
        d.indexes.firstWhere((x) => x.name == 'p_name').dropped = true;
        d.indexes.add(DraftIndex('p_cost_idx', ['c3'], fresh: true));
        // Changing the type of a column that a calculated one uses is refused, and nothing else is kept.
        await expectLater(applyChanges(c, d.changes()), throwsA(isA<PgError>()));
        expect((await c.run('SELECT count(*) FROM p')).rows.single.single, '3');
        expect(c.tx, TxStatus.idle);
        d.column('c2').type = 'varchar(20)';
        await applyChanges(c, d.changes());
        expect((await c.run('SELECT name, "Cost", note, up, at IS NULL FROM p ORDER BY id')).rows, [
          ["it's", '2.50', 'none', "IT'S", 't'],
          ['c', '1.00', 'none', 'C', 'f'],
          ['new', '3.00', 'none', 'NEW', 'f'],
        ]);

        cat = await Catalog.load(c);
        final d2 = TableDraft(cat.find('p')!, await loadIndexes(c, cat.find('p')!));
        final gone = {'c0': '999', 'c2': 'x'};
        d2.rows.addAll([
          DraftRow('n', {'c2': 'first'}),
          DraftRow('r', {...gone, 'c2': 'y'}, orig: gone),
        ]);
        await expectLater(applyChanges(c, d2.changes()), throwsA(isA<PgError>().having((e) => e.message, 'm', contains('Nothing was saved'))));
        expect((await c.run('SELECT count(*) FROM p')).rows.single.single, '3');

        final n = TableDraft.create()..name = 'suppliers';
        n.columns.add(DraftColumn('k1', 'active', 'boolean', nullable: false, def: 'true'));
        await applyChanges(c, n.changes());
        final odd = TableDraft(cat.find('x.Odd one')!, const [])..name = 'even';
        await applyChanges(c, odd.changes());
        cat = await Catalog.load(c);
        expect(cat.tables.map((t) => t.label), containsAll(['suppliers', 'x.even']));
        expect((await loadRoles(c)).any((r) => r.name == cfg.user), true);
        expect(await loadDatabases(c), contains(cfg.database));
        final other = await PgConnection.connect(cfg);
        final s = (await loadSessions(c)).where((x) => x.database == cfg.database).single;
        expect((s.canStop, await stopSession(c, s.pid, disconnect: true)), (true, true));
        await other.close();
        await c.close();
      },
    ),
    skip: skipLive,
  );
}
