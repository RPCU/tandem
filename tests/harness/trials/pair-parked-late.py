"""Stories written by hand: the scenario as it should go, and each fault it is
for. FAKEGAME_TREE: the worktree whose scenarios are tried."""
import sys; sys.path.insert(0,__file__.rsplit("/", 2)[0])
import stage
S="[script] street list: "
V=("Vehicle.v_utility4_thorton_mackinaw_judy","-905.00 1885.00 36.10"); G=("Vehicle.v_standard25_thorton_colby_pickup","-922.00 1870.00 36.10")
def row(k,c,at=None): 
    at=at or c[1]
    return f"own {c[0]} at {at} unshared (not yet) v 0 0 entity 77" if k=="own" else f"{k} {c[0]} default at {at} yaw 0 flags 0 off 0.1 v 0 0 lamps 0 wreck 0 detached 0 seats 0"
def block(w,rows): return [[w,l,.02+.001*i,"real"] for i,l in enumerate([S+"our V at -915 1879.5 36.19"]+[S+r for r in rows]+[S+f"{len(rows)} vehicle(s), {len(rows)} with a body, 0 of our own unshared within 150 m"])]
ONE=[row("11 proxy",V),row("12 proxy",G)]; TWO=ONE+[row("own",V,"-904.20 1885.40 36.12")]
def story(l1,l2,taken=1,there="-912.0 1879.5 36.2 0",ours=(row("11 ours",V),row("12 ours",G))):
    t=[["b","[script] street: vehicle 11 Vehicle.x: our own copy of it streamed in: its body now, the one we spawned gone",1.0,"real"]]*taken
    return {"games":["a","b"],"answers":{"b:position":[there]},"says":{"a:street list":block("a",list(ours)),**{f"b:street list#{n}":(t[:] if n==1 else [])+block("b",[row("11 proxy",V).replace("default at","no body at")] if n<4 else l1) for n in range(1,16)},"b:street list#16":block("b",l2)}}
bad=0
for n,s,ok,st in (("as mended",story(ONE,ONE),1,0),("one on its way out at the first list",story(TWO,ONE),1,0),("the old fault: the van twice",story(TWO,TWO,0),0,0),
  ("mended line, still twice",story(TWO,TWO),0,0),("its own came first: no verdict",story(ONE,ONE,0),0,1),("the partner never came back",story(ONE,ONE,there="-1158 2014 12 0"),0,1),("no car of ours there",story(ONE,ONE,ours=()),0,1)):
    r=stage.run("pair-parked-late",s,limit=200); got=r.status==0; staging='STAGING FAILED' in r.output; good=got==bool(ok) and staging==bool(st); bad+=not good
    print(f"{'ok  ' if good else 'BAD '} {n:40} {'PASS' if got else ('STAGING ' if staging else '')+'FAIL: '+r.why()[:140]}  [{next((l.strip()[:150] for l in r.output.splitlines() if "without a body" in l),"")}]",flush=True)
print("finished",bad)
