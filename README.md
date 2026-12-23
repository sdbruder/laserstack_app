# Laser Stack

This is the app container image for [Laserstack](https://github.com/sdbruder/laserstack).

## Images

Each directory builds one image. An image carries the newest PHP patch of its
series and runs on the newest Alpine release that still packages that series;
a series that no released branch carries yet runs on `edge`, and takes its
package from the repository that has it. `8.2` is a temporary exception: it
runs on `edge` + `edge/testing` from 2026-12-21 because `v3.22/community` has
not published PHP 8.2.37; it moves back when `v3.22` carries 8.2.37 on both
architectures.

| Directory | Alpine | PHP    | Series status                     |
| --------- | ------ | ------ | --------------------------------- |
| `7.4`     | 3.15   | 7.4.33 | end of life, final release        |
| `8.0`     | 3.16   | 8.0.30 | end of life, final release        |
| `8.1`     | 3.19   | 8.1.34 | end of life, final release        |
| `8.2`     | edge   | 8.2.37 | security fixes only (edge/testing stopgap) |
| `8.3`     | 3.25   | 8.3.38 | security fixes only               |
| `8.4`     | 3.25   | 8.4.29 | bug and security fixes            |
| `8.5`     | 3.25   | 8.5.14 | current stable                    |
| `8.6`     | edge   | 8.6.1  | released, not `latest`            |
| `octane`  | 3.25 (8.6) / official (8.2–8.5) | 8.2–8.6 | `laserstack/octane:8.2` … `:8.6`: official FrankenPHP for 8.2–8.5 (237–274 MB), static binary for 8.6 (192 MB) |

> **Security note (2026-12-21):** `8.2` builds from `alpine:edge` +
> `edge/testing` because `v3.22/community` is still on PHP 8.2.35. Both
> architectures now ship PHP **8.2.37**; the temporary libxml2/libxslt
> fallback was removed after Alpine's aarch64 edge rebuild. The watcher still
> monitors `v3.22/community` and emits `SWITCH_BACK_8_2` when `8.2.37` is
> available there on both architectures; `8.2` then moves back to
> `alpine:3.22` (issue #52). See `SECURITY-php-and-alpine.md`.

The JavaScript toolchain — `node`, `npm` and `yarn` — comes from the Alpine
release of the directory, as do `nginx`, `git` and `supervisor`. `7.4` and `8.0`
therefore carry node 16, the same age as their PHP series. That is deliberate: a
project that still needs PHP 7.4 or 8.0 is unlikely to run a newer node, and the
alternative is a second apk repository in those two directories, for a version
that matches no other part of the image. The versions an image really has are in
its own `/etc/laserstack/versions.txt`.

The `8.6` directory builds: Alpine carries `php86` in the `edge/testing`
repository, and the Dockerfile installs the series from there. PHP 8.6.0 was
released on 19 November 2026, and Alpine packaged the release in `edge/testing`
rather than promoting it straight to `edge/community`, so the pin stays until the
promotion happens; delete the `ARG PHP_REPO` line then, and nothing else changes.
The same repository carries `php86-pecl-memcached` 3.4.0 since 20 November, so
the image installs the extension with the rest of the series.
`latest` stays on `8.5` because `.github/workflows/nightly-publish.yml` sets
`APP_LATEST=8.5`.

A directory whose series lives outside `main` and `community` names its
repository in an `ARG PHP_REPO` line. `buildx.sh` reads that value, so the
version resolution installs the series the same way the Dockerfile does.

`.buildx-skip` holds one version directory per line. Blank lines and lines that
are not `major.minor` are ignored. It is empty at the moment.

Each image runs nginx (vhosts from `nginx-site.conf` on port 80) and php-fpm
under supervisord. Xdebug is loaded with `xdebug.mode=profile`, and `phpunit`
is the version `composer global require` resolved for that PHP series. Every
image from `7.4` to `8.6` carries the `memcached` extension, so a client can use
the memcached profile of the stack as a cache store. The
mysql client and the postgres client (`psql`, `pg_dump`) are installed, for
`laser mysql` and `laser psql` of
[laserstack](https://github.com/sdbruder/laserstack).

`buildx-orbstack.sh` tags each image `laserstack/app:<php-version>` and
`laserstack/app:<major.minor>`, and gives the `APP_LATEST` directory the
`latest` tag.

## What is inside an image

Every image writes its own inventory at build time, so the answer to "which php,
which composer, which node is in there" comes from the image and not from this
file:

```sh
docker run --rm --entrypoint cat laserstack/app:8.5 /etc/laserstack/versions.txt
docker run --rm --entrypoint cat laserstack/app:8.5 /etc/laserstack/packages.txt
```

`versions.txt` carries one tool per line: php, composer, phpunit, node, npm,
yarn, nginx, git and supervisor. A tool that an image does not carry has no
line, so the file of the production overlay is shorter than the file of the
image it builds on. `packages.txt` is `apk info -v`, the whole apk inventory, at
about 150 lines per image.

The standard series images never carry `frankenphp`: Laravel Octane lives in the
separate `laserstack/octane:8.2` … `laserstack/octane:8.6` images, one per PHP
series, which a stack pulls and runs only when a project asks for Octane.
FrankenPHP requires PHP 8.2+, so there is no octane image below 8.2. Images 8.2
to 8.5 (`octane/php/Dockerfile`, `ARG PHP_SERIES`) start from the official
`dunglas/frankenphp:<FRANKENPHP_VERSION>-php<series>-alpine` image (PHP ZTS,
rebuilt daily with PHP security patches), add bash, CA certificates and tzdata,
and install the PHP extensions Laravel needs with `install-php-extensions`
(pinning `redis-6.4.0`: the 6.4 configure needs a phpser header unless
`install-php-extensions` passes `--enable-redis-phpser=no`, which it only does
for >= 6.4.0). The 8.6 image (`octane/Dockerfile`) keeps the static FrankenPHP
binary that embeds PHP 8.6 and all its extensions, because the official PHP 8.6
image drops PECL that `install-php-extensions` needs for memcached and redis.
The app images stay the size of their series, and their smoke test asserts that
`frankenphp` is absent.

The table above is the policy: which Alpine release and which PHP series each
directory takes. Its patch versions are a snapshot of the day the table was
written — for the exact numbers, ask the image. `CHANGELOG.md` holds the changes
that matter (a series added or dropped, a base moved, a pin introduced), each
entry with the versions the images carried at that moment.


## Publishing

`buildx.sh` builds every directory for `linux/amd64` and `linux/arm64`, pushes
`laserstack/app:<major.minor>` and `laserstack/app:<php-version>`, and gives
`latest` to the newest directory (or to `APP_LATEST`, when set; the workflow
sets it to `8.5`, so `latest` tracks 8.5 and not the 8.6 release). It reads
`HUB_USER` and `HUB_PASSWORD` from the environment or from `.env`.

`BUILDX_CACHE=gha` turns on the GitHub Actions build cache. A failed cache
does not block the build; the script retries without it.

Before the push, the script builds the image for the platform of the machine,
runs `smoke.sh` on it, and publishes both platforms only if that passes. The
smoke test starts the container the way a user starts it and then asks the
container about itself: supervisord keeps nginx and php-fpm running, the vhost
answers through php-fpm, the php series matches the directory, every php package
of the Dockerfile is loaded, xdebug runs in profile mode, composer and phpunit
run, and `/etc/laserstack/versions.txt` agrees with what the tools report. A
failure skips that series — nothing of it is published, since the smoke test runs
immediately before its own push — and the run ends non-zero with the list of the
series that were not published, because the versions are independent of each
other.

The inventory of the tested image goes to the log, and — when a workflow runs
the script — to the summary page of the run.

`.github/workflows/nightly-publish.yml` runs the same script every night,
scheduled for 21:23 UTC, and on demand from the Actions tab. The minute is
deliberate: GitHub queues a scheduled run instead of starting it, and a run asked
for on the hour waits longest — with `0 1 * * *` the runs of 11–18 November all
started between 07:27 and 08:54 UTC. The hour moved from 00:23 to 22:23 on
19 November, and to 21:23 on 25 November, because the queue adds four to eight
hours either way, so the earlier request is what publishes earlier. It needs two
repository secrets:

| Secret         | Value                                            |
| -------------- | ------------------------------------------------ |
| `HUB_USER`     | Docker Hub user name                             |
| `HUB_PASSWORD` | Docker Hub access token with read and write access |


## Production images

`prod/` builds a second image of every series, `laserstack/app-prod:<major.minor>`,
for serving one application. The dev image of the same directory stays what it
is: `prod/` builds from the Alpine release and not from the dev image, because
`apk del` in a later layer leaves the bytes in the lower layers — a dev image
with the toolchain removed measured 331 MB, the same as the dev image.

| | dev `laserstack/app` | production `laserstack/app-prod` |
| --- | --- | --- |
| size, `7.4` / `8.0` / `8.5` | 277 / 249 / 328 MB | 79 / 55 / 94 MB |
| processes | supervisord, nginx, php-fpm, as root | runit, nginx, php-fpm, as uid 10001 |
| PHP | the series, plus xdebug | the series, no xdebug, `expose_php=Off` |
| toolchain | git, node, npm, yarn, sudo, vim, composer, phpunit, the database clients | none of them |
| vhost | every `*.test` name, root from the request | one root, `/var/www/app/public` |
| port | 80 | 8080 |
| body limit | 1 MiB at nginx | 100 MiB, matching php.ini |
| health check | none | `http://127.0.0.1:8080$HEALTH_PATH` |

The sizes are the `linux/arm64` images of 10 December 2026; every series builds
and passes `prod/smoke.sh`. The PHP packages are the ones the dev Dockerfile of
the series installs, minus xdebug, read from that file by `prod/lib.sh`, so the
two images cannot drift apart.

| File | What it does |
| ---- | ------------ |
| `prod/Dockerfile` | the image: nginx, php-fpm, runit, the PHP packages of the series, the unprivileged user, the vhost, the health check |
| `prod/build.sh` | builds one series, `--push`, `--scan` and `--sign` as in the dev build |
| `prod/buildx.sh` | builds, smoke-tests and publishes every series; the nightly publish runs it |
| `prod/smoke.sh` | starts the image with a read-only app mount and checks the user, the extensions, the absent toolchain, the vhost, the restart and the inventory |
| `prod/lib.sh` | reads the Alpine release and the PHP packages of a series from `<series>/Dockerfile` |
| `prod/php/` | `zz-prod.ini` and `zz-prod-fpm.conf`: production PHP settings and the pool |
| `prod/runit/` | one run script per service: `php`, `nginx` |

Build one series, and run it with the application mounted read-only:

```
./prod/build.sh 8.5
docker run --init -p 8080:8080 \
  -v /srv/app:/var/www/app:ro \
  -v app-storage:/var/www/app/storage \
  laserstack/app-prod:8.5
```

The vhost is the default server on 8080 with `server_name _`, so any Host
reaches the app. Bake one name instead — and, behind a balancer that terminates
TLS, take the scheme from `X-Forwarded-Proto`:

```
APP_DOMAIN=app.example.com TRUST_FORWARDED_PROTO=1 TRUSTED_PROXY=10.0.0.0/8 \
  ./prod/build.sh 8.5
```

The container user is `app`, uid 10001: the app mount must be readable by it, and
the directories the app writes (cache, sessions, storage) must belong to it. The
image holds no application code and no composer: build the vendor directory
before the image, or mount it.

`prod/buildx.sh` publishes `laserstack/app-prod:<major.minor>`,
`laserstack/app-prod:<php-version>` and `latest` (from `APP_LATEST`, as the dev
build). A series that fails is skipped and named at the end, as in `buildx.sh`.

## Dependency updates

`renovate.json5` configures [Renovate](https://docs.renovatebot.com/), and
`.github/workflows/renovate.yml` runs it on this repository. The run is
self-hosted: it uses a token of this repository, and not the hosted app. It
needs one repository secret:

| Secret          | Value                                                           |
| --------------- | --------------------------------------------------------------- |
| `RENOVATE_TOKEN` | classic token with the scopes `public_repo` and `workflow`, or a fine-grained token of this repository with Contents, Pull requests, Issues and Workflows set to read and write |

The `workflow` permission is necessary, because Renovate changes files in
`.github/workflows`. The GITHUB_TOKEN of the job will not do: a pull request
that a bot opens needs a manual approval before a workflow runs on it, and
`build-pull-request.yml` is that workflow.

The job runs every Monday at 04:00 UTC. That cron is the cadence of the
branches: `renovate.json5` holds no schedule of its own, so a manual dispatch of
the workflow behaves exactly like the scheduled run.

| Item | What Renovate does |
| ---- | ------------------ |
| `actions/checkout`, `docker/setup-qemu-action`, `renovatebot/github-action` | Pins each action to a commit digest, and keeps the pin current. The nightly publish runs with `HUB_PASSWORD`, so a moved tag is a supply chain risk |
| `runs-on: ubuntu-24.04` | Opens a pull request for a newer Ubuntu runner |
| `renovate-version` of `renovate.yml` | Bumps the pinned Renovate version. The manager reads the input of the action and knows the tag of the image |
| `ARG COMPOSER_VERSION` of every Dockerfile | Bumps the pinned composer, through the marker comment above the line. The version is a packagist release, and one version serves every series: composer 2.x needs PHP 7.2.5 or newer |
| `ARG FRANKENPHP_VERSION` of `octane/Dockerfile` and `octane/php/Dockerfile` | Bumps FrankenPHP: the static 8.6 binary and the `dunglas/frankenphp` base of 8.2–8.5 (`ARG PHP_SERIES` chooses the series at build time) |
| `FROM alpine:` of `8.3`, `8.4` and `8.5` | Proposes a newer stable Alpine, and waits for approval on the dependency dashboard |

Renovate never moves the `FROM alpine:` line of the other directories. The rule
above, "the newest Alpine release that still packages that series", is not
visible to Renovate: the Alpine that adds a release drops an older series, so
`7.4` to `8.1` hold the last Alpine that carries their series; `8.2` is the
temporary edge/testing stopgap and `8.6` is edge-only.

Three items stay hand-managed, on purpose:

- the apk packages. No Dockerfile writes a version, and the nightly publish
  rebuilds every image with `apk upgrade`, so a pin would hold every image
  back.
- the PHP patch version. `buildx.sh` resolves it from apk at build time, from
  the `#PHP` marker of each Dockerfile.
- the `phpunit` of the images. `composer global require phpunit/phpunit`
  resolves the newest phpunit that the series can run — 9.6 for 7.4 and 8.0,
  10.5 for 8.1, 11.5 for 8.2, 12.5 for 8.3, 13.4 for 8.4 and newer. A pin would
  replace that with a matrix of constraints per directory.

`build-pull-request.yml` builds the images that a pull request changes, and
pushes nothing: `docker build` and `./smoke.sh` for each changed version
directory, and `./prod/build.sh` plus `./prod/smoke.sh` when a file under
`prod/` or `examples/`, or the Dockerfile of a series, changes. It is the check of a Renovate pull request, and it needs the full
clone, because it diffs against the base branch. `buildx.sh` cannot serve: it
logs in and pushes.

Check a change of `renovate.json5` without a branch or a pull request:

```sh
docker run --rm -v "$PWD":/usr/src/app -w /usr/src/app \
  -e RENOVATE_CONFIG_FILE=/usr/src/app/renovate.json5 \
  renovate/renovate --platform=local --dry-run=lookup
```

The command prints every dependency it found and every update it would propose.
`--dry-run=extract` stops after the dependency extraction. The `local` platform
does not read the config of the repository, so the `RENOVATE_CONFIG_FILE`
variable is necessary. Add `--platform=github`, with `RENOVATE_TOKEN` and
`RENOVATE_REPOSITORIES=<owner>/<repo>`, to include the actions of the workflow:
those need a GitHub token for their lookup.


## Access

The repository is public: anyone can read, clone and fork it, and a fork is a
separate repository, so a stranger cannot write here.

Writing goes through a pull request. A ruleset protects `master`: deletion,
force pushes and direct pushes are blocked, and the `build pull request` check
must pass before a merge. Required approvals are zero, so the owner can merge a
pull request without a second person, and a second person can be added to the
repository later without a change here.

Only the owner has write access: no collaborators, no deploy keys. Two things
can still act on the repository, and both are deliberate:

- the `renovate` workflow, with the `RENOVATE_TOKEN` secret. It writes branches
  and pull requests, which the ruleset allows, and it cannot push to `master`.
- the GITHUB_TOKEN of a workflow. The repository default is read-only, and each
  workflow of this repository also states `permissions: contents: read`, so no
  workflow can write to the repository at all. `buildx.sh` publishes to Docker
  Hub instead.


## License

 Laser Stack (and this container image) is open-sourced software licensed under [BSD license](LICENSE.md).
