import 'package:dox_core/dox_core.dart';
import 'package:dox_orm/dox_orm.dart';

/// Raw-SQL handlers. Every statement is byte-identical to `rust-api/src/main.rs`
/// (Dox uses `@name` placeholders, Postgres normalizes both to `$1`).
class BenchController {
  // --- SQL ---------------------------------------------------------------

  static const String sqlPing = 'SELECT 1';

  static const String sqlItem =
      'SELECT id, category_id, title, slug, score, views, status '
      'FROM items WHERE id = @id';

  static const String sqlList =
      'SELECT id, category_id, title, slug, score, views, status '
      'FROM items ORDER BY id LIMIT @limit OFFSET @offset';

  static const String sqlSearch =
      "SELECT id, category_id, title, slug, score, views, status "
      "FROM items WHERE title ILIKE '%' || @q || '%' ORDER BY id LIMIT @limit";

  static const String sqlDetail =
      'SELECT i.id, i.category_id, i.title, i.slug, i.score, i.views, i.status, '
      'c.name AS category, '
      'COALESCE((SELECT array_agg(t.name ORDER BY t.name) '
      '          FROM item_tags it JOIN tags t ON t.id = it.tag_id '
      '          WHERE it.item_id = i.id), \'{}\') AS tags '
      'FROM items i JOIN categories c ON c.id = i.category_id '
      'WHERE i.id = @id';

  static const String sqlByCategory =
      'SELECT id, category_id, title, slug, score, views, status '
      'FROM items WHERE category_id = @category_id '
      'ORDER BY created_at DESC LIMIT @limit';

  static const String sqlAggregate =
      'SELECT i.category_id, c.name AS category, count(*) AS total, '
      'avg(i.score)::float8 AS avg_score, sum(i.views)::bigint AS total_views '
      'FROM items i JOIN categories c ON c.id = i.category_id '
      'GROUP BY i.category_id, c.name ORDER BY total DESC LIMIT 20';

  static const String sqlInsert =
      'INSERT INTO items (category_id, title, slug, body, score, status) '
      'VALUES (@category_id, @title, @slug, @body, @score, @status) '
      'RETURNING id';

  // --- Handlers ----------------------------------------------------------

  static Map<String, dynamic> health(DoxRequest req) {
    return <String, dynamic>{'ok': true};
  }

  static Future<Map<String, dynamic>> ping(DoxRequest req) async {
    await QueryBuilder.query(sqlPing);
    return <String, dynamic>{'ok': true};
  }

  static Future<dynamic> item(DoxRequest req, int id) async {
    final List<Map<String, dynamic>> rows = await QueryBuilder.query(
      sqlItem,
      substitutionValues: <String, dynamic>{'id': id},
    );
    return rows.isEmpty ? <String, dynamic>{} : rows.first;
  }

  static Future<dynamic> list(DoxRequest req) async {
    final int limit = _clamp(req.integer('limit', 20), 1, 200);
    final int offset = _max(req.integer('offset', 0), 0);
    return QueryBuilder.query(
      sqlList,
      substitutionValues: <String, dynamic>{'limit': limit, 'offset': offset},
    );
  }

  static Future<dynamic> search(DoxRequest req) async {
    final String q = (req.query['q'] ?? '').toString();
    final int limit = _clamp(req.integer('limit', 20), 1, 200);
    return QueryBuilder.query(
      sqlSearch,
      substitutionValues: <String, dynamic>{'q': q, 'limit': limit},
    );
  }

  static Future<dynamic> detail(DoxRequest req, int id) async {
    final List<Map<String, dynamic>> rows = await QueryBuilder.query(
      sqlDetail,
      substitutionValues: <String, dynamic>{'id': id},
    );
    return rows.isEmpty ? <String, dynamic>{} : rows.first;
  }

  static Future<dynamic> byCategory(DoxRequest req, int id) async {
    final int limit = _clamp(req.integer('limit', 50), 1, 200);
    return QueryBuilder.query(
      sqlByCategory,
      substitutionValues: <String, dynamic>{
        'category_id': id,
        'limit': limit,
      },
    );
  }

  static Future<dynamic> aggregate(DoxRequest req) {
    return QueryBuilder.query(sqlAggregate);
  }

  static Future<DoxResponse> create(DoxRequest req) async {
    final Map<String, dynamic> body = req.body;
    final List<Map<String, dynamic>> rows = await QueryBuilder.query(
      sqlInsert,
      substitutionValues: <String, dynamic>{
        'category_id': body['category_id'],
        'title': body['title'],
        'slug': body['slug'],
        'body': body['body'] ?? '',
        'score': body['score'] ?? 0,
        'status': body['status'] ?? 'published',
      },
    );
    return response(<String, dynamic>{'id': rows.first['id']})
        .statusCode(201);
  }

  // --- helpers -----------------------------------------------------------

  static int _clamp(int value, int low, int high) {
    if (value < low) return low;
    if (value > high) return high;
    return value;
  }

  static int _max(int value, int low) => value < low ? low : value;
}
