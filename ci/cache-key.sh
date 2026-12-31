#!/usr/bin/env bash
# Generate a GitHub Actions cache key for a backport suite or a package build.
# The key changes when an upstream pin, donor version, or relevant file changes.
set -euo pipefail

source "$(dirname "$0")/config.sh"
source "$(dirname "$0")/lib.sh"

gems_require curl jq sha256sum
gems_load_sources

kind="$1"

backport_versions() {
  local suite="$1" name var source version distro donor entry_donor donor_distro
  jq -r --arg suite "$suite" \
    '.[] | select(.targets | index($suite) != null) | [.name, (.version_var // "-"), (.source // "-"), (.donor // "-"), (.donor_distro // "debian")] | join("|")' \
    "${GEMS_ROOT}/backports/manifest.json" \
    | while IFS='|' read -r name var source entry_donor donor_distro; do
        [[ "$var" == "-" ]] && var=""
        [[ "$source" == "-" ]] && source=""
        [[ "$entry_donor" == "-" ]] && entry_donor=""
        if [[ -n "$entry_donor" ]]; then
          donor="$entry_donor"
          distro="$donor_distro"
        else
          donor="$(gems_donor "$suite")"
          distro="$(gems_distro "$suite")"
        fi
        if [[ -n "$var" ]]; then
          version="${!var:-}"
        else
          version="$(gems_donor_version "$source" "$donor" "$distro")"
        fi
        printf '%s=%s\n' "$name" "$version"
      done
}

cache_hash() {
  local -a files=()
  local file
  while IFS= read -r -d '' file; do
    files+=("$file")
  done < <(find "$@" -type f -print0 2>/dev/null | sort -z)

  {
    printf '%s\n' "$VERSIONS"
    if ((${#files[@]})); then
      # Modes matter (debian/rules, maintainer scripts): a mode-only change
      # must not reuse a cached build.
      printf '%s\0' "${files[@]}" | xargs -0 stat -c '%a %n' | sort
      printf '%s\0' "${files[@]}" \
        | xargs -0 sha256sum \
        | sort
    fi
  } | sha256sum | cut -c1-24
}

safe() {
  printf '%s' "$1" | tr -c 'A-Za-z0-9._-' '-'
}

case "$kind" in
  backport)
    suite="$2"
    VERSIONS="$(backport_versions "$suite")"
    paths=("$GEMS_ROOT/ci/config.sh" "$GEMS_ROOT/ci/lib.sh" \
      "$GEMS_ROOT/ci/build-backport.sh" "$GEMS_ROOT/ci/cache-key.sh" \
      "$GEMS_ROOT/backports/manifest.json" "$GEMS_ROOT/sources.env")
    while IFS= read -r name; do
      if [[ -d "${GEMS_ROOT}/backports/${name}/debian" ]]; then
        paths+=("${GEMS_ROOT}/backports/${name}/debian")
      fi
    done < <(jq -r --arg suite "$suite" \
      '.[] | select(.targets | index($suite) != null) | .name' \
      "${GEMS_ROOT}/backports/manifest.json")
    prefix="gems-v${GEMS_CACHE_SCHEMA}-backport-$(safe "$(gems_distro "$suite")")-$(safe "$suite")"
    ;;
  package)
    name="$2"
    suite="$3"
    pin="$(gems_package_version "$name")"
    [[ -n "$pin" ]] || { echo "gems: no version pin for $name" >&2; exit 1; }
    VERSIONS="$(backport_versions "$suite")"
    paths=("$GEMS_ROOT/ci/config.sh" "$GEMS_ROOT/ci/lib.sh" \
      "$GEMS_ROOT/ci/build-package.sh" "$GEMS_ROOT/ci/cache-key.sh" \
      "$GEMS_ROOT/backports/manifest.json" "$GEMS_ROOT/sources.env" \
      "$GEMS_ROOT/packages/${name}")
    # Backport .debs are installed before Build-Depends resolution, so a
    # backport packaging change can change this build even at the same
    # donor version.
    while IFS= read -r bp_name; do
      if [[ -d "${GEMS_ROOT}/backports/${bp_name}/debian" ]]; then
        paths+=("${GEMS_ROOT}/backports/${bp_name}/debian")
      fi
    done < <(jq -r --arg suite "$suite" \
      '.[] | select(.targets | index($suite) != null) | .name' \
      "${GEMS_ROOT}/backports/manifest.json")
    prefix="gems-v${GEMS_CACHE_SCHEMA}-package-$(safe "$name")-$(safe "$(gems_distro "$suite")")-$(safe "$suite")-$(safe "$pin")"
    ;;
  *)
    echo "usage: $0 backport SUITE | package NAME SUITE" >&2
    exit 2
    ;;
esac

printf '%s-%s\n' "$prefix" "$(cache_hash "${paths[@]}")"
