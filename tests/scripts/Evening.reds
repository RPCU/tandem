// The evening's sum said at home (scripts/tandem/Evening.reds): what grew, and
// nothing when nothing did.

public class TandemVmTestEvening {
  private static func V(level: Int32, cred: Int32, money: Int32, quests: Int32) -> ref<TandemEvening> {
    let v = new TandemEvening();
    v.level = level;
    v.cred = cred;
    v.money = money;
    v.quests = quests;
    return v;
  }

  public static func TestWhatGrew() -> Void {
    let before = TandemVmTestEvening.V(21, 30, 500, 1);
    let now = TandemVmTestEvening.V(23, 32, 14800, 3);
    now.items = 5;
    TandemVmEqualStr(now.Words(before, "Rook", true), "Your time with Rook: level 21 > 23, street cred 30 > 32, +14300 eddies, new items: 5, quests done: 2", "all of it");
    now = TandemVmTestEvening.V(21, 31, 20, 1);
    TandemVmEqualStr(now.Words(before, "", true), "Your time with a partner: street cred 30 > 31", "eddies spent are no news, a host with no name");
  }

  public static func TestNothingGrewSaysNothing() -> Void {
    VmScene.Reset();
    TandemVmSetStr("notice", "");
    let before = TandemVmTestEvening.V(21, 30, 500, 1);
    TandemVmTestEvening.V(21, 30, 500, 1).Say(GetGameInstance(), before, "Rook");
    TandemVmEqualStr(TandemVmGetStr("notice"), "", "nothing");
    TandemVmTestEvening.V(22, 30, 500, 1).Say(GetGameInstance(), before, "Rook");
    TandemVmEqualStr(TandemVmGetStr("notice"), "Evening-Sum: Your time with Rook: level 21 > 22", "one level");
  }
}
