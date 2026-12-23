#!/bin/bash
set -euo pipefail
# IFS=$'\n\t'

# load .env
if [ -f .env ]; then
    export $(echo $(cat .env | sed 's/#.*//g'| xargs) | envsubst)
fi

base_dir="$(dirname "$(readlink -f "$BASH_SOURCE")")"

# versions the build must not touch, from .buildx-skip: one directory name per line
skip_patterns=""
if [ -f "$base_dir/.buildx-skip" ]; then
    skip_patterns="$(awk '/^[0-9]+\.[0-9]+$/{printf "%s%s", sep, $0; sep="|"}' "$base_dir/.buildx-skip")"
fi

docker login --username "$HUB_USER" --password "$HUB_PASSWORD"
for version in $(ls -r -d */ | cut -f1 -d'/' | xargs) ; do
    if [ -n "$skip_patterns" ] && echo "$version" | grep -qE "^($skip_patterns)$"; then
        echo "skip $version (.buildx-skip)"
        continue
    fi
    if [ "$APP_LATEST" == "$version" ]; then
        EXTRA="--tag laserstack/app:latest"
    else
        EXTRA=""
    fi
    cd $base_dir/$version
    echo "$version ----------------------------"
    docker build --tag laserstack/app:$version $EXTRA .
done

docker push --all-tags laserstack/app

# The separate Octane images (FrankenPHP + the PHP of the series). 8.6 uses the
# static binary of octane/Dockerfile; 8.2 to 8.5 build from the official
# FrankenPHP image of the series in octane/php/Dockerfile. They are not PHP
# series directories; compose pulls the one of a project's series only when the
# project asks for OCTANE=frankenphp.
echo "octane:8.6 ----------------------------"
docker build --tag laserstack/octane:8.6 "$base_dir/octane"
docker push laserstack/octane:8.6
for series in 8.2 8.3 8.4 8.5; do
  echo "octane:$series ----------------------------"
  docker build --build-arg "PHP_SERIES=$series" --tag "laserstack/octane:$series" "$base_dir/octane/php"
  docker push "laserstack/octane:$series"
done

