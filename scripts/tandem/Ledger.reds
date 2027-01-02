// The death ledger on the game's side (docs/architecture/regions.md §14):
// the placed NPCs that died in the session stay dead in every game, also
// where its player was not there. The session keeps them (TandemRegions:
// DiedBy, TakeDeaths, Bodies); Npcs.reds says which of our NPCs are placed
// and keeps our own copy of a dead one out of our world (Bury). Here: the
// rule for our own copy, and the bodies.
//
// A body: where a placed NPC another player killed lately fell, a copy of
// it is spawned and laid down, with no death played: what our V would find
// had it been there. It is ours (one of our spawned entities): looted as
// any corpse of our game, deleted when our V walks away, never saved.

public class TandemLedgerBody {
  // The placed NPC it stands for, and our copy.
  public let entity: EntityID;
  public let id: EntityID;
  public let knockedOut: Bool;
  // Since when its entity exists (0: not yet), and whether it lies there.
  public let seenAt: Float;
  public let laid: Bool;
  // When it was laid down, and whether it lies as its owner's body did
  // (proto::DeathPose), or will not (tried 10 s once the pose was told).
  public let laidAt: Float;
  public let fellAt: Float;
  public let posedAt: Float;
  public let posed: Bool;
  // Laid with nothing on it (TandemDeath.empty), or looted since, and how many things it
  // held once its loot was rolled (-1: not counted yet).
  public let empty: Bool;
  public let held: Int32;
}

// A placed NPC's id, the same in every game (undefined: not placed, the
// random crowd): its entity's own static id, or, for a community's NPC,
// one made of what its entity stub says of it, its community's entity (the
// spawner, a static id) and its entry's name, as the game itself tells "that
// NPC" (NPCPuppet.CheckStubData, final.reds:125987). On 2.50 a community's
// NPC has a dynamic entity id of its own (Viktor: 895e01; 126 NPCs at
// kabuki-market and vik-clinic, none static, 2026-11-21). The NPCs of one
// entry share an id.
public abstract class TandemPlaced {
  public static func IdOf(npc: ref<ScriptedPuppet>) -> EntityID {
    let none = EntityID.FromHash(0ul);
    if !IsDefined(npc) || npc.IsCrowd() {
      return none;
    }
    let id = npc.GetEntityID();
    if EntityID.IsStatic(id) {
      return id;
    }
    let stub = TandemPlaced.StubOf(npc);
    if !IsDefined(stub) {
      return none;
    }
    let spawner = stub.GetSpawnerID();
    let entry = stub.GetOwnerCommunityEntryName();
    if !EntityID.IsDefined(spawner) || !EntityID.IsStatic(spawner) || !IsNameValid(entry) {
      return none;
    }
    let hash = EntityID.ToHash(spawner) * 31ul + TDBID.ToNumber(TDBID.Create(NameToString(entry)));
    // Spread, then a multiple of regions::kEntryMembers: the entry's members
    // are the ids up to the next one, and two entries of one community (whose
    // names' numbers may lie close) never share any.
    hash = hash * 11400714819323198485ul;
    hash -= hash % 16384ul;
    // Never in the range of the ids the game hands out as it spawns.
    if hash < 4294967296ul {
      hash += 330712481792ul; // (a multiple of it too)
    }
    return EntityID.FromHash(hash);
  }

  private static func StubOf(npc: ref<ScriptedPuppet>) -> ref<gameEntityStubComponentPS> {
    let id = CreatePersistentID(npc.GetEntityID(), gameEntityStubComponentPS.GetPSComponentName());
    return GameInstance.GetPersistencySystem(npc.GetGame()).GetConstAccessToPSObject(id, n"gameEntityStubComponentPS") as gameEntityStubComponentPS;
  }

  // (test) What IdOf went by, for the logs.
  public static func Why(npc: ref<ScriptedPuppet>) -> String {
    if !IsDefined(npc) {
      return "no npc";
    }
    // The crowd's: by its record, or by its crowd member component (what
    // its stub says is logged all the same: a stall's seller is the crowd's).
    let crowd = "";
    if npc.IsCrowd() {
      let record = npc.GetRecord();
      crowd = IsDefined(record) && record.IsCrowd() ? "the crowd's (its record), " : "the crowd's (in the crowd), ";
    }
    if EntityID.IsStatic(npc.GetEntityID()) {
      return s"\(crowd)its own static id";
    }
    let stub = TandemPlaced.StubOf(npc);
    if !IsDefined(stub) {
      return s"\(crowd)no entity stub";
    }
    let spawner = stub.GetSpawnerID();
    return s"\(crowd)community \(TandemNative.EntityHex(spawner)) (static \(EntityID.IsStatic(spawner))) entry \(NameToString(stub.GetOwnerCommunityEntryName()))";
  }
}

public class TandemLedger {
  private let m_game: GameInstance;
  private let m_on: Bool;
  private let m_withBodies: Bool;
  private let m_last: Float;
  private let m_bodies: array<ref<TandemLedgerBody>>;
  // The placed NPCs we saw die as proxies: their corpse is here already.
  private let m_witnessed: array<EntityID>;
  // ...and when (the ledger's clock): one whose death the session no longer
  // holds (the host's save load forgot it) is let go, so a later death of
  // that NPC out of our sight lays its body.
  private let m_witnessedAt: array<Float>;
  // The placed NPCs we keep out, which of ours stands for each, and the
  // body of it we hid (one that streams in again is another, hidden again).
  private let m_keptIds: array<EntityID>;
  private let m_keptOwn: array<EntityID>;
  private let m_keptBody: array<wref<ScriptedPuppet>>;
  // The bodies of our own world that fell here (their entity ids, by entry):
  // which of an entry's people is the dead one, when the game posts them
  // anew (NoteFell); since when each is not there while its entry is looked
  // at (0: it is), and when that was last. Each by the member id its death is
  // in the session's ledger under, when it fell, and whether it was there
  // (ForgetFallen).
  private let m_fellIds: array<EntityID>;
  private let m_fellOwn: array<EntityID>;
  private let m_fellAwayAt: array<Float>;
  private let m_fellAskedAt: array<Float>;
  private let m_fellAs: array<EntityID>;
  private let m_fellAt: array<Float>;
  private let m_fellTold: array<Bool>;
  private let m_laid: Int32;
  // (test) The people `ledger group` counted last, and the one it killed.
  private let m_group: EntityID;
  private let m_groupKilled: EntityID;

  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
    // This game's own settings (tandem.ini), read once.
    this.m_on = NotEquals(TandemNative.Setting("death_ledger"), "off");
    this.m_withBodies = this.m_on && NotEquals(TandemNative.Setting("death_bodies"), "off");
  }

  public func On() -> Bool {
    return this.m_on;
  }

  // Our own copy of a placed NPC is to be kept out of our world: the session
  // says that entity's NPC died. Not a quest NPC of our own world unless the
  // host's game killed it (the story is the host's; a gig of ours may still
  // need the one a partner killed in its own world).
  // script logic: each test reads the engine at that step (the NPC's placed
  // id, its own entity, the body object it is now) against what we hid.
  public func Buries(npc: ref<ScriptedPuppet>, npcs: ref<TandemNpcs>) -> Bool {
    if !this.m_on {
      return false;
    }
    let id = TandemPlaced.IdOf(npc);
    if !EntityID.IsDefined(id) {
      return false;
    }
    let by = TandemRegions.EntryDiedBy(id);
    if by == 0u {
      return false;
    }
    // One death, one of ours: a community's entry may post several NPCs
    // under one name (each in the ledger by a member id of its own), and
    // as many of ours are kept out as died, the others of it live on.
    // The same body, hidden already, is not buried again (each share round
    // buried it anew: ledger-guest 2026-12-01, one NPC kept out 40 times).
    let i = 0;
    while i < ArraySize(this.m_keptIds) {
      if this.m_keptIds[i] == id && this.m_keptOwn[i] == npc.GetEntityID() && this.m_keptBody[i] == npc {
        return false;
      }
      i += 1;
    }
    // Those who lie here are bodies of deaths of it too: without them, one
    // of three of a gang killed at its corner had a living one beside it
    // kept out for it, gone before our V's eyes once the fight was over (the
    // block, sim.md, 2026-12-24). Nor one held back already, for its twin
    // (one we kept out that streamed in again is a new body, out again: its
    // id is in the list of the held back until the next check).
    // Nor one somebody stands in for: that one is this person, dead or alive.
    if npcs.StoodIn(npc as NPCPuppet) {
      return false;
    }
    if !this.Owes(npc, id, npcs) || npcs.HoldsBack(npc.GetEntityID()) && !ArrayContains(this.m_keptOwn, npc.GetEntityID()) {
      return false;
    }
    return by == 1u || !TandemLedger.QuestNpc(npc);
  }

  // One we kept out counts for a death while it is in our world and nobody
  // stands in for it (then it is that one's copy).
  private func StillOut(npcs: ref<TandemNpcs>, own: EntityID) -> Bool {
    let body = GameInstance.FindEntityByID(this.m_game, own) as NPCPuppet;
    return IsDefined(body) && !npcs.StoodIn(body);
  }

  // One of ours kept out for a death of the session that stands
  // (Npcs.reds ReleaseHeld).
  public func KeepsOut(npc: ref<ScriptedPuppet>, npcs: ref<TandemNpcs>) -> Bool {
    let i = ArrayFindFirst(this.m_keptOwn, npc.GetEntityID());
    if i >= 0 && this.m_keptBody[i] == npc && TandemRegions.EntryDeaths(this.m_keptIds[i]) > 0 {
      return true;
    }
    // Its stand-in died here and its body is gone: this one is that person,
    // kept out from now on. Shown, it stood there alive until it was buried,
    // or for good in a fight.
    let id = TandemPlaced.IdOf(npc);
    let by = this.m_on ? TandemRegions.EntryDiedBy(id) : 0u;
    if by == 0u || npcs.StoodIn(npc as NPCPuppet) || !this.Owes(npc, id, npcs) || by != 1u && TandemLedger.QuestNpc(npc) {
      return false;
    }
    this.NoteBuried(id, npc, by);
    return true;
  }

  // More of this entry died than we keep out, this one aside, and lie here.
  private func Owes(npc: ref<ScriptedPuppet>, id: EntityID, npcs: ref<TandemNpcs>) -> Bool {
    let kept = 0;
    let i = 0;
    while i < ArraySize(this.m_keptIds) {
      if this.m_keptIds[i] == id && this.m_keptOwn[i] != npc.GetEntityID() && this.StillOut(npcs, this.m_keptOwn[i]) {
        kept += 1;
      }
      i += 1;
    }
    let owed = TandemRegions.EntryDeaths(id) - kept - npcs.LyingOf(id);
    return owed > 0 && (ArrayContains(this.m_fellOwn, npc.GetEntityID()) || owed > this.FellElsewhere(id, npcs));
  }

  // One of our own world's placed people fell here, dead or knocked out. The
  // game posts a community's people anew under the ids they had (37 of 40 at
  // ledger-group's spot, 2026-12-25), each its own: that one is kept out for
  // the death, not whoever of its entry is looked at first. `member`: the id
  // of its entry it was shared under.
  public func NoteFell(npc: ref<ScriptedPuppet>, member: EntityID) -> Void {
    let id = TandemPlaced.IdOf(npc);
    let own = npc.GetEntityID();
    if !EntityID.IsDefined(id) {
      return;
    }
    // (Knocked out, then dead: or up again since its death was forgotten, and
    // fallen anew.)
    let known = ArrayFindFirst(this.m_fellOwn, own);
    if known >= 0 {
      this.DropFallen(known);
    }
    if ArraySize(this.m_fellIds) >= 256 {
      this.DropFallen(0);
    }
    ArrayPush(this.m_fellIds, id);
    ArrayPush(this.m_fellOwn, own);
    ArrayPush(this.m_fellAwayAt, 0.0);
    ArrayPush(this.m_fellAskedAt, 0.0);
    ArrayPush(this.m_fellAs, member);
    ArrayPush(this.m_fellAt, this.m_last);
    ArrayPush(this.m_fellTold, false);
  }

  private func DropFallen(i: Int32) -> Void {
    ArrayErase(this.m_fellIds, i);
    ArrayErase(this.m_fellOwn, i);
    ArrayErase(this.m_fellAwayAt, i);
    ArrayErase(this.m_fellAskedAt, i);
    ArrayErase(this.m_fellAs, i);
    ArrayErase(this.m_fellAt, i);
    ArrayErase(this.m_fellTold, i);
  }

  // Its death was the session's and is no more (the host loaded a save, or it
  // was the oldest of too many), or never came to be in 10 s: that one lives,
  // a later death in its group is another's.
  private func ForgetFallen(now: Float) -> Void {
    let i = ArraySize(this.m_fellOwn) - 1;
    while i >= 0 {
      if TandemRegions.DiedBy(this.m_fellAs[i]) != 0u {
        this.m_fellTold[i] = true;
      } else if this.m_fellTold[i] || now - this.m_fellAt[i] > 10.0 {
        this.DropFallen(i);
      }
      i -= 1;
    }
  }

  // How many deaths of this entry are of people known by their ids who are
  // neither lying here nor kept out yet: theirs, not another's. One not here
  // 3 s after it was first asked for is waited for no more (posted under
  // another id: then any of them, as for a death we did not see).
  private func FellElsewhere(id: EntityID, npcs: ref<TandemNpcs>) -> Int32 {
    let count = 0;
    let i = 0;
    while i < ArraySize(this.m_fellIds) {
      if this.m_fellIds[i] == id && this.OwesItself(i, npcs) {
        count += 1;
      }
      i += 1;
    }
    return count;
  }

  private func OwesItself(i: Int32, npcs: ref<TandemNpcs>) -> Bool {
    let body = GameInstance.FindEntityByID(this.m_game, this.m_fellOwn[i]) as NPCPuppet;
    let asked = this.m_fellAskedAt[i];
    this.m_fellAskedAt[i] = this.m_last;
    if !IsDefined(body) || TandemPlaced.IdOf(body) != this.m_fellIds[i] {
      // (Its place left and entered again: waited for anew.)
      if this.m_fellAwayAt[i] <= 0.0 || this.m_last - asked > 3.0 {
        this.m_fellAwayAt[i] = this.m_last;
      }
      return this.m_last - this.m_fellAwayAt[i] < 3.0;
    }
    this.m_fellAwayAt[i] = 0.0;
    let kept = ArrayFindFirst(this.m_keptOwn, this.m_fellOwn[i]);
    let out = kept >= 0 && this.m_keptBody[kept] == body;
    return !out && !body.IsDead() && !ScriptedPuppet.IsUnconscious(body) && !npcs.StoodIn(body);
  }

  // A quest's or the story's NPC (npcs::StoryNpc): the runtime mark
  // (IsQuest: a quest's SetAsQuestImportantEvent, which can come after the
  // NPC first streams in, when it would be buried already), its record's
  // quest affiliation (a gig's, a side job's, the story's) or its record's
  // spawn priority Quest, both there from the start. The story's own
  // characters carry the priority alone (Jackie, Judy, Panam, Takemura:
  // no affiliation in 2.51's TweakDB).
  public static func QuestNpc(npc: ref<ScriptedPuppet>) -> Bool {
    let affiliation = -1;
    let priority = -1;
    let record = TweakDBInterface.GetCharacterRecord(npc.GetRecordID());
    if IsDefined(record) {
      let quest = record.Quest();
      if IsDefined(quest) {
        affiliation = EnumInt(quest.Type());
      }
      let spawn = record.Priority();
      if IsDefined(spawn) {
        priority = EnumInt(spawn.Type());
      }
    }
    return TandemNpcRules.StoryNpc(npc.IsQuest(), affiliation, priority);
  }

  // One slot per body of ours kept out: the NPCs of a community entry go by
  // one id, as many kept as died.
  public func NoteBuried(id: EntityID, body: ref<ScriptedPuppet>, by: Uint32) -> Void {
    let own = body.GetEntityID();
    let i = 0;
    while i < ArraySize(this.m_keptIds) && !(this.m_keptIds[i] == id && this.m_keptOwn[i] == own) {
      i += 1;
    }
    if i < ArraySize(this.m_keptIds) {
      this.m_keptOwn[i] = own;
      this.m_keptBody[i] = body;
    } else {
      if ArraySize(this.m_keptIds) >= 256 {
        ArrayErase(this.m_keptIds, 0);
        ArrayErase(this.m_keptOwn, 0);
        ArrayErase(this.m_keptBody, 0);
      }
      ArrayPush(this.m_keptIds, id);
      ArrayPush(this.m_keptOwn, own);
      ArrayPush(this.m_keptBody, body);
    }
    TandemNative.Log(s"ledger: placed npc \(EntityID.ToDebugString(id)) died in player \(by)'s game: our copy is kept out of our world (\(EntityID.ToDebugStringDecimal(own)), \(TandemRegions.EntryDeaths(id)) death(s))");
  }

  // We saw this placed NPC die here (its proxy is the corpse): no other body.
  public func Witness(entity: EntityID) -> Void {
    this.TakeBody(entity);
    if EntityID.IsDefined(entity) && !ArrayContains(this.m_witnessed, entity) {
      if ArraySize(this.m_witnessed) >= 256 {
        ArrayErase(this.m_witnessed, 0);
        ArrayErase(this.m_witnessedAt, 0);
      }
      ArrayPush(this.m_witnessed, entity);
      ArrayPush(this.m_witnessedAt, this.m_last);
    }
  }

  // A body of ours that stands for a placed NPC whose own proxy lies here now
  // (told again after our own save's load, when the ledger may have laid its
  // body first): only the proxy stays.
  private func TakeBody(entity: EntityID) -> Void {
    let i = ArraySize(this.m_bodies) - 1;
    while i >= 0 {
      if this.m_bodies[i].entity == entity && EntityID.IsDefined(entity) {
        TandemNative.Log(s"ledger: the body of placed npc \(EntityID.ToDebugString(entity)) goes: its proxy lies here");
        TandemEntities.Delete(this.m_bodies[i].id);
        ArrayErase(this.m_bodies, i);
      }
      i -= 1;
    }
  }

  // Our body `id` stands for `entity` from now on.
  public func Stands(entity: EntityID, id: EntityID, knockedOut: Bool, empty: Bool) -> Void {
    let body = new TandemLedgerBody();
    body.empty = empty;
    body.held = -1;
    body.entity = entity;
    body.knockedOut = knockedOut;
    body.id = id;
    ArrayPush(this.m_bodies, body);
  }

  // (test) How many of our bodies lie here for `entity`.
  public func BodiesFor(entity: EntityID) -> Int32 {
    let count = 0;
    for body in this.m_bodies {
      count += body.entity == entity ? 1 : 0;
    }
    return count;
  }

  // One of our bodies (never an NPC of ours to share).
  public static func IsBody(id: EntityID) -> Bool {
    return EntityID.IsDynamic(id) && GameInstance.GetDynamicEntitySystem().IsTagged(id, n"Tandem.Body");
  }

  public func Tick(now: Float, you: Uint32, npcs: ref<TandemNpcs>) -> Void {
    if now - this.m_last < 1.0 {
      // A body just spawned is laid down as soon as it exists.
      this.Lay(now);
      return;
    }
    this.m_last = now;
    this.Pose(now);
    this.WatchLoot(now);
    this.ForgetWitnessed(now);
    this.ForgetFallen(now);
    for death in TandemRegions.TakeDeaths() {
      TandemNative.Log(s"ledger: placed npc \(EntityID.ToDebugString(death.entity)) \(TandemNames.Of(death.record)) \(death.knockedOut ? "knocked out" : "died") in player \(death.by)'s game at (\(death.x), \(death.y), \(death.z))\(death.by == you ? " (ours)" : "")");
    }
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) || !this.m_withBodies || TandemElsewhere.AwayFromBody(this.m_game) {
      this.Clear();
      return;
    }
    let shown: array<EntityID>;
    for body in this.m_bodies {
      ArrayPush(shown, body.entity);
    }
    let here = player.GetWorldPosition();
    let wanted = TandemLedger.NotAlive(TandemRegions.Bodies(here.X, here.Y, here.Z, shown), npcs);
    // The ones no longer wanted go (our V walked away, the death is old).
    let kept: array<ref<TandemLedgerBody>>;
    for body in this.m_bodies {
      let still = false;
      for death in wanted {
        if death.entity == body.entity {
          still = true;
          this.Upgrade(body, death.knockedOut);
        }
      }
      if still {
        ArrayPush(kept, body);
      } else {
        TandemEntities.Delete(body.id);
      }
    }
    this.m_bodies = kept;
    for death in wanted {
      if !ArrayContains(shown, death.entity) && !ArrayContains(this.m_witnessed, death.entity) && TDBID.IsValid(death.record) {
        this.Spawn(death);
      }
    }
    this.Lay(now);
  }

  // A death seen here that the session holds no more, 10 s on (its word may
  // come after its proxy's fall): forgotten by the host's save load.
  private func ForgetWitnessed(now: Float) -> Void {
    let i = ArraySize(this.m_witnessed) - 1;
    while i >= 0 {
      if now - this.m_witnessedAt[i] > 10.0 && TandemRegions.DiedBy(this.m_witnessed[i]) == 0u {
        ArrayErase(this.m_witnessed, i);
        ArrayErase(this.m_witnessedAt, i);
      }
      i -= 1;
    }
  }

  // The deaths whose NPC no proxy here shows alive, nor one we run (a quest
  // NPC a partner killed in its own world, which Buries spares; one not
  // buried yet, in a fight): a body laid beside it was the same person
  // twice, looted twice (its owner's world runs it while the death is on its
  // way, or before its game buries it).
  private static func NotAlive(deaths: array<TandemDeath>, npcs: ref<TandemNpcs>) -> array<TandemDeath> {
    let out: array<TandemDeath>;
    for death in deaths {
      let shown = IsDefined(npcs) && (npcs.ShowsAlive(death.entity) || npcs.RunsAlive(death.entity));
      if !shown {
        ArrayPush(out, death);
      }
    }
    return out;
  }

  // The placed NPC a body we laid stands for (none: no body of ours).
  public func LaidFor(id: EntityID) -> EntityID {
    for body in this.m_bodies {
      if body.id == id {
        return body.entity;
      }
    }
    return EntityID.FromHash(0ul);
  }

  private func Spawn(death: TandemDeath) -> Void {
    let half = death.yaw * 0.5;
    let spec = new DynamicEntitySpec();
    spec.recordID = death.record;
    if IsNameValid(death.appearance) {
      spec.appearanceName = death.appearance;
    }
    spec.position = Vector4(death.x, death.y, death.z, 1.0);
    spec.orientation = Quaternion(0.0, 0.0, SinF(half), CosF(half));
    spec.alwaysSpawned = true;
    spec.persistState = false;
    spec.persistSpawn = false;
    spec.spawnInView = true;
    spec.active = true;
    ArrayPush(spec.tags, n"Tandem.Body");
    this.Stands(death.entity, TandemEntities.Create(spec), death.knockedOut, death.empty);
    TandemNative.Log(s"ledger: a body for placed npc \(EntityID.ToDebugString(death.entity)) (\(death.knockedOut ? "knocked out" : "dead") \(death.age) s ago, player \(death.by)'s\(death.empty ? ", empty: our V may have looted it" : "")) at (\(death.x), \(death.y), \(death.z))");
  }

  // Which of the bodies laid lost something since its loot was rolled: once a
  // second, from a second after (nobody loots it before: TandemLoot.Corpse),
  // and as it goes. One not counted before it could be looted counts as
  // looted: only a body known whole is laid with its loot again.
  private func WatchLoot(now: Float) -> Void {
    for body in this.m_bodies {
      if body.laid && !body.empty && now - body.fellAt >= 1.0 {
        let held = TandemLoot.Held(this.m_game, body.id);
        if TandemRegions.LootTaken(body.held, held, now - body.fellAt) {
          this.NoteLooted(body);
        }
        body.held = held;
      }
    }
  }

  // Laid again, it is empty; killed where it lies knocked out, too (Upgrade).
  private func NoteLooted(body: ref<TandemLedgerBody>) -> Void {
    TandemRegions.NoteLooted(body.entity);
    body.empty = true;
    TandemNative.Log(s"ledger: the body of placed npc \(EntityID.ToDebugString(body.entity)) was looted here: laid again, it is empty");
  }

  // A body laid down knocked out whose NPC was then killed where it lay
  // (the ledger's death replaced its knock-out: npcs.md, "Outcomes"): dead
  // now, or laid down dead if it is not down yet.
  private func Upgrade(body: ref<TandemLedgerBody>, knockedOut: Bool) -> Void {
    if !body.knockedOut || knockedOut {
      return;
    }
    body.knockedOut = false;
    let npc = GameInstance.GetDynamicEntitySystem().GetEntity(body.id) as ScriptedPuppet;
    if body.laid && IsDefined(npc) && !npc.IsDead() {
      npc.Kill(null, true, false);
      this.EmptyLaid(body);
      // What it holds is counted anew, its hands empty.
      body.held = -1;
      body.fellAt = this.m_last;
    }
    TandemNative.Log(s"ledger: placed npc \(EntityID.ToDebugString(body.entity)) knocked out, then killed: its body is dead");
  }

  // Each body, once its entity exists: brain off at once, then laid down
  // with no death played (no kill is anyone's: no instigator).
  private func Lay(now: Float) -> Void {
    for body in this.m_bodies {
      if !body.laid {
        let npc = GameInstance.GetDynamicEntitySystem().GetEntity(body.id) as ScriptedPuppet;
        if IsDefined(npc) {
          if body.seenAt <= 0.0 {
            body.seenAt = now;
            TandemProxies.Pacify(npc);
          } else if now - body.seenAt >= 0.5 {
            body.laid = true;
            body.laidAt = now;
            body.fellAt = now;
            this.m_laid += 1;
            if body.knockedOut {
              StatusEffectHelper.ApplyStatusEffect(npc, t"BaseStatusEffect.Unconscious");
              npc.QueueEvent(CreateForceRagdollEvent(n"tandem_ledger_body"));
            } else {
              npc.Kill(null, true, false);
            }
            this.EmptyLaid(body);
          }
        }
      }
    }
  }

  // (Once its fall has rolled its loot, before anyone may take it.)
  private func EmptyLaid(body: ref<TandemLedgerBody>) -> Void {
    if body.empty {
      TandemLoot.Emptied(this.m_game, body.id);
    }
  }

  // Each laid body as its owner's lay (its rest told by the host, by the
  // placed NPC's entity: proto::DeathPose), once its ragdoll takes it: tried
  // each second, made to ragdoll meanwhile (a body laid with no death played
  // may have none yet), 10 s at most once the rest is known; then it lies as
  // laid (`corpse pose`). Before its rest is told (an owner whose body is
  // still falling, or none read), it waits.
  private func Pose(now: Float) -> Void {
    for body in this.m_bodies {
      if body.laid && !body.posed && now - body.posedAt >= 1.0 {
        body.posedAt = now;
        let npc = GameInstance.GetDynamicEntitySystem().GetEntity(body.id) as ScriptedPuppet;
        let why = IsDefined(npc) ? TandemPresence.LayDeathBody(body.entity, npc) : "no body";
        if Equals(why, "") {
          body.posed = true;
          TandemNative.Log(s"ledger: the body of placed npc \(EntityID.ToDebugString(body.entity)) lies as its owner's did");
        } else if Equals(why, "its owner's body was not told") {
          body.laidAt = now; // its 10 s start once it is told
        } else if now - body.laidAt >= 10.0 {
          body.posed = true;
          TandemDegraded.Fallback("corpse pose", s"the body of placed npc \(EntityID.ToDebugString(body.entity)) could not be laid as its owner's in 10 s (\(why)): it lies as laid down");
        } else if IsDefined(npc) {
          TandemCorpses.Ragdoll(npc, why);
        }
      }
    }
  }

  private func Clear() -> Void {
    this.WatchLoot(this.m_last);
    for body in this.m_bodies {
      TandemEntities.Delete(body.id);
    }
    ArrayClear(this.m_bodies);
  }

  // The session is over: the bodies go; what we kept out of our world stays
  // hidden until it streams out (Npcs.reds), and is alive again after; one only
  // out of our V's way is shown (ShowHeldBack), and kept out anew by the next
  // session's word: a line cut and joined again is one, in this same world.
  public func End() -> Void {
    this.Clear();
    ArrayClear(this.m_keptIds);
    ArrayClear(this.m_keptOwn);
    ArrayClear(this.m_keptBody);
    ArrayClear(this.m_witnessed);
    ArrayClear(this.m_witnessedAt);
    ArrayClear(this.m_fellIds);
    ArrayClear(this.m_fellOwn);
    ArrayClear(this.m_fellAwayAt);
    ArrayClear(this.m_fellAskedAt);
    ArrayClear(this.m_fellAs);
    ArrayClear(this.m_fellAt);
    ArrayClear(this.m_fellTold);
  }

  // (test, "ledger take") every body of ours laid here loses what it holds,
  // as to a V that loots it (scenario ledger-loot-again).
  private func TakeAll() -> Void {
    for body in this.m_bodies {
      let held = body.laid ? TandemLoot.Held(this.m_game, body.id) : -1;
      TandemNative.Log(s"ledger: take: the body of placed npc \(EntityID.ToDebugString(body.entity)) held \(held) thing(s)");
      if held > 0 {
        TandemLoot.Empty(this.m_game, body.id);
      }
    }
  }

  // (test, "ledger group" | "ledger group kill") the nearest people of our
  // own world within 60 m that one community entry posts together: how many
  // of them stand here alive, are kept out of sight, and lie dead; kill: the
  // nearest of them dies first, by nobody (scenario ledger-group). "ledger
  // group again": the same ones as last time, whoever is nearest now (another
  // group was, once those ran from the kill: niwaki-plaza, 2026-12-24).
  // script logic: a count of what stands in the engine's world, for a test.
  private func Group(player: ref<PlayerPuppet>, npcs: ref<TandemNpcs>, kill: Bool, again: Bool) -> Void {
    let here = player.GetWorldPosition();
    let bodies: array<ref<NPCPuppet>>;
    // (Again: they may have come back a little further off.)
    let reach = again ? 120.0 : 60.0;
    for body in player.GetNPCsAroundObject(reach) {
      if IsDefined(body) && !npcs.IsProxyEntity(body.GetEntityID()) && EntityID.IsDefined(TandemPlaced.IdOf(body)) {
        ArrayPush(bodies, body);
      }
    }
    let best: ref<NPCPuppet>;
    let bestAt = reach + 1.0;
    for body in bodies {
      let far = Vector4.Distance(here, body.GetWorldPosition());
      if far < bestAt && (again ? TandemPlaced.IdOf(body) == this.m_group : this.InGroup(bodies, body) > 1) {
        best = body;
        bestAt = far;
      }
    }
    if !IsDefined(best) {
      TandemNative.Log(s"ledger: no group within \(reach) m (\(ArraySize(bodies)) placed npcs), our V at \(here.X) \(here.Y) \(here.Z), \(TandemRegions.EntryDeaths(this.m_group)) death(s) of the last one in the ledger, \(this.KeptOf(this.m_group)) of it kept out");
      return;
    }
    if kill && !best.IsDead() {
      this.m_groupKilled = best.GetEntityID();
      best.Kill(null, false, false);
    }
    let entry = TandemPlaced.IdOf(best);
    this.m_group = entry;
    let alive = 0;
    let out = 0;
    let dead = 0;
    for body in bodies {
      if TandemPlaced.IdOf(body) == entry {
        if body.IsDead() {
          dead += 1;
        } else if npcs.HoldsBack(body.GetEntityID()) {
          out += 1;
        } else {
          alive += 1;
        }
      }
    }
    // One kept out is no target (TandemVisibility.Absent): the query above
    // may not list it.
    out = Max(out, this.KeptOf(entry));
    // The one killed, by its id: the query above leaves a body out as it dies
    // (niwaki-plaza, 2026-12-24: "0 dead" 0.2 s after the kill and for 15 s,
    // its body at rest there meanwhile).
    let killed = GameInstance.FindEntityByID(this.m_game, this.m_groupKilled) as NPCPuppet;
    let ofIt = EntityID.IsDefined(this.m_groupKilled) && (!IsDefined(killed) || TandemPlaced.IdOf(killed) == entry);
    let fate = !ofIt ? "" : !IsDefined(killed) ? "; the one killed: gone" : killed.IsDead() ? "; the one killed: lies dead" : npcs.HoldsBack(this.m_groupKilled) ? "; the one killed: kept out" : "; the one killed: ALIVE";
    if ofIt && IsDefined(killed) && killed.IsDead() && !ArrayContains(bodies, killed) {
      dead += 1;
    }
    let at = best.GetWorldPosition();
    TandemNative.Log(s"ledger: group \(TandemNative.EntityHex(entry)) \(TandemNames.Of(best.GetRecordID())): \(alive) alive, \(out) kept out, \(dead) dead, \(TandemRegions.EntryDeaths(entry)) death(s) in the ledger; the nearest at \(at.X) \(at.Y) \(at.Z)\(fate)\(ofIt ? s" (\(EntityID.ToDebugStringDecimal(this.m_groupKilled)))" : "")");
  }

  // (test, "ledger group kept") the nearest of the last group we keep out:
  // where it stands unseen, its health, and whether our V's view finds it
  // (scenario ledger-group walks through it and shoots at it).
  private func Kept(player: ref<PlayerPuppet>) -> Void {
    let best: ref<ScriptedPuppet>;
    let bestAt = 1000.0;
    let i = 0;
    while i < ArraySize(this.m_keptIds) {
      let body = GameInstance.FindEntityByID(this.m_game, this.m_keptOwn[i]) as ScriptedPuppet;
      if this.m_keptIds[i] == this.m_group && IsDefined(body) {
        let far = Vector4.Distance(player.GetWorldPosition(), body.GetWorldPosition());
        if far < bestAt {
          best = body;
          bestAt = far;
        }
      }
      i += 1;
    }
    if !IsDefined(best) {
      TandemNative.Log("ledger: none of the last group is kept out here");
      return;
    }
    let at = best.GetWorldPosition();
    let health = GameInstance.GetStatPoolsSystem(this.m_game).GetStatPoolValue(Cast<StatsObjectID>(best.GetEntityID()), gamedataStatPoolType.Health, true);
    let viewed = GameInstance.GetTargetingSystem(this.m_game).GetLookAtObject(player, false, false);
    TandemNative.Log(s"ledger: kept out at \(at.X) \(at.Y) \(at.Z), \(bestAt) m off, health \(health), our V's view \(viewed == best ? "finds it" : "does not find it"), \(TandemVisibility.StillOn(best))");
  }

  // (test) How many of our copies of this entry's people we keep out now.
  private func KeptOf(entry: EntityID) -> Int32 {
    let count = 0;
    let i = 0;
    while i < ArraySize(this.m_keptIds) {
      count += this.m_keptIds[i] == entry && IsDefined(GameInstance.FindEntityByID(this.m_game, this.m_keptOwn[i])) ? 1 : 0;
      i += 1;
    }
    return count;
  }

  private func InGroup(bodies: array<ref<NPCPuppet>>, one: ref<NPCPuppet>) -> Int32 {
    let count = 0;
    let entry = TandemPlaced.IdOf(one);
    for body in bodies {
      count += TandemPlaced.IdOf(body) == entry ? 1 : 0;
    }
    return count;
  }

  // (test, tools/game.sh cmd "ledger near" | "ledger goto") the nearest
  // placed NPC of our own world within 200 m that the ledger could keep out
  // (placed: TandemPlaced.IdOf; alive, not a quest's, not a proxy;
  // ledger-guest's stand-in for "a placed NPC"); goto: our V before it,
  // facing it. `entity` is the id every game knows it by.
  public func Command(command: String, npcs: ref<TandemNpcs>) -> Void {
    if StrContains(command, "take") {
      this.TakeAll();
      return;
    }
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      TandemNative.Log("ledger: no V");
      return;
    }
    if StrContains(command, "group kept") {
      this.Kept(player);
      return;
    }
    if StrContains(command, "group") {
      this.Group(player, npcs, StrContains(command, "kill"), StrContains(command, "again"));
      return;
    }
    let here = player.GetWorldPosition();
    let best: ref<NPCPuppet>;
    let bestAt = 200.0;
    let shop: ref<NPCPuppet>;
    let shopAt = 200.0;
    let seen = 0;
    let placed = 0;
    // What the spot has instead, when it has none: the NPCs that are not
    // the crowd's, the vendors, and the nearest of the former.
    let posted = 0;
    let vendors = 0;
    let other: ref<NPCPuppet>;
    let otherAt = 201.0;
    for body in player.GetNPCsAroundObject(200.0) {
      if IsDefined(body) && !body.IsDead() {
        seen += 1;
        let id = body.GetEntityID();
        vendors += body.IsVendor() ? 1 : 0;
        if !body.IsCrowd() {
          posted += 1;
          let off = Vector4.Distance(here, body.GetWorldPosition());
          if off < otherAt {
            other = body;
            otherAt = off;
          }
        }
        if EntityID.IsDefined(TandemPlaced.IdOf(body)) && !(IsDefined(npcs) && npcs.IsProxyEntity(id)) {
          placed += 1;
          let far = Vector4.Distance(here, body.GetWorldPosition());
          if !TandemLedger.QuestNpc(body) {
            // A vendor only where nobody else stands: ours is hidden once
            // its twin dies, and vendor-guest needs it (Viktor, 2026-11-21).
            if body.IsVendor() {
              if far <= shopAt {
                shop = body;
                shopAt = far;
              }
            } else if far <= bestAt {
              best = body;
              bestAt = far;
            }
          }
        }
      }
    }
    if !IsDefined(best) {
      best = shop;
      bestAt = shopAt;
    }
    if !IsDefined(best) {
      let nearest = IsDefined(other) ? s"record \(TandemNames.Of(other.GetRecordID())) entity \(TandemNative.EntityHex(other.GetEntityID())) at \(otherAt) m, static \(EntityID.IsStatic(other.GetEntityID())), \(TandemPlaced.Why(other)), a quest's \(TandemLedger.QuestNpc(other))" : "none";
      TandemNative.Log(s"ledger: no placed npc of our own world within 200 m (\(seen) npcs, \(placed) placed; \(posted) not the crowd's, \(vendors) vendors; nearest not the crowd's: \(nearest))");
      return;
    }
    let at = best.GetWorldPosition();
    if StrContains(command, "goto") {
      let ahead = best.GetWorldForward();
      ahead.Z = 0.0;
      let to = at + Vector4.Normalize(ahead) * 1.5;
      to.W = 1.0;
      GameInstance.GetTeleportationFacility(this.m_game).Teleport(player, to, Vector4.ToRotation(at - to));
      // Up to 200 m off: V fell under the street once (ledger-guest 2026-12-21).
      TandemLanding.Guard(this.m_game, to, "a test's ledger goto", true, 0u);
    }
    TandemNative.Log(s"ledger: near placed npc record \(TandemNames.Of(best.GetRecordID())) entity \(TandemNative.EntityHex(TandemPlaced.IdOf(best))) at \(at.X) \(at.Y) \(at.Z) (\(bestAt) m; \(seen) npcs, \(placed) placed; \(TandemPlaced.Why(best)))");
  }

  // (test, tools/game.sh cmd ledger)
  public func Report() -> String {
    let player = GetPlayer(this.m_game);
    let near = 0;
    if IsDefined(player) {
      let here = player.GetWorldPosition();
      near = TandemRegions.DeathsNear(here.X, here.Y, here.Z, 200.0);
    }
    return s"ledger: \(this.m_on ? "on" : "off"), bodies \(this.m_withBodies ? "on" : "off"), \(near) death(s) within 200 m, \(ArraySize(this.m_keptIds)) of our copies kept out, \(ArraySize(this.m_bodies)) bodies shown (\(this.m_laid) laid so far), \(ArraySize(this.m_witnessed)) seen dying here";
  }
}
