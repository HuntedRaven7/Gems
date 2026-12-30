#!/usr/bin/env bash
# Offline tests for the CI helper scripts (namcap gate).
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

for bad in 'foo W: dependency-not-needed baz' 'bar W: dependency-not-needed bar' 'foo E: invalid-license x' 'PKGBUILD (foo) E: file-referred-in-startdir'; do
  printf '%s\n' "$bad" > "${tmp}/bad"
  if bash "${here}/namcap-check.sh" "${tmp}/bad" "${tmp}/allow" >/dev/null 2>&1; then
    fail "namcap-check accepted: ${bad}"
  fi
done

echo "selftest: ok"
