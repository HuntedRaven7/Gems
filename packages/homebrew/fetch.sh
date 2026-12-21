#!/usr/bin/env bash
# Fetch the pinned Homebrew release plus the pinned ublue-os system files.
set -euo pipefail

dest="$1"
repo_root="${REPO:-$(cd "$(dirname "$0")/../.." && pwd)}"
# shellcheck source=ci/config.sh
source "$repo_root/ci/config.sh"
# shellcheck source=ci/lib.sh
source "$repo_root/ci/lib.sh"

gems_require curl tar

gems_load_sources
version="$(gems_package_version homebrew)"
archive_version="${version#v}"
ublue_ref="${UBLUE_BREW_REF:?missing UBLUE_BREW_REF pin}"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

curl -fsSL --retry 3 --retry-delay 2 \
  "https://github.com/Homebrew/brew/archive/refs/tags/${archive_version}.tar.gz" \
  -o "$tmp/brew.tar.gz"
mkdir -p "$dest"
tar -xzf "$tmp/brew.tar.gz" --strip-components=1 -C "$dest"

curl -fsSL --retry 3 --retry-delay 2 \
  "https://github.com/ublue-os/brew/archive/${ublue_ref}.tar.gz" \
  -o "$tmp/ublue.tar.gz"
mkdir -p "$dest/.gems-sources/ublue-brew"
tar -xzf "$tmp/ublue.tar.gz" --strip-components=1 \
  -C "$dest/.gems-sources/ublue-brew"
