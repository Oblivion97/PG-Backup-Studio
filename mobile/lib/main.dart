import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'core/store.dart';
import 'ui/glass.dart';
import 'ui/icons.dart';
import 'ui/kit.dart';
import 'ui/liquid.dart';
import 'ui/lists.dart';
import 'ui/nav.dart';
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
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  await Glass.load();
  GlassLight.live = true;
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
      child: TouchPoint(
        child: Stack(
          fit: StackFit.expand,
          children: [
            ExcludeFocus(
              excluding: locked || splash,
              child: ExcludeSemantics(excluding: locked || splash, child: child!),
            ),
            if (locked) LockScreen(lockError, _unlock),
            IgnorePointer(
              ignoring: !splash,
              child: AnimatedSwitcher(
                duration: Duration(milliseconds: Glass.on ? 420 : 250),
                // The splash comes closer and dissolves.
                transitionBuilder: (child, at) => FadeTransition(
                  opacity: at,
                  child: Glass.on ? ScaleTransition(scale: at.drive(Tween(begin: 1.25, end: 1)), child: child) : child,
                ),
                child: splash ? SplashScreen(_start) : const SizedBox.shrink(),
              ),
            ),
          ],
        ),
      ),
    ),
    home: ListenableBuilder(
      listenable: app,
      builder: (_, _) => Tide(
        app.atNetwork ? 0 : 1,
        child: app.atNetwork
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
      body: Aurora(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: Frost(
              radius: 30,
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  children: [
                    AppIcon(Ic.lock, size: 46, color: C.link),
                    const SizedBox(height: 14),
                    const Text(
                      '$appName is locked',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 18),
                    ErrorLine(error),
                    Btn.main('Unlock', onUnlock, icon: Ic.key),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class Home extends StatelessWidget {
  const Home(this.app, {super.key});
  final AppState app;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app,
    builder: (context, _) {
      final s = app.server;
      final needsServer = s == null && (app.nav == Nav.query || app.nav == Nav.tables);
      final media = MediaQuery.of(context), low = lowScreen(context), typing = app.typing && app.nav == Nav.query, keyboard = media.viewInsets.bottom > 0 && (ModalRoute.isCurrentOf(context) ?? true);
      final showNav = !typing && (low || !keyboard);
      final page = Column(
        children: [
          if (s == null)
            const SizedBox(
              width: double.infinity,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(20, 18, 16, 12),
                  child: Text(appName, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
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
            child: Tide(
              app.nav.index,
              upright: low,
              child: needsServer
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('Connect to a server first.', style: TextStyle(color: C.dim)),
                            const SizedBox(height: 12),
                            Btn.main('Servers', () => app.update(() => app.nav = Nav.servers), icon: Ic.servers),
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
          ),
        ],
      );
      return Scaffold(
        body: Aurora(
          child: Stack(
            children: [
              // The same tree with and without the side bar, so the editor keeps its text and focus.
              Row(
                children: [
                  if (low && showNav) NavBar(app, side: true),
                  Expanded(
                    key: const ValueKey('page'),
                    // Pages run on behind the bar; this tells them how much of their end it covers.
                    child: MediaQuery(
                      data: showNav && !low ? media.copyWith(padding: media.padding.copyWith(bottom: NavBar.room(context))) : media,
                      child: page,
                    ),
                  ),
                ],
              ),
              if (showNav && !low) Positioned(left: 0, right: 0, bottom: 0, child: NavBar(app)),
              if (!app.typing) NoteBar(app.note),
            ],
          ),
        ),
      );
    },
  );
}
