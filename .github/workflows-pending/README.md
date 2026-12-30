# Staged workflow updates (Gems#37)

The Muse GitHub app lacks workflows permission, so these updated copies of
`.github/workflows/ci.yml` and `.github/workflows/publish-fristad.yml` are
staged here. Move them over the files in `.github/workflows/` and delete
this directory before merging, or none of the following takes effect:

- `ci.yml`: lib32-vkbasalt builds vkbasalt locally first (until then its
  matrix job fails syncdeps: `vkbasalt` is in no configured repository).
  Intra-repo dependencies (fristad-keyring/settings, vkbasalt) build into
  `arch-deps/`, so cached/uploaded artifacts contain only their own
  package instead of a duplicate dependency build racing the sibling
  job's artifact in the publish merge. The racy `continue-on-error`
  download of the fristad-settings artifact is gone. Arch cache keys hash
  the whole `arch/<pkg>/` directory, the intra-repo dependency inputs,
  `ci/config.sh` and `sources.env` (previously only the PKGBUILD, so an
  `.install`/patch/config change reused a stale cached package).
- `publish-fristad.yml`: the P0 fix — download all `arch-*` artifacts
  (previously only fristad+paru, which is why bootc/bootupd/uupd/voxtype
  never reached the databases), delete `*-debug-*`, seed from the
  previously published channels. It now also shares the `gems-publish`
  concurrency group, only runs from `main`, requires `USER_SITE_TOKEN`,
  and verifies a supplied `run_id` is a successful CI run on `main`
  before publishing its artifacts to stable+testing.

`ci/validate.sh` fails if a staged copy ever becomes identical to the live
workflow, so this directory cannot silently go stale after the move.
