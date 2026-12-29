// The people the game's quests put into the world: its communities and its
// population spawners (docs/research/engine/story.md §13.191), read through
// Codeware's WorldStateSystem, switched by our own native the way the quest
// nodes do (TandemStory.SwitchPeople: asked of the engine, done by its own
// next pass), never by Codeware's, which runs that pass beside it.
//
// One is named "c REF" (a community), "c REF ENTRY" (one entry of it) or
// "s REF" (a spawner). A phase may switch a spawner by a community's node
// (ma_cct_dtn_02's car): what the world has no community of is looked for as
// a spawner.

// How those of one stand in our world.
public class TandemPeopleLook {
  // Entries switched on (a spawner: 0 or 1); -1 not in our world's record.
  public let on: Int32;
  // The engine's ids for them. An entry that is on may keep them with every
  // body gone: they say nothing of who stands here.
  public let ids: Int32;
  public let bodies: Int32;
  public let nearest: Float;
  // One of them in our V's picture.
  public let seen: Bool;

  public func Words() -> String {
    if this.on < 0 {
      return "not in our world's record";
    }
    return s"\(this.on) on, \(this.ids) out, \(this.bodies) as bodies\(this.bodies > 0 ? s", the nearest \(this.nearest) m off, seen \(this.seen)" : "")";
  }
}

public class TandemPeople {
  private static func RefOf(people: String) -> String {
    let words = StrSplit(people, " ");
    return ArraySize(words) > 1 ? words[1] : "";
  }

  // n"None": every entry.
  private static func EntryOf(people: String) -> CName {
    let words = StrSplit(people, " ");
    return ArraySize(words) > 2 ? StringToName(words[2]) : n"None";
  }

  public static func Look(game: GameInstance, people: String) -> ref<TandemPeopleLook> {
    let look = new TandemPeopleLook();
    look.on = -1;
    look.nearest = -1.0;
    let world = GameInstance.GetWorldStateSystem();
    if !IsDefined(world) || !world.IsReady() {
      return look;
    }
    let ref = CreateNodeRef(TandemPeople.RefOf(people));
    let ids: array<EntityID>;
    let community = StrBeginsWith(people, "s ") ? null : world.GetCommunity(ref);
    if IsDefined(community) {
      look.on = TandemPeople.EntriesOn(community, TandemPeople.EntryOf(people));
      ids = TandemPeople.CommunityIds(community, TandemPeople.EntryOf(people));
    } else {
      let spawner = world.GetPopulationSpawner(ref);
      if IsDefined(spawner) {
        look.on = spawner.IsActive() ? 1 : 0;
        ids = spawner.GetActiveEntityIDs();
        TandemPeople.Add(ids, spawner.GetSpawnedEntityIDs());
        TandemPeople.Add(ids, spawner.GetRestoredEntityIDs());
      }
    }
    look.ids = ArraySize(ids);
    TandemPeople.Bodies(game, ids, look);
    return look;
  }

  private static func EntriesOn(community: ref<CommunityWrapper>, name: CName) -> Int32 {
    let on = 0;
    let entries = community.GetEntries();
    for entry in entries {
      if IsDefined(entry) && entry.IsActive() && (Equals(name, n"None") || Equals(entry.GetName(), name)) {
        on += 1;
      }
    }
    return on;
  }

  // The community's own list holds every entry's: with one entry named, that
  // entry's lists alone (its people stand in none of them once spawned: the
  // whole community's then).
  private static func CommunityIds(community: ref<CommunityWrapper>, name: CName) -> array<EntityID> {
    let ids = community.GetActiveEntityIDs();
    let entries = community.GetEntries();
    for entry in entries {
      if IsDefined(entry) && (Equals(name, n"None") || Equals(entry.GetName(), name)) {
        TandemPeople.Add(ids, entry.GetSpawnedEntityIDs());
        TandemPeople.Add(ids, entry.GetRestoredEntityIDs());
      }
    }
    return ids;
  }

  private static func Add(out ids: array<EntityID>, more: array<EntityID>) -> Void {
    for id in more {
      if !ArrayContains(ids, id) {
        ArrayPush(ids, id);
      }
    }
  }

  private static func Bodies(game: GameInstance, ids: array<EntityID>, look: ref<TandemPeopleLook>) -> Void {
    let player = GetPlayer(game);
    let cameras = GameInstance.GetCameraSystem(game);
    if !IsDefined(player) || !IsDefined(cameras) {
      return;
    }
    let from = player.GetWorldPosition();
    let forward = Vector4.Normalize(cameras.GetActiveCameraForward());
    for id in ids {
      let body = GameInstance.FindEntityByID(game, id);
      if IsDefined(body) {
        look.bodies += 1;
        let to = body.GetWorldPosition() - from;
        let distance = Vector4.Length(to);
        if look.nearest < 0.0 || distance < look.nearest {
          look.nearest = distance;
        }
        // (a wide picture: 75 degrees to each side)
        look.seen = look.seen || Vector4.Dot(Vector4.Normalize(to), forward) > 0.26;
      }
    }
  }

  // Asked of the engine. False: nothing asked (no such node in our world, or
  // the engine is not laid out as we know it: the entry "community switch").
  public static func Switch(people: String, on: Bool, opt phase: CName) -> Bool {
    let world = GameInstance.GetWorldStateSystem();
    if !IsDefined(world) || !world.IsReady() {
      return false;
    }
    let ref = CreateNodeRef(TandemPeople.RefOf(people));
    let global = ResolveNodeRef(ref, Cast<GlobalNodeRef>(GlobalNodeID.GetRoot()));
    if !GlobalNodeRef.IsDefined(global) {
      return false;
    }
    let spawner = StrBeginsWith(people, "s ") || !IsDefined(world.GetCommunity(ref));
    let id = Cast<EntityID>(global);
    return TandemStory.SwitchPeople(EntityID.ToHash(id), TandemPeople.EntryOf(people), spawner, on, phase);
  }
}

// (test) One switched on and off over and over where our V stands, each time
// its people have come or while they are coming (`story own soak N PEOPLE`;
// own-switch-soak): a crash of the switch with people out came in 2 runs of
// 5, 2 to 3 s after it, so each is watched past that.
public class TandemPeopleSoak {
  private let m_people: String;
  private let m_left: Int32;
  private let m_done: Int32;
  private let m_step: Int32; // 0 over, 1 to switch on, 2 they come, 3 held, 4 switched off, 5 rest
  private let m_at: Float;
  private let m_until: Float;
  private let m_early: Bool;
  // What it saw.
  private let m_withBodies: Int32;
  private let m_near: Int32; // the nearest under 50 m as it was switched off
  private let m_inPicture: Int32;
  private let m_gone: Int32;
  private let m_slowest: Float;
  private let m_goneIn: Float;
  private let m_wasOut: Bool;

  public func Begin(times: Int32, people: String) -> Void {
    this.m_people = people;
    this.m_left = times;
    this.m_done = 0;
    this.m_step = times > 0 ? 1 : 0;
    this.m_until = 0.0;
    this.m_withBodies = 0;
    this.m_near = 0;
    this.m_inPicture = 0;
    this.m_gone = 0;
    this.m_slowest = 0.0;
    this.m_goneIn = 0.0;
  }

  public func Running() -> Bool {
    return this.m_step > 0;
  }

  // script logic: a test's own steps, no rule of the game's.
  public func Tick(game: GameInstance, now: Float) -> Void {
    if this.m_step == 0 || now < this.m_until {
      return;
    }
    let look = TandemPeople.Look(game, this.m_people);
    switch this.m_step {
      case 1:
        if !TandemPeople.Switch(this.m_people, true) {
          this.Over("could not be switched on");
          return;
        }
        this.m_at = now;
        // Each third while they are still on their way in.
        this.m_early = this.m_done % 3 == 2;
        this.m_until = this.m_early ? now + RandRangeF(0.0, 0.8) : now;
        this.m_step = this.m_early ? 3 : 2;
        break;
      case 2:
        if look.bodies > 0 || now - this.m_at > 20.0 {
          this.m_until = now + RandRangeF(0.2, 5.0);
          this.m_step = 3;
        }
        break;
      case 3:
        this.Off(look, now);
        break;
      case 4:
        if this.m_wasOut && look.bodies == 0 && this.m_goneIn < 0.0 {
          this.m_goneIn = now - this.m_at;
        }
        if now - this.m_at >= 4.0 && look.on <= 0 && look.bodies == 0 || now - this.m_at > 25.0 {
          this.Count(look, now);
        }
        break;
      default:
        this.m_step = 1;
    }
  }

  private func Off(look: ref<TandemPeopleLook>, now: Float) -> Void {
    this.m_wasOut = look.bodies > 0;
    this.m_goneIn = -1.0;
    this.m_withBodies += this.m_wasOut ? 1 : 0;
    this.m_near += this.m_wasOut && look.nearest < 50.0 ? 1 : 0;
    this.m_inPicture += look.seen ? 1 : 0;
    TandemNative.Log(s"own: soak \(this.m_done + 1): off with \(look.Words())\(this.m_early ? ", on their way in" : "")");
    TandemPeople.Switch(this.m_people, false);
    this.m_at = now;
    this.m_step = 4;
  }

  private func Count(look: ref<TandemPeopleLook>, now: Float) -> Void {
    this.m_done += 1;
    this.m_left -= 1;
    if look.on <= 0 && look.bodies == 0 {
      this.m_gone += 1;
    }
    this.m_slowest = MaxF(this.m_slowest, this.m_goneIn);
    TandemNative.Log(s"own: soak \(this.m_done): \(look.Words()) \(now - this.m_at) s after; the bodies gone after \(this.m_goneIn) s");
    if this.m_left <= 0 {
      this.Over("done");
      return;
    }
    this.m_until = now + RandRangeF(0.0, 2.5);
    this.m_step = 5;
  }

  private func Over(why: String) -> Void {
    this.m_step = 0;
    TandemNative.Log(s"own: soak over (\(why)): \(this.m_done) switched off, \(this.m_withBodies) with bodies out, \(this.m_near) of them under 50 m, \(this.m_inPicture) in the picture, \(this.m_gone) off and gone, the slowest after \(this.m_slowest) s: \(this.m_people)");
  }
}
