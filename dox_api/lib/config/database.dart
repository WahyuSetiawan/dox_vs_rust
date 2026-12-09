import 'package:dox_orm/dox_orm.dart';
import 'package:dox_api/config/app.dart';
import 'package:dox_api/config/env.dart';

/// Print every SQL query only in development.
/// Printing each query costs time, so it is off in production (`APP_ENV=production`).
bool _debug = appConfig.isDevelopment;

DatabaseConfig databaseConfig = DatabaseConfig(
  /// `DATABASE_URL` wins over the DB_* keys when set.
  url: env.databaseUrl,
  connection: env.dbConnection,

  /// Only in development: warns about N+1 relation loads and big results.
  strict: OrmStrict(enabled: appConfig.isDevelopment),

  connections: <String, ConnectionConfig>{
    'postgres': ConnectionConfig(
      driver: Driver.postgres,
      host: env.dbHost,
      port: env.dbPort ?? 5432,
      user: env.dbUsername,
      password: env.dbPassword,
      database: env.dbName,
      extra: <String, dynamic>{
        /// All isolates of the process share one pool, so this is the limit
        /// for the whole process. Keep it equal to `DB_POOL` of rust-api.
        'maxConnectionCount': 16,
      },
      debug: _debug,
      printer: PrettyQueryPrinter(),
    ),
  },
);
