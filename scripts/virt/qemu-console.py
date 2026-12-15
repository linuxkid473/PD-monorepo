#!/usr/bin/env python3
"""qemu-console.py: talk to the guest serial console of boot-cosmic.sh, and screenshot via QMP.

  qemu-console.py read [SECONDS]        print what the console emits for SECONDS (default 5)
  qemu-console.py run 'cmd' [SECONDS]   send a command line, print output until SECONDS of quiet (default 4)
  qemu-console.py shot OUT.png          QMP screendump of the guest display as PNG
  qemu-console.py quit                  ask QEMU to quit
"""
import json, os, select, socket, subprocess, sys, time

HERE = os.environ.get("RUN_DIR", os.getcwd())
SER = os.path.join(HERE, "cosmic.serial.sock")
QMP = os.path.join(HERE, "cosmic.qmp.sock")


def drain(sock, quiet, maxtotal=120):
    out = b""
    start = last = time.time()
    while time.time() - last < quiet and time.time() - start < maxtotal:
        r, _, _ = select.select([sock], [], [], 0.3)
        if r:
            d = sock.recv(65536)
            if not d:
                break
            out += d
            last = time.time()
    return out.decode("utf8", "replace")


def serial():
    s = socket.socket(socket.AF_UNIX)
    s.connect(SER)
    return s


def qmp(cmd, **args):
    s = socket.socket(socket.AF_UNIX)
    s.connect(QMP)
    f = s.makefile("rw")
    f.readline()
    f.write(json.dumps({"execute": "qmp_capabilities"}) + "\n"); f.flush(); f.readline()
    f.write(json.dumps({"execute": cmd, "arguments": args}) + "\n"); f.flush()
    while True:
        line = f.readline()
        if not line:
            return None
        msg = json.loads(line)
        if "return" in msg or "error" in msg:
            return msg


def main():
    a = sys.argv[1:]
    if not a:
        print(__doc__); return
    if a[0] == "read":
        print(drain(serial(), float(a[1]) if len(a) > 1 else 5, maxtotal=float(a[1]) if len(a) > 1 else 5), end="")
    elif a[0] == "run":
        s = serial()
        drain(s, 0.5, 2)
        s.sendall(a[1].encode() + b"\r")
        print(drain(s, float(a[2]) if len(a) > 2 else 4), end="")
    elif a[0] == "shot":
        ppm = a[1] + ".ppm"
        r = qmp("screendump", filename=ppm)
        if "error" in r:
            print(r); sys.exit(1)
        time.sleep(0.5)
        subprocess.run(["sips", "-s", "format", "png", ppm, "--out", a[1]], stdout=subprocess.DEVNULL, check=True)
        os.remove(ppm)
        print(a[1])
    elif a[0] == "quit":
        print(qmp("quit"))


main()
