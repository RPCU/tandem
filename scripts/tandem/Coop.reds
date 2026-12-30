// Co-op in the game's own menus (docs/architecture/coop-menu.md, milestone 7).
//
// Main menu (SingleplayerMenuGameController): a "Co-op" entry. Its pages
// live in the menu's own list, the way the menu shows its items:
//   Co-op   -> Continue co-op campaign (when one is known) | Host a game |
//              Join a game | Play solo (once one is chosen) | Co-op
//              settings | More options | Back
//   More    -> Join by address | Public sessions | Public session switch |
//              Write a bug report | Back
//   Settings -> one item per setting (Settings.reds: what more
//              players change, friendly fire, when friends may join; a guest in a
//              session: its own name and screen) | Name and screen | Back:
//              picking one switches or cycles it, or asks for a text, left
//              and right step it; saved to tandem.ini at once
//   Screen  -> the same for the player's own name and screen | Back
//   Host    -> Continue | Load game (the game's own load list) | Start a
//              new co-op game | Back
//   Join    -> Join with the code in the clipboard, when it holds one |
//              recent hosts (by address, or by code: today's code asked
//              for)... | Enter a join code | Back (neither: straight to
//              the code's popup)
//   Save    -> Your V from last time (a known host) | Create a new V |
//              Continue | Load game | Back (the V to join with)
//   Lobby   -> Public sessions: the sessions listed on the relays (their
//              host chose public; LobbyNatives.reds), each joined by its
//              code, those not joinable from here greyed out with why |
//              Refresh | Back. More options' Public session switch lists
//              ours (tandem.ini's lobby).
// A co-op campaign (a world the co-op menu hosted; docs/architecture/
// coop-menu.md, "Campaigns") opens to friends as it loads, by the host's
// rule (Campaigns.reds OpenCampaign); campaigns.txt knows which saves are one,
// and which V each host was last joined with (CampaignNatives.reds).
// Picking Continue or Load game chooses the session in the plugin
// (TandemNative.StartHost / Join); TandemSystem starts it as the save loads.
// Start a new co-op game and Create a new V choose it the same way, then
// open the game's own New Game (difficulty, lifepath, character creation:
// SpawnEvent(n"OnNewGame"), as the menu's New game does); the session
// starts as the new V's world loads. A join chosen in the menu arrives
// beside the host at its first welcome (TandemNative.ChooseArrival,
// Travel.reds Arrive), behind the fast travel's loading screen.
//
// Join by address (LAN, VPN: Tailscale, NetBird): a text popup asks for
// host[:port], checked (TandemNative.AddressProblem), saved as tandem.ini's
// last_address (an empty answer joins it again), then joined directly, as
// role = join with that address would, without the relay.
//
// Pause menu (PauseMenuGameController): "Co-op" -> Host this game | Join a
// game, or, in a session, Invite (a host's) | Leave session; Co-op settings;
// More options (New join code, Partners' mods... in a session, else as the
// main menu's). Hosting, the join code is under the panel's title in large
// letters, to read out. These start and stop the
// session at once (TandemSystem.CoopHost / CoopJoin / CoopLeave).
//
// Compatibility (tandem/compat.hpp): when the plugin's startup check found
// a problem (another game version, a missing or old mod), or the game has
// no Phantom Liberty (TandemCoop.ReportExpansion), co-op is off: the
// Co-op page says why in a popup and only offers the bug report. What
// differs between the players' games is said on screen at the join (the
// plugin's notices) and counted in the status panel. "Write a bug report"
// writes the tandem-report zip (TandemNative.WriteReport).
//
// Both show a status panel (who is in the session, the ping) and take the
// test harness's commands (tools/game.sh cmd coop ...): our system's tick
// does not run in the main menu, nor while the pause menu pauses the
// world, so the menus keep a clock of their own (a looping ink animation:
// ink animations run in menus, paused or not).
//
// Join codes (tandem-relay): what the player types to join is a join code
// (TandemNative.IsJoinCode, no dot or colon) or an address
// (TandemCoop.Resolve); a code joins through tandem.ini's relay
// (TandemNative.JoinByCode). The host shows its code (RelayCode) in the
// status panel and the invite, with the relay's state (RelayStatus).

enum TandemCoopPage {
  Root = 0,
  Coop = 1,
  Host = 2,
  Join = 3,
  Save = 4,
  Settings = 5,
  Lobby = 6,
  Screen = 7,
  More = 8,
}

enum TandemCoopAction {
  OpenCoop = 0,
  Back = 1,
  HostPage = 2,
  JoinPage = 3,
  EnterAddress = 4,
  JoinRecent = 5,
  Continue = 6,
  LoadGame = 7,
  Solo = 8,
  HostNow = 9,
  Invite = 10,
  Leave = 11,
  Recorder = 12,
  Settings = 13,
  Setting = 14,
  Report = 15,
  NewCode = 16,
  JoinAddress = 17,
  Mods = 18,
  NewHost = 19,
  NewV = 20,
  ContinueCampaign = 21,
  LastV = 22,
  SetAside = 23,
  DoneCoop = 24,
  LobbyPage = 25,
  LobbyRefresh = 26,
  LobbyJoin = 27,
  Public = 28,
  ScreenPage = 29,
  MorePage = 30,
  JoinCopied = 31,
  LobbyMore = 32,
}

// The status panel's lines, by what they are: the page's title (`before`), the
// session (`head`), who is in it, then what differs, what runs without and
// the hiccups (`notes`). `after`: what the page itself asks of the player.
public class TandemStatusParts {
  public let before: array<String>;
  public let head: array<String>;
  public let players: array<String>;
  public let notes: array<String>;

  // The panel's lines (each wraps).
  public static func Most() -> Int32 {
    return 10;
  }

  // In that order, `most` at most and nothing left out: past it the players
  // share a line, then the notes that have none left the last of theirs.
  public func Lines(after: array<String>, most: Int32) -> array<String> {
    let lines = this.before;
    this.Push(lines, this.head, most, ArraySize(this.head), "; ");
    let room = most - ArraySize(lines) - ArraySize(after);
    let one = ArraySize(this.players) + ArraySize(this.notes) > room;
    this.Push(lines, this.players, most, one ? 1 : ArraySize(this.players), ", ");
    this.Push(lines, this.notes, most, Max(1, most - ArraySize(lines) - ArraySize(after)), "; ");
    this.Push(lines, after, most, ArraySize(after), "; ");
    return lines;
  }

  // `more` at the end of `lines` (`most` at most), on `room` lines of its
  // own: the last takes the rest.
  private func Push(out lines: array<String>, more: array<String>, most: Int32, room: Int32, between: String) -> Void {
    let i = 0;
    while i < ArraySize(more) {
      if i < room && ArraySize(lines) < most {
        ArrayPush(lines, more[i]);
      } else {
        let last = ArraySize(lines) - 1;
        lines[last] = lines[last] + between + more[i];
      }
      i += 1;
    }
  }
}

// One of our entries in a menu's list: the vanilla item data (its label is
// what the list shows), and what it does.
public class TandemMenuItem extends PauseMenuListItemData {
  public let coop: TandemCoopAction;
  // Its text's key (Text.reds; "" for a label that is data or vanilla's).
  public let key: String;
  // JoinRecent: "address:port" ("" for a join code); Setting: its tandem.ini key
  public let target: String;
  // JoinRecent: the host's key (TandemHost.key), its name and its last join
  // code ("" by address)
  public let hostKey: String;
  public let hostName: String;
  public let code: String;
  // JoinRecent: its host ID on the relay ("" not known), and what the relay
  // said of it (TandemNative.HostPresenceOf: 2 joinable, 1 online, 0
  // offline, -1 not known).
  public let hostId: String;
  public let presence: Int32;
  // A recent host by address alone: its probe (AddressReachable: 1 answered,
  // 0 not: picking it loads nothing, -1 not known).
  public let reach: Int32;
  // LobbyJoin (code, hostName: the session's): why it cannot be joined from
  // here, in words ("" it can).
  public let why: String;
  // Drawn greyed: a recent host that is away, a session not joinable (Grey).
  public let grey: Bool;
}

// What both menus show of the session, and the in-game notices.
public class TandemCoop {
  // The name the player typed, checked and saved (false: refused, logged).
  public static func TakeName(typed: String) -> Bool {
    let problem = TandemNative.NameProblem(typed);
    if StrLen(problem) > 0 {
      TandemNative.Log(s"coop: name refused (\(problem))");
      return false;
    }
    return TandemSettings.Set("name", typed);
  }

  // coop name answer TEXT | coop name cancel (tools/game.sh cmd): answer the
  // open name popup as a player would (scenario names-prompt). True: it was one.
  public static func AnswerName(menu: ref<TandemCoopMenu>, command: String) -> Bool {
    if !StrBeginsWith(command, "coop name answer") && !Equals(command, "coop name cancel") {
      return false;
    }
    if !IsDefined(menu) || !menu.naming || !IsDefined(menu.inputToken) {
      TandemNative.Log("coop: no name popup open");
      return true;
    }
    let close = new GenericMessageNotificationCloseData();
    close.result = Equals(command, "coop name cancel") ? GenericMessageNotificationResult.Cancel : GenericMessageNotificationResult.Confirm;
    close.input = StrAfterFirst(command, "coop name answer ");
    menu.inputToken.TriggerCallback(close);
    return true;
  }

  // The other players in a session we host, each sent home by our exit: "A",
  // "A and B" ("": nobody, or we do not host).
  public static func GuestNames() -> String {
    let names: array<String>;
    if TandemNative.IsHost() {
      for player in TandemNative.SessionPlayers() {
        if !player.you {
          ArrayPush(names, StrLen(player.name) > 0 ? player.name : TandemText.Unnamed(player.id));
        }
      }
    }
    let text = "";
    let i = 0;
    while i < ArraySize(names) {
      text += (i == 0 ? "" : (i == ArraySize(names) - 1 ? TandemText.Get("List-And") : ", ")) + names[i];
      i += 1;
    }
    return text;
  }

  public static func HostName() -> String {
    for player in TandemNative.SessionPlayers() {
      if player.host {
        return player.name;
      }
    }
    return "";
  }

  // A player of the session by id; one with no name yet as such.
  public static func NameOf(id: Uint32) -> String {
    for player in TandemNative.SessionPlayers() {
      if player.id == id {
        return player.name;
      }
    }
    return TandemText.Unnamed(id);
  }

  // Phantom Liberty, by the game's own check (the one its main menu uses
  // for the expansion banner): told to the plugin, which keeps co-op off
  // without it. Called when a menu opens and when a V enters a game.
  public static func ReportExpansion() -> Void {
    let handler = GameInstance.GetSystemRequestsHandler();
    if !IsDefined(handler) {
      return;
    }
    let state = 3;
    if handler.IsAdditionalContentEnabled(n"EP1") {
      state = 1;
    } else if handler.IsAdditionalContentOwned(n"EP1") {
      state = 2;
    }
    TandemNative.SetExpansion(state);
  }

  // Co-op is off (the game's version, a missing or old mod, no Phantom
  // Liberty): why, as one text for a popup; "" when it is not.
  public static func ProblemsText() -> String {
    let text = "";
    for problem in TandemNative.CompatProblems() {
      // (A core feature that is off: in the player's language, below.)
      if !StrBeginsWith(problem, "This game cannot run co-op: ") {
        if StrLen(text) > 0 {
          text += "\n\n";
        }
        text += TandemText.Said(problem);
      }
    }
    let core = TandemDegradedSay.CoreText();
    if StrLen(core) > 0 {
      text += StrLen(text) > 0 ? "\n\n" + core : core;
    }
    return text;
  }

  // The bug report, written now: what to tell the player.
  public static func ReportText() -> String {
    let path = TandemNative.WriteReport();
    if StrLen(path) == 0 {
      return TandemText.Get("Report-Failed");
    }
    return TandemText.F("Report-Written", path);
  }

  // The session in a few lines, then who is in it. `details`: the port, the
  // way through the relay and how the connection goes too (More options, the
  // log). `codeAway`: the page does not show the code, nor says what it is for.
  public static func StatusLines(opt english: Bool, opt details: Bool, opt codeAway: Bool) -> array<String> {
    let none: array<String>;
    return TandemCoop.StatusParts(english, details, codeAway).Lines(none, 1000);
  }

  // script logic: the words of what the plugin says, one after the other; which
  // of the session's lines: TandemCoopRules.StatusLine.
  public static func StatusParts(english: Bool, details: Bool, codeAway: Bool) -> ref<TandemStatusParts> {
    let parts = new TandemStatusParts();
    let lines: array<String>;
    let problems = TandemNative.CompatProblems();
    if ArraySize(problems) > 0 {
      ArrayPush(lines, TandemText.T(english, "Status-CompatOff"));
      for line in TandemDegradedSay.StatusLines(english) {
        ArrayPush(parts.notes, line);
      }
      parts.head = lines;
      return parts;
    }
    let status = TandemNative.SessionStatus();
    let target = StrLen(status.joinCode) > 0 ? TandemText.FE(english, "Status-CodeTarget", status.joinCode) : s"\(status.address):\(status.port)";
    if StrLen(status.hostId) > 0 {
      target = TandemCoop.NameOfHostId(status.hostId);
    }
    let kind = TandemCoopRules.StatusLine(status.role, status.state);
    if kind == 0 {
      ArrayPush(lines, TandemText.FE(english, "Status-HostAtLoad", s"\(status.port)"));
    } else if kind == 1 {
      ArrayPush(lines, TandemText.FE(english, "Status-HostFailed", TandemText.Reason(status.detail, english)));
    } else if kind == 2 {
      ArrayPush(lines, details ? TandemText.FE(english, "Status-Hosting", s"\(status.port)") : TandemText.T(english, "Status-HostingOpen"));
      let code = TandemNative.RelayCode();
      let relay = TandemNative.RelayStatus();
      if StrLen(code) > 0 {
        if details {
          ArrayPush(lines, TandemText.FE(english, TandemNative.RelayCodeKept() ? "Status-CodeKept" : "Status-Code", code));
        } else if !codeAway {
          // (The code stands above in large letters; a stream, a screen
          // shared: everyone reads it.)
          ArrayPush(lines, TandemText.T(english, TandemNative.RelayCodeKept() ? "Status-CodeUseKept" : "Status-CodeUse"));
          ArrayPush(lines, TandemText.T(english, "Status-CodeSeen"));
        }
      } else if StrLen(relay) > 0 && !Equals(relay, "ready") {
        ArrayPush(lines, TandemText.FE(english, "Status-Relay", TandemText.Reason(relay, english)));
      }
      for line in TandemCoop.ConnectionLines(english, details) {
        ArrayPush(lines, line);
      }
    } else if kind == 3 {
      ArrayPush(lines, TandemText.FE(english, "Status-JoinAtLoad", target));
    } else if kind == 4 {
      let host = TandemCoop.HostName();
      ArrayPush(lines, StrLen(host) > 0 ? TandemText.FE(english, "Status-InSessionOf", host) : TandemText.FE(english, "Status-InSessionAt", target));
      // The host decides them: a guest reads them here, its page has
      // no row for them (Settings.reds).
      ArrayPush(lines, TandemSettings.HostRulesLine(english));
      for line in TandemCoop.ConnectionLines(english, details) {
        ArrayPush(lines, line);
      }
    } else if kind == 5 {
      ArrayPush(lines, TandemText.FE(english, "Status-Retrying", target, TandemText.Reason(status.detail, english)));
    } else if kind == 6 {
      ArrayPush(lines, TandemText.FE(english, "Status-JoinFailed", target));
    } else if kind == 7 {
      ArrayPush(lines, TandemText.FE(english, "Status-Connecting", target));
    } else {
      ArrayPush(lines, TandemText.T(english, "Status-None"));
    }
    if status.state == 3 {
      for player in TandemNative.SessionPlayers() {
        let line = player.name;
        if player.host {
          line = TandemText.FE(english, "Status-Host", line);
        }
        if player.you {
          line = TandemText.FE(english, "Status-You", line);
        } else if player.pingMs >= 0 {
          line = TandemText.FE(english, "Status-Ping", line, s"\(player.pingMs)");
        }
        ArrayPush(parts.players, line);
      }
    }
    // What differs from the other players' games: said on screen when it
    // was found, and kept here, with what to do about it.
    // Each player's mods against ours, in words (Mods.reds).
    if status.state == 3 {
      for player in TandemModsNative.ModPlayers() {
        let differ = TandemMods.Comparison(player, TandemCoop.NameOf(player), english);
        if StrLen(differ) > 0 {
          ArrayPush(parts.notes, differ);
        }
      }
    }
    for warning in TandemNative.CompatWarnings() {
      ArrayPush(parts.notes, english ? warning : TandemText.Said(warning));
    }
    // What this game runs without, the fallbacks it took, and what the other
    // players' games said (Degraded.reds): kept here after their notices.
    for line in TandemDegradedSay.StatusLines(english) {
      ArrayPush(parts.notes, line);
    }
    if TandemNative.RecorderOn() {
      ArrayPush(parts.notes, TandemText.FE(english, "Status-Recorder", TandemNative.RecorderStatus()));
    }
    parts.head = lines;
    return parts;
  }

  // A co-op campaign's line on the pause menu: whether friends can drop in.
  public static func CampaignLine(status: TandemStatus) -> String {
    if status.role == 1 && status.state == 3 {
      return TandemText.Get(Equals(TandemNative.Setting("campaign"), "invite") ? "Status-CampaignInvite" : "Status-CampaignOpen");
    }
    return TandemText.Get("Status-CampaignClosed");
  }

  // Through a relay: what the connection check found (direct connections
  // likely, or relay only), and the direct paths up.
  public static func ConnectionLines(english: Bool, details: Bool) -> array<String> {
    let lines: array<String>;
    if !details {
      return lines;
    }
    let check = TandemNative.RelayCheck();
    if Equals(check, "direct") {
      ArrayPush(lines, TandemText.T(english, "Status-CheckDirect"));
    } else if Equals(check, "relay") {
      ArrayPush(lines, TandemText.T(english, "Status-CheckRelay"));
    }
    let direct = TandemNative.RelayDirect();
    if direct > 0 {
      ArrayPush(lines, TandemText.FE(english, "Status-Direct", s"\(direct)"));
    }
    return lines;
  }

  // How friends reach this game. (Join codes: the host's code goes first.)
  public static func InviteText(opt english: Bool) -> String {
    let status = TandemNative.SessionStatus();
    let port = status.role == 1 ? status.port : TandemNative.DefaultPort();
    let addresses = TandemNative.LocalAddresses();
    let code = TandemNative.RelayCode();
    // A code reaches everyone, on the network or not: nothing else to say
    // (the addresses are Join by address's, for those who look for it).
    if StrLen(code) > 0 {
      return TandemText.FE(english, "Invite-Code", code);
    }
    if ArraySize(addresses) == 0 {
      return TandemText.FE(english, "Invite-NoAddress", s"\(port)");
    }
    let targets: array<String>;
    for address in addresses {
      ArrayPush(targets, s"\(address):\(port)");
    }
    return TandemText.FE(english, "Invite-Addresses", TandemText.AnyOf(targets, english));
  }

  // A recent host's name by its host ID ("" not known).
  public static func NameOfHostId(id: String) -> String {
    let recent = TandemNative.RecentHosts();
    for host in recent {
      if Equals(host.hostId, id) {
        return host.name;
      }
    }
    return "";
  }

  // ---- Public sessions (the lobby list) ----

  // A public session's row: "NAME: 2/4 players, EU", and why it cannot be
  // joined from here when it cannot (TandemLobby.Fit, core's rule).
  public static func LobbyLabel(index: Int32, why: String) -> String {
    let counts = s"\(TandemLobby.Players(index))/\(TandemLobby.Most(index))";
    let row = TandemText.F("Lobby-Row", TandemLobby.Name(index), TandemText.F("Lobby-Details", counts, TandemLobby.Region(index)));
    return StrLen(why) == 0 ? row : TandemText.F("Lobby-RowGrey", row, why);
  }

  // Why row `index` cannot be joined from here ("" it can).
  public static func LobbyWhy(index: Int32) -> String {
    let fit = TandemLobby.Fit(index);
    if fit == 0 {
      return "";
    }
    if fit == 1 {
      return TandemText.Get("Lobby-Full");
    }
    if fit == 2 {
      return TandemText.F("Lobby-OtherVersion", TandemLobby.Theirs(index));
    }
    if fit == 3 {
      return TandemText.F("Lobby-OtherGame", TandemLobby.Theirs(index));
    }
    return TandemText.Get("Lobby-NoExpansion");
  }

  // The Public sessions page's status line.
  public static func LobbyLine() -> String {
    if !TandemLobby.HasRelay() {
      return TandemText.Get("Status-LobbyNoRelay");
    }
    if TandemLobby.Busy() {
      return TandemText.Get("Status-LobbyAsking");
    }
    let count = TandemLobby.Count();
    if count == 0 {
      return TandemText.Get(TandemLobby.Failed() ? "Status-LobbyFailed" : "Status-LobbyEmpty");
    }
    return TandemText.Get("Status-Lobby");
  }

  // Our own session in the list, a status line while we host ("" none).
  public static func ListedLine() -> String {
    let listed = TandemLobby.Listed();
    if listed == 1 {
      return TandemText.Get("Status-ListedPending");
    }
    if listed == 2 {
      return TandemText.Get("Status-Listed");
    }
    if listed == 3 {
      return TandemText.Get("Status-ListedRefused");
    }
    return "";
  }

  // Our sessions listed or not (tandem.ini's lobby; the Public session switch).
  public static func IsPublic() -> Bool {
    return Equals(TandemNative.Setting("lobby"), "public");
  }

  public static func TogglePublic() -> Void {
    TandemSettings.Set("lobby", TandemCoop.IsPublic() ? "private" : "public");
  }

  // coop lobby [refresh] (tools/game.sh cmd): the list as the page has it,
  // a line, then one per session (scenario coop-lobby); refresh walks it
  // again first.
  public static func LobbyCommand(command: String) -> Bool {
    if !StrBeginsWith(command, "coop lobby") {
      return false;
    }
    if Equals(command, "coop lobby refresh") {
      let started = TandemLobby.Refresh();
      TandemNative.Log(s"coop: lobby: refresh \(started ? "started" : "not started (no relay, or too soon)")");
      return true;
    }
    let count = TandemLobby.Count();
    TandemNative.Log(s"coop: lobby: \(count) session(s)\(TandemLobby.Busy() ? ", asking" : "")");
    let i = 0;
    while i < count {
      let why = TandemCoop.LobbyWhy(i);
      let row = s"\(TandemLobby.Name(i)) \(TandemLobby.Players(i))/\(TandemLobby.Most(i)) \(TandemLobby.Region(i)) \(TandemLobby.Code(i))";
      if StrLen(why) == 0 {
        TandemNative.Log(s"coop: lobby: session \(row): joinable");
      } else {
        TandemNative.Log(s"coop: lobby: session \(row): not joinable");
      }
      i += 1;
    }
    return true;
  }

  // A join code rather than an address (a host name has a dot, or is not
  // six characters of base32).
  public static func IsCode(text: String) -> Bool {
    return TandemNative.IsJoinCode(text) && !StrContains(text, ".") && !StrContains(text, ":");
  }

  // What the player typed: a join code as typed, else "address:port"; ""
  // when it is neither.
  public static func Resolve(text: String) -> String {
    if TandemCoop.IsCode(text) {
      return text;
    }
    return TandemCoop.Target(text);
  }

  // For a log line: a code as the game shows it, its dash in place, which
  // the log keeps the first two characters of (plugin log.hpp, HideJoinCodes).
  public static func InLog(target: String) -> String {
    if StrLen(target) == 0 {
      return "neither a code nor an address";
    }
    if !TandemCoop.IsCode(target) {
      return target;
    }
    let code = StrReplaceAll(StrReplaceAll(StrUpper(target), "-", ""), " ", "");
    return s"\(StrLeft(code, 3))-\(StrRight(code, 3))";
  }

  public static func Shown(target: String) -> String {
    return TandemCoop.IsCode(target) ? TandemText.F("Status-CodeTarget", StrUpper(target)) : target;
  }

  // Choose to join it (a code through the relay). False: not possible
  // (a code with no relay in tandem.ini, or not an address).
  public static func ChooseJoin(target: String) -> Bool {
    if TandemCoop.IsCode(target) {
      return TandemNative.JoinByCode(target);
    }
    return TandemNative.Join(target, 0);
  }

  // What campaigns.txt knows the host of this target by: an address is its
  // own key ("address:port"); a code, the recent host's that came with it
  // ("" when none did). The rule: hosts::KeyOfTarget.
  public static func KeyOf(target: String) -> String {
    return TandemNative.HostKeyOf(target);
  }

  // The code's popup for a recent host joined by code: whose code, and its
  // last one as the empty answer.
  public static func CodeOfPrompt(menu: ref<TandemCoopMenu>) -> String {
    return TandemText.F("Popup-EnterCodeOf", menu.hostName) + " " + TandemText.F("Popup-EnterCodeLast", menu.lastCode);
  }

  // What the code's popup answered: the recent host's last code for an
  // empty answer.
  public static func Typed(menu: ref<TandemCoopMenu>, input: String) -> String {
    if StrLen(input) == 0 && StrLen(menu.lastCode) > 0 {
      return menu.lastCode;
    }
    return input;
  }

  // ---- Join by address ----

  // What Join by address joins: what was typed, or the last address for an
  // empty answer.
  public static func DirectText(typed: String) -> String {
    if Equals(TandemNative.AddressProblem(typed), "empty") {
      return TandemNative.Setting("last_address");
    }
    return typed;
  }

  // Its popup's words: what to type, and the last address when there is one.
  public static func DirectPrompt() -> String {
    let text = TandemText.F("Popup-JoinAddress", s"\(TandemNative.DefaultPort())");
    let last = TandemNative.Setting("last_address");
    if StrLen(last) > 0 {
      text += " " + TandemText.F("Popup-JoinAddressLast", last);
    }
    return text;
  }

  // Why an answer is not an address to join, in words ("": it is one).
  public static func DirectRefusal(text: String) -> String {
    let problem = TandemNative.AddressProblem(text);
    if StrLen(problem) == 0 {
      return "";
    }
    if Equals(problem, "empty") {
      return TandemText.Get("Address-Empty");
    }
    if Equals(problem, "port") {
      return TandemText.F("Address-Port", text);
    }
    if Equals(problem, "ipv6") {
      return TandemText.F("Address-Ipv6", text);
    }
    return TandemText.F("Address-Name", text);
  }

  // The answer: "address:port" to join, saved as last_address; "" when it
  // is none (DirectRefusal of DirectText says why).
  public static func TakeAddress(typed: String) -> String {
    let text = TandemCoop.DirectText(typed);
    let target = TandemCoop.Target(text);
    if StrLen(target) == 0 {
      TandemNative.Log(s"coop: join by address: \"\(typed)\" refused (\(TandemNative.AddressProblem(text)))");
      return "";
    }
    TandemNative.Log(s"coop: join by address: \"\(typed)\" -> \(target)");
    TandemSettings.Set("last_address", target);
    return target;
  }

  // What the player typed, as "address:port"; "" when it is none.
  public static func Target(text: String) -> String {
    let host = TandemNative.ParseAddress(text);
    if StrLen(host.address) == 0 {
      return "";
    }
    return s"\(host.address):\(host.port)";
  }

  public static func LogStatus() -> Void {
    for line in TandemCoop.StatusLines(true, true) {
      TandemNative.Log(s"coop: \(line)");
    }
    for problem in TandemNative.CompatProblems() {
      TandemNative.Log(s"coop: off: \(problem)");
    }
    for warning in TandemNative.CompatWarnings() {
      TandemNative.Log(s"coop: differs: \(warning)");
    }
    for host in TandemNative.RecentHosts() {
      TandemNative.Log(s"coop: recent host \(host.address):\(host.port) \(host.name)");
    }
    TandemNative.Log(s"coop: invite: \(TandemCoop.InviteText(true))");
  }

  // The game's own short on-screen message (Text.reds).
  public static func Notice(game: GameInstance, key: String, opt a: String, opt b: String) -> Void {
    TandemText.Notice(game, key, a, b);
  }

  public static func NoticeInSession(game: GameInstance) -> Void {
    let status = TandemNative.SessionStatus();
    if status.role == 1 {
      // Through a relay the join code says it all, once the relay gives it
      // (TandemSystem.ShowCode); the addresses only without one.
      if StrLen(TandemNative.Setting("relay")) > 0 {
        return;
      }
      TandemText.Say(game, SimpleMessageType.Neutral, 5.0, "Session-Hosting", TandemText.F("Session-Hosting", TandemCoop.InviteText()), TandemText.FE(true, "Session-Hosting", TandemCoop.InviteText(true)));
    } else {
      let host = TandemCoop.HostName();
      if StrLen(host) > 0 {
        TandemText.Notice(game, "Session-JoinedOf", host);
      } else {
        TandemText.Notice(game, "Session-Joined");
      }
    }
  }
}

// A menu's co-op pages: which one shows, its items, the status panel and the
// menu's clock. Owned by the menu controller (m_tandem).
public class TandemCoopMenu {
  public let page: TandemCoopPage;
  // The pause menu (a game is loaded), else the main menu.
  public let inGame: Bool;
  // Main menu: the session to choose with the save ("address:port" to join,
  // the port to host on, 0: tandem.ini's).
  public let target: String;
  public let port: Int32;
  // The host picked, as campaigns.txt knows it (its V from last time): ""
  // for a code typed afresh. A recent host joined by code: its name and
  // last code, for the code's popup.
  public let hostKey: String;
  public let hostName: String;
  public let lastCode: String;
  // The Join list: the code its first row joins with (Copied), "" none.
  public let copiedCode: String;
  // The Co-op page: the join code was just copied (said in the panel).
  public let copiedNow: Bool;
  // It was asked for, not known to be there yet (CodeCopied).
  public let copying: Bool;
  // A join by code, asked of the relay first (TandemNative.CheckCode): the
  // code being asked, its ticks (half a second each), and, in the pause
  // menu, that it is joined once the relay knows it. The one no game had,
  // for the popup that asks again.
  public let asked: String;
  public let askedTicks: Int32;
  public let askedJoin: Bool;
  public let refusedCode: String;
  public let askAgain: Bool;
  // A recent host joined by its ID (joinable: no code), else "".
  public let joinHostId: String;
  // The address typed in Join by address, probed as it was typed
  // (ProbeAddress): no save loads until it answered.
  public let probed: String;
  // The save the page offered first when it was built (Offered).
  public let builtOffer: Int32;
  public let items: array<ref<TandemMenuItem>>;
  // A page change waits for the next frame: the list is rebuilt outside
  // the activation callback of one of its own items.
  public let nextPage: TandemCoopPage;
  public let switching: Bool;
  public let panel: wref<inkVerticalPanel>;
  public let lines: array<ref<inkText>>;
  // What Refresh set each status line to (LogShown checks the drawn text).
  public let lineTexts: array<String>;
  // Public sessions: the first of those the page shows.
  public let lobbyFrom: Int32;
  // The host's join code under the title, large enough to read out.
  public let codeText: wref<inkText>;
  public let clock: wref<inkCanvas>;
  public let later: wref<inkCanvas>;
  public let ticker: ref<inkAnimProxy>;
  public let deferral: ref<inkAnimProxy>;
  public let inputToken: ref<inkGameNotificationToken>;
  // The game's own difficulty, in its own word ("" in the main menu).
  public let difficulty: String;
  // The setting a text popup asks for.
  public let settingKey: String;
  // The name popup is open (the first co-op use with the default name), and
  // what was picked before it, to go on with once it is answered.
  public let naming: Bool;
  public let nameFor: TandemCoopAction;
  // A popup closed with Esc: the menu still gets its release (clock ticks).
  public let swallowBack: Int32;
  // The row the cursor goes to when the page shows (the setting just
  // changed), and the next page's.
  public let cursor: Int32;
  public let nextCursor: Int32;
  // A step by a key: the cursor is put on its row whatever moves it (Snaps),
  // and once more on the next frame, the new rows laid out (Settle).
  public let snap: Bool;
  public let settling: Bool;
  // The setting's row a step key went down on, until its release: held, an
  // arrow repeats and walks the cursor off the list before it comes up.
  public let pressed: Bool;
  public let pressedKey: String;
  // In a session when the page was built (when a setting takes effect).
  public let sessionNow: Bool;
  // The description of the row under the cursor (the Settings page): its
  // title, what it does, when a change takes effect.
  public let aboutTitle: String;
  public let about: String;
  public let aboutNote: String;
  public let aboutBox: wref<inkVerticalPanel>;
  public let aboutHead: wref<inkText>;
  public let aboutBody: wref<inkText>;
  public let aboutFoot: wref<inkText>;

  public static func Create(inGame: Bool) -> ref<TandemCoopMenu> {
    TandemCoop.ReportExpansion();
    let menu = new TandemCoopMenu();
    menu.inGame = inGame;
    menu.page = TandemCoopPage.Root;
    return menu;
  }

  // Its navigation, for the main menu the game opens again (KeepPage).
  public func Kept() -> TandemMenuPage {
    let kept: TandemMenuPage;
    kept.valid = true;
    kept.page = EnumInt(this.page);
    kept.cursor = this.cursor;
    kept.port = this.port;
    kept.target = this.target;
    kept.hostKey = this.hostKey;
    kept.hostName = this.hostName;
    kept.lastCode = this.lastCode;
    kept.joinHostId = this.joinHostId;
    return kept;
  }

  public func Restore(kept: TandemMenuPage) -> Void {
    this.page = IntEnum<TandemCoopPage>(kept.page);
    this.cursor = kept.cursor;
    this.port = kept.port;
    this.target = kept.target;
    this.hostKey = kept.hostKey;
    this.hostName = kept.hostName;
    this.lastCode = kept.lastCode;
    this.joinHostId = kept.joinHostId;
  }

  // script logic: each page's name for the harness's commands (coop menu
  // PAGE), one branch a page; no rule.
  public static func PageName(page: TandemCoopPage) -> String {
    if Equals(page, TandemCoopPage.Coop) {
      return "coop";
    }
    if Equals(page, TandemCoopPage.Host) {
      return "host";
    }
    if Equals(page, TandemCoopPage.Join) {
      return "join";
    }
    if Equals(page, TandemCoopPage.Save) {
      return "save";
    }
    if Equals(page, TandemCoopPage.Settings) {
      return "settings";
    }
    if Equals(page, TandemCoopPage.Lobby) {
      return "lobby";
    }
    if Equals(page, TandemCoopPage.Screen) {
      return "screen";
    }
    if Equals(page, TandemCoopPage.More) {
      return "more";
    }
    return "root";
  }

  // script logic: PageName read back, one branch a page; no rule.
  public static func PageOf(name: String) -> TandemCoopPage {
    if Equals(name, "coop") {
      return TandemCoopPage.Coop;
    }
    if Equals(name, "host") {
      return TandemCoopPage.Host;
    }
    if Equals(name, "join") {
      return TandemCoopPage.Join;
    }
    if Equals(name, "save") {
      return TandemCoopPage.Save;
    }
    if Equals(name, "settings") {
      return TandemCoopPage.Settings;
    }
    if Equals(name, "lobby") {
      return TandemCoopPage.Lobby;
    }
    if Equals(name, "screen") {
      return TandemCoopPage.Screen;
    }
    if Equals(name, "more") {
      return TandemCoopPage.More;
    }
    return TandemCoopPage.Root;
  }

  // One of the settings' two pages.
  public func OnSettings() -> Bool {
    return Equals(this.page, TandemCoopPage.Settings) || Equals(this.page, TandemCoopPage.Screen);
  }

  // The page Back (and Esc) leads to.
  public func Up() -> TandemCoopPage {
    return IntEnum<TandemCoopPage>(TandemCoopRules.Up(EnumInt(this.page)));
  }

  private func Add(key: String, action: TandemCoopAction, opt label: String) -> ref<TandemMenuItem> {
    let item = new TandemMenuItem();
    item.key = key;
    item.label = StrLen(label) > 0 ? label : TandemText.Get(key);
    item.action = PauseMenuAction.OpenSubMenu;
    item.coop = action;
    ArrayPush(this.items, item);
    return item;
  }

  // The items of the page (on the root page, only our entry: the menu's
  // own come first).
  public func Build(saves: Int32, inSession: Bool) -> Void {
    ArrayClear(this.items);
    this.copiedCode = Equals(this.page, TandemCoopPage.Join) ? TandemCoopMenu.Copied() : "";
    this.builtOffer = this.Offered();
    let problems = TandemNative.CompatProblems();
    let status = TandemNative.SessionStatus();
    // The co-op campaign played last, the V this host was last joined with.
    let campaign = TandemCampaignNative.CampaignSave();
    let last = TandemCampaignNative.LastV(this.hostKey);
    if Equals(this.page, TandemCoopPage.Join) {
      this.AddCopied();
      // The hosts joined before, by address or by a join code (known by
      // their name: a code changes from session to session), the latest six
      // (coopmenu::kRecentShown).
      let recent = TandemNative.RecentHosts();
      while ArraySize(recent) > 6 {
        ArrayPop(recent);
      }
      for host in recent {
        let address = s"\(host.address):\(host.port)";
        // (Its address only when there is no name to know it by.)
        let label = StrLen(host.name) > 0 ? host.name : address;
        if StrLen(host.code) > 0 {
          label = TandemText.F("Menu-RecentCode", host.name);
          address = "";
        }
        // Its state, from the relay, once it answered (QueryPresence).
        let presence = StrLen(host.hostId) > 0 ? TandemNative.HostPresenceOf(host.hostId) : -1;
        // One by address alone (no ID: it does not host on a relay): its
        // probe (never "joinable": that is the relay's word).
        let reach = StrLen(host.hostId) == 0 && StrLen(host.code) == 0 ? TandemNative.AddressReachable(host.address, host.port) : -1;
        let row = TandemCoopRules.RecentRow(presence, reach);
        let keys = ["", "Menu-RecentJoinable", "Menu-RecentOnline", "Menu-RecentOffline", "Menu-RecentReachable"];
        if row > 0 {
          label = TandemText.F(keys[row], label);
        }
        let item = this.Add("", TandemCoopAction.JoinRecent, label);
        item.target = address;
        item.code = host.code;
        item.hostKey = host.key;
        item.hostName = host.name;
        item.hostId = host.hostId;
        item.presence = presence;
        item.reach = reach;
        item.grey = row == 3;
      }
    }
    let inside = this.AddSettingRows(inSession);
    this.AddLobbyRows();
    // The rest (TandemCoopRules.Entries): co-op off, the report only; in a
    // game, the session's (another join code: a kept one, the next kept
    // from now on); the main menu's Co-op page, the co-op campaign played
    // last first (one click back into it, hosting); the V to play, this
    // host's last first (a guest may make a new one), the game's own; the
    // settings ("Co-op settings", the recorder among them, not the game's
    // own word); Back.
    let entries = TandemCoopRules.Entries(EnumInt(this.page), ArraySize(problems) > 0, this.inGame, inside, status.role == 1, StrLen(TandemNative.RelayCode()) > 0, campaign.index >= 0, status.fromMenu, StrLen(this.hostKey) > 0, last.index >= 0, saves, TandemWorldOverlay.RecordsWaiting() > 0, TandemDoneCoop.Shown(this.inGame));
    let lastV = TandemText.F("Menu-LastV", s"\(last.level)", last.location);
    for action in entries {
      this.AddEntry(action, lastV);
    }
  }

  // Ask the relay about a code before anything loads or a session is left
  // for it. An address, or no relay: nothing to ask (what joins says it).
  public func Ask(target: String, join: Bool) -> Void {
    this.asked = "";
    this.refusedCode = "";
    this.askedTicks = 0;
    this.askedJoin = join;
    if TandemCoop.IsCode(target) && StrLen(TandemNative.Setting("relay")) > 0 {
      this.asked = target;
      TandemNative.CheckCode(target);
    }
  }

  // The menus' tick: what its answer makes (TandemCoopRules.JoinStep): 0
  // nothing yet (or nothing asked), 1 the game is there (or nobody says), 2
  // no game has it. Told once.
  public func AskedStep() -> Int32 {
    if StrLen(this.asked) == 0 {
      return 0;
    }
    this.askedTicks += 1;
    let step = TandemCoopRules.JoinStep(TandemNative.CodeState(this.asked), Cast<Float>(this.askedTicks) * 0.5);
    if step == 2 {
      this.refusedCode = this.asked;
      TandemNative.Log(s"coop: no game has the join code \(TandemCoop.InLog(this.asked)): asking again");
    }
    if step > 0 {
      this.asked = "";
    }
    return step;
  }

  // The V page's and the pause menu's line about it, "" none.
  public func AskedLine() -> String {
    if StrLen(this.asked) > 0 {
      return TandemText.F("Status-FindingGame", StrUpper(this.asked));
    }
    let known = Equals(this.page, TandemCoopPage.Save) && TandemCoop.IsCode(this.target) && TandemNative.CodeState(this.target) == 1;
    return known ? TandemText.Get("Status-GameFound") : "";
  }

  // The code's popup: what to type, or that no game has the last one.
  public func CodePrompt() -> String {
    let refused = this.refusedCode;
    this.refusedCode = "";
    if StrLen(refused) > 0 {
      return TandemText.F("Popup-NoGameHasCode", StrUpper(refused));
    }
    return TandemText.Get("Popup-EnterCode");
  }

  // The Join list's first row: a code a friend sent, copied (only offered,
  // never joined on its own; read as the page is built and at each of its ticks: Offered).
  // Our own game's is none to join.
  private func AddCopied() -> Void {
    if StrLen(this.copiedCode) > 0 {
      let item = this.Add("", TandemCoopAction.JoinCopied, TandemText.F("Menu-JoinCopied", this.copiedCode));
      item.code = this.copiedCode;
    }
  }

  public static func Copied() -> String {
    let code = TandemNative.CopiedCode();
    return Equals(code, TandemNative.RelayCode()) ? "" : code;
  }

  // The settings pages' rows (other pages: none). Whether we are in a
  // session as the page's entries see it: a guest still connecting has a
  // guest's settings already.
  private func AddSettingRows(inSession: Bool) -> Bool {
    if !this.OnSettings() {
      return inSession;
    }
    this.sessionNow = inSession || TandemNative.IsStarted();
    let rows = TandemSettings.Rows(Equals(this.page, TandemCoopPage.Screen));
    for key in rows {
      let item = this.Add("", TandemCoopAction.Setting, TandemSettings.Label(key));
      item.target = key;
    }
    return inSession || TandemSettings.IsGuest();
  }

  // The public sessions (the relays' lobby list, judged and ordered by
  // core), each joined by its code; one not joinable from here greyed out
  // with why (Tidy). Other pages: none.
  // Six at a time, so Refresh and Back stay on the screen: the next six behind a
  // row of their own (LobbyMore), the last ones' leading back to the first.
  private func AddLobbyRows() -> Void {
    let count = Equals(this.page, TandemCoopPage.Lobby) ? TandemLobby.Count() : 0;
    if this.lobbyFrom >= count {
      this.lobbyFrom = 0;
    }
    let i = this.lobbyFrom;
    let end = Min(count, i + 6);
    while i < end {
      let why = TandemCoop.LobbyWhy(i);
      let item = this.Add("", TandemCoopAction.LobbyJoin, TandemCoop.LobbyLabel(i, why));
      item.code = TandemLobby.Code(i);
      item.hostName = TandemLobby.Name(i);
      item.why = why;
      item.grey = StrLen(why) > 0;
      i += 1;
    }
    if count > 6 {
      this.Add("", TandemCoopAction.LobbyMore, TandemText.F("Menu-LobbyMore", s"\(this.lobbyFrom + 1)-\(end)", s"\(count)"));
    }
  }

  // script logic: each entry's words (its Text.reds key, the game's own
  // label, the last V's), the list's text; which entries: TandemCoopRules.
  private func AddEntry(action: Int32, lastV: String) -> Void {
    switch action {
      case 0:
        this.Add("Menu-Coop", TandemCoopAction.OpenCoop);
        break;
      case 1:
        this.Add("Menu-Back", TandemCoopAction.Back);
        break;
      case 2:
        this.Add("Menu-Host", TandemCoopAction.HostPage);
        break;
      case 3:
        this.Add("Menu-Join", TandemCoopAction.JoinPage);
        break;
      case 4:
        this.Add("Menu-EnterCode", TandemCoopAction.EnterAddress);
        break;
      case 6:
        this.Add("", TandemCoopAction.Continue, TandemText.Vanilla("UI-ScriptExports-Continue0"));
        break;
      case 7:
        this.Add("", TandemCoopAction.LoadGame, TandemText.Vanilla("UI-ScriptExports-LoadGame0"));
        break;
      case 8:
        this.Add("Menu-Solo", TandemCoopAction.Solo);
        break;
      case 9:
        this.Add("Menu-HostNow", TandemCoopAction.HostNow);
        break;
      case 10:
        this.Add(StrLen(TandemNative.RelayCode()) > 0 ? "Menu-CopyCode" : "Menu-Invite", TandemCoopAction.Invite);
        break;
      case 11:
        this.Add("Menu-Leave", TandemCoopAction.Leave);
        break;
      case 13:
        this.Add("Menu-Settings", TandemCoopAction.Settings);
        break;
      case 15:
        this.Add("Menu-Report", TandemCoopAction.Report);
        break;
      case 16:
        this.Add("Menu-NewCode", TandemCoopAction.NewCode);
        break;
      case 17:
        this.Add("Menu-JoinAddress", TandemCoopAction.JoinAddress);
        break;
      case 18:
        this.Add("Menu-Mods", TandemCoopAction.Mods);
        break;
      case 19:
        this.Add("Menu-NewHost", TandemCoopAction.NewHost);
        break;
      case 20:
        this.Add("Menu-NewV", TandemCoopAction.NewV);
        break;
      case 21:
        this.Add("Menu-ContinueCampaign", TandemCoopAction.ContinueCampaign);
        break;
      case 22:
        this.Add("Menu-LastV", TandemCoopAction.LastV, lastV);
        break;
      case 23:
        this.Add("Menu-SetAside", TandemCoopAction.SetAside);
        break;
      case 24:
        this.Add("Menu-DoneCoop", TandemCoopAction.DoneCoop);
        break;
      case 25:
        this.Add("Menu-Lobby", TandemCoopAction.LobbyPage);
        break;
      case 26:
        this.Add("Menu-LobbyRefresh", TandemCoopAction.LobbyRefresh);
        break;
      case 28:
        this.Add(TandemCoop.IsPublic() ? "Menu-PublicOn" : "Menu-PublicOff", TandemCoopAction.Public);
        break;
      case 29:
        this.Add("Menu-Screen", TandemCoopAction.ScreenPage);
        break;
      case 30:
        this.Add("Menu-More", TandemCoopAction.MorePage);
        break;
      default:
        break;
    }
  }

  // The save the main menu's page offers first, its index (-1 none): on the
  // Co-op page the co-op campaign, on the V page a known host's V from last
  // time. The saves' metadata comes after the menu opens: a page built
  // before it is built again when it does (the menu's tick).
  public func Offered() -> Int32 {
    let problems = TandemNative.CompatProblems();
    if ArraySize(problems) > 0 {
      return -1;
    }
    // The Join list, either menu: its hosts' states, as one number.
    if Equals(this.page, TandemCoopPage.Join) {
      // (And a code copied since, or gone.)
      let sum = Equals(TandemCoopMenu.Copied(), this.copiedCode) ? 0 : -1;
      let recent = TandemNative.RecentHosts();
      for host in recent {
        let state = StrLen(host.hostId) > 0 ? TandemNative.HostPresenceOf(host.hostId) + 1 : TandemNative.AddressReachable(host.address, host.port) + 1;
        sum = sum * 4 + state;
      }
      return sum;
    }
    // Public sessions, either menu: each walk of the list, and while one runs.
    if Equals(this.page, TandemCoopPage.Lobby) {
      return TandemLobby.Generation() * 2 + (TandemLobby.Busy() ? 1 : 0);
    }
    if this.inGame {
      return -1;
    }
    if Equals(this.page, TandemCoopPage.Coop) {
      let campaign = TandemCampaignNative.CampaignSave();
      return campaign.index;
    }
    if Equals(this.page, TandemCoopPage.Save) && StrLen(this.hostKey) > 0 {
      let last = TandemCampaignNative.LastV(this.hostKey);
      return last.index;
    }
    return -1;
  }

  // The item whose label has this text (any case), for the test harness.
  public func Find(text: String) -> ref<TandemMenuItem> {
    let wanted = StrLower(text);
    for item in this.items {
      if StrContains(StrLower(item.label), wanted) || StrLen(item.key) > 0 && StrContains(StrLower(TandemText.English(item.key)), wanted) {
        return item;
      }
    }
    return null;
  }

  // On our pages the list holds our items alone. Other wraps of
  // PopulateMenuItemList add theirs after ours (the Mod Settings mod appends
  // its entry when the game's Mods entry is missing, as on our pages), and
  // ShowActionsList its Close game: dropped here. True: the list was rebuilt.
  public func Tidy(list: wref<ListController>) -> Bool {
    this.aboutTitle = "";
    this.about = "";
    this.aboutNote = "";
    if !IsDefined(list) || Equals(this.page, TandemCoopPage.Root) {
      return false;
    }
    let rebuilt = false;
    if list.Size() != ArraySize(this.items) {
      list.Clear();
      for item in this.items {
        list.PushData(item);
      }
      list.Refresh();
      rebuilt = true;
    }
    this.Grey(list);
    if this.OnSettings() {
      let target = this.Pointed(list);
      if StrLen(target) == 0 {
        return rebuilt;
      }
      this.aboutTitle = TandemSettings.Title(target);
      this.about = TandemSettings.About(target);
      this.aboutNote = TandemSettings.Note(target, this.sessionNow);
    }
    return rebuilt;
  }

  // The Join list's hosts that are away and the public sessions not joinable
  // from here, greyed (each can still be picked, and says why).
  private func Grey(list: wref<ListController>) -> Void {
    if NotEquals(this.page, TandemCoopPage.Join) && NotEquals(this.page, TandemCoopPage.Lobby) {
      return;
    }
    let i = 0;
    while i < list.Size() && i < ArraySize(this.items) {
      let widget = list.GetItemAt(i);
      if IsDefined(widget) {
        widget.SetOpacity(this.items[i].grey ? 0.4 : 1.0);
      }
      i += 1;
    }
  }

  // The row the cursor goes to as the page shows (within the list).
  public func Cursor() -> Int32 {
    return this.cursor >= 0 && this.cursor < ArraySize(this.items) ? this.cursor : 0;
  }

  // The index of the first row doing this (0: none).
  public func RowOfAction(action: TandemCoopAction) -> Int32 {
    let i = 0;
    while i < ArraySize(this.items) {
      if Equals(this.items[i].coop, action) {
        return i;
      }
      i += 1;
    }
    return 0;
  }

  // The index of the row that stands for this target (a setting's key).
  public func RowOf(target: String) -> Int32 {
    let i = 0;
    while i < ArraySize(this.items) {
      if Equals(this.items[i].target, target) {
        return i;
      }
      i += 1;
    }
    return 0;
  }

  // Left or right on a setting's row (`key`): -1 or 1, a step down or up; 0
  // not one. Only reads (the menus' input callback): TakeStep makes it. An
  // row is the one the key went down on (Press), for a held arrow. An
  // arrow comes here handled: the row under the cursor, a button, has the
  // game's own navigation take it, which may leave for the list's other end
  // (settings-page, 2026-12-24: Back). Ours all the same, on the row it came
  // to, where the page puts the cursor back.
  public func StepOf(e: ref<inkPointerEvent>, list: wref<ListController>, out key: String) -> Int32 {
    key = "";
    let step = this.OnSettings() && !IsDefined(this.inputToken) ? TandemCoopMenu.StepKey(e) : 0;
    if step == 0 {
      return 0;
    }
    key = this.pressed ? this.pressedKey : this.Pointed(list);
    this.pressed = false;
    TandemNative.LogDebug(s"coop: menu key: a step \(step > 0 ? "up" : "down") on \(StrLen(key) > 0 ? key : "no setting")\(e.IsHandled() ? " (handled)" : "")");
    return StrLen(key) > 0 && TandemSettings.Kind(key) != 2 ? step : 0;
  }

  // A step key goes down: its row, before the game's navigation has moved.
  public func Press(e: ref<inkPointerEvent>, list: wref<ListController>) -> Void {
    if this.pressed || !this.OnSettings() || IsDefined(this.inputToken) || TandemCoopMenu.StepKey(e) == 0 {
      return;
    }
    this.pressed = true;
    this.pressedKey = this.Pointed(list);
  }

  // The arrows and a pad's cross (navigate_*), and the keys the game's own
  // settings step by (option_switch_*_settings: A and D, a pad's triggers).
  private static func StepKey(e: ref<inkPointerEvent>) -> Int32 {
    if e.IsAction(n"navigate_right") || e.IsAction(n"option_switch_next_settings") {
      return 1;
    }
    return e.IsAction(n"navigate_left") || e.IsAction(n"option_switch_prev_settings") ? -1 : 0;
  }

  // The step asked for, made as the page is built again (OnTandemDeferred),
  // the cursor kept on its row.
  public func TakeStep(step: Int32, key: String) -> Void {
    if step == 0 || StrLen(key) == 0 {
      return;
    }
    let next = TandemSettings.Step(key, step > 0, false);
    if NotEquals(next, TandemSettings.Value(key)) {
      TandemSettings.Set(key, next);
    }
    this.nextCursor = this.RowOf(key);
    this.snap = true;
  }

  // The row drawn lit, the one the cursor is over (-1: none).
  private func Hovered(list: wref<ListController>) -> Int32 {
    let i = 0;
    while i < list.Size() {
      let widget = list.GetItemAt(i);
      let row: wref<ListItemController> = null;
      if IsDefined(widget) {
        row = widget.GetController() as ListItemController;
      }
      if IsDefined(row) && Equals(row.GetState(), inkEButtonState.Hover) {
        return i;
      }
      i += 1;
    }
    return -1;
  }

  // The setting key of the row under the cursor, else of the selected one.
  private func Pointed(list: wref<ListController>) -> String {
    let hovered = this.Hovered(list);
    if hovered >= 0 {
      return hovered < ArraySize(this.items) ? this.items[hovered].target : "";
    }
    let selected = list.HasValidSelection() ? list.GetSelectedIndex() : -1;
    return selected >= 0 && selected < ArraySize(this.items) ? this.items[selected].target : "";
  }

  public func ItemsText() -> String {
    let text = "";
    for item in this.items {
      text += s" [\(item.label)]";
    }
    return text;
  }

  // What the page shows, read back from its widgets (coop menu shown: the
  // tests read the screen, not only our items): each row as its list item
  // draws it against the row we built ("as built", or each one that
  // differs), then each status line drawn, against the text we set.
  public func LogShown(list: wref<ListController>, byKeys: Bool) -> Void {
    let which = this.inGame ? "pause" : "main";
    let page = TandemCoopMenu.PageName(this.page);
    let size = IsDefined(list) ? list.Size() : 0;
    let built = ArraySize(this.items);
    let differ = 0;
    if size != built {
      TandemNative.Log(s"coop: \(which) menu draws \(size) rows on page \(page), built \(built)");
      differ += 1;
    }
    let i = 0;
    while i < size && i < built {
      let widget = list.GetItemAt(i);
      let row: wref<ListItemController> = null;
      if IsDefined(widget) {
        row = widget.GetController() as ListItemController;
      }
      let drawn = IsDefined(row) ? inkTextRef.GetText(row.m_labelPathRef) : "";
      let item = this.items[i];
      if NotEquals(drawn, item.label) {
        TandemNative.Log(s"coop: \(which) menu row \(i) draws \"\(drawn)\", built \"\(item.label)\"");
        differ += 1;
      }
      i += 1;
    }
    if differ == 0 {
      TandemNative.Log(s"coop: \(which) menu shows page \(page) as built: \(size) rows");
    }
    let lit = IsDefined(list) ? this.Hovered(list) : -1;
    TandemNative.Log(s"coop: \(which) menu cursor: \(lit >= 0 && lit < built ? this.items[lit].label : "on no row")\(byKeys ? " (keys)" : "")");
    if IsDefined(this.codeText) && this.codeText.IsVisible() {
      TandemNative.Log(s"coop: \(which) menu code: \(this.codeText.GetText())");
    }
    let k = 0;
    while k < ArraySize(this.lines) {
      let line = this.lines[k];
      if IsDefined(line) && line.IsVisible() {
        let statusShown = line.GetText();
        let statusLine = k < ArraySize(this.lineTexts) ? this.lineTexts[k] : "";
        if Equals(statusShown, statusLine) {
          TandemNative.Log(s"coop: \(which) menu status: \(statusLine)");
        } else {
          TandemNative.Log(s"coop: \(which) menu status \(k) draws \"\(statusShown)\", built \"\(statusLine)\"");
        }
      }
      k += 1;
    }
  }

  // ---- the status panel and the clock ----

  public func CreatePanel(root: wref<inkCompoundWidget>, owner: ref<IScriptable>) -> Void {
    if IsDefined(this.panel) || !IsDefined(root) {
      return;
    }
    // Top right of the menu, clear of its list (the menu's space is 3840 x
    // 2160 whatever the screen: docs/research/nco-commits.md). Never
    // interactive: it must not take the menu's input.
    let panel = new inkVerticalPanel();
    panel.SetName(n"tandem_coop");
    panel.SetFitToContent(true);
    panel.SetAnchor(inkEAnchor.TopRight);
    panel.SetAnchorPoint(Vector2(1.0, 0.0));
    panel.SetHAlign(inkEHorizontalAlign.Right);
    panel.SetMargin(inkMargin(0.0, 260.0, 220.0, 0.0));
    panel.SetInteractive(false);
    panel.Reparent(root);
    this.panel = panel;
    let i = 0;
    while i < TandemStatusParts.Most() {
      let text = new inkText();
      text.SetName(n"tandem_line");
      text.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
      text.SetFontStyle(i == 0 ? n"Medium" : n"Regular");
      text.SetFontSize(i == 0 ? 56 : 40);
      text.SetLetterCase(i == 0 ? textLetterCase.UpperCase : textLetterCase.OriginalCase);
      text.SetStyle(r"base\\gameplay\\gui\\common\\main_colors.inkstyle");
      text.BindProperty(n"tintColor", i == 0 ? n"MainColors.Blue" : n"MainColors.Red");
      text.SetFitToContent(true);
      // (A long line, a partner's mods, goes on below, clear of the menu's list.)
      text.SetWrapping(true, 2200.0);
      text.SetHAlign(inkEHorizontalAlign.Right);
      text.SetHorizontalAlignment(textHorizontalAlignment.Right);
      text.SetMargin(inkMargin(0.0, 0.0, 0.0, i == 0 ? 12.0 : 4.0));
      text.SetVisible(false);
      text.Reparent(panel);
      ArrayPush(this.lines, text);
      if i == 0 {
        this.CreateCode(panel);
      }
      i += 1;
    }
    // The settings pages' description, apart from the status above as the
    // game's settings show theirs: a rule, the row's name, what it does
    // (the game's settings info grey), when a change takes effect.
    let box = new inkVerticalPanel();
    box.SetName(n"tandem_about");
    box.SetFitToContent(true);
    box.SetHAlign(inkEHorizontalAlign.Right);
    box.SetMargin(inkMargin(0.0, 56.0, 0.0, 0.0));
    box.SetVisible(false);
    box.Reparent(panel);
    this.aboutBox = box;
    let rule = new inkRectangle();
    rule.SetName(n"tandem_about_rule");
    rule.SetSize(Vector2(1100.0, 2.0));
    rule.SetStyle(r"base\\gameplay\\gui\\common\\main_colors.inkstyle");
    rule.BindProperty(n"tintColor", n"MainColors.MildRed");
    rule.SetMargin(inkMargin(0.0, 0.0, 0.0, 24.0));
    rule.Reparent(box);
    let parts = 0;
    while parts < 3 {
      let part = new inkText();
      part.SetName(parts == 0 ? n"tandem_about_title" : (parts == 1 ? n"tandem_about_text" : n"tandem_about_note"));
      part.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
      part.SetFontStyle(parts == 0 ? n"Medium" : n"Regular");
      part.SetFontSize(parts == 0 ? 46 : 38);
      part.SetLetterCase(parts == 0 ? textLetterCase.UpperCase : textLetterCase.OriginalCase);
      part.SetStyle(r"base\\gameplay\\gui\\common\\main_colors.inkstyle");
      part.BindProperty(n"tintColor", parts == 0 ? n"MainColors.White" : (parts == 1 ? n"MainColors.Grey" : n"MainColors.Yellow"));
      part.SetFitToContent(true);
      part.SetWrapping(true, 1100.0);
      part.SetHAlign(inkEHorizontalAlign.Left);
      part.SetHorizontalAlignment(textHorizontalAlignment.Left);
      part.SetMargin(inkMargin(0.0, parts == 2 ? 24.0 : 0.0, 0.0, parts == 0 ? 12.0 : 0.0));
      part.Reparent(box);
      if parts == 0 {
        this.aboutHead = part;
      } else if parts == 1 {
        this.aboutBody = part;
      } else {
        this.aboutFoot = part;
      }
      parts += 1;
    }
    // Two empty widgets to animate: the clock (every half second) and a
    // one-frame wait for page changes.
    let clock = new inkCanvas();
    clock.SetName(n"tandem_clock");
    clock.SetSize(Vector2(0.0, 0.0));
    clock.Reparent(panel);
    this.clock = clock;
    let later = new inkCanvas();
    later.SetName(n"tandem_later");
    later.SetSize(Vector2(0.0, 0.0));
    later.Reparent(panel);
    this.later = later;

    let tick = new inkAnimTransparency();
    tick.SetStartTransparency(1.0);
    tick.SetEndTransparency(1.0);
    tick.SetDuration(0.5);
    let def = new inkAnimDef();
    def.AddInterpolator(tick);
    let options: inkAnimOptions;
    options.loopInfinite = true;
    options.loopType = inkanimLoopType.Cycle;
    this.ticker = clock.PlayAnimationWithOptions(def, options);
    this.ticker.RegisterToCallback(inkanimEventType.OnStartLoop, owner, n"OnTandemTick");
  }

  private func CreateCode(panel: ref<inkVerticalPanel>) -> Void {
    let text = new inkText();
    text.SetName(n"tandem_code");
    text.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    text.SetFontStyle(n"Medium");
    text.SetFontSize(140);
    text.SetTracking(8);
    text.SetStyle(r"base\\gameplay\\gui\\common\\main_colors.inkstyle");
    text.BindProperty(n"tintColor", n"MainColors.Yellow");
    text.SetFitToContent(true);
    text.SetHAlign(inkEHorizontalAlign.Right);
    text.SetHorizontalAlignment(textHorizontalAlignment.Right);
    text.SetMargin(inkMargin(0.0, 0.0, 0.0, 8.0));
    text.SetVisible(false);
    text.Reparent(panel);
    this.codeText = text;
  }

  // A page with the code in large letters: not where the settings or the
  // public sessions are being read.
  public func ShowsCode() -> Bool {
    return !this.OnSettings() && NotEquals(this.page, TandemCoopPage.Lobby);
  }

  // Shown while we host with a code.
  private func RefreshCode(status: TandemStatus) -> Void {
    if !IsDefined(this.codeText) {
      return;
    }
    let code = TandemNative.RelayCode();
    let shown = status.role == 1 && StrLen(code) > 0 && this.ShowsCode();
    if shown {
      this.codeText.SetText(code);
    }
    this.codeText.SetVisible(shown);
  }

  public func Stop() -> Void {
    if IsDefined(this.ticker) {
      this.ticker.Stop(true);
      this.ticker = null;
    }
    if IsDefined(this.deferral) {
      this.deferral.Stop(true);
      this.deferral = null;
    }
  }

  // Asks for OnTandemDeferred on the owner next frame; false: no panel to
  // wait on (then the owner switches at once).
  public func Defer(page: TandemCoopPage, owner: ref<IScriptable>, opt cursor: Int32) -> Bool {
    this.pressed = false;
    this.copiedNow = false;
    this.nextPage = page;
    this.nextCursor = cursor;
    this.switching = true;
    return this.Later(owner);
  }

  // The page is shown: whether the cursor moved by keys is put on its row
  // again next frame (OnTandemDeferred, with nothing to switch).
  public func Settle(owner: ref<IScriptable>, byKeys: Bool) -> Void {
    this.settling = (this.snap || byKeys) && NotEquals(this.page, TandemCoopPage.Root) && this.Later(owner);
    this.snap = this.snap && this.settling;
  }

  // The second time: false, nothing to put again.
  public func TakeSettle() -> Bool {
    let settle = this.settling;
    this.settling = false;
    return settle;
  }

  private func Later(owner: ref<IScriptable>) -> Bool {
    if !IsDefined(this.later) {
      return false;
    }
    let wait = new inkAnimTransparency();
    wait.SetStartTransparency(1.0);
    wait.SetEndTransparency(1.0);
    wait.SetDuration(0.03);
    let def = new inkAnimDef();
    def.AddInterpolator(wait);
    this.deferral = this.later.PlayAnimation(def);
    this.deferral.RegisterToCallback(inkanimEventType.OnFinish, owner, n"OnTandemDeferred");
    return true;
  }

  // The page to show now, if a change was asked for.
  public func TakeSwitch() -> Bool {
    if !this.switching {
      return false;
    }
    this.switching = false;
    // The Join list opens: the relay asked about its hosts once, those by
    // address alone probed (each answer rebuilds it: the menus' tick,
    // Offered).
    if Equals(this.nextPage, TandemCoopPage.Join) && NotEquals(this.page, TandemCoopPage.Join) {
      TandemNative.QueryPresence();
    }
    // Public sessions open: the list walked once (Refresh walks it again).
    if Equals(this.nextPage, TandemCoopPage.Lobby) && NotEquals(this.page, TandemCoopPage.Lobby) {
      TandemLobby.Refresh();
      this.lobbyFrom = 0;
    }
    this.page = this.nextPage;
    this.cursor = this.nextCursor;
    return true;
  }

  // Back (and Esc): up a page (Up).
  public func DeferUp(owner: ref<IScriptable>) -> Bool {
    return this.Defer(this.Up(), owner);
  }

  public func Refresh() -> Void {
    let lines: array<String>;
    let parts = new TandemStatusParts();
    let status = TandemNative.SessionStatus();
    this.RefreshCode(status);
    // The root page: only a session chosen or running is news, or the
    // co-op campaign this world is.
    let campaign = this.inGame && TandemCampaignNative.IsCampaign() && status.role != 2;
    if NotEquals(this.page, TandemCoopPage.Root) || status.role != 0 || campaign {
      ArrayPush(lines, TandemText.Get("Menu-Coop"));
      // (Hosting, the session's own lines say it is open, and with which code.)
      if campaign && (status.role != 1 || Equals(this.page, TandemCoopPage.More)) {
        ArrayPush(lines, TandemCoop.CampaignLine(status));
      }
      parts = TandemCoop.StatusParts(false, Equals(this.page, TandemCoopPage.More), !this.ShowsCode());
      parts.before = lines;
      ArrayClear(lines);
      if !this.inGame && Equals(this.page, TandemCoopPage.Coop) {
        let save = TandemCampaignNative.CampaignSave();
        if save.index >= 0 {
          ArrayPush(lines, TandemText.F("Status-Campaign", s"\(save.level)", save.location));
        }
      }
      if Equals(this.page, TandemCoopPage.Host) {
        ArrayPush(lines, TandemText.Get("Status-ChooseHostSave"));
      } else if Equals(this.page, TandemCoopPage.Save) {
        let last = TandemCampaignNative.LastV(this.hostKey);
        let shown = StrLen(this.hostName) > 0 ? this.hostName : TandemCoop.Shown(this.target);
        ArrayPush(lines, TandemText.F(StrLen(this.hostKey) > 0 && last.index >= 0 ? "Status-ChooseJoinSaveLast" : "Status-ChooseJoinSave", shown));
        ArrayPush(lines, TandemText.Get("Status-WhatYouKeep"));
      } else if Equals(this.page, TandemCoopPage.Join) {
        ArrayPush(lines, TandemText.Get("Status-PickHost"));
      } else if Equals(this.page, TandemCoopPage.Lobby) {
        ArrayPush(lines, TandemCoop.LobbyLine());
      } else if this.OnSettings() {
        let mine = Equals(this.page, TandemCoopPage.Screen) || TandemSettings.IsGuest();
        if !mine {
          ArrayPush(lines, TandemSettings.OnTopLine(this.difficulty));
        }
        ArrayPush(lines, TandemText.Get(mine ? "Settings-ForYou" : "Settings-ForEveryone"));
      } else if this.inGame && status.role == 1 && status.state == 3 && StrLen(TandemNative.RelayCode()) == 0 {
        // No code: how else friends reach this game.
        ArrayPush(lines, TandemCoop.InviteText());
      }
      let finding = this.AskedLine();
      if StrLen(finding) > 0 {
        ArrayPush(lines, finding);
      }
      if this.copiedNow {
        ArrayPush(lines, TandemText.Get("Invite-Copied"));
      }
      let listed = TandemCoop.ListedLine();
      if (Equals(this.page, TandemCoopPage.Coop) || Equals(this.page, TandemCoopPage.More)) && StrLen(listed) > 0 {
        ArrayPush(lines, listed);
      }
    }
    // (Every line of the page's own is on it: what is long is said in fewer.)
    lines = parts.Lines(lines, TandemStatusParts.Most());
    this.lineTexts = lines;
    let i = 0;
    while i < ArraySize(this.lines) {
      let text = this.lines[i];
      if i < ArraySize(lines) {
        let value = lines[i];
        text.SetText(value);
        text.SetVisible(true);
      } else {
        text.SetVisible(false);
      }
      i += 1;
    }
    let described = this.OnSettings() && StrLen(this.about) > 0;
    if IsDefined(this.aboutBox) {
      this.aboutBox.SetVisible(described);
    }
    if described && IsDefined(this.aboutHead) && IsDefined(this.aboutBody) && IsDefined(this.aboutFoot) {
      this.aboutHead.SetText(this.aboutTitle);
      this.aboutBody.SetText(this.about);
      this.aboutFoot.SetText(this.aboutNote);
      this.aboutFoot.SetVisible(StrLen(this.aboutNote) > 0);
    }
    if this.swallowBack > 0 {
      this.swallowBack -= 1;
    }
  }

  // Esc on one of our pages goes up a page (0: not ours; 1: swallow it, a
  // popup had it; 2: go up).
  public func Back(e: ref<inkPointerEvent>) -> Int32 {
    if e.IsHandled() || !e.IsAction(n"back") {
      return 0;
    }
    return this.BackPressed();
  }

  // The same for a back that is no input event (the pause menu's scenario).
  public func BackPressed() -> Int32 {
    if IsDefined(this.inputToken) || this.swallowBack > 0 {
      this.swallowBack = 0;
      return 1;
    }
    return Equals(this.page, TandemCoopPage.Root) ? 0 : 2;
  }
}

// ---- the co-op entry's place (both menus) ----

// The game's menus list their items through AddMenuItem: our root items go
// right after its Load game (both overloads are the game's own; the one
// with an event is Load game's), not after Exit. A menu that lists no Load
// game (no save yet) gets them last, as before (TandemPlaced false).
@addField(gameuiMenuItemListGameController)
private let m_tandemAfterLoad: array<ref<TandemMenuItem>>;

@addField(gameuiMenuItemListGameController)
private let m_tandemPlaced: Bool;

@addMethod(gameuiMenuItemListGameController)
protected func TandemPlaceAfterLoad(items: array<ref<TandemMenuItem>>) -> Void {
  this.m_tandemAfterLoad = items;
  this.m_tandemPlaced = false;
}

// Whether they went after Load game; either way they are pending no more.
@addMethod(gameuiMenuItemListGameController)
protected func TandemPlaced() -> Bool {
  ArrayClear(this.m_tandemAfterLoad);
  return this.m_tandemPlaced;
}

// game thread only: a menu controller's list, built by its own
// PopulateMenuItemList on the UI's tick (no entity, no job).
@wrapMethod(gameuiMenuItemListGameController)
protected final func AddMenuItem(const label: script_ref<String>, spawnEvent: CName) -> Void {
  wrappedMethod(label, spawnEvent);
  if Equals(spawnEvent, n"OnSwitchToLoadGame") && !this.m_tandemPlaced && ArraySize(this.m_tandemAfterLoad) > 0 {
    for item in this.m_tandemAfterLoad {
      this.m_menuListController.PushData(item);
    }
    this.m_tandemPlaced = true;
  }
}

// ---- the main menu ----

@addField(SingleplayerMenuGameController)
public let m_tandem: ref<TandemCoopMenu>;

// Left or right on a setting's row (OnGlobalRelease), until the page is built
// again (OnTandemDeferred).
@addField(SingleplayerMenuGameController)
private let m_tandemStep: Int32;

@addField(SingleplayerMenuGameController)
private let m_tandemStepKey: String;

// job thread safe: TakePage only takes the plugin's own lock (no engine call,
// no queue of the tick's), and the rest is this controller's own menu.
@wrapMethod(SingleplayerMenuGameController)
protected cb func OnInitialize() -> Bool {
  // Before the vanilla setup, which builds the list (PopulateMenuItemList).
  this.m_tandem = TandemCoopMenu.Create(false);
  // The game closes its main menu and opens it again a few seconds after it
  // first shows (seen 2026-11-28, likely an engagement screen event): the co-op page the
  // player was on stays.
  let kept = TandemCampaignNative.TakePage();
  if kept.valid {
    this.m_tandem.Restore(kept);
    TandemNative.Log(s"coop: main menu opened again by the game: page \(TandemCoopMenu.PageName(this.m_tandem.page)) kept");
  }
  let result = wrappedMethod();
  this.RegisterToGlobalInputCallback(n"OnPostOnPress", this, n"OnTandemPress");
  this.m_tandem.CreatePanel(this.GetRootCompoundWidget(), this);
  this.m_tandem.Refresh();
  return result;
}

@addMethod(SingleplayerMenuGameController)
protected cb func OnTandemPress(e: ref<inkPointerEvent>) -> Bool {
  if IsDefined(this.m_tandem) {
    this.m_tandem.Press(e, this.m_menuListController);
  }
  return false;
}

@wrapMethod(SingleplayerMenuGameController)
protected cb func OnUninitialize() -> Bool {
  TandemCampaignNative.SavesStop();
  if IsDefined(this.m_tandem) {
    this.UnregisterFromGlobalInputCallback(n"OnPostOnPress", this, n"OnTandemPress");
    this.m_tandem.Stop();
    // (2.51 closes it for its title screen a moment after it first shows:
    // no command is taken until a key opens it again; tools/scenario.sh cmd.)
    TandemNative.Log(s"coop: main menu closed (page \(TandemCoopMenu.PageName(this.m_tandem.page)))");
    if NotEquals(this.m_tandem.page, TandemCoopPage.Root) {
      TandemCampaignNative.KeepPage(this.m_tandem.Kept());
    }
  }
  return wrappedMethod();
}

@wrapMethod(SingleplayerMenuGameController)
private func PopulateMenuItemList() -> Void {
  let root = !IsDefined(this.m_tandem) || Equals(this.m_tandem.page, TandemCoopPage.Root);
  if !IsDefined(this.m_tandem) {
    wrappedMethod();
    return;
  }
  this.m_tandem.Build(this.m_savesCount, false);
  if root {
    // The co-op entry after the game's Load game (AddMenuItem below), or
    // last when the game lists no Load game.
    this.TandemPlaceAfterLoad(this.m_tandem.items);
    wrappedMethod();
  }
  if !root || !this.TandemPlaced() {
    for item in this.m_tandem.items {
      this.m_menuListController.PushData(item);
    }
  }
  this.m_menuListController.Refresh();
  if !root {
    this.TandemCursor();
  }
}

// The cursor on the page's row (the first, or the one just changed).
// Moved by keys or a pad, it is snapped there, as the game's own menus do on
// an arrow: unforced, it stays where it was (settings-page, 2026-12-24: Back).
@addMethod(SingleplayerMenuGameController)
private func TandemCursor() -> Void {
  let row = this.m_tandem.Cursor();
  this.m_menuListController.SetSelectedIndex(row);
  this.SetCursorOverWidget(inkCompoundRef.GetWidgetByIndex(this.m_menuList, row), 0.0, this.m_tandem.snap || this.IsUsingDPadCursor());
}

@wrapMethod(SingleplayerMenuGameController)
protected func HandleMenuItemActivate(data: ref<PauseMenuListItemData>) -> Bool {
  let item = data as TandemMenuItem;
  if !IsDefined(item) {
    // The game's own items: Continue loads the newest save (the list's
    // first); any other loads none we know of yet (CampaignNatives.reds).
    TandemCampaignNative.Loading(IsDefined(data) && Equals(data.action, PauseMenuAction.QuickLoad) ? 0 : -1);
    return wrappedMethod(data);
  }
  return this.TandemActivate(item);
}

// The saves' list (the menu reads it as it opens, for Continue): each save's
// metadata asked for, as the game's own load list does (a screenshot request
// brings it), so that campaigns.txt learns its playthroughs and the Co-op
// page can offer the co-op campaign and a host's V from last time. Asked
// here, said by OnSaveMetadataReady below; the newest 40 are enough. The
// read starts before the game's own handler: its request for the newest
// (Continue's tooltip) can answer at once (a save just loaded), and a reset
// after it forgot save 0, so Continue co-op campaign loaded the campaign's
// second newest (coop-continue-campaign, 2026-12-07).
@addField(SingleplayerMenuGameController)
private let m_tandemShots: wref<inkCanvas>;

@wrapMethod(SingleplayerMenuGameController)
protected cb func OnSavesForLoadReady(saves: array<String>) -> Bool {
  let count = ArraySize(saves);
  TandemCampaignNative.SavesReset(count);
  let result = wrappedMethod(saves);
  this.TandemReadSaves(count);
  return result;
}

@addMethod(SingleplayerMenuGameController)
private func TandemReadSaves(count: Int32) -> Void {
  let root = this.GetRootCompoundWidget();
  if !IsDefined(root) {
    return;
  }
  if IsDefined(this.m_tandemShots) {
    this.m_tandemShots.RemoveAllChildren();
  } else {
    let shots = new inkCanvas();
    shots.SetName(n"tandem_saves");
    shots.SetSize(Vector2(0.0, 0.0));
    shots.SetVisible(false);
    shots.SetInteractive(false);
    shots.Reparent(root);
    this.m_tandemShots = shots;
  }
  // The newest (0) too: the game asks for it only for Continue's tooltip,
  // when that exists (else on hovering Continue).
  let handler = this.GetSystemRequestsHandler();
  let i = 0;
  while i < count && i < 40 {
    let image = new inkImage();
    image.SetSize(Vector2(8.0, 8.0));
    image.Reparent(this.m_tandemShots);
    handler.RequestSavedGameScreenshot(i, image);
    i += 1;
  }
  TandemNative.Log(s"campaign: reading the metadata of \(count) save(s)");
}

@wrapMethod(SingleplayerMenuGameController)
protected cb func OnSaveMetadataReady(info: ref<SaveMetadataInfo>) -> Bool {
  let result = wrappedMethod(info);
  if IsDefined(info) {
    if info.isValid {
      TandemCampaignNative.SaveSeen(info.saveIndex, info.playthroughID, Cast<Float>(info.playthroughTime), Cast<Float>(info.level), info.locationName, info.timestamp, info.isModded);
    } else {
      TandemCampaignNative.SaveInvalid(info.saveIndex);
    }
  }
  return result;
}

// A save of the list, loaded (the co-op campaign, a host's V from last
// time), as the game's own load list loads one.
@addMethod(SingleplayerMenuGameController)
private func TandemLoad(save: TandemSave) -> Void {
  TandemCampaignNative.Loading(save.index);
  if save.modded {
    this.LoadModdedSave(save.index);
  } else {
    this.LoadSaveInGame(save.index);
  }
}

// Continue co-op campaign: its newest save, hosted as it loads (whatever
// the campaign rule says: the player asked for co-op).
@addMethod(SingleplayerMenuGameController)
private func TandemContinueCampaign() -> Void {
  let save = TandemCampaignNative.CampaignSave();
  if save.index < 0 {
    TandemNative.Log("coop: main menu: no co-op campaign to continue");
    return;
  }
  TandemNative.StartHost(0);
  TandemNative.Log(s"coop: main menu: continuing the co-op campaign: save \(save.index) (level \(save.level), \(save.location))");
  this.TandemLoad(save);
}

// Esc goes up one of our pages instead of asking to quit.
@wrapMethod(SingleplayerMenuGameController)
protected cb func OnGlobalRelease(e: ref<inkPointerEvent>) -> Bool {
  // 2.51's mod verification popup holds the menu's input (the game's own
  // handler returns at once): ours too, the page stays where it is.
  if IsDefined(this.m_tandem) && !this.m_isInputBlockedByModVerifLoadingPopup {
    let key = "";
    let step = this.m_tandem.StepOf(e, this.m_menuListController, key);
    if step != 0 {
      e.Handle();
      this.m_tandemStep = step;
      this.m_tandemStepKey = key;
      this.TandemGo(this.m_tandem.page, this.m_tandem.cursor);
      return true;
    }
    let back = this.m_tandem.Back(e);
    if back > 0 {
      e.Handle();
      if back == 2 {
        this.PlaySound(n"Button", n"OnPress");
        this.TandemUp();
      }
      return true;
    }
  }
  return wrappedMethod(e);
}

// The latest save's preview belongs to Continue, not to our first items.
@wrapMethod(SingleplayerMenuGameController)
protected cb func OnContinueButtonEnter(evt: ref<inkPointerEvent>) -> Bool {
  if IsDefined(this.m_tandem) && NotEquals(this.m_tandem.page, TandemCoopPage.Root) && NotEquals(this.m_tandem.page, TandemCoopPage.Host) && NotEquals(this.m_tandem.page, TandemCoopPage.Save) {
    return false;
  }
  return wrappedMethod(evt);
}

@addMethod(SingleplayerMenuGameController)
private func TandemGo(page: TandemCoopPage, opt cursor: Int32) -> Void {
  if !this.m_tandem.Defer(page, this, cursor) && this.m_tandem.TakeSwitch() {
    this.TandemShowPage();
  }
}

@addMethod(SingleplayerMenuGameController)
private func TandemUp() -> Void {
  if !this.m_tandem.DeferUp(this) && this.m_tandem.TakeSwitch() {
    this.TandemShowPage();
  }
}

// Only our items on our pages (TandemCoopMenu.Tidy), the cursor back on
// the page's row when the list was rebuilt.
@addMethod(SingleplayerMenuGameController)
private func TandemTidy() -> Void {
  if this.m_tandem.Tidy(this.m_menuListController) {
    this.TandemCursor();
  }
}

@addMethod(SingleplayerMenuGameController)
private func TandemShowPage() -> Void {
  this.ShowActionsList();
  this.TandemTidy();
  this.m_tandem.Refresh();
  TandemNative.Log(s"coop: main menu page \(TandemCoopMenu.PageName(this.m_tandem.page)):\(this.m_tandem.ItemsText())");
}

@addMethod(SingleplayerMenuGameController)
protected cb func OnTandemDeferred(proxy: ref<inkAnimProxy>) -> Bool {
  if !IsDefined(this.m_tandem) {
    return true;
  }
  this.m_tandem.TakeStep(this.m_tandemStep, this.m_tandemStepKey);
  this.m_tandemStep = 0;
  if this.m_tandem.TakeSwitch() {
    this.TandemShowPage();
    this.m_tandem.Settle(this, this.IsUsingDPadCursor());
  } else if this.m_tandem.TakeSettle() {
    this.TandemCursor();
    this.m_tandem.snap = false;
  }
  // No game had the code: its popup again, over the Join list just shown.
  if this.m_tandem.askAgain {
    this.m_tandem.askAgain = false;
    this.TandemAskAddress();
  }
  return true;
}

@addMethod(SingleplayerMenuGameController)
protected cb func OnTandemTick(proxy: ref<inkAnimProxy>) -> Bool {
  if !IsDefined(this.m_tandem) {
    return false;
  }
  TandemCampaignNative.SavesCheck();
  this.TandemTidy();
  // The code the V page is open for: no game has it, said at once and asked
  // again; nothing loads.
  if !IsDefined(this.m_tandem.inputToken) && this.m_tandem.AskedStep() == 2 && Equals(this.m_tandem.page, TandemCoopPage.Save) {
    // (Its popup opens once the Join list shows: OnTandemDeferred.)
    this.m_tandem.askAgain = true;
    this.TandemUp();
  }
  this.m_tandem.Refresh();
  if !this.m_tandem.switching && !IsDefined(this.m_tandem.inputToken) && this.m_tandem.Offered() != this.m_tandem.builtOffer {
    TandemNative.Log(s"coop: main menu: the saves' list came: page \(TandemCoopMenu.PageName(this.m_tandem.page)) built again");
    this.TandemGo(this.m_tandem.page, this.m_tandem.cursor);
  }
  let command = TandemNative.TakeCommand();
  if StrBeginsWith(command, "coop") {
    this.TandemCommand(command);
  } else if StrLen(command) > 0 {
    TandemNative.Log(s"main menu: not in a game: \(command)");
  }
  return true;
}

// The session the page stands for, chosen as its save is picked. False
// (and said in a popup): it cannot be (a code with no relay set).
@addMethod(SingleplayerMenuGameController)
private func TandemChoose() -> Bool {
  if Equals(this.m_tandem.page, TandemCoopPage.Host) {
    return TandemNative.StartHost(this.m_tandem.port);
  }
  if Equals(this.m_tandem.page, TandemCoopPage.Save) && StrLen(this.m_tandem.joinHostId) > 0 {
    if !TandemNative.JoinByHost(this.m_tandem.joinHostId) {
      TandemNative.Log("coop: main menu: a host ID needs a relay (popup)");
      GenericMessageNotification.Show(this, TandemText.Get("Menu-Join"), TandemText.Get("Popup-NeedsRelay"), GenericMessageNotificationType.OK);
      return false;
    }
    TandemNative.ChooseArrival();
    return true;
  }
  if Equals(this.m_tandem.page, TandemCoopPage.Save) {
    if !this.TandemProbeAnswered() {
      return false;
    }
    if StrLen(this.m_tandem.asked) > 0 && TandemNative.CodeState(this.m_tandem.asked) < 1 {
      // Not found yet: the tick says it when there is no such game.
      TandemNative.Log("coop: main menu: the code is still being asked: not loading");
      return false;
    }
    if !TandemCoop.ChooseJoin(this.m_tandem.target) {
      TandemNative.Log(s"coop: main menu: \(TandemCoop.InLog(this.m_tandem.target)) not joined: a join code needs a relay (popup)");
      GenericMessageNotification.Show(this, TandemText.Get("Menu-Join"), TandemText.Get("Popup-NeedsRelay"), GenericMessageNotificationType.OK);
      return false;
    }
    // Once in, our V goes beside the host, no prompt (Travel.reds).
    TandemNative.ChooseArrival();
  }
  return true;
}

// The game's own New Game (the main menu's New game: difficulty, lifepath,
// character creation), the session already chosen: it starts as the new V's
// world loads (TandemSystem.OnPlayerAttach), as a save's load would.
@addMethod(SingleplayerMenuGameController)
private func TandemNewGame() -> Void {
  let status = TandemNative.SessionStatus();
  TandemNative.Log(s"coop: main menu: a new game, the session (role \(status.role)) starts as its world loads");
  TandemCampaignNative.Loading(-1);
  this.m_menuEventDispatcher.SpawnEvent(n"OnNewGame");
}

// Join a game: the recent hosts' page, or straight to the code's popup
// when there is none to pick (one step less).
@addMethod(SingleplayerMenuGameController)
private func TandemJoinPage() -> Void {
  let recent = TandemNative.RecentHosts();
  if ArraySize(recent) == 0 && StrLen(TandemCoopMenu.Copied()) == 0 {
    this.TandemAskAddress();
  } else {
    this.TandemGo(TandemCoopPage.Join);
  }
}

@addMethod(SingleplayerMenuGameController)
private func TandemActivate(item: ref<TandemMenuItem>) -> Bool {
  let action = item.coop;
  TandemNative.Log(s"coop: main menu: \(item.label)");
  if Equals(action, TandemCoopAction.OpenCoop) {
    this.TandemGo(TandemCoopPage.Coop);
    let problems = TandemCoop.ProblemsText();
    if StrLen(problems) > 0 {
      GenericMessageNotification.Show(this, TandemText.Get("Popup-CoopOff"), problems, GenericMessageNotificationType.OK);
    }
  } else if Equals(action, TandemCoopAction.Report) {
    GenericMessageNotification.Show(this, TandemText.Get("Popup-Report"), TandemCoop.ReportText(), GenericMessageNotificationType.OK);
  } else if Equals(action, TandemCoopAction.Back) {
    this.TandemUp();
  } else if Equals(action, TandemCoopAction.HostPage) {
    if !this.TandemAskName(action) {
      this.m_tandem.port = 0;
      this.TandemGo(TandemCoopPage.Host);
    }
  } else if Equals(action, TandemCoopAction.NewHost) {
    if !this.TandemAskName(action) {
      TandemNative.StartHost(0);
      this.TandemNewGame();
    }
  } else if Equals(action, TandemCoopAction.JoinPage) {
    if !this.TandemAskName(action) {
      this.TandemJoinPage();
    }
  } else if Equals(action, TandemCoopAction.JoinAddress) {
    if !this.TandemAskName(action) {
      this.TandemAskDirect();
    }
  } else if Equals(action, TandemCoopAction.EnterAddress) {
    this.TandemAskAddress();
  } else if Equals(action, TandemCoopAction.JoinCopied) {
    // As the code typed: then the V to play.
    TandemNative.Log(s"coop: main menu: the copied code");
    this.m_tandem.hostKey = TandemCoop.KeyOf(item.code);
    this.m_tandem.hostName = "";
    this.m_tandem.lastCode = "";
    this.m_tandem.joinHostId = "";
    this.m_tandem.target = item.code;
    this.m_tandem.Ask(item.code, false);
    this.TandemGo(TandemCoopPage.Save);
  } else if Equals(action, TandemCoopAction.JoinRecent) {
    this.m_tandem.hostKey = item.hostKey;
    this.m_tandem.hostName = item.hostName;
    this.m_tandem.joinHostId = "";
    if item.presence == 2 {
      // Online and open: joined by its ID, no code.
      TandemNative.Log(s"coop: main menu: \(item.hostName) is joinable: by its host ID");
      this.m_tandem.joinHostId = item.hostId;
      this.m_tandem.target = "";
      this.TandemGo(TandemCoopPage.Save);
    } else if StrLen(item.code) > 0 {
      // Joined by a code: today's, asked for (the last one as the empty answer).
      this.m_tandem.lastCode = item.code;
      this.TandemAskCodeOf();
    } else if item.reach == 0 {
      // By address, and its probe went unanswered: no save is loaded for a
      // host that is not there (tried again when the Join list opens).
      TandemNative.Log(s"coop: main menu: \(item.hostName) at \(item.target) did not answer its probe: not loading");
      GenericMessageNotification.Show(this, TandemText.Get("Menu-Join"), TandemText.F("Popup-HostUnreachable", item.hostName, item.target), GenericMessageNotificationType.OK);
    } else {
      // By address: its probe must have answered when the save is picked.
      // Not answered yet, it is probed now on a thread of its own: a host
      // with an ID the relay did not vouch for (none set, or not open) is
      // never in the list's probes, and one by address alone may wait there
      // behind older hosts at 1.5 s each (a remembered V's pick refused,
      // "probe not back yet", sweep 2026-12-22).
      this.m_tandem.target = item.target;
      this.m_tandem.probed = item.target;
      let host = TandemNative.ParseAddress(item.target);
      if StrLen(item.target) > 0 && TandemNative.AddressReachable(host.address, host.port) != 1 {
        TandemNative.ProbeAddress(host.address, host.port);
      }
      this.TandemGo(TandemCoopPage.Save);
    }
  } else if Equals(action, TandemCoopAction.LobbyPage) {
    if !this.TandemAskName(action) {
      this.TandemGo(TandemCoopPage.Lobby);
    }
  } else if Equals(action, TandemCoopAction.LobbyRefresh) {
    TandemLobby.Refresh();
  } else if Equals(action, TandemCoopAction.LobbyMore) {
    this.m_tandem.lobbyFrom += 6;
    this.TandemGo(TandemCoopPage.Lobby);
  } else if Equals(action, TandemCoopAction.LobbyJoin) {
    if StrLen(item.why) > 0 {
      GenericMessageNotification.Show(this, TandemText.Get("Menu-Lobby"), TandemText.F("Popup-LobbyNotJoinable", item.hostName, item.why), GenericMessageNotificationType.OK);
    } else {
      // Joined by its join code, the usual way: then the V to play.
      TandemNative.Log(s"coop: main menu: public session of \(item.hostName): by its code \(item.code)");
      this.m_tandem.hostName = item.hostName;
      this.m_tandem.hostKey = TandemCoop.KeyOf(item.code);
      this.m_tandem.joinHostId = "";
      this.m_tandem.lastCode = "";
      this.m_tandem.target = item.code;
      this.TandemGo(TandemCoopPage.Save);
    }
  } else if Equals(action, TandemCoopAction.Public) {
    TandemCoop.TogglePublic();
    this.TandemGo(this.m_tandem.page, this.m_tandem.RowOfAction(TandemCoopAction.Public));
  } else if Equals(action, TandemCoopAction.ContinueCampaign) {
    if !this.TandemAskName(action) {
      this.TandemContinueCampaign();
    }
  } else if Equals(action, TandemCoopAction.LastV) {
    let last = TandemCampaignNative.LastV(this.m_tandem.hostKey);
    if last.index >= 0 && this.TandemChoose() {
      TandemNative.Log(s"coop: main menu: joining with your V from last time: save \(last.index) (level \(last.level), \(last.location))");
      this.TandemLoad(last);
    }
  } else if Equals(action, TandemCoopAction.NewV) {
    if this.TandemChoose() {
      this.TandemNewGame();
    }
  } else if Equals(action, TandemCoopAction.Continue) {
    if !this.TandemChoose() {
      return true;
    }
    // The vanilla Continue: the latest save (with its "made with mods" prompt).
    let load = new PauseMenuListItemData();
    load.action = PauseMenuAction.QuickLoad;
    return this.HandleMenuItemActivate(load);
  } else if Equals(action, TandemCoopAction.LoadGame) {
    if !this.TandemChoose() {
      return true;
    }
    // The vanilla Load game: the game's own list of saves (which one is
    // learnt from its playthrough time: CampaignNatives.reds).
    TandemCampaignNative.Loading(-1);
    this.m_menuEventDispatcher.SpawnEvent(n"OnLoadGame");
  } else if Equals(action, TandemCoopAction.Solo) {
    TandemNative.Leave();
    this.TandemGo(TandemCoopPage.Root);
  } else if Equals(action, TandemCoopAction.Settings) {
    this.TandemGo(TandemCoopPage.Settings);
  } else if Equals(action, TandemCoopAction.ScreenPage) {
    this.TandemGo(TandemCoopPage.Screen);
  } else if Equals(action, TandemCoopAction.MorePage) {
    this.TandemGo(TandemCoopPage.More);
  } else if Equals(action, TandemCoopAction.Setting) {
    if TandemSettings.Kind(item.target) == 2 {
      this.TandemAskSetting(item.target);
    } else {
      TandemSettings.Set(item.target, TandemSettings.Step(item.target, true, true));
      this.TandemGo(this.m_tandem.page, this.m_tandem.RowOf(item.target));
    }
  }
  return true;
}

// A typed setting: the game's message popup with Codeware's text field.
@addMethod(SingleplayerMenuGameController)
private func TandemAskSetting(key: String) -> Void {
  this.m_tandem.settingKey = key;
  this.m_tandem.inputToken = GenericMessageNotification.ShowInput(this, TandemSettings.Title(key), TandemSettings.Prompt(key), GenericMessageNotificationType.ConfirmCancel);
  this.m_tandem.inputToken.RegisterListener(this, n"OnTandemSetting");
}

@addMethod(SingleplayerMenuGameController)
protected cb func OnTandemSetting(data: ref<inkGameNotificationData>) -> Bool {
  this.m_tandem.inputToken = null;
  let close = data as GenericMessageNotificationCloseData;
  if !IsDefined(close) {
    return false;
  }
  if NotEquals(close.result, GenericMessageNotificationResult.Confirm) {
    this.m_tandem.swallowBack = 2;
    return true;
  }
  if !TandemSettings.Set(this.m_tandem.settingKey, close.input) {
    GenericMessageNotification.Show(this, TandemSettings.Title(this.m_tandem.settingKey), TandemSettings.Refusal(this.m_tandem.settingKey, close.input), GenericMessageNotificationType.OK);
  }
  this.TandemGo(this.m_tandem.page, this.m_tandem.RowOf(this.m_tandem.settingKey));
  return true;
}

// The first co-op use with the default name (V): the game's message popup
// with Codeware's text field asks for one, once a game run, before the page
// the player picked. False: no need, go on.
@addMethod(SingleplayerMenuGameController)
private func TandemAskName(then: TandemCoopAction) -> Bool {
  if !TandemNative.NameToAsk() {
    return false;
  }
  TandemNative.NameAsked(true);
  this.m_tandem.nameFor = then;
  this.TandemNamePopup(TandemText.Get("Name-Ask"));
  TandemNative.Log("coop: main menu: asking for a name (still the default)");
  return true;
}

@addMethod(SingleplayerMenuGameController)
private func TandemNamePopup(message: String) -> Void {
  this.m_tandem.naming = true;
  this.m_tandem.inputToken = GenericMessageNotification.ShowInput(this, TandemText.Get("Name-Title"), message, GenericMessageNotificationType.ConfirmCancel);
  this.m_tandem.inputToken.RegisterListener(this, n"OnTandemName");
}

@addMethod(SingleplayerMenuGameController)
protected cb func OnTandemName(data: ref<inkGameNotificationData>) -> Bool {
  if !this.m_tandem.naming {
    return true; // answered already (coop name answer)
  }
  this.m_tandem.inputToken = null;
  this.m_tandem.naming = false;
  let close = data as GenericMessageNotificationCloseData;
  if !IsDefined(close) {
    return false;
  }
  if Equals(close.result, GenericMessageNotificationResult.Confirm) {
    if !TandemCoop.TakeName(close.input) {
      // Asked again, saying why: one popup at a time.
      this.TandemNamePopup(TandemSettings.Refusal("name", close.input));
      return true;
    }
  } else {
    // Cancelled: V for this game run (asked again at the next launch).
    TandemNative.Log("coop: name prompt cancelled: the default for now");
    this.m_tandem.swallowBack = 2;
  }
  // On to the page the player picked.
  if Equals(this.m_tandem.nameFor, TandemCoopAction.HostPage) {
    this.m_tandem.port = 0;
    this.TandemGo(TandemCoopPage.Host);
  } else if Equals(this.m_tandem.nameFor, TandemCoopAction.NewHost) {
    TandemNative.StartHost(0);
    this.TandemNewGame();
  } else if Equals(this.m_tandem.nameFor, TandemCoopAction.ContinueCampaign) {
    this.TandemContinueCampaign();
  } else if Equals(this.m_tandem.nameFor, TandemCoopAction.JoinAddress) {
    this.TandemAskDirect();
  } else if Equals(this.m_tandem.nameFor, TandemCoopAction.LobbyPage) {
    this.TandemGo(TandemCoopPage.Lobby);
  } else {
    this.TandemJoinPage();
  }
  return true;
}

// The game's message popup with Codeware's text field: a code or an address
// typed afresh.
@addMethod(SingleplayerMenuGameController)
private func TandemAskAddress() -> Void {
  this.m_tandem.hostKey = "";
  this.m_tandem.hostName = "";
  this.m_tandem.lastCode = "";
  this.m_tandem.joinHostId = "";
  this.m_tandem.inputToken = GenericMessageNotification.ShowInput(this, TandemText.Get("Menu-Join"), this.m_tandem.CodePrompt(), GenericMessageNotificationType.ConfirmCancel);
  this.m_tandem.inputToken.RegisterListener(this, n"OnTandemAddress");
}

// A recent host joined by a join code: today's, in the same popup.
@addMethod(SingleplayerMenuGameController)
private func TandemAskCodeOf() -> Void {
  this.m_tandem.inputToken = GenericMessageNotification.ShowInput(this, TandemText.Get("Menu-Join"), TandemCoop.CodeOfPrompt(this.m_tandem), GenericMessageNotificationType.ConfirmCancel);
  this.m_tandem.inputToken.RegisterListener(this, n"OnTandemAddress");
}

@addMethod(SingleplayerMenuGameController)
protected cb func OnTandemAddress(data: ref<inkGameNotificationData>) -> Bool {
  this.m_tandem.inputToken = null;
  let close = data as GenericMessageNotificationCloseData;
  if !IsDefined(close) {
    return false;
  }
  if NotEquals(close.result, GenericMessageNotificationResult.Confirm) {
    this.m_tandem.swallowBack = 2;
    return true;
  }
  let typed = TandemCoop.Typed(this.m_tandem, close.input);
  let target = TandemCoop.Resolve(typed);
  TandemNative.Log(s"coop: main menu: typed \(TandemCoop.InLog(target))");
  if StrLen(target) == 0 {
    GenericMessageNotification.Show(this, TandemText.Get("Menu-Join"), TandemText.F("Popup-NotATarget", typed), GenericMessageNotificationType.OK);
    return true;
  }
  this.m_tandem.target = target;
  this.m_tandem.Ask(target, false);
  if StrLen(this.m_tandem.hostKey) == 0 {
    this.m_tandem.hostKey = TandemCoop.KeyOf(target);
  }
  this.TandemGo(TandemCoopPage.Save);
  return true;
}

// Join by address: the popup, then the save to join with.
@addMethod(SingleplayerMenuGameController)
private func TandemAskDirect() -> Void {
  this.m_tandem.inputToken = GenericMessageNotification.ShowInput(this, TandemText.Get("Menu-JoinAddress"), TandemCoop.DirectPrompt(), GenericMessageNotificationType.ConfirmCancel);
  this.m_tandem.inputToken.RegisterListener(this, n"OnTandemDirect");
}

@addMethod(SingleplayerMenuGameController)
protected cb func OnTandemDirect(data: ref<inkGameNotificationData>) -> Bool {
  this.m_tandem.inputToken = null;
  let close = data as GenericMessageNotificationCloseData;
  if !IsDefined(close) {
    return false;
  }
  if NotEquals(close.result, GenericMessageNotificationResult.Confirm) {
    this.m_tandem.swallowBack = 2;
    return true;
  }
  this.TandemJoinDirect(close.input);
  return true;
}

@addMethod(SingleplayerMenuGameController)
private func TandemJoinDirect(typed: String) -> Void {
  let target = TandemCoop.TakeAddress(typed);
  if StrLen(target) == 0 {
    GenericMessageNotification.Show(this, TandemText.Get("Menu-JoinAddress"), TandemCoop.DirectRefusal(TandemCoop.DirectText(typed)), GenericMessageNotificationType.OK);
    return;
  }
  this.m_tandem.target = target;
  this.m_tandem.hostKey = target;
  this.m_tandem.hostName = "";
  this.m_tandem.joinHostId = "";
  // Probed while a save is picked: none loads for a game that is not there.
  this.m_tandem.probed = target;
  let host = TandemNative.ParseAddress(target);
  TandemNative.ProbeAddress(host.address, host.port);
  this.TandemGo(TandemCoopPage.Save);
}

// The typed address's probe answered (or the target is not a typed
// address); else a popup says why, nothing loads, and it is probed again.
@addMethod(SingleplayerMenuGameController)
private func TandemProbeAnswered() -> Bool {
  let target = this.m_tandem.target;
  if NotEquals(this.m_tandem.probed, target) || StrLen(target) == 0 {
    return true;
  }
  let host = TandemNative.ParseAddress(target);
  let reach = TandemNative.AddressReachable(host.address, host.port);
  if reach == 1 {
    return true;
  }
  if reach == 0 {
    TandemNative.Log(s"coop: main menu: \(target) did not answer its probe: not loading");
    GenericMessageNotification.Show(this, TandemText.Get("Menu-JoinAddress"), TandemText.F("Popup-AddressUnreachable", target), GenericMessageNotificationType.OK);
    TandemNative.ProbeAddress(host.address, host.port);
  } else {
    TandemNative.Log(s"coop: main menu: \(target) probe not back yet: not loading");
    GenericMessageNotification.Show(this, TandemText.Get("Menu-JoinAddress"), TandemText.F("Popup-AddressChecking", target), GenericMessageNotificationType.OK);
  }
  return false;
}

// tools/game.sh cmd coop ...: coop menu PAGE | coop menu shown | coop pick
// TEXT | coop host [PORT] | coop join ADDRESS | coop address [TEXT] | coop
// solo | coop status.
@addMethod(SingleplayerMenuGameController)
private func TandemCommand(command: String) -> Void {
  let words = StrSplit(command, " ");
  let verb = "status";
  let arg = "";
  if ArraySize(words) > 1 {
    verb = words[1];
  }
  if ArraySize(words) > 2 {
    arg = StrAfterFirst(command, s"\(verb) ");
  }
  if Equals(verb, "menu") && Equals(arg, "shown") {
    this.m_tandem.LogShown(this.m_menuListController, this.IsUsingDPadCursor());
  } else if Equals(verb, "menu") {
    this.TandemGo(TandemCoopMenu.PageOf(arg));
  } else if Equals(verb, "pick") {
    let item = this.m_tandem.Find(arg);
    if IsDefined(item) {
      this.TandemActivate(item);
    } else {
      TandemNative.Log(s"coop: main menu: no item \(arg) on page \(TandemCoopMenu.PageName(this.m_tandem.page)):\(this.m_tandem.ItemsText())");
    }
  } else if Equals(verb, "host") {
    this.m_tandem.port = StringToInt(arg, 0);
    this.TandemGo(TandemCoopPage.Host);
  } else if Equals(verb, "join") {
    let target = TandemCoop.Resolve(arg);
    if StrLen(target) == 0 {
      TandemNative.Log(s"coop: main menu: not an address: \(arg)");
    } else {
      this.m_tandem.target = target;
      this.m_tandem.Ask(target, false);
      this.m_tandem.hostKey = TandemCoop.KeyOf(target);
      this.m_tandem.hostName = "";
      this.m_tandem.joinHostId = "";
      this.TandemGo(TandemCoopPage.Save);
    }
  } else if Equals(verb, "continue") {
    // The game's own Continue, with no co-op choice of the menu's (a co-op
    // campaign opens by its rule as it loads).
    TandemNative.Log("coop: main menu: the game's own Continue");
    let load = new PauseMenuListItemData();
    load.action = PauseMenuAction.QuickLoad;
    this.HandleMenuItemActivate(load);
  } else if Equals(verb, "newgame") {
    this.TandemPlainNewGame();
  } else if Equals(verb, "campaign") {
    let save = TandemCampaignNative.CampaignSave();
    TandemNative.Log(TandemCampaignNative.CampaignReport());
    let which = "none";
    if save.index >= 0 {
      which = s"save \(save.index) (level \(save.level), \(save.location))";
    }
    TandemNative.Log(s"campaign: the co-op campaign to continue: \(which)");
  } else if Equals(verb, "address") {
    // Join by address's answer, without the popup (empty: the last one).
    this.TandemJoinDirect(arg);
  } else if Equals(verb, "solo") || Equals(verb, "leave") {
    TandemNative.Leave();
    this.TandemGo(TandemCoopPage.Root);
  } else if Equals(verb, "report") {
    TandemNative.Log(s"coop: report: \(TandemNative.WriteReport())");
  } else if TandemCoop.LobbyCommand(command) {
  } else if TandemCoop.AnswerName(this.m_tandem, command) {
  } else if TandemSettings.Command(command) {
    if this.m_tandem.OnSettings() {
      this.TandemGo(this.m_tandem.page, this.m_tandem.cursor);
    }
  } else {
    TandemCoop.LogStatus();
    TandemNative.Log(s"coop: main menu page \(TandemCoopMenu.PageName(this.m_tandem.page)):\(this.m_tandem.ItemsText())");
  }
}

// ---- the pause menu ----

@addField(PauseMenuGameController)
public let m_tandem: ref<TandemCoopMenu>;

// Left or right on a setting's row (OnGlobalRelease), until the page is built
// again (OnTandemDeferred).
@addField(PauseMenuGameController)
private let m_tandemStep: Int32;

@addField(PauseMenuGameController)
private let m_tandemStepKey: String;

@wrapMethod(PauseMenuGameController)
protected cb func OnInitialize() -> Bool {
  this.m_tandem = TandemCoopMenu.Create(true);
  let result = wrappedMethod();
  this.RegisterToGlobalInputCallback(n"OnPostOnPress", this, n"OnTandemPress");
  this.m_tandem.CreatePanel(this.GetRootCompoundWidget(), this);
  this.m_tandem.Refresh();
  return result;
}

@addMethod(PauseMenuGameController)
protected cb func OnTandemPress(e: ref<inkPointerEvent>) -> Bool {
  if IsDefined(this.m_tandem) {
    this.m_tandem.Press(e, this.m_menuListController);
  }
  return false;
}

@wrapMethod(PauseMenuGameController)
protected cb func OnUninitialize() -> Bool {
  if IsDefined(this.m_tandem) {
    this.UnregisterFromGlobalInputCallback(n"OnPostOnPress", this, n"OnTandemPress");
    this.m_tandem.Stop();
  }
  return wrappedMethod();
}

@wrapMethod(PauseMenuGameController)
private func PopulateMenuItemList() -> Void {
  let root = !IsDefined(this.m_tandem) || Equals(this.m_tandem.page, TandemCoopPage.Root);
  let system = this.CoopSystem();
  if !IsDefined(this.m_tandem) || !IsDefined(system) {
    if root {
      wrappedMethod();
    }
    return;
  }
  this.m_tandem.difficulty = TandemSettings.GameDifficulty(system.GetGameInstance());
  this.m_tandem.Build(0, system.InSession());
  if root {
    this.TandemPlaceAfterLoad(this.m_tandem.items);
    wrappedMethod();
  }
  if !root || !this.TandemPlaced() {
    for item in this.m_tandem.items {
      this.m_menuListController.PushData(item);
    }
  }
  this.m_menuListController.Refresh();
  if !root {
    this.TandemCursor();
  }
}

// Left and right on a setting's row step it, where the game's own handler
// would take the cursor to the list's ends.
// The callback only notes the step and asks for the page again, as Esc does.
@wrapMethod(PauseMenuGameController)
protected cb func OnGlobalRelease(e: ref<inkPointerEvent>) -> Bool {
  if IsDefined(this.m_tandem) {
    let key = "";
    let step = this.m_tandem.StepOf(e, this.m_menuListController, key);
    if step != 0 {
      e.Handle();
      // (As the game's own handler: the stick no longer moves the cursor.)
      this.m_dpadInputReceived = true;
      this.m_tandemStep = step;
      this.m_tandemStepKey = key;
      this.TandemGo(this.m_tandem.page, this.m_tandem.cursor);
      return true;
    }
  }
  return wrappedMethod(e);
}

// The cursor on the page's row (the first, or the one just changed).
@addMethod(PauseMenuGameController)
private func TandemCursor() -> Void {
  let row = this.m_tandem.Cursor();
  this.m_menuListController.SetSelectedIndex(row);
  this.SetCursorOverWidget(inkCompoundRef.GetWidgetByIndex(this.m_menuList, row), 0.0, this.m_tandem.snap || this.IsUsingDPadCursor());
}

// The co-op menu's "set aside" popup's token (TandemActivate).
@addField(PauseMenuGameController)
private let m_tandemAsideToken: ref<inkGameNotificationToken>;

// Yes: every record waiting but this session's is set aside (renamed, the
// files kept), said in a popup; anything else keeps them waiting.
@addMethod(PauseMenuGameController)
protected cb func OnTandemSetAsideAnswer(data: ref<inkGameNotificationData>) -> Bool {
  this.m_tandemAsideToken = null;
  let close = data as GenericMessageNotificationCloseData;
  if !IsDefined(close) || NotEquals(close.result, GenericMessageNotificationResult.Yes) {
    TandemNative.Log("coop: pause menu: the records waiting are kept");
    return true;
  }
  let count = TandemWorldOverlay.RecordsSetAside();
  TandemNative.Log(s"coop: pause menu: \(count) record(s) waiting set aside");
  if IsDefined(this.m_tandem) {
    this.TandemGo(TandemCoopPage.Coop);
  }
  GenericMessageNotification.Show(this, TandemText.Get("Menu-SetAside"), TandemText.F("HostWorld-SetAside", s"\(count)"), GenericMessageNotificationType.OK);
  return true;
}

// The pause menu's Exit as a guest (progression.md, decision 7): held here,
// re-run once our V is saved (Saves.reds), or at once when the player says
// to exit without the save. The popup's token, and the item to re-run.
@addField(PauseMenuGameController)
private let m_tandemExitToken: ref<inkGameNotificationToken>;

@addField(PauseMenuGameController)
private let m_tandemExitIndex: Int32;

@addField(PauseMenuGameController)
private let m_tandemExitTarget: ref<ListItemController>;

// The host's question, its guests still here: the exit it asked for (1 the
// main menu, 2 the desktop; 0: the question is the save's).
@addField(PauseMenuGameController)
private let m_tandemExitHost: Int32;

// The re-run's pass through to the game's own Exit.
@addField(PauseMenuGameController)
private let m_tandemExitPass: Bool;

@wrapMethod(PauseMenuGameController)
protected cb func OnMenuItemActivated(index: Int32, target: ref<ListItemController>) -> Bool {
  TandemNative.HookRan(n"Coop.PauseMenuGameController.OnMenuItemActivated");
  let item = target.GetData() as TandemMenuItem;
  if !IsDefined(item) {
    let data = target.GetData() as PauseMenuListItemData;
    let exiting = IsDefined(data) && (Equals(data.action, PauseMenuAction.ExitToMainMenu) || Equals(data.action, PauseMenuAction.ExitGame));
    if exiting && !this.m_tandemExitPass && this.TandemHoldExit(data.action, index, target) {
      return true;
    }
    this.m_tandemExitPass = false;
    // Back to the main menu: a co-op choice made in game was for this game.
    if IsDefined(data) && Equals(data.action, PauseMenuAction.ExitToMainMenu) {
      TandemNative.ResetChoice();
    }
    return wrappedMethod(index, target);
  }
  this.PlaySound(n"Button", n"OnPress");
  this.TandemActivate(item);
  return true;
}

// A guest's save in a session (progression.md, "A guest's save in a
// session"): the game's save keys save our V alone, never the host's world.
// Each wrap only asks TandemProgress.AskSave (an atomic, any thread), which
// holds the save for Saves.reds' tick when it is ours; anyone else's is the
// game's own, locks and all. The pause menu's Save would open the save list
// (a save of the world as it is): ours closes the menu instead, since the
// pause menu pauses our tick.
@wrapMethod(PauseMenuGameController)
private final func HandlePressToSaveGame(target: wref<inkWidget>) -> Void {
  if TandemProgress.AskSave() {
    this.PlaySound(n"Button", n"OnPress");
    this.m_menuEventDispatcher.SpawnEvent(n"OnClosePauseMenu");
    return;
  }
  wrappedMethod(target);
}

@wrapMethod(PauseMenuGameController)
private final func HandlePressToQuickSaveGame() -> Void {
  if TandemProgress.AskSave() {
    this.PlaySound(n"Button", n"OnPress");
    this.m_menuEventDispatcher.SpawnEvent(n"OnClosePauseMenu");
    return;
  }
  wrappedMethod();
}

// The quick save key in play (the HUD's menu controller).
@wrapMethod(gameuiInGameMenuGameController)
private final func HandleQuickSave() -> Void {
  if TandemProgress.AskSave() {
    return;
  }
  wrappedMethod();
}

// Esc in the pause menu is not the controller's input: the menu scenario
// takes it (MenuScenario_PauseMenu.OnBack, GoBack), which closes the whole
// pause menu from pause_menu, whatever the page. The scenario asks the
// pause menu first (TandemBackAnswer, below): one of our pages goes up a
// page, as the game's own sub-pages go back to pause_menu.
public class TandemBackAnswer extends IScriptable {
  public let taken: Bool;
}

@wrapMethod(MenuScenario_PauseMenu)
protected cb func OnBack() -> Bool {
  if Equals(this.m_currMenuName, n"pause_menu") && Equals(this.m_prevMenuName, n"None") {
    let answer = new TandemBackAnswer();
    let menus = this.GetMenusState();
    if IsDefined(menus) {
      menus.DispatchEvent(n"pause_menu", n"OnTandemBack", answer);
    }
    if answer.taken {
      return true;
    }
  }
  return wrappedMethod();
}

@wrapMethod(PauseMenuGameController)
protected cb func OnSetMenuEventDispatcher(menuEventDispatcher: wref<inkMenuEventDispatcher>) -> Bool {
  let result = wrappedMethod(menuEventDispatcher);
  if IsDefined(menuEventDispatcher) {
    menuEventDispatcher.RegisterToEvent(n"OnTandemBack", this, n"OnTandemBack");
  }
  return result;
}

// The scenario's Esc on one of our pages (0: not ours, the menu closes; 1:
// a popup had it; 2: up a page).
@addMethod(PauseMenuGameController)
protected cb func OnTandemBack(userData: ref<IScriptable>) -> Bool {
  let answer = userData as TandemBackAnswer;
  if !IsDefined(this.m_tandem) || !IsDefined(answer) {
    return false;
  }
  let back = this.m_tandem.BackPressed();
  if back == 0 {
    return false;
  }
  answer.taken = true;
  if back == 2 {
    this.PlaySound(n"Button", n"OnPress");
    this.TandemUp();
  }
  return true;
}

// Exit (to the main menu, to the desktop) while our V's session gains are
// not on disk: held (true), or false for the game's own Exit. This runs in
// the wrap above, a UI callback not proven to run on the game thread: it
// reads, opens a popup, and leaves what changes state to the tick (the
// held exit goes through TandemProgress.AskExit, a native that only
// stores it; Saves.reds takes it). The menu closes so that the world, and
// with it our tick, runs again for the leave steps.
@addMethod(PauseMenuGameController)
private func TandemHoldExit(action: PauseMenuAction, index: Int32, target: ref<ListItemController>) -> Bool {
  let system = this.CoopSystem();
  if !IsDefined(system) {
    return false;
  }
  let exit = Equals(action, PauseMenuAction.ExitGame) ? 2 : 1;
  if !system.ExitOwes() {
    // Nothing to save, but a session to end first: the main menu detaches
    // no player in 2.50, so the game's own Exit left a host hosting from the
    // main menu (exit-host). The tick ends it, says goodbye, then exits.
    if !system.InSession() {
      return false;
    }
    let guests = TandemCoop.GuestNames();
    if StrLen(guests) > 0 {
      this.PlaySound(n"Button", n"OnPress");
      TandemNative.Log(s"exit: \(TandemSaves.ExitName(exit)): the session would end for \(guests): asking");
      this.m_tandemExitHost = exit;
      this.m_tandemExitToken = GenericMessageNotification.Show(this, TandemText.Get("Exit-HostTitle"), TandemText.F("Exit-HostAsk", guests), GenericMessageNotificationType.YesNo);
      this.m_tandemExitToken.RegisterListener(this, n"OnTandemExitAnswer");
      return true;
    }
    TandemNative.Log(s"exit: \(TandemSaves.ExitName(exit)): the session ends first");
    TandemProgress.AskExit(exit);
    this.m_menuEventDispatcher.SpawnEvent(n"OnClosePauseMenu");
    return true;
  }
  let why = system.SaveBlocker();
  this.PlaySound(n"Button", n"OnPress");
  if StrLen(why) > 0 {
    // No save can be made now: the player chooses, exit anyway or stay.
    TandemNative.Log(s"exit: \(TandemSaves.ExitName(exit)): our V cannot be saved now (\(TandemText.English(why)); the game's locks: \(system.SaveLockNames())): asking");
    this.m_tandemExitIndex = index;
    this.m_tandemExitTarget = target;
    this.m_tandemExitToken = GenericMessageNotification.Show(this, TandemText.Get("Exit-Title"), TandemText.F("Exit-CannotSave", TandemText.Get(why)), GenericMessageNotificationType.YesNo);
    this.m_tandemExitToken.RegisterListener(this, n"OnTandemExitAnswer");
    return true;
  }
  TandemNative.Log(s"exit: \(TandemSaves.ExitName(exit)): held until our V is saved");
  TandemProgress.AskExit(exit);
  this.m_menuEventDispatcher.SpawnEvent(n"OnClosePauseMenu");
  return true;
}

// The answer: Yes exits without the save (the game's own Exit, re-run), or
// ends a host's session and exits; anything else stays in the game.
@addMethod(PauseMenuGameController)
protected cb func OnTandemExitAnswer(data: ref<inkGameNotificationData>) -> Bool {
  this.m_tandemExitToken = null;
  let close = data as GenericMessageNotificationCloseData;
  let target = this.m_tandemExitTarget;
  this.m_tandemExitTarget = null;
  let hostExit = this.m_tandemExitHost;
  this.m_tandemExitHost = 0;
  if !IsDefined(close) || NotEquals(close.result, GenericMessageNotificationResult.Yes) || (!IsDefined(target) && hostExit == 0) {
    TandemNative.Log("exit: the player stays");
    if IsDefined(this.m_tandem) {
      this.m_tandem.swallowBack = 2;
    }
    return true;
  }
  if hostExit != 0 {
    TandemNative.Log(s"exit: \(TandemSaves.ExitName(hostExit)): the host leaves its guests: the session ends first");
    TandemProgress.AskExit(hostExit);
    this.m_menuEventDispatcher.SpawnEvent(n"OnClosePauseMenu");
    return true;
  }
  TandemNative.Log("exit: the player exits without the save");
  this.m_tandemExitPass = true;
  this.OnMenuItemActivated(this.m_tandemExitIndex, target);
  return true;
}

@addMethod(PauseMenuGameController)
private func CoopSystem() -> ref<TandemSystem> {
  let owner = this.GetPlayerControlledObject();
  if !IsDefined(owner) {
    return null;
  }
  return TandemSystem.Of(owner.GetGame());
}

@addMethod(PauseMenuGameController)
private func TandemGo(page: TandemCoopPage, opt cursor: Int32) -> Void {
  if !this.m_tandem.Defer(page, this, cursor) && this.m_tandem.TakeSwitch() {
    this.TandemShowPage();
  }
}

@addMethod(PauseMenuGameController)
private func TandemUp() -> Void {
  if !this.m_tandem.DeferUp(this) && this.m_tandem.TakeSwitch() {
    this.TandemShowPage();
  }
}

// Only our items on our pages (TandemCoopMenu.Tidy), the cursor back on
// the page's row when the list was rebuilt.
@addMethod(PauseMenuGameController)
private func TandemTidy() -> Void {
  if this.m_tandem.Tidy(this.m_menuListController) {
    this.TandemCursor();
  }
}

@addMethod(PauseMenuGameController)
private func TandemShowPage() -> Void {
  this.ShowActionsList();
  this.TandemTidy();
  this.m_tandem.Refresh();
  TandemNative.Log(s"coop: pause menu page \(TandemCoopMenu.PageName(this.m_tandem.page)):\(this.m_tandem.ItemsText())");
}

@addMethod(PauseMenuGameController)
protected cb func OnTandemDeferred(proxy: ref<inkAnimProxy>) -> Bool {
  if !IsDefined(this.m_tandem) {
    return true;
  }
  this.m_tandem.TakeStep(this.m_tandemStep, this.m_tandemStepKey);
  this.m_tandemStep = 0;
  if this.m_tandem.TakeSwitch() {
    this.TandemShowPage();
    this.m_tandem.Settle(this, this.IsUsingDPadCursor());
  } else if this.m_tandem.TakeSettle() {
    this.TandemCursor();
    this.m_tandem.snap = false;
  }
  return true;
}

@addMethod(PauseMenuGameController)
protected cb func OnTandemTick(proxy: ref<inkAnimProxy>) -> Bool {
  if !IsDefined(this.m_tandem) {
    return false;
  }
  this.TandemTidy();
  this.TandemAskedTick();
  this.TandemCopyTick();
  this.m_tandem.Refresh();
  // The Join list's hosts answered (online, joinable): built again.
  if !this.m_tandem.switching && !IsDefined(this.m_tandem.inputToken) && this.m_tandem.Offered() != this.m_tandem.builtOffer {
    TandemNative.Log(s"coop: pause menu: the relay answered: page \(TandemCoopMenu.PageName(this.m_tandem.page)) built again");
    this.TandemGo(this.m_tandem.page, this.m_tandem.cursor);
  }
  // The world is paused, and our system's tick with it: its commands too.
  let command = TandemNative.TakeCommand();
  if StrLen(command) == 0 {
    return true;
  }
  if StrBeginsWith(command, "coop menu") || StrBeginsWith(command, "coop pick") {
    this.TandemCommand(command);
  } else if TandemCoop.AnswerName(this.m_tandem, command) {
  } else if TandemCoop.LobbyCommand(command) {
  } else {
    let system = this.CoopSystem();
    if IsDefined(system) {
      system.RunCommand(command);
    }
  }
  return true;
}

@addMethod(PauseMenuGameController)
private func TandemActivate(item: ref<TandemMenuItem>) -> Void {
  let action = item.coop;
  let system = this.CoopSystem();
  TandemNative.Log(s"coop: pause menu: \(item.label)");
  if !IsDefined(system) {
    return;
  }
  if Equals(action, TandemCoopAction.OpenCoop) {
    this.TandemGo(TandemCoopPage.Coop);
    let problems = TandemCoop.ProblemsText();
    if StrLen(problems) > 0 {
      GenericMessageNotification.Show(this, TandemText.Get("Popup-CoopOff"), problems, GenericMessageNotificationType.OK);
    }
  } else if Equals(action, TandemCoopAction.Report) {
    GenericMessageNotification.Show(this, TandemText.Get("Popup-Report"), TandemCoop.ReportText(), GenericMessageNotificationType.OK);
  } else if Equals(action, TandemCoopAction.Back) {
    this.TandemUp();
  } else if Equals(action, TandemCoopAction.HostNow) {
    if !this.TandemAskName(action) {
      system.CoopHost(0);
      TandemCampaigns.MarkCampaign(system);
      this.TandemGo(TandemCoopPage.Coop);
    }
  } else if Equals(action, TandemCoopAction.JoinPage) {
    if !this.TandemAskName(action) {
      this.TandemJoinPage();
    }
  } else if Equals(action, TandemCoopAction.JoinAddress) {
    if !this.TandemAskName(action) {
      this.TandemAskDirect();
    }
  } else if Equals(action, TandemCoopAction.EnterAddress) {
    this.TandemAskAddress();
  } else if Equals(action, TandemCoopAction.JoinCopied) {
    // Joined at once, as the code typed.
    TandemNative.Log(s"coop: pause menu: the copied code");
    this.TandemJoinCode(item.code);
  } else if Equals(action, TandemCoopAction.JoinRecent) {
    if item.presence == 2 {
      // Online and open: joined at once by its ID, no code.
      TandemNative.Log(s"coop: pause menu: \(item.hostName) is joinable: by its host ID");
      if !system.CoopJoinHost(item.hostId) {
        GenericMessageNotification.Show(this, TandemText.Get("Menu-Join"), TandemText.Get("Popup-NeedsRelay"), GenericMessageNotificationType.OK);
      }
      this.TandemGo(TandemCoopPage.Coop);
    } else if StrLen(item.code) > 0 {
      // Joined by a code: today's, asked for (the last one as the empty answer).
      this.m_tandem.hostName = item.hostName;
      this.m_tandem.lastCode = item.code;
      this.m_tandem.inputToken = GenericMessageNotification.ShowInput(this, TandemText.Get("Menu-Join"), TandemCoop.CodeOfPrompt(this.m_tandem), GenericMessageNotificationType.ConfirmCancel);
      this.m_tandem.inputToken.RegisterListener(this, n"OnTandemAddress");
    } else if item.reach == 0 {
      // By address, its probe unanswered: our session stays as it is.
      TandemNative.Log(s"coop: pause menu: \(item.hostName) at \(item.target) did not answer its probe: not joining");
      GenericMessageNotification.Show(this, TandemText.Get("Menu-Join"), TandemText.F("Popup-HostUnreachable", item.hostName, item.target), GenericMessageNotificationType.OK);
    } else {
      system.CoopJoin(item.target);
      this.TandemGo(TandemCoopPage.Coop);
    }
  } else if Equals(action, TandemCoopAction.LobbyPage) {
    if !this.TandemAskName(action) {
      this.TandemGo(TandemCoopPage.Lobby);
    }
  } else if Equals(action, TandemCoopAction.LobbyRefresh) {
    TandemLobby.Refresh();
  } else if Equals(action, TandemCoopAction.LobbyMore) {
    this.m_tandem.lobbyFrom += 6;
    this.TandemGo(TandemCoopPage.Lobby);
  } else if Equals(action, TandemCoopAction.LobbyJoin) {
    if StrLen(item.why) > 0 {
      GenericMessageNotification.Show(this, TandemText.Get("Menu-Lobby"), TandemText.F("Popup-LobbyNotJoinable", item.hostName, item.why), GenericMessageNotificationType.OK);
    } else {
      // Joined at once by its join code, the usual way.
      TandemNative.Log(s"coop: pause menu: public session of \(item.hostName): by its code \(item.code)");
      if !system.CoopJoin(item.code) {
        GenericMessageNotification.Show(this, TandemText.Get("Menu-Join"), TandemText.Get("Popup-NeedsRelay"), GenericMessageNotificationType.OK);
      }
      this.TandemGo(TandemCoopPage.Coop);
    }
  } else if Equals(action, TandemCoopAction.Public) {
    TandemCoop.TogglePublic();
    this.TandemGo(this.m_tandem.page, this.m_tandem.RowOfAction(TandemCoopAction.Public));
  } else if Equals(action, TandemCoopAction.SetAside) {
    // Records waiting for a save that may be gone (progression.md, "The
    // records waiting"): asked first, then renamed aside, never deleted.
    let waiting = TandemWorldOverlay.RecordsWaiting();
    this.m_tandemAsideToken = GenericMessageNotification.Show(this, TandemText.Get("Menu-SetAside"), TandemText.F("HostWorld-SetAsideAsk", s"\(waiting)"), GenericMessageNotificationType.YesNo);
    this.m_tandemAsideToken.RegisterListener(this, n"OnTandemSetAsideAnswer");
  } else if Equals(action, TandemCoopAction.Invite) {
    // The code copied, said in the panel once it is (TandemCopyTick);
    // without a code, how friends reach this game, in a popup.
    this.m_tandem.copiedNow = false;
    this.m_tandem.copying = StrLen(TandemNative.RelayCode()) > 0;
    if this.m_tandem.copying {
      TandemNative.CopyCode(TandemNative.RelayCode());
    } else {
      GenericMessageNotification.Show(this, TandemText.Get("Menu-Invite"), TandemCoop.InviteText(), GenericMessageNotificationType.OK);
    }
  } else if Equals(action, TandemCoopAction.Mods) {
    // The names come when the others answer: said in a notice, shown here
    // the next time.
    TandemMods.AskNames();
    GenericMessageNotification.Show(this, TandemText.Get("Menu-Mods"), TandemMods.MenuText(), GenericMessageNotificationType.OK);
  } else if Equals(action, TandemCoopAction.DoneCoop) {
    GenericMessageNotification.Show(this, TandemText.Get("Menu-DoneCoop"), TandemDoneCoop.MenuText(), GenericMessageNotificationType.OK);
  } else if Equals(action, TandemCoopAction.NewCode) {
    TandemNative.RelayNewCode();
    this.TandemGo(TandemCoopPage.Coop);
  } else if Equals(action, TandemCoopAction.Leave) {
    system.CoopLeave();
    this.TandemGo(TandemCoopPage.Coop);
  } else if Equals(action, TandemCoopAction.Settings) {
    this.TandemGo(TandemCoopPage.Settings);
  } else if Equals(action, TandemCoopAction.ScreenPage) {
    this.TandemGo(TandemCoopPage.Screen);
  } else if Equals(action, TandemCoopAction.MorePage) {
    this.TandemGo(TandemCoopPage.More);
  } else if Equals(action, TandemCoopAction.Setting) {
    if TandemSettings.Kind(item.target) == 2 {
      this.TandemAskSetting(item.target);
    } else {
      TandemSettings.Set(item.target, TandemSettings.Step(item.target, true, true));
      this.TandemGo(this.m_tandem.page, this.m_tandem.RowOf(item.target));
    }
  }
}

@addMethod(PauseMenuGameController)
private func TandemAskSetting(key: String) -> Void {
  this.m_tandem.settingKey = key;
  this.m_tandem.inputToken = GenericMessageNotification.ShowInput(this, TandemSettings.Title(key), TandemSettings.Prompt(key), GenericMessageNotificationType.ConfirmCancel);
  this.m_tandem.inputToken.RegisterListener(this, n"OnTandemSetting");
}

@addMethod(PauseMenuGameController)
protected cb func OnTandemSetting(data: ref<inkGameNotificationData>) -> Bool {
  this.m_tandem.inputToken = null;
  let close = data as GenericMessageNotificationCloseData;
  if !IsDefined(close) {
    return false;
  }
  if NotEquals(close.result, GenericMessageNotificationResult.Confirm) {
    this.m_tandem.swallowBack = 2;
    return true;
  }
  if !TandemSettings.Set(this.m_tandem.settingKey, close.input) {
    GenericMessageNotification.Show(this, TandemSettings.Title(this.m_tandem.settingKey), TandemSettings.Refusal(this.m_tandem.settingKey, close.input), GenericMessageNotificationType.OK);
  }
  this.TandemGo(this.m_tandem.page, this.m_tandem.RowOf(this.m_tandem.settingKey));
  return true;
}


// The first co-op use with the default name (V): asked before hosting or
// the join page (as in the main menu). False: no need, go on.
@addMethod(PauseMenuGameController)
private func TandemAskName(then: TandemCoopAction) -> Bool {
  if !TandemNative.NameToAsk() {
    return false;
  }
  TandemNative.NameAsked(true);
  this.m_tandem.nameFor = then;
  this.TandemNamePopup(TandemText.Get("Name-Ask"));
  TandemNative.Log("coop: pause menu: asking for a name (still the default)");
  return true;
}

@addMethod(PauseMenuGameController)
private func TandemNamePopup(message: String) -> Void {
  this.m_tandem.naming = true;
  this.m_tandem.inputToken = GenericMessageNotification.ShowInput(this, TandemText.Get("Name-Title"), message, GenericMessageNotificationType.ConfirmCancel);
  this.m_tandem.inputToken.RegisterListener(this, n"OnTandemName");
}

@addMethod(PauseMenuGameController)
protected cb func OnTandemName(data: ref<inkGameNotificationData>) -> Bool {
  if !this.m_tandem.naming {
    return true;
  }
  this.m_tandem.inputToken = null;
  this.m_tandem.naming = false;
  let close = data as GenericMessageNotificationCloseData;
  let system = this.CoopSystem();
  if !IsDefined(close) || !IsDefined(system) {
    return false;
  }
  if Equals(close.result, GenericMessageNotificationResult.Confirm) {
    if !TandemCoop.TakeName(close.input) {
      this.TandemNamePopup(TandemSettings.Refusal("name", close.input));
      return true;
    }
  } else {
    TandemNative.Log("coop: name prompt cancelled: the default for now");
    this.m_tandem.swallowBack = 2;
  }
  if Equals(this.m_tandem.nameFor, TandemCoopAction.HostNow) {
    system.CoopHost(0);
    TandemCampaigns.MarkCampaign(system);
    this.TandemGo(TandemCoopPage.Coop);
  } else if Equals(this.m_tandem.nameFor, TandemCoopAction.JoinAddress) {
    this.TandemAskDirect();
  } else if Equals(this.m_tandem.nameFor, TandemCoopAction.LobbyPage) {
    this.TandemGo(TandemCoopPage.Lobby);
  } else {
    this.TandemJoinPage();
  }
  return true;
}

// Join a game: the recent hosts' page, or straight to the code's popup.
@addMethod(PauseMenuGameController)
private func TandemJoinPage() -> Void {
  let recent = TandemNative.RecentHosts();
  if ArraySize(recent) == 0 && StrLen(TandemCoopMenu.Copied()) == 0 {
    this.TandemAskAddress();
  } else {
    this.TandemGo(TandemCoopPage.Join);
  }
}

@addMethod(PauseMenuGameController)
private func TandemAskAddress() -> Void {
  this.m_tandem.hostName = "";
  this.m_tandem.lastCode = "";
  this.m_tandem.inputToken = GenericMessageNotification.ShowInput(this, TandemText.Get("Menu-Join"), this.m_tandem.CodePrompt(), GenericMessageNotificationType.ConfirmCancel);
  this.m_tandem.inputToken.RegisterListener(this, n"OnTandemAddress");
}

@addMethod(PauseMenuGameController)
protected cb func OnTandemAddress(data: ref<inkGameNotificationData>) -> Bool {
  this.m_tandem.inputToken = null;
  let close = data as GenericMessageNotificationCloseData;
  if !IsDefined(close) {
    return false;
  }
  if NotEquals(close.result, GenericMessageNotificationResult.Confirm) {
    this.m_tandem.swallowBack = 2;
    return true;
  }
  let typed = TandemCoop.Typed(this.m_tandem, close.input);
  let target = TandemCoop.Resolve(typed);
  let system = this.CoopSystem();
  TandemNative.Log(s"coop: pause menu: typed \(TandemCoop.InLog(target))");
  if StrLen(target) == 0 || !IsDefined(system) {
    GenericMessageNotification.Show(this, TandemText.Get("Menu-Join"), TandemText.F("Popup-NotATarget", typed), GenericMessageNotificationType.OK);
    return true;
  }
  this.TandemJoinCode(target);
  return true;
}

// A code (or an address) typed or copied: a code is asked of the relay
// first, so a wrong one leaves our game as it is; joined on the tick, this
// menu's or, once it is closed, TandemSystem's (JoinCode.reds).
@addMethod(PauseMenuGameController)
private func TandemJoinCode(target: String) -> Void {
  this.m_tandem.target = target;
  this.m_tandem.Ask(target, true);
  let system = this.CoopSystem();
  if StrLen(this.m_tandem.asked) == 0 {
    this.TandemJoinTarget();
  } else if IsDefined(system) {
    system.PendingJoin().Start(target);
  }
  this.TandemGo(TandemCoopPage.Coop);
}

@addMethod(PauseMenuGameController)
private func TandemJoinTarget() -> Void {
  let system = this.CoopSystem();
  if IsDefined(system) && !system.CoopJoin(this.m_tandem.target) && TandemCoop.IsCode(this.m_tandem.target) {
    GenericMessageNotification.Show(this, TandemText.Get("Menu-Join"), TandemText.Get("Popup-NeedsRelay"), GenericMessageNotificationType.OK);
  }
}

// The code asked to be copied: said once it is; a clipboard another program
// holds, the code in a popup.
@addMethod(PauseMenuGameController)
private func TandemCopyTick() -> Void {
  let state = this.m_tandem.copying ? TandemNative.CodeCopied() : -1;
  if state < 0 {
    return;
  }
  this.m_tandem.copying = false;
  this.m_tandem.copiedNow = state == 1;
  TandemNative.Log(s"coop: pause menu: the join code \(state == 1 ? "copied" : "not copied: shown")");
  if state != 1 {
    GenericMessageNotification.Show(this, TandemText.Get("Menu-Invite"), TandemCoop.InviteText(), GenericMessageNotificationType.OK);
  }
}

// The code asked for: joined once a game has it; none does: asked again.
@addMethod(PauseMenuGameController)
private func TandemAskedTick() -> Void {
  let system = this.CoopSystem();
  if StrLen(this.m_tandem.asked) == 0 || !IsDefined(system) {
    return;
  }
  // A popup asks for another code: that one is not joined meanwhile.
  if IsDefined(this.m_tandem.inputToken) {
    system.PendingJoin().SeenByMenu(Cast<Float>(this.m_tandem.askedTicks) * 0.5);
    return;
  }
  // Gone on with already, or something else was chosen since.
  if !system.PendingJoin().Waits() {
    this.m_tandem.asked = "";
    return;
  }
  let step = this.m_tandem.AskedStep();
  if step == 0 {
    system.PendingJoin().SeenByMenu(Cast<Float>(this.m_tandem.askedTicks) * 0.5);
    return;
  }
  system.PendingJoin().Drop();
  if step == 1 {
    this.TandemJoinTarget();
  } else {
    this.TandemAskAddress();
  }
}

// Join by address: the popup, then joined at once.
@addMethod(PauseMenuGameController)
private func TandemAskDirect() -> Void {
  this.m_tandem.inputToken = GenericMessageNotification.ShowInput(this, TandemText.Get("Menu-JoinAddress"), TandemCoop.DirectPrompt(), GenericMessageNotificationType.ConfirmCancel);
  this.m_tandem.inputToken.RegisterListener(this, n"OnTandemDirect");
}

@addMethod(PauseMenuGameController)
protected cb func OnTandemDirect(data: ref<inkGameNotificationData>) -> Bool {
  this.m_tandem.inputToken = null;
  let close = data as GenericMessageNotificationCloseData;
  let system = this.CoopSystem();
  if !IsDefined(close) || !IsDefined(system) {
    return false;
  }
  if NotEquals(close.result, GenericMessageNotificationResult.Confirm) {
    this.m_tandem.swallowBack = 2;
    return true;
  }
  let refusal = system.CoopJoinDirect(close.input);
  if StrLen(refusal) > 0 {
    GenericMessageNotification.Show(this, TandemText.Get("Menu-JoinAddress"), refusal, GenericMessageNotificationType.OK);
    return true;
  }
  this.TandemGo(TandemCoopPage.Coop);
  return true;
}

// coop menu PAGE | coop menu shown | coop pick TEXT, while the pause menu is
// open (the rest of the coop commands are TandemSystem's).
@addMethod(PauseMenuGameController)
private func TandemCommand(command: String) -> Void {
  let words = StrSplit(command, " ");
  let verb = "";
  let arg = "";
  if ArraySize(words) > 1 {
    verb = words[1];
  }
  if ArraySize(words) > 2 {
    arg = StrAfterFirst(command, s"\(verb) ");
  }
  if Equals(verb, "menu") && Equals(arg, "shown") {
    this.m_tandem.LogShown(this.m_menuListController, this.IsUsingDPadCursor());
  } else if Equals(verb, "menu") {
    this.TandemGo(TandemCoopMenu.PageOf(arg));
  } else {
    let item = this.m_tandem.Find(arg);
    if IsDefined(item) {
      this.TandemActivate(item);
    } else {
      TandemNative.Log(s"coop: pause menu: no item \(arg) on page \(TandemCoopMenu.PageName(this.m_tandem.page)):\(this.m_tandem.ItemsText())");
    }
  }
}
