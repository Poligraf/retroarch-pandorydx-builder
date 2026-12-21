import struct, re, sys
class Elf:
    def __init__(s, path):
        s.d = open(path,'rb').read(); d = s.d
        phoff, = struct.unpack_from('<I', d, 0x1c); phentsize, phnum = struct.unpack_from('<HH', d, 0x2a)
        s.seg = []
        for i in range(phnum):
            t, off, va, pa, fsz, msz, fl, al = struct.unpack_from('<8I', d, phoff + i*phentsize)
            if t == 1: s.seg.append((va, off, fsz, msz, fl))
    def off(s, va):
        for v, o, fsz, msz, fl in s.seg:
            if v <= va < v + fsz: return o + va - v
        return None
    def isx(s, va):
        return any(v <= va < v+msz and fl & 1 for v,o,fsz,msz,fl in s.seg)
    def cstr(s, va, maxn=200):
        o = s.off(va)
        if o is None: return None
        e = s.d.find(b'\0', o, o+maxn)
        if e < 0: return None
        try: return s.d[o:e].decode('latin1')
        except: return None
    def u32(s, va):
        o = s.off(va); return struct.unpack_from('<I', s.d, o)[0] if o is not None else None
    def drivers(s):
        out = {}
        for v, o, fsz, msz, fl in s.seg:
            if fl & 1: continue
            for p in range(o, o + fsz - 144, 4):
                w = struct.unpack_from('<36I', s.d, p)
                n = s.cstr(w[0], 24)
                if not n or not re.fullmatch(r'[a-z0-9_]{2,20}', n): continue
                par = s.cstr(w[1], 24) if w[1] else ''
                if par is None or (par and not re.fullmatch(r'[a-z0-9_]{2,20}', par)): continue
                dt = s.cstr(w[4], 8)
                if not dt or not re.fullmatch(r'\d{4}', dt): continue
                full = s.cstr(w[5], 200)
                if not full or len(full) < 2: continue
                if not (s.isx(w[19]) and s.isx(w[25])): continue
                va = v + p - o
                out[n] = dict(va=va, name=n, parent=par, board=s.cstr(w[2],24) if w[2] else '', sample=s.cstr(w[3],24) if w[3] else '',
                    date=dt, full=full, comment=s.cstr(w[6],200) if w[6] else '', manuf=s.cstr(w[7],120) if w[7] else '', system=s.cstr(w[8],120) if w[8] else '',
                    flags=w[13], players=w[14], hw=w[15], genre=w[16], family=w[17], zipname=w[18], rominfo=w[19], romname=w[20], sampleinfo=w[21], samplename=w[22],
                    input=w[23], dip=w[24], init=w[25], exit=w[26], frame=w[27], redraw=w[28], scan=w[29], recalc=w[30], npal=w[31], W=w[32], H=w[33], xa=w[34], ya=w[35])
        return out
if __name__ == '__main__':
    e = Elf(sys.argv[1]); d = e.drivers(); print(len(d))
