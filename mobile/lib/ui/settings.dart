/// The Settings tab.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app.dart';
import '../core/store.dart';
import '../core/vpn.dart';
import '../pg/catalog.dart';
import 'glass.dart';
import 'icons.dart';
import 'kit.dart';
import 'liquid.dart';
import 'network.dart';
import 'splash.dart';

/// The same as in pubspec.yaml; a test compares them.
const appVersion = '0.7.1';

const rowLimits = [100, 500, 1000, 5000, 10000], timeLimits = [30, 60, 300, 900, 0], idleLimits = [5, 10, 15, 30, 60, 120, 0];

String scopeLabel(bool wholePhone) => wholePhone ? 'The whole phone' : 'This app only';

String idleLabel(int minutes) => switch (minutes) {
  0 => 'Never',
  < 60 => '$minutes min',
  60 => '1 hour',
  _ => '${minutes ~/ 60} hours',
};

String timeLabel(int seconds) => switch (seconds) {
  0 => 'Never',
  < 60 => '$seconds s',
  _ => '${seconds ~/ 60} min',
};

/// A name, what it is set to, and a tap to change it.
class SettingRow extends StatelessWidget {
  const SettingRow(this.label, this.value, this.onTap, {super.key, this.icon, this.color});
  final Ic? icon;
  final String label, value;
  final VoidCallback onTap;
  final Color? color;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: ListRow(
      onTap: onTap,
      child: Row(
        children: [
          if (icon != null) IconTile(icon!, color: color),
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontWeight: FontWeight.w500, color: color),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            value,
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.link),
          ),
        ],
      ),
    ),
  );
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow(this.icon, this.label, this.on, this.onChanged, {this.about});
  final Ic icon;
  final String label;
  final String? about;
  final bool on;
  final void Function(bool) onChanged;
  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: ListRow(
      onTap: () => onChanged(!on),
      child: Row(
        children: [
          IconTile(icon),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontWeight: FontWeight.w500)),
                if (about != null) Text(about!, style: dim14),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Switch(value: on, onChanged: onChanged),
        ],
      ),
    ),
  );
}

class SettingsPage extends StatefulWidget {
  const SettingsPage(this.app, {super.key});
  final AppState app;
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  AppState get app => widget.app;
  Store get s => app.store;
  void _set(VoidCallback change) {
    change();
    s.save();
    app.update();
  }

  void _pick<T>(String title, List<T> options, T now, String Function(T) label, void Function(T) set) => openSheet<void>(
    context,
    title,
    (context, _) => [
      for (final o in options)
        Semantics(
          selected: o == now,
          child: ListRow(
            onTap: () {
              Navigator.pop(context);
              _set(() => set(o));
            },
            child: Row(
              children: [
                Expanded(child: Text(label(o), style: o == now ? bold : null)),
                if (o == now) AppIcon(Ic.check, color: C.link),
              ],
            ),
          ),
        ),
    ],
  );

  void _confirm(String title, String about, String button, Future<void> Function() go, String done) => openSheet<void>(
    context,
    title,
    (_, _) => [Text(about, style: TextStyle(color: C.dim)), const SizedBox(height: 8)],
    foot: (context, _) => [
      Btn.danger(button, () async {
        Navigator.pop(context);
        try {
          await go();
          app.say(done);
        } catch (e) {
          app.say('That did not work: $e');
        }
      }, height: 52),
    ],
  );

  /// The phone asks for the fingerprint or PIN first, so nobody can turn the lock off, or on without having one.
  Future<void> _appLock(bool on) async {
    try {
      if (!await s.native.hasScreenLock()) {
        if (!on) return _set(() => s.appLock = false);
        return app.say('Set a screen lock in the phone settings first');
      }
      app.asking = true;
      final ok = await s.native.confirmOwner(on ? 'Turn on the app lock' : 'Turn off the app lock');
      if (ok) _set(() => s.appLock = on);
    } catch (e) {
      app.say('That did not work: $e');
    } finally {
      app.asking = false;
    }
  }

  Future<void> _hideScreen(bool on) async {
    try {
      await s.native.hideScreen(on);
      _set(() => s.hideScreen = on);
    } catch (e) {
      app.say('That did not work: $e');
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: EdgeInsets.fromLTRB(12, 0, 12, 16 + MediaQuery.paddingOf(context).bottom),
    children: [
      const Heading('Appearance'),
      Wrap(spacing: 6, runSpacing: 6, children: [for (final x in Look.values) Choice(x.label, s.look == x, () => _set(() => s.look = x))]),
      const SizedBox(height: 10),
      Group([
        SettingRow(
          icon: Ic.text,
          'Text size of SQL and tables',
          '${s.textSize}',
          () => _pick('Text size of SQL and tables', const [12, 13, 14, 16, 18, 20], s.textSize, (v) => '$v', (v) => s.textSize = v),
        ),
        Container(
          height: 56,
          alignment: Alignment.centerLeft,
          child: Text(
            'SELECT total FROM orders',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: mono.copyWith(fontSize: s.textSize.toDouble(), color: C.dim),
          ),
        ),
        _SwitchRow(Ic.drop, 'Glass look', s.glass, (v) => _set(() => s.glass = v), about: 'Turn it off to save power or if the app feels slow.'),
        _SwitchRow(Ic.rows, 'Compact rows', s.compact, (v) => _set(() => s.compact = v), about: 'Shows more rows of a table at once.'),
      ]),
      const Heading('Queries'),
      Group([
        SettingRow(icon: Ic.lines, 'Row limit', count(s.rowLimit), () => _pick('Row limit', rowLimits, s.rowLimit, count, (v) => s.rowLimit = v)),
        SettingRow(icon: Ic.clock, 'Stop queries after', timeLabel(s.timeoutS), () => _pick('Stop queries after', timeLimits, s.timeoutS, timeLabel, (v) => s.timeoutS = v)),
        SettingRow(icon: Ic.tables, 'Load table rows', '${s.pageSize} at a time', () => _pick('Load table rows', const [50, 100, 200, 500], s.pageSize, (v) => '$v at a time', (v) => s.pageSize = v)),
        _SwitchRow(Ic.idea, 'Suggest queries while typing', s.ideas, (v) => _set(() => s.ideas = v)),
        _SwitchRow(Ic.history, 'Keep a history of queries', s.keepHistory, (v) => _set(() => s.keepHistory = v)),
      ]),
      const Heading('Connection'),
      Group([
        _SwitchRow(Ic.plug, 'Open the last server at start', s.reopen, (v) => _set(() => s.reopen = v)),
        SettingRow(
          icon: Ic.edit,
          'Production stays editable for',
          '${s.editMinutes} min',
          () => _pick('Production stays editable for', const [5, 10, 30, 60], s.editMinutes, (v) => '$v min', (v) => s.editMinutes = v),
        ),
      ]),

      if (s.native.canVpn) ...[
        const Heading('VPN'),
        Group([
          SettingRow(icon: Ic.network, 'VPN connections', switch (app.vpn.phase) {
            VpnPhase.on => app.vpn.active!.name,
            VpnPhase.connecting => 'Connecting…',
            VpnPhase.off => 'Off',
          }, () => openNetworks(context, app)),
          SettingRow(
            icon: Ic.power,
            'Disconnect in the background after',
            idleLabel(s.vpnIdle),
            () => _pick('Disconnect in the background after', idleLimits, s.vpnIdle, idleLabel, (v) {
              s.vpnIdle = v;
              s.native.vpnIdle(v);
            }),
          ),
          SettingRow(
            icon: Ic.phone,
            'Use the VPN for',
            scopeLabel(s.vpnWholePhone),
            () => _pick('Use the VPN for', const [false, true], s.vpnWholePhone, scopeLabel, (v) {
              s.vpnWholePhone = v;
              if (app.vpn.phase == VpnPhase.on && app.vpn.wholePhone != v) app.say('This counts from the next time you connect the VPN');
            }),
          ),
          if (s.vpnWholePhone)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'Your browser and all other apps use the VPN too.${s.vpnIdle == 0 ? '' : ' Using another app counts as background, so the VPN ends after ${idleLabel(s.vpnIdle)} there.'}',
                style: dim14,
              ),
            ),
          _SwitchRow(Ic.shield, 'Offer the VPN at start', s.vpnAtStart, (v) => _set(() => s.vpnAtStart = v), about: 'Closing the app always ends the VPN.'),
        ]),
      ],

      const Heading('Privacy'),
      Group([
        if (s.native.canProtect) ...[
          _SwitchRow(Ic.lock, 'App lock', s.appLock, _appLock, about: 'Asks for your fingerprint or PIN at start and after a minute away.'),
          _SwitchRow(Ic.view, 'Hide the screen', s.hideScreen, _hideScreen, about: 'Blocks screenshots and hides the app in the list of recent apps.'),
        ],
        SettingRow(
          icon: Ic.key,
          'Forget all saved passwords',
          '',
          () => _confirm(
            'Forget all saved passwords?',
            'Servers and VPNs stay in the list. The app asks for the password when you connect.',
            'Forget passwords',
            s.forgetPasswords,
            'Passwords forgotten',
          ),
          color: C.error,
        ),
        SettingRow(
          icon: Ic.trash,
          'Clear history',
          '',
          () => _confirm('Clear the history?', 'Saved queries stay.', 'Clear history', () async {
            s.history.clear();
            await s.save();
          }, 'History cleared'),
          color: C.error,
        ),
      ]),
      const Heading('About'),
      Group([SettingRow(icon: Ic.page, 'Open source licences', '', () => Navigator.of(context).push(liquidRoute<void>((_) => const LicencesPage())))]),
      Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Text('$appName $appVersion', style: dim14),
      ),
    ],
  );
}

/// The open source parts of the app; a tap shows the licences of one.
class LicencesPage extends StatefulWidget {
  const LicencesPage({super.key});
  @override
  State<LicencesPage> createState() => _LicencesPageState();
}

class _LicencesPageState extends State<LicencesPage> {
  late final Future<Map<String, List<String>>> _all = _load();

  static Future<Map<String, List<String>>> _load() async {
    final found = <String, List<String>>{};
    await for (final x in LicenseRegistry.licenses) {
      final text = x.paragraphs.map((p) => p.text).join('\n\n');
      for (final name in x.packages) {
        (found[name] ??= []).add(text);
      }
    }
    return {for (final n in found.keys.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()))) n: found[n]!};
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Aurora(
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 8, 16, 8),
              child: Row(
                children: [
                  IconBtn(
                    onPressed: () => Navigator.pop(context),
                    tooltip: 'Back',
                    icon: AppIcon(Ic.back, size: 26, color: C.text),
                  ),
                  const Expanded(
                    child: Text('Open source licences', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
            ),
            Expanded(
              child: FutureBuilder(
                future: _all,
                builder: (context, all) => ListView(
                  padding: EdgeInsets.fromLTRB(12, 0, 12, 16 + MediaQuery.paddingOf(context).bottom),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                      child: Text(all.hasError ? 'The licences could not be read: ${all.error}' : 'Parts made by others in $appName $appVersion', style: dim14),
                    ),
                    for (final MapEntry(key: name, value: texts) in (all.data ?? const <String, List<String>>{}).entries)
                      CardRow(
                        onTap: () => openSheet<void>(
                          context,
                          name,
                          (_, _) => [
                            for (final t in texts)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 20),
                                child: SelectableText(t, style: dim14),
                              ),
                          ],
                        ),
                        child: Row(
                          children: [
                            const IconTile(Ic.page),
                            Expanded(child: Text(name, style: bold)),
                            const AppIcon(Ic.chevron, size: 18),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
