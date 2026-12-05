#!/usr/bin/env python3
"""Compare two median CSVs from matrix.py, point by point.

    python3 bench/tools/compare.py OLD.csv NEW.csv

Both files must have the columns emitted by matrix.py (app, scenario,
concurrency, rps, p50, p99). The output marks the RPS delta as a percentage of
the old value; a positive number means the new run is faster.
"""

import csv
import sys

APP_ORDER = ["raw", "slim", "polaris", "symfony", "laravel"]


def load(path: str) -> dict[tuple[str, str, int], dict]:
    with open(path, newline="") as fh:
        rows = list(csv.DictReader(fh))

    return {
        (row["app"], row["scenario"], int(row["concurrency"])): row
        for row in rows
    }


def main() -> int:
    if len(sys.argv) != 3:
        print(__doc__.strip(), file=sys.stderr)
        return 2

    old = load(sys.argv[1])
    new = load(sys.argv[2])
    keys = sorted(
        set(old) & set(new),
        key=lambda key: (APP_ORDER.index(key[0]) if key[0] in APP_ORDER else 99, key[1], key[2]),
    )

    if not keys:
        print("No overlapping points.", file=sys.stderr)
        return 1

    print("| App | Scenario | c | Old RPS | New RPS | Delta | Old p50 | New p50 |")
    print("|---|---|---:|---:|---:|---:|---:|---:|")
    for key in keys:
        before, after = old[key], new[key]
        old_rps = float(before["rps"])
        new_rps = float(after["rps"])
        delta = (new_rps - old_rps) / old_rps * 100 if old_rps else 0.0
        print(
            f"| {key[0]} | {key[1]} | {key[2]} | {old_rps:,.1f} | {new_rps:,.1f} | "
            f"{delta:+.0f}% | {float(before['p50']):.1f} ms | {float(after['p50']):.1f} ms |"
        )

    return 0


if __name__ == "__main__":
    sys.exit(main())
