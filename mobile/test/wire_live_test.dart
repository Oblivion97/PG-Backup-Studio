import 'package:flutter_test/flutter_test.dart';
import 'package:pgbs_mobile/pg/wire.dart';

import 'live.dart';

Matcher pgError(String code) => throwsA(isA<PgError>().having((e) => e.code, 'code', code));
Matcher lost(String part) => throwsA(isA<PgLost>().having((e) => e.message, 'message', contains(part)));

void main() {
  test('login, encryption and refusals', () async {
    final tls = await PgConnection.connect(live(ssl: SslMode.require));
    expect(tls.encrypted, true);
    expect((await tls.run('SELECT ssl FROM pg_stat_ssl WHERE pid = pg_backend_pid()')).rows, [
      ['t'],
    ]);
    await tls.close();
    final plain = await PgConnection.connect(live(ssl: SslMode.disable));
    expect(plain.encrypted, false);
    await plain.close();
    // The test server's certificate is self-signed.
    await expectLater(PgConnection.connect(live(ssl: SslMode.verifyFull)), lost('could not be verified'));
    await expectLater(PgConnection.connect(live(password: 'wrong')), pgError('28P01'));
    await expectLater(PgConnection.connect(live(password: '')), pgError('28P01'));
    await expectLater(PgConnection.connect(live(db: 'pgbs_no_such')), pgError('3D000'));
    await expectLater(PgConnection.connect(live(port: 1)), lost('Could not reach'));
  }, skip: skipLive);

  test('values, limits, notices and one statement per call', () async {
    final c = await PgConnection.connect(live());
    final r = await c.run(r"SELECT NULL, '', 'é日😀', 1.50::numeric, $1::text", params: ["it's"]);
    expect(r.rows.single, [null, '', 'é日😀', '1.50', "it's"]);
    expect(r.columns[3].isNumber, true);
    final cut = await c.run('SELECT generate_series(1, 1000000000)', maxRows: 10);
    expect((cut.rows.length, cut.truncated), (10, true));
    expect((await c.run('SELECT g FROM generate_series(1,10) g', maxRows: 10)).truncated, false);
    final big = await c.run("SELECT repeat('x', 5000000), g FROM generate_series(1,3) g");
    expect(big.rows.map((x) => x.first!.length), [5000000, 5000000, 5000000]);
    await expectLater(c.run('SELECT 1; SELECT 2'), pgError('42601'));
    expect((await c.run(r"DO $$ BEGIN RAISE NOTICE 'hi'; END $$")).notices, ['NOTICE: hi']);
    expect((await c.run('COPY (SELECT 1, 2) TO STDOUT')).rows, [
      ['1\t2'],
    ]);
    await c.run('CREATE TEMP TABLE t (a int)');
    await expectLater(c.run('COPY t FROM STDIN'), pgError('57014'));
    expect((await c.run('INSERT INTO t VALUES (1), (2)')).changed, 2);
    final all = await Future.wait([for (var i = 0; i < 20; i++) c.run('SELECT $i')]);
    expect(all.map((x) => x.rows.single.single), [for (var i = 0; i < 20; i++) '$i']);
    await c.close();
  }, skip: skipLive);

  test(
    'cancel stops the query, and a killed connection is noticed',
    () async {
      for (final ssl in [SslMode.disable, SslMode.require]) {
        final c = await PgConnection.connect(live(ssl: ssl));
        final slow = expectLater(c.run('SELECT pg_sleep(20)'), pgError('57014'));
        await Future<void>.delayed(const Duration(milliseconds: 200));
        await c.cancel();
        await slow;
        final pid = (await c.run('SELECT pg_backend_pid()')).rows.single.single;
        final other = await PgConnection.connect(live());
        final hit = expectLater(c.run('SELECT pg_sleep(20)'), throwsA(anything));
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await other.run('SELECT pg_terminate_backend($pid)');
        await hit;
        await expectLater(c.run('SELECT 1'), lost('lost'));
        await other.close();
      }
    },
    skip: skipLive,
    timeout: const Timeout(Duration(seconds: 30)),
  );
}
