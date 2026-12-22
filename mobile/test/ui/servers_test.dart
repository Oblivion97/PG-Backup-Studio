import 'dart:io';

import 'phone.dart';

void main() {
  testWidgets('password, servers and tables without a key', skip: skipLive != null, (t) async {
    const db = 'pgbs_test_ui_servers';
    await onPhone(t, db, Env.development, savePassword: false, (p) async {
      p.n = 70;
      await p.tap('Connect');
      await p.until(() => p.sees('Password for Shop'), 'the question');
      await p.type('Password of postgres', 'wrong');
      await p.tap('Connect', last: true);
      await p.until(() => p.sees('did not accept'), 'the refusal');
      await p.shot('password');
      await p.type('Password of postgres', live().password!);
      await p.tap('Connect', last: true);
      await p.until(() => p.app.server != null, 'the connection');
      expect(p.native.secrets, isEmpty, reason: 'it was not asked to remember');
      expect(p.app.canEdit, isTrue);

      // Development: a plain write runs at once and still waits for Commit.
      await p.sql("UPDATE customers SET country = 'IN' WHERE id = 1");
      await p.run();
      await p.ran();
      expect(await saved(t, db, 'SELECT country FROM customers WHERE id = 1'), 'BD');
      await p.tap('Commit');
      await p.until(() => !p.app.pending, 'commit');
      expect(await saved(t, db, 'SELECT country FROM customers WHERE id = 1'), 'IN');

      await p.tap('Tables');
      await p.tap('notes');
      await p.tap('View and edit rows');
      await p.until(() => p.sees('no key here'), 'rows');
      expect(p.sees('has no primary key'), isTrue);
      await p.shot('no-key');
      await t.tap(find.byTooltip('Back'));
      await p.settle();
      await p.tap('big_orders');
      await p.tap('View rows');
      await p.until(() => p.sees('A view shows data'), 'view');
      await t.tap(find.byTooltip('Back'));
      await p.settle();

      await p.tap('Servers');
      await p.tap('Add server');
      await p.type('Paste a link (optional)', 'postgresql://u:p%40ss@${live().host}:5999/nowhere?sslmode=disable');
      await p.shot('add-server');
      await p.tap('Test');
      await p.until(() => p.sees('Could not') || p.sees('refused') || p.sees('reach'), 'the test');
      await p.tap('Save');
      await p.until(() => p.app.store.servers.length == 2, 'save');
      expect(p.native.secrets.values.single, 'p@ss');
      final file = await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        return [for (final f in Directory(p.native.dir).listSync().whereType<File>()) f.readAsStringSync()].join();
      });
      expect(file, isNot(contains('p@ss')), reason: 'passwords stay out of the plain file');
      await p.shot('two-servers');
    });
  });
}
