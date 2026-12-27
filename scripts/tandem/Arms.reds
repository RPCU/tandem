// A V's arms on the others' screens (docs/architecture/players.md, "Arm
// cyberware"): holstered, the arms of the arm cyberware it wears, sent in its
// look (the arms group, core's puppets::ArmsGroup); drawn, the cyberware's
// weapon item in the puppet's hand brings arms and hands of its own, and the
// puppet's own arms are hidden while those are seen, as photo mode does with
// V's.

public abstract class TandemArms {
  // The arms group our V's look is sent with: the one of the arm cyberware
  // it wears (the appearance of the cyberware's holstered item, as the
  // inventory's and photo mode's V show it), or the plain arms.
  public static func Ours(player: ref<PlayerPuppet>) -> String {
    let data = EquipmentSystem.GetData(player);
    if !IsDefined(data) {
      return TandemPuppetRules.ArmsGroup("");
    }
    return TandemArms.GroupOf(ItemID.GetTDBID(TandemArms.Worn(data)));
  }

  // The glamdoc's style of our V's arms and its two colours ("": none). The game swaps it for one
  // that fits long sleeves, and back, only once the garment is on or off
  // (PlayerPuppet.OnItemAddedToSlot, OnItemRemovedFromSlot): after our look
  // may have gone with the clothes, so a change of it sends our look too.
  public static func Style(game: GameInstance) -> String {
    let system = GameInstance.GetScriptableSystemsContainer(game).Get(n"CyberwareCustomizationSystem") as CyberwareCustomizationSystem;
    if !IsDefined(system) {
      return "";
    }
    let saved = system.GetSavedData();
    return saved.enabled ? s"\(NameToString(saved.switcherName)) \(saved.switcherIndex) \(Cast<Int32>(saved.primaryColorIndex)) \(Cast<Int32>(saved.secondaryColorIndex))" : "";
  }

  // What the arm cyberware worn strikes with, by its damage: "base",
  // "chemical", "electric" or "thermal" (its blades' look, its cable's).
  public static func Element(player: ref<PlayerPuppet>) -> String {
    let data = EquipmentSystem.GetData(player);
    let record = IsDefined(data) ? TweakDBInterface.GetWeaponItemRecord(ItemID.GetTDBID(TandemArms.Worn(data))) : null;
    return IsDefined(record) && IsDefined(record.DamageType()) ? TandemArms.ElementOf(record.DamageType().GetID()) : "base";
  }

  public static func ElementOf(damage: TweakDBID) -> String {
    return damage == t"DamageTypes.Chemical" ? "chemical" : damage == t"DamageTypes.Electric" ? "electric" : damage == t"DamageTypes.Thermal" ? "thermal" : "base";
  }

  // The arm cyberware worn: what is in its equipment area. Never the game's
  // GetActiveMeleeWare, which answers weapons only: the launcher's category
  // is Cyberware, and its arm was never sent (pair-arms, 2026-12-24).
  public static func Worn(data: ref<EquipmentSystemPlayerData>) -> ItemID {
    let i = 0;
    while i < data.GetNumberOfSlots(gamedataEquipmentArea.ArmsCW, true) {
      let item = data.GetItemInEquipSlot(gamedataEquipmentArea.ArmsCW, i);
      if ItemID.IsValid(item) {
        return item;
      }
      i += 1;
    }
    return ItemID.None();
  }

  // The arms group of an arm cyberware record (TDBID.None: none worn).
  public static func GroupOf(cyberware: TweakDBID) -> String {
    let record = TweakDBInterface.GetWeaponItemRecord(cyberware);
    if !IsDefined(record) {
      return TandemPuppetRules.ArmsGroup("");
    }
    let holstered = record.HolsteredItem();
    if !IsDefined(holstered) {
      return TandemPuppetRules.ArmsGroup("");
    }
    return TandemPuppetRules.ArmsGroup(NameToString(holstered.AppearanceName()));
  }

  // Is this held record an arm cyberware (the game's own test in photo mode:
  // its equip area, PhotoModePlayerEntityComponent.PutOnFakeItem)?
  public static func IsArms(record: TweakDBID) -> Bool {
    if !TDBID.IsValid(record) {
      return false;
    }
    let item = TweakDBInterface.GetItemRecord(record);
    return IsDefined(item) && IsDefined(item.EquipArea()) && Equals(item.EquipArea().Type(), gamedataEquipmentArea.ArmsCW);
  }

  // The arm cyberware in one of the body's hands (spawned there), or none.
  public static func Drawn(body: ref<GameObject>) -> TweakDBID {
    let transactions = GameInstance.GetTransactionSystem(body.GetGame());
    let right = transactions.GetItemInSlot(body, t"AttachmentSlots.WeaponRight");
    if IsDefined(right) && TandemArms.IsArms(ItemID.GetTDBID(right.GetItemID())) {
      return ItemID.GetTDBID(right.GetItemID());
    }
    let left = transactions.GetItemInSlot(body, t"AttachmentSlots.WeaponLeft");
    if IsDefined(left) && TandemArms.IsArms(ItemID.GetTDBID(left.GetItemID())) {
      return ItemID.GetTDBID(left.GetItemID());
    }
    return TDBID.None();
  }

  // What a component of a puppet's body is to its arms, by its name:
  //   0  no arm, or a part both the look's arms and the item's have under
  //      one name (left as it is: the same mesh in the same place)
  //   1  its own (its look's: the plain arms, an arm cyberware's holstered)
  //   2  a hand of the item's in its hand
  //   3  another part of that item's (a blade, a whip, the upper arms, nails)
  // The engine puts the item's meshes on the body's own list, named as its
  // own are ("a0_..."): switched off with them, a partner with its blades
  // drawn had empty sleeves (pair-arms, 2026-12-24). The names of every arms
  // entity of 2.51's archives: research appearance.md §13.499.
  // `wires`: a monowire is drawn whose hands are the ones without a cable
  // (BareHands), named as a holstered one's.
  // script logic: names of the game's own files sorted, no rule of ours; a
  // script so that a round takes it without a new DLL.
  public static func Kind(name: String, wires: Bool) -> Int32 {
    if !TandemPuppetRules.ArmsPart(name) || TandemArms.Shared(name) {
      return 0;
    }
    if wires && StrBeginsWith(name, "a0_002_wa__monowire_whip_") && StrEndsWith(name, "_cableless") {
      return 2;
    }
    let plain = StrBeginsWith(name, "a0_000_") || StrBeginsWith(name, "a0_001_") || Equals(name, "right_arm") || Equals(name, "left_arm") || !StrBeginsWith(name, "a0_");
    if plain || StrContains(name, "holstered") || StrContains(name, "photo_mode") || StrContains(name, "photomode") || StrContains(name, "cableless") {
      return 1;
    }
    return TandemArms.Hand(name) ? 2 : 3;
  }

  // As Kind, of a part on a body: `own` are the holstered
  // parts of its look with a drawn one's name (OwnParts): the monowire's hands,
  // Barghest's gorilla arms. Both showed, one in another (arms-respawn,
  // pair-arms-colours, 2026-12-27).
  public static func KindOn(component: ref<IComponent>, wires: Bool, own: array<wref<IComponent>>) -> Int32 {
    for part in own {
      if part == component {
        return 1;
      }
    }
    return TandemArms.Kind(NameToString(component.GetName()), wires);
  }

  // The parts named as a drawn arm's on a body before any is asked for: its
  // look's own, as the drawn ones come by that ask alone (Other), and another
  // look is another body.
  public static func OwnParts(body: ref<GameObject>) -> array<wref<IComponent>> {
    let own: array<wref<IComponent>>;
    let components = body.GetComponents();
    for component in components {
      if TandemArms.Kind(NameToString(component.GetName()), true) >= 2 {
        ArrayPush(own, component);
      }
    }
    return own;
  }

  // In the files of holstered and of drawn arms alike.
  private static func Shared(name: String) -> Bool {
    return Equals(name, "a0_003_ma__mantisblade_holstered_left4371") || Equals(name, "a0_003_ma__mantisblade_holstered_right4021") || Equals(name, "a0_006_wa__launcher_holstered_right");
  }

  // The forearm and hand of each drawn arm: the mantis blades', the gorilla
  // arms', the monowire's, the launcher's.
  private static func Hand(name: String) -> Bool {
    for end in ["mantisblade_left", "mantisblade_right", "strongarms_l", "strongarms_r", "monowire_whip_l", "monowire_whip_r"] {
      if StrEndsWith(name, end) {
        return true;
      }
    }
    return StrContains(name, "launcher_shells");
  }

  // Is this part drawn: on, and not masked whole by a garment over it?
  private static func Shows(component: ref<IComponent>) -> Bool {
    let mesh = component as entSkinnedMeshComponent;
    return component.IsEnabled() && (!IsDefined(mesh) || mesh.chunkMask != 0ul);
  }

  // The drawn monowire of a woman's V, or of a styled one: its file has the
  // hands without a cable alone (`…_whip_l_cableless`), as the holstered one
  // has; a man's plain one has `a0_002_ma__monowire_whip_l`. Taken for her own,
  // hers was "not there" though on her body (arms-woman, 2026-12-26).
  public static func HasWires(body: ref<GameObject>, components: array<ref<IComponent>>) -> Bool {
    return TandemArms.Number(TandemArms.Drawn(body)) == 3 && TandemArms.BareHands(components);
  }

  public static func BareHands(components: array<ref<IComponent>>) -> Bool {
    for component in components {
      if Equals(NameToString(component.GetName()), "a0_002_ma__monowire_whip_l") {
        return false;
      }
    }
    return true;
  }

  // How many hands of the item's the body shows.
  public static func ItemHands(body: ref<GameObject>, own: array<wref<IComponent>>) -> Int32 {
    let hands = 0;
    let components = body.GetComponents();
    let wires = TandemArms.HasWires(body, components);
    for component in components {
      if TandemArms.KindOn(component, wires, own) == 2 && TandemArms.Shows(component) {
        hands += 1;
      }
    }
    return hands;
  }

  // More of the item's parts on a body than one set of them has: our own V's
  // came with it, over its player's (arms-man, 2026-12-27: each part twice; a
  // brand's monowire hidden as his own, our pale one shown, its cables twice).
  // The hands of a set by their names: the gorilla arms' are two parts each,
  // a brand's launcher has a shell of its own beside the plain one.
  // script logic: counts the names of the game's own files, as Kind sorts them:
  // a check that says what went wrong, nothing a player's game goes by.
  public static func TwoSets(names: array<String>, arms: Int32, wires: Bool) -> Bool {
    let hands = 0;
    let blades = 0;
    let cables = 0;
    for name in names {
      hands += TandemArms.Kind(name, wires) == 2 ? 1 : 0;
      blades += StrEndsWith(name, "mantisblade_left_blade") ? 1 : 0;
      cables += StrEndsWith(name, "monowire_whip_whip1_l") ? 1 : 0;
    }
    return hands > (arms == 2 ? 4 : 2) || blades > 1 || cables > 1;
  }

  // Counted once, half a second after the item's hands came: said, so that a
  // scenario fails on it.
  private static func CheckSets(puppet: ref<TandemPuppet>, body: ref<GameObject>, drawn: TweakDBID) -> Void {
    if puppet.armsSeen != 3 {
      return;
    }
    let names: array<String>;
    let said = "";
    let components = body.GetComponents();
    let wires = TandemArms.HasWires(body, components);
    for component in components {
      let name = NameToString(component.GetName());
      if TandemArms.KindOn(component, wires, puppet.armsOwn) >= 2 {
        ArrayPush(names, name);
        said += " " + name;
      }
    }
    if TandemArms.TwoSets(names, TandemArms.Number(drawn), wires) {
      TandemDegraded.Fallback("look twice", s"player \(puppet.player): two sets of its \(TandemNames.Of(drawn)) on its body:\(said)");
    }
  }

  // What the body has of the item's, for the fallback's line: "none of its
  // parts on the body" (the engine put no mesh there), or each with why it is
  // not seen. (A woman's monowire and launcher showed no hand on a man's
  // game, 2026-12-25, and nothing said which.)
  public static func ItemParts(body: ref<GameObject>, own: array<wref<IComponent>>) -> String {
    let components = body.GetComponents();
    let wires = TandemArms.HasWires(body, components);
    let parts = "";
    for component in components {
      let name = NameToString(component.GetName());
      if TandemArms.KindOn(component, wires, own) >= 2 {
        parts += (Equals(parts, "") ? "" : ", ") + name + (TandemArms.Shows(component) ? "" : component.IsEnabled() ? " masked" : " off");
      }
    }
    return Equals(parts, "") ? "none of its parts on the body" : "its parts: " + parts;
  }

  // The hands an arm cyberware brings: both, the launcher its left alone.
  public static func HandsOf(drawn: TweakDBID) -> Int32 {
    return TandemArms.IsLauncher(drawn) ? 1 : 2;
  }

  public static func IsLauncher(held: TweakDBID) -> Bool {
    if !TDBID.IsValid(held) {
      return false;
    }
    let item = TweakDBInterface.GetItemRecord(held);
    return IsDefined(item) && IsDefined(item.ItemType()) && Equals(item.ItemType().Type(), gamedataItemType.Cyb_Launcher);
  }

  // (test) `test query hands`: where the first partner's puppet has its
  // hands, metres off its feet: "left UP AHEAD ASIDE right UP AHEAD ASIDE"
  // (aside: to its right), "none" without a body.
  public static func HandsAt(system: ref<TandemSystem>) -> String {
    for player in system.PuppetPlayers() {
      let body = system.PuppetOf(player) as ScriptedPuppet;
      if IsDefined(body) {
        let slots = body.GetSlotComponent();
        return s"left \(TandemArms.HandAt(body, slots, n"LeftHand")) right \(TandemArms.HandAt(body, slots, n"RightHand"))";
      }
    }
    return "none";
  }

  private static func HandAt(body: ref<GameObject>, slots: ref<SlotComponent>, slot: CName) -> String {
    let at: WorldTransform; // assigned on every path: read only when GetSlotTransform filled it
    if !IsDefined(slots) || !slots.GetSlotTransform(slot, at) {
      return "? ? ?";
    }
    let off = WorldPosition.ToVector4(WorldTransform.GetWorldPosition(at)) - body.GetWorldPosition();
    let ahead = Vector4.Dot2D(off, body.GetWorldForward());
    let aside = Vector4.Dot2D(off, body.GetWorldRight());
    return s"\(FloatToStringPrec(off.Z, 2)) \(FloatToStringPrec(ahead, 2)) \(FloatToStringPrec(aside, 2))";
  }

  // A puppet's own arms against what its hands hold (PuppetDriving, each
  // tick once dressed): off only while the item's own hands are seen on the
  // body, twice a quarter of a second apart; on again as soon as they are
  // not. An item that shows none in 5 s: its own stay, and it is said.
  public static func Drive(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, body: ref<GameObject>) -> Void {
    if !IsDefined(body) {
      return;
    }
    let drawn = TandemArms.Drawn(body);
    TandemArms.Other(puppet, body as ScriptedPuppet, drawn);
    TandemArms.See(system, puppet, body, drawn);
    TandemArms.Fresh(system, puppet, body);
    TandemArms.Painted(system, puppet, body, drawn);
    let step = TandemPuppetRules.ArmsStep(puppet.armsSeen >= 2 && ArraySize(puppet.armsUnpainted) == 0, puppet.armsHidden, puppet.armsCheckAt, system.Now());
    if step == 0 {
      return;
    }
    let hide = step == 1;
    let parts = hide ? TandemArms.Hide(body, puppet) : TandemArms.ShowAgain(body, puppet);
    TandemArms.Say(puppet, drawn, hide, parts);
    puppet.armsHidden = hide;
    puppet.armsCheckAt = system.Now() + (hide ? 1.0 : 0.25);
  }

  // The engine puts the drawn arms on a body from our own V's customization:
  // ours on a partner of our V's sex, none on the other (research
  // appearance.md §13.517; a woman's monowire and launcher on a man's game,
  // 2026-12-25). A partner's body starts without it (engine/ownlook.hpp), and
  // theirs are asked for as they are drawn, taken off as they are put away. A
  // body of our V's sex that did not ("own look" off) is left to it.
  private static func Other(puppet: ref<TandemPuppet>, body: ref<ScriptedPuppet>, drawn: TweakDBID) -> Void {
    let wanted = TandemArms.Number(drawn);
    let player = GetPlayer(body.GetGame());
    if wanted == puppet.armsPut || !TandemArms.Ready(puppet) || !IsDefined(player) {
      return;
    }
    if wanted != 0 && Equals(body.GetResolvedGenderName(), player.GetResolvedGenderName()) && !TandemNative.HasOwnLook(body) {
      return;
    }
    if wanted != 0 && puppet.armsPut == 0 {
      puppet.armsOwn = TandemArms.OwnParts(body);
    }
    let keys = TandemNative.DrawArms(body, puppet.player, wanted, Equals(body.GetResolvedGenderName(), n"Male"));
    if keys == -2 {
      return;
    }
    puppet.armsPut = wanted;
    TandemNative.Log(s"arms: player \(puppet.player)'s \(TDBID.IsValid(drawn) ? TandemNames.Of(drawn) : "drawn arms") \(wanted == 0 ? "off its body" : "on its body"): \(keys) keys");
  }

  // Drawn arms may be put on: its look is on, its arms not being exchanged.
  private static func Ready(puppet: ref<TandemPuppet>) -> Bool {
    return puppet.bodyOn && !puppet.armsWait;
  }

  // Its look's arms are exchanged (TandemSystem.Redress): the drawn ones off
  // its body until they are, its own seen meanwhile.
  public static func MakeRoom(puppet: ref<TandemPuppet>, body: ref<ScriptedPuppet>) -> Void {
    puppet.armsWait = true;
    if IsDefined(body) && puppet.armsPut != 0 && TandemNative.DrawArms(body, puppet.player, 0, Equals(body.GetResolvedGenderName(), n"Male")) != -2 {
      puppet.armsPut = 0;
      puppet.armsSeen = 0;
      puppet.armsCheckAt = 0.0;
      // None of its parts stays held back, and the next ones are again.
      TandemArmColours.Show(puppet);
      puppet.armsPainted = false;
      TandemNative.Log(s"arms: player \(puppet.player)'s drawn arms off its body for its others");
    }
  }

  // Which of the game's four arm cyberware (core's puppets::DrawnArms).
  public static func Number(drawn: TweakDBID) -> Int32 {
    if !TDBID.IsValid(drawn) {
      return 0;
    }
    let item = TweakDBInterface.GetItemRecord(drawn);
    if !IsDefined(item) || !IsDefined(item.ItemType()) {
      return 0;
    }
    switch item.ItemType().Type() {
      case gamedataItemType.Cyb_MantisBlades:
        return 1;
      case gamedataItemType.Cyb_StrongArms:
        return 2;
      case gamedataItemType.Cyb_NanoWires:
        return 3;
      case gamedataItemType.Cyb_Launcher:
        return 4;
      default:
        return 0;
    }
  }

  private static func Say(puppet: ref<TandemPuppet>, drawn: TweakDBID, hide: Bool, parts: String) -> Void {
    let said = Equals(parts, "") ? "no part changed" : parts;
    if hide && !puppet.armsHidden {
      TandemNative.Log(s"arms: player \(puppet.player)'s own arms hidden, \(TandemNames.Of(drawn)) drawn in its hand: \(said)");
    } else if !hide {
      TandemNative.Log(s"arms: player \(puppet.player)'s own arms shown again: \(said)");
    } else if NotEquals(parts, "") {
      TandemNative.LogDebug(s"arms: player \(puppet.player)'s own arms hidden again: \(parts)");
    }
  }

  // The looks in a row that found every hand of the item's, after this one.
  // Its own arms go at the second (ArmsStep), and come back at a miss.
  public static func Looks(before: Int32, hands: Int32, need: Int32) -> Int32 {
    return hands >= need ? before + 1 : 0;
  }

  // At the first three looks that found its hands: a graph not running yet
  // hears none of the first.
  private static func Tell(puppet: ref<TandemPuppet>, body: ref<GameObject>, drawn: TweakDBID) -> Void {
    if puppet.armsSeen == 1 {
      puppet.armsReach = TandemArms.Reach(body);
    }
    if puppet.armsSeen >= 1 && puppet.armsSeen <= 3 {
      TandemArms.Unfold(puppet, body, drawn);
    }
  }

  // Its mantis blades out: their own graph keeps them folded on a partner's
  // copy though told (Unfold; pair-arms 13:10, 2026-12-24), so the plugin
  // puts their bones out as that graph hands its pose over (core's
  // blades::Unfold). On the item's own component (13:34, 2026-12-24: the
  // body asked first let them go and took them again at every look), then on
  // the body, whose list has the item's meshes.
  private static func Blades(puppet: ref<TandemPuppet>, body: ref<GameObject>, drawn: TweakDBID) -> Void {
    if puppet.armsSeen < 1 || TandemArms.Reach(body) < 0.0 {
      return;
    }
    let item = GameInstance.GetTransactionSystem(body.GetGame()).GetItemInSlot(body, t"AttachmentSlots.WeaponRight");
    puppet.armsBlades = TandemNative.PoseBlades(puppet.player, item) || TandemNative.PoseBlades(puppet.player, body);
    if !puppet.armsBlades && puppet.armsSeen == 3 {
      TandemDegraded.Fallback("arms look", s"player \(puppet.player): the blades of its \(TandemNames.Of(drawn)) were not found: they stay folded");
    }
  }

  // Its gorilla arms' forearms, thicker than an arm, small enough for a sleeve
  // down to the wrist while it wears one (core's tandem/sleeves.hpp): looked at
  // again with the arms, once a second, as a coat may come off.
  private static func Sleeves(puppet: ref<TandemPuppet>, body: ref<GameObject>, drawn: TweakDBID) -> Void {
    if TandemArms.Number(drawn) != 2 || puppet.armsSeen < 1 {
      return;
    }
    let item = GameInstance.GetTransactionSystem(body.GetGame()).GetItemInSlot(body, t"AttachmentSlots.WeaponRight");
    puppet.armsSleeves = TandemNative.PoseSleeves(puppet.player, item, body, puppet.body == 2) || TandemNative.PoseSleeves(puppet.player, body, body, puppet.body == 2);
    if !puppet.armsSleeves && puppet.armsSeen == 3 {
      TandemDegraded.Fallback("arms look", s"player \(puppet.player): the forearms of its \(TandemNames.Of(drawn)) were not found: they may come through a sleeve");
    }
  }

  // The item in its hand is told it is out, as our V's own is by its state
  // machine (HandleWeaponEquip, final.reds): its own graph starts in "Equip"
  // and stays on that clip's first frame without a duration, the blades
  // folded in the forearms (pair-arms 11:28, 2026-12-24; research
  // appearance.md §13.499). "ForceReady" takes it to "Ready", out.
  private static func Unfold(puppet: ref<TandemPuppet>, body: ref<GameObject>, drawn: TweakDBID) -> Void {
    let transactions = GameInstance.GetTransactionSystem(body.GetGame());
    for slot in [t"AttachmentSlots.WeaponRight", t"AttachmentSlots.WeaponLeft"] {
      let item = transactions.GetItemInSlot(body, slot);
      if IsDefined(item) && ItemID.GetTDBID(item.GetItemID()) == drawn {
        let handling = new AnimFeature_EquipUnequipItem();
        handling.itemState = 2;
        handling.itemType = TweakDBInterface.GetItemRecord(drawn).ItemType().AnimFeatureIndex();
        handling.stateTransitionDuration = 0.5;
        AnimationControllerComponent.ApplyFeature(item, n"rightHandItemHandling", handling);
        AnimationControllerComponent.ApplyFeature(item, n"equipUnequipItem", handling);
        AnimationControllerComponent.PushEvent(item, n"ForceReady");
      }
    }
    TandemNative.LogDebug(s"arms: player \(puppet.player)'s \(TandemNames.Of(drawn)) told it is out (blade \(FloatToStringPrec(TandemArms.Reach(body), 2)) m from the wrist)");
  }

  // How far the left mantis blade is from the wrist, by the item's own
  // slots on its bones (metres; -1: no such item): it moves as they unfold.
  public static func Reach(body: ref<GameObject>) -> Float {
    let item = GameInstance.GetTransactionSystem(body.GetGame()).GetItemInSlot(body, t"AttachmentSlots.WeaponRight");
    let slots = IsDefined(item) ? item.FindComponentByName(n"fx_slots") as SlotComponent : null;
    let blade: WorldTransform; // assigned on every path: read only when GetSlotTransform filled it
    let wrist: WorldTransform; // assigned on every path: read only when GetSlotTransform filled it
    if !IsDefined(slots) || !slots.GetSlotTransform(n"mantis_main_L", blade) || !slots.GetSlotTransform(n"L_Light6_RimHand", wrist) {
      return -1.0;
    }
    let from = WorldPosition.ToVector4(WorldTransform.GetWorldPosition(blade));
    let to = WorldPosition.ToVector4(WorldTransform.GetWorldPosition(wrist));
    return Vector4.Distance(from, to);
  }

  // Its look's arms just exchanged on its body (TandemSystem.Redress): the new
  // ones in its own colours as they come, not at the next second's look; the
  // time drawn ones may be held back starts once these are done.
  private static func Fresh(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, body: ref<GameObject>) -> Void {
    if puppet.armsWait {
      puppet.armsHeldAt = system.Now();
    } else if system.Now() < puppet.armsFreshUntil {
      TandemArmColours.Paint(puppet, body, false);
    }
  }

  // A drawn arm of a style is seen in its player's own colours from the start:
  // each part as it comes is off, its own arms on, until the picture of its
  // plates is on it (core's PlatesStep). Each tick until its hands are seen so.
  private static func Painted(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, body: ref<GameObject>, drawn: TweakDBID) -> Void {
    if puppet.armsPainted || !TDBID.IsValid(drawn) {
      return;
    }
    let settled = TandemArmColours.Paint(puppet, body, true);
    let step = TandemPuppetRules.PlatesStep(settled, puppet.armsSeen >= 2, system.Now() - puppet.armsHeldAt);
    if step != 0 {
      TandemArmColours.Show(puppet);
    }
    puppet.armsPainted = step == 2;
  }

  // A look at the drawn item's hands, when due (Drive); another item in its
  // hand, or none, starts over.
  private static func See(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, body: ref<GameObject>, drawn: TweakDBID) -> Void {
    if drawn != puppet.armsDrawn {
      puppet.armsDrawn = drawn;
      puppet.armsDrawnAt = system.Now();
      puppet.armsHeldAt = system.Now();
      puppet.armsSeen = 0;
      puppet.armsCheckAt = 0.0;
      puppet.armsMissing = false;
      puppet.armsPainted = false;
      TandemArmColours.Show(puppet);
      if puppet.armsBlades {
        puppet.armsBlades = false;
        TandemNative.PoseBlades(puppet.player, null);
      }
      if puppet.armsSleeves {
        puppet.armsSleeves = false;
        TandemNative.PoseSleeves(puppet.player, null, null, false);
      }
    }
    if !TDBID.IsValid(drawn) || system.Now() < puppet.armsCheckAt {
      return;
    }
    let hands = TandemArms.ItemHands(body, puppet.armsOwn);
    let need = TandemArms.HandsOf(drawn);
    puppet.armsSeen = TandemArms.Looks(puppet.armsSeen, hands, need);
    TandemArms.Tell(puppet, body, drawn);
    TandemArms.Blades(puppet, body, drawn);
    TandemArms.Sleeves(puppet, body, drawn);
    TandemArms.CheckSets(puppet, body, drawn);
    if puppet.armsSeen < 2 {
      puppet.armsCheckAt = system.Now() + 0.25;
    }
    if puppet.armsSeen > 0 {
      puppet.armsMissing = false;
      puppet.armsDrawnAt = system.Now();
    } else if !puppet.armsMissing && system.Now() - puppet.armsDrawnAt >= 5.0 {
      puppet.armsMissing = true;
      TandemDegraded.Fallback("arms look", s"player \(puppet.player): \(TandemNames.Of(drawn)) in its hand shows \(hands) of its \(need) hands: its own arms stay (\(TandemArms.ItemParts(body, puppet.armsOwn)))");
    }
  }

  // (test) `test query arms`: the first partner's puppet, what it holds and
  // what is there to see of its arms, "none" without a body: "RECORD own N
  // hands N other N blade A B", each the parts shown (their names go to the
  // log), and Reach as its hands came and now.
  public static func Report(system: ref<TandemSystem>) -> String {
    for player in system.PuppetPlayers() {
      let body = system.PuppetOf(player);
      if IsDefined(body) {
        let shown = [0, 0, 0, 0];
        let names = "";
        let components = body.GetComponents();
        let wires = TandemArms.HasWires(body, components);
        let own: array<wref<IComponent>>;
        let puppet = system.PuppetFor(player);
        if IsDefined(puppet) {
          own = puppet.armsOwn;
        }
        for component in components {
          let name = NameToString(component.GetName());
          let kind = TandemArms.KindOn(component, wires, own);
          if (kind > 0 || TandemArms.Shared(name)) && TandemArms.Shows(component) {
            shown[kind] += 1;
            names += s" \(name)";
          }
        }
        TandemNative.Log(s"arms: player \(player)'s parts shown:\(names)");
        let drawn = TandemArms.Drawn(body);
        return s"\(TDBID.IsValid(drawn) ? TandemNames.Of(drawn) : "none") own \(shown[1]) hands \(shown[2]) other \(shown[3]) blade \(FloatToStringPrec(TandemArms.ReachBefore(system, player), 2)) \(FloatToStringPrec(TandemArms.Reach(body), 2))";
      }
    }
    return "none";
  }

  private static func ReachBefore(system: ref<TandemSystem>, player: Uint32) -> Float {
    let puppet = system.PuppetFor(player);
    return IsDefined(puppet) ? puppet.armsReach : -1.0;
  }

  // The body's own arm parts (Kind 1) that are on, switched off and kept in
  // `armsOff`; answers them, "N parts (names)", or "" when none.
  public static func Hide(body: ref<GameObject>, puppet: ref<TandemPuppet>) -> String {
    let names = "";
    let count = 0;
    let components = body.GetComponents();
    let wires = TandemArms.HasWires(body, components);
    for component in components {
      let name = component.GetName();
      if component.IsEnabled() && TandemArms.KindOn(component, wires, puppet.armsOwn) == 1 {
        component.Toggle(false);
        if !ArrayContains(puppet.armsOff, name) {
          ArrayPush(puppet.armsOff, name);
        }
        names += (count == 0 ? "" : ", ") + NameToString(name);
        count += 1;
      }
    }
    return count == 0 ? "" : s"\(count) parts (\(names))";
  }

  // Only the parts Hide switched off, on again (one the look or its clothes
  // had off before stays off); answers them as Hide does.
  public static func ShowAgain(body: ref<GameObject>, puppet: ref<TandemPuppet>) -> String {
    let names = "";
    let count = 0;
    let components = body.GetComponents();
    for component in components {
      let name = component.GetName();
      if !component.IsEnabled() && ArrayContains(puppet.armsOff, name) {
        component.Toggle(true);
        names += (count == 0 ? "" : ", ") + NameToString(name);
        count += 1;
      }
    }
    ArrayClear(puppet.armsOff);
    return count == 0 ? "" : s"\(count) parts (\(names))";
  }
}
