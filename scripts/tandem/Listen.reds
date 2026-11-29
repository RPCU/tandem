// Listen in when near (docs/architecture/scene-replay.md §14). A minor
// conversation (a vendor, a fixer's chat, a passer-by, a side character:
// the classifier's minor scenes, engine/scenes.cpp) is the game's that plays
// it, host or guest: its owner. The players near it listen in: they hear the
// NPC's and the owner's V's lines from the speakers' bodies in their own
// language, read the subtitles once, and see both bodies talking (the NPC's
// copy posed as the owner's scene plays it, the owner's V by its own pose
// stream: fpp-poses.md). Romance and intimate scenes, and the ones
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
}

public class TandemListen {
  private let m_game: GameInstance;
  private let m_story: wref<TandemStorySystem>;
  // 0 off, 1 on, 2 with the actors' bodies (TandemStory.SceneReplay).
  private let m_mode: Int32;

  // Ours: the play the players near hear (0: none), the NPCs whose bodies
  // are read, our subtitle board's listeners.
  private let m_play: Int32;
  private let m_sources: array<Uint32>;
  private let m_lastSample: Float;
  private let m_listening: Bool;
  private let m_cbShow: ref<CallbackHandle>;
  private let m_cbHide: ref<CallbackHandle>;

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
      this.m_listening = true;
    }
  }

  public func Stop() -> Void {
    if this.m_listening {
      let board = GameInstance.GetBlackboardSystem(this.m_game).Get(GetAllBlackboardDefs().UIGameData);
      board.UnregisterListenerVariant(GetAllBlackboardDefs().UIGameData.ShowDialogLine, this.m_cbShow);
      board.UnregisterListenerVariant(GetAllBlackboardDefs().UIGameData.HideDialogLine, this.m_cbHide);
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

  // Our game's choice hub is up (the owner chooses; the listeners read).
  private func HubUp() -> Bool {
    let board = GameInstance.GetBlackboardSystem(this.m_game).Get(GetAllBlackboardDefs().UIInteractions);
    let hubs = FromVariant<DialogChoiceHubs>(board.GetVariant(GetAllBlackboardDefs().UIInteractions.DialogChoiceHubs));
    return ArraySize(hubs.choiceHubs) > 0;
  }

  // A few times a second. `listened`: our V's scene is a minor one the
  // others listen in on (Story.reds, TandemStory.ListenShare).
  public func OwnerTick(now: Float, listened: Bool) -> Void {
    if this.m_mode == 0 || now - this.m_lastSample < 0.25 {
      return;
    }
    this.m_lastSample = now;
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
    let play = TandemStory.ListenSample(listened, listened && this.HubUp(), at.X, at.Y, at.Z);
    this.Said(play);
    this.Read(play, actors, bodies);
  }

  // The NPCs our game has, ours and the proxies of the others' alike:
  // whoever runs the vendor, our scene plays the body our game has.
  private func Candidates(npcs: ref<TandemNpcs>, out ids: array<EntityID>, out numbers: array<Uint32>) -> Void {
    for known in npcs.Known() {
      if !known.dead {
        ArrayPush(ids, known.id);
        ArrayPush(numbers, known.npc);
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
    this.Candidates(npcs, ids, numbers);
    let i = 0;
    while i < ArraySize(ids) && ArraySize(actors) < 16 {
      let body = GameInstance.FindEntityByID(this.m_game, ids[i]) as GameObject;
      if IsDefined(body) && scenes.IsEntityInScene(ids[i]) {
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

  // The actors' bodies (those the stage casts): read while they act, let go after.
  private func Read(play: Int32, actors: array<Uint32>, bodies: array<ref<GameObject>>) -> Void {
    if this.m_mode != 2 {
      return;
    }
    for old in this.m_sources {
      TandemStory.ActorSource(old, null);
    }
    ArrayClear(this.m_sources);
    let i = 0;
    while play != 0 && i < ArraySize(actors) {
      if TandemStory.ListenCasts(actors[i]) {
        TandemStory.ActorSource(actors[i], bodies[i]);
        ArrayPush(this.m_sources, actors[i]);
      }
      i += 1;
    }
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
    let player = GetPlayer(this.m_game);
    let npcs = this.Npcs();
    let dialogue = this.m_story.Dialogue();
    for line in lines {
      let kind: Int32 = EnumInt(line.type);
      // A line we show for another game is that game's.
      let ours = !IsDefined(dialogue) || !dialogue.IsStandIn(TandemStory.LineValue(line.id));
      if ours && (kind == 1 || kind == 4 || kind == 8 || kind == 9) {
        let speakerPlayer = 0u;
        let npc = 0u;
        if IsDefined(line.speaker) && IsDefined(player) && line.speaker.GetEntityID() == player.GetEntityID() {
          speakerPlayer = this.m_story.You();
        } else if IsDefined(line.speaker) && IsDefined(npcs) {
          npc = npcs.NpcOfEntity(line.speaker.GetEntityID());
        }
        if TandemStory.ListenLine(TandemStory.LineValue(line.id), npc, speakerPlayer, line.duration, kind, line.speakerName, line.text) {
          TandemNative.Log(s"listen: our line said for the players near (npc \(npc), player \(speakerPlayer), type \(kind))");
        }
      }
    }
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
    // Their choice is theirs: we read the lines, not the options.
    if (event.flags & 2) != 0 && !scene.hubSaid {
      scene.hubSaid = true;
      TandemDegraded.Fallback("listen hub", s"\(this.m_story.NameOf(event.player))'s conversation waits on their choice: its subtitles only");
      TandemNative.Log(s"listen: \(this.m_story.NameOf(event.player)) chooses: their options are theirs");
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

  // Five times a second: each actor's copy drawn in the owner's pose.
  public func Tick(now: Float) -> Void {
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
        if !actor.faceSaid {
          actor.faceSaid = true;
          TandemDegraded.Fallback("listen face", s"npc \(actor.npc) in \(this.m_story.NameOf(actor.owner))'s conversation: its body follows, its face its own");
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

  private func OnVoice(event: TandemStoryEvent) -> Void {
    let player = GetPlayer(this.m_game);
    let byOwner = (event.flags & 8) != 0;
    let speaker: ref<GameObject> = null;
    if event.npc != 0u {
      speaker = this.BodyOf(event.npc);
    } else if byOwner {
      speaker = this.m_story.PuppetOf(event.player);
    }
    if !IsDefined(player) {
      return;
    }
    // How far: from its speaker's body, else from its owner's V.
    let from = IsDefined(speaker) ? speaker : this.m_story.PuppetOf(event.player);
    let metres = IsDefined(from) ? Vector4.Distance(from.GetWorldPosition(), player.GetWorldPosition()) : -1.0;
    let heard = TandemStory.ListenHears(metres);
    let name = this.m_story.NameOf(event.player);
    let voiced = false;
    if (heard & 1) != 0 && IsDefined(speaker) {
      let data: audioDialogLineEventData;
      data.stringId = TandemStory.LineId(event.line);
      data.context = locVoiceoverContext.Vo_Context_Quest;
      data.expression = locVoiceoverExpression.Vo_Expression_Spoken;
      data.isPlayer = byOwner;
      // Heard from where it is now, if we came in mid-line.
      data.seekTime = event.duration;
      let voice = new DialogLineEvent();
      voice.data = data;
      // A V's line in the recording of that V's body, not of ours.
      if byOwner {
        TandemStory.VoiceGender(voice, this.BodyKind(event.player));
        TandemDegraded.Fallback("v lipsync", s"player \(event.player)'s line \(event.line): its puppet's mouth follows only if the line's own event moves it");
      }
      speaker.QueueEvent(voice);
      let spoken = new TandemListenVoice();
      spoken.owner = event.player;
      spoken.line = event.line;
      spoken.speaker = speaker.GetEntityID();
      ArrayPush(this.m_voices, spoken);
      if ArraySize(this.m_voices) > 16 {
        ArrayErase(this.m_voices, 0);
      }
      voiced = true;
    }
    let shown = false;
    if (heard & 2) != 0 {
      let length = Cast<Float>(event.index) / 1000.0;
      this.m_story.Dialogue().ShowListened(event.line, event.state, length, event.name, event.text, speaker);
      shown = true;
    }
    TandemNative.Log(s"listen: \(name)'s line \(event.line) (npc \(event.npc)\(byOwner ? ", their V" : ""), \(metres) m): \(voiced ? "voiced" : "not voiced")\(shown ? ", subtitle shown" : ", no subtitle")");
  }

  private func StopVoice(voice: ref<TandemListenVoice>) -> Void {
    let speaker = GameInstance.FindEntityByID(this.m_game, voice.speaker);
    if IsDefined(speaker) {
      let stop = new gameaudioeventsStopDialogLine();
      stop.stringId = TandemStory.LineId(voice.line);
      stop.fadeOut = 0.2;
      speaker.QueueEvent(stop);
    }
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
    this.m_play = 0;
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
    return s"listen: ours play \(this.m_play) (\(ArraySize(this.m_sources)) bodies read); listening to \(ArraySize(this.m_scenes)) conversation(s), \(ArraySize(this.m_actors)) actor(s), \(ArraySize(this.m_voices)) voice(s)";
  }
}
