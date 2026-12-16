# COSMIC on the M1 darwin-vm

Goal: run pd-cosmic on PureDarwin booted in the `darwin-vm` virtual M1 (qemu-sptm, `-M darwin`, kernel collection for the
T8103, a virtual Mac mini). **It works.** `cosmic-comp` scans out through PDGOP, the panel and dock are layer-shell surfaces,
`cosmic-term` runs an interactive shell, and QEMU's keyboard and tablet events reach the seat through the framebuffer mailbox.
Verified 2026-12-16.

The same stack runs on QEMU's `virt` machine, see [ARM64.md](ARM64.md).

## Why this machine is different

| | QEMU `virt` | `-M darwin` (T8103) |
|---|---|---|
| Display | virtio-gpu | none; this tree adds a RAM framebuffer (`darwin-fb`) |
| Input | usb-kbd, usb-mouse on xHCI | none; keyboard and pointer ride in the framebuffer's row padding |
| Bus | PCIe | none; AIC, UART, AMCC, and `qemuport0-3` spare UARTs |
| CPUs | up to the host's | `max_cpus = 1`, although the device tree describes 8 (the other seven fail to start) |
| Memory | `-m` | `-m`, but `hw.memsize` reports 8 GB |
| Root | disk image | a ramdisk, loaded into RAM (1.5 GB with COSMIC) |
| Speed | HVF | software emulation (TCG); software GL is slow |

## How it was fixed

Three problems stood between the boot log and a desktop.

### 1. The AIC never finished starting

`PDArmPlatformExpert::start()` runs `initPlatformInterruptsLate()` → `PDAppleAIC_init()`. `IOCPUInterruptController::registerInterrupt()`
blocks until every CPU it knows about has enabled its vector. The device tree says 8 processors, but QEMU's `darwin` machine only
starts 1, so the secondaries never enable and the attach waits forever. The platform expert never reaches
`publishBcm283xFramebuffer()`, so `IOGOPFramebuffer` never publishes `/dev/fb0` and `PDGOPOpen` fails.

Fix (PureDarwin side, carried as `scripts/m1/puredarwin-aic-t8103.patch`):

- `PDAppleAIC_cpuCount()` reads the AIC's `Cap0` field: how many CPUs the controller can actually target.
- `PDArmPlatformExpert` gained `virtual unsigned int cpuCountLimit()` (0 = no limit). The Apple subclass returns the AIC count,
  and `start()` clamps `ncpu` before `PDArmCPU::setCPUCount()` and before the CPUs are created. On real hardware the count
  matches the device tree; on this machine it clamps 8 to 1.
- `PDAppleAIC::initAIC()` attaches to the CPU controller through `PDArmCPU::sharedInterruptController()` instead of
  `getPlatform()->lookUpInterruptController()`. The lookup waits on `IOResources` matching, which cannot complete because the
  thread calling it is inside the platform expert's own `start()`.

Success lines: `PDAppleAIC: up at 0x23b100000, 896 sources, 1 cpus (all masked)` and
`PDArmPlatformExpert: published framebuffer nub, 1280x800`, with no `busy after` line.

### 2. The input mailbox capacity did not match

`darwin-fb` computes its ring capacity as `(256 - 16) / 8 = 30`, but the guest's `PdInputBackend` only accepts capacities up
to 28 (the value documented below and hard-coded in `input.rs`), so it logged
`puredarwin input mailbox not found (magic 4e494450)` and ignored input. The device now clamps its reported capacity to 28.

### 3. QEMU side: display and input

`hw/display/darwin-fb.c`, `include/hw/display/darwin-fb.h`, plus small edits in `hw/arm/darwin.c`, `hw/arm/xnuboot_sptm.c`,
`include/xnu/boot/xnuboot.h` and `hw/display/meson.build`. Carried as `scripts/m1/qemu-sptm-darwin-fb.patch` (the whole set of
qemu-sptm changes, including the earlier VARange and alignment fixes).

`-M darwin,fb=1280x800` creates a RAM framebuffer at physical `0x1000000000` (above DRAM and the SoC I/O ranges), 32 bits per
pixel, and describes it to XNU in `boot_args.Video` (`v_baseAddr`, `v_display = 1`, `v_rowBytes`, `v_width`, `v_height`,
`v_depth = 32`). QEMU shows it as a console, so `-display cocoa` gives a window; `screendump` works with `-display none`.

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
the guest cursor with no grab. The device registers a keyboard handler and an absolute-pointer handler on its graphic console,
so QMP `input-send-event` drives it.

### Guest side (pd-cosmic)

- `cosmic-comp` scans out through PDGOP; `src/backend/puredarwin/input.rs` has a mailbox source that checks the magic, skips
  what is already in the ring, and turns the five kinds into the same smithay events the HID path produces (`COSMIC_INPUT=hid`
  disables it). `src/backend/puredarwin/mod.rs` creates the output at the framebuffer's size and copies the finished GL frame
  into the mapped framebuffer with PDGOP.
- `scripts/make-m1-root.sh BASE DONOR BUNDLE OUT [MB]` grows a copy of the machine's ext4 root (`resize2fs`), copies the Mesa, LLVM
  and Wayland libraries, CoreServices, xkb data and fonts from a PureDarwin desktop image without overwriting anything, and
  stages COSMIC through `stage-image.sh`. A dependency walk showed only 13 files are needed from the donor (about 151 MB, mostly
  LLVM); the base root already has CoreFoundation, Foundation and ICU. Result: a 1.5 GB root.

## Verified

| Step | Result |
|---|---|
| Boot the clean kernel with `fb=1280x800` | `PDAppleAIC: up ... 1 cpus`, `published framebuffer nub, 1280x800`, no `busy after` |
| Boot the 1.5 GB root with 4 GB RAM | reaches `launchd`; `/opt/cosmic` present; `/dev/fb0` exists |
| `cosmic-comp` | scans out through PDGOP; repaints continuously |
| Panel and dock | `cosmic-panel` owns the Top layer; it and its applets draw (Workspaces/Applications/clock/power on top, dock at the bottom) |
| Terminal | `cosmic-term` maps a focused window and runs `root@puredarwin ~ #` |
| Keyboard | QMP `input-send-event` keys type into the terminal; `echo cosmic-on-m1 works` prints `cosmic-on-m1 works` |
| Pointer | absolute events move the drawn cursor; a left click focuses the terminal |

QMP key events use QKeyCode names, which are lowercase (`a`, `spc`, `ret`, `minus`); uppercase letters need a shift modifier.
The ring holds 28 events, so a script that fires more than 14 key presses back-to-back can overflow it (the guest drops the
oldest); type with a small delay between keys.

## Known issues

- Under TCG the desktop is slow to first paint (minutes, not seconds) and the panel/dock region may stay blank until an input
  event damages it; moving the pointer is enough. All clients are running; this is a repaint/scheduling artifact of the very slow
  single emulated vCPU, not a missing surface. The terminal is usable once up.
- `cosmic_comp::backend::puredarwin: PDGOPPresent failed kr=-536870206` spams `/tmp/cosmic-comp.log`. It is harmless:
  `IOGOPFramebuffer` does not implement PDGOP selector 11, and the scanout path writes pixels directly through the mapping. The
  call is only a flush notify.
- Every boot logs seven failed CPU starts because the device tree describes 8 CPUs and the machine starts 1. The count clamp
  above makes that harmless.
- `-accel hvf` for this machine is untested; software rendering is the slow path.

## Reproducing

```sh
# in the OrbStack machine, with out-arm64/ built: apply the kernel fix, rebuild the T8103 boot collection
cd ~/PureDarwin && git apply /path/to/pd-cosmic/scripts/m1/puredarwin-aic-t8103.patch
nix build ".#legacyPackages.aarch64-linux.kc.arm64.t8103.debug" -L -o ~/kc-t8103

# copy the kernel through the shared folder (never `orb cat` a binary), check the MD5 against the store
cp ~/OrbStack/puredarwin-build/nix/store/<hash>-puredarwin-kc-arm64-0.1/kernel ~/darwin-vm/firmware-m1/bootkc.trace

# build the root image
scripts/make-m1-root.sh ~/darwin-vm/firmware-m1/root-ext4.img <desktop-image.img> out-arm64 m1-root-cosmic.img 1536

# on the Mac: patch and rebuild qemu-sptm, then from the darwin-vm checkout
git -C qemu-sptm apply /path/to/pd-cosmic/scripts/m1/qemu-sptm-darwin-fb.patch && ninja -C qemu-sptm/build qemu-system-aarch64
KC=bootkc.trace ROOT=root-cosmic.img FB=1280x800 MEM=4G DISPLAY_MODE=cocoa /path/to/pd-cosmic/scripts/m1/run-m1.sh
/path/to/pd-cosmic/scripts/m1/m1-console.py run 'tail /tmp/cosmic-comp.log'    # serial shell over m1.sock; QMP on m1.qmp.sock
```
