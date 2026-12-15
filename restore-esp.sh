#!/bin/sh
# Put Fedora Asahi's original m1n1 stage 2 back.
set -e
D="$(cd "$(dirname "$0")" && pwd)"
ORIG="$D/esp-backup/boot.bin.original"
ORIG_SHA=b7ec9058f34da7e7cb9b7e8fac65153f2400c26e294efdd1610574d821be7f19
sha() { shasum -a 256 "$1" | cut -d' ' -f1; }
[ "$(sha "$ORIG")" = "$ORIG_SHA" ] || { echo "backup checksum differs"; exit 1; }
diskutil info disk0s4 | grep -q "Volume Name: *EFI - FEDOR" || { echo "disk0s4 is not the Fedora ESP"; exit 1; }
diskutil info disk0s4 | grep -q "Mounted: *Yes" || sudo diskutil mount disk0s4 >/dev/null
M="/Volumes/EFI - FEDOR"
cp "$ORIG" "$M/m1n1/boot.bin.new"
sync
mv -f "$M/m1n1/boot.bin.new" "$M/m1n1/boot.bin"
sync
[ "$(sha "$M/m1n1/boot.bin")" = "$ORIG_SHA" ] || { echo "restore failed"; exit 1; }
rm -f "$M/m1n1/boot.bin.fedora"
diskutil unmount "$M" >/dev/null
echo "Restored Fedora's original boot.bin."
