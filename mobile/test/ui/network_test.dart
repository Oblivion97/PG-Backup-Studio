import 'dart:io';

import 'package:pgbs_mobile/core/vpn.dart';

import '../gateway.dart';
import 'phone.dart';

void main() {
  testWidgets('a VPN before the studio', skip: skipLive != null, (t) async {
    // Screen tests answer every web request themselves; this one talks to the gateway below.
    HttpOverrides.global = null;
    final cert = await t.runAsync(selfSigned);
    if (cert == null) return markTestSkipped('needs openssl');
    final g = (await t.runAsync(() => Gateway.start(cert.$1)))!..second = 'push';
    await onPhone(t, 'pgbs_test_ui_vpn', Env.staging, vpn: true, (p) async {
      final v = p.app.vpn;
      expect(p.sees('Connect to a network'), isTrue);
      await p.shot('network-empty');
      await p.tap('Add VPN');
      await p.tap('Save');
      expect(p.sees('Enter each server'), isTrue);
      // As FortiClient writes it; nothing listens on the first one.
      await p.type('Server', '127.0.0.1:1;127.0.0.1:${g.port}');
      expect(find.text('Server 2'), findsOneWidget);
      await p.tap('Add server');
      expect(find.text('Server 3'), findsOneWidget);
      await p.type('Name', 'Office');
      await p.type('Username', 'rahim');
      await p.shot('network-add');
      await p.tap('Save');
      await p.until(() => find.text('Save').evaluate().isEmpty, 'saving');
      expect((p.app.store.vpns.single.port, p.app.store.vpns.single.more), (1, '127.0.0.1:${g.port}'));

      p.native.vpnAllowed = false;
      await p.tap('Connect');
      expect(p.sees('needs your permission'), isTrue);
      p.native.vpnAllowed = true;
      await p.tap('Connect');
      await p.until(() => p.sees('Sign in to Office'), 'the password question');
      await p.type('Password', 'wrong');
      await p.tap('Connect', last: true);
      await p.until(() => p.sees('Unknown certificate'), 'the certificate question');
      await p.shot('network-certificate');
      expect(g.posts, isEmpty);
      await p.tap('Trust this certificate');
      await p.until(() => p.sees('did not accept'), 'the second question');
      expect(p.sees('Status 405'), isTrue);
      await p.type('Password', 'p&ss');
      bool hidden() => t.widget<EditableText>(find.descendant(of: find.bySemanticsLabel('Password').last, matching: find.byType(EditableText))).obscureText;
      expect(hidden(), isTrue);
      await t.tap(find.byTooltip('Show the password'));
      await t.pump();
      expect(hidden(), isFalse);
      await p.shot('network-wrong');
      await p.type('Password', 'p&ss wörd+1');
      await p.tap('Connect', last: true);
      await p.until(() => p.sees('Confirm it is you'), 'the code question');
      await p.shot('network-code');
      await p.type('Code', '123456');
      await p.tap('Continue');
      await p.until(() => v.phase == VpnPhase.on, 'the tunnel');
      expect(p.native.tunnel, containsPair('cookie', 'abc+/=12'));
      expect(p.native.tunnel!['pin'], p.app.store.vpns.single.pin);
      expect(p.native.idle, 30);
      await p.shot('network-on');
      await p.tap('Next');
      expect(find.text('Shop').hitTestable(), findsOneWidget);

      await p.tap('Settings');
      await t.scrollUntilVisible(find.text('Offer the VPN at start'), 80, scrollable: find.byType(Scrollable).last);
      await p.settle();
      await p.shot('settings-vpn');
      expect(p.native.tunnel!['wholePhone'], isFalse);
      await p.tap('Use the VPN for');
      await p.tap('The whole phone');
      expect(p.app.store.vpnWholePhone, isTrue);
      expect(p.sees('from the next time you connect'), isTrue);
      await p.shot('settings-whole');
      await p.tap('Disconnect in the background after');
      await p.tap('1 hour');
      expect((p.app.store.vpnIdle, p.native.idle), (60, 60));
      p.native.down!('The VPN was disconnected after 60 minutes in the background.');
      await p.settle();
      expect(v.phase, VpnPhase.off);
      expect(p.sees('60 minutes in the background'), isTrue);

      // The password and the certificate are remembered; Cancel gives up at once.
      await t.scrollUntilVisible(find.text('VPN connections'), -80, scrollable: find.byType(Scrollable).last);
      await p.settle();
      await p.tap('VPN connections');
      expect(p.sees('The whole phone uses it'), isTrue);
      await p.tap('Connect');
      await p.until(() => p.sees('Confirm it is you'), 'the code question');
      await p.tap('Close');
      await p.until(() => v.phase == VpnPhase.off, 'the end');
      expect(p.native.tunnel, isNotNull, reason: 'nothing new was started');
      p.native.vpnFails = VpnError('The VPN server refused the tunnel.');
      await p.tap('Connect');
      await p.until(() => p.sees('Confirm it is you'), 'the code question');
      await p.tap('Approve in FortiToken instead');
      await p.until(() => p.sees('refused the tunnel'), 'the reason');
      await p.tap('Done');
      await t.scrollUntilVisible(find.text('Offer the VPN at start'), 80, scrollable: find.byType(Scrollable).last);
      await p.settle();
      await p.tap('Offer the VPN at start');
      expect(p.app.store.vpnAtStart, isFalse);
    });
    await t.runAsync(() async {
      await g.stop();
      await cert.$2.delete(recursive: true);
    });
  });

  for (final (name, size, text) in [('small', const Size(320, 480), 2.0), ('sideways', const Size(844, 390), 1.0)]) {
    testWidgets('Next goes on without a VPN, $name', skip: skipLive != null, (t) async {
      await onPhone(t, 'pgbs_test_ui_novpn_$name', Env.staging, vpn: true, size: size, text: text, (p) async {
        p.app.store.vpns.add(VpnProfile(id: 'w', name: 'Head office network', kind: VpnKind.wireguard, host: 'vpn.example.com:51820'));
        p.app.update();
        await p.settle();
        await p.shot('network-$name');
        await p.tap('Next');
        await p.tap('Connect');
        await p.until(() => p.app.server != null, 'the database');
      });
    });
  }
}
