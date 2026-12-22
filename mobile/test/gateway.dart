/// A stand-in for a FortiGate: only the sign-in, not the tunnel.
library;

import 'dart:convert';
import 'dart:io';

/// Certificates are made on the spot, so no key is kept with the code. Null without the openssl program.
Future<(SecurityContext, Directory)?> selfSigned() async {
  final dir = await Directory.systemTemp.createTemp('pgbs_cert');
  try {
    final r = await Process.run(
      'openssl',
      [...'req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 2 -subj /CN=vpn.test'.split(' '), '-keyout', '${dir.path}/k.pem', '-out', '${dir.path}/c.pem'],
      environment: {'MSYS_NO_PATHCONV': '1'},
    );
    if (r.exitCode != 0) return null;
  } on ProcessException {
    return null;
  }
  return (
    SecurityContext()
      ..useCertificateChain('${dir.path}/c.pem')
      ..usePrivateKey('${dir.path}/k.pem'),
    dir,
  );
}

class Gateway {
  Gateway(this._http) {
    _http.listen(_serve);
  }
  static Future<Gateway> start(SecurityContext c) async => Gateway(await HttpServer.bindSecure('127.0.0.1', 0, c));
  final HttpServer _http;
  int get port => _http.port;

  /// none, code, push, html, saml
  String second = 'none';
  final posts = <Map<String, String>>[];
  bool loggedIn = false;

  Future<void> _serve(HttpRequest q) async {
    final r = q.response;
    void ok() {
      r.headers.add('Set-Cookie', 'SVPNCOOKIE=; path=/; expires=Sun, 11 Mar 1984 12:00:00 GMT');
      r.headers.add('Set-Cookie', 'SVPNCOOKIE=abc+/=12; path=/; secure; httponly');
      r.write('ret=1,redir=/remote/index');
    }

    if (q.uri.path == '/remote/logincheck' && q.method == 'POST') {
      final f = Uri.splitQueryString(await utf8.decodeStream(q));
      posts.add(f);
      if (f.containsKey('code') || f.containsKey('ftmpush') || f.containsKey('credential') && f.containsKey('magic')) {
        final good = f['reqid'] == '77' && (f['code'] == '123456' || f['ftmpush'] == '1' && !f.containsKey('magic') || f['credential'] == '123456');
        good ? ok() : r.write('ret=0,redir=/remote/login?&err=sslvpn_login_permission_denied');
      } else if (f['username'] != 'rahim' || f['credential'] != 'p&ss wörd+1') {
        // Like FortiOS 7.4, whose login page offers single sign-on next to the password.
        r.statusCode = 405;
        r.write('<title>Please Login</title><a href="/remote/saml/start">Single Sign-On</a>');
      } else if (second == 'none') {
        ok();
      } else if (second == 'html') {
        r.statusCode = 401;
        r.write(
          '<HTML><FORM ACTION="/remote/logincheck" METHOD="POST"><INPUT TYPE="HIDDEN" NAME="magic" VALUE="1-2&amp;3"><INPUT TYPE=HIDDEN NAME=reqid VALUE=77><b>Please enter your token code</b><INPUT TYPE="PASSWORD" NAME="credential"></FORM></HTML>',
        );
      } else if (second == 'saml') {
        r.statusCode = 302;
        r.headers.set('Location', '/remote/saml/start');
      } else {
        r.write('ret=2,reqid=77,polid=1-2-3,grp=VPN Users,portal=full,magic=1-99,tokeninfo=${second == 'push' ? 'ftm_push' : ''},chal_msg=');
      }
    } else if (q.uri.path == '/remote/fortisslvpn_xml' && q.headers.value('cookie') == 'SVPNCOOKIE=abc+/=12') {
      loggedIn = true;
      r.write(xml);
    } else {
      r.statusCode = 403;
    }
    await r.close();
  }

  Future<void> stop() => _http.close(force: true);

  static const xml =
      "<?xml version='1.0' encoding='utf-8'?><sslvpn-tunnel ver='2' dtls='1'><dtls-config heartbeat-interval='10'/><ipv4>"
      "<dns ip='10.1.0.53' domain='corp.example'/><dns ip='10.1.0.54'/><split-dns domains='a.example' dnsserver1='10.9.9.9'/>"
      "<assigned-addr ipv4='10.212.134.200'/><split-tunnel-info><addr ip='10.1.0.0' mask='255.255.0.0'/><addr ip='172.16.5.0' mask='255.255.255.0'/></split-tunnel-info>"
      "<split-tunnel-info negate='1'><addr ip='10.1.128.0' mask='255.255.128.0'/></split-tunnel-info></ipv4><idle-timeout val='3600'/></sslvpn-tunnel>";
}
