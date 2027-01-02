# tools/re — reverse engineering the running game

Read-only tools: the game is never written to, paused or attached to, so they
are safe while someone plays. Findings go to
`docs/research/engine-knowledge.md` §13.

| Tool                                 | What                                                                                |
| ------------------------------------ | ----------------------------------------------------------------------------------- |
| `run SCRIPT ARGS…`                   | Python with capstone, pefile, numpy and unicorn (nix-shell), `tools/re` on the path |
| `mem.py`                             | `Mem` (live memory over ssh, through `memsrv`), `Exe` (the exe by address, xrefs)   |
| `memsrv/`                            | the reader on the game machine: `/proc/PID/mem`, pattern and pointer scans (Go)     |
| `rtti_dump.py`                       | live RTTI → `.cache/re/rtti.json`, `names.txt` (20 s, the game must be running)     |
| `rtti.py class\|find\|func\|vtable…` | query the dump; `export` rewrites `docs/research/data/rtti-*.tsv`                   |
| `live.py player\|entity\|anim\|…`    | live objects: V's components, an entity's animation objects, instances of a class   |
| `crowd.py [-all]`                    | the crowd managers live: switch, agents, each agent's stub and entity (dangling?)   |
| `record_pose.py [SECONDS] [NAME]`    | V's live pose to `recordings/pose-NAME.{json,bin}` for offline retarget/codec work  |
| `pose_codec.py REC [HZ]`             | offline check of the pose stream design on a recording (sizes, errors)              |
| `pose_export.py REC`                 | a recording → `REC.tpose`, which `tandem-peer --pose` plays in a loop               |
| `asm.py ADDR`                        | annotated disassembly of a function                                                 |
| `xref.py ADDR`                       | functions that reference an address                                                 |
| `addr.py ADDR\|HASH`                 | address ↔ address-library hash                                                      |
| `decompile [+N] ADDR…`               | Ghidra's C for functions (and callees N levels down); first run imports the exe     |
| `engine_check.py [--list]`           | the plugin's startup checks on the exe (`task engine:check`; engine-access.md)      |
| `compat250_check.py`                 | the 2.50 functions 2.51 inlined, run in the 2.50 exe (`.cache/re/v2.50`)            |
| `emu.py`                             | `Emu`: one function of the exe on a CPU emulator, its calls out recorded            |

Setup, once: copy `bin/x64/Cyberpunk2077.exe` and
`bin/x64/cyberpunk2077_addresses.json` from the game machine to `.cache/re/`.
`memsrv` is built and copied to `/tmp/tandem-re/` on the game machine by
`mem.py`. The Ghidra project lives in `build/ghidra` (Ghidra refuses paths
with a dotted element).

Notes:

- Where several games run (instances), `GAME_PID=PID` picks the one `Mem`
  reads (the wine process whose command line is the instance's exe);
  otherwise the first found.
- The exe loads at its preferred base under Proton: live addresses in the
  image equal the file's. Heap addresses change at every launch.
- Live reads are not synchronized with the game: a structure can be read
  mid-update. Read twice when it matters.
- `Exe.xrefs` is a byte scan for rip-relative displacements: virtual calls
  are not found; look for the vtable slot instead (`rtti.py vtable`).

## Offline: the game's files (`tools/archive/`, opt-in)

The archives' compressed files (Kraken) are decompressed by the game's own
`oo2ext_7_win64.dll` (copied read-only from the game, or
`TANDEM_OODLE_DLL=PATH` of a local copy, into `~/.cache/tandem/archive/`),
called by `tools/archive/oodle.c` under Wine. Both come from the pinned
nixpkgs (`default.nix`: `oodleLoader`, mingw-w64, static; `wine`,
`wine64Packages.stable`), built or fetched by `tools/archive/with-oodle.sh`
on its first call only: neither the devenv shell nor CI has Wine. Nothing
downloaded but nixpkgs' cache, nothing of Oodle in the repository.

| Task                                 | What                                                                     |
| ------------------------------------ | ------------------------------------------------------------------------ |
| `task re:sectors -- nodes …`         | a sector's placed nodes: class (an entity's, from its template), place   |
| `task re:sectors -- stand …`         | for each: an AI spot node MIN to MAX m away, at its height (a stand)     |
| `task re:sectors -- props …`         | each world node prop's body: ID/PART (its name in every game), place     |
| `task re:archive -- tools/archive/S` | any `tools/archive` script with Kraken (`scan.py`, `worldstate.py`…)     |
| `… carlooks.py`                      | writes `scripts/tandem/CarLookTable.reds`: the cars' looks by family     |
| `… worlddefaults.py`                 | writes `core/src/host_world_defaults.inc`: nodes' and variants' defaults |

    task re:sectors -- nodes --near -2100 -2450 900 --block ep1 --class ExplosiveTriggerDevice
    task re:sectors -- stand --near -2100 -2450 900 --block ep1 --class SniperNest --range 0 60
    task re:sectors -- props --near -915 1879.5 25 --sim default

- Sizes: Wine 409 MB (1.4 GB with its closure, 245 MB to download with the
  loader's mingw-w64), the loader 44 KB, the game's library 1.2 MB, the
  Wine prefix (`~/.cache/tandem/archive/wine64`) 292 MB. Decompressed
  files are cached in `~/.cache/tandem/archive/files`: Dogtown's 1853
  Phantom Liberty sectors with their node data, and 4016 base game
  sectors' own files, added 0.5 GB; template classes in
  `entity-classes.json`.
- Speed: a sector is read over the one ssh session by byte ranges; the
  first pass over Dogtown's sectors took about 20 min, a cached one about
  a minute. `--block ep1` (Dogtown) skips the base game's 24161.
- What a sector is, byte by byte: `sectors.py`'s docstring; the findings:
  research §13.210 (traps, nests).
- A node in a prefab variant (a quest's) may be hidden in the game: the
  scenario's in-game check (`device near`) stays the judge.
