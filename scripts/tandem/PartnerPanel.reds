// A partner's V under the scanner opens the game's quickhack panel with what
// the phone and the call offer for that player (docs/architecture/comms.md,
// "The quickhack panel on a partner"; the user, 2026-12-27). One list and one
// way to run it: PhoneContacts.reds' (Actions, Label, About, Do). An entry has
// no action of the game's behind it, as "Mark target" (Comms.reds): no RAM, no
// upload, no trace, nothing said to their body. The game's own programs are
// never listed on a partner: their V is no NPC to hack.
//
// The game opens the panel with a cyberdeck only (QuickhackModule
// .BaseOpenCheck); without one, the phone.

public abstract class TandemPartnerPanel {
  // The player whose V this is, when the panel is offered on it (0: not a
  // partner's, or not now). Not one who is down or out: revive comes first.
  public static func PlayerFor(body: ref<ScriptedPuppet>) -> Uint32 {
    if !TandemNative.IsStarted() || !IsDefined(body) {
      return 0u;
    }
    let game = body.GetGame();
    let player = TandemCombat.PuppetPlayer(game, body);
    let v = GetPlayer(game);
    if player == 0u || !IsDefined(v) || TandemNative.RemoteLife(player) != 0 {
      return 0u;
    }
    return TandemPartnerPanel.Deck(v) && !QuickhackModule.IsQuickhackBlockedByScene(v) && body.IsActive() ? player : 0u;
  }

  private static func Deck(v: ref<PlayerPuppet>) -> Bool {
    let equipment = GameInstance.GetScriptableSystemsContainer(v.GetGame()).Get(n"EquipmentSystem") as EquipmentSystem;
    return IsDefined(equipment) && EquipmentSystem.IsCyberdeckEquipped(v);
  }

  // The phone's actions, in its order, but Hang up last (as on the call): the
  // panel opens with its first entry chosen, and a press ended the link. In a
  // fight, when the phone is closed, the call alone.
  public static func Actions(all: array<Int32>, linked: Bool, inCombat: Bool) -> array<Int32> {
    let out: array<Int32>;
    if !inCombat {
      for action in all {
        if action != 1 || !linked {
          ArrayPush(out, action);
        }
      }
    }
    if linked || inCombat {
      ArrayPush(out, 1);
    }
    return out;
  }

  // An icon of the game's own for each: what its prompts show for a vendor, a
  // fast travel, a talk, a scan; its map's for a call (the prompts' one names
  // the part `Call` of the same atlas, which has `call`: an empty box).
  public static func IconOf(action: Int32) -> TweakDBID {
    if action == 1 {
      return t"MappinIcons.PhoneCallMappin";
    }
    let part = TweakDBInterface.GetChoiceCaptionIconPartRecord(TandemPartnerPanel.PartOf(action));
    return IsDefined(part) && IsDefined(part.TexturePartID()) ? part.TexturePartID().GetID() : TDBID.None();
  }

  private static func PartOf(action: Int32) -> TweakDBID {
    switch action {
      case 2:
        return t"ChoiceCaptionParts.OpenVendorIcon";
      case 3:
        return t"ChoiceCaptionParts.FastTravelIcon";
      case 4:
        return t"ChoiceCaptionParts.TalkIcon";
      default:
        return t"ChoiceCaptionParts.ScanIcon";
    }
  }

  // The panel's list on a partner's body.
  public static func Fill(wheel: ref<RevealInteractionWheel>, body: ref<GameObject>, player: Uint32) -> Void {
    let v = GetPlayer(body.GetGame());
    let phone = TandemPhoneContacts.Of(body.GetGame());
    if !IsDefined(phone) || !IsDefined(v) {
      return;
    }
    let linked = TandemCommsNative.LinkState(player) == 3;
    let fights = v.IsInCombat();
    if linked && fights {
      // Hang up is not to be the one chosen as the panel opens.
      TandemComms.OfferMarkTarget(wheel);
    }
    let actions = TandemPartnerPanel.Actions(phone.Actions(), linked, fights);
    for action in actions {
      ArrayPush(wheel.commands, TandemPartnerPanel.Entry(phone, body, player, action));
    }
    for command in wheel.commands {
      command.m_actionOwnerName = StringToName(phone.NameOf(player));
    }
    wheel.shouldReveal = ArraySize(wheel.commands) > 0;
  }

  // The list cuts a title at some 26 capitals, and the partner's name stands
  // over it: the panel's own short words, the name in the description.
  public static func TitleOf(phone: ref<TandemPhoneContacts>, player: Uint32, action: Int32) -> String {
    switch action {
      case 3:
        return TandemText.Get("Panel-Join");
      case 4:
        return TandemText.Get("Panel-Invite");
      case 5:
        return TandemText.Get("Panel-Optics");
      default:
        return phone.Label(player, action, false);
    }
  }

  // The phone's own words; its label first where they do not say who.
  public static func AboutOf(phone: ref<TandemPhoneContacts>, player: Uint32, action: Int32) -> String {
    let about = phone.About(player, action, false);
    return action == 5 ? phone.Label(player, action, false) + ". " + about : about;
  }

  private static func Entry(phone: ref<TandemPhoneContacts>, body: ref<GameObject>, player: Uint32, action: Int32) -> ref<QuickhackData> {
    let data = new QuickhackData();
    data.m_tandemPlayer = player;
    data.m_tandemAction = action;
    data.m_actionOwner = body.GetEntityID();
    data.m_title = TandemPartnerPanel.TitleOf(phone, player, action);
    data.m_description = TandemPartnerPanel.AboutOf(phone, player, action);
    data.m_icon = TandemPartnerPanel.IconOf(action);
    data.m_type = gamedataObjectActionType.PuppetQuickHack;
    data.m_actionState = EActionInactivityReson.Ready;
    data.m_isLocked = false;
    data.m_isInstant = true;
    data.m_ICELevelVisible = false;
    return data;
  }

  public static func IsOurs(data: ref<QuickhackData>) -> Bool {
    return IsDefined(data) && data.m_tandemPlayer != 0u;
  }

  // The panel ran it: the scanner off first, by the game's own way (the panel
  // and the slowed time go with it), then the phone's own act on a tick.
  public static func Chosen(game: GameInstance, data: ref<QuickhackData>) -> Void {
    let phone = TandemPhoneContacts.Of(game);
    let v = GetPlayer(game);
    if !IsDefined(phone) || !IsDefined(v) {
      return;
    }
    phone.QueueFromPanel(data.m_tandemPlayer, data.m_tandemAction);
    v.DisableScanningFromInput();
  }

  // What the scanner tells of a partner's V: who it is, in a friend's colour.
  // Their body is an NPC's to the game, which gave it a citizen's name drawn at
  // random, a past of crimes with its bounty, its record's affiliation,
  // abilities and resistances: none of it theirs, so none of it said.
  public static func Tell(game: GameInstance, player: Uint32) -> Bool {
    let defs = GetAllBlackboardDefs().UI_ScannerModules;
    let board = GameInstance.GetBlackboardSystem(game).Get(defs);
    if !IsDefined(board) {
      return false;
    }
    board.SetInt(defs.ObjectType, EnumInt(ScannerObjectType.PUPPET), true);
    let name = new ScannerName();
    name.Set(TandemPartnerPanel.NameOf(player));
    board.SetVariant(defs.ScannerName, ToVariant(name));
    let attitude = new ScannerAttitude();
    attitude.Set(EAIAttitude.AIA_Friendly);
    board.SetVariant(defs.ScannerAttitude, ToVariant(attitude));
    // The skull of an enemy far above our V: said off. Not said at all, the
    // header left it on beside the name (2026-12-27).
    let level = new ScannerLevel();
    level.Set(0);
    level.SetIndicator(false);
    board.SetVariant(defs.ScannerLevel, ToVariant(level));
    return true;
  }

  public static func NameOf(player: Uint32) -> String {
    let name = TandemNative.PlayerName(player);
    return StrLen(name) > 0 ? name : TandemText.Unnamed(player);
  }

  // (test) `test query scanned`: what the scanner's data tab says now.
  public static func Scanned(game: GameInstance) -> String {
    let defs = GetAllBlackboardDefs().UI_ScannerModules;
    let board = GameInstance.GetBlackboardSystem(game).Get(defs);
    let name = FromVariant<ref<ScannerName>>(board.GetVariant(defs.ScannerName));
    let level = FromVariant<ref<ScannerLevel>>(board.GetVariant(defs.ScannerLevel));
    let says = !IsDefined(level) || level.GetIndicator() ? ", a skull" : "";
    if IsDefined(FromVariant<ref<ScannerFaction>>(board.GetVariant(defs.ScannerFaction))) {
      says += ", affiliation";
    }
    if IsDefined(FromVariant<ref<ScannerBountySystem>>(board.GetVariant(defs.ScannerBountySystem))) {
      says += ", crimes";
    }
    if IsDefined(FromVariant<ref<ScannerAbilities>>(board.GetVariant(defs.ScannerAbilities))) {
      says += ", abilities";
    }
    if IsDefined(FromVariant<ref<ScannerResistances>>(board.GetVariant(defs.ScannerResistances))) {
      says += ", resistances";
    }
    if IsDefined(FromVariant<ref<ScannerRarity>>(board.GetVariant(defs.ScannerRarity))) {
      says += ", rarity";
    }
    return (IsDefined(name) ? s"name \(name.GetDisplayName())" : "no name") + (StrLen(says) > 0 ? says : ", nothing else");
  }

  // (test) `phone panel`: what the panel would list on that player's body now,
  // in English.
  public static func Report(system: ref<TandemSystem>, phone: ref<TandemPhoneContacts>, player: Uint32) -> Void {
    let body = system.PuppetOf(player) as ScriptedPuppet;
    let v = GetPlayer(system.GetGameInstance());
    if !IsDefined(body) || !IsDefined(v) || TandemPartnerPanel.PlayerFor(body) != player {
      TandemNative.Log(s"phone: no panel on \(phone.NameOf(player)) now (their body \(IsDefined(body) ? "here" : "not here"), life \(TandemNative.RemoteLife(player)), our cyberdeck \(IsDefined(v) && TandemPartnerPanel.Deck(v)))");
      return;
    }
    let line = "";
    let actions = TandemPartnerPanel.Actions(phone.Actions(), TandemCommsNative.LinkState(player) == 3, v.IsInCombat());
    for action in actions {
      line += (StrLen(line) > 0 ? " | " : "") + phone.Label(player, action, true);
    }
    TandemNative.Log(s"phone: the panel on \(phone.NameOf(player)): \(line)");
  }
}

// An entry of ours: whose V, and which of the phone's actions (0: none).
@addField(QuickhackData)
public let m_tandemPlayer: Uint32;

@addField(QuickhackData)
public let m_tandemAction: Int32;

// A partner's V is a target while the panel is offered on it, and never one of
// the game's own (a puppet once counted as aggressive listed the deck's
// programs).
// job thread safe: it reads (TandemCombat.PuppetPlayer, the player's life as heard, our V's cyberdeck and scene)
@wrapMethod(ScriptedPuppet)
public const func IsQuickHackAble() -> Bool {
  if TandemNative.IsStarted() && TandemCombat.PuppetPlayer(this.GetGame(), this) != 0u {
    return TandemPartnerPanel.PlayerFor(this) != 0u;
  }
  return wrappedMethod();
}

// The body builds the panel's list: ours on a partner's, without the game's.
// Closing (`shouldOpen` false) is the game's own.
// job thread safe: it reads and queues the game's own event, as the game's does
@wrapMethod(ScriptedPuppet)
protected func SendQuickhackCommands(shouldOpen: Bool) {
  if !shouldOpen || !TandemNative.IsStarted() || TandemCombat.PuppetPlayer(this.GetGame(), this) == 0u {
    wrappedMethod(shouldOpen);
    return;
  }
  let wheel = new RevealInteractionWheel();
  wheel.lookAtObject = this;
  let player = TandemPartnerPanel.PlayerFor(this);
  if player != 0u {
    TandemPartnerPanel.Fill(wheel, this, player);
  }
  GameInstance.GetUISystem(this.GetGame()).QueueEvent(wheel);
}

// What the scanner's data tab says of a partner's V (Tell). A real NPC's is the
// game's own.
// job thread safe: it reads (TandemCombat.PuppetPlayer) and writes the scanner's blackboard where the game's own does
@wrapMethod(NPCPuppet)
public const func CompileScannerChunks() -> Bool {
  let player = TandemNative.IsStarted() ? TandemCombat.PuppetPlayer(this.GetGame(), this) : 0u;
  return player != 0u ? TandemPartnerPanel.Tell(this.GetGame(), player) : wrappedMethod();
}

// No bounty is paid for a partner's V, whatever happens to its body here.
@wrapMethod(BountyManager)
public final static func CompleteBounty(target: wref<NPCPuppet>) -> Void {
  if IsDefined(target) && TandemNative.IsStarted() && TandemCombat.PuppetPlayer(target.GetGame(), target) != 0u {
    return;
  }
  wrappedMethod(target);
}

// Ours, chosen: the game's accept animation, then the phone's act. Nothing
// reaches their body, nor any other's.
@wrapMethod(QuickhacksListGameController)
private final func ApplyQuickHack(shouldUseUI: Bool) -> Bool {
  if TandemPartnerPanel.IsOurs(this.m_selectedData) {
    if shouldUseUI {
      this.PlayChoiceAnimation();
    }
    TandemPartnerPanel.Chosen(this.m_gameInstance, this.m_selectedData);
    return true;
  }
  return wrappedMethod(shouldUseUI);
}

// The target hears of the selection to preview its action: ours has none.
@wrapMethod(QuickhacksListGameController)
private final func ApplyQuickhackSelection() {
  if !TandemPartnerPanel.IsOurs(this.m_selectedData) {
    wrappedMethod();
  }
}
