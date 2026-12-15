#!/bin/sh
# PureDarwin + Argon desktop under HVF with the patched QEMU. Display = virtio-gpu (IOVirtIOGPU, 1440x900) in the window;
# serial console in this terminal (Ctrl-A X quits). Disk is snapshot mode: the image is never modified.
cd "$(dirname "$0")" || exit 1
cp /opt/homebrew/share/qemu/edk2-arm-vars.fd vars-argon.fd && chmod u+w vars-argon.fd
exec /Users/vihaannathan/qemu-hvf-build/build/qemu-system-aarch64 \
  -machine virt,gic-version=3 -accel hvf -cpu host -smp 4 -m 3G \
  -drive if=pflash,format=raw,unit=0,readonly=on,file=/opt/homebrew/share/qemu/edk2-aarch64-code.fd \
  -drive if=pflash,format=raw,unit=1,file=vars-argon.fd \
  -drive if=none,id=system,file=pd-argon-full.img,format=raw,snapshot=on \
  -device virtio-blk-pci,drive=system,bootindex=1 \
  -device virtio-net-pci,netdev=net0 -netdev user,id=net0,hostfwd=tcp::2225-:22 \
  -device qemu-xhci,id=xhci -device usb-kbd,bus=xhci.0 -device usb-mouse,bus=xhci.0 \
  -device virtio-gpu-pci,xres=1440,yres=900 -display cocoa,zoom-to-fit=on -serial mon:stdio -no-reboot "$@"
