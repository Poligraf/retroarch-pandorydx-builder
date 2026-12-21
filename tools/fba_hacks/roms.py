import re, subprocess, struct, pickle, bd
T='/opt/pandorydx/existing_toolchain_gcc_6.3.1_linaro/bin/arm-linux-gnueabihf-objdump'
E=bd.Elf('stock.so')
def cands(addr, span=0x160):
    out=subprocess.run([T,'-d','--start-address=%#x'%addr,'--stop-address=%#x'%(addr+span),'stock.so'],capture_output=True,text=True).stdout
    regs={}; lastcmp=None; res=[]
    for ln in out.splitlines():
        m=re.match(r'\s*([0-9a-f]+):\s+([0-9a-f]{8})\s+(\S+)\s*(.*)',ln)
        if not m: continue
        a=int(m.group(1),16); op=m.group(3); args=m.group(4).split(';')[0].strip()
        if op=='cmp' and args.startswith('r1, #'): lastcmp=int(args.split('#')[1].split()[0],0)
        elif op=='ldr':
            mm=re.match(r'(r\d+), \[pc, #(\d+)\]',args)
            if mm: regs[mm.group(1)]=E.u32(a+8+int(mm.group(2)))
        elif op=='add':
            mm=re.match(r'(r\d+), pc, (r\d+)$',args)
            if mm and regs.get(mm.group(2)) is not None: regs[mm.group(1)]=(regs[mm.group(2)]+a+8)&0xffffffff
            mm=re.match(r'(r\d+), (r\d+), #(\d+)',args)
            if mm and mm.group(1)==mm.group(2) and regs.get(mm.group(1)) is not None: regs[mm.group(1)]+=int(mm.group(3))
        elif op=='sub':
            mm=re.match(r'(r\d+), (r\d+), #(\d+)',args)
            if mm and mm.group(1)==mm.group(2) and regs.get(mm.group(1)) is not None: regs[mm.group(1)]-=int(mm.group(3))
        elif op=='mla':
            mm=re.match(r'r1, r0, r1, (r\d+)',args)
            if mm and regs.get(mm.group(1)) is not None: res.append((regs[mm.group(1)],lastcmp))
    return res
def records(start,n):
    out=[]
    for i in range(n):
        o=E.off(start+i*112)
        name=E.d[o:o+100].split(b'\0')[0].decode('latin1'); ln,crc,ty=struct.unpack_from('<III',E.d,o+100); out.append((name,ln,crc,ty))
    return out
if __name__=='__main__':
    st,ou=pickle.load(open('drv.pkl','rb'))
    for n in ['mslug3','mslug4nd']:
        c=cands(st[n]['rominfo']); print(n,[(hex(s),k) for s,k in c])
    c=cands(st['mslug4nd']['rominfo']); 
    for s,k in c:
        if k!=30:
            for r in records(s,k+1): print(r[0],hex(r[1]),hex(r[2]),hex(r[3]))
