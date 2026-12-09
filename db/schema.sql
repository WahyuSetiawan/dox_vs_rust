-- Shared schema for both servers (Dox/Dart and Rust/axum).
-- Keep this file in sync with db/seed.sql.
\set ON_ERROR_STOP on

DROP TABLE IF EXISTS item_tags CASCADE;
DROP TABLE IF EXISTS items CASCADE;
DROP TABLE IF EXISTS tags CASCADE;
DROP TABLE IF EXISTS categories CASCADE;

CREATE TABLE categories (
  id    serial PRIMARY KEY,
  name  text   NOT NULL,
  slug  text   NOT NULL UNIQUE
);

CREATE TABLE items (
  id          bigserial PRIMARY KEY,
  category_id integer     NOT NULL REFERENCES categories (id),
  title       text        NOT NULL,
  slug        text        NOT NULL,
  body        text        NOT NULL,
  score       integer     NOT NULL DEFAULT 0,
  views       integer     NOT NULL DEFAULT 0,
  status      text        NOT NULL DEFAULT 'published',
  created_at  timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE tags (
  id    serial PRIMARY KEY,
  name  text   NOT NULL UNIQUE
);

CREATE TABLE item_tags (
  item_id bigint  NOT NULL REFERENCES items (id) ON DELETE CASCADE,
  tag_id  integer NOT NULL REFERENCES tags (id) ON DELETE CASCADE,
  PRIMARY KEY (item_id, tag_id)
);

-- Primary-key lookups use items_pkey.
-- Listing / by-category / aggregate support indexes:
CREATE INDEX idx_items_category_created ON items (category_id, created_at DESC);
CREATE INDEX idx_items_status_created   ON items (status, created_at DESC);

-- Trigram index for ILIKE '%term%' search (same query on both servers).
CREATE EXTENSION IF NOT EXISTS pg_trgm;
CREATE INDEX idx_items_title_trgm ON items USING gin (title gin_trgm_ops);

-- item_tags(item_id) is covered by the primary key (item_id, tag_id).

VACUUM ANALYZE categories;
VACUUM ANALYZE items;
VACUUM ANALYZE tags;
VACUUM ANALYZE item_tags;
