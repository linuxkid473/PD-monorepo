stage/m1n1-stage: omacom/m1n1 @121fcbf (m1n1, Asahi Linux Contributors) + files copied from
SiliconForest integrations/siliconforest/m1-native-boot (MIT): b1/src/pdsf*.c/h, el2_drop.S,
b1/patches/0001, b1/pdsf_pack.py. Local changes: T6020 chip check, secondary-core limit,
ACTLR_EL12 selection for Blizzard-and-later cores, ack area 192 bytes, 8 s pause.
Kernel: PureDarwin (local commits in the build VM: boards t6020 -> xnu machine T6000).
