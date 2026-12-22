import 'phone.dart';

void main() {
  testWidgets('tables on Production', skip: skipLive != null, (t) async {
    const db = 'pgbs_test_ui_tables';
    await onPhone(t, db, Env.production, (p) async {
      p.n = 40;
      await connect(p);
      await p.tap('Tables');
      await p.tap('orders');
      await p.shot('tables');
      await p.tap('View and edit rows');
      await p.until(() => p.sees('250 rows') && !p.sees('about') && !p.sees('Loading'), 'rows');
      expect(p.sees('Turn on editing'), isTrue);
      await p.shot('rows');
      await p.tap('Filter');
      await p.tap('status');
      await p.tap('is');
      await p.type('Value', 'paid');
      expect(p.sees("WHERE status = 'paid'"), isTrue);
      await p.shot('filter');
      await p.tap('Show rows');
      await p.until(() => p.sees("status is paid") && !p.sees('Loading'), 'filtered rows');
      await p.shot('filtered');
      await t.tap(find.bySemanticsLabel(RegExp('^Remove filter')));
      await p.until(() => p.sees('250 rows') && !p.sees('about') && !p.sees('Loading'), 'all rows');

      await p.tap('Turn on editing');
      await p.tap('37.50');
      await p.type('total  numeric(10,2)', '99.25');
      expect(p.sees('Was 37.50'), isTrue);
      await p.shot('edit-row');
      await p.tap('Keep edit');
      await p.tap('74.50');
      await p.tap('Delete');
      await p.tap('Add row');
      await p.type('customer_id  integer', '3');
      await p.type('total  numeric(10,2)', '12');
      await p.tap('Keep row');
      expect(p.sees('Review 3 changes'), isTrue);
      await p.shot('pending');
      await t.tap(find.byTooltip('Back'));
      await p.settle();
      expect(p.sees('Apply or discard these changes before leaving.'), isTrue);
      await p.shot('review');
      await p.tap('Apply to production');
      await p.until(() => p.sees('3 changes applied'), 'apply');
      await p.until(() => p.sees('250 rows') && !p.sees('about') && !p.sees('Loading'), 'reload');
      expect(await saved(t, db, 'SELECT total FROM orders WHERE id = 1'), '99.25');
      expect(await saved(t, db, 'SELECT count(*) FROM orders WHERE id = 2'), '0');
      expect(await saved(t, db, 'SELECT total FROM orders WHERE customer_id = 3 ORDER BY id DESC LIMIT 1'), '12.00');

      await p.tap('Structure');
      await p.shot('structure');
      await p.tap('Add column');
      await p.type('Name', 'note');
      await p.shot('column');
      await p.tap('Keep column');
      await p.tap('status');
      await p.tap('Drop column');
      await p.tap('Review 2 changes');
      await p.shot('drop-review');
      await p.tap('Apply to production');
      expect(p.sees('changes applied'), isFalse, reason: 'the name was not typed');
      await p.type('Type orders to continue', 'orders');
      await p.tap('Apply to production');
      await p.until(() => p.sees('2 changes applied'), 'apply structure');
      expect(
        await saved(t, db, "SELECT string_agg(attname, ',' ORDER BY attnum) FROM pg_attribute WHERE attrelid = 'orders'::regclass AND attnum > 0 AND NOT attisdropped"),
        'id,customer_id,total,created_at,note',
      );
      await p.until(() => !p.sees('Loading') && find.byTooltip('Back').evaluate().isNotEmpty);
      await t.tap(find.byTooltip('Back'));
      await p.settle();

      await p.tap('New table');
      await p.type('Table name', 'coupons');
      await p.shot('new-table');
      await t.tap(find.byTooltip('Back'));
      await p.settle();
      expect(p.sees('Apply or discard these changes before leaving.'), isTrue, reason: 'a started table is not lost');
      await p.tap('Close');
      await p.tap('Review SQL');
      await p.shot('create');
      await p.tap('Create table', last: true);
      await p.until(() => p.sees('Created coupons'), 'create');
      expect(await saved(t, db, "SELECT to_regclass('coupons')::text"), 'coupons');
      await p.until(() => p.sees('No rows yet'));
      await p.tap('Structure');
      await t.scrollUntilVisible(find.text('Drop table'), 200, scrollable: find.byType(Scrollable).last);
      await p.settle();
      await p.tap('Drop table');
      await p.type('Type coupons to continue', 'coupons');
      await p.tap('Apply to production');
      await p.until(() => p.sees('Dropped coupons'), 'drop');
      expect(await saved(t, db, "SELECT to_regclass('coupons')::text"), 'NULL');
    });
  });
}
