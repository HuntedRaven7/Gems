#!/usr/bin/env bash
# Shared repository configuration. Source this file; do not execute it.
set -euo pipefail

GEMS_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GEMS_SUITES=(stable testing sid resolute stonking)
GEMS_ARCH=amd64
GEMS_CACHE_SCHEMA=1
# Debian/Ubuntu packages (each has packages/<name>/debian/).
GEMS_PACKAGES=(bootc voxtype quickshell umbriel ly uupd bootupd geode mise lima homebrew brew-proxy)
# Arch-only packages (each has arch/<name>/PKGBUILD, no Debian packaging).
GEMS_ARCH_PACKAGES=(bootc brew-proxy bootupd geode homebrew lima uupd voxtype paru fristad-settings fristad-keyring chunkah fristad cliamp disktree-bin herdr localsend owe pi-coding-agent playwright-cli qtengine tzupdate ufw-docker heroic-games-launcher-bin vkbasalt lib32-vkbasalt xpadneo-dkms)
# Packages with unresolved checksum TODOs are kept out of the CI build matrix;
# empty now that the Fristad v0.1.0 tag tarball checksum is verified.
GEMS_ARCH_PENDING_CHECKSUMS=()
# Established Gems toolset ships straight to the stable Arch channel (and the
# legacy /gems/arch alias). New entries such as paru, the Fristad core
# packages, and the Gems#37 P1 AUR set land in testing first and reach
# stable only by promotion (promote.yml). bootc/bootupd/uupd/voxtype are
# established, hence stable+testing (Gems#37 P0).
GEMS_ARCH_STABLE_PACKAGES=(bootc brew-proxy bootupd geode homebrew lima uupd voxtype paru)
GEMS_ARCH_CHANNELS=(stable testing)
GEMS_ARCH_DEFAULT_CHANNEL=stable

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
  [paru]=Morganamilo/paru
  [chunkah]=coreos/chunkah
  [fristad]=HuntedRaven7/Fristad
  [fristad-settings]=HuntedRaven7/Fristad
  [fristad-keyring]=HuntedRaven7/Fristad
  [cliamp]=bjarneo/cliamp
  [disktree-bin]=tobi/disktree
  [herdr]=herdrdev/herdr
  [localsend]=localsend/localsend
  [owe]=omacom/owe
  [pi-coding-agent]=earendil-works/pi
  [playwright-cli]=@playwright/cli
  [qtengine]=kossLAN/qtengine
  [tzupdate]=cdown/tzupdate
  [ufw-docker]=chaifeng/ufw-docker
  [heroic-games-launcher-bin]=Heroic-Games-Launcher/HeroicGamesLauncher
  [vkbasalt]=DadSchoorse/vkBasalt
  [lib32-vkbasalt]=DadSchoorse/vkBasalt
  [xpadneo-dkms]=atar-axis/xpadneo
)

# Core Fristad packages share the single FRISTAD_VERSION pin.
declare -A GEMS_VERSION_VARS=(
  [fristad-settings]=FRISTAD_VERSION
  [fristad-keyring]=FRISTAD_VERSION
)

# Architectures built in CI for Arch packages. Unlisted packages build for
# both x86_64 and aarch64. Fristad v1 is x86_64-only; existing aarch64 Gems
# packages are unaffected.
declare -A GEMS_ARCH_PKG_ARCHES=(
  [geode]=any
  [lima]=x86_64
  [homebrew]=x86_64
  [brew-proxy]=x86_64
  [fristad]=x86_64
  [fristad-settings]=x86_64
  [fristad-keyring]=x86_64
  # Fristad AUR set (Gems#37 P1): x86_64/any where upstream or a makedepend
  # (localsend's fvm) is x86_64-only; the rest build for both arches.
  [localsend]=x86_64
  [tzupdate]=x86_64
  [heroic-games-launcher-bin]=x86_64
  [vkbasalt]=x86_64
  [lib32-vkbasalt]=x86_64
  [playwright-cli]=any
  [ufw-docker]=any
  [xpadneo-dkms]=any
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

