// The co-op menu's settings pages (docs/architecture/coop-menu.md,
// "Settings"), kept to what a player decides. The first: how hard it is
// together (Difficulty, a preset of the three rows under it), friendly fire,
// when friends may join; the host's to set for everyone, so a guest in a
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
  // In the pages' order. kind: 0 on/off, 1 a choice, 2 typed. when: 0 at
  // once, 1 from the next session, 2 after a restart.
  public static func Keys() -> array<String> {
    return ["difficulty", "enemies", "stealth_scaling", "level_gap", "friendly_fire", "campaign", "name", "notices", "markers", "nameplates", "party_hud"];
  }

  private static func Labels() -> array<String> {
    return ["Settings-Difficulty", "Settings-Enemies", "Settings-Stealth", "Settings-WeakerVs", "Settings-FriendlyFire", "Settings-Campaign", "Settings-Name", "Settings-Notices", "Settings-Markers", "Settings-Nameplates", "Settings-PartyHud"];
  }

  // What each one does, shown beside the page for the row the cursor is on
  // (after what its value now does: ChoiceAbouts).
  private static func Abouts() -> array<String> {
    return ["Settings-About-Difficulty", "Settings-About-Enemies", "Settings-About-Stealth", "Settings-About-WeakerVs", "Settings-About-FriendlyFire", "Settings-About-Campaign", "Settings-About-Name", "Settings-About-Notices", "Settings-About-Markers", "Settings-About-Nameplates", "Settings-About-PartyHud"];
  }

  private static func Kinds() -> array<Int32> {
    return [1, 1, 1, 1, 0, 1, 2, 1, 0, 1, 0];
  }

  private static func Whens() -> array<Int32> {
    return [0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0];
  }

  // The value to leave alone ("": a matter of taste).
  private static func Recommended() -> array<String> {
    return ["normal", "tougher", "on", "8", "off", "open", "", "", "", "", ""];
  }

  // Rows that stand for several of tandem.ini's keys (core
  // tandem/difficulty.hpp): the file holds no key of theirs.
  public static func Mixed() -> array<String> {
    return ["difficulty", "enemies"];
  }

  // The host's rules (proto::Rules, sent to every game as they change):
  // each is a row, or a part of the Mixed ones. A guest in a session has no
  // row for them and changes none (they apply to the sessions it hosts).
  public static func HostRules() -> array<String> {
    return ["friendly_fire", "enemy_scaling", "enemy_scaling_health", "level_gap", "stealth_scaling"];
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
    return ["enemy_scaling", "enemy_scaling_health", "link", "pings", "recorder", "relay", "code", "direct", "story", "quest_freeze", "scene_privacy", "time_host", "race_car", "max_players", "lobby"];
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
    let mixed = TandemSettings.Mixed();
    return ArrayContains(rules, key) || ArrayContains(mixed, key);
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

  // A choice's values (tandem.ini's words, or a Mixed row's steps) and their
  // texts.
  // script logic: each row's list, one branch a row; no rule.
  private static func Choices(key: String) -> array<String> {
    if Equals(key, "notices") {
      return ["all", "important", "minimal"];
    }
    if Equals(key, "nameplates") {
      return ["near", "always", "off"];
    }
    if Equals(key, "difficulty") {
      return ["relaxed", "normal", "hard"];
    }
    if Equals(key, "enemies") {
      return ["solo", "little", "tougher", "much"];
    }
    if Equals(key, "stealth_scaling") {
      return ["on", "off"];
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
    if Equals(key, "difficulty") {
      return ["Settings-Difficulty-Relaxed", "Settings-Difficulty-Normal", "Settings-Difficulty-Hard"];
    }
    if Equals(key, "enemies") {
      return ["Settings-AsSolo", "Settings-Enemies-Little", "Settings-Enemies-Tougher", "Settings-Enemies-Much"];
    }
    if Equals(key, "stealth_scaling") {
      return ["Settings-Stealth-Harder", "Settings-AsSolo"];
    }
    if Equals(key, "level_gap") {
      return ["Settings-WeakerVs-Lot", "Settings-WeakerVs-Helped", "Settings-WeakerVs-Bit", "Settings-WeakerVs-Not"];
    }
    if Equals(key, "campaign") {
      return ["Settings-Campaign-Open", "Settings-Campaign-Invite", "Settings-Campaign-Closed"];
    }
    return ["Common-On", "Common-Off"];
  }

  // What each choice makes of the game, in the words of who plays it (none:
  // the row's own description says it all).
  private static func ChoiceAbouts(key: String) -> array<String> {
    if Equals(key, "difficulty") {
      return ["Settings-About-Relaxed", "Settings-About-Normal", "Settings-About-Hard"];
    }
    if Equals(key, "enemies") {
      return ["Settings-About-EnemiesSolo", "Settings-About-EnemiesLittle", "Settings-About-EnemiesTougher", "Settings-About-EnemiesMuch"];
    }
    if Equals(key, "stealth_scaling") {
      return ["Settings-About-StealthHarder", "Settings-About-StealthSolo"];
    }
    if Equals(key, "level_gap") {
      return ["Settings-About-WeakerVsLot", "Settings-About-WeakerVsHelped", "Settings-About-WeakerVsBit", "Settings-About-WeakerVsNot"];
    }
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
    if Equals(key, "level_gap") {
      let gap = TandemFight.LevelGap();
      return gap > 0 ? s"\(gap)" : "off";
    }
    return TandemSettings.OnOff(TandemFight.FriendlyFire());
  }

  private static func OnOff(on: Bool) -> String {
    return on ? "on" : "off";
  }

  // A guest's status line: the host's rules, read only ("Host's rules:
  // normal difficulty, friendly fire off"); a mix of the host's own, each
  // part of it.
  public static func HostRulesLine(english: Bool) -> String {
    let difficulty = TandemSettings.Value("difficulty");
    let line = TandemText.FE(english, "Rule-Difficulty", TandemText.T(english, TandemSettings.ChoiceText("difficulty", difficulty)));
    if Equals(difficulty, "custom") {
      line += ", " + TandemSettings.RulePart(english, "Rule-Enemies", "enemies");
      line += ", " + TandemSettings.RulePart(english, "Rule-Stealth", "stealth_scaling");
      line += ", " + TandemSettings.RulePart(english, "Rule-WeakerVs", "level_gap");
    }
    line += ", " + TandemText.FE(english, "Rule-FriendlyFire", TandemText.T(english, TandemFight.FriendlyFire() ? "Common-On" : "Common-Off"));
    return TandemText.FE(english, "Status-HostRules", line);
  }

  private static func RulePart(english: Bool, rule: String, key: String) -> String {
    return TandemText.FE(english, rule, TandemText.T(english, TandemSettings.ChoiceText(key, TandemSettings.Value(key))));
  }

  // The row's value: tandem.ini's, or the host's in its session; a Mixed
  // row's, from the rules it stands for (TandemCoopRules).
  // script logic: reads each rule's words as numbers for core's
  // difficulty::PresetOf and EnemiesOf, which decide.
  public static func Value(key: String) -> String {
    let words: array<String>;
    let at = -1;
    if Equals(key, "difficulty") {
      let gap = TandemSettings.Value("level_gap");
      at = TandemCoopRules.DifficultyOf(Equals(TandemSettings.Value("enemy_scaling"), "on"), StringToFloat(TandemSettings.Value("enemy_scaling_health")), Equals(TandemSettings.Value("stealth_scaling"), "on"), Equals(gap, "off") ? 0 : StringToInt(gap));
      words = TandemSettings.Choices(key);
    } else if Equals(key, "enemies") {
      at = TandemCoopRules.EnemiesOf(Equals(TandemSettings.Value("enemy_scaling"), "on"), StringToFloat(TandemSettings.Value("enemy_scaling_health")));
      words = TandemSettings.Choices(key);
    } else {
      return TandemSettings.IsHostsRule(key) ? TandemSettings.HostsValue(key) : TandemNative.Setting(key);
    }
    return at >= 0 && at < ArraySize(words) ? words[at] : "custom";
  }

  // A choice's text key; "custom" for a value that is none of its choices
  // (a mix, or tandem.ini edited by hand).
  private static func ChoiceText(key: String, value: String) -> String {
    let values = TandemSettings.Choices(key);
    let texts = TandemSettings.ChoiceTexts(key);
    let i = ArrayFindFirst(values, value);
    return i < 0 ? "Settings-Custom" : texts[i];
  }

  // What the value is, in words.
  public static func ValueText(key: String) -> String {
    let value = TandemSettings.Value(key);
    if TandemSettings.Kind(key) == 2 {
      return StrLen(value) == 0 ? TandemText.Get("Settings-NotSet") : value;
    }
    return TandemText.Get(TandemSettings.ChoiceText(key, value));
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
      return Equals(TandemSettings.Value(key), good) ? TandemText.Get("Settings-Recommended") : TandemText.F("Settings-RecommendedIs", TandemText.Get(TandemSettings.ChoiceText(key, good)));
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
      about = TandemText.Get(at < 0 ? "Settings-About-Custom" : choices[at]) + "\n" + about;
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

  // The next value of an on/off or a choice, as tandem.ini writes it.
  public static func Next(key: String) -> String {
    let values = TandemSettings.Choices(key);
    let i = ArrayFindFirst(values, TandemSettings.Value(key));
    if i >= 0 {
      return values[(i + 1) % ArraySize(values)];
    }
    // Of the player's own: back to the one recommended.
    let row = TandemSettings.IndexOf(key);
    let best = TandemSettings.Recommended();
    return row >= 0 && StrLen(best[row]) > 0 ? best[row] : values[0];
  }

  // Change it and save it (false: not a value of it; the plugin logs why).
  // A guest in a session leaves the host's rules alone: they are the host's.
  public static func Set(key: String, value: String) -> Bool {
    if TandemSettings.IsHostsRule(key) {
      TandemNative.Log(s"coop: setting \(key) refused: the host's rule while we are its guest");
      return false;
    }
    let mixed = TandemSettings.Mixed();
    let done = ArrayContains(mixed, key) ? TandemSettings.SetMixed(key, value) : TandemNative.SetSetting(key, value);
    TandemNative.Log(s"coop: setting \(key) \(done ? "changed" : "refused")");
    return done;
  }

  // A Mixed row's step: each key it stands for, saved.
  private static func SetMixed(row: String, value: String) -> Bool {
    let values = TandemSettings.Choices(row);
    let step = ArrayFindFirst(values, value);
    if step < 0 {
      return false;
    }
    let done = true;
    let keys = TandemSettings.HostRules();
    for key in keys {
      let part = Equals(row, "enemies") ? TandemCoopRules.EnemiesValue(step, key) : TandemCoopRules.DifficultyValue(step, key);
      if StrLen(part) > 0 && !TandemNative.SetSetting(key, part) {
        done = false;
      }
    }
    return done;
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
