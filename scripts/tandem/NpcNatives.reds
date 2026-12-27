// NPCs' rules, asked of the plugin (plugin/src/npc_natives.cpp,
// tandem/npcs.hpp, its doctests; docs/architecture/npcs.md, regions.md).
// Keep the two in sync: tools/check-natives.py checks them with
// Natives.reds. Pure: any thread (Npcs.reds' hooks among them).

// Our crowd under a cover, each pass: the timers to keep, whether the
// unplaced player is taken to be with us, whether to stop there (wait), and
// what our crowd does: 0 nothing, 1 off, 2 back on.
public native struct TandemNpcQuiet {
  native let unplacedSince: Float;
  native let coveredSince: Float;
  native let assumeTogether: Bool;
  native let wait: Bool;
  native let crowd: Int32;
}

// A timer: since when (0: not so), and whether it ran out.
public native struct TandemNpcSince {
  native let since: Float;
  native let due: Bool;
}

public native class TandemNpcRules extends IScriptable {
  // Our crowd under a cover. QuietRange: how near a cover's V quiets it (or,
  // quiet, how far brings it back). DensityStep: 0 keep, 1 set the share, 2
  // the game's own density.
  public static native func QuietRange(quiet: Bool) -> Float
  public static native func QuietStep(unplaced: Bool, covered: Bool, quiet: Bool, unplacedSince: Float, coveredSince: Float, now: Float) -> TandemNpcQuiet
  public static native func DensityStep(share: Float, current: Float) -> Int32
  // Sharing the NPCs we run: at most this many a round; within NearRange of
  // a V an NPC's place goes every NearInterval.
  public static native func MaxShared() -> Int32
  public static native func NearRange() -> Float
  public static native func NearInterval() -> Float
  // The session's dead looked for around us; an NPC that may be buried.
  public static native func LedgerOn(hides: Bool, you: Uint32, on: Bool, deathsNear: Int32) -> Bool
  public static native func MayBury(dead: Bool, unconscious: Bool, defeated: Bool, known: Bool, inCombat: Bool) -> Bool
  // An NPC we do not run is looked at; what becomes of it: 0 wait, 1 a
  // rider, 2 held back, 3 held back (a buried vendor), 4 held back (its
  // twin runs elsewhere), 5 announced.
  public static native func Candidate(count: Int32, riding: Bool, dead: Bool, puppet: Bool, proxy: Bool, body: Bool, hidden: Bool, distance: Float) -> Bool
  // An NPC the targeting system does not list is looked at (npcs::Unlisted):
  // 0 no, 1 near a V (or ours in the region), 2 farther, within the region
  // (`farTaken` of those taken already this refresh).
  public static native func Unlisted(ours: Bool, candidate: Bool, distance: Float, nearestOther: Float, farTaken: Int32) -> Int32
  // The budget a receiver holds (npcs::KindOf: 0 not counted, 1 candidate,
  // 2 shared, 3 kept, 4 a candidate shared whatever; Shares, per NPC: 0 stays, 1 admit, 2 waits, 3 cut,
  // `others` from the nearest other V, -1 none; CountOf: how many of a verdict).
  public static native func ShareKind(candidate: Bool, ours: Bool, dead: Bool, keeps: Bool) -> Int32
  public static native func Shares(distances: array<Float>, kinds: array<Int32>, budget: Int32, others: array<Float>) -> array<Int32>
  public static native func CountOf(values: array<Int32>, value: Int32) -> Int32
  // Those of one placed in the world (npcs::AdmitPlaced; `stands`:
  // TandemRegions.StandsFor; `alone`: how long nobody has stood in for it);
  // whether one waiting to be held back goes now; whether one held back
  // comes back, its stand-in's body not here for `empty` s.
  public static native func AdmitPlaced(stands: Int32, unplaced: Bool, assumeTogether: Bool, covered: Bool, theirWorld: Bool, ridesUnshared: Bool, engaged: Bool, vendorBuried: Bool, alone: Float) -> Int32
  // Another player's world decides who stands there (its V within
  // TheirPeople, or one of the story's).
  public static native func TheirPeople() -> Float
  public static native func TheirWorld(covered: Bool, near: Bool, story: Bool) -> Bool
  // One handed to us whose body is not here yet waits for it.
  public static native func TakeWaits(body: Bool, coming: Bool, waited: Float) -> Bool
  public static native func HoldsNow(waited: Float, seen: Bool, beside: Bool) -> Bool
  public static native func Released(stands: Int32, empty: Float, theirWorld: Bool) -> Bool
  public static native func AdmitNew(unplaced: Bool, assumeTogether: Bool, covered: Bool, ridesUnshared: Bool, engaged: Bool, vendorBuried: Bool, hides: Bool, twin: Bool, seen: Bool, placed: Bool) -> Int32
  // Seated in a vehicle (npcs::RideOf): 0 as any other, 1 a rider of one
  // we hold back, 2 waits for its vehicle, 3 leaves the shared world.
  public static native func RideOf(mounted: Bool, shared: Bool, held: Bool, keep: Bool, known: Bool, waited: Float) -> Int32
  // One we run this round: 1 seen, 2 in this round's states.
  public static native func Listed(ours: Bool, count: Int32, riding: Bool, dead: Bool) -> Int32
  // One we run whose entity is another NPC now (npcs::Reborn): gone.
  public static native func Reborn(sameRecord: Bool, jumped: Float, fixed: Bool) -> Bool
  public static native func WakeDue(wokeAt: Float, now: Float) -> Bool
  // The share's slower part in slices (npcs::SliceTakes, SliceNewPass,
  // SliceUrgent).
  public static native func SliceTakes(done: Int32, total: Int32, passS: Float, spentUs: Float, roundFrame: Bool) -> Bool
  public static native func SliceNewPass(done: Int32, total: Int32, passS: Float) -> Bool
  // The round's NPCs over frames (npcs::RoundTakes).
  public static native func RoundTakes(done: Int32, total: Int32, sinceS: Float, spentUs: Float) -> Bool
  public static native func SliceUrgent(slicedAt: Float, lastHitAt: Float, lastOwnHitAt: Float, detectionChanged: Bool, fresh: Int32) -> Bool
  // The share's work on each NPC's own turn, of the rounds or (`sliced`)
  // of the slices' passes (npcs::kScaleRounds, kSampleRounds,
  // kFullReadRounds; kScalePasses, kSamplePasses, kFullReadPasses): scaled
  // now; the animation sample now (0 none, 1 the sample, 2 the full read).
  // An event never waits.
  public static native func ScaleDue(on: Bool, npc: Uint32, turn: Int32, scaledAt: Float, hitAt: Float, ownHitAt: Float, detected: Int32, detectedBefore: Int32, sliced: Bool) -> Bool
  public static native func SampleDue(npc: Uint32, turn: Int32, first: Bool, settling: Bool, sliced: Bool) -> Int32
  // For each key its index in `table` (the first of equal ones), -1 none
  // (npcs::IndexIn): the share round's lookups by entity hash, one pass a list.
  public static native func IndexIn(keys: array<Uint64>, table: array<Uint64>) -> array<Int32>
  public static native func HealthSay(health: Float, sent: Float, protect: Int32, sentProtect: Int32) -> Bool
  public static native func PoiseSay(poise: Float, sent: Float) -> Bool
  // Not listed: kept, or a corpse near our V (else gone).
  public static native func Kept(seen: Bool, pendingUntil: Float, now: Float) -> Bool
  public static native func CorpseNear(dead: Bool, distance: Float) -> Bool
  // Whose kill an NPC we run is: the V the game names (a guest's hit after
  // our V's naming it), else the latest hit of the last 8 s, a guest's or
  // our V's (ownAgo below 0: none), else 0.
  public static native func KillerOf(named: Uint32, namedOurV: Bool, you: Uint32, guestBy: Uint32, guestAgo: Float, ownAgo: Float) -> Uint32
  // Hand-overs (regions.md §4).
  public static native func GiveRefused(holds: Bool, dead: Bool, down: Bool, bodyDead: Bool, pinned: Bool, seated: Bool, takedown: Bool, away: Bool) -> Bool
  public static native func HandFlags(inCombat: Bool, defeated: Bool) -> Int32
  // Per player (index i: player i + 1): whom it fights (0: nobody), whom it
  // is hostile to (a mask).
  public static native func FightTarget(fighting: array<Bool>, to: Uint32) -> Uint32
  public static native func HostileMask(hostile: array<Bool>) -> Int32
  public static native func CarriesEffect(left: Float, count: Int32) -> Bool
  // A quest's or the story's NPC (npcs::StoryNpc): a quest's mark, its
  // record's quest affiliation or its record's spawn priority (-1: none).
  public static native func StoryNpc(marked: Bool, affiliation: Int32, priority: Int32) -> Bool
  public static native func AdoptRefused(proxyDead: Bool, bodyDead: Bool, away: Bool) -> Bool
  // A handed-over NPC no community posted, free, joins our crowd (npcs::JoinsCrowd).
  public static native func JoinsCrowd(placed: Bool, story: Bool, fighting: Bool, seated: Bool, down: Bool) -> Bool
  public static native func KeepsSeat(seated: Bool, street: Bool, mine: Bool) -> Bool
  public static native func RestoreEffect(valid: Bool, worn: Bool) -> Bool
  // Whom it is put on from: 0 not put, 1 nobody, 2 its giver's puppet.
  public static native func RestoreFromWhom(damageOverTime: Bool, giverHere: Bool) -> Int32
  public static native func RestoreTime(valid: Bool, remaining: Float) -> Bool
  public static native func HostileTo(mask: Int32, player: Uint32) -> Bool
  // Attitudes (npcs.md, "Attitudes"): our NPC's to each V (index i: player
  // i + 1, EAIAttitude; -1 no such V) as its owner's word; that word's to a
  // player (-1 unknown); a proxy's to give towards that player's V from its
  // owner's word, when it changed since the one applied (-1: leave it); the
  // word applied after a round (present: bit player - 1, that V was there).
  public static native func AttitudeMask(attitudes: array<Int32>) -> Int32
  public static native func AttitudeOf(mask: Int32, player: Uint32) -> Int32
  public static native func MirrorAttitude(said: Int32, applied: Int32, player: Uint32, current: Int32) -> Int32
  public static native func MirrorApplied(said: Int32, applied: Int32, present: Int32) -> Int32
  // A gang's anger (Anger.reds; npcs::AngerFor): its fight goes on (or
  // calmed a moment ago); 0 nothing, 1 it turns on that V too, 2 lets go.
  public static native func FightGoesOn(fights: Bool, foughtAt: Float, now: Float) -> Bool
  public static native func AngerFor(drawn: Bool, culprit: Bool, fightGoesOn: Bool, attitude: Int32, toNpc: Float, toCulprit: Float) -> Int32
  // Of one handed over: 0 nothing, 1 that V was drawn in, 2 it did it.
  public static native func AngerHanded(hostile: Bool, said: Bool, drawnIn: Bool, unsaid: Bool, deed: Bool, table: Int32) -> Int32
  // Another player's status effect on our NPC: dropped; still waiting for
  // its player's puppet.
  public static native func EffectDropped(dead: Bool, relicMark: Bool, ownMarker: Bool, valid: Bool) -> Bool
  public static native func EffectWaits(since: Float, now: Float) -> Bool
  // Another player's status effect on our NPC that counts as its hit for
  // the kill (a debuff, not a covert quickhack's).
  public static native func EffectIsHit(debuff: Bool, covert: Bool) -> Bool
  // Proxies. SpawnFor: 0 its proxy exists, 1 we run it, 2 too far, 3 show it.
  public static native func SpawnFor(proxy: Bool, ours: Bool, placed: Bool, distance: Float) -> Int32
  public static native func OwnerOr(owner: Uint32, npc: Uint32) -> Uint32
  public static native func WatchTwin(outranks: Bool, pending: Int32) -> Bool
  public static native func TwinDue(since: Float, now: Float) -> Bool
  public static native func TwinCandidate(dead: Bool, down: Bool, managed: Bool) -> Bool
  public static native func OneTooMany(standIns: Int32, ours: Int32) -> Bool
  // The stand-in of one of ours our game first saw `ours` s ago waits to be
  // asked for; its body attached `since` s ago counts as here (below 0: no).
  public static native func StandInWaits(ours: Float) -> Bool
  public static native func StandInHere(since: Float) -> Bool
  // One of ours held back that our V may talk to: lendable (faded, not
  // hidden for good); Lend: 1 lend it to our V near, 2 give it back, 0 as it
  // is (`ownerTalks`: its owner's V in a conversation with it, never lent).
  public static native func Lendable(inScene: Bool, crowd: Bool, vendor: Bool) -> Bool
  public static native func Lend(lent: Bool, inScene: Bool, metres: Float, ourVHeld: Bool, ownerTalks: Bool) -> Int32
  public static native func ControllerDue(seenAt: Float, now: Float) -> Bool
  // No puppet slot free (npcs::HoldsSlot, SlotDue, SlotIdle, SlotFrom: an
  // index, -1 the new one waits, -2 none idle).
  public static native func HoldsSlot(ready: Bool, dead: Bool, down: Bool) -> Bool
  public static native func SlotDue(waits: Bool, since: Float, now: Float) -> Bool
  public static native func SlotIdle(seated: Bool, keptByUs: Bool, speed: Float) -> Bool
  public static native func SlotFrom(distances: array<Float>, idle: array<Bool>, newcomer: Float) -> Int32
  // An NPC's outcome (0 up, 1 down alive, 2 dead): 0 keep, 1 down, 2 kill,
  // 3 a new body.
  public static native func ShowOutcome(ours: Int32, owner: Int32) -> Int32
  // Seats. BodySettle, SeatGate: when to look again (-1: go on); SeatsFirst:
  // the vehicle nearest our V seats first; SeatSaidAgain: the owner says a
  // seat again (its slot changed, or its vehicle's seat owner now, 0 none).
  public static native func ReattachDue(reattachAt: Float, now: Float) -> Bool
  public static native func SeatIdle(changed: Bool, retryAt: Float, now: Float) -> Bool
  public static native func Riding(mounted: Bool, rodeAt: Float, now: Float) -> Bool
  public static native func GuardDue(guardAt: Float, now: Float) -> Bool
  public static native func GuardOff(id: String, over: Bool, player: Uint32, you: Uint32) -> Bool
  public static native func SeatWaits(hold: Bool, riding: Bool, guardOff: Bool, noStreetSeats: Bool, street: Bool) -> Bool
  public static native func FollowsSeat(ready: Bool, dead: Bool, down: Bool, seen: Bool) -> Bool
  public static native func BodySettle(bodyAt: Float, now: Float) -> Float
  public static native func SeatGate(streetCar: Bool, shownFor: Float, gateAt: Float, now: Float) -> Float
  public static native func SeatsFirst(metres: Float, best: Float) -> Bool
  public static native func SeatSaidAgain(sameSlot: Bool, sent: Uint32, current: Uint32) -> Bool
  public static native func SeatEvery() -> Float
  // The consistency checks.
  public static native func Jumped(checkedAt: Float, now: Float, rebuilt: Bool, placed: Bool, moved: Float, clockAt: Float, clock: Float) -> Bool
  public static native func Streamed(jumpedAt: Float, now: Float) -> Bool
  public static native func Orphan(dead: Bool, down: Bool, shared: Bool, since: Float, now: Float) -> TandemNpcSince
  public static native func BodyGone(kept: Bool, seenAt: Float, body: Bool, since: Float, now: Float) -> TandemNpcSince
  public static native func DownHere(ready: Bool, dead: Bool, down: Bool, limp: Bool, here: Int32, held: Bool, since: Float, now: Float) -> TandemNpcSince
  // An owner's cut on our copy: whether it is put on now (ShowWounds), and
  // whether a copy laid with more bodies than told is cut again.
  public static native func WoundDue(down: Bool, ragdolling: Bool, waited: Float) -> Bool
  public static native func RecutDue(told: Int32, ours: Int32, cut: Bool, recut: Bool) -> Bool
  // MissingFor: 0 wait, 1 far (waits), 2 spawn it, 3 spawn it, a fallback.
  public static native func MissingFor(lost: Bool, streamed: Bool, placed: Bool, distance: Float, first: Float, now: Float) -> Int32
  public static native func Movable(ready: Bool, dead: Bool, down: Bool, seatWaits: Bool, seated: Bool) -> Bool
  public static native func OwnBody(gameBody: Bool, placed: Bool, movable: Bool, seen: Bool) -> Bool
  public static native func Stray(off: Float, ownerInWorkspot: Bool, pairedWithOurV: Bool, strayAt: Float, now: Float) -> TandemNpcSince
  public static native func PairedWithOurV(ourVInWorkspot: Bool, copyInWorkspot: Bool, copySynced: Bool) -> Bool
  public static native func PutBack(seen: Bool, off: Float, strayAt: Float, now: Float) -> Bool
  public static native func ControllerBack(wants: Bool, movable: Bool, mounted: Bool, inWorkspot: Bool, backAt: Float, now: Float) -> Bool
  public static native func KeepsController(movable: Bool, mounted: Bool, inWorkspot: Bool) -> Bool
  public static native func SeatCheck() -> Float
  public static native func SeatLost(alive: Bool, inSeat: Bool, tries: Int32, since: Float, now: Float) -> TandemNpcSince
  // A seated rider by its bones: ReadHips 0 not read, 1 sits, 2 upright;
  // DrawsRider 0 waits, 1 drawn, 2 kept out of sight.
  public static native func ReadHips(found: Bool, overRoot: Float) -> Int32
  public static native func DrawsRider(hips: Int32, judged: Bool, must: Bool, sat: Float) -> Int32
  public static native func HidesRider(before: Int32, now: Int32, judged: Bool, must: Bool) -> Bool
}
