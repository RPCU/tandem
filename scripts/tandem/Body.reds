// V's bodies for the other players: V's own third-person template
// (player_{wa,ma}_tpp.ent, see tweaks/tandem/puppet.tweak) with NPC
// locomotion grafted on while the engine builds it, and a look applied once
// it exists.
//
// The graft (measured with the probe, docs/research/engine-knowledge.md §12):
// an NPC's walk/run clips live in the animation sets its
// entAnimationSetupExtensionComponents add ("Gameplay Animation Setup",
// "Special Locomotion Setup", "Fear Extension"...) and its root animated
// component runs the NPC graph. V's template has neither. At the start of a
// session a donor of each body (an NPC with the same skeleton) is spawned out
// of sight, its root graph, root sets and extension sets are captured in
// Codeware's Entity/Extract event, and it is deleted. Each puppet then gets,
// in the same event: the donor's graph, its root sets added to V's (under a
// new setup hash: the engine keys setups by it), and every donor extension
// set added to V's "Character Entity Animation Setup" extension (already
// bound to V's root).

//
// What is kept of a donor is copies, made in its own Extract event, before the
// engine builds it: a puppet's event came some 65 ms later, while other threads
// still built the donor, and copied its live components (Clone reads every
// handle of theirs: 239 of 268 bodies in our logs, 2026-12-27). A handle read as
// another thread replaces it can cost its object a reference (research re.md
// §13.640).

public class TandemDonor {
  public let record: String;
  public let id: EntityID;
  public let ready: Bool;
  public let deleted: Bool;
  public let graph: ResourceRef;
  public let rootSets: array<animAnimSetupEntry>;
  public let extensionSets: array<animAnimSetupEntry>;
  // NPCStatesComponent's anim feature names (template data; V's template
  // leaves them empty, so its stance, upper body and high-level state never
  // reach the graph).
  public let stateFeatures: array<CName>;
  // The NPC's senseVisibleObjectComponent: what other NPCs' senses see.
  // V's TPP cutscene template has none, so without it a puppet is invisible
  // to every NPC (never detected, never a target: engine-knowledge §13.11).
  public let visible: ref<IComponent>;
  // Its senseComponent: NPC senses see "agents", objects with senses of
  // their own (IsAgentVisible stayed false with the visible object alone).
  public let senses: ref<IComponent>;
  // Its HitPhysicalQueryMesh collider: the shape bullets and blows are
  // tested against (V's TPP template has none, so nothing ever hit a puppet).
  public let hitMesh: ref<IComponent>;
  // Its interaction component (ScriptedPuppet's `Interaction`: an NPC's
  // Talk, Loot and Grapple layers): what the prompts on another player are
  // set on (Prompts.reds) when V's template has none of its own.
  public let interaction: ref<IComponent>;
}

public class TandemBodies {
  private let m_game: GameInstance;
  private let m_startedAt: Float;
  private let m_female: ref<TandemDonor>;
  private let m_male: ref<TandemDonor>;
  // Codeware callbacks stay registered for the world's life: unregistering
  // while a job thread dispatches one hung the game (2026-11-17). Stopping
  // only turns the handler off.
  private let m_active: Bool;
  // tandem.ini native_prompts, read at the start (the graft runs on job
  // threads): off, a body gets no interaction component from its donor.
  private let m_interactive: Bool;
  // Our own V's influence obstacle (its template's
  // gameinfluenceObstacleComponent, `influenceObstacle`), cloned on the game
  // thread once our V exists: what puts the player on the influence map the
  // NPCs' movement steers around (research §13.411). The copy's template
  // has none, so each body is given a clone (MakeObstacle). Set once, never
  // replaced: the graft reads it on job threads.
  private let m_obstacle: ref<IComponent>;
  // Our V's hit capsule (its HitPhysicalQueryMesh: an entColliderComponent
  // of the preset "Player Hitbox", the one shape a boss's grab sweeps for:
  // research §13.413), copied from our V at the start, before any puppet is
  // built: each puppet carries it as CapsuleName(), off but while a boss of
  // ours grabs at it (Grabs.reds). None: our V had none (such a grab is
  // handed over at once).
  private let m_capsule: ref<IComponent>;

  // Our V's own slots, read at the start: no puppet copies any of them
  // (CopyNothing). Set once, before the callbacks: the graft reads it on job
  // threads.
  private let m_ourSlots: array<TweakDBID>;

  public static func FemaleRecord() -> String {
    return "Character.TandemPuppetWa";
  }

  public static func MaleRecord() -> String {
    return "Character.TandemPuppetMa";
  }

  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
    this.m_active = true;
    this.m_interactive = NotEquals(TandemNative.Setting("native_prompts"), "off");
    this.m_capsule = TandemBodies.CopyCapsule(GetPlayer(game));
    this.m_ourSlots = TandemBodies.OurSlots();
    this.m_startedAt = this.Now();
    this.m_female = new TandemDonor();
    this.m_female.record = "Character.TandemDonorWa";
    this.m_male = new TandemDonor();
    this.m_male.record = "Character.TandemDonorMa";

    let callbacks = GameInstance.GetCallbackSystem();
    let records = [this.m_female.record, this.m_male.record, TandemBodies.FemaleRecord(), TandemBodies.MaleRecord()];
    for record in records {
      callbacks.RegisterCallback(n"Entity/Extract", this, n"OnExtract")
        .AddTarget(EntityTarget.RecordID(TDBID.Create(record)));
    }
    this.SpawnDonor(this.m_female);
    this.SpawnDonor(this.m_male);
    this.CaptureObstacle();
  }

  public func Stop() -> Void {
    this.m_active = false;
    this.DeleteDonor(this.m_female);
    this.DeleteDonor(this.m_male);
  }

  // Capture the donors again (after a hot reload), same callbacks.
  public func Recapture() -> Void {
    this.DeleteDonor(this.m_female);
    this.DeleteDonor(this.m_male);
    let female = new TandemDonor();
    female.record = this.m_female.record;
    let male = new TandemDonor();
    male.record = this.m_male.record;
    this.m_female = female;
    this.m_male = male;
    this.m_startedAt = this.Now();
    this.SpawnDonor(this.m_female);
    this.SpawnDonor(this.m_male);
  }

  // Both donors captured, or given up on (a puppet then glides).
  public func Ready() -> Bool {
    return (this.m_female.ready && this.m_male.ready) || this.Now() - this.m_startedAt > 15.0;
  }

  public func Tick() -> Void {
    this.CaptureObstacle();
    if this.m_female.ready {
      this.DeleteDonor(this.m_female);
    }
    if this.m_male.ready {
      this.DeleteDonor(this.m_male);
    }
  }

  private func Now() -> Float {
    return EngineTime.ToFloat(GameInstance.GetSimTime(this.m_game));
  }

  // Our V's influence obstacle, cloned once (game thread: Start, Tick).
  private func CaptureObstacle() -> Void {
    if IsDefined(this.m_obstacle) {
      return;
    }
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    for component in player.GetComponents() {
      if Equals(component.GetClassName(), n"gameinfluenceObstacleComponent") {
        this.m_obstacle = component.Clone() as IComponent;
        TandemNative.Log(s"body: our V's influence obstacle \(NameToString(component.GetName())) taken for the bodies");
        return;
      }
    }
  }

  // Below V, out of sight; it lives for a frame or two.
  private func SpawnDonor(donor: ref<TandemDonor>) -> Void {
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    let position = player.GetWorldPosition();
    position.Z -= 40.0;
    let spec = new DynamicEntitySpec();
    spec.recordID = TDBID.Create(donor.record);
    spec.position = position;
    spec.orientation = player.GetWorldOrientation();
    spec.alwaysSpawned = true;
    spec.persistState = false;
    spec.persistSpawn = false;
    spec.spawnInView = true;
    ArrayPush(spec.tags, n"Tandem.Donor");
    donor.id = TandemEntities.Create(spec);
    if !EntityID.IsDefined(donor.id) {
      TandemNative.Log(s"body: no donor \(donor.record)");
    }
  }

  private func DeleteDonor(donor: ref<TandemDonor>) -> Void {
    if IsDefined(donor) && !donor.deleted && EntityID.IsDefined(donor.id) {
      donor.deleted = true;
      TandemEntities.Delete(donor.id);
    }
  }

  // ---- the graft, on a job thread, before the entity is built ----

  // job thread safe: it edits the template being built (the tick is too late)
  // and each donor's Extract writes only its own TandemDonor, `ready` last;
  // Graft, MakeVisible, Ready and Tick read a donor only once it is ready,
  // written once, holding copies only; Recapture makes new ones. This runs
  // beside the script tick (streaming's jobs are not the frame's).
  private cb func OnExtract(event: ref<EntityBuilderEvent>) {
    if !this.m_active {
      return;
    }
    let builder = event.GetEntityBuilder();
    let id = builder.GetRecordID();
    let components = builder.GetTemplate().GetComponents();
    let appearance = builder.GetAppearance();
    if IsDefined(appearance) {
      for component in appearance.GetComponents() {
        ArrayPush(components, component);
      }
    }
    if Equals(id, TDBID.Create(this.m_female.record)) {
      this.Capture(this.m_female, components);
    } else if Equals(id, TDBID.Create(this.m_male.record)) {
      this.Capture(this.m_male, components);
    } else if Equals(id, TDBID.Create(TandemBodies.FemaleRecord())) {
      TandemBodies.CopyNothing("female", components, this.m_ourSlots);
      this.Graft("female", this.m_female, components);
      this.MakeVisible("female", this.m_female, builder);
      this.MakeInteractive("female", this.m_female, builder, components);
      this.MakeObstacle("female", builder);
      this.GiveCapsule("female", builder);
    } else if Equals(id, TDBID.Create(TandemBodies.MaleRecord())) {
      TandemBodies.CopyNothing("male", components, this.m_ourSlots);
      this.Graft("male", this.m_male, components);
      this.MakeVisible("male", this.m_male, builder);
      this.MakeInteractive("male", this.m_male, builder, components);
      this.MakeObstacle("male", builder);
      this.GiveCapsule("male", builder);
    } else if Equals(id, TDBID.Create(TandemBodies.JohnnyRecord())) {
      TandemBodies.ShowPhantom(components);
    }
  }

  // V's cutscene template stands in for our own V in the game's scenes: its
  // gameImpostorComponent listens to our V's slots and puts each item there
  // in the body's own (research appearance.md §13.503). A partner's puppet
  // showed whatever our V drew, on every game (pair-arms, 2026-12-24 17:33);
  // with our hands alone left out, our V's holstered arms still came and
  // went on it (RightArm), and as they went they took the puppet's own, the
  // same appearances: empty sleeves (19:36). A puppet is its player's alone,
  // its look and its Held: every slot of our V's is left out, while the
  // engine builds the body.
  public static func CopyNothing(body: String, components: array<ref<IComponent>>, ours: array<TweakDBID>) -> Void {
    for component in components {
      let impostor = component as gameImpostorComponent;
      if IsDefined(impostor) {
        let omitted = impostor.slotIDsToOmit;
        for slot in ours {
          if !ArrayContains(omitted, slot) {
            ArrayPush(omitted, slot);
          }
        }
        impostor.slotIDsToOmit = omitted;
        TandemNative.Log(s"body: the \(body) body copies nothing of our V (\(ArraySize(omitted)) slots left out)");
        return;
      }
    }
    TandemNative.Log(s"body: the \(body) body copies nothing of our V (no impostor component)");
  }

  // The slots of our V's record, all it can hold or wear by (a mod's too).
  public static func OurSlots() -> array<TweakDBID> {
    let slots: array<TweakDBID>;
    let own: array<wref<AttachmentSlot_Record>>;
    let record = TweakDBInterface.GetCharacterRecord(t"Character.Player_Puppet_Base");
    if IsDefined(record) {
      record.AttachmentSlots(own);
    }
    for slot in own {
      ArrayPush(slots, slot.GetID());
    }
    if ArraySize(slots) == 0 {
      TandemDegraded.Fallback("body incomplete", "our V's record says no slot: a partner's body copies what our V holds and wears");
    }
    return slots;
  }

  // A player as Johnny (Character.TandemJohnny, tweaks/tandem/puppet.tweak).
  public static func JohnnyRecord() -> String {
    return "Character.TandemJohnny";
  }

  // Johnny's template carries a phantom component (gamePhantomEntitySystem:
  // research scene-replay.md §7) that shows him only while a workspot plays
  // him; a puppet walks by its movement controller (root motion): this
  // body's is made visible in every state, while the engine builds it.
  public static func ShowPhantom(components: array<ref<IComponent>>) -> Void {
    for component in components {
      let phantom = component as gamePhantomEntityComponent;
      if IsDefined(phantom) {
        let params = phantom.params;
        ArrayClear(params.phantomVisibleStates);
        ArrayPush(params.phantomVisibleStates, gamePhantomEntityState.RootMotion);
        ArrayPush(params.phantomVisibleStates, gamePhantomEntityState.Workspot);
        ArrayPush(params.phantomVisibleStates, gamePhantomEntityState.MoveOnSpline);
        phantom.params = params;
        TandemNative.Log("body: Johnny's body visible in every phantom state");
        return;
      }
    }
    TandemNative.Log("body: Johnny's body has no phantom component");
  }

  private func Capture(donor: ref<TandemDonor>, components: array<ref<IComponent>>) -> Void {
    if donor.ready {
      return; // built again: a puppet's job may be reading what the first gave
    }
    let root = TandemBodies.RootOf(components);
    if !IsDefined(root) {
      TandemNative.Log(s"body: donor \(donor.record) has no root animated component");
      return;
    }
    donor.graph = root.graph;
    donor.rootSets = root.animations.gameplay;
    ArrayClear(donor.extensionSets);
    for component in components {
      let extension = component as entAnimationSetupExtensionComponent;
      if IsDefined(extension) {
        for entry in extension.animations.gameplay {
          ArrayPush(donor.extensionSets, entry);
        }
      }
    }
    donor.visible = null;
    donor.senses = null;
    donor.hitMesh = null;
    donor.interaction = null;
    for component in components {
      if Equals(component.GetName(), n"Interaction") && IsDefined(component as InteractionComponent) {
        donor.interaction = component.Clone() as IComponent;
      }
      if Equals(component.GetClassName(), n"senseVisibleObjectComponent") {
        donor.visible = component.Clone() as IComponent;
      } else if Equals(component.GetClassName(), n"senseComponent") {
        donor.senses = component.Clone() as IComponent;
      } else if Equals(component.GetName(), n"HitPhysicalQueryMesh") {
        donor.hitMesh = component.Clone() as IComponent;
      }
    }
    ArrayClear(donor.stateFeatures);
    let states = TandemBodies.StatesOf(components);
    if IsDefined(states) {
      donor.stateFeatures = (states as NPCStatesComponent).TandemFeatureNames();
    }
    // Which wrappers gate the donor's sets (inCrouch, combatLocomotion…).
    let gates = "";
    for entry in donor.extensionSets {
      for variable in entry.variableNames {
        if !StrContains(gates, NameToString(variable)) {
          gates += s" \(NameToString(variable))";
        }
      }
    }
    TandemNative.Log(s"body: donor \(donor.record) set gates:\(gates)");
    // (measure) the donor's meshes, by class and name: which of them are a
    // whole default body and head, for a puppet left without a look.
    let meshes = "";
    for component in components {
      if IsDefined(component as IVisualComponent) && StrContains(NameToString(component.GetClassName()), "Mesh") {
        meshes += s" \(NameToString(component.GetName()))";
      }
    }
    TandemNative.Log(s"body: donor \(donor.record) meshes:\(meshes)");
    donor.ready = true;
    TandemNative.Log(s"body: donor \(donor.record) captured, \(ArraySize(donor.rootSets)) root and \(ArraySize(donor.extensionSets)) extension sets, state features \(TandemBodies.Names(donor.stateFeatures)), visible object \(IsDefined(donor.visible)), interaction \(IsDefined(donor.interaction))");
  }

  // A puppet is seen by NPCs as its V is by them: the donor's visible
  // object, cloned into the body being built.
  private func MakeVisible(body: String, donor: ref<TandemDonor>, builder: ref<EntityBuilderWrapper>) -> Void {
    if !donor.ready || !IsDefined(donor.visible) {
      TandemNative.Log(s"body: no visible object for the \(body) body: NPCs will not see it");
      TandemDegraded.Fallback("body incomplete", s"no visible object for the \(body) body: NPCs will not see it");
      return;
    }
    builder.GetTemplate().AddComponent(donor.visible.Clone() as IComponent);
    if IsDefined(donor.senses) {
      builder.GetTemplate().AddComponent(donor.senses.Clone() as IComponent);
    }
    if IsDefined(donor.hitMesh) {
      builder.GetTemplate().AddComponent(donor.hitMesh.Clone() as IComponent);
    }
    TandemNative.Log(s"body: \(body) body visible to NPCs (senses \(IsDefined(donor.senses)), hit mesh \(IsDefined(donor.hitMesh)))");
  }

  // A puppet is an obstacle to our NPCs' paths as our own V is: a clone of
  // our V's influence obstacle in the body being built (an NPC walking its
  // scripted path steers around the other V as around ours; scripted-
  // moments.md, "An NPC's path through another V"). On and off with where
  // its V stands: PuppetDriving.reds DriveObstacle.
  private func MakeObstacle(body: String, builder: ref<EntityBuilderWrapper>) -> Void {
    if !IsDefined(this.m_obstacle) {
      TandemNative.Log(s"body: no influence obstacle for the \(body) body: our NPCs will walk through it");
      TandemDegraded.Fallback("body incomplete", s"no influence obstacle for the \(body) body (our V had none to copy): our NPCs walk their paths through it");
      return;
    }
    builder.GetTemplate().AddComponent(this.m_obstacle.Clone() as IComponent);
    TandemNative.Log(s"body: \(body) body an obstacle to our NPCs' paths");
  }

  // A puppet takes the game's own prompts (Prompts.reds) on the component
  // ScriptedPuppet looks for, `Interaction`: its template's own, else the
  // donor's, cloned into the body being built with its layers (GenericTalk
  // among them). Said either way: Prompts.reds draws the prompts itself on
  // a body left without one.
  private func MakeInteractive(body: String, donor: ref<TandemDonor>, builder: ref<EntityBuilderWrapper>, components: array<ref<IComponent>>) -> Void {
    for component in components {
      if Equals(component.GetName(), n"Interaction") && IsDefined(component as InteractionComponent) {
        TandemNative.Log(s"body: \(body) body has an Interaction component of its own");
        return;
      }
    }
    if !this.m_interactive {
      TandemNative.Log(s"body: \(body) body has no Interaction component, none grafted (native_prompts = off)");
      return;
    }
    if !donor.ready || !IsDefined(donor.interaction) {
      TandemNative.Log(s"body: no Interaction component for the \(body) body (donor ready \(donor.ready)): its prompts are drawn");
      TandemDegraded.Fallback("prompt drawn", s"no Interaction component for the \(body) body (donor ready \(donor.ready))");
      return;
    }
    builder.GetTemplate().AddComponent(donor.interaction.Clone() as IComponent);
    TandemNative.Log(s"body: \(body) body given \(donor.record)'s Interaction component");
  }

  // A puppet is found by a boss's grab as its V is by it: our V's own hit
  // capsule, cloned into the body being built (Grabs.reds arms it).
  private func GiveCapsule(body: String, builder: ref<EntityBuilderWrapper>) -> Void {
    if !IsDefined(this.m_capsule) {
      TandemNative.Log(s"body: no hit capsule of our V for the \(body) body: a boss's grab at it is handed over at once");
      return;
    }
    builder.GetTemplate().AddComponent(this.m_capsule.Clone() as IComponent);
    TandemNative.Log(s"body: \(body) body given our V's hit capsule (off but while a boss of ours grabs at it)");
  }

  public static func CapsuleName() -> CName {
    return n"TandemGrabCapsule";
  }

  // Our V's HitPhysicalQueryMesh (V's first-person template: a capsule of
  // the preset "Player Hitbox", query only), copied under CapsuleName()
  // with an id of its own. None: our V has none.
  private static func CopyCapsule(player: ref<PlayerPuppet>) -> ref<IComponent> {
    if !IsDefined(player) {
      return null;
    }
    let components = player.GetComponents();
    for component in components {
      if Equals(component.GetName(), n"HitPhysicalQueryMesh") && IsDefined(component as ColliderComponent) {
        let copy = component.Clone() as IComponent;
        if IsDefined(copy) {
          copy.name = TandemBodies.CapsuleName();
          copy.id = CreateCRUID(8390047925839868263ul);
          TandemNative.Log("body: our V's hit capsule copied for the puppets");
        }
        return copy;
      }
    }
    TandemNative.Log("body: our V has no hit capsule (HitPhysicalQueryMesh): none for the puppets");
    return null;
  }

  // A puppet's copy of our V's capsule (GiveCapsule). None: not a puppet,
  // or built without it.
  public static func Capsule(body: ref<Entity>) -> ref<ColliderComponent> {
    if !IsDefined(body) {
      return null;
    }
    let components = body.GetComponents();
    for component in components {
      if Equals(component.GetName(), TandemBodies.CapsuleName()) {
        return component as ColliderComponent;
      }
    }
    return null;
  }

  private func Graft(body: String, donor: ref<TandemDonor>, components: array<ref<IComponent>>) -> Void {
    if !donor.ready {
      TandemNative.Log(s"body: no donor for the \(body) body yet, it will glide");
      TandemDegraded.Fallback("body incomplete", s"no donor for the \(body) body yet: it will glide");
      return;
    }
    let root = TandemBodies.RootOf(components);
    if !IsDefined(root) {
      TandemNative.Log(s"body: the \(body) body has no root animated component");
      return;
    }
    let setup = root.animations;
    for entry in donor.rootSets {
      ArrayPush(setup.gameplay, entry);
    }
    setup.hash = setup.hash + Cast<Uint64>(7919);
    root.animations = setup;
    root.graph = donor.graph;

    let states = TandemBodies.StatesOf(components);
    if IsDefined(states) && ArraySize(donor.stateFeatures) == 3 {
      (states as NPCStatesComponent).TandemSetFeatureNames(donor.stateFeatures);
    }

    for component in components {
      let extension = component as entAnimationSetupExtensionComponent;
      if IsDefined(extension) && StrContains(NameToString(extension.GetName()), "Character") {
        let sets = extension.animations;
        for entry in donor.extensionSets {
          ArrayPush(sets.gameplay, entry);
        }
        sets.hash = sets.hash + Cast<Uint64>(7919);
        extension.animations = sets;
        TandemNative.Log(s"body: \(body) body grafted from \(donor.record)");
        return;
      }
    }
    TandemNative.Log(s"body: the \(body) body has no Character extension, locomotion sets missing");
    TandemDegraded.Fallback("body incomplete", s"the \(body) body has no Character extension: locomotion sets missing");
  }

  public static func StateFeatureFields() -> array<CName> {
    return [n"m_stanceAnimFeatureName", n"m_upperBodyAnimFeatureName", n"m_highLevelAnimFeatureName"];
  }

  public static func StatesOf(components: array<ref<IComponent>>) -> ref<IComponent> {
    for component in components {
      if IsDefined(component as NPCStatesComponent) {
        return component;
      }
    }
    return null;
  }

  public static func Names(names: array<CName>) -> String {
    let text = "";
    for name in names {
      text += s" \(NameToString(name))";
    }
    return text;
  }

  public static func RootOf(components: array<ref<IComponent>>) -> ref<AnimatedComponent> {
    for component in components {
      let animated = component as AnimatedComponent;
      if IsDefined(animated) && Equals(animated.GetName(), n"root") {
        return animated;
      }
    }
    return null;
  }
}

// The anim feature names an NPC's state machine applies its stance, upper
// body and high-level state under (private fields, template data).
@addMethod(NPCStatesComponent)
public func TandemFeatureNames() -> array<CName> {
  return [this.m_stanceAnimFeatureName, this.m_upperBodyAnimFeatureName, this.m_highLevelAnimFeatureName];
}

@addMethod(NPCStatesComponent)
public func TandemSetFeatureNames(names: array<CName>) -> Void {
  this.m_stanceAnimFeatureName = names[0];
  this.m_upperBodyAnimFeatureName = names[1];
  this.m_highLevelAnimFeatureName = names[2];
}
