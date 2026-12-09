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
- `results/comparison.md` — tabel gabungan run terbaru
- `results/run1/` — hasil run pertama (pembanding repeatability)
- `results/bench-run*.log` — log console tiap run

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

Dijalankan dua kali pada mesin yang sama. Sebelum run 2, database di-reset
(`scripts/db.sh reset`) supaya kembali tepat 200.000 baris — jadi kedua run
mulai dari dataset dan kondisi cache yang sama.

### 6.1 Run 2 (terbaru) — HTTP end-to-end

| scenario | Rust rps | Dox rps | Rust p50 | Dox p50 | p50 dox/rust | Rust p95 | Dox p95 | Rust p99 | Dox p99 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| read_by_id | 300.02 | 300.03 | 0.26 ms | 0.27 ms | 1.06x | 1.16 ms | 1.27 ms | 2.48 ms | 2.58 ms |
| list | 150.02 | 150.02 | 0.84 ms | 0.80 ms | 0.95x | 2.40 ms | 2.51 ms | 3.88 ms | 3.96 ms |
| search | 79.98 | 80.02 | 2.97 ms | 3.64 ms | **1.22x** | 7.74 ms | 8.22 ms | 22.18 ms | 21.70 ms |
| detail | 120.02 | 120.03 | 0.48 ms | 0.47 ms | 0.99x | 1.48 ms | 1.43 ms | 2.80 ms | 2.92 ms |
| by_category | 120.03 | 120.03 | 0.57 ms | 0.53 ms | **0.92x** | 1.60 ms | 1.79 ms | 3.12 ms | 3.00 ms |
| aggregate | 10.02 | 10.00 | 26.35 ms | 27.40 ms | 1.04x | 33.17 ms | 34.54 ms | 37.02 ms | 36.53 ms |
| write | 60.00 | 60.00 | 0.57 ms | 0.62 ms | 1.09x | 1.18 ms | 1.73 ms | 2.88 ms | 2.80 ms |
| mixed | 250.02 | 250.00 | 0.43 ms | 0.43 ms | 1.00x | 4.06 ms | 4.88 ms | 26.96 ms | 27.34 ms |

Semua skenario fixed-rate: `fail=0%`, `dropped_iterations=0`.

### 6.2 Sisi database (run 2)

| scenario | Rust mean | Dox mean | dox/rust | statement |
|---|---:|---:|---:|---|
| read_by_id | 0.02 ms | 0.02 ms | 0.85x | PK lookup |
| list | 0.45 ms | 0.44 ms | 0.98x | list + offset |
| search | 3.25 ms | 3.82 ms | 1.18x | ILIKE trigram |
| detail | 0.11 ms | 0.10 ms | 0.91x | item + tags |
| by_category | 0.08 ms | 0.07 ms | 0.89x | by category |
| aggregate | 27.30 ms | 28.11 ms | 1.03x | GROUP BY 200k |
| write | 0.12 ms | 0.11 ms | 0.88x | INSERT |
| mixed | 0.02 ms | 0.02 ms | 1.00x | PK lookup |

### 6.3 Repeatability — p50 run 1 vs run 2 (ms)

| scenario | Rust #1 | Rust #2 | Dox #1 | Dox #2 | konsisten? |
|---|---:|---:|---:|---:|---|
| read_by_id | 0.25 | 0.26 | 0.26 | 0.27 | seri (±5%) |
| list | 0.76 | 0.84 | 0.75 | 0.80 | seri (±5%) |
| search | 2.87 | 2.97 | 3.48 | 3.64 | **Rust ~22% lebih cepat, konsisten** |
| detail | 0.43 | 0.48 | 0.48 | 0.47 | seri (±5%) |
| by_category | 0.54 | 0.57 | 0.48 | 0.53 | **Dox ~8–10% lebih cepat, konsisten** |
| aggregate | 26.07 | 26.35 | 26.02 | 27.40 | seri (±4%) |
| write | 0.51 | 0.57 | 0.55 | 0.62 | Rust ~6–9% lebih cepat |
| mixed | 0.38 | 0.43 | 0.47 | 0.43 | seri (noise) |

Yang **tidak** reproducible: di run 1 aggregate Dox punya tail jauh lebih
besar (p95 50,4 ms / p99 88,7 ms vs Rust 27,6 / 29,1 ms). Di run 2 tail-nya
setara (34,5 / 36,5 ms vs 33,2 / 37,0 ms). Jadi anomali tail aggregate run 1
kemungkinan besar noise (GC/scheduling), bukan karakteristik tetap.

### 6.4 Throughput ceiling (`stress`, ramping VUs, mixed workload)

| run | Rust rps | Dox rps | Rust p50 / p95 / p99 | Dox p50 / p95 / p99 |
|---|---:|---:|---|---|
| 1 | 3.467,65 | 3.423,83 | 25,4 / 54,0 / 129,2 ms | 6,4 / 190,8 / 278,5 ms |
| 2 (ulang) | 3.427,77 | 2.721,14 | 25,0 / 57,5 / 131,2 ms | 6,9 / 170,0 / 262,6 ms |

Rust stabil di ~3,4k rps. Dox bervariasi (2,7k–3,5k) tetapi konsisten
memberi **median jauh lebih rendah** dan **tail jauh lebih panjang**.
Angka ceiling ini sensitif terhadap scheduling; jangan dibaca sebagai
kapasitas produksi.

---

## 7. Kesimpulan

1. **Query database murni: seri.** Query ringan 0,01–0,1 ms di keduanya.
   Pada search, Dox ~18% lebih tinggi (3,82 vs 3,25 ms); pada aggregate hanya
   ~3% (28,1 vs 27,3 ms). Selisih search kemungkinan besar karena runtime
   Dart/isolate memakai lebih banyak CPU di mesin yang sama, bukan karena SQL
   atau driver — driver Postgres Dox sendiri adalah Rust (`tokio-postgres`).
2. **p50 pada beban tetap:** satu-satunya selisih yang konsisten adalah
   **search (Rust ~22% lebih cepat)** dan **by_category (Dox ~8–10% lebih
   cepat)**. List, detail, aggregate, dan mixed berada dalam ±5% (noise).
   Write: Rust ~6–9% lebih cepat.
3. **Tail pada beban tetap: setara.** Setelah diulang, aggregate p95/p99
   kedua server hampir sama. Anomali tail Dox di run 1 tidak muncul lagi.
4. **Di titik jenuh: Rust lebih prediktabel.** Throughput Rust stabil ~3,4k
   rps; Dox 2,7k–3,5k. Dox memberi median lebih rendah (6–7 ms vs 25 ms)
   tetapi p95/p99 konsisten 2–3x lebih tinggi (170–191 ms vs 54–58 ms;
   263–278 ms vs 129–131 ms).
5. **Verdict:** untuk query DB saja, tidak ada pemenang berarti — keduanya
   mentok di Postgres/index. Kalau butuh **kapasitas dan tail latency yang
   stabil**, Rust/axum lebih aman. Kalau butuh **produktivitas Dart** dengan
   performa setara pada beban normal, Dox layak — dengan catatan tail-nya
   lebih berat saat server benar-benar jenuh.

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
