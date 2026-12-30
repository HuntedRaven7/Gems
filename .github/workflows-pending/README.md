# Staged workflow updates (Gems#37)

The Muse GitHub app lacks workflows permission, so these updated copies of
`.github/workflows/ci.yml` (lib32-vkbasalt local vkbasalt build) and
`.github/workflows/publish-fristad.yml` (publish all arch-* artifacts, the
P0 fix) are staged here. Move them over the files in `.github/workflows/`
and delete this directory before merging, or the P0 publish fix and the
lib32-vkbasalt build will not take effect.
