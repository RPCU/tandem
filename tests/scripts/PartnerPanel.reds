// The quickhack panel on a partner's V (scripts/tandem/PartnerPanel.reds): the
// phone's list, never the game's programs, and each pick the phone's own act,
// once the scanner is off.

public abstract class VmStubsPartnerPanel {
  // TandemVmSetInt("tradeOff", 1): tandem.ini's trade = off.
  public static func TandemTrade_TradeEnabled() -> Bool {
    return TandemVmGetInt("tradeOff") == 0;
  }
}

public class VmPanelSystem extends VmTandemSystem {
  public let vmPhone: ref<TandemPhoneContacts>;

  public func PhoneContacts() -> ref<TandemPhoneContacts> {
    return this.vmPhone;
  }

  public func PlayerOfPuppet(id: EntityID) -> Uint32 {
    return id == EntityID.FromHash(7002ul) ? 5u : 0u;
  }
}

// The phone, its acts recorded instead of done.
public class VmPanelPhone extends TandemPhoneContacts {
  public let vmDone: String;

  public func Do(player: Uint32, action: Int32) -> Bool {
    this.vmDone += s"\(player):\(action) ";
    return true;
  }
}

@addMethod(PlayerPuppet)
public func VmFights(on: Bool) -> Void {
  this.m_inCombat = on;
}

public class TandemVmTestPartnerPanel {
  // Our V (7001), Rook's (7002, player 5), a stranger (7003).
  private static func Scene() -> ref<VmPanelPhone> {
    VmScene.Reset();
    TandemVmSetInt("started", 1);
    TandemVmSetInt("you", 1);
    TandemVmSetInt("life:5", 0);
    TandemVmSetInt("link:5", 0);
    TandemVmSetInt("tradeOff", 0);
    let at = new Vector4(0.0, 0.0, 0.0, 1.0);
    VmScene.Player(7001ul, at);
    let rook = VmScene.Npc(7002ul, t"Character.Test", at);
    VmScene.Npc(7003ul, t"Character.Test", at);
    let system = new VmPanelSystem();
    TandemVmSet("system:TandemSystem", system);
    system.Puppet(5u, rook);
    VmSession.Join(5u, "Rook");
    let phone = new VmPanelPhone();
    phone.Start(GetGameInstance(), system);
    system.vmPhone = phone;
    return phone;
  }

  private static func Body(hash: Uint64) -> ref<ScriptedPuppet> {
    return GameInstance.FindEntityByID(GetGameInstance(), EntityID.FromHash(hash)) as ScriptedPuppet;
  }

  private static func Listed(actions: array<Int32>) -> String {
    let text = "";
    for action in actions {
      text += s"\(action) ";
    }
    return text;
  }

  public static func TestTheOrder() -> Void {
    let all = [1, 2, 3, 4, 5];
    TandemVmEqualStr(TandemVmTestPartnerPanel.Listed(TandemPartnerPanel.Actions(all, false, false)), "1 2 3 4 5 ", "the phone's");
    TandemVmEqualStr(TandemVmTestPartnerPanel.Listed(TandemPartnerPanel.Actions(all, true, false)), "2 3 4 5 1 ", "linked: Hang up is never the one chosen as it opens");
    TandemVmEqualStr(TandemVmTestPartnerPanel.Listed(TandemPartnerPanel.Actions(all, false, true)), "1 ", "a fight: the call alone");
    TandemVmEqualStr(TandemVmTestPartnerPanel.Listed(TandemPartnerPanel.Actions([1, 3, 4, 5], true, false)), "3 4 5 1 ", "no trade: not listed");
  }

  // Each entry says what the phone's row says, costs nothing and has no
  // action of the game's.
  public static func TestEachEntryIsThePhonesRow() -> Void {
    let phone = TandemVmTestPartnerPanel.Scene();
    let body = TandemVmTestPartnerPanel.Body(7002ul);
    let wheel = new RevealInteractionWheel();
    TandemPartnerPanel.Fill(wheel, body, 5u);
    let actions = phone.Actions();
    TandemVmEqualInt(ArraySize(wheel.commands), ArraySize(actions), "as many as the phone has");
    TandemVmAssert(wheel.shouldReveal, "the panel opens, whatever the deck holds");
    let i = 0;
    while i < ArraySize(wheel.commands) {
      let entry = wheel.commands[i];
      TandemVmAssert(!StrContains(entry.m_title, "Rook") && StrLen(entry.m_title) <= 26, "short, without the name over it: " + entry.m_title);
      TandemVmAssert(StrContains(entry.m_description, phone.About(5u, actions[i], false)), "what it does, as the phone says it");
      TandemVmAssert(TandemPartnerPanel.IsOurs(entry) && !IsDefined(entry.m_action), "ours, no action behind it");
      TandemVmAssert(entry.m_cost == 0 && entry.m_isInstant && !entry.m_isLocked, "free, at once");
      TandemVmEqualStr(NameToString(entry.m_actionOwnerName), "Rook", "whose");
      i += 1;
    }
    TandemVmEqualStr(wheel.commands[0].m_title, "Call", "not linked");
  }

  // The longest name: every title still fits, in both languages, and the
  // description says who for each that is about them.
  public static func TestTheTitlesFit() -> Void {
    let phone = TandemVmTestPartnerPanel.Scene();
    TandemVmSetStr("name:5", "WWWWWWWWWWWWWWWW");
    let states = [0, 1, 2, 3];
    for state in states {
      TandemVmSetInt("link:5", state);
      for action in phone.Actions() {
        let title = TandemPartnerPanel.TitleOf(phone, 5u, action);
        TandemVmAssert(StrLen(title) <= 26, "fits: " + title);
      }
    }
    let keys = ["Panel-Join", "Panel-Invite", "Panel-Optics", "Trade-Prompt", "Phone-Call", "Phone-Answer", "Phone-Cancel", "Phone-HangUp", "Comms-MarkTitle"];
    for key in keys {
      let french = TandemText.FF(true, key, "");
      TandemVmAssert(StrLen(french) <= 26 && !StrContains(french, "{1}"), "fits in French: " + french);
    }
    let named = [3, 4, 5];
    for action in named {
      TandemVmAssert(StrContains(TandemPartnerPanel.AboutOf(phone, 5u, action), "WWWWWWWWWWWWWWWW"), "who: " + TandemPartnerPanel.AboutOf(phone, 5u, action));
    }
    TandemVmAssert(TandemPartnerPanel.IconOf(1) == t"MappinIcons.PhoneCallMappin", "a call's icon that is in the atlas");
  }

  // The scanner tells their name and nothing the game makes up of an NPC;
  // nobody is paid for them.
  public static func TestAScanTellsWhoAlone() -> Void {
    TandemVmTestPartnerPanel.Scene();
    let game = GetGameInstance();
    let rook = TandemVmTestPartnerPanel.Body(7002ul) as NPCPuppet;
    TandemVmAssert(rook.CompileScannerChunks(), "told");
    TandemVmEqualStr(TandemPartnerPanel.Scanned(game), "name Rook, nothing else", "Rook, no skull, no crime, no affiliation, no ability");
    BountyManager.CompleteBounty(rook);
    TandemVmAssert(!rook.GetBounty().m_awarded, "no bounty of theirs");
  }

  // In a fight and linked: Mark target first, then Hang up.
  public static func TestInAFight() -> Void {
    TandemVmTestPartnerPanel.Scene();
    TandemVmSetInt("link:5", 3);
    GetPlayer(GetGameInstance()).VmFights(true);
    let wheel = new RevealInteractionWheel();
    wheel.lookAtObject = TandemVmTestPartnerPanel.Body(7002ul);
    TandemPartnerPanel.Fill(wheel, TandemVmTestPartnerPanel.Body(7002ul), 5u);
    let last = wheel.commands[ArraySize(wheel.commands) - 1];
    TandemVmEqualStr(last.m_title, "Hang up", "the call");
    let i = 0;
    while i < ArraySize(wheel.commands) {
      TandemVmAssert(wheel.commands[i].m_tandemAction < 2, "nothing else of the phone's");
      i += 1;
    }
  }

  // Never on a stranger's body, a partner who is down, nor out of a session.
  public static func TestWhoseBody() -> Void {
    TandemVmTestPartnerPanel.Scene();
    let rook = TandemVmTestPartnerPanel.Body(7002ul);
    TandemVmAssert(TandemPartnerPanel.PlayerFor(TandemVmTestPartnerPanel.Body(7003ul)) == 0u, "an NPC");
    TandemVmAssert(TandemPartnerPanel.PlayerFor(null) == 0u, "nobody");
    TandemVmAssert(TandemCombat.PuppetPlayer(GetGameInstance(), rook) == 5u, "Rook's");
    TandemVmAssert(TandemPartnerPanel.PlayerFor(rook) == 0u, "no cyberdeck: the phone");
    TandemVmAssert(!rook.IsQuickHackAble(), "and none of the game's own programs on a partner");
    TandemVmSetInt("life:5", 1);
    TandemVmAssert(TandemPartnerPanel.PlayerFor(rook) == 0u, "down: revive first");
  }

  // Each pick is the phone's own act, once, when the scanner is off.
  public static func TestAPickWaitsForTheScanner() -> Void {
    let phone = TandemVmTestPartnerPanel.Scene();
    let psm = GetPlayer(GetGameInstance()).GetPlayerStateMachineBlackboard();
    let actions = phone.Actions();
    let wanted = "";
    for action in actions {
      psm.SetInt(GetAllBlackboardDefs().PlayerStateMachine.Vision, 1);
      phone.QueueFromPanel(5u, action);
      phone.Tick();
      TandemVmEqualStr(phone.vmDone, wanted, "not under the scanner");
      psm.SetInt(GetAllBlackboardDefs().PlayerStateMachine.Vision, 0);
      phone.Tick();
      wanted += s"5:\(action) ";
      TandemVmEqualStr(phone.vmDone, wanted, "done as from the phone");
      phone.Tick();
      TandemVmEqualStr(phone.vmDone, wanted, "once");
    }
  }
}
