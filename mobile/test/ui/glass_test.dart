import 'package:pgbs_mobile/app.dart';
import 'package:pgbs_mobile/ui/glass.dart';
import 'package:pgbs_mobile/ui/icons.dart';
import 'package:pgbs_mobile/ui/nav.dart';

import 'phone.dart';

void main() {
  testWidgets('the light in the bar goes to the open tab, also on the first change', skip: skipLive != null, (t) async {
    await onPhone(t, 'pgbs_test_ui_glass', Env.staging, (p) async {
      /// The icons in the bar that are filled.
      List<Ic> lit() => [
        for (final w in t.widgetList<CustomPaint>(find.descendant(of: find.byType(NavBar), matching: find.byType(CustomPaint))))
          if (w.painter case final IconPainter i when i.on > .9) i.icon,
      ];
      expect(lit(), [Ic.servers]);
      await p.tap('Settings');
      await p.settle();
      expect(lit(), [Ic.settings]);
      expect(find.byType(GlassPane), findsWidgets);

      // Sliding along the bar picks the tab where the finger leaves it.
      final bar = t.getRect(find.byType(NavBar));
      await t.dragFrom(Offset(bar.right - 60, bar.center.dy - 5), Offset(-bar.width * .4, 0));
      await p.settle();
      await p.settle();
      expect(p.app.nav, Nav.saved);
      expect(lit(), [Ic.saved]);

      await p.tap('Settings');
      await p.tap('Glass look');
      expect((p.app.store.glass, Glass.on), (false, false));
      await p.shot('glass-off');
      await p.tap('Glass look');
      expect(Glass.on, isTrue);
    });
  });
}
