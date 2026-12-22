import 'phone.dart';

void main() {
  Future<void> openFirst(WidgetTester t, Phone p, String sql, String cell) async {
    await p.sql(sql);
    await p.run();
    await p.ran();
    await t.tap(find.text(cell).hitTestable().first);
    await p.settle();
  }

  Future<void> edit(Phone p, [String button = 'Edit row']) async {
    await p.tap(button);
    await p.until(() => !p.app.running && !p.sees('Loading'), 'the row');
  }

  Future<void> save(Phone p) async {
    await p.tap('Save');
    await p.until(() => !p.app.running && !p.sees('Saving'), 'saving');
  }

  testWidgets('a row is edited in the popup of a result', skip: skipLive != null, (t) async {
    const db = 'pgbs_test_ui_editrow';
    await onPhone(t, db, Env.staging, (p) async {
      await connect(p);
      await openFirst(t, p, 'SELECT id, name AS customer, country FROM customers ORDER BY id LIMIT 3', '1');
      await p.shot('row-view');
      await edit(p);
      expect(p.sees('From customers'), isTrue);
      await p.type('name  text', "O'Brien & Co");
      await p.shot('row-edit');
      await save(p);
      expect(p.app.pending, isTrue);
      expect(p.app.tab.current!.result!.rows.first, ['1', "O'Brien & Co", 'BD'], reason: 'the result shows the new value');
      await p.shot('row-saved');
      expect(await saved(t, db, 'SELECT name FROM customers WHERE id = 1'), isNot("O'Brien & Co"));

      // Undo takes the shown value back too.
      await p.tap('Undo changes');
      await p.until(() => !p.app.pending, 'undo');
      expect(await saved(t, db, 'SELECT name FROM customers WHERE id = 1'), 'Dhaka Mart 1');

      // Commit keeps it; a second edit starts from the first, uncommitted one.
      await openFirst(t, p, 'SELECT id, name, country FROM customers ORDER BY id LIMIT 3', '1');
      await edit(p);
      await p.type('name  text', 'One');
      await save(p);
      await t.tap(find.text('1').hitTestable().first);
      await p.settle();
      await edit(p);
      await p.type('country  text', 'NP');
      await save(p);
      expect(p.app.tab.current!.result!.rows.first, ['1', 'One', 'NP']);
      await p.tap('Commit');
      await p.until(() => !p.app.pending, 'commit');
      expect(await saved(t, db, "SELECT name || '/' || country FROM customers WHERE id = 1"), 'One/NP');
    });
  });

  testWidgets('every kind of column has its own input', skip: skipLive != null, (t) async {
    const db = 'pgbs_test_ui_editkinds';
    await onPhone(t, db, Env.staging, (p) async {
      await connect(p);
      await openFirst(t, p, 'SELECT * FROM samples', '1');
      await edit(p);
      await p.shot('kinds-top');
      Future<void> show(Finder f) async {
        await t.ensureVisible(f.first);
        await p.settle();
      }

      final box = find.byType(Checkbox);
      expect(t.widget<Checkbox>(box).value, isTrue);
      await t.tap(box);
      await p.settle();
      expect(p.sees('Was true'), isTrue);
      await t.tap(box);
      await p.settle();
      expect(p.sees('Was true'), isFalse, reason: 'back to the saved value');
      await t.tap(box);
      await p.type('small  smallint', '40000');
      expect(p.sees('The largest smallint is 32767'), isTrue);
      await p.tap('Save');
      expect(p.sees('small: The largest smallint is 32767'), isTrue);
      await p.type('small  smallint', '12x');
      await p.type('small  smallint', '12');
      await p.type('big  bigint', '9,007,199,254,740,995');
      await p.type('price  numeric(6,2)', '99.95');

      Finder pick(int n) => find.byTooltip('Pick a date').at(n);
      await show(pick(0));
      await t.tap(pick(0));
      await p.settle();
      await p.shot('kinds-calendar');
      await t.tap(find.text('24'));
      await t.tap(find.text('OK'));
      await p.settle();
      expect(p.sees('Was 2026-02-10'), isTrue);

      await show(pick(1));
      await t.tap(pick(1));
      await p.settle();
      await t.tap(find.text('11'));
      await t.tap(find.text('OK'));
      await p.settle();
      await p.shot('kinds-clock');
      await t.tap(find.text('OK'));
      await p.settle();
      await p.shot('kinds-middle');

      await show(find.text('busy'));
      await t.tap(find.text('busy'));
      await p.settle();
      await p.type('doc  jsonb', '{"a": }');
      expect(p.sees('not valid JSON'), isTrue);
      await p.type('doc  jsonb', '{"a": 2}');
      await p.type('code  varchar(5)', 'abcdef');
      expect(p.sees('At most 5 characters'), isTrue);
      await p.type('code  varchar(5)', 'xyz');
      await show(find.text('doc  jsonb', findRichText: true));
      await p.shot('kinds-bottom');
      await save(p);
      expect(p.app.pending, isTrue);
      await p.tap('Commit');
      await p.until(() => !p.app.pending, 'commit');
      expect(
        await saved(t, db, "SELECT concat_ws('|', ok, small, big, price, day, to_char(at, 'YYYY-MM-DD MI:SS'), clock, mood, code, doc) FROM samples"),
        'f|12|9007199254740995|99.95|2026-02-24|2026-02-11 30:15|09:15:20|busy|xyz|{"a": 2}',
      );
    });
  });

  testWidgets('joins, missing keys and rows that changed meanwhile', skip: skipLive != null, (t) async {
    const db = 'pgbs_test_ui_editjoin';
    await onPhone(t, db, Env.staging, (p) async {
      await connect(p);
      await openFirst(t, p, 'SELECT o.id AS nr, c.id AS cust, c.name, o.status FROM orders o JOIN customers c ON c.id = o.customer_id ORDER BY o.id LIMIT 60', '1');
      expect(find.text('Edit orders'), findsOneWidget);
      await edit(p, 'Edit customers');
      await p.type('name  text', 'Everywhere');
      await save(p);
      final rows = p.app.tab.current!.result!.rows;
      expect(rows.where((r) => r[1] == '2').map((r) => r[2]).toSet(), {'Everywhere'}, reason: 'every line of that customer');
      expect(rows.where((r) => r[2] == 'Everywhere').map((r) => r[1]).toSet(), {'2'});
      await p.tap('Undo changes');
      await p.until(() => !p.app.pending, 'undo');

      for (final (sql, cell, why) in [
        ("SELECT name FROM customers WHERE id = 1", 'Dhaka Mart 1', 'add id to the query'),
        ('SELECT * FROM notes', 'no key here', 'has no primary key'),
        ("SELECT count(*) || ' in all' AS n FROM orders", '250 in all', 'calculated'),
        ("SELECT total FROM big_orders ORDER BY id LIMIT 1", '518.50', 'is a view'),
        ('SELECT a.id, a.name, b.id AS other FROM customers a JOIN customers b ON b.id = a.id + 1 WHERE a.id = 1', 'Dhaka Mart 1', 'more than once'),
      ]) {
        await openFirst(t, p, sql, cell);
        expect(p.sees(why), isTrue, reason: sql);
        expect(find.text('Edit row'), findsNothing, reason: sql);
        await p.tap('Close');
      }

      // An empty side of an outer join has no row to edit.
      await openFirst(t, p, 'SELECT n.body, c.id, c.name FROM notes n LEFT JOIN customers c ON false', 'no key here');
      expect(p.sees('There is no customers row'), isTrue);
      await p.tap('Close');

      // Deleted by someone else while it is being edited.
      await saved(t, db, "INSERT INTO customers VALUES (90, 'Gone') RETURNING id");
      await openFirst(t, p, 'SELECT id, name FROM customers WHERE id = 90', '90');
      await edit(p);
      await p.type('name  text', 'Late');
      await saved(t, db, 'DELETE FROM customers WHERE id = 90 RETURNING id');
      await save(p);
      expect(p.sees('changed or deleted by someone else'), isTrue);
      expect(p.app.pending, isFalse);
      await p.shot('row-gone');
    });
  });

  testWidgets('Production asks before a row is changed', skip: skipLive != null, (t) async {
    const db = 'pgbs_test_ui_editprod';
    await onPhone(t, db, Env.production, (p) async {
      await connect(p);
      await openFirst(t, p, 'SELECT id, name FROM customers ORDER BY id LIMIT 3', '1');
      await p.tap('Edit row');
      expect(p.sees('Production is read only'), isTrue);
      await p.tap('Allow changes for 10 minutes');
      await p.until(() => !p.app.running && p.sees('From customers'), 'the row');
      await p.type('name  text', 'Prod');
      await p.tap('Save');
      expect(p.app.running, isFalse);
      expect(p.app.pending, isFalse, reason: 'the name was not typed');
      await p.shot('row-guard');
      await p.type('Type $db to run it', db);
      await p.tap('Run on Production');
      await p.until(() => p.app.pending, 'saving');
      expect(p.app.tab.current!.result!.rows.first.last, 'Prod');
      expect(await saved(t, db, 'SELECT name FROM customers WHERE id = 1'), 'Dhaka Mart 1');
    });
  });
}
