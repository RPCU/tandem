// The effects the host's story plays in the world (docs/architecture/devices.md,
// "The story's effects"): an alarm's lights, smoke, sparks, an explosion, an
// NPC's eyes lit by a call. A quest's "Play FX" node and a scene's effect
// events each send the entity an entSpawnEffectEvent by the effect's name
// (research devices.md §13.546); a guest's story is frozen and its scenes are
// the host's replayed, so it played none of them.
//
// The host's game tells each one it plays on a placed entity, or on an NPC the
// players share; every other game plays the same one on its own copy. What
// our own copy played by itself meanwhile (a device's own look, a hack) is not
// played twice.
//
// It travels as a device's state does (one arbiter, in order): the device it
// names is the entity, its class the effect's name, its status 1 played, 0 its
// loop broken, -1 killed, its value kMark with a count, so that the same one
// again is news. A release that does not know it finds no such device. What
// just happened is played; of the record (a join, a resync), and where our
// copy came into our world after, only what lasts until the story ends it: a
// loop (Lasting), kept on for as long as the host's story has it.
//
// The hooks run on whatever thread the event comes on: they only queue
// (Objects.reds' queue, `other` Mark), all of this runs on the tick.
public class TandemEffectNews {
  public let entity: EntityID;
  public let name: CName;
  public let status: Int32;
  public let at: Float;
  // A loop's: our copy that plays it (none, or gone: played when one comes).
  public let body: wref<GameObject>;
}

public class TandemStoryEffects {
  private let m_game: GameInstance;
  private let m_you: Uint32;
  // Host: each (entity, effect) told this session and when; the count.
  private let m_told: array<ref<TandemEffectNews>>;
  private let m_count: Int32;
  private let m_fullSaid: Bool;
  // Guest: what the host played, on its way to our copy; what our own copies
  // played, and what we just played on them ourselves (their echo).
  private let m_due: array<ref<TandemEffectNews>>;
  private let m_own: array<ref<TandemEffectNews>>;
  private let m_echo: array<ref<TandemEffectNews>>;
  private let m_played: Int32;
  // Guest: the host's loops that are on, and when they were last looked at.
  private let m_loops: array<ref<TandemEffectNews>>;
  private let m_loopsAt: Float;
  // Our last tick's time (Objects.reds' clock).
  private let m_now: Float;

  public static func New(game: GameInstance) -> ref<TandemStoryEffects> {
    let effects = new TandemStoryEffects();
    effects.m_game = game;
    return effects;
  }

  // In the queue's `other`: this is an effect's, no piece of scenery.
  public static func Mark() -> EntityID {
    return EntityID.FromHash(18008ul);
  }

  // In a device event's value, over the count.
  public static func ValueMark() -> Int32 {
    return 1180172288;
  }

  public static func IsOurs(value: Int32) -> Bool {
    return value >= TandemStoryEffects.ValueMark() && value < TandemStoryEffects.ValueMark() + 65536;
  }

  // An NPC the players share named as a device: high up, below the cars'
  // (CarShown.reds), where no placed entity's id is.
  private static func NpcBase() -> Uint64 {
    return 8791026468332240896ul;
  }

  // The (entity, effect) pairs a session tells at most: the host's record of
  // devices is bounded, and the devices come first.
  public static func MaxPairs() -> Int32 { return 1024; }

  // What an NPC shows by a story's word and never by its own fight.
  // script logic: a list of the game's names, in the hook that reads them
  public static func OnNpc(name: CName) -> Bool {
    switch name {
      case n"eye_glow_blue":
      case n"eye_glow_gold":
      case n"eye_glow_red":
      case n"eye_glow_purple":
      case n"cigarette_smoke_exhaust":
      case n"cigarette_smoke_exhaust_small":
        return true;
      default:
        return false;
    }
  }

  // What goes on until the story ends it: of the 416 names a quest or a scene
  // of 2.51 stops or breaks the loop of, those of the world and of an NPC's eyes
  // (a sprinkler left on, never a blast late).
  private static func Lasting() -> array<CName> {
    return [
      n"alarm", n"light_off", n"q005_red_light_on", n"q005_hacking_safe", n"q005_hacking_safe_light",
      n"smoke", n"smoke_idle", n"smoke_cars", n"smoke_window", n"q104_smoke", n"mq012_stud_smoke", n"fx_airlock_default_smoke",
      n"flare", n"flares", n"flares2", n"flare_smoke_lit", n"e_vfx_flare_smoke_red", n"fire_burning", n"fire_cs", n"q000_ember", n"ember",
      n"steam_jet", n"steam_jet_small", n"fx_steam", n"fx_coffee_steam", n"fx_boiling_jambalaya", n"nitrogene_loop", n"nitrogene_loop_2",
      n"electro_water_fx", n"electro_water_fx_big", n"arcs_realtime", n"dust", n"dust_idle", n"q301_dust", n"av_dust_loop",
      n"e_weather_sandstorm", n"sandstorm_horizon", n"hologram_beams", n"holo_on", n"landing_area", n"landing_area_active",
      n"landing_hologram", n"landing_projectors", n"projector", n"light_beam_stage_main", n"fake_spotlight",
      n"fx_light_flashing_hrbase", n"rise_turret_light", n"mircrowave_light", n"fx_tv_sq006", n"ar_game_screen_fx",
      n"table_emissive_anim", n"screen_scanning", n"shower", n"q101_shower", n"fx_power_on", n"cable_glow_on", n"cable_glow_slow",
      n"thrusters", n"rotor", n"engine_on", n"black_wall", n"blackwall_small",
      n"eye_glow_blue", n"eye_glow_gold", n"eye_glow_red", n"eye_glow_purple"
    ];
  }

  public static func Lasts(name: CName) -> Bool {
    let names = TandemStoryEffects.Lasting();
    return ArrayContains(names, name);
  }

  // Any thread: an effect event reached this object.
  public static func Queue(object: ref<GameObject>, name: CName, status: Int32) -> Void {
    if !TandemNative.IsStarted() || !IsNameValid(name) {
      return;
    }
    let id = object.GetEntityID();
    let told = IsDefined(object as ScriptedPuppet) ? !object.IsPlayer() && TandemStoryEffects.OnNpc(name) : EntityID.IsStatic(id) && !IsDefined(object as VehicleObject) && !IsDefined(object as gameLootContainerBase) && !IsDefined(object as ItemObject);
    if told {
      TandemStreaming.QueuePoint(TandemPointKind.Fracture(), id, TandemStoryEffects.Mark(), name, Vector4(0.0, 0.0, 0.0, 0.0), status);
    }
  }

  private static func Find(list: array<ref<TandemEffectNews>>, entity: EntityID, name: CName) -> Int32 {
    let i = 0;
    while i < ArraySize(list) {
      if list[i].entity == entity && Equals(list[i].name, name) {
        return i;
      }
      i += 1;
    }
    return -1;
  }

  private static func News(entity: EntityID, name: CName, status: Int32, at: Float) -> ref<TandemEffectNews> {
    let news = new TandemEffectNews();
    news.entity = entity;
    news.name = name;
    news.status = status;
    news.at = at;
    return news;
  }

  // Every tick in a session, before the queue's news; a new one (or its end)
  // remembers nothing.
  public func Session(you: Uint32) -> Void {
    if this.m_you == you {
      return;
    }
    if this.m_played + ArraySize(this.m_told) > 0 {
      TandemNative.Log(s"story effects: \(ArraySize(this.m_told)) kinds told, \(this.m_played) of the host's played here this session");
    }
    // (A joiner's record may come a tick before its session is seen here.)
    if this.m_you != 0u {
      ArrayClear(this.m_loops);
    }
    this.m_you = you;
    this.m_played = 0;
    this.m_fullSaid = false;
    ArrayClear(this.m_told);
    ArrayClear(this.m_due);
    ArrayClear(this.m_own);
    ArrayClear(this.m_echo);
  }

  // An effect our game played (Objects.reds: the queue, on the tick).
  public func Seen(entity: EntityID, name: CName, status: Int32, host: Bool, now: Float) -> Void {
    if host {
      this.Tell(entity, name, status, now);
      return;
    }
    let echo = TandemStoryEffects.Find(this.m_echo, entity, name);
    if echo >= 0 {
      ArrayErase(this.m_echo, echo);
    } else if status == 1 {
      ArrayPush(this.m_own, TandemStoryEffects.News(entity, name, status, now));
    }
  }

  // The entity as the session names it: itself, or a shared NPC's number.
  private func NameOf(entity: EntityID) -> EntityID {
    if EntityID.IsStatic(entity) && !IsDefined(GameInstance.FindEntityByID(this.m_game, entity) as ScriptedPuppet) {
      return entity;
    }
    let system = TandemSystem.Of(this.m_game);
    let npc = IsDefined(system) ? system.NpcOf(entity) : 0u;
    return npc != 0u ? EntityID.FromHash(TandemStoryEffects.NpcBase() + Cast<Uint64>(npc)) : EntityID.FromHash(0ul);
  }

  private func Here(named: EntityID) -> EntityID {
    let hash = EntityID.ToHash(named);
    if hash < TandemStoryEffects.NpcBase() || hash >= TandemStoryEffects.NpcBase() + 4294967296ul {
      return named;
    }
    let system = TandemSystem.Of(this.m_game);
    return IsDefined(system) ? system.NpcEntity(Cast<Uint32>(hash - TandemStoryEffects.NpcBase())) : EntityID.FromHash(0ul);
  }

  // script logic: when one is told (new, or not within 0.25 s of the same; an
  // end always), no more pairs than the record has room for
  private func Tell(entity: EntityID, name: CName, status: Int32, now: Float) -> Void {
    let named = this.NameOf(entity);
    if !EntityID.IsDefined(named) {
      return;
    }
    let at = TandemStoryEffects.Find(this.m_told, named, name);
    if at < 0 {
      // (An end of one never told is nobody's news.)
      if status != 1 {
        return;
      }
      if ArraySize(this.m_told) >= TandemStoryEffects.MaxPairs() {
        if !this.m_fullSaid {
          this.m_fullSaid = true;
          TandemNative.Log(s"story effects: \(TandemStoryEffects.MaxPairs()) kinds told this session: no new one from here");
        }
        return;
      }
      ArrayPush(this.m_told, TandemStoryEffects.News(named, name, status, now));
    } else {
      let last = this.m_told[at];
      if status == last.status && (status != 1 || now - last.at < 0.25) {
        return;
      }
      last.status = status;
      last.at = now;
    }
    this.m_count = (this.m_count + 1) % 65536;
    TandemNative.ReportDevice(named, name, status, 0, TandemStoryEffects.ValueMark() + this.m_count, this.m_you);
    TandemNative.LogDebug(s"story effects: \(NameToString(name)) \(TandemStoryEffects.Word(status)) on \(TandemNative.EntityHex(named)), told");
  }

  private static func Word(status: Int32) -> String {
    return status == 1 ? "played" : status == 0 ? "let go" : "stopped";
  }

  public static func Takes(game: GameInstance, event: TandemDeviceEvent, host: Bool) -> Bool {
    let objects = TandemStoryEffects.IsOurs(event.value) ? TandemObjectSync.Get(game) : null;
    if IsDefined(objects) {
      objects.Effects().OnDevice(event.entity, event.cls, event.status, !host && event.kind == 1, event.quiet);
    }
    return TandemStoryEffects.IsOurs(event.value) || event.kind == 2 && !TandemStoryEffects.IsState(event.cls);
  }

  // Our save loaded in the session: the host's game is asked of each device
  // of its record, by its name alone. An effect's name is no state's class
  // (every device's ends in PS), nor asked of the engine as one.
  public static func IsState(cls: CName) -> Bool {
    return StrEndsWith(NameToString(cls), "PS");
  }

  // Devices.reds HandleEvents: the host's word, `quiet` of its record (a join,
  // a resync: it may have happened long since).
  public func OnDevice(named: EntityID, name: CName, status: Int32, word: Bool, quiet: Bool) -> Void {
    if !word {
      return;
    }
    this.NoteLoop(named, name, status);
    if !quiet {
      ArrayPush(this.m_due, TandemStoryEffects.News(named, name, status, this.m_now + 0.25));
    }
  }

  // A loop of the host's is on, or no more.
  private func NoteLoop(named: EntityID, name: CName, status: Int32) -> Void {
    let at = TandemStoryEffects.Find(this.m_loops, named, name);
    if status != 1 {
      if at >= 0 {
        ArrayErase(this.m_loops, at);
      }
    } else if at < 0 && ArraySize(this.m_loops) < TandemStoryEffects.MaxPairs() && TandemStoryEffects.Lasts(name) {
      ArrayPush(this.m_loops, TandemStoryEffects.News(named, name, status, this.m_now));
    }
  }

  // Once a second: each of the host's loops on our copy, where it came into
  // our world after the loop began (a join, a place come to, a load).
  // script logic: whether our copy plays it, by what was played on it
  private func KeepLoops(now: Float) -> Void {
    if now - this.m_loopsAt < 1.0 && now >= this.m_loopsAt {
      return;
    }
    this.m_loopsAt = now;
    for loop in this.m_loops {
      // (One just told is played by its own news.)
      if !IsDefined(loop.body) && now - loop.at >= 1.0 {
        let here = this.Here(loop.entity);
        let copy = this.Copy(here);
        if IsDefined(copy) {
          loop.body = copy;
          if TandemStoryEffects.Find(this.m_own, here, loop.name) < 0 {
            this.Play(TandemStoryEffects.News(loop.entity, loop.name, 1, now), now);
          }
        }
      }
    }
  }

  // Every tick in a session, after the queue's news. The host's effects a
  // moment late: what our copy plays of itself for the same cause is known.
  public func Tick(now: Float) -> Void {
    this.m_now = now;
    while ArraySize(this.m_due) > 0 && (now >= this.m_due[0].at || now < this.m_due[0].at - 1.0) {
      let due = this.m_due[0];
      ArrayErase(this.m_due, 0);
      this.Play(due, now);
    }
    this.KeepLoops(now);
    this.Forget(this.m_own, now, 3.0);
    this.Forget(this.m_echo, now, 2.0);
  }

  private func Forget(out list: array<ref<TandemEffectNews>>, now: Float, seconds: Float) -> Void {
    while ArraySize(list) > 0 && (now - list[0].at > seconds || now < list[0].at) {
      ArrayErase(list, 0);
    }
  }

  private func Play(due: ref<TandemEffectNews>, now: Float) -> Void {
    let here = this.Here(due.entity);
    if !EntityID.IsDefined(here) {
      return;
    }
    if due.status == 1 && TandemStoryEffects.Find(this.m_own, here, due.name) >= 0 {
      return; // our own copy played it
    }
    if this.Put(here, due.name, due.status) {
      let loop = TandemStoryEffects.Find(this.m_loops, due.entity, due.name);
      if loop >= 0 {
        this.m_loops[loop].body = this.Copy(here);
      }
      this.m_played += 1;
      ArrayPush(this.m_echo, TandemStoryEffects.News(here, due.name, due.status, now));
      TandemNative.LogDebug(s"story effects: \(NameToString(due.name)) \(TandemStoryEffects.Word(due.status)) on \(TandemNative.EntityHex(here)), as the host's");
    }
  }

  // The object in our world now, if any.
  private func Copy(entity: EntityID) -> ref<GameObject> {
    let object = GameInstance.FindEntityByID(this.m_game, entity) as GameObject;
    return IsDefined(object) && object.IsAttached() ? object : null;
  }

  // False: no such object in our world now.
  private func Put(entity: EntityID, name: CName, status: Int32) -> Bool {
    let object = this.Copy(entity);
    if !IsDefined(object) {
      return false;
    }
    if status == 1 {
      GameObjectEffectHelper.StartEffectEvent(object, name, false);
    } else if status == 0 {
      GameObjectEffectHelper.BreakEffectLoopEvent(object, name);
    } else {
      GameObjectEffectHelper.StopEffectEvent(object, name);
    }
    return true;
  }
}

// The three events of an entity's named effects. Nothing in the game's own
// scripts hears them (its effect component does, beside us).
// job thread safe: they read the event and queue it
@addMethod(GameObject)
protected cb func OnTandemSpawnEffect(evt: ref<entSpawnEffectEvent>) -> Bool {
  TandemStoryEffects.Queue(this, evt.effectName, 1);
}

@addMethod(GameObject)
protected cb func OnTandemBreakEffect(evt: ref<entBreakEffectLoopEvent>) -> Bool {
  TandemStoryEffects.Queue(this, evt.effectName, 0);
}

@addMethod(GameObject)
protected cb func OnTandemKillEffect(evt: ref<entKillEffectEvent>) -> Bool {
  TandemStoryEffects.Queue(this, evt.effectName, -1);
}
