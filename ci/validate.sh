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
# Executable bits are not a hard gate: every ci/*.sh is invoked through
# bash, and snapshot pushes (GitHub MCP push_files) strip mode 100755, so
# failing here would block exactly the pushes that fix other things.
# debian/rules and maintainer-script modes are restored in the build copy
# by gems_copy_debian (ci/lib.sh). Warn so a human can restore the bit in
# git when convenient; do not claim the bit survived a snapshot push.
warn_exec() {
  [[ -x $1 ]] || echo "validate: note: $1 is not executable in git (snapshot push strips exec bits; build restores where needed)"
}
for script in "${GEMS_ROOT}"/ci/*.sh; do warn_exec "$script"; done

# Large-file publish guard: the artifacts branch is a git branch, so any
# published file over GitHub's 100 MiB limit rejects the whole publish
# push. The publish preflight must keep naming oversized files before
# pushing.
grep -q 'limit_hard=' "${GEMS_ROOT}/ci/publish-user-site.sh" \
  || fail "ci/publish-user-site.sh: oversized-file preflight missing"

# zstd .debs (dh_builddeb -Zzstd, for the size-limited artifacts branch)
# trip Debian lintian's malformed-deb-archive error; ci/build-package.sh
# must keep suppressing that tag for those packages or every Debian-suite
# build of them goes red despite dpkg/apt unpacking them fine.
if grep -Rqs 'dh_builddeb.*-Zzstd' "${GEMS_ROOT}"/packages/*/debian/rules; then
  grep -q 'malformed-deb-archive' "${GEMS_ROOT}/ci/build-package.sh" \
    || fail "ci/build-package.sh: malformed-deb-archive suppression missing for zstd-built packages"
fi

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

  warn_exec "${debian}/rules"

  fetch_script="${GEMS_ROOT}/packages/${package}/fetch.sh"
  [[ -f $fetch_script ]] && warn_exec "$fetch_script"
done

# Config and tree must agree: a package directory that is not in
# ci/config.sh is never built, and a config entry without a directory
# fails only deep inside a matrix job. Catch both here.
for dir in "${GEMS_ROOT}"/packages/*/; do
  package="$(basename "$dir")"
  [[ " ${GEMS_PACKAGES[*]} " == *" ${package} "* ]] \
    || fail "packages/${package} exists but is not in GEMS_PACKAGES (never built)"
done
# Staged workflow copies must not go stale: once they match the live
# workflows they are dead weight that a later move would silently revert
# newer live changes with.
if [[ -d "${GEMS_ROOT}/.github/workflows-pending" ]]; then
  for staged in "${GEMS_ROOT}"/.github/workflows-pending/*.yml; do
    [[ -e $staged ]] || continue
    live="${GEMS_ROOT}/.github/workflows/$(basename "$staged")"
    if [[ -f $live ]] && cmp -s "$staged" "$live"; then
      fail ".github/workflows-pending/$(basename "$staged") is identical to the live workflow; delete the staging copy"
    fi
    echo "validate: note: staged workflow .github/workflows-pending/$(basename "$staged") not yet live"
  done
fi


# APT-only pivot guard: the Arch/pacman repo is removed (Arch packages move
# to the Fristad GHCR layer; see arch/README.md). Nothing in the live
# config, pins, or staged workflows may reintroduce Arch build/publish.
if declare -p GEMS_ARCH_PACKAGES >/dev/null 2>&1; then
  fail "ci/config.sh: GEMS_ARCH_PACKAGES is back; Gems is APT-only"
fi
if grep -Eq '^(FRISTAD|PARU|CHUNKAH|DISKTREE_BIN|QTENGINE|TZUPDATE|VKBASALT|LIB32_VKBASALT|XPADNEO_DKMS)_VERSION=' "${GEMS_ROOT}/sources.env"; then
  fail "sources.env: Arch-only pin is back; Gems is APT-only"
fi
if [[ -f "${GEMS_ROOT}/.github/workflows-pending/ci.yml" ]] \
  && grep -Eq 'build-arch|publish-arch|arch-fristad|pattern: .arch-' "${GEMS_ROOT}/.github/workflows-pending/ci.yml"; then
  fail ".github/workflows-pending/ci.yml: Arch build/publish step is back; Gems is APT-only"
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
