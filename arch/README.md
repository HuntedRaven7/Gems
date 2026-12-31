# Arch Linux packaging — REMOVED

Gems is **APT-only** (Debian/Ubuntu). The Arch/pacman repository is removed:
Arch packages move to the Fristad GHCR layer, where the bootc image build
consumes them directly instead of a published pacman repo.

What this change does:

- `ci/config.sh` no longer defines any Arch package set, `sources.env` no
  longer pins Arch-only packages (fristad/paru/chunkah/AUR set), and
  Renovate no longer manages `PKGBUILD` versions.
- `ci/build-arch.sh`, `ci/publish-arch.sh`, `ci/namcap-check.sh`, and
  `ci/bump-fristad.sh` are stubs that fail loudly; `ci/validate.sh` and
  `ci/selftest.sh` guard against Arch build/publish creeping back.
- The APT-only CI workflow is staged in `.github/workflows-pending/ci.yml`
  (snapshot pushes have no workflows permission). **Move it to
  `.github/workflows/ci.yml` on the PR branch before merging**, or the live
  Arch jobs will call the stubs and block the publish gate.
- The next publish from `main` regenerates only the APT tree, so
  `https://edward.tarxz.zip/gems/arch/...` disappears from the published
  site. Merge only once Fristad no longer consumes the pacman channels.

The remaining `arch/<name>/` PKGBUILDs are inert (nothing builds, pins, or
publishes them) and are left untouched so the Fristad side can copy what it
needs. Snapshot pushes cannot delete files, so Edward/agent must delete:

```text
arch/                                    (whole tree, incl. this README)
ci/build-arch.sh
ci/publish-arch.sh
ci/namcap-check.sh
ci/namcap-allowlist.txt
ci/bump-fristad.sh
.github/workflows/promote.yml            (or move the workflows-pending stub over it)
.github/workflows/publish-fristad.yml    (or move the workflows-pending stub over it)
.github/workflows-pending/               (after moving ci.yml into place)
```
