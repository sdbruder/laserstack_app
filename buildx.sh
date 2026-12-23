#!/bin/bash
set -euo pipefail
# IFS=$'\n\t'

# load .env
if [ -f .env ]; then
  export $(echo $(cat .env | sed 's/#.*//g' | xargs) | envsubst)
fi

base_dir="$(dirname "$(readlink -f "$BASH_SOURCE")")"

# versions the build must not touch, from .buildx-skip: one directory name per line
skip_patterns=""
if [ -f "$base_dir/.buildx-skip" ]; then
  skip_patterns="$(awk '/^[0-9]+\.[0-9]+$/{printf "%s%s", sep, $0; sep="|"}' "$base_dir/.buildx-skip")"
fi

# version directories, newest first, for example 8.5, 8.4, 7.4
versions="$(cd $base_dir && ls -d */ | cut -f1 -d'/' | grep -E '^[0-9]+\.[0-9]+$' | sort -rV)"
if [ -n "$skip_patterns" ]; then
  echo "skipped versions: $skip_patterns" | tr '|' ' '
  versions="$(printf '%s\n' "$versions" | grep -vE "^($skip_patterns)$" || true)"
fi
if [ -z "$versions" ]; then
  echo "buildx.sh: every version directory is skipped, nothing to build" >&2
  exit 2
fi

# the latest tag goes to the newest version directory that builds, unless APP_LATEST says otherwise
APP_LATEST="${APP_LATEST:-$(echo "$versions" | head -n1)}"

# optional build cache: BUILDX_CACHE=gha uses the GitHub Actions cache
CACHE_ARGS=""
case "${BUILDX_CACHE:-}" in
  gha) CACHE_ARGS="gha" ;;
  "") ;;
  *) echo "buildx.sh: unknown BUILDX_CACHE value '${BUILDX_CACHE}'" >&2; exit 2 ;;
esac

docker login --username "$HUB_USER" --password "$HUB_PASSWORD"

# A builder left behind by an earlier run, for example a run that a smoke test
# stopped, would make the create below fail. Remove what is there, and remove
# this run's builder on any exit, not only at the end of the loop.
docker buildx rm laserbuilder >/dev/null 2>&1 || true
docker buildx create --name laserbuilder --use --bootstrap
# One place that removes what a run can leave behind: the builder, and the local
# copy of a tested image when a failure path ends the script before step 5. Every
# command is silenced and made immune to `set -e`, and that is what the `|| true`
# is for: for the last series the image is already gone by the time this runs, and
# a failing command in an EXIT trap makes a successful run exit non-zero without a
# single line in the log — the whole eight-series nightly, published, red.
cleanup() {
  [ -n "${smoke:-}" ] && docker image rm "$smoke" >/dev/null 2>&1 || true
  docker buildx rm laserbuilder >/dev/null 2>&1 || true
  return 0
}
trap cleanup EXIT

# A series that fails is skipped and its name is kept for the end of the run. The
# versions are independent: stopping at the first failure would leave the earlier
# ones published and freeze the rest until the next night.
failed=""

for version in $versions; do
  if [ "$APP_LATEST" == "$version" ]; then
    EXTRA="--tag laserstack/app:latest"
  else
    EXTRA=""
  fi
  cd $base_dir/$version
  echo "$version ----------------------------"

  # the markers must match the start of a line: comments and ARG lines in the
  # Dockerfile mention the same names
  ALPINE=$(grep -m1 '^FROM ' Dockerfile | awk '{ print $2;}')
  PHP=$(grep -m1 '^#PHP ' Dockerfile | awk '{ print $2;}')
  # a series that lives outside main and community names its repository in an
  # ARG PHP_REPO line, so the resolution below installs the same package. awk
  # prints nothing and succeeds when a Dockerfile has no such line; grep exits 1
  # and set -e ends the script before the second version, so do not use grep here.
  PHP_REPO="$(awk -F\" '/^ARG PHP_REPO=/{print $2; exit}' Dockerfile)"
  repo_arg=""
  [ -n "$PHP_REPO" ] && repo_arg="--repository=$PHP_REPO"
  PHPVERSION=$(docker run --rm $ALPINE /bin/ash -c "apk add $repo_arg $PHP; $PHP --version" | grep ^PHP | awk '{print $2}')
  EXTRA="--tag laserstack/app:$PHPVERSION $EXTRA"

  if [ "$CACHE_ARGS" == "gha" ]; then
    cache="--cache-from type=gha,scope=$version --cache-to type=gha,mode=min,scope=$version"
  else
    cache=""
  fi

  # 1. Build the platform of this machine and keep the image locally, so the
  #    smoke test can start it. Nothing is published yet.
  smoke="laserstack/app:smoke-$version"

  # shellcheck disable=SC2086
  load() {
    docker \
      buildx build \
      --load \
      --tag "$smoke" \
      $cache \
      .
  }

  load_ok=1
  if ! load; then
    if [ -n "$cache" ]; then
      # a broken cache must not block a release
      echo "build $version with cache failed, retry without cache" >&2
      cache=""
      load || load_ok=0
    else
      load_ok=0
    fi
  fi
  if [ "$load_ok" = 0 ]; then
    failed="$failed $version(build)"
    continue
  fi

  # 2. Smoke test the image, immediately before its own push, so no image can
  #    reach the registry untested. A failure skips this series: nothing of it is
  #    published, the other series still are, and the run ends non-zero.
  if ! "$base_dir/smoke.sh" "$smoke" "$version"; then
    failed="$failed $version(smoke)"
    docker image rm "$smoke" >/dev/null 2>&1 || true
    continue
  fi

  # 3. The inventory of the tested image, into the log and into the summary of
  #    the run. It comes from the image itself and not from a second list that
  #    can disagree with it, and it is printed before the push, so the record
  #    survives a failed publish.
  echo "$version tools ----------------------------"
  dump="$(docker run --rm --entrypoint cat "$smoke" /etc/laserstack/versions.txt)"
  printf '%s\n' "$dump"
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    {
      printf '### laserstack/app:%s\n\n' "$version"
      printf '| tool | version |\n| ---- | ------- |\n'
      printf '%s\n' "$dump" | awk 'NF==2 {printf "| %s | %s |\n", $1, $2}'
      printf '\n'
    } >> "$GITHUB_STEP_SUMMARY"
  fi

  # 4. Publish both platforms. The layers of the test build are in the cache, so
  #    this builds the other platform and pushes both.
  # shellcheck disable=SC2086
  build() {
    docker \
      buildx build \
      --push \
      --platform linux/amd64,linux/arm64 \
      --tag laserstack/app:$version $EXTRA \
      $cache \
      .
  }

  push_ok=1
  if ! build; then
    if [ -n "$cache" ]; then
      echo "push of $version with cache failed, retry without cache" >&2
      cache=""
      build || push_ok=0
    else
      push_ok=0
    fi
  fi
  if [ "$push_ok" = 0 ]; then
    failed="$failed $version(push)"
    continue
  fi

  # 5. The registry holds this content now; the local copy was for the test.
  docker image rm "$smoke" >/dev/null 2>&1 || true
done

# The separate Octane images: FrankenPHP with PHP 8.2 to 8.6, one image per
# series. 8.6 uses the static binary of octane/Dockerfile; 8.2 to 8.5 build
# from the official dunglas/frankenphp images in octane/php/Dockerfile. They do
# not depend on the app images, so they build even if a series above failed; the
# run still ends non-zero when anything failed.
cd "$base_dir"
for series in 8.2 8.3 8.4 8.5 8.6; do
  series_id="$(printf '%s' "$series" | tr -d '.')"
  echo "octane:$series ----------------------------"
  octane_args=("--build-arg" "PHP_SERIES=$series")
  octane_dir="$base_dir/octane/php"
  if [ "$series" = "8.6" ]; then
    octane_args=()
    octane_dir="$base_dir/octane"
  fi
  octane_cache=""
  if [ "$CACHE_ARGS" == "gha" ]; then
    octane_cache="--cache-from type=gha,scope=octane$series_id --cache-to type=gha,mode=min,scope=octane$series_id"
  fi
  smoke="laserstack/octane:smoke"
  octane_ok=1
  # shellcheck disable=SC2086
  if ! docker buildx build --load "${octane_args[@]}" --tag "$smoke" $octane_cache "$octane_dir"; then
    if [ -n "$octane_cache" ]; then
      echo "build octane $series with cache failed, retry without cache" >&2
      octane_cache=""
      docker buildx build --load "${octane_args[@]}" --tag "$smoke" "$octane_dir" || octane_ok=0
    else
      octane_ok=0
    fi
  fi
  if [ "$octane_ok" = 0 ]; then
    failed="$failed octane$series_id(build)"
  elif ! "$base_dir/octane/smoke.sh" "$smoke" "$series"; then
    failed="$failed octane$series_id(smoke)"
    docker image rm "$smoke" >/dev/null 2>&1 || true
  else
    echo "octane:$series tools ----------------------------"
    dump="$(docker run --rm --entrypoint cat "$smoke" /etc/laserstack/versions.txt)"
    printf '%s\n' "$dump"
    if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
      {
        printf '### laserstack/octane:%s\n\n' "$series"
        printf '| tool | version |\n| ---- | ------- |\n'
        printf '%s\n' "$dump" | awk 'NF==2 {printf "| %s | %s |\n", $1, $2}'
        printf '\n'
      } >> "$GITHUB_STEP_SUMMARY"
    fi
    octane_push_ok=1
    # shellcheck disable=SC2086
    if ! docker buildx build --push --platform linux/amd64,linux/arm64 \
      "${octane_args[@]}" --tag "laserstack/octane:$series" $octane_cache "$octane_dir"; then
      if [ -n "$octane_cache" ]; then
        echo "push of octane $series with cache failed, retry without cache" >&2
        octane_cache=""
        docker buildx build --push --platform linux/amd64,linux/arm64 \
          "${octane_args[@]}" --tag "laserstack/octane:$series" "$octane_dir" || octane_push_ok=0
      else
        octane_push_ok=0
      fi
    fi
    if [ "$octane_push_ok" = 0 ]; then
      failed="$failed octane$series_id(push)"
    fi
    docker image rm "$smoke" >/dev/null 2>&1 || true
  fi
done

if [ -n "$failed" ]; then
  echo "buildx.sh: not published:$failed" >&2
  exit 1
fi
