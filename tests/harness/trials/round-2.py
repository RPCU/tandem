"""Stories written by hand: the scenario as it should go, and each fault it is
for. FAKEGAME_TREE: the worktree whose scenarios are tried."""
import sys; sys.path.insert(0,__file__.rsplit("/", 2)[0])
import stage, mutate
S="[script] "
def st(games,says,ans): return {"games":games,"answers":ans,"says":{k:[(e+[.1])[:3]+["real"] for e in v] for k,v in says.items()}}
def look(finds,health="100.000000",on="nothing on",x="-915.000000"): return [["a",S+f"visibility: test: at {x} 1884.500000 36.190000, 5.0 m off, health {health}, our V's view {'finds it' if finds else 'does not find it'}, {on}"]]
def absent(miss=False,gone=False,hurt="100.000000",moved=False,back=True,first=True,still="nothing on"):
    s={":peer join":[["a","tandem-peer joined (player 2, body 2)",1]],"a:npc hostile":[["a",S+"npc hostile: now hostile",2]]}
    for c in ("near","old","on","off"): s[f"a:absent {c}"]=[["a",S+f"visibility: test: absent {c}: 1 armed npc(s)"]]
    for n,l in enumerate((look(first),look(True),look(True,"40.0"),look(gone,on=still),look(False,hurt,x="-911.0" if moved else "-915.0"),look(back),look(True,"100.000000" if miss else "22.0")),1): s[f"a:absent look#{n}"]=l
    return st(["a"],s,{"a:world":["running"]})
CAR="Vehicle.v_sport2_quadra_type66_player %s 111"; L,R="seat_front_left","seat_front_right"
SLOW=S+"time: our V slowed to 0.030000, our world with it (in another V's bubble, a scanner's)"; BACK=S+"time: our V back to its own speed after 5.0 s"
def bubble(during=0.6,theirs=None,after=1.0,free=True,held=True,slows=True,second=0.4):
    theirs=during if theirs is None else theirs
    p=lambda d:f"{-900+d:.2f} 1907.00 62.10"
    def seq(dur):
        out=[]
        for v in (10,25,25): out+=[p(0),p(v),p(0),p(dur),p(0),p(v*after),p(200)]
        return out
    both=lambda g:[[g,S+"vehicle ride record: 20.0 s, started"]]
    s={"a:garage cars":[["a",S+"garage cars: ours Vehicle.v_sport2_quadra_type66_player 4.0 m from our V, said parked; copies spawned 0"]],"b:garage cars":[["b",S+"garage cars: ours Vehicle.v_sport2_quadra_type66_player 4.0 m from our V, said parked; copies spawned 0"]],
      "a:police off":[["a",S+"police: off for the test"]],"a:vehicle ride record 20":both("a"),"b:vehicle ride record 20":both("b"),
      "a:time scan 0.03 80":[["b",SLOW,.4]] if slows else [],"b:teleport -1608.11 1772.70 18.38 0":[["b",BACK,.5]]+([] if free else [["b",SLOW,3]]),
      "a:test reset":[["b",BACK,1]],"b:time scan 0.03 5":[["a",SLOW,.3],["a",BACK,5]],"a:time scan 0.03 5":[["b",SLOW,.3],["b",BACK,5]],"a:time scan 0.03 4":[["b",SLOW,.3],["b",BACK,4]]}
    s["b:teleport -915.00 1919.5 36.19 0#2"]=[["b",SLOW,1]]+([] if held else [["b",BACK,8]])
    a={"a:summons ours":["-917.00 1882.00 36.10"],"b:summons ours":["-917.00 1882.00 36.10"],"a:car player 1":seq(during),"b:car player 1":seq(theirs),"a:car player 2":[p(0),p(second)],"b:car player 2":[p(0),p(second)],
       "b:mounted player 1":[CAR%L],"a:mounted player 2":[CAR%R,"none",CAR%R,"none",CAR%R,"none",CAR%L],"b:dilation":["yes"]}
    return st(["a","b"],s,a)
def crash(ended=True,runs=True,slow="no"):
    s={"b:time scan 0.03 60":[["a",SLOW,.3]]+([["a",S+"time: player 2's bubble ended here: nothing heard of its V for a second",3],["a",BACK,3.2]] if ended else [])}
    return st(["a","b"],s,{"a:dilation":[slow],"a:world sim":["100.0","102.1","104.2","106.3","108.4"] if runs else ["100.0","101.0","102.0","102.1"]})
T={"npc-absent-armed":[("as mended",absent(),1),("still seen when out of the way",absent(gone=True),0),("a gun still drawn",absent(still="its weapon on"),0),("hurt out of the way",absent(hurt="62.0"),0),("not where it stood",absent(moved=True),0),("never back",absent(back=False),0),("our shots hit nobody: no verdict",absent(miss=True),0),("not found to begin with",absent(first=False),0)],
 "pair-scan-bubble":[("as mended",bubble(),1),("the car drives on, on both",bubble(during=20),0),("crawls on ours, drives on theirs",bubble(theirs=20),0),("does not go on after",bubble(after=0.1),0),("slowed beyond 150 m too",bubble(free=False),0),("let go while the scan holds",bubble(held=False),0),("nobody slowed",bubble(slows=False),0),("the second car not slowed",bubble(second=12),0)],
 "pair-scan-crash":[("as mended",crash(),1),("the bubble never ends",crash(ended=False),0),("our world stays slow",crash(runs=False),0),("our V stays slow",crash(slow="yes"),0)]}
bad=0
for name in sys.argv[1:]:
  for case,s,ok in T[name]:
    r=stage.run(name,s,limit=280); got=r.status==0; bad+=got!=bool(ok)
    print(f"{'ok  ' if got==bool(ok) else 'BAD '} {name:18} {case:36} {'PASS' if got else ('STAGING ' if 'STAGING FAILED' in r.output else '')+'FAIL: '+r.why()[:190]}  {next((l.strip() for l in r.output.splitlines() if l.startswith('  PASS')),'')[:160]}",flush=True)
  if name=="npc-absent-armed":
    r=stage.run(name,absent(),mutate.Dead(60),limit=280); got=r.status==0; bad+=got; print(f"{'BAD ' if got else 'ok  '} {name:18} {'the game dies on the way':36} {'PASS' if got else 'FAIL: '+r.why()[:190]}",flush=True)
print("== finished",bad)
