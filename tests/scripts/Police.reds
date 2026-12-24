// The police's level for our V (scripts/tandem/Police.reds): what gives it a
// first star.
public abstract class VmStubsPolice {
  // The crime sent to a player's game (0: none sent).
  public static func TandemStreet_SendCrime(player: Uint32, kind: Int32, flags: Int32, attack: Int32, amount: Float, npc: Uint32, car: Uint32, position: Vector4) -> Void {
    TandemVmSetInt("crimeOf", Cast<Int32>(player));
    TandemVmSetInt("crimeKind", kind);
    TandemVmSetInt("crimes", TandemVmGetInt("crimes") + 1);
  }

  public static func TandemStreet_HeatStage(player: Uint32) -> Int32 {
    return TandemVmGetInt(s"heat:\(player)");
  }

  public static func TandemNative_RemoteVitalsFlags(player: Uint32) -> Int32 {
    return TandemVmGetInt(s"vitals:\(player)");
  }

  // As core has it (revive.cpp Calm).
  public static func TandemReviveRules_Calm(flags: Int32) -> Bool {
    return (flags & 1) == 0;
  }

  // Queued from a job, taken by the tick (VmSession).
  public static func TandemStreaming_QueuePoint(kind: Int32, entity: EntityID, other: EntityID, name: CName, position: Vector4, value: Int32) -> Void {
    let session = TandemVmGet("session") as VmSession;
    if !IsDefined(session) {
      return;
    }
    let point: TandemStreamedPoint;
    point.entity = entity;
    point.other = other;
    point.name = name;
    point.x = position.X;
    point.y = position.Y;
    point.z = position.Z;
    point.value = value;
    ArrayPush(session.points, point);
    ArrayPush(session.kinds, kind);
  }
}

// An officer.
public class VmOfficer extends VmNpc {
  public let vmReactions: ref<ReactionManagerComponent>;

  public func GetStimReactionComponent() -> ref<ReactionManagerComponent> {
    return this.vmReactions;
  }

  // It reacts to `source` now, this way.
  public func Reacts(source: ref<GameObject>, behaviour: gamedataOutput) -> Void {
    if !IsDefined(this.vmReactions) {
      this.vmReactions = new ReactionManagerComponent();
    }
    let reaction = new AIReactionData();
    reaction.reactionBehaviorName = behaviour;
    reaction.stimTarget = source;
    this.vmReactions.VmTestReacted(reaction);
  }

  public func IsPrevention() -> Bool {
    return true;
  }

  public static func New(hash: Uint64) -> ref<VmOfficer> {
    let npc = new VmOfficer();
    npc.vmRecord = t"Character.Test";
    TandemVmPlace(npc, EntityID.FromHash(hash), new Vector4(6.0, 0.0, 0.0, 1.0), 0.0);
    return npc;
  }
}

// Kept as vanilla's CacheReaction keeps it: stamped with its end.
@addMethod(ReactionManagerComponent)
public func VmTestReacted(reaction: ref<AIReactionData>) -> Void {
  reaction.recentReactionTimeStamp = EngineTime.ToFloat(GameInstance.GetSimTime(GetGameInstance())) + 120.0;
  ArrayPush(this.m_reactionCache, reaction);
}

// A witness, with what it reacts to.
public class VmWitness extends VmNpc {
  public let vmReactions: ref<ReactionManagerComponent>;

  public func GetStimReactionComponent() -> ref<ReactionManagerComponent> {
    return this.vmReactions;
  }

  public static func New(source: ref<GameObject>, instigator: ref<GameObject>) -> ref<VmWitness> {
    let npc = new VmWitness();
    npc.vmRecord = t"Character.Test";
    TandemVmPlace(npc, EntityID.FromHash(9501ul), new Vector4(8.0, 0.0, 0.0, 1.0), 0.0);
    npc.vmReactions = new ReactionManagerComponent();
    npc.vmReactions.VmTestReacts(source, instigator);
    return npc;
  }
}

public class VmPoliceSystem extends VmTandemSystem {
  public func NpcsSync() -> ref<TandemNpcs> {
    return this.m_npcs;
  }

  public func PlayerOfPuppet(id: EntityID) -> Uint32 {
    let i = 0;
    while i < ArraySize(this.vmPuppets) {
      if this.vmPuppets[i].GetEntityID() == id {
        return this.vmPlayers[i];
      }
      i += 1;
    }
    return 0u;
  }
}

public class TandemVmTestPolice {
  // The game that runs the witness (we are player 1), a partner 2 here.
  private static func WitnessGame(out player: ref<GameObject>, out partner: ref<GameObject>) -> ref<TandemPolice> {
    VmScene.Reset();
    player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    partner = VmScene.Npc(9502ul, t"Character.Test", new Vector4(3.0, 0.0, 0.0, 1.0));
    TandemVmSetInt("started", 1);
    TandemVmSetInt("crimes", 0);
    TandemVmSetInt("notOurArea", 1);
    TandemVmSetTime(100.0);
    let system = new VmPoliceSystem();
    system.Puppet(2u, partner);
    TandemVmSet("system:TandemSystem", system);
    TandemVmSet("system:PreventionSystem", new PreventionSystem());
    let police = new TandemPolice();
    police.VmTestIn(1u);
    return police;
  }

  // Our NPC saw the partner, in an area another game owns: the partner's game is told, our V gets nothing. There the
  // same request gives that V its star, once.
  public static func TestAWitnessNamesWhoDidIt() -> Void {
    let player: ref<GameObject>;
    let partner: ref<GameObject>;
    let police = TandemVmTestPolice.WitnessGame(player, partner);
    TandemVmAssert(police.Witnessed(VmWitness.New(partner, null)), "not our V's");
    TandemVmEqualInt(TandemVmGetInt("crimeOf"), 2, "the partner's game is told");
    TandemVmEqualInt(TandemVmGetInt("crimeKind"), 1, "a witness's call");
    // A shot or a blast: its instigator, whatever its source is.
    TandemVmAssert(police.Witnessed(VmWitness.New(null, partner)), "not our V's either");
    TandemVmEqualInt(TandemVmGetInt("crimes"), 2, "told once each");
    // Our V did it: vanilla's own request, nobody told.
    TandemVmAssert(!police.Witnessed(VmWitness.New(player, null)), "our V's: as alone");
    TandemVmEqualInt(TandemVmGetInt("crimes"), 2, "nobody told");
    // The partner's game: the crime marks its V's act, its request counts.
    let theirs = new PreventionSystem();
    theirs.TandemOwnAct();
    theirs.VmTestWitness();
    TandemVmEqualStr(theirs.VmTestSeen(), "CrimeWitness, place unknown", "the partner's star");
    // Each game's own crowd saw the same deed and calls: still one star, as
    // several callers give alone (a call raises a V at no star only).
    theirs.TandemOwnAct();
    theirs.VmTestWitness();
    theirs.VmTestWitness();
    TandemVmEqualInt(theirs.VmTestStars(), 1, "three calls: one star");
  }

  // Nobody we can name: nobody's star, never our V's by default.
  public static func TestNobodyNamedIsNobodysStar() -> Void {
    let player: ref<GameObject>;
    let partner: ref<GameObject>;
    let police = TandemVmTestPolice.WitnessGame(player, partner);
    let stranger = VmScene.Npc(9503ul, t"Character.Test", new Vector4(4.0, 0.0, 0.0, 1.0));
    TandemVmAssert(police.Witnessed(VmWitness.New(null, null)), "nobody known: not our V's");
    TandemVmAssert(police.Witnessed(VmWitness.New(stranger, null)), "an NPC did it: not our V's");
    // Vanilla names the local V where it knows nobody: only when our V did
    // something just now.
    TandemVmAssert(police.Witnessed(VmWitness.New(null, player)), "named by default: not our V's");
    (TandemVmGet("system:PreventionSystem") as PreventionSystem).TandemOwnAct();
    TandemVmAssert(!police.Witnessed(VmWitness.New(null, player)), "our V did something just now: ours");
    TandemVmEqualInt(TandemVmGetInt("crimes"), 0, "nobody told");
  }

  // It calls once its fright is over: its last fright names the doer, never
  // an older one, a bump, or one of long ago.
  public static func TestAWitnessWhoseFrightIsOver() -> Void {
    let player: ref<GameObject>;
    let partner: ref<GameObject>;
    let police = TandemVmTestPolice.WitnessGame(player, partner);
    let stranger = VmScene.Npc(9504ul, t"Character.Test", new Vector4(4.0, 0.0, 0.0, 1.0));
    TandemVmAssert(police.Witnessed(TandemVmTestPolice.Frightened(partner, gamedataOutput.Bump)), "a bump: not our V's");
    let other = TandemVmTestPolice.Frightened(partner, gamedataOutput.Flee);
    other.vmReactions.VmTestReacted(TandemVmTestPolice.Reaction(stranger, gamedataOutput.Flee));
    TandemVmAssert(police.Witnessed(other), "its last fright was at an NPC");
    TandemVmEqualInt(TandemVmGetInt("crimes"), 0, "neither is the partner's");
    let saw = TandemVmTestPolice.Frightened(partner, gamedataOutput.Panic);
    saw.vmReactions.VmTestReacted(TandemVmTestPolice.Reaction(player, gamedataOutput.CallPolice));
    let long = TandemVmTestPolice.Frightened(partner, gamedataOutput.Panic);
    TandemVmSetTime(120.0);
    TandemVmAssert(police.Witnessed(saw), "not our V's");
    TandemVmEqualInt(TandemVmGetInt("crimeOf"), 2, "the partner's game is told");
    TandemVmAssert(!police.Witnessed(TandemVmTestPolice.Frightened(player, gamedataOutput.Panic)), "a fright at our V: ours");
    TandemVmSetTime(131.0);
    TandemVmAssert(police.Witnessed(long), "31 s on: nobody's");
    TandemVmEqualInt(TandemVmGetInt("crimes"), 1, "told once in all");
  }

  // A fright at a car, its driver gone since: the game names our V where it
  // knows nobody, and our V did something just now. Nobody's star.
  public static func TestAFrightAtACarNamesNobody() -> Void {
    let player: ref<GameObject>;
    let partner: ref<GameObject>;
    let police = TandemVmTestPolice.WitnessGame(player, partner);
    let car = VmScene.Car(9505ul, t"Vehicle.Test", new Vector4(5.0, 0.0, 0.0, 1.0));
    let reaction = TandemVmTestPolice.Reaction(car, gamedataOutput.Panic);
    let attack: stimInvestigateData;
    attack.attackInstigator = player;
    reaction.stimInvestigateData = attack;
    let witness = VmWitness.New(null, null);
    witness.vmReactions = new ReactionManagerComponent();
    witness.vmReactions.VmTestReacted(reaction);
    (TandemVmGet("system:PreventionSystem") as PreventionSystem).TandemOwnAct();
    TandemVmAssert(police.Witnessed(witness), "not our V's");
    TandemVmEqualInt(TandemVmGetInt("crimes"), 0, "nobody told");
  }

  // Its call still running once the mark kept for it is over: the call names
  // our V, its last fright the partner.
  public static func TestACallerSlowOnItsWay() -> Void {
    let player: ref<GameObject>;
    let partner: ref<GameObject>;
    let police = TandemVmTestPolice.WitnessGame(player, partner);
    let caller = TandemVmTestPolice.Frightened(partner, gamedataOutput.Flee);
    let call = TandemVmTestPolice.Reaction(player, gamedataOutput.CallPolice);
    TandemPolice.KeepSaw(caller, TandemPolice.SeenBy(caller), call, null);
    caller.vmReactions.VmTestRuns(call);
    TandemVmSetTime(125.0);
    TandemVmAssert(police.Witnessed(caller), "25 s on: not our V's");
    TandemVmEqualInt(TandemVmGetInt("crimeOf"), 2, "the partner's game is told");
    TandemVmSetTime(140.0);
    TandemVmAssert(police.Witnessed(caller), "40 s on: nobody's, not our V's");
    TandemVmEqualInt(TandemVmGetInt("crimes"), 1, "told once in all");
  }

  private static func Reaction(source: ref<GameObject>, behaviour: gamedataOutput) -> ref<AIReactionData> {
    let reaction = new AIReactionData();
    reaction.reactionBehaviorName = behaviour;
    reaction.stimTarget = source;
    return reaction;
  }

  // One that reacted so, its reaction gone.
  private static func Frightened(source: ref<GameObject>, behaviour: gamedataOutput) -> ref<VmWitness> {
    let witness = VmWitness.New(null, null);
    witness.vmReactions = new ReactionManagerComponent();
    witness.vmReactions.VmTestReacted(TandemVmTestPolice.Reaction(source, behaviour));
    return witness;
  }

  // Our V's throw hurt nobody, and its witness calls long after it began to
  // react: ours still. The throw is no act that lets a star in by itself.
  public static func TestOurThrowAndASlowCaller() -> Void {
    let player: ref<GameObject>;
    let partner: ref<GameObject>;
    let police = TandemVmTestPolice.WitnessGame(player, partner);
    let prevention = TandemVmGet("system:PreventionSystem") as PreventionSystem;
    let before = VmWitness.New(null, player);
    before.vmReactions.VmTestBegan();
    TandemVmSetTime(105.0);
    TandemVmAssert(police.Witnessed(before), "our V did nothing yet: not ours");
    prevention.TandemThrew();
    TandemVmAssert(!prevention.TandemActed(), "a throw lets no star in by itself");
    TandemVmSetTime(108.0);
    let saw = VmWitness.New(null, player);
    saw.vmReactions.VmTestBegan();
    TandemVmAssert(!police.Witnessed(saw), "our V threw: ours");
    TandemVmSetTime(125.0);
    TandemVmAssert(!police.Witnessed(saw), "it calls 17 s on: ours still");
    let late = VmWitness.New(null, player);
    late.vmReactions.VmTestBegan();
    TandemVmAssert(police.Witnessed(late), "it began long after our V's throw: not ours");
    TandemVmSetTime(130.0);
    prevention.TandemThrew();
    TandemVmAssert(police.Witnessed(late), "our V's throw came after: not ours");
    TandemVmEqualInt(TandemVmGetInt("crimes"), 0, "nobody told");
  }

  // A body the partner left: the game names our V, which threw just before.
  public static func TestABodyFoundNamesNobody() -> Void {
    let player: ref<GameObject>;
    let partner: ref<GameObject>;
    let police = TandemVmTestPolice.WitnessGame(player, partner);
    (TandemVmGet("system:PreventionSystem") as PreventionSystem).TandemThrew();
    let finder = VmWitness.New(player, player);
    finder.vmReactions.VmTestStim(gamedataStimType.DeadBody);
    TandemVmAssert(police.Witnessed(finder), "not our V's");
    TandemVmEqualInt(TandemVmGetInt("crimes"), 0, "nobody told");
  }

  // The partner fires near an officer of ours and hits nobody: heard, then
  // seen, that V's game is told once. Unseen for 20 s, in a fight elsewhere,
  // fired by our V or heard by a copy: nobody.
  public static func TestAPartnersShotHeard() -> Void {
    let player: ref<GameObject>;
    let partner: ref<GameObject>;
    let police = TandemVmTestPolice.WitnessGame(player, partner);
    let npcs = new TandemNpcs();
    (TandemSystem.Of(GetGameInstance())).m_npcs = npcs;
    TandemVmSet("session", new VmSession());
    let officer = VmOfficer.New(9621ul);
    let copy = VmOfficer.New(9622ul);
    npcs.VmTestProxy(44u, copy.GetEntityID());
    TandemVmSetInt("officerSees", 1);
    TandemPolice.HeardShot(officer, player, true);
    TandemPolice.HeardShot(copy, partner, true);
    TandemVmSetInt("vitals:2", 1);
    TandemPolice.HeardShot(officer, partner, false);
    TandemVmEqualInt(TandemVmTestPolice.TakeShots(police, 100.0), 0, "ours, a copy's, a fight elsewhere");
    TandemPolice.HeardShot(officer, partner, true);
    TandemVmSetInt("officerSees", 0);
    TandemVmEqualInt(TandemVmTestPolice.TakeShots(police, 100.0), 0, "heard, not seen");
    TandemVmSetInt("officerSees", 1);
    TandemVmEqualInt(TandemVmTestPolice.TakeShots(police, 121.0), 0, "seen too late");
    TandemVmSetInt("vitals:2", 0);
    TandemPolice.HeardShot(officer, partner, false);
    TandemPolice.HeardShot(VmOfficer.New(9623ul), partner, false);
    TandemVmEqualInt(TandemVmTestPolice.TakeShots(police, 122.0), 1, "heard and seen: told once, though two heard");
    TandemVmEqualInt(TandemVmGetInt("crimeOf"), 2, "the one who fired");
    TandemVmEqualInt(TandemVmTestPolice.TakeShots(police, 140.0), 1, "nothing kept");
  }

  // The tick's side at `now`: the shots queued, then who is seen.
  private static func TakeShots(police: ref<TandemPolice>, now: Float) -> Int32 {
    police.VmTestNow(now);
    let causes = TandemStreaming.TakePoints(TandemPointKind.PoliceCause());
    for cause in causes {
      police.Heard(cause);
    }
    police.SeeShooters();
    return TandemVmGetInt("crimes");
  }

  // A crowd's caller is handed the local V as the one it saw: what it
  // reacted to before is what counts.
  public static func TestACrowdsCallerNamesWhomItSaw() -> Void {
    let player: ref<GameObject>;
    let partner: ref<GameObject>;
    let police = TandemVmTestPolice.WitnessGame(player, partner);
    let caller = VmWitness.New(partner, null);
    // The event to one that is no registered caller: no call begun, no mark;
    // its own call later, for our V's deed, is our V's.
    let panic = new AIReactionData();
    panic.reactionBehaviorName = gamedataOutput.Panic;
    panic.stimTarget = player;
    TandemPolice.KeepSaw(caller, TandemPolice.SeenBy(caller), panic, null);
    TandemVmAssert(caller.m_tandemSawAt == 0.0, "no call begun: nothing kept");
    caller.vmReactions.VmTestReacts(player, null);
    TandemVmAssert(!police.Witnessed(caller), "its own call: our V's");
    // The registered one: its call begun, handed the local V.
    caller.vmReactions.VmTestReacts(partner, null);
    let call = new AIReactionData();
    call.reactionBehaviorName = gamedataOutput.CallPolice;
    call.stimTarget = player;
    TandemPolice.KeepSaw(caller, TandemPolice.SeenBy(caller), call, null);
    caller.vmReactions.VmTestReacts(player, null);
    TandemVmAssert(police.Witnessed(caller), "it saw the partner");
    TandemVmEqualInt(TandemVmGetInt("crimeOf"), 2, "the partner's game is told");
    // That call broken off: 20 s on, its next one is for what it sees then.
    TandemVmSetTime(121.0);
    TandemVmAssert(!police.Witnessed(caller), "a later call: our V's");
  }

  // A police turret that opens on the partner: its area's game tells it; the
  // copy of one says nothing. Never our V's either way.
  public static func TestATurretOnAPartner() -> Void {
    let player: ref<GameObject>;
    let partner: ref<GameObject>;
    let police = TandemVmTestPolice.WitnessGame(player, partner);
    TandemVmAssert(police.Engaged(null, partner), "a copy's: not our V's");
    TandemVmEqualInt(TandemVmGetInt("crimes"), 0, "and not ours to tell");
    TandemVmAssert(!police.Engaged(null, player), "on our V: as alone");
    TandemVmSetInt("notOurArea", 0);
    TandemVmAssert(police.Engaged(null, partner), "ours: not our V's");
    TandemVmEqualInt(TandemVmGetInt("crimeOf"), 2, "the partner's game is told");
    TandemVmEqualInt(TandemVmGetInt("crimeKind"), 2, "a fight");
  }

  // An officer we run answers something it saw the partner do, whom nobody
  // hit: that V's game is told once, and gives it the star; ours gets none.
  public static func TestAnOfficersCauseGivesTheDoerAStar() -> Void {
    let player: ref<GameObject>;
    let partner: ref<GameObject>;
    let police = TandemVmTestPolice.WitnessGame(player, partner);
    let npcs = new TandemNpcs();
    (TandemSystem.Of(GetGameInstance())).m_npcs = npcs;
    TandemVmSet("session", new VmSession());
    let ours = VmOfficer.New(9601ul);
    TandemPolice.SawCause(ours, partner);
    TandemPolice.SawCause(VmOfficer.New(9602ul), partner);
    TandemVmEqualInt(TandemVmTestPolice.TakeCauses(police), 1, "told once, though two saw it");
    TandemVmEqualInt(TandemVmGetInt("crimeOf"), 2, "the one who did it");
    TandemVmEqualInt(TandemVmGetInt("crimeKind"), 2, "an officer's fight");
    // On the partner's game: its V's act, so its own copy of that officer
    // counts, once; a second word at a star asks for no other.
    let theirs = new PreventionSystem();
    theirs.TandemOwnAct();
    theirs.VmTestStarted(TandemVmTestPolice.Request(ours));
    TandemVmEqualStr(theirs.VmTestSeen(), "EnterCombat, place known", "the partner's star");
    // Wanted already, as we hear it: nothing to tell.
    TandemVmSetInt("heat:2", 1);
    TandemVmSetTime(130.0);
    TandemPolice.SawCause(ours, partner);
    TandemVmEqualInt(TandemVmTestPolice.TakeCauses(police), 1, "no second word");
  }

  // What names no deed of the partner's tells nobody: a copy's own answer,
  // our V's deed (vanilla's), a bystander's, a ganger that turns.
  public static func TestNoCauseNoWord() -> Void {
    let player: ref<GameObject>;
    let partner: ref<GameObject>;
    let police = TandemVmTestPolice.WitnessGame(player, partner);
    let npcs = new TandemNpcs();
    (TandemSystem.Of(GetGameInstance())).m_npcs = npcs;
    TandemVmSet("session", new VmSession());
    let copy = VmOfficer.New(9603ul);
    npcs.VmTestProxy(43u, copy.GetEntityID());
    TandemPolice.SawCause(copy, partner);
    TandemPolice.SawCause(VmOfficer.New(9604ul), player);
    TandemPolice.SawCause(VmOfficer.New(9605ul), VmScene.Npc(9606ul, t"Character.Test", new Vector4(1.0, 0.0, 0.0, 1.0)));
    TandemPolice.SawCause(VmScene.Npc(9607ul, t"Character.Test", new Vector4(1.0, 0.0, 0.0, 1.0)), partner);
    TandemVmEqualInt(TandemVmTestPolice.TakeCauses(police), 0, "nobody told");
  }

  // An officer on its feet takes its target once its behaviour has run: the
  // V it had just turned to for a deed gets the star; one it only looked
  // into, one of an old deed, and one it fights for an ally's sake do not.
  public static func TestAStandingOfficersTarget() -> Void {
    let player: ref<GameObject>;
    let partner: ref<GameObject>;
    let police = TandemVmTestPolice.WitnessGame(player, partner);
    (TandemSystem.Of(GetGameInstance())).m_npcs = new TandemNpcs();
    TandemVmSet("session", new VmSession());
    let ally = VmOfficer.New(9611ul);
    TandemPolice.TookTarget(ally, partner);
    let curious = VmOfficer.New(9612ul);
    curious.Reacts(partner, gamedataOutput.Investigate);
    TandemPolice.TookTarget(curious, partner);
    let onOurs = VmOfficer.New(9613ul);
    onOurs.Reacts(player, gamedataOutput.Intruder);
    TandemPolice.TookTarget(onOurs, partner);
    TandemPolice.TookTarget(onOurs, player);
    let late = VmOfficer.New(9614ul);
    late.Reacts(partner, gamedataOutput.Intruder);
    TandemVmSetTime(121.0);
    TandemPolice.TookTarget(late, partner);
    TandemVmEqualInt(TandemVmTestPolice.TakeCauses(police), 0, "no deed of the partner's: nobody told");
    let saw = VmOfficer.New(9615ul);
    saw.Reacts(partner, gamedataOutput.Intruder);
    saw.Reacts(player, gamedataOutput.Investigate);
    TandemPolice.TookTarget(saw, partner);
    TandemVmEqualInt(TandemVmTestPolice.TakeCauses(police), 1, "it saw the partner's deed: told");
    TandemVmEqualInt(TandemVmGetInt("crimeOf"), 2, "the one who did it");
  }

  // The tick's side: every cause queued, taken; the crimes sent so far.
  private static func TakeCauses(police: ref<TandemPolice>) -> Int32 {
    let causes = TandemStreaming.TakePoints(TandemPointKind.PoliceCause());
    for cause in causes {
      police.Caused(cause);
    }
    return TandemVmGetInt("crimes");
  }

  // Nobody else here: vanilla's rules, whatever the witness saw.
  public static func TestAloneInASession() -> Void {
    let player: ref<GameObject>;
    let partner: ref<GameObject>;
    let police = TandemVmTestPolice.WitnessGame(player, partner);
    let alone = new VmPoliceSystem();
    TandemVmSet("system:TandemSystem", alone);
    TandemVmAssert(!police.Witnessed(VmWitness.New(null, null)), "as alone");
  }

  private static func Officer(id: Uint64) -> ref<NPCPuppet> {
    return VmScene.Npc(id, t"Character.Test", new Vector4(5.0, 0.0, 0.0, 1.0));
  }

  private static func Request(officer: ref<GameObject>) -> ref<PreventionCombatStartedRequest> {
    let request = new PreventionCombatStartedRequest();
    request.requester = officer;
    request.requesterPosition = new Vector4(5.0, 0.0, 0.0, 1.0);
    return request;
  }

  // round-1, 2026-12-24 (pair-shared-anger-handover): two officers the host
  // ran came into the partner's sight beside a fight; their copies took its V
  // as their target before their brains were off, and it got a star.
  public static func TestAnOfficersCopyGivesNoStar() -> Void {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    TandemVmSetInt("started", 1);
    TandemVmSetTime(100.0);
    let system = new TandemSystem();
    TandemVmSet("system:TandemSystem", system);
    system.m_you = 4u;
    system.m_npcs = new TandemNpcs();
    let copy = TandemVmTestPolice.Officer(9401ul);
    let ours = TandemVmTestPolice.Officer(9402ul);
    system.m_npcs.VmTestProxy(43u, copy.GetEntityID());
    let prevention = new PreventionSystem();
    prevention.VmTestStarted(TandemVmTestPolice.Request(copy));
    TandemVmEqualStr(prevention.VmTestSeen(), "no star asked, place unknown", "the copy's own reaction: nothing");
    TandemVmAssert(prevention.TandemCopysOwn(copy), "a copy, our V idle: its own reaction");
    TandemVmAssert(!prevention.TandemCopysOwn(ours), "an officer we run: vanilla's rules");
    TandemVmAssert(!prevention.TandemCopysOwn(null), "nobody: vanilla's");
    // Its own game says our V fought it (a Crime marks the act).
    prevention.TandemOwnAct();
    TandemVmAssert(!prevention.TandemCopysOwn(copy), "our V did it: counted");
    TandemVmSetTime(111.0);
    TandemVmAssert(prevention.TandemCopysOwn(copy), "11 s later: its own reaction again");
    // Our V hit it, however lightly: not its own doing (the hit itself is
    // stamped where it is dealt: TandemVmTestAnger).
    copy.m_tandemOwnHitAt = 90.0;
    TandemVmAssert(!prevention.TandemCopysOwn(copy), "a copy our V hit: counted");
    prevention.VmTestStarted(TandemVmTestPolice.Request(copy));
    TandemVmEqualStr(prevention.VmTestSeen(), "EnterCombat, place known", "vanilla's request ran");
    copy.m_tandemOwnHitAt = 0.0;
    // Wanted already: the fight is our V's too.
    prevention.VmTestStage(EPreventionHeatStage.Heat_1);
    TandemVmAssert(!prevention.TandemCopysOwn(copy), "wanted: vanilla's rules");
  }
}

@addMethod(PreventionSystem)
public func VmTestStarted(request: ref<PreventionCombatStartedRequest>) -> Void {
  this.OnCombatStartedRequest(request);
}

// What vanilla made of the requests: the first star it would ask for (the
// pipeline behind it needs the game), and whether it knows where our V is.
@addMethod(PreventionSystem)
public func VmTestSeen() -> String {
  let star = Equals(this.m_heatChangeReason, "") ? "no star asked" : this.m_heatChangeReason;
  return s"\(star), place \(this.m_policeKnowsPlayerLocation ? "known" : "unknown")";
}

@replaceMethod(PreventionSystem)
private final func HeatPipeline(heatChangeReason: String) -> Void {
  this.m_heatChangeReason = heatChangeReason;
  this.m_heatStage = IntToEPreventionHeatStage(EnumInt(this.m_heatStage) + 1);
}

@replaceMethod(PreventionSystem)
private final func UpdateStarState() -> Void {}

@replaceMethod(PreventionSystem)
public final const func CanPreventionReactToInput() -> Bool {
  return true;
}

@addMethod(PreventionSystem)
public func VmTestStars() -> Int32 {
  return EnumInt(this.m_heatStage);
}

@addMethod(PreventionSystem)
public func VmTestStage(stage: EPreventionHeatStage) -> Void {
  this.m_heatStage = stage;
}

@addMethod(PreventionSystem)
public func VmTestWitness() -> Void {
  this.OnCrimeWitnessRequest(new PreventionCrimeWitnessRequest());
}

@addMethod(TandemPolice)
public func VmTestIn(you: Uint32) -> Void {
  this.m_game = GetGameInstance();
  this.m_you = you;
}

@addMethod(TandemPolice)
public func VmTestNow(now: Float) -> Void {
  this.m_now = now;
}

// (IsAgentVisible is the engine's.)
@replaceMethod(TandemPolice)
private func OfficerSees(officer: EntityID, shooter: EntityID) -> Bool {
  return TandemVmGetInt("officerSees") == 1;
}

@addMethod(ReactionManagerComponent)
public func VmTestStim(stim: gamedataStimType) -> Void {
  this.m_activeReaction.stimType = stim;
}

// Its reaction begins now, as vanilla's CacheReaction stamps it.
@addMethod(ReactionManagerComponent)
public func VmTestBegan() -> Void {
  this.m_activeReaction.recentReactionTimeStamp = EngineTime.ToFloat(GameInstance.GetSimTime(GetGameInstance())) + 120.0;
}

@addMethod(ReactionManagerComponent)
public func VmTestRuns(reaction: ref<AIReactionData>) -> Void {
  this.m_activeReaction = reaction;
}

@addMethod(ReactionManagerComponent)
public func VmTestReacts(source: ref<GameObject>, instigator: ref<GameObject>) -> Void {
  this.m_activeReaction = new AIReactionData();
  this.m_activeReaction.stimTarget = source;
  let attack: stimInvestigateData;
  attack.attackInstigator = instigator;
  this.m_activeReaction.stimInvestigateData = attack;
}
