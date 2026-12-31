#!/usr/bin/env bash
# Build and sign pacman repositories from built Arch packages.
#
# Channel layout under PUBLIC_DIR/arch:
#   stable/              x86_64 (and `any`) stable channel
#   stable/aarch64/      aarch64 (and `any`) stable channel
#   testing/             x86_64 (and `any`) testing channel
#   testing/aarch64/     aarch64 (and `any`) testing channel
#   (root)               backwards-compatible alias for stable
#   aarch64/             backwards-compatible alias for stable/aarch64
#   srcinfo/             generated .SRCINFO files
#
# `promote` copies the exact tested .pkg.tar.zst artifacts (and any detached
# signatures) from testing to stable without rebuilding, then regenerates and
# signs the stable databases.
#
# usage:
#   publish-arch.sh PACKAGES_DIR PUBLIC_DIR [PREVIOUS_PUBLIC_DIR]
#   publish-arch.sh promote PUBLIC_DIR [PACKAGE ... | all]
#
# Promotion also checks, before copying anything, that the testing databases
# carry a valid signature from the signing key (needs GEMS_GPG_KEY), and, when
# GEMS_PROMOTE_EXPECT_VERSION is set (e.g. 2027.01), that every promoted
# package whose name starts with "fristad" has exactly that pkgver.
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

repo_name=gems
page_url="${GEMS_PAGES_BASE_URL:-https://edward.tarxz.zip/gems}"
page_url="${page_url%/}"
shopt -s nullglob

if (($# < 2)); then
  echo "usage: publish-arch.sh PACKAGES_DIR PUBLIC_DIR [PREVIOUS_PUBLIC_DIR]" >&2
  echo "       publish-arch.sh promote PUBLIC_DIR [PACKAGE ... | all]" >&2
  exit 2
fi

mode=build
if [[ "$1" == "promote" ]]; then
  mode=promote
  shift
  public_dir="$1"
  shift
  promote_list=("$@")
else
  packages_dir="$1"
  public_dir="$2"
  previous_public_dir="${3:-}"
fi

# Callers disagree on PUBLIC_DIR: publish-fristad.yml and promote.yml pass
# the site root (public), ci.yml passes public/arch. Accept both instead
# of silently publishing to arch/arch/... -- which is where the rejected
# 154 MB homebrew file was headed, and would have left /gems/arch/stable
# missing after a full CI publish.
public_dir="${public_dir%/}"
if [[ "$public_dir" == */arch || "$public_dir" == arch ]]; then
  arch_dir="$public_dir"
else
  arch_dir="${public_dir}/arch"
fi
testing_x86="${arch_dir}/testing"
testing_arm="${arch_dir}/testing/aarch64"
stable_x86="${arch_dir}/stable"
stable_arm="${arch_dir}/stable/aarch64"

pkg_ext='.pkg.tar.zst'
sig_exts=('.sig' '.asc')

# Read pkgname from the package's .PKGINFO so hyphenated names are handled
# exactly, without guessing where pkgver begins in the filename.
gems_pkgname_of() {
  local pkg="$1" info
  if command -v bsdtar >/dev/null 2>&1; then
    info="$(bsdtar -xOf "$pkg" .PKGINFO 2>/dev/null || true)"
  else
    info="$(tar --zstd -xOf "$pkg" .PKGINFO 2>/dev/null || true)"
  fi
  printf '%s\n' "$info" | sed -n 's/^pkgname = //p' | head -n1
}

gems_arch_of() {
  case "$1" in
    *-x86_64.pkg.tar.zst) printf 'x86_64' ;;
    *-aarch64.pkg.tar.zst) printf 'aarch64' ;;
    *-any.pkg.tar.zst) printf 'any' ;;
    *) return 1 ;;
  esac
}

gems_in_stable_allowlist() {
  local name="$1" stable
  for stable in "${GEMS_ARCH_STABLE_PACKAGES[@]}"; do
    [[ "$name" == "$stable" ]] && return 0
  done
  return 1
}

# Remove older versions of the same pkgname/arch from a channel pool, including
# their detached signatures, so promotion and rebuilds never leave stale files.
gems_prune_older() {
  local dest="$1" new_file="$2" name="$3" arch="$4" old old_name old_arch
  for old in "${dest}"/*"${pkg_ext}"; do
    [[ "$old" == "$new_file" ]] && continue
    old_name="$(gems_pkgname_of "$old")"
    old_arch="$(gems_arch_of "$old")" || continue
    [[ "$old_name" == "$name" && "$old_arch" == "$arch" ]] || continue
    rm -f "$old" "${old}.sig" "${old}.asc"
  done
}

# Copy one exact built artifact plus any detached signature into dest.
gems_copy_pkg() {
  local src="$1" dest="$2" name arch target
  name="$(gems_pkgname_of "$src")"
  [[ -n "$name" ]] || { echo "publish-arch: cannot read pkgname from $src" >&2; return 1; }
  arch="$(gems_arch_of "$src")" || { echo "publish-arch: unrecognized package architecture: $src" >&2; return 1; }
  mkdir -p "$dest"
  target="${dest}/${src##*/}"
  if [[ -e $target && $(readlink -f -- "$src") == $(readlink -f -- "$target") ]]; then return 0; fi
  gems_prune_older "$dest" "$target" "$name" "$arch"
  cp "$src" "$target"
  local ext
  for ext in "${sig_exts[@]}"; do
    if [[ -f "${src}${ext}" ]]; then
      cp "${src}${ext}" "${target}${ext}"
    fi
  done
  return 0
}

gems_seed_channel() {
  local src_root="$1" x86_dest="$2" arm_dest="$3" pkg
  for pkg in "${src_root}"/*"${pkg_ext}"; do
    gems_copy_pkg "$pkg" "$x86_dest"
  done
  for pkg in "${src_root}/aarch64"/*"${pkg_ext}"; do
    gems_copy_pkg "$pkg" "$arm_dest"
  done
}

# Signing setup (preserves the existing GEMS_GPG_KEY convention).
key_id="${GEMS_GPG_KEY_ID:-GEMS}"
gnupghome=""
passfile=""
if [[ -n "${GEMS_GPG_KEY:-}" ]]; then
  gnupghome="$(mktemp -d)"
  passfile="$(mktemp)"
  chmod 700 "$gnupghome"
  chmod 600 "$passfile"
  printf '%s\n' "${GEMS_GPG_PASSPHRASE:-}" > "$passfile"
  printf '%s\n' "$GEMS_GPG_KEY" | GNUPGHOME="$gnupghome" gpg --batch --import >/dev/null 2>&1
  key_id="${GEMS_GPG_KEY_ID:-$(
    GNUPGHOME="$gnupghome" gpg --list-secret-keys --with-colons \
      | awk -F: '$1 == "sec" { print $5; exit }'
  )}"
fi
cleanup() {
  [[ -n "$gnupghome" ]] && rm -rf "$gnupghome"
  [[ -n "$passfile" ]] && rm -f "$passfile"
}
trap cleanup EXIT

gems_sign_repo() {
  local dest="$1"
  # Never publish an unsigned database silently: a missing secret must
  # fail the publish, not downgrade SigLevel for every client.
  [[ -n "$gnupghome" ]] || { echo "publish-arch: GEMS_GPG_KEY is required to sign databases" >&2; exit 1; }
  GNUPGHOME="$gnupghome" gpg --batch --yes --pinentry-mode loopback \
    --passphrase-file "$passfile" --detach-sign --armor \
    -o "$dest/${repo_name}.db.sig" "$dest/${repo_name}.db.tar.gz"
  cp "$dest/${repo_name}.db.sig" "$dest/${repo_name}.db.tar.gz.sig"
}

gems_build_repo() {
  local dest="$1" pkgs=() repo_pkgs=() dest_abs
  if [[ ! -d "$dest" ]]; then
    echo "publish-arch: no channel directory $dest" >&2
    exit 1
  fi
  pkgs=("${dest}"/*"${pkg_ext}")
  if ((${#pkgs[@]} == 0)); then
    echo "publish-arch: no packages for $dest; skipping empty channel"
    return 0
  fi
  for pkg in "${pkgs[@]}"; do
    repo_pkgs+=("${pkg##*/}")
  done
  dest_abs="$(cd "$dest" && pwd)"
  (
    cd "$dest"
    rm -f "${repo_name}.db.tar.gz" "${repo_name}.db" \
      "${repo_name}.files.tar.gz" "${repo_name}.files" \
      "${repo_name}.db.sig" "${repo_name}.db.tar.gz.sig"
    if command -v repo-add >/dev/null 2>&1; then
      repo-add -n "${repo_name}.db.tar.gz" "${repo_pkgs[@]}"
    else
      # Ubuntu's pacman package does not ship repo-add; use the Arch container.
      docker run --rm -u "$(id -u):$(id -g)" \
        -v "${dest_abs}:/work" -w /work archlinux:latest \
        repo-add -n "${repo_name}.db.tar.gz" "${repo_pkgs[@]}"
    fi
    ln -sfn "${repo_name}.db.tar.gz" "${repo_name}.db"
    ln -sfn "${repo_name}.files.tar.gz" "${repo_name}.files"
  )
  gems_sign_repo "$dest"
}

# Debug split packages are never published (size). The workflow deletes
# them from the fresh artifacts, but a previously seeded channel can still
# carry one (paru-debug reached testing that way), so prune every channel
# here where seeding and promotion both pass through.
gems_prune_debug() {
  local dest
  for dest in "$testing_x86" "$testing_arm" "$stable_x86" "$stable_arm"; do
    [[ -d $dest ]] || continue
    find "$dest" -maxdepth 1 -name '*-debug-*.pkg.tar.zst*' -delete
  done
}

# A publish must not silently shrink a channel: every package CI is
# configured to build must be present in testing (x86_64), and every
# stable-allowlisted package in stable (x86_64), after seeding + overlay.
# Seeding preserves promoted/older artifacts, so absence means the input
# artifact set was partial (e.g. the old fristad+paru-only download).
gems_assert_channels() {
  local dest name pkg found pair
  for pair in "$testing_x86|${GEMS_ARCH_PACKAGES[*]}" \
      "$stable_x86|${GEMS_ARCH_STABLE_PACKAGES[*]}"; do
    dest="${pair%%|*}"
    # shellcheck disable=SC2086 # package list is space-separated by design
    for name in ${pair##*|}; do
      found=0
      for pkg in "${dest}"/*"${pkg_ext}"; do
        [[ $(gems_pkgname_of "$pkg") == "$name" ]] && { found=1; break; }
      done
      ((found)) || { echo "publish-arch: $name missing from $dest; refusing to publish a partial channel" >&2; exit 1; }
    done
  done
}

gems_generate_srcinfo() {
  local root="${GEMS_ROOT}" pkgbuild pkg_dir pkg
  mkdir -p "${arch_dir}/srcinfo"
  for pkgbuild in "${root}"/arch/*/PKGBUILD; do
    pkg_dir="$(dirname "$pkgbuild")"
    pkg="$(basename "$pkg_dir")"
    docker run --rm -u "$(id -u):$(id -g)" \
      -v "${pkg_dir}:/src:ro" -w /tmp archlinux:latest \
      bash -c 'cp -r /src/. /tmp/ && makepkg --printsrcinfo' \
      > "${arch_dir}/srcinfo/${pkg}.SRCINFO"
  done
}

# Point the legacy /gems/arch (and /gems/arch/aarch64) URLs at the exact stable
# artifacts and signed database for backwards compatibility.
gems_refresh_alias() {
  local f dest
  for dest in "${arch_dir}" "${arch_dir}/aarch64"; do
    mkdir -p "$dest"
    for f in "$dest"/*; do
      [[ -f "$f" || -L "$f" ]] || continue
      rm -f "$f"
    done
  done
  shopt -s nullglob
  local candidates=()
  for f in "${stable_x86}"/*"${pkg_ext}" \
    "${stable_x86}"/*"${pkg_ext}.sig" "${stable_x86}"/*"${pkg_ext}.asc" \
    "${stable_x86}"/"${repo_name}".db "${stable_x86}"/"${repo_name}".db.tar.gz \
    "${stable_x86}"/"${repo_name}".db.sig "${stable_x86}"/"${repo_name}".db.tar.gz.sig \
    "${stable_x86}"/"${repo_name}".files "${stable_x86}"/"${repo_name}".files.tar.gz; do
    [[ -f "$f" || -L "$f" ]] && candidates+=("$f")
  done
  # Symlink, don't copy: the alias duplicates all of stable (~40 MiB).
  # Git stores the link, so the artifacts branch and every publish push
  # shrink; upload-pages-artifact dereferences links when packing the
  # Pages site, so /gems/arch/<file> still serves the exact stable bytes
  # at the same URL. (Published Pages size is unchanged -- see README.)
  for f in "${candidates[@]}"; do
    ln -sfn "stable/${f##*/}" "${arch_dir}/${f##*/}"
  done
  candidates=()
  for f in "${stable_arm}"/*"${pkg_ext}" \
    "${stable_arm}"/*"${pkg_ext}.sig" "${stable_arm}"/*"${pkg_ext}.asc" \
    "${stable_arm}"/"${repo_name}".db "${stable_arm}"/"${repo_name}".db.tar.gz \
    "${stable_arm}"/"${repo_name}".db.sig "${stable_arm}"/"${repo_name}".db.tar.gz.sig \
    "${stable_arm}"/"${repo_name}".files "${stable_arm}"/"${repo_name}".files.tar.gz; do
    [[ -f "$f" || -L "$f" ]] && candidates+=("$f")
  done
  for f in "${candidates[@]}"; do
    ln -sfn "../stable/aarch64/${f##*/}" "${arch_dir}/aarch64/${f##*/}"
  done
}

gems_write_index() {
  cat > "${arch_dir}/index.html" <<HTML
<!doctype html>
<meta charset="utf-8">
<title>Gems Arch Linux repository</title>
<h1>Gems Arch Linux repository</h1>
<p>Pacman packages built by Gems CI from the pinned PKGBUILDs in <code>arch/</code>.</p>
<p>Channels: <a href="stable/">stable</a> (default), <a href="testing/">testing</a> (dogfood first).
The repository root <code>/gems/arch</code> is an alias to <code>stable</code>.</p>
<pre>curl -fsSL ${page_url}/repo.gpg.asc -o /tmp/gems-key.asc
sudo pacman-key --add /tmp/gems-key.asc
sudo pacman-key --lsign-key ${key_id}
# Add to /etc/pacman.conf:
# [gems]
# SigLevel = Required DatabaseOptional
# Server = ${page_url}/arch/stable   # x86_64 (alias: ${page_url}/arch)
# Server = ${page_url}/arch/stable/aarch64   # aarch64
sudo pacman -Sy</pre>
<p>Databases: <a href="stable/${repo_name}.db.tar.gz">stable x86_64</a>,
<a href="stable/aarch64/${repo_name}.db.tar.gz">stable aarch64</a>,
<a href="testing/${repo_name}.db.tar.gz">testing x86_64</a>,
<a href="testing/aarch64/${repo_name}.db.tar.gz">testing aarch64</a> (signed with <code>.sig</code>)</p>
<p><a href="srcinfo/">Generated .SRCINFO files</a></p>
HTML
}

# pkgver (without pkgrel) read from a package's .PKGINFO.
gems_pkgver_of() {
  local pkg="$1" info
  if command -v bsdtar >/dev/null 2>&1; then
    info="$(bsdtar -xOf "$pkg" .PKGINFO 2>/dev/null || true)"
  else
    info="$(tar --zstd -xOf "$pkg" .PKGINFO 2>/dev/null || true)"
  fi
  printf '%s\n' "$info" | sed -n 's/^pkgver = //p; ' | head -n1 | sed 's/-[^-]*$//'
}

# Refuse to promote from a testing channel whose database is unsigned or
# carries a bad signature, so only artifacts published by this pipeline move.
gems_verify_testing_signatures() {
  local dir db
  [[ -n "$gnupghome" ]] || { echo "publish-arch: promotion needs GEMS_GPG_KEY to verify and re-sign databases" >&2; exit 1; }
  for dir in "$testing_x86" "$testing_arm"; do
    db="${dir}/${repo_name}.db.tar.gz"
    [[ -f "$db" ]] || continue
    [[ -f "${dir}/${repo_name}.db.sig" ]] || { echo "publish-arch: ${dir} database has no signature" >&2; exit 1; }
    GNUPGHOME="$gnupghome" gpg --batch --verify "${dir}/${repo_name}.db.sig" "$db" >/dev/null 2>&1 \
      || { echo "publish-arch: bad signature on ${db}" >&2; exit 1; }
  done
}

# With GEMS_PROMOTE_EXPECT_VERSION set, a Fristad package at any other version
# stops the promotion.
gems_check_expected_version() {
  local pkg="$1" name ver
  [[ -n "${GEMS_PROMOTE_EXPECT_VERSION:-}" ]] || return 0
  name="$(gems_pkgname_of "$pkg")"
  [[ "$name" == fristad* ]] || return 0
  ver="$(gems_pkgver_of "$pkg")"
  if [[ "$ver" != "$GEMS_PROMOTE_EXPECT_VERSION" ]]; then
    echo "publish-arch: testing has ${name} ${ver}, expected ${GEMS_PROMOTE_EXPECT_VERSION}; not promoting" >&2
    exit 1
  fi
}

if [[ "$mode" == "promote" ]]; then
  gems_verify_testing_signatures
  [[ -d "${testing_x86}" && -d "${stable_x86}" ]] || {
    echo "publish-arch: promote requires existing testing and stable channels in ${arch_dir}" >&2
    exit 1
  }
  mkdir -p "${stable_arm}"

  if ((${#promote_list[@]} == 0)) || [[ "${promote_list[0]}" == "all" ]]; then
    # Promote every package present in testing, newest first per pkgname/arch.
    promote_all=1
  else
    promote_all=0
    names=()
    IFS=',' read -r -a names <<< "${promote_list[*]}"
  fi

  promoted=0
  if ((promote_all)); then
    for pair in "${testing_x86}|${stable_x86}" "${testing_arm}|${stable_arm}"; do
      src="${pair%%|*}"
      dest="${pair##*|}"
      for pkg in "${src}"/*"${pkg_ext}"; do
        gems_check_expected_version "$pkg"
        gems_copy_pkg "$pkg" "$dest"
        ((promoted += 1))
      done
    done
  else
    for name in "${names[@]}"; do
      name="${name//[[:space:]]/}"
      [[ -n "$name" ]] || continue
      for pair in "${testing_x86}|${stable_x86}" "${testing_arm}|${stable_arm}"; do
        src="${pair%%|*}"
        dest="${pair##*|}"
        for pkg in "${src}"/*"${pkg_ext}"; do
          [[ "$(gems_pkgname_of "$pkg")" == "$name" ]] || continue
          gems_check_expected_version "$pkg"
          gems_copy_pkg "$pkg" "$dest"
          ((promoted += 1))
        done
      done
    done
  fi
  ((promoted)) || { echo "publish-arch: no testing artifacts matched promotion request" >&2; exit 1; }

  gems_prune_debug
  gems_generate_srcinfo
  gems_build_repo "$stable_x86"
  gems_build_repo "$stable_arm"
  gems_refresh_alias
  gems_write_index
  echo "publish-arch: promoted ${promoted} testing artifact(s) into stable (no rebuild)"
  exit 0
fi

# Build mode: PACKAGES_DIR PUBLIC_DIR [PREVIOUS_PUBLIC_DIR]
[[ -n ${GEMS_GPG_KEY:-} ]] || { echo "publish-arch: GEMS_GPG_KEY is required to sign databases" >&2; exit 1; }
[[ -d "$packages_dir" ]] || { echo "publish-arch: no packages directory $packages_dir" >&2; exit 1; }
pkgs=("${packages_dir}"/*"${pkg_ext}")
((${#pkgs[@]})) || { echo "publish-arch: no .pkg.tar.zst packages found" >&2; exit 1; }

mkdir -p "$testing_x86" "$testing_arm" "$stable_x86" "$stable_arm" "${arch_dir}/srcinfo"
if [[ -n "$previous_public_dir" && -d "${previous_public_dir}/arch" ]]; then
  gems_seed_channel "${previous_public_dir}/arch/testing" "$testing_x86" "$testing_arm"
  gems_seed_channel "${previous_public_dir}/arch/stable" "$stable_x86" "$stable_arm"
fi

x86_count=0
arm_count=0
any_count=0
stable_count=0
for pkg in "${pkgs[@]}"; do
  [[ ${pkg##*/} == *-debug-* ]] && continue
  arch="$(gems_arch_of "$pkg")" || { echo "publish-arch: unrecognized package architecture: $pkg" >&2; exit 1; }
  name="$(gems_pkgname_of "$pkg")"
  [[ -n "$name" ]] || { echo "publish-arch: cannot read pkgname from $pkg" >&2; exit 1; }
  in_stable=0
  gems_in_stable_allowlist "$name" && in_stable=1

  case "$arch" in
    x86_64)
      gems_copy_pkg "$pkg" "$testing_x86"
      ((x86_count += 1))
      if ((in_stable)); then gems_copy_pkg "$pkg" "$stable_x86"; ((stable_count += 1)); fi
      ;;
    aarch64)
      gems_copy_pkg "$pkg" "$testing_arm"
      ((arm_count += 1))
      if ((in_stable)); then gems_copy_pkg "$pkg" "$stable_arm"; ((stable_count += 1)); fi
      ;;
    any)
      gems_copy_pkg "$pkg" "$testing_x86"
      gems_copy_pkg "$pkg" "$testing_arm"
      ((any_count += 1))
      if ((in_stable)); then
        gems_copy_pkg "$pkg" "$stable_x86"
        gems_copy_pkg "$pkg" "$stable_arm"
        ((stable_count += 2))
      fi
      ;;
  esac
done

gems_prune_debug
gems_assert_channels
gems_generate_srcinfo
gems_build_repo "$testing_x86"
gems_build_repo "$testing_arm"
gems_build_repo "$stable_x86"
gems_build_repo "$stable_arm"
gems_refresh_alias
gems_write_index

echo "publish-arch: wrote ${x86_count} x86_64, ${arm_count} aarch64, ${any_count} any packages (${stable_count} into stable)"
