# Performance benchmark

This directory is a **development tool**, not part of the framework and not
shipped in the release archive (`bin/package.php` only packages `src`,
`resources`, `docs`, `config` and the entry points). It exists so the numbers in
[`RESULTS.md`](RESULTS.md) can be reproduced and challenged.

The goal is not to win a benchmark. It is to answer three questions with the
same workload on the same machine:

1. **What does the kernel cost?** Polaris against bare Slim 4, the framework it
   is built on.
2. **What does a full-stack framework cost?** Polaris against Laravel and
   Symfony, which are what most people compare it to.
3. **Where does the time go?** Bootstrap and routing, a rendered page, or a
   database read.

See [`RESULTS.md`](RESULTS.md) for the measured numbers, the exact hardware and
software, and the caveats. This file is the manual.

---

## 1. Scenarios

Every app exposes the same three routes, returns the same payload and executes
the same SQL. The application code is deliberately trivial: the benchmark
measures the framework, not a business feature.

| ID | Route | What it measures | Response |
|---|---|---|---|
| S1 | `GET /health` | framework boot, routing, middleware, JSON serialization. No DB, no template. | `{"ok":true}` |
| S2 | `GET /items` | S1 + one PDO query (`LIMIT 20`) + JSON encoding. | JSON array of 20 rows |
| S3 | `GET /page` | S1 + the same query + server-side template rendering (Twig or Blade) + HTML escaping. | HTML table |

S2 is the API case. S3 is the page case, which is what a CMS or a site actually
serves. S1 is the number blog posts usually publish; it is useful as a control,
not as a capacity estimate.

A fourth scenario (`POST` with CSRF and a session) was deliberately left out:
it measures session locking and token extraction more than the framework, and
every extra moving part makes the cross-framework comparison less honest.

## 2. The five applications

| App | Path in `.work/` | Role |
|---|---|---|
| `raw` | `raw/` | No framework. The floor: PHP + PDO + `echo`. |
| `slim` | `slim/` | Slim 4 with routing and Twig, no kernel. The ceiling for Polaris. |
| `polaris` | `polaris/` | The real starter site with the real kernel: DI container, middleware chain, translator, sessions, Twig. |
| `laravel` | `laravel/` | `composer create-project laravel/laravel`, production caches on. |
| `symfony` | `symfony/` | `composer create-project symfony/skeleton` + Twig, `APP_ENV=prod`. |

`raw` and `slim` share Polaris's Composer vendor directory, so the autoloader is
the same file in both. The difference between `slim` and `polaris` is therefore
the kernel itself, not a different dependency tree.

## 3. Topology

```
                         loopback, no TLS
  wrk (2 threads)  ─────────────────────────►  nginx 1.22  (4 workers)
                                                    │
                                                    │ FastCGI over TCP
                                                    ▼
                                             php-fpm 8.4
                                          pm=static, 10 children
                                                    │
                          ┌─────────────┬───────────┼───────────┬─────────────┐
                          ▼             ▼           ▼           ▼             ▼
                        raw          slim       polaris     laravel       symfony
                          └─────────────┴───────────┴───────────┴─────────────┘
                                                    │
                                                    ▼
                                            MariaDB 10.11
                                          (loopback, same host)
```

Everything runs on one machine. That is intentional: the comparison is
relative, and adding a network would add noise without adding information.

## 4. Requirements

Tested on **Debian 12 (bookworm)**, PHP 8.4 from `packages.sury.org`, MariaDB
10.11, nginx 1.22, `wrk` 4.1, Composer 2.11. Other distributions work if the
equivalents are installed.

Required commands:

- `php` 8.1+ with `pdo_mysql`, `mbstring`, `xml`, `curl`, `zip` (the last three
  are for Composer and Laravel/Symfony)
- `php-fpm` matching the PHP version (`php-fpm8.4` on Debian/Sury)
- `nginx`
- `wrk`
- `mysql` client
- `python3` (3.9+; `matrix.py` uses only the standard library)
- `composer`

On Debian/Ubuntu:

```bash
sudo apt-get update
sudo apt-get install -y nginx php8.4-fpm php8.4-mysql php8.4-mbstring \
    php8.4-xml php8.4-curl php8.4-zip mariadb-server wrk python3 composer
```

The benchmark binds `127.0.0.1:9081-9085` and `127.0.0.1:9000`. It creates a
database called `polaris_bench` with `root` and no password by default. Do not
run it on a machine where those ports or that database matter, or override the
variables below.

## 5. Quick start

```bash
# 1. Build the five apps (once). Creates bench/.work/ and the database.
bench/setup.sh

# 2. Run the default matrix: 3 reps x 5 apps x 3 scenarios at c=10.
bench/run.sh

# 3. Inspect the output.
ls bench/results/
column -s, -t bench/results/median-*.csv
```

`setup.sh` takes a few minutes because it runs `composer create-project` twice.
`run.sh` takes roughly **8 minutes** with the default settings (45 measured
points, 10 s each, plus warmup).

To experiment by hand, leave the servers up:

```bash
bench/run.sh --keep
# ... wrk / curl against http://127.0.0.1:9081..9085 ...
kill <nginx-pid> <php-fpm-pid>   # printed by run.sh
```

To run each application on its own, with a fresh php-fpm pool and no other app
measured in the same window:

```bash
bench/run-sequential.sh
# results land in bench/results/sequential-<timestamp>/median-all.csv
```

Interleaved (`run.sh`, default) is better on a noisy host: every app sees the
same conditions. Sequential (`run-sequential.sh`) answers "what does app X do
alone", but host load can change between apps. Use both when a result matters.

## 6. Environment variables

Both scripts read the same variables. `run.sh` exports the `BENCH_DB_*` values
to php-fpm, and the pool is configured with `clear_env = no`, so the `raw` and
`slim` stubs can read them with `getenv()`.

| Variable | Default | Used by | Meaning |
|---|---|---|---|
| `BENCH_WORK` | `bench/.work` | both | Build directory. `setup.sh` wipes it. |
| `BENCH_DB_HOST` | `127.0.0.1` | both | MySQL/MariaDB host. |
| `BENCH_DB_PORT` | `3306` | both | MySQL/MariaDB port. |
| `BENCH_DB_NAME` | `polaris_bench` | both | Database name (created by `setup.sh`). |
| `BENCH_DB_USER` | `root` | both | Database user. |
| `BENCH_DB_PASS` | *(empty)* | both | Database password. |
| `BENCH_PORT_BASE` | `9080` | both | Apps listen on `+1` (raw), `+2` (slim), `+3` (polaris), `+4` (laravel), `+5` (symfony). |
| `BENCH_FPM_PORT` | `9000` | run | php-fpm listen port. |
| `BENCH_FPM_BIN` | auto | run | e.g. `php-fpm8.4`; autodetected from `php -v`. |
| `BENCH_FPM_CHILDREN` | `10` | run | `pm.max_children`; the hard ceiling on concurrent PHP requests. |
| `BENCH_CONC` | `10` | matrix | Comma-separated concurrency levels. |
| `BENCH_SCENARIOS` | `health,items,page` | matrix | Subset of scenarios. |
| `BENCH_APPS` | all five | matrix | Subset of apps. |
| `BENCH_DUR` | `10` | matrix | Seconds per measured run. |
| `BENCH_WARM` | `2` | matrix | Seconds of warmup before each point. |
| `BENCH_REPS` | `3` | matrix | Repetitions; the median is reported. |
| `BENCH_OUT` | `bench/results` | matrix | Output directory. |
| `PHP_BIN` | `php` | setup | PHP binary used by Composer/Artisan/Console. |
| `COMPOSER_BIN` | `composer` | setup | Composer binary. |

Example: the health-only scaling curve used in `RESULTS.md`:

```bash
BENCH_SCENARIOS=health BENCH_CONC=1,10,50 BENCH_REPS=3 bench/run.sh
```

## 7. What `setup.sh` does

1. Checks the commands and the repository layout.
2. Creates `polaris_bench`, loads the kernel's core schema
   (`database/upgrades/00000000000001_core.sql`) and `db/bench_items.sql`
   (1000 rows, deterministic values).
3. Wipes and recreates `bench/.work/`.
4. **Polaris**: copies `starter/`, copies `src/`, `config/` and `resources/` into
   `.work/polaris/kernel/` (the layout a deployed site uses), drops in
   `BenchController` and `bench.twig`, inserts the three routes into
   `app/routes.php`, writes a production `.env`, and runs `composer install`.
5. **raw** and **Slim**: copies the stubs. Slim loads
   `.work/polaris/vendor/autoload.php`, so there is no second dependency tree.
6. **Laravel**: `composer create-project`, writes the routes and the Blade view,
   sets `APP_ENV=production`, file sessions and file cache (to match Polaris),
   generates the key, and runs `php artisan optimize` (config, route and view
   caches).
7. **Symfony**: `composer create-project`, adds `symfony/twig-bundle`, writes the
   controller, the template and `config/routes.yaml`, sets `APP_ENV=prod`, and
   runs `cache:clear` + `cache:warmup`.
8. Writes `.work/versions.txt` with the versions that Composer actually
   resolved. Include that file with any results you publish.

`setup.sh` is destructive only inside `bench/.work/` and the
`polaris_bench` database.

## 8. What `run.sh` does

1. Refuses to start if any of the five ports or the php-fpm port is already in
   use. Otherwise the numbers would include somebody else's traffic.
2. Writes `bench/run/php-fpm.conf` and `bench/run/nginx.conf` with absolute
   paths, then starts both.
3. Waits until every `GET /health` answers 200.
4. Warms every app for 5 s at 10 connections. This matters: opcache is
   `validate_timestamps=0`, and php-fpm has 10 children, so all ten need to have
   compiled the app before the first measured point.
5. Runs `matrix.py`, which warms every point again, measures it, repeats, and
   writes two CSVs.
6. Stops nginx and php-fpm unless `--keep` was passed.

Generated configs are left in `bench/run/` for inspection. Logs are
`bench/run/nginx-error.log`, `bench/run/php-fpm.log` and
`bench/run/php-error.log`.

### php-fpm settings

```
pm = static
pm.max_children = 10
pm.max_requests = 0
clear_env = no
```

Ten static children on a 3-CPU VM is intentional: it lets the pool saturate the
CPU without paying process-spawn cost on every request. It also explains why
concurrency 50 does not scale linearly: requests queue behind the ten workers.

### opcache settings

```
opcache.enable=1
opcache.enable_cli=0
opcache.validate_timestamps=0
opcache.memory_consumption=256
opcache.max_accelerated_files=20000
opcache.jit=off
```

`validate_timestamps=0` is what production should use, and it removes a `stat()`
per included file. It also means **editing a file requires restarting php-fpm**;
`run.sh` starts a fresh pool every time, so this only bites you with `--keep`.

JIT is off on purpose. With a real application the JIT rarely helps and it makes
results depend on the exact PHP build; leave it off and say so.

## 9. Output

`matrix.py` writes:

- `results/raw-<timestamp>.csv` — every run, one row per repetition.
- `results/median-<timestamp>.csv` — one row per point, with the median and the
  min/max RPS across repetitions.

Columns:

| Column | Meaning |
|---|---|
| `app` | `raw`, `slim`, `polaris`, `laravel` or `symfony`. |
| `scenario` | `health`, `items` or `page`. |
| `concurrency` | `wrk -c` value: open connections in flight. |
| `reps` | Number of measured runs behind the median. |
| `rps` | Requests per second (median). |
| `rps_min`, `rps_max` | Spread across repetitions. A wide spread means noise. |
| `rpm` | `rps * 60`, for people who ask for requests per minute. Do not design against it. |
| `avg_ms`, `p50`, `p90`, `p99` | Latency in milliseconds. |
| `cpu_pct` | Host CPU busy during the run, normalized to the cgroup quota (`cpu.max`). 100 % means one full CPU. It includes `wrk`, nginx, php-fpm and MySQL. |
| `errors`, `non2xx` | Socket errors and non-2xx/3xx responses, summed over repetitions. Anything above 0 invalidates the point. |

`wrk` is a **closed-model** load generator: each of the `-c` connections sends
one request at a time. It answers "how many requests per second with N clients
in flight", not "what happens if traffic arrives at a fixed rate". For an
open-model curve, use `k6` with `ramping-arrival-rate`; the ranking is usually
the same, the absolute numbers are not.

RPM is only a unit conversion. A capacity claim is
`rps at p95 < target and error rate < 0.1 %`, not the highest number ever seen.

## 10. Fairness rules

The benchmark is only useful if these stay true:

- **Same workload.** Same three routes, same SQL, same 20 rows, same JSON and
  HTML shape. Do not add features to one app to make it look better.
- **Production mode in every app.** `APP_ENV=production` / `prod`,
  `APP_DEBUG=false`, config and route caches on in Laravel, warmed cache in
  Symfony, `php artisan optimize` executed.
- **Same SAPI.** php-fpm + nginx for all five. Never the PHP built-in server:
  it is single-threaded and would make every app look equally bad for the wrong
  reason.
- **Same database and same data.** One MariaDB, one `bench_items` table, 1000
  rows, local socket/loopback. If the DB is the bottleneck, that is a finding,
  not a bug, but it must be the same bottleneck for everyone.
- **Warm opcache and warm template cache.** Cold-start is a different
  benchmark; if you want it, restart php-fpm and run one request per app.
- **No sessions on the hot path.** The three routes do not call
  `session_start()`. Laravel's `web` middleware group does start a session; that
  is part of Laravel's default cost and is left on. Polaris's global middleware
  also runs. Do not "fix" one and not the other.
- **Report the spread.** One run is an anecdote. Three repetitions and the
  median are the minimum. If `rps_min` and `rps_max` differ by more than ~15 %,
  the machine is too noisy for a publishable number.
- **Record versions.** Laravel, Symfony and Slim change between minors. A number
  without `versions.txt` is not reproducible.

## 11. Known limitations

- **One host, loopback, no TLS.** Real traffic pays TLS, network and a load
  balancer. The relative ranking usually survives; the absolute RPS does not.
- **Shared VM.** The reference run used a 3-CPU cgroup on a shared AMD EPYC
  host. Neighbours, frequency scaling and the hypervisor make results noisy;
  that is why repetitions and medians are mandatory.
- **Ten php-fpm workers.** At `c=50` the queue is the pool, not the framework.
  If you want to measure the framework at saturation, raise
  `BENCH_FPM_CHILDREN` and the CPU quota together, and say so.
- **File sessions and file cache.** Both Polaris and Laravel were configured
  with file-backed sessions/cache to keep the comparison about the framework.
  A production site with Redis will move those costs elsewhere.
- **`wrk` sends no cookies.** Every request creates a new PHP session, so
  `/health` measures session file creation as much as the kernel. The directory
  grows during the run and penalises Polaris (which has a session) against raw
  and Slim (which do not). Use a returning-user cookie or a sessionless variant
  for a kernel-only comparison; see the controlled A/B in `RESULTS.md`.
- **No opcache preloading, no JIT.** Deliberate, for reproducibility.
- **Laravel and Symfony are resolved by Composer at setup time.** The version
  you get may not be the version in `RESULTS.md`. Use `versions.txt`.

## 12. Troubleshooting

| Symptom | Cause / fix |
|---|---|
| `port 9081 is already in use` | A previous `run.sh --keep` is still up. Kill the pids it printed, or set `BENCH_PORT_BASE`. |
| `php-fpm` exits with `please specify user and group other than root` | You are root and `run.sh` did not pass `-R`. Use the script, or add `-R` manually. |
| Every app returns 500 | Read `bench/run/php-error.log` and the app log (`bench/.work/laravel/storage/logs/laravel.log`). The usual cause is DB credentials or a missing `bench_items` table. |
| Changes to a PHP file are ignored | `opcache.validate_timestamps=0`. Restart php-fpm (or rerun `run.sh`). |
| `composer create-project` fails | Network/proxy, or the PHP version is too old for the resolved Laravel/Symfony. Check `php -v` and Composer's error. |
| `wrk: command not found` | `apt-get install wrk`. On macOS: `brew install wrk`. |
| `matrix.py` reports `rps=0` | `wrk` failed (usually the URL is wrong or the app is down). Run the URL with `curl -v`. |
| Numbers swing by 2x between runs | Shared/noisy host. Increase `BENCH_REPS`, keep the machine idle, or move to a dedicated VM. |

## 13. Files

```
bench/
  README.md          this file
  RESULTS.md         measured numbers, hardware, software and caveats
  setup.sh           build the five apps under .work/ and create the database
  run.sh             start nginx + php-fpm, run the matrix, stop
  run-sequential.sh  run one app at a time, each in its own server lifecycle
  matrix.py          wrk driver: warmup, repetitions, median, CSV
  apps/              the stubs copied into .work/ by setup.sh
  db/bench_items.sql deterministic 1000-row table
  tools/envset.py    set KEY=value in a .env without breaking its comments
  results/           raw + median CSV and the report
```

`run.sh` generates the nginx and php-fpm configs into `run/` from the
environment instead of shipping static files, so there is one source of truth
and no stale absolute paths.
