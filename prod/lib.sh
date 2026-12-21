#!/bin/bash
# Helpers shared by prod/build.sh, prod/buildx.sh and prod/smoke.sh.
#
# A production image takes its Alpine release, its PHP package and its PHP
# package list from the dev Dockerfile of the same series. One source for both
# images: a series that gains an extension in 8.5/Dockerfile gains it in
# laserstack/app-prod:8.5 without a second list to edit.

# every version directory of the repository, newest first
prod_series() {
  (cd "$PROD_REPO" && ls -d */ | cut -f1 -d'/' | grep -E '^[0-9]+\.[0-9]+$' | sort -rV)
}

# reads ALPINE, PHP, PHP_REPO and ICONV_PRELOAD from <series>/Dockerfile
prod_read_dev() {
  local series="$1" dockerfile="$PROD_REPO/$1/Dockerfile"
  [ -f "$dockerfile" ] || { echo "prod: no $dockerfile" >&2; return 1; }
  ALPINE="$(awk '/^FROM /{print $2; exit}' "$dockerfile")"
  PHP="$(awk '/^#PHP /{print $2; exit}' "$dockerfile")"
  PHP_REPO="$(awk -F\" '/^ARG PHP_REPO=/{print $2; exit}' "$dockerfile")"
  ICONV_PRELOAD="$(sed -n 's/^ENV LD_PRELOAD=//p' "$dockerfile" | head -n1)"
  [ -n "$ALPINE" ] || { echo "prod: $dockerfile has no FROM line" >&2; return 1; }
  [ -n "$PHP" ] || { echo "prod: $dockerfile has no '#PHP' marker" >&2; return 1; }
}

# the php packages of a dev Dockerfile, minus xdebug, one per line.
# 8.2 and 8.6 build their package list on a `set --` line so the same list can
# feed the apk simulation before the install; the other Dockerfiles list them
# after apk add.
prod_php_packages() {
  local dockerfile="$PROD_REPO/$1/Dockerfile"
  awk '
    /apk (--no-cache )?add|set -- --repository=/ { in_add = 1 }
    in_add {
      line = $0
      sub(/\\$/, "", line)
      n = split(line, w, /[ \t]+/)
      for (i = 1; i <= n; i++)
        if (w[i] ~ /^php[0-9]+(-[A-Za-z0-9_-]+)?$/ && w[i] !~ /-pecl-xdebug$/) print w[i]
      if (line ~ /ln -s \/usr\/bin\/php/) in_add = 0
    }
  ' "$dockerfile" | sort -u | tr '\n' ' ' | sed 's/ $//'
}

# the image tag of a series, for example laserstack/app-prod:8.5
prod_image() {
  printf '%s:%s' "${IMAGE:-laserstack/app-prod}" "$1"
}
