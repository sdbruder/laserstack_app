#!/bin/bash
set -euo pipefail

# Builds, smoke-tests and publishes the production image of every series:
# laserstack/app-prod:<series>, :<php version> and :latest.
#
# The nightly publish runs it after buildx.sh, so a patch that the dev image of
# a series picks up lands in the production image of the same night.
#
# Environment:
#   HUB_USER, HUB_PASSWORD   the Docker Hub login, from .env or the environment
#   BUILDX_CACHE=gha         use the GitHub Actions cache
#   IMAGE=laserstack/app-prod
#   APP_LATEST=<newest>      the series that takes the latest tag
#   APP_DOMAIN               optional: bake one server_name, otherwise any name
#   TRUST_FORWARDED_PROTO=0  1 when a balancer terminates TLS
#   PHP_MAX_CHILDREN=16      php-fpm pm.max_children, at least 8
#
# A series that fails is skipped and named at the end; the other series are
# still published, as in buildx.sh.

base_dir="$(cd "$(dirname "$0")" && pwd)"
PROD_REPO="$(dirname "$base_dir")"
# shellcheck source=lib.sh
. "$base_dir/lib.sh"

if [ -f "$PROD_REPO/.env" ]; then
  export $(echo $(cat "$PROD_REPO/.env" | sed 's/#.*//g' | xargs) | envsubst)
fi

die() { echo "buildx.sh: $*" >&2; exit 2; }

versions="$(prod_series)"
[ -n "$versions" ] || die "no version directory in $PROD_REPO"

skip_patterns=""
if [ -f "$PROD_REPO/.buildx-skip" ]; then
  skip_patterns="$(awk '/^[0-9]+\.[0-9]+$/{printf "%s%s", sep, $0; sep="|"}' "$PROD_REPO/.buildx-skip")"
fi
if [ -n "$skip_patterns" ]; then
  echo "skipped versions: $skip_patterns" | tr '|' ' '
  versions="$(printf '%s\n' "$versions" | grep -vE "^($skip_patterns)$" || true)"
fi
[ -n "$versions" ] || die "every version directory is skipped, nothing to build"

APP_LATEST="${APP_LATEST:-$(echo "$versions" | head -n1)}"
case "${BUILDX_CACHE:-}" in
  gha|"") ;;
  *) die "unknown BUILDX_CACHE value '${BUILDX_CACHE}'" ;;
esac

docker login --username "$HUB_USER" --password "$HUB_PASSWORD"

docker buildx rm laserprod >/dev/null 2>&1 || true
docker buildx create --name laserprod --use --bootstrap

smoke_image=""
cleanup() {
  [ -n "$smoke_image" ] && docker image rm "$smoke_image" >/dev/null 2>&1 || true
  docker buildx rm laserprod >/dev/null 2>&1 || true
  return 0
}
trap cleanup EXIT

failed=""

for version in $versions; do
  echo "$version ----------------------------"
  prod_read_dev "$version"
  packages="$(prod_php_packages "$version")"
  [ -n "$packages" ] || { failed="$failed $version(no php packages)"; continue; }

  if [ "$APP_LATEST" = "$version" ]; then
    latest="--tag $(prod_image latest)"
  else
    latest=""
  fi

  if [ "${BUILDX_CACHE:-}" = "gha" ]; then
    cache="--cache-from type=gha,scope=prod-$version --cache-to type=gha,mode=min,scope=prod-$version"
  else
    cache=""
  fi

  build_args=(
    --file "$base_dir/Dockerfile"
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

  # 1. Build the platform of this machine and keep the image, so the smoke test
  #    can start it. Nothing is published yet.
  smoke_image="$(prod_image "smoke-$version")"
  # shellcheck disable=SC2086
  if ! docker buildx build --load --tag "$smoke_image" $cache "${build_args[@]}" "$PROD_REPO"; then
    if [ -n "$cache" ]; then
      echo "build $version with cache failed, retry without cache" >&2
      cache=""
      # shellcheck disable=SC2086
      if ! docker buildx build --load --tag "$smoke_image" "${build_args[@]}" "$PROD_REPO"; then
        failed="$failed $version(build)"; continue
      fi
    else
      failed="$failed $version(build)"; continue
    fi
  fi

  # 2. Smoke test immediately before the push, so no image reaches the registry
  #    untested.
  if ! "$base_dir/smoke.sh" "$smoke_image" "$version"; then
    failed="$failed $version(smoke)"
    docker image rm "$smoke_image" >/dev/null 2>&1 || true
    smoke_image=""
    continue
  fi

  # 3. The PHP version of the image names a second tag, and the inventory goes
  #    into the log and the run summary before the push.
  php_version="$(docker run --rm --entrypoint cat "$smoke_image" /etc/laserstack/versions.txt | awk '$1=="php"{print $2; exit}')"
  [ -n "$php_version" ] || { failed="$failed $version(no php in inventory)"; continue; }
  echo "$version tools ----------------------------"
  docker run --rm --entrypoint cat "$smoke_image" /etc/laserstack/versions.txt
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    {
      printf '### laserstack/app-prod:%s\n\n' "$version"
      printf '| tool | version |\n| ---- | ------- |\n'
      docker run --rm --entrypoint cat "$smoke_image" /etc/laserstack/versions.txt \
        | awk 'NF==2 {printf "| %s | %s |\n", $1, $2}'
      printf '\n'
    } >> "$GITHUB_STEP_SUMMARY"
  fi

  # 4. Publish both platforms.
  # shellcheck disable=SC2086
  if ! docker buildx build --push --platform linux/amd64,linux/arm64 \
         --tag "$(prod_image "$version")" --tag "$(prod_image "$php_version")" \
         $latest $cache "${build_args[@]}" "$PROD_REPO"; then
    if [ -n "$cache" ]; then
      echo "push of $version with cache failed, retry without cache" >&2
      cache=""
      # shellcheck disable=SC2086
      docker buildx build --push --platform linux/amd64,linux/arm64 \
        --tag "$(prod_image "$version")" --tag "$(prod_image "$php_version")" \
        $latest "${build_args[@]}" "$PROD_REPO" || { failed="$failed $version(push)"; continue; }
    else
      failed="$failed $version(push)"; continue
    fi
  fi

  docker image rm "$smoke_image" >/dev/null 2>&1 || true
  smoke_image=""
done

if [ -n "$failed" ]; then
  echo "buildx.sh: not published:$failed" >&2
  exit 1
fi
