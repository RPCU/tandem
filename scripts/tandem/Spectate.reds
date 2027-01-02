// Spectating the host's scripted moments, the last resort (docs/architecture/
// story.md, "Spectating"; the rule: core/story.hpp MomentReasons,
// HostMoment, Spectator). The quest runs on the host's game alone. A guest
// that shares the host's moment (a scene, quest restrictions, a quest ride,
// a scripted body mode) plays it from its own V: scene replay shows the
// actors, the restrictions hold it, the ride along seats it. It watches
// through the host's camera only while it cannot take part from its own
// body: (a) a cutscene (tier 5), (b) the host's V in another world, (c) the
// host's V taken beyond its reach (a ride of the moment that left without
// it, a quest teleport), (d) only the host's view shows it (the quest's
// camera animation, a moment the moment list marks watch), (e) the host's V
// among quest interiors our game cannot load. Every switch, in and out,
// happens behind a short black (Curtain.reds), the carry of our V too; at
// most one notice says why, only where the picture would confuse.
//   - the host reads its own V four times a second, from the game's data
//     (no list of quests; the moment list, exceptions.txt and tandem.ini,
//     marks a moment found broken), says the moment as kStoryMoment in its
//     StoryState (Story.reds SendFlags), kStoryWatch with it for (a), (b),
//     (d), and sends its camera's view every frame while the moment lasts
//     (SceneCamera, paced by the endpoint);
//   - a guest that stood in the moment (grouped, in this world, within
//     40 m) watches while a reason holds, on a camera of its own, following
//     the host's V wherever the moment takes it; its own V is parked:
//     invisible to the NPCs (the visible object component, as vanilla's
//     grace period after a spawn), held still and safe (the spectating
//     holds, Story.reds UpdateHolds: no movement, no combat, no camera,
//     invulnerable), its body out of the picture, hidden from the others
//     (kStorySpectating), and carried along with the host's V (Follow), so
//     the world streams, the NPC links and the sound come with the picture.
//     "Stop watching" (TandemLeaveKey) leaves; the reason's end (even with the
//     moment going on), the host vanishing or the session ending release
//     it, the V where it was carried to.
// Names checked against the 2.50 scripts (final.reds lines in the comments).

public class TandemSpectateFrame extends DelayCallback {
  public let spectate: wref<TandemSpectate>;
  public let chain: Int32;

  public func Call() -> Void {
    if IsDefined(this.spectate) {
      this.spectate.Frame(this.chain);
    }
  }
}

public class TandemSpectate {
  private let m_game: GameInstance;
  private let m_story: wref<TandemStorySystem>;
  private let m_frameOn: Bool;
  // "Stop watching": its key pressed since the hint came up (a release
  // alone is not a press of it).
  private let m_leaveArmed: Bool;
  private let m_leaveHeld: Bool;
  private let m_leaveSince: Float;
  // The chain of frames running (each frame schedules the next), and when
  // its last frame came (real time): one dropped is started anew
  // (StartFrames), as the curtain's (Curtain.reds Run).
  private let m_frameChain: Int32;
  private let m_frameLast: Float;
  // Host: when we last looked at our V, the moment as last decided and its
  // reasons (story::kMoment*).
  private let m_lastScan: Float;
  private let m_moment: Bool;
  private let m_reasons: Int32;
  // Guest: when we last checked, whether we watch and why (Spectator::Why),
  // the camera body we asked
  // for, whether the picture is its, what we did to our V and the host's
  // puppet, whether the player asked to leave (OnAction, acted on the frame).
  private let m_lastCheck: Float;
  private let m_watching: Bool;
  private let m_why: Int32;
  private let m_camera: EntityID;
  private let m_cameraAsked: Bool;
  private let m_cameraLive: Bool;
  private let m_cameraLogged: Bool;
  private let m_madeInvisible: Bool;
  // Host: our V's scene tier, as last looked at (Quiet).
  private let m_tier: Int32;
  // What we took out of the picture with our V (its weapon, its clothes): given
  // back though it left its slot meanwhile; the weapons in hand looked at until.
  private let m_hid: array<wref<GameObject>>;
  private let m_handsUntil: Float;
  private let m_bodyHidden: Bool;
  // When our V is shown a second time (ShowOwnAgain; 0: not).
  private let m_ownBackAt: Float;
  private let m_headHidden: Bool;
  private let m_hostHidden: Bool;
  // Guest: our V carried with the host's (Follow): the copy of the host's
  // vehicle it rides, how (core story::CarryWay: 0 its trunk body slot, 1
  // placed at the seat slot m_carrySlot, 2 placed in its cabin), the
  // mount's check and whether it failed, the last teleport on foot.
  private let m_carryCar: EntityID;
  private let m_carried: Bool;
  private let m_carryWay: Int32;
  private let m_carrySlot: CName;
  private let m_carryMounted: Bool;
  private let m_carryCheckAt: Float;
  private let m_carryFailed: Bool;
  private let m_followedAt: Float;
  private let m_followed: Bool;
  private let m_listening: Bool;
  private let m_leaveAsked: Bool;
  // Guest: in a conversation of the host's we share (tier 2 to 4), the hint
  // "Watch through their eyes" is up (the posture's one offer is ours); the
  // player pressed it (OnAction, acted on the next check: the posture keeps
  // the choice, reason g, until it presses again or the moment ends).
  private let m_offered: Bool;
  // A reason to watch holds (m_why) and we do not: the player is asked, never
  // taken out of its V (the user, 2026-12-31: thrown into the host's eyes in
  // the middle of a quest, and back again elsewhere). The core's rule says
  // "watching" meanwhile; ours says who looks (Watching).
  private let m_asking: Bool;
  // "Stop watching" in this moment of the host's: asked, not taken, until it ends.
  private let m_left: Bool;
  // Its eyes taken for the player (TakeTalk), and since when the talk that held
  // the host lets it walk (0: it holds it).
  private let m_took: Bool;
  private let m_walksAt: Float;
  // We watch from where we are, no moment of ours (not in the host's company):
  // our V stands there, seen, and can be hurt, as at a camera it took over.
  private let m_alive: Bool;
  // When a reason we watched for ended by itself (0: none).
  private let m_watchedTo: Float;
  // The phone's own hold began on this press of the offer's key.
  private let m_offerHeld: Bool;
  private let m_chooseAsked: Bool;
  // Guest: our own eyes come back once the curtain is black (FinishNow);
  // whether the moment ended (not left); the notice said for this moment;
  // cmd story spectate missing on (as if we could not load the host's
  // prefabs).
  private let m_finishing: Bool;
  private let m_finishEnded: Bool;
  private let m_told: Bool;
  private let m_testMissing: Bool;
  // Guest: the ping key on the host's picture (WatchPing.reds).
  private let m_ping: ref<TandemWatchPing>;
  // Guest: our own look through the host's eyes, and the frame that says whose
  // they are (Gaze.reds).
  private let m_gaze: ref<TandemGaze>;
  // Everyone: the other guests that watch now (their puppets hidden here).
  private let m_spectators: array<Uint32>;

  public func Start(game: GameInstance, story: ref<TandemStorySystem>) -> Void {
    this.m_game = game;
    this.m_story = story;
    this.m_ping = TandemWatchPing.New(game);
    this.m_gaze = TandemGaze.New(game);
    TandemGazeFrame.Sweep();
    // A choice of another session's moment is over with it (the plugin keeps it: a
    // guest that rejoined was in the host's eyes again at once, 2026-12-31).
    TandemStory.SpectateLift();
  }

  // ---- which effects ----

  // Quest restrictions on how the V moves (no sprint, no jump, forced walk,
  // no vehicle...): a moment. Weapons kept away alone is a place's rule (a
  // club, a safe area), not a moment: Restrictions.reds shares it as is.
  // The phone kept away alone is none either (TandemRestrictions.PhoneOnly).
  // The host's seat in its quest's ride is one too (IsRide: not shared).
  public static func Restricts(record: wref<StatusEffect_Record>) -> Bool {
    if TandemRestrictions.IsRide(record) {
      return true;
    }
    return TandemRestrictions.IsShared(record) && !TandemRestrictions.KeepsWeaponsAway(record.GetID()) && !TandemRestrictions.PhoneOnly(record);
  }

  // A scripted body or camera mode the story holds the V in (no movement,
  // no camera control, forced crouch; a camera animation is IsCamera's),
  // not one of its
  // own activities (a body carried, a call, a braindance, focus, a locker,
  // a contest, driving in combat): those are not the story's moments.
  public static func IsMode(record: wref<StatusEffect_Record>) -> Bool {
    if !TandemRestrictions.IsRestriction(record) || TandemRestrictions.IsShared(record) {
      return false;
    }
    // A hold on the body or camera, none of its activities (records::KindsOf).
    let kinds = TandemRestrictions.Kinds(record);
    return (kinds & 2) == 0 && !record.GameplayTagsContains(n"CameraAnimation") && (kinds & 1) != 0;
  }

  // The quest's camera animation holds the V's view (the CameraAnimation
  // tag): a picture the guest's own camera cannot give, only the host's.
  public static func IsCamera(record: wref<StatusEffect_Record>) -> Bool {
    return TandemRestrictions.IsRestriction(record) && !TandemRestrictions.IsShared(record)
      && record.GameplayTagsContains(n"CameraAnimation");
  }

  // ---- host ----

  // Four times a second (Story.reds HostTick): is our V in a scripted
  // moment now?
  public func HostTick(now: Float, tier: Int32, isPrivate: Bool) -> Void {
    if now - this.m_lastScan < 0.25 {
      return;
    }
    this.m_lastScan = now;
    this.m_tier = tier;
    this.SayWatched();
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    let restricted = false;
    let mode = false;
    let camera = false;
    let effects: array<ref<StatusEffect>>;
    GameInstance.GetStatusEffectSystem(this.m_game).GetAppliedEffects(player.GetEntityID(), effects);
    for effect in effects {
      let record = effect.GetRecord();
      if TandemSpectate.Restricts(record) {
        restricted = true;
      } else if TandemSpectate.IsCamera(record) {
        camera = true;
      } else if TandemSpectate.IsMode(record) && !TandemRemoteView.IsOwnRestriction(this.m_game, record) {
        // (A camera's or a turret's takeover holds the camera with its own
        // NoCameraControl: our V's remote view, not the story's body mode,
        // unless the quest holds the takeover: remote-views.md.)
        mode = true;
      }
    }
    // Put in a vehicle by its scene or quest (Transit.reds: kind 3, a ride
    // our game moves while a scene runs it), not one we drive or called.
    let system = TandemSystem.Of(this.m_game);
    let transit = IsDefined(system) ? system.Transit() : null;
    let mounted = IsDefined(transit) && transit.OurKind() == 3;
    // Cyberspace, a braindance, playing as Johnny (Elsewhere.reds).
    let away = TandemElsewhere.Inside(this.m_game);
    // The moment list (core moments.hpp): what our scene, the quest phases
    // that run and our tracked entry are marked; SpectateReasons reads it.
    TandemStory.MomentListed(this.TrackedPath());
    let reasons = TandemStory.SpectateReasons(tier, isPrivate, restricted, mounted, mode, camera, away);
    let on = TandemStory.SpectateMoment(tier, isPrivate, restricted, mounted, mode, camera, away);
    if NotEquals(on, this.m_moment) || (on && reasons != 0 && reasons != this.m_reasons) {
      if on {
        let watch = TandemStory.SpectateHostWatch();
        TandemNative.Log(s"spectate: our V is in a scripted moment (reasons \(reasons): 1 scene, 2 restrictions, 4 quest ride, 8 scripted mode, 16 another world, 32 test, 64 cutscene, 128 quest camera, 256 marked watch): \(watch ? "only our view shows it, the guests in it watch" : "the guests in it play it from their own V")");
      } else {
        TandemNative.Log("spectate: our moment is over");
      }
    }
    if reasons != 0 {
      this.m_reasons = reasons;
    }
    this.m_moment = on;
    this.StartFrames();
  }

  public func HostMoment() -> Bool {
    return this.m_moment;
  }

  // Our tracked journal entry's path, its ids from the top down
  // ("main_quest/q101_resurrection/..."), for the moment list's quest keys.
  private func TrackedPath() -> String {
    let journal = this.m_story.JournalOf();
    if !IsDefined(journal) {
      return "";
    }
    let entry = journal.GetTrackedEntry();
    let path = "";
    let depth = 0;
    while IsDefined(entry) && depth < 8 {
      let id = entry.GetId();
      path = StrLen(path) > 0 ? id + "/" + path : id;
      entry = journal.GetParentEntry(entry);
      depth += 1;
    }
    return path;
  }

  // The session is over (host): no moment, nobody watched.
  public func HostEnd() -> Void {
    this.m_moment = false;
    this.m_reasons = 0;
    TandemStory.SpectateTest(false);
    this.ShowSpectators();
    // (Our role may be another by now: who watched is off our HUD all the same.)
    let company = this.m_story.Company();
    if IsDefined(company) {
      company.Card().Clear();
    }
  }

  // ---- guest ----

  // Four times a second (Story.reds GuestTick): watch the host's moment, or
  // stop.
  public func GuestTick(now: Float) -> Void {
    this.ShowOwnAgain(now);
    if now - this.m_lastCheck < 0.25 {
      return;
    }
    this.m_lastCheck = now;
    // Our frames, running whenever they are wanted (a chain dropped is
    // started anew here), and the curtain's.
    this.StartFrames();
    let curtain = IsDefined(this.m_story) ? this.m_story.Curtain() : null;
    if IsDefined(curtain) {
      curtain.Keep();
    }
    let player = GetPlayer(this.m_game);
    let story = this.m_story;
    if !IsDefined(player) || !IsDefined(story) {
      return;
    }
    let host = story.HostPlayer();
    let flags = story.StoryFlagsOf(host);
    let at = TandemNative.RemotePosition(host);
    let here = player.GetWorldPosition();
    let system = TandemSystem.Of(this.m_game);
    let hostCar = IsDefined(system) ? system.CarOf(host) : EntityID.FromHash(0ul);
    // (Not a car it drives remotely: its V is on foot, RemoteView.reds.)
    let hostRiding = EntityID.IsDefined(hostCar) && TandemRemoteView.Seated(host);
    // Restrictions alone (no scene, no ride its scene or quest drives:
    // Transit kind 3): where its V goes is its own free roam, never (c).
    let hostFree = story.TierOf(host) < 2 && TandemNative.RemoteTransitKind(host) != 3;
    // Seated in the host's copy or in a car of our own: we play. Our
    // spectating's own carry is not a ride.
    let inVehicle = !this.m_carried && VehicleComponent.IsMountedToVehicle(this.m_game, player);
    // The host among quest interiors our game cannot load (StoryWorld.reds).
    let world = story.World();
    let cannotLoad = this.m_testMissing || (IsDefined(world) && world.CannotLoad());
    // The host's V in a pose only its first-person body has (Poses.reds).
    let poses = IsDefined(system) ? system.Poses() : null;
    let hostPose = IsDefined(poses) && poses.HostFirstPerson();
    // The player's own choice (g): offered in a conversation we share, kept
    // by the posture until it presses again or the moment ends.
    let moment = (flags & 16) != 0 && (flags & 8) == 0;
    if this.m_chooseAsked && !this.m_asking {
      this.m_chooseAsked = false;
      if this.m_offered && moment {
        TandemStory.PostureTaken(3);
        TandemNative.Log("spectate: the player chooses to watch through the host's eyes");
      }
    }
    let tier = story.TierOf(host);
    let scenes = story.Scenes();
    // The posture (core story::Posture): free, in the host's moment or
    // watching it, the holds and the one offer on Choice1, from what the
    // three scripts know. Asked here, once a check; Story.reds (the holds,
    // the join), Restrictions.reds (the moment) and Scenes.reds (the place to
    // watch from) read their part of the answer.
    let away = TandemElsewhere.IsAwayFromBody(this.m_game, host) || TandemElsewhere.Inside(this.m_game);
    TandemStory.PostureNear(story.DistanceToHost(), story.GuestTier(), story.HostTierRaw(), away, IsDefined(world) && world.GateBetween());
    TandemStory.PostureStage(IsDefined(scenes) && scenes.Replaying(), IsDefined(scenes) ? scenes.ReplayTier() : 0, IsDefined(scenes) ? scenes.Plays() : 0, IsDefined(scenes) && scenes.CameraLive(), this.m_finishing);
    let change = TandemStory.PostureUpdate((flags & 16) != 0, (flags & 64) != 0, (flags & 8) != 0, story.Grouped(), TandemElsewhere.Inside(this.m_game), TandemElsewhere.IsElsewhere(this.m_game, host), tier, hostRiding, hostFree, inVehicle, cannotLoad, hostPose, at.W >= 0.5, at.X, at.Y, at.Z, here.X, here.Y, here.Z);
    // One offer on Choice1 at a time: ours (the host's eyes) only when the
    // posture says it is the one. Not on the check our watching stops
    // (Finish takes the hint and the listener down after this): the next.
    let why = TandemStory.SpectateWhy();
    this.Asks(player, change, why, now);
    this.TakeTalk(moment, tier);
    this.ShowHands(player, now);
    this.Offer(player, (this.m_asking || TandemStory.PostureOffer() == 3) && !this.m_watching && !this.m_finishing);
    if change == 2 && !this.m_asking {
      this.m_why = why;
      this.Begin(player);
    } else if change == 3 {
      this.Finish(true);
    } else if this.m_watching && why != this.m_why {
      TandemNative.Log(s"spectate: still watching, now \(TandemSpectate.Why(why))");
      this.m_why = why;
    }
    this.GiveTalkBack(tier, hostRiding, now);
    if this.m_watching {
      this.Park(player);
      // Carried only once the picture is the host's: our own eyes never see
      // our V moved.
      if this.m_cameraLive && !this.m_alive {
        this.Follow(player, now);
      }
      if this.m_headHidden {
        this.HideHead(true);
      }
      this.HideHost(this.m_carried && this.m_headHidden);
      if this.m_cameraLive {
        this.KeepPing(host);
      }
    } else if !this.m_finishing && (flags & 16) == 0 && !cannotLoad {
      this.m_told = false; // the next moment may say it again
    }
  }

  // A story moment is watched through the host's eyes at once, asked nothing (the
  // user, 2027-01-01: "enforce", against the bugs of a guest's V in a scene made
  // for one; asked of them before, 2026-12-31). Left ("Stop watching"), the core's
  // answer is a question until that moment ends: a reason that begins is offered
  // on the key, for as long as it holds; the key looks.
  // One that follows within 15 s of one we watched to its end is watched on:
  // the scene's next shot, asked for already.
  // script logic: a fix released with 0.5.0's DLL; its place is core's
  // Spectator, with the next build.
  private func Asks(player: ref<PlayerPuppet>, change: Int32, why: Int32, now: Float) -> Void {
    let goesOn = !this.m_left && this.InCompany() || (this.m_watchedTo > 0.0 && now >= this.m_watchedTo && now - this.m_watchedTo < 15.0);
    if change == 3 {
      this.m_asking = false;
      this.m_watchedTo = this.m_watching ? now : 0.0;
    } else if change == 2 && why != 7 && !goesOn {
      this.m_asking = true;
      this.m_why = why;
      // (An arrival into this moment waits in the dark for the watch.)
      let curtain = this.m_story.Curtain();
      if IsDefined(curtain) && !this.m_finishing {
        curtain.Open(0.3, 0.0);
      }
      if !this.m_told {
        this.m_told = true;
        this.m_story.Notice("Spectate-Ask", this.m_story.NameOf(this.m_story.HostPlayer()));
      }
      TandemNative.Log(s"spectate: the host's eyes offered, our V plays on: \(TandemSpectate.Why(why))");
    }
    if this.m_asking && this.m_chooseAsked && !this.m_finishing {
      this.m_chooseAsked = false;
      this.m_asking = false;
      this.m_why = why;
      TandemNative.Log("spectate: the player chooses to watch through the host's eyes");
      this.Begin(player);
    }
  }

  // With the host in its quest (Company.reds): one that went its own way is asked.
  private func InCompany() -> Bool {
    let company = this.m_story.Company();
    return IsDefined(company) && company.With();
  }

  // The host's conversation that holds its V in place (tier 3, 4: the posture
  // offers its eyes) taken for the player, as (a) to (f) are; a walk and talk
  // (tier 2) stays an offer: our V walks along.
  // script logic: a fix released with 0.5.0's DLL; its place is core's Posture.
  private func TakeTalk(moment: Bool, tier: Int32) -> Void {
    if !moment {
      this.m_left = false;
    } else if tier >= 3 && this.InCompany() && !this.m_left && !this.m_watching && !this.m_asking && !this.m_finishing && TandemStory.PostureOffer() == 3 {
      TandemStory.PostureTaken(3);
      this.m_took = true;
      TandemNative.Log("spectate: the host's conversation holds it in place: its eyes");
    }
  }

  // Given back as the host walks again (tier 2 and under, on foot, 2 s): what was
  // taken for the player is not its choice to undo. (Out of the cab at Konpeki the
  // guest stayed in its eyes until it pressed, 49 s on: 2027-01-02.)
  // script logic: TakeTalk's other half
  private func GiveTalkBack(tier: Int32, hostRiding: Bool, now: Float) -> Void {
    if !this.m_took || !this.m_watching || this.m_why != 7 || tier >= 3 || hostRiding {
      this.m_walksAt = 0.0;
      return;
    }
    if this.m_walksAt == 0.0 {
      this.m_walksAt = now;
    } else if now - this.m_walksAt >= 2.0 && TandemStory.SpectateLeave() {
      TandemNative.Log("spectate: the host walks again: our own V back");
      this.Finish(true);
    }
  }

  // Our V is carried in the host's car while we watch.
  public static func PutAside(game: GameInstance) -> Bool {
    let story = TandemStorySystem.Get(game);
    let spectate = IsDefined(story) ? story.Spectate() : null;
    return IsDefined(spectate) && spectate.m_carried;
  }

  // Only asked: our V is not parked (Story.reds UpdateHolds).
  public func Asking() -> Bool {
    return this.m_asking;
  }

  // "Stop watching": the choice (g) undone in the core; any other reason goes
  // back to a question while it holds. True: we were watching.
  private func StopsWatching() -> Bool {
    this.m_watchedTo = 0.0;
    this.m_left = true;
    if this.m_why == 7 {
      return TandemStory.SpectateLeave();
    }
    this.m_asking = TandemStory.SpectateWatching();
    return true;
  }

  // The hint that offers the host's eyes: the game's own input hint, the
  // player's binding for Choice1 (the place-to-watch offer of Scenes.reds,
  // the join offer of Story.reds and "Stop watching" use the same key,
  // never at the same time: the posture names the one, PostureOffer).
  private func Offer(player: ref<PlayerPuppet>, on: Bool) -> Void {
    if on && !this.m_offered {
      this.m_offered = true;
      this.m_offerHeld = false;
      // The offers' key (TandemOfferKey: the phone key).
      TandemText.Hint(this.m_game, n"TandemSpectateOffer", TandemOfferKey.Name(), true, TandemText.Get("Spectate-Offer"), inkInputHintHoldIndicationType.Press);
      player.RegisterInputListener(this, TandemOfferKey.Name());
      TandemNative.Log("spectate: watch offer shown (the host's eyes)");
    } else if !on && this.m_offered {
      this.m_offered = false;
      TandemText.Hint(this.m_game, n"TandemSpectateOffer", TandemOfferKey.Name(), false, "", inkInputHintHoldIndicationType.Press);
      player.UnregisterInputListener(this, TandemOfferKey.Name());
    }
  }

  // Why we watch, as the log says it (story::Spectator::Why).
  public static func Why(why: Int32) -> String {
    if why == 1 {
      return "(a) a cutscene: no player control, the scene's camera";
    }
    if why == 2 {
      return "(b) the host's V in another world our game cannot enter";
    }
    if why == 3 {
      return "(c) the host's V taken beyond our reach, no ride along";
    }
    if why == 4 {
      return "(d) only the host's view shows it: the quest's camera, a moment marked watch, or a test";
    }
    if why == 5 {
      return "(e) the host's V among quest interiors our game cannot load";
    }
    if why == 6 {
      return "(f) the host's V in a pose only its first-person body has";
    }
    if why == 7 {
      return "(g) the player chose the host's eyes for this conversation";
    }
    return "none";
  }

  // Our V is parked (Story.reds adds the spectating holds while this says so).
  public func Watching() -> Bool {
    return this.m_watching;
  }

  // Watching with our V out of the world: what the others hear of it
  // (kStorySpectating). One that stands where it was is there for all.
  public func Gone() -> Bool {
    return this.m_watching && !this.m_alive;
  }

  // It keeps our V unseen now (Park): Company.reds leaves it so.
  public func Parks() -> Bool {
    if this.Gone() {
      this.m_madeInvisible = true;
    }
    return this.Gone();
  }

  private func KeepPing(host: Uint32) -> Void {
    let puppet = this.m_story.PuppetOf(host);
    let through = this.m_headHidden && IsDefined(puppet) ? puppet.GetEntityID() : EntityID.FromHash(0ul);
    this.m_ping.Keep(this.m_why, this.m_story.NameOf(host), through);
  }

  // What the ping key marks now (Comms.reds): 0 what our V looks at, 1 what
  // the host's picture shows, 2 nothing (our V parked, no picture to mark).
  public func PingFrom() -> Int32 {
    if this.m_ping.On() {
      return 1;
    }
    return this.m_watching || this.m_finishing ? 2 : 0;
  }

  private func Begin(player: ref<PlayerPuppet>) -> Void {
    this.m_watching = true;
    this.m_alive = !this.InCompany();
    TandemMarkers.Suppress(this.m_game, this.m_story.HostPlayer(), true);
    this.m_leaveAsked = false;
    let name = this.m_story.NameOf(this.m_story.HostPlayer());
    let curtain = this.m_story.Curtain();
    if this.m_finishing {
      // Back before our own eyes came back: the host's view stays, the
      // curtain lifts again (no flicker between two reasons).
      this.m_finishing = false;
      if IsDefined(curtain) {
        curtain.Open(0.3, 0.0);
      }
    } else {
      this.m_followed = false;
      this.m_followedAt = 0.0;
      // Black first: the host's view comes behind it (GuestFrame).
      if IsDefined(curtain) {
        curtain.Close(0.25);
      }
    }
    // One line per moment: whose eyes these are.
    if !this.m_told {
      this.m_told = true;
      if IsDefined(this.m_story.Company()) {
        this.m_story.Company().Card().Show("Company-Eyes", name);
      }
    }
    TandemText.Hint(this.m_game, n"TandemSpectate", TandemOfferKey.Name(), true, TandemText.Get("Spectate-Leave"), inkInputHintHoldIndicationType.Press);
    if !this.m_listening {
      this.m_listening = true;
      this.m_leaveArmed = false;
      this.m_leaveHeld = false;
      this.m_leaveSince = TandemClock.Real(this.m_game);
      // (Its key is the offer's: that one closed first.)
      this.Offer(player, false);
      TandemLeaveKey.Listen(player, this, true);
    }
    this.Park(player);
    this.StartFrames();
    TandemNative.Log(s"spectate: watching \(name)'s moment through their camera, our V parked: \(TandemSpectate.Why(this.m_why))");
  }

  // How far from the host's V a guest's is out of its story.
  public static func QuietMetres() -> Float {
    return 60.0;
  }

  // Host: our own V in such a moment: the guests by it are not there for the
  // people of our world (Stealth.reds). Adam Smasher found one in the room where
  // our V hid (2027-01-01).
  public func Quiet() -> Bool {
    let player = GetPlayer(this.m_game);
    return (this.m_moment || this.m_story.OurQuest()) && IsDefined(player) && (this.m_tier >= 3 || !player.IsInCombat());
  }

  // What keeps our V out of the moment: unseen by the NPCs (PlayerPuppet.
  // SetInvisible, final.reds:43505: the visible object component vanilla
  // turns off for its grace period after a spawn, :39493), out of the
  // picture (the animation system's fade, PuppetVisibility.reds). Only what
  // we did is undone: an invisibility of its own (optical camo) is left.
  private func Park(player: ref<PlayerPuppet>) -> Void {
    if this.m_alive {
      return;
    }
    if !this.m_madeInvisible && !player.IsInvisible() {
      player.SetInvisible(true);
      this.m_madeInvisible = true;
    }
    if !this.m_bodyHidden {
      TandemVisibility.Fade(this.m_game, player, false, 0.3);
      this.m_bodyHidden = true;
    }
    // Its meshes too, each check: from the host's eyes our V stood there
    // without a head (its first-person body has none; 2026-12-31).
    this.OwnMeshes(player, true);
  }

  // Every mesh of our own V and of what it wears and holds, out of the
  // picture or back in it.
  private func OwnMeshes(player: ref<PlayerPuppet>, hidden: Bool) -> Void {
    this.Meshes(player, hidden);
    let transactions = GameInstance.GetTransactionSystem(this.m_game);
    let slots = TandemOutfit.Slots();
    for more in [t"AttachmentSlots.WeaponRight", t"AttachmentSlots.WeaponLeft", t"AttachmentSlots.Head", t"AttachmentSlots.Eyes", t"AttachmentSlots.Face", t"AttachmentSlots.RightArm"] {
      if !ArrayContains(slots, more) {
        ArrayPush(slots, more);
      }
    }
    for slot in slots {
      let item = transactions.GetItemInSlot(player, slot);
      this.Meshes(item, hidden);
      if hidden && IsDefined(item) && !ArrayContains(this.m_hid, item) {
        ArrayPush(this.m_hid, item);
      }
    }
    if !hidden {
      this.GiveBack();
    }
  }

  // A weapon put away while we watched was drawn again after it, its meshes
  // hidden still: a guest's invisible gun (2027-01-01).
  private func GiveBack() -> Void {
    for item in this.m_hid {
      this.Meshes(item, false);
    }
    ArrayClear(this.m_hid);
    this.m_handsUntil = TandemStorySystem.NowOf(this.m_game) + 30.0;
  }

  // The weapons drawn in the half minute after, too.
  private func ShowHands(player: ref<PlayerPuppet>, now: Float) -> Void {
    if this.m_handsUntil <= 0.0 || this.m_bodyHidden {
      return;
    }
    let transactions = GameInstance.GetTransactionSystem(this.m_game);
    this.Meshes(transactions.GetItemInSlot(player, t"AttachmentSlots.WeaponRight"), false);
    this.Meshes(transactions.GetItemInSlot(player, t"AttachmentSlots.WeaponLeft"), false);
    if now > this.m_handsUntil {
      this.m_handsUntil = 0.0;
    }
  }

  private func Meshes(body: ref<GameObject>, hidden: Bool) -> Void {
    if !IsDefined(body) {
      return;
    }
    for component in body.GetComponents() {
      let visual = component as IVisualComponent;
      if IsDefined(visual) {
        visual.TemporaryHide(hidden);
      }
    }
  }

  // Our V shown again a second time once the cut is over: a fade in that met
  // the one before it left V without arms (the user, 2026-12-31: likely, not
  // seen in a log).
  private func ShowOwnAgain(now: Float) -> Void {
    if this.m_ownBackAt <= 0.0 || now < this.m_ownBackAt {
      return;
    }
    this.m_ownBackAt = 0.0;
    let player = GetPlayer(this.m_game);
    if IsDefined(player) && !this.m_bodyHidden {
      TandemVisibility.Fade(this.m_game, player, true, 0.0);
      this.OwnMeshes(player, false);
    }
  }

  // Four times a second while watching: our parked V goes with the host's,
  // so our game streams the world, links with the host's NPCs (regions.md)
  // and listens around the picture, not where the moment began. Hidden,
  // unseen and held all along (Park, the spectating holds). In the host's
  // vehicle: mounted to its copy's trunk body slot, position kept, when the
  // copy has it free, else put at the copy's own seat slot each check
  // (CarryWith).
  // On foot: put back on the ground 3 m short of the host's V, on our side
  // of it, when it is more than 15 m away (at most once a second): out of
  // its way, never in a wall. Seated or carried in the host's ride already
  // (Transit.reds): that moves us.
  private func Follow(player: ref<PlayerPuppet>, now: Float) -> Void {
    let host = this.m_story.HostPlayer();
    let at = TandemNative.RemotePosition(host);
    // Not under a screen over our world (Screens.reds): a later tick.
    if at.W < 0.5 || !TandemScreens.FreeToMove(this.m_game, false, "spectating's follow") {
      return;
    }
    let system = TandemSystem.Of(this.m_game);
    if !IsDefined(system) {
      return;
    }
    // Seated (a vehicle, a workspot: a stool, a bed): the seat holds our V,
    // never teleported out of it.
    if !this.m_carried && TandemScenes.Seated(this.m_game, player) {
      return;
    }
    // Never across a gate our own story keeps closed (StoryWorld.reds): our
    // V stays this side, the picture goes on. A carry already mounted in
    // the host's car rides across as a seat would.
    let world = this.m_story.World();
    if !this.m_carried && IsDefined(world) && world.GateBetween() {
      return;
    }
    let carId = system.CarOf(host);
    let car = TandemTraffic.Body(this.m_game, carId);
    if this.m_carried && (!IsDefined(car) || carId != this.m_carryCar) {
      this.Uncarry(player, false);
    }
    if IsDefined(car) {
      this.CarryWith(player, car, carId, now);
      return;
    }
    let here = player.GetWorldPosition();
    if Vector4.Distance(here, at) <= 15.0 || now - this.m_followedAt < 1.0 {
      return;
    }
    this.m_followedAt = now;
    let back = Vector4.Normalize(Vector4(here.X - at.X, here.Y - at.Y, 0.0, 0.0));
    let spot = Vector4(at.X + back.X * 3.0, at.Y + back.Y * 3.0, at.Z, 1.0);
    let navigation = GameInstance.GetAINavigationSystem(this.m_game);
    let ground = navigation.FindPointInSphereForCharacter(spot, 1.5, player);
    if NotEquals(ground.status, worldNavigationRequestStatus.OK) {
      ground = navigation.FindPointInSphereForCharacter(Vector4(at.X, at.Y, at.Z, 1.0), 3.0, player);
    }
    if NotEquals(ground.status, worldNavigationRequestStatus.OK) {
      TandemNative.LogDebug("spectate: no ground near the host's V to carry ours to");
      return;
    }
    GameInstance.GetTeleportationFacility(this.m_game).Teleport(player, ground.point, Vector4.ToRotation(at - ground.point));
    if !this.m_followed {
      TandemNative.Log("spectate: our V carried along with the host's");
    }
    this.m_followed = true;
    TandemNative.LogDebug(s"spectate: our V put by the host's at \(ground.point.X) \(ground.point.Y) \(ground.point.Z)");
  }

  // In the host's vehicle (core story::CarryWay; research §13.410): put in
  // its copy first (the mount keeps where our V stands), then mounted to the
  // copy's trunk body slot, not a seat (no seat of the copy is taken), when
  // the copy has it free. A copy without it (an AV, a bike, the Basilisk, a
  // car with no trunk slot), one with a body in it, or a mount that did not
  // hold half a second later: placed at the copy's own seat slot each check
  // instead (its cabin by the vehicle's geometry), else 0.45 m behind its
  // middle.
  private func CarryWith(player: ref<PlayerPuppet>, car: ref<VehicleObject>, carId: EntityID, now: Float) -> Void {
    if !this.m_carried {
      this.m_carried = true;
      this.m_carryCar = carId;
      this.m_carryFailed = false;
      this.m_carryMounted = false;
      this.ChooseCarry(car);
      this.PlaceIn(player, car);
      this.m_followed = true;
      TandemNative.Log("spectate: our V carried along in the host's vehicle");
      return;
    }
    // Mounted at the next check, once the teleport has put our V there
    // (the mount keeps where it stands).
    if this.m_carryWay == 0 && !this.m_carryMounted {
      TandemVehicles.Carry(this.m_game, player, car, TandemTransit.CarrySlot());
      this.m_carryMounted = true;
      this.m_carryCheckAt = now + 0.5;
      return;
    }
    if this.m_carryCheckAt > 0.0 && now >= this.m_carryCheckAt {
      this.m_carryCheckAt = 0.0;
      if !GameInstance.GetMountingFacility(this.m_game).IsMountedToAnything(player.GetEntityID()) {
        this.m_carryMounted = false;
        this.m_carryFailed = true;
        this.ChooseCarry(car);
      }
    }
    if this.m_carryWay != 0 {
      this.PlaceIn(player, car);
    }
  }

  // How our V rides the copy (core story::CarryWay), read from the copy's
  // own occupant slots: its trunk body slot, whether something is in it,
  // the first seat slot to be placed at. Placed: the fallback said, once
  // per carry.
  private func ChooseCarry(car: ref<VehicleObject>) -> Void {
    let trunk: WorldTransform; // assigned on every path: read only when OccupantSlot filled it
    let hasTrunk = TandemVehicles.OccupantSlot(car, TandemTransit.CarrySlot(), trunk);
    let taken = hasTrunk && VehicleComponent.IsSlotOccupied(this.m_game, car.GetEntityID(), TandemTransit.CarrySlot());
    let index = -1;
    let i = 0;
    let slot = TandemStory.CarryPlaceSlot(0);
    let seat: WorldTransform; // assigned on every path: read only when OccupantSlot filled it
    this.m_carrySlot = n"None";
    while IsNameValid(slot) && index < 0 {
      if TandemVehicles.OccupantSlot(car, slot, seat) {
        index = i;
        this.m_carrySlot = slot;
      }
      i += 1;
      slot = TandemStory.CarryPlaceSlot(i);
    }
    this.m_carryWay = TandemStory.CarryWay(hasTrunk, taken, this.m_carryFailed, index);
    if this.m_carryWay == 0 {
      TandemNative.Log("spectate: the host's vehicle copy has a free trunk body slot: our V rides in it");
      return;
    }
    let why = !hasTrunk ? "it has no trunk body slot (an AV, a bike, the Basilisk, a car without one)" : taken ? "its trunk body slot holds a body already" : "our mount on its trunk body slot did not hold";
    let place = this.m_carryWay == 1 ? s"at its \(NameToString(this.m_carrySlot)) slot" : "in its cabin";
    TandemNative.Log(s"spectate: the host's vehicle copy: \(why); our V placed \(place) four times a second");
    TandemDegraded.Fallback("carried by placement", s"the host's vehicle copy: \(why); our V is placed \(place) four times a second");
  }

  // At the slot our V rides by (the trunk body slot before its mount: the
  // mount keeps where it stands; a seat slot), else 0.45 m behind the
  // copy's middle.
  private func PlaceIn(player: ref<PlayerPuppet>, car: ref<VehicleObject>) -> Void {
    let rotation = car.GetWorldOrientation().ToEulerAngles();
    let slot = this.m_carryWay == 0 ? TandemTransit.CarrySlot() : this.m_carryWay == 1 ? this.m_carrySlot : n"None";
    let seat: WorldTransform; // assigned on every path: read only when OccupantSlot filled it
    if IsNameValid(slot) && TandemVehicles.OccupantSlot(car, slot, seat) {
      GameInstance.GetTeleportationFacility(this.m_game).Teleport(player, WorldPosition.ToVector4(WorldTransform.GetWorldPosition(seat)), rotation);
      return;
    }
    let forward = car.GetWorldForward();
    let at = car.GetWorldPosition();
    let spot = Vector4(at.X - forward.X * 0.45, at.Y - forward.Y * 0.45, at.Z + 0.2, 1.0);
    GameInstance.GetTeleportationFacility(this.m_game).Teleport(player, spot, rotation);
  }

  // Off the host's vehicle copy; `placeOut`: put down beside it (its right
  // side), as the ride along leaves it.
  private func Uncarry(player: ref<PlayerPuppet>, placeOut: Bool) -> Void {
    if !this.m_carried {
      return;
    }
    if this.m_carryMounted {
      TandemVehicles.Uncarry(this.m_game, player, this.m_carryCar, TandemTransit.CarrySlot());
    }
    let car = TandemTraffic.Body(this.m_game, this.m_carryCar);
    if placeOut && IsDefined(car) {
      let right = car.GetWorldRight();
      let at = car.GetWorldPosition();
      let spot = Vector4(at.X + right.X * 2.5, at.Y + right.Y * 2.5, at.Z, 1.0);
      GameInstance.GetTeleportationFacility(this.m_game).Teleport(player, spot, car.GetWorldOrientation().ToEulerAngles());
    }
    this.m_carried = false;
    this.m_carryMounted = false;
    this.m_carryFailed = false;
    this.m_carryWay = 0;
    this.m_carrySlot = n"None";
    this.m_carryCheckAt = 0.0;
    this.m_carryCar = EntityID.FromHash(0ul);
    TandemNative.Log("spectate: our V off the host's vehicle");
  }

  // Our own eyes and V again. `ended`: the moment is over (not left by the
  // player): far from the host, we join it the game's way. While the
  // picture is the host's, black first: FinishNow comes behind the curtain
  // (Frame).
  private func Finish(ended: Bool) -> Void {
    if !this.m_watching {
      return;
    }
    this.m_watching = false;
    this.m_took = false;
    this.m_gaze.End();
    let player = GetPlayer(this.m_game);
    if IsDefined(player) && this.m_listening {
      TandemLeaveKey.Listen(player, this, false);
    }
    this.m_listening = false;
    TandemText.Hint(this.m_game, n"TandemSpectate", TandemOfferKey.Name(), false, "", inkInputHintHoldIndicationType.Press);
    let curtain = this.m_story.Curtain();
    if this.m_cameraLive && IsDefined(curtain) {
      this.m_finishing = true;
      this.m_finishEnded = ended;
      curtain.Close(0.25);
      this.StartFrames();
      return;
    }
    this.FinishNow(ended);
    if IsDefined(curtain) {
      curtain.Open(0.3, 0.0);
    }
  }

  private func FinishNow(ended: Bool) -> Void {
    this.m_finishing = false;
    this.ReleaseCamera();
    this.ShowHead();
    this.HideHost(false);
    TandemMarkers.Suppress(this.m_game, this.m_story.HostPlayer(), false);
    let player = GetPlayer(this.m_game);
    if IsDefined(player) {
      this.Uncarry(player, true);
      if this.m_madeInvisible {
        player.SetInvisible(false);
      }
      if this.m_bodyHidden {
        TandemVisibility.Fade(this.m_game, player, true, 0.3);
        this.OwnMeshes(player, false);
        this.m_ownBackAt = TandemStorySystem.NowOf(this.m_game) + 1.0;
      }
    }
    this.m_madeInvisible = false;
    this.m_bodyHidden = false;
    let host = this.m_story.HostPlayer();
    let distance = this.m_story.DistanceToHost();
    TandemNative.Log(s"spectate: our own V again (\(ended ? "the reason is over" : "we left it"): \(TandemSpectate.Why(this.m_why)), \(distance) m from the host\(this.m_followed ? ", carried along" : ""))");
    // Our V was carried along (Follow): it plays on where it is, beside the
    // host. Only when that fell short (no ground near the host, its copy
    // gone, a loading screen) and the reason ended far away: we go to it,
    // behind a loading screen (Travel.reds), with no question asked; never
    // across a gate our own story keeps closed.
    let world = this.m_story.World();
    let gated = IsDefined(world) && world.GateBetween();
    if ended && this.m_story.InSession() && distance > 60.0 && !gated && TandemTravel.RegroupTo(this.m_game, host) {
      TandemNative.Log("spectate: joining the host where the moment left it");
    }
    this.m_why = 0;
  }

  // The session is over or the host is gone: everything back, at once.
  public func Leave() -> Void {
    TandemStory.SpectateLift();
    this.m_asking = false;
    let finishing = this.m_finishing;
    this.Finish(false);
    if this.m_finishing || finishing {
      this.FinishNow(false);
    }
    let curtain = this.m_story.Curtain();
    if IsDefined(curtain) {
      curtain.Clear();
    }
    this.m_told = false;
    // The offer of the host's eyes goes too (GuestTick, which takes it
    // back, stops with the session): its hint and its Choice1 listener.
    this.m_chooseAsked = false;
    let player = GetPlayer(this.m_game);
    if IsDefined(player) {
      this.Offer(player, false);
    }
    this.ShowSpectators();
  }

  // ---- every frame ----

  private func WantsFrames() -> Bool {
    return this.m_moment || this.m_watching || this.m_cameraAsked || this.m_finishing || ArraySize(this.m_spectators) > 0;
  }

  private func StartFrames() -> Void {
    let now = TandemClock.Real(this.m_game);
    // The frames stopped coming while we thought them running (their
    // callback dropped): nothing started them again, and what only a frame
    // does never happened ("Stop watching", our own eyes back, the host's
    // view live). A chain anew; the old one, should it come back, is not
    // ours any more.
    if this.m_frameOn && now - this.m_frameLast > 1.0 {
      this.m_frameOn = false;
      TandemNative.Log("spectate: its frames had stopped: started again");
    }
    if !this.m_frameOn && this.WantsFrames() {
      this.m_frameOn = true;
      this.m_frameLast = now;
      this.m_frameChain += 1;
      this.ScheduleFrame();
    }
  }

  private func ScheduleFrame() -> Void {
    let frame = new TandemSpectateFrame();
    frame.spectate = this;
    frame.chain = this.m_frameChain;
    // 0 s: the next frame. Real time: not slowed by time dilation.
    GameInstance.GetDelaySystem(this.m_game).DelayCallback(frame, 0.0, false);
  }

  public func Frame(chain: Int32) -> Void {
    if chain != this.m_frameChain {
      return;
    }
    this.m_frameLast = TandemClock.Real(this.m_game);
    // Our view: while our moment lasts, and while a guest watches through
    // it outside one (reason e).
    if this.m_moment || ArraySize(this.m_spectators) > 0 {
      this.HostFrame();
    }
    if this.m_watching && this.m_leaveAsked {
      this.m_leaveAsked = false;
      if this.StopsWatching() {
        // (Its own choice is undone with it: offered again (g).)
        TandemNative.Log("spectate: the player stops watching");
        // Nor the scene's camera in its place (one press, our own eyes).
        let scenes = this.m_story.Scenes();
        if IsDefined(scenes) {
          scenes.KeepOwnEyes();
        }
        this.Finish(false);
      }
    }
    // Black now: our own eyes and V back behind it, then it lifts (a
    // regroup's loading screen takes over: held a moment longer).
    if this.m_finishing {
      let curtain = this.m_story.Curtain();
      if !IsDefined(curtain) || curtain.IsClosed() {
        let far = this.m_finishEnded && this.m_story.DistanceToHost() > 60.0;
        this.FinishNow(this.m_finishEnded);
        if IsDefined(curtain) {
          curtain.Open(0.35, far ? 1.0 : 0.1);
        }
      }
    }
    if this.m_watching {
      this.GuestFrame();
    } else if !this.m_finishing {
      this.ReleaseCamera();
    }
    if this.WantsFrames() {
      this.ScheduleFrame();
    } else {
      this.m_frameOn = false;
    }
  }

  // Host: what our screen shows now, first person or not (the active
  // camera, as the watch camera samples it: Scenes.reds HostFrame).
  private func HostFrame() -> Void {
    let cameras = GameInstance.GetCameraSystem(this.m_game);
    let transform: Transform; // assigned on every path
    if IsDefined(cameras) && cameras.GetActiveCameraWorldTransform(transform) {
      let at = Transform.GetPosition(transform);
      let q = Transform.GetOrientation(transform);
      let car: wref<VehicleObject>;
      if VehicleComponent.GetVehicle(this.m_game, GetPlayer(this.m_game), car) {
        TandemSpectate.SayCar(car);
      }
      TandemStory.MomentCameraSample(at.X, at.Y, at.Z, q.i, q.j, q.k, q.r, cameras.GetActiveCameraFOV());
    }
  }

  // The vehicle the host's V sits in, as it is in our world this frame.
  private static func SayCar(car: ref<VehicleObject>) -> Void {
    if IsDefined(car) {
      let at = car.GetWorldPosition();
      let turn = car.GetWorldOrientation();
      TandemStory.SpectateCar(at.X, at.Y, at.Z, turn.i, turn.j, turn.k, turn.r);
    }
  }

  // Guest: its copy, and where our camera was in the last picture
  // (scene::RideLens). The copy (none: the host is on foot).
  private func SayRide() -> ref<VehicleObject> {
    let system = TandemSystem.Of(this.m_game);
    let car = IsDefined(system) ? GameInstance.FindEntityByID(this.m_game, system.CarOf(this.m_story.HostPlayer())) as VehicleObject : null;
    if !IsDefined(car) {
      return null;
    }
    TandemSpectate.SayCar(car);
    let shown: Transform; // assigned on every path
    if this.m_cameraLive && GameInstance.GetCameraSystem(this.m_game).GetActiveCameraWorldTransform(shown) {
      let at = Transform.GetPosition(shown);
      TandemStory.SpectateShown(at.X, at.Y, at.Z);
    }
    return TandemRemoteView.Seated(this.m_story.HostPlayer()) ? car : null;
  }

  // Guest: the host's view on a camera of ours (the watch camera's way,
  // Scenes.reds GuestFrame).
  private func GuestFrame() -> Void {
    // (In its head: the view of the moment its body is drawn at, or its own
    // arms trembled in front of it.)
    let ride = this.SayRide();
    let view = TandemStory.SpectateView(this.m_headHidden ? this.m_story.HostPlayer() : 0u);
    if !view.on {
      // No view yet, or a gap (a loading screen on the host): the last
      // picture stays.
      return;
    }
    let position = Vector4(view.x, view.y, view.z, 1.0);
    let orientation = Quaternion(view.i, view.j, view.k, view.r);
    if this.m_cameraLive {
      this.m_gaze.Begin(this.m_story.NameOf(this.m_story.HostPlayer()), n"TandemSpectate", "Spectate-Leave");
      let look = this.m_gaze.Step(position, orientation, ride, TandemGazeRules.Allowed(this.m_headHidden, this.m_story.TierOf(this.m_story.HostPlayer())), 0.0);
      orientation = Quaternion(look.i, look.j, look.k, look.r);
    }
    if !this.m_cameraAsked {
      let spec = new DynamicEntitySpec();
      spec.templatePath = r"base\\entities\\cameras\\simple_free_camera.ent";
      spec.position = position;
      spec.orientation = orientation;
      spec.alwaysSpawned = true;
      spec.persistState = false;
      spec.persistSpawn = false;
      spec.spawnInView = true;
      spec.active = true;
      ArrayPush(spec.tags, n"Tandem.Spectate");
      this.m_camera = TandemEntities.Create(spec);
      this.m_cameraAsked = true;
      this.m_cameraLogged = false;
      TandemNative.Log("spectate: a camera for the host's view asked for");
      return;
    }
    let body = GameInstance.FindEntityByID(this.m_game, this.m_camera);
    if !IsDefined(body) {
      return;
    }
    let lens = body.FindComponentByType(n"gameCameraComponent") as CameraComponent;
    if !IsDefined(lens) {
      if !this.m_cameraLogged {
        this.m_cameraLogged = true;
        TandemNative.Log("spectate: the camera body has no camera component: our own eyes stay");
        TandemDegraded.Fallback("scene camera missing", "the spectator's camera body has no camera component: our own eyes stay");
      }
      return;
    }
    let object = body as GameObject;
    if IsDefined(object) {
      GameInstance.GetTeleportationFacility(this.m_game).Teleport(object, position, Quaternion.ToEulerAngles(orientation));
    } else {
      let placed: WorldTransform; // assigned on every path
      WorldTransform.SetPosition(placed, position);
      WorldTransform.SetOrientation(placed, orientation);
      body.SetWorldTransform(placed);
    }
    lens.SetFOV(view.fov);
    if !this.m_cameraLive {
      // Behind the curtain only, a cut (no blend across the map); it lifts
      // a moment later on the host's view.
      let curtain = this.m_story.Curtain();
      if IsDefined(curtain) && !curtain.IsClosed() {
        // The camera came after the black's own limit lifted it
        // (TandemCurtain.MaxClosed: a slow spawn, the first view late):
        // black again for the cut, or our V stayed parked on its own
        // picture for the whole moment (read offline, 2026-12-13).
        if !curtain.Closing() {
          curtain.Close(0.25);
          TandemNative.Log("spectate: the camera came after the black lifted: black again for the cut");
        }
        return;
      }
      this.m_cameraLive = true;
      // The audio listener too (shouldOverrideAudioListeners, final.reds:
      // 106188, as vanilla's camera takeover does, :102051): without it the
      // listener stays our V's.
      lens.Activate(0.0, true);
      TandemSoundMix.OwnEars(GameInstance.GetAudioSystem(this.m_game));
      TandemSoundMix.Release(this.m_game, "watching through the host's camera");
      if IsDefined(curtain) {
        curtain.Open(0.35, 0.15);
      }
      TandemNative.Log(s"spectate: watching through the host's camera (fov \(view.fov))");
    }
    this.FirstPerson(position);
  }

  // In its car its body is out of the picture whole: a hand's breadth behind its
  // eyes and its back filled the screen (The Heist, 2027-01-02).
  private func HideHost(hide: Bool) -> Void {
    if Equals(hide, this.m_hostHidden) {
      return;
    }
    this.m_hostHidden = hide;
    if hide {
      TandemVisibility.Hide(this.m_game, this.m_story.HostPlayer(), n"its eyes ours", 0.0);
    } else {
      TandemVisibility.Show(this.m_game, this.m_story.HostPlayer(), n"its eyes ours", 0.0);
    }
  }

  // The host's own eyes (first person): the view sits in its puppet's head
  // (within 1 m of it, 1.5 m to leave). As the game draws V's own first
  // person (its FPP head has no face, hair or headgear), only the puppet's
  // head goes: its arms, hands and what they hold stay in the picture.
  // Third person and scene cameras see the whole puppet.
  private func FirstPerson(view: Vector4) -> Void {
    let host = this.m_story.HostPlayer();
    let at = TandemNative.RemotePosition(host);
    if at.W < 0.5 {
      return;
    }
    let distance = Vector4.Distance2D(view, at);
    if !this.m_headHidden && distance < 1.0 {
      this.m_headHidden = true;
      let count = this.HideHead(true);
      TandemNative.Log(s"spectate: first person: the host's puppet's head hidden (\(count) parts), its arms and weapon shown");
    } else if this.m_headHidden && distance > 1.5 {
      this.ShowHead();
    }
  }

  private func ShowHead() -> Void {
    if this.m_headHidden {
      this.m_headHidden = false;
      // A puppet hidden whole for a reason of its own (PuppetVisibility.reds)
      // keeps its meshes hidden: that reason shows them again.
      if !TandemVisibility.IsHidden(this.m_game, this.m_story.HostPlayer()) {
        this.HideHead(false);
      }
    }
  }

  // The host's puppet's head meshes (face, eyes, brows, teeth, hair, beard,
  // headgear) and what it wears on head, eyes and face, hidden or shown
  // (IVisualComponent.TemporaryHide). Again each check while hidden: a look
  // or clothes put on since bring new ones. Returns how many were touched.
  private func HideHead(hidden: Bool) -> Int32 {
    return TandemSpectate.HideHeadOf(this.m_game, this.m_story.PuppetOf(this.m_story.HostPlayer()), hidden);
  }

  // A puppet's head, hidden or shown (HideHead; Optics.reds, a partner's
  // eyes). Returns how many parts were touched. On this game's picture only.
  public static func HideHeadOf(game: GameInstance, puppet: ref<GameObject>, hidden: Bool) -> Int32 {
    let parts = TandemSpectate.HeadParts(game, puppet);
    for part in parts {
      part.TemporaryHide(hidden);
    }
    return ArraySize(parts);
  }

  // What of a puppet is its head: its own head meshes, and what it wears on
  // head, eyes and face.
  public static func HeadParts(game: GameInstance, puppet: ref<GameObject>) -> array<ref<IVisualComponent>> {
    let parts: array<ref<IVisualComponent>>;
    if !IsDefined(puppet) {
      return parts;
    }
    for component in puppet.GetComponents() {
      let visual = component as IVisualComponent;
      if IsDefined(visual) && TandemSpectate.IsHeadPart(NameToString(component.GetName()), IsDefined(component as entMorphTargetSkinnedMeshComponent)) {
        ArrayPush(parts, visual);
      }
    }
    let transactions = GameInstance.GetTransactionSystem(game);
    for slot in [t"AttachmentSlots.Head", t"AttachmentSlots.Eyes", t"AttachmentSlots.Face"] {
      let item = transactions.GetItemInSlot(puppet, slot);
      if IsDefined(item) {
        for component in item.GetComponents() {
          let visual = component as IVisualComponent;
          if IsDefined(visual) {
            ArrayPush(parts, visual);
          }
        }
      }
    }
    return parts;
  }

  // (test, log) The names of the meshes the puppet's own body still draws
  // that are neither among `hidden` nor its body's or clothes' by name: a
  // head part the rule below misses, or one that came since. Asked the other
  // way round from IsHeadPart, so that a miss of that one is seen.
  public static func StillShown(puppet: ref<GameObject>, hidden: array<ref<IVisualComponent>>) -> array<String> {
    let shown: array<String>;
    if !IsDefined(puppet) {
      return shown;
    }
    for component in puppet.GetComponents() {
      let visual = component as IVisualComponent;
      if IsDefined(visual) && StrContains(NameToString(component.GetClassName()), "Mesh") && !ArrayContains(hidden, visual) {
        let name = NameToString(component.GetName());
        if !TandemSpectate.IsBodyPart(name) {
          ArrayPush(shown, name);
        }
      }
    }
    return shown;
  }

  // A mesh of the body, the arms or the clothes by its component's name: the
  // game's area prefixes (t torso, l legs, a arms, s shoes, g gloves, n
  // nails, each with its layer: t0_, tx_, l1_…; i0_ the body's details), and
  // those with a name of another sort in the creator's bodies and arms.
  // Worn on it too: i1_ gear (harnesses, dog tags, bottles; the creators'
  // piercings, …__morphs_…, and goggles are the head's), and the few meshes
  // of trousers, boots and coats with no area in their name.
  // The strip of skin under the neck (…_seamfix) is the head's: its .app's.
  // script logic: a table of the game's mesh names, no rule of the session;
  // its test (HeadHide.reds) runs it on the names read offline.
  public static func IsBodyPart(name: String) -> Bool {
    let lower = StrLower(name);
    if StrContains(lower, "seamfix") {
      return false;
    }
    let area = StrFindFirst(lower, "_") == 2 && StrContains("tlasgn", StrLeft(lower, 1));
    let gear = StrBeginsWith(lower, "i1_") && !StrContains(lower, "morphs") && !StrContains(lower, "goggles");
    let others = ["morphtargetskinnedmesh0531", "left_arm", "right_arm", "cuff", "shadowmesh"];
    return area || gear || StrBeginsWith(lower, "skinnedmesh") || StrBeginsWith(lower, "i0_") || StrBeginsWith(lower, "fx_") || ArrayContains(others, lower);
  }

  // A mesh of a V's head. What a creator's option puts on the face is a
  // morph target mesh (it follows the face's shape: the head itself, eyes,
  // brows, teeth, make-up, tattoos, jewels, stubble), and most of those have
  // names that say nothing ("MorphTargetSkinnedMesh7243" is the head): each
  // one that is not the body's is the head's. The others (hair, headgear) go
  // by name: the game's h prefixes (h0_ head, h1_ headgear, hh_ hair, heb_
  // brows…), f1_ (what is worn on the face), a word, or the names of the
  // hair a hat brings with it ("short": the cap's, on the puppet's own body
  // and not on the item: optics-look, 2026-12-24). Every option of both
  // creators and every garment of V read offline: research appearance.md
  // §13.516.
  // script logic: a table of the game's mesh names, no rule of the session;
  // its test (HeadHide.reds) runs it on the names read offline.
  public static func IsHeadPart(name: String, morph: Bool) -> Bool {
    let lower = StrLower(name);
    if TandemSpectate.IsBodyPart(lower) {
      return false;
    }
    let end = StrFindFirst(lower, "_");
    if morph || StrContains(lower, "seamfix") || (StrBeginsWith(lower, "h") && (end == 2 || end == 3)) || StrBeginsWith(lower, "f1_") {
      return true;
    }
    let underHat = ["short", "long", "long2", "buzz", "dreads", "pma_dec", "pwa_dec"];
    if ArrayContains(underHat, lower) {
      return true;
    }
    for word in ["head", "hair", "beard", "eyes", "eyebrow", "teeth", "face", "glasses", "goggles", "mask"] {
      if StrContains(lower, word) {
        return true;
      }
    }
    return false;
  }

  // Our own eyes again; the camera body goes.
  private func ReleaseCamera() -> Void {
    this.m_ping.End();
    this.m_gaze.End();
    if this.m_cameraLive {
      this.m_cameraLive = false;
      let body = GameInstance.FindEntityByID(this.m_game, this.m_camera);
      let lens = IsDefined(body) ? body.FindComponentByType(n"gameCameraComponent") as CameraComponent : null;
      if IsDefined(lens) {
        lens.Deactivate(0.0, true);
      }
      TandemNative.Log("spectate: our own camera again");
    }
    if this.m_cameraAsked {
      this.m_cameraAsked = false;
      TandemEntities.Delete(this.m_camera);
    }
  }

  // "Stop watching": only noted here, done on the next frame.
  // job thread safe: sets a field of its own; Frame acts on it.
  protected cb func OnAction(action: ListenerAction, consumer: ListenerActionConsumer) -> Bool {
    if this.m_watching {
      let step = TandemLeaveKey.Step(this.m_game, action, this.m_leaveArmed, this.m_leaveHeld, this.m_leaveSince);
      if step == 1 {
        this.m_leaveArmed = true;
      } else if step == 2 {
        this.m_leaveArmed = false;
        this.m_leaveAsked = true;
      } else if step > 2 {
        this.m_leaveHeld = step == 3;
      }
    } else if this.m_offered {
      let step = TandemOfferKey.Step(this.m_game, action, this.m_offerHeld);
      if step == 1 {
        this.m_offerHeld = true;
      } else if step == 2 {
        this.m_offerHeld = false;
      } else if step == 3 {
        this.m_chooseAsked = true;
      }
    }
  }

  // ---- the others' spectators ----

  // A player's story flags (Story.reds, every StoryState): a guest that
  // watches the host's moment is parked where it stood: its puppet hidden,
  // and unseen by our NPCs (its visible object component off: ScriptedPuppet
  // .GetVisibleObjectComponent, final.reds:20573).
  public func OnPlayerFlags(player: Uint32, flags: Int32) -> Void {
    let watching = (flags & 32) != 0;
    if NotEquals(watching, ArrayContains(this.m_spectators, player)) {
      if watching {
        ArrayPush(this.m_spectators, player);
        this.StartFrames();
        TandemVisibility.Hide(this.m_game, player, n"spectate", 0.5);
        TandemNative.Log(s"spectate: player \(player) watches the host's moment: its puppet parked out of sight");
      } else {
        ArrayRemove(this.m_spectators, player);
        TandemVisibility.Show(this.m_game, player, n"spectate", 0.5);
        TandemNative.Log(s"spectate: player \(player) plays again");
      }
      this.SeenByNpcs(player, !watching);
      this.SayWatched();
      if TandemNative.IsHost() {
        TandemStory.SpectateViewWanted(ArraySize(this.m_spectators) > 0);
      }
    }
  }

  // Who sees through our eyes, a small sign at the top of our HUD while they do
  // (asked on every tick: it waits for the state to be steady).
  private func SayWatched() -> Void {
    let company = this.m_story.Company();
    if !TandemNative.IsHost() || !IsDefined(company) {
      return;
    }
    let names = "";
    for player in this.m_spectators {
      names += (StrLen(names) > 0 ? ", " : "") + this.m_story.NameOf(player);
    }
    company.Card().Tag(TandemNoticeLine.WatchedSign(StrLen(names) > 0) ? "Company-Watched" : "", names);
  }

  private func SeenByNpcs(player: Uint32, seen: Bool) -> Void {
    let puppet = this.m_story.PuppetOf(player) as ScriptedPuppet;
    let sense = IsDefined(puppet) ? puppet.GetVisibleObjectComponent() : null;
    if IsDefined(sense) {
      sense.Toggle(seen);
    }
  }

  public func Gaze() -> ref<TandemGaze> {
    return this.m_gaze;
  }

  // That player watches the host's moment (its puppet parked, unseen).
  public func IsSpectator(player: Uint32) -> Bool {
    return ArrayContains(this.m_spectators, player);
  }

  // Every second or so: a puppet built again is unseen again.
  public func KeepSpectatorsHidden() -> Void {
    for player in this.m_spectators {
      this.SeenByNpcs(player, false);
    }
  }

  // A player left: nothing of ours held for it.
  public func OnPlayerGone(player: Uint32) -> Void {
    if ArrayContains(this.m_spectators, player) {
      ArrayRemove(this.m_spectators, player);
      TandemVisibility.Show(this.m_game, player, n"spectate", 0.0);
      TandemStory.SpectateViewWanted(ArraySize(this.m_spectators) > 0);
      this.SayWatched();
    }
  }

  private func ShowSpectators() -> Void {
    for player in this.m_spectators {
      TandemVisibility.Show(this.m_game, player, n"spectate", 0.0);
      this.SeenByNpcs(player, true);
    }
    ArrayClear(this.m_spectators);
    this.SayWatched();
    TandemStory.SpectateViewWanted(false);
  }

  // ---- commands (tools/game.sh cmd story spectate …) ----

  // (test reset) the test switch off: a failed spectate-missing left it on
  // for the next scenario (spectate-ride watched for its reason, 2026-11-21).
  public func ClearTest() -> Void {
    if this.m_testMissing {
      this.m_testMissing = false;
      TandemNative.Log("spectate: test: the host's interiors as they are here (test reset)");
    }
  }

  public func Command(command: String) -> Void {
    let host = TandemNative.IsHost();
    // (test, guest) story spectate choose: as if the player pressed the
    // offer's key (or, watching, "Stop watching").
    if Equals(command, "story spectate choose") {
      if this.m_watching {
        this.m_leaveAsked = true;
        this.StartFrames();
      } else {
        this.m_chooseAsked = true;
      }
      TandemNative.Log(s"spectate: test: the key pressed (\(this.m_watching ? "watching" : this.m_offered ? "offered" : "no offer"))");
      return;
    }
    if Equals(command, "story spectate on") || Equals(command, "story spectate off") {
      let on = Equals(command, "story spectate on");
      if host {
        // (test, host) as if our V were in a scripted moment.
        TandemStory.SpectateTest(on);
        this.m_lastScan = 0.0;
        TandemNative.Log(s"spectate: test moment \(on ? "on" : "off")");
      } else {
        // (guest) watching allowed again, or not for the rest of the session.
        TandemStory.SpectateAllow(on);
        if !on && TandemStory.SpectateLeave() {
          this.m_asking = false;
          this.Finish(false);
        }
        TandemNative.Log(s"spectate: watching \(on ? "allowed" : "off for this session")");
      }
    } else if StrBeginsWith(command, "story spectate turn ") {
      // (test, guest) as if the mouse turned the picture.
      this.m_gaze.Turn(StrAfterFirst(command, "story spectate turn "));
    } else if Equals(command, "story spectate parts") {
      this.Parts();
    } else if StrBeginsWith(command, "story spectate missing") {
      // (test, guest) as if our game could not load the host's prefabs.
      this.m_testMissing = Equals(command, "story spectate missing on");
      TandemNative.Log(s"spectate: test: the host's interiors \(this.m_testMissing ? "missing" : "as they are") here");
    } else if StrBeginsWith(command, "story moments test") {
      // (test, host) as if the moment list marked our moment.
      let verdict = StrEndsWith(command, " watch") ? 1 : StrEndsWith(command, " play") ? 2 : 0;
      TandemStory.MomentsTest(verdict);
      this.m_lastScan = 0.0;
      TandemNative.Log(s"moments: test verdict \(verdict == 1 ? "watch" : verdict == 2 ? "play" : "off: the list's own")");
    } else if StrBeginsWith(command, "story moments") {
      TandemNative.Log(s"moments: \(TandemStory.MomentsReport(this.TrackedPath()))");
    } else {
      this.Report();
    }
  }

  // (measure) the host's puppet's meshes, each marked when first person
  // hides it as a head part.
  private func Parts() -> Void {
    let puppet = this.m_story.PuppetOf(this.m_story.HostPlayer());
    if !IsDefined(puppet) {
      TandemNative.Log("spectate: no puppet of the host here");
      return;
    }
    let parts = "";
    for component in puppet.GetComponents() {
      if IsDefined(component as IVisualComponent) {
        let name = NameToString(component.GetName());
        parts += s" \(name)\(TandemSpectate.IsHeadPart(name, IsDefined(component as entMorphTargetSkinnedMeshComponent)) ? "*" : "")";
      }
    }
    TandemNative.Log(s"spectate: the host's puppet's meshes (* head, hidden in first person):\(parts)");
  }

  public func Report() -> Void {
    let spectators = "";
    for player in this.m_spectators {
      spectators += s" \(player)";
    }
    TandemNative.Log(s"spectate: on \(TandemStory.SpectateOn()), host moment \(this.m_moment) (reasons \(this.m_reasons), to watch \(TandemStory.SpectateHostWatch())), test \(TandemStory.SpectateTestOn()), in the host's moment \(TandemStory.SpectateShared()), watching \(this.m_watching) (why: \(TandemSpectate.Why(this.m_why))), camera \(this.m_cameraLive ? "the host's" : "ours"), carried \(this.m_followed)\(this.m_carried ? " (in the host's vehicle)" : ""), host's head hidden \(this.m_headHidden), spectators:\(StrLen(spectators) > 0 ? spectators : " none")");
  }
}

// Our V put aside in the host's car as we watch: no car knocks it down (its copy
// did every 5 s all along the ride to Konpeki, told to the others, 2027-01-02).
// job thread safe: it only reads
@wrapMethod(PlayerPuppet)
protected cb func OnCarHitPlayer(evt: ref<OnCarHitPlayer>) -> Bool {
  if TandemSpectate.PutAside(this.GetGame()) {
    return false;
  }
  return wrappedMethod(evt);
}
