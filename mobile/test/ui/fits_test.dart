import 'phone.dart';

void main() {
  // Large text, a small phone, and a phone on its side: nothing may overflow.
  for (final (name, size, text) in const [('small', Size(320, 568), 1.0), ('large-text', Size(360, 740), 1.6), ('sideways', Size(844, 390), 1.0)]) {
    testWidgets('fits: $name', skip: skipLive != null, (t) async {
      await onPhone(t, 'pgbs_test_ui_${name.replaceAll('-', '_')}', Env.production, size: size, text: text, (p) async {
        p.n = 80 + size.width ~/ 100;
        await connect(p);
        await t.tap(find.byType(TextField));
        await p.keyboard(size.height < 400 ? 190 : 260);
        await t.enterText(find.byType(TextField), 'SELECT * FROM ord');
        await p.settle();
        await p.shot('$name-typing');
        expect(p.app.tab.text.text, 'SELECT * FROM ord');
        expect(t.getSize(find.byKey(const ValueKey('work'))).height, greaterThan(70), reason: 'room to see the query');
        await p.tap('Done');
        await p.keyboard(0);
        await p.sql('SELECT * FROM orders');
        await p.run();
        await p.ran();
        await p.shot('$name-results');
        await p.tap('Tables');
        await p.shot('$name-tables');
        await p.tap('customers');
        await t.scrollUntilVisible(find.text('View and edit rows'), 60, scrollable: find.byType(Scrollable).last);
        await p.settle();
        await p.tap('View and edit rows');
        await p.until(() => p.sees('40 rows'), 'rows');
        await p.tap('Turn on editing');
        await p.tap('Add row');
        await p.shot('$name-row');
        await p.tap('Close');
        await p.tap('Structure');
        await t.tap(find.byTooltip('Back'));
        await p.settle();
        await p.tap('Settings');
        await p.shot('$name-settings');
        for (final x in ['App lock', 'Open source licences']) {
          await t.scrollUntilVisible(find.text(x), 80, scrollable: find.byType(Scrollable).last);
          await p.settle();
          await p.shot('$name-settings-${x.split(' ').first}');
        }
        await p.tap('Servers');
        await t.tap(find.byTooltip('Change Shop'));
        await p.settle();
        await p.shot('$name-server');
      });
    });
  }
}
