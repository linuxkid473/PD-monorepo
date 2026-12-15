# PureDarwin kernel on the M2 Pro via m1n1: first bare-metal test (milestone 1)

File: m1n1-xnu-t6020.bin  (15,133,412 bytes)
sha256 4bed8393071ca874bc53ba57a09b1bb6054bcc5611fd022262f3a5ad210b7d5d

NOT yet run on any real hardware. Expect it to stop somewhere. What you report back decides the next step.

## What it is
- m1n1 (omacom fork at 121fcbf, the commit SiliconForest pins) + SiliconForest's "stage" code
  (MIT), retargeted from M1 (T8103) to M2 Pro (T6020): chip check, core limits,
  ACTLR_EL12 choice for M2 cores, 8 s pause before the jump.
- PureDarwin DEBUG kernel collection built for the M2 Pro (xnu board T6000 = H13 cores with
  42-bit physical addresses, no SPTM), 40 MB, gzip'd inside the image.
- A 16 MB almost empty ext4 RAM root (rd=md0). There is no userland in it: at best you see the
  kernel boot and then panic or complain that it cannot start init.
- Boot args: -v debug=0x14e keepsyms=1 cpus=1 rd=md0 no_interrupt_masked_debug=1
- One CPU only. No keyboard, trackpad, Argon or storage drivers yet.

## Install (run by you, in Recovery; Claude cannot)
Same as README.md: use a spare/stub volume, NOT your main macOS.
    kmutil configure-boot -c m1n1-xnu-t6020.bin --raw --entry-point 2048 \
        --lowest-virtual-address 0 -v /Volumes/<spare OS volume>

## What you should see, in order
1. m1n1 logo and console, then lines starting "PDSF:" (payload found, crc ok, root, layout...).
2. "PDSF: entering XNU in 8 seconds", then the screen switches to the kernel text console
   (Darwin verbose boot lines, then a panic or a stall).
Photograph the screen at the last readable point, and tell me which of these happened:
 a) no m1n1 logo at all (boot object refused: security policy / macOS 27 boot flag)
 b) m1n1 logo but a "PDSF:" failure line (read me the line)
 c) "entering XNU" and then black/frozen screen (stuck before the kernel console)
 d) kernel verbose lines (give me the last ones or the panic text)

## Credits
SiliconForest (MIT) for the stage design and EL2 entry code; m1n1 (Asahi Linux, omacom fork)
for the loader; PureDarwin for the kernel. Asahi asks that AI-assisted work not be sent to it.
