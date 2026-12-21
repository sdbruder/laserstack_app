# PHP security releases and Alpine packaging

Standing reference for PHP security releases as they reach the `laserstack/app`
and `laserstack/app-prod` images. Updated 2026-12-17 (UTC). Update the
*Current state* section at the end after each release or Alpine packaging move instead of
researching the links and traps again.

## 1. Sources of data

### PHP upstream

| What | Where | Notes |
| ---- | ----- | ----- |
| Releases and dates per series | `https://www.php.net/releases/index.php?version=8.4&max=4&json` | The JSON object includes non-release keys; keep only keys matching `^[0-9]+\.[0-9]+\.[0-9]+$`. |
| Branch lifecycle (`stable`, `security`, `eol`) and EOL dates | `https://www.php.net/releases/branches.php` with `Accept: application/json` | Returns every branch with `latest`, `initial_release`, `active_support_end`, `security_support_end`. |
| Release announcements | `https://www.php.net/archive/2026.php`, `https://news-web.php.net/php.announce/` | The PHP security team announces upcoming coordinated releases here before the fixes are public. |
| Fixed CVEs and GHSAs per version | `https://www.php.net/ChangeLog-8.php#8.4.28` (anchors are version numbers), `https://www.php.net/ChangeLog-7.php` for 7.x | Each entry reads `Fixed GHSA-… (…). (CVE-…).` |
| Advisory database | `https://github.com/php/php-src/security/advisories` | GHSA entries; the changelog links to them by GHSA id. |
| Release archive pages | `https://www.php.net/releases/8.4.28.php` | Redirects to the release page. |

Commands used:

```sh
# upstream versions and dates per series
for v in 8.2 8.3 8.4 8.5 8.6; do
  printf 'PHP %s: ' "$v"
  curl -fsSL "https://www.php.net/releases/index.php?version=$v&max=4&json" \
    | jq -r 'to_entries[] | select(.key|test("^[0-9]+\\.[0-9]+\\.[0-9]+$")) | "\(.key) \(.value.date)"' \
    | head -3 | paste -sd ', ' -
done

# lifecycle
curl -fsSL -H 'Accept: application/json' https://www.php.net/releases/branches.php \
  | jq -r '.[] | select(.branch|test("^(7|8)\\.|^8\\.")) | [.branch,.latest,.state,.security_support_end[0:10]]|@tsv'

# CVEs/GHSAs of one release
curl -fsSL https://www.php.net/ChangeLog-8.php \
  | sed -n '/id="8.4.28"/,/id="8.4.27"/p' | grep -E 'CVE-|GHSA-'
```

### Alpine Linux

| What | Where | Notes |
| ---- | ----- | ----- |
| The package a build will actually install | `https://dl-cdn.alpinelinux.org/alpine/<branch>/<repo>/<arch>/APKINDEX.tar.gz` | The source of truth. Check both `aarch64` and `x86_64`: builders publish per arch and can lag. |
| Index publication time | `curl -sSI <APKINDEX URL>` → `last-modified` / `etag` | Cheap polling; download the index only when the header changes. |
| Packaging history and commit messages | Official Alpine aports: `https://gitlab.alpinelinux.org/alpine/aports` | Branches: `3.22-stable`, `3.25-stable`, `master` (edge). Paths: `community/phpXY`; PHP 8.6 is `testing/php86`. Commits look like `community/php85: security upgrade to 8.5.13`. The GitHub `alpinelinux/aports` repository is a mirror only; builds and checks here do not use it. |
| Alpine's own CVE list for a package revision | `# secfixes:` block in the APKBUILD on the official Alpine GitLab (`pkgver`/`pkgrel` at the top) | Raw: `https://gitlab.alpinelinux.org/alpine/aports/-/raw/3.25-stable/community/php85/APKBUILD`. This is a research aid, not a build-job dependency. |
| Package browser | `https://pkgs.alpinelinux.org/packages?name=php85&branch=v3.25&repo=community&arch=aarch64` | Convenient human view of the same index. |
| Alpine releases and support | `https://alpinelinux.org/releases/` | Branches currently published go up to `v3.25`. |

Commands used:

```sh
# current package version in one branch/repo/arch
pkgver() { # branch repo arch pkg
  curl -fsSL "https://dl-cdn.alpinelinux.org/alpine/$1/$2/$3/APKINDEX.tar.gz" \
    | tar xzO APKINDEX \
    | awk -v pkg="$4" 'BEGIN{RS="";FS="\n"} {p="";v=""; for(i=1;i<=NF;i++){if($i ~ "^P:") p=substr($i,3); if($i ~ "^V:") v=substr($i,3)} if(p==pkg) print v}' \
    | sort -V | tail -1
}
pkgver v3.25 community aarch64 php85
pkgver v3.25 community x86_64  php85

# packaging commits for one series (official Alpine GitLab API)
curl -fsSL 'https://gitlab.alpinelinux.org/api/v4/projects/alpine%2Faports/repository/commits?ref_name=3.25-stable&path=community%2Fphp85&per_page=5' \
  | jq -r '.[] | "\(.committed_date) \(.title)"'

# Alpine's secfixes for the current package (official Alpine GitLab raw)
curl -fsSL 'https://gitlab.alpinelinux.org/alpine/aports/-/raw/3.25-stable/community/php85/APKBUILD' \
  | grep -n '^pkgver=\|^pkgrel=\|^# secfixes:'
```

Notes:

- **Build jobs do not depend on package repository mirrors for secfixes.**
  `buildx.sh` and `prod/buildx.sh` only run `apk update && apk upgrade` and
  `apk add` against the Alpine repository URLs written in the Dockerfiles
  (`dl-cdn.alpinelinux.org`). They never query aports, GitHub mirrors, OSV or
  `secfixes` metadata. Whether a fix reached an image is decided after the push
  from the upstream PHP release notes and the installed package versions on
  both architectures. The sources below are for human review and the release
  procedure, not steps inside the build scripts.
- Alpine records `secfixes` in the APKBUILD as comments keyed by the package
  version-revision (`8.5.13-r0:`). The commit that bumps `pkgver` is the signal
  that the CVE list exists; the APKINDEX `last-modified` is the signal that the
  package is actually installable.
- The OSV API (`https://api.osv.dev/v1/query`) returned 0 entries for all
  current `Alpine:v3.2x` PHP packages on 2026-12-17. Do not rely on OSV alone
  for Alpine PHP fixes; use the APKBUILD `secfixes` block and the upstream
  changelog.
- Stable branches may skip a series. `v3.22` `php82` has stayed at `8.2.35-r0`
  since 2026-10-22 even though upstream released `8.2.36` on 2026-11-19 and
  Alpine's `master` `testing/php82` went to `8.2.36`. Check the actual branch
  index or commit log, not an assumption that the branch follows upstream.

## 2. How these images pick PHP

- Each dev directory (`7.4/` … `8.6/`) has a `Dockerfile` with a `FROM`
  Alpine line, a `#PHP phpXY` marker, and (only for 8.6) `ARG PHP_REPO=`.
- No Dockerfile pins a PHP package version. The build runs `apk update &&
  apk upgrade` and `apk add` at build time, so a rebuild after Alpine moves a
  package picks the new package up.
- `buildx.sh` reads `FROM`, `#PHP` and `ARG PHP_REPO` from the directory,
  resolves the current package version with `apk add --repository=… $PHP` in a
  container, and publishes `laserstack/app:<series>`, `:<php-version>` and
  `:latest` (`APP_LATEST=8.5` in the workflow).
- `prod/lib.sh` derives the production image's Alpine release, PHP package,
  package repository and php package list from the dev Dockerfile. `prod/
  Dockerfile` builds from the Alpine release, not from the dev image.
  `prod/buildx.sh` publishes `laserstack/app-prod:<series>`,
  `:<php-version>` and `:latest` (8.5).
- `.github/workflows/nightly-publish.yml` runs both scripts: schedule
  `23 21 * * *` UTC (GitHub queues scheduled runs four to eight hours late) and
  `workflow_dispatch`. Pull requests run `build-pull-request.yml`; master
  pushes require a PR and the `build` check.
- The production step runs with `if: ${{ !cancelled() }}`: if the dev step
  exits non-zero because one series (usually 8.6 on edge) was skipped, the
  production images of the other series still publish. Before PR #32
  (2026-12-17) a single failed dev series skipped the whole production step.
- Both `8.6/Dockerfile` and `prod/Dockerfile` have a temporary fallback for
  Alpine's lagging aarch64 edge repository: they simulate the `apk add` first,
  and if the error names `so:libxml2.so.2`, they install `libxml2@v325` and
  `libxslt@v325` from the official Alpine `v3.25/main` repository before the
  real install. That gives the old arm64 `php86-8.6.0-r0` the libxml2 2.13 /
  libxslt 1.1.43 pair it was built against. On x86_64 (and on aarch64 once
  Alpine publishes the rebuild) the simulation succeeds, no repo line is added
  and no pin is installed. `prod/lib.sh` also starts its package scan at the
  `set -- --repository=` line so it picks up the 8.6 list.
  **Removal condition:** remove the fallback from both Dockerfiles once Alpine's
  `edge/testing/aarch64` `php86` packages no longer depend on
  `so:libxml2.so.2` (check `pkgver` and the `php86-*` `D:` lines in the aarch64
  APKINDEX). `.github/workflows/php-alpine-watch.yml` checks this every 30
  minutes and opens the issue *Remove 8.6 libxml2/libxslt fallback* when it is
  true. Then rebuild 8.6 so the images pick up edge's libxml2/libxslt; the
  fallback is dormant until then, but leave it no longer than necessary.
- Renovate never bumps `FROM alpine:` for the older directories; the rule is
  "the newest Alpine release that still packages that series". PHP 8.6 runs on
  `alpine:edge` with `php86` from
  `https://dl-cdn.alpinelinux.org/alpine/edge/testing`; if Alpine promotes
  `php86` to `edge/community`, remove the `ARG PHP_REPO` line from
  `8.6/Dockerfile` (README says this too).

## 3. Rebuild procedure for a PHP security release

1. **Read the upstream notice** on php.net (`archive/YYYY.php`), the php.announce
   thread and the changelog anchors. Record fixed versions and CVE/GHSA ids.
2. **Watch Alpine packaging** on both architectures:
   - `3.22`: `v3.22/community/aarch64` and `x86_64` for `php82`
   - `3.25`: `v3.25/community/aarch64` and `x86_64` for `php83`, `php84`, `php85`
   - edge: `edge/testing/aarch64` and `x86_64` for `php86`
   Poll `last-modified` on the APKINDEX URLs, download the index when it changes
   and check the package version. Do not dispatch when only one architecture
   has moved: the two legs of one buildx build resolve packages separately and
   can publish different revisions. On 2026-11-19 the `8.2` arm64 leg picked up
   nginx `r7` while amd64 had `r8`; a dispatch at 12:40 UTC rebuilt both legs.
3. **Dispatch the publish** (`workflow_dispatch` starts promptly compared with
   the scheduled queue):
   ```sh
   gh workflow run nightly-publish.yml --ref master
   gh run list --workflow nightly-publish.yml --limit 3
   gh run watch <run-id> --compact
   ```
   The run can end red while a series is skipped (today usually `8.6` on edge).
   Check the step log for `not published:` and confirm the production step ran.
4. **Verify the published tags on both architectures** (`docker run` does not
   pull automatically; always `docker pull` first, otherwise you inspect a
   stale local image):
   ```sh
   docker pull laserstack/app:8.5 laserstack/app-prod:8.5
   for p in linux/amd64 linux/arm64; do
     docker run --rm --platform "$p" --entrypoint sh laserstack/app:8.5 \
       -c 'cat /etc/alpine-release; apk info -v | grep "^php85-" | head -3; grep "^php " /etc/laserstack/versions.txt'
     docker run --rm --platform "$p" --entrypoint sh laserstack/app-prod:8.5 \
       -c 'apk info -v | grep "^php85-8" | head -3'
   done
   docker buildx imagetools inspect laserstack/app-prod:8.5
   ```
   `latest` must share the digest of `8.5`.
5. Update the README snapshot table and `CHANGELOG.md` when patch versions
   move (same edits as the `laserstack-version-drift-refresh` procedure).

### Monitoring automation

`.github/workflows/php-alpine-watch.yml` is the remote monitor; its cron is
`7,37 * * * *` plus `workflow_dispatch`, with `contents: read`, `issues:
write` and `actions: write`. Its script `.github/scripts/php-alpine-watch.sh`:

- downloads the official APKINDEX for `v3.22/community` (`php82`),
  `v3.25/community` (`php83`, `php84`, `php85`) and `edge/testing` (`php86`) on
  both `aarch64` and `x86_64`;
- compares the normalized PHP versions with the `README.md` snapshot. When a
  series is newer on both architectures, it opens or updates the issue
  **PHP Alpine package drift** (with a hidden `<!-- php-drift: … -->` marker),
  dispatches `nightly-publish.yml --ref master` once for each distinct marker,
  and does not dispatch again while the issue and marker are unchanged. When
  Alpine matches `README.md` again it closes the issue;
- checks the `php86-*` `D:` lines in `edge/testing/aarch64`. When no package
  depends on `so:libxml2.so.2`, it opens the issue **Remove 8.6
  libxml2/libxslt fallback**; once the fallback is gone from the Dockerfiles it
  closes that issue.
- checks `v3.22/community` `php82` on both architectures and, when it reaches
  `8.2.37-r0` on both, logs `SWITCH_BACK_8_2` and opens the issue **PHP 8.2
  ready to switch back to v3.22** (closes it if the condition clears). This
  gives a GitHub issue notification even when the local Mac is off.

The workflow uses the repository `GITHUB_TOKEN`; do not replace it with
ad-hoc local loops for long-term monitoring. **GitHub Actions schedule starts
are heavily delayed in this repo:** from 2026-12-17 13:30 UTC through
2026-12-18 14:53 UTC the workflow had one manual run and five scheduled runs
(18:36, 22:27, 01:40, 07:59, 14:52 UTC) — gaps of 3–7 hours, not 30 minutes.
The scheduled workflow remains the outside-the-Mac monitor, but do not rely on
its cron for prompt reaction during an active release window; use
`workflow_dispatch` or a local poll when minutes matter. True minute-level
outside-the-Mac monitoring needs an external timer (for example a systemd
timer on cax21) calling `workflow_dispatch` or opening the issue.

For the release window a local supervised service
(`php-sec-retry` running `/tmp/laserstack-php-retry.sh`) polls every 2 minutes.
It stays active across piecemeal Alpine updates (the watcher deduplicates
re-dispatches per drift marker) and exits only after a dispatch and all five
series match `README.md`, or when stopped manually. It runs under the omp
worker daemon (`__omp_worker_daemon`, PPID 1), so closing this omp session does
not stop it, but it is local to this Mac: notebook sleep pauses its polls and
reboot/logout/process cleanup stops it. The GitHub Actions workflow is the
durable outside-the-Mac monitor.

## 4. Current state (2026-12-21 ~17:05 UTC)

### Series we publish

| Dir | Dockerfile base | Alpine branch | PHP package, repo | Package now (aarch64 / x86_64) | Upstream latest | PHP status (security end) |
| --- | --------------- | ------------- | ----------------- | ------------------------------ | --------------- | ------------------------- |
| `7.4` | `alpine:3.15` | v3.15 | `php7`, community | `7.4.33-r1` / `7.4.33-r1` | `7.4.33` | eol, 2022-11-28 |
| `8.0` | `alpine:3.16` | v3.16 | `php8`, community | `8.0.30-r0` / `8.0.30-r0` | `8.0.30` | eol, 2023-11-26 |
| `8.1` | `alpine:3.19` | v3.19 | `php81`, community | `8.1.34-r0` / `8.1.34-r0` | `8.1.34` | eol, 2025-12-31 |
| `8.2` | `alpine:edge` | edge | `php82`, **testing** (`ARG PHP_REPO`) | `8.2.37-r0` / `8.2.37-r0` | `8.2.37` | security, 2026-12-31 |
| `8.3` | `alpine:3.25` | v3.25 | `php83`, community | `8.3.38-r0` / `8.3.38-r0` | `8.3.38` | security, 2027-12-31 |
| `8.4` | `alpine:3.25` | v3.25 | `php84`, community | `8.4.29-r0` / `8.4.29-r0` | `8.4.29` | stable, security end 2028-12-31 |
| `8.5` | `alpine:3.25` | v3.25 | `php85`, community | `8.5.14-r0` / `8.5.14-r0` | `8.5.14` | stable, security end 2029-12-31 |
| `8.6` | `alpine:edge` | edge | `php86`, **testing** (`ARG PHP_REPO`) | `8.6.1-r0` / `8.6.1-r0` | `8.6.1` | stable, security end 2030-12-31 |

Notes on the table:

- `8.3`, `8.4`, `8.5` are published on both architectures: aarch64 indexes
  picked up `php83 8.3.38-r0`, `php84 8.4.29-r0` and `php85 8.5.14-r0` at
  17:28 UTC on 2026-12-20; run `50657852407` (17:38–17:57 UTC, commit
  `1d22877`) pushed `8.3.38`, `8.4.29`, `8.5.14` for dev at 17:42–17:45 UTC
  and prod at 17:53–17:55 UTC. Both arches now match `README.md`; `latest` is
  8.5 (`8.5.14` both arches). A duplicate run `50658059241` was cancelled
  after fixing the drift-marker regex (PR #49).
- `8.6` is published on both architectures: Alpine `edge/testing` aarch64
  rebuilt `php86 8.6.1-r0` at 16:11 UTC on 2026-12-21; run `50849099711`
  (16:42–17:00 UTC, commit `91c7ba3`) pushed `8.6.1`/`8.6` dev 16:44 UTC and
  prod 16:56 UTC. Both arches use edge libxml2 `2.15.4-r0` + libxslt
  `1.1.45-r0`; the v3.25 fallback was removed in PR #54.
- `8.2` switched to `alpine:edge` + `edge/testing` on 2026-12-21 (PR #51)
  because `v3.22/community` is still `8.2.35-r0` (last commit 2026-10-22).
  Alpine's aarch64 edge index rebuilt at 16:11 UTC on 2026-12-21, so both
  architectures now have `php82 8.2.37-r0` against edge libxml2 2.15.4;
  run `50849099711` pushed `8.2.37`/`8.2` dev 16:50 UTC and prod 16:58 UTC.
  The fallback was removed in PR #54. README snapshot is `8.2.37`; watcher
  emits `SWITCH_BACK_8_2` when `v3.22/community` reaches `8.2.37` on both
  architectures, then 8.2 moves back to `alpine:3.22` (issue #52).
- `8.6` is on `alpine:edge`, `edge/testing`; both architectures now carry
  `php86-8.6.1-r0` built against edge libxml2 2.15.4 / libxslt 1.1.45, so no
  v3.25 fallback or pinned library remains.
- Only `8.2`–`8.6` are upstream-supported PHP branches today. `7.4`, `8.0` and
  `8.1` are EOL and frozen at 7.4.33/8.0.30/8.1.34; do not expect Alpine to
  patch them.

### Docker Hub and workflow state

- Last failed scheduled nights: 2026-12-15 (8.6 `php86`/libxml2 during load),
  2026-12-16 and 2026-12-17 (8.6 push on arm64), all failing after / around the
  8.6 series; production tags stayed on the 2026-12-14 publish.
- Fix merged: PR #32 / commit `c09a65d` (2026-12-17) adds
  `if: ${{ !cancelled() }}` to the production step in
  `.github/workflows/nightly-publish.yml`.
- Verification `workflow_dispatch` run `50053455050` (2026-12-17 12:31–12:47
  UTC, commit `c09a65d`) proved the fix: the dev step failed only on
  `8.6(push)`, and the production step still ran and failed only on
  `8.6(push)`. Dev tags `7.4`–`8.5` published 12:34–12:42 UTC; prod tags
  `7.4`–`8.5` published 12:43–12:46 UTC (including `latest` = 8.5). `8.6` was
  not republished and remains on the 2026-12-14 build.
- Before this dispatch, the 2026-12-17 01:50 nightly had left dev `8.6` on
  2026-12-14 09:37 UTC and every `app-prod` tag on 2026-12-14 09:50–09:54 UTC.
- The 8.6 build failure was specific to `alpine:edge`/`edge/testing`; the
  fallback described above fixes it. Local arm64 verification on 2026-12-17:
  `docker build ./8.6` + `./smoke.sh` and `./prod/build.sh 8.6` +
  `./prod/smoke.sh` both pass (php 8.6.0, 27 extensions, prod 96 MB).
- `workflow_dispatch` run `50060989375` finished green in 16m9s: the dev step
  and the production step both completed on the `b05e5ca` fix, publishing
  8.6 (and all other series) on both architectures. `laserstack/app:8.6` was
  pushed at 2026-12-17 13:14:34 UTC and `laserstack/app-prod:8.6` at 13:25:01
  UTC. The PHP package stays 8.6.0; only the temporary libxml2/libxslt pair on
  the arm64 leg comes from v3.25.
- `workflow_dispatch` run `50165915806` (2026-12-17 21:49–22:05 UTC, commit
  `161b420`) finished green: dev tags pushed at 21:53 UTC and prod tags at
  22:02 UTC. Verified `laserstack/app:8.5` and `laserstack/app-prod:8.5`:
  linux/amd64 has `php85-8.5.14-r0`, linux/arm64 has `php85-8.5.13-r0`;
  `latest` shares the `8.5` digest on both repositories. `8.4`/`8.6` were
  rebuilt with unchanged 8.4.28 / 8.6.0 packages.
- `workflow_dispatch` run `50170705145` (2026-12-17 22:15–22:34 UTC, commit
  `df98493`) finished green after x86_64 `php84 8.4.29-r0` appeared: dev 8.4
  tags pushed 22:20 UTC, prod 8.4 tags 22:31 UTC. Verified `laserstack/app:8.4`
  and `laserstack/app-prod:8.4`: linux/amd64 `php84-8.4.29-r0`, linux/arm64
  `php84-8.4.28-r0`. 8.5 rebuilt with the same arch split; 8.6 still 8.6.0.
- `workflow_dispatch` run `50208903628` (2026-12-18 02:22–02:42 UTC, commit
  `423741a`) finished green after x86_64 `php83 8.3.38-r0` appeared: dev 8.3
  tags pushed 02:30 UTC, prod 8.3 tags 02:40 UTC. Verified `laserstack/app:8.3`
  and `laserstack/app-prod:8.3`: linux/amd64 `php83-8.3.38-r0`, linux/arm64
  `php83-8.3.37-r0`. 8.4/8.5 kept amd64 8.4.29/8.5.14 and arm64 old; 8.6
  still 8.6.0.
- `workflow_dispatch` run `50229475736` (2026-12-18 05:05–05:23 UTC, commit
  `1491b22`) finished green after x86_64 `php86 8.6.1-r0` appeared: dev 8.6
  tags pushed 05:07 UTC, prod 8.6 tags 05:19 UTC. Verified `laserstack/app:8.6`
  and `laserstack/app-prod:8.6`: linux/amd64 `php86-8.6.1-r0` with
  libxml2 2.15.4/libxslt 1.1.45; linux/arm64 `php86-8.6.0-r0` with pinned
  libxml2 2.13.9/libxslt 1.1.43. `latest` remains 8.5 (rebuilt same content).
- Watcher-dispatched run `50657852407` (2026-12-20 17:38–17:57 UTC, commit
  `1d22877`) finished green after aarch64 `8.3.38`, `8.4.29` and `8.5.14`
  landed: dev tags updated 17:42–17:47 UTC and prod tags 17:53–17:55 UTC
  (`8.3`, `8.4`, `8.5`, `8.6`, `latest`, `8.2.35`). This completed both
  architectures for 8.3/8.4/8.5. The watcher opened drift issue #48 and
  dispatched a duplicate run `50658059241`; cancelled after PR #49 fixed the
  drift-marker regex. Issue #48 closed after README update.
- `workflow_dispatch` run `50785569943` (2026-12-21 10:59–11:17 UTC, commit
  `3634f1a`) finished green after moving 8.2 to `alpine:edge` +
  `edge/testing`: dev `8.2.37`/`8.2` pushed 11:07 UTC, prod `8.2.37`/`8.2`
  pushed 11:15 UTC. The run log confirms `php 8.2.37` on x86_64; local arm64
  dev/prod builds verified `php82-8.2.36-r0` with pinned
  `libxml2-2.13.9-r5`/`libxslt-1.1.43-r4`. Deadline issue #44 closed;
  switch-back monitoring tracked in issue #52.
- `workflow_dispatch` run `50849099711` (2026-12-21 16:42–17:00 UTC, commit
  `91c7ba3`) finished green after Alpine's aarch64 edge rebuild: dev `8.6.1`
  and `8.2.37` pushed 16:44/16:50 UTC; prod pushed 16:56/16:58 UTC. Run log
  confirms `php 8.6.1` and `php 8.2.37` on x86_64; local arm64 dev/prod
  builds verified `php82-8.2.37-r0` and `php86-8.6.1-r0` with
  libxml2 2.15.4/libxslt 1.1.45 and no fallback. README updated to 8.2.37 /
  8.6.1; fallback removed from 8.2, 8.6 and prod in PR #54.
- Remote monitoring is `.github/workflows/php-alpine-watch.yml` (see
  *Monitoring automation* above). A local 2-minute retry service is active
  during the 2026-12-17 release window because GitHub schedule runs are late;
  it continues across piecemeal series updates and exits after all five series
  match `README.md` (or manually).

### 8.2 contingency (2026-12-18)

**Status 2026-12-21:** switch executed early: `8.2` now runs on `alpine:edge`
+ `edge/testing` (PR #51, commit `3634f1a`), because `v3.22/community` is
still `8.2.35-r0`. Alpine's aarch64 edge index rebuilt at 16:11 UTC on
2026-12-21, so both architectures resolve `php82-8.2.37-r0`; run
`50849099711` published both; the fallback was removed in PR #54. README
snapshot is `8.2.37`. We still monitor `v3.22/community`; watcher emits
`SWITCH_BACK_8_2` and opens **PHP 8.2 ready to switch back to v3.22** when it
publishes `8.2.37-r0` on both architectures, then switch 8.2 back to
`alpine:3.22` and remove the edge/testing stopgap. Tracked in issue #52.
Historical analysis below:

`v3.22/community` `php82` has not moved since 2026-10-22 (`8.2.35-r0`):
no `8.2.36` or `8.2.37` commit, no open aports MR/issue for `php82`, while
the `v3.22-stable` branch itself is active (busybox/valkey commits on
2026-12-16/17). PHP 8.2 security support ends 2026-12-31.

**Deadline (set 2026-12-18): 2026-12-24 00:00 UTC.** If
`v3.22/community` has not published `php82 8.2.37-r0` on both architectures
by then, switch `8.2` to `alpine:edge` with
`ARG PHP_REPO=https://dl-cdn.alpinelinux.org/alpine/edge/testing` as the
stopgap, apply the same simulation-gated v3.25 libxml2/libxslt fallback as
8.6 for aarch64, rebuild/publish, update README/CHANGELOG, and record the
removal note. If `v3.22` publishes first, stay on 3.22 and close the deadline
issue. Tracked in issue #44.

Options checked against official APKINDEX/APKBUILD on 2026-12-18:

- No newer stable branch carries `php82`: `v3.23`, `v3.24` and `v3.25`
  have no `php82` package (`master/testing/php82` and `edge/testing` only).
- `edge/testing` has `php82 8.2.37-r0` on x86_64 (all packages the dev
  image needs; `php82-json` is virtual, provided by `php82-common`; APKINDEX
  2026-12-18 20:56 UTC, from master commit `48d5f4df0dd8`) and `8.2.36-r0`
  on aarch64 (index 2026-12-11; needs `so:libxml2.so.2`; edge/main has
  2.15.4). Note `48d5f4df0dd8` is `master`/`testing/php82`, not
  `3.22-stable`.
- Simulated `alpine:3.22` + `--repository=edge/testing`: aarch64 resolves
  `8.2.36-r0` against v3.22 libs; x86_64 fails because `php82-8.2.37-r0`
  and `php82-fpm-8.2.37-r0` need `so:libxml2.so.16` (edge/main 2.15.4),
  which v3.22 libxml2 2.13.9 (so.2) does not provide.
- Simulated `alpine:edge` + `--repository=edge/testing` full PHP package
  list: x86_64 resolves `8.2.37-r0`; aarch64 hits the same
  `so:libxml2.so.2` mismatch as 8.6 and would need the simulation-gated
  v3.25 libxml2/libxslt pin plus `ARG PHP_REPO` handling in `8.2/Dockerfile`.
  An edge base is rolling and Alpine can drop `php82` after EOL; record a
  removal note if used.
- Backport option: build `8.2.37` against v3.22 libs from the upstream
  tarball/APKBUILD; no v3.22 `php82` bump exists and the maintenance cost
  is high for a two-week EOL window.
- If no safe build path exists before EOL, stop publishing 8.2 rather than
  present `8.2.35` as current.

### Plan B: source builds in GitHub Actions (2026-12-19)

Use if Alpine still lacks a required binary package after the deadline (or
aarch64 builders remain stalled): compile the missing package from Alpine
aports source in GitHub Actions with `abuild` in a builder stage, installing
only the generated APKs into the final image. Pin the aports commit and
checksums; the builder needs ~40 `-dev` packages and produces the PHP runtime
plus ~30 split subpackages (~27 used by the dev image). Keep all build
dependencies out of the published image.

**Split the GHA work into one job per env/version** (the default job timeout
is 300 minutes) rather than one monolithic build:

- Matrix one short-lived job per `(PHP series, architecture)` — and split by
  dev/prod or by subpackage set if a single job still approaches 300 minutes.
  A source compile under arm64 QEMU emulation is the slow leg; native x86_64
  runners are faster.
- Each matrix job runs `abuild` for that single version/arch and uploads the
  generated `.apk` artifacts.
- A final quick job downloads the artifacts for both architectures, builds
  the dev/prod images (bounded by image assembly, not compilation), runs
  smoke tests, and pushes/merges the multi-arch tags.

This keeps each 300-minute job focused on one env/version; dev/prod publish
still happens only after both-architecture packages are available.

### Recent PHP/Alpine fix history

| Date | Upstream | Alpine packaging |
| ---- | -------- | ----------------- |
| 2026-10-21 | PHP 8.2.35, 8.3.36, 8.4.27, 8.5.12 security releases (October cycle, includes PHP2Shell fixes CVE-2026-109618 / CVE-2026-109619). | v3.22 `php82` bumped to 8.2.35 on 2026-10-22; v3.25 `php83`/`php84`/`php85` bumped to 8.3.36 / 8.4.27 / 8.5.12. |
| 2026-11-18 | nginx advisories (see `SECURITY-2026-11-nginx-http2-rce.md`); Alpine published nginx 1.30.7 on 2026-11-19. | Not PHP, but same "check both arches" trap: 8.2 arm64 received nginx `r7` then `r8` only after a second dispatch. |
| 2026-11-19 | PHP 8.2.36, 8.3.37, 8.4.28, 8.5.13 security releases; PHP 8.6.0 initial release. | v3.25 `php83`/`php84`/`php85` bumped 2026-11-19 19:45–19:49 UTC; `master/testing/php86` 8.6.0 and `master/testing/php82` 8.2.36; **v3.22 `php82` stayed at 8.2.35** (no 8.2.36 commit). |
| 2026-12-16 18:54 UTC | PHP security team announces an upcoming **critical** security release for 2026-12-17 14:00–14:30 UTC, covering all supported branches 8.2–8.6; highest severity CRITICAL; critical issues require non-default configuration or uncommon setups. CVEs and fixed versions not yet public at the time of writing. | Watch the five branch/package pairs in the procedure above, both architectures each. |
| 2026-12-17 14:00 UTC | PHP 8.2.37, 8.3.38, 8.4.29, 8.5.14 and 8.6.1 security releases published; 15 PHP repo advisories (5 critical, 3 high, 7 medium), published 14:13 UTC. Tarballs and release index updated by 14:16 UTC. | At 14:18 UTC Alpine APKINDEX and aports APKBUILD were still unchanged on both architectures: `php82 8.2.35`, `php83 8.3.37`, `php84 8.4.28`, `php85 8.5.13`, `php86 8.6.0-r0/r1`. At 21:32 UTC x86_64 v3.25 index picked up `php85 8.5.14-r0`; aarch64 stayed on `8.5.13-r0`. Manual dispatch `50165915806` published 8.5 dev/prod images with amd64 8.5.14 and arm64 8.5.13; aarch64 rebuild still pending. At 22:12 UTC x86_64 index picked up `php84 8.4.29-r0`; manual dispatch `50170705145` published 8.4 dev/prod images with amd64 8.4.29 and arm64 8.4.28; aarch64 rebuild pending. At 02:21 UTC x86_64 index picked up `php83 8.3.38-r0`; manual dispatch `50208903628` published 8.3 dev/prod images with amd64 8.3.38 and arm64 8.3.37; aarch64 rebuild pending. At 05:03 UTC x86_64 `edge/testing` index picked up `php86 8.6.1-r0`; manual dispatch `50229475736` published 8.6 dev/prod images with amd64 8.6.1 and arm64 8.6.0 (fallback); aarch64 rebuild pending. |

### 2026-12-17 PHP security advisories

Severity and dates from the PHP repository security advisories API
(`repos/php/php-src/security-advisories`); all five branches list the same 15
fixes in their changelogs.

| Severity | GHSA | CVE | Issue |
| -------- | ---- | --- | ----- |
| critical | GHSA-2pc2-jj6q-5rph | CVE-2026-151070 | MySQL string escaping bypass with the gb18030 charset can lead to SQL injection |
| critical | GHSA-6mvj-rw88-vq2q | CVE-2026-151113 | PHP Apache module use-after-free during internal redirects |
| critical | GHSA-72xx-jh52-448m | CVE-2026-150691 | JIT memory corruption after a process is terminated during a compilation |
| critical | GHSA-8w5p-3fr7-83xp | CVE-2026-128988 | Shell escaping bypass with legacy charsets can lead to command injection |
| critical | GHSA-q3c8-9r63-7m6r | CVE-2026-150630 | PHP Apache module memory corruption after an included script is aborted |
| high | GHSA-2cjx-4p9f-p5vq | CVE-2026-150739 | Unbounded loop in DateTimeZone::getTransitions() can lead to denial of service |
| high | GHSA-626f-5vcj-8h2p | CVE-2024-8928 | Temporary files left behind by aborted requests can fill the disk |
| high | GHSA-m3cg-vcm6-v2vc | CVE-2026-150185 | Stale multibyte state in shell escaping can hang requests on ZTS builds |
| medium | GHSA-2j6r-mvv5-p6pf | CVE-2026-151056 | SOAP WSDL schema group references resolved without a depth limit can crash PHP |
| medium | GHSA-588p-2r25-9crr | CVE-2026-151083 | Mysqlnd over-reads in greeting and column definition packets |
| medium | GHSA-846w-7xwm-8x7c | CVE-2026-150690 | OPcache shared cache type confusion can crash PHP workers |
| medium | GHSA-8mvj-9vcm-2r68 | CVE-2026-150728 | Session files handler leaks path existence in strict mode |
| medium | GHSA-jh9v-8282-q3w8 | CVE-2026-151112 | PDO Firebird BLOB fetch can return uninitialized memory |
| medium | GHSA-m3cq-rxj5-32q9 | CVE-2026-151055 | SOAP WSDL schema attribute that refers to itself can crash PHP |
| medium | GHSA-q8fm-p8fx-h6r6 | CVE-2026-150387 | PHP-FPM sample status page XSS via status values inserted as HTML |
