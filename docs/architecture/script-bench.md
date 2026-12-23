# The script bench

Our scripts outside the game, as harsh as the game: what redscript-vm and
the tests' stand-ins forgive, what the bench does about it, and what stays
forgiven. How to run and write the tests: [testing.md](testing.md),
"Running the scripts outside the game".

## Where the tests are kinder than the game

On 2026-12-23 a change passed 214 script tests and made both games
recreate every NPC ten times a second. Each row is one way that can
happen again. "Bench": what answers it now ("live": a living world only,
below); "static": a check of the source; "open": nothing does.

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
| `c ? w : null` into a wref releases a strong reference; the object is freed under its owner after a few rounds | nothing: objects are collected, not counted | `engine/re.md` §13.406 | the release is named where it happens, in our code; static `scripts-wrefnull.py` |
| a wref to an entity that left the world reads as nothing | it stays | the engine's handles, `engine/re.md` §13.98 | reads as nothing once deleted (live) |
| a call or a field on nothing: logged, skipped, the type's default, and the function goes on | the test fails there | `testing.md`, "Not the game" | skipped as the game does and listed (live) |
| a function over some 100 else-if branches or 850 lines dies at its first call | runs | AGENTS.md, `RunCommand` | static `scripts-size.py` |
| a method defined twice dies at its first call | the second wins | `engine/re.md` §13.8 | static `scripts-duplicates.py` |
| `RandF`, `RandRange` | drew from the system's entropy until 2026-12-24: a test could differ from run to run | `vm/src/native.rs` | seeded |
| a Float outside Int32, or not a number, cast to an integer | saturates (Rust) where x86 gives 0x80000000 | not measured | open |
| a Float's text | approximate | `testing.md`, "Not the game" | open |

### Time and order

<!-- prettier-ignore -->
| The game | The tests | Source | Bench |
| --- | --- | --- | --- |
| a delayed callback runs, on the next frame at the soonest | counted, never run | `Tick.reds`' own stand-in | runs when due (live) |
| a session begun inside a tick leaves that tick to finish and schedule again: two ticks a frame for a whole session | the test called `OnTick` itself | `netcode.md`, "One tick a frame" | two chains of one callback, 5 frames in a row, are named (live) |
| `CreateEntity` answers an id at once; `GetEntity` answers a body frames later, attached later still; a horn on it before that crashed a guest | the scene's bodies are there and attached | `engine/vehicles.md` §13.417 | the body comes, then attaches (live), late in a hostile world |
| a deleted body is gone, its stub maybe not made yet | `TandemVmRemove` by hand | `engine/vehicles.md` §13.140 | gone with its weak references (live) |
| the script tick stops behind a loading screen while the engine's frames and the session go on; world time stands still in a menu | one clock, moved by the test | `engine/time.md`, `observer.md` | `TandemVmPause`, `TandemBench.Net` (live) |
| past 65 536 s a Float clock moves by 1/128 s | the same, when the test sets such a clock | `engine/time.md`, "Timers" | `Clocks.reds`; static `scripts-clocks.py` |
| hooks of entities, AI, hits and state machines run on job threads, several at once | one thread | `engine/combat.md` §13.226, §13.227; `engine/re.md` §13.229 | static `scripts-threads.py`; the interleaving itself: open |
| the net thread changes the session's record between two natives of one tick | the record is the test's | `traffic.md`; #1068 | a pass of the real net thread between natives (live, `NetBetweenNatives`) |
| a status effect asked for is applied a frame later | at once | `engine/combat.md` §13.10 | open |

### What the engine answers

<!-- prettier-ignore -->
| The game | The tests | Source | Bench |
| --- | --- | --- | --- |
| `GetNPCsAroundObject` leaves out NPCs that are there, for half a second or for good | lists every one in range | `../architecture/npcs.md` "Inside the plugin"; #1113 | some missing for some rounds (hostile) |
| an entity's id given to another body, in another record | the test does it by hand | #978, `npcs::Reborn` | open |
| `TDBID.ToStringDEBUG` is empty without CET | the name | AGENTS.md, "Record names" | static `record-names.py` |
| the street's bodies come and go by themselves | only the test's | `engine/vehicles.md` §13.400 | open |
| ground, navigation, line of sight, workspots | nothing found | `testing.md`, "The engine's defaults" | open: core's doctests where a rule holds it (`landing.hpp`) |

### Our own natives

<!-- prettier-ignore -->
| The game | The tests | Source | Bench |
| --- | --- | --- | --- |
| 1 615 natives of the plugin: rules of core, the Runtime's queues and snapshots | script stubs, some of them core's rules written again by hand | `tests/scripts/*.reds` | the plugin's own code (below) |
| what the session answers changes by itself: owners, links, hand-overs | what the test set | #1068, #1100 | a real session with real partners (live) |
| the messages our scripts cause are judged by the referee | a string the stub recorded | `sim.md` | every partner is refereed (live) |
