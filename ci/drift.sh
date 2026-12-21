#!/usr/bin/env bash
# Compare the vendored voxtype packaging with its pinned release tag and dev
# branch. Never fails on drift: it creates or updates one GitHub issue instead.
set -euo pipefail

source "$(dirname "$0")/config.sh"
source "$(dirname "$0")/lib.sh"

gems_require git gh jq mktemp

package=voxtype
version="$(gems_package_version "$package")"
repo="$(gems_package_repo "$package")"
vendored="${GEMS_ROOT}/packages/${package}/debian"
title='[drift] voxtype Debian packaging'

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

git clone --quiet --depth 1 --branch "$version" "https://github.com/${repo}.git" "$tmp/tag"
git clone --quiet --depth 1 --branch dev "https://github.com/${repo}.git" "$tmp/dev"

tag_status=0
dev_status=0
diff -ru "$tmp/tag/packaging/debian" "$vendored" >"$tmp/tag.diff" || tag_status=$?
diff -ru "$tmp/dev/packaging/debian" "$vendored" >"$tmp/dev.diff" || dev_status=$?

if ((tag_status == 0 && dev_status == 0)); then
  echo "drift: voxtype packaging matches ${version} and dev"
  exit 0
fi

{
  echo "Vendored copy: \`packages/voxtype/debian/\`"
  echo "Pinned tag: \`${version}\`"
  echo "Upstream paths: \`packaging/debian/\` on \`${version}\` and \`dev\`"
  echo
  echo "This issue is informational. CI does not fail on packaging drift."
  echo
  if ((tag_status != 0)); then
    echo "<details><summary>Diff against pinned tag ${version}</summary>"
    echo
    echo '```diff'
    head -n 250 "$tmp/tag.diff"
    echo '```'
    echo
    echo '</details>'
  fi
  if ((dev_status != 0)); then
    echo "<details><summary>Diff against upstream dev</summary>"
    echo
    echo '```diff'
    head -n 250 "$tmp/dev.diff"
    echo '```'
    echo
    echo '</details>'
  fi
} >"$tmp/body.md"

gh label create drift --color b60205 \
  --description 'Upstream packaging drift detected by Gems CI' >/dev/null 2>&1 || true

number="$(gh issue list --state open --search "in:title \"${title}\"" \
  --json number --jq '.[0].number // empty')"

if [[ -n "$number" ]]; then
  gh issue edit "$number" --body-file "$tmp/body.md" >/dev/null
  echo "drift: updated issue #${number}"
else
  url="$(gh issue create --title "$title" --body-file "$tmp/body.md" --label drift)"
  echo "drift: created issue ${url}"
fi
