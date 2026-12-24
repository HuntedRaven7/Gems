#!/usr/bin/env bash
# Replace flaky Codeberg git dependencies with their exact GitHub mirrors.
# The pinned commits are identical on both forges; ly's manifests are patched
# to use a local copy of translate-c whose arocc dependency points to GitHub.
# usage: patch-zig-deps.sh ZIG_BINARY SRC_DIR
set -euo pipefail

if (($# != 2)); then
  echo "usage: patch-zig-deps.sh ZIG_BINARY SRC_DIR" >&2
  exit 2
fi

zig="$1"
src="$2"

translate_commit=38d8339d9050eafe5dcf85b4fc9368576ca967e1
arocc_commit=d0c8c4d9c55daa7ef6e40cf0f630a5b5e900989b
vendor="${src}/.gems-sources/translate-c"
old_hash='translate_c-0.0.0-Q_BUWoROBwAyokT5SJSw4YIrwdLd1w53i-pEYwBDqXZt'

mkdir -p "${src}/.gems-sources"
rm -rf "$vendor"
git init -q "$vendor"
git -C "$vendor" remote add origin https://github.com/ziglang/translate-c
git -C "$vendor" fetch -q --depth 1 origin "$translate_commit"
git -C "$vendor" checkout -q FETCH_HEAD
rm -rf "$vendor/.git"

sed -i \
  -e "s|git+https://codeberg.org/ziglang/arocc#${arocc_commit}|git+https://github.com/Vexu/arocc#${arocc_commit}|g" \
  "$vendor/build.zig.zon"

hash="$("$zig" fetch "$vendor" | tail -n1)"

for manifest in "${src}/ly-core/build.zig.zon" "${src}/ly-ui/build.zig.zon"; do
  sed -i \
    -e "s|.url = \"git+https://codeberg.org/ziglang/translate-c?ref=master#${translate_commit}\"|.path = \"../.gems-sources/translate-c\"|g" \
    -e "s|${old_hash}|${hash}|g" \
    "$manifest"
done
