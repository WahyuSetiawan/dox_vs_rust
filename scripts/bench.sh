#!/usr/bin/env bash
# Run the whole benchmark: Postgres -> Rust/axum suite -> Dox/Dart suite -> report.
#
#   nix develop
#   scripts/bench.sh                       # all scenarios, 30s each, 4 workers
#   DURATION=60s WORKERS=8 scripts/bench.sh
#   scripts/bench.sh read_by_id write      # selected scenarios only
#   PASSES=2 scripts/bench.sh              # alternate the run order, compare again
#
# Only one server runs at a time so the two never compete for CPU.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

export DATABASE_URL="${DATABASE_URL:-postgres://bench:bench@127.0.0.1:5433/doxbench}"
WORKERS="${WORKERS:-4}"
DB_POOL="${DB_POOL:-16}"
DURATION="${DURATION:-30s}"
PASSES="${PASSES:-1}"
RUST_PORT="${RUST_PORT:-18080}"
DOX_PORT="${DOX_PORT:-18081}"
RESULTS_DIR="$ROOT/results"

SCENARIOS=("$@")
if [ ${#SCENARIOS[@]} -eq 0 ]; then
  SCENARIOS=(read_by_id list search detail by_category aggregate write mixed stress)
fi

mkdir -p "$RESULTS_DIR"
for _s in "${SCENARIOS[@]}"; do
  rm -f "$RESULTS_DIR"/*-"$_s".json "$RESULTS_DIR"/pg-*-"$_s".json
done

command -v k6 >/dev/null || { echo "k6 not found — run inside 'nix develop'" >&2; exit 1; }
command -v psql >/dev/null || { echo "psql not found — run inside 'nix develop'" >&2; exit 1; }

# --- dox env (ignored by git) ------------------------------------------------
if [ ! -f dox_api/.env ]; then
  cp dox_api/.env.example dox_api/.env
fi

# --- database ---------------------------------------------------------------
scripts/db.sh init >/dev/null

ITEMS="$(psql "$DATABASE_URL" -At -c 'select count(*) from items' | tr -d '[:space:]')"
if [ "${ITEMS:-0}" -lt 200000 ]; then
  echo ">> seeding the 200k-row dataset (first run only)"
  scripts/db.sh seed >/dev/null
fi

# --- build ------------------------------------------------------------------
if [ ! -x rust-api/target/release/rust-api ]; then
  echo ">> cargo build --release"
  cargo build --release --manifest-path rust-api/Cargo.toml
fi
if [ ! -x dox_api/build/server/bundle/bin/server ]; then
  echo ">> dart build cli (AOT dox server)"
  (cd dox_api && dart build cli -o build/server)
fi

# --- helpers ----------------------------------------------------------------
base_url() {
  case "$1" in
    rust) echo "http://127.0.0.1:$RUST_PORT" ;;
    dox)  echo "http://127.0.0.1:$DOX_PORT" ;;
  esac
}

start_server() {
  local name="$1"
  case "$name" in
    rust)
      WORKERS="$WORKERS" DB_POOL="$DB_POOL" BIND="127.0.0.1:$RUST_PORT" \
        DATABASE_URL="$DATABASE_URL" \
        rust-api/target/release/rust-api > "$RESULTS_DIR/server-rust.log" 2>&1 &
      echo $! > "$RESULTS_DIR/.rust.pid"
      ;;
    dox)
      (
        cd dox_api
        APP_PORT="$DOX_PORT" APP_TOTAL_ISOLATE="$WORKERS" \
          ./build/server/bundle/bin/server > "$RESULTS_DIR/server-dox.log" 2>&1 &
        echo $! > "$RESULTS_DIR/.dox.pid"
      )
      ;;
  esac
}

stop_server() {
  local name="$1"
  local pidfile="$RESULTS_DIR/.$name.pid"
  if [ -f "$pidfile" ]; then
    kill "$(cat "$pidfile")" 2>/dev/null || true
    rm -f "$pidfile"
  fi
  sleep 1
}

wait_ready() {
  local base="$1" name="$2" i
  for i in $(seq 1 120); do
    if curl -sf -m 1 "$base/health" >/dev/null 2>&1; then
      return 0
    fi
    sleep 0.5
  done
  echo "!! $name did not become ready" >&2
  tail -20 "$RESULTS_DIR/server-$name.log" >&2 || true
  return 1
}

warmup() {
  local base="$1" i url
  for url in \
    "/health" \
    "/db/ping" \
    "/items/1" \
    "/items?limit=20" \
    "/items/search?q=item%20123&limit=20" \
    "/items/1/detail" \
    "/items/by-category/3?limit=50"
  do
    seq 1 80 | xargs -P 8 -I{} curl -sf -m 5 -o /dev/null "$base$url" || true
  done
  seq 1 20 | xargs -P 4 -I{} curl -sf -m 5 -o /dev/null "$base/items/aggregate" || true
}

pg_reset() {
  psql "$DATABASE_URL" -At -c 'select pg_stat_statements_reset()' >/dev/null
}

pg_snapshot() {
  local name="$1" scenario="$2"
  psql "$DATABASE_URL" -At -c "
    select coalesce(json_agg(x), '[]'::json) from (
      select left(query, 160) as query,
             calls,
             round(total_exec_time::numeric, 2) as total_ms,
             round(mean_exec_time::numeric, 3) as mean_ms,
             round(stddev_exec_time::numeric, 3) as stddev_ms,
             rows
      from pg_stat_statements
      where dbid = (select oid from pg_database where datname = current_database())
        and query not ilike '%pg_stat_statements%'
      order by calls desc
      limit 12
    ) x;" > "$RESULTS_DIR/pg-$name-$scenario.json"
}

sanity() {
  local a b
  a="$(curl -s "$(base_url rust)/items/1" | jq -S -c .)"
  b="$(curl -s "$(base_url dox)/items/1" | jq -S -c .)"
  if [ "$a" != "$b" ]; then
    echo "!! JSON mismatch for /items/1" >&2
    echo "   rust: $a" >&2
    echo "   dox : $b" >&2
    exit 1
  fi
}

run_suite() {
  local name="$1" base scenario
  base="$(base_url "$name")"
  echo ""
  echo "=== $name ($base) — workers=$WORKERS pool=$DB_POOL duration=$DURATION ==="
  start_server "$name"
  wait_ready "$base" "$name"
  warmup "$base"

  for scenario in "${SCENARIOS[@]}"; do
    pg_reset
    SERVER="$name" BASE_URL="$base" RESULTS_DIR="$RESULTS_DIR" \
      DURATION="$DURATION" WORKERS="$WORKERS" \
      K6_NO_USAGE_REPORT=true k6 run --quiet "k6/$scenario.js"
    pg_snapshot "$name" "$scenario"
  done

  stop_server "$name"
}

# --- metadata ---------------------------------------------------------------
jq -n \
  --arg when "$(date -Is)" \
  --argjson workers "$WORKERS" \
  --argjson pool "$DB_POOL" \
  --arg duration "$DURATION" \
  --argjson cpus "$(nproc)" \
  --arg kernel "$(uname -sr)" \
  --arg dart "$(dart --version 2>&1)" \
  --arg rust "$(rustc --version)" \
  --arg pg "$(psql --version)" \
  '{when:$when, workers:$workers, pool:$pool, duration:$duration, cpus:$cpus, kernel:$kernel, dart:$dart, rust:$rust, postgres:$pg}' \
  > "$RESULTS_DIR/meta.json"

# --- correctness check: both servers must return the same JSON --------------
echo ""
echo ">> sanity: comparing /items/1 JSON from both servers"
start_server rust
start_server dox
wait_ready "$(base_url rust)" rust
wait_ready "$(base_url dox)" dox
sanity
stop_server rust
stop_server dox
echo "   ok"

# --- measured runs ----------------------------------------------------------
for pass in $(seq 1 "$PASSES"); do
  if [ $((pass % 2)) -eq 1 ]; then
    run_suite rust
    run_suite dox
  else
    run_suite dox
    run_suite rust
  fi
done

# --- report -----------------------------------------------------------------
scripts/report.sh
