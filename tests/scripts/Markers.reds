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

  // A marker taken back whose registration comes late (the game's queue
  // dropped our taking it off): taken off again, not left over the partner.
  public static func TestALateMarkerIsTakenOff() -> Void {
    VmScene.Reset();
    TandemVmSet("GetMappinSystem", new VmPinQueue());
    TandemVmSetInt("unregistered", 0);
    TandemVmSetInt("mappins kept", 0);
    TandemVmSetInt("mappin late", 0);
    let markers = new TandemMarkers();
    markers.VmTakenBack(7ul, 10.0);
    markers.TakeOff(11.0);
    TandemVmEqualInt(TandemVmGetInt("unregistered"), 0, "not there: nothing to do");
    TandemVmSetInt("mappin late", 7);
    markers.TakeOff(12.0);
    TandemVmEqualInt(TandemVmGetInt("unregistered"), 1, "it came all the same: off again");
    markers.TakeOff(41.0);
    markers.TakeOff(42.0);
    TandemVmEqualInt(TandemVmGetInt("unregistered"), 1, "forgotten after 30 s");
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

@addMethod(TandemMarkers)
public func VmTakenBack(id: Uint64, at: Float) -> Void {
  let mappin: NewMappinID;
  mappin.value = id;
  ArrayPush(this.m_offIds, mappin);
  ArrayPush(this.m_offAt, at);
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
