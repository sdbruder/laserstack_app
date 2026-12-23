# The Laravel Octane image: the static FrankenPHP binary that embeds PHP 8.6,
# kept out of the standard laserstack/app:8.6 image. Only a stack with a project
# whose .laserstack says OCTANE=frankenphp pulls or runs it.
#
# The image is not based on laserstack/app:8.6. FrankenPHP brings its own PHP
# 8.6 and extensions, so the octane container only needs bash, CA certificates,
# timezone data and the binary. The php wrapper lets the runner and `laser
# artisan` call `php` and reach the embedded PHP 8.6 (the runtime that serves
# the project), and `laser composer` stays in the standard app/worker image.

FROM alpine:3.25 AS fetch

# renovate: datasource=github-releases depName=php/frankenphp
ARG FRANKENPHP_VERSION=1.14.2
ARG TARGETARCH

RUN set -eu; \
  apk add --no-cache ca-certificates curl; \
  case "${TARGETARCH:-$(uname -m)}" in \
    amd64 | x86_64) asset=frankenphp-linux-x86_64 ;; \
    arm64 | aarch64) asset=frankenphp-linux-aarch64 ;; \
    *) echo "frankenphp: unsupported architecture ${TARGETARCH:-$(uname -m)}" >&2; exit 1 ;; \
  esac; \
  curl -fsSL --output /frankenphp \
    "https://github.com/php/frankenphp/releases/download/v${FRANKENPHP_VERSION}/${asset}"; \
  chmod 0755 /frankenphp; \
  /frankenphp version

FROM alpine:3.25

LABEL maintainer="Sergio Bruder"

ARG FRANKENPHP_VERSION=1.14.2

RUN apk add --no-cache bash ca-certificates tzdata

COPY --from=fetch /frankenphp /usr/local/bin/frankenphp

# `php` in this image is the PHP 8.6 embedded in FrankenPHP: the same runtime
# that serves the project, for artisan, octane:reload and the readiness probe.
RUN set -eu; \
  printf '#!/bin/sh\nexec /usr/local/bin/frankenphp php-cli "$@"\n' > /usr/local/bin/php; \
  chmod 0755 /usr/local/bin/php; \
  php -r 'exit(PHP_MAJOR_VERSION === 8 && PHP_MINOR_VERSION === 6 ? 0 : 1);' \
    || { echo "frankenphp embeds a PHP other than 8.6" >&2; exit 1; }; \
  mkdir -p /etc/laserstack /var/www; \
  { \
    printf 'php %s\n' "$(php -r 'echo PHP_VERSION;')"; \
    printf 'frankenphp %s\n' "$FRANKENPHP_VERSION"; \
  } > /etc/laserstack/versions.txt

WORKDIR /var/www

CMD ["/bin/bash"]
