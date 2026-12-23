// scripts/tandem/Coop.reds' menu outside the game: what TandemCoopMenu
// passes the menu's rules (TandemCoopRules, core/include/tandem/coop_menu.hpp)
// and makes of their answers: the entries it shows, Back's page and cursor,
// the session's status line.

// The rules, as core/src/coop_menu.cpp answers them (Entries records its
// call); the plugin's natives the menu reads answer from the test's state.
public abstract class VmStubsCoopMenu {
  // A recent host's row, as core coopmenu::RecentRow answers it.
  public static func TandemCoopRules_RecentRow(presence: Int32, reach: Int32) -> Int32 {
    if presence == 2 {
      return 1;
    }
    if presence == 1 {
      return 2;
    }
    if presence == 0 || reach == 0 {
      return 3;
    }
    return reach == 1 ? 4 : 0;
  }

  // No recent host by address is probed in these tests.
  public static func TandemNative_AddressReachable(address: String, port: Int32) -> Int32 {
    return -1;
  }

  // The Co-op page from Host, Join, Settings and More, Join from Save, More
  // from Lobby, Settings from Screen, the root from the rest.
  public static func TandemCoopRules_Up(page: Int32) -> Int32 {
    if page == 2 || page == 3 || page == 5 || page == 8 {
      return 1;
    }
    if page == 7 {
      return 5;
    }
    if page == 6 {
      return 8;
    }
    return page == 4 ? 3 : 0;
  }

  // No story quest done in co-op in these tests.
  public static func TandemStory_CarryDoneCount() -> Int32 {
    return 0;
  }

  public static func TandemCoopRules_Entries(page: Int32, problems: Bool, inGame: Bool, inSession: Bool, hosting: Bool, code: Bool, campaign: Bool, fromMenu: Bool, hostKey: Bool, lastV: Bool, saves: Int32, waiting: Bool, done: Bool) -> array<Int32> {
    TandemVmSetStr("entries", s"\(page) \(problems) \(inGame) \(inSession) \(hosting) \(code) \(campaign) \(fromMenu) \(hostKey) \(lastV) \(saves) \(done)");
    let out: array<Int32>;
    if page == 0 {
      ArrayPush(out, 0);
      return out;
    }
    if page == 3 {
      ArrayPush(out, 4);
    } else if page == 6 {
      ArrayPush(out, 26);
    } else if page == 5 {
      if !inSession || hosting {
        ArrayPush(out, 29);
      }
    } else if page == 7 {
    } else if problems {
      ArrayPush(out, 15);
      if page == 1 {
        ArrayPush(out, 13);
      }
    } else if page == 1 {
      if inSession {
        if hosting {
          ArrayPush(out, 10);
        }
        ArrayPush(out, 13);
        ArrayPush(out, 30);
        ArrayPush(out, 11);
      } else {
        if campaign && !inGame {
          ArrayPush(out, 21);
        }
        ArrayPush(out, inGame ? 9 : 2);
        ArrayPush(out, 3);
        if fromMenu && !inGame {
          ArrayPush(out, 8);
        }
        ArrayPush(out, 13);
        ArrayPush(out, 30);
      }
    } else if page == 8 {
      if !inSession {
        ArrayPush(out, 17);
        ArrayPush(out, 25);
        ArrayPush(out, 28);
        // A record waiting for a save that may be gone: set it aside.
        if inGame && waiting {
          ArrayPush(out, 23);
        }
      } else {
        if hosting {
          if code {
            ArrayPush(out, 16);
          }
          ArrayPush(out, 28);
        }
        ArrayPush(out, 18);
      }
      ArrayPush(out, 15);
    } else {
      if page == 4 {
        if hostKey && lastV {
          ArrayPush(out, 22);
        }
        ArrayPush(out, 20);
      }
      if saves > 0 {
        ArrayPush(out, 6);
      }
      ArrayPush(out, 7);
      if page == 2 {
        ArrayPush(out, 19);
      }
    }
    ArrayPush(out, 1);
    return out;
  }

  public static func TandemCoopRules_StatusLine(role: Int32, state: Int32) -> Int32 {
    if role == 1 {
      if state == 0 {
        return 0;
      }
      return state == 5 ? 1 : 2;
    }
    if role == 2 {
      if state == 0 {
        return 3;
      }
      if state == 3 {
        return 4;
      }
      if state == 4 {
        return 5;
      }
      return state == 5 ? 6 : 7;
    }
    return 8;
  }

  // TandemVmSetStr("problem", why): a startup check failed.
  public static func TandemNative_CompatProblems() -> array<String> {
    let problems: array<String>;
    let problem = TandemVmGetStr("problem");
    if StrLen(problem) > 0 {
      ArrayPush(problems, problem);
    }
    return problems;
  }

  // The relay's word on a code: TandemVmSetStr("codeState", N), -1 until
  // it answers.
  public static func TandemNative_CheckCode(code: String) -> Void {
    TandemVmSetStr("checked", code);
  }

  public static func TandemNative_CodeState(code: String) -> Int32 {
    let said = TandemVmGetStr("codeState");
    return StrLen(said) > 0 && Equals(code, TandemVmGetStr("checked")) ? StringToInt(said) : -1;
  }

  // As core coopmenu::JoinStep.
  public static func TandemCoopRules_JoinStep(state: Int32, waited: Float) -> Int32 {
    if state == 0 {
      return 2;
    }
    return state < 0 && waited < 4.0 ? 0 : 1;
  }

  // TandemVmSetStr("clipboard", code): a code a friend sent, copied.
  public static func TandemNative_CopiedCode() -> String {
    return TandemVmGetStr("clipboard");
  }

  public static func TandemNative_CopyCode(code: String) -> Bool {
    TandemVmSetStr("copied", code);
    return StrLen(code) > 0;
  }

  public static func TandemNative_RelayCodeKept() -> Bool {
    return false;
  }

  public static func TandemNative_RelayCheck() -> String {
    return "";
  }

  public static func TandemNative_RelayDirect() -> Int32 {
    return 0;
  }

  public static func TandemNative_CompatWarnings() -> array<String> {
    let none: array<String>;
    return none;
  }

  public static func TandemDegraded_Entries() -> array<TandemDegradedEntry> {
    let none: array<TandemDegradedEntry>;
    return none;
  }

  public static func TandemNative_RecorderOn() -> Bool {
    return false;
  }

  // TandemVmSetStr("relayCode", code): the relay gave us a join code.
  public static func TandemNative_RelayCode() -> String {
    return TandemVmGetStr("relayCode");
  }

  // TandemVmSetStr("presence:ID", N); -1 while the relay has not said.
  public static func TandemNative_HostPresenceOf(id: String) -> Int32 {
    let said = TandemVmGetStr("presence:" + id);
    return StrLen(said) > 0 ? StringToInt(said) : -1;
  }

  public static func TandemNative_QueryPresence() -> Void {
    TandemVmSetInt("queried", TandemVmGetInt("queried") + 1);
  }

  // The public sessions (plugin/src/lobby_natives.cpp): VmCoopMenu.Listed
  // adds one; TandemVmSetInt("lobbyRelay", 1): a relay configured,
  // ("lobbyListed", N): our own session's state on it.
  public static func TandemLobby_HasRelay() -> Bool {
    return TandemVmGetInt("lobbyRelay") != 0;
  }

  public static func TandemLobby_Refresh() -> Bool {
    TandemVmSetInt("lobbyAsked", TandemVmGetInt("lobbyAsked") + 1);
    return true;
  }

  public static func TandemLobby_Busy() -> Bool {
    return false;
  }

  public static func TandemLobby_Generation() -> Int32 {
    return TandemVmGetInt("lobbyAsked");
  }

  public static func TandemLobby_Failed() -> Bool {
    return false;
  }

  public static func TandemLobby_Count() -> Int32 {
    return ArraySize(VmCoopMenu.Get().listed);
  }

  public static func TandemLobby_Code(index: Int32) -> String {
    return VmCoopMenu.Get().listed[index].code;
  }

  public static func TandemLobby_Name(index: Int32) -> String {
    return VmCoopMenu.Get().listed[index].name;
  }

  public static func TandemLobby_Players(index: Int32) -> Int32 {
    return VmCoopMenu.Get().listed[index].players;
  }

  public static func TandemLobby_Most(index: Int32) -> Int32 {
    return 4;
  }

  public static func TandemLobby_Region(index: Int32) -> String {
    return "eu";
  }

  public static func TandemLobby_Fit(index: Int32) -> Int32 {
    return VmCoopMenu.Get().listed[index].fit;
  }

  public static func TandemLobby_Theirs(index: Int32) -> String {
    return "0.3.0";
  }

  public static func TandemLobby_Listed() -> Int32 {
    return TandemVmGetInt("lobbyListed");
  }

  public static func TandemCampaignNative_CampaignSave() -> TandemSave {
    return VmCoopMenu.Get().campaign;
  }

  // The V a host was last joined with (VmCoopMenu.LastV), asked by its key.
  public static func TandemCampaignNative_LastV(host: String) -> TandemSave {
    TandemVmSetStr("lastVOf", host);
    let menu = VmCoopMenu.Get();
    let none: TandemSave;
    none.index = -1;
    return Equals(host, menu.lastHost) && StrLen(host) > 0 ? menu.last : none;
  }
}

public struct VmListed {
  public let code: String;
  public let name: String;
  public let players: Int32;
  public let fit: Int32;
}

public class VmCoopMenu {
  public let listed: array<VmListed>;
  public let campaign: TandemSave;
  public let last: TandemSave;
  public let lastHost: String;

  public static func Get() -> ref<VmCoopMenu> {
    let menu = TandemVmGet("coopMenu") as VmCoopMenu;
    if !IsDefined(menu) {
      menu = new VmCoopMenu();
      menu.campaign.index = -1;
      menu.last.index = -1;
      TandemVmSet("coopMenu", menu);
    }
    return menu;
  }

  // The co-op campaign played last: its save's index.
  public static func Campaign(index: Int32) -> Void {
    VmCoopMenu.Get().campaign.index = index;
  }

  // The V this host (by its key) was last joined with.
  public static func LastV(host: String, index: Int32, level: Int32, location: String) -> Void {
    let menu = VmCoopMenu.Get();
    menu.lastHost = host;
    menu.last.index = index;
    menu.last.level = level;
    menu.last.location = location;
  }

  // A public session as the lobby list has it (fit: lobby::Fit).
  public static func Listed(code: String, name: String, players: Int32, fit: Int32) -> Void {
    let row = new VmListed(code, name, players, fit);
    ArrayPush(VmCoopMenu.Get().listed, row);
  }

  // A recent host as RecentHosts lists it (VmCoop's).
  public static func Recent(name: String, address: String, code: String, key: String, hostId: String) -> Void {
    let host: TandemHost;
    host.name = name;
    host.address = address;
    host.port = StrLen(address) > 0 ? 7777 : 0;
    host.code = code;
    host.key = key;
    host.hostId = hostId;
    ArrayPush(VmCoop.Get().recent, host);
  }

  public static func Menu(page: TandemCoopPage, inGame: Bool) -> ref<TandemCoopMenu> {
    let menu = new TandemCoopMenu();
    menu.page = page;
    menu.inGame = inGame;
    return menu;
  }

  // Each item by its text's key, else its label (data or vanilla's).
  public static func Keys(menu: ref<TandemCoopMenu>) -> String {
    let text = "";
    let items = menu.items;
    for item in items {
      text += " " + (StrLen(item.key) > 0 ? item.key : item.label);
    }
    return text;
  }

  // Each item's action (TandemCoopAction's numbers).
  public static func Actions(menu: ref<TandemCoopMenu>) -> String {
    let text = "";
    let items = menu.items;
    for item in items {
      text += s" \(EnumInt(item.coop))";
    }
    return text;
  }

  public static func Lines() -> String {
    let text = "";
    let lines = TandemCoop.StatusLines(true);
    for line in lines {
      text += "|" + line;
    }
    return text;
  }
}

public class TandemVmTestCoopMenu {
  // The root page: only our entry. The main menu's Co-op page: host, join,
  // the settings, More options, Back; the campaign played last first, Solo
  // once a session was chosen in the menu.
  public static func TestRootAndCoop() -> Void {
    let menu = VmCoopMenu.Menu(TandemCoopPage.Root, false);
    menu.Build(0, false);
    TandemVmEqualStr(VmCoopMenu.Keys(menu), " Menu-Coop", "the root: our entry");
    TandemVmEqualStr(VmCoopMenu.Actions(menu), " 0", "OpenCoop");
    menu.page = TandemCoopPage.Coop;
    menu.Build(0, false);
    TandemVmEqualStr(TandemVmGetStr("entries"), "1 false false false false false false false false false 0 false", "the main menu, nothing chosen");
    TandemVmEqualStr(VmCoopMenu.Keys(menu), " Menu-Host Menu-Join Menu-Settings Menu-More Menu-Back", "the Co-op page");
    TandemVmEqualStr(VmCoopMenu.Actions(menu), " 2 3 13 30 1", "their actions");
    VmCoopMenu.Campaign(2);
    let session = VmSession.Get();
    session.status.fromMenu = true;
    menu.Build(3, false);
    TandemVmEqualStr(TandemVmGetStr("entries"), "1 false false false false false true true false false 3 false", "a campaign known, chosen in the menu");
    TandemVmEqualStr(VmCoopMenu.Keys(menu), " Menu-ContinueCampaign Menu-Host Menu-Join Menu-Solo Menu-Settings Menu-More Menu-Back", "the campaign first, Solo");
    TandemVmEqualStr(VmCoopMenu.Actions(menu), " 21 2 3 8 13 30 1", "their actions");
    menu.page = TandemCoopPage.More;
    menu.Build(3, false);
    TandemVmEqualStr(VmCoopMenu.Keys(menu), " Menu-JoinAddress Menu-Lobby Menu-PublicOff Menu-Report Menu-Back", "More options");
    TandemVmEqualInt(EnumInt(menu.Up()), 1, "Back: the Co-op page");
  }

  // The pause menu: host or join this game; in a session, the session's
  // (the host's invite and, with a relay code, another code).
  public static func TestPauseMenu() -> Void {
    let menu = VmCoopMenu.Menu(TandemCoopPage.Coop, true);
    menu.Build(0, false);
    TandemVmEqualStr(VmCoopMenu.Keys(menu), " Menu-HostNow Menu-Join Menu-Settings Menu-More Menu-Back", "no session");
    VmSession.Status(1, 3);
    TandemVmSetStr("relayCode", "K7Q-2M9");
    menu.Build(0, true);
    TandemVmEqualStr(TandemVmGetStr("entries"), "1 false true true true true false false false false 0 false", "hosting, a code");
    TandemVmEqualStr(VmCoopMenu.Keys(menu), " Menu-CopyCode Menu-Settings Menu-More Menu-Leave Menu-Back", "the host's");
    TandemVmEqualStr(VmCoopMenu.Actions(menu), " 10 13 30 11 1", "their actions");
    menu.page = TandemCoopPage.More;
    menu.Build(0, true);
    TandemVmEqualStr(VmCoopMenu.Keys(menu), " Menu-NewCode Menu-PublicOff Menu-Mods Menu-Report Menu-Back", "the host's other options");
    TandemVmSetStr("relayCode", "");
    menu.Build(0, true);
    TandemVmEqualStr(VmCoopMenu.Keys(menu), " Menu-PublicOff Menu-Mods Menu-Report Menu-Back", "no code: no new code");
    menu.page = TandemCoopPage.Coop;
    VmSession.Status(2, 3);
    menu.Build(0, true);
    TandemVmEqualStr(VmCoopMenu.Keys(menu), " Menu-Settings Menu-More Menu-Leave Menu-Back", "a guest's");
  }

  // Co-op off: the report only.
  public static func TestProblems() -> Void {
    TandemVmSetStr("problem", "game version 2.21");
    let menu = VmCoopMenu.Menu(TandemCoopPage.Coop, false);
    menu.Build(2, false);
    TandemVmEqualStr(TandemVmGetStr("entries"), "1 true false false false false false false false false 2 false", "problems passed");
    TandemVmEqualStr(VmCoopMenu.Keys(menu), " Menu-Report Menu-Settings Menu-Back", "the report only");
    TandemVmEqualInt(menu.Offered(), -1, "nothing offered");
  }

  // The Join page: the recent hosts by address, by code, by their state on
  // the relay, then a code to type and Back.
  public static func TestJoinPage() -> Void {
    VmCoopMenu.Recent("Judy", "198.51.100.7", "", "198.51.100.7:7777", "");
    VmCoopMenu.Recent("Panam", "", "K7Q-2M9", "name:Panam", "");
    VmCoopMenu.Recent("Kerry", "", "", "id:abc", "abc");
    VmCoopMenu.Recent("River", "", "", "id:def", "def");
    TandemVmSetStr("presence:abc", "2");
    TandemVmSetStr("presence:def", "0");
    let menu = VmCoopMenu.Menu(TandemCoopPage.Join, false);
    menu.Build(0, false);
    TandemVmEqualStr(VmCoopMenu.Keys(menu), " Judy Panam (join code) Kerry (online: join) River (offline) Menu-EnterCode Menu-Back", "the hosts, then the code");
    TandemVmEqualStr(VmCoopMenu.Actions(menu), " 5 5 5 5 4 1", "JoinRecent, EnterAddress, Back");
    let items = menu.items;
    TandemVmEqualStr(items[0].target, "198.51.100.7:7777", "by address: its address");
    TandemVmEqualStr(items[1].target, "", "by code: no address");
    TandemVmEqualStr(items[1].code, "K7Q-2M9", "its last code");
    TandemVmEqualStr(items[1].hostKey, "name:Panam", "its key");
    TandemVmEqualStr(items[2].hostId, "abc", "its host ID");
    TandemVmEqualInt(items[2].presence, 2, "joinable");
    TandemVmEqualInt(items[0].presence, -1, "no ID: not known");
    TandemVmEqualInt(TandemVmGetInt("queried"), 0, "a build asks the relay nothing");
    // A code copied while the page is open: offered first, at the menu's
    // next tick (Offered); our own game's is not.
    TandemVmEqualInt(menu.Offered(), menu.builtOffer, "nothing new");
    TandemVmSetStr("clipboard", "K7Q-2M9");
    TandemVmAssert(menu.Offered() != menu.builtOffer, "a code copied since: built again");
    menu.Build(0, false);
    TandemVmEqualInt(menu.Offered(), menu.builtOffer, "once");
    items = menu.items;
    TandemVmEqualStr(items[0].label, "Join with K7Q-2M9 (copied)", "the copied code first");
    TandemVmEqualStr(items[0].code, "K7Q-2M9", "joined with it");
    TandemVmEqualInt(EnumInt(items[0].coop), 31, "JoinCopied");
    TandemVmSetStr("relayCode", "K7Q-2M9");
    menu.Build(0, false);
    TandemVmEqualStr(VmCoopMenu.Actions(menu), " 5 5 5 5 4 1", "our own code is not offered");
    TandemVmSetStr("relayCode", "");
    TandemVmSetStr("clipboard", "");
    // More hosts than the screen takes: the latest six.
    VmCoopMenu.Recent("Alt", "", "A", "name:Alt", "");
    VmCoopMenu.Recent("Rogue", "", "B", "name:Rogue", "");
    VmCoopMenu.Recent("Claire", "", "C", "name:Claire", "");
    menu.Build(0, false);
    TandemVmEqualStr(VmCoopMenu.Actions(menu), " 5 5 5 5 5 5 4 1", "six hosts at most");
  }

  // The V to play: this host's last first (its words filled), a new one,
  // Continue with saves, the game's own load list.
  public static func TestSavePage() -> Void {
    VmCoopMenu.LastV("name:Judy", 3, 12, "Watson");
    let menu = VmCoopMenu.Menu(TandemCoopPage.Save, false);
    menu.hostKey = "name:Judy";
    menu.Build(2, false);
    TandemVmEqualStr(TandemVmGetStr("lastVOf"), "name:Judy", "asked by the host's key");
    TandemVmEqualStr(TandemVmGetStr("entries"), "4 false false false false false false false true true 2 false", "a known host, its V known");
    TandemVmEqualStr(VmCoopMenu.Keys(menu), " Menu-LastV Menu-NewV UI-ScriptExports-Continue0 UI-ScriptExports-LoadGame0 Menu-Back", "the last V first");
    TandemVmEqualStr(VmCoopMenu.Actions(menu), " 22 20 6 7 1", "their actions");
    let items = menu.items;
    TandemVmEqualStr(items[0].label, "Your V from last time (level 12, Watson)", "its level and place");
    TandemVmEqualInt(menu.Offered(), 3, "its save offered");
    menu.hostKey = "";
    menu.Build(0, false);
    TandemVmEqualStr(VmCoopMenu.Keys(menu), " Menu-NewV UI-ScriptExports-LoadGame0 Menu-Back", "a code typed afresh, no saves");
    menu.page = TandemCoopPage.Host;
    menu.Build(1, false);
    TandemVmEqualStr(VmCoopMenu.Keys(menu), " UI-ScriptExports-Continue0 UI-ScriptExports-LoadGame0 Menu-NewHost Menu-Back", "the Host page");
  }

  // Public sessions: each listed one a row joined by its code, those that
  // cannot be joined greyed with why; Refresh, Back. Opened, the page asks
  // the relays; the switch says the host's choice.
  public static func TestLobbyPage() -> Void {
    TandemVmSetInt("lobbyRelay", 1);
    VmCoopMenu.Listed("K7Q2M9A", "Judy", 2, 0);
    VmCoopMenu.Listed("P4N4M7B", "Panam", 4, 1);
    VmCoopMenu.Listed("R1V3R5C", "River", 1, 2);
    let menu = VmCoopMenu.Menu(TandemCoopPage.Coop, false);
    menu.Build(0, false);
    TandemVmEqualInt(TandemVmGetInt("lobbyAsked"), 0, "the Co-op page asks the relays nothing");
    menu.page = TandemCoopPage.Lobby;
    menu.Build(0, false);
    TandemVmEqualStr(VmCoopMenu.Actions(menu), " 27 27 27 26 1", "LobbyJoin each, LobbyRefresh, Back");
    TandemVmEqualStr(VmCoopMenu.Keys(menu), " Judy: 2/4 players, eu Panam: 4/4 players, eu (full) River: 1/4 players, eu (another tandem version, 0.3.0) Menu-LobbyRefresh Menu-Back", "the sessions, then Refresh");
    let items = menu.items;
    TandemVmEqualStr(items[0].code, "K7Q2M9A", "joined by its code");
    TandemVmEqualStr(items[0].target, "", "no address");
    TandemVmEqualStr(items[0].why, "", "joinable");
    TandemVmEqualStr(items[1].why, "full", "full: why");
    TandemVmEqualStr(items[2].why, "another tandem version, 0.3.0", "another version: why");
    TandemVmEqualInt(EnumInt(menu.Up()), 8, "Back: More options");
    TandemVmSetStr("setting:lobby", "public");
    menu.page = TandemCoopPage.More;
    menu.Build(0, false);
    TandemVmAssert(StrContains(VmCoopMenu.Keys(menu), "Menu-PublicOn"), "public: the switch says so");
  }

  // Back leads up a page (Up), the cursor on its first row; the Join list
  // opened asks the relay about its hosts.
  public static func TestUp() -> Void {
    let menu = VmCoopMenu.Menu(TandemCoopPage.Host, false);
    TandemVmEqualInt(EnumInt(menu.Up()), 1, "Host: Co-op");
    menu.page = TandemCoopPage.Join;
    TandemVmEqualInt(EnumInt(menu.Up()), 1, "Join: Co-op");
    menu.page = TandemCoopPage.Settings;
    TandemVmEqualInt(EnumInt(menu.Up()), 1, "Settings: Co-op");
    menu.page = TandemCoopPage.Coop;
    TandemVmEqualInt(EnumInt(menu.Up()), 0, "Co-op: the root");
    menu.page = TandemCoopPage.Root;
    TandemVmEqualInt(EnumInt(menu.Up()), 0, "the root stays");
    menu.page = TandemCoopPage.Save;
    menu.cursor = 3;
    TandemVmAssert(!menu.DeferUp(menu), "no panel to wait on: at once");
    TandemVmAssert(menu.TakeSwitch(), "a switch asked");
    TandemVmEqualInt(EnumInt(menu.page), 3, "Save: Join");
    TandemVmEqualInt(menu.cursor, 0, "the first row");
    TandemVmEqualInt(TandemVmGetInt("queried"), 1, "the Join list asks the relay");
    TandemVmAssert(!menu.TakeSwitch(), "taken once");
    menu.DeferUp(menu);
    menu.TakeSwitch();
    TandemVmEqualInt(EnumInt(menu.page), 1, "Join: Co-op");
    TandemVmEqualInt(TandemVmGetInt("queried"), 1, "leaving it asks nothing");
  }

  // A code is asked of the relay before anything loads: looked for, found,
  // or said to be no game's, once; an address is not asked.
  public static func TestAskedCode() -> Void {
    TandemVmSetStr("setting:relay", "relay.example.org:27460");
    let menu = VmCoopMenu.Menu(TandemCoopPage.Save, false);
    menu.target = "k7q-2m9";
    menu.Ask("k7q-2m9", false);
    TandemVmEqualStr(TandemVmGetStr("checked"), "k7q-2m9", "asked");
    TandemVmEqualInt(menu.AskedStep(), 0, "no answer yet");
    TandemVmEqualStr(menu.AskedLine(), "Looking for the game with code K7Q-2M9…", "said");
    TandemVmSetStr("codeState", "1");
    TandemVmEqualInt(menu.AskedStep(), 1, "a game has it");
    TandemVmEqualStr(menu.AskedLine(), "Found their game: pick your V to join it", "said");
    TandemVmEqualInt(menu.AskedStep(), 0, "told once");
    TandemVmSetStr("codeState", "0");
    menu.Ask("K7Q-2N9", false);
    TandemVmEqualInt(menu.AskedStep(), 2, "no game has it");
    TandemVmAssert(StrContains(menu.CodePrompt(), "No game has the code K7Q-2N9"), "the popup says it");
    TandemVmAssert(!StrContains(menu.CodePrompt(), "No game has"), "once");
    TandemVmSetStr("codeState", "");
    menu.Ask("K7Q-2M9", false);
    let ticks = 0;
    while menu.AskedStep() == 0 && ticks < 20 {
      ticks += 1;
    }
    TandemVmAssert(ticks > 4 && ticks < 10, "a relay that says nothing holds nobody");
    menu.Ask("198.51.100.7:7777", false);
    TandemVmEqualStr(menu.asked, "", "an address is not asked");
    TandemVmSetStr("setting:relay", "");
    menu.Ask("K7Q-2M9", false);
    TandemVmEqualStr(menu.asked, "", "no relay: refused where it always was");
  }

  // The status line: each kind the rule answers in its words, the target by
  // code, by a recent host's name or by address.
  public static func TestStatusLines() -> Void {
    TandemVmEqualStr(VmCoopMenu.Lines(), "|Not in a session", "no session");
    let session = VmSession.Get();
    session.status.port = 7777;
    VmSession.Status(1, 0);
    TandemVmEqualStr(VmCoopMenu.Lines(), "|Your game opens to friends when it loads", "hosting at load");
    VmSession.Status(1, 2);
    TandemVmSetStr("relayCode", "K7Q-2M9");
    let plain = TandemCoop.StatusLines(true);
    TandemVmEqualStr(plain[0], "Your game is open to friends", "hosting: no port");
    TandemVmEqualStr(plain[2], "Seen by someone else? More options, New join code gives another", "how to change it");
    TandemVmEqualStr(plain[1], "Your friends type this code in Co-op, Join a game", "what the code is for");
    let details = TandemCoop.StatusLines(true, true);
    TandemVmEqualStr(details[0], "Hosting on port 7777", "More options: the port");
    TandemVmEqualStr(details[1], "Join code: K7Q-2M9", "and the code");
    TandemVmSetStr("relayCode", "");
    VmSession.Status(1, 5);
    session.status.detail = "port in use";
    TandemVmEqualStr(VmCoopMenu.Lines(), "|Could not host: port in use", "hosting failed");
    session.status.address = "198.51.100.7";
    session.status.detail = "timeout";
    VmSession.Status(2, 2);
    TandemVmEqualStr(VmCoopMenu.Lines(), "|Joining 198.51.100.7:7777…", "by address");
    VmSession.Status(2, 4);
    TandemVmEqualStr(VmCoopMenu.Lines(), "|198.51.100.7:7777 does not answer yet: timeout. Trying again…", "retrying");
    session.status.joinCode = "K7Q-2M9";
    VmSession.Status(2, 0);
    TandemVmEqualStr(VmCoopMenu.Lines(), "|You join code K7Q-2M9 when your game loads", "by code, at load");
    VmCoopMenu.Recent("Judy", "", "", "id:abc", "abc");
    session.status.hostId = "abc";
    VmSession.Status(2, 5);
    TandemVmEqualStr(VmCoopMenu.Lines(), "|Could not join Judy", "by host ID: its name");
  }
}

// The settings pages (scripts/tandem/Settings.reds): the rows each player
// has, a preset over the rules it stands for, what the description says.

// The rules, as core/src/difficulty.cpp answers them.
public abstract class VmStubsDifficulty {
  public static func TandemCoopRules_DifficultyOf(enemyScaling: Bool, enemyHealth: Float, stealth: Bool, levelGap: Int32) -> Int32 {
    let enemies = VmStubsDifficulty.TandemCoopRules_EnemiesOf(enemyScaling, enemyHealth);
    if enemies == 1 && !stealth && levelGap == 5 {
      return 0;
    }
    if enemies == 2 && stealth && levelGap == 8 {
      return 1;
    }
    return enemies == 3 && stealth && levelGap == 12 ? 2 : 3;
  }

  public static func TandemCoopRules_DifficultyValue(preset: Int32, key: String) -> String {
    if Equals(key, "stealth_scaling") {
      return preset == 0 ? "off" : "on";
    }
    if Equals(key, "level_gap") {
      return preset == 0 ? "5" : (preset == 1 ? "8" : "12");
    }
    return VmStubsDifficulty.TandemCoopRules_EnemiesValue(preset + 1, key);
  }

  public static func TandemCoopRules_EnemiesOf(enemyScaling: Bool, enemyHealth: Float) -> Int32 {
    if !enemyScaling {
      return 0;
    }
    if AbsF(enemyHealth - 0.3) < 0.005 {
      return 1;
    }
    if AbsF(enemyHealth - 0.6) < 0.005 {
      return 2;
    }
    return AbsF(enemyHealth - 1.0) < 0.005 ? 3 : 4;
  }

  public static func TandemCoopRules_EnemiesValue(enemies: Int32, key: String) -> String {
    if Equals(key, "enemy_scaling") {
      return enemies == 0 ? "off" : "on";
    }
    if Equals(key, "enemy_scaling_health") && enemies > 0 {
      return enemies == 1 ? "0.3" : (enemies == 2 ? "0.6" : "1.0");
    }
    return "";
  }

  public static func TandemNative_SetSetting(key: String, value: String) -> Bool {
    TandemVmSetStr("setting:" + key, value);
    TandemVmSetInt("settingsWritten", TandemVmGetInt("settingsWritten") + 1);
    return true;
  }

  // TandemVmSetInt("started", 1): a session runs, or a join does.
  public static func TandemNative_IsStarted() -> Bool {
    return TandemVmGetInt("started") != 0;
  }

  public static func TandemFight_FriendlyFire() -> Bool {
    return TandemVmGetInt("hostsFire") != 0;
  }

  public static func TandemFight_LevelGap() -> Int32 {
    return TandemVmGetInt("hostsGap");
  }

  public static func TandemProgress_StealthScaling() -> Bool {
    return TandemVmGetInt("hostsStealth") != 0;
  }
}

public class TandemVmTestCoopSettings {
  private static func Defaults() -> Void {
    TandemVmSetStr("setting:enemy_scaling", "on");
    TandemVmSetStr("setting:enemy_scaling_health", "0.60");
    TandemVmSetStr("setting:stealth_scaling", "on");
    TandemVmSetStr("setting:level_gap", "8");
    TandemVmSetStr("setting:friendly_fire", "off");
    TandemVmSetStr("setting:campaign", "open");
    TandemVmSetStr("setting:name", "Judy");
    TandemVmSetStr("setting:notices", "all");
    TandemVmSetStr("setting:markers", "on");
    TandemVmSetStr("setting:nameplates", "near");
    TandemVmSetStr("setting:party_hud", "on");
  }

  // Untouched, the page reads Normal, each row its recommended value; its
  // rows and Back fit the screen (8 at most).
  public static func TestHostsPage() -> Void {
    TandemVmTestCoopSettings.Defaults();
    let menu = VmCoopMenu.Menu(TandemCoopPage.Settings, false);
    menu.Build(0, false);
    TandemVmEqualStr(VmCoopMenu.Keys(menu), " Difficulty: normal Enemies: tougher Stealth: harder Weaker Vs: helped Friendly fire: off Friends may join: any time Menu-Screen Menu-Back", "the host's rows, then Name and screen");
    TandemVmAssert(ArraySize(menu.items) <= 8, "the page fits the screen");
    TandemVmEqualStr(TandemSettings.Note("difficulty", false), "Recommended", "normal is recommended");
    menu.page = TandemCoopPage.Screen;
    menu.Build(0, false);
    TandemVmEqualStr(VmCoopMenu.Keys(menu), " Name: Judy Notices: all Markers: on Names: near Party list: on Menu-Back", "one's own");
    TandemVmEqualInt(EnumInt(menu.Up()), 5, "Back: the settings page");
  }

  // A player from 0.4.0: opening the pages writes nothing, and what they had
  // set by hand reads "custom", still theirs.
  public static func TestOldSettingsKept() -> Void {
    TandemVmTestCoopSettings.Defaults();
    TandemVmSetStr("setting:enemy_scaling_health", "1.40");
    TandemVmSetStr("setting:level_gap", "10");
    let menu = VmCoopMenu.Menu(TandemCoopPage.Settings, false);
    menu.Build(0, false);
    menu.page = TandemCoopPage.Screen;
    menu.Build(0, false);
    TandemVmEqualInt(TandemVmGetInt("settingsWritten"), 0, "nothing written");
    TandemVmEqualStr(TandemSettings.Label("difficulty"), "Difficulty: custom", "a mix");
    TandemVmEqualStr(TandemSettings.Label("enemies"), "Enemies: custom", "their health");
    TandemVmEqualStr(TandemSettings.Label("level_gap"), "Weaker Vs: custom", "their gap");
    TandemVmAssert(TandemSettings.Set("stealth_scaling", "off"), "another row changed");
    TandemVmEqualInt(TandemVmGetInt("settingsWritten"), 1, "that one alone");
    TandemVmEqualStr(TandemVmGetStr("setting:enemy_scaling_health"), "1.40", "theirs stays");
    TandemVmEqualStr(TandemVmGetStr("setting:level_gap"), "10", "and theirs");
  }

  // A step of Difficulty sets its three rows; one of them changed makes it
  // the player's own mix, from which it goes back to the recommended one.
  public static func TestDifficulty() -> Void {
    TandemVmTestCoopSettings.Defaults();
    TandemVmEqualStr(TandemSettings.Next("difficulty"), "hard", "after normal");
    TandemVmAssert(TandemSettings.Set("difficulty", "hard"), "taken");
    TandemVmEqualStr(TandemSettings.Label("enemies"), "Enemies: much tougher", "the enemies follow");
    TandemVmEqualStr(TandemSettings.Label("level_gap"), "Weaker Vs: helped a bit", "the levels too");
    TandemVmEqualStr(TandemVmGetStr("setting:friendly_fire"), "off", "friendly fire is its own row");
    TandemVmEqualStr(TandemSettings.Note("difficulty", false), "Recommended: normal", "what is recommended");
    TandemVmAssert(TandemSettings.Set("enemies", "solo"), "one row changed");
    TandemVmEqualStr(TandemSettings.Label("difficulty"), "Difficulty: custom", "the player's own mix");
    TandemVmEqualStr(TandemSettings.Next("difficulty"), "normal", "back to the recommended one");
    TandemVmAssert(!TandemSettings.Set("difficulty", "loud"), "no such step");
    TandemVmSetStr("setting:enemy_scaling", "on");
    TandemVmSetStr("setting:enemy_scaling_health", "2.00");
    TandemVmEqualStr(TandemSettings.Label("enemies"), "Enemies: custom", "tandem.ini edited by hand");
  }

  // A guest in a session: its own rows alone, the host's rules in one line,
  // none of them its to change.
  public static func TestGuest() -> Void {
    TandemVmTestCoopSettings.Defaults();
    TandemVmSetInt("started", 1);
    TandemVmSetInt("hostsGap", 8);
    TandemVmSetInt("hostsStealth", 1);
    let menu = VmCoopMenu.Menu(TandemCoopPage.Settings, true);
    menu.Build(0, true);
    TandemVmEqualStr(VmCoopMenu.Keys(menu), " Name: Judy Notices: all Markers: on Names: near Party list: on Menu-Back", "its own rows");
    TandemVmAssert(!TandemSettings.Set("difficulty", "hard"), "the host's rule");
    TandemVmAssert(!TandemSettings.Set("enemies", "solo"), "the host's too");
    TandemVmAssert(StrBeginsWith(TandemSettings.HostRulesLine(true), "Host's rules: "), "the host's in one line");
    TandemVmAssert(StrContains(TandemSettings.HostRulesLine(true), "friendly fire off"), "friendly fire said");
  }
}
