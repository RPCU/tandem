import collections,re,sys
for name,path in zip(sys.argv[1::2],sys.argv[2::2]):
    took=collections.defaultdict(list); start={}; never=0
    for line in open(path,errors="replace"):
        m=re.search(r"\[\s*([0-9.]+)\] (guest \d+): sim: (.*)",line)
        if "sim-fuzz: seed" in line: start={}
        if not m: continue
        at,who,what=float(m[1]),m[2],m[3]
        if what.startswith("joining as"):
            b=re.search(r"a bad link: (\d+ ms, \d+% lost)",what); start[who]=(at,b[1] if b else "clean")
        elif what.startswith("in the session") and who in start:
            t,l=start.pop(who); took[l].append((at-t)%100)
    for l,a in sorted(took.items()):
        a.sort(); n=len(a); print(f"{name:8} {l:16} {n:5} joins: median {a[n//2]:.2f} s, 90% {a[n*9//10]:.2f}, 99% {a[n*99//100]:.2f}, longest {a[-1]:.2f}; over 1 s {sum(x>1 for x in a)} ({100*sum(x>1 for x in a)/n:.1f}%)")
