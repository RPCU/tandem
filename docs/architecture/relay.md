# The relay

`relay/` — Go, standard library only. It forwards opaque ENet datagrams
between a session's host and guests; it never parses game traffic.

- **Sessions**: a 16-byte secret the host's game draws at random for each
  session. Guests register with the secret; the relay gives each a channel
  number and stamps it on what it forwards to the host.
- **Who may host**: anyone (the open mode, the default since 2026-11-19:
  see Open mode below), each new session paying a proof of work and
  capped; hosts presenting a token from the relay's token file (a
  Kubernetes Secret, optional) skip both. Until then, and still with
  `--require-token`, only token holders: the relay is not an open
  bandwidth donor either way.
- **Join codes**: a registered host asks for a code naming its session
  (`RequestCode`, accepted only from the host's own address with its
  secret): 6 characters of Crockford's base32 (no I, L, O, U; read in any
  case, with or without the dash, O as 0, I and L as 1), drawn with
  `crypto/rand`, shown as `K7Q-2M9`. A code lives 10 minutes (`--code-ttl`)
  and dies with its session; the host's game asks again every 20 s (its
  time left, or a new code once it expired), and at once after a relay that
  went silent answers again (`ReclaimCode`: the code it had, see Replicas).
  A guest
  trades the code for the session's secret (`ResolveCode` → `Secret`),
  registers with the secret, and keeps it to join again after the code
  expired (a host that crashed and came back has a new secret: the code it
  shows then is needed). The plugin tries a code that led to no session 3
  times, then stops with why the last try failed; once in the session it joins again by the secret
  alone, so a stale code never spends lookups.
- **Codes cannot be guessed cheaply**: 2^30 codes, at most one live per
  session (≤ `max-sessions`, 256). Lookups are limited per source (an IPv4
  address or an IPv6 /64: 5 at once, then one per 6 s; told once that it is
  over, then ignored) and in total (120 failed lookups a minute from
  everyone; past that every lookup waits for the next minute, so many
  sources together are no faster). Even with 256 live sessions and the
  total cap saturated, one hit takes ~24 days on average, against codes that
  change every 10 minutes.
- **Wrong codes do not keep players out** (`codes.go`). A dozen addresses at
  the pace each is allowed (10 a minute) used the 120 up, and every join by
  code was refused while they went on. Half of it (60 a minute) is now
  anyone's; once that is gone, a `ResolveCode` is answered with a
  `Challenge` (open mode's: stateless, 26 bytes for 64) and the guest asks
  again with its proof (`ResolveCodeProved`, 33): its address is real, not
  one written on a datagram, and it cost some work. Proved lookups have the
  other half, less whoever had 3 wrong codes in it since a day (an IPv4
  address, an IPv6 /48). Only proved lookups count against an address, so
  nobody can be blamed in its place.

  <!-- prettier-ignore -->
  | | one pot (before) | two halves |
  | --- | --- | --- |
  | wrong codes answered, at most | 172 800 a day | 172 800 a day |
  | one hit on some session of 192 / 256 | 32 / 24 days | 32 / 24 days |
  | one given code found in its 10 minutes | 1 in 895 000 | 1 in 895 000 |
  | addresses that keep everybody out | 12 | 28 800 new ones a day (20 a minute, each heard and solving) |

  The sources tracked are capped (4096); a new one past that is asked for its
  proof and takes another's place, where it was ignored: 4096 made-up
  addresses in 30 s kept everybody out too. Left: guessers enough to use the
  second half up as well delay joins by code as before; joins by host ID
  never are. Tests: `TestWrongCodesFromADozenAddressesStopNobody`,
  `TestCodeFailuresFromEveryoneAreCapped`,
  `TestWrongCodesAreRememberedUnderPressure`, `TestCodeProofsAreChecked`,
  "wrong codes keep the relay busy…" (`tests/relay_test.cpp`).

- **Abuse limits**: unknown addresses never get an answer to data (no
  reflection); only registration-type requests (register, resolve a code,
  a host ID's, a page of the lobby list), padded to 64 bytes or more, are
  answered from an unregistered address, and every answer is no larger
  than its request (at most 26 bytes, a challenge; a
  lobby page fits in the request that asked for it: no amplification);
  per-client packet and byte rate limits; at most `max-sessions`; idle
  clients forgotten after two minutes. A session takes 5 guests at once
  (`MaxGuests`): the host's 3 players and its 2 spare connections (a player
  coming back while its old channel idles out, one to tell the session is
  full); the host enforces the 4 players. A guest not heard for 20 s
  (`goneAfter`; a living one speaks every 5 s) gives its place to the next
  when all are taken: a game that left stays registered for the two minutes,
  and three players back after a lost connection found the session full
  (`room_test.go`).

## Open mode

Asked 2026-11-19: "I want the relay to be usable by anyone", with no
token. It is the default (`--require-token` restores tokens-only); a host
token still bypasses everything below. tandem ships set to the public RPCU
relay (`relay = relay.rpcu.io:27460` in `dist/tandem.ini`; an empty
`relay =` turns it off), and the co-op menu no longer asks for a token.
That relay is one replica in open mode on RPCU's server sunraku (a NixOS
service running the image `zot.rpcu.io/public/tandem-relay`, pinned by
tag and digest in RPCU's own configuration, not in this repository). The
playit.gg and Kubernetes paths below stay supported, unused by it.

**The abuse model.** With no accounts, what an abuser can take is
sessions (memory, a code each) and bandwidth. Each is paid for or capped,
per source and in all, and nothing new is answered to strangers:

- **A proof of work per session opened** (`relay/internal/relay/open.go`):
  a `RegisterHost` with no valid token is answered with a `Challenge` (20:
  a stamp in seconds, the difficulty, an HMAC-SHA-256 of both and the
  host's address under a key drawn at start, cut to 16 bytes; 26 bytes for
  the 64 of the request, so the size rule and the padded-registration rule
  hold, and the relay keeps no state). The host finds a nonce such that
  SHA-256(MAC | its secret | nonce) starts with `bits` zero bits and sends
  `RegisterHostOpen` (21). The relay checks the MAC (its own challenge, to
  this address, at this difficulty), the stamp's age (2 minutes), the hash,
  and that the challenge was not used before (kept until stale): one
  challenge, one session. A refused proof is answered with a fresh
  challenge. Refreshes and probes of a session already open need nothing
  (the secret, from the host's address, as before). 17 bits by default: ~17
  ms of Go on the laptop (SHA-NI), more for the game's portable SHA-256
  (`core/src/sha256.cpp`), solved 2048 hashes a `Pump` on the net thread so
  it never stalls.
- **Caps**: at most `--max-sessions-per-source` (2) open sessions per source
  (an IPv4 address or an IPv6 /64, behind a PROXY v2 tunnel the player's
  own) and `--max-open-sessions` (192) in all, under `--max-sessions` (256).
  Refusals: 9 source busy, 4 too many sessions.
- **Bandwidth**: a token bucket per guest link and direction (`--open-kbps`
  512, twice tandem's 256 kbit/s budget; `--open-burst-kb` 128), bytes
  refilled at the rate since the last datagram, O(1) and allocation-free;
  the guest's upload bucket is taken under the lock its rate window already
  takes, the download one under the guest's. Excess is dropped and counted
  (`bandwidth`). A session's total grows with its guests (3 guests, 3
  links): the cap is on what one player's link may move, not on the game.
- **Idle sessions end** after 2 minutes, as any. A host that leaves says
  nothing, so its session holds a place until then, but not against a new
  host: one that finds no place (its source's, or the relay's) takes that of
  the host silent the longest, past `HostGone` (30 s; a game sends every
  5 s at most and gives a silent relay up after 20 s). Before, hosting a
  third time within two minutes was refused
  (`TestAHostGoneGivesItsPlaceToTheNext`).
- Unchanged: the join-code space and guessing limits, the
  unregistered-address and size rules, regions, redirects, hole punching
  (punched sessions use no relay bandwidth at all), PROXY v2.

**Cost**: the packet path of an open session is ~95–100 ns against ~75–80
for a token session (both buckets, the second guest lock on the way down,
two divisions), no allocation (`BenchmarkForwardOpen`, laptop under load).
A kept code (`code = keep`) is a token's, or an open host's by its host
key (Kept codes, below).

## Replicas

Decided 2026-11-19 (the user asked for more replicas, resilience, and to
stay efficient). **Share nothing**: each replica owns its sessions in its
own memory and never talks to the others; they know each other's public
addresses from configuration only (`--peers`, an ordered list of `ip:port`,
the same on every replica; `--shard`, this replica's index, a StatefulSet
ordinal). No state is replicated, no egress is needed, and a replica's
loss costs its own sessions a short hold (below), nobody else's.

- **The code names its owner**: `shardOf(code)` is the code's 30 bits
  modulo the number of replicas, so replicas hold disjoint codes and every
  one of them computes the same owner. A replica issues only codes it owns
  (drawn with `crypto/rand` until one falls in its shard: N draws on
  average). Codes stay 6 characters, read and typed as before. A shard
  character (7 characters) was the alternative: it keeps the space per
  replica but makes every code longer for players, and buys nothing
  against guessing (next point).
- **Guessing costs the same**: what bounds a guesser is the failed lookups
  the whole fleet allows per minute against the codes live in the whole
  fleet. `--max-code-failures` (120) is that fleet-wide budget: each
  replica allows its share, ⌈120 / N⌉ a minute. A given session is then
  exactly as hard to hit as on one relay (1 in 2^30 per guess, 120 guesses
  a minute in all), and hitting _some_ session is as hard as on one relay
  holding as many sessions (N × 256 live codes: ~24/N days). The space did
  not shrink: a guess for a code of another shard is only redirected.
- **Redirect** (`Redirect`, type 11: an address family, the address, a
  port; 12 or 24 bytes, under the 64 of the request it answers). A
  `ResolveCode` for another shard's code is answered with the owner's
  address; it spends one of the source's lookups where it arrived (the
  owner spends another), so a flood spread over replicas is no cheaper, but
  is no failure (it says nothing about whether the code is live; the owner
  counts its failures). A replica never redirects to itself. The client
  follows **one redirect within a fleet** (one more to cross regions, see
  below; `core/src/relay.cpp`), so replicas that
  disagree on the peers list cannot send it round in circles: it fails
  with "the relay's replicas sent us on twice" (a host asking for a kept
  code then asks for any code instead).
- **The entrance** (`--front`, a second UDP port): what players write in
  `tandem.ini`, a load balancer over every ready replica. It only answers
  registration-type requests, each with a redirect: a new host to its
  replica (a replica owns the sessions registered on it), a code to its
  owner, a secret to this replica if it holds the session (else "no
  session": a secret does not say where its session is, so a guest keeps
  the replica's address, `RelayStatus::at`, and joins again there). No
  session's datagram ever crosses it, so a load balancer free to move flows
  between replicas breaks nothing, and a replica that is down only drops out
  of it (readiness). A host or guest may also be given a replica's own
  address: the same redirects apply there.
- **Drain** (SIGTERM): `/readyz` turns 503 (the entrance stops sending
  players here), a new session is redirected to the next replica (or
  refused, `ErrDraining`, 8, on a relay of its own), running sessions go on
  (their refreshes, new guests, data) until they end or `--drain-timeout`
  (60 s) passes; then the process exits. A second signal exits at once.
- **A replica that restarts** (a crash, a rolling update, its node lost):
  the StatefulSet brings it back with the same ordinal, so the same shard
  at the same address, knowing nothing. The games get it all back without
  a new handshake:
  - the host re-registers its secret, then `ReclaimCode` (type 13: secret,
    the code, its seconds left; padded to 64) asks for the code it had. The
    replica grants it when it is one of its shard, nobody holds it, the
    session has no live code, and it started less than a code's lifetime
    ago (any code it issued since, it knows), for the time the code had
    left. Otherwise it answers like `RequestCode` (a new code).
  - each guest registers again with `RejoinGuest` (type 12: secret, the
    channel it had; padded to 64) and gets that channel back when free, so
    the host's proxy (and ENet) knows it at the same local address. So does
    a guest whose public address changed (Wi-Fi to cable, a VPN, a router's
    new mapping), once its old address is silent for 0.75 s (`movedAfter`):
    its game asks after 1 s without a word from the relay, is not answered
    while the old address may speak yet, asks again every 0.5 s and stays in
    the session. If the old address speaks, it gets another channel. Its own
    key goes with both registrations (16 random bytes a game keeps to itself,
    where there was padding): with another key it gets another channel too,
    or any guest, who has the secret, could take the place of one silent for
    0.75 s. A guest from before the key sends zeros, and is moved as before;
    a relay from before it takes it for padding. Test:
    `TestAGuestsChannelIsAskedForWithItsOwnKey`.
  - meanwhile the session **holds** its relayed players (below), so
    nobody leaves: positions freeze for the gap, then play goes on. Test
    "a relay that restarts within the hold" (`tests/relay_test.cpp`) kills
    a relay mid-session for 2.5 times the session's timeout, with the
    session's and the link's waits shortened (`kFast`, `kFastRelay`:
    timeout 1 s, hold 8 s; the game's are 5 s and 20 s).
- **A replica that stays down**: after its hold (20 s) the host registers
  its same secret on another (the entrance, or `relay`'s next) and binds its
  host ID there. A guest that left asks the replica that held the session,
  by the secret; once two tries in a row there went unanswered, its tries
  (one per 5 s) take turns: the secret at a configured relay (each in turn;
  the entrance answers for the replica behind it), the host by its ID, the
  first replica again (`net::Rejoin`; until 0.4.1 it asked that replica
  alone, for ever). A "no session" is final only from the replica that held
  it. Nothing changes in the relay: each try is one registration or one ID
  lookup, under their limits. Left: with three replicas or more, the ID's
  owner the one down and the entrance's guess wrong, a guest waits a few
  rounds more. Test: "the replica that held the session stays down"; not
  run in game.
- **Before** (until 2026-11-19): one replica, a Deployment with
  `Recreate` (two would have split a session), every answer at most 21
  bytes, and a restart ended every session (the games registered again and
  got a new code). An operator restarted it with

  ```sh
  kubectl -n tandem rollout restart deployment/tandem-relay # after any change
  ```

  which is now `rollout restart statefulset/tandem-relay`.

- **Changing the number of replicas** changes `shardOf`: live codes may
  then belong elsewhere. The peers list is in every replica's
  configuration, so the change rolls them all; hosts reclaim their codes
  where they still belong and get new ones where they do not (their guests,
  already in, join again by secret and are unaffected).

## Direct paths (hole punching)

Approved 2026-11-19 with the three features after it. Through the relay,
host and guest also try to reach each other directly; the relay stays the
fallback, and ENet never knows: it keeps talking to the proxy on
127.0.0.1, which only changes where it sends.

- **Introduction**: a registered client tells the relay its LAN address
  (the interface that reaches the relay, with the port of the socket it
  uses for it) and its NAT flags (`Addresses`, 14, padded to 64). The
  host does as it registers (kept, not answered); a guest once the
  connection check is done, and its `Addresses` is answered with two
  `Introduce` (15), one to it and one to its host: the other's public
  address as the relay sees it, its LAN address, a nonce the relay drew
  for the pair. 24 bytes each, 48 for the 64 of the request, sent only to
  members of the guest's own session, at most once per 2 s; LAN addresses
  are kept only when private or loopback, so a guest cannot have its host
  punch at a stranger.
- **Punching**: both send `Punch` (16: the nonce, the guest's channel, an
  ack bit) every 100 ms for 3 s, from the socket they use for the relay,
  to the other's public and LAN addresses (and to whatever address its
  punches come from). A punch is answered with an ack; an ack, or the
  other side's data from the address a punch came from, means both ways
  work: the path is up and the proxy sends ENet's datagrams there (`Data`,
  as on the relay). Only addresses a punch with the nonce came from are
  heard.
- **Fallback**: a path silent for 1.5 s while we send on it goes down,
  its traffic back on the relay at once (ENet resends what was lost); the
  guest asks for another introduction a minute later. The relay
  registration stays alive meanwhile (keepalives, probes), and a relay
  that goes away leaves a direct path running (a guest with one does not
  fail at the end of the hold). Two sides whose NATs both map each
  destination apart (the connection check) do not punch at all.
- **Settings**: `direct = auto|off` (`tandem.ini` only, not on the co-op
  menu; `coop set direct` applies it at once: off drops every path to the relay). Tests: "through
  the relay, host and guest find a direct path, and fall back to the
  relay" (up on 127.0.0.1, then the host turns it off mid-session, the
  guest falls back, the session goes on), "a host that does not punch
  back" (the guest stays relayed, nothing lost). What only a real network
  shows: two homes behind different NATs (cone and cone: up; one
  symmetric: up from the other side's punches; both symmetric: skipped).

## Several relays and regions

- **The client's list** (`relay = a, b, c`): a host probes each (`Probe`,
  17, padded to 64, answered by anyone on every port with `Observed`, 18:
  the client's address as that port sees it, 16 or 28 bytes) every 250 ms
  for a second at most and registers on the first to answer the soonest
  (starting over, after a failure or a lost relay, it chooses again). A
  guest asks the first for its code and goes down the list when one
  answers "no such code" (relays of separate networks).
- **Regions** (`--regions`, the entrance of each, `--region`, ours):
  independent fleets, sharing nothing but each other's entrances. A
  code's value modulo the regions is its region, and the rest modulo the
  region's replicas its replica (one region: the replicas' rule above). A
  lookup in another region's code is redirected to that region's entrance,
  which redirects to the owner: the client follows **two redirects at
  most** (one within a network, one across). The failed-lookup budget is
  the world's: each replica of each region allows its share,
  ⌈`--max-code-failures` / (regions × replicas)⌉, so guessing across
  regions is as slow as on one relay holding every session.

## Kept codes

- `code = keep` (`tandem.ini` only): the host registers with
  `RegisterHostKeep` (19: secret, token, salt; padded to 64) and its session
  gets its token's **kept code**: 30 bits of SHA-256 of the token and the
  salt, moved into the region and the token's replica (`keepOwner`, a hash
  of the token alone, so every salt lands on the same replica). The other
  replicas and the entrance redirect a keep registration there. The same
  token and salt give the same code every session, so friends join again
  with it.
- It lives **while its host is registered** (`Code`'s seconds left
  `0xFFFF`), dies with the session, and is in the same space with the same
  lookup limits as any code: one more live code per session, no easier to
  find (it is not guessable from anything public, and lookups do not tell
  kept from new). The newest session of a token takes its kept code (a
  host back from a crash or a reload before its old session idled out);
  the older one gets a code of its own the next time it asks.
- **Without a token** (an open relay): the host registers with
  `RegisterHostOpenKeep` (28: `RegisterHostOpen`'s fields, then a 14-byte
  keep secret, padded to 64), first challenged like any open host; the
  secret is `KeepSecret` (SHA-256 of a label, its host key and the salt,
  `net::KeepSecretOf` in C++) and stands for the token: the kept code, its
  replica and "the newest session takes it" as above, under the open caps.
  Only the host key's holder has the secret (112 bits); another salt is
  another secret. Tests: `TestAnOpenHostKeepsItsCodeByItsKey`
  (`kept_test.go`), "a kept code with no token…" and the shared vector
  (`tests/relay_test.cpp`).
- **New code** (the co-op menu): a kept code's next salt, saved to
  `tandem.ini` (`code_salt`), registered again at once (the same secret:
  the relay rebinds the session); a new one's `RequestCode` renew. A
  keep registration whose replica is away (no answer, or sent on twice)
  falls back to a new code.

## Host IDs

One-click rejoin and the Join list's online badge (2026-11-28, decided by
the user: like Steam friends' "Join game"; `relay/internal/relay/hostid.go`,
tested in `hostid_test.go`; the C++ twin in `core/src/relay.cpp`, tested in
`tests/relay_test.cpp`; **not yet run in game**).

- **The key and the ID**: a host game keeps a permanent random 128-bit
  **host key** (`host.key` next to tandem.ini, made at its first join, for
  its seat token (`session.md`), or its first hosting on a relay, with `std::random_device`, the system's cryptographic source
  on Windows; never in the repository). Its **host ID** is the first 16
  bytes of SHA-256 of a label and the key (`HostIDOf`, `net::HostIdOf`).
  The host's game gives the ID to each guest with the world at its welcome
  (`proto::HostCard`, protocol 27), and the guest keeps it on its recent
  host (`recent.txt`, `id:HEX …`). Knowing the ID binds nothing: that
  takes the key, so a past guest cannot pose as the host.
- **Binding** (`HostID`, 22: secret, key, flags, where the session is;
  padded to 64; answered `HostBound`, 23, 6 bytes, or a redirect): a
  registered host sends it as it registers and with every refresh (20 s).
  It lives `HostIDTTL` (60 s) after the last one. Flag `FlagHostOpen`: a
  guest may join by the ID; tandem.ini `campaign = invite` sends 0. The
  binding lives on the ID's **owner** (`hostOwner`: its first 31 bits
  give its region and replica, as a code's do); a replica that is not the
  owner, and the entrance, redirect it there. A binding of a session on
  the owner (the "where" family 0) is taken only from that session's
  registered host, its address and its secret; one of a session on
  another replica (family 4 or 6, that replica's address) from whoever
  holds the key. A session that goes on from another of the host's (its
  public address changed, its game crashed) says that one's secret after the
  64 bytes (80 in all, sent only then, the plain form after it for an older relay): the relay takes guests of the last 4
  such sessions, 5 minutes each (`hostWasFor`, `goesOnFrom`). Another session
  that names none, or one the relay does not know of while it knows others,
  forgets them. At most `MaxHostIDs` (4096) bindings, `MaxHostIDsPerSource`
  (4) new ones per source.
- **Presence** (`QueryHost`, 24: the ID, padded to 64 → `HostState`, 25, 6
  bytes): offline (no binding, a stale one, or its session gone), online
  (not open to a join by the ID: invite only, or the session full) or
  joinable.
- **Join by ID** (`JoinHost`, 26: the ID, then the secret of the session the
  guest was in or zeros, padded to 64 → `HostSession`, 27:
  the secret and where the session is, 22 to 40 bytes; or `HostState`
  when it may not): the guest then registers with the secret as usual,
  at that replica.
- **Guessing and listing**: 2^128 IDs; an unknown ID is answered exactly as
  an offline host; nothing lists bindings. Host lookups are limited per
  source on a bucket of their own (`HostLookupBurst` 16, then one per
  `HostLookupInterval`, 2 s: a Join list of 8 hosts asked twice in a row),
  told once when over it, then ignored; they never spend a code lookup nor
  count in the code failures' budget, so `TestCodeGuessingIsSlow` and
  `TestCodeFailuresFromEveryoneAreCapped` hold as before
  (`TestHostLookupsAreApartFromCodeLookups`,
  `TestHostIDsCannotBeGuessedOrListed`). Every answer is smaller than its
  64-byte request (`TestHostIDRepliesAreSmall`); a host not open to its ID
  never gives the secret (`TestAHostNotOpenToItsIDIsNotJoinableByIt`), but to
  a guest that names its session's or one it goes on from
  (`TestAGuestFindsItsInviteOnlyHostThatMoved`). Those are compared in constant
  time, all of them; a wrong or old one spends a lookup and is answered the
  bytes of a host not open. A game sends it only to the relay that held its
  session, its configured ones, and where those send it on (their `--peers` and
  regions), as it does to join by it.
- **After a crash**: the host's game notes its session's secret beside its key
  (`session.key`, `net::SessionNote`: every 30 s, taken away as the session
  ends); a game that finds one of the last 10 minutes names it as the session
  it goes on from.
- The game asks on a thread of the plugin's (`net::QueryHosts`, one ID at
  a time: an answer does not name its ID; 700 ms each, 4 s in all), as the
  Join list opens (`TandemNative.QueryPresence`).
- No metrics of their own yet.

## The lobby list

Public sessions in the co-op menu (2026-12-20, decided by the user;
`relay/internal/relay/lobby.go`, tested in `lobby_test.go`; the C++ twin
in `core/src/relay.cpp`, tested in `tests/relay_test.cpp`; the rules the
page applies: `core/src/lobby.cpp`, [coop-menu](coop-menu.md#public-sessions);
**not yet run in game**). Until then the relay listed nothing.

- **Opt-in**: a session is listed only while its registered host says so:
  `Announce` (29: secret, flags, players, max, protocol 2, game patch 2,
  release 3, name length 1 + name ≤ 24 bytes of printable UTF-8; padded to
  64), from the host's address with its secret, sent with every refresh
  (20 s) while tandem.ini's `lobby = public` (the co-op menu's Public
  session switch; off by default), and once with flag 0 to leave the list.
  The relay answers `Listed` (30: 0 off, 1 listed, 2 refused: a name
  empty, too long or not printable). A listing is shown only while its
  session has a live join code, and forgotten `ListingTTL` (1 min) after
  its host's last `Announce`, or with its session. A guest's `Announce`, or
  a stranger's, is ignored. Private sessions stay unlisted, their codes
  unguessable as before; host IDs and addresses are never listed.
- **An entry**: the session's join code (joined the usual way, through
  `ResolveCode`: the lookup limits apply), its flags (Phantom Liberty),
  players and the most it takes, protocol, game patch, release, the host's
  name. The page adds its relay's region label (`--region-name`, ≤ 12
  bytes of printable ASCII). No address, no secret.
- **Pages** (`ListSessions`, 31: region 1, shard 1, after 6 (a code, zeros
  from the first), padded to 64…1200 bytes, the client's choice →
  `SessionList`, 32: region, shard, next region, next shard, label, count,
  entries): a replica lists its own sessions in code order after `after`,
  as many as fit in the request's size, so **no page is larger than its
  request** (`TestListRepliesAreNeverLarger`; a request under 64 or over
  1200 bytes is not answered). The page names the next cursor: the same
  replica (more, after its last code), the next shard, the next region's
  shard 0, or 0xFF (the end). A cursor naming another replica or region is
  redirected there (`Redirect`, as codes are; the client follows two at
  most for each page); the entrance redirects to the cursor's replica.
- **Rate**: list requests have their own per-source bucket (`--list-burst`
  8, then one per `--list-interval`, 1 s), told once when over it, then
  ignored, and a world-wide cap (`--max-lists` 1200 a minute), each
  replica of each region its share, ⌈cap / (regions × replicas)⌉. Neither
  spends a code lookup nor counts in the code failures' budget
  (`TestListsHaveTheirOwnBucket`, `TestListsFromEveryoneAreCapped`;
  `TestCodeGuessingIsSlow`, `TestCodeFailuresFromEveryoneAreCapped` and
  `TestHostIDsCannotBeGuessedOrListed` hold as before). Behind a PROXY v2
  tunnel the bucket is the header's address and the size rule counts the
  payload (`TestProxiedListsCountTheirRealSourceAndPayload`).
- **Replicas and regions share nothing**: each lists its own sessions; the
  game walks every replica of every region from each relay of its
  `relay =` list (`net::ListSessions`, 512-byte pages, 700 ms each, 64
  pages at most, a session seen twice kept once), on a thread of the
  plugin's, as the Public sessions page opens or is refreshed (3 s apart at
  least, `lobby::RefreshNow`).
- Metrics: `tandem_relay_listed_sessions` (gauge),
  `tandem_relay_session_lists_total{result}` (`page`, `limited`,
  `redirected`).

## The connection check

Once registered, the client probes two relay ports from its relay socket:
the replica in use and a second one (the fleet's entrance, or the relay's
port + 1, an entrance's by default; a host with several relays also has
their answers from choosing). `RelayStatus` then has its public address
and port as the relay sees them, whether the port is the socket's own, and
its NAT's mapping: the same public port for every destination (`Stable`:
"direct connections likely") or one per destination (`Varies`, a symmetric
NAT: "relay only"); fewer than two answers leave it unknown. The co-op
menu shows it; it travels in `Addresses`' flags and `Introduce`, and two
`Varies` sides skip punching.

## Behind a gateway (kgateway)

Asked 2026-11-19: run the relay behind kgateway without losing
performance or adding latency. Researched the same day; the answer is
**HTTP yes, UDP no** (`deploy/kubernetes/kgateway`).

- **The relay needs each datagram's real source address**: it is the
  client's identity (registration, the unregistered-address rule),
  its lookup limits' source, what `Observed` reports and what `Introduce`
  hands the other side for hole punching. Behind a UDP proxy every
  datagram comes from the proxy. Envoy's udp_proxy keeps one upstream
  socket per client session (sessions keyed by the client's 4-tuple,
  replies sent back through it), so clients would still be told apart,
  but all as the gateway's IP: one lookup budget for everyone (the 5-code
  burst shared by every player), a connection check and introductions
  naming the gateway, hole punching dead.
- **kgateway routes no UDP** (v2.5.0, 3 Nov 2026, and its v2.5.2 patch of
  13 Nov 2026, Envoy 1.39.6, Gateway API 1.7.0): UDPRoute is GA in Gateway
  API since v1.6, but kgateway's support is an open pull request
  (kgateway-dev/kgateway#14704, opened 12 Sep 2026). That PR translates a
  UDPRoute to Envoy's udp_proxy with `idle_timeout: 60s` fixed (Envoy's
  default is 1 minute; not configurable yet) and per-session, not
  per-packet, balancing, and it explicitly skips the Gateway's proxy
  protocol policy on UDP listeners ("TCP connection settings").
- **Envoy cannot send the PROXY protocol on UDP** (udp_proxy API, Envoy
  1.34 to 1.41-dev): its session filters are `dynamic_forward_proxy`,
  `http_capsule`, `ext_authz`; the upstream PROXY protocol is a TCP
  transport socket. The feature requests for UDP (envoyproxy/envoy#19004,
  #38560, the latter for the listener side) were closed as not planned.
  `use_original_src_ip` keeps the client's IP but not its port, needs
  `CAP_NET_ADMIN` and routing the replies back through Envoy, and
  kgateway does not expose it: not an option.
- **So a `--proxy-protocol` mode was not built for kgateway**: nothing in
  that stack would send the header. (It was built the same day for
  playit.gg, which does: next section.) Other senders (nginx's stream module has
  `proxy_protocol v2` since 1.31.4, but whether it applies to UDP
  datagrams, and to each or only a session's first, is disputed:
  nginx/nginx#1061) would work with it if they send v2 the same way.
- **What works today**: the base's per-replica UDP LoadBalancers with
  `externalTrafficPolicy: Local` (no hop added, addresses kept), and
  kgateway for `/healthz`, `/readyz`, `/metrics`.

## Relay pods on edge nodes (kernel forwarding)

Asked 2026-11-19 for RPCU (OpenStack, NixOS, FluxCD, Kubernetes on
Hetzner: no UDP load balancer, nothing on the hypervisors): the relay as
pods, kgateway as the HTTP entry, and UDP routed so that the relay sees
every player's own address and port, replies go back the same way, and no
latency is added. Built the same day (`deploy/kubernetes/edge`, a
component; `kgateway-edge`, it over the kgateway overlay); the operator's
guide is [Relay pods behind kernel forwarding](../relay.md#relay-pods-behind-kernel-forwarding).

- **The kernel forwards, nothing proxies**: a DNAT keeps the source and
  conntrack undoes it on the replies. The two conditions: no SNAT or
  masquerade on the way in, and replies leaving through the box that made
  the DNAT.
- **One StatefulSet per replica, each pinned to its node**
  (`tandem.dev/relay-edge: "N"`, required node affinity), because a
  replica's public address is its node's and one StatefulSet's pods share
  one template. Each has one pod with the replica's ordinal
  (`spec.ordinals.start`, Kubernetes 1.31), so `apps.kubernetes.io/pod-index`,
  the shard and every Service selecting it stay as in the base; a
  selector label of its own (`tandem.dev/relay-replica`) keeps their
  selectors apart. Both come from the base's StatefulSet
  (`base/relay`, a kustomization of its own for that), not a copy. Rejected:
  one StatefulSet with a topology spread over the edge label (it spreads,
  but cannot put ordinal N on node N, and a pod cannot read its node's
  labels to take its shard from them).
- **hostPort, not NodePort** (both documented): the client's default ports
  on every edge address, the port open on the pod's node only, one DNAT by
  the CNI whatever kube-proxy does. Cost: Pod Security `baseline` refuses
  hostPort, so the namespace runs at `privileged` enforcement (or a policy
  exception); NodePort with Local stays `restricted`.
- **The address on another node** (a floating IP on the gateway node):
  documented (an nftables DNAT there, a connection mark and a route table
  on the pod's node for the replies), not built: pinning the replica on
  that node needs none of it.
- **DNS** (RPCU's dnsmasq) only names the addresses: the game resolves
  each `relay =` name once per link (IPv4, `getaddrinfo`, the first
  answer); `--peers` stay addresses.

**Self-diagnosis** (`relay/internal/relay/sources.go`): nothing in the
protocol shows an address was rewritten, but the addresses do. Every 10 s
(with the sweep) the relay judges the registered clients and the sources
of the minute's registration-type requests (registrations, lookups,
probes: control traffic, each source once, at most 1024; the data path
never samples, `TestForwardDoesNotSample`). At least 4 sources and most of
them private, loopback, link-local, in 100.64.0.0/10 or in
`--internal-cidrs` (`internal`), or at least 8 from one or two addresses
(`few`): a warning once a minute naming one internal address, and
`tandem_relay_source_nat_suspected` at 1. `--expect-public-clients=false`
turns it off (a LAN; the loopback tests and `task relay:run` pass it).

Sources read (2026-11-19): Envoy's udp_proxy configuration and API
reference (envoyproxy.io, `latest` = 1.41.0-dev, and v1.34.7);
kgateway's v2.5 release blog (kgateway.dev); kgateway-dev/kgateway#14704;
envoyproxy/envoy#19004, #36881, #38560; Gateway API's UDPRoute reference
and the v1.6 release post (kubernetes.io); nginx's
`ngx_stream_proxy_module` documentation and nginx/nginx#1061.

## Behind a PROXY v2 tunnel (playit.gg)

Asked 2026-11-19: expose the relay through playit.gg tunnels, which send
the PROXY protocol v2 on UDP ("proxy protocol v1 is ignored on UDP
tunnels", playit.gg/support/what-is-proxy-protocol).

- **What playit's agent does** (playit-cloud/playit-agent,
  `packages/agent_core/src/network/udp/udp_clients.rs`, read on master,
  agent 2.0): one socket toward the local service per client flow (flows
  keyed by the client's address, the tunnel's address and the tunnel),
  and on creating it, **the header alone, as a datagram of its own**,
  then the client's datagrams unchanged. Answers come back on that socket,
  with no header, and go to the flow's client. A flow ends after 60 s
  with both sides silent, or 90 s with one (our clients send every 5 s at
  most: flows live). Agents up to 0.15 are reported to put the header in
  front of every datagram instead (FH1-ReImagined/forza-live#11): both are
  read.
- **`--proxy-protocol`, `--trusted-proxies`** (`relay/internal/relay/proxy.go`;
  default `127.0.0.1/32,::1/128`, the agent as a sidecar). A datagram that
  starts like a header is taken only from a trusted proxy and only whole:
  signature, version 2, command PROXY (LOCAL: dropped), family INET or
  INET6 with its addresses and ports, TLVs skipped to the header's length.
  A header alone records its flow (the proxy's socket → the client) and is
  not answered; one with a payload gives the payload. Anything without a
  header from an untrusted address is dropped (`untrusted_proxy`), a
  broken header too (`proxy_header`).
- **Who a client is**: it is registered by the proxy's socket for it
  (unique per client: the agent's flow), so the data path is the same
  lookup as without a proxy and answers go to that socket, no header. Its
  real address (`client.public`, the header's) is what every rule that
  is about the player uses: the lookup limits' source, `Observed` (the
  connection check), `Introduce` (hole punching to the player itself, not
  through playit), the logs. Behind a proxy, the "unregistered address"
  rule is about the flow: data from a flow nobody registered is dropped.
- **The size rule counts the payload**: a reply is never larger than the
  request without its header (the header is the proxy's, not the
  client's), and a header alone gets no answer.
- **A relay that restarts under a running agent** never gets the flows'
  headers again: their datagrams come from a trusted socket it has no
  client for. They are served by the socket (registration, data: the
  session goes on), but get no `Observed`, no introduction, and the
  proxy's address as their lookup source, until the flow is new (a player
  reconnecting). Not dropping them is what keeps the hold-and-resume of a
  restart working.
- **Cost**: allocation-free. The header-once agent adds one byte compare
  to the data path; for header-on-every-datagram agents, data datagrams
  skip the trust check and the address parse (only a registered socket
  forwards, and only a trusted header registered it). Measured with the
  laptop loaded (load 6), three runs each: `Forward` 84–90 ns,
  `ForwardProxied/header-once` 82–85 ns, `header-every-datagram` 80–88 ns,
  0 allocations, so within noise (under 10 %) of the direct path.
- **Tests**: parsing (v4, v6, LOCAL, TLVs, truncated, wrong signature,
  version, command, family, port 0, v1 text), trusted and untrusted
  senders, every rule with proxied clients (registration, codes, data
  both ways, `Observed`, introductions, lookups per real source, no
  reflection), both agent behaviours, flows older than the relay, the
  size rule; `relay/internal/proxyfwd`, a test-only stdlib forwarder doing
  what the agent does, over real sockets (Go) and in front of a relay in
  `tests/relay_loopback.sh` (tandem-peer hosting and joining through it).

## The packet path

Measured on the laptop (Ryzen 7 6800U, 16 threads, Go 1.27, `go test
-bench . ./internal/relay/`), before → after:

| Benchmark                                   | Before                    | After          |
| ------------------------------------------- | ------------------------- | -------------- |
| `Forward` (one datagram, no socket)         | 165 ns, 1 alloc (208 B)   | 72 ns, 0 alloc |
| `ForwardParallel` (256 sessions, all cores) | 250 ns, 1 alloc, one lock | 46 ns, 0 alloc |
| `Loopback` 1 pair, 1 reader (forwards/s)    | 121 k                     | 136 k          |
| `Loopback` 8 pairs, 1 reader / 4 readers    | 90 k / —                  | 102 k / 275 k  |

- **No allocation per packet**: a `Data` datagram is forwarded in place
  (same size, only its channel rewritten) from the reader's buffer; every
  other answer is appended to a buffer the reader reuses.
- **Locks**: the data path takes only read locks: the client table is in
  64 shards keyed by `netip.AddrPort`, a session's guests behind its own
  `RWMutex`. Registrations, codes and lookups keep one control lock. Each
  client's rate window has its own lock, never contended (below).
- **Several readers** (`--readers`, default min(CPUs, 8)): as many sockets
  bound to the port with `SO_REUSEPORT` (`net.ListenConfig.Control`, the
  standard `syscall` package), the kernel spreading clients over them by
  address, so a client always lands on the same reader. Forwarding counters
  are per reader, on their own cache lines. Elsewhere than Linux, one.

Wire format (`relay/internal/relay/wire.go`, big-endian, `TNR1` + type):

| Type                   | Body                                                         | Direction                    |
| ---------------------- | ------------------------------------------------------------ | ---------------------------- |
| 1 `RegisterHost`       | secret 16, host token 32, pad to 64                          | host → relay                 |
| 2 `RegisterGuest`      | secret 16, guest key 16, pad to 64                           | guest → relay                |
| 3 `Registered`         | channel 2                                                    | relay → client               |
| 4 `Data`               | channel 2, ENet datagram                                     | both ways                    |
| 5 `Keepalive`          | —                                                            | client → relay               |
| 6 `Error`              | code 1 (bad token, no session, full…)                        | relay → client               |
| 7 `RequestCode`        | secret 16, renew 1, pad to 64                                | host → relay                 |
| 8 `Code`               | code 6, seconds left 2                                       | relay → host                 |
| 9 `ResolveCode`        | code 6, pad to 64                                            | guest → relay (unregistered) |
| 10 `Secret`            | secret 16                                                    | relay → guest                |
| 11 `Redirect`          | family 1 (4 or 6), address 4 or 16, port 2                   | relay → client               |
| 12 `RejoinGuest`       | secret 16, channel 2, guest key 16, pad to 64                | guest → relay                |
| 13 `ReclaimCode`       | secret 16, code 6, seconds left 2, pad 64                    | host → relay                 |
| 14 `Addresses`         | flags 1, count 1, count × (IPv4 4, port 2), pad 64           | client → relay               |
| 15 `Introduce`         | channel 2, nonce 4, flags 1, public 4+2, LAN 4+2             | relay → host and guest       |
| 16 `Punch`             | nonce 4, channel 2, ack 1                                    | client ↔ client              |
| 17 `Probe`             | nonce 4, pad to 64                                           | client → relay (anyone)      |
| 18 `Observed`          | nonce 4, family 1, address 4 or 16, port 2                   | relay → client               |
| 19 `RegisterHostKeep`  | secret 16, host token 32, salt 4, pad 64                     | host → relay                 |
| 20 `Challenge`         | stamp 4, bits 1, MAC 16                                      | relay → host (no token)      |
| 21 `RegisterHostOpen`  | secret 16, stamp 4, bits 1, MAC 16, nonce 8, pad 64          | host → relay                 |
| 22–27                  | host IDs (see Host IDs)                                      |                              |
| 29 `Announce`          | secret 16, flags 1, listing, pad 64                          | host → relay                 |
| 30 `Listed`            | state 1 (off, listed, refused)                               | relay → host                 |
| 31 `ListSessions`      | region 1, shard 1, after 6, pad to 64…1200                   | client → relay (anyone)      |
| 32 `SessionList`       | cursor 4, label, count 1, entries (code 6, flags 1, listing) | relay → client               |
| 33 `ResolveCodeProved` | code 6, stamp 4, bits 1, MAC 16, nonce 8, pad 64             | guest → relay (unregistered) |

A listing: players 1, max 1, protocol 2, game 2, release 3, name length 1,
name. Type 28 is another change's (sealed registration).

Error codes: 1 bad token, 2 no session, 3 full, 4 too many sessions, 5
taken, 6 no such code, 7 slow down, 8 draining (no replica to send a new
session to), 9 source busy (open mode: this address hosts as many sessions
as it may).

- **Observability**: JSON logs; on `--http`, `/healthz` (alive),
  `/readyz` (503 while draining), Prometheus `/metrics` (sessions, clients,
  draining, packets, bytes, drops, codes issued and reclaimed, lookups,
  refusals and redirects by kind) and the same counters as JSON on
  `/debug/vars` (`expvar`).
- **Running one** (tokens, systemd, the image, firewall, limits, replicas): [`docs/relay.md`](../relay.md).
- **Shipping**: `nix-build -A relayImage` builds an OCI image with only the
  static binary and CA certificates, running as uid 65532;
  `nix-build -A relayImageArm64` the same for arm64 (cross-compiled,
  pushed with the other as one multi-arch tag).
- **Kubernetes** (`deploy/kubernetes/base`): a StatefulSet of 2 (a stable
  ordinal is the shard and picks the replica's own Service; a Deployment's
  pods have no identity to hang an address on), `Parallel` pod management,
  rolling updates one at a time, a PodDisruptionBudget of one unavailable,
  preferred anti-affinity across nodes, readiness on `/readyz`, 75 s of
  grace for the 60 s drain. One UDP LoadBalancer Service per replica
  (`apps.kubernetes.io/pod-index` selector) and one for the entrance, all
  `externalTrafficPolicy: Local` to keep players' addresses; the peers
  list from a generated ConfigMap the overlay replaces (its hash rolls the
  replicas). Non-root, read-only root, no capabilities, seccomp
  `RuntimeDefault`, no service-account token, a NetworkPolicy with UDP in
  from anywhere, metrics only from `monitoring`, and **no egress**
  (everything the relay sends is a reply on a flow a player opened, and
  replicas never talk to each other). The host-token Secret comes from the
  overlay's secret store.

**On the game side** (`core/src/relay.cpp`, `tandem/relay.hpp`) the session
talks to the relay through a small UDP proxy on 127.0.0.1, so ENet never
knows the relay exists. A guest's ENet connects to the proxy's local
socket; the proxy wraps what it sends in `Data` and unwraps what comes back
(datagrams ENet sends before the relay registered it wait, a few at most).
A host's ENet keeps listening on its port for direct guests; the proxy opens
one local socket per relayed guest (relay channel) and sends from it to
ENet's port, so ENet sees each relayed guest as its own address
(127.0.0.1:N); a socket silent for a minute closes. The proxy is pumped
around each ENet service in `Session::Poll`, which waits on ENet's socket
and the proxy's together, so relayed traffic takes no extra frame. Only the
relay's address is heard on the outer socket, and only ENet's own socket on
the local ones. A host whose relay fails (no answer, refused token) keeps
hosting directly and tries the relay again every 20 s, from the configured
address; a guest's failure ends its join with the relay's reason ("no
session has this join code (wrong, or expired)").

**A relay that goes silent** (`RelayLink`, `Session::Poll`): registered,
the link asks the relay again (its registration, answered at once) after
1 s without a datagram from it (5 s for a host with no relayed guest), and
calls it lost 2 s later. While lost (`RelayLink::Holding`, at most
`kHoldMs`, 20 s) the session does not judge the peers it carries (their
ENet backstop is set past the hold when they connect), the link asks every
0.5 s, and the relay's refusals are not taken as final (a restarted replica
says "no session" until the host is back). A refusal never counts as
hearing the relay. A registered host refused with session taken (5) moved:
its public address changed (NAT rebinding, an address renewed) and the
relay holds its session for the old one until that idles out (2 min); it
registers at once under a new secret (`RelayLink::OnRefused`: a new
session, its status error says so; relayed guests come back by host ID or
code, a code not kept changes). Its host ID refused (2, no session; 7)
reads `hostBound` unknown; 2 also calls the relay lost at once and asks it
(its answer: Registered, a relay that restarted, or 5). When it answers, the host asks
for its code back and each relayed peer gets a ping and a full timeout to
be heard again. Past the hold a guest's link fails (its session ends, and
the plugin joins again by secret at `RelayStatus::at` every 5 s,
`net_thread.cpp`; a secret the relay no longer has, `net::kRelayNoSession`,
is dropped for the host's ID from its card, else tandem.ini's ID or the
code, and with none the guest stops), and a host's starts over at the configured address
(another replica, a new code). Before this, a relay gap longer than the
5 s session timeout ended every relayed session: guests came back as new
players after the host's 20 s refresh. These waits (and a host's choice
among its relays, a direct path's punching and its silence) are
`RelayOptions::times` (`net::RelayTimes`): the defaults are the game's,
the tests shorten them (`kFastRelay`), as `Timing` does for the session;
`relay-loopback` went from 82 s to under 10 s that way, with the relays'
`--drain-timeout 1s` (their 60 s drain on the cleanup's SIGTERM was most
of it).
