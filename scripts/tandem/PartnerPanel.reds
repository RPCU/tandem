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

  // An icon of the game's own for each: what its prompts show for a call, a
  // vendor, a fast travel, a talk, a scan.
  public static func IconOf(action: Int32) -> TweakDBID {
    let part = TweakDBInterface.GetChoiceCaptionIconPartRecord(TandemPartnerPanel.PartOf(action));
    return IsDefined(part) && IsDefined(part.TexturePartID()) ? part.TexturePartID().GetID() : TDBID.None();
  }

  private static func PartOf(action: Int32) -> TweakDBID {
    switch action {
      case 1:
        return t"ChoiceCaptionParts.PhoneCall";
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

  private static func Entry(phone: ref<TandemPhoneContacts>, body: ref<GameObject>, player: Uint32, action: Int32) -> ref<QuickhackData> {
    let data = new QuickhackData();
    data.m_tandemPlayer = player;
    data.m_tandemAction = action;
    data.m_actionOwner = body.GetEntityID();
    data.m_title = phone.Label(player, action, false);
    data.m_description = phone.About(player, action, false);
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
