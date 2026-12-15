#!/bin/bash
# Boot PureDarwin on the M1 darwin-vm (qemu-sptm, -M darwin) with a scriptable console: a unix socket m1.sock (logged to m1.log)
# and QMP on m1.qmp.sock. Run it from the darwin-vm checkout, or set DARWIN_VM to it.
#   FB=1280x800          add the RAM framebuffer (scripts/m1/qemu-sptm-darwin-fb.patch); DISPLAY_MODE=cocoa to see it
#   ROOT=root-cosmic.img ramdisk under firmware-m1/ (default root-ext4.img); MEM=4G guest RAM
#   QEMU=...             qemu-sptm's qemu-system-aarch64 (default qemu-sptm/build/...)
cd "${DARWIN_VM:-$PWD}" || exit 1
F=firmware-m1
rm -f m1.sock m1.qmp.sock
exec ${QEMU:-qemu-sptm/build/qemu-system-aarch64} -M darwin${FB:+,fb=$FB} \
  -bootkc $F/bootkc -tc $F/ramdisk.tc -dtree $F/dtree-nostart -ramdisk $F/${ROOT:-root-ext4.img} \
  -args "-v debug=0x218 -nogzalloc_mode keepsyms=1 serial=3 no_interrupt_masked_debug=1 rd=md0" \
  -display ${DISPLAY_MODE:-none} -qmp unix:m1.qmp.sock,server=on,wait=off -chardev socket,id=s0,path=m1.sock,server=on,wait=off,logfile=m1.log,logappend=off -serial chardev:s0 \
  -m ${MEM:-2G} "$@"
