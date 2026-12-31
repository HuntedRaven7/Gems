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

gems_require apt-ftparchive gzip xz gpg curl mktemp sha256sum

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

referenced="$(mktemp)"
trap 'rm -rf "$GNUPGHOME" "$passphrase_file" "$release_tmp" "$referenced"' EXIT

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

  # Shared content-addressed pool: pool/main/<sha256[0:16]>/<filename>.
  # The same .deb built for several suites (arch-all packages, identical
  # vendored payloads) is stored once; same filename with different
  # content (per-suite builds) lands in different hash directories, so
  # nothing collides. Suite URLs are unchanged -- only the Filename:
  # path inside each suite's Packages index points into the shared pool,
  # which is internal to the repository layout. Per-suite pool/<suite>/
  # directories duplicated every identical package and grew without
  # bound, since nothing pruned superseded versions from a seeded tree.
  mkdir -p "$public/dists/${suite}/main/binary-${GEMS_ARCH}"
  declare -A pool_path=()
  for deb in "${debs[@]}"; do
    hash="$(sha256sum "$deb" | cut -c1-16)"
    rel="pool/main/${hash}/$(basename "$deb")"
    mkdir -p "$public/pool/main/${hash}"
    [[ -f "$public/$rel" ]] || cp "$deb" "$public/$rel"
    pool_path["$(basename "$deb")"]="$rel"
    echo "$rel" >> "$referenced"
  done

  # apt-ftparchive scans the artifact dir (dbgsym included); rewrite
  # Filename: to the shared pool path and drop stanzas whose file was
  # not copied (dbgsym), so the index only lists published packages.
  map_file="$(mktemp)"
  for name in "${!pool_path[@]}"; do
    printf '%s\t%s\n' "$name" "${pool_path[$name]}" >> "$map_file"
  done
  apt-ftparchive packages "$suite_artifacts" | awk -v map="$map_file" '
    BEGIN { while ((getline line < map) > 0) { split(line, a, "\t"); path[a[1]] = a[2] } RS = ""; ORS = "\n\n" }
    {
      n = split($0, lines, "\n"); keep = 0
      for (i = 1; i <= n; i++) {
        if (lines[i] ~ /^Filename: /) {
          file = lines[i]; sub(/^Filename: .*\//, "", file)
          if (file in path) { lines[i] = "Filename: " path[file]; keep = 1 }
        }
      }
      if (keep) { for (i = 1; i <= n; i++) print lines[i]; print "" }
    }' > "$public/dists/${suite}/main/binary-${GEMS_ARCH}/Packages"
  rm -f "$map_file"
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

# Prune everything in the pool no suite references any more: superseded
# versions from a seeded tree and the legacy per-suite pool/<suite>/
# layout. publish.sh always regenerates every suite, so unreferenced
# pool files are stale by construction.
if [[ -d "$public/pool" ]]; then
  sort -u "$referenced" > "$referenced.sorted"
  (cd "$public" && find pool -type f | sort) > "$referenced.present"
  comm -13 "$referenced.sorted" "$referenced.present" | while IFS= read -r stale; do
    rm -f "$public/$stale"
  done
  find "$public/pool" -type d -empty -delete
  rm -f "$referenced.sorted" "$referenced.present"
fi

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
