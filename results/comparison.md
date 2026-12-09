# Dox (Dart) vs Rust — Postgres query benchmark

Generated: 2026-12-09T13:01:20+07:00  
Host: 16 vCPU · Linux 6.18.56  
Workers/isolates: 4 · pool: 16 connections per server  
Scenario duration: 30s per endpoint  

Toolchain: Dart SDK version: 3.14.1 (stable) (Mon Nov 30 19:11:24 2026 +0000) on "linux_x64" · rustc 1.99.1 (58cf8f9c3 2026-10-13) (built from a source tarball) · psql (PostgreSQL) 16.16

Both servers: same schema, same 200 000 rows, same SQL, same pool size,
same worker count, one server running at a time. Dox is AOT-compiled
(`dart build cli`), Rust is `cargo build --release`.

## HTTP end-to-end (k6, constant arrival rate)

| scenario | Rust rps | Dox rps | rps dox/rust | Rust p50 | Dox p50 | p50 dox/rust | Rust p95 | Dox p95 | Rust p99 | Dox p99 | fail r/d |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| read_by_id | 300.02 | 300.03 | 1.00x | 0.26 ms | 0.27 ms | 1.06x | 1.16 ms | 1.27 ms | 2.48 ms | 2.58 ms | 0% / 0% |
| list | 150.02 | 150.02 | 1.00x | 0.84 ms | 0.80 ms | 0.95x | 2.40 ms | 2.51 ms | 3.88 ms | 3.96 ms | 0% / 0% |
| search | 79.98 | 80.02 | 1.00x | 2.97 ms | 3.64 ms | 1.22x | 7.74 ms | 8.22 ms | 22.18 ms | 21.70 ms | 0% / 0% |
| detail | 120.02 | 120.03 | 1.00x | 0.48 ms | 0.47 ms | 0.99x | 1.48 ms | 1.43 ms | 2.80 ms | 2.92 ms | 0% / 0% |
| by_category | 120.03 | 120.03 | 1.00x | 0.57 ms | 0.53 ms | 0.92x | 1.60 ms | 1.79 ms | 3.12 ms | 3.00 ms | 0% / 0% |
| aggregate | 10.02 | 10.00 | 1.00x | 26.35 ms | 27.40 ms | 1.04x | 33.17 ms | 34.54 ms | 37.02 ms | 36.53 ms | 0% / 0% |
| write | 60.00 | 60.00 | 1.00x | 0.57 ms | 0.62 ms | 1.09x | 1.18 ms | 1.73 ms | 2.88 ms | 2.80 ms | 0% / 0% |
| mixed | 250.02 | 250.00 | 1.00x | 0.43 ms | 0.43 ms | 1.00x | 4.06 ms | 4.88 ms | 26.96 ms | 27.34 ms | 0% / 0% |
| stress | 3427.77 | 2721.14 | 0.79x | 24.99 ms | 6.86 ms | 0.27x | 57.54 ms | 170.02 ms | 131.18 ms | 262.64 ms | 0% / 0% |

## Database side (pg_stat_statements, per scenario run)

Mean execution time of the most-called statement in each run — this is
the time Postgres spent on the query itself, without HTTP/Dart/Rust overhead.

| scenario | Rust mean | Dox mean | mean dox/rust | Rust calls | Dox calls | statement (Rust) |
|---|---:|---:|---:|---:|---:|---|
| read_by_id | 0.02 ms | 0.02 ms | 0.85x | 9001 | 9001 | `SELECT id, category_id, title, slug, score, views, status FROM items WHE` |
| list | 0.45 ms | 0.44 ms | 0.98x | 4501 | 4501 | `SELECT id, category_id, title, slug, score, views, status FROM items ORD` |
| search | 3.25 ms | 3.82 ms | 1.18x | 2401 | 2401 | `SELECT id, category_id, title, slug, score, views, status FROM items WHE` |
| detail | 0.11 ms | 0.10 ms | 0.91x | 3601 | 3601 | `SELECT i.id, i.category_id, i.title, i.slug, i.score, i.views, i.status,` |
| by_category | 0.08 ms | 0.07 ms | 0.89x | 3601 | 3601 | `SELECT id, category_id, title, slug, score, views, status FROM items WHE` |
| aggregate | 27.30 ms | 28.11 ms | 1.03x | 301 | 300 | `SELECT i.category_id, c.name AS category, count(*) AS total, avg(i.score` |
| write | 0.12 ms | 0.11 ms | 0.88x | 1800 | 1800 | `INSERT INTO items (category_id, title, slug, body, score, status) VALUES` |
| mixed | 0.02 ms | 0.02 ms | 1.00x | 2978 | 2935 | `SELECT id, category_id, title, slug, score, views, status FROM items WHE` |
| stress | 0.01 ms | 0.01 ms | 0.93x | 82131 | 65191 | `SELECT id, category_id, title, slug, score, views, status FROM items WHE` |

## How to read the ratios

- **Latency ratio** below 1.00x means Dox was faster, above 1.00x means Rust was faster.
- Layer split: compare the HTTP table with the database table. If the DB means are
  close but the HTTP p50s differ, the gap is in the framework/runtime, not in Postgres.
- `rps` is the delivered rate of a constant-arrival-rate test. If `dropped` was
  non-zero (see the per-run JSON), raise `MAX_VUS` or lower the target rate.

