#!/usr/bin/env bash
# Build a pacman repository from built Arch packages.
# usage: publish-arch.sh PACKAGES_DIR PUBLIC_DIR
set -euo pipefail

if (($# != 2)); then
  echo "usage: publish-arch.sh PACKAGES_DIR PUBLIC_DIR" >&2
  exit 2
fi

packages_dir="$1"
public_dir="$2"
repo_name=gems
page_url="${GEMS_PAGES_BASE_URL:-https://quinn.tarxz.zip/gems}"
page_url="${page_url%/}"

shopt -s nullglob
pkgs=("$packages_dir"/*.pkg.tar.zst)
((${#pkgs[@]})) || { echo "publish-arch: no .pkg.tar.zst packages found" >&2; exit 1; }

mkdir -p "$public_dir"
cp "${pkgs[@]}" "$public_dir/"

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

cat > "$public_dir/index.html" <<HTML
<!doctype html>
<meta charset="utf-8">
<title>Gems Arch Linux repository</title>
<h1>Gems Arch Linux repository</h1>
<p>Pacman packages built by Gems CI from the pinned PKGBUILDs in <code>arch/</code>.</p>
<pre>sudo pacman-key --init
sudo pacman-key --populate
# Add to /etc/pacman.conf:
# [gems]
# SigLevel = Never
# Server = ${page_url}/arch
sudo pacman -Sy</pre>
<p>Database: <a href="${repo_name}.db.tar.gz">${repo_name}.db.tar.gz</a></p>
HTML

echo "publish-arch: wrote ${#pkgs[@]} packages to $public_dir"
