# php82 moved to edge/testing on 2026-12-21: v3.22/community has not shipped
# 8.2.37 (last update 2026-10-22). When v3.22/community publishes 8.2.37 on
# both architectures, this directory moves back to alpine:3.22 and drops the
# testing repository and ARG below.
FROM alpine:edge
#PHP php82

# edge/testing carries php82; buildx.sh reads this value to resolve the patch
# version
ARG PHP_REPO="https://dl-cdn.alpinelinux.org/alpine/edge/testing"

LABEL maintainer="Sergio Bruder"

WORKDIR /var/www/html

# Alpine's aarch64 edge repositories still carry php82-8.2.36-r0 built against
# libxml2 2.13 (so:libxml2.so.2) while edge/main has libxml2 2.15.4
# (so:libxml2.so.16). When the simulation sees that old dependency, install
# the libxml2/libxslt pair the old package was built against from v3.25/main.
# Once Alpine publishes the aarch64 rebuild the simulation succeeds and no pin
# is installed.
RUN \
  apk update \
  && apk upgrade \
  && set -- --repository="$PHP_REPO" \
  php82-mbstring php82-opcache php82-iconv php82-intl php82-gd php82-session \
  php82-simplexml php82-xml php82-xmlreader php82-xmlwriter php82-pdo_mysql \
  php82 php82-fpm php82-phar php82-fileinfo php82-tokenizer php82-dom \
  php82-pcntl php82-xsl php82-sodium php82-pdo_pgsql \
  bash sudo vim less curl git supervisor yarn curl nginx npm nodejs \
  php82-pecl-redis php82-pecl-memcached php82-mysqli php82-mysqlnd php82-pecl-xdebug \
  php82-curl curl libcurl php82-ctype php82-zip php82-json \
  php82-pdo_sqlite mysql-client postgresql-client gnu-libiconv \
  && simulate="$(apk add --no-cache --simulate "$@" 2>&1 || true)" \
  && if printf '%s\n' "$simulate" | grep -q 'so:libxml2\.so\.2'; then \
       echo "@v325 https://dl-cdn.alpinelinux.org/alpine/v3.25/main" >> /etc/apk/repositories; \
       apk add --no-cache "libxml2@v325" "libxslt@v325"; \
     fi \
  && apk add "$@" \
  && ln -s /usr/bin/php82 /usr/local/bin/php \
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

RUN \
  echo "source /etc/profile" > ~/.bashrc \
  && chmod a+x ~/.bashrc \
  && mv /etc/profile.d/color_prompt.sh.disabled /etc/profile.d/color_prompt.sh \
  && echo laser > /etc/hostname \
  && addgroup laser \
  && adduser -D -s /bin/bash -h /var/www -G laser laser \
  && passwd -d laser laser

COPY bashrc           /root/.bashrc
COPY php.ini          /etc/php82/conf.d/laser.ini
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
       true; \
     } > /etc/laserstack/versions.txt \
  && apk info -v | sort > /etc/laserstack/packages.txt

EXPOSE 80

CMD ["supervisord", "--nodaemon", "--configuration", "/etc/supervisord.conf"]
