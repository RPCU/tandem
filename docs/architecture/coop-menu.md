# Co-op menu and invites

## Inside the plugin

- **Where the menu's rules live** (2026-11-29): in core,
  `tandem/coop_menu.hpp` (`core/src/coop_menu.cpp`, doctests
  `tests/coop_menu_test.cpp`): where Back leads (`Up`),
  each page's fixed entries in order (`Entries`: co-op off, in a game, the
  Co-op page, the V to play) and the session's status line (`StatusLine`).
  `Coop.reds` reads the session and the saves, asks `TandemCoopRules`
  (`CoopNatives.reds`, `plugin/src/coop_natives.cpp`) and builds the list;
  the Join list's hosts and the settings rows stay its own.
- **Co-op menu** (`scripts/tandem/Coop.reds`, milestone 7): the session is
  chosen at runtime. The main menu gets a "Co-op" entry whose pages live in
  the menu's own list (wraps of `SingleplayerMenuGameController`'s
  `PopulateMenuItemList` / `HandleMenuItemActivate`): Continue co-op
  campaign and the V a host was last joined with ([Campaigns](#campaigns));
  Host a game → the
  vanilla Continue or Load game (the game's own load list,
  `SpawnEvent(n"OnLoadGame")`), or Start a new co-op
  game (New co-op game, below); Join a game → recent hosts (`recent.txt`
  next to the DLL, written when a host welcomes us, by address or by code)
  or "Enter a join code"
  (the game's message popup with Codeware's text field,
  `GenericMessageNotification.ShowInput`; an address typed there works
  too), then the V (a new one, or a save); Play solo
  drops the choice. **Join by address** (both menus' More options; for a LAN or a VPN such as Tailscale or NetBird, without the
  relay): the same popup asks for `host[:port]` (port: tandem.ini's,
  27450), with the last address as the empty answer; `TandemNative.AddressProblem`
  (`hosts::Check`: a host name of valid labels, a dotted IPv4 address; an
  IPv6 one, bracketed or not, refused in words since ENet speaks IPv4
  only) says why an answer is refused (`Address-*` texts, in a message popup); a good one is saved as `last_address` (`SetSetting`) and joined
  like `role = join` with `address`: the main menu's save page, the pause
  menu at once (`TandemSystem.CoopJoinDirect`). `coop address [TEXT]` is
  its answer without the popup, in both menus (scenario
  `join-address`). The first time a player
  hosts or joins (main menu Host a game / Join a game / Join by address,
  pause menu Host this game / Join a game / Join by address) while
  `name` is still `V`, the menu first asks for a pseudo in the same popup
  (title "Your co-op name", its rules; refused: asked again with the
  reason; cancel: `V` for now), saved with `SetSetting`, once a game run
  (`TandemNative.NameToAsk` / `NameAsked`; `presence.md`, Names). Picking the save calls `TandemNative.StartHost(port)` /
  `Join(address, port)`, which only choose; `TandemSystem` starts the
  session when the save loads. The pause menu gets "Co-op" too: Host this
  game / Join a game (start at once), Invite (this machine's addresses and
  port) / Leave session, and Done in co-op once our V's ledger has a story
  quest (`TandemCoopAction.DoneCoop`, the list in a message box:
  [`quest-carryover.md`](quest-carryover.md), tier 3). `TandemSystem.BeginSession` /
  `EndSession(worldStays)` are the start and stop: a runtime leave removes
  puppets step by step, deletes the proxies and gives the crowd back, the
  net thread stops (its rejoin loop with it), and the story side gets an
  end (`StoryInbound::Ended`) so a guest's own story comes back. The pause
  menu's own Exit (to the main menu, Close game) as a guest leaves and
  saves the V first, or asks when no save can be made
  ([`progression.md`](progression.md), Leaving). Both menus
  show a status panel (the host's join code under the title in large
  letters, `TandemCoopMenu.codeText`, to read out, then the state, and
  everyone with their ping; the port and how the connection goes on More
  options and in the log alone, `StatusLines`' `details`:
  `Endpoint::LinkStatsOf`, `TandemNative.SessionStatus` /
  `SessionPlayers`) and notices in game ("NAME joined", "left", "session
  ended"). Menus keep their own clock (a looping ink animation: our
  system's delayed tick does not run in the main menu nor while paused),
  which also takes `tools/game.sh cmd coop ...` commands: `coop status`,
  `coop host [PORT]`, `coop join ADDRESS[:PORT]`, `coop address
[ADDRESS[:PORT]]`, `coop leave` (in game,
  any time), `coop menu PAGE`, `coop pick TEXT` (drive an open menu),
  `coop menu shown` (what the open page draws, read back from its
  widgets: "shows page P as built: N rows", else each row that draws
  other than built; each status line drawn, "status: TEXT", else
  "status N draws …, built …": `TandemCoopMenu.LogShown`),
  `coop name [reset]`, `coop name answer TEXT`, `coop name cancel` (the name
  prompt; scenario `names-prompt`).
  `tandem.ini`'s role stays the default (and the harness's): it is chosen
  at load, a menu choice replaces it until the player exits to the main
  menu. The engine hooks are installed whatever the role (they pass
  through without a session) so a session can start at any time. Join
  codes: what is typed is a code when `TandemNative.IsJoinCode` says so and
  it has no dot or colon (`TandemCoop.Resolve`), joined with `JoinByCode`
  (which sets the choice, `SessionChoice::joinCode`); the host's panel
  and invite show `RelayCode()` and a relay problem from `RelayStatus()`.
  **Not yet verified in game** (scenario `coop` for the runtime switches;
  the menus by hand or with `coop menu` / `coop pick`).

### New co-op game

Two friends starting a campaign together, in the fewest steps, the game's
own screens doing the rest (`Coop.reds`, `Travel.reds`, 2026-11-21, **not
yet run in game**).

- **Host**: main menu Co-op → Host a game → **Start a new co-op game** (the name popup
  first, the first time) → the game's own New Game (`SpawnEvent(n"OnNewGame")`,
  as the menu's New game: Phantom Liberty's start choice, difficulty,
  lifepath, character creation; engine facts §13.130), the session chosen
  before it (`StartHost`). It starts as the new V's world loads, as a load
  does (`TandemSystem.OnPlayerAttach`). Through a relay the host's game
  says nothing at the start; as soon as the relay registers the code, the
  HUD's message shows it, 12 s, "Co-op join code: K7Q-2M9" (`Session-Code`,
  `TandemSystem.ShowCode`), again when it changes (New join code); without
  a code, the relay's problem once ("No join code yet: …", `Session-NoCode`).
  It stays on the pause menu's status panel and in Invite, which with a
  code says the code alone ("friends enter it in Co-op, Join a game"; the
  addresses only without a relay). No relay set: the old notice with this
  machine's addresses.
- **Guest**: Co-op → **Join a game** → the code's popup at once when there
  is no recent host to pick (else the recent hosts' page, then Enter a join
  code) → the V page: **Your V from last time** first when this host is
  known (Campaigns, below), then **Create a new V** (the game's own New
  Game, as the host's), Continue or Load game (another V). Picking one
  chooses the join
  (`JoinByCode` / `Join`) and its **arrival** (`TandemNative.ChooseArrival`,
  `SessionChoice::arrive`, kept by the plugin across the New Game flow and
  the load like the choice itself, taken once at the welcome:
  `TakeArrival`). Every join the co-op menu makes arrives, in game too
  (`TandemSystem.CoopJoin`: the pause menu, `coop join`); tandem.ini's
  `role = join` and a checkpoint's rejoin do not.
- **The arrival** (`TandemTravel.ArriveBeside`, travel.md): at the welcome
  the joined notice waits; once our V is free to go (not in a scene of tier
  3 and up, a vehicle, or down; 90 s at most, then the notice and the
  regroup's usual ways), it goes 2 m behind the host **behind the fast
  travel's loading screen** whatever the distance, no prompt, no fast
  travel point needed; within 60 m it stays. Then one notice, "Joined
  NAME's session".
- **Its own intro first** (the user, 2026-12-31; not run in game): "Create a
  new V" leaves the join chosen but not begun
  (`TandemIntro`, `JoinCode.reds`): the V plays alone until the fact
  `q000_done` (the lifepaths' end, before The Rescue), is saved once free
  (`TandemNewVSave`, half an hour's patience), then joins as from in game.
  A save loaded in the middle of the intro for a join waits the same way; one
  past `q001_done` or `q101_done` never. What follows was
  the way before, joined in the middle of the intro; no menu leads there now,
  and `coop-new-guest` still expects it.
- **A fresh guest's prologue** (the guest's own story, `story.md`): a join
  the menu chose holds the guest's own quests **from the load**
  (`TandemStorySystem.HoldEarly`: the quest freeze and the save lock), a
  save's quest not running on while it connects; a session that ends
  before the welcome gives them back (`ReleaseEarly`). **A new V** (its
  playthrough under a minute at the load, `NewV`) is not frozen from the
  load: its lifepath's opening starts only after it (q000's lifepath switch,
  then `q000_nomad`, `_kid` or `_corpo`), and frozen there the switch's loop
  waits for ever on its 200 ms pause node, the opening never begins: a black
  screen at tier 5 (coop-new-guest, all lifepaths, 2026-12-22). Frozen at
  its first tier change it would stop half way (tier 3 until a choice). So
  (`WatchOpening`, `OpeningTick`; its rules core's, `story::OpeningHolds`
  and `story::OpeningStep`, with their doctests):
  - the opening runs untouched, saving locked from the load; the session's
    story events wait in the plugin's queue (the host's journal, facts,
    restrictions are not laid over it) and the arrival waits, its 90 s not
    counted (`OpeningHolds`); the player is told once ("Your V's opening
    plays first", `Session-OpeningFirst`);
  - it lets our V go when our V is free (scene tier 1 or 2, no workspot, no
    car, the screen back) for 2 s after it held our V: our own quests
    frozen, then the session's story joined (`GuestJoin`) and the arrival,
    in that order;
  - no sign of it in 30 s (our V never held): frozen all the same; past
    10 min with our V still held: the arrival given up (`GiveUpArrival`),
    the player told (`Session-OpeningGoesOn`: the marker and Join), the
    opening plays on and the story is joined once it lets our V go; our
    join over first: nothing held, saving unlocked;
  - left later: the prologue resumes from where it was frozen (its next
    objective), our V where the session left it; no save of it existed;
  - each opening's first free walk (nomad: the garage's talk; street kid:
    the bar's; corpo: the office's) is a few minutes with each choice's
    first option, not yet measured.
    What is known and what is not (engine facts §13.130):
  - the arrival takes every gameplay restriction off our V, as vanilla's
    fast travel does (no weapons, no sprint, forced walk of the opening are
    the frozen prologue's, never lifted otherwise while frozen); the host's
    own moments put theirs on again (`Restrictions.reds`). The opening's
    scene plays on under the freeze and put NoCombat and tier 2 back
    (2026-12-31): once arrived, `FreeFromOurStory` (`FreeFromOpening`, a new V alone, before) lifts both again (its tier
    1 through the state machine's `SceneTier` parameter: not yet run), and `KeepFreed` lifts what comes back
    (NoCombat all session long);
  - the new V has what its lifepath gave it by then (maybe no weapon, no
    money, no cyberdeck); the prologue's later gifts wait in its own story;
  - the new V's world is in the Watson lockdown (§13.112): the arrival
    crosses it as a ride in the host's car does (the gates' notices still
    say so);
  - arriving inside a host's quest interior relies on the prefab mirror
    (`story.md`) loading it first; a Phantom Liberty start (`ep1_standalone`,
    Songbird's holocall) is not tried.
    To see in game: scenarios `coop-new-host`, `coop-new-guest` (unattended:
    each New Game page taken with the game's defaults by its own controller,
    `coop newv next`, `NewGameTest.reds`, research §13.446: the base game,
    normal, Nomad, male, the preset, the lifepath's attributes; they spend
    the game), `coop-arrive`, `coop-arrive-load`, `coop-code`
    (through the harness's own relay: testing.md, `relay_here`).
- **Level gap**: a level-1 guest beside a veteran host: progression.md,
  "Levels" (`level_gap`).

### Campaigns

Drop-in, drop-out (2026-11-28, **not yet run in game**): the story lives in
the host's save (the user's decision of 2026-11-28: the host's world, tier
1 for the guest, `quest-carryover.md`), so hosting is a property of a
playthrough, not a mode. `Campaigns.reds` (`OpenCampaign`, `MarkCampaign`),
`Coop.reds`, `CampaignNatives.reds` / `plugin/src/campaign_natives.cpp`,
the book and its flow in `core/include/tandem/campaigns.hpp` (tested,
`tests/campaigns_test.cpp`): `campaigns::Tracker` holds the menu's saves,
the save loading, the world, the hosts joined and the kept page, the time
passed in; the plugin's natives only read and write the file, lock, log and
convert.

- **A co-op campaign** is a world the co-op menu hosted: Start a new co-op
  game, Host a game's Continue or Load game and Continue co-op campaign (a menu choice to
  host, `SessionStatus.fromMenu`, as the world loads), the pause menu's
  Host this game (`TandemCampaigns.MarkCampaign`). It is a field of
  `TandemSystem`'s saved with the world (`persistent let m_campaign`), so
  every later save of it says so. tandem.ini's `role = host` and the
  harness's `coop host` mark nothing.
- **It opens as it loads**, whatever way it is loaded (the game's own
  Continue or Load game, F9, a death's reload), when nothing else is
  chosen, by the host's rule `campaign` (a row of the settings page,
  the host's only: no row on a guest in a session, `TandemSettings.HostOnly`;
  not one of `Rules`): `open` (the default) hosts at once, with the relay's
  kept code (`KeepsCode`: the same code every session, so friends drop in
  with the one they have; a token's, else, on an open relay, its host
  key's: relay.md, "Kept codes"); `invite` hosts
  with a new code each session; `closed` plays alone ("Co-op campaign,
  closed: …", `Session-CampaignClosed`) until Host this game. Opened: "Co-op
  campaign open: friends can drop in" (`Session-CampaignOpen`), then the
  code's notice. Nothing else changes for a host alone. The pause menu's
  status panel opens with the campaign's line ("Co-op campaign: open to
  friends" / "invite only, a new join code each session" / "closed. Host
  this game opens it to friends", `TandemCoop.CampaignLine`), then the
  code and who is in. `code = keep|new` counts only under `closed`.
- **Continue co-op campaign** (the main menu's Co-op page, first, when one
  is known; its status line "Co-op campaign: level 12, Japantown"): the
  newest save of a co-op campaign, hosted as it loads (`StartHost`, then
  the game's own load of that save: `LoadSaveInGame`, `LoadModdedSave` for
  one made with mods), whatever the rule says.
- **The guest's V for each host**: the playthrough it was last welcomed by
  that host with (the net thread, at the host's `PlayerJoined`:
  `campaign::JoinedWith`). A host is known by `address:port` joined by
  address, by its name joined by a code (`name:NAME`, since a code changes
  between sessions: `campaigns::HostOfName`), by its ID once it said it
  (`id:HEX`); the entry kept and the key: `hosts::WelcomedBy`, a recent
  host's key `hosts::KeyOf`, a typed target's `hosts::KeyOfTarget`
  (`TandemNative.HostKeyOf`; tested in `tests/hosts_test.cpp`). The V page then offers **Your
  V from last time (level N, PLACE)** first (`LastV`), its newest save, one
  pick (the join chosen, the arrival, that save loaded); the status line
  says "Your V to join NAME: the one from last time, a new one, or another
  save". The other rows stay for another V.
- **The join code copied** (2026-12-24, not yet run in game). The
  clipboard serves join codes alone (`plugin/src/clipboard.cpp`,
  on a thread of its own: another program's window may be waited for;
  `TandemNative.CopyCode`, `CodeCopied`, `CopiedCode`): nothing else of it reaches the
  scripts, the log or the network. Hosting just chosen in a menu
  (`TandemSystem.m_copyCode`: Host a game, Host this game; never a co-op
  campaign that opens on its own), the code is copied as it comes and the
  notice says so (`Session-CodeCopied`, else `Session-Code`); the pause
  menu's Copy the join code (`Menu-CopyCode`, Invite while there is no
  code) copies it again, said in the panel (`Invite-Copied`). The Join
  list's first row is the code a friend sent when the clipboard holds one,
  "Join with K7Q-2M9 (copied)" (`TandemCoopAction.JoinCopied`), looked for
  as the page is built and at each menu tick (`Offered`), so never while
  another page is open, and read again only when the clipboard changed:
  only when it holds a code and nothing else (`net::CopiedJoinCode`), and
  not our own; offered, never joined on its own. No clipboard (Proton,
  another program holding it): no such row, the plain notice, and Copy the
  join code shows the code in a popup. Everyone who sees the screen reads
  the code: the panel says where to change it (`Status-CodeSeen`), on the
  pages that show the code alone (`ShowsCode`).
- **Join codes in the log**: a player sends their log with a bug report, so
  each line keeps only a code's first two characters ("K7…",
  `net::HideJoinCodes`, applied to every line in `plugin/src/log.hpp`). A
  script line writes a code as `TandemCoop.InLog` gives it (its dash in
  place: that is how it is found), and what was typed that is no code not at
  all. With `test = on` codes stay whole: scenarios join by them.
- **The Join list's rows**: a host's name and state, its address only when
  it has no name; the latest six (`coopmenu::kRecentShown`), so that the
  copied code, Enter a join code and Back stay on the screen; one that is
  away is greyed, and can still be picked.
- **Recent hosts joined by code**: `recent.txt` keeps them too
  (`code:K7Q2M9 NAME`, `hosts::RememberCode`, one entry per name; tested in
  `tests/hosts_test.cpp`), shown "NAME (join code)"; picking one asks for
  today's code ("NAME's join code: their game shows it on the pause menu,
  under Co-op"), the last one as the empty answer (it is still good when
  the host's relay keeps codes).
- **One-click rejoin, the online badge** (relay.md, "Host IDs";
  2026-11-28, not yet run in game): a host hosting on a relay tells each
  guest its host ID at the welcome (`proto::HostCard`); the guest keeps it
  on that host's recent entry (`hosts::NoteHostId`, found by address only
  when joined by address, `hosts::CardTarget`; `id:HEX` in
  `recent.txt`) and notes its V for it (`id:HEX` in `campaigns.txt`). As
  the Join list opens, the plugin asks the relay about each recent host
  with an ID (`TandemNative.QueryPresence`, on its own thread), and the
  list, the game's own rows, is built again as the answers come
  (`TandemCoopMenu.Offered`): "NAME (online: join)", "NAME (online, not
  open to you)" (invite only, or full), "NAME (offline)"; a host with no
  ID yet (no relay, an older host) keeps its plain row. A joinable host
  joins in one pick with no code (`JoinByHost`; the pause menu at once,
  `TandemSystem.CoopJoinHost`; the main menu then the V page, its V from
  last time first); the others go the code's way, and the first join of a
  host is always by code or address. A join by ID that may not says so
  ("their game is not open to you now (invite only, or full): ask them for
  a code", `Reason-HostNotOpen`; "they are not online now",
  `Reason-HostOffline`) and gives up at once. A recent host by address
  alone (no ID, no code) is probed as the list opens, on the same thread
  after the relay answered (one round trip before probes of 1.5 s each)
  (`net::Session::Probe`: an ENet connect, closed before any Hello, 1.5 s;
  `TandemNative.AddressReachable`): "NAME (online)" when it
  answers, "NAME (offline)" when not (`coopmenu::RecentRow`); an
  unanswered one loads no save and joins nothing ("NAME's game does not
  answer at ADDRESS…", `Popup-HostUnreachable`), tried again when the list
  opens again (not run in game). An address typed in the main menu's Join
  by address is probed as it is typed (`TandemNative.ProbeAddress`, its own
  thread, `Runtime::ProbeAddress`) while a save is picked; picking one
  loads it only once the probe answered: "No game answers at ADDRESS…"
  (`Popup-AddressUnreachable`, probed again) or "Still waiting for an
  answer…" (`Popup-AddressChecking`) instead; a recent host picked by its
  address gets the same check, and is probed at once if no answer is known
  (one with an ID the relay did not vouch for is never in the list's
  probes; one by address alone may wait there behind older hosts): picked
  as the list opened, its V from last time was refused (coop-remembered-v,
  2026-12-22). The
  pause menu's joins load nothing before the host answers. Scenario `coop-host-id` (the harness's
  own relay, `relay_here`; the mock player's `--host-key`,
  `--host-invite`).
- **How the menu knows a save's playthrough**: the game names one only in
  its saves' list (`SaveMetadataInfo.playthroughID`). The main menu reads
  that list as it opens (its `OnSavesForLoadReady`: a screenshot request
  per save, the newest 40, brings each one's metadata to
  `OnSaveMetadataReady`, as the game's own load list does: `SaveSeen`,
  `SaveInvalid`). It starts (`SavesReset`) before the game's own handler,
  and asks for the newest (0) too: the game asks for it only for
  Continue's tooltip, and that answer can come at once; reset after it,
  save 0 was lost and Continue co-op campaign loaded the second newest
  (2026-12-07). The read always ends in one line, whether it learnt
  anything or not (`campaigns::Tracker::ReadEnded`, `Describe`):
  "campaign: learnt from the saves: …" once every save asked for answered
  (a world the menu loaded is already known, so a read may learn nothing:
  coop-continue-campaign waited forever for a line only a change said,
  2026-12-07); "gave up reading the saves after 20 s" with the saves that
  never answered (the menu's tick, `SavesCheck`; fallback `saves unread`);
  "cut short by the menu" when the menu reads its list again or closes
  (`SavesStop`). A
  world is known by the save the menu loaded it from (Continue: the
  newest; Continue co-op campaign, Your V from last time: theirs;
  `Loading`), checked against its playthrough time at the load (within 30
  s); otherwise by its playthrough time (`GameInstance.GetPlaythroughTime`)
  at the load and at each save written (`OnSavingComplete`), kept pending
  in the book and matched with a save's time (within 5 s, one playthrough
  alone, after a world's first minute) the next time the main menu reads
  the list. A new game is so learnt from its first save. A page built
  before the metadata came is built again when it does (`Offered`, the
  menu's tick). The game closes its main menu and opens a new one a few
  seconds after it first shows (seen 2026-11-28; likely its engagement screen event,
  `OnHandleEngagementScreen`; its second saves list; on 2.51 its title
  screen between the two, until a key: 45 s in coop-lobby, 2026-12-20):
  the co-op page open then is kept for the new menu (`KeepPage`,
  `TakePage`, 5 min, none after a load); a Continue taken in that moment loads nothing (the game's).
  Verified in game (2026-11-28): a save's metadata time is the world's
  `GetPlaythroughTime`. **Not verified**: that the screenshot request
  brings the metadata for every save (one save on the test instance), and
  that `OnSavingComplete` comes for autosaves. `coop campaign` (both menus)
  logs the book. The book: `campaigns.txt` next to tandem.ini (16
  campaigns, 16 hosts, 32 pending at most).
- **A code asked before anything loads** (2026-12-24, not yet run in
  game): a code typed, copied or picked in Public sessions is asked of the
  relays at once (`TandemCoopMenu.Ask`, `TandemNative.CheckCode`,
  `net::CheckCode`: a `ResolveCode` on the plugin's own thread, 2.5 s at
  most; it joins nothing, and an unknown code counts as one failed lookup,
  as a join with it did). The V page says "Looking for the game with code
  …", then "Found their game: pick your V to join it"
  (`Status-FindingGame`, `Status-GameFound`), and what the V keeps
  (`Status-WhatYouKeep`); a V picked before the answer loads nothing yet.
  No game has it: back on the Join list, the code's popup opens again and
  says so (`Popup-NoGameHasCode`). The pause menu joins, and leaves its own
  session, only once a game has the code; closed before that word came,
  `TandemSystem`'s tick goes on with the join (`JoinCode.reds`) and says when
  no game has the code (`Session-NoGameHasCode`). No answer in 4 s, or a relay that
  takes no more questions: the join goes on as before and says its own
  problem (core's `coopmenu::JoinStep`). Not known before the load: a full
  session, another version.
- **Joining, in words** (`TandemSystem.WatchJoin`; its rules core's,
  `sessionrules::WatchJoin`, `JoinRefused`, `CodeNotice`, `JoinNews` in
  `tandem/session_rules.hpp`, glue in `tests/scripts/SessionJoin.reds`): a join the co-op menu
  chose (`Arriving`), until its welcome: each problem once ("Can't reach
  NAME yet (could not reach the host): retrying", `Session-JoinRetrying`);
  a refusal no retry changes (another version, the session full, no
  Phantom Liberty, a code no session has, the plugin's own stop) gives up
  at once, anything else after 60 s of the world's time: "Couldn't join X:
  REASON. You play on in your own world: pause menu, Co-op, to try again"
  (`Session-JoinGaveUp`, `Reason-NoAnswer`), out of the session. Before
  any load, the main menu refuses a code without a relay in a popup
  (`Popup-NeedsRelay`) and a typed text that is neither code nor address
  (`Popup-NotATarget`). A host that could not open its port says so
  (`Session-HostFailed`). A mod mismatch never refuses a join: it is said
  at the join and on the panel ([Mods](#mods)).
- **Leaving**: the guest's save offer, worded plainly (progression.md,
  Leaving).
- Scenarios (unattended, each one line of verdict): `coop-continue-campaign`
  (marked, learnt by the main menu, Continue co-op campaign hosts, the mock
  player drops in), `coop-campaign-open` (the game's own Continue of a
  campaign hosts alone, a join a while later; `closed` plays alone),
  `coop-remembered-v` (a join notes our V; the next V page offers it first;
  the save offer on leaving), `coop-join-errors` (no host at an address,
  a code without a relay, through the harness's relay a code nobody has);
  `coop-new-host` and `coop-new-guest` (the pages by `coop newv next`) check
  the campaign mark and the V noted. `coop campaign next` loads the next
  world as one whose save says co-op campaign, `coop campaign
mark|unmark` (in game), `coop continue` (main menu: the game's own
  Continue): no save is written. A version mismatch and a full session
  have no scenario: the mock player cannot speak another protocol version
  nor fill a session alone.

### Settings

- **The pages' entries** (`TandemCoopMenu.Build`): main menu Co-op →
  Continue co-op campaign (when one is known, Campaigns), Host a game
  (Continue, Load game, Start a new co-op game, Back), Join a game, Play
  solo (once one is chosen), Co-op settings, More options, Back; the join's V
  page: Your V from last time (a known host), Create a new V, Continue,
  Load game, Back; pause menu Co-op → Host this game, Join a game, or in a
  session Invite (host); Co-op settings, More options, Leave session (in
  one), Back. **More options** (page `more`, `TandemCoopAction.MorePage`;
  2026-12-24, not yet run in game) holds what is rarely needed: out of a
  session Join by address, Public sessions, the Public session switch, Set
  aside earlier co-op gains (pause menu, while a record waits for another
  V: `progression.md`, "Open, with what was taken", 1); in one New join
  code and the switch (host), Partners' mods; Done in co-op; Write a bug
  report. A page is at most 7 entries (Co-op) or 8 (the Co-op page had 11, all
  alike): core's `Entries`, a
  doctest over every state. No entry reads as one of the game's own or another mod's
  ("Settings", "Mods", "Mod Settings": `Menu-Settings` is "Co-op settings", not the game's `UI-Labels-Settings`,
  `Menu-Mods` "Partners' mods"). On every page but the root the list holds
  our items alone (`TandemCoopMenu.Tidy`, at each page and clock tick):
  the Mod Settings mod appends its entry wherever the game's Mods entry is
  missing, and `ShowActionsList` its Close game.
- **The pages** (`scripts/tandem/Settings.reds`, both menus' Co-op page →
  Co-op settings): two short pages, no groups (the user, 2026-11-28 and
  2026-12-23: few settings, mostly about what more
  players change; most players never open it, the defaults are meant to be right).
  At most 6 rows each (`MAX_ROWS`), so Back is on the screen without
  scrolling: with 10 rows and Back it was not (`settings-host`,
  2026-12-21). A short label, "Name: V" (a typed value past 18 characters
  is cut, the description shows it whole):
  - **the settings page**, the host's to decide, on a host's page and out
    of a session (they apply to the sessions this player hosts):
    **Enemy health** (`enemy_scaling_health` as a multiplier for two
    players, x1.0 to x2.5 a tenth at a time; x1.0 is `enemy_scaling` off),
    **Enemy damage** (`enemy_damage`, x0.5 to x3.0, x1.0 by default;
    `combat.md`, "Enemy damage"), **Detection** (`stealth_scaling_detection`
    the same way, x1.0 to x2.0; x1.0 is `stealth_scaling` off), **Level gap** (`level_gap`, a number of
    levels); **Friendly fire**; **Friends may join** (`campaign`, Campaigns
    above); then Name and screen (`TandemCoopAction.ScreenPage`);
  - **Name and screen** (page `screen`), each player's own: `name`,
    `notices`, `markers`, `nameplates`, `party_hud`.

  Multipliers, not a difficulty of ours (the user, 2026-12-24: the game has
  one already): the page's first line says what they multiply, "With more
  players, these multiply your game's difficulty (Hard)" (`Settings-OnTopOf`,
  the game's own word, `TandemSettings.GameDifficulty`; not named in the main
  menu). The description says each for two and three players
  (`Settings-Now`). The numbers and steps are core's (`scaling::Times`,
  `HealthPercent`, `StepOf`; `tests/scaling_test.cpp`): a value of
  tandem.ini's between two steps, or above the last, shows as it is and
  stays until it is stepped. A click steps up and goes round; left and right
  step down and up and stop at the ends (`TandemCoopMenu.StepOf`, `TakeStep`;
  the arrows and a pad's cross, `navigate_left` and `navigate_right`, and the
  keys of the game's own settings, `option_switch_prev_settings` and
  `option_switch_next_settings`: A and D, a pad's triggers). After a
  step the cursor is snapped back to its row (`TandemCursor`, `Settle`: the
  arrow's own navigation moves it). The row is the one lit as the key goes down
  (`Press`): held, an arrow repeats and walks the cursor off the list. **Seen
  in game** (settings-page, 2026-12-24): the arrows, D and A step once each,
  the cursor back on its row; **not seen**: a held arrow's one step, any pad. **A guest in a session has none of the
  host's rows**: its settings page is its own rows, and its status lines say
  the host's in one line, "Host's rules: enemy health x1.6, enemy damage
  x1.0, detection x1.2, level gap 8, friendly fire on" (`Status-HostRules`, `Rule-*`,
  `TandemSettings.HostRulesLine`, from the `Rules` the host sent), on the
  Co-op page and the settings
  page alike. Not on a page, with their default for everyone: revive (10 s, `revive.md`), loot (each their
  own), who moves the story (the host), time skips (each is asked).

  Every other key is `tandem.ini`'s alone, at its default (`IniKeys`:
  `enemy_scaling` and `stealth_scaling`, the switches of Enemy health and
  Detection, `link`, `pings`, `recorder`, `relay`, `code`, `direct`, `story`,
  `quest_freeze`, `scene_privacy`, `time_host`, `race_car`, `lobby` (the
  Co-op page's Public session switch, [Public sessions](#public-sessions)); what each does:
  `plugin/src/config.hpp`); `coop settings` logs them and `coop set`
  still changes them (the scenarios). Back and Esc go up to the Co-op
  page; a change keeps the cursor on its row. Beside the list, under the
  status lines and apart from them (a rule, then the row's name, what it
  does in the game's settings info grey, when a change takes effect in
  yellow, as the game's settings say "requires a restart"): the
  description of the row under the cursor (hovered, else selected;
  `Settings-About-*`, `TandemSettings.About`: first what its value is now,
  `Settings-Now` or `ChoiceAbouts`, then what the row is), and in yellow what is
  recommended ("Recommended", or "Recommended: x1.6"; `Note`). The status
  line says who the page is for (`Settings-ForEveryone`, `Settings-ForYou`).
  Its arrays (`Keys`, `Labels`, `Abouts`, `Kinds`, `Whens`, `Recommended`)
  have one entry per row in the pages' order. `tools/menu-check.py` (`task menu:check`, run by
  `scripts:check` and CI) checks them aligned, two short pages (at most 6
  rows each, no groups), `HostRules` the rules `Rules` carries, each a row
  or an `IniKeys` key, no `IniKeys` key a row, each key (rows and `IniKeys`) taken
  by `ApplySetting` and `settings::IsEditable`, every label, description
  and choice text in English and French, no two entries reading the same,
  nothing registered with Mod Settings, and no value read straight from
  an array a call returned (`Labels()[i]` gave an empty String in game:
  every row read ": V", 2026-11-20). Picking an on/off or a choice moves
  to the next value; the name opens the message popup with Codeware's
  text field. Each change goes through `TandemNative.SetSetting(key,
value)`: the plugin checks it with tandem.ini's own parser
  (`ApplySetting`, `plugin/src/config.cpp`), saves that one line
  (`tandem::settings::SetKey`, `core/`, tested: the other keys, the
  comments and the line endings stay; a key only in a comment is
  appended, not uncommented; a value with a line break, `;` or `#` is
  refused) through a file written aside, and applies it.
  `TandemNative.Setting(key)` reads one back.

- **The host's rules come from the host**: the host's game sends them as
  `Rules` (flags, `enemyHealth`, `levelGap`, `detection`, `enemyDamage`: `RulesOf`, `TandemFight.ConfiguredRules`
  / `SendRules`, checked every 2 s, `Outcomes.reds`) when its tandem.ini's
  change; every game plays by the last `Rules` it heard (`Combat::Rules`),
  kept by the host for late joiners and in the world digest
  (`consistency.md`). A guest's own `friendly_fire`, `enemy_scaling`,
  `level_gap` and `stealth_scaling` count for nothing in a session (`TandemSettings.Set` refuses
  them there too, "the host's rule while we are its guest"); they are
  what it plays by when it hosts.
- **When it applies**: at once for every row but the name (the scripts
  read them as they need them; the nameplates and the party list every
  frame; a host's rule goes out in `Rules` within 2 s, and the host's
  endpoint takes the level gap as it sends it, the session's level
  following); `name` is what a running session was set up with, so a
  change during one waits for its end (the description says so,
  `Settings-NextSession`).
- **What they do**: `friendly_fire` (on by default;
  `combat.md`): the Vs' hits hurt each other. `enemy_scaling` (on by
  default; `npcs.md`, "Enemy scaling"): hostile NPCs tougher for each
  extra player near them, by `enemy_scaling_health` (the Enemy health
  row). `level_gap` (8 by default, cycles 5, 8, 12, off; `progression.md`, "Levels"). `stealth_scaling` (on by
  default; `stealth.md`, "Stealth scaling"): the NPCs notice every V 20 %
  faster for each extra player in the session. `notices = important` hides
  news (rides, calls, pauses, players elsewhere, loot), `minimal` keeps
  only what asks for an answer or went wrong (`TandemText.Importance`);
  every notice is logged either way. `markers = off` takes the other
  players' markers off (HUD, minimap, map); `nameplates` cycles near (to
  12 m), always (any distance, smaller and fainter) and off (no name over
  them, the marker's label neither); `party_hud = off` hides the party
  list (`presence.md`, Layout); a tandem.ini of before with `on` reads as
  near. The name's popup says its rules ("1 to 16 characters…",
  `Name-Ask`) and a refusal why (`Name-Invalid`); `tandem.ini`'s parser
  checks it (`names::Clean`) and saves it trimmed.
- **Only these keys** (`settings::IsEditable`: the rows, the `IniKeys`
  and `relay_token` for `coop set`, and two saved for the menu:
  `code_salt`, `last_address`): never `role`, `address`, `port` or
  `join`, which the co-op menu chooses, nor the test harness's keys;
  `TANDEM_PORT` and `TANDEM_CONFIG` keep working (the page writes the
  file the game read, `Config::file`). The harness's `tools/game.sh role`
  files swap around it: a setting changed while a test `tandem.ini` is in
  place lands in that one. Tests: `coop settings` logs them all, `coop
set KEY VALUE` changes one (scenario `settings`); scenario
  `settings-page`, unattended, both roles in one run (`ensure host`, then
  `ensure join friendly_fire=off`), each page read back from the screen
  (`coop menu shown`): the host's rows and a rule reaching the mock guest,
  then the guest's rows, its "Host's rules" line, and the host's friendly
  fire hurting our V over our own `off` (`health low` below `health`);
  shots `settings-host`, `settings-health`, `settings-changed`,
  `settings-screen`, `settings-guest`, one PASS or FAILED line (its two
  pages and multipliers, 2026-12-24: not yet run in game).
- The pause menu's page seen in game 2026-11-23 (English, then in
  groups; its one-page form of 2026-11-28 not yet). Esc in the pause menu is the menu
  scenario's, not the controller's input: `MenuScenario_PauseMenu.OnBack`
  closes the whole menu from `pause_menu`, whatever the page, so it asks
  the pause menu first (`OnTandemBack`, `TandemBackAnswer`): one of our
  pages goes up a page, a popup's Esc is swallowed, the root page closes
  as the game's (the scenario's Esc step: not yet run in game). French
  lengths not seen. Not done: the Mod Settings mod's page (it keeps
  its own saved values, which would compete with tandem.ini's: one source of
  truth was kept). **Mod Settings: not used, by decision 2026-11-19**
  (the user: no duplicated settings menu), even when it is installed: this
  page is the only one ([`mod-compat.md`](mod-compat.md)).

### Public sessions

The lobby list (2026-12-20, decided by the user; the relay's side and its
limits: [relay](relay.md#the-lobby-list); **not yet run in game**,
scenario `coop-lobby`).

- **Public session: on/off** (`TandemCoopAction.Public`): in More options
  out of a session, both menus, and on a host's in one, never a
  guest's. It toggles `lobby = private|public` in tandem.ini (an
  `IniKeys` key, saved with `SetSetting`; off by default). While on and
  hosting on a relay, the net thread tells the relay our listing
  (`Endpoint::SetRelayListing`: our `name` cut at 24 bytes, players and 4,
  protocol, game patch, release, Phantom Liberty; `lobby::ListingOf`),
  again as players come and go; off, it takes it off. The Co-op page's
  status lines say "Listed in Public sessions" (or asking, or refused:
  the relay refused the name), `TandemLobby.Listed`.
- **Public sessions** (`TandemCoopAction.LobbyPage`, page `Lobby`; Up:
  More options), out of a session in both menus (the name asked first,
  as Join a game does): opening it walks the list on a thread of the
  plugin's (`TandemLobby.Refresh`, `LobbyNatives.reds`,
  `plugin/src/lobby_natives.cpp`: `net::ListSessions` over every relay of
  `relay =`, 5 s at most), the page rebuilt when it ends; Refresh walks it
  again (3 s apart at least, `lobby::RefreshNow`). Each session is a row
  "NAME: 2/4 players, REGION"; core judges it (`lobby::FitOf`: our
  protocol, our game patch, Phantom Liberty, a place free) and orders the
  rows (`lobby::Arrange`: our own session out, the joinable first, fuller
  first, then by name; 40 at most; doctests `tests/lobby_test.cpp`). The page
  shows six at a time (eleven rows go past the screen's foot, Back with
  them): **More sessions (1-6 of 14)** (`TandemCoopAction.LobbyMore`) turns
  to the next six, the last ones' back to the first. One
  that cannot be joined is greyed, its reason in its row ("full",
  "another tandem version, 0.3.0", "another game version, 2.31", "no
  Phantom Liberty"), and picking it says so in a popup. A joinable one is
  joined by its join code, the usual way: the main menu goes to the V to
  play (as a code typed), the pause menu joins at once. The status line
  says asking, the count, none, no relay (`relay =` empty) or that no
  relay answered.
- `coop menu lobby` opens it; `coop lobby` logs the list as the page has
  it (a line, then one per session: "NAME P/M REGION CODE: joinable" or
  "not joinable"), `coop lobby refresh` walks it again.

### Mods

- In a session the pause menu's Co-op page has **Partners' mods**
  (`TandemCoopAction.Mods`, [`mod-compat.md`](mod-compat.md)): a popup
  with each player's mods against ours in words, their names once asked
  (opening it asks; they arrive as a notice, shown the next time), and
  every record shown otherwise this session (whose, which, as what). The
  status panel has one line per player whose mods differ.
- **The panel has ten lines and leaves nothing out** (`TandemStatusParts`):
  the title, the session, who is in it, what differs, runs without and
  hiccups, then what the page asks of the player. Past ten, the players
  share a line, then the notes that have none left join the last note's;
  before (until 2026-12-26) the eleventh and those after, the page's own
  among them, were not drawn.
- **What the game runs without** (`degradations.md`): the status panel
  keeps a line per state that holds ("Runs without: …", "(your setting)"
  for a `tandem.ini` switch), per fallback taken ("Hiccup, N time(s):
  …") and per state of another player's game ("NAME's game runs without:
  …"), solo too (`TandemDegradedSay.StatusLines`). With a core feature off
  the page opens with the popup of the startup problems, the feature and
  its reason in the player's language.
  `tools/game.sh cmd coop mods` logs the same, `coop mods names` asks for
  the names.

### Invites: the in-game flow (for the main menu)

The co-op main menu (another piece of milestone 7) builds on three natives
(`scripts/tandem/Natives.reds`), all safe to call every frame from the
game thread:

- `TandemNative.RelayCode() -> String`: the host's join code to show,
  `"K7Q-2M9"`; `""` while there is none (no relay set, not registered yet,
  or the code just expired and a new one is on its way).
- `TandemNative.RelayStatus() -> String`: `""` no relay, `"connecting"`,
  `"ready"`, or what went wrong in words (`"the relay did not answer"`,
  `"the relay refused our host token (relay_token)"`, `"no session has this
join code (wrong, or expired)"`, `"too many join attempts: try again in a
minute"`…), to show as is.
- `TandemNative.JoinByCode(code: String) -> Bool`: become the guest of the
  session the typed code names, through `tandem.ini`'s relay (false: not a
  code, or no relay). A running session is left for it at once; otherwise it
  starts when the next game is loaded (`TandemNative.Start`). The outcome
  arrives as the usual `TandemEvent`s (4 in the session, 3 ended with a
  reason).
- `RelayCodeKept() -> Bool` (the code is the host's kept one: "Join code:
  K7Q-2M9 (kept: the same next time)"), `RelayNewCode() -> Bool` (the pause
  menu's "New join code", for a host with a code: a new one now; a kept
  code's next salt, saved as `code_salt`), `RelayCheck() -> String` (the
  connection check: `"direct"` likely, `"relay"` only, `""` unknown) and
  `RelayDirect() -> Int32` (direct paths up), shown as status lines
  (`TandemCoop.ConnectionLines`). See [The relay](relay.md).

The flow: **host** — the menu's "Host co-op" loads one of the player's saves
with `role = host` and shows `RelayCode()` (with a copy button and the
code's state from `RelayStatus()`), refreshing it when it changes; the code
is what the player sends a friend. **Join** — "Join co-op" asks for the code
(6 characters, a dash optional), calls `JoinByCode`, loads the guest's own
save and waits for event 4, showing `RelayStatus()` and the end reason on
failure. `scripts/tandem/Coop.reds` does this (the co-op menu above, which
also hosts and joins by address). Still missing: a relay address shipped
by default (today `relay =` is set by hand). (The "new code" request, once
missing because `RelayLink` did not expose the wire's `renew`, is the
pause menu's New join code since 2026-11-19.)

## Open problems

- **Co-op from the main menu**: built (milestone 7, shipped in 0.2.0): the
  main and pause menus host with a save or join a friend, a code or an
  address, through the relay behind NAT ([Invites](#invites-the-in-game-flow-for-the-main-menu),
  Inside the plugin), co-op campaigns, the guest's V
  per host, joins in words ([Campaigns](#campaigns)). Done (not run in
  game): the online state of a host joined by address alone, and a recent
  address host that does not answer is not loaded for (One-click rejoin,
  the online badge), and a typed address probed before a save loads; max
  players (a tandem.ini key, session.md). Still open: whether a host that
  answers would take us (full, another protocol: said in game, in words,
  as before). The lobby list: done, not run in game (Public sessions,
  [above](#public-sessions)). The entry's place (done, not run in game): right
  after the game's Load game in the main and pause menus, by a wrap of
  `gameuiMenuItemListGameController.AddMenuItem`'s event overload (Load
  game's `OnSwitchToLoadGame`); last, as before, in a menu that lists no
  Load game. Labels are keyed texts (`strings.md`, done 2026-11-19);
  `coop pick TEXT` matches a label in the game's language or in English.
