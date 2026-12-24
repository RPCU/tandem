"""Stories written by hand: the scenario as it should go, and each fault it is
for. FAKEGAME_TREE: the worktree whose scenarios are tried."""
import sys; sys.path.insert(0,__file__.rsplit("/", 2)[0])
import stage
R="ride camera: 302 frames (0 skipped), frame 33.3 ms mean, world step 33.3 ms mean, 35.0 max; dashboard 1.97 px rms, 8.72 max, frames over 0.5/1/2/4 px 120/83/43/20, longest run over 1 px 22; camera in the car 0.62 mm rms, 3.09 max, its turn 1.70 px rms; car step change 11.28 mm rms, 76.21 max; car speed change %s m/s rms, %s max, acceleration 1.64 m/s2 rms, 11.43 max; fov 51.0; early move on (10 s); its change"
FZ="car of player 2: its driver's game is frozen (state 900 said again): it brakes"
def story(kind,speeds,freezes=6,lost=40,extra=()):
    says={":peer join#1":[["a","[script] player 2: drives Vehicle.v_standard2_archer_hella_player, copy spawning",1],["a","[script] player 2: seated in seat_front_left of player 2's car",2],
      ["peer","bad network: 3000 datagrams through, %d lost, 0 held back"%lost,20]],
      "a:vehicle ride":[["a","[script] vehicle ride: in player 2's car, seat seat_front_right",.3]],
      "a:vehicle camera watch on":[["a",R%("0.055",x),10*(i+1)] for i,x in enumerate(speeds)]+[["a",FZ,7+8*i] for i in range(freezes if kind=="frozen" else 0)]+[["a",l,t] for l,t in extra]}
    return {"games":["a","b"],"answers":{},"says":{k:[e+["real"] for e in v] for k,v in says.items()}}
PUT="car of player 2: put on its states (a jump of the car): 4.70 m from where it was, moment 900 us, newest state 900 us"
bad=0
for n,kind in (("ride-frozen-slow","frozen"),("ride-lossy-slow","lossy")):
  for name,k,ok in (("a ride eased as #1196 says",dict(speeds=["0.61","0.90","0.58","0.88"]),True),
    ("the old fault: put back 4.7 m",dict(speeds=["0.61","141.00","0.58","0.88"],extra=[(PUT,25)]),False),
    ("put back 4.7 m, its line alone",dict(speeds=["0.61","0.90","0.58","0.88"],extra=[(PUT,25)]),False),
    ("jumps, no line of it",dict(speeds=["0.61","0.90","7.60","0.88"]),False),
    ("nothing measured",dict(speeds=[]),False)):
    r=stage.run(n,story(kind,**k)); got=r.status==0; bad+=got!=ok
    print(f"{'ok  ' if got==ok else 'BAD '} {n:17} {name:32} {'PASS' if got else 'FAIL: '+r.why()[:130]}",flush=True)
r=stage.run("ride-frozen-slow",story("frozen",["0.6","0.9","0.5","0.8"],freezes=1)); bad+=r.status==0; print("ok  " if r.status else "BAD ","ride-frozen-slow  one freeze only                 ",r.why()[:130])
r=stage.run("ride-lossy-slow",story("lossy",["0.6","0.9","0.5","0.8"],lost=0)); bad+=r.status==0; print("ok  " if r.status else "BAD ","ride-lossy-slow   a link that lost nothing        ",r.why()[:130])
print("finished",bad)
