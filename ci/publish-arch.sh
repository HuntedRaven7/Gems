#!/usr/bin/env bash
# REMOVED: Gems is APT-only. The Arch/pacman repository was removed and Arch
# packages move to the Fristad GHCR layer (see arch/README.md). This file is
# a stub because snapshot pushes cannot delete files; delete it (see the
# deletion list in arch/README.md). It fails loudly so any stale workflow
# still calling it cannot silently publish Arch packages again.
set -euo pipefail
echo "publish-arch.sh: removed; Gems is APT-only, Arch packages live in the Fristad GHCR layer" >&2
exit 1
