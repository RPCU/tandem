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
  // tandem.ini host_entries (off: the host's facts alone, its story's
  // community entries left as ours are).
  public static native func EntriesOn() -> Bool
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
  // Whether one to switch off goes now, its people here as they stand.
  public static native func EntryGoes(index: Int32, beside: Bool, bodies: Int32, nearest: Float, seen: Bool) -> Bool
  // A population spawner (one NPC or car), no community's entry.
  public static native func EntrySpawner(index: Int32) -> Bool
  public static native func WantPhase(index: Int32) -> String
  // Our own world at its first read: a fact (-2147483648 never read), an
  // entry (-1 never read, 0 off, 1 on).
  public static native func BeforeFact(index: Int32) -> Int32
  public static native func BeforeEntry(index: Int32) -> Int32
  public static native func FactsChanged() -> Int32
  public static native func EntriesChanged() -> Int32
  public static native func OverlayEnd() -> Void
  // World nodes and prefab variants (HostWorldNodes): the catalogue's
  // nodes, prefabs and variants (a variant's prefab index, its name: "None"
  // the prefab's own visibility), each ref as our game resolves it (a
  // global node hash, 0: nothing here).
  public static native func NodeCount() -> Int32
  public static native func NodeRef(index: Int32) -> String
  public static native func PrefabCount() -> Int32
  public static native func PrefabRef(index: Int32) -> String
  public static native func VariantCount() -> Int32
  public static native func VariantPrefab(index: Int32) -> Int32
  public static native func VariantName(index: Int32) -> String
  public static native func NodeKey(index: Int32, hash: Uint64) -> Void
  public static native func PrefabKey(index: Int32, hash: Uint64) -> Void
  // The quest prefabs only story phases stream in, resolved the same way.
  public static native func StoryPrefabCount() -> Int32
  public static native func StoryPrefabRef(index: Int32) -> String
  public static native func StoryPrefabKey(index: Int32, hash: Uint64) -> Void
  public static native func KeysResolved() -> Int32
  public static native func NodeResolved(index: Int32) -> Bool
  public static native func VariantResolved(index: Int32) -> Bool
  // Our world's state (questWorldStateSystem) read now (false: unavailable),
  // then each one as read: -1 never set by a quest, 0 hidden, 1 shown.
  public static native func StateRead() -> Bool
  public static native func NodeNow(index: Int32) -> Int32
  public static native func VariantNow(index: Int32) -> Int32
  // Host: said when changed, or `first`; answers how many are set.
  public static native func HostNodesSend(first: Bool) -> Int32
  // Guest: the host's word heard, of our catalogue; what to set on one whose
  // state here is `ours` (-1 leave it, 0 hide, 1 show); how many our story
  // set that the host's never did (left as ours).
  public static native func NodesUsable() -> Bool
  public static native func WantNode(index: Int32, ours: Int32) -> Int32
  public static native func WantVariant(index: Int32, ours: Int32) -> Int32
  public static native func OursOnly() -> Int32
  // Those put back to the world data's own state.
  public static native func NodesPutBack() -> Int32
  // Around Codeware's ToggleNode / ToggleVariant: their quest node runs
  // through our quest freeze (false: its node types are not known).
  public static native func TogglePass(on: Bool) -> Bool
  public static native func TogglesPassed() -> Int32
  public static native func StateReport() -> String
  // The trip home's ends. Returns: 0 none, 1 save our world now (the
  // join's save), 2 the host's world may apply, 3 no overlay this session,
  // 4 give the record's gains, 5 save now, 6 saved (applied), 7 the loaded
  // V is not the record's, 8 given but not saved.
  public static native func HomeTick(now: Float, session: Bool, loadedForJoin: Bool, playing: Bool, blocked: Bool, saved: Int32, given: Bool) -> Int32
  // (`loaded`: a world just loaded; else a session begun again in this one.)
  public static native func HomeLoaded(now: Float, loaded: Bool) -> Void
  public static native func Overlay() -> Bool
  public static native func HomeStep() -> Int32
  // The leave is the trip home: the host's world applied this session.
  public static native func TripHome() -> Bool
  // No storage of our world (the stash, a car's trunk) moves items to or
  // from our V now: the V's record is in force (progress::Home).
  public static native func StorageLocked() -> Bool
  // The V's record: `which` 0 its baseline, 1 the V now, 2 the V as loaded,
  // 3 the V on the trip home. SnapClear(1) keeps the items' own state (read
  // a few items a tick, each from its SnapItemData).
  public static native func SnapClear(which: Int32) -> Void
  public static native func SnapXp(which: Int32, name: String, xp: Int32) -> Void
  public static native func SnapMoney(which: Int32, money: Int32) -> Void
  public static native func SnapItem(which: Int32, record: TweakDBID, seed: Uint32, quantity: Int32) -> Void
  public static native func SnapItemData(which: Int32, record: TweakDBID, seed: Uint32) -> Void
  public static native func SnapItemStat(which: Int32, record: TweakDBID, seed: Uint32, stat: Int32, value: Float) -> Void
  public static native func SnapItemPart(which: Int32, record: TweakDBID, seed: Uint32, slot: TweakDBID, part: TweakDBID, partSeed: Uint32) -> Void
  public static native func SnapPoints(which: Int32, type: String, unspent: Int32) -> Void
  public static native func SnapRecipe(which: Int32, recipe: TweakDBID) -> Void
  // A vehicle unlocked in the V's garage; one of the V's own stats the game
  // raises for good (gamedataStatType), as it reads.
  public static native func SnapVehicle(which: Int32, vehicle: TweakDBID) -> Void
  public static native func SnapBoost(which: Int32, stat: Int32, value: Float) -> Void
  // How many of a kind V used for good, counted (UsedForGood.reds: 0 carry
  // shards, 1 to 3 the permanent foods, health, stamina, memory).
  public static native func SnapUsed(which: Int32, kind: Int32, count: Int32) -> Void
  // `slot`: "AREA INDEX".
  public static native func SnapSlot(which: Int32, slot: String, record: TweakDBID, seed: Uint32) -> Void
  public static native func SnapPerk(which: Int32, name: String, level: Int32) -> Void
  public static native func SnapAttribute(which: Int32, name: String, points: Int32) -> Void
  // The save's stamps (vrecord::Stamps; TandemStorySystem's persistent
  // fields): the session this save is owed, the last one it took.
  public static native func SaveStamps(owed: Uint64, took: Uint64) -> Void
  // The trades our V agreed to (trade::Packed), as this save says; those of
  // the record in hand, for the save that holds its gains.
  public static native func SaveTrades(words: array<Uint64>) -> Void
  public static native func RecordTrades() -> array<Uint64>
  // The stamp of a join's save about to be written (the save carries it as
  // owed, the session's record takes it); dropped when it was not written.
  public static native func JoinStamp() -> Uint64
  public static native func JoinStampDrop() -> Void
  // A record given at this load goes on as this session's (vrecord::Begin):
  // the baseline is not read again.
  public static native func RecordContinues() -> Bool
  // In a file of its own (vrecord-<stamp>.txt): a record waiting is never
  // written over.
  public static native func RecordBegin() -> Void
  // The records waiting for another V than this session's.
  public static native func RecordsWaiting() -> Int32
  // The co-op menu's "set aside": every record waiting but this session's
  // renamed aside-…, never deleted; how many.
  public static native func RecordsSetAside() -> Int32
  public static native func RecordLedgerClear() -> Void
  // The lockers' items our V took back and no longer has, written whole at
  // each snapshot of the V now (Clear, then one Locker each); read at home.
  public static native func RecordLockerClear() -> Void
  public static native func RecordLocker(locker: Uint64, record: TweakDBID, seed: Uint32, count: Int32) -> Void
  public static native func RecordLockerCount() -> Int32
  public static native func RecordLockerEntity(index: Int32) -> Uint64
  public static native func RecordLockerRecord(index: Int32) -> TweakDBID
  public static native func RecordLockerSeed(index: Int32) -> Uint32
  public static native func RecordLockerQuantity(index: Int32) -> Int32
  public static native func RecordLedger(line: String) -> Void
  public static native func RecordLedgerCount() -> Int32
  public static native func RecordLedgerLine(index: Int32) -> String
  // Beside tandem.ini; every one read at a load (true: one waits).
  // RecordWrite posts it to the plugin's writer thread (the 5 s writes);
  // RecordWriteNow waits for it (a leave), at most 3 s.
  public static native func RecordWrite() -> Bool
  public static native func RecordWriteNow() -> Bool
  public static native func RecordLoad() -> Bool
  public static native func RecordPending() -> Bool
  // A load inside the session, once the trip home has said whose our V is:
  // whose copy of the items in the bags our V dropped before the load is
  // real (progress::OwnBagsReal), told to the session. True: the bags'.
  public static native func OwnBagsAnew() -> Bool
  // The loaded V is the baseline of a record waiting (vrecord::Pick).
  public static native func RecordMatches() -> Bool
  // What keeps the loaded V from the records waiting (vrecord::Held).
  public static native func RecordMismatch() -> String
  // The held notice is to be said now (once a game run for each record).
  public static native func HeldNews() -> Bool
  // Every round made: the V in memory holds the record's gains, no save
  // yet (owing). Answers the stamp the next save carries as taken (0: none).
  public static native func RecordGiven() -> Uint64
  public static native func RecordOwing() -> Bool
  // A save was written with the gains: the record is applied.
  public static native func RecordApplied() -> Bool
  // The items' restore, round by round: what is left to set of the record's
  // items on the V as it stands (snapshot 3, read just before); answers how
  // many steps. Then each list: quantities (+ give, - take), parts (none:
  // emptied), stats (the value to read), specs, slots (none: emptied),
  // vehicles to unlock, boosts (a stat of the V's own and what to add).
  // `first`: a giving's first round. A copy of an item given once is never
  // given again in it (FixAgain: how many the last round left out).
  public static native func FixTake(first: Bool) -> Int32
  public static native func FixAgain() -> Int32
  // The development's lists (`list`: 0 XP to add, 1 perks' level to reach,
  // 2 attributes' points to reach, 3 unspent points to add), the money.
  public static native func FixCount(list: Int32) -> Int32
  public static native func FixName(list: Int32, index: Int32) -> String
  public static native func FixAmount(list: Int32, index: Int32) -> Int32
  public static native func FixMoney() -> Int32
  public static native func FixItemCount() -> Int32
  public static native func FixItemRecord(index: Int32) -> TweakDBID
  public static native func FixItemSeed(index: Int32) -> Uint32
  public static native func FixItemQuantity(index: Int32) -> Int32
  public static native func FixPartCount() -> Int32
  public static native func FixPartItem(index: Int32) -> TweakDBID
  public static native func FixPartItemSeed(index: Int32) -> Uint32
  public static native func FixPartSlot(index: Int32) -> TweakDBID
  public static native func FixPartRecord(index: Int32) -> TweakDBID
  public static native func FixPartSeed(index: Int32) -> Uint32
  public static native func FixStatCount() -> Int32
  public static native func FixStatItem(index: Int32) -> TweakDBID
  public static native func FixStatItemSeed(index: Int32) -> Uint32
  public static native func FixStatType(index: Int32) -> Int32
  public static native func FixStatValue(index: Int32) -> Float
  public static native func FixRecipeCount() -> Int32
  public static native func FixRecipe(index: Int32) -> TweakDBID
  public static native func FixSlotCount() -> Int32
  public static native func FixSlotName(index: Int32) -> String
  public static native func FixSlotRecord(index: Int32) -> TweakDBID
  public static native func FixSlotSeed(index: Int32) -> Uint32
  public static native func FixVehicleCount() -> Int32
  public static native func FixVehicle(index: Int32) -> TweakDBID
  public static native func FixBoostCount() -> Int32
  public static native func FixBoostStat(index: Int32) -> Int32
  public static native func FixBoostValue(index: Int32) -> Float
  // How many of a kind to use for V; a food's step from the save's counter:
  // the index of its list, and the counter after it (`steps`: the list's size).
  public static native func FixUsed(kind: Int32) -> Int32
  public static native func FoodIndex(counter: Int32, steps: Int32) -> Int32
  public static native func FoodCounter(counter: Int32, steps: Int32) -> Int32
}
