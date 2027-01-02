// Scene replay (docs/architecture/scene-replay.md): the host's story scenes
// as its guests watch them. The scene runs on the host's game only; a guest
// never plays its own copy. The host says that a scene is on and where it is
// staged, which of the NPCs it shares act in it, each actor's body pose
// (plugin, engine/posestream.cpp) and each voiced line with the moment it
// began. A guest draws the poses on its proxies, plays each line's
// voice-over itself (the game's own dialog line event, queued on the
// speaker: the guest's language, the speaker's place in the world), shows
// Johnny with his glitch when he comes and goes, offers its V a place to
// watch from, and never leaves it standing inside an actor.
//
// Off unless tandem.ini says scene_replay = on (nothing here is verified in
// game yet). The plugin turns the host's messages into cues (core/scene.hpp,
// tested without the game): this script only applies them.
//
// Owned by TandemStorySystem (Story.reds), which ticks it and passes it the
// story events 50 to 56 (StoryNatives.reds).

public class TandemSceneActor {
  public let npc: Uint32;
  // 1: a ghost (Johnny: there through the Relic only), 2: not shown now,
  // 4: its body is streamed.
  public let flags: Int32;
  // Guest: the proxy body bound to the pose stream.
  public let bound: Bool;
  public let boundTo: EntityID;
  // Guest: the proxy's face follows the host's (scene_rigs).
  public let faceOn: EntityID;
  public let faced: Bool;
  // Guest: its proxy has been there; a ghost: shown now.
  public let seen: Bool;
  public let shown: Bool;
  // Guest: the host let it go; released on the tick unless it is said again
  // first (LetGo).
  public let gone: Bool;
}

public class TandemSceneVoice {
  public let line: Uint64;
  public let speaker: EntityID;
  public let holocall: Bool;
}

// Guest: something the host's scene put in an actor's (or a V's) hand.
public class TandemSceneHeld {
  public let prop: Uint32;
  public let record: TweakDBID;
  public let npc: Uint32;
  public let player: Uint32;
  public let left: Bool;
  // In the hand of this body now.
  public let placed: Bool;
  public let on: EntityID;
  // Its grip (the host's, TandemStory.SceneGripLocal): set on the item, and
  // checked the ticks after (TandemStory.SceneGripCheck); the reads of the
  // hand left, the sets left, the checks of this set left; the item set and
  // the local transform it was given.
  public let gripSet: Bool;
  public let gripChecked: Bool;
  public let gripTries: Int32;
  public let gripSets: Int32;
  public let gripChecks: Int32;
  public let gripItem: EntityID;
  public let gripAt: Vector4;
  public let gripTurn: Quaternion;
  // Let go by the host (LetGo), as an actor's.
  public let gone: Bool;

  // A grip to set anew (the prop in a hand, or the host's grip moved).
  public func GripAnew() -> Void {
    this.gripSet = false;
    this.gripChecked = false;
    this.gripTries = 8;
    this.gripSets = 3;
    this.gripChecks = 4;
  }
}

// A weapon a scene put in a hand and took out of it, to leave that body's
// inventory a second later: at the change itself it is still leaving the
// slot (TandemWeapons.Discard).
public class TandemScenePutDown {
  public let on: EntityID;
  public let item: ItemID;
  public let npc: Bool;
  public let since: Float;
}

// Guest: something the host's scene set down that nobody holds, spawned
// here from the same template.
public class TandemScenePlaced {
  public let prop: Uint32;
  public let entity: Uint64;
  public let id: EntityID;
  public let at: Vector4;
  public let turn: Quaternion;
  // Let go by the host (LetGo), as an actor's.
  public let gone: Bool;
}

// The next frame, while a cutscene's camera is sampled (host) or followed
// (guest).
public class TandemSceneFrame extends DelayCallback {
  public let scenes: wref<TandemScenes>;
  public let chain: Int32;

  public func Call() -> Void {
    if IsDefined(this.scenes) {
      this.scenes.Frame(this.chain);
    }
  }
}

public class TandemScenes {
  private let m_game: GameInstance;
  private let m_story: wref<TandemStorySystem>;
  // 0 off, 1 on, 2 with the actors' bodies (TandemStory.SceneReplay).
  private let m_mode: Int32;

  // Host: when we last sampled, the play we announced (0: none), the NPCs
  // whose bodies are read, and the test scene (cmd story scene test).
  private let m_lastSample: Float;
  private let m_play: Int32;
  private let m_sources: array<Uint32>;
  private let m_test: Bool;
  // Host: item entities that appeared while our scene played (props), the
  // test prop (cmd story scene prop), whether we listen for them.
  // Host: the NPCs whose faces are read (they speak) and until when.
  private let m_rigs: Bool;
  private let m_faces: array<Uint32>;
  private let m_propSeen: array<EntityID>;
  private let m_testProp: TweakDBID;
  private let m_propsListening: Bool;

  // Guest: the host's scene as heard.
  private let m_on: Bool;
  private let m_tier: Int32;
  private let m_flags: Int32;
  private let m_actors: array<ref<TandemSceneActor>>;
  // When the sound's mutes were last let go (SoundMix.reds).
  private let m_mixAt: Float;
  private let m_voices: array<ref<TandemSceneVoice>>;
  // The last line the host's call spoke, and when we heard of it: what a guest
  // that comes back to the call hears the rest of.
  private let m_callVoice: TandemStoryEvent;
  private let m_callVoiceAt: Float;
  private let m_callBack: Bool;
  private let m_held: array<ref<TandemSceneHeld>>;
  private let m_placed: array<ref<TandemScenePlaced>>;
  private let m_putDown: array<ref<TandemScenePutDown>>;
  // Guest: the host's fade over the watch camera's picture (SceneLook.reds).
  private let m_fade: ref<TandemSceneFade>;

  // The watch camera (tandem.ini scene_camera). Host: our tier as last
  // sampled. Guest: the camera body we asked for, whether the picture is
  // its now, whether the player left it for this scene. Both: whether the
  // per-frame tick runs.
  private let m_cameraMode: Bool;
  private let m_hostTier: Int32;
  private let m_frameOn: Bool;
  // "Leave the camera": its key pressed since the camera went live.
  private let m_cameraOffArmed: Bool;
  private let m_cameraHeld: Bool;
  private let m_cameraSince: Float;
  // The chain of frames running (each frame schedules the next), and when
  // its last frame came (real time): one dropped is started anew
  // (StartFrames), as the curtain's (Curtain.reds Run).
  private let m_frameChain: Int32;
  private let m_frameLast: Float;
  private let m_camera: EntityID;
  private let m_cameraAsked: Bool;
  // A watch camera blending back to our own eyes (Deactivate's 0.4 s): its
  // entity deleted once the blend is over, not in the middle of it (the
  // blend's source gone under it), at this real time (0: none waits).
  private let m_cameraOld: EntityID;
  private let m_cameraOldAt: Float;
  private let m_cameraLive: Bool;
  private let m_cameraOff: Bool;
  private let m_cameraLogged: Bool;
  // (test, host) cmd story scene camera on: sampled outside a cutscene too.
  private let m_testCamera: Bool;
  private let m_lastTick: Float;
  // The plays of a scene so far (the posture offers a place to watch each
  // from once); our place-to-watch hint is up.
  private let m_plays: Int32;
  // The place was taken (Watch): told to the posture at the next tick.
  private let m_watchTaken: Bool;
  private let m_watchOpen: Bool;
  // The phone's own hold began on this press of the offer's key.
  private let m_watchHeld: Bool;
  private let m_pushed: Bool;

  // test reset: whether replay is on, said again (said once at the start;
  // a scenario after the first of its settings reads it).
  public func ResayForTests() -> Void {
    if this.m_mode > 0 {
      TandemNative.Log(s"scene: replay on\(this.m_mode == 2 ? ", with the actors' bodies" : "")");
    }
  }

  public func Start(game: GameInstance, story: ref<TandemStorySystem>) -> Void {
    this.m_game = game;
    this.m_story = story;
    this.m_mode = TandemStory.SceneReplay();
    this.m_cameraMode = this.m_mode > 0 && TandemStory.SceneCameraOn();
    this.m_rigs = TandemStory.SceneRigs();
    if this.m_mode > 0 {
      TandemNative.Log(s"scene: replay on\(this.m_mode == 2 ? ", with the actors' bodies" : "")");
      // Props: item entities appearing while our scene plays (host).
      if !this.m_propsListening {
        this.m_propsListening = true;
        GameInstance.GetCallbackSystem().RegisterCallback(n"Entity/Attach", this, n"OnPropAttach").AddTarget(EntityTarget.Type(n"gameItemObject"));
      }
    }
  }

  // An item entity appeared. May run on a job thread while the world
  // streams in: queued only, looked at on HostTick.
  private cb func OnPropAttach(event: ref<EntityLifecycleEvent>) {
    let entity = event.GetEntity();
    if this.m_play == 0 || !IsDefined(entity) {
      return;
    }
    TandemStreaming.QueueStreamed(TandemStreamKind.Prop(), entity.GetEntityID(), n"None", true);
  }

  private func Npcs() -> ref<TandemNpcs> {
    let system = TandemSystem.Of(this.m_game);
    return IsDefined(system) ? system.Npcs() : null;
  }

  // An NPC that is there through the Relic only: it comes and goes with a
  // glitch (Johnny; gamePhantomEntityComponent, Codeware's import).
  public static func IsGhost(body: ref<GameObject>) -> Bool {
    return IsDefined(body.FindComponentByType(n"gamePhantomEntityComponent"));
  }

  // ---- host ----

  // A few times a second: the scene our game plays, its actors among the
  // NPCs we share, where it is staged.
  public func HostTick(now: Float, tier: Int32, isPrivate: Bool, held: Bool) -> Void {
    if this.m_mode == 0 || now - this.m_lastSample < 0.25 {
      return;
    }
    this.m_lastSample = now;
    this.m_hostTier = tier;
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    let at = player.GetWorldPosition();
    let scenes = GameInstance.GetSceneSystem(this.m_game).GetScriptInterface();
    let workspots = GameInstance.GetWorkspotSystem(this.m_game);
    let npcs = this.Npcs();
    let ours = IsDefined(scenes) && scenes.IsEntityInScene(player.GetEntityID());
    let playing = this.m_test || ours || tier >= 3;
    // Chats and one-to-one scenes are the host's own, whatever their tier.
    let kind = playing && !this.m_test && !isPrivate ? TandemStory.SceneClass(tier, now) : 0;
    let ownOnly = isPrivate || kind >= 2;
    // Its class not known yet (0): core's scene::Stage holds it off a few
    // seconds at most (kClassWaitUs), a minor conversation never staged as
    // the story's meanwhile, then catches the guests up.
    let pending = playing && !this.m_test && !isPrivate && kind == 0;
    let actors: array<Uint32>;
    let bodies: array<ref<GameObject>>;
    if playing && !ownOnly && IsDefined(npcs) {
      for known in npcs.Known() {
        let acts = !known.dead && IsDefined(scenes) && scenes.IsEntityInScene(known.id);
        if (acts || this.m_test) && ArraySize(actors) < 16 {
          let body = GameInstance.FindEntityByID(this.m_game, known.id) as GameObject;
          // Far ones too: their poses come less often (the scene's budget).
          let range = this.m_test ? 12.0 : 100.0;
          if IsDefined(body) && Vector4.Distance(body.GetWorldPosition(), at) < range {
            let flags = this.m_mode == 2 ? 4 : 0;
            if TandemScenes.IsGhost(body) {
              flags += 1;
              // Shown while a workspot holds it (the phantom system's rule).
              if !workspots.IsActorInWorkspot(body) {
                flags += 2;
              }
            }
            let where = body.GetWorldPosition();
            TandemStory.SceneActor(known.npc, where.X, where.Y, where.Z, flags);
            ArrayPush(actors, known.npc);
            ArrayPush(bodies, body);
          }
        }
      }
    }
    this.HostFaces(actors, bodies);
    if playing && !ownOnly {
      this.HostProps(actors, bodies, scenes, player);
    } else {
      TandemStreaming.TakeStreamed(TandemStreamKind.Prop());
      ArrayClear(this.m_propSeen);
    }
    let rate = IsDefined(scenes) && scenes.IsFastForwardingActive(scnFastForwardMode.Default) ? 4.0 : 1.0;
    let play = TandemStory.SceneSample(playing, ownOnly, pending, tier, rate, held, at.X, at.Y, at.Z, Deg2Rad(player.GetWorldYaw()));
    if play != this.m_play {
      if play != 0 {
        TandemNative.Log(s"scene: our scene plays for the guests (play \(play), \(ArraySize(actors)) actor(s), tier \(tier))");
      } else {
        TandemNative.Log("scene: our scene is over for the guests");
      }
      this.m_play = play;
    }
    this.StartFrames();
    // The actors' bodies: read while they act, let go after.
    if this.m_mode == 2 {
      for old in this.m_sources {
        if play == 0 || !ArrayContains(actors, old) {
          TandemStory.ActorSource(old, null);
        }
      }
      ArrayClear(this.m_sources);
      if play != 0 {
        let i = 0;
        while i < ArraySize(actors) {
          TandemStory.ActorSource(actors[i], bodies[i]);
          ArrayPush(this.m_sources, actors[i]);
          i += 1;
        }
      }
    }
  }

  // What the scene's actors hold, for the next sample. An item in an
  // actor's left hand slot (the right one travels with its animation state,
  // NpcAnims); an item entity the scene brought in, in the hands of whoever
  // of the cast or our V stands at it.
  private func HostProps(actors: array<Uint32>, bodies: array<ref<GameObject>>, scenes: ref<SceneSystemInterface>, player: ref<PlayerPuppet>) -> Void {
    let transactions = GameInstance.GetTransactionSystem(this.m_game);
    let i = 0;
    while i < ArraySize(actors) {
      let item = transactions.GetItemInSlot(bodies[i], t"AttachmentSlots.WeaponLeft");
      if IsDefined(item) {
        TandemStory.SceneProp(Cast<Uint64>(actors[i]) * 2ul + 1ul, ItemID.GetTDBID(item.GetItemID()), actors[i], 0u, true);
      }
      i += 1;
    }
    if this.m_test && TDBID.IsValid(this.m_testProp) && ArraySize(actors) > 0 {
      TandemStory.SceneProp(7ul, this.m_testProp, actors[0], 0u, false);
    }
    for event in TandemStreaming.TakeStreamed(TandemStreamKind.Prop()) {
      if event.attached && !ArrayContains(this.m_propSeen, event.entity) && ArraySize(this.m_propSeen) < 64 {
        ArrayPush(this.m_propSeen, event.entity);
      }
    }
    let kept: array<EntityID>;
    for id in this.m_propSeen {
      let item = GameInstance.FindEntityByID(this.m_game, id) as ItemObject;
      if IsDefined(item) {
        ArrayPush(kept, id);
        if IsDefined(scenes) && scenes.IsEntityInScene(id) {
          this.HostProp(item, actors, bodies, player);
        }
      }
    }
    this.m_propSeen = kept;
  }

  // One item entity of the scene: held by the nearest of its actors and our
  // V, within arm's reach (at a hand, when that body's hands can be read);
  // not what already sits in that body's hand slots. In nobody's hands: set
  // down where it is (a glass on a table, a dropped gun).
  private func HostProp(item: ref<ItemObject>, actors: array<Uint32>, bodies: array<ref<GameObject>>, player: ref<PlayerPuppet>) -> Void {
    let transactions = GameInstance.GetTransactionSystem(this.m_game);
    let at = item.GetWorldPosition();
    let holder: ref<GameObject> = null;
    let npc = 0u;
    let best = 1.5;
    let i = 0;
    while i < ArraySize(actors) {
      let distance = Vector4.Distance(bodies[i].GetWorldPosition(), at);
      if distance < best && this.AtHand(bodies[i], at) {
        best = distance;
        holder = bodies[i];
        npc = actors[i];
      }
      i += 1;
    }
    if Vector4.Distance(player.GetWorldPosition(), at) < best && this.AtHand(player, at) {
      holder = player;
      npc = 0u;
    }
    if !IsDefined(holder) {
      this.HostPlaced(item);
      return;
    }
    let right = transactions.GetItemInSlot(holder, t"AttachmentSlots.WeaponRight");
    let left = transactions.GetItemInSlot(holder, t"AttachmentSlots.WeaponLeft");
    if right == item || left == item {
      return;
    }
    let record = ItemID.GetTDBID(item.GetItemID());
    if !TDBID.IsValid(record) {
      return;
    }
    let id = item.GetEntityID();
    let key = EntityID.ToHash(id);
    let leftHand = IsDefined(right) && !IsDefined(left);
    TandemStory.SceneProp(key, record, npc, npc == 0u ? TandemStory.You() : 0u, leftHand);
    this.HostGrip(key, holder, item, leftHand);
  }

  // Where the item sits against the hand's slot that holds it (the hand
  // the prop is said to be in), for the guests' copies (SceneGrip). A body
  // whose hands cannot be read says none.
  private func HostGrip(key: Uint64, holder: ref<GameObject>, item: ref<ItemObject>, leftHand: Bool) -> Void {
    let puppet = holder as ScriptedPuppet;
    let slots = IsDefined(puppet) ? puppet.GetSlotComponent() : null;
    let hand = WorldTransform();
    if !IsDefined(slots) || !slots.GetSlotTransform(leftHand ? n"LeftHand" : n"RightHand", hand) {
      return;
    }
    let handAt = WorldPosition.ToVector4(WorldTransform.GetWorldPosition(hand));
    TandemStory.ScenePropGrip(key, handAt, WorldTransform.GetOrientation(hand), item.GetWorldPosition(), item.GetWorldOrientation());
  }

  // `at` is within a hand's reach of one of the body's hands, or its hands
  // cannot be read (then within 1.5 m of it is enough, as before).
  private func AtHand(body: ref<GameObject>, at: Vector4) -> Bool {
    let puppet = body as ScriptedPuppet;
    let slots = IsDefined(puppet) ? puppet.GetSlotComponent() : null;
    if !IsDefined(slots) {
      return true;
    }
    let read = false;
    for name in [n"RightHand", n"LeftHand"] {
      let hand = WorldTransform();
      if slots.GetSlotTransform(name, hand) {
        read = true;
        if Vector4.Distance(WorldPosition.ToVector4(WorldTransform.GetWorldPosition(hand)), at) < 0.35 {
          return true;
        }
      }
    }
    return !read;
  }

  // An item entity of the scene in nobody's hands: where it is, for the guests.
  private func HostPlaced(item: ref<ItemObject>) -> Void {
    let entity = TandemStory.PathHash(item.GetTemplatePath());
    if entity == 0ul {
      return;
    }
    let at = item.GetWorldPosition();
    let q = item.GetWorldOrientation();
    let id = item.GetEntityID();
    TandemStory.ScenePlaced(EntityID.ToHash(id), entity, item.GetCurrentAppearanceName(), at.X, at.Y, at.Z, q.i, q.j, q.k, q.r);
  }

  // A line shows on our game (Dialogue.reds, UIGameData.ShowDialogLine): its
  // voice, for the guests. `kind`: scnDialogLineType.
  public func HostLine(line: Uint64, kind: Int32, speaker: wref<GameObject>, speakerPlayer: Uint32, duration: Float) -> Void {
    if this.m_mode == 0 {
      return;
    }
    let npc = 0u;
    let npcs = this.Npcs();
    if speakerPlayer == 0u && IsDefined(speaker) && IsDefined(npcs) {
      npc = npcs.NpcOf(speaker.GetEntityID());
    }
    let flags = 0;
    if kind == 2 {
      flags = 2;
    } else if kind == 4 || kind == 8 {
      flags = 4;
    }
    // Nobody a guest could hear it from: an NPC we do not share.
    if npc == 0u && speakerPlayer == 0u && kind != 2 {
      return;
    }
    if TandemStory.SceneVoice(line, npc, speakerPlayer, duration, flags) {
      TandemNative.Log(s"scene: line voiced for the guests (npc \(npc), player \(speakerPlayer), \(duration) s)");
    }
  }

  // The faces of the actors that speak now (the plugin's stage knows the
  // lines being spoken) are read, at most three at once; let go half a
  // second after their line.
  private func HostFaces(actors: array<Uint32>, bodies: array<ref<GameObject>>) -> Void {
    if !this.m_rigs {
      return;
    }
    let speakers = TandemStory.SceneSpeakers();
    let i = ArraySize(this.m_faces) - 1;
    while i >= 0 {
      if !ArrayContains(speakers, this.m_faces[i]) || !ArrayContains(actors, this.m_faces[i]) {
        TandemStory.FaceSource(this.m_faces[i], null);
        ArrayErase(this.m_faces, i);
      }
      i -= 1;
    }
    for npc in speakers {
      let at = ArrayFindFirst(actors, npc);
      if at >= 0 && !ArrayContains(this.m_faces, npc) && ArraySize(this.m_faces) < 3 {
        ArrayPush(this.m_faces, npc);
        TandemStory.FaceSource(npc, bodies[at]);
        TandemNative.Log(s"scene: npc \(npc)'s face is read while it speaks");
      }
    }
  }

  public func HostLineHidden(line: Uint64) -> Void {
    if this.m_mode != 0 && TandemStory.SceneVoiceHide(line) {
      TandemNative.Log("scene: line cut for the guests");
    }
  }

  // The session is over: nobody's body is read any more.
  public func HostEnd() -> Void {
    for old in this.m_sources {
      TandemStory.ActorSource(old, null);
    }
    ArrayClear(this.m_sources);
    for face in this.m_faces {
      TandemStory.FaceSource(face, null);
    }
    ArrayClear(this.m_faces);
    ArrayClear(this.m_propSeen);
    this.m_play = 0;
    this.m_hostTier = 0;
    this.m_testCamera = false;
    this.m_test = false;
    this.m_testProp = TDBID.None();
  }

  // ---- guest ----

  public func OnEvent(event: TandemStoryEvent) -> Void {
    if this.m_mode == 0 {
      return;
    }
    switch event.kind {
      case 50:
        this.m_on = true;
        this.m_tier = event.state;
        this.m_flags = event.flags;
        this.m_plays += 1;
        this.m_cameraOff = false;
        TandemNative.Log(s"scene: the host's scene begins (play \(event.hash), tier \(event.state), \(event.duration) s in)");
        break;
      case 51:
        if (event.flags & 1) != 0 && (this.m_flags & 1) == 0 {
          TandemNative.Log("scene: the host skips ahead");
        }
        this.m_tier = event.state;
        this.m_flags = event.flags;
        break;
      case 52:
        TandemNative.Log(s"scene: the host's scene is over\((event.flags & 4) != 0 ? " (interrupted)" : "")");
        this.PlayOver();
        break;
      case 53:
        this.OnActor(event.npc, event.flags);
        break;
      case 54:
        this.OnActorGone(event.npc);
        break;
      case 55:
        this.OnVoice(event);
        break;
      case 56:
        this.OnVoiceStop(event.line);
        break;
      case 57:
        this.OnProp(event);
        break;
      case 58:
        this.OnPropGone(event.hash);
        break;
      case 62:
        this.OnPlaced(event.hash);
        break;
      case 63:
        this.OnPlacedGone(event.hash);
        break;
      case 64:
        this.OnGrip(event.hash);
        break;
      case 65:
        TandemNative.Log(s"scene: the host's scene is in section \(event.line) (\(event.duration) s in)");
        break;
      case 66:
        TandemNative.Log(s"scene: the host's scene fades \(event.state == 2 ? "in" : "out") over \(event.duration) s");
        break;
      default:
        break;
    }
  }

  private func FindActor(npc: Uint32) -> ref<TandemSceneActor> {
    for actor in this.m_actors {
      if actor.npc == npc {
        return actor;
      }
    }
    return null;
  }

  private func OnActor(npc: Uint32, flags: Int32) -> Void {
    let actor = this.FindActor(npc);
    if !IsDefined(actor) {
      actor = new TandemSceneActor();
      actor.npc = npc;
      ArrayPush(this.m_actors, actor);
      TandemNative.Log(s"scene: actor \(npc) joins (flags \(flags))");
    }
    actor.flags = flags;
    actor.gone = false;
    // Its proxy is bound on the next tick (it may not be there yet).
    this.m_lastTick = 0.0;
  }

  private func Release(actor: ref<TandemSceneActor>) -> Void {
    if actor.bound {
      TandemStory.ActorBind(actor.npc, null);
      actor.bound = false;
    }
    if actor.faced {
      TandemStory.FaceBind(actor.npc, null);
      actor.faced = false;
    }
    // A ghost out of the scene is not there for the host either.
    if (actor.flags & 1) != 0 && actor.shown {
      let npcs = this.Npcs();
      let proxy = IsDefined(npcs) ? npcs.ReadyProxy(actor.npc) : null;
      if IsDefined(proxy) {
        this.Ghost(actor.npc, proxy, false);
      }
      actor.shown = false;
    }
  }

  private func OnActorGone(npc: Uint32) -> Void {
    let actor = this.FindActor(npc);
    if IsDefined(actor) {
      actor.gone = true;
      this.m_lastTick = 0.0;
    }
  }

  // What the host let go of, and has not said again since: a scene that hands
  // over to the next, or starts again, ends and begins in one batch of events with
  // the same people (92 of 124 scenes in three sessions, 2027-01-01). Let go
  // at the event, each of them dropped out of its pose and took its glass anew,
  // and one on a rig of its own stood in its own animation until the host's next
  // came; a ghost went and came back.
  private func LetGo() -> Void {
    let held: array<ref<TandemSceneHeld>>;
    for prop in this.m_held {
      if prop.gone {
        this.Unplace(prop);
        TandemNative.Log(s"scene: prop \(prop.prop) gone");
      } else {
        ArrayPush(held, prop);
      }
    }
    this.m_held = held;
    let placed: array<ref<TandemScenePlaced>>;
    for thing in this.m_placed {
      if thing.gone {
        TandemEntities.Delete(thing.id);
        TandemNative.Log(s"scene: prop \(thing.prop) taken away");
      } else {
        ArrayPush(placed, thing);
      }
    }
    this.m_placed = placed;
    let actors: array<ref<TandemSceneActor>>;
    for actor in this.m_actors {
      if actor.gone {
        this.Release(actor);
        TandemNative.Log(s"scene: actor \(actor.npc) released");
      } else {
        ArrayPush(actors, actor);
      }
    }
    this.m_actors = actors;
  }

  // ---- props ----

  private func HandSlot(left: Bool) -> TweakDBID {
    return left ? t"AttachmentSlots.WeaponLeft" : t"AttachmentSlots.WeaponRight";
  }

  // The host's scene put `record` in someone's hand, or it changed hands:
  // out of the old hand now, into the new one on the next tick.
  private func OnProp(event: TandemStoryEvent) -> Void {
    let held: ref<TandemSceneHeld> = null;
    for known in this.m_held {
      if !known.gone && known.prop == event.hash {
        held = known;
      }
    }
    if !IsDefined(held) && this.HeldStill(event) {
      return;
    }
    if IsDefined(held) {
      this.Unplace(held);
    } else {
      held = new TandemSceneHeld();
      held.prop = event.hash;
      ArrayPush(this.m_held, held);
    }
    held.record = event.reward;
    held.npc = event.npc;
    held.player = event.player;
    held.left = (event.flags & 2) != 0;
    held.GripAnew();
    TandemNative.Log(s"scene: prop \(held.prop) (\(TandemNames.Of(held.record))) held by npc \(held.npc), player \(held.player)\(held.left ? ", left hand" : "")");
    this.m_lastTick = 0.0;
  }

  // The same thing in the same hand as one the host just let go of (the next
  // play's, numbered anew): it stays there, its grip read again.
  private func HeldStill(event: TandemStoryEvent) -> Bool {
    for known in this.m_held {
      if known.gone && known.record == event.reward && known.npc == event.npc && known.player == event.player && Equals(known.left, (event.flags & 2) != 0) {
        known.gone = false;
        known.prop = event.hash;
        known.GripAnew();
        this.m_lastTick = 0.0;
        return true;
      }
    }
    return false;
  }

  private func OnPropGone(prop: Uint32) -> Void {
    for held in this.m_held {
      if held.prop == prop {
        held.gone = true;
        this.m_lastTick = 0.0;
      }
    }
  }

  // Out of the hand it is in, if it is still what that hand holds.
  private func Unplace(held: ref<TandemSceneHeld>) -> Void {
    if !held.placed {
      return;
    }
    held.placed = false;
    let body = GameInstance.FindEntityByID(this.m_game, held.on) as GameObject;
    let slot = this.HandSlot(held.left);
    if IsDefined(body) && Equals(TandemWeapons.Held(body, slot), held.record) {
      let down = new TandemScenePutDown();
      down.on = held.on;
      down.item = TandemWeapons.HeldItem(body, slot);
      down.npc = held.npc != 0u;
      ArrayPush(this.m_putDown, down);
      TandemWeapons.Hold(body, slot, TDBID.None());
    }
  }

  // What scenes put down, out of its body's inventory a second after. An
  // NPC's proxy keeps the last of its record (its own gun, if the scene
  // found it in its hand).
  private func DropPutDown(now: Float) -> Void {
    if ArraySize(this.m_putDown) == 0 {
      return;
    }
    let kept: array<ref<TandemScenePutDown>>;
    for down in this.m_putDown {
      if down.since == 0.0 {
        down.since = now;
      }
      if now - down.since < 1.0 {
        ArrayPush(kept, down);
      } else {
        let body = GameInstance.FindEntityByID(this.m_game, down.on) as GameObject;
        if IsDefined(body) {
          let away: array<ItemID>;
          let last: array<ItemID>;
          ArrayPush(away, down.item);
          TandemWeapons.Discard(body, away, down.npc, last);
        }
      }
    }
    this.m_putDown = kept;
  }

  // A prop set down by the host's scene: spawned from its template there,
  // or moved (again on the tick, once the entity is in).
  private func OnPlaced(prop: Uint32) -> Void {
    let place = TandemStory.ScenePlaceOf(prop);
    if !place.on {
      return;
    }
    let known: ref<TandemScenePlaced> = null;
    for placed in this.m_placed {
      if !placed.gone && placed.prop == prop {
        known = placed;
      }
    }
    if !IsDefined(known) {
      known = this.PlacedStill(prop, place);
    }
    if IsDefined(known) && known.entity != place.entity {
      this.OnPlacedGone(prop);
      known = null;
    }
    if IsDefined(known) {
      this.MovePlaced(known, place);
      return;
    }
    if ArraySize(this.m_placed) >= 16 {
      return;
    }
    let spec = new DynamicEntitySpec();
    spec.templatePath = TandemStory.PathOf(place.entity);
    if NotEquals(place.appearance, n"None") {
      spec.appearanceName = place.appearance;
    }
    spec.position = Vector4(place.x, place.y, place.z, 1.0);
    spec.orientation = Quaternion(place.i, place.j, place.k, place.r);
    spec.alwaysSpawned = true;
    spec.persistState = false;
    spec.persistSpawn = false;
    ArrayPush(spec.tags, n"Tandem.SceneProp");
    let placed = new TandemScenePlaced();
    placed.prop = prop;
    placed.entity = place.entity;
    placed.id = TandemEntities.Create(spec);
    placed.at = spec.position;
    placed.turn = spec.orientation;
    ArrayPush(this.m_placed, placed);
    TandemNative.Log(s"scene: prop \(prop) set down (template \(place.entity))");
  }

  // Where the host says it is now, if it moved.
  private func MovePlaced(placed: ref<TandemScenePlaced>, place: TandemScenePlace) -> Void {
    let at = Vector4(place.x, place.y, place.z, 1.0);
    let turn = Quaternion(place.i, place.j, place.k, place.r);
    let body = GameInstance.FindEntityByID(this.m_game, placed.id);
    if !IsDefined(body) {
      placed.at = at;
      placed.turn = turn;
      return;
    }
    let shown = body.GetWorldPosition();
    if Vector4.Distance(shown, at) < 0.01 && Vector4.Distance(placed.at, at) < 0.01 {
      return;
    }
    placed.at = at;
    placed.turn = turn;
    let object = body as GameObject;
    if IsDefined(object) {
      GameInstance.GetTeleportationFacility(this.m_game).Teleport(object, at, Quaternion.ToEulerAngles(turn));
    } else {
      let moved = WorldTransform();
      WorldTransform.SetPosition(moved, at);
      WorldTransform.SetOrientation(moved, turn);
      body.SetWorldTransform(moved);
    }
  }

  // The same thing where one the host just let go of stands (HeldStill's way).
  private func PlacedStill(prop: Uint32, place: TandemScenePlace) -> ref<TandemScenePlaced> {
    for placed in this.m_placed {
      if placed.gone && placed.entity == place.entity && Vector4.Distance(placed.at, Vector4(place.x, place.y, place.z, 1.0)) < 0.5 {
        placed.gone = false;
        placed.prop = prop;
        return placed;
      }
    }
    return null;
  }

  private func OnPlacedGone(prop: Uint32) -> Void {
    for placed in this.m_placed {
      if placed.prop == prop {
        placed.gone = true;
        this.m_lastTick = 0.0;
      }
    }
  }

  // Each prop set down where the host last said (a spawn that came in late).
  private func MoveProps() -> Void {
    for placed in this.m_placed {
      let place = TandemStory.ScenePlaceOf(placed.prop);
      if place.on {
        this.MovePlaced(placed, place);
      }
    }
  }

  // Each prop into the hand of its holder's body here (an actor's proxy, a
  // player's puppet), once the body is there; again when it was rebuilt.
  private func PlaceProps() -> Void {
    let npcs = this.Npcs();
    for held in this.m_held {
      if held.placed && !IsDefined(GameInstance.FindEntityByID(this.m_game, held.on)) {
        held.placed = false;
      }
      if !held.placed && TDBID.IsValid(held.record) {
        let body: ref<GameObject> = null;
        if held.npc != 0u {
          body = IsDefined(npcs) ? npcs.ReadyProxy(held.npc) : null;
        } else if held.player != 0u && held.player != TandemStory.You() {
          body = this.m_story.PuppetOf(held.player);
        }
        if IsDefined(body) {
          let ok = TandemWeapons.Hold(body, this.HandSlot(held.left), held.record);
          held.placed = true;
          held.on = body.GetEntityID();
          held.GripAnew();
          TandemNative.Log(s"scene: prop \(held.prop) in the hand of npc \(held.npc), player \(held.player)\(ok ? "" : " (the slot refused it)")");
          if !ok {
            TandemDegraded.Fallback("scene prop not held", s"prop \(held.prop) (\(TandemNames.Of(held.record))) of npc \(held.npc), player \(held.player): the \(held.left ? "left" : "right") hand's slot refused it");
          }
        }
      }
    }
  }

  // The host said where a held prop sits in its hand: set again.
  private func OnGrip(prop: Uint32) -> Void {
    for held in this.m_held {
      if held.prop == prop {
        held.GripAnew();
      }
    }
  }

  // Each held prop in its hand as the host's: its grip set once the item is
  // in the hand, checked on the ticks after.
  private func GripProps() -> Void {
    for held in this.m_held {
      if held.placed && !held.gripChecked && held.gripTries > 0 {
        let body = GameInstance.FindEntityByID(this.m_game, held.on) as GameObject;
        let item = IsDefined(body) ? GameInstance.GetTransactionSystem(this.m_game).GetItemInSlot(body, this.HandSlot(held.left)) : null;
        if IsDefined(item) && Equals(ItemID.GetTDBID(item.GetItemID()), held.record) {
          this.ApplyGrip(held, body, item);
        }
      }
    }
  }

  // The item's root component: the placed one bound to none of its own.
  private func GripRoot(item: ref<Entity>) -> ref<IPlacedComponent> {
    let components = item.GetComponents();
    let names: array<CName>;
    for component in components {
      ArrayPush(names, component.GetName());
    }
    for component in components {
      let placed = component as IPlacedComponent;
      let binding = IsDefined(placed) ? placed.parentTransform : null;
      if IsDefined(placed) && (!IsDefined(binding) || !ArrayContains(names, binding.bindName)) {
        return placed;
      }
    }
    return null;
  }

  // Set (or, the ticks after, checked): the host's grip as the root
  // component's local transform. Undone since (another item of the record in
  // the hand, the item's own transform put back): set again, a few times;
  // ours in place but the item read elsewhere (a reading a frame behind):
  // read again. Not where it was wanted then: the item's own grip stays,
  // said once (scene grip). The steps: core scene::GripCheck.
  private func ApplyGrip(held: ref<TandemSceneHeld>, body: ref<GameObject>, item: ref<ItemObject>) -> Void {
    let puppet = body as ScriptedPuppet;
    let slots = IsDefined(puppet) ? puppet.GetSlotComponent() : null;
    let hand = WorldTransform();
    let root = this.GripRoot(item);
    if !IsDefined(slots) || !IsDefined(root) || !slots.GetSlotTransform(held.left ? n"LeftHand" : n"RightHand", hand) {
      this.GripWaits(held, -1.0);
      return;
    }
    let world = root.GetLocalToWorld();
    let handAt = WorldPosition.ToVector4(WorldTransform.GetWorldPosition(hand));
    let local = root.GetLocalPosition();
    let localTurn = root.GetLocalOrientation();
    let grip = TandemStory.SceneGripLocal(held.prop, handAt, WorldTransform.GetOrientation(hand), Matrix.GetTranslation(world), Matrix.ToQuat(world), local, localTurn);
    if !grip.on {
      held.gripSet = true;
      held.gripChecked = true;
      return;
    }
    if this.GripWaits(held, grip.off) {
      return;
    }
    let itemId = item.GetEntityID();
    if held.gripSet && !this.GripAgain(held, grip, itemId, local, localTurn) {
      return;
    }
    root.SetLocalTransform(Vector4(grip.x, grip.y, grip.z, 1.0), Quaternion(grip.i, grip.j, grip.k, grip.r));
    held.gripSet = true;
    held.gripChecks = 4;
    held.gripItem = itemId;
    held.gripAt = Vector4(grip.x, grip.y, grip.z, 1.0);
    held.gripTurn = Quaternion(grip.i, grip.j, grip.k, grip.r);
    TandemNative.Log(s"scene: prop \(held.prop) set to the host's grip (\(grip.off) m off before)");
  }

  // Nothing set yet, and the item not read at the hand (`off` below 0: it was
  // put there this tick, its place in the world not worked out): no place to
  // set it from. Read again on the next ticks; set all the same, as until
  // 2026-12-26, it was the item's own grip, which then counted as the host's
  // not taken, for as long as it was held (soak-guest: 13 cm off).
  public func GripWaits(held: ref<TandemSceneHeld>, off: Float) -> Bool {
    if held.gripSet || off >= 0.0 {
      return false;
    }
    held.gripTries -= 1;
    if held.gripTries <= 0 {
      TandemDegraded.Fallback("scene grip", s"prop \(held.prop) was never read at the hand it was put in: the item's own grip shows");
    }
    return true;
  }

  // A grip set, checked (core scene::GripCheck): true to set it again.
  private func GripAgain(held: ref<TandemSceneHeld>, grip: TandemSceneGrip, itemId: EntityID, local: Vector4, localTurn: Quaternion) -> Bool {
    let same = Equals(held.gripItem, itemId);
    let step = TandemStory.SceneGripCheck(grip.off, same, held.gripAt, held.gripTurn, local, localTurn, held.gripSets, held.gripChecks);
    if step == 0 {
      held.gripChecked = true;
      TandemNative.Log(s"scene: prop \(held.prop) sits in its hand as the host's");
      return false;
    }
    if step == 2 {
      held.gripChecks -= 1;
      TandemNative.LogDebug(s"scene: prop \(held.prop) read \(grip.off) m off its grip, ours in place: read again");
      return false;
    }
    if step == 3 {
      held.gripChecked = true;
      TandemNative.Log(s"scene: prop \(held.prop) did not take the host's grip (\(grip.off) m off\(same ? "" : ", another item in the hand"))");
      TandemDegraded.Fallback("scene grip", s"prop \(held.prop) did not take the host's grip (\(grip.off) m off)");
      return false;
    }
    held.gripSets -= 1;
    TandemNative.Log(s"scene: prop \(held.prop) lost the host's grip (\(same ? "its own transform put back" : "another item in the hand"), \(grip.off) m off): set again");
    return true;
  }

  // The scene is over: no offer stays up, and what it held is let go on the
  // tick, but for what the next one, begun in the same breath, says again (LetGo).
  private func PlayOver() -> Void {
    for held in this.m_held {
      held.gone = true;
    }
    for placed in this.m_placed {
      placed.gone = true;
    }
    for actor in this.m_actors {
      actor.gone = true;
    }
    this.m_lastTick = 0.0;
    // A place taken in the play's last tick is that play's, not the next's.
    this.m_watchTaken = false;
    this.ReleaseCamera();
    this.m_cameraOff = false;
    this.m_on = false;
    this.m_tier = 0;
    this.m_flags = 0;
    this.CloseWatch();
  }

  // The session is over: every proxy is its own again at once.
  public func End() -> Void {
    this.PlayOver();
    this.LetGo();
  }

  // Leaving the session (we quit, or the host is gone).
  public func Leave() -> Void {
    for voice in this.m_voices {
      this.StopVoice(voice);
    }
    ArrayClear(this.m_voices);
    this.End();
    ArrayClear(this.m_putDown);
    // (No tick of ours after the session to wait for its blend.)
    this.DeleteOldCamera(true);
    TandemStory.ActorsClear();
  }

  // A ghost's proxy comes or goes the way the host's does: the entity's own
  // effects, its body with them.
  private func Ghost(npc: Uint32, proxy: ref<GameObject>, show: Bool) -> Void {
    let effect: CName = n"None";
    let component = proxy.FindComponentByType(n"gamePhantomEntityComponent") as gamePhantomEntityComponent;
    if IsDefined(component) {
      effect = show ? component.params.teleportEndEffect : component.params.teleportStartEffect;
      if show && !IsNameValid(effect) {
        effect = component.params.spawnEffect;
      }
    }
    if IsNameValid(effect) {
      GameObjectEffectHelper.StartEffectEvent(proxy, effect);
    }
    TandemVisibility.Absent(this.m_game, proxy, !show, false, true);
    TandemNative.Log(s"scene: ghost \(npc) \(show ? "appears" : "goes") (effect \(NameToString(effect)))");
  }

  public func GuestTick(now: Float) -> Void {
    this.DeleteOldCamera();
    this.DropPutDown(now);
    if this.m_mode == 0 || now - this.m_lastTick < 0.2 {
      return;
    }
    this.m_lastTick = now;
    this.LetGo();
    if !this.m_on && ArraySize(this.m_actors) == 0 {
      return;
    }
    let npcs = this.Npcs();
    for actor in this.m_actors {
      let proxy = IsDefined(npcs) ? npcs.ReadyProxy(actor.npc) : null;
      if !IsDefined(proxy) {
        // Its body is gone (streamed out, rebuilt): bound again when back.
        if actor.bound {
          TandemStory.ActorBind(actor.npc, null);
          actor.bound = false;
        }
        if actor.faced {
          TandemStory.FaceBind(actor.npc, null);
          actor.faced = false;
        }
      } else {
        // Its face takes what the host says of it while it speaks.
        if this.m_rigs && (!actor.faced || actor.faceOn != proxy.GetEntityID()) {
          TandemStory.FaceBind(actor.npc, proxy);
          actor.faced = true;
          actor.faceOn = proxy.GetEntityID();
        }
        if this.m_mode == 2 && (actor.flags & 4) != 0 && (!actor.bound || actor.boundTo != proxy.GetEntityID()) {
          TandemStory.ActorBind(actor.npc, proxy);
          actor.bound = true;
          actor.boundTo = proxy.GetEntityID();
          TandemNative.Log(s"scene: actor \(actor.npc) follows the host's pose");
        }
        if (actor.flags & 1) != 0 {
          let want = (actor.flags & 2) == 0;
          if !actor.seen || NotEquals(want, actor.shown) {
            this.Ghost(actor.npc, proxy, want);
            actor.shown = want;
          }
        }
        actor.seen = true;
      }
    }
    this.PlaceProps();
    this.GripProps();
    this.MoveProps();
    this.StartFrames();
    this.UpdateWatch();
    this.KeepClear();
  }

  // ---- voices ----

  private func OnVoice(event: TandemStoryEvent) -> Void {
    let holocall = (event.flags & 2) != 0;
    if holocall {
      this.m_callVoice = event;
      this.m_callVoiceAt = TandemStorySystem.NowOf(this.m_game);
    }
    let player = GetPlayer(this.m_game);
    let speaker: ref<GameObject> = null;
    let ghost = false;
    if event.npc != 0u {
      let npcs = this.Npcs();
      speaker = IsDefined(npcs) ? npcs.ReadyProxy(event.npc) : null;
      let actor = this.FindActor(event.npc);
      ghost = IsDefined(actor) && (actor.flags & 1) != 0;
    } else if event.player != 0u {
      speaker = this.m_story.PuppetOf(event.player);
    } else if holocall {
      speaker = player;
    }
    if !IsDefined(speaker) || !IsDefined(player) {
      TandemNative.Log(s"scene: line not voiced (its speaker is not here: npc \(event.npc), player \(event.player))");
      return;
    }
    // A call of the host's we do not listen to (Phone.reds Listens).
    if holocall && !this.m_story.InHostCall() && (!TandemStorySystem.Watches(this.m_game) || this.m_story.LeftHostCall()) {
      TandemNative.Log("scene: line not voiced (the host's call, not ours)");
      return;
    }
    // Out of earshot: the voice would be silent anyway, and its subtitle is
    // not shown either (Dialogue.reds).
    // A spectator hears from the host's camera, wherever the moment went.
    if !holocall && !TandemStorySystem.Watches(this.m_game) && Vector4.Distance(speaker.GetWorldPosition(), player.GetWorldPosition()) > TandemDialogue.HeardMetres() + 4.0 {
      TandemNative.Log("scene: line not voiced (out of earshot)");
      return;
    }
    // Once a line: its NPC's owner may have said it already (NpcVoices.reds).
    // (The rest of one we hung up on is ours to hear.)
    let again = holocall && this.m_callBack;
    if !TandemPresence.FirstVoicing(event.line) && !again {
      TandemNative.Log("scene: line not voiced (heard already)");
      return;
    }
    let data: audioDialogLineEventData;
    data.stringId = TandemStory.LineId(event.line);
    data.context = locVoiceoverContext.Vo_Context_Quest;
    data.expression = locVoiceoverExpression.Vo_Expression_Spoken;
    if holocall {
      data.expression = locVoiceoverExpression.Vo_Expression_Phone;
    } else if ghost {
      data.expression = locVoiceoverExpression.Vo_Expression_InnerDialog;
    }
    data.isPlayer = event.player != 0u;
    data.isHolocall = holocall;
    // A guest arriving mid-line hears it from where it is now.
    data.seekTime = event.duration;
    let voice = new DialogLineEvent();
    voice.data = data;
    // A V's line in the recording of that V's voice tone, not of ours.
    let gendered = data.isPlayer && TandemStory.VoiceGender(voice, this.VoiceOf(event.player));
    // Once a minute of lines: a mute left on from any way in is let go.
    let now = EngineTime.ToFloat(GameInstance.GetSimTime(this.m_game));
    if (this.m_mixAt <= 0.0 || AbsF(now - this.m_mixAt) > 60.0) && TandemSoundMix.Release(this.m_game, "a line of the scene") {
      this.m_mixAt = now;
    }
    speaker.QueueEvent(voice);
    TandemSoundMix.Spoke(this.m_game, speaker);
    if data.isPlayer {
      // A V's mouth: the line's own clip on its puppet's face, as its scene
      // plays it (docs/architecture/fpp-poses.md, "V's face"); a bark, or a
      // line the plugin has no clip for: a plain movement as long as it lasts.
      TandemStory.LipsyncSpeak(speaker, event.line, event.player, false, TandemStory.LipsyncHasClip(event.flags), this.VoiceOf(event.player), event.duration, Cast<Float>(event.index) / 1000.0, TandemVoiceLanguage(this.m_game));
    }
    let spoken = new TandemSceneVoice();
    spoken.line = event.line;
    spoken.speaker = speaker.GetEntityID();
    spoken.holocall = holocall;
    ArrayPush(this.m_voices, spoken);
    if ArraySize(this.m_voices) > 16 {
      ArrayErase(this.m_voices, 0);
    }
    TandemNative.Log(s"scene: line voiced (npc \(event.npc), player \(event.player), from \(event.duration) s\(holocall ? ", holocall" : "")\(ghost ? ", inner voice" : "")\(gendered ? ", their V's voice" : ""))");
  }

  // The voice a V speaks with: its look's voice tone, else its body.
  private func VoiceOf(player: Uint32) -> Int32 {
    return TandemNative.RemoteVoice(player, this.BodyOf(player));
  }

  // A player's body in the session: 1 female, 2 male, 0 unknown.
  private func BodyOf(player: Uint32) -> Int32 {
    for info in TandemSync.Players() {
      if info.player == player {
        return info.body;
      }
    }
    return 0;
  }

  private func StopVoice(voice: ref<TandemSceneVoice>) -> Void {
    let speaker = GameInstance.FindEntityByID(this.m_game, voice.speaker);
    if IsDefined(speaker) {
      let stop = new gameaudioeventsStopDialogLine();
      stop.stringId = TandemStory.LineId(voice.line);
      stop.fadeOut = 0.2;
      speaker.QueueEvent(stop);
    }
    TandemStory.LipsyncStop(voice.speaker, voice.line);
  }

  // We came into the host's call, or went out of it (Phone.reds): the line it is
  // at, from where it is now; out, its voices stop.
  public func CallTurned(on: Bool) -> Void {
    if on {
      let line = this.m_callVoice;
      line.duration += TandemStorySystem.NowOf(this.m_game) - this.m_callVoiceAt;
      if line.line != 0ul && line.duration + 0.3 < Cast<Float>(line.index) / 1000.0 {
        this.m_callBack = true;
        this.OnVoice(line);
        this.m_callBack = false;
      }
      return;
    }
    let kept: array<ref<TandemSceneVoice>>;
    for voice in this.m_voices {
      if voice.holocall {
        this.StopVoice(voice);
      } else {
        ArrayPush(kept, voice);
      }
    }
    this.m_voices = kept;
  }

  private func OnVoiceStop(line: Uint64) -> Void {
    if line == this.m_callVoice.line {
      this.m_callVoice.line = 0ul;
    }
    let kept: array<ref<TandemSceneVoice>>;
    for voice in this.m_voices {
      if voice.line == line {
        this.StopVoice(voice);
        TandemNative.Log("scene: line cut");
      } else {
        ArrayPush(kept, voice);
      }
    }
    this.m_voices = kept;
  }

  // ---- our own V around the scene ----

  // The bodies around the scene, for the plugin's geometry: the actors'
  // proxies and, for a place to stand, the other players' puppets.
  private func ListBodies(withPuppets: Bool) -> Void {
    TandemStory.SceneBodies();
    let npcs = this.Npcs();
    for actor in this.m_actors {
      let proxy = IsDefined(npcs) ? npcs.ReadyProxy(actor.npc) : null;
      if IsDefined(proxy) {
        let at = proxy.GetWorldPosition();
        TandemStory.SceneBody(at.X, at.Y, at.Z);
      }
    }
    if withPuppets {
      let system = TandemSystem.Of(this.m_game);
      if IsDefined(system) {
        for other in system.PuppetPlayers() {
          let at = TandemNative.RemotePosition(other);
          if at.W > 0.5 && other != this.m_story.HostPlayer() {
            TandemStory.SceneBody(at.X, at.Y, at.Z);
          }
        }
      }
    }
  }

  // A staged scene the host cannot leave (tier 3 and up), our V nearby but
  // not at it: offered a place to watch from, once per play. Whether, and
  // whether the key is free for it: the posture's (core story::Posture,
  // asked by Spectate.reds; PostureOffer 2).
  private func UpdateWatch() -> Void {
    let player = GetPlayer(this.m_game);
    if this.m_watchTaken {
      this.m_watchTaken = false;
      TandemStory.PostureTaken(2);
    }
    let offer = IsDefined(player) && TandemStory.PostureOffer() == 2;
    if offer && !this.m_watchOpen {
      this.m_watchOpen = true;
      let host = this.m_story.NameOf(this.m_story.HostPlayer());
      this.m_story.Notice("Scene-InScene", host);
      this.m_watchHeld = false;
      // The hint bar draws the player's own binding for the offers' key
      // (TandemOfferKey: the phone key; "Leave the camera": TandemLeaveKey).
      TandemText.Hint(this.m_game, n"TandemWatch", TandemOfferKey.Name(), true, TandemText.Get("Scene-Watch"), inkInputHintHoldIndicationType.Press);
      player.RegisterInputListener(this, TandemOfferKey.Name());
      TandemNative.Log("scene: watch offer shown");
    } else if !offer && this.m_watchOpen {
      this.CloseWatch();
    }
  }

  // What the posture is told of the scene (Spectate.reds, each check): it
  // is replayed here, its tier, which play it is (a new play is offered a
  // place anew), whether we look through its camera (the key leaves it).
  public func Replaying() -> Bool {
    return this.m_on;
  }

  public func ReplayTier() -> Int32 {
    return this.m_tier;
  }

  public func Plays() -> Int32 {
    return this.m_plays;
  }

  public func CameraLive() -> Bool {
    return this.m_cameraLive;
  }

  // "Stop watching" pressed in the host's moment (Spectate.reds): our own
  // eyes for the rest of this play. In a cutscene the host's view would
  // come back at once on our scene camera (GuestFrame: in the moment, the
  // views on), "Leave the host's camera" on the same key: a second press
  // for what the first asked (read offline, 2026-12-14).
  public func KeepOwnEyes() -> Void {
    if !this.m_cameraOff {
      this.m_cameraOff = true;
      TandemNative.Log("scene: our own eyes for the rest of this play (the player stopped watching)");
    }
  }

  private func CloseWatch() -> Void {
    if this.m_watchOpen {
      this.m_watchOpen = false;
      TandemText.Hint(this.m_game, n"TandemWatch", TandemOfferKey.Name(), false, "", inkInputHintHoldIndicationType.Press);
      let player = GetPlayer(this.m_game);
      if IsDefined(player) && !this.m_cameraLive {
        player.UnregisterInputListener(this, TandemOfferKey.Name());
      }
    }
  }

  protected cb func OnAction(action: ListenerAction, consumer: ListenerActionConsumer) -> Bool {
    TandemNative.HookRan(n"Scenes.TandemScenes.OnAction");
    // Watching through the host's camera: the key leaves it.
    if this.m_cameraLive {
      let leave = TandemLeaveKey.Step(this.m_game, action, this.m_cameraOffArmed, this.m_cameraHeld, this.m_cameraSince);
      if leave == 1 {
        this.m_cameraOffArmed = true;
      } else if leave == 2 {
        this.m_cameraOffArmed = false;
        this.m_cameraOff = true;
        TandemNative.Log("scene: the player leaves the host's camera");
      } else if leave > 2 {
        this.m_cameraHeld = leave == 3;
      }
      return leave == 2;
    }
    if this.m_watchOpen {
      let step = TandemOfferKey.Step(this.m_game, action, this.m_watchHeld);
      if step == 1 {
        this.m_watchHeld = true;
      } else if step == 2 {
        this.m_watchHeld = false;
      } else if step == 3 {
        this.Watch();
      }
    }
  }

  // Our V goes to a place beside the host, clear of everyone, on ground it
  // can stand on, facing the scene.
  public func Watch() -> Void {
    let offered = this.m_watchOpen;
    this.CloseWatch();
    // (Said to the posture at the next tick: the key's callback only notes.)
    // Only an offer taken: a test's watch with none on the key would spend
    // the next play's before it shows.
    if offered {
      this.m_watchTaken = true;
    }
    let player = GetPlayer(this.m_game);
    let host = TandemNative.RemotePosition(this.m_story.HostPlayer());
    if !this.m_on || !IsDefined(player) || host.W < 0.5 {
      TandemNative.Log("scene: no place to watch from (no scene, or the host is not drawn)");
      return;
    }
    if TandemScenes.Seated(this.m_game, player) {
      TandemNative.Log("scene: no place to watch from (our V is seated: a vehicle or a workspot)");
      return;
    }
    this.ListBodies(true);
    let own = player.GetWorldPosition();
    let spot = TandemStory.WatchSpot(host.X, host.Y, host.Z, own.X, own.Y, own.Z);
    if spot.W > 100.0 {
      TandemNative.Log("scene: no clear place to watch from");
      return;
    }
    // Never into a wall or onto furniture: the nearest ground a character
    // stands on, or nothing.
    let ground = GameInstance.GetAINavigationSystem(this.m_game).FindPointInSphereForCharacter(Vector4(spot.X, spot.Y, spot.Z, 1.0), 0.75, player);
    if NotEquals(ground.status, worldNavigationRequestStatus.OK) {
      TandemNative.Log("scene: no place to watch from (no ground there)");
      return;
    }
    // Not under a screen over our world (Screens.reds).
    if !TandemScreens.FreeToMove(this.m_game, false, "the watch spot") {
      TandemNative.Log("scene: no place to watch from (a screen is over our world)");
      return;
    }
    let rotation = TandemYawAngles(Rad2Deg(spot.W));
    GameInstance.GetTeleportationFacility(this.m_game).Teleport(player, ground.point, rotation);
    TandemNative.Log(s"scene: watching from \(ground.point.X) \(ground.point.Y) \(ground.point.Z)");
  }

  // Our V sits in a vehicle or a workspot (final.reds 2.51 VehicleComponent
  // .IsMountedToVehicle, WorkspotGameSystem.IsActorInWorkspot): never moved
  // by a teleport of ours.
  public static func Seated(game: GameInstance, player: ref<PlayerPuppet>) -> Bool {
    return VehicleComponent.IsMountedToVehicle(game, player) || GameInstance.GetWorkspotSystem(game).IsActorInWorkspot(player);
  }

  // An actor walked into where our V stands: a small step out, each tick,
  // until clear (the scene's actors go where the host's scene puts them).
  private func KeepClear() -> Void {
    let player = GetPlayer(this.m_game);
    if !this.m_on || ArraySize(this.m_actors) == 0 || !IsDefined(player) {
      return;
    }
    // Seated (a car, a ride along beside an NPC driver, a workspot): the
    // seat holds our V; a teleport out of it every check fought the mount.
    if TandemScenes.Seated(this.m_game, player) {
      this.m_pushed = false;
      return;
    }
    this.ListBodies(false);
    let own = player.GetWorldPosition();
    let step = TandemStory.KeepOut(own.X, own.Y, own.Z, 0.45, 0.12);
    if step.W < 0.01 {
      this.m_pushed = false;
      return;
    }
    // Never into a wall or onto furniture (as Watch): the step lands on
    // ground a character stands on, or is not taken. Unchecked, steps of
    // 12 cm away from an actor could walk our V into the wall behind it
    // (read offline, 2026-12-16).
    let target = Vector4(own.X + step.X, own.Y + step.Y, own.Z, 1.0);
    let ground = GameInstance.GetAINavigationSystem(this.m_game).FindPointInSphereForCharacter(target, 0.3, player);
    // Not under a screen over our world (Screens.reds): a later tick.
    if NotEquals(ground.status, worldNavigationRequestStatus.OK) || !TandemScreens.FreeToMove(this.m_game, false, "a step out of an actor's way") {
      return;
    }
    let rotation = Quaternion.ToEulerAngles(player.GetWorldOrientation());
    GameInstance.GetTeleportationFacility(this.m_game).Teleport(player, ground.point, rotation);
    if !this.m_pushed {
      this.m_pushed = true;
      TandemNative.Log("scene: our V steps out of an actor's way");
    }
  }

  // ---- the watch camera ----
  // A full cutscene (tier 5) is a scene camera's picture, not V's eyes. The
  // host samples its game's active camera every frame; a guest in the
  // host's moment shows the same view on a camera of its own, and gets its
  // own eyes back when the views stop (the scene is over, the host left the
  // cutscene or is gone), when it leaves the moment, or when the player
  // asks. A private scene is never announced, so never sampled.

  private func WantsFrames() -> Bool {
    if !this.m_cameraMode {
      return false;
    }
    return (this.m_play != 0 && (this.m_hostTier == 5 || this.m_testCamera)) || (this.m_on && this.m_tier == 5) || this.m_cameraLive || this.m_cameraAsked;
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
      TandemNative.Log("scene: its frames had stopped: started again");
    }
    if !this.m_frameOn && this.WantsFrames() {
      this.m_frameOn = true;
      this.m_frameLast = now;
      this.m_frameChain += 1;
      this.ScheduleFrame();
    }
  }

  private func ScheduleFrame() -> Void {
    let frame = new TandemSceneFrame();
    frame.scenes = this;
    frame.chain = this.m_frameChain;
    // 0 s: the next frame. Real time: not slowed by time dilation.
    GameInstance.GetDelaySystem(this.m_game).DelayCallback(frame, 0.0, false);
  }

  public func Frame(chain: Int32) -> Void {
    if chain != this.m_frameChain {
      return;
    }
    this.m_frameLast = TandemClock.Real(this.m_game);
    if this.m_play != 0 && (this.m_hostTier == 5 || this.m_testCamera) {
      this.HostFrame();
    } else if this.m_on && this.m_tier == 5 {
      this.GuestFrame();
    } else {
      this.ReleaseCamera();
    }
    if this.WantsFrames() {
      this.ScheduleFrame();
    } else {
      this.m_frameOn = false;
    }
  }

  // Host: what our screen shows now, whatever owns the camera.
  private func HostFrame() -> Void {
    let cameras = GameInstance.GetCameraSystem(this.m_game);
    let transform: Transform; // assigned on every path
    if IsDefined(cameras) && cameras.GetActiveCameraWorldTransform(transform) {
      let at = Transform.GetPosition(transform);
      let q = Transform.GetOrientation(transform);
      TandemStory.SceneCameraSample(at.X, at.Y, at.Z, q.i, q.j, q.k, q.r, cameras.GetActiveCameraFOV());
    }
  }

  // Guest: the host's view on a camera of ours.
  private func GuestFrame() -> Void {
    let view = TandemStory.SceneView();
    if !view.on || this.m_cameraOff || !TandemStory.RestrictInMoment() {
      this.ReleaseCamera();
      return;
    }
    let position = Vector4(view.x, view.y, view.z, 1.0);
    let orientation = Quaternion(view.i, view.j, view.k, view.r);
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
      ArrayPush(spec.tags, n"Tandem.Camera");
      this.m_camera = TandemEntities.Create(spec);
      this.m_cameraAsked = true;
      this.m_cameraLogged = false;
      TandemNative.Log("scene: a camera for the host's cutscene asked for");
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
        TandemNative.Log("scene: the camera body has no camera component: our own eyes stay");
        TandemDegraded.Fallback("scene camera missing", "a scene's camera body has no camera component: our own eyes stay");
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
      this.m_cameraLive = true;
      lens.Activate(0.4, false);
      let player = GetPlayer(this.m_game);
      if IsDefined(player) {
        TandemText.Hint(this.m_game, n"TandemCamera", TandemOfferKey.Name(), true, TandemText.Get("Scene-LeaveCamera"), inkInputHintHoldIndicationType.Press);
        this.m_cameraOffArmed = false;
        this.m_cameraHeld = false;
        this.m_cameraSince = TandemClock.Real(this.m_game);
        // (Its key is the offer's: that one closed first.)
        this.CloseWatch();
        TandemLeaveKey.Listen(player, this, true);
      }
      TandemNative.Log(s"scene: watching through the host's camera (fov \(view.fov))");
    }
    if !IsDefined(this.m_fade) {
      this.m_fade = new TandemSceneFade();
    }
    this.m_fade.Draw(TandemStory.SceneLookNow());
  }

  // Our own eyes again; the camera body goes.
  private func ReleaseCamera() -> Void {
    this.DeleteOldCamera();
    if IsDefined(this.m_fade) {
      this.m_fade.Clear();
    }
    let blending = false;
    if this.m_cameraLive {
      this.m_cameraLive = false;
      blending = true;
      let body = GameInstance.FindEntityByID(this.m_game, this.m_camera);
      let lens = IsDefined(body) ? body.FindComponentByType(n"gameCameraComponent") as CameraComponent : null;
      if IsDefined(lens) {
        lens.Deactivate(0.4, false);
      }
      TandemText.Hint(this.m_game, n"TandemCamera", TandemOfferKey.Name(), false, "", inkInputHintHoldIndicationType.Press);
      let player = GetPlayer(this.m_game);
      if IsDefined(player) {
        TandemLeaveKey.Listen(player, this, false);
      }
      TandemNative.Log("scene: our own camera again");
    }
    if this.m_cameraAsked {
      this.m_cameraAsked = false;
      if blending {
        // One still blending from an earlier release (a camera asked and let
        // go again within its 0.5 s) goes now: its one slot is this one's,
        // and overwritten it was never deleted (read offline, 2026-12-16).
        this.DeleteOldCamera(true);
        this.m_cameraOld = this.m_camera;
        this.m_cameraOldAt = TandemClock.Real(this.m_game) + 0.5;
      } else {
        TandemEntities.Delete(this.m_camera);
      }
    }
  }

  // The camera that blended back, deleted once its blend is over (`force`:
  // now, the session ends).
  private func DeleteOldCamera(opt force: Bool) -> Void {
    if this.m_cameraOldAt <= 0.0 || (!force && TandemClock.Real(this.m_game) < this.m_cameraOldAt) {
      return;
    }
    this.m_cameraOldAt = 0.0;
    TandemEntities.Delete(this.m_cameraOld);
  }

  // ---- commands (tools/game.sh cmd story scene …) ----

  public func Command(command: String) -> Void {
    if StrBeginsWith(command, "story scene play") {
      // (test) a vanilla scene started outside its quest: SceneTest.reds.
      TandemSceneTest.Command(this.m_game, command);
    } else if Equals(command, "story scene report") {
      TandemNative.Log(TandemStory.SceneReport());
      TandemNative.Log(s"scene: section \(TandemStory.SceneSection()) (\(TandemStory.SceneSectionSeconds()) s in); \(TandemStory.SceneLookReport())");
      TandemNative.Log(s"scene: mode \(this.m_mode), on \(this.m_on), tier \(this.m_tier), flags \(this.m_flags), \(ArraySize(this.m_actors)) actor(s), \(ArraySize(this.m_voices)) voice(s), \(ArraySize(this.m_held)) prop(s), announced play \(this.m_play), camera \(this.m_cameraLive ? "followed" : "ours"), \(TandemStory.SceneViews()) view(s) heard");
    } else if Equals(command, "story scene watch") {
      this.Watch();
    } else if Equals(command, "story scene test on") || Equals(command, "story scene test off") {
      // (test, host) as if a scene played with the shared NPCs around our V.
      this.m_test = Equals(command, "story scene test on");
      this.m_lastSample = 0.0;
      TandemNative.Log(s"scene: test scene \(this.m_test ? "on" : "off")");
    } else if Equals(command, "story scene camera on") || Equals(command, "story scene camera off") {
      // (test, host) our camera's view is sent as if our scene were a cutscene.
      this.m_testCamera = Equals(command, "story scene camera on");
      this.StartFrames();
      TandemNative.Log(s"scene: test camera \(this.m_testCamera ? "on" : "off")");
    } else if StrBeginsWith(command, "story scene prop ") {
      // (test, host) story scene prop RECORD|off: as if the test scene's
      // first actor held that item in its right hand.
      let name = StrAfterFirst(command, "prop ");
      this.m_testProp = Equals(name, "off") ? TDBID.None() : TDBID.Create(name);
      this.m_lastSample = 0.0;
      TandemNative.Log(s"scene: test prop \(name)");
    } else if StrBeginsWith(command, "story scene voice ") {
      // (test) story scene voice STRINGID [female|male]: that line's
      // voice-over on the nearest shared NPC or proxy (or our V), as a guest
      // would play it; with a body, as a V's line in that body's voice.
      let player = GetPlayer(this.m_game);
      let args = StrAfterFirst(command, "voice ");
      let body = 0;
      if StrEndsWith(args, " female") {
        body = 1;
        args = StrBeforeFirst(args, " ");
      } else if StrEndsWith(args, " male") {
        body = 2;
        args = StrBeforeFirst(args, " ");
      }
      let npcs = this.Npcs();
      let speaker: ref<GameObject> = IsDefined(npcs) ? npcs.NearestProxy(player.GetWorldPosition()) : null;
      if !IsDefined(speaker) {
        speaker = player;
      }
      let data: audioDialogLineEventData;
      data.stringId = TandemStory.LineId(StringToUint64(args));
      data.context = locVoiceoverContext.Vo_Context_Quest;
      data.expression = locVoiceoverExpression.Vo_Expression_Spoken;
      data.isPlayer = body != 0;
      let voice = new DialogLineEvent();
      voice.data = data;
      let gendered = body != 0 && TandemStory.VoiceGender(voice, body);
      speaker.QueueEvent(voice);
      TandemNative.Log(s"scene: test line \(args) queued on \(EntityID.ToDebugString(speaker.GetEntityID()))\(gendered ? s", body \(body)" : "")");
    } else {
      TandemNative.Log(s"unknown command: \(command)");
    }
  }
}
