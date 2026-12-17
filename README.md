# PD monorepo

One repository for all of my PureDarwin (PD) work. Each project lives on its own branch, with the project at the root of that branch. `main` only holds this index.

| Branch | What it is |
| --- | --- |
| `PD-m1` | Workspace files for the M1 work (`CLAUDE.md`, `.gitignore`) |
| `PD-j2pro` | PureDarwin on the Samsung Galaxy J2 Pro 2018 (MSM8917), from the phone's eMMC |
| `PD-boot-test` | m1n1 test build and ESP install/restore scripts for the MacBook Pro 14" M2 Pro (t6020) |
| `PD-qemu` | QEMU 11.1.3 HVF and SPTM patches, device-tree fixup and run script for PD on M1 |
| `PD-stage` | Stage patches, `el2_drop.S` and notices for the M2 Pro (t6020) |
| `PD-run` | Boot and restage launch scripts |
| `PD-PureDarwin` | PureDarwin itself (branch `j2-board-port`) |
| `PD-m1n1` | m1n1 bootloader (upstream `main`) |
| `PD-siliconforest` | SiliconForest, an open OS on Darwin for Apple silicon |
| `PD-cosmic` | pd-cosmic, COSMIC desktop port for PureDarwin x86_64 (`main`) |
| `PD-arm-COSMIC` | pd-cosmic `arm64-port` branch |

Check out a project with `git switch PD-<name>`.

Each branch has its own history. Branches do not share commits, so do not merge them into each other.

Build binaries (images, kernels, firmware blobs) are not tracked. Each branch's `.gitignore` excludes them.
