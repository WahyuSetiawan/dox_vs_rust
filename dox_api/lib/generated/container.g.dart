// GENERATED CODE - DO NOT MODIFY BY HAND
// Made by dox_builder. Run `dart run build_runner build`.
// ignore_for_file: type=lint

import 'package:dox_core/dox_core.dart';
import 'package:dox_api/providers/orm_provider.dart' as i1;
import 'package:dox_api/routes/api.dart' as i2;

/// Puts every class of the app into the container: the
/// `@Inject()` classes, routers, providers, model binders and the
/// JSON writers of the `@Serialize()` classes.
/// Use it in `AppConfig(container: registerContainer)`.
void registerContainer(IocContainer c) {
  c.provider<i1.ORMProvider>((IocContainer c) => i1.ORMProvider());
  c.router<i2.ApiRouter>((IocContainer c) => i2.ApiRouter());
}
