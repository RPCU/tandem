// The co-op menu's settings pages (docs/architecture/coop-menu.md,
// "Settings"), kept to what a player decides. The first: what more players
// change on top of the game's own difficulty (enemies' health and how fast
// they notice a V, as multipliers; the level gap), friendly fire, when
// friends may join; the host's to set for everyone, so a guest in a
// session has none of these rows, its status says the host's
// (HostRulesLine). The second, "Name and screen" (a guest's only page): one's
// own name, notices, markers, names and party list. Each change is saved to
// tandem.ini (TandemNative.SetSetting) and applied at once (the name: from
// the next session). Every other key stays in tandem.ini alone, at its
// default (IniKeys: the test commands still set them). What the row under
// the cursor does with its value now, and what is recommended, is the
// description beside the list. Tests: `tools/game.sh cmd coop settings` logs
// them, `coop set KEY VALUE` changes one.

public class TandemSettings {
  // In the pages' order. kind: 0 on/off, 1 a choice, 2 typed, 3 a number,
  // shown as it is. when: 0 at
  // once, 1 from the next session, 2 after a restart.
  public static func Keys() -> array<String> {
    return ["enemy_scaling_health", "enemy_damage", "stealth_scaling_detection", "level_gap", "friendly_fire", "campaign", "name", "notices", "markers", "nameplates", "party_hud"];
  }

  private static func Labels() -> array<String> {
    return ["Settings-EnemyHealth", "Settings-EnemyDamage", "Settings-Detection", "Settings-LevelGap", "Settings-FriendlyFire", "Settings-Campaign", "Settings-Name", "Settings-Notices", "Settings-Markers", "Settings-Nameplates", "Settings-PartyHud"];
  }

  // What each one does, shown beside the page for the row the cursor is on
  // (after what its value now does: ChoiceAbouts).
  private static func Abouts() -> array<String> {
    return ["Settings-About-EnemyHealth", "Settings-About-EnemyDamage", "Settings-About-Detection", "Settings-About-LevelGap", "Settings-About-FriendlyFire", "Settings-About-Campaign", "Settings-About-Name", "Settings-About-Notices", "Settings-About-Markers", "Settings-About-Nameplates", "Settings-About-PartyHud"];
  }

  private static func Kinds() -> array<Int32> {
    return [3, 3, 3, 3, 0, 1, 2, 1, 0, 1, 0];
  }

  private static func Whens() -> array<Int32> {
    return [0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0];
  }

  // The value to leave alone ("": a matter of taste).
  private static func Recommended() -> array<String> {
    return ["0.60", "1.00", "0.20", "8", "off", "open", "", "", "", "", ""];
  }

  // The host's rules (proto::Rules, sent to every game as they change):
  // each is a row; enemy_scaling and stealth_scaling, on or off, are a part
  // of Enemy health and Detection, x1.0 when off (SwitchOf). A guest in a session has no
  // row for them and changes none (they apply to the sessions it hosts).
  public static func HostRules() -> array<String> {
    return ["friendly_fire", "enemy_scaling", "enemy_scaling_health", "level_gap", "stealth_scaling", "stealth_scaling_detection", "enemy_damage"];
  }

  // The host's own, not a rule of the session (no other game needs it): a
  // row on a host's page and out of a session, none on a guest in one.
  public static func HostOnly() -> array<String> {
    return ["campaign"];
  }

  // tandem.ini's keys off the page, at their defaults for every player
  // (technical or rarely changed: plugin/src/config.hpp says each): `coop
  // settings` logs them, `coop set` changes them (the scenarios).
  public static func IniKeys() -> array<String> {
    return ["enemy_scaling", "stealth_scaling", "link", "pings", "recorder", "relay", "code", "direct", "story", "quest_freeze", "scene_privacy", "time_host", "race_car", "max_players", "lobby"];
  }

  // The rows of the settings page, or (`mine`) of Name and screen. A guest
  // in a session decides only its own: its settings page is those.
  public static func Rows(opt mine: Bool) -> array<String> {
    let keys = TandemSettings.Keys();
    let hosts = TandemSettings.HostOnly();
    let own = mine || TandemSettings.IsGuest();
    let rows: array<String>;
    for key in keys {
      if Equals(own, !TandemSettings.IsHostRule(key) && !ArrayContains(hosts, key)) {
        ArrayPush(rows, key);
      }
    }
    return rows;
  }

  public static func IsGuest() -> Bool {
    return TandemNative.IsStarted() && !TandemNative.IsHost();
  }

  public static func IsHostRule(key: String) -> Bool {
    let rules = TandemSettings.HostRules();
    return ArrayContains(rules, key);
  }

  private static func IndexOf(key: String) -> Int32 {
    let keys = TandemSettings.Keys();
    let i = 0;
    while i < ArraySize(keys) {
      if Equals(keys[i], key) {
        return i;
      }
      i += 1;
    }
    return -1;
  }

  public static func Kind(key: String) -> Int32 {
    let i = TandemSettings.IndexOf(key);
    let kinds = TandemSettings.Kinds();
    return i < 0 ? -1 : kinds[i];
  }

  // A choice's values (tandem.ini's words) and their texts; a
  // number's have none.
  // script logic: each row's list, one branch a row; no rule.
  private static func Choices(key: String) -> array<String> {
    if Equals(key, "notices") {
      return ["all", "important", "minimal"];
    }
    if Equals(key, "nameplates") {
      return ["near", "always", "off"];
    }
    if Equals(key, "level_gap") {
      return ["5", "8", "12", "off"];
    }
    if Equals(key, "campaign") {
      return ["open", "invite", "closed"];
    }
    return ["on", "off"];
  }

  // script logic: Choices' texts, one branch a row; no rule.
  private static func ChoiceTexts(key: String) -> array<String> {
    if Equals(key, "notices") {
      return ["Settings-Notices-All", "Settings-Notices-Important", "Settings-Notices-Minimal"];
    }
    if Equals(key, "nameplates") {
      return ["Settings-Nameplates-Near", "Settings-Nameplates-Always", "Common-Off"];
    }
    if Equals(key, "campaign") {
      return ["Settings-Campaign-Open", "Settings-Campaign-Invite", "Settings-Campaign-Closed"];
    }
    return ["Common-On", "Common-Off"];
  }

  // When friends may join, each choice in a sentence (the other rows: their
  // own description says it all).
  private static func ChoiceAbouts(key: String) -> array<String> {
    if Equals(key, "campaign") {
      return ["Settings-About-CampaignOpen", "Settings-About-CampaignInvite", "Settings-About-CampaignClosed"];
    }
    let none: array<String>;
    return none;
  }

  // A guest in a session plays by the host's rules: the host said them
  // (proto::Rules); its own tandem.ini's count when it hosts.
  public static func IsHostsRule(key: String) -> Bool {
    return TandemSettings.IsHostRule(key) && TandemSettings.IsGuest();
  }

  // The session's value of one of the host's rules, as tandem.ini writes it.
  // script logic: reads each rule from its native, one branch each; no rule.
  private static func HostsValue(key: String) -> String {
    if Equals(key, "enemy_scaling") {
      return TandemSettings.OnOff(TandemProgress.EnemyScaling());
    }
    if Equals(key, "enemy_scaling_health") {
      return FloatToStringPrec(TandemProgress.EnemyScalingHealth(), 2);
    }
    if Equals(key, "stealth_scaling") {
      return TandemSettings.OnOff(TandemProgress.StealthScaling());
    }
    if Equals(key, "stealth_scaling_detection") {
      return FloatToStringPrec(TandemProgress.StealthScalingDetection(), 2);
    }
    if Equals(key, "enemy_damage") {
      return FloatToStringPrec(TandemProgress.EnemyDamage(2), 2);
    }
    if Equals(key, "level_gap") {
      let gap = TandemFight.LevelGap();
      return gap > 0 ? s"\(gap)" : "off";
    }
    return TandemSettings.OnOff(TandemFight.FriendlyFire());
  }

  private static func OnOff(on: Bool) -> String {
    return on ? "on" : "off";
  }

  // A guest's status line: the host's rules, read only ("Host's rules: enemy
  // health x1.6, enemy damage x1.0, detection x1.2, level gap 8, friendly
  // fire off").
  public static func HostRulesLine(english: Bool) -> String {
    let gap = TandemSettings.Value("level_gap");
    let line = TandemText.FE(english, "Rule-EnemyHealth", TandemSettings.Number("enemy_scaling_health", TandemSettings.Value("enemy_scaling_health")));
    line += ", " + TandemText.FE(english, "Rule-EnemyDamage", TandemSettings.Number("enemy_damage", TandemSettings.Value("enemy_damage")));
    line += ", " + TandemText.FE(english, "Rule-Detection", TandemSettings.Number("stealth_scaling_detection", TandemSettings.Value("stealth_scaling_detection")));
    line += ", " + TandemText.FE(english, "Rule-LevelGap", Equals(gap, "off") ? TandemText.T(english, "Settings-NoLimit") : gap);
    line += ", " + TandemText.FE(english, "Rule-FriendlyFire", TandemText.T(english, TandemFight.FriendlyFire() ? "Common-On" : "Common-Off"));
    return TandemText.FE(english, "Status-HostRules", line);
  }

  // The key that turns a multiplier on or off ("" none).
  private static func SwitchOf(key: String) -> String {
    if Equals(key, "enemy_scaling_health") {
      return "enemy_scaling";
    }
    return Equals(key, "stealth_scaling_detection") ? "stealth_scaling" : "";
  }

  // The row's value: tandem.ini's, or the host's in its session; "off" when
  // its switch is, whatever value it would have.
  public static func Value(key: String) -> String {
    let toggle = TandemSettings.SwitchOf(key);
    if StrLen(toggle) > 0 && Equals(TandemSettings.Raw(toggle), "off") {
      return "off";
    }
    return TandemSettings.Raw(key);
  }

  // One key's value as it stands: the host's in its session, else ours.
  private static func Raw(key: String) -> String {
    return TandemSettings.IsHostsRule(key) ? TandemSettings.HostsValue(key) : TandemNative.Setting(key);
  }

  // Which of core's multipliers a row is (TandemCoopRules.Times), -1 none.
  private static func Which(key: String) -> Int32 {
    let keys = ["enemy_scaling_health", "stealth_scaling_detection", "enemy_damage"];
    return ArrayFindFirst(keys, key);
  }

  // A multiplier for this many players.
  private static func Times(key: String, value: String, players: Int32) -> String {
    let on = NotEquals(value, "off");
    return TandemCoopRules.Times(TandemSettings.Which(key), on, on ? StringToFloat(value) : 0.0, players);
  }

  private static func IsTimes(key: String) -> Bool {
    return TandemSettings.Which(key) >= 0;
  }

  // Shown as a number: a multiplier, a number of levels; or a value that is
  // none of a row's choices (tandem.ini edited by hand), as written.
  private static func IsNumber(key: String, value: String) -> Bool {
    if Equals(value, "off") && Equals(key, "level_gap") {
      return false;
    }
    let values = TandemSettings.Choices(key);
    return TandemSettings.Kind(key) == 3 || !ArrayContains(values, value);
  }

  // A choice's text key (one of the row's: IsNumber).
  private static func ChoiceText(key: String, value: String) -> String {
    if Equals(key, "level_gap") {
      return "Settings-NoLimit";
    }
    let values = TandemSettings.Choices(key);
    let texts = TandemSettings.ChoiceTexts(key);
    let i = ArrayFindFirst(values, value);
    return texts[Max(i, 0)];
  }

  // A number as the page writes it: a multiplier for two players, else as
  // it is.
  private static func Number(key: String, value: String) -> String {
    return TandemSettings.IsTimes(key) ? TandemSettings.Times(key, value, 2) : value;
  }

  // A value in words.
  private static func Shown(key: String, value: String) -> String {
    if TandemSettings.IsNumber(key, value) {
      return TandemSettings.Number(key, value);
    }
    return TandemText.Get(TandemSettings.ChoiceText(key, value));
  }

  // What the value is, in words.
  public static func ValueText(key: String) -> String {
    let value = TandemSettings.Value(key);
    if TandemSettings.Kind(key) == 2 {
      return StrLen(value) == 0 ? TandemText.Get("Settings-NotSet") : value;
    }
    return TandemSettings.Shown(key, value);
  }

  // The settings page's first line: what its numbers multiply, the game's
  // own difficulty (the host's, for everyone), named once a game is loaded.
  public static func OnTopLine(difficulty: String) -> String {
    return StrLen(difficulty) > 0 ? TandemText.F("Settings-OnTopOf", difficulty) : TandemText.Get("Settings-OnTop");
  }

  // The game's own difficulty now, in the game's own word.
  // script logic: the game's four names, one branch each (as its character
  // summary shows them); no rule.
  public static func GameDifficulty(game: GameInstance) -> String {
    switch GameInstance.GetStatsDataSystem(game).GetDifficulty() {
      case gameDifficulty.Story:
        return GetLocalizedText("LocKey#52792");
      case gameDifficulty.Easy:
        return GetLocalizedText("LocKey#52791");
      case gameDifficulty.Hard:
        return GetLocalizedText("LocKey#52790");
      case gameDifficulty.VeryHard:
        return GetLocalizedText("LocKey#52789");
      default:
        return "";
    }
  }

  // The row: "Name: V", on one line (a long typed value is cut, the
  // description shows it whole). When a change takes effect is the
  // description's (Note), where the game's own settings say it.
  public static func Label(key: String) -> String {
    if TandemSettings.IndexOf(key) < 0 {
      return key;
    }
    let value = TandemSettings.ValueText(key);
    if StrLen(value) > 18 {
      value = StrLeft(value, 17) + "…";
    }
    return TandemText.F("Settings-Item", TandemSettings.Title(key), value);
  }

  // Under the description: what is recommended (the value it has, or which),
  // or when a change takes effect if not at once ("" neither).
  public static func Note(key: String, inSession: Bool) -> String {
    let i = TandemSettings.IndexOf(key);
    if i < 0 {
      return "";
    }
    let best = TandemSettings.Recommended();
    let good = best[i];
    if StrLen(good) > 0 {
      let shown = TandemSettings.Shown(key, good);
      return Equals(TandemSettings.ValueText(key), shown) ? TandemText.Get("Settings-Recommended") : TandemText.F("Settings-RecommendedIs", shown);
    }
    let whens = TandemSettings.Whens();
    let when = whens[i];
    if when == 2 {
      return TandemText.Get("Settings-AfterRestart");
    }
    if when == 1 && inSession {
      return TandemText.Get("Settings-NextSession");
    }
    return "";
  }

  // Each array in a local before it is indexed: a String read straight from
  // a returned array (Labels()[i]) came out empty in game, so every row
  // showed ": V" (2026-11-20; tools/menu-check.py refuses it).
  public static func Title(key: String) -> String {
    let i = TandemSettings.IndexOf(key);
    let labels = TandemSettings.Labels();
    return i < 0 ? key : TandemText.Get(labels[i]);
  }

  // What its value makes of the game, then what the row is; a typed value
  // the row cut, whole after it.
  public static func About(key: String) -> String {
    let i = TandemSettings.IndexOf(key);
    let abouts = TandemSettings.Abouts();
    if i < 0 {
      return "";
    }
    let about = TandemText.Get(abouts[i]);
    let choices = TandemSettings.ChoiceAbouts(key);
    if ArraySize(choices) > 0 {
      let values = TandemSettings.Choices(key);
      let at = ArrayFindFirst(values, TandemSettings.Value(key));
      about = at < 0 ? about : TandemText.Get(choices[at]) + "\n" + about;
    }
    if TandemSettings.IsTimes(key) {
      let now = TandemSettings.Value(key);
      about = TandemText.F(Equals(key, "enemy_damage") ? "Settings-NowEach" : "Settings-Now", TandemSettings.Times(key, now, 2), TandemSettings.Times(key, now, 3)) + "\n" + about;
    }
    let value = TandemSettings.ValueText(key);
    if TandemSettings.Kind(key) == 2 && StrLen(value) > 18 {
      about += "\n" + value;
    }
    return about;
  }

  // What a typed setting's popup says: the name its rules, the others
  // "type the new value".
  public static func Prompt(key: String) -> String {
    return TandemText.Get(Equals(key, "name") ? "Name-Ask" : "Settings-Type");
  }

  // Why a typed value was refused, in words.
  public static func Refusal(key: String, value: String) -> String {
    return TandemText.F(Equals(key, "name") ? "Name-Invalid" : "Settings-Invalid", value);
  }

  // A row's value one step up or down, as tandem.ini writes it (a
  // multiplier: its next tenth; the others: their next choice).
  // round: past the last, the first again (a click); else it stays.
  public static func Step(key: String, up: Bool, round: Bool) -> String {
    let value = TandemSettings.Value(key);
    if TandemSettings.IsTimes(key) {
      return TandemCoopRules.TimesStep(TandemSettings.Which(key), NotEquals(value, "off"), StringToFloat(TandemNative.Setting(key)), up, round);
    }
    let values = TandemSettings.Choices(key);
    let i = ArrayFindFirst(values, value);
    if i < 0 {
      // Written by hand: the first.
      return values[0];
    }
    return values[TandemCoopRules.ChoiceStep(i, ArraySize(values), up, round)];
  }

  // Change it and save it (false: not a value of it; the plugin logs why).
  // A guest in a session leaves the host's rules alone: they are the host's.
  public static func Set(key: String, value: String) -> Bool {
    if TandemSettings.IsHostsRule(key) {
      TandemNative.Log(s"coop: setting \(key) refused: the host's rule while we are its guest");
      return false;
    }
    let done = StrLen(TandemSettings.SwitchOf(key)) > 0 ? TandemSettings.SetSwitched(key, value) : TandemNative.SetSetting(key, value);
    TandemNative.Log(s"coop: setting \(key) \(done ? "changed" : "refused")");
    return done;
  }

  // A multiplier with a switch: x1.0 turns it off (its value left in tandem.ini),
  // any other on.
  private static func SetSwitched(key: String, value: String) -> Bool {
    let toggle = TandemSettings.SwitchOf(key);
    if Equals(value, "off") {
      return TandemNative.SetSetting(toggle, "off");
    }
    return TandemNative.SetSetting(key, value) && TandemNative.SetSetting(toggle, "on");
  }

  // ---- what the scripts apply themselves, read as they need it ----

  // Off: no marker for the other players (Markers.reds).
  public static func Markers() -> Bool {
    return NotEquals(TandemNative.Setting("markers"), "off");
  }

  // The name over the other players (PartyHud.reds' nameplate, Markers.reds'
  // label): 0 near (to 12 m, gone at 20 m), 1 always (any distance, smaller
  // and fainter far away), 2 off. Read every frame.
  public static func NameplateMode() -> Int32 {
    let value = TandemNative.Setting("nameplates");
    if Equals(value, "always") {
      return 1;
    }
    return Equals(value, "off") ? 2 : 0;
  }

  // Off: no party list on the HUD (PartyHud.reds); the nameplates are
  // `nameplates`' own. Read every frame.
  public static func PartyHud() -> Bool {
    return NotEquals(TandemNative.Setting("party_hud"), "off");
  }

  // The least important notice shown (TandemText.Importance): 0 all, 1 no
  // news, 2 only what asks for an answer or went wrong.
  public static func NoticeLevel() -> Int32 {
    let value = TandemNative.Setting("notices");
    if Equals(value, "minimal") {
      return 2;
    }
    return Equals(value, "important") ? 1 : 0;
  }

  // coop settings | coop set KEY VALUE | coop name [reset] (tools/game.sh
  // cmd). True: it was one.
  public static func Command(command: String) -> Bool {
    if Equals(command, "coop name") || Equals(command, "coop name reset") {
      if Equals(command, "coop name reset") {
        TandemNative.NameAsked(false);
      }
      TandemNative.Log(s"coop: name \"\(TandemNative.Setting("name"))\", the co-op menu asks for one: \(TandemNative.NameToAsk() ? "yes" : "no")");
      return true;
    }
    if Equals(command, "coop settings") {
      let keys = TandemSettings.Keys();
      let others = TandemSettings.IniKeys();
      for other in others {
        ArrayPush(keys, other);
      }
      for key in keys {
        let value = TandemSettings.Value(key);
        if TandemSettings.IsHostsRule(key) {
          value += " (the host's)";
        }
        TandemNative.Log(s"coop: setting \(key) = \(value)");
      }
      return true;
    }
    if !StrBeginsWith(command, "coop set ") {
      return false;
    }
    let rest = StrAfterFirst(command, "coop set ");
    let key = StrContains(rest, " ") ? StrBeforeFirst(rest, " ") : rest;
    let value = StrContains(rest, " ") ? StrAfterFirst(rest, " ") : "";
    TandemSettings.Set(key, value);
    return true;
  }
}
