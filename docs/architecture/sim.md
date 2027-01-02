# The simulated second game

`tandem-peer` as a second game that plays: a referee on every message it
hears, a host world with NPCs and a story, a simulated V with goals and a
persona, all from one seed, so a session can be soaked, fuzzed and covered
with one copy of the game, or with none (`peer/sim/`, the `tandem_sim`
library; tests in `tests/referee_test.cpp` and `tests/sim_test.cpp`).

<!-- prettier-ignore -->
| Piece | File | What |
| --- | --- | --- |
| referee | `referee.hpp` | every message received, checked against the protocol and the authority table |
| scene | `scene.hpp` | what one game knows of the session (players, the host's NPCs, items, call, hub), from the endpoint's events; `Deliver` hands a model's message to the endpoint call a game makes for it |
| world | `world.hpp` | the NPCs round a game's V (every game's: per-player regions) and its answers to the others; the host's also time of day and weather |
| story | `story.hpp` | a scripted quest, played by a director that waits for the guests |
| V | `player.hpp`, `motion.hpp` | the simulated player and how it moves |
| social | `social.hpp` | what a game says of its V besides its body and goals (levels, lending, paint, presence, cues, hits taken, visuals, throws, blocks, heat, comms, time skips, trades, story gates, quest objects; the host's rules) |
| talk | `talk.hpp` | a V's minor conversations, listened in on by the players near, and its private romances |
| streets | `streets.hpp` | the world vehicles a game runs while it owns its area: traffic, parked and police cars, lights, chases, hand-overs |
| personas | `persona.hpp` | companion, loner, chaos, speedrunner, partner |
| game | `game.hpp` | one simulated game (endpoint, referee, models), `RunPair`, `RunParty` (3 or 4 games), the command line |
| coverage | `coverage.hpp` | which message types crossed the wire, which feature paths were taken |

## The referee

`sim::Referee` watches an endpoint's wire (`Endpoint::SetWireTap`: every
message as it crosses, either way, before anything is filtered, stamped or
applied) from one side, host or guest. It keeps its own record of what was
said (roster, NPCs, holds, lives, seats, items, epochs, digests, requests
awaiting an answer) and reports each breach with its rule:

- `referee: [rule] text`, a violation: the other game did what the protocol
  forbids, whatever the network does. Scenarios reject these lines.
- `referee-hint: [rule] text`: legal on the wire but suspect (a burst, a
  state held very long). Counted, never a failure by itself.

It is on in every `tandem-peer` mode (findings logged as they come, a
`referee summary:` at the end), in every `sim` game, and under the whole
doctest suite (`tests/main.cpp`: every endpoint a test makes is watched
through `Endpoint::SetCreationHook`). There a violation fails the test,
unless the test breaks that rule on purpose and says so first,
`test::ExpectReferee({"ids.unknown-npc"})` (`tests/referee_expect.hpp`);
hints never fail. The findings are listed by test at the end
(`referee-suite:`); `TANDEM_REFEREE_SUITE=0` turns it off, `=1` also prints
examples.

Each message has its speaker in `referee.cpp` (`SaidBy`: host only, guest
only, or either, checked by its own rules); a message without one does not
compile, and `tests/referee_test.cpp` checks that the other side may not
say a host's or a guest's message.

<!-- prettier-ignore -->
| Rules | Checks |
| --- | --- |
| `authority.host-only`, `authority.guest-only` | a guest sending what only the host says (the session, the world, the story, scenes, the region arbitration: `Regions`, `NpcHandover`, an unpinned `NpcOwner`, digests), the host sending what only a guest asks (pings, noises, resync requests, `DeviceUse`…) |
| `authority.not-owner` | since per-player regions (`regions.md`) an NPC's owner speaks for it: a guest's spawn outside its range of ids (`regions::Announcer`), a guest's health, hold, hit or reply for an NPC another game runs (`NpcOwner` moves it), the host passing us a request, a hand-over or another's word on an NPC our game does not run, or on one it does; the same for world vehicles (`traffic.md`: `TrafficSpawn`, `TrafficStatus` from the vehicle's owner, `TrafficHit`, `TrafficClaim` to it) |
| `authority.not-shared` | an owner's word to us (`PlayerHit`, `PlayerHack`, `NpcCue`, `NpcShotAt`, `NpcAnims`) on an NPC that left our view (gone "away": a link broke, its region's edge, a resync's set) more than 1 s ago and has not come back (`regions.md`, "What travels where") |
| `authority.not-yours`, `authority.own-state-back`, `authority.misdelivered` | a guest speaking in another player's name (heat, presence, cues and vehicle hits too); the host sending us our own state; a hit, hack, revive, crime or answer meant for another player |
| `authority.acting-while-down`, `authority.revive-self`, `authority.revive-not-down` | firing, grabbing or uploading while down or out (after 1.5 s of grace); reviving oneself, or a V that is not down |
| `authority.vehicle-not-yours`, `authority.accepted-on-dead`, `authority.state-after-gone` (hint) | moving a car while riding in someone else's; the host accepting a takedown on an NPC it said dead; an NPC still in the host's states 3 s after it went |
| `ids.unknown-npc`, `ids.unknown-player`, `ids.unknown-item`, `ids.unknown-loot`, `ids.unknown-offer`, `ids.reused` | names never announced (an NPC, a player, a world item's stack, a thing whose loot the host never listed, a regroup offer); an NPC id announced again as another NPC, or after it died or was disposed of (out of view and back, a link that broke and formed again, is the same NPC) |
| `oneshot.*` (`oneshot.loot-taken-twice`: more given of a thing than its list had), `authority.loot-ask-back` (the host asking a guest for a list), `authority.outcome-back` | the second welcome, a state sequence number repeated, a bag dropped twice, a death, a knock-out, a reward, a game over, a quest item or an NPC shot at us twice; an NPC knocked out after it died or was disposed of (npcs.md, "Outcomes"); a thrown object's end after it exploded or went (a knife may stick first, once: `oneshot.throw-end-twice`); one stack to two takers; the same hit byte for byte within 30 ms (hint); more health drops than our hits with nobody else fighting (hint) |
| `reply.unasked`, `roster.broken` | an answer (takedown reply, upload, pickup, pong, a turret's refusal) to nothing we asked; a roster without us or the host, with a player twice, or too long |
| `value.not-finite`, `value.range`, `value.clock` | NaN or infinite numbers; health, poise, damage, factors, tiers, phone actions out of range; a hit taken (`HitTaken`) off its V's body, by an unnamed attacker or a named nobody; flags no version knows (`NpcShotAt`'s, a cue's); a charge's step or level out of range; a state stamped more than 3 s from the host clock (a reliable one, late by its resends on a lossy link, up to the session's timeout more behind it; after a cut link, of the sender's or ours, that cut more: `Referee::LagUs`; a party tells every referee of its cuts, `Referee::NoteCut`) |
| `rate.over-budget`, `rate.events` (hint), `rate.bytes` (hint), `rate.digest-silent`, `size.over-budget`, `size.state-fragmented` (hint) | states, poses, cars, shots, NPC states, awareness, digests, pings over their budget, more resync requests than two per digest period (6 in 10 s at the game's 3 s; `Attach` reads the endpoint's timings, which tests shorten); a `PlayerState` over 64 bytes; an unreliable message over a datagram; no digest for six digest periods |
| `digest.diverged`, `digest.resync-loop` | our copy of a domain differing from the host's longer than two digests and a resync take; a guest asking for the same domain four times in a row (our resync does not heal it) |
| `epoch.backwards`, `epoch.unknown`, `epoch.unacknowledged` | an epoch going back; a guest naming a host epoch we never had; a guest still talking to us (heard in the last second) that has not acknowledged our new world within 5 s, or its link timeout + 2 s if longer |
| `breach.ungranted`, `oneshot.breach-twice` (Breach Protocol, `devices.md`) | the host passing on a breach it did not grant (no `kBreachApply`); one network granted to two players; also `authority.host-only` for a guest's granted breach or a `BreachResult`, `authority.not-owner` for an NPC's breach passed to a game that does not run it, `reply.unasked` for an answer to a breach we never made, `authority.not-yours` for ours granted in another's name |
| `authority.turret-taken`, `authority.turret-two-hands` (`devices.md`, "A turret in a player's hands") | a guest refused a turret another player holds again and again (once a second while it claims) for longer than a reliable message's lag (`reliableLagUs`: the refusal itself may come that late): its game never let go; the host passing on another player's hands on a turret we have held unrefused for 1.5 s, at least a reliable message's lag (`reliableLagUs`: the refusal may be late), and still say (one holder per turret, first come); also `authority.host-only` for a guest's `TurretBusy`, `authority.own-state-back` for one naming us as the holder |
| `authority.device-held` (protocol 28, `devices.md`, "A device's quickhack, on every copy") | the host passing on a `DeviceHack` of a device another player's hack holds (begun half a second or more before that one runs out); also `authority.own-state-back` for our own hack back, `value.range` for an unknown kind or a length past `kDeviceHackMaxS` |
| `listen.no-scene`, `listen.not-owner`, `listen.not-cast` (protocol 29, `scene-replay.md` §14) | a `ListenLine` of an owner's play we never heard of, one for another player's V or a pick (protocol 30) naming no V of the owner's, a line, a `ListenPose`, `ListenRig` or `ListenTracks` (protocol 36) by an NPC not of the owner's cast (a body up to a second after its scene's end is not a finding: it rides another channel; nor one whose cast comes within a reliable message's lag, `reliableLagUs`; nor one whose game went silent since, its cast lost on its last datagrams, until it speaks again or comes back under its id); also `authority.own-state-back` for our own conversation back, `ids.unknown-npc` for a cast naming an NPC we were never told of, `authority.not-yours` for a guest's in another's name |
| `authority.dead-npc-acts`, `ids.host-card-changed`, `story.undone` (hint) (protocol 27) | a boss's state or its scripted kill from an NPC said dead; a `ScriptedKill` of the sender's own V (`authority.own-state-back`); a car driven remotely (`Seat`'s `tandemRemote`) that is not its driver's (`authority.vehicle-not-yours`); an AI event without its count or a count without its event (`value.range`); another host card within one session; an open-world activity done that a later set lost |
| `revision.backwards`, `revision.reused` | a player's kept word numbered by its game (`Presence`, `Heat`, `Link`, `Waypoint`, `StatusVisuals`, `Stealth`, `VehicleCombat`; a player's car's `VehicleDamage`, `Gunner`) older than the last, or one number saying two things (a game that starts again counts from 1; 0 is the host's "none" for a leaver) |
| `reply.unasked`, `authority.own-state-back` (answers) | a guest's block or parry of an NPC that did not attack its V in the last 5 s (`Defended`), a trace's end that was never uploaded to it (`HackTraced`), a trade applied that was never committed to it; a vote or an end of our time skip we never asked; a guest reporting its own V's crime |
| `ids.unknown-trade`, `authority.misdelivered` (trades), `authority.not-yours` | an offer, an accept or a commit of a trade we are not in (a close may answer a request that never reached us), a commit naming neither of us, a request to another; a trade numbered as another player's (`MakeTradeId`) |
| `ids.one-person` | two living NPCs named as members of one community entry (`regions::OfEntry`) and announced within 1 m of each other, for over `Limits::onePostUs` with their owners linked, or one owner running both: one person, two bodies. Asked by the block alone (3 s with two games, 6 s with more); off elsewhere |
| `authority.not-linked`, `ids.reused` (placed), `oneshot.install-twice`, `ids.unknown-throw` (hint) | a tag from a player we are not linked with, both consents settled for 2 s; one placed entity for two living NPCs of one owner, or of two linked owners 3 s after their link (twins: `regions.md`, "Who owns an NPC"; apart, each world its own); the other game's `Install` twice; a throw's path or end of a throw never thrown |
| `value.range` (social) | levels outside 1..100, a scale of no player, rules a version does not know, presence flags, an unsorted or too long set of visuals, a link of an unknown mode or too many players, a ping of an unknown kind, too many tag targets, a reason no version knows, an invalid offer (`trade::Valid`), a vendor's death naming an NPC |
| `stuck.hold`, `stuck.after-leave`, `stuck.after-return`, `stuck.time-effect`, `stuck.revive`, `stuck.life` (hint), `stuck.call` (hint) | a takedown held 30 s; a hold, time bubble or revive of a player that left 2 s ago; a hold its old game made 2 s after a new game of that player came back under its id; a summoned car or an activity of a player who left (they go with it); slowed time for 3 min; a revive held 30 s; a V down 10 min; a call ringing 2 min |

What it found on the existing loopback tests: "Findings" below.

## The host's world

`sim::HostWorld` runs the NPCs around the host's own V (its region: they
go beyond 130 m of it, `regions::kLose`, not the 85 m of before; the endpoint shares them with the
linked guests) with a small behaviour machine: idle, patrol,
alerted (a noise, a traced hack), combat, cover, staggered (guard broken,
stunned), flee (civilians), held, unconscious, dead. Each perceives every V
by distance, its visibility, crouching and camo (meter rising, detection,
`NpcCue` CombatStart to that player's game, losing them after 8 s unseen);
ranged NPCs keep their distance and fire in bursts (`NpcShotAt` to a guest,
whose game decides the hit; `NpcShot` for everyone), melee ones close in
(`PlayerHit`), netrunners hack guests (`PlayerHack`); its fighters fire at
a rival gang's NPC another game runs (a proxy within 25 m, 2 m for a blade;
one of their own record is a friend) as NPC strikes, merged per pair
(`HostWorld::CrossFire`, `combat::NpcStrikeMerger`, `combat.md` "Hits
between NPCs"), and a boss's eye flares are a pulse (`bosses::PulseBook`).
It answers guests by
the real host's rules: strikes by `combat::StrikeLoss` (non-lethal knocks
out, health and poise, guard broken, wounds, a dead NPC ignores hits),
effects and uploads (one upload at a time per target, `NpcHackState`
started, done or failed), takedown requests with the refusals of
`Takedowns.reds` in their order (gone, held, too far, conditions, not
yours), slowed NPCs in time bubbles (`sync::TimeBubbles`), the world's time
and weather, the pause menu, quest items on corpses, bodies cleared after
40 s, NPCs out of its region despawned, a new wave a while after the last
fighter fell, everything rebuilt on a fast travel. It writes protocol
messages; the endpoint keeps the session's record and its digests from
them, and `HostWorld::Check` compares the world with that record every
second (`sim-check:` on a difference).

Protocol 27's flows (`bosses.md`, `story.md`, `npcs.md`): every wave after
the first brings a boss half the time (`HostWorld::Boss`, Oda's record),
pinned to the host's game, with its attach-time effects (masked, phase 1)
and its one weak spot (the mask, as the real Oda's) said as a `BossState` with its spawn, again on each
change and every 2 s; its phases by its health (70 %, 35 %; the last adds
`Oda.Emergency`), its weak spots drained by headshots (the mask's breaks
it: `Oda.Masked` off), its behaviour's AI events (`BladesOn`/`BladesOff`,
counted in `NpcAnim.aiEvent`, `aiSeq`, 1 to 255) while it fights, and at
its last phase its scripted kill of the guest it fights (`ScriptedKill`).
An NPC that enters a fight shouts a voice trigger (`NpcVoice`
`kVoiceTrigger`: a variation of its number, a VO context), taunts now and
then, a fleeing civilian says a context line. A wave fought and cleared
is an NCPD activity done: the whole set as `OpenWorldDone`, the first word
(empty) at the world's start. One host seed in two says a `HostCard`.

## A guest's world

Every simulated game runs one (`regions.md`): a guest's (`Config::host`
false) is the same NPCs and rules round its own V, with ids of its own
range (`regions::MakeNpcId`, a counter that goes on across rejoins), and
none of the session's world (clock, weather, difficulty, open world,
crimes reported to another game). Either world spawns only where its game
runs the area round its V (`Endpoint::OwnsArea`: apart, or not deep in a
higher-ranked linked player's region), so a guest away from the host plays
in its own live city and one beside it adds nothing. Its NPCs fight both
Vs (`NpcShotAt`, `PlayerHit`, `PlayerHack`, `NpcCue` to the host's game
when it shows them; `ShotHit` back to the owner), its boss is pinned to
its game (`NpcOwner` `kNpcPinned`) and holds its region while it fights
within 60 m of the guest's V (`regions::kRadius`; `RegionHold`: it ranks
first, none of its NPCs is handed over; `regions.guest-boss-fights`;
held while merely up, `regions.guest-boss`, from the first wave, it held
near every tick of `regions.guest-runs` and the host near it reported
none of the guest's crimes), says its
`BossState` and its `ScriptedKill` of the host's V, and takes the host's
V's `WeakSpotHit`; its deaths, corpses, quest items, levels, placed NPCs
and vendors are its own word. The host's V hits, hacks and grabs them by
messages to their owner; each game's V acts on its own world's NPCs
without one (`Game::Route`). The host's quest NPCs and its scene's actors
are pinned to it.

Hand-overs both ways follow the endpoint's arbitration: given
(`events::NpcGive`), our body stays a proxy in our scene; taken
(`NpcTake`, asked or inherited), our proxy wakes up as ours from the
record and the state. A guest that leaves or vanishes forgets its world
(the host inherits what its V is near); its rejoin spawns anew. Its V's
goal `roam` sprints 120 to 230 m from its partner (past `kKeep`, often
past the link) and lingers: NPCs that chase it are handed to it, those it
leaves go to the other V or away. Coverage: `regions.*` (apart, linked,
give, take and inherit on each side, a guest's NPCs, boss and hold, the
host's V's requests and weak spots to a guest's NPC).

## Conversations

`sim::Talk` (`scene-replay.md` §14): every 20 to 50 s (by pace) a V that
is up, on foot and free (no story scene of its game's on) talks with an
NPC within 10 m that fights nobody, its own world's or another game's
proxy, 15 to 45 s. Three in four are minor: said as the plugin's
`listen::Stage` says them (`ListenScene` on each change and every 2 s,
its cast those within 12 m, held by a hub now and then, its V's pick a
silent one, said as its V's line `kListenPicked` once the wait is over, or
spoken), a `ListenLine`
by the NPC or its V in turn, its subtitle hidden at its end or cut
before it, its actors' bodies ten times a second (`ActorPose`, which the
endpoint sends as `ListenPose` while another V is near) and faces (a
`RigPose` and a `RigTracks` each, sent as `ListenRig`, `ListenTracks`;
`listen.face`); over when its
time runs out, its V leaves it or its NPC goes. One in four is a romance:
played, never said. Each game hears the other's while the host counts it
in the audience (`Listened`): the V comes near mid-scene, stays, walks
off. `PairCheck` holds each listener's record (`ListenHeard`) to its
owner's word: the same play, scene and flags while the host counts it in
the audience, its cast the NPCs that listener shows, nothing otherwise
and nothing ever of a romance, and the audience to the distances (linked
and within 30 m of its staging: in it; 60 m past its radius: out).
Coverage: `listen.*` (minor, private, lines, cuts, holds, picks silent
and spoken, bodies, heard,
from the start, came mid-scene, walked off, a romance with the other V
near).

## The story

`sim::StoryDirector` plays a `.story` file (the `host --story` format of
`tools/scenarios/story-host.story`) or its own quest (every story message
once: snapshot, journal, tracked entry, a call, lines, a hub and its pick,
tiers, a story effect, a private scene, a cinematic, a reward, Johnny, a
braindance), and adds `await answer|suggest SECS` (the story's clock stops
until a guest answers the call or suggests an option), `cinematic SECS` and
`loop SECS`. Rewards go once, to the guests near the host
(`story::Participation`); a looped quest pays nothing again. The story's
clock runs at the game's pace, its waits and cinematics as many times
shorter: a 30 s seed at pace 4 plays the whole quest, its scene too
(before, a fuzz seed never reached the scene at 30 s on the story's clock).

The default quest also plays a scene (`scene HASH TIER` … `scene end`:
its `SceneState`, a cast of up to three of the host's NPCs near its V,
said again when an actor falls, `sceneline`, `sceneprop`, `sceneplace`
with their ends; each actor's body ten times a second, `ActorPose`, and
its face, `RigPose` and `RigTracks`; the cinematic's `SceneCamera` twenty
times a second), its gameplay restrictions (`restrict on|off`), the quest
prefabs of a phase (`prefabs on|off`), a text a guest answers (`text
HASH CHOICE...`: a journal entry of the phone's thread, notified, and its
reply choices made active; a guest that answers picks one 1 to 3 s on,
`PhoneReply`), a car for the garage (`unlock VEHICLE QUEST`, a
`VehicleUnlock` to the guests near, once) and the point of no return
(`noreturn prompt|checkpoint`, a `NoReturn` once: a replayed quest says
nothing). A guest asks to use a quest object of the host's on
its way (`QuestInteract`); the host's game answers it (performed, the
guest's own, or busy).

## The simulated V

`sim::SimV` picks goals by its persona's weights among those the scene
makes possible: follow, wander, fight (ranged or melee, headshots, a
finisher once the guard broke), hack (upload, then the effect when the
upload is done), Sandevistan, takedown (grab, takedown or knockout, carry,
throw, drop or dispose), drive, ride in the partner's car, fast travel
(epoch, then a regroup offer), regroup, metro, another world (guests), pause
menu, camo, drop and loot items, go down, hack the partner's car, a grenade,
dial a call (guests), take a turret, kick a prop, look through a camera,
drive its own car remotely. It answers the session as its game would: hits hurt;
shots fired at it land by the AI's odds (`ShotHit`); at 0 health it goes
down when another V is up and out otherwise, down alone for 3 s is out, out
for 10 s respawns beside its partner; a helper revives a downed partner
(10 s within 2 m; hit or downed, it calls the revive off), answers the host's calls and suggests at hubs, picks up
what others drop, accepts regroup offers (not from a turret's seat). As host, its requests on NPCs go
to its own world, with no message, as a host's V hits its own NPCs.

Its car is summoned (`OwnCar`, `garage.md` 1a): it drives in from 35 m
away on its own (`kOwnCarMoving`, our `VehicleState` stream is it while
we sit in nothing), honks at our side (`kOwnCarArrived`) and we get in;
or it is already out beside us; or parked near, we walk to it. Out of it,
it stops where it stands (flags 0); a fast travel leaves it behind (no car
out). Parked within 120 m, we may drive it remotely: `Seat`'s slot
`tandemRemote`, an `Activity` of kind Remote (sort Vehicle, said again
every 8 m), the car's stream while our body stands. A camera's view is an
`Activity` (sort Camera); a partner's eyes (`optics`, within 200 m) an
`Activity` of sort Optics naming it, our body still, while every V offers
its own view each tick (`OpticsView`: its endpoint sends it only to one
looking, linked; the referee's `optics.unwatched`; a V that looks so
makes its first two picks it may, 10 s apart, looks: the every-type gate); a turret is taken by its place (the field's two
are spawned: `devices::PlaceKey`), our view its own (sort Turret), our
hands on it five times a second (`TurretHands` `kHandsByPlace`, firing at
the NPC we fight), let go at the end; refused (`TurretBusy`), we let go
at once and claim it no more for 10 s, a refusal that came after we left
it too, as the plugin's `TandemTurrets.Refused` (chaos claims one another holds; a V that likes turrets, seeing
another V's hands on a turret within 50 m while it follows or wanders,
wants its turn: chaos at once and from whatever it does on foot but a
takedown, the others half the time; the host's first pick once a guest
is within 40 m takes a field turret if it likes them, the turret race,
and holds it 30 s of real time (raced once more when a down
or a load cuts the hold short; a turret another V's hands or view are on
is not free), a guest answering the host's hands from 100 m at once,
whatever it does on foot, or at its next pick when it heard them busy (a
seat, a menu, a load), till the host refuses it once; a turret's task counts its walk at half a
run in real time, apart from its paced time; a test proves the refusal
crosses within a short seed). The field's props are five
placed entities and four bodies of two world nodes (`FieldProps`: a node
named by `props::NodeId`, a body by its instance; a hard kick, over 4 m/s,
breaks a node's body: a `Fracture` of its instance, `props::NodePart`, and
every game's copy is broken): a kick moves ours when our game runs the
area and nobody else speaks for it (`PropStates` ten times a second,
`PropRest` once still for 0.5 s), else it goes to the prop's speaker or
the area's owner (`PropPush`), whose game moves its own and says it (a
push on a prop it never met, a real game's street prop, finds it where the
pusher's stood, as a real game's body; along the ground only, the mock having
no floor: the pusher's fall followed rested ours under the street, which the
real host's body then fell through, soak-host 2026-12-22), or refuses it as the script does
(`props::AnswerPush`: broken here, or `props::kMaxFollowed` of ours moving
already); while its world stands still (its V out, on its death screen,
or 1.5 to 2.5 s of loading after a travel or a save load) it answers late
(`PropRefused` `Late`, as the plugin's net thread answers what its script
took no word of: `props::PushUnheard`); its states say the 16 nearest a V, those left out first next
round (`props::Budget`; soak-guest 2026-12-06: 41 pieces moving, the 16
first by key said, 13 put back on the guest);
another game's word holds ours (2 s, then our own physics again). A
scripted kill sends our V where its owner's game sent our puppet, and the
fall is out (up again beside the partner 10 s on). It hears its partner's
car, remote views and drives, the host's bosses, AI events, voice lines
and open-world sets, and credits what a set adds after the first.

Its body's pose goes beside its state (`PoseState`, thirty times a second:
the legs and arms swing with its speed, the spine leans, crouched or
lying when down; the endpoint sends it as `PoseFrame`). In vehicles
(`vehicle-combat.md`, `traffic.md`): it gets into a world vehicle another
game shares (goal `steal`, a parked one within 60 m first, one on the move
cut off 4 m ahead: `TrafficClaim` within 3 m; the car is its own once the
owner says so, `TrafficGone` taken), bails out of its car on the move
(`VehicleExit`), fights from the driver's seat or with the car's own
weapon (`VehicleCombat`, `Shot`, `MountedFire`), asks the gunner seat of
the partner's car as a passenger and aims and fires it (`GunnerRequest`,
`Gunner`, `GunnerAim`), bumps the partner's car (`VehicleBump`), runs
NPCs down (`NpcRam` with its strike) and runs into world vehicles
(`TrafficHit`), quickhacks one (`TrafficHack`) or, hostile, shoots out the
partner's tyre (`VehicleHit`: the owner says its car's `VehicleDamage`).
For the every-type gate, each of these has a sure path, and a test proves
each crosses within a short seed: a hostile V, from whatever it does on
foot, once a session shoots its partner's car within 70 m (a tyre of one
driven, a window of one parked), quickhacks it driven (`VehicleHack`) and
a world car within 40 m (`TrafficHack`), shoots one (`TrafficHit`),
and throws a grenade at its
partner's feet within 30 m (`AreaHit`: a hostile host's rules have
friendly fire on); a hostile guest's first picks go to a world node's body
within 40 m (three at most), its first kick at one hard enough to break
it, and 2 s on it kicks the pieces, a push through the host: the game that
runs the area knows it broken and refuses it, or the host answers that the
guest's own game runs it (`PropRefused` `Broken` or `Yours`); a guest
that bursts (chaos, companion) fires in the air within 40 m of its
partner, on foot or from a seat, six times, from 8 s after it first
came near and 5 s apart, once its link holds (a `Noise` goes only to linked
games), not while a boss of its own holds its region (the host reports
nothing there), and the host's civilians within 60 m report it
(`Crime`); a guest that likes riding takes
its first ride, from a pick or from whatever it does on foot but a
takedown, once its
partner is at the wheel within 25 m, and asks the gunner seat
(`GunnerRequest`, `GunnerAim`); the car run is a speedrunner's
first pick once its partner is within 60 m (till then it wanders near,
twelve times at most): the host gets in its car, out beside it at once,
and waits 20 s at the wheel, a bump letting it go; a guest sprints under
optical camo to a car of the host's street (parked within 50 m, else any
within 90 m; another if that one became its own on the way), steals it
(`TrafficClaim`) and drives it straight into the host's (`VehicleBump`).
On the car run, and while it waits for it, a hit leaves a V at 1 health,
never down (the street's fights downed every one before its car); so
does the turret race, the host's hold and a guest's turn till the host
refused it (the NPCs a hostile guest's grenade and bursts woke downed
one or the other before `TurretBusy`). A
speedrunner downed and not revived within 8 s is out. A
weak spot it breaks on a boss's proxy goes to the boss's owner
(`WeakSpotHit`), and a netrunner's trace that ran to its end on our V too
(`HackTraced`).

Street races (`activities.md`, "Races"): a drive at its wheel starts one
a third of the time when another V is within 80 m: `Race` `Route` and
`Info` on the grid (its start line, three checkpoints 60 m apart down the
road, the car), 4 to 6 s braked there, then running (`Info` every 2 s);
a V within 80 m of the grid that follows, wanders or drives joins 60% of
the time (chaos 90%), in its own car (`Join`; the starter's `Seat`, a slot
or none once running), drives to the line, then through the checkpoints
(`Progress` at each within `races::kRadius`, the last one finished). The
starter says the board every 3 s while someone races it (`Standings`), and
once every racer finished or 8 s after its own finish, the last board, a
`Reward` to each joiner that finished, `Info` over; its drive ending first
abandons it, a joiner's leaves it (`Join` out).

`sim::Motion` moves it: real play when there is some (`recordings/play/*.tplay`,
the game's own V), cut into on-foot clips of 3 s (no car, water, ladder or
workspot), each laid down where the V stands and turned toward its goal, the
next stitched where it ended, with the recorded movement flags and stances;
without recordings (or crouched), a plain walk at the game's speeds (1.5,
4, 6.5 m/s) with its flags.

## Beyond the body

`sim::Social` is what a game says of its V that is neither its body nor
its goals, and how it takes the others' word of the same kind. At its
join: its level (up one now and then; the host's endpoint works out the
session's), who may drive its cars (a loner nobody), its link (everyone;
a loner nobody, and it declines a link asked of it with `LinkDecline`; a
speedrunner its partner by name), its story gates, and in one game in
three what its own `tandem.ini` turned off (`Degraded`); the host also its
`Rules` (friendly fire and enemy scaling by seed; friendly fire always for
a hostile host). Its car's paint once
it sits in it. Its party HUD (`Presence`: health, in combat, in a menu)
on each change. Its shots' ends and blows' landings (`Cue`), each hit it
takes as its game ran it (`HitTaken`), the visuals of its Sandevistan
and camo (`StatusVisuals`), its grenade's flight and its knives'
(`Throw`, `ThrowPath` four times a second, `ThrowEnd`: a knife sticks,
then is picked up), a blow of an NPC blocked or parried now and then
(`Defended`: the NPC staggers in its owner's world). Its wanted level
(`Heat`: a crime its own world saw, or one another's witnesses reported
with `Crime`; the police search, blink and give up). Its pings in a fight
(`Mark`, a danger when pinged again, withdrawn when the goal ends), its
scan of a hack's target for the players linked with it (`Tag`), a pin
where it goes (`Waypoint`). Now and then a time skip (`TimeSkip`; the
others answer by their game's conditions, a loner never: it lapses;
chaos takes its own back) and, beside its partner, a trade (`Trade`,
`TradeOffer`, both confirm, the host commits, each applies it once).
Its game's install and mods are said at the join (a few of a pool by
seed): a mod it lacks has its names asked (`ModList`) and its stand-ins
said to its owner (`Substitutes`).

`sim::Streets` runs the world vehicles round a game's V while its game
owns the area (`Endpoint::OwnsArea`): up to four (traffic, parked, police)
spawned 40 to 90 m away, down their streets ten times a second, gone past
170 m; hits make them flee, burn and be a wreck (`TrafficStatus`,
`VehicleDamage` of the street car), cleared 20 s on; a quickhack brakes
one; a claim makes it the claimer's car; a police car chases a wanted V
near it (`Chase`, its siren); the street's three lights change and are
said round our V (`TrafficLights`). When another game takes the area
the endpoint asks for them (`TrafficGive`: our car as it stands) or
hands us its own (`TrafficTake`).

The host's world adds each NPC's level (`NpcLevel`), its scale under the
rules' enemy scaling (`NpcScale`: the players within 100 m), placed NPCs
and vendors (`NpcPlaced`, `NpcVendor`: a placed one's death is the
endpoint's `NpcDeath`), each hit's reaction and each fall's
(`NpcReaction`), a body's rest 1.5 s after it fell (`CorpsePose`: a
real Tyger Claw's 22 settled bodies, `GangerRest`, only for a record of
that measured rig and a body that lost no part (`NpcWound`); a game lays
no ragdoll of another count), a
civilian's crime report on a guest that hurt it, killed it or fired near
it (`Crime`, gunfire heard: a guest's first always, then 30%; our own
V's go to our own heat), and answers a guest's
`Defended`, `HackTraced`, `WeakSpotHit` and `NpcRam` (its own V's weak
spot shots are its strikes' `kStrikeWeakSpot`, drained in its own world).

## Personas

<!-- prettier-ignore -->
| Persona | Plays | On the session |
| --- | --- | --- |
| `companion` | near its partner (4 m), fights with it, rides with it, revives it; turrets, props, a camera, a remote drive now and then; roams far a while | — |
| `loner` | 400 m away in its own region (its world's NPCs, shared with nobody), drives its summoned car and drives it remotely, fast travels | never comes to regroup offers, never revives |
| `chaos` | everything, twice as fast; hits right after a world is rebuilt and kicks a prop of it, grabs what just died or someone else holds, lets go early, claims a turret another V holds, kicks props another game moves and a prop as another V goes out (its game standing still), roams far | leaves and joins again every 45 s, half the time with no goodbye; 40 ms, 60 ms jitter, 15% loss, 5% reordered each way |
| `speedrunner` | the car run first; fast travel, cars (summoned, driven remotely), the metro, Sandevistan, roams far | — |
| `partner` | as `companion` (turrets, props, a camera, no remote drive), but never goes down by itself (downed by an NPC and not revived within a minute, it is out, then up beside its partner), pauses, hacks a car, calls or goes elsewhere: the bot of the player's own sessions (`tools/play-session.sh`), so it never stops their game (a V down blocks waiting) | — |

## A party

`sim::RunParty` (`sim-fuzz --players 3|4`): a host and two or three guests
in one process, what a pair cannot play. The guests arrive in turn (guest k
at 15 % of the run times k - 1: a join mid-session, into a world already
fought in); each game plays through a network of its own, its persona's or
one of `clean`, `wifi` (15 ms, 1 % lost), `far` (120 ms), `bad` (60 ms, 40 ms
jitter, 6 % lost in bursts, 3 % reordered), by seed; one seed in three the
host quits at 60 % of the run and hosts again 2 s later on the same port, a
new world (the guests' games try again every 3 s, as the plugin does, and
must all be back); one seed in three guest 1's link passes nothing for 4 s
at 40 % of the run (`PartyOptions::cutAt`: said silent, heard again); one
seed in two a game one protocol behind knocks a
third into the run and must be told `compat::RefusalForGuest`'s words, the
session none the worse; one seed in four the host loads a save of its own
inside the session at 30–35 % of the run, one in four the last guest at
50 %, one in four both (`Game::LoadSave`: what the net thread does at
`Runtime::TakeWorldAnew`, `Endpoint::OurWorldAnew` and a guest's
`AskResync`, its world's NPCs, cars, doors and V's state the save's, said
again as the game's new scripts say it: its look, its hands, on foot,
`SimV::SaveLoaded`).
Chaos guests leave, vanish and return as in a pair.

Every wire is refereed. `PartyCheck` (`game.cpp`) holds, with the pair's
graces (again after anyone comes or goes; a guest still in the host's old
session, its goodbye lost, is not of the new one; one knocking as the host
quit, unwelcomed when it hosts again, is, on that connection): each guest to the host as the
golden traces' pairs are (`sim::EndpointRecords`, the device record's
digest among them); every V's life on every
guest and every V's presence on every game (a copy behind while its owner's
next revision came less than the grace ago is on its way: `PresenceTrail`); the NPC domain each guest
shows, record by record (one same difference past the grace, the copy's value in it, not a run of
others each healed in time: `LastingDifferences`); one game per NPC across all the worlds at every
moment (told at once), none that nobody runs or that the record gives to
another; each guest's link over 5 s (the busiest is in the result; at the
game's own pace, over 256 kbit/s up or 384 + 256 per further player down is
a failed check: faster, the goals' own messages come faster too).
`tests/sim_test.cpp` plays four for 26 s, all of the above in one run.

## The block

One city block that stands in every game (`peer/sim/src/block.cpp`,
`sim::RunBlocks`; `tandem-peer sim-fuzz --block`): the worlds above each
spawn their own people and cars, so no two games ever held a copy of the
same one, and the faults of that (a person twice, or on one screen only)
were found in the real game alone. Here every world has the same placed
people (a community entry of three alike, closer than `twins::kReach`; one
of two; a vendor) and parked cars (one the game may take out of its world,
two it may not), and passers-by of its own. Each game streams them in and
out round its V, and shares, holds back, pairs, hands over and buries them.

- **Real**: the endpoint, the referee, the rules (`npcs::`, `twins::`,
  `regions::`, `traffic::`). **Written again by hand**: what `Npcs.reds` and
  `Traffic.reds` do between the rules. A change to those rounds is made in
  `block.cpp` too, or the block goes on testing the old one.
- **The check** compares bodies, every 50 ms: near a V (40 m; 60 m for a
  car), each person and each parked car is one body on that screen, never
  two, never none for over 2 s (`kBlockGrace`); a passer-by one V has near
  is on the linked player's screen beside it; an entry's dead stay dead.
- **What a V does**, by seed or by a plan: walks and jumps between the
  corner and the places past an owner's reach and past the links, leaves,
  is killed, joins again in the same world, loads a save, kills a person
  (also as it is handed over, or as it is taken), pushes the crate as its
  area changes hands, moves a parked car.
- **`BlockRules`**: each fix it stands for can be turned off, and
  `tests/block_test.cpp` plays each fault with its fix off (it must be
  told) and on (it must be clean).
- **It never proves** that the scripts do what `block.cpp` does (the VM
  tests: `tests/scripts`), nor what the engine does with a body asked for,
  faded or hidden.

## Soak

What must hold however long a session lasts, checked in every simulated
game:

- **Nothing kept past its owner.** `Endpoint::StaleRecords`
  (`core/src/endpoint_soak.cpp`) names every record kept per NPC, world
  vehicle or player (68 kinds: health, holds, animations, owners,
  hand-overs, encoders, statuses, chases, presences, lives…) whose NPC is
  neither shared nor a body, whose vehicle or player the session no longer
  has. One still there 20 s on is counted by kind (`sim-soak:` once a kind
  a game; `sim-fuzz: soak:` the lot): kept for good, one more for every NPC
  that streams out. A count, not yet a failure: "Findings" has what is
  left.
- **One owner per piece of state at every instant**: the pair's and the
  party's "NPCs' owners" and "two games run npc(s)" checks, under
  hand-overs, inheritance, rejoins and the host hosting again.
- **Digests converge after loss**: `digest.diverged`, `digest.resync-loop`
  on every wire, the `bad` network and chaos's (15 % lost) included.
- **State applied once, one-shots never twice**: `Game::Applied`
  ("Coverage"), `oneshot.*`.
- **Bandwidth**: the party's link check above; `tests/budget_test.cpp`
  has each stream's own budget.

## Running it

- `tandem-peer sim --role host|join [ADDRESS[:PORT]] --persona P --seed N
--minutes M [--story FILE] [--play-dir DIR] [--pace X] [--no-link]
[--body female|male] [--look-keys DIR]` (or
  `task sim -- …`): one simulated game against the real one. Its V wears a
  real V's body, the keys `tandem-peer` saved from a look heard
  (`~/.cache/tandem/looks/<body>.keys`, `tandem/sim/looks.hpp`; the body:
  `--body`, else male when `male.keys` is saved, else female; without the
  file, the look the game's creator starts that body with), in random
  clothes of its persona (the same at every rejoin). It logs its
  goals, the session, the referee's findings and its own checks, and at the
  end the coverage report and `sim summary: … N violation(s)`; it exits 1 on
  a violation or a failed check.
- `tandem-peer sim-fuzz --seeds K [--first N] [--seconds S]` (`task
sim:fuzz K=50`): K pairs of simulated games in one process over loopback,
  each seed its own pairing of personas; one coverage report for the lot;
  fails on any finding. Each pair's records are compared every 250 ms
  (`PairCheck`, `game.cpp`): each player's summoned car as the other
  endpoint keeps it, every boss state the guest is shown, the props'
  rests (their digest), the open-world set the guest's game heard, the
  host's card, each NPC's outcome (up, down, dead) on the game that shows
  it against the game that runs it, and no body shown that its owner let
  go (npcs.md, "Outcomes"), and what each endpoint keeps of the other (the golden
  traces' pair check has the endpoints' part: `sim::EndpointRecords`,
  `golden.cpp`, recordings.md); a difference longer than its grace (8 s at pace 1,
  less faster, from 4 s; again after every rejoin) is a failed check.
  `--trace-dir DIR`: each endpoint's golden trace (`seed-N/host.ttrace`…);
  `sim --trace FILE`: its one endpoint's, as `tandem-peer`'s own (the
  golden traces `tools/scenario.sh` adds to every mock player: soak-host,
  soak-guest).
  `--players 3|4`: parties ("A party") instead of pairs, each game's golden
  trace with `--trace-dir` too (`seed-N/host.ttrace`, `guest-K.ttrace`,
  `guest-K-2.ttrace` its next session, `host-again.ttrace` the host that
  hosts again). Its last lines: the coverage, `sim-fuzz: soak:` ("Soak"),
  the seeds that failed.
  `--keep-failed DIR`: every seed's golden traces and whole log (with
  `--quiet` too) under `DIR/seed-N`, each game's wire journal in the log
  (below); removed when the seed passes, kept when it fails, with a line
  `kept in DIR/seed-N; again: tandem-peer sim-fuzz …` that plays it again.
- **The mix** (`--mix`, `--players 3` or `4`; shards `mix0` to `mix3` of the
  Fuzz workflow on `rc-*`, each night and by hand): in every seed the host
  loads a save at 0.4 of the run, one guest's link passes nothing for 4.3 s
  from between 3.5 s before the load and 1 s after it, and the last guest
  starts from 1 s before it to 0.5 s after. 12 s a seed. The run says in how
  many seeds the load met the cut and the join (within 2 s); fewer than three
  in four fail the shard. Red seeds of before the mix are played with it, as
  they were (`tools/ci-fuzz-shard.sh`). In every party a guest the host drops
  within 3 s of its link's return is a failed check. Found by it (2026-12-24): a guest
  dropped although its link was back after 4 s (`session.md`, "Liveness").
- **The storm** (`--storm`, `--players 3` or `4`; shards `storm0` to
  `storm3`, as the mix's): in every seed the host's line is gone for 7 s, at
  0.3 of the run: every guest's link passes nothing, one joining then
  included (it starts from 1.5 s before to 3 s after). Past the 5 s timeout,
  so each guest loses the session; the host loads a save meanwhile, or
  quits as they come back and hosts again. 36 s a seed. Every guest must be
  in the session again, under its own id where the host keeps places
  (`Timing::grace`); a shard in which too few lost it fails.
- `sim-fuzz` runs on simulated time (`testing.md`, "Simulated time"): a 30 s
  seed takes the time it computes. `--real-time`: the machine's clock.
- **The wire journal** (`Referee::OnJournal`, `GameOptions::wire`; on
  with `--keep-failed`): a line per message of the ownership domains each
  game's referee sees, sent or heard (`host: wire to 3 NpcOwner owner 3
flags 0x0 | npc 5: player 3's, shown`): the roster, welcome and goodbye;
  NPC spawns, gones, owners, hand-overs (asked, given, answered), sets,
  reactions, epochs, regions, holds, resyncs and owned digests; shared
  vehicles' spawns, gones, owners, hand-overs, claims and sets; each with
  what that referee believes after it (who runs the NPC or the vehicle,
  whether the NPC is still shown to it). Beside the games' own lines (an
  NPC given, taken, inherited, released) and the party's `party: twice:`
  / `party: twice over: … after S s` (when two games began to run one NPC
  and how long it lasted), in one log on one clock.
- `task sim:fuzz:asan K=N` (`-- --seconds S`): the same seeds from a
  `tandem-peer` built with AddressSanitizer in `build/asan`.
- **In CI** (`.github/workflows/fuzz.yaml`, "Fuzz"): that build, then eight
  shards of 25 seeds of 30 s at pace 4 (three of pairs, two of three
  players, three of four), four to a runner (`tools/ci-fuzz-shard.sh`), on
  every pull request that touches the session's own code (the paths in
  `fuzz.yaml`: endpoint, session, relay, protocol, npcs, `peer/sim`…), on
  every push to `rc-*` that touches `core/`, `peer/` or `vendor/`, and every
  night with other seeds (the day of the
  year in millions); by hand with its own seeds, count and length. On
  simulated time, and except on a pull request the same seeds on the
  machine's clock beside it (`real clock` in the names). A
  finding, a sanitizer report or a leak fails its shard; its log and the
  job summary name the seed and the command that plays it again, and the
  runner's artifact `fuzz-failed-CLOCK-SHARDS` (a week; a folder per shard) holds each failed seed's
  `--keep-failed` folder and the shard's log. Each shard also keeps the
  message types its games never sent nor heard (`fuzz-coverage-CLOCK-SHARDS`),
  and the job `sim fuzz coverage (every message type, …)`, one per clock, fails when a type
  crossed in no shard of that clock (on a pull request the fixed seeds
  `1 + 1000 * shard` on: "Coverage"). The laptop builds nothing: CI's `core-build` artifact
  (`build/linux/peer/tandem-peer`, a day) and `sim-asan` (three days) run
  as they are (on NixOS through the loader, with GCC 16's `libstdc++`).
- `task test` runs pairs headless (`tests/sim_test.cpp`: companion and
  companion, companion and chaos, speedrunner and loner, two games on the
  older wire, at four times the pace and with short digests) and expects
  no violation and no failed check; the default story says every story
  message within a fuzz seed (its first 25 s at pace 4).
- Soak scenarios (`tools/scenarios/soak-guest.sh`, `soak-host.sh`;
  `PERSONA`, `SEED`, `MINUTES`): the real game against a simulated host or
  guest for ten minutes.
  `soak-host` runs for as long as an instance stands empty: `touch` the
  file it names (`.cache/instances/NAME/soak.stop`) and it ends with its
  verdict for the minutes it had. That verdict has a `watch:` line for each
  thing no scenario waits for, read from the log by `tools/soak-watch.py`
  (usable on any game log): a watched record destroyed or its count absurd,
  a partner out of a seat without its movement controller for 5 s, a car
  twice on this screen, the slow ticks (a figure), and the engine's crash
  dumps. People twice, and anything twice on the partner's screen, are not
  watched: this game's log does not tell them.

`tandem-peer sim-fuzz --block [--players N] [--seeds K] [--first N]
[--seconds S]`: the block, all the seeds side by side in one process, a
failed one's plan printed with the command that plays it again; in the Fuzz
workflow, 8 seeds a shard (120 s each at night): with two games a failed seed
fails the shard, with more it is in the summary alone. `seen by a V`, in
the last lines: how long someone was twice or missing before a V's eyes. On
2026-12-26, 100 seeds of 40 s each: two games 0 failed, three 1, four 3 (a
person twice for 3 to 5 s, one living person too few after a kill).

## Coverage

`sim::Coverage` counts every message type sent and received (from the
referees) and every feature path the models declare and take (`npc.*`,
`world.*`, `story.*`, `v.*`, `session.*`). Its report says what a run never
touched: message types that never crossed either way, feature paths never
taken. Every alternative of `proto::Message` crosses in a fuzz run: the
Fuzz workflow's coverage job fails on one that crossed in no shard
("Running it"). The plain twins of the compact forms cross from games on
the older wire (`GameOptions::legacyWire`, `Endpoint::SetCompact(false)`:
`PlayerState`, `PoseState`, `NpcStates`, a scene's `ActorPose`; such a
game asks for its V's plain hits on another game's NPC as `NpcHit`, which
every owner still applies): one host in three and one guest in four of
the pairs, one game in three of a party (`sim-fuzz` names them
`PERSONA/legacy`).

Each game also checks that what its endpoint reports reaches it once per
change (`Game::Applied`): a `BossState`, an `OwnCar`, an `Activity`, an
`OpenWorldDone` set or a `PropRest` equal to the last one of its kind is a
failed check (`sim-check: … reached our game twice`), the endpoint's
dedupe broken (consistency.md, "Idempotent application").

## Findings

On the existing loopback tests (2026-11-19, the whole suite watched):

- **The host broadcast to every connection**, including ones that had not
  said Hello: a late joiner heard player 2's epoch before its Welcome and
  before the roster that brings player 2 (`ids.unknown-player`). Fixed:
  `Endpoint::Broadcast` on the host sends to the session's players only.
- What is left is the tests' own doing (they break rules on purpose),
  each now named by its test (`ExpectReferee`): NPCs never announced in the
  routing tests, forged pause names, answers to regroup offers never made,
  a revive of a V that is not down, a death sent twice, a third of the
  host's messages lost or doubled (`ids.unknown-npc` for healths whose
  spawn was lost, `oneshot.seq-repeated`, `digest.resync-loop`), an old
  owner speaking for an NPC it no longer runs.

On 2026-11-20, before violations failed the suite (45 in 16 tests): the
referee's `NpcSeat` rule took a shared world vehicle's seat
(`kSeatInTraffic`, `traffic.md`) for an unknown player (fixed); two tests
announced NPCs badly (an NPC respawned as another, a scene's actor never
spawned; fixed in the tests); the rest as above. No bug in `core/`.

With per-player regions merged, the referee learnt the owners' rules from
the regions tests (a receiver learns it owns an NPC from the hand-over's
state, an owner resends the spawns of NPCs it took over with its set,
`Noise` goes to every linked player, each owner numbers its own NPC
states, and an NPC can leave a guest's view and come back); what is left
there is the lossy hand-over test's lost and doubled messages. That test
failed one CI run in two on `rate.over-budget` (7 `ResyncRequest` in 10 s):
the budget was the game's (digests every 3 s) while the test's come every
100 ms; it now follows the endpoint's timings, as the digests' own does.

`sim-fuzz` after the merge caught the sim's own world fighting a guest its
NPCs were not shared with (spawned around the partner, far from the host's
V: `NpcShotAt`, `NpcCue` and the guest's `ShotHit` about NPCs the guest
never heard of): under regions a host's NPCs live in the host's region.
The endpoint itself sent `NpcShotAt`, `NpcCue` and `PlayerHit` to a guest
the NPC was not shared with (an NPC at its region's edge, a guest just past
the link distance); the guest dropped the shot (shooter unknown). Fixed on
the `regions-fixes` branch (only to a game that shows the NPC); the referee
calls a word on an NPC that left our view `authority.not-shared`, and no
longer calls the host's `NpcGone` "away" of one of ours (its record letting
go) `authority.not-owner`.

Sim against sim (`sim-fuzz`, 8 seeds of 30 s, every persona as host and
guest): no violation, no failed check; 59 of 72 message types sent, 87 of
134 feature paths taken (the report lists the rest: rewards come 37 s into
the default quest, leaves every 45 s).

`sim-fuzz` on 2026-11-22 (204 seeds of 30 s at `--pace 4`, the chaos
guest leaving and joining again under a new id), state kept across a leave:
a rejoined guest heard a bag dropped by its former self (`WorldItem`'s
dropper) and a call it had answered (`PhoneCall`'s `answeredBy`) as names
of a player never in its session (`ids.unknown-player`; also a claim told
the stack's taker who had left). Fixed: a leaver's bags lie there as
nobody's, a stack it took answers a claim as gone, a call it answered is
the host's. A leaver's holds are now released before its NPCs go to their
heirs or away (one it held and ran went with it in silence:
`stuck.after-leave`). The sim's own host world ignored the region
hand-overs (`sim-check: npc N is in the session's record and not in the
world` after one came back): it now gives, takes and lets go of NPCs
(`npc.given`, `npc.taken`).

`sim-fuzz` on 2026-11-29 with protocol 27's flows (40 seeds of 60 s, twice;
12 of them also under AddressSanitizer): the guest's endpoint kept the
host's `HostCard` before its wire tap, so no referee ever saw one (none
counted received); it is now kept after the tap, and still left out of
session recordings. The host's referee kept a hold whose release reached
no guest (the guest had fast travelled away from a finisher: a release
goes only to the games that show the NPC) and called it `stuck.hold` 30 s
on; the host's holds now follow its endpoint's record. Then no violation,
no failed check: 84 of 182 message types sent, 148 of 173 feature paths
taken; every protocol-27 message crossed but `TurretBusy` (a guest's
claim on a turret the host's V holds: chaos rarely reaches one in time).

With every message's flow (`sim::Social`, `sim::Streets`, the scene,
vehicle combat; 40 seeds of 60 s, 2026-11-29): 165 of 182 message types
crossed. The new rules found the host passing a guest's own `CarLend`
back to it (fixed: never back to its sayer, as a paint) and a body's rest
sent to a guest that joined after its NPC fell (`ids.unknown-npc`; fixed
on main at the same time: a corpse's witnesses). The rest were the
referee's own: a guest's word on a vehicle the host had just given to an
heir without asking it (its world rebuilt: the two cross; a vehicle that
was given is the receiver's at once), the host's record letting one of
ours go ("away"), and revisions not forgotten when a player came back
under its old id.

Ten seeds of 180 s (the chaos guest back from a crash under its old id,
several times) found more in core: the host kept a returning player's
summoned car, paint and degradations (its fresh game has none: now
forgotten and told to the others, as at a leave), ended its old time
skip on its new connection (now for the others only), kept NPC levels
past their NPC and sent a joiner the levels of NPCs it was not shown,
and counted every player in the session as a corpse's witness, a
returning one too (now those linked with its owner as it fell). The sim
itself: a pair's findings never failed a seed (overwritten by the games'
count), and its guest left NPC hand-overs unanswered, so its endpoint
ran and respawned NPCs it was given (`authority.not-owner`): it now
refuses them. A street car handed over while it chased kept its chase in
every record (the session keeps it across the hand-over), and the sim's
new owner never ended it: an NPC digest that no resync healed (a loner
host, its partner apart). Its new owner now takes the chase over and
ends it. A pair check lists the NPCs the guest shows that the host's
record lacks, holds or gives to another.

With a guest's world ("A guest's world" above; 40 seeds of 60 s and ten
of 180 s, 2026-11-29: hand-overs and inheritance both ways, a guest's
bosses and holds), core: a guest whose world was rebuilt beside the host
said its NPCs went as the host inherited them; its endpoint forgot them
while the host's word on them still reached it (`authority.not-shared`)
until a resync. The host now shows such an NPC again, as the heir's
(`regions.md` §7). A player newly shown an NPC by a hand-over never got
its level (`NpcRecords` now carries it). A street car's receiver keeps the
hand-over's word as its status while the host keeps only what differs
from the spawn: the traffic digest hashed the two apart, and the guest
asked for its NPC domain again for good (`digest.resync-loop`); a status
that says what the spawn said now hashes as none. The sim: a guest's
streets numbered a car of the old range in the frame after a rejoin under
another id (its V's id lagged), both worlds placed the same entities, and
the referee called a hand-over's slow state, asked for again and answered
again, `authority.not-owner` (an NPC's and a vehicle's: the one seen on
seed 44 after chaos rejoins). Its new rules: one owner per NPC in both
worlds at every moment, no NPC run by nobody or by a game the record
does not name (`PairCheck`, "the NPCs' owners"), the NPC domain record by
record (NPCs, health, holds, owners, scales, bosses, cars, statuses,
chases), and no spawn of an NPC of its range that another game runs.

With conversations (40 seeds of 60 s, ten of 180 s): the host passed a
listener the body and the lines of an actor shown to it after its scene
was said, whose cast did not name it (`listen.not-cast`): the host now
keeps the cast each listener was told. The referee's own: a body rides
the State channel, its cast the Event one, so one that overtook the word
casting it, or came just after one dropped it, is not a finding (within
a second). The sim's NPCs took the floor of a V they chased however far
below (one sent away by a scripted kill), and a V threw a knife 230 m
down at one (`value.range` on `ThrowPath`). Core, too: the end of a status
effect of a player who had left named it to a game that joined since
(`ids.unknown-player`); it is nobody's now, as a leaver's bags. An heir
of an NPC mid-grapple (the host's world rebuilt while the guest held it)
ran it free while the record had it held: the sim's heir now keeps the
record's hold. Then 40 seeds of 60 s, ten of 180 s and twelve under
AddressSanitizer: no violation, no failed check.

Pairs on main 2820b186 (240 seeds of 45 s at pace 4, 2026-12-13), then
parties of three and four (80 seeds of 40 s), core: a guest kept the bodies
of an owner's dead NPCs after parting from it (6 seeds: "guest shows a body
its owner let go"): the owner's word that a body went reaches only the
games linked with it, and the set sent at a parting names the living; a
guest now keeps each body's owner and drops the bodies of a game it parts
from, as the host's own game does (`tests/regions_endpoint_test.cpp`). The
host relayed another guest's `NpcAwareness` under that guest's sequence
number, between its own (parties: `oneshot.seq-repeated`); a relayed frame
takes the host's number when it goes to someone (a pair's host counts as
before). The referee's own: an old owner's word crossing a move it never
gave was tolerated only as an `NpcGone` (seed 237's `NpcHackState`
"failed"; two moves within a link's delay, seed 7021: the referee keeps
every game that ran an NPC, as for vehicles, `Referee::NpcRanBy`), and a crossing "gone" still took the heir's NPC or vehicle out
of the referee's record (the heir's own word was then "not its"); an
unreliable word naming a player or an NPC (a joiner's `Cue`, its
conversation's poses, a twitch) may overtake the roster or the spawn that
brings it, told now only if none does within 2 s; a sequence back at 1 is
a game that started again under its old id; the golden pair check compared whole `Vitals` (a game keeps no
"up" of a V it never heard down: 13 real sessions flagged with the same
lives). The sim: two guests' worlds placed the same entities (twins that
never gave way). A body's reaction (its death's, its ragdoll) went to a
player that joined after it fell (`ids.unknown-npc`): to its witnesses now,
as its rest. The referee's own, with three and four players: a request the
host passed on for an NPC we had just given, or it had just taken from us
(they cross the move); a returned guest's relayed stream numbered from 1
again; a party's awareness frames (15 a second an owner); a conversation's
body waiting 3 s, not 1, for the reliable word that casts it (15 % lost).
With all of it (build 0948671, the same seeds): 152 pairs and 120 parties,
one finding, a `ShotHit` passed to a game for an NPC it had just let go
(given that grace since). Seen before those refinements and not since: a
vehicle given twice over a slow link (`authority.not-owner`), a chase said
to the game that took the chasing car over, a conversation's body to a
third game (`listen.not-cast`): the Fuzz workflow told these three
without failing a party's shard until 2026-12-14 (below). Its first
run on the pull request (seeds 3001–3025 and 4001–4025, three players),
core: a boss's scripted kill passed to a V whose game did not show the
boss (`ids.unknown-npc`), now only where `SharedWith` holds, as
`NpcShotAt`; a guest's game back from a crash under its old id stayed
among the listeners of a scene its old game had heard, so its new game
heard the lines and never the scene (`listen.no-scene`): the takeover
forgets it as a leaver's (`tests/listen_test.cpp`). The referee's own,
four players: the host passing us a vehicle's hand-over request after
we gave that car to someone else, or just after it took the car from us
(they cross, as an NPC's request does: within 5 s of the taking).

The second review pass (main d56d780d, 150 party seeds of 30 s on the
laptop from CI's `sim-asan`, then seeds 7001–7025 four times; 2026-12-14),
core: the host told a chase's end, its target gone, to the game running
the chasing car (seed 7001; the "chase said to the game that took the car
over" above was this); a guest's endpoint answered a give sent again
"accepted" before its game had, and a refusal after the host's three
retries was never heard, so an NPC its game refused stayed the guest's in
the host's record, run by nobody, every request for it passed to that
guest (seed 6013 on #707, "the host passed us NpcStrike for npc …, which
player 1 runs"); a give sent again after its taker gave the NPC or the car
on was taken a second time, until the host's word on the new owner came;
the host passed on an `NpcActionReply` of an NPC's old owner (seed 7011).
The referee's own: a vehicle's give crossing the host's taking of it
(seed 7011, "player 3 gave vehicle … away"); a request for an NPC crossing
our game's refusal of it (seed 7010, once the refusal was the game's own). The sim's: a host on a shaped
link lost its `Bye` with the shaper, its guests came back by the 5 s
timeout at the end of the 30 s, and a seed that failed on that alone (4023,
"1 back after the host") named no finding and passed its shard: the shaper
delivers what is on it after a goodbye, a host that hosted again waits up
to 20 s for its guests, and a guest not back is a finding. Not seen again
in those runs: `listen.not-cast`. Fuzz has no known findings since: any
finding fails its shard.

The third pass (2026-12-14, with the wire journal: seeds 6004, 5019 and
7024 150 times each from CI's `sim-asan`, then 600 party seeds, 300 of
them on the last build), core: a guest's world rebuilt before an
inherited NPC's state reached it took the NPC into its new world and said
so after its `Epoch`; the host, hearing the `Epoch` first, took the NPC
from it for a third game and both ran it 0.1 s (seed 6004, "two games run
npc(s)", the check right to have no grace): a give whose answer is due is
that answer's (`Endpoint::AnswerDue`, vehicles the same). An upload of a
guest that vanished, finished by the NPC's game and said to a guest that
joined since (`ids.unknown-player`): an upload's steps of a player that
left are not said. The referee's own, each an order across channels or a
resend's lag: a heir's twitches (State) before the `NpcSpawn` (Event) that
showed a rebuilt guest's old NPC to it again (`authority.not-shared`, seed
5019); a seat (Event) resent after the car's `VehicleState` (State,
`authority.vehicle-not-yours`, seed 7024); a V's `Vitals` up again after
its first shots (`authority.acting-while-down`, seed 6019); a body relayed
by a host that quit, or by a guest that left, its cast and goodbye lost,
its last states landing after the body (`listen.not-cast`: a guest waits
on a silent host now, as the host on a silent owner, and a game quiet for
a second is taken for gone); a device hack judged by the host as it came,
after the other's ran out, its start before (`authority.device-held`).
Seed 7024's "the host asks us to hand over vehicle 0x1000001, which player
1 runs" (twice in 252 runs; seed 6019's "vehicle 0x2000002, which player 2
runs" in CI has its shape): a guest ran another's car, its game let it go
(`TrafficGone`) as the host asked it to hand it on; with its record gone
the referee read the car as its range owner's. A request crossing our own
gone of a car is now ours a moment, as one crossing our give of it. Seen
once, under 15 games at once on the laptop, not in 96 runs of seed 6019
since: the host routing a `ShotHit` for an NPC that had left its record to
the NPC's announcer (`RouteToOwner`), whose old game had vanished.

The fourth pass (2026-12-14, protocol 49): main e0cf814c from CI's
`sim-asan` (1400 seeds in CI, 160 party seeds on the laptop), then the
parties' save loads (`Game::LoadSave`) and each fix, about 2200 more party
seeds on the laptop. Core: a guest's grab asked as it left, applied by the
host's game after the leave freed what it held, left the NPC held by
nobody (seed 301032): a hold whose holder is not in the session is neither
kept nor said (`Endpoint::HoldsNow`). A request about an NPC that had left
the record went to its announcer, which had given it away or was another
game under its id (seeds 105103, 106044, 604010; pass 3's `ShotHit`): the
host remembers for 30 s who ran it last and sends it there, or nowhere
(`m_npcsLeft`). An upload's end on an NPC that died went to a guest that
joined since (seed 2008019): it goes to its uploader alone. The sim's own:
the answer to a resync our game asked for (`AskResync`, a guest's save
load) taken for a repeat by `Game::Applied`; a guest still in the host's
old session, its goodbye lost, counted under the id the new session gave
another (seed 604023, "two games run"). The referee's: a host's gone to one
guest that was another's inheritance on another wire (seed 300008); our
death of an NPC crossing the host's move of it to an heir on our `Epoch`
(seed 405007); a breach again after a host's save load forgot its
breaches (seeds 602055, 603031, 605033); a game back under its old id whose
last run sent one `Cue` (seed 603047); a listen-in cast 3.9 s behind its
bodies on chaos's link (seed 610032). Left open: the death of seed 405007
is dropped by the host by design and the heir runs the NPC on, so an enemy
killed in the frame its owner's world was rebuilt gets up again on the
other screens, its outcome the heir's; once in 600 pair seeds the games
differed on the players' presence for 6 s (seed 102102, no lost `Presence`
in its traces); once in 1400 a chaos guest's two joins after the host
hosted again each lost their `Hello` (seed 104019, not back in 20 s).

Soak (seven sessions of seven minutes, four pairs and three parties, two
at the game's own pace; 2026-12-13): no violation in the pairs, no failed
check anywhere, the busiest guest link 82 kbit/s up and 144 down with four
players. Kept past their NPC, vehicle or player: a guest kept the
animations, the poise, the seat, the actor's pose decoder and the last
shot of each NPC it had run or shown as a scene's actor (17 animations and
6 decoders in seven minutes at four players), the host each leaver's mod
list: let go now with the NPC or the player. Left, counted still: a
guest's owner records of NPCs and world vehicles it was never shown
("NPC owners", "vehicle owners": the host tells every guest who runs
what, their "gone" only the games that show them), a placed NPC down
("placed NPCs down", once). A V back from a crash under its old id is
handed the commit of a trade its former game agreed (decided, it stands:
`HearTrade`); the referee took it for a trade "we are not in".

The Fuzz workflow, 2026-12-23 (seed 3012, three players; not again with
the same seed on main 3beb384a: a timing): a chaos guest back in the
session lost the host's resync with an NPC's spawn in it, heard the
host's twitches of that NPC (unreliable, they overtake it), and the host
quit 0.4 s later, its goodbye lost too, so no game was left to resend the
spawn (`ids.unknown-npc`). A player sees nothing: a twitch of an NPC not
shown yet is dropped. The referee's own: such a word now waits a reliable
message's lag, and is told only while its sender goes on talking (a game
quiet for a second is taken for gone, as `listen.not-cast`'s rule); its
sender's leave forgets it.

The Fuzz workflow, 2026-12-26 (real clock, seed 4022, three players; a
timing): the host asked player 2 for two NPCs for player 3, whose game had
just crashed; its new game took its place back 32 ms before the answers
came, so the host passed it gives of NPCs it was never told of
(`ids.unknown-npc`). It refuses them and the host lets them go, as when a
taker leaves; the giver was over 80 m from them (`regions::kKeep`), so they
go from its street far off, nothing doubled or stuck. The referee's own: a
give (no inheritance) within a reliable message's lag of our welcome needs
no spawn.

## Open

- A real host recorded (`.tsession`) as the world model's training data:
  the sim's NPCs keep the game's enums and rules, not its pacing.
- A V coming near a conversation mid-scene (`listen.came-mid`) is never
  reached: the partner is near at its start or never comes.
- A sim guest's world reports no crime to another game (the endpoint takes a
  guest's `SendCrime` now, through the host; the world model does not say it
  yet); its
  placed NPCs are never the host's twins (`twins::Match`, `NpcPlaced`
  across games), and a regroup's travel is its only meeting at speed.
- Message types the fuzz crossed rarely or never until 2026-12-20 (240
  pairs on 2026-12-13: 179 of 194; the daily fuzz on main, run 50607088357, 8 shards of 2 to 4 players: 157 to
  166 of 196 per shard): the plain twins (`PoseState`, `ActorPose`,
  `NpcHit`), the scene stream (`SceneState`, `SceneCast`, `SceneLine`,
  `ScenePlace`, `SceneCamera`, `SceneProp`, `ActorFrame`, `RigPose`,
  `RigTracks`: the story's clock ran in real time, so a 30 s seed at pace
  4 never reached its scene), `StoryRestrictions`, `WorldPrefabs`,
  `NoReturn`, `QuestReward`, `PhoneReply`, `VehicleUnlock`, `Race` and
  `TurretBusy`; `TrafficClaim` and `PropRefused` in one or two shards of
  eight. Each now has its sender (Story, the older wire, "Street races",
  turret turns, a steal of a parked car, a push answered late); the
  coverage job holds every type to some shard of each run. `Refused`
  crosses in a party (the game of another release), `WorldRewound` in a
  party whose host loads a save (`Game::LoadSave`). `SceneSection`,
  `SceneGrip` and `SceneLook` (protocol 56) join the scene stream.
- A party's guests are held to the host, not to each other, but for lives
  and presence; its golden traces replay one endpoint at a time
  (`trace-replay` pairs a host with its first guest only).
- The save path as a session (a crash mid-session, a disconnect during a
  trade or a reward, the host reloading a save, one V in two sessions): the
  sim has no V record; `tests/vrecord_fuzz_test.cpp` covers its file.
