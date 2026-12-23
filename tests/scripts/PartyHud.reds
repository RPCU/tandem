// scripts/tandem/PartyHud.reds outside the game: where a partner's
// nameplate hangs.

public class TandemVmTestPartyHud {
  // Standing: 2 m above the feet. Seated with the car's marker slot read:
  // on that slot, the car's roof, where our marker hangs; 2 m above a
  // seated body's origin stood a metre over the roof, at the road's
  // vanishing point behind a chase camera (ride-4, gunfight, 2026-12-23).
  // A car without the slot: as standing.
  public static func TestASeatedPartnersPlateHangsOnItsCar() -> Void {
    let feet = new Vector4(10.0, 20.0, 1.5, 1.0);
    let roof = new Vector4(10.3, 19.8, 1.9, 0.0);
    let standing = TandemPartyHud.PlateHead(feet, false, roof);
    TandemVmAssert(standing.X == 10.0 && standing.Y == 20.0 && standing.Z == 3.5 && standing.W == 1.0, "standing: 2 m above the feet");
    let seated = TandemPartyHud.PlateHead(feet, true, roof);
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
}
