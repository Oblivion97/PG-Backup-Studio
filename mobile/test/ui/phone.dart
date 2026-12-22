import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pgbs_mobile/app.dart';
import 'package:pgbs_mobile/core/store.dart';
import 'package:pgbs_mobile/main.dart';
import 'package:pgbs_mobile/pg/wire.dart';
import 'package:pgbs_mobile/ui/kit.dart';

import '../live.dart';

export 'package:flutter/material.dart';
export 'package:flutter_test/flutter_test.dart';
export 'package:pgbs_mobile/core/store.dart' show Env;

export '../live.dart';

/// Set SHOTS to a folder to keep a picture of every screen.
final shots = Platform.environment['SHOTS'];

class FakeNative extends Native {
  FakeNative(this.dir);
  final String dir;
  final secrets = <String, String>{};
  final shared = <String>[];
  @override
  Future<String> filesDir() async => dir;
  @override
  Future<String?> readSecret(String key) async => secrets[key];
  @override
  Future<void> writeSecret(String key, String? value) async => value == null ? secrets.remove(key) : secrets[key] = value;
  @override
  bool canVpn = false;
  bool vpnAllowed = true;
  int? idle;
  Map<String, Object?>? tunnel;
  Object? vpnFails;
  void Function(String)? down;
  @override
  Future<bool> vpnPrepare() async => vpnAllowed;
  @override
  Future<String?> vpnStart(Map<String, Object?> args) async {
    if (vpnFails != null) throw vpnFails!;
    tunnel = args;
    return null;
  }

  @override
  Future<void> vpnStop() async => tunnel = null;
  @override
  Future<void> vpnIdle(int minutes) async => idle = minutes;
  @override
  void onVpnDown(void Function(String) f) => down = f;
  bool screenLock = true, owner = true, hidden = false;
  @override
  bool get canProtect => true;
  @override
  Future<bool> hasScreenLock() async => screenLock;
  @override
  Future<bool> confirmOwner(String title) async => owner;
  @override
  Future<void> hideScreen(bool on) async => hidden = on;
  @override
  Future<void> share(String name, String mime, String content) async => shared.add('$name\n$content');
}

const setup = [
  'CREATE TABLE customers (id integer PRIMARY KEY, name text NOT NULL, country text, vip boolean NOT NULL DEFAULT false)',
  'CREATE TABLE orders (id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, customer_id integer NOT NULL REFERENCES customers, total numeric(10,2) NOT NULL, status text DEFAULT \'new\', created_at timestamptz NOT NULL DEFAULT now())',
  'CREATE INDEX orders_status_idx ON orders (status)',
  "CREATE TYPE mood AS ENUM ('calm', 'busy')",
  'CREATE TABLE samples (id integer PRIMARY KEY, ok boolean, small smallint, big bigint, price numeric(6,2), day date, at timestamptz, clock time, mood mood, code varchar(5), doc jsonb)',
  "INSERT INTO samples VALUES (1, true, 7, 9007199254740993, 12.50, '2026-02-10', '2026-02-10 08:30:15+00', '09:15:20', 'calm', 'abc', '{\"a\": 1}')",
  'CREATE TABLE notes (body text)',
  'CREATE VIEW big_orders AS SELECT id, customer_id, total FROM orders WHERE total > 500',
  "INSERT INTO customers SELECT g, (ARRAY['Rahim Traders','Dhaka Mart','Padma Foods','Meghna Stores','Jamuna Supplies'])[1 + g % 5] || ' ' || g, CASE WHEN g % 7 = 0 THEN NULL ELSE 'BD' END, g % 4 = 0 FROM generate_series(1, 40) g",
  "INSERT INTO orders (customer_id, total, status) SELECT 1 + g % 40, (g * 37 % 900) + 0.5, (ARRAY['new','paid','shipped'])[1 + g % 3] FROM generate_series(1, 250) g",
  "INSERT INTO notes VALUES ('no key here')",
  'ANALYZE',
];

Future<void> loadFonts() async {
  Future<void> load(String family, List<String> files) async {
    final l = FontLoader(family);
    for (final f in files) {
      l.addFont(File(f).readAsBytes().then((b) => ByteData.sublistView(b)));
    }
    await l.load();
  }

  final root = File(Platform.resolvedExecutable).parent.path.split(RegExp(r'[\\/]bin[\\/]cache')).first;
  await load('Inter', ['fonts/Inter-Regular.otf', 'fonts/Inter-SemiBold.otf']);
  await load('JetBrains Mono', ['fonts/JetBrainsMono-Regular.ttf', 'fonts/JetBrainsMono-SemiBold.ttf']);
  await load('MaterialIcons', ['$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
}

class Phone {
  Phone(this.t, this.app, this.native);
  final WidgetTester t;
  final AppState app;
  final FakeNative native;
  int n = 0;

  /// Lets the real network work until [done], then lets animations finish.
  Future<void> until(bool Function() done, [String what = 'the screen']) async {
    final clock = Stopwatch()..start();
    while (clock.elapsed < const Duration(seconds: 8)) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2)));
      // Sockets use zero-length timers, which only fire when the test clock moves.
      await t.pump(const Duration(milliseconds: 1));
      if (done()) return settle();
    }
    fail('Timed out waiting for $what');
  }

  Future<void> settle() async {
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> tap(String text, {bool last = false}) async {
    final f = find.text(text).hitTestable();
    expect(f, findsWidgets, reason: 'to tap "$text"');
    await t.tap(last ? f.last : f.first);
    await settle();
  }

  Future<void> type(String label, String text) async {
    final f = find.descendant(
      of: find.ancestor(of: find.text(label, findRichText: true), matching: find.byType(Field)),
      matching: find.byType(TextField),
    );
    await t.enterText(f.last, text);
    await settle();
  }

  /// The phone keyboard comes up or goes.
  Future<void> keyboard(double height) async {
    t.view.viewInsets = FakeViewPadding(bottom: height);
    await settle();
  }

  Future<void> sql(String text) async {
    app.tab.text.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    app.update(() => app.tab.showResults = false);
    await settle();
  }

  Future<void> run() async {
    await tap('Run');
    await settle();
  }

  Future<void> ran() => until(() => !app.running && (app.tab.outcome != null || app.tab.failure != null), 'the query');

  bool sees(String text) => find.textContaining(text, findRichText: true).evaluate().isNotEmpty;

  Future<void> shot(String name) async {
    n++;
    if (shots == null) return;
    final box = t.renderObject<RenderRepaintBoundary>(find.byKey(const Key('phone')));
    await t.runAsync(() async {
      final img = await box.toImage(pixelRatio: 2);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      await File('$shots/${'$n'.padLeft(2, '0')}-$name.png').writeAsBytes(png!.buffer.asUint8List());
    });
  }
}

/// Starts the app on a phone of [size] with one server saved, and connects.
Future<void> onPhone(
  WidgetTester t,
  String db,
  Env kind,
  Future<void> Function(Phone) body, {
  Size size = const Size(390, 844),
  double text = 1,
  bool savePassword = true,
  Duration splash = Duration.zero,
  bool vpn = false,
}) async {
  StudioApp.splashFor = splash;
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  t.view.padding = const FakeViewPadding(top: 36, bottom: 16);
  t.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearAllTestValues);
  final dir = (await t.runAsync(() => Directory.systemTemp.createTemp('pgbs_ui')))!;
  final native = FakeNative(dir.path)..canVpn = vpn;
  final c = live(db: db);
  await t.runAsync(() async {
    loadFonts0 ??= loadFonts();
    await loadFonts0;
    final admin = await PgConnection.connect(live());
    await admin.run('DROP DATABASE IF EXISTS $db WITH (FORCE)');
    await admin.run('CREATE DATABASE $db TEMPLATE template0');
    await admin.close();
    final s = await PgConnection.connect(c);
    for (final q in setup) {
      await s.run(q);
    }
    await s.close();
  });
  final store = (await t.runAsync(() => Store.open(native)))!;
  final server = Server(id: 's1', name: 'Shop', env: kind, host: c.host, port: c.port, user: c.user, database: db);
  await t.runAsync(() => store.putServer(server, savePassword ? c.password : null));
  final app = AppState(store);
  await t.pumpWidget(RepaintBoundary(key: const Key('phone'), child: StudioApp(app)));
  final p = Phone(t, app, native);
  try {
    if (splash == Duration.zero) await p.settle();
    await body(p);
  } finally {
    app.disconnect();
    await p.settle();
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 11));
    await t.runAsync(() async {
      final admin = await PgConnection.connect(live());
      await admin.run('DROP DATABASE IF EXISTS $db WITH (FORCE)');
      await admin.close();
      // A late write of the history may still hold the file for a moment.
      await Future<void>.delayed(const Duration(milliseconds: 100));
      try {
        await dir.delete(recursive: true);
      } on FileSystemException {
        // Windows still holds the file; the temp folder is cleaned by the system.
      }
    });
  }
}

Future<void>? loadFonts0;

Future<void> connect(Phone p) async {
  await p.tap('Connect');
  await p.until(() => p.app.server != null || p.app.connectError != null, 'the connection');
  expect(p.app.connectError, isNull);
}

/// Reads one value past the app, to see what is really saved.
Future<String?> saved(WidgetTester t, String db, String sql) async => await t.runAsync(() async {
  final c = await PgConnection.connect(live(db: db));
  final r = await c.run(sql);
  await c.close();
  return r.rows.single.single ?? 'NULL';
});
