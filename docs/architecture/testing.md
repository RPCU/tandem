# Testing without a second player

<!-- prettier-ignore -->
| Level | What | Command |
| --- | --- | --- |
| unit | protocol round trips, strict decoding, sizes | `task test` |
| loopback | real host + guests over UDP in one process: join, relay, clock, leave | `task test` |
| bad link | smoothing and reliable channels through a shaped link (loss, jitter) | `task test` |
| netcode | bandwidth budget of typical sessions, smoothness metrics at 30/80/150 ms, fragments, outages (`netcode.md`) | `task test` |
| relay | protocol, codes, limits, amplification, real sockets, race detector | `task relay:test` |
| via relay | a real relay process: join by code, fallback from direct, mock players | `task test` (`relay-loopback`) |
| mock player | `tandem-peer` as host or guest against the real game | `task peer -- host --mode mirror` |
| consistency | digests, resyncs, epochs, dedupe; convergence with a third lost; vanishing | `task test` |
| referee | every message each test's endpoints hear, checked against the protocol and authority rules; a violation fails the test unless it calls `test::ExpectReferee` (`referee-suite:`) | `task test` |
| sim | simulated games against each other, pairs and parties of 3 and 4, refereed, soaked (`sim.md`) | `task test`, `task sim:fuzz`; CI's Fuzz workflow under AddressSanitizer |
| regions | links, owners, hand-over (also with a third lost), a vanishing owner, digests both ways; two mock players meeting | `task test` |
| guards | no `__try` in the plugin outside `engine/guarded.hpp`; in the built DLL each has its handler (CI, the plugin job) | `task guards:check` |
| natives | each `*Natives.reds` matches its `*natives.cpp` (plain, story, combat, sync, elsewhere, region, street, presence, activity) | `task natives:check` |
| engine access | the plugin's startup checks (code bytes, digests, layouts, vtable slots, hashes) hold on the exe in `.cache/re`; the 2.50 functions 2.51 inlined, emulated; CI: every constant has its reader | `task engine:check` |
| scripts | `scripts/tandem` compiles with the game's redscript, bundle and mods; no method defined twice, no bare value local, no array intrinsic, struct field or struct `script_ref<>` on a call's result (`tools/scripts-temporaries.py`, also in CI), no conditional's `null` written into a wref (`tools/scripts-wrefnull.py`, on the compiled code) | `task scripts:check` |
| co-op menu | the settings pages' arrays aligned, two short pages (no groups, at most 6 rows each, the host's rules among them), each row's label and description in English and French, keys the plugin takes, no duplicate or vanilla-looking entry (`tools/menu-check.py`) | `task menu:check` |
| scripts outside the game | `tests/scripts/*.reds` run in redscript-vm over the game's bundle with ours: script classes, stubbed natives, faked game classes (below) | `task scripts:test` |
| logic | no new script function full of decisions: a rule of 6 decisions or more, or one mixed with game calls of 10, fails unless it says why (`tools/scripts-logic.py`; `.known`: the older ones, only shrinking; `-- --report`: the measurement) | `task logic:check` |
| threads | every script hook that may run on a job thread (per-entity, component and persistent-state wraps, `cb func`s (ours too, added to an entity class), lifecycle methods, `Entity/*` callbacks, AI and behaviour-task wraps, `DamageSystem` wraps, player state machine states) and all it calls: reads, the wrapped method, natives; no write to a system's state, but a function's own scalars it says are safe (`// job thread safe:`); in AI and `DamageSystem` wraps, whatever their comment says, no write of a handle, a String or an array of a shared object (`tools/scripts-threads.py`; `.known`: 66 hooks older than the check, unproven, each with the thread probe's call) | `task threads:check` |
| clocks | no script time read on real time (`GetEngineTime`, `TandemClock.Real`) compared with, or subtracted from, one on world time (`GetSimTime`, `TandemClock.World`): each Float field, local and parameter gets the clock of what sets it, followed through calls and returns (`tools/scripts-clocks.py`, also in CI and `scripts:check`; a `// clocks: WHY` comment excuses a line); and no step from a difference of two float times (a speed or step it divides or multiplies, a timer under 0.1 s, a frame's `now - m_last` with `m_last = now`): the exact clocks' `TandemClock.Between` instead (`// steps: WHY` excuses one) | `task clocks:check` |
| wraps | every vanilla method `scripts/tandem` wraps has its row in `tools/scripts-wraps.known`: the digest of its body (every overload) and the game version it was read at; with the game's scripts as text (`tools/scripts-decompile.sh`), a wrapped method that is gone or whose body changed fails until it is read again and the table written (`tools/scripts-wraps.py write`); in CI, without them: each wrap has its row, no row is stale | `task wraps:check` |
| references | every `TandemX.Name(…)` call names a declared function, every record of ours the scripts name is in `tweaks/tandem`, every user setting they read is the game's (`docs/research/data/settings-2.50.tsv`: a missing group ends the game) (`tools/scripts-refs.py`: what scc and the game would say, in CI); every scenario's `--flags` exist in the mock player, its `cmd` words in the scripts, its helpers in `tools/scenario.sh`, its queries in `TestQuery.reds` (`tools/scenarios-check.py`); every log pattern a scenario waits for, can match a line the game or the mock player writes (`tools/scenarios-patterns.py`, below) | `task refs:check`, `task scenarios:check` |
| degradations | every id the scripts, the plugin and the scenarios name is in the catalogue as what it is said as (a state, a fallback), with its text in English and French and its row in `degradations.md`; none that nothing registers (`tools/degraded.py lint`, in CI) | `task degraded:check` |
| other mods | every method another mod's redscript or CET Lua wraps, replaces or observes, against the ones tandem wraps: conflicts, order-sensitive, harmless chains (`tools/mods-check.py`, on any game folder or copy) | `task mods:check DIR=…` |
| scenarios | the real game against the mock player, checked on the game's log | `task scenario -- all`, `task sweep` |
| in game | deploy the DLL, read its log | `task deploy`, `task logs` |

The autopilot (our real V played without a human, for recordings and scenarios): [autopilot.md](autopilot.md).

**Scenarios** (`tools/scenario.sh`, `tools/scenarios/*.sh`) are the
in-game regression suite: each one puts the game in a role, drives the
mock player and expects log lines within a time limit. Restarts happen
only when the build or the role changed (one restart per role for a whole
run), so a run takes minutes. A failure keeps its evidence (logs,
a screenshot, every thread's backtrace when the plugin's watchdog saw the
game thread stop or the stall report has an open stall). Each feature
verified in game gets a scenario. Which feature each one guards, its last
in-game result and the regression set: [coverage.md](coverage.md)
(`task coverage:check`).

**A mock's body** (`--body female|male`, `tandem/sim/looks.hpp`): the
whole look of a V of that body, never the other's. Its keys are a real V's
of that body when `tandem-peer` heard one (`~/.cache/tandem/looks/BODY.keys`,
written then), else the ones the game's own character creator starts a V
with (`sim::StockLook`; how they were read: research `appearance.md`
§13.497). A `--look-keys DIR` without them asks for none: the game builds
the puppet again as a stand-in, losing what comes meanwhile
(puppet-attitude, presence-charge, b29). Until 2026-12-24 a `--body female`
was played as the man's V: no female V was ever heard here. To see both
bodies through standing, walking, crouching, a weapon, a seat and a fall:
`partner-woman` (`--mode show`).

**The stall report** (`plugin/src/stall.hpp`): the watchdog's line comes
from the net thread, so a hang that stops it too (the whole plugin stuck:
a lock, the logger, the process; 2026-11-21, a guest's join with the quest
freeze: game thread, net thread and log silent at once, no watchdog line)
was not said anywhere. A thread of its own, sharing no lock with the game,
the net thread or the logger, watches the net thread (which never rests
5 s) and writes `stall.log` beside `tandem.ini` (the last run's kept as
`stall.prev.log` at each start) with
Win32 calls only: `stall: the net thread is silent for 5.0 s (STEP); …;
threads: net N, frame update F, script tick T`, each of those threads'
registers (`rip`, `rsp`), then their stacks as `#i MODULE+0xOFFSET`
(tandem's frames: its `.pdb`; the game's: `tools/re/addr.py`), and `stall:
the net thread is back after X s` if it was not a hang. A session's end
takes the net thread and its watchdog with it: for the minute after it,
the same thread watches the game itself (`observer::StalledAfterSession`:
the script tick silent 5 s, the engine's frames stopped) and writes `stall:
no session (it ended X s ago, …)` with the frame and tick threads' stacks
(a partner froze twice as it left in b30, after `puppet N: controller
detached`, with no line anywhere), then `stall: the game is back after the
session's end` if it was not a hang. The watchdog's own `game thread
silent` lines (the net thread running) add `stall: the watchdog: the
game's script tick is silent for X s, …` and the frame and tick threads'
stacks, taken then (`stall::GameSilent`: a `bt` taken once the game came
back shows nothing of the hold). A failed scenario copies it into its
evidence.
**Alive or dead** (`tools/game.sh healthy`): the run's log says the game
plays and its game thread ticks, read over the run's rotated files (a log
rotates at 10 MB; 2026-12-23 instance c's "playing" line was in its
oldest file, and the harness stopped a living game); else the game is
asked a command (`test query world`, taken within 10 s) before it is
called dead.
**A silent game keeps what it left** (`tools/game.sh crash-evidence`):
before `stop` stops a game that takes no command or died by itself,
whatever its log says, and at every failure of a scenario, for each of its
games. One folder per crash on this machine,
`~/.cache/tandem/crash-evidence/TIME-INSTANCE/` (game memory: never in
git; nothing removes them: past 500 MB a warning says the size): `summary.txt`; `process.txt` (alive or gone, each thread's CPU over
2 s); `bt.txt` (150 s at most, not on a menu or a loading screen);
`screen.png`; the engine's dump (`Cyberpunk2077.dmp`, `stacktrace.txt`,
`report.txt`, from the prefix's `REDEngine/ReportQueue`, without the save);
`kernel.txt`; `log-tail.txt`, `stall.log`, `redgraph.txt`. Once for each
run of the game. A game that dies outright writes no watchdog line: its
log still says it plays (2026-12-24, 05:34). `tools/game.sh crash-dumps
EPOCH` lists and fetches the dumps written since; every sweep ends with it,
for all its games, and fails when there is one.
A ride with a partner's puppet in a seat: `seats_watch [both]` once all sit,
`seats_kept [both]` before they get out. It fails when a puppet was over 0.5 m
off its seat for more than 0.1 s in a row in a moving vehicle
(`RideWatch.reds`), on our game or, `both`, on either.
More than two players: `peer2 ARGS…` starts a second mock player beside
the first (`expect_peer2` reads its log, `.cache/peer2.log`); scenario
`three-players`. Mock players under the same `--name` are shown as "V (2)",
"V (3)" (each logs `the session shows us as …`); scenario `names-duplicate`.
Two real games: a scenario that says `# needs two games` plays against a
second instance instead of a mock player (`TANDEM_PARTNER=NAME`; the
helpers `partner_join`, `pcmd`, `pat`, `expect_partner`, `pquery`,
`compare`, `car_apart` (a player's car's place asked of both games at
once, within a limit): `two-instances.md`, "Scenarios on two games").
Every scenario starts from one known state, `tools/game.sh test-reset`
(`cmd test reset`, `scripts/tandem/TestReset.reds`), run after the last
scenario's mock player is stopped and after any fresh start: the save
loads as the player left it and each scenario leaves state behind. It
has the systems say again what a session says once (its rules, comms'
settings, our level, the party HUD's layout, the throws' once-only lines:
the host's session outlives scenarios, and a scenario reads its log from
before the reset unless the game was launched for it); takes V out of any vehicle (an instant unmount, then the workspot exit) or
workspot, and out of a remote view (a camera, a turret, a car driven
remotely); ends the test private scene and a test's quest freeze (a
guest's own, or one held from a join's load, stays), `story spectate
missing`, test worlds
(Elsewhere), the test dilation and `god on` or `god immortal` (in a
session: `god immortal`, a V kept up at the revive's health floor instead
of going down, vanilla's Second Heart rule too: the death state only for a
V dead for real, and its hits stop at 1 % of its health, an instant kill
refused; `god on`, no damage taken. Both are a god-mode override under
the source `SecondHeart`, the only one the engine takes, which counts over
the quest overrides the test saves' V carries, and a 1 % floor on V's
health pool (`GodMode.reds`; research §13.224));
resets revive (`revive
fresh`: up, no cooldown); heals V and removes bleeding, burning,
crippling and other lasting effects (and heals it again at the end when
it stood up from a revive at its revive's health); wipes the memory of
the NPCs hunting V, as Emergency Cloaking does (`MemoryWipeExitCombat`,
again at the end if V is still in combat: soak-guest left V in combat
and the next join found it flatlined, b30); asks the police to stand down.
A quest's call is never kept off or ended by the reset: its quest runs
the call's scene with or without the phone's picture, so a call hidden
(f7046d89, instance a's pending Panam call) stayed up unseen, its choice
waiting and the save locked by its quest for the game's life (exit-owed,
saves-checkpoint, b32); the reset's dialogue skip (`skip_choices`) answers
it instead;
deletes the tests' NPCs (`Tandem.Test`, `npc hostile`, `proxy test`, the NPCs taken over from a mock player,
`ride npc`) and the car copies nobody drives (parked, or an earlier
player's; once nobody sits in them); sends V's own garage cars out in
the world away the garage's way (`DespawnPlayerVehicle`, as `garage
dismiss`; `test reset: N car(s) of ours sent away (…)`; one occupied
stays, listed in the ready line): pair-car-gunfight-guest's quadra left
at the summon spot took the next scenario's archer (2026-12-06); locks
again the armed car `garage armed` (or the bike `garage bike`) unlocked
for a test save with none (gunner-turret, pair-hand-grip; Codeware's
`EnablePlayerVehicleID`, the garage's own unlock; `garage: our armed car
X unlocked for the test (was locked)`, then `… locked again after the
test` (`garage: our lent vehicle X …`), at the ready line, the car gone; saves are
refused while it is lent, so no save keeps it) and makes the vehicles
active before either active again (`garage: our active vehicle put back
after the test`); zeroes the summoned cars' counters
(`test query summons`); then teleports V to the test field
(-915.0 1879.5 36.19) and waits until it has stood still there for 1.5 s
(3 s at least: the world streams in); takes a seat's restrictions off a
V on foot (`DriverCombatFirearms`, the bike's, `NoWeapons`, passenger
combat's `Firearms`; logged `test reset: a seat's restrictions taken off
our V on foot (…)`; the solo reset too, which fails while one is still on
`a seat's … still on our V on foot`). It logs `test reset: ready (on
foot, at the test field, …)` listing what it could not clear (a scene
of tier 2 and up, a background scene the scene system counts V in at
tier 1, combat, a grapple, a body carried, police heat, the phone open,
time dilated, health), or `test reset: failed (…)`, which fails the
scenario. The game's own tutorial popup is closed as the game closes one,
its stop (`UI_TutorialPopup`) with it (`CloseTutorial`, either reset:
gunner-turret's "Weaponized vehicles", left open, stopped the world of the
143 scenarios after it, 2026-12-25). It is asked again every half second
until the reset ends, with the game's other popups (a shard's text, a
SmartFrame's gallery, the radio, a car's colours: `TestScreens.reds`, by the
game's own popup manager), and no reset is ready before an answer finds none
open: `test reset: a game screen left open is closed (smart-frame)`; still
open 8 s on, it fails by that name. The world paused, its time stopped
(a dilation under 0.001) or a menu open over it fails either reset
(`TandemTestReset.WorldStill`): a scenario's first command would run
from the frame with the world standing still. The harness then asks
`world` and `world sim` (`world_runs`, 15 s at most): a sim time that
stood still with the tick running and the reset ready (a guest after
pair-listen-guest, 2026-12-22: its next two joins never said `playing`)
fails the scenario. Our V on its way to the death screen (the death state's
`DisplayDeathMenu`, `TandemRevive.DeathScreen`) fails it at once,
`test reset: failed (our V is dead: …)`, and the harness stops the game
for the scenario's `ensure` to start (`harness: our V is dead…`):
wheels-host's car blew up under V 1 s before gunner-turret's reset,
which then waited under the death screen until the harness gave up
(2026-12-06). The reset is watched every frame, the world paused too
(`TandemPause.Frame`): our V dying, or our pause menu up 120 frames,
fails it. A game with no session (a two-game scenario's partner, which
leaves before its reset) first gets V out of any vehicle and workspot
as above (`test reset: start (solo, …)`; still in one after 5 s:
`test reset: failed (solo: still mounted)`): the partner's V kept
pair-car-gunfight-guest's seat, its quadra kept as occupied, and
pair-car-hack's join waited 90 s on `arrival: waiting (in a vehicle)`
(2026-12-06). Then it takes god mode off, heals V and deletes the
tests' NPCs and the bodies a session left in its world (`Tandem.Test`,
`Tandem.Proxy`, `Tandem.Adopted`) and sends its own cars away as above:
the partner kept every earlier
scenario's crowd, whose gangers, hostile by then, fought its V in
pair-device-distract (2026-12-06). Its V checked on the ticks after,
once the heal shows or 2 s on (`Unwell`, `SoloSettle`: read at once, a V
healed from 84 % still read 84 % and the partner restarted for nothing,
2026-12-21): dead,
not alive (down or dying: the PSM's `Vitals`), below 99 % after the
heal, at 0 points (a maximum of 0 reads 100 %) or still under Cerberus's
`TakedownsUnequipWeapons` (no draw in a seat, research §13.429) is
`test reset: failed (solo: our V …)`; a boss grab's effects left on it
(`TandemGrabs.ShedVictimEffects`) are taken off first (a boss's grab left the
partner's V down at 0 health and its reset said ready: the next four
pairs fought with a V on the ground, 2026-12-21). A conversation that
holds its V (a dialogue hub up, or a scene of tier 2 and up:
`TandemTestReset.Talk`) is left the game's own way, walking off: V
teleported to the field (`LeaveTalk`, `test reset: our V walked out of a
conversation (solo, …)`), ready once it is over, 10 s at most, else
`failed (solo: still in a conversation …)`: pair-listen-guest left the
partner's Viktor talk up, and the next reset's pick opened his
ripperdoc menu (pair-listen-romance, 2026-12-21). On any
`failed (solo: …)`, or its dialogue skip's `failed (…)` (below), the harness stops the partner, starts it again and
resets it once more. Else it logs `test reset: ready (solo: …)`
(no other teleport: the join arrives beside the host). Before every scenario
the harness removes our V's co-op records (`vrecord*.txt`, ours, and the
partner's for a scenario that plays it, `# needs two games`: a sweep names
the partner for all of ours while it runs its own, and our revive-game's
start removed the record hostworld-crash-facts' kill had left on c for its
restart, 2026-12-22; `fresh_vrecord`, after the last session's end), and either
reset reads it again from disk out of the host's world
(`TandemTestReset.RecordAgain`): a record left by a guest scenario that
failed mid-session was held at the next start, an unrelated scenario's
`v record held` (revive-peer after own-hustle-home, instance c,
2026-12-06). Ready, `test-reset` asks `test choice` and, while a dialogue's
choices are up (the save may load on a call waiting for one, its quest
holding the save), presses ChoiceApply (F) and waits for the call to end,
60 s at most: the first option, in memory only (the tests write no save).
A pick that opened a menu (`test choice`'s `a menu open`: a vendor's, a
ripperdoc's) gets Escape and fails the reset, as does a hub still up after
20 picks: the world stands still under a menu (no `playing` after the next
join, no arrival: Viktor's first option is his ripperdoc's). A scenario that needs
another spot goes there after it with `at` (Fixtures, below). At the
scenario's first `ensure` (the game running its build), **no foreign
player** (`alone`): `test query players` must say `none`
within 10 s (a stopped mock player's leave); else the session is left and
started again (`repair`, a `harness:` line), and a player still there fails
the scenario (a stale `partner-1` in instance a's session failed mock
scenarios, 2026-11-29).

Before that reset, `tools/scenario.sh`'s `run`:

- **waits for the last session's end** (`teardown`), when a mock player
  ran: its stop ends the session in the game ("player N left", "marker:
  player N removed" as host; "session ended", "save: leave cleaning ->
  solo" as guest), lines that matched a later scenario's expects
  (`saves-leave`, `spectate-host`, `three-players`). Done on a host's
  "left" or a guest's "cleaning -> solo" and 1 s without such a line, or
  2 s without one, or none in the first 3 s; 8 s at most, never a failure.
  Then the mark, so the reset's own lines (above) are still the scenario's.
- **repairs** what the reset cannot undo (`repair`, each a `harness:`
  line): our V dead on the death screen
  (`revive: our V dies: death screen` since the last `playing`, logged
  as the death state starts it or as its menu opens), saving
  locked after a story not put back (`save: stays locked`, no
  `save: unlocked` since) or the game in the main menu (`main menu world:
not a game` since, `exit-host`'s end): the game is stopped and the
  scenario's `ensure` starts it again; co-op left off (`session: chosen off` last, after a
  `coop leave`) in the role and keys the game runs with, which `ensure`
  would not restart: `coop join ADDRESS:27450` (tandem.ini's address) as
  guest, `coop host` as host.

**Fixtures** (`tools/scenarios/fixtures.txt`: `NAME X Y Z YAW`): the named
spots scenarios need that the test field lacks. `at NAME` (or `at "X Y
Z [YAW]"`; `tools/scenario.sh`) teleports our V and waits for the game's
**settle event** within 4 m of the spot, on the ground within 40 m below or
above it (a spot derived from a fixture keeps its z; 45 s at most, 90 s when a loading
screen came): `teleport: settled at X Y Z after N s`
(`scripts/tandem/TestReset.reds`), logged once our V has stood still for
1 s over 4 ticks or more (a frame each in a session; solo the tick runs every 0.25 s) with no gap between ticks (a gap over 0.5 s is a
loading screen or a hitch: the world was not running). The teleport
command and `test query settle` arm it, and so does any jump of more than
5 m in a tick or a gap, once the test reset ran. The teleport command's
spot is held while the ground streams in, as every far teleport of ours
is (`Landing.reds`, travel.md "Landing": `landing: our V fell to Z …: put
back`; the test command's own was `teleport: our V fell to Z under the spot …: put back`). There is no engine signal
for the streaming's end: a body that stopped falling with the world
running is the one used (was: the position asked every 1.5 s, then a fixed
3 s, and 5 s more after a loading screen). Our V's position is set before
a loading screen ends: when one came (the watchdog's `paused` line, its
`silent` one if the engine's frames stopped too), `at` marks the log past
its `back` line, said as the ticks come back, before the settling (three
spots surveyed empty, each shot the loading screen, 2026-11-21; the
watchdog's state outlives a session, so a guest whose join times out
during the loading screen still says `back`). `pat` waits for the
partner's own settle line (60 s). The first settle line after `at`'s or
`pat`'s teleport decides: one elsewhere fails at once (`at SPOT try`
skips), the teleport did not hold (a spot under the pavement or in a
wall: V falls and the game puts it back where it stood; 12 such first
lines in the evidence, none followed by one at the spot, 2026-12-06). `moved COMMAND…` is `cmd` for a game
command that teleports our V itself (`ledger goto`, `vendor goto`), then
`test query settle` (a goto that does not move our V makes no jump) and
the same wait and mark (`ledger goto` went
99.5 m up from Viktor's clinic, the game thread silent 19.9 s: the
`silent` line `ledger-guest`'s last reject tripped on, 2026-11-21; **not
yet run in game**); what the command logged may be before the mark, so the
scenario asks `near` again and expects it within 10 m. Each scenario's `*_AT` variable takes a name
or coordinates (default below). `cmd fixture check [M]`
(`scripts/tandem/Fixtures.reds`, solo too) logs `fixture: …` lines: our V's
spot, the devices within M m (60) by class, the nearest door, lift,
camera, turret, sentry (a turret that is not the police's: the ones
`Turrets.reds` follows), barrel, access point and radio within 200 m with position
and state, the NPCs within M m (vendors of our own world, in a workspot)
and the nearest vendor and workspot NPC within 200 m, then `fixture:
done`. No vendor within M m: as `vendor near`, the NPCs within
200 m, how many have a vendor id, how many of those are vendors of our own
world, ours hidden in this session, the game's time, then every NPC with a
vendor id (the nearest twelve) with its vendor id, the id every game gives
it (`TandemVendors.IdOf`), what it goes by (the crowd's by its record or in
the crowd, its stub's community and entry) and what it lacks
(`TandemVendors.Lacks`: no vendor id, dead, a proxy, a spawned body, too
far), and the nearest five without when none is ours. `vendor near` logs
that list with a vendor too. World glass has no entity: not listed. Scenario `fixtures-survey`
visits each (`FIXTURES="a b"`, `RADIUS`), notes those lines and a
screenshot, `glass break` at kabuki-market. Every spot is **unverified**
until the survey has run in game.

**Spots found in game** (`find_spot KIND MIN MAX`, `tools/scenario.sh`; no
fixture is known with a barrel, a mine, a sentry or an automatic door):
our V is put MIN to MAX m from a device of KIND (`device near`'s kinds; also tv speaker jukebox arcade light fusebox generator activated, `devices.md`)
and the spot kept in this game's `$cache/spots.txt` (`KIND MIN MAX X Y Z`,
local, tried first next time and checked again). Then the stands the
game's own data gives (`tools/scenarios/placed.txt`, `KIND MIN MAX X Y Z`:
an AI spot node MIN to MAX m from a device the streaming sectors place,
from `task re:sectors -- stand`, `tools/re/README.md`; mines and sniper
nests in Dogtown, research §13.210), checked in game the same way. Else it tries every
fixture, then the `SPOT_TRIES` (16) activity pins nearest our V that
`cmd fixture pins [N]` lists (`Fixtures.reds`: the NCPD scanner's hustles,
gang watches, outposts, stashes, through `MappinSystem.GetAllMappins`:
gang ground, where barrels, traps and sentries stand; `fixture: pin
VARIANT at D m (X Y Z)` each, then `fixture: pins done`; `cmd fixture
travel` lists every fast-travel point, `fixture: travel NAME (DISTRICT,
RECORD) at (X Y Z)`: Dogtown's for its sniper nests). `SPOT_FROM` ("X Y
Z"): that place instead of the fixtures, and the pins nearest it
(`pair-remote-nest`: the Dogtown spot `find-dogtown` kept as `dogtown X Y
Z` in the spots file, which `strand-dogtown` reads too, else the `dogtown`
fixture). `SPOT_DISTRICT=dogtown` (`pair-remote-nest`, `pair-devices-mine`: research §13.210): the `SPOT_TRIES`
(64) pins of every sort nearest (`fixture pins N any`), one within 150 m
of a place searched skipped, one `strand where` does not call Dogtown
skipped. `SPOT_SEARCH` s at most (600). At each place
(`at SPOT try`: one V does not reach is skipped) the nearest such device
within MIN to MAX m is the spot; one farther within 200 m, V goes
(MIN+MAX)/2 m from it (`device goto KIND M`) and asks again; none within
200 m, the game's own entity list is asked (`device find KIND 1000 M`:
`GameInstance.GetEntityList` and the targeting system's, followed by
`Devices.reds` or not yet, as `props find`) and V goes (MIN+MAX)/2 m
from the nearest within 1000 m (no fixture or pin had a mine within
200 m: pair-devices-mine, b32). None anywhere fails the scenario. `at_device VAR KIND MIN MAX` takes the scenario's
`*_AT` when set: `pair-devices-barrel`, `pair-devices-barrel-late`,
`pair-devices-mine`, `devices-barrel`, `devices-barrel-record` (barrel or
mine, 10 to 40 m), `pair-turret` (sentry, 10 to 40 m), `turret-host`,
`turret-guest` (sentry, within 200 m), `pair-devices-autodoor`
(automatic door, 12 to 40 m). Not yet run in game. `find_glass` (`pair-glass`) searches the same places for something
breakable (`glass find`), and `break_prop` (`props-break-host`) breaks what it
finds with a body (`props breakables`) until a part physics moves falls (`props parts`): devices.md,
"Glass and breakable scenery"; props.md.

**Ground.** `tools/spots.py` (`task scenarios:check`, CI) fails on a spot
of `fixtures.txt`, `placed.txt`, a scenario's or a shot's own coordinates,
or a shot's `offset NAME AHEAD RIGHT`, that has no ground in
`tools/spots-ground.tsv`. A new spot: `task re:ground -- spots` reads the
missing ones from the archives (research `re.md` §13.470) and rewrites the
table; `task re:ground -- at X Y Z` answers for one, `-- sight X Y Z X Y Z`
for two bodies seeing each other at eye height: "blocked" is sure, "clear"
is not (record-drain's information stand reads clear, an entity or off the
line; which way an NPC faces is not asked). `offset`, and `x + 40`
at a fixture's height, assume level ground: 40 m behind
`kabuki-east-road` there is none. On purpose in the air: `# no ground:
<why>` on the line or above it; ground our reader misses where a log shows V
standing: `# stands: <the log>`. "ok" is ground at that height, not that V
cannot fall: an entity's collision (a lift, a door) and ground streamed in
late (`players.md`) are not in it.

<!-- prettier-ignore -->
| Fixture | X Y Z yaw | Source | Expected there | Scenarios |
| --- | --- | --- | --- | --- |
| `test-field` | -915.0 1879.5 36.19 0 | `TestReset.reds` (verified: every reset) | Kabuki street corner: doors, traffic, 2 NPCs in a workspot 12 m off; no ap, camera, lift, turret, vendor within 200 m; something 7 m north (pilot, 2026-11-21) | the rest |
| `h10` | -1397.31 1278.07 123.08 0 | fast-travel point `wat_lch_dataterm_10` (dataterm tracker, 2.50 sectors); the save's own start (body held there, `police-host-cars`, 2026-11-21) | H10's floor; its lift terminal 70 m (journal `#q101_mp_elevator_terminal_mb`, -1434.85 1314.51 120.81) | `devices-lift` |
| `v-door` | -1389.66 1271.12 123.08 0 | journal `#q101_mp_leave_v_room` ("Leave the apartment"; the pin's z 124.59, the floor h10's) | V's door; V's computer 3.6 m (`#q101_mp_v_room_computer`); the scenarios `device goto door` | `interact-guest-pickup`, `interact-guest-hostonly`, `interact-apart-own-gig` |
| `kabuki-market` | -1158.78 2014.22 12.06 0 | `wat_kab_dataterm_01` (tracker) | market stalls: vendors, NPCs at stalls (a workspot); shop panes a guess (no data). 46 NPCs within 200 m, none with a static id, no vendor (2026-11-21) | `ledger-guest` (then `vik-clinic`, `h11-basement`: the first with a placed NPC), `npcs-anims-host`, `glass-guest`, `glass-latecomer` |
| `kabuki-east-road` | -1082.18 2031.48 13.18 90 | the 2.50 sectors (`task re:sectors -- nodes`): AI spot `wat_kab_ws_wk_05_street_013`, on the pavement of the avenue east of the market (its road mesh `r_roadsplinenode_018`, z 13.0 to 13.4); kabuki-market's spot 80 m east at z 12.06 was under that pavement (the partner fell to -100, 2026-12-06) | 78 m from `kabuki-market`; the avenue 6 m west, crowd traffic both ways (cars there at 8 to 15 m/s in the street lists of earlier runs), café chairs (`crowd_ws_chair`) beside it | `pair-partner-riders` (the partner) |
| `jumps-street` | -918.99 1907.55 62.48 -90 | the game's traffic lanes (a4849, 2026-12-24): a lane of the raised road beside the test field, straight 423 m due east (+x), traffic speed 17, slope at most 7 %; 320 m clear of solids 0.8 m up across 2.2 m; ground ok (`re:ground`) | the drive and the roll of a car its driver leaves at 15 m/s; traffic, parked cars, quest barriers and the lane's way not known; a fall off the raised road is about 26 m | `pair-driver-jumps-out` (`-guest`, `-lent`, `-plain`) |
| `vik-clinic` | -1546.73 1227.39 11.52 0 | §13.110 (Viktor's clinic, revive.md) | Viktor, a vendor (ripperdoc), and a food stall's seller 37 m off (`Character.Packed_Food`, the crowd's: a vendor by its vendor id and stall, `TandemVendors.IdOf`). Viktor is gone since a session hid him (`ledger-guest` took him for its placed NPC, `vendor-guest`'s own end; 2026-11-21): on no list of 35 to 40 NPCs within 200 m an hour later, after going away and back and after the game was started again (why: `engine/regions.md`, the hidden community NPC). `vendor-guest` takes the nearest vendor here, else at `VENDOR_AWAY` (kabuki-market), else here again | `vendor-guest`, `ledger-guest` (first) |
| `vik-stool` | -1543.66 1229.50 11.52 -55 | 1.3 m from `ws_victor_vector_default` (research story.md §13.216) toward `vik-clinic`, facing it | Viktor at his stool, his dialogue's talk choice within reach (from `vik-clinic`, 5.03 m, none came up: pair-listen-npc 2026-12-06) | `pair-listen-npc`, `pair-listen-host`, `pair-listen-vendor`, `pair-listen-guest`, `pair-listen-far` |
| `vik-garage` | -1548.46 1237.10 11.52 -148 | the 2.50 sectors: `q101_ws_gar_sob_start`, 9.0 m from `ws_victor_vector_default`, facing `vik-stool` | a host V beyond the 8 m within which its own game starts Viktor's dialogue (research story.md §13.243), in earshot of a conversation at his stool | `pair-listen-vendor`, `pair-listen-guest` (our V) |
| `misty-counter` | -1544.43 1197.09 15.86 -54 | the 2.50 sectors (`task re:sectors -- nodes`): `q001_ws_jackie_at_misty_counter`, facing `ws_misty_default` (-1543.33 1197.88 15.88, 1.35 m) | Misty's counter; her default dialogue's talk choice is out of reach while she meditates for mq033, 3.9 m off and her back to it (research story.md §13.243); 32 m from Viktor's stool, past the 25 m that cut his subphase | `pair-listen-vendor` (the partner, `AWAY_AT`) |
| `wilson-counter` | -1445.17 1311.96 119.07 39 | the 2.50 sectors (`task re:sectors -- nodes --grep gunsmith`): `wat_sm_lch_gunsmith_01` (the static marker of Wilson's dialogue), facing `Wat_lch_gunsmith_01_mp` (-1449.99 1317.98 119.13, 7.7 m) | Wilson's counter in H10's mall, 65 m from `h10`: his dialogue (a quest's: research story.md §13.249) refused on a guest | `pair-listen-vendor` (the partner, `WILSON_AT`) |
| `melee-trainer` | -1430.90 1337.48 119.08 -29 | the 2.51 sectors (`task re:sectors -- nodes --near -1430 1338 40 --grep melee`): 1.4 m in front of `ws_wat_lch_melee_01` (-1430.22 1338.70 119.08, yaw 151), facing it | the Little China melee trainer, his hub's first option his shop ("What've you got on sale?") | `pair-listen-vendor` (the partner, `MELEE_AT`) |
| `kabuki-barman` | -1172.09 1571.04 23.12 8 | the 2.51 sectors (`nodes --grep kab_foodshop_02`): 1.6 m in front of `wat_kab_foodshop_02_ws_lizzies_barman` (-1172.31 1572.62 23.12, yaw -172; its static marker 0.2 m off), facing it | the Kabuki bar's barman (Lizzie's): "[Sit] Hey." his way in, his shop 21.3 "What can I get here?" second on his hub (research story.md §13.436) | `pair-vendors-apart` (the partner, `BARMAN_AT`) |
| `kabuki-netrunner` | -1179.05 2039.01 20.15 -61 | the 2.51 sectors (`nodes --grep kab_netrunner_01`): 1.4 m in front of `wat_kab_netrunner_01_ws_idle` (-1177.83 2039.69 20.15, yaw 119), inside `q305_tr_yoko_shop_interior` | the Kabuki netrunner (Yoko, Phantom Liberty): her conversation a quest's (q305), refused; within the 2.5 m of `vendors::kReach` for the guest's notice | `pair-vendors-apart` (the partner, `YOKO_AT`) |
| `jpn-junk` | -666.59 846.85 19.47 98 | the 2.51 sectors (`nodes --near -666.5 847 4.5`): 1.3 m straight in front of his own spot `wbr_jpn_junk_01_ws` (-667.88 846.67 19.52, yaw -82: against the back wall, the scene's wall lean), facing him, on the clerk's side of the counter (its mesh -665.75 847.13, cash register and lamp on it at x -665.7, top z 20.56); `q105_ws_04c_vendor_shop` (-666.27 846.30) 0.6 m off. His scene (`wbr_jpn_junk_01.scene`) waits for V within 5 m of `#wbr_jpn_junk_01` (pause 37), then its choice 5 is `attachToActor`, shape preset `small` (no custom range), `activationYawLimit` 180 (his front half). The old spot (-664.93 846.71 19.47 107, at the counter's front among `q105_ws_04c_client_f_shop_01`…`03`) was 2.95 m from him, read with `nodes --near -668 852 15` (his static marker `wbr_sm_jpn_junk_01` -668.27 852.09, 5.4 m north of him, his workspot then missing from the cache): no hub there in the plain game nor 1.5 m to either side (instance c, 2026-12-23) | the Japantown junk shop (Jig-Jig Street's sex shop clerk), his hub's first option his shop ("Got anything interesting?") | `pair-vendors-apart` (the partner, `JUNK_AT`, `ZANE_AWAY_AT`) |
| `jpn-junk-2` | -666.50 846.16 19.47 70 | `jpn-junk` 0.7 m to V's left (south), 1.48 m from him, facing him | the same | spare |
| `jpn-junk-3` | -666.69 847.54 19.47 126 | `jpn-junk` 0.7 m to V's right (north), 1.48 m from him, facing him | the same | spare |
| `zane-counter` | -1890.10 79.12 7.70 119 | the 2.51 sectors (`nodes --grep cloth_01`): 1.4 m in front of `cct_dtn_cloth_01_ws` (-1891.32 78.44 7.70, yaw -61, the same as `mq030_ws_zane_tablet`; `cct_sm_dtn_cloth_01` at z 8.93), straight on his front. His scene's choices are `attachToActor`, preset `big`, `activationYawLimit` 360 (any side); his pauses wait for V within 10 m of `#zane` | Zane's shop in Jinguji, his hub's first option his shop on either hub ("Wanna buy some expensive clothes.", "Got anything new on offer?") | `pair-vendors-apart` (the partner, `ZANE_AT`) |
| `zane-counter-2` | -1889.95 78.17 7.70 79 | 1.4 m from `cct_dtn_cloth_01_ws`, 40° to his right of `zane-counter`, facing him | the same | spare |
| `zane-counter-3` | -1890.82 79.75 7.70 159 | 1.4 m from `cct_dtn_cloth_01_ws`, 40° to his left of `zane-counter`, facing him | the same | spare |
| `vik-out` | -1575.89 1227.24 17.01 -84 | the 2.51 sectors' AI spots (`tools/archive/sectors.py` from the archive cache, `worldAISpotNode`): 28.6 m from `loading_conditions_ent_wat_lch_ripperdoc_01` (-1550.20 1238.67 11.52), the street above his clinic | outside Viktor's 25 m; `vik-in` 7.1 m on | `pair-listen-vendor` (`VIK_OUT`) |
| `vik-in` | -1568.79 1228.01 17.64 -84 | the 2.51 sectors' AI spots (`tools/archive/sectors.py` from the archive cache, `worldAISpotNode`): 22.3 m from it | inside his 25 m | `pair-listen-vendor` (`VIK_IN`) |
| `vik-out-2` | -1525.62 1253.85 18.86 134 | the 2.51 sectors' AI spots (`tools/archive/sectors.py` from the archive cache, `worldAISpotNode`): 29.8 m from it, the other side | outside; `vik-in-2` 7.9 m on | `pair-listen-vendor` |
| `vik-in-2` | -1531.38 1248.38 19.09 134 | the 2.51 sectors' AI spots (`tools/archive/sectors.py` from the archive cache, `worldAISpotNode`): 22.5 m from it | inside | `pair-listen-vendor` |
| `barman-out` | -1151.01 1654.45 22.80 174 | the 2.51 sectors' AI spots (`tools/archive/sectors.py` from the archive cache, `worldAISpotNode`): 84.3 m from `loading_conditions_ent_wat_kab_foodshop_02` (-1172.30 1572.89 23.12) | outside the barman's 80 m; `barman-in` 8.0 m on | `pair-vendors-apart` (`BARMAN_OUT`) |
| `barman-in` | -1151.83 1646.53 22.73 174 | the 2.51 sectors' AI spots (`tools/archive/sectors.py` from the archive cache, `worldAISpotNode`): 76.4 m from it | inside his 80 m | `pair-vendors-apart` (`BARMAN_IN`) |
| `barman-out-2` | -1096.49 1610.00 2.43 91 | the 2.51 sectors' AI spots (`tools/archive/sectors.py` from the archive cache, `worldAISpotNode`): 86.9 m from it (a lower level, `generic__stand_vending_machine__use__002`) | outside; `barman-in-2` 11.3 m on | `pair-vendors-apart` |
| `barman-in-2` | -1107.81 1609.79 2.43 91 | the 2.51 sectors' AI spots (`tools/archive/sectors.py` from the archive cache, `worldAISpotNode`): 77.1 m from it | inside | `pair-vendors-apart` |
| `junk-out` | -666.79 951.38 19.90 180 | found in game on 2.51 (instance c, 2026-12-22): teleported 105.5 m out on a ray from `loading_conditions_ent_wbr_jpn_junk_01` (-666.79 845.88 19.46), the settled z read, `test query walk` to 94.5 m in, walked there and back by the pilot (north, Niwaki plaza's side) | outside the junk shop's 100 m (105.5 m); `junk-in` 11.0 m on | `pair-vendors-apart` (`JUNK_OUT`) |
| `junk-in` | -666.79 940.38 20.00 180 | the same walk's end: 94.5 m from it | inside his 100 m | `pair-vendors-apart` (`JUNK_IN`) |
| `junk-out-2` | -592.19 920.48 24.34 135 | found in game on 2.51 (instance c, 2026-12-22): teleported 105.5 m out on a ray from `loading_conditions_ent_wbr_jpn_junk_01` (-666.79 845.88 19.46), the settled z read, `test query walk` to 94.5 m in, walked there and back by the pilot (north-east) | outside (105.5 m); `junk-in-2` 11.0 m on, 3 m down | `pair-vendors-apart` |
| `junk-in-2` | -599.97 912.70 21.42 135 | the same walk's end: 94.5 m from it. Replaced the 2.51 AI spots -610.96 933.88 → -616.70 927.93 (104.2 m → 96.1 m: no walk on the navmesh) and -577.15 792.60 24.94 → -581.47 799.81 24.87 (104.4 m → 97.1 m: V stuck 1.2 m short at -575.2 797.1, something solid on the path; pair-vendors-apart 2026-12-22). | inside | `pair-vendors-apart` |
| `zane-out` | -1854.91 79.92 6.84 98 | the 2.51 sectors' AI spots (`tools/archive/sectors.py` from the archive cache, `worldAISpotNode`): 36.5 m from `cct_dtn_cloth_01_ws` (-1891.32 78.44 7.70) | outside Zane's 30 m, inside his loading entity's 80 m (he spawns as it lands); `zane-in` 11.1 m on | `pair-vendors-apart` (`ZANE_OUT`) |
| `zane-in` | -1865.86 78.39 7.72 98 | the 2.51 sectors' AI spots (`tools/archive/sectors.py` from the archive cache, `worldAISpotNode`): 25.5 m from it | inside his 30 m | `pair-vendors-apart` (`ZANE_IN`) |
| `zane-out-2` | -1860.55 92.34 7.42 146 | the 2.51 sectors' AI spots (`tools/archive/sectors.py` from the archive cache, `worldAISpotNode`): 33.8 m from it | outside; `zane-in-2` 11.5 m on | `pair-vendors-apart` |
| `zane-in-2` | -1866.93 82.78 7.43 146 | the 2.51 sectors' AI spots (`tools/archive/sectors.py` from the archive cache, `worldAISpotNode`): 24.8 m from it | inside | `pair-vendors-apart` |
| `melee-out` | -1389.72 1298.91 119.09 28 | the 2.51 sectors' AI spots (`tools/archive/sectors.py` from the archive cache, `worldAISpotNode`): 56.8 m from `ws_wat_lch_melee_01` (-1430.22 1338.70 119.08), H10's floor | outside the melee trainer's 50 m, inside his loading entity's 100 m; `melee-in` 10.3 m on | `pair-listen-vendor` (`MELEE_OUT`) |
| `melee-in` | -1394.59 1307.97 119.08 28 | the 2.51 sectors' AI spots (`tools/archive/sectors.py` from the archive cache, `worldAISpotNode`): 47.1 m from it | inside his 50 m | `pair-listen-vendor` (`MELEE_IN`) |
| `melee-out-2` | -1402.11 1293.98 119.08 -14 | the 2.51 sectors' AI spots (`tools/archive/sectors.py` from the archive cache, `worldAISpotNode`): 52.8 m from it | outside; `melee-in-2` 9.8 m on | `pair-listen-vendor` |
| `melee-in-2` | -1399.00 1303.00 119.08 -14 | 0.9 m beside a 2.51 AI spot (-1399.74 1303.52, `tools/archive/sectors.py`) that has no floor under it in the collision, on any storey; 47 m from it | inside | `pair-listen-vendor` |
| `h11-basement` | -1390.79 1963.74 -25.02 0 | journal `#lch_01_tr_main_computer_room_001` (gig "Catch a Tyger's Toe"); walkthroughs (Fandom, Fextralife, GameClubz) | Tyger Claws server room, floor -05: 2–4 cameras, a laptop with network access, the lift; hostile unless the gig is done | `breach-guest`, `breach-host`, `comms-network`, `devices-camera`, `devices-camera-friendly` |
| `arasaka-park` | -209.26 -1454.22 7.60 0 | journal `#q112_mp_truck_drive_inside` ("Drive into Arasaka Industrial Park"); players' reports (perimeter turrets, cameras; hostile, empty after "Gimme Danger") | a turret 33 m off, the police's and off (2026-11-21): enough for the hands scenarios; `turret-host` and `turret-guest` need a sentry within 200 m, not seen yet | `turret-guest`, `turret-hands`, `turret-hands-busy`, `turret-host` |
| `drake-ave` | -1608.11 1772.70 18.38 0 | `wat_lch_dataterm_02` (tracker) | an avenue with traffic for police pursuit points (the test field found 0); its turret, 27 m off, is the police's | `police-host-cars`, `police-spare-host`, `turret-friendly` |
| `niwaki-plaza` | -230.49 306.01 29.55 0 | `wbr_hil_dataterm_01`, Gold Niwaki Plaza (tracker) | a plaza, not open ground: a double bench 2 to 4 m north-east of the marker (its sit spots in the sectors), a vendor stall 8 m north | `parity-reach`, `pair-vendors-apart` (our V, `HOST_AT`: 690 m or more from each shop) |
| `dogtown` | -1811.40 -2326.70 40.50 0 | journal `#mq304_mp_wait_wake_spot` (Phantom Liberty, "Wait for the wake": the plaza by Golden Pacific, Dogtown) | inside Dogtown, at street level (untried: `strand where` says) | `strand-dogtown`, `pair-remote-nest` (`SPOT_FROM`) |
| `clouds-locker` | -634.33 807.22 128.25 0 | journal `#mq007_mp_q105_locker` ("Machine Gun", the Clouds locker; the pin's z 129.74, the floor read from the collision; Clouds' reception `#q105_mp_dollhouse_reception` 7.9 m off) | Clouds' weapons check, Jig-Jig Street (untried: `find_spot locker` from here, then its 16 nearest pins) | `hostworld-locker` (`SPOT_FROM`) |
| `race-finish` | -1057.50 1480.81 26.16 -30 | the 2.51 files: the variant `finish_barriers` of `#loc_sq024_watson_racetrack_gameplay` (22 road barriers and their collision about -1047 1499 25.9, off in the world data); ground and sight from `task re:ground` | a Kabuki street, empty until a quest puts the race's barriers up, 21 m ahead (not yet run in game) | `pair-hostworld-nodes` |

Sources: the journal's quest map pins (`journal-quest-data.json`, the RED
modding wiki's export, as `engine/revive.md` §13.110); the fast-travel
points' arrival spots from cadugi/cyberpunk2077-dataterm-tracker
`data/reference.json` (2.50 records and 3263 world sectors, 2026-11-08). No
device placement was read from the archives (no WolvenKit here).

**Sweeps** (`tools/sweep.sh`, `task sweep -- …`): every scenario, or the
NAMEs given, through `tools/scenario.sh` one at a time, into
`.cache/sweeps/YYYYMMDD-HHMMSS/` (`--out DIR`): `results.txt` and each one's
output, `NAME.log`. Build first (`tools/build.sh`, or `tools/remote.sh` and
`TANDEM_PREBUILT=1`, which the sweep passes on).

- **Left out:** the by-hand ones (`# by hand` on line 2, or an expect of
  120 s and more in a file that says "by hand" or "waits for": a person
  does what its notes say; `--by-hand` keeps them) and, without `PILOT=1`,
  the pilot's.
- **The regression set** (`tools/sweep.sh regression`, `task sweep --
regression`): every scenario marked `# regression` (passed in game,
  [coverage.md](coverage.md)), the mock ones split between
  `TANDEM_INSTANCE` (`a`) and `TANDEM_PARTNER` (`c`) side by side, then the
  two games' ones on both (`--instances 1`: one game); a scenario whose
  inputs did not change since its last pass is skipped, and one its golden
  pass proves (Replay-proven, below) (`--no-skip`; a full run at least
  every 7 days). Every sweep notes its passes, with the
  fingerprint of their inputs (`tools/scenario-inputs.py`), in
  `~/.cache/tandem/passes.txt` (`TANDEM_PASSES`): coverage.md, "The
  regression set", with where the time goes. Estimated: about 2.6 h from
  cold (4.3 h on one game, every scenario every time); after one commit,
  about 17 min at the median (none for a change to core or the mock
  player alone, all of it for one to `System.reds` or the plugin's shared
  files); what of each feature needs the game: coverage.md's Game-only.
- **One connection to the game machine** (`tools/game.sh`, `scenario.sh`,
  `sweep.sh`): OpenSSH's multiplexing (`~/.cache/tandem/ssh-%C`, kept
  5 min after its last use) instead of a handshake for each of the hundred
  or so calls a scenario makes; `TANDEM_SSH_MUX=0` turns it off.
- **The game's log, streamed** (`tools/scenario.sh` `mirror`): one
  `tail -F` over that connection per game log (ours, the partner's), from
  the mark on, into `$cache/mirror/`; `since`, `psince` and every check
  read that copy every 0.1 s (`nap`), complete lines only. Was: an ssh
  round trip carrying the whole log since the mark, every 0.5 s per check.
  The copy catches up with the game machine's line count (`synced`,
  `psynced`, 3 s at most) before a check that a line did not come
  (`reject`, `at_most`, the end's checks), before a count a later read
  compares with (`query`'s earlier answers) and before the evidence; a
  stream gone or behind falls back to the remote read. A place in the log is
  its line's number over all its files (`log_look`): the log rotates at
  10 MB, the stream goes on, and a mark counted in the new file pointed at
  the copy's old lines, which answered the next check. The game takes a
  command every frame (`System.reds` `HandleCommand`; was twice a second)
  and `tools/game.sh cmd` sees it taken within 0.05 s (was 0.25 s): by the
  log's `command: …` line, said as the game thread takes it (`cmd_fn`). The
  file gone says nothing: a thread of the plugin's takes it, frozen game or
  not.
  **Not yet run in game** (2026-11-29). A check on a log is
  `since | has ARGS` (`grep -q ARGS` that reads to the end), never
  `| grep -q`: under `pipefail`, a first match more than 64 KiB before the
  end kills the writer (SIGPIPE, status 141) and the check read it as no
  match (travel, three-players, proof-wreck, 2026-12-01). `task
scenarios:check` refuses `| grep -q` outside quotes in the scenarios,
  `scenario.sh`, `game.sh`, `sweep.sh` and `instance.sh`.
- **Waits on events, not times** (2026-11-29; savings estimated from the
  sweeps of 2026-11-29, `.cache/sweeps/`, and the scenarios' own steps,
  **not yet measured**): each removed wait, old and new.

  <!-- prettier-ignore -->
  | Where | Was | Now | Estimated saving |
  | --- | --- | --- | --- |
  | `tandem.cmd` taken (every command and query) | twice a second, then a 0.25 s poll: ~0.35 s mean | every frame, a 0.05 s poll | ~0.3 s × ~10 a scenario (3.4 `cmd`, 0.7 `query`, ~6 of the harness): ~3 s |
  | each check's poll (`expect`, `query`, `await`, the partner's) | 0.5 s, an ssh read of the log since the mark each | 0.1 s on the streamed copy | ~0.3 s × 8.8 `expect` a scenario: ~2.5 s; two queries in a row took 1.4 s median (42 pairs) |
  | `at` | position every 1.5 s, then 3 s | the settle event (≥ 1 s still) | ~3 s × 49 calls |
  | `pat` | position every 1.5 s, then 5 s | the partner's settle event | ~5 s × 53 calls |
  | `play`, `host_world` | 5 s after the teleport | the settle event | ~4 s × 44 calls |
  | `moved` | 7 s, then 5 s after a loading screen | `test query settle`, the event | ~5 s × 2 |
  | after a loading screen (`past_loading`) | `back` polled every 2 s, then 5 s | `back` on the stream; the settle covers the streaming | ~6 s each |
  | the test reset's teleport from elsewhere | 7 s more | none: its `ready` follows 1.5 s still with no tick gap | 7 s each |
  | the test reset itself (`TestReset.reds`) | 3 s at least | 0.5 s when our V stood at the field already | ~1.5 s × every scenario (reset to first step: 5.6 s median, 16 evidence logs) |
  | `game.sh test-reset`, `test choice` answers | polled every 1 s, 0.5 s | 0.2 s, 0.1 s | ~0.5 s a scenario |
  | `partner_join` after `coop leave` | 3 s | the partner's `test query players` until `none` | ~2.5 s a pair |
  | `alone` (a foreign player) | asked every 2 s | at once again, 10 s at most | up to 2 s, rare |
  | the partner's start (sweeps with pairs) | at the first pair's `partner_join`, after ours plays | `sweep.sh` `partner_prep`: in the background as the sweep starts (one game) or once the partner's own slice ends (regression) | its start, 3 to 5 min (290 s in `boss-cerberus`, batch5), once per sweep |
  | a partner that does not start | each pair tried again: ~250 to 377 s each | two failed starts in a row (`TANDEM_PARTNER_STATE`): every later pair fails at once with the reason | ~4 min a pair (batch5: 8 pairs after it) |

  Kept, each guarding an outcome: `teardown`'s 1 s and 2 s of quiet (the
  last session's end lines must not reach the next scenario), the
  partner's 3 s after its arrival (our game's puppet of it catching up:
  `pair-combat-target`, 2026-11-28), `at_most`, `reject` and other
  negative checks. A failed step already ends a scenario at once (`fail`
  exits it); a failing `expect` waits its own timeout, 10 s median (50 of
  79 failures, 830 s of timeouts in all): those timeouts are the
  scenarios' to shorten. In all, about 10 s a scenario (7.5 s of commands,
  polls and the reset; 1.7 s of `at`, `pat`, `play` and `host_world` on
  average): ~40 min over the 249 scenarios of a full sweep on one game
  (of ~4.3 h), about half of it on two, and the partner's start once per
  sweep with pairs. The scenarios' own fixed `pause`
  steps (~420 in 204 files, ~33 min in all: 132 × 3 s, 100 × 2 s, 41 × 5 s,
  38 × 4 s, 23 × 10 s, 12 × 20 s…) are next: each waits for the line or
  query that shows its outcome, or stays with a comment saying why. The
  helpers (`tools/scenario.sh`) ask a check again until it holds, the old
  pause and timeout as the ceiling, failing as the check would:
  `await_value VAR OP WANT SECS WHAT…` (and `await_pvalue`, the partner's)
  for `pause; query; expect_value`, `await_changed VAR BEFORE HOW SECS
WHAT…` for `pause; query; expect_changed`, `await_report SECS REGEX
COMMAND…` (`await_preport`) for `pause; cmd REPORT; expect` when the
  command only reports. A pause before an `expect` of the line goes (the
  expect waits). A pause before a negative check (`reject`, `same`, a value
  that must not change) or a screenshot stays, as short as its outcome
  needs, with a comment.

- **Load Begone** (Nexus 8144, somebody else's mod: never in this repository
  nor our zip) skips the title screen and the loading screen's prompt. Off in
  every run unless `INSTANCE_LOADBEGONE=1`, which needs its zip unpacked in
  `/data/Steam/tandem-instances/loadbegone` (3.5.0 at least on 2.51: 3.4.0
  ends the game); `INSTANCE_LOADBEGONE=0` takes its archive out too. Each
  start and `tools/instance.sh loadbegone NAME say` say which. Its Dogtown
  gate and speed limit, on by default, are off in tests; it turns the game's
  Mod Verification setting off (already off in ours). A scenario that calls
  `menu_up`, `loaded` or `new_game` runs without it always: most players do
  not have it. Tried in game: not yet.
- **A start's time**: `instance.sh load` says `playing (…), N s from its
  launch`; `~/.cache/tandem/run-times.tsv` has each scenario's `start`.
- **Keys an instance waits for** (without Load Begone): an
  exit to the main menu can land on the title screen, "Press Space to
  continue" (`menu_up`, and `cmd` sends a command the title kept again
  after it), and a save loaded from the menu can end on the loading
  screen's prompt (`loaded REGEX SECS`: an `expect` that presses Space every
  12 s until the line comes; a plain `expect` on the Steam game;
  coop-campaign-open's second load waited there, sweep 2026-12-16). The
  12 s is `[unknown]`: not yet run in game.

- **A new game, unattended** (`coop-new-host`, `coop-new-guest`): after
  the co-op menu's pick, `new_game` takes each New Game page with the
  game's defaults through its own controller (`coop newv next`,
  `scripts/tandem/NewGameTest.reds`, on a test game only: `test = on`, which
  only the test roles write and `saves=on` keeps;
  `DIFFICULTY`, `LIFEPATH`, `BODY` pick others), no key; `answer_choices REGEX SECS [CMD…]` takes the first option of
  any dialogue choice up (`test choice`, then F) until the line comes,
  asking CMD again each round when given: a lifepath's opening scene may
  hold the new V, and a call of our own world's quests holds the save
  (`exit-owed`). Both spend the game; saves =
  off keeps the instance's save as it was (the system's `IsSavingLocked`
  answers from the new world's first moment). Not yet run in game.

- **Order** (`--list` prints it): the two games' ones after the others,
  then grouped by `ensure` line, role and
  tandem.ini keys, one game start per group (10 groups for 155 scenarios,
  2026-11-21; alphabetical order restarted the game ~75 times, ~90 s
  each); in a group, those that stop the game at their end (`$game stop`:
  the death screen of `vanish-down`) or spend it (`# spends the game`: a
  change no test reset puts back, `own-hustle-home`'s applied record;
  `tools/scenario.sh` forgets the game's build stamp after it, so the
  next `ensure` restarts it) last; `# runs last` ones after every group.
  `tools/scenario.sh all` runs the same order, by-hand ones included.
- **A limit** per scenario (`--timeout`, default 900 s: `soak-host` takes
  ~600), signalled to its whole process group (subshells, mock players).
- **After a failure**, a game that crashed (`[crash] thread` in the newest
  `red4ext/logs/redgraph-*.log`, or `CrashReporter.exe`) or hangs (the
  newest tandem log does not grow within 20 s of a `coop status` command
  while the game process lives; a game that runs answers it at once), or is
  gone: `tools/game.sh crash-evidence` first (above; `bt.txt` copied into
  the scenario's evidence, REDGraph's lines in `crash.txt`, the output in
  `scenario.log`), then `tools/game.sh stop`; the next `ensure` starts it.
- **A failed scenario that made a co-op menu choice** (`cmd coop join|pick|host|new`):
  the game is stopped (a `harness:` repair). The choice lasts for the
  game's run and no reset takes it back; left, the game kept joining an
  address for every later scenario (rerun 10, 2026-11-21).
- **A failed test reset** (class `reset`) in a game that runs: stopped too
  (a `harness:` repair). What the last one left (an open phone stops the
  tick) would fail every later one; `test reset` closes the phone. So is one
  whose world stands still after its reset (`world_runs`); the partner alone
  when it is the partner's.
- **On several games at once** (`--instances N`, run on instances `a`
  and `b` 2026-11-29): the Steam game and the first N-1 instances of
  `SWEEP_INSTANCES` (default `a b c`, `tools/instance.sh`), each a slice of
  the order in parallel, on its own port and mock players; those that need
  the Steam game (keys, the pilot's, by hand, the port named) stay on it.
  `TANDEM_INSTANCE=NAME` points `tools/game.sh`, `tools/scenario.sh` and a
  one-game sweep at an instance. The instances run beside the Steam game
  only when `tools/game.sh` started it (its record: pid and start time);
  another Steam game is the player's and `tools/instance.sh` refuses. First
  `tools/instance.sh who`: whose each running game is (the Steam game of
  `tools/game.sh`, an instance, or the player's). How, and what is routed:
  `two-instances.md`, "Sweeps on two games".
- **`results.txt`**, a line per scenario, tab-separated: name, `PASS` or
  `FAIL`, seconds, class, the first `FAIL:` line, the evidence folder (and
  the game, with `--instances`). The
  end prints the passes, game starts, `harness:` repairs, and the failures
  grouped by class. `--rerun-failed FILE` runs a results file's failures
  again (in a new folder).
- **When time is short: `--risk`** (`tools/sweep-order.py`): the two games'
  ones first, then by past failures per minute (every worktree's
  `results.txt` of the last 21 days), a game start counted once per role and
  keys; those that did not fail in their last runs (3 at least) after all the
  others. `--risk --list` shows each one's past.
- **Classes**, the first that fits: `abort` (the scripts do not compile:
  the sweep stops), `crash`, `hang` (also a `game thread silent` failure),
  `timeout` (the sweep's limit), `by-hand`, `dns` (a mock player or
  `coop join` given `:27450`, no address: `getent` answered nothing),
  `peer-args` (the mock player's log: `needs a value`, `usage:`),
  `referee`, `threads` (a hook beside the script tick), `degraded` (the
  game ran on a lesser path the scenario did not declare: `degradations.md`),
  `reset` (not in
  the test state), `launch` (`ensure` failed), `recording` (one the
  scenario replays is of another build: recordings.md), `pilot`, `staging` (its test was never
  reached: run once more at once, `NAME.staging.log` the first try, named
  in the result and at the end, passed or not, and no pass noted for a later skip;
  `SWEEP_STAGING_TRIES=1`: not), `location` (the
  game's log says the spot lacks what the scenario needs:
  `no turret within 60 m`, `interact look: nothing there`), `wording` (an expect timed out, and a line beginning as
  its pattern does, its text up to the first regex sign, 8 characters at
  least, is there: reworded, or other values), `missing` (no such line at
  all), `unexpected` (a `reject`), `command` (a `cmd` not taken), `misses` (`TANDEM_GO_ON`), `other`.

**Where the minutes go.** Every run ends with `time: before, reset, start,
join, staging, test, end` in seconds (`tools/scenario.sh`, `in_phase`;
kept in `~/.cache/tandem/run-times.tsv`), every list and sweep with
`== tested: …`, the test's own seconds over the machine's. The number to
raise: 6 % on 2026-12-23 (31 takes in 113 min: 37 min between runs, a pair of
starts 5 to 6 min, of a run's median 125 s the test 17 s). What
helps:

- `staged` in a scenario, once each V stands where it should and the target
  is there (`stands ours|partner SPOT [METRES] [DEGREES]` reads a V's place
  back; `aim_at_partner ours|partner [NAME]` turns a V's view to the other's
  chest, within 3 degrees): a failure before it is `STAGING FAILED` (not passed, and told from
  the test's; a start, a reset or a join that fails is always `FAILED`: our
  mod does those), and its seconds are not the test's.
- `happened N WHAT` in a scenario: the occasion it judges came, N times ("4
  nodes that differed", "17 shots fired at it"). The PASS line and the
  sweep's `results.txt` repeat it; 0, or a count never reached, is no verdict
  (`STAGING FAILED`), never a pass; after a miss it is a failure all the
  same. Count the occasion, never the effect: 0 "nodes switched" would call a
  fault of the mod the staging's, so the effect has an `expect` of its own
  (no occasion: no verdict; an occasion without the effect: a failure). Nor
  count what our own command says as it asks for a thing the game shows:
  "1 tutorial shown" was said with no popup up (2026-12-24). Wait for the
  game's own sign of it, then count. A pass without one
  says "its subject is not counted". (2026-12-24: one passed on 0 switched,
  one on a blocked view.) `task scenarios:check` warns about a scenario
  without it; `tools/scenarios-happened.known` holds the older ones and only
  shrinks.
- `TANDEM_GO_ON=1` for a run in game: a check that does not hold is a `MISS`,
  written down with both games' logs and pictures (`miss-N*` in the
  evidence), and the scenario goes on; it fails at its end with the list
  (`misses.txt`, its `FAIL:` line, the last line, the sweep's class
  `misses`). `soft CHECK…` in a scenario does so for one check in every run.
  Still a stop: the staging's checks, one without which the rest means
  nothing (`hard_miss` in `tools/scenario.sh`: no session, no body), a game
  that takes no command, a scenario's own `fail`, the ninth miss. (Round 1,
  2026-12-24: five of eight stops were a wrong expectation.) Read the list
  from its first miss: one takes some seconds (the pictures, the question
  whether the game lives), which can cost the next short wait. Not for a
  check inside `$( … )`: its `MISS` line would go into the variable.
- `at` and `pat` make a teleport that did not hold again, twice at most (the
  ground not streamed in yet); the same landing twice is a bad spot and
  fails at once, and one the landing guard gave up on (`landing lost`) is
  the mod's failure: `FAILED`, never made again. A landing over 3 m
  lower than asked is elsewhere too (a V under the map); `at SPOT lower`,
  `pat SPOT lower`: where the ground's height is not known.
- **Fewer game starts**: `ensure` says why it starts a game (`game: starting:
  the role: host -> join`), the sweep counts the reasons at its end (`==
  starts: 3 the role: host -> join`) and, with `SWEEP_RUNNING_FIRST=1`,
  begins with the role and keys the game already runs as. 32 % of the game time of 2026-12-24 to 26 was starts
  (297, median 105 s), over half of them for another role or other keys. One
  list in one sweep: the rerun of 12-25, cut in blocks of 12 with the games
  stopped between, took 42 starts for 18 groups.
- The partner of a two-game scenario leaves, is reset and goes to the test
  field while our game resets (`partner_early`), so its join arrives at once;
  anything not done there is done as before in `partner_join`.
- The mock player must be of the DLL's build (`mock_fits`, before the first
  mock starts): the version in `build/linux/peer/tandem-peer` against the
  game log's `tandem VERSION loaded`. Refused, `STAGING FAILED` with both
  versions, when `core/` or `vendor/` differs between the two commits, when
  `peer/` does and the mock's is not the later, or when a commit is not
  known here; a difference in scripts, docs or `plugin/` alone passes.
  Changes built before their commit do not show. `# mock of another build`
  in a scenario turns it off.
- `tests/tools_scenario.sh` runs these steps on folders that answer as
  games do: CI's job "harness (stand-in games)", when `tools/` or it
  changed. Only there: elsewhere it refuses before it starts anything (exit
  78), unless `TANDEM_HARNESS_TEST_BESIDE_GAMES=1` is set on purpose, on a
  machine none of our games is played from.

**Traps** (`tools/scenarios-traps.py`, in `task scenarios:check` and CI):
what shellcheck does not see and a run on the game machine paid for.
Refused in a scenario: a two-game helper
without `# needs two games` in the file itself; no `ensure ROLE` that
`repair` can find (`ensure_of`); the game's log read from its first line
(`run_lines` is the whole run's, rotated files too, for what is said once a
run); a wait of 2 s or more that does not say why no condition is waited
for; a loop over a log's lines that holds every check (nothing to loop
over: it passes). In the harness's scripts too: two globs in one command
over ssh, an unquoted `$list` there (the game machine's shell is zsh: a
glob that matches nothing cancels the command, `$list` is one word), a loop
with no limit. `# harness: TRAP: why` on or above the line keeps one that
is right; `tools/scenarios-traps.known` holds the older ones and only
shrinks. `pnear` names the other device of the kind that stayed the
nearest when it fails.

**Was it ever said?** (`tools/scenarios-seen.py [NAME…|--all]`, warnings
only, in `task scenarios:check` for the scenarios a branch changes): the
awaited lines (`expect…`, `await…`) that none of the logs kept on this machine
holds (`.cache/scenarios/*/*.log` of every worktree). New, or never said: read
the source line that says it before a run in game rests on it. What was found
stays found (`~/.cache/tandem/lines-seen.json`); CI keeps no logs and runs the
tool's test alone.

**Log patterns** (`tools/scenarios-patterns.py`, in `task scenarios:check`
and CI): a reworded log line leaves its scenarios waiting for a
line that never comes. Each `expect`, `reject`, `at_most` and `since | grep` (`has`)
pattern (and each `query`'s answer) must be able to match a line of the game's log (a partner
game's `expect_partner`, `reject_partner` and `pquery` too), each `expect_peer`,
`expect_peer2` and `reject_peer` one of the mock player's. The lines are
formats collected from the sources: the scripts' string expressions (behind
`[script] `) and `Log*`/`Once` arguments, every `std::format`-style call
and literal of `plugin/src`, `core/` and `peer/`, the co-op notices
(`coop notice: <English text> [<key>]`). Values are followed where they are
plain (ternaries, locals and fields with their `+=`, parameters from their
callers, our functions' returns (`Class.Func(...)`: that class's; a
parameter: what this call gives it), a native's C++ returns, the Text.reds
text of the key a `TandemText` call names (any key's when the key is not
plain), a C++ struct's text field declared by one struct only, a script object's String field
(what any script gives a field of that name), `{}`
arguments (of a format passed in, each text it can be)) and typed as printed: a script Float is `60.000000`, `{:.0f}`
digits. Any other value stands for at most three words, none ending with a
colon (a line's last one, any number): a value never holds the `subsystem: `
a pattern begins with. A long value is
written once and shared by all that hold it, never cut: a value holds every
text it can be, however many Text.reds has. A pattern matched only by a line
whose values can be any text (words and `: ` run on), its own text without
the words the pattern's topic begins with, is unproven, said as such
(`nothing after …:` answered release-protocol's refusals). Pattern and format become automata and their product is searched.
A finding names the formats nearest to the pattern; `-v` shows which format
answers each pattern. The formats, and the scenarios that passed against them,
are kept in `~/.cache/tandem/patterns` under a hash of the tool, Python's
version and every source: a run looks only at the scenarios changed since,
at all of them once a source is (`TANDEM_CHECKS=always`: whatever is kept;
`tests/tools_scenarios_patterns.sh`). It misses a wrong pattern that some line's
free values can spell (`devices: hacked at [0-9]+ parsecs`, a second
alternative of plain words: both pass). It catches the rewordings and the Float formatting
that failed scenarios in game, not a changed order of events (`0 -> 3`
logged as `0 -> 1 -> 3`). Each alternative of a pattern (`a|b`, or one
group of them) is checked alone. A pattern that reads as the other
program's line (the longest piece of its words, records' names out, found
whole in a line only the other side writes, 6 letters more than in any of
its own side's and most of that line's text) is refused unless a line of
its own side with its topic (`devices: `) gives it: coop-host-id awaited
the game's `joined (player` in the mock's log. A pattern matched only by a
line of another topic, while the closest line of its own topic cannot give
it even with every untyped value any words, is refused too. `# patterns:
WHY` in the comments right above a pattern excuses both (a value the
collector does not follow), and, when no line gives it, takes a line of its
topic with every value any words (a guest's refusal, the host's words come
over the wire).

**Queries** (`scripts/tandem/TestQuery.reds`, solo or in a session): a
line our code logs says it did something, not that the game's state
changed (every NPC shot at a guest missed for days, 2026-11-21, while
`npcs-shoot-guest` passed). `cmd test query WHAT [ARGS]` reads the game's
own systems and logs `test query: WHAT ARGS = VALUE` (`none`: nothing to
read):

<!-- prettier-ignore -->
| Query | Value |
| --- | --- |
| `health [points]` | our V's health, percent (`StatPoolsSystem`, 2 decimals); `points`: in health points; the percent starts the watch `health low` reads |
| `stamina` | our V's stamina, percent (2 decimals) |
| `walk X Y Z` | the game's human navmesh walk from our V to there (`CalculatePathOnlyHumanNavmesh`): its points `X Y Z\|X Y Z\|…`, our V's spot first; `none`: no walk. `tools/scenario.sh` `pwalk TO` makes it the pilot's `walk` steps (a stuck walk fails, saying where); its reach is some 25 m (about 63 points, round 141440). `pcross OUT IN…` puts the partner's V at OUT, a few metres outside a side character's gate, and walks it to IN, inside (the next pair when there is no walk; it replaced `pwalk_in TO OUT…`, a walk from past a whole gate, 47 to 113 m: none) |
| `busy` | `workspot W tier T`: our V held by a workspot (`1`: a stool, a bench, a vehicle's seat) and its scene tier (`PlayerPuppet.GetSceneTier`; 2 to 5 a conversation or a scene, 6 swimming). `tools/scenario.sh` `pfree SECS WHAT` waits until neither holds it (`pbusy`: why), and `pwalk` fails on either after 10 s: a walk from a seat or a scene never moves V (pair-vendors-apart 2026-12-22, teleported off the barman's stool) |
| `selected` | the dialogue option the cursor is on, 0 first across the hubs as `test choice` lists them |
| `restrictions` | what blocks our V's menus and phone: `BlockAllMenu N, NoPhone N, phone view V` (stacks; `UI_ComDevice.PhoneVisibility`, 2 forced hidden) |
| `dilation` | `yes` while time dilation is on in our game (a Sandevistan, a deflect's bullet time), else `no` |
| `world` | `running`, or `paused`: asked from the frame while our tick stands still (Pause.reds, `command (world paused)`) or the time system paused |
| `health low` | the lowest our V's health went since the last `health`, read every tick: a hit's dip that regeneration fills within a second (a 10-physical hit is ~1 point through armour) |
| `item RECORD` | its count in our inventory, every stack (`TransactionSystem`) |
| `money` | our eddies |
| `xp`, `cred` | all the level XP, or street cred, our V ever earned |
| `fact NAME` | the quest fact's value (`QuestsSystem`, 0: never set) |
| `journal PATH [CLASS]` | the entry's state (`JournalManager`: `Inactive`, `Active`, `Succeeded`…) |
| `position` | our V's X Y Z |
| `vstate` | our V's vehicle state (`gamePSMVehicle`: 0 on foot, 1 driving, 3 a passenger, 2 and 6 seated combat) |
| `drawn` | the first remote player's puppet: `shown`, or `hidden` for any reason (`TandemVisibility`) |
| `optics head` | the head of the partner whose eyes we look through: `hidden N still shown M NAMES` (`Optics.reds`; `none`: no look) |
| `mounted [player N \| puppet]` | `RECORD SLOT ENTITYHASH` of the vehicle our V (player N's puppet, the first remote player's) is mounted in (`MountingFacility`) |
| `held [player N \| puppet]` | `RIGHT LEFT HOW`: the records in the right and left hand slots of our V (player N's puppet, the first remote player's; `none`: empty; `TransactionSystem`) and `dual` when the game dual wields them (our V: its state machine's `IsDualWielding`; a puppet: two weapons in hand, both tagged `DualWield`), else `single` |
| `npc ID health` | a shared NPC's health, percent: our own NPC or our proxy |
| `npc ID hurt` | the share of its health our V's hits took, percent |
| `npc ID bounty` | the street cred the game drew for it |
| `npc ID position` | where it stands here, our own or our proxy: X Y Z (2 decimals) |
| `wanted` | our V's wanted level, 0..5 (`PreventionSystem.GetHeatStageAsInt`) |
| `attitude group NAME` | `V a/b puppet c/d`: the group's relation to V's group / V's to it, then to the first puppet's group / its to it (`AttitudeSystem.GetAttitudeRelation`, the group table; 0 friendly, 1 neutral, 2 hostile) |
| `attitude npc ID\|fresh\|nearest` | the same between agents (`GameObject.GetAttitudeBetween`), then the NPC's group: a shared NPC's id, the last NPC that came into the world beside a puppet, or the nearest to our V within 60 m |
| `attitude fresh` | `N same M differ`: the NPCs that came into the world beside a puppet, by what the engine's relations alone gave it next to V's, before any copy (`Attitudes.reds`) |
| `threat puppet` | the largest threat value an NPC we run near our V holds on the first remote player's puppet (`TargetTrackerComponent`) |
| `paint [puppet]` | the custom paint the car's own state says (`VehicleComponentPS`): our V's car (the one it sits in, else its last), or the first remote player's car copy: `stock`, `primary R,G,B [secondary R,G,B] [lights HUE]`, `unique RECORD` |
| `car marks` | the shared vehicles another player's quickhack is marked on now (their traffic ids; `Hacks.reds`), or `none` |
| `device KIND WHAT` | the nearest device of KIND within 40 m: `attitude` (to our V: `friendly`, `neutral`, `hostile`), `puppet` (to the first puppet), `target` (what it follows: `none`, `V`, `puppet`, `other`), `alarm` (its security system: `SAFE`, `ALERTED`, `COMBAT`), `mark` (the player whose hack is marked on it; 0: none) |
| `nameplate [path\|apart] [player N]` | the first remote player's nameplate (player N's) on the HUD's last tick (`PartyHud.reds`): `engine X Y of W x H, within B, in screen B, uv U V, distance D (ours M m), slot 'S', told N times; ours X Y, in view B; apart A units (P px, Q % of the height), plate on\|off` (the engine's screen projection in the HUD's units beside our own projection of the same tick), or `script X Y of W x H px, in view B, plate on\|off`; `path`: `engine` or `script`; `apart`: Q alone |
| `nameplate car [player N]` | a seated partner's plate against the car it is in, `plate on\|off, B m beside and O m over its car, P px a metre`, measured in the picture from the car's place on the ground |
| `players` | the session's other players, `ID NAME` each (`, ` between); `none` alone or out of a session |
| `upload` | the upload on our V (an NPC's hack or trace), percent of its `QuickHackUpload` pool (`none`: no upload) |

`cmd parity [M]` (`Parity.reds`, through the same dispatch) dumps
everything readable within M m of every V the game draws, for
`tools/world-compare.py` to compare two games (`parity.md`, "The checker").

In a scenario: `query VAR WHAT [ARGS]` asks, waits 10 s for this answer
and sets VAR; `expect_value V OP W` (OP `=`, `!=`, `~` an ERE, `<`, `<=`,
`>`, `>=` as numbers); `expect_changed BEFORE AFTER HOW` (HOW `down`, `up`,
`same`, `changed`, or `N`/`+N`/`-N`, the exact difference). E.g.
`query before health` … `query after health`, `expect_changed "$before"
"$after" down`. `task scenarios:check` refuses a query the scripts do not
answer, an unknown operator or change, a compared variable the scenario
never sets, and a VAR that is one of the harness's own (`$out`). A record
in a game's log line is its name from our own table (`TandemNames.Of`,
mod-compat.md, "Record names"), the same with or without CET:
`task scenarios:check` (`tools/record-names.py scenarios`) refuses a
record a scenario names that the table lacks (`python3
tools/record-names.py write` adds it; a group, `_2_(Parry)?Deflect`, names
each spelling) and a wildcard record (`Vehicle\.[A-Za-z0-9_]+`, or any
namespace: `[A-Za-z_]+\.[A-Za-z_0-9]+`, `[A-Za-z0-9_.]+`), which an unnamed
record's id (`<TDBID:XXXXXXXX:XX>`) would not match: `$VEHICLE` and
`$RECORD` take either. The
scenarios that assert effects so: `npcs-shoot-guest`,
`combat-friendly-fire(-off)` (health), `npcs-hurt-guest`,
`combat-melee-guest` (`health` before the host's first hit, then `health
low`), `revive-game`,
`prompts-game`, `prompts-revive`, `prompts-drawn` (`prompt`: which way a
body's prompts go, `prompts.md`),
`revive-peer` (health after the revive), `trade-peer`, `phone-trade` (item
counts, money unchanged; the mock player keeps no inventory: its `applied`
line is its side), `story-guest` (the reward's money), `drive`, `ride`
(mounted, seat, the same car).

**Launches** (`tools/game.sh launches [N]`, default 5): the cheap crash
check, the first thing to run after a script or plugin change that touches
wraps. Each launch starts the game through Steam with the role's
`tandem.ini` as it is and ends on tandem's `] playing` (the save loaded;
20 s more, then fine), on a crash (REDGraph's `[crash] thread` line in
`red4ext/logs/redgraph-*.log`, or `CrashReporter.exe`), or after 240 s
(neither: the menus were not passed); the game is killed each time. It
prints `N launches, C crashes (…)` and fails unless C is 0 and one
played. Wraps that changed script state on job threads while the save
loaded crashed 5 launches in 6, and 0 in 7 without them (2026-11-20). It
also fails, naming them, when a launch's log has a `threads: hook … ran
beside the script tick` line (below).

**The record watch** (`plugin/src/engine/record_watch.cpp`, a test game:
`test = on`): once a second, session or not, `record watch, NAME: strong S
weak W, …` for a few TweakDB records (`Items.Preset_Pulsar_Neon`,
`Items.Preset_Unity_Default`, up to eight with `cmd record watch RECORD`;
`npc hostile weapons` adds the test gangers' guns), read where TweakDB
keeps their handles, never copied. TweakDB holds each record for the whole game: a strong count
that sinks is a reference released that was never taken (the crash of
2026-12-23, research re.md §13.406). A record left with none logs a
warning (`… no strong reference left (destroyed)`). `record-drain` reads it
through the evening's fight in three parts, each until 8 minutes had both
guns firing (20 at most, `DRAIN_MIN`), in this order: our V with no session
(`npc hostile` works solo for it), the mock guest's puppet (`npc hostile
puppets`), our V hosted. Four gangers fire at one target, one with Pulsar
Neon and three with their own Saratoga Neon (`npc hostile arm !RECORD -`:
`-` leaves a ganger its gun, `!` takes every other weapon from the one
given RECORD, which changed back to its own 20 times in 11 minutes before;
given back if gone anyway, read every 30 s, the re-armings in the
verdict): spawned, turned to their target and
told of it (`npc hostile wake`: they spawn with V's facing, their backs to
it; no combat target within 12 s is `STAGING FAILED`, as is a mock guest of
another release, a puppet never spawned or a guest gone; the verdict names the
guest's version). The target's
last-shot field makes two records' strong counts flip between two states
at a flat sum; `tools/record-transfers.py --gun RECORD RUN.txt` counts the lasting
transfers (the pair of states shifted by one for good, the sum flat, the
losing record's weak count not lower: a ganger changing guns drops both)
and the minutes watched (two records flipping, nothing else moving), the
flips a minute and the minutes with two guns firing (the armed gun's
record and another's weak counts changing while their strong counts hold:
their shots in flight; still in the control, a minute armed with no
target before the wake, or that sign proves nothing; it shows a gun in use,
not whom it hit: with the shooter-record fix nothing traces that at our V,
and at the puppet the shots the host announced, by gun, are a second sign,
in the verdict). A part races (one transfer or more), has none (8
minutes with both guns firing, and none in 8 minutes watched: at the 4 in
7.7 minutes seen at V hosted on 2026-12-24, a 2 % chance; or under one
flip a minute of that fire: the field left alone), or is unmeasured, never
a pass; the rule is fixed before the
deciding runs; the baselines between cycles are logged, not judged (dropped
guns going when the game clears them and gangers changing guns move
them; `npc hostile kill`, their guns dropped, is no longer in the run).
`npc hostile weapons` also names the gun each target's
TargetShootComponent last took. Two results: `record-drain races:` (the
game's own, only in a session, none in any part, or not decided; a race
fails the run so that its evidence stays) and `record-drain crash:`; a
clean run does not show the crash gone. A crash leaves the counts so far
(`run-LABEL.txt`) and the engine's dumps since its start
(`crash-dumps.txt`, by `tools/game.sh crash-dumps`; none found: said so)
in its evidence. Run it by `tools/sweep.sh --timeout 3600 record-drain`.
`record-clear` stages the gangers round after round (`CLEAR_ROUNDS` 20)
and deletes the four (`npc hostile clear`, where run A died on
2026-12-24), with no session, hosted or at the mock guest's puppet
(`CLEAR_AT`: solo, host, puppet), one case a run (`CLEAR_CASE`): `fire`
(`CLEAR_FIGHT` 60 s of fire, deleted while they fire), `still` (armed, no
target, `CLEAR_STILL` 5 s), `bare` (spawned and deleted), `stand` (as
`fire`, spawned once and never deleted between rounds); `CLEAR_ARM=no`
gives no gun. The gangers' own record is watched too (`CLEAR_CHARACTER`).
Each round's lines: how many had V as combat target, which guns fired,
the clear's time and thread, its transfers (`tools/record-transfers.py`
on its readings), and the watched records' strong counts (their sum and
each) before the spawn, after it, after arming (and around each re-arm),
before the clear and 10 s after; the run's transfers at its end. A round
fails on a watched strong count under 2 or over 1000 (a record destroyed:
freed memory reads anything), on a gun's count after the clear not as after
the round before (hosted; solo, our V's last-shot field moves one, said
only, as a gun none of the four held, the street's:
`tools/record-clear-judge.py`), and, with fire, when the Pulsar or no other gun fired; at the
puppet a round with under 20 shots announced at it is unmeasured. At the
first command not taken it keeps the game, takes `tools/game.sh bt`, then
its process state (state, CPU over 2 s, threads); run it by
`tools/scenario.sh record-clear` (a sweep restarts the game).

**The thread probe** (`plugin/src/threads.hpp`): whether the hooks of
`tools/scripts-threads.known` run beside the script tick. Each starts with
`TandemNative.HookRan(n"File.Class.Method");` (`.2`: a second overload;
`task threads:check` refuses a listed hook without it, and the call anywhere
but first in a function of that name). `TandemSystem.OnTick` is bracketed by
`TandemNative.ScriptTickBegin()` and `ScriptTickEnd()`, which hold the
ticking thread in an atomic (0 between ticks). A hook's call is, by that
atomic at the moment it begins:

- **beside** the tick: on another thread while a tick runs. Two threads in
  script state at once, what corrupted the heap on 2026-11-20: unsafe.
- **inside** the tick: on the tick's own thread while it runs (called from
  something the tick did): safe.
- **between** ticks: no tick runs. Not judged: the game's own scripts may
  run then (a save's load, before the first tick), and a hook that
  began just before a tick and still runs when it starts is missed.

The thread ids alone say nothing: on anya (2.50, 2026-11-21) the tick
itself runs on the job workers and changes thread at any time. In the
game's log:

- `threads: hook NAME ran beside the script tick (thread A, the tick on B)`:
  a warning, once per hook and launch, written from that thread at once.
  `tools/game.sh launches`, `threads` and every scenario fail on it (a
  scenario reads its log from its first mark, before the test reset,
  whatever marks it sets after).
- `threads: N hooks beside the script tick: A×12, B×3` (calls so far): every
  60 s when one ran since the last, at a session's end and on
  `tools/game.sh threads` (`cmd threads`, then the newest log's `threads:`
  lines; exit 1 on a hook beside the tick; works after the game has quit
  too), followed there by `threads: N hooks only inside the script tick:
C×40, …`, `threads: N hooks between ticks, never beside one: D×7, …` (the
  calls between ticks) and `threads: N script ticks, on thread B last, it
changed thread M times`.
- `threads: the script tick runs on thread A, the frame update on B`, once
  per world (`: not the same` when they differ), and `the script tick moved
from thread A to B` the first time it moves: facts, not findings.
- `N hook calls before the first script tick (between ticks)`: the load
  before the first tick.
- `N hook calls beside a tick that never ended, not judged`: a tick marked
  begun 5 s ago and not ended (a script that stopped halfway); `a script
tick began on thread A while one ran on thread B` (a warning, once) and
  `N script ticks began while another ran`: two ticks at once.

Reading a played session (`tools/game.sh threads` at its end):

- a hook **beside the script tick**: rework it to the queue pattern (it only
  reads, calls the wrapped method and enqueues, `TandemStreaming.QueueStreamed`
  or a native of its own; its system acts on the tick), drop its `HookRan`
  and its line of `.known`;
- a hook **only inside the script tick**, with a count that shows the
  session exercised it (a fight for the NPC hooks, a drive, the menus), over
  a whole session: it may take the opt-out above it,
  `// game thread only: seen inside the script tick only, <date>`, and lose
  its `HookRan` and its line of `.known`. One clean session is evidence, not
  proof: the hooks per NPC, vehicle or projectile also want a session with
  many of them at once;
- a hook **between ticks, never beside one**: not proven either way; it
  stays listed (a session that runs it while ticks run, or a rework,
  decides);
- a hook in **none** of the lists never ran: it stays listed.

`tandem-peer` modes (in every one the referee checks what the others send,
`sim.md`; a `referee:` line fails any scenario):

- **mirror** — copies your V back as a second player, offset and optionally
  delayed: your own movements on a puppet, through the whole network path.
  The main tool for puppet, animation and vehicle sync.
- **ghost** — circles around your V at walking speed.
- **front** — stands 3 m in front of your V, facing it, and echoes your
  look, held weapon (unless it holds its own: `--hold`, `--held-record`,
  `--strike blade`), shots, pose (with `--pose FILE`, a recorded pose).
- **drive** — drives a car (`--vehicle RECORD`) in circles around your V:
  tests the copy of a remote player's car, its seated driver and its motion
  without anyone driving. `--radio STATION` (0–13, a station name, or
  `off`) plays that station on its radio: sent at the wheel and again when
  your V gets in (`tools/game.sh cmd vehicle ride`). `--paint
RRGGBB[,RRGGBB][@HUE]` gives the car a custom paint (`CarPaint`: its
  colour, a second one, its lights' hue), `--paint-off-at S` takes it off
  S seconds after the seat (scenario `paint`). `--drive-through` drives
  back and forth through your V instead (25 m each way, 12 m/s): the copy
  runs into it on every pass.
- **drive --seat SLOT** — the same car, but the mock player rides in SLOT
  while "an AI" drives it (a `Ride`); `--scene` makes it a story scene's
  (as host: guests near it get a free seat), `--scene-seconds N` a plain
  ride again after N seconds (a shooting section, `scene-ride-combat`);
  `--driver-npc RECORD` (host)
  puts an NPC at the wheel (`NpcSeat`). Scenarios `ride`, `scene-ride`;
  with a two-seat car (`--vehicle Vehicle.v_sport2_porsche_911turbo`, the
  NPC driving, the mock player beside it) `scene-ride-full` and
  `scene-ride-follow`. As a guest, `--ride-along` answers a scene ride
  with seats by riding along (`Transit` `Along`, out beside it at the
  end): an older game's carry, which no game sends since 2026-11-27 and
  the others no longer hide a puppet for.
- **metro** — stands beside your V, then rides the NCART (`--metro-at`,
  `--metro-for`): a straight line 8 m up at 20 m/s, skipping (ten times
  faster) for 3 s halfway, then off at the end. Scenario `metro`.
- **region** — a player with a region of its own (`regions.md`): it
  stands `--region-far M` (default 1000) from your V, or around
  `--region-at X,Y,Z`, with `--region-npcs N` (default 3) NPCs of
  `--region-record R` it runs itself (announced, moved, hurt by your hits,
  killed); it walks up to your V at `--region-walk-at S` (default 10; -1:
  stays away) and off again at `--region-leave-at S` (default -1: never),
  leaving its NPCs with you, at `--region-speed` m/s (default 25). It gives
  and takes NPCs as a game would and logs every step (`region: …`).
  `--region-cars N` runs N world vehicles of its own round its V (of
  `--traffic-vehicle`, announced once it owns its area, `traffic.md`), on
  its far side from the other V (none parked within `kHandoverClear` of
  it, which would never be handed over), left behind with the NPCs; `--region-driver` seats its last NPC at the wheel of
  the first, `--region-chase` has that one chase the first player it meets.
  It gives and takes vehicles as a game would (`street: …`).
  `--region-placed HEX` says its NPCs are placed in the world (static
  entity ids HEX, HEX+1…: `NpcPlaced`), `--region-kill-at S` has its own V
  kill its first NPC S seconds in: a placed one goes into the session's
  death ledger (`ledger: …`, `regions.md` §14). `--region-npc-strike S`
  has its first NPC strike the nearest NPC another game runs S seconds in,
  then every 2 s (an NPC's strike, 30 damage: `combat.md`, "Hits between
  NPCs"); an NPC's strike on one of its own is logged as such and credits
  no player.
  Scenarios `regions-apart`, `regions-meet`, `regions-npc-fight`, `regions-vanish`,
  `wheels-guest-area`, `ledger-guest`; two of them meet in `tests/peer_regions.sh`.
- **course** — runs a scripted course ahead of your V with every way a V
  moves, each with the state machine's own values: jumps, a double jump, a
  1.5 m ledge climb, a drop, a 4 m ladder, swimming and diving, an
  elevator, a sprint, slide and dodge, then back to the start (a teleport).
  Heights are relative to where your V stood, so the puppet floats where
  the ground differs: it tests placement, not looks.
- **path** — `--save-path FILE` (any mode) saves the states it hears, your
  V's moves; `--mode path --path FILE [--offset X,Y,Z]` replays them in a
  loop: your own jumps, ladders and swims on the puppet, over the same
  ground.
- **idle** — connects and reports.
- **sim** — `tandem-peer sim --role host|join --persona P --seed N
--minutes M`: a simulated second game that plays (`sim.md`); `sim-fuzz`
  runs simulated games against each other. Scenarios `soak-guest`,
  `soak-host`.
- **watch** — follows the other V 30 m under it (or `--offset`): the
  unseen guest of `--record-session` (`recordings.md`).
- **play** — `--play FILE` replays a real V's play (a gameplay recording,
  `recordings.md`) as the mock player's own V, at its recorded positions: the
  puppet walks the real ground, drives real roads, fights where it
  fought. It overrides `--mode`'s motion (and `--body`: the recording's);
  a missing FILE leaves the mode to run. `--play-loop` starts it again at
  its end, `--play-offset X,Y,Z` moves it. `tandem-peer play-info FILE`
  says what a recording holds and where it starts.
- `--relay HOST[:PORT]` (any mode): as host, also reachable through that
  relay (`--relay-token` if it needs one), logging `join code K7Q-2M9`; as
  guest, `join --code K7Q-2M9 --relay …` joins by code, and `join ADDRESS
--code … --relay …` tries ADDRESS first (`tests/relay_loopback.sh`).
  `--host-key HEX` (32 hex digits; host, with `--relay`): binds that host
  ID on the relay and tells it to guests (`HostCard`), logging `host ID
HEX (open to a join by it)`; `--host-invite`: bound, not open to a join
  by it (relay.md, "Host IDs"; scenario `coop-host-id`). `join --host-id HEX
--relay …`: a past guest that knows the ID and has no code
  (`pair-invite-back`: refused).
- `--protocol N` (any mode): a game of another release: its Hello says
  protocol N (`Identity::protocol`), and as a host it takes only guests of
  N; `--hello-layout old` lays its Hello out as protocol 6's, which no later
  host decodes (it reads the version alone, `PeekHelloVersion`). Refused in
  words both ways.
- **story** (milestone 6): `host --story FILE` plays a scripted host story
  (journal snapshot and changes, tracked entry, call phases, lines, hubs, a
  pick, scene tiers, a reward, the host's V in another world with `world
PLACE [moved] [settled]`, its body held where the mock player was;
  `tools/scenarios/story-host.story`, `story-worlds.story`); as a
  guest, `--answer N`, `--reply HASH`, `--suggest N`, `--hover N` act on
  the host's calls, texts and hubs, and every story message heard is
  logged.
  `host --restrict REC[,REC]` (`--restrict-at S`, default 2; `--restrict-for
S`, lifted after S, default never; or the story verb `restrict
REC[,REC]|off`): the host's story restrictions on its V, which a guest in
  its moment wears (`story.md`, "Restrictions"). The story verb `moment on|off`
  (`moment on [watch] [TIER]`): the host's V in a scripted moment
  (`kStoryMoment`, its tier TIER), one to watch with `watch`
  (`kStoryWatch`); with `camera
on` its camera's views go out, scene or not, for a guest to spectate
  (`story.md`, "Spectating"; `tools/scenarios/spectate-guest.story`).
- **quickhacks**: `join --hack-npcs N` uploads `--hack-action` on one of
  the host's NPCs every N s (1.5 s) and then lands `--hack-effect`
  (with `--hit-record REC`, on the newest NPC of that record);
  `host --replay FILE --hack-player N` has a replayed NPC hack the guest's
  V with `--npc-hack` (default the trace), interrupted `--hack-interrupt S`
  seconds after each (`HackingInterrupted` on the netrunner for 2 s);
  `--hack-car N` brakes the car another player drives. The game side's
  test commands: `tools/game.sh cmd hack npc [RECORD]` (our V quickhacks
  the nearest proxy), `hack car`, and `npc weakspot [N]` (our V's hit of
  N, default 40, on the nearest proxy's first whole weak spot that is not
  shut, flagged `WeakspotHit` as a shot's; it has no hit shapes and took
  nothing of a spot, 2026-11-21), `npc weakspot draw` (V draws its last or first
  ranged weapon, else the game's stand-in pistol, `Items.Preset_V_Unity_Cutscene`) and `npc weakspot shot` (a real bullet of that gun at each open
  weak spot: `npcs-weakspot`).
- `--region-immortal said|silent` (`--mode region`): the mock's own NPCs
  cannot die (health floors at 1 %); `said` tells the others with
  `NpcHealth`'s `kNpcProtected`, `silent` does not (scenario
  `npcs-protected`). `--region-defeat-at S`, `--region-up-at S`: its
  first NPC lies defeated, alive (`kNpcDefeated`), then gets up;
  `--region-defeat-by N`: by player N's hit (`NpcDefeat`);
  `--region-knockout`: a lethal blow knocks one out (`NpcGone` 3), one on
  its body kills it. As a guest it logs each NPC its owner says lies
  defeated or is up again. The game side: `npc down here` (the nearest
  proxy unconscious here, no word to its owner), `npc defeat [off]` (the
  nearest NPC we run lies defeated, `DefeatedWithRecover`, or gets up;
  `npc defeat by N`: as by player N's hit),
  `test query npc N outcome` (its body here: up, down, dead or none;
  npcs.md, "Outcomes").
- `--drop P`, `--dup P` (any mode): a share P of what the peer sends never
  leaves, reliable messages too (as a bug would lose them), and a share of
  its state goes twice: the game must converge anyway (Consistency;
  scenarios `desync-npcs`, `desync-rejoin`). Resyncs and epochs are logged.
  It tests the digests and the resync, not a player's line: ENet says a
  lost reliable message again, in its order, and delays what follows it
  (for that: "A bad network", below). A red run under `--drop` is a fault of
  the repair; ask apart whether a player can meet it.
- `--vanish-at N` (any mode): N s after another player is in the session
  the peer ends with no goodbye, as a killed game does (scenarios
  `vanish-down`, `vanish-drive`, `vanish-story`, `story-session-items`).
- `--pause-at N [--pause-for M]` (any mode) opens "its pause menu" N s after
  another player is in the session, for M s (default 3): every game pauses.
- `--sandevistan-at N` (any mode) switches "its Sandevistan" on N s after
  another player is in the session, for `--sandevistan-for` s (default 5)
  at `--sandevistan-scale` (default 0.25): a time bubble around its V
  (scenario `time`); `--scan-at N` does the same with its scanner's slow
  motion (scenario `time-scan`). A guest logs the host's clock at each of
  its `World` updates with the pace since the last one
  (`host clock T s: D game s in R s (rate X)`, 8 at normal speed;
  scenario `time-menus`).
- **Fights**: `join --hit-npcs N` hits one of the host's NPCs every N s
  as a strike, `--strike KIND` its outcome (`plain`, `nonlethal`, `cap`,
  `poise`, `head`, `blade`, `offhand`: the left hand's weapon's, with
  `--hold-left`; `mantis`, `gorilla`, `monowire`: that arm's cyberware
  held and struck with, strong melee, the gorilla's one-punch mark on the
  body it killed; `mantis-slash`, `mantis-leap`, `gorilla-punch`,
  `monowire-charged`: their attack type, damage and poise, no record),
  `--hit-record REC` only NPCs of that record, `--strike-attack REC` the
  attack record every strike names; `--arms mantis|gorilla|monowire|launcher`
  holds that arm (`Held`: `Items.MantisBlades`, `Items.StrongArms`,
  `Items.NanoWires` in the right hand, `Items.ProjectileLauncher` in the
  left); `--strike-you N` strikes every other V with `--strike`'s kind
  (`AreaHit`, melee: friendly fire); as the host of a replay it applies
  strikes by
  the game's rules (`StrikeLoss`) and answers with health, poise,
  knock-outs, wounds and deaths; `host --hit-you N` has one of its NPCs (a
  replayed one if any) hit every guest's V for 10 physical every N s; a
  guest logs the NPC hits it gets. `host --difficulty D` sets the
  session's difficulty; `--area-hit N` (either) throws "a grenade" (20
  physical, `AreaHit`) at every other V every N s, which only friendly
  fire lets through: `host --friendly-fire on|off` sets the session's rule
  (`Rules`). `host --hit-you-melee on` makes `--hit-you`'s hits melee
  (the guest holds them for its proxy's swing); `--hit-you-kind
explosion|pressure|fire` makes them an area attack (30 physical,
  `Attacks.FragGrenade`, `Attacks.PressureWave`, `Attacks.IncendiaryGrenade`). `--throw N [--throw-item
REC]` (either) throws a grenade 10 m ahead every N s and explodes it 2 s
  later (`Throw`, `ThrowEnd`: the others launch a copy; `--throw-bounce`:
  a second in it is 3 m off its arc and says so, `ThrowPath`);
  `--throw-kind knife|axe` throws one straight (`Items.Base_Knife`,
  `Items.Base_Axe`, held), stuck 10 m ahead 0.5 s later and picked up 5 s
  after, `launcher` a round (`Items.ExplosiveDamageRound`, quick:
  `kThrowQuick`) from the arm launcher (held left), exploding 10 m ahead;
  `--smart N` fires
  a smart round at an NPC it knows; `join --defend N` parries, then
  blocks, one of the host's NPCs' attacks every N s (`Defended`).
  Enemy scaling (`npcs.md`): `join --near-npc` stands 4 m from one of the
  host's NPCs (the first heard that is still there), so the host counts it
  near; a guest logs each `NpcScale` ("npc N is scaled for P players");
  `host --enemy-scaling on|off [--enemy-scaling-health F]` sets the rule
  (`Rules`). Scenario `enemy-scaling`.
- **Down and out** (any mode): `--go-down N` puts its V down N s after
  another player is there (it lies still until someone revives it);
  `--go-out N` puts it out instead, up again 10 s later; `--revive N`
  revives another V that goes down N s later (its V walks beside it and
  holds for 10 s; its own V down or out calls the hold off, held again
  once up). The lives, revives and losses it hears are logged.
- **Stealth** (any mode): as host, `--npc RECORD` stands an NPC 6 m in
  front of the guest and `--detect-at N [--detect-for M]` makes the NPCs
  it sends notice the guests (meter rising over 2 s), detect them for M s
  (default 10), then lose them; `--camo N` turns "its optical camo" on for
  5 s (`--camo-record REC` names its status effect, as a V's camo sends
  it); `--shoot N` fires a gunshot every N s (the shot, where its bullet
  ended, and as guest its noise); `--footsteps` sends its V's footsteps
  as noise while it runs or sprints (stims 25 and 26, 4 a second).
  Stealth, noises and the host's awareness of it are logged.
- **Takedowns**: `join --grab-npcs N` grabs one of the host's NPCs every N
  s (standing by it) and takes it down two seconds later, lethal and
  non-lethal in turn; `join --carry-npcs N` picks up a body, carries it
  for three seconds and throws it; as host it answers the game's requests
  (refusing dead or held NPCs) and `host --hold-npcs N` shows its own V
  grabbing and taking down a replayed NPC, with a combat cue for the game.
- **Fast travel together** (any mode): `--travel-at N` "fast travels" N s
  after another player is in the session: it stands at `--travel-to X,Y,Z`
  (default the game's `teleport home` spot) until another V comes within
  10 m, and offers everyone to join (`--travel-point RECORD`: the point
  arrived at); `--offer-regroup N` asks the others to come to it; offers it
  gets are answered by `--regroup-answer yes|no|ignore` (yes: it goes
  there).
- **Activities** (any mode; `activities.md`): `--ask-skip N` asks the
  others to skip `--skip-hours H` (default 3) N s after another player is
  there, `--skip-reason wait|sleep|quest` (quest, as host: said, never
  asked); requests it hears are answered by `--skip-answer
yes|no|ignore|sleep` (sleep: it goes to bed too, a sleep of its own to
  the same hour, which the host counts as its yes: two beds at once); an
  applied skip moves the clock it sends as host. `--activity KIND`
  (`workspot`, `sleep`, `screen`, `minigame`, `shop`, `menu`, `photo`,
  `contest`, `remote`: a camera's view 20 m off it) makes it busy `--activity-at N` s (default 3) after another
  player is there, anchored where it stands, for `--activity-for S` s
  (default 15; 0: for good); `--contest duel|race|range` makes that a
  contest of a sort (a duel names the first NPC it knows as its opponent);
  `--activity-paired yes` says its V plays its half of a pair with an NPC
  in that workspot (`fpp-poses.md`). `--optics-look N` looks through
  player N's optics at the same times (remote-views.md); its own view goes
  every frame to whoever looks through it (the endpoint sends nothing
  otherwise). A host story's `activity KIND [anchored]
[lying] [frozen] [paired]` and `skip HOURS [wait|sleep|quest]` do the same.
  The game side: `tools/game.sh cmd skip ask HOURS`, `skip accept`, `skip
decline`, `busy KIND|off`, `busy report`, `apartment report`. Scenarios
  `skip-wheel`, `skip-asked`, `busy-puppet`, `look-mirror`,
  `apartment-shower`, `apartment-bed`, `apartment-tour`.
- **Comms** (any mode, `comms.md`): `--link auto|ask|off` (its consent;
  ask: every request accepted), `--link-at N` (asks everyone N s in), `--link-answer-after N` (ask: accepts N s after the request, a call ringing),
  `--unlink-at N` (breaks every link N s in: the party HUD's entry goes,
  scenario `hud-linked`),
  `--answer-pings` (pings what another player pings, once each),
  `--ping N` (every N s: a spot before the other V, the nearest shared NPC
  as an enemy and at once again as a danger, then taken back), `--tag N`
  (scan tag on and off of the nearest shared NPC), `--reveal N` (up to 4
  shared NPCs for 10 s, as the Ping quickhack), `--waypoint X,Y,Z`,
  `--waypoint-kind pin|point|objective` and
  `--waypoint-clear N`, `--mark-target ID|nearest` (a team target, as the
  "Mark target" quickhack), `--hack-npc ID|nearest` (host: our V uploads
  `--hack-action` on that NPC for 3 s, then `--hack-effect` is on it for
  10 s, every 20 s). It logs every mark, tag, link and waypoint heard.
- **A bad network** (any mode): `--latency MS`, `--jitter MS`,
  `--loss PERCENT` (`--burst N`: in bursts of N datagrams on average),
  `--reorder PERCENT`, each way. A UDP relay with a link
  model on each direction (`net::Shaper`, `core/src/shaping.cpp`) sits
  between the mock player's endpoint and the others (host: on the port the
  game joins; guest: a local port its endpoint joins), so ENet itself
  (acknowledgements, resends, pings) crosses the bad link. Between two real
  games: `tandem-peer shape LISTEN HOST:PORT` with the same flags (and
  `--outage-every S --outage-for S`), the shaper alone, its counters every
  10 s (`proof-loss-cover`; `PARTNER_JOIN_ADDRESS` has the partner join it). Jitter keeps
  the order; reordering holds a datagram back 30 ms plus the jitter.
  A stopped mock (SIGTERM) waits for its goodbye to leave the shaper
  before it exits; `--vanish-at` is the one that vanishes.
  Tests (`tests/shaping_test.cpp`): at 80 ms each way, 60 ms of jitter,
  10% lost, 5% reordered, a walking body is drawn 174 ms behind, never
  backwards, at most 0.06 m a frame (0.05 m is walking), 8 frames of 510
  extrapolated; a car at 20 m/s stays within 0.02 m of its circle; a
  pose's bone within 0.0001 rad; over real UDP at 40 ms, 15% lost, 200
  reliable changes each way all arrive, in order, once. Scenarios
  `front-badlink`, `drive-badlink`, `npcs-guest-badlink`.
- **Presence** (any mode; `presence.md`): `--hold RECORD` puts an item in
  its V's right hand (a weapon, so `--shoot` and `--melee` are seen and
  heard), `--hold-left RECORD` one in its left (dual wielding: `--shoot`,
  `--charge` and `--smart` then alternate hands, the left hand's said as
  the left's), `--holster-at N` puts them away N s after another player is there
  and draws it 5 s later; `--shoot N` also sends where the bullet ended (a
  `Cue` 6 m past the other V; `--ricochet`: and a ricochet on from there),
  `--charge N` charges its weapon every N s (`Cue` Charge: charging, ready,
  full, then the shot and its end), `--melee N` swings every N s and lands
  it (a `Cue`); `--hurt N` takes a quarter of its V's health every N s (full
  again under 30%; `--hurt-hit world|npc|you`: each as the hit it was, a
  `HitTaken`: a bullet on its left leg by nobody known, by the first
  shared NPC, or by the other V), `--menu-at N` is "in a menu" N s in, for 5 s,
  `--loading-at N` "behind a loading screen" the same (`Presence`); `host --react-npcs N` has one of the NPCs it sends play a
  hit reaction every N s (twitch, impact, stagger, knockdown, ragdoll, its
  end), `host --voice-npcs N` one say a voice line every N s (`NpcVoice`:
  `start_combat`, `enemy_warning`, `vo_any_damage_hit`,
  `hit_reaction_heavy`, `fear_beg`, `stlh_death`), `host --corpse-npcs
N` one die every N s and its body's rest follow 1 s later
  (`CorpsePose`, a ganger's ragdoll as one lay, where it stood); with
  `--voice-npcs`, `--voice-trigger NAME` also that voice trigger half a
  period later (variation 1 to 3 of 3, `kVoiceTrigger`), `--voice-line ID`
  that dialog line a quarter period later (`kVoiceLine`); `--status REC@FROM-TO[,REC@FROM-TO]` puts status effects on its V
  from FROM to TO s after another player is there (no TO: kept), sent as
  `StatusVisuals` for the others' puppet of it to show. Presence, cues,
  status visuals, non-twitch reactions and NPC voice lines it hears are
  logged.
- **Traffic** (any mode): each report has a `traffic:` line (kbit/s each
  way with headers, datagrams/s, the largest message types), `--traffic-report`
  the whole table, the exit the whole run's; `--legacy-wire` sends as
  before the netcode work. `tandem-peer traffic FILE...` measures what a
  recording takes on the wire, legacy and compact (`netcode.md`).
- Loot (any mode): `--loot-quest RECORD` has "its V" loot a quest item
  (every other player gets it); `--drop-item RECORD` drops one RECORD as a shared world
  item 1.5 m in front of the other V; `--take-items N` picks up (claims)
  every stack the others drop N s after it appears; as the host of a
  replay, `--remove-corpses N` takes an NPC a guest killed away N s after
  its death (`NpcGone` reason 0).
- **Devices** (any mode): `--device ENTITY:CLASS:WORDS[@SECONDS]`
  operates a device by id (a guest asks the host; a host says its own is
  that, and takes a guest's request as said: it has no world);
  `--device-answer WORDS --device-after N` changes back every device
  another player just changed, N s later (not what the host says of it
  within 5 s of that answer: its reply). Every device it hears of is
  logged as the game logs it. `tests/peer_devices.sh`; scenarios
  `devices-door`, `devices-lift`, `devices-camera`, `devices-barrel`,
  `devices-guest` (`architecture/devices.md`, Testing).
- **Breach Protocol** (any mode): `--breach ENTITY[:CLASS][@SECONDS]`
  (an access point by id, its class `AccessPointControllerPS` unless
  named) or `--breach npc=N[@SECONDS]` (the quickhack on NPC N) sends a won
  breach SECONDS into the session (5) with `--programs LIST`
  (`MinigameAction` records by name or hex), or a lost one with
  `--breach-failed`. The host's answer and every other player's breach it
  would apply are logged (it has no world: taken as run).
  `tests/peer_breach.sh`; scenarios `breach-guest`, `breach-host`
  (`architecture/devices.md`, "Breach Protocol").
- **Vendors** (host; `progression.md`, "Vendors"): `--vendor
REC@X,Y,Z#ENTITY` shares one NPC of REC standing at X,Y,Z once a guest
  is there, said to be the placed vendor ENTITY (hex, as the game's
  `tools/game.sh cmd vendor near` logs its own nearest vendor), so the
  game as a guest opens its own vendor of it; `--vendor-crowd`: that
  vendor is the crowd's, not a placed NPC (no `NpcPlaced`; `vendor near`
  says `placed false`); `--vendor-dies N` kills it N
  s after a guest is there (every game hears that vendor died). What it
  hears of vendors is logged. In game: `tools/game.sh cmd vendor`,
  `vendor near`, `vendor goto`, `vendor open`, `vendor close`; scenario
  `vendor-guest`. `vendor near` lists the NPCs with a vendor id around
  (Fixtures, above).
- **Quest interactions** (any mode): `--interact
ENTITY:CHOICE[:DETAIL][@SECONDS]` has a guest's V use the host's object
  (asked of the host; a known host-only or local one is answered at once);
  `--interact-answer performed|host-only|local|missing|busy|too-far|none`
  is what a host answers every guest (local by default: it has no world).
  `tests/peer_interact.sh`; scenarios `interact-guest-pickup`,
  `interact-guest-hostonly`, `interact-apart-own-gig`
  (`architecture/story.md`, "Quest interactions").

- **Vehicle combat** (`vehicle-combat.md`; `tests/peer_wheels.sh`):
  `--mode drive --car-damage N` dents our car N s after it sits (a flat
  tyre, the windscreen broken, the front bumper off), burns it 4 s later and blows it up 4 s after
  that; `--exit-at N --exit-kind bail|thrown|knocked|dead|exploded` leaves
  the car the hard way (it rolls on to a stop, its state still sent);
  `--bump N` pushes the car another player drives; `--shoot-cars N`
  (any mode) shoots it (in turn the body, a tyre, the windscreen); `--gunner N
[--gunner-seat SLOT]` takes the gun of another player's car, aims and
  fires for 20 s; `join --ram-npcs N` runs into one of the host's NPCs at
  12 m/s; `host --traffic N --traffic-at S` announces the street S seconds after
  the guest is there (during its ride: `ride-traffic`); `host --traffic N --chase N` has the first car chase the guest
  for 20 s. As the owner of a car it applies the hits it gets (1000 health
  points a car) and says how the car stands; everything heard is logged.
  The game side's test commands: `tools/game.sh cmd wheels`, `wheels
shoot`, `wheels gun`, `wheels ungun`.
- **Other mods** (any mode; `mod-compat.md`): records a mod would add,
  with their hints (the game's enum names): `--held-record
NAME:TYPE[:CATEGORY]` (held, as `--hold`), `--vehicle-record
NAME:TYPE[:SEATS]` (driven, as `--vehicle`), `--look-piece NAME:TYPE`
  (worn, again for more), `--npc-record NAME:TYPE[:GENDER]` (the host's
  NPC, as `--npc`). `--unknown NAME,...` gives the mock player a "game"
  that lacks those records: what it hears is resolved as a game does,
  logged (`mods: unknown ... shown as ...`, `mods notice: ...`) and told to
  its owner (`Substitutes`); a `Substitutes` about ours is logged. Scenarios
  `mods-unknown-held`, `mods-unknown-vehicle`, `mods-unknown-look`; the
  game's commands `coop mods` (every comparison and replacement, in the
  log) and `coop mods names` (ask for the others' mod names).
  `tandem-peer mods PATH` prints what tandem makes of a game folder's mods
  (names and contents) or of a list of file names (`tests/data/mods-sample.tsv`).

## Testing without the game

A feature's rules tested on Linux, so that a change is known to work before
a game runs it. Scenarios stay the proof that the game does what the rule
says; they need not be the only test of the rule.

**Where the untested logic is** (`tools/scripts-logic.py --report`,
2026-11-29): the branch points (if, case, ?:, &&, ||, while; guards on
IsDefined and log arguments not counted) of the non-test code are 10.6 k
in `scripts/tandem`, 3.8 k in `plugin/src` (built for Windows only) and
6.3 k in `core/src` (doctests). Half of the mod's decisions run only in
the game. Of the scripts' 10.6 k: 11% in pure rules (no game call: a core
function as is), 80% in functions that also call the game (the rule
tangled with its reads and writes), 9% in thin adapters. The heaviest:
`System.reds` 678, `Npcs.reds` 452, `Races.reds` 395, `Revive.reds` 376,
`Story.reds` 367, `Traffic.reds` 361, `Coop.reds` 356.

**The approach, by confidence gained per effort:**

1. **A functional core** (AGENTS.md, "Decision logic in core"): the rule
   in `core/` as a function of plain values with its doctest; the script
   reads the game into values, calls it through a native and acts.
   Poses (`poses::PoseRule`), scaling, time bubbles, regions, campaigns,
   open-world pins and props were built so. `task logic:check` holds the
   line: no new function over the bars; `tools/scripts-logic.known`, the
   older ones (309 at the start, 264 after the moves below), shrinks as
   they move. Moved on 2026-11-29 (each file's decisions before and after
   the move): the bosses' phase and target rules (`tandem/bosses.hpp`;
   `Bosses.reds` 168 to 131), remote views (`remote_views.hpp`;
   `RemoteView.reds` 58 to 29), the campaigns' flow (`campaigns::Tracker`,
   out of the plugin), host IDs (`hosts.hpp`; `Coop.reds` 356 to 353),
   open-world pins (`openworld::LeadOf`, `Credited`, `OwnState`;
   `OpenWorld.reds` 57 to 51), NPCs (#209, `TandemNpcRules`; `Npcs.reds`
   452 to 343), traffic (#212, `TandemTrafficRules`; `Traffic.reds` 361 to
   301, then 280: its share and checks, 274: its removals), races (#215,
   `TandemRaceRules`; `Races.reds` 395 to 305, then 292: its tick, a
   starter's word, the race car), down,
   revive and respawn (`revive.hpp`; `Revive.reds` 376 to 260), the story
   system (`story.hpp`; `Story.reds` 367 to 300), the co-op menu (#217,
   `coop_menu.hpp`; `Coop.reds` 353 to 325, then 355: its entries' words
   went back to a switch), System's moves and saves (#219, `moves.hpp`,
   `progress::SavingLocked`; `System.reds` 684 to 634, then 618: what a
   puppet is due each tick, `puppet_rules.hpp`), a guest's saves tick
   by tick (`progress::ExitOwes`, `SavesIdle`, `NoticeOf`, `CheckpointDue`;
   `Saves.reds` 78 to 65), Npcs.reds' Share, Check, Follow and FollowSeat
   split into reads and acts under the bars, their rules already core's
   (`Npcs.reds` 343 to 342), what may be traded and why a trade closed
   (`trade::WhyNot`, `WhyClosed`; `Trade.reds` 197 to 166), Revive.reds'
   WhileDown, RevivedBy, Respawn and Revivals (`Revive.reds` 260 to 263), a
   forwarded hit's cap and the weak spot another V's fire takes
   (`combat::CapForwarded`, `PickSpot`; Combat.reds' DealDamages,
   ProcessPipeline, ProcessInstantKill, OnStatusEffectApplied split;
   `Combat.reds` 163 to 153), the join's
   feedback and the join code on screen (`sessionrules::WatchJoin`,
   `CodeNotice`; `System.reds` 634 to 618), whom a V's action on a shared
   NPC holds and a guest's request checked by the host (`takedowns.hpp`;
   `Takedowns.reds` 219 to 186), the phone's call to a partner
   and a link's news, the call view's time (`comms::PhoneCall`, `NewsOf`,
   `CallLapsed`; `Comms.reds` 280 to
   268), a batch of degradation news on screen (`degraded::NoticeOf`,
   `EndsSession`; `Degraded.reds` 21 to 17). Props
   had none left worth a native: their one rule, who simulates, was
   already core's (`TandemArea.Owns`).
2. **Golden traces** (recordings.md, "Golden traces"): each endpoint of a
   session recorded whole (what it heard, was asked, sent, reported) and
   replayed through today's core, the referee and the pair checks, sent
   message by sent message (`tests/trace_test.cpp`, `tandem-peer
trace-replay`): a change to core that alters what a recorded session
   does is a diff, with no game. `tests/data/traces/`: simulated sessions
   now, the in-game scenarios' as they are collected; their engine side
   re-runs our scripts (Replay-proven, below).
3. **Running the scripts outside the game** (`task scripts:test`, below):
   works. It tests the glue a rule leaves in the script: what it reads
   and passes to the rule, what it does with the answer.
4. **Stronger static contracts**: scc already checks every call's types
   against the game's own bundle (`scripts:check`), `threads:check` the
   threads, `refs:check` our names and records. Of the 134 record literals
   the scripts name, 113 are named by the game's own scripts too and ours
   are in `tweaks/tandem`; 8 are known only to the game's TweakDB, which a
   check can read once `r6/cache/tweakdb_ep1.bin` is cached from the game
   machine (a record id is its name's CRC-32 and length): `record-names.py
tweakdb` does for the mock's, the simulator's and the scenarios'.

### Seeing a ride

`tools/ride-view.sh RIDE.csv --video OUT.mp4` (`task ride:view -- …`,
`tools/ride-view/view.cpp`) draws a replayed ride as its passenger sees it
(`--view partner`: from behind the car, a camera of its own), at any frame
rate (`--fps`), with the numbers under the picture: a person judges the
smoothness without the game. `--beside A.csv B.csv`: two rides, or one ride
drawn two ways, side by side in time. Without `--video` or `--picture
OUT.ppm@S`: the numbers alone, for a script.

- **The CSV**: a row per frame the game drew; `host_us` (when), `moment_us`
  (the moment drawn, on the same clock), `step_s` (the engine's own step),
  `x y z qi qj qk qr` (the car as drawn), `true_x true_y true_z` (the
  driver's car at that moment), `put` (1: placed at once, not moved);
  metres. Optional `cam_x cam_y cam_z cam_qi cam_qj cam_qk cam_qr`: the
  camera, else it sits in the passenger's seat. The replays of real rides
  (`TANDEM_RIDE_DUMP`, coming with #1204) write it.
- **Judder** (mm): how far a frame moved off what the median velocity of the
  nine frames around it, times its own step, says. **Jerk** (m/s³): the
  second difference of the frames' velocities over the step squared.
  **Off its car** (m): the drawn place against `true_*`, which is the car at
  the moment drawn, so the lag is not in it; a copy that waits ahead after a
  loss looks smooth and is wrong. **Lag** (ms): `host_us - moment_us`. **Cabin against the eye** (mm):
  `--camera-late N`, a camera that keeps its car's place of N frames ago.
- **Each picture is the last frame drawn by then**, held as a screen holds
  it, never one in between: 120 fps shows a 30 fps ride as it was.
- **Test** (`tests/ride_view.sh`, ctest `ride-view`): a ride drawn for its
  frames' moments has none; the same stamped at the draw's call (0 to 8 ms
  off, the partner's car shaking) has 83 mm at 12 m/s.
- **Not shown**: the engine's own smoothing, blur and physics, the bodies'
  animation, sound. A row without a real orientation (a recording that kept
  positions only) turns and leans as its writer guessed.

### What the game runs caught

The in-game sweeps b29 to b33 and the test loop of 2026-12-05 (PRs #382 to
#434): about 100 distinct failure causes. 20 were mistakes a check can
see without the game, now refused (`task scenarios:check`,
`names:check`, `clocks:check`, all in CI); the rest needed the game.

<!-- prettier-ignore -->
| What failed | Failures | Caught now by |
| --- | --- | --- |
| a line awaited in the other program's log (the game's wording in the mock's), its pattern an alternation (no literal every match holds: never checked) | coop-host-id | `scenarios-patterns.py`: each alternative alone; one that reads as the other log's line (Log patterns, below) |
| a record by wildcard (`[A-Za-z_]+\.[A-Za-z_0-9]+`, `[A-Za-z0-9_.]+`), logged `<TDBID:…>` | traffic-host, arms-guest, pair-arms; 7 more lines fixed | `record-names.py scenarios`: any record wildcard; `$RECORD` takes both |
| a record inside a regex group (`…_2_(Parry)?Deflect`), missing from the names table | pair-blade-deflect | `record-names.py scenarios`: each spelling the group gives |
| `\| grep -q` under pipefail (SIGPIPE on an early match) | travel, three-players, proof-wreck; 2 more in `scenario.sh` fixed | `scenarios-check.py`: no `\| grep -q` outside quotes in the scenarios and the pipefail tools; `\| has` |
| a time on engine time compared with one on sim time | strand-dogtown | `scripts-clocks.py` (`task clocks:check`) |
| a mock flag without a test value (`tests/peer_flags.sh`), seen only by CI's built peer | main's core tests after #416 | `scenarios-check.py`: the usage's flags against the table and the parser |
| a number the line prints otherwise: `0 s` for a script Float (`0.000000 s`), `shared vehicle 0` from a ternary that prints it only when not 0, `2.00` from `FloatToStringPrec` (`2`) | pair-device-steam, pair-remote-own-car, hostworld-leave | `scenarios-patterns.py`: a local typed by its own values, the ternary's condition, `FloatToStringPrec`; a number matched only inside another topic's notice texts; `expect_value V '~' RE` against the line that builds the value |
| a variable of one word given a class name too (`at camera $camera: `) | pair-remote-camera | `scenarios-patterns.py`: a variable set by `cut -d' ' -fN` (or `grep -oE '[…]+'`, `awk`) is that class, the line read with each `Class.Func(...)` its own class's |
| a flag the mock's mode does not take (the harness's `--trace FILE` to `sim`) | soak-host, soak-guest | `scenarios-check.py`: every flag of `peer`, `peer2`, `host_world`, `play` and `tandem-peer MODE` (and of the variables they expand), and each flag the harness adds, against that mode's usage text (`Usage()`, `SimUsage()`, `shape`'s) |
| a record 2.50's TweakDB lacks in the mock or the simulator (`BaseStatusEffect.OpticalCamoPlayerBuff`, a car of 2.50's mods); 6 more in the simulator fixed | soak-host, soak-guest | `record-names.py`: every record `peer/` and the scenarios name is in `tools/records-2.51.txt` (`record-names.py tweakdb [FILE]` writes it from `r6/cache/tweakdb_ep1.bin`; with the file cached, `TANDEM_TWEAKDB`, checked current) |
| a search by name (`name:woodman`) that finds no record of our names table, or none of the kind asked (Woodman: rarity Normal) | boss-woodman, boss-catalogue | `record-names.py`: each `name:PART` finds a boss record (rarity Boss, a Chimera, a Cerberus) of the table, as `tools/records-2.51.txt` reads it |
| a record 2.51 has but unfit for its use: a boss with no name (its bar said NC RESIDENT), a scene prop that goes in the left hand alone | boss-sasquatch, boss-oda, scene-grip, the trailer's boss | `record-names.py` (`problems_fit`): a boss has a name, an item goes in the hand `test give`, `--hold`, `--hold-left` or `story scene prop` puts it in, a hack is in a program's list; read from the TweakDB into `tools/records-2.51.txt` |
| the game's port 27450 of a program of the scenario's own rewritten into the game's (`pcmd` moved proof-loss-cover's shaper port) | proof-loss-cover | `scenarios-check.py`: a `tandem-peer shape` port written 27450, or what is made of it, given to a helper that rewrites 27450 (the harness's, read from `tools/scenario.sh`), or to one that hands it to such a helper |
| a value read since a mark from a line a command wrote before it | pair-phone-choices | `scenarios-check.py`: `$(since \| grep 'RE')` after `mark` whose line an `await_report` command wrote before it, the command not sent since |
| a line said once per game run awaited after a mark (the host said the keys' line at its start) | pair-hostworld-nodes | `scenarios-patterns.py`: a line under `if !this.m_x { this.m_x = true; … }`, the field never false again; `HostWorld.reds` says that line each session now; `Npcs.reds`' held melee hit, each hit (combat-melee-guest, pair-arms) |
| a pattern matched only through a value too long to follow (its regex past 40000 characters, a wildcard), or by another topic's line whose values can be any text (`nothing after …:` gave release-protocol's refusals; seven patterns failed once the value shrank, 2026-12-06) | release-protocol-host, dialogue-marks-host, pair-phone-choices, pair-hostworld-nodes | `scenarios-patterns.py`: such a match is unproven; the longest alternatives of a value give way first, the rest kept; Text.reds texts by key, natives' C++ returns, C++ struct fields followed |

Each check runs a self-check of the mistake it was written for first. A
pattern the collector cannot follow (words come over the wire) says so
under `# patterns: WHY`. A scenario deleted while a
rerun list names it stops at once (`no scenario NAME`).

**Game-only** (about 80): the engine's behaviour behind a feature (shots
aimed at a point, melee NPCs taunting a puppet, a grab's blows, boss
bars, a ragdoll off screen, a vehicle teleport's crash, traffic held in
its lane, seated proxies, device marks; about 35, each fixed with a core
rule and its doctest where it had one); the world's data (a spot, a
fixture, a powered machine, a mine, a nest, a scene that gives V no part:
about 15); state a scenario or the save carried over (a quest's call, a
flatlined V, a session left solo: about 6); the test driving the game
wrongly (a test command or pilot step that silently did nothing or the
wrong thing, the mock's pick of an NPC, a query that raced the answer:
about 18); a test that passed by accident or tested nothing (a static
prop "pushed", listen-in never classified); the environment (no relay,
a start-up crash) and the harness's races (a command file read half
written).

### Running the scripts outside the game

`tools/scripts-test.sh` (`task scripts:test`): `scripts:check` compiles
the bundle the game would (`TANDEM_BUNDLE_OUT` keeps it, in
`~/.cache/tandem/redscript-test`, one per work tree: the game's data, never committed), then
redscript-vm (`nix/redscript-vm.nix`: jekky's interpreter, MIT, at
bf53798, with `nix/redscript-vm.patch`) loads it (279,877 definitions,
0.7 s), compiles `tests/scripts` over it and runs each `TandemVmTest*`
class's static `Test*` functions, a fresh VM each (40 ms): `PASS`/`FAIL`
lines, `ok: N passed, M failed`, exit 1 on a failure. 163 tests:
`Tests.reds` (the VM's semantics, defaults, value types, the scene, its
systems, things, input and attitudes), `Anger.reds` (whom a provoked
gang fights), `Bosses.reds` (Owner, Take/Wear,
Spots' fallback, Sample's bar and hits, the bar ended on a boss's death
or once it is gone, a scripted kill's teleport),
`RemoteView.reds` (Ours, OurCentre, IsOwnRestriction, Sample, the car
driven remotely, our own car, a refused takeover's notice),
`Objectives.reds` (a guest's quest pin the game dropped, placed again),
`OpenWorld.reds` (the host's send, a guest's lead, the steps applied, the
credit, a track given back), `Coop.reds` (join codes, Resolve, KeyOf, the
menu's words), `CoopMenu.reds` (each page's entries and their
actions by the session, Back's page and cursor, the status line's words),
`Poses.reds` (a workspot played or hidden, idle and
unread, the host's first-person pose, none read before the puppet's rig),
`Spectate.reds` (the session's end takes the host's-eyes offer back), `Npcs.reds` (a hand-over: blind,
refused or pinned, given with its place, pools, hostility and effects),
`NpcShare.reds` (Npcs.reds' Share: an NPC announced, its health and
poise said again on their steps, dead once then gone, a guest's kill,
knocked out, held back under a cover; Check: an orphan removed, a missing
one spawned; Follow: one proxy per spawn, its owner's health),
`Ledger.reds` (which of our own copies are kept out for a death of their
community entry: never one beside the body of the one that died), `HeldBack.reds` (our own waiting to be held back: a proxy's twin where
nobody covers it, one off the lists, one in a fight not),
`Takedowns.reds` (a guest's request refused with no puppet, held by
another V, out of reach, a drop of what it does not hold, a grab of a
corpse), `Revive.reds` (what our V's death becomes: down, out, the session lost,
not ours; the notice and the vitals said), `DeskFixes.reds` (the desk-check's fixes: a level modifier handed over
with its body, our V's hit on an officer stamped, a drop of more stacks
than a bag shares), `Combat.reds` (a forwarded hit on our V capped per type by the
attack's record, a stand-in's the sender's word, none when nothing was
sent), `ReviveDown.reds` (a revive
of our V ignored when up, started and stopped on our bar, refused out of
reach, done, waiting for our car), `Races.reds` (the standings'
order and pace, the rewards paid to joiners ahead of every NPC racer; our
race's checkpoints to its end, gone without its end, begun unheard; a
starter's word followed, one at a time),
`Traffic.reds` (a proxy car's health, siren and lights, its wreck put
there or blown up, its owner's look; a round's share: ours kept or
dropped, near a partner, new ones announced or held back, the farthest
swapped, ours removed out of sight two a second; the checks: a missing
proxy spawned, an orphan removed, a gone
body asked for again), `Saves.reds` (System.reds: whether
our V may be saved, why not in the pause menu's words, the vehicle move
path and its degradation), `SavesTick.reds` (Saves.reds: the leave steps'
tick, what is left said once, the game's locks once clean, the save
offered and lapsing, each failure's notice, an exit or checkpoint
dropped by a session again, the checkpoint's period, what the Exit owes),
`Trade.reds` (what the game says of an item, passed to the rule in its
order: worn, quest, iconic, broken, charges, hidden, unsellable, a plain
stack; why a trade closed), `SessionJoin.reds` (System.reds: a join's
retry said once per reason, a refusal or a silent minute given up, the
host's failure once, the join code and the relay's problem once each),
`Comms.reds` (the phone's call by the link: call, cancel, a stale request
withdrawn, links off; linked, broken, gone while we called; the call view
unanswered after 20 s, a refusal shown 2 s, a clock gone back),
`Degraded.reds` (a batch's notice by its first entry, a core feature of
ours gone off leaving the session, a fallback or another player's not), `Story.reds` (the host's story flags said
once each, what of the host's story is left in our game), `OwnContent.reds`
(a guest's own completion noted only while its world leads, its rewards'
note persisted, the leave settling them, a reward held back at home a
moment after its piece stands or at its pin), `Puppets.reds`
(PuppetDriving.reds' DrivePuppets: a controller back on foot, a snap asked of a
controlled body only, an arrival faded in, a seat changed to none),
`Lights.reds` (the session's end lets every followed light go),
`Records.reds` (restrictions, the phone, weapons, the story's look, limbs
and a boss's phase told by id and tags, never a name), `Summons.reds`
(our summoned car driving in, streamed, an arrival at speed said where
it stops, stuck en route, AlreadySummoned at rest), `Clocks.reds` (a frame's
step and our V's velocity on the exact clocks at 75 000 and 300 000 s).
Rules core holds as state over
time (openworld's Mirror, poses' Rules::Update) answer what the test sets;
the pure ones answer as core does.

- **Asserts**: `TandemVmAssert(cond, what)`, `TandemVmEqualStr`,
  `TandemVmEqualInt` (`tests/scripts/Tests.reds` declares them).
- **Stubs**: a native with no body in the VM is answered by a static
  `<Class>_<Method>` of any class named `VmStubs*` in the tests
  (`VmStubs.<Class>_<Method>`, `VmStubsBosses`…), same parameters
  (`TandemNative_IsStarted`). Our rules (`TandemBossRules`,
  `TandemRemoteRules`, `TandemCoopRules`) are stubbed with core's answers
  (`core/src/bosses.cpp`, `remote_views.cpp`, `coop_menu.cpp`), each recording its call
  (`TandemBossRules_Mirrors` what the script asked); the natives that
  send record what was sent. Per-test state through `TandemVmSetInt`/`GetInt`/
  `SetStr`/`GetStr`. One stub a native, in all the files together
  (`scripts-duplicates.py`). A null call or an index out of range fails the test.
- **The session** (`tests/scripts/Session.reds`): our most called natives
  answer from that state (`IsHost`: `"host"`, `You`: `"you"`,
  `Setting(K)`: `"setting:K"`, `PlayerName`, `SessionPlayers`:
  `VmSession.Join`, `TandemStreaming.TakePoints`: `VmSession.Queue`,
  `RemotePosition`: `VmSession.At`, `RemoteLife`: `"life:P"`,
  `NpcPuppetId`: `"puppet:N"`, `SessionStatus`: `VmSession.Status`); a `VmTandemSystem` says the cars' owners,
  the other players' puppets and records their hides and shows; `TandemText.Say` is replaced
  (`@replaceMethod`): a notice records its key and its English, filled
  (`"notice"`: `KEY: text`, `"notices"`: how many).
- **Fakes**: a script subclass of a game class whose methods of the same
  names answer for the native or final ones (a virtual call reaches the
  subclass's). Tests may `@addMethod` to our classes (white-box helpers).
- **The scene** (`tests/scripts/World.reds`, the VM's `world.rs`):
  `VmScene.Reset()` registers fake systems (`VmStatusEffects`,
  `VmStatPools`, a `ScriptableSystemsContainer`, a `PlayerSystem`);
  `VmScene.Npc`/`Player` place entities (an NPC with its character
  record, `VmScene.Character`; `GetNPCsAroundObject` finds the placed NPCs
  in range; `VmSetKiller` its killer) (`TandemVmPlace`: what
  `FindEntityByID`, `GetEntityID`, `GetWorldPosition`/`Orientation`/
  `Forward`… answer), `VmScene.Record` a status effect record.
  `TandemVmSet(key, obj)` names an object for the game's natives:
  `"player"` (GetPlayer), a GameInstance getter's name
  (`"GetStatusEffectSystem"`), `"system:<name>"`
  (`ScriptableSystemsContainer.Get`), `"record:<id>"`
  (`TweakDBInterface.Get*Record`). `Entity.QueueEvent` keeps what it got
  (`TandemVmQueued`). A GameInstance getter with nothing registered makes
  an object of its class once (the game's are never null; a native of it
  with no fake then fails the test by name). `VmScene.Car` places a
  vehicle (`VmCar`: driven remotely, a player's).
- **The engine's defaults** (`world.rs`), each from what the scene set,
  else a neutral answer: `DynamicEntitySystem` (`GetEntity`, `IsManaged`,
  `GetTagged*` by `TandemVmTag`), `Teleport` (moves the entity, counts
  `"teleports"`), the clocks (`TandemVmSetTime`; `TandemVmSetTimeExact`, a double, past a
  float's precision), stat pools (100 until
  set; a request to set one sets it) and stats (0), `GetRecordID`,
  `ItemObject.GetItemID`, `IComponent.GetName`, `IsActorInWorkspot`
  (`TandemVmSetNative(obj, key, value)`, `TandemVmNative`), the camera
  facing our V's way, delays and queued requests kept never run, no time
  dilation, nothing mounted, nothing looked at. `DynamicEntitySystem`: an
  entity of the scene is managed unless its `"managed"` native says false
  (a world vehicle); an id is spawning while the scene names it
  (`"spawning:<hash>"`), else not. `VmCar` is
  a `WheeledObject` (not of the crowd until `vmCrowd`, whole until
  `vmDestroyed`). `things.rs`: each object's
  inventory (`TransactionSystem`: gameItemData by ItemID with a quantity;
  an item in a slot: `"slot:<id>"`), an attitude agent's group, a
  vehicle's velocity (`"velocity"`), an entity's appearance, a journal
  entry by hash (`"journal:<hash>"`, `VmJournalEntry`), the tracked one
  (`"journal:tracked"`, none until named), the quests' facts (`GetFact`,
  `SetFact`; 0 until set), effect events
  started (`"effects"`); an ink widget's `Set<X>` keeps the value and
  `Get<X>`/`Is<X>` reads it back (`IsVisible` true until set). Input
  actions (`TandemVmAction(name, type, value)`: `ListenerAction`'s
  natives), attitudes group to group (`AttitudeSystem`, an agent towards
  another by their groups; neutral until set), time dilation by reason,
  journal entries' ids, states and parents, a mappin's place. Codeware's
  `CallbackSystem`: a registration gets a handler (counted:
  `"registered"`), its targets are objects, nothing is dispatched.
  `GodModeSystem`: god modes by entity and type, each source once, an
  override kept. Systems whose questions find nothing in a scene
  (`TargetingSystem`, `AINavigationSystem`, `UISystem`, `SenseManager`,
  `VisionModeSystem`, `IMountingFacility`, the persistency systems) and the
  targeting filters (`TSF_*`, `TSQ_*`, `CreatePersistentID`) answer their
  type's default; a stat pool set to its minimum is 0.
- **Blackboards** (`blackboard.rs`): `GetAllBlackboardDefs()` builds the
  definitions once, each `BlackboardID_*` an id of its own
  (`PlayerStateMachine.EntityIDVehicleRemoteControlled`);
  `BlackboardSystem.Get` gives one board per definition,
  `GetLocalInstanced` one per entity and definition (our V's state
  machine: `VmScene.StateMachine()`); `IBlackboard.Get*`/`Set*` keep each
  value (the type's default until set); listeners get a handle, never a
  callback. `inkHashMap`/`inkWeakHashMap` keep their entries (Codeware's
  localization); `GetLocalizedTextByKey` answers the key (TandemText falls
  back to its English package).
- **The patch**: the redscript crates at v0.5.32 (the game's bundle
  format), interpreter fixes (arrays and structs as values, `&&`/`||`,
  `as`, defaults of optional parameters, `ArrayFindFirst`'s index, a
  subclass's override in the vtable), the operators, `Str*`, math, enum
  and `TDBID` natives, the value types' natives (`values.rs`: EntityID,
  Vector4, Quaternion, EulerAngles, EngineTime, GameTime, ItemID,
  WorldPosition, WorldTransform, Transform: Z up, a yaw of 0 faces +Y, as
  core's), the scene's natives (`world.rs`), the stubs and the runner. A
  native gets its struct arguments in place (`WorldPosition.SetVector4`
  changes the caller's). `NOCOMPILE=1` reuses the last bundle;
  `VM_TRACE=1` traces opcodes; `VM_COVERAGE=Tandem` prints the reach
  below, `VM_DUMP_CLASS=A,B` a class's fields and signatures.
- **Reach** (the call graph of the 2,976 functions of our classes, the
  tests' own `TandemVm*` left out, 2026-11-29, Story.reds on core's rules
  too): 1,980 (67%) call no native the VM lacks, 1,314 (44%) reach none at
  all; 1,986 (67%) of 2,974 with System.reds' moves and saves; 1,962 (66%) and 1,298 (44%) of 2,953
  before them; 1,964 (67%) and 1,297 (44%) of 2,952 before Traffic's; 1,966 (67%) and 1,290 (44%) of 2,949 before Races; 1,935 (66%) and 1,229 (42%) of 2,946 before the god
  modes and the neutral systems. On 2,933 functions: 1,918 (65%) and 1,220 (42%) before
  Codeware's CallbackSystem; 1,879 (64%) and 1,202 (41%) before the input
  actions and attitudes; 1,814 (62%) and 1,159 (40%) before the items,
  attitudes, journal and ink; 1,635 (56%) and 1,034 (35%) before the
  engine's defaults; 1,621 (55%) and 1,028 with the blackboards and the
  session only; before them, 1,523 and 957. (Counted with the tests' classes, 2,961
  functions: 1,551 (52%) and 969 (33%) then; before the value types and the scene,
  1,189 (40%) and 749 (25%).) The spike's projection (2,935 functions): 54% with our own 695
  natives stubbed, 76% with fakes of the core world; then a long tail of
  572 game natives, each called by 19 functions at most. The most called
  then: `Entity.GetEntityID` 341, `GetWorldPosition` 259,
  `ScriptableSystem.GetGameInstance` 186, `FindEntityByID` 136,
  `Vector4.Distance` 131, `EntityID.IsDefined` 120 (all answered now).
- **As the game**: scc gives a declared `let id: TweakDBID;` the bundle's
  TweakDBID constant #0, `NewPerks.Intelligence_Left_Milestone_2.preventInQueueAgain`
  (a perk's record; `TestDefaults`), a String `""`, a CName `None`.
- **Not the game**: every way the tests are kinder, with its source and
  what answers it, is in [script-bench.md](script-bench.md): what the
  runner refuses in our code as the game would misread it, the living world
  (`TandemVmTestLive*`), the cost of a tick. Outside a living world wrefs
  never expire and a null call fails where the game logs and goes on; float
  formatting is approximate. EulerAngles compose Yaw * Pitch * Roll and an EntityID below
  2^32 is dynamic: neither measured in game. Not in CI: it needs the
  game's bundle.

### A recorded street

`task street:replay` (`tools/street-replay.py`; three minutes, a line a case):
the street a real run saw, played to our game outside the game. A case
(`tests/data/streets/*.street`) is cut from the two logs of a run with `street
list` in them (`cut RUNS.log SHOWS.log OUT "WHERE FROM"`): each car as it was
announced, its places, its end, who sat in it, where our V was. A real
endpoint says it to the whole of our scripts on the plugin's own natives (the
bench, [script-bench.md](script-bench.md)); the two logs it leaves are read by
the judge of a run (`tools/run-judge.py`).

- **Caught**: on 5c14c8ea7 (2026-12-26, before #1405 and #1409), built whole,
  both cases are wrong: 73 of 188 riders never seated and 43 % of the moving cars
  within 25 m empty; two cars without a body for 36 s. On 201c8a0b0, after
  them, both are right.
- **Believed how far**: `compare RUNS.log SHOWS.log CASE` puts the replay beside its
  run. All six runs of `pair-traffic-drivers` that day, five at one seat a second
  (`--every 1`), one at four (played after the replay had said its numbers):

<!-- prettier-ignore -->
| | One a second, in game | replayed | Four a second, in game | replayed |
| --- | --- | --- | --- | --- |
| riders never seated | 28 to 42 % | 39 % | 4 of 186 | 11 of 188 |
| to the seat: median, 90 % | 2.1 to 3.2 s, 6.7 to 10.8 s | 5.1 s, 12.3 s | 1.2 s, 1.8 s | 1.2 s, 2.0 s |
| moving cars within 25 m empty | 14 to 34 % | 43 % | 6 % | 4 % |

When the queue grows it is harsher than the game by some seconds; when it
does not, the two agree. One drive, one place, one time of day.

- **A car handed to us** (`handed-over-queue`, `M` in a case): the engine puts a
  standing car on its lane some metres ahead as it joins, and the case's
  `# joins:` says where it did in that run. Wrong on 94b1bcb0f (before #1446):
  two cars 1.1 m apart, as in the game at 17:33; right after it, the second
  waiting behind the first. It shows that the car waits, not where the engine
  would put it.
- **What the living world makes up**: a body comes 0.23 s after it is asked for, a
  seat is taken at once and kept, every car is one record, the frames are 30 a
  second, no ground, no crowd of our own.
- **Not seen**: how anybody is drawn (the riders standing in their seats,
  2026-12-26, were mounted), an engine that refuses a seat, a slow frame.
- It needs the game's script bundle and CI's bench library; without them it says
  so and exits 3. So it is not in CI.

### A scenario rehearsed

`task rehearse -- NAME…` (`tests/harness/rehearse.py`): a scenario's own steps, by
the real `tools/scenario.sh` and `game.sh`, against programs that stand in for
the games, before it takes a game. A run is some 5 s here, whatever its waits
say (`vclock.c`: the waits are skipped, the clock goes on). In CI: the
scenarios of a push, a dozen at most.

- It learns what a healthy game says there: a real line of this machine's kept
  logs where one fits (`corpus.py`), else the shortest the wait takes. Nothing
  learnt is kept in the repository.
- The scenario must pass on that, and must not on a game that says nothing, is
  gone or frozen half-way, is gone as the last line has come, or whose pilot
  does not get going: `WRONG` otherwise, exit 1. A line or an answer that never
  comes, and it passes all the same: `blind to`, told only.
- **Caught**: the harness before 9d694506e, where a game that died after the last
  awaited line was a pass: `markers` is WRONG there and holds since. **Not
  caught**: `combat-friendly-fire-off` and `session-load-npcs` before their
  mends of 2026-12-24 (b6cb1a8ce, 27837e932): a scenario that never asks whether
  its subject happened looks well here (`happened N WHAT` is for that).
- About two in three can be learnt. The others compare measures with one another
  (two places, a car's speed on both games, a sum of money, where texts lie):
  numbers made up for them would prove nothing, and they read `not rehearsed`.
  A mistake of bash in one is `WRONG` all the same, as far as it came.
- A command that fails with nobody looking at its status ends a scenario when it
  is none (a misspelt helper) or a judge of its own (python3, a tool); any other
  is said, `(went on past a status of …)`, and passed over (`gave_up`,
  `tools/scenario.sh`). Until 2026-12-26 all were passed over unsaid. The
  rehearsal's controls plant a misspelt helper each time.
- A story must not rest on the speed of the machine that learnt it: the answer a
  wait wants is put at its second ask, and the two controls play on a game that
  answers 0.4 s late as well (`laggy`). At a wait's last ask, as until
  2026-12-27, `drive` was red in CI now and then.
- It has no engine and runs none of our scripts. A pass says nothing about the
  mod, nor that a real game ever says the line (`tools/scenarios-seen.py`).
- It plays in a process namespace of its own, on instances named `fake-…`, and
  refuses to run without one: it can neither see nor stop a real game.

### Replay-proven

A scenario that passed in game with its golden traces recorded need not run
in game again for a change its recording can stand in for
(`tools/golden.py`; recordings.md, "Golden traces").

- **Recording a pass**: `TANDEM_GOLDEN=1 tools/scenario.sh NAME…` (or
  `tools/sweep.sh`): `ensure` adds `golden = on` to the game's `tandem.ini`
  (a restart into it, and out), each mock player gets `--trace`
  (`peer-N.ttrace`), each scenario's start cuts the game's engine-boundary
  segment (`cmd golden cut`; `golden status` says it), and a pass fetches the
  game's new files and its session's trace (`tools/game.sh fetch-golden`)
  and keeps them as the scenario's golden pass (`tools/golden.py keep`):
  `~/.cache/tandem/golden/NAME/` (`TANDEM_GOLDEN_DIR`), with `pass.txt`
  (the commit, whether the tree had changes, the scenario's fingerprint,
  core's). Not yet run in game (2026-11-29).
- **The engine boundary** (`plugin/src/engine/boundary.cpp`, `golden = on`
  only; engine-access.md): the script VM's two call opcodes and its entry
  from native code, hooked at load, passive until the layout check on
  `TandemGoldenProbe` (`scripts/tandem/Golden.reds`) passes at the first
  frame. An entry is a call into one of our classes from outside them (the
  tick, a callback, a vanilla script's call); inside it each call our
  functions make to the game's (not its value types', not a computing
  global) and to our natives is written with its answer, the entry's
  arguments from native code, in `recordings/golden/TIME-boundary.tbound`
  (text: `E`, `C`, `X` lines). Every entry is kept on its thread as it runs;
  written when its path (the functions it called) is new for its function,
  else once every 100 ms per function; a segment stops at 256 MB and ends
  with its summary (seen, written, skipped, the formatting's time).
- **Re-run offline** (`tools/scripts-test.sh --golden REV TRACE…`): the
  VM (`nix/redscript-vm.patch`, `golden.rs`) runs each entry over our
  scripts at REV and over the work tree's, one VM a trace (our systems keep
  their state); each boundary call is answered from the trace in order per
  function (a function's own: `TweakDBRecord.GetID`, its declaring class)
  and logged with its arguments; the two logs the same: exit 0. A call not
  in the trace gets its type's default, `(unanswered)` in the log.
- **The sweep's skip** (`tools/golden.py proven NAME…`, asked by the
  regression run for those not skipped already; `replay-proven.txt` in the
  sweep's folder; `SWEEP_REPLAY=0`: not asked; `--no-skip` and the weekly
  full run skip nothing): its fingerprint is the golden pass's (only core
  changed) and its wire traces replay clean (`tandem-peer trace-replay`,
  this build's); or the pass was on a commit, every input changed since is
  a script (`scripts/tandem/*.reds`, not a `*Natives.reds`), the wire traces
  replay clean and the engine-boundary traces give the same calls at the
  pass's commit and now. Anything else changed is engine-facing (the
  plugin, tweaks, the harness, the scenario's own files, a native's
  declaration): the game runs it.
- **What it saves** (`tools/golden.py estimate DATE --weights RESULTS`,
  the 538 commits of 2026-11-22 to 11-29 on today's inputs, the 224
  regression scenarios timed by the sweeps): 37,079 re-runs, 9,366 (25%)
  for changes to our classes' scripts alone (10,015, 27%, counting the
  methods we add to vanilla classes, which the VM does not re-run); 60 min
  of scenarios a commit, 15.3 min of it replay-provable; of the 364
  commits that re-ran any, 125 (34%) re-ran only such ones (no game at all
  when their replays come out the same). An upper bound: each replay must
  also come out the same.
- **What a trace cannot stand in for**: the engine's own behaviour (what a
  call does, not what it answered: a teleport, an animation, a spawn that
  lands), the plugin's C++ (only core replays), a script path the
  recording never took or wrote (a new call is a diff; one in a skipped
  entry of an already seen path is not seen), the arguments the game gave
  our boundary calls (recomputed by the VM, compared between versions, not
  with the game), wrefs expiring, timing and frame cost, a protocol bump
  (a message that no longer decodes counts as undecodable: record again).

## Simulated time

`tandem-tests` and `tandem-peer sim-fuzz` run on a clock of their own
(`peer/sim/include/tandem/sim/virtual_clock.hpp`): a
wait costs nothing, and thirty seconds of a session take the time its
endpoints compute. The linker sends the clock readings and waits of the
program, of core and of ENet to it (`--wrap`, `peer/CMakeLists.txt`); none
of them is changed. The clock moves only when every thread waits and no
socket has anything to read, then to the first deadline; a poll that does
not wait costs 0.2 ms, a reading 0.2 us. The sockets stay real.

- **On the machine's clock**: `TANDEM_TEST_REAL_TIME=1`, a run against a
  real relay (`tests/relay_loopback.sh`), every other mode of `tandem-peer`,
  `sim-fuzz --real-time`. A test that measures the machine, or waits for a thread that blocks
  on something else than time or a socket (a condition variable, a disk),
  holds a `sim::RealTime`; without it the clock stands still, and after
  30 s the program ends saying so.
- **In CI** the suite runs so on every push; the end of its log names the
  cases that took the machine's clock. On `rc-*` and by hand the job
  `real clock` runs every case on both clocks (`tools/ci-unit-tests.sh`,
  slices side by side) and compares them case by case
  (`tools/ci-verdicts.py`). It does not hold the run's verdict up, but it
  is read: a final candidate is green on both, and a case that differs is
  a fault of the case, of core or of the clock.
- **Never in the game**: the clock is part of `tandem-peer` and
  `tandem-tests` (`tandem_simulated_time`), not of core, nor of any
  Windows build (`TANDEM_BUILD_PEER` is off there).
- **What it does not show**: a machine too slow for its frames, threads
  that run late or into each other, the system's own delays between a send
  and its reading: on it nobody is ever late, and a seed draws other losses
  than on the machine's clock. A test that is about uneven frames or a hitch
  makes them itself. So a final candidate runs on both clocks, the cases and
  the fuzz's seeds. The example: party seed 7019 is green on simulated time
  and red on the machine's (run 51514849075: a guest on a bad link had the
  host's Welcome 3.2 s late and set its clock by it until the first Pong),
  one of 200 seeds; the 199 others and every case were alike.

## Busy machines

(On the machine's clock only; simulated time waits for the machine.)
The loopback and session tests run real endpoints against the wall clock,
and they used to fail now and then on a loaded machine (a build beside
them, three test runs at once, anya at load ~24: a join that took longer
than the test's 5 s, `budget_test`; `peer-regions` and loopback cases the
same), then pass on a rerun. Since 2026-11-19:

- **Waits for a state stretch** (`tests/slowdown.hpp`): `test::Patience
(limit)` is the limit times `test::Slowdown()`, the machine's load per
  core (`/proc/loadavg`, at least 1) or
  `TANDEM_TEST_SLOWDOWN=F` (1 to 20), whichever is larger, read at each
  wait (a build next door starts and stops). Every test's
  pump helper ("until the guest is joined, at most 3 s") goes through it,
  and the waits of the pumps that also pace frames. A wait ends as soon as
  its state is reached, so the longer bound costs nothing when the test
  passes; what it checks is unchanged.
- **Fixed windows do not**: a window that checks something does _not_
  happen, or paces frames, keeps its length when it calls a pump that does
  not stretch (`relay_test.cpp`'s `Pump(…, false)`), or stretches only
  where a longer window checks the same thing (a helper's "nothing more
  arrived in 200 ms").
- `tests/relay_loopback.sh` waits up to 15 s for each line it expects.
- **Ports apart per run** (`tests/ports.hpp`): each test binary starts its
  ports (41000 to 61000) at a place spread from its process id, and skips
  a port someone holds. Before, each process had 50 ports from
  `41000 + (pid % 400) * 50`: runs started together got consecutive ids,
  and the first one past its 50 ports bound the next one's (three runs of
  the loopback suites at once failed the same seven region cases each
  time).
- **A thin link to the game machine** (`TANDEM_BWLIMIT=KB/s`): the
  deploy's rsyncs (`Taskfile.yml` `deploy:files`), `tools/remote.sh`'s and
  `tools/game.sh`'s scp are capped. On 2026-12-14 anya was reached through
  a Tailscale subnet router (relayed): it dropped the link three times
  (8 to 35 min), each during a bulk copy (the archive crawl, a source sync,
  a new `tandem.pdb`): cap at 2000 or less there. Derive what is big on the
  game machine itself (`tools/archive` with `--host ''` there).

## Driving the game and the builds

- **One question to running games: `tools/try.sh STEP...`** (its header lists
  the steps): a command to our game (`TEXT`), the other (`c:TEXT`) or both
  (`both:TEXT`), the lines it brings printed; a line waited for
  (`expect:REGEX`) or refused (`none:REGEX`), a picture (`shot:NAME`), a file
  of steps (`@FILE`); its last line is the verdict and the seconds. It
  deploys, resets and restarts nothing, refuses the Steam game, and refuses
  while a scenario runs from this machine (`-f`: beside it). Its own test:
  `tests/tools_try.sh` (`task tools:test`).
- `tools/scenario.sh` deploys first. Scripts and tweaks alone are
  hot-reloaded with RedHotTools (1.3.0-rc.7, MIT, installed on anya
  2026-11-21: `red4ext/plugins/RedHotTools`, its CET mod beside it;
  `tools/game.sh reload`); a new DLL or role restarts the game, and so
  does a running game whose log's `tandem BUILD loaded` is not the deployed
  `tandem.dll`'s build (one put there by hand while it ran: `dll_loaded`).
  A failure's
  evidence is kept under `.cache/scenarios/`.
  After a fresh start the reset runs as `ensure`; it also clears test
  abilities and the revive cooldown.
- A deploy checks each content once (`tools/checks-once.sh`: natives:check and
  scripts:check, 81 s on a loaded laptop, for each game started before): a
  pass is kept 12 h in `~/.cache/tandem/checks-passed`, by a hash of every
  file those checks read; `TANDEM_CHECKS=always` checks again.
- Each script and scenario check (`strings:check`, `threads:check`,
  `clocks:check`, `logic:check`, `names:check`…, alone or in
  `scripts:check`) goes through `tools/check-kept.py`: one that passed is not
  run again, in any work tree, until something it read changes. What it read
  is watched as it runs (files, folders, paths looked for, our modules), not
  listed by hand. A failure is never kept.
- `scripts:check` itself keeps a pass 12 h with its bundle
  (`~/.cache/tandem/scripts-passed`), under a hash of all it read (that same
  list, the scenarios, the pilot, the reference scripts, whose mods): the
  same files again, from `scripts:test`, a deploy or another work tree, take
  a second. `TANDEM_CHECKS=always` after installing a mod on the game
  machine.
- `task deploy` installs the DLL, scripts and tweaks on the game machine. A
  test `tandem.ini` with `role = host` and `autoload = true` loads the last
  save on its own; run `task peer -- join anya --mode mirror` here.
- The other way round: `tandem-peer` `host --time --weather` plays the host
  while the game joins as a guest with `role = join`,
  `address = <this machine>`.
- `tools/game.sh cmd` commands (`teleport home`, `where`, `vehicle ride`,
  `pose loop`, `travel`, `regroup accept`…) need no restart. Restart only
  for script or plugin changes.
- `tools/game.sh engine` prints the newest log's `engine: N features on, M
off: …` line (`cmd engine` asked of a running game first) and fails when
  a feature is off: what a game update turned off, at once
  (`engine-access.md`).
- `tools/game.sh bt` (a frozen game: Proton's crash handler waits) writes
  every thread's stack to `.cache/re/bt.txt`, prints tandem's frames, then
  a `known crash site:` line for each game frame inside a function listed
  in `bt_known` (`tools/game.sh`: the crash handler, the transform update
  and AI workspot sites of `engine/re.md` §13.98). A new crash site found
  goes there, with its section.
- Real play instead of synthetic motion: the game records its own V
  (`tools/game.sh cmd record start NAME`, `record stop`; `fetch-play NAME`
  copies it to `recordings/play/NAME.tplay`), `tandem-peer --play FILE`
  replays it, and a scenario's `play NAME ARGS…` uses it when it exists (the
  synthetic ARGS otherwise). What to record: `recordings.md`, "Gameplay
  recordings".
- The game is launched through the Steam already running in anya's Sway
  session (`steam steam://rungameid/1091500` with that session's
  environment). Read `red4ext/logs/tandem-*.log` for the outcome.
- **`tools/ci-build.py [COMMIT] [--into WORKTREE]…`** puts CI's DLL (`.pdb`
  too) and CI's `tandem-peer` of a pushed commit in a worktree, in about 70 s
  (seconds when kept in `~/.cache/tandem/ci-builds`, the last 4): the mock
  without debug information (7 MB for 1.5 GB) and with a loader NixOS has.
  It refuses a mock of another `core` or `vendor` than the DLL's
  (`tests/tools_ci_build.sh`). Prefer it to a build on the game machine
  beside a game. CI keeps `core-build` one day. Then `TANDEM_PREBUILT=1`,
  below.
- `tools/engine-delays.py [LOG|FOLDER…]` reads from the kept game logs how
  long the engine took (a body asked to there, a seat, a deletion, a loading
  screen): the numbers a stand-in of the engine must be as slow as
  (`docs/research/engine/measurements.md`, "Delays").
- **The judge of a run** (`task run:judge -- GAME.log [PARTNER.log]`,
  `tools/run-judge.py`; its header lists the watches): what a player saw go
  wrong, whatever the scenario was about. `tools/scenario.sh` runs it on every
  run, passes too (`  JUDGE: …` lines, the logs kept then; the verdict stays
  the scenario's), and a sweep ends with a count by watch. `-- --kept` judges
  every log this machine keeps (a minute). On the 989 kept runs of 2026-12-26
  (396 with both logs; most of them failures, as a pass kept no log): 53 with a
  finding. Red on the real faults: the street's empty cars and late riders
  (`pair-traffic-drivers`, five drives), the partner frozen on foot
  (`soak-guest` 14:19, and five older boss runs), the loading screen that never
  ended (16:06). Quiet on the 339 other partners' bodies, 71 other rider
  counts and 49 other loading screens. With the riders' mend (#1409) the same drive is right
  (17:23). Not shown: `standing` red on a real log (its line came with #1423).
  Added that evening, each red on its real log: two unlike cars standing in one
  another (17:33, mended by #1446), a scene's prop off its hand (`soak-guest`,
  three runs; #1461), a copy killed in its seat that is a ragdoll there (18:32,
  18:33; #1464). `coming back` (a guest whose line is lost) has only made-up
  logs: its lines come with that change.
  `riders` counts from their car's body there on (debug line `street: vehicle N's
body is here`; an older log: from when it was asked for), and no longer than
  they and their car are shared (`npcs: proxy N gone, not seen in a seat`): 8 of
  14 and 8 of 18 late in two runs of 2026-12-27 were cars not there yet, 1 and 2
  now; `pair-scan-bubble` 16:13 stays red.
  Not every finding was looked at, and of the older boss runs the cause is
  not proven. It reads what the mod says: a fault no line tells (a body drawn
  wrong, a sound) it does not see, and "--" means nothing to judge by.
- **`tools/run-queue.py FILE`** keeps two instances busy from a list of
  `WHERE WORKTREE SCENARIO [KEY=VALUE…]` lines (`a`, `c`, `any`, `pair`;
  `---` between blocks): the next run is made ready (files, builds that fit,
  the deploy's checks) while the present one plays, runs of the worktree a
  game already plays go first, `TANDEM_PARTNER` is set for a pair, a run that
  is not ready takes no game, and a game that crashed or froze is held, with
  nothing restarting it, until `FILE.release-GAME` exists
  (`tests/tools_run_queue.sh`).
- `tools/remote.sh TASK…` runs a task on the game machine instead (more
  cores): it syncs the working tree to `~/.cache/tandem/src/<worktree>`
  there, runs the task in devenv in one of that machine's three build slots at low
  priority, and copies `build/windows/plugin/tandem.{dll,pdb}` (and, after
  `build`, `build:linux` or `test`, `build/linux/peer/tandem-peer`) back.
  Then `TANDEM_PREBUILT=1 tools/scenario.sh …` deploys that DLL as is
  (`task deploy:files`) instead of rebuilding it here, and refuses a DLL
  older than the last commit to `plugin/`, `core/` or a `*Natives.reds`
  (RED4ext would refuse every script naming a native it lacks and close
  the game).
  It refuses while the game runs on anya (our own scenario runs set
  `TANDEM_REMOTE_WHILE_PLAYING=1` if they must build);
  `tools/build.sh TASK…` picks: anya when nobody plays there, else here
  through the laptop's lock. Another build host (CPU and RAM only, no game):
  `GAME_HOST=HOST TANDEM_BUILD=remote tools/build.sh TASK…`; a host without
  rsync of its own (NixOS) adds `TANDEM_REMOTE_RSYNC='nix run nixpkgs#rsync --'`,
  `TANDEM_REMOTE_SLOTS=N` caps its parallel builds.
- Through the relay by hand: `task relay:run`, then
  `task peer -- host --relay 127.0.0.1` (it logs `join code K7Q-2M9`) and
  `task peer -- join --code K7Q-2M9 --relay 127.0.0.1`. `task test` does the
  same (`relay-loopback`, `tests/relay_loopback.sh`: it builds the relay
  with Go and runs the `relay` suite of `tandem-tests` against it).
  The relay scenarios (`coop-code`, `coop-host-id`, `coop-join-errors`,
  `coop-new-host`) start their own (`relay_here` in `tools/scenario.sh`:
  built from `relay/`, open to any host, on this machine's address on the
  route to the game machine, the game's port + 10, its log `relay.log`
  with the evidence); `RELAY=HOST:PORT` names another relay instead.

## CI

GitHub Actions (`.github/workflows/ci.yaml`) builds and tests every push to
any branch of `RPCU/tandem` and every pull request from a fork, and when run
by hand ("Run workflow"; `tests: false` only builds); a newer push cancels
the older run of the same ref. A pull request from a branch of
`RPCU/tandem` is checked by that branch's push run (its pull_request run
skips every job, so each commit is built once): it tests the branch head, not its
merge with `main`, so a branch far behind `main` is merged or rebased onto
it before its run is trusted. Branches are merged into `main` with
`gh pr merge --rebase` once every job is green. The laptop does not run the
C++ builds (`AGENTS.md`, Git).

- **Few jobs, each worth its runner:** the account runs 20 jobs at once
  for every workflow and branch, whatever their size; a queue of 20 minutes
  is that limit (2026-12-23: one push to a branch touching `core/` started
  21). Small steps share a job; tests that wait more than they compute run
  side by side on one.
- **Nothing proven twice** (`tools/ci-proven.py`): `core` (with its tests),
  `plugin`, and the Go and Kubernetes steps end at once when the same job
  passed in a near ancestor's run and no file it reads changed since. Each
  lists what it does **not** read, so a path nobody thought of runs it;
  a change under `.github/`, or any doubt, runs everything, as do `main`,
  `rc-*`, tags, forks' pull requests and runs by hand always. A skipped
  build hands on the ancestor's DLL as its own `tandem-<commit>` (its build
  name says the commit it was built from). A test that opens a new folder of
  the tree must be one `core` reads: `--test` checks it.
- **Jobs:** `docs, natives, strings, go, manifests` (each check whatever
  failed before it; `relay/` and `tools/pilot/`: vet, race tests, gofumpt,
  golines; the kustomize base and overlays, kubeconform;
  `tools/docs-check.py links`, `check-natives.py`, `check-strings.py`,
  `scripts-threads.py`, `scripts-refs.py`, `scenarios-check.py`,
  `scenarios-patterns.py`, `degraded.py lint`),
  `core build (Linux)` (`task build:linux` with GCC 16, the devenv's: the
  tests' seeded links are measured with its libstdc++), then `core tests`
  in two jobs on its binaries (`unit`: every case of `tandem-tests` on
  simulated time, `tools/ci-core-tests.sh`, which fails when a case of
  `tests/*.cpp` did not run; `peer and relay scripts`: `tests/peer_*.sh`,
  `relay-loopback`, on the machine's clock), `real clock` (below), and
  `plugin (Windows,
clang-cl)` (`task build:plugin`: Ubuntu's LLVM 20, the MSVC CRT and
  Windows SDK 10.0.22621 from xwin 0.9.0, cached; `tandem.dll`,
  `tandem-report.exe` and their `.pdb` are uploaded as the run's artifact
  `tandem-<commit>`, what `task package:files` packages).
  `task scripts:check` compiles against the game's own scripts and is not
  run: it needs the game machine. (Those scripts as text, at the game's
  version: `tools/scripts-decompile.sh` decompiles the cached bundle with
  redscript's own decompiler, `nix-build -A redscriptCli`, into
  `~/.cache/tandem/ref/gamescripts/game/final.reds`; the public dump
  `vanilla/final.reds` predates patch 2.4.)
- **The compilers** (`.github/actions/toolchain`, every build's): Ubuntu's
  packages from the repository's cache, one per runner image and list of
  packages; without it from Ubuntu's mirror, cut after 70 s and gone on with
  from the next one, three in all. A red one says "DOWNLOAD FAILED, no fault
  of the code". Every step before a build or a first test has its limit (a
  test job's sum to five minutes), and a job that ends before it says
  "PREPARATION FAILED": run it again. The binaries' runtime (libstdc++, libasan) goes
  with them: no test or fuzz job installs anything.
- **Memory** (`.github/actions/build-host`): the runner (4 cores, 16 GB)
  gets 16 GB of swap and one compile job per 3 GB of RAM, at most one per
  core (4). Swap only
  slows down a compile heavier than planned instead of losing the runner
  (run 44616559671 was killed at 2 jobs, no swap, before "Compile memory"
  below).
- **ccache:** ccache 4.14 (devenv's version), the same settings as
  `devenv.nix` (base dir the checkout, no hashed dir, depend mode), 1 GB
  per job, left as the run's artifact (`ccache-linux`, `ccache-plugin`,
  `ccache-asan`; three days, `main`'s 14), even when the build fails, with
  what the run used and nothing older. A run starts from its nearest
  ancestor's (`.github/actions/ccache-restore`), whatever the branch: with
  `actions/cache` a branch of `rc-*` could read only `main`'s, and compiled
  158 of 229 files again.
- **Build report** (`.github/actions/build-report`, the job summary):
  ccache's hits and misses, and the 15 heaviest compiles of the run (peak
  memory, seconds; misses only: a wrapper in `CCACHE_PREFIX` times each).

## The compiler cache

Every compile, Windows and Linux, goes through ccache (from devenv), one
cache per machine shared by every checkout and worktree: a fresh worktree's
first build is mostly hits on what another worktree compiled.

- **Off:** `TANDEM_CCACHE=0` (read at each configure, which every
  `task build*` runs; `tools/remote.sh` passes it on to the game machine).
- **Where:** `~/.cache/tandem/ccache` (`TANDEM_CCACHE_DIR`). Capped at 6 GB
  on the laptop and 15 GB on the game machine (`TANDEM_CCACHE_SIZE`; on the
  game machine `TANDEM_REMOTE_CCACHE_SIZE`). One commit's full build
  (plugin and Linux) takes 0.4 GB; a change to a widely included header
  (`protocol.hpp`) misses nearly everything, so each such variant costs
  that again. 15 GB holds some 35 variants for the game machine's 30-odd
  worktrees; the laptop builds only when the game machine is busy, and 6 GB
  (15 variants) of its smaller free disk is enough.
- **Settings** (environment, `devenv.nix` `enterShell`; no user-wide
  `ccache.conf`): `base_dir` is the directory holding every checkout (the
  main checkout on the laptop, its worktrees live inside it;
  `~/.cache/tandem/src` on the game machine), so paths under it are hashed
  relative to the build directory; `hash_dir = false`; depend mode (the
  compiler's own `-MD` or `/showIncludes` list, no second preprocessor run
  on a miss); `compiler_check = echo %compiler%` (every Nix store file has
  the same mtime: the compiler's store path stands for its version).
- **Safety:** no sloppiness is set: a hit needs the same compiler (store
  path), flags and the content of every included file. A cache it cannot
  read or write, or a compile it cannot cache, makes ccache run the
  compiler as is; no ccache in the shell, no launcher. Concurrent builds
  share the cache safely (ccache locks its files). If a build looks wrong,
  `TANDEM_CCACHE=0` rebuilds without it.
- **Measured** on the game machine (2026-11-19, 12 jobs): a fresh
  worktree's `build:plugin` took 190 s without the cache and 2.2 s warm from
  another worktree, `build:linux` 305 s and 15 s (mostly linking the tests).
  Through `tools/build.sh` under load, a fresh `build:plugin build:linux`:
  72 s, 193 of 195 compiles hits (the misses: the files that include the
  commit's build name). A one-file change still compiles that file (18 s
  for a plugin file); changing it back is a hit (0.5 s).
- **`task ccache:stats`**, **`task ccache:clear`**; `tools/remote.sh
ccache:stats` for the game machine's.
- **What the build does for it:** ccache refuses every clang-cl `/clang:`
  option, so the C++23 flag is `/std:c++23preview`, the depfile is
  `/showIncludes` (top-level `CMakeLists.txt`). C++ module scanning is off: nothing here is a
  module, and it compiles with GCC's `-fmodules-ts`, which ccache refuses.
  The debug info is `/Z7` (in each object;
  `CMAKE_MSVC_DEBUG_INFORMATION_FORMAT`, `cmake/clang-cl-msvc.cmake`), not
  cl's uncacheable `/Zi`: clang-cl writes the same objects for both, and
  lld-link still makes `tandem.pdb` from them (same 21363 publics and 11581
  procedures as with `/Zi`). The plugin has no precompiled header.
- **Caveat, debug paths:** a hit is the object another worktree compiled,
  byte for byte, so its debug info names that worktree's directory
  (CodeView file names, DWARF `comp_dir`). Recompiling a hit's source in
  another worktree gives the same code and differs only in those strings.
  Function names in `tandem.pdb` (`tools/game.sh bt`) are unaffected; a
  debugger looking for source lines may open the other worktree's file, or
  none if it is gone.

## Do the tests notice?

`tools/mutate.py` makes one build of a source file with a few hundred small
changes in it, each behind a number, and runs the tests once per change: one
they pass with is a rule nothing checks. Its header says how to run it. What
it found first (2026-12-24): clocks that start at 0 in a test hide a turned
sign (`now - since`), so a test's time starts elsewhere.

## Compile memory

`proto::Message` has ~140 alternatives and `SessionEvent` ~110. libstdc++'s
`std::variant` compiles construction from an alternative, copy, move,
assignment and `emplace` with one template recursion level per alternative:
O(N²) instantiations for each, and GBs of compiler memory in every
translation unit that copies a message. In CI (GCC 14, 16 GB runner) the
heaviest units took 8–9 GB each (`protocol.cpp`, `endpoint.cpp`, the sim's
`game.cpp`, `play_test.cpp`) and three in parallel had the runner killed.

- **`ClosedVariant<V>`** (`core/include/tandem/closed_variant.hpp`) derives
  from the variant and only declares those operations; they are defined in
  `core/src/closed_variant_impl.hpp` and explicitly instantiated, one or two
  per translation unit: `message.cpp` (copy, destruction, assignment as
  destroy-and-construct, `==`), `message_move.cpp`, `message_make.cpp`
  (from an alternative, through a table of `in_place_index` constructions),
  and `session_event.cpp`, `session_event_make.cpp`. Everything else sees a
  class with out-of-line members; `std::visit`, `std::get_if`,
  `std::holds_alternative` and `index()` work on it as on its base
  (`std::variant_size` and `std::variant_alternative` are specialized).
- **Encoding** (`protocol.cpp`) writes zpp_bits' variant form itself (the
  index in one byte, then the alternative) and decodes through a table of
  readers, one per alternative. zpp_bits' own variant support checked
  that every alternative has its own id at compile time, in O(N²) constexpr
  steps (it needed `-fconstexpr-steps` and GCC's ops limit, both gone), and
  decoded through `emplace`. The bytes are the same.
- **Measured** in CI (peak memory per compile, cold cache, 16 GB runner):
  before, GCC 14 took 8.8 GB for `protocol.cpp`, 8.3 GB for
  `endpoint.cpp`, 8.0 GB for the sim's `game.cpp` and `play_test.cpp`, and
  the Linux build 25 minutes at 3 jobs, deep in swap (with GCC 16 it did not
  finish in 59); clang-cl 3.2 GB for `protocol.cpp` and the plugin 7.5
  minutes. After: the heaviest Linux compile is `message_make.cpp` at
  2.4 GB (`protocol.cpp` 1.4, `endpoint.cpp` 1.7, `play.cpp` 1.0), the
  Linux build 3.5 minutes; clang-cl at most 1.7 GB, the plugin 3.5 minutes.
  Locally (GCC 16, one file): `play.cpp` 3.3 → 1.0 GB, `session.cpp`
  1.7 → 0.3 GB, copying a `Message` alone 1.5 GB → nothing. CI's build
  report (`.github/actions/build-report`) lists the heaviest compiles of
  each run.
