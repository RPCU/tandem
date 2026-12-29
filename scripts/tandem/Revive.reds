// Down, revive, respawn (docs/architecture/revive.md "Down and out", milestone 8).
//
// Each game owns its own V's life. In a session with another player our V
// cannot die the engine's way. It asks for an Immortal god-mode override of
// our own, as vanilla keeps a V with Second Heart alive
// (SecondHeartStatListener, final.reds 243476, EnableOverride), but the
// engine takes an override only under the source SecondHeart: ours is
// refused, and V's health runs to its minimum (engine-knowledge §13.224).
// At the floor or the minimum the player state machine
// enters its death state as it does for Second Heart (DeathDecisions, 528038:
// health <= 1.1 %): V collapses with the game's own death animation, camera
// and sounds, its weapons go away (StartDeathEffects, 283766).
//
// Where vanilla then decides between a resurrection and the death screen
// (SetIsResurrectionAllowedBasedOnState, 283786) Second Heart keeps its own
// rule; failing that, our V goes Down (revivable, no bleed-out) or Out (down
// again within 5 minutes of a revive, or a guest's killed outright: the
// host's then dies the game's way, a quest's end of a run), with the
// resurrection allowed but held (DeathDecisionsWithResurrection.ToResurrect,
// 528472) and no death screen. A revive or a respawn lets it go: the game's
// own Second Heart stand-up (ResurrectEvents, 529013) gets V up, at 40 %.
// When no V is up any more the host says the session is lost: the host's V
// dies for real (death screen, checkpoint reload), a guest's waits for the
// host's reload and gets up beside the host's V.
//
// The other side: a remote player's downed puppet is outlined as vanilla's
// cut multiplayer did (RefreshCPOVisionAppearance, 45061); within 2 m our V
// gets the game's interaction prompt ([Hold F] Revive), and holding it for
// 10 s (the HUD's progress bar) sends the revive to that player's game.
//
// Down in a seat, our V stays there (vanilla's dies seated) and is revived
// from beside the car once it has stopped; a wreck puts it out beside the
// car first. Down in deep water (or in a sunken car), it is out at once and
// gets up at a ripperdoc clinic. An out V gets up in a free seat of the
// partner's car, else at the partner's last fit spot on foot, else at
// the nearest ripperdoc our map shows (else our nearest fast travel point)
// (revive.md, "Where a respawn puts you"). Never far away where the
// game would not let that V fast travel (the host's quest locks it, or our
// own game): then up where it lies, out of its seat, at the water's surface.

// A downed partner's puppet: since when, and the workspot it lies in when no
// pose of theirs shows it (`lies`: its pose stream is paused for it).
public class TandemDownBody {
  public let player: Uint32;
  public let since: Float;
  public let spot: ref<TandemSpot>;
  public let lies: Bool;
  // When its stream was last paused.
  public let pausedAt: Float;
  // Since when it lies in ours.
  public let liesAt: Float;
  // Since when its body here is to lie and does not (-1: it lies, or is not to).
  public let standsAt: Float;
  public let standsSaid: Bool;
}

public class TandemRevive {
  private let m_game: GameInstance;
  private let m_system: wref<TandemSystem>;
  private let m_you: Uint32;
  // Our tick's time, less what it stood still for (Follow): all of this class's
  // times are on it. `m_tickAt`, the tick's own as last seen (0: none yet).
  private let m_now: Float;
  private let m_tickAt: Float;
  private let m_stood: Float;

  // ---- our V ----
  // 0 up, 1 down, 2 out (proto::Life), and what the others were told.
  private let m_life: Int32;
  private let m_sent: Bool;
  private let m_sentLife: Int32;
  private let m_sentFlags: Int32;
  private let m_lastSample: Float;
  // Our Immortal god mode is on (in a session with another player).
  private let m_protected: Bool;
  // Invulnerable while down and for a moment after getting up.
  private let m_invulnerable: Bool;
  private let m_graceUntil: Float;
  // We made V invisible to NPC senses (camo may have done it already).
  private let m_madeInvisible: Bool;
  private let m_downAt: Float;
  private let m_revivedAt: Float;
  // Down: what our V sees was logged (WhileDown, 1 s in).
  private let m_viewSaid: Bool;
  // Getting up sooner by a held key (DownHold.reds).
  private let m_downHold: ref<TandemDownHold>;
  // The state machine may resurrect V (a revive or a respawn), and the next
  // resurrection is ours (its health is ours to set).
  private let m_release: Bool;
  private let m_ours: Bool;
  // The real death is under way: nothing more to do.
  private let m_dying: Bool;
  // The session was lost while we were down (guest: waiting for the host).
  private let m_lost: Bool;
  private let m_lossesSeen: Int32;
  private let m_backInSession: Bool;
  // Since the loss, the host's V was seen not up: up again, the host has
  // reloaded. Its reload keeps the session (research §13.349): no welcome
  // comes to us, its V comes back.
  private let m_hostDownSeen: Bool;
  // Since when the host's V is up again after the loss (-1: not yet): our
  // respawn waits for its spot in its new world.
  private let m_hostUpSince: Float;
  // Someone reviving us, since when: the one our bar shows. With more
  // players, everyone reviving us (the bar goes to the next when its
  // reviver stops), and since when.
  private let m_reviver: Uint32;
  private let m_reviverAt: Float;
  // Our V kneels (crouches, the game's own GameplayRestriction.ForceCrouch)
  // while it holds a revive: every game sees it in our poses.
  private let m_kneeling: Bool;
  // Downed partners' puppets on foot (DownedPoses).
  private let m_downBodies: array<ref<TandemDownBody>>;
  private let m_revivers: array<Uint32>;
  // Since when nobody revives our downed V (it went down, the last revive
  // stopped): out after 120 s (TandemReviveRules.GivesUp).
  private let m_quietSince: Float;
  // (test, revive keys) which actions reach us while down (DownKeys.reds).
  private let m_downKeys: ref<TandemDownKeys>;
  // The game's prompts, not drawn while our V is down (DownPrompts.reds).
  private let m_downPrompts: ref<TandemDownPrompts>;
  private let m_downPing: ref<TandemDownPing>;
  // The seconds of it the screen says, and one (CountDown; 0: nothing).
  private let m_downSaid: Int32;
  private let m_reviverStarts: array<Float>;
  // Out: since when the partner we respawn beside has been out of combat.
  private let m_calmSince: Float;
  // Since when nobody else is in the session.
  private let m_aloneSince: Float;
  private let m_lastDrop: Float;
  // Down at the wheel: the car to brake on the next tick (NoteCar).
  private let m_brakeDown: Bool;
  // Up again (GotUp): when to look that nothing of the death state is
  // left (0: nothing to check).
  private let m_upCheckAt: Float;
  // Down in a vehicle (none: on foot): which, the seat, and whether we
  // braked it (our V at the wheel). (test) "revive wreck": taken as wrecked.
  private let m_downCar: EntityID;
  private let m_downSlot: CName;
  private let m_testWreck: Bool;
  // Put out of a seat, then placed (and stood up, for a respawn) once the
  // unmount is through: when, where, facing, and whether to release then.
  private let m_placeAt: Float;
  private let m_placeTo: Vector4;
  private let m_placeYaw: Float;
  private let m_placeRelease: Bool;
  // Our V's speed, from its position (seated or not), sampled 4 times a
  // second: a revive in a moving car waits for it to stop.
  private let m_speed: Float;
  private let m_speedAt: Float;
  // The same exact: a speed is a step over it (a float clock moves by 1/32 s
  // past 262 144 s, an eighth of the quarter second it is measured over).
  private let m_speedExact: Double;
  private let m_speedFrom: Vector4;
  // A revive done while our car moved: whose, since when (it waits).
  private let m_waiting: Uint32;
  private let m_waitingSince: Float;
  // Deep water, looked at twice a second. (test) "revive water N": as if
  // N m under water.
  private let m_lastWater: Float;
  private let m_testDepth: Float;
  // (test) "revive note NAME [french]": the line of a downed V names NAME,
  // in French whatever the game's language; "revive note off": as it is.
  private let m_testNote: String;
  private let m_testNoteFrench: Bool;
  // When the bar last held another message (CountDown).
  private let m_barTaken: Float;
  // (test) "revive out": the next fall is out.
  private let m_testOut: Bool;
  // (test) "god immortal" or "god on": our V stays up, never down (a
  // fight's hits taken without ending it; GodMode.reds).
  private let m_testImmortal: Bool;
  // A respawn into a partner's car: the car, the seat, whose, when (0: once
  // up); the seat it gave us last (for "revive unseat").
  private let m_seatCar: EntityID;
  private let m_seatSlot: CName;
  private let m_seatOwner: Uint32;
  private let m_seatAt: Float;
  private let m_seatedCar: EntityID;
  private let m_seatedSlot: CName;
  // Since when no respawn spot beside the partner is found (-1: not yet).
  private let m_noSpotSince: Float;
  // A respawn far away (a ripperdoc of our map, else a fast travel point of ours):
  // 0 none, 1 the jump due at m_farAt (out of a seat first), 2 jumped, the
  // fast travel's loading screen running (since m_farAt, its end seen at
  // m_farEndedAt). Where, facing (degrees), the point's marker (0: the
  // position), the notice and its name; "nowhere" said once.
  private let m_farStage: Int32;
  private let m_farAt: Float;
  private let m_farEndedAt: Float;
  private let m_farTo: Vector4;
  private let m_farYaw: Float;
  private let m_farMarker: Uint64;
  private let m_farKey: String;
  private let m_farName: String;
  private let m_farSaidNone: Bool;
  // That respawn is a ripperdoc's pin (its floor found once there).
  private let m_farDoc: Bool;
  // (test) "revive nospot": no spot beside a partner fits (as with no
  // navmesh there); "revive nodoc": no ripperdoc on our map.
  private let m_testNoSpot: Bool;
  private let m_testNoDoc: Bool;
  // Leaving is refused (fast travel blocked): where we get up near (W 0:
  // where we lie; set where we lie is no place to stand: deep water, a
  // sunken car) and how it is said. (test) "revive locked": our game's
  // fast travel taken as blocked.
  private let m_nearTo: Vector4;
  private let m_nearHow: String;
  private let m_testLocked: Bool;

  // ---- the others' places (respawn spots, speeds) ----
  // Each partner's last spot on foot fit to get up at (our navmesh, dry,
  // in our city), and its facing (radians), and when it was seen there.
  private let m_footPlayers: array<Uint32>;
  private let m_footSpots: array<Vector4>;
  private let m_footYaws: array<Float>;
  private let m_footAts: array<Float>;
  private let m_lastFoot: Float;
  // Each partner's speed, from its position, 4 times a second.
  private let m_movePlayers: array<Uint32>;
  private let m_moveFrom: array<Vector4>;
  private let m_moveSpeeds: array<Float>;
  private let m_lastMove: Float;
  private let m_lastMoveExact: Double;

  // ---- reviving someone ----
  private let m_listening: Bool;
  // The downed player in reach (the prompt shows), and the one we revive.
  private let m_target: Uint32;
  private let m_holding: Uint32;
  private let m_holdAt: Float;
  private let m_holdHealth: Float;
  // (test) "revive hold": held without a key.
  private let m_testHold: Bool;
  private let m_promptAt: Float;
  private let m_savedVisualizers: VisualizersInfo;
  // The HUD bar: 0 off, 1 our revive of someone, 2 someone reviving us.
  private let m_bar: Int32;
  // Our hold waits while the car the downed V sits in moves; our V kept
  // from the car's own door prompt while it revives someone seated.
  private let m_holdPaused: Bool;
  // Down, seated in a moving car: a reviver's hold waits (CarHolds), and
  // our bar with it; the down tick's last time.
  private let m_barPaused: Bool;
  private let m_downTickAt: Float;
  private let m_lastRevival: Float;
  private let m_carRestricted: Bool;

  // ---- the others ----
  private let m_livesSeen: Int32;
  private let m_known: array<Uint32>;
  private let m_knownLife: array<Int32>;
  private let m_lastMark: Float;

  public static func Of(game: GameInstance) -> ref<TandemRevive> {
    let system = GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemSystem") as TandemSystem;
    return IsDefined(system) ? system.Revive() : null;
  }

  public func Start(game: GameInstance, system: ref<TandemSystem>) -> Void {
    this.m_game = game;
    this.m_system = system;
    this.m_revivedAt = -1000.0;
    this.m_lossesSeen = TandemNative.SessionLosses();
    this.m_livesSeen = -1;
    this.m_downHold = new TandemDownHold();
    this.m_downPing = new TandemDownPing();
  }

  // Another V is up: ours goes down instead of dying.
  public func Protected() -> Bool {
    return this.m_protected;
  }

  // Our V is down or out (no save meanwhile: TandemSystem.IsSavingLocked).
  // Seconds left of our revive of `player` (-1: we are not reviving them):
  // the party HUD's countdown.
  public func HoldLeft(player: Uint32) -> Float {
    return TandemReviveRules.HoldLeft(this.m_holding, player, this.m_now, this.m_holdAt);
  }

  public func IsDown() -> Bool {
    return this.m_life != 0 || this.m_dying;
  }

  // Down, or not yet stood up from it.
  public func HearsNoKeys() -> Bool {
    return TandemReviveRules.Held(this.m_life, this.m_release) || this.m_dying;
  }

  // Our V is down: the phone's key is not the phone's (DownHold.reds).
  public static func HoldsPhone(game: GameInstance) -> Bool {
    let revive = TandemRevive.Of(game);
    return IsDefined(revive) && revive.IsDown();
  }

  // The revive prompt is up, or a revive is under way: the interaction key
  // is ours (Trade.reds keeps its own prompt off meanwhile).
  public func Prompting() -> Bool {
    return this.m_target != 0u || this.m_holding != 0u;
  }

  // We leave the session, or it ends under us, while our V is down or out:
  // it dies the game's normal way (death screen, the last save), so leaving
  // is never a way out of being down. True if it was down.
  public func DieIfDown(why: String) -> Bool {
    let player = GetPlayer(this.m_game);
    if this.m_dying {
      return true;
    }
    // Up, or being stood up right now: nothing to die of.
    if !TandemReviveRules.Held(this.m_life, this.m_release) || !IsDefined(player) {
      if IsDefined(player) {
        TandemNative.Log(s"revive: \(why) with our V up: nothing to do");
      }
      return false;
    }
    TandemNative.Log(s"revive: \(why) with our V \(this.m_life == 1 ? "down" : "out"): it dies");
    this.RealDeath(player);
    return true;
  }

  // The world goes away (another save, the main menu), or the co-op menu
  // leaves the session.
  public func Stop() -> Void {
    this.StopCount();
    this.EndDownPing();
    this.HidePrompt();
    this.HideBar(false);
    let player = GetPlayer(this.m_game);
    if IsDefined(player) {
      if this.m_listening {
        player.UnregisterInputListener(this, n"Choice1");
        player.UnregisterInputListener(this, n"Choice1_Hold");
      }
      // Up, or being stood up: nothing of being down stays on it (a V that
      // is down here dies first, TandemSystem.EndSession).
      if this.m_life == 0 && !this.m_dying {
        this.ClearDown(player, "the session is over");
      }
      this.Unprotect(player);
      this.Vulnerable(player);
      this.KeepFromCar(player, false);
      this.Kneel(player, false);
      this.HoldPrompts();
    }
    for down in this.m_downBodies {
      this.LiesInOurs(down, false);
    }
    ArrayClear(this.m_downBodies);
    this.m_listening = false;
    let none = EntityID.FromHash(0ul);
    this.m_seatCar = none;
    this.m_placeAt = 0.0;
    this.m_waiting = 0u;
    this.m_farStage = 0;
  }

  // ---- the state machine's questions (wraps at the end of this file) ----

  // Our V's health is at the floor our Immortal god mode keeps it at: what
  // DeathDecisions asks of a V with Second Heart.
  public static func AtFloor(owner: wref<GameObject>) -> Bool {
    if !IsDefined(owner) {
      return false;
    }
    let revive = TandemRevive.Of(owner.GetGame());
    if !IsDefined(revive) || !revive.m_protected || revive.m_life != 0 || revive.m_release || revive.m_testImmortal {
      return false;
    }
    let id = owner.GetEntityID();
    let pools = GameInstance.GetStatPoolsSystem(owner.GetGame());
    if !pools.IsStatPoolAdded(Cast<StatsObjectID>(id), gamedataStatPoolType.Health) {
      return false;
    }
    let gods = GameInstance.GetGodModeSystem(owner.GetGame());
    if gods.HasGodMode(id, gameGodModeType.Invulnerable) {
      return false;
    }
    // Kept alive at the floor by the game itself (revive::AtFloor): a
    // quest's Immortal god mode (ours is refused, Second Heart's is
    // vanilla's rule, asked first), or a fist fight, whose blows leave V
    // its last point for the quest to end the fight on.
    let kept = TandemRevive.KeptAlive(owner);
    return TandemReviveRules.AtFloor(pools.GetStatPoolValue(Cast<StatsObjectID>(id), gamedataStatPoolType.Health, true), kept);
  }

  // The game itself keeps our V alive at its floor: a quest's Immortal god
  // mode or a fist fight's last point.
  public static func KeptAlive(owner: wref<GameObject>) -> Bool {
    let gods = GameInstance.GetGodModeSystem(owner.GetGame());
    return gods.HasGodMode(owner.GetEntityID(), gameGodModeType.Immortal) || TandemContests.InFight(owner);
  }

  // (test) "god on" or "god immortal" in a session: our V under our Immortal
  // override stays up, as a solo V in god mode. Only reads.
  public static func TestKeepsUp(owner: wref<GameObject>) -> Bool {
    if !IsDefined(owner) {
      return false;
    }
    let revive = TandemRevive.Of(owner.GetGame());
    return IsDefined(revive) && revive.m_protected && revive.m_testImmortal;
  }

  // (test) A hit on our own V while TestKeepsUp: it must not empty its
  // health (DamageSystem wraps at the end of this file). Only reads.
  public static func TestKeepsHit(hitEvent: ref<gameHitEvent>) -> Bool {
    if !IsDefined(hitEvent) || !IsDefined(hitEvent.target) || !IsDefined(hitEvent.attackData) {
      return false;
    }
    let target = hitEvent.target;
    return target == GetPlayer(target.GetGame()) && TandemRevive.TestKeepsUp(target);
  }

  // Our V is dying and Second Heart does not save it: true if co-op keeps
  // it down (or out) instead of the death screen.
  public static func TakeDeath(owner: wref<GameObject>, forceKilled: Bool) -> Bool {
    if !IsDefined(owner) {
      return false;
    }
    let revive = TandemRevive.Of(owner.GetGame());
    return IsDefined(revive) && revive.OnDeath(owner as PlayerPuppet, forceKilled);
  }

  // The state machine must not resurrect our V yet.
  public static func Holds(owner: wref<GameObject>) -> Bool {
    if !IsDefined(owner) {
      return false;
    }
    // Left a session down: dying, never stood up by the state machine.
    let system = GameInstance.GetScriptableSystemsContainer(owner.GetGame()).Get(n"TandemSystem") as TandemSystem;
    if IsDefined(system) && system.LeftDown() {
      return true;
    }
    let revive = TandemRevive.Of(owner.GetGame());
    return IsDefined(revive) && TandemReviveRules.Held(revive.m_life, revive.m_release);
  }

  // The game's death screen is coming (its 3 s delay) or up: the death
  // state set DisplayDeathMenu (HighLevelTransition
  // .SetIsResurrectionAllowedBasedOnState, final.reds 2.50:283401, or
  // RealDeath here), which only a new load clears. Only reads.
  public static func DeathScreen(owner: ref<GameObject>) -> Bool {
    if !IsDefined(owner) {
      return false;
    }
    let psm = GameInstance.GetBlackboardSystem(owner.GetGame()).GetLocalInstanced(owner.GetEntityID(), GetAllBlackboardDefs().PlayerStateMachine);
    return IsDefined(psm) && psm.GetBool(GetAllBlackboardDefs().PlayerStateMachine.DisplayDeathMenu);
  }

  // Our V lies down or out and is not dying for real: the game's death
  // screen is not coming, so its fade to black must not start either
  // (IsDeathMenuBlocked's wrap, at the end of this file). Only reads.
  public static func KeepsWorld(owner: wref<GameObject>) -> Bool {
    if !IsDefined(owner) {
      return false;
    }
    let system = GameInstance.GetScriptableSystemsContainer(owner.GetGame()).Get(n"TandemSystem") as TandemSystem;
    if IsDefined(system) && system.LeftDown() {
      return false;
    }
    let revive = TandemRevive.Of(owner.GetGame());
    return IsDefined(revive) && TandemReviveRules.KeepsWorld(revive.m_life, revive.m_dying);
  }

  // Our V got up (PlayerPuppet.OnResurrected): from a revive or a respawn
  // (ours), or from Second Heart.
  public static func Resurrected(player: ref<PlayerPuppet>) -> Void {
    let revive = TandemRevive.Of(player.GetGame());
    if IsDefined(revive) {
      revive.GotUp(player);
    }
  }

  // ---- every frame (TandemSystem.Tick) ----

  public func Tick(now: Float, you: Uint32) -> Void {
    this.Follow(now);
    this.m_you = you;
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    if this.m_dying || this.LiesWaiting(player) {
      return;
    }
    this.Listen(player);
    let others = this.Others();
    // Kept while V is down or out, and while it is being stood up (a partner
    // leaving then must not take V's floor away under it).
    this.Protect(player, TandemReviveRules.Protect(ArraySize(others), this.m_life, this.m_release));
    if TandemReviveRules.Due(this.m_upCheckAt, now) {
      this.m_upCheckAt = 0.0;
      this.CheckUp(player);
    }
    if TandemReviveRules.GraceOver(this.m_invulnerable, this.m_life, this.m_graceUntil, now) {
      this.Vulnerable(player);
    }
    this.FollowOthers(player, others);
    this.Track(player, others);
    if TandemReviveRules.Due(this.m_placeAt, now) {
      this.Place(player);
    }
    // Respawned into a partner's car: seated once up.
    if TandemReviveRules.SeatsWhenUp(EntityID.IsDefined(this.m_seatCar), this.m_life, this.m_release) {
      this.SeatWhenUp(player);
    }
    if TandemReviveRules.SampleDue(now, this.m_lastSample) {
      this.m_lastSample = now;
      this.SendOurs(player);
    }
    // The host says no V is up any more.
    let losses = TandemNative.SessionLosses();
    if losses != this.m_lossesSeen {
      this.m_lossesSeen = losses;
      this.Lost(player);
    }
    if TandemReviveRules.Held(this.m_life, this.m_release) {
      this.WhileDown(player, others);
    } else {
      this.Revivals(player, others);
    }
    this.Kneel(player, this.m_holding != 0u);
    this.HoldPrompts();
    this.DownPing();
    this.DownedPoses(others);
  }

  private func Listen(player: ref<PlayerPuppet>) -> Void {
    if !this.m_listening {
      player.RegisterInputListener(this, n"Choice1");
      // The game's own revive prompt is held (Choice1_Hold): its key comes
      // under that name.
      player.RegisterInputListener(this, n"Choice1_Hold");
      this.m_listening = true;
    }
  }

  // A lost line waited for with our V down or out, 20 s at most, then home by
  // our own save: it lies there, safe, no count and no respawn; the welcome says its life again (InSession).
  private func LiesWaiting(player: ref<PlayerPuppet>) -> Bool {
    if !TandemNative.Waiting() || !TandemReviveRules.Held(this.m_life, this.m_release) {
      return false;
    }
    TandemNative.WaitingDown();
    // steps: the wait's length shifts m_downAt on the same clock (DownTimers)
    let dt = this.m_downTickAt > 0.0 ? MaxF(this.m_now - this.m_downTickAt, 0.0) : 0.0;
    this.m_downAt = TandemReviveRules.DownAtWaiting(this.m_downAt, dt, this.m_now);
    this.m_calmSince = -1.0;
    this.m_downTickAt = this.m_now;
    this.Invulnerable(player);
    return true;
  }

  // A pause menu, ours or a partner's, holds the world and our tick with it,
  // not the tick's clock: what a downed V waits for and the holds stand still
  // too (0.5 s: a hitch at most). Under a menu our hold's key was let go
  // unheard: over 2 s, the hold is given up.
  private func Follow(now: Float) -> Void {
    // steps: only half a second and more counts
    let step = this.m_tickAt > 0.0 ? now - this.m_tickAt : 0.0;
    this.m_tickAt = now;
    if step > 0.5 {
      this.m_stood += step;
    }
    this.m_now = now - this.m_stood;
    if step > 2.0 && !this.m_testHold {
      this.CancelHold("the game stood still");
    }
  }

  // Our pause menu opens: a hold ends here, however short the menu (Follow
  // sees over 2 s of it): its key's release is not heard under it.
  public func MenuOpens() -> Void {
    if !this.m_testHold {
      this.CancelHold("our menu opened");
    }
  }

  private func HoldPrompts() -> Void {
    if !IsDefined(this.m_downPrompts) {
      this.m_downPrompts = new TandemDownPrompts();
    }
    this.m_downPrompts.Tick(this.m_game, this.HearsNoKeys());
  }

  // Down or out, a partner up to tell: a tap of the phone's key pings.
  private func DownPing() -> Void {
    let travel = TandemTravel.Of(this.m_game);
    let taken = IsDefined(travel) && travel.KeyTaken();
    this.m_downPing.Tick(this.m_game, this.HearsNoKeys() && !taken && this.UpOthers() > 0 && TandemCommsNative.PingsOn());
  }

  private func EndDownPing() -> Void {
    if IsDefined(this.m_downPing) {
      this.m_downPing.End();
    }
  }

  // Our V kneels at a revive it holds, as the game crouches V (its
  // ForceCrouch restriction, a sniper nest's): seen in our poses by every
  // other game, the hold's own camera low in ours.
  private func Kneel(player: ref<PlayerPuppet>, on: Bool) -> Void {
    if Equals(on, this.m_kneeling) {
      return;
    }
    this.m_kneeling = on;
    if on {
      StatusEffectHelper.ApplyStatusEffect(player, t"GameplayRestriction.ForceCrouch");
    } else {
      StatusEffectHelper.RemoveStatusEffect(player, t"GameplayRestriction.ForceCrouch");
    }
    TandemNative.Log(s"revive: our V \(on ? "kneels at the revive" : "stands up from the revive")");
  }

  // Our V kneels at a revive (no save meanwhile: its crouch is the hold's).
  public func Kneeling() -> Bool {
    return this.m_kneeling;
  }

  // A downed or out partner's puppet on foot that no pose of theirs shows lying
  // lies in a workspot (core revive::DownedPose), its pose stream paused; a
  // downed pose, or the player up, gives it back.
  private func DownedPoses(others: array<Uint32>) -> Void {
    for downedPlayer in others {
      let life = TandemNative.RemoteLife(downedPlayer);
      let down = this.DownBody(downedPlayer, life);
      if IsDefined(down) {
        let want = TandemReviveRules.DownedPose(downedPlayer, life, TDBID.IsValid(TandemNative.RemoteSeatVehicle(downedPlayer)), this.m_now - down.since, down.lies);
        let body = this.PuppetOf(downedPlayer) as ScriptedPuppet;
        this.LiesInOurs(down, want != 0ul);
        if IsDefined(body) {
          // Its hands first (Rearm), half a second at most.
          if want != 0ul && down.spot.state == 0 && this.m_now - down.liesAt < 0.5 && TandemRevive.HandsFull(body) {
            want = 0ul;
          }
          down.spot.Step(this.m_game, body, downedPlayer, want, -1, this.m_now, s"revive: downed puppet \(downedPlayer)");
        }
        this.StandsDown(down, IsDefined(body) && down.lies && down.spot.state != 2);
      }
    }
    // Up again and out of the workspot, or gone: done with it.
    let i = ArraySize(this.m_downBodies) - 1;
    while i >= 0 {
      let down = this.m_downBodies[i];
      let here = ArrayContains(others, down.player);
      if !here || (down.spot.state == 0 && TandemNative.RemoteLife(down.player) == 0) {
        this.LiesInOurs(down, false);
        ArrayErase(this.m_downBodies, i);
      }
      i -= 1;
    }
  }

  // Kept from the moment they went down (none: up).
  private func DownBody(player: Uint32, life: Int32) -> ref<TandemDownBody> {
    for down in this.m_downBodies {
      if down.player == player {
        return down;
      }
    }
    if life == 0 {
      return null;
    }
    let down = new TandemDownBody();
    down.player = player;
    down.since = this.m_now;
    down.spot = new TandemSpot();
    down.standsAt = -1.0;
    ArrayPush(this.m_downBodies, down);
    return down;
  }

  // A body to lie in ours that has not been in it for 8 s (its hands emptied,
  // its player still sliding, the workspot entered: 5 s at most) stands
  // though its player is down.
  private func StandsDown(down: ref<TandemDownBody>, stands: Bool) -> Void {
    if !stands {
      down.standsAt = -1.0;
    } else if down.standsAt < 0.0 {
      down.standsAt = this.m_now;
    } else if !down.standsSaid && this.m_now - down.standsAt >= 8.0 {
      down.standsSaid = true;
      TandemDegraded.Fallback("downed pose", s"\(this.NameOf(down.player)) is down and its puppet would not lie: it stands");
    }
  }

  private static func HandsFull(body: ref<GameObject>) -> Bool {
    return TDBID.IsValid(TandemWeapons.Held(body, t"AttachmentSlots.WeaponRight")) || TDBID.IsValid(TandemWeapons.Held(body, t"AttachmentSlots.WeaponLeft"));
  }

  public func LiesInOurSpot(player: Uint32) -> Bool {
    for down in this.m_downBodies {
      if down.player == player {
        return down.lies;
      }
    }
    return false;
  }

  // Their poses would hold the body as they are: paused while it lies in ours.
  private func LiesInOurs(down: ref<TandemDownBody>, lies: Bool) -> Void {
    if Equals(down.lies, lies) {
      // Paused again once a second: a private scene's or a first-person hold's
      // end (Story.reds, Poses.reds) lets the same pause go.
      if lies && this.m_now - down.pausedAt >= 1.0 {
        down.pausedAt = this.m_now;
        TandemStory.PausePose(down.player, true);
      }
      return;
    }
    down.lies = lies;
    down.pausedAt = this.m_now;
    down.liesAt = this.m_now;
    TandemStory.PausePose(down.player, lies);
    if IsDefined(this.m_system) {
      this.m_system.RearmPlayer(down.player);
    }
    if !lies {
      TandemNative.Log(s"revive: \(this.NameOf(down.player))'s puppet is given back to their poses (life \(TandemNative.RemoteLife(down.player)))");
      return;
    }
    TandemNative.Log(s"revive: \(this.NameOf(down.player))'s puppet lies down in a workspot (\(FloatToStringPrec(this.m_now - down.since, 1)) s down, no pose of theirs shows it)");
  }

  // The session's players changed (TandemSystem.HandleEvents).
  public func InSession() -> Void {
    this.m_backInSession = true;
    // Our Vitals said again: a session joined anew (after a lost one) knows
    // nothing of our V's life (it took a downed V for one up).
    this.m_sent = false;
    // The time between two sessions of one world is no pause of ours (Follow):
    // the 5 minutes after a revive ran.
    this.m_tickAt = 0.0;
  }

  // The session ended under us (the host quit, crashed or was cut off; we
  // were cut off). Whoever we were reviving is gone with it. Down or out
  // ourselves: nobody is left to stand our V up, it dies (as when the last
  // V up leaves), unless everyone was down and we wait for the host's
  // reload (Lost); a host that said goodbye reloads nothing.
  // `reason`: the session's last word (its log line).
  public func SessionEnded(opt reason: String) -> Void {
    this.StopCount();
    this.CancelHold("the session ended");
    this.HidePrompt();
    this.HideBar(false);
    this.ClearRevivers();
    if this.m_lost && TandemRevive.SaidGoodbye(reason) {
      TandemNative.Log(s"revive: the host said goodbye (\(reason)): no reload of its to wait for");
      this.m_lost = false;
    }
    // A lost line waited for (Tick): it stays down as it is; partners who can
    // stand it up are back in a moment, or our own save loads.
    if !this.m_lost && !TandemNative.Waiting() {
      this.DieIfDown("the session ended");
    }
  }

  // The host left on purpose (net_thread.cpp's two words as it does), not a
  // line lost or a crash ("the host is gone"), from which it may be back.
  public static func SaidGoodbye(reason: String) -> Bool {
    return Equals(reason, "left the session") || Equals(reason, "the game closed");
  }

  // ---- our V's protection ----

  private func Protect(player: ref<PlayerPuppet>, want: Bool) -> Void {
    if want && !this.m_protected {
      this.Override(player);
      this.m_protected = true;
      TandemNative.Log("revive: another player is here: our V goes down instead of dying");
    } else if !want && this.m_protected {
      this.Unprotect(player);
      TandemNative.Log("revive: nobody else here: our V is no longer kept from dying (it is up)");
    }
  }

  // Our override's god mode: Immortal. The engine refuses it (an override
  // only under the source SecondHeart, engine-knowledge §13.224), so it
  // changes nothing; a test's god mode is GodMode.reds'.
  private func Override(player: ref<PlayerPuppet>) -> Void {
    GameInstance.GetGodModeSystem(this.m_game).EnableOverride(player.GetEntityID(), gameGodModeType.Immortal, n"tandem_revive");
  }

  private func Unprotect(player: ref<PlayerPuppet>) -> Void {
    if this.m_protected {
      GameInstance.GetGodModeSystem(this.m_game).DisableOverride(player.GetEntityID(), n"tandem_revive");
      this.m_protected = false;
    }
  }

  // The status effect Bloodswell protects V with (final.reds 307839); put
  // on again every second while down, in case it runs out.
  private func Invulnerable(player: ref<PlayerPuppet>) -> Void {
    if !StatusEffectSystem.ObjectHasStatusEffect(player, t"BaseStatusEffect.PlayerInvulnerable") {
      StatusEffectHelper.ApplyStatusEffect(player, t"BaseStatusEffect.PlayerInvulnerable");
    }
    this.m_invulnerable = true;
    this.m_graceUntil = 0.0;
  }

  private func Vulnerable(player: ref<PlayerPuppet>) -> Void {
    if this.m_invulnerable {
      StatusEffectHelper.RemoveStatusEffect(player, t"BaseStatusEffect.PlayerInvulnerable");
      this.m_invulnerable = false;
    }
    this.m_graceUntil = 0.0;
  }

  // ---- going down ----

  // What the death becomes (TandemReviveRules.Fall): nobody up, the host's
  // V dies and a guest's is out; killed outright, the host's V dies (its
  // quest's end of a run) and a guest's is out; else out when down again
  // within 5 minutes of a revive, else down.
  private func OnDeath(player: ref<PlayerPuppet>, forceKilled: Bool) -> Bool {
    if !IsDefined(player) {
      return false;
    }
    let fall = TandemReviveRules.Fall(this.m_protected, this.m_life, this.UpOthers(), TandemNative.IsHost(), this.m_testOut, forceKilled, this.m_now, this.m_revivedAt);
    if fall == 0 {
      return false;
    }
    this.CancelHold("our V went down");
    this.HidePrompt();
    this.KeepFromCar(player, false);
    if fall == 1 {
      // The last V up: the session is lost (the others are told by the
      // host's arbitration), and the host's game dies the game's way. Killed
      // outright with a partner up (a quest's kill, which waits for the
      // death screen and its reload): the same death, the partners stay up
      // and follow the host's world as it loads.
      this.m_life = 2;
      this.SendOurs(player);
      this.Unprotect(player);
      this.m_dying = true;
      this.EndDownPing();
      this.StopCount();
      TandemNative.Log(this.UpOthers() == 0 ? "revive: our V died with nobody up: the session is lost" : "revive: our V (the host's) was killed outright: it dies the game's way (death screen, reload)");
      return false;
    }
    if fall == 3 {
      this.m_testOut = false;
    }
    // A guest's V with nobody up (2) never dies on its own: it waits for
    // the host's reload.
    let whys = ["nobody up", "a test", "killed outright", s"down again \(RoundF(this.m_now - this.m_revivedAt)) s after a revive", "revivable"];
    this.GoDown(player, TandemReviveRules.LifeAfter(fall), whys[fall - 2], fall == 5);
    return true;
  }

  // `again`: down once more within 5 minutes of a revive, so out at once: the
  // notice says that rule, which nothing on screen did.
  private func GoDown(player: ref<PlayerPuppet>, life: Int32, why: String, again: Bool) -> Void {
    this.m_life = life;
    this.m_downAt = this.m_now;
    TandemFight.PartnerForget();
    this.m_quietSince = this.m_now;
    this.m_release = false;
    this.m_ours = false;
    this.m_viewSaid = false;
    this.m_barPaused = false;
    this.m_downTickAt = 0.0;
    this.ClearRevivers();
    this.m_calmSince = -1.0;
    this.m_aloneSince = -1.0;
    this.m_backInSession = false;
    this.Invulnerable(player);
    // NPCs lose a downed V, as they lose a V in the relic's camo; vanilla's
    // multiplayer made an incapacitated V a dead body to their senses.
    if !player.IsInvisible() {
      player.SetInvisible(true);
      this.m_madeInvisible = true;
    }
    player.SetSenseObjectType(gamedataSenseObjectType.Deadbody);
    // The NPCs' threats on us are dropped on the tick (DownTimers, due at
    // once): this may run in our V's state machine job, beside the NPCs'
    // own behaviour jobs that use those trackers.
    this.m_lastDrop = -1.0;
    this.SendOurs(player);
    TandemNative.Log(s"revive: our V is \(life == 1 ? "down" : "out") (\(why))");
    this.m_waiting = 0u;
    this.m_lastWater = -1.0;
    this.m_noSpotSince = -1.0;
    this.m_farStage = 0;
    this.m_farSaidNone = false;
    this.m_nearTo = Vector4(0.0, 0.0, 0.0, 0.0);
    this.NoteCar(player);
    let notice = TandemReviveRules.DownNotice(life, this.UpOthers());
    let keys = ["Revive-Down", "Revive-DownAlone", again ? "Revive-OutAgain" : "Revive-Out", "Revive-AllDown"];
    this.Notice(SimpleMessageType.Negative, keys[notice], notice == 3 ? "" : this.UpNames());
  }

  // The revives of us heard since the last tick, in the order they came.
  private func TakeRevivesOf(player: ref<PlayerPuppet>) -> Void {
    for revive in TandemNative.TakeRevives() {
      this.RevivedBy(player, revive.player, revive.step);
    }
  }

  private func WhileDown(player: ref<PlayerPuppet>, others: array<Uint32>) -> Void {
    this.TakeRevivesOf(player);
    this.ReviversGone(others);
    this.DownTimers(player);
    this.CountDown();
    // On the way to a far respawn: nothing else until we are up there (a
    // partner leaving meanwhile takes nothing from it).
    if this.m_farStage != 0 {
      this.FollowFar(player);
      return;
    }
    // Twice a second: in a car, kept in the seat, out of a wreck; in deep
    // water, out and up at a ripperdoc.
    if TandemReviveRules.WaterDue(this.m_placeAt, this.m_now, this.m_lastWater) {
      this.m_lastWater = this.m_now;
      this.InCar(player);
      this.InWater(player);
    }
    if this.TakeWaiting(player, others) {
      return;
    }
    if this.Alone(player, others) {
      return;
    }
    // Being put out of a seat for a respawn: it stands up once placed.
    if this.m_placeAt > 0.0 {
      return;
    }
    if this.m_lost {
      this.AfterLoss(player);
      return;
    }
    this.MaybeGiveUp(player);
    if this.m_life == 2 {
      this.MaybeRespawn(player, others);
    }
  }

  // Down 120 s with nobody reviving it (a partner who cannot reach it, or is
  // away): out, and up beside a partner by the respawn's rules (no death
  // screen, no reload; revive.md, "Down and out").
  private func MaybeGiveUp(player: ref<PlayerPuppet>) -> Void {
    if !TandemReviveRules.GivesUp(this.m_life, this.BeingRevived(), this.m_now, this.m_quietSince) || this.UpOthers() == 0 {
      return;
    }
    this.m_life = 2;
    this.ClearRevivers();
    this.HideBar(false);
    this.SendOurs(player);
    TandemNative.Log(s"revive: our V is out (down \(RoundF(this.m_now - this.m_quietSince)) s, nobody revived it)");
    this.Notice(SimpleMessageType.Negative, "Revive-Out", this.UpNames());
  }

  // Someone holds a revive of us, or one done waits for our car to stop: the
  // 120 s do not run (they start again when it stops), nor are they said.
  private func BeingRevived() -> Bool {
    return ArraySize(this.m_revivers) > 0 || this.m_waiting != 0u;
  }

  // Down with nobody reviving us: the game's warning bar says how long before
  // we get up by ourselves, and beside whom (DownBar.reds; a revive of us
  // clears it). Not the game's HUD bar: it writes a percentage and plays its
  // loading sound throughout.
  private func CountDown() -> Void {
    let left = TandemReviveRules.DownLeft(this.m_life, this.BeingRevived(), this.UpOthers(), this.m_now, this.m_quietSince);
    if left < 0 {
      this.StopCount();
      return;
    }
    this.HoldUp(left);
    // Another message is being read there ("You are down. NAME can revive
    // you" first): after it, and 1 s for it to fold away (the end of that
    // hides the bar, ours too).
    if TandemDownBar.Taken(this.m_game) {
      this.m_barTaken = this.m_now;
      return;
    }
    if left + 1 == this.m_downSaid || this.m_now - this.m_barTaken < 1.0 {
      return;
    }
    if this.m_downSaid == 0 {
      TandemNative.Log(s"revive: nobody reviving us: \(left) s before we get up beside \(this.UpNames()), said on screen");
    }
    this.m_downSaid = left + 1;
    let named = StrLen(this.m_testNote) > 0;
    TandemDownBar.Say(this.m_game, TandemRevive.DownWords(named ? 1 : this.UpOthers(), named ? this.m_testNote : this.UpNames(), left, this.m_testNoteFrench, this.m_downHold.IsOffered()));
  }

  // The key held to get up sooner: the 120 s are over now (MaybeGiveUp has
  // the rest, as when they run out).
  private func HoldUp(left: Int32) -> Void {
    let travel = TandemTravel.Of(this.m_game);
    let taken = IsDefined(travel) && travel.KeyTaken();
    let offered = TandemDownHoldRules.Offered(this.m_now - this.m_downAt, left, taken);
    let label = this.UpOthers() == 1 ? TandemText.F("Revive-HoldUp", this.UpNames()) : TandemText.Get("Revive-HoldUpAny");
    if this.m_downHold.Tick(GetPlayer(this.m_game), offered, label, this.m_now) {
      TandemNative.Log(s"revive: the key held: up beside \(this.UpNames()) now, \(left) s sooner");
      this.m_quietSince -= Cast<Float>(left);
    }
  }

  // One partner up is named; of several, nobody knows which: "a partner".
  // `hold`: with the key held to get up sooner, which the game's hint draws
  // (dim red at the screen's corner, on the red of a downed view: said here).
  public static func DownWords(up: Int32, name: String, left: Int32, french: Bool, opt hold: Bool) -> String {
    if hold {
      return up == 1 ? TandemText.FF(french, "Revive-UpInHold", name, s"\(left)") : TandemText.FF(french, "Revive-UpInAnyHold", s"\(left)", "");
    }
    return up == 1 ? TandemText.FF(french, "Revive-UpIn", name, s"\(left)") : TandemText.FF(french, "Revive-UpInAny", s"\(left)", "");
  }

  // Up, dying, a revive begun or the session over: nothing left on screen.
  private func StopCount() -> Void {
    if IsDefined(this.m_downHold) {
      this.m_downHold.End();
    }
    if this.m_downSaid != 0 {
      this.m_downSaid = 0;
      TandemDownBar.Clear(this.m_game);
      // It folds away: not raised again under that (CountDown).
      this.m_barTaken = this.m_now;
    }
  }

  // Our reviver vanished (no word from it: it left, crashed, was cut off),
  // or went silent mid-hold (the host's save load began its scripts anew:
  // no stop, no done; TandemReviveRules.ReviverStale).
  private func ReviversGone(others: array<Uint32>) -> Void {
    let r = ArraySize(this.m_revivers) - 1;
    while r >= 0 {
      if !ArrayContains(others, this.m_revivers[r]) {
        TandemNative.Log(s"revive: our reviver (player \(this.m_revivers[r])) is gone");
        this.StopReviver(this.m_revivers[r]);
      } else if TandemReviveRules.ReviverStale(this.m_now, this.m_reviverStarts[r]) {
        TandemNative.Log(s"revive: our reviver (player \(this.m_revivers[r])) said nothing more of its hold in 40 s: reviving us no more");
        this.StopReviver(this.m_revivers[r]);
      }
      r -= 1;
    }
  }

  // The bar of a revive under way, the threats dropped again, the downed
  // view said once.
  private func DownTimers(player: ref<PlayerPuppet>) -> Void {
    // Down at the wheel (NoteCar): the car braked to a stop.
    if this.m_brakeDown {
      this.m_brakeDown = false;
      let car = GameInstance.FindEntityByID(this.m_game, this.m_downCar) as VehicleObject;
      if IsDefined(car) {
        car.ForceBrakesUntilStoppedOrFor(20.0);
      }
    }
    // steps: the pause's length shifts float times (m_reviverAt) on the same clock
    let dt = this.m_downTickAt > 0.0 ? MaxF(this.m_now - this.m_downTickAt, 0.0) : 0.0;
    this.m_downTickAt = this.m_now;
    if this.m_reviver != 0u && this.m_bar == 2 {
      this.FollowReviverPause(player, dt);
      this.SetBar(TandemReviveRules.Progress(this.m_now, this.m_reviverAt));
    }
    if TandemReviveRules.DropDue(this.m_now, this.m_lastDrop) {
      this.m_lastDrop = this.m_now;
      this.DropThreats(player, player);
      this.Invulnerable(player);
      // The death screen's fade, should a state have started it all the
      // same (KeepsWorld holds it off): a downed V sees the world.
      GameObjectEffectHelper.BreakEffectLoopEvent(player, n"dying");
    }
    if TandemReviveRules.ViewDue(this.m_viewSaid, this.m_now, this.m_downAt) {
      this.m_viewSaid = true;
      this.SayView(player);
    }
  }

  // Our car moves under our seated V: our revivers' holds wait, their
  // progress kept (TandemReviveRules.CarHolds, the rule their games read
  // from our seen speed), so our bar and their starts wait as well.
  private func FollowReviverPause(player: ref<PlayerPuppet>, dt: Float) -> Void {
    let held = TandemReviveRules.CarHolds(VehicleComponent.IsMountedToVehicle(this.m_game, player), this.m_speed);
    if held {
      this.m_reviverAt += dt;
      let i = 0;
      while i < ArraySize(this.m_reviverStarts) {
        this.m_reviverStarts[i] += dt;
        i += 1;
      }
      if !this.m_barPaused {
        this.m_barPaused = true;
        this.SetBarBottom(TandemText.Get("Revive-CarMoving"));
        TandemNative.Log(s"revive: \(this.NameOf(this.m_reviver))'s revive of us waits: our car moves (\(this.m_speed) m/s)");
      }
    } else if this.m_barPaused {
      this.m_barPaused = false;
      this.SetBarBottom(TandemText.Get("Revive-StayDown"));
    }
  }

  // A revive done while our car moved: taken once it stops (true: we are
  // up, nothing more this tick).
  private func TakeWaiting(player: ref<PlayerPuppet>, others: array<Uint32>) -> Bool {
    if this.m_waiting != 0u {
      let waiting = TandemReviveRules.WaitingOf(ArrayContains(others, this.m_waiting), this.m_now, this.m_waitingSince, this.m_speed);
      if waiting == 1 {
        TandemNative.Log(s"revive: \(this.NameOf(this.m_waiting))'s waiting revive dropped (gone, or 30 s)");
        let dropped = this.m_waiting;
        this.m_waiting = 0u;
        this.StopReviver(dropped);
        // Nobody reviving us since: the 120 s start again.
        if ArraySize(this.m_revivers) == 0 {
          this.m_quietSince = this.m_now;
        }
      } else if waiting == 2 {
        let reviver = this.m_waiting;
        this.m_waiting = 0u;
        TandemNative.Log("revive: our car has stopped: the waiting revive goes on");
        this.RevivedBy(player, reviver, 2);
        if this.m_life != 1 {
          return true;
        }
      }
    }
    return false;
  }

  // Nobody else in the session (they left, or the host is gone): true.
  private func Alone(player: ref<PlayerPuppet>, others: array<Uint32>) -> Bool {
    if ArraySize(others) == 0 {
      this.m_aloneSince = TandemReviveRules.Started(this.m_aloneSince, this.m_now);
      // Nobody left to revive us: no V is up, ours dies (3 s: a roster in
      // flight). After a lost session the host's reload gets two minutes.
      if TandemReviveRules.AloneDies(this.m_lost, this.m_now, this.m_aloneSince) {
        TandemNative.Log(s"revive: alone and down for \(RoundF(TandemReviveRules.AloneFor(this.m_lost))) s: our V dies");
        this.RealDeath(player);
      }
      return true;
    }
    this.m_aloneSince = -1.0;
    return false;
  }

  // Guest: the host reloaded and we are back in its session (joined again,
  // or its V up again after we saw it down: a load keeps the session): up
  // beside the host's V once it is up and seen, where it stands in its new
  // world (its last spot on foot before the loss is where it died: 5 s for
  // a new one, TandemReviveRules.AfterLossWaits).
  private func AfterLoss(player: ref<PlayerPuppet>) -> Void {
    let hostAt = TandemNative.RemotePosition(1u);
    let hostLife = TandemNative.RemoteLife(1u);
    if hostLife != 0 {
      this.m_hostDownSeen = true;
    }
    if !TandemReviveRules.BackAfterLoss(this.m_backInSession || this.m_hostDownSeen, hostLife, hostAt.W) {
      this.m_hostUpSince = -1.0;
      return;
    }
    // A spot kept after the tick it was first seen up (its first positions
    // of the new world may come after its life).
    this.m_hostUpSince = TandemReviveRules.Started(this.m_hostUpSince, this.m_now);
    let fresh = this.FootAt(1u) > this.m_hostUpSince || this.Seated(1u);
    if TandemReviveRules.AfterLossWaits(fresh, this.m_now, this.m_hostUpSince) {
      return;
    }
    this.Respawn(player, 1u, fresh ? "the host reloaded" : "the host reloaded, its new spot unknown after 5 s");
  }

  // What a downed V sees, for the log (scenarios read it): the game's death
  // camera, where it is over V's feet, and no fade to black.
  private func SayView(player: ref<PlayerPuppet>) -> Void {
    let feet = player.GetWorldPosition();
    let frame = Transform.Create(feet);
    let cameras = GameInstance.GetCameraSystem(this.m_game);
    let height = 0.0;
    let known = IsDefined(cameras) && cameras.GetActiveCameraWorldTransform(frame);
    if known {
      let at = Transform.GetPosition(frame);
      height = at.Z - feet.Z;
    }
    TandemNative.Log(s"revive: downed view: the world stays on screen (the death screen's fade held off), the camera \(known ? s"\(height) m over where V lies" : "unknown")");
  }

  // Someone's revive of our V: started, given up, done (their game ran the
  // 10 s hold within 2 m; we check that they are still beside us).
  private func RevivedBy(player: ref<PlayerPuppet>, reviver: Uint32, step: Int32) -> Void {
    let name = this.NameOf(reviver);
    if this.m_life != 1 {
      TandemNative.Log(s"revive: \(name)'s revive (step \(step)) ignored: we are not down");
      return;
    }
    if step == 0 {
      this.ReviveStarted(reviver, name);
    } else if step == 1 {
      this.ReviveStopped(reviver, name);
    } else if step == 2 {
      this.ReviveDone(player, reviver, name);
    }
  }

  private func ReviveStarted(reviver: Uint32, name: String) -> Void {
    let known = ArrayFindFirst(this.m_revivers, reviver);
    if known >= 0 {
      this.m_reviverStarts[known] = this.m_now;
    } else {
      ArrayPush(this.m_revivers, reviver);
      ArrayPush(this.m_reviverStarts, this.m_now);
    }
    if TandemReviveRules.ShowsStart(this.m_reviver, reviver) {
      this.ShowReviver(reviver, this.m_now);
    }
    TandemNative.Log(s"revive: \(name) is reviving us");
  }

  private func ReviveStopped(reviver: Uint32, name: String) -> Void {
    if ArrayContains(this.m_revivers, reviver) {
      TandemNative.Log(s"revive: \(name) stopped reviving us");
    }
    this.StopReviver(reviver);
    if this.m_waiting == reviver {
      this.m_waiting = 0u;
    }
  }

  // Done on their game: we check that they are still beside us
  // (revive::DoneOf); seated in a car still moving, it waits until it stops.
  private func ReviveDone(player: ref<PlayerPuppet>, reviver: Uint32, name: String) -> Void {
    let at = TandemNative.RemotePosition(reviver);
    let distance = TandemReviveRules.SeenDistance(at.W, Vector4.Distance(Vector4(at.X, at.Y, at.Z, 1.0), player.GetWorldPosition()));
    let done = TandemReviveRules.DoneOf(distance, this.m_speed, VehicleComponent.IsMountedToVehicle(this.m_game, player));
    if done == 0 {
      TandemNative.Log(s"revive: \(name)'s revive refused: \(distance) m away");
      // Its game holds no more (a done is its last word): no longer one
      // reviving us, or our bar stayed on it and our 120 s never ran.
      this.StopReviver(reviver);
      return;
    }
    // Seated in a car still moving: the revive waits until it stops.
    if done == 1 {
      if this.m_waiting != reviver {
        TandemNative.Log(s"revive: \(name)'s revive waits: our car still moves (\(this.m_speed) m/s)");
      }
      this.m_waiting = reviver;
      this.m_waitingSince = this.m_now;
      return;
    }
    this.m_revivedAt = this.m_now;
    this.HideBar(true);
    TandemNative.Log(s"revive: revived by \(name) (\(distance) m away)");
    this.Notice(SimpleMessageType.Neutral, "Revive-RevivedBy", name);
    this.Release(player);
  }

  // Our bar shows `reviver`'s revive, begun at `at`.
  private func ShowReviver(reviver: Uint32, at: Float) -> Void {
    this.m_reviver = reviver;
    this.m_reviverAt = at;
    this.m_barPaused = false;
    this.ShowBar(2, TandemText.F("Revive-RevivingYou", this.NameOf(reviver)), TandemText.Get("Revive-StayDown"));
  }

  // `reviver` stopped (or is gone): the bar goes to whoever else is reviving
  // us, else away.
  private func StopReviver(reviver: Uint32) -> Void {
    let at = ArrayFindFirst(this.m_revivers, reviver);
    if at >= 0 {
      ArrayErase(this.m_revivers, at);
      ArrayErase(this.m_reviverStarts, at);
    }
    if reviver != this.m_reviver {
      return;
    }
    this.m_reviver = 0u;
    if ArraySize(this.m_revivers) > 0 {
      this.ShowReviver(this.m_revivers[0], this.m_reviverStarts[0]);
    } else {
      this.HideBar(false);
      this.m_quietSince = this.m_now;
    }
  }

  private func ClearRevivers() -> Void {
    this.m_reviver = 0u;
    ArrayClear(this.m_revivers);
    ArrayClear(this.m_reviverStarts);
  }

  // Out: up beside a partner once it is out of combat (3 s), or after 30 s
  // if the fight drags on.
  private func MaybeRespawn(player: ref<PlayerPuppet>, others: array<Uint32>) -> Void {
    let lives: array<Int32>;
    let distances: array<Float>;
    for p in others {
      let at = TandemNative.RemotePosition(p);
      ArrayPush(lives, TandemNative.RemoteLife(p));
      ArrayPush(distances, TandemReviveRules.SeenDistance(at.W, Vector4.Distance(Vector4(at.X, at.Y, at.Z, 1.0), player.GetWorldPosition())));
    }
    let nearest = TandemReviveRules.NearestUp(lives, distances);
    if nearest < 0 {
      return;
    }
    let partner = others[nearest];
    let calm = TandemReviveRules.Calm(TandemNative.RemoteVitalsFlags(partner));
    this.m_calmSince = TandemReviveRules.CalmSince(calm, this.m_calmSince, this.m_now);
    let why = TandemReviveRules.RespawnWhy(calm, this.m_now, this.m_calmSince, this.m_downAt);
    let whys = ["", "out of combat", "30 s out"];
    if why != 0 {
      this.Respawn(player, partner, whys[why]);
    }
  }

  // Up again with `partner` (revive.md, "Where a respawn puts you"): in a
  // free seat of the car it drives or rides; else at its last spot on foot
  // (our navmesh, dry, in our city), 1.5 m behind it when that is clear;
  // else beside its stopped car when that is dry ground; never beside a
  // car on the move (10 s for it to stop); else at a ripperdoc (RespawnFar),
  // unless leaving is refused (fast travel blocked): then 10 s for a spot
  // beside it, and up near where we lie (RespawnNear). False: nowhere yet
  // (tried again).
  private func Respawn(player: ref<PlayerPuppet>, partner: Uint32, why: String) -> Bool {
    let name = this.NameOf(partner);
    let none = EntityID.FromHash(0ul);
    let carId = IsDefined(this.m_system) ? this.m_system.SeatedIn(partner) : none;
    let car = EntityID.IsDefined(carId) ? GameInstance.FindEntityByID(this.m_game, carId) as VehicleObject : null;
    if IsDefined(car) {
      if this.RespawnInCar(player, partner, name, why, car, carId) {
        return true;
      }
    }
    let yaw = 0.0;
    let how = "";
    let sunken = IsDefined(car) && this.WaterOver(car.GetWorldPosition(), 1.0) > 0.0;
    let to = this.SpotBeside(player, partner, car, sunken, yaw, how);
    if to.W == 0.0 {
      return this.NoSpot(player, partner, name, why, car, sunken);
    }
    TandemNative.Log(s"revive: respawn beside \(name) (\(why)): \(how)");
    this.Back(player, partner, "Revive-BackBeside");
    this.PutOutTo(player, to, Rad2Deg(yaw), true);
    return true;
  }

  // In the partner's car: where we sit already, or a free seat of it (true:
  // up so).
  private func RespawnInCar(player: ref<PlayerPuppet>, partner: Uint32, name: String, why: String, car: ref<VehicleObject>, carId: EntityID) -> Bool {
    let ours: wref<VehicleObject>;
    if VehicleComponent.GetVehicle(this.m_game, player, ours) && IsDefined(ours) && ours.GetEntityID() == carId {
      TandemNative.Log(s"revive: respawn beside \(name) (\(why)): in its car, where we sit");
      this.Back(player, partner, "Revive-BackBeside");
      this.Release(player);
      return true;
    }
    let slot = TandemVehicles.FreeSlot(this.m_game, car, n"seat_front_right", player.GetEntityID());
    if TandemReviveRules.SeatFits(IsNameValid(slot), VehicleComponent.IsDriverSlot(slot)) {
      TandemNative.Log(s"revive: respawn beside \(name) (\(why)): into a free seat of its car (\(NameToString(slot)))");
      this.m_seatCar = carId;
      this.m_seatSlot = slot;
      this.m_seatOwner = partner;
      this.m_seatAt = 0.0;
      this.Back(player, partner, "Revive-BackInCar");
      // Up where we lie (out of a seat of ours first, beside that car),
      // seated once up.
      if IsDefined(ours) {
        this.PutOutTo(player, TandemVehicles.ExitSpot(this.m_game, ours, player), player.GetWorldYaw(), true);
      } else {
        this.Release(player);
      }
      return true;
    }
    return false;
  }

  // Where to get up beside the partner (revive::SpotOf): at its last spot on
  // foot, or beside its stopped car on dry navmesh; W 0: nowhere.
  private func SpotBeside(player: ref<PlayerPuppet>, partner: Uint32, car: ref<VehicleObject>, sunken: Bool, out yaw: Float, out how: String) -> Vector4 {
    let i = ArrayFindFirst(this.m_footPlayers, partner);
    let to = Vector4(0.0, 0.0, 0.0, 0.0);
    let spot = TandemReviveRules.SpotOf(i >= 0, this.m_testNoSpot, IsDefined(car), this.SpeedOf(partner), sunken);
    if spot == 1 {
      yaw = this.m_footYaws[i];
      to = this.ClearOf(player, this.m_footSpots[i], yaw);
      how = to.W > 1.5 ? "at its last spot on foot, 1.5 m away" : "at its last spot on foot (no clear room beside it)";
      to.W = 1.0;
    } else if spot == 2 {
      // In a car with no free seat, never seen on foot here: beside the
      // car, once it has (nearly) stopped, on dry navmesh.
      let exit = TandemVehicles.ExitSpot(this.m_game, car, player);
      let ground = GameInstance.GetAINavigationSystem(this.m_game).FindPointInSphereForCharacter(exit, 0.5, player);
      if Equals(ground.status, worldNavigationRequestStatus.OK) && this.Dry(ground.point) {
        to = exit;
        yaw = Deg2Rad(car.GetWorldYaw());
        how = "beside its car (no free seat, a stopped car)";
      }
    }
    return to;
  }

  // No spot beside the partner: a car on the move may stop (10 s for it);
  // leaving refused, 10 s for a spot beside the partner (it may step onto
  // ground of ours); then up near where we lie or at a ripperdoc.
  private func NoSpot(player: ref<PlayerPuppet>, partner: Uint32, name: String, why: String, car: ref<VehicleObject>, sunken: Bool) -> Bool {
    let first = this.m_noSpotSince < 0.0;
    this.m_noSpotSince = TandemReviveRules.Started(this.m_noSpotSince, this.m_now);
    let moving = TandemReviveRules.Moving(IsDefined(car), sunken, this.m_testNoSpot, this.SpeedOf(partner));
    let refused = this.LeaveRefused();
    let noSpot = TandemReviveRules.NoSpotOf(moving, StrLen(refused) > 0, this.m_now, this.m_noSpotSince);
    if noSpot == 0 {
      if first {
        TandemNative.Log(s"revive: no spot to get up at beside \(name) yet (\(moving ? "in a moving car with no free seat" : s"fast travel blocked (\(refused))")): 10 s for one");
      }
      return false;
    }
    let wheres = ["a test", "its car under water", "its car still moving after 10 s", "no ground beside its car", "never seen on foot where our world has ground"];
    let where = wheres[TandemReviveRules.NoSpotWhy(this.m_testNoSpot, sunken, moving, IsDefined(car))];
    TandemNative.Log(s"revive: no spot to get up at beside \(name) (\(where))");
    if noSpot == 1 {
      return this.RespawnNear(player, refused, why);
    }
    // (Nowhere far, a map with neither: near too, never left lying.)
    return this.RespawnFar(player, why) || this.RespawnNear(player, "", why);
  }

  // The respawn's notice (and the lost session forgotten).
  private func Back(player: ref<PlayerPuppet>, partner: Uint32, key: String) -> Void {
    this.m_lost = false;
    let travel = TandemTravel.Of(this.m_game);
    if IsDefined(travel) {
      travel.ForgetChosen(); // up again: no wait for the next chosen join
    }
    this.Notice(SimpleMessageType.Neutral, key, this.NameOf(partner));
  }

  // Where to get up at `spot` (its facing `yaw`, radians): 1.5 m behind it
  // when that is on our navmesh, dry and with nothing between, else beside
  // or in front, else the spot itself. W 2: an offset spot; 1: the spot.
  private func ClearOf(player: ref<PlayerPuppet>, spot: Vector4, yaw: Float) -> Vector4 {
    // Radians (interpolation.hpp); the game's forward is +Y turned by yaw:
    // (-sin, cos), so behind is (sin, -cos) and right (cos, sin).
    let s = SinF(yaw);
    let c = CosF(yaw);
    let offsets = [Vector4(s, -c, 0.0, 0.0), Vector4(c, s, 0.0, 0.0), Vector4(-c, -s, 0.0, 0.0), Vector4(-s, c, 0.0, 0.0)];
    let navigation = GameInstance.GetAINavigationSystem(this.m_game);
    let queries = GameInstance.GetSpatialQueriesSystem(this.m_game);
    for offset in offsets {
      let there = Vector4(spot.X + offset.X * 1.5, spot.Y + offset.Y * 1.5, spot.Z, 1.0);
      let ground = navigation.FindPointInSphereForCharacter(there, 0.4, player);
      if Equals(ground.status, worldNavigationRequestStatus.OK) && this.Dry(ground.point) {
        let hit: TraceResult;
        let from = Vector4(spot.X, spot.Y, spot.Z + 1.0, 1.0);
        let to = Vector4(ground.point.X, ground.point.Y, ground.point.Z + 1.0, 1.0);
        if !queries.SyncRaycastByCollisionGroup(from, to, n"Static", hit, true, false) || !TraceResult.IsValid(hit) {
          return Vector4(ground.point.X, ground.point.Y, ground.point.Z, 2.0);
        }
      }
    }
    return Vector4(spot.X, spot.Y, spot.Z, 1.0);
  }

  // Out of a seat first when in one (the game's forced exit), then at `to`
  // facing `yawDegrees` once the unmount is through; stood up then if
  // `release`.
  private func PutOutTo(player: ref<PlayerPuppet>, to: Vector4, yawDegrees: Float, release: Bool) -> Void {
    this.m_placeTo = Vector4(to.X, to.Y, to.Z, 1.0);
    this.m_placeYaw = yawDegrees;
    this.m_placeRelease = release;
    if VehicleComponent.IsMountedToVehicle(this.m_game, player) {
      this.SeatLeft(TandemVehicles.PutOut(this.m_game, player));
      this.m_placeAt = this.m_now + TandemReviveRules.Unmount();
      return;
    }
    this.Place(player);
  }

  // Put out of its seat down: the seat's workspot left and its restriction
  // taken off, as the forced exit a down V never runs (TandemVehicles.PutOut).
  private func SeatLeft(lifted: String) -> Void {
    TandemNative.Log(s"revive: out of the seat's workspot, \(StrLen(lifted) > 0 ? lifted + " taken off" : "no seat restriction on")");
  }

  private func Place(player: ref<PlayerPuppet>) -> Void {
    // A screen over our world is closed first (Screens.reds): asked again
    // next tick.
    if !TandemScreens.FreeToMove(this.m_game, true, "a respawn") {
      this.m_placeAt = MaxF(this.m_now, 0.001);
      return;
    }
    this.m_placeAt = 0.0;
    GameInstance.GetTeleportationFacility(this.m_game).Teleport(player, this.m_placeTo, TandemYawAngles(this.m_placeYaw));
    TandemLanding.Guard(this.m_game, this.m_placeTo, "a respawn", true, 0u);
    if this.m_placeRelease {
      this.m_placeRelease = false;
      this.Release(player);
    }
  }

  // Respawned into a partner's car: half a second after getting up, into
  // the seat it had free (still free, the car still here), else beside it.
  private func SeatWhenUp(player: ref<PlayerPuppet>) -> Void {
    if this.m_seatAt == 0.0 {
      this.m_seatAt = this.m_now + TandemReviveRules.SeatAfter();
      return;
    }
    if this.m_now < this.m_seatAt || !TandemScreens.FreeToMove(this.m_game, true, "a respawn's seat") {
      return;
    }
    let none = EntityID.FromHash(0ul);
    let carId = this.m_seatCar;
    this.m_seatCar = none;
    let car = GameInstance.FindEntityByID(this.m_game, carId) as VehicleObject;
    let name = this.NameOf(this.m_seatOwner);
    if !IsDefined(car) {
      TandemNative.Log(s"revive: \(name)'s car is gone: we stay where we got up");
      return;
    }
    if !TandemVehicles.FreeFor(this.m_game, car, this.m_seatSlot, player.GetEntityID()) {
      let spot = TandemVehicles.ExitSpot(this.m_game, car, player);
      GameInstance.GetTeleportationFacility(this.m_game).Teleport(player, spot, TandemYawAngles(car.GetWorldYaw()));
      TandemNative.Log(s"revive: \(NameToString(this.m_seatSlot)) of \(name)'s car was taken meanwhile: beside it instead");
      return;
    }
    TandemVehicles.Seat(this.m_game, player, car, this.m_seatSlot);
    this.m_seatedCar = carId;
    this.m_seatedSlot = this.m_seatSlot;
    TandemNative.Log(s"revive: seated in \(NameToString(this.m_seatSlot)) of \(name)'s car");
  }

  // ---- down in a car, in deep water ----

  // Going down seated (a car, a bike; not the NCART, not carried along): V
  // stays in its seat in the game's own death state, as vanilla's does (no
  // death exit for a V that is not dead: DeathExitingDecisions, final.reds
  // 551187). At the wheel, the car is braked to a stop.
  private func NoteCar(player: ref<PlayerPuppet>) -> Void {
    let none = EntityID.FromHash(0ul);
    this.m_downCar = none;
    this.m_downSlot = n"None";
    let car: wref<VehicleObject>;
    if !VehicleComponent.GetVehicle(this.m_game, player, car) || !IsDefined(car) || TandemTransit.IsMetro(this.m_game, player, car) {
      return;
    }
    let slot = n"None";
    VehicleComponent.GetMountedSlotName(this.m_game, player, slot);
    this.m_downCar = car.GetEntityID();
    this.m_downSlot = slot;
    let driver = VehicleComponent.IsDriver(this.m_game, player);
    // Braked on the tick (DownTimers), not in the state machine's job.
    this.m_brakeDown = driver;
    TandemNative.Log(s"revive: our V is down in its seat (\(NameToString(slot))\(driver ? ", at the wheel: braking" : ""))");
  }

  // Each tick while down in a seat: out beside the car when it is wrecked,
  // upside down or under water, once it has (nearly) stopped.
  private func InCar(player: ref<PlayerPuppet>) -> Void {
    if !EntityID.IsDefined(this.m_downCar) {
      return;
    }
    let none = EntityID.FromHash(0ul);
    if !VehicleComponent.IsMountedToVehicle(this.m_game, player) {
      TandemNative.Log("revive: our V is no longer in the seat it went down in");
      this.m_downCar = none;
      return;
    }
    let car = GameInstance.FindEntityByID(this.m_game, this.m_downCar) as VehicleObject;
    if !IsDefined(car) {
      return;
    }
    let wrecked = this.m_testWreck || car.IsDestroyed();
    let upsideDown = car.IsVehicleUpsideDown() || car.ComputeIsVehicleUpsideDown();
    let leave = TandemReviveRules.CarOut(wrecked, upsideDown, this.WaterOver(car.GetWorldPosition(), 1.0) > 0.0, this.m_speed);
    if leave == 0 {
      return;
    }
    let whys = ["", "wrecked", "upside down", "under water"];
    let why = whys[leave];
    // Sunk: deep water's rule (out, up at a ripperdoc), out of the seat first.
    if leave == 3 && this.Drowned(player, "a sunken car") {
      this.m_downCar = none;
      return;
    }
    let spot = TandemVehicles.ExitSpot(this.m_game, car, player);
    TandemNative.Log(s"revive: our car is \(why): our V is put out beside it (\(spot.X), \(spot.Y), \(spot.Z))");
    this.m_downCar = none;
    this.m_testWreck = false;
    this.Notice(SimpleMessageType.Neutral, "Revive-OutOfCar");
    this.PutOutTo(player, spot, player.GetWorldYaw(), false);
  }

  // Twice a second while down: in water deeper than V's height (head
  // under, or a floor more than 1.8 m under the surface) nobody reaches
  // it: out at once, up at a ripperdoc (revive.md, "Down in deep water").
  private func InWater(player: ref<PlayerPuppet>) -> Void {
    if VehicleComponent.IsMountedToVehicle(this.m_game, player) {
      return;
    }
    let feet = player.GetWorldPosition();
    let depth = this.WaterOver(feet, 0.0);
    if depth <= 0.0 {
      return;
    }
    let surface = feet.Z + depth;
    if !TandemReviveRules.HeadUnder(depth) && !TandemReviveRules.FloorDeep(this.FloorUnder(feet, surface)) {
      return;
    }
    this.Drowned(player, s"deep water, \(depth) m over its feet");
  }

  // Down where nobody can reach it (deep water, a sunken car): out at once
  // and up at a ripperdoc, unless no other V is up (the session's loss then
  // decides: Lost). Leaving refused (fast travel blocked): out, and up
  // beside a partner as any out V (MaybeRespawn), else at the water's
  // surface over where it lies (out of the car first). True if it goes.
  private func Drowned(player: ref<PlayerPuppet>, where: String) -> Bool {
    if this.m_lost || this.UpOthers() == 0 {
      return false;
    }
    if this.m_nearTo.W > 0.0 {
      return true;
    }
    TandemNative.Log(s"revive: our V is down in \(where): out, no revive there");
    if this.m_life != 2 {
      this.m_life = 2;
      this.ClearRevivers();
      this.HideBar(false);
      this.SendOurs(player);
    }
    let refused = this.LeaveRefused();
    if StrLen(refused) == 0 {
      return this.RespawnFar(player, where);
    }
    TandemNative.Log(s"revive: far respawn refused: fast travel blocked (\(refused)): up beside a partner, else at the surface here");
    let car: wref<VehicleObject>;
    let spot = player.GetWorldPosition();
    this.m_nearHow = "at the water's surface over where we lay";
    if VehicleComponent.GetVehicle(this.m_game, player, car) && IsDefined(car) {
      spot = TandemVehicles.ExitSpot(this.m_game, car, player);
      this.m_nearHow = "out of our sunken car, at the water's surface beside it";
    }
    let depth = this.WaterOver(spot, 0.0);
    this.m_nearTo = Vector4(spot.X, spot.Y, spot.Z + MaxF(depth, 0.0), 1.0);
    return true;
  }

  // ---- leaving allowed: what the game's fast travel says ----

  // Why our V may not leave the area by a far respawn ("": it may): the
  // game would not let it fast travel now. A guest's own story is frozen,
  // so the quest that may lock it is the host's: the host's StoryState
  // says so (kStoryNoFastTravel, "host's quest"); our own game's locks
  // count too ("ours").
  private func LeaveRefused() -> String {
    let story = TandemStorySystem.Get(this.m_game);
    if IsDefined(story) && story.HostNoFastTravel() {
      return "host's quest";
    }
    if this.m_testLocked || StrLen(TandemRevive.TravelLock(this.m_game)) > 0 {
      return "ours";
    }
    return "";
  }

  // What keeps our own game from fast travelling now ("": nothing):
  // vanilla's own tests, a BlockFastTravel status effect on V
  // (FastTravelSystem.RegisterFastTravelPoint, final.reds 50507) and a
  // fast travel lock (IsFastTravelEnabled, 50501), less the locks of a
  // moment that passes (combat, a car, the police: TandemQuestLock).
  // Not IsFastTravelEnabledOnMap (50394): its flag is the fast travel
  // menu open at a terminal (OnEnterFastTravelMenu, 50131).
  public static func TravelLock(game: GameInstance) -> String {
    let player = GetPlayer(game);
    if IsDefined(player) && StatusEffectSystem.ObjectHasStatusEffectWithTag(player, n"BlockFastTravel") {
      return "BlockFastTravel";
    }
    let travel = GameInstance.GetScriptableSystemsContainer(game).Get(n"FastTravelSystem") as FastTravelSystem;
    if !IsDefined(travel) {
      return "";
    }
    let lock = travel.TandemQuestLock();
    return IsNameValid(lock) ? s"lock \(NameToString(lock))" : "";
  }

  // Up near where we lie, never far away (leaving refused, or "": nowhere to
  // go): at the spot
  // Drowned kept, else out of our seat beside the car, else where we lie
  // (at the water's surface if under it). A poor spot: said in words.
  private func RespawnNear(player: ref<PlayerPuppet>, refused: String, why: String) -> Bool {
    if StrLen(refused) > 0 {
      TandemNative.Log(s"revive: far respawn refused: fast travel blocked (\(refused))");
    }
    if Equals(refused, "ours") {
      let lock = this.m_testLocked ? "a test" : TandemRevive.TravelLock(this.m_game);
      TandemNative.Log(s"revive: our game's fast travel: \(lock)");
    }
    let to = player.GetWorldPosition();
    let how = "where we lie";
    let car: wref<VehicleObject>;
    if this.m_nearTo.W > 0.0 {
      to = this.m_nearTo;
      how = this.m_nearHow;
    } else if VehicleComponent.GetVehicle(this.m_game, player, car) && IsDefined(car) {
      to = TandemVehicles.ExitSpot(this.m_game, car, player);
      how = "out of our seat, beside the car";
    }
    let depth = this.WaterOver(to, 0.0);
    if this.m_nearTo.W == 0.0 && depth > 0.0 {
      to.Z += depth;
      how = how + ", at the water's surface";
    }
    this.m_nearTo = Vector4(0.0, 0.0, 0.0, 0.0);
    TandemNative.Log(s"revive: respawn near (\(why)): \(how) (\(to.X), \(to.Y), \(to.Z))");
    this.m_lost = false;
    this.Notice(SimpleMessageType.Neutral, "Revive-StayedNear");
    this.PutOutTo(player, to, player.GetWorldYaw(), true);
    return true;
  }

  // How deep `at` (raised by `up`) is under water, in metres (0: dry):
  // AIScriptUtils.GetWaterLevel (final.reds 158907) answers under water only.
  private func WaterOver(at: Vector4, up: Float) -> Float {
    if this.m_testDepth > 0.0 && up == 0.0 {
      return this.m_testDepth;
    }
    let level = 0.0;
    let probe = Vector4(at.X, at.Y, at.Z + up, 1.0);
    if AIScriptUtils.GetWaterLevel(this.m_game, Vector4.Vector4To3(probe), level) && level > probe.Z {
      return level - at.Z;
    }
    return 0.0;
  }

  // How far the floor (static collision) lies under the water's `surface`
  // at `at` (30 m if none is found).
  private func FloorUnder(at: Vector4, surface: Float) -> Float {
    if this.m_testDepth > 0.0 {
      return this.m_testDepth;
    }
    let hit: TraceResult;
    let from = Vector4(at.X, at.Y, surface, 1.0);
    let to = Vector4(at.X, at.Y, surface - 30.0, 1.0);
    if GameInstance.GetSpatialQueriesSystem(this.m_game).SyncRaycastByCollisionGroup(from, to, n"Static", hit, true, false) && TraceResult.IsValid(hit) {
      return surface - hit.position.Z;
    }
    return 30.0;
  }

  // ---- a far respawn: a ripperdoc of our map, else a fast travel point ----

  // The ripperdoc pin our map shows nearest to `at` (story-coop.md,
  // inventory 9: by the pin's type, ServicePointRipperdocVariant, never a
  // named clinic or a story fact; core revive::FarRipperdoc): null when
  // none, or "revive nodoc". Shown is the pin's phase only: the world map
  // hides a pin by IsActive() for a QuestMappin alone
  // (BaseWorldMapMappinController.UpdateVisibility, 2.51) and draws a
  // service point by its phase (undiscovered: a "?"). IsActive() is
  // logged, not read (it left out 13 of 13 on a level 27 save).
  // A pin's RipperdocLeftOut, as a log says it.
  private static func PinLeftOut(why: Int32) -> String {
    switch why {
      case 0:
        return "shown";
      case 1:
        return "left out: undiscovered";
      case 2:
        return "left out: no phase";
      case 3:
        return "left out: no distance";
    }
    return s"left out (\(why))";
  }

  // A ripperdoc pin's phase (TandemReviveRules.RipperdocPhase): its own is
  // Invalid (5) for every ripperdoc on 2.51 (revive-water 2026-12-21), so a
  // point-of-interest pin's saved state, by its journal hash, first (none
  // for a ripperdoc on 2.51), then its journal entry's state. A debug line
  // per pin says what each source gave.
  private func PinPhase(system: ref<MappinSystem>, journal: ref<JournalManager>, mappin: ref<IMappin>, index: Int32) -> Int32 {
    let own = EnumInt(mappin.GetPhase());
    let poi = mappin as PointOfInterestMappin;
    let hash = IsDefined(poi) ? poi.GetJournalPathHash() : 0u;
    let saved16 = Cast<Uint16>(0);
    let variant16 = Cast<Uint16>(0);
    let savedActive = false;
    let saved = -1;
    if hash != 0u && system.GetPointOfInterestMappinSavedState(hash, saved16, variant16, savedActive) {
      saved = Cast<Int32>(Cast<Uint32>(saved16));
    }
    let entry: wref<JournalEntry> = null;
    if hash != 0u && IsDefined(journal) {
      entry = journal.GetEntry(hash);
    }
    let state = IsDefined(entry) ? EnumInt(journal.GetEntryState(entry)) : -1;
    let phase = TandemReviveRules.RipperdocPhase(own, saved, savedActive, state);
    TandemNative.LogDebug(s"revive: ripperdoc pin \(index) \(mappin.GetClassName()) journal \(hash) entry state \(state), saved phase \(saved) active \(savedActive), own phase \(own), visible \(mappin.IsVisible()), visited \(mappin.IsVisited()): phase \(phase)");
    return phase;
  }

  private func NearestRipperdoc(at: Vector4) -> ref<IMappin> {
    let all: array<ref<IMappin>>;
    let system = GameInstance.GetMappinSystem(this.m_game);
    let journal = GameInstance.GetJournalManager(this.m_game);
    system.GetMappins(gamemappinsMappinTargetType.Map, all);
    let pins: array<ref<IMappin>>;
    let phases: array<Int32>;
    let distances: array<Float>;
    let undiscovered = 0;
    let active = 0;
    for mappin in all {
      if IsDefined(mappin) && Equals(mappin.GetVariant(), gamedataMappinVariant.ServicePointRipperdocVariant) {
        let phase = this.PinPhase(system, journal, mappin, ArraySize(pins));
        let where = mappin.GetWorldPosition();
        let distance = Vector4.Distance(where, at);
        ArrayPush(pins, mappin);
        ArrayPush(phases, phase);
        ArrayPush(distances, distance);
        if phase == 3 {
          undiscovered += 1;
        }
        if mappin.IsActive() {
          active += 1;
        }
        TandemNative.LogDebug(s"revive: ripperdoc pin \(ArraySize(pins) - 1) phase \(phase) at (\(where.X), \(where.Y), \(where.Z)) \(distance) m, active \(mappin.IsActive()): \(TandemRevive.PinLeftOut(TandemReviveRules.RipperdocLeftOut(phase, distance)))");
      }
    }
    let i = TandemReviveRules.FarRipperdoc(phases, distances, this.m_testNoDoc);
    TandemNative.Log(s"revive: \(ArraySize(pins)) ripperdoc pin(s) on our map, \(i >= 0 ? s"the nearest shown \(distances[i]) m away" : "none shown") (\(undiscovered) undiscovered, \(active) active)\(this.m_testNoDoc ? " (a test: none)" : "")");
    return i >= 0 ? pins[i] : null;
  }

  // Our fast travel point (on our world map) nearest to `at`, at any
  // distance; none in a save that has not found one.
  private func NearestPoint(at: Vector4) -> ref<FastTravelPointData> {
    let travel = GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"FastTravelSystem") as FastTravelSystem;
    if !IsDefined(travel) {
      return null;
    }
    let mappins = GameInstance.GetMappinSystem(this.m_game);
    let best: ref<FastTravelPointData>;
    let bestDistance = -1.0;
    for known in travel.GetFastTravelPoints() {
      if IsDefined(known) && known.ShouldShowMappinOnWorldMap() {
        let mappin = mappins.GetMappin(known.mappinID);
        if IsDefined(mappin) {
          let distance = Vector4.Distance(mappin.GetWorldPosition(), at);
          if bestDistance < 0.0 || distance < bestDistance {
            best = known;
            bestDistance = distance;
          }
        }
      }
    }
    return best;
  }

  // Up far away: at the ripperdoc our map shows nearest to where we lie,
  // else at our fast travel point nearest to it. Out of a seat first; then
  // the jump (FollowFar). False: nowhere (tried again).
  private func RespawnFar(player: ref<PlayerPuppet>, why: String) -> Bool {
    let doc = this.NearestRipperdoc(player.GetWorldPosition());
    this.m_farDoc = IsDefined(doc);
    if IsDefined(doc) {
      this.m_farTo = doc.GetWorldPosition();
      this.m_farYaw = player.GetWorldYaw();
      this.m_farMarker = 0ul;
      this.m_farKey = "Revive-AtRipperdoc";
      this.m_farName = doc.GetDisplayName();
      TandemNative.Log(s"revive: respawn at a ripperdoc of our map \(this.m_farName) (\(this.m_farTo.X), \(this.m_farTo.Y), \(this.m_farTo.Z)) (\(why))");
    } else {
      let point = this.NearestPoint(player.GetWorldPosition());
      if !IsDefined(point) {
        if !this.m_farSaidNone {
          this.m_farSaidNone = true;
          TandemNative.Log(s"revive: no ripperdoc on our map and no fast travel point of ours (\(why))");
        }
        return false;
      }
      let mappin = GameInstance.GetMappinSystem(this.m_game).GetMappin(point.mappinID);
      this.m_farTo = IsDefined(mappin) ? mappin.GetWorldPosition() : player.GetWorldPosition();
      this.m_farYaw = player.GetWorldYaw();
      this.m_farMarker = TandemNative.NodeRefHash(point.GetMarkerRef());
      this.m_farKey = "Revive-AtPoint";
      this.m_farName = GetLocalizedText(point.GetPointDisplayName());
      TandemNative.Log(s"revive: respawn at our fast travel point \(this.m_farName) (\(why); no ripperdoc on our map)");
    }
    this.m_farStage = 1;
    this.m_farAt = this.m_now;
    if VehicleComponent.IsMountedToVehicle(this.m_game, player) {
      this.SeatLeft(TandemVehicles.PutOut(this.m_game, player));
      this.m_farAt = this.m_now + TandemReviveRules.Unmount();
    }
    return true;
  }

  // The jump the way a fast travel makes it (Travel.reds TravelToMarker;
  // FastTravelSystem.PerformFastTravel, final.reds 50415): the fast
  // travel's loading screen asked for, the teleport (to the point's marker,
  // or the ripperdoc's pin), the UI told, the world rebuilt around us. Its end
  // flag is cleared first so that its next true is this travel's. Up once
  // it has ended and the world has run 1.5 s behind it (as FollowTrip
  // waits), else after 30 s.
  private func FollowFar(player: ref<PlayerPuppet>) -> Void {
    let board = GameInstance.GetBlackboardSystem(this.m_game).Get(GetAllBlackboardDefs().FastTRavelSystem);
    if this.m_farStage == 1 {
      // A screen over our world is closed first (Screens.reds): its loading
      // screen would hide it unclosed.
      if this.m_now < this.m_farAt || !TandemScreens.FreeToMove(this.m_game, true, "a far respawn") {
        return;
      }
      if IsDefined(board) {
        board.SetBool(GetAllBlackboardDefs().FastTRavelSystem.FastTravelLoadingScreenFinished, false);
      }
      let next = new inkSetNextLoadingScreenEvent();
      next.SetNextLoadingScreenType(inkLoadingScreenType.FastTravel);
      GameInstance.GetUISystem(this.m_game).QueueEvent(next);
      player.GetFPPCameraComponent().ResetPitch();
      TandemSync.WorldRebuilt(2);
      let teleport = GameInstance.GetTeleportationFacility(this.m_game);
      if this.m_farMarker != 0ul {
        teleport.TeleportToNode(player, TandemNative.NodeRefOf(this.m_farMarker));
      } else {
        teleport.Teleport(player, this.m_farTo, TandemYawAngles(this.m_farYaw));
        // The loading screen does not wait for the ground (Landing.reds).
        TandemLanding.Guard(this.m_game, this.m_farTo, "a far respawn", true, 0u);
      }
      GameInstance.GetUISystem(this.m_game).NotifyFastTravelStart();
      this.m_farStage = 2;
      this.m_farAt = this.m_now;
      this.m_farEndedAt = -1.0;
      TandemNative.Log(s"revive: on the way, the fast travel's loading screen (\(this.m_farTo.X), \(this.m_farTo.Y), \(this.m_farTo.Z))");
      return;
    }
    if this.m_farEndedAt < 0.0 && IsDefined(board) && board.GetBool(GetAllBlackboardDefs().FastTRavelSystem.FastTravelLoadingScreenFinished) {
      this.m_farEndedAt = this.m_now;
    }
    let up = TandemReviveRules.FarUp(this.m_farEndedAt, this.m_now, this.m_farAt);
    if up == 0 {
      return;
    }
    TandemNative.Log(up == 1 ? "revive: there, the loading screen ended" : "revive: there? no end of the loading screen in 30 s");
    if this.m_farDoc {
      this.FloorAtPin(player);
    }
    this.m_farStage = 0;
    this.m_lost = false;
    this.Notice(SimpleMessageType.Neutral, this.m_farKey, this.m_farName);
    this.Release(player);
  }

  // A ripperdoc pin's place is where the map draws it (a door, a sign):
  // once its world is loaded, our V stands on the navmesh's nearest point
  // within 3 m (to measure in game: whether the pin's place is a floor).
  // None: it stays where the pin is, said.
  private func FloorAtPin(player: ref<PlayerPuppet>) -> Void {
    let at = player.GetWorldPosition();
    let ground = GameInstance.GetAINavigationSystem(this.m_game).FindPointInSphereForCharacter(at, 3.0, player);
    if NotEquals(ground.status, worldNavigationRequestStatus.OK) {
      TandemNative.Log("revive: no navmesh within 3 m of the ripperdoc's pin: up where the pin is");
      return;
    }
    let spot = Vector4(ground.point.X, ground.point.Y, ground.point.Z, 1.0);
    let moved = Vector4.Distance(spot, at);
    if moved > 0.3 && !TandemScreens.FreeToMove(this.m_game, false, "the step onto the ripperdoc's floor") {
      TandemNative.Log("revive: a screen over our world: up where the ripperdoc's pin is");
      return;
    }
    if moved > 0.3 {
      GameInstance.GetTeleportationFacility(this.m_game).Teleport(player, spot, TandemYawAngles(player.GetWorldYaw()));
    }
    TandemNative.Log(s"revive: on the ripperdoc's floor, \(moved) m from its pin");
  }

  // Not under water (half a metre of it at most).
  private func Dry(at: Vector4) -> Bool {
    let level = 0.0;
    let probe = Vector4(at.X, at.Y, at.Z + 0.2, 1.0);
    return !AIScriptUtils.GetWaterLevel(this.m_game, Vector4.Vector4To3(probe), level) || level - at.Z < 0.5;
  }

  // ---- speeds and spots (4 and 2 times a second) ----

  private func Track(player: ref<PlayerPuppet>, others: array<Uint32>) -> Void {
    if TandemReviveRules.SpeedDue(this.m_now, this.m_speedAt) {
      let here = player.GetWorldPosition();
      let exact = TandemClock.RealSeconds(this.m_game);
      let dt = TandemClock.Between(this.m_speedExact, exact);
      this.m_speedExact = exact;
      this.m_speed = TandemReviveRules.Speed(Vector4.Distance(here, this.m_speedFrom), dt, this.m_speedAt > 0.0, true);
      this.m_speedFrom = here;
      this.m_speedAt = this.m_now;
    }
    if TandemReviveRules.SpeedDue(this.m_now, this.m_lastMove) {
      let exact = TandemClock.RealSeconds(this.m_game);
      let dt = TandemClock.Between(this.m_lastMoveExact, exact);
      this.m_lastMoveExact = exact;
      this.m_lastMove = this.m_now;
      for p in others {
        let at = TandemNative.RemotePosition(p);
        let i = ArrayFindFirst(this.m_movePlayers, p);
        if i < 0 {
          ArrayPush(this.m_movePlayers, p);
          ArrayPush(this.m_moveFrom, at);
          ArrayPush(this.m_moveSpeeds, 0.0);
        } else {
          let from = this.m_moveFrom[i];
          this.m_moveSpeeds[i] = TandemReviveRules.Speed(Vector4.Distance(Vector4(at.X, at.Y, at.Z, 1.0), Vector4(from.X, from.Y, from.Z, 1.0)), dt, at.W > 0.0, from.W > 0.0);
          this.m_moveFrom[i] = at;
        }
      }
    }
    if TandemReviveRules.FootDue(this.m_now, this.m_lastFoot) {
      this.m_lastFoot = this.m_now;
      for p in others {
        this.TrackFoot(player, p);
      }
    }
  }

  // A partner's spot now, kept when it is fit to get up at: up, on foot on
  // the ground (no seat, no ride, not swimming, climbing or in the air), in
  // our city (not elsewhere), on our navmesh (an interior our world lacks
  // has none here) and dry.
  private func TrackFoot(player: ref<PlayerPuppet>, p: Uint32) -> Void {
    let at = TandemNative.RemotePosition(p);
    if !TandemReviveRules.FootFit(at.W > 0.0, TandemNative.RemoteLife(p), TandemRemoteView.Seated(p), TandemNative.RemoteTransitKind(p), TandemNative.RemotePlacement(p), TandemElsewhere.IsElsewhere(this.m_game, p), TandemElsewhere.BodyHidden(this.m_game, p)) {
      return;
    }
    let ground = GameInstance.GetAINavigationSystem(this.m_game).FindPointInSphereForCharacter(Vector4(at.X, at.Y, at.Z, 1.0), 0.5, player);
    if NotEquals(ground.status, worldNavigationRequestStatus.OK) || !this.Dry(ground.point) {
      return;
    }
    let spot = Vector4(ground.point.X, ground.point.Y, ground.point.Z, 1.0);
    let i = ArrayFindFirst(this.m_footPlayers, p);
    if i < 0 {
      ArrayPush(this.m_footPlayers, p);
      ArrayPush(this.m_footSpots, spot);
      ArrayPush(this.m_footYaws, TandemNative.RemoteYaw(p));
      ArrayPush(this.m_footAts, this.m_now);
    } else {
      this.m_footSpots[i] = spot;
      this.m_footYaws[i] = TandemNative.RemoteYaw(p);
      this.m_footAts[i] = this.m_now;
    }
  }

  // When a partner's spot on foot was last kept (-1: never).
  private func FootAt(p: Uint32) -> Float {
    let i = ArrayFindFirst(this.m_footPlayers, p);
    return i >= 0 ? this.m_footAts[i] : -1.0;
  }

  // A partner's speed (m/s), from its position.
  private func SpeedOf(p: Uint32) -> Float {
    let i = ArrayFindFirst(this.m_movePlayers, p);
    return i >= 0 ? this.m_moveSpeeds[i] : 0.0;
  }

  // The downed partner sits in a vehicle.
  private func Seated(p: Uint32) -> Bool {
    return TandemRemoteView.Seated(p);
  }

  // Our camera looks at `body` (within 60 degrees, level): a seated V is
  // revived through the door one faces.
  private func Facing(body: ref<GameObject>, here: Vector4) -> Bool {
    let forward = GameInstance.GetCameraSystem(this.m_game).GetActiveCameraForward();
    let to = body.GetWorldPosition() - here;
    let flatForward = Vector4.Normalize(Vector4(forward.X, forward.Y, 0.0, 0.0));
    let flatTo = Vector4.Normalize(Vector4(to.X, to.Y, 0.0, 0.0));
    return TandemReviveRules.Faces(Vector4.Dot(flatForward, flatTo));
  }

  // Reviving a seated V: the car's own door prompt (the same key) kept off
  // with the game's restriction a V riding along wears.
  private func KeepFromCar(player: ref<PlayerPuppet>, want: Bool) -> Void {
    if Equals(want, this.m_carRestricted) {
      return;
    }
    this.m_carRestricted = want;
    if want {
      StatusEffectHelper.ApplyStatusEffect(player, t"GameplayRestriction.VehicleNoInteraction");
    } else {
      StatusEffectHelper.RemoveStatusEffect(player, t"GameplayRestriction.VehicleNoInteraction");
    }
  }

  // That restriction is on our V (no save meanwhile: TandemSystem.HoldsOurV).
  public func KeepsOffCar() -> Bool {
    return this.m_carRestricted;
  }

  // Let the state machine stand V up (ResurrectEvents), as the others see.
  private func Release(player: ref<PlayerPuppet>) -> Void {
    this.m_release = true;
    this.m_ours = true;
    this.m_life = 0;
    this.StopCount();
    this.ClearRevivers();
    this.SendOurs(player);
  }

  private func GotUp(player: ref<PlayerPuppet>) -> Void {
    let pools = GameInstance.GetStatPoolsSystem(this.m_game);
    let id = Cast<StatsObjectID>(player.GetEntityID());
    // A boss grab's effects first: Cerberus's Health x0 left a V up with no
    // health at all (boss-cerberus 2026-12-21).
    let shed = TandemGrabs.ShedVictimEffects(player);
    if shed > 0 {
      TandemNative.Log(s"revive: \(shed) boss grab effect(s) off our V as it gets up");
    }
    // Ours at 40 %; Second Heart in co-op at 20 %, vanilla's multiplayer
    // rule (OnResurrected, 45084).
    let health = TandemReviveRules.UpHealth(this.m_ours, this.m_protected);
    if health > 0.0 {
      pools.RequestSettingStatPoolValue(id, gamedataStatPoolType.Health, health, null, true);
      TandemNative.Log(this.m_ours ? "revive: our V is up at 40 %" : "revive: Second Heart got our V up, at 20 % (co-op rule)");
    }
    this.ClearDown(player, "up");
    // A moment to get one's bearings before the next bullet.
    if this.m_invulnerable {
      this.m_graceUntil = this.m_now + TandemReviveRules.Grace();
    }
    this.m_upCheckAt = this.m_now + TandemReviveRules.UpCheck();
  }

  // Up: the one place every trace of being down, out or dying goes. Our
  // life, the hold on the state machine, a death after leaving the session
  // (TandemSystem.LeftDown, which also locked saving), the HUD bar, NPC
  // senses, and the death state's screen effect.
  private func ClearDown(player: ref<PlayerPuppet>, why: String) -> Void {
    let was = TandemReviveRules.WasDown(this.m_life, this.m_release, this.m_dying, this.m_lost);
    this.m_life = 0;
    this.StopCount();
    this.m_release = false;
    this.m_ours = false;
    this.m_dying = false;
    this.m_lost = false;
    this.ClearRevivers();
    this.m_calmSince = -1.0;
    this.m_aloneSince = -1.0;
    let none = EntityID.FromHash(0ul);
    this.m_downCar = none;
    this.m_waiting = 0u;
    this.m_testWreck = false;
    this.m_farStage = 0;
    this.m_noSpotSince = -1.0;
    this.m_nearTo = Vector4(0.0, 0.0, 0.0, 0.0);
    this.HideBar(false);
    if IsDefined(this.m_system) {
      this.m_system.ClearLeftDown();
    }
    if this.m_madeInvisible {
      player.SetInvisible(false);
      this.m_madeInvisible = false;
    }
    player.SetSenseObjectType(gamedataSenseObjectType.Player);
    // The death state's own effect (DeathEvents, final.reds 527775): its
    // exit stops it, but never twice is harmless.
    GameObjectEffectHelper.BreakEffectLoopEvent(player, n"dying");
    this.TakeOffDeath(player);
    this.SendOurs(player);
    TandemFight.PartnerForget();
    if was {
      TandemNative.Log(s"revive: our V is up, nothing of being down left (\(why))");
    }
  }

  // What the game's death put on our V (PlayerPuppet.OnDeath's wrap at the
  // end of this file), off again: the menus and the phone as they were when
  // it went down, a stack the save or a quest held before kept.
  private func TakeOffDeath(player: ref<PlayerPuppet>) -> Void {
    let seen = player.m_tandemDeathSeen;
    if !seen {
      return;
    }
    player.m_tandemDeathSeen = false;
    let menusNow = TandemRevive.Stacks(player, t"GameplayRestriction.BlockAllMenu");
    let phonesNow = TandemRevive.Stacks(player, t"GameplayRestriction.NoPhone");
    let menus = TandemReviveRules.StacksOff(seen, player.m_tandemDeathMenus, menusNow);
    let phones = TandemReviveRules.StacksOff(seen, player.m_tandemDeathPhones, phonesNow);
    let effects = GameInstance.GetStatusEffectSystem(this.m_game);
    if menus > 0u {
      effects.RemoveStatusEffect(player.GetEntityID(), t"GameplayRestriction.BlockAllMenu", menus);
    }
    if phones > 0u {
      effects.RemoveStatusEffect(player.GetEntityID(), t"GameplayRestriction.NoPhone", phones);
    }
    let view = TandemReviveRules.PhoneViewBack(seen, player.m_tandemDeathPhoneView, TandemRevive.PhoneView(this.m_game));
    if view >= 0 {
      TandemRevive.SetPhoneView(this.m_game, view);
    }
    TandemNative.Log(s"revive: what our death put on taken off: BlockAllMenu \(menus) of \(menusNow) (\(player.m_tandemDeathMenus) before), NoPhone \(phones) of \(phonesNow) (\(player.m_tandemDeathPhones) before), the phone \(view >= 0 ? "no longer hidden" : "left as it was")");
  }

  // Stacks of a status effect on our V (0: none).
  public static func Stacks(player: ref<PlayerPuppet>, effect: TweakDBID) -> Uint32 {
    let applied = StatusEffectHelper.GetStatusEffectByID(player, effect);
    return IsDefined(applied) ? applied.GetStackCount() : 0u;
  }

  // The phone's visibility (worlduiEntryVisibility: 0 by tier, 1 forced
  // shown, 2 forced hidden), as PlayerPuppet.ForceClosePhone writes it
  // (final.reds 2.50:49570) and the phone system reads it (:230480).
  public static func PhoneView(game: GameInstance) -> Int32 {
    let board = GameInstance.GetBlackboardSystem(game).Get(GetAllBlackboardDefs().UI_ComDevice);
    if !IsDefined(board) {
      return 0;
    }
    return EnumInt(FromVariant<worlduiEntryVisibility>(board.GetVariant(GetAllBlackboardDefs().UI_ComDevice.PhoneVisibility)));
  }

  public static func SetPhoneView(game: GameInstance, view: Int32) -> Void {
    let board = GameInstance.GetBlackboardSystem(game).Get(GetAllBlackboardDefs().UI_ComDevice);
    if IsDefined(board) {
      board.SetVariant(GetAllBlackboardDefs().UI_ComDevice.PhoneVisibility, ToVariant(IntEnum<worlduiEntryVisibility>(view)), true);
    }
  }

  // (test) "test query restrictions": what blocks our V's menus and phone.
  public static func Restrictions(game: GameInstance) -> String {
    let player = GetPlayer(game);
    if !IsDefined(player) {
      return "none";
    }
    return s"BlockAllMenu \(TandemRevive.Stacks(player, t"GameplayRestriction.BlockAllMenu")), NoPhone \(TandemRevive.Stacks(player, t"GameplayRestriction.NoPhone")), phone view \(TandemRevive.PhoneView(game))";
  }

  // Two seconds after getting up the player state machine must be past its
  // death state (ExplorationEvents.OnEnter, final.reds 525154: vitals 0, the
  // death sound state ended). If it still says dead, do what that state does
  // for the screen and the sound.
  private func CheckUp(player: ref<PlayerPuppet>) -> Void {
    if this.m_life != 0 {
      return;
    }
    let psm = GameInstance.GetBlackboardSystem(this.m_game).GetLocalInstanced(player.GetEntityID(), GetAllBlackboardDefs().PlayerStateMachine);
    let vitals = IsDefined(psm) ? psm.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Vitals) : 0;
    if vitals == 0 {
      TandemNative.Log("revive: up: the state machine is past its death state");
      return;
    }
    TandemNative.Log(s"revive: up, but the state machine still says vitals \(vitals): its death effects ended by hand");
    TandemDegraded.Fallback("revive ended by hand", s"up, but the state machine still says vitals \(vitals): its death effects ended by hand");
    psm.SetInt(GetAllBlackboardDefs().PlayerStateMachine.Vitals, 0);
    GameObjectEffectHelper.BreakEffectLoopEvent(player, n"dying");
    GameInstance.GetAudioSystem(this.m_game).Play(n"global_death_exit");
  }

  // The host says no V is up any more. The revives of us heard before it
  // come first: the host sends a reviver's stop (its away) or a revive done
  // ahead of the loss, and a loss read first killed our V and then ignored
  // them (vanish-down, 2026-12-20).
  private func Lost(player: ref<PlayerPuppet>) -> Void {
    if TandemReviveRules.Held(this.m_life, this.m_release) {
      this.TakeRevivesOf(player);
    }
    TandemNative.Log(s"revive: the session is lost (our V \(this.m_life == 0 ? "up" : "down"))");
    if this.m_life == 0 {
      return;
    }
    if TandemNative.IsHost() {
      this.RealDeath(player);
    } else {
      this.m_lost = true;
      this.m_backInSession = false;
      this.m_hostDownSeen = false;
      this.m_hostUpSince = -1.0;
      this.Notice(SimpleMessageType.Negative, "Revive-WaitHost", this.NameOf(1u));
    }
  }

  // The game's own death from where V lies: the death screen, a reload.
  private func RealDeath(player: ref<PlayerPuppet>) -> Void {
    this.StopCount();
    // Held off while V lay down (KeepsWorld): the game's fade into its
    // death screen, as DeathEvents.OnEnter starts it.
    if this.m_life != 0 && !this.m_dying {
      GameObjectEffectHelper.StartEffectEvent(player, n"dying", false, null);
    }
    this.m_dying = true;
    this.EndDownPing();
    this.m_life = 2;
    this.SendOurs(player);
    this.Vulnerable(player);
    this.Unprotect(player);
    this.HideBar(false);
    let psm = GameInstance.GetBlackboardSystem(this.m_game).GetLocalInstanced(player.GetEntityID(), GetAllBlackboardDefs().PlayerStateMachine);
    if IsDefined(psm) {
      psm.SetBool(GetAllBlackboardDefs().PlayerStateMachine.DisplayDeathMenu, true);
    }
    GameInstance.GetStatPoolsSystem(this.m_game).RequestSettingStatPoolValueIgnoreChangeMode(Cast<StatsObjectID>(player.GetEntityID()), gamedataStatPoolType.Health, 0.0, null);
    TandemNative.Log("revive: our V dies: death screen");
  }

  // NPCs that had `target` as a threat let it go (vanilla drops a V from
  // its hostile NPCs' trackers the same way when the relic's camo blocks).
  private func DropThreats(player: ref<PlayerPuppet>, target: ref<GameObject>) -> Void {
    if !IsDefined(target) {
      return;
    }
    for npc in player.GetNPCsAroundObject(60.0) {
      let tracker = npc.GetTargetTrackerComponent();
      let threat: TrackedLocation;
      if IsDefined(tracker) && tracker.ThreatFromEntity(target, threat) {
        tracker.DeactivateThreat(target);
      }
    }
  }

  // Our V's life and whether it fights, to the others when it changes.
  private func SendOurs(player: ref<PlayerPuppet>) -> Void {
    if this.m_you == 0u {
      return;
    }
    let flags = TandemReviveRules.VitalsFlags(player.IsInCombat(), this.m_life);
    if !TandemReviveRules.SendVitals(this.m_sent, this.m_life, flags, this.m_sentLife, this.m_sentFlags) {
      return;
    }
    TandemNative.SendVitals(this.m_life, flags);
    this.m_sent = true;
    this.m_sentLife = this.m_life;
    this.m_sentFlags = flags;
  }

  // ---- reviving a downed partner ----

  // Not from another world (Elsewhere.reds): our V is not here. Nor under a
  // menu that leaves the world running (the hub).
  private func AbleToRevive(player: ref<PlayerPuppet>) -> Bool {
    let able = TandemReviveRules.Able(this.m_life, this.m_you, VehicleComponent.IsMountedToVehicle(this.m_game, player), TandemElsewhere.Inside(this.m_game));
    return able && (this.m_testHold || !TandemDialogue.MenuOpen(this.m_game));
  }

  private func Revivals(player: ref<PlayerPuppet>, others: array<Uint32>) -> Void {
    // Revives of us that came too late to matter.
    TandemNative.TakeRevives();
    let able = this.AbleToRevive(player);
    let dt = TandemReviveRules.Dt(this.m_now, this.m_lastRevival);
    this.m_lastRevival = this.m_now;
    let nearest = 0u;
    let prompts = IsDefined(this.m_system) ? this.m_system.Prompts() : null;
    if able {
      nearest = this.NearestDowned(player, others, prompts);
    }
    // The key on the game's own prompt.
    let pressed = IsDefined(prompts) ? prompts.TakePress(TandemPromptKind.Revive()) : 0u;
    if TandemReviveRules.PressStarts(pressed, able, this.m_holding, TandemNative.RemoteLife(pressed)) {
      this.PressedOn(pressed, prompts);
    }
    if this.m_holding != 0u {
      this.HoldOn(player, able, dt);
      this.KeepFromCar(player, this.m_holding != 0u && this.Seated(this.m_holding));
      return;
    }
    if nearest != 0u {
      if TandemReviveRules.PromptAgain(nearest, this.m_target, this.m_now, this.m_promptAt) {
        this.ShowPrompt(nearest);
      }
    } else {
      this.HidePrompt();
    }
    this.KeepFromCar(player, this.m_target != 0u && this.Seated(this.m_target));
  }

  // The downed partner we would revive with our drawn prompt (0: none): a
  // body lying in the open gets the game's own prompt instead.
  private func NearestDowned(player: ref<PlayerPuppet>, others: array<Uint32>, prompts: ref<TandemPrompts>) -> Uint32 {
    let here = player.GetWorldPosition();
    let nearest = 0u;
    let best = -1.0;
    let text = TandemText.Get("Revive-Prompt");
    for p in others {
      let body = this.PuppetOf(p);
      // A downed V whose body the scene took out of sight is not here
      // to revive; one left sitting or lying is. One seated in a car is
      // revived from beside it, through the door we face, once the car
      // has stopped.
      if TandemReviveRules.Revivable(TandemNative.RemoteLife(p), IsDefined(body), TandemElsewhere.BodyHidden(this.m_game, p)) {
        let seated = this.Seated(p);
        if TandemReviveRules.GamePrompt(seated, this.m_holding, IsDefined(prompts)) && prompts.OfferOn(TandemPromptKind.Revive(), p, body, true, this.NameOf(p), text) {
          // Lying in the open: the game's own prompt on the body
          // (Prompts.reds: its range, its look-at). One in a seat keeps
          // the rules below, and the prompt we draw.
        } else {
          let d = Vector4.Distance(body.GetWorldPosition(), here);
          // Within 2 m on foot; seated, within 2.5 m, facing it, its car stopped.
          let facing = seated && this.Facing(body, here);
          if TandemReviveRules.Closer(d, best, seated, facing, this.SpeedOf(p)) {
            best = d;
            nearest = p;
          }
        }
      }
    }
    return nearest;
  }

  // Our hold, each tick: given up when they are up, gone or we cannot;
  // when we move away or are hit; paused while their car moves.
  private func HoldOn(player: ref<PlayerPuppet>, able: Bool, dt: Float) -> Void {
    let here = player.GetWorldPosition();
    let body = this.PuppetOf(this.m_holding);
    let seated = this.Seated(this.m_holding);
    let health = GameInstance.GetStatPoolsSystem(this.m_game).GetStatPoolValue(Cast<StatsObjectID>(player.GetEntityID()), gamedataStatPoolType.Health, true);
    // Let go past 2.5 m (3 m seated), when hit; paused while their car moves.
    let distance = IsDefined(body) ? Vector4.Distance(body.GetWorldPosition(), here) : -1.0;
    let hold = TandemReviveRules.HoldOf(able, TandemNative.RemoteLife(this.m_holding), distance, seated, this.m_testHold, this.m_now, this.m_holdAt, health, this.m_holdHealth, this.SpeedOf(this.m_holding));
    let whys = ["they are no longer down, or we cannot", "moved away", "hit"];
    if hold < 3 {
      this.CancelHold(whys[hold]);
    } else if hold == 3 {
      // Their car moves: the hold waits, its progress kept.
      this.m_holdAt += dt;
      if !this.m_holdPaused {
        this.m_holdPaused = true;
        this.SetBarBottom(TandemText.Get("Revive-CarMoving"));
        TandemNative.Log(s"revive: reviving \(this.NameOf(this.m_holding)) waits: their car moves");
      }
    } else {
      if this.m_holdPaused {
        this.m_holdPaused = false;
        this.SetBarBottom(TandemText.Get("Revive-KeepHolding"));
      }
      this.SetBar(TandemReviveRules.Progress(this.m_now, this.m_holdAt));
      if hold == 5 {
        TandemNative.SendRevive(this.m_holding, 2);
        TandemNative.Log(s"revive: we revived \(this.NameOf(this.m_holding))");
        this.m_holding = 0u;
        this.m_testHold = false;
        this.HideBar(true);
        this.HidePrompt();
      }
    }
  }

  protected cb func OnAction(action: ListenerAction, consumer: ListenerActionConsumer) -> Bool {
    TandemNative.HookRan(n"Revive.TandemRevive.OnAction");
    let name = ListenerAction.GetName(action);
    if !Equals(name, n"Choice1") && !Equals(name, n"Choice1_Hold") {
      return false;
    }
    let pressed = ListenerAction.IsButtonJustPressed(action);
    let released = ListenerAction.IsButtonJustReleased(action);
    // The key itself, for the prompts the game shows (Prompts.reds): the
    // game's choice event says the press, only this the release.
    let prompts = IsDefined(this.m_system) ? this.m_system.Prompts() : null;
    if IsDefined(prompts) {
      if pressed {
        prompts.KeyIs(true);
      } else if released {
        prompts.KeyIs(false);
      }
    }
    // A press starts a hold on the prompt's target, a release lets ours go.
    let key = TandemReviveRules.KeyOf(pressed, released, this.m_holding, this.m_target, this.m_testHold);
    if key == 1 {
      this.StartHold(this.m_target, false);
    } else if key == 2 {
      this.CancelHold("released");
    }
    return false;
  }

  // The key on a downed player's own prompt (the game's choice event): the
  // hold begins if the key is still down. Its release is our listener's to
  // see: a press that listener never saw cannot be held.
  private func PressedOn(target: Uint32, prompts: ref<TandemPrompts>) -> Void {
    if prompts.KeyHeld() {
      this.StartHold(target, false);
    } else if prompts.TestPress() {
      this.StartHold(target, true);
    } else if prompts.KeyUpFor() <= 1.0 {
      TandemNative.Log(s"revive: the key on \(this.NameOf(target))'s prompt was let go before the hold began");
    } else {
      prompts.Distrust(this.PuppetOf(target), "a press came as the game's choice event and our input listener saw no key: a hold cannot be followed");
    }
  }

  private func StartHold(target: Uint32, test: Bool) -> Void {
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    this.m_holding = target;
    this.m_holdAt = this.m_now;
    this.m_testHold = test;
    this.m_holdPaused = false;
    this.m_holdHealth = GameInstance.GetStatPoolsSystem(this.m_game).GetStatPoolValue(Cast<StatsObjectID>(player.GetEntityID()), gamedataStatPoolType.Health, true);
    TandemNative.SendRevive(target, 0);
    this.HidePrompt();
    this.ShowBar(1, TandemText.F("Revive-Reviving", this.NameOf(target)), TandemText.Get("Revive-KeepHolding"));
    TandemNative.Log(s"revive: reviving \(this.NameOf(target))\(test ? " (test hold)" : "")");
  }

  private func CancelHold(why: String) -> Void {
    if this.m_holding == 0u {
      return;
    }
    TandemNative.SendRevive(this.m_holding, 1);
    TandemNative.Log(s"revive: stopped reviving \(this.NameOf(this.m_holding)) (\(why))");
    this.m_holding = 0u;
    this.m_testHold = false;
    this.m_holdPaused = false;
    this.HideBar(false);
  }

  // The game's interaction prompt over the downed V: its name, [Hold F] Revive.
  private func ShowPrompt(target: Uint32) -> Void {
    let board = GameInstance.GetBlackboardSystem(this.m_game).Get(GetAllBlackboardDefs().UIInteractions);
    if !IsDefined(board) {
      return;
    }
    if this.m_target == 0u {
      this.m_savedVisualizers = FromVariant<VisualizersInfo>(board.GetVariant(GetAllBlackboardDefs().UIInteractions.VisualizersInfo));
    }
    let choice: InteractionChoiceData;
    choice.inputAction = n"Choice1";
    choice.isHoldAction = true;
    choice.localizedName = TandemText.Get("Revive-Prompt");
    let hub: InteractionChoiceHubData;
    hub.id = TandemRevive.HubId();
    hub.active = true;
    hub.title = this.NameOf(target);
    ArrayPush(hub.choices, choice);
    board.SetVariant(GetAllBlackboardDefs().UIInteractions.InteractionChoiceHub, ToVariant(hub), true);
    let visualizers: VisualizersInfo;
    visualizers.activeVisId = TandemRevive.HubId();
    ArrayPush(visualizers.visIds, TandemRevive.HubId());
    board.SetVariant(GetAllBlackboardDefs().UIInteractions.VisualizersInfo, ToVariant(visualizers), true);
    if target != this.m_target {
      TandemNative.Log(s"revive: \(this.NameOf(target)) is down beside us: revive prompt shown");
    }
    this.m_target = target;
    this.m_promptAt = this.m_now;
  }

  private func HidePrompt() -> Void {
    if this.m_target == 0u {
      return;
    }
    this.m_target = 0u;
    let board = GameInstance.GetBlackboardSystem(this.m_game).Get(GetAllBlackboardDefs().UIInteractions);
    if !IsDefined(board) {
      return;
    }
    // Only ours: the game may have put its own up since.
    let shown = FromVariant<InteractionChoiceHubData>(board.GetVariant(GetAllBlackboardDefs().UIInteractions.InteractionChoiceHub));
    if shown.id == TandemRevive.HubId() {
      let none: InteractionChoiceHubData;
      none.id = TandemRevive.HubId();
      none.active = false;
      board.SetVariant(GetAllBlackboardDefs().UIInteractions.InteractionChoiceHub, ToVariant(none), true);
      board.SetVariant(GetAllBlackboardDefs().UIInteractions.VisualizersInfo, ToVariant(this.m_savedVisualizers), true);
    }
  }

  public static func HubId() -> Int32 {
    return 731402;
  }

  // ---- the others' Vs ----

  private func FollowOthers(player: ref<PlayerPuppet>, others: array<Uint32>) -> Void {
    let changes = TandemNative.LivesChanges();
    let mark = TandemReviveRules.MarkDue(this.m_now, this.m_lastMark);
    if changes == this.m_livesSeen && !mark {
      return;
    }
    this.m_livesSeen = changes;
    this.ForgetGoneLives(others);
    if mark {
      this.m_lastMark = this.m_now;
    }
    for p in others {
      let life = TandemNative.RemoteLife(p);
      let i = ArrayFindFirst(this.m_known, p);
      let was = i >= 0 ? this.m_knownLife[i] : 0;
      if i < 0 {
        ArrayPush(this.m_known, p);
        ArrayPush(this.m_knownLife, life);
      } else {
        this.m_knownLife[i] = life;
      }
      let body = this.PuppetOf(p);
      if life != was {
        this.Changed(p, was, life, body);
      } else if life != 0 && IsDefined(body) {
        // The puppet may have been spawned again since. The NPCs we run (the
        // host's, or a guest's own, regions.md) let it go.
        this.Mark(body, life);
        this.DropThreats(player, body);
      }
    }
  }

  // A partner gone is forgotten: back up after leaving down, it was told
  // "up" as if revived.
  private func ForgetGoneLives(others: array<Uint32>) -> Void {
    let k = ArraySize(this.m_known) - 1;
    while k >= 0 {
      if !ArrayContains(others, this.m_known[k]) {
        ArrayErase(this.m_known, k);
        ArrayErase(this.m_knownLife, k);
      }
      k -= 1;
    }
  }

  private func Changed(p: Uint32, was: Int32, life: Int32, body: ref<GameObject>) -> Void {
    let name = this.NameOf(p);
    TandemNative.Log(s"revive: \(name) is \(life == 0 ? "up" : life == 1 ? "down" : "out")");
    let notice = TandemReviveRules.LifeNotice(was, life);
    let keys = ["", "Revive-PlayerDown", this.OutKey(p), "Revive-PlayerUp"];
    if StrLen(keys[notice]) > 0 {
      this.Notice(notice == 3 ? SimpleMessageType.Neutral : SimpleMessageType.Negative, keys[notice], name);
    }
    if IsDefined(body) {
      if life == 0 {
        GameInstance.GetVisionModeSystem(this.m_game).CancelForceVisionAppearance(body);
      } else {
        this.Mark(body, life);
      }
    }
  }

  // A partner out gets up by itself, and nobody can revive it: said, or its
  // partners ran to it. The host's V may be out by a quest's kill, which ends
  // in its reload: that it is out, no more. "": nobody is up, and "Everyone is
  // down" says it all.
  private func OutKey(p: Uint32) -> String {
    if this.m_life != 0 && this.UpOthers() == 0 {
      return "";
    }
    let status = TandemNative.SessionStatus();
    return p == status.host ? "Revive-PlayerOut" : "Revive-PlayerOutUp";
  }

  // Vanilla multiplayer's look for an incapacitated player: outlined and
  // filled, through walls.
  private func Mark(body: ref<GameObject>, life: Int32) -> Void {
    let look: VisionAppearance;
    look.showThroughWalls = true;
    look.fill = 1;
    look.outline = TandemReviveRules.Outline(life);
    GameInstance.GetVisionModeSystem(this.m_game).ForceVisionAppearance(body, look);
  }

  // ---- helpers ----

  private func Others() -> array<Uint32> {
    if this.m_you == 0u {
      let none: array<Uint32>;
      return none;
    }
    return TandemNative.OtherPlayers();
  }

  private func UpOthers() -> Int32 {
    let up = 0;
    for p in this.Others() {
      if TandemNative.RemoteLife(p) == 0 {
        up += 1;
      }
    }
    return up;
  }

  // Who is up to revive us: "A", "A or B", "A, B or C".
  private func UpNames() -> String {
    let names: array<String>;
    for p in this.Others() {
      if TandemNative.RemoteLife(p) == 0 {
        ArrayPush(names, this.NameOf(p));
      }
    }
    return TandemText.AnyOf(names);
  }

  private func PuppetOf(p: Uint32) -> ref<GameObject> {
    return IsDefined(this.m_system) ? this.m_system.PuppetOf(p) : null;
  }

  private func NameOf(p: Uint32) -> String {
    let name = TandemNative.PlayerName(p);
    return StrLen(name) > 0 ? name : s"player \(p)";
  }

  // The HUD's warning line (Text.reds).
  private func Notice(kind: SimpleMessageType, key: String, opt a: String) -> Void {
    TandemText.NoticeAs(this.m_game, kind, 5.0, key, a);
  }

  // The HUD's progress bar (what quest uploads and the Twintone scan use).
  private func ShowBar(owner: Int32, header: String, bottom: String) -> Void {
    let board = GameInstance.GetBlackboardSystem(this.m_game).Get(GetAllBlackboardDefs().UI_HUDProgressBar);
    if !IsDefined(board) {
      return;
    }
    this.m_bar = owner;
    board.SetString(GetAllBlackboardDefs().UI_HUDProgressBar.Header, header, true);
    board.SetString(GetAllBlackboardDefs().UI_HUDProgressBar.BottomText, bottom, true);
    board.SetString(GetAllBlackboardDefs().UI_HUDProgressBar.CompletedText, TandemText.Get("Revive-Done"), true);

    board.SetString(GetAllBlackboardDefs().UI_HUDProgressBar.FailedText, "", true);
    board.SetVariant(GetAllBlackboardDefs().UI_HUDProgressBar.MessageType, ToVariant(SimpleMessageType.Neutral), true);
    board.SetFloat(GetAllBlackboardDefs().UI_HUDProgressBar.Progress, 0.0, true);
    board.SetBool(GetAllBlackboardDefs().UI_HUDProgressBar.Active, true, true);
  }

  private func SetBar(progress: Float) -> Void {
    if this.m_bar == 0 {
      return;
    }
    let board = GameInstance.GetBlackboardSystem(this.m_game).Get(GetAllBlackboardDefs().UI_HUDProgressBar);
    if IsDefined(board) {
      board.SetFloat(GetAllBlackboardDefs().UI_HUDProgressBar.Progress, MinF(progress, 1.0), true);
    }
  }

  private func SetBarBottom(text: String) -> Void {
    let board = GameInstance.GetBlackboardSystem(this.m_game).Get(GetAllBlackboardDefs().UI_HUDProgressBar);
    if this.m_bar != 0 && IsDefined(board) {
      board.SetString(GetAllBlackboardDefs().UI_HUDProgressBar.BottomText, text, true);
    }
  }

  private func HideBar(done: Bool) -> Void {
    if this.m_bar == 0 {
      return;
    }
    this.m_bar = 0;
    let board = GameInstance.GetBlackboardSystem(this.m_game).Get(GetAllBlackboardDefs().UI_HUDProgressBar);
    if IsDefined(board) {
      if done {
        board.SetFloat(GetAllBlackboardDefs().UI_HUDProgressBar.Progress, 1.0, true);
      }
      board.SetBool(GetAllBlackboardDefs().UI_HUDProgressBar.Active, false, true);
    }
  }

  // ---- tests (tools/game.sh cmd revive …) ----

  // (test) "god immortal" or "god on" (on), "god off" and a test reset
  // (off): our V stays up, as a solo V in god mode (the god mode itself:
  // GodMode.reds).
  public func TestImmortal(on: Bool) -> Void {
    this.m_testImmortal = on;
  }

  public func Command(command: String) -> Void {
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    if Equals(command, "revive down") || Equals(command, "revive out") {
      // Our V at the end of its health: down (if another V is up), as from
      // a lethal hit; "out": out at once (as killed outright).
      if !this.m_protected {
        TandemNative.Log("revive down: refused, nobody else is here (our V would die)");
        return;
      }
      this.m_testOut = Equals(command, "revive out");
      GameInstance.GetStatPoolsSystem(this.m_game).RequestSettingStatPoolValue(Cast<StatsObjectID>(player.GetEntityID()), gamedataStatPoolType.Health, 0.0, null, true);
      TandemNative.Log(s"revive down: our V's health to 0\(this.m_testOut ? " (out)" : "")");
    } else if Equals(command, "revive keys on") || Equals(command, "revive keys off") {
      if !IsDefined(this.m_downKeys) {
        this.m_downKeys = new TandemDownKeys();
      }
      this.m_downKeys.Set(player, Equals(command, "revive keys on"));
    } else if StrBeginsWith(command, "revive water") {
      // (test) "revive water N": as if our V's feet were N m under water
      // (deep water's rule as for real water); "off": real water.
      let depth = StrLen(command) > 13 ? StringToFloat(StrAfterFirst(StrAfterFirst(command, " "), " ")) : 0.0;
      this.m_testDepth = MaxF(0.0, depth);
      TandemNative.Log(s"revive water: \(this.m_testDepth > 0.0 ? s"as if \(this.m_testDepth) m under water" : "the real water")");
    } else if StrBeginsWith(command, "revive note ") {
      let words = StrSplit(command, " ");
      this.m_testNote = Equals(words[2], "off") ? "" : words[2];
      this.m_testNoteFrench = ArraySize(words) > 3 && Equals(words[3], "french");
      TandemNative.Log(s"revive note: names \(StrLen(this.m_testNote) > 0 ? this.m_testNote : "who is up")\(this.m_testNoteFrench ? ", in French" : "")");
    } else if Equals(command, "revive prompt on") || Equals(command, "revive prompt off") {
      TandemDownPrompts.Test(this.m_game, Equals(command, "revive prompt on"));
    } else if Equals(command, "revive prompt") {
      TandemDownPrompts.Say(this.m_game);
    } else if StrBeginsWith(command, "revive nospot") {
      // (test) no spot beside a partner fits, as with no navmesh there
      // (a respawn goes to a ripperdoc); "revive nospot off": the real spots.
      this.m_testNoSpot = !StrEndsWith(command, " off");
      TandemNative.Log(s"revive nospot: \(this.m_testNoSpot ? "no spot beside a partner fits" : "the real spots")");
    } else if StrBeginsWith(command, "revive locked") {
      // (test) our game's fast travel taken as blocked (a far respawn is
      // refused: up near); "revive locked off": the game's own locks.
      this.m_testLocked = !StrEndsWith(command, " off");
      TandemNative.Log(s"revive locked: \(this.m_testLocked ? "our fast travel taken as blocked" : "the game's own locks")");
    } else if StrBeginsWith(command, "revive nodoc") {
      // (test) no ripperdoc on our map (a far respawn goes to our nearest
      // fast travel point); "revive nodoc off": our map's.
      this.m_testNoDoc = !StrEndsWith(command, " off");
      TandemNative.Log(s"revive nodoc: \(this.m_testNoDoc ? "no ripperdoc on our map" : "our map's ripperdocs")");
    } else if Equals(command, "revive wreck") {
      // (test) the vehicle our V went down in is taken as wrecked.
      this.m_testWreck = true;
      TandemNative.Log(s"revive wreck: our V's car taken as wrecked (down in a seat: \(EntityID.IsDefined(this.m_downCar)))");
    } else if Equals(command, "revive unseat") {
      // (test) out of the seat a respawn gave us.
      if EntityID.IsDefined(this.m_seatedCar) {
        TandemVehicles.Unseat(this.m_game, player, this.m_seatedCar, this.m_seatedSlot);
        let none = EntityID.FromHash(0ul);
        this.m_seatedCar = none;
        TandemNative.Log("revive unseat: out of the respawn's seat");
      } else {
        TandemNative.Log("revive unseat: no respawn seat");
      }
    } else if Equals(command, "revive hold") {
      // Beside the first downed player, then the 10 s hold, with no key.
      for p in this.Others() {
        let body = this.PuppetOf(p);
        if this.m_holding == 0u && TandemNative.RemoteLife(p) == 1 && IsDefined(body) {
          let at = body.GetWorldPosition();
          at.X += 1.0;
          GameInstance.GetTeleportationFacility(this.m_game).Teleport(player, at, TandemYawAngles(player.GetWorldYaw()));
          TandemLanding.Guard(this.m_game, at, "a test's revive hold", TandemLanding.Stands(p), p);
          this.StartHold(p, true);
        }
      }
      if this.m_holding == 0u {
        TandemNative.Log("revive hold: nobody down");
      }
    } else if Equals(command, "revive kept fight") || Equals(command, "revive kept off") {
      // (test) our V in a fist fight (the game's GameplayRestriction.
      // FistFight, Beat on the Brat's): the game keeps it at its last point,
      // it never goes down (AtFloor); "off": the fight over, health back.
      let stats = Cast<StatsObjectID>(player.GetEntityID());
      if Equals(command, "revive kept fight") {
        StatusEffectHelper.ApplyStatusEffect(player, TandemContests.FightEffect());
        TandemNative.Log("revive kept: our V in a fist fight (test)");
      } else {
        StatusEffectHelper.RemoveStatusEffect(player, TandemContests.FightEffect());
        GameInstance.GetStatPoolsSystem(this.m_game).RequestSettingStatPoolValue(stats, gamedataStatPoolType.Health, 100.0, null, true);
        TandemNative.Log("revive kept: the fight over, our V's health back (test)");
      }
    } else if Equals(command, "revive floor") {
      // (test) our V's health at the floor a fight's blows leave it at (1 %).
      GameInstance.GetStatPoolsSystem(this.m_game).RequestSettingStatPoolValue(Cast<StatsObjectID>(player.GetEntityID()), gamedataStatPoolType.Health, 1.0, null, true);
      TandemNative.Log(s"revive floor: our V's health to 1 % (kept by the game: \(TandemRevive.KeptAlive(player)))");
    } else if Equals(command, "revive fresh") {
      // (test) as if our V had never been revived: the next fall is a
      // revivable down, not out (the 300 s cooldown of an earlier test).
      this.m_revivedAt = -1000.0;
      // An earlier test's pretend water, wreck, out, spot or story.
      this.m_testDepth = 0.0;
      this.m_testWreck = false;
      this.m_testOut = false;
      this.m_testNoSpot = false;
      this.m_testNoDoc = false;
      this.m_testLocked = false;
      this.m_testNote = "";
      this.m_testNoteFrench = false;
      TandemDownPrompts.Clear(this.m_game);
      // Still down or out from an earlier test: up first.
      if this.m_life != 0 && !this.m_dying {
        TandemNative.Log("revive fresh: our V was down: it stands up");
        this.Release(player);
      }
      TandemNative.Log("revive fresh: no recent revive");
    } else if Equals(command, "revive report") {
      let health = GameInstance.GetStatPoolsSystem(this.m_game).GetStatPoolValue(Cast<StatsObjectID>(player.GetEntityID()), gamedataStatPoolType.Health, true);
      let refused = this.LeaveRefused();
      TandemNative.Log(s"revive report: leaving \(StrLen(refused) == 0 ? "allowed" : s"refused, fast travel blocked (\(refused))"), our game's fast travel lock: \(this.m_testLocked ? "a test" : StrLen(TandemRevive.TravelLock(this.m_game)) > 0 ? TandemRevive.TravelLock(this.m_game) : "none")");
      TandemNative.Log(s"revive report: our V life \(this.m_life), health \(health) %, protected \(this.m_protected), invulnerable \(this.m_invulnerable), released \(this.m_release), lost \(this.m_lost), dying \(this.m_dying), left down \(IsDefined(this.m_system) && this.m_system.LeftDown()), \(this.UpOthers()) other(s) up, revived \(RoundF(this.m_now - this.m_revivedAt)) s ago");
      TandemNative.Log(s"revive report: our V in a seat \(EntityID.IsDefined(this.m_downCar)) (\(NameToString(this.m_downSlot))), speed \(this.m_speed) m/s, a revive waiting \(this.m_waiting != 0u), far respawn \(this.m_farStage), a ripperdoc's \(this.m_farDoc), a seat to take \(EntityID.IsDefined(this.m_seatCar))");
      for p in this.Others() {
        let foot = ArrayContains(this.m_footPlayers, p);
        TandemNative.Log(s"revive report: \(this.NameOf(p)) life \(TandemNative.RemoteLife(p)), flags \(TandemNative.RemoteVitalsFlags(p)), puppet \(IsDefined(this.PuppetOf(p))), seated \(this.Seated(p)), speed \(this.SpeedOf(p)) m/s, a spot on foot \(foot)");
      }
    } else {
      TandemNative.Log(s"unknown command: \(command)");
    }
  }
}

// ---- the player state machine (final.reds 283786, 528038, 528472, 45083) ----

// Our V at the health floor of its co-op Immortal god mode enters the death
// state, as a V with Second Heart does.
@wrapMethod(DeathDecisions)
protected const final func EnterCondition(const stateContext: ref<StateContext>, const scriptInterface: ref<StateGameScriptInterface>) -> Bool {
  // A test's god mode in a session: only a V dead for real. Vanilla's own
  // Second Heart rule (health <= 1.1 % unless Invulnerable) took the
  // partner's V down at our floor under "god on", whose Invulnerable a
  // quest's override hid ("has false"; pair-shot-shape, 2026-12-05).
  if TandemRevive.TestKeepsUp(scriptInterface.executionOwner) {
    let player = scriptInterface.executionOwner as PlayerPuppet;
    return IsDefined(player) && player.GetPuppetPS().GetIsDead();
  }
  if wrappedMethod(stateContext, scriptInterface) {
    return true;
  }
  return TandemRevive.AtFloor(scriptInterface.executionOwner);
}

// (test) "god immortal" in a session: a hit never empties our V's health.
// A quest's Mortal overrides hid V's own god modes from HasGodMode, so the
// Immortal floor DrainStatPool keeps (1 %, final.reds 2.50:179301) never
// held (GodMode.reds now adds an override that counts): the
// partner's V stood under 1 % (0 % on the host's HUD) and the hit that
// emptied it put it down (pair-blade-deflect, 2026-12-05). The hit keeps
// that floor, and no killing blow (ApplyDamageSingle, :179156, leaves a
// point). Only the hit's own data is written.
@wrapMethod(DamageSystem)
private final func DealDamages(hitEvent: ref<gameHitEvent>) {
  if TandemRevive.TestKeepsHit(hitEvent) {
    hitEvent.attackData.AddFlag(hitFlag.CannotKillPlayer, n"tandem_test");
    hitEvent.attackData.SetMinimumHealthPercent(MaxF(hitEvent.attackData.GetMinimumHealthPercent(), TandemGodMode.Floor()));
  }
  wrappedMethod(hitEvent);
}

// (test) The same for an instant kill (a finisher, the Kill flag), which
// sets the health to its minimum without DealDamages: none on our V. Every
// hit passes here; only one with the flag is refused (and said).
@wrapMethod(DamageSystem)
private final func ProcessInstantKill(hitEvent: ref<gameHitEvent>) {
  if TandemRevive.TestKeepsHit(hitEvent) && hitEvent.attackData.HasFlag(hitFlag.Kill) {
    TandemNative.Log("revive: (test) an instant kill of our V refused: god mode");
    return;
  }
  wrappedMethod(hitEvent);
}

// Second Heart first, by its own rules; then co-op keeps V down (or out)
// with its resurrection held, instead of the death screen.
// job thread safe: our V's high-level state machine, in V's update job; what OnDeath
// changes is otherwise the tick's, which never runs beside it (research engine/re.md
// §13.229). Its answer is the state machine's, now: no queue.
@wrapMethod(HighLevelTransition)
protected final func SetIsResurrectionAllowedBasedOnState(stateContext: ref<StateContext>, scriptInterface: ref<StateGameScriptInterface>) -> Void {
  let owner = scriptInterface.executionOwner;
  let forceKilled = StatusEffectSystem.ObjectHasStatusEffect(owner, t"BaseStatusEffect.ForceKill");
  let landing = IntEnum<gamePSMDetailedLocomotionStates>(scriptInterface.localBlackboard.GetInt(GetAllBlackboardDefs().PlayerStateMachine.LocomotionDetailed));
  let secondHeart = scriptInterface.GetStatsSystem().GetStatValue(Cast<StatsObjectID>(scriptInterface.ownerEntityID), gamedataStatType.ForcePreventResurrect) == 0.0
    && this.HasSecondHeart(scriptInterface) && NotEquals(landing, gamePSMDetailedLocomotionStates.DeathLand) && !forceKilled;
  if !secondHeart && TandemRevive.TakeDeath(owner, forceKilled) {
    stateContext.SetPermanentBoolParameter(n"isResurrectionAllowed", true, true);
    return;
  }
  wrappedMethod(stateContext, scriptInterface);
}

// Down or out: no resurrection until a revive or a respawn lets it go.
@wrapMethod(DeathDecisionsWithResurrection)
protected const final func ToResurrect(const stateContext: ref<StateContext>, const scriptInterface: ref<StateGameScriptInterface>) -> Bool {
  if TandemRevive.Holds(scriptInterface.executionOwner) {
    return false;
  }
  return wrappedMethod(stateContext, scriptInterface);
}

// The death screen's fade to black: a death state entered by a V whose
// vitals already say dead starts the `dying` screen effect unless the death
// menu is blocked (DeathEvents.OnEnter, final.reds 527764: the locomotion
// machine's GroundDeathEvents after the high level's DeathEvents, or the
// other way round), and only that state's exit stops it. Vanilla holds it
// 3 s (Second Heart) or until the death menu; our downed V stayed in it:
// a black screen until revived (two games, 2026-11-21). No menu comes for
// a V that is down or out, so no fade either. Only reads.
@wrapMethod(HighLevelTransition)
protected const final func IsDeathMenuBlocked(scriptInterface: ref<StateGameScriptInterface>) -> Bool {
  if TandemRevive.KeepsWorld(scriptInterface.executionOwner) {
    return true;
  }
  return wrappedMethod(scriptInterface);
}

// Swimming leaves for the death state only at the health minimum
// (SwimmingDecisions.ToDeath, final.reds 525674); our floor stops short of
// it, so a V at the floor in the water goes as on land (DeathDecisions
// above). Only reads.
@wrapMethod(SwimmingDecisions)
protected const final func ToDeath(const stateContext: ref<StateContext>, const scriptInterface: ref<StateGameScriptInterface>) -> Bool {
  if wrappedMethod(stateContext, scriptInterface) {
    return true;
  }
  return TandemRevive.AtFloor(scriptInterface.executionOwner);
}

// The game's death (final.reds 2.50:49555) blocks V's menus
// (GameplayRestriction.BlockAllMenu) and phone (NoPhone, the phone forced
// hidden), for the death screen; nothing of the game's takes them off again
// (OnResurrected, :49488), and our downed V dies so (the Immortal override
// is refused, engine/revive.md §13.20): a revived V kept them for the rest
// of the session. What V held before the death is noted on it, and
// TandemRevive.ClearDown takes off the rest on getting up. Only the
// puppet's own fields are written.
@addField(PlayerPuppet)
public let m_tandemDeathSeen: Bool;

@addField(PlayerPuppet)
public let m_tandemDeathMenus: Uint32;

@addField(PlayerPuppet)
public let m_tandemDeathPhones: Uint32;

@addField(PlayerPuppet)
public let m_tandemDeathPhoneView: Int32;

@wrapMethod(PlayerPuppet)
protected cb func OnDeath(evt: ref<gameDeathEvent>) -> Bool {
  // A second death before getting up: what it held before the first stays noted.
  if TandemReviveRules.RecordsDeath(this.m_tandemDeathSeen) {
    this.m_tandemDeathMenus = TandemRevive.Stacks(this, t"GameplayRestriction.BlockAllMenu");
    this.m_tandemDeathPhones = TandemRevive.Stacks(this, t"GameplayRestriction.NoPhone");
    this.m_tandemDeathPhoneView = TandemRevive.PhoneView(this.GetGame());
    this.m_tandemDeathSeen = true;
  }
  this.TandemCountEnds();
  return wrappedMethod(evt);
}

@wrapMethod(PlayerPuppet)
protected func OnResurrected() -> Void {
  TandemNative.HookRan(n"Revive.PlayerPuppet.OnResurrected");
  wrappedMethod();
  TandemRevive.Resurrected(this);
  // Up: a record getting up did not give back (no revive system, out of a
  // session) must not stand for the next death.
  this.m_tandemDeathSeen = false;
}

// Our fast travel's first lock that a quest put (n"None": none): the locks
// of a moment that passes (InCombat, InVehicle, PreventionSystem:
// final.reds 242893, 90614, 138840) say nothing of where the quest keeps V.
@addMethod(FastTravelSystem)
public final const func TandemQuestLock() -> CName {
  for lock in this.m_fastTravelLocks {
    let reason = lock.lockReason;
    if !Equals(reason, n"InCombat") && !Equals(reason, n"InVehicle") && !Equals(reason, n"PreventionSystem") {
      return reason;
    }
  }
  return n"None";
}
