# The script bench

Our scripts outside the game, as harsh as the game: what redscript-vm and
the tests' stand-ins forgive, what the bench does about it, and what stays
forgiven. How to run and write the tests: [testing.md](testing.md),
"Running the scripts outside the game".

## Where the tests are kinder than the game

On 2026-12-23 a change passed 214 script tests and made both games
recreate every NPC ten times a second. Each row is one way that can
happen again. "Bench": what answers it now ("live": in a living world,
below); "static": a check of the source; "session": the plugin's own code under
the scripts (`bench/`, below); "open": nothing does.

### The script VM

<!-- prettier-ignore -->
| The game | redscript-vm | Source | Bench |
| --- | --- | --- | --- |
| a struct, array or handle a call returned, given to a native's `script_ref`: another value, one constant for 39 NPCs | the value itself | `engine/re.md` §13.453 | refused by name in our code; static `scripts-temporaries.py` |
| an array intrinsic or an index on a call's result: some other variable | the value itself | `engine/re.md` §13.8 | the same |
| a struct field of a call's result: refused by redscript 1.0, not seen in game | the value itself | `engine/re.md` §13.8 (2.5-untested) | the same |
| `let id: TweakDBID;` holds the bundle's record 0, a perk's | the same (scc writes the constant) | `engine/re.md` §13.8, `Tests.reds` `TestDefaults` | as the game; static `scripts-uninitialized.py` |
| a native struct's fields before anyone set them: what the slot held | zeros (scc emits `Construct` with no argument for a bare struct local) | `engine/presence.md` "Bullets", `engine/autopilot.md` §14.1.3 (2.5-untested) | static `scripts-uninitialized.py` |
| a local declared in a loop is made once, at the function's entry | the same: its declaration's own bytecode runs each turn | `engine/re.md` §13.406 | as the game |
| `c ? w : null` into a wref releases a strong reference; the object is freed under its owner after a few rounds | nothing: objects are collected, not counted | `engine/re.md` §13.406 | named when it runs in our code, whatever holds the wref; static `scripts-wrefnull.py` |
| a wref to an entity that left the world reads as nothing | it stays | the engine's handles, `engine/re.md` §13.98 | reads as nothing once deleted (live) |
| a call or a field on nothing: logged, skipped, and the function goes on; `x = nobody.F()` leaves x as it was, a reference comes back null | the test fails there | `testing.md`, "Not the game"; the 2.51 exe's own VM (2026-12-24) | the same, and listed (live): a local or a parameter keeps its value, elsewhere the type's default |
| a function over some 100 else-if branches or 850 lines dies at its first call | runs | AGENTS.md, `RunCommand` | static `scripts-size.py` |
| a method defined twice dies at its first call | the second wins; of two stubs of one native, the first found | `engine/re.md` §13.8 | static `scripts-duplicates.py`, our tests too |
| `RandF`, `RandRange` | drew from the system's entropy until 2026-12-24: a test could differ from run to run | `vm/src/native.rs` | seeded |
| `RoundF` truncates (2.6: 2), `RoundMath` is trunc(x + 0.5); a Float out of range or not a number becomes the lowest Int32, a Uint32 takes the low half of 64 bits | rounded, saturated | the 2.51 exe's own natives called outside the game (2026-12-24) | as the exe (`Harsh.reds`); a Double's casts taken to be alike, not measured |
| `StrSplit` leaves empty pieces out unless `includeEmpty`; `ItemID.CreateFromSeedWithOffset` numbers each id it makes, so one made again is another | the pieces kept; the two alike | the game's own VM (2026-12-24); `engine/loot.md` §13.482 | as the exe |
| `FloatToString` has six decimals (the same source); a Float in an `s"…"` too (`testing.md`, "What the game runs caught") | the shortest text | | `FloatToString` as the exe; `s"…"`: open: 43 tests' expected lines hold the short one |

### Time and order

<!-- prettier-ignore -->
| The game | The tests | Source | Bench |
| --- | --- | --- | --- |
| a delayed callback runs, on the next frame at the soonest | counted, never run | `Tick.reds`' own stand-in | runs when due (live) |
| a session begun inside a tick leaves that tick to finish and schedule again: two ticks a frame for a whole session | the test called `OnTick` itself | `netcode.md`, "One tick a frame" | two chains of one callback, 5 frames in a row, are named (live) |
| `CreateEntity` answers an id at once; `GetEntity` answers a body frames later, attached later still; a horn on it before that crashed a guest | the scene's bodies are there and attached | `engine/vehicles.md` §13.417 | the body comes, then attaches (live), 0.23 s later as at the game's median (`engine/measurements.md`, "Delays"), up to 7 s with `VM_HOSTILE=1`; an order to it before that is named |
| a deleted body is gone, its stub maybe not made yet | `TandemVmRemove` by hand | `engine/vehicles.md` §13.140 | gone with its weak references (live) |
| the script tick stops behind a loading screen while the engine's frames and the session go on; world time stands still in a menu | one clock, moved by the test | `engine/time.md`, `observer.md` | `TandemVmPause` (live), `VmBench.Stall` (session) |
| past 65 536 s a Float clock moves by 1/128 s | the same, when the test sets such a clock | `engine/time.md`, "Timers" | `Clocks.reds`; static `scripts-clocks.py` |
| hooks of entities, AI, hits and state machines run on job threads, several at once | one thread | `engine/combat.md` §13.226, §13.227; `engine/re.md` §13.229 | static `scripts-threads.py`; the interleaving itself: open |
| the net thread changes the session's record between two natives of one tick | the record is the test's | [traffic.md](traffic.md); #1068 | `NetBetweenNatives(N)`: a pass of the real net thread before every Nth native (session) |
| a status effect asked for is applied a frame later | at once | `engine/combat.md` §13.10 | open |

### What the engine answers

<!-- prettier-ignore -->
| The game | The tests | Source | Bench |
| --- | --- | --- | --- |
| `GetNPCsAroundObject` leaves out NPCs that are there, for half a second or for good | lists every one in range | `../architecture/npcs.md` "Inside the plugin"; #1113 | some missing for a few rounds in a hostile world (live) |
| an entity's id given to another body, in another record | the test does it by hand | #978, `npcs::Reborn` | open |
| `TDBID.ToStringDEBUG` is empty without CET | the name | AGENTS.md, "Record names" | static `record-names.py` |
| the street's bodies come and go by themselves | only the test's | `engine/vehicles.md` §13.400 | open |
| ground, navigation, line of sight, workspots | nothing found | `testing.md`, "The engine's defaults" | open: core's doctests where a rule holds it (`landing.hpp`) |

### Our own natives

<!-- prettier-ignore -->
| The game | The tests | Source | Bench |
| --- | --- | --- | --- |
| 1 615 natives of the plugin: rules of core, the Runtime's queues and snapshots | script stubs, some of them core's rules written again by hand | `tests/scripts/*.reds` | 1,596 of the 1,615 are the plugin's own code (session) |
| what the session answers changes by itself: owners, links, hand-overs | what the test set | #1068, #1100 | real endpoints on both sides (session) |
| the messages our scripts cause are judged by the referee | a string the stub recorded | `sim.md` | a referee on every partner's wire (session) |

## A living world

A test class named `TandemVmTestLive*` runs in one (redscript-vm
`live.rs`); `TandemVmFrame(seconds)` is a frame of it:

- `DelayCallback`, `DelayEvent` and `QueueRequest` run when due, never in
  the frame that asked; world time stands still under `TandemVmPause(true)`,
  engine time never.
- `CreateEntity` answers an id; the body (a `VmCar` for a `Vehicle.` record,
  else a `VmNpc`) comes 0.23 s later and attaches on the next frame. Deleted,
  it goes with every weak reference to it.
- A call or a field on nothing is skipped with its type's default, a native
  with no answer gives its type's default; `VM_REPORT=1` lists both.
- After every frame, whatever the test: no body of ours that no script of
  ours holds the id of for 60 frames (reached from our systems and the
  callbacks that wait), no body held as `body` by two of our objects, no
  callback chain that runs twice a frame for 5 frames, no order to a body
  not attached yet.
- `VM_SEED=N` (default 1) and `VM_HOSTILE=1`: late bodies, late attaches.
  The same seed, the same run.

- A switch of the bench (`TandemBench*`) the library does not have fails the
  test: it would have passed on a scene it never made.
- `VM_TEMPORARIES=wrong`: a call's result given to a native's `script_ref`
  is not refused but read as one wrong value, to see what a player got.

A `TestRefuses*` test passes when the run fails (`Harsh.reds`: each harsh
rule, tried). Each test runs in a process of its own, 300 s at most
(`VM_TEST_SECONDS`): a crash or an endless loop is that test's failure. The
script machine is made once and copied with the process, so each test starts
on one nobody has touched (281 tests: 97 s before, 39 s since, 2026-12-24).

## The plugin under the scripts

`bench/` builds plugin/src for Linux as `libtandem_bench.so`: the natives as
they are, the real Runtime, net thread (net_thread.cpp) and Endpoint. The
runner loads it (`TANDEM_BENCH_LIB`) for the test classes named
`TandemVmTestReal*`, which run the whole of `TandemSystem`'s tick in a
living world. `task scripts:sessions` runs them, some 20 minutes;
`scripts:test` skips them, and says so.

- **Getting it**: CI builds it on the pushes that touch it to `main`,
  `rc-*` and `bench-*`, elsewhere by hand (`gh workflow run bench --ref
BRANCH`; `.github/workflows/bench.yaml`, artifact `script-bench`);
  `tools/bench-lib.sh fetch` puts the one of this tree's sources into
  `~/.cache/tandem/bench/`, as `task scripts:sessions` does first.
- **The shim** (`bench/shim`): the value types of RED4ext and RedLib the
  plugin names, and `RTTI_DEFINE_CLASS` made into a table of natives. A
  native's types are checked against its `.reds` in CI (`bench/check.py`)
  and its bytes at each call. TandemLobby and TandemPilotNative (19
  natives) need Windows or the engine's own types and are left out.
- **The engine is not there.** `bench/stubs.py` writes a stub for each
  function of it the plugin calls (some 150). One that returns nothing or a
  number is noted and answers 0, the native goes on; one that returns a
  string or a struct ends the native, whose answer is its type's default.
  `bench/src/engine.cpp` answers what a session needs: every feature on, the
  quest freeze held as told, the dispose gate open. `TandemBench.EngineAsked`
  lists the rest, `VM_REPORT=1` every native and game call that got a default.
- **Time is the test's.** Every clock the library reads is the bench's
  (`-Wl,--wrap`); the net thread runs one pass at a time and only while a
  native waits for it. The same test and seed, the same run.
- **The others** (`bench/src/partner.cpp`) are real endpoints without a
  socket, on a wire with a latency, a longer one for reliable words if asked
  (`ReliableLag`), the session moving on between two natives of one tick
  (`NetBetweenNatives`) or after each list they answer (`NetAfterLists`);
  each says its V's place, its cars and NPCs, answers
  hand-overs and trades, and has a referee. `PartnerStreet` has one run a street a
  real run saw (testing.md, "A recorded street"); with `TANDEM_BENCH_LOGS=FOLDER`
  both games' logs are written as files.
- **After every frame** (`VmBench.Check`), whatever the test: no finding of
  a referee, no degradation the bench's missing engine does not explain, the
  scripts and the engine's hook agree on the freeze, each vehicle the
  session shows near our V has a body here within 10 s. And the living
  world's own checks.
- `VM_LOG=1` prints the plugin's log. `VM_RULES=1` runs the ordinary tests
  on core's own rules in place of their copies: 20 fail for want of what
  their stub recorded or was told, none for another answer (2026-12-24, rc-041e).

What it cannot say: what the engine does with an order (a teleport, a
spawn that lands, an animation), nor how long anything takes.

## Alone

While nobody plays with us the game must be the game's own. `task
scripts:solo` (`tools/scripts-solo.py`, some 2 minutes, needs the game's
bundle) runs every place where the game runs a script of ours: each method we
wrap, each callback and method of our systems the game calls, and each of the
objects our code gave the game while alone (the tick, a menu entry). On the
plugin's own natives, with no session, 200 times each in a process of its own;
every function of the game answers something made up (`vm/src/solo.rs`): an
object, null, true, false, a name or a class the asking function itself names.
Nothing of the game's bears a mark of ours then (a name with "Tandem").

Kept, and judged against `tools/scripts-solo.known` (a line each, with its
reason; one of a place that is no more fails, one not seen is said):

- `game`: a function of the game called whose name does not say it reads
  (Get, Is, Has, Find…), but for calls on an object our own code just made
  that hand it nothing of the game's;
- `field`: a field of an object of the game's written;
- `engine`: an engine function the plugin asked for;
- `hands`: a native of ours given an object of the game's, or an entity's id,
  by a name that does not only ask: the plugin may act on its next frame,
  which never comes here;
- `unseen`: a place that never ran to its end;
- `wrap`: a wrap that does not run the game's own exactly once, with the
  arguments it was given, and hand its answer on;
- `session`: a session begun.

Four faults planted on purpose (`tests/solo/Faults.reds`), a place that never
ends and one that ends its process run beside the real ones each time: a machine that does not see one
of them fails the check. Before the tick, a few of the other places run, for
what they leave it to take up.

`tools/scripts-solo.answers`: what a function of the game really answers,
where a core rule behind a native acts on some values alone (a bike's seating
template). Without it such a place looks quiet.

It cannot see: what the plugin's own hooks in the engine do (`plugin/src/engine`
is not here), a change made by a function named like a question, a write into
a struct or a list inside an object of the game's, a condition no made-up
answer met in 200 runs.

## The cost of a tick

`task scripts:cost` (`tools/scripts-cost.py`) plays a busy street's rounds
(`tests/scripts/Cost.reds`: the host's share of 75, 150 and 300 NPCs, 10
rounds then 2 s of frames at 60 fps as `Tick` runs them, the round over
frames and the slower part's slices, npcs.md "The round in slices", each
frame a step; 100 cars) and counts bytecode instructions, array elements copied (`for x in
this.m_list` copies the list) and scanned, and calls into the engine or the
plugin, by section of the tick (`TandemNative.PerfMark`). `cost.tsv` keeps
the counts; a section that grows by more than 10% fails. `write` keeps new
ones, `show` names the heaviest functions, `callers` who
makes each engine call and who asks each function, `read FILE...` compares counts
kept with `VM_COST_OUT`.

`TandemVmTestRealWhole` (`task scripts:sessions -- TandemVmTestRealWhole`)
counts the whole tick of a guest on the plugin's own code, alone and among
110 people and ten cars; with `VM_COST_OUT=FILE` its counts are kept, for
`tools/scripts-cost.py callers FILE`. In the VM the texts are not merged into
the game's: `TandemText.Get` builds the English ones at each call there
(`revive`, `time`), not in game.

A count is not a time: it leaves out what the engine does inside a call. A
cheaper count is a gain only once `perf:` lines in game say so. How far the
two agree (pair-crowd-crossings, the host with 125 NPCs, rc-041d and
share-even-3e, 2026-12-24):

- The order of the sections is the count's, and a section made of
  instructions (budget, around, reborn) follows its count to some 40%.
- A call is worth 10 instructions in the cheap sections and some 100 in
  `npc listed`, which fell by 2 to 16% where its instructions fell by 57%.
  The weight of 12 is right for the cheap ones alone: look at the calls
  (`callers`) before the sum.
- A time is the moment's: the same round took 9 ms on average and 45 in the
  host's slow ticks, 115 of 116 of which fell while the partner's game on the
  same machine loaded or had just arrived. Compare like with like (the
  per-minute means, or slow ticks of the same cause); 31 ns an instruction is
  a slow tick's, an ordinary one's is 3 to 5 times less.

## What it has been shown to catch

A fault already fixed, its code put back, the tests run on it. "Knew": a
check or a test written with that fault in mind proves only that it works,
not that the bench finds what nobody has met yet.

<!-- prettier-ignore -->
| Fault | Caught by | Knew it |
| --- | --- | --- |
| share-even's look-up (3584ce5d7, 2026-12-23) | 17 tests of `NpcShare.reds` and `HeldBack.reds`; all had passed before | the check (a temporary in a `script_ref`), not the tests |
| two ticks a frame for a whole session (#1079, 8e89f6fa1) | `TestJoinFromARunningGame`, twice: two chains named, and the plugin's own `tick twice` | the chains' check; not the plugin's line, which any session test fails on |
| a horn on a body not attached yet (74c248886) | `TestTheHostsStreet` | the check |
| a leftover handed over as another game's proxy (#1100, 8c100f0d9) | `TestTheirCarsLeftToUs`; no session test written before it: none left us a car the host then had again | the test and the check |
| a car just given read as an orphan (#1068, d987ff9af, ea549e396) | `TestHostileCarsHandedOverSlowly`: 12 of some 100 hand-overs; not in 60 hand-overs at 30 frames a second | the test and `NetAfterLists`; not what failed: the guest runs 12 cars of 10, a vehicle has no body here for 10 s |
| the conditional's null in a wref (c290129f2) | no test, the 19 of whole sessions included: none runs one of those lines over a held object; `scripts-wrefnull.py` reads the bytecode and does | the check |

Not known before (2026-12-24; found by reading, after a false alarm of the
bench, then shown and measured by it): a car of ours we take out of our world, there
for some frames more, taken as the body of the host's car at its place, which
then stood without one for 1.4 to 3 s (`TestOursSlowToLeave*`; #1230).

Written knowing a fault, all of them: the temporaries, the wref's null, an
order to a body not attached yet (the horn, 74c248886), two chains of one
callback (the double tick), a body nobody tracks (b3290dc48), a body held
twice (#1100). Written without one: a test's own process, the numbers of the
exe, deleted bodies' weak references, a save loaded twice inside a session,
the referee and the degradations read after every frame.
