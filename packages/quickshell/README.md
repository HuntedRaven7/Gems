# quickshell (Gems)

Upstream: <https://github.com/quickshell-mirror/quickshell>, pinned at `v0.3.2`
in `sources.env`. Changelog version: `0.3.2-1`.

The build is binary-only, so `mk-build-deps` installs the Build-Depends below
and CMake/Ninja builds and installs straight into `/usr`. No upstream feature
is disabled: crash handler, jemalloc, Wayland (layershell, session lock,
toplevel management, screencopy, Hyprland), X11, i3/Sway, PipeWire, PAM,
Polkit, system tray, notifications, UPower, Bluetooth and Network are all
compiled in. `-DDISTRIBUTOR="Gems (Debian)"` follows upstream `BUILD.md`.
`-DNO_PCH=ON` avoids non-deterministic DWARF from GCC bug 124811 (also used by
the Debian package). Private Qt headers are required because quickshell uses
private Qt APIs and must be rebuilt for each Qt release.

## Exact Build-Depends

`debhelper-compat (= 13)`, `cmake`, `ninja-build`, `pkgconf`,
`qt6-base-dev (>= 6.6.0)`, `qt6-declarative-dev (>= 6.6.0)`,
`qt6-wayland-dev`, `qt6-shadertools-dev`, `qt6-base-private-dev`,
`qt6-declarative-private-dev`, `qt6-wayland-private-dev`, `libcli11-dev`,
`libcpptrace-dev (>= 0.7.2)`, `libwayland-dev`, `wayland-protocols (>= 1.41)`,
`libpipewire-0.3-dev`, `libpam0g-dev`, `libpolkit-agent-1-dev`,
`libpolkit-gobject-1-dev`, `libglib2.0-dev`, `libdrm-dev`, `libgbm-dev`,
`libjemalloc-dev`, `libegl-dev`, `libgles-dev`, `libvulkan-dev`, `libxcb1-dev`,
`spirv-tools`.

All of these except `libcpptrace-dev` are in Debian trixie; trixie's Qt is
6.8.2, which satisfies the >= 6.6 requirement. `qt6-svg-plugins` and the QML
runtime modules are runtime dependencies of the produced binary.

## Backports the shared pipeline must supply

- **stable (trixie) only:** `libcpptrace-dev`. It is absent from trixie, but
  exists in trixie-backports as `1.0.4-2~bpo13+1` and in testing/sid as
  `1.0.4-2`. quickshell's crash handler requires cpptrace >= 0.7.2 built with
  signal-safe unwinding via libunwind; `src/crash/CMakeLists.txt` runs a
  compile-and-run check and fails if cpptrace lacks it. No vendoring
  (`-DVENDOR_CPPTRACE=ON`, which would fetch git at build time) is used.
- testing (forky) and sid already ship cpptrace 1.0.4 and every other
  dependency; no backport is needed for those suites.

Keep symbols in the binary: the crash reporter reads them from the crashing
process. `RelWithDebInfo` and `DEB_BUILD_MAINT_OPTIONS=hardening=+all` are set
in `debian/rules`; split debug symbols, when produced, should be published
alongside the binary package.
