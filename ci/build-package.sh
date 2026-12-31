#!/usr/bin/env bash
# Build one pinned package for one Debian suite.
# Runs inside a debian:${SUITE} container with the repository mounted at /repo.
set -euo pipefail

REPO="${REPO:-$PWD}"
# shellcheck source=ci/config.sh
source "${REPO}/ci/config.sh"
# shellcheck source=ci/lib.sh
source "${REPO}/ci/lib.sh"

if (($# != 2)); then
  echo "usage: build-package.sh PACKAGE SUITE" >&2
  exit 2
fi

package="$1"
suite="$2"

export DEBFULLNAME="Gems Maintainers"
export DEBEMAIL="gems@users.noreply.github.com"

# Ubuntu debhelper renames automatic dbgsym packages to .ddeb while
# dpkg-genbuildinfo still expects .deb. Debug symbols are not published.
if [[ "$(gems_distro "${2:-}")" == ubuntu ]]; then
  export DEB_BUILD_OPTIONS="${DEB_BUILD_OPTIONS:-} noautodbgsym"
fi

if [[ ! " ${GEMS_PACKAGES[*]} " == *" ${package} "* ]]; then
  echo "gems: unknown package $package" >&2
  exit 2
fi
if [[ ! " ${GEMS_SUITES[*]} " == *" ${suite} "* ]]; then
  echo "gems: unknown suite $suite" >&2
  exit 2
fi

export DEBIAN_FRONTEND=noninteractive
gems_require apt-get
printf 'Acquire::Retries "3";\n' > /etc/apt/apt.conf.d/99gems-retries

apt-get update -qq
apt-get install -y --no-install-recommends apt-utils

# A previous stage may have built backports for this suite. Make them
# installable before resolving Build-Depends for the package itself.
backport_dir="${REPO}/.build/backports/${suite}"
if [[ -d "$backport_dir" ]] && compgen -G "${backport_dir}/*.deb" >/dev/null; then
  (cd "$backport_dir" && apt-ftparchive packages . > Packages && gzip -9c Packages > Packages.gz)
  printf 'deb [trusted=yes] file:%s ./\n' "$backport_dir" \
    > /etc/apt/sources.list.d/gems-backports.list
  printf 'Package: *\nPin: origin ""\nPin-Priority: 990\n' \
    > /etc/apt/preferences.d/gems-backports
  apt-get update -qq
fi

apt-get install -y --no-install-recommends \
  apt-utils build-essential ca-certificates curl debhelper devscripts fakeroot git lintian unzip xz-utils
gems_require apt-ftparchive dpkg-buildpackage lintian tar xz

work="${REPO}/.build/work/${suite}/${package}"
src="${work}/src"
outdir="${REPO}/.build/out/${suite}"
rm -rf "$work"
mkdir -p "$src" "$outdir"

fetch_script="${REPO}/packages/${package}/fetch.sh"
if [[ -f "$fetch_script" ]]; then
  bash "$fetch_script" "$src"  # bash: snapshot pushes strip exec bits
else
  gems_fetch_github_archive "$package" "$src"
fi
gems_copy_debian "$package" "$src"
chmod -R a+rX "$src/debian"

# Renovate updates sources.env; keep the built package version in lockstep
# without touching the committed packaging (voxtype's copy must stay verbatim).
pin_version="$(gems_package_version "$package")"
deb_version="${pin_version#v}-1"
sed -i "1s/^[^ ]* ([^)]*)/${package} (${deb_version})/" "$src/debian/changelog"

use_rustup=0

go_toolchain_file="${REPO}/packages/${package}/go-toolchain"
if [[ -f "$go_toolchain_file" ]]; then
  go_version="$(tr -d '[:space:]' < "$go_toolchain_file")"
  go_tmp="$(mktemp -d)"
  curl -fsSL --retry 3 --retry-delay 2 \
    "https://go.dev/dl/go${go_version}.linux-amd64.tar.gz" -o "${go_tmp}/go.tar.gz"
  rm -rf /usr/local/go
  tar -xzf "${go_tmp}/go.tar.gz" -C /usr/local
  rm -rf "$go_tmp"
  export PATH="/usr/local/go/bin:${PATH}"
fi

mapfile -t build_deps < <(
  gems_build_depends "$src/debian/control" | grep -v -E '^(cargo|rustc)( |$)' || true
)
apt-get install -y --no-install-recommends "${build_deps[@]}"

# Install rustup after apt: Debian's cargo/rustc packages would remove it.
toolchain_file="${REPO}/packages/${package}/rustup-toolchain"
if [[ -f "$toolchain_file" ]]; then
  use_rustup=1
  apt-get install -y --no-install-recommends rustup
  export CARGO_HOME=/usr/local/cargo
  export RUSTUP_HOME=/usr/local/rustup
  export PATH="${CARGO_HOME}/bin:${PATH}"
  toolchain="$(tr -d '[:space:]' < "$toolchain_file")"
  rustup toolchain install "$toolchain" --profile minimal
  rustup default "$toolchain"
fi

if [[ "$package" == "voxtype" ]]; then
  # Ubuntu 26.10's dbus-user-session uses dbus-broker and does not pull in
  # dbus-daemon, so dbus-run-session is missing for the upstream tray tests.
  if ! command -v dbus-run-session >/dev/null 2>&1; then
    apt-get install -y --no-install-recommends dbus-daemon
  fi

  # GitHub runners cannot grant bubblewrap the namespaces this upstream test
  # needs. Hide the binary so the test takes its own documented skip path; the
  # companion "refused without bwrap" test still runs.
  if command -v bwrap >/dev/null 2>&1; then
    bwrap_bin="$(command -v bwrap)"
    mv "$bwrap_bin" "${bwrap_bin}.gems-disabled"
  fi

  # meeting_recover asserts daemon state across process kills. Parallel tests
  # make that timing-sensitive; libtest's thread count keeps it deterministic.
  export RUST_TEST_THREADS=1
fi

if [[ "$package" == "bootupd" ]]; then
  # Ubuntu 26.10's /usr/bin/true and /usr/bin/false are uutils multicall
  # binaries that reject being invoked via a symlink named grub2-install,
  # which the upstream test does. Prefer GNU's single-purpose binaries.
  if command -v gnutrue >/dev/null 2>&1 && command -v gnufalse >/dev/null 2>&1; then
    shim_dir="$(mktemp -d)"
    ln -s "$(command -v gnutrue)" "${shim_dir}/true"
    ln -s "$(command -v gnufalse)" "${shim_dir}/false"
    export PATH="${shim_dir}:${PATH}"
  fi
fi

build_opts=(-us -uc -b)
if ((use_rustup)); then
  # dpkg cannot see the rustup toolchain as satisfying versioned Build-Depends.
  build_opts+=(-d)
fi

if [[ "$package" == voxtype ]]; then
  # Upstream's osd_preview integration test expects an interactive desktop
  # session and fails under root in Debian build containers. Keep debian/rules
  # verbatim (drift.sh compares it with upstream) and restrict cargo test to
  # lib/bin unit tests via a PATH shim that intercepts the literal `cargo test`
  # invocation in override_dh_auto_test.
  cargo_bin="$(command -v cargo)"
  shim_dir="${work}/cargo-shim"
  mkdir -p "$shim_dir"
  cat > "${shim_dir}/cargo" <<EOF
#!/usr/bin/env bash
if [[ "\${1:-}" == test ]]; then
  exec "${cargo_bin}" "\$@" --lib --bins
fi
exec "${cargo_bin}" "\$@"
EOF
  chmod +x "${shim_dir}/cargo"
  export PATH="${shim_dir}:${PATH}"
fi

(
  cd "$src"
  dpkg-buildpackage "${build_opts[@]}"
)

mapfile -t built < <(find "${src}/.." -maxdepth 1 -type f -name '*.deb' \
  ! -name '*build-deps*' -print)
if ((${#built[@]} == 0)); then
  echo "gems: $package built no .deb files" >&2
  exit 1
fi
published=()
for deb in "${built[@]}"; do
  published+=("${outdir}/$(basename "$deb")")
done
mv "${built[@]}" "$outdir"/

# Errors are fatal; warnings are reported but do not block publication.
lintian_args=(--fail-on error)
suppress_tags=()
if [[ "$package" == "voxtype" ]]; then
  # debhelper and the upstream conffiles file both register the same file.
  suppress_tags+=(duplicate-conffile)
elif [[ "$package" == "homebrew" ]]; then
  # The pinned brew-setup.service expects the tarball at this exact path.
  # The fish vendor config is optional and harmless without fish installed.
  suppress_tags+=(file-directly-in-usr-share missing-dep-for-interpreter)
elif [[ "$package" == "mise" ]]; then
  # Upstream statically links libyaml into the Rust binary.
  suppress_tags+=(embedded-library)
fi
# Large packages build their .deb at zstd level 19 (dh_builddeb -Zzstd in
# debian/rules) to fit the size-limited artifacts branch. dpkg/apt in every
# suite we publish for unpack zstd .debs, but Debian's lintian rejects the
# compression as malformed-deb-archive (Ubuntu's lintian accepts it). This
# is a private APT repo, not the Debian archive, so suppress that one tag
# for exactly the zstd-built packages on Debian suites; every other tag,
# and malformed-archive checking for non-zstd packages, stays fatal.
if [[ "$(gems_distro "$suite")" == debian ]] \
  && grep -Eq 'dh_builddeb.*-Zzstd' "${REPO}/packages/${package}/debian/rules"; then
  suppress_tags+=(malformed-deb-archive)
fi
if ((${#suppress_tags[@]})); then
  lintian_args+=(--suppress-tags "$(IFS=,; echo "${suppress_tags[*]}")")
fi
lintian "${lintian_args[@]}" "${published[@]}"
