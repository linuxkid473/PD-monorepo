# COSMIC on the M1 darwin-vm (work in progress)

Goal: run pd-cosmic on PureDarwin booted in the `darwin-vm` virtual M1 (qemu-sptm, `-M darwin`, kernel collection for the T8103,
a virtual Mac mini). **It does not run yet.** The display and input halves are built on the QEMU side and the guest gets as far
as starting `cosmic-comp`; the last step, finding the framebuffer from userland, fails. This page records what exists, what was
learned, and where to pick up.

The same stack runs on QEMU's `virt` machine, see [ARM64.md](ARM64.md).

## Why this machine is different

| | QEMU `virt` | `-M darwin` (T8103) |
|---|---|---|
| Display | virtio-gpu | none |
| Input | usb-kbd, usb-mouse on xHCI | none; only `/dev/usb_hid_*` queues with nothing feeding them |
| Bus | PCIe | none; AIC, UART, AMCC, and `qemuport0-3` spare UARTs |
| CPUs | up to the host's | `max_cpus = 1`, although the device tree describes 8 (`hw.ncpu` is 8, the others fail to start) |
| Memory | `-m` | `-m`, but `hw.memsize` reports 8 GB |
| Root | disk image | a ramdisk, loaded into RAM (minimal userland, 488 MB) |
| Speed | HVF | software emulation unless `-accel hvf` works for it (the binary lists `hvf`; untested here) |

So nothing for `cosmic-comp` to draw on, nothing to read input from, and a root without Mesa, LLVM or the Wayland libraries.

## What was built

### QEMU side (qemu-sptm)

`hw/display/darwin-fb.c`, `include/hw/display/darwin-fb.h`, plus small edits in `hw/arm/darwin.c`, `hw/arm/xnuboot_sptm.c`,
`include/xnu/boot/xnuboot.h` and `hw/display/meson.build`. Carried as `scripts/m1/qemu-sptm-darwin-fb.patch` (the whole set of qemu-sptm changes, including the earlier VARange and alignment fixes).

`-M darwin,fb=1280x800` creates a RAM framebuffer at physical `0x1000000000` (above DRAM and the SoC I/O ranges), 32 bits per
pixel, and describes it to XNU in `boot_args.Video` (`v_baseAddr`, `v_display = 1`, `v_rowBytes`, `v_width`, `v_height`,
`v_depth = 32`). QEMU shows it as a console, so `-display cocoa` gives a window.

**Input travels in the framebuffer's row padding.** `v_rowBytes` is `width * 4 + 256`. The 256 bytes after the visible pixels of
row 0 hold a ring that QEMU writes and the guest reads, so a guest that can map the framebuffer can read input with no kernel
driver and no extra device. Layout (little endian):

```
u32 magic 'PDIN' (0x4e494450)   u32 capacity (28)   u32 seq   u32 reserved
then 28 slots of 8 bytes from offset 16:  u8 kind, u8 reserved, u16 code, i32 value
  kind 1 key     code = Linux key code, value 1 down / 0 up
  kind 2 button  code = 0x110 left, 0x111 right, 0x112 middle, 0x113 side, 0x114 extra
  kind 3 abs     code 0 = x, 1 = y, value 0..32767 across the display
  kind 4 rel     code 0 = x, 1 = y
  kind 5 wheel   value +1 up, -1 down
```

Event number `n` is in slot `n % capacity`; `seq` counts events written. The pointer is a tablet (absolute), so the Mac cursor is
the guest cursor with no grab.

### Guest side (pd-cosmic)

- `cosmic-comp` already scans out through PDGOP; `src/backend/puredarwin/input.rs` gained a mailbox source that checks the magic,
  skips what is already in the ring, and turns the five kinds into the same smithay events the HID path produces
  (`COSMIC_INPUT=hid` disables it).
- `scripts/make-m1-root.sh BASE DONOR BUNDLE OUT [MB]` grows a copy of the machine's ext4 root (`resize2fs`), copies the Mesa, LLVM
  and Wayland libraries, CoreServices, xkb data and fonts from a PureDarwin desktop image without overwriting anything, and
  stages COSMIC through `stage-image.sh`. A dependency walk showed only 13 files are needed from the donor (about 151 MB, mostly
  LLVM); the base root already has CoreFoundation, Foundation and ICU. Result: a 1.5 GB root.

## Where it stands (2026-12-15)

| Step | Result |
|---|---|
| Boot with `fb=1280x800` | XNU's boot screen, a progress bar, draws into the QEMU window. The kernel accepted `boot_args.Video`. |
| Boot the 1.5 GB root with 4 GB RAM | reaches `launchd`; `/opt/cosmic` present |
| `cosmic-comp` starts | yes, then exits: `PDGOPOpen failed (5) at stage IOServiceGetMatchingService` |

`PDGOPOpen` looks for an IOKit service of class `IOVirtIOGPU`, `IOGOPFramebuffer` or `IOFramebuffer`. None exists:

- no `/dev/fb0` showed in the device listing (`IOGOPFramebuffer` publishes it when it starts; that listing was taken on a boot
  before the framebuffer was enabled, so recheck it on a boot with `fb=`);
- the console log never prints `PDArmPlatformExpert: published framebuffer nub` or `no boot framebuffer to publish`.

Expected path: `PDArmPlatformExpert::start()` calls `publishBcm283xFramebuffer()`, which publishes an `IOPlatformDevice` named
`framebuffer` when `getConsoleInfo()` has a base address, and `IOGOPFramebuffer`'s "Platform Display" personality matches that
name. Both strings are present in the boot kernel collection (`grep -a` on `firmware-m1/bootkc`), so the code is in the build.
The log shows the platform expert reaching its `8 processor(s)` line (after the other seven CPUs failed to start) and nothing
from the lines that follow it, which are `initPlatformInterruptsLate()` (the AIC attach, via the Apple subclass
`PDAppleARMPlatformExpert`), `publishBcm283xFramebuffer()` and `startQemuRTC()`.

## Next steps

1. Find out whether `start()` finishes. A boot-arg `gop_debug=1` and extra `IOLog`s in `PDArmPlatformExpert.cpp` around
   `initPlatformInterruptsLate()` and the publish call need a rebuilt T8103 boot collection (`nix build` of the `t8103` board's
   `kc-arm64`; the PureDarwin checkout in the OrbStack machine already built one).
2. If `start()` stalls in the AIC attach or after the failed secondary CPUs, fix that, or make the publish step not depend on
   it. If it finishes but publishes nothing, check `getConsoleInfo()` against `PE_state.video` (the framebuffer base is above the
   declared DRAM; the XNU boot screen worked, so the kernel itself maps it).
3. Once `IOGOPFramebuffer` starts, `/dev/fb0` appears and PDGOP finds it with no further change; check input in the compositor.
4. Try `-accel hvf` for the machine. Under emulation one vCPU runs everything and software GL will be slow.
5. The seven missing CPUs: the device tree says 8, QEMU gives 1. `ml_get_topology_info()` counts 8, so every boot logs seven
   failed CPU starts; making the topology match `-smp` would remove that noise and possibly a stall.

## Reproducing

```sh
# in the OrbStack machine, with out-arm64/ built
scripts/make-m1-root.sh ~/darwin-vm/firmware-m1/root-ext4.img <desktop-image.img> out-arm64 m1-root-cosmic.img 1536

# on the Mac: patch and rebuild qemu-sptm, then from the darwin-vm checkout
git -C qemu-sptm apply /path/to/pd-cosmic/scripts/m1/qemu-sptm-darwin-fb.patch && ninja -C qemu-sptm/build qemu-system-aarch64
ROOT=root-cosmic.img FB=1280x800 MEM=4G DISPLAY_MODE=cocoa /path/to/pd-cosmic/scripts/m1/run-m1.sh
/path/to/pd-cosmic/scripts/m1/m1-console.py run 'tail /tmp/cosmic-comp.log'    # serial shell over m1.sock; QMP on m1.qmp.sock
```
