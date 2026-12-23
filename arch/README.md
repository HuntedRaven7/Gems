# Arch Linux packaging

Gems keeps Arch PKGBUILDs for the subset of its upstream toolset that is not covered by an exact, up-to-date package in Arch's official repositories (`core`/`extra`/`multilib`) or a third-party repo it already trusts.

## Layout

```text
arch/<pkgname>/PKGBUILD           Arch build recipe, pinned to sources.env
arch/<pkgname>/.SRCINFO           AUR metadata (bootc and uupd only)
arch/voxtype/voxtype.install      install script (adapted from AUR voxtype)
arch/README.md                    this document
```

Version pins come from [`sources.env`](../sources.env); `pkgver` is the pin without the leading `v` and carries a `# renovate: datasource=github-releases depName=...` annotation when synced from an authoritative upstream recipe. When Renovate bumps a pin, update `pkgver`, `source=()`, and `sha256sums` in the matching PKGBUILD together (and its `.SRCINFO` if present).

## Packages managed here

| Package | Pin (`sources.env`) | Origin of recipe | Checksum |
| --- | --- | --- | --- |
| `geode` | `v0.2.0` | New Python/pyproject recipe based on `packages/geode/debian/` | Verified SHA256 |
| `bootc` | `v1.17.6` | [`hecknt/arch-bootc-pkgs`](https://github.com/hecknt/arch-bootc-pkgs) (`pkgs/bootc/PKGBUILD`) by Hec — authoritative Arch recipe, aligned with Renovate (`x86_64`/`aarch64`, `git+` source, openssl-3 pkgconfig) | Verified SHA256 (Hec's; matches `git archive` of tag `v1.17.6`) |
| `voxtype` | `v1.3.2` | AUR [`voxtype`](https://aur.archlinux.org/packages/voxtype) by Peter Jackson (exact version match) | Verified SHA256 |
| `uupd` | `v1.5.10` | [`hecknt/arch-bootc-pkgs`](https://github.com/hecknt/arch-bootc-pkgs) (`pkgs/uupd/PKGBUILD`) by Hec — exact version match, aligned with Renovate | Verified SHA256 |
| `bootupd` | `v0.4.1` | AUR [`bootupd`](https://aur.archlinux.org/packages/bootupd) by Hec (AUR lags at `0.4.0`); uses release tarball + `PACKAGESYSTEM=pacman` | Verified SHA256 |
| `lima` | `v2.3.1` | AUR [`lima`](https://aur.archlinux.org/packages/lima) by Enmanuel Moreira (exact version match) | Verified SHA256 |

Original AUR and `hecknt/arch-bootc-pkgs` maintainer credits are preserved in each PKGBUILD header. No `SKIP` checksums are used: every `sha256sums` value was computed from the exact pinned upstream source (surveyed 2026-12-23). CI should still verify the sources on a clean `makepkg` run.

`.SRCINFO` files for `bootc` and `uupd` are copied verbatim from `hecknt/arch-bootc-pkgs` at the same `pkgver`/`pkgrel` and metadata. For the other packages, generate `.SRCINFO` with `makepkg --printsrcinfo > .SRCINFO` before AUR submission.

## Left to other repos (intentionally not duplicated)

| Tool | Where it lives | Note |
| --- | --- | --- |
| `ly` | `extra/ly` (`1.4.1-1`) | Gems pins `v1.5.1`, but Arch's official package is preferred; `ly-git` on AUR is older (`1.4.0.r6`). |
| `quickshell` | `extra/quickshell` (`0.3.2-1`) | Exact match for Gems' `v0.3.2`. |
| `umbriel` | `extra/umbriel` (`1.1.0-2`) | Exact match for Gems' `v1.1.0`; `extra` also ships `xdg-desktop-portal-umbriel` (`1.1.0-1`). |
| `mise` | `extra/mise` (`2026.12.15-1`) | Exact match for PR #14's `v2026.12.15`; AUR has `mise-bin`/`mise-musl-bin`/`mise-git` variants. |
| `homebrew`, `brew-proxy` | [`Lumaeris/homebrew-arch`](https://github.com/Lumaeris/homebrew-arch) | Third-party Arch repo that Gems' Debian packaging is already adapted from; neither is in `extra` or the AUR. |

## Caveats

- **`geode` upstream rename**: `sources.env` points at `HuntedRaven7/geode`, but the `v0.2.0` tag was cut while the `HuntedRaven7/debknife` → `HuntedRaven7/geode` rename was still in progress. The archive extracts to `Geode-0.2.0`, its `pyproject.toml` still names the distribution `debknife`, and it installs the `debknife` CLI. The PKGBUILD declares `provides=('debknife')`, uses the verified checksum of the current `HuntedRaven7/geode` `v0.2.0` archive, and should be re-checked after upstream finishes the rename.
- **`bootc` git source checksum**: `bootc` uses Hec's `git+$url.git#tag=v$pkgver` source, whose `sha256sums` is the checksum of makepkg's `git archive` of the pinned tag (`41778f6e...`, independently verified against `git archive --format=tar` at tag `v1.17.6`), not a downloadable release tarball hash.
- **`.SRCINFO`**: `makepkg` is not available in this environment, so only `bootc` and `uupd` have `.SRCINFO` files (copied from `hecknt/arch-bootc-pkgs` where versions and metadata match exactly). For the other packages, generate `.SRCINFO` with `makepkg --printsrcinfo > .SRCINFO` from inside `arch/<pkgname>/` before AUR submission.
- **Local builds**: packages are built in CI, not locally as part of this repository's workflow.

## Building a package

```sh
cd arch/<pkgname>
makepkg -si
```

Use `makepkg -s` to only resolve dependencies and build, or `makepkg --printsrcinfo > .SRCINFO` to generate AUR metadata.
