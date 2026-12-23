# Changelog

What changed in these images, and why. A new patch version does not belong
here: the nightly publish rebuilds every image, and each image carries its own
inventory — `/etc/laserstack/versions.txt`, see "What is inside an image" in
README.md.

An entry is for a decision: a series added or dropped, a base image moved, a pin
introduced, a layer added or removed. Each entry carries the versions the images
had at the moment of the entry, so the history keeps the numbers without a file
that goes stale the next morning.

## 2026-12-23

### FrankenPHP moves to separate laserstack/octane:8.2–8.6 images

The static Linux `frankenphp` binary (1.14.2) no longer sits in
`laserstack/app:8.6`: the standard image stays at its series size (about 341 MB)
and its smoke test asserts that `frankenphp` is absent. Laravel Octane lives in
separate images `laserstack/octane:8.2` … `laserstack/octane:8.6`, one per PHP
series. FrankenPHP requires PHP 8.2+, so there is no octane image below 8.2.
Images 8.2 to 8.5 (`octane/php/Dockerfile`, `ARG PHP_SERIES`) start from the
official `dunglas/frankenphp:<version>-php<series>-alpine` base (PHP ZTS,
updated daily with PHP security releases); 8.6 (`octane/Dockerfile`) keeps the
static FrankenPHP binary that embeds PHP 8.6 and all its extensions, because
the official PHP 8.6 image drops PECL. All add bash, CA certificates and
tzdata, and install the Laravel PHP extensions (pdo_mysql, pdo_pgsql, redis, memcached,
intl, gd, zip, xsl, sodium, pcntl, mysqli, mbstring, sockets) with
`install-php-extensions`, pinning `redis-6.4.0` (the 6.4 configure asks for a
phpser header unless install-php-extensions passes `--enable-redis-phpser=no`,
which it does only for >= 6.4.0). `php` is the real PHP CLI of the same series
as FrankenPHP. `octane/smoke.sh <image> <series>` checks the binary, the PHP
series, the extensions and the runner tools; `build.sh`, `buildx.sh` (both
architectures per series, scope `octane82` … `octane86`) and the pull request
workflow build, smoke-test and publish all five images next to the app images.
A stack pulls and runs only the image of the series of its Octane projects.
`ARG FRANKENPHP_VERSION` is now in `octane/Dockerfile`, still tracked by
Renovate; `laserstack/app-prod` is unchanged.

## 2026-12-21

### 8.2 moves to alpine:edge + edge/testing

`8.2` now builds from `alpine:edge` and takes `php82` from `edge/testing`.
Alpine's `v3.22/community` has not published PHP 8.2.36 or 8.2.37 (last
php82 commit 2026-10-22; still 8.2.35), while PHP 8.2 reaches end of
security support on 31 December 2026. Alpine rebuilt aarch64 edge at
16:11 UTC on 2026-12-21, so `edge/testing` now carries `php82 8.2.37-r0`
on both architectures against libxml2 2.15.4/libxslt 1.1.45. The temporary
simulation-gated v3.25 libxml2/libxslt fallback (used while aarch64 was
still 8.2.36 with `so:libxml2.so.2`) was removed from 8.2, 8.6 and prod
the same day. Both architectures resolve `php82-8.2.37-r0`.

This is temporary: the watcher monitors `v3.22/community` and emits
`SWITCH_BACK_8_2` when `8.2.37-r0` arrives on both architectures, then
8.2 moves back to `alpine:3.22` (issue #52). Renovate leaves the edge tag
alone, as with 8.6.

The local arm64 build of the merged tree passed dev and prod smoke tests;
the table below is that dev image's own inventory.

| dir | php | composer | phpunit | node | npm | yarn | nginx | git | supervisor | apk |
| --- | --- | -------- | ------- | ---- | --- | ---- | ----- | --- | ---------- | --- |
| `8.2` | 8.2.37 | 2.11.4 | 11.5.58 | 26.15.1 | 12.2.3 | 1.22.22 | 1.30.9 | 2.56.1 | 4.3.0 | 150 |

## 2026-12-10

### Production images, built from the Alpine release

`prod/` now publishes `laserstack/app-prod:<series>` for every series: nginx,
php-fpm, runit and the PHP packages that the dev Dockerfile of that series
installs, minus xdebug. No node, npm, yarn, git, sudo, vim, composer, phpunit,
or the database clients. The container runs as uid 10001, answers on 8080, has a
fixed document root and a health check.

The earlier overlay built on top of `laserstack/app` and removed the toolchain
with `apk del`. That removes files, not layers: it measured 331 MB, the same as
its base. The production image builds from the same Alpine release as the dev
image instead, and takes its PHP package list from `<series>/Dockerfile`, so the
two images keep one surface.

| series | dev | prod |
| ------ | --- | ---- |
| `7.4` | 277 MB | 79 MB |
| `8.0` | 249 MB | 55 MB |
| `8.1` | 331 MB | 77 MB |
| `8.2` | 308 MB | 77 MB |
| `8.3` | 317 MB | 83 MB |
| `8.4` | 321 MB | 85 MB |
| `8.5` | 328 MB | 94 MB |
| `8.6` | — | 95 MB |

The dev images are unchanged: the same directories, the same tools, the same
smoke test. `prod/buildx.sh` publishes the production images after them in the
nightly run, and `build-pull-request.yml` builds and smoke-tests one for a
changed series, or for a change under `prod/` and `examples/`.

### 8.3, 8.4 and 8.5 move to Alpine 3.25

`FROM alpine:3.25` instead of `3.24`, in those three directories. Alpine
released 3.25, and it still packages `php83`, `php84` and `php85`, so the rule
of the table holds: an image runs on the newest Alpine that carries its series.
Renovate found the release and held the bump for approval, because the same
Alpine drops the older series and only this table records which one. 8.3 joins
the approval group with the other two: PHP 8.3 carries security fixes until 31
December 2027, so its base keeps moving with the stable Alpine instead of
freezing at 3.24. `8.2` stays on 3.22 — 3.25 carries no `php82`, and that series
reaches its end of life on 31 December 2026.

The pull request built the directories and passed their smoke test; a local
build of the merged tree reports the versions below.

| dir | php | composer | phpunit | node | npm | yarn | nginx | git | supervisor | apk |
| --- | --- | -------- | ------- | ---- | --- | ---- | ----- | --- | ---------- | --- |
| `8.3` | 8.3.37 | 2.11.4 | 12.5.48 | 26.13.1 | 12.2.3 | 1.22.22 | 1.30.8 | 2.56.1 | 4.3.0 | 150 |
| `8.4` | 8.4.28 | 2.11.4 | 13.5.2 | 26.13.1 | 12.2.3 | 1.22.22 | 1.30.8 | 2.56.1 | 4.3.0 | 150 |
| `8.5` | 8.5.13 | 2.11.4 | 13.5.2 | 26.13.1 | 12.2.3 | 1.22.22 | 1.30.8 | 2.56.1 | 4.3.0 | 149 |

## 2026-11-25

### The nightly asks one hour earlier

`cron: "23 21 * * *"` instead of `"23 22 * * *"`. The runs on the 22:23 value,
20 to 24 November, started at 02:24 to 06:10 UTC, four to eight hours late, the
same band as before the move. The queue delay does not shrink, so one hour
earlier in the request is one hour earlier in the publish.

### The 8.6 image carries memcached

Alpine published `php86-pecl-memcached` 3.4.0-r0 in `edge/testing` on 20
November, built against 8.6.0, so the series takes the extension from apk like
every other one. `8.6/Dockerfile` installs it, and the exception that the
comment, `smoke.sh` and the README kept goes. The local build of the directory
passes its smoke test with 27 php packages loaded; the table below is that
image's own inventory.

| dir | php | composer | phpunit | node | npm | yarn | nginx | git | supervisor | apk |
| --- | --- | -------- | ------- | ---- | --- | ---- | ----- | --- | ---------- | --- |
| `8.6` | 8.6.0 | 2.11.2 | 13.4.8 | 26.13.1 | 12.2.1 | 1.22.22 | 1.30.7 | 2.56.1 | 4.3.0 | 151 |

## 2026-11-19

### The nightly asks two hours earlier

`cron: "23 22 * * *"` instead of `"23 0 * * *"`. The reason the request moved is
the queue delay itself: the first run on the 00:23 value, on 19 November, started
at 07:38 UTC, seven hours and fifteen minutes late, the same band as the `0 1 * * *`
runs before it, so moving the request is what moves the publish. The off-minute
stays.

### 8.6 is the release, still from the testing repository

PHP 8.6.0 was released on 19 November 2026, and Alpine packaged it in
`edge/testing` instead of promoting it straight to `edge/community`. The image
therefore stops publishing `8.6.0RC7` and publishes `8.6.0`, while keeping its
`ARG PHP_REPO` pin: that pin is what makes the package visible to
`alpine:edge` today. It goes when Alpine promotes the package, and the comments
and the README now say so.

## 2026-11-18

### The nightly is scheduled off the hour

`cron: "23 0 * * *"` instead of `"0 1 * * *"`. GitHub queues a scheduled run
instead of starting it, and the top of the hour is the worst time to ask: with
the old value the eight scheduled runs of 11–18 November started between 07:27
and 08:54 UTC, six to eight hours late, while the job itself takes about fifteen
minutes. No image was ever late by a day, but the hour was unpredictable; 01:23
makes the queue short and the morning predictable. The workflow and the README
say so.

## 2026-11-10

### The composer of every image is pinned (#4)

`ARG COMPOSER_VERSION` with a `# renovate: datasource=packagist
depName=composer/composer` marker, above the installer step of every Dockerfile,
and the installer now takes `--version`. A rebuild of one directory gives the
same composer instead of whatever the installer offered that day, and Renovate
keeps the pin current. One version serves every series: composer 2.x needs PHP
7.2.5 or newer.

### Every image describes itself (#4)

The images write two files at build time, and a reader asks the image instead of
the README:

- `/etc/laserstack/versions.txt`: php, composer, phpunit, node, npm, yarn,
  nginx, git, supervisor. A tool the image does not carry has no line.
- `/etc/laserstack/packages.txt`: `apk info -v`, the whole apk inventory.

The nightly publish prints the first file and, when a workflow runs the script,
copies it to the summary of the run.

### phpunit stays rolling on purpose (#4)

`composer global require phpunit/phpunit` keeps resolving the newest phpunit a
series can run — 9.6 for 7.4 and 8.0, 10.5 for 8.1, 11.5 for 8.2, 12.5 for 8.3,
13.4 for 8.4 and newer. Pinning it would need a constraint matrix per
directory, to reproduce what the resolver already does.

### Dependency automation (#1, #2, #5, issue #3)

- Self-hosted Renovate, Monday 04:00 UTC, from `.github/workflows/renovate.yml`.
  It pins the actions of the workflows to a commit digest, tracks the runner of
  every workflow, and proposes the Alpine bump of `8.4` and `8.5` with approval
  on the dependency dashboard. The Alpine tags of `7.4` to `8.3` are frozen: each
  holds the last Alpine release that still packages its PHP series.
- `build-pull-request.yml` builds the images a pull request changes, and pushes
  nothing.
- `master` is protected by a ruleset: pull request only, the `build pull
  request` check green, no force push, no branch deletion. Only the owner has
  write access, and a merged branch is deleted.
- The old `php81` branch was deleted; it was an ancestor of `master` and held
  nothing of its own.

### The images are smoke tested before they are published

`smoke.sh` starts one image the way a user starts it, and then asks it about
itself. `buildx.sh` runs it on a local build and pushes only when it passes, so a
broken image never reaches the registry; the build check of a pull request runs
it for every directory that changes.

What it proves, in about three seconds per image: supervisord keeps nginx and
php-fpm running; the vhost answers a request through php-fpm, with the php
version of the container in the answer; the php series is the series of the
directory; every php package of that Dockerfile is loaded as an extension; xdebug
runs in profile mode; composer and phpunit run, and the inventory agrees with
what they report. The expectation for the extensions comes from the Dockerfile,
so it cannot drift from the source: a package a directory installs must load as
an extension, and text in a comment does not count as an installation.

Verified on four series, and on three broken images that must fail: an Alpine
image without supervisord (the container exits), a vhost whose fastcgi target is
dead (answers 502), and a php-fpm pool that cannot bind (`BACKOFF` in
`supervisorctl`).

The inventory now replaces the pull that used to happen after the push: nothing
comes back from the registry anymore, and the record in the log and the summary
belongs to the image that was tested.

`buildx.sh` removes its builder on any exit now, through a trap, and removes a
builder that an earlier run left behind before it creates one. A smoke failure
stops the script before its last instruction, so without that trap the first
good run would leave a builder and the next run would fail on `buildx create`
instead of on the image.

A series that fails no longer stops the run: the versions are independent, so the
failure is recorded, that series is skipped, and the run ends non-zero with the
list of what was not published:

```
buildx.sh: not published: 8.4(smoke)
```

The version that fails is never published — it is smoked immediately before its
own push — and the versions after it still are. The `EXIT` trap removes the local
copy of a tested image too, so no failure path leaves an image behind, and every
command in it carries `|| true`: for the last series the image is already gone by
then, and a cleanup command that fails under `set -e` makes a successful run exit
non-zero with nothing at all in the log.

### 7.4 and 8.0 get the four extensions the other series carry

The smoke test asked 7.4 for sodium and xsl and found neither, and 8.0 was the
same. The check then followed each Dockerfile instead of a fixed list, which is
the right rule for a check that must not drift from its source — but it also let
the two oldest images stay smaller than the rest.

Decision: make them equal. `php7-sodium php7-xsl php7-pcntl php7-sockets` in
`7.4/Dockerfile`, and the `php8-` names in `8.0/Dockerfile`. Alpine 3.15 and 3.16
package all four, so nothing else about those frozen images moves: the same
Alpine release, the same PHP patch, the same composer pin. The smoke test derives
its expectation from the Dockerfile, so from the next build on it requires them.

### Versions of the published images at 2026-11-10

| dir | php | composer | phpunit | node | npm | yarn | nginx | git | supervisor | apk |
| --- | --- | -------- | ------- | ---- | --- | ---- | ----- | --- | ---------- | --- |
| `7.4` | 7.4.33 | 2.11.1 | 9.6.38 | 16.20.2 | 8.1.3 | 1.22.17 | 1.20.2 | 2.34.8 | 4.2.2 | 119 |
| `8.0` | 8.0.30 | 2.11.1 | 9.6.38 | 16.20.2 | 8.10.0 | 1.22.19 | 1.22.1 | 2.36.6 | 4.2.4 | 118 |
| `8.1` | 8.1.34 | 2.11.1 | 10.5.66 | 20.15.1 | 10.2.5 | 1.22.19 | 1.24.0 | 2.43.7 | 4.2.5 | 152 |
| `8.2` | 8.2.35 | 2.11.1 | 11.5.57 | 22.23.4 | 11.6.4 | 1.22.22 | 1.28.3 | 2.49.1 | 4.2.5 | 147 |
| `8.3` | 8.3.36 | 2.11.1 | 12.5.43 | 24.22.1 | 11.12.1 | 1.22.22 | 1.30.6 | 2.54.0 | 4.3.0 | 148 |
| `8.4` | 8.4.27 | 2.11.1 | 13.4.6 | 24.22.1 | 11.12.1 | 1.22.22 | 1.30.6 | 2.54.0 | 4.3.0 | 148 |
| `8.5` | 8.5.12 | 2.11.1 | 13.4.6 | 24.22.1 | 11.12.1 | 1.22.22 | 1.30.6 | 2.54.0 | 4.3.0 | 147 |
| `8.6` | 8.6.0RC5 | 2.11.1 | 13.4.6 | 24.22.1 | 12.2.1 | 1.22.22 | 1.30.6 | 2.56.0 | 4.3.0 | 144 |

The composer of the published images is still 2.11.1: they were built at 08:05
UTC, and 2.11.2 appeared at 09:12 the same morning. That is the drift the pin of
this entry removes — the next rebuild of a directory carries the pinned version
whatever the installer offers.

### The old node in `7.4` and `8.0` stays

The table makes one fact visible: `node` in `7.4` and `8.0` is 16.20.2, because
those directories take their JavaScript toolchain from Alpine 3.15 and 3.16.
Node 16 is end-of-life, and no file said so before the table existed.

Decision: keep it. The JavaScript toolchain of an image follows the Alpine
release of its directory — the same rule that fixes its PHP series — and a
project that still needs PHP 7.4 or 8.0 is unlikely to run a newer node. The
alternative is a second apk repository in those two directories, for a version
that matches no other part of the image. So `7.4` and `8.0` carry node 16 until
the day their Alpine release carries something else, and those two directories
are frozen by the PHP series they serve.
