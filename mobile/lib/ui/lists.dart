/// The Tables, Saved and Servers tabs, and what opens from them.
library;

import 'package:flutter/material.dart';

import '../app.dart';
import '../core/store.dart';
import '../core/suggest.dart';
import '../pg/catalog.dart';
import '../pg/sql.dart';
import '../pg/wire.dart';
import 'glass.dart';
import 'icons.dart';
import 'kit.dart';
import 'liquid.dart';
import 'query.dart';
import 'table.dart';

class TablesPage extends StatefulWidget {
  const TablesPage(this.app, {super.key});
  final AppState app;
  @override
  State<TablesPage> createState() => _TablesPageState();
}

class _TablesPageState extends State<TablesPage> {
  String find = '';
  int? open;

  @override
  Widget build(BuildContext context) {
    final app = widget.app, low = find.trim().toLowerCase();
    final list = app.catalog.tables.where((t) => t.label.toLowerCase().contains(low)).toList();
    return RefreshIndicator(
      onRefresh: app.reload,
      child: ListView.builder(
        padding: EdgeInsets.fromLTRB(12, 10, 12, 12 + MediaQuery.paddingOf(context).bottom),
        itemCount: list.length + 2,
        itemBuilder: (context, i) {
          if (i == 0) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Field('Find a table', onChanged: (v) => setState(() => find = v)),
                const SizedBox(height: 8),
                Btn.soft('New table', () => openNewTable(context, app), icon: Ic.add),
                const SizedBox(height: 12),
              ],
            );
          }
          if (i == list.length + 1) {
            final text = list.isEmpty
                ? (low.isEmpty ? 'This database has no tables yet.' : 'No table matches.')
                : app.catalog.truncated
                ? 'Only the first ${digits(maxTables)} tables are listed.'
                : '';
            return Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                text,
                textAlign: TextAlign.center,
                style: TextStyle(color: C.dim),
              ),
            );
          }
          return _tile(app, list[i - 1]);
        },
      ),
    );
  }

  Widget _tile(AppState app, TableInfo t) {
    final on = open == t.oid;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Frost(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              expanded: on,
              child: InkWell(
                onTap: () => setState(() => open = on ? null : t.oid),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 54),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      IconTile(t.isTable ? Ic.tables : Ic.view, color: t.isTable ? C.link : C.number),
                      Expanded(
                        child: Text(t.label, maxLines: 2, overflow: TextOverflow.ellipsis, style: mono.copyWith(fontSize: 15)),
                      ),
                      const SizedBox(width: 8),
                      Text(t.rowsLabel, style: dim14),
                      const SizedBox(width: 6),
                      AppIcon(Ic.chevron, on: on, size: 20),
                    ],
                  ),
                ),
              ),
            ),
            Pour(
              child: !on
                  ? null
                  : Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final c in t.columns)
                            Padding(
                              padding: const EdgeInsets.only(left: 6),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(minHeight: 32),
                                child: Row(
                                  children: [
                                    Letter(
                                      c.pk
                                          ? 'primary'
                                          : c.ref != null
                                          ? 'link'
                                          : 'column',
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(child: Text(c.name, style: mono)),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        '${c.type}${c.pk
                                            ? ', key'
                                            : c.ref != null
                                            ? ', to ${c.ref}'
                                            : ''}',
                                        textAlign: TextAlign.right,
                                        style: dim14,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          const SizedBox(height: 10),
                          Btn(t.isTable ? 'Edit columns and indexes' : 'Columns', () => openTable(context, app, t, structure: true), height: 46, icon: Ic.edit),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(child: Btn.main(t.isTable ? 'View and edit rows' : 'View rows', () => openTable(context, app, t), height: 46, size: 15, padding: 6)),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Btn(
                                  'Write a query',
                                  () => app.openTab(t.label, 'SELECT ${t.columns.map((c) => ident(c.name)).join(',\n       ')}\nFROM ${t.sql}\nLIMIT 100;'),
                                  height: 46,
                                  padding: 6,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class SavedPage extends StatefulWidget {
  const SavedPage(this.app, {super.key});
  final AppState app;
  @override
  State<SavedPage> createState() => _SavedPageState();
}

class _SavedPageState extends State<SavedPage> {
  int lib = 0;

  static String _when(DateTime t) {
    final now = DateTime.now(), day = DateTime(t.year, t.month, t.day), days = DateTime(now.year, now.month, now.day).difference(day).inHours / 24;
    String two(int n) => '$n'.padLeft(2, '0');
    final time = '${two(t.hour)}:${two(t.minute)}';
    return days.round() == 0
        ? 'Today $time'
        : days.round() == 1
        ? 'Yesterday $time'
        : '${t.year}-${two(t.month)}-${two(t.day)} $time';
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app, s = app.store;
    final items = switch (lib) {
      0 => [for (final q in s.saved) (q.title, q.sql, true, q.title)],
      1 => [for (final (t, q) in snippets) (t, q, true, t)],
      _ => [for (final h in s.history) ('${_when(h.at)}, ${h.ok ? '${digits(h.ms)} ms' : 'error'}', h.sql, h.ok, 'From history')],
    };
    return Column(
      children: [
        Padding(padding: const EdgeInsets.fromLTRB(12, 10, 12, 8), child: Segments(const ['Saved', 'Snippets', 'History'], lib, (i) => setState(() => lib = i), expand: true)),
        Expanded(
          child: Tide(
            lib,
            child: items.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Text(
                        lib == 0 ? 'Nothing saved yet. Open Tools in the query console and choose Save this query.' : 'Queries you run appear here.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: C.dim),
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: EdgeInsets.fromLTRB(12, 0, 12, 12 + MediaQuery.paddingOf(context).bottom),
                    itemCount: items.length,
                    itemBuilder: (context, i) {
                      final (title, sql, ok, tab) = items[i];
                      return CardRow(
                        onTap: () => app.openTab(tab, sql),
                        child: Row(
                          children: [
                            IconTile(const [Ic.saved, Ic.query, Ic.history][lib], color: ok ? null : C.error),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(title, style: bold.copyWith(color: ok ? C.text : C.error)),
                                  const SizedBox(height: 3),
                                  Text(
                                    flat(sql),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: mono.copyWith(fontSize: 13, color: C.dim),
                                  ),
                                ],
                              ),
                            ),
                            if (lib == 0)
                              LinkBtn('Delete', () {
                                final gone = s.saved.removeAt(i);
                                s.save();
                                app.say('Deleted ${gone.title}');
                              }, color: C.error),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }
}

class ServersPage extends StatelessWidget {
  const ServersPage(this.app, {super.key});
  final AppState app;

  @override
  Widget build(BuildContext context) => ListView(
    padding: EdgeInsets.fromLTRB(12, 10, 12, 12 + MediaQuery.paddingOf(context).bottom),
    children: [
      if (app.connectError != null) ErrorLine(app.connectError),
      if (app.connecting)
        Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: Text('Connecting…', style: TextStyle(color: C.dim)),
        ),
      if (app.store.servers.isEmpty)
        Padding(
          padding: EdgeInsets.fromLTRB(4, 40, 4, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Add your first server', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600)),
              SizedBox(height: 6),
              Text('Paste a postgresql:// link or type the address. The phone connects to it directly.', style: TextStyle(color: C.dim)),
            ],
          ),
        ),
      for (final s in app.store.servers) _server(context, s),
      Btn.soft('Add server', () => openServer(context, app, null), height: 52, icon: Ic.add),
    ],
  );

  Widget _server(BuildContext context, Server s) {
    final on = app.server?.id == s.id;
    Widget link(Ic icon, String label, VoidCallback go, {bool last = false}) => InkWell(
      onTap: go,
      child: Container(
        constraints: const BoxConstraints(minHeight: 50),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          border: last ? null : Border(bottom: BorderSide(color: C.line2)),
        ),
        child: Row(
          children: [
            IconTile(icon, color: last ? C.error : null),
            Expanded(
              child: Text(label, style: const TextStyle(fontWeight: FontWeight.w500)),
            ),
            if (!last) const AppIcon(Ic.chevron, size: 18),
          ],
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Frost(
        radius: 22,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Material(
              color: envColor(s.env),
              child: InkWell(
                onTap: app.connecting ? null : () => on ? app.update(() => app.nav = Nav.query) : connectTo(context, app, s),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 6, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.name,
                              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: Colors.white),
                            ),
                            Text(
                              '${s.env.label}, ${s.host}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 14, color: Colors.white),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        on ? 'Connected' : 'Connect',
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white),
                      ),
                      IconBtn(
                        tooltip: 'Change ${s.name}',
                        onPressed: () => openServer(context, app, s),
                        icon: const AppIcon(Ic.more, color: Colors.white),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (on)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    link(Ic.servers, 'Database: ${app.server!.database}', () => openDatabases(context, app)),
                    link(Ic.pulse, 'Sessions', () => _push(context, 'Sessions', SessionsList(app))),
                    link(Ic.users, 'Users and access', () => _push(context, 'Users and access', RolesList(app))),
                    link(Ic.power, 'Disconnect', () => app.pending ? app.say('Commit or undo your changes first') : app.disconnect(), last: true),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _push(BuildContext context, String title, Widget body) {
    final s = app.server!;
    Navigator.of(context).push(
      liquidRoute<void>(
        (context) => ListenableBuilder(
          listenable: app,
          builder: (context, _) => Scaffold(
            body: Aurora(
              child: Stack(
                children: [
                  Column(
                    children: [
                      TopBar(
                        title: title,
                        line: '${s.name}, ${s.env.label.toLowerCase()}',
                        env: s.env,
                        canEdit: app.canEdit,
                        onLock: app.canEdit ? app.lock : app.unlock,
                        onBack: () => Navigator.pop(context),
                      ),
                      Expanded(child: body),
                    ],
                  ),
                  NoteBar(app.note),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

void openDatabases(BuildContext context, AppState app) => openSheet<void>(
  context,
  'Database',
  (context, _) => [
    for (final d in app.databases)
      ListRow(
        onTap: () {
          Navigator.pop(context);
          if (d != app.server!.database) connectTo(app.navigator.currentContext!, app, app.server!.withDatabase(d));
        },
        child: Row(
          children: [
            const IconTile(Ic.servers),
            Expanded(child: Text(d, style: mono.copyWith(fontSize: 15))),
            if (d == app.server!.database) Text('Open', style: dim14),
          ],
        ),
      ),
  ],
);

void openServer(BuildContext context, AppState app, Server? old) {
  final name = TextEditingController(text: old?.name), host = TextEditingController(text: old?.host), port = TextEditingController(text: '${old?.port ?? 5432}');
  final user = TextEditingController(text: old?.user), db = TextEditingController(text: old?.database), pw = TextEditingController();
  var env = old?.env ?? Env.production, ssl = old?.ssl ?? SslMode.prefer, keep = true, busy = false;
  var removing = false;
  String? error, good;

  Server? read(StateSetter set) {
    final p = int.tryParse(port.text.trim());
    final bad = host.text.trim().isEmpty
        ? 'Enter the server address.'
        : p == null || p < 1 || p > 65535
        ? 'The port is a number from 1 to 65535.'
        : user.text.trim().isEmpty
        ? 'Enter the user name.'
        : null;
    if (bad != null) {
      set(() => error = bad);
      return null;
    }
    final d = db.text.trim().isEmpty ? user.text.trim() : db.text.trim();
    return Server(id: old?.id ?? newId(), name: name.text.trim().isEmpty ? d : name.text.trim(), env: env, host: host.text.trim(), port: p!, user: user.text.trim(), database: d, ssl: ssl);
  }

  // An empty password field on an existing server means "as before".
  Future<String?> password() async => pw.text.isNotEmpty
      ? pw.text
      : old == null
      ? null
      : await app.store.password(old);

  openSheet<void>(
    context,
    old == null ? 'Add server' : 'Server',
    (context, set) => [
      if (old == null) ...[
        Field(
          'Paste a link (optional)',
          hint: 'postgresql://user@host/database',
          onChanged: (v) {
            final l = parseLink(v);
            if (l == null) return;
            set(() {
              host.text = l.host;
              port.text = '${l.port}';
              user.text = l.user;
              db.text = l.database;
              if (l.password != null) pw.text = l.password!;
              ssl = l.ssl;
              if (name.text.isEmpty) name.text = l.database;
              error = null;
            });
          },
        ),
        const SizedBox(height: 14),
      ],
      Field('Name', controller: name, hint: 'Shown at the top', code: false),
      const Heading('Kind'),
      Wrap(spacing: 6, runSpacing: 6, children: [for (final e in Env.values) Choice(e.label, e == env, () => set(() => env = e))]),
      const SizedBox(height: 6),
      Text(env == Env.production ? 'Opens read only. Every change asks for the database name.' : 'Opens ready to edit. Risky changes still ask first.', style: dim14),
      const SizedBox(height: 14),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 3, child: Field('Address', controller: host)),
          const SizedBox(width: 8),
          Expanded(child: Field('Port', controller: port, number: true)),
        ],
      ),
      const SizedBox(height: 14),
      Field('Database', controller: db),
      const SizedBox(height: 14),
      Field('User', controller: user),
      const SizedBox(height: 14),
      Field('Password', controller: pw, secret: true, hint: old == null ? null : 'Unchanged'),
      Tick('Remember the password on this phone', keep, (v) => set(() => keep = v)),
      const Heading('Encryption'),
      Wrap(spacing: 6, runSpacing: 6, children: [for (final m in SslMode.values) Choice(m.label, m == ssl, () => set(() => ssl = m))]),
      if (old != null)
        Align(
          alignment: Alignment.centerLeft,
          child: LinkBtn(removing ? 'Tap again to remove this server from the phone' : 'Remove server', () async {
            if (!removing) return set(() => removing = true);
            if (app.server?.id == old.id) {
              if (app.pending) return set(() => error = 'Commit or undo your changes first.');
              await app.disconnect();
            }
            await app.store.removeServer(old);
            if (context.mounted) Navigator.pop(context);
            app.say('Removed ${old.name}');
          }, color: C.error),
        ),
    ],
    foot: (context, set) => [
      ErrorLine(error),
      if (good != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(good!, style: TextStyle(fontSize: 14, color: C.green)),
        ),
      Row(
        children: [
          Btn(
            busy ? 'Testing…' : 'Test',
            busy
                ? null
                : () async {
                    final s = read(set);
                    if (s == null) return;
                    set(() {
                      busy = true;
                      error = good = null;
                    });
                    try {
                      final c = await PgConnection.connect(s.config(await password()));
                      final v = c.parameters['server_version'] ?? '';
                      good = 'Connected to PostgreSQL ${v.split(' ').first}, ${c.encrypted ? 'encrypted' : 'not encrypted'}.';
                      await c.close();
                    } catch (e) {
                      error = '$e';
                    }
                    busy = false;
                    if (context.mounted) set(() {});
                  },
            height: 52,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Btn.main('Save', () async {
              final s = read(set);
              if (s == null) return;
              if (app.server?.id == s.id && app.pending) return set(() => error = 'Commit or undo your changes first.');
              try {
                await app.store.putServer(s, keep ? await password() : null);
              } catch (e) {
                return set(() => error = 'Saving did not work: $e');
              }
              if (app.server?.id == s.id) await app.disconnect();
              if (context.mounted) Navigator.pop(context);
              app.update();
            }),
          ),
        ],
      ),
    ],
  );
}

/// Loads a list, with a retry on failure and pull to refresh.
class _Loaded<T> extends StatefulWidget {
  const _Loaded(this.load, this.item, this.empty);
  final Future<List<T>> Function() load;
  final Widget Function(BuildContext, T, VoidCallback reload) item;
  final String empty;
  @override
  State<_Loaded<T>> createState() => _LoadedState<T>();
}

class _LoadedState<T> extends State<_Loaded<T>> {
  List<T>? items;
  String? error;

  @override
  void initState() {
    super.initState();
    _go();
  }

  Future<void> _go() async {
    try {
      final x = await widget.load();
      if (mounted) {
        setState(() {
          items = x;
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                error!,
                textAlign: TextAlign.center,
                style: TextStyle(color: C.error),
              ),
            ),
            LinkBtn('Try again', _go),
          ],
        ),
      );
    }
    if (items == null) {
      return Center(
        child: Text('Loading…', style: TextStyle(color: C.dim)),
      );
    }
    return RefreshIndicator(
      onRefresh: _go,
      child: ListView(
        padding: EdgeInsets.fromLTRB(12, 6, 12, 20 + MediaQuery.paddingOf(context).bottom),
        children: [
          if (items!.isEmpty)
            Padding(
              padding: const EdgeInsets.all(28),
              child: Text(
                widget.empty,
                textAlign: TextAlign.center,
                style: TextStyle(color: C.dim),
              ),
            ),
          for (final x in items!) widget.item(context, x, _go),
        ],
      ),
    );
  }
}

class SessionsList extends StatelessWidget {
  const SessionsList(this.app, {super.key});
  final AppState app;

  static String _ago(int s) => s < 60
      ? '$s s'
      : s < 3600
      ? '${s ~/ 60} min'
      : '${s ~/ 3600} h';

  @override
  Widget build(BuildContext context) => _Loaded<SessionInfo>(
    () => app.meta(loadSessions),
    (context, s, reload) => CardRow(
      onTap: () => _open(context, s, reload),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('${s.user}${s.database.isEmpty ? '' : ' on ${s.database}'}', style: bold)),
              Text(
                '${s.state.isEmpty ? 'hidden' : s.state}, ${_ago(s.seconds)}',
                style: dim14.copyWith(
                  color: s.waiting
                      ? C.error
                      : s.state.startsWith('idle in')
                      ? C.amber
                      : C.dim,
                ),
              ),
            ],
          ),
          if (s.waiting) Text('Waiting for a lock', style: TextStyle(fontSize: 14, color: C.error)),
          if (s.app.isNotEmpty) Text(s.app, style: dim14),
          if (s.query.isNotEmpty)
            Text(
              flat(s.query),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: mono.copyWith(fontSize: 13, color: C.dim),
            ),
        ],
      ),
    ),
    'No other sessions.',
  );

  void _open(BuildContext context, SessionInfo s, VoidCallback reload) {
    var sure = false;
    Future<void> stop(BuildContext context, bool all) async {
      Navigator.pop(context);
      try {
        final ok = await app.meta((c) => stopSession(c, s.pid, disconnect: all));
        app.say(
          !ok
              ? 'That session had already ended'
              : all
              ? 'Disconnected ${s.user}'
              : 'Asked the query to stop',
        );
      } catch (e) {
        app.say('$e');
      }
      reload();
    }

    openSheet<void>(
      context,
      'Session ${s.pid}',
      (_, _) => [
        Text('${s.user}, ${s.state}', style: dim14),
        const SizedBox(height: 10),
        CodeBox(s.query.isEmpty ? 'No query' : s.query),
        if (!s.canStop)
          Padding(
            padding: EdgeInsets.only(top: 10),
            child: Text('Your login may not stop this session.', style: dim14),
          ),
      ],
      foot: (context, set) => [
        if (!app.canEdit)
          Btn.main('Turn on editing', () {
            app.unlock();
            set(() {});
          })
        else
          Row(
            children: [
              Expanded(child: Btn('Stop query', s.canStop && s.state == 'active' ? () => stop(context, false) : null, height: 52)),
              const SizedBox(width: 8),
              Expanded(child: Btn.danger(sure ? 'Tap again to disconnect' : 'Disconnect', s.canStop ? () => sure ? stop(context, true) : set(() => sure = true) : null, height: 52)),
            ],
          ),
      ],
    );
  }
}

class RolesList extends StatelessWidget {
  const RolesList(this.app, {super.key});
  final AppState app;
  @override
  Widget build(BuildContext context) => _Loaded<RoleInfo>(
    () => app.meta(loadRoles),
    (context, r, _) => CardRow(
      minHeight: 60,
      child: Row(
        children: [
          const IconTile(Ic.users),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(r.name, style: bold),
                Text(r.detail, style: dim14),
              ],
            ),
          ),
        ],
      ),
    ),
    'No users.',
  );
}
