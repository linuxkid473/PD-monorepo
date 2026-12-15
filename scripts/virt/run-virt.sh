#!/bin/sh
# PureDarwin arm64 + COSMIC on QEMU's virt machine under HVF.
#   QEMU           qemu-system-aarch64 to use (default: the one on PATH; macOS 27 needs the hvf patch, see docs/ARM64.md)
#   RUN_DIR        where pd-cosmic.img and the sockets live (default: the current directory)
#   GUEST_W/H      virtio-gpu size, default 1512x982; DISPLAY_MODE the -display argument, default cocoa,full-screen=on,zoom-to-fit=on
#   serial console : unix socket cosmic.serial.sock  (see cosmic-serial.py)
#   QMP            : unix socket cosmic.qmp.sock     (screendump, quit)
#   disk           : pd-cosmic.img, snapshot mode so the image is never modified (IMG_WRITE=1 to persist)
cd "${RUN_DIR:-$PWD}" || exit 1
IMG="${IMG:-pd-cosmic.img}"
SNAP=on
[ "${IMG_WRITE:-0}" = 1 ] && SNAP=off
rm -f cosmic.serial.sock cosmic.qmp.sock
cp /opt/homebrew/share/qemu/edk2-arm-vars.fd vars-cosmic.fd && chmod u+w vars-cosmic.fd
exec "${QEMU:-qemu-system-aarch64}" \
  -machine virt,gic-version=3 -accel hvf -cpu host -smp 4 -m 3G \
  -drive if=pflash,format=raw,unit=0,readonly=on,file=/opt/homebrew/share/qemu/edk2-aarch64-code.fd \
  -drive if=pflash,format=raw,unit=1,file=vars-cosmic.fd \
  -drive if=none,id=system,file="$IMG",format=raw,snapshot=$SNAP \
  -device virtio-blk-pci,drive=system,bootindex=1 \
  -device virtio-net-pci,netdev=net0 -netdev user,id=net0,hostfwd=tcp::${SSH_PORT:-2230}-:22 \
  -device qemu-xhci,id=xhci -device usb-kbd,bus=xhci.0 -device usb-mouse,bus=xhci.0 \
  -device virtio-gpu-pci,xres=${GUEST_W:-1512},yres=${GUEST_H:-982} -display "${DISPLAY_MODE:-cocoa,full-screen=on,zoom-to-fit=on}" \
  -chardev socket,id=ser0,path=cosmic.serial.sock,server=on,wait=off,logfile=cosmic.serial.log,logappend=off \
  -serial chardev:ser0 \
  -qmp unix:cosmic.qmp.sock,server=on,wait=off \
  -no-reboot "$@"
