"""Stories written by hand: the scenario as it should go, and each fault it is
for. FAKEGAME_TREE: the worktree whose scenarios are tried."""
import sys; sys.path.insert(0,__file__.rsplit("/", 2)[0])
import stage
S="[script] "
def story(g1=True,h1=True,g2=True,h2=True,x2=2.0,rule1=False):
    shot=lambda:[["b",S+"shots: npc 5's shot at us fired from its proxy, 4 m",2.5],["b",S+"x",2.6]]
    hit=["b",S+"shots: npc 5's shot hit our V: 10.0",3.5]
    rule=lambda w,t:[w,S+f"combat: enemy damage x2: 10.0 -> {10.0*x2} on our V (type 0)",t]
    guest=lambda h,r:[["a",S+"threats: 1 hostile to the puppets",.4]]+shot()+([hit] if h else [])+([rule("b",3.6)] if r else [])
    host=lambda h,r:[["a",S+"npc hostile: in sight at 1 2 3",.2],["a",S+"npc hostile: now hostile",.6]]+([["a",S+"hit taken: our V's, by npc 5 (attack x, type 0), zone 1",3.5]] if h else [])+([rule("a",3.6)] if r else [])
    says={"a:coop set enemy_damage 1.00":[["a","setting: enemy_damage = 1.00"]]+[["b",S+"outcomes: the host's rules: friendly fire off, enemy damage x1.0",t] for t in range(2,60,3)],
      "a:coop set enemy_damage 2.00":[["a",S+"outcomes: enemies' hits on our V: x2 (2 players)"],["b",S+"outcomes: enemies' hits on our V: x2 (2 players)"]],
      "a:god immortal":[["a",S+"god immortal: immortal true"]],"b:god immortal":[["b",S+"god immortal: immortal true"]],
      "a:npc hostile open":[["a",S+"npc hostile open: 1 of 1 test NPC(s) use no cover"]],
      "a:npc threats spawn puppets side one#1":guest(g1,rule1),"a:npc threats spawn puppets side one#2":guest(g2,g2 and x2),
      "a:npc hostile in sight#1":host(h1,False),"a:npc hostile in sight#2":host(h2,h2 and x2),
      "a:god heal":[["a",S+"god heal: health full"]],"b:coop leave":[["a",S+"outcomes: enemies' hits on our V: x1 (1 players)",1]]}
    return {"games":["a","b"],"answers":{"a:health":["400"],"a:health low":["390"]},"says":{k:[(e+[.1])[:3]+["real"] for e in v] for k,v in says.items()}}
bad=0
for n,s,ok,st in (("as it should be",story(),1,0),("guest never hit at x1: staging",story(g1=False),0,1),("the rule at x1 already",story(rule1=True),0,0),("hit, never multiplied",story(x2=0),0,0),("multiplied twice",story(x2=4.0),0,0),("guest never hit at x2: no verdict",story(g2=False),0,1),("host never hit at x2: no verdict",story(h2=False),0,1)):
    r=stage.run("pair-enemy-damage",s,limit=280); got=r.status==0; sg="STAGING FAILED" in r.output; good=got==bool(ok) and sg==bool(st); bad+=not good
    print(f"{'ok  ' if good else 'BAD '} {n:40} {'PASS' if got else ('STAGING ' if sg else '')+'FAIL: '+r.why()[:160]}",flush=True)
print("== finished",bad)
