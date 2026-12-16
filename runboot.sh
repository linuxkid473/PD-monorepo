#!/bin/bash
# usage: runboot.sh image outlog [maxwait]  - RAM-boot an image via lk2nd, wait for the phone to come back, dump the ram log (copy 0)
cd /private/tmp/claude-501/s/241996676187/scratchpad
IMG=$1; OUT=$2; MAXW=${3:-70}; BASE=0xa9000000
./usbreset 18d1 d00d >/dev/null 2>&1; sleep 1
timeout 4 fastboot devices | grep -q fastboot || ./revive.sh >/dev/null
timeout 6 fastboot oem debug writel $((0xb017008)) 0 >/dev/null 2>&1
timeout 30 fastboot boot $IMG 2>&1 | tail -1
t0=$(date +%s)
for i in $(seq 1 $MAXW); do sleep 1; ioreg -p IOUSB -l -w0 | grep -E '"idProduct"' | tr -s ' ' | grep -q . && { echo "usb back after $(( $(date +%s)-t0 ))s: $(ioreg -p IOUSB -l -w0 | grep -E '"idProduct"' | tr -s ' ')"; break; }; done
sleep 2
timeout 6 fastboot oem debug writel $((0xb017008)) 0 >/dev/null 2>&1
n=$(timeout 6 fastboot oem debug readl $((BASE+4)) 2>&1 | grep -o "0x[0-9a-f]*"); echo head=$n
python3 readlog.py $((BASE+16)) $(( ($n + 24) & ~7 )) $OUT
