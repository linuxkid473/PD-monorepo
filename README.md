# PureDarwin on the Samsung Galaxy J2 Pro 2018 (SM-J250, MSM8917)

Status: boots from the phone's own eMMC straight into the Argon desktop (neuswc, Dock, menu bar, Terminal) on its screen, software-rendered on the loader's framebuffer. Earlier milestone: zsh on the screen from a RAM root.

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

## Argon from the eMMC

- `sdhc_1` is enabled in the board dts; PDQcomSDHCI (qcom,sdhci-msm-v4 at 0x7824900/0x7824000) brings up the 15 GB eMMC, GPT entry 48 is `userdata` = `disk0s48`, first block 8036352
- root image: `nix build .#image-msm8917-j2y18lte-userdata` (1.4 GB ext4, label pdroot, Argon desktop + zsh + pixman neuswc, `ARGON_GFX=cpu`), flashed with `fastboot -S 32M flash userdata userdata-sparse.img` from lk2nd. The last chunk's write takes ~88 s (lk2nd erases the rest); fastboot's `usb_read failed` there is a timeout, not a failure. If the USB link wedges, `usbreset 18d1 d00d`
- boot image: `bootimg-msm8917-j2y18lte-emmc` (boot-args `rd=disk0s48 pdemmcwritefrom=8036352`, watchdog on)
- the mesa/llvm/drm dylibs have absolute install names the image did not provide: `patch-root-libs.sh` adds libLLVM, libdrm and symlinks into /usr/lib and /lib on an ext4 copy (to be folded into the nix `config`); `patch-root-console-log.sh` sends the argon session and neuswc logs to /dev/console
- the msm8916 stick's kernel collection omits IOGOPFramebuffer and ships PDVirtualFramebuffer; the J2 has its own (`kc-arm64-j2y18lte`) with the GOP framebuffer driver in, so neuswc finds an IOFramebuffer
- not done: touch input (BLSP QUP I2C driver + the panel's touch controller), an on-screen keyboard
