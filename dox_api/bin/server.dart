import 'package:dox_core/dox_core.dart';
import 'package:dox_api/config/app.dart';

/// The benchmark server. No migrations: `db/schema.sql` + `db/seed.sql` are
/// owned by the shared Postgres setup so both servers see the same rows.
void main() async {
  Dox().initialize(appConfig);
  await Dox().startServer();
}
