import 'package:pgbs_mobile/ui/splash.dart';

import 'phone.dart';

void main() {
  const stay = Duration(milliseconds: 1600);

  for (final (name, size, text) in [('upright', const Size(390, 844), 1.0), ('small', const Size(320, 480), 2.0), ('sideways', const Size(844, 390), 1.0)]) {
    testWidgets('the splash screen shows the name and the author, $name', skip: skipLive != null, (t) async {
      await onPhone(t, 'pgbs_test_ui_splash_$name', Env.staging, size: size, text: text, splash: stay, (p) async {
        await t.pump(const Duration(milliseconds: 300));
        expect(find.text('PG Studio Mobile').hitTestable(), findsOneWidget);
        expect(find.text('by H. M Mahmudul Hasan').hitTestable(), findsOneWidget);
        await p.shot('splash-$name');
        await t.pump(const Duration(milliseconds: 1400));
        await p.settle();
        expect(find.byType(SplashScreen), findsNothing);
        await p.tap('Connect');
        await p.until(() => p.app.server != null, 'the connection');
      });
    });
  }

  testWidgets('a tap ends it', skip: skipLive != null, (t) async {
    await onPhone(t, 'pgbs_test_ui_splash_tap', Env.staging, splash: stay, (p) async {
      await t.pump(const Duration(milliseconds: 100));
      await t.tapAt(const Offset(200, 600));
      await p.settle();
      expect(find.byType(SplashScreen), findsNothing);
      expect(find.text('Connect').hitTestable(), findsOneWidget);
    });
  });
}
