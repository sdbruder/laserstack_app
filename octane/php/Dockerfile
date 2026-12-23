# The Laravel Octane images for PHP 8.2 to 8.5, one per series, kept out of the
# standard laserstack/app images. Only a stack with a project whose .laserstack
# says OCTANE=frankenphp pulls or runs the image of its series. PHP 8.6 has its
# own Dockerfile next to this one: the official PHP 8.6 image drops PECL, which
# install-php-extensions needs for memcached and redis, so 8.6 is the static
# FrankenPHP binary that embeds PHP 8.6 and all its extensions.
#
# Official FrankenPHP images are based on the official PHP images (ZTS) and are
# rebuilt daily with the PHP security patches. FrankenPHP releases no static
# binary per PHP version. So each image of 8.2 to 8.5 starts from
# dunglas/frankenphp:FRANKENPHP_VERSION-phpPHP_SERIES-alpine, adds bash, CA
# certificates and tzdata, and installs the PHP extensions Laravel needs on the
# embedded ZTS PHP (install-php-extensions skips what the series already has).
#
# redis is pinned to 6.4.0: install-php-extensions 2.13.4 passes
# --enable-redis-phpser=no only for redis >= 6.4.0, and the PECL redis 6.4
# configure otherwise asks for a phpser header no package provides.

# renovate: datasource=github-releases depName=php/frankenphp
ARG FRANKENPHP_VERSION=1.14.2
ARG PHP_SERIES=8.5

FROM dunglas/frankenphp:${FRANKENPHP_VERSION}-php${PHP_SERIES}-alpine

ARG FRANKENPHP_VERSION
ARG PHP_SERIES

LABEL maintainer="Sergio Bruder"

RUN apk add --no-cache bash ca-certificates tzdata

RUN install-php-extensions \
  gd intl memcached mbstring mysqli pcntl pdo_mysql pdo_pgsql \
  redis-6.4.0 sockets xsl zip

RUN set -eu; \
  [ "$(php -r 'echo PHP_MAJOR_VERSION, ".", PHP_MINOR_VERSION;')" = "$PHP_SERIES" ] \
    || { echo "the image does not carry PHP $PHP_SERIES" >&2; exit 1; }; \
  mkdir -p /etc/laserstack /var/www; \
  { \
    printf 'php %s\n' "$(php -r 'echo PHP_VERSION;')"; \
    printf 'frankenphp %s\n' "$FRANKENPHP_VERSION"; \
  } > /etc/laserstack/versions.txt; \
  cat /etc/laserstack/versions.txt

WORKDIR /var/www

CMD ["/bin/bash"]
