#!/usr/bin/env python3
"""Run the Polaris benchmark matrix with wrk and write raw + median CSV files.

Environment (all optional):
  BENCH_PORT_BASE  first port; raw=+1, slim=+2, polaris=+3, laravel=+4, symfony=+5 (9080)
  BENCH_APPS       comma list of apps (raw,slim,polaris,laravel,symfony)
  BENCH_SCENARIOS  comma list of scenarios (health,items,page)
  BENCH_CONC       comma list of concurrency levels (10)
  BENCH_DUR        seconds per measured run (10)
  BENCH_WARM       seconds of warmup per point (2)
  BENCH_REPS       repetitions per point; the median is reported (3)
  BENCH_OUT        output directory (bench/results)
"""

import csv
import os
import re
import statistics
import subprocess
import sys
import time

PORT_BASE = int(os.environ.get("BENCH_PORT_BASE", "9080"))
APP_PORTS = {
    "raw": PORT_BASE + 1,
    "slim": PORT_BASE + 2,
    "polaris": PORT_BASE + 3,
    "laravel": PORT_BASE + 4,
    "symfony": PORT_BASE + 5,
}
APPS = [a for a in os.environ.get("BENCH_APPS", "raw,slim,polaris,laravel,symfony").split(",") if a]
SCENARIOS = [s for s in os.environ.get("BENCH_SCENARIOS", "health,items,page").split(",") if s]
CONC = [int(c) for c in os.environ.get("BENCH_CONC", "10").split(",") if c]
DUR = int(os.environ.get("BENCH_DUR", "10"))
WARM = int(os.environ.get("BENCH_WARM", "2"))
REPS = int(os.environ.get("BENCH_REPS", "3"))
OUT = os.environ.get("BENCH_OUT", os.path.join(os.path.dirname(__file__), "results"))
FIELDS = [
    "app", "scenario", "concurrency", "rps", "rpm", "avg_ms", "p50", "p90", "p99",
    "requests", "errors", "non2xx", "cpu_pct",
]


def effective_cpus() -> float:
    """CPU quota of the cgroup, not the host core count (they often differ)."""
    try:
        with open("/sys/fs/cgroup/cpu.max") as fh:
            quota, period = fh.read().split()
        if quota != "max":
            return max(1.0, int(quota) / int(period))
    except (OSError, ValueError):
        pass
    return float(os.cpu_count() or 1)


CPUS = effective_cpus()


def cpu_ticks() -> int:
    with open("/proc/stat") as fh:
        return sum(int(x) for x in fh.readline().split()[1:])


def parse(out: str) -> dict:
    def seconds(value: str, unit: str) -> float:
        return {"us": 1e-3, "ms": 1.0, "s": 1000.0}[unit] * float(value)

    def first(pattern: str) -> float:
        match = re.search(pattern, out)
        return float(match.group(1)) if match else 0.0

    def percentile(n: int) -> float:
        match = re.search(rf"^\s+{n}%\s+([\d.]+)(us|ms|s)", out, re.M)
        return round(seconds(match.group(1), match.group(2)), 2) if match else 0.0

    latency = re.search(r"Latency\s+([\d.]+)(us|ms|s)", out)
    errors = re.search(r"Socket errors: (\d+) connect, (\d+) read, (\d+) write, (\d+) timeout", out)

    return {
        "rps": round(first(r"Requests/sec:\s+([\d.]+)"), 1),
        "avg_ms": round(seconds(latency.group(1), latency.group(2)), 2) if latency else 0.0,
        "p50": percentile(50),
        "p90": percentile(90),
        "p99": percentile(99),
        "requests": int(first(r"(\d+) requests in")),
        "errors": sum(int(x) for x in errors.groups()) if errors else 0,
        "non2xx": int(first(r"Non-2xx or 3xx responses:\s+(\d+)")),
    }


def measure(url: str, concurrency: int) -> dict:
    threads = 1 if concurrency == 1 else 2
    started, ticks = time.time(), cpu_ticks()
    proc = subprocess.run(
        ["wrk", f"-t{threads}", f"-c{concurrency}", f"-d{DUR}s", "--latency", url],
        capture_output=True,
        text=True,
    )
    elapsed = time.time() - started
    row = parse(proc.stdout)
    row["cpu_pct"] = round(max(0.0, (cpu_ticks() - ticks) / 100.0 / elapsed / CPUS * 100.0), 1)
    row["rpm"] = round(row["rps"] * 60)
    return row


def main() -> int:
    os.makedirs(OUT, exist_ok=True)
    runs: list[dict] = []
    points = [(scenario, concurrency) for scenario in SCENARIOS for concurrency in CONC]

    for rep in range(1, REPS + 1):
        for scenario, concurrency in points:
            # Rotate the app order on every pass. Measuring all of one app and
            # then all of the next turns host drift (neighbours, frequency
            # scaling) into a fake difference between frameworks.
            order = APPS[rep % len(APPS):] + APPS[:rep % len(APPS)]
            for app in order:
                url = f"http://127.0.0.1:{APP_PORTS[app]}/{scenario}"
                # c=10 fills every php-fpm worker, so opcache and the pool are warm for all of them.
                subprocess.run(
                    ["wrk", "-t2", "-c10", f"-d{WARM}s", url],
                    capture_output=True,
                )
                row = measure(url, concurrency)
                row.update(rep=rep, app=app, scenario=scenario, concurrency=concurrency)
                runs.append(row)
                print(
                    f"rep{rep} {app:9s} {scenario:6s} c={concurrency:<3d} "
                    f"rps={row['rps']:8.1f} rpm={row['rpm']:8d} avg={row['avg_ms']:7.2f} "
                    f"p50={row['p50']:7.2f} p99={row['p99']:8.2f} "
                    f"err={row['errors']} non2xx={row['non2xx']} cpu={row['cpu_pct']}%",
                    flush=True,
                )

    stamp = time.strftime("%Y%m%dT%H%M%S")
    raw_path = os.path.join(OUT, f"raw-{stamp}.csv")
    with open(raw_path, "w", newline="") as fh:
        writer = csv.DictWriter(fh, fieldnames=["rep"] + FIELDS)
        writer.writeheader()
        writer.writerows(runs)

    groups: dict[tuple, list[dict]] = {}
    for row in runs:
        groups.setdefault((row["app"], row["scenario"], row["concurrency"]), []).append(row)

    medians = []
    for (app, scenario, concurrency), rows in groups.items():
        rps = [r["rps"] for r in rows]
        medians.append({
            "app": app,
            "scenario": scenario,
            "concurrency": concurrency,
            "reps": len(rows),
            "rps": round(statistics.median(rps), 1),
            "rps_min": min(rps),
            "rps_max": max(rps),
            "rpm": round(statistics.median(rps) * 60),
            "avg_ms": round(statistics.median(r["avg_ms"] for r in rows), 2),
            "p50": round(statistics.median(r["p50"] for r in rows), 2),
            "p90": round(statistics.median(r["p90"] for r in rows), 2),
            "p99": round(statistics.median(r["p99"] for r in rows), 2),
            "cpu_pct": round(statistics.median(r["cpu_pct"] for r in rows), 1),
            "errors": sum(r["errors"] for r in rows),
            "non2xx": sum(r["non2xx"] for r in rows),
        })

    median_path = os.path.join(OUT, f"median-{stamp}.csv")
    median_fields = ["app", "scenario", "concurrency", "reps", "rps", "rps_min", "rps_max",
                     "rpm", "avg_ms", "p50", "p90", "p99", "cpu_pct", "errors", "non2xx"]
    with open(median_path, "w", newline="") as fh:
        writer = csv.DictWriter(fh, fieldnames=median_fields)
        writer.writeheader()
        writer.writerows(medians)

    print(f"\nraw    -> {raw_path}\nmedian -> {median_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
