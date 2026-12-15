# m1n1 test build for MacBook Pro 14" M2 Pro (Mac14,9 / t6020)

Unmodified m1n1 at commit 1c6e5d8 (built on this Mac, 2026-12-15).
m1n1 is GPL-2.0-or-later since v2.0.0. The Asahi project asks that AI-assisted
work not be sent to it (https://asahilinux.org/slop/); this build has no changes.

sha256 m1n1.bin   1da661d2b3c6b6214fcf7ed647acf8319aac58c1d87ebc14067fee624f319821
sha256 m1n1.macho 3707794b122dde6af707edcb8a34731738644d8ddd091d3dc2691ce4fa99a464

## What this test shows
m1n1 with no payload draws its logo and a text console on the screen, then waits
in USB proxy mode. If you see that, the M2 Pro will boot a custom boot object.
It does NOT boot PureDarwin yet.

## Install (Recovery only; run by you, not by Claude)
Do NOT install onto your main macOS volume: macOS on that volume will not boot
until the boot object is replaced. Use a spare or stub macOS volume
(the Asahi installer's "UEFI environment only" option makes one).
Boot to Recovery (hold power), open Terminal, then:

    kmutil configure-boot -c /path/to/m1n1.bin --raw --entry-point 2048 \
        --lowest-virtual-address 0 -v /Volumes/<spare OS volume>

The target volume needs Permissive security (you said yours is downgraded).
Reboot and pick that volume in the boot picker.
