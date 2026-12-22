import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'core/store.dart';
import 'ui/kit.dart';
import 'ui/lists.dart';
import 'ui/query.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const ['Inter', 'JetBrains Mono'], await rootBundle.loadString('fonts/OFL.txt'));
  });
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(statusBarIconBrightness: Brightness.light, statusBarBrightness: Brightness.dark, systemNavigationBarColor: C.panel));
  final app = AppState(await Store.open(const Native()));
  runApp(StudioApp(app));
}

class StudioApp extends StatelessWidget {
  const StudioApp(this.app, {super.key});
  final AppState app;
  @override
  Widget build(BuildContext context) => MaterialApp(title: 'PG Backup Studio', debugShowCheckedModeBanner: false, navigatorKey: app.navigator, theme: theme(), home: Home(app));
}

class Home extends StatelessWidget {
  const Home(this.app, {super.key});
  final AppState app;

  static const _nav = [
    (Nav.query, 'Query', Icons.terminal),
    (Nav.tables, 'Tables', Icons.table_chart_outlined),
    (Nav.saved, 'Saved', Icons.bookmark_border),
    (Nav.servers, 'Servers', Icons.dns_outlined),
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
                  child: Text('PG Backup Studio', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                ),
              ),
            )
          else if (typing && roomAboveKeyboard(context) < 480)
            // Only the colour of the server stays, so it is clear where a query runs.
            Container(color: envColor(s.env), height: MediaQuery.paddingOf(context).top + 4)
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
                          const Text('Connect to a server first.', style: TextStyle(color: C.dim)),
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
                padding: const EdgeInsets.symmetric(vertical: 6),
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
        border: side ? const Border(right: BorderSide(color: C.line)) : const Border(top: BorderSide(color: C.line)),
      ),
      child: SafeArea(
        top: side,
        right: false,
        child: side
            ? SizedBox(
                width: 76,
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      for (final i in items) SizedBox(height: 74, child: Column(children: [i])),
                    ],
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
