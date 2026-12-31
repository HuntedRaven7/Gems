#!/usr/bin/env bash
# Fail on any namcap finding (error or warning) that is not in
# ci/namcap-allowlist.txt. Input is the output of `namcap -m`, one finding per
# line as `<pkgname> <E|W|I>: <tag> [arguments]`; informational (I) findings and
# findings for split -debug packages are ignored.
#
# Allowlist entries may be limited to one build architecture with
# PACKAGE@ARCH; the architecture being checked comes from GEMS_NAMCAP_ARCH
# (default: uname -m).
#
# usage: namcap-check.sh FINDINGS_FILE [ALLOWLIST_FILE]
set -euo pipefail

if (($# < 1)); then
  echo "usage: namcap-check.sh FINDINGS_FILE [ALLOWLIST_FILE]" >&2
  exit 2
fi
findings_file="$1"
allowlist="${2:-$(dirname "${BASH_SOURCE[0]}")/namcap-allowlist.txt}"
[[ -f $findings_file ]] || { echo "namcap-check: no findings file $findings_file" >&2; exit 1; }
[[ -f $allowlist ]] || { echo "namcap-check: no allowlist $allowlist" >&2; exit 1; }

build_arch="${GEMS_NAMCAP_ARCH:-$(uname -m)}"
allow_pkg=()
allow_tag=()
allow_arg=()
while read -r pkg tag arg; do
  [[ -z ${pkg:-} || $pkg == "#"* ]] && continue
  [[ -n ${tag:-} ]] || { echo "namcap-check: malformed allowlist line for '$pkg'" >&2; exit 1; }
  if [[ $pkg == *@* ]]; then
    [[ ${pkg#*@} == "$build_arch" ]] || continue
    pkg="${pkg%@*}"
  fi
  allow_pkg+=("$pkg")
  allow_tag+=("$tag")
  allow_arg+=("${arg:-}")
done < "$allowlist"

is_allowed() {
  local pkg="$1" tag="$2" args="$3" i
  for i in "${!allow_pkg[@]}"; do
    [[ ${allow_pkg[i]} == "*" || ${allow_pkg[i]} == "$pkg" ]] || continue
    [[ ${allow_tag[i]} == "$tag" ]] || continue
    [[ -z ${allow_arg[i]} || $args == *"${allow_arg[i]}"* ]] || continue
    return 0
  done
  return 1
}

# "pkg W: tag args" or "PKGBUILD (pkg) W: tag args"
finding_re='^(PKGBUILD \()?([^ )]+)\)? ([EWI]): ([^ ]+) ?(.*)$'
blocked=0
allowed=0
while IFS= read -r line; do
  if [[ $line =~ $finding_re ]]; then
    pkg="${BASH_REMATCH[2]}"
    severity="${BASH_REMATCH[3]}"
    tag="${BASH_REMATCH[4]}"
    args="${BASH_REMATCH[5]}"
  else
    # Anything namcap (or the shell around it) printed that is not a
    # machine-readable finding is a tool error, not a pass. Empty lines
    # are the only exception.
    [[ -z $line ]] && continue
    echo "namcap-check: unrecognized namcap output: $line" >&2
    ((blocked += 1))
    continue
  fi
  [[ $severity == "I" || $pkg == *-debug ]] && continue
  if is_allowed "$pkg" "$tag" "$args"; then
    ((allowed += 1))
  else
    echo "namcap: $line" >&2
    # Surface findings as GitHub annotations so they are readable without
    # downloading job logs (which need sign-in).
    if [[ ${GITHUB_ACTIONS:-} == "true" ]]; then
      echo "::error title=namcap ${pkg}::${line//%/%25}"
    fi
    ((blocked += 1))
  fi
done < "$findings_file"

if ((blocked)); then
  echo "namcap-check: ${blocked} finding(s) not in ci/namcap-allowlist.txt (${allowed} allowed)" >&2
  exit 1
fi
echo "namcap-check: ok (${allowed} allowed finding(s))"
