// The recorder, solo (docs/architecture/recordings.md, "The recorder"):
// which of a host's senders run for it with no session, as core decides
// (record::SoloStreams). The bits are core's record::kSolo*; 0 in a session
// or when the recorder does not record. Any thread (a native read).
public abstract class TandemRecord {
  public static func StoryBit() -> Uint32 { return 2u; }
  public static func TimeBit() -> Uint32 { return 4u; }
  public static func TravelBit() -> Uint32 { return 8u; }
  public static func LootBit() -> Uint32 { return 16u; }
  public static func DevicesBit() -> Uint32 { return 32u; }

  public static func Runs(streams: Uint32, bit: Uint32) -> Bool {
    return (streams & bit) != 0u;
  }

  // recorder_full, solo: our story, our drops and important items.
  public static func Story() -> Bool {
    return TandemRecord.Runs(TandemNative.RecorderStreams(), TandemRecord.StoryBit());
  }

  public static func Loot() -> Bool {
    return TandemRecord.Runs(TandemNative.RecorderStreams(), TandemRecord.LootBit());
  }
}
