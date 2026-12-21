import pickle, os, re, sys, collections, struct
import bd, src, roms
st, ou = pickle.load(open('drv.pkl','rb')); S = src.load(); E = roms.E
F=['zipname','sampleinfo','samplename','input','dip','init','exit','frame','redraw','scan','recalc']
IDX=dict(zipname=18,sampleinfo=21,samplename=22,input=23,dip=24,init=25,exit=26,frame=27,redraw=28,scan=29,recalc=30)
mp=collections.defaultdict(collections.Counter); fmp=collections.defaultdict(collections.Counter)
for n in set(st)&set(ou):
    if n not in S: continue
    for f in F:
        mp[(f,st[n][f])][S[n]['toks'][IDX[f]]]+=1; fmp[(f,st[n][f])][S[n]['file'].split('/src/')[1]]+=1
CARD=sys.argv[1] if len(sys.argv)>1 else '/run/media/raboten/36E1-4326/roms'
card=set(f[:-4] for f in os.listdir(CARD) if f.endswith('.zip'))
def resolve(d):
    r={}
    for f in F:
        if d[f]==0 and f in('zipname','sampleinfo','samplename'): r[f]='NULL'; continue
        c=mp.get((f,d[f]))
        if not c: return None
        r[f]=c.most_common(1)[0][0]
    files=set(fmp[(f,d[f])].most_common(1)[0][0] for f in('init','exit','frame','input','dip') if (f,d[f]) in fmp)
    return r, files
BIOS=roms.cands(st['mslug3']['rominfo'])[0][0]
def esc(s):
    o=''
    for ch in s:
        c=ord(ch)
        if ch=='"': o+='\\"'
        elif ch=='\\': o+='\\\\'
        elif 32<=c<127: o+=ch
        else: o+='\\%03o'%c
    return o
def rawstr(va):
    o=E.off(va); e=E.d.find(b'\0',o); dbl = E.d[e+1:e+2]==b'\0'
    return dbl
def q(s,dbl=False): return 'NULL' if s in (None,'') else '"%s%s"'%(esc(s),'\\0' if dbl else '')
def build(sel):
    out=[]; entries=[]; skipped=[]
    for n in sel:
        d=st[n]; rr=resolve(d)
        if not rr: skipped.append((n,'unresolved pointers')); continue
        r,files=rr
        if files!={'burn/drv/neogeo/d_neogeo.cpp'}: skipped.append((n,'other family %s'%files)); continue
        cs=[c for c in roms.cands(d['rominfo']) if c[0]!=BIOS]
        if not cs or cs[0][1] is None: skipped.append((n,'no rom array decoded')); continue
        start,cnt=cs[0][0],cs[0][1]+1
        if E.off(start) is None or E.off(start+cnt*112-1) is None: skipped.append((n,'array outside file')); continue
        recs=roms.records(start,cnt)
        if any((not re.fullmatch(r'[ -~]{0,99}',x[0])) for x in recs) or not recs[0][0]: skipped.append((n,'bad records')); continue
        par=d['parent']
        if par and par not in ou and par not in sel: skipped.append((n,'parent %s missing'%par)); continue
        pid='pdx_'+n
        L=['static struct BurnRomInfo %sRomDesc[] = {'%pid]
        for nm,ln,crc,ty in recs: L.append('\t{ "%s", 0x%06x, 0x%08x, 0x%x },'%(esc(nm),ln,crc,ty))
        L+=['};','','STDROMPICKEXT(%s, %s, neogeo)'%(pid,pid),'STD_ROM_FN(%s)'%pid,'']
        full=d['full']; dbl=rawstr(E.cstr and 0) if False else False
        # full name: keep a trailing double NUL if the stock string has one
        vaf=E.u32(d['va']+5*4); dbl=rawstr(vaf)
        L+=['struct BurnDriver BurnDrv%s = {'%pid,
            '\t%s, %s, %s, NULL, %s, %s, %s, %s, %s,'%(q(n),q(par),q(d['board']),q(d['date']),q(full,dbl),q(d['comment']),q(d['manuf']),q(d['system'])),
            '\tNULL, NULL, NULL, NULL, 0x%x, %d, 0x%x, 0x%x, 0x%x,'%(d['flags'],d['players'],d['hw'],d['genre'],d['family']),
            '\t%s, %sRomInfo, %sRomName, %s, %s, %s, %s,'%(r['zipname'],pid,pid,r['sampleinfo'],r['samplename'],r['input'],r['dip']),
            '\t%s, %s, %s, %s, %s, %s,'%(r['init'],r['exit'],r['frame'],r['redraw'],r['scan'],r['recalc']),
            '\t0x%x, %d, %d, %d, %d'%(d['npal'],d['W'],d['H'],d['xa'],d['ya']),'};','']
        out.append('\n'.join(L)); entries.append((n,pid,full,d['full']))
    return out,entries,skipped
if __name__=='__main__':
    only=sorted(set(st)-set(ou)); sel=[n for n in only if n in card]
    out,entries,skipped=build(sel)
    print('selected',len(sel),'generated',len(entries),'skipped',len(skipped)); print(collections.Counter(s[1] for s in skipped).most_common(6))
    pickle.dump((out,entries,skipped),open('gen.pkl','wb'))
