# Handoff: get COSMIC running on the M1 darwin-vm machine

Goal: `cosmic-comp` + panel + dock + a terminal on screen in qemu-sptm's `-M darwin` (T8103) guest, with working keyboard and mouse. Background is in `docs/M1-DARWIN-VM.md` and `docs/ARM64.md`. COSMIC already works on QEMU `virt`; only the M1 machine is left.

## Where it stands

- qemu-sptm is patched with a `darwin-fb` device (`~/darwin-vm/qemu-sptm`, patch copy in `scripts/m1/qemu-sptm-darwin-fb.patch`). XNU draws the boot progress bar into the QEMU window, so the framebuffer works at boot.
- The 1.5 GB root with COSMIC is `~/darwin-vm/firmware-m1/root-cosmic.img`. It boots to launchd. `cosmic-comp` starts, then fails with `PDGOPOpen failed (5) at stage IOServiceGetMatchingService`, because no framebuffer IOKit service exists.
- Cause found: `PDArmPlatformExpert::start()` never finishes. The Apple subclass runs `initPlatformInterruptsLate()`, which calls `PDAppleAIC_init()`. That calls `getPlatform()->lookUpInterruptController(gPlatformInterruptControllerName)` inside `start()`. The lookup waits on IOResources matching, which runs on the thread that is inside `start()`, so it deadlocks. The serial log ends with `PDAppleAIC: registered, looking up the CPU controller`, then `IOKitInitializeTime: still busy after 2 s: J274AP (IOPlatformExpertDevice) busy 1`. `publishBcm283xFramebuffer()` and `startQemuRTC()` never run, so there is no `framebuffer` nub.
- The fix is already edited, not yet verified. In the build VM (`orb -m puredarwin-build`, `~/PureDarwin/src/Kernel/Extensions/PDArmPlatformExpert/`):
  - `PDArmCPU.{h,cpp}` gained `static IOCPUInterruptController *PDArmCPU::sharedInterruptController()`.
  - `PDAppleAIC.cpp` uses it instead of `lookUpInterruptController`.
  - `IOLog` trace lines are added in `PDAppleAIC.cpp` and `PDArmPlatformExpert.cpp::start()`. Keep them until it works, then remove them.
  - Originals are in `/tmp/PDAppleAIC.cpp.orig` and `/tmp/PDArmPlatformExpert.cpp.orig` in the VM. `git diff` there shows the changes.
- A rebuild with the fix finished. The result is the symlink `/home/vihaannathan/kc-t8103/kernel` in the VM. It has not been booted yet. `~/darwin-vm/firmware-m1/bootkc.trace` may still be the old traced kernel, so copy it again.

## Steps

1. Copy the new KC out of the VM:
   `orb -m puredarwin-build cat /home/vihaannathan/kc-t8103/kernel > ~/darwin-vm/firmware-m1/bootkc.trace`
2. Boot it. `run-pd-m1-sock.sh` takes `KC`, `ROOT`, `MEM` and `FB`. It logs the serial console to `~/darwin-vm/m1.log` and has a QMP socket `m1.qmp.sock`. `-s` opens a gdb stub on :1234.
   `cd ~/darwin-vm && KC=bootkc.trace ROOT=root-cosmic.img MEM=4G FB=1280x800 ./run-pd-m1-sock.sh -s`
   Add `DISPLAY_MODE=cocoa` to see the window. The default is no display.
3. Read the log with `grep -a` (it has escape bytes). Success looks like: `PDAppleAIC: up at ...`, `PDArmPlatformExpert: published framebuffer nub, 1280x800`, no `busy after` line.
4. If it still hangs, the last `PDAppleAIC:` / `PDArmPlatformExpert:` trace line names the stage. Fix that stage. If `registerInterrupt` or `enableInterrupt` blocks, move the attach into a thread as `PDArmGICController::attachThread` does.
5. If the nub exists but cosmic-comp still reports `PDGOPOpen failed`, run it from the serial shell with `RUST_BACKTRACE=1`. `PDGOPOpen` returns a stage code (`PDGOPLastErrorStage`). Check `IOGOPFramebuffer` matching against the `framebuffer` nub, and whether `/dev/fb0` exists.
6. Once the framebuffer shows COSMIC, test input. The darwin-fb device sends keyboard and tablet events to a mailbox in the framebuffer's row-0 padding (magic `0x4e494450`, protocol in `docs/M1-DARWIN-VM.md`). cosmic-comp reads it through `PdInputBackend::drain_mailbox`. Inject keys and clicks with `~/darwin-vm/m1-console.py` / QMP `input-send-event`.
7. Then remove the trace logs, update `docs/M1-DARWIN-VM.md`, and commit on `arm64-port`.

## Rebuild the boot kernelcache after any kext change

In the VM: `cd ~/PureDarwin && nix build ".#legacyPackages.aarch64-linux.kc.arm64.t8103.debug" -L -o ~/kc-t8103`. It takes about 5 minutes. Edit the working tree directly; nix includes uncommitted changes.

## Rules

- Do not push anything. Do not commit inside `~/darwin-vm` (it is a clone of upstream `jprx/darwin-vm`).
- Do not delete the user's existing images or logs. Stop only QEMU processes you started, by pid.
- Do not run heavy builds while a guest is running; the guest can kernel-panic from host CPU starvation.
- `ls` is aliased to eza on the Mac; use `/bin/ls`. `grep` on the serial log needs `-a`.
- Another session may be running `nix build` for the J2 Pro in the same VM. Leave it alone.
