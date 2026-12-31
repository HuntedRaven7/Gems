#!/usr/bin/env bash
# Offline tests for the CI helper scripts (APT-only pivot stubs,
# publish-user-site size preflight).
# Run by ci/validate.sh; needs no network or root.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

fail() { echo "selftest: $*" >&2; exit 1; }

# --- APT-only pivot ----------------------------------------------------------
# Gems keeps Debian/APT only; Arch packages move to the Fristad GHCR layer.
# The Arch build/publish scripts are stubs that must fail loudly, and the
# config must not define an Arch package set again.
for stub in build-arch.sh publish-arch.sh namcap-check.sh bump-fristad.sh; do
  if bash "${here}/${stub}" >/dev/null 2>&1; then
    fail "${stub} stub succeeded; Arch tooling must stay removed"
  fi
done
if bash -c 'source "$1/config.sh"; declare -p GEMS_ARCH_PACKAGES' _ "$here" >/dev/null 2>&1; then
  fail "ci/config.sh defines GEMS_ARCH_PACKAGES; Gems is APT-only"
fi
if grep -q 'href="arch/"' "${here}/publish.sh"; then
  fail "ci/publish.sh still links the removed /gems/arch tree"
fi

# --- publish-user-site.sh size preflight ------------------------------------
# A file over GitHub's 100 MiB limit must fail the publish by name before
# any push is attempted; a normal tree passes the dry-run preflight.
mkdir -p "${tmp}/site-ok" "${tmp}/site-big/pool/stable"
printf 'small\n' > "${tmp}/site-ok/index.html"
GEMS_PUBLISH_DRY_RUN=1 bash "${here}/publish-user-site.sh" "${tmp}/site-ok" >/dev/null 2>&1 \
  || fail "publish-user-site preflight rejected a small tree"
truncate -s 101M "${tmp}/site-big/pool/stable/homebrew_0-1_amd64.deb"
if GEMS_PUBLISH_DRY_RUN=1 bash "${here}/publish-user-site.sh" "${tmp}/site-big" \
    >"${tmp}/big.log" 2>&1; then
  fail "publish-user-site preflight accepted a >100 MiB file"
fi
grep -q 'homebrew_0-1_amd64.deb is 101 MiB' "${tmp}/big.log" \
  || fail "publish-user-site preflight did not name the oversized file"

echo "selftest: ok"
