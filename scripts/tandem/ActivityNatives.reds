// Activities' natives (plugin/src/activity_natives.cpp). Keep the two in
// sync: tools/check-natives.py checks them with Natives.reds.

public native struct TandemBusyState {
  native let player: Uint32;
  // 0 nothing, 1 a workspot, 2 a bed, 3 a screen, 4 a minigame, 5 a shop,
  // 6 a menu, 7 photo mode, 8 a contest, 9 a remote view (entry: its sort,
  // RemoteView.reds; device: the object)
  native let kind: Int32;
  // 1 anchored: hold the body at x, y, z, yaw; 2 lying; 4 its game stands
  // still; 8 its half of a pair with an NPC (the pose stream shows it)
  native let flags: Int32;
  // the device used (its EntityID hash), the workspot resource's path hash,
  // its tree entry, the animation playing
  native let device: Uint64;
  native let workspot: Uint64;
  native let entry: Int32;
  native let anim: CName;
  native let x: Float;
  native let y: Float;
  native let z: Float;
  native let yaw: Float;
  // a remote view: where it is, the shared vehicle it drives (0: none)
  native let viewX: Float;
  native let viewY: Float;
  native let viewZ: Float;
  native let traffic: Uint32;
}

// The workspot an actor plays in, read from the game's workspot system
// (Codeware's GetWorkspotInstance finds none on 2.50).
public native struct TandemWorkspot {
  // 0 none, 1 found, 2 an instance with no resource, 3 not laid out as measured
  native let state: Int32;
  // the workspot resource's path hash, its tree entry, the animations
  native let path: Uint64;
  native let entry: Int32;
  native let anim: CName;
  native let idle: CName;
}

public native struct TandemSkipEvent {
  // 1 asked of us, 2 a vote on ours, 3 ended
  native let kind: Int32;
  native let asker: Uint32;
  native let request: Uint32;
  // 0 the wheel, 1 a bed, 2 the host's story
  native let reason: Int32;
  // ended: 0 applied, 1 declined, 2 lapsed, 3 withdrawn, 4 refused
  native let outcome: Int32;
  native let by: Uint32;
  // 0 no reason, 1 another one is open, 2 cannot skip now, 3 a V is down,
  // 4 a time ability, 5 another world, 6 a pause menu, 7 not the host
  native let why: Int32;
  native let accepted: Bool;
  native let fromSeconds: Int32;
  native let toSeconds: Int32;
}

// A street race's note (Races.reds): 1 heard from the session (a head,
// part 0, then part 1 per checkpoint point, part 2 per standings entry),
// 2 our race HUD's mode (arg: vehicleRaceUI; checkpoint: its maxPosition,
// checkpoints: its maxCheckpoints), 3 a reward our V got (record). `ago`:
// seconds before now on the host clock (-1: none).
public native struct TandemRaceEvent {
  native let kind: Int32;
  native let part: Int32;
  native let player: Uint32;
  native let starter: Uint32;
  native let to: Uint32;
  native let race: Uint32;
  native let raceKind: Int32;
  native let arg: Int32;
  native let checkpoint: Int32;
  native let checkpoints: Int32;
  native let metres: Float;
  native let heading: Float;
  native let ago: Float;
  native let record: TweakDBID;
  native let questHash: Uint32;
  native let x: Float;
  native let y: Float;
  native let z: Float;
  native let who: Uint32;
  native let place: Int32;
  native let flags: Int32;
}

public native class TandemActivity extends IScriptable {
  public static native func SetOurs(kind: Int32, flags: Int32, device: Uint64, workspot: Uint64, entry: Int32, anim: CName, position: Vector4, orientation: Quaternion) -> Void;
  // Our V's remote view (kind 9): its sort (RemoteView.reds), the object's
  // EntityID hash, where the view is, the shared vehicle it drives (0: none).
  public static native func SetOursRemote(sort: Int32, device: Uint64, view: Vector4, traffic: Uint32) -> Void;
  public static native func Others() -> array<TandemBusyState>;
  public static native func Changes() -> Uint32;
  public static native func AskSkip(reason: Int32, fromSeconds: Int32, toSeconds: Int32) -> Void;
  public static native func AnswerSkip(asker: Uint32, request: Uint32, accepted: Bool, why: Int32) -> Void;
  public static native func WithdrawSkip() -> Void;
  public static native func TakeSkips() -> array<TandemSkipEvent>;
  // Street races: our word (proto::Race), what was said and seen.
  // (the lists first, staged for the next SendRace)
  public static native func StageRacePoints(points: array<Vector4>) -> Void;
  public static native func StageRaceStandings(who: array<Uint32>, passed: array<Int32>, places: array<Int32>, flags: array<Int32>, agos: array<Float>) -> Void;
  public static native func SendRace(kind: Int32, starter: Uint32, to: Uint32, race: Uint32, arg: Int32, checkpoint: Int32, checkpoints: Int32, metres: Float, heading: Float, ago: Float, record: TweakDBID, questHash: Uint32, at: Vector4) -> Void;
  public static native func TakeRaces() -> array<TandemRaceEvent>;
  public static native func QueueRaceUi(mode: Int32, maxPosition: Int32, maxCheckpoints: Int32) -> Void;
  public static native func QueueRaceReward(reward: TweakDBID) -> Void;
  // The scene our game plays now (its resource path hash; 0: none), and
  // whether it is one of V's homes' interactions (the shower, the bed...).
  public static native func OurScene() -> Uint64;
  public static native func Workspot(actor: EntityID) -> TandemWorkspot;
  public static native func ApartmentScene(scene: Uint64) -> Bool;
  // Our clock jumped with no wheel: a bed's sleep (asked) or the story's
  // (said): core activity::JumpIsSleep.
  public static native func JumpIsSleep(inWorkspot: Bool, apartmentScene: Bool, otherScene: Bool) -> Bool;
  // A busy player's puppet, the workspot it plays (0: none): its own, or a
  // tablet's idle at a screen or a minigame whose poses stop (core
  // activity::ShownWorkspotOf).
  public static native func ShownWorkspot(kind: Int32, flags: Int32, workspot: Uint64) -> Uint64;
  // Our V plays its half of a pair with an NPC (flag 8: a boss's grab of
  // it, a takedown): core activity::Paired.
  public static native func Paired(inSpot: Bool, playingSync: Bool, tier: Int32, wasPaired: Bool, sameSpot: Bool) -> Bool;
  // A seat is no workspot activity, said or shown: core
  // activity::WorkspotActivity, PlacedByActivity.
  public static native func WorkspotActivity(inWorkspot: Bool, inVehicle: Bool) -> Bool;
  public static native func PlacedByActivity(inVehicle: Bool) -> Bool;
}

// A racer's crossing of its checkpoints: how many, when the last, from
// which sample of its track it was crossed and looked at, how many points
// were known, finished.
public native struct TandemRaceTrack {
  native let checkpoint: Int32;
  native let at: Float;
  native let from: Int32;
  native let scanned: Int32;
  native let known: Int32;
  native let finished: Bool;
}

// Street races' rules (tandem/races.hpp, its doctests in
// tests/races_test.cpp; plugin/src/activity_natives.cpp). Pure: any thread.
public native class TandemRaceRules extends IScriptable {
  // The standings: the racers' indices in order (gone: out of the race); the
  // best place of an NPC racer (1000: none).
  public static native func OrderRacers(who: array<Uint32>, checkpoints: array<Int32>, ats: array<Float>, finished: array<Bool>, gone: array<Bool>) -> array<Int32>
  public static native func FirstNpc(who: array<Uint32>, places: array<Int32>) -> Int32
  // A racer's checkpoints on its track (at its times), finished once
  // `count` (> 0) are passed.
  public static native func CreditTrack(checkpoint: Int32, at: Float, from: Int32, scanned: Int32, known: Int32, finished: Bool, trail: array<Vector4>, times: array<Float>, points: array<Vector4>, count: Int32) -> TandemRaceTrack
  public static native func Finishes(count: Int32, passed: Int32) -> Bool
  // The route of the HUD's count: the pins' indices, by their distances to
  // the start line (none: no route).
  public static native func FitRoute(distances: array<Float>, count: Int32) -> array<Int32>
  // What is said. AtAgo: `ago` seconds before now (< 0: `otherwise`).
  public static native func AtAgo(now: Float, ago: Float, otherwise: Float) -> Float
  public static native func ProgressChanged(checkpoint: Int32, finished: Bool, heardCheckpoint: Int32, heardFinished: Bool) -> Bool
  public static native func StandingsWanted(force: Bool, joiners: Int32) -> Bool
  public static native func BoardSay(force: Bool, same: Bool, lastBoard: Float, now: Float) -> Bool
  public static native func MaxStandings() -> Int32
  public static native func RacerFlags(finished: Bool, gone: Bool) -> Int32
  public static native func RacerAgo(at: Float, now: Float) -> Float
  public static native func TheirsKind(kind: Int32) -> Bool
  // Ours: the race we started.
  public static native func RaceOpen(phase: Int32) -> Bool
  public static native func BegunUnheard(racing: Bool, wasRacing: Bool, phase: Int32) -> Bool
  public static native func RaceGone(racing: Bool, phase: Int32, seenRunning: Float, goAt: Float, endedAt: Float, now: Float) -> Bool
  // GoneStep: 0 keep, 1 our finish, 2 we left.
  public static native func SeenRunning(racing: Bool, seenRunning: Float, now: Float) -> Float
  public static native func GoneStep(gone: Bool, finished: Bool, count: Int32, points: Int32) -> Int32
  public static native func KeepsPoint(points: Int32) -> Bool
  public static native func CheckpointPassed(fact: Int32, was: Int32, phase: Int32) -> Bool
  public static native func RouteLook(route: Int32, points: Int32, routeAt: Float, now: Float) -> Bool
  public static native func GoneQuiet(phase: Int32, who: Uint32, you: Uint32, gone: Bool, finished: Bool, heardAt: Float, now: Float) -> Bool
  public static native func InfoDue(lastInfo: Float, now: Float) -> Bool
  public static native func RaceOver(endedAt: Float, allDone: Bool, now: Float) -> Bool
  public static native func RewardFresh(phase: Int32, endedAt: Float, now: Float) -> Bool
  public static native func RewardsChanged(which: Int32, current: Int32) -> Bool
  public static native func PaysJoiner(who: Uint32, you: Uint32, finished: Bool, place: Int32, firstNpc: Int32) -> Bool
  // Theirs: a partner's race. GoFor: 1 we race, 2 too late, 0 we watch.
  public static native func OtherStarter(starter: Uint32, heard: Uint32) -> Bool
  public static native func GoHeard(phase: Int32, before: Int32) -> Bool
  public static native func GoFor(joined: Int32) -> Int32
  public static native func OwnPayDue(paid: Bool, joined: Int32) -> Bool
  public static native func OwnWon(finished: Bool, place: Int32, npcFirst: Int32) -> Bool
  // A starter's word (InfoStep: 0 ignored, 1 new to us, 2 the one we
  // follow); racing it (CarOutStep: 0 in our car, 1 out from now, 2 out, 3
  // we left).
  public static native func InfoStep(starter: Uint32, player: Uint32, following: Uint32, race: Uint32, followingRace: Uint32, phase: Int32) -> Int32
  public static native func CountdownHeard(checkpoint: Int32, countdown: Bool) -> Bool
  public static native func InfoEnded(phase: Int32) -> Bool
  public static native func CarOutStep(inCar: Bool, phase: Int32, finished: Bool, carOutSince: Float, now: Float) -> Int32
  public static native func ProgressDue(checkpoint: Int32, before: Int32, finished: Bool, wasDone: Bool, lastProgress: Float, now: Float) -> Bool
  // The HUD's list. RacerState: 0 out, 1 its time, 2 its checkpoints.
  public static native func StandingsShown(racers: Int32, standingsAt: Float, now: Float) -> Bool
  public static native func MayJoin(down: Bool, tier: Int32, seated: Bool) -> Bool
  public static native func OursShown(phase: Int32, standingsAt: Float, lastBoard: Float) -> Bool
  public static native func RacerState(gone: Bool, finished: Bool, goAt: Float) -> Int32
}
