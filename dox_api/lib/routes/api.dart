import 'package:dox_core/dox_core.dart';
import 'package:dox_api/app/http/controllers/bench.controller.dart';

class ApiRouter extends Router {
  @override
  List<dynamic> get middleware => <dynamic>[];

  @override
  void register() {
    // Static routes before `{id}` so "search"/"aggregate" are not parsed as ids.
    Route.get('/health', BenchController.health);
    Route.get('/db/ping', BenchController.ping);
    Route.get('/items/aggregate', BenchController.aggregate);
    Route.get('/items/search', BenchController.search);
    Route.get('/items', BenchController.list);
    Route.post('/items', BenchController.create);
    Route.get('/items/by-category/{id}', BenchController.byCategory);
    Route.get('/items/{id}/detail', BenchController.detail);
    Route.get('/items/{id}', BenchController.item);
  }
}
