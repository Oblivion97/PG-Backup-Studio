import 'dart:io';

import 'package:pgbs_mobile/pg/wire.dart';

/// The test server, from the same PG* variables as the desktop tests.
final env = Platform.environment;
final String? skipLive = env['PGPASSWORD'] == null ? 'set PGHOST, PGPORT, PGUSER and PGPASSWORD' : null;
PgConfig live({String? db, String? password, SslMode ssl = SslMode.prefer, String? user, int? port}) => PgConfig(
  host: env['PGHOST'] ?? '127.0.0.1',
  port: port ?? int.parse(env['PGPORT'] ?? '5432'),
  user: user ?? env['PGUSER'] ?? 'postgres',
  password: password ?? env['PGPASSWORD'],
  database: db ?? 'postgres',
  ssl: ssl,
  timeout: const Duration(seconds: 5),
);

/// Makes a fresh database named pgbs_test_*, runs [body], and drops it.
Future<void> withDatabase(String name, List<String> setup, Future<void> Function(PgConfig) body) async {
  if (!RegExp(r'^pgbs_test_\w+$').hasMatch(name)) throw ArgumentError(name);
  final admin = await PgConnection.connect(live());
  try {
    await admin.run('DROP DATABASE IF EXISTS $name WITH (FORCE)');
    await admin.run('CREATE DATABASE $name TEMPLATE template0');
    final c = await PgConnection.connect(live(db: name));
    for (final s in setup) {
      await c.run(s);
    }
    await c.close();
    await body(live(db: name));
  } finally {
    await admin.run('DROP DATABASE IF EXISTS $name WITH (FORCE)');
    await admin.close();
  }
}
