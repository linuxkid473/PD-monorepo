#!/bin/bash
# restage-cosmic.sh: rebuild run/pd-cosmic.img from the pristine Argon image plus the current
# pd-cosmic out-arm64 bundle in the puredarwin-build OrbStack VM. QEMU must not be running on the image.
#   COSMIC_AUTOSTART_CMD  what the session launches once the compositor is up (default cosmic-term)
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
VM=puredarwin-build
if pgrep -f "[q]emu-system-aarch64.*pd-cosmic.img" >/dev/null; then
    echo "QEMU is running on pd-cosmic.img, quit it first (cosmic-serial.py quit)" >&2; exit 1
fi
orb -m "$VM" bash -lc "
set -e
[ -f ~/pd-argon-pristine.img ] || cp '$HERE/pd-argon-full.img' ~/pd-argon-pristine.img
cp -f ~/pd-argon-pristine.img ~/pd-cosmic-test.img
cd ~/pd-cosmic
COSMIC_AUTOSTART_CMD='${COSMIC_AUTOSTART_CMD:-cosmic-term}' ./scripts/stage-image.sh out-arm64 ~/pd-cosmic-test.img
cp -f ~/pd-cosmic-test.img '$HERE/pd-cosmic.img'
"
echo "run/pd-cosmic.img ready"
