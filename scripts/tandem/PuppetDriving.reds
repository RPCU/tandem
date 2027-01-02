// Each puppet's tick: its look and what it holds, its seat and its car's
// copy, its pose, movement controller and arrival (core's puppets::*Step
// rules, TandemPuppetRules), for TandemSystem's tick. Out of System.reds,
// so that a change here re-runs only the scenarios that check it
// (tools/scenario-inputs.py).
public abstract class TandemPuppetDriving {
  // Each puppet, each tick: what it is due (core's puppets::*Step rules,
  // TandemPuppetRules), in this order: its look and what it holds, its seat
  // and its car's copy, its pose, controller and arrival, its group.
  public static func DrivePuppets(system: ref<TandemSystem>) -> Void {
    let entities = GameInstance.GetDynamicEntitySystem();
    for puppet in system.m_puppets {
      TandemPuppetDriving.DriveLook(system, puppet, entities);
      TandemPuppetDriving.DriveSeat(system, puppet);
      TandemPuppetDriving.DriveBody(system, puppet, entities);
      TandemPuppetDriving.DriveContact(system, puppet, entities);
      TandemPuppetDriving.DriveObstacle(system, puppet, entities);
      if !puppet.grouped {
        system.Group(puppet);
      }
    }
  }

  // Its look (dressed, again on a change, a stand-in looked for) and what
  // it holds (DrivePuppets).
  public static func DriveLook(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, entities: ref<DynamicEntitySystem>) -> Void {
    let look = TandemPuppetRules.LookStep(puppet.dressed, TandemNative.RemoteAppearanceChanges(puppet.player) != puppet.appearanceChanges, puppet.bodyOn, puppet.lookRetryAt, system.Now());
    if look == 1 {
      system.Dress(puppet);
    } else if look == 2 {
      system.Redress(puppet);
    } else if look == 3 {
      // Hidden for want of a body: a stand-in may be known by now (a
      // player of that body joined).
      puppet.lookRetryAt = system.Now() + 2.0;
      let entity = entities.GetEntity(puppet.id);
      if IsDefined(entity) && TandemPuppetRules.StandsIn(puppet.record) {
        system.StandIn(puppet, entity, "still no look");
      }
    }
    TandemDressing.Drive(system, puppet);
    TandemDressing.CheckHead(system, puppet);
    // A grenade's copy waiting in its left hand (Throws.reds LaunchGrenade):
    // its hands wait for it to be thrown.
    let throws = TandemThrows.Of(system.GetGameInstance());
    let busy = IsDefined(throws) && throws.HoldsLeftHand(puppet.player);
    let arm = TandemPuppetRules.ArmStep(puppet.dressed, TandemNative.RemoteHeldChanges(puppet.player) != puppet.heldChanges, puppet.armCheckAt, system.Now(), busy);
    if arm == 1 {
      system.Rearm(puppet, false);
    } else if arm == 2 {
      system.CheckArmed(puppet);
    }
    // Its own arms against an arm cyberware drawn in its hand (Arms.reds).
    if puppet.dressed {
      TandemOutfit.Feet(puppet, entities.GetEntity(puppet.id));
      TandemArms.Drive(system, puppet, entities.GetEntity(puppet.id) as GameObject);
    }
  }

  // Its seat (changed, tried, checked) and its car's copy (DrivePuppets).
  public static func DriveSeat(system: ref<TandemSystem>, puppet: ref<TandemPuppet>) -> Void {
    // First: the tick its exit ends still counts as at the wheel.
    TandemSeats.HoldWheel(system, puppet);
    TandemSeats.Settle(system, puppet);
    // A move of the engine's (into or out of its seat) whose time is up.
    if puppet.seatMoveUntil > 0.0 && system.Now() >= puppet.seatMoveUntil {
      TandemSeats.EndMove(system, puppet, false);
    }
    if TandemPuppetRules.Reseats(puppet.dressed, TandemNative.RemoteSeatChanges(puppet.player) != puppet.seatChanges) {
      TandemSeats.Reseat(system, puppet);
    }
    let seat = TandemPuppetRules.SeatStep(puppet.wantsSeat, puppet.seatRetryAt, EntityID.IsDefined(puppet.seatedIn), puppet.seatCheckAt, system.Now());
    if seat == 1 {
      TandemSeats.TrySeat(system, puppet);
    } else if seat == 2 {
      TandemSeats.CheckSeat(system, puppet);
    }
    if TandemPuppetRules.FollowsCar(EntityID.IsDefined(puppet.car), puppet.car == system.m_wheel) && !system.DrivenByOther(puppet.car, puppet.player) && !system.RolledByWord(puppet.car) {
      let car = TandemTraffic.Body(system.GetGameInstance(), puppet.car);
      if IsDefined(car) {
        TandemSeats.FollowCar(system, puppet, car);
      }
    }
    TandemPillion.DriveHold(system, puppet);
  }

  // Its pose, its movement controller (back on foot, attached when wanted,
  // a snap) and its arrival's fade (DrivePuppets).
  public static func DriveBody(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, entities: ref<DynamicEntitySystem>) -> Void {
    // (mirror experiment: nothing of ours drives the body but the mirror)
    let mirror = TandemNative.IsMirror();
    if TandemPuppetRules.Posed(puppet.dressed, mirror) {
      system.Pose(puppet);
    }
    if TandemPuppetRules.ReattachDue(puppet.controlled, puppet.reattachAt, system.Now()) && !GameInstance.GetMountingFacility(system.GetGameInstance()).IsMountedToAnything(puppet.id) {
      TandemPuppetDriving.Attach(puppet, entities);
    }
    TandemPuppetDriving.WatchLost(system, puppet, entities, mirror);
    if TandemPuppetRules.ControllerDue(mirror, puppet.controlled && puppet.lostAt <= 0.0, TandemNative.WantsController(puppet.player), puppet.seatMoveUntil > 0.0 || TandemSeats.Seen(system, puppet) != 0 || TandemSeats.InBetween(system, puppet)) {
      TandemPuppetDriving.Attach(puppet, entities);
    }
    TandemPuppetDriving.KeepBody(system, puppet, entities, mirror);
    TandemPuppetDriving.OnFoot(system, puppet, entities, mirror);
    TandemGlitch.Follow(system, puppet);
    // (TakeSnap takes the snap: asked only of a controlled body.)
    if puppet.controlled && TandemNative.TakeSnap(puppet.player) {
      TandemPuppetDriving.SnapPuppet(system, puppet);
    }
    if TandemPuppetRules.ArrivalDue(puppet.arrivalAt, system.Now()) && TandemGlitch.Comes(system, puppet) {
      // Its glitch has begun: shown under it, never before.
      puppet.arrivalAt = system.Now() + 0.06;
    } else if TandemPuppetRules.ArrivalDue(puppet.arrivalAt, system.Now()) {
      puppet.arrivalAt = 0.0;
      TandemVisibility.Show(system.GetGameInstance(), puppet.player, n"arrival", TandemPuppetDriving.ArrivalFade());
      TandemNative.Log(s"player \(puppet.player): arrived, faded in");
    }
    TandemSeats.LatePose(system, puppet);
  }

  // Our movement controller on its body, the engine's offer taken
  // (ControllerDue) or back on foot after a seat (ReattachDue): either way,
  // back from a seat says so in one line (seat-moves read ReattachDue's
  // alone, and the engine's offer came first once the exit no longer let it
  // in early, 2026-12-21).
  public static func Attach(puppet: ref<TandemPuppet>, entities: ref<DynamicEntitySystem>) -> Void {
    let body = entities.GetEntity(puppet.id);
    if !IsDefined(body) {
      return;
    }
    // (Handed over is not on: the game's own, left on the body, keeps it off.)
    let handed = TandemNative.AttachController(puppet.player, body);
    let driver = TandemNative.BodyDriver(body);
    puppet.controlled = handed && driver == 1;
    if puppet.controlled {
      puppet.lostAt = 0.0;
    }
    if puppet.reattachAt > 0.0 {
      puppet.reattachAt = 0.0;
      TandemNative.Log(s"player \(puppet.player): on foot again, movement controller back (\(puppet.controlled))\(TandemPuppetDriving.DriverText(driver))");
    }
  }

  // (the log) Whose controller a body has, when not ours.
  public static func DriverText(driver: Int32) -> String {
    return driver == 1 ? "" : driver == 0 ? ", none on its body" : s", the game's own on its body (type \(driver - 2))";
  }

  // (the log) Whether the engine has it in a ragdoll.
  private static func Fallen(body: ref<ScriptedPuppet>) -> String {
    let npc = body as NPCPuppet;
    return IsDefined(npc) && npc.IsRagdolling() ? ", ragdolling" : "";
  }

  // How long a reaction of the game's may have the body before it is taken for
  // stuck, in seconds: a car's touch had it for under 4.9 (garage-summon,
  // 2026-12-26).
  public static func ReactionMost() -> Float {
    return 8.0;
  }

  // Our controller taken from its body by the game's own (a hit's reaction),
  // no seat in it (core puppets::LostController). While the reaction plays, its
  // controller has a priority and the engine refuses ours: waited for. Once it
  // is over the idle one is on the body, which has none: ours is handed over
  // then (the engine's offer, ControllerDue, does not always come). Lost for
  // good, the body is watched as one out of a seat is (OnFoot, which waits for
  // it to be up).
  // script logic: gathers whose controller the body has for the core's rules
  public static func WatchLost(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, entities: ref<DynamicEntitySystem>, mirror: Bool) -> Void {
    let now = system.Now();
    if mirror || puppet.footAt > 0.0 || now < puppet.lostCheckAt {
      return;
    }
    puppet.lostCheckAt = now + TandemPuppetRules.LostCheck();
    let body = entities.GetEntity(puppet.id) as ScriptedPuppet;
    let driver = IsDefined(body) ? TandemNative.BodyDriver(body) : 1;
    // (Handed over and refused, it is not ours, and still lost.)
    let had = puppet.controlled || puppet.lostAt > 0.0;
    if !IsDefined(body) || !TandemPuppetRules.LostController(had, driver == 1, TandemPuppetDriving.Placed(system, puppet, body)) {
      puppet.lostAt = 0.0;
      return;
    }
    if puppet.lostAt <= 0.0 {
      puppet.lostAt = now;
    }
    let lostFor = now - puppet.lostAt;
    if driver == 2 {
      TandemPuppetDriving.Attach(puppet, entities);
      if puppet.controlled {
        TandemNative.Log(s"player \(puppet.player): our controller back on its body, \(lostFor) s after the game's own was seen on it");
        return;
      }
    }
    if driver > 2 ? lostFor >= TandemPuppetDriving.ReactionMost() : TandemPuppetRules.LostForGood(lostFor) {
      puppet.lostAt = 0.0;
      // (Not ours any more, or OnFoot would hand it back here.)
      puppet.controlled = false;
      puppet.footFree = false;
      puppet.footAt = now;
      puppet.footAgain = 0.0;
      TandemNative.Log(s"player \(puppet.player): our controller gone from its body\(TandemPuppetDriving.DriverText(driver))\(TandemPuppetDriving.Fallen(body)): watched until it is back");
    }
  }

  // Something else than our controller places its body: a seat, a workspot, an
  // activity.
  private static func Placed(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, body: ref<ScriptedPuppet>) -> Bool {
    let game = system.GetGameInstance();
    return TandemSeats.Wants(puppet) != 0 || GameInstance.GetMountingFacility(game).IsMountedToAnything(puppet.id) || GameInstance.GetWorkspotSystem(game).IsActorInWorkspot(body) || IsDefined(system.m_activities) && system.m_activities.Busy(puppet.player);
  }

  // The game's idle controller, of no priority, on a body about to be built again:
  // the reaction ended since ours was refused (traffic-hack, 2026-12-27). Handed over
  // once more; true if it took (OnFoot goes on watching it). Once for each watch
  // (`footAt`): the idle one back after that, its body is built again and said.
  private static func TakesIdle(puppet: ref<TandemPuppet>, entities: ref<DynamicEntitySystem>, driver: Int32) -> Bool {
    if driver != 2 || puppet.footIdle == puppet.footAt {
      return false;
    }
    puppet.footIdle = puppet.footAt;
    TandemPuppetDriving.Attach(puppet, entities);
    return puppet.controlled;
  }

  // Out of its seat and on foot: watched until our controller is seen on its
  // body for a while (core puppets::FootStep). The engine leaves its own on
  // some, which stood frozen until their player left; the script took them for
  // moved. Handed over once more, then its body is built again. Its stance is
  // set right too: its mind goes on in a vehicle's.
  // script logic: gathers what the engine says for the rule and does its answer
  public static func OnFoot(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, entities: ref<DynamicEntitySystem>, mirror: Bool) -> Void {
    let body = entities.GetEntity(puppet.id) as NPCPuppet;
    if puppet.footAt <= 0.0 || mirror || !IsDefined(body) {
      return;
    }
    let game = system.GetGameInstance();
    let now = system.Now();
    let busy = IsDefined(system.m_activities) && system.m_activities.Busy(puppet.player);
    if TandemSeats.Wants(puppet) != 0 || GameInstance.GetMountingFacility(game).IsMountedToAnything(puppet.id) || busy || TandemNative.RemoteLife(puppet.player) != 0 {
      // Not on its own feet yet, or something else has its body.
      puppet.footAt = now;
      return;
    }
    if Equals(body.GetStanceStateFromBlackboard(), gamedataNPCStanceState.Vehicle) {
      puppet.stance = gamedataNPCStanceState.Invalid;
    }
    let driver = TandemNative.BodyDriver(body);
    if driver <= 2 {
      puppet.footFree = true;
    } else if puppet.footFree {
      // Free of its seat's, then taken by a reaction, before ours was on it
      // (wheels-guest) or after (police-host-roadblock, 2026-12-26: a car's
      // touch): not one a seat left. Its end is waited for (WatchLost).
      puppet.footFree = false;
      puppet.footAt = 0.0;
      puppet.footAgain = 0.0;
      puppet.lostAt = now;
      puppet.lostCheckAt = 0.0;
      return;
    }
    let act = TandemPuppetRules.FootStep(driver == 1, now - puppet.footAt, puppet.footAgain > 0.0 ? now - puppet.footAgain : -1.0, TandemSummons.InView(game, body));
    if act == 1 {
      puppet.footAgain = now;
      TandemNative.Log(s"player \(puppet.player): on foot, not moved by our controller\(TandemPuppetDriving.DriverText(driver)): handed over again");
      puppet.reattachAt = now;
      TandemPuppetDriving.Attach(puppet, entities);
    } else if act == 2 && TandemPuppetDriving.TakesIdle(puppet, entities, driver) {
      TandemNative.Log(s"player \(puppet.player): the game's idle controller alone on its body: ours again, no new body");
    } else if act == 2 {
      puppet.footAt = 0.0;
      TandemDegraded.Fallback("seat stuck", s"player \(puppet.player): on foot, its body frozen\(TandemPuppetDriving.DriverText(driver))\(TandemPuppetDriving.Fallen(body)): its body built again");
      system.AskRebuild(puppet.player);
    } else if act == 3 {
      puppet.footAt = 0.0;
      TandemNative.Log(s"player \(puppet.player): stands on foot, our controller on its body");
    }
  }

  // A partner's body never ragdolls: a car it touches (a parked van, traffic-hack
  // 2026-12-27) throws it down here alone, its ragdoll takes it from ours by its
  // priority, and with its brain off nothing gets it up in time: frozen 8 s, then
  // built again. Falls are its player's word (their poses). Asked each tick: the
  // game turns the component on again (an effect's end, OnGodModeChanged). One in a
  // ragdoll already is let end (WatchLost). Set for as long as it is a partner's body,
  // never set back: such a body is deleted as it stops being one (System.reds Leave).
  private static func NoRagdoll(puppet: ref<TandemPuppet>, body: ref<NPCPuppet>) -> Void {
    if !IsDefined(body) {
      return;
    }
    body.tandemPartner = puppet.player;
    // (One dead to our game too: a boss's finisher ends so, and its death turns the
    // component on, boss-cerberus 2026-12-29.)
    if body.TandemRagdollOn() && !body.IsRagdolling() {
      body.SetDisableRagdoll(true);
      TandemNative.LogDebug(s"player \(puppet.player): its body's ragdoll off\(body.IsDead() ? " (dead to our game)" : "")");
    }
  }

  // Its body kept by our controller against the game's own controllers
  // (core puppets::KeepsBody; the plugin's AttachController hook refuses
  // one of no priority, and lets one in while the puppet is seated, riding
  // or held): an NPC's knife hits on the guest's copy took the slot from
  // ours on the host and kept it, the copy pushed 7 m off the guest's V,
  // and the guest's block met swings from a proxy that faced that copy
  // instead (pair-blade-deflect 2026-12-06, research §13.219). Told on a
  // change, and again on a new body (the plugin's slot starts unkept).
  public static func KeepBody(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, entities: ref<DynamicEntitySystem>, mirror: Bool) -> Void {
    let body = entities.GetEntity(puppet.id) as ScriptedPuppet;
    let keep = false;
    if IsDefined(body) {
      TandemPuppetDriving.NoRagdoll(puppet, body as NPCPuppet);
      let mounted = GameInstance.GetMountingFacility(system.GetGameInstance()).IsMountedToAnything(puppet.id);
      let inSpot = GameInstance.GetWorkspotSystem(system.GetGameInstance()).IsActorInWorkspot(body);
      let busy = IsDefined(system.m_activities) && system.m_activities.Busy(puppet.player);
      keep = TandemPuppetRules.KeepsBody(mirror, puppet.controlled, mounted, inSpot, busy);
    }
    if Equals(keep, puppet.keepsBody) && puppet.id == puppet.keptBody {
      return;
    }
    puppet.keepsBody = keep;
    puppet.keptBody = puppet.id;
    TandemNative.KeepPuppetController(puppet.player, keep);
    TandemNative.LogDebug(s"player \(puppet.player): its body \(keep ? "kept by our controller" : "free for the game's controllers")");
  }

  // Its collider against our V (core puppets::ColliderOff): off while our V
  // touches it, on again once apart. Each game puts its copy of the other V
  // where that V was a few frames ago: two Vs on one spot, each walked into
  // by the other's copy from behind, shoved each other 104 m down a street
  // (pair-glass, 2026-12-01). Vanilla's own switch for a body that must
  // not push (NPCPuppet.DisableCollision, a carried body's), so a
  // downed or ragdolled body keeps vanilla's say on it.
  public static func DriveContact(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, entities: ref<DynamicEntitySystem>) -> Void {
    let body = entities.GetEntity(puppet.id) as NPCPuppet;
    if !IsDefined(body) {
      return;
    }
    if puppet.id != puppet.colliderBody {
      // A body built again starts with its collider on.
      puppet.colliderBody = puppet.id;
      puppet.colliderOff = false;
    }
    let player = GetPlayer(system.GetGameInstance());
    let flat = -1.0;
    let rise = 0.0;
    if IsDefined(player) {
      let ours = player.GetWorldPosition();
      let theirs = body.GetWorldPosition();
      rise = theirs.Z - ours.Z;
      flat = Vector4.Distance2D(ours, theirs);
    }
    let off = TandemPuppetRules.ColliderOff(puppet.colliderOff, flat, rise);
    if Equals(off, puppet.colliderOff) {
      return;
    }
    puppet.colliderOff = off;
    let touched = TandemPuppetDriving.SetCollider(body, !off);
    TandemNative.Log(s"player \(puppet.player): its collider \(off ? "off" : "on again") (our V \(flat) m away;\(touched))");
  }

  // Its influence obstacle (core puppets::ObstacleOn; Body.reds
  // MakeObstacle): our NPCs' paths go around it while it stands where its V
  // stands, as they go around our own V; off while it is mounted (the
  // vehicle is the obstacle) or away (TandemVisibility.Away). A body built
  // again starts with the component on, as cloned from our V's.
  public static func DriveObstacle(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, entities: ref<DynamicEntitySystem>) -> Void {
    let body = entities.GetEntity(puppet.id);
    if !IsDefined(body) {
      return;
    }
    if puppet.id != puppet.obstacleBody {
      puppet.obstacleBody = puppet.id;
      puppet.obstacleOn = true;
    }
    let game = system.GetGameInstance();
    let mounted = GameInstance.GetMountingFacility(game).IsMountedToAnything(puppet.id);
    let on = TandemPuppetRules.ObstacleOn(mounted, TandemVisibility.Away(game, puppet.player));
    if Equals(on, puppet.obstacleOn) {
      return;
    }
    puppet.obstacleOn = on;
    let found = false;
    for component in body.GetComponents() {
      if Equals(component.GetClassName(), n"gameinfluenceObstacleComponent") {
        component.Toggle(on);
        found = true;
      }
    }
    TandemNative.LogDebug(s"player \(puppet.player): its influence obstacle \(on ? "on" : "off")\(found ? "" : " (none on the body)")");
  }

  // A body's collision against characters, on or off: V's template's own
  // "Player Blocker" capsule (an entColliderComponent, `Collider`: what
  // pushed our V, research §13.204), toggled as vanilla toggles a device's
  // `player_blocker`; vanilla's flag (NPCPuppet.EnableCollision
  // /DisableCollision, which reaches the AI component only when the body
  // resolved an `npcCollision` component; V's template has none) and the
  // AI component's collider itself (AIControllerComponent
  // .EnableCollider/DisableCollider, the AI sub-action's switch). The hit
  // mesh (HitPhysicalQueryMesh, shots) stays; the template's
  // SimpleColliderComponents are query shapes only (nameplate, trace
  // obstacle) and push nothing. With every switch but the blocker's, two
  // Vs on one spot still ran 94 m in 24 s (pair-same-spot, 2026-12-05).
  // The AI collider never on again for a body vanilla keeps off (downed,
  // ragdolled, defeated). Our V's hit capsule's copy (TandemGrabCapsule)
  // stays as Grabs.reds keeps it: on only while a boss of ours grabs at the
  // puppet (it was switched with the rest, on for good with the collider,
  // boss-grab-owner 2026-12-21). Says what it touched.
  // script logic: which of the body's switches the engine offers, each a
  // game call; no rule to move (the rule is puppet_rules ColliderOff).
  public static func SetCollider(body: ref<NPCPuppet>, on: Bool) -> String {
    let said = "";
    let held = body.IsIncapacitated() || body.IsRagdolling() || ScriptedPuppet.IsDefeated(body);
    if on {
      body.EnableCollision();
    } else {
      body.DisableCollision();
    }
    let ai = body.GetAIControllerComponent();
    if IsDefined(ai) && (!on || !held) {
      if on {
        ai.EnableCollider();
      } else {
        ai.DisableCollider();
      }
      said += " AI collider";
    }
    for component in body.GetComponents() {
      let blocker = component as ColliderComponent;
      if IsDefined(blocker) && !Equals(blocker.GetName(), n"HitPhysicalQueryMesh") && !Equals(blocker.GetName(), TandemBodies.CapsuleName()) {
        blocker.Toggle(on);
        said += s" \(NameToString(blocker.GetName()))";
      }
    }
    return StrLen(said) > 0 ? said : " nothing to switch";
  }

  // The movement controller could not bring the body where its player is
  // (a ledge an NPC body does not climb, a move the engine refused): put it
  // there. The controller faces it the right way; keep its heading.
  public static func SnapPuppet(system: ref<TandemSystem>, puppet: ref<TandemPuppet>) -> Void {
    let game = system.GetGameInstance();
    let body = GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id) as GameObject;
    let position = TandemNative.RemotePosition(puppet.player);
    if !IsDefined(body) || position.W == 0.0 || GameInstance.GetMountingFacility(game).IsMountedToAnything(puppet.id) {
      return;
    }
    // Teleported after a boss's grab, as its V got up elsewhere, the body was
    // taken by a controller of the game's (type 1, priority 2) within 30 ms and
    // stood frozen for as long as it was waited for, twice of twice; of 319
    // other teleports of a night none did it (boss-cerberus, boss-grab-owner,
    // 2026-12-27; what starts it is not known). A new body there instead.
    if puppet.wasPaired && TandemNative.RemoteLife(puppet.player) == 0 {
      puppet.wasPaired = false;
      TandemNative.Log(s"player \(puppet.player): up elsewhere after a boss's grab: a new body there, the old one not moved");
      system.AskRebuild(puppet.player);
      return;
    }
    let angles = Quaternion.ToEulerAngles(body.GetWorldOrientation());
    // Its player went there (a fast travel, a join's arrival, a respawn): out
    // of sight for the jump, then in, both with Johnny's glitch (Glitch.reds)
    // or, where that has no place, with the animation system's fade; never a
    // pop.
    let from = body.GetWorldPosition();
    let jump = Vector4.Distance(from, position);
    let way = TandemGlitch.WayOfJump(system, puppet.player, position, jump);
    if way == 2 {
      TandemGlitch.Gone(game, puppet.player, from);
    }
    if way > 0 {
      TandemVisibility.Hide(game, puppet.player, n"arrival", 0.0);
      puppet.arrivalAt = system.Now() + 0.4;
      TandemNative.Log(s"player \(puppet.player): arriving from \(Cast<Int32>(jump)) m away: hidden for the jump");
    }
    GameInstance.GetTeleportationFacility(game).Teleport(body, position, angles);
    puppet.snaps += 1;
    puppet.snapAt = system.Now();
    if puppet.snaps <= 10 {
      TandemNative.Log(s"player \(puppet.player): body teleported to its player (placement \(TandemNative.RemotePlacement(puppet.player)), \(puppet.snaps) so far)");
    }
  }

  // (test) Its hidden body shown again in `seconds`, as an arrival.
  public static func ArriveIn(system: ref<TandemSystem>, player: Uint32, seconds: Float) -> Void {
    for puppet in system.m_puppets {
      if puppet.player == player {
        puppet.arrivalAt = system.Now() + seconds;
      }
    }
  }

  // A puppet's jump longer than this is an arrival (core's kArrivalMetres),
  // shown over ArrivalFade seconds.
  public static func ArrivalJump() -> Float {
    return 25.0;
  }

  public static func ArrivalFade() -> Float {
    return 0.8;
  }
}

// The player whose body this is (NoRagdoll; 0: an NPC's).
@addField(NPCPuppet)
public let tandemPartner: Uint32;

// Vanilla's ragdoll of one dead or beaten: armed 0.2 s later, it starts at the next
// thing the body meets or its next move. A partner's, downed by our boss's finisher,
// lay by its player's poses until then: 5.7 and 12.5 s later, or 30.1 s, as its player
// got up (2026-12-29). job thread safe: it only reads.
@wrapMethod(NPCPuppet)
protected final func HandleRagdollOnDeath(handleUncontrolledMovement: Bool) -> Void {
  if this.tandemPartner != 0u {
    TandemNative.Log(s"player \(this.tandemPartner): its body dead or beaten to our game (dead \(this.IsDead())): no ragdoll of the game's armed");
    return;
  }
  wrappedMethod(handleUncontrolledMovement);
}
