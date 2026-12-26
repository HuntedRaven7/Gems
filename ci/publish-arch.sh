#!/usr/bin/env bash
# Build and sign a pacman repository from built Arch packages.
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
page_url="${GEMS_PAGES_BASE_URL:-https://quinn.tarxz.zip/gems}"
page_url="${page_url%/}"

shopt -s nullglob
pkgs=("$packages_dir"/*.pkg.tar.zst)
((${#pkgs[@]})) || { echo "publish-arch: no .pkg.tar.zst packages found" >&2; exit 1; }

mkdir -p "$public_dir" "$public_dir/srcinfo"
cp "${pkgs[@]}" "$public_dir/"

# Generate AUR metadata from the committed PKGBUILDs in CI so local makepkg is
# not needed and cached build artifacts cannot carry stale .SRCINFO files.
for pkgbuild in "$repo_root"/arch/*/PKGBUILD; do
  pkg_dir="$(dirname "$pkgbuild")"
  pkg="$(basename "$pkg_dir")"
  docker run --rm -u "$(id -u):$(id -g)" \
    -v "${pkg_dir}:/src:ro" -w /src archlinux:latest \
    makepkg --printsrcinfo > "$public_dir/srcinfo/${pkg}.SRCINFO"
done

public_abs="$(cd "$public_dir" && pwd)"
(
  cd "$public_dir"
  if command -v repo-add >/dev/null 2>&1; then
    repo-add -n "${repo_name}.db.tar.gz" "${pkgs[@]##*/}"
  else
    # Ubuntu's pacman package does not ship repo-add; use the Arch container.
    docker run --rm -u "$(id -u):$(id -g)" \
      -v "${public_abs}:/work" -w /work archlinux:latest \
      repo-add -n "${repo_name}.db.tar.gz" "${pkgs[@]##*/}"
  fi
  ln -sfn "${repo_name}.db.tar.gz" "${repo_name}.db"
  ln -sfn "${repo_name}.files.tar.gz" "${repo_name}.files"
)

key_id="${GEMS_GPG_KEY_ID:-GEMS}"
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
  GNUPGHOME="$gnupghome" gpg --batch --yes --pinentry-mode loopback \
    --passphrase-file "$passfile" --detach-sign --armor \
    -o "$public_dir/${repo_name}.db.sig" "$public_dir/${repo_name}.db.tar.gz"
  cp "$public_dir/${repo_name}.db.sig" "$public_dir/${repo_name}.db.tar.gz.sig"
  rm -rf "$gnupghome" "$passfile"
fi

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
# Server = ${page_url}/arch
sudo pacman -Sy</pre>
<p>Database: <a href="${repo_name}.db.tar.gz">${repo_name}.db.tar.gz</a> (<a href="${repo_name}.db.sig">signature</a>)</p>
<p><a href="srcinfo/">Generated .SRCINFO files</a></p>
HTML

echo "publish-arch: wrote ${#pkgs[@]} packages to $public_dir"
