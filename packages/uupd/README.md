# uupd packaging notes

Upstream: `ublue-os/uupd`, pinned at `v1.5.10` in `sources.env`.

## Backport pipeline requirements

- `golang-go` **>= 2:1.26~** (upstream `go.mod` declares `go 1.26.0`).
  Debian stable (trixie) ships Go 1.24, so a backport of Go 1.26 or newer
  is required for that suite. Testing and sid already provide Go 1.27.

All Go module dependencies are vendored in the upstream release tarball;
`debian/rules` exports `GOFLAGS=-mod=vendor`, so no module download or
Debian backport of a Go library is needed.

## Runtime packages

`bootc` and `rpm-ostree` are not available in Debian; they are declared as
alternatives in `Recommends` and must be supplied by the backport pipeline
(if wanted) for host-update support. The other recommended packages
(`distrobox`, `flatpak`, `fwupd`, `podman`, `polkitd`, `skopeo`) are in the
Debian suites. `libnotify-bin` and `systemd` are hard dependencies because
the shipped units and user notifications call them directly. No rustup
toolchain file is needed for this package.
