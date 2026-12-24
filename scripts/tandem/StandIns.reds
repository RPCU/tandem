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
  // When and where our game first saw each.
  private let m_seenAt: array<Float>;
  private let m_posts: array<Vector4>;
  // 0: someone does.
  private let m_aloneAt: array<Float>;
  private let m_emptyAt: array<Float>;
  // Everyone who may stand in for one of ours, gathered once a round, when
  // the first of ours is asked about.
  private let m_gathered: Bool;
  // Each one's answer (For) and the round it is of: one undecided is asked
  // about twice a round.
  private let m_round: Int32;
  private let m_answers: array<Int32>;
  private let m_answeredIn: array<Int32>;
  private let m_theirEntities: array<EntityID>;
  // Where each was first seen (its post), and where it is.
  private let m_theirPosts: array<Vector4>;
  private let m_theirPlaces: array<Vector4>;
  private let m_theirHere: array<Bool>;
  // Ours handed to another game (a native proxy): that copy itself; and which
  // of ours do not count (gone from our world, or handed).
  private let m_given: array<EntityID>;
  private let m_out: array<Bool>;
  // One handed to us before we showed it and refused: its announcement may
  // still be in our queue, of an NPC nobody runs any more.
  private let m_refused: array<Uint32>;
  private let m_refusedAt: array<Float>;

  public func Start(game: GameInstance, npcs: ref<TandemNpcs>) -> Void {
    this.m_game = game;
    this.m_npcs = npcs;
    this.m_gathered = false;
  }

  public func End() -> Void {
    ArrayClear(this.m_bodies);
    ArrayClear(this.m_ids);
    ArrayClear(this.m_entries);
    ArrayClear(this.m_seenAt);
    ArrayClear(this.m_posts);
    ArrayClear(this.m_answers);
    ArrayClear(this.m_answeredIn);
    ArrayClear(this.m_aloneAt);
    ArrayClear(this.m_emptyAt);
    ArrayClear(this.m_refused);
    ArrayClear(this.m_refusedAt);
    this.Clear();
  }

  private func Clear() -> Void {
    this.m_gathered = false;
    ArrayClear(this.m_theirEntities);
    ArrayClear(this.m_theirPosts);
    ArrayClear(this.m_theirPlaces);
    ArrayClear(this.m_theirHere);
    ArrayClear(this.m_given);
    ArrayClear(this.m_out);
  }

  // A round of the share begins.
  public func Round(now: Float) -> Void {
    this.m_now = now;
    this.m_round += 1;
    this.m_gathered = false;
  }

  private func Index(npc: ref<NPCPuppet>, entry: EntityID) -> Int32 {
    let id = npc.GetEntityID();
    let i = ArrayFindFirst(this.m_ids, id);
    if i >= 0 {
      // The game gave this id to another body (Npcs.reds DropReborn): its
      // row starts anew, its entry and its post the new one's.
      let had = this.m_bodies[i];
      if had != npc {
        this.m_bodies[i] = npc;
        this.m_entries[i] = entry;
        this.m_seenAt[i] = this.m_now;
        this.m_posts[i] = npc.GetWorldPosition();
        this.m_answers[i] = 0;
        this.m_answeredIn[i] = -1;
        this.m_aloneAt[i] = 0.0;
        this.m_emptyAt[i] = 0.0;
      }
      return i;
    }
    ArrayPush(this.m_ids, id);
    ArrayPush(this.m_bodies, npc);
    ArrayPush(this.m_entries, entry);
    ArrayPush(this.m_seenAt, this.m_now);
    ArrayPush(this.m_posts, npc.GetWorldPosition());
    ArrayPush(this.m_answers, 0);
    ArrayPush(this.m_answeredIn, -1);
    ArrayPush(this.m_aloneAt, 0.0);
    ArrayPush(this.m_emptyAt, 0.0);
    return ArraySize(this.m_ids) - 1;
  }

  // Those gone from our world, once a second.
  public func ForgetGone() -> Void {
    this.m_gathered = false; // its lists no longer line up with ours
    this.m_round += 1;
    let i = ArraySize(this.m_ids) - 1;
    while i >= 0 {
      if !IsDefined(GameInstance.FindEntityByID(this.m_game, this.m_ids[i])) {
        ArrayErase(this.m_ids, i);
        ArrayErase(this.m_bodies, i);
        ArrayErase(this.m_entries, i);
        ArrayErase(this.m_seenAt, i);
        ArrayErase(this.m_posts, i);
        ArrayErase(this.m_answers, i);
        ArrayErase(this.m_answeredIn, i);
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

  private func Add(placed: EntityID, post: Vector4, at: Vector4, here: Bool) -> Void {
    ArrayPush(this.m_theirEntities, placed);
    ArrayPush(this.m_theirPosts, post);
    ArrayPush(this.m_theirPlaces, at);
    ArrayPush(this.m_theirHere, here);
  }

  // Everyone who may stand in for one of ours: the proxies whose body is
  // here, alive or lying dead or knocked out (off the session's record
  // since), those the session has whose body is not, and those we run on
  // bodies we spawned (taken over). A proxy on a body of our own world (one
  // of ours we gave) is that copy itself, not a stand-in.
  private func Gather() -> Void {
    this.Clear();
    this.m_gathered = true;
    let shown = this.GatherProxies();
    let i = 0;
    while i < ArraySize(this.m_ids) {
      ArrayPush(this.m_out, !IsDefined(this.m_bodies[i]) || ArrayContains(this.m_given, this.m_ids[i]));
      i += 1;
    }
    let shared = TandemSync.SharedNpcs();
    for npc in shared {
      let placed = TandemRegions.PlacedOf(npc.npc);
      if EntityID.IsDefined(placed) && !ArrayContains(shown, npc.npc) {
        this.Add(placed, Vector4(npc.x, npc.y, npc.z, 1.0), Vector4(npc.x, npc.y, npc.z, 1.0), false);
      }
    }
    for known in this.m_npcs.Known() {
      let body = known.managed && EntityID.IsDefined(known.placed) ? this.m_npcs.ProxyBody(known.id) : null;
      if IsDefined(body) {
        this.Add(known.placed, known.post, body.GetWorldPosition(), body.IsAttached());
      }
    }
  }

  // The proxies' part: those whose body is here or ours.
  private func GatherProxies() -> array<Uint32> {
    let shown: array<Uint32>;
    for proxy in this.m_npcs.Proxies() {
      let placed = TandemRegions.PlacedOf(proxy.npc);
      let body = EntityID.IsDefined(placed) && !proxy.native ? this.m_npcs.ProxyBody(proxy.id) : null;
      if proxy.native {
        ArrayPush(shown, proxy.npc);
        ArrayPush(this.m_given, proxy.id);
      } else if IsDefined(body) && body.IsAttached() {
        ArrayPush(shown, proxy.npc);
        this.Add(placed, proxy.post, body.GetWorldPosition(), this.Here(proxy));
      }
    }
    return shown;
  }

  // Its body counts: it lies dead or knocked out, or has been here for a
  // moment (npcs::StandInHere; seenAt: 0 until Ready saw it).
  private func Here(proxy: ref<TandemNpcProxy>) -> Bool {
    return proxy.dead || proxy.down || TandemNpcRules.StandInHere(proxy.seenAt > 0.0 ? this.m_now - proxy.seenAt : -1.0);
  }

  // Who stands in here for this copy of ours (twins::Stands: 0 nobody, 1 its
  // body is not here, 2 it is, 3 beside ours).
  public func For(npc: ref<NPCPuppet>, entry: EntityID) -> Int32 {
    if !IsDefined(npc) || !EntityID.IsDefined(entry) {
      return 0;
    }
    let me = this.Index(npc, entry);
    if this.m_answeredIn[me] != this.m_round {
      this.m_answers[me] = this.Ask(me);
      this.m_answeredIn[me] = this.m_round;
    }
    return this.m_answers[me];
  }

  private func Ask(me: Int32) -> Int32 {
    if !this.m_gathered {
      this.Gather();
    }
    // (One first looked at since the others were gathered.)
    while ArraySize(this.m_out) < ArraySize(this.m_ids) {
      ArrayPush(this.m_out, false);
    }
    return TandemRegions.StandsFor(this.m_theirEntities, this.m_theirPosts, this.m_theirPlaces, this.m_theirHere, this.m_entries, this.m_posts, this.m_out, me, this.m_bodies[me].GetWorldPosition());
  }

  // How long our game has had the youngest of our own copies of `record` that
  // stand at `at`, in sight of anyone there (-1: none does).
  public func Standing(record: TweakDBID, at: Vector4) -> Float {
    let age = -1.0;
    let i = 0;
    while i < ArraySize(this.m_ids) {
      let body = this.m_bodies[i];
      if IsDefined(body) && body.GetRecordID() == record && Vector4.Distance(body.GetWorldPosition(), at) < 2.5 && !this.m_npcs.HoldsBack(this.m_ids[i]) {
        let since = this.m_now - this.m_seenAt[i];
        age = age < 0.0 ? since : MinF(age, since);
      }
      i += 1;
    }
    return age;
  }

  // The entry of a member id, by our own copies of its people (none here: the
  // id itself, a static entity's).
  public func EntryFor(placed: EntityID) -> EntityID {
    for entry in this.m_entries {
      if TandemRegions.OfEntry(placed, entry) {
        return entry;
      }
    }
    return placed;
  }

  // More stand in for the people of the entry `placed` is of than we have
  // copies of them: one of them is another's twin (npcs::OneTooMany).
  public func OneTooMany(placed: EntityID) -> Bool {
    if !this.m_gathered {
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

  // One held back is out again: its next hold counts from anew.
  public func Released(id: EntityID) -> Void {
    let i = ArrayFindFirst(this.m_ids, id);
    if i >= 0 {
      this.m_emptyAt[i] = 0.0;
    }
  }

  // Ours, handed to another game.
  public func Given(id: EntityID) -> Bool {
    if !this.m_gathered {
      this.Gather();
    }
    return ArrayContains(this.m_given, id);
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
