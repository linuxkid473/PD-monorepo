#!/bin/bash
# make-m1-root.sh BASE_ROOT DONOR_IMAGE BUNDLE OUT [SIZE_MB]
#
# Builds a ramdisk root for the M1 darwin-vm (qemu-sptm -M darwin) that can run COSMIC.
#   BASE_ROOT    the machine's bare ext4 root, e.g. darwin-vm/firmware-m1/root-ext4.img (minimal userland)
#   DONOR_IMAGE  a PureDarwin arm64 desktop disk image (GPT, ext4 root) that has Mesa, LLVM and the Wayland libraries
#   BUNDLE       a pd-cosmic arm64 build, out-arm64/
#   OUT          the image to write; BASE_ROOT is not modified
#   SIZE_MB      size of OUT, default 1536. The whole image is loaded into the guest's RAM.
#
# Linux, sudo and e2fsprogs (e2fsck, resize2fs) needed. Nothing the base root already has is overwritten.
set -euo pipefail

BASE="${1:?usage: make-m1-root.sh BASE_ROOT DONOR_IMAGE BUNDLE OUT [SIZE_MB]}"
DONOR="${2:?}"
BUNDLE="${3:?}"
OUT="${4:?}"
SIZE_MB="${5:-1536}"
HERE="$(cd "$(dirname "$0")" && pwd)"
MNT="${MNT:-/mnt/m1root-build}"
DMNT="${DMNT:-/mnt/m1root-donor}"

[ -d "$BUNDLE/bin" ] || { echo "no $BUNDLE/bin, build first" >&2; exit 1; }

echo "== growing a copy of the base root to ${SIZE_MB} MB"
cp -f "$BASE" "$OUT"
truncate -s "${SIZE_MB}M" "$OUT"
# the original filesystem is smaller than the file now; check it, then let it fill the file
e2fsck -fy "$OUT" >/dev/null || [ $? -le 1 ]
resize2fs "$OUT" >/dev/null

DL="$(sudo losetup -fP --show -r "$DONOR")"
cleanup() {
    sudo umount "$DMNT" 2>/dev/null || true
    sudo losetup -d "$DL" 2>/dev/null || true
}
trap cleanup EXIT
sleep 1
DPART=""
for p in "${DL}"p*; do
    [ -e "$p" ] || continue
    [ "$(sudo blkid -o value -s TYPE "$p" 2>/dev/null)" = "ext4" ] && DPART="$p"
done
[ -n "$DPART" ] || { echo "no ext4 partition in $DONOR" >&2; exit 1; }
sudo mkdir -p "$DMNT" "$MNT"
sudo mount -o ro "$DPART" "$DMNT"

L="$(sudo losetup -f --show "$OUT")"
trap 'sudo umount "$MNT" 2>/dev/null || true; sudo losetup -d "$L" 2>/dev/null || true; cleanup' EXIT
sudo mount "$L" "$MNT"

echo "== adding graphics, Wayland and font pieces from the donor (no clobber)"
copy_glob() {   # copy_glob DIR PATTERN...  relative to the donor root, symlinks kept
    local dir="$1"; shift
    sudo mkdir -p "$MNT/$dir"
    for pat in "$@"; do
        for f in "$DMNT/$dir"/$pat; do
            [ -e "$f" ] || [ -L "$f" ] || continue
            sudo cp -an "$f" "$MNT/$dir/"
        done
    done
}
# dlopen'd by cosmic-comp, smithay and wgpu, or pulled in by them. libvulkan_lvp is not needed.
copy_glob usr/lib 'libEGL*' 'libGL.*' 'libGL.1*' 'libGLESv2*' 'libgallium*' 'libLLVM*' 'libdrm.*' 'libdrm.2*' 'libwayland-*'
# CoreServices is linked by every Rust std binary on this target
if [ ! -e "$MNT/System/Library/Frameworks/CoreServices.framework" ]; then
    sudo mkdir -p "$MNT/System/Library/Frameworks"
    sudo cp -a "$DMNT/System/Library/Frameworks/CoreServices.framework" "$MNT/System/Library/Frameworks/"
fi
# xkb data for keymaps, fonts for text, terminfo for the terminal, drirc for mesa
for d in usr/share/X11 usr/share/fonts usr/share/xkeyboard-config-2 usr/share/drirc.d usr/share/terminfo usr/share/misc; do
    [ -d "$DMNT/$d" ] || continue
    sudo mkdir -p "$MNT/$d"
    sudo cp -an "$DMNT/$d/." "$MNT/$d/"
done

sudo umount "$MNT"
sudo losetup -d "$L"
sudo umount "$DMNT"
sudo losetup -d "$DL"
trap - EXIT

echo "== staging COSMIC"
"$HERE/stage-image.sh" "$BUNDLE" "$OUT"

echo "wrote $OUT ($(du -h "$OUT" | cut -f1) on disk, ${SIZE_MB} MB filesystem)"
