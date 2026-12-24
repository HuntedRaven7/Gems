#!/usr/bin/env bash
# Run zig build with retries for transient Codeberg git dependency fetch errors.
# usage: zig-build.sh ZIG_BINARY BUILD_ARGS...
set -euo pipefail

if (($# < 2)); then
  echo "usage: zig-build.sh ZIG_BINARY BUILD_ARGS..." >&2
  exit 2
fi

zig="$1"
shift

for attempt in 1 2 3 4 5; do
  if "$zig" "$@"; then
    exit 0
  fi
  echo "zig-build: attempt ${attempt} failed; retrying" >&2
  sleep $((attempt * 5))
done

echo "zig-build: all attempts failed" >&2
exit 1
