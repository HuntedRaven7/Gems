#!/usr/bin/env bash
# Move the Fristad core packages (fristad, fristad-settings, fristad-keyring)
# to a new CalVer release.
#
# Versions are CalVer: YYYY.MM for the monthly release, YYYY.MM.N for security
# fast-lane releases within a month (N starts at 1). The matching Fristad tag
# vVERSION must already exist upstream. The script then, in one step:
#   - sets FRISTAD_VERSION in sources.env,
#   - sets pkgver in the three PKGBUILDs and resets pkgrel to 1,
#   - replaces the tag-tarball sha256 in each PKGBUILD with the real digest of
#     https://github.com/HuntedRaven7/Fristad/archive/refs/tags/vVERSION.tar.gz.
# It never commits or publishes; review the diff and open a PR. Testing picks
# the packages up on merge; stable only changes through the promotion workflow
# (.github/workflows/promote.yml).
#
# usage:
#   bump-fristad.sh [--fast-lane] [--date YYYY-MM-DD]   next version for today (UTC)
#   bump-fristad.sh VERSION                              explicit CalVer version
#   bump-fristad.sh --print-next [--fast-lane] [--date D] [--current V]
#                                                        print the next version only
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
packages=(fristad fristad-settings fristad-keyring)
calver_re='^[0-9]{4}\.(0[1-9]|1[0-2])(\.[1-9][0-9]*)?$'

fast_lane=0
print_next=0
date_override=""
current_override=""
explicit=""
while (($#)); do
  case "$1" in
    --fast-lane) fast_lane=1 ;;
    --print-next) print_next=1 ;;
    --date) date_override="${2:?--date needs YYYY-MM-DD}"; shift ;;
    --current) current_override="${2:?--current needs a version}"; shift ;;
    -h|--help) sed -n '2,/^set -e/p' "${BASH_SOURCE[0]}" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
    -*) echo "bump-fristad: unknown option $1" >&2; exit 2 ;;
    *) explicit="${1#v}" ;;
  esac
  shift
done

current="${current_override:-$(sed -n 's/^FRISTAD_VERSION=v\{0,1\}\([^[:space:]#]*\).*/\1/p' "${root}/sources.env")}"
[[ -n $current ]] || { echo "bump-fristad: no FRISTAD_VERSION in sources.env" >&2; exit 1; }

# newer A B: true when version A sorts after B.
newer() { [[ $1 != "$2" && $(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -n1) == "$1" ]]; }

next_version() {
  local month n
  month="$(date -u -d "${date_override:-now}" +%Y.%m)" || exit 1
  if ((fast_lane)); then
    if [[ $current == "$month" ]]; then
      n=1
    elif [[ $current =~ ^${month//./\\.}\.([0-9]+)$ ]]; then
      n=$((BASH_REMATCH[1] + 1))
    else
      n=1
    fi
    printf '%s.%s\n' "$month" "$n"
  else
    if [[ $current == "$month" || $current == "$month".* ]]; then
      echo "bump-fristad: ${month} is already released (${current}); use --fast-lane for another release this month" >&2
      exit 1
    fi
    printf '%s\n' "$month"
  fi
}

if [[ -n $explicit ]]; then
  new="$explicit"
else
  new="$(next_version)"
fi

if ((print_next)); then
  printf '%s\n' "$new"
  exit 0
fi

[[ $new =~ $calver_re ]] || { echo "bump-fristad: '${new}' is not CalVer (YYYY.MM or YYYY.MM.N)" >&2; exit 1; }
newer "$new" "$current" || { echo "bump-fristad: ${new} is not newer than ${current}" >&2; exit 1; }

# GEMS_FRISTAD_ARCHIVE_URL lets the offline selftest point at a local file.
url="${GEMS_FRISTAD_ARCHIVE_URL:-https://github.com/HuntedRaven7/Fristad/archive/refs/tags/v${new}.tar.gz}"
tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
if ! curl -fsSL --retry 3 --retry-delay 2 -o "$tmp" "$url"; then
  echo "bump-fristad: cannot download ${url}; tag v${new} must exist in HuntedRaven7/Fristad first" >&2
  exit 1
fi
sha="$(sha256sum "$tmp" | cut -d' ' -f1)"

sed -i "s/^FRISTAD_VERSION=[^[:space:]#]*/FRISTAD_VERSION=v${new}/" "${root}/sources.env"
for pkg in "${packages[@]}"; do
  pkgbuild="${root}/arch/${pkg}/PKGBUILD"
  old_sha="$(sed -n "s/^sha256sums=('\([0-9a-f]\{64\}\)'.*/\1/p" "$pkgbuild")"
  [[ -n $old_sha ]] || { echo "bump-fristad: cannot find the tarball sha256sum in ${pkgbuild}" >&2; exit 1; }
  sed -i \
    -e "s/^pkgver=[^[:space:]#]*/pkgver=${new}/" \
    -e "s/^pkgrel=.*/pkgrel=1/" \
    -e "s/${old_sha}/${sha}/" \
    -e "s/v${current//./\\.}\b/v${new}/g" \
    "$pkgbuild"
done

echo "bump-fristad: ${current} -> ${new} (tarball sha256 ${sha})"
echo "Review 'git diff', then commit and open a PR."
