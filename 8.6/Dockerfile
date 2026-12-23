# php86 is in edge/testing. PHP 8.6.0 was released on 2026-11-19 and Alpine
# packaged it there first; when the package is promoted to edge/community, this
# image loses the testing repository and the ARG below.
FROM alpine:edge
#PHP php86

# the testing repository carries php86; buildx.sh reads this value to resolve
# the patch version
ARG PHP_REPO="https://dl-cdn.alpinelinux.org/alpine/edge/testing"

LABEL maintainer="Sergio Bruder"

WORKDIR /var/www/html

# opcache and json are built into the php86 package, no separate packages.
RUN \
  apk update \
  && apk upgrade \
  && set -- --repository="$PHP_REPO" \
  php86-mbstring php86-iconv php86-intl php86-gd php86-session \
  php86-simplexml php86-xml php86-xmlreader php86-xmlwriter php86-pdo_mysql \
  php86 php86-fpm php86-phar php86-fileinfo php86-tokenizer php86-dom \
  php86-pcntl php86-xsl php86-sodium php86-pdo_pgsql \
  bash sudo vim less curl git supervisor yarn curl nginx npm nodejs \
  php86-pecl-redis php86-pecl-memcached php86-mysqli php86-mysqlnd php86-pecl-xdebug \
  php86-curl curl libcurl php86-ctype php86-zip \
  php86-pdo_sqlite mysql-client postgresql-client gnu-libiconv \
  && apk add "$@" \
  && ln -s /usr/bin/php86 /usr/local/bin/php \
  && rm -f /etc/nginx/http.d/* \
  && echo "$PHP_REPO" >> /etc/apk/repositories

# composer, pinned: a rebuild of this directory gives the same composer, and
# renovate.json5 keeps the pin current. One version serves every series:
# composer 2.x needs PHP 7.2.5 or newer.
# renovate: datasource=packagist depName=composer/composer
ARG COMPOSER_VERSION=2.11.4

RUN \
  curl -sS --location --output /tmp/composer-setup.php "https://getcomposer.org/installer" \
  && php /tmp/composer-setup.php --version="${COMPOSER_VERSION}" --install-dir=/usr/local/bin --filename=composer --quiet \
  && rm /tmp/composer-setup.php \
  && /usr/local/bin/composer global require phpunit/phpunit \
  && ln -s /root/.composer/vendor/bin/phpunit /usr/local/bin/phpunit

# FrankenPHP: the Caddy-based PHP application server that Laravel Octane runs
# in worker mode. The static Linux binary embeds PHP 8.6, the series of this
# image, so it brings its own PHP and extensions and is installed only here:
# laserstack serves Octane projects only on PHP 8.6.
# renovate: datasource=github-releases depName=php/frankenphp
ARG FRANKENPHP_VERSION=1.14.2
ARG TARGETARCH

RUN set -eu; \
  case "${TARGETARCH:-$(uname -m)}" in \
    amd64 | x86_64) asset=frankenphp-linux-x86_64 ;; \
    arm64 | aarch64) asset=frankenphp-linux-aarch64 ;; \
    *) echo "frankenphp: unsupported architecture ${TARGETARCH:-$(uname -m)}" >&2; exit 1 ;; \
  esac; \
  curl -fsSL --output /usr/local/bin/frankenphp \
    "https://github.com/php/frankenphp/releases/download/v${FRANKENPHP_VERSION}/${asset}" \
  && chmod 0755 /usr/local/bin/frankenphp \
  && /usr/local/bin/frankenphp version

RUN \
  echo "source /etc/profile" > ~/.bashrc \
  && chmod a+x ~/.bashrc \
  && mv /etc/profile.d/color_prompt.sh.disabled /etc/profile.d/color_prompt.sh \
  && echo laser > /etc/hostname \
  && addgroup laser \
  && adduser -D -s /bin/bash -h /var/www -G laser laser \
  && passwd -d laser laser

COPY bashrc           /root/.bashrc
COPY php.ini          /etc/php86/conf.d/laser.ini
COPY nginx-site.conf  /etc/nginx/http.d/
COPY supervisord.conf /etc/supervisord.conf

ENV LD_PRELOAD=/usr/lib/preloadable_libiconv.so

# The image describes itself. A reader asks the image which tools it carries and
# never the README: versions.txt lists the tool versions, packages.txt the apk
# inventory. The nightly publish repeats versions.txt in its log and its run
# summary.
RUN mkdir -p /etc/laserstack \
  && { \
       printf 'php %s\n'          "$(php -r 'echo PHP_VERSION;' 2>/dev/null)"; \
       command -v composer      >/dev/null && printf 'composer %s\n'   "$(composer --version 2>/dev/null | sed -n 's/^Composer version \([^ ]*\).*/\1/p')"; \
       command -v phpunit       >/dev/null && printf 'phpunit %s\n'    "$(phpunit --version 2>/dev/null | awk '{print $2}')"; \
       command -v node          >/dev/null && printf 'node %s\n'       "$(node --version 2>/dev/null)"; \
       command -v npm           >/dev/null && printf 'npm %s\n'        "$(npm --version 2>/dev/null)"; \
       command -v yarn          >/dev/null && printf 'yarn %s\n'       "$(yarn --version 2>/dev/null)"; \
       command -v nginx         >/dev/null && printf 'nginx %s\n'      "$(nginx -v 2>&1 | sed -n 's|.*nginx/||p')"; \
       command -v git           >/dev/null && printf 'git %s\n'        "$(git --version 2>/dev/null | awk '{print $3}')"; \
       command -v supervisord   >/dev/null && printf 'supervisor %s\n' "$(supervisord --version 2>/dev/null)"; \
       command -v frankenphp    >/dev/null && printf 'frankenphp %s\n' "$FRANKENPHP_VERSION"; \
       true; \
     } > /etc/laserstack/versions.txt \
  && apk info -v | sort > /etc/laserstack/packages.txt

EXPOSE 80

CMD ["supervisord", "--nodaemon", "--configuration", "/etc/supervisord.conf"]
