/// VPN connections: what is stored, signing in to a Fortinet SSL VPN, and the state the screens show.
/// The tunnel itself runs in the Android code (`Vpn.kt`), for this app only unless the settings say otherwise.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'store.dart';

enum VpnKind {
  fortinet('SSL VPN (Fortinet)'),
  wireguard('WireGuard');

  const VpnKind(this.label);
  final String label;
}

/// The password, or the whole WireGuard configuration, is in the phone's secure storage.
class VpnProfile {
  VpnProfile({required this.id, required this.name, required this.kind, this.host = '', this.port = 443, this.more = '', this.user = '', this.realm = '', this.pin});
  final String id, name, host, user, realm;
  final VpnKind kind;
  final int port;

  /// Further gateways, as in FortiClient: `host:port;host:port`. They are tried in turn.
  final String more;

  /// SHA-256 of certificates that could not be checked and the user accepted, with commas between.
  final String? pin;

  String get secret => 'vpn.$id';
  String get detail =>
      kind == VpnKind.wireguard ? '${kind.label}${host.isEmpty ? '' : ', $host'}' : '${kind.label}, $host${port == 443 ? '' : ':$port'}${more.isEmpty ? '' : ' and ${more.split(';').length} more'}';

  /// One profile for each gateway.
  List<VpnProfile> get gateways => [
    this,
    for (final g in more.split(';'))
      if (parseGateway(g) case final x?) VpnProfile(id: id, name: name, kind: kind, host: x.host, port: x.port ?? port, user: user, realm: realm, pin: pin),
  ];

  VpnProfile withPin(String? pin) => VpnProfile(id: id, name: name, kind: kind, host: host, port: port, more: more, user: user, realm: realm, pin: pin);

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'kind': kind.name, 'host': host, 'port': port, 'more': more, 'user': user, 'realm': realm, 'pin': pin};

  /// Null for a kind this version does not know.
  static VpnProfile? fromJson(Map<String, dynamic> j) {
    final kind = VpnKind.values.asNameMap()[j['kind']];
    if (kind == null) return null;
    return VpnProfile(
      id: j['id'] as String,
      name: j['name'] as String,
      kind: kind,
      host: j['host'] as String,
      port: j['port'] as int,
      more: j['more'] as String? ?? '',
      user: j['user'] as String,
      realm: j['realm'] as String,
      pin: j['pin'] as String?,
    );
  }
}

/// Reads one address, or several with `;`, `,` or line ends between them, as FortiClient keeps them.
({String host, int? port, String realm, String more})? parseGateways(String text) {
  final all = [
    for (final t in text.split(RegExp(r'[;,\n]')))
      if (t.trim().isNotEmpty) parseGateway(t),
  ];
  if (all.isEmpty || all.contains(null)) return null;
  final first = all.first!;
  return (host: first.host, port: first.port, realm: first.realm, more: [for (final g in all.skip(1)) g!.port == null ? g.host : '${g.host}:${g.port}'].join(';'));
}

/// Reads `vpn.example.com`, `vpn.example.com:10443` or `https://vpn.example.com:10443/realm`.
({String host, int? port, String realm})? parseGateway(String text) {
  final t = text.trim();
  if (t.isEmpty || t.contains(RegExp(r'\s'))) return null;
  final u = Uri.tryParse(t.contains('://') ? t : 'https://$t');
  if (u == null || u.host.isEmpty || u.scheme != 'https' || u.userInfo.isNotEmpty) return null;
  final path = u.pathSegments.where((s) => s.isNotEmpty).toList();
  // Uri forgets a written 443, because that is usual for https.
  final has443 = RegExp(r'^(https://)?[^/?#]*:443([/?#]|$)', caseSensitive: false).hasMatch(t);
  return (host: u.host, port: u.hasPort || has443 ? u.port : null, realm: u.queryParameters['realm'] ?? (path.length == 1 && path.single != 'remote' ? path.single : ''));
}

/// What is wrong with a WireGuard configuration, or null.
String? wireguardProblem(String conf) {
  bool has(String key) => RegExp('^\\s*$key\\s*=\\s*\\S', multiLine: true, caseSensitive: false).hasMatch(conf);
  if (!RegExp(r'^\s*\[Interface\]', multiLine: true, caseSensitive: false).hasMatch(conf)) return 'Paste the whole configuration, starting with [Interface].';
  for (final k in ['PrivateKey', 'Address', 'PublicKey', 'AllowedIPs', 'Endpoint']) {
    if (!has(k)) return 'The configuration has no $k.';
  }
  return null;
}

String wireguardHost(String conf) => RegExp(r'^\s*Endpoint\s*=\s*(\S+)', multiLine: true, caseSensitive: false).firstMatch(conf)?[1] ?? '';

// ------------------------------------------------------------------ routes

int? ip4(String s) {
  final p = s.split('.').map(int.tryParse).toList();
  if (p.length != 4 || p.any((x) => x == null || x < 0 || x > 255)) return null;
  return p.fold<int>(0, (a, x) => a << 8 | x!);
}

/// A block of addresses, such as 10.0.0.0/8.
class Net {
  Net(int address, this.bits) : address = bits == 0 ? 0 : address & (0xffffffff << (32 - bits)) & 0xffffffff;
  final int address, bits;

  static Net? of(String ip, String mask) {
    final a = ip4(ip), m = ip4(mask);
    if (a == null || m == null) return null;
    final bits = m.toRadixString(2).replaceAll('0', '').length;
    return Net(0xffffffff, bits).address == m ? Net(a, bits) : null;
  }

  bool holds(Net o) => bits <= o.bits && Net(o.address, bits).address == address;

  /// This block without [o].
  List<Net> without(Net o) {
    if (o.holds(this)) return const [];
    if (!holds(o)) return [this];
    final half = bits + 1;
    return [...Net(address, half).without(o), ...Net(address | 1 << (32 - half), half).without(o)];
  }

  @override
  String toString() =>
      '${[
        for (final s in const [24, 16, 8, 0]) address >> s & 255,
      ].join('.')}/$bits';
}

/// What the gateway says about the tunnel.
class FortiConfig {
  FortiConfig(this.address, this.dns, this.domains, this.routes, this.everything);
  final String address;
  final List<String> dns, domains, routes;

  /// The gateway wants all traffic, not only its own networks.
  final bool everything;

  static FortiConfig parse(String xml) {
    final v4 = RegExp(r'<ipv4\b[^>]*>(.*?)</ipv4>', dotAll: true).firstMatch(xml)?[1] ?? '';
    List<Map<String, String>> tags(String name, String text) => [
      for (final m in RegExp('<$name\\b([^>]*)>').allMatches(text)) {for (final a in RegExp(r'''([\w-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')''').allMatches(m[1]!)) a[1]!: (a[2] ?? a[3]!).trim()},
    ];
    final address = tags('assigned-addr', v4).map((t) => t['ipv4']).nonNulls.where((a) => ip4(a) != null).firstOrNull;
    if (address == null) throw VpnError('The VPN gave this phone no address. Ask your network team if your account may use the tunnel.');
    final dns = <String>{}, domains = <String>{};
    for (final t in tags('dns', v4)) {
      if (ip4(t['ip'] ?? '') != null) dns.add(t['ip']!);
      domains.addAll((t['domain'] ?? '').split(RegExp(r'[,; ]+')));
    }
    if (dns.isEmpty) {
      for (final t in tags('split-dns', v4)) {
        for (var i = 1; i < 10; i++) {
          if (ip4(t['dnsserver$i'] ?? '') != null) dns.add(t['dnsserver$i']!);
        }
      }
    }
    final include = <Net>[], exclude = <Net>[];
    for (final m in RegExp(r'<split-tunnel-info\b([^>]*[^>/]|)>(.*?)</split-tunnel-info>', dotAll: true).allMatches(v4)) {
      final out = RegExp(r'''negate\s*=\s*["']1["']''').hasMatch(m[1]!);
      for (final t in tags('addr', m[2]!)) {
        final n = Net.of(t['ip'] ?? '', t['mask'] ?? '');
        if (n == null) throw VpnError('The VPN sent a route that cannot be read: ${t['ip']} ${t['mask']}.');
        (out ? exclude : include).add(n);
      }
    }
    var nets = include.isEmpty ? [Net(0, 0)] : include;
    for (final x in exclude) {
      nets = [for (final n in nets) ...n.without(x)];
    }
    // Names are looked up through the tunnel, wherever the name server is.
    nets = [...nets, for (final d in dns) Net(ip4(d)!, 32)];
    return FortiConfig(address, dns.toList(), domains.where((d) => d.isNotEmpty).toList(), {for (final n in nets) '$n'}.toList(), include.isEmpty);
  }
}

// ------------------------------------------------------------------ signing in

class VpnError implements Exception {
  VpnError(this.message, [this.details]);
  final String message;

  /// What the gateway answered, without anything secret.
  final String? details;
  @override
  String toString() => message;
}

class WrongPassword extends VpnError {
  WrongPassword([String? details]) : super('The VPN did not accept the user name or password.', details);
}

/// Another gateway may still answer.
class Unreachable extends VpnError {
  Unreachable(super.message);
}

/// No known authority signed the gateway's certificate, or it is for another name.
class UnknownCertificate implements Exception {
  UnknownCertificate(this.sha256, this.subject, this.issuer, this.until, {required this.changed});
  final String sha256, subject, issuer;
  final DateTime until;

  /// Another certificate was accepted before.
  final bool changed;

  String get fingerprint => [for (var i = 0; i < sha256.length; i += 2) sha256.substring(i, i + 2)].join(':').toUpperCase();
}

/// The gateway wants a second proof.
class Challenge {
  Challenge(this.path, this.fields, this.codeField, {this.message, this.push = false});
  final String path, codeField;
  final Map<String, String> fields;
  final String? message;

  /// The gateway can ask in the FortiToken app instead of taking a code.
  final bool push;
}

/// One sign-in to a FortiGate. The protocol is described by the OpenConnect project.
class FortiLogin {
  FortiLogin(this.p, {String? user}) : user = user ?? p.user {
    _http
      ..connectionTimeout = const Duration(seconds: 15)
      ..findProxy = ((_) => 'DIRECT')
      ..userAgent = 'Mozilla/5.0 SV1'
      ..autoUncompress = true
      ..connectionFactory = (uri, _, _) async => ConnectionTask.fromSocket(_dial(), () {});
  }
  final VpnProfile p;
  final String user;
  final _http = HttpClient();
  static const _check = '/remote/logincheck';

  /// SHA-256 of the certificate in use. The tunnel accepts only the same one.
  String? seen;
  String? cookie;

  /// Checks the certificate before a single byte of the request is sent.
  Future<Socket> _dial() async {
    var unknown = false;
    final s = await SecureSocket.connect(p.host, p.port, timeout: const Duration(seconds: 15), onBadCertificate: (_) => unknown = true);
    final c = s.peerCertificate, sha = c == null ? '' : '${sha256.convert(c.der)}';
    if (c == null || (unknown && !(p.pin ?? '').split(',').contains(sha)) || (seen != null && sha != seen)) {
      s.destroy();
      if (c == null) throw VpnError('The VPN sent no certificate.');
      throw UnknownCertificate(sha, c.subject, c.issuer, c.endValidity, changed: p.pin != null || seen != null);
    }
    seen = sha;
    return s;
  }

  Future<({int status, String body, String? cookie, String? location})> _send(String path, {Map<String, String>? form, Duration wait = const Duration(seconds: 60)}) async {
    try {
      return await () async {
        final uri = Uri(scheme: 'https', host: p.host, port: p.port).resolve(path);
        if (uri.host.toLowerCase() != p.host.toLowerCase() || uri.port != p.port || uri.scheme != 'https') throw VpnError('The VPN pointed to another address, ${uri.host}.');
        final req = await _http.openUrl(form == null ? 'GET' : 'POST', uri);
        req.followRedirects = false;
        if (cookie != null) req.headers.set('Cookie', 'SVPNCOOKIE=$cookie');
        if (form != null) {
          final body = utf8.encode([for (final f in form.entries) '${Uri.encodeComponent(f.key)}=${Uri.encodeComponent(f.value)}'].join('&'));
          req.headers.set('Content-Type', 'application/x-www-form-urlencoded');
          req.contentLength = body.length;
          req.add(body);
        }
        final res = await req.close();
        final body = <int>[];
        await for (final part in res) {
          body.addAll(part);
          if (body.length > 2000000) throw VpnError('The VPN sent too much.');
        }
        String? found;
        for (final h in res.headers['set-cookie'] ?? const <String>[]) {
          final v = RegExp(r'^\s*SVPNCOOKIE=([^;\s]+)').firstMatch(h)?[1];
          if (v != null) found = v;
        }
        return (status: res.statusCode, body: utf8.decode(body, allowMalformed: true), cookie: found, location: res.headers.value('location'));
      }().timeout(wait);
    } on TimeoutException {
      throw seen == null ? Unreachable('${p.host} did not answer in time.') : VpnError('${p.host} took too long to answer.');
    } on HandshakeException {
      throw VpnError('${p.host} answered, but not with a secure connection. Check the port.');
    } on SocketException catch (e) {
      throw Unreachable(e.message.contains('lookup') ? 'There is no address for ${p.host}. Check the name and your internet connection.' : '${p.host} cannot be reached on port ${p.port}.');
    } on HttpException {
      throw VpnError('${p.host} ended the connection.');
    }
  }

  /// Null when signed in; otherwise what the gateway asks next.
  Future<Challenge?> start(String password) async => _read(await _send(_check, form: {'username': user, 'credential': password, 'realm': p.realm, 'ajax': '1', 'just_logged_in': '1'}), first: true);

  /// An empty [code] asks for approval in the FortiToken app, when the challenge offers it.
  Future<Challenge?> answer(Challenge c, String code) async {
    final push = c.push && code.isEmpty;
    final form = {...c.fields};
    if (push) {
      form
        ..remove('magic')
        ..['ftmpush'] = '1';
    } else {
      form[c.codeField] = code;
    }
    // The gateway answers a push only after it was approved.
    return _read(
      await _send(
        c.path,
        form: form,
        wait: Duration(seconds: push ? 90 : 60),
      ),
      first: false,
    );
  }

  Challenge? _read(({int status, String body, String? cookie, String? location}) r, {required bool first}) {
    if (r.cookie != null) {
      cookie = r.cookie;
      return null;
    }
    final body = r.body;
    if (r.status == 200 && body.trimLeft().startsWith('ret=')) {
      final v = <String, String>{};
      for (final part in body.trim().split(RegExp('[,&]'))) {
        final i = part.indexOf('=');
        if (i > 0) v[part.substring(0, i).trim()] = part.substring(i + 1).trim();
      }
      if (v.containsKey('tokeninfo')) {
        return Challenge(
          _check,
          {
            'username': user,
            'realm': p.realm,
            for (final k in ['reqid', 'polid', 'grp', 'portal', 'peer'])
              if (v[k] != null) k: v[k]!,
            'code2': '',
            if (v['magic'] != null) 'magic': v['magic']!,
          },
          'code',
          message: v['chal_msg'],
          push: v['tokeninfo'] == 'ftm_push',
        );
      }
    }
    if (r.status == 401) {
      final form = RegExp(r'<form\b([^>]*)>(.*?)(</form>|$)', caseSensitive: false, dotAll: true).firstMatch(body);
      if (form != null) {
        String? attr(String tag, String name) {
          final m = RegExp('\\b$name\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\'|([^\\s>]+))', caseSensitive: false).firstMatch(tag);
          return m == null ? null : _plain(m[1] ?? m[2] ?? m[3]!);
        }

        final fields = <String, String>{};
        String? code;
        for (final m in RegExp(r'<input\b[^>]*>', caseSensitive: false).allMatches(form[2]!)) {
          final name = attr(m[0]!, 'name'), type = attr(m[0]!, 'type')?.toLowerCase();
          if (name == null) continue;
          if (type == 'hidden') fields[name] = attr(m[0]!, 'value') ?? '';
          if (type == 'password') code = name;
        }
        if (code != null) {
          if (p.realm.isNotEmpty) fields.putIfAbsent('realm', () => p.realm);
          return Challenge(attr(form[1]!, 'action') ?? _check, fields, code, message: RegExp(r'Please[^<]*').firstMatch(body)?[0]?.trim());
        }
      }
    }
    final details = _details(r);
    // Only a redirect counts: many login pages mention single sign-on although a password is enough.
    if ((r.location ?? '').contains('/saml/')) throw VpnError('This VPN signs in through a company web page (single sign-on). The app cannot do that yet.');
    if ('${r.location} $body'.contains('hostcheck_install')) throw VpnError('This VPN checks the device with FortiClient first, so only FortiClient can connect.');
    if (!first && (r.status == 200 || r.status == 401 || r.status == 403 || r.status == 405)) throw VpnError('The VPN did not accept the code.', details);
    final refused = RegExp(r'^\s*ret=0\b').hasMatch(body) || const {401, 403, 405}.contains(r.status);
    if (refused && RegExp('too many|locked|blocked', caseSensitive: false).hasMatch(body)) throw VpnError('The VPN is blocked for a while after too many wrong tries. Wait a few minutes.', details);
    if (refused) throw WrongPassword(details);
    throw VpnError('The VPN gave an answer that this app does not know. Send the details to the developer.', details);
  }

  /// The shape of an answer. Values of cookies and tokens are left out.
  String _details(({int status, String body, String? cookie, String? location}) r) {
    final b = r.body.trimLeft();
    final short = b.startsWith('ret=')
        ? b.trim().split(RegExp('[,&]')).map((x) => RegExp(r'^(ret|redir|tokeninfo|err|error|sslvpn_login\w*)=').hasMatch(x) ? x : '${x.split('=').first}=…').join(', ')
        : 'a page of ${b.length} characters${switch (RegExp(r'<title>([^<]*)').firstMatch(b)?[1]) {
            final t? => ' called "$t"',
            _ => '',
          }}';
    return ['Status ${r.status}', if (r.location != null) 'goes to ${r.location!.split('?').first}', short].join('; ');
  }

  static String _plain(String s) => s.replaceAll('&quot;', '"').replaceAll('&#39;', "'").replaceAll('&lt;', '<').replaceAll('&gt;', '>').replaceAll('&amp;', '&');

  Future<FortiConfig> config() async {
    final r = await _send('/remote/fortisslvpn_xml');
    if (r.status != 200 || !r.body.contains('<sslvpn-tunnel')) {
      throw VpnError('Signed in, but the VPN offers no tunnel for this account.', _details(r));
    }
    return FortiConfig.parse(r.body);
  }

  void close() => _http.close(force: true);
}

// ------------------------------------------------------------------ the connection

enum VpnPhase { off, connecting, on }

/// What must be asked while connecting. Null or false gives up.
class VpnQuestions {
  const VpnQuestions({required this.login, required this.code, required this.trust});
  final Future<({String user, String password})?> Function({required bool wrong}) login;
  final Future<String?> Function(Challenge) code;
  final Future<bool> Function(VpnProfile gateway, UnknownCertificate) trust;
}

class Vpn {
  Vpn(this.store, this.changed) {
    store.native.onVpnDown((why) {
      if (phase == VpnPhase.off) return;
      phase = VpnPhase.off;
      active = null;
      note = null;
      error = why.isEmpty ? null : why;
      changed(why.isEmpty ? 'VPN disconnected' : why);
    });
  }
  final Store store;

  /// With a text when something happened that the user did not just ask for.
  final void Function([String? say]) changed;

  VpnPhase phase = VpnPhase.off;
  VpnProfile? active;
  String? error, note, details;

  /// The running VPN carries the other apps too. The setting counts from the next connection on.
  bool wholePhone = false;
  int _run = 0;
  FortiLogin? _login;

  Future<void> connect(VpnProfile p, VpnQuestions ask) async {
    if (phase == VpnPhase.connecting) return;
    if (phase == VpnPhase.on) await disconnect();
    final run = ++_run;
    phase = VpnPhase.connecting;
    active = p;
    error = note = details = null;
    changed();
    try {
      if (!await store.native.vpnPrepare()) throw VpnError('Android needs your permission to start a VPN.');
      if (run != _run) return;
      await store.native.vpnIdle(store.vpnIdle);
      final args = p.kind == VpnKind.fortinet ? await _fortinet(p, ask, run) : await _wireguard(p);
      if (args == null || run != _run) return;
      wholePhone = store.vpnWholePhone;
      note = await store.native.vpnStart({'kind': p.kind.name, 'name': p.name, 'wholePhone': wholePhone, ...args});
      if (run != _run) return;
      phase = VpnPhase.on;
    } on VpnError catch (e) {
      if (run == _run) {
        error = e.message;
        details = e.details;
      }
    } catch (e) {
      if (run == _run) error = '$e';
    } finally {
      _login?.close();
      _login = null;
      if (run == _run && phase != VpnPhase.on) {
        phase = VpnPhase.off;
        active = null;
      }
      if (run == _run) changed();
    }
  }

  Future<Map<String, Object?>?> _wireguard(VpnProfile p) async {
    final conf = await store.native.readSecret(p.secret);
    if (conf == null) throw VpnError('The configuration is no longer on this phone. Paste it again.');
    return {'config': conf};
  }

  Future<Map<String, Object?>?> _fortinet(VpnProfile saved, VpnQuestions ask, int run) async {
    var p = saved, wrong = false, at = 0;
    var user = p.user;
    var password = user.isEmpty ? null : await store.native.readSecret(p.secret);
    while (true) {
      if (password == null || wrong) {
        final l = await ask.login(wrong: wrong);
        if (l == null || run != _run) return null;
        (user, password) = (l.user, l.password);
        wrong = false;
      }
      final all = p.gateways, g = all[at];
      _login?.close();
      final login = _login = FortiLogin(g, user: user);
      try {
        var c = await login.start(password);
        while (c != null) {
          if (run != _run) return null;
          final code = await ask.code(c);
          if (code == null || run != _run) return null;
          c = await login.answer(c, code);
        }
        final f = await login.config();
        return {'host': g.host, 'port': g.port, 'pin': login.seen, 'cookie': login.cookie, 'address': f.address, 'dns': f.dns, 'domains': f.domains, 'routes': f.routes, 'everything': f.everything};
      } on WrongPassword catch (e) {
        if (run != _run) return null;
        details = e.details;
        wrong = true;
      } on Unreachable catch (e) {
        if (run != _run) return null;
        if (++at == all.length) throw all.length == 1 ? e : VpnError('None of the ${all.length} servers can be reached. ${e.message}');
      } on UnknownCertificate catch (e) {
        if (run != _run) return null;
        if (!await ask.trust(g, e) || run != _run) return null;
        // Gateways of one VPN can have different certificates.
        p = active = p.withPin(p.more.isEmpty || p.pin == null ? e.sha256 : '${p.pin},${e.sha256}');
        await store.putVpn(p);
      }
    }
  }

  Future<void> disconnect() async {
    _run++;
    _login?.close();
    phase = VpnPhase.off;
    active = null;
    error = note = details = null;
    changed();
    await store.native.vpnStop();
  }
}
