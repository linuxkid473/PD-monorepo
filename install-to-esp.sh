#!/bin/sh
# Put the PureDarwin M2 Pro test image where Asahi's stage 1 loads its stage 2 (m1n1/boot.bin).
# Your Fedora Asahi install's own stage 2 is kept (m1n1/boot.bin.fedora on the ESP, and in
# esp-backup/ next to this script). Undo with restore-esp.sh.
set -e
D="$(cd "$(dirname "$0")" && pwd)"
IMG="$D/m1n1-xnu-t6020.bin"; ORIG="$D/esp-backup/boot.bin.original"
IMG_SHA=4bed8393071ca874bc53ba57a09b1bb6054bcc5611fd022262f3a5ad210b7d5d
ORIG_SHA=b7ec9058f34da7e7cb9b7e8fac65153f2400c26e294efdd1610574d821be7f19
sha() { shasum -a 256 "$1" | cut -d' ' -f1; }
[ "$(sha "$IMG")" = "$IMG_SHA" ] || { echo "image checksum differs"; exit 1; }
[ "$(sha "$ORIG")" = "$ORIG_SHA" ] || { echo "backup checksum differs"; exit 1; }
diskutil info disk0s4 | grep -q "Volume Name: *EFI - FEDOR" || { echo "disk0s4 is not the Fedora ESP"; exit 1; }
diskutil info disk0s4 | grep -q "Mounted: *Yes" || sudo diskutil mount disk0s4 >/dev/null
M="/Volumes/EFI - FEDOR"
CUR="$(sha "$M/m1n1/boot.bin")"
[ "$CUR" = "$ORIG_SHA" ] || [ "$CUR" = "$IMG_SHA" ] || { echo "boot.bin on the ESP is neither the original nor the test image; stopping"; exit 1; }
[ -f "$M/m1n1/boot.bin.fedora" ] || cp -p "$ORIG" "$M/m1n1/boot.bin.fedora"
cp "$IMG" "$M/m1n1/boot.bin.new"
sync
mv -f "$M/m1n1/boot.bin.new" "$M/m1n1/boot.bin"
sync
[ "$(sha "$M/m1n1/boot.bin")" = "$IMG_SHA" ] || { echo "copy failed"; exit 1; }
diskutil unmount "$M" >/dev/null
echo "Installed. Restart; if it hangs, hold the power button to reach the boot picker and choose Macintosh HD."
