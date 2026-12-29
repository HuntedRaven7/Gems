#!/usr/bin/env bash
# Build one Arch package from arch/<pkgname>/PKGBUILD in an Arch Linux environment.
# usage: build-arch.sh PKGNAME OUT_DIR
set -euo pipefail

if (($# != 2)); then
  echo "usage: build-arch.sh PKGNAME OUT_DIR" >&2
  exit 2
fi

pkg="$1"
out="$2"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
[[ -f "${root}/arch/${pkg}/PKGBUILD" ]] || { echo "build-arch: missing arch/${pkg}/PKGBUILD" >&2; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cp -a "${root}/arch/${pkg}/." "$work/"

# makepkg refuses to run as root; run as the unprivileged builder user and let
# sudo handle --syncdeps. Skip upstream PGP signature checks (keyserver-dependent)
# while keeping sha256sums verification.
chown -R builder:builder "$work"
(
  cd "$work"
  runuser -u builder -- env HOME=/home/builder GOPATH=/home/builder/go \
    PKGDEST="$work" PKGEXT='.pkg.tar.zst' \
    makepkg --syncdeps --noconfirm --noprogressbar --clean --skippgpcheck --nocheck
)

mkdir -p "$out"
cp "$work"/*.pkg.tar.zst "$out"/
