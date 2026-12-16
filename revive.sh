#!/bin/sh
# bring the phone from Odin mode (or a fresh crash) back to lk2nd fastboot
cd /private/tmp/claude-501/s/241996676187/scratchpad
for i in 1 2 3 4 5 6; do
  if ioreg -p IOUSB -l -w0 | grep -q '"idProduct" = 26717'; then ./usbreset 04e8 685d >/dev/null; sleep 2; timeout 25 heimdall-src/build/bin/heimdall print-pit >/dev/null 2>&1; fi
  for j in $(seq 1 15); do timeout 3 fastboot devices 2>/dev/null | grep -q fastboot && { echo up; exit 0; }; sleep 1; done
done
echo "no fastboot"; exit 1
