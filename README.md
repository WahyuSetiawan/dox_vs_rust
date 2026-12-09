# Dox (Dart) vs Rust — benchmark query Postgres

Perbandingan end-to-end **Dox (Dart)** dan **Rust (axum + sqlx)** di atas
Postgres yang sama, dengan SQL yang sama, diukur pakai **k6**. Semua toolchain
(Dart, Rust, Postgres, k6, jq) disediakan oleh `flake.nix`.

> **Jawaban singkat:** untuk *waktu query database*-nya sendiri hasilnya seri —
> Dox memakai driver Postgres yang juga ditulis dalam Rust (`tokio-postgres`).
> Yang berbeda adalah runtime di sekelilingnya: Rust/axum sedikit lebih cepat di
> p50 untuk sebagian query dan jauh lebih stabil di tail latency (p95/p99),
> sedangkan Dox sangat kompetitif (bahkan lebih tinggi throughput-nya di stress
> test) tetapi tail-nya lebih berat.

---

## 1. Apa yang dibandingkan

| | Dox | Rust |
|---|---|---|
| Bahasa aplikasi | Dart 3.14 (AOT, `dart build cli`) | Rust 1.99 (`cargo build --release`) |
| HTTP server | `dox_http_native` (Rust) | axum 0.8 / hyper |
| Driver Postgres | `dox_postgres_native` (Rust, `tokio-postgres`) | sqlx 0.8 (`tokio-postgres`) |
| Query | SQL mentah lewat `QueryBuilder.query()` | SQL mentah lewat `sqlx::query_as` |
| Pool | 16 koneksi (dipakai bersama semua isolate) | 16 koneksi (`DB_POOL`) |
| Worker | 4 isolate (`APP_TOTAL_ISOLATE`) | 4 tokio worker (`WORKERS`) |

Karena driver database Dox sendiri adalah Rust, benchmark ini pada praktiknya
membandingkan **Dart runtime + framework Dox** vs **Rust runtime + axum**,
bukan membandingkan driver Postgres Dart vs Rust.

Dokumentasi yang relevan:
- <https://dartondox.dev/latest/concepts/how-dox-works/>
- <https://dartondox.dev/latest/database/postgres-native/>

---

## 2. Struktur repo

```
.
├── flake.nix                  # dart, rust, postgresql_16, k6, jq, curl
├── db/
│   ├── schema.sql             # tabel + index (pg_trgm untuk search)
│   └── seed.sql               # 40 kategori, 500 tag, 200.000 item, 400.000 item_tags
├── rust-api/                  # axum + sqlx
│   └── src/main.rs
├── dox_api/                   # aplikasi Dox (Dart)
│   ├── bin/server.dart
│   ├── lib/routes/api.dart
│   └── lib/app/http/controllers/bench.controller.dart
├── k6/                        # 9 skenario load test
│   ├── common.js
│   ├── read_by_id.js  list.js  search.js  detail.js
│   ├── by_category.js aggregate.js write.js mixed.js stress.js
├── scripts/
│   ├── db.sh                  # init | start | seed | reset | status | stop
│   ├── bench.sh               # orkestrasi lengkap + sanity check + report
│   └── report.sh              # results/comparison.md
└── results/                   # output JSON + comparison.md (git-ignored)
```

---

## 3. Cara menjalankan

```bash
nix develop            # Dart, Rust, Postgres 16, k6, jq masuk PATH

scripts/db.sh init     # bikin cluster lokal di ./.pgdata (port 5433)
scripts/db.sh seed     # schema + 200k baris (sekali saja, ~20 detik)

scripts/bench.sh       # semua skenario, 30 detik/skenario, 2 server
```

`bench.sh` juga otomatis: menyalakan Postgres, seed kalau tabel kosong,
build Rust/Dox kalau binary belum ada, menyalin `.env` Dox kalau belum ada,
menjalankan sanity check JSON, lalu menulis `results/comparison.md`.

Contoh lain:

```bash
# satu skenario saja (hasil skenario lain tidak dihapus)
scripts/bench.sh search

# durasi/worker/pool lain
DURATION=60s WORKERS=8 DB_POOL=32 scripts/bench.sh

# stress ceiling dengan 256 VU
STRESS_VUS=256 scripts/bench.sh stress

# dua putaran dengan urutan server dibalik (mengurangi bias urutan)
PASSES=2 scripts/bench.sh
```

Output mentah:
- `results/<server>-<scenario>.json` — rps, p50/p90/p95/p99, fail, dropped
- `results/pg-<server>-<scenario>.json` — snapshot `pg_stat_statements`
- `results/comparison.md` — tabel gabungan

---

## 4. Endpoint & SQL

Kedua server mengekspos endpoint dan bentuk JSON yang identik. SQL di
`rust-api/src/main.rs` dan `dox_api/.../bench.controller.dart` sengaja
ditulis sama (Dox memakai placeholder `@name`, Rust `$1`).

| Endpoint | Query |
|---|---|
| `GET /health` | — |
| `GET /db/ping` | `SELECT 1` |
| `GET /items/{id}` | PK lookup |
| `GET /items?limit&offset` | `ORDER BY id LIMIT/OFFSET` |
| `GET /items/search?q&limit` | `title ILIKE '%q%'` (GIN trigram) |
| `GET /items/{id}/detail` | item + category + `array_agg(tags)` |
| `GET /items/by-category/{id}?limit` | `WHERE category_id ORDER BY created_at DESC` |
| `GET /items/aggregate` | `GROUP BY category` + count/avg/sum (200k baris) |
| `POST /items` | `INSERT ... RETURNING id` (201) |

---

## 5. Metodologi (kenapa adil)

- **Database & data sama**: satu cluster, satu schema, satu seed deterministik.
- **SQL sama**: hanya sintaks placeholder yang berbeda.
- **Pool sama**: 16 koneksi per proses.
- **Worker sama**: 4 isolate Dart / 4 tokio worker.
- **Satu server pada satu waktu**: Rust dan Dox tidak pernah jalan bersamaan,
  jadi tidak berebut CPU.
- **Dox AOT**, bukan `dart run` (JIT): `dart build cli -o build/server`.
- **Warmup** tiap server sebelum diukur (pool + page cache + JIT).
- **Constant-arrival-rate** untuk 8 skenario utama: target rps tetap, jadi
  yang dibandingkan adalah latency pada beban yang sama (bukan saling balap
  sampai salah satu tumbang).
- **`pg_stat_statements` di-reset sebelum tiap skenario**, lalu di-snapshot
  sesudahnya. Jadi ada dua lapis angka: HTTP end-to-end dan waktu eksekusi
  query murni di Postgres.
- **`synchronous_commit=off`** supaya latency tulis tidak didominasi fsync.
  Kedua server kena setting yang sama.

Yang **tidak** diuji: TLS, auth, cache aplikasi, query yang belum ter-index,
dan dataset yang tidak muat di RAM.

---

## 6. Hasil

Lingkungan: 16 vCPU, Linux 6.18.56, PostgreSQL 16.16, Dart 3.14.1, Rust 1.99.1.
4 worker/isolate, pool 16, 30 detik per skenario, data 200.000 baris.
Dijalankan 2026-12-09.

### 6.1 HTTP end-to-end (k6, constant arrival rate)

| scenario | Rust rps | Dox rps | Rust p50 | Dox p50 | p50 dox/rust | Rust p95 | Dox p95 | Rust p99 | Dox p99 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| read_by_id | 300.02 | 300.03 | 0.25 ms | 0.26 ms | 1.04x | 0.40 ms | 0.38 ms | 0.65 ms | 0.55 ms |
| list | 150.03 | 149.99 | 0.76 ms | 0.75 ms | 0.98x | 1.15 ms | 1.23 ms | 1.47 ms | 1.99 ms |
| search | 80.02 | 80.00 | 2.87 ms | 3.48 ms | **1.22x** | 5.30 ms | 5.39 ms | 20.29 ms | 20.01 ms |
| detail | 120.03 | 120.03 | 0.43 ms | 0.48 ms | **1.10x** | 0.55 ms | 0.65 ms | 0.67 ms | 0.83 ms |
| by_category | 120.03 | 120.03 | 0.54 ms | 0.48 ms | **0.90x** | 0.68 ms | 0.74 ms | 0.81 ms | 0.89 ms |
| aggregate | 10.02 | 10.02 | 26.07 ms | 26.02 ms | 1.00x | **27.58 ms** | **50.38 ms** | **29.12 ms** | **88.71 ms** |
| write | 60.03 | 60.03 | 0.51 ms | 0.55 ms | 1.06x | 0.66 ms | 0.77 ms | 0.83 ms | 1.30 ms |
| mixed | 250.02 | 249.99 | 0.38 ms | 0.47 ms | 1.24x | 3.64 ms | 4.50 ms | 26.04 ms | 26.41 ms |

Tidak ada request gagal dan tidak ada `dropped_iterations` di semua skenario.
Kolom `rps` sama karena memang target constant-rate; pembandingnya latency.

### 6.2 Sisi database (`pg_stat_statements`)

Rata-rata waktu eksekusi statement yang paling sering dipanggil per skenario —
ini waktu Postgres mengeksekusi query, tanpa overhead HTTP/Dart/Rust.

| scenario | Rust mean | Dox mean | dox/rust | statement |
|---|---:|---:|---:|---|
| read_by_id | 0.02 ms | 0.01 ms | 0.78x | PK lookup |
| list | 0.38 ms | 0.39 ms | 1.04x | list + offset |
| search | 3.09 ms | 3.60 ms | 1.16x | ILIKE trigram |
| detail | 0.09 ms | 0.10 ms | 1.01x | item + tags |
| by_category | 0.07 ms | 0.06 ms | 0.86x | by category |
| aggregate | 25.61 ms | 30.01 ms | 1.17x | GROUP BY 200k |
| write | 0.11 ms | 0.10 ms | 0.94x | INSERT |
| mixed | 0.02 ms | 0.02 ms | 1.19x | PK lookup |

Untuk query ringan, waktu DB praktis identik (0,01–0,1 ms). Pada query berat
(search & aggregate), angka Dox ~16–17% lebih tinggi **walaupun SQL-nya sama** —
kemungkinan besar karena isolate Dart + HTTP stack memakai lebih banyak CPU di
mesin yang sama, sehingga Postgres sedikit kehilangan jatah CPU.

### 6.3 Throughput ceiling (`stress`, ramping VUs, mixed workload)

| | Rust | Dox |
|---|---:|---:|
| throughput | 3.468 rps | 3.424 rps |
| p50 | 25.41 ms | **6.42 ms** |
| p95 | **53.97 ms** | 190.77 ms |
| p99 | **129.21 ms** | 278.49 ms |

Di titik jenuh, kapasitas keduanya sama (~3,4 ribu rps). Bentuk antreannya
berbeda: Dox memberi median jauh lebih rendah (batching di native server),
tetapi ekornya jauh lebih panjang. Angka ceiling ini bervariasi ±25% antar-run
(Rust pernah 2.601 rps di run pertama), jadi jangan dibaca sebagai angka presisi.

---

## 7. Kesimpulan

1. **Query database murni: seri.** Untuk lookup, list, detail, dan by-category,
   Postgres menghabiskan 0,01–0,4 ms di kedua server. Dox memakai driver Rust,
   jadi tidak ada perlambatan berarti dari sisi driver.
2. **p50 pada beban tetap: Rust menang tipis di query yang lebih “CPU-heavy”.**
   Search 2,87 vs 3,48 ms (Rust 22% lebih cepat), detail 10%, write 6%, mixed
   24%. Dox menang tipis di by-category (0,90x). Selisih absolutnya sub-milidetik
   sampai ~0,6 ms.
3. **Tail latency: Rust lebih prediktabel.** Aggregate p95 27,6 vs 50,4 ms dan
   p99 29,1 vs 88,7 ms. Di stress test, p99 Dox 278 ms vs Rust 129 ms.
4. **Throughput puncak: seri** (~3,4k rps), dengan karakter antrean berbeda.
5. **Kalau tujuannya “query DB secepat mungkin”**, keduanya sudah mentok di
   Postgres/index, bukan di framework. Kalau butuh **tail latency yang stabil
   dan konsumsi CPU efisien**, pilih Rust. Kalau butuh **produktivitas Dart**
   dengan performa yang sudah setara dan tail yang masih bisa diterima, Dox
   adalah pilihan yang sah — terutama karena bottleneck-nya bukan di driver.

---

## 8. Tuning & catatan

- `WORKERS` / `APP_TOTAL_ISOLATE` — jumlah worker. Default 4; coba 16 untuk
  melihat efek perebutan CPU dengan Postgres.
- `DB_POOL` — koneksi per server (default 16). Dox di-hardcode 16 di
  `dox_api/lib/config/database.dart`; samakan kalau mengubah `DB_POOL`.
- `DURATION`, `RATE` — durasi dan target rps per skenario.
- `PASSES=2` — jalankan urutan server bergantian untuk mengurangi bias urutan.
- `STRESS_VUS` — puncak VU untuk skenario stress.
- Port: Rust `18080`, Dox `18081` (bisa diubah lewat `RUST_PORT`/`DOX_PORT`).
- Postgres memakai cluster lokal `./.pgdata` di port 5433; tidak perlu Docker.
- `flake.nix` mem-pin nixpkgs ke commit tertentu (agar reproducible). Perbarui
  dengan `nix flake update` kalau perlu.
- Hasil di atas adalah **satu mesin, satu run**. Untuk keputusan produksi,
  ulangi dengan `PASSES=2`, worker/pool sesuai produksi, dan dataset yang
  representatif.

## 9. Troubleshooting

| Gejala | Penyebab / solusi |
|---|---|
| `k6 not found` | jalankan di dalam `nix develop` |
| `function pg_stat_statements_reset() does not exist` | `scripts/db.sh seed` (membuat extension) atau `psql "$DATABASE_URL" -c 'CREATE EXTENSION pg_stat_statements'` |
| `Address already in use` | port 18080/18081 dipakai proses lain; set `RUST_PORT`/`DOX_PORT` |
| Dox gagal start | pastikan `dox_api/.env` ada (bench.sh menyalin dari `.env.example`) |
| angka `dropped_iterations` > 0 | target rps terlalu tinggi; turunkan `RATE` atau naikkan `MAX_VUS` |
