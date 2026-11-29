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
}
