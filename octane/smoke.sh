#!/bin/bash
set -euo pipefail

# Smoke test of the separate Octane image, before it is published.
#
#   ./octane/smoke.sh laserstack/octane:8.6
#
# It proves what the container needs to start Octane servers from
# config/octane/start.sh: bash, the busybox tools of the runner, the static
# frankenphp binary, the php wrapper to its embedded PHP 8.6 and the extensions
# Laravel needs to boot and talk to the databases and caches of the stack.

if [ "$#" -ne 1 ]; then
  echo "usage: $(basename "$0") <image>, for example: $(basename "$0") laserstack/octane:8.6" >&2
  exit 2
fi

image="$1"
fail() { echo "smoke: $image: $*" >&2; exit 1; }
ok() { printf '  ok  %s\n' "$*"; }
run() { docker run --rm "$image" "$@"; }

echo "smoke: $image"

inventory="$(run cat /etc/laserstack/versions.txt 2>/dev/null)" || fail "the image has no /etc/laserstack/versions.txt"
frankenphp_version="$(printf '%s\n' "$inventory" | sed -n 's/^frankenphp //p')"
[ -n "$frankenphp_version" ] || fail "the inventory has no frankenphp line"
frankenphp_out="$(run frankenphp version 2>&1)" || fail "frankenphp does not run: $frankenphp_out"
printf '%s\n' "$frankenphp_out" | grep -q "v$frankenphp_version" \
  || fail "frankenphp runs as '$frankenphp_out', the inventory says $frankenphp_version"
ok "frankenphp $frankenphp_version runs and the inventory agrees"

php_version="$(run php -r 'echo PHP_VERSION;' 2>/dev/null)" || fail "the php wrapper does not run"
case "$php_version" in
  8.6.*) ok "php $php_version is the PHP embedded in frankenphp" ;;
  *) fail "php is '$php_version', expected the embedded PHP 8.6" ;;
esac
printf '%s\n' "$inventory" | grep -qx "php $php_version" \
  || fail "the inventory does not name php $php_version: $(printf '%s' "$inventory" | tr '\n' ' ')"

modules="$(run php -m)"
missing=""
for extension in pdo_mysql pdo_pgsql redis memcached intl gd zip xsl sodium pcntl openssl mbstring; do
  printf '%s\n' "$modules" | grep -qix "$extension" || missing="$missing $extension"
done
printf '%s\n' "$modules" | grep -qix 'Zend OPcache' || missing="$missing opcache"
[ -z "$missing" ] || fail "the embedded PHP does not load:$missing"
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
