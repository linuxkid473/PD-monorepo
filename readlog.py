import subprocess,sys,struct,re
base=int(sys.argv[1],0); n=int(sys.argv[2]); out=sys.argv[3]
buf=b''
for off in range(0,n,8):
    ok=False
    for t in range(4):
        try:
            r=subprocess.run(['fastboot','oem','debug','readq',str(base+off)],capture_output=True,text=True,timeout=6)
        except subprocess.TimeoutExpired:
            subprocess.run(['/private/tmp/claude-501/s/241996676187/scratchpad/usbreset','18d1','d00d']); continue
        m=re.search(r'0x([0-9a-f]+)',r.stderr+r.stdout)
        if m: ok=True; break
    if not ok: print('fail at',off); break
    buf+=struct.pack('<Q',int(m.group(1),16))
open(out,'wb').write(buf)
print('done',len(buf))
