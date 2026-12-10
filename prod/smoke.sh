#!/bin/bash
set -euo pipefail

# Smoke test of one production image, before it is published.
#
#   ./prod/smoke.sh laserstack/app-prod:8.5 8.5
#
# It starts the container the way a deployment starts it, with a read-only
# application mount, and asks the container about itself.
#
# What it proves:
#
#   - the container runs as the app user, and nginx and php-fpm run as it too
#   - nginx answers on 8080 and reaches php-fpm, so the app runs
#   - the PHP version is the series of the directory
#   - xdebug is not loaded, and the workstation tools are not installed
#   - the vhost refuses dotfiles and caches static files
#   - runit restarts a service that dies
#   - the image carries its own inventory

if [ "$#" -ne 2 ]; then
  echo "usage: $(basename "$0") <image> <php series>, for example: $(basename "$0") laserstack/app-prod:8.5 8.5" >&2
  exit 2
fi

image="$1"
series="$2"
name="laserstack-prod-smoke-$$-$RANDOM"
app_dir="$(mktemp -d "${TMPDIR:-/tmp}/laserstack-prod-smoke.XXXXXX")"

cleanup() {
  docker rm --force "$name" >/dev/null 2>&1 || true
  rm -rf "$app_dir"
}
trap cleanup EXIT

fail() { echo "smoke: $image: $*" >&2; exit 1; }
ok() { printf '  ok  %s\n' "$*"; }

mkdir -p "$app_dir/public/assets"
cat > "$app_dir/public/index.php" <<'PHP'
<?php
header('Content-Type: application/json');
echo json_encode([
    'php'        => PHP_VERSION,
    'https'      => $_SERVER['HTTPS'] ?? '',
    'env'        => getenv('SMOKE_ENV'),
    'expose_php' => ini_get('expose_php'),
    'ext'        => get_loaded_extensions(),
]);
PHP
printf 'body { color: #333; }\n' > "$app_dir/public/assets/app.css"
printf 'APP_KEY=secret\n' > "$app_dir/.env"
# uid 10001 of the container reads the mount, and writes nothing to it
chmod -R a+rX "$app_dir"

echo "smoke: $image (php $series)"

docker run --detach --name "$name" \
  --publish 127.0.0.1::8080 \
  --env SMOKE_ENV=visible \
  --volume "$app_dir:/var/www/app:ro" \
  "$image" >/dev/null || fail "the container does not start"

# nginx and php-fpm need a moment. The vhost is the default server, so a
# request to the published port reaches the app without a Host header.
host_port="$(docker port "$name" 8080/tcp | head -n1 | sed 's/.*://')"
[ -n "$host_port" ] || fail "the container publishes no port 8080"

body=""
for _ in $(seq 1 30); do
  sleep 1
  body="$(curl -fsS "http://127.0.0.1:$host_port/" 2>/dev/null || true)"
  [ -n "$body" ] && break
  docker inspect --format '{{.State.Running}}' "$name" 2>/dev/null | grep -q true \
    || fail "the container exited: $(docker logs "$name" 2>&1 | tail -n 5)"
done
[ -n "$body" ] || fail "nginx does not answer on 8080: $(docker logs "$name" 2>&1 | tail -n 5)"
ok "nginx reaches php-fpm and answers"

printf '%s' "$body" | grep -q "\"php\":\"$series\." \
  || fail "php is not $series: $body"
ok "php $series comes from the directory $series"

printf '%s' "$body" | grep -q '"env":"visible"' \
  || fail "php-fpm does not see the container environment: $body"
ok "the container environment reaches php-fpm"

printf '%s' "$body" | grep -q '"expose_php":""' \
  || fail "the response announces the PHP version: $body"
ok "expose_php is off"

printf '%s' "$body" | grep -qi '"xdebug"' \
  && fail "xdebug is loaded"
ok "xdebug is not loaded"

# The PHP surface of the production image is the one of the dev image of the
# same series, minus xdebug: a missing extension here is a difference between
# the two images that no other check would see.
for ext in mbstring intl gd pdo_mysql pdo_pgsql mysqli zip xsl sodium pcntl json redis memcached; do
  printf '%s' "$body" | grep -q "\"$ext\"" || fail "the extension $ext is not loaded"
done
ok "mbstring, intl, gd, pdo_mysql, pdo_pgsql, mysqli, zip, xsl, sodium, pcntl, json, redis and memcached are loaded"

uid="$(docker exec "$name" id -u 2>/dev/null || true)"
[ "$uid" = "10001" ] || fail "the container runs as uid '$uid', not 10001"
ok "the container runs as uid 10001"

users="$(docker exec "$name" ps -o user,args 2>/dev/null | awk 'NR>1 {print $1}' | sort -u | tr '\n' ' ')"
case "$users" in
  "app ") ok "every process runs as app" ;;
  *) fail "a process runs as another user: $users" ;;
esac

# less and nc are busybox applets and are always present: not in the list
for tool in composer phpunit node npm yarn git vim sudo mysql psql; do
  if docker exec "$name" sh -c "command -v $tool" >/dev/null 2>&1; then
    fail "$tool is installed"
  fi
done
ok "no composer, phpunit, node, npm, yarn, git, vim, sudo, mysql or psql"

code="$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$host_port/.env")"
[ "$code" = "403" ] || fail "GET /.env answers $code, not 403"
ok "the vhost refuses dotfiles"

cache="$(curl -s -D - -o /dev/null "http://127.0.0.1:$host_port/assets/app.css" | tr -d '\r' | sed -n 's/^[Cc]ache-[Cc]ontrol: //p')"
printf '%s' "$cache" | grep -q 'max-age=2592000' \
  || fail "a static file has Cache-Control '$cache'"
ok "static files are cached ($cache)"

# runit is PID 1: kill the php-fpm master and the service must come back.
docker exec "$name" sh -c 'kill -TERM $(pgrep -f "php-fpm: master" | head -n1)' 2>/dev/null \
  || fail "cannot signal the php-fpm master"
back=""
for _ in $(seq 1 15); do
  sleep 1
  if docker exec "$name" pgrep -f 'php-fpm: master' >/dev/null 2>&1; then back=1; break; fi
done
[ -n "$back" ] || fail "runit did not restart php-fpm"
code="$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$host_port/")"
[ "$code" = "200" ] || fail "the app answers $code after the restart"
ok "runit restarts php-fpm"

inventory="$(docker exec "$name" cat /etc/laserstack/versions.txt 2>/dev/null)" || true
[ -n "$inventory" ] || fail "the image carries no /etc/laserstack/versions.txt"
printf '%s\n' "$inventory" | grep -qx "php $(docker exec "$name" php -r 'echo PHP_VERSION;')" \
  || fail "the inventory disagrees with php: $(printf '%s' "$inventory" | tr '\n' ' ')"
docker exec "$name" test -s /etc/laserstack/packages.txt || fail "the image carries no packages.txt"
ok "the image carries its own inventory"
printf '%s\n' "$inventory" | sed 's/^/      /'

bytes="$(docker image inspect --format '{{.Size}}' "$image")"
ok "image size: $(awk -v b="$bytes" 'BEGIN {printf "%.0f MB", b/1048576}')"

echo "smoke: $image is usable"
