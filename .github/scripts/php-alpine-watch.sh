#!/usr/bin/env bash
# Watches Alpine's official APKINDEX feeds for the PHP series this repository
# publishes and for the end of the temporary 8.6 libxml2/libxslt fallback.
# Run by .github/workflows/php-alpine-watch.yml.
#
# 1. Compares Alpine package versions on both architectures with the PHP patch
#    snapshot in README.md. The 8.2 check follows the repository its Dockerfile
#    names (edge/testing during the v3.22 stopgap, v3.22 after the switch
#    back); v3.22/community php82 is always read for the switch-back check.
#    When a series is newer on both architectures, it opens (or updates)
#    "PHP Alpine package drift" and dispatches nightly-publish.yml once for
#    each distinct drift marker.
# 2. When edge/testing/aarch64 php86 no longer depends on so:libxml2.so.2, it
#    opens "Remove 8.6 libxml2/libxslt fallback". Closes both issues once their
#    conditions are gone.
# 3. While 8.2 uses edge/testing, open "PHP 8.2 ready to switch back to v3.22"
#    when both architectures carry the README version or newer in v3.22/community.
set -euo pipefail

REPO="${GITHUB_REPOSITORY:-sdbruder/laserstack_app}"
README_FILE="${README_FILE:-README.md}"
CDN="https://dl-cdn.alpinelinux.org/alpine"
TITLE_DRIFT="PHP Alpine package drift"
TITLE_FALLBACK="Remove 8.6 libxml2/libxslt fallback"
TITLE_SWITCH="PHP 8.2 ready to switch back to v3.22"
tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT

log() { printf '%s\n' "$*"; }

fetch() { # rel repo arch outfile
  local rel=$1 repo=$2 arch=$3 out=$4 url
  url="$CDN/$rel/$repo/$arch/APKINDEX.tar.gz"
  for try in 1 2 3; do
    if curl -fsSL --max-time 45 "$url" -o "$out"; then
      return 0
    fi
    sleep 5
  done
  echo "ERROR: cannot fetch $url" >&2
  return 1
}

index_file() { # rel repo arch -> prints cached file path
  local rel=$1 repo=$2 arch=$3 file
  file="$tmpdir/$rel-$repo-$arch.tar.gz"
  if [ ! -f "$file" ]; then
    fetch "$rel" "$repo" "$arch" "$file"
  fi
  printf '%s\n' "$file"
}

index_version() { # tarfile pkg
  tar -xzOf "$1" APKINDEX | awk -v pkg="$2" '
    BEGIN { RS=""; FS="\n" }
    {
      p=""; v=""
      for (i=1; i<=NF; i++) {
        if ($i ~ "^P:") p=substr($i,3)
        if ($i ~ "^V:") v=substr($i,3)
      }
      if (p == pkg) print v
    }
  ' | sort -V | tail -n1
}

php86_status() { # tarfile -> "<php86 version>|<yes|no old libxml2 dependency>"
  tar -xzOf "$1" APKINDEX | awk '
    BEGIN { RS=""; FS="\n" }
    {
      p=""; v=""; d=""
      for (i=1; i<=NF; i++) {
        if ($i ~ "^P:") p=substr($i,3)
        if ($i ~ "^V:") v=substr($i,3)
        if ($i ~ "^D:") d=substr($i,3)
      }
      if (p == "php86") version = v
      if (p ~ /^php86-/ && index(d, "so:libxml2.so.2")) old = 1
    }
    END { printf "%s|%s\n", version, (old ? "yes" : "no") }
  '
}

norm() { printf '%s\n' "${1%-r*}"; }

readme_php() { # series directory
  awk -F'|' -v series="\`$1\`" '
    { dir=$2; gsub(/^[ \t]+|[ \t]+$/, "", dir) }
    dir == series { php=$4; gsub(/^[ \t]+|[ \t]+$/, "", php); print php; exit }
  ' "$README_FILE"
}

issue_number() { # title
  gh issue list --repo "$REPO" --state open --limit 100 --json number,title \
    | jq -r --arg t "$1" 'map(select(.title == $t)) | .[0].number // empty'
}

drift_rows=""
drift_marker=""
drift_count=0
php86_ver_a=""
php86_ver_x=""
php86_old_a=""

# 8.2 builds from the repository its Dockerfile names: edge/testing while
# v3.22/community still lags, v3.22 again after the switch-back. Nothing names
# a repository once 8.2 is back on v3.22.
spec_82="8.2 v3.22 community php82"
using_edge_82=0
if grep -q '^ARG PHP_REPO=.*edge/testing' 8.2/Dockerfile 2>/dev/null; then
  spec_82="8.2 edge testing php82"
  using_edge_82=1
fi

# series branch repo package
for spec in \
  "$spec_82" \
  "8.3 v3.25 community php83" \
  "8.4 v3.25 community php84" \
  "8.5 v3.25 community php85" \
  "8.6 edge testing php86"
do
  read -r series rel repo pkg <<<"$spec"
  base="$(readme_php "$series")"
  if [ -z "$base" ]; then
    echo "ERROR: no README.md row for $series" >&2
    exit 1
  fi
  file_a="$(index_file "$rel" "$repo" aarch64)"
  file_x="$(index_file "$rel" "$repo" x86_64)"
  if [ "$pkg" = "php86" ]; then
    status_a="$(php86_status "$file_a")"
    status_x="$(php86_status "$file_x")"
    php86_ver_a="${status_a%%|*}"
    php86_old_a="${status_a##*|}"
    php86_ver_x="${status_x%%|*}"
    raw_a="$php86_ver_a"
    raw_x="$php86_ver_x"
  else
    raw_a="$(index_version "$file_a" "$pkg")"
    raw_x="$(index_version "$file_x" "$pkg")"
  fi
  if [ -z "$raw_a" ] || [ -z "$raw_x" ]; then
    echo "ERROR: $pkg missing from $rel/$repo" >&2
    exit 1
  fi
  va="$(norm "$raw_a")"
  vx="$(norm "$raw_x")"
  if [ "$va" != "$vx" ]; then
    log "$series: architectures differ, aarch64=$raw_a x86_64=$raw_x; waiting"
    continue
  fi
  if [ "$va" = "$base" ]; then
    log "$series: $va (matches README.md)"
    continue
  fi
  if [ "$(printf '%s\n%s\n' "$base" "$va" | sort -V | tail -n1)" != "$va" ]; then
    log "$series: README.md $base is newer than Alpine $va; not drifting"
    continue
  fi
  log "$series: $base -> $va on both architectures"
  drift_count=$((drift_count + 1))
  drift_rows="$drift_rows"$'\n'"| \`$series\` | $base | $va |"
  drift_marker="$drift_marker$series:$base->$va;"
done

# 8.2 switch-back readiness always reads v3.22/community, also while 8.2
# builds from edge/testing.
v322_82_a="$(index_version "$(index_file v3.22 community aarch64)" php82)"
v322_82_x="$(index_version "$(index_file v3.22 community x86_64)" php82)"

switch_ready=0
base_82="$(readme_php 8.2)"
if [ "$using_edge_82" = 1 ] && [ -n "$v322_82_a" ] && [ "$(norm "$v322_82_a")" = "$(norm "$v322_82_x")" ]; then
  if [ "$(printf '%s\n%s\n' "$base_82" "$(norm "$v322_82_a")" | sort -V | tail -n1)" = "$(norm "$v322_82_a")" ]; then
    switch_ready=1
    log "SWITCH_BACK_8_2: v3.22/community php82 ${v322_82_a} on both architectures; ready to move 8.2 back from edge/testing"
  fi
fi

# --- PHP Alpine package drift -------------------------------------------------

if [ "$drift_count" -gt 0 ]; then
  existing="$(issue_number "$TITLE_DRIFT")"
  dispatch=1
  old_marker=""
  if [ -n "$existing" ]; then
    old_body="$(gh issue view "$existing" --repo "$REPO" --json body --jq .body)"
    old_marker="$(printf '%s\n' "$old_body" | grep -o '<!-- php-drift: .* -->' | head -n1 || true)"
    new_marker="<!-- php-drift: ${drift_marker} -->"
    if [ "$old_marker" = "$new_marker" ]; then
      dispatch=0
      log "drift already reported in issue #$existing; no new dispatch"
    fi
  fi
  if [ "$dispatch" = 1 ]; then
    body="Alpine has moved published PHP packages beyond the patch versions in README.md.

| Series | README.md | Alpine (both arches) |
| ------ | --------- | -------------------- |${drift_rows}

A \`nightly-publish.yml\` dispatch was requested for this drift (workflow run: https://github.com/${REPO}/actions/runs/${GITHUB_RUN_ID:-local}).

After the publish run finishes, update README.md, CHANGELOG.md and SECURITY-php-and-alpine.md, then close this issue. This issue is updated when the drift set changes.

<!-- php-drift: ${drift_marker} -->"
    gh workflow run nightly-publish.yml --repo "$REPO" --ref master
    log "dispatched nightly-publish.yml for $drift_marker"
    if [ -z "$existing" ]; then
      gh issue create --repo "$REPO" --title "$TITLE_DRIFT" --body "$body"
    else
      gh issue edit "$existing" --repo "$REPO" --body "$body"
    fi
  fi
else
  existing="$(issue_number "$TITLE_DRIFT")"
  if [ -n "$existing" ]; then
    gh issue close "$existing" --repo "$REPO" --comment "Alpine PHP packages match README.md again."
    log "closed drift issue #$existing"
  fi
fi

# --- 8.6 libxml2/libxslt fallback removal ------------------------------------

fallback_present=0
if grep -q 'so:libxml2\.so\.2' 8.6/Dockerfile prod/Dockerfile 2>/dev/null; then
  fallback_present=1
fi
existing_fb="$(issue_number "$TITLE_FALLBACK")"

if [ "$fallback_present" = 0 ]; then
  if [ -n "$existing_fb" ]; then
    gh issue close "$existing_fb" --repo "$REPO" --comment "The 8.6 fallback is no longer in the Dockerfiles."
    log "closed fallback issue #$existing_fb"
  fi
  log "fallback already removed from the Dockerfiles"
elif [ -z "$php86_old_a" ]; then
  echo "ERROR: could not read php86 status from edge/testing" >&2
  exit 1
elif [ "$php86_old_a" = "no" ]; then
  if [ -n "$existing_fb" ]; then
    log "fallback removal already reported in issue #$existing_fb"
  else
    body="Alpine's aarch64 \`edge/testing\` \`php86\` packages no longer depend on \`so:libxml2.so.2\` (aarch64: \`${php86_ver_a}\`, x86_64: \`${php86_ver_x}\`).

Remove the temporary simulation and \`libxml2@v325\` / \`libxslt@v325\` fallback from:

- \`8.6/Dockerfile\`
- \`prod/Dockerfile\`

Keep or simplify the \`prod/lib.sh\` package scan depending on whether \`8.6/Dockerfile\` still uses a \`set --\` line. Rebuild the 8.6 dev and prod images and confirm they use edge's current libxml2 and libxslt, then close this issue. See \`SECURITY-php-and-alpine.md\`.

<!-- php86-aarch64: ${php86_ver_a} x86_64: ${php86_ver_x} -->"
    gh issue create --repo "$REPO" --title "$TITLE_FALLBACK" --body "$body"
    log "opened fallback removal issue"
  fi
else
  log "8.6 fallback still needed: aarch64 php86=$php86_ver_a depends on so:libxml2.so.2 (x86_64 php86=$php86_ver_x)"
fi

# --- 8.2 switch-back readiness ------------------------------------------------

existing_sw="$(issue_number "$TITLE_SWITCH")"
if [ "$switch_ready" = 1 ]; then
  if [ -n "$existing_sw" ]; then
    log "switch-back ready already reported in issue #$existing_sw"
  else
    body="Alpine's \`v3.22/community\` now carries \`php82 ${v322_82_a}\` on both architectures (aarch64: \`${v322_82_a}\`, x86_64: \`${v322_82_x}\`).

Move \`8.2\` back from the temporary \`alpine:edge\` + \`edge/testing\` stopgap to \`alpine:3.22\`:

- \`8.2/Dockerfile\`: \`FROM alpine:3.22\`, drop \`ARG PHP_REPO\` / \`set -- --repository=...\` / appended repo line
- \`renovate.json5\`: put 8.2 back in the 7.4-8.2 never-bump rule and out of the edge rule
- \`prod/Dockerfile\`, \`prod/lib.sh\` comments; README/CHANGELOG/SECURITY-php-and-alpine.md
- Rebuild 8.2 dev/prod on both architectures, verify \`php82-${v322_82_a}\`, close this issue and issue #52; update the X thread

<!-- php82-v322: ${v322_82_a} -->"
    gh issue create --repo "$REPO" --title "$TITLE_SWITCH" --body "$body"
    log "opened switch-back issue"
  fi
else
  if [ -n "$existing_sw" ]; then
    reason="v3.22/community php82 ${base_82} is not on both architectures yet."
    if [ "$using_edge_82" = 0 ]; then
      reason="8.2/Dockerfile already uses v3.22/community."
    fi
    gh issue close "$existing_sw" --repo "$REPO" --comment "$reason"
    log "closed switch-back issue #$existing_sw"
  fi
fi
