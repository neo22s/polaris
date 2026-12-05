# Benchmark results — 2026-12-04

> **Read this first.** The numbers below were measured on a **shared 3-vCPU
> sandbox**, not on a dedicated machine. Run-to-run spread reached 2–3× and the
> host load average was 4.9–6.2 while the matrix ran. Treat the **ratios between
> applications measured in the same window** as the finding, and the absolute
> RPS as indicative. Reproduce on an idle, dedicated VM before quoting them.

Measured at commit `b9ac287` (`fix/deploy-runner-and-private-files`). The
method and the scripts are in [`README.md`](README.md). Raw CSVs are in
[`results/`](results/).

## TL;DR

Latest idle-host run (2026-12-05): **334 / 232 / 242 req/s** on `/health`,
`/items` and `/page`; see the idle-host section below.

On this machine, at 10 concurrent connections:

| Question | Answer |
|---|---|
| Requests per minute on a trivial JSON route (`/health`) | **~13,500–17,600 rpm** (224–294 req/s) |
| Requests per minute with one DB query (`/items`) | **~12,300–15,300 rpm** (205–255 req/s) |
| Requests per minute with a DB query + Twig page (`/page`) | **~11,300–11,700 rpm** (189–195 req/s) |
| Against bare Slim 4 (the kernel ceiling) | ~3.7–4.8× slower on JSON, ~1.9–2.0× on DB, ~1.8–2.7× on the page |
| Against Symfony 8.2 | ~0.8–1.8× slower on JSON, **~1.0× on DB and the page** |
| Against Laravel 13.45 | **~2–4× faster** on all three |
| Against raw PHP + PDO | ~4–7.6× slower on JSON, ~2.7–3.0× with DB/template |

The ranges are the two campaigns in this file (interleaved and sequential), not
a confidence interval. The kernel's **fixed per-request cost** is what shows up
on the trivial route. As soon as a real query and a template enter the path, the
differences between Polaris and Symfony disappear and the gap with Laravel
stays large.

## Environment

| Item | Value |
|---|---|
| Date | 2026-12-04 |
| Host | Shared sandbox VM, AMD EPYC (IBPB), **6 logical CPUs visible**, 11.9 GiB RAM |
| CPU quota of the container | **3 CPUs** (`/sys/fs/cgroup/cpu.max` = `300000 100000`) |
| Memory quota | 6 GiB (`/sys/fs/cgroup/memory.max`) |
| Load average during the run | 4.9–6.2 (other workloads on the same host) |
| OS | Debian GNU/Linux 12 (bookworm) |
| Kernel | 6.8.0-149-generic |
| PHP | 8.4.28 NTS, 64-bit |
| OPcache | enabled; `validate_timestamps=0`, 256 MB, 20,000 files, **JIT off** |
| php-fpm | 8.4.28, `pm=static`, **10 children**, `pm.max_requests=0` |
| nginx | 1.22.1, 4 worker processes |
| MariaDB | 10.11.19, InnoDB, `innodb_buffer_pool_size` 128 MiB, local TCP :3306 |
| Load generator | `wrk` 4.1.0, 2 threads |
| Composer | 2.11.3 |

MariaDB was **shared with other work on the sandbox** and was using ~31 % of a
CPU during part of the run. That is a confounder, not a neutral baseline.

## Applications

| App | Version | Configuration |
|---|---|---|
| `raw` | PHP 8.4.28 | PDO, `echo`, no framework |
| `slim` | Slim 4.15.3 + Twig 3 | routing + Twig, no DI, no kernel |
| `polaris` | Polaris 0.2.4 (kernel + starter) | real kernel: PHP-DI, middleware, translator, file sessions, Twig, file cache |
| `symfony` | Symfony 8.2.0 | `APP_ENV=prod`, `APP_DEBUG=0`, Twig, cache warmed |
| `laravel` | Laravel 13.45.0 | `APP_ENV=production`, `APP_DEBUG=false`, config/route/view caches on, file sessions and file cache |

All five use the same database (`polaris_bench`), the same `bench_items` table
(1000 rows) and the same queries. Laravel and Symfony resolve their own
versions at `composer create-project` time; `versions.txt` is written by
`bench/setup.sh` for future runs.

## Workload

| ID | Route | Query | Response |
|---|---|---|---|
| S1 | `GET /health` | none | `{"ok":true}` |
| S2 | `GET /items` | `SELECT id, name, price FROM bench_items ORDER BY id LIMIT 20` | JSON, 20 rows |
| S3 | `GET /page` | same query | HTML table, 20 rows, escaped |

## Method

- **Closed model**: `wrk -t2 -c{1,10,50} -d{8,10}s --latency`. Each connection has
  one request in flight, so the result is capacity with N clients, not an
  arrival-rate curve.
- **Warmup**: 2 s at 10 connections before every measured point, plus a 5 s
  global warmup per app. OPcache is `validate_timestamps=0`; the pool has 10
  children, and all of them must have compiled the app before measuring.
- **Repetitions**: 3 per point. The c=10 table merges **two passes** (one
  block-ordered, one interleaved and rotated) for **6 samples per point**. The
  c=1/c=50 table uses 3 samples.
- **Reported value**: median RPS; the min–max column is the spread. Latency
  columns are the median of the per-run percentiles.
- **Zero errors**: all points had 0 socket errors and 0 non-2xx/3xx responses.
- **RPM** is `RPS × 60`, included only because the question was framed in
  requests per minute. Capacity should be quoted as RPS at a latency target,
  not as the highest RPM ever observed.

## Results

### 10 concurrent connections — 6 runs per point

**S1 — `/health` (boot + routing + JSON, no DB, no template)**

| App | RPS | RPM | p50 (ms) | p99 (ms) | RPS min–max |
|---|---:|---:|---:|---:|---:|
| raw | 1,703 | 102,171 | 3.8 | 177 | 585–2,825 |
| slim | 1,076 | 64,548 | 6.1 | 65.2 | 663–1,328 |
| polaris | 224 | 13,455 | 39.1 | 273 | 121–301 |
| symfony | 395 | 23,676 | 16.5 | 116 | 140–448 |
| laravel | 54.5 | 3,270 | 80.6 | 436 | 43.3–127 |

**S2 — `/items` (one PDO query + JSON)**

| App | RPS | RPM | p50 (ms) | p99 (ms) | RPS min–max |
|---|---:|---:|---:|---:|---:|
| raw | 619 | 37,125 | 10.6 | 133 | 290–806 |
| slim | 393 | 23,562 | 26.1 | 251 | 140–634 |
| polaris | 205 | 12,279 | 47.2 | 204 | 31.8–302 |
| symfony | 214 | 12,822 | 42.8 | 239 | 138–294 |
| laravel | 61.2 | 3,675 | 84.4 | 257 | 14.9–88.3 |

**S3 — `/page` (query + server-side template + HTML)**

| App | RPS | RPM | p50 (ms) | p99 (ms) | RPS min–max |
|---|---:|---:|---:|---:|---:|
| raw | 533 | 31,995 | 12.7 | 247 | 204–867 |
| slim | 352 | 21,090 | 17.9 | 330 | 193–548 |
| polaris | 195 | 11,703 | 52.1 | 163 | 162–234 |
| symfony | 188 | 11,283 | 47.9 | 422 | 122–272 |
| laravel | 50.7 | 3,042 | 91.0 | 424 | 23.2–73.1 |

### `/health` scaling — 3 runs per point

| App | c=1 RPS | c=10 RPS | c=50 RPS | c=1 p50 | c=10 p50 | c=50 p50 | c=50 p99 |
|---|---:|---:|---:|---:|---:|---:|---:|
| raw | 333 | 1,703 | 2,513 | 2.3 ms | 3.8 ms | 13.6 ms | 74 ms |
| slim | 249 | 1,076 | 856 | 3.5 ms | 6.1 ms | 62.8 ms | 420 ms |
| polaris | 54.6 | 224 | 228 | 16.1 ms | 39.1 ms | 197 ms | 549 ms |
| symfony | 58.2 | 395 | 428 | 11.8 ms | 16.5 ms | 104 ms | 270 ms |
| laravel | 34.6 | 54.5 | 74.3 | 13.8 ms | 80.6 ms | 578 ms | 1,230 ms |

The c=50 point is not a capacity win: 10 php-fpm children and a 3-CPU quota
mean requests queue. p99 grows 5–15× while RPS barely moves. The `slim` c=50
value being *below* c=10 is measurement noise on the shared host.

### Relative view

RPS relative to Polaris at c=10 (higher is faster):

| App | S1 health | S2 items | S3 page |
|---|---:|---:|---:|
| raw | 7.6× | 3.0× | 2.7× |
| slim | 4.8× | 1.9× | 1.8× |
| **polaris** | **1.0×** | **1.0×** | **1.0×** |
| symfony | 1.8× | 1.04× | 0.96× |
| laravel | 0.24× | 0.30× | 0.26× |

## Rerun — sequential, one app at a time

Same host, same workload and same php-fpm settings, but each application was
measured in **its own server lifecycle** (`bench/run-sequential.sh`): fresh pool,
fresh opcache, no other app in the same window. Three runs per point, `c=10`,
10 s each, 2 s of warmup. This is the "one by one" mode; it is more exposed to
host drift between apps than the interleaved pass, but it isolates each app's
pool and is what the user asked for after the first campaign.

| App | S1 `/health` RPS (p50) | S2 `/items` RPS (p50) | S3 `/page` RPS (p50) |
|---|---:|---:|---:|
| raw | 1,216 (5.3 ms) | 677 (8.8 ms) | 857 (7.0 ms) |
| slim | 1,099 (5.8 ms) | 512 (12.1 ms) | 516 (11.9 ms) |
| **polaris** | **294 (22.9 ms)** | **255 (25.2 ms)** | **189 (59.6 ms)** |
| symfony | 242 (28.8 ms) | 265 (24.4 ms) | 196 (55.4 ms) |
| laravel | 102 (65.6 ms) | 98 (78.8 ms) | 98 (79.0 ms) |

In requests per minute: Polaris **17,610 / 15,276 / 11,328**; Laravel
**6,150 / 5,898 / 5,868**; Slim **65,916 / 30,696 / 30,942**; Symfony
**14,502 / 15,900 / 11,778**; raw **72,936 / 40,620 / 51,408**.

### Campaign comparison

The same app, same route, two campaigns on the same host:

| App | Interleaved health | Sequential health | Interleaved items | Sequential items |
|---|---:|---:|---:|---:|
| raw | 1,703 | 1,216 | 619 | 677 |
| slim | 1,076 | 1,099 | 393 | 512 |
| polaris | 224 | 294 | 205 | 255 |
| symfony | 395 | 242 | 214 | 265 |
| laravel | 54.5 | 102.5 | 61.2 | 98.3 |

Laravel nearly doubles when it gets a fresh pool (54.5 → 102.5 RPS on
`/health`); Polaris improves ~30 % (224 → 294). Symfony's `/health` moves the
other way (395 → 242) while its `/items` and `/page` stay flat, which is the
clearest sign that the trivial route is the noisiest measurement. The **ranking
does not change**: raw and Slim at the top, Polaris and Symfony together in the
middle, Laravel last. With a ±30 % campaign-to-campaign drift, the honest
statement is the range, not a single RPS.

## Analysis

1. **The kernel is a fixed cost, and it dominates the trivial route.** At one
   connection, p50 is 16.1 ms for Polaris against 3.5 ms for bare Slim: roughly
   **12–13 ms per request** spent in boot, the DI container, the middleware
   chain, the translator and the rest of the kernel. On `/health` that is the
   whole request, hence the 3.7–4.8× gap.
2. **A real query hides most of that gap.** On `/items` and `/page` Polaris and
   Symfony land at the same throughput in both campaigns (205 vs 214 and 195 vs
   188 interleaved; 255 vs 265 and 189 vs 196 sequential). The framework boot is
   still there, but the database and the template add a fixed cost to every app,
   so the ratio compresses.
3. **Twig is not the problem.** Polaris drops from 205 to 195 RPS on the rendered
   page in the interleaved campaign and from 255 to 189 in the sequential one:
   between **0.2 and 1.4 ms per request** for layout, translation and escaping.
   The query costs about the same. If you want to optimise Polaris, look at the
   boot path, not at Twig.
4. **Laravel pays for its default web stack.** With production caches on, file
   sessions and file cache, it is **2–4× slower** than Polaris depending on the
   scenario and the campaign. Its `/health` at c=10 has p50 65–81 ms; at c=50
   p50 is 578 ms and p99 1.2 s. This is the cost of the framework plus
   session/cookie middleware, and it is consistent across passes.
5. **More concurrency does not buy throughput here.** In the scaling campaign,
   from c=10 to c=50 Polaris stays at ~225 RPS and p50 goes from 39 ms to
   197 ms. The pool has 10 workers and the cgroup has 3 CPUs; the extra 40
   connections wait in the accept queue. The right conclusion is "this box
   saturates around 200–400 RPS for a full-stack app", not "Polaris cannot use
   50 connections".
6. **Requests per minute, for the record.** Polaris: **13.5–17.6k rpm** on
   `/health`, **12.3–15.3k** on `/items`, **11.3–11.7k** on `/page`. Raw PHP:
   73k–102k rpm on `/health`. Laravel: 3.0–6.2k rpm. These are conversions of
   the medians above, not a promise about your server.

## Post-mortem — the per-request translation query

The gap against Slim was profiled after the benchmark. The boot was not the
problem: **1.09 ms** total (env 0.17, config 0.11, container 0.07, Twig 0.13,
Slim 0.05, middleware 0.21). The request handler was **8.83 ms**, and most of it
was one query.

`TemplateDataMiddleware` calls `Translator::setLocale()` on every request.
`setLocale()` loaded the language files **and the admin overrides eagerly**, and
the overrides loader opened a new PDO connection and ran:

```sql
SELECT translation_key, value FROM translation_overrides WHERE locale = :locale
```

Measured in isolation on the same host:

| Operation | Median | p90 |
|---|---:|---:|
| New PDO connection + the overrides query | **3.79 ms** | 9.95 ms |
| Reused connection + the query | 1.28 ms | 3.10 ms |

Every request paid it, including `/health` and `/items`, which never translate
anything. That also explains the wild RPS spread in the tables above: the p90 of
a fresh MySQL connection was ~10 ms, so two runs of the same app could differ by
2–3×.

**Fix applied** (`src/Support/Translator.php`): `setLocale()` now only records
the locale and marks the messages as not loaded. `trans()` already called
`ensureLoaded()`; `has()` was updated to do the same. A route that never
translates never opens the database. Regression test:
`TranslatorLocaleTest::testSettingTheLocaleDoesNotLoadOverridesUntilAStringIsNeeded`.
`composer check` passes (197 tests, 528 assertions).

Verification:

- `Com_select` delta over 100 `/health` requests: **0** queries (before: 1 per
  request). Over 50 `/page` requests: ~1 per request, as expected.
- CLI handler, warm: `/health` **0.55 ms** (before 4.17–8.83 ms); `/page`
  **4.23 ms**, which still includes the one overrides query plus Twig.
- HTTP, `c=10`, same noisy host: `/health` **~420 req/s**, p50 ~16.8 ms (before
  ~294 req/s). The remaining gap to bare Slim (~1,100 req/s) is the session
  (`session_start` + file write on every request, ~0.8–1.5 ms) and the kernel's
  middleware/DI/Twig (~0.5–0.8 ms). A full rerun after the fix is pending.

The tables in this file are **pre-fix** for Polaris. Two fixes came out of the
profiling:

1. `setLocale()` is lazy, so a route that never translates makes zero queries.
2. `TranslationRepository` reads the overrides through the file cache and
   invalidates on every write. The first request after a write pays the query;
   the next ones read `var/cache` (no connection). Verified over HTTP: the home
   page went from 9 selects on the first request to 1 and then 0; `/page` settles
   at 1 select, which is its own `bench_items` query. Tests:
   `TranslationOverridesCacheTest` (read-through + invalidation on set/delete/by
   id) and the lazy-load test in `TranslatorLocaleTest`; `composer check` passes
   with 200 tests.

What remains is the session (`session_start` + file write on every request,
~0.8–1.5 ms) and the kernel's middleware/DI/Twig (~0.5–0.8 ms). Deferring
`session_start()` on stateless routes is the next candidate; auth, flash, CSRF
and locale are why the session exists, so removing it outright would turn
Polaris into a micro-framework.

### Post-fix rerun — 2026-12-04 23:25

Full sequential protocol, quiet host (load 1.52), Polaris sessions and cache
cleared first:

| Polaris | Before | After |
|---|---:|---:|
| `/health` | 293.5 | 222.3 |
| `/items` | 254.6 | 197.3 |
| `/page` | 188.8 | 165.7 |

The end-to-end numbers did **not** improve, and the reason is the benchmark,
not the fix: `wrk` sends no cookies, so every request creates a new PHP session.
The session directory grew to **34,255 files** during the Polaris block. Raw and
Slim have no session and improved in the same run (+123 % and +16 % on
`/health`), so the host was not slower; the Polaris `/health` number is
measuring session file I/O, not the kernel.

Controlled A/B on the same FPM, **sessions disabled in both variants**, c=10,
3 runs each:

| Polaris `/health` | RPS median | p50 |
|---|---:|---:|
| pre-fix (`b9ac287`, eager + SELECT) | 257.9 | 29.1 ms |
| fixed (lazy + cached) | **451.6** | **14.9 ms** |

**+75 % RPS and −49 % p50** from the fix alone. Combined with the 0-query result
and the CLI handler going from 4.17–8.83 ms to 0.55 ms, the change does what it
was supposed to do. The full `/health` benchmark needs a returning-user cookie,
or sessions disabled across all apps, before it can be used to compare kernels;
until then, treat its Polaris numbers as a session worst case.

### Post-fix interleaved comparison — 2026-12-04 23:56

All five apps in the same window, 3 reps, c=10, 10 s each. Polaris and Laravel
session directories were cleared first; host load was 1.23 at the start. The
idle-host rerun below is the table the README quotes; this pass is kept as the
noisier counterpart.

| App | `/health` | `/items` | `/page` |
|---|---:|---:|---:|
| raw | 1,744 | 862 | 836 |
| slim | 831 | 603 | 630 |
| **polaris** | **301** | **197** | **200** |
| symfony | 349 | 207 | 292 |
| laravel | 62.1 | 84.2 | 101 |

RPS medians. p50: Polaris **25.0 / 51.5 / 46.8 ms**; Laravel **123 / 87.1 /
92.0 ms**.

Ratios with Polaris = 1:

| App | `/health` | `/items` | `/page` |
|---|---:|---:|---:|
| raw | 5.8× | 4.4× | 4.2× |
| slim | 2.8× | 3.1× | 3.2× |
| symfony | 1.16× | 1.05× | 1.46× |
| laravel | 0.21× | 0.43× | 0.51× |

In the other direction: Polaris is **4.9× faster than Laravel on `/health`,
2.3× on `/items` and 2.0× on `/page`**, and within 1.05–1.46× of Symfony.
Symfony's edge on `/health` is mostly its lazy session: Polaris starts a session
on every request, Symfony only when the app touches it. That is the next kernel
optimization, not a benchmark error.

The spread is still wide (Polaris `/health` 93.6–409.6; raw 1,158–2,628) because
the shared host warmed up during the run. Medians, not peaks. The controlled A/B
in the previous section remains the clean measurement of the translation fix.

### Idle-host interleaved rerun — 2026-12-05 07:26

Same protocol, host load **0.98**, Polaris and Laravel sessions cleared first.
This is the cleanest full comparison so far and the one the README quotes.

| App | `/health` | `/items` | `/page` |
|---|---:|---:|---:|
| raw | 1,540 | 525 | 487 |
| slim | 968 | 521 | 287 |
| **polaris** | **334** | **232** | **242** |
| symfony | 333 | 248 | 147 |
| laravel | 151 | 122 | 65.1 |

RPS medians. p50: Polaris **22.4 / 34.8 / 29.2 ms**; Laravel **69.0 / 77.3 /
95.6 ms**.

Ratios with Polaris = 1:

| App | `/health` | `/items` | `/page` |
|---|---:|---:|---:|
| raw | 4.6× | 2.3× | 2.0× |
| slim | 2.9× | 2.3× | 1.19× |
| symfony | 1.00× | 1.07× | 0.61× |
| laravel | 0.45× | 0.53× | 0.27× |

In the other direction: Polaris is **2.2× faster than Laravel on `/health`,
1.9× on `/items` and 3.7× on `/page`**; it is at parity with Symfony on JSON
and **1.6× faster on the rendered page**. The page scenario is where the
kernel's fixed cost is amortised: Polaris is within 16 % of bare Slim there,
against 2.9× on the trivial JSON route.

The session caveat still applies (Polaris and Laravel start one; Symfony's is
lazy), and run-to-run variance is real: the previous interleaved pass had
Polaris at 301/197/200 and Laravel at 62/84/101. Treat the pairs as the same
order of magnitude, not as exact multipliers.

## What this does not prove

- **It is not a capacity number for production.** One host, loopback, no TLS,
  no CDN, no reverse proxy, no network, a shared MariaDB, and a noisy 3-vCPU
  cgroup. A real deployment changes every absolute value.
- **It is not a Laravel/Symfony verdict.** Both were configured for production
  (caches on), but a real Laravel app with Redis, Octane or a tuned opcache
  preload will move. The comparison is "default production configuration on the
  same box", nothing more.
- **It is not a cold-start benchmark.** OPcache and templates were warm. Cold
  start is a separate, useful measurement: restart php-fpm and issue one
  request per app.
- **It does not isolate the kernel's parts.** To know whether the 12 ms are
  PHP-DI, the middleware chain or the translator, profile one request with
  Xdebug/SPX or remove middleware one at a time. The current result only says
  the fixed cost exists and is large relative to bare Slim.
- **The CPU column is not trustworthy on this host.** `/proc/stat` is
  host-wide and the container shares the machine; the recorded 150–195 %
  includes other tenants. It was left out of the tables for that reason.

## Reproduce

```bash
# one-time: packages, database, five apps under bench/.work/
bench/setup.sh

# default matrix: c=10, 3 reps, all scenarios, apps interleaved
bench/run.sh

# the same, one app at a time, with a fresh pool per app
bench/run-sequential.sh

# the scaling curve used above
BENCH_SCENARIOS=health BENCH_CONC=1,10,50 BENCH_REPS=3 bench/run.sh
```

`setup.sh`, `run.sh` and `run-sequential.sh` were validated end-to-end on the
sequential rerun of 2026-12-04 20:31, from a clean `bench/.work/`. The first
campaign was assembled by hand before those scripts existed; it is kept because
it is the interleaved counterpart, not because it used a different stack.
Treat this file as the reference output, not as a guarantee that today's
Composer resolves the same Laravel/Symfony versions.

## Raw data

| File | Contents |
|---|---|
| [`results/2026-12-04-c10-block.csv`](results/2026-12-04-c10-block.csv) | c=10, block-ordered pass, 3 reps, 10 s |
| [`results/2026-12-04-c10-interleaved.csv`](results/2026-12-04-c10-interleaved.csv) | c=10, interleaved pass, 3 reps, 8 s |
| [`results/2026-12-04-c10-6runs.csv`](results/2026-12-04-c10-6runs.csv) | merged medians for the three tables above |
| [`results/2026-12-04-health-scaling.csv`](results/2026-12-04-health-scaling.csv) | c=1 and c=50, 3 reps, 10 s |
| [`results/2026-12-04-health-scaling-medians.csv`](results/2026-12-04-health-scaling-medians.csv) | medians for the scaling table |
| [`results/sequential-20261204T203134/`](results/sequential-20261204T203134/) | sequential campaign: `median-all.csv` plus per-app raw and median CSVs |
