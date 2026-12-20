# umbriel (Gems)

Upstream: <https://github.com/noctalia-dev/umbriel>, pinned at `v1.1.0` in
`sources.env`. Changelog version: `1.1.0-1`.

Builds follow upstream `PACKAGING.md`: Meson release build with the final
`/usr` prefix (so the compiled-in data directory is `/usr/share/umbriel`),
C++23, `tests=disabled`, jemalloc and lcms2 enabled, and `init=all` so both
systemd and dinit session files are installed. Meson installs the compositor,
`start-umbriel`, `umbriel.desktop`, the default config, effect presets and
session units. `debian/rules` additionally generates the bash, zsh and fish
completions from the built binary and installs them in Debian's standard
completion directories, as upstream requires packagers to do.

No upstream build feature is disabled. Tests are off only because upstream
`tests=auto` would otherwise define test/harness targets in a non-release
build; a release tree builds just the compositor and its data.

## Exact Build-Depends

`debhelper-compat (= 13)`, `meson (>= 1.3)`, `ninja-build`, `pkgconf`,
`g++ (>= 13)`, `libwlroots-0.20-dev (>= 0.20.1)`,
`libwlroots-0.20-dev (<< 0.21)`, `libwayland-dev (>= 1.24)`,
`wayland-protocols (>= 1.47)`, `libxkbcommon-dev (>= 1.10.0)`,
`libinput-dev (>= 1.29)`, `libei-dev (>= 1.3)`, `libeis-dev (>= 1.3)`,
`libpixman-1-dev (>= 0.43)`,
`libtomlplusplus-dev`, `nlohmann-json3-dev`, `libcairo2-dev`,
`libpango1.0-dev`, `libdrm-dev (>= 2.4.129)`, `libdisplay-info-dev (>= 0.3)`,
`libudev-dev`, `liblcms2-dev`, `libxcb1-dev`, `libxcb-icccm4-dev`,
`libxcb-ewmh-dev`, `libxcb-shape0-dev`, `libxcb-randr0-dev`, `libegl-dev`,
`libgles-dev`, `libgbm-dev`, `libjemalloc-dev`.

Debian splits upstream libei into `libei-dev` (`libei-1.0.pc`) and
`libeis-dev` (`libeis-1.0.pc`); umbriel's `meson.build` links the EIS server
library, so `libeis-dev` is an explicit Build-Dependency. Both are 1.3.901
in trixie and already satisfy the >= 1.3 floor.

`libwlroots-0.20-dev` is the Debian name of the 0.20 series development
package; trixie's `libwlroots-dev` is 0.18 and cannot satisfy the
`pkg-config` name `wlroots-0.20` or the private struct layouts umbrielfx
uses. The wlroots build must have session, libinput and Xwayland support
enabled (upstream `meson.build` checks `WLR_HAS_SESSION`,
`WLR_HAS_LIBINPUT_BACKEND` and `WLR_HAS_XWAYLAND`). libei 1.3.901 and pixman
0.44 in trixie already meet umbriel's own floors, but see the wlroots
backport note below for pixman.

## Backports the shared pipeline must supply

Only **stable (trixie)** is short of the required versions. Testing (forky)
and sid ship wlroots 0.20.2, wayland 1.26, wayland-protocols 1.50,
libinput 1.31/1.33, libxkbcommon 1.13, libdisplay-info 0.3, libdrm 2.4.134
and pixman 0.46, so they need no backports.

For trixie, the generic pipeline must provide installable `.deb`s for:

- `wlroots` **0.20.x** (0.20.1 <= version < 0.21; sid/forky have 0.20.2-1),
  producing `libwlroots-0.20-dev` with session, libinput and Xwayland
  enabled. Trixie's 0.18.2 is unusable.
- `wayland` **>= 1.24** (sid/forky 1.26.0-1; also in trixie-backports).
- `wayland-protocols` **>= 1.47** (sid/forky 1.50-1; also in
  trixie-backports 1.47-1~bpo13+1).
- `libinput` **>= 1.29** (sid/forky 1.31.3-1 or newer).
- `libxkbcommon` **>= 1.10.0** (sid/forky 1.13.1-1; also in
  trixie-backports).
- `libdisplay-info` **>= 0.3.0** (sid/forky 0.3.0-1; trixie has 0.2.0-2).
- `libdrm` **>= 2.4.129** (sid/forky 2.4.134; trixie has 2.4.124).
- `pixman` **>= 0.46.0** for the wlroots 0.20 backport itself (sid/forky
  0.46.4-1; trixie has 0.44.0-3). Umbriel's own floor is 0.43, but Debian's
  wlroots 0.20 packaging declares >= 0.46.

Trixie's `libei-dev` (1.3.901), `libtomlplusplus-dev` (3.4.0),
`nlohmann-json3-dev` (3.11.3), `libxcb1-dev` (1.17), `libliftoff-dev` (0.5)
and `libseat-dev` already satisfy the remaining direct and transitive
requirements. The build script only adds its own `.build/backports/<suite>`
APT source, so the pipeline must place every backport above in that
directory rather than relying on the archive's `trixie-backports` suite.

## Runtime notes

`Recommends: xwayland` covers X11 application support. ScreenCast,
Screenshot and InputCapture need `xdg-desktop-portal-umbriel`, which is not
in Debian; a font stack and a working DRM/Wayland input stack are likewise
expected from the host. Systemd-managed sessions need systemd >= 254
(trixie satisfies this); dinit integration needs dinit >= 0.23. No
maintainer script needs root, hence `Rules-Requires-Root: no`.
