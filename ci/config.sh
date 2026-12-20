#!/usr/bin/env bash
# Shared repository configuration. Source this file; do not execute it.
set -euo pipefail

GEMS_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GEMS_SUITES=(stable testing sid)
GEMS_ARCH=amd64
GEMS_PACKAGES=(bootc voxtype quickshell umbriel uupd bootupd)

declare -A GEMS_REPOS=(
  [bootc]=bootc-dev/bootc
  [voxtype]=peteonrails/voxtype
  [quickshell]=quickshell-mirror/quickshell
  [umbriel]=noctalia-dev/umbriel
  [uupd]=ublue-os/uupd
  [bootupd]=coreos/bootupd
)

# Packages whose pinned source archive is placed in a subdirectory other than
# the archive root. The build script copies only packages/<name>/debian/ into
# the extracted source, so this stays empty for now.
declare -A GEMS_SOURCE_SUBDIR=()

gems_upper() {
  printf '%s' "$1" | tr '[:lower:]-' '[:upper:]_'
}

