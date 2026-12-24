#!/usr/bin/env bash
# Build a signed APT repository from build artifacts.
# usage: publish.sh ARTIFACTS_DIR PUBLIC_DIR
set -euo pipefail

source "$(dirname "$0")/config.sh"
source "$(dirname "$0")/lib.sh"

if (($# != 2)); then
  echo "usage: publish.sh ARTIFACTS_DIR PUBLIC_DIR" >&2
  exit 2
fi

artifacts="$1"
public="$2"

gems_require apt-ftparchive gzip xz gpg curl mktemp

if [[ -z "${GEMS_GPG_KEY:-}" ]]; then
  echo "publish: GEMS_GPG_KEY must contain an ASCII-armored private key" >&2
  exit 1
fi

export GNUPGHOME
GNUPGHOME="$(mktemp -d)"
passphrase_file="$(mktemp)"
release_tmp="$(mktemp)"
chmod 700 "$GNUPGHOME"
chmod 600 "$passphrase_file"
printf '%s\n' "${GEMS_GPG_PASSPHRASE:-}" > "$passphrase_file"
trap 'rm -rf "$GNUPGHOME" "$passphrase_file" "$release_tmp"' EXIT

printf '%s\n' "$GEMS_GPG_KEY" | gpg --batch --import >/dev/null 2>&1
key_id="${GEMS_GPG_KEY_ID:-$(
  gpg --list-secret-keys --with-colons | awk -F: '$1 == "sec" { print $5; exit }'
)}"
if [[ -z "$key_id" ]]; then
  echo "publish: no signing key found" >&2
  exit 1
fi

mkdir -p "$public"
gpg --batch --yes --export "$key_id" > "$public/repo.gpg"
gpg --batch --yes --armor --export "$key_id" > "$public/repo.gpg.asc"

sign_args=(--batch --yes --pinentry-mode loopback --passphrase-file "$passphrase_file")

for suite in "${GEMS_SUITES[@]}"; do
  codename="$(gems_suite_codename "$suite")"
  if [[ -z "$codename" ]]; then
    echo "publish: could not resolve codename for $suite" >&2
    exit 1
  fi

  suite_artifacts="${artifacts}/${suite}"
  [[ -d "$suite_artifacts" ]] || { echo "publish: no artifacts for $suite" >&2; exit 1; }
  shopt -s nullglob
  all_debs=("$suite_artifacts"/*.deb)
  debs=()
  for deb in "${all_debs[@]}"; do
    # Debug symbol packages are large and would bloat the user-site artifact
    # branch history. Keep them out of both Packages indexes and the pool.
    [[ "$(basename "$deb")" == *dbgsym*.deb ]] && continue
    debs+=("$deb")
  done
  ((${#debs[@]})) || { echo "publish: no .deb files for $suite" >&2; exit 1; }

  pool="${public}/pool/${suite}"
  mkdir -p "$pool" "$public/dists/${suite}/main/binary-${GEMS_ARCH}"
  cp "${debs[@]}" "$pool"/

  (
    cd "$public"
    apt-ftparchive packages "pool/${suite}" \
      > "dists/${suite}/main/binary-${GEMS_ARCH}/Packages"
  )
  gzip -9c "$public/dists/${suite}/main/binary-${GEMS_ARCH}/Packages" \
    > "$public/dists/${suite}/main/binary-${GEMS_ARCH}/Packages.gz"
  xz -9c "$public/dists/${suite}/main/binary-${GEMS_ARCH}/Packages" \
    > "$public/dists/${suite}/main/binary-${GEMS_ARCH}/Packages.xz"

  apt-ftparchive \
    -o "APT::FTPArchive::Release::Origin=Gems" \
    -o "APT::FTPArchive::Release::Label=Gems" \
    -o "APT::FTPArchive::Release::Suite=${suite}" \
    -o "APT::FTPArchive::Release::Codename=${codename}" \
    -o "APT::FTPArchive::Release::Architectures=${GEMS_ARCH}" \
    -o "APT::FTPArchive::Release::Components=main" \
    -o "APT::FTPArchive::Release::Description=Gems prebuilt Debian packages (${suite})" \
    release "$public/dists/${suite}" > "$release_tmp"
  rm -f "$public/dists/${suite}/Release" \
    "$public/dists/${suite}/InRelease" "$public/dists/${suite}/Release.gpg"
  mv "$release_tmp" "$public/dists/${suite}/Release"

  gpg "${sign_args[@]}" --clearsign \
    -o "$public/dists/${suite}/InRelease" "$public/dists/${suite}/Release"
  gpg "${sign_args[@]}" --armor --detach-sign \
    -o "$public/dists/${suite}/Release.gpg" "$public/dists/${suite}/Release"
done

repository="${GITHUB_REPOSITORY:-owner/repo}"
owner="${repository%%/*}"
repo="${repository##*/}"
page_url="${GEMS_PAGES_BASE_URL:-https://${owner}.github.io/${repo}}"
page_url="${page_url%/}"

cat > "$public/index.html" <<HTML
<!doctype html>
<meta charset="utf-8">
<title>Gems Debian repository</title>
<h1>Gems Debian repository</h1>
<p>Signed APT repository for ${GEMS_ARCH}. Suites: ${GEMS_SUITES[*]}.</p>
<pre>sudo install -m 0755 -d /etc/apt/keyrings
curl -fsSL ${page_url}/repo.gpg | sudo gpg --dearmor -o /etc/apt/keyrings/gems.gpg
echo "deb [signed-by=/etc/apt/keyrings/gems.gpg arch=${GEMS_ARCH}] ${page_url} stable main" | sudo tee /etc/apt/sources.list.d/gems.list
sudo apt update</pre>
<p>Arch Linux packages: <a href="arch/">/gems/arch</a></p>
<p>Public key: <a href="repo.gpg">repo.gpg</a> (<a href="repo.gpg.asc">ASCII armor</a>)</p>
HTML

echo "publish: wrote signed repository to $public"
