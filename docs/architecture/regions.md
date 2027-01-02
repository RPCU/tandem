# Per-player regions: who runs which NPC

The user's rule: _"you need to be able to handle if the 2 players are from 2
different position on the map, they should be able to play on their own
wherever on the map too, but the game should be coherent that they live in
the same world."_

Until this change the host's game ran every shared NPC, and only within 60 m
of the host's V. A guest's own crowd was switched off for the whole session,
so a guest away from the host walked an empty city. This document is the
design that replaces it. Research and engine facts are in
[`../research/coop-regions.md`](../research/coop-regions.md) (desk study)
and [`../research/engine/regions.md`](../research/engine/regions.md) (what
this change relies on, with tags).

**State: built and tested without the game** (core, loopback tests, the mock
player, script compile checks). Nothing here has run in Cyberpunk yet: the
scenarios at the end are the in-game checks to run.

## Contents

1. [The rules in one page](#1-the-rules-in-one-page)
2. [Regions and links](#2-regions-and-links)
3. [Who owns an NPC](#3-who-owns-an-npc)
4. [Hand-over](#4-hand-over)
5. [What travels where](#5-what-travels-where)
6. [Crowd density](#6-crowd-density)
7. [Late joiners, vanishing owners, rebuilt worlds](#7-late-joiners-vanishing-owners-rebuilt-worlds)
8. [Consistency](#8-consistency)
9. [What stays host-only](#9-what-stays-host-only)
   - [Gigs: grouped or apart, and holding a region](#gigs-grouped-or-apart-and-holding-a-region)
10. [Edge cases](#10-edge-cases)
11. [Where the code is](#11-where-the-code-is)
12. [Testing](#12-testing)
13. [Open points and risks](#13-open-points-and-risks)
14. [The death ledger](#14-the-death-ledger)

## 1. The rules in one page

- **A region** is the 60 m around a V (`regions::kRadius`: whose crowd and
  streets these are). Each game simulates the NPCs it spawned around its own
  V: crowd, gangs, vendors, police. That is the single-player game, left on.
  It **shares** them out to 100 m (`regions::kShare`, `TandemNpcs.Range`),
  and holds back its own new ones within 100 m of a higher-ranked linked V,
  so both screens show the same people within 100 m of either V (at 60 m,
  each game's own crowd beyond it was on its screen only: 14 of 34 NPCs
  one-sided in a ride, 2026-11-23).
- **Two players are linked** when their Vs are closer than 150 m, and stay
  linked until they are farther than 190 m apart (hysteresis). The host
  computes the links from the positions it relays anyway and tells everyone
  (`Regions`). A player that joins is linked with nobody until its first
  position is known, then with who is within 150 m; one that says nothing
  of where it is for 2 s (`Timing::placeWait`), or whose position is not
  known otherwise, counts as linked.
- **Only linked players see each other's NPCs.** An owner's NPCs are shown
  as proxies (brain off, moved by the owner's states) in the games linked
  with it, exactly as guests showed the host's NPCs before. Unlinked players
  share no NPC at all: each plays in its own live city.
- **One owner per NPC, always.** The owner is the game that spawned it,
  until a hand-over. Ownership is a property of the NPC kept by every
  endpoint (`Endpoint::NpcOwner`), not of the role host or guest. Every
  message about an NPC goes to, or comes from, its owner; the host only
  relays.
- **Ownership is sticky.** Meeting does not move any NPC: both games keep
  what they run and show each other's. An NPC changes owner only when its
  owner's V is leaving it (more than 80 m away) while another linked
  player's V is within 55 m of it, or when its owner vanishes or its
  owner's world is rebuilt.
- **Hand-over has no pop.** Both games already have a body for the NPC (the
  real one, and its proxy). The giver switches its body's brain off and
  keeps it as a proxy; the receiver switches its proxy's brain on and
  applies the state that came with it (health, poise, status effects,
  combat target, attitude). Nothing is spawned or deleted.
- **A player that holds its region ranks first** (a gig of its own world
  runs where it stands: §9), **then the host, then the lowest player id**
  (`regions::Outranks`).
  Rank decides who spawns where regions overlap, who inherits an NPC, and
  which of two copies of one placed NPC stays.
- **Quest and story NPCs are the host's and never change owner** (pinned).
  So are NPCs that are held, mid-takedown or seated in a vehicle, for as
  long as that lasts: a rider changes owner only with its vehicle.
- **World vehicles follow the same rules** (traffic, parked cars, police
  cars, chase cars: [`traffic.md`](traffic.md), "Several owners, and
  hand-overs"): owned by the game that announced them (only where it owns
  its area), shown to linked players, handed over by the same thresholds
  with their state and their riders, inherited when their owner goes.

## 2. Regions and links

`core/include/tandem/regions.hpp`.

| Constant   | Value | Meaning                                                                        |
| ---------- | ----- | ------------------------------------------------------------------------------ |
| `kRadius`  | 60 m  | a region: whose crowd, streets and lights these are                            |
| `kShare`   | 100 m | what a game shares of its NPCs, and holds back of its own (`TandemNpcs.Range`) |
| `kLinkIn`  | 150 m | two Vs closer than this: linked                                                |
| `kLinkOut` | 190 m | linked Vs farther than this: unlinked                                          |
| `kKeep`    | 80 m  | an owner keeps its NPC while its V is within this of it                        |
| `kTake`    | 55 m  | another linked player may take an NPC over when its V is this close            |
| `kLose`    | 130 m | an owner stops sharing an NPC farther than this from its V                     |

`kLinkIn` is two radii plus 30 m: proxies of the other player's NPCs first
appear at least 90 m away, where the game's own crowd pops in too. `kTake <
kRadius < kKeep < kLose` is the hysteresis of ownership: an NPC between two
players does not bounce, and a hand-over is asked for before the owner
would drop the NPC.

**Links, not groups.** Links are pairwise. With three players in a row (A
near B, B near C, A far from C), A and C share nothing with each other and B
sees both. Nothing needs a "group owner": every NPC has its own owner.

**Where a V is** is its last `PlayerState` position. For a player in another
world (`Elsewhere` with `kElsewhereMoved`), that is the body's anchor, as
sent today. A player in a remote view (a camera's takeover, a car driven
remotely: its `Activity`'s view) is linked where it looks from too: two
players' distance is the nearest of their V's and their views' places
(`regions::Apart`; a view farther than `regions::kViewReach`, 200 m, from
its V counts for nothing). Who owns an NPC does not move with a view
([`remote-views.md`](remote-views.md)). A fast travel or a teleport is just a large move: the next
arbitration pass (every 250 ms) unlinks, and the owner's world epoch (§7)
moves its NPCs on.

**The host decides.** `regions::Links::Update` runs on the host endpoint.
Changes go out as one `Regions` message (the whole set of linked pairs, a
revision) on the reliable channel, kept for late joiners and part of a
players resync. A guest's endpoint only reads it.

## 3. Who owns an NPC

**Ids.** An `NpcId` is unique in the session: the game that first announces
an NPC puts its player id minus one in the top 8 bits
(`regions::MakeNpcId`). The host's ids are below 2^24, as they always were.
The id never changes, whoever owns the NPC later. The counter below is the
plugin's (`TandemRegions.NewNpcId`, `regions::NextNpcCounter`): a save
loaded inside the session makes the scripts anew, never the session's
record. A guest starts it at its welcome past every id the session's
record held under its player id (`regions::SeedCounter`, vehicles' too):
the host keeps each player id's highest NPC and vehicle counters
(`regions::IdFloors`, never lowered, gone ids counted) and its `Welcome`
says them (`npcFloor`, `trafficFloor`, protocol 50). Back as the same
player after its game crashed, its counter from 1 named new NPCs with ids
its old run gave and its heirs still ran (the host took neither spawn); a
seed from the host's clock in milliseconds (before protocol 50) wrapped
onto those ids in a session past 2^24 ms (4.7 h).

The host's record takes at most what a resync's set carries of one
announcer (`regions::NpcsFull`, `TrafficFull`: 1024 NPCs, its bodies apart,
and 512 vehicles; a game shares 125 and 96): past it a new one is left out,
so that a changed game fills no memory. Test: "a guest that announces without
end…" (`tests/endpoint_test.cpp`).

**The owner** is the announcer (`regions::Announcer(id)`) until the host
says otherwise with `NpcOwner{npc, owner}`. Every endpoint keeps the map;
`Endpoint::NpcOwner(npc)` answers for scripts and routing. A request about
an NPC (a hit, a quickhack, a grab, a `ShotHit`) goes to its owner, or its
body's (`RouteToOwner`); one about an NPC that left the record in the last
30 s goes to the game that ran it last, which knows it went (to nobody when
that game left or another took its id over: `m_npcsLeft`), and only one the
host never held goes to its announcer.

**What the owner does** is what the host did: runs the real NPC, announces
it (`NpcSpawn`), sends its position 10 times a second (`NpcStates`), its
health, poise, animation state, shots, holds, seat, death. Scripts keep one
list of the NPCs their game owns (`TandemNpcs.m_known`) and one of the
proxies they show (`m_proxies`); every game now runs both sides, where the
host ran the first and guests the second.

**Rank** matters in three places only:

1. _Spawning in an overlap_ (§6): a lower-ranked game does not add new NPCs
   inside a higher-ranked linked player's region.
2. _Twins_: a placed NPC (a vendor at its stall) exists in both games. When
   a proxy of a higher-ranked owner's NPC comes, our own copy of the same
   person gives way: it is hidden and no longer shared, and the proxy
   stands in its place. Which of ours that is (`twins::Match`,
   `tandem/twins.hpp`; `TandemNpcs.MergeTwins`):
   - _by identity_: an owner says which of its NPCs are placed
     (`NpcPlaced{npc, entity}`: a member id of the static `EntityID` or
     community entry, the same in every game, §13, 3; never a crowd NPC).
     Ours of that entry is its twin, wherever each stands, the nearest
     pairs first among an entry's several; with no such NPC of ours, none
     is (never a neighbour of its record);
   - _else by record and place, one to one_: among the proxies with no
     identity and our NPCs with a dynamic id, of the same record and within
     2.5 m (`twins::kReach`), the nearest pairs first. A proxy takes one of
     ours at most and one of ours goes to one proxy at most: two identical
     guards side by side are two pairs. One of ours with a static id is
     never matched by place.

   The proxies of one batch are matched together, 0.3 s after they came
   (the owner's `NpcPlaced` comes by another queue than its spawn). An NPC
   of ours in a fight, hurt or down is never given up (ARCHITECTURE's
   warning about matching waves stands).

   **One for one, and no post empty** (`twins::StandsFor`, `StandIns.reds`):
   for each placed NPC of ours, who stands in for it here: a proxy, or one
   we took over on a body we spawned; each stand-in for one of ours, the
   nearest first, whatever the ranks (one owner per
   NPC), told apart by where each was
   first seen: one walks past another's post.
   - Ours is held back only once its stand-in's **body** is here
     (`npcs::AdmitPlaced`, attached 0.6 s, its fade in: `StandInHere`); while that body
     loads, or never comes, ours stands there, not announced. In sight it
     goes at once into a stand-in beside it (2.5 m), else out of sight, 20 s
     at most.
   - The stand-in of one of ours that streamed in less than a second ago is
     asked for once ours may go (`npcs::StandInWaits`; hiding one in its
     first frames crashed the game, §13.154): the two are never there
     together. What comes about it meanwhile waits behind it, in order.
   - Nobody stands in for it: ours is announced where no higher-ranked
     player's region covers it. Within 80 m of that player's V
     (`npcs::kTheirPeople`) its world decides (`TheirWorld`): its game has
     its people loaded, and a camp it cleared or a place its quest emptied
     is empty for both, ours held back. From there to the region's 100 m it
     may not have them loaded (it streams them to some 90 m): ours is
     shared after 1.5 s (`kStandInWait`), but never one of the story's or a
     quest's (`TandemLedger.QuestNpc`): a guest's own Judy is not the
     host's.
   - One held back whose stand-in went for a second (`npcs::Released`)
     comes back, and is shared; not where that stand-in died here (the
     ledger keeps ours out for it).
   - One handed to us before its body is here is taken once it is, 1.5 s at
     most (`npcs::TakeWaits`), its spawn asked for at once.
   - One taken over is another's twin only when more stand in for its entry
     than there are of ours (`npcs::OneTooMany`).

   Until 0.5.0 any proxy of an entry held back every copy of ours, a region
   did alone, and none came back: found by the simulated block (sim.md),
   2026-12-24, not seen in game; scenario `pair-placed-once`.
   A vendor's twin keeps its shop: beside the proxy, our own hidden copy's
   vendor opens (`progression.md`, "Vendors").

3. _Heirs_ (§7): when an owner goes, the highest-ranked linked player near
   each of its NPCs takes it.

## 4. Hand-over

The host arbitrates (it has every V's position and every shared NPC's
position, both at 10–30 Hz). Every 250 ms, for each shared NPC that is not
pinned and has no hand-over in flight:

> the owner's V is farther than `kKeep` from it, and a player linked with
> the owner has its V within `kTake` of it → hand it to the highest-ranked
> such player.

```
host                 giver O                         receiver P
 │  NpcHandover{npc,to=P}  │                               │
 │────────────────────────>│ reads the snapshot,           │
 │                         │ brain off, keeps the body     │
 │  NpcHandoverState       │ as a proxy                    │
 │<────────────────────────│                               │
 │ owner := P                                              │
 │  NpcOwner{npc,P} to everyone who sees it                │
 │  NpcHandoverState ─────────────────────────────────────>│ brain on,
 │                                                         │ applies the
 │  NpcHandoverDone{npc, accepted}                         │ snapshot
 │<────────────────────────────────────────────────────────│
```

- **One owner at every moment.** The host changes the owner when the
  giver's state arrives. Before that the giver runs the NPC; after it the
  receiver does. In between (one relay hop) the NPC stands still: a pause
  of a few tens of milliseconds, never two brains.
- **The snapshot** (`NpcHandoverState`): position, yaw, health and poise
  (fractions; −1: unknown, keep the proxy's), flags (in combat, defeated,
  unconscious, blind: the giver had no body to read), the V it fights
  (`target`), the Vs it is hostile to (`hostileTo`, a bit per player) and
  which of them a gang's anger only drew in (`drawnIn`, npcs.md),
  its high-level state, and up to 8 status effects with remaining time and
  stacks. A damage over time is put on it from its giver's puppet, and not
  at all when the giver is gone: its ticks are its putter's game's, sent as
  strikes (`npcs::RestoreFromWhom`). What cannot be carried (the behaviour tree's inner state, cover,
  squad, the animation in progress) is in coop-regions §2.3: the receiver's
  NPC decides again from its target.
- **Refusal.** The giver may answer `NpcHandoverDone{accepted = false}`:
  the NPC is a quest NPC, held, in a takedown, seated or being hacked. The
  host pins it for 5 s (for good when the giver also sent `NpcOwner` with
  `kNpcPinned`) and asks nobody else.
- **Failure on the receiver.** No proxy body and none could be spawned: the
  receiver answers `accepted = false`, and as its owner declares the NPC
  gone (`NpcGone` reason 0). An NPC is never left with an owner that does
  not run it.
- **Loss.** Every step is retried by the host after 1 s (3 times) from
  what it kept: the request, then the state. The giver's endpoint keeps the
  state it gave until it hears the new owner, and answers a repeated
  request from it without asking its game again. The receiver's endpoint
  answers a repeated state for an NPC it already runs with the same `Done`.
  A request that got no answer after the retries is dropped (the giver
  still owns the NPC; the next pass asks again if it still applies). The
  digests (§8) cover the owner map.
- **Crossing the digests.** While a hand-over is in flight the two games'
  word on who runs the NPC lags the host's record by design (the receiver
  learns it owns the NPC from the state, which may be lost and sent again a
  second later). So the host leaves that NPC out of the giver's and the
  receiver's `OwnedDigest`, an owner's set (§8) never drops it, and a resync's
  `NpcSet` to either still names it. Before this, an owner's set that
  crossed the state made the host forget an NPC the receiver then woke up:
  run for good by a guest whose spawns of it the host refused (another's
  range of ids), a resend loop that never healed (the lossy loopback test
  failed about one run in five). One such set kept for a player no longer
  linked with the owner (it moved away mid-hand-over) is let go when the
  hand-over ends (refused, given up, done, or the NPC gone): if that player
  still does not show the NPC, it hears `NpcGone` "away" (`TellKept`;
  sim-fuzz --players 4, seed 7018: two NPCs shown 6 s past a resync, until
  the digests asked again).

**In the scripts** (`Npcs.reds`, `Regions.reds`):

- _Give_: `TandemProxies.Pacify` on the real NPC, tandem's controller
  attached, the entry moves from `m_known` to `m_proxies` with `native` set
  (the body is the game's own entity, not one of ours: it is never deleted,
  only hidden or woken up again). The game takes such a body back once our
  V is gone, which is why it was handed over (a crowd manager despawns its
  agents out of its area, `vehicles.md` §13.192: a passer-by 10 s after,
  soak-host 2026-12-05): a live one with a dynamic id gets a body of ours
  where it stands at the next check out of sight (`npcs::OwnBody`,
  `KeepBody`, `Rebody`), the old one hidden for good; a placed NPC keeps
  its own.
- _Take_: `TandemProxies.Wake` (the reverse of `Pacify`), controller
  detached, health, poise and effects applied, threat injected for the
  target (the way tandem's test ganger is set on a puppet), the entry moves
  from `m_proxies` to `m_known`. A rider of a shared vehicle that came with
  its vehicle stays in its seat (it drives our car now); any other seat is
  left.
- _Vehicles_ (`Traffic.reds`): the giver's real car is kept as the proxy
  (a crowd car held out of its lane); the receiver's proxy is put where the
  giver left it, with its health, and drives on (`traffic.md`). If the brain does not come back within
  1.5 s (the AI component reports disabled), the NPC is spawned again in
  place from its record and the proxy deleted in the same frame: one frame
  of swap instead of a frozen enemy.

## 5. What travels where

"The host" in every NPC message now reads "the NPC's owner". No existing
message changed; the endpoint routes by owner.

| Messages                                                                                                                                                                                   | From → to                                                                                                                                                                                                                                                          |
| ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `NpcSpawn`, `NpcStates`, `NpcGone`, `NpcHealth`, `NpcAnims`, `NpcShot`, `NpcHold`, `NpcSeat`, `NpcPoise`, `NpcWound`, `NpcHackState`, `NpcStatus`, `NpcAwareness`, `NpcLevel`, `NpcPlaced` | the owner → every player linked with it (a guest's go through the host, which checks the sender owns the NPC, keeps the record, and relays)                                                                                                                        |
| `NpcHit`, `NpcStrike`, `NpcEffect`, `NpcHack`, `NpcAction`, `ShotHit`, `Defended`                                                                                                          | any player → the owner (through the host; the host stamps the sender); for a body (knocked out, dead), the owner it had, whoever announced it (`Endpoint::BodyOwner`); an `NpcStrike` with `kStrikeByNpc` is the sender's NPC's (`combat.md`, "Hits between NPCs") |
| `PlayerHit`, `PlayerHack`, `NpcCue`, `NpcShotAt`                                                                                                                                           | the owner → one player, only if that player's game shows the NPC (in the record, linked with its owner), through the host                                                                                                                                          |
| `NpcActionReply`                                                                                                                                                                           | the owner → whoever asked (the host remembers the asker of each forwarded `NpcAction`), even if the link broke since: it asked; never to its game back under that id (its old game asked)                                                                          |
| `ActorPose`                                                                                                                                                                                | the host → the players linked with it (a scene actor is a pinned NPC of the host's)                                                                                                                                                                                |
| `AreaHit`, `PlayerHit` with no NPC (`npc` 0, host only)                                                                                                                                    | to the V hit, whatever the links: not an NPC's word (a V's grenade on another V; a hit of the host's world no NPC is shared for)                                                                                                                                   |
| `Noise`                                                                                                                                                                                    | a player → every player linked with it: each owner's NPCs hear it from the puppet                                                                                                                                                                                  |
| `SharedItem` on a corpse                                                                                                                                                                   | the owner → the players linked with it                                                                                                                                                                                                                             |
| `TimeEffect`                                                                                                                                                                               | unchanged (to everyone); each owner slows its own NPCs inside the bubble                                                                                                                                                                                           |
| `Regions`, `NpcOwner`, `NpcHandover`, `OwnedDigest`, `TrafficOwnership`, `TrafficHandover`                                                                                                 | host → guests                                                                                                                                                                                                                                                      |
| `TrafficSpawn`, `TrafficStates`, `TrafficStatus`, `TrafficGone`, `Chase`, a shared vehicle's `VehicleDamage`                                                                               | the vehicle's owner → every player linked with it (through the host, as for NPCs)                                                                                                                                                                                  |
| `TrafficHit`, `TrafficClaim`, a shared vehicle's `VehicleHit` and `GunnerRequest` (`TrafficHack`: to every player, the owner applies it)                                                   | any player → the vehicle's owner                                                                                                                                                                                                                                   |
| `TrafficHandoverState`, `TrafficHandoverDone`                                                                                                                                              | as `NpcHandoverState`, `NpcHandoverDone`                                                                                                                                                                                                                           |
| `NpcHandoverState`                                                                                                                                                                         | giver → host → receiver                                                                                                                                                                                                                                            |
| `NpcHandoverDone`                                                                                                                                                                          | giver or receiver → host                                                                                                                                                                                                                                           |

`NpcDeath` goes from the NPC's owner to the host, and from the host to
everyone, whatever the links (§14). `RegionHold` goes from a player's game to everyone (the host stamps and
relays it, and keeps who holds for late joiners).

**Only to the games that show the NPC.** Everything an owner says about its
NPC goes where its states go: to the players its NPC is shared with
(`Endpoint::SharedWith`: in the host's record, its owner linked with that
player), the host's own game included. That holds for the word to one
player too: a hit, a hack, a cue or a shot aimed at a V whose game does not
show the NPC (a guest just past `kLinkOut`, one in another region, an NPC
past its region's edge) is dropped by the host (`SendPlayerHit` and
`SendNpcShotAt` return false, and the plugin logs it). Before, the endpoint
passed these on whatever the links: the
guest's game dropped the shot (shooter unknown) but took the hit of an NPC
it never saw. Requests (`NpcHit`, `NpcStrike`, `NpcAction`…) still reach the
owner whatever the asker shows: one in flight when a link breaks counts.

`NpcStates` from a guest are renumbered by the host (one sequence for every
receiver, so the epoch fence and the tracks keep working) and keep the
owner's timestamp on the host clock. An owner linked with nobody sends no
`NpcAwareness` or `NpcShot` at all, and its `NpcStates` once a second
(`regions::kApartStatesUs`), which the host keeps in its record and passes
to nobody; its reliable messages (spawns, health…) still go to the host, so
the record is whole, positions included, the moment a link forms. Without
those states a link showed its NPCs where they were first announced: a
proxy's spawn beyond 250 m of the V is ignored by `Npcs.reds`, so the
proxies came 2.5 s later from the consistency check (`regions-meet`,
2026-11-21).

**Paths generalised** (each was "host owns, guest asks"; each is now "owner
owns, anyone asks"): hits and their outcomes, status effects, kill credit
(`NpcGone.killer`), stealth and detection (`NpcEntry.detected`,
`NpcAwareness`, noises), loot (a corpse's list from its owner, `loot.md`; quest items on it
too), takedowns, grapples and carried bodies, NPC animation
states and shots, shots at a V, quickhacks, time bubbles, and the digests.
Since then (2026-11-19, the checks that still read "the host"): NPC levels
(`NpcLevel`: each owner scales its own NPCs to the session's level and
says so, [`progression.md`](progression.md)), a V's block or parry of an
NPC's attack (`Defended`, to the owner), hit reactions and ragdolls
(`NpcReaction`, from the owner, a death or ragdoll after its `NpcGone` from
the body's owner; every game plays them on its proxies), a
body's rest (`CorpsePose`, below, "Corpses"), an
NPC's grenades (`Throw`, from the owner's game only), the Relic's marks,
one-punch slow motion and instant dismemberment (`Outcomes.reds`, on
the NPC's owner), a way out of combat (`Stealth.reds`, on the owner), a
downed partner dropped from every game's own NPCs' threats
(`Revive.reds`), and the shots a proxy fires at our V (`Shots.reds`, any
game). What still reads `IsHost()` there means the session's host: its
world's devices and turrets, scene actors, difficulty and rules,
companions, the session lost.

### Corpses

`scripts/tandem/Corpses.reds`, `engine/ragdoll.cpp`, `proto::CorpsePose`
(protocol 24; run in game on instances a and c, `tools/scenarios/pair-corpse-pose.sh`).
A death is its owner's word, and every game ragdolls its own copy: the same
body came to rest another way on each screen. The owner's body is the
truth, and it crosses as the game's cut multiplayer replicated a ragdoll:
each of its bodies' transforms (`entRagdollComponentReplicatedState`'s read
and apply, research `engine/presence.md` §13.162).

- **The owner**: each shared NPC it reports dead or knocked out is
  watched; once still (3 s after the fall, under 2 cm for 1 s; or 11 s
  after), its ragdoll's bodies are read (`TandemPresence.SendCorpse`) and
  sent with the entity's place and heading, each body as cm from that
  place and a quaternion (14 bytes; a ganger's ragdoll fits a datagram),
  an `IsCombat` message: the corpse's owner's word, as its wounds
  (`Endpoint::SpeaksFor`), to the games linked with it that were in the
  session at the death (`ShareCorpse`: one that joined after never heard
  of the NPC, the referee's `ids.unknown-npc`, arms-host 2026-11-29; one
  that parted from the owner since let the body go and is a witness no
  more, linked again or not; a death where a knock-out lay keeps the
  knock-out's witnesses). Watched 20 s from
  the fall: a body that slides on more than 10 cm from what was sent is
  sent again (`CorpseDrift`, 3 times at most). A body held (carried on a
  shoulder, grappled; not a vehicle's seat, which its copies take too) is
  watched while held, 2 minutes at most, then anew from where it is let go
  (one put down or thrown long after its death too: `Takedowns.reds` `LiesAnew`)
  (pass 5: a stash's carry past 20 s left it unposed, with nothing said);
  one never read when its watch ends: `corpse pose` fallback, unless it
  is still in a vehicle's seat (`corpse: npc N dead in a vehicle seat`:
  the seat's death pose, its copies' too). A body with no ragdoll physics yet (a
  death animation: a gorilla arm's kill, arms-host 2026-11-29) is made to
  ragdoll (`TandemCorpses.Ragdoll`, as a copy: out of its workspot,
  animated though unseen, then `CreateForceRagdollEvent`, asked again each
  second; a ragdoll starts only from a pose the animation system made,
  research §13.203) and read each second, 10 s at most. One that still
  cannot be read lies in its death animation's pose: when the last reaction
  it sent is that death (`presence::UnreadLiesAsCopies`: every copy played
  the same one, no ragdoll since; the plugin keeps each of our NPCs' last
  death, ragdoll or ragdoll's end sent) and it sits in no vehicle seat, its
  copies lie as it does (`corpse: npc N lies in its death animation, never
ragdolled …`; soak-host 2026-12-22, a crowd NPC shot dead, not run in
  game since; a death with no hit tells one too, `npcs.md`, `DiesUnhit`);
  else it lies apart (below). A child's
  (research §13.526) is none: it has no death animation nor ragdoll anywhere.
  A body gone before it was read (streamed out, removed) ends with a debug
  line, no fallback: its copies go with it. One
  read and sent, unreadable since (put to sleep), is no more watched: its
  copies lie as it was sent.
- **Every other game**: its copy's ragdoll's bodies are set where the
  owner's lie, at rest (`LayCorpse`), when the copy is there (or comes
  again), and put to sleep in the physics (research §13.564: until
  2026-12-27 nothing slept, and laid copies slid); laid once more 1 s after
  only when it did not stay (its own fall may still move it), and measured 1 s
  later; a copy made
  to ragdoll stays animated until then (let go after its first lay, one was
  never laid again nor measured: corpse-rest, instance c 2026-12-05). A
  copy that slides on is laid again past 10 cm, read each second for 15 s
  more, 3 times at most (`KeepLaid`: 0.10 m off when measured, 0.51 m 14 s
  later, `pair-corpse-pose` 2026-12-25). Once laid, none is moved under our V's
  eyes (nearer than 25 m and in the picture: it waits until our V looks away),
  a body told again neither, but one more than a metre off its place, or half a
  metre up or down (hanging, sunk), at once (`presence::MayMoveBody`). A
  sleeping copy wakes as any body: a hit, a blast, a car, a pick-up. A
  second lay that fails is said once; the copy lies as first laid. Its
  ragdoll is read back each tick from 0.2 s after a lay: one the engine
  ends first (a forced copy 93.5 m from V, within 1 s of its lay:
  corpse-rest, instance a 2026-12-05) is measured by its last read
  (`test query corpses`: "last read"). A copy
  with fewer bodies than told (a dismembered copy's ragdoll lacks its cut
  limb's: 22 told, 20 there, pair-arms 2026-12-21) has each of its bodies
  matched to a told one by its joints (core `presence::MatchBodies`: up to
  4 missing, the drop under which the most pairs hold where the owner's
  do, unique; a tie, which one stretched joint makes, settled by the limbs
  its owner cut off it, `presence::CutBodies`: of the 22 bodies the left arm takes 16
  and 20, the right 17 and 21, the left leg 7 and 18, the right 8 and 19, or
  19 alone when cut coarsely, the head none), those laid
  and measured; a refusal writes both games' bodies to the log at debug
  (`corpse: refused`); one not matched, with more
  bodies than told, another rig's or none keeps its own fall's
  (`corpse pose`); one with more bodies than told after its cuts is cut
  again once first (combat.md, wounds). A copy tried twice and never
  laid (the first try alone finds a body just come, not a ragdoll yet)
  says it when it is given up: its copy gone (its owner's body deleted or
  disposed of), the session over, or more bodies told than kept
  (`corpse pose`, `GiveUp`); a body told again keeps its first try's
  10 s. A test reset forgets them unsaid. No cap: a lay
  is a one-off write, nothing is held per frame. `test query corpses`
  reads every copy's bodies back against its owner's (`CorpseApart`).
- **A body its owner cannot read, or a copy that would not take its word**
  (built 2026-12-27, not run in game): the engine ends a far body's ragdoll
  (82 m off, pair-street-fill 2026-12-27; a copy 93.5 m off before), so it lay
  on one game as on no other. Its owner asks the games that show it
  (`CorpseSeen` with no bodies); each whose copy can be read answers once, to
  the owner alone; the first within 1 s, the lowest player's when two answer
  (`presence::SeenRests`), becomes the owner's word (`CorpsePose`) for everyone.
  Every such body stays on a list (`Corpses.reds` `TickApart`) and is seen to
  as this game's V comes within 70 m, moved as any laid copy is (above;
  `presence::SettleBody`). Then it is laid as told; or,
  nobody having seen it, ours is read and told; made to ragdoll first when it
  has none, once a second. Ten tries within 25 m in vain: `corpse pose`. From
  farther nobody can tell how it lies: tried on, a debug line every ten, no
  lesser path. A ragdoll whose physics the engine let go far off is started
  anew (`TandemCorpses.Freed`, `Restart`, research §13.564: its component off and
  on, as asks alone were dropped), not on a body held, burning or dead for less
  than a second; its copies are told neither its end nor its start. A body our
  V picked up and its owner refused it (`Takedowns.reds` `OnReply`) is put back
  the same way (`TandemCorpses.PutBack`).
- **Measured** (2026-11-28, `pair-corpse-pose`, three gangers thrown, five
  runs): copies within 0.01 to 0.08 m of the owner's bodies; one still
  sliding when read, 0.46 m (sent again since). A copy whose ragdoll has no
  physics body 3 s after its death (a death animation) is made to ragdoll
  (`TandemCorpses.Ragdoll`) and tried each second, 10 s at most. Before
  §13.203 (b29 to b32), a body off screen or far never got one: 19 of 24
  forced bodies (4 to 94 m from V) fell back, in corpse-rest, soak, boss
  and police scenarios.
- **Its blood pool** (built 2026-12-11; seen in game 2026-12-21,
  regions-corpse-part and pair-car-gunfight): the game's own,
  the death task's `BloodPuddleEvent` (3 s after a death, under the Chest
  slot), which a brain-off copy never runs. A copy that dies by its
  owner's word (`Npcs.reds` `Die`) has its own turned off
  (`SetBloodPuddleSettings`) and gets the event once laid and measured, or
  12 s after its death when no rest was told (30 s at most), only as the
  game gives one: a human whose pool no quest turned off, not in a seat
  (`TandemCorpses.Bleeds`, `corpse: proxy N bleeds …`; research §13.315). So the pool spreads
  under the body where the owner's lies (parity.md row 6).
  A copy dead here already when its owner's word comes is queued all the
  same (the handler spreads one pool once). One whose body comes after
  its death dies once that body is attached (`LiesDown`), and a queued
  pool waits for the attach: `DynamicEntitySystem.GetEntity` hands out a
  body before it (research §13.417), which `FindEntityByID` does not find,
  and its pool was dropped as gone (corpse-rest 2026-12-21).
  **A takedown's** (built 2026-12-14, protocol 49, not run in game):
  vanilla turns the pool off on a takedown's target only on the game that
  plays it (`DefeatTarget`, final-2.51.reds 284388:
  `SetBloodPuddleSettings(target, false)`), so the owner's V's takedown left
  no pool there and one under the copy, a guest's one on the owner's game
  (the NPC dies of a strike) and none under its own copy. Now the death's
  word says it: `NpcGone.flags` bit 0 `kGoneNoPool`, set by the owner from
  `ShouldSpawnBloodPuddle()` read when it says the death (`Npcs.reds`
  `Died`); a guest's takedown (`NpcAction` 3, 4, 5) reaches the owner, which
  calls `ScriptedPuppet.SetBloodPuddleSettings(npc, false)` before the kill
  (`Takedowns.reds` `Apply`), so the owner's NPC bleeds or not as vanilla's
  would and the flag says which. `Die` passes it to `TandemCorpses.Bleeds`
  (through a death our own takedown defers), which reads it instead of
  the copy's own setting. On a death only (the referee's `value.range`,
  decode refuses an unknown bit); the simulated host sets it on its
  takedowns.
- **Not shared**: the light crowd (`Character.LightCrowd_*`) has a ragdoll
  component with no physics body even made to ragdoll: neither read on its
  owner nor laid on a copy (`corpse pose`).
- **A game that links later, or joins** (built 2026-12-20, protocol 55,
  not run in game): never a witness, it shows no copy of that NPC; a
  placed NPC's death is the ledger's, and its body (§14) is laid as the
  owner's lies: the host keeps the owner's `CorpsePose` of a ledger death as
  a `DeathPose`, named by the placed NPC's entity, tells everyone and late
  joiners (`Endpoint::NoteDeathPose`), and `Ledger.reds` lays its body with
  it (`TandemPresence.LayDeathBody`, made to ragdoll and tried each second,
  10 s at most once told: `corpse pose` fallback). A death no ledger keeps
  (the crowd, an NPC never placed) has no body there at all, as before.
  Idempotent: a repeat lays the body the same way.

## 6. Crowd density

- **Alone in its region**, a game runs its normal crowd: nothing is turned
  off, nothing hidden. The `ChangeDensityModifier(0)` a guest applied for
  the whole session is gone.
- **Inside a higher-ranked linked player's region** (our V within 45 m of
  theirs; back to normal beyond 60 m): density 0, as before, and the
  crowd's own spawners off (its managers' spawn, held while they run, and
  the parking-space spawner, which density does not reach:
  `engine/crowd.cpp`, engine facts §13.158, §13.192;
  on again after, unless a quest holds the crowd off), once that has held
  for a second (at a join, a place not yet known covered a guest 1 km
  away for a moment and emptied its street). The two Vs see the same
  streets; one game populates them.
- **In the overlap only**: an NPC of ours first seen inside a higher-ranked
  linked player's region, and not in a fight, is suppressed (brain off,
  reactions off, hidden) and never announced. Its reactions on, it took a
  lure's stimulus and could hold its squad's one Investigate ticket, and
  the guest's own NPCs never walked to a distraction (research §13.205). Everything we already ran when the regions
  met stays ours and is shown to the other player (no pop on either
  screen); only _new_ spawns in the overlap are held back. Our NPCs outside
  that region are untouched. **A person one V sees exists for both**: one
  our V sees (`TandemSight.Seen`) that is not placed in the world is
  announced, not held back (`npcs::AdmitNew`): held back, it walked on
  unannounced on our screen only until out of sight, 20 s at most (the
  woman who walked up to the host's V on the guest's screen only in the
  first trailer's split shot, 0.4.0, 2026-12-23; `pair-crowd-same`, not run
  in game since). A placed one is held back for its stand-in, or where that player's world has nobody (§3,
  Twins). Each one waiting is judged again every
  round (`HoldBackDue`, `AdmitOf`'s verdict), listed or not: a twin and a
  dead vendor are held back uncovered too (on the host always). Guests' NPCs announced take the
  receiver's puppet slots, not the host's own NPCs' (a game's own need
  none): with three games or more, the farthest idle proxy gives its slot
  up (`npcs::SlotFrom`). One that holds a weapon, one our V sees go, one a
  scene holds and one kept out for a death stay in the world, nowhere for our
  V (`TandemVisibility.Absent`): meshes hidden (again 1, 2 and 3 s
  later, then in turn, 30 bodies a second, one a tick; ours looked at for a
  scene in a round of their own, each once a second up to 200), no collision, hit shapes,
  targeting, visible object, sound nor interactions (a scene's keep theirs),
  its hit shapes a point's size, its own time stopped, its shots and the hits
  on it dropped: with its brain off alone it took steps, and shot at it
  fought (`npc-absent-armed`, 2026-12-24). None is taken out of a fight
  (`Bury`). While a scene of ours holds it (until it fights in it:
  `TandemVisibility.BackToRest`), its time runs
  (`KeepStill`); a story NPC that a quest's scene of ours holds (one that
  holds our V too, or 5 s long: barks are scenes) and that no partner's copy
  stands in for within 3 m (known limit: whatever that copy does there) is
  seen until the scene ends or, unless it holds our V, such a copy comes; not
  one that fights, but seen it stays to the fight's end, and dead for good
  (`PlaysAPart`: one kept out for a death has no copy). When the copy it made room for goes, ours stays away until
  it streams out or the session ends: an empty place meanwhile (#1213 shows
  it again). The
  first is not hidden irreversibly: that call on an armed NPC crashed the
  game (engine facts §13.154). Until 2026-12-24 they were only "faded"
  (`TandemVisibility.Fade`), which draws nothing less (`story.md`, "Hiding a
  puppet with a fade"): they stood there whole. Known limits: a line a scene
  of the place plays on such a body is still heard; the talk prompt of one a
  scene holds may show from it while its owner's V talks to that NPC (it is
  not lent then).

- **A linked player that outranks us and has said nothing of where it is**
  (we just joined, or it sends no state): for three seconds our game
  neither announces nor hides its new NPCs; after that it takes that player
  to be with us (crowd off, own NPCs near us hidden), which is what a guest
  did before regions. Where a player is comes from the session's states
  (`TandemRegions.CoveredBy`), not from its puppet: a puppet takes seconds
  to spawn.

**The overlap, held back** (2026-11-20; built, not run in game). A _cover_
is the region of a linked player that outranks us (`regions::Covers`,
`TandemRegions.Covers()`): its game populates the world there. What ours
does about its own ambient crowd and traffic, beyond the three rules above:

- **`own_crowd = keep`** (a player's choice, against `own_crowd = suppress`; the default from 2026-11-29
  until the crash in the crowd's walk was fixed, `vehicles.md` §13.192,
  §13.194): none of what follows is done: our crowd and traffic stay as the
  engine runs them (not announced while covered), and the registry says
  `own crowd kept` (chosen) while our V is covered.

- **Around a cover** (our V linked, not deep inside), by this game's
  `overlap` setting (`tandem.ini`):
  - `density` (default): the crowd's density modifier follows the part of
    our region no cover overlaps (`regions::CrowdShare`: two discs of 60 m,
    in tenths: 0.9 at 100 m, 0.6 at 60 m, 0.5 at 46 m, then 0 inside 45 m),
    so the two crowds together are about one. The modifier is global: our
    crowd thins on our far side too.
  - `area`: a crowd null area (`CommunitySystem.EnableDynamicCrowdNullArea`,
    a 120 × 120 × 80 m box, not saved) is kept over each cover: nothing of
    ours spawns in it, pedestrian or car, and our far side is untouched.
    The plugin plans them (`regions::NullAreas`, `TandemRegions.NullSteps`):
    placed again when the cover's V has moved 15 m or after 8 s, each with a
    lifetime of 12 s, so one ends by itself if our game stops renewing it.
    Untested on 2.50 (`engine/regions.md` §13.95): opt-in.
  - `off`: neither.
- **A driver or a passenger** of a car of our world that is not shared is
  never hidden at the wheel: it follows its vehicle (not announced while in
  the cover, `TandemNpcs.RidesUnshared`).
- **Our own traffic** (`Traffic.reds` `HeldBack`): a crowd car of ours inside
  a cover, or anywhere while another game runs our area, is held back:
  never announced while in there, announced like any other once it has
  driven out and we run our area. Not quest, police, player or wrecked
  vehicles, nor one a V sits in. With `overlap_despawn = remove` (the
  default) each is taken out of our world with its riders
  (`traffic.md`, "One street, one game's vehicles"); `ask` asks it once
  to leave (`PreventionSpawnSystem.RequestDespawnVehicleAndPassengers`,
  which waits until nobody looks); `off`.
- **Restored when apart**: the covers go with the link (or the session):
  density is reset, the null areas are disabled, held back cars are shared
  again. NPCs hidden for good meanwhile (the unarmed crowd, out of sight)
  stay hidden until they stream out (§10); the ones kept in the world with
  their brain off (armed, in sight, a side character a scene holds) are
  ours again when the session ends in a world that stays: brain and
  reactions on, shown (`TandemNpcs.ShowHeldBack`, 2026-12-13, not run in
  game: a guest that left beside its own Misty kept an empty room until
  the area streamed again).
- The game's own levers only (a density, a null area, the bytes the
  crowd's own enable sets), so what expects a crowd (quests' own crowd
  nodes, fear reactions) keeps working; a quest's crowd switch is left as
  the quest set it.

`tools/game.sh cmd overlap` reports the setting, the covers, the crowd's
share, the null areas and the cars held back.

**The area owner** is the same rule as one answer per player, for what is
not an NPC: `Endpoint::AreaOwner(player)` (`regions::AreaOwner`) is the
game that runs the world around that player's V (its new NPCs, its crowd,
and its traffic and police, [`traffic.md`](traffic.md), "Who owns an area"):
its own game's, unless its V is within 45 m (60 m to leave) of a
higher-ranked linked player's V, then that player's; a linked player that
outranks it while either place is unknown covers it. Every endpoint decides
it every 250 ms from the places it hears (a guest hears every V's state),
so no message carries it. `Endpoint::OwnsArea()` is "ours, around our own
V"; scripts: `TandemRegions.AreaOwner(player)`, `TandemRegions.OwnsArea()`.

When regions first meet, both crowds are there for a moment in the overlap
(each real in one game, a proxy in the other, the same on both screens).
The lower-ranked game's share thins out as its people walk off and are not
replaced. Twins of placed NPCs are merged at once (§3).

## 7. Late joiners, vanishing owners, rebuilt worlds

- **A late joiner** gets the links (`Regions`), then the NPC domain of the
  owners it is linked with: spawns, owners that differ from the announcer,
  health, poise, holds, animation states, seats. It is linked with nobody
  until its first position arrives (`regions::Links::Wait`, and `Regions`
  says so at once), then with who is within 150 m (a link forms: below);
  nothing is shown either way on a guess (a joiner 400 m away was linked at
  its join and 3 of its cars spawned as proxies for 0.25 s, 2026-11-22).
  Still unplaced after 2 s (`Timing::placeWait`: a mock player standing
  nowhere), it is linked as any player whose position is unknown. In a
  session where nobody is placed yet (tests) nobody waits. So a game says
  where its V is as its session begins (`BeginSession`), not at its first
  tick, which stands still behind the loading screen: a host still loading
  when a guest came linked it on a guess, and the guest's own cars were
  held back and one removed until the host's first state (a mock host
  placed nowhere, regions-corpse-part 2026-12-21). A guest's waits for the
  Welcome (`net_thread.cpp`). Its scripts do
  not spawn a proxy farther than 250 m from their V.
- **A link forms**: the newly linked player is sent the owner's NPC domain,
  as a late joiner. **A link breaks**: it is sent the set it still sees
  (`NpcSet`), and drops the rest. The host's own game gets the same as
  events.
- **An owner vanishes** (no goodbye: 5 s of silence, `RemovePlayer`). For
  each of its NPCs, in the host endpoint:
  - the highest-ranked player who was linked with it and whose V is known
    to be within `kKeep` of the NPC becomes its owner (a player the host
    has no position of yet inherits nothing), and is sent an `NpcHandoverState`
    built from the session's record (last position, last health, flag
    _blind_: no target). Its proxy wakes up and its AI picks a target with
    its own senses. The others hear `NpcOwner`;
  - an NPC nobody is near, a pinned one, or one held by the player that
    left, goes (`NpcGone` reason 0) for whoever saw it.
- **The host vanishes**: the session ends for every guest, as before. Each
  guest's own NPCs were always its own real NPCs: they simply stay. Its
  proxies are deleted, bodies it had lent (given away in place) wake up
  again, its density returns. A guest alone in its region notices nothing
  but the notice.
- **An owner's world is rebuilt** (`Epoch`: fast travel, loading screen,
  a time skip; never a game back from photo mode, whose world stood still:
  `regions::NpcsLeftOnEpoch`):
  the players it leaves behind inherit its NPCs that are near them (not
  the pinned or seated ones: a companion travels with its owner). The owner's
  endpoint hears `NpcOwner` for each and its game stops running them. The
  ones nobody is near stay its own: its game reports them gone when its scan
  no longer finds them, as it always did, and finds new NPCs at the
  destination. Its game's word that one of those went may cross the
  host's `NpcOwner` (its endpoint forgets the NPC): the host shows it to
  that player again, as the heir's, when it still sees the heir
  (`m_inheritedFrom`, 5 s), records and level included (`NpcRecords`).

## 8. Consistency

- **The NPC digest** a guest gets covers the NPCs it must show: those of
  the owners it is linked with, with their owner in the hash. The guest
  hashes the NPCs it does not own the same way. A mismatch twice in a row
  asks for the domain again (`NpcSet`, spawns, owners…), as before.
- **`OwnedDigest`** (host → each guest, with each round of digests): the
  NPCs and the shared vehicles that guest owns, as the host's record has
  them. The guest hashes its
  own list; a mismatch twice in a row makes it send its whole set again
  (`NpcSet` of its ids, then spawn, health, hold of each; `TrafficSet` of its vehicles, then
  their spawns and statuses). The host drops what the sets no longer name, and answers what it names that the record
  gives to another (`NpcOwner`: a word on a new owner that was lost) or no
  longer holds and that is not of the guest's own range (`NpcGone`: its spawn
  of it would be refused). Neither applies to an NPC or a vehicle in a hand-over with that
  guest (§4). This is the same mechanism pointed the other way, for what a
  guest's lost `NpcSpawn`, `NpcGone` or `NpcOwner` would break.
- **Links** are in the players digest (`Regions.pairs`), and sent with a
  players resync. They were said to be and were not: a lost `Regions` was
  never sent again until the links changed, and an owner that believed it
  was linked with nobody sent no NPC states, so the host decided hand-overs
  from where its NPCs had been (`peer-regions` lossy stage, about one run in
  three under load).
- **Idempotence**: a repeated `NpcOwner`, `Regions`, `NpcHandoverState` or
  `NpcHandoverDone` changes nothing and raises no event. A spawn of a known
  NPC is not applied again. `NpcHandover*` are one-shots for the fault
  layer (never duplicated by it).
- **Only the owner speaks.** The host drops a guest's NPC message when the
  sender does not own that NPC (or, for a spawn, when the id is not in the
  sender's range). A guest drops requests for NPCs it does not own.

## 9. What stays host-only

- Quests, journal, phone, scenes, dialogue (`IsStory` messages), rewards.
- **Quest and story NPCs**: announced by the host and pinned (`NpcOwner`
  with `kNpcPinned`: a story NPC, `npcs::StoryNpc`, read by
  `TandemLedger.QuestNpc`: a quest's mark `IsQuest`, or its record's quest
  affiliation or spawn priority `Quest`; bosses; police units). The mark
  alone left the story's own characters out (Jackie, Judy, Panam, Takemura
  carry the priority and no affiliation, and the mark only while a quest
  points at them: 2.51's TweakDB, 2275 records of priority `Quest`), so one
  the host's V had left 80 m behind was handed to a guest beside it, its
  brain off on the host's game, whose quest commands it (2026-12-13, by
  reading; `handover-story-npc`, not run). Its game pins it again every
  5 s while it runs it (`TandemNpcs.RePin`): a quest's mark that comes
  after it was announced pins it too, and a pin that reached the endpoint
  before its spawn (dropped there) is said again. One seated, held or in a takedown
  is refused when asked (`npcs::GiveRefused`). They are never handed over
  and never inherited;
  far from the host they are simply not shared, as before. A guest's own
  copy of a pinned NPC near the host is its twin and gives way (§3).
- Time of day, weather, difficulty, the session's roster, loot arbitration
  of dropped items, game over.
- The arbitration itself: links, owners, hand-overs, digests.
- Police _heat_ is not shared: each game's `PreventionSystem` chases its
  own V with its own units (they are NPCs like any other: owned by the game
  that spawned them, shown to linked players, pinned).

### Gigs: grouped or apart, and holding a region

What the quest work needs from regions
([`quest-carryover.md`](quest-carryover.md), "Whose gig is it": a gig
belongs to the world of the player who starts it), and how each point is met.

1. **One "grouped or apart" fact per player, with hysteresis, for scripts
   and core.** _Apart_ is "linked with nobody"; links have the 150 m / 190 m
   hysteresis of §2, so a doorway never flips it. A player's _group_ is
   itself and everyone linked with it, directly or through others
   (`regions::GroupOf`), and the group's _leader_ is the player whose
   world's quests are played there (`regions::Leader`): a player that holds
   its region, else the host, else the lowest id; a player apart leads
   itself. Core: `Endpoint::Apart()`, `Endpoint::RegionLeader()`, the
   `RegionsChanged` event (links and leader). Plugin, any thread:
   `Regions::Get().IsApart()`, `.Leader()`. Scripts: `TandemRegions.IsApart()`,
   `TandemRegions.Leader()`. The quest freeze holds a guest's gig phases
   exactly when `Leader() != you`.
2. **While apart, a guest's game owns and shows the NPCs around its V, gig
   NPCs included, and shares them with a partner who arrives.** Apart,
   nothing of a game's own is hidden and its crowd is on (§6). When a
   partner links, every NPC the guest runs stays its own (ownership is
   sticky, §1) and is announced to the partner, which shows proxies: the
   partner is a helper.
3. **A region keeps its owner while a gig phase of that world is active
   there.** The owner's game says so with `RegionHold` (`Endpoint
::SetRegionHold`, `TandemRegions.Hold(true)`; the quest work calls it
   when a gig phase of its own world starts where its V stands, and with
   `false` when it ends; `tools/game.sh cmd region hold on` for tests).
   While a player holds:
   - it **ranks first** where regions overlap, before the host: the other
     games hold back their new spawns inside its region and turn their
     crowd off deep inside it, so the gig's next room is populated by the
     holder's game even when the helper gets there first;
   - **none of its NPCs is handed over** (`regions::Taker` returns nobody
     for an owner that holds; its own game refuses too);
   - it **leads its group**: the helpers' own copy of that gig waits, and
     so do their NCPD activities (`story.md`, "Open-world activities").
     A holder that leaves the session holds nothing (the host says so).
4. **Quest NPCs are never handed over between games.** Pinned (§4, §9):
   never asked for, never inherited, refused by their own game.

**Where this differs from the rest of the design**, and what it costs:

- Without a hold, rank is static (host first), and a guest mid-gig would
  become "grouped, not the leader" the moment the host came within 150 m:
  its gig would freeze and its new gig spawns near the host would be held
  back. The hold exists for that case; the quest work must set it before
  the gig's first NPCs spawn. Until it does, a guest's gig is only
  protected by rule 4 (pinned NPCs) and by ownership being sticky.
  **The guest's game sets it for a gig the host has done**
  (`OwnContent.reds` `HoldForGig`, core `own::GigHold`, 2026-12-26, not run in
  game; scenario `gig-hold`). A gig is under way from an objective of it done
  while apart (its place reached, a target down; the call that offers it is
  none, the V may be anywhere), until 20 s after its quest ends, its V 150 m
  from where it last moved, 15 min with nothing of it moved, or a scene of the
  host's within 40 m. The host has done it when its journal, as mirrored, says
  so (`TandemStorySystem.HostDid`).
- **A gig the host has not done waits as it comes near**, however far the
  guest is in it (decided 2026-12-26, after two real games: both had "Scrolls
  Before Swine", the guest inside; the host 29 m off, the guest's tracker
  stepped back to the host's stage; 480 m off again, it was back where it
  was, 185 entries, 0 wrong). Held on, the host's own copy would start over it
  as the host walks in, and that cannot be stopped safely: holding a quest
  phase back keeps its signals out of the graph, and a host saves in a
  session (autosaves too), so a save made meanwhile would have lost them, the
  gig stuck for good. A guest's never can: it does not save.
- **Both are told, before the games link** (`GigNotes.reds`, core
  `own::GigNear`: at 250 m, once an approach, again after 300 m; not run in
  game, scenarios `gig-waits`, `gig-partner`): what becomes of the gig, by
  name, on the guest's screen and on the host's, which hears of it from the
  guest's game (`proto::OwnGig`, guest to host, a state said as it changes).
- **The host is not paid a guest's gig.**
- No hand-over mid-gig means the holder's NPCs stay shared only within
  90 m of the holder's V (`kLose`). A helper that stays in a room the
  holder has left by more than that sees those NPCs go, although its own V
  is next to them. Accepted: the gig is the holder's.
- Two players that each hold a gig and then meet both keep their NPCs; the
  group's leader is the host if it is one of them, else the lowest id, so
  the other one's gig waits while they stay linked (the freeze already
  holds and resumes a gig left half done).
- A holder that vanishes mid-gig: its gig NPCs that are not quest NPCs are
  inherited by the helpers near them like any others (§7) and fight on;
  its pinned ones go.

## 10. Edge cases

| Case                                                              | What happens                                                                                                                                                                                                                                                        |
| ----------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Two players stand between each other's NPCs                       | nothing moves: an NPC changes owner only when its owner is beyond 80 m of it                                                                                                                                                                                        |
| An NPC chases a player away from its owner                        | it is handed to the chased player when the owner is 80 m behind: wounds, burns and target kept                                                                                                                                                                      |
| The owner walks off, nobody is near the NPC                       | no hand-over; beyond 90 m from its owner the NPC leaves the shared world (`NpcGone` 0), as at the 60 m edge before                                                                                                                                                  |
| A hand-over is asked while the NPC is grappled, carried or hacked | the giver refuses; asked again 5 s later                                                                                                                                                                                                                            |
| The NPC dies during a hand-over                                   | the giver answers with its death (`NpcGone` 1) instead of a state; the host drops the hand-over. Dead bodies never change owner: a corpse stays with the game where it fell                                                                                         |
| The receiver leaves or vanishes before `Done`                     | it owned the NPC already: the vanish rule (§7) finds an heir, the giver included (its body is still there, lent)                                                                                                                                                    |
| The giver vanishes before its state arrives                       | the NPC was still the giver's: the vanish rule                                                                                                                                                                                                                      |
| Both players fast travel at once                                  | each epoch moves that owner's NPCs on; with nobody left near them they all go                                                                                                                                                                                       |
| A player in cyberspace or a braindance                            | its place is its body's; its game shares no NPC while away (as before), and takes none: it refuses hand-overs                                                                                                                                                       |
| A player in photo mode                                            | the double of its V that photo mode poses, and any character that comes while it is on, are neither shared nor held back (`PosesForPhoto`): the double's proxy is a player to the engine, and its going ended the partner's session and froze its game (2026-12-29) |
| NCART                                                             | no NPC is shared from a train (as before); passengers are each game's own                                                                                                                                                                                           |
| A guest joins far from everyone                                   | linked with nobody until its first state, then only if within 150 m: no proxy either way, its crowd never off                                                                                                                                                       |
| Three players, A–B linked, B–C linked, A–C not                    | an NPC of A's is shown to B only. If B takes it over, C starts seeing it (it is B's now)                                                                                                                                                                            |
| A lent body (given in place) when the link breaks                 | it was the game's own entity: hidden for good, like a suppressed NPC (it belongs to the other world now)                                                                                                                                                            |
| A woken proxy (taken over) that walks out of its owner's range    | deleted by its owner when it leaves the shared world: it is one of our spawned entities, the game would never stream it out                                                                                                                                         |
| An older build in the session                                     | the new messages are appended; a build that does not know them ignores them and never owns an NPC as a guest (the protocol version is unchanged, so it is not refused: do not mix)                                                                                  |

## 11. Where the code is

| Piece                                                  | Where                                                                                                                                                                  |
| ------------------------------------------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Constants, rank, links, hand-over, heir and area rules | `core/include/tandem/regions.hpp`, `core/src/regions.cpp`, `tests/regions_test.cpp`                                                                                    |
| Messages                                               | `protocol.hpp`: `Regions`, `NpcOwner`, `NpcHandover`, `NpcHandoverState`, `NpcHandoverDone`, `OwnedDigest`, `RegionHold`                                               |
| Ownership, routing, arbitration, retries               | `core/src/endpoint.cpp` (search "Regions"), `tests/regions_endpoint_test.cpp`                                                                                          |
| Natives for scripts                                    | `plugin/src/region_natives.cpp` ↔ `scripts/tandem/RegionNatives.reds`                                                                                                  |
| Owner and proxy sides in one game                      | `scripts/tandem/Npcs.reds`, its rules `tandem/npcs.hpp` (`TandemNpcRules`, `tests/npcs_test.cpp`); give, take, suppression, twins: `scripts/tandem/Regions.reds`       |
| World vehicles of several owners                       | `core/src/endpoint_traffic.cpp`, `tests/traffic_regions_test.cpp`, `scripts/tandem/Traffic.reds` (`traffic.md`)                                                        |
| Mock player as an NPC owner                            | `tandem-peer --mode region` (`peer/src/main.cpp`), `tests/peer_regions.sh`                                                                                             |
| The death ledger, twins                                | `tandem/ledger.hpp`, `tandem/twins.hpp`, `NoteDeath` and `RecordDeath` in `core/src/endpoint_regions.cpp`, `scripts/tandem/Ledger.reds`, `tests/ledger_test.cpp` (§14) |
| Scenarios                                              | `tools/scenarios/regions-apart.sh`, `regions-meet.sh`, `regions-vanish.sh`, `regions-overlap.sh`, `ledger-guest.sh`                                                    |
| The overlap                                            | `regions::Covers`, `CrowdShare`, `NullAreas` (`regions.hpp`); `TandemNpcs.UpdateQuiet`, `UpdateNullAreas`; `TandemTraffic.HeldBack`                                    |

## 12. Testing

Without the game (all in `task test`):

- `regions_test`: links with hysteresis, unknown places, a joiner linked
  with nobody until placed, rank, the take, heir and area-owner rules.
- `regions_endpoint_test` (loopback UDP, real endpoints): a guest owns NPCs
  and the host shows them; apart, nothing is shared either way; meeting
  shares both sets; hits, effects, hacks, actions and replies reach the
  owner and come back; an owner's word on its NPC (hits, cues, shots,
  hacks, animations, holds, wounds, poise, health) reaches no guest just
  past the link distance, while a V's own area hit still does; a lost
  `Regions` healed by the players digest; a hand-over when the owner walks
  away, the same with a third of all messages lost (every NPC run by
  exactly one game, whatever was lost; 50 runs in a row), a refusal; an old
  owner that missed the word on the new one stops running it; an owner
  that vanishes (heirs, and nobody near); an owner's epoch; digests in both
  directions; the area owner around each player as every endpoint sees it,
  with its hysteresis.
- `peer_regions.sh`: two mock players, one hosting and one in
  `--mode region`, far apart and then walking together, with `--drop`
  (the lossy stage walks off once the guest knows it is linked,
  `--region-leave-linked`, and waits as long as a few lost resyncs take;
  `--fault-seed` replays a run's faults, whose seed is logged).
  The guest also runs cars of its own (`--region-cars`, one driven by its
  NPC): handed over to the host when it walks off.
- `traffic_regions_test`: a guest that owns its area shares its vehicles
  with linked players only, requests reach that guest, a meet and a part
  (the vehicle and its driver handed over and back, no pop, no duplicate), a
  third player, a refusal and a failed take, an owner that vanishes or
  fast travels, the owned digest, a late joiner.

In the game (one PC and the mock player):

- `regions-apart`: the game hosts, the peer joins 1 km away with NPCs of its
  own. Expect no proxy, the game's NPC count unchanged, no `NpcStates`
  leaving. Then the game as a guest of a far host: "own crowd on", nothing
  hidden.
- `regions-meet`: the peer walks into the game's region with three NPCs.
  Expect proxies of the peer's NPCs on the game, a hit on one routed to the
  peer, then the peer walks off leaving them: "handover in" lines, the
  proxies now attack on their own. The reverse with the game walking away
  is a manual check (the game's V has to move).
- `regions-vanish`: the peer owns NPCs next to the game and is killed
  without a goodbye. Expect the game to inherit them within 5 s
  ("inherited npc …"), none duplicated, none frozen.
- `ledger-guest`: the game stands by a placed vendor of its own world and
  joins a mock host 300 m away (or at `LEDGER_AWAY`, a spot to stand on)
  that runs "the same" placed NPC (its record and entity) and kills it.
  Expect `ledger: placed npc … died in player 1's game`, `our copy is kept
out of our world`, and with `LEDGER_AWAY`, once our V is teleported
  there, `a body for placed npc`.
- Twins: `vendor-guest` (`progression.md`) notes which way our own vendor
  gave way (`the same placed NPC`: by identity). Two identical guards side
  by side need two real games (the mock player cannot stand NPCs on ours):
  expect two `is the twin of` lines naming two different NPCs of ours.
- `regions-overlap`: the game joins a mock host 100 m away that walks up
  and off again. Expect `own crowd at 0.9` (or, with `overlap = area`, a
  `crowd null area … over player 1's region`), `own crowd off` deep inside,
  `crowd vehicle(s) of our own held back` in `cmd overlap`, and the crowd
  back after. Look for: the street's density while near (not doubled, not
  empty), no driverless car, how fast the crowd returns.
- `wheels-guest-area` (`traffic.md`): the peer owns its area and runs cars;
  they are shown as proxies when it comes near and handed over, driver
  seated, when it walks off.

## 13. Open points and risks

See the tags in [`../research/engine/regions.md`](../research/engine/regions.md).

1. **Waking a proxy** (`AIHumanComponent.Toggle(true)` after `false`)
   held on 2.50: 212 NPC handovers in the 49 kept scenario logs of
   2026-11-29 to 12-06 (pairs, soaks, crowd crossings), not one
   `did not wake up`; on 2.51 no log was kept (regions-meet passed 12-14
   and 12-16). The respawn fallback (`proxy respawned`) stays: it shows
   one frame of swap and loses the animation in progress.
2. **An adopted ambient NPC** (another game's crowd: no placed id, no
   story character, not fighting, seated or down; `npcs::JoinsCrowd`) is
   sent the quests' `AIJoinCrowdCommand` when taken over (`Npcs.reds`
   `JoinCrowd`) and walks with our crowd; not run in game (`regions-meet`
   hands NPCs over: its `joins our crowd` debug line). A community's NPC
   handed over is no longer in its community here: it stands or wanders by
   its record's default behaviour until it leaves the shared world.
3. **Twins**: by identity where the owner named one, else one to one (§3).
   Identity is `TandemPlaced.IdOf` (§14, "Which NPCs"): the NPCs of one
   community entry share it (an entry with a count: three of a gang at a
   Kabuki corner, npcs 126 to 128 of one entry, 2026-12-23). Each is
   announced under a **member id** of its own: the entry's id plus an index
   below `regions::kEntryMembers` (16384: 64 for each announcer, by the
   player id in the NPC's own, so that two games never give two people one
   id), the first of its share from the NPC's counter on that no NPC still
   shared carries (whoever runs it: one handed over keeps its id, a host's npc 570
   handed to a guest, seat-moves 2026-12-22), none of ours announced this
   round, and no death of the session names (`regions::PlacedMember`,
   `TandemRegions.PlacedFree`, which replaced `TandemRegions.PlacedTaken`); a
   static entity's own id is an entry of one, carried while it is free. An
   entry's id is a multiple of 16384 (`TandemPlaced.IdOf` spreads and cuts
   it), so the members of two entries never meet, whatever their names; a
   static entity's id, which the game made, is that person's alone however
   near another's lies (`regions::OfEntry`): no count of the game's ids is
   needed. Two live NPCs under one id
   broke the protocol (the referee's `ids.reused`, coop-arrive 2026-11-29;
   the endpoint refuses an `NpcPlaced` it would break, core
   `regions::PlacedHolder`). Nothing a script reads numbers the NPCs of an
   entry alike in every game (the stub gives the spawner and the entry's
   name only), so the index is the announcer's order, and which of another
   game's members is which of ours is decided by place: a proxy pairs with
   ours of its entry (`regions::OfEntry`), the nearest pairs first
   (`twins::Match`, rule 1), and a new NPC of ours is held back behind a
   proxy of its entry. Only with every member id taken is one shared as an
   ordinary NPC (the `placed entry shared` fallback). Until 0.4.0 the
   second and later NPCs of an entry went out that way, the fallback's
   notice on every drive through Kabuki (2026-12-23), unpaired by place
   (ours carried the entry's id) and their deaths not kept.
4. **Deaths across regions**: the ledger (§14), for placed NPCs, for the
   session. Not kept: the crowd, an NPC no community posted, the host's save.
5. **Traffic and parked cars** follow the NPCs' ownership (`traffic.md`,
   built, not run in game). Our own crowd's cars where another game runs
   the street are held back and kept from spawning (§6, "The overlap, held
   back") and removed from our world (`overlap_despawn = remove`,
   `entEntity.Dispose`; measured 2026-11-22: none left within 100 m of a
   riding guest), and so are our own parked cars, wrecks and parked police
   cars there, those we already shared included (on foot too: an overturned
   wreck stood in both worlds, yellow on one screen and red, burning, on
   the other, 2026-11-23).
6. **The epoch fence** covers requests aimed at the host's world only; a
   hit in flight at a guest owner whose world was just rebuilt is dropped
   by that guest because it no longer owns the NPC.
7. **Bandwidth**: an owner with 64 NPCs sends about 13 kB/s of states to
   the host while linked with anyone; the host relays it to each linked
   guest. One message carries 64 (`proto::kMaxNpcsPerState`: one datagram,
   tested); with more within the 100 m share (a Kabuki crossing had 78) the
   ones we run and those within 60 m go first, the farthest new ones wait.
   Measured at 64 walking NPCs, `NpcMotion` was 24 to 42 kbit/s up
   (2026-11-23).

## 14. The death ledger

The same dead stay dead: a placed NPC (a guard at its post, a gang member
at its hangout, a vendor) that any player kills is dead in every game for
the rest of the session, also for a player who was at the other end of the
map and comes by an hour later. Built and tested without the game.

- **Which NPCs.** The ones their owner said are placed (`NpcPlaced`), by
  the id every game gives them (`TandemPlaced.IdOf`, `Ledger.reds`): never
  the crowd (`IsCrowd()`); the entity's own id when it is static; else, for
  a community's NPC, an id made of its entity stub's spawner (the
  community's entity, a static id) and entry name
  (`gameEntityStubComponentPS`, as the game's own `CheckStubData`). On 2.50
  a community's NPC has a dynamic entity id (Viktor: `895e01`; 126 NPCs at
  kabuki-market and vik-clinic, none static, 2026-11-21), so the static id
  alone named nobody. The stub's id is **not yet run in game**
  (`ledger near` and `vendor near` log what each NPC goes by). The NPCs of
  one entry share an id, and each is in the ledger by its member id (§13,
  3): as many of our own copies of the entry are kept out as members died
  (`ledger::Deaths::OfEntry`, `TandemRegions.EntryDeaths`,
  `TandemLedger.Buries`): those that fell in our own world by their entity
  ids, which the game posts them anew under (`NoteFell`, let go with their
  deaths, `ForgetFallen`; research
  `engine/npcs.md` §13.7), another's death or one whose id is not back 3 s
  after its entry was: whichever of ours comes first; less those who
  lie here themselves (`TandemNpcs.LyingOf`: without them, one of a group
  killed at its post had a living one beside it kept out too, once the
  fight was over; in 0.4.0 for the one of them it named, found by the
  simulated block, 2026-12-24; scenario `ledger-group`), never one held
  back already.
  The vendors (`Vendors.reds`: `SendVendor`, our own vendor of a proxy,
  the dead ones) go by the same id when they have one, else by their
  vendor id and stall (`TandemVendors.IdOf`, `progression.md`: the crowd's
  vendors, never in the ledger). A knock-out counts (`kDeathKnockedOut`: such an NPC
  never gets up); a later death of the same NPC, killed where it lay,
  turns that entry into a death once (stamped anew, its body shown dies;
  `Deaths::Takes`, the owner's endpoint keeping the knock-out's record:
  `m_downPlaced`), never back.
- **Who records.** The owner's endpoint, when its game reports the NPC dead
  or knocked out (`SendNpcGone`): `NoteDeath` builds an `NpcDeath` from the
  NPC's records (entity, record, appearance, where it last stood) and
  sends it to the host before the `NpcGone`. Scripts say nothing more than
  `TandemRegions.Placed` when they announce the NPC.
- **Who keeps.** The host (`ledger::Deaths`, `tandem/ledger.hpp`): it
  checks the sender runs that NPC, stamps the death (`by`, `order` from 1,
  `timeUs` on its clock), keeps the newest 256 (`kMaxDeaths`; the oldest
  goes, the same in every game) and tells **everyone**, linked or not, its
  own game and the reporter included. A late joiner is sent the whole
  ledger with the world; the world digest covers it (a lost word comes back
  with a world resync). One entry per entity: a repeat is applied nowhere
  (the referee's `ledger.changed`, but for a knock-out's death).
- **Applied** by each game's scripts (`Npcs.reds` `Share`, `Ledger.reds`):
  ten times a second, an NPC of our own world within 90 m whose placed id
  the ledger names is taken out of the shared world if we had announced it
  and hidden (`Bury`: brain off, `TandemVisibility.Absent`, so that it stays in the world: the
  ledger counts those it keeps out by their ids, and `HideIrreversibly`,
  which has the scene detach them, let it take a whole group for one death,
  one a round, as our V came back: niwaki-plaza, 2026-12-24), unless it lies there
  itself (dead, unconscious, defeated) or is one of ours in a fight. A
  quest NPC of our own world is only hidden for a death in the host's
  game: a gig of ours may still need the one a partner killed in its own
  world. A quest NPC is one whose character record has a quest affiliation
  (`Character_Record.Quest()`, anything but `General`) or the spawn
  priority `Quest` (`Priority()`), both there from the start, or that a
  quest marked (`IsQuest()`, which can come after the NPC
  first streams in, when it was buried already; `TandemLedger.QuestNpc`
  asks `npcs::StoryNpc`, 2026-11-21 and 2026-12-13, not yet run in game).
  Never killed: nothing reaches a save.
- **The body** (`death_bodies = on`): for a death less than 10 minutes old
  (`ledger::kBodyForUs`) in another game, within 70 m of our V (100 m to
  drop it, 8 at a time, the nearest), a copy of the NPC is spawned where it
  fell and laid down with no death played (`Kill(null, skipNPCDeathAnim)`,
  or unconscious for a knock-out), tagged `Tandem.Body`, never shared,
  deleted when our V leaves. Not for a death we saw (its proxy is the
  corpse) nor for our own kill. Its loot is the session's list
  for that person (`loot.md`, "Shared loot"), our game's own roll only when
  nobody ever said one, once: a body that may have been looted here
  before is laid empty (`ledger::Looted`, by person: a knock-out its death
  follows is the same body, though stamped anew). That is one whose body
  here lost something to our V (`ledger::LootTaken`, looked at once a
  second, not known counting as taken: walk 100 m off and back, and it was
  rolled anew, an iconic included), and everyone in the ledger as a save of
  ours loads inside the session (the V of that save kept what it had taken
  by then). A death our V never looted keeps its loot. Let go with the
  death (`WorldRewound`). Limits: a session left, a save loaded, the session
  joined again within the 10 minutes, or a V of the other body loaded (the
  session starts again for it): only the session's list remembers what
  was taken. Script tests `tests/scripts/Bodies.reds`, scenario
  `ledger-loot-again`.
- **The host's own save load** (inside the session): its new world runs
  again every NPC the session saw die before, the guests' kills too (a
  quest replayed from the save, the death screen's reload since #709,
  waited for ever on an enemy hidden before its fight, one a guest killed
  as well). Every endpoint and game forgets the deaths up to the load and
  the vendors said dead before it (`proto::WorldRewound`, protocol 51:
  `Deaths::Forget`, `Regions::Rewind`, `vendors::Book::ForgetDead`: the
  plugin's `DiedBy` and `VendorDead` say they live; the scripts bury those
  vendors no more, `TandemVendors.Watch`). The plugin forgets on the net
  thread as the word comes out of the endpoint, and again in its order in
  the combat inbox: the scripts drain that inbox after `TandemNpcs.Share`,
  whose first round in the host's new world buried for good the reloaded
  fight's enemies (pass 5). A later death of one is a new
  entry, numbered on (the referee's
  `ledger.forgotten`, `ledger.rewound-back`). What a game hid stays hidden
  until it streams out; a guest's world keeps its own bodies by its game's
  rules, as after a session. A guest lays no body for a death whose NPC a
  proxy there shows alive (`TandemNpcs.ShowsAlive`: its owner's world runs
  it while the death is on its way). A guest's load changes nothing: its
  kills are the session's facts. Until 2026-12-15 only the host's own
  kills were left out, in its own world alone (`ledger::OfOldWorld`,
  `Endpoint::OldWorldDeaths`, `Regions::OldWorld`). Read offline, not run.
- **At leave, and saves.** The ledger is the session's: every endpoint
  forgets it with the session, the bodies are deleted, and what a game hid
  stays hidden until it streams out, then is alive again in that game's
  own world. A guest's save is not changed (a guest never saves in a
  session, and nothing was killed); **neither is the host's**: after the
  session, what a guest killed alone is alive in the host's world again.
  The killer's own world keeps its dead by the game's own rules.
- **Settings** (each game's own, `tandem.ini` only): `death_ledger = off`
  (others' kills stay alive in our game), `death_bodies = off`.

**Limits.** An NPC seen from farther than 90 m is alive until our V is
within 90 m. An entry is a place of death; its body's pose comes with its
`DeathPose` once its owner's body came to rest (above, "Corpses"). A
community the killer's game respawns later stays hidden in the others. An
NPC with neither a static id nor a community's stub is not kept
(`engine/regions.md` §13.94). A report lost on its way to
the host is not sent again (ENet delivers it; only the fault layer loses it).

Tests: `tests/ledger_test.cpp` (the ledger's order, bound and digest, whose
body shows and for how long, the messages, twins), `tests/regions_endpoint_test.cpp`
("a placed NPC…", "the ledger…": alone on the host and on a guest, a
knock-out, a late joiner, a lost word healed by the digest, a reporter that
vanishes, an heir's kill, the host's save load and its lost word), `tests/referee_test.cpp` (the ledger's rules),
`tests/peer_regions.sh` (two mock players apart, each kills a placed NPC:
`tandem-peer --mode region --region-placed HEX --region-kill-at S`).
In the game: `tools/game.sh cmd ledger`; `ledger near` / `ledger goto`
(the nearest placed, alive, non-quest NPC of our own world within 200 m,
a vendor only when no other is there: ours stays hidden after the test,
with how many NPCs and placed ones are there: `ledger-guest`'s; none
placed: how many are not the crowd's, how many vendors, and the nearest
of the former with its id; kabuki-market had 46 NPCs, none static,
2026-11-21); scenarios `ledger-guest`,
`vendor-guest` (§12).
