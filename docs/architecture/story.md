# Story

The experience this builds towards, its principles, costs, the user's decisions
and plan: [`story-coop.md`](story-coop.md).

## Inside the plugin

- **Where the story system's rules live** (2026-11-29): in core,
  `tandem/story.hpp` ("The story system's own rules", doctests
  `tests/story_rules_test.cpp`): when the story plays (2 s after the load),
  a join's early hold (`HoldsEarly`, `JoinGoesOn`), the host's tier as a
  guest lives it (`GuestTier`), the holds near its scene and the offer to
  join (`HoldsFor`: 30 m, tiers 3 and 4; `JoinOffer`: 100 m; both parts of
  the posture, below), our story
  flags (`OurFlags`) and what a change of the host's is said as
  (`HostFlagNews`), a private scene (`PrivateScene`), the journal's
  put-back (`SameState`, `PutBackStep` in `kPutBackPhases` phases, `MovesOnSet`,
  `AnotherPass`: 4 passes), what is left over (`LeftOver`), the reward windows (`Recent`,
  `OwnRewardKnown`: 10 s; `TakesPart`: 150 m) and the checks' clocks.
  `Story.reds` reads the game and asks `TandemStory`
  (`StoryNatives.reds`, `story_natives.cpp`); its log lines are unchanged.
- **Story** (`scripts/tandem/Story.reds`, `Phone.reds`, `Dialogue.reds`,
  `plugin/src/engine/quests.cpp`, `core/src/story.cpp`; milestone 6 step 1
  of `research/coop-quests-design.md`). The host's game runs the story;
  everything travels as the story messages (`Journal` … `QuestReward`,
  one path through `Endpoint::SendStory` / `events::Story`; the host keeps
  the journal, tracked entry, open call and hub for late joiners).
  - _A guest's own story waits_: a hook on `QuestPhaseInstance::ExecuteNode`
    (hash 3227858325, behind an RTTI layout check) refuses the nodes of the
    guest's story phases while it is in a session, the way the engine
    skips a disabled node (result 1, read offline: engine-knowledge §13.15),
    holds each refused signal and gives it back through the root phase's
    `ExecutePath` when the freeze ends. A node met on a job thread as the
    freeze ends runs: kept then, after the list was given back or dropped,
    it outlived the freeze into the next and ran twice at that one's end
    (read offline 2026-12-15). **Per phase, not global**:
    open-world phases (communities, vendors, city scenes, fixers:
    the `phase` lines of `dist/exceptions.txt`) and phases under them keep
    running, so a guest away from the host runs its own surroundings
    (`research/coop-regions.md`); the NCPD scanner's activities run only
    where the guest's world leads ("Open-world activities"); the side
    characters' phase (`default_dialogs.questphase`: their spawn sets and
    default dialogues) runs but for its phone and map pin nodes and any
    journal node other than a vendor's service point pin (its 43 all are:
    `story::CharacterJournal`; held, the Japantown junk shop's, just before
    his scene, kept him silent: research §13.445), held as the story's,
    and the conversations that are a quest's
    (`story::RunsFrozen`, `HeldFrozen`; scene-replay.md §14). A held
    signal is given back (the freeze's end, a gig's or an activity's
    give-back, a retried conversation) only to the node instance it was
    held on, none included (`story::GiveBackStill`): a latent node's wake
    the engine sent again once the freeze ended had finished it, and the
    held one read its instance gone (a crash, story-dial-guest 2026-12-22;
    research §13.438). The story
    and its quests are the host's, what is repeatable is anyone's (the
    user, 2026-12-06): each of the file's 61 scenes is classed by what it
    writes (core `conversations::KindOf`, `tools/archive/conversations.py`,
    research `engine/story.md` §13.249; a run-time classifier was tried
    and taken back, §13.250): a quest's (a quest's or a
    romance's facts, a journal entry, a call, a map pin, a reward or an
    item outside its talk choices: Wilson's, Judy's, Delamain's, Claire's…, 8) is refused and dropped (a shop's vendor
    tells our V so, once per visit beside it: `progression.md`, Vendors;
    a character with no shop says nothing); a repeatable one (greeting, small talk, a
    shop: 41) starts for the guest's V where its world leads (apart from
    the host, or leading); a mixed one (12: Viktor's, Misty's, Nix's,
    Takemura's, the romances' apartments, the Little China melee
    trainer's, whose mq025 tease, his scene's only write of its own, waits
    behind a pause for a quest's fact, that pause closed too: §13.435;
    three shops opened by hand, their story writes muted, written to a
    fact of ours, or behind a closed condition: Zane's, the Kabuki bar's
    barman, the Japantown junk shop, §13.436)
    starts there too with its quest
    options closed, their conditions set to never on the guest's game
    (`engine/conversations.cpp`, feature `conversation options`: off,
    refused whole), closed once a second from the freeze's start, held
    from the load too (`Story.KeepHeldConversations`: closed only in the
    session's open-world tick, Viktor's dialogue as the guest's V came to
    his clinic before the welcome was refused and never came back,
    vendor-guest 2026-12-21). Near the host the character is the host's: its
    conversation with the guest's V does not start, the guest hears the
    host's, and trades with a vendor through the host's proxy
    (`progression.md`, Vendors). Whose world leads is judged as the
    conversation's node is met, from where the Vs stand then
    (`Regions::ConversationLeadNow`, core `openworld::ConversationLeadOf`;
    until 2026-12-22 `Regions::OwnLeadsNow`, `openworld::OwnLeadsNow` and
    `Regions::SetHeld`, which read our V where its body was held), never
    put off: a refused node is lost (the melee trainer's start,
    refused 16 ms before a teleport's hold ended, was never met again,
    wilson-counter 2026-12-21), a refused wake of the gates before it too
    (one per change of their condition: #1003 silenced Viktor and the Kabuki
    barman, 2026-12-22), and a start given back later plays without its talk
    choices (#968: research `engine/story.md` §13.247). Our V stands where
    `elsewhere::Tracker::Here` says (`Regions::SetOurPlace`, with
    `elsewhere::Tracker::OnItsWay` for the log): a move's spot
    from the moment the move is said, before its teleport
    (`TandemTravel.ExpectMove(game, to)`, the arrival's `TeleportHidden`:
    `TandemAway.Arriving(to)`), then each sample's place (the engine's, each
    script tick: from the jump's sample on, where V landed, behind a loading
    screen too), never where its body is held (a join's arrival read 915 m
    while it landed beside the host, pair-listen-vendor 2026-12-21). The
    other Vs as the net thread last heard them (`Regions::SetPlaces`): the
    script's lead (each 3 s) lagged a teleport beside the host by seconds
    and Viktor's timed start began his dialogue for the guest there
    (pair-listen-host, 2026-12-06), and said the host's 13 s after a
    teleport apart (pair-vendors-apart, 2026-12-22). Within
    `regions::kLinkIn` of the host's V, or the host's V not heard of: the
    host's; no other V within `regions::kLinkOut`: ours; between: ours when
    we lead; holding our region: ours. On its way to a place not said (a
    fast travel to a point's node, `WorldRebuilt(2)`, before the jump's
    sample): not judged, not started (the `conversation not judged`
    fallback). The host's V is read as last heard: during its own move its
    body is held where it was, so a start beside where it is landing runs
    (as before; not stopped once it plays). The log says each start
    (`, again` after a node's first; "judged where it lands" for one met on
    the way) and the freeze's report counts those met on the way. A start
    in a short teleport's first frames (a test's 32 m hop into Viktor's
    gates, no loading screen) ran his choice node with no hub up, the scene
    over 3.5 s later; crossing the gate on foot brings it up (the vendor
    scenarios cross each gate's edge on foot, `pcross`, then teleport to the
    counter: the navmesh's walk reaches some 25 m; pair-listen-vendor goes
    out and across again after a teleport in).
    A quest's scene already under way on the
    guest (one that waits in the world from its own save: Fool on the
    Hill's talk with Viktor, offered at his clinic) is out of the hook's
    reach, and a choice node already running never reads its definition
    again: the running nodes' options pass is hooked, and while the freeze
    lasts it offers none of a scene of the story's (its own category a
    quest's or a holocall: `story::StoryScene`) and none of a side
    character's closed options (`conversations::OfferedChoices`;
    `engine/storychoices.cpp`, feature `story choices`, research
    `engine/story.md` §13.251, §13.252). A story topic's way in (an option
    behind a quest's fact that leads to a hub with a closed option:
    Viktor's "Let's talk Johnny and the chip.") is closed with it. The city's open-world content that is no
    quest (the metro, the radio, Watson's roadblocks, the taxis, the car
    dealers…: `phase … world` lines) runs, its combat and dynamic
    events follow the leader as activities do, and the fixers' gigs (the
    street stories: `phase … gig`) are the guest's own apart
    (`quest-carryover.md`, "Whose gig is it"). **On by default** since
    2026-11-21 (the 11 `story-*` and `quest-trace` scenarios passed in game
    against the mock player; the two-game pass is next); `quest_freeze = off`
    gives a guest calls, lines, hubs and rewards but not the journal or texts.
  - _From the load_ (2026-11-21, not yet run in game): a join the co-op
    menu chose holds the guest's own quests and saving from the world's
    load, not from the host's welcome (`HoldEarly`), so a save's quest does
    not run on while it connects; a session that
    ends before the welcome gives both back (`ReleaseEarly`). A new V is
    held only once its lifepath's opening lets it go (`WatchOpening`):
    `coop-menu.md`, New co-op game.
  - _Saves_: a guest in a session never saves (`TandemStorySystem` overrides
    `IsSavingLocked`, plus a `SaveLocksManager` lock and dropped autosaves).
    Every journal entry the mirror changes keeps its state from before, and
    so does every entry that change moves beside it (`MovedBy`: one change
    moves others, engine facts §13.99: Active climbs every ancestor,
    Succeeded and Failed end the Active descendants reached through Active
    children, a phone choice group or choice moves its choices); on leaving
    (the guest quits or the host is gone) the journal and tracked entry go
    back, are checked, the freeze ends and saving unlocks. Each pass of the
    put-back (`RestoreEntries`) first keeps what its own changes will move,
    then sets every entry that was Active (a Failed one hidden Inactive:
    through Active), then every one that was Inactive, then every finished
    one, deepest first (`story::PutBackStep`), again until a pass changes
    nothing. Where the engine allows it (`journal set alone`,
    `engine/journal.cpp`) each entry is instead written alone, by the
    game's one-entry setter: a save holds Active phases and objectives
    directly under done quests, which no order of `ChangeEntryState` calls
    makes (11 entries on the test guest's save, 2026-12-22); without it
    such a leave stays locked. Each entry not as before is logged on a line
    of its own (the first five at info, every one at debug), with its state
    at the join. A finished quest keeps an Active entry under an Inactive phase
    as the game leaves it: put back parents first, that entry's Active
    climbed through the phase and undid the quest's end, every pass
    (mq014_zen's 01_hook, q003_stout and six others, every leave of the
    first sweeps, 2026-12-22; `tests/story_rules_test.cpp` replays it on the
    engine's rules; every scenario ends its session itself and fails on a
    story not put back on either game, unless it says `expect_story_lost`:
    `leave_checks` in `tools/scenario.sh`). Then the journal is compared with
    the session's first snapshot of it (an entry the mirror never touched
    must be as it was; one new since is the guest's own game's, kept). Each
    step logs its counts and the first entries that differ. A
    mismatch, or a held signal of the guest's own story lost (`quest
signals dropped`: more than 4096 held, or a give-back that could not
    run; at the leave and at `ReleaseEarly`), keeps saving locked and says
    "load your last save", until a
    save is loaded (a later session's clean restore does not unlock it:
    its baseline is the damaged journal). The
    design's final step (one save, then its reload) is `Saves.reds`'s, by
    `tandem.ini` `leave` (`progression.md`, "Saves").
  - _Journal, tracker, markers_: the host's journal (snapshot at join,
    changes with their notify flag, so the guest gets the same toasts and
    sounds) and tracked quest; quest pins follow the journal. Shown only on
    a frozen guest; any other game sees the host's tracked objective as its
    shared waypoint, "NAME's objective" (`WaypointKind::Objective`,
    [`comms.md`](comms.md) decision 4). What the mirror cannot carry by
    entry states (`Objectives.reds`, `proto::QuestObjectives`, protocol
    55): the host's objective counters (the quest system's, no script
    setter: the host reads `GetObjectiveCurrentCounter` of each active
    objective with a counter, on the journal's `Counter` callback and twice
    a second, and says the whole set when `story::ObjectivesNews`); a
    guest's tracker, quest details and journal show the host's counter
    (wraps of `QuestTrackerObjectiveLogicController.SetData`,
    `QuestDetailsObjectiveController.Setup`,
    `ABaseQuestObjectiveWrapper.Init`, which only read). The tracked
    objective's pin on an entity its quest spawned (a dynamic NPC or entity
    pin: on a guest that entity is a proxy, another entity id, or nothing):
    the host says where it is and the NPC it is on; a guest whose own pin of
    that objective is not within 10 m of it gets one of ours
    (`Mappins.QuestDynamicMappinDefinition`, the host's variant) on the
    NPC's proxy, else at the place, which takes the game's own pin's
    tracking (`story::PinFor`, `SetMappinTrackingAlternative`); one the game
    dropped (a full queue while a save loads, research `ui.md` §13.461) is
    placed again (`story::PinLost`). Host
    state: in the story digest and the joiner's resync.
  - _Calls and texts_ (`Phone.reds`): the host's `PhoneSystem` phases go to
    every guest, whose seat in the call is its own (core `story::GuestCall`,
    `guest_call_test.cpp`; the user, 2027-01-02: "guests can hangup whenever and
    come back whenever"; `story-call-guest`, not run in game). It takes the call
    from its phone ("Join NAME's call", on top of the list and among NAME's
    rows), or takes them all ("Listen to NAME's calls", for the session: `TandemPhone.Listens`), hangs
    up there or with the game's own key (`PhoneReject` held, "Hang up"), and
    comes back as often as it wants. Where its phone does not open (a fight) the
    phone key does both. The host hears of none of it; declined on a guest, its
    call rings on. In it, a guest presents the call through its own `PhoneSystem`
    (ringtone, incoming widget, audio call with the caller's portrait) with its
    phone facts held back, and has its lines, voice and choices wherever it is;
    out of it, none of those, beside the host neither, nor in its eyes once hung
    up. Back: the line being said, its text and its voice from where they are
    (`CallTurned`), the choice open now, nothing of before. What the phone shows is
    asked ten times a second (`Follow`), not kept from an event: a call over while
    it is out, a second one (a new call, neither taken nor hung up), its V down or
    on a call of its own (aside, back after), its line lost, the session over. Back
    1 s after it hung up at the earliest: the game's view closes first. A call of
    its own story it joined in the middle of is closed (`TandemCloseOwn`): that
    story waits and would never end it. The host alone answers
    (the user, 2027-01-02; anyone did before): a guest's press says so
    (`Phone-HostAnswers`) and the call rings on; an answer that comes all the same
    is refused and every phone rings again (`OnGuestAction`, `TandemRing`:
    `story::CallArbiter` on the host's endpoint had marked it answered;
    `story-private-calls`, not run in game since). A
    guest's phone rings with the incoming tone for a caller's call, the
    dialling tone for one the host makes. A frozen, grouped guest's dial
    (its dialer lists the host's contacts) is the host's phone's call
    (`PhoneAction` dial, `TandemPhone.GuestDial` / `Dialled`): refused on
    the guest for a contact of the host's alone, apart, or while the host's
    call is on its phone (in words), on the host while its phone has a call
    or cannot call (logged); placed locally it was a call of the guest's own
    world, its `phonecall_player_*` fact given back to its quests at the
    resume (read offline 2026-12-16, not run). The HUD puts the phone's
    call back at its `OnInitialize` (caller `player`): on a guest, the
    host's call it presents is shown again, never delayed as a call of its
    own (once the host's had ended it rang as the guest's, its facts the
    guest's world's); on the host, the same ring keeps its pickup
    (`TandemSameCall`). A call the host's phone ends by itself (nobody answered: the
    HUD's timeout; its own call cancelled on the phone key) or answers on
    the phone key goes through `TriggerCall` or `SetPhoneFact`, never
    `OnTriggerCall`: wraps of `OnPhoneTimeoutRequest` and `OnUsePhone` say
    it (unsaid, a guest's phone kept the host's call up until its next one
    ended; read offline 2026-12-13, not run). A mirrored call's end leaves
    no `phonecall_*` fact on a guest either: the HUD's own `Ended` request,
    a frame after it, is dropped once (`m_tandemEnded`, two seconds). A
    host whose world starts anew (the session's start, a save it loads)
    says "no hub, no call" with its journal's snapshot
    (`TandemDialogue.HostAnew`, `PhoneSystem.TandemSayIdle`): what the
    world before had up ends on the guests; a guest ignores the end of a
    call it does not show. A hub already open then (the host begins to
    host in a dialogue) is read from the board and sent at once. A save
    loaded inside the session (the pause menu's, the host's death screen
    after a lost session) keeps the session: the engine makes every
    script system anew at the world's attach and drops the player's
    detach (research §13.349), so `Runtime::Start`, called again by the
    new `TandemSystem`, tells the scripts the session again: the welcome
    and every player present, and a guest's story as its record has it
    (`Endpoint::StoryNow`: journal, call, hub, scene, restrictions,
    prefabs, activities, the host's world). The new story system hosts
    anew (`HostStart`, its journal's snapshot) or joins again
    (`GuestJoin`); a guest's own part of the old world is forgotten,
    nothing taken off or put back (`Story::WorldAnew`: core
    `Restrictions::Reload`, `Posture::Reload`, `prefabs::Mirror::Reload`,
    `openworld::Mirror::Reload`, the replay from nothing so the scene is
    cast anew). Before 2026-12-14 none of this reached a script (round
    two's `TandemStorySystem.Reloaded` read the old instance's fields, so
    never ran): after
    any load in a session the host spawned no guest's puppet and hosted
    no story, a guest's story stopped and its quest freeze ended (a play
    session's log of 2026-11-23; read offline, not run). A world that
    begins with the plugin's quest freeze still on from the one before
    (`WorldAnew`) ends it when no session goes on (a menu join's world
    exited before the welcome left the next, solo one frozen in silence)
    and, in a guest's session that goes on (`TandemNative.You`, not a
    field: the system is new), keeps it with saving locked and drops the
    old world's held signals.
    Texts come through the journal; a guest's reply goes to the host,
    which applies it if it is a reply (`JournalPhoneChoiceEntry`) still
    open (first reply wins).
    Who may answer for the host (2026-11-21; scenario `story-private-calls`,
    passed against the mock player): a romance partner's calls and texts are the
    host's alone (`TandemPhone.HostOnly`: contact ids starting with a
    `contact … host` line of `dist/exceptions.txt`: judy, panam, river,
    kerry; the game marks no contact as romance or lifepath,
    engine-knowledge §13.23;
    lifepath contacts: none named yet), Judy's or Panam's main-story calls
    included. A guest apart from the host (not grouped for quests, or not
    linked with it: beyond 150 m, 190 m to leave) may only answer a call
    that leaves no choice (not declinable) and never replies to a text.
    The guest's game refuses first, the call ringing on and the reason on
    its screen ("Only NAME can answer this contact: it is theirs alone",
    "Too far from NAME: you can only answer calls that leave no choice",
    "Too far from NAME to reply for them": `Phone-HostOnly`, `Phone-Away`,
    `Phone-AwayReply`); the host refuses the same acts again (its link to
    that guest), and a refused answer, which its endpoint had already
    marked, rings on every phone again (`TandemRing`).
  - _Dialogue_ (`Dialogue.reds`): the host's subtitles and its active choice
    hub reach guests within 8 m (the user, 2027-01-02, "less invasive": 15 m, and 25 m
    before); walked 12 m off, its
    line goes. The host's story calls (ring, lines, voice, hub) only to a guest in them
    ("Calls and texts"). The host's V with nobody to
    talk to (no one spoke near it, or on its phone, for 30 s: a mirror, a shower, a
    thought aloud; `InTalk`, `kLineAlone`, `kHubAlone`) is for who looks through its
    eyes alone (2027-01-02, not run in game). A hub whose options are all
    acts in brackets (a mirror's) is the host's own, and such a pick is not read;
    a line whose end never comes goes by itself (`EndLines`). Each is
    drawn by the guest's own subtitle and hub widgets (a stand-in hub). A
    guest moves its own cursor and can suggest; the host's pick closes
    every hub. An open hub follows the guest (`FollowHub`, ten times a
    second): shown once it comes within 8 m, closed as it leaves (12 m).
    Asked only as the hub opened until 2026-12-26, a guest on its way to a
    host that waited at a choice, or one that had just joined, never saw it
    (`pair-choice-late`). The story's voices: scene replay. A minor conversation's
    lines, any game's, go as its own (`ListenLine`, voiced and subtitled
    within 40 and 20 m of the speaker; its hub stays its owner's, its
    picks read as the owner's V's lines:
    [`scene-replay.md`](scene-replay.md) §14), not as the host's subtitles.
  - _Choices together_ (2026-11-21; `dialogue-marks-*` passed against the
    mock player): each
    player's cursor is marked on the others' hubs, on the option it is on:
    the player's name in the game's own option tag (the box before an
    option's text, as its lifepath and attribute tags: `[NAME] text`, which
    `DialogHubLogicController.UpdateDialogHubData` splits and gives each
    option's `DialogChoiceLogicController`; no panel of ours; beside a tag the
    option has, after the text when the option's tags are caption parts),
    "NAME suggests" once they suggest it. On the host's hub, every guest's;
    on a guest's, the host's and the other guests'. A player's own cursor
    is the widget's own selection. Live: a cursor move is a `ChoiceCursor`
    (`kCursorHover`), already sent both ways and relayed by the host (no
    protocol change); the host also says where its cursor starts when a hub
    opens (its `SelectedIndex`), a guest nothing until it moves its own. The host still
    decides alone, nothing waits. The suggestion's notice ("NAME suggests:
    OPTION", `Dialogue-Suggests`) is shown only when the host's hub is not
    on screen (a menu, the HUD hidden). How: the game's choice widget
    (`dialogWidgetGameController`, found on the HUD layer by the story tick,
    10 per second) draws its copy of the `UIInteractions` board's hubs
    (`m_data`) and shows its root only while that copy has one
    (`m_AreDialogsOpen`). Two wraps of it (`UpdateDialogsData` keeps the
    board's hubs, `OnInteractionsChanged` rebuilds what it draws from them
    and ours before every redraw) put in, never on the board: the tags, and
    a hub of ours (a guest's stand-in, the host's test hub) **held on the
    widget**, open and active unless a hub of the game's is. The game takes
    a hub it did not make off the board a frame later (13 ms), so a hub
    only written to the board was never drawn (both screens, 2026-11-21);
    the first hold put it among the hubs but left `m_AreDialogsOpen` false,
    so the redraw hid the root it had just drawn it into. Held until
    `TandemRelease`; the story tick holds again while an option is missing
    (the game spawns them asynchronously) or the root is hidden. Log:
    `choice: hub N drawn by the game's choice widget`, and `choice: marks
not drawn on …: WHY` once per reason. The widget has one cursor, the
    active hub's: while a hub of the guest's own game is active (its own
    conversation, a vendor's talk) ours is drawn inactive with no cursor of
    ours forced on it, and the choice keys are the game's (before
    2026-12-15 the highlight jumped to our cursor on the guest's own hub
    and its apply sent the host a suggestion; read offline, not run). A
    host's hub a guest is too far for closes the one before it. Nor is the
    board touched then: a stand-in shown or closed while the game's own hub
    is active is on the widget alone, never written over the game's hubs
    (which took a vendor's options off for a frame at least; read offline
    2026-12-16, not run). A timed hub (the game's own timer,
    `ListChoiceHubData.timeProvider`) goes with its length and when it
    began on the host clock (`proto::ChoiceHub` `timedSeconds`,
    `timedStartUs`, `story::TimedStart`); a guest's stand-in, which has no
    time provider, gets the game's own timer bar in its hub widget
    (`DialogHubLogicController.TandemTimer`, as vanilla's `SetupTimeBar`),
    run as far as the host's (`story::TimedProgress`); the host's game
    closes it when it runs out (2026-12-19, not run: scenario
    `story-probe-moment-timed`, the mock's story verb `timedhub`). Our hub
    or its marks undrawn for a reason of ours (no choice widget, no hub of
    that id, its options never spawned) past 3 s registers the fallback
    `choice widget` once per hub (`story::ChoiceDrawFailed`); the log
    lines stay. To see in game: the tag against the game's own. Test: `tandem-peer join
--hover N` (the mock's cursor on option N of every hub), the story verb
    `hover ID INDEX` (the mock host's). The host's test hub (`cmd story
hub`) is held until `story hub close` (the test reset drops it).
    Scenarios (the 2026-11-21 run, before the fix: no hub on either
    screen): `dialogue-marks-host` (the mock guest's cursor marked on our
    hub; `story-host` its suggestion's, without the notice),
    `dialogue-marks-guest` (the mock host's cursor marked on ours,
    following it).
  - _Scenes_: each game sends its V's scene tier (`StoryState`). A guest
    within 30 m of the host in a tier 3+ scene has its weapons lowered, tier
    4+ also invulnerable; a guest further than 100 m from a tier 4+ scene
    gets an offer to join ("NAME started a scene", "Join NAME" on the phone key),
    once per scene, not across a story gate (`GateBetween`) nor while
    watching; let pass 20 s (`story::kJoinOfferForUs`), it is spent for
    that scene and what waits behind it on the key comes up (the place to
    watch from, the host's eyes; `story: join offer let pass`), and spent
    too once our V comes within 100 m (pressed there it was a loading
    screen to where it stood; 2026-12-15, not run): an ignored
    join kept them down for the whole cinematic until 2026-12-14 (read
    offline, not run). Taking it is the regroup action (`TandemTravel.RegroupTo`,
    `travel.md`: its loading screen or hop, our own fast travel locks, the
    host told "NAME is on the way"); when our V cannot go the offer stays
    (scenario `story-join`, `cmd story join`; not yet run in game).
  - _Fast travel blocked_ (2026-11-21, not yet run in game): a guest's own
    quest locks say nothing of the host's mission (its story is frozen), so
    the host says it: `kStoryNoFastTravel` (128, the last free bit of
    `StoryState`'s flags; protocol 12) while its own game would not let its
    V fast travel (a `BlockFastTravel` status effect, or a fast travel lock
    other than combat's, a car's or the police's: `TandemRevive.TravelLock`),
    re-sent when it changes (`SendFlags`, twice a second). The host's word
    only (referee: `authority.host-only`). A guest then never respawns far
    away (`revive.md`, "No far respawn out of a locked quest area");
    `tandem-peer host --no-fast-travel` (or the story verb
    `fasttravel off|on`) sends it.
  - _The posture_ (`story::Posture`, `tests/posture_test.cpp`;
    [`story-coop.md`](story-coop.md), "The model"): a guest is free, in the
    host's moment from its own V, or watching it. One rule answers the
    stance, why it watches, the holds and the one offer (stop
    watching, leave the scene's camera, join, a place to watch from, the
    host's eyes: the first that holds). The two that end a watch are on
    `Choice1`; the three offers are on the phone key, a press released
    before the phone's own hold, never while a call rings or the regroup
    offer is up (`TandemOfferKey`, `Travel.reds`): on `Choice1`, the
    game's interaction key, a guest that looted or opened a door took the
    offer with it (since 2026-12-13; read offline, not run); `Spectate.reds` gathers and asks
    it four times a second (`TandemStory.PostureNear`, `PostureStage`,
    `PostureUpdate`), and `Story.reds` (the holds, the join),
    `Restrictions.reds` (the moment) and `Scenes.reds` (the place) act on
    its answer (`PostureHolds`, `PostureOffer`, `RestrictInMoment`). Its
    parts are the rules named below (`InMoment`, `Spectator`, `HoldsFor`,
    `JoinOffer`), asked by nothing else. Not run in game since.
  - _Restrictions_ (`scripts/tandem/Restrictions.reds`, `core/src/story.cpp`
    `InMoment` and `Restrictions`, engine facts §13.45). The quest runs on
    the host, so the restrictions its story puts on the host's V (no
    weapons, no sprint, no jump, forced walk, no vehicle, no quickhacks)
    would hold the host alone, and a guest could draw and fire beside the
    host's scene, kill a quest NPC or break the scene. Now a guest that
    shares the host's story moment and does not watch it (the rule: it
    watches only while it cannot take part from its own V, spectating
    below) wears the same ones on its own V; a spectator wears none of
    them, only the spectating holds.
    - _The host reports_ four times a second the gameplay restrictions on
      its V that a guest beside it shares: its status effects tagged
      `GameplayRestriction`, but not what holds the host's own body or
      camera (NoMovement, NoCameraControl, ForceCrouch, camera animations),
      its phone, its menus and fast travel, nor what its own activity puts on (a body
      carried, a call, a braindance, a time skip, focus mode, driving in
      combat, a locker); and NoCombat when its hands are forced empty by
      its scene or quest (the upper body state machine's ForceEmptyHands,
      not a safe zone's). As `StoryRestrictions` (the whole set, sorted, on
      every change; a story message: kept for late joiners, in the story
      digest, an explicit "none" in a story resync). The records are
      logged, not their sources: Codeware's `sourcesData` crashes the
      script VM when read (`engine/story.md`).
    - _Who shares the moment_ (`story::InMoment`): the host's V is in a
      scene (tier 2 and up, **private scenes included**: a guest inside
      one's area could break it too) or has story restrictions on; the
      guest is grouped with the host (`TandemStorySystem.Grouped()`: not
      apart; the regions' leader rule later), neither V is in another world,
      and it stands within 40 m of the host's V (the earshot of the scene's
      voices; 50 m to leave, so the edge does not flicker) or inside the
      staged scene when scene replay says where (its actors' spread, at most
      30 m, plus 12 m; 20 m to leave). A straggler outside the moment
      firing at a quest NPC is the combat path's, as always: the
      restriction never reaches beyond the moment.
    - _The guest wears them_ by the same records
      (`StatusEffectHelper.ApplyStatusEffect`, one stack), so its game
      holsters it and blocks its wheel the game's way (NoCombat: the upper
      body state machine's ForceEmptyHands, §13.45). It takes them off when
      it walks out, when the host lifts them, when the session ends or the
      host vanishes (`GuestLeave`), one stack each. **Only what tandem put
      on comes off**: an effect its V already had (its own world's, its
      own quest's) is "theirs" and never applied nor removed; one its own
      game applies again while ours is on (a refresh, not a second stack)
      becomes theirs; one its game takes off is put on again while the
      moment wants it. The scene holds above (weapons lowered at tier 3+,
      invulnerable at 4+, within 30 m) go through the same ledger, so the
      two never undo each other.
    - **A guest's locks**: who puts one on a guest's V and what takes it off, and the
      net under them (`story::Locks`): [`guest-locks.md`](guest-locks.md).
    - _A notice_, once per moment, when a restriction first comes on:
      "NAME's scene: weapons away." (or "take it slow." for the rest),
      plain strings in `TandemRestrictText` until the localization table
      (`Text.reds`, branch `polish`) is here.
    - _The host's backstop_: while its V is in a scene or restricted, the
      host refuses a guest's strike, takedown or quickhack on one of the
      scene's actors (scene replay's cast, or an NPC in a scene that is a
      quest NPC or kept alive by god mode), logging `story: refused a guest's hit
during the host's scene` (strikes, takedowns) or `story: refused a
guest's quickhack during the host's scene` (player, NPC, the
      quickhack's record), each at most once a second per kind of act. A
      quickhack is refused whole: its upload (`NpcHack`: the host answers
      it failed, `NpcHackState` step 2, as for an NPC out of reach, and
      never holds the NPC "being hacked"), every effect it lands
      (`NpcEffect` tagged `Quickhack`) and its damage ticks (strikes). A
      guest's Breach Protocol, won or lost, leaves the actor alone too (its
      daemons, its alert; logged as a quickhack, `breach`; `Breach.reds`
      `OnNpc`): the network stays breached. The
      rule is core's (`story::Backstop`, `IsSceneActor`; native
      `TandemStory.BackstopRefuses`), tested in
      `tests/restrictions_test.cpp`; `Restrictions.reds` reads what the NPC
      is.
    - Static safe zones are not shared: they are a quest fact of the
      guest's own world (`CityAreaType`), which its own open-world phases
      set (to verify with the freeze on).
    - Tests: `tests/restrictions_test.cpp` (the moment, the ledger, the
      record, the endpoints: late joiner, lift, a lost lift, a vanished
      host; the backstop: who is an actor, each act refused in the moment
      only, the log's rate per act); mock player `--restrict REC[,REC] --restrict-at S
--restrict-for S` and the story verb `restrict`; scenarios
      `story-restrict-guest`, `story-restrict-host`; `tools/game.sh cmd
story restrict` (report), `story restrict on|off REC` (a test
      restriction on our V).
  - _Spectating_ (`scripts/tandem/Spectate.reds`, `core/src/story.cpp`
    `MomentReasons`, `HostMoment`, `Spectator`, engine facts §13.96; built
    2026-11-21, nothing run in game; the audit of the base game's and
    Phantom Liberty's moments: [`scripted-moments.md`](scripted-moments.md)).
    **The last resort** (the user's rule, 2026-11-21): a guest in the host's
    moment plays it as itself and sees it from its own eyes (scene replay
    shows the actors, voices, subtitles and choices; the restrictions above
    keep it from breaking the scene; the ride along seats it in the host's
    quest vehicle, passenger combat included; its hits and uses go to their
    owner as always). It watches through the host's eyes, its own V
    parked, only while it cannot take part from its own body:
    (a) a cutscene (tier 5: a scene camera, no player control);
    (b) the host's V in another world (cyberspace, a braindance, Johnny,
    the Blackwall: `Elsewhere.reds`); (c) the host's V taken beyond its
    reach during the moment (a quest ride it could not ride along in, a
    quest teleport); (d) only the host's view shows it (the quest's camera
    animation, a moment the moment list marks watch); (e) the host's V among
    quest interiors the guest's game cannot load (the prefabs' layout check
    failed), moment or not; (f) the host's V in a workspot only its
    first-person body has, no third-person animation of it for its puppet
    (a wheelchair, a ripperdoc's chair: told from the game's own data,
    [`fpp-poses.md`](fpp-poses.md)); (g) the player chose to, from the
    hint a tier 2 to 4 conversation it shares offers (the host's puppet
    idles there, the guest's V stays its own). The reason gone, it plays again at once, the
    moment going on. Every switch happens behind a short black
    (`Curtain.reds`), at most one notice says why, and the guest ends beside
    the host with no prompt ([`scripted-moments.md`](scripted-moments.md),
    "The fallback", "Seamless").
    - _The host's moment_, read four times a second from its own V, no
      list of quests: a scene of tier 2 and up, quest restrictions on how
      it moves (`Restrictions.reds` `IsShared`, but not a weapons-only zone:
      a club's rule, nor the phone kept away alone: `PhoneOnly`, NoPhone and
      PhoneInterrupted, which a save can hold through hours of free roam
      and which are then not shared either), a ride its scene drives (`Transit.reds` kind Scene),
      a scripted body mode (GameplayRestriction effects NoMovement,
      NoCameraControl, ForceCrouch; not its own activities, nor the
      takeover's own NoCameraControl while its V looks through a camera or
      holds a turret, unless a quest holds the takeover:
      [`remote-views.md`](remote-views.md)), a camera
      animation (the CameraAnimation tag), another world, or a
      moment the moment list marks watch (the `moment` lines of
      `exceptions.txt`: by the scene it plays, a quest phase that runs, its
      tracked journal path; `play` there keeps a cutscene and the camera
      animation played; [`scripted-moments.md`](scripted-moments.md), "The
      moment list"; `TandemStory.MomentListed`, four times a second). A
      fight, the player's own driving, a cab it called: none. A private
      scene: never (off at once). On, it holds 1.5 s after its reasons go
      (`story::kMomentHoldUs`: between a scene's sections, a loading
      screen). Said as `kStoryMoment` in the host's `StoryState` flags, and
      `kStoryWatch` (64) with it while a reason only its view shows holds
      (`story::kMomentWatch`: tier 5, another world, the camera animation,
      a moment marked watch, the test moment; held alike). Free bits: no new
      message, protocol 7.
      While the moment lasts the host's active camera (first person
      included: its position, orientation and field of view) goes out every
      frame as `SceneCamera`, numbered as the scene it announces, else as
      its last one (1 before any), paced by the scene budget
      (`Endpoint::SendSceneCamera`): (c) needs it in any moment. It goes out
      too while any guest says it spectates (`kStorySpectating`), moment or
      not: (e) is no moment of the host's (`TandemStory.SpectateViewWanted`),
      whatever the host's own `spectate` switch says (the guest parks by
      its own: with the host's off it sat on its own picture, held still;
      read offline 2026-12-15).
    - _Who watches_ (`story::Spectator`): a guest shares the moment once it
      stands in it (grouped, its own V in this world, within 40 m:
      `InMoment`'s distance), until the moment ends. Then it watches while
      `kStoryWatch` holds, (b) when the host is elsewhere, else (a) at tier
      5, else (d); or (c) while it rides nothing (neither along with the
      host nor in a car of its own) and the host's V is more than 150 m
      away (`story::kSpectateReach`: the NPC links' reach; in reach again
      at 120 m, carried there by `Follow`; watching while the host rides, it
      stays (c) until that ride ends); the host riding, (c) already at 30 m
      (`story::kSpectateLeftBehind`: the moment's ride left without it).
      (c) needs a scene or a scripted ride: while the host's moment is
      restrictions alone (its tier under 2 and no ride its scene or quest
      drives, Transit kind 3: `SpectateInput::hostFree`), where its V
      walks or drives is its own free roam and nobody is made to watch
      (2026-11-22: a host driving off put its guest "in a scene"; the
      cases (c) was written for, a quest car ride and a scene, are tier 2
      or kind 3, and a watch already on lasts until that ride ends as
      before; a quest teleport under a restriction alone, no scene, is no
      longer watched: the guest stays where it is and regroups as after
      any travel). Scenario `spectate-freeroam`. Or
      (e), moment or not, while the host's quests have prefabs on that its
      game cannot load and the host is within 150 m (170 m to stop). Or (f),
      in the moment it shares, while the host's puppet holds a workspot with
      no animation for its rig (`SpectateInput::hostPose`, `Poses.reds`
      `HostFirstPerson`, held `poses::kPoseHoldUs`; the puppet is hidden
      all the while). Or (g), in the moment it shares, once the player
      pressed the offer ("Watch through their eyes", the phone key, shown
      while the host's tier is 2 to 4 and neither the place-to-watch offer
      nor the join offer is up: one offer on the key at a time, one press
      took both at tier 4, 2026-11-29), until it presses "Stop watching" or the moment ends
      (`SpectateInput::chosen`). Each
      start logs its letter and why
      (`spectate: watching … our V parked: (a) a cutscene…`), a change of
      reason `spectate: still watching, now …`, the end `our own V again
(the reason is over): …`. "Stop watching" (`TandemLeaveKey`: a tap of the phone key, or `Choice1`'s
      release, not in the first 0.6 s, the same key's dialogue pick as the cutscene
      began; until 2026-12-31 a press of `Choice1` had to be seen first, and a
      guest could not leave) declines until
      that reason ends, and the scene's camera for that play
      (`TandemScenes.KeepOwnEyes`: in a cutscene the host's view came back
      at once on it, a second press to leave; read offline 2026-12-14, not
      run); watching also stops when the host's scene turns
      private, the guest goes apart, the host vanishes or the session ends
      (`GuestLeave`). `spectate = off` (`tandem.ini`) keeps a guest's own V
      in every moment.
    - _Seamless_ (the user's rule, 2026-11-21): the switch in is a black
      of our own on the HUD layer (`TandemCurtain`: 0.25 s down), then the
      host's view as a cut (`Activate(0.0, true)`), then the black lifts
      (0.35 s); the switch out the same, our V put back under it. A reason
      that returns before the black is down keeps the host's view. The
      curtain never stays black more than 2.5 s (`curtain: black too long,
lifted`); a camera that comes after that lift takes a second short black
      for its cut (`spectate: the camera came after the black lifted`;
      before 2026-12-13 it never went live and the guest stayed parked on
      its own picture; read offline, not run). A curtain a world before
      left on the HUD's window (a load during its black) is taken off by the
      next world's (`curtain: N left on the HUD layer`); the watch's frames,
      a chain of callbacks, start anew when none came for a second, as the
      curtain's (`spectate: its frames had stopped`; 2026-12-15, read
      offline); the curtain's own chain is checked four times a second by
      the watch's check (`TandemCurtain.Keep`: before 2026-12-16 only its
      next Close or Open restarted it, and one dropped while black stayed
      black; read offline). One line per moment, whatever the reason: `Company-Eyes`
      (`StoryCard.reds`); the "Stop watching" hint as before.
    - **In the host's company** (`company.hpp` `story::Company`, `Company.reds`; the
      user, 2027-01-02: no more moment by moment; not run in game): one rule for
      every quest, checked offline against 1,669 of their steps (`story-audit.md`,
      "The company rule, step by step").
      - _The host is in its quest_ (`story::InQuest`) in a scene (tier 2 on), a ride
        its scene drives, a moment only its view shows, or while its story keeps from
        its V more than what it keeps for hours (`records::kLoose`: no time skip,
        clock, summons, crafting, calls, photo mode, zoom; the phone). Under such a
        loose hold or a hold on fast travel (not a call's) it is, unless its
        objective is more than 250 m away: free roam. With no sign at all it is
        within 40 m of its objective (the tracked main, side or minor quest's, by
        its map mappins: a mirrored journal is the host's). 12 s on between two
        moments.
      - _A guest_ within 60 m is with it until it goes its own way: past 60 m because
        it opened the distance more than the host did since they were last together
        (12 m; who follows closes it, so a convoy counts for neither), or 400 m off
        and more than 40 m from where it was left (the user, 2027-01-02: free to go,
        back by Join; only asked to watch then). One that stayed put is with the
        host at any distance, and for 5 min after the quest's hold: the host drives
        to its next place, the guest is brought there. Its HUD says what happens
        (`StoryCard.reds`; `strings.md`, "The story's line and signs"): a soft line as
        it is brought along or put in the host's eyes, a small sign as nobody sees it
        any more.
      - _At peace_ (the host not fighting, or held by a scene, tier 3 on; its private
        scenes too) nobody sees a guest with it (its own world: `SetInvisible`; the
        host's people: `Stealth.reds` `OutOfOurStory`), and its strikes, takedowns
        and hacks on who is not the host's enemy are refused (`Restrictions.reds`
        `AtPeace`, `story::PeaceRefuses`). Its quest's people are never a guest's to
        hurt, in the host's fight either, nor anybody in its fist fight
        (`FistFight`: the ring is the host's alone).
      - _Left behind_, it is **brought beside the host, asked nothing**
        (`TandemTravel.BringAlong`, behind the dark): a door the quest shut (locked
        or sealed) between the two (`DoorBetween`: on the way, 1.5 m of detour at most),
        out of sight, the host 8 m off for 2 s; such a door within 15 m of our V and the host 30 m off for 6 s; another
        floor (3.5 m up or down, 12 m off) for 8 s after a lift or a ride, 20 s by
        stairs; 80 m for 8 s. Each time 4 m nearer starts the last two over: our V is
        on its way. Once the host's ride or lift stands (a workspot or a scene's
        animation that holds it still is no lift), our V in no fight of its own (but
        for a door); again after 15 s; never into a private scene. An offer at a
        shut door (`WatchDoors`) is for a guest not in its company, or whose door is not
        between.
    - **The picture** (2027-01-02, not run in game): in the host's head the view is
      drawn at the moment its puppet is (`AtMoment`, as a partner's optics), its
      samples stamped with their frame and weighed 6 in the scene's budget; the
      host's marker and nameplate are off. Framed with whose eyes they are, and the
      guest may look round through them (not in a cutscene):
      [`remote-views.md`](remote-views.md), "Our own look through their eyes". The host reads who sees through its eyes
      (`Company-Watched`). Watched from elsewhere, not in the host's company, our V
      stays where it stands, seen and hurt as at a camera it took over
      (`m_alive`).
    - **Taken, not asked** (the user, 2027-01-01, against the question of
      2026-12-31 below; 0.5.7, not run in game): (a) to (f) put the guest in the
      host's eyes at once, and so does a conversation of tier 3 or 4 it shares
      (`TakeTalk`); a walk and talk (tier 2) is offered. "Stop watching" leaves, and
      from then on the key asks until that moment ends (`m_left`).
    - _Asked, never taken_ (the user, 2026-12-31; not run in game): a reason
      that begins shows "Watch through their eyes" on the offers' key and one
      notice (`Spectate-Ask`), our V free and not parked, for as long as the
      reason holds (`TandemSpectate.Asks`, `Asking`; the core's rule still
      says "watching", `WatchesHost` who looks). "Stop watching" goes back to
      the question. A reason within 15 s of one watched to its end is watched
      on. The `spectate-*` scenarios press nothing yet: they wait for a watch
      that no longer starts by itself.
    - _What watching does_: the host's view on a camera of the guest's own
      (the watch camera's: `simple_free_camera.ent`, drawn from the same
      `scene::CameraTrack`, any play; behind by what the line takes too, so that
      it goes on evenly: 2026-12-27, `tests/scene_test.cpp`), activated with the audio listener
      (engine facts §13.96: else the listener stays the V's). First person
      (the view within 1 m of the host's puppet, 1.5 m to leave): only the
      puppet's head meshes and head, eyes and face items are hidden, as V's
      own first person has no head; its arms, hands and weapon stay in the
      picture. Its own V: unseen by the NPCs (`PlayerPuppet.SetInvisible`,
      only if it was not already), out of the picture (the animation system's fade),
      held by the spectating holds through the restrictions' ledger
      (NoMovement, NoCameraControl, NoCombat, Invulnerable), its scene
      watch offer, join offer and ride offer not shown. It says
      `kStorySpectating` in its own `StoryState`: every other game hides
      its puppet (`TandemVisibility` reason `spectate`) and turns its
      puppet's visible object component off (their NPCs do not see it); the
      party HUD shows it "in a scene". Its V is **carried along** with the
      host's, four times a second (`Follow`), so its game streams the world,
      links with the host's NPCs (`regions.md`) and hears around the
      picture: in the host's vehicle, mounted to the copy's trunk body slot
      when the copy has it free (the slot `Transit.reds` `CarrySlot` names),
      else placed at its first seat slot each check (core
      `story::CarryWay`; scripted-moments.md, gap 1); on foot, put on navigation ground 3 m
      short of the host's V on its side when more than 15 m away (once a
      second at most). Only once the picture is the host's: our own eyes
      never see our V moved. Never across a story gate between the two Vs
      (`TandemStoryWorld.GateBetween`: a carry already mounted rides on, as
      a seat would). Already seated (riding along in the host's ride, a
      car of its own, a workspot: `TandemScenes.Seated`): not moved. Back: everything undone, the V where it was carried (off
      the copy: beside it, on its right); only when the reason ended with
      the host still more than 60 m away (the carry fell short: no ground,
      a loading screen) does the guest join it (`TandemTravel.RegroupTo`,
      behind a loading screen; not across a gate either).
    - Tests: `tests/restrictions_test.cpp` (the reasons, what is to watch,
      the holds; who watches: played in a tier 2 scene and a ride along,
      each of (a) to (e), back at once when it ends, a moment not shared,
      private, apart, left, lifted; a ride that leaves without the guest;
      the list's verdicts in the reasons), `tests/moments_test.cpp` (keys,
      lines, which entry decides, the shipped `exceptions.txt`),
      `tests/referee_test.cpp` (a moment and
      a moment to watch are the host's word, spectating a guest's),
      `tests/presence_test.cpp`; mock player story verb `moment on [watch]
[TIER]|off` (with `camera on`, whose views go out in a scene, a moment
      or neither, as a watched host's); scenarios `spectate-guest` (a tier 2
      walk and talk played, a tier 5 cutscene and a dive watched),
      `spectate-leave`, `spectate-host`, `spectate-ride` (mock host
      `--mode drive --drive-radius 35`: a moment's ride leaving the guest),
      `spectate-missing`; `tools/game.sh cmd story spectate
report` (state: the host's reasons and whether to watch, whether we
      share the moment, why we watch), `story spectate on|off` (host: a test
      moment, one to watch; guest: watching allowed, or off for the
      session), `story spectate parts` (the host's puppet's meshes, the head
      ones marked), `story spectate missing on|off` (guest: as if its game
      could not load the host's prefabs), `story moments` (host: its scene,
      running phases, tracked path and the list's verdict), `story moments
test watch|play|off`.
  - _Johnny, Songbird, takeovers_ (`research/coop-quests-design.md` §2.11):
    Johnny and Songbird are NPCs of the host's world, so a guest near the
    host sees them as proxies where the host does. Johnny's relic glitches
    and Songbird's glitch effects on the host's V (`StoryEffect`) go onto a
    guest's V within 30 m while they last. Songbird's calls keep their own
    widget. The host playing as Johnny (`isReplacer`) or in a braindance
    counts as a cinematic for the holds and the offer, with a notice. A
    player as Johnny in place shows Johnny's body to the others (since
    0.4.0, [`elsewhere.md`](elsewhere.md)); one taken into one of Johnny's
    memories is elsewhere, its body kept as other worlds keep it.
  - _Private scenes_ (`engine/scenes.cpp`, design §2.12): each game
    classifies the scene it plays from the scene resource's category tag
    and actors: Minor (chats, open-world and minor one-to-one scenes),
    Romance (an `actor … private` partner of `exceptions.txt`, named by a
    word of the scene actor's name, `listen::NamesActor`: `driver_01` is
    not `river`; alone with V: in a side, minor or other quest's scene, or an open-world one),
    Marked (a `scene … private` line). Romance and Marked are private: the
    others' puppets near that player fade out, and the others see the
    player "busy", standing where the scene began and idling on its own
    animation graph (no pose sent), with no hold or offer. A Minor scene is
    not private since 2026-11-29: the players near **listen in** on it,
    whichever game plays it ([`scene-replay.md`](scene-replay.md) §14).
    `scene_privacy = on` by default; it installs the quest node hook in
    observe mode on every game.
  - _Rewards_: the host's `OnRewardEvent` goes to the guests that took part
    (within 150 m of the host as the quest moved or completed;
    `story::Participation`); each guest gives its own V the reward
    (`RPGManager.GiveReward`) once, and keeps it in a persistent ledger so
    its own story pays nothing again for it.
  - _Scene replay_ (the scene's actors, voices and Johnny for a guest; `scene_replay = on`): [`scene-replay.md`](scene-replay.md).
  - _Whose phases wait_ (`quest-carryover.md`, "Whose gig is it"): the
    freeze holds the phases this game does not own. Story phases are the
    host's for the whole session. A gig's phase (one under a `phase … gig`
    resource of `exceptions.txt`, until spike C2 gives a better test) waits while
    the guest is grouped with the host and runs while it is apart, when
    the gig signals held meanwhile are given back. **Always grouped
    today** (`TandemStorySystem.SetApart` is for the regions work; the
    test commands `quest apart` / `quest grouped` flip it), so nothing
    changes yet. Apart, the journal mirror leaves the guest's own gig
    entries alone and does not show the host's (going apart gives them
    back as they were, checked as on leaving; grouped again, the host's
    come back as last heard and every own gig entry is hidden again: the
    log counts those given back, hidden again, new while apart and
    cleared meanwhile by the guest's game, which `story-gigs-apart`
    checks). A gig's quest our journal sees succeed apart (not one given
    back as it was) is our own gig done: noted in the ledger and set done
    at home (`OwnContent.reds`; `quest-carryover.md`, "A guest's own
    content at home"). Apart, one phone, one call: the host's call waits while the
    guest's own is up, and the guest's own waits (retried every 5 s)
    while the host's is on its phone. Grouped, as before.
    `tools/game.sh cmd quest trace on` logs every phase met (its chain of
    resources) and every journal node in it: the spike's tool.
  - _Session items_ (decided 2026-11-19): the host's quest props (tag
    `Quest`, keycards) that come into a guest's inventory are noted (a
    persistent list) and removed at the top of its leave, whether it chose
    to go or the host vanished, or at the next load of a save that holds
    the list. Iconics and rewards stay.
  - _Quest interactions_ (`scripts/tandem/Interact.reds`,
    `core/include/tandem/interact.hpp`, `plugin/src/engine/casts.cpp`;
    engine facts §13.65; built 2026-11-19, nothing run in game). The quest
    runs on the host and a grouped guest's own story waits, so a guest's V
    using an object of the host's world (a quest switch, an objective item,
    a quest container, the terminal an objective needs, a personal link)
    changed its own copy only, and the host's quest did not move. Now the
    guest asks and the host's game decides. **No list of quests or objects:
    one rule, read from each game's own data at run time.**
    - _Whose object it is_: the existing rules. Grouped
      (`TandemStorySystem.Grouped()`; the regions' leader rule when it
      merges), an entity placed in the world (`EntityID.IsStatic`: the same
      id in every game, as devices are named) is the host's. Anything else
      is the guest's own: its spawned things, and **everything while apart**
      (its own gigs, `quest-carryover.md` decision 6): nothing is asked, its
      game does it as solo. Characters are not asked about at all: a talk
      is a scene's choice (the host's hub, `Dialogue.reds`, the host picks;
      a side character's conversation with a guest is its own: one that
      is a quest's never starts, `conversations::KindOf`),
      a takedown the combat path's.
    - _The question_ (`QuestInteract`, appended, a story message; guest to
      host, the answer to that guest alone, never relayed): the object's
      static id, the choice (a device action's class and its action name;
      for loot the loot action and the item's record), the interaction
      layer, the guest's V's position and the time (host clock). Caught at
      the two places every interaction of this kind goes through:
      `Device.ExecuteAction(action, executor)` (prompts and screens alike)
      and `Inventory.OnInteractionUsed` (an item taken from a placed
      container or lying in the world: asked only for a quest prop, tag
      `Quest` or a keycard; other loot is its list's, `loot.md`).
    - _What the guest's own copy does meanwhile_: it does it at once, for
      feel (the press, the pick-up), because every local effect on the
      host's objects is mirrored state the host's word overrides (devices),
      claimed (loot), or deduplicated (quest props, `loot.md`). A
      device's change is not said meanwhile (`TandemDevices.Hold`): if the
      host performs it, the host's V's doing is the device's state (a toggle
      is never applied twice); if not, it is asked of the host the usual
      way. **The one exception: a choice that casts the doer** (the guest's
      own game runs the same check as the host's, below): not run here, the
      host is asked first.
    - _The host's verdict_ (`Interact.reds` `Judge`, in this order):
      missing (its game has no such object loaded, or no such choice for
      its V now) → too far (the reach check, below) → **local** when its
      copy is nothing of its quest (`GameObject.IsQuest()`, the game's own
      quest mark a quest sets on the object; for loot, the item is not a
      quest prop): the guest's copy is the whole of it → **host only** when
      the object is in a scene now (`SceneSystemInterface.IsEntityInScene`)
      or the action casts its doer (`TandemStory.ActionCasts`, below): the
      guest's prompt shows greyed with "NAME must do this" and it watches
      the host do it through scene replay → busy when the host's V is in a
      workspot or a lore animation → **performed**: its own V does the same
      action on its own copy with the game's own interaction code
      (`Device.ExecuteAction` with the action found among the device's own
      actions for its V by class and name; loot: `TransactionSystem.TakeItem`
      or `TransferItem` of the quest prop into its V), so quests, facts and
      loot move exactly as if its V had done it. The device record names the
      guest as the doer (`TandemDevices.PerformedFor`: `DeviceState.by`).
      What it did comes back through the existing sync: device state, the
      quest prop shared (`loot.md`), the journal.
    - _Casting the doer, read from the game's data_ (`engine/casts.cpp`,
      §13.65): a device action reaches the device's entity as an event, and
      the entity's own callback for that event's class is where the game
      puts the doer in a workspot. The plugin finds those callbacks by the
      class's event listeners (and by their parameter type) on the entity's
      class chain and its state's, follows the functions they call (5
      levels, 400 functions at most) through the compiled bytecode the game
      holds, and answers yes when one of them calls the workspot system's
      `PlayInDevice` / `PlayInDeviceSimple` or the device's `EnterWorkspot`
      / `EnterWorkspotWithIK`: a personal-link jack-in, a computer's
      engineering spot, a turret taken apart, a door forced with V's own
      hands. Cached per (entity class, action class). Unknown (the layout is
      not as measured, a class not found) counts as casting: the host does
      it, and nothing of the host's V is moved by a guess.
    - _Known for the session_ (`interact::Known`, on both sides): the
      verdicts that say what a choice is (performed, host only, local), per
      (object, choice kind). A known host-only or local choice is answered
      at once by the guest's own endpoint (never asked again), and by the
      host's without its game for another guest; a performed one is done by
      the host's game each time (a switch flips twice). A known host-only
      device prompt is greyed before it is pressed
      (`ScriptableDeviceComponentPS.FinalizeGetActions`:
      `SetInactiveWithReason`). The rest (taken, too far, missing, busy) is
      of the moment and asked again.
    - _The safety valve_: the `interact … host` and `interact … allow`
      lines of `exceptions.txt`, TweakDB records of objects (host only always;
      the host always does it, even unmarked or casting). **Empty by
      default, and they should stay empty**: an entry means the generic
      rule missed something, which is a bug to report.
      `quest_interact = off` turns the whole path off (a guest's use stays
      in its own world).
    - _Edge cases, decided_:
      - two players at one object: **first come, first served**, as the
        devices' Ledger (`interact::Referee`): a question is the object's
        while the host's game has it, and a performed use holds it 2 s; the
        second player is told "someone else got there first", and its copy
        is put right by the device record;
      - a guest vanishing mid-request: its questions and holds go with it
        (`Endpoint::RemovePlayer`); an answer the host's game gives later is
        sent nowhere and nothing is learnt from it; what the host's V
        already did stays done (the world's, as for a device);
      - the host vanishing, or its game silent: a question with no answer in
        3 s is the guest's own, as solo (a held casting choice is then run on
        its own copy; a held device change is asked of the host the usual
        way); the session's end settles every question the same way;
      - too far: the guest's word on where its V stood is believed within
        2 m of the host's own track of that V (its states, rewound to the
        moment it chose: the time it says, bounded by netcode's 400 ms
        rewind), else the track is used; the object must be within 4 m of it
        (`interact::CheckReach`, the lag compensation of `lagcomp.hpp`);
      - **an interaction that needs an item or a skill the guest has and the
        host's V lacks**: the guest is the doer, so its own game's checks
        count: its prompt was not "check failed" (the flag
        `kInteractChecked`), and the host's V does the action without being
        checked again (the action is executed directly, not through the
        choice's check). The item itself is the session's anyway: the quest
        props a guest holds came from the host's world and are on the host's
        V too (`loot.md`); a quest prop from the guest's own story could open
        a host's quest object early, which is accepted (the same key in two
        worlds is the same quest's key).
    - Tests: `tests/interact_test.cpp` (the known verdicts, first come, the
      reach, the message; over loopback: performed each time, host only and
      local known for the session, two guests at one object, a guest
      vanishing mid-request, a guest never answers nor hears another's),
      `tests/protocol_test.cpp`, `tests/referee_test.cpp` (a guest asks, the
      host answers that guest alone), `tests/peer_interact.sh`; mock player
      `--interact ENTITY:CHOICE[:DETAIL][@S]` (a guest's use) and
      `--interact-answer performed|host-only|local|missing|busy|too-far|none`
      (a host's verdict; local by default: it has no world); scenarios
      `interact-guest-pickup`, `interact-guest-hostonly`,
      `interact-apart-own-gig`; `tools/game.sh cmd story interact` (counts),
      `story interact look [device [KIND]]`, `story interact use [device
[KIND]]` (the nearest followed device of that kind, `door` at
      v-door, whose flat screen stands nearer).
  - _Quest prefabs_ (`scripts/tandem/StoryWorld.reds`,
    `plugin/src/engine/prefabs.cpp`, `core/include/tandem/prefabs.hpp`;
    engine facts §13.111; built 2026-11-21; `prefabs-guest`,
    `prefabs-host` pass against the mock player, real interiors on two
    games not run). The
    interiors and props a quest phase streams in (The Pickup's All Foods
    plant, The Heist's Konpeki Plaza) exist only in a game whose quest runs
    that phase: a guest's own quests never do, so the host walked into
    geometry the guest's world lacked.
    - _The host_ reads once a second which prefabs its quests have on (the
      quests system's prefab handler: mode ForceLoad) and sends the set
      when it changes, as `WorldPrefabs` (appended, protocol 10; their world node refs,
      sorted, `kMaxWorldPrefabs` (4096) at most, more than every
      quest phase of 2.51 names together (3230; 256 until protocol 58, a real
      host at the bound all its session, 2027-01-01: fallback `host prefabs cut`); a story message: kept for late joiners, in the
      story digest, an explicit "none" in a story resync). Its own copy is
      never changed.
    - _A guest in the host's world_ (`TandemWorldOverlay.Overlay`, apart too:
      one world for all; before 2027-01-02, and with `host_world = off`, only
      while `TandemStorySystem.Grouped()`) turns
      the same ones on in its own world, the engine's way (the handler's
      `SetMode`, under its lock, as a phase does), and remembers which it
      turned on (`prefabs::Mirror`). It turns those off: when the
      host's set drops one, when the host's world is no more here, when the
      session ends or the
      host vanishes (`GuestLeave`, before its journal goes back; "Saves"),
      whatever its read of their mode then (one read as off is set off
      again; a leave that cannot reach the handler says so). One already on (its own quest's)
      is left on; one its own quest
      asked for meanwhile is left on and no longer ours; one its own quest
      turned off while the host still has it is put on again. The devices
      inside are placed ones (static ids): the host's word reaches them as
      they stream in and the leave puts them back (`devices.md`); its NPCs
      are the host's quest spawns, shown as proxies.
    - _Its own story's_ (2027-01-02, not run in game): a prefab that only
      story phases stream in (607 of 3230, `hostworld::StoryPrefabs`), on in
      the guest's world by its own frozen story and not in the host's set, goes
      off once the guest's V stands with the host's (within 15 m, no travel to it
      under way: one that joined from a save inside a quest's interior stood in
      it), stays off, and comes back
      when the host's set has it or the guest's world does (`Mirror::Put`).
      Nothing goes off on a set at the bound.
    - _The layout check_ (once: RTTI sizes of the quests system, the
      handler, its entry and the streaming system; the classes of the
      objects at the measured places): on a mismatch nothing is read or
      set, the log says why, and a guest near the host (150 m) while the
      host's quests have prefabs on is told once per set that its game
      cannot load them ("follow them, or watch through their eyes when the
      story allows": `Prefabs-Missing`).
    - `tandem.ini` `quest_prefabs = off`: a guest loads none (the host
      sends them anyway).
    - Tests: `tests/prefabs_test.cpp` (the mirror, the record, both
      messages over loopback), `tests/protocol_test.cpp`,
      `tests/referee_test.cpp` (the host's world only); mock player
      `--prefabs REF[,REF]` and the story verb `prefabs`; scenarios
      `prefabs-guest`, `prefabs-many` (600 at once; not run), `prefabs-host`; `tools/game.sh cmd story prefabs`.
  - _Story gates_ (`StoryWorld.reds`, `core/include/tandem/prefabs.hpp`
    `gates::`; engine facts §13.112; built 2026-11-21; `gates-guest` passes
    against the mock player, two games not run). A
    guest earlier in the story than the host is kept where the host walks:
    the Watson lockdown (Act 1 and Playing for Time: fact `q101_done`) and
    Dogtown's gate (fact `ep1_side_content`). Each game sends its own gates
    and which side its V is on (its district: in Watson, in Dogtown) as
    `StoryGates` (appended, protocol 10; on every change; the host stamps a guest's,
    passes it on and keeps every player's for late joiners).
    - _At the join_ (`gates::Behind`), both players are told in words what
      the host's story has open and the guest's keeps closed, the lockdown
      first: the guest "… has lifted the Watson lockdown, yours has not …
      ride in NAME's car", the host "… is still in the Watson lockdown …
      pick them up in your car" (`Gates-WatsonBehind`,
      `Gates-WatsonBehindHost`, `Gates-DogtownBehind`,
      `Gates-DogtownBehindHost`). Since the host's world (below) these
      notices and the ride are the fallback: they speak only while the
      overlay is off.
    - _In play_ (`gates::Watcher`): a guest grouped with the host, on the
      closed side (in Watson under its lockdown; outside Dogtown with its
      gate shut) while the host is past it and within 250 m (it just
      crossed where the guest stands), is told once per crossing to ride in
      the host's car (`Gates-WatsonMet`, `Gates-DogtownMet`): the guest's
      seat in the host's copy carries it across, as any ride does. Never a
      teleport through. Spectating across a gate is not offered: the host
      sends its view only in a scripted moment, and the spectator's carry
      would leave its V past the barrier.
    - Tests: `tests/prefabs_test.cpp`; mock player `--gates N`; scenario
      `gates-guest`; `tools/game.sh cmd story gates`.
  - _Open-world activities_ (`OpenWorld.reds`, `core/include/tandem/
openworld.hpp`, `engine/mappins.cpp`, the freeze's activity class in
    `engine/quests.cpp`; engine facts §13.167; built 2026-11-28, not run in
    game). The NCPD scanner's activities (hustles, reported crimes, gang
    watches, outposts, hidden stashes: the pins the game's own minimap
    calls `IsNcpdScanner`) belong to **the world whose game leads where the
    players stand** (`regions.md` §9): the host's while a guest is grouped
    with it (`TandemRegions.Leader()` is not the guest; the story's own
    `quest apart` test switch counts too), a guest's own apart or leading
    (`openworld::LeadOf`, `TandemStory.ActivitiesLead`; the credit below:
    `openworld::Credited`, `OwnState`; tested in `tests/openworld_test.cpp`).
    One owner, as the quests: the host's game runs the activity, its scene
    and its NPCs (shared as proxies, `regions.md`), and decides when it is
    done; a grouped guest's game neither starts nor finishes one.
    - _Dogtown_ (decided by the user 2026-12-06: Phantom Liberty's open
      world follows the city's rules; engine facts §13.168): its quest
      phases are classed as the city's twins (`openworld::ClassOf`, the
      `phase` lines of `exceptions.txt` the freeze reads). Running on
      a frozen guest, as the city's communities, vendors and fixers: its
      communities (`ep1_community`), vendors (`ep1_vendors`), Mr. Hands'
      calls and scenes (`mr_hands_fixers_loop`,
      `mr_hands_new_scenes_activators`), its open world's fixes and its gate
      (`combat_zone_gate`, which the host's world facts open). Following
      the leader, as the NCPD scanner's: its sandbox activities (the
      airdrops, El Capitan's car deliveries, its bounties and gang watches:
      `ep1_sandbox_activities`) and its world encounters
      (`ep1_world_encounters`). Waiting, as the city's street stories,
      street events and story: Mr. Hands' gigs (`ep1_street_stories`), its
      dynamic events, convoys and drones, mini and world stories. Their
      root, `ep1_open_world`, is a story phase's child (as the open world
      it would run its activities as the open world) and a **router**,
      found by rule, no phase named (the user, 2026-12-06: an expansion's
      are found the same way; it replaced the list `openworld::kRouterPhases`
      and the tool's `ROUTER_GATES`, #647): a phase otherwise the story's whose root
      graph, read through RTTI as the freeze first meets it
      (`graphGraphResource.graph`, `graphGraphDefinition.nodes`), holds
      only gating nodes (`story::kGatingNodes`: flow, conditions and pauses,
      hubs, phase starts, world toggles; no journal, phone, pin, fact,
      scene, spawner, event or manager) and starts a phase that is not the
      story's (`story::Router`). Its own gating nodes run on a guest (its
      pauses on world facts, hubs, its world toggles, and the inline
      phases whose graph also only gates: the boundaries; the stadium's
      crowds and the data terminals, a spawner and an event, wait), and
      each phase node starting a phase resource is that phase's class
      (`story::RouterNode`, as `story::StartedPhase` makes a story phase's;
      no list: the story's, it waits). The same rule finds others in the
      2.50 data (`open_world_content`, the bugfixing roots, Dogtown's quest
      community): their gating runs and their listed children start. It
      starts the community and the gate at once,
      behind Dogtown's unfreezing trigger; the vendors, world encounters,
      sandbox activities (and its mini and world stories, the vehicle
      metaquest) on `ep1_active >= 1`; Mr. Hands' gigs (with his loop),
      the sandbox activities, dynamic events, convoys and drones on
      `ep1_side_content >= 1` (research `engine/story.md` §13.168). Both
      facts are the host's world's on a guest (the catalogue, "The host's
      world"; `ep1_active` added by the tool's router-gate rule), so a
      guest whose own Dogtown is shut, in the host's world whose Dogtown is
      open, has the gates open as the host has them: its vendors run, its
      gigs and activities start where its world leads (grouped under the
      host, they wait and the host's game runs them; apart, ours). Without
      the host's world (`host_world = off`, or no host's word yet) its own
      facts decide, as vanilla. Before (2026-12-06), the router's nodes
      were refused as the story's: as V entered Dogtown its community and
      gate never ran (`openworld-dogtown`), then nothing behind the gates
      did (`openworld-dogtown-host`). Before that, every
      Dogtown phase was a story phase on a guest: all of Dogtown's open
      world waited for the whole session, apart too. Its pins: a world
      encounter's (`Zzz12_WorldEncounterVariant`) and every pin of the
      journal's `sandbox_activities` folder but the repeating drops' and
      deliveries' are activity pins (`openworld::IsActivityPin`, the folder
      read the game's way, `JournalManager.GetEntry` of the pin's hash and
      `GetParentEntry`), in the host's done set and mirrored as below.
    - _The host's word_: every 3 s the host reads its activity pins (all of
      them every 30 s, `MappinSystem.GetAllMappins`) and sends the ones in
      `CompletedPhase` by their journal path hash (static, the same in
      every game) as `OpenWorldDone` (appended, protocol 27; the whole set
      on every change, sorted; a story message, so kept for late joiners,
      in the story digest, whole in a resync once said; the first word,
      empty too, is news: a guest shows nothing of the host's world before
      it).
    - _A grouped guest_: its own activity phases wait, as its gigs do (the
      freeze's third class, `SetActivitiesGrouped`: held signals given back
      in order when its world leads again), so its game never sets an
      activity's scene again where the host's has finished it. While the
      host leads (not a third player holding its region: known limits,
      below), each of its pins shows the host's state (`openworld::Mirror`): done there, done;
      done in its own save and open there, discovered (the host's game runs
      it); else its own. The phase is set the engine's way
      (`TandemStory.SetPoiPhase`, the game's own `PointOfInterestMappin`
      setter by hash: it writes the phase into its system's saved
      point-of-interest state, untracks a pin set done, and the map and
      minimap redraw it themselves, §13.167) and read back: one that does not take is the fallback `activity not marked`,
      the setter missing the state `activity marks` (`degradations.md`).
      The pins the guest set remember their own phase and are the only ones
      put back: when the host's state matches theirs again, when the guest
      goes apart, at the leave (`GuestLeave`, after its journal goes back,
      whose entries the engine's pins follow, and before saving unlocks;
      for 9 s after it, as after going apart, a pin moved again, scanned
      afresh, is set back once more and said). A pin its own game puts back
      (streamed in again) is set again. A pin the player tracked when it
      was set done (the setter untracks it) is tracked again after its
      put-back, at the next check (3 s; after a leave, within a second),
      on the pin as the map then has it: the system's own tracker
      (`TandemStory.TrackPin`, `MappinSystem`'s TrackMappin by hash, what
      the world map's track calls, §13.168), read back (`IsPlayerTracked`);
      unless the player has tracked another pin since (theirs wins). One
      that does not take, or is no longer on the map, is the fallback
      `activity untracked`.
    - _Credit_: an activity the host's set gains while the guest is
      grouped and within 150 m of the host's V (the reward rule) is a
      ledger entry, once (`TandemStorySystem.NoteActivity`: tier 2, kind
      unknown, keyed by the pin's hash; `own` 3 when its own save has it
      done). Its money and XP come by the reward rule, as any of the
      host's rewards (`QuestReward`, paid once).
    - _The guest's save_ (decided 2026-11-28, from the user's tier-1-only
      decision of 2026-11-21, `quest-carryover.md`): **nothing of the
      host's activities is written into a guest's world.** The pins show
      the host's state for the session only, the guest's own activities
      are held, not finished, and every pin is put back before saving
      unlocks (the setter writes the saved state: the put-back is what
      keeps it out of the save); a crash leaves nothing (no save in a
      session). A pin the guest tracked is tracked again by the
      put-back. Its own copy
      of an activity done with the host stays playable at home and is
      credited, never paid twice.
    - _The guest's own_ (the user, 2026-12-06; `quest-carryover.md`, "A
      guest's own content at home"; built, not run in game): an activity
      pin our own game completes while our world leads (apart, or leading
      our group) is noted in the ledger (`OwnContent.reds`, from this
      check, before the mirror's steps; never a pin the mirror set), with
      the rewards our own world paid for it; at home, after the trip home,
      it is set done the game's own way (its facts, its pin) and pays
      nothing again.
    - _Known limits_ (weighed 2026-11-28 by what a player notices against
      the cost; each game's own there):
      - An activity community already active in the guest's save spawns
        its people while grouped (held phases do not despawn them), also
        where the host's world has the activity done: an extra fight at a
        spot the pin shows cleared. They are the guest's NPCs, one owner,
        the same on both screens (`regions.md`: twins give way to the
        host's where its world runs the activity too, §3; new spawns in
        the host's region held back, §6). Stopping them needs the
        activity's communities (only Codeware's quest-phase parse knows
        them, not exposed) and a deactivation that writes the save's
        community state, with no faithful way back at the leave:
        costlier and riskier than the fight.
      - Dogtown's airdrops and El Capitan's car deliveries repeat: their
        pins (`Zzz09_CourierSandboxActivityVariant`, no phase of their own,
        §13.168) are never done, so no done set names them. Grouped, the
        host's game runs the drop (its NPCs and vehicles shared as any of
        its NPCs, its reward by the reward rule) while the guest's own
        drops wait. **Where the host's drop is** (built 2026-12-20,
        protocol 55, not run in game): every 10 s the host reads its
        running pins (`openworld::IsRunningPin`: the courier variant in a
        `sandbox_activities` folder, active and visible) and sends each (the active drop's journal entry,
        `sandbox_activities/sa_ep1_3*`) by its journal path hash and position with its done set
        (`OpenWorldDone.active`, at most 8, one way: `openworld::ActiveOf`);
        a guest whose map shows the host's world (`Mirror::Active`, the
        mirror's own `mirrored`) marks each as "NAME's activity"
        (`OpenWorld-HostRunning`, the host's colour, `TandemComms
.PlaceMarker`), unmarked when the host's drop ends, apart, or at
        the leave (`openworld-dogtown` notes the lines). Whether the host's
        crate shows and opens on the guest is not known (its quest's prefab
        and loot).
      - A third player holding its region leads a world that sends no
        word: a guest grouped under it keeps its own pins. Two-player
        sessions never meet it, and with three it lasts only while that
        player's gig runs.
      - The other open-world content (gigs: "Whose gig is it",
        `quest-carryover.md`) is not in this class.
    - Tests: `tests/openworld_test.cpp` (the host's set, the mirror, the
      record, the message over loopback), `tests/protocol_test.cpp`,
      `tests/referee_test.cpp` (the host's world only); mock player
      `--activities HASH[,HASH]|off` (`--activities-at S`,
      `--activities-then SET --activities-then-at S`) and the story verb
      `activities`; scenarios `openworld-guest`, `openworld-host`,
      `openworld-track` (a tracked pin untracked while it shows done,
      tracked again apart and at the leave), `openworld-dogtown` (Dogtown's
      roots met by a frozen guest as classed, its pins counted, not run),
      `openworld-dogtown-host` (its gates opened by the host's world: Mr.
      Hands' gigs and the sandbox wait grouped, run apart; not run);
      `tools/game.sh cmd story
activities`, `cmd story activity open|done|MARKER|track
MARKER|untrack`.
  - Verified against the mock player (`coverage.md`, regression set): the
    story, privacy, restriction, spectate, interaction, prefab, gate,
    dialogue-mark and open-world scenarios of this page. Not yet verified
    in game: `openworld-dogtown`, `openworld-dogtown-host`.

## Story probes

`tools/scenarios/story-probe-*.sh` (two games, `TANDEM_PARTNER`): the story
checked without playing a mission. Our game hosts and drives its own quest
systems by test command (`story call`, `story line`, `story hub`, `story
reward`), the partner is a real guest, and each step is read back from the
partner's own game: its call ringing and ending, the subtitle shown, the hub
drawn and closed (a screenshot of each screen), the reward given (its money
read before and after), its story frozen and its save locked.

- `story-probe-pair`: a phone call, a line, a dialogue hub, a reward.
- Not reached by a probe: a real cinematic's camera and cast (the scene
  replay's own scenarios, against a recorded session), a vehicle scene, a
  gated area's notice (`gates-guest`, mock), a quest item and a journal
  entry of a real quest (`story-session-items`, mock), a mission's branch.

## The host's world

**The rule** (the user, 2026-11-29, for 0.2.0): a guest that joins is in
the host's world, as in other co-op games (Borderlands, Baldur's Gate 3,
Dying Light, Far Cry, Diablo): grouped or apart, its game shows the
host's areas, gates and story NPCs, not its own story's. On every way out
(leave, disconnect, the host quitting or vanishing, a crash) it goes home:
its own save is loaded behind the game's loading screen, and its V
keeps what it earned (tier 1, `quest-carryover.md`). The host's story
progress never enters the guest's save. Designed 2026-11-29, built in steps (`hostworld.hpp`,
`HostWorld.reds`); not run in game.

### What decides the world a guest sees (engine facts §13.191)

- **Quest nodes, not facts.** A phase sets the world by its nodes:
  community entries and spawners (`questCommunityTemplate_NodeType`),
  world nodes shown or hidden, prefab variants, devices, phase prefabs.
  Facts are the graphs' memory and conditions. A guest's story phases are
  frozen (`ExecuteNode` refused, "Inside the plugin"), so they never act
  on any fact: setting the host's story facts changes nothing the story
  owns, and none can fire a frozen phase (a phase the woken open world
  starts under a story one is frozen as it is met: the log's `freezing
story phase`). The signals the freeze holds are never given back on the
  way home: the leave drops them (`TandemStory.FreezeDrop`, its count
  logged) before our own save loads, so none runs on the host's facts.
- **The open world reads the story's progress.** The phases a frozen
  guest keeps running (`phase … world` of `exceptions.txt`: the city's and Dogtown's
  communities, vendors and fixers, Dogtown's gate; "Open-world
  activities") read facts the story writes and build the city from them.
  The catalogue counts every phase under `base\open_world\` and
  `ep1\openworld\` as running, more than the freeze keeps: the metro, the
  radio, Watson's roadblocks and the street stories are under
  `open_world_content`, which is in no list, and wait on a guest like the
  story (a guest's `quest: freezing story phase` lines in the scenarios'
  logs name `santo_domingo_metro`, the street stories' and the city's
  combat events' resources), so
  the facts they read change nothing there. 376 such facts are the
  **world-visible facts**, classified from the game data
  (`tools/archive/worldstate.py`, its catalogue
  `core/src/host_world_catalog.inc`): written by a story phase, read by a
  running one, written by none (test phases aside), and none of a V's
  (lifepath, body, Johnny, police heat, phone, codex, romance), an
  install's or a save's; plus the **router gates**: the facts a router's
  own conditions read (the tool's `router_of`, its `GATING_NODES`
  mirroring `story::kGatingNodes`; a router outside the freeze's own
  open-world phases that starts one under them), written by a story
  phase and by no open-world phase but those the running set holds only
  through a `.quest`'s imports (`ep1\openworld\ep1_open_world.quest`, a
  game start's root, imports Phantom Liberty's whole story: so
  `ep1_active`, which `mq303` also writes, a story phase on a guest). On
  2.50 they add four: `ep1_active`, `air_traffic_off`, `q302_done`,
  `sts_loop_start`. The Watson
  lockdown is one (`watson_prolog_lock`, the roadblock variants and the
  metro), Dogtown's gate is three (`ep1_side_content`,
  `q304_block_dogtown_gate`, `q304_done`), its open world's two
  (`ep1_active`, `ep1_side_content`: "Open-world activities", Dogtown).
  `ep1_installed` is the install's own: every game has Phantom Liberty.
- **The story's own people**: 4,296 community entries that only story
  phases switch (Jackie at Misty's, a quest's crowd). On a guest they stay
  as its own story last set them, in its save.
- **The story's own world nodes and variants** (633 and 2,219, 2,216
  named outside their phase's prefab): state in `questWorldStateSystem`
  (§13.193), read by the plugin behind its layout check
  (`engine/worldstate.cpp`, feature `world nodes`).

### The overlay

Host to guests, as `HostWorld` (appended, protocol 31; a story message:
kept for late joiners, in the story digest, whole in a resync once said
(never a "none" before: the guest would count it said); host only, referee `authority.host-only`):

- the **world facts**: every catalogue fact's value, by catalogue index
  (`hostworld::Facts`, read with `QuestsSystem.GetFact` once a second, 40
  a tick; sent whole on any change, at most once a second);
- the **story's community entries** active in the host's world, by
  catalogue index (`hostworld::Entries`; Codeware's
  `WorldStateSystem.GetCommunity(ref).GetEntries()`, `IsActive`, 64
  entries a tick at ten ticks a second, the whole catalogue in some 7 s);
  with the phase when the entry names exactly one and it is one of the
  catalogue's. A community the host's world does not find now is not said
  off: its last word stands (never found: off) (pass-2 review,
  2026-12-14: whether Codeware's `GetCommunity` finds one out of reach is
  not settled offline).
- `catalogue`: the catalogue's hash; a guest whose catalogue differs
  (another build) applies none of it (degradation `host world`).

And as `HostWorldNodes` (appended, protocol 33; a story message as
`HostWorld`, host only): the **story's world nodes** and **prefab
variants** the host's quests have set, each with its state (shown or
hidden), by catalogue index (`hostworld::Nodes`, `Variants`), read from
`questWorldStateSystem` once a second; one not named was never set by a
quest (the world data's own state). Both games resolve the catalogue's
refs once a load (`ResolveNodeRef` from the root, 64 a tick:
`hostworld::Keys`), and key their state by them.

A guest (grouped or apart: the host's world is everywhere) applies them
the engine's way and the game does the rest:

1. **Facts**: `SetFact` for each that differs. Its own running phases
   wake and rebuild the host's world: the roadblocks go, Dogtown's gate
   opens, the vendors and characters the host's story set out appear.
   Reapplied when its own game writes one back (read once a second).
2. **Entries**: `ActivateCommunity` (and `SetCommunityPhase`) where the
   host's is active, `DeactivateCommunity` where its own is and the
   host's is not: the guest's own story NPCs that the host's world no
   longer has (dead, moved on) despawn, and the host's appear where its
   story put them. One that does not take is the fallback `host entry`
   (no such community here: tried again 30 s later, said once a session;
   until 2026-12-14 never again in the session).
   Asked the way the game's own quest nodes ask (`People.reds`,
   `engine/communities.cpp`): queued for the community system's own pass. An
   entry is not switched off before our V's eyes: it waits while anyone of its
   community stands within 40 m of our V or in its picture
   (`own::PeopleGo`; the fallback `host entry`, said once a session); at most
   one entry changes every 0.25 s. Until 2026-12-27 Codeware's calls did it,
   which run that pass beside the system's own: with people out a job thread
   read a stub gone (the 2026-11-29 crash, §13.191: `hostworld-leave` and
   `hostworld-crash` in 2 of 5 runs), so any entry whose engine ids were not
   empty waited, and those stay with every body gone: some never went off. The
   session's end says how many were asked, off, on and waiting (`host world:
story entries of this session`). Not run in game since.
   Since 2027-01-02 (not run in game): an entry the host's world never had on
   is the guest's own story's (only story phases switch these, no gig): its
   people go at once, in sight too, while its V is within 100 m of the host's
   (`Overlay::GoesNow`); apart (the host may only not find it from there), and
   one the host's world had, they wait as above. One entry changes every 0.1 s at most, and the
   host says none before it has looked at each once (some 8 s). The
   catalogue has the 735 population spawners only the story switches as well
   (one NPC or car each: `TANDEM_WORLD_SPAWNER`): a guest switches its own
   off where the host's is off, never on (the host's body is there by its
   proxy); one the host's world does not find is said on, so the guest's stays.
   `host_entries = off` (tandem.ini, the chosen state `host entries`,
   said from the world's start) sets the facts alone:
   `hostworld-crash-facts` tells the entries' part of a crash from the
   facts'.
3. **NPCs** (`regions.md`): those entries' people are the guest's own
   spawns, owned by its game where it runs the area (apart), and twins
   near the host (§3: the host's give way to no one, the guest's copy
   gives way to the host's); the death ledger keeps the session's dead out
   of every game's world (§14). A placed NPC the host's story killed is
   gone from the guest's world by its entry, not only hidden.
4. **Quest prefabs**: the host's, apart too, and none of the guest's own
   story's ("Quest prefabs").
5. **World nodes and variants** (`HostWorldNodes`): the guest reads its
   own `questWorldStateSystem` once a second and switches each node or
   variant whose state differs from the host's said one, the engine's
   way: Codeware's `ToggleNode` / `ToggleVariant` execute the
   `questShowWorldNode` / `questTogglePrefabVariant` node a quest would,
   which the quest freeze lets through (between `TogglePass(true)` and
   `(false)`, on the game thread, those two node types only:
   `engine::PassWorldToggles`). At most four switches a tick, near our V
   too: the node only queues the change, as when a quest does it before the
   player (§13.660; until 2027-01-02 a node or prefab within 250 m of our V
   waited). One whose ref names nothing in our world is refused, said once
   (the fallback `host world node`). One our own save's story set and the
   host's never did goes back to the state the world data has it in before any
   quest (a variant's `worldStreamingSectorVariant.enabledByDefault`, a node's `isVisibleInGame`:
   `core/src/host_world_defaults.inc`, generated by
   `tools/archive/worlddefaults.py`, asked by `Overlay::Want`): Konpeki
   Plaza's lights are such variants, and a guest past The Heist stood there in
   the dark (2027-01-01; not run in game since). Once there it is left: what a
   gig of our own sets later stays. 72 of the 633 nodes have no known default
   and stay ours (counted, the same fallback); 511 of the 2218 variants have no
   node in the data: nothing to see, nothing done. Our game unreadable (feature `world nodes` off): nothing is
   switched. Most of what a player meets (the roadblocks, the metro's
   blockades, Dogtown) is the open world's, reached through the facts.

**Gates** (`StoryGates`, above): with the overlay on, a guest's
lockdown and Dogtown's gate are the host's, so the gate notices and the
"ride in NAME's car" path are the fallback: neither game says them while
`host_world` is on; with it off they are said as before.

### Stranded at the leave

With the trip home a guest's own save puts its V where that save had it,
whatever it did in the host's world (the user, 2026-11-29: as Borderlands,
BG3, Diablo): nothing is carried, nothing moved after the load. Without it
(`host_world = off`, or no join's save) the guest stays where it stands,
which may be where its own story has nothing: past a gate its story keeps
shut (in Dogtown, out of Watson in the lockdown: ridden there in the host's
car) or in a host's quest prefab our world dropped at the leave (a second
after, no ground traced under it, `Static` or `Terrain`, and its movement
not standing: `gates::Grounded`). Then (`StoryWorld.StrandTick`, core
`gates::Stranded` and `gates::Back`, `tests/prefabs_test.cpp`) it goes back
behind the fast travel's loading screen to where it joined from (kept at
the join; within 40 m a plain move: no loading screen comes there and the
screen stayed black), else to the nearest fast-travel point of its own on its open
side (vanilla's fast travel), with one notice (`Strand-Back`); with
neither, the fallback `stranded`. A V on the same sides of the gates as
at its join is never stranded by a gate, and the join spot is taken
whatever the gates say: its own story had it there (a prologue outside
Watson, the Heist; before 2026-12-13 such a guest that joined and left in
place was sent to Watson's nearest point, out of its quest; read offline).
Scenario `strand-dogtown`.

### Going home (`progression.md`, "The trip home")

**One way home** (`story-coop.md`, decision 7; built 2026-12-18, not run
in game): with the trip home, the leave puts nothing back in place: the
journal's entries, its tracked quest, the activity pins and the host's
prefabs are forgotten (`PrefabsForget`, `ActivitiesLift` unapplied), no
stranded step, no restore check (one against a world still the host's
told the player its story was damaged as the save loaded). The in-place
way (the put-backs, `leave`, the gates' notices, `StrandTick`) runs only
for a guest whose world stayed its own, always registered: `tandem.ini`
`host_world = off` as chosen (`host world`, `HostWorld.reds`; the test
roles' until `hostworld-*` pass on two games, allowed by
`tools/scenario.sh`), no join's save as its state (`VRecord.reds`).

The overlay is never put back in place: once the guest's open world has
woken on the host's facts it has moved on (a phase past its pause
condition never returns to it), so no in-memory undo can be proven
complete. Instead the guest's world is never saved in the session, and
every way out loads its own save:

- **at the join**: one save of the guest's own world before anything of
  the host's is applied: a join from in game saves first and joins on the
  game's word (`TandemJoinSave.SaveThenJoin`); a world loaded for this
  join (the co-op menu's) is its own save already; a test game (`saves =
off`) never saves, its disk is its own world. The baseline of its V is
  read once the host's world may apply (`vrecord::Snapshot`);
- **in the session**: no save of the game (the three locks); the V's
  record (`vrecord`: XP per proficiency, money, items gained and lost,
  perks and attributes bought, the ledger) is written to its own file
  beside `tandem.ini` (`vrecord-<stamp>.txt`) every 5 s, whole when the player saves (its save
  keys save the V alone: `progression.md`, "A guest's save in a session"),
  and by the leave itself;
- **any way out**: the record written, then `LoadLastCheckpoint` (the
  join's save); once the world plays, the record's gains are given to the
  V the game's own way (`AddExperience`, items given or taken by their
  record and seed, `BuyNewPerk`, `BuyAttribute`, the ledger), then one
  quick save, whose word applies the record (`progression.md`, "Save
  progression": whose record by the save's own stamps, a join gives what
  waits first). Exiting the game writes the record and exits: it is applied
  at the next load of that V. A crash leaves the last record (at most 5 s
  old): applied the same way;
- the record is applied only to the V it was taken from (its baseline
  must match the loaded V, read each second from 2 s of play: one read on
  its load's first frames held the record in 1 of 5 runs of
  `hostworld-crash-facts`, 2026-11-30); a V still
  unlike it after 10 s of play (`kHomeHeldAfter`) holds it, said with what
  differs (`v record held`, `vrecord::Held` over `vrecord::Mismatch`); a record held is never written
  over (`progression.md`, "The records waiting"). XP per proficiency is
  the curve's XP of each level reached plus the XP into the current one
  (`TandemVRecord.XpOf`; the game's `GetTotalProfExperience` is the whole
  curve's, the same whatever V earned: no XP came home until 2026-11-30).

**Why a crash cannot touch the save**: in a session the guest never saves
its game (three locks, `progress::Leave`; its Home mode never saves and
stays locked until a world loads, `tests/vrecord_test.cpp`; a save the
player asks for writes the record alone, `progress::GuestSaveOf`); the
disk holds the join's save, its own world. The overlay lives in the
running game only. The scenario `hostworld-crash` kills the guest's game
mid-session and reads, after the restart, the facts it wrote down before
the join; `hostworld-save` the same after the player's save.

### What is not overlaid, and why

- **Facts a running phase writes too** (205 of the story's): two writers
  would fight, and the guest's own open world is the one that runs there.
- **A V's own facts** (lifepath, body, Johnny, police, phone and fixers'
  calls, codex, romance): its V's, not the world's.
- **72 world nodes the guest's story set and the host's never did**, whose
  default is in no sector of the world data ("The overlay", 5).
- **A quest's own environment** (`questPlayEnv_NodeType`, 32 nodes: the
  badlands' sandstorms, Mikoshi's sky) and cyberspace's look
  (`questSetCyberspacePostFX_NodeType`, 12 nodes): research §13.660.
- **Devices** keep their own rule (`devices.md`: the host's word near the
  host; its world's state apart is the guest's own).
- **Fired open-world phases** do their own things in the guest's game: a
  fixer's call, a street story's start. They are the guest's world
  reacting to the host's state; the load at the leave drops them.
- **What the record does not carry**: `progression.md`, "Not carried, and
  why". An item's stats and parts, the loadout and the crafting specs come
  home with it (`hostworld-leave`, passed 2026-12-22).

### Safety

- `tandem.ini` `host_world = on|off` (on by default since 2026-11-30, on patch 2.50: the overlay crash of 2026-11-29, a guest dead 2–3 s after the overlay applied at exe+0x22ca442, was gone since #349, none in 26 runs; hostworld-crash-facts 5/5 on 8e5b337e, hostworld-leave 3/3 after #379 and #380, runs before those scenarios' current checks, which `coverage.md` records as not run; on 2.51 not run): off, the guest keeps its own
  world and the old leave steps (`leave`, `progression.md`). The test
  roles (`tools/game.sh role`) set it off, so every other scenario keeps
  its guest in its own world; the `hostworld-*` scenarios turn it on.
- Degradation ids (`degradations.md`): `host world` (state: no save of
  our own world before the join, or it failed), `host entry` (fallback: an
  entry that did not take), `v record held`, `v record failed` (fallbacks
  of the trip home), `world nodes` (state: our `questWorldStateSystem`
  not as on 2.50) and `host world node` (fallback: one not switched, not in
  our world, or ours alone). A catalogue of another build is
  logged and applies nothing.
- Tests: `tests/hostworld_test.cpp` (the catalogue's classification, the
  host's reader, the guest's overlay, the world nodes' keys, message and
  overlay, the record, the messages over loopback, a late joiner), `tests/vrecord_test.cpp` (the record, its
  file, the gains, the baseline match, the leave's Home mode, both ends of
  the trip home); VM glue `tests/scripts/HostWorld.reds` (the world
  nodes said, switched inside the freeze's pass, refused);
  referee (`HostWorld` and `HostWorldNodes` are the host's word, their
  indices in the catalogue).
- Scenarios (`tools/scenarios/hostworld-*.sh`; not yet run in game):
  `hostworld-gates` (two games: the guest's gates' facts read the host's,
  a screenshot of each screen, the guest home by its own save on
  leaving), `hostworld-leave` (the mock host's world the other way round
  from ours: set, then after the host goes our own save loads and each
  fact reads as before the join), `hostworld-crash` (killed mid-session:
  the save loads as before the join, the record waiting on disk given),
  `hostworld-save` (the player's save in the session: the record written
  at once, no game save; killed, the same), `pair-hostworld-nodes` (two games: one
  variant only the story switches put up on the host, a race's road barriers
  in Kabuki, `story world variant REF NAME [show|hide]`: absent from the
  partner's own world, there once it has joined, gone and back before its V's
  eyes, absent again at home; fails
  when nothing was switched).
  `pair-hostworld-people` (two games, not run: a doorman of the guest's own
  story at Lizzie's Bar, put on in its world alone before it joins, gone from
  it once it stands there beside the host).

## Open problems

- **What a guest brings home** (proposal 2026-11-19): `quest-carryover.md`.
  The ledger of what a guest did and earned (`core/src/carryover.cpp`,
  tested) is written; its natives and script, the removal of quest props
  on leave and the join notes are staged there.

- **Scenes for guests.** Replaying the host's quest-scene nodes in a guest's
  game (the campaign fork's approach) is unproven: nodes run outside their
  phase. Alternatives to study: guests follow the scene as spectators of the
  host's camera; or run the same phase on guests with quest progression
  locked to the host.
- **Story decisions** (2026-11-18; design in `research/coop-quests-design.md`):
  the host's game runs the story; a guest's own story is frozen for the
  session (not overwritten), its saves locked, and restored as it was when
  it leaves (the leave steps, `progression.md`). Decided by the user: in dialogues with
  choices **the host picks and guests suggest** (the same native choice hub
  on every screen, each with its own cursor, the host sees suggestions);
  **the host alone answers its calls** (2027-01-02), and anyone can reply to
  a text for all, first wins; a guest far away when the host starts a
  story scene **is offered to join** (a native-looking prompt to regroup:
  `TandemTravel.OfferRegroup(game, guest, 2, title)`, milestone 4's;
  declining leaves it the subtitles and journal); a guest earns a quest's
  rewards when it was near the host (150 m) as the quest completed or
  advanced, **only once**: a quest it was rewarded for in co-op pays
  nothing again when it later plays it in its own save. Decided
  2026-11-19 (`quest-carryover.md`): **a gig belongs to the world of the
  player who starts it** (grouped at the start: the host's, no prompt);
  **a helper's own copy of a gig stays playable at home and pays nothing
  again**; **a guest gives the host's quest props back when it leaves**
  (items tagged `Quest`, keycards; iconics and rewards stay);
  **Phantom Liberty is required for every player**. Decided 2026-11-19
  (the design's proposals accepted): romance and intimate scenes are never
  replayed for guests; a guest that leaves stays where it is
  (`leave = stay`, `progression.md`); subtitles and choices reach guests
  in the host's language (`strings.md`); shards and the codex stay per player; Johnny's
  appearances beside the host are shown to guests later; after the first
  version: scene voice, then quest-only interiors, then solo gigs.
- **Quests together, gigs apart.** A quest or gig finished together rewards
  both: each game gives its own V the rewards (XP, street cred, money,
  items, the fixer's message) by the game's own rules, the guest's game
  told by the host when it completes with them taking part. Players may
  also split up and do gigs on their own (fixer jobs, side gigs, NCPD
  hustles): the game of the player doing it runs that gig's quest and NPCs
  in its region (Region limits) and reports the outcome (gig done, NPCs
  dead, items taken) to the host's record of the world, so it stays one
  world. Main story quests stay the host's, played together. Solo gigs come
  after the first story version if they prove too costly; design in
  `research/coop-quests-design.md`.
