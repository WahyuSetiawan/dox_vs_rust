# Dox (Dart) vs Rust — Postgres query benchmark

Generated: 2026-12-09T12:44:49+07:00  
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
| read_by_id | 300.02 | 300.03 | 1.00x | 0.25 ms | 0.26 ms | 1.04x | 0.40 ms | 0.38 ms | 0.65 ms | 0.55 ms | 0% / 0% |
| list | 150.03 | 149.99 | 1.00x | 0.76 ms | 0.75 ms | 0.98x | 1.15 ms | 1.23 ms | 1.47 ms | 1.99 ms | 0% / 0% |
| search | 80.02 | 80.00 | 1.00x | 2.87 ms | 3.48 ms | 1.22x | 5.30 ms | 5.39 ms | 20.29 ms | 20.01 ms | 0% / 0% |
| detail | 120.03 | 120.03 | 1.00x | 0.43 ms | 0.48 ms | 1.10x | 0.55 ms | 0.65 ms | 0.67 ms | 0.83 ms | 0% / 0% |
| by_category | 120.03 | 120.03 | 1.00x | 0.54 ms | 0.48 ms | 0.90x | 0.68 ms | 0.74 ms | 0.81 ms | 0.89 ms | 0% / 0% |
| aggregate | 10.02 | 10.02 | 1.00x | 26.07 ms | 26.02 ms | 1.00x | 27.58 ms | 50.38 ms | 29.12 ms | 88.71 ms | 0% / 0% |
| write | 60.03 | 60.03 | 1.00x | 0.51 ms | 0.55 ms | 1.06x | 0.66 ms | 0.77 ms | 0.83 ms | 1.30 ms | 0% / 0% |
| mixed | 250.02 | 249.99 | 1.00x | 0.38 ms | 0.47 ms | 1.24x | 3.64 ms | 4.50 ms | 26.04 ms | 26.41 ms | 0% / 0% |
| stress | 3467.65 | 3423.83 | 0.99x | 25.41 ms | 6.42 ms | 0.25x | 53.97 ms | 190.77 ms | 129.21 ms | 278.49 ms | 0% / 0% |

## Database side (pg_stat_statements, per scenario run)

Mean execution time of the most-called statement in each run — this is
the time Postgres spent on the query itself, without HTTP/Dart/Rust overhead.

| scenario | Rust mean | Dox mean | mean dox/rust | Rust calls | Dox calls | statement (Rust) |
|---|---:|---:|---:|---:|---:|---|
| read_by_id | 0.02 ms | 0.01 ms | 0.78x | 9001 | 9001 | `SELECT id, category_id, title, slug, score, views, status FROM items WHE` |
| list | 0.38 ms | 0.39 ms | 1.04x | 4501 | 4500 | `SELECT id, category_id, title, slug, score, views, status FROM items ORD` |
| search | 3.09 ms | 3.60 ms | 1.16x | 2401 | 2400 | `SELECT id, category_id, title, slug, score, views, status FROM items WHE` |
| detail | 0.09 ms | 0.10 ms | 1.01x | 3601 | 3601 | `SELECT i.id, i.category_id, i.title, i.slug, i.score, i.views, i.status,` |
| by_category | 0.07 ms | 0.06 ms | 0.86x | 3601 | 3601 | `SELECT id, category_id, title, slug, score, views, status FROM items WHE` |
| aggregate | 25.61 ms | 30.01 ms | 1.17x | 301 | 301 | `SELECT i.category_id, c.name AS category, count(*) AS total, avg(i.score` |
| write | 0.11 ms | 0.10 ms | 0.94x | 1801 | 1801 | `INSERT INTO items (category_id, title, slug, body, score, status) VALUES` |
| mixed | 0.02 ms | 0.02 ms | 1.19x | 3055 | 3001 | `SELECT id, category_id, title, slug, score, views, status FROM items WHE` |
| stress | 0.01 ms | 0.01 ms | 1.00x | 83196 | 82005 | `SELECT id, category_id, title, slug, score, views, status FROM items WHE` |

## How to read the ratios

- **Latency ratio** below 1.00x means Dox was faster, above 1.00x means Rust was faster.
- Layer split: compare the HTTP table with the database table. If the DB means are
  close but the HTTP p50s differ, the gap is in the framework/runtime, not in Postgres.
- `rps` is the delivered rate of a constant-arrival-rate test. If `dropped` was
  non-zero (see the per-run JSON), raise `MAX_VUS` or lower the target rate.

