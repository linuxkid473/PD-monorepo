#!/bin/bash
# orbstack-restage.sh: rebuild pd-cosmic.img from the pristine Argon image plus the current
# pd-cosmic out-arm64 bundle in the puredarwin-build OrbStack VM. QEMU must not be running on the image.
#   COSMIC_AUTOSTART_CMD  what the session launches once the compositor is up (default cosmic-term)
set -euo pipefail
RUN_DIR="${RUN_DIR:-$PWD}"          # holds pd-argon-full.img and receives pd-cosmic.img
SCRIPTS="$(cd "$(dirname "$0")/.." && pwd)"
VM="${VM:-puredarwin-build}"    # the OrbStack machine with the nix build, pd-cosmic checked out in its home
if pgrep -f "[q]emu-system-aarch64.*pd-cosmic.img" >/dev/null; then
    echo "QEMU is running on pd-cosmic.img, quit it first (qemu-console.py quit)" >&2; exit 1
fi
orb -m "$VM" bash -lc "
set -e
[ -f ~/pd-argon-pristine.img ] || cp '$RUN_DIR/pd-argon-full.img' ~/pd-argon-pristine.img
cp -f ~/pd-argon-pristine.img ~/pd-cosmic-test.img
cd ~/pd-cosmic
COSMIC_AUTOSTART_CMD='${COSMIC_AUTOSTART_CMD:-cosmic-term}' ./scripts/stage-image.sh out-arm64 ~/pd-cosmic-test.img
cp -f ~/pd-cosmic-test.img '$RUN_DIR/pd-cosmic.img'
"
echo "$RUN_DIR/pd-cosmic.img ready"
