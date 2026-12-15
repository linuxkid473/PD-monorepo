#!/bin/bash
# PureDarwin (T8103 kernel collection) on darwin-vm's virtual M1 Mac mini (Macmini9,1).
# Root = PureDarwin's ext4 root partition as ramdisk md0. Quit with Ctrl-A X.
cd "$(dirname "$0")" || exit 1
F=firmware-m1
exec qemu-sptm/build/qemu-system-aarch64 -M darwin \
  -bootkc $F/bootkc -tc $F/ramdisk.tc -dtree $F/dtree-nostart -ramdisk $F/root-ext4.img \
  -args "-v debug=0x218 -nogzalloc_mode keepsyms=1 serial=3 no_interrupt_masked_debug=1 rd=md0" \
  -nographic -serial mon:stdio -m 2G "$@"
