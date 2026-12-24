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
//   test query clothes body    what of it is there to be drawn: slots filled,
//                              clothes' parts and all parts on its body:
//                              "slots 6 clothes 7 parts 31"
//   test query clothes dress   from now on (partner-dressed), a log line each
//                              time a puppet's count changes in its first 30 s,
//                              with the parts that came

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

  // The parts on its body (its meshes' components: a garment's are parts of
  // the body it is worn on, appearance.md).
  public static func Parts(body: ref<GameObject>, out names: array<String>) -> String {
    let slots = 0;
    let clothes = 0;
    ArrayClear(names);
    for slot in TandemOutfit.Slots() {
      if ItemID.IsValid(TandemWeapons.HeldItem(body, slot)) {
        slots += 1;
      }
    }
    for component in body.GetComponents() {
      let kind = NameToString(component.GetClassName());
      if StrContains(kind, "Mesh") {
        ArrayPush(names, NameToString(component.GetName()));
        if StrContains(kind, "Garment") {
          clothes += 1;
        }
      }
    }
    return s"slots \(slots) clothes \(clothes) parts \(ArraySize(names))";
  }

  // The answer to "test query clothes WHAT".
  public static func Query(system: ref<TandemSystem>, what: String) -> String {
    if Equals(what, "dress") {
      system.m_dressWatch = new TandemDressWatch();
      return "watched";
    }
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
    if Equals(what, "body") {
      let names: array<String>;
      return TandemClothesWatch.Parts(body, names);
    }
    if Equals(what, "moves") {
      return IsDefined(system.m_clothesWatch) ? system.m_clothesWatch.Moves() : "not watched";
    }
    return Equals(what, "pack") ? TandemClothesWatch.Pack(body) : TandemClothesWatch.Worn(body);
  }
}

// (test, partner-dressed) How a new puppet comes to be dressed: a line each
// time what is on its body changes, on the game's clock and on the world's.
public class TandemDressWatch {
  private let m_body: EntityID;
  private let m_since: Float;
  private let m_worldSince: Float;
  private let m_names: array<String>;
  private let m_said: String;

  public func Tick(system: ref<TandemSystem>) -> Void {
    let others = system.PuppetPlayers();
    if ArraySize(others) == 0 {
      return;
    }
    let body = system.PuppetOf(others[0]);
    if !IsDefined(body) {
      return;
    }
    if body.GetEntityID() != this.m_body {
      this.m_body = body.GetEntityID();
      this.m_since = system.Now();
      this.m_worldSince = system.WorldNow();
      this.m_said = "";
      ArrayClear(this.m_names);
    }
    if system.Now() - this.m_since > 30.0 {
      return;
    }
    let names: array<String>;
    let said = TandemClothesWatch.Parts(body, names);
    if Equals(said, this.m_said) {
      return;
    }
    let came = "";
    for name in names {
      if !ArrayContains(this.m_names, name) {
        came += " " + name;
      }
    }
    this.m_said = said;
    this.m_names = names;
    TandemNative.Log(s"clothes: player \(others[0])'s body \(system.Now() - this.m_since) s here (\(system.WorldNow() - this.m_worldSince) s of the world): \(said); came:\(came)");
  }
}
