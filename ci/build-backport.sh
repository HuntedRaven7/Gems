#!/usr/bin/env bash
# Build one dependency backport for one target suite.
# Runs inside a debian:${SUITE} container with the repository mounted at $REPO.
set -euo pipefail

REPO="${REPO:-$PWD}"
# shellcheck source=ci/config.sh
source "${REPO}/ci/config.sh"
# shellcheck source=ci/lib.sh
source "${REPO}/ci/lib.sh"

if (($# != 2)); then
  echo "usage: build-backport.sh NAME SUITE" >&2
  exit 2
fi

name="$1"
suite="$2"
manifest="${REPO}/backports/manifest.json"

export DEBFULLNAME="Gems Maintainers"
export DEBEMAIL="gems@users.noreply.github.com"
# debhelper redirects HOME into debian/.debhelper on a different mount from
# /tmp, where g-ir-scanner tries to hardlink its cache files.
export GI_SCANNER_DISABLE_CACHE=1

# Ubuntu debhelper renames automatic dbgsym packages to .ddeb while
# dpkg-genbuildinfo still expects .deb. Debug symbols are not published.
if [[ "$(gems_distro "$2")" == ubuntu ]]; then
  export DEB_BUILD_OPTIONS="${DEB_BUILD_OPTIONS:-} noautodbgsym"
fi

gems_require apt-get
printf 'Acquire::Retries "3";\n' > /etc/apt/apt.conf.d/99gems-retries
gems_load_sources

export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y --no-install-recommends apt-utils

# Earlier stages in the same run may already have produced backports.
backport_dir="${REPO}/.build/backports/${suite}"
if [[ -d "$backport_dir" ]] && compgen -G "${backport_dir}/*.deb" >/dev/null; then
  (cd "$backport_dir" && apt-ftparchive packages . > Packages && gzip -9c Packages > Packages.gz)
  printf 'deb [trusted=yes] file:%s ./\n' "$backport_dir" \
    > /etc/apt/sources.list.d/gems-backports.list
  printf 'Package: *\nPin: origin ""\nPin-Priority: 990\n' \
    > /etc/apt/preferences.d/gems-backports
  apt-get update -qq
fi

apt-get install -y --no-install-recommends \
  apt-utils build-essential ca-certificates curl debhelper devscripts dh-python \
  dpkg-dev fakeroot jq lintian pkg-config xz-utils
gems_require apt-ftparchive dpkg-buildpackage dch jq curl tar xz

entry="$(jq -c --arg name "$name" '.[] | select(.name == $name)' "$manifest")"
if [[ -z "$entry" ]]; then
  echo "gems: unknown backport $name" >&2
  exit 2
fi
if ! jq -e --arg suite "$suite" '.targets | index($suite) != null' <<<"$entry" >/dev/null; then
  echo "gems: backport $name is not targeted at $suite" >&2
  exit 2
fi

mode="$(jq -r '.mode' <<<"$entry")"
cflags_append="$(jq -r '.cflags_append // ""' <<<"$entry")"
if [[ -n "$cflags_append" ]]; then
  export DEB_CFLAGS_APPEND="${DEB_CFLAGS_APPEND:-} $cflags_append"
fi
work="${REPO}/.build/backport-work/${suite}/${name}"
src="${work}/src"
outdir="${REPO}/.build/backports/${suite}"
rm -rf "$work"
mkdir -p "$src" "$outdir"

case "$mode" in
  debian-source)
    source="$(jq -r '.source' <<<"$entry")"
    donor="$(jq -r '.donor // ""' <<<"$entry")"
    if [[ -n "$donor" ]]; then
      distro="$(jq -r '.donor_distro // "debian"' <<<"$entry")"
      target="$donor"
    else
      distro="$(gems_distro "$suite")"
      donor="$(gems_donor "$suite")"
      target="$(gems_donor_target "$suite")"
    fi
    gems_donor_sources "$donor" "$distro" \
      > /etc/apt/sources.list.d/gems-donor.list
    apt-get update -qq

    version="$(gems_donor_version "$source" "$donor" "$distro")"
    if [[ -z "$version" ]]; then
      echo "gems: no donor version for $source in $donor" >&2
      exit 1
    fi

    # apt-get source resolves binary names first, which makes libxml2 pick
    # stable's older libxml2.9 source. Fetch the exact donor .dsc instead.
    pool_version="${version#*:}"
    dsc="$(gems_dsc_url "$source" "$version" "$distro")"
    # dget uses plain curl, so a transient TLS hiccup on deb.debian.org can
    # otherwise fail the entire backport suite without a retry.
    for attempt in 1 2 3; do
      if (cd "$work" && dget -u "$dsc"); then
        break
      fi
      if ((attempt == 3)); then
        exit 1
      fi
      echo "gems: retrying dget for $dsc after attempt $attempt" >&2
      rm -rf "$work"
      mkdir -p "$work"
      sleep 2
    done

    upstream_version="${pool_version%-*}"
    extracted="$(find "$work" -mindepth 1 -maxdepth 1 -type d -name "${source}-${upstream_version}" | head -n1)"
    if [[ -z "$extracted" ]]; then
      echo "gems: expected ${source}-${upstream_version} from ${donor} (${version})" >&2
      find "$work" -mindepth 1 -maxdepth 1 -type d -printf 'found: %f\n' >&2
      exit 1
    fi
    src="$extracted"
    (
      cd "$src"
      dch -b -v "${version}+gems1" --force-distribution -D unstable \
        "Rebuild for the Gems repository (${suite})."
    )
    # Sid's gnupg2 and gnupg can briefly be out of sync with each other; keep
    # the target suite's consistent GnuPG set when installing donor build deps.
    # A few donor packages also need target-suite libraries to build and
    # install cleanly on the target suite:
    # - ostree: libarchive 3.8.12 (in sid and stable-security) regresses cpio
    #   symlink parsing in tests/test-libarchive.sh, so pin to stable main's
    #   earlier libarchive only.
    # - composefs: sid builds against OpenSSL 4 (libssl4), which stable lacks.
    if [[ "$suite" != sid ]]; then
      codename="$(gems_suite_codename "$suite")"
      cat > /etc/apt/preferences.d/gems-suite-pin <<EOF
Package: gnupg* gpg* dirmngr pinentry* scdaemon
Pin: release n=${codename},n=${codename}-security
Pin-Priority: 1001
EOF
      if [[ "$name" == ostree ]]; then
        cat > /etc/apt/preferences.d/gems-ostree-pin <<EOF
Package: libarchive*
Pin: release n=${codename}
Pin-Priority: 1001
EOF
      elif [[ "$name" == composefs ]]; then
        cat > /etc/apt/preferences.d/gems-composefs-pin <<EOF
Package: libssl* openssl*
Pin: release n=${codename},n=${codename}-security
Pin-Priority: 1001
EOF
      fi
    fi
    mapfile -t build_deps < <(gems_build_depends "$src/debian/control")
    apt-get install -y -t "$target" --no-install-recommends "${build_deps[@]}"
    ;;
  upstream)
    repo="$(jq -r '.repo' <<<"$entry")"
    version_var="$(jq -r '.version_var' <<<"$entry")"
    version="${!version_var:-}"
    if [[ -z "$version" ]]; then
      echo "gems: no version pin in $version_var" >&2
      exit 1
    fi
    tarball="$(mktemp --suffix=.tar.gz)"
    trap 'rm -f "$tarball"' EXIT
    curl -fsSL --retry 3 --retry-delay 2 \
      "https://github.com/${repo}/archive/refs/tags/${version}.tar.gz" \
      -o "$tarball"
    tar -xzf "$tarball" --strip-components=1 -C "$src"
    gems_copy_debian "$name" "$src"
    chmod -R a+rX "$src/debian"
    deb_version="${version#v}-1+gems1"
    sed -i "1s/^[^ ]* ([^)]*)/${name} (${deb_version})/" "$src/debian/changelog"
    mapfile -t build_deps < <(gems_build_depends "$src/debian/control")
    apt-get install -y --no-install-recommends "${build_deps[@]}"
    ;;
  *)
    echo "gems: unknown backport mode $mode" >&2
    exit 2
    ;;
esac

(
  cd "$src"
  # Build-Depends were installed from the donor control. Virtual packages such
  # as debhelper-compat cannot be checked against the target suite's versions.
  dpkg-buildpackage -us -uc -b -d
)

mapfile -t built < <(find "${src}/.." -maxdepth 1 -type f -name '*.deb' \
  ! -name '*build-deps*' -print)
if ((${#built[@]} == 0)); then
  echo "gems: backport $name built no .deb files" >&2
  exit 1
fi
published=()
for deb in "${built[@]}"; do
  published+=("${outdir}/$(basename "$deb")")
done
mv "${built[@]}" "$outdir"/

lintian --fail-on error "${published[@]}"
