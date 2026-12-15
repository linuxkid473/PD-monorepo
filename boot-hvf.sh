#!/bin/sh
# Boot the PureDarwin arm64 minimal image under HVF with the patched QEMU.
# Graphical console (ramfb, 800x600) in the window, serial console here (Ctrl-A X quits). RAM stays at 3G so the framebuffer lands below 4 GiB. Disk is snapshot: image never modified.
cd "$(dirname "$0")" || exit 1
cp /opt/homebrew/share/qemu/edk2-arm-vars.fd vars-hvf.fd && chmod u+w vars-hvf.fd
exec /Users/vihaannathan/qemu-hvf-build/build/qemu-system-aarch64 \
  -machine virt,gic-version=3 -accel hvf -cpu host -smp 4 -m 3G \
  -drive if=pflash,format=raw,unit=0,readonly=on,file=/opt/homebrew/share/qemu/edk2-aarch64-code.fd \
  -drive if=pflash,format=raw,unit=1,file=vars-hvf.fd \
  -drive if=none,id=system,file=pd-arm64.img,format=raw,snapshot=on \
  -device virtio-blk-pci,drive=system,bootindex=1 \
  -device virtio-net-pci,netdev=net0 -netdev user,id=net0,hostfwd=tcp::2224-:22 \
  -device qemu-xhci,id=xhci -device usb-kbd,bus=xhci.0 -device usb-mouse,bus=xhci.0 \
  -device ramfb -display cocoa -serial mon:stdio -no-reboot "$@"
