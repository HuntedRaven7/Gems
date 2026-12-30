# Arch Linux packaging

Gems keeps Arch PKGBUILDs for the subset of its upstream toolset that is not covered by an exact, up-to-date package in Arch's official repositories (`core`/`extra`/`multilib`) or a third-party repo it already trusts.

## Layout

```text
arch/<pkgname>/PKGBUILD           Arch build recipe, pinned to sources.env
arch/<pkgname>/.SRCINFO           AUR metadata (bootc and uupd, copied verbatim from upstream)
arch/voxtype/voxtype.install      install script (adapted from AUR voxtype)
arch/fristad-keyring/             keyring README and idempotent pacman-key install script
arch/README.md                    this document
```

Version pins come from [`sources.env`](../sources.env); `pkgver` is the pin without the leading `v` and always carries a `# renovate: datasource=... depName=...` annotation, so Renovate bumps `sources.env` and `pkgver` in the same PR. Renovate cannot derive `sha256sums`: update the checksum (and `.SRCINFO` if present) in that PR before merging — CI fails on the stale checksum, and `ci/validate.sh` fails if `pkgver` and the `sources.env` pin ever diverge.

## Packages managed here

| Package | Pin (`sources.env`) | Origin of recipe | Checksum |
| --- | --- | --- | --- |
| `geode` | `v0.3.0` | New Python/pyproject recipe based on `packages/geode/debian/` | Verified SHA256 |
| `bootc` | `v1.17.7` | [`hecknt/arch-bootc-pkgs`](https://github.com/hecknt/arch-bootc-pkgs) (`pkgs/bootc/PKGBUILD`) by Hec — authoritative Arch recipe, aligned with Renovate (`x86_64`/`aarch64`, `git+` source, openssl-3 pkgconfig) | Verified SHA256 (matches `git archive` of tag `v1.17.7`) |
| `voxtype` | `v2.0.0` | AUR [`voxtype`](https://aur.archlinux.org/packages/voxtype) by Peter Jackson (exact version match) | Verified SHA256 |
| `uupd` | `v1.5.10` | [`hecknt/arch-bootc-pkgs`](https://github.com/hecknt/arch-bootc-pkgs) (`pkgs/uupd/PKGBUILD`) by Hec — exact version match, aligned with Renovate | Verified SHA256 |
| `bootupd` | `v0.4.1` | AUR [`bootupd`](https://aur.archlinux.org/packages/bootupd) by Hec (AUR lags at `0.4.0`); uses release tarball + `PACKAGESYSTEM=pacman` | Verified SHA256 |
| `lima` | `v2.3.1` | AUR [`lima`](https://aur.archlinux.org/packages/lima) by Enmanuel Moreira (exact version match) | Verified SHA256 |
| `homebrew` | `v7.0.22` + `UBLUE_BREW_REF` | [`Lumaeris/homebrew-arch`](https://github.com/Lumaeris/homebrew-arch) (`pkgs/homebrew/PKGBUILD`) by Jill Fiore, adapted to pinned release tarballs plus a pinned `Homebrew/install` commit matching `install.patch` | Verified SHA256 |
| `brew-proxy` | `v0.4.0` | [`Lumaeris/homebrew-arch`](https://github.com/Lumaeris/homebrew-arch) (`pkgs/brew-proxy/PKGBUILD`) by SmuJayB and Jill Fiore (exact version match) | Verified SHA256 |
| `paru` | `v2.2.1` | AUR [`paru`](https://aur.archlinux.org/packages/paru) by Morgan (exact version match, arch-only) | Verified SHA256 |
| `chunkah` | `v0.7.1` | New recipe using the upstream release tarball (`cargo build --frozen`); Arch `extra` and the AUR have no `chunkah` package | Verified SHA256 (upstream publishes no detached signature) |
| `fristad-keyring` | `FRISTAD_VERSION=v0.1.1` | Gems signing key `652ACCB51DC2BF37158B7E350ECBDB17AEE9F8E7` plus Fristad tag LICENSE | Verified SHA256 (tag tarball and published `repo.gpg.asc`) |
| `fristad-settings` | `FRISTAD_VERSION=v0.1.1` | Fristad `etc/` and `install/` data from the v0.1.1 tag | Verified SHA256 |
| `fristad` | `FRISTAD_VERSION=v0.1.1` | Fristad core CLI, shell, themes and defaults from the v0.1.1 tag | Verified SHA256 |

Fristad base/gaming AUR set (Gems#37 P1), adapted from the AUR recipes at the pinned versions; all land in `testing` first and reach `stable` only by promotion:

| Package | Pin (`sources.env`) | Origin of recipe | Notes |
| --- | --- | --- | --- |
| `disktree-bin` | `v0.11.0` | AUR `disktree-bin` adapted; upstream tobi/disktree | prebuilt release binary; x86_64/aarch64 |
| `playwright-cli` | `0.1.27` | AUR `playwright-cli` adapted; upstream @playwright/cli (npm) | npm tarball; any |
| `qtengine` | `0.2.4` | AUR `qtengine` adapted; upstream kossLAN/qtengine | cmake Qt5+Qt6 platform theme; x86_64/aarch64. Note: #25 said no patched qtengine; this is the unpatched upstream recipe per #37 P1 |
| `tzupdate` | `3.1.0` | AUR `tzupdate` adapted; upstream cdown/tzupdate | Rust; x86_64 (AUR arch list) |
| `vkbasalt` | `v0.3.2.10` | AUR `vkbasalt` adapted; upstream DadSchoorse/vkBasalt | meson Vulkan layer; x86_64 |
| `lib32-vkbasalt` | `v0.3.2.10` | AUR `lib32-vkbasalt` adapted; upstream DadSchoorse/vkBasalt | 32-bit build; depends on intra-repo vkbasalt, CI builds it locally first; x86_64 |
| `xpadneo-dkms` | `v0.10.6` | AUR `xpadneo-dkms` adapted; upstream atar-axis/xpadneo | DKMS source package; any; sha256 recomputed |

Original AUR, `hecknt/arch-bootc-pkgs`, and `Lumaeris/homebrew-arch` maintainer credits are preserved in each PKGBUILD header. Every source tarball carries a real `sha256sums` digest computed from the exact pinned upstream source; the only `SKIP` in the tree is voxtype's detached signature (`.asc`), which is additionally pinned by `validpgpkeys` — although CI currently builds with `--skippgpcheck`, so that signature is not verified in CI and the tarball digest is the trust anchor. `ci/validate.sh` enforces this shape (digest format, at most one `SKIP` per signature source). CI verifies the sources on a clean `makepkg` run, but builds with `--nocheck`, so upstream `check()` suites do not run for Arch packages. The three Fristad core PKGBUILDs share `FRISTAD_VERSION=v0.1.1` and the verified sha256sum `91e36194...` of the `v0.1.1` tag tarball. `ci/build-arch.sh` refuses to build any PKGBUILD carrying a `TODO-compute` checksum placeholder, and `ci/config.sh` lists any such package in `GEMS_ARCH_PENDING_CHECKSUMS` to keep it out of the build matrix.

`.SRCINFO` files for `bootc` and `uupd` are copied verbatim from `hecknt/arch-bootc-pkgs` at the same `pkgver`/`pkgrel` and metadata. CI runs `makepkg --printsrcinfo` for every PKGBUILD and publishes the generated files under `https://edward.tarxz.zip/gems/arch/srcinfo/` for AUR submission; local `makepkg` is not needed to update them.

## Architecture availability

| Package | Architectures | Note |
| --- | --- | --- |
| `bootc`, `bootupd`, `uupd`, `voxtype` | `x86_64`, `aarch64` | `bootupd` adds `aarch64` in Gems' PKGBUILD; the others already declare it upstream. |
| `geode` | `any` | Pure Python package; built once on `x86_64`. |
| `lima` | `x86_64` | Upstream AUR PKGBUILD declares `x86_64` only. |
| `homebrew`, `brew-proxy` | `x86_64` | Upstream `Lumaeris/homebrew-arch` PKGBUILDs declare `x86_64` only; the pinned Universal Blue Homebrew tree is x86_64-focused. |
| `paru` | `x86_64`, `aarch64` | Adapted from the AUR PKGBUILD, which supports both architectures. |
| `chunkah` | `x86_64`, `aarch64` | Pure Rust, no architecture-specific code. |
| `fristad`, `fristad-settings`, `fristad-keyring` | `x86_64` | Fristad v1 is x86_64-only; existing aarch64 Gems packages remain unchanged. |

Both architectures are built natively in CI (`ubuntu-latest` with `archlinux:latest` for `x86_64`, `ubuntu-24.04-arm` with `ghcr.io/pkgforge-dev/archlinux:aarch64` for `aarch64`) and published per channel as two signed databases, since a single pacman DB can only list one entry per package name: `Server = https://edward.tarxz.zip/gems/arch/stable` for `x86_64` and `Server = https://edward.tarxz.zip/gems/arch/stable/aarch64` for `aarch64` (both include `any` packages). The legacy root `https://edward.tarxz.zip/gems/arch` (and `/gems/arch/aarch64`) is kept as an alias to `stable` for backwards compatibility.

## Left to other repos (intentionally not duplicated)

| Tool | Where it lives | Note |
| --- | --- | --- |
| `ly` | `extra/ly` (`1.4.1-1`) | Gems pins `v1.5.1`, but Arch's official package is preferred; `ly-git` on AUR is older (`1.4.0.r6`). |
| `quickshell` | `extra/quickshell` (`0.3.2-1`) | Exact match for Gems' `v0.3.2`. |
| `umbriel` | `extra/umbriel` (`1.1.0-2`) | Exact match for Gems' `v1.1.0`; `extra` also ships `xdg-desktop-portal-umbriel` (`1.1.0-1`). |
| `cosign` | `extra/cosign` (`3.1.3-1`) | Image signing for bootc builds uses Arch's package directly; no Gems recipe needed. |
| `mise` | `extra/mise` (`2026.12.15-1`) | Exact match for PR #14's `v2026.12.15`; AUR has `mise-bin`/`mise-musl-bin`/`mise-git` variants. |

## Caveats

- **`bootc` git source checksum**: `bootc` uses Hec's `git+$url.git#tag=v$pkgver` source, whose `sha256sums` is the checksum of makepkg's `git archive` of the pinned tag (`f41965a8...`, independently verified against `git archive --format=tar` at tag `v1.17.7`), not a downloadable release tarball hash.
- **`homebrew` ublue system files**: `UBLUE_BREW_REF` is a git-ref pin in `sources.env`; when Renovate bumps it, recompute the `ublue-brew.tar.gz` sha256sum in `arch/homebrew/PKGBUILD` (and keep `HOMEBREW_VERSION`/`pkgver` in sync when Homebrew bumps).
- **Arch repository signing**: `gems.db.tar.gz` is signed with Gems' GPG key (`gems.db.sig`), so pacman can use `SigLevel = Required DatabaseOptional`. Individual packages are unsigned; their detached signatures, when present, are copied verbatim on promotion.
- **Fristad core build order**: `fristad` depends on `fristad-settings` and `fristad-keyring`, so it builds in a dedicated `arch-fristad` CI job after those two artifacts are uploaded. `fristad-keyring` embeds the published Gems public key with its verified checksum and asserts the fingerprint `652ACCB51DC2BF37158B7E350ECBDB17AEE9F8E7` during `prepare()`; a key rotation requires updating that checksum in the PKGBUILD.
- **Local builds**: packages, `.SRCINFO` metadata, and the signed pacman databases are produced in CI (`arch` matrix + `publish` job) and served under `https://edward.tarxz.zip/gems/arch/{stable,testing}`; local `makepkg` is not part of this repository's workflow.

## Channels and promotion

Two signed Arch channels are published from CI:

| Channel | x86_64 URL | aarch64 URL | Role |
| --- | --- | --- | --- |
| `stable` | `https://edward.tarxz.zip/gems/arch/stable` | `https://edward.tarxz.zip/gems/arch/stable/aarch64` | Default for installs; the tested Fristad packages and established Gems toolset. |
| `testing` | `https://edward.tarxz.zip/gems/arch/testing` | `https://edward.tarxz.zip/gems/arch/testing/aarch64` | Opt-in; new packages (Fristad core, the Gems#37 P1 set) land here first and are dogfooded. Established packages such as `paru` publish to both channels. |

`https://edward.tarxz.zip/gems/arch` (and `/gems/arch/aarch64`) stays as an alias to `stable` for backwards compatibility. Each channel has its own signed `gems.db.tar.gz` plus `gems.db.sig`, so switching channels changes only the `[gems]` `Server` line.

Promotion is the manual [`Promote Arch packages`](../.github/workflows/promote.yml) workflow (`workflow_dispatch` on `main`). Inputs: `packages` (comma-separated names, or `all`; default is the three Fristad core packages) and `expect_version` (CalVer every promoted `fristad*` package must carry; empty skips the check). `ci/publish-arch.sh promote` first verifies the signature on the testing databases, then copies the **exact tested** `.pkg.tar.zst` artifacts and their detached signatures from `testing` to `stable` without rebuilding, regenerates and signs the `stable` databases with the existing `GPG_KEY_DATA` secret, and refreshes the `/gems/arch` alias. It uses only the secrets and variables the publish job already uses. The workflow shares the `gems-publish` concurrency group with the publish job so only one of them writes the user-site artifact branch at a time. Normal pushes to `main` seed both channels from the previously published artifacts and overlay fresh builds, so promoted packages stay in `stable` until a newer build replaces them. Fristad core packages are not in `GEMS_ARCH_STABLE_PACKAGES`; a push to `main` only updates `testing` for them.

## Build gates

Every PKGBUILD builds in a clean `devtools` chroot (`ci/build-arch.sh`), then `namcap -m` runs on the PKGBUILD and the built package inside that chroot (`ci/namcap-check.sh`). Errors and warnings both fail the job unless they match [`ci/namcap-allowlist.txt`](../ci/namcap-allowlist.txt); informational findings and split `-debug` packages are ignored. Add an allowlist entry only for a false positive or an upstream-controlled finding, with the reason in a comment above it; `PACKAGE@ARCH` limits an entry to one architecture. namcap on Arch Linux ARM cannot map shared libraries to packages, so library dependency findings are allowlisted for `aarch64` and dependency analysis is enforced by the `x86_64` build of the same PKGBUILD. Intra-repo dependencies (`fristad-keyring`, `fristad-settings`) are preinstalled into the build chroot with `pacman -U --overwrite '*'`, because `fristad-settings` replaces `/etc/nsswitch.conf` (owned by `filesystem`) and `/etc/security/faillock.conf` (owned by `pam`). A failed build or namcap gate fails the `arch` job, which blocks the `publish` job for both channels. Built packages are cached per `arch/<pkg>/` directory together with the intra-repo dependency inputs, `ci/config.sh`, `sources.env` and the hashes of the build and namcap files, so changing the gate rebuilds everything once and a pin bump rebuilds only that package. The pacman cache and the cargo and Go module caches are restored per package as well. `ci/selftest.sh` (run by `ci/validate.sh`) covers the allowlist matching and the version bump logic offline.

## Releasing Fristad (CalVer)

Fristad core packages share one version: `YYYY.MM` for the monthly stable release and `YYYY.MM.N` (N from 1) for a security fast-lane release in the same month. The Fristad tag is `vYYYY.MM[.N]` and must exist first.

1. Tag the release in `HuntedRaven7/Fristad`.
2. `bash ci/bump-fristad.sh` (monthly; `--fast-lane` for a security release; or pass an explicit `VERSION`). It sets `FRISTAD_VERSION` in `sources.env`, `pkgver` and `pkgrel=1` in the three PKGBUILDs, and the real sha256 of the tag tarball. It never commits.
3. Review the diff and merge the PR. `main` builds the packages and publishes them to `testing`.
4. Once the VM acceptance test passes against `testing`, run `Promote Arch packages` with `expect_version` set to the new version.

`pacman -Q fristad` reports the CalVer version (`pacman -Q` shows `2027.01-1`). The pre-CalVer `v0.1.1` pin is accepted by `ci/validate.sh` until the first CalVer tag exists.

## Bootc image toolchain

Packages the Arch bootc image build (Fristad#60) takes from Gems rather than building from source or the AUR:

| Package | Source | Notes |
| --- | --- | --- |
| `bootc`, `bootupd`, `uupd` | Gems (`arch/`), pinned in `sources.env` and bumped by Renovate | Release or tag sources are verified by pinned `sha256sums`. `bootc` and `bootupd` publish to `stable`; their pacman database is signed. |
| `chunkah` | Gems (`arch/chunkah`), pinned and Renovate-managed | Not in Arch `extra` or the AUR; lands in `testing` first. |
| `cosign` | Arch `extra` | Used directly from Arch's signed repositories. |

Upstream release tarballs of these projects carry no detached signatures that makepkg could check, so the `sha256sums` pin plus Renovate review is the source trust anchor and `--skippgpcheck` stays on in CI.

## Not built: decided elsewhere (Edward, 2026-12-30)

- `localsend`: Flatpak preinstall, not a Gems package.
- `heroic-games-launcher-bin`: Flatpak preinstall in the gaming image.
- `ufw-docker`: dropped; Fristad uses nftables instead of ufw/docker iptables fixups.
- `herdr`: Homebrew preinstall, not a Gems package.
- `fristad-screensaver`: wanted (Omarchy-style screensaver) but Fristad-side, not a Gems recipe.
- `cliamp`, `pi-coding-agent`: Homebrew preinstalls, not Gems packages.
- `owe`: dropped; Fristad uses `awww` from Arch repos instead.

## Not built: Gems#37 P2 (Edward decision needed)

`asdcontrol`, `fantasi`, `flowtunes`, `fristad-hyprland-titlebars`,
`fristad-local-ai`, `hyprland-preview-share-picker`,
`superwhisper-bin` are intentionally **not** packaged here. Several conflict
with earlier drop decisions (dropped oma apps / cut agent layer, no patched
Hyprland plugins; see Gems#25), and `superwhisper-bin` needs a redistribution
license review. They stay out of `ci/config.sh` until Edward decides
build-vs-drop per package; do not add them silently.
