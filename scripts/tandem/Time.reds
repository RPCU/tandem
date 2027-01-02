// Slowed time in a shared world (docs/architecture/time.md, open problems:
// slowed and stopped time; research in docs/research/coop-time.md).
//
// Single player slows the whole world for one V (TimeSystem.SetTimeDilation,
// a global factor). In co-op the world is shared, so no V's ability may slow
// it as a whole. The rules, per mechanism:
//
// - Sandevistan (reason "sandevistan", SandevistanEvents.OnEnter,
//   final.reds:524119) and Kerenzikov ("kereznikov", KerenzikovEvents.OnEnter,
//   final.reds:527831): a time bubble. The NPCs within 150 m of that V (all
//   that any game shows) are
//   slowed, for every player, by the factor the implant asks for (its stat
//   TimeDilationSandevistanTimeScale / TimeDilationKerenzikovTimeScale): the
//   host slows its real NPCs with the per-entity dilation vanilla gives a
//   single NPC (TimeDilatable.SetIndividualTimeDilation, final.reds:14727;
//   vanilla slows one NPC to 0.05 for 2.5 s that way, final.reds:525204).
//   Guests show it through the proxies' motion only: entities that tandem's
//   own movement controller drives (proxies, puppets) get no per-entity
//   dilation (see Apply).
//   Rules of the bubbles (several Vs, overlaps, ends): core's
//   tandem/timebubble.hpp. Everything outside the bubbles keeps normal
//   speed, and so does every V: two Vs in a Sandevistan at once each see the
//   NPCs slowed and the other V at normal speed.
//   * Its owner: a guest keeps its single-player slow motion on its own
//     screen (its world is not the shared one); what the network drives
//     there moves at its true shared speed (their animations follow the
//     guest's own factor: not exempted, see Apply). The host's world is the shared one: by default (tandem.ini
//     time_host = bubble) its global factor is taken back within the frame
//     (kept "active" at normal speed, so the state machine carries on) and
//     the bubble alone slows what matters, the enemies around it; with
//     time_host = full it keeps the whole slow motion and exempts the NPCs
//     it shares (experimental: its projectiles, physics and clock still
//     slow).
//   * The others: that V's puppet keeps normal speed among slowed enemies,
//     with the implant's effect on it (PuppetFx, effect name to confirm).
//     A V that another V's bubble slows gets the game's own soft slow-motion
//     cue while it lasts (CueOn: the Focus perk's screen effect and sounds)
//     and, once a session, a notice naming whose it is.
// - Focus ("focusedStatePerkDilation", final.reds:542858), Deadeye's reload
//   ("coolReloadPerkDilation", final.reds:547583) and every effector that
//   slows time for our V (SetTimeDilationEffector, final.reds:307231: Reflex
//   Tuner, Synaptic Accelerator, second chance; reasons learned from the
//   wrap at the end): a bubble with their own factor, like the implants.
// - A bubble slows the other Vs in it too, each on its own game (Slowed):
//   that game's whole world, its V, its car and the street's cars it runs
//   with it (SlowWorld), on foot as in a vehicle, the bubble's V beside it or
//   not; its V alone when an ability of its own slows its world already. So
//   who scans in a car slows the car, its driver and the traffic alike (the
//   user, 2026-12-24: "like other"). It lasts while that V's game is heard
//   (LiveOwners).
// - Nothing of the game's own is changed (docs/research/coop-perks.md
//   §5.1a): its checks see a dilation active for as long as single player.
// - The host too keeps the game's own global dilation by default
//   (time_host = full): what its V's abilities read is single player's.
// - Scanner and quickhack panel ("focusMode", TimeDilationFocusModeEvents,
//   final.reds:529159): a bubble too, the standard one (the user's decision,
//   2026-11-19; it was switched off while another V was in the session
//   before). Its factor is the game's own (one TweakDB profile,
//   timeSystem.focusModeTimeDilation: no stat, perk or implant changes it,
//   docs/research/engine/time.md §13.40), read as the scanner sets it, and
//   it lasts while the game keeps it (an enemy or a sensor in view). Melee hit stop ("meleeHit", final.reds:45789) and
//   deflect/one-punch ("deflect", final.reds:39679): local only, no bubble. A guest keeps them on its
//   screen; the host drops their world part (time_host = bubble). Others see the V as it is: standing, scanning.
// - Any other global slow motion (a mod's: its reason cannot be read, the
//   time system's natives cannot be wrapped) is a bubble too, at the
//   world's factor, when none of the reasons above explains it and no local
//   one is on (Unexplained; core's TimeBubbles::UnexplainedSlow): told
//   once. The host cannot take it back (no reason to hold): its world stays
//   slowed, the NPCs it shares are exempted as with time_host = full.
// - A ride's own skip (the NCART, a cab: "customFFTimeDilation" at 10 while
//   the skip is held, PlayerPuppet.OnAction SceneFastForward under a
//   CustomFastForward effect, final.reds:40298): kept, on the host too. It
//   compresses a ride its owner runs alone (the others never share that
//   train: Transit.reds), and the clock moves on by what the ride takes
//   either way (World.reds brings the guests along). What the network
//   drives here is exempted from it, as from a slow motion.
// - Menus, popups and screens (docs/architecture/time.md, "Menus"): while
//   another player is in the session (SharedWorld) none of ours slows or
//   stops our world, host or guest: a guest runs the people and cars around
//   it too, and its own car with whoever rides in it. Those that go through
//   a TimeDilationHelper profile (the weapon and vehicle wheels, the phone,
//   the hub menu, the radio, list popups) never start theirs, as vanilla's
//   own multiplayer branch has it (the wrap at the end); those set by name
//   (the map, a shop's, the stash's or the ripperdoc's screen, a tutorial
//   popup, the breach's screen: MenuReasons) are unset as soon as they are
//   set (DropMenus); a shard's popup pauses nothing (Pause.reds LiftShard).
// - Pause, time skips: not here (Pause.reds, Activities.reds).
//
// Runs from TandemSystem.Tick, every frame once the world plays: the script
// tick is one frame behind a dilation at most. (It ran from the plugin's
// per-frame call first, outside the script tick: the game crashed there
// loading a save and froze right after "playing", 2026-11-18.)

public class TandemTimeApplied {
  public let id: EntityID;
  // The factor set on it, with the local global factor ignored (-1: given
  // back this frame).
  public let factor: Float;
  // Still a target this frame.
  public let seen: Bool;
}

public class TandemTime {
  private let m_game: GameInstance;
  // Our abilities as last sent (proto::kTime* bits) and their world speed.
  private let m_sentAbilities: Int32;
  private let m_sentScale: Float;
  // ...and when (real time): said again while it is on.
  private let m_sentAt: Float;
  // The speed a taken-back global dilation is kept at: 1.0, or just under if
  // the time system reads a dilation of exactly 1 as none (checked once).
  private let m_neutral: Float;
  private let m_neutralChecked: Bool;
  // Reasons taken back during their current activation (logged once each).
  private let m_taken: array<CName>;
  private let m_unknownLogged: Float;
  // A mod's slow motion was shared as a bubble (said once a session).
  private let m_unexplainedSaid: Bool;
  // The world speed we share as a mod's slow motion now (1: none).
  private let m_modSlow: Float;
  // One not shared yet is on since then (real time), and whether.
  private let m_newSlow: Bool;
  private let m_newSlowAt: Float;
  // The slow motion on now began as a skip moved our clock.
  private let m_skipSlow: Bool;
  // What the game asked for under each reason we follow, and the reasons
  // of the effector dilations on our V now.
  private let m_askedReasons: array<CName>;
  private let m_askedScales: array<Float>;
  private let m_effectors: array<CName>;
  // Another V's bubble slows us: our whole world, by how much; or our V
  // alone, by how much, and how (the player's own factor, or the per-entity
  // dilation).
  private let m_worldSet: Bool;
  private let m_worldFactor: Float;
  private let m_selfSet: Bool;
  private let m_selfFactor: Float;
  private let m_selfEntity: Bool;
  private let m_selfChecked: Bool;
  // The fallback said this session (SessionStarted clears it): the check
  // runs once a game, the lesser path is taken in every session after it.
  private let m_selfEntitySaid: Bool;
  // Measured for the partner's side (time report): how long our scanner's
  // bubbles ran, and how long our V was slowed by the others' bubbles (by a
  // scanner's alone, too).
  private let m_scanSince: Float;
  private let m_scanSeconds: Float;
  private let m_scans: Int32;
  private let m_slowedSince: Float;
  private let m_slowedByScan: Bool;
  private let m_slowedSeconds: Float;
  private let m_slowedScanSeconds: Float;
  private let m_lastSlowed: Float;
  // The cue while another V's bubble slows ours: on, whether our own Focus
  // held the screen effect when it began, and whether this session's
  // notice was shown.
  private let m_cueOn: Bool;
  private let m_cueKept: Bool;
  private let m_cueNoticed: Bool;
  // Host: NPCs answering a V's Sandevistan with their own right now (the
  // AI's sandevistanVersusSandevistan sub-action): out of every bubble.
  // Written by that sub-action (a job thread, several NPCs at once): fixed
  // slots (CounterSlots(), sized in Start; an empty one holds no entity),
  // never resized after, as Shots.reds' (research engine/combat.md §13.226).
  private let m_counters: array<EntityID>;
  private let m_bulletLogged: Bool;
  // NPC shots at a guest's V (Shots.reds).
  private let m_shots: ref<TandemShots>;
  // What we set on entities, and the bubble update's clock (real time).
  private let m_applied: array<ref<TandemTimeApplied>>;
  // Exact (TandemClock.RealSeconds): a float clock past 262 144 s moves by
  // 1/32 s, and a 20 a second cadence read from it halves.
  private let m_lastBubbles: Double;
  // Remote players' abilities as last seen (for the puppet's effect).
  private let m_seenChanges: Int32;
  private let m_fxPlayers: array<Uint32>;
  private let m_fx: CName;
  // Bubble sizes as last logged, by owner.
  private let m_bubbleOwners: array<Uint32>;
  private let m_bubbleSizes: array<Int32>;
  // (test) "time test SCALE SECONDS": a dilation set as Sandevistan's;
  // "time scan SCALE SECONDS": as the scanner's; "time other SCALE SECONDS":
  // under a reason we do not follow, as another mod's (Unexplained).
  private let m_testUntil: Float;
  private let m_testScale: Float;
  private let m_testReason: CName;
  private let m_measureFrom: Float;
  private let m_measureSim: Float;
  // (test) A tutorial popup of `time tutorial` was asked for.
  private let m_testTutorial: Bool;
  // The menus' reasons unset this session (logged once each), and a
  // shop's screen that still slowed our world after that (logged once a
  // screen).
  private let m_menusDropped: array<CName>;
  private let m_shopLogged: Bool;
  // (test) "time menu NAME SECONDS": a menu's slow motion as the game sets
  // it, without opening the menu.
  private let m_menuUntil: Float;
  private let m_menuName: String;
  // (test) The tutorial popup's settings before `time menu popup` set ours.
  private let m_popupWas: Variant;
  // The recorder's own sender, solo (recorder_full: RecordTick): no notice.
  private let m_quiet: Bool;

  public static func CounterSlots() -> Int32 {
    return 16;
  }

  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
    this.m_modSlow = 1.0;
    ArrayResize(this.m_counters, TandemTime.CounterSlots());
    let none = EntityID.FromHash(0ul);
    let i = 0;
    while i < ArraySize(this.m_counters) {
      this.m_counters[i] = none;
      i += 1;
    }
    // Its slots sized before job threads can reach it (Shots()).
    let shots = new TandemShots();
    shots.Start(game);
    this.m_shots = shots;
    this.m_neutral = 1.0;
    this.m_sentScale = 1.0;
    // Said, as Activities.reds Start: loaded out of a slow motion, its
    // bubble stayed on the others' games.
    TandemNative.SendTimeEffect(0, 1.0);
    this.m_fx = TandemTime.PuppetFx();
  }

  // The implant's effect played on a puppet while its player is in a
  // Sandevistan. The NPC Sandevistan's own effect is in TweakDB/entity data
  // we have not read: this is the one vanilla's Sandevistan boss carries
  // (AdamSmasher, final.reds:296271). Try others in game: "time fx NAME".
  public static func PuppetFx() -> CName {
    return n"sandevistan_medium_00";
  }

  public static func Of(game: GameInstance) -> ref<TandemTime> {
    let system = GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemSystem") as TandemSystem;
    return IsDefined(system) ? system.TimeSync() : null;
  }

  private func TandemSys() -> ref<TandemSystem> {
    return GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"TandemSystem") as TandemSystem;
  }

  private func RealNow() -> Float {
    return EngineTime.ToFloat(GameInstance.GetEngineTime(this.m_game));
  }

  private func SimNow() -> Float {
    return EngineTime.ToFloat(GameInstance.GetSimTime(this.m_game));
  }

  // ---- the frame ----

  // Each tick; `runs`: our world plays in a session. When it does not (a
  // loading screen, a fast travel, the session gone), nothing of another V's
  // bubble stays on it.
  public func Frame(runs: Bool) -> Void {
    if runs {
      this.Update();
    } else {
      this.Free("our world does not play");
    }
  }

  // The scanner slows our world, ours or a partner's we stand by: to 3 %
  // (2.51), which reads as a world that stands still (System.reds
  // WatchStill), and is none.
  public static func ScanSlows(game: GameInstance) -> Bool {
    let times = GameInstance.GetTimeSystem(game);
    return times.IsTimeDilationActive(n"focusMode") || times.IsTimeDilationActive(TandemTime.WorldReason());
  }

  public func Update() -> Void {
    if !TandemNative.IsStarted() {
      this.Free("no session");
      return;
    }
    let player = GetPlayer(this.m_game);
    let system = this.TandemSys();
    // Never behind the loading screen (TandemSystem.Tick checks it too).
    if !IsDefined(player) || !IsDefined(system) || system.You() == 0u || !system.IsPlaying() {
      this.Free("our world does not play");
      return;
    }
    let times = GameInstance.GetTimeSystem(this.m_game);
    let now = this.RealNow();
    this.EndTest(times, now);
    this.EndMenu(now);
    // Our menus slow nothing while another player is in the session: before
    // anything reads the world's factor.
    if TandemTime.SharedWorld() {
      this.DropMenus(times);
    }
    this.SendOurs(times, player);
    // Alone in the session, single player rules: nothing is shared.
    let others = system.PuppetPlayers();
    let together = ArraySize(others) > 0;
    if together && TandemNative.IsHost() && !TandemNative.IsTimeHostFull() {
      this.TakeBack(times);
    } else {
      ArrayClear(this.m_taken);
    }
    this.PuppetEffects(system);
    let exact = TandemClock.RealSeconds(this.m_game);
    if TandemClock.Between(this.m_lastBubbles, exact) >= 0.05 {
      let step = TandemClock.Between(this.m_lastBubbles, exact);
      this.m_lastBubbles = exact;
      this.Bubbles(system, player, step);
    }
    // Our world runs slower than the network (the host with time_host =
    // full), or faster (a ride's own skip, customFFTimeDilation at 10:
    // Transit.reds): the NPCs we share are exempted. Only while a dilation is
    // active: what GetActiveTimeDilation answers with none is unknown (0
    // would exempt everything, every frame).
    let exempt = together && TandemTime.Dilated(times);
    this.Apply(system, exempt);
    this.Measure(now);
    this.m_shots.Tick();
  }

  // The recorder, solo (System.reds RecordFull, recorder_full): our V's
  // time abilities as a session sends them. Reads only (but a test's own
  // dilation): nothing taken back, no bubble, no notice.
  public func RecordTick() -> Void {
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    this.m_quiet = true;
    let times = GameInstance.GetTimeSystem(this.m_game);
    // (test) "time test|scan|other|menu": its dilation ends here as in a
    // session.
    let now = this.RealNow();
    this.EndTest(times, now);
    this.EndMenu(now);
    this.SendOurs(times, player);
  }

  // Our V's time abilities, to the others when they change.
  private func SendOurs(times: ref<TimeSystem>, player: ref<GameObject>) -> Void {
    let abilities = 0;
    let scale = 1.0;
    let stats = GameInstance.GetStatsSystem(this.m_game);
    let id = Cast<StatsObjectID>(player.GetEntityID());
    // The factor is the one the game itself asked for (the implant's stat
    // with every modifier on it, a perk's or an effector's own value),
    // followed while it is on: a change mid-effect reaches the bubble.
    if times.IsTimeDilationActive(n"sandevistan") {
      abilities += 1;
      let asked = this.Asked(times, n"sandevistan", this.m_testUntil > 0.0 && Equals(this.m_testReason, n"sandevistan") ? this.m_testScale : 1.0);
      scale = MinF(scale, TandemTime.ScaleOf(stats.GetStatValue(id, gamedataStatType.TimeDilationSandevistanTimeScale), asked));
    } else {
      this.Forget(n"sandevistan");
    }
    if times.IsTimeDilationActive(n"kereznikov") {
      abilities += 2;
      let askedDodge = this.Asked(times, n"kereznikov", 1.0);
      scale = MinF(scale, TandemTime.ScaleOf(stats.GetStatValue(id, gamedataStatType.TimeDilationKerenzikovTimeScale), askedDodge));
    } else {
      this.Forget(n"kereznikov");
    }
    // Perks and implants that slow time: Focus, Deadeye's reload, and every
    // SetTimeDilationEffector on our V (Reflex Tuner, Synaptic Accelerator,
    // second chance, Berserk if its record slows time...).
    let slow = MinF(this.Slow(times, n"focusedStatePerkDilation"), this.Slow(times, n"coolReloadPerkDilation"));
    let kept: array<CName>;
    for reason in this.m_effectors {
      if times.IsTimeDilationActive(reason) {
        ArrayPush(kept, reason);
        slow = MinF(slow, this.Slow(times, reason));
      } else {
        this.Forget(reason);
      }
    }
    this.m_effectors = kept;
    if slow < 1.0 {
      abilities += 4;
      scale = MinF(scale, slow);
    }
    // The scanner's own slow motion: its bubble, at the factor the game set.
    let scan = this.Slow(times, n"focusMode");
    if times.IsTimeDilationActive(n"focusMode") {
      abilities += 8;
      scale = MinF(scale, scan);
    }
    this.CountScan((abilities & 8) != 0);
    // A slow motion none of those explains: another mod's (the time system
    // does not say whose reason it is), shared as a bubble like a perk's.
    let other = this.Unexplained(times);
    if other < 1.0 {
      if (abilities & 4) == 0 {
        abilities += 4;
      }
      scale = MinF(scale, other);
    }
    // No ability of time, told with them (proto::kTimeHacking): our upload.
    let hacks = TandemHacks.Get(this.m_game);
    if IsDefined(hacks) {
      abilities += hacks.OurUploads(this.m_game, this.RealNow());
    }
    if abilities == this.m_sentAbilities && AbsF(scale - this.m_sentScale) < 0.01 {
      this.SayStillOn();
      return;
    }
    this.m_sentAbilities = abilities;
    this.m_sentScale = scale;
    this.m_sentAt = this.RealNow();
    TandemNative.SendTimeEffect(abilities, scale);
    TandemNative.Log(s"time: our abilities \(abilities) (world speed \(scale))");
  }

  // Our slow motion goes on, as our time system says now: said every 2 s, or
  // the others let its bubble go (core's BubbleWatch: an end never told).
  private func SayStillOn() -> Void {
    let now = this.RealNow();
    if this.m_sentAbilities != 0 && now - this.m_sentAt >= 2.0 {
      this.m_sentAt = now;
      TandemNative.SendTimeEffect(this.m_sentAbilities, this.m_sentScale);
    }
  }

  // The world speed of a slow motion no reason we know of explains (a
  // mod's: OverclockOverheat's optional one, any other), else 1. The ones
  // we follow explain theirs; the local ones (LocalSlow) leave it alone
  // (core's TimeBubbles::UnexplainedSlow decides).
  private func Unexplained(times: ref<TimeSystem>) -> Float {
    if !TandemTime.Dilated(times) {
      this.m_modSlow = 1.0;
      this.m_newSlow = false;
      this.m_skipSlow = false;
      return 1.0;
    }
    let explained = 1.0;
    let followed = [n"sandevistan", n"kereznikov", n"focusedStatePerkDilation", n"coolReloadPerkDilation", n"focusMode"];
    for reason in this.m_effectors {
      ArrayPush(followed, reason);
    }
    for reason in followed {
      if times.IsTimeDilationActive(reason) {
        explained = MinF(explained, times.GetActiveTimeDilation(reason, true));
      }
    }
    let local = this.LocalSlow(times);
    let factor = TandemNative.TimeUnexplainedSlow(times.GetActiveTimeDilation(), explained, local);
    // The game slows the world now for reasons we cannot name: only a mod's
    // slow motion shared before, still at its factor, goes on being shared
    // (core's TimeBubbles::CoveredSlow).
    if this.GamesOwn() {
      factor = TandemNative.TimeCoveredSlow(factor, this.m_modSlow);
    }
    factor = this.Lasting(factor);
    this.m_modSlow = factor;
    if factor < 1.0 && !this.m_unexplainedSaid {
      this.m_unexplainedSaid = true;
      TandemNative.Log(s"time: a slow motion of no reason we know slows our world to \(factor): shared as a time bubble");
      if !this.m_quiet {
        TandemText.Notice(this.m_game, "Time-ModSlow");
      }
    }
    return factor;
  }

  // The game's own slow motions no reason names: its HUD hidden (a scene,
  // our V downed, a loading screen's end), a menu open (the hub: character,
  // inventory, map), a braindance, a fast travel, and the one to eight
  // seconds after a skip moved our clock, HUD shown (two games, 2026-12-26).
  private func GamesOwn() -> Bool {
    let system = TandemSystem.Of(this.m_game);
    let activities = IsDefined(system) ? system.Activities() : null;
    if IsDefined(activities) && activities.JustMovedClock() {
      this.m_skipSlow = true;
    }
    return this.m_skipSlow || TandemPartyHud.GameCovers(this.m_game) || TandemDialogue.MenuOpen(this.m_game)
      || TandemElsewhere.Inside(this.m_game) || TandemTravel.OnTrip(this.m_game);
  }

  // A slow motion not shared yet is, once it has lasted a quarter of a
  // second: photo mode's begins a tick before the game says photo mode is on.
  private func Lasting(factor: Float) -> Float {
    if factor >= 1.0 || this.m_modSlow < 1.0 {
      this.m_newSlow = false;
      return factor;
    }
    let now = this.RealNow();
    if !this.m_newSlow {
      this.m_newSlow = true;
      this.m_newSlowAt = now;
    }
    return now - this.m_newSlowAt >= 0.25 ? factor : 1.0;
  }

  // Photo mode is on: it stops our world itself, and no V's bubble does.
  private func PhotoMode() -> Bool {
    let photo = GameInstance.GetPhotoModeSystem(this.m_game);
    let presence = TandemPresenceSync.Of(this.m_game);
    return (IsDefined(photo) && photo.IsPhotoModeActive()) || (IsDefined(presence) && presence.InPhotoMode());
  }

  // A slow motion on now that is ours alone (melee hit stop, deflect, a
  // menu's, a ride's skip, our V slowed by another V's bubble, a shop's
  // screen, photo mode, the game's own while it hides its HUD): never another's to see.
  private func LocalSlow(times: ref<TimeSystem>) -> Bool {
    let local = this.IsSlowed() || this.PhotoMode();
    let kept = [n"meleeHit", n"meleeHitStrong", n"deflect", n"customFFTimeDilation", n"tandemBubble", n"timeDilation", n"TimeSkip", n"NetworkBreach",
      TweakDBInterface.GetCName(t"timeSystem.radialMenu.reason", n""), TweakDBInterface.GetCName(t"timeSystem.hubMenu.reason", n""),
      TweakDBInterface.GetCName(t"timeSystem.vehicleRadioMenu.reason", n""), TweakDBInterface.GetCName(t"timeSystem.nanoWireBreach.reason", n""),
      TweakDBInterface.GetCName(t"timeSystem.settings.reason", n"")];
    // (Never shared back: two games would hold each other slowed for good.)
    ArrayPush(kept, TandemTime.WorldReason());
    for reason in TandemTime.MenuReasons() {
      ArrayPush(kept, reason);
    }
    for reason in kept {
      if IsNameValid(reason) && times.IsTimeDilationActive(reason) {
        local = true;
      }
    }
    // A shop's or the stash's screen slows the world (0.05) for a reason
    // scripts cannot name: ours alone, like any menu's.
    let vendors = TandemVendors.Of(this.m_game);
    if IsDefined(vendors) && vendors.ScreenUp() {
      local = true;
    }
    // (The game slows the world to 0.05 as a loading screen or a fade to
    // black ends, for a reason scripts cannot name either: two seconds
    // after it hides its HUD, until the HUD is back (a frame after a save's
    // load or a teleport, 3 s at a fast travel's end; all 40 of a day's
    // sweep on a guest, 2026-12-22, were taken for a mod's and shared as a
    // bubble). Ours alone: Unexplained shares nothing new while the HUD is
    // hidden, only a mod's slow motion shared before, TimeCoveredSlow.)
    return local;
  }

  // ---- our menus ----

  // Another player is in the session: our world is shared, host or guest
  // (each runs people, cars and turrets the others see), and no menu, popup
  // or screen of ours may stop it: they would stand still on the others'
  // screens, and a partner sit in our stopped car. Alone: single player's
  // menus. Reads natives only (the wraps at the end call it from wherever
  // the game opens a menu).
  public static func SharedWorld() -> Bool {
    if !TandemNative.IsStarted() {
      return false;
    }
    let others = TandemNative.OtherPlayers();
    return ArraySize(others) > 0;
  }

  // ...nor slow it: the menus that go through a profile (the wheels, the
  // phone, the hub menu, the radio), the same rule. Apart, so that those
  // alone can be let slow a guest's world again.
  public static func WheelsKeepWorld() -> Bool {
    return TandemTime.SharedWorld();
  }

  // The slow motion or stop the menus and screens set by name, without a
  // TimeDilationHelper profile (docs/research/coop-time.md §3.4): the map
  // (WorldMapMenuGameController, 0), a shop's, the stash's, the ripperdoc's
  // and the wardrobe's screens (VendorStash, 0, the player's factor too), a
  // tutorial popup (UI_TutorialPopup, 0) and the breach's screen (minigame,
  // 1e-5). Not here: the time-skip wheel (TimeSkip: Activities.reds asks
  // everyone) and the breach's dive (NetworkBreach: a listener waits for it
  // to end, coop-time.md §8 question 6).
  public static func StopReasons() -> array<CName> {
    return [n"WorldMap", n"VendorStash", n"UI_TutorialPopup", n"minigame"];
  }

  // With them, the profiles' reasons (the wrap at the end refuses those
  // menus; one opened before the session began is unset by DropMenus).
  public static func MenuReasons() -> array<CName> {
    let reasons = TandemTime.StopReasons();
    for profile in [t"timeSystem.radialMenu.reason", t"timeSystem.hubMenu.reason", t"timeSystem.vehicleRadioMenu.reason"] {
      let reason = TweakDBInterface.GetCName(profile, n"");
      if IsNameValid(reason) && !ArrayContains(reasons, reason) {
        ArrayPush(reasons, reason);
      }
    }
    return reasons;
  }

  // Another player in the session: each menu's reason unset as soon
  // as it is set (the script tick runs on real time: a frame of it at most).
  // The menu's own close unsets it again, which changes nothing.
  private func DropMenus(times: ref<TimeSystem>) -> Void {
    let reasons = TandemTime.WheelsKeepWorld() ? TandemTime.MenuReasons() : TandemTime.StopReasons();
    for reason in reasons {
      if times.IsTimeDilationActive(reason) {
        times.UnsetTimeDilation(reason, n"None");
        // Those set our V's own factor too (VendorStash, the profiles).
        if !Equals(reason, n"WorldMap") && !Equals(reason, n"UI_TutorialPopup") && !Equals(reason, n"minigame") {
          times.UnsetTimeDilationOnLocalPlayerZero(reason, n"None");
        }
        if !ArrayContains(this.m_menusDropped, reason) {
          ArrayPush(this.m_menusDropped, reason);
          TandemNative.Log(s"time: a menu (\(NameToString(reason))) would slow the shared world: unset, no menu slows it");
        }
      }
    }
    // A shop's or the stash's screen slowed our world to 0.05 under a reason
    // scripts could not name (seen 2026-11-21): what is left of it, once a
    // screen, with the names it might be under.
    let vendors = TandemVendors.Of(this.m_game);
    let up = IsDefined(vendors) && vendors.ScreenUp();
    if up && !this.m_shopLogged && TandemTime.Dilated(times) {
      this.m_shopLogged = true;
      let hub = TweakDBInterface.GetCName(t"timeSystem.hubMenu.reason", n"");
      TandemNative.Log(s"time: a shop's screen still slows the shared world to \(times.GetActiveTimeDilation()) (VendorStash \(times.IsTimeDilationActive(n"VendorStash")), hub menu \(NameToString(hub)) \(IsNameValid(hub) && times.IsTimeDilationActive(hub))): the NPCs we share are exempted");
    } else if !up {
      this.m_shopLogged = false;
    }
  }

  // Our world stood still 5 s in the session with no menu over it
  // (System.reds WatchStill) while a shop's screen's stop is on (VendorStash
  // 0, the world's and our V's: the shop's, the ripperdoc's, the stash's, the
  // wardrobe's and the mirror's screens set it as they open and unset it as
  // they close, every one a full-screen menu). Its screen left our view
  // without its close: pair-listen-guest 2026-12-22, a ripperdoc's screen up
  // when its scene was stopped and our V teleported, its controller never
  // uninitialized (the thread probe: OnInitialize×1, no OnUninitialize), the
  // guest's world still from then on, through two more sessions, until a
  // restart (research time.md §13.442). Given back as the screen's close
  // does: that close if one is still bound, the stop unset; said.
  public static func GiveBackMenuStop(game: GameInstance) -> Void {
    let times = GameInstance.GetTimeSystem(game);
    if !times.IsTimeDilationActive(n"VendorStash") {
      return;
    }
    // Our own test's stash (`time menu stash`): its own end unsets it.
    let time = TandemTime.Of(game);
    if IsDefined(time) && Equals(time.m_menuName, "stash") {
      return;
    }
    let vendors = TandemVendors.Of(game);
    let closed = IsDefined(vendors) && vendors.CloseScreen();
    times.UnsetTimeDilation(n"VendorStash", n"None");
    times.UnsetTimeDilationOnLocalPlayerZero(n"VendorStash", n"None");
    TandemDegraded.Fallback("menu stop left", s"a shop's screen out of view still stopped our world (VendorStash): \(closed ? "its close asked, " : "")its stop unset by hand");
  }

  // Our world runs slowed now: a dilation is active and its factor is one.
  private static func Dilated(times: ref<TimeSystem>) -> Bool {
    if !times.IsTimeDilationActive() {
      return false;
    }
    let factor = times.GetActiveTimeDilation();
    return factor > 0.0 && (factor < 0.99 || factor > 1.01);
  }

  // An implant's stat, or the test's scale when there is none (no implant).
  private static func ScaleOf(stat: Float, fallback: Float) -> Float {
    return stat > 0.0 && stat < 1.0 ? stat : fallback;
  }

  // The factor the game asked for under a reason: read while it is still
  // there, remembered once our takeback has put the reason at normal speed.
  private func Asked(times: ref<TimeSystem>, reason: CName, fallback: Float) -> Float {
    let factor = times.GetActiveTimeDilation(reason, true);
    let index = ArrayFindFirst(this.m_askedReasons, reason);
    if factor > 0.0 && factor < 0.99 {
      if index < 0 {
        ArrayPush(this.m_askedReasons, reason);
        ArrayPush(this.m_askedScales, factor);
      } else {
        this.m_askedScales[index] = factor;
      }
      return factor;
    }
    return index < 0 ? fallback : this.m_askedScales[index];
  }

  private func Forget(reason: CName) -> Void {
    let index = ArrayFindFirst(this.m_askedReasons, reason);
    if index >= 0 {
      ArrayErase(this.m_askedReasons, index);
      ArrayErase(this.m_askedScales, index);
    }
  }

  // A slow-motion reason's factor while it is on (1: off).
  private func Slow(times: ref<TimeSystem>, reason: CName) -> Float {
    if !times.IsTimeDilationActive(reason) {
      this.Forget(reason);
      return 1.0;
    }
    return this.Asked(times, reason, 1.0);
  }

  // A SetTimeDilationEffector slowed time for our V (the wrap below): its
  // reason is followed like the perks' until it ends.
  public func EffectorOn(reason: CName, dilation: Float) -> Void {
    if !IsNameValid(reason) || Equals(reason, n"sandevistan") || Equals(reason, n"kereznikov") || Equals(reason, n"focusMode") {
      return;
    }
    if !ArrayContains(this.m_effectors, reason) {
      ArrayPush(this.m_effectors, reason);
      TandemNative.Log(s"time: effector dilation \(NameToString(reason)) at \(dilation)");
    }
  }

  // Host (time_host = bubble): the world part of our V's dilations taken
  // back. The reasons a state holds are kept active at normal speed (their
  // state ends on "no longer active", and unsets them itself); the ones that
  // expire on their own are unset.
  private func TakeBack(times: ref<TimeSystem>) -> Void {
    this.Hold(times, n"sandevistan", 999.0);
    this.Hold(times, n"kereznikov", 999.0);
    this.Hold(times, n"focusedStatePerkDilation", 12.0);
    this.Hold(times, n"coolReloadPerkDilation", 3.0);
    // The scanner's state sets its dilation again whenever none is active
    // (TimeDilationFocusModeEvents.OnUpdate): held, never unset.
    this.Hold(times, n"focusMode", 999.0);
    // Effector dilations end by their own unset (ActionOff) or duration;
    // held a little at a time so one that only expires still does.
    for reason in this.m_effectors {
      this.Hold(times, reason, 0.5);
    }
    this.Drop(times, n"meleeHit");
    this.Drop(times, n"deflect");
    let left = times.GetActiveTimeDilation();
    let now = this.RealNow();
    if TandemTime.Dilated(times) && now - this.m_unknownLogged > 5.0 {
      this.m_unknownLogged = now;
      TandemNative.Log(s"time: an unknown dilation slows the world to \(left) (a menu, or a reason to add)");
    }
  }

  private func Hold(times: ref<TimeSystem>, reason: CName, duration: Float) -> Void {
    if !times.IsTimeDilationActive(reason) {
      ArrayRemove(this.m_taken, reason);
      return;
    }
    let asked = times.GetActiveTimeDilation(reason, true);
    if asked >= 0.99 {
      return;
    }
    this.Asked(times, reason, 1.0);
    times.SetTimeDilation(reason, this.m_neutral, duration, n"None", n"None");
    if !this.m_neutralChecked {
      this.m_neutralChecked = true;
      if !times.IsTimeDilationActive(reason) {
        this.m_neutral = 0.999;
        times.SetTimeDilation(reason, this.m_neutral, duration, n"None", n"None");
        TandemNative.Log("time: a dilation of 1.0 reads as none: taken-back dilations are kept at 0.999");
      }
    }
    if !ArrayContains(this.m_taken, reason) {
      ArrayPush(this.m_taken, reason);
      TandemNative.Log(s"time: \(NameToString(reason)) would slow the shared world to \(asked): kept at \(this.m_neutral), still active \(times.IsTimeDilationActive(reason))");
    }
  }

  private func Drop(times: ref<TimeSystem>, reason: CName) -> Void {
    if times.IsTimeDilationActive(reason) {
      times.UnsetTimeDilation(reason, n"None");
      TandemNative.Log(s"time: \(NameToString(reason)) dropped (it would slow the shared world)");
    }
  }

  // ---- the bubbles ----

  // The other Vs with an ability on whose bubble still holds (core's
  // BubbleWatch): not a dead or downed one's, nor one's in another world,
  // nor one's whose game says nothing any more (crashed, hung, loading, its
  // link lost), whose last word may be that it scans: nobody stays slowed
  // for it. Those let go are said.
  private func LiveOwners(step: Float) -> array<Uint32> {
    // (Those with a bubble: one that only hacks has none, proto::kTimeHacking.)
    let players: array<Uint32>;
    for player in TandemNative.TimePlayers() {
      if (TandemNative.TimeAbilities(player) & 15) != 0 {
        ArrayPush(players, player);
      }
    }
    let away: array<Bool>;
    for player in players {
      ArrayPush(away, TandemNative.RemoteLife(player) != 0 || TandemElsewhere.IsElsewhere(this.m_game, player));
    }
    let live = TandemNative.TimeLive(step, players, away);
    for quiet in TandemNative.TimeGoneQuiet() {
      TandemNative.Log(s"time: player \(quiet)'s bubble ended here: nothing heard of its V for a second");
    }
    for unsaid in TandemNative.TimeUnsaid() {
      TandemNative.Log(s"time: player \(unsaid)'s bubble ended here: no sign of it for 5 s, its end never said");
    }
    return live;
  }

  // Every shared NPC here, our own and the proxies of the others', and where
  // it stands.
  private func People(system: ref<TandemSystem>, out ids: array<Uint32>, out positions: array<Vector4>) -> Void {
    let npcs = system.NpcsSync();
    if IsDefined(npcs) {
      let shared = npcs.TimeIds();
      let entities = npcs.TimeEntities();
      let i = 0;
      while i < ArraySize(shared) {
        let body = GameInstance.FindEntityByID(this.m_game, entities[i]) as GameObject;
        if IsDefined(body) {
          ArrayPush(ids, shared[i]);
          ArrayPush(positions, body.GetWorldPosition());
        }
        i += 1;
      }
      // ...and the proxies of the NPCs the others run.
      let shown = npcs.ProxyIds();
      let bodies = npcs.ProxyEntities();
      i = 0;
      while i < ArraySize(shown) {
        let proxy = npcs.ProxyBody(bodies[i]) as GameObject;
        if IsDefined(proxy) {
          ArrayPush(ids, shown[i]);
          ArrayPush(positions, proxy.GetWorldPosition());
        }
        i += 1;
      }
    }
  }

  private func Bubbles(system: ref<TandemSystem>, player: ref<GameObject>, step: Float) -> Void {
    let owners: array<Uint32>;
    let kinds: array<Int32>;
    let scales: array<Float>;
    let at: array<Vector4>;
    // Every other bubble is a scanner's (for the partner's measure).
    let scansOnly = true;
    // Ours and the others' through the core's rule (TimeBubbleScale): the
    // abilities that make a bubble, the scanner among them, the same on the
    // host and on a guest. Ours is also our `own` below: a V scanning, or in
    // a Sandevistan, is slowed by another V's bubble only by the ratio.
    let own = TandemNative.TimeBubbleScale(this.m_sentAbilities, this.m_sentScale);
    // A bubble is centred on what its V sees and acts on: its remote view
    // while it has one (a camera's takeover, a car driven remotely:
    // RemoteView.reds; remote-views.md), else its body.
    let body = player.GetWorldPosition();
    if own < 1.0 {
      ArrayPush(owners, system.You());
      ArrayPush(kinds, this.m_sentAbilities);
      ArrayPush(scales, own);
      ArrayPush(at, TandemRemoteView.OurCentre(this.m_game, body));
    }
    let live = this.LiveOwners(step);
    for other in live {
      let abilities = TandemNative.TimeAbilities(other);
      let scale = TandemNative.TimeBubbleScale(abilities, TandemNative.TimeScale(other));
      let spot = TandemRemoteView.CentreOf(other, TandemNative.RemotePosition(other));
      if scale < 1.0 && spot.W != 0.0 {
        if (abilities & 7) != 0 {
          scansOnly = false;
        }
        ArrayPush(owners, other);
        ArrayPush(kinds, abilities);
        ArrayPush(scales, scale);
        ArrayPush(at, spot);
      }
    }
    let ids: array<Uint32>;
    let positions: array<Vector4>;
    // (No bubble: core's list ends whoever is in it, 20 times a second
    // nobody's place looked up: 235 bodies at a crowded corner.)
    if ArraySize(owners) > 0 {
      this.People(system, ids, positions);
    }
    let changes = TandemNative.UpdateTimeBubbles(owners, scales, at, ids, positions);
    // Said when an NPC's speed changed, and when a bubble came or went (one
    // with no NPC in it too: where it is centred is logged).
    let came = ArraySize(owners) != ArraySize(this.m_bubbleOwners);
    for owner in owners {
      if !ArrayContains(this.m_bubbleOwners, owner) {
        came = true;
      }
    }
    if ArraySize(changes) > 0 || came {
      this.ReportBubbles(owners, at, system.You());
    }
    let slow = TandemNative.TimeSlowing(system.You(), own, body, owners, kinds, scales, at, this.IsSlowed(), VehicleComponent.IsMountedToVehicle(this.m_game, player), this.Apart(player), TandemNative.IsHost() && !TandemNative.IsTimeHostFull());
    this.Slowed(player, slow, scansOnly);
  }

  // Our V is dead or downed, in a remote view (the camera, turret or car it
  // acts through is where its time is: RemoteView.reds), in a scene (its
  // lines and its clock are the story's, the same for all who hear it), in
  // another world or on a fast travel: no other V's bubble slows us.
  private func Apart(player: ref<GameObject>) -> Bool {
    let system = this.TandemSys();
    let revive = IsDefined(system) ? system.Revive() : null;
    let tier = PlayerPuppet.GetSceneTier(player as PlayerPuppet);
    return player.IsDead() || (IsDefined(revive) && revive.IsDown()) || TandemRemoteView.Ours(this.m_game).on || (tier >= 2 && tier <= 5) || TandemElsewhere.Inside(this.m_game) || TandemTravel.OnTrip(this.m_game);
  }

  public func IsSlowed() -> Bool {
    return this.m_worldSet || this.m_selfSet;
  }

  // Our game's world is slowed by another V's bubble, by us (read from the
  // state machine's hook below too).
  public func SlowsWorld() -> Bool {
    return this.m_worldSet;
  }

  // What the others' bubbles ask of our game now, done: our whole world, our
  // V in it, or our V alone.
  private func Slowed(player: ref<GameObject>, slow: TandemSlowing, scansOnly: Bool) -> Void {
    let was = this.IsSlowed();
    let on = slow.world < 0.999 || slow.ourV < 0.999;
    if on {
      this.NoteSlowed(was, slow.by, scansOnly);
    }
    this.SlowV(player, slow.ourV, scansOnly);
    this.SlowWorld(slow.world, scansOnly);
    if was && !on {
      this.CountSlowed();
      TandemNative.Log(s"time: our V back to its own speed after \(this.m_lastSlowed) s");
    }
  }

  private func NoteSlowed(was: Bool, by: Uint32, scansOnly: Bool) -> Void {
    if !was {
      this.m_slowedSince = this.RealNow();
      this.m_slowedByScan = scansOnly;
      this.CueOn(by);
    } else if !scansOnly {
      this.m_slowedByScan = false;
    }
  }

  // Our game's world as slow as the bubble our V stands in, as the scanner's
  // own state slows its game's (TimeDilationFocusModeEvents): the only way a
  // car slows (vehicles have no time of their own: not TimeDilatable), ours
  // with our V in it and the street's we run. The people we share follow
  // their own bubbles (Apply); what the network moves here keeps the speed
  // its own game gives it.
  private func SlowWorld(factor: Float, scansOnly: Bool) -> Void {
    if factor >= 0.999 {
      this.FreeWorld();
      return;
    }
    if this.m_worldSet && AbsF(factor - this.m_worldFactor) < 0.005 {
      return;
    }
    let times = GameInstance.GetTimeSystem(this.m_game);
    if !this.m_worldSet {
      // Our V with it (a Sandevistan's end may leave it exempt).
      times.SetIgnoreTimeDilationOnLocalPlayerZero(false);
    }
    this.m_worldSet = true;
    this.m_worldFactor = factor;
    times.SetTimeDilation(TandemTime.WorldReason(), factor, 999.0, scansOnly ? n"FocusModeEaseIn" : n"KereznikovDodgeEaseIn", n"None");
    TandemNative.Log(s"time: our V slowed to \(factor), our world with it (in another V's bubble\(scansOnly ? ", a scanner's" : ""))");
  }

  private func FreeWorld() -> Void {
    if !this.m_worldSet {
      return;
    }
    this.m_worldSet = false;
    this.m_worldFactor = 1.0;
    // At once, as the scanner's own (its profile's easeOutCurve: None).
    GameInstance.GetTimeSystem(this.m_game).UnsetTimeDilation(TandemTime.WorldReason(), n"None");
  }

  public static func WorldReason() -> CName {
    return n"tandemWorld";
  }

  // Everything of another V's bubble off our game: the session or our world
  // ends, or our world does not play (System.reds, each tick that does not
  // Update). `why`: said when something was on.
  public func Free(why: String) -> Void {
    if !this.IsSlowed() {
      return;
    }
    this.FreeWorld();
    this.FreeV();
    this.CountSlowed();
    TandemNative.Log(s"time: our V back to its own speed (\(why))");
  }

  // How long we were slowed, and the cue off.
  private func CountSlowed() -> Void {
    let seconds = this.RealNow() - this.m_slowedSince;
    this.m_lastSlowed = seconds;
    this.m_slowedSeconds += seconds;
    if this.m_slowedByScan {
      this.m_slowedScanSeconds += seconds;
    }
    this.CueOff();
  }

  // Our V alone in another V's bubble: with an ability of its own on (`own`:
  // the scanner too), which slows our world already, or on a host whose world
  // is kept (time_host = bubble). Its factor is the ratio of the other's
  // bubble to its own (PlayerFactor), and it is the whole slow: the scanner
  // and the Sandevistan exempt our V from their global dilation
  // (SetIgnoreTimeDilationOnLocalPlayerZero(true), final.reds
  // 522203-522207), so nothing multiplies it. The player's own time factor
  // (what Kerenzikov gives V, TimeSystem.SetTimeDilationOnLocalPlayerZero,
  // final.reds:53870), eased in and out with Kerenzikov's curves. If the time
  // system counts that as a dilation being active (it would bar our V's own
  // Sandevistan, whose enter condition refuses under a foreign dilation,
  // final.reds:523680), the per-entity dilation on V is used instead
  // (checked once). Our reason, "tandemBubble", is never theirs: their state
  // machines set and unset "focusMode" and "sandevistan" by name and never
  // touch it. The scanner's profile slows the player too (0.1,
  // applyTimeDilationToPlayer, 2.51): two who scan are on an equal footing,
  // so ours is not on then.
  // script logic: which of the engine's two ways slows our V is what the
  // engine itself answers, asked once; the factor is core's (SlowFor).
  private func SlowV(player: ref<GameObject>, factor: Float, scansOnly: Bool) -> Void {
    if factor >= 0.999 {
      this.FreeV();
      return;
    }
    if this.m_selfSet && AbsF(factor - this.m_selfFactor) < 0.01 {
      return;
    }
    let times = GameInstance.GetTimeSystem(this.m_game);
    if !this.m_selfEntity {
      times.SetTimeDilationOnLocalPlayerZero(n"tandemBubble", factor, 999.0, n"KereznikovDodgeEaseIn", n"KerenzikovEaseOut");
      if !this.m_selfChecked {
        this.m_selfChecked = true;
        if times.IsTimeDilationActive(n"tandemBubble") {
          times.UnsetTimeDilationOnLocalPlayerZero(n"tandemBubble", n"None");
          this.m_selfEntity = true;
          TandemNative.Log("time: the player's own factor counts as an active dilation: our V is slowed as an entity instead");
        }
      }
    }
    if this.m_selfEntity && !this.m_selfEntitySaid {
      this.m_selfEntitySaid = true;
      TandemDegraded.Fallback("v slowed as entity", "the player's own factor counts as an active dilation: our V is slowed as an entity");
    }
    if this.m_selfEntity {
      let body = player as gamePuppet;
      if IsDefined(body) {
        body.SetIndividualTimeDilation(n"tandemBubble", factor, 999.0, n"KereznikovDodgeEaseIn", n"KerenzikovEaseOut", true, false);
      }
    }
    this.m_selfSet = true;
    this.m_selfFactor = factor;
    let whose = scansOnly ? ", a scanner's" : "";
    TandemNative.Log(s"time: our V slowed to \(factor) (in another V's bubble\(whose); own ability \(this.m_sentAbilities) at \(this.m_sentScale))");
  }

  private func FreeV() -> Void {
    if !this.m_selfSet {
      return;
    }
    this.m_selfSet = false;
    this.m_selfFactor = 1.0;
    if this.m_selfEntity {
      let body = GetPlayer(this.m_game);
      if IsDefined(body) && body.HasIndividualTimeDilation(n"tandemBubble") {
        body.UnsetIndividualTimeDilation(n"KerenzikovEaseOut");
      }
    } else {
      GameInstance.GetTimeSystem(this.m_game).UnsetTimeDilationOnLocalPlayerZero(n"tandemBubble", n"KerenzikovEaseOut");
    }
  }

  // ---- the cue on our side while another V's bubble slows us ----

  // The game's own soft slow motion, as the Focus perk plays it on V when it
  // slows time a little (AimingStateEvents, final.reds:542843-542849; its
  // end, :44513-44514): its full-screen effect on our V and its enter
  // sound; the exit sound when we are free again. Subtle on purpose: being
  // slowed reads as "my partner's slow time", not as a fault. Only while the
  // factor is under 1 (TimeSlowing): our own ability matching the
  // bubble plays nothing. Our own Focus or Deadeye reload holding the same
  // effect keeps it: never started nor broken here then.
  public static func CueEffect() -> CName {
    return n"cool_perk_focused_state_fullscreen";
  }

  private func OwnFocus() -> Bool {
    let times = GameInstance.GetTimeSystem(this.m_game);
    return times.IsTimeDilationActive(n"focusedStatePerkDilation") || times.IsTimeDilationActive(n"coolReloadPerkDilation");
  }

  private func CueOn(by: Uint32) -> Void {
    let player = GetPlayer(this.m_game);
    if this.m_cueOn || !IsDefined(player) {
      return;
    }
    this.m_cueOn = true;
    this.m_cueKept = this.OwnFocus();
    if !this.m_cueKept {
      GameObjectEffectHelper.StartEffectEvent(player, TandemTime.CueEffect(), false);
    }
    GameObject.PlaySoundEvent(player, n"time_dilation_focused_enter");
    let abilities = by != 0u ? TandemNative.TimeAbilities(by) : 0;
    TandemNative.Log(s"time: slowed by player \(by)'s bubble (abilities \(abilities)): the game's slow-motion cue on (\(NameToString(TandemTime.CueEffect()))\(this.m_cueKept ? ", kept by our own Focus" : ""), time_dilation_focused_enter)");
    if !this.m_cueNoticed && by != 0u {
      this.m_cueNoticed = true;
      let key = "Time-SlowedOther";
      if (abilities & 7) == 0 && (abilities & 8) != 0 {
        key = "Time-SlowedScanner";
      } else if (abilities & 1) != 0 {
        key = "Time-SlowedSandevistan";
      }
      TandemText.Notice(this.m_game, key, TandemPartyHud.NameOf(by));
    }
  }

  private func CueOff() -> Void {
    if !this.m_cueOn {
      return;
    }
    this.m_cueOn = false;
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    if !this.m_cueKept && !this.OwnFocus() {
      GameObjectEffectHelper.BreakEffectLoopEvent(player, TandemTime.CueEffect());
    }
    GameObject.PlaySoundEvent(player, n"time_dilation_focused_exit");
    TandemNative.Log("time: the slow-motion cue off (time_dilation_focused_exit)");
  }

  // Our scanner's bubble starts or ends: how long each ran, in real time.
  private func CountScan(on: Bool) -> Void {
    let now = this.RealNow();
    if on && this.m_scanSince <= 0.0 {
      this.m_scanSince = now;
    } else if !on && this.m_scanSince > 0.0 {
      let seconds = now - this.m_scanSince;
      this.m_scanSince = 0.0;
      this.m_scanSeconds += seconds;
      this.m_scans += 1;
      TandemNative.Log(s"time: our scanner's bubble ran \(seconds) s");
    }
  }

  // One line per bubble whose size changed, and per bubble that ended.
  private func ReportBubbles(owners: array<Uint32>, at: array<Vector4>, you: Uint32) -> Void {
    let i = 0;
    while i < ArraySize(this.m_bubbleOwners) {
      if !ArrayContains(owners, this.m_bubbleOwners[i]) {
        TandemNative.Log(s"time: bubble of player \(this.m_bubbleOwners[i]) ended");
      }
      i += 1;
    }
    let sizes: array<Int32>;
    let k = 0;
    for owner in owners {
      let size = TandemNative.TimeBubbleMembers(owner);
      let index = ArrayFindFirst(this.m_bubbleOwners, owner);
      if index < 0 || this.m_bubbleSizes[index] != size {
        // Where it is centred: its V, or its remote view (RemoteView.reds).
        let centre = at[k];
        let ours = TandemRemoteView.Ours(this.m_game);
        let theirs = TandemRemoteView.ViewOf(owner);
        let view = owner == you ? ours.on : theirs.W != 0.0;
        TandemNative.Log(s"time: bubble of player \(owner): \(size) NPC(s), centred on its \(view ? "remote view" : "V") at \(centre.X) \(centre.Y) \(centre.Z)");
      }
      ArrayPush(sizes, size);
      k += 1;
    }
    this.m_bubbleOwners = owners;
    this.m_bubbleSizes = sizes;
  }

  // Host: each NPC we share at its bubble's speed, ignoring our own global
  // factor; with `exempt`, the other shared NPCs at normal speed, ignoring
  // it too. Only the host's own NPCs, run by the game's AI as vanilla's
  // per-entity dilations are: proxies and puppets are moved by tandem's own
  // movement controller (plugin/src/engine/controller.cpp), and a dilation
  // on those is untried. Suspected in the freeze of 2026-11-18: on the
  // first frame after "playing" this set a dilation on every puppet and
  // proxy (`exempt` was likely true with no dilation at all).
  private func Apply(system: ref<TandemSystem>, exempt: Bool) -> Void {
    // No bubble (every factor is 1), nobody to exempt, nobody of ours to
    // give back: no NPC wants anything (each was asked, each frame).
    if !exempt && ArraySize(this.m_bubbleOwners) == 0 && ArraySize(this.m_applied) == 0 {
      return;
    }
    for applied in this.m_applied {
      applied.seen = false;
    }
    let npcs = system.NpcsSync();
    // The NPCs we run: their owner slows them inside a bubble.
    if IsDefined(npcs) {
      let shared = npcs.TimeIds();
      let entities = npcs.TimeEntities();
      let i = 0;
      while i < ArraySize(shared) {
        // An enemy answering with its own Sandevistan is not slowed by a
        // bubble while it does (Counter).
        let entity = entities[i];
        let counters = EntityID.IsDefined(entity) && ArrayContains(this.m_counters, entity);
        let factor = counters ? 1.0 : TandemNative.TimeFactorOf(shared[i]);
        this.Want(entities[i], factor, exempt, shared[i]);
        i += 1;
      }
    }
    // No longer a target (gone, dead, no longer shared): given back, unless
    // Want gave it back already (factor -1).
    let kept: array<ref<TandemTimeApplied>>;
    for applied in this.m_applied {
      if applied.seen {
        ArrayPush(kept, applied);
      } else if applied.factor >= 0.0 {
        this.Release(applied.id, n"None");
      }
    }
    this.m_applied = kept;
  }

  private func Want(id: EntityID, factor: Float, exempt: Bool, npc: Uint32) -> Void {
    let wanted = factor < 0.999 || exempt;
    let applied = this.Find(id);
    if IsDefined(applied) {
      applied.seen = wanted;
      if wanted && AbsF(applied.factor - factor) > 0.001 {
        this.Set(id, factor, npc);
        applied.factor = factor;
      } else if !wanted && applied.factor >= 0.0 {
        // Out of its last bubble: eased back like the implant's own end.
        this.Release(id, applied.factor < 0.999 ? n"SandevistanEaseOut" : n"None");
        if npc != 0u && applied.factor < 0.999 {
          TandemNative.Log(s"time: npc \(npc) back to normal speed");
        }
        applied.factor = -1.0;
      }
      return;
    }
    if !wanted {
      return;
    }
    if this.Set(id, factor, npc) {
      let entry = new TandemTimeApplied();
      entry.id = id;
      entry.factor = factor;
      entry.seen = true;
      ArrayPush(this.m_applied, entry);
    }
  }

  private func Set(id: EntityID, factor: Float, npc: Uint32) -> Bool {
    let body = GameInstance.FindEntityByID(this.m_game, id) as gamePuppet;
    if !IsDefined(body) {
      return false;
    }
    // An entity has one dilation of its own: an NPC that set one itself (an
    // enemy Sandevistan answering ours, sandevistanVersusSandevistan; a hit
    // reaction) keeps it, as in single player, and joins when it is over.
    if body.HasIndividualTimeDilation() {
      if !body.HasIndividualTimeDilation(n"tandemTime") {
        return false;
      }
      body.UnsetIndividualTimeDilation(n"None");
    }
    body.SetIndividualTimeDilation(n"tandemTime", factor, 999.0, n"None", n"None", true, false);
    if npc != 0u && factor < 0.999 {
      TandemNative.Log(s"time: npc \(npc) at \(factor) (now \(body.GetTimeDilationValue()), ignoring our global factor \(body.IsIgnoringGlobalTimeDilation()))");
    }
    return true;
  }

  private func Release(id: EntityID, curve: CName) -> Void {
    let body = GameInstance.FindEntityByID(this.m_game, id) as gamePuppet;
    if IsDefined(body) && body.HasIndividualTimeDilation(n"tandemTime") {
      body.UnsetIndividualTimeDilation(curve);
    }
  }

  private func Find(id: EntityID) -> ref<TandemTimeApplied> {
    for applied in this.m_applied {
      if applied.id == id {
        return applied;
      }
    }
    return null;
  }

  // ---- enemies with a Sandevistan, and bullets ----

  // An NPC's AI starts or ends its answer to a Sandevistan (the wraps at the
  // end). In single player the NPC speeds itself up by what V's slows the
  // world (final.reds:427380-427400), so it moves at real speed for as long:
  // here it is left out of every bubble for as long. The host's own V's
  // case is the game's own; this gives a guest's bubble the same.
  public func Counter(npc: ref<GameObject>, on: Bool) -> Void {
    if !IsDefined(npc) {
      return;
    }
    let id = npc.GetEntityID();
    let none = EntityID.FromHash(0ul);
    let i = ArrayFindFirst(this.m_counters, id);
    if on && i < 0 {
      // No free slot (16 at once): it stays in the bubbles.
      let free = ArrayFindFirst(this.m_counters, none);
      if free >= 0 {
        this.m_counters[free] = id;
        let count = 0;
        for counter in this.m_counters {
          if EntityID.IsDefined(counter) {
            count += 1;
          }
        }
        TandemNative.Log(s"time: an NPC answers with its own sandevistan (\(count) now)");
      }
    } else if !on && i >= 0 {
      this.m_counters[i] = none;
    }
  }

  // The speed we set on an entity (-1: none).
  public func AppliedFactor(id: EntityID) -> Float {
    let applied = this.Find(id);
    return IsDefined(applied) ? applied.factor : -1.0;
  }

  // A bullet or projectile leaves an NPC we slowed: it flies at that NPC's
  // speed, as bullets do under V's Sandevistan in single player (there the
  // global factor slows every projectile entity; here the bullet, an
  // ItemObject and so a TimeDilatable like its shooter, gets the bubble's
  // factor of its own).
  // job thread safe: from a projectile's OnProjectileInitialize, its one write is a log line's flag (a scalar); the bullet's speed is its own entity's
  public func SlowBullet(bullet: ref<ItemObject>, shooter: wref<GameObject>) -> Void {
    if !IsDefined(bullet) || !IsDefined(shooter) {
      return;
    }
    // A guest: a proxy's shot at our V (Shots.reds) brings its own speed.
    if this.m_shots.SetUp(bullet, shooter) {
      return;
    }
    let factor = this.AppliedFactor(shooter.GetEntityID());
    if factor < 0.0 {
      return;
    }
    bullet.SetIndividualTimeDilation(n"tandemTime", factor, 30.0, n"None", n"None", true, false);
    if !this.m_bulletLogged && factor < 0.999 {
      this.m_bulletLogged = true;
      TandemNative.Log(s"time: a slowed NPC's bullet flies at \(factor) (\(NameToString(bullet.GetClassName())))");
    }
  }

  // ---- what the others see ----

  // A remote player in a Sandevistan: the implant's effect on their puppet.
  private func PuppetEffects(system: ref<TandemSystem>) -> Void {
    let changes = TandemNative.TimeChanges();
    if changes == this.m_seenChanges {
      return;
    }
    this.m_seenChanges = changes;
    let active: array<Uint32>;
    for other in TandemNative.TimePlayers() {
      let abilities = TandemNative.TimeAbilities(other);
      if (abilities & 1) != 0 {
        ArrayPush(active, other);
      }
      TandemNative.Log(s"time: player \(other) abilities \(abilities) (world speed \(TandemNative.TimeScale(other)))");
    }
    for other in active {
      if !ArrayContains(this.m_fxPlayers, other) {
        let puppet = system.PuppetOf(other);
        if IsDefined(puppet) {
          GameObjectEffectHelper.StartEffectEvent(puppet, this.m_fx, false);
        }
        TandemNative.Log(s"time: player \(other) in a sandevistan (effect \(NameToString(this.m_fx)) on its puppet: \(IsDefined(puppet)))");
      }
    }
    for other in this.m_fxPlayers {
      if !ArrayContains(active, other) {
        let puppet = system.PuppetOf(other);
        if IsDefined(puppet) {
          GameObjectEffectHelper.BreakEffectLoopEvent(puppet, this.m_fx);
        }
        TandemNative.Log(s"time: player \(other)'s sandevistan ended");
      }
    }
    this.m_fxPlayers = active;
  }

  // ---- the session ends, the world goes ----

  public func Shots() -> ref<TandemShots> {
    return this.m_shots;
  }

  // A session started: the lesser path's fallback is said again in it.
  public func SessionStarted() -> Void {
    this.m_selfEntitySaid = false;
  }

  public func End() -> Void {
    TandemNative.ClearTimeBubbles();
    this.m_shots.End();
    this.Free("the session ended");
    for applied in this.m_applied {
      this.Release(applied.id, n"None");
    }
    ArrayClear(this.m_applied);
    ArrayClear(this.m_fxPlayers);
    ArrayClear(this.m_bubbleOwners);
    ArrayClear(this.m_bubbleSizes);
    ArrayClear(this.m_taken);
    ArrayClear(this.m_menusDropped);
    this.m_shopLogged = false;
    if this.m_menuUntil > 0.0 {
      this.CloseMenu();
    }
    this.CountScan(false);
    if this.m_scans > 0 || this.m_slowedSeconds > 0.0 {
      TandemNative.Log(s"time: this session, our scanner's bubbles: \(this.m_scans) for \(this.m_scanSeconds) s; our V slowed by the others' bubbles for \(this.m_slowedSeconds) s, \(this.m_slowedScanSeconds) s of it by a scanner's alone");
    }
    this.m_cueNoticed = false;
    this.m_scans = 0;
    this.m_scanSeconds = 0.0;
    this.m_slowedSeconds = 0.0;
    this.m_slowedScanSeconds = 0.0;
    this.m_sentAbilities = 0;
    this.m_sentScale = 1.0;
  }

  // (test reset) the test dilation of "time test" or "time scan" off.
  public func ResetTest() -> Void {
    if this.m_testUntil > 0.0 {
      this.m_testUntil = 0.0;
      GameInstance.GetTimeSystem(this.m_game).UnsetTimeDilation(this.m_testReason, n"None");
      TandemNative.Log("time: test dilation off (test reset)");
    }
    if this.m_menuUntil > 0.0 {
      this.CloseMenu();
      TandemNative.Log("time: test menu off (test reset)");
    }
    // A test's tutorial popup still up: closed as the game closes one
    // (PopupsManager.OnUpdateVisibility).
    if this.m_testTutorial {
      this.m_testTutorial = false;
      let ui = GameInstance.GetBlackboardSystem(this.m_game).Get(GetAllBlackboardDefs().UIGameData);
      if IsDefined(ui) && ui.GetBool(GetAllBlackboardDefs().UIGameData.Popup_IsShown) {
        ui.SetBool(GetAllBlackboardDefs().UIGameData.Popup_IsShown, false);
        TandemNative.Log("time: test tutorial closed (test reset)");
      }
    }
    // The slowed-down notice may be shown again (a scenario reads it; the
    // session keeps the flag).
    this.m_cueNoticed = false;
  }

  public func Stop() -> Void {
    this.End();
    if this.m_testUntil > 0.0 {
      GameInstance.GetTimeSystem(this.m_game).UnsetTimeDilation(this.m_testReason, n"None");
      this.m_testUntil = 0.0;
    }
  }

  // ---- tests (tools/game.sh cmd time ...) ----

  // "time test SCALE SECONDS": a global dilation as Sandevistan's (no state
  // machine behind it); on the host it must be taken back, and the world
  // speed (sim time over real time) is logged a second in.
  // "time scan SCALE SECONDS": the same under the scanner's reason
  // ("focusMode"), as its state sets it: its bubble without opening it.
  // "time fx NAME": the effect played on puppets in a Sandevistan, now.
  // "time report": what this game does with time now.
  public func Command(command: String) -> Void {
    let times = GameInstance.GetTimeSystem(this.m_game);
    if StrBeginsWith(command, "time test") || StrBeginsWith(command, "time scan") || StrBeginsWith(command, "time other") {
      let scanner = StrBeginsWith(command, "time scan");
      // "time other": under a reason none of ours follows, as another mod's.
      let other = StrBeginsWith(command, "time other");
      let rest = StrAfterFirst(command, scanner ? "scan " : (other ? "other " : "test "));
      let scale = StringToFloat(StrBeforeFirst(rest + " ", " "), 0.25);
      let seconds = StringToFloat(StrAfterFirst(rest, " "), 3.0);
      if this.m_testUntil > 0.0 {
        times.UnsetTimeDilation(this.m_testReason, n"None");
      }
      this.m_testReason = scanner ? n"focusMode" : (other ? n"tandemTestOther" : n"sandevistan");
      this.m_testScale = scale;
      this.m_testUntil = this.RealNow() + seconds;
      this.m_measureFrom = this.RealNow();
      this.m_measureSim = this.SimNow();
      times.SetTimeDilation(this.m_testReason, scale, 999.0, n"None", n"None");
      TandemNative.Log(s"time: test dilation \(scale) for \(seconds) s (as \(NameToString(this.m_testReason)))");
    } else if Equals(command, "time speed") {
      // How fast our world runs now, under a real screen: logged a second on.
      this.m_measureFrom = this.RealNow();
      this.m_measureSim = this.SimNow();
      TandemNative.Log(s"time: our world's speed measured (\(this.Active(times)))");
    } else if StrBeginsWith(command, "time screen ") {
      this.RealScreen(StrAfterFirst(command, "screen "));
    } else if StrBeginsWith(command, "time menu ") {
      let rest = StrAfterFirst(command, "menu ");
      this.OpenMenu(StrBeforeFirst(rest + " ", " "), StringToFloat(StrAfterFirst(rest, " "), 3.0));
    } else if StrBeginsWith(command, "time tutorial ") {
      this.RaiseTutorial(StrAfterFirst(command, "tutorial "));
    } else if StrBeginsWith(command, "time fx ") {
      let system = this.TandemSys();
      for other in this.m_fxPlayers {
        let old = IsDefined(system) ? system.PuppetOf(other) : null;
        if IsDefined(old) {
          GameObjectEffectHelper.BreakEffectLoopEvent(old, this.m_fx);
        }
      }
      this.m_fx = StringToName(StrAfterFirst(command, "fx "));
      if IsDefined(system) {
        for other in system.PuppetPlayers() {
          let puppet = system.PuppetOf(other);
          if IsDefined(puppet) {
            GameObjectEffectHelper.StartEffectEvent(puppet, this.m_fx, false);
          }
        }
      }
      TandemNative.Log(s"time: puppet effect \(NameToString(this.m_fx)) played on every puppet");
    } else if Equals(command, "time report") {
      TandemNative.Log(s"time: what the game's fire-rate formula reads (CalcCycleTimeDeltaFactor): sandevistan active \(times.IsTimeDilationActive(n"sandevistan")), factor \(times.GetActiveTimeDilation()); sandevistan charge \(GameInstance.GetStatPoolsSystem(this.m_game).GetStatPoolValue(Cast<StatsObjectID>(GetPlayer(this.m_game).GetEntityID()), gamedataStatPoolType.SandevistanCharge, true))%");
      TandemNative.Log(s"time: world speed here \(times.GetActiveTimeDilation()) (a dilation active: \(times.IsTimeDilationActive())), our abilities \(this.m_sentAbilities) (\(this.m_sentScale)), \(ArraySize(this.m_applied)) entities set, taken back \(ArraySize(this.m_taken)), neutral \(this.m_neutral), host full \(TandemNative.IsTimeHostFull())");
      let body = GetPlayer(this.m_game);
      if IsDefined(body) {
        TandemNative.Log(s"time: our V reads \(body.GetTimeDilationValue()) (slowed by a bubble, our world \(this.m_worldSet) to \(this.m_worldFactor), our V alone \(this.m_selfSet) to \(this.m_selfFactor), as an entity \(this.m_selfEntity); scanner \(times.IsTimeDilationActive(n"focusMode")), sandevistan \(times.IsTimeDilationActive(n"sandevistan")))");
      }
      TandemNative.Log(s"time: our scanner's bubbles: \(this.m_scans) for \(this.m_scanSeconds) s; our V slowed by the others' bubbles for \(this.m_slowedSeconds) s, \(this.m_slowedScanSeconds) s of it by a scanner's alone (this session)");
      for applied in this.m_applied {
        let body = GameInstance.FindEntityByID(this.m_game, applied.id) as gamePuppet;
        if IsDefined(body) {
          TandemNative.Log(s"time: \(EntityID.ToDebugStringDecimal(applied.id)) at \(applied.factor) (reads \(body.GetTimeDilationValue()))");
        }
      }
    } else {
      TandemNative.Log(s"unknown command: \(command)");
    }
  }

  private func EndTest(times: ref<TimeSystem>, now: Float) -> Void {
    if this.m_testUntil > 0.0 && now >= this.m_testUntil {
      this.m_testUntil = 0.0;
      times.UnsetTimeDilation(this.m_testReason, n"None");
      TandemNative.Log("time: test dilation over");
    }
  }

  // "time screen map|shard|close": the game's own screen, opened as it opens
  // it: the hub at the world map (gameuiInGameMenuGameController
  // OpenShortcutMenu), the text of the first shard our V holds (ReadAction);
  // closed by its own close. "phone open|close" is the phone's.
  private func RealScreen(name: String) -> Void {
    let ui = GameInstance.GetUISystem(this.m_game);
    if Equals(name, "map") {
      let hub = new StartHubMenuEvent();
      hub.SetStartMenu(n"world_map");
      ui.QueueEvent(hub);
      TandemNative.Log("time: the world map's screen asked for");
    } else if Equals(name, "shard") {
      let shard = this.FirstShard();
      if !IsDefined(shard) {
        TandemNative.Log("time: no shard in our V's journal to read");
        return;
      }
      let read = new NotifyShardRead();
      read.title = shard.GetTitle();
      read.text = shard.GetDescription();
      read.m_imageId = shard.GetIconID();
      read.entry = shard;
      ui.QueueEvent(read);
      TandemNative.Log("time: a shard's text asked for");
    } else if Equals(name, "close") {
      ui.QueueEvent(new ForceCloseHubMenuEvent());
      ui.QueueEvent(new TandemCloseShard());
      TandemNative.Log("time: the screen's close asked for");
    } else {
      TandemNative.Log(s"time: no test screen \(name) (map, shard, close)");
    }
  }

  private func FirstShard() -> ref<JournalOnscreen> {
    let context: JournalRequestContext;
    let groups: array<ref<JournalOnscreensStructuredGroup>>;
    context.stateFilter.active = true;
    GameInstance.GetJournalManager(this.m_game).GetOnscreens(context, groups, n"others");
    for group in groups {
      let shards = group.GetEntries();
      if ArraySize(shards) > 0 {
        return shards[0];
      }
    }
    return null;
  }

  // "time menu NAME SECONDS": a menu's slow motion set as the game sets it
  // when that menu opens, without opening it: wheel (the radialMenu
  // profile, as QuickSlotsManager), hub (hubMenu, as MenuHubGameController),
  // map (WorldMap 0, as WorldMapMenuGameController), stash (VendorStash 0 on
  // the world and our V, as a shop's screen), tutorial (UI_TutorialPopup 0)
  // or breach (minigame 1e-5); popup: a tutorial popup that stops the game
  // up as the game's blackboard says it (UIGameData.Popup_IsShown, its
  // settings' pauseGame), without its stop (TandemSystem.PopupPauses). The
  // world speed is logged a second in.
  private func OpenMenu(name: String, seconds: Float) -> Void {
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    if this.m_menuUntil > 0.0 {
      this.CloseMenu();
    }
    let times = GameInstance.GetTimeSystem(this.m_game);
    let started = true;
    if Equals(name, "wheel") {
      started = TimeDilationHelper.SetTimeDilationWithProfile(player, "radialMenu", true, true);
    } else if Equals(name, "hub") {
      started = TimeDilationHelper.SetTimeDilationWithProfile(player, "hubMenu", true, true);
    } else if Equals(name, "map") {
      times.SetTimeDilation(n"WorldMap", 0.0);
    } else if Equals(name, "stash") {
      times.SetTimeDilation(n"VendorStash", 0.0);
      times.SetTimeDilationOnLocalPlayerZero(n"VendorStash", 0.0);
    } else if Equals(name, "tutorial") {
      times.SetTimeDilation(n"UI_TutorialPopup", 0.0);
    } else if Equals(name, "breach") {
      times.SetTimeDilation(n"minigame", 0.00001);
    } else if Equals(name, "popup") {
      let ui = GameInstance.GetBlackboardSystem(this.m_game).Get(GetAllBlackboardDefs().UIGameData);
      if !IsDefined(ui) {
        return;
      }
      this.m_popupWas = ui.GetVariant(GetAllBlackboardDefs().UIGameData.Popup_Settings);
      let settings = FromVariant<PopupSettings>(this.m_popupWas);
      settings.pauseGame = true;
      ui.SetVariant(GetAllBlackboardDefs().UIGameData.Popup_Settings, ToVariant(settings));
      ui.SetBool(GetAllBlackboardDefs().UIGameData.Popup_IsShown, true);
    } else {
      TandemNative.Log(s"time: no test menu \(name) (wheel, hub, map, stash, tutorial, breach, popup)");
      return;
    }
    this.m_menuName = name;
    this.m_menuUntil = this.RealNow() + seconds;
    this.m_measureFrom = this.RealNow();
    this.m_measureSim = this.SimNow();
    TandemNative.Log(s"time: test menu \(name) for \(seconds) s (its slow motion \(started ? "set" : "refused"))");
  }

  // "time tutorial PATH": a real tutorial popup that stops the game, up until
  // the player's own key closes it (close_tutorial: C, Escape). It does what
  // the quest node of one does: PATH's onscreen as UIGameData.Popup_Data,
  // with its settings. The game's PopupsManager then shows its own popup
  // (ShowTutorial), and that popup's controller sets the stop
  // (UI_TutorialPopup). Not through a quest's fact: the vehicle popup's node
  // waits behind one no link of its quest phase reaches (research story.md
  // §13.389; round 2, 2026-12-24: the fact set, no popup), and the others
  // show once in a save. There is no video: PopupData keeps its video path
  // out of reach. `test query popup` says whether it is drawn. The world
  // speed is logged a second in. A test game only (`test = on`).
  private func RaiseTutorial(path: String) -> Void {
    if NotEquals(TandemNative.Setting("test"), "on") {
      TandemNative.Log("time: test tutorial refused: not a test game (test = on)");
      return;
    }
    this.m_measureFrom = this.RealNow();
    this.m_measureSim = this.SimNow();
    let entry = GameInstance.GetJournalManager(this.m_game).GetEntryByString(path, "gameJournalOnscreen") as JournalOnscreen;
    let ui = GameInstance.GetBlackboardSystem(this.m_game).Get(GetAllBlackboardDefs().UIGameData);
    if !IsDefined(entry) || !IsDefined(ui) {
      TandemNative.Log(s"time: test tutorial: no onscreen \(path)");
      return;
    }
    let settings = FromVariant<PopupSettings>(ui.GetVariant(GetAllBlackboardDefs().UIGameData.Popup_Settings));
    settings.closeAtInput = true;
    settings.pauseGame = true;
    settings.fullscreen = true;
    settings.position = PopupPosition.LowerLeft;
    settings.hideInMenu = true;
    let data = FromVariant<PopupData>(ui.GetVariant(GetAllBlackboardDefs().UIGameData.Popup_Data));
    data.title = entry.GetTitle();
    data.message = entry.GetDescription();
    data.iconID = entry.GetIconID();
    data.isModal = true;
    data.videoType = VideoType.Unknown;
    ui.SetVariant(GetAllBlackboardDefs().UIGameData.Popup_Settings, ToVariant(settings));
    ui.SetVariant(GetAllBlackboardDefs().UIGameData.Popup_Data, ToVariant(data));
    ui.SetBool(GetAllBlackboardDefs().UIGameData.Popup_IsShown, true);
    this.m_testTutorial = true;
    TandemNative.Log("time: test tutorial asked for as its quest node does");
  }

  private func EndMenu(now: Float) -> Void {
    if this.m_menuUntil > 0.0 && now >= this.m_menuUntil {
      this.CloseMenu();
      TandemNative.Log("time: test menu over");
    }
  }

  // As the menu's own close does.
  private func CloseMenu() -> Void {
    this.m_menuUntil = 0.0;
    let player = GetPlayer(this.m_game);
    let times = GameInstance.GetTimeSystem(this.m_game);
    if Equals(this.m_menuName, "wheel") && IsDefined(player) {
      TimeDilationHelper.SetTimeDilationWithProfile(player, "radialMenu", false, false);
    } else if Equals(this.m_menuName, "hub") && IsDefined(player) {
      TimeDilationHelper.SetTimeDilationWithProfile(player, "hubMenu", false, false);
    } else if Equals(this.m_menuName, "map") {
      times.UnsetTimeDilation(n"WorldMap");
    } else if Equals(this.m_menuName, "stash") {
      times.UnsetTimeDilation(n"VendorStash");
      times.UnsetTimeDilationOnLocalPlayerZero(n"VendorStash");
    } else if Equals(this.m_menuName, "tutorial") {
      times.UnsetTimeDilation(n"UI_TutorialPopup");
    } else if Equals(this.m_menuName, "breach") {
      times.UnsetTimeDilation(n"minigame");
    } else if Equals(this.m_menuName, "popup") {
      let ui = GameInstance.GetBlackboardSystem(this.m_game).Get(GetAllBlackboardDefs().UIGameData);
      if IsDefined(ui) {
        ui.SetBool(GetAllBlackboardDefs().UIGameData.Popup_IsShown, false);
        ui.SetVariant(GetAllBlackboardDefs().UIGameData.Popup_Settings, this.m_popupWas);
      }
    }
    this.m_menuName = "";
  }

  // Which slow motions are on, by the reasons scripts know, the world's
  // factor beside them: one with no name here is the engine's own.
  private func Active(times: ref<TimeSystem>) -> String {
    let names = "";
    let known = TandemTime.MenuReasons();
    for reason in [n"focusMode", n"sandevistan", n"kereznikov", n"timeDilation", n"tandemBubble", n"TimeSkip", n"NetworkBreach"] {
      ArrayPush(known, reason);
    }
    for reason in known {
      if times.IsTimeDilationActive(reason) {
        names += s" \(NameToString(reason)) \(times.GetActiveTimeDilation(reason, true))";
      }
    }
    let any = times.IsTimeDilationActive();
    return any ? s"slowed to \(times.GetActiveTimeDilation()):\(StrLen(names) > 0 ? names : " no reason scripts know")" : "no slow motion on";
  }

  // A second into a test: how fast the world ran (sim time over real time).
  private func Measure(now: Float) -> Void {
    if this.m_measureFrom > 0.0 && now - this.m_measureFrom >= 1.0 {
      // steps: a test's log line over a second (a float clock's 1/32 s: 3 %)
      let speed = (this.SimNow() - this.m_measureSim) / (now - this.m_measureFrom);
      this.m_measureFrom = 0.0;
      TandemNative.Log(s"time: world speed \(speed) over the test's first second");
    }
  }
}

// Implants and perks that slow time through an effector (Reflex Tuner,
// Synaptic Accelerator, second chance...): their reasons are TweakDB data,
// learned here as the game sets them. The effector itself is untouched.
@wrapMethod(SetTimeDilationEffector)
protected func ActionOn(owner: ref<GameObject>) -> Void {
  wrappedMethod(owner);
  if IsDefined(owner) && owner.IsPlayer() && this.m_duration != 0.0 && this.m_dilation < 1.0 {
    let time = TandemTime.Of(owner.GetGame());
    if IsDefined(time) {
      time.EffectorOn(this.m_reason, this.m_dilation);
    }
  }
}

// An enemy's answer to a Sandevistan (AISubActionApplyTimeDilation with the
// reason sandevistanVersusSandevistan): seen here, not changed.
// job thread safe: it writes one element of TandemTime's fixed counter slots, never resized (m_counters)
@wrapMethod(AISubActionApplyTimeDilation_Record_Implementation)
public final static func Activate(context: ScriptExecutionContext, record: wref<AISubActionApplyTimeDilation_Record>) -> Void {
  wrappedMethod(context, record);
  if Equals(record.Reason(), n"sandevistanVersusSandevistan") {
    let npc = ScriptExecutionContext.GetOwner(context);
    let time = IsDefined(npc) ? TandemTime.Of(npc.GetGame()) : null;
    if IsDefined(time) {
      time.Counter(npc, true);
    }
  }
}

// job thread safe: it empties one element of TandemTime's fixed counter slots, never resized (m_counters)
@wrapMethod(AISubActionApplyTimeDilation_Record_Implementation)
public final static func Deactivate(context: ScriptExecutionContext, record: wref<AISubActionApplyTimeDilation_Record>, const duration: Float, interrupted: Bool) -> Void {
  wrappedMethod(context, record, duration, interrupted);
  if Equals(record.Reason(), n"sandevistanVersusSandevistan") {
    let npc = ScriptExecutionContext.GetOwner(context);
    let time = IsDefined(npc) ? TandemTime.Of(npc.GetGame()) : null;
    if IsDefined(time) {
      time.Counter(npc, false);
    }
  }
}

// Under V's Sandevistan the game turns NPC shots into projectiles a V can
// see and dodge, when a dilation is active on that game
// (final.reds:173366-173373). An NPC slowed by a guest's bubble shoots on
// the host, where none is: the same choice is made for it, from the same
// records.
@wrapMethod(AIWeapon)
public final static func SetAttackBasedOnTimeDilation(owner: wref<GameObject>, weapon: wref<WeaponObject>, opt overrideRangedAttack: TweakDBID) -> Void {
  wrappedMethod(owner, weapon, overrideRangedAttack);
  if !IsDefined(owner) || !IsDefined(weapon) || !owner.IsNPC() {
    return;
  }
  let game = owner.GetGame();
  let time = TandemTime.Of(game);
  if !IsDefined(time) || GameInstance.GetTimeSystem(game).IsTimeDilationActive() {
    return;
  }
  let factor = time.AppliedFactor(owner.GetEntityID());
  // A guest: the speed of a shot its proxy fires at our V (Shots.reds).
  if factor < 0.0 && IsDefined(time.Shots()) {
    factor = time.Shots().FiredFactor(owner.GetEntityID());
  }
  if factor < 0.0 || factor >= 0.999 || StatusEffectSystem.ObjectHasStatusEffect(owner, t"BaseStatusEffect.SuicideWithWeapon") {
    return;
  }
  let attack: wref<RangedAttack_Record>;
  if TDBID.IsValid(overrideRangedAttack) {
    attack = TweakDBInterface.GetRangedAttackRecord(overrideRangedAttack);
  } else if IsDefined(weapon.GetCurrentRangedAttack()) {
    attack = weapon.GetCurrentRangedAttack().DefaultFire();
  }
  if IsDefined(attack) && IsDefined(attack.NPCTimeDilated()) {
    weapon.SetAttack(attack.NPCTimeDilated().GetID());
  }
}

@wrapMethod(BaseBullet)
protected cb func OnProjectileInitialize(eventData: ref<gameprojectileSetUpEvent>) -> Bool {
  let result = wrappedMethod(eventData);
  let time = TandemTime.Of(this.GetGame());
  if IsDefined(time) {
    time.SlowBullet(this, eventData.owner);
  }
  return result;
}

@wrapMethod(BaseProjectile)
protected cb func OnProjectileInitialize(eventData: ref<gameprojectileSetUpEvent>) -> Bool {
  let result = wrappedMethod(eventData);
  let time = TandemTime.Of(this.GetGame());
  if IsDefined(time) {
    time.SlowBullet(this, eventData.owner);
  }
  return result;
}

// The menus' and popups' slow motion through a profile (every vanilla
// caller is one: the weapon and vehicle wheels, the phone and its message
// popup, the hub menu, the radio, list popups, docs/research/coop-time.md
// §2.8-2.9): refused, host or guest, while another player is in the session,
// exactly as vanilla's own multiplayer branch refuses it (IsMultiplayer(),
// false in tandem's sessions), the close too: in multiplayer the close does
// nothing either, and ours would restore our V's exemption from the global
// factor (RestorePreviousIgnoreTimeDilationOnLocalPlayerZero) to what an
// enable we refused never saved: our V slowed by its own Sandevistan after
// the weapon wheel. Alone: unchanged.
// job thread safe: it reads natives (WheelsKeepWorld) and logs; it changes no
// script state.
@wrapMethod(TimeDilationHelper)
public final static func SetTimeDilationWithProfile(requester: wref<GameObject>, const profileName: script_ref<String>, enable: Bool, allowMultipleTimeDilationSimultaneously: Bool) -> Bool {
  if TandemTime.WheelsKeepWorld() {
    if enable {
      TandemNative.Log(s"time: the \(Deref(profileName)) menu would slow the shared world: refused, no menu slows it");
    }
    return false;
  }
  return wrappedMethod(requester, profileName, enable, allowMultipleTimeDilationSimultaneously);
}

// (test) "time screen close": a shard's popup closes itself, as its own key
// does.
public class TandemCloseShard extends Event {}

// job thread safe: it writes nothing of ours; the popup's own close.
@addMethod(ShardNotificationController)
protected cb func OnTandemCloseShard(evt: ref<TandemCloseShard>) -> Bool {
  this.Close();
  return false;
}

// A shard's popup pauses the game (the system requests handler's PauseGame).
// While another player is in the session that pause is lifted for as long as
// the popup is up (Pause.reds LiftShard: every frame, the world paused too);
// only the pause menu stops everyone.
// job thread safe: it writes two flags of TandemPause, which its frame reads.
@wrapMethod(ShardNotificationController)
private final func PauseGameState(enable: Bool) {
  TandemPause.ShardUp(enable);
  wrappedMethod(enable);
}

// Our game's own abilities in another V's bubble: the state machine starts a
// Sandevistan, a Kerenzikov or the scanner's slow time only while no
// dilation is on (SandevistanDecisions, KerenzikovDecisions,
// TimeDilationFocusModeEvents.OnUpdate, final.reds (2.51):525797, 527603,
// 530303: the question without a reason), and a finisher's and a melee
// attack's short "deflect" (553270, 554085). Ours is not one of the game's:
// that question answers as without it, the ability starts, and our world is
// let go at the next look (Bubbles: never both). What asks the time system
// itself still hears yes (time.md, "The others").
// job thread safe: it reads our fields.
@wrapMethod(DefaultTransition)
protected final const func IsTimeDilationActive(const stateContext: ref<StateContext>, const scriptInterface: ref<StateGameScriptInterface>, timeDilationReason: CName) -> Bool {
  if !IsNameValid(timeDilationReason) {
    let time = TandemTime.Of(scriptInterface.GetGame());
    if IsDefined(time) && time.SlowsWorld() {
      return false;
    }
  }
  return wrappedMethod(stateContext, scriptInterface, timeDilationReason);
}

// The scanner slows nobody in a session (the user, 2027-01-02: "too annoying"):
// its state never begins, so there is no slow world, no slow V and no bubble for
// the others. Alone, as the game has it.
// job thread safe: it only reads
@wrapMethod(TimeDilationFocusModeDecisions)
protected final const func EnterCondition(const stateContext: ref<StateContext>, const scriptInterface: ref<StateGameScriptInterface>) -> Bool {
  return TandemNative.You() == 0u && wrappedMethod(stateContext, scriptInterface);
}
