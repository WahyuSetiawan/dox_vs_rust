#!/usr/bin/env bash
# Turn results/<server>-<scenario>.json + results/pg-*.json into
# results/comparison.md (Markdown tables) and print a short console digest.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
RESULTS="$ROOT/results"
OUT="$RESULTS/comparison.md"
SCENARIOS=(read_by_id list search detail by_category aggregate write mixed stress)

meta() { jq -r "$1 // \"-\"" "$RESULTS/meta.json" 2>/dev/null || echo "-"; }

num() { # num <file> <jq-path> <default>
  jq -r "($2) // \"\"" "$1" 2>/dev/null || true
}

ratio() { # ratio <dox> <rust>
  awk -v a="$1" -v b="$2" 'BEGIN {
    if (a == "" || b == "" || b == 0) { print "-"; }
    else { printf "%.2fx", a / b }
  }'
}

http_get() { # http_get <server> <scenario> <field>
  local f="$RESULTS/$1-$2.json"
  [ -f "$f" ] || { echo "-"; return; }
  local v
  v="$(jq -r ".$3 // empty" "$f")"
  echo "${v:--}"
}

db_top() { # db_top <server> <scenario> <field>
  local f="$RESULTS/pg-$1-$2.json"
  [ -f "$f" ] || { echo "-"; return; }
  local v
  v="$(jq -r "sort_by(-.calls)[0].$3 // empty" "$f" 2>/dev/null || true)"
  echo "${v:--}"
}

db_stmt() {
  local f="$RESULTS/pg-$1-$2.json"
  [ -f "$f" ] || { echo "-"; return; }
  jq -r 'sort_by(-.calls)[0].query // "-"' "$f" 2>/dev/null \
    | tr '\n' ' ' | sed 's/|/\\|/g' | cut -c1-72
}

fmt() { awk -v v="$1" 'BEGIN { if (v == "-") print "-"; else printf "%.2f", v }'; }

{
  echo "# Dox (Dart) vs Rust — Postgres query benchmark"
  echo ""
  echo "Generated: $(date -Is)  "
  echo "Host: $(meta .cpus) vCPU · $(meta .kernel)  "
  echo "Workers/isolates: $(meta .workers) · pool: $(meta .pool) connections per server  "
  echo "Scenario duration: $(meta .duration) per endpoint  "
  echo ""
  echo "Toolchain: $(meta .dart) · $(meta .rust) · $(meta .postgres)"
  echo ""
  echo "Both servers: same schema, same 200 000 rows, same SQL, same pool size,"
  echo "same worker count, one server running at a time. Dox is AOT-compiled"
  echo "(\`dart build cli\`), Rust is \`cargo build --release\`."
  echo ""
  echo "## HTTP end-to-end (k6, constant arrival rate)"
  echo ""
  echo "| scenario | Rust rps | Dox rps | rps dox/rust | Rust p50 | Dox p50 | p50 dox/rust | Rust p95 | Dox p95 | Rust p99 | Dox p99 | fail r/d |"
  echo "|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|"
  for s in "${SCENARIOS[@]}"; do
    [ -f "$RESULTS/rust-$s.json" ] || continue
    rr="$(http_get rust "$s" rps)"
    dr="$(http_get dox "$s" rps)"
    r50="$(http_get rust "$s" p50_ms)"
    d50="$(http_get dox "$s" p50_ms)"
    r95="$(http_get rust "$s" p95_ms)"
    d95="$(http_get dox "$s" p95_ms)"
    r99="$(http_get rust "$s" p99_ms)"
    d99="$(http_get dox "$s" p99_ms)"
    rf="$(http_get rust "$s" failed_rate_pct)"
    df="$(http_get dox "$s" failed_rate_pct)"
    printf '| %s | %s | %s | %s | %s ms | %s ms | %s | %s ms | %s ms | %s ms | %s ms | %s%% / %s%% |\n' \
      "$s" "$(fmt "$rr")" "$(fmt "$dr")" "$(ratio "$dr" "$rr")" \
      "$(fmt "$r50")" "$(fmt "$d50")" "$(ratio "$d50" "$r50")" \
      "$(fmt "$r95")" "$(fmt "$d95")" "$(fmt "$r99")" "$(fmt "$d99")" "$rf" "$df"
  done
  echo ""
  echo "## Database side (pg_stat_statements, per scenario run)"
  echo ""
  echo "Mean execution time of the most-called statement in each run — this is"
  echo "the time Postgres spent on the query itself, without HTTP/Dart/Rust overhead."
  echo ""
  echo "| scenario | Rust mean | Dox mean | mean dox/rust | Rust calls | Dox calls | statement (Rust) |"
  echo "|---|---:|---:|---:|---:|---:|---|"
  for s in "${SCENARIOS[@]}"; do
    [ -f "$RESULTS/pg-rust-$s.json" ] || continue
    rm_mean="$(db_top rust "$s" mean_ms)"
    dm_mean="$(db_top dox "$s" mean_ms)"
    rc="$(db_top rust "$s" calls)"
    dc="$(db_top dox "$s" calls)"
    stmt="$(db_stmt rust "$s")"
    printf '| %s | %s ms | %s ms | %s | %s | %s | `%s` |\n' \
      "$s" "$(fmt "$rm_mean")" "$(fmt "$dm_mean")" \
      "$(ratio "$dm_mean" "$rm_mean")" "$rc" "$dc" "$stmt"
  done
  echo ""
  echo "## How to read the ratios"
  echo ""
  echo "- **Latency ratio** below 1.00x means Dox was faster, above 1.00x means Rust was faster."
  echo "- Layer split: compare the HTTP table with the database table. If the DB means are"
  echo "  close but the HTTP p50s differ, the gap is in the framework/runtime, not in Postgres."
  echo "- \`rps\` is the delivered rate of a constant-arrival-rate test. If \`dropped\` was"
  echo "  non-zero (see the per-run JSON), raise \`MAX_VUS\` or lower the target rate."
  echo ""
} > "$OUT"

cat "$OUT"

echo ""
echo "per-run JSON: results/<server>-<scenario>.json"
echo "db snapshots: results/pg-<server>-<scenario>.json"
echo "report:       results/comparison.md"
