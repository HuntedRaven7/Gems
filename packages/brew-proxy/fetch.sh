#!/usr/bin/env bash
# Fetch the pinned brew-proxy source archive from Codeberg.
set -euo pipefail

dest="$1"
repo_root="${REPO:-$(cd "$(dirname "$0")/../.." && pwd)}"
# shellcheck source=ci/config.sh
source "$repo_root/ci/config.sh"
# shellcheck source=ci/lib.sh
source "$repo_root/ci/lib.sh"

gems_require curl unzip

version="$(gems_package_version brew-proxy)"
archive_version="${version#v}"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

curl -fsSL --retry 3 --retry-delay 2 \
  "https://codeberg.org/HastD/brew-proxy/archive/v${archive_version}.zip" \
  -o "$tmp/src.zip"
unzip -q "$tmp/src.zip" -d "$tmp/unpacked"

mapfile -t roots < <(find "$tmp/unpacked" -mindepth 1 -maxdepth 1 -type d)
if ((${#roots[@]} != 1)); then
  echo "gems: unexpected brew-proxy archive layout" >&2
  exit 1
fi

mkdir -p "$dest"
cp -a "${roots[0]}"/. "$dest"/
