// scripts/tandem/Races.reds outside the game: the standings our race says
// to its joiners and the rewards it pays them, against the rules
// (TandemRaceRules, core/include/tandem/races.hpp).

// The rules as core/src/races.cpp answers them (an NPC racer: 0x80000000 |
// its number; kBoardEvery 3 s, kBoardGap 0.5 s, kMaxStandings 16,
// kRewardFor 90 s, kNoPlace 1000); TandemActivity's natives record what was
// said.
public abstract class VmStubsRaces {
  // races::Ahead: in, finished first by time, then more checkpoints, then
  // who reached its last first, then the lower id.
  public static func Ahead(a: Int32, b: Int32, who: array<Uint32>, checkpoints: array<Int32>, ats: array<Float>, finished: array<Bool>, gone: array<Bool>) -> Bool {
    if NotEquals(gone[a], gone[b]) {
      return gone[b];
    }
    if NotEquals(finished[a], finished[b]) {
      return finished[a];
    }
    if finished[a] {
      return ats[a] < ats[b];
    }
    if checkpoints[a] != checkpoints[b] {
      return checkpoints[a] > checkpoints[b];
    }
    if ats[a] != ats[b] {
      return ats[a] < ats[b];
    }
    return who[a] < who[b];
  }

  public static func TandemRaceRules_OrderRacers(who: array<Uint32>, checkpoints: array<Int32>, ats: array<Float>, finished: array<Bool>, gone: array<Bool>) -> array<Int32> {
    let out: array<Int32>;
    let r = 0;
    while r < ArraySize(who) {
      let placed = false;
      let i = 0;
      while i < ArraySize(out) && !placed {
        if VmStubsRaces.Ahead(r, out[i], who, checkpoints, ats, finished, gone) {
          ArrayInsert(out, i, r);
          placed = true;
        }
        i += 1;
      }
      if !placed {
        ArrayPush(out, r);
      }
      r += 1;
    }
    return out;
  }

  public static func TandemRaceRules_FirstNpc(who: array<Uint32>, places: array<Int32>) -> Int32 {
    let first = 1000;
    let i = 0;
    while i < ArraySize(who) && i < ArraySize(places) {
      if (who[i] & 2147483648u) != 0u && places[i] < first {
        first = places[i];
      }
      i += 1;
    }
    return first;
  }

  public static func TandemRaceRules_StandingsWanted(force: Bool, joiners: Int32) -> Bool {
    return joiners != 0 || force;
  }

  public static func TandemRaceRules_BoardSay(force: Bool, same: Bool, lastBoard: Float, now: Float) -> Bool {
    if force {
      return true;
    }
    if same && now - lastBoard < 3.0 {
      return false;
    }
    return !(now - lastBoard < 0.5);
  }

  public static func TandemRaceRules_MaxStandings() -> Int32 {
    return 16;
  }

  public static func TandemRaceRules_RacerFlags(finished: Bool, gone: Bool) -> Int32 {
    return (finished ? 1 : 0) + (gone ? 2 : 0);
  }

  public static func TandemRaceRules_RacerAgo(at: Float, now: Float) -> Float {
    return at > 0.0 ? MaxF(now - at, 0.0) : -1.0;
  }

  public static func TandemRaceRules_TheirsKind(kind: Int32) -> Bool {
    return kind == 2 || kind == 4;
  }

  public static func TandemRaceRules_RewardFresh(phase: Int32, endedAt: Float, now: Float) -> Bool {
    return phase == 2 || (phase == 3 && now - endedAt < 90.0);
  }

  public static func TandemRaceRules_RewardsChanged(which: Int32, current: Int32) -> Bool {
    return which > 0 && which != current;
  }

  public static func TandemRaceRules_PaysJoiner(who: Uint32, you: Uint32, finished: Bool, place: Int32, firstNpc: Int32) -> Bool {
    return who != you && (who & 2147483648u) == 0u && finished && place < firstNpc;
  }

  public static func TandemActivity_StageRaceStandings(who: array<Uint32>, passed: array<Int32>, places: array<Int32>, flags: array<Int32>, agos: array<Float>) -> Void {
    let out = "";
    let i = 0;
    while i < ArraySize(who) {
      out += s"\(i > 0 ? " " : "")\(who[i] & 65535u)\((who[i] & 2147483648u) != 0u ? "n" : ""):\(passed[i]):\(places[i]):\(flags[i]):\(agos[i])";
      i += 1;
    }
    TandemVmSetStr("standings", out);
  }

  public static func TandemActivity_StageRacePoints(points: array<Vector4>) -> Void {}

  // Ours each tick, theirs as heard (kGoneQuiet 3 s, kRouteEvery 2 s,
  // kQuiet 15 s, kInfoEvery 2 s, kOverAfter 60 s, kMaxPoints 64).
  public static func TandemRaceRules_RaceOpen(phase: Int32) -> Bool {
    return phase == 1 || phase == 2;
  }

  public static func TandemRaceRules_SeenRunning(racing: Bool, seenRunning: Float, now: Float) -> Float {
    return racing ? now : seenRunning;
  }

  public static func TandemRaceRules_BegunUnheard(racing: Bool, wasRacing: Bool, phase: Int32) -> Bool {
    return racing && !wasRacing && phase != 1 && phase != 2;
  }

  public static func TandemRaceRules_RaceGone(racing: Bool, phase: Int32, seenRunning: Float, goAt: Float, endedAt: Float, now: Float) -> Bool {
    return !racing && phase == 2 && seenRunning > 0.0 && seenRunning >= goAt && now - seenRunning > 3.0 && endedAt == 0.0;
  }

  public static func TandemRaceRules_Finishes(count: Int32, passed: Int32) -> Bool {
    return count > 0 && passed >= count;
  }

  public static func TandemRaceRules_GoneStep(gone: Bool, finished: Bool, count: Int32, points: Int32) -> Int32 {
    if !gone {
      return 0;
    }
    return finished || count > 0 && points >= count ? 1 : 2;
  }

  public static func TandemRaceRules_KeepsPoint(points: Int32) -> Bool {
    return points < 64;
  }

  public static func TandemRaceRules_CheckpointPassed(fact: Int32, was: Int32, phase: Int32) -> Bool {
    return fact > was && phase == 2;
  }

  public static func TandemRaceRules_RouteLook(route: Int32, points: Int32, routeAt: Float, now: Float) -> Bool {
    return route == 0 && points == 0 && now - routeAt >= 2.0;
  }

  public static func TandemRaceRules_GoneQuiet(phase: Int32, who: Uint32, you: Uint32, gone: Bool, finished: Bool, heardAt: Float, now: Float) -> Bool {
    return phase == 2 && who != you && (who & 2147483648u) == 0u && !gone && !finished && now - heardAt > 15.0;
  }

  public static func TandemRaceRules_InfoDue(lastInfo: Float, now: Float) -> Bool {
    return now - lastInfo >= 2.0;
  }

  public static func TandemRaceRules_RaceOver(endedAt: Float, allDone: Bool, now: Float) -> Bool {
    return endedAt > 0.0 && (allDone || now - endedAt > 60.0);
  }

  public static func TandemRaceRules_InfoStep(starter: Uint32, player: Uint32, following: Uint32, race: Uint32, followingRace: Uint32, phase: Int32) -> Int32 {
    if starter != player || following != 0u && following != starter {
      return 0;
    }
    if following == starter && followingRace == race {
      return 2;
    }
    return phase >= 3 ? 0 : 1;
  }

  public static func TandemRaceRules_CountdownHeard(checkpoint: Int32, countdown: Bool) -> Bool {
    return checkpoint == 1 && !countdown;
  }

  public static func TandemRaceRules_InfoEnded(phase: Int32) -> Bool {
    return phase >= 3;
  }

  public static func TandemRaceRules_GoHeard(phase: Int32, before: Int32) -> Bool {
    return phase == 2 && before != 2;
  }

  public static func TandemRaceRules_GoFor(joined: Int32) -> Int32 {
    if joined == 3 {
      return 1;
    }
    return joined == 1 || joined == 2 ? 2 : 0;
  }

  public static func TandemRaceRules_AtAgo(now: Float, ago: Float, none: Float) -> Float {
    return ago >= 0.0 ? now - ago : none;
  }

  public static func TandemRaceRules_OwnPayDue(paid: Bool, joined: Int32) -> Bool {
    return !paid && (joined == 3 || joined == 4);
  }

  // Each message said: "KIND to TO arg ARG record RECORD".
  public static func TandemActivity_SendRace(kind: Int32, starter: Uint32, to: Uint32, race: Uint32, arg: Int32, checkpoint: Int32, checkpoints: Int32, metres: Float, heading: Float, ago: Float, record: TweakDBID, questHash: Uint32, at: Vector4) -> Void {
    TandemVmSetInt("sends", TandemVmGetInt("sends") + 1);
    TandemVmSetStr("send", s"\(kind) to \(to) arg \(arg) record \(TDBID.ToStringDEBUG(record))");
    if kind == 6 {
      let paid = TandemVmGetStr("paid");
      TandemVmSetStr("paid", paid + (StrLen(paid) > 0 ? " " : "") + s"\(to)@\(arg):\(TDBID.ToStringDEBUG(record))");
    }
  }
}

@addMethod(TandemRaces)
public func VmTestRace(phase: Int32, you: Uint32, now: Float) -> Void {
  this.m_phase = phase;
  this.m_you = you;
  this.m_now = now;
  this.m_race = 7u;
  this.m_count = 5;
}

@addMethod(TandemRaces)
public func VmTestRacer(who: Uint32, checkpoint: Int32, at: Float, finished: Bool, gone: Bool) -> Void {
  let racer = new TandemRacer();
  racer.who = who;
  racer.checkpoint = checkpoint;
  racer.at = at;
  racer.finished = finished;
  racer.out = gone;
  ArrayPush(this.m_racers, racer);
  if who != this.m_you && (who & 2147483648u) == 0u {
    ArrayPush(this.m_joiners, who);
  }
}

@addMethod(TandemRaces)
public func VmTestTick(now: Float) -> Void {
  this.m_game = GetGameInstance();
  this.m_now = now;
  this.m_routeAt = now;
  this.TickOurs();
}

@addMethod(TandemRaces)
public func VmTestOurs(phase: Int32, goAt: Float) -> Void {
  this.m_phase = phase;
  this.m_goAt = goAt;
  this.m_lastInfo = 1000.0;
  let us = new TandemRacer();
  us.who = this.m_you;
  ArrayPush(this.m_racers, us);
}

@addMethod(TandemRaces)
public func VmTestPhase() -> Int32 {
  return this.m_phase;
}

@addMethod(TandemRaces)
public func VmTestPoints() -> Int32 {
  return ArraySize(this.m_points);
}

@addMethod(TandemRaces)
public func VmTestInfo(starter: Uint32, player: Uint32, race: Uint32, phase: Int32, checkpoint: Int32, now: Float) -> Void {
  this.m_game = GetGameInstance();
  this.m_now = now;
  let head: TandemRaceEvent;
  head.starter = starter;
  head.player = player;
  head.race = race;
  head.arg = phase;
  head.checkpoint = checkpoint;
  head.checkpoints = 5;
  head.ago = -1.0;
  head.questHash = 0u;
  head.record = TDBID.None();
  let points: array<Vector4>;
  this.HeardInfo(head, points);
}

@addMethod(TandemRaces)
public func VmTestTheirs() -> String {
  return s"\(this.m_starter):\(this.m_theirRace):\(this.m_theirPhase)";
}

// The racing system: whether a race runs (RacingSystem.IsRaceInProgress).
public class VmRacing extends RacingSystem {
  public let vmRacing: Bool;

  public func IsRaceInProgress() -> Bool {
    return this.vmRacing;
  }

  public func IsAIVehicleRegistered(vehicle: wref<GameObject>) -> Bool {
    return false;
  }

  public static func Set(racing: Bool) -> Void {
    let system = TandemVmGet("GetRacingSystem") as VmRacing;
    if !IsDefined(system) {
      system = new VmRacing();
      TandemVmSet("GetRacingSystem", system);
    }
    system.vmRacing = racing;
  }
}

@addMethod(TandemRaces)
public func VmTestStandings(force: Bool) -> Void {
  this.SayStandings(force);
}

@addMethod(TandemRaces)
public func VmTestReward(reward: TweakDBID, endedAt: Float) -> Void {
  this.m_endedAt = endedAt;
  this.OnReward(reward);
}

public class TandemVmTestRaces {
  // The standings: finished first by time, then checkpoints and who reached
  // its last first, those out last; each with its flags and how long ago.
  public static func TestStandingsOrder() -> Void {
    VmScene.Reset();
    let races = new TandemRaces();
    races.VmTestRace(2, 1u, 100.0);
    races.VmTestRacer(1u, 3, 60.0, false, false);
    races.VmTestRacer(2u, 5, 90.0, true, false);
    races.VmTestRacer(2147483649u, 3, 55.0, false, false);
    races.VmTestRacer(3u, 4, 70.0, false, true);
    races.VmTestStandings(false);
    TandemVmEqualStr(TandemVmGetStr("standings"), "2:5:1:1:10 1n:3:2:0:45 1:3:3:0:40 3:4:4:2:30", "finished, the NPC (its last checkpoint first), us, the one out");
    TandemVmEqualStr(TandemVmGetStr("send"), "5 to 0 arg 0 record ", "the standings message");
  }

  // Said on change, again every 3 s, never twice within 0.5 s; not at all
  // without joiners unless forced.
  public static func TestStandingsPace() -> Void {
    VmScene.Reset();
    let races = new TandemRaces();
    races.VmTestRace(2, 1u, 100.0);
    races.VmTestStandings(false);
    TandemVmEqualInt(TandemVmGetInt("sends"), 0, "no joiners: none");
    races.VmTestRacer(2u, 1, 90.0, false, false);
    races.VmTestStandings(false);
    TandemVmEqualInt(TandemVmGetInt("sends"), 1, "said");
    races.VmTestRace(2, 1u, 101.0);
    races.VmTestStandings(false);
    TandemVmEqualInt(TandemVmGetInt("sends"), 1, "unchanged within 3 s: not again");
    races.VmTestRace(2, 1u, 103.5);
    races.VmTestStandings(false);
    TandemVmEqualInt(TandemVmGetInt("sends"), 2, "3 s on: again");
    races.VmTestRace(2, 1u, 103.7);
    races.VmTestStandings(true);
    TandemVmEqualInt(TandemVmGetInt("sends"), 3, "forced: at once");
  }

  // Our race over: each reward goes once to each partner that finished ahead
  // of every NPC racer.
  public static func TestRewardsPaid() -> Void {
    VmScene.Reset();
    let races = new TandemRaces();
    races.VmTestRace(3, 1u, 120.0);
    races.VmTestRacer(1u, 5, 80.0, true, false);
    races.VmTestRacer(2u, 5, 85.0, true, false);
    races.VmTestRacer(2147483649u, 5, 88.0, true, false);
    races.VmTestRacer(4u, 5, 95.0, true, false);
    races.VmTestReward(t"Items.money", 100.0);
    TandemVmEqualStr(TandemVmGetStr("paid"), "2@2:Items.money", "the partner ahead of the NPC, at its place; not us, not the one behind it");
    races.VmTestReward(t"Items.money", 100.0);
    TandemVmEqualStr(TandemVmGetStr("paid"), "2@2:Items.money", "once");
    races.VmTestRace(3, 1u, 200.0);
    races.VmTestReward(t"Items.other", 100.0);
    TandemVmEqualStr(TandemVmGetStr("paid"), "2@2:Items.money", "100 s after the end: not ours");
  }

  // Ours running: each rise of the HUD's fact is a checkpoint where our V
  // is; the last one is our finish, and with nobody else racing the race is
  // over at the next tick.
  public static func TestOursCheckpointsToTheEnd() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmRacing.Set(true);
    let quests = GameInstance.GetQuestsSystem(GetGameInstance());
    let races = new TandemRaces();
    races.VmTestRace(2, 1u, 10.0);
    races.VmTestOurs(2, 5.0);
    races.VmTestTick(10.0);
    TandemVmEqualInt(races.VmTestPoints(), 0, "no rise: no checkpoint");
    quests.SetFact(n"sq024_current_race_checkpoint_fact_add", 1);
    races.VmTestTick(11.0);
    TandemVmEqualInt(races.VmTestPoints(), 1, "a rise: one checkpoint");
    TandemVmEqualStr(TandemVmGetStr("log"), "races: we passed checkpoint 1/5 (fact 1)", "said");
    races.VmTestTick(11.5);
    TandemVmEqualInt(races.VmTestPoints(), 1, "the same fact: no other");
    let fact = 2;
    while fact <= 5 {
      quests.SetFact(n"sq024_current_race_checkpoint_fact_add", fact);
      races.VmTestTick(11.5 + Cast<Float>(fact));
      fact += 1;
    }
    TandemVmEqualInt(races.VmTestPoints(), 5, "five checkpoints");
    TandemVmAssert(StrContains(TandemVmGetStr("logAll"), "races: we finished our race 7 after"), "our finish at the last");
    TandemVmEqualInt(races.VmTestPhase(), 3, "everyone in it finished: over");
    TandemVmEqualStr(TandemVmGetStr("log"), "races: our race 7 is over", "said");
  }

  // The racing system stops saying a race runs, without its HUD's end: our
  // race is abandoned 3 s on, unfinished; one begun before the session is
  // ours from its first tick.
  public static func TestOursGoneAndBegunUnheard() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmRacing.Set(true);
    let races = new TandemRaces();
    races.VmTestRace(2, 1u, 10.0);
    races.VmTestOurs(2, 5.0);
    races.VmTestTick(10.0);
    VmRacing.Set(false);
    races.VmTestTick(13.0);
    TandemVmEqualInt(races.VmTestPhase(), 2, "3 s quiet: not yet");
    races.VmTestTick(13.1);
    TandemVmEqualInt(races.VmTestPhase(), 4, "gone, unfinished: abandoned");
    TandemVmEqualStr(TandemVmGetStr("log"), "races: our race 7 abandoned", "said");
    VmRacing.Set(true);
    races.VmTestTick(20.0);
    TandemVmEqualInt(races.VmTestPhase(), 2, "a race running we never saw the grid of: ours, running");
    TandemVmAssert(StrContains(TandemVmGetStr("logAll"), "races: our race 8 begins (already running)"), "begun, said");
  }

  // A partner's race: its starter's word followed, one race at a time; the
  // offer said once; another starter's ignored while we follow one; its
  // end said and the race forgotten; a race new to us already over never
  // followed.
  public static func TestTheirsInfo() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let races = new TandemRaces();
    races.VmTestRace(0, 1u, 10.0);
    races.VmTestInfo(5u, 6u, 1u, 1, 0, 10.0);
    TandemVmEqualStr(races.VmTestTheirs(), "0:0:0", "said by another player than its starter: ignored");
    races.VmTestInfo(5u, 5u, 1u, 1, 0, 10.0);
    TandemVmEqualStr(races.VmTestTheirs(), "5:1:1", "followed, on its grid");
    TandemVmEqualInt(TandemVmGetInt("notices"), 1, "offered");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), "Race-Offer: "), "the offer");
    races.VmTestInfo(5u, 5u, 1u, 1, 1, 11.0);
    TandemVmEqualInt(TandemVmGetInt("notices"), 1, "the countdown: not offered again; not joined: no ready");
    races.VmTestInfo(7u, 7u, 3u, 1, 0, 11.0);
    TandemVmEqualStr(races.VmTestTheirs(), "5:1:1", "another starter: ignored");
    races.VmTestInfo(5u, 5u, 1u, 2, 0, 12.0);
    TandemVmEqualStr(races.VmTestTheirs(), "5:1:2", "running");
    races.VmTestInfo(5u, 5u, 1u, 4, 0, 30.0);
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), "Race-Abandoned: "), "abandoned, said");
    TandemVmEqualStr(races.VmTestTheirs(), "0:0:0", "forgotten");
    let notices = TandemVmGetInt("notices");
    races.VmTestInfo(7u, 7u, 3u, 3, 0, 31.0);
    TandemVmEqualStr(races.VmTestTheirs(), "0:0:0", "a race new to us, over: not followed");
    TandemVmEqualInt(TandemVmGetInt("notices"), notices, "nothing said");
  }
}
