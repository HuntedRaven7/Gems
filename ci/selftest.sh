#!/usr/bin/env bash
# Offline tests for the CI helper scripts (namcap gate, Fristad version bump).
# Run by ci/validate.sh; needs no network, root or Arch tooling.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

fail() { echo "selftest: $*" >&2; exit 1; }

# --- namcap-check.sh ---------------------------------------------------------
cat > "${tmp}/allow" <<'ALLOW'
# comment
foo dependency-not-needed bar
* unused-sodepend ld-linux
*@aarch64 library-no-package-associated
ALLOW
cat > "${tmp}/ok" <<'FINDINGS'
foo W: dependency-not-needed bar
foo W: unused-sodepend /usr/lib64/ld-linux-x86-64.so.2 usr/bin/foo
foo I: some-info anything
foo-debug E: dangling-symlink usr/lib/debug/x
PKGBUILD (foo) W: unused-sodepend ld-linux
FINDINGS
bash "${here}/namcap-check.sh" "${tmp}/ok" "${tmp}/allow" >/dev/null 2>&1 \
  || fail "namcap-check rejected allowlisted findings"

printf '%s\n' "foo W: library-no-package-associated libc.so.6 ['usr/bin/foo']" > "${tmp}/arch"
GEMS_NAMCAP_ARCH=aarch64 bash "${here}/namcap-check.sh" "${tmp}/arch" "${tmp}/allow" >/dev/null 2>&1 \
  || fail "namcap-check ignored an @aarch64 entry on aarch64"
if GEMS_NAMCAP_ARCH=x86_64 bash "${here}/namcap-check.sh" "${tmp}/arch" "${tmp}/allow" >/dev/null 2>&1; then
  fail "namcap-check applied an @aarch64 entry on x86_64"
fi

printf '%s\n' 'namcap: error while loading shared libraries' > "${tmp}/bad"
if bash "${here}/namcap-check.sh" "${tmp}/bad" "${tmp}/allow" >/dev/null 2>&1; then
  fail "namcap-check accepted unrecognized tool output"
fi

for bad in 'foo W: dependency-not-needed baz' 'bar W: dependency-not-needed bar' 'foo E: invalid-license x' 'PKGBUILD (foo) E: file-referred-in-startdir'; do
  printf '%s\n' "$bad" > "${tmp}/bad"
  if bash "${here}/namcap-check.sh" "${tmp}/bad" "${tmp}/allow" >/dev/null 2>&1; then
    fail "namcap-check accepted: ${bad}"
  fi
done

# --- bump-fristad.sh ---------------------------------------------------------
next() { bash "${here}/bump-fristad.sh" --print-next "$@"; }
[[ $(next --date 2027-01-15 --current 0.1.1) == "2027.01" ]] || fail "first monthly release"
if next --date 2027-01-20 --current 2027.01 >/dev/null 2>&1; then fail "second monthly release in a month accepted"; fi
[[ $(next --date 2027-01-20 --fast-lane --current 2027.01) == "2027.01.1" ]] || fail "first fast lane"
[[ $(next --date 2027-01-25 --fast-lane --current 2027.01.1) == "2027.01.2" ]] || fail "second fast lane"
[[ $(next --date 2027-02-03 --current 2027.01.2) == "2027.02" ]] || fail "new month resets"
[[ $(next --date 2027-02-03 --fast-lane --current 2027.01.2) == "2027.02.1" ]] || fail "fast lane in a new month"

# Full bump against a scratch copy of the tree and a local stand-in tarball.
scratch="${tmp}/tree"
mkdir -p "${scratch}/arch" "${scratch}/ci"
cp "${here}/bump-fristad.sh" "${scratch}/ci/"
cp "${here}/../sources.env" "${scratch}/"
for pkg in fristad fristad-settings fristad-keyring; do
  cp -R "${here}/../arch/${pkg}" "${scratch}/arch/"
done
current="$(sed -n 's/^FRISTAD_VERSION=v\([^ ]*\).*/\1/p' "${here}/../sources.env")"
printf 'stand-in tarball\n' > "${tmp}/tag.tar.gz"
want="$(sha256sum "${tmp}/tag.tar.gz" | cut -d' ' -f1)"
GEMS_FRISTAD_ARCHIVE_URL="file://${tmp}/tag.tar.gz" bash "${scratch}/ci/bump-fristad.sh" 2999.01 >/dev/null
grep -q '^FRISTAD_VERSION=v2999.01 # renovate:' "${scratch}/sources.env" || fail "sources.env not bumped"
for pkg in fristad fristad-settings fristad-keyring; do
  pkgbuild="${scratch}/arch/${pkg}/PKGBUILD"
  grep -q '^pkgver=2999.01 # renovate:' "$pkgbuild" || fail "${pkg}: pkgver not bumped"
  grep -q '^pkgrel=1$' "$pkgbuild" || fail "${pkg}: pkgrel not reset"
  grep -q "^sha256sums=('${want}'" "$pkgbuild" || fail "${pkg}: sha256 not replaced"
  if grep -q "v${current//./\\.}\\b" "$pkgbuild"; then fail "${pkg}: stale version left in comments"; fi
done
grep -q "'b59dbe8fbb409cc29c4b34fbf76196ff398ec98a6f85507cbd305bac07f22455'" "${scratch}/arch/fristad-keyring/PKGBUILD" \
  || fail "fristad-keyring: signing-key checksum was touched"
if GEMS_FRISTAD_ARCHIVE_URL="file://${tmp}/tag.tar.gz" bash "${scratch}/ci/bump-fristad.sh" 2998.12 >/dev/null 2>&1; then
  fail "downgrade accepted"
fi

# --- publish-user-site.sh size preflight ------------------------------------
# A file over GitHub's 100 MiB limit must fail the publish by name before
# any push is attempted; a normal tree passes the dry-run preflight.
mkdir -p "${tmp}/site-ok" "${tmp}/site-big/arch"
printf 'small\n' > "${tmp}/site-ok/index.html"
GEMS_PUBLISH_DRY_RUN=1 bash "${here}/publish-user-site.sh" "${tmp}/site-ok" >/dev/null 2>&1 \
  || fail "publish-user-site preflight rejected a small tree"
truncate -s 101M "${tmp}/site-big/arch/homebrew-0-1-x86_64.pkg.tar.zst"
if GEMS_PUBLISH_DRY_RUN=1 bash "${here}/publish-user-site.sh" "${tmp}/site-big" \
    >"${tmp}/big.log" 2>&1; then
  fail "publish-user-site preflight accepted a >100 MiB file"
fi
grep -q 'homebrew-0-1-x86_64.pkg.tar.zst is 101 MiB' "${tmp}/big.log" \
  || fail "publish-user-site preflight did not name the oversized file"

# Symlinked alias files count at their dereferenced size: Pages packing
# dereferences links, so the preflight must too, or it under-reports.
mkdir -p "${tmp}/site-link/arch/stable"
truncate -s 60M "${tmp}/site-link/arch/stable/big-1-1-x86_64.pkg.tar.zst"
ln -s stable/big-1-1-x86_64.pkg.tar.zst "${tmp}/site-link/arch/big-1-1-x86_64.pkg.tar.zst"
GEMS_PUBLISH_DRY_RUN=1 bash "${here}/publish-user-site.sh" "${tmp}/site-link" \
  >"${tmp}/link.log" 2>&1 || fail "publish-user-site preflight rejected a symlinked tree"
grep -q 'artifact tree is 120 MiB dereferenced' "${tmp}/link.log" \
  || fail "publish-user-site preflight did not count symlinks dereferenced"

echo "selftest: ok"
