/// The Settings tab.
library;

import 'package:flutter/material.dart';

import '../app.dart';
import '../core/ask.dart';
import '../core/store.dart';
import '../pg/catalog.dart';
import 'kit.dart';

/// The same as in pubspec.yaml; a test compares them.
const appVersion = '0.2.0';

const rowLimits = [100, 500, 1000, 5000, 10000], timeLimits = [30, 60, 300, 900, 0];

String timeLabel(int seconds) => switch (seconds) {
  0 => 'Never',
  < 60 => '$seconds s',
  _ => '${seconds ~/ 60} min',
};

/// A name, what it is set to, and a tap to change it.
class SettingRow extends StatelessWidget {
  const SettingRow(this.label, this.value, this.onTap, {super.key, this.color});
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
  const _SwitchRow(this.label, this.on, this.onChanged, {this.about});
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
  bool? hasKey;

  @override
  void initState() {
    super.initState();
    _readKey();
  }

  Future<void> _readKey() async {
    final k = await s.native.readSecret(askSecret);
    if (mounted) setState(() => hasKey = k != null);
  }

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
                if (o == now) Icon(Icons.check, size: 20, color: C.link),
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

  void _apiKey() {
    if (hasKey ?? false) {
      return _confirm('Claude API key', 'Without the key, Ask in plain words asks for it again.', 'Remove the API key', () async {
        await s.native.writeSecret(askSecret, null);
        await _readKey();
      }, 'API key removed');
    }
    final key = TextEditingController();
    String? error;
    openSheet<void>(
      context,
      'Claude API key',
      (_, _) => [
        Field('Your Claude API key', controller: key, secret: true, hint: 'sk-ant-…', autofocus: true),
        const SizedBox(height: 10),
        Text('For Ask in plain words. The key is kept in the phone’s secure storage. Your Claude Console account pays for each question.', style: dim14),
      ],
      foot: (context, set) => [
        ErrorLine(error),
        Btn.main('Save', () async {
          final k = key.text.trim();
          if (k.isEmpty) return set(() => error = 'Enter an API key first.');
          try {
            await s.native.writeSecret(askSecret, k);
          } catch (e) {
            return set(() => error = 'Saving did not work: $e');
          }
          await _readKey();
          if (context.mounted) Navigator.pop(context);
          app.say('API key saved');
        }),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
    children: [
      const Heading('Appearance'),
      Wrap(spacing: 6, runSpacing: 6, children: [for (final x in Look.values) Choice(x.label, s.look == x, () => _set(() => s.look = x))]),
      const SizedBox(height: 6),
      SettingRow('Text size of SQL and tables', '${s.textSize}', () => _pick('Text size of SQL and tables', const [12, 13, 14, 16, 18, 20], s.textSize, (v) => '$v', (v) => s.textSize = v)),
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
      _SwitchRow('Compact rows', s.compact, (v) => _set(() => s.compact = v), about: 'Shows more rows of a table at once.'),

      const Heading('Queries'),
      SettingRow('Row limit', count(s.rowLimit), () => _pick('Row limit', rowLimits, s.rowLimit, count, (v) => s.rowLimit = v)),
      SettingRow('Stop queries after', timeLabel(s.timeoutS), () => _pick('Stop queries after', timeLimits, s.timeoutS, timeLabel, (v) => s.timeoutS = v)),
      SettingRow('Load table rows', '${s.pageSize} at a time', () => _pick('Load table rows', const [50, 100, 200, 500], s.pageSize, (v) => '$v at a time', (v) => s.pageSize = v)),
      _SwitchRow('Suggest queries while typing', s.ideas, (v) => _set(() => s.ideas = v)),
      _SwitchRow('Keep a history of queries', s.keepHistory, (v) => _set(() => s.keepHistory = v)),

      const Heading('Connection'),
      _SwitchRow('Open the last server at start', s.reopen, (v) => _set(() => s.reopen = v)),
      SettingRow(
        'Production stays editable for',
        '${s.editMinutes} min',
        () => _pick('Production stays editable for', const [5, 10, 30, 60], s.editMinutes, (v) => '$v min', (v) => s.editMinutes = v),
      ),

      const Heading('Privacy'),
      if (s.native.canProtect) ...[
        _SwitchRow('App lock', s.appLock, _appLock, about: 'Asks for your fingerprint or PIN at start and after a minute away.'),
        _SwitchRow('Hide the screen', s.hideScreen, _hideScreen, about: 'Blocks screenshots and hides the app in the list of recent apps.'),
      ],
      SettingRow('Claude API key', switch (hasKey) {
        null => '',
        true => 'Saved',
        false => 'Not set',
      }, _apiKey),
      SettingRow(
        'Forget all saved passwords',
        '',
        () => _confirm('Forget all saved passwords?', 'The servers stay in the list. The app asks for the password when you connect.', 'Forget passwords', s.forgetPasswords, 'Passwords forgotten'),
        color: C.error,
      ),
      SettingRow(
        'Clear history',
        '',
        () => _confirm('Clear the history?', 'Saved queries stay.', 'Clear history', () async {
          s.history.clear();
          await s.save();
        }, 'History cleared'),
        color: C.error,
      ),

      const Heading('About'),
      SettingRow('Open source licences', '', () => showLicensePage(context: context, applicationName: 'PG Backup Studio', applicationVersion: appVersion)),
      Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Text('PG Backup Studio $appVersion', style: dim14),
      ),
    ],
  );
}
