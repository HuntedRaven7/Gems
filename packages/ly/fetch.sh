#!/usr/bin/env bash
# Fetch the pinned Ly release and the official Zig toolchain it needs.
set -euo pipefail

dest="$1"
repo_root="${REPO:-$(cd "$(dirname "$0")/../.." && pwd)}"
# shellcheck source=ci/config.sh
source "$repo_root/ci/config.sh"
# shellcheck source=ci/lib.sh
source "$repo_root/ci/lib.sh"

gems_require curl tar xz

gems_load_sources
version="$(gems_package_version ly)"
zig_version="${LY_ZIG_VERSION:?missing LY_ZIG_VERSION pin}"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

curl -fsSL --retry 3 --retry-delay 2 \
  "https://github.com/fairyglade/ly/archive/refs/tags/${version}.tar.gz" \
  -o "$tmp/ly.tar.gz"
mkdir -p "$dest"
tar -xzf "$tmp/ly.tar.gz" --strip-components=1 -C "$dest"

curl -fsSL --retry 3 --retry-delay 2 \
  "https://ziglang.org/download/${zig_version}/zig-x86_64-linux-${zig_version}.tar.xz" \
  -o "$tmp/zig.tar.xz"
mkdir -p "$dest/.gems-sources/zig"
tar -xJf "$tmp/zig.tar.xz" --strip-components=1 -C "$dest/.gems-sources/zig"
