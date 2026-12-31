#!/usr/bin/env bash
# Shared repository configuration. Source this file; do not execute it.
set -euo pipefail

GEMS_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GEMS_SUITES=(stable testing sid resolute stonking)
GEMS_ARCH=amd64 # APT architecture (the Arch/pacman repo is removed; see arch/README.md)
GEMS_CACHE_SCHEMA=1
# Debian/Ubuntu packages (each has packages/<name>/debian/).
GEMS_PACKAGES=(bootc voxtype quickshell umbriel ly uupd bootupd geode mise lima homebrew brew-proxy)

declare -A GEMS_REPOS=(
  [bootc]=bootc-dev/bootc
  [voxtype]=peteonrails/voxtype
  [quickshell]=quickshell-mirror/quickshell
  [umbriel]=noctalia-dev/umbriel
  [ly]=fairyglade/ly
  [uupd]=ublue-os/uupd
  [bootupd]=coreos/bootupd
  [geode]=HuntedRaven7/geode
  [mise]=jdx/mise
  [lima]=lima-vm/lima
  [homebrew]=Homebrew/brew
  [brew-proxy]=HastD/brew-proxy
)

declare -A GEMS_DISTROS=(
  [stable]=debian
  [testing]=debian
  [sid]=debian
  [resolute]=ubuntu
  [stonking]=ubuntu
)

declare -A GEMS_IMAGES=(
  [stable]=debian:stable
  [testing]=debian:testing
  [sid]=debian:sid
  [resolute]=ubuntu:26.04
  [stonking]=ubuntu:26.10
)

declare -A GEMS_DONORS=(
  [stable]=sid
  [testing]=sid
  [sid]=sid
  [resolute]=resolute
  [stonking]=stonking
)

declare -A GEMS_DONOR_TARGETS=(
  [stable]=sid
  [testing]=sid
  [sid]=sid
  [resolute]=resolute
  [stonking]=stonking
)

declare -A GEMS_CODENAMES=(
  [resolute]=resolute
  [stonking]=stonking
)

gems_distro() {
  printf '%s' "${GEMS_DISTROS[$1]:-debian}"
}

gems_image() {
  printf '%s' "${GEMS_IMAGES[$1]:-debian:$1}"
}

gems_donor() {
  printf '%s' "${GEMS_DONORS[$1]:-$1}"
}

gems_donor_target() {
  printf '%s' "${GEMS_DONOR_TARGETS[$1]:-$1}"
}

gems_upper() {
  printf '%s' "$1" | tr '[:lower:]-' '[:upper:]_'
}

