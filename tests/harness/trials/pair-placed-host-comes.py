"""Stories written by hand: the scenario as it should go, and each fault it is
for. FAKEGAME_TREE: the worktree whose scenarios are tried."""
import sys; sys.path.insert(0,__file__.rsplit("/", 2)[0])
import stage
S="[script] npc placed: "
P=[(126,"Character.TygerA","aa11","aa11","-1180.00 1610.00 23.00"),(127,"Character.TygerA","aa11","aa12","-1177.50 1610.00 23.00"),(131,"Character.StallKeeper","bb22","bb22","-1172.00 1606.00 23.00")]
def block(who,rows):
    out=[S+r for r in rows]; return [[who,l,.02+.001*i] for i,l in enumerate(out+[S[9:]+"" if 0 else "[script] npc placed: %d ours, %d proxies, %d own unshared within 150 m"%(sum(r.startswith("ours") for r in rows),sum(r.startswith("proxy") for r in rows),sum(r.startswith("own") for r in rows))])]
def ours(p): return "ours %d %s entry %s member %s at %s alive"%p
def proxy(p,st="alive"): return "proxy %d %s entry - member %s at %s %s"%(p[0],p[1],p[3],p[4],st)
def far(p): x,y,z=p[4].split(); return p[:4]+('%.2f %s %s'%(float(x)-3.4,y,z),)
def own(p,st): return "own 0 %s entry %s member - at %s %s"%(p[1],p[2],p[4],st)
def story(states,back,partner=None,keeper="bb22",dead=131,ledger=True,backrows=None,O=None,extra=False,P=P):
    O=O or P; partner=P if partner is None else partner
    # states: our own copies' state at the first and second look; back: the dead one's when we come back
    L=[block("a",[proxy(p) for p in P]+[own(p,s) for p in O for s in [st] if s]) for st in states]
    X=[own((0,'Character.TygerA','aa11','-','-1174.00 1612.00 23.00'),'shown')] if extra else []
    L=[block('a',[proxy(p) for p in P]+[own(p,s) for p in O for s in [st] if s]+X) for st in states]
    third=X+(backrows if backrows is not None else [proxy(p) for p in P if p[0]!=dead]+[own(p,"hidden") for p in P if p[0]!=dead]+([own(next(q for q in O if q[0]==dead),back)] if back else []))
    says={"b:npc placed":block("b",[ours(p) for p in partner]),"a:npc placed#1":L[0],"a:npc placed#2":L[1],"a:npc placed#3":block("a",third),
      "b:vendor near":[["b","[script] vendor: near Stall record Character.StallKeeper entity %s at -1172.00 1606.00 23.00 (3.0 m, placed true, spared false)"%keeper,.1]] if keeper else [],
      "a:npc punch 0 npc %d"%dead:[["a","[script] npc punch: %d lethal"%dead,.1],["b","npcs: %d died (killer: player 1)"%dead,.4]]+([["a","ledger: placed npc UNKNOWN: 0xBB22 died in player 2's game: our copy is kept out of our world",.6]] if ledger else [])}
    return {"games":["a","b"],"answers":{},"says":{k:[e+["real"] for e in v] for k,v in says.items()}}
H,Sh=("hidden",)*2,("shown",)*2
bad=0
for name,s,ok in [c for c in (("as mended",story(H,"hidden"),True),("mended, no stall keeper there",story(H,None,keeper=None,dead=131),True),
  ("one on its way out at the first look",story(("shown","hidden"),"hidden"),True),
  ("the old fault: two of each for good",story(Sh,"hidden"),False),("the dead one stands again",story(H,"shown"),False),
  ("a double 3.4 m from its proxy",story(Sh,"hidden",O=[far(p) for p in P]),False),
  ("the dead one again, 3.4 m off",story(H,"shown",O=[far(p) for p in P]),False),
  ("one of a gang dead, again 3.4 m off",story(H,"shown",keeper=None,dead=126,O=[far(p) for p in P[:2]],P=P[:2]),False),
  ("a third of the gang in our world only",story(H,"hidden",extra=True),True),
  ("one of a gang dead, the other standing",story(H,"hidden",keeper=None,dead=126,P=P[:2]),True),
  ("nobody placed on the partner's side",story(H,None,partner=[]),False),("our world has no copy of them",story((None,None),None),False),
  ("nobody back on our screen",story(H,None,backrows=[]),False),("the kill never reached the ledger",story(H,"hidden",ledger=False),False)) if len(sys.argv)<2 or any(w in c[0] for w in sys.argv[1:])]:
    r=stage.run("pair-placed-host-comes",s,limit=240); got=r.status==0; bad+=got!=ok
    print(f"{'ok  ' if got==ok else 'BAD '} {name:40} {'PASS' if got else ('STAGING ' if 'STAGING FAILED' in r.output else '')+'FAIL: '+r.why()[:140]}",flush=True)
print("finished",bad)
