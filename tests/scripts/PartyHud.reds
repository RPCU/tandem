// scripts/tandem/PartyHud.reds outside the game: where a partner's
// nameplate hangs.

public class TandemVmTestPartyHud {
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

  // What the entry (and the sign over its head) says of a partner nothing
  // comes from (presence::Status::Silent).
  public static func TestASilentPartnerIsSaid() -> Void {
    TandemVmEqualStr(TandemPartyHud.StateText(7, 0, -1.0, true), "Waiting for signal...", "silent");
    TandemVmEqualStr(TandemPartyHud.StateText(0, 0, -1.0, true), "", "up: nothing");
    TandemVmEqualStr(TandemPartyHud.StateText(8, 0, -1.0, true), "Loading", "behind a loading screen");
  }

  // A car whose UI slots have no marker slot had all its components copied
  // and walked every frame: once per car, once a second while none is found.
  public static func TestACarsMarkerSlotIsLookedForOnce() -> Void {
    VmScene.Reset();
    TandemVmSetInt("carWalks", 0);
    let entry = new TandemPartyEntry();
    let car = new VmSlottedCar();
    TandemVmPlace(car, EntityID.FromHash(9400ul), new Vector4(5.0, 5.0, 0.0, 1.0), 0.0);
    TandemPartyHud.CarSlots(entry, car, 10.0);
    TandemPartyHud.CarSlots(entry, car, 10.02);
    TandemPartyHud.CarSlots(entry, car, 10.5);
    TandemVmEqualInt(TandemVmGetInt("carWalks"), 1, "one walk while it sits there");
    TandemPartyHud.CarSlots(entry, car, 11.1);
    TandemVmEqualInt(TandemVmGetInt("carWalks"), 2, "none found: again a second later");
    let other = new VmSlottedCar();
    TandemVmPlace(other, EntityID.FromHash(9401ul), new Vector4(9.0, 5.0, 0.0, 1.0), 0.0);
    TandemPartyHud.CarSlots(entry, other, 11.2);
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

  // The left of the picture, where the party list stands: in front of us and
  // behind us alike.
  public static func TestTheLeftOfThePicture() -> Void {
    let hud = new TandemPartyHud();
    TandemVmAssert(!hud.OnTheLeft(new Vector4(-5.0, 9.0, 0.0, 1.0)), "no camera yet: nowhere");
    // At (100, 50), looking north (+Y), its right east (+X).
    hud.VmLook(new Vector4(100.0, 50.0, 2.0, 1.0), new Vector4(1.0, 0.0, 0.0, 0.0));
    TandemVmAssert(hud.OnTheLeft(new Vector4(80.0, 60.0, 2.0, 1.0)), "ahead to the left");
    TandemVmAssert(hud.OnTheLeft(new Vector4(90.0, 20.0, 2.0, 1.0)), "behind to the left");
    TandemVmAssert(!hud.OnTheLeft(new Vector4(120.0, 60.0, 9.0, 1.0)), "to the right");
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

@addMethod(TandemPartyHud)
public func VmLook(eye: Vector4, right: Vector4) -> Void {
  this.m_eye = eye;
  this.m_eyeRight = right;
  this.m_eyeHalf = 0.445;
}
