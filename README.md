# PureDarwin on the Samsung Galaxy J2 Pro 2018 (SM-J250, MSM8917)

PureDarwin (XNU for arm64, launchd, the Argon desktop) running bare metal on a 2018 Qualcomm phone. It boots
from the phone's own eMMC and ends on the **Argon desktop** (neuswc compositor, Dock, menu bar) on the 540x960
panel, opening **About PureDarwin** as its first window.

| | |
|---|---|
| Device | Samsung Galaxy J2 Pro 2018, SM-J250 (adb model SM-A530F, codename `j2y18lte`) |
| SoC | Qualcomm MSM8917 (Snapdragon 425), 4x Cortex-A53, about 1.5 GB RAM, XNU window `0xc0000000`-`0xf0000000` |
| Panel | 540x960 AMOLED, command mode (`ss_dsi_panel_EA8061S`), framebuffer left by Samsung's bootloader |
| Storage | 15 GB eMMC (QE66MB, HS400), GPT with 48 entries |
| Touch | Imagis IST3038H on I2C (see [Touch](#touch-not-working-yet)) |
| Bootloader | Samsung aboot, unlocked, with lk2nd flashed to the `BOOT` partition |

Everything here was done on a phone whose data was backed up and disposable. **The stock `boot` partition was
replaced by lk2nd and was not backed up**, and the stock `userdata` is gone. Going back to Android needs Samsung
firmware flashed with Odin (Heimdall can do it too).

## What is in this directory

| Path | What |
|---|---|
| `puredarwin-j2pro.patch` | Everything this port changes in the PureDarwin tree (`git diff c70c40ad..HEAD`): board dts, nix, kernel changes, the dtscan tool |
| `runboot.sh IMG OUTLOG [maxwait]` | RAM-boot an image from lk2nd, wait for the phone to come back, dump the RAM log |
| `readlog.py`, `readtrace.py` | Read the RAM log ring / the kernel trace page through lk2nd's `oem debug` |
| `revive.sh` | Odin mode back to lk2nd |
| `tools/dtscan.c` | Reads the stock kernel's device tree out of the `recovery` partition (see [Finding hardware facts](#finding-hardware-facts)) |
| `patch-root-libs.sh`, `patch-root-console-log.sh`, `patch-root-about-autostart*.sh` | Edits made directly to the ext4 root image with `debugfs -w`, without rebuilding it |

The device-specific nix lives in `nix/msm8917-j2y18lte.nix`, the board files in `src/Boards/msm8917-j2y18lte/`
(`dt/j2y18lte-puredarwin.dts`, `config/`, `tools/`).

## Boot chain

```
Samsung aboot (unlocked)
  -> lk2nd-msm8952, flashed to BOOT (fastboot USB 18d1:d00d)
       -> `fastboot boot boot.img` (RAM boot, nothing is written)
            -> xnu-loader, as an arm64 Image + the board dtb, gzipped
                 -> XNU kernel collection (kc-arm64-j2y18lte), boot-args from the loader's embedded cpio
                      -> root on the eMMC (rd=disk0s48), launchd, argon-session, neuswc
```

The phone has no way to restart itself from the Mac, so each test of a running kernel ends with the user
holding **Power + Volume Down for about 10 seconds**, which usually drops back into lk2nd (sometimes into Odin;
`revive.sh` brings that back).

### Why lk2nd and not Samsung's own boot

lk2nd boots plain images and gives a fastboot shell with `oem debug readl/readq/writel` over RAM, which became
the debugging channel. It also passes the framebuffer to the OS (`lk2nd.pass-simplefb`).

## Building

Everything builds in the PureDarwin flake on a Linux builder (an OrbStack Ubuntu machine, `nix build .#NAME`).
The flake only sees committed files.

| Output | What |
|---|---|
| `bootimg-msm8917-j2y18lte-emmc` | The boot image for running from the eMMC (watchdog on) |
| `bootimg-msm8917-j2y18lte-emmc-nowdt` | The same with `pd_nowdt=1` |
| `image-msm8917-j2y18lte-userdata` | The Argon root, a 1.4 GB ext4 image labelled `pdroot` (also `userdata-sparse.img` for fastboot) |
| `image-msm8917-j2y18lte-menubar`, `-tools` | The MenuBar app (with the About autostart) and the board tools |
| `bootimg-msm8917-j2y18lte-ramlog` | A RAM root with a shell. The watchdog resets the phone about 40 s after the shell is up, so the RAM log is readable without any button press |
| `bootimg-msm8917-j2y18lte-ram` | The same, stays up |
| `bootimg-msm8917-j2y18lte-scan` | A RAM root that runs `dtscan` against the recovery partition at boot |
| `bootimg-msm8917-j2y18lte-noroot` | Kernel only, no root |

Boot-args used (see `bootArgs` in the nix file): `-v debug=0x2000a keepsyms=1 serial=3 wfi=0 -nogzalloc_mode
no_interrupt_masked_debug=1 use_contiguous_hint=0 cpus=1 serial_video_mirror=1`, plus
`rd=disk0s48 pdemmcwritefrom=8036352` for the eMMC root.

### Kernel collection

`kc-arm64-j2y18lte` (in `nix/image-contents.nix`) is the sun50i collection plus PDQcomUSB and PDQcomSDHCI,
**with IOGOPFramebuffer in**. The msm8916 stick's collection omits IOGOPFramebuffer and ships a
virtual framebuffer instead, so on this phone neuswc found no `IOFramebuffer` at all
(`could not load IOFramebuffer service`).

## Flashing and booting

The phone must be in lk2nd's fastboot (`fastboot devices` shows `fastboot`).

```sh
# write the Argon root to userdata (GPT entry 48). About 2 minutes.
fastboot -S 32M flash userdata userdata-sparse.img

# boot it (nothing is written to the boot partition)
fastboot oem debug writel 0xb017008 0     # disarm the watchdog lk2nd left armed
fastboot boot emmc.img
```

Things that look like failures but are not:

- The last `Writing 'userdata'` takes **about 88 seconds** (lk2nd erases the rest of the partition). A `usb_read
  failed with status e00002ed` there was fastboot's own timeout on older runs, the data had been written.
- `fastboot boot` printing `FAILED (usb_read failed ...)` is also what a *successful* boot looks like, because the
  phone leaves USB. Check whether the phone left USB and whether the RAM log is fresh.
- A wedged USB link recovers with `usbreset 18d1 d00d` (a small libusb tool, not in this repo).
- Never run `fastboot oem help`, it hangs the link. `oem debug read*` on an unmapped address crashes lk2nd into Odin
  mode; the mapped ranges are `0x80000000`-`0x85a00000`, `0x8f600000`, `0x90001000` and `0xa0100000` upward.

### Editing the root without a rebuild

The ext4 root can be patched in place and re-sparsed, which is how the Argon root was iterated:

```sh
simg2img userdata-sparse.img root.img
debugfs -w -f commands.txt root.img     # write / rm / symlink / sif mode ...
e2fsck -fn root.img
img2simg root.img userdata-sparse.img
```

`patch-root-*.sh` are examples. The libraries patch (`patch-root-libs.sh`) adds libLLVM, libdrm and `/usr/lib` and
`/lib` symlinks, because the msm mesa libraries have absolute install names (`/usr/lib/libGL.1.dylib`,
`/lib/libdrm.2.dylib`, `/lib/libwayland-*.dylib`) that the image did not provide. **That should be folded into the
nix `config` derivation**, it is only applied to the flashed image today.

## How it works, and what was hard

### Display

- lk2nd finds any node with `compatible = "simple-framebuffer"` and fills in the base, size and format. The
  loader (xnu-loader) only reads such a node as a **direct child of the root**, and parses its `reg` with the
  **root's** `#address-cells`, so `/chosen` has to use 2/2 cells like the SoC tree. The framebuffer node sits at
  the root of `j2y18lte-puredarwin.dts`.
- Samsung's splash buffer is 24 bits per pixel at `0xa8001000`. `lk2nd.pass-simplefb=autorefresh,xrgb8888` makes
  lk2nd convert it to 32 bits, which the loader exposes as a GOP framebuffer
  (`PDArmPlatformExpert: published framebuffer nub, 540x960`).
- With `serial=3` the console is the serial path; `serial_video_mirror=1` switches the video console on and
  mirrors it to the RAM ring.

### RAM and the ramdisk

lk2nd forces the ramdisk slot to `0x83600000` and ignores `--ramdisk_offset`; a 25 MB ramdisk there runs into
Samsung's debug carve-out at `0x85000000` and resets the phone, and a 45 MB boot image crashes lk2nd into Odin. So
the RAM-root images carry the gzipped ramdisk inside the loader's embedded cpio. The eMMC root avoids all of that.

### Watchdog

The APSS watchdog at `0xb017000` barks after 8 s when an idle kernel pets nothing. `pd_nowdt=1` skips arming it.
The `emmc` image keeps it on (a running Argon desktop has timers, so it never fires) and the `ramlog` image relies
on it to reset the phone.

### RAM log ring

`0xa9000000` holds the loader's ring plus the kernel's `pe_serial` copies, and it survives a warm reset (everything
from `0xa8001000` up that the bootloader chain touches does not). From lk2nd:

```sh
fastboot oem debug readl 0xa9000004            # head of the ring
python3 readlog.py 0xa9000010 LEN out.bin      # read LEN bytes, then `strings out.bin`
```

### eMMC

PDQcomSDHCI works unchanged on this phone: the board dts only enables `sdhc_1`
(`qcom,sdhci-msm-v4`, `0x7824900`/`0x7824000`). The GPT numbering is 1-based, so lk2nd's `wrp0p47 userdata` is
**`disk0s48`**, starting at block 8036352 (the value of the write fence `pdemmcwritefrom`, which keeps the kernel
from writing below userdata and damaging the bootloaders, modem or EFS).

### Argon

`neuswc` composites with pixman (`ARGON_GFX=cpu` in `/etc/neuswc.env`) onto the GOP framebuffer, found through
`IOGOPFramebuffer`. The session is started by the `org.puredarwin.argon` LaunchDaemon, whose log goes to
`/dev/console` in this image so crashes show up on the screen and in the RAM log.

### About PureDarwin as the first window

`argon-session` normally opens Terminal. If `/etc/pd-about-autostart` exists it opens nothing, and the **menu bar
app shows About PureDarwin** two seconds after it starts (`src/Userspace/MenuBar/main.m`). Remove the file to get
Terminal back.

## Finding hardware facts

Samsung's recovery partition (`disk0s24`, 32 MB) still holds the stock kernel's device tree for this board
(`Samsung J2Y18LTE MEA OPEN PROJECT Rev00`). `tools/dtscan.c` finds the flattened trees in a partition and prints
the nodes matching touch-ish patterns, with phandles resolved. Run it from the `scan` image and read the result from
the RAM log:

```sh
./runboot.sh scan.img log.bin 120 && strings log.bin | sed -n '/dtscan: read/,$p'
```

What it gave:

| Fact | Value |
|---|---|
| Touch controller | Imagis `ist30xx`, `ic-version ist3038h`, I2C address `0x50` |
| Touch bus | `i2c@78b7000` (BLSP1 QUP3), GPIO 10 (SCL) and 11 (SDA), function `blsp_i2c3` |
| Touch interrupt | GPIO 65 (`imagis,irq-gpio`) |
| Touch power | GPIO 91, output high (`imagis,power-gpio`); no regulator listed |
| Touch resolution | 540x960 |
| Keys | home GPIO 128, volume up GPIO 127, active low |

## Touch (not working yet)

Touch does not work yet, and there is no driver for it here. The controller is an Imagis IST3038H at I2C address `0x50`.

## Not done

- Touch input, then an on-screen keyboard that uses it.
- Anything else on the board: Wi-Fi, audio, GPU (Adreno 308, software rendering only), modem, battery and charging.
- Folding the root-image patches into nix, and deduplicating the loader/dts plumbing with the UZ801 board.

## Debug scaffolding still in the tree

`puredarwin-j2pro.patch` includes tracing that helped bring the kernel up and can be dropped before upstreaming:
`PD-DIAG`/trace in `startup.c`, breadcrumbs in `video_console.c`, `pd_trace`/`pd_panic_text` in `pe_serial.c` and
`debug.c`, and extra traces in `sleh.c`. The real changes are the `pd_nowdt` boot-arg in `sleh.c`, the
`#if defined(SUN50I)` guard in `IOStartIOKit.cpp`, the board files, the nix, MenuBar's About autostart and the
touch kext.
