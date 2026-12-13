# The mods tandem ships: deps/

tandem ships its own builds of the four mods it needs: RED4ext, Codeware,
TweakXL and ArchiveXL. They are built on Linux like `tandem.dll`
(clang-cl, lld-link, the xwin sysroot), from pinned sources with our
patches, and staged as the game's folders.

## Layout

<!-- prettier-ignore -->
| Path | What |
| --- | --- |
| `deps/npins/sources.json` | the pins: the four mods, RED4ext's FetchContent libraries (detours, fmt, red4ext-sdk, redscript, simdjson, spdlog, toml11, wil), the xmake-repo libraries of psiberx's mods (tiltedcore, mimalloc, minhook, hopscotch-map, yaml-cpp, spdlog) and `archivexl-release` (ArchiveXL's release zip, for its packed bundle). A mod's own git submodules (its RED4ext.SDK fork, wil, nameof, semver, clip, pegtl) come inside its pin |
| `deps/default.nix` | each pin with its patches applied: `nix-build deps -A src.all` |
| `deps/<name>/patches/*.patch` | our patches to a pin, applied in name order |
| `deps/<mod>/CMakeLists.txt` | our CMake build of an xmake mod (codeware, tweakxl, archivexl) |
| `deps/red4ext/version.cmake` | RED4ext's version (its CMake reads it from git tags) |
| `deps/cmake/toolchain.cmake` | tandem's toolchain plus what the mods need |
| `deps/cmake/psiberx.cmake`, `deps/cmake/libs/` | what the three xmake builds share; the xmake-repo libraries |
| `deps/cmake/bundle_reds.py` | the redscript bundles of a psiberx release |
| `deps/cmake/casefix.py` | links for includes written with Windows' case |
| `tools/deps.sh` | the loop below |
| `build/deps/src/<name>` | each patched source (read only, the Nix store) |
| `build/deps/<mod>/` | a mod's build; `install/`: its files alone |
| `build/deps/stage/` | the four mods as the game's folders (`bin/x64/winmm.dll`, `red4ext/RED4ext.dll`, `red4ext/plugins/<Mod>/`, `r6/…`), what the release zips hold |
| `build/deps/symbols/` | their `.pdb`, in the same folders |

## The loop

`tools/deps.sh` (`task deps:src`, `task deps:build`):

- `list`: each pin, its revision, our patch count, a checkout if any.
- `src`: every patched source into `build/deps/src`.
- `edit NAME`: a git checkout of the pin in `.cache/deps/NAME`, our patches
  as commits after the tag `upstream`. Change, commit (one commit per
  reason, its message saying why), then `save NAME` writes them to
  `deps/NAME/patches`, `drop NAME` deletes the checkout. While it exists,
  `build` builds the checkout instead of the Nix source.
- `bump NAME [REV]`: move the pin, replay our patches in a new checkout
  (fix, `git am --continue`), `save`, `drop`. A RED4ext bump also updates
  `deps/red4ext/version.cmake`; an ArchiveXL bump, the `archivexl-release`
  pin to the release zip of the same version when its `ArchiveXL.archive`
  changed:
  `npins -d deps/npins add url URL --name archivexl-release --frozen`;
  a bump of a psiberx mod to a release, its version patch ("Game patch
  2.51").
- `build [MOD…]`: red4ext, codeware, tweakxl, archivexl in that order (or
  those named), each configured (Ninja, Release, `deps/cmake/toolchain.cmake`)
  and built under build slot 1 (`TANDEM_JOBS=auto`, at most 6 jobs: 14 GB of
  RAM), installed into `build/deps/<mod>/install`; then `stage` and
  `symbols` are made anew from every built mod. No network: every source is
  a pin.

ccache is not used: the mods compile through precompiled headers, which
ccache does not cache under clang-cl.

## RED4ext

Its own CMake, as is, with:

- `FETCHCONTENT_FULLY_DISCONNECTED` and `FETCHCONTENT_SOURCE_DIR_<DEP>` for
  each of its eight dependencies, our pins.
- RED4ext.SDK from a writable copy (`build/deps/red4ext/src/red4ext-sdk`):
  its CMake writes `include/RED4ext/Version.hpp` into its own tree.
- Its version: git lookup off (`CMAKE_DISABLE_FIND_PACKAGE_Git`),
  `deps/red4ext/version.cmake` included after `project()` (the release tag
  at or before the pin, the pin's revision as metadata: `1.31.1+f4e4ea7`).
  The official release has `1.31.1` (no metadata).
- Install as upstream's: `bin/x64/winmm.dll` (the loader),
  `red4ext/RED4ext.dll`, `red4ext/LICENSE.txt`,
  `red4ext/THIRD_PARTY_LICENSES.txt`; its thin LTO
  (`CMAKE_INTERPROCEDURAL_OPTIMIZATION_RELEASE`) works under lld-link.

## Codeware, TweakXL, ArchiveXL: xmake to CMake

psiberx's mods build with xmake (`xmake.lua`) and package with
`tools/dist/package-mod.ps1`. `deps/<mod>/CMakeLists.txt` and
`deps/cmake/psiberx.cmake` reproduce both:

- Name, version and author read from `xmake.lua` (`set_project`,
  `set_version`, `set_configvar("AUTHOR")`).
- Target: `src/**.cpp`, `lib/**.cpp` (ArchiveXL: `src/**.asm` through
  llvm-ml, CMake's ASM_MASM), precompiled `src/pch.hpp`, includes `src/`,
  `lib/` and the vendor submodules, defines `WINVER=0x0601`
  `WIN32_LEAN_AND_MEAN` `NOMINMAX`, links `version` `user32`.
- xmake's release flags: C++20, `/GR- /EHsc /Ox /Ob2 /Gy` (`/bigobj`:
  Codeware), no `NDEBUG` (no `mode.release` rule: asserts stay, as in the
  official builds); `/DEBUG:FULL /INCREMENTAL:NO /OPT:REF /OPT:ICF`.
  CMake's own `/DWIN32 /D_WINDOWS /GR /O2 /DNDEBUG` are removed.
- `config/Project.hpp.in` and `config/Version.rc.in` configured as xmake's
  `add_configfiles` does: `${NAME}`, `${AUTHOR}`, `${VERSION}`,
  `${VERSION_MAJOR|MINOR|ALTER}`, `${VERSION_BUILD}` (`%y%m%d%H%M`, UTC,
  not `SOURCE_DATE_EPOCH`, 1980 in the Nix shell), `${MODE}` = `release`, `${DEBUG}` = `0`
  (`BUILD_SUFFIX` names a CName shared by the mods' builds). The resource
  through llvm-rc, which refuses a `FILEVERSION` number over 16 bits where
  rc.exe keeps its low 16: given `VERSION_BUILD & 0xFFFF` there, as the
  official DLLs have (`FileVersion`'s text keeps the whole number).
- Vendor targets: header-only ones as interface libraries; Codeware's
  `clip` static, with the mod's flags (xmake's are project-wide).
- xmake-repo libraries (`deps/cmake/libs/`), each as its package script
  builds it, with its own flags: mimalloc 2.x through its CMake, static, no
  override, `MI_USE_RTLGENRANDOM` (TiltedCore's `rltgenrandom`); TiltedCore
  static, C++17, its headers as `<TiltedCore/…>`; minhook static
  (`src/*.c`, `hde64.c`); hopscotch-map and spdlog headers only (spdlog with
  its bundled fmt, `/utf-8` for its users as the package adds under cl);
  yaml-cpp through its CMake, static, `YAML_CPP_STATIC_DEFINE` for its
  users.
- Install (component `mod`), as `package-mod.ps1`'s steps:
  `red4ext/plugins/<Mod>/<Mod>.dll`, `LICENSE`, `THIRD_PARTY_LICENSES`,
  `Scripts/` (below); Codeware `Data/` (`data/*`); TweakXL `Data/`
  (`data/*.dat`) and an empty `r6/tweaks/`; ArchiveXL `Bundle/`
  (`bundle/source/resources/*` and the packed `ArchiveXL.archive`),
  `ArchiveXL.yaml` (`config/Config.yaml`), `r6/config/redsUserHints/`
  (`support/hints/*`).
- `compose-redscripts.ps1` is `bundle_reds.py`: one file per module, each
  source's comment, blank, `module` and `import` lines dropped, CRLF, ASCII.
  The three mods' bundles are the betas' byte for byte
  (`Codeware.Global.reds` too: the pins are the betas' source).

`ArchiveXL.archive` is WolvenKit's packing of `bundle/source/raw`, not in
the repository: it comes from an official release zip
(`archivexl-release`, a pinned URL), the one file not built here. The pin
is 1.28.13's zip: 1.29.0-beta.2's `ArchiveXL.archive` is the same file
(sha256 `8efa034d…`); move it when a release changes the file.

## Toolchain additions (`deps/cmake/toolchain.cmake`)

- clang's own headers (`/clang:-resource-dir=$TANDEM_CLANG_RESOURCE_DIR`,
  set by devenv): simdjson includes `<bmiintrin.h>`, which the unwrapped
  clang does not find.
- `sdk/include/winrt` (RED4ext.SDK includes `<wrl/client.h>`).
- llvm-rc with the SDK's includes; its preprocessor is the `clang` beside
  clang-cl, which `tools/deps.sh` puts on `PATH`.
- llvm-ml for MASM (`-m64`).
- `Advapi32.lib`, as the static C++ library (`libcpmt.lib`) asks for it: a
  link in the build tree to the SDK's `advapi32.lib`.
- `-fno-delete-null-pointer-checks`: code written for MSVC's optimizer
  keeps its null checks (RED4ext.SDK's `if (this)`).
- No path of the building machine in the DLLs (a release is public):
  `-ffile-prefix-map` makes `__FILE__` relative to the checkout (`xwin/`
  for the sysroot; RED4ext's error boxes print it), `/pdbaltpath:%_PDB%`
  names the PDB by file name. `tools/release-check.sh` fails a zip with a
  file that holds this machine's home directory.

## Patches and why

<!-- prettier-ignore -->
| Pin | Patch | Why |
| --- | --- | --- |
| red4ext | `ShowLastErrorMessage`'s default `L""` | clang checks a template's unused default argument (`""` is no `wstring_view`) |
| red4ext | `Compat250`: the SDK hashes 2.51 removed, answered for 2.50 plugins | below, "2.50 plugins on 2.51" |
| codeware, tweakxl, archivexl | `using ERTTIType` in `namespace Red` (`lib/Red/Alias.hpp`) | clang refuses `Red::ERTTIType` found twice through `Red`'s using-directives |
| codeware, tweakxl, archivexl | `set_version` in `xmake.lua` | the version of the beta release built from the pin (below, "Game patch 2.51") |
| codeware, tweakxl, archivexl | `RED4EXT_INLINE` on `PackageLayoutLoader(void*, uint32_t)` (their RED4ext.SDK's `Package-inl.hpp`) | a definition in a header without `inline`: cl compiles it into the precompiled header's object alone, clang into every file (duplicate symbols). `-fpch-codegen` (cl's model) emits every inline function of the header too, and some name a pure virtual destructor never defined |

## Game patch 2.51

State on 2026-12-13 (research `re.md` §13.314, "Upstream's ports"):

- **Codeware, TweakXL, ArchiveXL**: upstream's own 2.51 ports, the commits
  of psiberx's betas: Codeware 1.22.0-beta.1 (`b73b4341`; the tag itself
  names `a291a59a`, the commit before the port), TweakXL 1.13.0-beta.2
  (`638526cd`), ArchiveXL 1.29.0-beta.2 (`daba5177`). No port of ours is
  left in their code (our ten Codeware commits are dropped). Of the hashes
  their code names (173, 140 and 200 of the 319 in
  `src/Red/Shared/AddressLib.hpp`), none is missing from 2.51's library;
  the 23 missing ones are declared and never used. Codeware's `main` after
  the beta (`65234358`) names one that is missing
  (`PhysicsProxy_GetActorWorldTransform`): not pinned.
- **Codeware's callbacks on 2.51**, upstream's choices (ours had been the
  same but for `Resource/Load`): `Component/Toggle` fires only for toggles
  from scripts (the engine's own are inlined); `Entity/Initialize` and
  `Entity/Reassemble` hook the engine's two functions
  (`Entity_RequestComponents` is inlined into them); `Resource/Load`
  listeners run in a job queued after the load job, `Resource/PostLoad`
  ones in a job before the hooked post-load handler.
- **Their version**: `xmake.lua` still says the release before (1.21.6,
  1.12.2, 1.28.13); upstream sets a release's version outside the
  repository. One patch per mod writes the beta's (1.22.0, 1.13.0, 1.29.0).
- **RED4ext.SDK** is not ported upstream: wopss `master` (73092eaa) and the
  commits psiberx's mods vendor (`f6601048`, `6aa69221`) still hold the 25
  hashes 2.51 lost, psiberx's fork `master` (6061e6e6: jobs and
  `ISerializable`, wopss PR 246) 19; wopss PR 241 has none but is open,
  under review. The official beta DLLs hold none of the 25 and the hashes
  of the ports: they were built against an SDK that is not in the pins'
  submodules. So ours stays on every copy (the `red4ext-sdk` pin, the fork
  vendored in Codeware/TweakXL/ArchiveXL, tandem's own below): the SDK ends
  the process on a missing hash. Six moved (`Handle_DecWeakRef` 0xE6CF17E4,
  `JobHandle_dtor`, `JobQueue_SyncWait`, `CString_ctor_span`,
  `CClass_sub_80`/`_88`); the others are inlined in the game, and the
  SDK's inline code now does what 2.51's inlined copies do (vault free,
  function constructors, job joins, request cancel, TweakDB access,
  `~ISerializable`'s unregister…), through hashes that exist. Seven commits
  per copy (six on `red4ext-sdk`: no `ISerializable` one), one per
  subsystem, their messages giving the proof; measured statically and in
  live memory. Drop the series from a copy once its upstream has the table
  (wopss wants PR 241 and 246 as one).
- **RED4ext**: upstream's `master` (2.51 support, no release yet).

A missing hash would show as a RED4ext message box at the first use.

### 2.50 plugins on 2.51

Plugins built for 2.50 (the player's own mods, most not updated, many
closed source) carry the 2.50 SDK: at its first use of one of the 25 gone
hashes, `RED4ext_ResolveAddress` answered 0 and the SDK ended the game
("Failed to find the address for the hash (4201325776)":
`CGlobalFunction_ctor`, LoadBegone 3.4.0). Our RED4ext answers them
(`src/dll/Compat250.cpp`, reached from `Addresses::Resolve` when the game's
library lacks a hash):

- the 5 functions that moved: the 2.51 hash's address (`CClass_sub_80`,
  `CClass_sub_88`, `Handle_DecWeakRef`, `JobHandle_dtor`,
  `JobQueue_SyncWait`);
- the other 20 (inlined on 2.51, and `CString_ctor_span`, whose 2.51 hash
  only assigns): a function in `RED4ext.dll` with the 2.50 function's
  signature, read from that function in the 2.50 exe, doing what 2.51's
  inlined copies do (the SDK's 2.51 series, above).

The log names each bridged hash once ("2.50 hash 0x… (Name) bridged to
…"): which old plugins rely on it. None of the 25 is data. Not bridged:
a hash a plugin uses of its own (Codeware's 89 gone ones in an old
Codeware, any plugin's own address table): those need the plugin
updated; an unknown hash still answers 0.

## In the release

The release zip (`task package`, `tools/package.py`) installs tandem and
the mods it needs in one extraction: RED4ext, Codeware and TweakXL as
`tools/deps.sh build` made them (`build/deps/<name>/install`), redscript as
its authors released it (the `redscript-release` pin, unzipped by the same
build: its zip has no licence file, so its LICENSE goes into tandem's
THIRD-PARTY-LICENSES.txt). Their `.pdb` files go to the symbols zip.
ArchiveXL is built but not shipped (tandem does not need it).

Each build writes `build/deps/<name>/stamp`: a hash of every file of
`deps/` and of `tools/deps.sh` (`deps_hash`), and `nix` or the checkouts
it read. The packer recomputes the hash and refuses a mod built from
another `deps/` or from a checkout (`--allow-dirty` aside, never for a
release). `tools/release-check.sh` checks each mod's main file is in the
zip and nothing of theirs lies outside their folders.

## tandem's SDK

tandem's plugin builds against `vendor/RED4ext.SDK` (a submodule, never
edited) with the series in `plugin/sdk-patches/` applied:
`plugin/CMakeLists.txt` copies the submodule into the build tree
(`RED4ext.SDK-src`), applies the patches in name order with `git apply`,
and redoes it when a patch or the submodule's commit changes; a patch that
no longer applies stops the configure step. The series is the 2.51 one
above, rebased on tandem's SDK commit (made in a checkout with
`git format-patch`, as `tools/deps.sh save` does). tandem.dll calls 11 of
the 25 gone functions (`Handle_DecWeakRef` at 42 places): without the
series it ends the game on 2.51 at the first weak handle released.

Case-only include mismatches (`RED4ext/rtti/` for `RTTI/`,
`AnimKeyFrames.hpp`) need no patch: `casefix.py` links them, in
RED4ext.SDK's writable copy, and in a directory last on each psiberx mod's
include path.

## Against the official builds

Checked on each build (`llvm-readobj --coff-exports/--coff-imports`,
the release zips' file lists):

- Same exports: the plugins `Main`, `Query`, `Supports`; `RED4ext.dll`
  `RED4ext_ResolveAddress`; `winmm.dll` its 181 forwards.
- Imports: system DLLs only. The official builds use the DLL CRT (`/MD`:
  `VCRUNTIME140*.dll`, `MSVCP140.dll`, `api-ms-win-crt-*`); ours the static
  CRT (`/MT`, the toolchain's), so nothing to install beside them, and
  each DLL has its own heap and CRT state.
- Same files as the release zips; the scripts, `Data/` and
  `ArchiveXL.archive` byte for byte, the text files (licences, `.xl`,
  `.yaml`) but for their line ends (LF here, CRLF in the zips: a Windows
  checkout).
- Larger DLLs (1.6 to 5 times): the static CRT and clang's code.

What may differ at run time from upstream's MSVC builds:

- The CRT, static (above; kept on purpose, 2026-12-11: no runtime version
  to match on the player's machine): each DLL has its own heap, `errno`,
  locale and `FILE*`s. Memory or CRT objects handed across DLLs and freed on the other
  side would break; the mods' interfaces pass the engine's types (its
  allocators), which was not audited call by call.
- Code generation: clang's inliner, register use and layout differ.
  ArchiveXL's `JournalExtension::OnGetMappinData`/`OnGetPoiData` read and
  restore `r8`/`r9` around a call through `Registers.asm`, which relies on
  the compiler not touching them in between: worth checking in game
  (journal mappins of ArchiveXL mods).
- `/GS` (stack cookies): on in both (clang-cl's `-stack-protector` by
  default). RED4ext's `/sdl` extra checks: ignored by clang-cl.
- Aliasing: clang-cl leaves type-based aliasing off (`-relaxed-aliasing`),
  as cl; null checks kept (above). `_MSC_VER` is clang-cl's 1933.
- Exceptions: `/EHsc` in both.
- RED4ext's `/Zc:preprocessor`, `/Zc:enumTypes`, `/Zc:templateScope`,
  `/Zc:__STDC__` mean nothing to clang-cl (unused-argument warnings).
