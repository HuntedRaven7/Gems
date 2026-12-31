#!/usr/bin/env bash
# Build one Arch package from arch/<pkgname>/PKGBUILD in a clean chroot
# (devtools: mkarchroot + makechrootpkg), then run the namcap gate on it.
#
# Must run as root inside an Arch Linux environment with devtools installed and
# enough privilege for systemd-nspawn (a --privileged container in CI).
# Optional LOCAL_DEP arguments are installed into the build chroot from OUT_DIR
# so intra-repo dependencies resolve without a published repository.
#
# The pacman cache and the cargo and Go module caches are kept outside the
# chroot so CI can persist them between runs:
#   GEMS_PACMAN_CACHE  default /var/cache/pacman/pkg
#   GEMS_TOOL_CACHE    default /var/cache/gems (cargo/, go/)
#   GEMS_CHROOT_DIR    default /var/lib/gems-chroot
#
# usage: build-arch.sh PKGNAME OUT_DIR [LOCAL_DEP ...]
# Local dependencies are looked up in OUT_DIR, then in $GEMS_LOCAL_DEP_DIR
# when set, so CI can keep dependency builds out of the uploaded artifact.
set -euo pipefail

if (($# < 2)); then
  echo "usage: build-arch.sh PKGNAME OUT_DIR [LOCAL_DEP ...]" >&2
  exit 2
fi

pkg="$1"
mkdir -p "$2"
out="$(cd "$2" && pwd)"
shift 2
local_deps=("$@")
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
chroot="${GEMS_CHROOT_DIR:-/var/lib/gems-chroot}"
pacman_cache="${GEMS_PACMAN_CACHE:-/var/cache/pacman/pkg}"
tool_cache="${GEMS_TOOL_CACHE:-/var/cache/gems}"
# makechrootpkg builds as uid 1000 with this home inside the chroot.
build_home=/build

[[ -f "${root}/arch/${pkg}/PKGBUILD" ]] || { echo "build-arch: missing arch/${pkg}/PKGBUILD" >&2; exit 1; }
if ((EUID != 0)); then
  echo "build-arch: must run as root (systemd-nspawn clean chroot)" >&2
  exit 1
fi
for tool in mkarchroot makechrootpkg arch-nspawn; do
  command -v "$tool" >/dev/null || { echo "build-arch: ${tool} not found (install devtools)" >&2; exit 1; }
done

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "${work}/src" "${work}/pkgs" "${work}/logs"
cp -a "${root}/arch/${pkg}/." "${work}/src/"

# Refuse to build until placeholder checksums are replaced with real sha256
# digests computed from the pinned upstream source.
if grep -Eq 'TODO-compute' "${work}/src/PKGBUILD"; then
  echo "build-arch: ${pkg} has placeholder sha256sums; compute checksums from the pinned source first" >&2
  exit 1
fi

# systemd-nspawn reads the host machine ID, which container images leave
# missing or empty.
if ! grep -Eqx '[0-9a-f]{32}' /etc/machine-id 2>/dev/null; then
  { tr -d '-' < /proc/sys/kernel/random/uuid > /etc/machine-id; } 2>/dev/null \
    || { umount /etc/machine-id 2>/dev/null; tr -d '-' < /proc/sys/kernel/random/uuid > /etc/machine-id; }
fi

# Wrap systemd-nspawn for use inside a container:
# - arch-nspawn passes --slice, which needs a systemd manager on the system
#   bus. A container has none, so drop it and keep the current unit.
# - arch-nspawn rewrites the chroot mirrorlist assuming Arch's
#   <mirror>/$repo/os/$arch layout. Arch Linux ARM mirrors use
#   <mirror>/$arch/$repo, so every repo ends up pointing at extra and most
#   downloads 404. Copy the host's mirrorlists back in after that rewrite.
#   The chroot uses the host pacman.conf, so these are the mirrors it expects.
if [[ ! -x /usr/local/bin/systemd-nspawn ]]; then
  cat > /usr/local/bin/systemd-nspawn <<'SHIM'
#!/bin/bash
args=()
for arg in "$@"; do
  case $arg in
    --slice=*) ;;
    --directory=*)
      dir="${arg#--directory=}"
      for list in /etc/pacman.d/*mirrorlist*; do
        [[ -f $list ]] && cp "$list" "${dir}${list}"
      done
      args+=("$arg")
      ;;
    *) args+=("$arg") ;;
  esac
done
exec /usr/bin/systemd-nspawn --keep-unit "${args[@]}"
SHIM
  chmod 755 /usr/local/bin/systemd-nspawn
fi

# Clean root chroot with base-devel only. It is created once per job and
# reused; every build runs in a fresh copy of it (makechrootpkg -c), so nothing
# leaks between packages. The host's pacman.conf and makepkg.conf are reused so
# the same mirrors and architecture apply to x86_64 and aarch64.
#
# Exception: on x86_64 the [multilib] repository is force-enabled. The
# archlinux container image ships it commented out, so lib32-* dependencies
# (lib32-vkbasalt) fail --syncdeps with target-not-found even though the
# packages exist in multilib. aarch64 has no multilib repo; leave it alone.
pacman_conf="${work}/pacman.conf"
cp /etc/pacman.conf "$pacman_conf"
if [[ $(uname -m) == x86_64 ]] && ! grep -Eq '^\[multilib\]' "$pacman_conf"; then
  # Uncomment the stock commented-out section if present, else append one.
  sed -i -e 's/^#\[multilib\]/[multilib]/' "$pacman_conf"
  if grep -Eq '^\[multilib\]' "$pacman_conf"; then
    sed -i -e '/^\[multilib\]/{n;s|^#\(Include = /etc/pacman.d/mirrorlist\)|\1|}' "$pacman_conf"
  else
    printf '\n[multilib]\nInclude = /etc/pacman.d/mirrorlist\n' >> "$pacman_conf"
  fi
fi
# Mirror speed and failover. The stock archlinux image mirrorlist puts
# fastly.mirror.pkgbuild.com first, and a slow Fastly edge then serialises
# every chroot download (base-devel pacstrap, --syncdeps, namcap) behind it:
# pacman only moves to the next Server when a download actually fails, not
# when it is merely slow, unless the low-speed timeout fires. So on x86_64
# pin a short ordered list with geo (nearest pkgbuild mirror) and rackspace
# ahead of fastly, which stays as last-resort fallback. The nspawn shim
# above copies this host mirrorlist into every chroot, and pacstrap reads
# it on the host, so host and chroot agree. aarch64 keeps the Arch Linux
# ARM mirrorlist untouched (different $arch/$repo layout, see shim note).
if [[ $(uname -m) == x86_64 ]]; then
  cat > /etc/pacman.d/mirrorlist <<'EOF'
Server = https://geo.mirror.pkgbuild.com/$repo/os/$arch
Server = https://mirror.rackspace.com/archlinux/$repo/os/$arch
Server = https://fastly.mirror.pkgbuild.com/$repo/os/$arch
EOF
fi
# ParallelDownloads for the many-package syncdeps transactions, and make
# sure DisableDownloadTimeout is NOT set: pacman's low-speed timeout is
# what abandons a crawling mirror and retries the file on the next Server
# in the list. (No XferCommand retry wrapper: it would disable parallel
# downloads, and mirror failover already retries per file.)
sed -i -e '/^DisableDownloadTimeout/d' \
  -e 's/^#\?ParallelDownloads.*/ParallelDownloads = 10/' "$pacman_conf"
grep -Eq '^ParallelDownloads' "$pacman_conf" \
  || sed -i '/^\[options\]/a ParallelDownloads = 10' "$pacman_conf"
mkdir -p "$pacman_cache" "${tool_cache}/cargo" "${tool_cache}/go"
if [[ ! -d "${chroot}/root" ]]; then
  # pacstrap copies the host keyring into the chroot, and keyring install
  # hooks there need a local signing key. Some images (the aarch64 one) ship
  # the keyring without one.
  if [[ -z $(pacman-key --list-secret-keys 2>/dev/null) ]]; then
    pacman-key --init
    pacman-key --populate
  fi
  # Every architecture publishes zstd packages; the Arch Linux ARM default
  # PKGEXT is .pkg.tar.xz.
  makepkg_conf="${work}/makepkg.conf"
  cp /etc/makepkg.conf "$makepkg_conf"
  printf '%s\n' "PKGEXT='.pkg.tar.zst'" >> "$makepkg_conf"
  mkdir -p "$chroot"
  # pacstrap of base-devel is the biggest single download in the job; a
  # transient mirror failure here should retry (next attempt re-syncs and
  # fails over down the mirrorlist) instead of failing the whole matrix job.
  attempt=1
  until mkarchroot -C "$pacman_conf" -M "$makepkg_conf" -c "$pacman_cache" "${chroot}/root" base-devel; do
    if ((attempt >= 3)); then
      echo "build-arch: mkarchroot failed after ${attempt} attempts" >&2
      exit 1
    fi
    attempt=$((attempt + 1))
    echo "build-arch: mkarchroot failed, retrying (attempt ${attempt}/3)" >&2
    rm -rf "${chroot}/root"
    sleep $((attempt * 10))
  done
fi
# A reused root chroot may predate the multilib fix; syncdeps runs pacman
# inside the copy with the copy's /etc/pacman.conf, so keep root's current.
# Same for the mirrorlist, so a cached/reused root does not keep a stale
# fastly-first list.
cp "$pacman_conf" "${chroot}/root/etc/pacman.conf"
if [[ -f /etc/pacman.d/mirrorlist && -d "${chroot}/root/etc/pacman.d" ]]; then
  cp /etc/pacman.d/mirrorlist "${chroot}/root/etc/pacman.d/mirrorlist"
fi
chown -R 1000:1000 "${tool_cache}/cargo" "${tool_cache}/go"

# makechrootpkg runs as root here (no sudo), so it needs a named unprivileged
# user to own the build files; it maps that user to the chroot's build user.
id builder >/dev/null 2>&1 || useradd -m -s /bin/bash builder
chown -R builder: "${work}"

shopt -s nullglob
chroot_args=(-r "$chroot" -U builder
  -d "${tool_cache}/cargo:${build_home}/.cargo"
  -d "${tool_cache}/go:${build_home}/go")
copy="${chroot}/copy"
rm -rf "$copy"
if ((${#local_deps[@]})); then
  # Fresh working copy with the locally built intra-repo dependencies
  # preinstalled. They go in with --overwrite, as before the chroot move:
  # fristad-settings currently replaces /etc files owned by filesystem and pam
  # (nsswitch.conf, security/faillock.conf), which a plain install rejects.
  cp -a --reflink=auto "${chroot}/root" "$copy"
  dep_names=()
  for dep in "${local_deps[@]}"; do
    dep_pkgs=("$out"/"${dep}"-[0-9]*.pkg.tar.zst)
    if ((${#dep_pkgs[@]} == 0)) && [[ -n ${GEMS_LOCAL_DEP_DIR:-} ]]; then
      dep_pkgs=("${GEMS_LOCAL_DEP_DIR}"/"${dep}"-[0-9]*.pkg.tar.zst)
    fi
    ((${#dep_pkgs[@]})) || { echo "build-arch: missing local dependency ${dep} in ${out}" >&2; exit 1; }
    cp "${dep_pkgs[@]}" "${copy}/root/"
    for dep_pkg in "${dep_pkgs[@]}"; do
      dep_names+=("/root/${dep_pkg##*/}")
    done
  done
  arch-nspawn -C "$pacman_conf" -c "$pacman_cache" "$copy" pacman -U --noconfirm --overwrite '*' -- "${dep_names[@]}"
  rm -f "${copy}"/root/*.pkg.tar.zst
else
  # Fresh working copy of the clean root for every build.
  chroot_args+=(-c)
fi

# Upstream PGP checks are skipped (keyserver-dependent); sha256sums
# verification stays on, and the checksum pins in each PKGBUILD are the trust
# anchor. Tests are skipped as before.
if ! (
  cd "${work}/src"
  PKGDEST="${work}/pkgs" LOGDEST="${work}/logs" \
    makechrootpkg "${chroot_args[@]}" -- \
    --syncdeps --noconfirm --noprogressbar --log --skippgpcheck --nocheck
); then
  # Job logs need sign-in; surface the tail as annotations (same rationale
  # as namcap-check.sh) so a failure is diagnosable from the check page.
  if [[ ${GITHUB_ACTIONS:-} == "true" ]]; then
    for log in "${work}"/logs/*.log; do
      [[ -f $log ]] || continue
      while IFS= read -r line; do
        echo "::error title=build-arch ${pkg}::${line//%/%25}"
      done < <(tail -n 30 "$log")
    done
  fi
  echo "build-arch: ${pkg} build failed" >&2
  exit 1
fi

built=("${work}"/pkgs/*.pkg.tar.zst)
((${#built[@]})) || { echo "build-arch: ${pkg} produced no packages" >&2; exit 1; }

# namcap gate. It runs inside the build chroot copy that makechrootpkg leaves
# at ${chroot}/copy, so dependency analysis sees the package's real
# dependencies. Split -debug packages are not published and are not checked.
check_dir="${copy}/gems-namcap"
rm -rf "$check_dir"
mkdir -p "$check_dir"
cp "${work}/src/PKGBUILD" "$check_dir/"
for file in "${built[@]}"; do
  [[ "$file" == *-debug-* ]] || cp "$file" "$check_dir/"
done
# No '|| true': namcap exits 0 even when it reports findings, so a nonzero
# status is a real failure (install error, crash, unreadable package) and
# must fail the gate instead of leaving an empty/partial findings file that
# namcap-check.sh would wave through.
arch-nspawn -C "$pacman_conf" -M /etc/makepkg.conf -c "$pacman_cache" "$copy" \
  bash -c 'ok=0; for i in 1 2 3; do if pacman -Syu --noconfirm --needed namcap >/dev/null; then ok=1; break; fi; sleep 10; done; ((ok)) && cd /gems-namcap && namcap -m PKGBUILD *.pkg.tar.zst > findings.txt 2>&1'
bash "${root}/ci/namcap-check.sh" "${check_dir}/findings.txt"

cp "${built[@]}" "$out"/
