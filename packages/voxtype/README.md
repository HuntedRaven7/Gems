# voxtype Debian packaging (vendored)

The `debian/` directory in this package is **vendored byte-for-byte** from the
upstream repository. It is not maintained here.

## Upstream source

- Repository: `peteonrails/voxtype` (GitHub)
- Pin: tag `v1.3.2` (set by `VOXTYPE_VERSION=v1.3.2` in `sources.env`)
- Vendored path at that tag: `packaging/debian/`
- Direct listing: <https://github.com/peteonrails/voxtype/tree/v1.3.2/packaging/debian>

## Vendoring contract

- Every file under `packaging/debian/` at the pinned tag is copied into
  `debian/` verbatim, including subdirectories (`debian/source/format`).
- File modes are preserved from the upstream tree (`debian/rules` and
  `debian/voxtype.postinst` are executable, mode 0755).
- **Do not edit any file under `debian/` in this repository.** A drift detector
  compares these files against the pinned tag, so even a "harmless" change
  fails the check. To update packaging, change the pin in `sources.env` and
  re-vendor the whole `packaging/debian/` tree from the new tag.
- This intentionally includes upstream metadata that differs from the
  repository-wide Debian defaults (for example the `Maintainer:` field in
  `debian/control`). The vendored copy must match upstream, not the defaults.

## How it is built

`ci/build-package.sh` extracts the GitHub source archive for the pin, copies
only `packages/voxtype/debian/` into the extracted source root, and runs
`dpkg-buildpackage -us -uc -b` in `debian:<suite>`. The build is binary-only:
no orig tarball is generated, while `debian/source/format` remains
`3.0 (quilt)`.

## Dependencies

The true upstream `Build-Depends` are declared in `debian/control` and are not
disabled or weakened here. All of them are available in Debian sid at the time
of this pin (including `cargo`/`rustc` >= 1.92 and `cmake` >= 3.24; sid provides
newer versions). If a future pin introduces a dependency that is not in Debian,
record it here and let the shared generic backport pipeline supply it rather
than patching the vendored packaging.
