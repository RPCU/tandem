"""Stories written by hand: the scenario as it should go, and each fault it is
for. FAKEGAME_TREE: the worktree whose scenarios are tried."""
import sys, copy; sys.path.insert(0,__file__.rsplit("/", 2)[0])
import stage
S="[script] "; CAR="Vehicle.v_sport2_quadra_type66_player %s 111"; L,R="seat_front_left","seat_front_right"
P1="-917.00 1882.00 36.10"
def st(says,ans): return {"games":["a","b"],"answers":ans,"says":{k:[(e+[.1])[:3]+["real"] for e in v] for k,v in says.items()}}
CARS=lambda g:[[g,S+"garage cars: ours Vehicle.v_sport2_quadra_type66_player 4.0 m from our V, said parked; copies spawned 0"]]
def steps(back=(R,R),slid=False,host=(L,L),exit_=True):
    says={"a:garage cars":CARS("a"),"b:vehicle ride":[["b",S+"vehicle ride: in player 1's car, seat seat_front_right"]],"b:vehicle unride":[["b",S+"vehicle ride: out"]],
      ":pilot driver-out.pilot":([["b",S+"player 1: out of its seat (the engine's exit over)",1]] if exit_ else [])+([["b",S+"our seat: Vehicle.v_sport2_quadra_type66_player seat_front_left (car of player 1)",2.5]] if slid else [])}
    return st(says,{"a:summons ours":[P1],"b:mounted player 1":[CAR%s if s!="none" else s for s in host],"a:mounted player 2":[CAR%R],"b:mounted":[CAR%s for s in back]})
def reseat(good=True,driver=L,ours=R,tries=True,speed="8.1"):
    w=[["a",S+f"ride watch: our car, 360 frames, top speed {speed} m/s, acceleration rms 0.5 max 2.1"]]
    says={":peer host":[["a",S+"in the session as player 2",1],["a",S+"player 1: seated in seat_front_left of player 1's car",3]],"a:vehicle ride":[["a",S+"vehicle ride: in player 1's car, seat seat_front_right"]],
      "a:vehicle ride watch":w,"a:vehicle unride":[["a",S+"vehicle ride: out"]],
      "a:vehicle reseat":[["a",S+"vehicle reseat: player 1"]]+([["a",S+"player 1: seated in seat_front_left of player 1's car",.6]] if tries else [])+([] if good else [["a",S+"player 1: 5.8 m off its seat in its car after 5 tries: left there",2]])}
    return st(says,{"a:mounted puppet":[CAR%driver],"a:mounted":[CAR%ours]})
def jumps(kind,roll=(8,9),far=0.5,rest=0.5,seat=R,rolls=True):
    host=kind!="guest"; me,it=("a","b") if kind=="" else ("b","a")
    p=lambda d:f"{-900+d:.2f} 1907.00 62.10"
    says={"a:garage cars":CARS("a"),"b:garage cars":CARS("b"),"b:vehicle ride":[["b",S+"vehicle ride: in player 1's car, seat seat_front_right"]],"a:vehicle ride":[["a",S+"vehicle ride: in player 2's car, seat seat_front_right"]],
      "a:vehicle unride":[["a",S+"vehicle ride: out"]],"b:vehicle unride":[["b",S+"vehicle ride: out"]],
      "a:vehicle ride record 30":[["a",S+"vehicle ride record: 30.0 s, started"]],"b:vehicle ride record 30":[["b",S+"vehicle ride record: 30.0 s, started"]],
      ":pilot driver-jumps.pilot":[[me,S+"wheels: our V left vehicle 111 the hard way (kind 2, 14.6 m/s, it rolls on)"]]+([[it,S+f"wheels: player {1 if kind=='' else 2}'s car rolls on with nobody at the wheel",.3]] if rolls else [])}
    who="1" if kind!="guest" else "2"
    c=f"car player {who}"; a3,ar=p(20),p(30); b3,br=p(20+far),p(30+rest)
    A,B=([a3,ar],[p(0),p(roll[0]),b3,br]) if kind=="" else ([p(0),p(roll[0]),b3,br],[a3,ar]) if kind=="guest" else ([a3,ar],[b3,br])
    ans={"a:summons ours":[P1],"b:summons ours":[P1],f"a:{c}":A,f"b:{c}":B,"b:mounted player 1":[CAR%L],"a:mounted player 2":[CAR%(R if kind=="" else L)],"b:mounted player 1":[CAR%(L if kind=="" else R)],"b:mounted":[CAR%seat],"a:mounted":[CAR%seat]}
    return st(says,ans)
def seated(ids=((12,"base\\\\sit.workspot"),(13,"none")),handed=(12,13),kept=True,left=False,skip=True):
    rows=[["a",S+f"npc list: {i} ours Character.Citizen at -917.0 1880.0 36.2 alive spot {s}"] for i,s in ids]+[["a",S+f"npc list: {len(ids)} ours, 0 proxies, 0 shared without a proxy"]]
    e=[["a","regions: npc %d is now run by player 2 (was 1)"%i,1.5] for i in handed]
    if kept: e.append(["a",S+"npc anims: proxy 12 has no workspot component, already in the game's own: kept in it, not jumped",2])
    if left: e+= [["a",S+"npc anims: proxy 12 left workspot 400 0.03 s after its jump to entry 8: back in, jumped every 1 s",2.2]]
    end="activities: time skip 3 of player 1 ended: applied"
    says={"a:teleport home":[["a",S+"teleport: settled at -915.00 1879.50 36.30 after 1.0 s",1.2]],"a:npc list":rows,"a:skip ask 3":[["a",S+"activities: asked to skip 40000 -> 50800 s (reason 0)"],["b",S+"activities: player 1 asks to skip 40000 -> 50800 s",.4]],
      "b:skip accept":([["a",S+end,1],["b",S+end,1]]+e) if skip else []}
    return st(says,{})
T={"pair-driver-steps-out":[("as mended",steps(),1),("the old fault: slid to the wheel",steps(back=(L,L),slid=True,host=(L,"none")),0),("slid, no line said it",steps(back=(L,)),0),("the driver not back at its wheel",steps(host=(L,"none")),0),("never out",steps(exit_=False),0)],
 "ride-reseat":[("as mended",reseat(),1),("the old fault: beside the car",reseat(good=False),0),("our V slid to the wheel",reseat(ours=L),0),("not seated again",reseat(tries=False),0),("the car stood",reseat(speed="0.1"),0)],
 "pair-driver-jumps-out":[("as mended",jumps(""),1),("the old fault: stands on the other game",jumps("",roll=(0.4,0)),0),("45 m apart after 3 s",jumps("",far=45),0),("apart at rest",jumps("",rest=9),0),("the passenger thrown out",jumps("",seat="none"),0),("not said to roll on",jumps("",rolls=False),0)],
 "pair-driver-jumps-out-guest":[("as mended",jumps("guest"),1),("the old fault: stands on ours",jumps("guest",roll=(0.4,0)),0),("45 m apart after 3 s",jumps("guest",far=45),0),("apart at rest",jumps("guest",rest=9),0)],
 "pair-driver-jumps-out-lent":[("as mended",jumps("lent"),1),("45 m apart after 3 s",jumps("lent",far=45),0),("apart at rest",jumps("lent",rest=9),0),("not said to roll on",jumps("lent",rolls=False),0)],
 "pair-seated-handover":[("as mended",seated(),1),("the old fault: jumped and left",seated(kept=False,left=True),0),("neither kept nor jumped",seated(kept=False),0),("nobody seated: no verdict",seated(ids=((13,"none"),),kept=False),0),("only one on foot handed over: no verdict",seated(handed=(13,),kept=False),0)]}
bad=0
for name in sys.argv[1:]:
  for case,s,ok in T[name]:
    r=stage.run(name,s,limit=240); got=r.status==0; bad+=got!=bool(ok)
    print(f"{'ok  ' if got==bool(ok) else 'BAD '} {name:28} {case:40} {'PASS' if got else ('STAGING ' if 'STAGING FAILED' in r.output else '')+'FAIL: '+r.why()[:170]}",flush=True)
print("== finished",bad)
