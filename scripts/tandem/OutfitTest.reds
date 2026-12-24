// (test, partner-clothes) What the first partner's puppet wears, read from
// its slots and its inventory each frame while a scenario watches:
//   test query clothes watch   from now on, the counts from 0
//   test query clothes worn    the records in its clothes' slots, sorted
//   test query clothes pack    the clothes its inventory holds, and how many
//                              of them twice: "7 twice 0"
//   test query clothes moves   since the last asking: slots emptied, slots
//                              filled, the longest one stood empty between
//                              (ms), slots empty now that were not at the
//                              watch's start: "off 1 on 1 bare 120 missing 0"

public class TandemClothesWatch {
  private let m_game: GameInstance;
  private let m_body: EntityID;
  // One of each for each of TandemOutfit.Slots.
  private let m_held: array<Bool>;
  private let m_began: array<Bool>;
  private let m_since: array<Float>;
  private let m_off: Int32;
  private let m_on: Int32;
  private let m_bare: Float;

  public func Start(body: ref<GameObject>) -> Void {
    this.m_game = body.GetGame();
    this.m_body = body.GetEntityID();
    ArrayClear(this.m_held);
    ArrayClear(this.m_began);
    ArrayClear(this.m_since);
    this.m_off = 0;
    this.m_on = 0;
    this.m_bare = 0.0;
    for slot in TandemOutfit.Slots() {
      let held = ItemID.IsValid(TandemWeapons.HeldItem(body, slot));
      ArrayPush(this.m_held, held);
      ArrayPush(this.m_began, held);
      ArrayPush(this.m_since, 0.0);
    }
  }

  public func Tick(now: Float) -> Void {
    let body = GameInstance.FindEntityByID(this.m_game, this.m_body) as GameObject;
    if !IsDefined(body) {
      return;
    }
    let i = 0;
    for slot in TandemOutfit.Slots() {
      let held = ItemID.IsValid(TandemWeapons.HeldItem(body, slot));
      if held && !this.m_held[i] {
        this.m_on += 1;
        if this.m_since[i] > 0.0 {
          this.m_bare = MaxF(this.m_bare, now - this.m_since[i]);
        }
      } else if !held && this.m_held[i] {
        this.m_off += 1;
        this.m_since[i] = now;
      }
      this.m_held[i] = held;
      i += 1;
    }
  }

  public func Moves() -> String {
    let missing = 0;
    let i = 0;
    while i < ArraySize(this.m_held) {
      if this.m_began[i] && !this.m_held[i] {
        missing += 1;
      }
      i += 1;
    }
    let said = s"off \(this.m_off) on \(this.m_on) bare \(RoundF(this.m_bare * 1000.0)) missing \(missing)";
    this.m_off = 0;
    this.m_on = 0;
    this.m_bare = 0.0;
    return said;
  }

  public static func Worn(body: ref<GameObject>) -> String {
    let names: array<String>;
    for slot in TandemOutfit.Slots() {
      let record = TandemWeapons.Held(body, slot);
      if TDBID.IsValid(record) {
        TandemClothesWatch.Insert(names, TandemNames.Of(record));
      }
    }
    let said = "";
    for name in names {
      said += (StrLen(said) > 0 ? " " : "") + name;
    }
    return StrLen(said) > 0 ? said : "none";
  }

  private static func Insert(out names: array<String>, name: String) -> Void {
    let i = 0;
    while i < ArraySize(names) && StrCmp(names[i], name) < 0 {
      i += 1;
    }
    ArrayInsert(names, i, name);
  }

  public static func Pack(body: ref<GameObject>) -> String {
    let items: array<wref<gameItemData>>;
    let seen: array<TweakDBID>;
    let twice = 0;
    let count = 0;
    GameInstance.GetTransactionSystem(body.GetGame()).GetItemList(body, items);
    for item in items {
      let id = item.GetID();
      if ItemID.HasFlag(id, gameEItemIDFlag.Preview) {
        let record = ItemID.GetTDBID(id);
        count += 1;
        if ArrayContains(seen, record) {
          twice += 1;
        } else {
          ArrayPush(seen, record);
        }
      }
    }
    return s"\(count) twice \(twice)";
  }

  // The answer to "test query clothes WHAT".
  public static func Query(system: ref<TandemSystem>, what: String) -> String {
    let others = system.PuppetPlayers();
    let body: ref<GameObject> = null;
    if ArraySize(others) > 0 {
      body = system.PuppetOf(others[0]);
    }
    if !IsDefined(body) {
      return "no puppet";
    }
    if Equals(what, "watch") {
      system.m_clothesWatch = new TandemClothesWatch();
      system.m_clothesWatch.Start(body);
      return "watched";
    }
    if Equals(what, "moves") {
      return IsDefined(system.m_clothesWatch) ? system.m_clothesWatch.Moves() : "not watched";
    }
    return Equals(what, "pack") ? TandemClothesWatch.Pack(body) : TandemClothesWatch.Worn(body);
  }
}
