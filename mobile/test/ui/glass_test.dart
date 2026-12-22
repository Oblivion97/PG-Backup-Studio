import 'package:pgbs_mobile/app.dart';
import 'package:pgbs_mobile/ui/glass.dart';
import 'package:pgbs_mobile/ui/icons.dart';
import 'package:pgbs_mobile/ui/nav.dart';

import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:pgbs_mobile/ui/kit.dart';
import 'package:pgbs_mobile/ui/liquid.dart';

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

  testWidgets('tilting moves the light on cards and buttons too, and it settles', (t) async {
    final box = GlobalKey(), scroll = ScrollController();
    addTearDown(scroll.dispose);
    await t.pumpWidget(
      MaterialApp(
        theme: theme(),
        home: Scaffold(
          body: RepaintBoundary(
            key: box,
            child: ListView(
              controller: scroll,
              children: [
                const Frost(child: SizedBox(height: 100, width: 300)),
                Btn('Run', () {}),
                Segments(const ['One', 'Two'], 0, (_) {}),
                const SizedBox(height: 2000),
              ],
            ),
          ),
        ),
      ),
    );
    Future<List<int>> look(int top, int height) async {
      final data = await t.runAsync(() async {
        final i = await (box.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
        final d = await i.toByteData(format: ui.ImageByteFormat.rawRgba);
        final all = d!.buffer.asUint8List().sublist(top * i.width * 4, (top + height) * i.width * 4);
        i.dispose();
        return all;
      });
      return data!;
    }

    int differs(List<int> a, List<int> b) => [for (var i = 0; i < a.length; i++) (a[i] - b[i]).abs()].reduce((x, y) => x > y ? x : y);
    final card = await look(0, 100), button = await look(100, 48), part = await look(150, 40);

    // Held upright or flat: only the change counts.
    final light = GlassLight.now;
    light.tilt(0, 1.3);
    await t.pump(const Duration(milliseconds: 100));
    expect((light.value - GlassLight.home).distance, lessThan(.01));

    // A trembling hand moves nothing.
    for (var i = 0; i < 60; i++) {
      light.tilt(i.isEven ? .012 : -.012, i % 3 == 0 ? 1.31 : 1.29);
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(light.value, GlassLight.home);

    light.tilt(.3, 1.3);
    final xs = <double>[];
    for (var i = 0; i < 90; i++) {
      await t.pump(const Duration(milliseconds: 16));
      xs.add(light.value.dx);
    }
    const goal = .36 + .3 / .8;
    expect(xs.last, closeTo(goal, .01));
    expect([for (var i = 1; i < 12; i++) xs[i] - xs[i - 1]], everyElement(greaterThan(0)), reason: 'it moves in every frame');
    expect([for (var i = 1; i < 90; i++) (xs[i] - xs[i - 1]).abs()], everyElement(lessThan(.06)), reason: 'without jumps');
    expect(xs.reduce((a, b) => a > b ? a : b), greaterThan(goal), reason: 'it runs on a little');
    expect(t.binding.hasScheduledFrame, isFalse, reason: 'and rests');
    for (final (was, top, height) in [(card, 0, 100), (button, 100, 48), (part, 150, 40)]) {
      expect(differs(was, await look(top, height)), greaterThan(8));
    }

    // Raising the top moves it up.
    final y = light.value.dy;
    light.tilt(.3, 1.6);
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(light.value.dy, lessThan(y - .05));
    await t.pumpAndSettle();
    light.value = GlassLight.home;
  });

  testWidgets('pages grow from the finger, sections flow, and buttons wobble', (t) async {
    late BuildContext here;
    var place = 0;
    late StateSetter set;
    await t.pumpWidget(
      MaterialApp(
        theme: theme(),
        builder: (_, child) => TouchPoint(child: child!),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, s) {
              here = context;
              set = s;
              return Column(
                children: [
                  Btn('Go', () => Navigator.of(here).push(liquidRoute<void>((_) => const Scaffold(body: Center(child: Text('Inside')))))),
                  Expanded(
                    child: Tide(place, child: Text('Part $place', key: ValueKey(place))),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    double scale() => t.widget<ScaleTransition>(find.ancestor(of: find.text('Go'), matching: find.byType(ScaleTransition)).first).scale.value;
    final hold = await t.startGesture(t.getCenter(find.text('Go')));
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(scale(), greaterThan(1.03));
    await hold.up();
    final back = <double>[];
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 16));
      back.add(scale());
    }
    expect(back.reduce((a, b) => a < b ? a : b), lessThan(1), reason: 'it springs past its size');

    RRect hole() => t.widgetList<ClipRRect>(find.ancestor(of: find.text('Inside'), matching: find.byType(ClipRRect))).first.clipper!.getClip(const Size(800, 600));
    expect(hole().width, inExclusiveRange(120, 800));
    await t.pumpAndSettle();
    expect(find.text('Inside').hitTestable(), findsOneWidget);
    Navigator.of(here).pop();
    await t.pump();
    await t.pump(const Duration(milliseconds: 250));
    expect(hole().width, lessThan(700));
    await t.pumpAndSettle();
    expect(find.text('Inside'), findsNothing);

    final still = t.getCenter(find.text('Part 0')).dx;
    set(() => place = 1);
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(t.getCenter(find.text('Part 1')).dx, greaterThan(still + 10));
    await t.pumpAndSettle();
    expect(t.getCenter(find.text('Part 1')).dx, closeTo(still, 1));
    expect(t.takeException(), isNull);
  });

  testWidgets('the background keeps still when the light moves', (t) async {
    final box = GlobalKey();
    await t.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          key: box,
          child: const Aurora(child: SizedBox.expand()),
        ),
      ),
    );
    Future<List<int>> look() async => (await t.runAsync(() async {
      final i = await (box.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
      final d = await i.toByteData(format: ui.ImageByteFormat.rawRgba);
      i.dispose();
      return d!.buffer.asUint8List().toList();
    }))!;
    final before = await look();
    GlassLight.now.value = const Offset(1, .8);
    await t.pump();
    expect(await look(), before);
    GlassLight.now.value = GlassLight.home;
  });
}
