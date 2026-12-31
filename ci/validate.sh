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

# Chroot mirror regression guard: fastly-first stock mirrorlist serialised
# CI downloads behind a slow edge. build-arch.sh must keep geo ahead of
# fastly and ParallelDownloads on (see the mirror block there).
build_arch="${GEMS_ROOT}/ci/build-arch.sh"
grep -q 'ParallelDownloads = 10' "$build_arch" \
  || fail "ci/build-arch.sh: ParallelDownloads fix missing"
geo_line="$(grep -n '^Server = https://geo.mirror.pkgbuild.com' "$build_arch" | head -n1 | cut -d: -f1)"
fastly_line="$(grep -n '^Server = https://fastly.mirror.pkgbuild.com' "$build_arch" | head -n1 | cut -d: -f1)"
[[ -n $geo_line && -n $fastly_line && $geo_line -lt $fastly_line ]] \
  || fail "ci/build-arch.sh: geo mirror must precede fastly in the chroot mirrorlist"

# Large-file publish guard: the artifacts branch is a git branch, so any
# published file over GitHub's 100 MiB limit rejects the whole publish
# push. homebrew shipped the installer's full git history at 154 MB and
# did exactly that; it must keep shallowing to the packaged tag, and the
# publish preflight must keep naming oversized files before pushing.
grep -q 'fetch --quiet --depth 1 origin' "${GEMS_ROOT}/arch/homebrew/PKGBUILD" \
  || fail "arch/homebrew/PKGBUILD: shallow-to-tag step missing (package exceeds GitHub's 100 MiB file limit)"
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
grep -q 'pool/main/${hash}' "${GEMS_ROOT}/ci/publish.sh" \
  || fail "ci/publish.sh: shared content-addressed pool missing (per-suite pools duplicate identical .debs)"
grep -q 'ln -sfn "stable/' "${GEMS_ROOT}/ci/publish-arch.sh" \
  || fail "ci/publish-arch.sh: alias must symlink into stable, not copy it"
grep -q 'arch_dir="$public_dir"' "${GEMS_ROOT}/ci/publish-arch.sh" \
  || fail "ci/publish-arch.sh: public/arch normalization missing (ci.yml would publish to arch/arch/)"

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
for dir in "${GEMS_ROOT}"/arch/*/; do
  package="$(basename "$dir")"
  [[ " ${GEMS_ARCH_PACKAGES[*]} " == *" ${package} "* ]] \
    || fail "arch/${package} exists but is not in GEMS_ARCH_PACKAGES (never built)"
done
for package in "${GEMS_ARCH_PACKAGES[@]}"; do
  [[ -f "${GEMS_ROOT}/arch/${package}/PKGBUILD" ]] \
    || fail "GEMS_ARCH_PACKAGES entry ${package} has no arch/${package}/PKGBUILD"
  [[ -n ${GEMS_REPOS[$package]:-} ]] || fail "arch/${package}: no GEMS_REPOS entry"
done
for dir in "${GEMS_ROOT}"/packages/*/; do
  package="$(basename "$dir")"
  [[ " ${GEMS_PACKAGES[*]} " == *" ${package} "* ]] \
    || fail "packages/${package} exists but is not in GEMS_PACKAGES (never built)"
done
for package in "${GEMS_ARCH_STABLE_PACKAGES[@]}"; do
  [[ " ${GEMS_ARCH_PACKAGES[*]} " == *" ${package} "* ]] \
    || fail "GEMS_ARCH_STABLE_PACKAGES entry ${package} is not in GEMS_ARCH_PACKAGES"
done
if ((${#GEMS_ARCH_PENDING_CHECKSUMS[@]})); then
  echo "validate: note: excluded from the Arch build matrix (pending checksums): ${GEMS_ARCH_PENDING_CHECKSUMS[*]}"
fi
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
  bash -n "$pkgbuild" || fail "arch/${package}: PKGBUILD shell syntax error"
  if grep -Eq 'TODO-compute' "$pkgbuild"; then
    fail "arch/${package}: placeholder TODO-compute checksum"
  fi
  # Every sha256sums entry is a real digest, except SKIP for a detached
  # signature source (.asc/.sig) whose package also pins validpgpkeys.
  # SKIP on a tarball would silently disable source verification.
  skip_count=0
  while IFS= read -r sum; do
    if [[ $sum == SKIP ]]; then
      ((skip_count += 1))
      grep -Eq '^validpgpkeys=' "$pkgbuild" \
        && grep -Eq '\.(asc|sig)(::|['"'"'")])' "$pkgbuild" \
        || fail "arch/${package}: SKIP checksum without a signature source and validpgpkeys"
    elif [[ ! $sum =~ ^[0-9a-f]{64}$ ]]; then
      fail "arch/${package}: malformed sha256sums entry '${sum}'"
    fi
  done < <(awk '/^sha256sums/ {in_sums=1} in_sums {print} in_sums && /\)/ {in_sums=0}' \
      "$pkgbuild" | grep -Eo "'[^']+'" | tr -d "'")
  # At most one SKIP per detached-signature source; a second SKIP can
  # only be hiding an unverified tarball.
  sig_count="$(grep -Ec '\.(asc|sig)(::|['"'"'")])' "$pkgbuild" || true)"
  ((skip_count <= sig_count)) \
    || fail "arch/${package}: ${skip_count} SKIP checksums but only ${sig_count} signature source(s)"
  # CI builds only the arches ci/config.sh lists; each must be declared
  # by the PKGBUILD itself (any = built once on x86_64).
  pkg_arches="$(sed -n "s/^arch=(\(.*\))/\1/p" "$pkgbuild" | head -n1 | tr -d "'")"
  # shellcheck disable=SC2086 # arch list is space-separated by design
  for want in ${GEMS_ARCH_PKG_ARCHES[$package]:-x86_64 aarch64}; do
    [[ " ${pkg_arches} " == *" ${want} "* ]] \
      || fail "arch/${package}: ci/config.sh builds ${want} but PKGBUILD arch=(${pkg_arches})"
  done
  srcinfo="${GEMS_ROOT}/arch/${package}/.SRCINFO"
  if [[ -f "$srcinfo" ]]; then
    srcinfo_ver="$(sed -n 's/^[[:space:]]*pkgver = //p' "$srcinfo" | head -n1)"
    [[ "$srcinfo_ver" == "$pkgver" ]] \
      || fail "arch/${package}: .SRCINFO pkgver ${srcinfo_ver} does not match PKGBUILD ${pkgver}"
    pkgrel="$(sed -n 's/^pkgrel=\([^[:space:]#]*\).*/\1/p' "$pkgbuild" | head -n1)"
    srcinfo_rel="$(sed -n 's/^[[:space:]]*pkgrel = //p' "$srcinfo" | head -n1)"
    [[ "$srcinfo_rel" == "$pkgrel" ]] \
      || fail "arch/${package}: .SRCINFO pkgrel ${srcinfo_rel} does not match PKGBUILD ${pkgrel}"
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
