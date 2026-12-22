import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pgbs_mobile/core/store.dart';
import 'package:pgbs_mobile/ui/kit.dart';
import 'package:pgbs_mobile/ui/settings.dart';

class _Dir extends Native {
  _Dir(this.dir);
  final String dir;
  final secrets = <String, String?>{};
  @override
  Future<String> filesDir() async => dir;
  @override
  void onVpnDown(void Function(String) f) {}
  @override
  Future<void> writeSecret(String key, String? value) async => secrets[key] = value;
}

double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (max(x, y) + .05) / (min(x, y) + .05);
}

void main() {
  for (final (name, p) in [('dark', Palette.dark), ('light', Palette.light), ('black', Palette.black)]) {
    test('text can be read: $name', () {
      const white = Colors.white;
      final pairs = {
        for (final (n, c) in [('text', p.text), ('dim', p.dim), ('faint', p.faint), ('link', p.link), ('error', p.error), ('green', p.green)])
          for (final (m, b) in [('bg', p.bg), ('panel', p.panel)]) '$n on $m': (c, b),
        for (final (n, c) in [('keyword', p.keyword), ('string', p.string), ('number', p.number), ('function', p.function), ('column', p.column), ('faint', p.faint), ('text', p.text)]) ...{
          '$n on current': (c, p.current),
          '$n on bg': (c, p.bg),
        },
        'text on button': (p.text, p.button),
        'dim on button': (p.dim, p.button),
        'text on picked': (p.text, p.picked),
        'soft': (p.softText, p.soft),
        'red': (p.redText, p.redBg),
        'red code': (p.redSoft, p.redBg),
        'amber': (p.amber, p.amberBg),
        'changed': (p.changed, p.amberBg),
        'green tag': (p.green, p.greenBg),
        'main button': (white, p.blue),
        'red button': (white, p.red),
        'commit button': (white, p.commit),
        'note': (white, p.note),
        'production': (white, p.production),
        'staging': (white, p.staging),
        'development': (white, p.development),
      };
      final bad = [
        for (final e in pairs.entries)
          if (contrast(e.value.$1, e.value.$2) < 4.5) '${e.key}: ${contrast(e.value.$1, e.value.$2).toStringAsFixed(2)}',
      ];
      expect(bad, isEmpty);
      expect(contrast(p.field, p.bg), greaterThan(3), reason: 'the edge of a field');
    });
  }

  test('settings are kept, and old files still open', () async {
    final dir = await Directory.systemTemp.createTemp('pgbs_set');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/studio.json');
    // A file from version 0.1.0.
    await file.writeAsString(jsonEncode({'servers': [], 'saved': [], 'history': [], 'rowLimit': 100, 'timeoutS': 60, 'ideas': false, 'lastServer': null}));
    final native = _Dir(dir.path);
    final a = await Store.open(native);
    expect(native.secrets, {'ask.key': null}, reason: 'a key kept by an older version is removed');
    expect((a.rowLimit, a.timeoutS, a.ideas, a.look, a.pageSize, a.appLock), (100, 60, false, Look.dark, 100, false));
    a
      ..look = Look.light
      ..textSize = 18
      ..compact = a.reopen = a.appLock = a.hideScreen = true
      ..keepHistory = false
      ..pageSize = 200
      ..editMinutes = 5;
    a.remember(HistoryItem('SELECT 1', DateTime.now(), 1, true));
    expect(a.history, isEmpty);
    await a.save();
    final b = await Store.open(native);
    expect((b.look, b.textSize, b.compact, b.reopen, b.appLock, b.hideScreen, b.keepHistory, b.pageSize, b.editMinutes), (Look.light, 18, true, true, true, true, false, 200, 5));
  });

  test('the theme follows the phone only when asked to', () async {
    final dir = await Directory.systemTemp.createTemp('pgbs_set');
    addTearDown(() => dir.delete(recursive: true));
    final s = await Store.open(_Dir(dir.path));
    applyLook(s..look = Look.system, Brightness.light);
    expect(C.now, Palette.light);
    applyLook(s, Brightness.dark);
    expect(C.now, Palette.dark);
    applyLook(s..look = Look.light, Brightness.dark);
    expect(C.now, Palette.light);
    expect(applyLook(s, Brightness.dark), isFalse);
    applyLook(s..look = Look.dark, Brightness.light);
  });

  test('the version is the one that is built', () => expect(File('pubspec.yaml').readAsStringSync(), contains('version: $appVersion+')));
}
