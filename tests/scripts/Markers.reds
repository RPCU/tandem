// scripts/tandem/Markers.reds outside the game: the distance a label shows,
// read from its text.

public class TandemVmTestMarkers {
  // The last number: a name may hold digits ("Victor (2)  7M" read as 2 m,
  // pair-marker-distance 2026-11-29).
  public static func TestParseMetresTakesTheLastNumber() -> Void {
    TandemVmEqualInt(RoundF(TandemMarkers.ParseMetres("Victor (2)  7M")), 7, "a name's digit before the distance");
    TandemVmEqualInt(RoundF(TandemMarkers.ParseMetres("124 m")), 124, "metres");
    TandemVmEqualInt(RoundF(TandemMarkers.ParseMetres("Alan 1.2KM")), 1200, "kilometres");
    TandemVmEqualInt(RoundF(TandemMarkers.ParseMetres("Alan")), -1, "no number");
  }

  // The world label's distance line is ours once it held a mark of ours: the
  // engine writes that line every frame outside OnUpdate, and showed its raw
  // format over a partner standing still (optics, 2026-12-23).
  public static func TestALabelOfOursIsNeverTheGamesToWrite() -> Void {
    let label = new VmQuestLabel();
    TandemVmSetStr("label", "");
    TandemVmSetInt("refs", 1);
    label.TandemTakeText();
    // The widget has no name line of its own (default_mappin).
    TandemVmSetInt("refs", 0);
    label.TandemWrite(0u, "Nova", true);
    TandemVmEqualStr(TandemVmGetStr("label"), "Nova  24M", "the name before the distance");
    // The pool hands the controller to another mark: written by us still.
    label.TandemWrite(0u, "", false);
    TandemVmEqualStr(TandemVmGetStr("label"), "24M", "another mark: its distance");
    // A controller that never held a mark of ours stays the game's.
    TandemVmSetStr("label", "");
    let theirs = new VmQuestLabel();
    theirs.TandemWrite(0u, "", false);
    TandemVmEqualStr(TandemVmGetStr("label"), "", "not ours: not written");
  }
}

public class VmQuestLabel extends QuestMappinController {
  public func GetDistanceToPlayer() -> Float {
    return 24.0;
  }

  public func ShouldShowDistance() -> Bool {
    return true;
  }
}

// The widget references (no script field tells two apart: all valid or none).
public abstract class VmStubsMarkers {
  public static func inkWidgetRef_IsValid(self: inkWidgetRef) -> Bool {
    return TandemVmGetInt("refs") != 0;
  }

  public static func inkWidgetRef_SetVisible(self: inkWidgetRef, visible: Bool) -> Void {}

  public static func inkTextRef_SetText(self: inkTextRef, displayText: String, opt textParams: ref<inkTextParams>) -> Void {
    TandemVmSetStr("label", displayText);
  }

  public static func TandemPresence_RoundedMetres(distance: Float) -> Int32 {
    return RoundF(distance);
  }
}
