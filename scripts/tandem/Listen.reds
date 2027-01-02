// Listen in when near (docs/architecture/scene-replay.md §14). A minor
// conversation (a vendor, a fixer's chat, a passer-by, a side character:
// the classifier's minor scenes, engine/scenes.cpp) is the game's that plays
// it, host or guest: its owner. The players near it listen in: they hear the
// NPC's and the owner's V's lines from the speakers' bodies in their own
// language, read the subtitles once, and see both bodies talking (the NPC's
// copy posed as the owner's scene plays it, the owner's V by its own pose
// stream: fpp-poses.md), the NPC's face as the owner's game moves it
// (scene_rigs, as the story stage's faces). Romance and intimate scenes, and the ones
// tandem.ini lists private, are never announced (Story.reds, private
// scenes). Nothing of a conversation touches a listener's story.
//
// Ours: four times a second, while our V's scene is listened in, its
// actors (the NPCs the scene system holds near our V, ours or proxies) and
// where it stands go to the plugin's listen::Stage; each line our game
// shows of it goes too (our own subtitle board). Theirs: the plugin turns
// what the host passes on into cues (core/listen.hpp, tested without the
// game), applied here: each actor's copy drawn in the owner's pose, each
// line voiced on its speaker (the game's own dialog line event: our
// language, its place) and shown once (Dialogue.reds' stand-in ids).
//
// Owned by TandemStorySystem (Story.reds): ticked by it, given the story
// events 70 to 76 (StoryNatives.reds). Off with scene_replay = off.

public class TandemListenActor {
  public let owner: Uint32;
  public let npc: Uint32;
  // 4: its body is streamed.
  public let flags: Int32;
  public let bound: Bool;
  public let boundTo: EntityID;
  public let faceSaid: Bool;
}

public class TandemListenVoice {
  public let owner: Uint32;
  public let line: Uint64;
  public let speaker: EntityID;
}

public class TandemListenScene {
  public let owner: Uint32;
  public let play: Uint32;
  // 2: its owner's choice hub holds it.
  public let flags: Int32;
  public let hubSaid: Bool;
  // Since when its hub holds it (our tick's clock; 0: not, or said).
  public let hubAt: Float;
}

public class TandemListen {
  private let m_game: GameInstance;
  private let m_story: wref<TandemStorySystem>;
  // 0 off, 1 on, 2 with the actors' bodies (TandemStory.SceneReplay).
  private let m_mode: Int32;
  // Our tick's clock as last told (Tick).
  private let m_now: Float;

  // Ours: the play the players near hear (0: none), the NPCs whose bodies
  // and faces are read, our subtitle board's listeners.
  private let m_play: Int32;
  private let m_sources: array<Uint32>;
  private let m_faces: array<Uint32>;
  private let m_lastSample: Float;
  private let m_sampledListened: Bool;
  // Our conversation's hub up at the last sample (logged when it changes).
  private let m_hubWasUp: Bool;
  private let m_listening: Bool;
  private let m_cbShow: ref<CallbackHandle>;
  private let m_cbHide: ref<CallbackHandle>;
  private let m_cbPick: ref<CallbackHandle>;
  // Ours: the options of our active hub as last read (a pick names one).
  private let m_hubTexts: array<String>;

  // Theirs: the conversations we listen in on, their actors and voices.
  private let m_scenes: array<ref<TandemListenScene>>;
  private let m_actors: array<ref<TandemListenActor>>;
  private let m_voices: array<ref<TandemListenVoice>>;
  private let m_lastTick: Float;

  public func Start(game: GameInstance, story: ref<TandemStorySystem>) -> Void {
    this.m_game = game;
    this.m_story = story;
    this.m_mode = TandemStory.SceneReplay();
    if this.m_mode > 0 && !this.m_listening {
      let board = GameInstance.GetBlackboardSystem(game).Get(GetAllBlackboardDefs().UIGameData);
      this.m_cbShow = board.RegisterListenerVariant(GetAllBlackboardDefs().UIGameData.ShowDialogLine, this, n"OnShow");
      this.m_cbHide = board.RegisterListenerVariant(GetAllBlackboardDefs().UIGameData.HideDialogLine, this, n"OnHide");
      let interactions = GameInstance.GetBlackboardSystem(game).Get(GetAllBlackboardDefs().UIInteractions);
      this.m_cbPick = interactions.RegisterListenerVariant(GetAllBlackboardDefs().UIInteractions.LastAttemptedChoice, this, n"OnPicked");
      this.m_listening = true;
    }
  }

  public func Stop() -> Void {
    if this.m_listening {
      let board = GameInstance.GetBlackboardSystem(this.m_game).Get(GetAllBlackboardDefs().UIGameData);
      board.UnregisterListenerVariant(GetAllBlackboardDefs().UIGameData.ShowDialogLine, this.m_cbShow);
      board.UnregisterListenerVariant(GetAllBlackboardDefs().UIGameData.HideDialogLine, this.m_cbHide);
      let interactions = GameInstance.GetBlackboardSystem(this.m_game).Get(GetAllBlackboardDefs().UIInteractions);
      interactions.UnregisterListenerVariant(GetAllBlackboardDefs().UIInteractions.LastAttemptedChoice, this.m_cbPick);
      this.m_listening = false;
    }
    this.Leave();
  }

  private func Npcs() -> ref<TandemNpcs> {
    let system = TandemSystem.Of(this.m_game);
    return IsDefined(system) ? system.Npcs() : null;
  }

  // Our conversation is heard by the players near now.
  public func Owns() -> Bool {
    return this.m_play != 0;
  }

  // ---- ours ----

  // Our game's choice hub is up (the owner chooses; the listeners read),
  // its active hub's options kept for a pick to name (OnPicked).
  private func HubUp() -> Bool {
    let board = GameInstance.GetBlackboardSystem(this.m_game).Get(GetAllBlackboardDefs().UIInteractions);
    let hubs = FromVariant<DialogChoiceHubs>(board.GetVariant(GetAllBlackboardDefs().UIInteractions.DialogChoiceHubs));
    let active = board.GetInt(GetAllBlackboardDefs().UIInteractions.ActiveChoiceHubID);
    for hub in hubs.choiceHubs {
      if hub.id == active {
        ArrayClear(this.m_hubTexts);
        for choice in hub.choices {
          ArrayPush(this.m_hubTexts, choice.localizedName);
        }
      }
    }
    return ArraySize(hubs.choiceHubs) > 0;
  }

  // Our V picked an option of a dialogue hub while our conversation is
  // heard: for the players near, its text as our V's line when it is a
  // silent one (the plugin waits for our V's line: a spoken pick is that
  // line). Only reads and calls natives.
  protected cb func OnPicked(value: Variant) -> Bool {
    let choice = FromVariant<InteractionAttemptedChoice>(value);
    if !TandemStory.ListenOwns() || !choice.isSuccess || NotEquals(choice.visualizerType, EVisualizerType.Dialog) {
      return false;
    }
    let text = choice.choiceIdx >= 0 && choice.choiceIdx < ArraySize(this.m_hubTexts) ? this.m_hubTexts[choice.choiceIdx] : choice.choice.caption;
    let board = GameInstance.GetBlackboardSystem(this.m_game).Get(GetAllBlackboardDefs().UIInteractions);
    let hub = board.GetInt(GetAllBlackboardDefs().UIInteractions.ActiveChoiceHubID);
    TandemStory.ListenPick(hub, choice.choiceIdx, text, this.m_story.NameOf(this.m_story.You()));
  }

  // A few times a second, and at once when our V's scene becomes or stops
  // being listened in (`listened`: a minor one the others listen in on,
  // Story.reds, TandemStory.ListenShare): the stage is on before its first
  // line.
  public func OwnerTick(now: Float, listened: Bool) -> Void {
    if this.m_mode == 0 || !TandemStory.ListenSampleDue(now, this.m_lastSample, listened, this.m_sampledListened) {
      return;
    }
    this.m_lastSample = now;
    this.m_sampledListened = listened;
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    let at = player.GetWorldPosition();
    let actors: array<Uint32>;
    let bodies: array<ref<GameObject>>;
    if listened {
      this.Gather(actors, bodies);
    }
    let hubUp = listened && this.HubUp();
    if NotEquals(hubUp, this.m_hubWasUp) {
      this.m_hubWasUp = hubUp;
      TandemNative.Log(s"listen: our conversation's hub \(hubUp ? "up" : "gone") (\(ArraySize(this.m_hubTexts)) option(s) last read)");
    }
    let play = TandemStory.ListenSample(listened, hubUp, at.X, at.Y, at.Z);
    this.Said(play);
    this.Read(play, actors, bodies);
  }

  // The NPCs our game has, ours and the proxies of the others' alike:
  // whoever runs the vendor, our scene plays the body our game has.
  private func Candidates(npcs: ref<TandemNpcs>, scenes: ref<SceneSystemInterface>, out ids: array<EntityID>, out numbers: array<Uint32>) -> Void {
    for known in npcs.Known() {
      if !known.dead {
        ArrayPush(ids, known.id);
        ArrayPush(numbers, known.npc);
      }
    }
    // Our own copy of an NPC another game runs, held back behind its proxy
    // or lent to our V (Npcs.reds LendNear): our scene casts it (its
    // performer is our world's own), under the NPC the proxy stands for. A
    // guest talking to a vendor the host runs. Before the proxies: the body
    // our scene moves is the one read for that NPC (Gather keeps the first).
    for id in npcs.HiddenIds() {
      let npc = scenes.IsEntityInScene(id) ? npcs.NpcOfTwin(id) : 0u;
      if npc != 0u {
        ArrayPush(ids, id);
        ArrayPush(numbers, npc);
      }
    }
    for proxy in npcs.Proxies() {
      if !proxy.dead && proxy.ready {
        ArrayPush(ids, proxy.id);
        ArrayPush(numbers, proxy.npc);
      }
    }
  }

  // Those the scene system holds, for the plugin's stage (which keeps those
  // near our V: listen::kActorMetres).
  private func Gather(out actors: array<Uint32>, out bodies: array<ref<GameObject>>) -> Void {
    let npcs = this.Npcs();
    let scenes = GameInstance.GetSceneSystem(this.m_game).GetScriptInterface();
    if !IsDefined(npcs) || !IsDefined(scenes) {
      return;
    }
    let ids: array<EntityID>;
    let numbers: array<Uint32>;
    this.Candidates(npcs, scenes, ids, numbers);
    let i = 0;
    while i < ArraySize(ids) && ArraySize(actors) < 16 {
      let body = GameInstance.FindEntityByID(this.m_game, ids[i]) as GameObject;
      if IsDefined(body) && scenes.IsEntityInScene(ids[i]) && !ArrayContains(actors, numbers[i]) {
        let where = body.GetWorldPosition();
        TandemStory.ListenActor(numbers[i], where.X, where.Y, where.Z, this.m_mode == 2 ? 4 : 0);
        ArrayPush(actors, numbers[i]);
        ArrayPush(bodies, body);
      }
      i += 1;
    }
  }

  private func Said(play: Int32) -> Void {
    if play == this.m_play {
      return;
    }
    if play != 0 {
      TandemNative.Log(s"listen: our conversation is heard by the players near (play \(play))");
    } else {
      TandemNative.Log("listen: our conversation is over for the players near");
    }
    this.m_play = play;
  }

  // The actors' bodies (those the stage casts): read while they act, let go
  // after. Set again each sample, as Scenes.reds does (the same body: no
  // change); one still cast is never let go between samples (each let go
  // and read again was a pose stream line and a gap in its body's stream).
  private func Read(play: Int32, actors: array<Uint32>, bodies: array<ref<GameObject>>) -> Void {
    if this.m_mode != 2 {
      return;
    }
    let cast: array<Uint32>;
    let castBodies: array<ref<GameObject>>;
    let i = 0;
    while play != 0 && i < ArraySize(actors) {
      if TandemStory.ListenCasts(actors[i]) {
        TandemStory.ActorSource(actors[i], bodies[i]);
        ArrayPush(cast, actors[i]);
        ArrayPush(castBodies, bodies[i]);
      }
      i += 1;
    }
    this.LetGo(cast);
    this.ReadFaces(cast, castBodies);
  }

  // The bodies read before that are no longer cast.
  private func LetGo(cast: array<Uint32>) -> Void {
    for old in this.m_sources {
      if !ArrayContains(cast, old) {
        TandemStory.ActorSource(old, null);
      }
    }
    this.m_sources = cast;
  }

  // The faces of the first three actors cast (scene_rigs, as the story
  // stage reads its speakers'), the same way; those read before let go.
  private func ReadFaces(cast: array<Uint32>, bodies: array<ref<GameObject>>) -> Void {
    let faces: array<Uint32>;
    let i = 0;
    while TandemStory.SceneRigs() && i < ArraySize(cast) && i < 3 {
      TandemStory.FaceSource(cast[i], bodies[i]);
      ArrayPush(faces, cast[i]);
      i += 1;
    }
    for old in this.m_faces {
      if !ArrayContains(faces, old) {
        TandemStory.FaceSource(old, null);
      }
    }
    this.m_faces = faces;
  }

  // A line shows on our game: while our conversation is heard, for the
  // players near (the plugin's stage keeps only its speakers': our V or an
  // actor of it). Radio, TV, scene comments, holocalls and invisible lines
  // are not the conversation's. Only reads and calls natives.
  protected cb func OnShow(value: Variant) -> Bool {
    if !TandemStory.ListenOwns() {
      return false;
    }
    let lines = FromVariant<array<scnDialogLineData>>(value);
    let dialogue = this.m_story.Dialogue();
    for line in lines {
      let kind: Int32 = EnumInt(line.type);
      // A line we show for another game is that game's.
      let ours = !IsDefined(dialogue) || !dialogue.IsStandIn(TandemStory.LineValue(line.id));
      if ours && (kind == 1 || kind == 4 || kind == 8 || kind == 9) {
        let speakerPlayer = 0u;
        let npc = 0u;
        this.WhoSays(line, npc, speakerPlayer);
        if TandemStory.ListenLine(TandemStory.LineValue(line.id), npc, speakerPlayer, line.duration, kind, line.speakerName, line.text) {
          TandemNative.Log(s"listen: our line said for the players near (npc \(npc), player \(speakerPlayer), type \(kind))");
        }
      }
    }
  }

  // Who says a line our game shows: our V (`speakerPlayer`), an NPC we
  // share (`npc`, or our hidden copy of one another game runs:
  // Candidates), or neither (both 0). Only reads.
  private func WhoSays(line: scnDialogLineData, out npc: Uint32, out speakerPlayer: Uint32) -> Void {
    let player = GetPlayer(this.m_game);
    let npcs = this.Npcs();
    if IsDefined(line.speaker) && IsDefined(player) && line.speaker.GetEntityID() == player.GetEntityID() {
      speakerPlayer = this.m_story.You();
    } else if IsDefined(line.speaker) && IsDefined(npcs) {
      npc = npcs.NpcOfEntity(line.speaker.GetEntityID());
      if npc == 0u {
        npc = npcs.NpcOfTwin(line.speaker.GetEntityID());
      }
    }
  }

  // A line our game shows is our conversation's (listen::Stage::Takes: our
  // V's, an actor's, or an NPC's we do not share held by a scene near our
  // V): Dialogue.reds does not also send it as the story's. Another NPC's
  // (a bark during the conversation) keeps its sharing. Only reads and
  // calls natives.
  public func Takes(line: scnDialogLineData) -> Bool {
    let npc = 0u;
    let speakerPlayer = 0u;
    this.WhoSays(line, npc, speakerPlayer);
    let inScene = false;
    let metres = -1.0;
    let player = GetPlayer(this.m_game);
    let speaker = line.speaker;
    if npc == 0u && speakerPlayer == 0u && IsDefined(speaker) && IsDefined(player) {
      let scenes = GameInstance.GetSceneSystem(this.m_game).GetScriptInterface();
      inScene = IsDefined(scenes) && scenes.IsEntityInScene(speaker.GetEntityID());
      metres = Vector4.Distance(speaker.GetWorldPosition(), player.GetWorldPosition());
    }
    return TandemStory.ListenTakes(npc, speakerPlayer, inScene, metres);
  }

  protected cb func OnHide(value: Variant) -> Bool {
    if !TandemStory.ListenOwns() {
      return false;
    }
    let ids = FromVariant<array<CRUID>>(value);
    for id in ids {
      if TandemStory.ListenHide(TandemStory.LineValue(id)) {
        TandemNative.Log("listen: our line cut for the players near");
      }
    }
  }

  // ---- theirs ----

  public func OnEvent(event: TandemStoryEvent) -> Void {
    if this.m_mode == 0 {
      return;
    }
    switch event.kind {
      case 70:
        this.OnScene(event, true);
        break;
      case 71:
        this.OnScene(event, false);
        break;
      case 72:
        this.OnEnd(event.player);
        break;
      case 73:
        this.OnActor(event.player, event.npc, event.flags);
        break;
      case 74:
        this.OnActorGone(event.player, event.npc);
        break;
      case 75:
        this.OnVoice(event);
        break;
      case 76:
        this.OnVoiceStop(event.player, event.line);
        break;
      default:
        break;
    }
  }

  private func SceneOf(owner: Uint32) -> ref<TandemListenScene> {
    for scene in this.m_scenes {
      if scene.owner == owner {
        return scene;
      }
    }
    return null;
  }

  private func OnScene(event: TandemStoryEvent, begins: Bool) -> Void {
    let scene = this.SceneOf(event.player);
    if !IsDefined(scene) {
      scene = new TandemListenScene();
      scene.owner = event.player;
      ArrayPush(this.m_scenes, scene);
    }
    scene.play = event.hash;
    scene.flags = event.flags;
    if begins {
      TandemNative.Log(s"listen: \(this.m_story.NameOf(event.player))'s conversation \(event.line) begins (play \(event.hash), \(event.duration) s in): we listen in");
    }
    // Their choice is theirs: its options reach us only as the host's hub
    // on a guest near the host (Dialogue.reds); else we read the lines and
    // their pick (HubTick).
    if (event.flags & 2) != 0 && !scene.hubSaid && scene.hubAt <= 0.0 {
      scene.hubAt = MaxF(this.m_now, 0.001);
    }
  }

  // A scene held by its owner's hub: the host's hub shown here within
  // kHubShownWait s (a guest near the host: Dialogue.reds), else its options
  // are not ours to see: said once a play (`listen hub`).
  private func HubTick(now: Float) -> Void {
    for scene in this.m_scenes {
      if !scene.hubSaid && scene.hubAt > 0.0 {
        let dialogue = this.m_story.Dialogue();
        if IsDefined(dialogue) && dialogue.HostHubShown() {
          scene.hubSaid = true;
          scene.hubAt = 0.0;
          TandemNative.Log(s"listen: \(this.m_story.NameOf(scene.owner)) chooses: their options are shown here (the host's hub)");
        } else if now - scene.hubAt >= 2.0 {
          scene.hubSaid = true;
          scene.hubAt = 0.0;
          TandemDegraded.Fallback("listen hub", s"\(this.m_story.NameOf(scene.owner))'s conversation waits on their choice: its lines and their pick only");
          TandemNative.Log(s"listen: \(this.m_story.NameOf(scene.owner)) chooses: their options are theirs");
        }
      }
    }
  }

  private func OnEnd(owner: Uint32) -> Void {
    let kept: array<ref<TandemListenActor>>;
    for actor in this.m_actors {
      if actor.owner == owner {
        this.Release(actor);
      } else {
        ArrayPush(kept, actor);
      }
    }
    this.m_actors = kept;
    let voices: array<ref<TandemListenVoice>>;
    for voice in this.m_voices {
      if voice.owner == owner {
        this.StopVoice(voice);
      } else {
        ArrayPush(voices, voice);
      }
    }
    this.m_voices = voices;
    let scenes: array<ref<TandemListenScene>>;
    for scene in this.m_scenes {
      if scene.owner != owner {
        ArrayPush(scenes, scene);
      }
    }
    this.m_scenes = scenes;
    TandemNative.Log(s"listen: \(this.m_story.NameOf(owner))'s conversation is over here");
  }

  // That NPC acts in a conversation we listen in on (its owner's V talks
  // with it): our own copy of it is not lent to our V (Npcs.reds LendNear).
  public func Acts(npc: Uint32) -> Bool {
    for actor in this.m_actors {
      if actor.npc == npc {
        return true;
      }
    }
    return false;
  }

  private func FindActor(owner: Uint32, npc: Uint32) -> ref<TandemListenActor> {
    for actor in this.m_actors {
      if actor.owner == owner && actor.npc == npc {
        return actor;
      }
    }
    return null;
  }

  private func OnActor(owner: Uint32, npc: Uint32, flags: Int32) -> Void {
    let actor = this.FindActor(owner, npc);
    if !IsDefined(actor) {
      actor = new TandemListenActor();
      actor.owner = owner;
      actor.npc = npc;
      ArrayPush(this.m_actors, actor);
      TandemNative.Log(s"listen: npc \(npc) acts in \(this.m_story.NameOf(owner))'s conversation (flags \(flags))");
    }
    actor.flags = flags;
    this.m_lastTick = 0.0;
  }

  private func Release(actor: ref<TandemListenActor>) -> Void {
    if actor.bound {
      TandemStory.ActorBind(actor.npc, null);
      TandemStory.FaceBind(actor.npc, null);
      actor.bound = false;
    }
  }

  private func OnActorGone(owner: Uint32, npc: Uint32) -> Void {
    let kept: array<ref<TandemListenActor>>;
    for actor in this.m_actors {
      if actor.owner == owner && actor.npc == npc {
        this.Release(actor);
        TandemNative.Log(s"listen: npc \(npc) released");
      } else {
        ArrayPush(kept, actor);
      }
    }
    this.m_actors = kept;
  }

  // Our copy of an NPC: its proxy, or our own when our game runs it.
  private func BodyOf(npc: Uint32) -> ref<GameObject> {
    let npcs = this.Npcs();
    if !IsDefined(npcs) {
      return null;
    }
    let id = npcs.EntityOfNpc(npc);
    return EntityID.IsDefined(id) ? GameInstance.FindEntityByID(this.m_game, id) as GameObject : null;
  }

  // Five times a second: each actor's copy drawn in the owner's pose, its
  // face as the owner's game moves it (scene_rigs; off: its own, said).
  public func Tick(now: Float) -> Void {
    this.m_now = now;
    this.HubTick(now);
    if this.m_mode == 0 || ArraySize(this.m_actors) == 0 || now - this.m_lastTick < 0.2 {
      return;
    }
    this.m_lastTick = now;
    for actor in this.m_actors {
      let body = this.BodyOf(actor.npc);
      if !IsDefined(body) {
        // Not here (streamed out, not shown yet): bound again when it is.
        this.Release(actor);
      } else if this.m_mode == 2 && (actor.flags & 4) != 0 && (!actor.bound || actor.boundTo != body.GetEntityID()) {
        TandemStory.ActorBind(actor.npc, body);
        actor.bound = true;
        actor.boundTo = body.GetEntityID();
        TandemNative.Log(s"listen: npc \(actor.npc) follows \(this.m_story.NameOf(actor.owner))'s conversation");
        if TandemStory.SceneRigs() {
          TandemStory.FaceBind(actor.npc, body);
        } else if !actor.faceSaid {
          actor.faceSaid = true;
          TandemDegraded.Fallback("listen face", s"npc \(actor.npc) in \(this.m_story.NameOf(actor.owner))'s conversation: its body follows, its face its own (scene_rigs = off)");
        }
      }
    }
  }

  // ---- voices ----

  // A player's body in the session: 1 female, 2 male, 0 unknown.
  private func BodyKind(player: Uint32) -> Int32 {
    for info in TandemSync.Players() {
      if info.player == player {
        return info.body;
      }
    }
    return 0;
  }

  // The voice a player's V speaks with: its voice tone (a body of one kind
  // may speak with the other's voice), else its body; 0 not known.
  private func VoiceKind(player: Uint32) -> Int32 {
    return TandemNative.RemoteVoice(player, this.BodyKind(player));
  }

  // Who says a line here: our copy of its NPC, or its owner's puppet.
  private func SpeakerOf(event: TandemStoryEvent) -> ref<GameObject> {
    if event.npc != 0u {
      return this.BodyOf(event.npc);
    }
    return (event.flags & 8) != 0 ? this.m_story.PuppetOf(event.player) : null;
  }

  // As core's ListenHears (1 its voice, 2 its subtitle), within a room's length
  // alone, as the host's story lines (Dialogue.reds HeardMetres).
  private static func Hears(metres: Float) -> Int32 {
    return metres <= TandemDialogue.HeardMetres() + 4.0 ? TandemStory.ListenHears(metres <= TandemDialogue.HeardMetres() ? metres : 30.0) : 0;
  }

  // An act it picked, "[Smile.]": seen, not read.
  private static func Act(picked: Bool, text: String) -> Bool {
    return picked && TandemDialogue.IsAct(text);
  }

  private func OnVoice(event: TandemStoryEvent) -> Void {
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    // Its silent pick: read as its V's line, never voiced.
    let picked = (event.flags & 16) != 0;
    let speaker = this.SpeakerOf(event);
    // How far: from its speaker's body, else from its owner's V.
    let from = IsDefined(speaker) ? speaker : this.m_story.PuppetOf(event.player);
    let metres = IsDefined(from) ? Vector4.Distance(from.GetWorldPosition(), player.GetWorldPosition()) : -1.0;
    let heard = TandemListen.Hears(metres);
    // Once a line (its NPC's owner may say it too: NpcVoices.reds).
    let voiced = (heard & 1) != 0 && IsDefined(speaker) && !picked && TandemPresence.FirstVoicing(event.line);
    if voiced {
      this.Voice(event, speaker);
    }
    let shown = (heard & 2) != 0 && !TandemListen.Act(picked, event.text);
    if shown {
      // A pick under its picker's name, as the game names a V's line.
      let shownName = picked ? this.m_story.NameOf(event.player) : event.name;
      this.m_story.Dialogue().ShowListened(event.line, event.state, Cast<Float>(event.index) / 1000.0, shownName, event.text, speaker);
    }
    this.Tell(event, metres, voiced, shown);
  }

  // What became of a line here, for the log.
  private func Tell(event: TandemStoryEvent, metres: Float, voiced: Bool, shown: Bool) -> Void {
    let picked = (event.flags & 16) != 0;
    let said = picked ? s" picked \"\(event.text)\" (\(metres) m)" : s"'s line \(event.line) (npc \(event.npc)\((event.flags & 8) != 0 ? ", their V" : ""), \(metres) m): \(voiced ? "voiced" : "not voiced")";
    TandemNative.Log(s"listen: \(this.m_story.NameOf(event.player))\(said)\(shown ? ", subtitle shown" : ", no subtitle")");
  }

  // The line's voice-over queued on its speaker: our language, its place.
  private func Voice(event: TandemStoryEvent, speaker: ref<GameObject>) -> Void {
    let byOwner = (event.flags & 8) != 0;
    let data: audioDialogLineEventData;
    data.stringId = TandemStory.LineId(event.line);
    data.context = locVoiceoverContext.Vo_Context_Quest;
    data.expression = locVoiceoverExpression.Vo_Expression_Spoken;
    data.isPlayer = byOwner;
    // Heard from where it is now, if we came in mid-line.
    data.seekTime = event.duration;
    let voice = new DialogLineEvent();
    voice.data = data;
    // A V's line in the recording of that V's voice tone, not of ours.
    if byOwner {
      TandemStory.VoiceGender(voice, this.VoiceKind(event.player));
    }
    speaker.QueueEvent(voice);
    TandemSoundMix.Spoke(this.m_game, speaker);
    // Its mouth: the line's own clip (else plainly moved: the plugin's).
    if byOwner {
      TandemStory.LipsyncSpeak(speaker, event.line, event.player, true, true, this.VoiceKind(event.player), event.duration, Cast<Float>(event.index) / 1000.0, TandemVoiceLanguage(this.m_game));
    }
    let spoken = new TandemListenVoice();
    spoken.owner = event.player;
    spoken.line = event.line;
    spoken.speaker = speaker.GetEntityID();
    ArrayPush(this.m_voices, spoken);
    if ArraySize(this.m_voices) > 16 {
      ArrayErase(this.m_voices, 0);
    }
  }

  private func StopVoice(voice: ref<TandemListenVoice>) -> Void {
    let speaker = GameInstance.FindEntityByID(this.m_game, voice.speaker);
    if IsDefined(speaker) {
      let stop = new gameaudioeventsStopDialogLine();
      stop.stringId = TandemStory.LineId(voice.line);
      stop.fadeOut = 0.2;
      speaker.QueueEvent(stop);
    }
    TandemStory.LipsyncStop(voice.speaker, voice.line);
    this.m_story.Dialogue().HideListened(voice.line);
  }

  private func OnVoiceStop(owner: Uint32, line: Uint64) -> Void {
    let kept: array<ref<TandemListenVoice>>;
    for voice in this.m_voices {
      if voice.owner == owner && voice.line == line {
        this.StopVoice(voice);
        TandemNative.Log("listen: line cut");
      } else {
        ArrayPush(kept, voice);
      }
    }
    this.m_voices = kept;
    this.m_story.Dialogue().HideListened(line);
  }

  // The session is over (or we left it): nothing of anyone's conversation
  // stays here, nobody's body is read for ours.
  public func Leave() -> Void {
    for voice in this.m_voices {
      this.StopVoice(voice);
    }
    ArrayClear(this.m_voices);
    for actor in this.m_actors {
      this.Release(actor);
    }
    ArrayClear(this.m_actors);
    ArrayClear(this.m_scenes);
    for old in this.m_sources {
      TandemStory.ActorSource(old, null);
    }
    ArrayClear(this.m_sources);
    for old in this.m_faces {
      TandemStory.FaceSource(old, null);
    }
    ArrayClear(this.m_faces);
    this.m_play = 0;
  }

  // (test) test query choices: the game's choice board as it is now
  // (UIInteractions.DialogChoiceHubs; TestQuery.reds): its options, its
  // hubs, how many options stand there a second time, and each hub's id
  // and count, * on the active one. A hub of ours is on the choice widget
  // alone (Dialogue.reds HoldsHub: the game takes a hub it did not make off
  // the board a frame later, pair-listen-host 2026-12-25): counted where the
  // widget draws it, "held" beside it.
  public static func Choices(game: GameInstance) -> Void {
    let defs = GetAllBlackboardDefs().UIInteractions;
    let board = GameInstance.GetBlackboardSystem(game).Get(defs);
    let hubs = FromVariant<DialogChoiceHubs>(board.GetVariant(defs.DialogChoiceHubs));
    let active = board.GetInt(defs.ActiveChoiceHubID);
    let options = 0;
    let repeated = 0;
    let seen: array<String>;
    let value = "";
    let shown = hubs.choiceHubs;
    let story = TandemStorySystem.Get(game);
    let dialogue = IsDefined(story) ? story.Dialogue() : null;
    let ours: ListChoiceHubData;
    let offBoard = IsDefined(dialogue) && dialogue.DrawnHub(ours) && !TandemListen.OnBoard(shown, ours.id);
    if offBoard {
      ArrayPush(shown, ours);
    }
    for hub in shown {
      let count = ArraySize(hub.choices);
      options += count;
      for choice in hub.choices {
        if ArrayContains(seen, choice.localizedName) {
          repeated += 1;
        } else {
          ArrayPush(seen, choice.localizedName);
        }
      }
      value += s"\(StrLen(value) > 0 ? " | " : "")\(hub.id) \(count)\(hub.id == active ? "*" : "")\(offBoard && hub.id == ours.id ? " held" : "")";
    }
    let total = ArraySize(shown);
    TandemNative.Log(s"test query: choices = \(options) option(s) in \(total) hub(s), \(repeated) repeated\(StrLen(value) > 0 ? s": \(value)" : "")");
  }

  private static func OnBoard(hubs: array<ListChoiceHubData>, id: Int32) -> Bool {
    for hub in hubs {
      if hub.id == id {
        return true;
      }
    }
    return false;
  }

  // (test) test query subtitles: the game's subtitle board as it is now
  // (TestQuery.reds).
  public static func Subtitles(game: GameInstance) -> Void {
    let board = GameInstance.GetBlackboardSystem(game).Get(GetAllBlackboardDefs().UIGameData);
    let lines = FromVariant<array<scnDialogLineData>>(board.GetVariant(GetAllBlackboardDefs().UIGameData.ShowDialogLine));
    let story = TandemStorySystem.Get(game);
    let dialogue = IsDefined(story) ? story.Dialogue() : null;
    let value = "";
    for line in lines {
      let id = TandemStory.LineValue(line.id);
      let standIn = IsDefined(dialogue) && dialogue.IsStandIn(id);
      value += s"\(StrLen(value) > 0 ? " | " : "")\(id) \(standIn ? "stand-in" : "own") \(EnumInt(line.type)) \(line.speakerName): \(line.text)";
    }
    TandemNative.Log(s"test query: subtitles = \(StrLen(value) > 0 ? value : "none")");
  }

  // (test) story listen report: what we hear and say.
  public func Report() -> String {
    return s"listen: ours play \(this.m_play) (\(ArraySize(this.m_sources)) bodies, \(ArraySize(this.m_faces)) faces read); listening to \(ArraySize(this.m_scenes)) conversation(s), \(ArraySize(this.m_actors)) actor(s), \(ArraySize(this.m_voices)) voice(s)";
  }
}

// The voice-over language (/language VoiceOver: en-us, fr-fr…), "" when it
// is not read: a V's line's lipsync set follows it (TandemStory.LipsyncSpeak).
public func TandemVoiceLanguage(game: GameInstance) -> String {
  let settings = GameInstance.GetSettingsSystem(game);
  if !IsDefined(settings) {
    return "";
  }
  let setting = settings.GetVar(n"/language", n"VoiceOver") as ConfigVarListName;
  return IsDefined(setting) ? NameToString(setting.GetValue()) : "";
}
