// scripts/tandem/PartyHud.reds outside the game: where a partner's
// nameplate hangs.

@addMethod(TandemDialogue)
public func VmTestHold(on: Bool) -> Void {
  this.m_holds = on;
}

// The story system with a dialogue of its own (the VM starts none).
@addMethod(TandemStorySystem)
public func VmTestGiveDialogue(dialogue: ref<TandemDialogue>) -> Void {
  this.m_dialogue = dialogue;
}

@addMethod(TandemPartyHud)
public func VmTestDoing(entry: ref<TandemPartyEntry>, status: Int32, flags: Int32, abilities: Int32) -> String {
  return this.SayDoing(entry, TandemPartyHud.DoingKey(status, flags, abilities));
}

// Each time all our English texts are built.
@wrapMethod(TandemTextEnglish)
protected func DefineTexts() -> Void {
  TandemVmSetInt("textsBuilt", TandemVmGetInt("textsBuilt") + 1);
  wrappedMethod();
}

@addMethod(TandemPartyHud)
public func VmTestChoices() -> Bool {
  this.m_game = GetGameInstance();
  return this.Choices();
}

// The HUD layer's window, by the names of the widgets on it.
public class VmHudWindow extends inkVirtualWindow {
  public let vmNames: array<CName>;

  public func GetWidgetByPathName(path: CName) -> wref<inkWidget> {
    return ArrayContains(this.vmNames, path) ? this : null;
  }

  public func RemoveChildByName(name: CName) -> Void {
    let i = ArrayFindFirst(this.vmNames, name);
    if i >= 0 {
      ArrayErase(this.vmNames, i);
    }
  }
}

public class VmHudLayer extends inkLayerWrapper {
  public func GetVirtualWindow() -> ref<inkVirtualWindow> {
    return TandemVmGet("hudWindow") as VmHudWindow;
  }

  public func GetGameControllers() -> array<ref<inkGameController>> {
    let all: array<ref<inkGameController>>;
    let phone = TandemVmGet("hudPhone") as NewHudPhoneGameController;
    if IsDefined(phone) {
      ArrayPush(all, phone);
    }
    return all;
  }
}

public class VmInk extends inkSystem {
  public func GetLayer(name: CName) -> ref<inkLayerWrapper> {
    return TandemVmGet("hudLayer") as VmHudLayer;
  }
}

public class TandemVmTestPartyHud {
  // A save loaded in a session ends no script of the world before: its list, its
  // plates, "NAME paused the game" and a race's times stayed drawn beside ours.
  public static func TestTheWorldBeforesWidgetsGo() -> Void {
    VmScene.Reset();
    let window = new VmHudWindow();
    window.vmNames = [n"tandem_party", n"the_games_own", n"tandem_nameplates", n"tandem_paused_by", n"tandem_paused_by"];
    TandemVmSet("hudWindow", window);
    TandemVmSet("hudLayer", new VmHudLayer());
    TandemVmSet("GetInkSystem", new VmInk());
    let hud = new TandemPartyHud();
    hud.Start(GetGameInstance());
    TandemVmEqualInt(ArraySize(window.vmNames), 1, "ours gone");
    TandemVmEqualStr(NameToString(window.vmNames[0]), "the_games_own", "the game's left");
    TandemVmSet("GetInkSystem", null);
  }

  // A hub of ours the choice widget holds (a host's on a guest, a call's
  // choices) is not on the game's board: the list yields to it all the same
  // (hud-layout, 2026-12-24: the hub on screen, the list full beside it).
  public static func TestAHubOfOursMakesTheListCompact() -> Void {
    VmScene.Reset();
    let story = new TandemStorySystem();
    TandemVmSet("system:TandemStorySystem", story);
    let dialogue = new TandemDialogue();
    story.VmTestGiveDialogue(dialogue);
    let hud = new TandemPartyHud();
    dialogue.VmTestHold(false);
    TandemVmAssert(!hud.VmTestChoices(), "none up");
    dialogue.VmTestHold(true);
    TandemVmAssert(hud.VmTestChoices(), "ours up");
    dialogue.VmTestHold(false);
    TandemVmAssert(!hud.VmTestChoices(), "gone again");
    TandemVmSet("system:TandemStorySystem", null);
  }

  // On foot: over the head (core's PlatePoint). Seated with the car's marker slot read:
  // on that slot, the car's roof, where our marker hangs; 2 m above a
  // seated body's origin stood a metre over the roof, at the road's
  // vanishing point behind a chase camera (ride-4, gunfight, 2026-12-23).
  // A car without the slot: as standing.
  public static func TestASeatedPartnersPlateHangsOnItsCar() -> Void {
    let above = new Vector4(10.0, 20.0, 3.5, 1.0);
    let roof = new Vector4(10.3, 19.8, 1.9, 0.0);
    let standing = TandemPartyHud.PlateHead(above, false, roof);
    TandemVmAssert(standing.X == 10.0 && standing.Y == 20.0 && standing.Z == 3.5 && standing.W == 1.0, "on foot: over the head");
    let seated = TandemPartyHud.PlateHead(above, true, roof);
    TandemVmAssert(seated.X == 10.3 && seated.Y == 19.8 && seated.Z == 1.9, "seated: on the car's marker slot");
    TandemVmAssert(seated.W == 1.0, "a point, not a direction");
    TandemVmAssert(seated.Z < standing.Z - 1.0, "no longer a metre over the roof");
    TandemVmEqualStr(NameToString(TandemPartyHud.CarSlot()), "vehMappin", "the slot the game hangs a car's marker on");
  }

  // `test query hud game`: a widget that is not there is hidden, by name
  // (hud-layout counts what is shown).
  public static func TestAWidgetNotThereIsHidden() -> Void {
    TandemVmEqualStr(TandemPartyHud.GameWidget("boss", null), "boss hidden", "no widget");
  }

  // (test query nameplate car) 100 px a metre: the plate 0.5 m aside and
  // 1.8 m over the car's place on the ground.
  public static func TestAPlateIsMeasuredFromItsCar() -> Void {
    TandemVmEqualStr(TandemPartyHud.OverText(0.525, 0.42, 0.5, 0.6, 0.5, 2000.0, 1000.0), "0.50 m beside and 1.80 m over its car, 100 px a metre", "beside and over");
    TandemVmEqualStr(TandemPartyHud.OverText(0.5, 0.5, 0.5, 0.5, 0.5, 2000.0, 1000.0), "its car too far to measure", "no height to measure by");
  }

  // What the entry (and the sign over its head) says of a partner nothing
  // comes from (presence::Status::Silent).
  public static func TestASilentPartnerIsSaid() -> Void {
    TandemVmEqualStr(TandemPartyHud.StateText(7, 0, -1.0, true), "Waiting for signal...", "silent");
    TandemVmEqualStr(TandemPartyHud.StateText(0, 0, -1.0, true), "", "up: nothing");
    TandemVmEqualStr(TandemPartyHud.StateText(8, 0, -1.0, true), "Loading", "behind a loading screen");
  }

  // What an up partner does: its scan (which slows us with it) before its
  // fight; nothing while its state already says why it does not play.
  public static func TestAPartnersScanAndFightAreSaid() -> Void {
    TandemVmEqualStr(TandemPartyHud.DoingKey(0, 0, 0), "", "walking about: nothing");
    TandemVmEqualStr(TandemPartyHud.DoingKey(0, 4, 0), "Party-Combat", "seen by an enemy");
    TandemVmEqualStr(TandemPartyHud.DoingKey(0, 16, 0), "Party-Noticed", "a guard turns to it");
    TandemVmEqualStr(TandemPartyHud.DoingKey(0, 20, 0), "Party-Combat", "found: no longer only noticed");
    TandemVmEqualStr(TandemPartyHud.DoingKey(1, 16, 0), "", "down: Down alone");
    TandemVmEqualStr(TandemPartyHud.DoingKey(0, 4, 8), "Party-Scanning", "a scan in the fight");
    TandemVmEqualStr(TandemPartyHud.DoingKey(0, 4, 1), "Party-Combat", "a Sandevistan is no scan");
    TandemVmEqualStr(TandemPartyHud.DoingKey(1, 4, 8), "", "down: Down alone");
    TandemVmEqualStr(TandemPartyHud.DoingKey(5, 4, 0), "", "in a menu: that alone");
  }

  // A partner's fight goes on for minutes: its line is read as it begins, not
  // on every tick (the English one builds all our texts).
  public static func TestAFightIsReadOnce() -> Void {
    let hud = new TandemPartyHud();
    let entry = new TandemPartyEntry();
    TandemVmSetInt("textsBuilt", 0);
    let i = 0;
    while i < 30 {
      TandemVmEqualStr(hud.VmTestDoing(entry, 0, 4, 0), "In combat", "the line shown");
      i += 1;
    }
    TandemVmAssert(TandemVmGetInt("textsBuilt") <= 2, s"our texts built \(TandemVmGetInt("textsBuilt")) times in 30 ticks");
    TandemVmEqualStr(hud.VmTestDoing(entry, 0, 0, 0), "", "over");
    TandemVmEqualStr(hud.VmTestDoing(entry, 0, 4, 8), "Scanning", "another");
  }

  // A car whose UI slots have no marker slot had all its components copied
  // and walked every frame: once per car, once a second while none is found.
  public static func TestACarsMarkerSlotIsLookedForOnce() -> Void {
    VmScene.Reset();
    TandemVmSetInt("carWalks", 0);
    let entry = new TandemPartyEntry();
    let car = new VmSlottedCar();
    TandemVmPlace(car, EntityID.FromHash(9400ul), new Vector4(5.0, 5.0, 0.0, 1.0), 0.0);
    let slots1 = TandemPartyHud.CarSlots(entry, car, 10.0);
    let slots2 = TandemPartyHud.CarSlots(entry, car, 10.02);
    let slots3 = TandemPartyHud.CarSlots(entry, car, 10.5);
    TandemVmEqualInt(TandemVmGetInt("carWalks"), 1, "one walk while it sits there");
    let slots4 = TandemPartyHud.CarSlots(entry, car, 11.1);
    TandemVmEqualInt(TandemVmGetInt("carWalks"), 2, "none found: again a second later");
    let other = new VmSlottedCar();
    TandemVmPlace(other, EntityID.FromHash(9401ul), new Vector4(9.0, 5.0, 0.0, 1.0), 0.0);
    let slots5 = TandemPartyHud.CarSlots(entry, other, 11.2);
    TandemVmEqualInt(TandemVmGetInt("carWalks"), 3, "another car: at once");
  }

  // The nameplate's line near a side: moved inwards, never out of the frame.
  public static func TestANameplateStaysInTheFrame() -> Void {
    TandemVmAssert(TandemPlateAnchor.Inside(1900.0, 200.0, 3840.0) == 1900.0, "in the open: over the head");
    TandemVmAssert(TandemPlateAnchor.Inside(3800.0, 200.0, 3840.0) == 3640.0, "at the right side: inwards");
    TandemVmAssert(TandemPlateAnchor.Inside(-20.0, 200.0, 3840.0) == 200.0, "at the left side: inwards");
    TandemVmAssert(TandemPlateAnchor.Inside(1270.0, 100.0, 1280.0) == 1180.0, "at 720p, in the window's pixels");
    TandemVmAssert(TandemPlateAnchor.Inside(100.0, 900.0, 1280.0) == 640.0, "wider than the frame: its middle");
    TandemVmAssert(TandemPlateAnchor.Inside(3800.0, 200.0, 0.0) == 3800.0, "the frame not known: as it is");
  }

  // The world label's name: asked of core with where the mark falls, and with
  // the game's word that an edge holds it.
  public static func TestAHeldLabelHasNoName() -> Void {
    let hud = new TandemPartyHud();
    TandemVmSetStr("labelNamed", "");
    TandemVmAssert(!hud.LabelNamedAt(new Vector4(0.0, 0.0, 0.0, 1.0), true, "Rook  25M", true), "held: the distance alone");
    TandemVmAssert(hud.LabelNamedAt(new Vector4(0.0, 0.0, 0.0, 1.0), false, "Rook  25M", false), "in the open");
    TandemVmEqualStr(TandemVmGetStr("labelNamed"), "Rook  25M at -1", "no camera yet: its place not known");
  }

  // Markers off: a partner in a car nearby keeps its nameplate (no roof
  // marker names it); in our own car, none.
  public static func TestMarkersOffKeepsASeatedPartnersName() -> Void {
    TandemVmAssert(TandemPartyHud.CarHides(true, false, true, 8.0), "the roof marker names it");
    TandemVmAssert(!TandemPartyHud.CarHides(true, false, false, 8.0), "no marker: its nameplate");
    TandemVmAssert(TandemPartyHud.CarHides(true, true, false, 3.0), "beside us in our car");
    TandemVmAssert(!TandemPartyHud.CarHides(false, false, true, 3.0), "on foot");
  }
}

// A car that counts how often its components are read (it has none).
public class VmSlottedCar extends VmCar {
  public func GetUISlotComponent() -> ref<SlotComponent> {
    return null;
  }

  public func GetComponents() -> array<ref<IComponent>> {
    TandemVmSetInt("carWalks", TandemVmGetInt("carWalks") + 1);
    return [];
  }
}

// core/src/presence.cpp SeatedPlateHidden (kNameplateGone 20).
public abstract class VmStubsPartyHud {
  public static func TandemPresence_LabelNamed(held: Bool, x: Float, text: String, aspect: Float, named: Bool) -> Bool {
    TandemVmSetStr("labelNamed", s"\(text) at \(RoundF(x))");
    return !held;
  }

  public static func TandemPresence_SeatedPlateHidden(seated: Bool, inOurCar: Bool, distance: Float) -> Bool {
    return seated && (inOurCar || distance < 20.0);
  }
}
