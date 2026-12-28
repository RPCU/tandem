// tools/game.sh cmd test reset: one known state before every scenario
// (tools/scenario.sh runs it). The game loads the player's latest save as
// it is (in a car, mid-mission, wanted, indoors, downed) and each scenario
// leaves state for the next (revive cooldown, test worlds, holds, cars):
// this puts our V on foot, up, healed, at the test field, with the tests'
// leftovers gone (our own summoned cars sent away), and logs "test reset: ready (...)" with whatever it could
// not clear, or "test reset: failed (...)" when V is not on foot at the
// field (the scenario then fails).
//
// It also says when our V has settled after a move, for the harness to wait
// on instead of a fixed time (tools/scenario.sh at, moved, pat): armed by
// the teleport command and "test query settle", and by any jump of more
// than 5 m in a tick or a gap of over 0.5 s between ticks (a loading screen), it logs
// "teleport: settled at X Y Z after N s" once our V has stood still for 1 s
// over 4 ticks or more (each frame in a session, every 0.25 s solo: System.reds
// TickOnce) with no gap: the world runs again and nothing moves it (no
// engine signal for the streaming's end: a body that stopped falling, as
// the reset's own settling).

public class TandemTestReset {
  // The test field: "teleport home", an empty street corner.
  public static func Field() -> Vector4 {
    return Vector4(-915.0, 1879.5, 36.19, 1.0);
  }

  private let m_game: GameInstance;
  private let m_system: wref<TandemSystem>;
  // 0 idle, 1 out of vehicles and workspots, 2 at the field, settling.
  private let m_step: Int32;
  private let m_since: Float;
  private let m_tries: Int32;
  private let m_last: Vector4;
  private let m_stillSince: Float;
  private let m_lastTick: Float;
  private let m_left: array<String>;
  // The settle watch: on, since when, our V's last spot, its last tick, the
  // still time and the ticks since.
  private let m_watch: Bool;
  private let m_watchFrom: Float;
  private let m_watchLast: Vector4;
  private let m_watchTick: Float;
  private let m_watchStill: Float;
  private let m_watchTicks: Int32;
  // At the field already when the reset's teleport came: nothing to stream.
  private let m_wasNear: Bool;
  // A game with no session: step 1 only, then Solo (StartSolo).
  private let m_solo: Bool;
  // (step 3) Solo's ready line, said once our vehicles' gated deletions
  // are done (TandemWheels.VehiclesWaiting) and our V reads well (Unwell),
  // or failed once SoloSettle passed with it not well.
  private let m_deferred: String;
  // (step 3) Solo walked our V out of a conversation (LeaveTalk): ready
  // only once it is over.
  private let m_leftTalk: Bool;
  // Frames in a row our pause menu stood over a running reset (Frame).
  private let m_menuFrames: Int32;

  public func Start(game: GameInstance, system: ref<TandemSystem>, now: Float) -> Void {
    this.m_game = game;
    this.m_system = system;
    this.m_step = 1;
    this.m_solo = false;
    this.m_since = now;
    this.m_tries = 0;
    system.m_clothesWatch = null;
    TandemWheels.HoldBodies(0.0);
    system.m_dressWatch = null;
    ArrayClear(this.m_left);
    TandemNative.Log("test reset: start");
    if this.Dead() {
      return;
    }
    system.TestScreens().Begin(game, now);
    // No session running on a choice made in game (the trip home ends a
    // join, solo since): tandem.ini's role again, as a new start has it.
    if !TandemNative.IsStarted() {
      TandemNative.ResetChoice();
    }
    this.Clear(now);
  }

  // The reset of a game with no session (TandemSystem.RunCommand): our V
  // out of any vehicle and workspot first, as the session's reset gets it
  // (Tick's step 1, the same unmounts), then Solo. A partner game kept the
  // seat an earlier scenario left it in, its car then kept as occupied: the
  // next join's arrival waited for it in vain (pair-car-hack after
  // pair-car-gunfight-guest, 2026-12-06 12:42, "arrival: waiting (in a
  // vehicle)"). On foot already: Solo at once.
  public func StartSolo(game: GameInstance, system: ref<TandemSystem>, now: Float) -> Void {
    this.m_game = game;
    this.m_system = system;
    this.m_solo = true;
    this.m_since = now;
    this.m_tries = 0;
    system.m_clothesWatch = null;
    TandemWheels.HoldBodies(0.0);
    system.m_dressWatch = null;
    ArrayClear(this.m_left);
    if this.Dead() {
      return;
    }
    system.TestScreens().Begin(game, now);
    let player = GetPlayer(game);
    let seated = IsDefined(player) && GameInstance.GetMountingFacility(game).IsMountedToAnything(player.GetEntityID());
    let working = IsDefined(player) && GameInstance.GetWorkspotSystem(game).IsActorInWorkspot(player);
    if seated || working {
      this.m_step = 1;
      TandemNative.Log(s"test reset: start (solo, our V \(seated ? "in a vehicle" : "in a workspot"))");
      return;
    }
    this.m_step = 0;
    TandemTestReset.Solo(system, "");
  }

  // Our V's co-op record read again from disk, out of the host's world:
  // one an earlier scenario left, which tools/scenario.sh removed after a
  // load had taken it, waits no more (held after the reset: an unrelated
  // scenario's `v record held`, revive-peer, 2026-12-06).
  public static func RecordAgain() -> Void {
    if !TandemWorldOverlay.Overlay() {
      TandemWorldOverlay.RecordLoad();
    }
  }

  // How long Solo waits for its heal to show before it reads our V (Unwell).
  public static func SoloSettle() -> Float {
    return 2.0;
  }

  // What keeps our V from a test once Solo healed it ("": nothing): dead,
  // not alive (down or dying: PlayerStateMachine.Vitals), its health not
  // back, a grab's weapon hold left on it, or a seat's restriction on it
  // on foot.
  private static func Unwell(game: GameInstance, player: ref<PlayerPuppet>) -> String {
    if !IsDefined(player) {
      return "";
    }
    if player.IsDead() {
      return "our V is dead";
    }
    let psm = GameInstance.GetBlackboardSystem(game).GetLocalInstanced(player.GetEntityID(), GetAllBlackboardDefs().PlayerStateMachine);
    if IsDefined(psm) && psm.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Vitals) != 0 {
      return "our V is not alive (down or dying)";
    }
    let pools = GameInstance.GetStatPoolsSystem(game);
    let id = Cast<StatsObjectID>(player.GetEntityID());
    let health = pools.GetStatPoolValue(id, gamedataStatPoolType.Health, true);
    if health < 99.0 {
      return s"our V's health \(RoundF(health)) % after its heal";
    }
    // A maximum of 0 reads as 100 % (boss-cerberus 2026-12-21: the grab's
    // Health x0 left on a V that got up, 0 points under a full bar).
    let most = pools.GetStatPoolMaxPointValue(id, gamedataStatPoolType.Health);
    let points = pools.GetStatPoolValue(id, gamedataStatPoolType.Health, false);
    if most <= 0.0 || points <= 0.0 {
      return s"our V's health \(points) points of \(most) after its heal";
    }
    // Shed with the grab's effects (TandemGrabs.ShedVictimEffects): still
    // on, no seat would let our V draw.
    if StatusEffectSystem.ObjectHasStatusEffect(player, t"BaseStatusEffect.TakedownsUnequipWeapons") {
      return "a grab's TakedownsUnequipWeapons still on our V (no weapon in a seat)";
    }
    // Lifted by Solo (LiftLeftSeatRestrictions): still on, our V draws only
    // what the seat allowed.
    let seat = TandemVehicles.LeftSeatRestriction(player);
    if NotEquals(seat, "") && !GameInstance.GetMountingFacility(game).IsMountedToAnything(player.GetEntityID()) {
      return s"a seat's \(seat) still on our V on foot";
    }
    return "";
  }

  // The rest of a game with no session's reset, our V out of its seat
  // (StartSolo): `stuck` says what it could not leave ("" when on foot).
  // of ours to put back, but a session chosen in game that ended (a dry
  // exit's leave, the trip home) left it solo, and a game started with
  // tandem.ini's join would never join the next scenario's host
  // (exit-owed after exit-guest, 2026-12-01): tandem.ini's choice again and
  // its session begun, as a new start has it.
  public static func Solo(system: ref<TandemSystem>, stuck: String) -> Void {
    // The fallbacks the scenario answers for start here too: a partner game
    // (two-game scenarios) is solo at its reset, and kept an earlier
    // scenario's fallback for every later one (2026-11-28).
    TandemDegraded.ResetFallbacks();
    TandemNoticeLine.Clear();
    TandemTestReset.RecordAgain();
    TandemTestReset.WorldAgain(system.GetGameInstance());
    // Our V's god mode off and its health full, as a session's reset has
    // them: a partner game kept an earlier scenario's 0 health points (its
    // "god on" kept it standing), so pair-combat-target's and
    // pair-blade-deflect's hits could take nothing off (0 -> 0, b32).
    let player = GetPlayer(system.GetGameInstance());
    if IsDefined(player) && !player.IsDead() {
      let gods = GameInstance.GetGodModeSystem(system.GetGameInstance());
      gods.RemoveGodMode(player.GetEntityID(), gameGodModeType.Invulnerable, n"Default");
      gods.RemoveGodMode(player.GetEntityID(), gameGodModeType.Immortal, n"Default");
      TandemGodMode.Set(system.GetGameInstance(), player, 0);
      TandemBladeTest.ArmsReset(player);
      let shed = TandemGrabs.ShedVictimEffects(player);
      if shed > 0 {
        TandemNative.Log(s"test reset: \(shed) boss grab effect(s) off our V (solo)");
      }
      // A seat's restrictions on a V out of its seat, as the session's
      // reset takes them off (Finish): a partner put out of passenger
      // combat kept its firearms-only restriction, and pair-arms' blades
      // were never held (after pair-car-gunfight, 2026-12-21).
      if Equals(stuck, "") {
        let lifted = TandemVehicles.LiftLeftSeatRestrictions(player);
        if StrLen(lifted) > 0 {
          TandemNative.Log(s"test reset: a seat's restrictions taken off our V on foot (solo: \(lifted))");
        }
      }
      let pools = GameInstance.GetStatPoolsSystem(system.GetGameInstance());
      let health = pools.GetStatPoolValue(Cast<StatsObjectID>(player.GetEntityID()), gamedataStatPoolType.Health, true);
      let points = pools.GetStatPoolValue(Cast<StatsObjectID>(player.GetEntityID()), gamedataStatPoolType.Health, false);
      if health < 99.0 || points <= 0.0 {
        pools.RequestSettingStatPoolValue(Cast<StatsObjectID>(player.GetEntityID()), gamedataStatPoolType.Health, 100.0, null, true);
        TandemNative.Log(s"test reset: our V healed (solo, at \(RoundF(health)) %, \(points) points)");
      }
    }
    // The tests' NPCs, and the bodies a session left in our world (proxies
    // of another game's NPCs, ours once it ended): a partner game kept every
    // earlier scenario's. pair-device-distract (2026-12-06 09:08) found the
    // partner's crowd of the scenario before still there, hostile to both
    // Vs: it fought the partner's V by the vending machine and took every
    // crowd NPC of both games into combat; that scenario's crowd had shared
    // its squad with a ganger an 08:46 scenario left, held back since.
    let left = TandemTestReset.DeleteLeftovers();
    if left > 0 {
      TandemNative.Log(s"test reset: \(left) NPC(s) earlier scenarios left deleted (solo)");
    }
    let kept = TandemTestReset.SendOwnCarsAway(system.GetGameInstance(), "solo");
    TandemStorySystem.Get(system.GetGameInstance()).ReturnLentCar();
    if !TandemNative.IsStarted() && !TandemNative.IsConfigured() {
      TandemNative.ResetChoice();
      if TandemNative.IsConfigured() {
        TandemNative.Log("test reset: tandem.ini's session chosen again");
        system.BeginSession();
      }
    }
    let still = kept > 0 ? s", \(kept) car(s) of ours kept: occupied" : "";
    // Checked as the session's reset checks its V (Verify): a partner game
    // whose V a boss's grab left down at 0 health was healed in vain and
    // said ready, and every pair after it fought with a V on the ground
    // (pair-arms, pair-blade-deflect, pair-car-gunfight, pair-combat-target:
    // 0 -> 0, 2026-12-21 sweep after boss-grab-owner).
    // The heal is a request: read at once, a V hit to 84 % still read 84 %
    // and the reset failed (boss-grab-owner after boss-chimera, 2026-12-21
    // sweep: the partner restarted for nothing). Checked on the ticks after
    // (Tick, step 3), as soon as it is well or SoloSettle() s on.
    if NotEquals(stuck, "") {
      TandemNative.Log(s"test reset: failed (solo: \(stuck)\(still))");
      return;
    }
    let left = TandemTestReset.LeaveTalk(system.GetGameInstance(), player);
    let line = s"test reset: ready (solo: \(left ? "out of a conversation" : "nothing to reset")\(still))";
    let reset = system.TestReset();
    if IsDefined(reset) {
      reset.Defer(line, system.Now(), left);
      return;
    }
    let unwell = TandemTestReset.Unwell(system.GetGameInstance(), player);
    if Equals(unwell, "") && left {
      unwell = "a conversation holds our V";
    }
    if Equals(unwell, "") {
      unwell = TandemTestReset.WorldStill(system.GetGameInstance());
    }
    TandemNative.Log(NotEquals(unwell, "") ? s"test reset: failed (solo: \(unwell)\(still))" : line);
  }

  // What keeps the world from running under a reset that is otherwise
  // done ("": nothing): the time system paused, or a menu over the world
  // (UI_System.IsInMenu). Either fails the reset: a scenario's first
  // command would run with the world standing still (Pause.reds runs it
  // from the frame), and a menu takes the next keys.
  public static func WorldStill(game: GameInstance) -> String {
    if GameInstance.GetTimeSystem(game).IsPausedState() {
      return "the world paused";
    }
    if TandemDialogue.MenuOpen(game) {
      return "a menu open over the world";
    }
    // (A menu's, a popup's or a shop's screen's stop left on: 0, or the
    // breach's 0.00001. The tick runs on real time: the reset goes on.)
    let times = GameInstance.GetTimeSystem(game);
    if times.IsTimeDilationActive() && times.GetActiveTimeDilation() < 0.001 {
      return "the world's time stopped";
    }
    return "";
  }

  // WorldStill, or a game screen that would take the next keys.
  private func Covered() -> String {
    let still = TandemTestReset.WorldStill(this.m_game);
    let open = this.m_system.TestScreens().Open();
    return Equals(still, "") && NotEquals(open, "") ? s"a game screen open (\(open))" : still;
  }

  // The game's own tutorial popup left open (gunner-turret, 2026-12-25: the
  // first armed car's "Weaponized vehicles"): alone, it stops the world until
  // the player's key closes it, and 143 scenarios after it began in a world
  // that stood still. Closed as the game closes one (Popup_IsShown off:
  // PopupsManager.OnUpdateVisibility), its stop unset by its controller; one
  // left with no popup up is unset here.
  public static func CloseTutorial(game: GameInstance) -> Void {
    let ui = GameInstance.GetBlackboardSystem(game).Get(GetAllBlackboardDefs().UIGameData);
    let shown = IsDefined(ui) && ui.GetBool(GetAllBlackboardDefs().UIGameData.Popup_IsShown);
    let times = GameInstance.GetTimeSystem(game);
    let stopped = times.IsTimeDilationActive(n"UI_TutorialPopup");
    if shown {
      ui.SetBool(GetAllBlackboardDefs().UIGameData.Popup_IsShown, false);
    }
    if stopped {
      times.UnsetTimeDilation(n"UI_TutorialPopup", n"None");
    }
    if shown || stopped {
      TandemNative.Log(s"test reset: the game's tutorial popup closed (shown \(shown), its stop on \(stopped))");
    }
  }

  // What holds our V in a conversation ("": nothing): a dialogue hub on our
  // board, or a scene's tier (2 and up: PlayerStateMachine.HighLevel).
  public static func Talk(game: GameInstance, player: ref<PlayerPuppet>) -> String {
    let hubs = TandemDialogue.HubsUp(game);
    if hubs > 0 {
      return s"\(hubs) dialogue hub(s) up:\(TandemDialogue.HubsText(game))";
    }
    let tier = PlayerPuppet.GetSceneTier(player);
    if tier >= 2 && tier <= 5 {
      return s"a scene (tier \(tier))";
    }
    return "";
  }

  // A conversation an earlier scenario left holding our V (the partner's
  // own talk with Viktor at his stool after pair-listen-guest) is left the
  // game's own way, walking off: our V at the field, out of its reach, as a
  // session's reset puts it. A partner kept Viktor's hub up through its
  // reset, and the harness's pick of its first option ("Need to think on
  // replacing my implants.") opened his ripperdoc menu: the world stood
  // still under it, the next join never played and never arrived
  // (pair-listen-romance, 2026-12-21). Whether it is over is read on the
  // ticks after (Tick, step 3). True when our V was moved.
  // At the field already, there is nowhere to walk to: a hub there is in
  // reach of the field, a world object's choice rather than a talk (a
  // partner's hub at the field after pair-arms' session ended, still up 10
  // s after a walk-out to the same spot, 2026-12-21; unnamed then, most
  // likely one of sq026_07_judys' "inspect" choices given back with the
  // session's end: research story.md §13.434). The game ends one of those
  // on a pick or a step out of its shape: the harness picks it (game.sh
  // skip_choices: ChoiceApply until none, a menu it opened shut).
  public static func LeaveTalk(game: GameInstance, player: ref<PlayerPuppet>) -> Bool {
    if !IsDefined(player) {
      return false;
    }
    let talk = TandemTestReset.Talk(game, player);
    if Equals(talk, "") {
      return false;
    }
    let at = player.GetWorldPosition();
    if Vector4.Distance(at, TandemTestReset.Field()) < 10.0 {
      TandemNative.Log(s"test reset: our V is at the field with a choice up (solo, \(talk)): nowhere to walk out to, left to the harness's pick");
      return false;
    }
    TandemTravel.ExpectMove(game, TandemTestReset.Field());
    GameInstance.GetTeleportationFacility(game).Teleport(player, TandemTestReset.Field(), TandemYawAngles(0.0));
    TandemLanding.Guard(game, TandemTestReset.Field(), "the test reset", true, 0u);
    TandemNative.Log(s"test reset: our V walked out of a conversation (solo, \(talk)): at the field");
    return true;
  }

  // (solo) Ready once the vehicles we asked to delete are gone: the plugin
  // deletes them on the game thread's frame through the dispose gate
  // (Entities.reds), a few frames on (step 3, 10 s at most); and, when
  // LeaveTalk walked our V off (`leftTalk`), once its conversation is over.
  public func Defer(line: String, now: Float, leftTalk: Bool) -> Void {
    this.m_deferred = line;
    this.m_leftTalk = leftTalk;
    this.m_step = 3;
    this.m_since = now;
  }

  // (solo) Every body of ours tagged by a test (Tandem.Test: `device
  // crowd`, `npc spawn`, `npc hostile`) or by a session (Tandem.Proxy,
  // Tandem.Adopted: with no session running, none is a proxy any more):
  // how many were asked to go.
  public static func DeleteLeftovers() -> Int32 {
    let entities = GameInstance.GetDynamicEntitySystem();
    let deleted = 0;
    let tags: array<CName> = [n"Tandem.Test", n"Tandem.Proxy", n"Tandem.Adopted"];
    for tag in tags {
      let ids = entities.GetTaggedIDs(tag);
      for id in ids {
        TandemEntities.Delete(id);
        deleted += 1;
      }
    }
    return deleted;
  }

  // Our V's own vehicles out in the world (the car it summoned, one called
  // before it: the garage keeps both), sent away the garage's own way
  // (DespawnPlayerVehicle by the garage's id, as `garage dismiss`): one a
  // scenario left at the summon spot stood in the next one's way
  // (pair-car-gunfight-guest's quadra, the next summoned archer pushed into
  // it, 2026-12-06). One somebody sits in stays (deleting a car with a body
  // in it froze the game, System.reds ProcessLeaving): how many stayed.
  // Our copies of partners' cars (spawned by us, managed) are not the
  // garage's: ClearTestCars and DeleteLeftovers take those.
  // script logic: the reset's sweep of the game's entities, engine calls only.
  public static func SendOwnCarsAway(game: GameInstance, how: String) -> Int32 {
    let system = GameInstance.GetVehicleSystem(game);
    let managed = GameInstance.GetDynamicEntitySystem();
    let all = GameInstance.GetEntityList(game);
    let summoned = TandemSummons.OurCar(game);
    if IsDefined(summoned) {
      ArrayPush(all, summoned);
    }
    let seen: array<Uint64>;
    let sent = 0;
    let kept = 0;
    let names = "";
    for entity in all {
      let car = entity as VehicleObject;
      let id = IsDefined(car) ? car.GetEntityID() : EntityID.FromHash(0ul);
      let hash = EntityID.ToHash(id);
      let ours = IsDefined(car) && car.IsPlayerVehicle() && !managed.IsManaged(id) && system.IsVehiclePlayerUnlocked(car.GetRecordID());
      if ours && !ArrayContains(seen, hash) {
        ArrayPush(seen, hash);
        if VehicleComponent.IsVehicleOccupied(game, car) {
          kept += 1;
        } else {
          system.DespawnPlayerVehicle(TandemGarage.IdOf(game, car.GetRecordID()));
          names += (sent > 0 ? ", " : "") + TandemNames.Of(car.GetRecordID());
          sent += 1;
        }
      }
    }
    if sent > 0 || kept > 0 {
      TandemNative.Log(s"test reset: \(sent) car(s) of ours sent away (\(names)), \(kept) kept: occupied (\(how))");
    }
    return kept;
  }

  // The settle watch from now (tools/scenario.sh waits for its line).
  public func Arm(game: GameInstance, now: Float) -> Void {
    this.m_game = game;
    this.m_watch = true;
    this.m_watchFrom = now;
    this.m_watchStill = now;
    this.m_watchTicks = 0;
    let player = GetPlayer(game);
    if IsDefined(player) {
      this.m_watchLast = player.GetWorldPosition();
    }
  }

  public func Settle(now: Float) -> Void {
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    let at = player.GetWorldPosition();
    // A jump (a teleport, a goto) or a gap between ticks (a loading
    // screen): the world around our V streams in from now.
    let jumped = Vector4.Distance(at, this.m_watchLast) > 5.0;
    let gap = this.m_watchTick > 0.0 && now - this.m_watchTick > 0.5;
    this.m_watchTick = now;
    if (jumped || gap) && !this.m_watch {
      this.m_watch = true;
      this.m_watchFrom = now;
    }
    if !this.m_watch {
      this.m_watchLast = at;
      return;
    }
    if gap || Vector4.Distance(at, this.m_watchLast) > 0.05 {
      this.m_watchStill = now;
      this.m_watchTicks = 0;
    }
    this.m_watchLast = at;
    this.m_watchTicks += 1;
    if now - this.m_watchStill >= 1.0 && this.m_watchTicks >= 4 {
      this.m_watch = false;
      TandemNative.Log(s"teleport: settled at \(FloatToStringPrec(at.X, 2)) \(FloatToStringPrec(at.Y, 2)) \(FloatToStringPrec(at.Z, 2)) after \(FloatToStringPrec(now - this.m_watchFrom, 1)) s");
    }
  }

  public func Busy() -> Bool {
    return this.m_step != 0;
  }

  // Our V on its way to the death screen (TandemRevive.DeathScreen): no
  // reset brings it back, only a new load (tools/scenario.sh stops the
  // game, ensure starts it). Said at once: wheels-host's car blew up under
  // V 1 s before gunner-turret's reset, which healed the dead V, put it at
  // the field, and waited under the death screen (the tick stood still)
  // until the harness gave up (2026-12-06).
  private func Dead() -> Bool {
    if !TandemRevive.DeathScreen(GetPlayer(this.m_game)) {
      return false;
    }
    this.Fail("our V is dead: the death screen is coming or up");
    return true;
  }

  private func Fail(why: String) -> Void {
    this.m_step = 0;
    this.m_menuFrames = 0;
    TandemNative.Log(s"test reset: failed (\(why))");
  }

  // Every frame, the world paused or not (TandemPause.Frame): the tick that
  // runs the reset stands still while a menu pauses the world, so a reset
  // under one fails here instead of never answering: our V dying (its death
  // screen opens 3 s later), or our pause menu up for 120 frames.
  public func Frame(menuOpen: Bool) -> Void {
    if this.m_step == 0 || this.Dead() {
      return;
    }
    this.m_menuFrames = menuOpen ? this.m_menuFrames + 1 : 0;
    if this.m_menuFrames >= 120 {
      this.Fail("our pause menu is open over the world");
    }
  }

  // Everything that needs no waiting: abilities, test worlds, holds, life,
  // health, effects, police, the tests' NPCs and cars.
  // The world variants a test switched, as they were (HostWorld.reds).
  private static func WorldAgain(game: GameInstance) -> Void {
    let story = TandemStorySystem.Get(game);
    let world: ref<TandemHostWorld> = IsDefined(story) ? story.HostWorld() : null;
    if IsDefined(world) {
      world.ClearTest();
    }
  }

  private func Clear(now: Float) -> Void {
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    if IsDefined(this.m_system) {
      this.m_system.ClearTestState();
      if IsDefined(this.m_system.Travel()) {
        this.m_system.Travel().ForgetChosen();
      }
      if IsDefined(this.m_system.Presence()) {
        this.m_system.Presence().Pretend(-1);
      }
      let summons = this.m_system.Summons();
      if IsDefined(summons) {
        summons.ClearTest();
      }
      let traffic = this.m_system.Traffic();
      if IsDefined(traffic) {
        traffic.ClearTest();
      }
    }
    TandemBladeTest.ArmsReset(player);
    let corpses = TandemCorpses.Of(this.m_game);
    if IsDefined(corpses) {
      corpses.ClearTest();
    }
    // Story: no test private scene, no test quest freeze.
    TandemStorySystem.Get(this.m_game).Command("story private off");
    TandemStorySystem.Get(this.m_game).Command("story hub off");
    TandemStorySystem.Get(this.m_game).Command("quest freeze off");
    TandemTestReset.RecordAgain();
    TandemTestReset.WorldAgain(this.m_game);
    // No test of interiors we cannot load (story spectate missing on).
    let spectate = TandemStorySystem.Get(this.m_game).Spectate();
    if IsDefined(spectate) {
      spectate.ClearTest();
    }
    // Back in our V's body: no camera, turret or car a scenario left it in
    // (RemoteView.reds; the game's own way out, as a quest ends one).
    // A partner's optics too (Optics.reds: its camera, its holds).
    TandemOptics.LeaveForReset(this.m_game);
    let remote = TandemRemoteView.Ours(this.m_game);
    if remote.on {
      TakeOverControlSystem.ReleaseControlOfRemoteControlledVehicle(this.m_game, player.GetEntityID());
      TakeOverControlSystem.ReleaseControl(this.m_game);
      TandemNative.Log(s"test reset: out of our V's remote view (\(TandemRemoteView.SortName(remote.sort)))");
    }
    // Our V's own god mode from "god on" or "god immortal" (GodMode.reds),
    // and the revive's V kept up by it.
    let revive = TandemRevive.Of(this.m_game);
    if IsDefined(revive) {
      revive.TestImmortal(false);
    }
    let gods = GameInstance.GetGodModeSystem(this.m_game);
    gods.RemoveGodMode(player.GetEntityID(), gameGodModeType.Invulnerable, n"Default");
    gods.RemoveGodMode(player.GetEntityID(), gameGodModeType.Immortal, n"Default");
    TandemGodMode.Set(this.m_game, player, 0);
    // Healed, and what keeps hurting or slowing it gone.
    GameInstance.GetStatPoolsSystem(this.m_game).RequestSettingStatPoolValue(Cast<StatsObjectID>(player.GetEntityID()), gamedataStatPoolType.Health, 100.0, null, true);
    StatusEffectHelper.RemoveAllStatusEffectsByType(player, gamedataStatusEffectType.Bleeding);
    StatusEffectHelper.RemoveAllStatusEffectsByType(player, gamedataStatusEffectType.Burning);
    StatusEffectHelper.RemoveAllStatusEffectsByType(player, gamedataStatusEffectType.Crippled);
    StatusEffectHelper.RemoveAllStatusEffectsByType(player, gamedataStatusEffectType.Poisoned);
    StatusEffectHelper.RemoveAllStatusEffectsByType(player, gamedataStatusEffectType.Electrocuted);
    StatusEffectHelper.RemoveAllStatusEffectsByType(player, gamedataStatusEffectType.EMP);
    StatusEffectHelper.RemoveAllStatusEffectsByType(player, gamedataStatusEffectType.Blind);
    StatusEffectHelper.RemoveAllStatusEffectsByType(player, gamedataStatusEffectType.Stunned);
    StatusEffectHelper.RemoveAllStatusEffectsByType(player, gamedataStatusEffectType.Wounded);
    StatusEffectHelper.RemoveAllStatusEffectsByType(player, gamedataStatusEffectType.Pain);
    StatusEffectHelper.RemoveAllStatusEffectsByType(player, gamedataStatusEffectType.Exhausted);
    StatusEffectHelper.RemoveAllStatusEffectsByType(player, gamedataStatusEffectType.Deafened);
    TandemTestReset.CalmFighters(player);
    // The phone kept away by the save's background scene (phone-link, -ring
    // and -trade found NoPhone and PhoneInterrupted on: GameplayRestriction
    // .NoPhone, .PhoneInterrupted and BaseStatusEffect.PhoneInterrupted,
    // 2026-11-29): lifted as the quest lifts its restrictions, removed.
    if StatusEffectSystem.ObjectHasStatusEffectWithTag(player, n"NoPhone") || StatusEffectSystem.ObjectHasStatusEffectWithTag(player, n"PhoneInterrupted") {
      StatusEffectHelper.RemoveStatusEffect(player, t"GameplayRestriction.NoPhone");
      StatusEffectHelper.RemoveStatusEffect(player, t"GameplayRestriction.PhoneInterrupted");
      StatusEffectHelper.RemoveStatusEffect(player, t"BaseStatusEffect.PhoneInterrupted");
      TandemNative.Log("test reset: the phone's restrictions lifted (NoPhone, PhoneInterrupted)");
    }
    // The props tests moved, back where they first stood (Props.reds).
    let props = TandemPropSync.Get(this.m_game);
    if IsDefined(props) {
      let back = props.PutBackForTest();
      if back > 0 {
        TandemNative.Log(s"test reset: \(back) prop(s) put back where they stood");
      }
    }
    // Police: the game's own de-escalation (as the mask cyberware asks it).
    let police = GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"PreventionSystem") as PreventionSystem;
    if IsDefined(police) {
      // A test's "police off" lifted (a no-op when none holds it).
      TandemPolice.Switch(police, true);
    }
    if IsDefined(police) && police.IsChasingPlayer() {
      let calm = new PreventionForceDeescalateRequest();
      calm.fakeBlinkingDuration = 0.5;
      calm.telemetryInfo = "TandemTestReset";
      police.QueueRequest(calm);
      TandemNative.Log("test reset: police asked to stand down");
    }
  }

  // The NPCs fighting our V let it go, as Emergency Cloaking makes them
  // (PlayerPuppet.OnActivateOpticalCamoToExitCombatEvent: their memory
  // wiped). soak-guest left V in combat at 40 %; the next scenario's
  // join found it flatlined behind the death menu (spectate-guest, b30).
  public static func CalmFighters(player: ref<PlayerPuppet>) -> Void {
    let calmed = 0;
    for npc in player.GetNPCsAroundObject(TandemNpcs.Range()) {
      let tracker = npc.GetTargetTrackerComponent();
      let threat: TrackedLocation; // assigned on every path
      if IsDefined(tracker) && !npc.IsDead() && tracker.ThreatFromEntity(player, threat) {
        StatusEffectHelper.ApplyStatusEffect(npc, t"BaseStatusEffect.MemoryWipeExitCombat");
        calmed += 1;
      }
    }
    if calmed > 0 {
      TandemNative.Log(s"test reset: \(calmed) NPC(s) hunting our V let it go (memory wiped)");
    }
  }

  public func Tick(now: Float) -> Void {
    this.Settle(now);
    if this.m_step == 0 {
      return;
    }
    let screens = this.m_system.TestScreens();
    screens.Tick(this.m_game, now);
    // No game screen over the world (8 s at most: then the reset fails, by
    // its name).
    if this.m_step == 3 && !screens.Shut(now) && now - this.m_since < 8.0 {
      return;
    }
    if this.m_step == 3 {
      let waiting = TandemWheels.VehiclesWaiting() + TandemWheels.BodiesLeaving() + TandemStyleTest.Waits(GetPlayer(this.m_game));
      let unwell = TandemTestReset.Unwell(this.m_game, GetPlayer(this.m_game));
      let settled = Equals(unwell, "") || now - this.m_since > TandemTestReset.SoloSettle();
      // Out of the conversation it left (LeaveTalk): its scene ends a few
      // frames after our V is gone, 10 s at most.
      let talk = this.m_leftTalk ? TandemTestReset.Talk(this.m_game, GetPlayer(this.m_game)) : "";
      if NotEquals(talk, "") && now - this.m_since <= 10.0 {
        return;
      }
      if settled && (waiting == 0 || now - this.m_since > 10.0) {
        this.m_step = 0;
        let still = waiting > 0 ? s" (\(waiting) car(s) or bodies of ours still being deleted)" : "";
        if Equals(unwell, "") && NotEquals(talk, "") {
          unwell = s"still in a conversation after leaving it: \(talk)";
        }
        if Equals(unwell, "") {
          unwell = this.Covered();
        }
        if NotEquals(unwell, "") {
          // Dead, down or not healed: the harness restarts this game.
          TandemNative.Log(s"test reset: failed (solo: \(unwell))\(still)");
          return;
        }
        TandemNative.Log(this.m_deferred + still);
      }
      return;
    }
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    let mounting = GameInstance.GetMountingFacility(this.m_game);
    let workspots = GameInstance.GetWorkspotSystem(this.m_game);
    if this.m_step == 1 {
      // Out of any vehicle (an instant unmount, then the workspot's own
      // exit) and any workspot (sitting, a device).
      let car: wref<VehicleObject>;
      let mounted = mounting.IsMountedToAnything(player.GetEntityID());
      if mounted && now - this.m_since >= 1.0 * Cast<Float>(this.m_tries) {
        if VehicleComponent.GetVehicle(this.m_game, player, car) && IsDefined(car) {
          let slot = n"None";
          VehicleComponent.GetMountedSlotName(this.m_game, player, slot);
          if this.m_tries == 0 {
            TandemVehicles.Unseat(this.m_game, player, car.GetEntityID(), slot);
          } else {
            workspots.UnmountFromVehicle(car, player, true);
          }
          TandemNative.Log(s"test reset: out of the vehicle (\(NameToString(slot)), try \(this.m_tries + 1))");
        }
        this.m_tries += 1;
      }
      if workspots.IsActorInWorkspot(player) && this.m_tries < 3 {
        workspots.StopInDevice(player);
        this.m_tries += 1;
        TandemNative.Log("test reset: out of the workspot");
      }
      let free = !mounted && !workspots.IsActorInWorkspot(player);
      if free || now - this.m_since > 5.0 {
        if !free {
          ArrayPush(this.m_left, mounted ? "still mounted" : "still in a workspot");
        }
        if this.m_solo {
          this.m_step = 0;
          TandemTestReset.Solo(this.m_system, free ? "" : (mounted ? "still mounted" : "still in a workspot"));
          return;
        }
        // Cars are deleted once nobody sits in them (deleting a car with a
        // body in it froze the game, System.reds ProcessLeaving), our own
        // sent away.
        if IsDefined(this.m_system) {
          this.m_system.ClearTestCars();
        }
        let kept = TandemTestReset.SendOwnCarsAway(this.m_game, "session");
        if kept > 0 {
          ArrayPush(this.m_left, s"\(kept) car(s) of ours kept: occupied");
        }
        TandemTravel.ExpectMove(this.m_game, TandemTestReset.Field());
        this.m_wasNear = Vector4.Distance(player.GetWorldPosition(), TandemTestReset.Field()) < 3.0;
        GameInstance.GetTeleportationFacility(this.m_game).Teleport(player, TandemTestReset.Field(), TandemYawAngles(0.0));
        // From wherever the last scenario left V (the ground streams in).
        TandemLanding.Guard(this.m_game, TandemTestReset.Field(), "the test reset", true, 0u);
        this.m_step = 2;
        this.m_since = now;
        this.m_stillSince = now;
        this.m_lastTick = now;
        this.m_last = player.GetWorldPosition();
      }
      return;
    }
    // At the field: standing still on the ground for a while, the world
    // around streamed (no engine signal for that: time and a body that has
    // stopped falling). A gap between ticks (a loading screen) is no
    // stillness: the world was not running. 3 s at least after a move from
    // afar; from the field itself (within 3 m: nothing new to stream) 0.5 s.
    let at = player.GetWorldPosition();
    if Vector4.Distance(at, this.m_last) > 0.05 || now - this.m_lastTick > 0.5 {
      this.m_stillSince = now;
    }
    this.m_last = at;
    this.m_lastTick = now;
    let near = Vector4.Distance(at, TandemTestReset.Field()) < 3.0;
    let least = this.m_wasNear ? 0.5 : 3.0;
    // (and our vehicles' gated deletions done: Entities.reds)
    let settled = now - this.m_since >= least && now - this.m_stillSince >= 1.5 && near && TandemWheels.VehiclesWaiting() + TandemWheels.BodiesLeaving() + TandemStyleTest.Waits(player) == 0;
    if !settled && now - this.m_since < 20.0 || !screens.Shut(now) && now - this.m_since < 8.0 {
      return;
    }
    this.Finish(player, near && settled, at);
  }

  private func Finish(player: ref<PlayerPuppet>, placed: Bool, at: Vector4) -> Void {
    this.m_step = 0;
    let psm = GameInstance.GetBlackboardSystem(this.m_game).GetLocalInstanced(player.GetEntityID(), GetAllBlackboardDefs().PlayerStateMachine);
    let onFoot = !GameInstance.GetMountingFacility(this.m_game).IsMountedToAnything(player.GetEntityID());
    if IsDefined(psm) {
      let defs = GetAllBlackboardDefs();
      // HighLevel 1 is exploration, free play (docs/research/coop-scenes.md
      // §1); a scene holds V from tier 2. At tier 1 the scene system may
      // still count V in a quest's background scene: said apart.
      let level = psm.GetInt(defs.PlayerStateMachine.HighLevel);
      let scenes = GameInstance.GetSceneSystem(this.m_game).GetScriptInterface();
      if level >= 2 && level <= 5 {
        ArrayPush(this.m_left, s"in a scene (tier \(level))");
      } else if IsDefined(scenes) && scenes.IsEntityInScene(player.GetEntityID()) {
        ArrayPush(this.m_left, s"in a background scene (tier \(level))");
      }
      if psm.GetInt(defs.PlayerStateMachine.Combat) == 1 {
        // Hunted again since Clear (or by NPCs that came): let go again.
        TandemTestReset.CalmFighters(player);
        ArrayPush(this.m_left, "in combat");
      }
      if psm.GetInt(defs.PlayerStateMachine.Takedown) != 0 {
        ArrayPush(this.m_left, "grappling");
      }
      if psm.GetInt(defs.PlayerStateMachine.BodyCarrying) != 0 {
        ArrayPush(this.m_left, "carrying a body");
      }
      if psm.GetInt(defs.PlayerStateMachine.Vitals) != 0 {
        ArrayPush(this.m_left, "not alive");
      }
    }
    // A seat's restrictions on a V no seat holds (Vehicles.reds
    // LiftLeftSeatRestrictions): a V put out of a wreck while down kept the
    // seat's DriverCombatFirearms through every reset, and arms-guest drew
    // nothing (revive-wreck, 2026-12-06).
    if onFoot {
      let lifted = TandemVehicles.LiftLeftSeatRestrictions(player);
      if StrLen(lifted) > 0 {
        TandemNative.Log(s"test reset: a seat's restrictions taken off our V on foot (\(lifted))");
      }
    }
    let police = GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"PreventionSystem") as PreventionSystem;
    if IsDefined(police) && police.IsChasingPlayer() {
      ArrayPush(this.m_left, s"police heat \(police.GetHeatStageAsInt())");
    }
    let still = this.Covered();
    if this.m_system.TestScreens().Unanswered() {
      ArrayPush(this.m_left, "the game's popups said nothing");
    }
    let phone = GameInstance.GetBlackboardSystem(this.m_game).Get(GetAllBlackboardDefs().UI_ComDevice);
    if IsDefined(phone) && (phone.GetBool(GetAllBlackboardDefs().UI_ComDevice.isDisplayingMessage) || phone.GetBool(GetAllBlackboardDefs().UI_ComDevice.ContactsActive)) {
      ArrayPush(this.m_left, "the phone open");
    }
    if GameInstance.GetTimeSystem(this.m_game).IsTimeDilationActive() {
      ArrayPush(this.m_left, "time dilated");
    }
    let shed = TandemGrabs.ShedVictimEffects(player);
    if shed > 0 {
      TandemNative.Log(s"test reset: \(shed) boss grab effect(s) off our V");
    }
    let pools = GameInstance.GetStatPoolsSystem(this.m_game);
    let health = pools.GetStatPoolValue(Cast<StatsObjectID>(player.GetEntityID()), gamedataStatPoolType.Health, true);
    // A V downed when the reset began stood up at its revive's health
    // (40 %), after Clear healed it: healed again.
    if health < 99.0 && !player.IsDead() {
      pools.RequestSettingStatPoolValue(Cast<StatsObjectID>(player.GetEntityID()), gamedataStatPoolType.Health, 100.0, null, true);
      TandemNative.Log(s"test reset: our V healed again (at \(RoundF(health)) %)");
      health = pools.GetStatPoolValue(Cast<StatsObjectID>(player.GetEntityID()), gamedataStatPoolType.Health, true);
    }
    if health < 99.0 {
      ArrayPush(this.m_left, s"health \(RoundF(health)) %");
    }
    if pools.GetStatPoolMaxPointValue(Cast<StatsObjectID>(player.GetEntityID()), gamedataStatPoolType.Health) <= 0.0 {
      ArrayPush(this.m_left, "a maximum health of 0");
    }
    let deleting = TandemWheels.VehiclesWaiting() + TandemWheels.BodiesLeaving();
    if deleting > 0 {
      ArrayPush(this.m_left, s"\(deleting) car(s) or bodies of ours still being deleted");
    }
    // A car `garage armed` lent, locked again: sent away when V left its
    // seat, gone since (Garage.reds ReturnLent).
    TandemStorySystem.Get(this.m_game).ReturnLentCar();
    let leftover = "";
    for item in this.m_left {
      leftover += ", " + item;
    }
    if placed && onFoot && NotEquals(still, "") {
      TandemNative.Log(s"test reset: failed (on foot, at the test field, \(still)\(leftover))");
    } else if placed && onFoot {
      // A scenario answers for the fallbacks taken from here on
      // (tools/scenario.sh: none it did not declare).
      TandemDegraded.ResetFallbacks();
      TandemNoticeLine.Clear();
      TandemNative.Log(s"test reset: ready (on foot, at the test field\(leftover))");
    } else {
      let foot = onFoot ? "on foot" : "not on foot";
      let spot = s"at \(at.X) \(at.Y) \(at.Z), not settled at the test field";
      if placed {
        spot = "at the test field";
      }
      TandemNative.Log(s"test reset: failed (\(foot), \(spot)\(leftover))");
    }
  }
}
