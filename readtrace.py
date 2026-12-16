import subprocess,re,sys
def rq(a):
    for t in range(4):
        try: r=subprocess.run(['fastboot','oem','debug','readq',str(a)],capture_output=True,text=True,timeout=8)
        except subprocess.TimeoutExpired:
            subprocess.run(['./usbreset','18d1','d00d']); continue
        m=re.search(r'0x([0-9a-f]+)',r.stderr+r.stdout)
        if m: return int(m.group(1),16)
    raise SystemExit('read fail')
base=0xa9087000
hdr=rq(base); n=hdr>>32
print('magic',hex(hdr&0xffffffff),'total',n)
vals={}
first=max(0,n-500)
rows=[]
for i in range(first,n):
    v=rq(base+8+(i%500)*8)
    rows.append((v&0xffffffff, v>>32))
prev=None
for k,(id,t) in enumerate(rows):
    d='' if prev is None else ' +%.2fms'%(((t-prev)&0xffffffff)/19200.0)
    print('%4d id=0x%x%s'%(first+k,id,d)); prev=t
