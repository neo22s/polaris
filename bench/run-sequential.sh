#!/usr/bin/env bash
#
# Run the matrix one application at a time, each in its own server lifecycle.
#
#   bench/run-sequential.sh
#   BENCH_SCENARIOS=health BENCH_CONC=1,10,50 bench/run-sequential.sh
#
# This is deliberately different from bench/run.sh (which interleaves the apps
# so host drift affects all of them equally). Sequential runs give every app a
# fresh php-fpm pool and answer "what does app X do on its own", but they are
# more exposed to changes in host load between apps. Use both and compare.
#
set -euo pipefail

BENCH_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APPS="${BENCH_APPS:-raw slim polaris symfony laravel}"
STAMP="$(date +%Y%m%dT%H%M%S)"
OUT="$BENCH_DIR/results/sequential-$STAMP"

mkdir -p "$OUT"

for app in $APPS; do
    printf '\n##############################  %s  ##############################\n' "$app"
    BENCH_APPS="$app" "$BENCH_DIR/run.sh"

    # run.sh writes timestamped files in results/; keep the newest of each.
    median="$(ls -t "$BENCH_DIR"/results/median-*.csv | head -1)"
    raw="$(ls -t "$BENCH_DIR"/results/raw-*.csv | head -1)"
    cp "$median" "$OUT/median-$app.csv"
    cp "$raw" "$OUT/raw-$app.csv"
    rm -f "$median" "$raw"
    sleep 1
done

python3 - "$OUT" <<'PY'
import csv
import glob
import os
import sys

out = sys.argv[1]
fields = ["app", "scenario", "concurrency", "reps", "rps", "rps_min", "rps_max",
          "rpm", "avg_ms", "p50", "p90", "p99", "cpu_pct", "errors", "non2xx"]

rows = []
for path in sorted(glob.glob(os.path.join(out, "median-*.csv"))):
    with open(path, newline="") as fh:
        rows.extend(csv.DictReader(fh))

rows.sort(key=lambda r: (r["app"], r["scenario"], int(r["concurrency"])))
with open(os.path.join(out, "median-all.csv"), "w", newline="") as fh:
    writer = csv.DictWriter(fh, fieldnames=fields)
    writer.writeheader()
    writer.writerows(rows)

print(f"\nMerged {len(rows)} rows into {os.path.join(out, 'median-all.csv')}")
PY
