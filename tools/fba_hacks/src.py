import re, os, glob
ROOT='/opt/pandorydx/ports/retroarch/work/libretro-super/libretro-fbalpha2012/svn-current/trunk/src'
def split_top(s):
    out=[]; cur=''; depth=0; instr=False; i=0
    while i < len(s):
        c=s[i]
        if instr:
            cur+=c
            if c=='\\': cur+=s[i+1]; i+=1
            elif c=='"': instr=False
        elif c=='"': instr=True; cur+=c
        elif c in '({[': depth+=1; cur+=c
        elif c in ')}]': depth-=1; cur+=c
        elif c==',' and depth==0: out.append(cur.strip()); cur=''
        else: cur+=c
        i+=1
    if cur.strip(): out.append(cur.strip())
    return out
def strip_comments(t):
    t=re.sub(r'/\*.*?\*/','',t,flags=re.S); return re.sub(r'//[^\n]*','',t)
def load():
    res={}
    for f in glob.glob(ROOT+'/burn/drv/**/*.cpp',recursive=True):
        t=strip_comments(open(f,encoding='latin1').read())
        for m in re.finditer(r'struct\s+BurnDriver\s+BurnDrv(\w+)\s*=\s*\{',t):
            i=m.end(); depth=1; j=i
            while depth and j<len(t):
                if t[j]=='{': depth+=1
                elif t[j]=='}': depth-=1
                j+=1
            toks=split_top(t[i:j-1]); res[m.group(1)]=dict(file=f, toks=toks)
    return res
if __name__=='__main__':
    r=load(); print(len(r)); k='mslug3'; print(r[k]['file'], len(r[k]['toks'])); print(r[k]['toks'])
