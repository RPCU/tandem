# Releases: packaging, compatibility checks, bug reports

Everything between "works on the developer's machine" and "two friends
install it and play". What players read is [`INSTALL.md`](../INSTALL.md),
in French [`INSTALL.fr.md`](../INSTALL.fr.md) (both shipped in the zip); the
relay operator's guide is [`relay.md`](../relay.md); the first real
session's checklist is [`playtest.md`](../playtest.md); each release's
notes are `docs/release-notes/<release>.md`. This page is for whoever
changes the code behind them, and whoever cuts a release.

**State (2026-12-26):** 0.2.0 and 0.2.1 (patch 2.50), 0.3.0 and 0.4.0
(patch 2.51) are published (tags `0.2.0`, `0.2.1`, `0.3.0`, `0.4.0`;
[`0.2.0.md`](../release-notes/0.2.0.md), [`0.2.1.md`](../release-notes/0.2.1.md),
[`0.3.0.md`](../release-notes/0.3.0.md), [`0.4.0.md`](../release-notes/0.4.0.md)). 0.3.0 went out before its in-game
pass (step 4), at the user's word (2026-12-11). 0.4.0 is protocol 56, not
compatible with 0.3.x. 0.5.0 (protocol 57, not compatible with 0.4.0:
[`0.5.0.md`](../release-notes/0.5.0.md)) is step 1 of the
[checklist](#cutting-a-release): number and notes are written, nothing is
merged into `main`, tagged or published before the user's go; relay/ has
not changed since 0.4.0, so the relay keeps its 0.4.0 pin (step 6
skipped). 0.5.1 to 0.5.7 ([`0.5.1.md`](../release-notes/0.5.1.md), [`0.5.2.md`](../release-notes/0.5.2.md), [`0.5.3.md`](../release-notes/0.5.3.md), [`0.5.4.md`](../release-notes/0.5.4.md), [`0.5.5.md`](../release-notes/0.5.5.md), [`0.5.6.md`](../release-notes/0.5.6.md), [`0.5.7.md`](../release-notes/0.5.7.md),
protocol 57, play with 0.5.0) are 0.5.0 with script fixes, tagged on their own
branches and published before an in-game pass, at the user's word
(2026-12-31). What comes after them is protocol 58 (one loot for every
player, `loot.md`), not compatible with 0.5.x. The compatibility checks below are built and tested offline; the
list at the [end](#not-yet-verified-in-game) says what the in-game pass
must look at.

## One version, one build name

- The **release** number is `project(tandem VERSION …)` in the root
  `CMakeLists.txt`. The plugin's version for RED4ext (`Query` in
  `plugin/src/main.cpp`), the build's name and the package's file name all
  come from it.
- The **build** is `release+commit`, `0.2.0+2fa03ca`
  (`core/CMakeLists.txt` → `tandem_build.hpp` → `compat::Build()`). CMake
  asks git at configure time, which every `task build:*` runs; a tree
  copied without its history (`tools/remote.sh`) is told the commit
  through `TANDEM_COMMIT`; outside both, the build is the release alone
  and compares equal to any build of that release (`compat::SameBuild`).
- A release is **tagged with its number alone**, `0.2.0` (no `v`):
  `image.yaml` pushes the relay's image as `tandem-relay:<tag>` for tags
  shaped `*.*.*`. Its notes are `docs/release-notes/<release>.md`. The
  number is semantic versioning read loosely while it starts with 0: the
  minor moves for a release with new features or another protocol, the
  patch for fixes between two games of the same protocol.
- `kProtocolVersion` (`core/include/tandem/protocol.hpp`) is the only hard
  gate between two games. It changes when an existing message changes;
  the build name changes with every commit and only ever warns.

## The package (`task package`)

`tools/package.py` writes into `build/package/`:

| File                          | What                                                                                  |
| ----------------------------- | ------------------------------------------------------------------------------------- |
| `tandem-<build>.zip`          | the game's folder layout; players extract it into the game's folder                   |
| `tandem-<build>-symbols.zip`  | `tandem.pdb`, `tandem-report.pdb`, the mods' `.pdb`: kept by us, for crash backtraces |
| `INSTALL.md`, `INSTALL.fr.md` | the guides in the zip, to put next to a download                                      |
| `SHA256SUMS`                  | of both zips                                                                          |

```
red4ext/plugins/tandem/   tandem.dll, tandem-report.exe, tandem.default.ini,
                          exceptions.txt, INSTALL.md, INSTALL.fr.md, NOTICE.txt,
                          THIRD-PARTY-LICENSES.txt, LICENSE.txt,
                          scripts/tandem/*.reds
r6/tweaks/tandem/         *.tweak
bin/x64/winmm.dll, red4ext/RED4ext.dll, red4ext/plugins/Codeware/,
red4ext/plugins/TweakXL/  the mods tandem needs, as their authors released them
engine/, r6/config/       redscript, as released
```

The zip alone installs everything (`deps.md`, "In the release"): `task
deps:fetch` first (`task package` runs it); the packer refuses a mod from
another `deps/` or built from source instead of its official release.

Rules the packer enforces (it stops with a message):

- **What goes in is a list, not a copy of folders.** A name that looks like
  symbols, a recording, a log, a command file, `recent.txt`,
  `last-session.txt`, `campaigns.txt`, `host.key`, `session.key`, `recordings/`,
  `reports/`, `observer/` or `tandem.ini` itself is refused whatever the
  lists become.
- **The DLL is this commit's**: the build's name must be found in
  `tandem.dll`. A tree with uncommitted changes is refused
  (`--allow-dirty` for trying the packer, never for a release).
- **The guides say what the plugin enforces**: every version in
  `compat::kRequirements`, the game's and redscript's must appear in
  `docs/INSTALL.md` and `docs/INSTALL.fr.md`. The exact build (tandem,
  protocol, the vendored commits) is appended to each, as "This build" and
  "Cette version".
- **`tandem.dll` and `tandem-report.exe` say what they are** (a version
  resource, `plugin/version.rc.in`: name, release, licence, where from; until
  2026-12-26 they had none). They are not signed: an antivirus may still
  take one, which INSTALL.md answers ("Your antivirus took a file").
- The zips are the same for the same commit and binaries (sorted, dated by
  the commit).

`task package` builds the plugin here first; `task package:files` packages
the DLL already in `build/` (after `tools/build.sh --force build:plugin`).
Both run `natives:check` and `scripts:check` (with the game machine off,
`GAME_HOST=offline.invalid` compiles against the cached copy of its
scripts). CI's `plugin (Windows, clang-cl)` job uploads every binary the
packer takes (`tandem.dll`, `tandem-report.exe`, their `.pdb`) as the
artifact `tandem-<full commit>`: put them in `build/windows/plugin/` and
`task package:files` packages that commit, no local build. The build is named at CMake's
configure from the commit, which `build:plugin`'s sources do not see: after
a commit that touched no source the task is skipped and the DLL keeps the
old name, so the packer refuses it. Hence `--force` (`task package` forces
it itself).

The scripts ship whole, `Probe.reds`, `VehicleProbe.reds` and
`TestReset.reds` included: `System.reds` refers to their classes, so
leaving them out would break the compile for every script mod. They do
nothing without `probe = on` or a command file.

**`tandem.ini` is the player's.** A release ships `tandem.default.ini`
(`dist/tandem.ini` in the tree); the plugin copies it to `tandem.ini` at
the first start (`main.cpp`) and an update never touches it. `task deploy`
still installs `dist/tandem.ini` as `tandem.ini` with `--ignore-existing`.

**`task release:check`** (`tools/release-check.sh [ZIP]`, only reads)
checks a zip before it is published, one line per check and a verdict:
its name is `tandem-<release>+<commit>.zip` with the release of that
commit's `CMakeLists.txt` (and its tag, once there is one); it holds
exactly the layout above (tandem's files exactly; each mod's main file,
and the mods' files only in their folders), nothing a developer leaves
behind; its scripts,
tweaks, `tandem.default.ini`, `exceptions.txt`, `LICENSE`, `NOTICE` and both
guides are the commit's byte for byte; the default `tandem.ini` sets only
`name = V`, `role = off`, `port = 27450` and `relay = relay.rpcu.io:27460`;
`tandem.dll` and `tandem-report.exe` carry the build's name; both guides end
with the build and its protocol and name the versions `compat.hpp`
checks; the symbols zip holds `tandem.pdb` and `tandem-report.pdb`, the
first of this very DLL (the GUID of its CodeView record); `SHA256SUMS`
matches.

### Cutting a release

Nothing is published before the user's go (2026-11-29: once the in-game
pass finds no major open issue). Then, in order, `R` the release
(`0.2.0`), `C` the commit released:

1. **The notes and the number.** On a branch: `project(tandem VERSION R)`
   in `CMakeLists.txt` if it changes; `docs/release-notes/R.md` brought up
   to date (features in the players' words, known limits, requirements;
   its "Draft" line removed); README's Play section
   names and links the release. Pull request, merged into `main`: `C` is that merge.
2. **CI green on `C`**: `gh run list -R RPCU/tandem --branch main -L 5`,
   every workflow of `C` (CI, Image, Nix build, linting) passed; here,
   `task relay:test k8s:check` and `task check`'s cheap checks.
3. **The package**, from CI's binaries, in a clean checkout of `C`:
   `git switch --detach C`, `gh run download RUN -R RPCU/tandem -n
tandem-<full C> -D build/windows/plugin` (RUN: CI's run of `C`), `task
package:files`, `task release:check`: it must print `release-check: ok`.
4. **The in-game pass** on that build: `tools/sweep.sh regression` on
   instances (`testing.md`), then [`playtest.md`](../playtest.md) with a
   second player, the zip of step 3 installed into a clean game folder. A
   major issue stops here: fix, back to 1.
5. **The tag**: `git tag -a R C -m "tandem R"`, `git push rpcu R`. Image
   (`image.yaml`) pushes `zot.rpcu.io/public/tandem-relay:R`; wait for it
   (`gh run watch`). `task release:check` again: it now checks the tag too.
6. **The relay**: in RPCU's configuration (hephaestus), sunraku's tandem
   relay pinned to `R`: its tag, `imageDigest` and `imageHash` bumped
   together (`nix-prefetch-docker --image-name
zot.rpcu.io/public/tandem-relay --image-tag R`); pull request, merged
   with `--rebase --admin`; once deployed, a session through
   `relay.rpcu.io` from the release (`coop-code`, `RELAY=relay.rpcu.io:27460`).
   The relay's wire must be the release's (`wire.go` and `core/src/relay.cpp`
   move together).
7. **The GitHub release**: `gh release create R -R RPCU/tandem --verify-tag
--title "tandem R" --notes-file docs/release-notes/R.md
build/package/tandem-R+*.zip build/package/SHA256SUMS` (the zip, the
   symbols zip and the checksums). Keep the symbols with it: `tools/game.sh
bt` and a player's crash need the `.pdb` of the exact build.

## Compatibility

`core/include/tandem/compat.hpp` holds the rules and the words;
`plugin/src/installed.cpp` reads the facts (Windows file versions);
`tests/compat_test.cpp` covers both, the wording included.

### At startup

`CheckInstallation` (`main.cpp`) runs once when RED4ext loads the plugin,
logs what it found, and keeps it in `Runtime::installation`.

| Checked                           | How                                                                         | When it fails                                                                                                                                      |
| --------------------------------- | --------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------- |
| the game is patch 2.51            | the executable's file version is `compat::kGame` (3.0.88.65183, patch 2.51) | older, or another major version: co-op off; newer (same major): the `game version` state, each engine feature behind its own startup check (below) |
| RED4ext ≥ 1.32.2                  | file version of `red4ext/RED4ext.dll`                                       | co-op off                                                                                                                                          |
| Codeware ≥ 1.22.3                 | file version of `red4ext/plugins/Codeware/Codeware.dll`                     | co-op off                                                                                                                                          |
| TweakXL ≥ 1.13.1                  | file version of `red4ext/plugins/TweakXL/TweakXL.dll`                       | co-op off                                                                                                                                          |
| redscript is installed            | `engine/tools/scc.exe` exists (it has no version to read)                   | a line in the log (no script runs to say more)                                                                                                     |
| tandem's scripts and tweaks exist | `compat::ScriptsFolder`, `r6/tweaks/tandem` hold files                      | co-op off                                                                                                                                          |
| a version that cannot be read     | a DLL without a version resource                                            | a line in the log                                                                                                                                  |

ArchiveXL is read and reported, never required: tandem ships no archive.

**Phantom Liberty is required on every game** (a user decision,
2026-11-19). A V carries into the other games what it owns: items,
cyberware, vehicles, perks. With the expansion those include records that
only exist in a TweakDB with EP1 loaded, and the Relic tree; a game
without them has nothing to show or apply for what the other one sends,
and the shared world would differ between a game with EP1's content and
one without. Rather than handle every such case, tandem requires it.

- It cannot be read when the plugin loads: the game says so itself, later.
  `TandemCoop.ReportExpansion` (Coop.reds) asks the game's own check, the
  one its main menu uses for the expansion banner and logo:
  `inkISystemRequestsHandler.IsAdditionalContentEnabled(n"EP1")` (owned,
  installed and enabled; engine facts §13.37), else `IsAdditionalContentOwned(n"EP1")`, and
  tells the plugin (`TandemNative.SetExpansion`: 1 enabled, 2 owned but
  not installed or not enabled, 3 not owned). It runs when either menu's
  co-op pages are created and when a V enters a game, before any session
  starts.
- Without it `Runtime::Blocked` is true like for a startup problem, with
  its own sentence in `Runtime::Problems` (`compat::ExpansionProblem`):
  the Co-op page's popup says it, a session `tandem.ini` had chosen is
  dropped (with a notice in game), nothing can be hosted or joined. The
  hooks installed at load stay, passing through as in any solo game.
- Until the game has said (`Expansion::Unknown`) nothing is blocked; no
  session can start before a menu or a V exists, and both report first.
- `versions.txt` of a report says what the game said, and whether
  `archive/pc/ep1` holds files (all `tandem-report.exe` can know).

A **core feature this game version turned off** (`degradations.md`: puppet
movement, pose stream, quest nodes, quest freeze) blocks the same way, with
its own sentence in `Runtime::Problems` (`degraded::CoreProblem`, shown in
the player's language by `TandemDegradedSay.CoreText`); it is known at the
first frame, so the hooks stay, passing through.

**A newer game** (milestone 12, update resistance): a file version above
`compat::kGame` with the same major part is not refused. `compat::Check`
words it (`Startup::unverified`), `CheckInstallation` registers the
`game version` state (`degradations.md`: the player, the other players
and every scenario see it) and the hooks go in as on 2.51: every engine
feature runs only past its own startup check (`engine-access.md`: the
hash in the new address library, the layouts by RTTI, the code by its
bytes), a core one off is no session. What no check sees: a function's
signature found by hash (`engine-access.md`, the list at its end), an enum
that moved (2.51's `gamedataStatType`, below: a trade's item stats
between two patches, a V record of another patch, which waits). Before
calling a new patch supported, run `tools/re/patch_diff.py` on its exe
(`engine-access.md`, "A new patch"), then bump `kGame`.

**Co-op off** (`Runtime::Blocked`) means: no hook is installed (the game
runs as without tandem), `Runtime::Choose` refuses any session (so
`TandemNative.IsConfigured()` stays false and `TandemSystem` stays idle),
the Co-op page lists only "Write a bug report" and opens with a popup of
the problems (`TandemNative.CompatProblems`, `TandemCoop.ProblemsText`),
and the recorder (`recorder = on`, `recordings.md`) stays off: its natives
refuse to start it and the menu hides its switch. `compat = off` in `tandem.ini` (developers) ignores the check.

**Why the plugin declares itself runtime-independent.** With
`info->runtime` set to the SDK's latest version, RED4ext refuses to load
the DLL on any other game version, with a line in _its_ log and nothing in
game, and tandem's scripts are then compiled against natives that do not
exist. So the plugin loads everywhere, compares the executable's file
version itself (the same number RED4ext compares) and stays inert. What
still runs on a foreign version is RedLib's RTTI registration, which goes
through the address library like Codeware's; every address tandem itself
resolves is behind a function that a blocked plugin never calls.

**The scripts are the plugin's own** (`red4ext/plugins/tandem/scripts`,
2026-12-26; `r6/scripts/tandem` until then): the DLL names them to RED4ext
(`sdk->scripts->Add`, `AddScripts` in `main.cpp`), as Codeware does its own.
RED4ext checks every native the scripts declare and, one missing, shows
"The following scripts contain invalid native definitions and will prevent
your game from starting" and ends the game (its `Hooks/ValidateScripts.cpp`,
1.32.3, read). With the scripts in `r6/scripts`, redscript compiled them
whether or not the DLL was there: an antivirus that took `tandem.dll`, or a
RED4ext that refused it, took the player's whole game. Now they are compiled
only when the DLL is loaded.

- **An older release's** in `r6/scripts/tandem` would define every class
  twice: moved to `red4ext/plugins/tandem/old-scripts` before anything
  compiles (`compat::SetOldScriptsAside`); not movable, ours are not added
  and the log says so.
- **Codeware or TweakXL missing or too old**: our scripts use both and would
  not compile, and one error stops every mod's. They are not added
  (`compat::ScriptsCanCompile`), and a window says which mod and what to do
  (no menu of ours is there to): the game and the other mods run.
- `scripts:check` compiles them the same way, through scc's paths file.
  **Not run in the game** (`Not yet verified`, 5 and 7).

**A redscript compile error** is redscript's own business: it shows its
popup at launch and the game runs no script at all. tandem can only
explain it (INSTALL.md, with the real message).

### At a join

| Compared                          | Carried by                                        | Outcome                                       |
| --------------------------------- | ------------------------------------------------- | --------------------------------------------- |
| protocol version                  | `Hello.version`                                   | **refused**; both players read why; no retry  |
| Phantom Liberty, on both games    | `Hello.flags` (`kHelloExpansion`), the host's own | **refused**; both players read why; no retry  |
| tandem build                      | `Install.build` (and `Hello.gameVersion`)         | warning                                       |
| game version                      | `Install.game`                                    | warning                                       |
| tandem's scripts, tandem's tweaks | `Install.scripts`, `Install.tweaks`               | warning (not repeated when the builds differ) |
| the other mods                    | `Install.mods`, `Install.modCount`                | warning; never blocks                         |
| what the other mods add           | `ModList` (hashes and categories; names asked)    | a notice and a status line; never blocks      |

- **`proto::Install`** (appended, Event channel) is sent once by each side
  after the `Welcome`: guest → host, host → guest (after the roster, so the
  guest can name the host). It is never relayed: guests are compared with
  the host only. A value of 0 or "" is unknown and never compared, which is
  how the mock player (a build, nothing else) stays quiet.
  `Endpoint` raises `events::RemoteInstall` with the differences already in
  words (`compat::Differences`); the net thread logs the other game's
  install, shows each difference once as a notice (`ScriptEvent::Notice`),
  and keeps them for the status panel (each in the player's words,
  `TandemNative.CompatWarnings`), `last-session.txt` and the report.
- **Protocol mismatch.** Before: the guest's log said `refused: protocol
version 5, the host runs 6`, nothing on the guest's screen (a session
  never entered ends silently), nothing at all on the host's, and the guest
  tried again every 5 s for ever. Now the host answers
  `compat::RefusalForGuest` and raises `events::JoinRefused`; the guest
  shows "Could not join: your tandem speaks protocol 5, the host's (…)
  protocol 6: both players need the same tandem release", the host "NAME
  could not join: their tandem (…) speaks protocol 5, yours (…) protocol
  6: …", and the guest's net thread stops (`compat::IsFinalRefusal`,
  status `Failed`). A `Hello` with another magic is refused as "not a
  tandem game".
- **Phantom Liberty at a join.** A game without it never gets this far by
  itself (co-op is off), but the host does not take a guest's word for it:
  `Hello.flags` says whether the guest's game has it, and a host refuses a
  guest without it ("your game has no Phantom Liberty: tandem needs the
  expansion on every player's game"; the host reads "NAME could not join:
  their game has no Phantom Liberty …"). A host whose own game lacks it
  (only possible with `compat = off`) refuses everyone, with the words the
  other way round. Final, like a version refusal.
- **`kProtocolVersion` is 27** since one release appended `OwnCar`,
  `OpenWorldDone`, `PropStates`, `PropRest`, `PropPush`, `HostCard` (the
  host's ID: one-click rejoin, relay.md "Host IDs"), `BossState` and
  `ScriptedKill`, and changed `NpcVoice` (voice triggers), `NpcAnim` (a
  boss's AI events), `Activity` (remote views), `TurretHands` and `Seat`
  (2026-11-28; the list in `protocol.hpp`); 26: a call's outcomes cross
  (`LinkDecline` reasons 2-4: declined, busy, missed; 2026-11-28; 25: `Rules.levelGap`, 2026-11-28, for a guest's co-op menu; 24: a body's
  rest goes to the other games, `CorpsePose`, appended; 23: an NPC's voice
  lines, `NpcVoice`, appended, 2026-11-26; 22: `PlayerMotion` and
  `VehicleMotion` carry the state sent before them; 21: an NPC's velocity,
  `NpcMotion` from every owner; 20: `TrafficLights`; 19: every game says
  what it runs without (`Degraded`, appended; bumped all the same: a game of 18 would stay
  silent, `degradations.md`) (2026-11-22; 18: `HitTaken` appended; 17: the
  streams of every frame
  and shot got shorter wire forms (`PoseFrame`, `PlayerMotion`,
  `VehicleMotion`, `Cue`: `netcode.md`, "What goes on the wire"); 16: dual
  wielding gave a hand to a `Charge` cue (`at.y`), a smart round
  (`kThrowLeftHand`) and a strike (`kStrikeLeftHand`), and 15: `CarPaint`
  appended, the same day;
  each version's change is listed above it in `protocol.hpp`; 14:
  `TrafficHack` appended; 13: `NpcShotAt`'s `flags` and the cues `Ricochet`
  and `Charge`; 12: `StoryState`'s `kStoryNoFastTravel`; 9: `NpcHealth` got its `flags`; 8: `NpcShotAt`'s time between hits; 7:
  `Hello`'s `flags`, 2026-11-19): each a change to an existing message. `Install`, appended
  the day of 7, would not have bumped it by the rule; builds of protocol 6
  never left the developers' machines.
- **A `Hello` whose layout changed is still refused in words.** Decoding
  is strict, so a `Hello` of another version with another layout does not
  decode at all (protocol 6's is one byte shorter). The first two fields of
  `Hello`, magic and version, never move: `proto::PeekHelloVersion` reads
  them from the raw packet, `net::Event::helloVersion` carries the version
  of a malformed packet that is a `Hello`, and the host refuses it like
  any other version mismatch (it knows no name: "A player could not
  join…"). Keep those two fields first. In game: the mock player plays a
  game of another release (`--protocol N`, `--hello-layout old`;
  scenarios `release-protocol-host`, `release-protocol-guest`).
- **Whoever reaches the port is not trusted before its `Hello`**
  (2026-12-13, an offline review; none of it seen in game):
  `proto::Decode` reads with an allocation limit (`kDecodeAllocation`, 8 MiB
  a container): a list's count is on the wire before its elements, and a
  count of 0xFFFFFFFF in nine bytes asked for gigabytes, `std::bad_alloc`
  on the net thread (`protocol_test.cpp`, "a count no datagram could
  hold"). A refused `Hello`'s name is shown as a session shows names
  (`names::Sanitize`) and its build as printable ASCII
  (`compat::Printable`); refusals are noticed at most every 5 s and kept
  64 to a report. A connection that says no `Hello` the host welcomes
  within `Timing::helloWait` (10 s) is closed: five of them held every
  place (`kMaxGuests` and `kSpareConnections`) with nothing said to the
  host (`endpoint_test.cpp`, "connections that never say Hello"). Every
  list and text of a message has its bound in `Decode`
  (`task bounds:check`; the texts' in `protocol.hpp`: `kMaxNameBytes` 64,
  `kMaxShownNameBytes` 80, `kMaxBuildBytes` 64, `kMaxReasonBytes` 512,
  `kMaxSubtitleBytes` 2048, `kMaxSpeakerBytes` 128, `kMaxChoiceBytes` 512,
  the game's texts cut by their sender, `proto::CutText`), and ENet holds
  one message of `kMaxPacketBytes` (1 MiB; the largest, a journal's
  snapshot, is under a quarter) and four waiting, not its default 32 MiB
  each.
- **The files' fingerprint** (`compat::HashTree`) is FNV-1a over the
  sorted, lower-cased relative names and the contents without carriage
  returns, so a checkout with other line endings is the same install.
- **The mods' fingerprint** (`compat::InstalledMods`) is over names only:
  folders of `red4ext/plugins`, `*.archive` of `archive/pc/mod`, entries of
  `r6/scripts` and `r6/tweaks`, folders of
  `bin/x64/plugins/cyber_engine_tweaks/mods` and of `mods` (REDmod), minus
  tandem's own. The names stay on the player's machine: the wire and the
  report carry the number and the count. It cannot tell a gameplay mod
  from a cosmetic one, nor two versions of one mod; hence a warning.

**What the mods add** (`docs/architecture/mod-compat.md`): each game also
sorts its mods by what they add (`mods::Scan`: local, items, vehicles,
characters, looks, gameplay, unknown) and sends them as `ModList`, hashes
and categories only; the other game words the difference ("Judy has mods
you don't (3): 2 with new items..."), and names travel only when the co-op
menu's Mods popup asks. `Differences` no longer words the mods' fingerprint
(the comparison says more); `Install.mods` and `Install.modCount` stay for
the report. Every record from another game goes through one resolver: what
our game lacks is shown as a vanilla record like it, or not at all, and
told.

What differing gameplay mods do to a session is not solved here, only
said: the host's game decides the world (NPCs, damage dealt to them, the
story), so a guest's gameplay mod mostly changes what that guest's own V
can do; a host's changes the world for everyone. TweakDB differences
(weapon stats, records that exist on one side only) are the likely
trouble: an item id one game does not know. A stricter check (a
fingerprint of TweakDB itself, or of the records tandem sends) is the next
step if playtests show it matters.

### Patch 2.51

Patch 2.51 (exe 3.0.88.65183, 2026-12-08) rebuilt the executable: the
engine's code moved and was re-inlined (most hashes tandem resolves point
at different code, some are gone from the address library, many entries
are a `jmp` stub in front of the body), while RTTI layouts barely moved
(`engine-access.md`; research tag `[2.51-offline]`). What else it changed
for tandem:

- **Stat numbers.** `gamedataStatType` gained `TripleTequilaStacks` at
  1620: 2.50's stats from 1620 on are one further. Between two games only
  2.51's numbers meet (each build refuses the other patch), but a V record
  on disk (`progression.md`, "The records waiting") keeps item stats by
  number: version 3 is written for 2.51, versions 1 and 2 were 2.50's and
  are read through `vrecord::StatFrom250`. Version 4 names its patch
  (`game 2.51`): at the next patch, a record of this one needs its table
  in `vrecord::Read`, or it waits (`v record held`).
  No other enum moved: of the scripts' 928 enums (`final.reds`, 2.50 and
  2.51) and of the RTTI dumps' only `gamedataStatType` and
  `gameGameVersion` (`Current` 2500 to 2510, unused) differ. Stat numbers
  are kept or sent nowhere else but a trade's item stats (`TradeStat`,
  read from the game at run time on both sides, one patch); the scripts
  name the two moved stats they use (`Visibility`, `WasItemUpgraded`) by
  name (offline review, 2026-12-13).
- **Game data.** The catalogues generated from the archives
  (`core/src/host_world_catalog.inc`, `own_catalog.inc`,
  `conversations.inc`) and the facts read from them since (the homes'
  scenes, the quests that pause a lift) are 2.50's: the archive cache was
  crawled 2026-11-28 and 2.51's archives are not read yet. They hold names,
  paths, hashes and scene node ids, no enum number. Whether 2.51 changed a
  quest or scene file they were read from is not known: crawl 2.51's
  archives, generate each again (`tools/archive/worldstate.py`,
  `owncontent.py`, `conversations.py write`) and read the diff. Until then
  the run-time guards hold what they can: a mixed conversation whose scene
  is not laid out as read stays refused whole, a catalogue ref that does
  not resolve is said.
- **TweakDB.** Every record the mock player, the simulator and the
  scenarios name is still there (`tools/records-2.51.txt`).
- **Scripts.** tandem's compile and its redscript-vm tests pass against
  2.51's bundle; of the 73 game methods 2.51 changed, tandem wraps four
  (the main and pause menus' `OnInitialize`, `OnUninitialize`,
  `OnGlobalRelease`), which only gained UI for the mod menu's checks.

## Bug reports

`core/include/tandem/report.hpp` (the list of what goes in is its header
comment, INSTALL.md repeats it for players, `tests/report_test.cpp` pins
both the contents and what is kept out).

- **Three ways in, one writer**: Co-op → Write a bug report
  (`TandemNative.WriteReport`, both menus), `tools/game.sh cmd coop report`,
  and `tandem-report.exe` next to the DLL for a game that does not start
  (`plugin/report/main.cpp`: no engine code, the same `report::Write`).
- Where players send it: the issue forms of `.github/ISSUE_TEMPLATE/` (a
  problem in a session, one before it, an idea). GitHub reads them from
  `main` only.
- It writes `red4ext/plugins/tandem/reports/tandem-report-<UTC>.zip`
  (stored, no compression library) and sends nothing.
- **Cleaning** (`report::Redact`): the game's folder → `<game>`; the folder
  after `Users` or `home` in a path → `<user>`; IPv4 addresses keep two
  parts (loopback and 0.0.0.0 stay); `relay_token` and `join` are removed
  from the ini, commented out or not; a join code as a log shows it
  (`K7Q-2M9`) → `<code>`; a host name joined by address (tandem.ini's
  `address` and `last_address`, `recent.txt`) → `<address>` everywhere
  (`report::HideNames`; one with no dot only before a port). Players' names,
  the relay's host name and IPv6 addresses (tandem joins none) stay.
- **A freeze's `stall.log`** (`plugin/src/stall.hpp`) goes in, and the run
  before's: a frozen game is killed, then started again to make the report.
- **`last-session.txt`** (`report::SessionSummary`) is written by the net
  thread when a session ends: role, through the relay or not, start,
  length, most players at once, why it ended, the last ping and loss, the
  consistency counters, and the differences found.

## The player's files

`tandem.ini` (a setting changed in the menus), `recent.txt`,
`campaigns.txt` and `host.key` are written whole or not at all
(`files::WriteWhole`, `core/include/tandem/files.hpp`: beside the file,
then renamed over it), so a game that dies while writing keeps the file it
had. A `tandem.ini` that is there and cannot be read is never rewritten
(the setting holds for the run only), nor are `recent.txt` and
`campaigns.txt` (`files::ReadWhole`: nothing for a file that is there and
unread, so nothing is built from an empty read); a `host.key` that is there is never
made again: unreadable, the session hosts without a host ID; not a key, it
is kept as `host.key.bad` and a new one made (guests then find the host
under a new ID). Paths are logged as UTF-8 (`log::Shown`), never through
`path::string()`, which throws on Windows for a character the system's code
page lacks; a script mod's file name is sorted from its bytes (`mods.cpp`
`Stem`) for the same reason.

## Settings

`dist/tandem.ini` documents every key the parser knows
(`plugin/src/config.cpp`), players' keys first and developers' keys under
their own heading; `docs/INSTALL.md` ("Every setting") has the same table, which
the French guide points to. The defaults are the end
user's: `role = off`, so tandem is passive until a session is started from
the Co-op menu. Keys not in the parser are not documented (`autoload` is
written by the test harness for itself; the recorder's keys arrive with
its branch and belong under the developers' heading unless it becomes a
player feature).

## Not yet verified in game

Everything above was built and unit-tested; the game has not run it.

1. The plugin still loads on 2.51 now that it is runtime-independent, and
   the log's first lines show `game 3.0.88.65183` and real versions for
   RED4ext, Codeware and TweakXL. If one of those DLLs has no version
   resource the log says "version not read" (a warning, not a block): the
   minimum-version check is then blind for that mod.
2. The versions in `compat::kRequirements` are the 2.51 releases'
   (2026-12-20): RED4ext 1.32.2 (1.32.0 loads plugins on 2.51, 1.32.2
   redscript mods under REDmod or mod.io), Codeware 1.22.3 and TweakXL
   1.13.1 (the zip's, read from their version resources: 1.22.3.1604,
   1.13.1.8134), ArchiveXL 1.29.0 (reported only). Was (2026-12-14): the
   zip's own builds, RED4ext 1.31.1.0, Codeware 1.22.0.N, TweakXL
   1.13.0.N; the mods made for 2.50 (Codeware 1.21.x, TweakXL 1.12.x) end
   the game on 2.51, and the official 1.31.1 loads no plugin on 2.51 (so
   this check never runs under it). Check the log's versions on a game
   installed from the zip.
3. The Co-op page's new entry and both popups (`GenericMessageNotification`
   from the main menu and the pause menu), and `coop report` from
   `tools/game.sh cmd`.
4. The notices at a join between two real games (two notices at most in a
   normal case: other mods; the same release otherwise).
5. A blocked start: set `compat::kGame` wrong in a test build, and check the
   game runs untouched and the popup reads well; move TweakXL, then Codeware
   away: the window at the start, then the game and the other mods' scripts.
6. `tandem-report.exe` on Windows and under Proton (it is a console
   program linked like the DLL; it was only ever compiled).
7. The DLL alone deleted: the game starts, with no Co-op entry. An older
   release's `r6/scripts/tandem` beside this one: moved, and co-op there.
8. Phantom Liberty: the log says `Phantom Liberty: enabled` on a game that
   has it, as soon as the main menu shows. On a game without it (or with
   the DLC unticked in the store's client): `not owned` or `owned, not
installed or not enabled`, the Co-op popup, and no session from
   `role = host`. `IsAdditionalContentEnabled` is trusted to be right in
   the main menu already (the game's own menu calls it there).
