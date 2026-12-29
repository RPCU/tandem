# Session and transport

**Handshake** (`core/src/endpoint.cpp`): `Hello` (magic, version, name) →
`Welcome` (your player id, host id, host clock) or `Refused`; the host then
broadcasts the `Roster`. A guest's messages count only after its `Welcome`,
and the host stamps every relayed `PlayerState` with the sender's own id: a
guest cannot speak for someone else.

**Liveness** (`core/src/session.cpp`, `Timing` in `endpoint.hpp`): a
connection nothing comes from for **5 s** is dead, on either side.
ENet pings an idle peer every 0.5 s, so a live one is heard from several
times a second and a hiccup of 1–2 s passes. `Session::Poll` checks it
itself (time since the peer's last message or acknowledgement); one that
speaks and acknowledges nothing for 10 s does not hear us and is dropped
too. ENet's own timeout, counted from the oldest message lost since the
last acknowledgement, stays as a backstop at 10 s. So a link back
within 4.6 s keeps its player, whatever was lost just before it went (a V
that stands still says so five times a second). A host that never
answers a connect is given up after the same 5 s ("could not reach the
host"). After a stall of our own (`Poll` not called for a while) peers get a moment to be heard before
they are judged. A goodbye (`Refused`, `Bye`) is delivered before the
disconnect that follows it, and a guest's `Bye` removes it at once.
**One host**: the session is the host's game's. When the host leaves (a
goodbye) or goes silent for the 5 s, the session ends for every guest with
a notice (the log's "the host is gone", on screen "the connection to the host
was lost", `Reason-HostGone`: a guest whose own line dropped reads it too), each guest's game gets
its own world back and tries to join again every 5 s (consistency.md,
"Unplanned disconnects"). Host migration (a guest taking over) is not
planned: the design has one host (the user, 2026-12-20).

**Slots and returning players**: the host takes up to `kMaxGuests` (3)
welcomed guests, 4 players in all (`kMaxPlayers`), and refuses the next
with "the session is full (4 players at most)" (`kSessionFull`, shown as
the end notice; a host whose tandem.ini `max_players` is 2 or 3,
`Timing::guests`, takes 1 or 2 and refuses the next with "the session is
full (its host takes fewer players)", `kSessionFullByHost`; a tandem.ini
key and `coop set`, not a settings row: the page keeps 10), but keeps
`kSpareConnections` (2) more ENet connections open, so a returning player
can always reach it. A `Hello` under the name and with the seat token
(`Hello::seat`, v57) of a player whose connection
has been silent for **2 s** replaces that connection at once: the player
keeps its id, so the others keep its puppet and seat (no `PlayerLeft`, no
`PlayerJoined`; the host sees `PlayerReturned`), and the new game resends
its look, held items and seat. What its old game held ends for everyone
(`FreeHoldsOf`, `CancelRevivesBy`; the NPCs seated in its car get out,
`UnseatNpcsIn`); its car is a new one, whole (a `VehicleDamage` one
revision past the old car's, its new game's revision 1 newer still:
`vehiclecombat::Supersedes`), its weapons in a vehicle none, its trade ids
start elsewhere (`trade::Seat::StartCountAt`, random per process: its old
game's were over at the host's table). A live player (heard within 2 s) cannot be
replaced: a namesake joins as another player, shown as "a (2)"; nor, with
another token, does it take a silent or away player's place. A returning
player is matched by the name it asked for (`Hello::name`, sanitized), not
the one the session shows it under, and by its token: a hash of its game's
`host.key` (`net::SeatTokenOf`), so the same after a crash; with no key kept,
random for that run (`game key`, degradations.md). It is the same for every
host: a host can tell that the same game came back, in another session too or
under another name, and learns nothing else from it (not the key, the host ID,
the machine nor its player). It is no secret, and a golden trace holds 16 bits
of it. A guest numbers its states
from the host clock's millisecond at its `Welcome`, so what it sends after
coming back is newer than what it sent before.

**Away** (protocol 55, `proto::PlayerAway`, `Timing::grace`): a welcomed
guest lost without a goodbye (the timeout, ENet's disconnect) is away for
the grace time, **180 s** in the plugin's and the mock player's hosts
(`kPlayerGrace`; 0 in the tests' `Timing`, where it leaves at the timeout).
Its id, name and slot stay (the roster keeps it), its life is not told to the scripts
(`Endpoint::OthersHere`: "back up" was said of a downed V as its line went); everything its game
held, ran or did goes at once as at a leave (`Endpoint::DropPlayer`, with
`keep`: NPCs and vehicles to heirs, holds, seats, trades, revives, time
skips, its car's words); it counts in nothing that asks who is here (region
links and heirs, the time skip's voters, a trade's partners, `CheckLost`:
the last V up away is a lost session). The host says `PlayerAway` to the
guests (and to a joiner, and in a players resync; its id joins the players
digest), each forgets what it kept of that player as at a leave
(`ForgetPlayerHere`), and every game takes its body away (the check of puppets makes it none
meanwhile: `CheckPuppets`) with the notice
"NAME lost the connection: their place is kept for 3 minutes"
(`Session-PlayerAway`). A `Hello` under its asked name within the grace
time gets the same id and name back (`PlayerAway` with `away` 0, "NAME is
back", its body built again from what its new game says: its old game's
state is gone with it, a crash's restart or a guest whose own session
ended on the silence); past it, it leaves (`PlayerLeft`, the roster
without it, "NAME left the session"). A joiner who finds the session full
but for away players takes the slot of the one whose grace time ends
first (that one leaves then). Traces carry the grace time (`trace.hpp`
version 2; a trace of 1 reads as none). Tests: "a guest silent past the
timeout is away…", "an away player not back within the grace time
leaves…", "a joiner takes an away player's slot…"
(`tests/endpoint_test.cpp`), referee `away.broken` and away as a leave for
`stuck.after-leave`; scenario `vanish-back` (not run).

**Silent** (protocol 57, `proto::PlayerSilent`, `Timing::silent`, 2026-12-24,
not run): before the timeout, a player nothing comes from (no message, no
acknowledgement for 3 s) is said so on the others' screens (`presence.md`,
"nothing comes from its game"). The host sees it of a guest and tells the
other guests (`Endpoint::TellSilent`), each pass by `SilentWatch`
(`tandem/silent.hpp`: the plugin's net thread and the simulated games run the
same; a stall of our own thread adds nobody and takes nobody back); a guest sees it of the host by its own
link, and then of everyone. Nothing else changes: its place, body and holds
stay until it is away. A state said on change, not kept: a joiner is not told
and waits for nothing; away or a leave ends it. Two players need none of it.
Tests: "three players: a guest nothing comes from…"
(`tests/endpoint_test.cpp`), "who gives no sign…" (`tests/session_rules_test.cpp`),
"a guest's link cut a while…" (`tests/sim_test.cpp`; one party seed in three of
`sim-fuzz` cuts a guest's link for 4 s), referee `silent.broken`; scenario
`pair-partner-silent`.

**A number that is not one** (`proto::KeepFinite`, `tandem/finite.hpp`): each
endpoint looks at every message as it comes, before anything reads it or
passes it on. One with a NaN or an infinite number (a V at no place, a hit
of no damage: to the engine as it is, a body teleported nowhere, a health
pool that stays so in the save) is dropped, never its sender: a game whose
physics broke may say it. In a list of bodies (`NpcStates`, `TrafficStates`,
`PropStates`) the bad entry alone goes; `VehicleExit` loses its speed;
those whose handler mends them (`Elsewhere`, `Activity`, `TimeEffect`,
`VehicleDamage`, `TrafficHandoverState`) are left to it. Counted
(`NetCounters::notFinite`), said in the log each minute it grew. An owner
leaves such an NPC out of its list (`SendNpcStates`), and `sync::Track`, as
`VehicleTrack`, takes no state past 1 000 km. Tests: "a guest's numbers that
are none…", "one of our NPCs at no place…" (`tests/endpoint_test.cpp`), "a
message whose numbers are none…" (`tests/protocol_test.cpp`), "a state no
body can be in…" (`tests/interpolation_test.cpp`).

**Coming back by itself** (0.5.0, `sessionrules::ComeBack`; not run in game).
A guest in the host's world (`host_world` on) whose session ends with "the host
is gone" (5 s without a word: its line, or the host's game) does not go home: it
waits where it stands, 120 s at most, its net thread trying again a second
after each try. No loading screen, no code, no choice of a V.

|                         | The guest                                                                                                                                                                                                                                                                                                                                                                                                       | The host and the others                                                                                                                                  |
| ----------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 5 s                     | "Connection to NAME lost: trying again (N s)", again every 10 s; partners, their cars and the host's people leave its screen; a rider stands beside where its driver's car was                                                                                                                                                                                                                                  | as ever: away, its place kept 180 s, its NPCs and cars to heirs, holds, its trade before a commit, its time bubble over, enemies no longer scaled for it |
| meanwhile               | walks or drives; safe, no fight, loot, door or talk (`NoCombat`, `NoWorldInteractions`, `Invulnerable`, `TandemStorySystem.WaitTick`); a V in the air is set on the ground under it (`landing::SetDown`); a V down lies there, its count held, 10 s left at least (`revive::DownAtWaiting`), and waits 20 s, no more (`ComeBack::Lies`); its own quests frozen, nothing saved, its V's record written every 5 s | play on                                                                                                                                                  |
| back                    | "Back with NAME", in place under its id; the join's snapshots bring people, cars, devices and the story; the same record goes on                                                                                                                                                                                                                                                                                | "NAME is back"                                                                                                                                           |
| gone again within 10 s  | the same 120 s go on                                                                                                                                                                                                                                                                                                                                                                                            | away again                                                                                                                                               |
| 120 s, a refusal, Leave | home, as a session left (`progression.md`, "The trip home")                                                                                                                                                                                                                                                                                                                                                     | its place kept to its end                                                                                                                                |

- `Leave::Tick` and `Home::Tick` hear "in a session" for as long as it waits
  (`Saves.reds` `Guest`, `Story.reds` `HostWorldTick`): neither saves the
  host's world nor begins another record.
- What our game says to the host only as it changes, and the host forgot with
  our line, is said again (`TandemStorySystem.SayAgain`: our own gig and its
  hold of the region; our story flags at every welcome).
- Only in the host's world: with `host_world` off, or no join's save, our own
  world is home at once, the player's saves are the game's and the join tries
  again every 5 s. A save the player loads ends the wait the same way.
- A goodbye (the host quits, a kick in words) is not waited for.
- The tries go by the session's secret; through a relay, the first after the loss and
  then every other one by the host's ID (`net::Rejoin`): a host
  whose game started again, or whose public address changed, has a new
  session there. An invite-only host takes its own guests back by the secret they
  had, said with the ID (`relay.md`, "Host IDs"). A host whose line was down
  longer than it waits for its relay (20 s) and comes back from another address
  registers a new session at once (`RelayLink::OnError`, 5). By address: the same address.
- Tests: `session_rules_test.cpp`, "joining again…" (`relay_test.cpp`), the
  storm (`sim.md`), `tests/scripts/ComeBack.reds` on the plugin's own code.

**A kind no game has** (`proto::KeepKnown`, same place and count): the game's
enums a message carries (an attack's type, a stimulus, an NPC's states, a
journal entry's, a pin's…) go to the engine as they are, which looks tables up
by them. One past the enum's last value drops the message, or its entry in a
list; a hand-over loses its state of mind, never its NPC. The last values are
`tandem/finite.hpp`'s, held against the SDK's as the plugin is built
(`plugin/src/enums_check.cpp`): a game update that adds one stops the build.
Test: "a message of a kind no game has…" (`tests/protocol_test.cpp`).

**Names** (`core/include/tandem/names.hpp`, [`presence.md`](presence.md),
Names): the host sanitizes the name each `Hello` brings (controls and
comment signs dropped, 16 characters at most, nothing left is `V`) and
makes it unique: a name another player has (ASCII case aside) gets " (2)",
" (3)", the first free number. The `Roster` carries the shown names; a
guest that sees its own differ from what it asked for tells its player
(`events::NamedAs`). No protocol change: the fields keep their meaning.
Tests: "names are unique in a session…", "a returning player is matched by
the name it asked for…" (`tests/endpoint_test.cpp`); scenario
`names-duplicate`.

**Player ids** are 1 (the host) to 8 (`proto::kMaxPlayerId`): the host
hands guests the next free id after the last one it gave, 2..8 in turn
(`Endpoint::NextFreePlayer`), so an id that just left is not handed out
again at once (a guest's game is still taking its puppet down) and every
id is one bit of a byte (`NpcEntry::detected`, the stealth masks) however
many players came and went. Everything kept per player is dropped when it
leaves, on the host (`RemovePlayer`), on guests (the roster) and in the
plugin (`Runtime::ForgetRemote`), so a recycled id starts afresh. Tests:
"four players: …", "player ids are handed out again, …"
(`tests/endpoint_test.cpp`); scenario `three-players` (two mock players
and the game).

**A save loaded inside the session** (the pause menu's, the host's death
screen after a lost session): the session goes on, the scripts do not.
The engine makes every script system anew at the world's attach and drops
the player's detach request (research §13.349), so `OnPlayerDetach` never
ends the session and the new `TandemSystem`'s `BeginSession` calls
`Runtime::Start` again with the net thread running: that call is the
sign. It forgets what a guest's story did to the old world
(`Story::WorldAnew`; any game: our private scene's hold on what we send,
the others' poses held for theirs) and every puppet slot, hold and snap of
the old world's bodies (`Runtime::ForgetPuppetsAnew`: no script lets go of
them), and the net thread tells the scripts the welcome again (`InSession`,
a `PlayerJoined` for each player present, a `PlayerAway` for one whose place
alone is kept, a guest's story from its record:
`Endpoint::StoryNow`; a host's, only the others' flags and gates from it),
as at a join (a player lost or back behind the loading screen is told twice,
by its own word and so: one notice, one body, `AwaitBody`; on the script bench
`AwayLoad.reds`; scenario `vanish-load`, not run); a host shows no "joined" for them (`sessionrules::JoinNews`)
(2026-12-14, read offline, not run: `session-load-host`,
`session-load-guest`). Before it, our street vehicles still in the
session's record (the old world's bodies) are said gone (`TrafficGone`
away), and the ids of new ones come from the plugin's counter
(`TandemStreet.NewId`), not the new script's: restarted at 1, it named a
new car with the id of one still shared (traffic.md). Our NPCs and bodies
still in the record go the same way (`Endpoint::OurWorldAnew`: those a
partner inherited at our loading screen stay theirs; the others stood
frozen on the other screens for good), the others' NPCs we show are told
again whole, spawn first (left to the scripts' check they came back at full
health, unseated: their owners say a health or a seat only when it
changes), their bodies too (`ShowBodiesHere`: no record lists one, no
resync says it; each shown where it lies, with no credit, no death
played, and empty, `TandemLoot.Emptied`: our V may have looted it before
the load, and what it holds now is not known here; a placed NPC's instead of
the death ledger's own body), the others' NPCs our V held (grappled,
carried) are let go of on their owners' games, and the new scripts' NPC ids come
from the plugin's counter (`TandemRegions.NewNpcId`,
`regions::NextNpcCounter`; counting from 1 again, a new NPC met an id the
session still held: its spawn dropped as another game's, or shown on an
old proxy). No epoch: an heir inheriting the old world's NPCs would show
them beside the ones the loaded world spawns again. A host's records of
the world it publishes are put right there too
(`Endpoint::OurRecordsAnew`: its devices asked of the new world, its own
bags gone, its networks' breaches forgotten, the session's deaths and dead
vendors before it forgotten everywhere: `proto::WorldRewound`;
[consistency.md](consistency.md), "A host's save
load"; read offline, not run). After it, a guest asks the host
for its devices, world, NPCs and players again (its world is its save's),
the partners' waypoints are shown again (`Comms::WorldAnew`), the bodies
read and written by address are forgotten (`engine::ForgetPoseWorld`) and
our crowd's hold is lifted (pass 3, 2026-12-14, read offline, not run).
The bodies at rest the others told (`PushCorpsePose`) are forgotten
there too. What our V was busy with, its slow motion, its weapons in a
vehicle and its pause menu: the new scripts say none of it is on as they
start (`tests/scripts/LoadedAnew.reds`), for they say only a change after. A loaded V of the other body (`Runtime::Start`'s `body`) starts
the session again instead: no message says a body inside a session (our
`Hello`, the host's roster), so the others would build our puppet on the
old one; the net thread stops (a guest's `Bye`, then a join with the new
body; a host's guests join it again by their retry) and a fresh one starts,
as at a load with a session chosen (pass 5, read offline, not run).
The system's `OnDetach`, which runs on a load, forgets the bodies queued
to be removed or hidden (`TandemWheels.ForgetDisposals`).

**One session after another** (a guest dropped by its host that joins the
next one without a reload, `TandemSystem`'s session-ended event): what the
old session named by its numbers goes when it ends, as a reused player or
NPC id is someone else's (2026-11-21, not yet run in game). The plugin
drops its combat book (vendors, car lends, the host's rules:
`Combat::EndSession`), the host's clock and weather, the player names and
the scenes' NPC poses and rig tracks (`Runtime::ResetSession`), and says
our seat and ride to the next session only when they name no other
player's car (`consistency::CarriesOver`). The scripts make the parked car
copies nobody's (`ForgetCarOwners`: a new player 3 does not inherit the old
one's car, its damage or its hits' blame) and forget the important items
still on their way (`Loot.reds`). Test: "a new session gets our seat and
ride again only when they name no other player"
(`tests/consistency_test.cpp`).

**Reaching each other**: direct first (LAN, Tailscale/NetBird — already on
every nixbook machine), then the relay when NAT blocks UDP. A host with a
relay configured is reachable both ways at once: directly on its port, and
through the relay by its **join code** (see [The relay](relay.md)); a
host that chose Public session (`lobby = public`) is also listed by that
code in the other players' Public sessions page, which joins by it
([coop-menu](coop-menu.md#public-sessions)). A guest
joining by code goes through the relay; given the host's address too, it
tries that first and switches to the relay when the host has not answered
within half the timeout (2.5 s), without reporting an end in between
(`JoinTarget` in `endpoint.hpp`). Direct by hand: the co-op menu's Join by
address (`coop-menu.md`), as `role = join` with `address` would, its last
address kept as `last_address`. IPv4 only (ENet): an IPv6 address is
refused in words (`hosts::Check`, `tests/hosts_test.cpp`). The traffic is
not encrypted. Neither is planned for 0.4.0 (the user, 2026-12-20): no
sensitive data crosses the wire (positions, names, the story's state; no
account, password or payment), and IPv6 is deferred (ENet speaks IPv4
only; the relay covers NAT).

## Inside the plugin

Names are looked up off the net thread (`net::Lookup`,
`core/include/tandem/lookup.hpp`; `NetThread` `LookUp`): the host's and the
relays' become digits before `Endpoint` sees them, each on a detached thread
of its own, the net thread waiting 8 s at most and stoppable throughout.
`getaddrinfo` cannot be called off, and the game thread joins the net
thread at a Leave or a quit: looked up on the net thread, a name with the
name servers out of reach froze the game for the resolver's timeout. A name
not known, or still out, ends the try with `unknown host X`, or `unknown
relay X` for a guest by code or host ID; a host's relay not known fails in
those words (`RelayOptions::failed`, the relay status) and the host hosts on
without it, and a guest by address never asks the relay's name (from
2026-12-13 to 12-14 an unknown relay refused every session: a LAN with no
name servers and tandem.ini's default relay could not play). At unload the plugin gives running lookups 2 s
(`net::WaitForLookups`). Not seen in game (2026-12-13).

- **Solo is vanilla** (decided by the user, 2026-11-19). Installed with no
  session (the default `role = off`, or after the co-op menu's Leave),
  tandem does nothing to the game: no socket, no immortality or god mode,
  no crowd, attitude, quest freeze, save lock, time or pause change, no
  puppets, nothing on the HUD but the co-op menu's entry. What is
  installed stays idle: the engine hooks pass through (the idle
  controller's finds no puppet, the pose stream reads only with a source,
  the quest node hook only notes which scene runs, its freeze off; under
  Proton the transform guard skips only an engine call that would crash,
  `engine/re.md` §13.98, and the dismemberment guard only a detached
  component's notification that would, §13.142), the
  running-state frame call needs a session, and every script wrap checks
  a session before it departs from vanilla (audited 2026-11-19, every wrap
  and system handler; fixed then: the fast travel's epoch and map hint,
  the reward ledger and the story's listeners after a Leave, and a V's
  own limbs). The startup line says so: `tandem: solo, passive (hooks
idle: …); recorder on|off; transform guard on|off (why); dismemberment guard hooked|off (why)`. `TandemSystem`'s idle tick (every 0.25 s)
  only reads `tandem.cmd` (developer commands: `where`, `teleport`,
  `god`, `coop …`, `recorder …`). Starting a session (the co-op menu, `coop-menu.md`, or
  `role = host|join`) turns co-op on; leaving gives everything back.
  Scenario `solo`. Held to it outside the game: `task scripts:solo` runs
  every wrap, callback and tick of our scripts with no session and names what
  it does to the world (`script-bench.md`, "Alone"), and `task hooks:check`
  (CI) wants each engine hook's own word, `// alone: nothing|guards|acts`,
  above it (`-- --list`). Two hooks act: a radio's song is posted readable,
  and a gig our V did as a guest does not start again in its own world.
- Configuration: `tandem.ini` next to the DLL, read at startup; the
  default is solo (`role = off`). Every key with its default is in
  `dist/tandem.ini` (shipped as `tandem.default.ini`) and
  `docs/INSTALL.md` ("Every setting"); each is explained in the topic file it belongs to:
  role, address, port, name, `last_address` here; `relay`, `relay_token`,
  `join`, `code`, `direct`, `lobby` (`relay.md`, `coop-menu.md`); `level_gap` (`progression.md`); pose (`players.md`); story,
  quest_freeze, `quest_interact`, `exception` (`story.md`,
  `story-coop.md`); scene_privacy, `scene_replay` (`scene-replay.md`); time_host
  (`time.md`); `friendly_fire` (the host's session rule,
  `combat-coverage.md`); `enemy_scaling`, `enemy_scaling_health` (the
  host's too, `npcs.md`); `stealth_scaling` (the host's too, `stealth.md`); `link`, `pings` (`comms.md`); `notices`
  (`coop-menu.md`), `markers` (`players.md`), `nameplates`, `party_hud`
  (`presence.md`); `death_ledger`, `death_bodies` (`regions.md` §14), `overlap`,
  `overlap_despawn`, `own_crowd` (`regions.md` §6); `vehicle_move` (`kinematic_ride`, its older form: `vehicles.md`); `saves` (off: a test game, which never saves: `two-instances.md`);
  `leave`, `checkpoint` (`progression.md`); `vehicle_rewards`, `lend` (`garage.md`);
  `trade` (`trade.md`); `native_prompts` (`prompts.md`); `pillion` (`vehicles.md`); `race_car` (`activities.md`, "Races"); `recorder`, `recorder_max_mb`,
  `recorder_segment_minutes`, `recorder_pose`, `recorder_full` (`recordings.md`); `observer`, `observer_drift_m`,
  `observer_frame_ms`, `observer_captures`, `observer_max_mb` (`observer.md`);
  `log = warn|info|debug` (`netcode.md`); `compat` (`release.md`). The
  co-op menu's Settings page changes a few of them (`coop-menu.md`).
  Releases, startup and join-time compatibility checks, bug reports:
  `release.md`.
