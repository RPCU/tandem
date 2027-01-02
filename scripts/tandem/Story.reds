// Story sync, milestone 6 step 1 (docs/research/coop-quests-design.md).
// The host's game runs the story; a guest's own story waits (the quest
// freeze, plugin/src/engine/quests.cpp), its saving is locked, and the host's
// story is shown through the guest's own systems: journal, tracker and map
// pins (here), phone (Phone.reds), subtitles and choice hubs (Dialogue.reds),
// rewards (here). Leaving puts the guest's journal back as it was.
// Names checked against the 2.50 scripts (final.reds lines in the comments).

public class TandemStoryTick extends DelayCallback {
  public let system: wref<TandemStorySystem>;
  // Its chain: Begin starts a new one, End ends them (TandemSystem's rule).
  public let gen: Int32;

  public func Call() -> Void {
    if IsDefined(this.system) {
      this.system.Tick(this.gen);
    }
  }
}

public class TandemOwnAtHomeTick extends DelayCallback {
  public let system: wref<TandemStorySystem>;

  public func Call() -> Void {
    if IsDefined(this.system) {
      this.system.OwnAtHomeTick();
    }
  }
}

public class TandemStorySystem extends ScriptableSystem {
  private let m_inGame: Bool;
  // The current tick chain (TandemStoryTick.gen), bumped by Begin and End:
  // an End then a Begin within one tick's 0.1 s left the old chain's next
  // tick to find the story in game again, and two chains ran.
  private let m_tickGen: Int32;
  private let m_attachedAt: Float;
  private let m_playing: Bool;
  // A guest whose line is lost, waiting in the host's world (GuestWait).
  private let m_waiting: Bool;
  private let m_you: Uint32;
  private let m_host: Uint32;
  private let m_isHost: Bool;
  // The host's point of no return was told us this session (case 48).
  private let m_noReturnTold: Bool;
  private let m_journal: wref<JournalManager>;
  private let m_phone: ref<TandemPhone>;
  private let m_dialogue: ref<TandemDialogue>;
  // Objectives a guest can read: counters and the tracked pin (Objectives.reds).
  private let m_objectives: ref<TandemObjectives>;
  // The join notes: the host's story mark, ours, the note (JoinNotes.reds).
  private let m_notes: ref<TandemJoinNotes>;
  private let m_scenes: ref<TandemScenes>;
  // Listen in (Listen.reds): our minor conversations for the players near,
  // theirs for us. What our V's scene is to the others: 0 open, 1 listened
  // in, 2 private (TandemStory.ListenShare); whether our V was in one.
  private let m_listen: ref<TandemListen>;
  private let m_share: Int32;
  private let m_wasInScene: Bool;
  // Story restrictions (Restrictions.reds): the host's reported, a guest's
  // worn while in the host's moment.
  private let m_restrictions: ref<TandemRestrictions>;
  private let m_spectate: ref<TandemSpectate>;
  // A guest in the host's story (Company.reds).
  private let m_company: ref<TandemCompany>;
  // The host's quest prefabs in our world, the story's gates (StoryWorld.reds).
  private let m_world: ref<TandemStoryWorld>;
  // The host's open-world activities on our map (OpenWorld.reds).
  private let m_openWorld: ref<TandemOpenWorld>;
  // Our own content done apart in a session, and made to stand at home
  // (OwnContent.reds).
  private let m_own: ref<TandemOwnContent>;
  private let m_hostWorld: ref<TandemHostWorld>;
  private let m_curtain: ref<TandemCurtain>;

  // Host: the journal snapshot is owed (sent once the world plays), and the
  // changes since the last tick, sent together.
  // Every other player's scene tier and story flags as last heard (the
  // party HUD's "in a scene": PartyHud.reds).
  private let m_tierPlayers: array<Uint32>;
  private let m_tiers: array<Int32>;
  private let m_tierFlags: array<Int32>;
  private let m_snapshotOwed: Bool;
  private let m_changedHashes: array<Uint32>;
  private let m_changedStates: array<Int32>;
  private let m_changedNotify: array<Bool>;
  private let m_trackedOwed: Bool;
  // The recorder, solo (recorder_full: RecordStory): our story sent as a
  // host's game sends it, for the recorder alone.
  private let m_recording: Bool;
  private let m_listening: Bool;
  private let m_ourTier: Int32;

  // Guest: saving locked, own quests frozen, and every journal entry the
  // mirror changed with its state before (what leaving puts back).
  private let m_saveLocked: Bool;
  private let m_frozen: Bool;
  private let m_keptConversations: Float;
  private let m_warnedNoFreeze: Bool;
  // Both of those taken at the load for a join chosen in the co-op menu,
  // before its welcome (HoldEarly): given back if the welcome never comes.
  private let m_heldEarly: Bool;
  // This world was loaded for the join (HoldEarly): its save is our own world.
  private let m_loadedForJoin: Bool;
  // A new V's opening watched (WatchOpening): since when (sim time; 0: not
  // watched), whether it has held our V yet, since when our V is free (0:
  // held), past its bound (the arrival given up), the player told, and the
  // events of a join over before it ended dropped (EndOpening).
  private let m_openingSince: Float;
  private let m_openingHeld: Bool;
  // What our own story, frozen under our V, left on it: taken off as it arrives
  // beside the host (FreeFromOurStory), still owed, since when.
  private let m_ownFrees: Bool;
  private let m_ownFreesAt: Float;
  // The save of a new V before it joins, and whether it has none.
  private let m_newVSave: ref<TandemNewVSave>;
  private let m_newVUnsaved: Bool;
  // Freed since (sim time; 0: not yet), when last looked at, the tier its own
  // scene held it at, and how often that was let go again.
  private let m_ownFreed: Float;
  private let m_ownLooked: Float;
  private let m_ownTier: Int32;
  private let m_ownTries: Int32;
  private let m_openingFreeSince: Float;
  private let m_openingLong: Bool;
  private let m_openingTold: Bool;
  private let m_openingDrop: Bool;
  private let m_touched: array<Uint32>;
  private let m_touchedBefore: array<Int32>;
  private let m_ownTracked: Uint32;
  private let m_ownTrackedKept: Bool;
  private let m_inSnapshot: Bool;
  // The host's journal as last heard: its snapshot, then every change.
  private let m_snapshotHashes: array<Uint32>;
  private let m_snapshotStates: array<Int32>;
  private let m_lastAutosaveDrop: Float;
  private let m_unknownEntries: Int32;
  // Our own journal at the session's first snapshot (every entry not
  // Inactive, the walk's order): the baseline the leave is checked against.
  private let m_baseHashes: array<Uint32>;
  private let m_baseStates: array<Int32>;
  // The gig entries the last switch to apart gave back (the grouped switch
  // accounts for each), and whether we were apart at all this session (our
  // gig entries are then our game's, not the baseline's).
  private let m_given: array<Uint32>;
  private let m_givenStates: array<Int32>;
  private let m_wasApart: Bool;
  // Our journal could not be put back as it was (an apart switch or a
  // leave): saving stays locked until a save is loaded, whatever a later
  // session's restore says (its baseline is the damaged journal).
  private let m_journalDamaged: Bool;

  // Guest: the host's scene tier and what we hold for it.
  private let m_hostTier: Int32;
  private let m_holdCombat: Bool;
  private let m_holdGod: Bool;
  private let m_offerOpen: Bool;
  // The offer's key was pressed: taken at the next tick.
  private let m_offerPressed: Bool;
  // The phone's own hold began on this press of the offer's key.
  private let m_offerHeld: Bool;
  // The host's story flags (StoryState: 1 braindance, 2 plays as Johnny),
  // and ours as last sent; story effects of the host's V we wear too.
  private let m_hostFlags: Int32;
  private let m_ourFlags: Int32;
  private let m_lastFlagsCheck: Float;
  private let m_effects: array<TweakDBID>;
  private let m_hostEffects: array<TweakDBID>;
  // Johnny or Songbird around our V (theirs, or a proxy of the host's).
  private let m_companions: String;
  // Private scenes (design §2.12): ours (and its class: 2 minor, 3 romance),
  // the puppets we hid for it, and the other players busy in theirs.
  private let m_others: array<Uint32>;
  private let m_inPrivate: Bool;
  // Why our scene is private, as last said (3 romance, 4 listed).
  private let m_privateKind: Int32;
  private let m_forcedPrivate: Bool;
  private let m_lastPrivateCheck: Float;
  // Our V's scene tier at the last look, since when, and whether the class
  // of the scene that holds our V was known then (TandemStory.PrivateDue).
  private let m_lookedTier: Int32;
  private let m_tierAt: Float;
  private let m_classKnown: Bool;
  private let m_hiddenPuppets: array<Uint32>;
  private let m_busy: array<Uint32>;
  private let m_lastCompanionScan: Float;

  // Quest rewards this V got in co-op before the ledger (pairs: reward
  // record, its quest's journal hash): moved into the ledger at the first
  // load, then empty. Kept declared so older saves still hand them over.
  private persistent let m_rewarded: array<TweakDBID>;
  private persistent let m_rewardedQuests: array<Uint32>;
  // The ledger of what our V did and earned in co-op (core/carryover.hpp:
  // its packed words; docs/architecture/quest-carryover.md), in our own
  // save: written by the same save as what it describes, lost by the same
  // load. The quests we took part in (with whom, completed), the rewards
  // paid (once, whoever the host), the vehicles earned (Garage.reds).
  private persistent let m_ledger: array<Uint64>;
  // The save's stamps for our V's co-op record (core vrecord::Stamps;
  // docs/architecture/progression.md, "Save progression"): the session this
  // save was written for at a join (its record is this V's), and the last
  // session whose gains this save holds. In the save itself, so that a
  // record is given to its save and never twice.
  private persistent let m_vOwed: Uint64;
  private persistent let m_vTook: Uint64;
  // The trades our V agreed to in those sessions (core trade::Packed): a host
  // may say one again after a crash of ours, and the record that said it is
  // done with once this save holds its gains (trade.md, "Settled at the
  // return").
  private persistent let m_vTrades: array<Uint64>;
  // The trades our session as a host decided that a guest's game has yet to
  // answer (it ended in that moment): said again when it comes back, another
  // evening too (core trade::PackedUnsettled; trade.md, "Another evening").
  // In the save that holds our own side of them.
  private persistent let m_tradesLeft: array<Uint64>;
  private let m_tradesLeftSeq: Uint32;
  // Items a security locker of this save still holds that our V took back
  // in a co-op session and no longer has (sold, dropped, traded: vrecord::
  // LockerKept): taken out of that locker once it is in our world
  // (TakeFromLockers). In the save, written by the save that holds the
  // gains of that session.
  private persistent let m_lockerKeptEntity: array<Uint64>;
  private persistent let m_lockerKeptRecord: array<TweakDBID>;
  private persistent let m_lockerKeptSeed: array<Uint32>;
  private persistent let m_lockerKeptCount: array<Int32>;
  // Race rewards our own game just paid (PayRace): not passed on to the
  // guests as our quest's (OnOurReward), for a few seconds.
  private let m_raceRewards: array<TweakDBID>;
  private let m_raceRewardsAt: Float;
  // Our garage, and the host's news of it (Garage.reds).
  private let m_garage: ref<TandemGarage>;
  // A guest's use of the host's objects, done by the host's game
  // (Interact.reds).
  private let m_interact: ref<TandemInteract>;
  // Session items (docs/architecture/quest-carryover.md): the host's quest
  // props (tag Quest, keycards) our V holds as a guest. Not ours to keep:
  // taken back out when we leave, and at the next load if a save ever held
  // them (persistent for that).
  private persistent let m_sessionItems: array<TweakDBID>;
  private persistent let m_sessionCounts: array<Int32>;
  // Apart from the host: our own gigs run and their journal entries stay
  // ours. The regions' leader says it (OpenWorld.reds FollowLead), unless a
  // test command set it by hand (`quest apart`, `quest grouped`: kept for
  // the session).
  private let m_apart: Bool;
  private let m_apartByHand: Bool;

  // The quest whose journal moved last, and when (a reward in our own story
  // belongs to it: the host's rule, core/story.hpp).
  private let m_lastQuest: Uint32;
  private let m_lastQuestAt: Float;
  private let m_guestNotes: ref<TandemGuestNotes>;
  private let m_gigNotes: ref<TandemGigNotes>;

  // The dialogue's choice hubs (a call's choices: Holocall.reds).
  public func Dialogue() -> ref<TandemDialogue> {
    return this.m_dialogue;
  }

  // What a guest is told once a session (GuestNotes.reds).
  public func GuestNotes() -> ref<TandemGuestNotes> {
    return this.m_guestNotes;
  }

  // A guest's gig under way, told as the two come near (GigNotes.reds).
  public func GigNotes() -> ref<TandemGigNotes> {
    return this.m_gigNotes;
  }

  // Our listen-in conversation and theirs (Dialogue.reds asks whose a line is).
  public func ListenIn() -> ref<TandemListen> {
    return this.m_listen;
  }

  public static func Get(game: GameInstance) -> ref<TandemStorySystem> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemStorySystem") as TandemStorySystem;
  }

  // Vanilla asks every scriptable system (ScriptableSystem.IsSavingLocked,
  // final.reds:48411; SaveLocksManager's :195157): a guest in a session
  // never saves (its world is the host's story on top of its own). A test's
  // car lent by `garage armed` waits for the next test reset unsaved.
  public func IsSavingLocked() -> Bool {
    return this.m_saveLocked || (IsDefined(this.m_garage) && this.m_garage.Lent());
  }

  // (test reset) The car `garage armed` lent, locked again (Garage.reds).
  public static func Watches(game: GameInstance) -> Bool {
    let story = TandemStorySystem.Get(game);
    return IsDefined(story) && story.WatchesHost();
  }

  // We look through the host's eyes now (Spectate.reds).
  public func WatchesHost() -> Bool {
    return IsDefined(this.m_spectate) && this.m_spectate.Watching();
  }

  public func ReturnLentCar() -> Void {
    if IsDefined(this.m_garage) {
      this.m_garage.ReturnLent();
    }
  }

  private final func OnPlayerAttach(request: ref<PlayerAttachRequest>) -> Void {
    if GameInstance.GetSystemRequestsHandler().IsPreGame() {
      return;
    }
    this.Begin();
  }

  // No session has begun in this world yet: a load, not one after another
  // (this system is new at each world, research §13.349).
  private let m_begunHere: Bool;
  public func FirstInWorld() -> Bool {
    return !this.m_begunHere;
  }

  // At the load, or when the co-op menu starts a session in a loaded game
  // (TandemSystem.BeginSession): either way after the session was chosen.
  // Also with no session when a co-op record of our V waits on disk: the
  // trip home chooses solo (progress_natives.cpp LeaveTick) before our own
  // save loads, and the record is given in that world (hostworld-leave).
  // The gigs this world's ledger has made to stand here, by their journal
  // id, to the quest node hook: their own phases never run (an id the
  // journal does not know is left out; OwnContent.reds tells them again
  // once one more stands).
  private func TellGigsApart() -> Void {
    let journal = GameInstance.GetJournalManager(this.GetGameInstance());
    let keys = TandemStory.OwnStandingGigs(this.m_ledger);
    let ids: array<String>;
    for key in keys {
      let entry: wref<JournalEntry> = null;
      if IsDefined(journal) {
        entry = journal.GetEntry(key);
      }
      if IsDefined(entry) {
        ArrayPush(ids, entry.GetId());
      }
    }
    let refused = TandemStory.OwnGigsApart(ids);
    if ArraySize(keys) > 0 {
      TandemNative.Log(s"own: \(ArraySize(keys)) gig(s) done apart stand in this world: \(refused) with their quest phases refused");
    }
  }

  // This world's first Begin came: at its load, whether the story starts then
  // or not (solo, no record: it starts with a join from in game, later).
  private let m_loadSeen: Bool;
  private let m_loadedAt: Float;
  private let m_justLoaded: Bool;
  // Begun by the load itself (both systems' attach, one moment of the world).
  public func JustLoaded() -> Bool {
    return this.m_justLoaded;
  }

  private func LoadTold() -> Void {
    if !this.m_loadSeen {
      this.m_loadSeen = true;
      this.m_loadedAt = this.Now();
      this.m_justLoaded = true;
      TandemWorldOverlay.HomeLoaded(this.Now(), true);
    } else if this.Now() > this.m_loadedAt {
      this.m_justLoaded = false;
    }
  }

  public func Begin() -> Void {
    this.LoadTold();
    TandemWorldOverlay.SaveStamps(this.m_vOwed, this.m_vTook);
    TandemWorldOverlay.SaveTrades(this.m_vTrades);
    TandemTrade.LeftOverLoaded(this.m_tradesLeft);
    this.m_tradesLeftSeq = TandemTrade.LeftOverSeq();
    this.WorldAnew();
    // A world loaded: its gigs done apart (its ledger's, made to stand here)
    // to the quest node hook, in or out of co-op, the world before's
    // replaced (progression.md, "The graph position").
    if !this.m_inGame {
      this.TellGigsApart();
    }
    // Solo, the recorder that records the story (recorder_full) starts it
    // too, once it records (TandemSystem.RecordTick: after the attach,
    // where no stream ran yet; without it "story: recording solo play"
    // never came, recorder-full 2026-12-20).
    if !TandemStory.StoryOn() && !TandemWorldOverlay.RecordLoad() && !TandemRecord.Story() {
      this.BeginOwnAtHome();
      return;
    }
    if this.m_inGame {
      // Already listening (a role the menu changed is taken at the session's
      // start, after the old one's end: HandleEvents).
      return;
    }
    this.m_inGame = true;
    this.m_tickGen += 1;
    this.m_playing = false;
    this.m_attachedAt = this.Now();
    this.m_isHost = TandemNative.IsHost();
    this.m_noReturnTold = false;
    // A world loaded: an undress its scene never dressed again (a load in
    // the middle) is not the next scene's.
    TandemStory.NoteUndressed(false);
    this.m_journal = GameInstance.GetJournalManager(this.GetGameInstance());
    this.m_phone = new TandemPhone();
    this.m_phone.Start(this.GetGameInstance(), this);
    this.m_dialogue = new TandemDialogue();
    this.m_dialogue.Start(this.GetGameInstance(), this);
    this.m_guestNotes = TandemGuestNotes.New(this);
    this.m_gigNotes = TandemGigNotes.New(this);
    this.m_objectives = new TandemObjectives();
    this.m_objectives.Start(this.GetGameInstance(), this.m_journal);
    this.m_notes = new TandemJoinNotes();
    this.m_notes.Start(this.GetGameInstance(), this.m_journal);
    // The ledger as this save has it (and the rewards of a save from
    // before it).
    TandemStory.CarryLoad(this.m_ledger);
    this.MigrateRewards();
    this.m_garage = new TandemGarage();
    this.m_garage.Start(this.GetGameInstance());
    this.m_scenes = new TandemScenes();
    this.m_scenes.Start(this.GetGameInstance(), this);
    this.m_listen = new TandemListen();
    this.m_listen.Start(this.GetGameInstance(), this);
    this.m_restrictions = new TandemRestrictions();
    this.m_restrictions.Start(this.GetGameInstance(), this);
    this.m_spectate = new TandemSpectate();
    this.m_spectate.Start(this.GetGameInstance(), this);
    this.m_company = new TandemCompany();
    this.m_company.Start(this.GetGameInstance(), this);
    this.m_interact = new TandemInteract();
    this.m_interact.Start(this.GetGameInstance(), this);
    this.m_world = new TandemStoryWorld();
    this.m_world.Start(this.GetGameInstance(), this);
    this.m_openWorld = new TandemOpenWorld();
    this.m_openWorld.Start(this.GetGameInstance(), this);
    this.m_own = new TandemOwnContent();
    this.m_own.Start(this.GetGameInstance(), this);
    this.m_hostWorld = new TandemHostWorld();
    this.m_hostWorld.Start(this.GetGameInstance(), this);
    this.m_begunHere = true;
    this.m_curtain = new TandemCurtain();
    this.m_curtain.Start(this.GetGameInstance());
    // Journal changes: the host sends them; every game keeps the last quest
    // that moved (rewards, below).
    this.Listen();
    // A save that held session items (a session that did not end cleanly):
    // out they go once the world plays (Tick), now that it is our own.
    if this.m_you == 0u && ArraySize(this.m_sessionItems) > 0 {
      TandemNative.Log("story: this save holds quest props of a co-op session: taken out once the world plays");
    }
    // A save loaded inside the session: this system is new (the engine
    // makes every script system anew at a world's attach, research
    // §13.349) and the plugin tells it the session again (Runtime::Start,
    // Story::WorldAnew): its welcome makes the host's story anew here
    // (HostStart: its journal is another one now) or joins it again
    // (GuestJoin), as at the session's start.
    // A join the co-op menu chose: our own story waits from the load.
    if this.HeldFromLoad() {
      if TandemStorySystem.NewV(this.GetGameInstance()) {
        this.WatchOpening();
      } else {
        this.HoldEarly();
      }
    }
    this.Schedule();
  }

  // A world begins (a load, a new game) while the plugin's quest freeze is
  // still on from the world before: the freeze and the signals it holds
  // are the process's, and only a leave or a release ended them. A world
  // left frozen with no session to end it (a menu join's world, held from
  // its load, exited before the host's welcome) left the next one frozen:
  // solo, its story's nodes refused, nothing saying so, and a save made
  // then without them for good. And a session that went on over a load
  // gave the old world's signals back into the new one at its leave.
  // No session: the freeze ends here, its signals dropped (HoldEarly takes
  // it again where a join goes on). A guest's session going on: frozen
  // still, the old world's signals dropped (read offline, 2026-12-13).
  private func WorldAnew() -> Void {
    // (Already listening: the same world, its freeze its own.)
    if this.m_inGame || !TandemStory.Frozen() {
      return;
    }
    let dropped = TandemStory.FreezeDrop();
    // This system is new at each world (research §13.349): whether our
    // session goes on is the plugin's to say, not a field of ours.
    if TandemNative.You() != 0u && !TandemNative.IsHost() && TandemStory.Freeze(true) {
      this.m_frozen = true;
      if !this.m_saveLocked {
        this.m_saveLocked = true;
        SaveLocksManager.RequestSaveLockAdd(this.GetGameInstance(), n"tandem");
        GameInstance.GetAutoSaveSystem(this.GetGameInstance()).InvalidateAutoSaveRequests();
      }
      TandemNative.Log(s"quest: a world loaded inside the session: own quests frozen still, \(dropped) signal(s) of the world before dropped");
      return;
    }
    this.m_frozen = false;
    this.m_heldEarly = false;
    if this.m_saveLocked {
      this.m_saveLocked = false;
      SaveLocksManager.RequestSaveLockRemove(this.GetGameInstance(), n"tandem");
    }
    TandemNative.Log(s"quest: the world before left its quest freeze on: ended, \(dropped) signal(s) dropped");
  }

  // Not while its V plays its own intro first (JoinCode.reds TandemIntro).
  private func HeldFromLoad() -> Bool {
    let chosen = TandemNative.SessionStatus();
    return TandemStory.HoldsEarly(this.m_you, chosen.role, TandemNative.Arriving()) && !TandemIntro.Holds(this.GetGameInstance());
  }

  // From the load to the host's welcome (seconds, through a relay more),
  // our own story would run on: a new V's prologue its first steps (a scene,
  // items, restrictions), a save its quest's next ones. It waits from the
  // load instead, saving locked as in the session (a save made now would
  // lose the signals held). The welcome keeps both (GuestJoin); a session
  // that ends before it gives them back (ReleaseEarly).
  private func HoldEarly() -> Void {
    if this.HoldOwn() {
      TandemNative.Log("quest: own quests held from the load, until the host's welcome (a join of the co-op menu)");
    }
  }

  // Our own story frozen and saving locked until the welcome (GuestJoin)
  // or a session's end before it (ReleaseEarly). False: not frozen.
  private func HoldOwn() -> Bool {
    this.LockSaves();
    this.m_loadedForJoin = true;
    if this.m_frozen || !TandemStory.FreezeAvailable() || !TandemStory.Freeze(true) {
      return false;
    }
    this.m_frozen = true;
    this.m_heldEarly = true;
    return true;
  }

  private func LockSaves() -> Void {
    if !this.m_saveLocked {
      this.m_saveLocked = true;
      SaveLocksManager.RequestSaveLockAdd(this.GetGameInstance(), n"tandem");
      GameInstance.GetAutoSaveSystem(this.GetGameInstance()).InvalidateAutoSaveRequests();
    }
  }

  // A new V: its playthrough not a minute old at the load (a save of the
  // prologue's first minute too).
  public static func NewV(game: GameInstance) -> Bool {
    return EngineTime.ToFloat(GameInstance.GetPlaythroughTime(game)) < 60.0;
  }

  // A new V joins from the co-op menu: its lifepath's opening (q000's
  // switch, then q000_nomad, _kid or _corpo: their scene, its fade-in, the
  // tier going down) begins only after the load. Frozen from the load, the
  // switch's loop waited for ever on its 200 ms pause (node 221), the
  // opening never began: a black screen at tier 5, the arrival given up
  // (coop-new-guest 2026-12-22, all three lifepaths). Frozen at the first
  // tier change, it would stop half way (tier 3 until a choice). So the
  // opening runs untouched until it lets our V go (OpeningTick), saving
  // locked from the load; the session's story (the host's journal, facts,
  // restrictions: its events wait in the plugin's queue) and the arrival
  // (Travel.reds OpeningHolds) wait for it.
  private func WatchOpening() -> Void {
    this.m_newVUnsaved = true;
    this.LockSaves();
    this.m_loadedForJoin = true;
    this.m_openingSince = MaxF(this.Now(), 0.001);
    this.m_openingHeld = false;
    this.m_openingFreeSince = 0.0;
    TandemNative.Log("quest: a new V joins: its opening plays first, own quests held once it lets our V go (saving locked from the load)");
  }

  // The arrival waits for it (Travel.reds), its time not counted, until its
  // bound (OpeningTick).
  public func OpeningHolds() -> Bool {
    return this.m_openingSince > 0.0 && !this.m_openingLong;
  }

  // A new V's opening watched each tick (story::OpeningHolds and
  // story::OpeningStep, core's rules): true while it runs, no session event
  // taken, no story joined. It lets our V go when our V is free (scene tier
  // 1 or 2, no workspot, no car: the nomad's drive, the screen back) for 2 s
  // after it held our V; no sign of it in 30 s (never held): held all the
  // same. Past 10 min with our V still held: the arrival given up, the
  // player told, the watch goes on (never a black screen for ever: the
  // opening plays on, the marker and Join as after any arrival given up).
  // Our join over first: no hold, saving unlocked.
  // script logic: engine glue (the reads guarded for a missing player, the
  // notices, the verdict acted on); what holds and when it ends are core's.
  private func OpeningTick() -> Bool {
    if this.m_openingSince <= 0.0 {
      return false;
    }
    let game = this.GetGameInstance();
    let now = this.Now();
    let status = TandemNative.SessionStatus();
    if !TandemStory.JoinGoesOn(status.role, status.state) {
      this.EndOpening(false, "our join is over");
      return false;
    }
    let host = TandemNative.You() != 0u ? status.host : 0u;
    if host != 0u && !this.m_openingTold {
      this.m_openingTold = true;
      this.Notice("Session-OpeningFirst", this.NameOf(host));
    }
    let player = GetPlayer(game);
    let tier = IsDefined(player) ? PlayerPuppet.GetSceneTier(player) : 5;
    let held = TandemStory.OpeningHolds(tier, IsDefined(player), IsDefined(player) && TandemTravel.Seated(game, player), IsDefined(player) && VehicleComponent.IsMountedToVehicle(game, player), TandemPartyHud.GameCovers(game));
    if held && !this.m_openingHeld {
      TandemNative.Log(s"quest: the new V's opening holds our V (tier \(tier))");
    }
    let step = TandemStory.OpeningStep(this.m_openingHeld, this.m_openingFreeSince, this.m_openingLong, held, now, this.m_openingSince);
    this.m_openingHeld = step.held;
    this.m_openingFreeSince = step.freeSince;
    this.m_openingLong = step.longPast;
    let seconds = RoundF(now - this.m_openingSince);
    // Its save first, in its own world still (NewVSave): nothing of the
    // session is in it yet.
    if (step.verdict == 1 || step.verdict == 2) && !this.NewVSaved(now) {
      return true;
    }
    if step.verdict == 1 {
      this.EndOpening(true, s"it let our V go in \(seconds) s");
      return false;
    }
    if step.verdict == 2 {
      this.EndOpening(true, "no sign of it in 30 s");
      return false;
    }
    if step.verdict == 3 {
      TandemNative.Log("quest: the new V's opening holds our V past 10 min: the arrival given up, the story joined once it lets our V go");
      if host != 0u {
        this.Notice("Session-OpeningGoesOn", this.NameOf(host));
        let system = TandemSystem.Of(game);
        if IsDefined(system) && IsDefined(system.Travel()) {
          system.Travel().GiveUpArrival("our V's opening goes on");
        }
      }
    }
    return true;
  }

  // The new V on disk before it joins (TandemNewVSave); saving, locked from
  // the load, open for it (HoldOwn locks it again). True: saved, or not to be.
  private func NewVSaved(now: Float) -> Bool {
    if !TandemWorldOverlay.Enabled() || !TandemWorldOverlay.SavesOn() {
      return true;
    }
    if !IsDefined(this.m_newVSave) {
      this.m_newVSave = new TandemNewVSave();
      if this.m_saveLocked && !this.m_frozen {
        this.m_saveLocked = false;
        SaveLocksManager.RequestSaveLockRemove(this.GetGameInstance(), n"tandem");
      }
      this.m_newVSave.Begin(this.GetGameInstance(), this, now, 180.0);
      return false;
    }
    let done = this.m_newVSave.Step(now);
    if done == 0 {
      return false;
    }
    this.m_newVUnsaved = done < 0;
    if IsDefined(this.m_hostWorld) {
      this.m_hostWorld.Record().JoinSaved(done > 0);
    }
    if done < 0 {
      this.Notice("HostWorld-NewVUnsaved");
    }
    return true;
  }

  // A new V made for the join with no save of its own: the game's last
  // checkpoint is another V's then, never its way home (VRecord.reds).
  public func NewVUnsaved() -> Bool {
    return this.m_newVUnsaved;
  }

  // The watch over: our story held and the session's joined (the events
  // waiting taken this tick, the arrival free to go), or our join over
  // (its events dropped but its end, saving unlocked: nothing was held).
  private func EndOpening(hold: Bool, why: String) -> Void {
    this.m_openingSince = 0.0;
    if IsDefined(this.m_newVSave) {
      this.m_newVSave.Stop();
    }
    if hold {
      let held = (this.HoldOwn() || this.m_frozen) ? "frozen" : "not frozen: no freeze";
      TandemNative.Log(s"quest: the new V's opening: \(why): own quests held (\(held)), the session's story joined");
      return;
    }
    this.m_openingDrop = true;
    if this.m_saveLocked && !this.m_frozen {
      this.m_saveLocked = false;
      SaveLocksManager.RequestSaveLockRemove(this.GetGameInstance(), n"tandem");
    }
    TandemNative.Log(s"quest: the new V's opening watched no more: \(why), its own story untouched");
  }

  // Our V beside the host (Travel.reds Arrived; with no trip, a moment after the
  // join): what its own frozen story still holds it with goes, for nothing of
  // that story would lift it. The trip took its restrictions off as it began, but
  // a new V's opening plays on under the freeze: NoCombat was back 23 s later and
  // V stood at tier 2 (walk, empty hands) for the rest of the session
  // (2026-12-31); a save made in the middle of a mission or a talk does the same.
  // The host's moment's own effects stay (Restrictions.reds' ledger).
  public func FreeFromOurStory(arrived: Bool) -> Void {
    let player = GetPlayer(this.GetGameInstance());
    if !this.m_ownFrees || !IsDefined(player) || !this.m_frozen {
      return;
    }
    this.m_ownFrees = false;
    this.m_ownFreed = MaxF(this.Now(), 0.001);
    this.m_ownLooked = this.Now();
    this.m_ownTries = 0;
    let lifted = this.m_restrictions.LiftOwn(player, false, arrived);
    // (No trip: a scene begun since the join is our V's own doing.)
    let tier = PlayerPuppet.GetSceneTier(player);
    this.m_ownTier = arrived || tier == this.m_ownTier ? tier : 0;
    this.FreeTier(player);
    TandemNative.Log(s"story: our V freed from its own story, which waits (\(lifted) restriction(s) off, scene tier \(tier))");
  }

  // As a scene gives V its tier: the state machine's lasting parameter. Not a
  // cutscene's (5): its camera is the scene's.
  private func FreeTier(player: ref<PlayerPuppet>) -> Void {
    if this.m_ownTier < 2 || this.m_ownTier > 4 {
      return;
    }
    let free = new SceneTier();
    free.SetTierData(new SceneTier1Data());
    let event = new PSMPostponedParameterScriptable();
    event.id = n"SceneTier";
    event.value = free;
    event.aspect = gamestateMachineParameterAspect.Permanent;
    player.QueueEvent(event);
  }

  // Kept so once a second: what comes back in the first half minute (the
  // arrival's own loading), and NoCombat for as long as its quests wait: a
  // new V could take no weapon out 5 min after it arrived (2026-12-31). The
  // rest is Restrictions.reds' LiftStray.
  // script logic: one clock of the arrival's first half minute; whether a lock
  // has a reason is core's (story::Locks).
  private func KeepFreed(now: Float) -> Void {
    if !this.m_frozen || this.m_apart || now - this.m_ownLooked < 1.0 && now >= this.m_ownLooked {
      return;
    }
    this.m_ownLooked = now;
    if this.m_ownFrees && now - this.m_ownFreesAt > 10.0 && !TandemTravel.OnTheWay(this.GetGameInstance()) {
      this.FreeFromOurStory(false);
    }
    let player = GetPlayer(this.GetGameInstance());
    if !IsDefined(player) || this.m_ownFreed <= 0.0 {
      return;
    }
    this.m_restrictions.LiftOwn(player, now - this.m_ownFreed > 30.0, false);
    if this.m_ownTier > 1 {
      this.KeepTierFreed(player);
    }
  }

  // The scene that held our V as it came still does: let go again, three times;
  // then it is said.
  private func KeepTierFreed(player: ref<PlayerPuppet>) -> Void {
    if PlayerPuppet.GetSceneTier(player) != this.m_ownTier {
      this.m_ownTier = 0;
      return;
    }
    this.m_ownTries += 1;
    if this.m_ownTries <= 3 {
      this.FreeTier(player);
      return;
    }
    TandemDegraded.Fallback("stray lock", s"a scene of our own story still holds our V (tier \(this.m_ownTier))");
    this.m_ownTier = 0;
  }

  private func ReleaseEarly() -> Void {
    if !this.m_heldEarly {
      return;
    }
    this.m_heldEarly = false;
    let lost = false;
    if this.m_frozen {
      lost = TandemStory.FreezeLost();
      TandemStory.Freeze(false);
      lost = lost || TandemStory.FreezeLost();
      this.m_frozen = false;
    }
    TandemNative.Log(s"quest: own quests resumed, no welcome came (\(TandemStory.FreezeReport()))");
    if lost || this.m_journalDamaged {
      // Signals of our own story lost (more than could be held, or not
      // given back): never a save without them, as at a leave.
      this.m_journalDamaged = true;
      TandemNative.Log("save: stays locked (our story could not be put back exactly): load your last save");
      this.Notice("Story-NotRestored");
      return;
    }
    if this.m_saveLocked {
      this.m_saveLocked = false;
      SaveLocksManager.RequestSaveLockRemove(this.GetGameInstance(), n"tandem");
    }
  }

  private final func OnPlayerDetach(request: ref<PlayerDetachRequest>) -> Void {
    if TandemSystem.LentBodyWent(this.GetGameInstance(), request) {
      return;
    }
    this.End();
  }

  // The story side off: the world goes away, or the co-op menu left the
  // session and no other is chosen (solo is vanilla again).
  public func End() -> Void {
    if !this.m_inGame {
      return;
    }
    this.m_inGame = false;
    this.m_tickGen += 1;
    if IsDefined(this.m_hostWorld) {
      this.m_hostWorld.Stop();
    }
    if IsDefined(this.m_dialogue) {
      this.m_dialogue.Stop();
    }
    if IsDefined(this.m_objectives) {
      this.m_objectives.Stop();
    }
    if IsDefined(this.m_notes) {
      this.m_notes.Stop();
    }
    if IsDefined(this.m_phone) {
      this.m_phone.Stop();
    }
    // Its subtitle and choice board listeners too: left on, a session begun
    // again in this world (the co-op menu: left, then joined) had a second
    // TandemListen beside the new one's, each line and pick of ours said
    // twice to the players near.
    if IsDefined(this.m_listen) {
      this.m_listen.Stop();
    }
    if this.m_listening && IsDefined(this.m_journal) {
      this.m_journal.UnregisterScriptCallback(this, n"OnJournalState");
      this.m_journal.UnregisterScriptCallback(this, n"OnJournalTracked");
    }
    this.m_listening = false;
  }

  private func Schedule() -> Void {
    let tick = new TandemStoryTick();
    tick.system = this;
    tick.gen = this.m_tickGen;
    GameInstance.GetDelaySystem(this.GetGameInstance()).DelayCallback(tick, 0.1, false);
  }

  public static func NowOf(game: GameInstance) -> Float {
    return EngineTime.ToFloat(GameInstance.GetSimTime(game));
  }

  private func Now() -> Float {
    return EngineTime.ToFloat(GameInstance.GetSimTime(this.GetGameInstance()));
  }

  public func Tick(gen: Int32) -> Void {
    if !this.Ticking(gen) {
      return;
    }
    this.m_playing = TandemStory.Playing(this.m_playing, this.Now(), this.m_attachedAt);
    // A new V's opening first: the session's events wait for it.
    if !this.OpeningTick() {
      this.HandleEvents();
      this.m_openingDrop = false;
    }
    this.WaitTick();
    let solo = this.Solo();
    this.RecordStory();
    this.KeepTradesLeft();
    // The host's world and our V's record (HostWorld.reds, VRecord.reds):
    // in a session or not (the record is given after a load).
    this.HostWorldTick();
    // Our activity pins just put back: still as our world has them.
    if solo && IsDefined(this.m_openWorld) {
      this.m_openWorld.AfterLeave(this.Now());
    }
    // Our own content of a session: noted in it (a guest), made to stand
    // at home (OwnContent.reds).
    if IsDefined(this.m_own) {
      this.m_own.StoryTick(this.Now(), solo, this.IsGuest() && this.m_playing, this.m_apart);
    }
    // Session items out of a session: a leave that found no V, or a save
    // that held them (Begin).
    if solo && ArraySize(this.m_sessionItems) > 0 {
      this.RemoveSessionItems();
    }
    if TandemStory.Live(this.m_you, this.m_playing) {
      this.ScanCompanions();
      this.UpdatePrivate();
      this.m_listen.OwnerTick(this.Now(), this.m_share == 1);
      this.m_listen.Tick(this.Now());
      this.SendFlags();
      if this.m_isHost {
        this.HostTick();
      } else {
        this.GuestTick();
      }
      this.m_dialogue.Tick(this.Now());
      if IsDefined(this.m_garage) {
        this.m_garage.Tick(this.Now(), this.m_isHost);
      }
      if IsDefined(this.m_interact) {
        this.m_interact.Tick();
      }
      if IsDefined(this.m_world) {
        this.m_world.Tick(this.Now(), this.m_isHost, this.Grouped());
      }
      if IsDefined(this.m_openWorld) {
        this.m_openWorld.Tick(this.Now(), this.m_isHost, this.Grouped());
      }
    }
    // After a leave without the trip home, in or out of a session.
    if IsDefined(this.m_world) {
      this.m_world.StrandTick(this.Now());
    }
    this.KeepHeldConversations();
    this.Next(gen);
  }

  // A tick of the current chain, the story in game.
  private func Ticking(gen: Int32) -> Bool {
    return this.m_inGame && gen == this.m_tickGen;
  }

  // The running tick's next one, not if it ended and began the story again
  // (its new chain goes on alone).
  private func Next(gen: Int32) -> Void {
    if gen == this.m_tickGen {
      this.Schedule();
    }
  }

  // Our quests frozen, in a session or not (held from the load, HoldEarly):
  // the side characters' mixed conversations closed as soon as the freeze
  // holds, once a second (OpenWorld.Tick does in a session, every 3 s once
  // the world plays). Their scenes are refused whole while not closed, and
  // one refused then never starts again there: Viktor's dialogue as our V
  // came to his clinic before the welcome, its hub never up in the session
  // (vendor-guest 2026-12-21). The freeze's end opens them.
  private func KeepHeldConversations() -> Void {
    if !this.m_frozen || this.Now() - this.m_keptConversations < 1.0 {
      return;
    }
    this.m_keptConversations = this.Now();
    TandemStory.KeepConversations();
  }

  // The world was loaded for this session's join (the co-op menu's).
  public func HeldEarly() -> Bool {
    return this.m_loadedForJoin;
  }

  // The save's stamps (VRecord.reds, HostWorld.reds): kept in our save's
  // own fields, told to core.
  public func RecordStamps(owed: Uint64, took: Uint64) -> Void {
    this.m_vOwed = owed;
    this.m_vTook = took;
    TandemWorldOverlay.SaveStamps(owed, took);
  }

  // A record was given: its trades go into the save with its gains.
  public func KeepTrades() -> Void {
    this.m_vTrades = TandemWorldOverlay.RecordTrades();
    TandemWorldOverlay.SaveTrades(this.m_vTrades);
  }

  // Hosting: the trades a guest has yet to answer, into our save's field.
  private func KeepTradesLeft() -> Void {
    let seq = TandemTrade.LeftOverSeq();
    if seq != this.m_tradesLeftSeq {
      this.m_tradesLeftSeq = seq;
      this.m_tradesLeft = TandemTrade.LeftOver();
      TandemNative.Log(ArraySize(this.m_tradesLeft) > 0 ? "trade: a guest has yet to answer a trade: kept with our save for its return" : "trade: every trade answered: none kept with our save");
      let trade = TandemTradeTable.Of(this.GetGameInstance());
      if ArraySize(this.m_tradesLeft) > 0 && IsDefined(trade) {
        trade.KeptForReturn();
      }
    }
  }

  public func RecordOwed() -> Uint64 {
    return this.m_vOwed;
  }

  public func RecordTook() -> Uint64 {
    return this.m_vTook;
  }

  // The trip home: the ledger as the session left it (VRecord.reds), back
  // in the save's own field before the save.
  // The record given at home: the lockers' items it says our save's
  // lockers still hold and our V no longer has (VRecord.reds Give).
  public func LockersFromRecord() -> Void {
    let i = 0;
    let count = TandemWorldOverlay.RecordLockerCount();
    while i < count {
      ArrayPush(this.m_lockerKeptEntity, TandemWorldOverlay.RecordLockerEntity(i));
      ArrayPush(this.m_lockerKeptRecord, TandemWorldOverlay.RecordLockerRecord(i));
      ArrayPush(this.m_lockerKeptSeed, TandemWorldOverlay.RecordLockerSeed(i));
      ArrayPush(this.m_lockerKeptCount, TandemWorldOverlay.RecordLockerQuantity(i));
      i += 1;
    }
    if count > 0 {
      TandemNative.Log(s"home: \(count) item(s) our V took back from a security locker in co-op and no longer has: taken out of that locker here once it is in our world");
    }
  }

  // Each such locker in our world: what it still holds of those items goes
  // (it was taken back once already, then sold or dropped). One done with
  // is forgotten; a locker out of our world waits.
  // script logic: engine glue (the locker found, its items read and taken
  // by record and seed); the list is the record's (vrecord::LockerKept).
  public func TakeFromLockers() -> Void {
    let ts = GameInstance.GetTransactionSystem(this.GetGameInstance());
    let i = ArraySize(this.m_lockerKeptEntity) - 1;
    while i >= 0 {
      let locker = GameInstance.FindEntityByID(this.GetGameInstance(), EntityID.FromHash(this.m_lockerKeptEntity[i])) as GameObject;
      if IsDefined(locker) {
        let left = this.m_lockerKeptCount[i];
        let items: array<wref<gameItemData>>;
        ts.GetItemList(locker, items);
        for item in items {
          if left > 0 && IsDefined(item) {
            let id = item.GetID();
            if ItemID.GetTDBID(id) == this.m_lockerKeptRecord[i] && ItemID.GetRngSeed(id) == this.m_lockerKeptSeed[i] {
              let taken = Min(left, item.GetQuantity());
              if taken > 0 && ts.RemoveItem(locker, id, taken) {
                left -= taken;
              }
            }
          }
        }
        TandemNative.Log(s"home: security locker \(TandemNative.EntityHex(EntityID.FromHash(this.m_lockerKeptEntity[i]))): \(TandemNames.Of(this.m_lockerKeptRecord[i])) x\(this.m_lockerKeptCount[i] - left) taken out (our V took it back in co-op and no longer has it)");
        ArrayErase(this.m_lockerKeptEntity, i);
        ArrayErase(this.m_lockerKeptRecord, i);
        ArrayErase(this.m_lockerKeptSeed, i);
        ArrayErase(this.m_lockerKeptCount, i);
      }
      i -= 1;
    }
  }

  public func LockersKept() -> Int32 {
    return ArraySize(this.m_lockerKeptEntity);
  }

  public func LedgerFromRecord(words: array<Uint64>) -> Void {
    TandemStory.CarryLoad(words);
    this.m_ledger = TandemStory.CarryWords();
    // Our own content of the session, to stand in this world.
    if IsDefined(this.m_own) {
      this.m_own.Again();
    }
  }

  // Our own content (OpenWorld.reds' check); null before the load.
  public func Own() -> ref<TandemOwnContent> {
    return this.m_own;
  }

  // The ledger changed elsewhere (OwnContent.reds).
  public func PersistLedger() -> Void {
    this.Persist();
  }

  // A gig entry the apart switch gave back as our own journal had it,
  // Succeeded: done before the session, not apart (OwnContent.reds).
  public func GivenBackDone(hash: Uint32) -> Bool {
    let i = ArrayFindFirst(this.m_given, hash);
    return i >= 0 && i < ArraySize(this.m_givenStates) && this.m_givenStates[i] == 3;
  }

  public func HostWorld() -> ref<TandemHostWorld> {
    return this.m_hostWorld;
  }

  public func InSession() -> Bool {
    return this.m_you != 0u;
  }

  public func IsGuest() -> Bool {
    return this.m_you != 0u && !this.m_isHost;
  }

  public func IsHostInSession() -> Bool {
    return this.m_you != 0u && this.m_isHost;
  }

  // Our story goes out as a host's: hosting a session, or the recorder's
  // solo (recorder_full, RecordStory: nobody hears it, the recorder writes
  // it).
  public func SendsStory() -> Bool {
    return this.IsHostInSession() || this.m_recording;
  }

  // Our player id in what our story says: the session's, or the host's 1
  // of a solo recording.
  public func SenderId() -> Uint32 {
    return this.m_you != 0u ? this.m_you : 1u;
  }

  // The host's story is mirrored into this guest's own systems (journal,
  // texts): only while its own quests wait, so nothing mirrored wakes them.
  public func Mirroring() -> Bool {
    return this.IsGuest() && this.m_frozen;
  }

  public func You() -> Uint32 {
    return this.m_you;
  }

  private func NoteTier(player: Uint32, tier: Int32, flags: Int32) -> Void {
    let i = ArrayFindFirst(this.m_tierPlayers, player);
    if i < 0 {
      ArrayPush(this.m_tierPlayers, player);
      ArrayPush(this.m_tiers, tier);
      ArrayPush(this.m_tierFlags, flags);
    } else {
      this.m_tiers[i] = tier;
      this.m_tierFlags[i] = flags;
    }
  }

  // A player that left, or every one at the session's end: never heard of.
  // Ids are used again (the host is player 1 in every session): a guest
  // that left a host's cutscene watched it again in its next session, from
  // the old host's word, until the new host said its own (spectate-missing
  // after spectate-leave, 2026-11-29).
  private func ForgetTier(player: Uint32) -> Void {
    let i = ArrayFindFirst(this.m_tierPlayers, player);
    if i >= 0 {
      ArrayErase(this.m_tierPlayers, i);
      ArrayErase(this.m_tiers, i);
      ArrayErase(this.m_tierFlags, i);
    }
  }

  private func ForgetTiers() -> Void {
    ArrayClear(this.m_tierPlayers);
    ArrayClear(this.m_tiers);
    ArrayClear(this.m_tierFlags);
  }

  // A player's GameplayTier (1..5; 0: never heard) and its kStory* flags.
  public func TierOf(player: Uint32) -> Int32 {
    let i = ArrayFindFirst(this.m_tierPlayers, player);
    return i < 0 ? 0 : this.m_tiers[i];
  }

  public func StoryFlagsOf(player: Uint32) -> Int32 {
    let i = ArrayFindFirst(this.m_tierPlayers, player);
    return i < 0 ? 0 : this.m_tierFlags[i];
  }

  public func HostPlayer() -> Uint32 {
    return this.m_host;
  }

  // We present the host's call (ringing or talking): its lines and hubs
  // are everyone's on the call, wherever they stand (design §2.2, §2.4).
  // We see through that player's eyes now (the host's moment).
  public static func LooksThrough(game: GameInstance, player: Uint32) -> Bool {
    let story = TandemStorySystem.Get(game);
    return IsDefined(story) && story.HostPlayer() == player && story.WatchesHost();
  }

  public func Company() -> ref<TandemCompany> {
    return this.m_company;
  }

  // Guest: a quest holds the host, near its objective or not: a moment of it (16),
  // its hold on fast travel (128), or what it keeps from the host's V; never a
  // private scene. (Whether it is in it here and now: Company.reds.)
  public func HostsQuest() -> Bool {
    let flags = this.StoryFlagsOf(this.m_host);
    let kept = TandemStory.RestrictHostSet();
    let hold = (flags & 144) != 0 || ArraySize(kept) > 0;
    return hold && (flags & 8) == 0 && this.Grouped();
  }

  // Host: our V is in its quest, here and now (core's rule).
  public func OurQuest() -> Bool {
    return this.m_company.OurQuest(this.m_ourFlags, this.m_ourTier, this.m_restrictions);
  }

  public func PhoneOf() -> ref<TandemPhone> {
    return this.m_phone;
  }

  public func InHostCall() -> Bool {
    return IsDefined(this.m_phone) && this.m_phone.Presenting();
  }

  // We hung up on the host's call (Phone.reds).
  public func LeftHostCall() -> Bool {
    return IsDefined(this.m_phone) && this.m_phone.Left();
  }

  // The host's call came onto our phone, or went off it: its lines and its
  // voices with it, where they are now.
  public func CallTurned(on: Bool) -> Void {
    if IsDefined(this.m_dialogue) {
      this.m_dialogue.CallTurned(on);
    }
    if IsDefined(this.m_scenes) {
      this.m_scenes.CallTurned(on);
    }
  }

  // The host is in a private scene (design §2.12): its lines and hubs are
  // its own.
  public func HostBusy() -> Bool {
    return (this.m_hostFlags & 8) != 0;
  }

  // Guest: the host's game would not let its V fast travel now (its
  // quest's lock: StoryState 128). Our V never respawns far away then
  // (Revive.reds LeaveRefused).
  public func HostNoFastTravel() -> Bool {
    return this.IsGuest() && (this.m_hostFlags & 128) != 0;
  }

  // The host's scene tier as a guest lives it (HostSceneTier), for the
  // posture (Spectate.reds asks it).
  public func GuestTier() -> Int32 {
    return this.HostSceneTier();
  }

  // Scene replay (Scenes.reds): the host's scenes for its guests.

  public func Scenes() -> ref<TandemScenes> {
    return this.m_scenes;
  }

  public func Restrictions() -> ref<TandemRestrictions> {
    return this.m_restrictions;
  }

  public func Spectate() -> ref<TandemSpectate> {
    return this.m_spectate;
  }

  public func World() -> ref<TandemStoryWorld> {
    return this.m_world;
  }

  // The black screen over a switch (Curtain.reds): spectating, a regroup.
  public func Curtain() -> ref<TandemCurtain> {
    return this.m_curtain;
  }

  public func Interact() -> ref<TandemInteract> {
    return this.m_interact;
  }

  // Grouped with the host (the same world; regions: not apart).
  public func Grouped() -> Bool {
    return !this.m_apart;
  }

  // The host's scene tier as heard, private scenes included (a guest
  // inside one's area is held as well: Restrictions.reds).
  public func HostTierRaw() -> Int32 {
    return this.m_hostTier;
  }

  public func JournalOf() -> wref<JournalManager> {
    return this.m_journal;
  }

  // The host plays a scene our V would share (Restrictions.reds: 40 m).
  public func HostSceneNear() -> Bool {
    let distance = this.DistanceToHost();
    return distance >= 0.0 && distance <= 40.0 && (this.StoryFlagsOf(this.m_host) & 16) != 0;
  }

  // How far our V is from the host's (a guest; -1: the host is not drawn).
  public func DistanceToHost() -> Float {
    return this.DistanceTo(this.m_host);
  }

  // How far our V is from another player's (-1: not known).
  public func DistanceTo(player: Uint32) -> Float {
    let at = TandemNative.RemotePosition(player);
    let ours = GetPlayer(this.GetGameInstance());
    if at.W < 0.5 || !IsDefined(ours) {
      return -1.0;
    }
    return Vector4.Distance(at, ours.GetWorldPosition());
  }

  // A remote player's puppet (null if none), through the main system.
  public func PuppetOf(player: Uint32) -> ref<GameObject> {
    let system = GameInstance.GetScriptableSystemsContainer(this.GetGameInstance()).Get(n"TandemSystem") as TandemSystem;
    return IsDefined(system) ? system.PuppetOf(player) : null;
  }

  // A short message (Text.reds).
  public func Notice(key: String, opt a: String, opt b: String) -> Void {
    TandemText.Notice(this.GetGameInstance(), key, a, b);
  }

  public func NameOf(player: Uint32) -> String {
    let name = TandemNative.PlayerName(player);
    return StrLen(name) > 0 ? name : s"player \(player)";
  }

  // ---- the session ----

  private func HandleEvents() -> Void {
    for event in TandemStory.TakeEvents() {
      // A join over in a new V's opening: only its end (EndOpening).
      switch this.m_openingDrop && event.kind != 2 ? -1 : event.kind {
        case 1:
          this.m_you = event.player;
          this.m_host = event.hash;
          // The co-op menu can switch a loaded game from guest to host.
          this.m_isHost = TandemNative.IsHost();
          if this.m_isHost {
            this.HostStart();
          } else {
            this.GuestJoin();
          }
          break;
        case 2:
          if IsDefined(this.m_interact) {
            this.m_interact.End();
          }
          if !this.m_isHost && this.m_you != 0u && TandemNative.Waiting() {
            this.GuestWait();
          } else if !this.m_isHost && this.m_you != 0u {
            this.GuestLeave();
          } else if this.m_waiting {
            // (A try that found nobody.)
          } else if this.m_you == 0u {
            // A session ended before the welcome while our join goes on (the
            // one the menu left, ending as the join connects; or a failed
            // attempt the join retries): held until the join is in or gives
            // up (coop-arrive-load let go twice in between).
            let status = TandemNative.SessionStatus();
            if TandemStory.JoinGoesOn(status.role, status.state) {
              TandemNative.Log("quest: own quests still held: the join tries again");
            } else {
              this.ReleaseEarly();
            }
          }
          if this.m_isHost {
            this.m_scenes.HostEnd();
            this.m_spectate.HostEnd();
            if IsDefined(this.m_world) {
              this.m_world.Leave(false, this.Now());
            }
            if IsDefined(this.m_openWorld) {
              this.m_openWorld.Leave(false, this.Now());
            }
          }
          this.EndPrivate();
          this.m_listen.Leave();
          this.ForgetTiers();
          this.m_you = 0u;
          // Left from the co-op menu with no other session chosen: solo again,
          // unless a co-op record of our V waits (Begin's own test): the trip
          // home loads our save as the session ends, and this event can be
          // read after that load, in the world the record is given in
          // (hostworld-leave, b32: the story ended there, never ticked again,
          // the gains never given).
          if !TandemStory.StoryOn() && !TandemWorldOverlay.RecordPending() {
            TandemNative.Log("story: off (no session)");
            this.End();
          }
          break;
        case 4:
          // Gone (it may have vanished mid-scene): no longer busy, nothing
          // of ours held for it.
          ArrayRemove(this.m_others, event.player);
          ArrayRemove(this.m_hiddenPuppets, event.player);
          this.ForgetTier(event.player);
          this.SetBusy(event.player, false);
          this.m_spectate.OnPlayerGone(event.player);
          if IsDefined(this.m_world) {
            this.m_world.OnPlayerGone(event.player);
          }
          break;
        case 3:
          if !ArrayContains(this.m_others, event.player) {
            ArrayPush(this.m_others, event.player);
          }
          if this.m_isHost {
            // A joiner gets the journal from the plugin's record; our scene
            // tier too. Nothing to do here but say so.
            TandemNative.Log(s"story: \(this.NameOf(event.player)) joins the story");
          }
          break;
        case 10:
          // The host's journal anew (our join, its load of a save): a story
          // effect of its V we wear may be from the world it left, and no
          // "off" comes for it. Off here; one it still has is said again
          // when it next comes on.
          if !this.m_isHost && ArraySize(this.m_effects) > 0 {
            TandemNative.Log(s"story: \(ArraySize(this.m_effects)) story effect(s) worn with the host taken off: its journal starts anew");
            this.TakeOffEffects();
          }
          this.m_inSnapshot = true;
          ArrayClear(this.m_snapshotHashes);
          ArrayClear(this.m_snapshotStates);
          break;
        case 11:
          this.OnHostJournal(event);
          break;
        case 12:
          this.ApplySnapshot();
          break;
        case 14:
          this.OnHostTracked(event.hash);
          break;
        case 20:
        case 21:
        case 22:
          this.m_phone.OnEvent(event);
          break;
        case 30:
        case 31:
        case 32:
        case 33:
          this.m_dialogue.OnEvent(event);
          break;
        case 49:
          this.m_objectives.OnHostObjectives();
          break;
        case 40:
          this.NoteTier(event.player, event.state, event.flags);
          if event.player == this.m_host && !this.m_isHost {
            this.m_hostTier = event.state;
            this.OnHostFlags(event.flags);
          }
          if event.player != this.m_you {
            this.SetBusy(event.player, (event.flags & 8) != 0);
            // A guest watching the host's moment is parked (Spectate.reds).
            this.m_spectate.OnPlayerFlags(event.player, event.flags);
          }
          break;
        case 42:
          this.OnHostEffect(event.reward, event.flags != 0);
          break;
        case 44:
          // The host's story restrictions (worn at the next check while in
          // its moment, Restrictions.reds).
          if !this.m_isHost {
            TandemNative.Log(s"story: the host has \(event.index) story restriction(s) on");
          }
          break;
        case 45:
          // The host's world prefabs (made true in ours at the next check).
          if !this.m_isHost && IsDefined(this.m_world) {
            this.m_world.OnHostPrefabs(event.index);
          }
          break;
        case 46:
          if IsDefined(this.m_world) {
            this.m_world.OnGates(event.player, event.flags);
          }
          break;
        case 48:
          // The host passed a point of no return: said once a session (GuestJoin), in the
          // short message (story-coop.md, decision 5).
          if !this.m_isHost && !this.m_noReturnTold {
            this.m_noReturnTold = true;
            TandemNative.Log("story: the host passed a point of no return: the ending follows, its credits send us home");
            this.Notice("Story-NoReturn", this.NameOf(this.m_host));
          }
          break;
        case 47:
          // The host's open-world activities done (shown on our pins at
          // the next check).
          if !this.m_isHost && IsDefined(this.m_openWorld) {
            this.m_openWorld.OnHost(event.index);
          }
          break;
        case 50:
        case 51:
        case 52:
        case 53:
        case 54:
        case 55:
        case 56:
        case 57:
        case 58:
        case 62:
        case 63:
        case 64:
        case 65:
        case 66:
          if !this.m_isHost {
            this.m_scenes.OnEvent(event);
          }
          break;
        case 70:
        case 71:
        case 72:
        case 73:
        case 74:
        case 75:
        case 76:
          // Another player's conversation, host or guest (Listen.reds).
          this.m_listen.OnEvent(event);
          break;
        case 41:
          // A reward our game lacks (a mod's; said on screen): not given.
          if TDBID.IsValid(event.reward) {
            this.OnReward(event.reward, event.hash);
          }
          break;
        case 60:
        case 61:
          if IsDefined(this.m_interact) {
            this.m_interact.OnEvent(event);
          }
          break;
        case 43:
          // A vehicle the host's quest gave while we took part (one our game
          // lacks is none: nothing to credit).
          if !this.m_isHost && TDBID.IsValid(event.reward) && IsDefined(this.m_garage) && this.m_garage.Earned(event.reward, event.hash, this.NameOf(this.m_host)) {
            this.m_ledger = TandemStory.CarryWords();
          }
          break;
        default:
          break;
      }
    }
  }

  // ---- host ----

  private func Listen() -> Void {
    if !this.m_listening {
      this.m_journal.RegisterScriptCallback(this, n"OnJournalState", gameJournalListenerType.State);
      this.m_journal.RegisterScriptCallback(this, n"OnJournalTracked", gameJournalListenerType.Tracked);
      this.m_listening = true;
    }
  }

  private func HostStart() -> Void {
    TandemNative.Log("story: hosting the story");
    this.Listen();
    this.m_dialogue.HostStart();
    this.m_objectives.HostStart();
    this.m_notes.HostStart();
    this.m_snapshotOwed = true;
    this.m_trackedOwed = true;
  }

  private func HostTick() -> Void {
    this.SendJournalNews();
    // The scene our game plays, for the guests to watch (Scenes.reds). A
    // conversation listened in is ours alone, as its class says, also once
    // its class reads unknown: waiting on its hub, it runs no node, and 3 s
    // on the classifier has no scene to name (Viktor's, pair-listen-host
    // 2026-12-22: staged to the guest as the host's story scene for 28 s).
    this.m_scenes.HostTick(this.Now(), this.m_ourTier, this.m_inPrivate || this.m_share == 1, this.m_dialogue.HubOpen());
    // The restrictions on our V a guest beside it shares.
    this.m_restrictions.HostTick(this.Now(), this.m_ourTier);
    this.m_objectives.HostTick(this.Now());
    this.m_notes.HostTick(this.Now());
    this.m_gigNotes.HostTick(this.Now(), this.m_others);
    // Our scripted moment, for the guests beside us to watch (Spectate.reds).
    // A conversation listened in is no moment to watch: the players near
    // hear it, one who walks off leaves it (scene-replay.md §14), never
    // taken back to watch it.
    // In another world (a braindance) it is one all the same: its talk counted
    // as listened in, and the guest was thrown out of our eyes (2027-01-01).
    let heard = this.m_share == 1 && !TandemElsewhere.Inside(this.GetGameInstance());
    this.m_spectate.HostTick(this.Now(), this.m_ourTier, this.m_inPrivate || heard);
  }

  // The journal as a host sends it: whole when owed (the session's start, a
  // save we loaded, a solo recording's start), then its changes, and the
  // tracked quest.
  private func SendJournalNews() -> Void {
    if this.m_snapshotOwed {
      this.m_snapshotOwed = false;
      // Our world anew (the session's start, a save we loaded): a hub or a
      // call the world before had up went with it, its end never said. The
      // guests kept the stand-in hub, and the call on their phones (with it
      // every line of ours shown as a call's, wherever they stood) until
      // our next one ended (read offline, 2026-12-13).
      this.m_dialogue.HostAnew();
      this.m_phone.HostAnew();
      let hashes: array<Uint32>;
      let states: array<Int32>;
      let notify: array<Bool>;
      this.Walk(hashes, states);
      for hash in hashes {
        ArrayPush(notify, false);
      }
      TandemStory.SendJournal(true, hashes, states, notify);
      this.m_objectives.FromSnapshot(hashes);
      ArrayClear(this.m_changedHashes);
      ArrayClear(this.m_changedStates);
      ArrayClear(this.m_changedNotify);
      let player = GetPlayer(this.GetGameInstance());
      this.m_ourTier = PlayerPuppet.GetSceneTier(player);
      TandemStory.SendState(this.m_ourTier, this.m_ourFlags);
    }
    if ArraySize(this.m_changedHashes) > 0 {
      TandemStory.SendJournal(false, this.m_changedHashes, this.m_changedStates, this.m_changedNotify);
      TandemNative.Log(s"journal: \(ArraySize(this.m_changedHashes)) change(s) sent");
      ArrayClear(this.m_changedHashes);
      ArrayClear(this.m_changedStates);
      ArrayClear(this.m_changedNotify);
    }
    if this.m_trackedOwed {
      this.m_trackedOwed = false;
      let tracked = this.m_journal.GetTrackedEntry();
      TandemStory.SendTracked(IsDefined(tracked) ? Cast<Uint32>(this.m_journal.GetEntryHash(tracked)) : 0u);
    }
  }

  // The recorder, solo (recorder_full: RecordSolo.reds): from the tick it
  // records, the journal, the tracked quest, our scene tier and flags, our
  // subtitles, hubs and calls (Dialogue.reds, Phone.reds) go out as a
  // host's game sends them. Not the scene replay, restrictions or moments:
  // they run for the guests beside our V.
  private func RecordStory() -> Void {
    let on = !this.InSession() && TandemRecord.Story();
    if NotEquals(on, this.m_recording) {
      this.m_recording = on;
      ArrayClear(this.m_changedHashes);
      ArrayClear(this.m_changedStates);
      ArrayClear(this.m_changedNotify);
      if on {
        TandemNative.Log("story: recording solo play");
        this.m_dialogue.HostStart();
        this.m_snapshotOwed = true;
        this.m_trackedOwed = true;
      }
    }
    if !on || !this.m_playing {
      return;
    }
    this.SendJournalNews();
    if TandemStory.FlagsDue(this.Now(), this.m_lastFlagsCheck) {
      this.m_lastFlagsCheck = this.Now();
      let flags = this.FlagsNow(true);
      if flags != this.m_ourFlags {
        this.m_ourFlags = flags;
        TandemStory.SendState(this.m_ourTier, flags);
      }
    }
  }

  // JournalManager callbacks (signature of JournalNotificationQueue's,
  // final.reds:341545).
  protected cb func OnJournalState(hash: Uint32, className: CName, notifyOption: JournalNotifyOption, changeType: JournalChangeType) -> Bool {
    TandemNative.HookRan(n"Story.TandemStorySystem.OnJournalState");
    let entry = this.m_journal.GetEntry(hash);
    if !IsDefined(entry) {
      return false;
    }
    if !this.IsHostInSession() {
      // A guest apart: our own gigs run, one may be done (OwnContent.reds,
      // on the tick: queued).
      if this.IsGuest() && this.m_apart {
        TandemStory.OwnJournalSeen(hash);
      }
      // Our own story (not a guest's mirror): which quest moved last.
      if !this.InSession() {
        let own = this.QuestOf(entry);
        if IsDefined(own) {
          this.m_lastQuest = Cast<Uint32>(this.m_journal.GetEntryHash(own));
          this.m_lastQuestAt = this.Now();
        }
      }
      // The recorder, solo: the change as a host sends it (RecordStory).
      if this.m_recording {
        ArrayPush(this.m_changedHashes, hash);
        ArrayPush(this.m_changedStates, EnumInt(this.m_journal.GetEntryState(entry)));
        ArrayPush(this.m_changedNotify, Equals(notifyOption, JournalNotifyOption.Notify));
      }
      return false;
    }
    ArrayPush(this.m_changedHashes, hash);
    ArrayPush(this.m_changedStates, EnumInt(this.m_journal.GetEntryState(entry)));
    ArrayPush(this.m_changedNotify, Equals(notifyOption, JournalNotifyOption.Notify));
    // Taking part: the quest this entry belongs to moved, with whoever is
    // near our V now (plugin: 150 m).
    let questEntry = this.QuestOf(entry);
    if IsDefined(questEntry) {
      let at = GetPlayer(this.GetGameInstance()).GetWorldPosition();
      TandemStory.QuestMoved(Cast<Uint32>(this.m_journal.GetEntryHash(questEntry)), at.X, at.Y, at.Z);
    }
  }

  protected cb func OnJournalTracked(hash: Uint32, className: CName, notifyOption: JournalNotifyOption, changeType: JournalChangeType) -> Bool {
    TandemNative.HookRan(n"Story.TandemStorySystem.OnJournalTracked");
    if this.SendsStory() {
      this.m_trackedOwed = true;
    }
  }

  // The gameJournalQuest above an entry (itself when it is one).
  public func QuestOf(entry: wref<JournalEntry>) -> wref<JournalEntry> {
    let current = entry;
    let depth = 0;
    while IsDefined(current) && depth < 16 {
      if IsDefined(current as JournalQuest) {
        return current;
      }
      current = this.m_journal.GetParentEntry(current);
      depth += 1;
    }
    return null;
  }

  // Every quest entry (with its phases, objectives, pins) and every contact
  // with its messages and replies that is not Inactive.
  private func Walk(out hashes: array<Uint32>, out states: array<Int32>) -> Void {
    let context: JournalRequestContext;
    context.stateFilter.active = true;
    context.stateFilter.succeeded = true;
    context.stateFilter.failed = true;
    context.stateFilter.inactive = false;
    let quests: array<wref<JournalEntry>>;
    this.m_journal.GetQuests(context, quests);
    for questEntry in quests {
      this.WalkEntry(questEntry, context.stateFilter, hashes, states, 0);
    }
    let contacts: array<wref<JournalEntry>>;
    this.m_journal.GetContacts(context, contacts);
    for contact in contacts {
      this.Add(contact, hashes, states);
      let conversations: array<wref<JournalEntry>>;
      this.m_journal.GetConversations(contact, conversations);
      for conversation in conversations {
        this.Add(conversation, hashes, states);
        let messages: array<wref<JournalEntry>>;
        let choices: array<wref<JournalEntry>>;
        this.m_journal.GetMessagesAndChoices(conversation, messages, choices);
        for message in messages {
          this.Add(message, hashes, states);
        }
        for choice in choices {
          this.Add(choice, hashes, states);
        }
      }
    }
  }

  private func WalkEntry(entry: wref<JournalEntry>, filter: JournalRequestStateFilter, out hashes: array<Uint32>, out states: array<Int32>, depth: Int32) -> Void {
    this.Add(entry, hashes, states);
    if depth >= 8 {
      return;
    }
    let children: array<wref<JournalEntry>>;
    this.m_journal.GetChildren(entry, filter, children);
    for child in children {
      this.WalkEntry(child, filter, hashes, states, depth + 1);
    }
  }

  private func Add(entry: wref<JournalEntry>, out hashes: array<Uint32>, out states: array<Int32>) -> Void {
    if !IsDefined(entry) {
      return;
    }
    let state: Int32 = EnumInt(this.m_journal.GetEntryState(entry));
    // 1 Inactive, 0 Undefined: not part of anyone's story.
    if state <= 1 {
      return;
    }
    let hash = Cast<Uint32>(this.m_journal.GetEntryHash(entry));
    if !ArrayContains(hashes, hash) {
      ArrayPush(hashes, hash);
      ArrayPush(states, state);
    }
  }

  // ---- guest ----

  // What we say to the host only as it changes, and it forgot with our line.
  private func SayAgain() -> Void {
    if IsDefined(this.m_gigNotes) {
      this.m_gigNotes.SayAgain();
    }
    if IsDefined(this.m_own) {
      this.m_own.SayAgain();
    }
  }

  private func GuestJoin() -> Void {
    // (Back after a lost line: freed already, and what it does now is its own.)
    let back = this.m_waiting;
    if this.m_waiting {
      this.m_waiting = false;
      this.SayAgain();
    }
    let game = this.GetGameInstance();
    TandemNative.Log("story: joining the host's story");
    // Told once a session, not once a world: a host met before that passed
    // one silenced the next host's (story-noreturn after soak-guest on one
    // game, 2026-12-21).
    this.m_noReturnTold = false;
    this.m_notes.GuestJoin();
    if IsDefined(this.m_world) {
      this.m_world.Joined();
    }
    // Held since the load (HoldEarly): the session's now.
    this.m_heldEarly = false;
    // Saving, locked twice (manager reason + IsSavingLocked) and no queued
    // autosave (final.reds:195179, :203134).
    if !this.m_saveLocked {
      this.m_saveLocked = true;
      SaveLocksManager.RequestSaveLockAdd(game, n"tandem");
      GameInstance.GetAutoSaveSystem(game).InvalidateAutoSaveRequests();
      TandemNative.Log("save: locked (tandem)");
    }
    // Our own scenes already playing are not quest nodes: they play on.
    let player = GetPlayer(game);
    if PlayerPuppet.GetSceneTier(player) > 1 {
      TandemNative.Log(s"story: our own scene (tier \(PlayerPuppet.GetSceneTier(player))) is playing as we join");
    }
    // Frozen by our word but not the plugin's (a freeze ended without us:
    // a test reset's "quest freeze off" while held from the load), frozen
    // again: the session ran with our own quests going on, their talk
    // choices offered (vendor-guest, 2026-12-21).
    if !this.m_frozen || !TandemStory.Frozen() {
      if TandemStory.FreezeAvailable() && TandemStory.Freeze(true) {
        this.m_frozen = true;
        TandemNative.Log("quest: own quests frozen");
      } else {
        // Said at every join: it explains a session with no journal.
        this.m_frozen = false;
        this.m_warnedNoFreeze = true;
        TandemNative.Log("story: own quests not frozen (tandem.ini quest_freeze = on, or a layout mismatch): the host's journal and texts are not mirrored; calls, lines, hubs and rewards are");
      }
    }
    this.m_ownFrees = !back;
    this.m_ownFreesAt = this.Now();
    this.m_ownTier = PlayerPuppet.GetSceneTier(player);
    // (Our flags by the next check: a host joined again has none of ours.)
    TandemStory.SendState(PlayerPuppet.GetSceneTier(player), 0);
    this.m_ourFlags = 0;
  }

  private func GuestTick() -> Void {
    this.m_objectives.GuestTick(this.Now());
    this.m_notes.GuestTick(this.NameOf(this.m_host));
    this.m_guestNotes.Tick(this.Now(), TandemGuestNotes.OnTheWay(this.GetGameInstance()));
    // An autosave may have been queued since (a quest checkpoint of an
    // open-world phase): dropped every few seconds while locked.
    if this.m_saveLocked && TandemStory.AutosaveDue(this.Now(), this.m_lastAutosaveDrop) {
      this.m_lastAutosaveDrop = this.Now();
      GameInstance.GetAutoSaveSystem(this.GetGameInstance()).InvalidateAutoSaveRequests();
    }
    this.m_company.Tick(this.Now());
    // Whether we watch the host's moment first: the holds follow it.
    this.m_spectate.GuestTick(this.Now());
    this.UpdateHolds();
    this.FollowEffects();
    this.KeepFreed(this.Now());
    this.m_scenes.GuestTick(this.Now());
    this.m_phone.GuestTick();
  }

  // The journal entry's state before the mirror first changed it.
  private func Touch(hash: Uint32, entry: wref<JournalEntry>) -> Void {
    if !ArrayContains(this.m_touched, hash) {
      ArrayPush(this.m_touched, hash);
      ArrayPush(this.m_touchedBefore, EnumInt(this.m_journal.GetEntryState(entry)));
    }
  }

  private func SetEntry(hash: Uint32, state: Int32, notify: Bool) -> Bool {
    let entry = this.m_journal.GetEntry(hash);
    if !IsDefined(entry) {
      this.m_unknownEntries += 1;
      return false;
    }
    // What else this change moves, as it was first (its ancestors, its
    // Active descendants: MovedBy), then the entry: the leave puts them
    // back too (an ancestor activated here was never put back, nor counted).
    for moved in this.MovedBy(entry, state) {
      this.Touch(Cast<Uint32>(this.m_journal.GetEntryHash(moved)), moved);
    }
    this.Touch(hash, entry);
    this.m_journal.ChangeEntryStateByHash(hash, IntEnum<gameJournalEntryState>(state), notify ? JournalNotifyOption.Notify : JournalNotifyOption.DoNotNotify);
    return true;
  }

  // The entries one change to `want` moves beside its own (engine story.md
  // §13.99; story::MovesOnSet): its ancestors top down (Active climbs
  // them), its Active descendants through Active children (Succeeded and
  // Failed end them), a phone choice group's choices, a choice's siblings.
  private func MovedBy(entry: wref<JournalEntry>, want: Int32) -> array<wref<JournalEntry>> {
    let moved: array<wref<JournalEntry>>;
    let choice = 0;
    if IsDefined(entry as JournalPhoneChoiceGroup) {
      choice = 1;
    } else if IsDefined(entry as JournalPhoneChoiceEntry) {
      choice = 2;
    }
    let moves = TandemStory.MovesOnSet(want, EnumInt(this.m_journal.GetEntryState(entry)), choice);
    if (moves & 1) != 0 {
      let up: array<wref<JournalEntry>>;
      let parent = this.m_journal.GetParentEntry(entry);
      while IsDefined(parent) && ArraySize(up) < 16 {
        ArrayInsert(up, 0, parent);
        parent = this.m_journal.GetParentEntry(parent);
      }
      for one in up {
        ArrayPush(moved, one);
      }
    }
    if (moves & 2) != 0 {
      this.ActiveBelow(entry, moved, 0);
    }
    if (moves & 4) != 0 {
      this.ChildrenOf(entry, moved);
    }
    if (moves & 8) != 0 {
      this.ChildrenOf(this.m_journal.GetParentEntry(entry), moved);
    }
    return moved;
  }

  // Its Active children, and theirs, as a Succeeded or Failed ends them.
  private func ActiveBelow(entry: wref<JournalEntry>, out moved: array<wref<JournalEntry>>, depth: Int32) -> Void {
    if depth >= 12 {
      return;
    }
    let filter: JournalRequestStateFilter;
    filter.active = true;
    let children: array<wref<JournalEntry>>;
    this.m_journal.GetChildren(entry, filter, children);
    for child in children {
      ArrayPush(moved, child);
      this.ActiveBelow(child, moved, depth + 1);
    }
  }

  private func ChildrenOf(entry: wref<JournalEntry>, out moved: array<wref<JournalEntry>>) -> Void {
    if !IsDefined(entry) {
      return;
    }
    let filter: JournalRequestStateFilter;
    filter.active = true;
    filter.inactive = true;
    filter.succeeded = true;
    filter.failed = true;
    let children: array<wref<JournalEntry>>;
    this.m_journal.GetChildren(entry, filter, children);
    for child in children {
      ArrayPush(moved, child);
    }
  }

  // An entry's state in our journal (-1: not in our game).
  private func StateOf(hash: Uint32) -> Int32 {
    let entry = this.m_journal.GetEntry(hash);
    if !IsDefined(entry) {
      return -1;
    }
    let state: Int32 = EnumInt(this.m_journal.GetEntryState(entry));
    return state;
  }

  // Undefined (never set), Inactive and not in our game are the same to the
  // game: not part of anyone's story.
  private func SameState(now: Int32, before: Int32) -> Bool {
    return TandemStory.SameState(now, before);
  }

  // Entries back to their states before the mirror, checked; returns how
  // many are not as they were. One ChangeEntryStateByHash changes more than
  // its entry (engine story.md §13.99): so each pass first keeps what its
  // changes will move (MovedBy: an Inactive phase between a finished quest
  // and an Active entry below it, climbed through by that entry's Active),
  // then sets the entries in story::PutBackStep's three phases, the last
  // deepest first, again until a pass changes nothing; what is left is
  // logged entry by entry (the first few).
  private func RestoreEntries(given: array<Uint32>, givenBefore: array<Int32>, what: String) -> Int32 {
    let hashes: array<Uint32>;
    let befores: array<Int32>;
    let i = 0;
    while i < Min(ArraySize(given), ArraySize(givenBefore)) {
      ArrayPush(hashes, given[i]);
      ArrayPush(befores, givenBefore[i]);
      i += 1;
    }
    let count = ArraySize(hashes);
    let passes = 0;
    let changed = 1;
    let firstPass = 0;
    // Each entry written alone where the engine allows it (no climb, no
    // end: a done quest with an Active objective right under it, as the game
    // left it, comes back so); else the phases, which cannot make that.
    if TandemStory.SetsAlone() {
      firstPass = this.RestoreAlone(hashes, befores);
      changed = 0;
      passes = 1;
    }
    while TandemStory.AnotherPass(changed, passes) {
      this.KeepMoved(hashes, befores);
      changed = 0;
      let phase = 1;
      while phase <= TandemStory.PutBackPhases() {
        changed += this.RestorePhase(phase, hashes, befores);
        phase += 1;
      }
      if passes == 0 {
        firstPass = changed;
      }
      passes += 1;
    }
    let mismatches = 0;
    i = 0;
    while i < ArraySize(hashes) {
      let now = this.StateOf(hashes[i]);
      if !this.SameState(now, befores[i]) {
        mismatches += 1;
        this.LogMismatch(s"\(what): not as before", hashes[i], befores[i], now, mismatches);
      }
      i += 1;
    }
    TandemNative.Log(s"journal: \(what): \(count) entries put back (\(ArraySize(hashes) - count) moved beside them, \(firstPass) set, \(passes) passes\(TandemStory.SetsAlone() ? ", each alone" : "")), \(mismatches) not as before");
    return mismatches;
  }

  // Every entry to its state before, written alone (TandemStory.
  // SetEntryAlone): a Failed one now Inactive through Active (the engine
  // refuses Failed there). How many were written.
  private func RestoreAlone(hashes: array<Uint32>, befores: array<Int32>) -> Int32 {
    let notify = EnumInt(JournalNotifyOption.DoNotNotify);
    let written = 0;
    let i = 0;
    while i < ArraySize(hashes) {
      let entry = this.m_journal.GetEntry(hashes[i]);
      let now = this.StateOf(hashes[i]);
      if IsDefined(entry) && !this.SameState(now, befores[i]) {
        let want = befores[i] <= 1 ? 1 : befores[i];
        if want == 4 && now <= 1 {
          TandemStory.SetEntryAlone(this.m_journal, entry, 2, notify);
        }
        if TandemStory.SetEntryAlone(this.m_journal, entry, want, notify) > 0 {
          written += 1;
        }
      }
      i += 1;
    }
    return written;
  }

  // One entry not as before, its state at the join beside (-1: not in our
  // journal then): the first five said, every one at debug.
  private func LogMismatch(what: String, hash: Uint32, expected: Int32, now: Int32, n: Int32) -> Void {
    let k = ArrayFindFirst(this.m_baseHashes, hash);
    let joined = k >= 0 && k < ArraySize(this.m_baseStates) ? this.m_baseStates[k] : -1;
    if n <= 5 {
      this.LogEntry(s"\(what) (\(joined) at the join)", hash, expected, now);
    } else {
      TandemNative.LogDebug(s"journal: \(what): \(hash) expected \(expected) now \(now), \(joined) at the join");
    }
  }

  // Beside the entries a pass will set, what those changes move (MovedBy)
  // and is not in the list yet, as it is now.
  private func KeepMoved(out hashes: array<Uint32>, out befores: array<Int32>) -> Void {
    let count = ArraySize(hashes);
    let i = 0;
    while i < count {
      let entry = this.m_journal.GetEntry(hashes[i]);
      let now = this.StateOf(hashes[i]);
      let want = TandemStory.PutBackStep(1, now, befores[i]);
      if want < 0 {
        want = TandemStory.PutBackStep(3, now, befores[i]);
      }
      if IsDefined(entry) && want >= 0 {
        for moved in this.MovedBy(entry, want) {
          let hash = Cast<Uint32>(this.m_journal.GetEntryHash(moved));
          if !ArrayContains(hashes, hash) {
            ArrayPush(hashes, hash);
            ArrayPush(befores, EnumInt(this.m_journal.GetEntryState(moved)));
          }
        }
      }
      i += 1;
    }
  }

  // One phase of the put-back (story::PutBackStep); the last deepest first.
  // How many entries it changed.
  private func RestorePhase(phase: Int32, hashes: array<Uint32>, befores: array<Int32>) -> Int32 {
    let depths: array<Int32>;
    let deepest = 0;
    for hash in hashes {
      let depth = phase == TandemStory.PutBackPhases() ? this.DepthOf(hash) : 0;
      ArrayPush(depths, depth);
      deepest = Max(deepest, depth);
    }
    let changed = 0;
    let depth = deepest;
    while depth >= 0 {
      let i = 0;
      while i < ArraySize(hashes) {
        let want = depths[i] == depth ? TandemStory.PutBackStep(phase, this.StateOf(hashes[i]), befores[i]) : -1;
        if want >= 0 {
          this.m_journal.ChangeEntryStateByHash(hashes[i], IntEnum<gameJournalEntryState>(want), JournalNotifyOption.DoNotNotify);
          changed += 1;
        }
        i += 1;
      }
      depth -= 1;
    }
    return changed;
  }

  // How many ancestors an entry has (0: none, or not in our game).
  private func DepthOf(hash: Uint32) -> Int32 {
    let depth = 0;
    let entry = this.m_journal.GetEntry(hash);
    if !IsDefined(entry) {
      return 0;
    }
    let parent = this.m_journal.GetParentEntry(entry);
    while IsDefined(parent) && depth < 16 {
      depth += 1;
      parent = this.m_journal.GetParentEntry(parent);
    }
    return depth;
  }

  // One entry that is not as expected, with its class and parent: which of
  // the engine's rules moved it.
  private func LogEntry(what: String, hash: Uint32, expected: Int32, now: Int32) -> Void {
    let entry = this.m_journal.GetEntry(hash);
    if !IsDefined(entry) {
      TandemNative.Log(s"journal: \(what): \(hash) (not in our game) expected \(expected)");
      return;
    }
    let parent = this.m_journal.GetParentEntry(entry);
    let parentHash = 0u;
    let parentState = -1;
    if IsDefined(parent) {
      parentHash = Cast<Uint32>(this.m_journal.GetEntryHash(parent));
      parentState = EnumInt(this.m_journal.GetEntryState(parent));
    }
    TandemNative.Log(s"journal: \(what): \(hash) \(NameToString(entry.GetClassName())) \(entry.GetId()) expected \(expected) now \(now), parent \(parentHash) \(parentState), gig \(this.GigEntry(hash))");
  }

  // Leave: our whole journal against the baseline (the session's first
  // snapshot). An entry of the baseline the mirror never touched must be as
  // it was (an engine rule may have moved it), except our gigs after a time
  // apart (our game's then); an entry new since the join is our own game's
  // (an open-world phase ran), kept and counted. Returns the differences.
  private func CheckBaseline() -> Int32 {
    if ArraySize(this.m_baseHashes) == 0 {
      return 0;
    }
    let now: array<Uint32>;
    let nowStates: array<Int32>;
    this.Walk(now, nowStates);
    let differ = 0;
    let checked = 0;
    let i = 0;
    while i < ArraySize(this.m_baseHashes) {
      let hash = this.m_baseHashes[i];
      if !ArrayContains(this.m_touched, hash) && !(this.m_wasApart && this.GigEntry(hash)) {
        checked += 1;
        let state = this.StateOf(hash);
        if !this.SameState(state, this.m_baseStates[i]) {
          differ += 1;
          if differ <= 5 {
            this.LogEntry("leave: not as at the join", hash, this.m_baseStates[i], state);
          }
        }
      }
      i += 1;
    }
    let added = 0;
    i = 0;
    while i < ArraySize(now) {
      if !ArrayContains(this.m_baseHashes, now[i]) && !ArrayContains(this.m_touched, now[i]) {
        added += 1;
        if added <= 5 {
          this.LogEntry("leave: new since the join (kept)", now[i], 1, nowStates[i]);
        }
      }
      i += 1;
    }
    TandemNative.Log(s"journal: own entries: \(ArraySize(this.m_baseHashes)) at the join, \(ArraySize(now)) now (\(checked) untouched checked, \(differ) differ; \(added) new, kept)");
    return differ;
  }

  private func OnHostJournal(event: TandemStoryEvent) -> Void {
    if !this.Mirroring() {
      return;
    }
    if this.m_inSnapshot {
      ArrayPush(this.m_snapshotHashes, event.hash);
      ArrayPush(this.m_snapshotStates, event.state);
      return;
    }
    this.HostHeard(event.hash, event.state);
    // Apart, a gig is its starter's: the host's gig entries are not ours
    // to show (we see them when we help: grouped).
    if this.OwnGigEntry(event.hash) {
      return;
    }
    // A change of the host's story, with its toast and sound when the
    // host's had one (JournalNotificationQueue.OnJournalUpdate, :341545).
    this.SetEntry(event.hash, event.state, event.flags != 0);
    this.NoteJournal(event.hash, event.state);
  }

  private func ApplySnapshot() -> Void {
    this.m_inSnapshot = false;
    if !this.Mirroring() {
      return;
    }
    this.m_unknownEntries = 0;
    // Our own story out of sight: entries the host's snapshot lacks go
    // Inactive (put back on leave).
    let own: array<Uint32>;
    let ownStates: array<Int32>;
    this.Walk(own, ownStates);
    // The baseline: our journal before the mirror's first change of the
    // session (a later snapshot finds it partly hidden already).
    if ArraySize(this.m_baseHashes) == 0 && ArraySize(this.m_touched) == 0 {
      this.m_baseHashes = own;
      this.m_baseStates = ownStates;
    }
    let hidden = 0;
    for hash in own {
      if !ArrayContains(this.m_snapshotHashes, hash) && !this.OwnGigEntry(hash) && this.SetEntry(hash, 1, false) {
        hidden += 1;
      }
    }
    // Twice: an entry applied before its parent is applied again after it.
    let pass = 0;
    while pass < 2 {
      let i = 0;
      while i < ArraySize(this.m_snapshotHashes) {
        // Apart, the host's gig entries are not ours to show (OnHostJournal).
        if !this.OwnGigEntry(this.m_snapshotHashes[i]) {
          this.SetEntry(this.m_snapshotHashes[i], this.m_snapshotStates[i], false);
        }
        i += 1;
      }
      pass += 1;
    }
    TandemNative.Log(s"journal: snapshot \(ArraySize(this.m_snapshotHashes)) entries (\(this.m_unknownEntries / 2) unknown here), \(hidden) own entries hidden");
  }

  private func OnHostTracked(hash: Uint32) -> Void {
    if !this.Mirroring() {
      return;
    }
    if !this.m_ownTrackedKept {
      let own = this.m_journal.GetTrackedEntry();
      this.m_ownTracked = IsDefined(own) ? Cast<Uint32>(this.m_journal.GetEntryHash(own)) : 0u;
      this.m_ownTrackedKept = true;
    }
    // Applied on join and when the host changes it; we may track something
    // else after (TrackEntry, final.reds:196701).
    let entry = this.m_journal.GetEntry(hash);
    if IsDefined(entry) {
      this.m_journal.TrackEntry(entry);
      TandemNative.Log(s"journal: tracking the host's \(hash)");
    } else if hash == 0u {
      this.m_journal.UntrackEntry();
    }
  }

  // The leave's journal (GuestLeave): with the trip home (`home`) nothing,
  // our own save loads next; else every touched entry as it was, the whole
  // journal checked against the baseline, our own tracked quest again.
  // How many entries differ.
  private func PutJournalBack(home: Bool) -> Int32 {
    if home {
      TandemNative.Log(s"journal: not put back in place (\(ArraySize(this.m_touched)) entries): the trip home loads our own save");
      this.m_ownTrackedKept = false;
      return 0;
    }
    let mismatches = 0;
    if ArraySize(this.m_touched) > 0 {
      mismatches = this.RestoreEntries(this.m_touched, this.m_touchedBefore, "leave");
    }
    mismatches += this.CheckBaseline();
    if this.m_ownTrackedKept {
      let own = this.m_journal.GetEntry(this.m_ownTracked);
      if IsDefined(own) {
        this.m_journal.TrackEntry(own);
      } else {
        this.m_journal.UntrackEntry();
      }
      this.m_ownTrackedKept = false;
    }
    return mismatches;
  }

  // Our line lost, waited for in place (session.md, "Coming back by
  // itself"): what the host's moment held of our V is let go, its scenes,
  // calls and choices closed. Its world, its journal, our own story's freeze
  // and the save's lock stay: the welcome finds them (GuestJoin), or the
  // wait's end leaves (Tick, GuestLeave).
  private func GuestWait() -> Void {
    TandemNative.Log("story: our line is lost: waiting in the host's world");
    this.m_waiting = true;
    this.m_phone.Leave(false);
    this.m_dialogue.Close();
    if IsDefined(this.m_guestNotes) {
      this.m_guestNotes.Forget();
    }
    this.m_scenes.Leave();
    this.m_company.Leave();
    this.m_spectate.Leave();
    this.ReleaseHolds();
    this.TakeOffEffects();
    this.m_hostFlags = 0;
    this.m_hostTier = 0;
  }

  // At home: no session, our own world playing. Waiting for a lost line is no
  // solo play; nor is the moment between a session's end and the load of our
  // own save, the world still the host's (what was made to stand "at home" in
  // it was gone with it, and counted: own-hustle-saved, 2026-12-27).
  private func Solo() -> Bool {
    return !this.m_waiting && TandemStory.Solo(this.m_you, this.m_playing) && !TandemWorldOverlay.TripHome();
  }

  // A load with no session: our own content done in co-op still made to stand
  // or put right (one a save counts and the world has open), and its people
  // sent away, with nothing else of the story side begun. It ends once all is
  // at rest, or a session begins the story.
  private let m_ownAtHome: Bool;

  private func BeginOwnAtHome() -> Void {
    if this.m_inGame || this.m_ownAtHome {
      return;
    }
    TandemStory.CarryLoad(this.m_ledger);
    let keys = TandemStory.OwnKeys();
    if ArraySize(keys) == 0 {
      return;
    }
    this.m_ownAtHome = true;
    this.m_playing = false;
    this.m_attachedAt = this.Now();
    this.m_journal = GameInstance.GetJournalManager(this.GetGameInstance());
    this.m_own = new TandemOwnContent();
    this.m_own.Start(this.GetGameInstance(), this);
    this.OwnAtHomeNext();
  }

  private func OwnAtHomeNext() -> Void {
    let tick = new TandemOwnAtHomeTick();
    tick.system = this;
    GameInstance.GetDelaySystem(this.GetGameInstance()).DelayCallback(tick, 0.5, false);
  }

  public func OwnAtHomeTick() -> Void {
    if !this.m_ownAtHome || this.m_inGame {
      this.m_ownAtHome = false;
      return;
    }
    this.m_playing = TandemStory.Playing(this.m_playing, this.Now(), this.m_attachedAt);
    this.m_own.StoryTick(this.Now(), this.Solo(), false, false);
    if this.m_own.AtRest() {
      this.m_ownAtHome = false;
      TandemNative.Log("own: our own content done in co-op stands in this world");
      return;
    }
    this.OwnAtHomeNext();
  }

  // (Waiting for a lost line: the record goes on as in the session, the
  // host's values rest as they are.)
  private func HostWorldTick() -> Void {
    if IsDefined(this.m_hostWorld) {
      this.m_hostWorld.Tick(this.Now(), this.m_isHost, this.m_you != 0u || this.m_waiting, this.m_playing && !this.m_waiting);
    }
  }

  // Waiting for a lost line: over with no session again, out of the host's story.
  // Meanwhile our V is safe and does nothing the host would never hear of: no
  // fight, no loot, no door, no talk; it walks, and drives the car it is in.
  private func WaitTick() -> Void {
    if this.m_waiting && this.m_you == 0u && TandemNative.Waiting() {
      this.m_restrictions.GuestTick(this.Now(), [t"GameplayRestriction.NoCombat", t"GameplayRestriction.NoWorldInteractions", t"BaseStatusEffect.Invulnerable"]);
      TandemLanding.SetDown(this.GetGameInstance());
      return;
    }
    if this.m_waiting && !TandemNative.Waiting() && this.m_you == 0u && TandemNative.You() == 0u {
      this.m_waiting = false;
      this.GuestLeave();
    }
  }

  // Leaving (we quit, or the host is gone): close what the mirrors opened,
  // put the journal back, resume our own quests, unlock saving.
  private func GuestLeave() -> Void {
    this.m_ownFreed = 0.0;
    this.m_ownFrees = false;
    TandemNative.Log("story: leaving the host's story");
    // The host's quest props first: our own quests test our inventory.
    this.RemoveSessionItems();
    // Our own content's rewards still waiting, matched now.
    if IsDefined(this.m_own) {
      this.m_own.Leave(this.Now());
    }
    this.m_phone.Leave(true);
    this.m_dialogue.Close();
    if IsDefined(this.m_guestNotes) {
      this.m_guestNotes.Forget();
      this.m_gigNotes.Forget();
    }
    this.m_objectives.ClearPins();
    this.m_scenes.Leave();
    this.m_listen.Leave();
    this.m_company.Leave();
    this.m_spectate.Leave();
    // What we loaded of the host's world (its quest interiors), off again.
    if IsDefined(this.m_world) {
      this.m_world.Leave(true, this.Now());
    }
    this.ReleaseHolds();
    this.TakeOffEffects();
    // Back to the default before the journal is put back (our own gig
    // entries given back meanwhile are no longer in the touched list).
    this.m_apart = false;
    this.m_apartByHand = false;
    TandemStory.Grouped(true);
    this.m_hostFlags = 0;
    this.m_hostTier = 0;
    // One way home (story-coop.md, decision 7): with the host's world on
    // ours, our own save loads next and brings our journal back whole;
    // nothing is put back in place (a put-back checked against a world
    // still the host's told the player its story was damaged, as it loaded).
    // Else (tandem.ini host_world = off, or no join's save: registered)
    // every entry the mirror changed, as it was; then the whole journal
    // against the baseline (what the engine's rules changed beside them).
    let home = TandemWorldOverlay.TripHome();
    let mismatches = this.PutJournalBack(home);
    // Our activity pins as our own world has them (nothing of the host's
    // reaches our save): after the journal is put back, whose entries the
    // engine's pins follow (an activity's pin read done after the put-back
    // of its entry, openworld-guest 2026-11-28); looked at again for a few
    // seconds (AfterLeave).
    if IsDefined(this.m_openWorld) {
      this.m_openWorld.Leave(true, this.Now());
    }
    let restored = ArraySize(this.m_touched);
    // What we did with the host, for the next save.
    this.Persist();
    ArrayClear(this.m_touched);
    ArrayClear(this.m_touchedBefore);
    ArrayClear(this.m_baseHashes);
    ArrayClear(this.m_baseStates);
    ArrayClear(this.m_given);
    ArrayClear(this.m_givenStates);
    this.m_wasApart = false;
    if !home {
      TandemNative.Log(mismatches == 0 ? s"journal: restored, digest matches baseline (\(restored) entries)" : s"journal: restore mismatch: \(mismatches) of \(restored) entries differ");
    }
    let lost = this.EndFreeze();
    if !home && (mismatches > 0 || lost || this.m_journalDamaged) {
      // Never a save that differs from our own story: saving stays locked;
      // the way out is our last save. Once damaged, a later session's clean
      // restore does not unlock it either (it restores the damaged journal).
      this.m_journalDamaged = true;
      TandemNative.Log("save: stays locked (our story could not be put back exactly): load your last save");
      this.Notice("Story-NotRestored");
      return;
    }
    if this.m_saveLocked {
      this.m_saveLocked = false;
      SaveLocksManager.RequestSaveLockRemove(this.GetGameInstance(), n"tandem");
      TandemNative.Log(home ? "save: the story's lock is off; locked on, as our way home is our own save (Saves.reds)" : "save: unlocked");
    }
    // Our story is ours again. What follows (go on in place, one save, a
    // reload: tandem.ini `leave`) is Saves.reds', once nothing else of the
    // session is left either; the next save keeps our V's gains and the
    // co-op reward ledger.
    TandemNative.Log("save: our story is back as it was");
  }

  // The leave's end of our freeze. True: signals of our own story were lost
  // (more than could be held, or a give-back that could not run them).
  private func EndFreeze() -> Bool {
    if !this.m_frozen {
      return false;
    }
    this.m_frozen = false;
    if TandemWorldOverlay.TripHome() {
      // The host's world is still on ours (its facts): a held signal given
      // back now would run our story on them. Our own save loads next.
      TandemStory.FreezeDrop();
      TandemNative.Log(s"quest: own quests resumed (\(TandemStory.FreezeReport()))");
      return false;
    }
    let lost = TandemStory.FreezeLost();
    TandemStory.Freeze(false);
    // (Read again: the give-back's own losses are said after it.)
    lost = TandemStory.FreezeLost() || lost;
    TandemNative.Log(s"quest: own quests resumed (\(TandemStory.FreezeReport()))");
    return lost;
  }

  // What of the host's story is still in our game (Saves.reds; the bits are
  // core/progress.hpp's): 1 its journal, our story on hold, our lock or its
  // quest props in our inventory;
  // 16 what we hold for its scenes (combat, god mode, story effects).
  public func LeftOver() -> Int32 {
    return TandemStory.LeftOver(this.m_saveLocked, this.m_frozen, ArraySize(this.m_touched), this.m_ownTrackedKept, this.SessionItemsLeft(), this.m_holdCombat, this.m_holdGod, ArraySize(this.m_effects));
  }

  // ---- the host's scenes, near or far (design §2.3, §5.1) ----

  private func UpdateHolds() -> Void {
    let distance = this.DistanceToHost();
    let tier = this.HostSceneTier();
    // Near the host's scene (30 m): weapons down from tier 3, safe from 4.
    let wantCombat = TandemStory.HoldsCombat(distance, tier);
    let wantGod = TandemStory.HoldsGod(distance, tier);
    let player = GetPlayer(this.GetGameInstance());
    if !IsDefined(player) {
      return;
    }
    if NotEquals(wantCombat, this.m_holdCombat) {
      this.m_holdCombat = wantCombat;
      TandemNative.Log(s"story: weapons \(wantCombat ? "lowered" : "free") (host tier \(this.m_hostTier), \(distance) m)");
    }
    // Invulnerable is a status effect: script god mode does not protect V
    // (engine-knowledge §13.11).
    this.m_holdGod = wantGod;
    // Both go on and off with the host's story restrictions, through one
    // ledger (Restrictions.reds): an effect held for both, or our own
    // game's, is never taken off by the other.
    // Watching the host's moment (Spectate.reds): our V parked, still and
    // safe, through the same ledger (the host's own set is not worn then).
    // Which holds: the posture's (core story::Posture, asked by
    // Spectate.reds just before).
    let records = [t"GameplayRestriction.NoCombat", t"BaseStatusEffect.Invulnerable", t"GameplayRestriction.NoMovement", t"GameplayRestriction.NoCameraControl"];
    let holds: array<TweakDBID>;
    let asked = this.m_spectate.Asking();
    for hold in TandemStory.PostureHolds(asked) {
      // (Only asked to watch: our V is not parked, the weapons' hold alone.)
      // (Watching with our V left standing: still, and as easily hurt as ever.)
      if hold == 0 || !asked && (hold != 1 || !this.m_spectate.Watching() || this.m_spectate.Gone()) {
        ArrayPush(holds, records[hold]);
      }
    }
    this.m_restrictions.GuestTick(this.Now(), holds);
    // Far from a cinematic: offered to join (once per scene). Not while
    // watching it: we follow the host's camera wherever it goes.
    // The key pressed on the offer (OnAction only notes it).
    if this.m_offerPressed {
      this.m_offerPressed = false;
      if this.m_offerOpen {
        this.AcceptOffer();
      }
    }
    // Never across a gate our own story keeps closed (StoryWorld's
    // GateBetween: the join would carry our V through it).
    if TandemStory.PostureJoinGated() {
      TandemNative.Log("story: join offer not shown: a gate our story keeps closed lies between us and the host");
    }
    // Ours is up only while it is the one offer on the key (the place to
    // watch from, the host's eyes and "Stop watching" share Choice1).
    if TandemStory.PostureOffer() == 1 {
      if !this.m_offerOpen {
        this.m_offerOpen = true;
        this.Notice("Story-SceneStarted", this.NameOf(this.m_host));
        this.m_offerHeld = false;
        // The hint bar draws the player's own binding for the offers' key
        // (TandemOfferKey: the phone key, never the interaction's).
        TandemText.Hint(this.GetGameInstance(), n"TandemScene", TandemOfferKey.Name(), true, TandemText.F("Story-Join", this.NameOf(this.m_host)), inkInputHintHoldIndicationType.Press);
        GetPlayer(this.GetGameInstance()).RegisterInputListener(this, TandemOfferKey.Name());
        TandemNative.Log("story: join offer shown");
      }
    } else {
      this.CloseOffer();
    }
  }

  private func CloseOffer() -> Void {
    if this.m_offerOpen {
      this.m_offerOpen = false;
      TandemText.Hint(this.GetGameInstance(), n"TandemScene", TandemOfferKey.Name(), false, "", inkInputHintHoldIndicationType.Press);
      GetPlayer(this.GetGameInstance()).UnregisterInputListener(this, TandemOfferKey.Name());
    }
  }

  protected cb func OnAction(action: ListenerAction, consumer: ListenerActionConsumer) -> Bool {
    TandemNative.HookRan(n"Story.TandemStorySystem.OnAction");
    if !this.m_offerOpen {
      return false;
    }
    let step = TandemOfferKey.Step(this.GetGameInstance(), action, this.m_offerHeld);
    if step == 1 {
      this.m_offerHeld = true;
    } else if step == 2 {
      this.m_offerHeld = false;
    } else if step == 3 {
      // Acted on at the tick (UpdateHolds): the regroup is the travel's.
      this.m_offerPressed = true;
    }
  }

  // The offer taken: our V goes to the host's by the regroup action
  // (TandemTravel.RegroupTo: the fast travel's loading screen or a hop, our
  // own fast travel locks, the host told "NAME is on the way"). When it
  // cannot go now (locked: the travel's own notice says so) the offer
  // stays, to be pressed again. False: nothing to accept, or not gone.
  public func AcceptOffer() -> Bool {
    if !this.m_offerOpen {
      TandemNative.Log("story: no join offer to accept");
      return false;
    }
    let name = this.NameOf(this.m_host);
    if !TandemTravel.RegroupTo(this.GetGameInstance(), this.m_host) {
      TandemNative.Log(s"story: join offer accepted: cannot go to \(name) now (the offer stays)");
      return false;
    }
    this.CloseOffer();
    TandemStory.PostureTaken(1);
    TandemNative.Log(s"story: join offer accepted: on the way to \(name)");
    return true;
  }

  private func ReleaseHolds() -> Void {
    // The holds and the host's restrictions: what we put on comes off.
    this.m_restrictions.Leave();
    this.m_holdCombat = false;
    this.m_holdGod = false;
    this.CloseOffer();
  }

  // Our scene tier changed (PlayerPuppet.OnSceneTierChange, final.reds:43746).
  public func OnOurTier(tier: Int32) -> Void {
    this.m_ourTier = tier;
    if this.InSession() || this.m_recording {
      TandemStory.SendState(tier, this.m_ourFlags);
      if this.m_isHost {
        TandemNative.Log(s"story: our scene tier \(tier)");
      }
    }
  }

  // ---- Johnny, Songbird, braindances (design §2.6, §2.10) ----

  // The host's scene tier as a guest lives it: playing as Johnny (a
  // takeover, a flashback, "Johnny drives") or in a braindance counts as a
  // cinematic: weapons down and safe near the host, an offer to join far away.
  private func HostSceneTier() -> Int32 {
    // A private scene is nobody else's: no holds, no offer. Nor is a
    // host away from its body in another world, or our V in one
    // (Elsewhere.reds): there is no scene here to hold us for or to join.
    let game = this.GetGameInstance();
    return TandemStory.GuestTier(this.m_hostFlags, this.m_hostTier, TandemElsewhere.IsAwayFromBody(game, this.m_host), TandemElsewhere.Inside(game));
  }

  // Host: our flags (UI_PlayerStats.isReplacer, final.reds:83411;
  // Braindance.IsActive, :48378), sent when they change.
  private func SendFlags() -> Void {
    if !TandemStory.FlagsDue(this.Now(), this.m_lastFlagsCheck) {
      return;
    }
    this.m_lastFlagsCheck = this.Now();
    let flags = this.FlagsNow(this.m_isHost);
    this.m_spectate.KeepSpectatorsHidden();
    if flags != this.m_ourFlags {
      this.m_ourFlags = flags;
      TandemStory.SendState(this.m_ourTier, flags);
      TandemNative.Log(s"story: our story flags \(flags) (1 braindance, 2 Johnny, 8 private, 16 moment, 32 spectating, 64 to watch, 128 no fast travel)");
    }
  }

  // Our story flags as the game has them now (as a host's or a guest's).
  private func FlagsNow(host: Bool) -> Int32 {
    let boards = GameInstance.GetBlackboardSystem(this.GetGameInstance());
    let braindance = boards.Get(GetAllBlackboardDefs().Braindance).GetBool(GetAllBlackboardDefs().Braindance.IsActive);
    let johnny = boards.Get(GetAllBlackboardDefs().UI_PlayerStats).GetBool(GetAllBlackboardDefs().UI_PlayerStats.isReplacer);
    // Spectating (Spectate.reds): the host's scripted moment, a guest
    // watching it. Our quest locks fast travel (Revive.reds TravelLock): a
    // guest's V stays in the area when it respawns.
    let locked = host && StrLen(TandemRevive.TravelLock(this.GetGameInstance())) > 0;
    return TandemStory.OurFlags(braindance, johnny, this.m_inPrivate, host, this.m_spectate.HostMoment(), TandemStory.SpectateHostWatch(), this.m_spectate.Gone(), locked);
  }

  private func OnHostFlags(flags: Int32) -> Void {
    let before = this.m_hostFlags;
    this.m_hostFlags = flags;
    // Its puppet wears Johnny's body while it plays him in place, and the
    // notices (a takeover, a flashback, a braindance) are Elsewhere.reds'.
    let lines = ["story: the host plays as Johnny", "story: the host is V again", "story: the host is in a braindance", "story: the host's quest blocks fast travel (no far respawn)", "story: the host's fast travel is free again"];
    for news in TandemStory.HostFlagNews(before, flags) {
      TandemNative.Log(lines[news]);
    }
  }

  // Johnny and Songbird are NPCs of the host's world (Character.Silverhand,
  // final.reds:40624): the host shares them like any NPC near its V, so a
  // guest near the host sees them where the host does, as proxies (walk and
  // idle; their scene gestures and voice come with scene replay, design
  // §2.5). Logged when the set around us changes.
  private func ScanCompanions() -> Void {
    if !TandemStory.CompanionsDue(this.Now(), this.m_lastCompanionScan) {
      return;
    }
    this.m_lastCompanionScan = this.Now();
    let player = GetPlayer(this.GetGameInstance());
    if !IsDefined(player) {
      return;
    }
    let found = "";
    let none: array<CName>;
    for npc in player.GetNPCsAroundObject(60.0) {
      // Johnny by his record (records::KindsOf: a name only another mod gives).
      if (TandemRecords.Kinds(npc.GetRecordID(), none) & 64) != 0 {
        found += s" \(TandemNames.Of(npc.GetRecordID()))";
      }
    }
    if NotEquals(found, this.m_companions) {
      this.m_companions = found;
      if StrLen(found) > 0 {
        TandemNative.Log(s"story: beside \(this.m_isHost ? "our V, shared with the guests" : "the host, as proxies"):\(found)");
      } else {
        TandemNative.Log("story: no Johnny or Songbird around");
      }
    }
  }

  // Status effects of the host's V that are the story's look and feel, not
  // its rules: Johnny's relic glitches (the JohnnySickness tag,
  // final.reds:44352), Songbird's Blackwall effects (records::KindsOf, by
  // id and tags).
  public static func IsStoryEffect(record: wref<StatusEffect_Record>) -> Bool {
    return (TandemRestrictions.Kinds(record) & 16) != 0;
  }

  // Host: a story effect came onto our V or went (PlayerPuppet wraps below).
  public func OnOurEffect(effect: TweakDBID, applied: Bool) -> Void {
    if this.IsHostInSession() {
      TandemStory.SendEffect(effect, applied);
      TandemNative.Log(s"story: effect \(TandemNames.Of(effect)) \(applied ? "on" : "off") our V, sent");
    }
  }

  // Guest: the host's V glitches; near it (30 m, 35 to leave), ours does too, as
  // long as the host's does.
  private func OnHostEffect(effect: TweakDBID, applied: Bool) -> Void {
    if !this.IsGuest() {
      return;
    }
    if !applied {
      ArrayRemove(this.m_hostEffects, effect);
    } else if !ArrayContains(this.m_hostEffects, effect) {
      ArrayPush(this.m_hostEffects, effect);
    }
    this.FollowEffects();
  }

  // Each tick: walked off, they go at once (one came on beside the host stayed on
  // a guest across the city until the host's ended); back beside it, they are on.
  private func FollowEffects() -> Void {
    let player = GetPlayer(this.GetGameInstance());
    if !IsDefined(player) || ArraySize(this.m_hostEffects) + ArraySize(this.m_effects) == 0 {
      return;
    }
    let metres = this.DistanceToHost();
    let worn = this.m_effects;
    for effect in worn {
      if !ArrayContains(this.m_hostEffects, effect) || !TandemStory.NearHost(metres - 5.0) && !TandemStory.NearHost(metres) {
        ArrayRemove(this.m_effects, effect);
        StatusEffectHelper.RemoveStatusEffect(player, effect);
        TandemNative.Log(s"story: effect \(TandemNames.Of(effect)) over");
      }
    }
    for effect in this.m_hostEffects {
      if !ArrayContains(this.m_effects, effect) && TandemStory.NearHost(metres) {
        ArrayPush(this.m_effects, effect);
        StatusEffectHelper.ApplyStatusEffect(player, effect);
        TandemNative.Log(s"story: effect \(TandemNames.Of(effect)) with the host");
      }
    }
  }

  private func TakeOffEffects() -> Void {
    let player = GetPlayer(this.GetGameInstance());
    if IsDefined(player) {
      for effect in this.m_effects {
        StatusEffectHelper.RemoveStatusEffect(player, effect);
      }
    }
    ArrayClear(this.m_effects);
    ArrayClear(this.m_hostEffects);
  }

  // ---- private scenes (design §2.12) ----

  // Our V's scene: private when its resource says so (engine/scenes.cpp:
  // chats, open-world and minor one-to-one scenes, a romance partner alone)
  // and it holds our V (tier 2 and up). It stays private until the scene
  // lets go of our V. Looked at on the tick that sees the scene take our V
  // (its tier: PlayerPuppet.OnSceneTierChange), and each tick until its
  // class is known, so a conversation's first line already goes the listen
  // way (scene-replay.md §14); then every 0.5 s.
  private func UpdatePrivate() -> Void {
    let player = GetPlayer(this.GetGameInstance());
    if !IsDefined(player) {
      return;
    }
    let tier = PlayerPuppet.GetSceneTier(player);
    if !TandemStory.PrivateDue(this.Now(), this.m_lastPrivateCheck, tier, this.m_lookedTier, this.m_tierAt, this.m_classKnown) {
      return;
    }
    this.m_lastPrivateCheck = this.Now();
    this.LookedAt(tier);
    // (Asked out of a scene too: what it holds of the last one goes.)
    let seen = TandemStory.SceneClass(tier, this.Now());
    let kind = tier >= 2 ? seen : 0;
    this.m_classKnown = kind != 0;
    // Our V undressed by its quest (StoryUndress, below) forces it private
    // while it lasts, as `story private on` does.
    let forced = TandemStory.PrivateForced(this.m_forcedPrivate, tier);
    let want = TandemStory.PrivateScene(forced, tier, kind, this.m_inPrivate);
    // A minor conversation is listened in by the players near
    // (scene-replay.md §14); romance and listed ones stay private.
    let share = TandemStory.ListenShare(forced, tier, kind, this.m_share);
    if share != this.m_share {
      if share == 1 {
        TandemNative.Log(s"story: our conversation (tier \(tier)) is heard by the players near");
      }
      this.m_share = share;
    }
    // (tests) A scene story scene play started is over once it lets go of our V.
    if this.m_wasInScene && tier < 2 {
      TandemStory.SceneTestOver();
    }
    this.m_wasInScene = tier >= 2;
    if NotEquals(want, this.m_inPrivate) {
      this.m_inPrivate = want;
      TandemStory.SetPrivate(want);
      if want {
        this.SayPrivate(kind, tier);
      } else {
        this.ShowPuppets();
        TandemNative.Log("story: private scene over");
      }
    }
    this.SayNewReason(want, kind, tier);
    // No other V intrudes: their puppets near us fade out while it lasts.
    if this.m_inPrivate {
      this.HidePuppets(player);
    }
  }

  // The tier our private scene was looked at with, since when it is that.
  private func LookedAt(tier: Int32) -> Void {
    if tier != this.m_lookedTier {
      this.m_lookedTier = tier;
      this.m_tierAt = this.Now();
    }
  }

  // Private already, for another reason now (a listed scene, then a
  // romance in the same place: pair-listen-romance lists the clinic's own
  // dialogue, which holds our V there): said again.
  private func SayNewReason(want: Bool, kind: Int32, tier: Int32) -> Void {
    if want && kind >= 3 && kind != this.m_privateKind {
      this.SayPrivate(kind, tier);
    }
  }

  private func SayPrivate(kind: Int32, tier: Int32) -> Void {
    this.m_privateKind = kind;
    TandemNative.Log(s"story: private scene (\(kind == 3 ? "romance" : kind == 4 ? "listed private" : "forced"), tier \(tier)): the others see us busy");
  }

  private func HidePuppets(player: ref<PlayerPuppet>) -> Void {
    let hidden = 0;
    for other in this.m_others {
      let puppet = this.PuppetOf(other);
      if IsDefined(puppet) && !ArrayContains(this.m_hiddenPuppets, other)
        && Vector4.Distance(puppet.GetWorldPosition(), player.GetWorldPosition()) < 30.0 {
        // One set of reasons per puppet (PuppetVisibility.reds): another
        // world's hiding and ours never undo each other.
        TandemVisibility.Hide(this.GetGameInstance(), other, n"private", 0.5);
        ArrayPush(this.m_hiddenPuppets, other);
        hidden += 1;
      }
    }
    if hidden > 0 {
      TandemNative.Log(s"story: private scene: \(hidden) puppet(s) hidden");
    }
  }

  private func ShowPuppets() -> Void {
    for other in this.m_hiddenPuppets {
      TandemVisibility.Show(this.GetGameInstance(), other, n"private", 0.5);
    }
    ArrayClear(this.m_hiddenPuppets);
  }

  // Another player is busy in its own private scene: its puppet stands where
  // the scene began (its game holds it there) and idles on its own; a small
  // notice, nothing of the scene.
  private func SetBusy(player: Uint32, busy: Bool) -> Void {
    if Equals(busy, ArrayContains(this.m_busy, player)) {
      return;
    }
    TandemStory.PausePose(player, busy);
    if busy {
      ArrayPush(this.m_busy, player);
      this.Notice("Story-Busy", this.NameOf(player));

      TandemNative.Log(s"story: \(this.NameOf(player)) is busy (private scene)");
    } else {
      ArrayRemove(this.m_busy, player);
      TandemNative.Log(s"story: \(this.NameOf(player)) is back");
    }
  }

  private func EndPrivate() -> Void {
    if this.m_inPrivate {
      this.m_inPrivate = false;
      TandemStory.SetPrivate(false);
    }
    this.ShowPuppets();
    for player in this.m_busy {
      TandemStory.PausePose(player, false);
    }
    ArrayClear(this.m_busy);
    ArrayClear(this.m_others);
  }

  // ---- session items, and whose gig it is (quest-carryover.md) ----

  // Loot.reds: a quest prop came into our V's inventory.
  // `gift`: co-op gave it (the host's quest's, or another guest's for it),
  // which is the session's wherever our V is.
  // script logic: whose an item is, said by its caller; the rest is the
  // list's own loop.
  public func NoteSessionItem(record: TweakDBID, quantity: Int32, gift: Bool) -> Void {
    // Ours to keep when we host, play alone, or run our own gig apart.
    if !this.IsGuest() || this.m_apart && !gift || quantity <= 0 {
      return;
    }
    let i = 0;
    while i < ArraySize(this.m_sessionItems) {
      if this.m_sessionItems[i] == record {
        this.m_sessionCounts[i] += quantity;
        return;
      }
      i += 1;
    }
    ArrayPush(this.m_sessionItems, record);
    ArrayPush(this.m_sessionCounts, quantity);
    TandemNative.Log(s"story: session item \(TandemNames.Of(record)) x\(quantity) (the host's quest prop: ours until we leave)");
  }

  private func RemoveSessionItems() -> Void {
    let player = GetPlayer(this.GetGameInstance());
    if ArraySize(this.m_sessionItems) == 0 || !IsDefined(player) {
      return;
    }
    let items = GameInstance.GetTransactionSystem(this.GetGameInstance());
    // One try each: one that is gone already (used, sold, dropped) is no
    // longer ours to take.
    let gone = 0;
    let i = 0;
    while i < ArraySize(this.m_sessionItems) {
      if !items.RemoveItemByTDBID(player, this.m_sessionItems[i], this.m_sessionCounts[i]) {
        gone += 1;
      }
      i += 1;
    }
    TandemNative.Log(s"story: \(ArraySize(this.m_sessionItems)) session item record(s) taken back out (\(gone) gone already)");
    ArrayClear(this.m_sessionItems);
    ArrayClear(this.m_sessionCounts);
  }

  // The host's quest props our V holds and how many of each (VRecord.reds:
  // no part of what our V brings home).
  public func SessionItemRecords() -> array<TweakDBID> {
    return this.m_sessionItems;
  }

  public func SessionItemCounts() -> array<Int32> {
    return this.m_sessionCounts;
  }

  // How many of the host's quest props our V still holds (for progression's
  // TandemStorySystem.LeftOver, bit 1: no save while any is left).
  public func SessionItemsLeft() -> Int32 {
    return ArraySize(this.m_sessionItems);
  }

  // Whether our own world's gigs are played where we stand: apart from the
  // host, or (regions) leading our group. The regions work calls this with
  // TandemRegions.Leader() == You() (quest-carryover.md, "Whose gig is it");
  // until then only the test command does, so we are always grouped and
  // nothing changes. Guest only; leaving sets it back.
  // The regions' word (OpenWorld.reds, every 3 s): our world leads where we
  // stand, or not. A test's hand switch wins.
  public func FollowLead(ours: Bool) -> Void {
    if !this.m_apartByHand {
      this.SetApart(ours);
    }
  }

  public func SetApart(apart: Bool) -> Void {
    if Equals(apart, this.m_apart) || (apart && !this.IsGuest()) {
      return;
    }
    this.m_apart = apart;
    TandemStory.Grouped(!apart);
    if !this.Mirroring() {
      TandemNative.Log(s"story: \(apart ? "apart from the host: our gigs are ours" : "grouped with the host")");
      return;
    }
    // The gig entries change hands: apart, ours are given back as they were
    // before the mirror touched them (the host's go back to hidden, which is
    // what they were here); grouped, the host's are shown as last heard and
    // ours not in the host's journal are hidden again. The invariant, logged
    // both ways: every gig entry given back is hidden again at the grouped
    // switch, unless our game cleared it meanwhile; besides them, only gig
    // entries new while apart are hidden.
    let changed = 0;
    if apart {
      this.m_wasApart = true;
      // Ours out of the touched list in its order (parents first: the
      // engine's rules, RestoreEntries), the rest kept as they are.
      let gigs: array<Uint32>;
      let gigsBefore: array<Int32>;
      let rest: array<Uint32>;
      let restBefore: array<Int32>;
      let i = 0;
      while i < ArraySize(this.m_touched) {
        if this.GigEntry(this.m_touched[i]) {
          ArrayPush(gigs, this.m_touched[i]);
          ArrayPush(gigsBefore, this.m_touchedBefore[i]);
        } else {
          ArrayPush(rest, this.m_touched[i]);
          ArrayPush(restBefore, this.m_touchedBefore[i]);
        }
        i += 1;
      }
      this.m_touched = rest;
      this.m_touchedBefore = restBefore;
      changed = ArraySize(gigs);
      let wrong = this.RestoreEntries(gigs, gigsBefore, "apart");
      // Ours given back (the host's put back to hidden are not ours to hide
      // again).
      ArrayClear(this.m_given);
      ArrayClear(this.m_givenStates);
      i = 0;
      while i < ArraySize(gigs) {
        if gigsBefore[i] > 1 {
          ArrayPush(this.m_given, gigs[i]);
          ArrayPush(this.m_givenStates, gigsBefore[i]);
        }
        i += 1;
      }
      if wrong > 0 {
        // Our gig entries are no longer our save's: no save until a load.
        this.m_journalDamaged = true;
      }
      TandemNative.Log(s"story: apart from the host: our gigs are ours, \(changed) gig journal entries changed hands (\(ArraySize(this.m_given)) of ours given back, \(wrong) not as before)");
      return;
    }
    let own: array<Uint32>;
    let ownStates: array<Int32>;
    this.Walk(own, ownStates);
    let hidden = 0;
    let again = 0;
    for hash in own {
      if this.GigEntry(hash) && !ArrayContains(this.m_snapshotHashes, hash) && this.SetEntry(hash, 1, false) {
        hidden += 1;
        if ArrayContains(this.m_given, hash) {
          again += 1;
        }
      }
    }
    let shown = 0;
    let i = 0;
    while i < ArraySize(this.m_snapshotHashes) {
      if this.GigEntry(this.m_snapshotHashes[i]) && this.SetEntry(this.m_snapshotHashes[i], this.m_snapshotStates[i], false) {
        shown += 1;
      }
      i += 1;
    }
    // Given back and no longer in our journal: our game cleared it while
    // apart (its own story; not ours to hide).
    let cleared = 0;
    i = 0;
    while i < ArraySize(this.m_given) {
      if !ArrayContains(own, this.m_given[i]) {
        cleared += 1;
        if cleared <= 5 {
          this.LogEntry("grouped: given back, since cleared", this.m_given[i], this.m_givenStates[i], this.StateOf(this.m_given[i]));
        }
      }
      i += 1;
    }
    changed = hidden + shown;
    TandemNative.Log(s"story: grouped with the host, \(changed) gig journal entries changed hands (\(hidden) of ours hidden: \(again) of the \(ArraySize(this.m_given)) given back, \(hidden - again) new while apart; \(cleared) given back and since cleared; \(shown) of the host's shown)");
    ArrayClear(this.m_given);
    ArrayClear(this.m_givenStates);
  }

  // The host has done this quest, as its journal says (its snapshot and every
  // change since): its game starts nothing of it again.
  public func HostDid(questHash: Uint32) -> Bool {
    let i = ArrayFindFirst(this.m_snapshotHashes, questHash);
    return i >= 0 && this.m_snapshotStates[i] == 3;
  }

  // A quest's title in our own journal ("A quest": not in it).
  public func QuestTitle(questHash: Uint32) -> String {
    let entry: wref<JournalQuest> = null;
    if IsDefined(this.m_journal) {
      entry = this.m_journal.GetEntry(questHash) as JournalQuest;
    }
    let title = IsDefined(entry) ? GetLocalizedText(entry.GetTitle(this.m_journal)) : "";
    return StrLen(title) > 0 ? title : TandemText.Get("Done-Unknown");
  }

  public func Apart() -> Bool {
    return this.m_apart;
  }

  // The host's journal as last heard (a change after the snapshot).
  private func HostHeard(hash: Uint32, state: Int32) -> Void {
    let i = 0;
    while i < ArraySize(this.m_snapshotHashes) {
      if this.m_snapshotHashes[i] == hash {
        this.m_snapshotStates[i] = state;
        return;
      }
      i += 1;
    }
    ArrayPush(this.m_snapshotHashes, hash);
    ArrayPush(this.m_snapshotStates, state);
  }

  // A journal entry of a gig while we are apart: it belongs to its
  // starter's world, so the mirror leaves ours alone and does not show the
  // host's.
  private func OwnGigEntry(hash: Uint32) -> Bool {
    return this.m_apart && this.GigEntry(hash);
  }

  // A journal entry of a gig (street story, contract, cyberpsycho, courier).
  private func GigEntry(hash: Uint32) -> Bool {
    let entry = this.m_journal.GetEntry(hash);
    let quest: wref<JournalEntry> = null;
    if IsDefined(entry) {
      quest = this.QuestOf(entry);
    }
    if !IsDefined(quest) {
      return false;
    }
    let kind = this.m_journal.GetQuestType(quest);
    return Equals(kind, gameJournalQuestType.StreetStory) || Equals(kind, gameJournalQuestType.Contract)
      || Equals(kind, gameJournalQuestType.CyberPsycho) || Equals(kind, gameJournalQuestType.CourierQuest)
      || Equals(kind, gameJournalQuestType.CourierSideQuest);
  }

  // ---- rewards (design §4) ----

  // A guest in a session: our V got a reward (the hook, any thread: only
  // queued). Our own world's, unless the host's game sent it
  // (OwnContent.reds matches it to our own content on the tick).
  public func OnOwnWorldReward(reward: TweakDBID) -> Void {
    if this.IsGuest() {
      TandemStory.OwnRewardSeen(reward);
    }
  }

  // Host: our V got a reward (PlayerPuppet.OnRewardEvent, final.reds:43468).
  public func OnOurReward(reward: TweakDBID) -> Void {
    if !this.IsHostInSession() || this.PaidForRace(reward) {
      return;
    }
    let at = GetPlayer(this.GetGameInstance()).GetWorldPosition();
    TandemStory.Reward(reward, at.X, at.Y, at.Z);
  }

  // Our V bought a vehicle (Garage.reds): ours alone, never a guest's.
  public func OnVehicleBought() -> Void {
    if IsDefined(this.m_garage) {
      this.m_garage.Bought();
    }
  }

  // tools/game.sh cmd garage [summon]
  public func GarageCommand(command: String) -> Void {
    if IsDefined(this.m_garage) {
      this.m_garage.Command(command);
    } else {
      TandemNative.Log("garage: story sync is off (tandem.ini story)");
    }
  }

  // Guest: a reward of the host's quest for our own V, once (the ledger:
  // a resend, a rejoin or another host pays nothing again; a quest we
  // finished alone before pays our help: its XP and eddies, once).
  private func OnReward(reward: TweakDBID, questHash: Uint32) -> Void {
    if this.m_isHost {
      return;
    }
    this.NoteQuest(questHash);
    let pay = TandemStory.CarryPay(questHash, reward);
    if pay == 1 {
      TandemNative.Log(s"reward: \(TandemNames.Of(reward)) already given in co-op");
      return;
    }
    if pay == 2 {
      this.Persist();
      let help = TandemHelperPay.Of(reward);
      if !TDBID.IsValid(help) {
        TandemDegraded.Fallback("helper pay", s"\(TandemNames.Of(reward)): its items could not be left out");
        return;
      }
      TandemStory.OwnHostGave(reward, this.Now());
      RPGManager.GiveReward(this.GetGameInstance(), help);
      let pays = TandemHelperPay.Pays(GetPlayer(this.GetGameInstance()), help);
      TandemNative.Log(s"reward: helped with \(TandemNames.Of(reward)) (quest \(questHash)), a quest we finished alone: \(pays ? "its XP and eddies, no items" : "worth nothing by itself")");
      if pays {
        this.Notice("Reward-Helped");
      }
      return;
    }
    this.Persist();
    // Its RewardEvent is the host's, not our own world's (OwnContent.reds).
    TandemStory.OwnHostGave(reward, this.Now());
    // By our own rules: our level, our perks, our toasts (final.reds:37406).
    RPGManager.GiveReward(this.GetGameInstance(), reward);
    TandemNative.Log(s"reward: given \(TandemNames.Of(reward)) (quest \(questHash))");
  }

  // A street race we raced in a partner's race paid us its reward
  // (Races.reds): once per (race quest, reward) in the ledger, like a
  // quest's; 0 paid now, 1 already paid in co-op, 2 we finished that quest
  // alone. `key` is the race quest's journal hash (or the race's own key).
  public func PayRace(reward: TweakDBID, key: Uint32) -> Int32 {
    let pay = TandemStory.CarryPay(key, reward);
    if pay != 0 {
      TandemNative.Log(s"races: reward \(TandemNames.Of(reward)) (race \(key)) not paid again (\(pay == 1 ? "already given in co-op" : "that race done alone"))");
      return pay;
    }
    this.Persist();
    if !TandemStory.Recent(this.Now(), this.m_raceRewardsAt) {
      ArrayClear(this.m_raceRewards);
    }
    ArrayPush(this.m_raceRewards, reward);
    this.m_raceRewardsAt = this.Now();
    TandemStory.OwnHostGave(reward, this.Now());
    RPGManager.GiveReward(this.GetGameInstance(), reward);
    TandemNative.Log(s"races: reward given \(TandemNames.Of(reward)) (race \(key))");
    return 0;
  }

  // (read only: the reward hook calls it) one of those, a moment ago.
  private func PaidForRace(reward: TweakDBID) -> Bool {
    let now = this.Now();
    return TandemStory.Recent(now, this.m_raceRewardsAt) && ArrayContains(this.m_raceRewards, reward);
  }

  // Our own story pays a reward: not again if co-op already paid it.
  // Only for a quest we know (the host's quest hash is 0 when no quest
  // moved in the 10 s before its reward: then nothing is blocked later).
  public func AlreadyRewarded(reward: TweakDBID) -> Bool {
    // Our own content of a session, made to stand here: paid there already
    // (OwnContent.reds).
    if !this.InSession() && IsDefined(this.m_own) && this.m_own.Holds(reward, this.Now()) {
      return true;
    }
    // Solo is vanilla: the co-op ledger only holds back rewards while a
    // session is chosen.
    if !TandemStory.OwnRewardKnown(TandemStory.StoryOn(), this.InSession(), this.m_lastQuest, this.Now(), this.m_lastQuestAt) {
      return false;
    }
    if TandemStory.CarryOwnPays(this.m_lastQuest, reward) {
      return false;
    }
    this.Notice("Reward-PaidInCoop");
    return true;
  }

  // ---- the ledger (core/carryover.hpp) ----

  // Guest: an open-world activity the host's world finished with us
  // (OpenWorld.reds): credited once, by its pin's journal path hash, as a
  // tier 2 entry with no journal quest (own: 3 done in our world, 1 not).
  // Nothing of it is done in our world.
  public func NoteActivity(marker: Uint32, own: Int32) -> Void {
    if marker == 0u || !this.IsGuest() {
      return;
    }
    let host = this.NameOf(this.m_host);
    TandemStory.CarryQuest(marker, 255, own, host);
    TandemStory.CarryCompleted(marker);
    this.Persist();
    TandemNative.Log(s"ledger: activity \(marker) done with \(host)\(own == 3 ? " (done in our world too)" : "")");
  }

  // The ledger changed: its words into our persistent field, for the next
  // save (never one in a session: the guest's lock).
  private func Persist() -> Void {
    this.m_ledger = TandemStory.CarryWords();
  }

  // A save from before the ledger: its paid rewards go into it, once.
  private func MigrateRewards() -> Void {
    let moved = 0;
    let i = 0;
    while i < ArraySize(this.m_rewarded) && i < ArraySize(this.m_rewardedQuests) {
      TandemStory.CarryPay(this.m_rewardedQuests[i], this.m_rewarded[i]);
      moved += 1;
      i += 1;
    }
    if moved > 0 || ArraySize(this.m_rewarded) > 0 {
      ArrayClear(this.m_rewarded);
      ArrayClear(this.m_rewardedQuests);
      this.Persist();
      TandemNative.Log(s"ledger: \(moved) reward(s) of an older save moved into it");
    }
  }

  // Our own journal's state of a quest before the host's mirror changed it
  // (gameJournalEntryState: 1 not started, 2 active, 3 done, 4 failed; 0 not
  // in our game, a quest of content we lack).
  private func OwnStateOf(questHash: Uint32) -> Int32 {
    let i = 0;
    while i < ArraySize(this.m_touched) {
      if this.m_touched[i] == questHash && i < ArraySize(this.m_touchedBefore) {
        return Max(this.m_touchedBefore[i], 1);
      }
      i += 1;
    }
    let entry = this.m_journal.GetEntry(questHash);
    if !IsDefined(entry) {
      return 0;
    }
    let state: Int32 = EnumInt(this.m_journal.GetEntryState(entry));
    return Max(state, 1);
  }

  // Guest: we take part in the host's quest (its first note fixes its kind,
  // our own state of it and the host).
  private func NoteQuest(questHash: Uint32) -> Void {
    if questHash == 0u || !IsDefined(this.m_journal) {
      return;
    }
    let entry = this.m_journal.GetEntry(questHash);
    let kind: Int32 = IsDefined(entry) ? EnumInt(this.m_journal.GetQuestType(entry)) : 255;
    TandemStory.CarryQuest(questHash, kind, this.OwnStateOf(questHash), this.NameOf(this.m_host));
  }

  // Guest: a change of the host's journal while near the host (the reward
  // rule's 150 m): the quest it belongs to is one we take part in, and its
  // end, seen with the host, is ours too.
  private func NoteJournal(hash: Uint32, state: Int32) -> Void {
    let distance = this.DistanceToHost();
    if !TandemStory.TakesPart(distance) {
      return;
    }
    let entry = this.m_journal.GetEntry(hash);
    if !IsDefined(entry) {
      return;
    }
    let questEntry = this.QuestOf(entry);
    if !IsDefined(questEntry) {
      return;
    }
    let questHash = Cast<Uint32>(this.m_journal.GetEntryHash(questEntry));
    this.NoteQuest(questHash);
    // 3: Succeeded, on the quest itself.
    if questHash == hash && state == 3 {
      TandemStory.CarryCompleted(questHash);
      TandemNative.Log(s"ledger: quest \(questHash) done with \(this.NameOf(this.m_host))");
    }
    this.Persist();
  }

  // ---- commands (tools/game.sh cmd story … / quest …) ----

  public func Command(command: String) -> Void {
    if !this.m_inGame && IsDefined(this.m_own) && StrBeginsWith(command, "story own") {
      this.m_own.Command(StrAfterFirst(command, "story own"));
      return;
    }
    if !this.m_inGame {
      TandemNative.Log("story: off (tandem.ini story = off, or not in a game)");
      return;
    }
    let game = this.GetGameInstance();
    if Equals(command, "quest freeze on") {
      TandemNative.Log(s"quest: freeze \(TandemStory.Freeze(true) ? "on" : "unavailable (tandem.ini quest_freeze = on?)")");
    } else if Equals(command, "quest freeze off") {
      // A test's freeze only (test reset): the session's own, or the one
      // held from a join's load, stays (turned off under it, the session
      // that followed ran with our quests going on, vendor-guest
      // 2026-12-21).
      if this.m_frozen {
        TandemNative.Log(s"quest: freeze kept: the session's own (\(TandemStory.FreezeReport()))");
      } else {
        TandemStory.Freeze(false);
        TandemNative.Log(s"quest: freeze off (\(TandemStory.FreezeReport()))");
      }
    } else if Equals(command, "quest trace on") || Equals(command, "quest trace off") {
      // Spike C2: phases and their journal nodes, in the log.
      TandemStory.QuestTrace(Equals(command, "quest trace on"));
    } else if Equals(command, "quest apart") || Equals(command, "quest grouped") {
      // (test) as if we were apart from the host, or back, whatever the
      // regions say (FollowLead) for the rest of the session.
      this.m_apartByHand = true;
      this.SetApart(Equals(command, "quest apart"));
    } else if Equals(command, "story prefabs") || Equals(command, "story gates") {
      if IsDefined(this.m_world) {
        this.m_world.Report(StrAfterFirst(command, "story "));
      }
    } else if Equals(command, "story world") || StrBeginsWith(command, "story world ") {
      // The host's world on ours: its state; the catalogue's facts set now
      // (facts), our own world's first reads (before), one fact (fact NAME),
      // the world nodes and variants (nodes).
      if IsDefined(this.m_hostWorld) {
        let what = StrAfterFirst(command, "story world ");
        if StrBeginsWith(what, "fact ") {
          this.m_hostWorld.ReportFact(StrAfterFirst(what, "fact "));
        } else if Equals(what, "nodes") {
          this.m_hostWorld.ReportNodes();
        } else if StrBeginsWith(what, "variant ") {
          this.m_hostWorld.Variant(StrAfterFirst(what, "variant "));
        } else {
          this.m_hostWorld.Report(what);
        }
      }
    } else if Equals(command, "story activities") || StrBeginsWith(command, "story activity ") {
      // The host's open-world activities on our map; one pin (open, done,
      // or a marker).
      if IsDefined(this.m_openWorld) {
        this.m_openWorld.Report(Equals(command, "story activities") ? "" : StrAfterFirst(command, "story activity "));
      }
    } else if Equals(command, "story own") || StrBeginsWith(command, "story own ") {
      // Our own content of a session (OwnContent.reds).
      if IsDefined(this.m_own) {
        this.m_own.Command(StrAfterFirst(command, "story own"));
      }
    } else if Equals(command, "story items") {
      TandemNative.Log(s"story: \(ArraySize(this.m_sessionItems)) session item record(s) held");
    } else if StrBeginsWith(command, "story item ") {
      // (test) as if the host's quest had given our V this prop.
      let record = TDBID.Create(StrAfterFirst(command, "item "));
      let player = GetPlayer(this.GetGameInstance());
      if IsDefined(player) && GameInstance.GetTransactionSystem(this.GetGameInstance()).GiveItem(player, ItemID.FromTDBID(record), 1) {
        this.NoteSessionItem(record, 1, false);
      }
    } else if Equals(command, "quest report") {
      TandemNative.Log(TandemStory.FreezeReport());
    } else if StrBeginsWith(command, "story journal ") {
      // story journal HASH STATE: a change on our own journal, as a quest would.
      let args = StrAfterFirst(command, "journal ");
      let hashText = StrBeforeFirst(args, " ");
      let stateText = StrAfterFirst(args, " ");
      let hash = Cast<Uint32>(StringToUint64(hashText));
      let state = StringToInt(stateText);
      this.m_journal.ChangeEntryStateByHash(hash, IntEnum<gameJournalEntryState>(state), JournalNotifyOption.Notify);
      TandemNative.Log(s"story: journal \(hash) set to \(state)");
    } else if StrBeginsWith(command, "story reward ") {
      let evt = new RewardEvent();
      evt.rewardName = TDBID.Create(StrAfterFirst(command, "reward "));
      GetPlayer(game).QueueEvent(evt);
      TandemNative.Log(s"story: reward \(StrAfterFirst(command, "reward ")) queued on our V");
    } else if Equals(command, "story helper") || StrBeginsWith(command, "story helper ") {
      TandemHelperPay.Command(game, Equals(command, "story helper") ? "" : StrAfterFirst(command, "story helper "));
    } else if Equals(command, "story dump") {
      let hashes: array<Uint32>;
      let states: array<Int32>;
      this.Walk(hashes, states);
      let i = 0;
      while i < ArraySize(hashes) {
        let entry = this.m_journal.GetEntry(hashes[i]);
        TandemNative.Log(s"story dump: \(hashes[i]) \(states[i]) \(NameToString(entry.GetClassName())) \(entry.GetId())");
        i += 1;
      }
      TandemNative.Log(s"story dump: \(ArraySize(hashes)) entries");
    } else if Equals(command, "story private on") || Equals(command, "story private off") {
      // (test) as if our V were in a private scene.
      this.m_forcedPrivate = Equals(command, "story private on");
      this.m_lastPrivateCheck = 0.0;
      TandemNative.Log(s"story: test private scene \(this.m_forcedPrivate ? "on" : "off")");
    } else if Equals(command, "story noreturn") || Equals(command, "story noreturn checkpoint") || Equals(command, "story noreturn scenes") || Equals(command, "story credits") {
      // (test) as if our game showed the point-of-no-return prompt, or its
      // quest system ran the checkpoint flagged pointOfNoReturn, or it
      // rolled an ending's credits (story-noreturn-host); what the scene
      // node hook saw (story-noreturn-pl).
      if Equals(command, "story noreturn scenes") {
        TandemNative.Log(TandemStory.NoReturnScenes());
      } else {
        if Equals(command, "story noreturn") {
          TandemStory.NoteNoReturn();
        } else if Equals(command, "story noreturn checkpoint") {
          TandemStory.NoteNoReturnCheckpoint();
        } else {
          TandemStory.NoteCredits();
        }
        TandemNative.Log(s"story: (test) \(command)");
      }
    } else if StrBeginsWith(command, "story scene") {
      this.m_scenes.Command(command);
    } else if Equals(command, "story listen") {
      // (test) what we hear of the others' conversations, and say of ours.
      TandemNative.Log(this.m_listen.Report());
      TandemNative.Log(TandemStory.ListenReport());
    } else if StrBeginsWith(command, "story spectate") || StrBeginsWith(command, "story moments") {
      this.m_spectate.Command(command);
    } else if StrBeginsWith(command, "story interact") {
      this.m_interact.Command(command);
    } else if Equals(command, "story restrict") {
      this.m_restrictions.Report();
    } else if StrBeginsWith(command, "story restrict on ") || StrBeginsWith(command, "story restrict off ") {
      // (test) a restriction on our own V, as a quest would put it on: the
      // host reports it to its guests.
      let turnOn = StrBeginsWith(command, "story restrict on ");
      let record = TDBID.Create(StrAfterFirst(StrAfterFirst(command, "restrict "), " "));
      let player = GetPlayer(game);
      if turnOn {
        StatusEffectHelper.ApplyStatusEffect(player, record);
      } else {
        StatusEffectHelper.RemoveStatusEffect(player, record);
      }
      TandemNative.Log(s"story: test restriction \(TandemNames.Of(record)) \(turnOn ? "on" : "off") our V");
    } else if Equals(command, "story join") {
      this.AcceptOffer();
    } else if Equals(command, "story state") {
      TandemNative.Log(s"story: you \(this.m_you), host \(this.m_host), frozen \(this.m_frozen), save locked \(this.m_saveLocked), touched \(ArraySize(this.m_touched)), host tier \(this.m_hostTier), distance \(this.DistanceToHost())");
      TandemNative.Log(TandemStory.CarryReport());
    } else if Equals(command, "story carry") {
      TandemNative.Log(TandemStory.CarryReport());
    } else if Equals(command, "story objectives") || Equals(command, "story objectives test") {
      // What a guest's tracker reads of the host's objectives; test: the
      // host's tracked objective said with a counter of 3 (story-probe-objective).
      this.m_objectives.Command(Equals(command, "story objectives test"), this.m_isHost);
    } else if StrBeginsWith(command, "story call") || StrBeginsWith(command, "story line") || StrBeginsWith(command, "story hub") {
      if StrBeginsWith(command, "story call") {
        this.m_phone.Command(command);
      } else {
        this.m_dialogue.Command(command);
      }
    } else {
      TandemNative.Log(s"unknown command: \(command)");
    }
  }
}

// Our V's scene tier, for the others (final.reds:43746).
@wrapMethod(PlayerPuppet)
protected cb func OnSceneTierChange(newState: Int32) -> Bool {
  TandemNative.HookRan(n"Story.PlayerPuppet.OnSceneTierChange");
  let result = wrappedMethod(newState);
  let story = TandemStorySystem.Get(this.GetGame());
  if IsDefined(story) && IsDefined(GetPlayer(this.GetGame())) && this.GetEntityID() == GetPlayer(this.GetGame()).GetEntityID() {
    story.OnOurTier(newState);
  }
  return result;
}

// Quest rewards (final.reds:43468): the host's go to the guests that took
// part; a reward already paid in co-op is not paid again in our own story.
@wrapMethod(PlayerPuppet)
protected cb func OnRewardEvent(evt: ref<RewardEvent>) -> Bool {
  let story = TandemStorySystem.Get(this.GetGame());
  if IsDefined(story) && story.AlreadyRewarded(evt.rewardName) {
    TandemNative.Log(s"reward: \(TandemNames.Of(evt.rewardName)) was earned in co-op: not paid again");
    return true;
  }
  let result = wrappedMethod(evt);
  if IsDefined(story) {
    story.OnOurReward(evt.rewardName);
  }
  // A street race's reward on its starter's V (Races.reds): queued. A
  // guest's reward of its own world: queued too (OwnContent.reds).
  if IsDefined(GetPlayer(this.GetGame())) && this.GetEntityID() == GetPlayer(this.GetGame()).GetEntityID() {
    TandemActivity.QueueRaceReward(evt.rewardName);
    if IsDefined(story) {
      story.OnOwnWorldReward(evt.rewardName);
    }
  }
  return result;
}

// Story effects of our V (final.reds:43899, :44474): the host's glitches
// reach the guests near it.
@wrapMethod(PlayerPuppet)
protected cb func OnStatusEffectApplied(evt: ref<ApplyStatusEffectEvent>) -> Bool {
  let result = wrappedMethod(evt);
  // A restriction on our V while we wear the host's (Restrictions.reds).
  if TandemRestrictions.IsRestriction(evt.staticData) || (IsDefined(evt.staticData) && evt.staticData.GetID() == t"BaseStatusEffect.Invulnerable") {
    let guest = TandemStorySystem.Get(this.GetGame());
    let own = GetPlayer(this.GetGame());
    if IsDefined(guest) && guest.IsGuest() && IsDefined(own) && this.GetEntityID() == own.GetEntityID() {
      guest.Restrictions().OnApplied(evt.staticData, evt.isNewApplication);
    }
  }
  if evt.isNewApplication && TandemStorySystem.IsStoryEffect(evt.staticData) {
    let story = TandemStorySystem.Get(this.GetGame());
    let player = GetPlayer(this.GetGame());
    if IsDefined(story) && IsDefined(player) && this.GetEntityID() == player.GetEntityID() {
      story.OnOurEffect(evt.staticData.GetID(), true);
    }
  }
  return result;
}

@wrapMethod(PlayerPuppet)
protected cb func OnStatusEffectRemoved(evt: ref<RemoveStatusEffect>) -> Bool {
  let result = wrappedMethod(evt);
  if TandemRestrictions.IsRestriction(evt.staticData) || (IsDefined(evt.staticData) && evt.staticData.GetID() == t"BaseStatusEffect.Invulnerable") {
    let guest = TandemStorySystem.Get(this.GetGame());
    let own = GetPlayer(this.GetGame());
    if IsDefined(guest) && guest.IsGuest() && IsDefined(own) && this.GetEntityID() == own.GetEntityID() {
      guest.Restrictions().OnRemoved(evt.staticData, evt.isFinalRemoval);
    }
  }
  if evt.isFinalRemoval && TandemStorySystem.IsStoryEffect(evt.staticData) {
    let story = TandemStorySystem.Get(this.GetGame());
    let player = GetPlayer(this.GetGame());
    if IsDefined(story) && IsDefined(player) && this.GetEntityID() == player.GetEntityID() {
      story.OnOurEffect(evt.staticData.GetID(), false);
    }
  }
  return result;
}

// The quest undresses our V (the UndressPlayer event, sent to the scene's
// invisible stash, which holds its clothes until DressPlayer: a romance's
// night, a shower; final.reds 2.51:511356): private while it lasts
// (story::PrivateUndressed, asked by UpdatePrivate), whatever the scene.
// job thread safe: the wrapped method, then one native that stores a flag
@wrapMethod(InvisibleSceneStash)
protected cb func OnQuestUndressPlayer(evt: ref<UndressPlayer>) -> Bool {
  let result = wrappedMethod(evt);
  TandemStory.NoteUndressed(true);
  return result;
}

// job thread safe: the wrapped method, then one native that stores a flag
@wrapMethod(InvisibleSceneStash)
protected cb func OnQuestDressPlayer(evt: ref<DressPlayer>) -> Bool {
  let result = wrappedMethod(evt);
  TandemStory.NoteUndressed(false);
  return result;
}

// The ending's credits (the final boards' menu scenario, the base game's
// endings and the Tower's; final.reds 2.51:335557): our session ends on the
// next tick (TandemSystem.EndForCredits). Not Phantom Liberty's own
// (MenuScenario_FinalBoardsEp1, :335682): q305's and q306's endings roll
// them and the game goes on (their questFinalBoardsLoadPonRSave says
// loadPointOfNoReturnSave false; q305_10_reed_finale, q306_06_epilogues
// follow), so the session does too (story-audit.md, finding 6).
// job thread safe: the wrapped method, then one native that stores a flag
@wrapMethod(MenuScenario_FinalBoards)
protected cb func OnEnterScenario(prevScenario: CName, userData: ref<IScriptable>) -> Bool {
  let result = wrappedMethod(prevScenario, userData);
  TandemStory.NoteCredits();
  return result;
}

// The game's prompt at the point of no return (the ending's rewards, shown by
// the story's ShowPointOfNoReturnPrompt node; final.reds 2.51:362994): a
// host in a session tells its guests on the next tick
// (TandemSystem.TellNoReturn). That node runs only when the save before
// the point of no return is loaded after an ending (q115_00_hanako: behind
// the fact added_ponr_rewards; the ending art by q201..q204_done). In a
// campaign the passing itself is told: the plugin's quest node hook sees
// the checkpoint flagged pointOfNoReturn run (research story.md §13.389);
// the warning popup before it is a quest tutorial popup like 123 others.
// Phantom Liberty's checkpoint is a scene's own node, which the hook never
// sees: not told (story-audit.md, finding 6).
// job thread safe: the wrapped method, then one native that stores a flag
@wrapMethod(PopupsManager)
protected cb func OnSpawnPonRRewardsScreen(evt: ref<ShowPointOfNoReturnPromptEvent>) -> Bool {
  let result = wrappedMethod(evt);
  TandemStory.NoteNoReturn();
  return result;
}
