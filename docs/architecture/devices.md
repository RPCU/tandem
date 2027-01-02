# Devices and world objects

A door one player opens is open for the other. A camera one player hacks
no longer watches the partner. A barrel that blew up is gone in every game.
This file is the design; the engine facts behind it are in
[`../research/engine/devices.md`](../research/engine/devices.md), each with
its tag. **Status (2026-11-19): built and tested offline (core, mock
player, scripts compile); nothing has run in game yet** — the scenarios at
the end are the first thing to run.

Code: `core/include/tandem/devices.hpp` (the record, and who breached
what: `devices::Breaches`), `core/src/endpoint.cpp` (who hears what),
`plugin/src/natives.cpp` (`ReportDevice`, `UseDevice`, `AskDevice`,
`TakeDeviceEvents`; `SendBreach`, `TakeBreachEvents`),
`scripts/tandem/Devices.reds` (the game side), `scripts/tandem/Breach.reds`
(Breach Protocol), `tests/devices_test.cpp`, `tests/breach_test.cpp`.

## The decision: the host owns every device, a guest's own copy changes first

Two candidates:

- **Host-owned state, guests ask** (as for NPCs). One owner, one order of
  events, and the host's game is where quests and NPC AI look at devices
  (a quest waits for a door, an NPC walks to a distraction), so its copy
  must be the real one anyway.
- **First actor wins, host arbitrates** (as for dropped loot). Feels
  instant, but a device is not a thing one player ends up holding: it has
  a state every game must agree on, and the host's quests change devices
  with no player involved.

Chosen: **host-owned, with the guest's own copy changed at once**. A
guest's V operates the device in its own game, with the game's own prompt,
animation and sound, and never waits (principle 2). Its game then tells the
host _what the device is now_; the host's game brings its own copy to that
state the game's way and its word goes to everyone. That is first actor
wins in feel and one decider in fact: when two players act within a ping,
the host's order of arrival decides, and the loser's copy is put back by
the host's word (a door that shuts again, as it would for a slammed door).

One principle follows for devices that act on players (cameras, turrets,
mines, lasers, barrels): **a device runs in every game against that game's
own V; what it _is_ is the host's** (and, for a turret, what it turns to
and fires at: "A device's fire"). The game's sensing code is written
around the local player (it does not treat a puppet as one), a turret that
shot a guest through the network would hit late, and each game already has
the device, its cone and its gun. So your V is seen, shot and blown up by
your own game's copy, at once; the host forwards none of a device's hits on
a puppet (`Combat.reds`, `ForwardsToPlayer`); and the copies agree because
their state (on, off, friendly, destroyed, the alarm) is the host's.

## What is synced, and who owns it

<!-- prettier-ignore -->
| Device (state class) | What is synced | Owner |
| --- | --- | --- |
| Doors, gates, shutters (`DoorControllerPS`) | open, locked, sealed; status | host; a guest's own copy changes first. A lift's door: its lock is its own game's lift's, never told by a guest, and back to the host's word after 2 s (`LockOnly`) |
| Elevators (`LiftControllerPS`) | the floor it is at or going to (every game's cabin leaves together; paused by a quest, `QuestStopElevator`, it keeps the floor the record named, its target mid-ride: core `devices::LiftFloor`, `LiftRides`, and no copy starts a ride on it); held by a quest on its way (`kDevicePaused`, protocol 55: every copy on its way is held with it, `QuestStopElevator`, and let go with it, core `devices::LiftPause`; a copy that arrived first stays at its floor, the bit not compared there); status | host. Who rides: each V is carried by its own game's cabin; the others' Vs and NPCs stand in ours ("Riding a lift") |
| Cameras, turrets (`SurveillanceCameraControllerPS`, `SecurityTurretControllerPS`) | on, off, unpowered, disabled (destroyed), friendly (turned, or in a player's hands), hacked | host. Seeing and shooting a V: that V's own game's copy; a friendly one sees no V in any game ("A camera or turret turned"). A turret's aim and shots: the host's turret ("A device's fire") |
| The alarm (`SecuritySystemControllerPS`) | safe, alerted, combat | host. Raised by whichever game's device saw its V (on the host: as that V's puppet, where it stands, so the NPCs go there); called off by the host only |
| Access points (`AccessPointControllerPS`), their networks | breached; each device's "quickhacks open" bit (its own, read only when the ping preset's `QuickHacksExposedByDefault` is off: with it on, every device reads open and nothing closes it, so no game says the bit, and a guest's copy matches the host's word whatever its bit says, `devices::Matches`); what the breach's daemons did to each device (their own state) | host. Breached once for everyone; the datamine's money and shards go to who breached (rolled by that game, as corpses and containers are) |
| Computers, terminals (`ComputerControllerPS`, `TerminalControllerPS`) | status, hacked; what they did to the devices they command (those devices' own state) | host. Reading mails and files: each player in their own game; a quest fact a read sets follows the story rules |
| Barrels, mines, traps (`ExplosiveDeviceControllerPS` and kin) | exploded (played as an explosion where it is in sight, a record elsewhere; a record of one in sight: its wreck, no blast); status | host. The blast hurts each game's own V from its own copy, and NPCs in the host's game only; a guest's doing goes off on the host's copy from that guest's puppet (`ExplosiveDevice.TandemDetonate`: its kills and its crime the guest's; not yet run in game) |
| Radios, TVs (`MediaDeviceControllerPS`) | on, off; the station or channel | host |
| Disposal containers (`DisposalDeviceControllerPS`) | the bodies it still takes (its `value`, protocol 55; its light, door and frost follow: `TandemShowUses`); status | host. The body and its loot bag: `stealth.md` (each game drops its own copy's bag, as vanilla's disposal does) |
| Lights, fuse boxes, generators, fans, vending machines, any other device | status (on, off, unpowered, disabled), broken, hacked, distracting (a glitch); a player's quickhack on it (a distraction, a screen's glitch, an overload, a trap set off) is played on every copy, so the NPCs of each game come and look ("A device's quickhack, on every copy") | host. A vending machine's sale: the buyer's own game (money and item are that V's); what it drops is a shared world item, dropped by every game's copy of the machine (`loot.md`) |
| Glass, covers, breakable scenery | the moment a piece breaks (`Fracture`): physics destruction has no script state; the session's record of what broke, for who was not there | nobody: a break is for good, whoever's game saw it first tells; the host keeps the record ("Glass and breakable scenery") |
| Loot containers | nothing (per player: `loot.md`) | each player's game |
| Spawned devices (dynamic ids), vehicles | nothing here (not the same entity in two games; vehicles have their own sync) | — |

A device is **named** by its entity's static id (64 bits, from the world
file: the same in every game) and the class name of its state; its
`PersistentID` component is always `controller`.

## Riding a lift

Built 2027-01-02 (`Lifts.reds`, `plugin/src/lift_riders.cpp`, core
`tandem/lifts.hpp`), not yet run in game; research §13.652. Each game's own
cabin rides; what makes it one ride:

- **Who rides stands in our cabin.** The others' Vs and NPCs come as
  positions, drawn a moment late: over or under our cabin by that moment's
  way. `Lifts.reds` says each tick where the cabin is
  (`MovingPlatform`'s place); core's `lifts::Rider` keeps each body's height
  over its floor from when it last stood in it, sees it leave (0.05 m the
  cabin's way, or its V's "in a moving elevator" flag) and gives how much
  higher or lower to draw it: `Runtime::ViewOf` adds that for the movement
  controller and the scripts. Across the cabin it moves as its stream says; a
  jump is its own. Let go as both cabins stand, as it steps out (6.5 m), or
  more than 8 m apart. One that stays on the landing never moves with it.
- **An NPC leaves its workspot** as it rides (`TandemNpcs.RidesLift`): played
  on its copy, a workspot keeps it where it stood. Back in it 0.5 s after the
  ride, as any. In a scene it keeps its owner's pose; outside one it stands.
- **Every cabin goes as fast.** The game runs a cabin without our V twice as
  fast (`m_emptyLiftSpeedMultiplier`): slowed by any player's V inside
  (`GetLiftSpeed`). A quest's speed or ride time, set on the host's alone, is
  told under the device class `TandemLiftPace` (status 1: ms a ride, 0: mm/s);
  a guest's own goes back at its leave.
- **Put somewhere by a quest** (its floor changed with no ride,
  `lifts::Jumped`): told as `TandemLiftJump` before the floor's own word, live
  only; each copy is put there, our V standing in it with it.
- **Its doors wait** for another V within 6.5 m of the cabin on its floor: 2 s
  for one that stands, 6 s for one that comes nearer (`lifts::Waits`), with a
  notice. On the game whose V presses the button, and on the host for a
  quest's ride; never for a ride that follows another game's. Left outside all
  the same, a guest calls the lift back, or gets the host's Join offered
  (`travel.md`, "A door the host's story shuts by us").
- **Told at once**: a lift that leaves or arrives is looked at on that tick,
  not at its turn among the devices (up to 1 s).

The log: `lifts: proxy N rode LIFT for S s, LOW to HIGH m over its floor` (a
V: `player N`); a wide range is a slide. Commands: `device lift` (its state),
`device lift put N | pace MMS | npc | spot HASH`. Scenarios: `pair-lift-npc`,
`pair-lift-quest`. Platforms that are no `LiftDevice` (`MovablePlatform`) are
not synced.

## Messages (appended; no protocol version change)

<!-- prettier-ignore -->
| Message | Direction | What |
| --- | --- | --- |
| `DeviceState` | host → guests | the session's word on a device: status, state bits, one value, the host's revision of it, who changed it last, and `how` (live: it just happened, play it; quiet: a record, set it). Kept for late joiners. About 30 bytes |
| `DeviceState` | guest → host (`kDeviceAsk`) | "this came into my world like this": the host answers with its own when they differ |
| `DeviceUse` | guest → host | "my V made it this" with the revision the guest had seen. One-shot |
| `DeviceDigest` | host → guests | count and hash of the record, with every `Digest` |
| `DeviceSet` | both | guest: send me the record again; host: here it comes, forget yours |
| `Breach` | any game → host → the others | a breach's outcome: the access point (or the NPC breached through the quickhack), the daemons and traps won, who breached; the host passes a granted one on (`kBreachApply`). One-shot ("Breach Protocol", below) |
| `BreachResult` | host → the breacher | granted, or refused: breached first by whom |
| `DeviceFire` | host → the guests linked with it | its turret turned to a target (said again every second), shot at it, or follows nobody. A shot at a V: Event channel (that V's game fires it for real); any other shot: State channel. At most 43 bytes |
| `DeviceFire` | guest → host | "my copy of that turret has locked my V", "…lost it" (kept by the host: a repeat tells nothing, a vanished guest is let go) |
| `TurretHands` | the controller's game → host → the linked | a turret in a player's hands: where it points, whether it fires (5 a second while held), let go. State channel, the let-go on the Event channel; at most 32 bytes ("A turret in a player's hands") |
| `TurretBusy` | host → the refused player | its claim on a turret another player holds is refused: who holds it. One-shot, at most once a second per claim ("A turret in a player's hands") |
| `Fracture` | any game → host → everyone (a piece new to the record) or the linked (another piece of a known one) | something broke: where, when (the host clock, protocol 44), and the placed entity's destruction component when it is one. About 42 bytes; the host holds each guest to 48 then 24 a second. The record's entries again to a late joiner and in a world resync |
| `DeviceHack` (protocol 28) | the hacker's game → host → every other player | a V's quickhack on a placed device that plays for a while: the device, the game's action it is (`DeviceHackKind`), its record and program, how long, when it began (host clock). One-shot, at most 56 bytes ("A device's quickhack, on every copy") |

Sending the _state the device should be in_, not the action that was
pressed, makes every message idempotent, makes a late joiner and a live
change the same code, and lets one function (`TandemDevices.Apply`) bring
any copy to any state with the actions quests use (`ForceOpen`,
`ForceLock`, `GoToFloor`, `ForceDetonate`, `ForceON`…): the door opens with
its animation and sound because the game opened it.

## How it runs

**Host.** Its game looks at the devices around its V (960 a second, 32 a
frame at most: all of 250 four times a second) and, at once, at any device whose state just handled
an action anywhere in the world (a wrap of
`ScriptableDeviceComponentPS.Notify`, which player actions, quickhacks and
quest nodes all end in). What changed is reported (`ReportDevice`), the
record counts a revision, everyone hears it live. A guest's question about a
device the record does not have is answered from the host's own state
(quiet: it was like that).

**Guest.** A local change that is not the host's doing is our V's (or our
game's own: a door closing itself): `UseDevice` says what the device is
here now. What the host says is applied to our copy, loaded or not; what
does not take (the game refused) is tried three times, then logged and left.
A use of a placed device while grouped is also a quest interaction
(`story.md`, "Quest interactions"): our V's change waits for the host's
verdict (`TandemDevices.Hold`, 4 s at most). Performed: the host's V did the
same action on its copy and its report (in our name, `PerformedFor`) is the
device's word; anything else: our change is asked of the host as above
(`Release`).

**Streaming.** The wraps of per-entity callbacks (`Device` and
`VehicleObject` `OnGameAttached`/`OnDetach`, the device state's `Notify`
and `ExplosiveDeviceControllerPS.SetExplodedState`, the loot's
`Entity/Attach`) run as the world streams in, on job threads during a load,
and touch no script state: they queue the entity id (and the state's class,
for a touched device) through `TandemStreaming.QueueStreamed`
(`StreamingNatives.reds`, a mutex-guarded vector per kind, 65536 at most,
overflow dropped and logged). `TandemSystem.OnTick` (session or not) drains
them into `TandemDevices.Drain` and `TandemTraffic.Drain`, `TandemLoot.Tick`
its own, in order; an entity gone by then is skipped (its detach follows).
Mutating the systems' arrays from the wraps themselves is the suspect of heap
corruption while a save loaded (access violation in
`DefaultAllocator::AllocateAligned`, 5 launches in 6, 2026-11-20).

**A partner's quickhack shows** on the device, in their colour, while the
two are linked: the bits a guest's request (host) or the host's live word
(guest) turned on go to the partner-quickhack board
([`comms.md`](comms.md), "A partner's quickhacks": `PartnerDevice`).

**A request at the host** (`Ledger::Judge`, `Endpoint::OnDeviceUse`):

- nobody else changed the device since the revision the guest saw, or the
  last change was the guest's own → the host's game applies it and reports
  what the device became a quarter of a second later (1.5 s for an
  explosion, which has a fuse). Everyone hears the change; when the device
  did not become what was asked (sealed, unpowered), the asker alone gets
  the record back, and its copy follows;
- someone else was first (a newer revision by another player, or another
  player's request already with the host's game) → void; the asker gets the
  device as it is. Counted (`Endpoint::DeviceStale`);
- the host's game has no state for that device (never been there) → the
  record takes the guest's word, and the host's copy is set when it first
  comes into the host's world.

## Consistency

- **Digest and resync.** With each `Digest` the host sends a `DeviceDigest`
  (count, FNV-1a of every record with its revision). A guest whose copy
  differs twice in a row asks (`DeviceSet`, at most once per cooldown); the
  host sends the whole record quietly; what it no longer names goes back to
  what the guest's own save had.
- **Idempotent.** A state that is already the record's is told to nobody
  and applied nowhere (host: `Ledger::Report`; guest: `Ledger::Accept`);
  the script compares with the device's real state before it does anything.
  `DeviceUse` is a one-shot (never duplicated by the fault layer).
- **Fencing.** A device request is fenced by the device's own **revision**,
  not by the world epoch: a door does not go away when the host fast
  travels, and a request made against an old state of the door is exactly
  what the revision catches. A _guest's_ rebuilt world (its fast travel)
  needs nothing either: its devices stream in again and each asks.
- **Late joiner.** Gets every record quietly at its join (with the world
  domain); its own devices follow as they come into its world, and those
  not loaded are set in their state objects at once. An explosive the
  record has exploded, standing whole in our world (a join, a resync), is
  given the wreck the engine gives one that streams in exploded
  (`ExplosiveDevice.TandemShowExploded`: what a whole one runs stopped,
  then its own `ToggleVisibility(false)`, §13.173), read back (its mesh
  off) or the fallback `device not matched`; no blast is played for a
  record (it would hurt our V).
- **A host's own save load** (inside the session, research §13.349):
  its new world is the record's truth. Every device of the record is
  asked of it as a guest's question (`devices::Anew`,
  `Endpoint::OurRecordsAnew`): what it answers is set quietly on every
  copy (`Ledger::Report` quiet: a barrel its save has blown up is a
  wreck, never a blast); `Timing::anewGrace` (3 s) after its first answer
  (its devices answer once its new world plays, past the loading screen;
  its V's state, sent behind it, starts only a 30 s backstop,
  `kAnewBackstopUs`: from that state the grace ran out behind a typical
  loading screen, pass 5), the devices it said nothing of (none in its new
  world) are forgotten and every guest gets the record again (`DeviceSet`: its copy
  of them back as its own save had it, as for a device the session never
  touched). Nothing is emptied before: a guest sees the old word until
  the new one replaces it. The plugin's device queues (`devices::Queue`)
  hand the game 512 words a tick (`kDevicePage`), so a record of thousands
  is answered over a few ticks, not past the answers' queue (2048: dropped
  until pass 5); what does not fit either queue is told (`device not
matched`). Its networks' breaches are forgotten with it
  (`Breaches::ForgetNetworks`; an NPC's stay: ids are never used again,
  and a guest's NPC still runs). A guest's load asks the whole record again
  (`AskResync` with `kDomainDevices`: `DeviceSet`; asked within half a
  cooldown of a digest's ask, it is owed and answered when that ends, as
  the other domains: dropped until 0.4.1, and its record, equal to the
  host's, asked for nothing again). Read offline, not
  run (`session-load-host`).
- **Turned.** A camera or turret is friendly to every V (`BitFriendly`,
  `TandemDevices.Turned`, rule `devices::Turned`) when a player holds it,
  or its state's `IsAttitudeChanged` is a player's: the game's
  `SetDeviceFriendly`/`SetDeviceNeutral` (Friendly Mode, a breach's
  daemon) set it, and so does a quest's `QuestForceAttitude` to any group
  (research §13.391). Told apart by our wraps of
  `SensorDeviceControllerPS`: its `OnQuestForceAttitude` marks the state's
  persistent `tandemQuestAttitude` (and `tandemQuestFriendly`: the group is
  the player's or friendly to it), its `OnSetDeviceAttitude` (a player's
  turn, ours from KeepFriendly too) clears it. A quest's force to a
  hostile or neutral group is no turn (until pass 5 its turrets took no V
  for a target, in every game). VM test `TestTurnedByAPlayerOrAQuest`.
- **An actor that vanishes.** A device is the world's, not a player's:
  what a vanished guest changed stays changed; its request still with the
  host's game is forgotten (the device is whatever the host's game made
  it, and everyone has heard that). A vanished host: each guest's session
  ends and its world is put back (below). `tests/devices_test.cpp` kills a
  guest with a request in flight, and the host.
- **Bounds.** 4096 records. A device a guest asks about (it streamed in)
  is recorded only when the host's game has it otherwise than the guest's
  copy (`Endpoint::ReportDevice`, `m_deviceAsks`): every device a guest
  streamed in was recorded, the record full within the first hour of a
  drive (pass 5, 2026-12-15). Those answered the same are kept aside
  (`m_deviceSame`, 4096) and asked of the host's new world at its own save
  load with the record's (`OurRecordsAnew`): one it has otherwise is then
  recorded and told (until pass 6 a guest's copy kept the old world's
  state). A question the host's game never answers is forgotten after
  30 s (`devices::kAskForgetUs`) or with its guest. Device words the
  plugin's queues drop on a guest ask the host's record again
  (`AskResync`, every 10 s at most). A camera's or turret's own attitude
  (changed, by a quest, to a friendly group; its group) is put back with
  its state at a guest's leave. Full, a new device (the host's report, a
  guest's request) is each game's own, told (`device not recorded`). The
  record of broken pieces (2048) forgets its oldest when full, as the
  props' record (`prop not recorded`). Queues are bounded on both sides of
  the plugin.

## Breach Protocol

Three ways in, one outcome: jacking into an access point with the personal
link, the Breach Protocol quickhack on a device or an NPC, and a mod that
skips the minigame (AccessPointSkip wraps `Device.PerformDive` and fakes a
succeeded `AccessPointMiniGameStatus` with the programs). Engine facts:
[`../research/engine/combat.md`](../research/engine/combat.md) §13.60.

- **The minigame is the breacher's**, as in single player: its screen and
  timer (the world does not slow: `time.md`), and its rewards, rolled on
  its game for its V (the datamine's eddies, crafting components, shards,
  the material trap). The others see its puppet busy in a minigame
  (`activities.md`). Nothing is sent before it ends: a breacher that
  vanishes mid-breach leaves the network as it was.
- **The host's grant decides the payout.** The game's own handling of a won
  outcome (the network breached on the breacher's copy, its daemons there,
  the rewards) is held until the host answers, a ping later
  (`TandemBreach.Queue`, `Settle`; core `devices::BreachHolds`, one hold
  per minigame, each network it reached a target), settled once each is
  answered. Granted for all of them: the game handles the win. Refused for
  any (2026-12-20; before, granted for one paid the whole: vanilla offers
  no breach of a device one of whose networks is breached,
  `NetworkBreachedPrereq`, `ScriptableDeviceComponentPS.IsBreached`, so
  such a minigame pays nothing; the networks granted are breached all the
  same, their daemons run): it handles the win without its payout (`TandemBreach.Unpaid`: the datamine's programs off
  the minigame blackboard, no traps; `HackingMinigameState.Succeeded`), the
  breacher reads "NAME breached this network first", and its copy of the
  access point is the host's word. What a quest reads of a won minigame
  holds, as in solo, where a jack-in after the Breach Protocol quickhack on
  the same network wins: the device's `WasHackingMinigameSucceeded`, its
  backdoor objective, a quest's daemon (`minigame_v2.FindAnna` sets
  `Kab08Minigame_program_uploaded`, `NetworkLootQ003` gives The Pickup's
  program: `AccessPointControllerPS.RefreshSlaves`). Until 2026-12-13 a
  refusal was handled as `Unknown` (the dive ends, nothing else): a quest's
  jack-in into a network anyone had breached never succeeded, at any try
  (offline review; not run in game). No
  answer in 3 s (`kBreachHoldUs`), or the session over: as won. A lost
  minigame is never held. The host's own breach is held the same way (its
  answer comes at once). On the host a granted breach of another player
  also succeeds the HUD's "NETWORK: hack the backdoor" objective its V was
  shown at the access point or a device of that network (only an active
  one: `TandemBreach.BackdoorDone`); before 2026-12-14 it stayed active
  for good, saved, the jack-in gone (offline review; not run).
- **Its outcome is caught, not its screen**: every breach ends with an
  `AccessPointMiniGameStatus` to what was breached, the won daemons on the
  `HackingMinigame` blackboard. `Breach.reds` wraps
  `Device.OnAccessPointMiniGameStatus` (access points, devices through the
  quickhack) and `ScriptedPuppet.OnAccessPointMiniGameStatus` (NPCs) and
  sends `Breach` before the game handles it: a mod that fakes the
  outcome needs nothing of its own.
- **The host decides** (`Endpoint::OnBreach`, `devices::Breaches`): the
  first breach of a network stands, any later one (anyone's, the host's V
  included, the same breacher again) is refused with who was first, as is
  one of a network the host's world had breached already; the same for an
  NPC through the quickhack. A granted network's access point becomes
  breached and open in the record, by the breacher (`DeviceState`: every
  game's copy, late joiners and the device digest included); each copy
  gets `BreachAccessPointEvent` and the minigame marked won
  (`TandemSetMinigameWon`), so **the game itself offers no second
  jack-in** and the quickhack's `IsBreached` prereqs lock. A refused
  breacher sees "NAME breached this network first" and is paid nothing
  (above).
- **The owner of what it affects runs the daemons**, the game's own way,
  with the breacher's puppet as the player: the host on the network's
  devices (each child's own minigame action, as
  `ProcessMinigameNetworkActions` picks it: cameras and turrets shut down,
  friendly, malfunctioning; `SetExposeQuickHacks` on each; the awareness
  trap) and on its NPCs of it (the daemons each one's character record
  lists, as `ScriptedPuppetPS.OnSetExposeQuickHacks` runs them; the squad
  trap); every other game on the NPCs of that network it runs; the owner of
  an NPC breached through the quickhack on that NPC, and its network when
  it is on one (the breacher's proxy has no device link to find it): the
  host's game says that network for the breacher when it runs the NPC; a
  guest that runs it names the network with the NPC (`Breach` with both,
  2026-12-20, not run in game), and the host breaches it in the breacher's
  name, answering nobody (`Endpoint::OnBreach`: the NPC's runner, the NPC
  breached by another player; anyone else's such word is its own breach). A lost minigame (`kBreachFailed`) breaches nothing: the
  owners alert the NPCs. Loot programs never run anywhere but on the
  breacher's game.
- **Results come back the usual ways**: devices through their state (a
  camera off, a turret friendly, every device's exposed bit), NPCs'
  daemon effects (`MinigameAction.ICEBrokenMinigame*`,
  `VulnerabilityMinigame`, the squad buff) through `NpcStatus`
  (`Hacks.reds`), so every proxy looks weakened and a linked partner sees
  them as partner effects (`comms.md`); a proxy never forwards a daemon
  effect of its own (`Combat.reds`).
- **An access point is opened by its breach only**: `SetExposeQuickHacks`
  on one runs `RefreshSlaves` (the local blackboard's last daemons and the
  money), so `TandemDevices.Apply` never sends it there.

## A camera or turret turned

"An allied hacked camera (or turret) is no enemy any more", in every game,
whoever turned it. Built 2026-11-21, **not yet run in game**. Code:
`Devices.reds` (`KeepFriendly`, `Unbefriend`, `SensorDevice.TandemKeepFriendly`,
`TandemUnbefriend`, the `SetAsIntrestingTarget` wrap), `Turrets.reds`.

- **Vanilla's friendly** (2.50 scripts): Friendly Mode on a camera is
  `ForceIgnoreTargets`, on a turret `SetDeviceAttitude`; both end in
  `SensorDevice.OnSetDeviceAttitude` → `SetDeviceFriendly`, on the entity:
  its attitude agent friendly to the **local** player and in the local
  player's group, its senses off the local player
  (`SetDetectionOverwrite`), `KeepHostilityTowardsPlayerHostiles`, the
  friendly sense preset (a turret), green lights. The state only carries
  `m_isAttitudeChanged`. A turned device's sightings are judged by its own
  attitude (`SetAsIntrestingTarget`), so the security system never hears of
  a V it is friendly to; nothing in vanilla calms a security system already
  alerted when a camera is turned (`SendReprimandInstructionToSecuritySystem`
  only ends a reprimand), so neither do we.
- **What was missing**: a copy's `friendly` was the state's flag alone when
  the device was not streamed in (its entity came hostile to that game's V,
  which its camera then called an intruder, and its alarm went to every
  game), friendly to the local V only (the puppets, in groups of their own,
  stayed targets), and "not friendly" was a `SetDeviceAttitude` hostile,
  which vanilla does not undo (the flag stayed set).
- **Now, in every game** (`friendly` = the state's flag, or the device in a
  player's hands: the takeover turns it for the others too): the word's
  arrival runs the game's own `SetDeviceAttitude` friendly on the entity;
  every look at it (960 devices a second) keeps it so: hostile to our V again
  (streamed in again, a state set while away) → the same action, at most
  every 2 s; each puppet it is hostile to gets its attitude to our V and is
  dropped from its senses; a puppet it followed is lost. A V never becomes
  its target while it is turned (`SetAsIntrestingTarget`, a read-only wrap:
  the moment between a stream-in and the next look). A Friendly Mode that
  ran out (vanilla leaves it neutral) is left so.
- **Cleared** (the session's word, our own save put back): the state's flag
  off, its group back (its security system's, as the game puts it back when
  that system is enabled again, else the one it had before), that group's
  attitude to our V and each puppet, its senses, sense preset, aim assist
  and lights as before.
- **Turrets**: the host's turret takes no puppet while turned or in another
  player's hands (`TandemEngage`); a guest's turned copy says nothing of our
  V (`Locked`).
- Logs: `devices: E C turned for every V here: …`, `… back to its own
attitude for every V here`. Queries `device KIND attitude|puppet|target|
alarm` (testing.md). Scenarios `devices-camera-friendly` (the mock guest
  turns an enemy's camera, then back: friendly to V and the puppet, nothing
  followed, no new alarm) and `turret-friendly` (and its copy's `Seen`:
  the host's turret takes no puppet).

## A device's quickhack, on every copy

"Hacked devices (a distraction and the rest) show on both players, and pull
the NPCs of whichever game runs them." Built 2026-11-29, **not run in
game**. Engine facts: [`../research/engine/devices.md`](../research/engine/devices.md)
§13.180. Code: core `devices::Hacks`, `HackLeft`, `ReplayOf`, `SeenFlags`,
`Marked`; `Endpoint::SendDeviceHack`, `OnDeviceHack`; `Devices.reds`.

- **What it is in vanilla** (2.50): a device quickhack is an action on the
  device's state (`QuickHackDistraction`, `GlitchScreen`, `OverloadDevice`,
  `ActivateDevice`, `QuickHackAoeDamage`, `QuickHackHighPitchNoise`): its
  state starts it (glitching, overloaded) and ends it itself after its
  length (a delayed copy of the action, completed); the entity plays its
  look (`StartGlitching`: a screen's distortion, a light's flicker, a
  machine's animation and sound, steam, a fuse box's EMP and smoke) and,
  once performed, its area effect: a `Distract` stimulus from the device,
  its instigator the action's executor (the hacker), which the NPCs in its
  range react to (they come and look; a subliminal message's program goes
  on who looks). The RAM cost, the XP and the trace are the hacker's
  quickhack pipeline's, before the action.
- **Before**: only its state travelled (the glitching bit): a copy played
  `QuestStartGlitch` (the look, no stimulus); the host played a guest's
  distraction with its own length and no hacker. With regions the NPCs
  near the device may be the guest's game's: nothing pulled them.
- **Now**: the hacker's game runs its quickhack as in solo (cost, XP,
  heat, its own NPCs). Its `DeviceHack` goes to every other game, which
  plays the **same action on its own copy**, the hacker's puppet as its
  executor, for what is left of it on the host clock (`HackLeft`: at
  least 0.25 s; one at once within 3 s): the look and sound, the ending
  at the same moment as the hacker's (the copy's own timer), and the
  stimulus for the NPCs that game runs. A proxy takes no stimulus of its
  own game (`npcs.md`), so each NPC hears it once, on its owner's game, and
  every copy shows it walking over; NPCs of both games in range: both.
  The crime and kills of what it sets off are the puppet's player's (as
  for an explosive). Damage a copy's effect deals hurts that game's own V
  and the NPCs it runs; no game forwards a device's hit on a proxy.
- **Once**: the host drops a second hack of a device another player's
  holds (`devices::Hacks`, counted: `DeviceHacks().Doubled()`); a copy
  that plays a hack still plays no other (`ReplayOf`).
- **Its end**: every copy ends it with the hack's length on the host
  clock (its own timer), so all end together. That end is not a change of
  its V's (`SeenFlags`: for up to 30 s, while the session's word still
  glitches, the copy counts as glitching): no game asks the host to end
  its glitch, and no copy glitches again while another game's NPCs keep
  theirs glitching (vanilla holds it while they investigate,
  `IsInvestigated`: that game's own). The word that it is over ends it.
  What a guest tells of its copy after its own hack ended carries no
  glitch (`devices::ToldFlags`): the game sets the hacked bit as a glitch
  ends, and "hacked+glitching" told made the host's copy glitch again on
  request, both copies held glitching and marked for good
  (pair-device-glitch, pair-device-steam, 2026-12-05).
- **State**: what the device is afterwards (on, off, disabled, hacked,
  glitching) is still `DeviceState`'s, which a late joiner and a device
  that streams in get: a copy that comes into a world glitching gets the
  glitch's look again (`QuestStartGlitch`: no resolve of the engine's
  does), a late joiner's the same from the record. A player's quickhack
  on a device is a copy's own glitch request no more: the host's copy of
  a guest's distraction plays its `DeviceHack`, not one of its own length.
  A guest that asked the host for what its copy became waits 2 s for the
  answer before putting its copy back to the session's word, and never
  puts back what its own V's hack does while it plays (2 s past its end):
  its own screen glitch and trap were undone at its next look, before the
  host's answer came (pair-device-glitch, pair-device-steam, b32).
- **The game side** (`Devices.reds`): the state's `Notify` wrap (any
  thread) queues our V's start of one of those actions
  (`TandemDevices.QueueHack`: core `devices::TellsHack`; its executor our
  V); the tick tells it (`SendHack`; its end is not another, core
  `devices::OurHackEnds`: an overload's completion, the same action at no
  length, and a distraction's, back at its full length as it runs out,
  which the partner played anew and never unmarked,
  pair-device-distract-streamed 2026-12-21) and plays the others'
  (`PlayHack`: `HackAction` builds the action the device's own
  `GetQuickHackActions` makes, `SetExecutor` the hacker's puppet,
  `ExecutePSAction`). What a replay does to the copy is the hacker's:
  the host says it in the hacker's name (`ReplayBy`), a guest asks
  nothing of it. An overload's kill of the NPC in its device's workspot
  is the owner's game's (`Device.KillNPCWorkspotUser` wrapped: a proxy is
  not killed there; its owner's replay kills the NPC).
- **Who comes to look**: vanilla's NPCs walk to a distraction only if
  the device lists them as willing investigators, a list its quickhack
  wheel's hover fills (research §13.205): the action's area effect lists
  each NPC within its stimulus range (12 m for a vending machine). A
  replay, and our test command's hack, has no hover: it lists the living
  NPCs that game runs within that range of the device itself, no proxy,
  squad mates too, as the hover does: the squad's ticket picks the walker
  (`ListInvestigators`; the list cleared first, no highlight; listing only
  a squad's nearest, 2026-12-21, kept the one whose path failed and dropped
  the one that walked) and runs the
  action (`RunHack`, `RunPrimed`: 0.3 s later, core
  `devices::PrimeSeconds`: a distraction, a screen's glitch, a radio's
  noise). The wheel's hover sent as an event listed nobody, 4 NPCs 8 m off
  on both games (2026-12-05). The line `devices: E CLASS lists N willing
investigator(s), M of our game's (its stimulus reaches R m, K NPC(s)
within it)` says who will come; a proxy listed comes on its owner's game,
  where that game's copy lists it. The scenarios' crowds stand 8 m off
  (at 12.04 m they were out of range: b30, b32, 64e5d19e), where they can
  walk to the device's investigation spot (`device crowd`, `CrowdSpots`:
  a guest's crowd in V's apartment, behind the landing's wall, only
  turned) and not past a lift door (a passenger stepping out holds the
  lane and the walk ends at once: research §13.205). 8 s after the
  action ran (`LookersReport`), `devices: E CLASS 8 s on: T of our N
investigator(s) on it, the nearest D m off; investigated B, a free
investigation spot F (of S)` says who took it up (reaction
  `DeviceInvestigate`), and the debug log each one's reaction, high-level
  state, distance and walk to the investigation spot (its navmesh path's
  length, -1 for none), also 3 s after it (`LookersEarly`, while the
  squad's ticket is decided), with each member of its squad as that
  ticket's choice reads it (ours, proxy or puppet; its `StimTarget` and
  distance to it; its reaction; the `Investigate` order). A remote V's
  puppet is listed by neither (`ListInvestigators`). Vanilla sends the
  squad member nearest its stim target (`Tickets.Investigate`); the engine
  keeps proxies and puppets in our squads (`TandemSquads.LeaveCombat` does
  not hold: 2 to 6 proxies a squad, 2026-12-06), so that choice ignores a
  body our game does not run (`AITicketCondition.CheckDistanceRelationToTarget`
  wrapped, `TandemPresence.IsPuppet`; `Proxies.reds`). A puppet stays in
  the squad the engine puts it in: out of it, no NPC of ours saw it
  (research §13.205). The debug log follows a distraction's stimulus:
  the action performed with it and its matching area effect
  (`Device.OnPerformedAction`), the broadcast (`TriggerArreaEffectDistraction`:
  type, reach, from which object, its broadcaster, its investigation
  points), and each NPC's gates (`devices: npc N hears a Distract from …`,
  `… takes|drops a Distract …`: listed or not, its reaction then;
  `Stealth.reds`). The scenarios use H10's landing machine (`h10`) and
  require an investigation point (`query … device E spots`: `W
workspot(s), N point(s)`): a street machine with none gave no NPC a
  reaction (2026-12-21).
- **One glitch**: a copy told to glitch (a guest's request on the host,
  the host's word on a guest) while it plays another player's lure leaves
  the glitch to that hack's action (core `devices::GlitchIsTheHacks`; the
  hacks are taken before the words each tick): before, `QuestStartGlitch`
  played the look 0.3 s before the action (a vending machine's junk
  dropped twice), and on the host the guest's distraction called its 2
  NPCs (both voiced their investigation) and neither walked, where the
  host's own, with no quest glitch, sent one over (pair-device-distract,
  pair-device-distract-guest, 2026-12-05; research §13.205).
- **Lesser paths** (`degradations.md`): `device hack not played` (no
  action of that kind here: the state follows, no look, no stimulus),
  `device hack unattributed` (no puppet of the hacker here: played from
  nobody, its crime nobody's).
- **Marked**: on every other game, "Hacked by NAME" while the hack its
  copy plays holds (at least 5 s, `kHackMarkLeastS`: a trap set off at
  once) or the device glitches after a hack that lures (`devices::Lures`:
  a distraction, a screen's glitch, a noise; a trap set off stays
  glitching, spent) ("A partner's hack, marked").
- **Who pays**: the hacker's game alone (its quickhack's upload). A
  replay goes through no upload: no RAM, no XP, no trace on the others.
- Tests: `tests/devices_test.cpp` ("device hacks: …", "a device's
  quickhack plays on every other game, once, in its hacker's name"),
  `tests/protocol_test.cpp`, `tests/referee_test.cpp`
  (`authority.device-held`), `tests/scripts/Devices.reds` (our hack told
  once, an overload's end not again, another's not played out of our
  world, the action classes by kind); the mock player's
  `--device-hack ENTITY:CLASS:KIND[:S][@SECONDS]` and its `device hack:`
  log line. In game: `tools/game.sh cmd device hack
distract|glitch|overload|activate|blast|noise [KIND|ENTITY [S]]` (our V's
  quickhack as the device's own plays it, with no upload; S: seconds, else
  its own length),
  `device crowd N KIND|ENTITY [M [RECORD]]` (gangers M m from it, facing
  it, on our V's side or turned 30° at a time to the nearest side whence
  they walk to it, the walk at most 1.3 times the straight line and 1 m), queries `device KIND|ENTITY where` (its place), `hack` (the hack
  our copy plays: player, time left), `ride` (a lift: `at floor N`,
  `moving to N`); the scenario helpers `npcs_near` (a crowd's count and
  mean distance), `npc_spots` (each NPC by its session id), `npc_came`,
  `npc_gap` and `lure_investigators` (each game's own investigator 3 m
  nearer within 20 s, its copy on the other game within 1.5 m: vanilla
  sends one NPC per investigation spot, a crowd's mean hides it).
  Scenarios (none run yet), in order: `pair-device-distract` (ours, NPCs
  of both games), `pair-device-distract-guest` (the partner's),
  `pair-device-distract-streamed` (the partner comes back while it
  glitches), `pair-device-glitch` (a TV), `pair-device-shortcircuit` (a
  generator), `pair-device-steam` (an activated trap).
- **Known limits**: which placed devices are the game's steam pipes and
  water heaters is not read (no archive search found them by name): any
  device's distraction, overload or activation is covered, whatever its
  class. A copy's own investigation hold (its NPCs still looking) is that
  game's: the other copies end with the hack's length. The duration bar
  vanilla shows on a hacked device shows on every copy. An overload's EMP
  on a copy also reaches the proxies there (a status effect, not a hit).

"Visual feedback on the minimap and live for a device hacked by an ally."
Built 2026-11-21, **not yet run in game**. Code: `Devices.reds`
(`UpdateMarks`), `Comms.reds` (`MarkerOn`).

- **What** (core `devices::Marked`): any device in our world another
  player's hack holds, while its copy here plays that hack (at least
  5 s: a distraction, an overload, a trap set off; "A device's quickhack,
  on every copy") or glitches; and an enemy's device (on a security
  system that is not our V's friend, or a camera or turret whose own side
  is hostile to our V) that another player's doing holds turned
  (`friendly`: Friendly Mode, a takeover) or off with `hacked` (a
  shutdown). Our own hacks show nothing.
- **How**: a mappin drawn as our pings are (world, minimap, map: the `Use`
  icon in the hacker's colour, `TandemMarkers.ColorOf`), on the device,
  labelled "Hacked by NAME" (`Devices-HackedBy`), registered once per hack
  (looked at twice a second, `UpdateMarks`) while it holds and the `markers` setting is on; gone when it ends, the
  device leaves our world or the session ends. Who: the player the
  session's word names (guest: the host's `DeviceState`; host: the guest's
  request). The vanilla friendly look (green cone and lights) is the
  device's own (above). Logs `devices: E C marked: hacked by player N`,
  `… unmarked (player N's hack)`; query `device KIND mark`.
- **Vehicles** (2026-11-21, not yet run in game): a quickhack on a shared
  vehicle no V drives (a traffic, parked or placed car, `traffic.md`:
  brakes, accelerate, explode) is `TrafficHack`, to the host and from it to
  every other player; the vehicle's owner applies it to the real one
  (`ActivateNetrunnerQuickhack`, `EnableHighPriorityPanicDriving` for
  acceleration: the game's own effects of the hack; the hacker's game when
  it owns the vehicle, as in solo), and every game but the hacker's marks
  it "Hacked by NAME" (the `car` icon) for the hack's length, 6 s for an
  explosion (`Hacks.reds`: `HackSharedCar`, `TrafficHacked`, `MarkCar`;
  query `car marks`; scenario `traffic-hack`, the mock's `--hack-traffic
S`). A car another V drives stays `VehicleHack`'s, unmarked (an ally's).

## A device's fire

"The others see the host's turret firing at what it actually targets, and
their own copy does not fire at their own V on its own." Built 2026-11-20,
not run in game; engine facts §13.90. Code: `scripts/tandem/Turrets.reds`
(`TandemTurrets`), the `AIWeapon.Fire` wrap in `NpcAnims.reds`,
`Endpoint::SendDeviceFire`, `OnGuestFire`; the rules in
`devices::TurretSpeaker`, `RouteFire`, `HearsFire`.

- **Which devices**: placed security turrets (`SecurityTurret`) on their
  own. Not one a player controls (its shots are that player's), not the
  police's (`IsPartOfPrevention`: `police.md`), not a spawned one. A
  camera fires nothing; the sniper nest fires as its player.
- **Host**: every shot of its turret (`AIWeapon.Fire`, queued) goes to the
  guests linked with the host, with its target named the session's way (a
  player, a shared NPC, a placed entity, else the place); so does each
  target it turns to (`OnCurrentTargetAppears`), again every second while
  it follows one, then "follows nobody".
- **Guest, linked with the host**: its copy never starts firing
  (`SecurityTurret.ShootStart` held; a stray `AIWeapon.Fire` of it
  dropped). It turns where the host's turret turns (a look-at on the
  target's body here, held 1.5 s against its own look-ats) and fires each
  of the host's shots from its own weapon:
  - at another V, an NPC or a place: a drawn bullet
    (`TandemPresenceSync.Bullet`: the weapon's tracer, impact and sounds;
    its hits are nobody's);
  - at our own V: our copy's real shot (`AIWeapon.Fire` at our V, the
    game's own aim and miss rules): **our game decides the hit**, as it
    did when the copy fired on its own, and as for an NPC's shot
    (`NpcShotAt`). A shot older than 1.5 s on the host clock is not fired.
- **Sensing stays per game** (the engine's sensing knows the local player
  only: the principle above). A guest's copy that locks its V (its
  `ShootStart`) says `Seen`; the host's turret then takes that guest's
  puppet as a target the way a quest forces one (`TandemEngage`: hostile to
  it, `RecognizeTarget(puppet, true)`) and locks it at once (`TandemTake`:
  sensor state `TARGETLOCK`, `ShootStart`; not the game's `OnTargetLocked`,
  which sets the host's security system to combat), unless it is off,
  turned friendly or in a player's hands; `Lost` lets it go. The game's own
  lock never comes for a puppet: §13.90. The host's hits on the puppet
  are not forwarded (`ForwardsToPlayer`).
- **Its look** (guest, linked with the host): the copy's laser mesh and
  scan light show the host's turret, not the copy's own senses: laser on
  and red at each aim (and at a shot when the last aim's hold lapsed),
  laser off and yellow at "follows nobody" (green instead to a V it is
  friendly to, the game's own choice). Held 1.5 s against the copy's own
  changes (`DetermineLightScanRefs` wrapped; the laser is set again with
  each aim, said every second).
- **A guest apart from the host speaks for its area** (v56): the game
  that speaks for a player's turrets (`devices::TurretSpeaker`) is the
  host's for the host and every player linked with it; for a player apart,
  its area's owner (`regions::AreaOwner`: the lowest id of the group, the
  host in none). That game's turrets do what the host's do above (Idle,
  Aim, Shot, `player` its own); the host relays them to the players who
  see it (`Sees`), a shot's time no later than its clock, and a guest
  hears only its speaker's (`HearsFire`). A copy's `Seen` goes to the
  player's speaker (the host's own game, or passed on: `RouteFire`), its
  `Lost` where that `Seen` went, unless that game speaks no more (it let
  its turrets go when it stopped: `Turrets.reds`, `Release`); a game that
  leaves takes its `Seen` with it, and the turrets that had its V hear it
  lost. The referee holds a speaker's fire to a player apart from the
  host (after a link, 2 s of grace and twice a reliable message's lag,
  `reliableLagUs`; a player just welcomed counts as linked then:
  `authority.turret-speaker`, `authority.host-only`). Scenario
  `turret-speaker` (our game and a second mock guest beside it, the mock
  host 400 m off).
- **A turret nobody speaks of** (not in the speaker's world): after 1.5 s
  without a word of it, the guest's copy fires on its own, as before; the
  speaker speaking of it again takes it back.
- **Consistency**: aim is state, said again every second (a late joiner
  hears it within one); a shot is a one-shot; `Seen` is kept per guest (16
  turrets at most) and dropped with the guest (`ForgetDevicesSeeing`); the
  session's end gives every copy back to its game.
- **Its hits on another game's NPC**: the game that fires (the host, or
  a guest's copy firing alone) reports each to the NPC's owner as a
  device's strike, its entity the turret's (`combat.md`, "Hits between
  NPCs"); its copies' drawn bullets hit nobody. A blast or a trap is
  played on every copy and never reported.
- Tests: `tests/devices_test.cpp` ("a device's fire: …"),
  `tests/referee_test.cpp`, `tests/peer_devices.sh`; the mock player's
  `--turret-seen ENTITY[@S]` (guest) and `--turret-shots N` (host: a burst
  at whoever a copy has); in game `tools/game.sh cmd turret`, `turret aim`,
  `turret shot`, `turret engage`, `turret provoke` (the copy takes our
  own V); scenarios `turret-host`, `turret-guest`. Both need a turret we
  follow (`device near sentry`: a turret that is not the police's); the
  nearest at arasaka-park and drake-ave is the police's (2026-11-21), no
  fixture with a sentry is known yet (`fixture check` lists the nearest).

## A turret in a player's hands

"A turret a player controls (the takeover quickhack, a device's control)
shows its aim and shots on the others' copies; damage as today." Built
2026-11-21, not run in game; engine facts §13.90. Code: `Turrets.reds`
(`PollOurHands`, `OnHands`, `UpdateHands`), `Endpoint::SendTurretHands`.

- **The controller's game** (host or guest): the turret the takeover
  system holds (`TakeOverControlSystem.GetControlledObject`, a placed
  `SecurityTurret`, the police's too: in a player's hands it is that
  player's) is said 5 times a second
  (`TurretHands`): where it points (what is under the crosshair: the
  targeting system's look-at object, a puppet or an NPC at its chest, or
  the first static surface along the active camera within 200 m, else
  200 m out; 40 m out until 2026-12-20, `HeldAimPoint`) and whether it fires (its anim feature's
  `Shoot`); once more when V lets go, reliably (the Event channel: it
  frees the turret for whoever waits). Its shots stay its own: what they
  hit is decided there, as for V's weapon (hits on proxies and puppets go
  the usual ways, `combat.md`).
- **Every other game linked with it**: its copy turns there (`TandemAim`
  on the place, held 1 s), fires nothing of its own (`ShootStart` and a
  stray `AIWeapon.Fire` of it dropped while held), looks as the game's
  takeover makes the held one (no vision cone, scan effect nor detection
  sound, `TandemHeldLook`; its own again when let go), and while the
  controller fires draws its fire at its weapon's own rate (its `CycleTime`
  stat; 0.12 s when it has none) from its own weapon
  (`TandemPresenceSync.Bullet`, the weapon's effects, the barrels spinning):
  nobody is hurt by it. The host's `DeviceFire` words are not said for, and
  not applied to, a copy in a player's hands, nor to the turret in our own.
- **Let go**, or silent for 1 s (the controller vanished, unlinked): the
  copy is its game's again.
- **One player's hands at a time**, first come, the host's to decide
  (`devices::TurretHolds`, `Endpoint::HoldTurret`; built 2026-11-21, not
  yet run in game). The first `TurretHands` claim on a turret nobody holds
  makes its sender the holder until its let-go, 3 s of silence
  (`devices::kTurretClaimUs`) or its leaving. The silence outlasts a copy's
  1 s: the holder's words go on the State channel, and 1.1 s of them lost
  on a lossy link gave the turret to another player while the holder still
  held it, both at the turret 1.5 s (sim-fuzz, seed 6019, 2026-12-23); a
  holder gone without a word (its game stopped) keeps the turret 3 s. Another player's claim meanwhile (the takeover quickhack, a
  control panel, the host's own V) is not passed on: its game hears
  `TurretBusy` (the host's game from its endpoint, at once), at most once a
  second while it claims; its let-go is dropped too (it would free the
  holder's copies). That game lets its V go at once, the game's own way
  out of a device's control (`TakeOverControlSystem.ReleaseControl`, as a
  quest ends one; `Turrets.reds`, `Refused`), shows "NAME is controlling
  this turret" (`Turrets-Busy`) and says nothing more of it; taken again
  within 3 s, it is let go again unsaid, later a claim asks again. The
  referee holds both sides: a refusal of a turret we never claimed
  (`reply.unasked`), a guest refused again and again, past a reliable
  message's lag, without letting go (`authority.turret-taken`).
- **Cameras** (2026-11-28, not run in game; [`remote-views.md`](remote-views.md)):
  a security camera in a player's hands (its takeover, a chain of them)
  turns on the others' copies as a turret does: where it points goes as
  `TurretHands` (never firing), every copy turns there (`TandemAim`, a
  sensor device's look-at), one player's hands at a time; the second is
  let go with "NAME is looking through this camera" (`Turrets-BusyCamera`).
  Its `friendly` bit travels as before (the others' copies see no V while
  it is held: "A camera or turret turned"). A sniper nest is held the same
  way, its fire drawn from its copy's weapon; a spawned sensor device by
  its place (`kHandsByPlace`, remote-views.md).
- Tests: `tests/devices_test.cpp` ("a turret in a player's hands", "a
  turret's holds", "… is that player's alone"), `tests/protocol_test.cpp`,
  `tests/referee_test.cpp`; the mock player's
  `--turret-hands E[:X,Y,Z][@S]` and `--turret-hands-for D` (held D
  seconds); in game `tools/game.sh cmd turret take` (V takes the nearest
  turret, as its control panel gives it); scenarios `turret-hands`,
  `turret-hands-busy` (the mock guest holds the turret, V's takeover is
  refused and let go, the guest's hold goes on). Run 2026-11-21 at
  arasaka-park: its turret is the police's, `OurHands` left those out, so
  V's takeover was never said, never refused, and the guest's hold lapsed
  while V held it; fixed, not yet run again.

## Glass and breakable scenery

Built 2026-11-20, not run in game; engine facts §13.90 of the research
file. Code: `scripts/tandem/Objects.reds` (`TandemObjectSync`),
`plugin/src/objects_natives.cpp`, core `devices::Fractures`.

- **No owner, no state**: destruction only goes one way, so a break is a
  fact any game may state and every game applies at most once. The host
  relays, stamps and rate-limits; it decides nothing.
- **What is told.** A destruction component of a placed entity that breaks
  (the engine's `PhysicalDestructionEvent` to its entity: the entity's
  static id and the component's name, the same in every game), or a piece
  of the world's own geometry, which has no name: the place the
  destructible spots system gives (`OnNotifyAboutFracture`). Whatever broke
  it: a bullet, a blast, a blade, a car.
- **How the others break it**, hurting nobody: the named component's own
  `TriggerDestruction` when it is not fractured yet (`TandemObjectSync.Trigger`:
  its `fractureFieldMask` opened to `FF_TriggerDestructionEvent` first, or
  the engine ignores the call on every part of the world, §13.90); else a physics impulse
  of 1 m at the place (`physicalImpulseSphere`, the one a grenade pushes
  debris with: no attack, no hit).
- **Echoes.** Replaying a break makes our game see one: a named part is
  told once per session whoever broke it, unless our world showed it whole
  again right before (a world node's instance the engine mended: `props.md`,
  "World nodes"); a nameless piece is not told
  within 1.5 m and 2 s of a replay, nor again within 0.75 m and 1.5 s of
  one of ours (a pane goes in several pieces). A game says 24 then 12 a
  second at most.
- **Who hears**: a piece new to the session's record, every player, its
  teller too (for its record; its game is not told again); another piece of
  a known one (a pane going in several), the players linked with the
  sender (150 m: the place is in their world).
- **The record, for who was not there** (`devices::FractureRecord`, on the
  host and on every guest as the host sent it): one entry per piece, a named
  part by entity and component, a nameless one by the metre cell it broke
  in; 2048 at most, then the oldest is forgotten on every game alike
  (`Forgotten`, the `prop not recorded` fallback), so a guest's record never
  holds one the host's lacks. A guest's breaks past 24 a second (burst 48)
  are not relayed (`FracturesDropped`, the `break not relayed` fallback);
  more pieces of a known break not for the host's world are counted
  (`FracturesUnshown`, a debug line).
  Each keeps when it broke (`timeUs`, stamped by its teller's endpoint, no
  later than the host's clock): a replay of it later is of the session's
  past, its pieces not followed anew (`devices::FreshBreak`, props.md).
  A late joiner gets it whole at its join (world domain); it is in the world
  digest (count and an order-free sum), and a world resync sends it again.
  The session's only: it ends with the session. It comes with the welcome,
  before the scripts see the new session: their reset at a session's start
  forgets what broke here but keeps the queue of what the others said (the
  net thread empties it between sessions, `Runtime::ResetSession`).
- **A break not in our world yet** (more than 120 m from our V, or a named
  part whose entity is not streamed in within 60 m) waits in
  `TandemObjectSync` (512 at most, the oldest dropped) and is tried again
  every second: it breaks when our V comes, through the same replay
  (`TandemObjects.Replaying` notes it first, so its echo is not told).
  Past 120 m, a named part whose entity is in our world, or a world node's
  instance streamed in, breaks at once, and waits again until our game
  shows it fractured (its trigger tried once a second; `BreakFar`,
  `BreakNode`): a pane the partner shot across the street broke on our
  screen only when our V came within 120 m (built 2026-12-11, not run in
  game: `pair-glass-far`). A nameless piece, an impulse at a place, still
  waits for 120 m: that place's physics near our V. A break that starts
  waiting says why, once ("glass: player N broke X: waits, D m from our V:
  …": its entity not in our world, triggered and not shown fractured yet,
  a nameless piece): the host's game got a pole the partner broke 150 m
  off and waited in silence, its log unable to say why (`pair-glass-far`,
  2026-12-21; on "not in our world" the scenario brings our V 40 m from it
  and expects the waited replay). An entity that streams in already broken
  by the session's record of its pieces (`Props.reds`: "broke this
  session, whole here again: broken again"), before the queue's next try,
  ends its wait with "which waited for us: fractured here already"; it
  ended in silence (pair-glass-far, 2026-12-21: the pole's entity, the
  same id, broken by that record 0.3 s after it streamed in).
- **Threads**: the hooks (11 `OnPhysicalDestructionEvent` handlers, the
  spots system's notice) only queue (`TandemStreaming.QueuePoint`).
- Tests: `tests/devices_test.cpp` ("fractures: …", "glass: …"),
  `tests/peer_devices.sh`; the mock player's `--fracture
[ENTITY:COMPONENT:]X,Y,Z[@S]`; in game `tools/game.sh cmd glass`,
  `glass break [HEX]` (the impulse at what V looks at, or at the entity
  named), `glass part [HEX]` (the trigger on the entity V looks at, or
  on the one named), `glass find [M]` (`TandemObjectSync.FindAround`:
  the placed game objects within M m, 30 by default, with a destruction
  part not fractured, from the game's entity list and the targeting
  system's, as `props find`; no ray), `glass at HEX` (its parts, how
  many fractured here); scenarios `glass-guest`,
  `glass-latecomer` (the game joins a mock host that broke a pane where V
  stands and one 300 m away: the first at the join, the second when V gets
  there), `pair-glass` (`find_glass`, `tools/scenario.sh`: `GLASS_AT`,
  then the spot found last, kept as `glass X Y Z` in the spots file, each
  fixture and the activity pins, until `glass find` names something; the
  partner breaks the first one whole on its game too, its part's trigger
  else an impulse at it, and the break must be told by its hook, replayed
  on ours, and its part fractured on both; `pair-glass-far` the same with
  our V 150 m away (`GLASS_FAR`), never waiting for it. Was: the partner turned
  through eight headings with `glass break` at what it looked at, and
  nothing broke, 2026-12-05).

## The story's effects

Scripts only, 2027-01-01, not run in game; engine facts §13.650. Code:
`scripts/tandem/StoryEffects.reds` (`TandemStoryEffects`). Both the host and
the guest need it.

- **Why.** An alarm's lights, smoke, sparks, a call in an NPC's eyes: a
  quest's Play FX node or a scene's event plays them by name on an entity.
  A guest's story is frozen, so it saw none.
- **What is told.** The host hears the three effect events of an object
  (spawn, loop broken, killed) and tells those of a placed one (no vehicle,
  item or loot container) and, on a shared NPC, its eyes' glow and its
  smoke (`OnNpc`). Every other game plays the same on its copy 0.25 s later,
  unless its copy played it of itself within 3 s (a device's own look).
- **How.** As a `DeviceState`: the entity (an NPC: its session id over a
  base of its own), the effect's name as the class, status 1 played, 0 loop
  broken, -1 killed, and a value only effects have (`ValueMark` and a
  count). 1024 (entity, effect) pairs a session at most; the same one at
  most every 0.25 s, an end always.
- **Loops kept on** (2027-01-02, not run in game): of the host's record (a
  join, a resync) and where a guest's copy comes into its world later, the
  effects that last until the story ends them (`TandemStoryEffects.Lasting`:
  67 names of the 416 that 2.51's quests and scenes stop or break) are played on
  the copy within a second of its coming, again when it comes back, once each.
- **Not covered.** Any other effect begun before a guest joined or its copy
  streamed in (over since, or not known to loop: never played late); an effect
  on a V; a scene's effects with no name, screen effects, cyberspace's look
  and a quest's own environment area (they need the DLL).

## Persistence: whose world it is afterwards

Device state lives in each game's own save. In a session the **host's world
is the world**: its save is the record that lasts, and what guests do in it
is saved there, by the host's game, as if the host had done it.

A guest's world is a **mirror for the length of the session** (as its
journal is, `Story.reds`): at its first look at each device the guest
remembers what its own save had; every device the session changed (the
host's word, or the guest's own V) is put back to that when the session
ends and the guest stays in its game (`TandemDevices.End`: quietly, loaded
or not; an exploded barrel is whole again the next time it streams in). A
guest never saves in a session, so a game killed mid-session loads its own
world untouched.

## Testing

- `task test`: `tests/devices_test.cpp` (the record: revisions, verdicts,
  bounds, digest check; over loopback: a door for everyone and a late
  joiner, a guest's request, two guests at once, a refused request, a
  device coming into a guest's world, convergence with a third of the
  messages lost, a guest vanishing with a request in flight, the host
  vanishing) and `tests/protocol_test.cpp` (round trips, sizes, unknown
  bits refused).
- `task test` also: `tests/breach_test.cpp` (the breach record; over
  loopback: a guest's breach applied by the host and heard by the other
  guest for its NPCs, a second breach refused, the host's own, a late
  joiner, the quickhack on a host NPC and its network, a lost minigame, a
  breacher vanishing mid-breach and right after; the holds: paid on a
  grant, never on a refusal, several networks, silence and the session's
  end; two breaches within a ping: one paid) and
  `tests/peer_breach.sh` (`tandem-peer --breach ENTITY[:CLASS][@S] |
npc=N[@S] --programs LIST [--breach-failed]`: two guests and a late
  joiner).
- Mock player: `tandem-peer … --device ENTITY:CLASS:WORDS[@SECONDS]`
  operates a device by id (a guest asks; a host says its own is that);
  `--device-answer WORDS --device-after N` changes back every device another
  player just changed. It logs every device it hears of. As a host it has
  no world: a guest's request is taken as said. `tests/peer_devices.sh`
  (part of `task test`) runs a host and two guests through it. A recorded
  host session (`--play-session`) replays the host's device words too.
- In game: `tools/game.sh cmd device` (counts), `device near|goto|tell
[KIND]` (`goto KIND M`: M m from it, on our side), `device open|close|lock|unlock|on|off|break|mend|explode|distract|friendly|
hostile [KIND]`, `device floor N|other`, `device pause|resume` (the nearest
  lift held on its way and let go, as a quest does), `device station N` — the nearest
  device of a kind (door autodoor lift camera turret sentry barrel mine ap
  radio vending billboard any; a barrel or a mine still whole, an automatic
  door neither locked nor sealed; `disposal` a body container with room left; `vending` a vending machine of any kind,
  `billboard` an ad screen; ATMs have no controller class of their own in
  2.50's scripts) around V; `test query device
KIND|ENTITY look` (an explosive's entity: whole or wreck), `state` (its
  persistent state as the game has it: `off, broken, value 0`).
  Scenarios `devices-vending`, `devices-billboard`, `pair-devices-vending`,
  `pair-devices-billboard`.
- Breach Protocol in game: `tools/game.sh cmd breach` (counts),
  `breach ap [PROGRAMS]`, `breach fail ap`, `breach npc [PROGRAMS]` (the
  nearest access point or proxy, its outcome faked as AccessPointSkip
  does); scenarios `breach-guest` (the mock guest's breach: the host's
  cameras off, its NPCs' ICE broken; the game's own second breach refused
  and paid nothing) and `breach-host` (the game as a guest breaches the
  host's network: held, granted, paid; the mock host's second breach is
  refused). The mock player logs `our breach pays (granted)` or
  `our breach pays nothing: player N was first`.
- Scenarios (`tools/scenario.sh NAME`, none run yet): `devices-door`,
  `devices-lift` (an elevator ride together), `devices-camera` (hacked by
  the guest), `devices-camera-friendly` (turned by the guest: no V seen,
  marked), `turret-friendly`, `devices-barrel` (shot by the guest), `devices-guest` (the
  game as the guest: its own copy first, the host's word, and its world put
  back on leaving), `devices-media` (a station V picks, then the guest's:
  `--device-answer station=2`), `devices-barrel-record` (the game as a
  guest joins a mock host whose record has the barrel in front of V
  exploded: a wreck at the join, no blast, V unhurt). `DEVICES_AT="X Y Z"`
  names the spot; V's flat has a door, lifts and a radio. A barrel, a mine,
  a sentry or an automatic door: unset, the scenario finds one in game
  (`find_spot`, testing.md "Fixtures").
- **On two real games** (`two-instances.md`, "Scenarios on two games"; not
  yet run): `pair-devices-door`, `pair-devices-lift`, `pair-devices-camera`,
  `pair-devices-barrel`, `pair-devices-barrel-late` (the partner, out of
  the session beside a barrel our V then blows up, joins: its wreck at the
  join), `pair-devices-mine`, `pair-devices-autodoor` (opens for the
  partner's V on both, shuts on both), `pair-devices-media`, `pair-glass`, `pair-turret`:
  each acts on one game and reads the other's log, then compares both
  games' parity dumps of that device (`compare devices ENTITY`).

## Open

- **What has run in game**: `coverage.md`, the devices' rows. Every engine
  call in `Devices.reds` is read from the 2.50 scripts; what no scenario
  shows is listed in §13.30, "To verify in game", of the research file.
- **Glass and breakable scenery, not run in game**: the list is §13.90,
  "To verify in game". Unknown until then: whether every pane notifies
  (`systemsToNotifyFlags` is per node), whether the impulse alone
  shatters world glass, and whether it does at 120 m after a pane streamed
  in (a waited break). The session's record is ours: the engine's
  destruction persistency system has no script side, so a guest's own
  save's breaks and the host's from before the session are not shared.
- **A device's fire, not run in game**: the list is §13.90, "To verify in
  game". A turret of a guest apart from the host: its area's owner speaks
  for it (`devices::TurretSpeaker`, scenario `turret-speaker`, passed
  2026-12-22).
- **A camera or turret turned, a partner's hack marked: not run in game.**
  To verify: that `SetDeviceAttitude` on a copy turns its cone green and
  stops "intruder detected" for that game's V; that the per-agent attitude
  and `SetDetectionOverwrite` keep a puppet out of its senses; that the
  undo leaves it hostile again (its group, lights, preset); that the
  `Use` icon reads well in the hacker's colour on the minimap.
- **A camera's watch** (built 2026-12-20; scenario
  `pair-devices-camera-watch`, passed 2026-12-22): a guest's copy of a camera that locks its V
  (`SensorDevice.OnTargetLocked`, queued) says `DeviceFire` `Seen` of it
  (`Lost` once it follows that V no more), as a turret's copy does; while
  it holds, the host's camera tells the host's security system where that
  guest's puppet is, once a second (`ps.TriggerSecuritySystemNotification`,
  COMBAT, as the game's camera does at its lock), only while that system is
  in combat already, the camera on and not turned (core
  `devices::CameraFeeds`). The NPCs it alerted keep learning where the
  guest's V is, not only where it was at the alarm.
  A copy still following its V past its senses' reach (the sense cone's
  far end, `TandemSenseRange`) loses it as vanilla's senses would out of
  range (`SenseLoseTarget`, through `TandemLoseSight`; core
  `devices::CameraLosesTarget`) and says `Lost`: the partner's V gone
  230 m off was still followed 30 s on, no visibility event came, and the
  host kept feeding its puppet (`pair-devices-camera-watch`, 2026-12-21).
  A guest whose turrets' speaker changes (apart from the host: its area its
  own, `devices::TurretSpeaker`) says every camera and turret it said has
  its V lost before it lets them go (`SayAllLost`): that change cleared
  the watch unsaid in the same scenario, 9 s after the lock. Each `lost
our V (WHY)` line names its way: gone from our world, turned, follows it
  no more, past its senses, our turrets' speaker changed.
  A turn of ours left a copy forced idle: vanilla's `OnSetDeviceAttitude`
  runs `CameraTagSeenEnemies` (`SetIsIdleForced(true)`, persistent, never
  cleared), and an idle-forced camera neither follows nor locks
  (`CanResolveStateChange`: IDLEFORCED). The partner's copy of camera
  510a1d9b9ee7f3b5 "locked" its V with follows false and said nothing
  (`pair-devices-camera-watch`, 2026-12-21). `Unbefriend`, `PutBackAttitude`
  and `TandemEngage` lift it (`SensorDeviceControllerPS.TandemUntag`;
  `TandemEngage` before its on check, never after a quest's attitude,
  which vanilla forces idle too), and so does a device's first follow
  (`KeepOwnAttitude`: forced idle with no turn of its own, a player's or a
  quest's: `devices: E was forced idle, never turned: its idle lifted`);
  a lock is told only when the camera follows (the test command says
  `does not lock` otherwise). The second run's copy was off as well
  ("gates: on false"): h11's camera is off in the test save
  (`devices-camera`), and `pair-devices-camera-watch` turns it hostile and
  on before the partner joins, checking the partner's copy is on.
- **A guest acting on a device it never streamed in** (through a terminal
  across the map): its game cannot tell what the device was before, asks
  the host, and the host's answer wins: the action is undone when the
  host's device differed.
- **A device the host's story made indestructible or invulnerable**
  (`QuestForceIndestructible`, `QuestForceInvulnerable`: a quest's setting
  a guest's frozen story never ran) is not broken on the host by a guest's
  word: vanilla damages only a `DESTRUCTIBLE` device
  (`Device.ProcessDamagePipeline`), so the host keeps it whole and its
  answer puts the guest's back (`TandemDevices.Unharmed`; before
  2026-12-14 the host set it broken, a quest's device included). The
  setting itself travels since protocol 55 (`kDeviceIndestructible`,
  `kDeviceInvulnerable`: the device's durability type, neither for
  `DESTRUCTIBLE`): a guest's copy asks on streaming in and takes the host's
  type (`SetDurabilityType`, as the quest's handler sets it), so it takes
  no damage on its own screen either; its own save's type goes back at its
  leave. An explosion is left as said (a mine's trigger and a Detonate
  hack are no damage).
- **A never-visited device on the host** has its state there all the
  same (research §13.352, read in the 2.51 exe): the world's initial one,
  so a guest's word on it is applied to the host's state and answered
  from it; only an id the world lacks gets a fresh default object (the
  "not in our world yet" branch of `OnRequested` is for no state at all,
  which the game never answers for a valid id).
- **A lift a quest pauses** (`QuestStopElevator`: q001's megabuilding lift,
  q000 corpo's and q113's Arasaka Tower, q115, mq306; read from 2.50's quest
  files, the archives crawled 2026-11-28: 2.51's are not read yet): its
  pause is the host's word since protocol 55 (`kDevicePaused`, table
  above), so every copy on its way is held a ping after the host's and let
  go with it (not run in game: `pair-devices-lift-paused`). A copy whose
  cabin arrived before the word stays at its floor. Until 2026-12-13 the
  host said "at the floor it left" while paused (the game's `IsMoving` is
  false then), a guest's cabin was teleported back there on arrival, and a
  guest's request started a ride on the lift the quest held.
- **A quest's lift a guest sends off** (2026-12-31, not run in game): the
  question about it (`Interact.reds`) has no reach check, its entity standing
  where the shaft was placed; before, "too far" left the guest going down
  alone while the others' cabins stayed.
- **A lift on its way is no failure** (2027-01-02): a copy still riding
  elsewhere when the word comes is not one of its three tries
  (`lifts::OnItsWay`): it follows once it stands.
- **Automatic doors** (2026-12-20, not run in game: `pair-devices-autodoor`):
  a guest asks the host for an automatic door's opening only; its closing
  is each game's own (the game shuts it once nobody is in its doorway, and
  on the host the other Vs' puppets count, `Door.OnAreaExit`,
  `IsSomeoneAuthorizedNearby`), so a guest's copy that shut by itself is
  neither asked of the host nor put back open (core
  `devices::ClosesItself`). Before, each pass was two requests (a busy
  doorway a few a second), and the host's copy, which had heard nothing
  of a guest's V still standing in it, could shut on it.
  A guest's own state of one, put back at its leave, is never open (core
  `devices::OwnFlags`, 2026-12-21, not run in game): read open at the
  session's first look (our V in its doorway), the leave opened it.
- **A wreck put back whole** (2026-12-20, not run in game): at a guest's
  leave (or any record that has it whole: our own save put back) an
  explosive the session blew up in front of us is made whole in place
  (`ExplosiveDevice.TandemShowWhole`: its explosion's toggles undone, mesh
  and collider on, the wreck's parts off, its appearance before the
  exploded one, kept by a wrap of `ToggleVisibility`, its gameplay role,
  its health, its whole state's light and hints; its status back by the
  record's `ForceEnabled`). One that cannot be made whole: `device not
matched` fallback, a wreck until it streams in again.
- **Datamine rewards** (decided 2026-12-20, following vanilla's
  attribution): the V who ran the won minigame is paid, rolled on its own
  game, once per network (a network is breached once for everyone, as
  in solo a breached network offers no second jack-in); nobody else is
  paid for it. Each player jacking into their own copy was the
  alternative: it would breach one network several times and pay it
  several times, which vanilla never does.
- **Breach Protocol, not run in game**: the list is §13.60, "To verify in
  game" (5: the held outcome). A guest's NPCs of the network get the
  daemons once its game hears of the breach (the breacher's game to the
  host to theirs): their owner applies them, as any effect on an NPC
  (authority table); the delay is that path's, not a gap to close.
