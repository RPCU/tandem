"""Stories written by hand: the scenario as it should go, and each fault it is
for. FAKEGAME_TREE: the worktree whose scenarios are tried."""
import sys; sys.path.insert(0,__file__.rsplit("/", 2)[0])
import stage
exec(open(__file__.rsplit("/", 1)[0] + "/round-2.py").read().split("def look(")[0].split("import stage, mutate\n")[1])
N="Wilhelmina-Wintermute"
def label(t,m,shown=True): return [["a",S+f"markers distance: player 2's world label \"{t}\" = {m} m {'shown' if shown else 'hidden'}, true {m}.0 m, the mappin's own {m}.0 m: ok"]]
def edges(name_held=False,cut=False,hidden=True,again=True):
    h=f"{N}  25M" if name_held else "25M"
    s={":peer join":[["a","tandem-peer joined (player 2, body 2)",1],["a",S+f"marker: player 2 ({N}) on the puppet, slot 'None', registered true",2]],
       "a:coop set party_hud off":[["a","setting: party_hud = off (saved)"]],"a:coop set party_hud on":[["a","setting: party_hud = on (saved)"]],"a:comms ping":[["a",S+"comms: showing ping 4 of ours (Here, 20 s)"]]}
    for n,l in enumerate([label(f"{N}  25M",25),label("25M",25,not hidden),label(h,25),label("" if cut else h,25),label(h,25),label(h,25),label(f"{N}  25M" if again else "25M",25)],1): s[f"a:markers distance#{n}"]=l
    return st(["a"],s,{})
def aboard(out=True,feet=True,state="0",guard=True,inside="true"):
    s={":peer host":[["a",S+"in the session as player 2",1],["a",S+"player 1: seated in seat_front_left of player 1's car",3]]+[["a",S+"player 1: seated in seat_front_left of player 1's car",t] for t in range(20,900,15)],
       "a:vehicle ride":[["a",S+"vehicle ride: in player 1's car, seat seat_front_right"]],
       "a:vehicle gone":[["a",S+f"vehicle gone: raw false, our V in a copy of ours {inside}, its state 3"]]+([["a",S+"aboard: the vehicle our V is in goes: our V is let out first (state 3, 0.0 s)",.3]] if out else []),
       "a:vehicle gone raw#1":[["a",S+"vehicle gone: raw true, our V in a copy of ours true, its state 3"],["a",S+"aboard: our V seated in no vehicle (state 3 for 1.0 s): the game's own way out",2]]+([["a",S+"aboard: our V is on its feet again (state 0)",4]] if feet else []),
       "a:vehicle gone raw#2":[["a",S+"vehicle gone: raw true, our V in a copy of ours true, its state 2"],["a",S+"aboard: our V is on its feet again (state 0)",4]]+([["a",S+"vehicle camera guard: V's vehicle state changed with no vehicle under it",4.2]] if guard else [])}
    return st(["a"],s,{"a:vstate":["3","0",state,"3","0",state,"3","2","0",state],"a:mounted":["none"]})
T={"markers-edges":[("as mended",edges(),1),("the long name at an edge",edges(name_held=True),0),("a label with nothing in it",edges(cut=True),0),("the name does not come back",edges(again=False),0)],
 "vehicle-gone-aboard":[("as mended",aboard(),1),("not let out first",aboard(out=False),0),("never on its feet",aboard(feet=False),0),("left in a vehicle's state",aboard(state="3"),0),("the guard never acts",aboard(guard=False),0),("our V was not in it",aboard(inside="false"),0)]}
bad=0
for name in sys.argv[1:]:
  for case,s,ok in T[name]:
    r=stage.run(name,s,limit=280); got=r.status==0; bad+=got!=bool(ok)
    print(f"{'ok  ' if got==bool(ok) else 'BAD '} {name:20} {case:30} {'PASS' if got else ('STAGING ' if 'STAGING FAILED' in r.output else '')+'FAIL: '+r.why()[:190]}  {next((l.strip() for l in r.output.splitlines() if l.startswith('  PASS')),'')[:160]}",flush=True)
    if got!=bool(ok) and case=="as mended": print("\n".join(r.output.splitlines()[-14:]))
print("== finished",bad)
