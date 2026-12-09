-- Deterministic dataset shared by both servers.
-- 40 categories · 500 tags · 200 000 items · ~400 000 item_tags
\set ON_ERROR_STOP on
\timing on

INSERT INTO categories (name, slug)
SELECT 'Category ' || n, 'category-' || n
FROM generate_series(1, 40) AS n;

INSERT INTO tags (name)
SELECT 'tag-' || n
FROM generate_series(1, 500) AS n;

INSERT INTO items (category_id, title, slug, body, score, views, status, created_at)
SELECT
  1 + (n % 40)                                                     AS category_id,
  'item ' || n || ' ' ||
    (ARRAY['alpha','bravo','charlie','delta','echo','foxtrot','golf',
           'hotel','india','juliet','kilo','lima','mike','november',
           'oscar','papa','quebec','romeo','sierra','tango'])[1 + (n % 20)]
                                                                    AS title,
  'item-' || n                                                      AS slug,
  'body for item ' || n || ' ' || repeat('lorem ipsum dolor sit amet ', 6)
                                                                    AS body,
  (n * 37) % 1000                                                   AS score,
  (n * 7919) % 100000                                               AS views,
  CASE WHEN n % 17 = 0 THEN 'draft' ELSE 'published' END            AS status,
  now() - (n * interval '1 minute')                                 AS created_at
FROM generate_series(1, 200000) AS n;

INSERT INTO item_tags (item_id, tag_id)
SELECT n, 1 + (n % 500)
FROM generate_series(1, 200000) AS n
ON CONFLICT DO NOTHING;

INSERT INTO item_tags (item_id, tag_id)
SELECT n, 1 + ((n * 13 + 7) % 500)
FROM generate_series(1, 200000) AS n
ON CONFLICT DO NOTHING;

VACUUM ANALYZE categories;
VACUUM ANALYZE items;
VACUUM ANALYZE tags;
VACUUM ANALYZE item_tags;

SELECT
  (SELECT count(*) FROM categories) AS categories,
  (SELECT count(*) FROM tags)       AS tags,
  (SELECT count(*) FROM items)      AS items,
  (SELECT count(*) FROM item_tags)  AS item_tags;
