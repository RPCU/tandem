"""Stories written by hand: the scenario as it should go, and each fault it is
for. FAKEGAME_TREE: the worktree whose scenarios are tried."""
import sys; sys.path.insert(0,__file__.rsplit("/", 2)[0])
import stage
S="[script] "
def story(back="true",seat_after=0.25,frames=True,mounted="none"):
    j=[["a","tandem-peer joined (player 2, body 2)",1],["a",S+"player 2: seated in seat_front_left of player 2's car",3],["a",S+"player 2: on foot",14]]
    if back: j.append(["a",S+"player 2: on foot again, movement controller back (%s)"%back,14.6])
    if frames: j+=[["a","puppet 2: 150 frames, body (-903.0, 1879.5, 36.2) 0.04 m from target, speed 0.0 m/s, gait 0, ground, 0 teleports",t] for t in (20,25,30,35)]
    r=[["a",S+"vehicle reseat: player 2",.02],["a",S+"player 2: seated in seat_front_left of player 2's car",seat_after]]
    says={"a:vehicle reseat":r,"a:vehicle clear":[["a","vehicle clear: done",.1]]}
    for k in range(1,7): says[f":peer join#{k}"]=j
    return {"games":["a","b"],"answers":{"a:mounted puppet":[mounted]},"says":{k:[e+["real"] for e in v] for k,v in says.items()}}
bad=0
for name,k,ok in (("as mended",{},True),("the old fault: no controller back",dict(back=None,frames=False),False),("the engine refused it",dict(back="false",frames=False),False),
   ("back by the log, the body never led",dict(frames=False),False),("still in a seat",dict(mounted="Vehicle.v_standard2_archer_hella_player seat_front_left 77"),False),
   ("never out of its seat as it gets out",dict(seat_after=.021),False)):
    r=stage.run("seat-exit-in-wait",story(**k),limit=200); got=r.status==0; bad+=got!=ok
    hits=[l.strip() for l in r.output.splitlines() if "round " in l]
    print(f"{'ok  ' if got==ok else 'BAD '} {name:38} {'PASS' if got else ('STAGING ' if 'STAGING FAILED' in r.output else '')+'FAIL: '+r.why()[:120]}  [{len(hits)} round(s); {hits[-1] if hits else ''}]",flush=True)
print("finished",bad)
