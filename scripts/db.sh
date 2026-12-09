#!/usr/bin/env bash
# Manage a local Postgres cluster for the benchmark (no docker required).
#
#   scripts/db.sh init     create the cluster (once)
#   scripts/db.sh start    start it on 127.0.0.1:5433
#   scripts/db.sh seed     (re)create the schema and the 200k-row dataset
#   scripts/db.sh reset    drop + seed
#   scripts/db.sh status   show version / row counts
#   scripts/db.sh stop     stop the cluster
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export PGDATA="${PGDATA:-$ROOT/.pgdata}"
export PGSOCK="${PGSOCK:-$ROOT/.pgsock}"
export PGHOST="${PGHOST:-127.0.0.1}"
export PGPORT="${PGPORT:-5433}"
export PGUSER="${PGUSER:-postgres}"
export BENCH_DB="${BENCH_DB:-doxbench}"

# Tuned for a benchmark box: one instance, both servers share it.
PG_OPTS=(
  -p "$PGPORT"
  -k "$PGSOCK"
  -c listen_addresses=127.0.0.1
  -c max_connections=300
  -c shared_buffers=1GB
  -c effective_cache_size=4GB
  -c work_mem=32MB
  -c maintenance_work_mem=256MB
  -c synchronous_commit=off          # write latency without fsync stalls
  -c shared_preload_libraries=pg_stat_statements
  -c pg_stat_statements.max=5000
  -c pg_stat_statements.track=top
  -c track_io_timing=on
  -c log_min_duration_statement=1000
)

start() {
  if pg_ctl -D "$PGDATA" status >/dev/null 2>&1; then
    echo "postgres already running on $PGHOST:$PGPORT"
    return
  fi
  mkdir -p "$PGSOCK"
  pg_ctl -D "$PGDATA" -l "$ROOT/.pgdata.log" -o "${PG_OPTS[*]}" -w start
  psql -d postgres -v ON_ERROR_STOP=1 -c "CREATE EXTENSION IF NOT EXISTS pg_stat_statements;" >/dev/null
}

init() {
  if [[ -f "$PGDATA/PG_VERSION" ]]; then
    echo "cluster already initialized at $PGDATA"
    return
  fi
  mkdir -p "$PGDATA" "$PGSOCK"
  initdb -D "$PGDATA" -U postgres -A trust --locale=C --encoding=UTF8 >/dev/null
  start
  psql -d postgres -v ON_ERROR_STOP=1 <<'SQL' >/dev/null
CREATE ROLE bench LOGIN PASSWORD 'bench' SUPERUSER;
SQL
  createdb -O bench "$BENCH_DB"
  psql -d "$BENCH_DB" -v ON_ERROR_STOP=1 -c "CREATE EXTENSION IF NOT EXISTS pg_stat_statements;" >/dev/null
  echo "initialized $PGDATA (db: $BENCH_DB, user: bench/bench)"
}

seed() {
  start
  psql -d "$BENCH_DB" -v ON_ERROR_STOP=1 -c "CREATE EXTENSION IF NOT EXISTS pg_stat_statements;" >/dev/null
  psql -d "$BENCH_DB" -v ON_ERROR_STOP=1 -f "$ROOT/db/schema.sql"
  psql -d "$BENCH_DB" -v ON_ERROR_STOP=1 -f "$ROOT/db/seed.sql"
}

reset() {
  start
  psql -d postgres -v ON_ERROR_STOP=1 \
    -c "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname='$BENCH_DB' AND pid <> pg_backend_pid();" >/dev/null
  dropdb --if-exists "$BENCH_DB"
  createdb -O bench "$BENCH_DB"
  psql -d "$BENCH_DB" -v ON_ERROR_STOP=1 -c "CREATE EXTENSION IF NOT EXISTS pg_trgm;" >/dev/null
  seed
}

status() {
  start
  psql -d "$BENCH_DB" -v ON_ERROR_STOP=1 <<SQL
SELECT version();
SELECT 'categories' AS table, count(*) FROM categories
UNION ALL SELECT 'tags', count(*) FROM tags
UNION ALL SELECT 'items', count(*) FROM items
UNION ALL SELECT 'item_tags', count(*) FROM item_tags;
SQL
}

stop() {
  pg_ctl -D "$PGDATA" -m fast -w stop
}

case "${1:-}" in
  init)   init ;;
  start)  start ;;
  seed)   seed ;;
  reset)  reset ;;
  status) status ;;
  stop)   stop ;;
  *) echo "usage: $0 {init|start|seed|reset|status|stop}" >&2; exit 2 ;;
esac
