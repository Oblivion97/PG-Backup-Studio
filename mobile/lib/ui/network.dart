/// The screen before the studio: connect a VPN, or go on without one.
library;

import 'package:flutter/material.dart';

import '../app.dart';
import '../core/store.dart';
import '../core/vpn.dart';
import 'kit.dart';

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
      await app.vpn.connect(p, VpnQuestions(password: ({required wrong}) => _askPassword(context, app, p, wrong), code: (c) => _askCode(context, c), trust: (e) => _askTrust(context, p, e)));
    } finally {
      app.asking = false;
    }
  }
}

Future<String?> _askPassword(BuildContext context, AppState app, VpnProfile p, bool wrong) async {
  if (!context.mounted) return null;
  var text = '', keep = true;
  final ok = await openSheet<bool>(
    context,
    'Password for ${p.name}',
    (context, set) => [
      if (wrong) const ErrorLine('The VPN did not accept the user name or password.'),
      Field('Password of ${p.user}', secret: true, autofocus: true, onChanged: (v) => text = v),
      Tick('Remember the password on this phone', keep, (v) => set(() => keep = v)),
    ],
    foot: (context, _) => [Btn.main('Connect', () => text.isEmpty ? null : Navigator.pop(context, true))],
  );
  if (ok != true) return null;
  await app.store.native.writeSecret(p.secret, keep ? text : null);
  return text;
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
            '${e.changed ? '${p.host} no longer shows the certificate you accepted before.' : 'No known authority confirms that this is really ${p.host}.'} '
            'Someone in between could read your password. Go on only if your network team confirms this fingerprint.',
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
  final name = TextEditingController(text: old?.name), host = TextEditingController(text: old?.host), port = TextEditingController(text: '${old?.port ?? 443}');
  final user = TextEditingController(text: old?.user), realm = TextEditingController(text: old?.realm), pw = TextEditingController(), conf = TextEditingController();
  var kind = old?.kind ?? VpnKind.fortinet, keep = true, removing = false;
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
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 3,
              child: Field(
                'Address',
                controller: host,
                hint: 'vpn.example.com',
                onChanged: (v) {
                  // A pasted address may carry the port and the realm.
                  final g = parseGateway(v);
                  if (g == null || (!v.contains('://') && g.port == null)) return;
                  if (g.port != null) port.text = '${g.port}';
                  if (g.realm.isNotEmpty) realm.text = g.realm;
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: Field('Port', controller: port, number: true)),
          ],
        ),
        const SizedBox(height: 14),
        Field('User', controller: user),
        const SizedBox(height: 14),
        Field('Password', controller: pw, secret: true, hint: old == null ? 'Asked when you connect' : 'Unchanged'),
        Tick('Remember the password on this phone', keep, (v) => set(() => keep = v)),
        Field('Realm (optional)', controller: realm),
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
          final g = parseGateway(host.text), n = int.tryParse(port.text.trim());
          final bad = g == null
              ? 'Enter the VPN address, such as vpn.example.com.'
              : n == null || n < 1 || n > 65535
              ? 'The port is a number from 1 to 65535.'
              : user.text.trim().isEmpty
              ? 'Enter the user name.'
              : null;
          if (bad != null) return set(() => error = bad);
          p = VpnProfile(
            id: id,
            name: name.text.trim().isEmpty ? g!.host : name.text.trim(),
            kind: kind,
            host: g!.host,
            port: n!,
            user: user.text.trim(),
            realm: realm.text.trim(),
            // The accepted certificate belongs to the address.
            pin: old?.host == g.host && old?.port == n ? old?.pin : null,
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
