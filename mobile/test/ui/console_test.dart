import 'phone.dart';

void main() {
  testWidgets('console on Production', skip: skipLive != null, (t) async {
    const db = 'pgbs_test_ui_console';
    await onPhone(t, db, Env.production, (p) async {
      await p.shot('servers');
      await connect(p);
      expect(p.app.canEdit, isFalse);
      await p.shot('empty');

      await t.tap(find.byType(TextField));
      await p.keyboard(290);
      await p.shot('typing-empty');
      expect(p.sees('Servers'), isFalse, reason: 'the bottom bar makes room for the keys');
      await t.enterText(find.byType(TextField), 'SELECT * FROM ord');
      await p.settle();
      await p.shot('typing-half');
      expect(find.text('orders'), findsWidgets);
      await p.tap('orders', last: true);
      expect(p.app.tab.text.text, 'SELECT * FROM orders ');
      await t.enterText(find.byType(TextField), 'SELECT *\nFROM orders o\nJOIN ');
      await p.settle();
      await p.shot('typing-join');
      await p.tap('Done');
      await p.keyboard(0);

      await p.sql('SELECT c.name, count(*) AS orders, sum(o.total) AS spent\nFROM customers c\nJOIN orders o ON o.customer_id = c.id\nGROUP BY c.name\nORDER BY spent DESC\nLIMIT 10;');
      await p.shot('editor');
      await p.run();
      await p.ran();
      expect(p.sees('10 rows, '), isTrue);
      await p.shot('results');
      await p.tap('name');
      expect(p.app.tab.sort, 0);
      await p.tap('Chart');
      await p.shot('chart');
      await p.tap('Table');
      await t.tap(find.text(p.app.tab.current!.result!.rows.first.first!));
      await p.settle();
      await p.shot('row');
      await p.tap('Close');
      await p.tap('Share');
      await p.shot('share');
      await p.tap('CSV file');
      expect(p.native.shared.single, contains('name,orders,spent'));

      // A write: unlock, type the name, look, undo.
      await p.sql('DELETE FROM orders');
      await p.run();
      expect(p.sees('Production is read only'), isTrue);
      await p.shot('locked');
      await p.tap('Allow changes for 10 minutes');
      expect(p.sees('This affects every row'), isTrue);
      await p.tap('Run on Production');
      expect(p.app.running, isFalse, reason: 'the name was not typed');
      await p.type('Type $db to run it', db);
      await p.shot('guard');
      await p.tap('Run on Production');
      await p.ran();
      expect(p.sees('250 rows changed.'), isTrue);
      expect(p.app.pending, isTrue);
      await p.shot('changed');
      expect(await saved(t, db, 'SELECT count(*) FROM orders'), '250');
      await t.pump(const Duration(minutes: 11));
      expect(p.app.canEdit, isTrue, reason: 'open changes keep the lock open');
      await p.tap('Undo changes');
      await p.until(() => !p.app.pending, 'undo');
      expect(p.app.canEdit, isFalse, reason: 'the 10 minutes are over');
      expect(await saved(t, db, 'SELECT count(*) FROM orders'), '250');

      // An error shows where it is.
      await p.sql('SELECT nope FROM orders');
      await p.run();
      await p.ran();
      expect(p.sees('column "nope" does not exist'), isTrue);
      await p.shot('error');
      await p.tap('Show in the SQL');
      expect(p.app.tab.text.selection.extentOffset, 7);
      await p.tap('Done');

      // Cancel.
      await p.sql('SELECT pg_sleep(30)');
      await p.run();
      await p.until(() => p.app.running, 'the start');
      await p.shot('running');
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await p.tap('Cancel');
      await p.ran();
      expect(p.sees('canceling statement'), isTrue);

      await p.sql('SELECT * FROM orders WHERE id = 5');
      await p.tap('Tools');
      await p.shot('tools');
      await p.tap('Explain plan');
      await p.until(() => p.app.tab.plan != null || p.app.tab.failure != null, 'the plan');
      expect(p.app.tab.plan, contains('orders'));
      await p.shot('plan');
      await p.tap('Edit SQL');
      await p.tap('Tools');
      await p.tap('Save this query');
      await p.type('Name', 'Order five');
      await p.tap('Save');
      expect(p.app.store.saved.single.title, 'Order five');
      await p.tap('Saved', last: true);
      await p.shot('saved');
      await p.tap('History');
      await p.shot('history');
      await p.tap('Query');
      await t.tap(find.byTooltip('Find anything'));
      await p.settle();
      await p.type('Tables, columns, queries and actions', 'cust');
      await p.shot('find');
      await p.tap('Close');
      await p.tap('Ask');
      await p.shot('ask');
      await p.tap('Close');
      await p.tap('Servers');
      await p.shot('servers-connected');
      await p.tap('Sessions');
      await p.until(() => !p.sees('Loading'), 'sessions');
      await p.shot('sessions');
      await t.tap(find.byTooltip('Back'));
      await p.settle();
      await p.tap('Users and access');
      await p.until(() => p.sees('postgres'), 'users');
      await p.shot('users');
      await t.tap(find.byTooltip('Back'));
      await p.settle();
    });
  });
}
