#!/usr/bin/env bash
# Static validation of pins, package metadata, scripts, and backport manifest.
set -euo pipefail

source "$(dirname "$0")/config.sh"
source "$(dirname "$0")/lib.sh"

fail() {
  echo "validate: $*" >&2
  exit 1
}

for script in "${GEMS_ROOT}"/ci/*.sh; do
  bash -n "$script" || fail "shell syntax error in $script"
done
[[ -x "${GEMS_ROOT}/ci/cache-key.sh" ]] || fail "ci/cache-key.sh is not executable"

gems_load_sources

for package in "${GEMS_PACKAGES[@]}"; do
  version="$(gems_package_version "$package")"
  [[ -n "$version" ]] || fail "missing version pin for $package"
  grep -Rqs "depName=$(gems_package_repo "$package")" "${GEMS_ROOT}/sources.env" \
    || fail "Renovate comment missing for $package"

  debian="${GEMS_ROOT}/packages/${package}/debian"
  for file in control rules changelog copyright source/format; do
    [[ -f "${debian}/${file}" ]] || fail "${package}: missing debian/${file}"
  done

  source_name="$(sed -n 's/^Source:[[:space:]]*//p' "${debian}/control" | head -n1)"
  [[ "$source_name" == "$package" ]] || fail "${package}: control Source is '$source_name'"

  changelog_version="$(sed -n '1s/^[^ ]* (\([^)]*\)).*/\1/p' "${debian}/changelog")"
  [[ "$changelog_version" =~ ^[0-9] ]] \
    || fail "${package}: malformed first changelog entry '$changelog_version'"

  [[ -x "${debian}/rules" ]] || fail "${package}: debian/rules is not executable"

  fetch_script="${GEMS_ROOT}/packages/${package}/fetch.sh"
  if [[ -f "$fetch_script" && ! -x "$fetch_script" ]]; then
    fail "${package}: fetch.sh is not executable"
  fi
done

# Arch PKGBUILDs must carry the same pin as sources.env, with a Renovate
# annotation so both files bump in one PR. Without this gate a sources.env
# bump leaves arch/<pkg> silently stale (the voxtype 1.4.1 incident).
for pkgbuild in "${GEMS_ROOT}"/arch/*/PKGBUILD; do
  package="$(basename "$(dirname "$pkgbuild")")"
  pin="$(gems_package_version "$package")"
  [[ -n "$pin" ]] || fail "arch/${package}: no sources.env pin"
  pkgver="$(sed -n 's/^pkgver=\([^[:space:]#]*\).*/\1/p' "$pkgbuild" | head -n1)"
  [[ "$pkgver" == "${pin#v}" ]] \
    || fail "arch/${package}: pkgver ${pkgver} does not match sources.env pin ${pin} (update pkgver and sha256sums)"
  grep -Eq "^pkgver=[^[:space:]#]+ # renovate: datasource=[^[:space:]]+ depName=$(gems_package_repo "$package")([[:space:]]|$)" "$pkgbuild" \
    || fail "arch/${package}: pkgver line missing Renovate annotation for $(gems_package_repo "$package")"
  srcinfo="${GEMS_ROOT}/arch/${package}/.SRCINFO"
  if [[ -f "$srcinfo" ]]; then
    srcinfo_ver="$(sed -n 's/^[[:space:]]*pkgver = //p' "$srcinfo" | head -n1)"
    [[ "$srcinfo_ver" == "$pkgver" ]] \
      || fail "arch/${package}: .SRCINFO pkgver ${srcinfo_ver} does not match PKGBUILD ${pkgver}"
  fi
done

# Fristad core packages are released as CalVer (YYYY.MM, fast lane YYYY.MM.N)
# through ci/bump-fristad.sh. The pre-CalVer v0.1.1 pin is tolerated until the
# first CalVer tag exists; anything else off-format is an error.
fristad_pin="$(gems_package_version fristad)"
fristad_ver="${fristad_pin#v}"
if [[ ! "$fristad_ver" =~ ^[0-9]{4}\.(0[1-9]|1[0-2])(\.[1-9][0-9]*)?$ ]]; then
  [[ "$fristad_ver" == "0.1.1" ]] \
    || fail "FRISTAD_VERSION ${fristad_pin} is not CalVer (YYYY.MM or YYYY.MM.N); use ci/bump-fristad.sh"
  echo "validate: note: FRISTAD_VERSION ${fristad_pin} predates CalVer"
fi

bash "${GEMS_ROOT}/ci/selftest.sh" || fail "ci/selftest.sh failed"

if [[ -f "${GEMS_ROOT}/backports/manifest.json" ]]; then
  while IFS=$'\t' read -r name mode version_var; do
    [[ "$mode" == upstream ]] || continue
    version="${!version_var:-}"
    expected="${version#v}-1+gems1"
    actual="$(sed -n '1s/^[^ ]* (\([^)]*\)).*/\1/p' \
      "${GEMS_ROOT}/backports/${name}/debian/changelog")"
    [[ "$actual" == "$expected" ]] \
      || fail "backport ${name}: changelog version '${actual}' does not match pin ${version}"
  done < <(jq -r '.[] | [.name, .mode, (.version_var // "")] | @tsv' \
    "${GEMS_ROOT}/backports/manifest.json")
fi

for suite in "${GEMS_SUITES[@]}"; do
  [[ "$suite" =~ ^(stable|testing|sid|resolute|stonking)$ ]] \
    || fail "unexpected suite $suite"
done

if [[ -f "${GEMS_ROOT}/backports/manifest.json" ]]; then
  jq -e 'type == "array"' "${GEMS_ROOT}/backports/manifest.json" >/dev/null \
    || fail "backports/manifest.json must be a JSON array"
  while IFS=$'\t' read -r name mode; do
    [[ -n "$name" ]] || fail "empty backport name"
    if [[ "$mode" == upstream ]]; then
      [[ -d "${GEMS_ROOT}/backports/${name}/debian" ]] \
        || fail "upstream backport $name has no packaging directory"
    fi
  done < <(jq -r '.[] | [.name, .mode] | @tsv' "${GEMS_ROOT}/backports/manifest.json")
fi

echo "validate: ok (${#GEMS_PACKAGES[@]} packages, ${#GEMS_SUITES[@]} suites)"
