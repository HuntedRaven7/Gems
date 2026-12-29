#!/usr/bin/env bash
# Build one Arch package from arch/<pkgname>/PKGBUILD in an Arch Linux environment.
# Optional LOCAL_DEP arguments are installed from OUT_DIR before makepkg --syncdeps
# so intra-repo dependencies resolve without a published repository.
# usage: build-arch.sh PKGNAME OUT_DIR [LOCAL_DEP ...]
set -euo pipefail

if (($# < 2)); then
  echo "usage: build-arch.sh PKGNAME OUT_DIR [LOCAL_DEP ...]" >&2
  exit 2
fi

pkg="$1"
out="$2"
shift 2
local_deps=("$@")
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
[[ -f "${root}/arch/${pkg}/PKGBUILD" ]] || { echo "build-arch: missing arch/${pkg}/PKGBUILD" >&2; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cp -a "${root}/arch/${pkg}/." "$work/"

# Refuse to build until placeholder checksums are replaced with real sha256
# digests computed from the pinned upstream source.
if grep -Eq 'TODO-compute' "${work}/PKGBUILD"; then
  echo "build-arch: ${pkg} has placeholder sha256sums; compute checksums from the pinned source first" >&2
  exit 1
fi

# Install any locally built dependencies (fristad-keyring, fristad-settings)
# so --syncdeps can resolve them without a published pacman database.
if ((${#local_deps[@]})); then
  shopt -s nullglob
  for dep in "${local_deps[@]}"; do
    dep_pkgs=("$out"/"${dep}"-*.pkg.tar.zst)
    ((${#dep_pkgs[@]})) || { echo "build-arch: missing local dependency ${dep} in ${out}" >&2; exit 1; }
    pacman -U --noconfirm --needed --overwrite "*" "${dep_pkgs[@]}"
  done
fi

# makepkg refuses to run as root; run as the unprivileged builder user and let
# sudo handle --syncdeps. Skip upstream PGP signature checks (keyserver-dependent)
# while keeping sha256sums verification.
chown -R builder:builder "$work"
(
  cd "$work"
  runuser -u builder -- env HOME=/home/builder GOPATH=/home/builder/go \
    PKGDEST="$work" \
    makepkg --syncdeps --noconfirm --noprogressbar --clean --skippgpcheck --nocheck
)

mkdir -p "$out"
cp "$work"/*.pkg.tar.zst "$out"/
