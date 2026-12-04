#!/usr/bin/env python3
"""Turn a median CSV from matrix.py into Markdown tables.

    python3 bench/tools/report.py bench/results/median-XXXX.csv

The output is meant to be pasted into RESULTS.md; it does not rewrite the file.
"""

import csv
import sys
from collections import defaultdict

APP_ORDER = ["raw", "slim", "polaris", "symfony", "laravel"]


def fmt(value: str) -> str:
    number = float(value)
    return f"{number:,.0f}" if number >= 100 else f"{number:,.1f}"


def main() -> int:
    if len(sys.argv) < 2:
        print(__doc__.strip(), file=sys.stderr)
        return 2

    with open(sys.argv[1], newline="") as fh:
        rows = list(csv.DictReader(fh))

    by_key = {(r["app"], r["scenario"], int(r["concurrency"])): r for r in rows}
    scenarios = []
    for row in rows:
        if row["scenario"] not in scenarios:
            scenarios.append(row["scenario"])
    concs = sorted({int(r["concurrency"]) for r in rows})

    print("### Throughput and latency\n")
    for scenario in scenarios:
        subset = [r for r in rows if r["scenario"] == scenario]
        if not subset:
            continue
        print(f"**{scenario}**\n")
        print("| App | RPS | RPM | p50 (ms) | p99 (ms) | RPS min–max |")
        print("|---|---:|---:|---:|---:|---:|")
        for app in APP_ORDER:
            for row in subset:
                if row["app"] != app:
                    continue
                print(
                    f"| {app} | {fmt(row['rps'])} | {fmt(row['rpm'])} | {fmt(row['p50'])} | "
                    f"{fmt(row['p99'])} | {fmt(row['rps_min'])}–{fmt(row['rps_max'])} |"
                )
        print()

    health = [r for r in rows if r["scenario"] == "health"]
    if health:
        print("### Health scaling\n")
        print("| App | " + " | ".join(f"c={c} RPS" for c in concs) + " |")
        print("|---|" + "---:|" * len(concs))
        for app in APP_ORDER:
            cells = []
            for conc in concs:
                row = by_key.get((app, "health", conc))
                cells.append(fmt(row["rps"]) if row else "—")
            print(f"| {app} | " + " | ".join(cells) + " |")
        print()

    return 0


if __name__ == "__main__":
    sys.exit(main())
