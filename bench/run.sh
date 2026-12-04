#!/usr/bin/env bash
#
# Start nginx + php-fpm for the five benchmark apps and run the matrix.
#
#   bench/run.sh            # run the default matrix (c=10, 3 reps) and stop
#   bench/run.sh --keep     # leave the servers running for manual wrk/curl
#
# Environment (same DB values as setup.sh):
#   BENCH_WORK         build directory (default: bench/.work)
#   BENCH_PORT_BASE    first port; apps use +1..+5 (default 9080)
#   BENCH_FPM_PORT     php-fpm listen port (default 9000)
#   BENCH_FPM_BIN      override the php-fpm binary
#   BENCH_FPM_CHILDREN default 10
#   BENCH_DB_*         database connection
#   BENCH_CONC / BENCH_SCENARIOS / BENCH_DUR / BENCH_WARM / BENCH_REPS
#                      forwarded to matrix.py
#
set -euo pipefail

BENCH_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK="${BENCH_WORK:-$BENCH_DIR/.work}"
RUN_DIR="${BENCH_RUN_DIR:-$BENCH_DIR/run}"
PORT_BASE="${BENCH_PORT_BASE:-9080}"
FPM_PORT="${BENCH_FPM_PORT:-9000}"
FPM_CHILDREN="${BENCH_FPM_CHILDREN:-10}"
KEEP=0
[[ "${1:-}" == "--keep" ]] && KEEP=1

say() { printf '\n==> %s\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

[[ -f "$WORK/polaris/vendor/autoload.php" ]] || die "run bench/setup.sh first (no $WORK/polaris)"

command -v nginx >/dev/null 2>&1 || die "nginx is not installed"
command -v wrk >/dev/null 2>&1 || die "wrk is not installed (apt-get install wrk)"
command -v curl >/dev/null 2>&1 || die "curl is not installed"

FPM_BIN="${BENCH_FPM_BIN:-}"
if [[ -z "$FPM_BIN" ]]; then
    for candidate in "php-fpm$(php -r 'echo PHP_MAJOR_VERSION . "." . PHP_MINOR_VERSION;')" php-fpm; do
        if command -v "$candidate" >/dev/null 2>&1; then
            FPM_BIN="$candidate"
            break
        fi
    done
fi
[[ -n "$FPM_BIN" ]] || die "php-fpm not found; set BENCH_FPM_BIN"

# php-fpm refuses to run a root pool unless -R is passed. In a throwaway VM or
# container running as root is the least surprising option; otherwise run as the
# current user and make sure .work/ is writable by it.
FPM_ARGS=()
USER_BLOCK=""
NGINX_USER_LINE=""
if [[ "${EUID}" -eq 0 ]]; then
    FPM_ARGS+=(-R)
    USER_BLOCK=$'user = root\ngroup = root'
    NGINX_USER_LINE="user root;"
fi

export BENCH_DB_HOST="${BENCH_DB_HOST:-127.0.0.1}"
export BENCH_DB_PORT="${BENCH_DB_PORT:-3306}"
export BENCH_DB_NAME="${BENCH_DB_NAME:-polaris_bench}"
export BENCH_DB_USER="${BENCH_DB_USER:-root}"
export BENCH_DB_PASS="${BENCH_DB_PASS:-}"

mkdir -p "$RUN_DIR"/{client_body,proxy,fastcgi,uwsgi,scgi}

# Refuse to start on top of an existing process: the numbers would be garbage.
for offset in 1 2 3 4 5; do
    port=$((PORT_BASE + offset))
    if (exec 3<>"/dev/tcp/127.0.0.1/$port") 2>/dev/null; then
        exec 3>&- 2>/dev/null || true
        die "port $port is already in use (stop the other server or set BENCH_PORT_BASE)"
    fi
done
if (exec 3<>"/dev/tcp/127.0.0.1/$FPM_PORT") 2>/dev/null; then
    exec 3>&- 2>/dev/null || true
    die "php-fpm port $FPM_PORT is already in use (set BENCH_FPM_PORT)"
fi

say "Writing $RUN_DIR/php-fpm.conf"
cat > "$RUN_DIR/php-fpm.conf" <<CONF
[global]
error_log = $RUN_DIR/php-fpm.log
daemonize = no

[www]
$USER_BLOCK
listen = 127.0.0.1:$FPM_PORT
pm = static
pm.max_children = $FPM_CHILDREN
pm.max_requests = 0
catch_workers_output = yes
clear_env = no
php_admin_value[memory_limit] = 256M
php_admin_value[display_errors] = 0
php_admin_value[error_log] = $RUN_DIR/php-error.log
php_admin_flag[log_errors] = on
CONF

say "Writing $RUN_DIR/nginx.conf"
cat > "$RUN_DIR/nginx.conf" <<CONF
daemon off;
$NGINX_USER_LINE
worker_processes 4;
pid $RUN_DIR/nginx.pid;
error_log $RUN_DIR/nginx-error.log warn;
events { worker_connections 4096; }
http {
    default_type application/octet-stream;
    access_log off;
    sendfile on;
    tcp_nopush on;
    keepalive_timeout 65;
    client_body_temp_path $RUN_DIR/client_body;
    proxy_temp_path $RUN_DIR/proxy;
    fastcgi_temp_path $RUN_DIR/fastcgi;
    uwsgi_temp_path $RUN_DIR/uwsgi;
    scgi_temp_path $RUN_DIR/scgi;

    # \$document_root is taken from each server block below.
$(for pair in "1:raw:raw" "2:slim:slim/public" "3:polaris:polaris" "4:laravel:laravel/public" "5:symfony:symfony/public"; do
    offset="${pair%%:*}"; rest="${pair#*:}"; dir="${rest%%:*}"; root="${rest#*:}"
    port=$((PORT_BASE + offset))
    cat <<SERVER

    server {
        listen 127.0.0.1:$port;
        root $WORK/$root;
        index index.php;
        location / { try_files \$uri /index.php?\$query_string; }
        location ~ \\.php\$ {
            fastcgi_pass 127.0.0.1:$FPM_PORT;
            fastcgi_param SCRIPT_FILENAME \$document_root\$fastcgi_script_name;
            fastcgi_param REQUEST_METHOD \$request_method;
            fastcgi_param QUERY_STRING \$query_string;
            fastcgi_param REQUEST_URI \$request_uri;
            fastcgi_param SERVER_PROTOCOL \$server_protocol;
            fastcgi_param CONTENT_TYPE \$content_type;
            fastcgi_param CONTENT_LENGTH \$content_length;
            fastcgi_param REMOTE_ADDR \$remote_addr;
            fastcgi_param SERVER_NAME \$server_name;
            fastcgi_param SERVER_PORT \$server_port;
            fastcgi_param HTTP_HOST \$http_host;
            fastcgi_param HTTPS \$https if_not_empty;
            fastcgi_param HTTP_PROXY "";
        }
    }
SERVER
done)
}
CONF

say "Starting $FPM_BIN on 127.0.0.1:$FPM_PORT"
"$FPM_BIN" -F "${FPM_ARGS[@]}" -y "$RUN_DIR/php-fpm.conf" \
    -d opcache.enable=1 \
    -d opcache.enable_cli=0 \
    -d opcache.validate_timestamps=0 \
    -d opcache.memory_consumption=256 \
    -d opcache.max_accelerated_files=20000 \
    -d opcache.jit=off \
    >"$RUN_DIR/fpm-stdout.log" 2>&1 &
FPM_PID=$!

say "Starting nginx on 127.0.0.1:$PORT_BASE..$((PORT_BASE + 5))"
nginx -c "$RUN_DIR/nginx.conf" -p "$RUN_DIR" >"$RUN_DIR/nginx-stdout.log" 2>&1 &
NGINX_PID=$!

cleanup() {
    if [[ "$KEEP" -eq 0 ]]; then
        kill "$NGINX_PID" "$FPM_PID" 2>/dev/null || true
        wait "$NGINX_PID" "$FPM_PID" 2>/dev/null || true
    fi
}
trap cleanup EXIT

say "Waiting for the five apps to answer /health"
for offset in 1 2 3 4 5; do
    port=$((PORT_BASE + offset))
    ready=0
    for _ in $(seq 1 100); do
        if curl -fsS -o /dev/null "http://127.0.0.1:$port/health" 2>/dev/null; then
            ready=1
            break
        fi
        sleep 0.2
    done
    [[ "$ready" -eq 1 ]] || die "app on port $port did not start (see $RUN_DIR/nginx-error.log and php-error.log)"
done

say "Warming up (5s per app, 10 connections)"
for offset in 1 2 3 4 5; do
    wrk -t2 -c10 -d5s "http://127.0.0.1:$((PORT_BASE + offset))/health" >/dev/null 2>&1 || true
done

say "Running the matrix (this is the long part)"
BENCH_PORT_BASE="$PORT_BASE" python3 "$BENCH_DIR/matrix.py"

if [[ "$KEEP" -eq 1 ]]; then
    say "Servers left running. php-fpm pid=$FPM_PID nginx pid=$NGINX_PID"
    say "Stop them with: kill $NGINX_PID $FPM_PID"
fi
