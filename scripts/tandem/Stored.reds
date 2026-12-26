// What a guest's V put in its stash or a car's trunk in the host's world
// (docs/architecture/progression.md, "Not carried", the stash). That storage
// is our own world's, in memory only: our save comes back without what was
// put in. So what our V stored stays its own in its record (VRecord.reds
// counts it in the V now) and is in its pack at home. Only what it stored
// itself may come out again: what the storage held before is our save's
// still, and would be there twice.

public class TandemStored {
  private let m_game: GameInstance;
  // What our V stored and has not taken back: the item, how many, the game's
  // data of it (gone once the storage is out of our world).
  private let m_ids: array<ItemID>;
  private let m_counts: array<Int32>;
  private let m_data: array<wref<gameItemData>>;
  // Moves asked of the game, read back on the next tick from what our V
  // holds: how many it held before the first, how many may have gone in and
  // come out.
  private let m_asked: array<ItemID>;
  private let m_before: array<Int32>;
  private let m_in: array<Int32>;
  private let m_out: array<Int32>;

  public static func New(game: GameInstance) -> ref<TandemStored> {
    let stored = new TandemStored();
    stored.m_game = game;
    return stored;
  }

  // How many of an item a move may take: any into the storage but a quest's,
  // out of it no more than our V put there.
  public func May(item: wref<gameItemData>, amount: Int32, taking: Bool) -> Int32 {
    if !IsDefined(item) {
      return 0;
    }
    if taking {
      this.Settle();
      return Min(amount, this.CountOf(item.GetID()));
    }
    return item.HasTag(n"Quest") ? 0 : amount;
  }

  // A move about to be made.
  public func Asked(id: ItemID, amount: Int32, taking: Bool) -> Void {
    let at = ArrayFindFirst(this.m_asked, id);
    if at < 0 {
      ArrayPush(this.m_asked, id);
      ArrayPush(this.m_before, this.Held(id));
      ArrayPush(this.m_in, 0);
      ArrayPush(this.m_out, 0);
      at = ArraySize(this.m_asked) - 1;
    }
    if taking {
      this.m_out[at] += amount;
    } else {
      this.m_in[at] += amount;
    }
  }

  // The game's data of a stored item, for its state (a unique one).
  public func Data(id: ItemID, data: wref<gameItemData>) -> Void {
    let at = ArrayFindFirst(this.m_ids, id);
    if at >= 0 && IsDefined(data) {
      this.m_data[at] = data;
    }
  }

  // What the moves asked since came to.
  public func Settle() -> Void {
    let i = 0;
    while i < ArraySize(this.m_asked) {
      let id = this.m_asked[i];
      let gone = Max(-this.m_out[i], Min(this.m_in[i], this.m_before[i] - this.Held(id)));
      if gone != 0 {
        this.Count(id, gone);
        TandemNative.Log(s"v record: \(Abs(gone)) of \(TandemNames.Of(ItemID.GetTDBID(id))) \(gone > 0 ? "stored: still our V's in its record" : "taken back from the storage"), \(this.CountOf(id)) there");
      }
      i += 1;
    }
    ArrayClear(this.m_asked);
    ArrayClear(this.m_before);
    ArrayClear(this.m_in);
    ArrayClear(this.m_out);
  }

  private func Count(id: ItemID, more: Int32) -> Void {
    let at = ArrayFindFirst(this.m_ids, id);
    if at < 0 {
      let none: wref<gameItemData>;
      ArrayPush(this.m_ids, id);
      ArrayPush(this.m_counts, 0);
      ArrayPush(this.m_data, none);
      at = ArraySize(this.m_ids) - 1;
    }
    this.m_counts[at] += more;
    if this.m_counts[at] <= 0 {
      ArrayErase(this.m_ids, at);
      ArrayErase(this.m_counts, at);
      ArrayErase(this.m_data, at);
    }
  }

  private func Held(id: ItemID) -> Int32 {
    return GameInstance.GetTransactionSystem(this.m_game).GetItemQuantity(GetPlayer(this.m_game), id);
  }

  public func CountOf(id: ItemID) -> Int32 {
    let at = ArrayFindFirst(this.m_ids, id);
    return at >= 0 ? this.m_counts[at] : 0;
  }

  public func Size() -> Int32 {
    return ArraySize(this.m_ids);
  }

  public func IdAt(i: Int32) -> ItemID {
    return this.m_ids[i];
  }

  public func CountAt(i: Int32) -> Int32 {
    return this.m_counts[i];
  }

  public func DataAt(i: Int32) -> wref<gameItemData> {
    return this.m_data[i];
  }
}
