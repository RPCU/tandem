// Who stands in for our own copies of the people placed in the world (guards
// at their post, a vendor, three of a gang at a corner). Every game has its
// own copy of each; one of them is the shared one, and every other game shows
// it as a proxy and holds its own copy back. One for one (twins::StandsFor):
// a copy of ours goes when a body stands here for that very person, never
// before, and comes back when none does any more, so that nobody is seen
// twice and no post is left empty (docs/architecture/regions.md, "Twins").
// Our own placed people we have looked at, since when nobody stood in for
// each, and since when one held back has had no stand-in's body here.
public class TandemStandIns {
  private let m_game: GameInstance;
  private let m_npcs: wref<TandemNpcs>;
  private let m_now: Float;
  private let m_bodies: array<wref<NPCPuppet>>;
  private let m_ids: array<EntityID>;
  private let m_entries: array<EntityID>;
  // When our game first saw each.
  private let m_seenAt: array<Float>;
  // 0: someone does.
  private let m_aloneAt: array<Float>;
  private let m_emptyAt: array<Float>;
  // Everyone who may stand in for one of ours, gathered once a round, when
  // the first of ours is asked about.
  private let m_gatheredAt: Float;
  private let m_theirEntities: array<EntityID>;
  private let m_theirPlaces: array<Vector4>;
  private let m_theirHere: array<Bool>;
  // One handed to us before we showed it and refused: its announcement may
  // still be in our queue, of an NPC nobody runs any more.
  private let m_refused: array<Uint32>;
  private let m_refusedAt: array<Float>;

  public func Start(game: GameInstance, npcs: ref<TandemNpcs>) -> Void {
    this.m_game = game;
    this.m_npcs = npcs;
    this.m_gatheredAt = -1.0;
  }

  public func End() -> Void {
    ArrayClear(this.m_bodies);
    ArrayClear(this.m_ids);
    ArrayClear(this.m_entries);
    ArrayClear(this.m_seenAt);
    ArrayClear(this.m_aloneAt);
    ArrayClear(this.m_emptyAt);
    ArrayClear(this.m_refused);
    ArrayClear(this.m_refusedAt);
    this.Clear();
  }

  private func Clear() -> Void {
    this.m_gatheredAt = -1.0;
    ArrayClear(this.m_theirEntities);
    ArrayClear(this.m_theirPlaces);
    ArrayClear(this.m_theirHere);
  }

  // A round of the share begins.
  public func Round(now: Float) -> Void {
    this.m_now = now;
    this.m_gatheredAt = -1.0;
  }

  private func Index(npc: ref<NPCPuppet>, entry: EntityID) -> Int32 {
    let id = npc.GetEntityID();
    let i = ArrayFindFirst(this.m_ids, id);
    if i >= 0 {
      this.m_bodies[i] = npc;
      return i;
    }
    ArrayPush(this.m_ids, id);
    ArrayPush(this.m_bodies, npc);
    ArrayPush(this.m_entries, entry);
    ArrayPush(this.m_seenAt, this.m_now);
    ArrayPush(this.m_aloneAt, 0.0);
    ArrayPush(this.m_emptyAt, 0.0);
    return ArraySize(this.m_ids) - 1;
  }

  // Those gone from our world, once a second.
  public func ForgetGone() -> Void {
    let i = ArraySize(this.m_ids) - 1;
    while i >= 0 {
      if !IsDefined(GameInstance.FindEntityByID(this.m_game, this.m_ids[i])) {
        ArrayErase(this.m_ids, i);
        ArrayErase(this.m_bodies, i);
        ArrayErase(this.m_entries, i);
        ArrayErase(this.m_seenAt, i);
        ArrayErase(this.m_aloneAt, i);
        ArrayErase(this.m_emptyAt, i);
      }
      i -= 1;
    }
    let r = ArraySize(this.m_refused) - 1;
    while r >= 0 {
      if this.m_now - this.m_refusedAt[r] > 1.0 {
        ArrayErase(this.m_refused, r);
        ArrayErase(this.m_refusedAt, r);
      }
      r -= 1;
    }
  }

  private func Add(placed: EntityID, at: Vector4, here: Bool) -> Void {
    ArrayPush(this.m_theirEntities, placed);
    ArrayPush(this.m_theirPlaces, at);
    ArrayPush(this.m_theirHere, here);
  }

  // Every placed NPC another game shares with us, its proxy's body here or
  // not; the dead among their proxies, off the record since; and those we run
  // on bodies we spawned (taken over). A proxy on a body of our own world
  // (one of ours we gave) is that copy itself, not a stand-in.
  private func Gather() -> Void {
    this.Clear();
    this.m_gatheredAt = this.m_now;
    let shared = TandemSync.SharedNpcs();
    for npc in shared {
      let placed = TandemRegions.PlacedOf(npc.npc);
      if EntityID.IsDefined(placed) {
        let proxy = this.m_npcs.ProxyOf(npc.npc);
        if !IsDefined(proxy) || !proxy.native {
          this.Add(placed, Vector4(npc.x, npc.y, npc.z, 1.0), IsDefined(proxy) && this.Attached(proxy.id) && TandemNpcRules.StandInHere(this.m_now - proxy.seenAt));
        }
      }
    }
    for proxy in this.m_npcs.Proxies() {
      let body = proxy.dead && !proxy.native ? this.m_npcs.ProxyBody(proxy.id) : null;
      if IsDefined(body) {
        let placed = TandemRegions.PlacedOf(proxy.npc);
        if EntityID.IsDefined(placed) {
          this.Add(placed, body.GetWorldPosition(), true);
        }
      }
    }
    for known in this.m_npcs.Known() {
      let body = known.managed && EntityID.IsDefined(known.placed) ? this.m_npcs.ProxyBody(known.id) : null;
      if IsDefined(body) {
        this.Add(known.placed, body.GetWorldPosition(), this.Attached(known.id));
      }
    }
  }

  private func Attached(id: EntityID) -> Bool {
    let body = this.m_npcs.ProxyBody(id);
    return IsDefined(body) && body.IsAttached();
  }

  // Who stands in here for this copy of ours (twins::Stands: 0 nobody, 1 its
  // body is not here, 2 it is, 3 beside ours).
  public func For(npc: ref<NPCPuppet>, entry: EntityID) -> Int32 {
    if !IsDefined(npc) || !EntityID.IsDefined(entry) {
      return 0;
    }
    let me = this.Index(npc, entry);
    if this.m_gatheredAt != this.m_now {
      this.Gather();
    }
    let places: array<Vector4>;
    let self = -1;
    let i = 0;
    while i < ArraySize(this.m_ids) {
      let body = this.m_bodies[i];
      if this.m_entries[i] == entry && IsDefined(body) && !this.m_npcs.IsProxyEntity(this.m_ids[i]) {
        if i == me {
          self = ArraySize(places);
        }
        ArrayPush(places, body.GetWorldPosition());
      }
      i += 1;
    }
    return TandemRegions.StandsFor(this.m_theirEntities, this.m_theirPlaces, this.m_theirHere, entry, places, self);
  }

  // How many of our own copies of an entry's people our world has.
  public func Copies(entry: EntityID) -> Int32 {
    let count = 0;
    let i = 0;
    while i < ArraySize(this.m_ids) {
      count += this.m_entries[i] == entry && IsDefined(this.m_bodies[i]) ? 1 : 0;
      i += 1;
    }
    return count;
  }

  // How long our game has had the youngest of our own copies of `record` that
  // stand at `at`, in sight of anyone there (-1: none does).
  public func Standing(record: TweakDBID, at: Vector4) -> Float {
    let age = -1.0;
    let i = 0;
    while i < ArraySize(this.m_ids) {
      let body = this.m_bodies[i];
      if IsDefined(body) && !this.m_npcs.HoldsBack(this.m_ids[i]) && body.GetRecordID() == record && Vector4.Distance(body.GetWorldPosition(), at) < 2.5 {
        let since = this.m_now - this.m_seenAt[i];
        age = age < 0.0 ? since : MinF(age, since);
      }
      i += 1;
    }
    return age;
  }

  // More stand in for the people of the entry `placed` is of than we have
  // copies of them: one of them is another's twin (npcs::OneTooMany).
  public func OneTooMany(placed: EntityID) -> Bool {
    if this.m_gatheredAt != this.m_now {
      this.Gather();
    }
    let entry = EntityID.FromHash(0ul);
    let ours = 0;
    let i = 0;
    while i < ArraySize(this.m_ids) {
      if TandemRegions.OfEntry(placed, this.m_entries[i]) && IsDefined(this.m_bodies[i]) && !this.m_npcs.IsProxyEntity(this.m_ids[i]) {
        entry = this.m_entries[i];
        ours += 1;
      }
      i += 1;
    }
    let theirs = 0;
    for their in this.m_theirEntities {
      if TandemRegions.OfEntry(their, entry) {
        theirs += 1;
      }
    }
    return TandemNpcRules.OneTooMany(theirs, ours);
  }

  // How long nobody has stood in for it (`stands` as For said it now).
  public func Alone(npc: ref<NPCPuppet>, entry: EntityID, stands: Int32) -> Float {
    let i = this.Index(npc, entry);
    if stands != 0 {
      this.m_aloneAt[i] = 0.0;
      return 0.0;
    }
    if this.m_aloneAt[i] <= 0.0 {
      this.m_aloneAt[i] = this.m_now;
    }
    return this.m_now - this.m_aloneAt[i];
  }

  // How long this one, held back, has had no stand-in's body here.
  public func Empty(npc: ref<NPCPuppet>, entry: EntityID, stands: Int32) -> Float {
    let i = this.Index(npc, entry);
    if stands >= 2 {
      this.m_emptyAt[i] = 0.0;
      return 0.0;
    }
    if this.m_emptyAt[i] <= 0.0 {
      this.m_emptyAt[i] = this.m_now;
    }
    return this.m_now - this.m_emptyAt[i];
  }

  public func EntryOf(id: EntityID) -> EntityID {
    let i = ArrayFindFirst(this.m_ids, id);
    return i >= 0 ? this.m_entries[i] : EntityID.FromHash(0ul);
  }

  public func Refused(npc: Uint32) -> Void {
    ArrayPush(this.m_refused, npc);
    ArrayPush(this.m_refusedAt, this.m_now);
  }

  public func WasRefused(npc: Uint32) -> Bool {
    let i = ArrayFindFirst(this.m_refused, npc);
    return i >= 0 && this.m_now - this.m_refusedAt[i] <= 1.0;
  }
}
