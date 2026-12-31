#!/usr/bin/env bash
# Push generated Pages artifacts to a dedicated branch of the user site repo.
# The user site workflow copies that branch into public/gems before building.
set -euo pipefail

artifact_dir="${1:?usage: publish-user-site.sh ARTIFACTS_DIR}"
repo="${USER_SITE_REPO:-HuntedRaven7/huntedraven7.github.io}"
branch="${USER_SITE_BRANCH:-gems-artifacts}"
token="${USER_SITE_TOKEN:-}"
remote="${USER_SITE_URL:-https://x-access-token:${token}@github.com/${repo}.git}"
# Attribute artifact commits to the repository owner's GitHub account.
git_user_name="${GEMS_GIT_USER_NAME:-Edward}"
git_user_email="${GEMS_GIT_USER_EMAIL:-128195750+HuntedRaven7@users.noreply.github.com}"

[[ -d "$artifact_dir" ]] || { echo "publish-user-site: no directory $artifact_dir" >&2; exit 1; }

# Preflight the GitHub limits this tree is pushed under, so an oversized
# package fails here with its name and size instead of as a rejected push
# after every channel was regenerated (homebrew at 154 MB did exactly
# that: the whole publish, APT and Arch, was lost to one file).
#   >100 MiB  hard per-file limit, push is declined
#   >50 MiB   GitHub's recommended maximum, warning only
# The tree total also matters: it is copied into the Pages site, whose
# published size limit is 1 GB, and stable/testing/alias plus per-suite
# pools duplicate most packages.
limit_hard=$((100 * 1024 * 1024))
limit_warn=$((50 * 1024 * 1024))
oversized=0
total_bytes=0
while IFS= read -r -d '' entry; do
  size="${entry%% *}"
  file="${entry#* }"
  total_bytes=$((total_bytes + size))
  if ((size > limit_hard)); then
    echo "publish-user-site: $file is $((size / 1024 / 1024)) MiB, over GitHub's 100 MiB per-file limit; shrink, split or host it outside the artifacts branch" >&2
    oversized=1
  elif ((size > limit_warn)); then
    echo "publish-user-site: warning: $file is $((size / 1024 / 1024)) MiB, over GitHub's 50 MiB recommended file size" >&2
  fi
done < <(find -L "$artifact_dir" -type f -printf '%s %p\0')
echo "publish-user-site: artifact tree is $((total_bytes / 1024 / 1024)) MiB dereferenced (Pages published-size limit is 1 GB; upload-pages-artifact dereferences symlinks, so alias links do not shrink the published site)"
if ((total_bytes > 900 * 1024 * 1024)); then
  echo "publish-user-site: warning: artifact tree is approaching the 1 GB Pages limit; channel/pool duplication or large packages need trimming" >&2
fi
((oversized == 0)) || exit 1
# Offline check of the preflight above (ci/selftest.sh).
if [[ "${GEMS_PUBLISH_DRY_RUN:-}" == 1 ]]; then
  echo "publish-user-site: dry run, preflight only"
  exit 0
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

if ! git clone --quiet --depth 1 --branch "$branch" "$remote" "$tmp/site" 2>/dev/null; then
  git clone --quiet --depth 1 "$remote" "$tmp/site"
  git -C "$tmp/site" checkout --quiet --orphan "$branch"
  if git -C "$tmp/site" rev-parse --verify HEAD >/dev/null 2>&1; then
    git -C "$tmp/site" rm -rf -q .
  fi
fi

find "$tmp/site" -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} +
cp -a "$artifact_dir"/. "$tmp/site"/

git -C "$tmp/site" add -A
if git -C "$tmp/site" diff --cached --quiet; then
  echo "publish-user-site: no changes"
  exit 0
fi

git -C "$tmp/site" \
  -c user.name="$git_user_name" \
  -c user.email="$git_user_email" \
  commit -q -m "Update Gems APT artifacts"
git -C "$tmp/site" push --force --quiet origin "HEAD:${branch}"
echo "publish-user-site: pushed artifacts to ${repo}:${branch}"

# Pushes made with an Actions token do not reliably trigger workflows in the
# receiving repository, so dispatch the site's deploy workflow explicitly.
curl -fsSL -X POST \
  -H "Authorization: Bearer ${token}" \
  -H "Accept: application/vnd.github+json" \
  -H "X-GitHub-Api-Version: 2022-11-28" \
  "https://api.github.com/repos/${repo}/dispatches" \
  -d '{"event_type":"gems-artifacts-updated"}'
echo "publish-user-site: dispatched gems-artifacts-updated in ${repo}"
