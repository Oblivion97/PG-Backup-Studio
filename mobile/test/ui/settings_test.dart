import 'package:flutter/foundation.dart';
import 'package:pgbs_mobile/app.dart';
import 'package:pgbs_mobile/core/store.dart';
import 'package:pgbs_mobile/main.dart';
import 'package:pgbs_mobile/ui/kit.dart';

import 'phone.dart';

void main() {
  testWidgets('settings', skip: skipLive != null, (t) async {
    await onPhone(t, 'pgbs_test_ui_settings', Env.production, (p) async {
      p.n = 100;
      final s = p.app.store;
      Future<void> to(String text) async {
        await t.scrollUntilVisible(find.text(text), 80, scrollable: find.byType(Scrollable).last);
        await p.settle();
      }

      Future<void> pick(String row, String value) async {
        await to(row);
        await p.tap(row);
        await p.tap(value, last: true);
      }

      await connect(p);
      await p.sql("SELECT id, name AS customer, 'x' FROM customers -- all\nWHERE id < 30");
      for (final look in [Look.light, Look.black, Look.dark]) {
        await p.tap('Settings');
        await p.tap(look.label);
        expect(s.look, look);
        await p.shot('settings-${look.name}');
        final page = t.widget<Scaffold>(find.byType(Scaffold).first);
        expect(page, isNotNull);
        expect(Theme.of(t.element(find.byType(Home))).scaffoldBackgroundColor, C.bg);
        await p.tap('Query');
        await p.shot('query-${look.name}');
        await p.run();
        await p.ran();
        await p.shot('results-${look.name}');
        await p.tap('Edit SQL');
        await p.tap('Tables');
        await p.tap('customers');
        await p.shot('tables-${look.name}');
        await p.tap('View and edit rows');
        await p.until(() => p.sees('40 rows'), 'rows');
        await p.tap('Turn on editing');
        await p.shot('rows-${look.name}');
        await p.tap('Add row');
        await p.shot('add-row-${look.name}');
        await p.tap('Close');
        p.app.lock();
        await t.tap(find.byTooltip('Back'));
        await p.settle();
        await p.tap('customers');
        await p.tap('Servers');
        await p.shot('servers-${look.name}');
      }

      await p.tap('Settings');
      await pick('Text size of SQL and tables', '18');
      await to('Compact rows');
      await p.tap('Compact rows');
      await pick('Row limit', '100 rows');
      await pick('Stop queries after', '5 min');
      await pick('Load table rows', '50 at a time');
      await to('Keep a history of queries');
      await p.tap('Keep a history of queries');
      await pick('Production stays editable for', '5 min');
      await p.shot('settings-middle');
      expect((s.textSize, s.compact, s.rowLimit, s.timeoutS, s.pageSize, s.keepHistory, s.editMinutes), (18, true, 100, 300, 50, false, 5));

      final before = s.history.length;
      await p.sql('SELECT * FROM orders');
      await p.tap('Query');
      await p.run();
      await p.ran();
      expect(p.app.tab.current!.result!.rows.length, 100);
      expect(s.history.length, before, reason: 'the history is off');
      await p.shot('big-and-compact');
      await p.sql("DELETE FROM notes WHERE body = 'x'");
      await p.run();
      expect(p.sees('Allow changes for 5 minutes'), isTrue);
      await p.tap('Close');

      await p.tap('Settings');
      expect(p.native.secrets.keys, contains('server.s1'));
      await to('Forget all saved passwords');
      await p.tap('Forget all saved passwords');
      await p.tap('Close');
      expect(p.native.secrets.keys, contains('server.s1'));
      await p.tap('Forget all saved passwords');
      await p.tap('Forget passwords');
      expect(p.native.secrets, isEmpty);
      await to('Clear history');
      await p.tap('Clear history');
      await p.tap('Clear history', last: true);
      expect(s.history, isEmpty);
      await p.shot('settings-end');
      // Flutter registers none in tests.
      LicenseRegistry.addLicense(() => Stream.value(const LicenseEntryWithLineBreaks(['crypto'], 'Redistribution and use')));
      await p.tap('Open source licences');
      await p.settle();
      expect(p.sees('0.7.3'), isTrue);
      await p.until(() => find.byType(CardRow).evaluate().isNotEmpty, 'the licences');
      await p.shot('licences');
      await p.tap('crypto');
      expect(p.sees('Redistribution'), isTrue);
    });
  });

  testWidgets('app lock, hidden screen and the last server', skip: skipLive != null, (t) async {
    await onPhone(t, 'pgbs_test_ui_lock', Env.development, (p) async {
      p.n = 140;
      final s = p.app.store, n = p.native;
      addTearDown(() => StudioApp.lockAfter = const Duration(minutes: 1));
      Future<void> away() async {
        for (final x in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused, AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
          t.binding.handleAppLifecycleStateChanged(x);
        }
        await p.settle();
      }

      await connect(p);
      await p.tap('Settings');
      await t.scrollUntilVisible(find.text('App lock'), 80, scrollable: find.byType(Scrollable).last);
      await p.settle();

      n.screenLock = false;
      await p.tap('App lock');
      expect((s.appLock, p.sees('Set a screen lock')), (false, true));
      n.screenLock = true;
      n.owner = false;
      await p.tap('App lock');
      expect(s.appLock, isFalse, reason: 'the question was cancelled');
      n.owner = true;
      await p.tap('App lock');
      expect(s.appLock, isTrue);
      await p.tap('Hide the screen');
      expect((s.hideScreen, n.hidden), (true, true));

      await away();
      expect(p.sees('is locked'), isFalse, reason: 'only a moment away');
      StudioApp.lockAfter = Duration.zero;
      n.owner = false;
      await away();
      expect(p.sees('is locked'), isTrue);
      await p.shot('locked');
      expect(find.text('Tables').hitTestable(), findsNothing, reason: 'the lock covers the app');
      await p.tap('Unlock');
      expect(p.sees('is locked'), isTrue);
      n.owner = true;
      await p.tap('Unlock');
      expect(p.sees('is locked'), isFalse);
      expect(p.app.server, isNotNull, reason: 'the connection stays');

      // A new start: locked first, and the last server opens only after that.
      s.reopen = true;
      await p.app.disconnect();
      await t.pumpWidget(const SizedBox());
      n.owner = true;
      StudioApp.splashFor = const Duration(milliseconds: 500);
      final again = AppState(s);
      await t.pumpWidget(RepaintBoundary(key: const Key('phone'), child: StudioApp(again)));
      await t.pump(const Duration(milliseconds: 100));
      expect(p.sees('is locked'), isTrue, reason: 'nothing is asked or opened during the splash screen');
      expect(again.connecting, isFalse);
      n.owner = false;
      await p.settle();
      expect(p.sees('is locked'), isTrue);
      expect(again.server, isNull);
      expect(again.connecting, isFalse);
      n.owner = true;
      await p.tap('Unlock');
      await p.until(() => again.server != null, 'the last server');
      expect(again.nav, Nav.query);
      again.disconnect();
      await p.settle();
    });
  });
}
