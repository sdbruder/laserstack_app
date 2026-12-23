#!/bin/bash
set -euo pipefail

# Smoke test of a separate Octane image, before it is published.
#
#   ./octane/smoke.sh laserstack/octane:8.5 8.5
#
# It proves what the container needs to start Octane servers from
# config/octane/start.sh: bash, the busybox tools of the runner, the FrankenPHP
# server, its PHP CLI of the right series, and the extensions Laravel needs to
# boot and talk to the databases and caches of the stack.

if [ "$#" -ne 2 ]; then
  echo "usage: $(basename "$0") <image> <php-series>, for example: $(basename "$0") laserstack/octane:8.5 8.5" >&2
  exit 2
fi

image="$1"
series="$2"
fail() { echo "smoke: $image: $*" >&2; exit 1; }
ok() { printf '  ok  %s\n' "$*"; }
run() { docker run --rm "$image" "$@"; }

echo "smoke: $image (PHP $series)"

inventory="$(run cat /etc/laserstack/versions.txt 2>/dev/null)" || fail "the image has no /etc/laserstack/versions.txt"
frankenphp_version="$(printf '%s\n' "$inventory" | sed -n 's/^frankenphp //p')"
[ -n "$frankenphp_version" ] || fail "the inventory has no frankenphp line"
php_version="$(printf '%s\n' "$inventory" | sed -n 's/^php //p')"
[ -n "$php_version" ] || fail "the inventory has no php line"

frankenphp_out="$(run frankenphp version 2>&1)" || fail "frankenphp does not run: $frankenphp_out"
printf '%s\n' "$frankenphp_out" | grep -q "v$frankenphp_version" \
  || fail "frankenphp runs as '$frankenphp_out', the inventory says $frankenphp_version"
printf '%s\n' "$frankenphp_out" | grep -q "PHP $php_version" \
  || fail "frankenphp runs as '$frankenphp_out', the inventory says PHP $php_version"
ok "frankenphp $frankenphp_version with PHP $php_version runs and the inventory agrees"

actual_php="$(run php -r 'echo PHP_VERSION;' 2>/dev/null)" || fail "php does not run"
case "$actual_php" in
  "$series".*) ok "php $actual_php is the PHP of the series" ;;
  *) fail "php is '$actual_php', expected PHP $series" ;;
esac
[ "$actual_php" = "$php_version" ] \
  || fail "php runs $actual_php, the inventory says $php_version"
embedded_php="$(run frankenphp php-cli -r 'echo PHP_VERSION;' 2>/dev/null)" || fail "frankenphp php-cli does not run"
[ "$embedded_php" = "$php_version" ] \
  || fail "frankenphp php-cli runs PHP $embedded_php, the inventory says $php_version"

modules="$(run php -m)"
missing=""
for extension in pdo_mysql pdo_pgsql redis memcached intl gd zip xsl sodium pcntl openssl mbstring mysqli; do
  printf '%s\n' "$modules" | grep -qix "$extension" || missing="$missing $extension"
done
printf '%s\n' "$modules" | grep -qix 'Zend OPcache' || missing="$missing opcache"
[ -z "$missing" ] || fail "the PHP of the image does not load:$missing"
ok "the Laravel extensions are loaded"

if ! run bash -c 'command -v setsid grep awk sed tr date basename mkdir sleep >/dev/null' >/dev/null 2>&1; then
  missing=""
  for tool in setsid grep awk sed tr date basename mkdir sleep; do
    run bash -c "command -v $tool >/dev/null" >/dev/null 2>&1 || missing="$missing $tool"
  done
  fail "the runner needs tools the image lacks:$missing"
fi
ok "bash and the runner tools are present"

echo "smoke: $image is usable"
