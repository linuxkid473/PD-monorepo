# PureDarwin on the Samsung Galaxy J2 Pro 2018 (SM-J250, MSM8917)

Status: boots to a zsh shell on the phone's own screen (kernel text, launchd, getty on the video console).

Chain: Samsung aboot -> lk2nd (flashed to BOOT with Heimdall) -> `fastboot boot` RAM-boots xnu-loader + the kernel collection + a RAM root.

Things that mattered:
- the loader only reads a `simple-framebuffer` node directly under the root, and /chosen's cells must match the root's (2/2)
- lk2nd passes the framebuffer as 32-bit with `lk2nd.pass-simplefb=autorefresh,xrgb8888`
- `serial_video_mirror=1` makes the video console the active one, mirrored to the RAM log ring at 0xa9000000
- lk2nd forces its ramdisk slot to 0x83600000 and resets on a ~25 MB one: the gzipped ramdisk rides inside the loader's embedded cpio instead (Image stays near 52 MB)
- `/bin/sh` is a trampoline to /bin/zsh or /bin/bash, so the root needs zsh
- `pd_nowdt=1` leaves the hardware watchdog off (an idle kernel pets nothing); the `-ramlog` image keeps it on so the phone resets itself and the ring can be read

Images (nix, from the patched PureDarwin tree): `bootimg-msm8917-j2y18lte-ram` (stays up), `-ramlog` (self-resets, log readable), `-noroot`.
Scripts: runboot.sh, readlog.py, readtrace.py, revive.sh (Odin -> lk2nd).
