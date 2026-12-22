/// The screen before the studio: connect a VPN, or go on without one.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app.dart';
import '../core/store.dart';
import '../core/vpn.dart';
import 'kit.dart';
import 'settings.dart' show appVersion;

class NetworkPage extends StatelessWidget {
  const NetworkPage(this.app, {super.key, required this.button, required this.onDone});
  final AppState app;
  final String button;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app,
    builder: (context, _) {
      final v = app.vpn, on = v.phase == VpnPhase.on;
      return Scaffold(
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
                  children: [
                    const Text('Connect to a network', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    Text(
                      'Use a VPN if your databases are inside a private network. ${(on ? v.wholePhone : app.store.vpnWholePhone) ? 'The whole phone uses it.' : 'Only this app uses it.'}',
                      style: TextStyle(color: C.dim),
                    ),
                    const SizedBox(height: 12),
                    for (final p in app.store.vpns) _VpnCard(app, p),
                    const SizedBox(height: 12),
                    Btn.soft('Add VPN', () => openVpn(context, app, null)),
                    const SizedBox(height: 14),
                    ErrorLine(v.error),
                    if (v.error != null && v.details != null) SelectableText('The gateway said: ${v.details}', style: dim14),
                    if (v.phase != VpnPhase.connecting && v.steps.isNotEmpty) Align(alignment: Alignment.centerLeft, child: LinkBtn('Show the steps', () => _showSteps(context, app))),
                    if (on && v.note != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text(v.note!, style: TextStyle(fontSize: 14, color: C.amber)),
                      ),
                    Text('Another type of VPN? Connect it in its own app, then come back here.', style: dim14),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: C.line)),
                ),
                child: Btn.main(button, onDone),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _VpnCard extends StatelessWidget {
  const _VpnCard(this.app, this.p);
  final AppState app;
  final VpnProfile p;

  @override
  Widget build(BuildContext context) {
    final v = app.vpn, mine = v.active?.id == p.id, on = mine && v.phase == VpnPhase.on, busy = mine && v.phase == VpnPhase.connecting;
    return ListRow(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.name, style: bold),
                  Text(p.detail, style: dim14),
                  if (on) Text('Connected', style: TextStyle(fontSize: 14, color: C.green)),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Change ${p.name}',
              onPressed: mine ? null : () => openVpn(context, app, p),
              icon: Icon(Icons.edit_outlined, size: 20, color: mine ? C.faint : C.dim),
            ),
            on
                ? Btn('Disconnect', () => _leave(context))
                : busy
                ? Btn('Cancel', v.disconnect)
                : Btn.soft('Connect', v.phase == VpnPhase.connecting ? null : () => _join(context)),
          ],
        ),
      ),
    );
  }

  bool _free(AppState app) {
    if (!app.pending) return true;
    app.vpn.error = 'Commit or undo your open changes first.';
    app.update();
    return false;
  }

  void _leave(BuildContext context) {
    if (_free(app)) app.vpn.disconnect();
  }

  Future<void> _join(BuildContext context) async {
    if (!_free(app)) return;
    // Android's question looks like leaving the app; it must not set off the app lock.
    app.asking = true;
    try {
      await app.vpn.connect(p, VpnQuestions(login: ({required wrong}) => _askLogin(context, app, p, wrong), code: (c) => _askCode(context, c), trust: (g, e) => _askTrust(context, g, e)));
    } finally {
      app.asking = false;
    }
  }
}

Future<({String user, String password})?> _askLogin(BuildContext context, AppState app, VpnProfile p, bool wrong) async {
  if (!context.mounted) return null;
  var user = p.user, text = '', keep = p.user.isNotEmpty;
  String? error;
  final ok = await openSheet<bool>(
    context,
    'Sign in to ${p.name}',
    (context, set) => [
      if (wrong) ...[
        const ErrorLine('The VPN did not accept the user name or password.'),
        if (app.vpn.details != null) Text('The gateway said: ${app.vpn.details}', style: dim14),
        const SizedBox(height: 8),
        Text('Capital letters count, also in the user name. Many VPNs block you for a minute after two wrong tries.', style: dim14),
        const SizedBox(height: 12),
      ],
      Field('Username', initial: user, autofocus: user.isEmpty, onChanged: (v) => user = v.trim()),
      const SizedBox(height: 14),
      Field('Password', secret: true, autofocus: user.isNotEmpty, onChanged: (v) => text = v),
      Tick('Save the login on this phone', keep, (v) => set(() => keep = v)),
    ],
    foot: (context, set) => [ErrorLine(error), Btn.main('Connect', () => user.isEmpty || text.isEmpty ? set(() => error = 'Enter the user name and the password.') : Navigator.pop(context, true))],
  );
  if (ok != true) return null;
  await app.store.native.writeSecret(p.secret, keep ? text : null);
  if (keep && user != p.user) {
    final now = app.store.vpns.firstWhere((x) => x.id == p.id, orElse: () => p);
    await app.store.putVpn(VpnProfile(id: p.id, name: p.name, kind: p.kind, host: p.host, port: p.port, more: p.more, user: user, realm: p.realm, pin: now.pin));
  }
  return (user: user, password: text);
}

Future<String?> _askCode(BuildContext context, Challenge c) async {
  if (!context.mounted) return null;
  var text = '';
  return openSheet<String>(
    context,
    'Confirm it is you',
    (context, set) => [
      Text(c.message ?? 'Enter the code from your token app, SMS or email.', style: TextStyle(color: C.dim)),
      const SizedBox(height: 12),
      Field('Code', autofocus: true, number: true, onChanged: (v) => text = v.trim()),
    ],
    foot: (context, _) => [
      if (c.push) ...[Btn('Approve in FortiToken instead', () => Navigator.pop(context, ''), height: 52), const SizedBox(height: 8)],
      Btn.main('Continue', () => text.isEmpty ? null : Navigator.pop(context, text)),
    ],
  );
}

Future<bool> _askTrust(BuildContext context, VpnProfile p, UnknownCertificate e) async {
  if (!context.mounted) return false;
  Widget line(String label, String value, {bool code = false}) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: dim14),
        SelectableText(value, style: code ? mono.copyWith(fontSize: 14) : null),
      ],
    ),
  );
  return await openSheet<bool>(
        context,
        e.changed ? 'The certificate has changed' : 'Unknown certificate',
        (_, _) => [
          Text(
            '${e.changed ? '${p.host} no longer shows the certificate you accepted before.' : 'The phone cannot confirm that this is really ${p.host}.${ip4(p.host) == null ? '' : ' That is usual when a VPN is used by its number instead of a name.'}'} '
            'Someone in between could read your password. Go on only if “Issued to” is your company and your network team confirms the fingerprint.',
            style: TextStyle(color: C.dim),
          ),
          line('SHA-256 fingerprint', e.fingerprint, code: true),
          line('Issued to', e.subject),
          line('Issued by', e.issuer),
          line('Valid until', '${e.until.toLocal()}'.split(' ').first),
        ],
        foot: (context, _) => [
          Btn.main('Do not connect', () => Navigator.pop(context, false)),
          const SizedBox(height: 8),
          Btn.danger('Trust this certificate', () => Navigator.pop(context, true), height: 52),
        ],
      ) ??
      false;
}

void openVpn(BuildContext context, AppState app, VpnProfile? old) {
  final name = TextEditingController(text: old?.name);
  final hosts = [TextEditingController(text: old?.host), for (final g in old?.others ?? const <String>[]) TextEditingController(text: g)];
  final seen = <TextEditingController, int>{for (final c in hosts) c: c.text.length};
  final port = TextEditingController(text: '${old?.port ?? 443}');
  final user = TextEditingController(text: old?.user), realm = TextEditingController(text: old?.realm), pw = TextEditingController(), conf = TextEditingController();
  var kind = old?.kind ?? VpnKind.fortinet, keep = old == null || old.user.isNotEmpty, removing = false;
  String? error;

  openSheet<void>(
    context,
    old == null ? 'Add VPN' : 'VPN',
    (context, set) => [
      if (old == null) ...[
        const Heading('Type'),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final k in VpnKind.values)
              Choice(
                k.label,
                k == kind,
                () => set(() {
                  kind = k;
                  error = null;
                }),
              ),
          ],
        ),
        const SizedBox(height: 14),
      ],
      Field('Name', controller: name, hint: 'For example Office', code: false),
      const SizedBox(height: 14),
      if (kind == VpnKind.fortinet) ...[
        for (final (i, c) in hosts.indexed) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Field(
                  i == 0 ? 'Server' : 'Server ${i + 1}',
                  key: ObjectKey(c),
                  controller: c,
                  hint: 'vpn.example.com',
                  onChanged: (v) {
                    // A pasted address may carry the port, the realm and further servers. Typing is left alone.
                    final pasted = v.length - (seen[c] ?? 0) > 1;
                    seen[c] = v.length;
                    if (!pasted) return;
                    final g = parseGateways(v);
                    if (g == null || (i > 0 && g.more.isEmpty)) return;
                    if (g.more.isEmpty && !v.contains('://')) return;
                    set(() {
                      if (i == 0 && g.port != null) port.text = '${g.port}';
                      if (g.realm.isNotEmpty) realm.text = g.realm;
                      if (g.more.isEmpty) return;
                      c.text = i == 0 || g.port == null ? g.host : '${g.host}:${g.port}';
                      hosts.insertAll(i + 1, [for (final x in g.more.split(';')) TextEditingController(text: x)]);
                    });
                  },
                ),
              ),
              if (hosts.length > 1)
                IconButton(
                  tooltip: 'Remove server ${i + 1}',
                  onPressed: () => set(() => hosts.removeAt(i)),
                  icon: Icon(Icons.close, size: 20, color: C.dim),
                ),
            ],
          ),
          const SizedBox(height: 10),
        ],
        Align(alignment: Alignment.centerLeft, child: LinkBtn('Add server', () => set(() => hosts.add(TextEditingController())))),
        if (hosts.length > 1) Text('Tried from the top; the first one that answers is used.', style: dim14),
        const SizedBox(height: 10),
        Field('Port', controller: port, number: true),
        const Heading('Login'),
        Wrap(spacing: 6, runSpacing: 6, children: [Choice('Save login', keep, () => set(() => keep = true)), Choice('Ask when I connect', !keep, () => set(() => keep = false))]),
        const SizedBox(height: 14),
        if (keep) ...[
          Field('Username', controller: user),
          const SizedBox(height: 14),
          Field('Password', controller: pw, secret: true, hint: old == null ? 'Asked when you connect' : 'Unchanged'),
          const SizedBox(height: 14),
        ],
        Field('Realm (optional)', controller: realm, hint: 'Only if your VPN address ends with one'),
        const SizedBox(height: 10),
        Text('Single sign-on and client certificates are not supported yet.', style: dim14),
      ] else ...[
        Field('Configuration', controller: conf, lines: 8, hint: old == null ? '[Interface]\nPrivateKey = …\nAddress = …\n\n[Peer]\n…' : 'Unchanged'),
        const SizedBox(height: 6),
        Text('Paste the .conf text from your network team. It holds a private key, so it is kept in the phone’s secure storage.', style: dim14),
      ],
      if (old != null)
        Align(
          alignment: Alignment.centerLeft,
          child: LinkBtn(removing ? 'Tap again to remove this VPN from the phone' : 'Remove VPN', () async {
            if (!removing) return set(() => removing = true);
            await app.store.removeVpn(old);
            if (context.mounted) Navigator.pop(context);
            app.update();
          }, color: C.error),
        ),
    ],
    foot: (context, set) => [
      ErrorLine(error),
      Btn.main('Save', () async {
        final VpnProfile p;
        String? secret;
        final id = old?.id ?? newId();
        if (kind == VpnKind.fortinet) {
          final all = [
            for (final c in hosts)
              for (final t in c.text.split(RegExp(r'[;,\n]')))
                if (t.trim().isNotEmpty) parseGateway(t),
          ];
          final n = int.tryParse(port.text.trim());
          final bad = all.isEmpty || all.contains(null)
              ? 'Enter each server as an address, such as vpn.example.com.'
              : n == null || n < 1 || n > 65535
              ? 'The port is a number from 1 to 65535.'
              : keep && user.text.trim().isEmpty
              ? 'Enter the username, or choose “Ask when I connect”.'
              : null;
          if (bad != null) return set(() => error = bad);
          final g = all.first!, first = g.port ?? n!;
          // A port typed with one of the other servers counts for that server only.
          final more = [for (final x in all.skip(1)) (x!.port ?? n!) == first ? x.host : '${x.host}:${x.port ?? n!}'].join(';');
          p = VpnProfile(
            id: id,
            name: name.text.trim().isEmpty ? g.host : name.text.trim(),
            kind: kind,
            host: g.host,
            port: first,
            more: more,
            user: keep ? user.text.trim() : '',
            realm: realm.text.trim().isEmpty ? g.realm : realm.text.trim(),
            // The accepted certificates belong to the servers.
            pin: old != null && old.host == g.host && old.port == first && old.others.join(';') == more ? old.pin : null,
          );
          secret = pw.text.isEmpty ? null : pw.text;
        } else {
          final text = conf.text.trim();
          if (text.isNotEmpty || old == null) {
            final bad = wireguardProblem(text);
            if (bad != null) return set(() => error = bad);
            secret = text;
          }
          final h = secret == null ? old!.host : wireguardHost(secret);
          p = VpnProfile(id: id, name: name.text.trim().isEmpty ? h : name.text.trim(), kind: kind, host: h);
        }
        try {
          if (kind == VpnKind.fortinet && !keep) {
            await app.store.native.writeSecret(p.secret, null);
          } else if (secret != null) {
            await app.store.native.writeSecret(p.secret, secret);
          }
          await app.store.putVpn(p);
        } catch (e) {
          return set(() => error = 'Saving did not work: $e');
        }
        if (context.mounted) Navigator.pop(context);
        app.update();
      }),
    ],
  );
}

/// The same screen from Settings.
void openNetworks(BuildContext context, AppState app) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (context) => NetworkPage(app, button: 'Done', onDone: () => Navigator.pop(context)),
  ),
);

/// Every step of the last try, to send to someone who can help.
Future<void> _showSteps(BuildContext context, AppState app) {
  final text = ['PG Studio Mobile $appVersion', for (final (i, s) in app.vpn.steps.indexed) '${i + 1}. $s'].join('\n');
  return openSheet<void>(
    context,
    'Steps of the last try',
    (context, _) => [
      Text('No password, user name or address of a server is in here.', style: dim14),
      const SizedBox(height: 10),
      SelectableText(text, style: const TextStyle(fontSize: 14, height: 1.5)),
    ],
    foot: (context, _) => [
      Btn.main('Copy', () {
        Clipboard.setData(ClipboardData(text: text));
        Navigator.pop(context);
        app.say('Copied');
      }),
    ],
  );
}
