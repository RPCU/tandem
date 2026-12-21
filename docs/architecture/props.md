# Physics props: one bin on both screens

A bin a V knocks over, a crate a car sends flying, a chair a blast throws:
before this, each game's physics pushed its own copy, and the bin knocked
over on one screen stood on the other (`parity.md` row 4). **Built and
tested without the game** (core, loopback tests, the mock player, script
compile checks); nothing here has run in Cyberpunk yet. Engine facts:
[`../research/engine/devices.md`](../research/engine/devices.md) §13.169,
§13.212 (world nodes).

## Which ones (decided 2026-11-28)

**A placed prop that something moved, near a V; nothing else.**

- **Placed props only**, named by their entity's static id (sector data:
  the same in every game) and `part`, the index of the moved body among the
  entity's physical meshes; a world node's body by its node's name and its
  instance (below). Every game already has its own instance, so sharing
  one spawns nothing and deletes nothing.
- **Only moved ones.** A prop at rest stands where its sector puts it, the
  same in every game: only a moved one differs. Sharing every prop would
  cost a message per bin on every street for nothing, and its state would
  be its sector's.
- **Whatever moved it counts**: a V on foot, a car, a shot, a blast, an
  NPC. The first touch makes it differ, so the first touch starts the
  share (a touch the engine tells: `PhysicalCollisionEvent`, an impulse of
  1 or more; a world node's body: its game finds it moving).
- **Near a V**: within 100 m of the V of the game that runs it
  (`regions::kShare`, as NPCs).
- **Debris that has no name in every game is not shared**: a wrecked car's
  parts, severed limbs, a window's shards (a vending machine's can is a
  sale's item, shared as a world item: `loot.md`). Each
  is spawned by its game when the cause happens, so it has no shared id;
  sharing it would mean spawning a copy and deleting the game's own,
  which the rule forbids. Its cause is shared already (a car's
  destruction, a dismemberment, a break: `traffic.md`, `combat.md`,
  `devices.md`), so it falls at the same moment, in each game's own way.
  By design, not a degradation.
- **World nodes are shared too (decided 2026-12-05, for 0.2.0; a known
  limit from 2026-11-28 until then).** About 9 in 10 of the bodies a V or
  a car knocks over in a street are no entity: instanced destructible
  meshes (`worldInstancedDestructibleMeshNode`, 1,238 movable bodies
  around V in Kabuki against about 150 entity bodies, §13.171; 391 within
  25 m of the test field: bins' lids, bags, boxes, cans, newspapers). They
  follow the same rule, through the same messages ("World nodes", below),
  as do `worldDynamicMeshNode` bodies (a desk lamp, a coffee machine) and
  `worldPhysicalDestructionNode` pieces (drums, buckets, fences: 172 within
  100 m of the test field); a node instance that breaks breaks in every
  game.

## The rule

| State                               | Owner                                                                                                                                   | Others                                                                                                      |
| ----------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------- |
| a moving placed prop                | the game that runs the area round it (`AreaOwner`); while one game speaks for it, no other (first word first, until 2 s after its last) | their own instance held to its word: kinematic, put where its states say, drawn 200 ms in the past          |
| where a moved prop came to rest     | the session's record (the host's), from its owner                                                                                       | their own instance put there, given back to its physics; one far from our V is put there when it streams in |
| a touch on a prop another game runs | the touched game asks (`PropPush`)                                                                                                      | the owner gives its real prop the same speed, unless it moves already (its puppet of that V pushed it)      |

A game that does not run its area never simulates a competing copy: a
touch on its own instance (by its own V, its car, or anything else on its
screen) moves it at once, for feel, and is a push to the owner, whose word
then holds it (the owner's game may not have seen the cause: soak-guest,
2026-12-05, put back a prop touched in a fight and told no one); any
touch the owner does not answer within 2 s is put back where it stood
(fallback `prop put back`). A touch is told once the prop moved 1 cm, and
dropped when it never moved within 2 s (`props::KickStep`: a hit in a
fight that moved nothing was told at 0 m/s and put back, soak-guest
2026-12-05). What moves a body within 3 s of our put back
(`props::TouchAfterPutBack`, `kPutBackSettleUs`) is its settling (a node
put back where it was found moving falls; one given its collisions back
where it overlaps something is shoved), not a touch: only our own V's is
told (pair-aggro 2026-12-06: one part put back 28 times, each put back
found moving 0.27 s later and told again). Two linked games that both run their areas (neither V
deep in the other's region) may both move one prop between them: the
first word wins at the host, the second game hears it and holds its
instance to it from then.

**A push refused.** The game a push goes to answers it always: it gives it
(its states answer), or it cannot and says why (`PropRefused`), and the
pusher's game honours that answer, no fallback. _Late_ (protocol 41): its
world took no word of the push in time, so its plugin answers for it: one
its script has not taken 0.3 s after it came (`props::PushUnheard`,
`kPushUnheardUs`: its world stands still, a menu, its V's death screen, a
loading screen; the net thread's pass, `Runtime::TakeUnheardPushes`), or
one its script drops as late (past 0.5 s); as _Absent_ below (pair-aggro
2026-12-06: the host on its death screen 90 s, a guest's pushes never
answered, each part put back 2 s later, one 28 times). _Broken_: that body is
broken in the owner's world (a node's instance that broke before its scan's
first read of the node, never told: pair-listen-far 2026-12-06, the host's
instance 1 of a node broken at its V's arrival, the guest's whole and
moved by a replayed break beside it; its push dropped on the host, put
back on the guest 2 s later): the pusher's game breaks its own
(`NodeBreak`). _Absent_: the owner's world has no such body (not streamed
in, no part of that index): the pusher's game speaks for it from then, its
area or not (the host notes it as its speaker when it passes the answer
on; the pusher's endpoint lets its states and rest pass), and its rest
goes to the record, which the owner's game puts there when it streams in.
The host answers, never drops, a push no other game is to give
(`Endpoint::OnPropPush`, `AnswerPush`): one past 0.5 s old as _Late_, and
one on a prop the pusher's own game speaks for (its word heard within
`kHoldUs`, or it runs the pusher's area) as _Yours_ (protocol 43), both as
_Absent_ for the pusher (pair-combat-target 2026-12-06: a guest's piece it
followed, then gone there with no rest told, touched and pushed 0.9 s
after its last word; the host, hearing the guest as its speaker, dropped
the push, the guest put its part back 2 s later).
A body that is gone while followed (its node's instance broken here, a
body that reads the origin) is followed no more and no rest is told for it
(the host told a broken bag at rest at 0 0 0, 2026-12-06); a touch on one
of ours that broke since waits for nothing. A push on a body gone here is
refused as _Absent_ (_Broken_ if broken), and so is one given whose body
went before a state of it was told, or one ours cannot follow (32 ours
moving already): `props::AnswerPush` (pair-arms 2026-12-06: the host's
body of an entity read 0 0 0, each push given and dropped as gone in the
same tick, nothing told, the guest's put back 2 s later, three times;
pair-same-spot 2026-12-06: 13 pieces of fractured entities, past part 0,
read 0 0 0 on the host). Another game's moves of a body gone here hold
nothing (`Hold`), and a body gone here is never held touching nothing
(`Freeze`): a piece our world let go has no actor of its own, so it
touches nothing and has no filter to read (research §13.428;
pair-remote-turret 2026-12-21: a piece gone here 2 s before was held and
met `prop held colliding`). A body whose shape count reads none (an actor
with no shape: pair-crowd-crossings 2026-12-21, a destruction node's
piece) touches nothing either: held kinematic, nothing zeroed or kept
(`engine::NodeHold`); only a read that fails is `prop held colliding`.
While held its shape count is read again at its next pose, once a second
at most (`engine::NodeRecheck`, `Recheck`): shapes that came are zeroed
then, and ones whose filters cannot be read are `prop held colliding`. A rest the record has for a body gone here is put
once one is here (`Check`), never on the gone one.

A part a break freed (a lamp post's pole: `glass`, played on every game)
falls by the fracture, with no touch the engine tells: the game that runs
the area follows each simulated part of the broken entity for a second
after the break, once each, as a touched prop. Only a break heard as it
happens is (`devices::FreshBreak`: within 2 s of when it broke, the host
clock's `Fracture.timeUs`, protocol 44): one of the session's past (a late
joiner's replay of the record, one that waited for our V) broke long ago
where it was told, its pieces lie where the record has them, and our
replay's falling pieces are nobody's to tell (pair-crowd-crossings
2026-12-06: a joiner replayed a pole the host broke 52 s before, ran its
area at its join, and told 28 pieces moving that the host had at rest or
let go: `prop not held` there, 16 times). An entity's parts are its
physical meshes, its colliders, then its destruction components' pieces:
the pole is no mesh but an `entPhysicalDestructionComponent`, whose
proxy's actors are the whole before the fracture and each piece after
(`TandemObjects.Pieces`, `PieceBody`; research devices.md §13.222); a
piece is named by its entity and that index, the same in every game the
break was replayed in. A whole component names no part: the owner follows
pieces only (`TandemPropSync.PartStep`), so a part past an entity's meshes
and colliders is always a piece of its game's fracture. Another game's word
on a piece ours has not freed yet (the break is told beside its pieces'
motion, and the engine fractures a frame or more after
`TriggerDestruction`) waits for our fracture, 2 s at most from the first
such word on that entity (`props::PartHereOf`, `kFractureWaitUs`): held
from the owner's next round once it came (`PropHearAgain`: its next state
is heard as a new motion), a rest put by the record's check; past the
wait, or past our pieces, it is the `prop not held` fallback
(boss-sasquatch 2026-12-06: 16 pieces of a pole told in the tick its break
was replayed on the partner, each "no physical body of that index here").
Two games' fractures of one entity need not be one break: a game's world
mends a broken entity (streamed in again, a reload) and the session's
break is not replayed on it again, so it may break anew long after the
others' (proof-seated 2026-12-06: the host's pole, mended by its reload,
broken by a car 54 s after the partner's join replayed it; its 45 pieces
told, each "no physical body of that index here" on the partner). So, by
when our game last saw that entity break this session (told or replayed,
`devices::Fractures::BrokeAt`): ours fractured with no piece freed past
2 s after our break, or with no destruction component left (its debris
timed out, the component with it), is _gone here_: nothing held, said
once per entity, no fallback (each game's debris is its own, as for the
debris above). With no destruction component left, a break our game saw
in an earlier session of its run counts too (`Fractures::BrokeEarlier`:
a session's start forgets its breaks, the world keeps the wreck;
pair-device-shortcircuit 2026-12-21, a lamp post broken in the scenario
before, the partner's pieces of it "prop not held" on the host); ours whole again although our game saw it break is the
session's break mended here: broken again by its own trigger, once each
time it comes back whole (`Rebreak`, its echo not told; forgotten once it
took or 10 s after: pair-crowd-crossings 2026-12-21, a pole whole again at its second
coming, once a session left the host's pieces "prop not held" on the
partner), then waited for as above.
The index layout matches between games when an entity's destruction
components before a piece's are fractured on both (one per entity, a
lamp post's, in what was measured). A touch waiting for an
owner's word is dropped once the prop is ours to follow (the area came to
us since). Both seen in pair-police-area, 2026-12-01: the pole put back
where it stood on the partner.

## World nodes

A world node's bodies are a physics proxy's actors, as an entity's are
(§13.212): the node instance holds the proxy, its body `i` is actor `i`,
and a script's `PhysicalBodyInterface` made on that proxy and actor
(`TandemObjects.NodeBody`) is that body's for every native the props sync
already uses (place, pose, speed, kinematic, velocity). So the sync above
runs unchanged on them; only the name, the instances and the touch differ.

- **Name**: these nodes have no global id (0: no node ref). A node's name
  is the FNV-1a 64 of its setup's position and orientation as stored
  (`props::NodeId`), which every game loads from the same sector and the
  instance copies verbatim; a body is that name (`entity` in the messages)
  and its instance's index (`part`, at most 256 a node). `task re:sectors
-- props` writes the same names offline (`ID/PART`). Two nodes posed
  alike (a node in two sectors' levels at once) are one: the first
  streamed in (counted, `posed alike`).
- **Instances**: every node's attach and detach are hooked
  (`engine/nodeprops.cpp`; RHT hooks the same, MIT), a pass-through but
  for instanced destructible nodes, which are noted by name (a weak handle
  each); the game thread holds one only while it reads it, attached and of
  the class whose attach reads the proxy.
- **Touch**: nobody tells a node's touch (no entity, no
  `PhysicalCollisionEvent`). The game that runs the area reads the bodies
  of the nodes within 110 m of its V, 32 nodes a tick (all of them within
  a few tenths of a second; one read each, three for a body that moves): a
  body physics moves at 0.5 m/s or more, or an instance its node's hit
  listener woke since the last read (its woke bit: the engine's own first
  touch, found however briefly it moved; §13.213), simulated and not
  kinematic (`props::NodeTouched`), is touched, and followed as any prop.
  Speed alone missed it: a bag pushed into the postal box 20 cm beside it
  stopped before the read came round (props-host, props-late-guest
  2026-12-05). Another game finds its own instance the same way: a push to
  the owner.
- **Woken first** (`NodeWake`): before ours moves an instance (`props
push`, another V's push given, held to another game's word, put at a
  rest), its hit listener is handed a hit with no impulse, as a touch's
  first hit wakes it: its woke bit, its idle effect stopped, dynamic if it
  turns so on an impulse; no damage, nothing pushed. A test push leaves the
  wake for the scan to find (as our V's touch); the others are noted as
  read (no touch of ours).
- **An instanced node's fracture notice is not told** (§13.215, §13.242):
  `OnNotifyAboutFracture` comes once from such a node, when an instance
  wakes or breaks, at its node's place (most often) or an instance's, if
  its `systemsToNotifyFlags` has bit `0x8`; the engine clears that bit from
  its instance's copy (+0x222) as it sends it. Told as a piece of the
  world, it was an impulse at that place in every other game (a cardboard
  pile held to another game's word, props-guest 2026-12-06): a notice
  within 5 cm of a streamed node's place or an instance's, whose instance
  has sent it, is not told (`TandemObjects.NodeAt`, core
  `props::NodesNotice`); a node's break is told by its name (above).
- **Held**: a node body held to another game's word, or put at its
  rest, touches nothing meanwhile (its simulation filter zero, the
  engine's `SetSimulationFilter`), then gets the filter it had back and
  sleeps (`NodeHold`, `NodeSleep`). PhysX's
  order (research §13.234): made kinematic before the filter is zeroed
  (`Freeze`); given back, the filter while still kinematic, its own
  kinematic state, then asleep only if dynamic (`Release`: the game's
  PhysX checks nothing, and a sleep on a kinematic is taken); a placing
  stopped by a push gives the filter back first. Held kinematic with its
  collisions on, a bag broke the box beside it, then itself once put at
  its rest, and read 2,090 m off (its body gone: 0 0 0), props-guest
  2026-12-05.
  A body is zeroed only when the filter to put back is known: zeroed for
  good, it fell through everything once dynamic again (pass-2 review,
  2026-12-14). First its own, read from its shapes before the first hold
  the way the engine's `IsQueryable` reads a body (feature `prop filters`,
  research devices.md §13.421: the property read's code 0x19, its shape
  count, and 0x20, each shape's `getSimulationFilterData`; not every
  shape zero), kept until the body is held again or 256 others are (one
  held is never dropped) and put back on release: one on every shape
  through `SetSimulationFilter`, or, when its shapes differ (a node whose
  `filterDataSource` is Collider takes each collider's own), each shape's
  own through the property write that setter makes, one shape named
  (§13.425). Else its node's `filterData` (RTTI; not for a node whose
  source is its colliders): none on a dynamic mesh node; one per level of a
  physical destruction node's pieces (`destructionLevelData`), used only
  when every level has the same (455 of 1,662 such nodes round Watson in
  the 2.50 sectors; the others name "Destructible" and "Debris" by level,
  pass 6). Any other is held with its collisions on (`prop held
colliding`, a fallback said once a node with the step that failed,
  `NodeHoldWhy`: `devices-vending`, `police-host-cars`,
  `pair-devices-barrel` (2026-12-16 sweep), `wheels-guest` and
  `ride-traffic` (2026-12-21) met it before the read; with the read,
  `pair-devices-lift-paused` (2026-12-21, node aa85aa1b1f5c7a6f, five
  bodies in a row under H11) before the per-shape write).
- **Shielded** (`NodeShield`, `props::ShieldUntil`): a break is decided by
  the game that runs the prop (or a V's real hit), never by our placing.
  Our destructible instance held to another game's word, or put somewhere
  by us (a rest, a put back, the test reset), takes no damage meanwhile,
  nor 1 s (`props::kShieldUs`) after it is given back: the instanced node's
  hit listener is hooked, and a shielded instance's hit reaches it as a
  wake alone (no impulse, none applied: §13.215). Unshielded, the
  destructible bag broke 0.4 s after its rest was put (given back touching
  something), and that break was told (props-guest 2026-12-06). Another
  game's break is still replayed (`NodeBreak` calls the listener past the
  hook).
- **Put somewhere** (a rest, a put back, the test reset; any prop; §13.215): the
  engine queues a body's changes for its next physics step, a later one
  of a kind overwriting the first, so kinematic on, put, kinematic off in
  one tick ran as kinematic off, then put, and the body stayed where it
  was (props-latecomer 2026-12-05: 2.03 m from the record's rest). The
  body is held kinematic where it goes for 0.1 s
  (`TandemPropSync.Place`), then given back its own kinematic state,
  collisions and sleep; its "put there" line comes then. A rest is put
  once (`props::Placed`): again only for another rest of it, or once the
  check saw its body gone or out of its 120 m; a body that does not stay
  (a part its whole entity holds, one put in mid-air that falls) is left
  alone after (props-node-break 2026-12-05: a lamp's part put there once a
  second for minutes).
- **Other nodes** (§13.213): a `worldDynamicMeshNode` is one body (its
  proxy at +0x108, part 0); a `worldPhysicalDestructionNode`'s pieces are
  its proxy's actors (+0x1E8, part = the piece, as many as the proxy says),
  each a body as above.
- **Broken** (§13.213): an instanced node's instance that breaks (its
  `isDestructible` health spent: its fracture effect, its body let go, its
  draw gone) is told as any break, by whichever game sees it break (a
  `Fracture` whose entity is the node's name and whose component is the
  instance tagged, `props::NodePart`: the shared-cause rule of
  `devices.md`, "Glass and breakable scenery", its record and late
  joiners). Every other game breaks its own instance the engine's way: its
  hit listener handed a hit past the instance's threshold and health,
  which plays its fracture and lets its body go, pushing nothing
  (`NodeBreak`); one not in its world yet waits until it is. Its game
  finds a break as it finds a touch: an instance present at its last read
  and gone now. Its debris are effects, each game's own. The engine mends
  an instance (whole again after a break, streamed in again: broken in
  boss-late-join, whole 18 minutes later in props-node-break, 2026-12-05):
  a break of one whole right before is told, though the session knew the
  part broken (`devices::Fractures` `whole`), and another game's break of
  one whole here is replayed; only a replay's own echo is not.
- Off (`node props`, `engine-access.md`: code or layout not 2.51's): no
  node body is found or held; each game moves its own.

## What travels

Appended, protocol 27 (`protocol.hpp`, `props.hpp`, `endpoint_props.cpp`).

| Message       | Channel                      | From → to                                                            | What                                                                                                                               |
| ------------- | ---------------------------- | -------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------- |
| `PropStates`  | State, 10 Hz while any moves | owner → the players linked with it, through the host                 | up to 16 props of 39 bytes (until protocol 55, 33 bytes): entity, part, place, pose (6 bytes), velocity (cm/s), spin (1/500 rad/s) |
| `PropRest`    | Event, kept                  | owner → everyone (the record)                                        | entity, part, place, pose                                                                                                          |
| `PropPush`    | Event, one-shot              | a V's game → the prop's speaker, else the owner of that V's area     | entity, part, where our instance stood, the speed the push gave it, when (dropped after 0.5 s)                                     |
| `PropRefused` | Event (protocol 40)          | the game a push went to (or the host) → the pusher, through the host | entity, part, why: broken in its world, no such body there, no word of it in time (41), the pusher's own (43)                      |

The host stamps each with its sender, passes on a word only from the game
that speaks for the prop or may start to (it runs its area), and counts
what it refused (`Endpoint::PropsRefused`). The referee checks the speaker
stamps, values, the states' rate, never a game's own word back.

**Budget** (`tests/budget_test.cpp`, "a blast, 16 props fly": a full round
ten times a second, a rest twice a second, a push once a second): a full
round is under 600 bytes; a prop at rest costs nothing. The script follows
at most 32 of ours and holds at most 32 of others' (`TandemPropSync.MaxMoving`);
the budget picks the 16 nearest our V each round, those left out first in
the next (`props::Budget`).

**Frame cost**: a touch is one queued point (the hook reads and queues,
nothing else); each tick reads the body of each prop of ours that moves and
writes the body of each prop held, 64 at most; the record round our V is
checked once a second (32 entries at most).

## Consistency

| How it diverges                                               | What the player would see                   | Guard                                                                                                                                                                                         |
| ------------------------------------------------------------- | ------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| two games move one prop within a ping                         | a bin pushed two ways                       | the host passes one speaker's word (props::Speakers); the other hears it, stops speaking (`SendPropStates` drops it) and holds its instance                                                   |
| the speaker vanishes mid-motion                               | a bin frozen in the air on the other screen | no word for 2 s: our instance goes back to our physics; its next touch is ours if we run our area                                                                                             |
| a state lost (State channel)                                  | a jump                                      | drawn 200 ms in the past between states, carried on along its speed 250 ms, then held; the rest is reliable                                                                                   |
| a rest lost (bug), a late joiner, a player far when it rested | a bin standing up on one screen             | every rest is kept by the host, sent to late joiners and in the world digest and its resync; each game puts a recorded prop there when it streams in (checked once a second within 120 m)     |
| a repeat (a resync)                                           | —                                           | a rest equal to the record changes nothing; states are newest wins per prop                                                                                                                   |
| a body that will not stay at its rest                         | a part put back every second                | each rest put once (`props::Placed`); again only for another rest, or once its body was gone or out of reach                                                                                  |
| our own touch on a prop another game runs, never answered     | our bin moved, theirs not                   | put back after 2 s (`prop put back`)                                                                                                                                                          |
| a push the owner's game cannot give (broken there, no body)   | our bag whole and moved, theirs broken      | answered (`PropRefused`): ours breaks, or ours to say (the record)                                                                                                                            |
| a push the owner's world never takes (stands still: a menu)   | our bin put back every 2 s                  | its plugin answers it after 0.3 s (`Late`): ours to say; the owner's game puts it at the record's rest once its world runs                                                                    |
| our put back that moves again (falls, shoved)                 | a part put back every 2 s                   | within 3 s of our put back only our V's touch is told (`props::TouchAfterPutBack`)                                                                                                            |
| a push late (a stall)                                         | a kick seconds after it                     | not given after 0.5 s, at the host and at the owner (`consistency::DropStale`): answered `Late`, ours to say                                                                                  |
| our push on a prop our own game still speaks for              | our part put back 2 s later                 | the host answers it at once (`Yours`): ours to say                                                                                                                                            |
| the record full (1024 props)                                  | a bin moved long ago stands for a newcomer  | the oldest recorded makes room, in every game's record alike (all note in the host's order); told (`prop not recorded`). Until pass 5 none was kept: rests stopped reaching the players there |
| no such body here (another mod, another entity)               | the owner's bin moves, ours not             | told (`prop not held`)                                                                                                                                                                        |
| an entity the session broke, mended in one world, broken anew | its pieces fall on one screen only          | ours broken long since: its pieces gone here, nothing held (no fallback); ours mended: broken again by its own trigger (`props::PartHereOf` `Gone`, `Break`)                                  |

## Inside the plugin

- `core/include/tandem/props.hpp`: `Speakers` (who speaks for a moving
  prop), `Record` (the rests, its digest), `Track` (drawing in the past),
  `Budget`, packing; `NodeId` (a world node's name: its setup's pose
  hashed, research §13.212) and `NodeTouched` (a node body physics moves,
  near our V), `NodePart` (a broken instance told as a break),
  `ShieldUntil` (no damage while held or put), `Placed`
  (a rest put once), `KickStep`, `TouchAfterPutBack` (our touches),
  `PushUnheard` (another's push our world did not take), `AnswerPush`
  (what every push gets):
  "World nodes" above.
  `core/src/endpoint_props.cpp`: the session.
- `plugin/src/objects_natives.cpp` (`TandemObjects.Prop*`): ours to the
  net thread by rounds, theirs into tracks and the record on the game
  thread, a body's velocity set by its native setter
  (`SetBodyVelocity`, research §13.220; missing: fallback `prop velocity`
  for that body, an impulse of a nominal 10 kg).
- `plugin/src/engine/nodeprops.cpp`: world nodes (the hooks, the names,
  `NodeBody`, `NodeTouches`); `TandemObjects.NodeBody`, `NodeTouches`,
  `NodeBodies`.
- `scripts/tandem/Props.reds` (`TandemPropSync`, ticked by
  `TandemObjectSync`): touches, ours followed until at rest (under 1 cm in
  0.5 s), theirs held and put at rest, pushes asked and given, the record
  checked; the hook `GameObject.OnPhysicalCollisionEvent` (added: the
  game's scripts handle it only on `ActivatedDeviceTrap`); a body by its
  name (`BodyIn`: an entity's part, else a node's instance).
- Commands: `tools/game.sh cmd props` (counts), `props look [HEX]`,
  `props push [M/S] [toward] [HEX]` (the prop named, else the one V looks
  at, as our V's touch: ours, or a push to the owner; away from V, or
  toward it), `props at HEX`,
  `props parts HEX` (each body of an entity, how it stands),
  `props find [M]` (the physics props round V); `test query prop HEX` (the body's place, how it
  stands, the entity's place). A prop past part 0 is named `HEX/PART`;
  a world node's body too (`props look`, `push`, `at` take it; `props
nodes [M]`: the node bodies round V, how each stands; a node's push is
  a touch's, followed once found moving).
- Mock player: `--prop E:X,Y,Z[@S]` (its game moves the prop: 2 m east in
  1.5 s, then at rest; `E/P`: its part P), `--push-prop E:X,Y,Z[@S]`; a push it hears moves
  the prop along it, the same part, half a metre per m/s of the push (2 m
  at most); the props it hears are logged.

## Scenarios to run in game

Each ends in the scenario runner's `PASS` or `FAILED` line; the verdict is
the bodies' places read on the game (`test query prop`) against the mock
player's word.

- **props-host**: the game hosts, the mock guest beside our V; a world
  node's body by the test field (`node_prop`, below) pushed by
  `props push 2 toward ID/PART` as a touch: our game finds it moving and
  follows it. Checks: the mock hears it move and rest, the rest it heard is
  where the game's body lies (within 0.25 m); the game is not held by
  anyone; node touches were found. Look for: the piece tumbling as alone.
- **props-guest**: the game joins a mock host beside the node's body; the
  mock moves it 2 m east (`--prop E/P`). Checks: our instance held to the
  host's word, then at rest within 0.25 m of the host's rest, given back
  to our physics (not kinematic). Then `props push`: the mock hears our
  push, moves it, and our body lies at its new rest. Look for: no stutter
  while held, no hop at the rest.
- **props-latecomer**: the mock host moved the node's body before we
  joined (our game out of any session until its rest: `coop leave`, then
  `coop join`); our body is put at the record's rest within 0.25 m, never
  held moving.
- Both check our part only: the pile's other pieces settle once ours moves
  (or is put 2 m off), each a touch our game asks the mock host to give,
  which it gives and tells (2026-12-06: part 2's rest read as part 1's,
  3.1 m off; part 2 held moving failed the latecomer). The mock's own prop
  lines name the part (`prop HEX part N: at rest at (…), told`,
  `player P pushed prop HEX part N at (…)`).
- **props-late-guest**: the game hosts alone, pushes the node's body, it
  rests (ours to say: the record); a mock guest joining afterwards hears
  that rest, within 0.25 m of our body.
- **props-node-break**: the game hosts, a mock guest; `props break
ID/PART` breaks a destructible node's instance here as a hard hit would:
  told, the mock hears the break of that instance, and it is broken here
  (`test query prop`: `broken`).
- **props-node-break-guest**: the mock host's break of that instance
  (`--fracture ID:0x4e4f4445000000PP:X,Y,Z`) breaks ours.
- **props-dynamic-node**: as props-host on a physical destruction node's
  piece (a drum) or a dynamic mesh node (a coffee machine, V goes there).
- `node_prop [KIND]` (`tools/scenario.sh`) takes the first `KIND ID/PART
X Y Z` (`nodeprop ID/PART X Y Z`, `nodebreak`, `dynprop`) of `tools/scenarios/placed.txt` our game has in its world (`test
query prop ID/PART`): two pieces of a cardboard pile 16 m from where the
  test reset leaves V, from `task re:sectors -- props` (2.50 sectors), not
  destructible: a run never leaves the next one a broken prop (the rolled
  camping bag before them, destructible, broke on the postal box beside
  it at a 4 m/s push and stayed broken for the runs after, 2026-12-06:
  only a stream-in again mends it, not the test reset). No search, no
  break.
- **props-break-host** (an entity's body, as props-host was before
  2026-12-05): our V breaks a breakable and a part it frees falls
  (`break_prop`, below): our game follows it (the break's freed parts,
  `FollowBroken`), then `props push` on it; the same checks.
- An entity's body physics moves, made as a player makes one, no spot
  found by hand (props-break-host): no placed entity's body is dynamic before something
  hits it (none says `simulated true kinematic false` before). `break_prop` (`tools/scenario.sh`) stands V by breakables
  with a body (`props breakables [M]`: a destruction component whole and a
  body, a lamp post, a road sign; one with none, as the three
  `DestructibleMasterDevice` by the test field (`find_glass`'s first
  pick, props-guest 2026-12-05), breaks into pieces no script reaches),
  at the spot found last (`breakprop X Y Z`), the fixtures and the 64 pins
  of every sort (a place with none marked `nobreak`, `PROPS_RADIUS` 30 m,
  `PROPS_SEARCH` 720 s), and breaks them nearest first by their own destruction
  components (`glass part HEX`: `TriggerDestruction`, what a shot or a car
  sets off), `PROPS_BREAKS` (8) at most in all; it reads
  each body before, once it broke and 3 s after (`props parts HEX`: the
  destruction pieces too), and the prop is the first part simulated, not
  kinematic and 0.2 m or more from where it stood at the break (else
  before it): a part physics did not move is none. The props sync follows a
  break's freed parts only when simulated and not kinematic. Until
  2026-12-06 neither read a destruction component's pieces: 8 lamp posts
  broke and "none freed a part physics moves" (§13.222). The mock guest
  names each part it hears (`prop HEX moves at (…), part N`).
  Before 2026-12-05 they searched for a body dynamic already:
  `props find [M]` (`TandemPropSync.FindAround`) walks the entities within
  M m of our V (50 by default): the game's own entity list
  (`GameInstance.GetEntityList`, which `PlayerDevelopmentData.ScaleNPCsToPlayerLevel`
  walks) and the targeting system's (`GetEntitiesAroundObject`, as
  `parity`); entity queries, no ray (a ray cast down crashed the game at
  the command, 5cca1232, reverted). It keeps what the props sync can
  follow: a placed game object (a static id: the touch hook's) whose
  part 0 (its first physical mesh; an entity with none, its first
  `ColliderComponent`, the other script way to a body: `Body`, whose parts
  past the meshes are the colliders) is simulated and not kinematic and lies within 20 m
  of its entity (one farther is in no physics world: a SurveillanceCamera's
  read 2,500 m off, axes swapped, and the push moved nothing, 0 touches,
  props-host 2026-12-05), no car, no puppet;
  it logs each (`props: found HEX`, 16 at most), why the others were
  passed over (`TandemPropTally`: static, kinematic by class, away, no
  prop, a body moving past part 0, a destruction component) and the
  nearest last (`props: find within M m: … nearest HEX`). First run
  (2026-12-05, instance c): `GetEntityList` answers (623 to 1,298
  entities, 40 to 128 targeted, 38 to 75 placed bodies within 40 m at each
  of five spots); all static or kinematic but 3 at -1390.79 1963.74 -25.02,
  and those 3 away from their entity. A second run (props-latecomer,
  2026-12-05) found none at 18 spots (fixtures and the 16 gang pins): 4 to
  104 placed bodies each, every one static or kinematic. A third
  (props-host, 34 places, colliders' bodies too): none either; the
  kinematic ones by class mostly FakeDoor, VendingMachine, Door,
  ElectricLight, LootContainerObjectAnimatedByTransform, TV, CrossingLight,
  TrafficLight, plain `gameObject` (5 to 24 at some places),
  DestructibleRoadSign; 0 moving past part 0.
  `find_prop` (`tools/scenario.sh`, removed) asked it at `PROPS_AT`, the spot found
  last (`prop X Y Z` in `.cache/spots.txt`, an instance's under `.cache/instances/NAME/`), every fixture,
  then the 64 activity pins of every sort nearest the test field
  (`fixture pins 64 any`, `PROPS_PINS`), within `PROPS_RADIUS` m (50), a
  place within that of one searched this run skipped, for `PROPS_SEARCH` s
  at most (720; 480 until 2026-12-05); a spot with none is marked `noprops` there and skipped
  until every one is (the older `noprop` and `propless` marks are
  dropped). The
  nearest was read again by name (`props look HEX`): the line the
  scenarios took the prop from. (Before 2026-12-05: eight headings of
  `props look` at each fixture, and a known prop, `PROP_KNOWN` "SPOT HEX".)
  A body kinematic by design (the vending machine V faces at
  `kabuki-market`, 2026-11-28) or static (`simulated false`: the
  `ElectricLight` 48 m off at heading 45, `niwaki-plaza c728108ac4fc0403`,
  the known prop until 2026-12-05,
  the one props-host passed with on 2026-11-29 on touches earlier tests
  told; pushed on 2026-12-05 it rested where it stood, 0 touches) moves by
  no physics in any game: `props find` passes over it, `props push`
  refuses it, and a held instance is given back the kinematic state it
  had, not forced off. Entity props physics moves before a hit: none
  measured near the fixtures (above; §13.171: about 9 in 10 of the
  street's are world nodes; of 1,963 entity bodies counted in Kabuki, 4
  Dynamic and 144 left to their mesh).

## Open

- World nodes: run on 2.50 (props-guest, props-node-break 2026-12-05/06,
  pair-listen-far 2026-12-06), not on 2.51 (§13.312, its layout read
  offline). Still open: how fast the touch and the break are found in a
  busy street, whether calling the hit listener from the game thread is
  safe (the physics calls it), whether a physical destruction node's piece
  0 is the whole before it breaks and whether its pieces' draw follows
  their bodies.
- Whether `PhysicalCollisionEvent` reaches every placed physics entity
  (§13.169, unverified): `props-host` tells (no touch: no share).
- Whether every held body's filter reads back and goes back shape by
  shape (research §13.421, §13.425, offline): the scenarios that met
  `prop held colliding` no longer declare it, so one that still meets it
  fails and names the node and the step (the props report's `held bodies'
filters on: N read (M shape by shape), K not`).
- Rotation speed (protocol 55, `PropEntry.spin`, read from two reads of
  its orientation, `props::SpinOf`): a copy turns each state on at its own
  spin and blends them (`props::Track`), so a prop tumbling more than half
  a turn between two states turns its own way; not run in game.
