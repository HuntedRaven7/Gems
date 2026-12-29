#!/usr/bin/env bash
# Build and sign pacman repositories from built Arch packages.
# x86_64 (and `any`) packages stay in PUBLIC_DIR for backwards compatibility;
# aarch64 (and `any`) packages go in PUBLIC_DIR/aarch64. A single pacman DB
# cannot carry both architectures: repo-add keys entries by package name.
# usage: publish-arch.sh PACKAGES_DIR PUBLIC_DIR
set -euo pipefail

if (($# != 2)); then
  echo "usage: publish-arch.sh PACKAGES_DIR PUBLIC_DIR" >&2
  exit 2
fi

packages_dir="$1"
public_dir="$2"
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
repo_name=gems
page_url="${GEMS_PAGES_BASE_URL:-https://edward.tarxz.zip/gems}"
page_url="${page_url%/}"

shopt -s nullglob
pkgs=("$packages_dir"/*.pkg.tar.zst)
((${#pkgs[@]})) || { echo "publish-arch: no .pkg.tar.zst packages found" >&2; exit 1; }

x86_64_pkgs=()
aarch64_pkgs=()
any_pkgs=()
for pkg in "${pkgs[@]}"; do
  case "$pkg" in
    *-x86_64.pkg.tar.zst) x86_64_pkgs+=("$pkg") ;;
    *-aarch64.pkg.tar.zst) aarch64_pkgs+=("$pkg") ;;
    *-any.pkg.tar.zst) any_pkgs+=("$pkg") ;;
    *) echo "publish-arch: unrecognized package architecture: $pkg" >&2; exit 1 ;;
  esac
done

mkdir -p "$public_dir" "$public_dir/srcinfo"

# Generate AUR metadata from the committed PKGBUILDs in CI so local makepkg is
# not needed and cached build artifacts cannot carry stale .SRCINFO files.
for pkgbuild in "$repo_root"/arch/*/PKGBUILD; do
  pkg_dir="$(dirname "$pkgbuild")"
  pkg="$(basename "$pkg_dir")"
  docker run --rm -u "$(id -u):$(id -g)" \
    -v "${pkg_dir}:/src:ro" -w /tmp archlinux:latest \
    bash -c 'cp -r /src/. /tmp/ && makepkg --printsrcinfo' \
    > "$public_dir/srcinfo/${pkg}.SRCINFO"
done

build_repo() {
  local dest="$1"
  shift
  local repo_pkgs=("$@")
  if ((${#repo_pkgs[@]} == 0)); then
    echo "publish-arch: no packages for $dest" >&2
    exit 1
  fi
  mkdir -p "$dest"
  cp "${repo_pkgs[@]}" "$dest"/
  local dest_abs
  dest_abs="$(cd "$dest" && pwd)"
  (
    cd "$dest"
    if command -v repo-add >/dev/null 2>&1; then
      repo-add -n "${repo_name}.db.tar.gz" "${repo_pkgs[@]##*/}"
    else
      # Ubuntu's pacman package does not ship repo-add; use the Arch container.
      docker run --rm -u "$(id -u):$(id -g)" \
        -v "${dest_abs}:/work" -w /work archlinux:latest \
        repo-add -n "${repo_name}.db.tar.gz" "${repo_pkgs[@]##*/}"
    fi
    ln -sfn "${repo_name}.db.tar.gz" "${repo_name}.db"
    ln -sfn "${repo_name}.files.tar.gz" "${repo_name}.files"
  )
}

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

sign_repo() {
  local dest="$1"
  [[ -n "$gnupghome" ]] || return 0
  GNUPGHOME="$gnupghome" gpg --batch --yes --pinentry-mode loopback \
    --passphrase-file "$passfile" --detach-sign --armor \
    -o "$dest/${repo_name}.db.sig" "$dest/${repo_name}.db.tar.gz"
  cp "$dest/${repo_name}.db.sig" "$dest/${repo_name}.db.tar.gz.sig"
}

build_repo "$public_dir" "${x86_64_pkgs[@]}" "${any_pkgs[@]}"
build_repo "$public_dir/aarch64" "${aarch64_pkgs[@]}" "${any_pkgs[@]}"
sign_repo "$public_dir"
sign_repo "$public_dir/aarch64"

cat > "$public_dir/index.html" <<HTML
<!doctype html>
<meta charset="utf-8">
<title>Gems Arch Linux repository</title>
<h1>Gems Arch Linux repository</h1>
<p>Pacman packages built by Gems CI from the pinned PKGBUILDs in <code>arch/</code>.</p>
<pre>curl -fsSL ${page_url}/repo.gpg.asc -o /tmp/gems-key.asc
sudo pacman-key --add /tmp/gems-key.asc
sudo pacman-key --lsign-key ${key_id}
# Add to /etc/pacman.conf:
# [gems]
# SigLevel = Required DatabaseOptional
# Server = ${page_url}/arch            # x86_64
# Server = ${page_url}/arch/aarch64    # aarch64
sudo pacman -Sy</pre>
<p>Databases: <a href="${repo_name}.db.tar.gz">x86_64</a>, <a href="aarch64/${repo_name}.db.tar.gz">aarch64</a> (signed with <code>.sig</code>)</p>
<p><a href="srcinfo/">Generated .SRCINFO files</a></p>
HTML

rm -rf "$gnupghome" "$passfile"
echo "publish-arch: wrote ${#x86_64_pkgs[@]} x86_64, ${#aarch64_pkgs[@]} aarch64, ${#any_pkgs[@]} any packages"
