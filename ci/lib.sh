#!/usr/bin/env bash
# Helpers shared by the host-side and container-side CI scripts.
set -euo pipefail

gems_require() {
  local missing=()
  local cmd
  for cmd in "$@"; do
    command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
  done
  if ((${#missing[@]})); then
    echo "gems: missing required commands: ${missing[*]}" >&2
    return 1
  fi
}

gems_donor_version() {
  local source="$1" donor="$2" distro="${3:-debian}"
  local index="/tmp/gems-sources-${distro}-${donor}.txt"
  gems_require curl xz
  if [[ ! -f "$index" ]]; then
    if [[ "$distro" == ubuntu ]]; then
      for component in main universe; do
        curl -fsSL --retry 3 --retry-delay 2 \
          "https://archive.ubuntu.com/ubuntu/dists/${donor}/${component}/source/Sources.xz"
      done | xz -dc > "$index"
    else
      curl -fsSL --retry 3 --retry-delay 2 \
        "https://deb.debian.org/debian/dists/${donor}/main/source/Sources.xz" \
        | xz -dc > "$index"
    fi
  fi
  awk -v pkg="$source" '
    /^Package:/ { found = ($2 == pkg) }
    found && /^Version:/ { print $2 }
  ' "$index" | sort -uV | tail -n1
}

gems_dsc_url() {
  local source="$1" version="$2" distro="${3:-debian}"
  local pool_version="${version#*:}" pool_prefix base
  if [[ "$source" == lib?* ]]; then
    pool_prefix="lib${source:3:1}"
  else
    pool_prefix="${source:0:1}"
  fi
  if [[ "$distro" == ubuntu ]]; then
    base="https://archive.ubuntu.com/ubuntu/pool/main"
  else
    base="https://deb.debian.org/debian/pool/main"
  fi
  printf '%s/%s/%s/%s_%s.dsc' "$base" "$pool_prefix" "$source" "$source" "$pool_version"
}

gems_donor_sources() {
  local donor="$1" distro="${2:-debian}"
  # The exact source is fetched over HTTPS from the pool. The apt repo is only
  # used for build dependencies, so trusted=yes avoids cross-distro keyring
  # errors in disposable Ubuntu containers.
  if [[ "$distro" == ubuntu ]]; then
    printf 'deb [trusted=yes] http://archive.ubuntu.com/ubuntu %s main universe\n' "$donor"
    printf 'deb-src [trusted=yes] http://archive.ubuntu.com/ubuntu %s main universe\n' "$donor"
  else
    printf 'deb [trusted=yes] http://deb.debian.org/debian %s main\n' "$donor"
    printf 'deb-src [trusted=yes] http://deb.debian.org/debian %s main\n' "$donor"
  fi
}

gems_load_sources() {
  local sources_file="${GEMS_ROOT}/sources.env"
  if [[ ! -f "$sources_file" ]]; then
    echo "gems: $sources_file not found" >&2
    return 1
  fi
  # shellcheck disable=SC1090
  source "$sources_file"
}

gems_package_version() {
  local package="$1" var
  gems_load_sources
  var="${GEMS_VERSION_VARS[$package]:-$(gems_upper "$package")_VERSION}"
  printf '%s' "${!var:-}"
}

gems_package_repo() {
  local package="$1"
  printf '%s' "${GEMS_REPOS[$package]:-}"
}

gems_suite_codename() {
  local suite="$1" mapped
  mapped="${GEMS_CODENAMES[$suite]:-}"
  if [[ -n "$mapped" ]]; then
    printf '%s\n' "$mapped"
    return 0
  fi
  gems_require curl
  local release
  release="$(curl -fsSL --retry 3 --retry-delay 2 \
    "https://deb.debian.org/debian/dists/${suite}/Release")"
  printf '%s\n' "$release" | sed -n 's/^Codename:[[:space:]]*//p' | head -n1
}

gems_fetch_github_archive() {
  local package="$1" dest="$2"
  local repo version tarball
  repo="$(gems_package_repo "$package")"
  version="$(gems_package_version "$package")"
  if [[ -z "$repo" || -z "$version" ]]; then
    echo "gems: no source pin for $package" >&2
    return 1
  fi
  gems_require curl tar
  tarball="$(mktemp --suffix=.tar.gz)"
  trap 'rm -f "$tarball"' RETURN
  curl -fsSL --retry 3 --retry-delay 2 \
    "https://github.com/${repo}/archive/refs/tags/${version}.tar.gz" \
    -o "$tarball"
  mkdir -p "$dest"
  tar -xzf "$tarball" --strip-components=1 -C "$dest"
}

gems_copy_debian() {
  local package="$1" src="$2"
  local debian_dir="${GEMS_ROOT}/packages/${package}/debian"
  local backport_dir="${GEMS_ROOT}/backports/${package}/debian"
  if [[ -d "$backport_dir" ]]; then
    debian_dir="$backport_dir"
  fi
  if [[ ! -d "$debian_dir" ]]; then
    echo "gems: missing packaging directory $debian_dir" >&2
    return 1
  fi
  # Some upstream release archives ship their own debian/ directory. Replace
  # it outright so $src/debian contains only this repository's packaging.
  rm -rf "$src/debian"
  cp -a "$debian_dir" "$src/debian"
  # Snapshot pushes (GitHub MCP push_files) strip executable bits, which
  # would otherwise break dpkg-buildpackage on a non-executable
  # debian/rules and silently change maintainer-script modes. Restore the
  # modes Debian expects in the build copy; the committed tree is untouched.
  chmod +x "$src/debian/rules"
  local script
  for script in "$src"/debian/*.sh "$src"/debian/*.postinst \
      "$src"/debian/*.postrm "$src"/debian/*.preinst "$src"/debian/*.prerm; do
    if [[ -f $script ]]; then chmod +x "$script"; fi
  done
}

gems_build_depends() {
  local control="$1"
  awk '
    /^Build-Depends(-Arch|-Indep)?:[[:space:]]*/ {
      in_field = 1
      sub(/^Build-Depends(-Arch|-Indep)?:[[:space:]]*/, "")
      printf "%s ", $0
      next
    }
    in_field && /^ / {
      sub(/^[[:space:]]+/, "")
      printf "%s ", $0
      next
    }
    { in_field = 0 }
  ' "$control" \
    | tr ',' '\n' \
    | sed -E \
        -e 's/^[[:space:]]+//' \
        -e 's/[[:space:]]*\|.*$//' \
        -e 's/[[:space:]]*\[[^]]*\][[:space:]]*//' \
        -e 's/[[:space:]]*\([^)]*\)[[:space:]]*//' \
        -e 's/<[^>]*>//g' \
        -e 's/:any$//' \
        -e 's/[[:space:]]+$//' \
    | sort -u \
    | grep -v -E '^(debhelper-compat|dh-sequence-[^ ]+)$'
}
