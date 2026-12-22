import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'core/store.dart';
import 'ui/kit.dart';
import 'ui/lists.dart';
import 'ui/network.dart';
import 'ui/query.dart';
import 'ui/settings.dart';
import 'ui/splash.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const ['Inter', 'JetBrains Mono'], await rootBundle.loadString('fonts/OFL.txt'));
    for (final name in const ['wireguard-android', 'wireguard-go']) {
      yield LicenseEntryWithLineBreaks([name], await rootBundle.loadString('licences/$name.txt'));
    }
  });
  final store = await Store.open(const Native());
  if (store.hideScreen && store.native.canProtect) await store.native.hideScreen(true).catchError((_) {});
  runApp(StudioApp(AppState(store)));
}

class StudioApp extends StatefulWidget {
  const StudioApp(this.app, {super.key});
  final AppState app;

  /// The app locks when it was left for this long.
  @visibleForTesting
  static Duration lockAfter = const Duration(minutes: 1);

  /// How long the splash screen stays; a tap ends it sooner.
  @visibleForTesting
  static Duration splashFor = const Duration(milliseconds: 1600);

  @override
  State<StudioApp> createState() => _StudioAppState();
}

class _StudioAppState extends State<StudioApp> with WidgetsBindingObserver {
  AppState get app => widget.app;
  Store get store => app.store;
  late bool locked = store.appLock && store.native.canProtect;
  String? lockError;
  DateTime? _left;
  late bool splash = StudioApp.splashFor > Duration.zero;
  Timer? _splashTimer;

  @override
  void initState() {
    super.initState();
    applyLook(store, WidgetsBinding.instance.platformDispatcher.platformBrightness);
    // Before the Navigator, so that Back cannot reach the screens under the lock.
    WidgetsBinding.instance.addObserver(this);
    app.addListener(_look);
    WidgetsBinding.instance.addPostFrameCallback((_) => splash ? _splashTimer = Timer(StudioApp.splashFor, _start) : _start());
  }

  /// Ends the splash screen. The fingerprint question and the last server wait for it.
  void _start() {
    _splashTimer?.cancel();
    if (_started) return;
    _started = true;
    if (splash) setState(() => splash = false);
    locked ? _unlock() : _reopen();
  }

  bool _started = false;

  @override
  void dispose() {
    _splashTimer?.cancel();
    app.removeListener(_look);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // ---------------------------------------------------------------- colours

  @override
  void didChangePlatformBrightness() => _look();

  void _look() {
    if (!applyLook(store, WidgetsBinding.instance.platformDispatcher.platformBrightness)) return;
    // Every widget reads the colours while it builds, constant ones too, so all of them build again.
    void again(Element e) {
      e.markNeedsBuild();
      e.visitChildren(again);
    }

    again(context as Element);
  }

  // ---------------------------------------------------------------- the app lock

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      if (!app.asking) _left ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final left = _left;
      _left = null;
      if (left == null || locked || !store.appLock || !store.native.canProtect) return;
      if (DateTime.now().difference(left) < StudioApp.lockAfter) return;
      FocusManager.instance.primaryFocus?.unfocus();
      setState(() => locked = true);
      _unlock();
    }
  }

  @override
  Future<bool> didPopRoute() async {
    if (!locked) return false;
    await SystemNavigator.pop();
    return true;
  }

  Future<void> _unlock() async {
    if (app.asking) return;
    app.asking = true;
    String? error;
    var ok = false;
    try {
      // Removing the screen lock takes the PIN, so whoever did it may open the app.
      ok = !await store.native.hasScreenLock() || await store.native.confirmOwner('Unlock $appName');
    } catch (e) {
      error = 'The phone could not check it: $e';
    } finally {
      app.asking = false;
    }
    if (!mounted) return;
    setState(() {
      locked = !ok;
      lockError = error;
    });
    if (ok) _reopen();
  }

  bool _opened = false;

  /// Once per start.
  void _reopen() {
    if (_opened || app.atNetwork) return;
    _opened = true;
    final last = store.servers.where((s) => s.id == store.lastServer).firstOrNull;
    if (store.reopen && last != null) connectTo(app.navigator.currentContext!, app, last);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: appName,
    debugShowCheckedModeBanner: false,
    navigatorKey: app.navigator,
    theme: theme(),
    themeAnimationDuration: Duration.zero,
    builder: (context, child) => AnnotatedRegion(
      value: barStyle(dark: C.now.isDark),
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeFocus(
            excluding: locked || splash,
            child: ExcludeSemantics(excluding: locked || splash, child: child!),
          ),
          if (locked) LockScreen(lockError, _unlock),
          AnimatedSwitcher(duration: const Duration(milliseconds: 250), child: splash ? SplashScreen(_start) : const SizedBox.shrink()),
        ],
      ),
    ),
    home: ListenableBuilder(
      listenable: app,
      builder: (_, _) => app.atNetwork
          ? NetworkPage(
              app,
              button: 'Next',
              onDone: () {
                app.update(() => app.atNetwork = false);
                _reopen();
              },
            )
          : Home(app),
    ),
  );
}

class LockScreen extends StatelessWidget {
  const LockScreen(this.error, this.onUnlock, {super.key});
  final String? error;
  final VoidCallback onUnlock;
  @override
  Widget build(BuildContext context) => AnnotatedRegion(
    value: barStyle(dark: C.now.isDark),
    child: Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: Column(
            children: [
              Icon(Icons.lock_outline, size: 40, color: C.dim),
              const SizedBox(height: 14),
              const Text(
                '$appName is locked',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 18),
              ErrorLine(error),
              Btn.main('Unlock', onUnlock),
            ],
          ),
        ),
      ),
    ),
  );
}

class Home extends StatelessWidget {
  const Home(this.app, {super.key});
  final AppState app;

  static const _nav = [
    (Nav.query, 'Query', Icons.terminal),
    (Nav.tables, 'Tables', Icons.table_chart_outlined),
    (Nav.saved, 'Saved', Icons.bookmark_border),
    (Nav.servers, 'Servers', Icons.dns_outlined),
    (Nav.settings, 'Settings', Icons.settings_outlined),
  ];

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app,
    builder: (context, _) {
      final s = app.server;
      final needsServer = s == null && (app.nav == Nav.query || app.nav == Nav.tables);
      final low = lowScreen(context), typing = app.typing && app.nav == Nav.query, showNav = !typing;
      final page = Column(
        children: [
          if (s == null)
            Container(
              color: C.panel,
              width: double.infinity,
              child: const SafeArea(
                bottom: false,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(16, 20, 16, 18),
                  child: Text(appName, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                ),
              ),
            )
          else if (typing && roomAboveKeyboard(context) < 480)
            // Only the colour of the server stays, so it is clear where a query runs.
            AnnotatedRegion(
              value: barStyle(dark: true),
              child: Container(color: envColor(s.env), height: MediaQuery.paddingOf(context).top + 4),
            )
          else
            TopBar(
              title: s.database,
              line: s.name == s.database ? s.env.label : '${s.name}, ${s.env.label}',
              env: s.env,
              canEdit: app.canEdit,
              onLock: app.canEdit ? app.lock : app.unlock,
              onTitle: () => openDatabases(context, app),
              onSearch: () => openSearch(context, app),
            ),
          Expanded(
            key: const ValueKey('nav'),
            child: needsServer
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('Connect to a server first.', style: TextStyle(color: C.dim)),
                          const SizedBox(height: 12),
                          Btn.main('Servers', () => app.update(() => app.nav = Nav.servers)),
                        ],
                      ),
                    ),
                  )
                : switch (app.nav) {
                    Nav.query => QueryPage(app),
                    Nav.tables => TablesPage(app),
                    Nav.saved => SavedPage(app),
                    Nav.servers => ServersPage(app),
                    Nav.settings => SettingsPage(app),
                  },
          ),
          if (showNav && !low) _navBar(false),
        ],
      );
      return Scaffold(
        body: Stack(
          children: [
            // The same tree with and without the side bar, so the editor keeps its text and focus.
            Row(
              children: [
                if (low && showNav) _navBar(true),
                Expanded(key: const ValueKey('page'), child: page),
              ],
            ),
            if (!app.typing) NoteBar(app.note),
          ],
        ),
      );
    },
  );

  /// Along the bottom; along the side when the phone is on its side.
  Widget _navBar(bool side) {
    final items = [
      for (final (n, label, icon) in _nav)
        Expanded(
          child: Semantics(
            selected: n == app.nav,
            button: true,
            child: InkWell(
              onTap: () => app.update(() => app.nav = n),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 23, color: n == app.nav ? C.link : C.dim),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        label,
                        maxLines: 1,
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: n == app.nav ? C.link : C.dim),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
    ];
    return Container(
      decoration: BoxDecoration(
        color: C.panel,
        border: side ? Border(right: BorderSide(color: C.line)) : Border(top: BorderSide(color: C.line)),
      ),
      child: SafeArea(
        top: side,
        right: false,
        child: side
            ? SizedBox(
                width: 76,
                // All tabs in view on a low screen; very low ones scroll.
                child: LayoutBuilder(
                  builder: (context, box) => SingleChildScrollView(
                    child: Column(
                      children: [
                        for (final i in items)
                          SizedBox(
                            height: (box.maxHeight / items.length).clamp(58, 74),
                            child: Column(children: [i]),
                          ),
                      ],
                    ),
                  ),
                ),
              )
            : Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Row(children: items),
              ),
      ),
    );
  }
}
