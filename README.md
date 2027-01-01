# tandem

Co-op multiplayer for Cyberpunk 2077 (patch 2.51): two to four players in
one shared Night City — same story, same enemies, each with their own V.

## Play

Every player needs Cyberpunk 2077 on PC at patch 2.51, the Phantom Liberty
expansion, and the same tandem release.

1. [Download tandem 0.5.7](https://github.com/RPCU/tandem/releases/tag/0.5.7):
   the file `tandem-0.5.7+….zip`, not the `symbols` one nor "Source code".
2. Extract it into the game's folder. The mods it needs are in it.
3. Start the game and open **Co-op** in the main menu. One player hosts and
   sends the others the code on their screen; the others join with it.

The guide, step by step, with help when something goes wrong:
[INSTALL.md](docs/INSTALL.md), [en français](docs/INSTALL.fr.md). What is
new: [the notes of 0.5.7](docs/release-notes/0.5.7.md), [0.5.6](docs/release-notes/0.5.6.md), [0.5.5](docs/release-notes/0.5.5.md), [0.5.4](docs/release-notes/0.5.4.md), [0.5.3](docs/release-notes/0.5.3.md), [0.5.2](docs/release-notes/0.5.2.md), [0.5.1](docs/release-notes/0.5.1.md) and [of 0.5.0](docs/release-notes/0.5.0.md). tandem is young: keep
a copy of your saves.

This is an unofficial fan work and is not approved/endorsed by CD PROJEKT
RED.

tandem is free, all of it. If you enjoy it, you can support it on
[Ko-fi](https://ko-fi.com/banhcanh2006).

## For developers

tandem is a RED4ext plugin (C++, a Windows DLL cross-compiled on Linux)
with redscript and TweakXL records, a mock second player and tests that
run on Linux, and a small Go UDP relay for players behind NAT.

It has been played mostly between two games on one machine and against the
mock player. See the [roadmap](docs/ARCHITECTURE.md#roadmap) for what each
milestone has verified. Earlier releases, with their notes:
[0.4.0](docs/release-notes/0.4.0.md), [0.3.0](docs/release-notes/0.3.0.md)
(patch 2.51), [0.2.1](docs/release-notes/0.2.1.md),
[0.2.0](docs/release-notes/0.2.0.md) (patch 2.50).

## Build (Linux)

```sh
direnv allow        # or: devenv shell
task sysroot        # once: MSVC CRT + Windows SDK headers via xwin
task build          # tandem.dll + the mock player + tests
task test
```

The Windows sysroot is downloaded by `xwin`, which accepts Microsoft's
licence for the CRT and SDK on your behalf: read it first.

## Try it

```sh
task deploy                      # install tandem.dll in the game (GAME_HOST=anya)
task peer -- host --mode mirror  # a mock second player that mirrors you
# in red4ext/plugins/tandem/tandem.ini: role = join, address = <this machine>
task logs
```

`anya` is the developer's game machine; set `GAME_HOST` and `GAME_DIR` to
yours (`Taskfile.yml`).

## Relay (NAT fallback)

`tandem-relay` (`relay/`, Go standard library only) forwards a session's
traffic when the players cannot reach each other directly. The image is
built by CI on every push to `main` and on version tags:

```
zot.rpcu.io/public/tandem-relay:<8-char commit>   # every push to main
zot.rpcu.io/public/tandem-relay:<x.y.z>           # tags
```

```sh
task relay:test
task relay:image                 # OCI image built with Nix
docker build -t tandem-relay relay/   # the same image without Nix
task k8s:check                   # deploy/kubernetes/base
```

Running one (host tokens, systemd, the Kubernetes base and its overlay,
firewall, replicas): [docs/relay.md](docs/relay.md).

## Release

```sh
tools/build.sh --force build:plugin test # build (here or on anya), test
task package:files               # build/package/tandem-<build>.zip + symbols zip
task release:check               # the zip checked before it is published
```

Cutting and publishing one, step by step: [release.md](docs/architecture/release.md#cutting-a-release).

## Docs

- [Installing and playing](docs/INSTALL.md) ([en français](docs/INSTALL.fr.md)) — for players: requirements, hosting and joining, troubleshooting
- [Running a relay](docs/relay.md) — for whoever operates a tandem-relay
- [Releases](docs/architecture/release.md) — packaging, compatibility checks, bug reports
- [First two-player session](docs/playtest.md) — the checklist
- [NOTICE](NOTICE) — third-party code and credits
- [Architecture](docs/ARCHITECTURE.md) — authority model, threading, roadmap, and the index of the topic files in `docs/architecture/`
- [Engine knowledge](docs/research/engine-knowledge.md) — what earlier projects learned about the engine, with sources: the index of `docs/research/engine/`
- [AGENTS.md](AGENTS.md) — rules for AI agents working on this repository

## Licence

tandem is released under the [MIT licence](LICENSE). The third-party code
it is built with, all MIT, is listed in [NOTICE](NOTICE) with its own
licence files under `vendor/`.
