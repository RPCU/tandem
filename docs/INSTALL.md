# tandem: install and play

tandem is a co-op mod for Cyberpunk 2077: two to four players in one Night
City, each with their own V. One player **hosts** with one of their saves
(or a new game); the others **join** with a V of their own. The host's
game runs the world and the story; every guest keeps their own V,
inventory and save.

Version française : [INSTALL.fr.md](INSTALL.fr.md).

**tandem is young.** Much of it has only run in the developers' own
tests. Keep a copy of your saves (`Saved Games/CD Projekt
Red/Cyberpunk 2077` in your user folder) before your first session.

Every player installs the **same tandem release**: two different releases
refuse each other with a message.

- [In short](#in-short)
- [What you need](#what-you-need)
- [Install](#install), [Update](#update), [Uninstall](#uninstall)
- [First start](#first-start)
- [Hosting](#hosting) and [the relay](#the-relay-playing-across-the-internet)
- [Joining](#joining)
- [What your V brings home](#what-your-v-brings-home)
- [The host's rules](#the-hosts-rules)
- [Playing together](#playing-together) and its [known limits](#known-limits)
- [Settings](#settings)
- [Troubleshooting](#troubleshooting)
- [Reporting a bug](#reporting-a-bug)

## In short

Everyone who plays:

1. Have Cyberpunk 2077 patch 2.51 with Phantom Liberty, and on Windows
   Microsoft's [Visual C++ Redistributable][vcredist] (run it once).
2. With the game closed, extract the tandem zip into the game's folder
   ([where it is](#install)). The mods it needs are in it.
3. Start the game: the main menu now has a **Co-op** entry.

The one who hosts: **Co-op** → **Host a game**, pick a save or a new game.
Once in the world, a code such as `K7Q-2M9` shows and is already copied:
paste it to your friends.

The ones who join, once the host is in the world: copy the code, **Co-op**
→ **Join a game** → **Join with K7Q-2M9 (copied)**, then pick your V. You
arrive beside the host. To stop: pause menu → **Co-op** → **Leave
session**. Your own save loads, and your V has what it earned.

## What you need

| What                    | Version                   | Notes                                                                                        |
| ----------------------- | ------------------------- | -------------------------------------------------------------------------------------------- |
| Cyberpunk 2077 (PC)     | patch **2.51**            | the executable's file version is `3.0.88.65183`; a newer 2.x patch: below                    |
| **Phantom Liberty**     | owned, installed, enabled | the expansion is required on **every** player's game (see below)                             |
| Windows 10/11, or Linux | Linux: Steam with Proton  | Steam launch option `WINEDLLOVERRIDES="winmm,version=n,b" %command%`, as for any RED4ext mod |

On Windows, RED4ext and the mods below need Microsoft's **Visual C++
Redistributable** (x64). Many PCs have it, sometimes too old: run
[Microsoft's installer][vcredist] once, it installs or updates it. Linux
players need nothing here (Proton brings its own).

**The mods tandem needs come in its zip**, in the versions it was made
with: [RED4ext][red4ext] (loads `tandem.dll`), [redscript][redscript]
(compiles tandem's scripts), [Codeware][codeware] (tandem's scripts and
menus use it) and [TweakXL][tweakxl] (loads the records of the other
players' bodies). All four are their authors' own releases, unchanged.
Extracting the zip installs them, or replaces the copies you have, newer
ones too: if another of your mods then asks for a newer Codeware or
TweakXL, install that one over it. Your other RED4ext mods must be made
for patch 2.51 as well: one made for 2.50 can close the game at start. If
you install another version of one of the four yourself, tandem needs at least RED4ext **1.32.2**, redscript
**0.5.32**, Codeware **1.22.3** and TweakXL **1.13.1**, made for patch 2.51:
the versions made for patch 2.50 do not run on it. redscript 1.0 (a
rewrite, on GitHub) compiles tandem's scripts too, but not Codeware 1.22's:
keep 0.5.32 until Codeware's page says it supports 1.0 (on Nexus Mods: [RED4ext][red4ext-nexus], [redscript][redscript-nexus],
[Codeware][codeware-nexus], [TweakXL][tweakxl-nexus]).

**Phantom Liberty is required, for the host and for every guest.** A V
brings what it owns into the other players' games: its weapons, clothes
and cyberware, its vehicles, its perks. With the expansion a V has items
and vehicles whose records only exist in a game that has it, and the Relic
skill tree. A game without it could not show or apply what the other one
sends, and the two would fall out of step. So tandem does not try: without
Phantom Liberty installed and enabled (the game's main menu shows it as
part of the game), co-op stays off and your game is the single-player one;
a player who lacks it cannot join, and both players are told why.

Not needed: [ArchiveXL][archivexl] (tandem ships no archive; tandem reports
its version when it is there), Cyber Engine Tweaks, Mod Settings (tandem
has its own settings page).

tandem checks all of this when the game starts. If the game is an older
patch, has no Phantom Liberty, or a mod above is missing or too old, tandem
turns itself off (your game runs as if it were not installed) and the
**Co-op** entry of the main menu tells you what to fix. On a newer 2.x
patch tandem still starts, tells every player the patch is unchecked, and
turns off each part of co-op whose check at start fails, until a tandem
update for that patch.

[vcredist]: https://aka.ms/vs/17/release/vc_redist.x64.exe
[red4ext]: https://github.com/wopss/RED4ext
[redscript]: https://github.com/jac3km4/redscript
[codeware]: https://github.com/psiberx/cp2077-codeware
[tweakxl]: https://github.com/psiberx/cp2077-tweak-xl
[archivexl]: https://github.com/psiberx/cp2077-archive-xl
[red4ext-nexus]: https://www.nexusmods.com/cyberpunk2077/mods/2380
[redscript-nexus]: https://www.nexusmods.com/cyberpunk2077/mods/1511
[codeware-nexus]: https://www.nexusmods.com/cyberpunk2077/mods/7780
[tweakxl-nexus]: https://www.nexusmods.com/cyberpunk2077/mods/4197

## Install

1. Close the game. Extract the tandem zip (`tandem-<version>.zip`) **into
   the game's folder**, the one that holds `bin`, `engine` and `r6` (Steam:
   right-click the game → Manage → Browse local files; GOG Galaxy: the
   game → Manage installation → Show folder; Epic: the game's ⋯ → Manage →
   the folder icon), and let it replace the files it asks about. Windows'
   **Extract All** offers a new folder named after the zip: choose the
   game's folder instead. You get tandem and the mods it needs:

   ```
   red4ext/plugins/tandem/   tandem.dll, tandem-report.exe, tandem.default.ini,
                             exceptions.txt, INSTALL.md, INSTALL.fr.md,
                             LICENSE.txt, NOTICE.txt, THIRD-PARTY-LICENSES.txt,
                             scripts/ (*.reds)
   r6/tweaks/tandem/         the records (*.tweak)
   bin/x64/winmm.dll         RED4ext's loader
   red4ext/RED4ext.dll       RED4ext
   red4ext/plugins/Codeware/ Codeware
   red4ext/plugins/TweakXL/  TweakXL
   engine/, r6/config/       redscript
   ```

2. On Linux, set the Steam launch option above (RED4ext's loader needs it).
3. Start the game. The main menu has a **Co-op** entry. The first start
   creates `red4ext/plugins/tandem/tandem.ini` from `tandem.default.ini`.

You do not need to edit anything to play: until you start a session from
the Co-op menu, tandem does nothing to your game.

**With a mod manager.** The zip has the game's own folders at its top, the
layout Vortex's Cyberpunk 2077 support installs for RED4ext and redscript
mods: in Vortex, drag the zip onto the Mods page (or Install From File)
and deploy. Mod Organizer 2 (2.5 or newer) manages RED4ext mods too; there,
the files tandem writes next to `tandem.dll` (`tandem.ini`, the list of
recent hosts, bug reports) land in MO2's Overwrite folder. Neither was
tried by tandem's developers: if the Co-op entry does not show, install by
hand as above.

## Update

Delete `red4ext/plugins/tandem/scripts` and `r6/tweaks/tandem` (a file left
over from an older release can stop every script mod from loading), then
extract the new zip over the old one. (Up to 0.4.0 the scripts were in
`r6/scripts/tandem`: tandem moves those out of the way itself.) Your `tandem.ini` is kept: a release never contains
that file. **Every player updates to the same release.** A mod manager
does both steps itself when you install the new version over the old one.

After a game update, wait for tandem's release for it, which brings the
mods updated too: until then tandem stays off.

## Uninstall

Delete these two folders (or remove the mod in your mod manager):

```
red4ext/plugins/tandem
r6/tweaks/tandem
```

The mods that came with tandem (RED4ext, redscript, Codeware, TweakXL) may
serve your other mods: keep them, or remove them as their own pages explain.

The first one also holds what tandem wrote for you: `tandem.ini`, the hosts
you joined (`recent.txt`, `campaigns.txt`), your host key (`host.key`, and `session.key` while you host), the
last session's summary and your bug reports. Outside them tandem writes
nothing but small notes inside the saves made with it (whether a save is a
co-op campaign, the rewards a guest was already paid). Such a save
loads without tandem, with the same V, items and stats (tried once,
2026-12-25, on patch 2.51); keep a copy of your saves from before all the
same.

## First start

The game's main menu and its pause menu each get a **Co-op** entry.

The first time you host or join, a popup asks for **your co-op name**: the
name the other players see over your V and in their party list, 1 to 16
characters (no `;` or `#`). Cancel keeps `V` for now and asks again next
time. You can change it later in **Co-op settings** → **Name** (from the
next session).

The main menu's Co-op page:

| Entry                       | What                                                                                                                                                      |
| --------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Continue co-op campaign** | the newest save of a world you hosted in co-op, hosted as it loads                                                                                        |
| **Host a game**             | the game's own **Continue** or **Load game**, or **Start a new co-op game** (lifepath, character creation), hosted                                        |
| **Join a game**             | the hosts you joined before, or **Enter a join code**                                                                                                     |
| **Play solo**               | drops a choice made above                                                                                                                                 |
| **Co-op settings**          | [Settings](#settings)                                                                                                                                     |
| **More options**            | **Join by address** (a host on your network or VPN, without the relay), **Public sessions**, **Write a bug report** ([Reporting a bug](#reporting-a-bug)) |

The pause menu's Co-op page has **Host this game** and **Join a game** out
of a session; in one, **Copy the join code** (host; **Invite** while there
is no code) and **Leave session**; then **Co-op
settings** and **More options**: what the main menu's has, and in a session
**New join code** (host) and **Partners' mods**.

Both pages show a **status panel**: the host's join code in large letters,
who is in the session and their ping, the campaign's state, the host's
rules, what differs between your game and the others', and what your game
runs without (see [Troubleshooting](#the-status-panel)). How the connection
goes (the port, direct or through the relay) is on **More options**.

## Hosting

A session has one host and up to three guests. The host's game runs the
world: the story, enemies, time, weather. Ways to host:

- **Start a new co-op game** (main menu, Co-op, Host a game): two friends
  starting a campaign together. The game's own New Game follows; the session starts
  as the new V's world loads.
- **Host a game** (main menu, Co-op): your Continue or any save.
- **Continue co-op campaign** (main menu, Co-op): the newest save of a
  world you hosted before.
- **Host this game** (pause menu, Co-op): the world you are playing, at
  once.

A world you hosted from the Co-op menu becomes a **co-op campaign**: every
later save of it remembers it. When you load it again, any way (the game's
own Continue, a quick load, after a death), tandem does what its **Friends
may join** setting says (Co-op settings, the host's own):

- **any time** (the default): it is hosted as it loads; friends who
  joined you before can drop in with one click (below), others with your
  join code. "Co-op campaign open: friends can drop in."
- **with a new code**: it is hosted with a new join code each session, for the
  friends you send it to; one-click rejoin is refused.
- **when I host**: you play alone; pause menu → Co-op → Host this game opens it.

**The join code.** Through a relay (the default), as soon as the relay
gives your session a code your HUD shows it for a few seconds, "Co-op join
code: K7Q-2M9, copied: paste it to your friends": it is in your clipboard.
It stays on the pause menu's status panel in large letters, and **Copy the
join code** copies it again. Send it to your friends. With **Friends may join: any time** (the default)
it is **the same every session**: they can keep it, and it works while you
host. With the two other settings it is a new one each session, which
lasts 10 minutes and is then replaced: the panel shows the current one.
**New join code** (More options) gives a new one at once, which shuts out
whoever only knew the old one. Once a guest is in, their game finds
the session again by itself after a disconnection ([below](#what-your-v-brings-home)).

### The relay: playing across the internet

A relay is a small server that passes the traffic between players who
cannot reach each other directly (most home connections). tandem comes set
to the **public relay at `relay.rpcu.io`**, run by tandem's project and
open to anyone: there is nothing to set up. Good to know:

- It is a free service with no guarantee. A host without a host token can
  have only a few sessions open at once from one address, and each guest's
  traffic is capped (above what tandem needs).
- The game's traffic is **not encrypted** (not planned: no
  account, password or payment crosses it): whoever runs a relay can read
  it (positions, names, the story's state), and sees the players' IP
  addresses. Play through a relay run by people you trust.
- With a relay, tandem also tries to connect the players directly (lower
  latency, the relay as a fallback); `direct = off` in `tandem.ini` keeps
  everything on the relay.

**Your own relay.** Any group can run one: a small VPS or a home server
with one UDP port forwarded is enough. How: [Running a
tandem-relay](https://github.com/RPCU/tandem/blob/main/docs/relay.md).
Every player then writes its address in `red4ext/plugins/tandem/tandem.ini`
and restarts the game:

```ini
relay = relay.example.org:27460
; hosts only, if the relay's operator gave you one:
relay_token = 64 hex digits
```

A **host token** lifts an open relay's limits on your sessions. A relay that takes only token holders needs one. Keep it
to yourself. An empty `relay =` turns relays off.

### Without a relay: same network, VPN, or a port forward

- **Same network, or a VPN** (Tailscale, NetBird, ZeroTier): the host opens
  pause menu → Co-op → **Invite**, which shows the host's addresses and
  port when there is no relay. The guest picks **Join by address** and
  types that address (or a host name, such as a Tailscale machine name).
  The port can be left out when it is the default (27450). tandem connects
  over IPv4 only: with a VPN, use the host's IPv4 address (Tailscale and
  NetBird give each machine one, `100.x.y.z`). The first time, Windows may
  ask the host whether the game may accept connections: allow it (private
  networks).
- **Across the internet, with a port forward**: the host forwards **UDP
  port 27450** on their router to their PC (UDP, not TCP) and gives the
  guest their public address; the guest types `that.address:27450` in
  **Join by address**. Another port: `port = …` in the host's
  `tandem.ini`, and the guest types `address:port`. Some connections cannot
  forward a port at all (carrier-grade NAT, mobile): use a relay.

## Joining

Main menu → Co-op → **Join a game** (or the pause menu's, which joins from
the world you are in):

1. **Pick the host.** The first time, copy the code your friend sent you:
   **Join with K7Q-2M9 (copied)** is the first row. Or **Enter a join code**
   and type the one their game shows (the dash is optional). After
   that, the hosts you joined are listed. A host that hosts on a relay has
   a badge: **NAME (online: join)** joins in one pick, no code needed;
   **NAME (online, not open to you)** is invite only or full: ask them for
   a code; **NAME (offline)**.
2. **Pick your V** (main menu only): **Your V from last time (level N,
   place)** when you joined this host before, **Create a new V** (the
   game's own New Game, for a campaign started together), or the game's
   Continue or Load game for another V.
3. **You arrive beside the host**, behind a loading screen, wherever they
   are: "Joined NAME's session". (When your V is busy, in a scene or a
   car, the arrival waits for it; seated, you get up first. A new V plays
   its lifepath's opening first, and arrives once it lets you go.)

**Join by address** is the same without a code, for a host on your network
or VPN.

A code no game has is said at once, in the menu, before anything loads: ask
your friend for the one on their pause menu, it may have changed. While you
join, problems are said in words: "Can't reach NAME yet (their game did not
answer): retrying". A refusal no retry changes (another
version, the session full, no Phantom Liberty, a code no session has)
stops at once; anything else stops after a minute: "Couldn't join NAME:
REASON. You play on in your own world". You are never stuck: you keep
playing your own world.

**Leaving**: pause menu → Co-op → **Leave session**, or the pause menu's
own Exit. When the host leaves or quits, the session ends for everyone and
each guest is back in their own world.

## What your V brings home

The world and the story are the host's save. As a guest:

- **Saving during a session saves your V only** (quick save or the pause
  menu's Save): its level, skills, perks, items and money, never the
  host's world. Your own save stays the world you left when you joined;
  your V comes home to it with what it earned, at the trip home or at
  your next load after a crash. (With `host_world = off`, saving leaves
  the session for a moment, saves your own world, and joins again.)
- **Your V keeps everything it earned**: XP, level, street cred, skill
  progress, perk points, money, loot, crafting parts, ammo, quest rewards
  (iconics included), items traded with other players, achievements.
- **Gigs and NCPD work done away from the host are your own.** Your own
  world's are played there (some 200 m from the host), and they are
  marked done in your game when you are home. Near the host, the host's
  are played: one you are in the middle of stops, and goes on where you left
  it once you are 200 m apart. A gig the host has already done goes on with
  the host beside you. Both of you are told as you come near each other.
- **Your own story is untouched.** While you play in the host's story,
  yours waits, and your journal shows the host's; on leaving, your journal
  and quests are back as they were. Quests done with the host are noted in
  your save, so their rewards are not paid twice when your own story gets
  there.
- **Your stash and car trunks** work in a friend's game for what you store
  there: take it back when you like; at home it is in your pack. What was in
  them before you joined waits for you at home.
- **Helping a friend with a quest you have done** pays you its XP and
  eddies once, not its items.
- **You give back the host's quest items** (keycards, quest shards and
  props) when you leave, so they cannot unlock your own quests out of
  order.
- **A vehicle** a host's quest gives while you took part is noted as earned
  (`vehicle_rewards = keep` in `tandem.ini` also puts it in your garage).

**When the connection drops**, you stay where you are, safe, while your
game tries again for up to two minutes; back, you go on in place. If you are
down, it waits about 25 seconds.

When the session ends, however it ends, your own save loads: you are back
where you stood when you joined. A few seconds later your V has what it
earned, the game saves, and tandem says "Back in your own world. Your V
keeps what it earned in co-op: saved". When it says "save to keep it for
good" instead (your own world could not be saved before the join), save
your game yourself. To go back: pause menu → Co-op → **Join a game**; when
your own connection dropped, your place is kept for 3 minutes. The pause menu's
Exit (to
the main menu, or Close game) saves your V first; when no save can be made
(in combat, in a scene), it asks whether to exit without saving.

## The host's rules

The host decides, for everyone in their session (Co-op settings, on the
host's game; a guest's page shows the host's in one line, "Host's rules:
enemy health x1.6, enemy damage x1.0, detection x1.2, level gap 8,
friendly fire on"):

| Row               | Recommended | What                                                                                                                                  |
| ----------------- | ----------- | ------------------------------------------------------------------------------------------------------------------------------------- |
| **Enemy health**  | x1.6        | an enemy's health with two of you near it, x1.0 (as in solo) to x2.5; the page says it for three too (x2.2)                           |
| **Enemy damage**  | x1.0        | how much enemies' shots, blades and explosives hurt, the same for each of you, x0.5 to x3.0; not a fall, a barrel or a partner's shot |
| **Detection**     | x1.2        | how fast enemies, cameras and turrets notice you, for two of you: x1.0 (as in solo) to x2.0; the page says it for three too (x1.4)    |
| **Level gap**     | 8           | enemies follow the players' average level, at most this many levels above the lowest player: 5, 8, 12, no limit                       |
| **Friendly fire** | on          | your shots, blades and grenades hurt the other players: aim well; off, they never do                                                  |

Enemy health and detection multiply the game's own difficulty, which the
page names. One hit still takes no more of your health than the difficulty
allows, a partner's shot too (all the pellets of a shotgun together). Alone, nothing of this applies. Pick a row to step it up, or
use the left and right arrows (on a QWERTY keyboard, A and D too). The host's game difficulty applies to everyone too. A guest's own rules
count again when that guest hosts.

## Playing together

What is shared, in short:

- **The story**: the host's quests, journal, calls, texts and subtitles
  reach every guest. Near the host's scene a guest sees its actors and
  hears their lines; in a cutscene, a braindance or cyberspace the guest
  watches through the host's eyes ("Stop watching" leaves). Only the host
  picks dialogue choices; guests see the choices and their partners'
  cursors and can suggest one. Romance and private one-to-one scenes stay
  private: the others see you busy.
- **Enemies and the city**: everyone fights the same enemies and sees the
  same crowds near each other, in the same clothes and cars; police heat is each V's own, and a
  partner's wanted level shows on their marker. Doors, elevators, cameras,
  turrets, barrels, glass and screens follow the host's game. Time of day
  and weather are the host's.
- **Each other**: names over the other Vs, a party list under your health
  bar, markers on the HUD, minimap and map. Scanner tags reach
  your partners. Partners are in your phone's contacts: call them. To stop
  sharing scans with one, pick their name there, then **Hang up**; **Call**
  shares again. With a cyberdeck, scan a partner's V: the quickhack panel
  offers the same as the phone (trade, join, ask to join you, see through
  their optics, call), at no cost and with no harm to them.
  A partner's eyes glow gold on a call, blue when they scan, red when they hack. The game closes the
  phone in combat and in scenes; the panel still offers the call in combat.
  A partner who leaves is no longer linked.
- **Down, not dead**: a V that would die while a partner is up goes down,
  a partner revives it by holding the interact key on it for 10 seconds. If nobody comes within 2 minutes
  (counted on your screen), it is out: it gets up beside a partner once
  the fight is over. From 20 seconds on, holding the phone key does the
  same without the wait. Down again within 5 minutes of a revive, it is
  out at once. Only when every V is down at
  once does the host's game show the death screen.
- **Travel**: when one player fast travels, the others are offered to
  join. **Join NAME** (their row in your phone, their marker on the map)
  brings you to them, once every 3 minutes, not while either of you is in a
  fight or wanted; when they are in a guarded place, you arrive at your
  nearest fast travel point outside; you can ride in a partner's car when a seat is free ("Ride with
  NAME"). Partners may drive your cars (`lend` in `tandem.ini`).
- **Pointing** is off: with `pings = on` in `tandem.ini`, the scanner's tag
  key (the middle mouse button by default) marks what you look at for
  everyone. Tagging an enemy in the scanner always reaches your partners.
- **Loot is shared**: a container, a body, a bag or a dropped gun holds
  the same things for everyone, and who takes one first has it. Quest items,
  keycards and iconics reach every V.
- **Each player's own**: vendors and their stock, money,
  your apartment and stash, your garage.

### Known limits

Honest and short; what tandem does about each is on the status panel.

- **Young**: some features have only run against a simulated second
  player, or only in the developers' tests. When something looks wrong, a bug report helps
  ([below](#reporting-a-bug)).
- **Two to four players**, IPv4 only (IPv6 deferred: the relay covers
  NAT), and the game's traffic is not encrypted (no sensitive data
  crosses it).
- **Only the host's story moves.** A guest's own quests wait during a
  session and are not advanced by it; only the host chooses in dialogues.
- **Things each game draws its own way**: blood spatter, bullet holes and
  scorch marks; flames and smoke; debris (car parts, severed limbs,
  shards) can come to rest in different places; birds and
  ambient trains; lightning strikes; the moment of a song on a car's radio
  (the station is the driver's); ads on screens.
- **By design, each player's own**: an emptied container still glows for a
  partner who has not looted it; vendors' stock; apartment decorations.
- **A guest's own gig is played with the host only when the host has done
  it**, and rewards the guest alone; any other waits while the host is near.
  The host's gigs are played together and reward everyone.
- **Other mods**: an item, vehicle or character from a mod the other game
  lacks shows there as a similar vanilla one, and both of you are told;
  mods that add quests need to be the same on every game.
- **When your game cannot run part of co-op** the way it should, it says
  so ("Co-op runs without: …") and keeps a line on the status panel; the
  other players are told too. When it is a part co-op cannot do without,
  co-op stays off and the Co-op page says why.

## Settings

**Co-op settings** (both menus' Co-op page) starts with
[the host's rules](#the-hosts-rules), yours when you host (a guest in a
session has no row for them), and **Friends may join**: any time, with a new
code, when I host ([Hosting](#hosting)). **Name and screen**, behind it, is
each player's own (a guest's only page):

| Row            | What                                                                                                  |
| -------------- | ----------------------------------------------------------------------------------------------------- |
| **Name**       | your co-op name                                                                                       |
| **Notices**    | all; important (no news: rides, calls, pauses…); minimal (only what asks for an answer or went wrong) |
| **Markers**    | the other players' markers on the HUD, minimap and map                                                |
| **Names**      | the name over the other players: near (to 12 m), always, off                                          |
| **Party list** | the list under your health bar                                                                        |

Each change is saved at once. Everything else is in
`red4ext/plugins/tandem/tandem.ini`, read when the game starts, with a
comment above each key; unknown keys and bad values are reported in
tandem's log and ignored. The keys most players may want: `relay` and
`relay_token` (a relay of your own), `port`, `direct`, `lend`, `link`,
`pings`, `spectate`, `leave` (what happens to a guest's world on leaving),
`vehicle_rewards`, `trade`.

### Every setting

| Key                         | Default                         | What                                                                                                                                                                                                                                                                                                              |
| --------------------------- | ------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `name`                      | `V`                             | The name the other players see over your V and in their party list: 1 to 16 characters, no `;` or `#`. While it is `V`, the Co-op menu asks for one the first time you host or join. A host shows a second player of the same name as "V (2)".                                                                    |
| `nameplates`                | `near`                          | The name over the other players: `near` (full to 12 m, gone at 20 m), `always` (any distance in view, smaller and fainter far away), `off`. A partner you are linked with (`link`) also has an entry with their health in your party list, on screen.                                                             |
| `party_hud`                 | `on`                            | The party list under your health bar: each linked partner's name, health and state. It moves below a holocall and hides with the game's HUD. `off` hides it.                                                                                                                                                      |
| `markers`                   | `on`                            | A marker for each other player (HUD, minimap, map).                                                                                                                                                                                                                                                               |
| `notices`                   | `all`                           | `important`: no news (rides, calls, pauses…). `minimal`: only what asks for an answer or went wrong.                                                                                                                                                                                                              |
| `campaign`                  | `open`                          | Host: what a co-op campaign does when it loads. `open` hosts it (friends drop in, by one click or your code); `invite` hosts it with a new code each session, no one-click rejoin; `closed` plays alone until Host this game.                                                                                     |
| `role`                      | `off`                           | `off`: solo until you start a session in the Co-op menu. `host`: host at every load. `join`: join `address` or `join` at every load.                                                                                                                                                                              |
| `port`                      | `27450`                         | UDP port the host listens on, and the port a guest calls when none is typed.                                                                                                                                                                                                                                      |
| `address`                   | none                            | `role = join`: the host's address.                                                                                                                                                                                                                                                                                |
| `relay`                     | `relay.rpcu.io:27460` (shipped) | A tandem-relay, `host` or `host:port` (default port 27460): the public RPCU relay, open to anyone, by default; several, comma-separated: a host takes the nearest; empty: none.                                                                                                                                   |
| `code`                      | `new`                           | Host, with `campaign = closed` only: `keep` gives the same join code every session, `new` another each time (`open` always keeps it, `invite` never).                                                                                                                                                             |
| `code_salt`                 | `0`                             | Written by **New join code**; not set by hand.                                                                                                                                                                                                                                                                    |
| `relay_token`               | none                            | Optional: a host token of that relay (64 hex digits), lifting an open relay's limits on your sessions (needed on a token-only relay). Hosts only. Keep it to yourself.                                                                                                                                            |
| `join`                      | none                            | `role = join`: the host's join code.                                                                                                                                                                                                                                                                              |
| `lobby`                     | `private`                       | `public`: a session you host on the relay is listed in the Co-op menu's **Public sessions** for anyone to join (your name, players and versions; never your address); the Co-op page's **Public session** switch sets it. `private`: only those you give the code to.                                             |
| `direct`                    | `auto`                          | Through a relay, also try to reach the other player directly (lower latency, the relay as fallback). `off`: always the relay.                                                                                                                                                                                     |
| `last_address`              | none                            | The address **Join by address** last joined (`host:port`); an empty answer there joins it again.                                                                                                                                                                                                                  |
| `link`                      | `auto`                          | Who sees your scanner tags and Ping reveals: `auto` every partner (until you hang up on them in your phone), `ask` the partners you link with, `off` nobody.                                                                                                                                                      |
| `pings`                     | `off`                           | `on`: a key marks what you look at for everyone, and you see the others' marks.                                                                                                                                                                                                                                   |
| `pose`                      | `on`                            | Exact body poses of the other players. `off`: stock animations only.                                                                                                                                                                                                                                              |
| `story`                     | `on`                            | Share the host's story (journal, calls, texts, subtitles, choices, rewards). `off`: each game keeps its own.                                                                                                                                                                                                      |
| `quest_freeze`              | `on`                            | Guest: your own story waits while you play in the host's, and you see the host's journal and texts. `off`: your own story runs beside it.                                                                                                                                                                         |
| `exception`                 | none                            | One more line of `exceptions.txt` (next to `tandem.dll`: which quest phases are the open world's, whose scenes and calls are private, a scripted moment found broken), as `KIND KEY VERDICT`; may repeat. Never needed. The older list keys (`quest_freeze_allow`, `private_actors`, `moment_watch`…) still read. |
| `quest_interact`            | `on`                            | Guest: your use of the host's objects while grouped is done by the host's game, so its quest moves; what only the host's V can do shows greyed. `off`: it stays in your own world.                                                                                                                                |
| `scene_privacy`             | `on`                            | Romance and private one-to-one scenes are yours alone; the others see you busy. `off`: every scene can be watched.                                                                                                                                                                                                |
| `scene_replay`              | `on`                            | `on`: the host's story scenes play for its guests (the actors' bodies, their voices in your language, Johnny). `noposes`: all but the bodies. `off`: guests only get the journal, calls, subtitles and choices.                                                                                                   |
| `scene_camera`              | `on`                            | With `scene_replay`. `off`: in the host's full cutscenes you keep your own eyes instead of the host's camera.                                                                                                                                                                                                     |
| `scene_rigs`                | `on`                            | With `scene_replay = on`. `on`: speaking actors' faces move (lipsync) and drones and robots in a scene are posed. `off`: they keep their own animation.                                                                                                                                                           |
| `scene_voice_gender`        | `on`                            | With `scene_replay`. The other V's lines play in the voice that V was created with. `swapped`: if they come out in the other voice. `off`: your game picks.                                                                                                                                                       |
| `spectate`                  | `on`                            | Guest: while the host's V is in a scripted moment beside you (a story scene, a quest ride, a set piece, cyberspace, a braindance), you watch it through the host's camera, your V safe and parked; "Stop watching" leaves. `off`: you keep playing your own V.                                                    |
| `scene_kbps`                | `80`                            | With `scene_replay`, host: what a scene (its actors' bodies, its camera) may send each guest, in kbit/s (8 to 2000).                                                                                                                                                                                              |
| `time_host`                 | `full`                          | Host's own Sandevistan: `full` slows the host's game as in single player; `bubble` slows only the NPCs around the host.                                                                                                                                                                                           |
| `enemy_scaling`             | `on`                            | Host: a hostile NPC is tougher for each extra player near it (health x1.6 for two players, x2.2 for three, x2.8 for four; guard, stagger and armour a little). XP and loot are not scaled. Every game plays by the host's.                                                                                        |
| `enemy_scaling_health`      | `0.6`                           | Host: the health `enemy_scaling` adds per extra player (0 to 2.5).                                                                                                                                                                                                                                                |
| `level_gap`                 | `8`                             | Host: enemies follow the players' mean level, never more than this many levels above the lowest player (a new V beside a veteran can fight them). `off`: the plain mean.                                                                                                                                          |
| `stealth_scaling`           | `on`                            | Host: enemies, cameras and turrets notice every V 20 % faster for each extra player in the session (x1.2 for two players, x1.4 for three, x1.6 for four). Every game plays by the host's.                                                                                                                         |
| `stealth_scaling_detection` | `0.2`                           | Host: how much faster per extra player (0 to 1; 0.2: x1.2 for two players).                                                                                                                                                                                                                                       |
| `enemy_damage`              | `1.0`                           | Host: with two players or more, each hit of an enemy on any V is multiplied by this (0.5 to 3; 1.0: as in solo).                                                                                                                                                                                                  |
| `friendly_fire`             | `on`                            | Host: the Vs' shots, blades and explosions hurt each other. Every game plays by the host's.                                                                                                                                                                                                                       |
| `leave`                     | `stay`                          | Guest, on leaving a session: `stay` goes on in place; `save` makes one quick save at once; `reload` loads that save (your world rebuilt from it).                                                                                                                                                                 |
| `checkpoint`                | `0`                             | Guest: every N minutes in a session, at a safe moment, leave, save your V and join again (0: off, untested in game). The pause menu's Exit always saves your V first.                                                                                                                                             |
| `vehicle_rewards`           | `credit`                        | Guest: a vehicle a host's quest gives while you took part is noted as earned; `keep` also unlocks it in your garage.                                                                                                                                                                                              |
| `lend`                      | `crew`                          | Who may drive your cars: `crew` any partner in the session; `owner` only a partner riding with you; `never` nobody but you. Your garage stays yours.                                                                                                                                                              |
| `trade`                     | `on`                            | `on`: trade items and eddies with the player beside you (their interaction prompt, out of combat, or their row in your phone). Hosting, your game then makes an autosave of its own, at most every 5 minutes, so a crash does not undo it. `off`: every request is refused.                                       |
| `native_prompts`            | `on`                            | The prompts on another player (Trade, Revive) and on a partner's vendor are the game's own interactions: shown when you look at the body, in reach, on the key you bound. `off`: tandem draws them itself (within 2 m, facing).                                                                                   |
| `owner_grab`                | `on`                            | A boss that grabs another player holds their body on your screen too: your game decides the grab, its boss plays its half against them, theirs plays their own. `off`: the grab plays on their game only (`bosses.md`, "A boss's grab").                                                                          |
| `race_car`                  | `own`                           | Joining a partner's street race: `own`, you line up in your own car (the one you summon); `copy`, in a copy of the starter's (also when you have no car).                                                                                                                                                         |
| `recorder`                  | `off`                           | `on`: record your play in `recordings/auto/` next to `tandem.ini`, for tandem's developers. Changes nothing in game.                                                                                                                                                                                              |
| `recorder_max_mb`           | `2048`                          | Megabytes of recordings kept; the oldest go first.                                                                                                                                                                                                                                                                |
| `recorder_segment_minutes`  | `10`                            | Minutes per recorded segment.                                                                                                                                                                                                                                                                                     |
| `recorder_pose`             | `off`                           | Also record body poses.                                                                                                                                                                                                                                                                                           |
| `recorder_full`             | `off`                           | `on`: when you play solo, also record the story (journal, subtitles, choices, calls), time effects, fast travels, loot and devices, as a session would send them. Changes nothing in game.                                                                                                                        |
| `observer`                  | `off`                           | `on`: each play session leaves a story trail, captures of the log when something goes wrong and a summary in `observer/` next to `tandem.ini`, for bug reports. Changes nothing in game.                                                                                                                          |
| `observer_drift_m`          | `5`                             | What is captured: a partner's body this many metres from where their game says.                                                                                                                                                                                                                                   |
| `observer_frame_ms`         | `50`                            | A frame longer than this.                                                                                                                                                                                                                                                                                         |
| `observer_captures`         | `30`                            | Captures a game run at most.                                                                                                                                                                                                                                                                                      |
| `observer_max_mb`           | `1024`                          | Megabytes kept in `observer/`; the oldest go first.                                                                                                                                                                                                                                                               |

Developer keys, not needed to play (they can crash the game or flood the
log): `puppet_female`, `puppet_male` (the records puppets are spawned
from), `probe`, `trace`, `mirror` (animation experiments), `scene_test`
(scenes started outside their quest, for tests), `log`
(`warn`, `info`, `debug`), `compat = off`
(start sessions whatever the startup check found).

## Troubleshooting

### Where the logs are

All under the game's folder:

| File                              | What it tells                                                   |
| --------------------------------- | --------------------------------------------------------------- |
| `red4ext/logs/tandem-<date>.log`  | tandem's own log: what it found at startup, the session, errors |
| `red4ext/logs/red4ext-<date>.log` | RED4ext's: whether `tandem.dll` was loaded, and why not         |
| `r6/logs/redscript_rCURRENT.log`  | redscript's: whether the scripts compiled                       |

The first lines of tandem's log say what it found:

```
tandem <version>+<commit> loaded (protocol 57)
game 3.0.88.65183 (built for patch 2.51, 3.0.88.65183)
RED4ext: 1.32.3
Codeware: 1.22.3.1604
TweakXL: 1.13.1.8134
ArchiveXL: not installed
```

and, once the main menu is up, `Phantom Liberty: enabled`.

### The status panel

The Co-op pages' status panel (pause menu and main menu) says what is
going on in words:

- the session: who is in, each player's ping, the join code, the
  campaign's state (open to friends, invite only, closed), the host's
  rules (as a guest);
- **differences** with the other games: another tandem build, another
  game version, tandem's files, other mods ("Judy has mods you don't…");
- **Runs without: …** a part of co-op your game cannot run the intended
  way (with "(your setting)" when a `tandem.ini` switch turned it off),
  **Hiccup, N time(s): …** one thing done a lesser way than intended, and
  **NAME's game runs without: …** the same for a partner's game.

Those lines are not errors in themselves: co-op goes on. A bug report
with them is welcome.

### There is no Co-op entry in the main menu

- **A popup at launch says "REDScript compilation has failed"**: the
  scripts did not compile, and the game then runs with _no_ script mod at
  all (not only tandem's). `r6/logs/redscript_rCURRENT.log` says where:

  ```
  [ERROR - Thu, 19 Nov 2026 12:14:43 +0100] [UNRESOLVED_REF] At …\red4ext\plugins\tandem\scripts\tandem\Coop.reds:71:13:
      let x = Missing.Thing();
              ^^^^^^^
  unresolved reference 'Missing'

  [ERROR - Thu, 19 Nov 2026 12:14:44 +0100] REDScript compilation has failed.
  This error has been caused by mods listed below:
  - tandem
  ```

  When the mod named is tandem: files of an older tandem release are left
  in `red4ext/plugins/tandem/scripts` (delete that folder and extract the
  release again). When another mod is named, that mod is the one to
  update or remove: tandem cannot load until every script mod compiles.

- **Windows says `MSVCP140.dll` or `VCRUNTIME140_1.dll` was not found, or
  the game closes at once**: install or update Microsoft's
  [Visual C++ Redistributable][vcredist], then start the game again.
- **No popup, and no `red4ext/logs/tandem-*.log` either**: RED4ext is not
  installed or not loading (on Linux: the launch option above is missing), or
  `tandem.dll` is not at `red4ext/plugins/tandem/tandem.dll` (the zip was
  extracted somewhere else, or into a folder of its own).
- **A window of tandem's says that Codeware or TweakXL is not installed or
  too old**: extract the whole tandem zip again, they are in it. Until then
  tandem stays out, and the game and your other mods run.
- **`tandem.dll` is gone**: [an antivirus may have taken
  it](#your-antivirus-took-a-file). The game runs without tandem until it is
  back.
- **No popup, tandem's log exists**: redscript is not installed
  (`engine/tools/scc.exe` is missing), or `red4ext/plugins/tandem/scripts`
  is empty.

### Your antivirus took a file

`tandem.dll` and `tandem-report.exe` are not signed, and `tandem.dll` hooks
the running game as every RED4ext mod does: an antivirus may take one away,
and Windows may warn about an "unknown publisher". tandem reads and writes
only the game's folder, its saves and, for a join code, the clipboard; it
talks only to the players you play or played with and to the relay in
`tandem.ini`.

1. Check that your zip came from
   <https://github.com/RPCU/tandem/releases>, and that its SHA-256 is the one
   in `SHA256SUMS` there (PowerShell: `Get-FileHash tandem-….zip`). If it is
   not, delete it.
2. If it is, restore the file in your antivirus's quarantine and allow that
   file alone; there is no need to turn the antivirus off.
3. If you would rather not, the game runs without tandem as it is;
   [uninstall](#uninstall) the rest when you like.

### The Co-op page says "Co-op is off"

The startup check found a problem and says which in a popup, for example:

- _This tandem is made for Cyberpunk 2077 patch 2.51; your game is version
  3.0.80.51928._ Update the game, or install the tandem release
  made for your patch. After a game update, wait for RED4ext, redscript,
  Codeware, TweakXL **and** tandem to be updated.
- _Codeware is too old: tandem needs 1.22.3.1604 or newer._ (The first
  builds of 1.22.3, of 19 and 20 December 2026, froze the game.) Extract the whole
  tandem zip again: it brings the right one.
- _TweakXL is not installed: tandem needs it, 1.13.1 or newer._ Extract the
  whole tandem zip again: it is in it.
- _This game does not have the Phantom Liberty expansion._ tandem needs
  it on every player's game; there is no setting to play without it.
- _Phantom Liberty is owned but not installed or not enabled in this
  game._ Install it from your store's library (Steam: the game's
  properties → DLC; GOG and Epic: the game's add-ons), start the game and
  check the main menu shows it.
- _Some of tandem's files are missing (r6/tweaks/tandem)._ Extract the whole zip
  again.
- _This game cannot run co-op without …: tandem does not match this game
  version_: a part co-op cannot do without does not work on this game.
  Update tandem, or the game, and send a bug report.

While it is off, tandem installs nothing in the game: playing solo is
unaffected.

### A guest cannot connect

- "their game did not answer": the code or address is wrong, the host has
  not loaded a save as host yet, the host's game is closed or not open to
  you, the host's firewall blocks the game (allow `Cyberpunk2077.exe` for
  UDP on private networks), or (without a relay) the router does not
  forward UDP 27450. Test on the same network first.
- "the session is full": a session holds four players.
- "No game has the code …", "no game answers this code": ask the host
  for the code their panel shows now.
- "their game is not open to you now (invite only, or full): ask them for
  a code": the host's campaign is invite only.
- "too many join attempts: try again in a minute": the relay limits wrong
  codes; wait.
- "Joining by code needs a relay": your `tandem.ini` has an empty
  `relay =`. Write the same `relay = …` as the host and restart the game.
- "no answer from the server that finds games": you are offline, the relay
  is down or your network blocks UDP; try again later, or play by address.

### Version mismatches between players

- **Different tandem releases**: the guest is refused and reads _Couldn't
  join NAME: your tandem and the host's are different releases: both
  players need the same one_; the host reads _NAME could not join: their
  tandem (…) and yours are different releases_. Install the same release on every game: 0.5.0
  does not play with 0.4.0.
- **One player has no Phantom Liberty**: they are refused. They read _Couldn't
  join NAME: your game has no Phantom Liberty: tandem needs the
  expansion on every player's game_ and the host _NAME could not join:
  their game has no Phantom Liberty_. (Normally it does not come to that:
  a game without it keeps co-op off from its own menu.)
- **The same release, something else differs**: the session goes on, and
  each player is told once what differs (the status panel keeps it): the tandem build, the game's version,
  tandem's scripts or tweaks (extract the whole release again, on both
  games), or the list of other mods.

### Other mods

tandem plays alongside other mods, and never refuses a session for them.
It sorts the mods of each game by what they add (only on your screen, new
items, vehicles, characters or looks, gameplay changes), tells you at the join
when they differ, and lists it, for example _Judy has mods you don't (3): 2 with new items (shown
as similar vanilla ones), 1 changing gameplay_. Only a number for each mod
and what it adds leave your PC; its name goes only to a partner who opens
**Co-op → More options → Partners' mods** in the pause menu, and only for the mods they
do not have.

- Mods that only change looks, sound or the interface are harmless.
- A weapon, piece of clothing, car or character from a mod the other
  game lacks shows there as a similar vanilla one (or not at all), and
  the player who sees it is told. An item from such a mod cannot be traded, dropped
  for or given to a player who lacks it: it stays with you.
- Mods that change gameplay (weapon stats, enemy health, AI, quickhacks,
  time) should be the same on every game, or each player sees a slightly
  different fight: the host's rules apply to the enemies you share. A mod
  that changes the weather is overruled by the host's weather; a mod's
  slow motion is shared as a time bubble.
- **Do not run another multiplayer mod** beside tandem. Mods that change
  quests, the save system, NPC spawning, traffic or crowds touch what
  tandem shares: when something looks out of step, try again without them
  before reporting a bug.
- Co-op → More options → Partners' mods lists every comparison and everything shown
  otherwise.

## Reporting a bug

Make a report right after the problem, on **each** player's game:

- in game or in the main menu: **Co-op** → **More options** → **Write a bug
  report**;
- or, when the game does not start: run
  `red4ext/plugins/tandem/tandem-report.exe` (on Linux, the co-op menu's
  entry is the easy way; the files it gathers are listed below if you want
  to collect them by hand).

Both write `red4ext/plugins/tandem/reports/tandem-report-<date>.zip` and
send nothing anywhere. Open an issue at
<https://github.com/RPCU/tandem/issues> with every player's zip, and say
what you did, what you expected, what happened, and roughly when (the logs
have times). For a problem that comes back, `observer = on` in
`tandem.ini` keeps more for the next report.

The zip holds exactly:

| File                              | What                                                                                                                                        |
| --------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------- |
| `versions.txt`                    | tandem's build; the versions of the game, RED4ext, Codeware, TweakXL, ArchiveXL; fingerprints of tandem's files; the startup check's result |
| `tandem.log`                      | the newest `red4ext/logs/tandem-*.log` (its last 2 MB)                                                                                      |
| `tandem.previous.log`             | the one before it (the run that crashed, when you restarted to make the report)                                                             |
| `red4ext.log`                     | the last 200 lines of the newest `red4ext/logs/red4ext-*.log`                                                                               |
| `redscript.log`                   | the last 200 lines of `r6/logs/redscript_rCURRENT.log`                                                                                      |
| `tandem.ini`                      | your settings, with `relay_token` and `join` removed                                                                                        |
| `last-session.txt`                | the last session in a few lines: role, how long, how many players, why it ended, ping, resyncs                                              |
| `stall.log`, `stall.previous.log` | after a freeze: how long each of the game's threads was silent and where it stood; of this run, and of the one before                       |

Before they go in, every file is cleaned: the game's folder becomes
`<game>`, the user name in a path becomes `<user>`, IPv4 addresses keep
only their first half (`203.0.x.x`), a host name you joined by address
becomes `<address>`, and a join code is cut or removed. What stays and you
may want to know about: the players' names, yours and your partners', the
relay's host name, and, in the two log tails of RED4ext and redscript, the
file names of your
other mods. The number of your other mods and a fingerprint of their names
are included; the list itself is not. Saves, screenshots, recordings and
the list of recent hosts are never included.
