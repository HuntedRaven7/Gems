# Gems

Signed APT (Debian/Ubuntu) and pacman (Arch Linux) repositories of prebuilt packages that are useful around bootc and a Wayland desktop.

- APT suites: `stable`, `testing`, `sid` (Debian aliases), `resolute` (Ubuntu 26.04 LTS), `stonking` (Ubuntu 26.10)
- Arch channels: `stable`, `testing` (`https://edward.tarxz.zip/gems/arch/<channel>`; `/gems/arch` remains an alias to `stable`)
- Architecture: `amd64` (APT), `x86_64` and `aarch64` (Arch)
- Upstream releases are pinned in [`sources.env`](sources.env) and updated by Renovate.

## Packages

| Package | Upstream | Notes |
| --- | --- | --- |
| `bootc` | <https://github.com/bootc-dev/bootc> | Debian packaging maintained here; upstream has no `debian/` |
| `voxtype` | <https://github.com/peteonrails/voxtype> | Upstream `packaging/debian/` is vendored verbatim at the pinned tag |
| `quickshell` | <https://github.com/quickshell-mirror/quickshell> | Builds upstream release tags |
| `umbriel` | <https://github.com/noctalia-dev/umbriel> | Builds upstream release tags |
| `ly` | <https://github.com/fairyglade/ly> | Builds upstream release tags with a pinned Zig toolchain |
| `uupd` | <https://github.com/ublue-os/uupd> | From the same upstream used by the referenced Arch repo |
| `bootupd` | <https://github.com/coreos/bootupd> | Bootloader updater for bootc images |
| `geode` | <https://github.com/HuntedRaven7/geode> | Archinstall-style TUI installer for bootc composefs images |
| `mise` | <https://github.com/jdx/mise> | Dev tools, env vars, and tasks in one CLI |
| `lima` | <https://github.com/lima-vm/lima> | Linux virtual machines with containerd and nerdctl |
| `homebrew` | <https://github.com/Homebrew/brew> | Adapted from `Lumaeris/homebrew-arch`; pinned Universal Blue system files |
| `brew-proxy` | <https://codeberg.org/HastD/brew-proxy> | Adapted from `Lumaeris/homebrew-arch` |

Arch-only packages (no Debian packaging; see [`arch/README.md`](arch/README.md)):

| Package | Upstream | Notes |
| --- | --- | --- |
| `paru` | <https://github.com/Morganamilo/paru> | AUR helper adapted from the AUR PKGBUILD; `x86_64` and `aarch64` |
| `chunkah` | <https://github.com/coreos/chunkah> | Content-based OCI layer chunker for bootc image rechunking; not in Arch `extra`; `x86_64` and `aarch64`; lands in `testing` first |
| `fristad-keyring` | <https://github.com/HuntedRaven7/Fristad> | Trusts Gems signing key `652ACCB51DC2BF37158B7E350ECBDB17AEE9F8E7` from `https://edward.tarxz.zip/gems/repo.gpg.asc`; `x86_64` |
| `fristad-settings` | <https://github.com/HuntedRaven7/Fristad> | System-owned `/etc` and install data pinned to `FRISTAD_VERSION`; `x86_64` |
| `fristad` | <https://github.com/HuntedRaven7/Fristad> | Core CLI, shell, themes and defaults pinned to `FRISTAD_VERSION`; `x86_64` |
| `disktree-bin` | https://aur.archlinux.org/packages/disktree-bin | Fristad AUR set (Gems#37 P1), adapted from AUR; `testing` first |
| `qtengine` | https://aur.archlinux.org/packages/qtengine | Fristad AUR set (Gems#37 P1), adapted from AUR; `testing` first |
| `tzupdate` | https://aur.archlinux.org/packages/tzupdate | Fristad AUR set (Gems#37 P1), adapted from AUR; `testing` first |
| `vkbasalt` | https://aur.archlinux.org/packages/vkbasalt | Fristad AUR set (Gems#37 P1), adapted from AUR; `testing` first |
| `lib32-vkbasalt` | https://aur.archlinux.org/packages/lib32-vkbasalt | Fristad AUR set (Gems#37 P1), adapted from AUR; `testing` first |
| `xpadneo-dkms` | https://aur.archlinux.org/packages/xpadneo-dkms | Fristad AUR set (Gems#37 P1), adapted from AUR; `testing` first |

## Repository layout

```text
sources.env              pinned upstream releases (Renovate-managed)
ci/                      build, backport, validation, drift, and publish scripts
ci/namcap-allowlist.txt  known namcap false positives for the Arch gate
arch/<name>/PKGBUILD     Arch packaging for each package (pinned to sources.env)
packages/<name>/debian/  Debian packaging for each package
packages/<name>/fetch.sh optional source fetch hook for non-release sources
backports/manifest.json  dependency backports, with donor suites and targets
backports/<name>/debian/ packaging for dependencies not shipped by Debian
.github/workflows/       CI, publishing, and upstream drift workflows
renovate.json5           Renovate configuration
```

## CI

[`.github/workflows/ci.yml`](.github/workflows/ci.yml) runs on pull requests, pushes to `main`, and `workflow_dispatch`:

1. `ci/validate.sh` checks pins, metadata, scripts, and the backport manifest.
2. Backports are rebuilt in `debian:<suite>` containers, oldest dependency first as listed in `backports/manifest.json`.
3. Every package is built for every suite in a fresh container by installing its declared Build-Depends and running `dpkg-buildpackage -us -uc -b`. Upstream test suites run through `dh_auto_test`; lintian errors fail the build, warnings are reported.
4. The `arch` matrix builds every PKGBUILD for `x86_64` and `aarch64` (as listed in `ci/config.sh`) in a clean `devtools` chroot (`mkarchroot` + `makechrootpkg`, in a privileged Arch Linux container), on pull requests and on `main`. After each build `namcap` checks the PKGBUILD and the built package inside that chroot. Any namcap error or warning that is not listed in [`ci/namcap-allowlist.txt`](ci/namcap-allowlist.txt) fails the job. Built packages, the pacman cache and the cargo/Go module caches are cached. `fristad` builds in a separate `arch-fristad` job that builds `fristad-keyring` and `fristad-settings` locally first.
5. On `main`, all artifacts are assembled into the signed APT suites and two signed Arch pacman channels (`stable`, `testing`), then deployed to the user site at `https://edward.tarxz.zip/gems`. The publish job only runs when every Debian and Arch build and namcap gate succeeded, so a failed build leaves both channels untouched. New Arch packages and every Fristad core package land in `testing` first; promotion to `stable` copies the exact tested artifacts without rebuilding.

Ubuntu packages are built in `ubuntu:26.04` / `ubuntu:26.10` containers and published as `resolute` / `stonking`. Use the codename in the APT source line, e.g. `deb ... https://edward.tarxz.zip/gems resolute main`.

Backport suites and individual package builds are cached with GitHub Actions cache. Keys include upstream pins, donor versions, suite, package name, and hashes of the relevant build files, so a version bump or packaging change rebuilds that target and saves a new cache. Cache writes from pull requests are enabled with `GEMS_CACHE_WRITE_ON_PR=true`; set it to `false` after merge so only `main` writes caches.

Debug symbol packages are excluded from the published repository so the user-site artifact branch does not accumulate large binary blobs.

The published tree is pushed to a git branch (`gems-artifacts` in the user-site repo) and copied into the Pages site, so GitHub's limits apply to every package file: 100 MiB hard per file (the push is declined), 50 MiB recommended, and 1 GB for the published Pages site — which channel duplication counts against several times over. Deduplication in place: APT packages live in a shared content-addressed pool (`pool/main/<sha256[0:16]>/<filename>`, referenced from each suite's `Packages` index, stale pool files pruned on publish), so an identical .deb is stored once across suites; the Arch `/gems/arch` alias symlinks into `stable/` instead of copying it, which shrinks the artifacts branch and publish pushes — but `upload-pages-artifact` dereferences symlinks, so the published Pages size still counts alias and stable/testing copies in full. Per-suite .deb builds genuinely differ (libc symbol versions), so the remaining bulk is five real builds of mise/voxtype/lima; shrinking that further means external hosting plus redirects, or fewer suites. `ci/publish-user-site.sh` preflights all three and fails by name before pushing. Keep packages under the limit by construction (the Arch `homebrew` package shallows its bundled git history to the packaged tag; `mise`/`voxtype`/`lima` debs build at zstd level 19) rather than excluding a package from a channel, which would break installs that reference it. If a package genuinely cannot fit, it needs hosting outside the branch (GitHub Release assets or object storage) plus a redirect layer in front of `edward.tarxz.zip/gems`, since pacman and APT fetch the exact filename from the channel directory; Git LFS alone does not work because the site deploy extracts the branch with `git archive`, which yields LFS pointer files.

Rust packages use a pinned `rustup` toolchain from `packages/<name>/rustup-toolchain` when present. This avoids rebuilding the whole Rust toolchain as a Debian backport for stable.

Current Debian stable source backports are `gpgme1.0`, `libxml2`, `wayland`, `wayland-protocols`, `libxkbcommon`, `libdrm`, `libdisplay-info`, `libwacom`, `libinput`, `pixman`, `wlroots`, `ostree`, `composefs`, and `cpptrace`. `gtk4-layer-shell` is packaged from upstream for all three Debian suites because Debian does not ship it.

Ubuntu 26.04 (`resolute`) needs only `wlroots` and `cpptrace` backports from Debian sid; Ubuntu 26.10 (`stonking`) needs no backports because its native dependencies satisfy every declared Build-Depends constraint.

## Upstream drift

[`ci/drift.sh`](ci/drift.sh) runs daily. It compares `packages/voxtype/debian/` against both the pinned upstream tag and upstream `dev`, then creates or updates a single `[drift] voxtype Debian packaging` issue. Drift never fails CI; the vendored files must stay byte-for-byte identical to the pinned tag, so upstream changes are reviewed as pins move.

## Using the repository

```sh
sudo install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://edward.tarxz.zip/gems/repo.gpg \
  | sudo gpg --dearmor -o /etc/apt/keyrings/gems.gpg
echo "deb [signed-by=/etc/apt/keyrings/gems.gpg arch=amd64] https://edward.tarxz.zip/gems stable main" \
  | sudo tee /etc/apt/sources.list.d/gems.list
sudo apt update
sudo apt install bootc
```

Replace `stable` with `testing`, `sid`, `resolute` (Ubuntu 26.04), or `stonking` (Ubuntu 26.10) as needed. `InRelease` is signed by the key exported to `repo.gpg`. The repository is served from the user site at `https://edward.tarxz.zip/gems`.

### Arch Linux

```sh
curl -fsSL https://edward.tarxz.zip/gems/repo.gpg.asc -o /tmp/gems-key.asc
sudo pacman-key --add /tmp/gems-key.asc
sudo pacman-key --lsign-key 652ACCB51DC2BF37158B7E350ECBDB17AEE9F8E7
# Add to /etc/pacman.conf:
# [gems]
# SigLevel = Required DatabaseOptional
# Server = https://edward.tarxz.zip/gems/arch/stable
sudo pacman -Sy
sudo pacman -S geode
```

The public key is `https://edward.tarxz.zip/gems/repo.gpg.asc` with fingerprint `652ACCB51DC2BF37158B7E350ECBDB17AEE9F8E7`, also shipped by `fristad-keyring`. Use `https://edward.tarxz.zip/gems/arch/testing` instead of `stable` to opt into new packages before promotion; `https://edward.tarxz.zip/gems/arch` remains an alias to `stable` for backwards compatibility. For `aarch64`, use `/arch/stable/aarch64` or `/arch/testing/aarch64`.

Each channel's pacman database (`gems.db.tar.gz`) is signed with the same GPG key (`gems.db.sig`); individual packages are unsigned (`Required DatabaseOptional`). CI-generated `.SRCINFO` files for every PKGBUILD are published under `https://edward.tarxz.zip/gems/arch/srcinfo/`.

Fristad core packages (`fristad`, `fristad-settings`, `fristad-keyring`) use CalVer versions: `YYYY.MM` for the monthly release and `YYYY.MM.N` for security fast-lane releases. To promote tested packages from `testing` to `stable`, run the [`Promote Arch packages`](.github/workflows/promote.yml) workflow (`workflow_dispatch`, `main` only) with the package names (or `all`) and, for Fristad, the `expect_version` it must carry. It verifies the signature on the testing databases, copies the exact `.pkg.tar.zst` artifacts and detached signatures, regenerates and re-signs the `stable` databases with the existing signing key, and refreshes the `/gems/arch` alias. Nothing is rebuilt. See [`arch/README.md`](arch/README.md#releasing-fristad-calver) for the full release steps.

## Local builds

With podman:

```sh
podman run --rm -v "$PWD:/repo" -w /repo -e REPO=/repo \
  debian:sid bash ci/build-package.sh voxtype sid
```

Results land in `.build/out/<suite>/`. To generate the repository locally with a test key:

```sh
GEMS_GPG_KEY="$(cat repo-private.asc)" bash ci/publish.sh artifacts public
```

## Adding a package

1. Pin its release in `sources.env` with a Renovate comment.
2. Add it to `GEMS_PACKAGES` in `ci/config.sh` and the repo map there.
3. Add `packages/<name>/debian/` with a changelog whose first version is `0.1-1` (the build rewrites it from the pin). Add `fetch.sh` when the source is not a single GitHub release archive.
4. Run `bash ci/validate.sh` and a container build for each suite.
