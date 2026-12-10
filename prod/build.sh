#!/bin/bash
set -euo pipefail

# Builds the production image of one series: laserstack/app-prod:<series>.
# Run it from anywhere; the build context is the repository root.
#
#   APP_DOMAIN=app.example.com ./prod/build.sh 8.5
#   APP_DOMAIN=app.example.com ./prod/build.sh 8.5 --push --scan --sign
#
# Flags:
#   --push    build linux/amd64 and linux/arm64, and push
#   --scan    scan the image, needs trivy or grype, fails on HIGH and CRITICAL
#   --sign    sign the pushed image, needs cosign and --push
#   --help
#
# Environment:
#   APP_DOMAIN                optional: bake one server_name, otherwise any name
#   IMAGE=laserstack/app-prod image repository
#   TAG=<series>              image tag
#   TRUST_FORWARDED_PROTO=0   1 when a balancer terminates TLS
#   TRUSTED_PROXY=10.0.0.0/8  the balancer range, with TRUST_FORWARDED_PROTO=1
#   PHP_MAX_CHILDREN=16       php-fpm pm.max_children, at least 8
#   HEALTH_PATH=/             path the health check requests

base_dir="$(cd "$(dirname "$0")" && pwd)"
PROD_REPO="$(dirname "$base_dir")"
# shellcheck source=lib.sh
. "$base_dir/lib.sh"

# the .env of the repository root, the same file buildx.sh reads
if [ -f "$PROD_REPO/.env" ]; then
  export $(echo $(cat "$PROD_REPO/.env" | sed 's/#.*//g' | xargs) | envsubst)
fi

die() { echo "build.sh: $*" >&2; exit 2; }

series=""
push=0
scan=0
sign=0
for arg in "$@"; do
  case "$arg" in
    --push) push=1 ;;
    --scan) scan=1 ;;
    --sign) sign=1 ;;
    --help) sed -n '3,26p' "$0"; exit 0 ;;
    -*)     die "unknown argument '$arg', try --help" ;;
    *)      [ -z "$series" ] || die "one series at a time, got '$series' and '$arg'"
            series="$arg" ;;
  esac
done
series="${series:-8.5}"
tag="${TAG:-$series}"

case "${TRUST_FORWARDED_PROTO:-0}" in
  0|1) ;;
  *) die "TRUST_FORWARDED_PROTO must be 0 or 1" ;;
esac
[ "${PHP_MAX_CHILDREN:-16}" -ge 8 ] || die "PHP_MAX_CHILDREN must be at least 8"

# fail before the build when a requested tool is missing
if [ "$scan" = 1 ]; then
  command -v trivy >/dev/null || command -v grype >/dev/null \
    || die "--scan needs trivy or grype in PATH"
fi
if [ "$sign" = 1 ]; then
  [ "$push" = 1 ] || die "--sign needs --push"
  command -v cosign >/dev/null || die "--sign needs cosign in PATH"
fi

prod_read_dev "$series"
packages="$(prod_php_packages "$series")"
[ -n "$packages" ] || die "$series/Dockerfile names no php packages"

echo "build.sh: $series on $ALPINE, $PHP, $(printf '%s' "$packages" | wc -w | tr -d ' ') php packages"

build_args=(
  --file "$base_dir/Dockerfile"
  --tag "$(prod_image "$tag")"
  --build-arg "ALPINE=$ALPINE"
  --build-arg "PHP=$PHP"
  --build-arg "PHP_PACKAGES=$packages"
  --build-arg "PHP_REPO=$PHP_REPO"
  --build-arg "ICONV_PRELOAD=$ICONV_PRELOAD"
  --build-arg "APP_DOMAIN=${APP_DOMAIN:-}"
  --build-arg "TRUST_FORWARDED_PROTO=${TRUST_FORWARDED_PROTO:-0}"
  --build-arg "TRUSTED_PROXY=${TRUSTED_PROXY:-10.0.0.0/8}"
  --build-arg "PHP_MAX_CHILDREN=${PHP_MAX_CHILDREN:-16}"
  --build-arg "HEALTH_PATH=${HEALTH_PATH:-/}"
)

if [ "$push" = 1 ]; then
  docker buildx create --name laserprod --use --bootstrap >/dev/null 2>&1 || docker buildx use laserprod
  trap 'docker buildx rm laserprod >/dev/null 2>&1 || true' EXIT
  build_args+=(--platform linux/amd64,linux/arm64 --push)
else
  build_args+=(--load)
fi

docker buildx build "${build_args[@]}" "$PROD_REPO"
ref="$(prod_image "$tag")"
echo "build.sh: built $ref"

digest=""
if [ "$push" = 1 ]; then
  digest="$(docker buildx imagetools inspect "$ref" --format '{{.Manifest.Digest}}')"
  echo "build.sh: pushed $ref as $digest"
fi

if [ "$scan" = 1 ]; then
  if command -v trivy >/dev/null; then
    trivy image --severity HIGH,CRITICAL --exit-code 1 "$ref"
  else
    grype "$ref" --fail-on high
  fi
fi

if [ "$sign" = 1 ]; then
  [ -n "$digest" ] || die "--sign needs the pushed digest"
  cosign sign --yes "${IMAGE:-laserstack/app-prod}@$digest"
  echo "build.sh: signed ${IMAGE:-laserstack/app-prod}@$digest"
fi
