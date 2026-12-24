"""Stories written by hand: the scenario as it should go, and each fault it is
for. FAKEGAME_TREE: the worktree whose scenarios are tried."""
import sys,threading,time,glob; sys.path.insert(0,__file__.rsplit("/", 2)[0])
import stage
S="[script] "
def story(extra=(),twice=False,late=None):
    j=[["a","tandem-peer joined (player 2, body 2)",1],["peer","sim: in the session as player 2",1]]+list(extra)
    rows=[S+"street list: our V at 0 0 0",S+"street list: 11 proxy Vehicle.x d at 10 20 5.0"]+([S+"street list: own Vehicle.x at 10.1 20 6.0 unshared (x)"] if twice else [])+[S+"street list: 2 vehicle(s), 2 with a body"]
    end=[["peer","sim summary: chaos (guest), 3 session(s), 0 violation(s), 0 hint(s), 0 failed",600]]
    return {"games":["a"],"answers":{},"says":{k:[e+["real"] for e in v] for k,v in {":peer sim#1":j+end,"a:street list":[["a",r,.02+i*.001] for i,r in enumerate(rows)]}.items()}}
C=lambda n,t:["a",f"record watch, Items.Preset_Pulsar_Neon: strong {n} weak 3",t]
seat=["a",S+"player 2: seated in seat_front_left of player 2's car",100]; foot=["a",S+"player 2: on foot",120]
bad=0
for n,s,ok,mut in (("quiet",story([C(4,50),C(9,51)]),1,None),("a freed record at 5 min",story([C(4,50),C(2255047960,300),C(1,301)]),0,None),
  ("no controller back",story([seat,foot]),0,None),("the controller back",story([seat,foot,["a",S+"player 2: on foot again, movement controller back (true)",122]]),1,None),("a car twice",story(twice=True),0,None)):
    r=stage.run("soak-host",s,limit=280); got=r.status==0; bad+=got!=bool(ok)
    print(f"{'ok  ' if got==bool(ok) else 'BAD '} {n:28} {'PASS' if got else 'FAIL: '+r.why()[:170]}",flush=True)
    for l in r.output.splitlines():
        if "watch:" in l or "soaked" in l: print("      ",l.strip()[:170])
# Asked to give way while it soaks.
stop=[0]
def ask():
    while not stop[0]:
        for d in glob.glob(str(stage.SHARED)+"/soak-host-*/tree/.cache/instances/fake-a/peer.log")+glob.glob(str(stage.SHARED)+"/soak-host-*/tree/.cache/peer.log"):
            time.sleep(3); open(d.replace("peer.log","soak.stop"),"w").close(); return
        time.sleep(.2)
t=threading.Thread(target=ask); t.start()
r=stage.run("soak-host",story([C(4,50)]),limit=200); stop[0]=1
print("asked to give way:",r.status,r.why()[:200]); [print("      ",l.strip()[:170]) for l in r.output.splitlines() if "watch:" in l or "soaked" in l]
print("== finished",bad)
