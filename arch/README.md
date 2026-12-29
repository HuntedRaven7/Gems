# Arch Linux packaging

Gems keeps Arch PKGBUILDs for the subset of its upstream toolset that is not covered by an exact, up-to-date package in Arch's official repositories (`core`/`extra`/`multilib`) or a third-party repo it already trusts.

## Layout

```text
arch/<pkgname>/PKGBUILD           Arch build recipe, pinned to sources.env
arch/<pkgname>/.SRCINFO           AUR metadata (bootc and uupd, copied verbatim from upstream)
arch/voxtype/voxtype.install      install script (adapted from AUR voxtype)
arch/README.md                    this document
```

Version pins come from [`sources.env`](../sources.env); `pkgver` is the pin without the leading `v` and always carries a `# renovate: datasource=... depName=...` annotation, so Renovate bumps `sources.env` and `pkgver` in the same PR. Renovate cannot derive `sha256sums`: update the checksum (and `.SRCINFO` if present) in that PR before merging — CI fails on the stale checksum, and `ci/validate.sh` fails if `pkgver` and the `sources.env` pin ever diverge.

## Packages managed here

| Package | Pin (`sources.env`) | Origin of recipe | Checksum |
| --- | --- | --- | --- |
| `geode` | `v0.3.0` | New Python/pyproject recipe based on `packages/geode/debian/` | Verified SHA256 |
| `bootc` | `v1.17.6` | [`hecknt/arch-bootc-pkgs`](https://github.com/hecknt/arch-bootc-pkgs) (`pkgs/bootc/PKGBUILD`) by Hec — authoritative Arch recipe, aligned with Renovate (`x86_64`/`aarch64`, `git+` source, openssl-3 pkgconfig) | Verified SHA256 (Hec's; matches `git archive` of tag `v1.17.6`) |
| `voxtype` | `v1.4.1` | AUR [`voxtype`](https://aur.archlinux.org/packages/voxtype) by Peter Jackson (exact version match) | Verified SHA256 |
| `uupd` | `v1.5.10` | [`hecknt/arch-bootc-pkgs`](https://github.com/hecknt/arch-bootc-pkgs) (`pkgs/uupd/PKGBUILD`) by Hec — exact version match, aligned with Renovate | Verified SHA256 |
| `bootupd` | `v0.4.1` | AUR [`bootupd`](https://aur.archlinux.org/packages/bootupd) by Hec (AUR lags at `0.4.0`); uses release tarball + `PACKAGESYSTEM=pacman` | Verified SHA256 |
| `lima` | `v2.3.1` | AUR [`lima`](https://aur.archlinux.org/packages/lima) by Enmanuel Moreira (exact version match) | Verified SHA256 |
| `homebrew` | `v7.0.22` + `UBLUE_BREW_REF` | [`Lumaeris/homebrew-arch`](https://github.com/Lumaeris/homebrew-arch) (`pkgs/homebrew/PKGBUILD`) by Jill Fiore, adapted to pinned release tarballs plus a pinned `Homebrew/install` commit matching `install.patch` | Verified SHA256 |
| `brew-proxy` | `v0.4.0` | [`Lumaeris/homebrew-arch`](https://github.com/Lumaeris/homebrew-arch) (`pkgs/brew-proxy/PKGBUILD`) by SmuJayB and Jill Fiore (exact version match) | Verified SHA256 |

Original AUR, `hecknt/arch-bootc-pkgs`, and `Lumaeris/homebrew-arch` maintainer credits are preserved in each PKGBUILD header. No `SKIP` checksums are used: every `sha256sums` value was computed from the exact pinned upstream source. CI verifies the sources on a clean `makepkg` run.

`.SRCINFO` files for `bootc` and `uupd` are copied verbatim from `hecknt/arch-bootc-pkgs` at the same `pkgver`/`pkgrel` and metadata. CI runs `makepkg --printsrcinfo` for every PKGBUILD and publishes the generated files under `https://edward.tarxz.zip/gems/arch/srcinfo/` for AUR submission; local `makepkg` is not needed to update them.

## Architecture availability

| Package | Architectures | Note |
| --- | --- | --- |
| `bootc`, `bootupd`, `uupd`, `voxtype` | `x86_64`, `aarch64` | `bootupd` adds `aarch64` in Gems' PKGBUILD; the others already declare it upstream. |
| `geode` | `any` | Pure Python package; built once on `x86_64`. |
| `lima` | `x86_64` | Upstream AUR PKGBUILD declares `x86_64` only. |
| `homebrew`, `brew-proxy` | `x86_64` | Upstream `Lumaeris/homebrew-arch` PKGBUILDs declare `x86_64` only; the pinned Universal Blue Homebrew tree is x86_64-focused. |

Both architectures are built natively in CI (`ubuntu-latest` with `archlinux:latest` for `x86_64`, `ubuntu-24.04-arm` with `ghcr.io/pkgforge-dev/archlinux:aarch64` for `aarch64`) and published as two signed databases, since a single pacman DB can only list one entry per package name: `Server = https://edward.tarxz.zip/gems/arch` for `x86_64` and `Server = https://edward.tarxz.zip/gems/arch/aarch64` for `aarch64` (both include `any` packages).

## Left to other repos (intentionally not duplicated)

| Tool | Where it lives | Note |
| --- | --- | --- |
| `ly` | `extra/ly` (`1.4.1-1`) | Gems pins `v1.5.1`, but Arch's official package is preferred; `ly-git` on AUR is older (`1.4.0.r6`). |
| `quickshell` | `extra/quickshell` (`0.3.2-1`) | Exact match for Gems' `v0.3.2`. |
| `umbriel` | `extra/umbriel` (`1.1.0-2`) | Exact match for Gems' `v1.1.0`; `extra` also ships `xdg-desktop-portal-umbriel` (`1.1.0-1`). |
| `mise` | `extra/mise` (`2026.12.15-1`) | Exact match for PR #14's `v2026.12.15`; AUR has `mise-bin`/`mise-musl-bin`/`mise-git` variants. |

## Caveats

- **`bootc` git source checksum**: `bootc` uses Hec's `git+$url.git#tag=v$pkgver` source, whose `sha256sums` is the checksum of makepkg's `git archive` of the pinned tag (`41778f6e...`, independently verified against `git archive --format=tar` at tag `v1.17.6`), not a downloadable release tarball hash.
- **`homebrew` ublue system files**: `UBLUE_BREW_REF` is a git-ref pin in `sources.env`; when Renovate bumps it, recompute the `ublue-brew.tar.gz` sha256sum in `arch/homebrew/PKGBUILD` (and keep `HOMEBREW_VERSION`/`pkgver` in sync when Homebrew bumps).
- **Arch repository signing**: `gems.db.tar.gz` is signed with Gems' GPG key (`gems.db.sig`), so pacman can use `SigLevel = Required DatabaseOptional`. Individual packages are unsigned.
- **Local builds**: packages, `.SRCINFO` metadata, and the signed pacman database are produced in CI (`arch` matrix + `publish` job) and served at `https://edward.tarxz.zip/gems/arch`; local `makepkg` is not part of this repository's workflow.

## Using the Arch repository

```sh
curl -fsSL https://edward.tarxz.zip/gems/repo.gpg.asc -o /tmp/gems-key.asc
sudo pacman-key --add /tmp/gems-key.asc
sudo pacman-key --lsign-key 652ACCB51DC2BF37158B7E350ECBDB17AEE9F8E7
# Add to /etc/pacman.conf:
# [gems]
# SigLevel = Required DatabaseOptional
# Server = https://edward.tarxz.zip/gems/arch
sudo pacman -Sy
```

The database signature is `gems.db.sig`; package `.SRCINFO` files are published in `srcinfo/`.

## Building a package

```sh
cd arch/<pkgname>
makepkg -si
```

Use `makepkg -s` to only resolve dependencies and build, or `makepkg --printsrcinfo > .SRCINFO` to generate AUR metadata.
