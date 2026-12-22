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
