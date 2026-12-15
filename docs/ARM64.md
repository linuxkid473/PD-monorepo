# COSMIC on PureDarwin arm64

pd-cosmic builds for `aarch64-apple-darwin` as well as `x86_64`, and the result runs on PureDarwin's arm64 desktop image in
QEMU's `virt` machine (HVF on an Apple Silicon Mac). This page is the working notes for that port: what runs, how to build and
boot it, what had to change, and what broke along the way.

The M1 `darwin-vm` machine (qemu-sptm, `-M darwin`) is a different target with its own page: [M1-DARWIN-VM.md](M1-DARWIN-VM.md).

## Status

Verified on QEMU `virt` + HVF, PureDarwin arm64 desktop image, 2026-12-15:

| Piece | State |
|---|---|
| `cosmic-comp` (Mesa EGL, software GL) | runs, draws real Wayland clients with COSMIC's window decorations |
| `cosmic-panel`, `cosmic-bg`, `cosmic-notifications` | run; the top panel and the dock draw |
| `cosmic-term` | runs, live shell prompt, keyboard input works |
| Applets: time, power, status area, workspaces / launcher / app-library buttons, app list | run |
| `cosmic-edit` | runs, takes keyboard input |
| `cosmic-launcher`, `cosmic-app-library`, `cosmic-workspaces`, `cosmic-files`, `cosmic-settings` | build; not exercised |
| Pointer and keyboard (QEMU USB HID) | work |
| Display at the Mac's native size (3024x1900, output scale 2) | works |
| Dock hover flicker | **partly fixed**, see "Dock stability" below |

Not working or not done: wallpaper (flat colour), audio, networking (the guest has no NIC driver in this image), Xwayland, a
second output, any Linux-only applet (bluetooth, network, battery, a11y).

## How it fits together

```
 Mac (Apple Silicon, macOS 27)
 ├─ OrbStack machine "puredarwin-build" (Ubuntu arm64, Nix)
 │    nix run .#arm64  ->  out-arm64/   (arm64 Mach-O, ad-hoc signed with ldid)
 │    stage-image.sh   ->  a copy of the PureDarwin desktop image with /opt/cosmic in it
 └─ QEMU 11.1.3, machine virt, HVF
      virtio-gpu (display), qemu-xhci + usb-kbd + usb-mouse (input), virtio-blk (disk)
        └─ PureDarwin arm64 guest
             launchd -> org.puredarwin.cosmic -> /opt/cosmic/bin/start-cosmic-pd
               dbus-daemon (bundled), cosmic-comp, cosmic-bg, cosmic-panel -> applets, cosmic-notifications, cosmic-term
```

Two design points differ from the x86_64 port:

- **Scanout.** The arm64 desktop image has no `/dev/dri/card0`: its display is a virtio-gpu driven through IOKit
  (`IOVirtIOGPU` / `IOGOPFramebuffer`), which `neuswc`, Argon's compositor, reaches through PureDarwin's `PDGOP` library.
  `cosmic-comp` now does the same. `src/backend/puredarwin/mod.rs` has two scanouts: DRM dumb buffers when `/dev/dri/card0`
  exists, PDGOP otherwise (`COSMIC_SCANOUT=drm|gop` forces one). Rendering is unchanged: Glow on Mesa EGL, read back, copy out.
  PDGOP's `PDGOP.c` is compiled into `libPDGOP.a` by the flake from the PureDarwin input.
- **Input.** `/dev/usb_hid_kbd` and `/dev/usb_hid_mouse` carry the events (8 and 12 byte records, see the backend).
  `cosmic-comp` routes an event only to a device it has seen in an `InputEvent::DeviceAdded`, which libinput sends and this
  backend did not, so everything was read and then dropped. The backend now announces `pd-kbd` and `pd-mouse` on its first tick.

## Building

Host: Linux, `aarch64` or `x86_64`, Nix with flakes, a PureDarwin checkout (its `pd.arm64` package set provides Mesa, Wayland,
libdrm, xkbcommon and the cross toolchain). About 20 GB of disk for the cargo target directory. On a Mac that is the OrbStack
machine used here.

```sh
git submodule update --init --recursive --depth 1
nix run .#arm64 --override-input puredarwin "git+file://$HOME/PureDarwin?shallow=1&submodules=1"
```

The bundle lands in `out-arm64/`. `nix run` alone builds for the host architecture; `.#x86_64` builds the original target.

| Variable | Effect |
|---|---|
| `PD_COSMIC_ONLY="cosmic-comp cosmic-term"` | build only these (by output name) |
| `PD_COSMIC_KEEP_GOING=1` | carry on past a failing crate; failures are listed in `out-arm64/build-failures.txt` |
| `CARGO_BUILD_JOBS=3` | limit parallelism; use it when a guest is running on the same machine |
| `PD_COSMIC_OUT`, `CARGO_TARGET_DIR` | where the bundle and the build go |

The flake applies `patches/*.patch` to the submodules itself and is idempotent. **If you edit a patched submodule, regenerate
its patch from the working tree** (`git diff -- . ':(exclude)Cargo.lock'`, with `git add -N` for new files). Otherwise the
"already applied?" check fails and the next build stops at the patch step. This bit several times.

`flake.lock` is not committed: it would pin a local PureDarwin path. Pass `--override-input puredarwin ...` and nix writes one.

## Staging and booting (QEMU virt)

```sh
# 1. a disk image: copy a PureDarwin arm64 desktop image (GPT, ext4 root) and add the bundle
scripts/stage-image.sh out-arm64 pd-cosmic.img              # Linux + sudo; COSMIC_AUTOSTART_CMD=cosmic-term by default

# or, with the OrbStack machine from above, from the Mac:
RUN_DIR=$PWD scripts/virt/orbstack-restage.sh               # pristine image -> pd-cosmic.img in RUN_DIR

# 2. boot (snapshot mode: the image is never modified)
QEMU=/path/to/qemu-system-aarch64 RUN_DIR=$PWD scripts/virt/run-virt.sh

# 3. drive it from the host: serial shell, screenshots, quit
scripts/virt/qemu-console.py run 'ps aux | grep cosmic'
scripts/virt/qemu-console.py shot out.png
scripts/virt/qemu-console.py quit
```

QEMU needs HVF. On macOS 27 that meant QEMU 11.1.3 with `qemu-11.1.3-hvf-macos27.patch`. `run-virt.sh` takes `GUEST_W`,
`GUEST_H` (virtio-gpu size, default 1512x982) and `DISPLAY_MODE` (default `cocoa,full-screen=on,zoom-to-fit=on`; with
`zoom-to-fit` the guest is told the window size, so it comes up at the display's native pixel size).

The desktop is up roughly a minute after QEMU starts. `cosmic-comp` picks output scale 2 for
outputs 2400 pixels or wider; `COSMIC_OUTPUT_SCALE` overrides it.

## What had to change

| Symptom | Cause | Fix |
|---|---|---|
| Flake did not evaluate or build on arm64 | hardcoded `x86_64-linux`, a path to the author's machine, `pd.x86_64.*` | per-arch `mkTarget`, `pd.arm64`, `puredarwin` as an overridable input; host `stdenv.cc` for build scripts |
| `libsystemd` fails (`memfd`, `mq_attr`) | cosmic-comp's default `systemd` feature, Linux only | `--no-default-features` |
| `wayland-sys`: `memoffset` not found | `wayland-rs.patch` uses `once_cell`/`memoffset` without declaring them | `patches/wayland-rs-sys-deps.patch` |
| libcosmic apps: `cosmic_protocols::panel_applet` missing; `context_drawer` type errors | app lockfiles pin older `cosmic-protocols` and `cosmic-files` than the vendored libcosmic | repin `cosmic-protocols` before building; `cosmic-term` takes `cosmic-files` from `src/cosmic-files` |
| `gettext-sys` C build fails | locks pin 0.27.0, so `vendor/gettext-sys` (0.27.1) is unused | `cargo update -p gettext-sys` before each build |
| cosmic-comp: `failed to open drm device /dev/dri/card0` | the image has no DRM node | PDGOP scanout |
| Pointer and keyboard dead | no `DeviceAdded` events | announce both devices |
| `libdisplay-info.3.dylib` not found | built by Nix, never shipped | bundled in `out-arm64/lib` |
| D-Bus errors everywhere | the image ships no dbus | bundled `dbus-daemon`, `dbus-uuidgen`, `session.conf`; session bus started by `start-cosmic-pd` |
| Guest 640x400 | QEMU Cocoa `zoom-to-fit=on` reports its initial 640x400 window to virtio-gpu | see `DISPLAY_MODE` above |
| Dock icons appear and vanish | applets segfaulting in a loop, see next section | `notify` on kqueue |

### Dock stability

PureDarwin's kernel allows about eight `/dev/fsevents` watchers system-wide. Every COSMIC process opens several through the
`notify` crate to watch its config, so later ones are refused (`fsevents: too many watchers!` on the console) and `fsevent-sys`
dereferences the failure. The panel respawns the dead applet, which dies again. The fix is `notify`'s `macos_kqueue` feature,
which has no such limit: set in `vendor/libcosmic/cosmic-config` (everything built on libcosmic), and in the manifests of
`cosmic-comp`, `cosmic-bg` and `cosmic-panel`, which take `cosmic-config` from upstream git instead. After this the segfaults
and the watcher messages are gone and the dock is stable at rest.

A second failure remained: hovering a panel button (launcher, workspaces, applications) panics the applet with `no view for
window Id(2)`. Cause: libcosmic renders surface-action popups, such as the hover tooltip, from `Cosmic::view`, but that lookup was
gated on `target_os = "linux"`, so on this target tooltips fall through to the default `view_window`, which panics. The gate is
relaxed in `vendor/libcosmic/src/app/cosmic.rs` (`libcosmic.patch`) and the apps are rebuilt with it, **but that build had not
been booted when these notes were written.** Treat the hover flicker as fixed in source, unverified at runtime.

## Troubleshooting

- **Guest kernel panics with `Ticket spinlock ... timeout` in `lck_ticket_lock` (via `thread_setrun`).** Host CPU starvation:
  with every host core busy, a vCPU that holds the scheduler's processor-set lock is descheduled for more than the ~125 ms limit.
  It happened with a 9-core cargo build running beside a 4-vCPU guest. Build with `CARGO_BUILD_JOBS=2` or 3 at low priority, or
  stop the guest first.
- **`No space left on device` during a build.** The cargo target directory reaches 15 GB. The OrbStack disk lives on the Mac's
  disk, so a full Mac means a full VM.
- **Text shows as boxes in the title bar.** Missing font on a minimal image; the Argon image has one.
- **`Error when creating sealed keymap file`.** Harmless: smithay falls back to a temp file.
- **`failed to connect to launchd:env=DBUS_LAUNCHD_SESSION_BUS_SOCKET` for the system bus.** Harmless: there is no system bus.

## Files

```
flake.nix                      per-arch build, arm64 toolchain wrapper, PDGOP, dbus bundling, patch application
patches/*.patch                the original x86 patches plus the arm64 changes (cosmic-comp.patch carries the backend)
scripts/start-cosmic-pd        session script (dbus, compositor, bg, panel, notifications, autostart app)
scripts/stage-image.sh         bundle -> disk image (GPT with an ext4 root, or a bare ext4 root)
scripts/virt/run-virt.sh       QEMU virt + HVF launcher with serial and QMP sockets
scripts/virt/qemu-console.py   serial shell, screenshots through QMP, quit
scripts/virt/orbstack-restage.sh   rebuild the image through an OrbStack machine
scripts/make-m1-root.sh        ramdisk root for the M1 darwin-vm, see M1-DARWIN-VM.md
scripts/m1/                    the qemu-sptm framebuffer patch, M1 launcher and console
```
