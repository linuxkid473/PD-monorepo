# pd-cosmic

Out-of-tree port of System76's COSMIC desktop environment (GPL-3.0-only) to PureDarwin (`x86_64`).

**Experimental.** This is an early port and not a replacement for PureDarwin's default Argon/`neuswc` desktop.

## AppKit caveats

Running `cosmic-comp` replaces `neuswc` and does not run PureDarwin's menu bar or dock. AppKit applications that rely on `neuswc`/Argon-specific behavior, global menu bars, or Cocoa window management may misbehave or break under `cosmic-comp`.

## Building and installing

On a Linux `x86_64` host with Nix flakes and a PureDarwin checkout:

```sh
git submodule update --init --recursive
nix run
```

`nix run` applies `patches/*.patch` onto the submodules, cross-compiles all components, and stages the bundle into `out/` (using `CARGO_TARGET_DIR=/dev/shm/pd-cosmic-target` by default).

Copy `out/` to `/opt/cosmic` on a PureDarwin image with DRM and Wayland (`puredarwin-wayland-dev.img`), stop `neuswc`, and start the session:

```sh
launchctl unload /System/Library/LaunchDaemons/org.puredarwin.neuswc.plist 2>/dev/null || true
killall neuswc 2>/dev/null || true
COSMIC_AUTOSTART_CMD=cosmic-term /opt/cosmic/bin/start-cosmic-pd
```

## Quirks

- `cosmic-comp` renders via Mesa `libEGL.1.dylib` + `GlowRenderer` and reads back into DRM dumb buffers on `/dev/dri/card0` (no GBM zero-copy scanout, single display only, no XWayland).
- Keyboard and mouse input are polled from `/dev/usb_hid_kbd` and `/dev/usb_hid_mouse` on a 4 ms timer because those device nodes do not support `kqueue`.
- `libcosmic`/`iced` apps run on `winit-wayland` + `softbuffer` (`ICED_BACKEND=tiny-skia` over `wl_shm`).
- `libxkbcommon.0.dylib` is linked from PureDarwin's static `libxkbcommon.a` and loaded via `DYLD_LIBRARY_PATH` in `start-cosmic-pd`.
- Linux hardware-daemon applets (`audio`, `battery`, `bluetooth`, `network`, `a11y`, `osk`) and settings pages depending on `udev`/BlueZ/NetworkManager/UPower/PulseAudio are excluded.
- `cosmic-term` defaults directly to `$SHELL` or `/bin/zsh` instead of invoking `/usr/bin/login`.

## arm64

The flake also builds for `aarch64-apple-darwin`, and the result runs on PureDarwin's arm64 desktop image in QEMU's `virt`
machine. See [docs/ARM64.md](docs/ARM64.md) for building, booting, the changes it took and what is known to be broken.
`nix run .#arm64` builds it; `nix run` alone builds for the host architecture.

The M1 `darwin-vm` virtual machine is not working yet: [docs/M1-DARWIN-VM.md](docs/M1-DARWIN-VM.md) has what was built for it
(a framebuffer and an input mailbox in qemu-sptm, a ramdisk root builder) and where it stopped.
