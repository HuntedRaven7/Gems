# bootupd packaging notes

Upstream: `coreos/bootupd`, pinned at `v0.4.1` in `sources.env`.

## Backport pipeline requirements

- No Debian backport is needed for the Rust toolchain: upstream requires
  `rustc` >= 1.90 (MSRV), and `rustup-toolchain` pins 1.99.1, which
  `ci/build-package.sh` installs before the build. `debian/control` keeps
  `cargo` and `rustc` as unversioned Build-Depends so `mk-build-deps` can
  resolve them from Debian while the build uses the pinned rustup toolchain.
- All other declared Build-Depends (`debhelper-compat (= 13)`, `libssl-dev`,
  `make`, `pkg-config`) are available in the Debian suites.

## Non-Debian dependencies

The upstream `Cargo.lock` pins crates that have no Debian source package,
notably `bootc-internal-blockdev`, `bootc-internal-mount`,
`bootc-internal-utils`, `cap-std-ext`, `os-release`, `uapi-version`,
`virtfw-libefi`, the `zlink` family and `libsystemd` 0.7. They are fetched
from crates.io by `cargo build --release --locked`; no Debian package or
backport supplies them. The build therefore needs registry access. This
does not change any upstream Cargo feature: the default and `rpm` features
are left as upstream defines them (the Debian binary only selects the
`dpkg` query-file-owner helper at install time).
