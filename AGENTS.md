# AI agents guide — tandem

From-scratch co-op mod for Cyberpunk 2077 patch 2.50: a RED4ext plugin (C++,
Windows DLL cross-compiled on Linux), a mock second player and tests on
Linux, a Go UDP relay shipped as a Nix OCI image for Kubernetes.

**Read first:** [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md), the core
(authority table, threading, protocol, roadmap, index), then only the
`docs/architecture/<topic>.md` files your task touches. Engine facts, each
with a source and a tag: `docs/research/engine/<topic>.md`, indexed by
section number in `docs/research/engine-knowledge.md`.

Where things are (`core/`, `plugin/`, `peer/`, `tests/`, `relay/`, `nix/`,
`deploy/`, `deps/`, `scripts/`, `tweaks/`, `dist/`, `cmake/`, `docs/`, `tools/`,
`vendor/`, `.github/workflows/`) and the toolchain: ARCHITECTURE.md,
Components. The repository is published (MIT, `LICENSE`): keep personal data,
real addresses and credentials out of it (tests use documentation
addresses, 192.0.2.x / 198.51.100.x / 203.0.113.x, and fake names).

## Environment

- **Linux only.** `direnv allow` loads devenv (`devenv.nix`); outside
  direnv: `devenv shell -- task <name>`.
- Entering the shell **runs treefmt over the tree**: files you wrote get
  reformatted (`.clang-format`: LLVM style, 100 columns).
- Every compile goes through **ccache**, one cache per machine shared by
  all worktrees (`~/.cache/tandem/ccache`); `TANDEM_CCACHE=0` turns it off.
  Settings, sizes and the debug-path caveat:
  `docs/architecture/testing.md`, "The compiler cache".

## Commands (Taskfile.yml)

| Task                               | What                                                         |
| ---------------------------------- | ------------------------------------------------------------ |
| `task build`                       | plugin + Linux build                                         |
| `task build:plugin`                | `build/windows/plugin/tandem.dll` (+ `.pdb`)                 |
| `task test`                        | core tests (unit + loopback UDP + through a real relay)      |
| `task peer -- …`                   | run the mock player (`host --mode mirror` by default)        |
| `task relay:run`                   | a local relay open to any host (testing only)                |
| `task relay:test`                  | relay vet + tests with the race detector                     |
| `task pilot:test`                  | the test pilot: vet, tests, every routine on its simulator   |
| `task relay:image`                 | relay OCI image via Nix (`result-relay-image`; `:arm64` too) |
| `task k8s:check`                   | render the kustomize base and overlays, validate them        |
| `task check`                       | all of the above, and the four checks below                  |
| `task natives:check`               | each `*Natives.reds` matches its `.cpp` (types, fields)      |
| `task scripts:check`               | compile `scripts/tandem` as the game does (seconds, no game) |
| `task engine:check`                | the plugin's startup checks against the exe in `.cache/re`   |
| `task bounds:check`                | every list and text of a message bounded in `proto::Decode`  |
| `task guards:check`                | no `__try` outside `guarded.hpp`; its handlers in the DLL    |
| `task workspots:check`             | no workspot our code uses carries a status effect            |
| `task strings:check`               | player-facing texts only from `Text.reds`, English + French  |
| `task menu:check`                  | co-op menu: settings rows aligned, texts EN + FR, no dupes   |
| `task threads:check`               | script hooks that may run on job threads only read and queue |
| `task clocks:check`                | no script time on real time compared with one on world time  |
| `task wraps:check`                 | each wrapped vanilla method recorded as read; none changed   |
| `task scripts:test`                | our scripts run in redscript-vm on tests/scripts, no game    |
| `task scripts:sessions`            | whole sessions on the plugin's own code, no game (20 min)    |
| `task scripts:solo`                | without a session nothing of ours touches the world (3 min)  |
| `task hooks:check`                 | each engine hook says what it does without a session         |
| `task scripts:cost`                | a busy street's tick, counted in the VM; fails on +10%       |
| `task logic:check`                 | no new script function full of decisions: rules go in core   |
| `task refs:check`                  | script calls of ours and our TweakDB records exist           |
| `task names:check`                 | record names table, none compared; mock/sim records 2.50's   |
| `task scenarios:check`             | scenarios name real peer flags, commands, helpers, log lines |
| `task tools:test`                  | the test tools on folders that answer as games do            |
| `task degraded:check`              | degradation ids: catalogue, texts EN + FR, doc rows, uses    |
| `task exceptions:check`            | story exception file: lines, sections, entries resolve       |
| `task coverage:check`              | coverage map: rows name real scenarios, regression marks     |
| `task docs:check`                  | doc links and § numbers resolve; no fact lost since HEAD     |
| `task story:audit`                 | every quest on paper: story rules against a baseline         |
| `task mods:check DIR=…`            | other mods' script hooks against tandem's (conflicts)        |
| `task scenario -- …`               | in-game scenarios against the mock player (NAME, all, list)  |
| `task sweep -- …`                  | scenarios by role, failures by class; `regression`: the set  |
| `task sim -- …`                    | the simulated second game against the real one (`sim.md`)    |
| `task sim:fuzz K=N`                | N seeds of simulated games against each other, refereed      |
| `task sim:fuzz K=N -- --players 4` | the same as parties of 3 or 4 (CI: the Fuzz workflow)        |
| `task sim:fuzz:asan K=N`           | the same under AddressSanitizer (its own `build/asan`)       |
| `task deploy`                      | copy the DLL to the game machine (`GAME_HOST`, default anya) |
| `task logs`                        | follow the plugin's log on the game machine                  |
| `task deps:fetch`                  | the official releases the zip ships: `build/deps/stage`      |
| `task deps:src`                    | the mods' pinned sources, patched (`build/deps/src`)         |
| `task deps:build`                  | the mods from source (not shipped): `build/deps/stage`       |
| `task package`                     | the release zip and its symbols zip (`build/package/`)       |
| `task release:check`               | a built release zip: layout, files, versions, symbols        |
| `task ccache:stats`                | this machine's compiler cache: size, hits (`:clear` empties) |
| `task re:ground -- …`              | ground under a spot, from the game's collision (opt-in Wine) |
| `task re:sectors -- …`             | placed nodes in the game's sectors (opt-in Wine: tools/re)   |
| `task patch:diff -- OLD NEW`       | what a game patch changed for tandem: checks, hashes, RTTI   |

Run what your change can break before saying it works. The C++ builds and
tests run in **CI** (`.github/workflows/ci.yaml`, on every push and pull
request): `core build (Linux)` and the `core tests` jobs are `task test`,
`plugin (Windows, clang-cl)` is `task build:plugin` (its `tandem.dll`,
`tandem-report.exe` and their `.pdb` are the run's artifact). Do not run them on the laptop (it runs out
of memory); push the branch and read the run (Git, below). Locally, the
cheap ones: `task relay:test` for `relay/`, `task pilot:test` for
`tools/pilot/`, `task k8s:check` for `deploy/`,
`task natives:check`, `task guards:check`, `task engine:check`, `task strings:check`, `task menu:check`,
`task threads:check`, `task clocks:check`, `task wraps:check`, `task logic:check`, `task refs:check`, `task names:check`, `task scenarios:check`,
`task degraded:check`, `task exceptions:check`, `task coverage:check` and `task docs:check`;
`task scripts:check` for `scripts/` needs the game machine, or its cached base
(`GAME_HOST=offline.invalid`), as does `task scripts:test`.

`tools/ci-build.py COMMIT` fetches CI's DLL and mock player of a pushed
commit into the worktree: use it for in-game tests instead of a build.
`tools/build.sh TASK…` builds where there is room (Git, below), when a
build must happen outside CI (an in-game test on the game machine).
`tools/remote.sh TASK…` runs a task on the game machine (more cores, its own
build slots) and copies the DLL, `.pdb` and `tandem-peer` back; then
`TANDEM_PREBUILT=1 tools/scenario.sh …` deploys that DLL as is. Details:
`docs/architecture/testing.md`.

## Rules

### Code provenance

- **Never copy code from CyberpunkMP, Night City Online or the campaign
  fork** (Tilted Phoques' source-available licence). Facts (hashes, offsets,
  measured numbers, what crashed) are fine and are cited in
  `docs/research/`. Codeware, RED4ext.SDK, RedLib and SharedPunk are MIT:
  their code may be used with attribution.

### Protocol (`core/include/tandem/protocol.hpp`)

- Messages are alternatives of `MessageVariant`: **append new ones at the
  end**, never reorder or remove. Any change to an existing message bumps
  `kProtocolVersion`. Add the message to `NameOf`, pick its channel in
  `ChannelOf`, add a round-trip case to `tests/protocol_test.cpp`, and
  give it its referee rules (`peer/sim/src/referee.cpp`): its `SaidBy`
  line (who may send it: without one, the referee does not compile) and
  its checks, with a case in `tests/referee_test.cpp`. A violation fails
  any test that does not expect it (`test::ExpectReferee`).
- Code uses `proto::Message` (and `SessionEvent`), a `ClosedVariant`
  (`tandem/closed_variant.hpp`): std::visit, get_if, holds_alternative and
  index() work as on the variant, but its copies, moves and conversions are
  compiled only in `core/src/message*.cpp` (`session_event*.cpp`). Keep it
  that way: no `std::variant<…every message…>` by value elsewhere, no
  `emplace`, no `in_place_index`; libstdc++ compiles each of those in O(N²)
  for N alternatives, GBs of compiler memory per translation unit
  (`docs/architecture/testing.md`, "Compile memory").
- A message's `std::vector` or `std::string` gets its bound in
  `proto::Decode` (what the game can produce, the sender cutting to it) and
  stays under `kMaxPacketBytes`: `task bounds:check` refuses one without.
- High-rate messages stay small (`PlayerState` < 64 bytes is tested). A
  stream sent every frame or tick goes in `tests/budget_test.cpp` (256
  kbit/s each way) with a relevance rate; compact wire forms are encoded
  and decoded inside `Endpoint` (`docs/architecture/netcode.md`).
- `Hello`'s first two fields (magic, version) never move: a host reads them
  from a `Hello` it cannot decode and refuses it in words
  (`PeekHelloVersion`).
- Phantom Liberty is required on every game, checked at startup and at a
  join; why and how: `docs/architecture/release.md`.
- Consistency (`docs/architecture/consistency.md`): a state message is
  idempotent (the receiver drops a repeat); a new domain of host-owned state
  goes into the host's digests and its resync (`Endpoint::DigestFor`,
  `SendDomainsTo`). A one-shot event (a hit, a reward) is listed in
  `consistency::IsOneShot`; a time-sensitive one the game queues gets an
  age limit (`consistency::DropStale`).
- Absolute times are `uint64_t` microseconds on the host clock; never store
  them in a float.
- A new public `Endpoint` call that changes what it keeps or says traces
  itself (`Record`, or `m_tracer->Call`/`Invoke` with its line in
  `trace::ApplyCall`/`ApplyInvoke`): golden traces replay every call
  (`docs/architecture/recordings.md`, "Golden traces").

### Plugin threading

- The net thread owns the `Endpoint` and never calls into the engine.
- The game thread never touches the socket. Exchange data through queues.
- Engine callbacks reached from redscript may run on job threads: enqueue
  only; change state on the game thread's frame tick.
- No lock of ours is held across an engine call: one that waits stops
  every thread taking that lock, the net thread too (`ModRecords`). An
  engine hook logs after releasing its lock (`engine/quests.cpp`).

### Plugin sources and scripts

- Every file that includes RED4ext SDK headers starts with
  `#include <RED4ext/RED4ext.hpp>` in **its own include group** (a blank line
  after it): the SDK's headers only compile after it, and clang-format would
  sort it below the others inside a shared group.
- Use `__builtin_offsetof` in `static_assert`s: the MSVC CRT's `offsetof` is
  not a constant expression under clang.
- **A redscript compile error disables every script in the game.** Run
  `task scripts:check` after every `.reds` change (`task deploy`, `reload`
  and `check` run it too): it compiles `scripts/tandem` with redscript
  0.5.32 (what the zip ships) and 1.0.5 (the rewrite players move to;
  `nix/redscript.nix`, `deps.md` "redscript": structs without `new`,
  members `public` when another class uses them) against the game's original bundle and the
  other mods' scripts (Codeware, ArchiveXL…), copied read-only from the game
  machine into `~/.cache/tandem/redscript-base`, and prints errors as the
  game's log does. It also refuses the two traps below. Still check vanilla
  and Codeware names before using them (NCO's working 2.5 scripts and
  Codeware's `scripts/` are good references; the game's own scripts as
  text at its version: `tools/scripts-decompile.sh`): a name that compiles
  can still be the wrong one.
- **Delete a body Codeware spawned with `TandemEntities.Delete`**
  (`Entities.reds`), never `DynamicEntitySystem.DeleteEntity`: deleted
  before its stub exists, it is freed under the population system
  (`docs/research/engine/vehicles.md` §13.140); a vehicle deleted from a
  script tick beside the scene's detach phase froze the game, so it hands
  vehicles to the plugin's gated deletion (§13.416).
- **A wrap is written against one body of the game's method**: a new
  `@wrapMethod` gets its row in `tools/scripts-wraps.known` once the
  vanilla method is read (`tools/scripts-wraps.py write`); after a game
  patch, `task wraps:check` (with the new `final.reds`,
  `tools/scripts-decompile.sh -f`) lists every wrapped method whose body
  changed: read each beside our wrap before writing the table again
  (2.50 to 2.51: four, the menus' in `Coop.reds`).
- **No script method defined twice** (look after every merge): redscript
  compiles a class with two definitions of one method silently, and the game
  then dies in the script VM (frozen after the loading screen) at its first
  call (`tools/scripts-duplicates.py`).
- **Give every value-type local a value where it is declared**
  (`let id = TDBID.None();`, `n"None"`, `EntityID.FromHash(0ul)`, `0.0`,
  `Vector4(…)`): the script VM does not clear `let x: TweakDBID;`, and a
  path that reads it before assigning it gets whatever the slot held (a
  perk's record sent as V's car, 2026-11-18;
  `tools/scripts-uninitialized.py`). A local assigned on every path before
  any read may keep its bare declaration with the comment
  `// assigned on every path` on that line.
- **Never read a record's name to decide**: `TDBID.ToStringDEBUG` is empty
  unless CET supplies TweakDB's names (a clean install has none). Compare
  ids (`t"…"`) or read the record (type, tags, fields; core's
  `records::KindsOf`); a log names a record with `TandemNames.Of(id)`, our
  own table (`core/src/record_names.inc`; after naming a new record:
  `tools/record-names.py write`). `task names:check` (scripts:check,
  scenarios:check, CI) refuses `ToStringDEBUG` elsewhere, a name compared,
  a stale table and a scenario's wildcard record (`$VEHICLE`)
  (mod-compat.md, "Record names").
- **No array intrinsic or struct field on a call's result**: put it in a
  local first (`let players = system.PuppetPlayers();`). The VM reads
  `ArrayContains(f(), x)`, `ArraySize(f())`, `f()[i]` or
  `GetWorldPosition().X` from some other variable: the police forgot
  every remote V's level on the tick it was learnt (2026-11-21;
  `tools/scripts-temporaries.py`). Same for a struct, array or handle
  passed to a `script_ref<>` from a call or a cast:
  `EntityID.ToHash(npc.GetEntityID())` hashed some other id, and the NPC
  share admitted every NPC as new on every round (2026-12-23;
  research `re.md` §13.453).
- **No `c ? w : null` into a wref**: write the if
  (`let e: wref<T> = null; if c { e = w; }`). redscript emits that `null` bare, and the VM
  releases the wref's old object as a strong reference: in a loop it freed
  a journal entry the journal still held, every host crashed 40 s in
  (2026-12-20; research `re.md` §13.406; `tools/scripts-wrefnull.py`, run
  by `scripts:check` on the compiled code).
- **Keep the answer of a function that returns a `ref` from a `wref`**
  (`let slots = TandemPartyHud.CarSlots(…);`): called as a plain statement,
  the VM writes the dropped answer to address 8 and the game is gone
  (research `re.md` §13.481; `tools/scripts-droppedref.py`, run by
  `scripts:check`).
- **No field holds an entity by `ref`** (`array<ref<NPCPuppet>>` neither):
  a session outlives a load, and an NPC held past its world released its
  persistent state once too often (research `re.md` §13.642). A `wref`, or
  its EntityID; `// held: <until when>` above one that must
  (`tools/scripts-held.py`, run by `scripts:check`).
- **Never look an item up by an id made again** from its record and seed
  (`CreateFromSeedWithOffset`; `FromTDBID` of a unique record): each gets a
  new running number the inventory and `==` compare. Find it in
  `GetItemList` by record and seed, use its own id (`loot.md` §13.482;
  `tools/scripts-madeid.py`).
- **Keep `TandemSystem.RunCommand` from growing**: a test command goes in
  its domain's command file (`RideCommands.reds`, `WorldCommands.reds`,
  `PartyCommands.reds`…, out of `System.reds`, which every scenario
  re-runs for) or a command function of its own (`CoopCommand`): eight
  more branches there and the game died at its next command (a call
  through a null pointer on the script thread, 2026-11-22; again at 103
  branches, every game, 2026-11-29).
  `tools/scripts-size.py` (run by `scripts:check` and CI) refuses any
  function over 85 else-if branches or 800 lines (98 and 838 ran).
- **A hook that may run on a job thread only reads, calls the wrapped
  method and enqueues** (`TandemStreaming.QueueStreamed`, or another native
  that only enqueues); its system acts on the tick. Such hooks: a wrap of a
  class that exists per entity, component or persistent state, any
  `cb func` (wrapped or ours), lifecycle methods (`OnGameAttached`,
  `OnDetach`…), Codeware `Entity/*` callbacks, a wrap of an AI class
  (`AIWeapon`, `AISubAction…`, `AI…Task`, a behaviour tree's script task:
  each NPC's behaviour, several at once), a wrap of `DamageSystem` (the hit
  queue's pipelines: a parallel job, several hits at once; research
  `combat.md` §13.227), a wrap of a player state machine's state
  (`StateFunctor`: the puppets' update jobs). None of these runs beside the
  script tick (`re.md` §13.229) but Codeware's `Entity/Extract` and
  `Entity/Assemble` (streaming's jobs: they do), and two of them may run at
  once. Wraps
  that pushed into a system's array there corrupted the heap while a save
  loaded (2026-11-20); two NPCs'
  `AIWeapon.Fire` erasing from one array crashed a guest (2026-12-06): what
  such a hook must keep goes in fixed slots, never resized (`Shots.reds`),
  on the hit it runs (`gameHitEvent`'s `tandem…` fields) or through a
  `TandemStreaming` queue (`QueuePoint`, `QueueObject`) to the tick.
  `tools/scripts-threads.py` (`task threads:check`, run by `scripts:check`
  and CI) follows every call a hook makes and refuses a write to a script
  object that is not the hook's own; `-- --list` shows each hook. In an AI
  or `DamageSystem` wrap no comment excuses a handle, String or array
  written on a shared object (a shot's target): two writers release its
  old value twice (research `re.md` §13.463). A hook
  that must act in place says why in the comment above it:
  `// game thread only: <how it was proven>` or
  `// job thread safe: <why>`. `tools/scripts-threads.known` holds the
  hooks older than the check, neither proven nor reworked: it only
  shrinks. Each of its hooks starts with `TandemNative.HookRan(n"File.Class.Method");`,
  the thread probe: the log names those that ran beside the script tick
  (`tools/game.sh threads`; how to read it: `testing.md`, "The thread
  probe"). A wrap of a class new to `tools/scripts-threads.classes` needs
  its ancestry there (`--classes VANILLA.reds`).
- **No player-facing literal**: every text the player sees is a key of
  `scripts/tandem/Text.reds` (English and French), shown through
  `TandemText` (notices, hints with the player's own binding, never a key
  name); `task strings:check` (run by `scripts:check`) refuses the rest
  (`docs/architecture/strings.md`).
- **What pops up is core's table** (`core/src/notices.cpp`, one row per key:
  its class and family; `strings.md`, "Notices"): a key without a row is only
  logged. Before adding one: does the player already see it, or did it themselves?
- Each `scripts/tandem/*Natives.reds` must match its `plugin/src/*natives.cpp`
  exactly (pairs in Layout): `task natives:check` (run by `task deploy`)
  reads every pair; redscript itself never sees the DLL.
- Native structs hold no `Vector4`/`Quaternion` fields: the script VM aligns
  struct locals to 8 and a 16-byte aligned field crashes it.
- A line per puppet, proxy, hit, shot or frame is `log::Debug` /
  `TandemNative.LogDebug` (`log = debug`, which the test roles set);
  `info` is quiet (`netcode.md`, Frame cost).

### The story by signals (`docs/architecture/story-coop.md`)

- **Nothing of the story is named in code or a script**: no quest, scene,
  phase, path, coordinate, contact or id in a rule; a rule reads what the
  engine says at run time. What no signal tells apart is a line of
  `dist/exceptions.txt` (`KIND KEY VERDICT  # why; date; §section`, the
  section recording the general attempt that failed), read through
  `core/include/tandem/exceptions.hpp`; a generated index comes from a
  tool of `tools/archive/`. `task exceptions:check` resolves the entries
  in the cached game data and regenerates the indexes (what it can check
  where: story-coop.md, "The exception rule"). The file only shrinks.

### Decision logic in core

- **A rule is a core function; the script reads, asks, acts.** Who owns,
  when to hide or show, which phase, which target, what to send: a function
  of plain values in `core/` with its doctest, reached from the script by a
  native (its `*Natives.reds` pair). The script gathers what the game says
  into values, calls the rule, and does what it answers. A rule in a script
  is tested only on one or two full games.
- `task logic:check` (`tools/scripts-logic.py`, in CI) refuses a new script
  function over its bars (a rule of 6 decisions, one mixed with game calls
  of 10) unless the comment above it says `// script logic: <why>`;
  `tools/scripts-logic.known` holds the older ones and only shrinks
  (`-- --report`: where the scripts' decisions are). A rule moved into core
  keeps its behaviour exactly, its floats `float` as the script's
  (`testing.md`, "Testing without the game").

### In-game testing

How (scenarios, every `tandem-peer` mode and flag, `tools/game.sh`
commands, recordings): `docs/architecture/testing.md` and `recordings.md`.

- **The loop:** change, `task test`, then `task scenario -- NAME` (or `all`)
  for what the change touches (all, with a results file: `task sweep`).
  `tools/scenario.sh` deploys, sets the game's role, restarts only when
  the DLL, scripts, tweaks or role changed, drives the mock player and checks the game's log; a failure keeps its evidence
  under `.cache/scenarios/`. Add a scenario (`tools/scenarios/*.sh`, a few
  lines) for each feature you verify in game, so it stays verified: its
  row in `docs/architecture/coverage.md` (`task coverage:check`), and
  `# regression` under its header once it passes in game.
- **One question** (what does this command say, is this line said, what does
  it look like): `tools/try.sh 'c:puppet hands 1' 'expect:c:REGEX' shot:NAME`
  asks the running games, in seconds; no scenario, no restart. Never a pass.
- **The referee** (`docs/architecture/sim.md`) checks every message the
  mock player hears against the protocol and the authority table, in every
  mode: a `referee:` line in its log fails any scenario. A new message or
  rule gets its referee check (`peer/sim/src/referee.cpp`) and a case in
  `tests/referee_test.cpp`.
- **Instances** (`tools/instance.sh`, `docs/architecture/two-instances.md`;
  tried on anya: two games in a session over loopback, a guest froze once):
  more games apart from the player's, in `/data/Steam/tandem-instances`.
  `tools/game.sh` and `tools/scenario.sh` act on one game,
  `TANDEM_INSTANCE=NAME` or the Steam game, its processes by pid;
  `tools/sweep.sh --instances N` runs N at once (`two-instances.md`,
  "Sweeps on two games"; run on instances a and b 2026-11-29; run them
  beside instances only through it). `tools/instance.sh` runs beside a
  Steam game only when `tools/game.sh` started (and recorded) it; any other
  is the player's: `tools/instance.sh who` says whose each game is.
- **Every scenario starts from `test reset`** (`tools/game.sh test-reset`,
  `scripts/tandem/TestReset.reds`), which `tools/scenario.sh` runs before
  each one: the save loads as the player left it (in a car, mid-mission,
  wanted, downed) and each scenario leaves state behind. A game that is not
  `test reset: ready` fails the scenario; one that needs another spot
  teleports after the reset. State a test adds must be cleared by it.
- `tools/game.sh role host|join|player` picks the game's `tandem.ini`;
  **leave the machine in `player`** when testing is over (it restores the
  player's own, kept as `tandem.ini.player`).
- **Starting is tested by the scenarios themselves**: every game start of
  a sweep must reach play; a crash while loading is a failure to chase.
  `tools/game.sh launches N` (each start until the save plays or the game
  crashes; `testing.md`, "Launches") is not a required step any more
  (the user, 2026-11-21): use it only to hunt a loading crash.
- A game that freezes (0% CPU) has usually **crashed** (under Proton the
  crash handler waits forever): run `tools/game.sh bt` before restarting it
  (every thread's stack, tandem's frames named from its .pdb). The plugin's
  watchdog logs `watchdog: game thread silent` after 5 s without a tick
  and without an engine frame (`plugin/src/runtime.hpp`; a pause menu or
  a loading screen, the engine's frames running, is `paused`); a hang that stops the net thread too (no
  watchdog line) is in `red4ext/plugins/tandem/stall.log`, with the stuck
  threads' stacks (`plugin/src/stall.hpp`).
- anya's keyboard is AZERTY: simulated keys land on other letters. Restart
  the game only for script or plugin changes; `tools/game.sh cmd …` needs
  none.

### No silent fallback (`docs/architecture/degradations.md`)

- **Whatever takes a lesser path than the intended one registers it**, by
  an id of the catalogue (`core/src/degraded.cpp`): a state that holds
  (`TandemDegraded.State(id, why)` … `Over(id)`, `Chosen` for a
  `tandem.ini` switch; `Degradations::Get().Start` in the plugin; an engine
  feature by `engine::FeatureOff`) or a fallback taken for one body
  (`TandemDegraded.Fallback(id, why)`). A log line alone is a silent
  failure: the registry is what the player (the status panel; a notice only for
  a core one),
  the other players (`proto::Degraded`), the session's start and end lines
  and the tests read. A core id (co-op cannot be right without it) means no
  session. A new id: its catalogue row, its text in `Text.reds`
  (`Degraded-Id-…`, English and French), its row in `degradations.md`
  (`task degraded:check`).
- **A scenario fails on an entry it did not declare** (`expect_degraded ID`,
  `allow_fallback ID`): one that tests a fallback on purpose says so; any
  other entry is a bug to fix, not to allow.

### Engine access

- Prefer RTTI/script names and Codeware; then address-library hashes; raw
  offsets or vtable slots only behind a startup layout check that disables
  the feature on a mismatch. Write down the game version a layout was
  measured on. A hash is resolved with `engine::Find` (never
  `UniversalRelocFunc` or `UniversalRelocBase::Resolve`: they end the
  process on a missing hash), and the feature gets its check in
  `CheckAccess` and its row in `docs/architecture/engine-access.md`.
  A check reads a function's code through `engine::CodeOf` (past jump
  stubs, never into another mod's hook: RedHotTools, audioware and CET
  hook functions we read; engine-access.md, "Other mods' hooks").
- A read of the game's memory that may fault, or a call that may, is guarded
  by `Guarded`, `CopyOut` or `ReadAt` (`plugin/src/engine/guarded.hpp`),
  never by a `__try` of its own: without /EHa clang guards only the calls in
  one, not a plain read or a `memcpy` (13 of 51 guards did nothing until
  2026-12-24). No lock, string or handle made inside; `task guards:check`.
- Before using an engine fact from `docs/research/`, read its tag (meanings:
  `engine-knowledge.md`). When you verify something in game, update its tag
  and source there.
- `ExecuteFunction` on a function that returns a value needs an out slot,
  or it silently does nothing.
- To find a layout, a vtable or a function, use `tools/re/` (live RTTI dump,
  memory reader, disassembler, Ghidra decompiler): it only reads, so it can
  run while the game is being played. Reference functions by
  address-library hash (`tools/re/addr.py`). Record findings as a §13.x
  section of the fitting `docs/research/engine/<topic>.md`, tagged, with its
  row in the index (`engine-knowledge.md`).
- **Without a session the game is the game's own** (`session.md`, "Solo is
  vanilla"). A wrap runs the game's own once and hands its answer on; a
  callback, a tick or a record waits for a session before it changes
  anything. A hook says so above it: `// alone: nothing|guards|acts: why`.
  What must act all the same is a line with its reason in
  `tools/scripts-solo.known`.

### Authority

- NPCs are owned per NPC, by the game that runs them, not by the host
  (`docs/architecture/regions.md`): in scripts ask `TandemOwn` or
  `TandemNpcs.Owns`, never `TandemNative.IsHost()`, about an NPC.
- Follow the table in `docs/ARCHITECTURE.md`: one owner per piece of state.
  Do not introduce "each game simulates its own copy and we sync the
  result" for shared world state.

### The game machine

- The game runs on **anya** (`ssh anya`, Proton), installed at
  `/data/Steam/steamapps/common/Cyberpunk 2077`. The player's other mods
  live there too.
- Only ever write inside `red4ext/plugins/tandem/` (our
  scripts are in its `scripts/`) and `r6/tweaks/tandem/`. Never overwrite the player's `tandem.ini`
  (`task deploy` uses `--ignore-existing`).
- **Tests never run on the Steam game: on instances** (`tools/instance.sh`,
  each with its own install, prefix and saves; `tools/game.sh`,
  `tools/scenario.sh` and `tools/sweep.sh` take instance `a` unless
  `TANDEM_INSTANCE` names another, and refuse the Steam game without
  `TANDEM_STEAM_GAME=1`). A game that hosts autosaves: a day of tests on the
  Steam game overwrote the player's 20 autosave slots and a quick save, and
  each start loaded the newest, so the tests' state drifted (2026-11-21).
  The player's saves are theirs: never write, delete or load-and-save them
  without being asked.
- **Launch, kill or restart the game only with the user's go-ahead** (a
  request for in-game work counts): they may be playing or streaming from
  it. Check `pgrep -af Cyberpunk2077.exe` first.
- RED4ext logs are in `red4ext/logs/`; the plugin's own log is
  `red4ext/logs/tandem-*.log`.

### Relay and deployment (`docs/architecture/relay.md`)

- Standard library only unless there is a strong reason (`vendorHash`
  becomes non-null the day a dependency is added). Container: non-root,
  read-only, capability-free, no shell. NetworkPolicy egress: empty unless
  a feature needs outbound traffic; say why in the manifest.
- Never answer an unregistered address's data; never send a reply larger
  than the request that caused it (both tested). Only registration-type
  requests (register, resolve a join code, probe, a host ID's binding,
  presence and join, a lobby list page), padded to 64 bytes, are answered
  from an unregistered address (a redirect is such an answer); a lobby
  list request is padded to the page it asks for, which fits in it. An
  introduction (two answers to one request) goes only to members of the
  requester's own session, both together smaller than the request.
- Open by default: a host with no token pays a proof of work per session
  (a stateless challenge, answered smaller than its request) and is capped
  (sessions per source and in all, bandwidth per guest link); a token
  bypasses it, `--require-token` closes the relay (`relay/internal/relay/open.go`).
- Behind a PROXY v2 tunnel (`--proxy-protocol`, playit.gg): only
  `--trusted-proxies` speak for clients, and every rule about a player
  (lookup limits, `Observed`, `Introduce`) uses the header's address, the
  size rule the payload without the header (`relay/internal/relay/proxy.go`).
- Replicas and regions share nothing and never talk to each other: the
  peers and regions lists are configuration, addresses not names (no DNS).
  The failed-lookup budget is the whole world's, split between replicas.
- Join codes stay expensive to guess: keep the per-source and total lookup
  limits (`TestCodeGuessingIsSlow`, `TestCodeFailuresFromEveryoneAreCapped`)
  and the code space (6 characters of base32, `crypto/rand`). Host IDs
  (`hostid.go`) are 128 bits, read as offline when unknown, and looked up
  on a per-source bucket of their own, never the codes'
  (`TestHostIDsCannotBeGuessedOrListed`).
- Sessions are listed only when their host opts in (`lobby = public`,
  `lobby.go`): nothing else is ever listed (private sessions, host IDs,
  addresses). List requests have their own per-source bucket and a
  world-wide cap split between replicas, never the code lookups'
  (`TestListRepliesAreNeverLarger`, `TestListsHaveTheirOwnBucket`).
- The wire format (`relay/internal/relay/wire.go`) has a C++ twin in
  `core/src/relay.cpp`: change both, and only by appending message types.

### Git

- The public repository is `RPCU/tandem` on GitHub (remote `rpcu`): no
  secrets, personal data or real addresses in it (top of this file). Work
  on a branch in its own worktree, **commit** (small, focused commits,
  hooks passing: treefmt, shellcheck), **push the branch** to `rpcu` and
  open a pull request into `main` (`gh pr create --fill`). CI
  (`.github/workflows/`) runs on every push and pull request: core's build
  (Linux), its tests in two jobs, `tandem.dll` (Windows), Go, the
  manifests and the docs checks; a newer push cancels the older run of the
  same ref (`gh run watch`, `gh run view --log-failed`; the job summary
  lists the compiler cache's hits and the heaviest compiles). Merge with
  `gh pr merge N --rebase --admin --delete-branch`: the user allows admin
  merges without waiting for CI, and fast-forward pushes to `main` by the
  agent coordinating the merges (`git push rpcu HEAD:main`). Testing is
  the user's, by hand or in game on anya; run scenarios when asked.
- Parallel work: independent tasks (research, reverse engineering, a
  feature that needs no game) can run in separate agents, each in its own
  git worktree; the game machine is one shared resource, so in-game testing
  (deploys, `tools/scenario.sh`) stays with one agent at a time.
- **Builds outside CI go through build slots** (`tools/build-slot.sh`): one on the
  laptop (14 GB of RAM, `-j8`), three on anya (`-j5` each, niced; one task
  at a time per worktree). Slot 0 is `/tmp/tandem-build.lock`. **Use
  `tools/build.sh TASK…`**: it runs the task on anya (`tools/remote.sh`)
  when nobody plays there and a slot is free, and here otherwise. Our own
  test instances (`tools/instance.sh`, under `tandem-instances/`) are not
  someone playing. `tools/remote.sh` refuses while the user's game runs on
  anya (our own scenario runs set `TANDEM_REMOTE_WHILE_PLAYING=1` if they
  must build).
- Vendored dependencies are submodules; don't edit files under `vendor/`.
  Work around upstream issues in our own build (see the `sdk-casefix` link
  in `plugin/CMakeLists.txt`).
- The mods tandem ships (`deps/`) are their official release zips, pinned
  (`task deps:fetch`); their sources are pins plus our patches, one per
  reason: change one through `tools/deps.sh edit NAME`, commit, `save`,
  `drop` (`docs/architecture/deps.md`); `task deps:build` builds them here,
  in build slot 1, for a game patch that comes before their releases.

### Documentation

- Keep the docs and this file true: update them in the same change as the
  code they describe (layout, commands, rules, roadmap state). A subsystem's
  design goes in its `docs/architecture/<topic>.md`; `ARCHITECTURE.md`
  changes only for the authority table, the roadmap, a cross-cutting rule or
  an index line.
- Every agent pays for every token here: state a fact once, in the file its
  reader opens, without narrative. Before committing a doc edit:
  `task docs:check`; after a rewrite, `task docs:check -- facts --base REV`
  lists every number, identifier, path and tag that went missing.
  `tools/docs-tables.py` unpads wide tables. An unindented line that is only
  a code span stops the mdsh hook.
