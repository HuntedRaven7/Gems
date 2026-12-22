# Gems

A signed APT repository of prebuilt Debian packages for packages that are useful around bootc and a Wayland desktop.

- Suites: `stable`, `testing`, `sid` (Debian aliases), `resolute` (Ubuntu 26.04 LTS), `stonking` (Ubuntu 26.10)
- Architecture: `amd64`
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
| `homebrew` | <https://github.com/Homebrew/brew> | Adapted from `Lumaeris/homebrew-arch`; pinned Universal Blue system files |
| `brew-proxy` | <https://codeberg.org/HastD/brew-proxy> | Adapted from `Lumaeris/homebrew-arch` |

`shim-signed` is intentionally not included: its signed binaries cannot be rebuilt from source and the official Debian packages are already available from Debian itself.

## Repository layout

```text
sources.env              pinned upstream releases (Renovate-managed)
ci/                      build, backport, validation, drift, and publish scripts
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
4. On `main`, all artifacts are assembled into a signed APT repository and deployed to GitHub Pages.

Ubuntu packages are built in `ubuntu:26.04` / `ubuntu:26.10` containers and published as `resolute` / `stonking`. Use the codename in the APT source line, e.g. `deb ... https://quinn.tarxz.zip/gems resolute main`.

Backport suites and individual package builds are cached with GitHub Actions cache. Keys include upstream pins, donor versions, suite, package name, and hashes of the relevant build files, so a version bump or packaging change rebuilds that target and saves a new cache. Cache writes from pull requests are enabled with `GEMS_CACHE_WRITE_ON_PR=true`; set it to `false` after merge so only `main` writes caches.

Debug symbol packages are excluded from the published repository so the user-site artifact branch does not accumulate large binary blobs.

Rust packages use a pinned `rustup` toolchain from `packages/<name>/rustup-toolchain` when present. This avoids rebuilding the whole Rust toolchain as a Debian backport for stable.

Current Debian stable source backports are `gpgme1.0`, `libxml2`, `wayland`, `wayland-protocols`, `libxkbcommon`, `libdrm`, `libdisplay-info`, `libwacom`, `libinput`, `pixman`, `wlroots`, `ostree`, `composefs`, and `cpptrace`. `gtk4-layer-shell` is packaged from upstream for all three Debian suites because Debian does not ship it.

Ubuntu 26.04 (`resolute`) needs only `wlroots` and `cpptrace` backports from Debian sid; Ubuntu 26.10 (`stonking`) needs no backports because its native dependencies satisfy every declared Build-Depends constraint.

## Upstream drift

[`ci/drift.sh`](ci/drift.sh) runs daily. It compares `packages/voxtype/debian/` against both the pinned upstream tag and upstream `dev`, then creates or updates a single `[drift] voxtype Debian packaging` issue. Drift never fails CI; the vendored files must stay byte-for-byte identical to the pinned tag, so upstream changes are reviewed as pins move.

## First-time setup

1. Generate a signing key dedicated to this repository:

   ```sh
   gpg --quick-generate-key "Gems Repository <gems@users.noreply.github.com>" ed25519 sign never
   gpg --armor --export-secret-keys "Gems Repository" > repo-private.asc
   ```

2. Add GitHub repository secrets and variables:

   - Secret `GPG_KEY_DATA`: contents of `repo-private.asc`
   - Secret `GPG_KEY_PASSPHRASE`: only if the key has one
   - Secret `USER_SITE_TOKEN`: token with write access to `HuntedRaven7/huntedraven7.github.io`
   - Variable `GPG_KEY_ID`: optional; defaults to the first secret key
   - Variable `GEMS_PAGES_BASE_URL`: `https://quinn.tarxz.zip/gems`
   - Variable `USER_SITE_REPO`: `HuntedRaven7/huntedraven7.github.io`
   - Variable `USER_SITE_BRANCH`: `gems-artifacts`
   - Variable `GEMS_CACHE_WRITE_ON_PR`: `true` during PR testing, `false` after merge

3. `quinn.tarxz.zip` is configured as the custom domain of `huntedraven7.github.io`. Gems publishes artifacts to the `gems-artifacts` branch of that repo; the user-site workflow copies them to `public/gems` before its Astro build. No Pages setting change is needed here.

4. Install the [Renovate GitHub app](https://docs.renovatebot.com/install-github-app/) for this repository. Renovate updates `sources.env`, toolchain pins, and GitHub Actions; it does not edit vendored packaging.

5. Optionally create the `drift` label; the drift workflow creates it if missing.

Never commit the private key. Delete `repo-private.asc` after storing it in GitHub secrets.

## Using the repository

```sh
sudo install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://quinn.tarxz.zip/gems/repo.gpg \
  | sudo gpg --dearmor -o /etc/apt/keyrings/gems.gpg
echo "deb [signed-by=/etc/apt/keyrings/gems.gpg arch=amd64] https://quinn.tarxz.zip/gems stable main" \
  | sudo tee /etc/apt/sources.list.d/gems.list
sudo apt update
sudo apt install bootc
```

Replace `stable` with `testing`, `sid`, `resolute` (Ubuntu 26.04), or `stonking` (Ubuntu 26.10) as needed. `InRelease` is signed by the key exported to `repo.gpg`. The repository is served from the user site at `https://quinn.tarxz.zip/gems`.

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
