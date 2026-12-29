// Hit reactions on proxies and puppets (docs/architecture/presence.md;
// engine facts in docs/research/engine/presence.md §13.35, Hit reactions).
//
// An NPC's reaction to a hit is chosen by its HitReactionComponent and
// played by its AI: only the lightest (a twitch) is started by the
// component alone; an impact, a stagger, a knockdown, a block and the death
// animation are tasks of its behaviour tree, which launch the reaction's
// animation action. A guest's proxy has no brain: it would twitch and
// otherwise stand there, and die without an animation. So the host says
// what each shared NPC plays (NpcReaction: the animation feature the game
// itself filled) and the proxy plays that, with the same calls the tasks
// make. Ragdolls go the same way, on and off.
//
// The host decides, the proxies show: one owner. A proxy is moved by
// tandem's controller to where the host's NPC is, so a reaction's own
// motion never takes it elsewhere.
//
// A remote V's puppet is an NPC body too, but its reactions are its
// player's: what that V does when hit is in its pose stream. A puppet that
// is hit only twitches and flinches (Presence.reds), which moves nothing.

public class TandemPendingDeath {
  public let npc: Uint32;
  public let at: Float;
  // Its seat's death was played: how it sits is said once that is over.
  public let seated: Bool;
  // Knocked out there, not dead (KnockedOut).
  public let knockedOut: Bool;
}

// Slumped in its seat, its ragdoll off (SeatedDeath): it falls once out of it.
@addField(NPCPuppet)
public let tandemSlumped: Bool;

public class TandemReactionsSync {
  private let m_game: GameInstance;
  // Guest: proxies that died with no death reaction from the host yet.
  private let m_deaths: array<ref<TandemPendingDeath>>;
  // The bodies dead in a seat, their ragdoll off (SeatedDeath): each falls once
  // out of it, however it came out (OutOfSeats).
  private let m_seated: array<EntityID>;
  // Guest: proxies whose death the host's reaction already played, one
  // entry a death reaction or a ragdoll (a ragdoll's end takes its entry
  // back: an NPC thrown that got up dies again with its own word, or none).
  private let m_played: array<Uint32>;
  // ...and when (a ragdoll of one alive, or a death never matched, is let
  // go after 5 s: the list grew for hours, and an old entry swallowed a
  // later death's fallback).
  private let m_playedAt: array<Float>;
  private let m_sent: Int32;
  private let m_shown: Int32;
  private let m_shownByType: array<Int32>;
  private let m_logged: array<CName>;

  public static func Of(game: GameInstance) -> ref<TandemReactionsSync> {
    let presence = TandemPresenceSync.Of(game);
    return IsDefined(presence) ? presence.Reactions() : null;
  }

  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
    ArrayResize(this.m_shownByType, 12);
  }

  // test reset: each once-only line may be said again (a scenario reads
  // it, the session keeps the list).
  // The count starts again too: the first twitch a scenario's hits start is
  // said (one in 50 after that), whatever the game's earlier scenarios hit.
  public func ResayForTests() -> Void {
    ArrayClear(this.m_logged);
    this.m_sent = 0;
  }

  // The session ended: its NPC numbers go with it (the next session gives
  // them again), so do its deaths waiting and played.
  public func End() -> Void {
    ArrayClear(this.m_deaths);
    ArrayClear(this.m_seated);
    ArrayClear(this.m_played);
    ArrayClear(this.m_playedAt);
  }

  private func Once(key: CName, text: String) -> Void {
    if !ArrayContains(this.m_logged, key) {
      ArrayPush(this.m_logged, key);
      TandemNative.Log(text);
    }
  }

  private func Now() -> Float {
    return EngineTime.ToFloat(GameInstance.GetEngineTime(this.m_game));
  }

  public static func TypeName(type: Int32) -> String {
    switch type {
      case 0:
        return "ragdoll end";
      case 1:
        return "twitch";
      case 2:
        return "impact";
      case 3:
        return "stagger";
      case 4:
        return "pain";
      case 5:
        return "knockdown";
      case 6:
        return "ragdoll";
      case 7:
        return "death";
      case 8:
        return "block";
      case 9:
        return "guard break";
      case 10:
        return "parry";
      case 11:
        return "bump";
      default:
        return "?";
    }
  }

  // ---- the owner (the host, or a guest for its own NPCs): what they play ----

  // One of our NPCs starts a reaction: `data` is the feature its component
  // or its AI task just applied; `type` 6 a ragdoll, 0 its end.
  public static func Started(owner: wref<GameObject>, data: ref<AnimFeature_HitReactionsData>, type: Int32, by: wref<GameObject>, way: Vector4) -> Void {
    if !TandemNative.IsStarted() || !IsDefined(owner) || !TandemOwn.Entity(owner.GetGame(), owner.GetEntityID()) {
      return;
    }
    let system = TandemCombat.System(owner.GetGame());
    let npc = IsDefined(system) ? system.SharedNpcOf(owner.GetEntityID()) : 0u;
    if npc == 0u {
      return;
    }
    let who = IsDefined(by) ? system.PlayerOfPuppet(by.GetEntityID()) : 0u;
    if IsDefined(data) {
      TandemPresence.SendNpcReaction(npc, who, type, data.hitDirection, data.hitIntensity, data.hitBodyPart, data.animVariation, data.hitSource, data.stance, data.npcMovementSpeed, data.npcMovementDirection, data.useInitialRotation, data.angleToAttack, data.hitDirectionWs);
    } else {
      TandemPresence.SendNpcReaction(npc, who, type, 0, 0, 0, 0, -1, 0, 0, 0, false, 0.0, way);
    }
    let sync = TandemReactionsSync.Of(owner.GetGame());
    if IsDefined(sync) {
      sync.m_sent += 1;
      if type != 1 || sync.m_sent % 50 == 1 {
        TandemNative.Log(s"reaction: npc \(npc) plays \(TandemReactionsSync.TypeName(type)) (sent to the games linked with us; \(sync.m_sent) so far)");
      }
    }
  }

  // One of our NPCs killed with no hit (another game's strike on its pools
  // only: its striker has no body here, Outcomes.reds TakeNpcStrike): the
  // death a killing hit plays, on our body and told to every copy, which
  // plays the same one where it died. Untold, the copies ragdolled where it
  // died while our body lay as no hit left it: a crowd NPC's never ragdolled
  // here, and the corpse watch gave up on it (soak-guest 2026-12-22, a
  // `corpse pose` fallback). Told, an unread body lies as its copies do
  // (presence::UnreadLiesAsCopies). A death task that plays its own death
  // or ragdoll after it is told too: the copies follow the last, as our
  // body does. No action to play it on (a body with no hit reaction
  // component): nothing played, nothing told.
  public static func DiesUnhit(body: ref<ScriptedPuppet>, way: Vector4) -> Void {
    let npc = body as NPCPuppet;
    if !IsDefined(npc) {
      return;
    }
    let data = new AnimFeature_HitReactionsData();
    data.hitType = 7;
    // From the front, a medium hit to the belly: the strike's own way is
    // the world direction (hitDirectionWs).
    data.hitDirection = 3;
    data.hitIntensity = 1;
    data.hitBodyPart = 4;
    data.animVariation = 0;
    data.hitSource = 0;
    data.hitDirectionWs = way;
    data.initialRotationDuration = 0.1;
    if TandemReactionsSync.PlayAction(npc, data) {
      TandemReactionsSync.Started(npc, data, 7, null, way);
    }
  }

  // A reaction's animation action, as the AI's tasks launch it, and its
  // feature (false: the body has no action to launch).
  public static func PlayAction(body: ref<NPCPuppet>, data: ref<AnimFeature_HitReactionsData>) -> Bool {
    let component = body.GetHitReactionComponent();
    let action = IsDefined(component) ? component.GetHitReactionProxyAction() : null;
    if IsDefined(action) {
      action.Stop();
      action.Setup(data);
      action.Launch();
    }
    AnimationControllerComponent.ApplyFeatureToReplicate(body, n"hit", data);
    return IsDefined(action);
  }

  // ---- every game: the same on our proxies ----

  public func Tick(now: Float, system: ref<TandemSystem>) -> Void {
    let npcs = system.NpcsSync();
    for reaction in TandemPresence.TakeNpcReactions() {
      // Alive or just dead: a death reaction may come after the death.
      let body = IsDefined(npcs) ? GameInstance.FindEntityByID(this.m_game, npcs.ProxyEntity(reaction.npc)) as NPCPuppet : null;
      if IsDefined(body) {
        this.Show(body, reaction, system.You());
      }
    }
    // A proxy that died and was told no death reaction (killed outside its
    // AI's death task, or the message is the host's next): it never stays
    // standing. One dead in a seat plays the seat's death as its owner's NPC
    // does (VehicleDeathTask sends nothing: it overrides PlayHitReactionAction
    // and keeps the body out of ragdoll), not a ragdoll in the seat.
    this.ForgetPlayed(now);
    let waiting: array<ref<TandemPendingDeath>>;
    for death in this.m_deaths {
      let played = ArrayFindFirst(this.m_played, death.npc);
      if played >= 0 {
        ArrayErase(this.m_played, played);
        ArrayErase(this.m_playedAt, played);
      } else {
        let body = IsDefined(npcs) ? GameInstance.FindEntityByID(this.m_game, npcs.ProxyEntity(death.npc)) as NPCPuppet : null;
        let seated = IsDefined(body) ? this.SeatedDeath(death, body, now) : 0;
        if seated == 1 || seated == 0 && now - death.at < 0.6 {
          ArrayPush(waiting, death);
        } else if seated == 0 && IsDefined(body) {
          this.LiesUntold(death, body);
        }
      }
    }
    this.m_deaths = waiting;
    this.OutOfSeats();
  }

  // The ragdoll of one dead in its seat is given back as LeaveSeatSpot takes it
  // out; the engine takes it out too (its car blown up or turned over, thrown):
  // it stayed as it sat, in the air or on the road.
  private func OutOfSeats() -> Void {
    let i = ArraySize(this.m_seated) - 1;
    while i >= 0 {
      let body = GameInstance.FindEntityByID(this.m_game, this.m_seated[i]) as NPCPuppet;
      if !IsDefined(body) || body.IsRagdolling() {
        ArrayErase(this.m_seated, i);
      } else {
        let info = GameInstance.GetMountingFacility(this.m_game).GetMountingInfoSingleWithIds(this.m_seated[i]);
        if !EntityID.IsDefined(info.parentId) {
          ArrayErase(this.m_seated, i);
          body.SetDisableRagdoll(false);
          body.QueueEvent(CreateForceRagdollEvent(n"tandem_out_of_its_seat"));
          TandemNative.LogDebug(s"reaction: \(EntityID.ToDebugString(body.GetEntityID())), dead in its seat, is out of it: it falls");
        }
      }
      i -= 1;
    }
  }

  // One dead in its seat: the seat's death at once (its owner's sends nothing to
  // wait for), and no ragdoll from the first tick on, as VehicleDeathTask keeps its
  // own. The game switches the ragdoll on as it dies (NPCPuppet.OnDeath) and
  // starts it 0.2 s later (HandleRagdollOnDeath): killed in its seat's workspot
  // it was a ragdoll before its seat's death was played (presence-seat-death,
  // 2026-12-26). 0: it sits nowhere, or is thrown; 1: looked at again; 2: over,
  // how it sits said.
  private func SeatedDeath(death: ref<TandemPendingDeath>, body: ref<NPCPuppet>, now: Float) -> Int32 {
    if !body.IsDead() && !death.knockedOut || TandemReactionsSync.SeatDeath(this.m_game, body) == 3 {
      return 0;
    }
    body.SetDisableRagdoll(true);
    if !death.seated {
      death.seated = true;
      death.at = now;
      ArrayPush(this.m_seated, body.GetEntityID());
      // (Killed as it lay knocked out there: it lies so already.)
      if !body.tandemSlumped {
        // (Its pose plays, and is read, whether our camera sees it or not.)
        TandemReactionsSync.Awake(body, true);
        this.DiesSeated(death.npc, body, death.knockedOut);
      }
      body.tandemSlumped = true;
      return 1;
    }
    if now - death.at < 1.5 {
      return 1;
    }
    let bones = TandemNpcs.Bones(body);
    TandemReactionsSync.Awake(body, false);
    // Stood up instead (one knocked out read 0.85 m, 2026-12-27; one that sits
    // 0.05 to 0.16): a ragdoll after all, as any other.
    if bones.W > 0.0 && bones.X > 0.5 {
      TandemNative.Log(s"reaction: proxy \(death.npc) does not slump in its seat (hips \(bones.X) m over its root): ragdoll");
      this.LiesUntold(death, body);
      return 2;
    }
    TandemNative.LogDebug(s"reaction: proxy \(death.npc) \(death.knockedOut ? "knocked out" : "dead") in its seat: hips \(bones.X) m over its root, head \(bones.Y) m, ragdoll \(body.IsRagdolling())");
    return 2;
  }

  private static func Awake(body: ref<NPCPuppet>, on: Bool) -> Void {
    GameObject.ToggleForcedVisibilityInAnimSystemEvent(body, n"tandem_slump", on);
  }

  // One told no death reaction, in no seat (or out of it since): a ragdoll.
  private func LiesUntold(death: ref<TandemPendingDeath>, body: ref<NPCPuppet>) -> Void {
    if body.IsRagdolling() {
      return;
    }
    body.SetDisableRagdoll(false);
    body.tandemSlumped = false;
    body.QueueEvent(CreateForceRagdollEvent(n"tandem_dead"));
    TandemNative.Log(s"reaction: proxy \(death.npc) died with no death reaction from the host: ragdoll");
  }

  // The reactions played 5 s ago or more (m_playedAt).
  private func ForgetPlayed(now: Float) -> Void {
    let p = ArraySize(this.m_played) - 1;
    while p >= 0 {
      if now - this.m_playedAt[p] > 5.0 || now < this.m_playedAt[p] {
        ArrayErase(this.m_played, p);
        ArrayErase(this.m_playedAt, p);
      }
      p -= 1;
    }
  }

  // A proxy dead in a seat: the seat's own death animation, as
  // VehicleDeathTask.Activate and SendVehNPCDeathData play it (final-2.51.reds
  // 469553, 469612), its type by presence::SeatDeathType.
  private func DiesSeated(npc: Uint32, body: ref<NPCPuppet>, knockedOut: Bool) -> Void {
    // (Knocked out: the slump, a driver in a fight too: with that one's own, 2, it
    // read as standing in its car, presence-seat-knockout 2026-12-27.)
    let type = knockedOut ? 1 : TandemReactionsSync.SeatDeath(this.m_game, body);
    // Its seat's workspot from its start, as VehicleDeathTask.Activate.
    let spots = GameInstance.GetWorkspotSystem(this.m_game);
    if spots.IsActorInWorkspot(body) {
      spots.HardResetPlaybackToStart(body);
    }
    let info = GameInstance.GetMountingFacility(this.m_game).GetMountingInfoSingleWithObjects(body);
    let slot = info.slotId.id;
    let data = new AnimFeature_VehicleNPCDeathData();
    data.deathType = type;
    // The side the killing hit came from is its owner's: from the front.
    data.side = 3;
    AnimationControllerComponent.ApplyFeatureToReplicate(body, n"VehicleNPCDeathData", data);
    AnimationControllerComponent.PushEventToReplicate(body, n"VehicleNPCDeathData");
    if knockedOut {
      TandemNative.Log(s"reaction: proxy \(npc) knocked out in its seat \(NameToString(slot)): the seat's death (type \(type)), no ragdoll");
      return;
    }
    TandemNative.Log(s"reaction: proxy \(npc) died in its seat \(NameToString(slot)) with no death reaction from the host: the seat's death (type \(type))");
  }

  // The death its seat plays (presence::SeatDeathType; 3: none, thrown).
  public static func SeatDeath(game: GameInstance, body: ref<NPCPuppet>) -> Int32 {
    if !VehicleComponent.IsMountedToVehicle(game, body) {
      return 3;
    }
    let kind = "";
    VehicleComponent.GetVehicleType(game, body, kind);
    let info = GameInstance.GetMountingFacility(game).GetMountingInfoSingleWithObjects(body);
    let slot = info.slotId.id;
    let seats: array<CName>;
    VehicleComponent.GetPassengersSlotNames(seats);
    let states = body.GetStatesComponent();
    let high = IsDefined(states) ? states.GetCurrentHighLevelState() : gamedataNPCHighLevelState.Relaxed;
    if IsDefined(states) && (Equals(high, gamedataNPCHighLevelState.Dead) || Equals(high, gamedataNPCHighLevelState.Unconscious)) {
      high = states.GetPreviousHighLevelState();
    }
    return TandemPresence.SeatDeathType(Equals(kind, "Bike"), ArrayContains(seats, slot), Equals(slot, n"seat_front_left"), Equals(high, gamedataNPCHighLevelState.Combat));
  }

  // The proxy is knocked out (Npcs.reds LiesLimp). In a seat that has a death of
  // its own it slumps there as one killed does, its ragdoll off: ours made one
  // half through its car, which the game does not (HandleRagdollOnDeath: none
  // for one in a vehicle). False: it lies as any other.
  public func KnockedOut(npc: Uint32, body: ref<NPCPuppet>) -> Bool {
    if !IsDefined(body) || TandemReactionsSync.SeatDeath(this.m_game, body) == 3 {
      return false;
    }
    let death = new TandemPendingDeath();
    death.npc = npc;
    death.at = this.Now();
    death.knockedOut = true;
    ArrayPush(this.m_deaths, death);
    return true;
  }

  // The proxy died (Npcs.reds): its death reaction is the host's.
  public func Died(npc: Uint32) -> Void {
    let death = new TandemPendingDeath();
    death.npc = npc;
    death.at = this.Now();
    ArrayPush(this.m_deaths, death);
  }

  private func Show(body: ref<NPCPuppet>, reaction: TandemNpcReaction, you: Uint32) -> Void {
    let type = reaction.type;
    let way = Vector4(reaction.x, reaction.y, reaction.z, 0.0);
    if type == 0 {
      body.QueueEvent(CreateDisableRagdollEvent(n"tandem_host"));
      // Its ragdoll's entry back: kept, a later death of this NPC with no
      // reaction (killed outside its AI's death task, or the word lost) read
      // as played, and the dead proxy stayed standing. By index, with its
      // time: the two lists are read side by side (ForgetPlayed).
      let played = ArrayFindFirst(this.m_played, reaction.npc);
      if played >= 0 {
        ArrayErase(this.m_played, played);
        ArrayErase(this.m_playedAt, played);
      }
    } else if type == 6 {
      ArrayPush(this.m_played, reaction.npc);
      ArrayPush(this.m_playedAt, this.Now());
      if !body.IsRagdolling() {
        if body.tandemSlumped {
          // (Its owner's fell after all.)
          body.tandemSlumped = false;
          body.SetDisableRagdoll(false);
        }
        body.QueueEvent(CreateForceRagdollEvent(n"tandem_host"));
        if !Vector4.IsZero(way) {
          // The throw, a moment after the body went limp, as the game's
          // own death task gives it (AIDeathReactionsTask.TurnOnRagdoll).
          let at = body.GetWorldPosition();
          at.Z += 1.0;
          GameInstance.GetDelaySystem(this.m_game).DelayEvent(body, CreateRagdollApplyImpulseEvent(at, way, 10000.0), 0.1, false);
        }
      }
    } else if type == 1 && reaction.by == you && you != 0u {
      // Our own hit: the proxy's component twitched for it already.
      return;
    } else {
      let data = new AnimFeature_HitReactionsData();
      data.hitType = type;
      data.hitDirection = reaction.direction;
      data.hitIntensity = reaction.intensity;
      data.hitBodyPart = reaction.bodyPart;
      data.animVariation = reaction.variation;
      data.hitSource = reaction.source;
      data.stance = reaction.stance;
      data.npcMovementSpeed = reaction.moveSpeed;
      data.npcMovementDirection = reaction.moveDirection;
      data.useInitialRotation = reaction.turns;
      data.angleToAttack = reaction.angle;
      data.hitDirectionWs = way;
      data.initialRotationDuration = 0.1;
      if type == 1 {
        // HitReactionComponent.SendTwitchDataToAnimationGraph.
        AnimationControllerComponent.ApplyFeatureToReplicate(body, n"hit", data);
        AnimationControllerComponent.PushEventToReplicate(body, n"hit");
      } else if type == 8 || type == 10 {
        // AIHitReactionTask.SendDataToAnimationGraph, block and parry.
        AnimationControllerComponent.ApplyFeatureToReplicate(body, n"hit", data);
        AnimationControllerComponent.PushEventToReplicate(body, type == 8 ? n"PlayBlock" : n"PlayParry");
      } else {
        TandemReactionsSync.PlayAction(body, data);
        if type == 7 {
          ArrayPush(this.m_played, reaction.npc);
          ArrayPush(this.m_playedAt, this.Now());
        }
      }
    }
    this.m_shown += 1;
    if type >= 0 && type < ArraySize(this.m_shownByType) {
      this.m_shownByType[type] += 1;
    }
    if type != 1 || this.m_shownByType[1] % 50 == 1 {
      TandemNative.Log(s"reaction: proxy \(reaction.npc) plays the host's \(TandemReactionsSync.TypeName(type)) (direction \(reaction.direction), intensity \(reaction.intensity), part \(reaction.bodyPart), variation \(reaction.variation); \(this.m_shown) shown)");
    }
  }

  // The lightest hit reaction, on any NPC body: the one the component
  // starts without the AI, and that moves nothing (a puppet's, Presence.reds).
  // `direction` EAIHitDirection (3 front), `intensity` 0..2, `part`
  // EAIHitBodyPart (4 belly).
  public static func Twitch(body: ref<GameObject>, direction: Int32, intensity: Int32, part: Int32) -> Void {
    let data = new AnimFeature_HitReactionsData();
    data.hitType = 1;
    data.hitDirection = direction;
    data.hitIntensity = intensity;
    data.hitBodyPart = part;
    data.animVariation = RandRange(0, 3);
    data.hitSource = 0;
    AnimationControllerComponent.ApplyFeatureToReplicate(body, n"hit", data);
    AnimationControllerComponent.PushEventToReplicate(body, n"hit");
  }

  // (test) tools/game.sh cmd presence react TYPE: that reaction, from the
  // front, on every proxy (guest) as if the host had sent it.
  public func Command(command: String, system: ref<TandemSystem>) -> Void {
    let type = StringToInt(command);
    let npcs = system.NpcsSync();
    if !IsDefined(npcs) || type < 0 || type > 11 {
      TandemNative.Log("presence: react TYPE (0 ragdoll end, 1 twitch, 2 impact, 3 stagger, 4 pain, 5 knockdown, 6 ragdoll, 7 death, 8 block, 9 guard break, 10 parry, 11 bump)");
      return;
    }
    let count = 0;
    for proxy in npcs.Proxies() {
      let body = GameInstance.FindEntityByID(this.m_game, proxy.id) as NPCPuppet;
      if IsDefined(body) {
        let reaction: TandemNpcReaction;
        reaction.npc = proxy.npc;
        reaction.by = 0u;
        reaction.type = type;
        reaction.direction = 3;
        reaction.intensity = 1;
        reaction.bodyPart = 4;
        reaction.variation = 0;
        reaction.source = 0;
        reaction.stance = 0;
        reaction.moveSpeed = 0;
        reaction.moveDirection = 0;
        reaction.turns = false;
        reaction.angle = 0.0;
        let back = body.GetWorldForward() * -3.0;
        reaction.x = back.X;
        reaction.y = back.Y;
        reaction.z = 1.0;
        this.Show(body, reaction, 0u);
        count += 1;
      }
    }
    TandemNative.Log(s"presence: \(TandemReactionsSync.TypeName(type)) on \(count) proxies");
  }

  public func Report() -> Void {
    TandemNative.Log(s"reaction: sent \(this.m_sent) (host), shown \(this.m_shown) (guest: twitch \(this.m_shownByType[1]), impact \(this.m_shownByType[2]), stagger \(this.m_shownByType[3]), knockdown \(this.m_shownByType[5]), ragdoll \(this.m_shownByType[6]), death \(this.m_shownByType[7])); deaths waiting \(ArraySize(this.m_deaths))");
  }
}

// ---- host: where the game starts each reaction ----

// A twitch: the component's own (final.reds:187759).
@wrapMethod(HitReactionComponent)
protected final func SendTwitchDataToAnimationGraph() -> Void {
  TandemNative.HookRan(n"HitReactions.HitReactionComponent.SendTwitchDataToAnimationGraph");
  wrappedMethod();
  TandemReactionsSync.Started(this.GetOwner(), this.m_animHitReaction, 1, this.GetHitInstigator(), Vector4(0.0, 0.0, 0.0, 0.0));
}

// Impact, stagger, pain, knockdown, guard break, block, parry, bump: the
// AI's reaction task fills the feature and launches the action
// (final.reds:459725).
// job thread safe: it sends through a native that only enqueues; its one write is a log line's counter (sync.m_sent), where two NPCs at once lose a count at most
@wrapMethod(AIHitReactionTask)
private final func SendDataToAnimationGraph(context: ScriptExecutionContext) -> Void {
  wrappedMethod(context);
  let owner = ScriptExecutionContext.GetOwner(context) as NPCPuppet;
  let component = IsDefined(owner) ? owner.GetHitReactionComponent() : null;
  if IsDefined(component) {
    let data = component.GetHitReactionData();
    if IsDefined(data) {
      TandemReactionsSync.Started(owner, data, data.hitType, component.GetHitInstigator(), Vector4(0.0, 0.0, 0.0, 0.0));
    }
  }
}

// The death animation (final.reds:458028); a death that ragdolls instead
// comes through the ragdoll below.
// job thread safe: as SendDataToAnimationGraph above (an enqueue and a log line's counter)
@wrapMethod(AIDeathReactionsTask)
protected func PlayHitReactionAction(context: ScriptExecutionContext) -> Bool {
  let played = wrappedMethod(context);
  let owner = ScriptExecutionContext.GetOwner(context) as NPCPuppet;
  let component = IsDefined(owner) ? owner.GetHitReactionComponent() : null;
  if IsDefined(component) && IsDefined(this.m_hitData) {
    TandemReactionsSync.Started(owner, this.m_hitData, 7, component.GetHitInstigator(), Vector4(0.0, 0.0, 0.0, 0.0));
  }
  return played;
}

// Ragdolls, whatever started them (a death, an explosion, a fall, a throw).
@wrapMethod(NPCPuppet)
protected cb func OnRagdollEnabledEvent(evt: ref<RagdollNotifyEnabledEvent>) -> Bool {
  TandemNative.HookRan(n"HitReactions.NPCPuppet.OnRagdollEnabledEvent");
  let result = wrappedMethod(evt);
  if this.tandemPartner != 0u {
    TandemNative.Log(s"player \(this.tandemPartner): its body starts to ragdoll (component on \(this.TandemRagdollOn()), dead to our game \(this.IsDead()))");
  }
  // A body long at rest, its ragdoll started anew (Corpses.reds): no news.
  if this.tandemRagdollAgain {
    this.tandemRagdollAgain = false;
    return result;
  }
  if TandemNative.IsStarted() && TandemOwn.Entity(this.GetGame(), this.GetEntityID()) {
    let component = this.GetHitReactionComponent();
    let way = Vector4(0.0, 0.0, 0.0, 0.0);
    if IsDefined(component) {
      way = component.GetOverridenHitDirection() * MaxF(component.GetRagdollImpulse(), 1.0);
    }
    TandemReactionsSync.Started(this, null, 6, IsDefined(component) ? component.GetHitInstigator() : null, way);
  }
  return result;
}

@wrapMethod(NPCPuppet)
protected cb func OnRagdollDisabledEvent(evt: ref<RagdollNotifyDisabledEvent>) -> Bool {
  TandemNative.HookRan(n"HitReactions.NPCPuppet.OnRagdollDisabledEvent");
  let result = wrappedMethod(evt);
  // (The game gives a body whose ragdoll ends its standing collision back: not
  // a dead one's, on its way to the next.)
  if this.tandemRagdollAgain {
    this.UpdateCollisionState();
    return result;
  }
  if TandemNative.IsStarted() && TandemOwn.Entity(this.GetGame(), this.GetEntityID()) {
    TandemReactionsSync.Started(this, null, 0, null, Vector4(0.0, 0.0, 0.0, 0.0));
  }
  return result;
}
