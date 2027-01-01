// The world's objects between players: glass and breakable scenery
// (docs/architecture/devices.md, "Glass and breakable scenery"; engine
// facts: docs/research/engine/devices.md §13.90).
//
// A window, a cover or a road sign that breaks is physics destruction: it
// has no script state to sync, only the moment it breaks.
// - Our game tells what broke here: a destruction component of a placed
//   entity (the entity's PhysicalDestructionEvent names it: the same entity
//   and component in every game), or a piece of the world's own geometry,
//   which has no name, by its place (the destructible spots system's
//   fracture notice).
// - The others break the same piece their own way: the component's own
//   TriggerDestruction, else a physics impulse at the place (the one a
//   grenade pushes debris with). No attack, no hit, no damage to anyone.
// - Breaking it here makes our game see a break of its own: core
//   devices::Fractures tells that echo from news (TandemObjects.Broke).
// - The hooks run on whatever thread the engine breaks things on: they only
//   queue (StreamingNatives.reds); all of this runs on the tick.
//
// tools/game.sh cmd glass (counts) | glass break [HEX] (replays a break at
// what V looks at, or at the entity named, as if another game had said it:
// the levers alone, no session needed) | glass part [HEX] (the same on the
// destruction components of the entity V looks at, or of the one named) |
// glass find [M] (the placed entities round V with a part not broken yet)
// | glass at HEX (an entity's parts, how many broken here)

public class TandemObjectSync extends ScriptableSystem {
  private let m_you: Uint32;
  private let m_logged: Int32;
  // Replayed here: by a component's own trigger, by an impulse at the place.
  private let m_parts: Int32;
  private let m_pulses: Int32;
  private let m_far: Int32;
  // Others' breaks not in our world yet (our V far, the entity not streamed
  // in: a break from before we came, or one far away): replayed when it is.
  private let m_waiting: array<TandemObjectEvent>;
  private let m_waitedAt: Float;
  // The effects the host's story plays (StoryEffects.reds: on our queue).
  private let m_effects: ref<TandemStoryEffects>;

  public func Effects() -> ref<TandemStoryEffects> {
    if !IsDefined(this.m_effects) {
      this.m_effects = TandemStoryEffects.New(this.GetGameInstance());
    }
    return this.m_effects;
  }

  public static func Get(game: GameInstance) -> ref<TandemObjectSync> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemObjectSync") as TandemObjectSync;
  }

  // Every tick, session or not (TandemSystem.OnTick; you: 0 out of one).
  public static func Tick(game: GameInstance, you: Uint32) -> Void {
    let sync = TandemObjectSync.Get(game);
    if IsDefined(sync) {
      sync.Update(you);
    }
  }

  public func Update(you: Uint32) -> Void {
    let game = this.GetGameInstance();
    if this.m_you != you {
      // A new session, or its end: nothing broken is remembered (what the
      // others said stays queued: a joiner's replay came with the welcome).
      TandemObjects.Reset();
      ArrayClear(this.m_waiting);
      this.m_you = you;
      this.m_logged = 0;
    }
    // What broke in our game since the last tick (taken off the queue out
    // of a session too).
    let broken = TandemStreaming.TakePoints(TandemPointKind.Fracture());
    // A device's fire (Turrets.reds): its hooks' queues, its polls.
    let now = EngineTime.ToFloat(GameInstance.GetEngineTime(game));
    let turrets = TandemTurrets.Get(game);
    if IsDefined(turrets) {
      turrets.Update(you, now);
    }
    let effects = this.Effects();
    effects.Session(you);
    if you == 0u {
      // Physics props (Props.reds): their touches' queue taken, nothing kept.
      TandemPropSync.Tick(game, 0u, now);
      return;
    }
    let host = TandemNative.IsHost();
    for point in broken {
      if point.other == TandemStoryEffects.Mark() {
        effects.Seen(point.entity, point.name, point.value, host, now);
      } else {
        this.Ours(point);
      }
    }
    effects.Tick(now);
    for event in TandemObjects.TakeEvents() {
      if event.kind == 1 {
        if !this.Break(event, false) {
          this.Wait(event);
        }
      } else if event.kind >= 2 && event.kind <= 4 && IsDefined(turrets) {
        turrets.OnEvent(event, now);
      }
    }
    // Physics props (Props.reds): what TakeEvents routed to them this tick.
    TandemPropSync.Tick(game, you, now);
    // Once a second: what waited and is in our world now.
    if ArraySize(this.m_waiting) > 0 && (now - this.m_waitedAt >= 1.0 || now < this.m_waitedAt) {
      this.m_waitedAt = now;
      let still: array<TandemObjectEvent>;
      for waiting in this.m_waiting {
        if !this.Break(waiting, true) {
          ArrayPush(still, waiting);
        }
      }
      this.m_waiting = still;
    }
  }

  // How many breaks wait at most (the oldest goes first).
  public static func MaxWaiting() -> Int32 { return 512; }
  // A break this close to our V is in our world: its place streamed in.
  public static func Reach() -> Float { return 120.0; }
  // A named part's entity not found this close: not a part of it here.
  public static func PartReach() -> Float { return 60.0; }

  private func Wait(event: TandemObjectEvent) -> Void {
    if ArraySize(this.m_waiting) >= TandemObjectSync.MaxWaiting() {
      ArrayErase(this.m_waiting, 0);
    }
    ArrayPush(this.m_waiting, event);
    this.m_far += 1;
    // Said once, as it starts waiting (its tries again are not): a break
    // that waited without a word looked lost (pair-glass-far, 2026-12-21).
    this.LogSome(s"glass: player \(event.player) broke \(this.WhatOf(event)): waits, \(this.WaitWhy(event))");
  }

  private func WhatOf(event: TandemObjectEvent) -> String {
    if EntityID.IsDefined(event.entity) && IsNameValid(event.name) {
      return s"part \(NameToString(event.name)) of \(TandemNative.EntityHex(event.entity))";
    }
    return s"something at (\(event.x) \(event.y) \(event.z))";
  }

  // Why another game's break is not shown here yet (Break's own cases).
  private func WaitWhy(event: TandemObjectEvent) -> String {
    let game = this.GetGameInstance();
    let ours = GetPlayer(game);
    let at = Vector4(event.x, event.y, event.z, 1.0);
    let distance = IsDefined(ours) ? Vector4.Distance(ours.GetWorldPosition(), at) : -1.0;
    let far = s"\(FloatToStringPrec(distance, 0)) m from our V";
    if !EntityID.IsDefined(event.entity) || !IsNameValid(event.name) {
      return s"\(far): a piece of the world, its place's physics only near our V";
    }
    if TandemObjects.NodePartOf(event.name) >= 0 {
      return s"\(far): a world node's instance not streamed in here, or not broken out there";
    }
    let object = GameInstance.FindEntityByID(game, event.entity);
    if !IsDefined(object) {
      return s"\(far): its entity is not in our world";
    }
    let part = object.TandemDestructionPart(event.name);
    if !IsDefined(part) {
      return s"\(far): its entity here has no part of that name (an impulse needs our V near)";
    }
    return s"\(far): triggered here, not shown fractured yet";
  }

  // A line per break is too many in a firefight: the first forty.
  private func LogSome(text: String) -> Void {
    if this.m_logged < 40 {
      this.m_logged += 1;
      TandemNative.Log(text);
    } else {
      TandemNative.LogDebug(text);
    }
  }

  // ---- ours ----

  private func Ours(point: TandemStreamedPoint) -> Void {
    let at = Vector4(point.x, point.y, point.z, 1.0);
    // A part has a name every game knows only on a placed entity.
    let named = EntityID.IsDefined(point.entity) && EntityID.IsStatic(point.entity) && IsNameValid(point.name);
    let entity = named ? point.entity : EntityID.FromHash(0ul);
    let name = named ? point.name : n"None";
    // An instanced world node's own notice, sent once when an instance
    // wakes or breaks (props.md "World nodes"): not a piece of the world;
    // told, it was an impulse at the place in every other game. A node's
    // break is told by its name (Props.reds, NodeBroke).
    if !named && TandemObjects.NodeAt(at) {
      TandemNative.LogDebug(s"glass: a world node's notice at (\(at.X) \(at.Y) \(at.Z)): not a piece of the world");
      return;
    }
    if named {
      TandemPropSync.Broken(this.GetGameInstance(), entity);
    }
    if TandemObjects.Broke(entity, name, at, point.value) {
      let what = named ? s"part \(NameToString(name)) of \(TandemNative.EntityHex(entity))" : "a piece of the world";
      this.LogSome(s"glass: \(what) broke here at (\(at.X) \(at.Y) \(at.Z)): told");
    }
  }

  // ---- theirs ----

  // Another game's break, here: the same part by its own trigger, else an
  // impulse at the place. Nothing of it is an attack. False: not in our
  // world yet (it waits). `waited`: it did, its echo is noted now.
  private func Break(event: TandemObjectEvent, waited: Bool) -> Bool {
    let game = this.GetGameInstance();
    let ours = GetPlayer(game);
    if !IsDefined(ours) {
      return false;
    }
    let entity = event.entity;
    let name = event.name;
    let player = event.player;
    let at = Vector4(event.x, event.y, event.z, 1.0);
    let distance = Vector4.Distance(ours.GetWorldPosition(), at);
    // Past our reach, a part by its name in our world breaks now (a pane
    // the partner shot across the street, 150 m off: it waited for our V
    // until 2026-12-11), and waits until it did; a nameless piece, an
    // impulse at a place, needs that place's physics near our V.
    let far = distance > TandemObjectSync.Reach();
    let when = waited ? ", which waited for us" : "";
    // A world node's instance (props.md, "World nodes"): ours by its name.
    let node = TandemObjects.NodePartOf(name);
    if EntityID.IsDefined(entity) && node >= 0 {
      return this.BreakNode(entity, node, name, at, player, waited, far);
    }
    if EntityID.IsDefined(entity) && IsNameValid(name) {
      let object = GameInstance.FindEntityByID(game, entity);
      let part = IsDefined(object) ? object.TandemDestructionPart(name) : null;
      if IsDefined(part) && far {
        return this.BreakFar(event, part, distance);
      }
      if IsDefined(part) {
        if !part.IsFractured() {
          if waited {
            TandemObjects.Replaying(entity, name, at);
          }
          TandemObjectSync.Trigger(part);
          // Its pieces followed only as it happens: one of the session's
          // past (a late joiner's replay, one that waited for our V) lies
          // where the record has it (devices::FreshBreak).
          let past = waited || !event.fresh;
          if !past {
            TandemPropSync.Broken(game, entity);
          }
          this.m_parts += 1;
          this.LogSome(s"glass: player \(player) broke part \(NameToString(name)) of \(TandemNative.EntityHex(entity))\(when)\(past && !waited ? ", long since" : ""): triggered here");
        } else if waited {
          // Broken as it streamed in, before this try (once a second): the
          // session's record of its pieces breaks it again (Props.reds,
          // "broke this session, whole here again"). Said, or a break that
          // waited ended without a word (pair-glass-far, 2026-12-21).
          this.m_parts += 1;
          this.LogSome(s"glass: player \(player) broke part \(NameToString(name)) of \(TandemNative.EntityHex(entity))\(when): fractured here already");
        }
        return true;
      }
      if far || (!IsDefined(object) && distance > TandemObjectSync.PartReach()) {
        return false;
      }
      this.LogSome(s"glass: player \(player) broke part \(NameToString(name)) of \(TandemNative.EntityHex(entity)), not here by that name: an impulse at its place");
    }
    if far {
      return false;
    }
    if waited {
      TandemObjects.Replaying(entity, name, at);
    }
    this.Pulse(ours, at);
    this.m_pulses += 1;
    this.LogSome(s"glass: player \(player) broke something at (\(at.X) \(at.Y) \(at.Z))\(when): an impulse there");
    return true;
  }

  // Another game's world node instance broke: ours breaks the engine's way
  // (its hit listener: its fracture effect, its body let go). False: the
  // node is not in our world yet (it waits).
  // `far`: past our reach, it waits again when it did not break (its
  // physics not made yet out there), until it does or our V comes.
  private func BreakNode(entity: EntityID, part: Int32, name: CName, at: Vector4, player: Uint32, waited: Bool, far: Bool) -> Bool {
    let state = TandemObjects.NodeState(entity, part);
    if state == 0 {
      return false;
    }
    let what = s"node \(TandemNative.EntityHex(entity))/\(part)";
    if state == 3 {
      return true;
    }
    if waited {
      TandemObjects.Replaying(entity, name, at);
    }
    if TandemObjects.NodeBreak(entity, part, at) {
      this.m_parts += 1;
      this.LogSome(s"glass: player \(player) broke \(what): broken here");
      return true;
    }
    if !far {
      this.LogSome(s"glass: player \(player) broke \(what): it does not break here (state \(state))");
    }
    return !far;
  }

  // A named part in our world past our reach: its own trigger, then it
  // waits (tried once a second) until our game shows it fractured. Its
  // pieces are nobody's to follow out there (props.md: 100 m). True: done.
  private func BreakFar(event: TandemObjectEvent, part: ref<PhysicalDestructionComponent>, distance: Float) -> Bool {
    let what = s"part \(NameToString(event.name)) of \(TandemNative.EntityHex(event.entity))";
    if part.IsFractured() {
      this.m_parts += 1;
      this.LogSome(s"glass: player \(event.player) broke \(what): fractured here, \(FloatToStringPrec(distance, 0)) m from our V");
      return true;
    }
    TandemObjects.Replaying(event.entity, event.name, Vector4(event.x, event.y, event.z, 1.0));
    TandemObjectSync.Trigger(part);
    TandemNative.LogDebug(s"glass: player \(event.player) broke \(what), \(FloatToStringPrec(distance, 0)) m from our V: triggered here, waits until it shows");
    return false;
  }

  // How hard a replayed part is struck (TriggerDestruction's velocity).
  public static func BreakVelocity() -> Float { return 20.0; }
  // The fracture field type TriggerDestruction's event is (2.50:
  // physicsFractureFieldType.FF_TriggerDestructionEvent).
  public static func TriggerField() -> Int32 { return 4; }

  // A destruction component broken by its own TriggerDestruction. The
  // engine's handler of that event acts only on a component whose
  // destructionParams.fractureFieldMask takes FF_TriggerDestructionEvent,
  // and the world's take FF_Default alone (a lamp post's pole, a pane, a
  // frame: research devices.md §13.90): ours takes it first (Codeware's
  // destructionParams), or the call does nothing at all. Nothing else sends
  // that event, so the bit left set changes nothing else.
  public static func Trigger(part: ref<PhysicalDestructionComponent>) -> Void {
    let params = part.destructionParams;
    let mask = Cast<Int32>(params.fractureFieldMask);
    if (mask & TandemObjectSync.TriggerField()) == 0 {
      params.fractureFieldMask = Cast<Uint16>(mask | TandemObjectSync.TriggerField());
      part.destructionParams = params;
    }
    part.TriggerDestruction(TandemObjectSync.BreakVelocity());
  }
  // How far around the place the impulse reaches.
  public static func PulseRadius() -> Float { return 1.0; }

  // The physics impulse a grenade pushes the world with
  // (CombatGadgetHelper.SpawnPhysicalImpulse), at a place: no attack with
  // it, so nothing is hit or hurt.
  private func Pulse(source: ref<GameObject>, at: Vector4) -> Void {
    let effect = GameInstance.GetGameEffectSystem(this.GetGameInstance()).CreateEffectStatic(n"physicalImpulseSphere", n"None", source);
    if !IsDefined(effect) {
      return;
    }
    EffectData.SetFloat(effect.GetSharedData(), GetAllBlackboardDefs().EffectSharedData.radius, TandemObjectSync.PulseRadius());
    EffectData.SetVector(effect.GetSharedData(), GetAllBlackboardDefs().EffectSharedData.position, at);
    effect.Run();
  }

  // ---- commands (tools/game.sh cmd glass ...) ----

  public func Command(command: String) -> Void {
    let game = this.GetGameInstance();
    let ours = GetPlayer(game);
    let words = StrSplit(command, " ");
    let verb = ArraySize(words) > 1 ? words[1] : "";
    if Equals(verb, "") {
      TandemNative.Log(TandemObjects.Report());
      TandemNative.Log(s"glass: replayed here: \(this.m_parts) part(s) triggered, \(this.m_pulses) impulse(s), \(this.m_far) waited for our V, \(ArraySize(this.m_waiting)) waiting");
      return;
    }
    if !IsDefined(ours) {
      return;
    }
    if Equals(verb, "find") {
      let radius = ArraySize(words) > 2 ? StringToFloat(words[2]) : 0.0;
      TandemObjectSync.FindAround(game, ours, radius > 0.0 ? radius : TandemObjectSync.FindRadius());
      return;
    }
    // The entity named (16 hex digits: one `glass find` listed), else what
    // V looks at.
    let hex = ArraySize(words) > 2 ? words[2] : "";
    let named = StrLen(hex) == 16 ? GameInstance.FindEntityByID(game, TandemObjects.EntityFromHex(hex)) as GameObject : null;
    if StrLen(hex) == 16 && !IsDefined(named) {
      TandemNative.Log(s"glass: \(hex) is not in our world");
      return;
    }
    if Equals(verb, "at") {
      TandemNative.Log(s"glass: \(hex) \(TandemObjectSync.Parts(named))");
      return;
    }
    let targeting = GameInstance.GetTargetingSystem(game);
    let at = IsDefined(named) ? named.GetWorldPosition() : targeting.GetLookAtPosition(ours, true, true);
    if Equals(verb, "break") {
      if Vector4.IsZero(at) {
        TandemNative.Log("glass: V looks at nothing");
        return;
      }
      TandemNative.Log(s"glass: an impulse of \(TandemObjectSync.PulseRadius()) m at (\(at.X) \(at.Y) \(at.Z)), as for another game's break");
      this.Pulse(ours, at);
    } else if Equals(verb, "part") {
      let object = IsDefined(named) ? named : targeting.GetLookAtObject(ours, true, true);
      let parts = IsDefined(object) ? object.TandemDestructionParts() : [];
      if ArraySize(parts) == 0 {
        TandemNative.Log("glass: V looks at no entity with a destruction component");
        return;
      }
      for part in parts {
        TandemNative.Log(s"glass: part \(NameToString(part.GetName())) of \(TandemNative.EntityHex(object.GetEntityID())) (fractured \(part.IsFractured())): triggered");
        TandemObjectSync.Trigger(part);
      }
    } else {
      TandemNative.Log(s"glass: unknown command: \(command) (glass, glass find [M], glass at HEX, glass break [HEX], glass part [HEX])");
    }
  }

  // (test) How far round our V `glass find` looks when nobody says, and
  // the candidates it names at most.
  public static func FindRadius() -> Float { return 30.0; }
  public static func FindShown() -> Int32 { return 16; }

  // (test) An entity's destruction parts, and how many are broken here
  // (glass at HEX).
  public static func Parts(object: ref<GameObject>) -> String {
    if !IsDefined(object) {
      return "none";
    }
    let parts = object.TandemDestructionParts();
    let broken = 0;
    for part in parts {
      if part.IsFractured() {
        broken += 1;
      }
    }
    let at = object.GetWorldPosition();
    return s"(\(NameToString(object.GetClassName()))) at \(at.X) \(at.Y) \(at.Z): \(ArraySize(parts)) part(s), \(broken) fractured";
  }

  // (test) Breakable things within `radius` m of our V (glass find [M];
  // find_glass, tools/scenario.sh): placed game objects (a static id: the
  // same entity and part in every game, as a break is told) with a
  // destruction component not fractured yet (a Window, a DisplayGlass, a
  // road sign). World glass has no entity and is not listed. Entity
  // queries, no ray (a ray cast down crashed the game, 5cca1232): the
  // game's entity list and the targeting system's, as `props find`. Logs
  // each found, then the counts and the nearest.
  // script logic: a test command's search, engine queries only.
  public static func FindAround(game: GameInstance, ours: ref<PlayerPuppet>, radius: Float) -> Void {
    let here = ours.GetWorldPosition();
    let listed = GameInstance.GetEntityList(game);
    let targeted = ours.GetEntitiesAroundObject(radius);
    let all = listed;
    for entity in targeted {
      ArrayPush(all, entity);
    }
    let seen: array<Uint64>;
    let breakable = 0;
    let broken = 0;
    let found = 0;
    let nearest = "none";
    let nearestAt = radius + 1.0;
    for entity in all {
      let object = entity as GameObject;
      let id = IsDefined(object) ? object.GetEntityID() : EntityID.FromHash(0ul);
      let hash = EntityID.ToHash(id);
      let at = IsDefined(object) ? object.GetWorldPosition() : here;
      let distance = Vector4.Distance(here, at);
      if IsDefined(object) && EntityID.IsStatic(id) && distance <= radius && !ArrayContains(seen, hash) {
        ArrayPush(seen, hash);
        let parts = object.TandemDestructionParts();
        let whole = 0;
        for part in parts {
          if !part.IsFractured() {
            whole += 1;
          }
        }
        if ArraySize(parts) > 0 {
          breakable += 1;
        }
        if ArraySize(parts) > 0 && whole == 0 {
          broken += 1;
        } else if whole > 0 {
          found += 1;
          let hex = TandemNative.EntityHex(id);
          if found <= TandemObjectSync.FindShown() {
            TandemNative.Log(s"glass: found \(hex) (\(NameToString(object.GetClassName()))) at \(at.X) \(at.Y) \(at.Z), \(FloatToStringPrec(distance, 1)) m: \(whole) part(s) whole");
          }
          if distance < nearestAt {
            nearestAt = distance;
            nearest = s"\(hex) (\(NameToString(object.GetClassName()))) at \(FloatToStringPrec(distance, 1)) m";
          }
        }
      }
    }
    TandemNative.Log(s"glass: find within \(radius) m: \(ArraySize(listed)) listed, \(ArraySize(targeted)) targeted, \(breakable) with a destruction part, \(broken) broken already, \(found) whole, nearest \(nearest)");
  }
}

// An entity's destruction component by its name, and all of them.
@addMethod(Entity)
public func TandemDestructionPart(name: CName) -> ref<PhysicalDestructionComponent> {
  return this.FindComponentByName(name) as PhysicalDestructionComponent;
}

@addMethod(Entity)
public func TandemDestructionParts() -> array<ref<PhysicalDestructionComponent>> {
  let parts: array<ref<PhysicalDestructionComponent>>;
  for component in this.GetComponents() {
    let part = component as PhysicalDestructionComponent;
    if IsDefined(part) {
      ArrayPush(parts, part);
    }
  }
  return parts;
}

// A destruction component of this entity broke (the engine's notice to its
// entity), on whatever thread: queued with its name, told on the tick.
public abstract class TandemGlass {
  public static func Queue(object: ref<GameObject>, evt: ref<PhysicalDestructionEvent>) -> Void {
    if TandemNative.IsStarted() && IsDefined(evt) {
      TandemStreaming.QueuePoint(TandemPointKind.Fracture(), object.GetEntityID(), EntityID.FromHash(0ul), evt.componentName, object.GetWorldPosition(), Cast<Int32>(evt.levelOfDestruction));
    }
  }
}

@wrapMethod(GameObject)
protected cb func OnPhysicalDestructionEvent(evt: ref<PhysicalDestructionEvent>) -> Bool {
  TandemGlass.Queue(this, evt);
  return wrappedMethod(evt);
}

// The classes with a handler of their own (none calls the one above).
@wrapMethod(DestructibleMasterDevice)
protected cb func OnPhysicalDestructionEvent(evt: ref<PhysicalDestructionEvent>) -> Bool {
  TandemGlass.Queue(this, evt);
  return wrappedMethod(evt);
}

@wrapMethod(DestructibleMasterLight)
protected cb func OnPhysicalDestructionEvent(evt: ref<PhysicalDestructionEvent>) -> Bool {
  TandemGlass.Queue(this, evt);
  return wrappedMethod(evt);
}

@wrapMethod(DisplayGlass)
protected cb func OnPhysicalDestructionEvent(evt: ref<PhysicalDestructionEvent>) -> Bool {
  TandemGlass.Queue(this, evt);
  return wrappedMethod(evt);
}

@wrapMethod(BillboardDevice)
protected cb func OnPhysicalDestructionEvent(evt: ref<PhysicalDestructionEvent>) -> Bool {
  TandemGlass.Queue(this, evt);
  return wrappedMethod(evt);
}

@wrapMethod(BaseDestructibleDevice)
protected cb func OnPhysicalDestructionEvent(evt: ref<PhysicalDestructionEvent>) -> Bool {
  TandemGlass.Queue(this, evt);
  return wrappedMethod(evt);
}

@wrapMethod(DestructibleRoadSign)
protected cb func OnPhysicalDestructionEvent(evt: ref<PhysicalDestructionEvent>) -> Bool {
  TandemGlass.Queue(this, evt);
  return wrappedMethod(evt);
}

@wrapMethod(RetractableAd)
protected cb func OnPhysicalDestructionEvent(evt: ref<PhysicalDestructionEvent>) -> Bool {
  TandemGlass.Queue(this, evt);
  return wrappedMethod(evt);
}

@wrapMethod(ElectricLight)
protected cb func OnPhysicalDestructionEvent(evt: ref<PhysicalDestructionEvent>) -> Bool {
  TandemGlass.Queue(this, evt);
  return wrappedMethod(evt);
}

@wrapMethod(Window)
protected cb func OnPhysicalDestructionEvent(evt: ref<PhysicalDestructionEvent>) -> Bool {
  TandemGlass.Queue(this, evt);
  return wrappedMethod(evt);
}

@wrapMethod(RoadBlock)
protected cb func OnPhysicalDestructionEvent(evt: ref<PhysicalDestructionEvent>) -> Bool {
  TandemGlass.Queue(this, evt);
  return wrappedMethod(evt);
}

// A piece of the world's own geometry broke (no entity: a pane of a shop
// front, a bus shelter): the engine tells where. Queued, as above.
@wrapMethod(gameDestructibleSpotsSystem)
protected cb func OnNotifyAboutFracture(localPlayerObj: wref<GameObject>, fracturePos: Vector4) -> Bool {
  if TandemNative.IsStarted() {
    TandemStreaming.QueuePoint(TandemPointKind.Fracture(), EntityID.FromHash(0ul), EntityID.FromHash(0ul), n"None", fracturePos, 0);
  }
  return wrappedMethod(localPlayerObj, fracturePos);
}
