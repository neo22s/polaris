#!/usr/bin/env bash
#
# Build the benchmark applications under bench/.work/.
#
# One-time step. It creates a database, copies the Polaris starter and kernel,
# and installs Laravel and Symfony with Composer. Re-running it wipes .work/
# and rebuilds everything from scratch.
#
# Requirements (see README.md): PHP 8.1+, Composer, mysql client, python3,
# and a reachable MySQL/MariaDB. It does NOT install system packages.
#
# Environment:
#   BENCH_WORK       build directory (default: bench/.work)
#   BENCH_DB_HOST    default 127.0.0.1
#   BENCH_DB_PORT    default 3306
#   BENCH_DB_NAME    default polaris_bench
#   BENCH_DB_USER    default root
#   BENCH_DB_PASS    default empty
#   BENCH_PORT_BASE  default 9080 (used to write APP_URL in the Polaris .env)
#   PHP_BIN          default php
#   COMPOSER_BIN     default composer
#
set -euo pipefail

BENCH_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$BENCH_DIR/.." && pwd)"
WORK="${BENCH_WORK:-$BENCH_DIR/.work}"

DB_HOST="${BENCH_DB_HOST:-127.0.0.1}"
DB_PORT="${BENCH_DB_PORT:-3306}"
DB_NAME="${BENCH_DB_NAME:-polaris_bench}"
DB_USER="${BENCH_DB_USER:-root}"
DB_PASS="${BENCH_DB_PASS:-}"
PORT_BASE="${BENCH_PORT_BASE:-9080}"

PHP_BIN="${PHP_BIN:-php}"
COMPOSER_BIN="${COMPOSER_BIN:-composer}"

say() { printf '\n==> %s\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

for cmd in "$PHP_BIN" "$COMPOSER_BIN" mysql python3; do
    command -v "$cmd" >/dev/null 2>&1 || die "missing command: $cmd (see bench/README.md)"
done
[[ -f "$REPO_ROOT/starter/index.php" ]] || die "run this from the Polaris repository (starter/ not found)"
[[ -f "$REPO_ROOT/database/upgrades/00000000000001_core.sql" ]] || die "core schema not found"

MYSQL=(mysql -h"$DB_HOST" -P"$DB_PORT" -u"$DB_USER")
if [[ -n "$DB_PASS" ]]; then
    MYSQL+=("-p$DB_PASS")
fi

export COMPOSER_ALLOW_SUPERUSER=1
export COMPOSER_NO_INTERACTION=1

say "Database $DB_NAME on $DB_HOST:$DB_PORT"
"${MYSQL[@]}" -e "CREATE DATABASE IF NOT EXISTS \`$DB_NAME\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"
"${MYSQL[@]}" "$DB_NAME" < "$REPO_ROOT/database/upgrades/00000000000001_core.sql"
"${MYSQL[@]}" "$DB_NAME" < "$BENCH_DIR/db/bench_items.sql"
"${MYSQL[@]}" "$DB_NAME" -Nse "SELECT COUNT(*) FROM bench_items;" \
    | grep -qx 1000 || die "bench_items should have 1000 rows"

say "Fresh build in $WORK"
rm -rf "$WORK"
mkdir -p "$WORK"

# --- Polaris ---------------------------------------------------------------
say "Polaris: starter + kernel"
cp -a "$REPO_ROOT/starter" "$WORK/polaris"
mkdir -p "$WORK/polaris/kernel"
cp -a "$REPO_ROOT/src" "$REPO_ROOT/config" "$REPO_ROOT/resources" "$WORK/polaris/kernel/"
cp "$BENCH_DIR/apps/polaris/BenchController.php" "$WORK/polaris/app/Controllers/BenchController.php"
cp "$BENCH_DIR/apps/polaris/bench.twig" "$WORK/polaris/resources/views/bench.twig"

python3 - "$WORK/polaris/app/routes.php" <<'PY'
import sys

path = sys.argv[1]
source = open(path, encoding="utf-8").read()
anchor = "    $app->get('/', HomeController::class . ':index')->setName('home');"
if anchor not in source:
    sys.exit("routes.php anchor not found; update bench/setup.sh")

imports = "use App\\Controllers\\AuthController;"
if imports not in source:
    sys.exit("routes.php import anchor not found")

source = source.replace(imports, imports + "\nuse App\\Controllers\\BenchController;", 1)
routes = (
    anchor
    + "\n    $app->get('/health', BenchController::class . ':health');"
    + "\n    $app->get('/items', BenchController::class . ':items');"
    + "\n    $app->get('/page', BenchController::class . ':page');"
)
source = source.replace(anchor, routes, 1)
open(path, "w", encoding="utf-8").write(source)
PY

cat > "$WORK/polaris/.env" <<ENV
APP_NAME=Bench
APP_ENV=production
APP_DEBUG=false
APP_URL=http://127.0.0.1:$((PORT_BASE + 3))
LOCALES=en
DB_HOST=$DB_HOST
DB_PORT=$DB_PORT
DB_DATABASE=$DB_NAME
DB_USERNAME=$DB_USER
DB_PASSWORD=$DB_PASS
DB_PERSISTENT=false
CACHE_ENABLED=true
ENV

( cd "$WORK/polaris" && "$COMPOSER_BIN" install --no-dev --prefer-dist --quiet )
[[ -f "$WORK/polaris/vendor/autoload.php" ]] || die "Polaris vendor/autoload.php was not installed"

# --- raw PHP + Slim --------------------------------------------------------
say "raw PHP and Slim (Slim reuses Polaris's vendor)"
mkdir -p "$WORK/raw" "$WORK/slim/public" "$WORK/slim/templates" "$WORK/slim/var/cache/twig"
cp "$BENCH_DIR/apps/raw/index.php" "$WORK/raw/index.php"
cp "$BENCH_DIR/apps/slim/public/index.php" "$WORK/slim/public/index.php"
cp "$BENCH_DIR/apps/slim/templates/bench.twig" "$WORK/slim/templates/bench.twig"

# --- Laravel ---------------------------------------------------------------
say "Laravel (composer create-project; this takes a couple of minutes)"
"$COMPOSER_BIN" create-project laravel/laravel "$WORK/laravel" --prefer-dist --no-interaction --quiet
cp "$BENCH_DIR/apps/laravel/web.php" "$WORK/laravel/routes/web.php"
cp "$BENCH_DIR/apps/laravel/bench.blade.php" "$WORK/laravel/resources/views/bench.blade.php"

envset() {
    python3 "$BENCH_DIR/tools/envset.py" "$1" "$2" "$3"
}

envset "$WORK/laravel/.env" APP_ENV production
envset "$WORK/laravel/.env" APP_DEBUG false
envset "$WORK/laravel/.env" APP_URL "http://127.0.0.1:$((PORT_BASE + 4))"
envset "$WORK/laravel/.env" DB_CONNECTION mysql
envset "$WORK/laravel/.env" DB_HOST "$DB_HOST"
envset "$WORK/laravel/.env" DB_PORT "$DB_PORT"
envset "$WORK/laravel/.env" DB_DATABASE "$DB_NAME"
envset "$WORK/laravel/.env" DB_USERNAME "$DB_USER"
envset "$WORK/laravel/.env" DB_PASSWORD "$DB_PASS"
envset "$WORK/laravel/.env" SESSION_DRIVER file
envset "$WORK/laravel/.env" CACHE_STORE file
envset "$WORK/laravel/.env" CACHE_DRIVER file
envset "$WORK/laravel/.env" QUEUE_CONNECTION sync

( cd "$WORK/laravel" && "$PHP_BIN" artisan optimize:clear >/dev/null 2>&1 || true )
( cd "$WORK/laravel" && "$PHP_BIN" artisan optimize >/dev/null )
( cd "$WORK/laravel" && "$PHP_BIN" artisan key:generate --force >/dev/null 2>&1 || true )
( cd "$WORK/laravel" && "$PHP_BIN" artisan optimize >/dev/null )

# --- Symfony ---------------------------------------------------------------
say "Symfony (composer create-project + twig-bundle)"
"$COMPOSER_BIN" create-project symfony/skeleton "$WORK/symfony" --prefer-dist --no-interaction --quiet
( cd "$WORK/symfony" && "$COMPOSER_BIN" require symfony/twig-bundle --no-interaction --quiet )

mkdir -p "$WORK/symfony/src/Controller" "$WORK/symfony/templates"
cp "$BENCH_DIR/apps/symfony/BenchController.php" "$WORK/symfony/src/Controller/BenchController.php"
cp "$BENCH_DIR/apps/symfony/bench.html.twig" "$WORK/symfony/templates/bench.html.twig"

cat > "$WORK/symfony/config/routes.yaml" <<'YAML'
controllers:
    resource:
        path: ../src/Controller/
        namespace: App\Controller
    type: attribute
YAML

APP_SECRET="$("$PHP_BIN" -r 'echo bin2hex(random_bytes(16));')"
envset "$WORK/symfony/.env" APP_ENV prod
envset "$WORK/symfony/.env" APP_DEBUG 0
envset "$WORK/symfony/.env" APP_SECRET "$APP_SECRET"
rm -f "$WORK/symfony/.env.local" "$WORK/symfony/.env.local.php"

( cd "$WORK/symfony" && "$PHP_BIN" bin/console cache:clear --env=prod --no-debug >/dev/null )
( cd "$WORK/symfony" && "$PHP_BIN" bin/console cache:warmup --env=prod --no-debug >/dev/null )

# --- Versions --------------------------------------------------------------
say "Recording versions in $WORK/versions.txt"
{
    echo "polaris: $(tr -d '[:space:]' < "$REPO_ROOT/VERSION")"
    echo "php: $("$PHP_BIN" -r 'echo PHP_VERSION;')"
    echo "composer: $("$COMPOSER_BIN" --version 2>/dev/null | head -1)"
    echo "slim: $(cd "$WORK/polaris" && "$COMPOSER_BIN" show slim/slim --no-ansi 2>/dev/null | awk '/^versions/{print $NF}')"
    echo "laravel: $(cd "$WORK/laravel" && "$PHP_BIN" artisan --version 2>/dev/null)"
    echo "symfony: $(cd "$WORK/symfony" && "$PHP_BIN" bin/console --version 2>/dev/null | head -1)"
    echo "mysql: $(mysql -h"$DB_HOST" -P"$DB_PORT" -u"$DB_USER" ${DB_PASS:+-p"$DB_PASS"} -Nse 'SELECT VERSION();' 2>/dev/null || echo unknown)"
} > "$WORK/versions.txt"

say "Done. Next: bench/run.sh"
