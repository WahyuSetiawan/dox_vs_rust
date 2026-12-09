{
  description = "Dox (Dart) vs Rust/axum — Postgres query benchmark with k6";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/c555305170f8bdcc9d420912c04cdf3d6d61d08c";

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" "x86_64-darwin" "aarch64-darwin" ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f (import nixpkgs { inherit system; }));
    in
    {
      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          name = "dox-vs-rust";

          packages = with pkgs; [
            # --- runtimes / toolchains ---
            dart                # Dart 3.13+ (dox_core requires ^3.13.0)
            rustc
            cargo
            stdenv.cc

            # --- database (local cluster, no docker needed) ---
            postgresql_16       # initdb, pg_ctl, psql, createdb, pgbench

            # --- load testing / reporting ---
            k6
            jq
            curl
            gawk
            gnused
            coreutils

            # open http/2 / tls helpers (optional)
            openssl
          ];

          shellHook = ''
            export PGDATA="$PWD/.pgdata"
            export PGSOCK="$PWD/.pgsock"
            export PGHOST=127.0.0.1
            export PGPORT=5433
            export PGUSER=postgres
            export PGDATABASE=postgres
            export BENCH_DB=doxbench
            export DATABASE_URL="postgres://bench:bench@127.0.0.1:5433/doxbench"
            export RESULTS_DIR="$PWD/results"
            mkdir -p "$PGDATA" "$PGSOCK" "$RESULTS_DIR"

            echo ""
            echo "  dox (dart) vs rust — postgres benchmark"
            echo "  ---------------------------------------"
            echo "  db:    scripts/db.sh init|start|seed|status|stop|reset"
            echo "  bench: scripts/bench.sh            (all scenarios, both servers)"
            echo "  one:   scripts/bench.sh read_by_id (single scenario)"
            echo ""
            echo "  dart   $(dart --version 2>&1 | cut -d' ' -f1-6)"
            echo "  rust   $(rustc --version)"
            echo "  pg     $(postgres --version)"
            echo "  k6     $(k6 version 2>/dev/null | head -1)"
            echo ""
          '';
        };
      });
    };
}
