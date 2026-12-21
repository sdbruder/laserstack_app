# syntax=docker/dockerfile:1
#
# A production image of one PHP series: the runtime, and nothing else.
#
# The image of the same series one directory up (8.5/Dockerfile) is the
# workstation: node, yarn, git, sudo, vim, composer, phpunit, xdebug, the
# database clients. This one carries what an application needs to answer
# requests: nginx, php-fpm, the PHP packages of its series, and runit to keep
# the two processes alive.
#
# It builds from the Alpine release of the series and not from the workstation
# image, because `apk del` in a later layer leaves the bytes in the lower
# layers: an image that removes the toolchain from the dev image is still the
# size of the dev image. The PHP package list is the one the dev image of the
# series installs, minus xdebug, so the two images keep the same PHP surface.
#
#   APP_DOMAIN=app.example.com ./prod/build.sh 8.5      one series
#   ./prod/buildx.sh                                    every series, for the nightly
#
# The image holds no application code. Mount or copy the app at /var/www/app,
# with its document root in public/.

ARG ALPINE=alpine:3.25
FROM ${ALPINE}

# the value of the ARG above, inside the stage, for the label
ARG ALPINE

# The package of the series, its repository when the series lives outside main
# and community, the PHP packages of the dev image and its libiconv preload.
# prod/buildx.sh reads all four from <series>/Dockerfile, so the lists cannot
# drift apart.
ARG PHP=php85
ARG PHP_PACKAGES=""
ARG PHP_REPO=""
ARG ICONV_PRELOAD=""

ARG APP_DOMAIN
ARG TRUST_FORWARDED_PROTO=0
ARG TRUSTED_PROXY=10.0.0.0/8
ARG PHP_MAX_CHILDREN=16
ARG HEALTH_PATH=/
ARG APP_UID=10001

LABEL \
  org.opencontainers.image.title="laserstack app, production" \
  org.opencontainers.image.description="nginx and php-fpm for one application, without the workstation toolchain" \
  org.opencontainers.image.base.name="${ALPINE}"

# The runtime: the PHP packages of the series, nginx, runit, and the two
# programs an application shells out to. Not installed, on purpose: the database
# clients, git, node, npm, yarn, sudo, vim, less, composer, phpunit and xdebug.
#
# 8.2 and 8.6 travel the PHP_REPO path (edge/testing). When Alpine's aarch64
# package still targets libxml2 2.13 while edge/main has 2.15, simulate first
# and install the v3.25 libxml2/libxslt pair the package was built against;
# once Alpine publishes the aarch64 rebuild the simulation succeeds and the
# pin is skipped. 8.2/Dockerfile and 8.6/Dockerfile explain the state.
RUN set -eu; \
    { test -n "${PHP_PACKAGES}" || { echo "prod: PHP_PACKAGES is empty, build through prod/build.sh" >&2; exit 1; }; } \
    && { test "${PHP_MAX_CHILDREN}" -ge 8 || { echo "prod: PHP_MAX_CHILDREN must be at least 8" >&2; exit 1; }; } \
    && set -- ${PHP_PACKAGES}; \
    if [ -n "${PHP_REPO}" ]; then set -- --repository="${PHP_REPO}" "$@"; fi; \
    set -- "$@" nginx runit curl bash gnu-libiconv; \
    if [ -n "${PHP_REPO}" ]; then \
      simulate="$(apk add --no-cache --simulate "$@" 2>&1 || true)"; \
      if printf '%s\n' "$simulate" | grep -q 'so:libxml2\.so\.2'; then \
        echo "@v325 https://dl-cdn.alpinelinux.org/alpine/v3.25/main" >> /etc/apk/repositories; \
        apk add --no-cache "libxml2@v325" "libxslt@v325"; \
      fi; \
    fi; \
    apk add --no-cache "$@"

# The container runs as one unprivileged user: nginx cannot bind 80, so it
# listens on 8080, and php-fpm runs its workers as the same uid.
RUN addgroup -g "${APP_UID}" app \
  && adduser -D -H -u "${APP_UID}" -G app -s /sbin/nologin app \
  && ln -s "/usr/bin/${PHP}" /usr/local/bin/php \
  && PHP_ABI="$(printf '%s' "${PHP}" | sed 's/^php//')" \
  && ln -s "/usr/sbin/php-fpm${PHP_ABI}" /usr/local/bin/php-fpm

# The nginx set of examples/nginx: logs to the container streams, a body limit
# that matches php.ini, temp files and pid under /tmp for a non-root process.
COPY examples/nginx/nginx.conf /etc/nginx/nginx.conf
COPY examples/nginx/snippets/ /etc/nginx/snippets/

# A RUN step cannot read the build context, so the files it has to adjust
# arrive here first and are removed at the end of the step.
COPY prod/php/zz-prod.ini prod/php/zz-prod-fpm.conf /tmp/overlay/
COPY examples/nginx/http.d/00-single-app.conf examples/nginx/http.d/10-behind-proxy.conf /tmp/overlay/

# PHP and php-fpm: production settings, the pool size of the host, and the
# vhost of this app. The vhost is the single-app shape with this domain, or the
# shape for a balancer that terminates TLS, with the range of that balancer.
RUN set -eu; \
    PHP_ABI="$(printf '%s' "${PHP}" | sed 's/^php//')"; \
    { test -d "/etc/php${PHP_ABI}" || { echo "prod: no /etc/php${PHP_ABI}, check PHP=${PHP}" >&2; exit 1; }; } \
    && install -m 0644 /tmp/overlay/zz-prod.ini "/etc/php${PHP_ABI}/conf.d/zz-prod.ini" \
    && sed -e "s|__MAX_CHILDREN__|${PHP_MAX_CHILDREN}|" \
           /tmp/overlay/zz-prod-fpm.conf > "/etc/php${PHP_ABI}/php-fpm.d/zz-prod.conf" \
    && case "${TRUST_FORWARDED_PROTO}" in \
         0) VHOST=/tmp/overlay/00-single-app.conf ;; \
         1) VHOST=/tmp/overlay/10-behind-proxy.conf ;; \
         *) echo "prod: TRUST_FORWARDED_PROTO must be 0 or 1" >&2; exit 1 ;; \
       esac \
    && rm -f /etc/nginx/http.d/* \
    && NAME="${APP_DOMAIN:-_}" \
    && sed -e "s|server_name  app.example.com;|server_name  ${NAME};|" \
           -e "s|server_name  app-lb.example.com;|server_name  ${NAME};|" \
           -e "s|set_real_ip_from   10.0.0.0/8;|set_real_ip_from   ${TRUSTED_PROXY};|" \
           "$VHOST" > /etc/nginx/http.d/00-app.conf \
    && rm -rf /tmp/overlay

# runit: one directory per service, each with a run script. runsvdir is PID 1,
# restarts a service that exits and reaps what the services leave behind.
COPY prod/runit/php/run /etc/service/php/run
COPY prod/runit/nginx/run /etc/service/nginx/run
RUN chmod 0755 /etc/service/php/run /etc/service/nginx/run \
  && mkdir -p /etc/service/php/supervise /etc/service/nginx/supervise \
  && chown -R app:app /etc/service

# The application mount point, and its writable directory.
RUN mkdir -p /var/www/app/public /var/www/app/storage \
  && chown -R app:app /var/www/app

# The image describes itself: versions.txt lists the tools it carries, the
# packages.txt the apk inventory. The loop writes a line only for a tool that is
# present, so this file is shorter than the one of the dev image and neither
# lies.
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
       command -v runsvdir      >/dev/null && printf 'runit %s\n'      "$(apk info -v 2>/dev/null | sed -n 's/^runit-\([0-9][^-]*\).*/\1/p' | head -n1)"; \
       true; \
     } > /etc/laserstack/versions.txt \
  && apk info -v | sort > /etc/laserstack/packages.txt

# 7.4 and 8.0 of the dev image preload libiconv, for the glibc iconv behavior.
# An empty value is no preload, and that is what every other series gets.
ENV LD_PRELOAD=${ICONV_PRELOAD}
ENV HEALTH_PATH=${HEALTH_PATH}

USER app
EXPOSE 8080
WORKDIR /var/www/app

# The vhost is the default server on 8080, so the request needs no Host header:
# it reaches the app whatever name the build baked in.
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD curl -fsS -o /dev/null "http://127.0.0.1:8080${HEALTH_PATH}"

CMD ["runsvdir", "-P", "/etc/service"]
