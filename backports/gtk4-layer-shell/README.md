# gtk4-layer-shell backport

Upstream `wmww/gtk4-layer-shell` pinned at `v1.3.0` (see
`GTK4_LAYER_SHELL_VERSION` in `../../sources.env`). Only this `debian/`
directory is added to the upstream source archive; no patches are carried.

Meson installs into `/usr` with multiarch libraries. Examples, docs and tests
are disabled in `debian/rules`; GObject introspection and Vala data are kept
on (upstream defaults) and split out as below. Upstream provides no shell
completions, so none are generated.

Binary packages: `libgtk4-layer-shell0` (shared library and LD_PRELOAD
helper), `libgtk4-layer-shell-dev` (headers, `gtk4-layer-shell-0.pc`, GIR XML,
Vala API), `gir1.2-gtk4layershell-1.0` and `gir1.2-gtk4sessionlock-1.0`
(typelibs).

On Debian stable, install Gems' `wayland-protocols` backport first: the
stable version is older than the one Gems standardises on, and this build
uses the staging `ext-session-lock-v1` protocol shipped by wayland-protocols.
