#!/usr/bin/env bash
# Shared repository configuration. Source this file; do not execute it.
set -euo pipefail

GEMS_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GEMS_SUITES=(stable testing sid)
GEMS_ARCH=amd64
GEMS_CACHE_SCHEMA=1
GEMS_PACKAGES=(bootc voxtype quickshell umbriel ly uupd bootupd homebrew brew-proxy)

declare -A GEMS_REPOS=(
  [bootc]=bootc-dev/bootc
  [voxtype]=peteonrails/voxtype
  [quickshell]=quickshell-mirror/quickshell
  [umbriel]=noctalia-dev/umbriel
  [ly]=fairyglade/ly
  [uupd]=ublue-os/uupd
  [bootupd]=coreos/bootupd
  [homebrew]=Homebrew/brew
  [brew-proxy]=HastD/brew-proxy
)

gems_upper() {
  printf '%s' "$1" | tr '[:lower:]-' '[:upper:]_'
}

