"""Stories written by hand: the scenario as it should go, and each fault it is
for. FAKEGAME_TREE: the worktree whose scenarios are tried."""
import sys; sys.path.insert(0,__file__.rsplit("/", 2)[0])
import stage
S="[script] "
OWN="Vehicle.v_sport2_quadra_type66_player %s 111"; HIS="Vehicle.v_standard2_archer_hella_player %s 222"
L,R="seat_front_left","seat_front_right"
def story(own,his,refused=False,gone="-880.00 1890.00 36.10"):
    j=[["a","tandem-peer joined (player 2, body 2)",1],["a",S+"player 2: seated in seat_front_left of player 2's car",3],["a",S+"player 2: on foot",16.8],["a",S+"player 2: car left parked",16.81]]
    says={":peer join#1":j,"a:garage cars":[["a",S+"garage cars: ours Vehicle.v_sport2_quadra_type66_player 4.0 m from our V, said parked; copies spawned 0",.1]]}
    if refused: j.append(["a",S+"garage: tandem-peer's car refused (lend 2, owner aboard false, in the session true): our V out of the seat",40])
    return {"games":["a","b"],"answers":{"a:mounted":own+his,"a:summons ours":["-910.00 1885.00 36.10"],"a:car player 2":[gone]},"says":{k:[e+["real"] for e in v] for k,v in says.items()}}
own=[OWN%R,OWN%L]
bad=0
for name,s,ok in (("as mended: right, then over to the wheel",story(own,[HIS%R,HIS%R,HIS%L]),True),
  ("the old fault: in the passenger's seat for good",story(own,[HIS%R]),False),
  ("its own car keeps it right: the staging",story([OWN%R],[]),False),
  ("the wheel refused by its owner",story(own,[HIS%R,"none"],refused=True),False),
  ("into its own car again, not the partner's",story(own,[OWN%R,OWN%L]),False),
  ("the partner's car not in our world",story(own,[HIS%L],gone="none"),False)):
    r=stage.run("passenger-door-in",s,limit=200); got=r.status==0; bad+=got!=ok
    print(f"{'ok  ' if got==ok else 'BAD '} {name:48} {'PASS' if got else ('STAGING ' if 'STAGING FAILED' in r.output else '')+'FAIL: '+r.why()[:130]}",flush=True)
print("finished",bad)
