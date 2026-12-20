# Session and transport

**Handshake** (`core/src/endpoint.cpp`): `Hello` (magic, version, name) →
`Welcome` (your player id, host id, host clock) or `Refused`; the host then
broadcasts the `Roster`. A guest's messages count only after its `Welcome`,
and the host stamps every relayed `PlayerState` with the sender's own id: a
guest cannot speak for someone else.

**Liveness** (`core/src/session.cpp`, `Timing` in `endpoint.hpp`): a
connection that acknowledges nothing for **5 s** is dead, on either side.
ENet pings an idle peer every 0.5 s, so a live one is heard from several
times a second and a hiccup of 1–2 s passes. `Session::Poll` checks it
itself (time since the peer's last acknowledgement) because ENet's own
timeout only fires when a backed-off resend is due (5 to 30 s); ENet's
stays as a backstop at 10 s. A host that never answers a connect is given
up after the same 5 s ("could not reach the host"). After a stall of our
own (`Poll` not called for a while) peers get a moment to be heard before
they are judged. A goodbye (`Refused`, `Bye`) is delivered before the
disconnect that follows it, and a guest's `Bye` removes it at once.

**Slots and returning players**: the host takes up to `kMaxGuests` (3)
welcomed guests, 4 players in all (`kMaxPlayers`), and refuses the next
with "the session is full (4 players at most)" (`kSessionFull`, shown as
the end notice), but keeps
`kSpareConnections` (2) more ENet connections open, so a returning player
can always reach it. A `Hello` under the name of a player whose connection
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
replaced: a namesake joins as another player, shown as "a (2)". A returning
player is matched by the name it asked for (`Hello::name`, sanitized), not
the one the session shows it under. A guest numbers its states
from the host clock's millisecond at its `Welcome`, so what it sends after
coming back is newer than what it sent before.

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
a `PlayerJoined` for each player present, a guest's story from its record:
`Endpoint::StoryNow`; a host's, only the others' flags and gates from it),
as at a join; a host shows no "joined" for them (`sessionrules::JoinNews`)
(2026-12-14, read offline, not run: `session-load-host`,
`session-load-guest`). Before it, our street vehicles still in the
session's record (the old world's bodies) are said gone (`TrafficGone`
away), and the ids of new ones come from the plugin's counter
(`TandemStreet.NewId`), not the new script's: restarted at 1, it named a
new car with the id of one still shared (traffic.md). Our NPCs and bodies
still in the record go the same way (`Endpoint::OurWorldAnew`: those a
partner inherited at our loading screen stay theirs; the others stood
frozen on the other screens for good), and the new scripts' NPC ids come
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
there too. A loaded V of the other body (`Runtime::Start`'s `body`) starts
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
through the relay by its **join code** (see [The relay](relay.md)). A guest
joining by code goes through the relay; given the host's address too, it
tries that first and switches to the relay when the host has not answered
within half the timeout (2.5 s), without reporting an end in between
(`JoinTarget` in `endpoint.hpp`). Direct by hand: the co-op menu's Join by
address (`coop-menu.md`), as `role = join` with `address` would, its last
address kept as `last_address`. An IPv6 address ("[2001:db8::1]:27450",
or bare on the default port) goes through the socket shim below
(`hosts::Check`, `tests/hosts_test.cpp`).

**Encryption and IPv6: the design** (decided 2026-12-20; item 85 of the
0.4.0 inventory; built: the seal, below). ENet (vendored, not edited) speaks IPv4 and
sends datagrams in clear, and its compressor hook cannot carry a MAC (it
keeps a "compressed" datagram only when it is smaller) nor knows the peer.
So both go in a **socket shim** of ours, as the relay path already does
(`RelayLink`: ENet on a local socket, our code on the network side):

- ENet binds loopback; the shim owns the real socket, dual-stack (IPv6
  with IPv4-mapped addresses), and maps each remote address (v4 or v6) to
  a loopback port ENet sees as the peer, so `hosts::Check` accepts IPv6
  and nothing above `Session` changes.
- Per remote: an X25519 handshake (two datagrams before ENet's connect
  goes through; HKDF-SHA-256 of the secrets with the host's ephemeral and
  static keys gives a key each way) and XChaCha20-Poly1305 per datagram
  (a 64-bit counter as the nonce, a 64-datagram replay window). Overhead:
  24 bytes a datagram (counter 8, tag 16), inside `budget_test.cpp`'s
  margin.
- Who the host is: the guest pins the host's static X25519 key, carried
  where the guest learns the host (the join code's relay answer, the host
  ID's binding, the invite, `recent.txt`): trust on first use for an
  address typed by hand, then pinned per host. The relay forwards
  ciphertext it cannot read (it sees sizes, timing, addresses).
- The relay's own control traffic carries host tokens: the relay
  publishes a static X25519 key (`relay_key` in tandem.ini beside
  `relay`), and token-bearing registrations are sealed to it: X25519 of
  a fresh ephemeral key per datagram and its key, then HMAC-SHA-256 as
  both keystream (HMAC of a derived key and a counter) and MAC,
  encrypt-then-MAC (relay.md, "Sealed requests"): what Go's standard library
  has (`crypto/ecdh`, `crypto/hmac`, `crypto/sha256`; ChaCha20-Poly1305
  is not in it) and the C++ side already has (`sha256.hpp`) with
  Monocypher's X25519.
- C++ primitives: a vendored single-file library under an MIT/BSD/CC0
  licence (Monocypher, CC0/BSD-2), a submodule.

Built: **the seal** (`tandem/seal.hpp`, `core/src/seal.cpp`, Monocypher
4.0.3 in `vendor/monocypher`): `SealKeysOf` (X25519, then HKDF-SHA-256
salted `tandem seal 1` over the initiator's then the responder's public
key; none for a low-order key), `Sealer` (counter, cipher text, tag:
`kSealOverhead` 24 bytes; never a nonce twice) and `Opener` (refuses a
forged, changed, cut, repeated or too old datagram; only one that opens
moves the window); `HmacSha256` and `HkdfSha256` beside `Sha256`.
**The handshake** (`SealHello`, `AnswerSealHello`, `ReadSealReply`): a
36-byte hello (the guest's ephemeral key), an 84-byte reply (the host's
ephemeral and static keys, a 16-byte proof); the keys come from both
X25519 secrets (guest ephemeral with host ephemeral, and with host
static), so only the static key's holder derives them and proves it; a
static key other than the pinned one is refused. The host answers a
resent hello with the reply it stored (a new ephemeral key would give
other keys). `seal_test.cpp` checks RFC 4231, 5869 and 7748's vectors, a
man in the middle, a forged or changed reply.

**The shim** (`core/src/seal_shim.hpp`; `Session::Listen`, `Connect`,
`ConnectRelay` and `Endpoint::Host`, `JoinTarget::seal` take
`net::SealOptions`; none: ENet on its own socket, as before): ENet binds
127.0.0.1, the shim the network, dual-stack (`DualStack()`; IPv4 alone
where the system has no IPv6), one 127.0.0.1 socket per remote standing
for it to ENet (at most 32, forgotten after 60 s silent). On the wire a
datagram's first byte says what it is: `t` a handshake's, 0x03
(`kSealedTag`) a sealed one (`kShimOverhead`, 25 bytes on ENet's,
counted in the session's traffic, and so in `budget_test.cpp`, which runs
sealed), anything else ENet's own (its first byte's low nibble is 0 or
0xF for the peer IDs used here). A game that does not seal (an older
build, or sealing off): a guest hearing no reply within `handshakeMs` (1
s) goes on unsealed, never with a pinned key; a host takes an unsealed
guest unless `allowPlain` is off; a remote once sealed never goes back
to unsealed. A pinned key that does not match ends the join with
`net::kSealKeyChanged`. `Session::SealOf` / `Endpoint::SealOf`: each
peer's state, the host's key learnt, the remote's address. Through a
relay the shim stands in front of `RelayLink` (a guest's shim on
127.0.0.1, the proxy hearing from it; a host's relay forwards to the
shim's port), so relayed datagrams are sealed end to end. `Probe` goes
through a shim too. Addresses: `hosts::Check` takes IPv6
(`[2001:db8::1]:27450`, bare on the default port), written bracketed;
the relay itself is still reached over IPv4. Tests:
`seal_shim_test.cpp` (raw ENet: IPv4 and IPv6 loopback, pinning, each
side unsealed, sealing off), `seal_session_test.cpp` (endpoints),
`relay_test.cpp` (sealed through the relay).

**In the game** (`net_thread.cpp`): every session goes through the shim
(IPv6 addresses too), sealed unless tandem.ini's `seal = off` (the
`unsealed` state, chosen). A host seals with its key, `seal.key` beside
tandem.ini (its X25519 secret, 64 hex digits, made once at random; one
that is not a key is kept as `seal.key.bad` and a new one made; one that
cannot be read: no sealing that session, `unsealed`). A guest pins the
key its last join proved, on the host's entry in `recent.txt` (`seal:HEX`,
`hosts::PinOf`, `NoteSealKey`; by ID or by address, never for a code: no
host is known before its welcome). A host whose key is not the pinned one
ends the join with `Reason-SealKeyChanged`; its Join list row then says
its key changed (`Menu-RecentKeyChanged`), and picking it forgets the
old key (`TandemNative.ForgetSealKey`, `Popup-KeyForgotten`): picked
again, it is joined and its new key learnt. A guest's host, or a host's
guest, that does not seal registers `unsealed` (over with the session,
or when the last such guest leaves). The mock player seals the same way
(testing.md, its flags).

The relay's own control traffic: the host's token, kept code secret and
host key go sealed to the relay's key (`relay_key`; relay.md, "Sealed
requests").

What is left to build: the relay reached over IPv6 (its link, `RelayLink`,
and its wire's addresses are IPv4: a relay's redirects, introductions and
`Addresses` carry 4-byte addresses; a player on IPv6 only reaches a host
directly).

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
  Scenario `solo`.
- Configuration: `tandem.ini` next to the DLL, read at startup; the
  default is solo (`role = off`). Every key with its default is in
  `dist/tandem.ini` (shipped as `tandem.default.ini`) and
  `docs/INSTALL.md` ("Every setting"); each is explained in the topic file it belongs to:
  role, address, port, name, `last_address` here; `relay`, `relay_token`,
  `join`, `code`, `direct` (`relay.md`); `level_gap` (`progression.md`); pose (`players.md`); story,
  quest_freeze, `quest_interact`, `exception` (`story.md`,
  `story-coop.md`); scene_privacy, `scene_replay` (`scene-replay.md`); time_host
  (`time.md`); `friendly_fire` (the host's session rule,
  `combat-coverage.md`); `enemy_scaling`, `enemy_scaling_health` (the
  host's too, `npcs.md`); `stealth_scaling` (the host's too, `stealth.md`); `link`, `pings` (`comms.md`); `notices`
  (`coop-menu.md`), `markers` (`players.md`), `nameplates`, `party_hud`
  (`presence.md`); `death_ledger`, `death_bodies` (`regions.md` §14), `overlap`,
  `overlap_despawn`, `own_crowd` (`regions.md` §6); `vehicle_move` (`kinematic_ride`, its older form: `vehicles.md`); `saves` (off: a test game, which never saves: `two-instances.md`);
  `leave`, `checkpoint` (`progression.md`); `vehicle_rewards`, `lend` (`garage.md`);
  `trade` (`trade.md`); `native_prompts` (`prompts.md`); `race_car` (`activities.md`, "Races"); `recorder`, `recorder_max_mb`,
  `recorder_segment_minutes`, `recorder_pose` (`recordings.md`); `observer`, `observer_drift_m`,
  `observer_frame_ms`, `observer_captures`, `observer_max_mb` (`observer.md`);
  `log = warn|info|debug` (`netcode.md`); `compat` (`release.md`). The
  co-op menu's Settings page changes a few of them (`coop-menu.md`).
  Releases, startup and join-time compatibility checks, bug reports:
  `release.md`.
