// Every string tandem shows the player, in one place
// (docs/architecture/strings.md).
//
// Texts are keyed ("Tandem-" + the key the scripts use), English is the
// source, and each language of the game we translate has a package below.
// They are registered with the game's own localization through Codeware
// (ModLocalizationProvider: its native side merges them into the on-screen
// texts as a language loads), so a key works wherever the game takes one:
// GetLocalizedTextByKey, "LocKey#..." fields of native widgets, the main
// menu. A language with no package gets English.
//
// Scripts never show a literal: TandemText.Get / F for a text,
// TandemText.Notice for the HUD's warning line, TandemText.Hint for an input
// hint (the game draws the player's own binding and device).
// tools/check-strings.py (task strings:check) refuses a literal in those
// places, a key that does not exist, and a key missing from a translation.

import Codeware.Localization.*

public class TandemText {
  // The text of a key, in the game's language.
  public static func Get(key: String) -> String {
    let full = "Tandem-" + key;
    let text = GetLocalizedTextByKey(StringToName(full));
    if StrLen(text) > 0 && NotEquals(text, full) {
      return text;
    }
    // Not merged (the texts were loaded before Codeware saw us): English.
    return TandemText.English(key);
  }

  // The source text of a key (the fallback).
  public static func English(key: String) -> String {
    let package = new TandemTextEnglish();
    let entry = package.GetEntries(EntryType.Interface).Get(LocalizationEntry.Hash("Tandem-" + key)) as LocalizationEntry;
    return IsDefined(entry) ? entry.GetVariant(PlayerGender.Default) : key;
  }

  // The same with its {1} and {2} filled in (names, addresses, numbers).
  public static func F(key: String, a: String, opt b: String) -> String {
    return TandemText.Fill(TandemText.Get(key), a, b);
  }

  // In English for the log (tests read it whatever the game's language), else
  // in the game's language.
  public static func T(english: Bool, key: String) -> String {
    return english ? TandemText.English(key) : TandemText.Get(key);
  }

  public static func FE(english: Bool, key: String, a: String, opt b: String) -> String {
    return TandemText.Fill(TandemText.T(english, key), a, b);
  }

  // (test) As F, in French whatever the game's language: does it fit?
  public static func FF(french: Bool, key: String, a: String, opt b: String) -> String {
    if !french {
      return TandemText.F(key, a, b);
    }
    let package = new TandemTextFrench();
    let entry = package.GetEntries(EntryType.Interface).Get(LocalizationEntry.Hash("Tandem-" + key)) as LocalizationEntry;
    return IsDefined(entry) ? TandemText.Fill(entry.GetVariant(PlayerGender.Default), a, b) : key;
  }

  public static func Fill(text: String, a: String, b: String) -> String {
    return StrReplaceAll(StrReplaceAll(text, "{1}", a), "{2}", b);
  }

  // A vanilla text (the game's own key), for phrases the game already has.
  public static func Vanilla(key: String) -> String {
    return GetLocalizedText(key);
  }

  // A text that came over the wire as a key (a regroup offer's label); one
  // we do not know is shown as it came.
  public static func OfWire(label: String) -> String {
    let text = TandemText.Get(label);
    return Equals(text, label) ? label : text;
  }

  // Why a session ended or a relay failed: the plugin's words (English, the
  // log's), translated when we know them.
  public static func Reason(reason: String, opt english: Bool) -> String {
    if english {
      return reason;
    }
    let key = TandemText.ReasonKey(reason);
    if StrLen(key) > 0 {
      return TandemText.Get(key);
    }
    if StrBeginsWith(reason, "refused: ") {
      return TandemText.F("Reason-Refused", TandemText.Reason(StrAfterFirst(reason, "refused: ")));
    }
    // compat::RefusalForGuest's sentence (its numbers and the host's build
    // are in the log, in English).
    if StrBeginsWith(reason, "your tandem speaks protocol ") {
      return TandemText.Get("Reason-Version");
    }
    return TandemText.Said(reason);
  }

  // A sentence the plugin built in English (tandem/wording.hpp: a refused
  // join's notice, what two installations differ in, why co-op is off, why a
  // session could not start), in the player's language when it is one we
  // know; else as it came.
  public static func Said(sentence: String) -> String {
    let key = TandemSessionRules.SaidKey(sentence);
    if StrLen(key) == 0 {
      return sentence;
    }
    return TandemText.F(key, TandemSessionRules.SaidPart(sentence, 0), TandemSessionRules.SaidPart(sentence, 1));
  }

  // The plugin's reasons (core/src/endpoint.cpp, relay.cpp) and their keys.
  private static func ReasonKey(reason: String) -> String {
    let reasons = [
      "the session is full", "the host is gone", "could not reach the host", "connecting",
      "the relay did not answer", "the relay refused our host token (relay_token)",
      "the session is not on the relay (the host left)", "the relay has too many sessions open",
      "another host holds this session on the relay", "no session has this join code (wrong, or expired)",
      "too many join attempts: try again in a minute", "could not open a socket to the relay",
      "the session is full (4 players at most)", "Resyncing with the host...",
      "the relay went silent: reconnecting", "lost the relay",
      "the relay's replicas sent us on twice (their peers lists disagree)",
      "the relay sent us to an address we cannot reach (IPv6)",
      "the relay is restarting: try again in a moment",
      "the relay hosts as many sessions from your address as it may",
      "the join code led to no session",
      "the host is not online",
      "the host is not open to a join by its ID (invite only, or full)",
      "your game has no Phantom Liberty: tandem needs the expansion on every player's game",
      "the host's game has no Phantom Liberty: tandem needs the expansion on every player's game",
      "our public address changed: registering anew on the relay",
      "the session is full (its host takes fewer players)",
      "left the session", "the game closed"
    ];
    let keys = [
      "Reason-Full", "Reason-HostGone", "Reason-Unreachable", "Reason-Connecting",
      "Reason-RelaySilent", "Reason-RelayToken",
      "Reason-RelayNoSession", "Reason-RelayBusy",
      "Reason-RelayTaken", "Reason-RelayNoCode",
      "Reason-RelayThrottled", "Reason-RelaySocket",
      "Reason-FullMax", "Session-Resync",
      "Reason-RelayReconnecting", "Reason-RelayLost",
      "Reason-RelayLoop",
      "Reason-RelayIpv6",
      "Reason-RelayDraining",
      "Reason-RelaySourceBusy",
      "Reason-CodeNoSession",
      "Reason-HostOffline",
      "Reason-HostNotOpen",
      "Reason-NoExpansion",
      "Reason-HostNoExpansion",
      "Reason-RelayMoved",
      "Reason-FullHost",
      "Reason-HostLeft", "Reason-HostClosed"
    ];

    let i = 0;
    while i < ArraySize(reasons) {
      if Equals(reasons[i], reason) {
        return keys[i];
      }
      i += 1;
    }
    return "";
  }

  // The HUD's warning line, the game's own short on-screen message. The log
  // names the key: tests read that, whatever the game's language.
  public static func Notice(game: GameInstance, key: String, opt a: String, opt b: String) -> Void {
    TandemText.NoticeAs(game, SimpleMessageType.Neutral, 5.0, key, a, b);
  }

  public static func NoticeAs(game: GameInstance, kind: SimpleMessageType, seconds: Float, key: String, opt a: String, opt b: String) -> Void {
    TandemText.Say(game, kind, seconds, key, TandemText.F(key, a, b), TandemText.FE(true, key, a, b));
  }

  // A notice about something the plugin said (a session's end, a refusal):
  // its words translated when we know them, in English in the log. No key:
  // the reason alone.
  public static func NoticeReason(game: GameInstance, key: String, reason: String) -> Void {
    let text = TandemText.Reason(reason);
    if StrLen(key) > 0 {
      TandemText.Say(game, SimpleMessageType.Neutral, 5.0, key, TandemText.F(key, text), TandemText.FE(true, key, reason));
    } else {
      TandemText.Say(game, SimpleMessageType.Neutral, 5.0, "", text, reason);
    }
  }

  // A notice whose text is already made (several keys joined), with its
  // English for the log.
  public static func Say(game: GameInstance, kind: SimpleMessageType, seconds: Float, key: String, text: String, english: String) -> Void {
    // The settings page's notices (all, important, minimal): logged either way.
    let shown = TandemText.Importance(key) >= TandemSettings.NoticeLevel();
    TandemNative.Log(s"coop notice: \(english) [\(key)]\(shown ? "" : " (not shown: notices)")");
    if !shown {
      return;
    }
    // News (not a question, not something gone wrong, not a life): the
    // game's own side notification, as its "can't save now" (the
    // UIInGameNotificationQueue's generic one, its own 5 s). The rest: the
    // HUD's warning line.
    if TandemText.IsNews(key, kind, seconds) {
      let toast = new UIInGameNotificationEvent();
      toast.m_notificationType = UIInGameNotificationType.GenericNotification;
      toast.m_title = text;
      GameInstance.GetUISystem(game).QueueEvent(toast);
      return;
    }
    // The line shows one message: one said while another is being read
    // waits its turn (TandemNoticeLine; Tick writes it).
    if !TandemNoticeLine.Push(key, text, EnumInt(kind), seconds, TandemText.Importance(key)) {
      return;
    }
    TandemText.Write(game, kind, seconds, text);
  }

  // Every tick of the game, in a session or not: the waiting notice whose
  // turn has come, on the warning line.
  public static func Tick(game: GameInstance) -> Void {
    let next = TandemNoticeLine.Next();
    if next.has {
      TandemText.Write(game, IntEnum<SimpleMessageType>(next.kind), next.seconds, next.text);
    }
  }

  // The game's own on-screen message, by its kind.
  private static func Write(game: GameInstance, kind: SimpleMessageType, seconds: Float, text: String) -> Void {
    let message: SimpleScreenMessage;
    message.isShown = true;
    message.duration = seconds;
    message.message = text;
    message.type = kind;
    GameInstance
      .GetBlackboardSystem(game)
      .Get(GetAllBlackboardDefs().UI_Notifications)
      .SetVariant(GetAllBlackboardDefs().UI_Notifications.WarningMessage, ToVariant(message), true);
  }

  // A notice shown as news (TandemText.Say): neutral, neither a question
  // nor something gone wrong (Importance 2), nor a life (Revive-), and not
  // one to read longer than the side notification's 5 s (the join code).
  public static func IsNews(key: String, kind: SimpleMessageType, seconds: Float) -> Bool {
    return Equals(kind, SimpleMessageType.Neutral) && seconds <= 5.0 && TandemText.Importance(key) < 2 && !StrBeginsWith(key, "Revive-");
  }

  // 2: asks for an answer or went wrong (always shown), 1: the session and
  // lives (shown unless notices = minimal), 0: news (notices = all).
  public static func Importance(key: String) -> Int32 {
    let asks = [
      "", "Session-Ended", "Story-NotRestored", "Story-SceneStarted", "Scene-InScene", "Transit-Leaving",
      "Travel-FastTravelledTo", "Travel-FastTravelled", "Travel-Labelled", "Travel-Scene",
      "Travel-InVehicle", "Travel-TheyHunted",
      "Travel-WaitVehicle", "Travel-WaitScene",
      "Travel-Taken", "Travel-Asks", "Travel-GetUp", "Travel-WaitedOut", "Revive-Down", "Revive-DownAlone",
      "Revive-Out", "Revive-OutAgain", "Revive-AllDown", "Revive-WaitHost", "Activities-AsksSleep", "Activities-AsksWait",
      "Activities-CannotSkip", "Trade-Asks", "Comms-LinkAsked", "Comms-LinkBusy", "Saves-Failed", "Saves-WhenYouCan",
      "Saves-NotRestored", "Mods-Replaced-Item", "Trade-Unknown", "Trade-NoLonger", "Exit-Saving", "Exit-NotSaved",
      "Checkpoint-Saving", "Checkpoint-Failed",
      "Interact-HostOnly", "Interact-Taken", "Interact-TooFar",
      "Interact-Missing", "Interact-Busy", "Trade-NotNow", "Phone-Unreachable", "Turrets-Busy",
      "Saves-Offer", "Saves-OfferAlone", "Session-HostFailed", "Session-JoinGaveUp", "Session-NoGameHasCode",
      "Turrets-BusyCamera", "Remote-CarBusy", "Remote-CarTheirs", "HostWorld-Held", "HostWorld-Waiting", "HostWorld-SaveNow", "HostWorld-StorageLocked", "Gig-OursWaits", "Gig-TheirsWaits", "HostWorld-Storage", "HostWorld-StorageBefore",
      "HostWorld-Home", "HostWorld-HomeFrom", "HostWorld-HomeLost", "HostWorld-HomeEnded", "Evening-Sum",
      "HostWorld-HomePart", "HostWorld-HomeBooster",
      "Saves-GuestCharacter", "Saves-GuestFailed", "Saves-GuestJoinSaving", "Saves-GuestNoRejoin",
      "Saves-GuestBlocked"
    ];
    if ArrayContains(asks, key) {
      return 2;
    }
    // What the game runs without (Degraded.reds): never only in the log.
    if StrBeginsWith(key, "Degraded-") || Equals(key, "Session-CoreOff") {
      return 2;
    }
    // A record shown otherwise (Mods.reds): never only in the log.
    return StrBeginsWith(key, "Session-") || StrBeginsWith(key, "Checkpoint-") || StrBeginsWith(key, "Revive-") || StrBeginsWith(key, "Mods-") || StrBeginsWith(key, "World-") || StrBeginsWith(key, "Time-Mod") || StrBeginsWith(key, "Spectate-") ? 1 : 0;
  }

  // An input hint in the HUD's hint bar: the game draws the key or button
  // the player bound to `action`, for the device in their hands.
  public static func Hint(game: GameInstance, source: CName, action: CName, show: Bool, label: String, hold: inkInputHintHoldIndicationType) -> Void {
    let data: InputHintData;
    data.action = action;
    data.source = source;
    data.localizedLabel = label;
    data.queuePriority = 10;
    data.sortingPriority = 10;
    data.holdIndicationType = hold;
    let evt = new UpdateInputHintEvent();
    evt.data = data;
    evt.show = show;
    evt.targetHintContainer = n"GameplayInputHelper";
    GameInstance.GetUISystem(game).QueueEvent(evt);
  }

  // "A", "A or B", "A, B or C".
  public static func AnyOf(names: array<String>, opt english: Bool) -> String {
    let text = "";
    let count = ArraySize(names);
    let i = 0;
    while i < count {
      if i > 0 {
        text += i == count - 1 ? TandemText.T(english, "List-Or") : ", ";
      }
      text += names[i];
      i += 1;
    }
    return text;
  }

  // A player with no name yet.
  public static func Unnamed(player: Uint32) -> String {
    return TandemText.F("Player-Unnamed", s"\(player)");
  }
}

public class TandemTextProvider extends ModLocalizationProvider {
  public func GetPackage(language: CName) -> ref<ModLocalizationPackage> {
    switch language {
      case n"en-us": return new TandemTextEnglish();
      case n"fr-fr": return new TandemTextFrench();
      default: return null;
    }
  }

  public func GetFallback() -> CName {
    return n"en-us";
  }
}

// The source. Voice: the game's UI, short, no full stop on a single
// sentence; widgets that show capitals (menu lists, the progress bar) do the
// capitals themselves.
public class TandemTextEnglish extends ModLocalizationPackage {
  protected func DefineTexts() -> Void {
    this.DefineSettings();
    // The co-op menu.
    this.Text("Tandem-Menu-Coop", "Co-op");
    this.Text("Tandem-Menu-NewHost", "Start a new co-op game");
    this.Text("Tandem-Menu-Host", "Host a game");
    this.Text("Tandem-Status-HostingOpen", "Your game is open to friends");
    this.Text("Tandem-Status-CodeUse", "Friends type it in Co-op, Join a game");
    this.Text("Tandem-Status-CodeUseKept", "Friends type it in Co-op, Join a game: the same every time");
    this.Text("Tandem-Status-CodeSeen", "Seen by others? More options, New join code changes it");
    this.Text("Tandem-Menu-NewV", "Create a new V");
    this.Text("Tandem-Menu-Join", "Join a game");
    this.Text("Tandem-Menu-Solo", "Play solo");
    this.Text("Tandem-Menu-HostNow", "Host this game");
    this.Text("Tandem-Menu-Invite", "Invite");
    this.Text("Tandem-Menu-Leave", "Leave session");
    this.Text("Tandem-Menu-EnterCode", "Enter a join code");
    this.Text("Tandem-Menu-JoinAddress", "Join by address");
    this.Text("Tandem-Menu-Back", "Back");
    this.Text("Tandem-Menu-Report", "Write a bug report");
    this.Text("Tandem-Popup-CoopOff", "Co-op is off");
    this.Text("Tandem-Session-NeedsExpansion", "Co-op is off: tandem needs Phantom Liberty on every player's game");
    this.Text("Tandem-Popup-Report", "Bug report");
    this.Text("Tandem-Report-Failed", "The report could not be written. tandem's log in red4ext/logs says why.");
    this.Text("Tandem-Report-Written", "Written in the game's folder:\n{1}\n\nIt holds tandem's logs, versions and settings, with names in paths, addresses and join codes taken out (INSTALL.md lists it all). Attach it to a new issue at github.com/RPCU/tandem/issues.");
    // Its status panel.
    this.Text("Tandem-Status-HostAtLoad", "Your game opens to friends when it loads");
    this.Text("Tandem-Status-HostFailed", "Could not host: {1}");
    this.Text("Tandem-Status-Hosting", "Hosting on port {1}");
    this.Text("Tandem-Status-Code", "Join code: {1}");
    this.Text("Tandem-Status-CodeKept", "Join code: {1} (kept: the same next time)");
    this.Text("Tandem-Status-CheckDirect", "Connection check: direct connections likely");
    this.Text("Tandem-Status-CheckRelay", "Connection check: relay only (your network changes ports)");
    this.Text("Tandem-Status-Direct", "Direct connection: {1} (not through the relay)");
    this.Text("Tandem-Menu-NewCode", "New join code");
    this.Text("Tandem-Status-Relay", "Relay: {1}");
    this.Text("Tandem-Status-JoinAtLoad", "You join {1} when your game loads");
    this.Text("Tandem-Status-InSessionOf", "In {1}'s session");
    this.Text("Tandem-Status-InSessionAt", "In the session at {1}");
    this.Text("Tandem-Status-HostRules", "Host's rules: {1}");
    this.Text("Tandem-Rule-FriendlyFire", "friendly fire {1}");
    this.Text("Tandem-Rule-EnemyHealth", "enemy health {1}");
    this.Text("Tandem-Rule-EnemyDamage", "enemy damage {1}");
    this.Text("Tandem-Rule-Detection", "detection {1}");
    this.Text("Tandem-Rule-LevelGap", "level gap {1}");
    this.Text("Tandem-Status-Retrying", "{1} does not answer yet: {2}. Trying again…");
    this.Text("Tandem-Status-Connecting", "Joining {1}…");
    this.Text("Tandem-Status-JoinFailed", "Could not join {1}");
    this.Text("Tandem-Status-None", "Not in a session: host one for your friends, or join theirs with the code they send you");
    this.Text("Tandem-Status-CompatOff", "Co-op is off: a startup check failed");
    this.Text("Tandem-Status-Host", "{1} (host)");
    this.Text("Tandem-Status-You", "{1} (you)");
    this.Text("Tandem-Status-Ping", "{1} - {2} ms");
    this.Text("Tandem-Party-Metres", "{1} m");
    this.Text("Tandem-Party-Kilometres", "{1} km");
    this.Text("Tandem-Party-Down", "Down");
    this.Text("Tandem-Party-Reviving", "Reviving {1} s");
    this.Text("Tandem-Party-Out", "Out");
    this.Text("Tandem-Party-Scene", "In a scene");
    this.Text("Tandem-Party-Menu", "In a menu");
    this.Text("Tandem-Party-Silent", "Waiting for signal...");
    this.Text("Tandem-Party-Loading", "Loading");
    this.Text("Tandem-Party-Scanning", "Scanning");
    this.Text("Tandem-Party-Combat", "In combat");
    this.Text("Tandem-Party-Noticed", "Being noticed");
    this.Text("Tandem-Party-Camera", "In a camera");
    this.Text("Tandem-Party-Turret", "At a turret");
    this.Text("Tandem-Party-RemoteCar", "Driving remotely");
    this.Text("Tandem-Party-Remote", "Remote control");
    this.Text("Tandem-Party-Cyberspace", "Cyberspace");
    this.Text("Tandem-Party-Braindance", "Braindance");
    this.Text("Tandem-Party-Johnny", "As Johnny");
    this.Text("Tandem-Party-OtherBody", "As someone else");
    this.Text("Tandem-Party-Elsewhere", "Elsewhere");
    this.Text("Tandem-Party-Wanted", "Wanted {1}/5");
    this.Text("Tandem-Status-Recorder", "Recorder: {1}");
    this.Text("Tandem-Common-On", "on");
    this.Text("Tandem-Common-Off", "off");
    this.Text("Tandem-Status-CodeTarget", "code {1}");
    this.Text("Tandem-Status-ChooseHostSave", "Which game do you open to your friends?");
    this.Text("Tandem-Status-ChooseJoinSave", "Your V to join {1}: a new one, or a saved one");
    this.Text("Tandem-Status-PickHost", "Copy the code a friend sent you: it shows here");
    // Invites and popups.
    this.Text("Tandem-Invite-Code", "Join code {1}: friends enter it in Co-op, Join a game");
    this.Text("Tandem-Invite-NoAddress", "Friends join you on port {1} (no network address found)");
    this.Text("Tandem-Invite-Addresses", "Friends on your network join you at {1}");
    this.Text("Tandem-Popup-NeedsRelay", "Joining by code needs a relay: set it in tandem.ini as relay = HOST:PORT (the public one: relay = relay.rpcu.io:27460)");
    this.Text("Tandem-Popup-EnterCode", "The join code your friend's game shows (like K7Q-2M9)");
    this.Text("Tandem-Popup-NotATarget", "Not a join code or an address: {1}");
    this.Text("Tandem-Popup-JoinAddress", "The host's address on your network or VPN (Tailscale, NetBird...): host or host:port, port {1} if none. A direct connection, without the relay: the host's port must be open to you. Over the internet, a join code is easier.");
    this.Text("Tandem-Popup-JoinAddressLast", "Leave it empty to join {1} again.");
    this.Text("Tandem-Address-Empty", "Type the host's address (192.168.1.20, or 192.168.1.20:27450)");
    this.Text("Tandem-Address-Port", "Not a port in {1}: 1 to 65535 after the colon");
    this.Text("Tandem-Address-Name", "Not a host name or an IPv4 address: {1}");
    this.Text("Tandem-Address-Ipv6", "{1} is an IPv6 address: tandem connects over IPv4 only. Use the host's IPv4 address (Tailscale and NetBird give one, 100.x.y.z)");
    // The session.
    this.Text("Tandem-Session-Hosting", "Hosting co-op. {1}");
    this.Text("Tandem-Session-Code", "Co-op join code: {1}");
    this.Text("Tandem-Session-CodeCopied", "Co-op join code: {1}, copied: paste it to your friends");
    this.Text("Tandem-Session-NoCode", "No join code yet: {1}");
    this.DefineDegraded();
    this.DefinePlay();
  }

  // (By subject: a function over 800 lines dies in the script VM,
  // tools/scripts-size.py.)
  private func DefineDegraded() -> Void {
    // What the game runs without (Degraded.reds; one text per id of
    // core/src/degraded.cpp's catalogue: task degraded:check).
    this.Text("Tandem-Session-CoreOff", "Co-op did not start: this game version cannot run it without {1}. See the co-op menu");
    this.Text("Tandem-Degraded-CoreOff", "This game cannot run co-op without {1}. tandem does not match this game version ({2}): update tandem, or the game.");
    this.Text("Tandem-Degraded-CoreEnded", "Co-op stopped: this game can no longer run it right. See the co-op menu");
    this.Text("Tandem-Degraded-Off", "Co-op runs without: {1}");
    this.Text("Tandem-Degraded-Chosen", "By your settings, co-op runs without: {1}");
    this.Text("Tandem-Degraded-Back", "Back to normal: {1}");
    this.Text("Tandem-Degraded-Fallback", "Co-op hiccup: {1}");
    this.Text("Tandem-Degraded-Many", "Co-op runs with {1} more limits or hiccups: pause menu, Co-op lists them");
    this.Text("Tandem-Degraded-Other", "{1}'s game runs without: {2}");
    this.Text("Tandem-Degraded-OtherChosen", "{1} plays with this off, by their settings: {2}");
    this.Text("Tandem-Degraded-Theirs-host-world", "the host's world in place of theirs (they see their own story's areas and people)");
    this.Text("Tandem-Degraded-Theirs-host-entries", "the host's story people and crowds in their world (they see their own story's)");
    this.Text("Tandem-Degraded-Theirs-own-crowd-kept", "a partner's street in place of their own passers-by and traffic (they see some twice)");
    this.Text("Tandem-Degraded-Theirs-boss-grab-handed", "a boss's grab of another player shown on their screen");
    this.Text("Tandem-Degraded-OtherBack", "{1}'s game is back to normal: {2}");
    this.Text("Tandem-Degraded-StatusOff", "Runs without: {1}");
    this.Text("Tandem-Degraded-StatusChosen", "Runs without (your setting): {1}");
    this.Text("Tandem-Degraded-StatusFallback", "Hiccup, {2} time(s): {1}");
    this.Text("Tandem-Degraded-Id-puppet-movement", "the movement of other players and shared NPCs");
    this.Text("Tandem-Degraded-Id-pose-stream", "the other players' body animation");
    this.Text("Tandem-Degraded-Id-quest-nodes", "the reading of quests (story sync, private scenes)");
    this.Text("Tandem-Degraded-Id-quest-freeze", "the pause of your own story while you play the host's");
    this.Text("Tandem-Degraded-Id-clip-lengths", "the exact pace of other players' steps");
    this.Text("Tandem-Degraded-Id-looks", "the other players' looks (stand-in bodies instead)");
    this.Text("Tandem-Degraded-Id-look-keys", "your own look sent to the others");
    this.Text("Tandem-Degraded-Id-look-shape", "the shape of your face sent to the others");
    this.Text("Tandem-Degraded-Id-look-variants", "the same clothes on both screens for passers-by and enemies");
    this.Text("Tandem-Degraded-Id-own-look", "a partner's own look (one of your V's sex may show your V's hair and face with theirs)");
    this.Text("Tandem-Degraded-Id-arm-tint", "a partner's styled arms in the partner's own colours");
    this.Text("Tandem-Degraded-Id-third-person-mark", "third-person clothes on other players");
    this.Text("Tandem-Degraded-Id-quest-prefabs", "the host's quest interiors");
    this.Text("Tandem-Degraded-Id-workspots", "NPCs shown at their work spots");
    this.Text("Tandem-Degraded-Id-physics-watch", "the watch on long physics pauses");
    this.Text("Tandem-Degraded-Id-transform-guard", "the guard against an engine crash");
    this.Text("Tandem-Degraded-Id-dismemberment-guard", "the guard against an engine crash when an NPC is removed");
    this.Text("Tandem-Degraded-Id-slide-guard", "the guard against an engine crash when an NPC is seated in a car");
    this.Text("Tandem-Degraded-Id-vehicle-teleport-guard", "the guard against an engine crash when a car is moved as it appears or goes");
    this.Text("Tandem-Degraded-Id-vehicle-camera-guard", "the guard against an engine crash when the car you sit in is gone");
    this.Text("Tandem-Degraded-Id-root-owner-guard", "the guard against an engine crash when a part comes off a car");
    this.Text("Tandem-Degraded-Id-seat-lost", "getting out of a car that is gone");
    this.Text("Tandem-Degraded-Id-parts-guard", "the guard against an engine crash on a body wearing too many parts");
    this.Text("Tandem-Degraded-Id-kinematic-force-guard", "the guard against a physics crash on a held car or prop");
    this.Text("Tandem-Degraded-Id-hunter-count", "the engine's own word on who hunts your V after it went down");
    this.Text("Tandem-Degraded-Id-partner-hits", "your V's shots and blows on another player");
    this.Text("Tandem-Degraded-Id-targeting-guard", "the guard against an engine crash as a game loads");
    this.Text("Tandem-Degraded-Id-scripts-natives", "tandem's scripts of the same release as its DLL (install both again)");
    this.Text("Tandem-Degraded-Id-partner-riders", "drivers and passengers in the cars near another player when your V is far from them");
    this.Text("Tandem-Degraded-Id-npc-rarity", "an NPC's rarity as the game that runs it has it (boss bars, boss rules, the damage it scales)");
    this.Text("Tandem-Degraded-Id-rain-wetness", "the host's wet streets and puddles after rain");
    this.Text("Tandem-Degraded-Id-weather-change", "the host's sky while its weather changes");
    this.Text("Tandem-Degraded-Id-vehicle-lamps", "other players' traffic's brake lamps and indicators");
    this.Text("Tandem-Degraded-Id-ride-frame", "a passenger's car in step with the camera");
    this.Text("Tandem-Degraded-Id-engine-time", "other players' cars moving evenly at speed");
    this.Text("Tandem-Degraded-Id-lipsync", "a player's mouth moving with their lines");
    this.Text("Tandem-Degraded-Id-dissolve", "cars fading in as they come into sight");
    this.Text("Tandem-Degraded-Id-vehicle-turret-aim", "a vehicle's guns following another player's aim between shots");
    this.Text("Tandem-Degraded-Id-radio-song-position", "a passenger hearing the driver's song at the same point");
    this.Text("Tandem-Degraded-Id-prop-filters", "held loose objects passing through the others (they may shove their neighbours)");
    this.Text("Tandem-Degraded-Id-journal-set-alone", "a guest's own story put back exactly at its leave (an unfinished step under a finished quest stays locked until a save is loaded)");
    this.Text("Tandem-Degraded-Id-shot-rounds", "stopping an enemy copy's own shots at you (both its shots and the enemy's may hurt you)");
    this.Text("Tandem-Degraded-Id-dispose-gate", "the guard against an engine crash when a car is removed");
    this.Text("Tandem-Degraded-Id-anim-trace", "the animation trace");
    this.Text("Tandem-Degraded-Id-vehicle-move", "smooth movement of other players' vehicles (they are teleported)");
    this.Text("Tandem-Degraded-Id-bike-seat", "riding on the back of a partner's bike");
    this.Text("Tandem-Degraded-Id-bike-seat-kept", "a bike kept its co-op back seat after the session");
    this.Text("Tandem-Degraded-Id-body-slots", "grapples held by the game on other players' bodies (a grabbed NPC is placed in front of them)");
    this.Text("Tandem-Degraded-Id-crowd-spawners", "our own traffic kept from spawning where another player's game runs the street");
    this.Text("Tandem-Degraded-Id-crowd-agents", "our own crowd taken out where another player's game runs the street (it stays there)");
    this.Text("Tandem-Degraded-Id-node-props", "the street's loose objects (boxes, bags, cans) moved the same on every screen");
    this.Text("Tandem-Degraded-Id-ragdoll-state", "bodies read and laid as their owners' lie (each copy lies as its own fall left it)");
    this.Text("Tandem-Degraded-Id-activity-marks", "the host's NCPD activities on your map (your own are shown)");
    this.Text("Tandem-Degraded-Id-scene-test", "the scene test commands (developers' tests only)");
    this.Text("Tandem-Degraded-Id-drawn-prompts", "the game's own prompts on players and vendors (tandem draws them)");
    this.Text("Tandem-Degraded-Id-attitude-relations", "declared faction relations (copied NPC by NPC instead)");
    this.Text("Tandem-Degraded-Id-scene-privacy", "private scenes (every scene counts as important)");
    this.Text("Tandem-Degraded-Id-conversation-options", "a side character's talk with a guest when one of its choices is a quest's (refused whole)");
    this.Text("Tandem-Degraded-Id-story-choices", "the choices of a quest's scene already under way on a guest (it keeps them)");
    this.Text("Tandem-Degraded-Id-interaction-casts", "the reading of who an interaction involves");
    this.Text("Tandem-Degraded-Id-scene-voice", "V's own voice in replayed scenes");
    this.Text("Tandem-Degraded-Id-nameplate-projection", "name plates placed by the game's engine (tandem places them itself)");
    this.Text("Tandem-Degraded-Id-prop-velocity", "a push on an object another player's game runs, given with a weight tandem guessed");
    this.Text("Tandem-Degraded-Id-hit-shown-by-twitch", "a hit on a player shown as a plain twitch, not the game's own reaction");
    this.Text("Tandem-Degraded-Id-summoned-car-unseen", "a partner's summoned car is not shown until they get in");
    this.Text("Tandem-Degraded-Id-held-device-unshared", "a device in a player's hands, not a camera, a turret or a sniper nest, that the other games cannot turn with it");
    this.Text("Tandem-Degraded-Id-prompt-drawn", "a prompt drawn by tandem instead of the game's own");
    this.Text("Tandem-Degraded-Id-vehicle-teleported", "a vehicle teleported instead of moved smoothly");
    this.Text("Tandem-Degraded-Id-ram-too-fast", "a car hit by yours held in place, not knocked aside");
    this.Text("Tandem-Degraded-Id-street-body-respawned", "a street vehicle that vanished was spawned again");
    this.Text("Tandem-Degraded-Id-taken-car-copied", "a street car a partner got into, shown twice: a copy of their car stands where it stands");
    this.Text("Tandem-Degraded-Id-choice-widget", "the host's dialogue choices or the players' marks on them were not drawn on screen");
    this.Text("Tandem-Degraded-Id-optics-own-eyes", "through a partner's optics, scans and quickhacks aim from your own V's eyes, not the view");
    this.Text("Tandem-Degraded-Id-proxy-respawned", "a shared NPC that vanished was spawned again");
    this.Text("Tandem-Degraded-Id-npc-state-polled", "an NPC's change of state was caught late");
    this.Text("Tandem-Degraded-Id-loot-not-shared", "dropped items were not shared");
    this.Text("Tandem-Degraded-Id-vending-can", "a partner's vending machine can lay in a bag, not dropped by the machine");
    this.Text("Tandem-Degraded-Id-record-substituted", "something from another player's mods is shown otherwise here");
    this.Text("Tandem-Degraded-Id-trade-unheld", "a trade took items that were not held for it");
    this.Text("Tandem-Degraded-Id-look-not-received", "a player sent no look: a stand-in body");
    this.Text("Tandem-Degraded-Id-look-twice", "a partner's own look alone (parts of your V's are under it)");
    this.Text("Tandem-Degraded-Id-arms-look", "a V's arm cyberware as the others see it (its plain or holstered arms are shown)");
    this.Text("Tandem-Degraded-Id-stand-in-look", "a player's look could not be applied: a stand-in body");
    this.Text("Tandem-Degraded-Id-face-shape", "a player's own face could not be shown: a default one");
    this.Text("Tandem-Degraded-Id-clothes-late", "a player's clothes came late: seen without some of them for a moment");
    this.Text("Tandem-Degraded-Id-johnny-look", "a player playing as Johnny shows their V");
    this.Text("Tandem-Degraded-Id-partner-call", "a partner's call on the phone as an NPC's (their request is a notice only)");
    this.Text("Tandem-Degraded-Id-wanted-stars", "a wanted partner's stars in the game's own art (shown as a number)");
    this.Text("Tandem-Degraded-Id-placed-entry-shared", "an NPC matched with its own copy in each game (it may show twice)");
    this.Text("Tandem-Degraded-Id-corpse-pose", "a body lying as its owner's lies (it lies as its own fall left it)");
    this.Text("Tandem-Degraded-Id-held-back-acts", "our own copy of someone another player's game runs, put at rest (it is kept out of sight)");
    this.Text("Tandem-Degraded-Id-held-back-stays-away", "someone who was out of sight and is back (they may not react, or not be hit)");
    this.Text("Tandem-Degraded-Id-limb-cut-unshared", "an enemy's lost limb on the other players' screens (it keeps it there)");
    this.Text("Tandem-Degraded-Id-boss-state", "a boss in the same phase and with the same broken plates as for its host (it shows its own)");
    this.Text("Tandem-Degraded-Id-weak-spot-scaling", "an enemy's weak spots as tough as the rest of it for the players near it (they break faster)");
    this.Text("Tandem-Degraded-Id-boss-grab-handed", "a boss's grab of another player shown on your screen (played on theirs only)");
    this.Text("Tandem-Degraded-Id-boss-grab-missed", "a boss's grab its host decided, played on your V (it missed you here)");
    this.Text("Tandem-Degraded-Id-body-incomplete", "a player's body is missing a part");
    this.Text("Tandem-Degraded-Id-workspot-not-entered", "an NPC could not take its work spot");
    this.Text("Tandem-Degraded-Id-downed-pose", "how a downed partner lies");
    this.Text("Tandem-Degraded-Id-workspot-unread", "what an NPC sits or leans on, read for the others");
    this.Text("Tandem-Degraded-Id-pose-data", "which of a player's poses have a third-person animation");
    this.Text("Tandem-Degraded-Id-pose-data-unread", "a player's pose read from the game's data");
    this.Text("Tandem-Degraded-Id-pose-not-playable", "a third-person animation of a player's scene pose");
    this.Text("Tandem-Degraded-Id-seat-move", "another player getting into a vehicle seat");
    this.Text("Tandem-Degraded-Id-rider-upright", "someone in a street car or on a bike: not shown, or shown standing");
    this.Text("Tandem-Degraded-Id-seat-stuck", "another player's body stuck, in or out of a seat or after a hit");
    this.Text("Tandem-Degraded-Id-game-key", "this game's key file (it cannot be read or kept: after a crash, this game comes back as a new player)");
    this.Text("Tandem-Degraded-Id-v-lipsync", "a player's mouth moving with their lines");
    this.Text("Tandem-Degraded-Id-scene-camera-missing", "a scene's camera was missing: your own view stays");
    this.Text("Tandem-Degraded-Id-scene-prop-not-held", "a prop of a scene would not go in its holder's hand: it is not shown there");
    this.Text("Tandem-Degraded-Id-carried-by-placement", "your V is carried in a vehicle by repeated placement");
    this.Text("Tandem-Degraded-Id-revive-ended-by-hand", "a revive's death effects were ended by hand");
    this.Text("Tandem-Degraded-Id-race-watched", "you could not get into the race car: you watch");
    this.Text("Tandem-Degraded-Id-v-slowed-as-entity", "your V is slowed another way than intended");
    this.Text("Tandem-Degraded-Id-radio-not-matched", "a car radio did not take its driver's station");
    this.Text("Tandem-Degraded-Id-radio-song-unmatched", "a car's song played from another point than its driver's");
    this.Text("Tandem-Degraded-Id-device-not-matched", "a device did not take the host's state");
    this.Text("Tandem-Degraded-Id-device-not-recorded", "too many devices changed: a new one may differ between players");
    this.Text("Tandem-Degraded-Id-device-hack-not-played", "a partner's hack of a device did not play here");
    this.Text("Tandem-Degraded-Id-device-hack-unattributed", "a partner's hack of a device played without their name");
    this.Text("Tandem-Degraded-Id-npc-hack-lost", "an enemy netrunner's hack on you was lost: their copy here came too late");
    this.Text("Tandem-Degraded-Id-landing-lost", "a jump that dropped you through ground not loaded yet: the game put you back where you last stood");
    this.Text("Tandem-Degraded-Id-landing-returned", "a jump whose ground never loaded: you were put back where you stood before, or beside your partner");
    this.Text("Tandem-Degraded-Id-world-stopped", "a running world: the game stopped your world's time (not a menu), co-op waits for it");
    this.Text("Tandem-Degraded-Id-world-still", "a running world: your world's time stands still and the game does not say why, co-op waits for it");
    this.Text("Tandem-Degraded-Id-host-clock", "the host's exact time (its line does not answer yet: movements can show late)");
    this.Text("Tandem-Degraded-Id-menu-stop-left", "a shop's screen that left without closing still stopped your world: started again by hand");
    this.Text("Tandem-Degraded-Id-screen-not-closed", "you were moved while a screen that would not close was open");
    this.Text("Tandem-Degraded-Id-police-not-spawned", "a police unit could not appear");
    this.Text("Tandem-Degraded-Id-quest-signals-dropped", "part of your paused story was lost: load your last save after leaving");
    this.Text("Tandem-Degraded-Id-no-room", "no room left for another body or animation");
    this.Text("Tandem-Degraded-Id-events-dropped", "some of the session's events were dropped while the game stalled");
    this.Text("Tandem-Degraded-Id-puppet-not-driven", "a player's body could not be moved");
    this.Text("Tandem-Degraded-Id-host-world", "the host's world on yours (you see your own story's areas and people)");
    this.Text("Tandem-Degraded-Id-host-entry", "one of the host's story people or crowds is not set in your world");
    this.Text("Tandem-Degraded-Id-community-switch", "the story's people coming and going in your world");
    this.Text("Tandem-Degraded-Id-world-nodes", "the host's story barricades and set dressing in your world");
    this.Text("Tandem-Degraded-Id-host-prefabs-cut", "some interiors or set dressing of the host's quests (too many at once to share)");
    this.Text("Tandem-Degraded-Id-host-world-node", "one of the host's story barricades or set dressings is not set in your world");
    this.Text("Tandem-Degraded-Id-stranded", "a way back from where your own story has not reached");
    this.Text("Tandem-Degraded-Id-host-entries", "the host's story people and crowds in your world (you see your own story's)");
    this.Text("Tandem-Degraded-Id-v-record-held", "your V's co-op gains wait for the save you joined from");
    this.Text("Tandem-Degraded-Id-v-record-failed", "some of your V's co-op gains were not given back, or not saved");
    this.Text("Tandem-Degraded-Id-v-record-unwritten", "your V's co-op gains could not be written to disk: a crash now would lose those since the last write");
    this.Text("Tandem-Degraded-Id-activity-not-marked", "an NCPD activity on your map shows your own state, not the host's");
    this.Text("Tandem-Degraded-Id-activity-untracked", "an NCPD activity you tracked was not tracked again: track it from the map");
    this.Text("Tandem-Degraded-Id-own-content-partly-done", "a gig or activity you finished on your own in co-op is done at home, but its map pin or world may still show it open, or its scene play again");
    this.Text("Tandem-Degraded-Id-helper-pay", "a quest you had done before paid you nothing for your help");
    this.Text("Tandem-Degraded-Id-prop-not-held", "an object another player moved could not be moved here");
    this.Text("Tandem-Degraded-Id-prop-put-back", "an object you knocked over was put back: the other player's game did not move it");
    this.Text("Tandem-Degraded-Id-prop-held-colliding", "an object another player moves may knock into things here");
    this.Text("Tandem-Degraded-Id-prop-awake", "an object that kept rocking here may lie a little apart for the other players");
    this.Text("Tandem-Degraded-Id-prop-not-recorded", "too many moved objects: one will look unmoved to a player who comes later");
    this.Text("Tandem-Degraded-Id-break-not-relayed", "too many things broke at once: some stay whole for the other players");
    this.Text("Tandem-Degraded-Id-stray-lock", "something that kept your V from acting, and no longer should have (lifted)");
    this.Text("Tandem-Degraded-Id-listen-hub", "the options of a conversation you listen in on: you read its lines and the choice made");
    this.Text("Tandem-Degraded-Id-listen-face", "the face of a character in a conversation you listen in on (its body follows)");
    this.Text("Tandem-Degraded-Id-own-crowd-kept", "your own passers-by and traffic where a partner's game fills the street (some are seen twice)");
    this.Text("Tandem-Degraded-Id-body-not-removed", "a car of your own game where a partner's game fills the street (only you see it)");
    this.Text("Tandem-Degraded-Id-body-not-hidden", "a passer-by of your own game that another game replaces here (it may show again)");
    this.Text("Tandem-Degraded-Id-car-left-behind", "a car of co-op's that could not be removed safely (it stays where it stood until you load a save)");
    this.Text("Tandem-Degraded-Id-body-deleted-late", "a character of co-op's that took too long to go (hidden by then)");
    this.Text("Tandem-Degraded-Id-saves-unread", "reading every save for the co-op menu (your co-op campaign or your V from last time may be missing)");
    this.Text("Tandem-Degraded-Id-stealth-scaling", "the host's stealth scaling on your V (your own NPCs notice it at single-player speed)");
    this.Text("Tandem-Degraded-Id-story-exception-stale", "an entry of exceptions.txt names nothing this game has (it is not applied)");
    this.Text("Tandem-Degraded-Id-quest-routers", "Dogtown's open world for a guest (its vendors, activities and gigs wait with the story)");
    this.Text("Tandem-Degraded-Id-quest-phase-tree", "a gig you finished on your own in co-op is held back at home only once it starts again, not at once");
    this.Text("Tandem-Degraded-Id-story-no-return", "the host's point of no return told to its guests (they learn of the ending at its credits)");
    this.Text("Tandem-Degraded-Id-game-version", "the game patch tandem was checked against (yours is newer: what changed in it is off)");
    this.Text("Tandem-Degraded-Id-scene-sections", "the section of the host's scene a watching guest is told of");
    this.Text("Tandem-Degraded-Id-scene-fades", "the host's scene fades, seen by a watching guest");
    this.Text("Tandem-Degraded-Id-scene-grip", "a scene prop held by a shared NPC as the host's actor holds it (the item's own grip shows)");
    this.Text("Tandem-Degraded-Id-gunner-guns-idle", "our vehicle's guns turned to a remote gunner's aim");
    this.Text("Tandem-Degraded-Id-conversation-not-judged", "a side character's conversation where you landed after a fast travel (it did not start)");
    this.Text("Tandem-Degraded-Id-tick-twice", "co-op's work every frame, which ran twice (it may have run fast or jerky)");
    this.Text("Tandem-Degraded-Id-vendor-pins", "a vendor whose shop icon comes just before his greeting (the Japantown junk shops) does not talk to you");
  }

  // The session and its reasons, then play: names, story, objects, loot,
  // revive, rides, travel, the phone, campaigns.
  private func DefinePlay() -> Void {
    this.Text("Tandem-Session-JoinedOf", "Joined {1}'s session");
    this.Text("Tandem-Session-JoinedApart", "Joined {1}'s session. To go to them: your phone, {1}, Join");
    this.Text("Tandem-Session-OpeningFirst", "Your V's opening plays first: you join {1} as soon as it lets you go");
    this.Text("Tandem-Session-IntroFirst", "Your V plays its own intro first: you join your friend when it ends.");
    this.Text("Tandem-Session-OpeningGoesOn", "Your V's opening goes on: once it lets you go, Join {1} brings you there");
    this.Text("Tandem-Session-Joined", "Joined the co-op session");
    this.Text("Tandem-Session-YouLeft", "You left the co-op session");
    this.Text("Tandem-Session-HomeFirst", "Your own save loads first, then the session you chose starts");
    this.Text("Tandem-Session-PlayerJoined", "{1} joined the session");
    this.Text("Tandem-Session-PlayerLeft", "{1} left the session");
    this.Text("Tandem-Session-PlayerAway", "{1} lost the connection: their place is kept for 3 minutes");
    this.Text("Tandem-Session-PlayerBack", "{1} is back");
    this.Text("Tandem-Session-Ended", "Co-op session ended: {1}");
    this.Text("Tandem-Session-Waiting", "Connection to {1} lost: trying again ({2} s)");
    this.Text("Tandem-Session-WaitingDown", "Connection to {1} lost, and you're down: your own save loads in {2} s, with what you earned, unless they come back");
    this.Text("Tandem-Session-BackWith", "Back with {1}");
    this.Text("Tandem-Session-Resync", "Resyncing with the host...");
    this.Text("Tandem-Reason-Refused", "refused: {1}");
    this.Text("Tandem-Reason-Full", "the session is full");
    this.Text("Tandem-Reason-FullMax", "the session is full (4 players at most)");
    this.Text("Tandem-Reason-FullHost", "the session is full (its host takes fewer players)");
    this.Text("Tandem-Reason-Version", "your tandem and the host's are different releases: both players need the same one");
    this.Text("Tandem-Reason-NoExpansion", "your game has no Phantom Liberty: tandem needs the expansion on every player's game");
    this.Text("Tandem-Reason-HostNoExpansion", "the host's game has no Phantom Liberty: tandem needs the expansion on every player's game");
    this.Text("Tandem-Said-StrangerVersion", "A player could not join: their tandem and yours are different releases. Both players need the same one.");
    this.Text("Tandem-Said-RefusedVersion", "{1} could not join: their tandem ({2}) and yours are different releases. Both players need the same one.");
    this.Text("Tandem-Said-RefusedVersionNoBuild", "{1} could not join: their tandem and yours are different releases. Both players need the same one.");
    this.Text("Tandem-Said-RefusedTheirExpansion", "{1} could not join: their game has no Phantom Liberty (tandem needs the expansion on every player's game)");
    this.Text("Tandem-Said-RefusedOurExpansion", "{1} could not join: your game has no Phantom Liberty (tandem needs the expansion on every player's game)");
    this.Text("Tandem-Said-DiffersBuild", "{1} runs tandem {2}, not your release: install the same release on both games");
    this.Text("Tandem-Said-DiffersGame", "{1}'s game is version {2}, not yours");
    this.Text("Tandem-Said-DiffersScriptsTweaks", "{1}'s tandem scripts and tweaks differ from yours: install the whole release again on both games");
    this.Text("Tandem-Said-DiffersScripts", "{1}'s tandem scripts differ from yours: install the whole release again on both games");
    this.Text("Tandem-Said-DiffersTweaks", "{1}'s tandem tweaks differ from yours: install the whole release again on both games");
    this.Text("Tandem-Said-GameVersion", "This tandem is made for Cyberpunk 2077 patch {1}; your game is version {2}. Co-op is off. Update your game, or install the tandem release made for it.");
    this.Text("Tandem-Said-ModMissing", "{1} is not installed: tandem needs it, {2} or newer. Co-op is off. Close the game and extract the whole tandem zip into the game's folder again: {1} is in it.");
    this.Text("Tandem-Said-ModOld", "{1} is too old: tandem needs {2} or newer. Co-op is off. Close the game and extract the whole tandem zip into the game's folder again: the right {1} is in it.");
    this.Text("Tandem-Said-ScriptsMissing", "Some of tandem's files are missing (red4ext/plugins/tandem/scripts). Co-op is off. Close the game and extract the whole tandem zip into the game's folder again.");
    this.Text("Tandem-Said-TweaksMissing", "Some of tandem's files are missing (r6/tweaks/tandem). Co-op is off. Close the game and extract the whole tandem zip into the game's folder again.");
    this.Text("Tandem-Said-ExpansionDisabled", "Phantom Liberty is owned but not installed or not enabled in this game. tandem needs it on every player's game (the items, vehicles and Relic perks a V brings only exist with it). Install and enable it. Co-op is off.");
    this.Text("Tandem-Said-ExpansionMissing", "This game does not have the Phantom Liberty expansion. tandem needs it on every player's game (the items, vehicles and Relic perks a V brings only exist with it). Co-op is off.");
    this.Text("Tandem-Reason-ListenPort", "UDP port {1} is in use: close the other program or the other game that has it, then host again");
    this.Text("Tandem-Reason-UnknownHost", "no computer named {1} was found: check the address");
    this.Text("Tandem-Reason-UnknownRelay", "the server that finds games ({1}) was not found: check your connection");
    this.Text("Tandem-Reason-Socket", "could not open a network socket");
    this.Text("Tandem-Reason-NeedsRelay", "a join code needs a relay (relay = host:port in tandem.ini)");
    this.Text("Tandem-Reason-RelayError", "the relay refused us (error {1})");
    this.Text("Tandem-Reason-Ended", "the session ended");
    // (Silent for 5 s: whose line or game it was, nobody can tell.)
    this.Text("Tandem-Reason-HostGone", "the connection to the host was lost");
    // (A host's goodbye, net_thread.cpp: read by its guests.)
    this.Text("Tandem-Reason-HostLeft", "the host left");
    this.Text("Tandem-Reason-HostClosed", "the host's game closed");
    this.Text("Tandem-Reason-Unreachable", "their game did not answer");
    this.Text("Tandem-Reason-Connecting", "connecting");
    this.Text("Tandem-Reason-RelaySilent", "no answer from the server that finds games: check your connection");
    this.Text("Tandem-Reason-RelayToken", "the relay refused our host token");
    this.Text("Tandem-Reason-RelayNoSession", "the host left");
    this.Text("Tandem-Reason-RelayBusy", "the server that finds games is full: try again in a minute");
    this.Text("Tandem-Reason-RelayTaken", "another host holds this session on the relay");
    this.Text("Tandem-Reason-RelayNoCode", "no game has this code: ask your friend for their current one");
    this.Text("Tandem-Reason-RelayThrottled", "too many join attempts: try again in a minute");
    this.Text("Tandem-Reason-RelaySocket", "could not open a socket to the relay");
    this.Text("Tandem-Reason-RelayReconnecting", "the relay went silent: reconnecting");
    this.Text("Tandem-Reason-RelayLost", "the server that finds games stopped answering");
    this.Text("Tandem-Reason-RelayMoved", "your internet address changed: connecting again");
    this.Text("Tandem-Reason-RelayLoop", "the relay's servers disagree (sent on twice)");
    this.Text("Tandem-Reason-RelayIpv6", "the relay sent us to an address we cannot reach (IPv6)");
    this.Text("Tandem-Reason-RelayDraining", "the relay is restarting: try again in a moment");
    this.Text("Tandem-Reason-RelaySourceBusy", "too many sessions are hosted from your internet connection: end one, or try again in a minute");
    this.Text("Tandem-Player-Unnamed", "Player {1}");

    // Names (the co-op menu's prompt; the host's (2), (3)).
    this.Text("Tandem-Name-Title", "Your co-op name");
    this.Text("Tandem-Name-Ask", "The name the other players see over your V and in their party list: 1 to 16 characters (cancel: V for now)");
    this.Text("Tandem-Name-Invalid", "Not a name: {1}. 1 to 16 characters, without ; or #");
    this.Text("Tandem-Session-Renamed", "{1} is taken in this session: the others see you as {2}");
    this.Text("Tandem-List-Or", " or ");
    this.Text("Tandem-List-And", " and ");
    // Players elsewhere, pausing, on the phone.
    this.Text("Tandem-Elsewhere-Back", "{1} is back");
    this.Text("Tandem-Elsewhere-Cyberspace", "{1} is in cyberspace");
    this.Text("Tandem-Elsewhere-Braindance", "{1} is in a braindance");
    this.Text("Tandem-Elsewhere-JohnnyMemory", "{1} is living one of Johnny's memories");
    this.Text("Tandem-Elsewhere-Johnny", "{1} is Johnny Silverhand now");
    this.Text("Tandem-Elsewhere-Somewhere", "{1} is somewhere else for now");
    this.Text("Tandem-Elsewhere-Someone", "{1} is someone else for now");
    this.Text("Tandem-Pause-By", "{1} paused the game");
    this.Text("Tandem-Phone-Declined", "{1} declined the call");
    this.Text("Tandem-Phone-Answered", "{1} answered the call");
    this.Text("Tandem-Phone-HostOnly", "Only {1} can answer this contact: it is theirs alone");
    this.Text("Tandem-Phone-Away", "Too far from {1}: you can only answer calls that leave no choice");
    this.Text("Tandem-Phone-AwayReply", "Too far from {1} to reply for them");
    this.Text("Tandem-Phone-HostOnlyDial", "Only {1} can call this contact: it is theirs alone");
    this.Text("Tandem-Phone-AwayDial", "Too far from {1} to call for them");
    this.Text("Tandem-Dialogue-Suggests", "{1} suggests: {2}");
    this.Text("Tandem-Dialogue-Suggested", "You suggest: {1}. {2} chooses");
    this.Text("Tandem-Dialogue-HostPicks", "{1} chooses the answers here. Pick one to suggest it");
    // A player's mark on the option they suggest (Dialogue.reds).
    this.Text("Tandem-Dialogue-MarkSuggests", "{1} suggests");
    // Story.
    this.Text("Tandem-Story-NotRestored", "Co-op: your story could not be restored exactly. Load your last save");
    this.Text("Tandem-Story-SceneStarted", "{1} started a scene");
    this.Text("Tandem-Story-Busy", "{1} is busy");
    this.Text("Tandem-Story-Join", "Join {1}");
    this.Text("Tandem-Story-NoReturn", "{1} passed the point of no return: the ending follows. At its credits you go home");
    this.Text("Tandem-Story-NoteAhead", "{1} is further in the story: spoilers ahead. Your own story stays where it is");
    this.Text("Tandem-Story-NoteEnding", "{1} is playing the ending. You can watch; at its credits you go home");
    this.Text("Tandem-Story-NoteBehind", "{1} is behind you in the story: quests you have done pay XP and eddies for your help, once, and no items");
    this.Text("Tandem-Story-OnYourOwn", "Away from {1}, gigs and NCPD work are your own and count in your game. Near {1}, yours wait");
    this.Text("Tandem-Gig-OursWaits", "{1} is near: your gig, {2}, stops here and their game's is played. It goes on where you left it, 200 m apart");
    this.Text("Tandem-Gig-OursGoesOn", "{1} is near and has done this gig, {2}: yours goes on, together");
    this.Text("Tandem-Gig-TheirsWaits", "{1} is in the middle of a gig, {2}. It stops while you are within 200 m: stay back to let them finish it");
    this.Text("Tandem-Gig-TheirsGoesOn", "{1} is in the middle of a gig you have done, {2}: join in. The reward is theirs");
    this.Text("Tandem-Reward-Helped", "You have done this quest before: XP and eddies for your help, no items");
    this.Text("Tandem-Reward-PaidInCoop", "This reward was already yours in co-op: it is not paid twice");
    this.Text("Tandem-Scene-InScene", "{1} is in a scene");
    this.Text("Tandem-Scene-Watch", "Watch the scene");
    this.Text("Tandem-Scene-LeaveCamera", "Leave the camera");
    this.Text("Tandem-Spectate-Watching", "Watching through {1}'s eyes.");
    this.Text("Tandem-Spectate-Taken", "Watching {1}: the story takes them somewhere you can't follow.");
    this.Text("Tandem-Spectate-Missing", "Watching {1}: their story is somewhere your game can't show.");
    this.Text("Tandem-Spectate-Leave", "Stop watching");
    this.Text("Tandem-Spectate-Mark", "Mark this for {1}");
    this.Text("Tandem-Spectate-Offer", "Watch through their eyes");
    this.Text("Tandem-Seats-Full", "No free seat in this car.");
    this.Text("Tandem-Seats-StoryDrives", "The story drives this one: you ride along");
    this.Text("Tandem-Spectate-Ask", "You can watch {1}'s scene through their eyes.");
    // Quest prefabs and story gates (StoryWorld.reds).
    this.Text("Tandem-Prefabs-Missing", "{1}'s quest is somewhere your game cannot load: follow them, or watch through their eyes when the story allows.");
    this.Text("Tandem-Gates-WatsonBehind", "{1}'s story has lifted the Watson lockdown, yours has not: you cannot leave Watson on foot. Ride in {1}'s car to go with them.");
    this.Text("Tandem-Gates-WatsonBehindHost", "{1}'s story is still in the Watson lockdown: they cannot leave Watson on foot. Pick them up in your car.");
    this.Text("Tandem-Gates-DogtownBehind", "{1}'s story has opened Dogtown, yours has not: its gate stays shut for you. Ride in {1}'s car to go in with them.");
    this.Text("Tandem-Gates-DogtownBehindHost", "Dogtown is not open yet in {1}'s story: its gate stays shut for them. Pick them up in your car.");
    this.Text("Tandem-Gates-WatsonMet", "{1} is past the Watson lockdown your story still keeps. Ride in {1}'s car to follow.");
    this.Text("Tandem-Gates-DogtownMet", "{1} is in Dogtown, still shut in your story. Ride in {1}'s car to follow.");
    // Quest interactions: a guest's use of the host's objects.
    this.Text("Tandem-Interact-HostOnly", "{1} must do this");
    this.Text("Tandem-Interact-Taken", "{1}'s world: someone else got there first");
    this.Text("Tandem-Interact-TooFar", "Too far from it in {1}'s world");
    this.Text("Tandem-Interact-Missing", "Not there in {1}'s world right now");
    this.Text("Tandem-Interact-Busy", "{1} is busy: try again in a moment");
    this.Text("Tandem-Turrets-Busy", "{1} is controlling this turret");
    this.Text("Tandem-Turrets-BusyCamera", "{1} is looking through this camera");
    this.Text("Tandem-Remote-CarBusy", "{1} is driving this car");
    this.Text("Tandem-Remote-CarTheirs", "{1}'s car: only they can take control of it");
    this.Text("Tandem-Devices-HackedBy", "Hacked by {1}");
    this.Text("Tandem-Devices-HackedByDescription", "{1} hacked this device, for as long as the hack lasts");
    // Loot, markers.
    this.Text("Tandem-Loot-Taken", "Someone already took it");
    this.Text("Tandem-Loot-TakenBy", "{1} picked it up first");
    // Other mods (Mods.reds, docs/architecture/mod-compat.md).
    this.Text("Tandem-Menu-Mods", "Partners' mods");
    this.Text("Tandem-Menu-DoneCoop", "Done in co-op");
    this.Text("Tandem-Done-Line", "{1}: with {2}");
    this.Text("Tandem-Done-LineUnfinished", "{1}: with {2}, not finished");
    this.Text("Tandem-Done-SomeHost", "a partner");
    this.Text("Tandem-Done-Unknown", "A quest");
    this.Text("Tandem-Done-None", "Nothing done in co-op yet");
    this.Text("Tandem-Mods-TheyHave", "{1} has mods you don't ({2})");
    this.Text("Tandem-Mods-YouHave", "You have mods {1} doesn't ({2})");
    this.Text("Tandem-Mods-Same", "{1} has the same mods as you");
    this.Text("Tandem-Mods-Differ", "Mods: {1}");
    this.Text("Tandem-Mods-DifferWhere", "Your mods and {1}'s differ: some things may look or act otherwise here. Which: pause menu, Co-op, More options, Partners' mods");
    this.Text("Tandem-Mods-Category-Items", "{1} with new items (shown as similar vanilla ones)");
    this.Text("Tandem-Mods-Category-Vehicles", "{1} with new vehicles (shown as similar vanilla ones)");
    this.Text("Tandem-Mods-Category-Characters", "{1} with new characters (shown as vanilla ones)");
    this.Text("Tandem-Mods-Category-Looks", "{1} with new looks (shown with vanilla pieces)");
    this.Text("Tandem-Mods-Category-Gameplay", "{1} changing gameplay (the host's rules apply to shared enemies)");
    this.Text("Tandem-Mods-Category-Unknown", "{1} tandem can't sort");
    this.Text("Tandem-Mods-Category-Local", "{1} only changing how the game looks or sounds (fine either way)");
    this.Text("Tandem-Mods-Seen", "{1} sees {2} of your things as vanilla ones: mods they don't have");
    this.Text("Tandem-Mods-NamesCame", "{1}'s mod names are in Co-op, Partners' mods");
    this.Text("Tandem-Mods-Names", "{1}'s mods you don't have: {2}");
    this.Text("Tandem-Mods-ReplacedCount", "Shown otherwise this session ({1}):");
    this.Text("Tandem-Mods-Nothing", "nothing");
    this.Text("Tandem-Mods-NoneCompared", "No other player's mods compared yet");
    this.Text("Tandem-Mods-Replaced-Weapon", "{1}'s weapon comes from a mod you don't have: shown as a similar one ({2})");
    this.Text("Tandem-Mods-Replaced-Clothing", "{1}'s clothes come from a mod you don't have: shown plain or left off ({2} pieces)");
    this.Text("Tandem-Mods-Replaced-Look", "{1}'s look has pieces from a mod you don't have: left off ({2})");
    this.Text("Tandem-Mods-Replaced-Vehicle", "{1}'s vehicle comes from a mod you don't have: shown as a similar one ({2})");
    this.Text("Tandem-Mods-Replaced-Character", "Characters from {1}'s game come from a mod you don't have: shown as vanilla ones ({2})");
    this.Text("Tandem-Mods-Replaced-CharacterLook", "Characters from {1}'s game wear looks from a mod you don't have: shown in their usual look ({2})");
    this.Text("Tandem-Mods-Replaced-Item", "An item from {1} comes from a mod you don't have: it can't come into your game and stays theirs ({2})");
    this.Text("Tandem-Mods-Replaced-Effect", "Effects from {1}'s game come from a mod you don't have: not shown ({2})");
    this.Text("Tandem-Mods-Replaced-Radio", "{1}'s radio station isn't installed here: the radio stays off");
    this.Text("Tandem-Mods-Line-Weapon", "{1}'s weapon {2}");
    this.Text("Tandem-Mods-Line-Clothing", "{1}'s clothing {2}");
    this.Text("Tandem-Mods-Line-Look", "{1}'s look piece {2}");
    this.Text("Tandem-Mods-Line-Vehicle", "{1}'s vehicle {2}");
    this.Text("Tandem-Mods-Line-Character", "a character of {1}'s game {2}");
    this.Text("Tandem-Mods-Line-CharacterLook", "a character look of {1}'s game {2}");
    this.Text("Tandem-Mods-Line-Item", "an item from {1} {2}");
    this.Text("Tandem-Mods-Line-Effect", "an effect from {1}'s game {2}");
    this.Text("Tandem-Mods-Line-Radio", "{1}'s radio station {2}");
    this.Text("Tandem-Trade-Unknown", "{1} offers an item from a mod you don't have: it can't be traded");
    this.Text("Tandem-World-WeatherIsHost", "Another mod changes your weather: in co-op the host's weather stays");
    this.Text("Tandem-Time-ModSlow", "A mod slowed time: shared as a time bubble around you");
    this.Text("Tandem-Marker-Description", "Another V, in your city");
    this.Text("Tandem-Marker-Wanted", "Wanted by the NCPD: {1} of 5 stars");
    this.Text("Tandem-Marker-WantedSearching", "Wanted by the NCPD: {1} of 5 stars, out of their sight");
    this.Text("Tandem-Marker-Distance", "{1}  {2}");
    this.Text("Tandem-Marker-Metres", "{1}M");
    this.Text("Tandem-Marker-Kilometres", "{1}KM");
    // Down, revive, respawn.
    this.Text("Tandem-Revive-Down", "You are down. {1} can revive you");
    this.Text("Tandem-Revive-DownAlone", "You are down");
    // (revive::RespawnWhy: 3 s after their fight, or 30 s.)
    this.Text("Tandem-Revive-Out", "You are out. You get up beside {1} once their fight is over, in about 30 s at most");
    this.Text("Tandem-Revive-OutAgain", "Down again within 5 minutes: no revive this time. You get up beside {1} in about 30 s at most");
    this.Text("Tandem-Revive-AllDown", "Everyone is down");
    this.Text("Tandem-Revive-WaitHost", "Everyone is down. Waiting for {1} to load the last checkpoint");
    this.Text("Tandem-Revive-RevivedBy", "{1} revived you. Fall again within 5 minutes and nobody can revive you");
    this.Text("Tandem-Revive-BackBeside", "Back beside {1}");
    this.Text("Tandem-Revive-PlayerDown", "{1} is down");
    this.Text("Tandem-Revive-PlayerOut", "{1} is out");
    this.Text("Tandem-Revive-PlayerOutUp", "{1} is out, and will get up without your help");
    this.Text("Tandem-Revive-PlayerUp", "{1} is back up");
    this.Text("Tandem-Revive-Prompt", "Revive");
    this.Text("Tandem-Revive-Reviving", "Reviving {1}");
    this.Text("Tandem-Revive-KeepHolding", "Hold to revive");
    this.Text("Tandem-Revive-RevivingYou", "{1} is reviving you");
    this.Text("Tandem-Revive-StayDown", "Stay down");
    this.Text("Tandem-Revive-UpIn", "You are down. Up beside {1} in {2} s");
    this.Text("Tandem-Revive-UpInAny", "You are down. Up beside a partner in {1} s");
    this.Text("Tandem-Revive-UpInHold", "You are down. Up beside {1} in {2} s, or hold the phone key");
    this.Text("Tandem-Revive-UpInAnyHold", "You are down. Up beside a partner in {1} s, or hold the phone key");
    this.Text("Tandem-Revive-HoldUp", "Hold: get up beside {1}");
    this.Text("Tandem-Revive-HoldUpAny", "Hold: get up beside a partner");
    this.Text("Tandem-Revive-Done", "Revived");
    this.Text("Tandem-Revive-CarMoving", "Wait for the car to stop");
    this.Text("Tandem-Revive-OutOfCar", "Pulled out of the wreck");
    this.Text("Tandem-Revive-AtRipperdoc", "Patched up at a ripperdoc");
    this.Text("Tandem-Revive-AtPoint", "Patched up, back on your feet at {1}");
    this.Text("Tandem-Revive-StayedNear", "No way out of here: back on your feet where you fell");
    this.Text("Tandem-Revive-BackInCar", "Back in {1}'s car");
    // Rides and the NCART.
    this.Text("Tandem-Transit-GotOffAt", "{1} got off the NCART at {2}");
    this.Text("Tandem-Transit-GotOff", "{1} got off the NCART");
    this.Text("Tandem-Transit-RidingToward", "{1} is riding the NCART toward {2}");
    this.Text("Tandem-Transit-Riding", "{1} is riding the NCART");
    this.Text("Tandem-Transit-Skipping", "{1} is skipping the NCART ride");
    this.Text("Tandem-Transit-Leaving", "{1}'s ride is leaving: ride along, or follow");
    this.Text("Tandem-Transit-RideWith", "Ride with {1}");
    this.Text("Tandem-Transit-Follow", "Follow");
    this.Text("Tandem-Transit-Following", "Following {1}: join them when the ride is over");
    this.Text("Tandem-Transit-YouRide", "You ride with {1}");
    this.Text("Tandem-Transit-Full", "No seat for you in {1}'s ride: follow it, and join them when it is over");
    this.Text("Tandem-Transit-RideOver", "the ride is over");
    // Fast travel and regroup.
    this.Text("Tandem-Travel-OnTheWay", "{1} is on the way");
    this.Text("Tandem-Travel-Stays", "{1} stays where they are");
    this.Text("Tandem-Travel-FastTravelledTo", "{1} fast travelled to {2}");
    this.Text("Tandem-Travel-FastTravelled", "{1} fast travelled");
    this.Text("Tandem-Travel-Labelled", "{1}: {2}");
    this.Text("Tandem-Travel-Scene", "{1} is starting a scene");
    this.Text("Tandem-Travel-Taken", "{1} was taken somewhere else");
    this.Text("Tandem-Travel-ShutIn", "The story shut a door behind {1}. Join {1}?");
    this.Text("Tandem-Lift-Waits", "The lift waits a moment for {1}");
    this.Text("Tandem-Travel-Along", "The story took {1} elsewhere, and you with them");
    this.Text("Tandem-Company-Unseen", "{1}'s story: nobody sees you");
    this.Text("Tandem-Company-Watched", "Seeing through your eyes: {1}");
    this.Text("Tandem-Company-Along", "The story moves on");
    this.Text("Tandem-Company-AlongAbout", "You are back beside {1}");
    this.Text("Tandem-Company-Eyes", "Through {1}'s eyes");
    this.Text("Tandem-Company-EyesAbout", "The story plays here, and you are in it");
    this.Text("Tandem-Travel-Asks", "{1} asks you to join them");
    this.Text("Tandem-Travel-Join", "Join {1}");
    this.Text("Tandem-Activities-WaitingAll", "Waiting for the others to agree...");
    this.Text("Tandem-Activities-WaitingSleep", "Waiting for the others to agree to sleep until {1}...");
    this.Text("Tandem-Activities-WaitingWait", "Waiting for the others to agree to wait until {1}...");
    this.Text("Tandem-Activities-Agrees", "{1} agrees");
    this.Text("Tandem-Activities-MovedOn", "{1} moved on to {2}");
    this.Text("Tandem-Activities-Slept", "{1} slept until {2}");
    this.Text("Tandem-Activities-Waited", "{1} waited until {2}");
    this.Text("Tandem-Activities-CannotSkip", "{1} wants to skip time: you can't right now");
    this.Text("Tandem-Activities-AsksSleep", "{1} wants to sleep until {2}");
    this.Text("Tandem-Activities-AsksWait", "{1} wants to wait until {2}");
    this.Text("Tandem-Activities-AgreeSleep", "Agree to sleep until {1}");
    this.Text("Tandem-Activities-AgreeWait", "Agree to wait until {1}");
    this.Text("Tandem-Activities-WaitingFor", "Waiting for {1}...");
    this.Text("Tandem-Activities-Photo", "{1} is in photo mode");
    this.Text("Tandem-Activities-Back", "{1} is back");
    this.Text("Tandem-Contest-Duel", "{1} is in a fist fight: you can only watch");
    this.Text("Tandem-Contest-Race", "{1} is in a race");
    this.Text("Tandem-Contest-Range", "{1} is in a shooting contest");
    this.Text("Tandem-Contest-Other", "{1} is in a contest");
    this.Text("Tandem-Contest-Over", "{1}'s contest is over");
    this.Text("Tandem-Contest-WatchOnly", "This is {1}'s fight: your hits don't count");
    this.Text("Tandem-Race-Offer", "{1} is lining up for a street race");
    this.Text("Tandem-Race-Join", "Join {1}'s race");
    this.Text("Tandem-Race-Joining", "Joining {1}'s race…");
    this.Text("Tandem-Race-Joined", "{1} joins your race");
    this.Text("Tandem-Race-Grid", "On the grid: wait for the start");
    this.Text("Tandem-Race-Ready", "Get ready…");
    this.Text("Tandem-Race-Go", "Go!");
    this.Text("Tandem-Race-TooLate", "{1}'s race has started: you watch");
    this.Text("Tandem-Race-NoCar", "No car for {1}'s race: you watch");
    this.Text("Tandem-Race-Finished", "You finished #{1}");
    this.Text("Tandem-Race-Over", "{1}'s race is over");
    this.Text("Tandem-Race-Abandoned", "{1} left the race: it is over");
    this.Text("Tandem-Race-Left", "You left {1}'s race");
    this.Text("Tandem-Race-RacerLeft", "{1} left the race");
    this.Text("Tandem-Race-Standings", "Race");
    this.Text("Tandem-Race-Npc", "Racer {1}");
    this.Text("Tandem-Race-Checkpoint", "Checkpoint {1}");
    this.Text("Tandem-OpenWorld-HostRunning", "{1}'s activity");
    this.Text("Tandem-Race-Out", "out");
    this.Text("Tandem-Activities-CantNow", "{1} can't skip time right now");
    this.Text("Tandem-Activities-Declined", "{1} declined");
    this.Text("Tandem-Activities-NoAnswer", "{1} didn't answer");
    this.Text("Tandem-Activities-Cancelled", "Time skip cancelled");
    this.Text("Tandem-Activities-AlreadyAsking", "{1} is already asking to skip time");
    this.Text("Tandem-Activities-IsDown", "{1} is down");
    this.Text("Tandem-Activities-Bending", "{1} is bending time");
    this.Text("Tandem-Activities-Elsewhere", "{1} is somewhere else");
    this.Text("Tandem-Activities-Paused", "{1} paused the game");
    this.Text("Tandem-Activities-CantSkip", "Time can't be skipped now");
    this.Text("Tandem-Activities-SleepWith", "You go to sleep too: waiting for {1}'s answer");
    this.Text("Tandem-Breach-Already", "{1} breached this network first");
    this.Text("Tandem-Breach-AlreadyWorld", "This network was breached already");
    this.Text("Tandem-Trade-Prompt", "Trade");
    this.Text("Tandem-Trade-Asked", "Asked {1} to trade");
    this.Text("Tandem-Trade-Asks", "{1} wants to trade");
    this.Text("Tandem-Trade-HintWith", "Trade with {1}");
    this.Text("Tandem-Trade-PriceMissing", "Trade: the asked price is not on the table");
    this.Text("Tandem-Trade-Done", "Trade with {1} done");
    this.Text("Tandem-Trade-Theirs", "That is {1}'s until you both agree");
    this.Text("Tandem-Trade-NotForTrade", "Not for trade: {1}");
    this.Text("Tandem-Trade-OnTable", "It is on the table already");
    this.Text("Tandem-Trade-TableFull", "The table is full");
    this.Text("Tandem-Trade-Agreed", "You agreed to this table: take your agreement back to change it");
    this.Text("Tandem-Trade-NoLonger", "You no longer have all you put on the table: it is updated");
    this.Text("Tandem-Trade-YouHave", "You have {1} eddies");
    this.Text("Tandem-Trade-InputGive", "Eddies you give (now {1})");
    this.Text("Tandem-Trade-InputAsk", "Eddies you ask for in return (now {1})");
    this.Text("Tandem-Trade-SideOf", "{1}: {2}");
    this.Text("Tandem-Trade-SideYou", "You: {1}");
    this.Text("Tandem-Trade-SideHolds", "{1} items, {2} eddies");
    this.Text("Tandem-Trade-SideAsks", "{1}, asks {2}");
    this.Text("Tandem-Trade-SideAgreed", "{1} - AGREED");
    this.Text("Tandem-Trade-Agree", "Agree to the trade");
    this.Text("Tandem-Trade-AgreeBack", "Take back your agreement");
    this.Text("Tandem-Trade-Agreeing", "Agreeing... (keeping your side safe)");
    this.Text("Tandem-Trade-NotKept", "Not agreed: your V's record could not be written to the disk");
    this.Text("Tandem-Trade-LeftShort", "A trade that was cut off is over: you no longer have your side of it as it was. Nothing more changes hands");
    this.Text("Tandem-Trade-TheyShort", "The trade with {1} that was cut off is over: they no longer have their side of it. Nothing more changes hands");
    this.Text("Tandem-Trade-DoneLate", "Your trade with {1} that was cut off is done now: your side is theirs, theirs is yours");
    this.Text("Tandem-Trade-HintGive", "Eddies you give");
    this.Text("Tandem-Trade-HintAsk", "Eddies you ask for");
    this.Text("Tandem-Trade-Declined", "{1} declined to trade");
    this.Text("Tandem-Trade-NoAnswer", "{1} did not answer");
    this.Text("Tandem-Trade-TooFar", "Trade ended: {1} is too far");
    this.Text("Tandem-Trade-Combat", "Trade ended: combat");
    this.Text("Tandem-Trade-Down", "Trade ended: a player is down");
    this.Text("Tandem-Trade-Left", "Trade ended: {1} left");
    this.Text("Tandem-Trade-Busy", "{1} is trading with someone else");
    this.Text("Tandem-Trade-Refuses", "{1} does not trade");
    this.Text("Tandem-Trade-Cancelled", "Trade cancelled");
    this.Text("Tandem-Trade-Not-Inventory", "not in your inventory");
    this.Text("Tandem-Trade-Not-Item", "not an item");
    this.Text("Tandem-Trade-Not-Eddies", "eddies have their own line");
    this.Text("Tandem-Trade-Not-Quest", "a quest item");
    this.Text("Tandem-Trade-Not-Iconic", "an iconic or important item");
    this.Text("Tandem-Trade-Not-Hidden", "not an item to trade");
    this.Text("Tandem-Trade-Not-Unsellable", "it cannot be sold");
    this.Text("Tandem-Vendor-Trade", "Trade");
    this.Text("Tandem-Vendor-Dead", "{1} is dead");
    this.Text("Tandem-Vendor-NotNow", "You can't trade with {1} right now");
    this.Text("Tandem-Vendor-NotHere", "{1} doesn't trade with you yet");
    this.Text("Tandem-Vendor-Locked", "{1}'s shop isn't open to you yet");
    this.Text("Tandem-Vendor-StoryHeld", "{1} won't talk to you here: their talk is part of the host's story. Trade with them beside the host");
    this.Text("Tandem-Trade-Not-Equipped", "unequip it first");
    this.Text("Tandem-Trade-Not-Single", "it cannot be given");
    this.Text("Tandem-Trade-Not-UsedUp", "it would be used up");
    this.Text("Tandem-Trade-Not-Charges", "it is counted in charges");
    this.Text("Tandem-Garage-Credited", "{1} got a vehicle: noted as earned with them");
    this.Text("Tandem-Garage-Kept", "New vehicle in your garage, earned with {1}");
    this.Text("Tandem-Garage-LendLeft", "{1}'s car: they left the session");
    this.Text("Tandem-Garage-LendAboard", "{1}'s car: only with them aboard");
    this.Text("Tandem-Garage-LendKept", "{1}'s car: they keep it to themselves");
    this.Text("Tandem-Levels-Scaled", "Co-op: enemies are scaled to level {1}");
    this.Text("Tandem-Scaling-On", "Co-op: enemies near more than one of you are tougher");
    this.Text("Tandem-Saves-Failed", "Co-op: the game could not be saved. Save it yourself to keep what your V earned.");
    this.Text("Tandem-Saves-WhenYouCan", "Co-op: save your game when you can, to keep what your V earned.");
    this.Text("Tandem-Saves-NotRestored", "Co-op: your game could not be put back as it was. Load your last save.");
    this.Text("Tandem-Exit-Saving", "Co-op: saving your V before exiting...");
    this.Text("Tandem-Exit-NotSaved", "Co-op: your V could not be saved, so the game did not exit. You are out of the session: save when you can, or exit again to quit without saving.");
    this.Text("Tandem-Exit-Title", "Exit without saving your V?");
    this.Text("Tandem-Exit-HostTitle", "End the session?");
    this.Text("Tandem-Exit-HostAsk", "You are hosting: the session ends for {1} too. They keep what they earned. Exit?");
    this.Text("Tandem-Exit-CannotSave", "Your V cannot be saved right now ({1}). Exiting now loses what it earned in this co-op session: XP, loot, rewards. Exit anyway, or stay and exit once it can be saved?");
    this.Text("Tandem-Exit-Why-Combat", "you are in combat");
    this.Text("Tandem-Exit-Why-Scene", "a scene or a quest holds the save");
    this.Text("Tandem-Exit-Why-Down", "your V is down");
    this.Text("Tandem-Exit-Why-Dirty", "your game could not be put back as it was after the session");
    this.Text("Tandem-Exit-Why-Other", "the game does not allow a save here");
    this.Text("Tandem-Checkpoint-Saving", "Co-op checkpoint: saving your V, back in the session in a moment");
    this.Text("Tandem-Checkpoint-Saved", "Co-op checkpoint: your V is saved");
    this.Text("Tandem-Checkpoint-Failed", "Co-op checkpoint: your V could not be saved this time");
    this.Text("Tandem-Comms-Enemy", "Enemy");
    this.Text("Tandem-Comms-Device", "Device");
    this.Text("Tandem-Comms-Loot", "Loot");
    this.Text("Tandem-Comms-Vehicle", "Vehicle");
    this.Text("Tandem-Comms-Danger", "Danger");
    this.Text("Tandem-Comms-Target", "Target");
    this.Text("Tandem-Comms-Here", "Here");
    this.Text("Tandem-Comms-PingOf", "{1}: {2}");
    this.Text("Tandem-Comms-Answered", "{1} ({2} is on it)");
    this.Text("Tandem-Comms-AnsweredByYou", "{1} (you are on it)");
    this.Text("Tandem-Comms-YourPing", "Your ping");
    this.Text("Tandem-Tip-Ping", "Mark what you look at for your partners");
    this.Text("Tandem-Tip-PingPad", "In the scanner: mark what you look at for your partners");
    this.Text("Tandem-Seat-Scan", "Scan and quickhack");
    this.Text("Tandem-Comms-TheirPing", "{1}'s ping");
    this.Text("Tandem-Comms-YourTarget", "Your team target");
    this.Text("Tandem-Comms-TheirTarget", "{1}'s target: focus it");
    this.Text("Tandem-Comms-MarkTitle", "Mark target");
    this.Text("Tandem-Comms-ClearTitle", "Clear the team mark");
    this.Text("Tandem-Comms-MarkDescription", "Show your linked partners this target to focus: marked on their HUD and outlined, until it goes down, you mark another or you choose it again. No RAM, no trace.");
    this.Text("Tandem-Comms-ClearDescription", "Take this target's mark off your partners' HUDs.");
    this.Text("Tandem-Comms-OnlyShared", "Only shared targets can be marked");
    this.Text("Tandem-Comms-LinksOff", "Links are off (tandem.ini)");
    this.Text("Tandem-Comms-Linked", "Linked with {1}: scans and pings are shared");
    this.Text("Tandem-Comms-LinkBroken", "Link with {1} broken");
    this.Text("Tandem-Comms-LinkSent", "Link request sent to {1}");
    this.Text("Tandem-Comms-LinkAsked", "{1} is calling: link to share scans and pings");
    this.Text("Tandem-Comms-LinkWith", "Link with {1}");
    this.Text("Tandem-Comms-LinkBusy", "{1} took another link request: call again later");
    this.Text("Tandem-Comms-WaypointOf", "{1}'s waypoint");
    this.Text("Tandem-Comms-PinPlaced", "The map pin {1} placed");
    this.Text("Tandem-Comms-PlaceTracked", "The place {1} tracks");
    this.Text("Tandem-Comms-WaypointSet", "{1} set a waypoint");
    this.Text("Tandem-Follow-Waypoint", "Follow {1}'s waypoint");
    this.Text("Tandem-Follow-Failed", "No route to {1}'s waypoint could be set: track it on your map");
    this.Text("Tandem-Comms-ObjectiveOf", "{1}'s objective");
    this.Text("Tandem-Comms-ObjectiveTracked", "The objective {1} tracks");
    this.Text("Tandem-Comms-Decline", "Decline");
    // The other players in the game's phone (PhoneContacts.reds).
    this.Text("Tandem-Phone-NotLinked", "Not linked");
    this.Text("Tandem-Phone-Calling", "Calling...");
    this.Text("Tandem-Phone-CallingYou", "Calling you");
    this.Text("Tandem-Phone-Linked", "Linked");
    this.Text("Tandem-Phone-Call", "Call");
    this.Text("Tandem-Phone-CallAbout", "Ask {1} to link: share scans, pings and health");
    this.Text("Tandem-Phone-Answer", "Answer");
    this.Text("Tandem-Phone-AnswerAbout", "{1} is calling: link up");
    this.Text("Tandem-Phone-Cancel", "Cancel the call");
    this.Text("Tandem-Phone-CancelAbout", "Calling {1}...");
    this.Text("Tandem-Phone-HangUp", "Hang up");
    this.Text("Tandem-Phone-HangUpAbout", "Break the link with {1}");
    this.Text("Tandem-Phone-TradeAbout", "Give, swap or sell items and eddies, wherever you both are");
    this.Text("Tandem-Phone-JoinAbout", "Fast travel to {1}");
    this.Text("Tandem-Phone-Invite", "Ask {1} to join you");
    this.Text("Tandem-Phone-InviteAbout", "{1} is offered a fast travel to you");
    this.Text("Tandem-Phone-Cancelled", "Call to {1} cancelled");
    this.Text("Tandem-Phone-Busy", "{1} is busy");
    this.Text("Tandem-Phone-NoAnswer", "{1} didn't answer");
    this.Text("Tandem-Phone-Unavailable", "{1} is unavailable");
    this.Text("Tandem-Phone-Missed", "Missed call from {1}");
    this.Text("Tandem-Phone-Invited", "Asked {1} to join you");
    this.Text("Tandem-Phone-Unreachable", "{1} can't be reached right now");
    // Through a partner's optics (Optics.reds).
    this.Text("Tandem-Phone-Optics", "See through {1}'s optics");
    this.Text("Tandem-Phone-OpticsAbout", "Look and scan through their eyes, quickhack what they see");
    this.Text("Tandem-Phone-CallsOn", "Listen to {1}'s calls");
    this.Text("Tandem-Phone-CallsOff", "Stop listening to {1}'s calls");
    this.Text("Tandem-Phone-CallsAbout", "Every call of the story comes to your phone too, and you may answer it");
    this.Text("Tandem-Phone-HostOnCall", "{1} is on a call. To join it: your phone");
    this.Text("Tandem-Phone-CallJoin", "Join {1}'s call");
    this.Text("Tandem-Phone-CallJoinAbout", "Hear and read it, from where it is now");
    this.Text("Tandem-Phone-CallLeave", "Hang up {1}'s call");
    this.Text("Tandem-Phone-CallLeaveAbout", "You alone leave it: {1} stays on, and you can come back");
    this.Text("Tandem-Phone-CallLeft", "You hung up. {1} is still on the call: join it again from your phone");
    // The quickhack panel's titles (PartnerPanel.reds): 26 letters at most, the
    // partner's name stands over them.
    this.Text("Tandem-Panel-Join", "Join them");
    this.Text("Tandem-Panel-Invite", "Ask them to join you");
    this.Text("Tandem-Panel-Optics", "See through their eyes");
    this.Text("Tandem-Optics-Looking", "Through {1}'s optics.");
    this.Text("Tandem-Optics-Leave", "Back to your own eyes");
    this.Text("Tandem-Optics-Left", "Your own eyes again.");
    this.Text("Tandem-Optics-Gone", "{1} is no longer there: your own eyes again.");
    this.Text("Tandem-Optics-NotLinked", "Link with {1} first: call them.");
    this.Text("Tandem-Optics-Elsewhere", "{1} is somewhere else: no view.");
    this.Text("Tandem-Optics-Far", "{1} is too far away for a view.");
    this.Text("Tandem-Optics-Busy", "Not now: your V is busy.");
    this.Text("Tandem-Optics-Chained", "{1} is looking through someone else's optics.");
    this.Text("Tandem-Optics-Silent", "{1}'s view stopped coming.");
    this.Text("Tandem-Optics-Watched", "{1} sees through your optics.");
    this.Text("Tandem-Optics-WatchEnded", "{1} no longer sees through your optics.");
    this.Text("Tandem-Party-Optics", "Through optics");
    // A call between players on screen (Holocall.reds).
    this.Text("Tandem-Trade-NotNow", "You can't trade right now");
    this.Text("Tandem-Story-RestrictHolstered", "{1}'s scene: weapons away.");
    this.Text("Tandem-Story-RestrictSlow", "{1}'s scene: take it slow.");
    // Another V's slow time reaches ours (Time.reds), once a session.
    this.Text("Tandem-Time-SlowedScanner", "{1}'s scanner slows you.");
    this.Text("Tandem-Time-SlowedSandevistan", "{1}'s Sandevistan slows you.");
    this.Text("Tandem-Time-SlowedOther", "{1}'s slow motion reaches you.");
    // A partner's status effect this game has no record of (StatusVisuals.reds).
    this.Text("Tandem-Status-Unknown", "{1} shows an effect this game doesn't know (a mod?): not shown.");
    // What holds a join back (Travel.reds Join), and what a join from the
    // co-op menu waits for (ArrivalWaitKey).
    this.Text("Tandem-Travel-InVehicle", "Get out of the vehicle first, then join {1}");
    this.Text("Tandem-Travel-WaitVehicle", "In {1}'s session: get out of the vehicle to go to them");
    this.Text("Tandem-Travel-WaitScene", "In {1}'s session: you go to them once this scene lets you go");
    // A join accepted while our V sits (Travel.reds Seated).
    this.Text("Tandem-Travel-GetUp", "Get up first: you join {1} once you're on your feet");
    this.Text("Tandem-Travel-WaitedOut", "You're no longer joining {1}: two minutes went by. Join them from your phone");
    // The settings page (Settings.reds).
    this.Text("Tandem-Menu-Settings", "Co-op settings");
    // Under the page, the description of the row the cursor is on.
    // Co-op campaigns (Coop.reds, CampaignNatives.reds).
    this.Text("Tandem-Menu-ContinueCampaign", "Continue co-op campaign");
    this.Text("Tandem-Menu-LastV", "Your V from last time (level {1}, {2})");
    this.Text("Tandem-Menu-RecentCode", "{1} (join code)");
    this.Text("Tandem-Status-Campaign", "Co-op campaign: level {1}, {2}");
    this.Text("Tandem-Status-ChooseJoinSaveLast", "Your V to join {1}: the one from last time, a new one, or another save");
    this.Text("Tandem-Status-CampaignOpen", "Co-op campaign: open to friends");
    this.Text("Tandem-Status-CampaignInvite", "Co-op campaign: invite only, a new join code each session");
    this.Text("Tandem-Status-CampaignClosed", "Co-op campaign: closed. Host this game opens it to friends");
    this.Text("Tandem-Popup-EnterCodeOf", "{1}'s join code: their game shows it on the pause menu, under Co-op (like K7Q-2M9)");
    this.Text("Tandem-Popup-EnterCodeLast", "Leave it empty to try {1} again.");
    this.Text("Tandem-Session-CampaignOpen", "Co-op campaign open: friends can drop in");
    this.Text("Tandem-Session-CampaignClosed", "Co-op campaign, closed: pause menu, Co-op, Host this game opens it to friends");
    this.Text("Tandem-Session-HostFailed", "Couldn't open co-op: {1}");
    this.Text("Tandem-Session-JoinRetrying", "Can't reach {1} yet ({2}): retrying");
    this.Text("Tandem-Session-JoinGaveUp", "Couldn't join {1}: {2}. You play on in your own world: pause menu, Co-op, to try again");
    this.Text("Tandem-Reason-NoAnswer", "no answer for a minute: their game may be closed, or not open to you");
    this.Text("Tandem-Reason-CodeNoSession", "no game answers this code: ask your friend for their current one");
    this.Text("Tandem-Reason-HostOffline", "they are not online now");
    this.Text("Tandem-Reason-HostNotOpen", "their game is not open to you now (invite only, or full): ask them for a code");
    this.Text("Tandem-Menu-RecentJoinable", "{1} (online: join)");
    this.Text("Tandem-Menu-RecentOnline", "{1} (online, not open to you)");
    this.Text("Tandem-Menu-RecentOffline", "{1} (offline)");
    this.Text("Tandem-Menu-RecentReachable", "{1} (online)");
    this.Text("Tandem-Popup-HostUnreachable", "{1}'s game does not answer at {2}: they are not hosting now, or a firewall blocks the port");
    this.Text("Tandem-Popup-AddressUnreachable", "No game answers at {1}: nobody hosts there now, or a firewall blocks the port");
    this.Text("Tandem-Popup-AddressChecking", "Still waiting for an answer from {1}: try again in a moment");
    this.Text("Tandem-HostWorld-JoinSaving", "Co-op: saving your own world before you join...");
    this.Text("Tandem-HostWorld-NewVSaving", "Your new V is saved before it joins: play on, it can take a moment.");
    this.Text("Tandem-HostWorld-NewVUnsaved", "Your new V could not be saved. Save it in your own world after the session.");
    this.Text("Tandem-HostWorld-In", "You are in {1}'s world. What your V earns and loots is yours and goes home with you; your own story waits there");
    this.Text("Tandem-HostWorld-Home", "Back in your own world. Your V keeps what it earned in co-op: saved");
    this.Text("Tandem-HostWorld-HomeFrom", "Back in your own world. Your V keeps what it earned in co-op: saved. To go back to {1}: pause menu, Co-op, Join a game");
    this.Text("Tandem-HostWorld-HomeLost", "The connection to {1} was lost. You are back in your own world, and your V keeps what it earned: saved. To go back: pause menu, Co-op, Join a game");
    this.Text("Tandem-HostWorld-HomeEnded", "{1} ended the session. You are back in your own world, and your V keeps what it earned: saved");
    // What the evening gave (Evening.reds).
    this.Text("Tandem-Evening-Sum", "Your time with {1}: {2}");
    this.Text("Tandem-Evening-Level", "level {1} > {2}");
    this.Text("Tandem-Evening-Cred", "street cred {1} > {2}");
    this.Text("Tandem-Evening-Money", "+{1} eddies");
    this.Text("Tandem-Evening-Items", "new items: {1}");
    this.Text("Tandem-Evening-Quests", "quests done: {1}");
    this.Text("Tandem-HostWorld-HomePart", "Back in your own world. Some of what your V brought from co-op could not be given back");
    this.Text("Tandem-HostWorld-HomeBooster", "Back in your own world. The implant {1} could not be put back as it was in co-op: any cyberware capacity earned there was not given back");
    this.Text("Tandem-HostWorld-Carried", "You are in {1}'s world. Your V has what it earned last session: it is saved when you go home");
    this.Text("Tandem-HostWorld-Held", "Your V's co-op gains wait for the save you joined from: load it to get them");
    this.Text("Tandem-HostWorld-Waiting", "Co-op gains from an earlier session are kept: they wait for the save that session was joined from. Load it to get them");
    this.Text("Tandem-Menu-SetAside", "Set aside earlier co-op gains");
    this.Text("Tandem-Menu-Lobby", "Public sessions");
    this.Text("Tandem-Menu-LobbyRefresh", "Refresh");
    this.Text("Tandem-Menu-LobbyMore", "More sessions ({1} of {2})");
    this.Text("Tandem-Menu-PublicOn", "Public session: on");
    this.Text("Tandem-Menu-PublicOff", "Public session: off");
    this.Text("Tandem-Lobby-Row", "{1}: {2}");
    this.Text("Tandem-Lobby-Details", "{1} players, {2}");
    this.Text("Tandem-Lobby-RowGrey", "{1} ({2})");
    this.Text("Tandem-Lobby-Full", "full");
    this.Text("Tandem-Lobby-OtherVersion", "another tandem version, {1}");
    this.Text("Tandem-Lobby-OtherGame", "another game patch, {1}");
    this.Text("Tandem-Lobby-NoExpansion", "no Phantom Liberty");
    this.Text("Tandem-Status-Lobby", "Sessions whose host made them public: pick one to join it. Greyed out: not joinable from here");
    this.Text("Tandem-Status-LobbyAsking", "Asking the relay for its public sessions…");
    this.Text("Tandem-Status-LobbyEmpty", "No public session right now: Refresh to look again");
    this.Text("Tandem-Status-LobbyFailed", "The relay did not give its list: Refresh to try again");
    this.Text("Tandem-Status-LobbyNoRelay", "Public sessions are listed on a relay, and none is set (tandem.ini, relay)");
    this.Text("Tandem-Status-Listed", "Your session is in Public sessions: anyone may join it");
    this.Text("Tandem-Status-ListedPending", "Your session goes into Public sessions once the relay answers");
    this.Text("Tandem-Status-ListedRefused", "The relay would not list your session: your name has signs it does not take");
    this.Text("Tandem-Popup-LobbyNotJoinable", "{1}'s session cannot be joined from here: {2}.");
    this.Text("Tandem-HostWorld-SetAsideAsk", "Set aside {1} earlier co-op record(s)? No V gets them any more; their files stay");
    this.Text("Tandem-HostWorld-SetAside", "{1} earlier co-op record(s) set aside");
    this.Text("Tandem-Strand-Back", "Back where you joined: {1}'s story had you somewhere yours hasn't reached");
    this.Text("Tandem-HostWorld-SaveNow", "Your V's co-op gains are given but not saved yet: save now to keep them");
    this.Text("Tandem-HostWorld-StorageLocked", "Co-op: your storage is closed while your V is being saved: try again in a moment");
    this.Text("Tandem-HostWorld-Storage", "What you put here is still yours: take it back when you like, and at home it is in your pack. What was here before stays");
    this.Text("Tandem-HostWorld-StorageBefore", "That was here before you joined: it waits for you at home");
    this.Text("Tandem-Saves-Offer", "Back in your own world. Your V keeps all it earned in {1}'s game: save to keep it for good");
    this.Text("Tandem-Saves-OfferAlone", "Back in your own world. Your V keeps all it earned in co-op: save to keep it for good");
    this.Text("Tandem-Saves-OfferHint", "Save your V");
    this.Text("Tandem-Saves-GuestCharacter", "Your V is saved: level, skills, perks, items and money. The host's world is not: your own world comes back as you left it, with this V");
    this.Text("Tandem-Saves-GuestFailed", "Co-op: your V could not be saved (its record beside tandem.ini could not be written)");
    this.Text("Tandem-Saves-GuestJoinSaving", "Co-op: your own world is still being saved before the session: save again in a moment");
    this.Text("Tandem-Saves-GuestNoRejoin", "Co-op: in your own world your V is saved when you leave this session (it cannot be joined again on its own)");
    this.Text("Tandem-Saves-GuestBlocked", "Co-op: your V cannot be saved right now ({1})");
    this.Text("Tandem-Saves-Why-Vehicle", "you are in a vehicle");
  }

  // The co-op menu's settings pages (apart: a function over 800 lines dies in
  // the script VM, tools/scripts-size.py).
  private func DefineSettings() -> Void {
    this.Text("Tandem-Menu-Screen", "Name and screen");
    this.Text("Tandem-Menu-CopyCode", "Copy the join code");
    this.Text("Tandem-Menu-JoinCopied", "Join with {1} (copied)");
    this.Text("Tandem-Invite-Copied", "Copied: paste it to your friends");
    this.Text("Tandem-Status-FindingGame", "Looking for the game with code {1}…");
    this.Text("Tandem-Status-GameFound", "Found their game: pick your V to join it");
    this.Text("Tandem-Status-WhatYouKeep", "Your V keeps what it earns. The world and its story are the host's");
    this.Text("Tandem-Popup-NoGameHasCode", "No game has the code {1}. Ask your friend for their current one:");
    this.Text("Tandem-Session-NoGameHasCode", "No game has the code {1}. Ask your friend for their current one, then pause menu, Co-op, to try again");
    this.Text("Tandem-Menu-More", "More options");
    this.Text("Tandem-Settings-Item", "{1}: {2}");
    this.Text("Tandem-Settings-ForEveryone", "For everyone in the games you host");
    this.Text("Tandem-Settings-ForYou", "For you alone");
    this.Text("Tandem-Settings-OnTop", "With more players, these multiply your game's difficulty");
    this.Text("Tandem-Settings-OnTopOf", "With more players, these multiply your game's difficulty ({1})");
    this.Text("Tandem-Settings-Recommended", "Recommended");
    this.Text("Tandem-Settings-RecommendedIs", "Recommended: {1}");
    this.Text("Tandem-Settings-NoLimit", "no limit");
    this.Text("Tandem-Settings-Now", "{1} with two players, {2} with three.");
    this.Text("Tandem-Settings-NowEach", "{1} for each of you, two players or more.");
    this.Text("Tandem-Settings-EnemyHealth", "Enemy health");
    this.Text("Tandem-Settings-EnemyDamage", "Enemy damage");
    this.Text("Tandem-Settings-Detection", "Detection");
    this.Text("Tandem-Settings-LevelGap", "Level gap");
    this.Text("Tandem-Settings-About-EnemyHealth", "An enemy's health with several of you near it. x1.0: as in solo.");
    this.Text("Tandem-Settings-About-EnemyDamage", "How much enemies' shots, blades and explosives hurt you. x1.0: as in solo.");
    this.Text("Tandem-Settings-About-Detection", "How fast enemies, cameras and turrets notice you. x1.0: as in solo.");
    this.Text("Tandem-Settings-About-LevelGap", "Enemies follow the group's average level, at most this many levels above the lowest player.");
    this.Text("Tandem-Settings-NextSession", "A change applies from the next session.");
    this.Text("Tandem-Settings-AfterRestart", "A change applies after the game restarts.");
    this.Text("Tandem-Settings-Type", "Type the new value (empty: none)");
    this.Text("Tandem-Settings-Invalid", "Not a value for this setting: {1}");
    this.Text("Tandem-Settings-NotSet", "not set");
    this.Text("Tandem-Settings-Name", "Name");
    this.Text("Tandem-Settings-FriendlyFire", "Friendly fire");
    this.Text("Tandem-Settings-Notices", "Notices");
    this.Text("Tandem-Settings-Notices-All", "all");
    this.Text("Tandem-Settings-Notices-Important", "important");
    this.Text("Tandem-Settings-Notices-Minimal", "minimal");
    this.Text("Tandem-Settings-Markers", "Markers");
    this.Text("Tandem-Settings-Nameplates", "Names");
    this.Text("Tandem-Settings-Nameplates-Near", "near");
    this.Text("Tandem-Settings-Nameplates-Always", "always");
    this.Text("Tandem-Settings-PartyHud", "Party list");
    this.Text("Tandem-Settings-About-Name", "The name the others see over your V and in their party list");
    this.Text("Tandem-Settings-About-FriendlyFire", "Your shots, blades and grenades hurt the other players, and theirs you.");
    this.Text("Tandem-Settings-About-Notices", "Which co-op notices show: all, no news, or only questions and problems");
    this.Text("Tandem-Settings-About-Markers", "A marker for each other player on the HUD, the minimap and the map");
    this.Text("Tandem-Settings-About-Nameplates", "The name over the other players: close by, at any distance, or none");
    this.Text("Tandem-Settings-About-PartyHud", "The list under your health bar: each linked partner's name, health and state");
    this.Text("Tandem-Settings-Campaign", "Friends may join");
    this.Text("Tandem-Settings-Campaign-Open", "any time");
    this.Text("Tandem-Settings-Campaign-Invite", "with a new code");
    this.Text("Tandem-Settings-Campaign-Closed", "when I host");
    this.Text("Tandem-Settings-About-Campaign", "For the games you have hosted once, as you load them.");
    this.Text("Tandem-Settings-About-CampaignOpen", "It opens as it loads, with the same code every time.");
    this.Text("Tandem-Settings-About-CampaignInvite", "It opens as it loads, with a new code each time, for those you send it to.");
    this.Text("Tandem-Settings-About-CampaignClosed", "You play alone until you pick Host this game.");
  }
}

public class TandemTextFrench extends ModLocalizationPackage {
  protected func DefineTexts() -> Void {
    this.DefineSettings();
    this.Text("Tandem-Menu-Coop", "Coop");
    this.Text("Tandem-Menu-NewHost", "Commencer une nouvelle partie coop");
    this.Text("Tandem-Menu-Host", "Héberger une partie");
    this.Text("Tandem-Status-HostingOpen", "Votre partie est ouverte à vos amis");
    this.Text("Tandem-Status-CodeUse", "Vos amis le saisissent dans Coop, Rejoindre une partie");
    this.Text("Tandem-Status-CodeUseKept", "Vos amis le saisissent dans Coop, Rejoindre une partie : le même à chaque fois");
    this.Text("Tandem-Status-CodeSeen", "Vu par d'autres ? Autres options, Nouveau code d'invitation le change");
    this.Text("Tandem-Menu-NewV", "Créer un nouveau V");
    this.Text("Tandem-Menu-Join", "Rejoindre une partie");
    this.Text("Tandem-Menu-Solo", "Jouer en solo");
    this.Text("Tandem-Menu-HostNow", "Héberger cette partie");
    this.Text("Tandem-Menu-Invite", "Inviter");
    this.Text("Tandem-Menu-Leave", "Quitter la session");
    this.Text("Tandem-Menu-EnterCode", "Saisir un code d'invitation");
    this.Text("Tandem-Menu-JoinAddress", "Rejoindre par adresse");
    this.Text("Tandem-Menu-Back", "Retour");
    this.Text("Tandem-Menu-Report", "Écrire un rapport de bug");
    this.Text("Tandem-Popup-CoopOff", "Coop désactivée");
    this.Text("Tandem-Session-NeedsExpansion", "Coop désactivée : tandem demande Phantom Liberty dans le jeu de chaque joueur");
    this.Text("Tandem-Popup-Report", "Rapport de bug");
    this.Text("Tandem-Report-Failed", "Le rapport n'a pas pu être écrit. Le journal de tandem dans red4ext/logs dit pourquoi.");
    this.Text("Tandem-Report-Written", "Écrit dans le dossier du jeu :\n{1}\n\nIl contient les journaux, les versions et les réglages de tandem, sans les noms dans les chemins, les adresses ni les codes (INSTALL.fr.md en donne la liste). Joignez-le à un nouveau ticket sur github.com/RPCU/tandem/issues.");
    this.Text("Tandem-Status-HostAtLoad", "Votre partie s'ouvre à vos amis dès son chargement");
    this.Text("Tandem-Status-HostFailed", "Hébergement impossible : {1}");
    this.Text("Tandem-Status-Hosting", "Hébergement sur le port {1}");
    this.Text("Tandem-Status-Code", "Code d'invitation : {1}");
    this.Text("Tandem-Status-CodeKept", "Code d'invitation : {1} (gardé : le même la prochaine fois)");
    this.Text("Tandem-Status-CheckDirect", "Test de connexion : connexion directe probable");
    this.Text("Tandem-Status-CheckRelay", "Test de connexion : relais seulement (votre réseau change de port)");
    this.Text("Tandem-Status-Direct", "Connexion directe : {1} (sans le relais)");
    this.Text("Tandem-Menu-NewCode", "Nouveau code d'invitation");
    this.Text("Tandem-Status-Relay", "Relais : {1}");
    this.Text("Tandem-Status-JoinAtLoad", "Vous rejoignez {1} dès le chargement de votre partie");
    this.Text("Tandem-Status-InSessionOf", "Dans la session de {1}");
    this.Text("Tandem-Status-InSessionAt", "Dans la session {1}");
    this.Text("Tandem-Status-HostRules", "Règles de l'hôte : {1}");
    this.Text("Tandem-Rule-FriendlyFire", "tirs alliés : {1}");
    this.Text("Tandem-Rule-EnemyHealth", "santé ennemie {1}");
    this.Text("Tandem-Rule-EnemyDamage", "dégâts ennemis {1}");
    this.Text("Tandem-Rule-Detection", "détection {1}");
    this.Text("Tandem-Rule-LevelGap", "écart de niveau {1}");
    this.Text("Tandem-Status-Retrying", "{1} ne répond pas encore : {2}. Nouvel essai…");
    this.Text("Tandem-Status-Connecting", "Vous rejoignez {1}…");
    this.Text("Tandem-Status-JoinFailed", "Impossible de rejoindre {1}");
    this.Text("Tandem-Status-None", "Aucune session : hébergez-en une pour vos amis, ou rejoignez la leur avec le code qu'ils vous envoient");
    this.Text("Tandem-Status-CompatOff", "Coop désactivée : une vérification au démarrage a échoué");
    this.Text("Tandem-Status-Host", "{1} (hôte)");
    this.Text("Tandem-Status-You", "{1} (vous)");
    this.Text("Tandem-Status-Ping", "{1} - {2} ms");
    this.Text("Tandem-Party-Metres", "{1} m");
    this.Text("Tandem-Party-Kilometres", "{1} km");
    this.Text("Tandem-Party-Down", "À terre");
    this.Text("Tandem-Party-Reviving", "Réanimation {1} s");
    this.Text("Tandem-Party-Out", "Hors combat");
    this.Text("Tandem-Party-Scene", "Dans une scène");
    this.Text("Tandem-Party-Menu", "Dans un menu");
    this.Text("Tandem-Party-Silent", "En attente du signal...");
    this.Text("Tandem-Party-Loading", "Chargement");
    this.Text("Tandem-Party-Scanning", "Scan en cours");
    this.Text("Tandem-Party-Combat", "En combat");
    this.Text("Tandem-Party-Noticed", "Attire l'attention");
    this.Text("Tandem-Party-Camera", "Dans une caméra");
    this.Text("Tandem-Party-Turret", "Aux commandes d'une tourelle");
    this.Text("Tandem-Party-RemoteCar", "Conduite à distance");
    this.Text("Tandem-Party-Remote", "Contrôle à distance");
    this.Text("Tandem-Party-Cyberspace", "Cyberespace");
    this.Text("Tandem-Party-Braindance", "Danse sensorielle");
    this.Text("Tandem-Party-Johnny", "Dans la peau de Johnny");
    this.Text("Tandem-Party-OtherBody", "Dans la peau d'un autre");
    this.Text("Tandem-Party-Elsewhere", "Ailleurs");
    this.Text("Tandem-Party-Wanted", "Recherché {1}/5");
    this.Text("Tandem-Status-Recorder", "Enregistreur : {1}");
    this.Text("Tandem-Common-On", "oui");
    this.Text("Tandem-Common-Off", "non");
    this.Text("Tandem-Status-CodeTarget", "code {1}");
    this.Text("Tandem-Status-ChooseHostSave", "Quelle partie ouvrez-vous à vos amis ?");
    this.Text("Tandem-Status-ChooseJoinSave", "Votre V pour rejoindre {1} : un nouveau, ou une sauvegarde");
    this.Text("Tandem-Status-PickHost", "Copiez le code que votre ami vous a envoyé : il apparaît ici");
    this.Text("Tandem-Invite-Code", "Code d'invitation {1} : vos amis le saisissent dans Coop, Rejoindre une partie");
    this.Text("Tandem-Invite-NoAddress", "Vos amis vous rejoignent sur le port {1} (aucune adresse réseau trouvée)");
    this.Text("Tandem-Invite-Addresses", "Vos amis sur votre réseau vous rejoignent à {1}");
    this.Text("Tandem-Popup-NeedsRelay", "Rejoindre par code demande un relais : indiquez-le dans tandem.ini, relay = HÔTE:PORT (le public : relay = relay.rpcu.io:27460)");
    this.Text("Tandem-Popup-EnterCode", "Le code d'invitation qu'affiche le jeu de votre ami (comme K7Q-2M9)");
    this.Text("Tandem-Popup-NotATarget", "Ni un code d'invitation ni une adresse : {1}");
    this.Text("Tandem-Popup-JoinAddress", "L'adresse de l'hôte sur votre réseau ou votre VPN (Tailscale, NetBird...) : hôte ou hôte:port, port {1} par défaut. Une connexion directe, sans le relais : le port de l'hôte doit vous être ouvert. Par Internet, un code d'invitation est plus simple.");
    this.Text("Tandem-Popup-JoinAddressLast", "Laissez vide pour rejoindre {1} de nouveau.");
    this.Text("Tandem-Address-Empty", "Saisissez l'adresse de l'hôte (192.168.1.20, ou 192.168.1.20:27450)");
    this.Text("Tandem-Address-Port", "Port refusé dans {1} : 1 à 65535 après les deux-points");
    this.Text("Tandem-Address-Name", "Ni un nom d'hôte ni une adresse IPv4 : {1}");
    this.Text("Tandem-Address-Ipv6", "{1} est une adresse IPv6 : tandem se connecte en IPv4 seulement. Utilisez l'adresse IPv4 de l'hôte (Tailscale et NetBird en donnent une, 100.x.y.z)");
    this.Text("Tandem-Session-Hosting", "Partie coop hébergée. {1}");
    this.Text("Tandem-Session-Code", "Code d'invitation coop : {1}");
    this.Text("Tandem-Session-CodeCopied", "Code d'invitation coop : {1}, copié : collez-le à vos amis");
    this.Text("Tandem-Session-NoCode", "Pas encore de code d'invitation : {1}");
    this.Text("Tandem-Session-CoreOff", "La coop n'a pas démarré : cette version du jeu ne peut pas la faire fonctionner sans {1}. Voir le menu coop");
    this.DefineDegraded();
    this.DefinePlay();
  }

  // (By subject: a function over 800 lines dies in the script VM,
  // tools/scripts-size.py.)
  private func DefineDegraded() -> Void {
    this.Text("Tandem-Degraded-CoreOff", "Ce jeu ne peut pas faire fonctionner la coop sans {1}. tandem ne correspond pas à cette version du jeu ({2}) : mettez à jour tandem, ou le jeu.");
    this.Text("Tandem-Degraded-CoreEnded", "Coop arrêtée : ce jeu ne peut plus la faire fonctionner correctement. Voir le menu coop");
    this.Text("Tandem-Degraded-Off", "La coop fonctionne sans : {1}");
    this.Text("Tandem-Degraded-Chosen", "Selon vos réglages, la coop fonctionne sans : {1}");
    this.Text("Tandem-Degraded-Back", "De retour à la normale : {1}");
    this.Text("Tandem-Degraded-Fallback", "Petit raté de la coop : {1}");
    this.Text("Tandem-Degraded-Many", "La coop a {1} autres limites ou ratés : menu pause, Coop en donne la liste");
    this.Text("Tandem-Degraded-Other", "Le jeu de {1} fonctionne sans : {2}");
    this.Text("Tandem-Degraded-OtherChosen", "{1} joue avec ceci désactivé, selon ses réglages : {2}");
    this.Text("Tandem-Degraded-Theirs-host-world", "le monde de l'hôte à la place du sien (son jeu montre les zones et les personnages de sa propre histoire)");
    this.Text("Tandem-Degraded-Theirs-host-entries", "les personnages et les foules de l'histoire de l'hôte dans son monde (son jeu montre ceux de sa propre histoire)");
    this.Text("Tandem-Degraded-Theirs-own-crowd-kept", "la rue d'un partenaire à la place de ses propres passants et de sa circulation (son jeu en montre certains en double)");
    this.Text("Tandem-Degraded-Theirs-boss-grab-handed", "la saisie d'un autre joueur par un boss, montrée sur son écran");
    this.Text("Tandem-Degraded-OtherBack", "Le jeu de {1} est revenu à la normale : {2}");
    this.Text("Tandem-Degraded-StatusOff", "Fonctionne sans : {1}");
    this.Text("Tandem-Degraded-StatusChosen", "Fonctionne sans (votre réglage) : {1}");
    this.Text("Tandem-Degraded-StatusFallback", "Raté, {2} fois : {1}");
    this.Text("Tandem-Degraded-Id-puppet-movement", "le déplacement des autres joueurs et des PNJ partagés");
    this.Text("Tandem-Degraded-Id-pose-stream", "l'animation du corps des autres joueurs");
    this.Text("Tandem-Degraded-Id-quest-nodes", "la lecture des quêtes (synchro de l'histoire, scènes privées)");
    this.Text("Tandem-Degraded-Id-quest-freeze", "la mise en pause de votre propre histoire pendant celle de l'hôte");
    this.Text("Tandem-Degraded-Id-clip-lengths", "le rythme exact des pas des autres joueurs");
    this.Text("Tandem-Degraded-Id-looks", "l'apparence des autres joueurs (corps de substitution à la place)");
    this.Text("Tandem-Degraded-Id-look-keys", "l'envoi de votre apparence aux autres");
    this.Text("Tandem-Degraded-Id-look-shape", "l'envoi de la forme de votre visage aux autres");
    this.Text("Tandem-Degraded-Id-look-variants", "les mêmes vêtements sur les deux écrans pour les passants et les ennemis");
    this.Text("Tandem-Degraded-Id-own-look", "l'apparence propre d'un partenaire (celle de votre V peut se mêler à la sienne s'il est du même sexe)");
    this.Text("Tandem-Degraded-Id-arm-tint", "les bras stylés d'un partenaire dans ses propres couleurs");
    this.Text("Tandem-Degraded-Id-third-person-mark", "les vêtements à la troisième personne des autres joueurs");
    this.Text("Tandem-Degraded-Id-quest-prefabs", "les intérieurs de quête de l'hôte");
    this.Text("Tandem-Degraded-Id-workspots", "les PNJ affichés à leur poste d'activité");
    this.Text("Tandem-Degraded-Id-physics-watch", "la surveillance des longues pauses de la physique");
    this.Text("Tandem-Degraded-Id-transform-guard", "la protection contre un plantage du moteur");
    this.Text("Tandem-Degraded-Id-dismemberment-guard", "la protection contre un plantage du moteur quand un PNJ est retiré");
    this.Text("Tandem-Degraded-Id-slide-guard", "la protection contre un plantage du moteur quand un PNJ est assis dans une voiture");
    this.Text("Tandem-Degraded-Id-vehicle-teleport-guard", "la protection contre un plantage du moteur quand une voiture est déplacée au moment où elle apparaît ou disparaît");
    this.Text("Tandem-Degraded-Id-vehicle-camera-guard", "la protection contre un plantage du moteur quand la voiture où vous êtes disparaît");
    this.Text("Tandem-Degraded-Id-root-owner-guard", "la protection contre un plantage du moteur quand une pièce se détache d'une voiture");
    this.Text("Tandem-Degraded-Id-seat-lost", "sortir d'une voiture qui a disparu");
    this.Text("Tandem-Degraded-Id-parts-guard", "la protection contre un plantage du moteur sur un corps qui porte trop de pièces");
    this.Text("Tandem-Degraded-Id-kinematic-force-guard", "la protection contre un plantage de la physique sur une voiture ou un objet tenu");
    this.Text("Tandem-Degraded-Id-hunter-count", "ce que dit le moteur de qui traque votre V après sa mise à terre");
    this.Text("Tandem-Degraded-Id-partner-hits", "les tirs et les coups de votre V sur un autre joueur");
    this.Text("Tandem-Degraded-Id-targeting-guard", "la protection contre un plantage du moteur au chargement d'une partie");
    this.Text("Tandem-Degraded-Id-scripts-natives", "les scripts de tandem de la même version que sa DLL (réinstaller les deux)");
    this.Text("Tandem-Degraded-Id-partner-riders", "les conducteurs et passagers des voitures proches d'un autre joueur quand votre V en est loin");
    this.Text("Tandem-Degraded-Id-npc-rarity", "la rareté d'un PNJ telle que l'a le jeu qui le fait tourner (barres de boss, règles des boss, les dégâts qu'elle module)");
    this.Text("Tandem-Degraded-Id-rain-wetness", "les rues mouillées et les flaques de l'hôte après la pluie");
    this.Text("Tandem-Degraded-Id-weather-change", "le ciel de l'hôte pendant que son temps change");
    this.Text("Tandem-Degraded-Id-vehicle-lamps", "les feux stop et les clignotants de la circulation des autres joueurs");
    this.Text("Tandem-Degraded-Id-ride-frame", "la voiture d'un passager au rythme de la caméra");
    this.Text("Tandem-Degraded-Id-engine-time", "les voitures des autres joueurs qui roulent sans à-coups");
    this.Text("Tandem-Degraded-Id-lipsync", "la bouche d'un joueur qui bouge avec ses répliques");
    this.Text("Tandem-Degraded-Id-dissolve", "l'apparition en fondu des voitures");
    this.Text("Tandem-Degraded-Id-vehicle-turret-aim", "les armes d'un véhicule qui suivent la visée d'un autre joueur entre deux tirs");
    this.Text("Tandem-Degraded-Id-radio-song-position", "un passager qui entend la chanson du conducteur au même moment");
    this.Text("Tandem-Degraded-Id-prop-filters", "les objets tenus qui traversent les autres (ils peuvent bousculer leurs voisins)");
    this.Text("Tandem-Degraded-Id-journal-set-alone", "l'histoire d'un invité remise à l'identique à son départ (une étape inachevée sous une quête finie reste verrouillée jusqu'au chargement d'une sauvegarde)");
    this.Text("Tandem-Degraded-Id-shot-rounds", "arrêter les tirs propres de la copie d'un ennemi sur vous (ses tirs et ceux de l'ennemi peuvent vous blesser)");
    this.Text("Tandem-Degraded-Id-dispose-gate", "la protection contre un plantage du moteur quand une voiture est retirée");
    this.Text("Tandem-Degraded-Id-anim-trace", "la trace des animations");
    this.Text("Tandem-Degraded-Id-vehicle-move", "le déplacement fluide des véhicules des autres joueurs (ils sont téléportés)");
    this.Text("Tandem-Degraded-Id-bike-seat", "monter à l'arrière de la moto d'un partenaire");
    this.Text("Tandem-Degraded-Id-bike-seat-kept", "une moto a gardé sa place arrière de coop après la session");
    this.Text("Tandem-Degraded-Id-body-slots", "les prises tenues par le jeu sur le corps des autres joueurs (un PNJ saisi est placé devant eux)");
    this.Text("Tandem-Degraded-Id-crowd-spawners", "notre propre circulation empêchée d'apparaître là où le jeu d'un autre joueur gère la rue");
    this.Text("Tandem-Degraded-Id-crowd-agents", "notre propre foule retirée là où le jeu d'un autre joueur gère la rue (elle y reste)");
    this.Text("Tandem-Degraded-Id-node-props", "les objets épars de la rue (cartons, sacs, canettes) déplacés de même sur chaque écran");
    this.Text("Tandem-Degraded-Id-ragdoll-state", "les corps lus et couchés comme ceux de leurs propriétaires (chaque copie reste comme sa chute l'a laissée)");
    this.Text("Tandem-Degraded-Id-activity-marks", "les activités du NCPD de l'hôte sur votre carte (les vôtres sont affichées)");
    this.Text("Tandem-Degraded-Id-scene-test", "les commandes de test des scènes (tests des développeurs seulement)");
    this.Text("Tandem-Degraded-Id-drawn-prompts", "les invites natives du jeu sur les joueurs et les marchands (tandem les dessine)");
    this.Text("Tandem-Degraded-Id-attitude-relations", "les relations de faction déclarées (copiées PNJ par PNJ à la place)");
    this.Text("Tandem-Degraded-Id-scene-privacy", "les scènes privées (toute scène compte comme importante)");
    this.Text("Tandem-Degraded-Id-conversation-options", "la discussion d'un personnage avec un invité quand l'un de ses choix est celui d'une quête (refusée entière)");
    this.Text("Tandem-Degraded-Id-story-choices", "les choix d'une scène de quête déjà en cours chez un invité (il les garde)");
    this.Text("Tandem-Degraded-Id-interaction-casts", "la lecture de qui participe à une interaction");
    this.Text("Tandem-Degraded-Id-scene-voice", "la voix de V dans les scènes rejouées");
    this.Text("Tandem-Degraded-Id-nameplate-projection", "les plaques de nom placées par le moteur du jeu (tandem les place lui-même)");
    this.Text("Tandem-Degraded-Id-prop-velocity", "une poussée sur un objet que le jeu d'un autre joueur gère, donnée avec un poids que tandem a deviné");
    this.Text("Tandem-Degraded-Id-hit-shown-by-twitch", "un coup reçu par un joueur affiché comme un simple sursaut, pas la réaction du jeu");
    this.Text("Tandem-Degraded-Id-summoned-car-unseen", "la voiture appelée par un partenaire n'apparaît qu'une fois qu'il y monte");
    this.Text("Tandem-Degraded-Id-held-device-unshared", "un appareil aux mains d'un joueur, ni caméra, ni tourelle, ni nid de sniper, que les autres jeux ne peuvent pas tourner avec lui");
    this.Text("Tandem-Degraded-Id-prompt-drawn", "une invite dessinée par tandem au lieu de celle du jeu");
    this.Text("Tandem-Degraded-Id-vehicle-teleported", "un véhicule téléporté au lieu d'être déplacé en douceur");
    this.Text("Tandem-Degraded-Id-ram-too-fast", "une voiture percutée par la vôtre maintenue en place, sans être repoussée");
    this.Text("Tandem-Degraded-Id-street-body-respawned", "un véhicule de rue disparu a été recréé");
    this.Text("Tandem-Degraded-Id-taken-car-copied", "une voiture de rue où un partenaire est monté, montrée deux fois : une copie de sa voiture se tient à sa place");
    this.Text("Tandem-Degraded-Id-choice-widget", "les choix de dialogue de l'hôte ou les marques des joueurs sur eux ne se sont pas affichés");
    this.Text("Tandem-Degraded-Id-optics-own-eyes", "à travers les optiques d'un partenaire, scans et piratages rapides visent depuis les yeux de votre V, pas depuis la vue");
    this.Text("Tandem-Degraded-Id-proxy-respawned", "un PNJ partagé disparu a été recréé");
    this.Text("Tandem-Degraded-Id-npc-state-polled", "un changement d'état d'un PNJ a été détecté en retard");
    this.Text("Tandem-Degraded-Id-loot-not-shared", "des objets lâchés n'ont pas été partagés");
    this.Text("Tandem-Degraded-Id-vending-can", "la canette d'un distributeur d'un partenaire était dans un sac, pas lâchée par la machine");
    this.Text("Tandem-Degraded-Id-record-substituted", "un élément des mods d'un autre joueur est affiché autrement ici");
    this.Text("Tandem-Degraded-Id-trade-unheld", "un échange a pris des objets qui n'étaient pas retenus pour lui");
    this.Text("Tandem-Degraded-Id-look-not-received", "un joueur n'a envoyé aucune apparence : corps de substitution");
    this.Text("Tandem-Degraded-Id-look-twice", "l'apparence d'un partenaire seule (des parties de celle de votre V sont dessous)");
    this.Text("Tandem-Degraded-Id-arms-look", "le matériel cybernétique des bras d'un V tel que les autres le voient (ses bras ordinaires ou rangés sont montrés)");
    this.Text("Tandem-Degraded-Id-stand-in-look", "l'apparence d'un joueur n'a pas pu être appliquée : corps de substitution");
    this.Text("Tandem-Degraded-Id-face-shape", "le visage d'un joueur n'a pas pu être montré : un visage par défaut");
    this.Text("Tandem-Degraded-Id-clothes-late", "les vêtements d'un joueur ont tardé : vu un moment sans certains d'entre eux");
    this.Text("Tandem-Degraded-Id-johnny-look", "un joueur qui joue Johnny montre son V");
    this.Text("Tandem-Degraded-Id-partner-call", "l'appel d'un partenaire au téléphone comme celui d'un PNJ (sa demande n'est qu'un avis)");
    this.Text("Tandem-Degraded-Id-wanted-stars", "les étoiles d'un partenaire recherché dans le style du jeu (affichées en chiffre)");
    this.Text("Tandem-Degraded-Id-placed-entry-shared", "un PNJ apparié à sa propre copie dans chaque jeu (il peut apparaître deux fois)");
    this.Text("Tandem-Degraded-Id-corpse-pose", "un corps couché comme celui de son propriétaire (il reste comme sa chute l'a laissé)");
    this.Text("Tandem-Degraded-Id-held-back-acts", "la mise au repos de notre propre copie d'un personnage géré par la partie d'un autre joueur (elle reste hors de vue)");
    this.Text("Tandem-Degraded-Id-held-back-stays-away", "un personnage qui était hors de vue et qui est de retour (il peut ne pas réagir, ou ne pas être touché)");
    this.Text("Tandem-Degraded-Id-limb-cut-unshared", "le membre perdu d'un ennemi sur l'écran des autres joueurs (il l'y garde)");
    this.Text("Tandem-Degraded-Id-boss-state", "un boss dans la même phase et avec les mêmes plaques brisées que chez son hôte (il montre les siennes)");
    this.Text("Tandem-Degraded-Id-weak-spot-scaling", "les points faibles d'un ennemi aussi résistants que le reste de son corps pour les joueurs proches (ils cèdent plus vite)");
    this.Text("Tandem-Degraded-Id-boss-grab-handed", "la saisie d'un autre joueur par un boss, sur votre écran (jouée sur le sien seulement)");
    this.Text("Tandem-Degraded-Id-boss-grab-missed", "une saisie de boss décidée par son hôte, jouée sur votre V (elle vous a manqué ici)");
    this.Text("Tandem-Degraded-Id-body-incomplete", "il manque un élément au corps d'un joueur");
    this.Text("Tandem-Degraded-Id-workspot-not-entered", "un PNJ n'a pas pu prendre son poste d'activité");
    this.Text("Tandem-Degraded-Id-downed-pose", "la position d'un partenaire à terre");
    this.Text("Tandem-Degraded-Id-workspot-unread", "ce sur quoi un PNJ est assis ou appuyé, lu pour les autres");
    this.Text("Tandem-Degraded-Id-pose-data", "quelles poses d'un joueur ont une animation à la troisième personne");
    this.Text("Tandem-Degraded-Id-pose-data-unread", "la pose d'un joueur lue dans les données du jeu");
    this.Text("Tandem-Degraded-Id-pose-not-playable", "l'animation à la troisième personne d'une pose de scène d'un joueur");
    this.Text("Tandem-Degraded-Id-seat-move", "un autre joueur qui monte sur un siège de véhicule");
    this.Text("Tandem-Degraded-Id-rider-upright", "une personne dans une voiture ou sur une moto de la rue : pas montrée, ou montrée debout");
    this.Text("Tandem-Degraded-Id-seat-stuck", "le corps d'un autre joueur bloqué, dans un siège, en dehors ou après un coup");
    this.Text("Tandem-Degraded-Id-game-key", "le fichier de clé de ce jeu (illisible, ou impossible à garder : après un plantage, ce jeu revient comme un nouveau joueur)");
    this.Text("Tandem-Degraded-Id-v-lipsync", "la bouche d'un joueur qui bouge avec ses répliques");
    this.Text("Tandem-Degraded-Id-scene-camera-missing", "la caméra d'une scène manquait : votre propre vue reste");
    this.Text("Tandem-Degraded-Id-scene-prop-not-held", "un accessoire d'une scène n'a pas pu aller dans la main de qui le tient : il n'y est pas montré");
    this.Text("Tandem-Degraded-Id-carried-by-placement", "votre V est transporté dans un véhicule par placements répétés");
    this.Text("Tandem-Degraded-Id-revive-ended-by-hand", "les effets de mort d'une réanimation ont été retirés manuellement");
    this.Text("Tandem-Degraded-Id-race-watched", "impossible de monter dans la voiture de course : vous regardez");
    this.Text("Tandem-Degraded-Id-v-slowed-as-entity", "votre V est ralenti autrement que prévu");
    this.Text("Tandem-Degraded-Id-radio-not-matched", "un autoradio n'a pas pris la station du conducteur");
    this.Text("Tandem-Degraded-Id-radio-song-unmatched", "la chanson d'une voiture jouée à un autre moment que chez le conducteur");
    this.Text("Tandem-Degraded-Id-device-not-matched", "un appareil n'a pas pris l'état de l'hôte");
    this.Text("Tandem-Degraded-Id-device-not-recorded", "trop d'appareils modifiés : un nouveau peut différer d'un joueur à l'autre");
    this.Text("Tandem-Degraded-Id-device-hack-not-played", "le piratage d'un appareil par un partenaire n'a pas été joué ici");
    this.Text("Tandem-Degraded-Id-device-hack-unattributed", "le piratage d'un appareil par un partenaire a été joué sans son nom");
    this.Text("Tandem-Degraded-Id-npc-hack-lost", "le piratage d'un netrunner ennemi contre vous a été perdu : sa copie ici est arrivée trop tard");
    this.Text("Tandem-Degraded-Id-landing-lost", "un saut qui vous a fait tomber à travers un sol pas encore chargé : le jeu vous a remis là où vous étiez");
    this.Text("Tandem-Degraded-Id-landing-returned", "un saut dont le sol ne s'est jamais chargé : vous avez été remis là où vous étiez avant, ou près de votre partenaire");
    this.Text("Tandem-Degraded-Id-world-stopped", "un monde qui tourne : le jeu a arrêté le temps de votre monde (pas un menu), la coop l'attend");
    this.Text("Tandem-Degraded-Id-world-still", "un monde qui tourne : le temps de votre monde est figé et le jeu ne dit pas pourquoi, la coop l'attend");
    this.Text("Tandem-Degraded-Id-host-clock", "l'heure exacte de l'hôte (sa ligne ne répond pas encore : les mouvements peuvent s'afficher en retard)");
    this.Text("Tandem-Degraded-Id-menu-stop-left", "un écran de magasin parti sans se fermer arrêtait encore votre monde : relancé à la main");
    this.Text("Tandem-Degraded-Id-screen-not-closed", "vous avez été déplacé alors qu'un écran qui refusait de se fermer était ouvert");
    this.Text("Tandem-Degraded-Id-police-not-spawned", "une unité de police n'a pas pu apparaître");
    this.Text("Tandem-Degraded-Id-quest-signals-dropped", "une partie de votre histoire en pause a été perdue : chargez votre dernière sauvegarde en quittant");
    this.Text("Tandem-Degraded-Id-no-room", "plus de place pour un autre corps ou une autre animation");
    this.Text("Tandem-Degraded-Id-events-dropped", "des événements de la session ont été perdus pendant un blocage du jeu");
    this.Text("Tandem-Degraded-Id-puppet-not-driven", "le corps d'un joueur n'a pas pu être déplacé");
    this.Text("Tandem-Degraded-Id-host-world", "le monde de l'hôte sur le vôtre (vous voyez les zones et les personnages de votre propre histoire)");
    this.Text("Tandem-Degraded-Id-host-entry", "un personnage ou une foule de l'histoire de l'hôte n'est pas placé dans votre monde");
    this.Text("Tandem-Degraded-Id-community-switch", "les allées et venues des gens de l'histoire dans votre monde");
    this.Text("Tandem-Degraded-Id-world-nodes", "les barrages et décors de l'histoire de l'hôte dans votre monde");
    this.Text("Tandem-Degraded-Id-host-prefabs-cut", "des intérieurs ou des décors des quêtes de l'hôte (trop nombreux pour être partagés)");
    this.Text("Tandem-Degraded-Id-host-world-node", "un barrage ou un décor de l'histoire de l'hôte n'est pas placé dans votre monde");
    this.Text("Tandem-Degraded-Id-stranded", "un retour depuis là où votre propre histoire n'est pas encore");
    this.Text("Tandem-Degraded-Id-host-entries", "les personnages et les foules de l'histoire de l'hôte dans votre monde (vous voyez ceux de votre propre histoire)");
    this.Text("Tandem-Degraded-Id-v-record-held", "les gains de coop de votre V attendent la sauvegarde d'où vous avez rejoint");
    this.Text("Tandem-Degraded-Id-v-record-failed", "une partie des gains de coop de votre V n'a pas été rendue, ou pas sauvegardée");
    this.Text("Tandem-Degraded-Id-v-record-unwritten", "les gains de coop de votre V n'ont pas pu être écrits sur le disque : un plantage maintenant perdrait ceux d'après la dernière écriture");
    this.Text("Tandem-Degraded-Id-activity-not-marked", "une activité du NCPD sur votre carte montre votre propre état, pas celui de l'hôte");
    this.Text("Tandem-Degraded-Id-activity-untracked", "une activité du NCPD que vous suiviez n'est plus suivie : suivez-la depuis la carte");
    this.Text("Tandem-Degraded-Id-own-content-partly-done", "un contrat ou une activité terminé seul en coop est fait chez vous, mais son repère ou le monde peut encore le montrer ouvert, ou sa scène se rejouer");
    this.Text("Tandem-Degraded-Id-helper-pay", "une quête que vous aviez déjà faite n'a rien payé pour votre aide");
    this.Text("Tandem-Degraded-Id-prop-not-held", "un objet qu'un autre joueur a déplacé n'a pas pu l'être ici");
    this.Text("Tandem-Degraded-Id-prop-put-back", "un objet que vous avez renversé a été remis en place : le jeu de l'autre joueur ne l'a pas déplacé");
    this.Text("Tandem-Degraded-Id-prop-held-colliding", "un objet qu'un autre joueur déplace peut heurter ce qu'il croise ici");
    this.Text("Tandem-Degraded-Id-prop-awake", "un objet qui oscillait ici peut reposer un peu ailleurs chez les autres joueurs");
    this.Text("Tandem-Degraded-Id-prop-not-recorded", "trop d'objets déplacés : l'un d'eux semblera intact à un joueur qui arrive plus tard");
    this.Text("Tandem-Degraded-Id-break-not-relayed", "trop d'objets cassés d'un coup : certains restent intacts chez les autres joueurs");
    this.Text("Tandem-Degraded-Id-stray-lock", "ce qui empêchait votre V d'agir, et n'aurait plus dû (levé)");
    this.Text("Tandem-Degraded-Id-listen-hub", "les options d'une conversation que vous écoutez : vous en lisez les répliques et le choix fait");
    this.Text("Tandem-Degraded-Id-listen-face", "le visage d'un personnage d'une conversation que vous écoutez (son corps suit)");
    this.Text("Tandem-Degraded-Id-own-crowd-kept", "vos propres passants et votre circulation là où la partie d'un partenaire remplit la rue (certains apparaissent en double)");
    this.Text("Tandem-Degraded-Id-body-not-removed", "une voiture de votre propre partie là où la partie d'un partenaire remplit la rue (vous seul la voyez)");
    this.Text("Tandem-Degraded-Id-body-not-hidden", "un passant de votre propre partie qu'une autre partie remplace ici (il peut réapparaître)");
    this.Text("Tandem-Degraded-Id-car-left-behind", "une voiture de la coop qui n'a pas pu être retirée sans risque (elle reste où elle était jusqu'au chargement d'une sauvegarde)");
    this.Text("Tandem-Degraded-Id-body-deleted-late", "un personnage de la coop trop long à partir (déjà effacé de l'écran)");
    this.Text("Tandem-Degraded-Id-saves-unread", "la lecture de chaque sauvegarde pour le menu coop (votre campagne coop ou votre V de la dernière fois peuvent manquer)");
    this.Text("Tandem-Degraded-Id-stealth-scaling", "la vigilance renforcée de l'hôte sur votre V (vos propres PNJ la repèrent à la vitesse du jeu en solo)");
    this.Text("Tandem-Degraded-Id-story-exception-stale", "une entrée d'exceptions.txt ne désigne rien que ce jeu possède (elle n'est pas appliquée)");
    this.Text("Tandem-Degraded-Id-quest-routers", "le monde ouvert de Dogtown pour un invité (ses vendeurs, activités et contrats attendent avec l'histoire)");
    this.Text("Tandem-Degraded-Id-quest-phase-tree", "un contrat terminé seul en coop n'est retenu chez vous qu'à sa reprise, pas tout de suite");
    this.Text("Tandem-Degraded-Id-story-no-return", "le point de non-retour de l'hôte annoncé à ses invités (ils apprennent la fin à son générique)");
    this.Text("Tandem-Degraded-Id-game-version", "le patch du jeu sur lequel tandem a été vérifié (le vôtre est plus récent : ce qui y a changé est désactivé)");
    this.Text("Tandem-Degraded-Id-scene-sections", "la section de la scène de l'hôte annoncée à un invité qui la regarde");
    this.Text("Tandem-Degraded-Id-scene-fades", "les fondus de la scène de l'hôte, vus par un invité qui la regarde");
    this.Text("Tandem-Degraded-Id-scene-grip", "un objet de scène tenu par un PNJ partagé comme l'acteur de l'hôte le tient (l'objet s'affiche dans sa prise par défaut)");
    this.Text("Tandem-Degraded-Id-gunner-guns-idle", "les armes de notre véhicule tournées vers la visée d'un tireur distant");
    this.Text("Tandem-Degraded-Id-conversation-not-judged", "une conversation d'un personnage secondaire là où vous êtes arrivé après un voyage rapide (elle n'a pas commencé)");
    this.Text("Tandem-Degraded-Id-tick-twice", "le travail de la coop à chaque image, qui a tourné deux fois (il a pu aller trop vite ou par à-coups)");
    this.Text("Tandem-Degraded-Id-vendor-pins", "un vendeur dont l'icône de boutique précède son salut (les brocantes de Japantown) ne vous parle pas");
  }

  // The session and its reasons, then play: names, story, objects, loot,
  // revive, rides, travel, the phone, campaigns.
  private func DefinePlay() -> Void {
    this.Text("Tandem-Session-JoinedOf", "Vous avez rejoint la session de {1}");
    this.Text("Tandem-Session-JoinedApart", "Session de {1} rejointe. Pour aller à ses côtés : votre téléphone, {1}, Rejoindre");
    this.Text("Tandem-Session-OpeningFirst", "L'introduction de votre V se joue d'abord : vous rejoignez {1} dès que vous pouvez bouger librement");
    this.Text("Tandem-Session-IntroFirst", "Votre V joue d'abord toute son intro : la partie de votre ami est rejointe à la fin.");
    this.Text("Tandem-Session-OpeningGoesOn", "L'introduction de votre V continue : une fois libre, Rejoindre {1} vous y amène");
    this.Text("Tandem-Session-Joined", "Vous avez rejoint la session coop");
    this.Text("Tandem-Session-YouLeft", "Vous avez quitté la session coop");
    this.Text("Tandem-Session-HomeFirst", "Votre sauvegarde se charge d'abord, puis la session choisie commence");
    this.Text("Tandem-Session-PlayerJoined", "{1} a rejoint la session");
    this.Text("Tandem-Session-PlayerLeft", "{1} a quitté la session");
    this.Text("Tandem-Session-PlayerAway", "{1} a perdu la connexion : sa place est gardée 3 minutes");
    this.Text("Tandem-Session-PlayerBack", "{1} est de retour");
    this.Text("Tandem-Session-Ended", "Session coop terminée : {1}");
    this.Text("Tandem-Session-Waiting", "Connexion avec {1} perdue : nouvel essai ({2} s)");
    this.Text("Tandem-Session-WaitingDown", "Connexion avec {1} perdue, et vous êtes à terre : sans son retour, votre sauvegarde se charge dans {2} s, avec vos gains");
    this.Text("Tandem-Session-BackWith", "De retour avec {1}");
    this.Text("Tandem-Session-Resync", "Resynchronisation avec l'hôte...");
    this.Text("Tandem-Reason-Refused", "refusé : {1}");
    this.Text("Tandem-Reason-Full", "la session est complète");
    this.Text("Tandem-Reason-FullMax", "la session est complète (4 joueurs au plus)");
    this.Text("Tandem-Reason-FullHost", "la session est complète (son hôte prend moins de joueurs)");
    this.Text("Tandem-Reason-Version", "votre tandem et celui de l'hôte sont deux versions différentes : les deux joueurs doivent installer la même");
    this.Text("Tandem-Reason-NoExpansion", "votre jeu n'a pas Phantom Liberty : tandem a besoin de l'extension sur le jeu de chaque joueur");
    this.Text("Tandem-Reason-HostNoExpansion", "le jeu de l'hôte n'a pas Phantom Liberty : tandem a besoin de l'extension sur le jeu de chaque joueur");
    this.Text("Tandem-Said-StrangerVersion", "Un joueur n'a pas pu rejoindre : son tandem et le vôtre sont deux versions différentes. Les deux joueurs doivent installer la même.");
    this.Text("Tandem-Said-RefusedVersion", "{1} n'a pas pu rejoindre : son tandem ({2}) et le vôtre sont deux versions différentes. Les deux joueurs doivent installer la même.");
    this.Text("Tandem-Said-RefusedVersionNoBuild", "{1} n'a pas pu rejoindre : son tandem et le vôtre sont deux versions différentes. Les deux joueurs doivent installer la même.");
    this.Text("Tandem-Said-RefusedTheirExpansion", "{1} n'a pas pu rejoindre : son jeu n'a pas Phantom Liberty (tandem a besoin de l'extension sur le jeu de chaque joueur)");
    this.Text("Tandem-Said-RefusedOurExpansion", "{1} n'a pas pu rejoindre : votre jeu n'a pas Phantom Liberty (tandem a besoin de l'extension sur le jeu de chaque joueur)");
    this.Text("Tandem-Said-DiffersBuild", "{1} utilise tandem {2}, pas votre version : installez la même version sur les deux jeux");
    this.Text("Tandem-Said-DiffersGame", "le jeu de {1} est en version {2}, pas le vôtre");
    this.Text("Tandem-Said-DiffersScriptsTweaks", "les scripts et les tweaks tandem de {1} diffèrent des vôtres : réinstallez la version complète sur les deux jeux");
    this.Text("Tandem-Said-DiffersScripts", "les scripts tandem de {1} diffèrent des vôtres : réinstallez la version complète sur les deux jeux");
    this.Text("Tandem-Said-DiffersTweaks", "les tweaks tandem de {1} diffèrent des vôtres : réinstallez la version complète sur les deux jeux");
    this.Text("Tandem-Said-GameVersion", "Ce tandem est fait pour le patch {1} de Cyberpunk 2077 ; votre jeu est en version {2}. La coop est désactivée. Mettez votre jeu à jour, ou installez la version de tandem faite pour lui.");
    this.Text("Tandem-Said-ModMissing", "{1} n'est pas installé : tandem en a besoin, en version {2} ou plus récente. La coop est désactivée. Fermez le jeu et extrayez de nouveau tout le zip de tandem dans le dossier du jeu : {1} est dedans.");
    this.Text("Tandem-Said-ModOld", "{1} est trop ancien : tandem a besoin de la version {2} ou plus récente. La coop est désactivée. Fermez le jeu et extrayez de nouveau tout le zip de tandem dans le dossier du jeu : le bon {1} est dedans.");
    this.Text("Tandem-Said-ScriptsMissing", "Des fichiers de tandem sont absents (red4ext/plugins/tandem/scripts). La coop est désactivée. Fermez le jeu et extrayez de nouveau tout le zip de tandem dans le dossier du jeu.");
    this.Text("Tandem-Said-TweaksMissing", "Des fichiers de tandem sont absents (r6/tweaks/tandem). La coop est désactivée. Fermez le jeu et extrayez de nouveau tout le zip de tandem dans le dossier du jeu.");
    this.Text("Tandem-Said-ExpansionDisabled", "Phantom Liberty est possédé mais pas installé ou pas activé dans ce jeu. tandem en a besoin sur le jeu de chaque joueur (les objets, véhicules et avantages de la Relic qu'un V apporte n'existent qu'avec). Installez-le et activez-le. La coop est désactivée.");
    this.Text("Tandem-Said-ExpansionMissing", "Ce jeu n'a pas l'extension Phantom Liberty. tandem en a besoin sur le jeu de chaque joueur (les objets, véhicules et avantages de la Relic qu'un V apporte n'existent qu'avec). La coop est désactivée.");
    this.Text("Tandem-Reason-ListenPort", "le port UDP {1} est déjà pris : fermez l'autre programme ou l'autre jeu qui l'utilise, puis hébergez de nouveau");
    this.Text("Tandem-Reason-UnknownHost", "aucun ordinateur nommé {1} : vérifiez l'adresse");
    this.Text("Tandem-Reason-UnknownRelay", "le serveur qui trouve les parties ({1}) est introuvable : vérifiez votre connexion");
    this.Text("Tandem-Reason-Socket", "impossible d'ouvrir une connexion réseau");
    this.Text("Tandem-Reason-NeedsRelay", "un code a besoin d'un relais (relay = hôte:port dans tandem.ini)");
    this.Text("Tandem-Reason-RelayError", "le relais nous a refusés (erreur {1})");
    this.Text("Tandem-Reason-Ended", "la session est terminée");

    this.Text("Tandem-Reason-HostGone", "la connexion avec l'hôte est perdue");
    this.Text("Tandem-Reason-HostLeft", "l'hôte est parti");
    this.Text("Tandem-Reason-HostClosed", "le jeu de l'hôte s'est fermé");
    this.Text("Tandem-Reason-Unreachable", "leur jeu n'a pas répondu");
    this.Text("Tandem-Reason-Connecting", "connexion");
    this.Text("Tandem-Reason-RelaySilent", "le serveur qui trouve les parties ne répond pas : vérifiez votre connexion");
    this.Text("Tandem-Reason-RelayToken", "le relais a refusé notre jeton d'hôte");
    this.Text("Tandem-Reason-RelayNoSession", "l'hôte est parti");
    this.Text("Tandem-Reason-RelayBusy", "le serveur qui trouve les parties est plein : réessayez dans une minute");
    this.Text("Tandem-Reason-RelayTaken", "un autre hôte tient cette session sur le relais");
    this.Text("Tandem-Reason-RelayNoCode", "aucune partie n'a ce code : demandez à votre ami son code actuel");
    this.Text("Tandem-Reason-RelayThrottled", "trop de tentatives : réessayez dans une minute");
    this.Text("Tandem-Reason-RelaySocket", "impossible d'ouvrir une connexion vers le relais");
    this.Text("Tandem-Reason-RelayReconnecting", "le relais ne répond plus : reconnexion");
    this.Text("Tandem-Reason-RelayLost", "le serveur qui trouve les parties ne répond plus");
    this.Text("Tandem-Reason-RelayMoved", "votre adresse Internet a changé : reconnexion");
    this.Text("Tandem-Reason-RelayLoop", "les serveurs du relais se contredisent (renvoyé deux fois)");
    this.Text("Tandem-Reason-RelayIpv6", "le relais nous envoie vers une adresse injoignable (IPv6)");
    this.Text("Tandem-Reason-RelayDraining", "le relais redémarre : réessayez dans un instant");
    this.Text("Tandem-Reason-RelaySourceBusy", "trop de sessions sont hébergées depuis votre connexion Internet : fermez-en une, ou réessayez dans une minute");
    this.Text("Tandem-Player-Unnamed", "Joueur {1}");
    this.Text("Tandem-Name-Title", "Votre nom en coop");
    this.Text("Tandem-Name-Ask", "Le nom que les autres joueurs voient au-dessus de votre V et dans leur liste d'équipe : 1 à 16 caractères (annuler : V pour l'instant)");
    this.Text("Tandem-Name-Invalid", "Nom refusé : {1}. 1 à 16 caractères, sans ; ni #");
    this.Text("Tandem-Session-Renamed", "{1} est déjà pris dans cette session : les autres vous voient comme {2}");
    this.Text("Tandem-List-Or", " ou ");
    this.Text("Tandem-List-And", " et ");
    this.Text("Tandem-Elsewhere-Back", "{1} est de retour");
    this.Text("Tandem-Elsewhere-Cyberspace", "{1} est dans le cyberespace");
    this.Text("Tandem-Elsewhere-Braindance", "{1} est dans une danse sensorielle");
    this.Text("Tandem-Elsewhere-JohnnyMemory", "{1} revit un souvenir de Johnny");
    this.Text("Tandem-Elsewhere-Johnny", "{1} est Johnny Silverhand pour l'instant");
    this.Text("Tandem-Elsewhere-Somewhere", "{1} est ailleurs pour l'instant");
    this.Text("Tandem-Elsewhere-Someone", "{1} est quelqu'un d'autre pour l'instant");
    this.Text("Tandem-Pause-By", "{1} a mis le jeu en pause");
    this.Text("Tandem-Phone-Declined", "{1} a refusé l'appel");
    this.Text("Tandem-Phone-Answered", "{1} a répondu à l'appel");
    this.Text("Tandem-Phone-HostOnly", "Ce contact est réservé à {1} : vous ne pouvez pas lui répondre");
    this.Text("Tandem-Phone-Away", "Trop loin de {1} : vous ne pouvez répondre qu'aux appels qui ne laissent pas de choix");
    this.Text("Tandem-Phone-AwayReply", "Trop loin de {1} pour répondre à sa place");
    this.Text("Tandem-Phone-HostOnlyDial", "Ce contact est réservé à {1} : vous ne pouvez pas l'appeler");
    this.Text("Tandem-Phone-AwayDial", "Trop loin de {1} pour appeler à sa place");
    this.Text("Tandem-Dialogue-Suggests", "{1} suggère : {2}");
    this.Text("Tandem-Dialogue-Suggested", "Vous suggérez : {1}. {2} choisit");
    this.Text("Tandem-Dialogue-HostPicks", "{1} choisit les réponses ici. Choisissez-en une pour la suggérer");
    this.Text("Tandem-Dialogue-MarkSuggests", "{1} suggère");
    this.Text("Tandem-Story-NotRestored", "Coop : votre histoire n'a pas pu être restaurée à l'identique. Chargez votre dernière sauvegarde");
    this.Text("Tandem-Story-SceneStarted", "{1} a lancé une scène");
    this.Text("Tandem-Story-Busy", "{1} n'est pas disponible");
    this.Text("Tandem-Story-Join", "Rejoindre {1}");
    this.Text("Tandem-Story-NoReturn", "{1} a passé le point de non-retour : la fin suit. À son générique, vous rentrez chez vous");
    this.Text("Tandem-Story-NoteAhead", "{1} est plus loin dans l'histoire : attention aux spoilers. La vôtre reste où elle en est");
    this.Text("Tandem-Story-NoteEnding", "{1} joue la fin. Vous pouvez regarder ; à son générique, vous rentrez chez vous");
    this.Text("Tandem-Story-NoteBehind", "{1} est moins loin que vous dans l'histoire : les quêtes que vous avez faites paient XP et eddies pour votre aide, une fois, sans objets");
    this.Text("Tandem-Story-OnYourOwn", "Loin de {1}, contrats et missions NCPD sont à vous et comptent dans votre partie. Près de {1}, les vôtres attendent");
    this.Text("Tandem-Gig-OursWaits", "{1} est tout près : votre contrat, {2}, s'arrête ici et celui de sa partie se joue. Il reprendra où vous en étiez, à 200 m de distance");
    this.Text("Tandem-Gig-OursGoesOn", "{1} est tout près et a déjà fait ce contrat, {2} : le vôtre continue, ensemble");
    this.Text("Tandem-Gig-TheirsWaits", "{1} est en plein contrat, {2}. Il s'arrête tant que vous êtes à moins de 200 m : gardez vos distances pour laisser {1} le finir");
    this.Text("Tandem-Gig-TheirsGoesOn", "{1} est en plein contrat, {2}, que vous avez déjà fait : joignez-vous à la partie. La récompense est pour {1}");
    this.Text("Tandem-Reward-Helped", "Vous avez déjà fait cette quête : XP et eddies pour votre aide, pas d'objets");
    this.Text("Tandem-Reward-PaidInCoop", "Vous avez déjà eu cette récompense en coop : elle n'est pas versée deux fois");
    this.Text("Tandem-Scene-InScene", "{1} est dans une scène");
    this.Text("Tandem-Scene-Watch", "Regarder la scène");
    this.Text("Tandem-Scene-LeaveCamera", "Quitter la caméra");
    this.Text("Tandem-Spectate-Watching", "Vous regardez par les yeux de {1}.");
    this.Text("Tandem-Spectate-Taken", "Vous suivez {1} : l'histoire l'emmène là où vous ne pouvez pas aller.");
    this.Text("Tandem-Spectate-Missing", "Vous suivez {1} : son histoire se passe dans un lieu que votre jeu ne peut pas afficher.");
    this.Text("Tandem-Spectate-Leave", "Arrêter de regarder");
    this.Text("Tandem-Spectate-Mark", "Signaler ceci à {1}");
    this.Text("Tandem-Spectate-Offer", "Regarder par ses yeux");
    this.Text("Tandem-Seats-Full", "Plus de place dans cette voiture.");
    this.Text("Tandem-Seats-StoryDrives", "C'est l'histoire qui conduit : vous êtes passager");
    this.Text("Tandem-Spectate-Ask", "Vous pouvez suivre la scène de {1} par ses yeux.");
    this.Text("Tandem-Prefabs-Missing", "La quête de {1} se passe dans un lieu que votre jeu ne peut pas charger : suivez {1}, ou regardez par ses yeux quand l'histoire le permet.");
    this.Text("Tandem-Gates-WatsonBehind", "L'histoire de {1} a levé le confinement de Watson, pas la vôtre : vous ne pouvez pas quitter Watson à pied. Montez dans la voiture de {1} pour l'accompagner.");
    this.Text("Tandem-Gates-WatsonBehindHost", "L'histoire de {1} en est encore au confinement de Watson : {1} ne peut pas quitter Watson à pied. Passez prendre {1} en voiture.");
    this.Text("Tandem-Gates-DogtownBehind", "L'histoire de {1} a ouvert Dogtown, pas la vôtre : sa porte reste fermée pour vous. Montez dans la voiture de {1} pour y entrer ensemble.");
    this.Text("Tandem-Gates-DogtownBehindHost", "Dogtown n'est pas encore ouvert dans l'histoire de {1} : sa porte reste fermée pour {1}. Passez prendre {1} en voiture.");
    this.Text("Tandem-Gates-WatsonMet", "{1} a franchi le confinement de Watson que votre histoire maintient. Montez dans la voiture de {1} pour suivre.");
    this.Text("Tandem-Gates-DogtownMet", "{1} est à Dogtown, encore fermé dans votre histoire. Montez dans la voiture de {1} pour suivre.");
    this.Text("Tandem-Interact-HostOnly", "{1} doit le faire");
    this.Text("Tandem-Interact-Taken", "Monde de {1} : quelqu'un d'autre a été plus rapide");
    this.Text("Tandem-Interact-TooFar", "Trop loin dans le monde de {1}");
    this.Text("Tandem-Interact-Missing", "Pas là dans le monde de {1} pour l'instant");
    this.Text("Tandem-Interact-Busy", "{1} n'est pas disponible : réessayez dans un instant");
    this.Text("Tandem-Turrets-Busy", "{1} contrôle cette tourelle");
    this.Text("Tandem-Turrets-BusyCamera", "{1} regarde par cette caméra");
    this.Text("Tandem-Remote-CarBusy", "{1} conduit ce véhicule");
    this.Text("Tandem-Remote-CarTheirs", "Le véhicule de {1} : seul ce joueur peut en prendre le contrôle");
    this.Text("Tandem-Devices-HackedBy", "Piraté par {1}");
    this.Text("Tandem-Devices-HackedByDescription", "{1} a piraté cet appareil, le temps que dure le piratage");
    this.Text("Tandem-Loot-Taken", "Quelqu'un l'a déjà pris");
    this.Text("Tandem-Loot-TakenBy", "{1} l'a ramassé avant vous");
    // Other mods (Mods.reds, docs/architecture/mod-compat.md).
    this.Text("Tandem-Menu-Mods", "Mods des partenaires");
    this.Text("Tandem-Menu-DoneCoop", "Fait en coop");
    this.Text("Tandem-Done-Line", "{1} : avec {2}");
    this.Text("Tandem-Done-LineUnfinished", "{1} : avec {2}, pas terminée");
    this.Text("Tandem-Done-SomeHost", "un partenaire");
    this.Text("Tandem-Done-Unknown", "Une quête");
    this.Text("Tandem-Done-None", "Rien de fait en coop pour l'instant");
    this.Text("Tandem-Mods-TheyHave", "{1} a des mods que vous n'avez pas ({2})");
    this.Text("Tandem-Mods-YouHave", "Vous avez des mods que {1} n'a pas ({2})");
    this.Text("Tandem-Mods-Same", "{1} a les mêmes mods que vous");
    this.Text("Tandem-Mods-Differ", "Mods : {1}");
    this.Text("Tandem-Mods-DifferWhere", "Vos mods et ceux de {1} diffèrent : certaines choses peuvent paraître ou agir autrement ici. Lesquelles : menu pause, Coop, Autres options, Mods des partenaires");
    this.Text("Tandem-Mods-Category-Items", "{1} avec de nouveaux objets (montrés comme des objets d'origine proches)");
    this.Text("Tandem-Mods-Category-Vehicles", "{1} avec de nouveaux véhicules (montrés comme des véhicules d'origine proches)");
    this.Text("Tandem-Mods-Category-Characters", "{1} avec de nouveaux personnages (montrés comme ceux d'origine)");
    this.Text("Tandem-Mods-Category-Looks", "{1} avec de nouvelles apparences (montrées avec des pièces d'origine)");
    this.Text("Tandem-Mods-Category-Gameplay", "{1} qui changent le jeu (les règles de l'hôte s'appliquent aux ennemis partagés)");
    this.Text("Tandem-Mods-Category-Unknown", "{1} que tandem ne sait pas classer");
    this.Text("Tandem-Mods-Category-Local", "{1} qui ne changent que l'image ou le son (sans souci)");
    this.Text("Tandem-Mods-Seen", "{1} voit {2} de vos éléments comme ceux d'origine : des mods absents de son jeu");
    this.Text("Tandem-Mods-NamesCame", "Les noms des mods de {1} sont dans Coop, Mods des partenaires");
    this.Text("Tandem-Mods-Names", "Les mods de {1} que vous n'avez pas : {2}");
    this.Text("Tandem-Mods-ReplacedCount", "Montrés autrement pendant cette session ({1}) :");
    this.Text("Tandem-Mods-Nothing", "rien");
    this.Text("Tandem-Mods-NoneCompared", "Aucun mod d'un autre joueur comparé pour l'instant");
    this.Text("Tandem-Mods-Replaced-Weapon", "L'arme de {1} vient d'un mod que vous n'avez pas : montrée comme une arme proche ({2})");
    this.Text("Tandem-Mods-Replaced-Clothing", "Les vêtements de {1} viennent d'un mod que vous n'avez pas : montrés simples ou retirés ({2} pièces)");
    this.Text("Tandem-Mods-Replaced-Look", "L'apparence de {1} a des pièces d'un mod que vous n'avez pas : retirées ({2})");
    this.Text("Tandem-Mods-Replaced-Vehicle", "Le véhicule de {1} vient d'un mod que vous n'avez pas : montré comme un véhicule proche ({2})");
    this.Text("Tandem-Mods-Replaced-Character", "Des personnages du jeu de {1} viennent d'un mod que vous n'avez pas : montrés comme ceux d'origine ({2})");
    this.Text("Tandem-Mods-Replaced-CharacterLook", "Des personnages du jeu de {1} portent des apparences d'un mod que vous n'avez pas : montrés avec leur apparence habituelle ({2})");
    this.Text("Tandem-Mods-Replaced-Item", "Un objet de {1} vient d'un mod que vous n'avez pas : il ne peut pas entrer dans votre jeu et reste le sien ({2})");
    this.Text("Tandem-Mods-Replaced-Effect", "Des effets du jeu de {1} viennent d'un mod que vous n'avez pas : pas affichés ({2})");
    this.Text("Tandem-Mods-Replaced-Radio", "La station de radio de {1} n'est pas installée ici : la radio reste éteinte");
    this.Text("Tandem-Mods-Line-Weapon", "arme de {1} {2}");
    this.Text("Tandem-Mods-Line-Clothing", "vêtement de {1} {2}");
    this.Text("Tandem-Mods-Line-Look", "pièce d'apparence de {1} {2}");
    this.Text("Tandem-Mods-Line-Vehicle", "véhicule de {1} {2}");
    this.Text("Tandem-Mods-Line-Character", "un personnage du jeu de {1} {2}");
    this.Text("Tandem-Mods-Line-CharacterLook", "une apparence de personnage du jeu de {1} {2}");
    this.Text("Tandem-Mods-Line-Item", "un objet de {1} {2}");
    this.Text("Tandem-Mods-Line-Effect", "un effet du jeu de {1} {2}");
    this.Text("Tandem-Mods-Line-Radio", "station de radio de {1} {2}");
    this.Text("Tandem-Trade-Unknown", "{1} propose un objet d'un mod que vous n'avez pas : il ne peut pas être échangé");
    this.Text("Tandem-World-WeatherIsHost", "Un autre mod change votre météo : en coop, la météo de l'hôte reste");
    this.Text("Tandem-Time-ModSlow", "Un mod a ralenti le temps : partagé comme une bulle de temps autour de vous");
    this.Text("Tandem-Marker-Description", "Un autre V, dans votre ville");
    this.Text("Tandem-Marker-Wanted", "Recherché par le NCPD : {1} étoiles sur 5");
    this.Text("Tandem-Marker-WantedSearching", "Recherché par le NCPD : {1} étoiles sur 5, hors de leur vue");
    this.Text("Tandem-Marker-Distance", "{1}  {2}");
    this.Text("Tandem-Marker-Metres", "{1}M");
    this.Text("Tandem-Marker-Kilometres", "{1}KM");

    this.Text("Tandem-Revive-Down", "Vous êtes à terre. {1} peut vous réanimer");
    this.Text("Tandem-Revive-DownAlone", "Vous êtes à terre");
    this.Text("Tandem-Revive-Out", "Vous êtes hors combat. Vous vous relèverez près de {1} à la fin du combat, dans 30 s environ au plus");
    this.Text("Tandem-Revive-OutAgain", "Encore à terre en moins de 5 minutes : pas de réanimation. Vous vous relèverez près de {1} dans 30 s environ au plus");
    this.Text("Tandem-Revive-AllDown", "Tout le monde est à terre");
    this.Text("Tandem-Revive-WaitHost", "Tout le monde est à terre. En attente du dernier point de contrôle de {1}");
    this.Text("Tandem-Revive-RevivedBy", "Vous revoilà sur pied, grâce à {1}. Une nouvelle chute dans les 5 minutes sera sans réanimation");
    this.Text("Tandem-Revive-BackBeside", "De retour près de {1}");
    this.Text("Tandem-Revive-PlayerDown", "{1} est à terre");
    this.Text("Tandem-Revive-PlayerOut", "{1} est hors combat");
    this.Text("Tandem-Revive-PlayerOutUp", "{1} est hors combat, et se relèvera sans votre aide");
    this.Text("Tandem-Revive-PlayerUp", "{1} est de nouveau debout");
    this.Text("Tandem-Revive-Prompt", "Réanimer");
    this.Text("Tandem-Revive-Reviving", "Réanimation de {1}");
    this.Text("Tandem-Revive-KeepHolding", "Maintenez pour réanimer");
    this.Text("Tandem-Revive-RevivingYou", "{1} vous réanime");
    this.Text("Tandem-Revive-StayDown", "Restez à terre");
    this.Text("Tandem-Revive-UpIn", "Vous êtes à terre. Debout près de {1} dans {2} s");
    this.Text("Tandem-Revive-UpInAny", "Vous êtes à terre. Debout près d'un partenaire dans {1} s");
    this.Text("Tandem-Revive-UpInHold", "Vous êtes à terre. Debout près de {1} dans {2} s, ou maintenez la touche du téléphone");
    this.Text("Tandem-Revive-UpInAnyHold", "Vous êtes à terre. Debout près d'un partenaire dans {1} s, ou maintenez la touche du téléphone");
    this.Text("Tandem-Revive-HoldUp", "Maintenir : se relever près de {1}");
    this.Text("Tandem-Revive-HoldUpAny", "Maintenir : se relever près d'un partenaire");
    this.Text("Tandem-Revive-Done", "Réanimation réussie");
    this.Text("Tandem-Revive-CarMoving", "Attendez l'arrêt du véhicule");
    this.Text("Tandem-Revive-OutOfCar", "Vous voilà hors de l'épave");
    this.Text("Tandem-Revive-AtRipperdoc", "De retour sur pied chez un charcudoc");
    this.Text("Tandem-Revive-AtPoint", "De retour sur pied à {1}");
    this.Text("Tandem-Revive-StayedNear", "Pas moyen de sortir d'ici : de retour sur pied à l'endroit de votre chute");
    this.Text("Tandem-Revive-BackInCar", "De retour dans le véhicule de {1}");
    this.Text("Tandem-Transit-GotOffAt", "{1} a quitté le NCART à {2}");
    this.Text("Tandem-Transit-GotOff", "{1} a quitté le NCART");
    this.Text("Tandem-Transit-RidingToward", "{1} prend le NCART vers {2}");
    this.Text("Tandem-Transit-Riding", "{1} prend le NCART");
    this.Text("Tandem-Transit-Skipping", "{1} passe le trajet en NCART");
    this.Text("Tandem-Transit-Leaving", "Le véhicule de {1} part : montez, ou suivez");
    this.Text("Tandem-Transit-RideWith", "Monter avec {1}");
    this.Text("Tandem-Transit-Follow", "Suivre");
    this.Text("Tandem-Transit-Following", "Vous suivez {1} : retrouvez-vous à la fin du trajet");
    this.Text("Tandem-Transit-YouRide", "Vous voyagez avec {1}");
    this.Text("Tandem-Transit-Full", "Pas de place pour vous dans le véhicule de {1} : suivez-le, et retrouvez-vous à la fin du trajet");
    this.Text("Tandem-Transit-RideOver", "le trajet est terminé");
    this.Text("Tandem-Travel-OnTheWay", "{1} arrive");
    this.Text("Tandem-Travel-Stays", "{1} reste sur place");
    this.Text("Tandem-Travel-FastTravelledTo", "{1} a fait un voyage rapide vers {2}");
    this.Text("Tandem-Travel-FastTravelled", "{1} a utilisé le voyage rapide");
    this.Text("Tandem-Travel-Labelled", "{1} : {2}");
    this.Text("Tandem-Travel-Scene", "{1} lance une scène");
    this.Text("Tandem-Travel-Taken", "On a emmené {1} ailleurs");
    this.Text("Tandem-Travel-ShutIn", "L'histoire a fermé une porte derrière {1}. Rejoindre {1} ?");
    this.Text("Tandem-Lift-Waits", "L'ascenseur attend {1} un instant");
    this.Text("Tandem-Travel-Along", "L'histoire a mené {1} ailleurs, et vous avec");
    this.Text("Tandem-Company-Unseen", "Histoire de {1} : personne ne vous voit");
    this.Text("Tandem-Company-Watched", "Par vos yeux : {1}");
    this.Text("Tandem-Company-Along", "L'histoire continue");
    this.Text("Tandem-Company-AlongAbout", "Vous voilà de nouveau auprès de {1}");
    this.Text("Tandem-Company-Eyes", "Par les yeux de {1}");
    this.Text("Tandem-Company-EyesAbout", "L'histoire se joue ici, et vous y êtes");
    this.Text("Tandem-Travel-Asks", "{1} vous demande de venir");
    this.Text("Tandem-Travel-Join", "Rejoindre {1}");
    this.Text("Tandem-Activities-WaitingAll", "En attente de l'accord des autres...");
    this.Text("Tandem-Activities-WaitingSleep", "En attente de l'accord des autres pour dormir jusqu'à {1}...");
    this.Text("Tandem-Activities-WaitingWait", "En attente de l'accord des autres pour attendre jusqu'à {1}...");
    this.Text("Tandem-Activities-Agrees", "{1} est d'accord");
    this.Text("Tandem-Activities-MovedOn", "{1} est passé à {2}");
    this.Text("Tandem-Activities-Slept", "{1} a dormi jusqu'à {2}");
    this.Text("Tandem-Activities-Waited", "{1} a attendu jusqu'à {2}");
    this.Text("Tandem-Activities-CannotSkip", "{1} veut passer le temps : impossible pour vous en ce moment");
    this.Text("Tandem-Activities-AsksSleep", "{1} veut dormir jusqu'à {2}");
    this.Text("Tandem-Activities-AsksWait", "{1} veut attendre jusqu'à {2}");
    this.Text("Tandem-Activities-AgreeSleep", "Accepter de dormir jusqu'à {1}");
    this.Text("Tandem-Activities-AgreeWait", "Accepter d'attendre jusqu'à {1}");
    this.Text("Tandem-Activities-WaitingFor", "En attente de {1}...");
    this.Text("Tandem-Activities-Photo", "{1} est en mode photo");
    this.Text("Tandem-Activities-Back", "{1} est de retour");
    this.Text("Tandem-Contest-Duel", "{1} est en plein combat à mains nues : vous ne pouvez que regarder");
    this.Text("Tandem-Contest-Race", "{1} fait une course");
    this.Text("Tandem-Contest-Range", "{1} participe à un concours de tir");
    this.Text("Tandem-Contest-Other", "{1} participe à une épreuve");
    this.Text("Tandem-Contest-Over", "L'épreuve de {1} est terminée");
    this.Text("Tandem-Contest-WatchOnly", "C'est le combat de {1} : vos coups ne comptent pas");
    this.Text("Tandem-Race-Offer", "{1} se place pour une course de rue");
    this.Text("Tandem-Race-Join", "Rejoindre la course de {1}");
    this.Text("Tandem-Race-Joining", "Vous rejoignez la course de {1}…");
    this.Text("Tandem-Race-Joined", "{1} rejoint votre course");
    this.Text("Tandem-Race-Grid", "Sur la grille : attendez le départ");
    this.Text("Tandem-Race-Ready", "Préparez-vous…");
    this.Text("Tandem-Race-Go", "Partez !");
    this.Text("Tandem-Race-TooLate", "La course de {1} a commencé : vous regardez");
    this.Text("Tandem-Race-NoCar", "Pas de voiture pour la course de {1} : vous regardez");
    this.Text("Tandem-Race-Finished", "Vous terminez n° {1}");
    this.Text("Tandem-Race-Over", "La course de {1} est terminée");
    this.Text("Tandem-Race-Abandoned", "{1} a quitté la course : elle est terminée");
    this.Text("Tandem-Race-Left", "Vous quittez la course de {1}");
    this.Text("Tandem-Race-RacerLeft", "{1} a quitté la course");
    this.Text("Tandem-Race-Standings", "Course");
    this.Text("Tandem-Race-Npc", "Pilote {1}");
    this.Text("Tandem-Race-Checkpoint", "Point de passage {1}");
    this.Text("Tandem-OpenWorld-HostRunning", "Activité de {1}");
    this.Text("Tandem-Race-Out", "abandon");
    this.Text("Tandem-Activities-CantNow", "{1} ne peut pas passer le temps pour l'instant");
    this.Text("Tandem-Activities-Declined", "{1} a refusé");
    this.Text("Tandem-Activities-NoAnswer", "{1} n'a pas répondu");
    this.Text("Tandem-Activities-Cancelled", "Passage du temps annulé");
    this.Text("Tandem-Activities-AlreadyAsking", "{1} demande déjà à passer le temps");
    this.Text("Tandem-Activities-IsDown", "{1} est à terre");
    this.Text("Tandem-Activities-Bending", "{1} ralentit le temps");
    this.Text("Tandem-Activities-Elsewhere", "{1} est ailleurs");
    this.Text("Tandem-Activities-Paused", "{1} a mis le jeu en pause");
    this.Text("Tandem-Activities-CantSkip", "Impossible de passer le temps maintenant");
    this.Text("Tandem-Activities-SleepWith", "Vous allez dormir aussi : en attente de la réponse de {1}");
    this.Text("Tandem-Breach-Already", "{1} a piraté ce réseau en premier");
    this.Text("Tandem-Breach-AlreadyWorld", "Ce réseau était déjà piraté");
    this.Text("Tandem-Trade-Prompt", "Échanger");
    this.Text("Tandem-Trade-Asked", "Échange proposé à {1}");
    this.Text("Tandem-Trade-Asks", "{1} veut échanger");
    this.Text("Tandem-Trade-HintWith", "Échanger avec {1}");
    this.Text("Tandem-Trade-PriceMissing", "Échange : le prix demandé n'est pas sur la table");
    this.Text("Tandem-Trade-Done", "Échange avec {1} effectué");
    this.Text("Tandem-Trade-Theirs", "C'est à {1} tant que vous n'êtes pas d'accord tous les deux");
    this.Text("Tandem-Trade-NotForTrade", "Pas échangeable : {1}");
    this.Text("Tandem-Trade-OnTable", "C'est déjà sur la table");
    this.Text("Tandem-Trade-TableFull", "La table est pleine");
    this.Text("Tandem-Trade-Agreed", "Vous avez accepté cette table : retirez votre accord pour la changer");
    this.Text("Tandem-Trade-NoLonger", "Vous n'avez plus tout ce que vous avez mis sur la table : elle est mise à jour");
    this.Text("Tandem-Trade-YouHave", "Vous avez {1} eddies");
    this.Text("Tandem-Trade-InputGive", "Eddies que vous donnez (actuellement {1})");
    this.Text("Tandem-Trade-InputAsk", "Eddies que vous demandez en retour (actuellement {1})");
    this.Text("Tandem-Trade-SideOf", "{1} : {2}");
    this.Text("Tandem-Trade-SideYou", "Vous : {1}");
    this.Text("Tandem-Trade-SideHolds", "{1} objets, {2} eddies");
    this.Text("Tandem-Trade-SideAsks", "{1}, demande {2}");
    this.Text("Tandem-Trade-SideAgreed", "{1} - D'ACCORD");
    this.Text("Tandem-Trade-Agree", "Accepter l'échange");
    this.Text("Tandem-Trade-AgreeBack", "Retirer votre accord");
    this.Text("Tandem-Trade-Agreeing", "Accord en cours... (votre part est mise à l'abri)");
    this.Text("Tandem-Trade-NotKept", "Pas d'accord donné : la fiche de votre V n'a pas pu être écrite sur le disque");
    this.Text("Tandem-Trade-LeftShort", "Un échange interrompu est annulé : vous n'avez plus votre part telle quelle. Plus rien ne change de mains");
    this.Text("Tandem-Trade-TheyShort", "L'échange interrompu avec {1} est annulé : sa part n'est plus là. Plus rien ne change de mains");
    this.Text("Tandem-Trade-DoneLate", "Votre échange interrompu avec {1} est terminé : chacun a la part de l'autre");
    this.Text("Tandem-Trade-HintGive", "Eddies que vous donnez");
    this.Text("Tandem-Trade-HintAsk", "Eddies que vous demandez");
    this.Text("Tandem-Trade-Declined", "{1} a refusé l'échange");
    this.Text("Tandem-Trade-NoAnswer", "{1} n'a pas répondu");
    this.Text("Tandem-Trade-TooFar", "Échange terminé : {1} est trop loin");
    this.Text("Tandem-Trade-Combat", "Échange terminé : combat");
    this.Text("Tandem-Trade-Down", "Échange terminé : un joueur est à terre");
    this.Text("Tandem-Trade-Left", "Échange terminé : {1} est parti");
    this.Text("Tandem-Trade-Busy", "{1} échange déjà avec quelqu'un d'autre");
    this.Text("Tandem-Trade-Refuses", "{1} n'échange pas");
    this.Text("Tandem-Trade-Cancelled", "Échange annulé");
    this.Text("Tandem-Trade-Not-Inventory", "pas dans votre inventaire");
    this.Text("Tandem-Trade-Not-Item", "pas un objet");
    this.Text("Tandem-Trade-Not-Eddies", "les eddies ont leur propre ligne");
    this.Text("Tandem-Trade-Not-Quest", "un objet de quête");
    this.Text("Tandem-Trade-Not-Iconic", "un objet iconique ou important");
    this.Text("Tandem-Trade-Not-Hidden", "pas un objet à échanger");
    this.Text("Tandem-Trade-Not-Unsellable", "il ne peut pas être vendu");
    this.Text("Tandem-Vendor-Trade", "Commercer");
    this.Text("Tandem-Vendor-Dead", "{1} est mort");
    this.Text("Tandem-Vendor-NotNow", "Impossible de commercer avec {1} pour l'instant");
    this.Text("Tandem-Vendor-NotHere", "{1} ne commerce pas encore avec vous");
    this.Text("Tandem-Vendor-Locked", "La boutique de {1} ne vous est pas encore ouverte");
    this.Text("Tandem-Vendor-StoryHeld", "{1} ne vous parlera pas ici : cette conversation fait partie de l'histoire de l'hôte. Commercez à côté de l'hôte");
    this.Text("Tandem-Trade-Not-Equipped", "déséquipez-le d'abord");
    this.Text("Tandem-Trade-Not-Single", "il ne peut pas être donné");
    this.Text("Tandem-Trade-Not-UsedUp", "il serait consommé");
    this.Text("Tandem-Trade-Not-Charges", "il se compte en charges");
    this.Text("Tandem-Garage-Credited", "{1} a obtenu un véhicule : noté comme gagné ensemble");
    this.Text("Tandem-Garage-Kept", "Nouveau véhicule dans votre garage, gagné avec {1}");
    this.Text("Tandem-Garage-LendLeft", "Voiture de {1}, qui a quitté la session");
    this.Text("Tandem-Garage-LendAboard", "Voiture de {1} : seulement avec {1} à bord");
    this.Text("Tandem-Garage-LendKept", "Voiture de {1}, qui ne la prête pas");
    this.Text("Tandem-Levels-Scaled", "Coop : les ennemis sont ajustés au niveau {1}");
    this.Text("Tandem-Scaling-On", "Coop : les ennemis proches de plusieurs d'entre vous sont plus coriaces");
    this.Text("Tandem-Saves-Failed", "Coop : la partie n'a pas pu être sauvegardée. Sauvegardez vous-même pour garder ce que votre V a gagné.");
    this.Text("Tandem-Saves-WhenYouCan", "Coop : sauvegardez dès que possible, pour garder ce que votre V a gagné.");
    this.Text("Tandem-Saves-NotRestored", "Coop : votre partie n'a pas pu être remise comme avant. Chargez votre dernière sauvegarde.");
    this.Text("Tandem-Exit-Saving", "Coop : sauvegarde de votre V avant de quitter...");
    this.Text("Tandem-Exit-NotSaved", "Coop : votre V n'a pas pu être sauvegardé, le jeu n'a donc pas quitté. Vous êtes hors de la session : sauvegardez dès que possible, ou quittez à nouveau pour partir sans sauvegarder.");
    this.Text("Tandem-Exit-Title", "Quitter sans sauvegarder votre V ?");
    this.Text("Tandem-Exit-HostTitle", "Terminer la session ?");
    this.Text("Tandem-Exit-HostAsk", "Vous hébergez la partie : la session se termine aussi pour {1}, sans rien perdre de ce qui a été gagné. Quitter ?");
    this.Text("Tandem-Exit-CannotSave", "Votre V ne peut pas être sauvegardé pour l'instant ({1}). Quitter maintenant perd ce qu'il a gagné dans cette session coop : XP, butin, récompenses. Quitter quand même, ou rester et quitter dès qu'il pourra être sauvegardé ?");
    this.Text("Tandem-Exit-Why-Combat", "vous êtes en combat");
    this.Text("Tandem-Exit-Why-Scene", "une scène ou une quête bloque la sauvegarde");
    this.Text("Tandem-Exit-Why-Down", "votre V est à terre");
    this.Text("Tandem-Exit-Why-Dirty", "votre partie n'a pas pu être remise comme avant après la session");
    this.Text("Tandem-Exit-Why-Other", "le jeu n'autorise pas de sauvegarde ici");
    this.Text("Tandem-Checkpoint-Saving", "Point de sauvegarde coop : sauvegarde de votre V, retour dans la session dans un instant");
    this.Text("Tandem-Checkpoint-Saved", "Point de sauvegarde coop : votre V est sauvegardé");
    this.Text("Tandem-Checkpoint-Failed", "Point de sauvegarde coop : votre V n'a pas pu être sauvegardé cette fois");
    this.Text("Tandem-Comms-Enemy", "Ennemi");
    this.Text("Tandem-Comms-Device", "Appareil");
    this.Text("Tandem-Comms-Loot", "Butin");
    this.Text("Tandem-Comms-Vehicle", "Véhicule");
    this.Text("Tandem-Comms-Danger", "Danger");
    this.Text("Tandem-Comms-Target", "Cible");
    this.Text("Tandem-Comms-Here", "Ici");
    this.Text("Tandem-Comms-PingOf", "{1} : {2}");
    this.Text("Tandem-Comms-Answered", "{1} ({2} s'en occupe)");
    this.Text("Tandem-Comms-AnsweredByYou", "{1} (vous vous en occupez)");
    this.Text("Tandem-Comms-YourPing", "Votre signal");
    this.Text("Tandem-Tip-Ping", "Signaler à vos partenaires ce que vous regardez");
    this.Text("Tandem-Tip-PingPad", "Dans le scanner : signaler à vos partenaires ce que vous regardez");
    this.Text("Tandem-Seat-Scan", "Scanner et pirater");
    this.Text("Tandem-Comms-TheirPing", "Signal de {1}");
    this.Text("Tandem-Comms-YourTarget", "Votre cible d'équipe");
    this.Text("Tandem-Comms-TheirTarget", "Cible de {1} : concentrez-vous dessus");
    this.Text("Tandem-Comms-MarkTitle", "Marquer la cible");
    this.Text("Tandem-Comms-ClearTitle", "Retirer la marque d'équipe");
    this.Text("Tandem-Comms-MarkDescription", "Montre cette cible à vos partenaires liés : marquée sur leur ATH et soulignée, jusqu'à ce qu'elle tombe, que vous en marquiez une autre ou que vous la choisissiez de nouveau. Sans RAM, sans traçage.");
    this.Text("Tandem-Comms-ClearDescription", "Retire la marque de cette cible de l'ATH de vos partenaires.");
    this.Text("Tandem-Comms-OnlyShared", "Seules les cibles partagées peuvent être marquées");
    this.Text("Tandem-Comms-LinksOff", "Les liens sont désactivés (tandem.ini)");
    this.Text("Tandem-Comms-Linked", "Lié à {1} : analyses et signaux partagés");
    this.Text("Tandem-Comms-LinkBroken", "Lien avec {1} rompu");
    this.Text("Tandem-Comms-LinkSent", "Demande de lien envoyée à {1}");
    this.Text("Tandem-Comms-LinkAsked", "{1} vous appelle : se lier pour partager analyses et signaux");
    this.Text("Tandem-Comms-LinkWith", "Se lier à {1}");
    this.Text("Tandem-Comms-LinkBusy", "{1} a pris une autre demande de lien : rappelez plus tard");
    this.Text("Tandem-Comms-WaypointOf", "Point de passage de {1}");
    this.Text("Tandem-Comms-PinPlaced", "Le repère placé par {1}");
    this.Text("Tandem-Comms-PlaceTracked", "Le lieu que suit {1}");
    this.Text("Tandem-Comms-WaypointSet", "{1} a placé un point de passage");
    this.Text("Tandem-Follow-Waypoint", "Suivre le point de passage de {1}");
    this.Text("Tandem-Follow-Failed", "Itinéraire vers le point de passage de {1} impossible : suivez-le depuis votre carte");
    this.Text("Tandem-Comms-ObjectiveOf", "Objectif de {1}");
    this.Text("Tandem-Comms-ObjectiveTracked", "L'objectif que suit {1}");
    this.Text("Tandem-Comms-Decline", "Refuser");
    this.Text("Tandem-Phone-NotLinked", "Pas de lien");
    this.Text("Tandem-Phone-Calling", "Appel en cours...");
    this.Text("Tandem-Phone-CallingYou", "Vous appelle");
    this.Text("Tandem-Phone-Linked", "Lien actif");
    this.Text("Tandem-Phone-Call", "Appeler");
    this.Text("Tandem-Phone-CallAbout", "Demander un lien à {1} : partager analyses, signaux et santé");
    this.Text("Tandem-Phone-Answer", "Répondre");
    this.Text("Tandem-Phone-AnswerAbout", "{1} vous appelle : se lier");
    this.Text("Tandem-Phone-Cancel", "Annuler l'appel");
    this.Text("Tandem-Phone-CancelAbout", "Appel à {1} en cours...");
    this.Text("Tandem-Phone-HangUp", "Raccrocher");
    this.Text("Tandem-Phone-HangUpAbout", "Rompre le lien avec {1}");
    this.Text("Tandem-Phone-TradeAbout", "Donner, échanger ou vendre objets et eddies, où que vous soyez");
    this.Text("Tandem-Phone-JoinAbout", "Voyage rapide jusqu'à {1}");
    this.Text("Tandem-Phone-Invite", "Proposer à {1} de vous rejoindre");
    this.Text("Tandem-Phone-InviteAbout", "{1} se voit proposer un voyage rapide jusqu'à vous");
    this.Text("Tandem-Phone-Cancelled", "Appel à {1} annulé");
    this.Text("Tandem-Phone-Busy", "{1} n'est pas disponible");
    this.Text("Tandem-Phone-NoAnswer", "{1} ne répond pas");
    this.Text("Tandem-Phone-Unavailable", "{1} est injoignable");
    this.Text("Tandem-Phone-Missed", "Appel manqué de {1}");
    this.Text("Tandem-Phone-Invited", "Invitation envoyée à {1}");
    this.Text("Tandem-Phone-Unreachable", "{1} est injoignable pour l'instant");
    this.Text("Tandem-Phone-Optics", "Voir à travers les optiques de {1}");
    this.Text("Tandem-Phone-OpticsAbout", "Regarder et scanner par ses yeux, pirater ce qu'il voit");
    this.Text("Tandem-Phone-CallsOn", "Écouter les appels de {1}");
    this.Text("Tandem-Phone-CallsOff", "Ne plus écouter les appels de {1}");
    this.Text("Tandem-Phone-CallsAbout", "Chaque appel de l'histoire arrive aussi sur votre téléphone, et vous pouvez y répondre");
    this.Text("Tandem-Phone-HostOnCall", "{1} est en appel. Pour le rejoindre : votre téléphone");
    this.Text("Tandem-Phone-CallJoin", "Rejoindre l'appel de {1}");
    this.Text("Tandem-Phone-CallJoinAbout", "L'entendre et le lire, là où il en est");
    this.Text("Tandem-Phone-CallLeave", "Quitter l'appel de {1}");
    this.Text("Tandem-Phone-CallLeaveAbout", "Vous seul le quittez : {1} reste en ligne, et vous pouvez y revenir");
    this.Text("Tandem-Phone-CallLeft", "Vous avez raccroché. {1} est toujours en appel : rejoignez-le depuis votre téléphone");
    this.Text("Tandem-Panel-Join", "Rejoindre");
    this.Text("Tandem-Panel-Invite", "Faire venir");
    this.Text("Tandem-Panel-Optics", "Voir par ses yeux");
    this.Text("Tandem-Optics-Looking", "À travers les optiques de {1}.");
    this.Text("Tandem-Optics-Leave", "Revenir à vos propres yeux");
    this.Text("Tandem-Optics-Left", "Vos propres yeux à nouveau.");
    this.Text("Tandem-Optics-Gone", "{1} n'est plus là : vos propres yeux à nouveau.");
    this.Text("Tandem-Optics-NotLinked", "Liez-vous d'abord à {1} : un appel suffit.");
    this.Text("Tandem-Optics-Elsewhere", "{1} est ailleurs : aucune vue.");
    this.Text("Tandem-Optics-Far", "{1} est trop loin pour une vue.");
    this.Text("Tandem-Optics-Busy", "Pas maintenant : votre V est occupé.");
    this.Text("Tandem-Optics-Chained", "{1} regarde à travers les optiques de quelqu'un d'autre.");
    this.Text("Tandem-Optics-Silent", "La vue de {1} ne vient plus.");
    this.Text("Tandem-Optics-Watched", "{1} voit à travers vos optiques.");
    this.Text("Tandem-Optics-WatchEnded", "{1} ne voit plus à travers vos optiques.");
    this.Text("Tandem-Party-Optics", "Optiques partagées");
    this.Text("Tandem-Trade-NotNow", "Échange impossible pour l'instant");
    this.Text("Tandem-Story-RestrictHolstered", "Scène de {1} : armes rangées.");
    this.Text("Tandem-Story-RestrictSlow", "Scène de {1} : doucement.");
    this.Text("Tandem-Time-SlowedScanner", "Le scanner de {1} vous ralentit.");
    this.Text("Tandem-Time-SlowedSandevistan", "Le Sandevistan de {1} vous ralentit.");
    this.Text("Tandem-Time-SlowedOther", "Le ralenti de {1} vous atteint.");
    this.Text("Tandem-Status-Unknown", "{1} porte un effet que ce jeu ne connaît pas (un mod ?) : non affiché.");
    this.Text("Tandem-Travel-InVehicle", "Descendez d'abord du véhicule, puis rejoignez {1}");
    this.Text("Tandem-Travel-WaitVehicle", "Dans la session de {1} : descendez du véhicule pour aller à ses côtés");
    this.Text("Tandem-Travel-WaitScene", "Dans la session de {1} : vous irez à ses côtés dès la fin de cette scène");
    this.Text("Tandem-Travel-GetUp", "Levez-vous d'abord : vous rejoindrez {1} une fois debout");
    this.Text("Tandem-Travel-WaitedOut", "Vous n'allez plus rejoindre {1} : deux minutes ont passé. Rejoignez {1} depuis votre téléphone");
    this.Text("Tandem-Menu-Settings", "Paramètres coop");
    // Campagnes coop.
    this.Text("Tandem-Menu-ContinueCampaign", "Continuer la campagne coop");
    this.Text("Tandem-Menu-LastV", "Votre V de la dernière fois (niveau {1}, {2})");
    this.Text("Tandem-Menu-RecentCode", "{1} (code d'invitation)");
    this.Text("Tandem-Status-Campaign", "Campagne coop : niveau {1}, {2}");
    this.Text("Tandem-Status-ChooseJoinSaveLast", "Votre V pour rejoindre {1} : celui de la dernière fois, un nouveau, ou une autre sauvegarde");
    this.Text("Tandem-Status-CampaignOpen", "Campagne coop : ouverte aux amis");
    this.Text("Tandem-Status-CampaignInvite", "Campagne coop : sur invitation, un nouveau code à chaque session");
    this.Text("Tandem-Status-CampaignClosed", "Campagne coop : fermée. Héberger cette partie l'ouvre à vos amis");
    this.Text("Tandem-Popup-EnterCodeOf", "Le code d'invitation de {1} : son jeu l'affiche dans le menu pause, sous Coop (comme K7Q-2M9)");
    this.Text("Tandem-Popup-EnterCodeLast", "Laissez vide pour réessayer {1}.");
    this.Text("Tandem-Session-CampaignOpen", "Campagne coop ouverte : vos amis peuvent vous rejoindre");
    this.Text("Tandem-Session-CampaignClosed", "Campagne coop fermée : menu pause, Coop, Héberger cette partie l'ouvre à vos amis");
    this.Text("Tandem-Session-HostFailed", "Impossible d'ouvrir la coop : {1}");
    this.Text("Tandem-Session-JoinRetrying", "{1} pas encore joignable ({2}) : nouvel essai");
    this.Text("Tandem-Session-JoinGaveUp", "Impossible de rejoindre {1} : {2}. Vous continuez dans votre propre monde : menu pause, Coop, pour réessayer");
    this.Text("Tandem-Reason-NoAnswer", "aucune réponse depuis une minute : son jeu est peut-être fermé, ou pas ouvert pour vous");
    this.Text("Tandem-Reason-CodeNoSession", "aucune partie ne répond à ce code : demandez à votre ami son code actuel");
    this.Text("Tandem-Reason-HostOffline", "pas en ligne pour le moment");
    this.Text("Tandem-Reason-HostNotOpen", "sa partie ne vous est pas ouverte pour le moment (sur invitation, ou complète) : demandez-lui un code");
    this.Text("Tandem-Menu-RecentJoinable", "{1} (en ligne : rejoindre)");
    this.Text("Tandem-Menu-RecentOnline", "{1} (en ligne, pas ouvert pour vous)");
    this.Text("Tandem-Menu-RecentOffline", "{1} (hors ligne)");
    this.Text("Tandem-Menu-RecentReachable", "{1} (en ligne)");
    this.Text("Tandem-Popup-HostUnreachable", "Le jeu de {1} ne répond pas à {2} : aucune partie hébergée en ce moment, ou un pare-feu bloque le port");
    this.Text("Tandem-Popup-AddressUnreachable", "Aucun jeu ne répond à {1} : personne n'y héberge en ce moment, ou un pare-feu bloque le port");
    this.Text("Tandem-Popup-AddressChecking", "Toujours en attente d'une réponse de {1} : réessayez dans un instant");
    this.Text("Tandem-HostWorld-JoinSaving", "Coop : sauvegarde de votre propre monde avant de rejoindre...");
    this.Text("Tandem-HostWorld-NewVSaving", "Votre nouveau V est sauvegardé avant de rejoindre : continuez à jouer, cela peut prendre un moment.");
    this.Text("Tandem-HostWorld-NewVUnsaved", "Votre nouveau V n'a pas pu être sauvegardé. Sauvegardez-le dans votre propre monde après la session.");
    this.Text("Tandem-HostWorld-In", "Vous êtes dans le monde de {1}. Ce que V gagne et ramasse est à vous et vous suit chez vous ; votre histoire vous y attend");
    this.Text("Tandem-HostWorld-Home", "De retour dans votre monde. Votre V garde ce qu'il a gagné en coop : sauvegardé");
    this.Text("Tandem-HostWorld-HomeFrom", "De retour dans votre monde. Votre V garde ce qu'il a gagné en coop : sauvegardé. Pour retrouver {1} : menu pause, Coop, Rejoindre une partie");
    this.Text("Tandem-HostWorld-HomeLost", "La connexion avec {1} est perdue. Vous êtes de retour dans votre monde, et votre V garde ce qu'il a gagné : sauvegardé. Pour y retourner : menu pause, Coop, Rejoindre une partie");
    this.Text("Tandem-HostWorld-HomeEnded", "{1} a mis fin à la session. Vous êtes de retour dans votre monde, et votre V garde ce qu'il a gagné : sauvegardé");
    this.Text("Tandem-Evening-Sum", "Votre moment avec {1} : {2}");
    this.Text("Tandem-Evening-Level", "niveau {1} > {2}");
    this.Text("Tandem-Evening-Cred", "réputation {1} > {2}");
    this.Text("Tandem-Evening-Money", "+{1} eddies");
    this.Text("Tandem-Evening-Items", "nouveaux objets : {1}");
    this.Text("Tandem-Evening-Quests", "quêtes terminées : {1}");
    this.Text("Tandem-HostWorld-HomePart", "De retour dans votre monde. Une partie de ce que votre V rapportait de la coop n'a pas pu lui être rendue");
    this.Text("Tandem-HostWorld-HomeBooster", "De retour dans votre monde. L'implant {1} n'a pas pu être remis dans l'état où il était en coop : la cyber-capacité gagnée là-bas n'a pas été rendue");
    this.Text("Tandem-HostWorld-Carried", "Vous êtes dans le monde de {1}. Votre V a ce qu'il a gagné à la dernière session : ce sera sauvegardé à votre retour chez vous");
    this.Text("Tandem-HostWorld-Held", "Les gains de coop de votre V attendent la sauvegarde d'où vous avez rejoint : chargez-la pour les obtenir");
    this.Text("Tandem-HostWorld-Waiting", "Les gains de coop d'une session précédente sont gardés : ils attendent la sauvegarde d'où cette session a été rejointe. Chargez-la pour les obtenir");
    this.Text("Tandem-Menu-SetAside", "Mettre de côté les anciens gains de coop");
    this.Text("Tandem-Menu-Lobby", "Sessions publiques");
    this.Text("Tandem-Menu-LobbyRefresh", "Actualiser");
    this.Text("Tandem-Menu-LobbyMore", "Autres sessions ({1} sur {2})");
    this.Text("Tandem-Menu-PublicOn", "Session publique : oui");
    this.Text("Tandem-Menu-PublicOff", "Session publique : non");
    this.Text("Tandem-Lobby-Row", "{1} : {2}");
    this.Text("Tandem-Lobby-Details", "{1} joueurs, {2}");
    this.Text("Tandem-Lobby-RowGrey", "{1} ({2})");
    this.Text("Tandem-Lobby-Full", "complète");
    this.Text("Tandem-Lobby-OtherVersion", "autre version de tandem, {1}");
    this.Text("Tandem-Lobby-OtherGame", "autre version du jeu, {1}");
    this.Text("Tandem-Lobby-NoExpansion", "sans Phantom Liberty");
    this.Text("Tandem-Status-Lobby", "Les sessions que leur hôte a rendues publiques : choisissez-en une pour la rejoindre. En gris : impossible à rejoindre d'ici");
    this.Text("Tandem-Status-LobbyAsking", "Demande des sessions publiques au relais…");
    this.Text("Tandem-Status-LobbyEmpty", "Aucune session publique pour l'instant : Actualiser pour revoir");
    this.Text("Tandem-Status-LobbyFailed", "Le relais n'a pas donné sa liste : Actualiser pour réessayer");
    this.Text("Tandem-Status-LobbyNoRelay", "Les sessions publiques sont listées sur un relais, et aucun n'est indiqué (tandem.ini, relay)");
    this.Text("Tandem-Status-Listed", "Votre session est dans les sessions publiques : tout le monde peut la rejoindre");
    this.Text("Tandem-Status-ListedPending", "Votre session entre dans les sessions publiques dès que le relais répond");
    this.Text("Tandem-Status-ListedRefused", "Le relais refuse de lister votre session : votre nom contient des signes qu'il n'accepte pas");
    this.Text("Tandem-Popup-LobbyNotJoinable", "La session de {1} ne peut pas être rejointe d'ici : {2}.");
    this.Text("Tandem-HostWorld-SetAsideAsk", "Mettre de côté {1} ancien(s) enregistrement(s) de coop ? Plus aucun V ne les reçoit ; leurs fichiers restent");
    this.Text("Tandem-HostWorld-SetAside", "{1} ancien(s) enregistrement(s) de coop mis de côté");
    this.Text("Tandem-Strand-Back", "De retour là où vous avez rejoint : l'histoire de {1} vous avait mené là où la vôtre n'est pas encore");
    this.Text("Tandem-HostWorld-SaveNow", "Les gains de coop de votre V sont donnés mais pas encore sauvegardés : sauvegardez pour les garder");
    this.Text("Tandem-HostWorld-StorageLocked", "Coop : votre rangement est fermé pendant la sauvegarde de votre V : réessayez dans un instant");
    this.Text("Tandem-HostWorld-Storage", "Ce que vous rangez ici reste à vous : reprenez-le quand vous voulez, et chez vous il sera dans votre sac. Ce qui y était déjà ne bouge pas");
    this.Text("Tandem-HostWorld-StorageBefore", "C'était là avant que vous ne rejoigniez : cela vous attend chez vous");
    this.Text("Tandem-Saves-Offer", "De retour dans votre monde. Votre V garde tout ce qu'il a gagné dans la partie de {1} : sauvegardez pour le garder pour de bon");
    this.Text("Tandem-Saves-OfferAlone", "De retour dans votre monde. Votre V garde tout ce qu'il a gagné en coop : sauvegardez pour le garder pour de bon");
    this.Text("Tandem-Saves-OfferHint", "Sauvegarder votre V");
    this.Text("Tandem-Saves-GuestCharacter", "Votre V est sauvegardé : niveau, compétences, avantages, objets et argent. Le monde de l'hôte ne l'est pas : votre propre monde revient tel que vous l'avez laissé, avec ce V");
    this.Text("Tandem-Saves-GuestFailed", "Coop : votre V n'a pas pu être sauvegardé (son relevé à côté de tandem.ini n'a pas pu être écrit)");
    this.Text("Tandem-Saves-GuestJoinSaving", "Coop : votre propre monde est encore en cours de sauvegarde avant la session : sauvegardez à nouveau dans un instant");
    this.Text("Tandem-Saves-GuestNoRejoin", "Coop : dans votre propre monde, votre V est sauvegardé quand vous quittez cette session (elle ne peut pas être rejointe d'elle-même)");
    this.Text("Tandem-Saves-GuestBlocked", "Coop : votre V ne peut pas être sauvegardé pour l'instant ({1})");
    this.Text("Tandem-Saves-Why-Vehicle", "vous êtes dans un véhicule");
  }

  // The co-op menu's settings pages (apart: a function over 800 lines dies in
  // the script VM, tools/scripts-size.py).
  private func DefineSettings() -> Void {
    this.Text("Tandem-Menu-Screen", "Nom et affichage");
    this.Text("Tandem-Menu-CopyCode", "Copier le code d'invitation");
    this.Text("Tandem-Menu-JoinCopied", "Rejoindre avec {1} (copié)");
    this.Text("Tandem-Invite-Copied", "Copié : collez-le à vos amis");
    this.Text("Tandem-Status-FindingGame", "Recherche de la partie au code {1}…");
    this.Text("Tandem-Status-GameFound", "Partie trouvée : choisissez votre V pour la rejoindre");
    this.Text("Tandem-Status-WhatYouKeep", "Votre V garde ce qu'il gagne. Le monde et son histoire sont ceux de l'hôte");
    this.Text("Tandem-Popup-NoGameHasCode", "Aucune partie n'a le code {1}. Demandez à votre ami son code actuel :");
    this.Text("Tandem-Session-NoGameHasCode", "Aucune partie n'a le code {1}. Demandez à votre ami son code actuel, puis menu pause, Coop, pour réessayer");
    this.Text("Tandem-Menu-More", "Autres options");
    this.Text("Tandem-Settings-Item", "{1} : {2}");
    this.Text("Tandem-Settings-ForEveryone", "Pour tous dans les parties que vous hébergez");
    this.Text("Tandem-Settings-ForYou", "Ne valent que pour vous");
    this.Text("Tandem-Settings-OnTop", "À plusieurs, ces valeurs multiplient la difficulté de votre jeu");
    this.Text("Tandem-Settings-OnTopOf", "À plusieurs, ces valeurs multiplient la difficulté de votre jeu ({1})");
    this.Text("Tandem-Settings-Recommended", "Recommandé");
    this.Text("Tandem-Settings-RecommendedIs", "Recommandé : {1}");
    this.Text("Tandem-Settings-NoLimit", "sans limite");
    this.Text("Tandem-Settings-Now", "{1} à deux joueurs, {2} à trois.");
    this.Text("Tandem-Settings-NowEach", "{1} pour chacun de vous, dès deux joueurs.");
    this.Text("Tandem-Settings-EnemyHealth", "Santé ennemie");
    this.Text("Tandem-Settings-EnemyDamage", "Dégâts ennemis");
    this.Text("Tandem-Settings-Detection", "Détection");
    this.Text("Tandem-Settings-LevelGap", "Écart de niveau");
    this.Text("Tandem-Settings-About-EnemyHealth", "La santé d'un ennemi avec plusieurs d'entre vous près de lui. x1.0 : comme en solo.");
    this.Text("Tandem-Settings-About-EnemyDamage", "Ce que vous font les tirs, lames et explosifs des ennemis. x1.0 : comme en solo.");
    this.Text("Tandem-Settings-About-Detection", "La vitesse à laquelle ennemis, caméras et tourelles vous repèrent. x1.0 : comme en solo.");
    this.Text("Tandem-Settings-About-LevelGap", "Les ennemis suivent le niveau moyen du groupe, au plus à ce nombre de niveaux au-dessus du joueur le plus bas.");
    this.Text("Tandem-Settings-NextSession", "Un changement s'applique à la prochaine session.");
    this.Text("Tandem-Settings-AfterRestart", "Un changement s'applique après un redémarrage du jeu.");
    this.Text("Tandem-Settings-Type", "Saisissez la nouvelle valeur (vide : aucune)");
    this.Text("Tandem-Settings-Invalid", "Valeur refusée pour ce paramètre : {1}");
    this.Text("Tandem-Settings-NotSet", "non défini");
    this.Text("Tandem-Settings-Name", "Nom");
    this.Text("Tandem-Settings-FriendlyFire", "Tirs alliés");
    this.Text("Tandem-Settings-Notices", "Alertes");
    this.Text("Tandem-Settings-Notices-All", "toutes");
    this.Text("Tandem-Settings-Notices-Important", "importantes");
    this.Text("Tandem-Settings-Notices-Minimal", "minimales");
    this.Text("Tandem-Settings-Markers", "Marqueurs");
    this.Text("Tandem-Settings-Nameplates", "Noms");
    this.Text("Tandem-Settings-Nameplates-Near", "de près");
    this.Text("Tandem-Settings-Nameplates-Always", "toujours");
    this.Text("Tandem-Settings-PartyHud", "Liste du groupe");
    this.Text("Tandem-Settings-About-Name", "Le nom que les autres voient au-dessus de votre V et dans leur liste de groupe");
    this.Text("Tandem-Settings-About-FriendlyFire", "Vos tirs, lames et grenades blessent les autres joueurs, et les leurs vous.");
    this.Text("Tandem-Settings-About-Notices", "Les notifications coop affichées : toutes, sans les nouvelles, ou seulement questions et problèmes");
    this.Text("Tandem-Settings-About-Markers", "Un marqueur pour chaque autre joueur sur l'ATH, la mini-carte et la carte");
    this.Text("Tandem-Settings-About-Nameplates", "Le nom au-dessus des autres joueurs : de près, à toute distance, ou aucun");
    this.Text("Tandem-Settings-About-PartyHud", "La liste sous votre jauge de santé : nom, santé et état de chaque partenaire lié");
    this.Text("Tandem-Settings-Campaign", "Vos amis entrent");
    this.Text("Tandem-Settings-Campaign-Open", "librement");
    this.Text("Tandem-Settings-Campaign-Invite", "avec un nouveau code");
    this.Text("Tandem-Settings-Campaign-Closed", "si j'héberge");
    this.Text("Tandem-Settings-About-Campaign", "Pour les parties déjà hébergées une fois, à leur chargement.");
    this.Text("Tandem-Settings-About-CampaignOpen", "Elle s'ouvre dès son chargement, avec le même code à chaque fois.");
    this.Text("Tandem-Settings-About-CampaignInvite", "Elle s'ouvre dès son chargement, avec un nouveau code à chaque fois, pour ceux à qui vous l'envoyez.");
    this.Text("Tandem-Settings-About-CampaignClosed", "Vous jouez seul jusqu'à Héberger cette partie.");
  }
}
