// The host's world on a guest and the trip home, asked of the plugin
// (plugin/src/hostworld_natives.cpp, tandem/hostworld.hpp, vrecord.hpp,
// progress::Home; docs/architecture/story.md, "The host's world";
// progression.md, "The trip home"). Keep the two in sync:
// tools/check-natives.py checks them. Game thread only.

public native class TandemWorldOverlay extends IScriptable {
  // The catalogue (core/src/host_world_catalog.inc): the world-visible
  // facts, the story's community entries (node ref, entry: "" the whole
  // community).
  public static native func FactCount() -> Int32
  public static native func FactName(index: Int32) -> String
  public static native func EntryCount() -> Int32
  public static native func EntryRef(index: Int32) -> String
  public static native func EntryName(index: Int32) -> String
  // tandem.ini host_world.
  public static native func Enabled() -> Bool
  // tandem.ini saves (off: a test game, which never saves).
  public static native func SavesOn() -> Bool
  // Host: what our game reads; sent when it changed, or `first`; answers
  // how many story entries are active.
  public static native func HostFact(index: Int32, value: Int32) -> Void
  public static native func HostEntry(index: Int32, active: Bool, phase: String) -> Void
  public static native func HostSend(first: Bool) -> Int32
  // Guest: the host's word heard, of our catalogue.
  public static native func Heard() -> Bool
  public static native func Usable() -> Bool
  // The value to set (ours when nothing is to be done).
  public static native func WantFact(index: Int32, ours: Int32) -> Int32
  // 0 nothing, 1 activate, 2 deactivate; the phase to set ("": none).
  public static native func WantEntry(index: Int32, ours: Bool) -> Int32
  public static native func WantPhase(index: Int32) -> String
  // Our own world at its first read: a fact (-2147483648 never read), an
  // entry (-1 never read, 0 off, 1 on).
  public static native func BeforeFact(index: Int32) -> Int32
  public static native func BeforeEntry(index: Int32) -> Int32
  public static native func FactsChanged() -> Int32
  public static native func EntriesChanged() -> Int32
  public static native func OverlayEnd() -> Void
  // The trip home's ends. Returns: 0 none, 1 save our world now (the
  // join's save), 2 the host's world may apply, 3 no overlay this session,
  // 4 give the record's gains, 5 save now, 6 saved (applied), 7 the loaded
  // V is not the record's, 8 given but not saved.
  public static native func HomeTick(now: Float, session: Bool, loadedForJoin: Bool, playing: Bool, blocked: Bool, saved: Int32, given: Bool) -> Int32
  public static native func HomeLoaded(now: Float) -> Void
  public static native func Overlay() -> Bool
  public static native func HomeStep() -> Int32
  // The leave is the trip home: the host's world applied this session.
  public static native func TripHome() -> Bool
  // The V's record: `which` 0 its baseline, 1 the V now, 2 the V as loaded.
  public static native func SnapClear(which: Int32) -> Void
  public static native func SnapXp(which: Int32, name: String, xp: Int32) -> Void
  public static native func SnapMoney(which: Int32, money: Int32) -> Void
  public static native func SnapItem(which: Int32, record: TweakDBID, seed: Uint32, quantity: Int32) -> Void
  public static native func SnapPerk(which: Int32, name: String, level: Int32) -> Void
  public static native func SnapAttribute(which: Int32, name: String, points: Int32) -> Void
  public static native func RecordBegin(session: Uint64) -> Void
  public static native func RecordLedgerClear() -> Void
  public static native func RecordLedger(line: String) -> Void
  public static native func RecordLedgerCount() -> Int32
  public static native func RecordLedgerLine(index: Int32) -> String
  // Beside tandem.ini (vrecord.txt); read at a load (true: one waits).
  public static native func RecordWrite() -> Bool
  public static native func RecordLoad() -> Bool
  public static native func RecordPending() -> Bool
  public static native func RecordMatches() -> Bool
  public static native func RecordApplied() -> Bool
  // The gains, worked out once before the giving, then read one by one.
  public static native func GainsTake() -> Void
  public static native func GainMoney() -> Int32
  public static native func GainXpCount() -> Int32
  public static native func GainXpName(index: Int32) -> String
  public static native func GainXpAmount(index: Int32) -> Int32
  public static native func GainItemCount() -> Int32
  public static native func GainItemRecord(index: Int32) -> TweakDBID
  public static native func GainItemSeed(index: Int32) -> Uint32
  public static native func GainItemQuantity(index: Int32) -> Int32
  public static native func GainPerkCount() -> Int32
  public static native func GainPerkName(index: Int32) -> String
  public static native func GainPerkLevel(index: Int32) -> Int32
  public static native func GainAttributeCount() -> Int32
  public static native func GainAttributeName(index: Int32) -> String
  public static native func GainAttributePoints(index: Int32) -> Int32
}
