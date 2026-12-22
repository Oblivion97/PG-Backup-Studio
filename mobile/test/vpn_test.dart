import 'package:flutter_test/flutter_test.dart';
import 'package:pgbs_mobile/core/vpn.dart';

import 'gateway.dart';

void main() {
  test('addresses of a gateway', () {
    expect(parseGateway('vpn.example.com'), (host: 'vpn.example.com', port: null, realm: ''));
    expect(parseGateway(' vpn.example.com:10443 '), (host: 'vpn.example.com', port: 10443, realm: ''));
    expect(parseGateway('vpn.example.com:443')!.port, 443);
    expect(parseGateway('https://vpn.example.com:443/staff')!.port, 443);
    expect(parseGateway('https://vpn.example.com/staff')!.port, isNull);
    expect(parseGateway('https://vpn.example.com:8443/staff'), (host: 'vpn.example.com', port: 8443, realm: 'staff'));
    expect(parseGateway('https://vpn.example.com/remote/login?realm=staff')!.realm, 'staff');
    for (final bad in ['', 'a b', 'http://vpn.example.com', 'https://u:p@vpn.example.com']) {
      expect(parseGateway(bad), isNull, reason: bad);
    }
  });

  test('several gateways', () {
    expect(parseGateways('a.example:50443;b.example:443, c.example'), (host: 'a.example', port: 50443, realm: '', more: 'b.example:443;c.example'));
    expect(parseGateways('a.example;b c'), isNull);
    final p = VpnProfile(id: 'v', name: 'n', kind: VpnKind.fortinet, host: 'a.example', port: 50443, more: 'b.example:443;c.example', user: 'u', pin: 'x');
    expect([for (final g in VpnProfile.fromJson(p.toJson().cast())!.gateways) '${g.host}:${g.port}/${g.user}/${g.pin}'], ['a.example:50443/u/x', 'b.example:443/u/x', 'c.example:50443/u/x']);
    // A port is shown only where it differs. Version 0.5.2 saved it always.
    expect(p.others, ['b.example:443', 'c.example']);
    expect(VpnProfile(id: 'v', name: 'n', kind: VpnKind.fortinet, host: 'a.example', port: 50443, more: 'b.example:50443').others, ['b.example']);
    // Saved by version 0.5.0.
    expect(VpnProfile.fromJson(p.toJson().cast<String, dynamic>()..remove('more'))!.gateways.length, 1);
  });

  test('answers as a FortiGate writes them', () async {
    final page = 'HTTP/1.1 200 OK\r\nSet-Cookie:  SVPNCOOKIE=; path=/;\r\nSet-Cookie: SVPNCOOKIE=ab+/=1; path=/\r\nTransfer-Encoding: chunked\r\n\r\n5  \r\nhello\r\n1 \r\n!\r\n0\r\n\r\n'.codeUnits;
    final a = await HttpAnswer.from(
      Stream.fromIterable([
        for (final b in page) [b],
      ]),
    );
    expect((a.status, String.fromCharCodes(a.body), a.all('set-cookie').length), (200, 'hello!', 2));
    HttpAnswer? read(String t, [bool ended = true]) => HttpAnswer.read(t.codeUnits, ended: ended);
    expect(read('HTTP/1.1 302 Found\r\nLocation: /x\r\nContent-Length: 0\r\n\r\n', false)!.all('location'), ['/x']);
    expect(String.fromCharCodes(read('HTTP/1.0 200 OK\r\n\r\nabc')!.body), 'abc');
    expect(read('HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\nabc'), isNull);
    expect(() => read('SSH-2.0-x\r\n\r\n'), throwsFormatException);
    expect(() => read('HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\nxyz\r\n'), throwsFormatException);
  });

  test('networks', () {
    expect('${Net.of('10.1.2.3', '255.255.0.0')}', '10.1.0.0/16');
    expect('${Net.of('0.0.0.0', '0.0.0.0')}', '0.0.0.0/0');
    expect(Net.of('10.0.0.0', '255.0.255.0'), isNull);
    expect(Net.of('10.0.0.300', '255.0.0.0'), isNull);
    expect(Net(ip4('10.0.0.0')!, 8).without(Net(ip4('10.0.0.0')!, 10)).join(' '), '10.64.0.0/10 10.128.0.0/9');
    expect(Net(ip4('10.0.0.0')!, 8).without(Net(ip4('11.0.0.0')!, 8)).join(' '), '10.0.0.0/8');
    expect(Net(ip4('10.0.0.0')!, 8).without(Net(0, 0)), isEmpty);
    final rest = Net(0, 0).without(Net(ip4('192.168.1.7')!, 32));
    expect(rest.length, 32);
    expect(rest.fold<int>(0, (a, n) => a + (1 << (32 - n.bits))), (1 << 32) - 1);
  });

  test('the tunnel settings of a gateway', () {
    final c = FortiConfig.parse(Gateway.xml);
    expect((c.address, c.dns.join(' '), c.domains.join(' '), c.everything), ('10.212.134.200', '10.1.0.53 10.1.0.54', 'corp.example', false));
    expect(c.routes, ['10.1.0.0/17', '172.16.5.0/24', '10.1.0.53/32', '10.1.0.54/32']);
    final all = FortiConfig.parse('<sslvpn-tunnel><ipv4><assigned-addr ipv4="10.0.0.9" /><split-dns domains="x" dnsserver1="10.9.9.9"/></ipv4></sslvpn-tunnel>');
    expect((all.everything, all.routes.join(' '), all.dns.single), (true, '0.0.0.0/0 10.9.9.9/32', '10.9.9.9'));
    expect(() => FortiConfig.parse('<sslvpn-tunnel><ipv4></ipv4></sslvpn-tunnel>'), throwsA(isA<VpnError>()));
  });

  test('a WireGuard configuration', () {
    const good = '[Interface]\nPrivateKey = a\nAddress = 10.0.0.2/32\n\n[Peer]\nPublicKey=b\nAllowedIPs = 10.0.0.0/24\nEndpoint = vpn.example.com:51820\n';
    expect(wireguardProblem(good), isNull);
    expect(wireguardHost(good), 'vpn.example.com:51820');
    expect(wireguardProblem('hello'), contains('[Interface]'));
    expect(wireguardProblem(good.replaceAll('Endpoint', '# Endpoint')), contains('Endpoint'));
  });

  test('signing in to a gateway', () async {
    final cert = await selfSigned();
    if (cert == null) return markTestSkipped('needs openssl');
    addTearDown(() => cert.$2.delete(recursive: true));
    final g = await Gateway.start(cert.$1);
    addTearDown(g.stop);
    VpnProfile p({String? pin, String user = 'rahim', String realm = ''}) =>
        VpnProfile(id: 'v', name: 'Office', kind: VpnKind.fortinet, host: '127.0.0.1', port: g.port, user: user, realm: realm, pin: pin);
    const pw = 'p&ss wörd+1';

    late String pin;
    try {
      await FortiLogin(p()).start(pw);
      fail('the certificate is not known');
    } on UnknownCertificate catch (e) {
      pin = e.sha256;
      expect(e.changed, isFalse);
      expect(e.subject, contains('vpn.test'));
      expect(e.fingerprint.length, 95);
    }
    expect(g.posts, isEmpty, reason: 'no password before the certificate is accepted');
    await expectLater(FortiLogin(p(pin: 'f' * 64)).start(pw), throwsA(isA<UnknownCertificate>().having((e) => e.changed, 'changed', isTrue)));
    expect(g.posts, isEmpty);

    var l = FortiLogin(p(pin: pin, realm: 'staff'));
    expect(await l.start(pw), isNull);
    expect(g.posts.single, {'username': 'rahim', 'credential': pw, 'realm': 'staff', 'ajax': '1', 'just_logged_in': '1'});
    expect((l.cookie, l.seen), ('abc+/=12', pin));
    expect((await l.config()).address, '10.212.134.200');
    l.close();
    await expectLater(FortiLogin(p(pin: pin)).start('no'), throwsA(isA<WrongPassword>()));

    g.second = 'code';
    l = FortiLogin(p(pin: pin));
    var c = (await l.start(pw))!;
    expect((c.push, c.fields['grp']), (false, 'VPN Users'));
    expect(await l.answer(c, '123456'), isNull);
    expect(g.posts.last, {'username': 'rahim', 'realm': '', 'reqid': '77', 'polid': '1-2-3', 'grp': 'VPN Users', 'portal': 'full', 'code2': '', 'magic': '1-99', 'code': '123456'});
    l = FortiLogin(p(pin: pin));
    c = (await l.start(pw))!;
    await expectLater(l.answer(c, '000000'), throwsA(isA<VpnError>().having((e) => e.message, 'message', contains('code'))));

    g.second = 'push';
    l = FortiLogin(p(pin: pin));
    c = (await l.start(pw))!;
    expect(c.push, isTrue);
    expect(await l.answer(c, ''), isNull);
    expect(g.posts.last['ftmpush'], '1');

    g.second = 'html';
    l = FortiLogin(p(pin: pin));
    c = (await l.start(pw))!;
    expect((c.codeField, c.fields['magic'], c.message), ('credential', '1-2&3', 'Please enter your token code'));
    expect(await l.answer(c, '123456'), isNull);

    g.second = 'saml';
    await expectLater(FortiLogin(p(pin: pin)).start(pw), throwsA(isA<VpnError>().having((e) => e.message, 'message', contains('single sign-on'))));
    final gone = p(pin: pin);
    await g.stop();
    await expectLater(FortiLogin(gone).start(pw), throwsA(isA<VpnError>().having((e) => e.message, 'message', contains('cannot be reached'))));
  });
}
