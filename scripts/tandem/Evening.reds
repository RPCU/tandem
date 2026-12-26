// What a session as a guest earned, said once at home (docs/architecture/
// progression.md, "What the player sees"): our V as its own save loaded,
// before anything is given back, against the V it is after the trip home.
// Read of the V itself, not of the record: what the player is told is what
// their V has.

public class TandemEvening {
  public let level: Int32;
  public let cred: Int32;
  public let money: Int32;
  public let quests: Int32;
  // Unique items the trip home gave (its first round's list).
  public let items: Int32;

  // Our V now. `items`: counted by the giving, not read.
  public static func Read(player: ref<PlayerPuppet>) -> ref<TandemEvening> {
    let now = new TandemEvening();
    if !IsDefined(player) {
      return now;
    }
    let data = PlayerDevelopmentSystem.GetData(player);
    if IsDefined(data) {
      now.level = data.GetProficiencyLevel(gamedataProficiencyType.Level);
      now.cred = data.GetProficiencyLevel(gamedataProficiencyType.StreetCred);
    }
    now.money = GameInstance.GetTransactionSystem(player.GetGame()).GetItemQuantity(player, MarketSystem.Money());
    let done = TandemStory.CarryDone();
    for entry in done {
      now.quests += entry.completed ? 1 : 0;
    }
    return now;
  }

  // The unique items the giving's list has to give (HostWorldNatives.reds
  // FixItem*): a stack (ammunition, parts) is no find to tell of.
  public static func NewItems() -> Int32 {
    let count = 0;
    let i = 0;
    while i < TandemWorldOverlay.FixItemCount() {
      count += TandemWorldOverlay.FixItemSeed(i) != 0u && TandemWorldOverlay.FixItemQuantity(i) > 0 ? 1 : 0;
      i += 1;
    }
    return count;
  }

  // "With Rook: level 21 > 23, 14300 eddies, new items: 5", from `before` to
  // us; "" when nothing grew (eddies spent are no news).
  public func Words(before: ref<TandemEvening>, host: String, english: Bool) -> String {
    let parts: array<String>;
    if this.level > before.level {
      ArrayPush(parts, TandemText.FE(english, "Evening-Level", s"\(before.level)", s"\(this.level)"));
    }
    if this.cred > before.cred {
      ArrayPush(parts, TandemText.FE(english, "Evening-Cred", s"\(before.cred)", s"\(this.cred)"));
    }
    if this.money > before.money {
      ArrayPush(parts, TandemText.FE(english, "Evening-Money", s"\(this.money - before.money)"));
    }
    if this.items > 0 {
      ArrayPush(parts, TandemText.FE(english, "Evening-Items", s"\(this.items)"));
    }
    if this.quests > before.quests {
      ArrayPush(parts, TandemText.FE(english, "Evening-Quests", s"\(this.quests - before.quests)"));
    }
    return TandemEvening.Joined(parts, StrLen(host) > 0 ? host : TandemText.T(english, "Done-SomeHost"), english);
  }

  private static func Joined(parts: array<String>, host: String, english: Bool) -> String {
    let text = "";
    for part in parts {
      text += StrLen(text) > 0 ? s", \(part)" : part;
    }
    return StrLen(text) > 0 ? TandemText.FE(english, "Evening-Sum", host, text) : "";
  }

  public func Say(game: GameInstance, before: ref<TandemEvening>, host: String) -> Void {
    let text = this.Words(before, host, false);
    if StrLen(text) > 0 {
      TandemText.Say(game, SimpleMessageType.Neutral, 10.0, "Evening-Sum", text, this.Words(before, host, true));
    }
  }
}
