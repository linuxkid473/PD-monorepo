#!/usr/bin/env python3
"""m1-console.py: scripted access to run-pd-m1-sock.sh's serial console.
   m1-console.py run 'cmd' [QUIET_SECONDS]   send a command line, print output until QUIET seconds of silence
   m1-console.py read [SECONDS]              print console output for SECONDS
   m1-console.py quit                        kill the guest (SIGTERM to the qemu on m1.sock)"""
import os, select, socket, subprocess, sys, time
SOCK = os.path.join(os.environ.get("DARWIN_VM", os.getcwd()), "m1.sock")
def drain(s, quiet, maxtotal=300):
    out=b""; t0=last=time.time()
    while time.time()-last<quiet and time.time()-t0<maxtotal:
        r,_,_=select.select([s],[],[],0.3)
        if r:
            d=s.recv(65536)
            if not d: break
            out+=d; last=time.time()
    return out.decode("utf8","replace")
def conn():
    s=socket.socket(socket.AF_UNIX); s.connect(SOCK); return s
a=sys.argv[1:]
if a and a[0]=="run":
    s=conn(); drain(s,0.5,2); s.sendall(a[1].encode()+b"\r"); print(drain(s,float(a[2]) if len(a)>2 else 5),end="")
elif a and a[0]=="read":
    print(drain(conn(),float(a[1]) if len(a)>1 else 5,float(a[1]) if len(a)>1 else 5),end="")
elif a and a[0]=="quit":
    subprocess.run(["pkill","-f","run-pd-m1-sock|qemu-system-aarch64.*m1.sock"])
else: print(__doc__)
