// Progression's natives (plugin/src/progress_natives.cpp). Keep the two in
// sync: tools/check-natives.py checks them with Natives.reds.

// The custom paint of a player's car (Paint.reds), as the session last said it.
public native struct TandemCarPaint {
  // How many times that player's paint changed here (0: never said).
  native let changes: Int32;
  // The car's record, as its owner's seat names it (none: no car).
  native let vehicle: TweakDBID;
  // 1 primary colour, 2 secondary colour, 4 lights, 8 a unique template; 0: stock paint.
  native let flags: Int32;
  // 0xRRGGBB
  native let primary: Int32;
  native let secondary: Int32;
  // Degrees.
  native let lightsHue: Float;
  // A unique template: its VehicleColorTemplate record, the model it fits.
  native let unique: TweakDBID;
  native let model: CName;
}

// One check of our V's visible object (StealthScaling.reds, core
// scaling::OurSeen).
public native struct TandemOurSeen {
  // Queue this multiplier (< 0: nothing).
  native let send: Float;
  // Ours is on it after this check.
  native let scaled: Bool;
  // It cannot carry ours (no visible object).
  native let miss: Bool;
}

public native class TandemProgress extends IScriptable {
  // Our V's level (1..100), when it changes: the host keeps everyone's.
  public static native func SendOwnLevel(level: Int32)
  // Owner: one of our NPCs' power level, scaling included, and its maximum
  // health before enemy scaling (0: none read).
  public static native func SendNpcLevel(npc: Uint32, level: Float, health: Float)
  // Owner: one of our NPCs' rarity (gamedataNPCRarity, 9 none), its
  // HitShapeArmor over its Armor and its DamageReductionExplosion.
  public static native func SendNpcRarity(npc: Uint32, rarity: Int32, hitShapeArmor: Float, blastReduction: Float)
  // Host: the PowerLevel modifier one of our NPCs should carry (0: none).
  // curveAtHost, curveAtSession: its content assignment's curve at the two
  // levels (< 0: none read); fixed: a constant content assignment.
  public static native func NpcLevelShift(level: Float, applied: Float, hostLevel: Float, sessionLevel: Float, curveAtHost: Float, curveAtSession: Float, fixed: Bool, maxLevel: Float) -> Float
  // Guest: the modifier a proxy should carry to be at the host's NPC's level.
  public static native func ProxyLevelShift(level: Float, applied: Float, hostNpcLevel: Float) -> Float
  // Guest: the Health multiplier a proxy should carry to have its owner's
  // NPC's maximum health (1: none).
  public static native func ProxyHealthFit(ownerHealth: Float, health: Float, scaled: Float, fit: Float) -> Float
  // Guest: what a proxy's own modifier should add to one of its defences to
  // make it its owner's NPC's (progress::ProxyStatFit).
  public static native func ProxyStatFit(owner: Float, total: Float, applied: Float) -> Float
  // Enemy scaling (Scaling.reds, core tandem/scaling.hpp). The session's rule
  // as this game knows it: on, and the health added per extra player.
  public static native func EnemyScaling() -> Bool
  public static native func EnemyScalingHealth() -> Float
  // How many players count for one of the NPCs our game runs this round
  // (1..4): distances, player p's at p - 1 (< 0: not placed here); engaged,
  // bit p - 1: that player fights it. Hysteresis inside; 1 out of a session.
  public static native func ScaleCount(npc: Uint32, distances: array<Float>, engaged: Int32, now: Float) -> Int32
  // It died, went or changed hands; the session is over.
  public static native func ForgetScale(npc: Uint32)
  public static native func ClearScales()
  // The multipliers an NPC scaled for `players` carries (1: none), and its
  // hit reaction thresholds' (its health without ours, and what its
  // HitReactionComponent read).
  public static native func ScaleHealth(players: Int32) -> Float
  public static native func ScalePoise(players: Int32) -> Float
  public static native func ScaleArmor(players: Int32) -> Float
  public static native func ScaleThreshold(players: Int32, baseHealth: Float, componentHealth: Float) -> Float
  // Our word on one of our NPCs (NpcScale).
  public static native func SendNpcScale(npc: Uint32, players: Int32)
  // Stealth scaling (StealthScaling.reds, core tandem/scaling.hpp). The
  // session's rule as this game knows it; the detection multiplier for a
  // session of `players`; what a V's visible object should carry (-1: none),
  // whether what was given is that, whether our V's missed it long enough to
  // say so; one check of our V's (the game's Visibility as the base).
  public static native func StealthScaling() -> Bool
  public static native func DetectionScale(players: Int32) -> Float
  // The rule's detection per extra player; what enemies' hits on a V are
  // multiplied by in a session of `players` (EnemyDamage.reds; alone: 1).
  public static native func StealthScalingDetection() -> Float
  public static native func EnemyDamage(players: Int32) -> Float
  public static native func SeenMultiplier(visibility: Float, detection: Float) -> Float
  public static native func SeenTaken(current: Float, wanted: Float) -> Bool
  public static native func SeenStuck(misses: Int32) -> Bool
  public static native func CheckOurSeen(visibility: Float, detection: Float, scaled: Bool, hasObject: Bool) -> TandemOurSeen
  // Cars (docs/architecture/garage.md). tandem.ini `lend` (0 crew, 1 only
  // with us aboard, 2 never), said to everyone; a partner's word (0 when it
  // said none); whether a partner may take the wheel under a word.
  public static native func OwnLend() -> Int32
  public static native func SendCarLend(lend: Int32)
  public static native func CarLendOf(player: Uint32) -> Int32
  public static native func MayDrive(lend: Int32, ownerAboard: Bool, ownerInSession: Bool) -> Bool
  // A car's custom paint (docs/architecture/vehicles.md, "Paint"): our own
  // car's, said to everyone when it changes (flags 0: stock paint; colours
  // 0xRRGGBB); a partner's car's (stock when it said none).
  public static native func SendCarPaint(vehicle: TweakDBID, flags: Int32, primary: Int32, secondary: Int32, lightsHue: Float, unique: TweakDBID, model: CName)
  public static native func CarPaintOf(player: Uint32) -> TandemCarPaint
  // Vendors (docs/architecture/progression.md, Vendors.reds). Owner: one of
  // our NPCs is a vendor placed in the world (its static entity). The placed
  // entity of a shared NPC (0: none said); whether the session says that
  // entity's vendor died; the deaths heard since the last call (entity
  // hashes); a new session forgets the last one's.
  public static native func SendVendor(npc: Uint32, entity: EntityID)
  public static native func VendorOf(npc: Uint32) -> EntityID
  public static native func VendorDead(entity: EntityID) -> Bool
  public static native func TakeDeadVendors() -> array<Uint64>
  public static native func VendorsReset()
  // May our V trade with that vendor now (core/vendors.hpp)? 0 open, 1 not
  // a vendor, 2 no placed vendor, 3 out of reach, 4 dead, 5 not now, 6 not
  // in our world, 7 locked for us. Whether that answer shows the prompt
  // (talking: a conversation holds our V, its choices own the key); its
  // name, for the log; how close our V stands to trade.
  public static native func VendorShop(vendorRecord: Bool, entity: EntityID, distance: Float, proxyDead: Bool, sessionDead: Bool, free: Bool, ownFound: Bool, ownVendor: Bool, ownAlive: Bool, accessible: Bool) -> Int32
  public static native func VendorPrompts(shop: Int32, talking: Bool) -> Bool
  // Whether what holds our V talks (`talking`): a dialogue's choices up, or a
  // scene at tier 2 and up whose choices were up `quiet` s ago (`hadHub`) or
  // that began `quiet` s ago; `withheld`: the shop's own conversation was not
  // started for our V.
  public static native func VendorTalks(hub: Bool, tier: Int32, hadHub: Bool, withheld: Bool, quiet: Float) -> Bool
  public static native func VendorShopName(shop: Int32) -> String
  public static native func VendorReach() -> Float
  // tandem.ini `leave`: 0 stay, 1 save, 2 reload.
  public static native func LeaveMode() -> Int32
  // One step of our way out of a session (core/progress.hpp). left: what
  // of the session is still in our game (bits, Saves.reds); blocked: the
  // game's own save locks; saved: since we asked for the save, 0 no word,
  // 1 written, -1 failed. Returns 0 none, 1 clean (saving unlocks), 2 save
  // now, 3 saved, 4 load now, 5 the save failed, 6 gave up, 7 dirty.
  // save: a save is wanted whatever `leave` says, and no load (the pause
  // menu's Exit, a checkpoint).
  public static native func LeaveTick(now: Float, session: Bool, chosen: Bool, left: Int32, blocked: Bool, saved: Int32, save: Bool, settling: Bool, joining: Bool, hosting: Bool) -> Int32
  // Our V's record: whether it is written now (`since` the last write: every
  // 5 s, sooner after a gain), and whether the pack changed too lately to be
  // read (`settling` above).
  public static native func RecordWritesNow(since: Float, sinceMoved: Float, sinceGain: Float) -> Bool
  public static native func PackSettling(sinceMoved: Float) -> Bool
  public static native func LeaveLocked() -> Bool
  // 0 solo, 1 session, 2 cleaning, 3 waiting, 4 saving, 5 loading, 6 dirty.
  public static native func LeaveStep() -> Int32
  // A world loaded: what the old one left is gone with it.
  public static native func LeaveReset()
  // A session ended in this world and no save of ours was written since.
  public static native func LeaveOwed() -> Bool
  // From any thread: hold the pause menu's Exit (1 to the main menu, 2 to
  // the desktop) for the tick.
  public static native func AskExit(action: Int32)
  // Game thread: the held Exit, once (0: none).
  public static native func TakeExit() -> Int32
  // From any thread: a save the player asked for (the game's save keys'
  // wraps, Coop.reds). True: ours (a guest in a session), held for the
  // tick; false: the game's own save.
  public static native func AskSave() -> Bool
  // Game thread: the held save, once.
  public static native func TakeSave() -> Bool
  // The session was joined by a choice we can make again. Reads only.
  public static native func CanRejoin() -> Bool
  // tandem.ini `checkpoint`: minutes between a guest's checkpoints (0: off).
  public static native func CheckpointMinutes() -> Int32
  // Game thread, before a checkpoint leaves: keep the session's choice to
  // join it again. False: we did not join one.
  public static native func KeepRejoin() -> Bool
  // Game thread: choose the kept session again (BeginSession starts it).
  public static native func Rejoin() -> Bool
  public static native func LeftNames(left: Int32) -> String
}

// Our saves now (tandem/progress.hpp, its doctests in tests/saving_test.cpp;
// plugin/src/progress_natives.cpp). Pure: any thread.
public native class TandemSaveRules extends IScriptable {
  public static native func SavingLocked(pilot: Bool, leftDown: Bool, down: Bool, inGame: Bool, you: Uint32, host: Bool, cleaning: Bool, followsHost: Bool) -> Bool
  // What a session left in our game (progress.hpp kLeft*).
  public static native func LeftOverBits(story: Int32, followsHost: Bool, puppets: Int32, leaving: Int32, npcs: Int32, levels: Int32, scaling: Int32, borrowed: Bool, quiet: Bool, leftDown: Bool, down: Bool, hosting: Bool, leavingBefore: Int32) -> Int32
  // Why our V cannot be saved: 0 it can, 1 our world did not come back, 2
  // our V down, 3 another lock, 4 combat, 5 a scene; `locks`: the game's
  // save locks' gameSaveLockReason names.
  public static native func SaveBlockerOf(dirty: Bool, leftDown: Bool, down: Bool, pilot: Bool, locks: array<String>) -> Int32
  // A join waiting for the save of our own world: 0 wait, 1 save now, 2 the
  // join goes on without it; `home` TandemWorldOverlay.HomeStep, `locks` as
  // above, `session`: a guest's session holds its own lock.
  public static native func JoinHoldOf(waited: Float, sinceLoad: Float, home: Int32, pending: Bool, session: Bool, locks: array<String>) -> Int32
  // A guest's saves, tick by tick (Saves.reds): `step` as LeaveStep
  // answers, `mode` LeaveMode, `action` LeaveTick.
  public static native func ExitOwes(guest: Bool, step: Int32, owed: Bool) -> Bool
  public static native func OfferEnds(offering: Bool, guest: Bool, now: Float, until: Float) -> Bool
  public static native func SessionAgain(guest: Bool, step: Int32) -> Bool
  public static native func SavesIdle(guest: Bool, step: Int32, exit: Int32) -> Bool
  public static native func SayLeft(left: Int32, before: Int32, said: Bool) -> Bool
  public static native func AsksGameLocks(guest: Bool, step: Int32) -> Bool
  public static native func OffersSave(wanted: Bool, mode: Int32) -> Bool
  // A save of our own world is on disk for the trip home (VRecord.reds).
  public static native func OwnSaveOnDisk(savesOn: Bool, joinSaved: Int32, heldEarly: Bool, loadedInSession: Bool, checkpoint: Bool) -> Bool
  // The notice an action says: 0 none, 1 Saves-Failed, 2 Saves-WhenYouCan,
  // 3 Saves-NotRestored.
  public static native func NoticeOf(action: Int32, wanted: Bool, left: Int32) -> Int32
  public static native func CheckpointDue(minutes: Int32, underway: Bool, step: Int32, guest: Bool, now: Float, at: Float) -> Bool
  // A guest's save in a session: 0 the game's, 1 our V's record, 2 a
  // checkpoint, 3 the join's save on its way, 4 an exit or a checkpoint
  // under way, 5 no rejoin, 6 blocked; `home` as TandemWorldOverlay.HomeStep.
  public static native func GuestSaveOf(guest: Bool, overlay: Bool, home: Int32, underway: Bool, rejoinable: Bool, blocked: Bool) -> Int32
  public static native func GuestSaveName(save: Int32) -> String
}
