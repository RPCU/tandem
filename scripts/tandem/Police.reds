// Police and wanted level (docs/architecture/police.md). Heat is per player:
// each game's own prevention system scores its own V's crimes and owns that
// V's wanted level, its stars and its chase timers, exactly as alone. What
// co-op adds:
// - every game says its V's level (TandemStreet.SendHeat), for the others;
// - only the owner of an area spawns police there (TandemArea): a game
//   that follows keeps its prevention system but not its spawns, and the
//   owner answers a remote V's heat with units, cars and (at five stars)
//   a MaxTac AV of its own, hostile to that V's puppet alone;
// - a crime only the owner's game can see (its NPCs calling the police on
//   a puppet) is never blamed on the owner's V: it is told to the
//   offender's game (TandemStreet.SendCrime), which scores it as its own;
// - police see a remote V through the owner's senses: the offender's game
//   feeds its prevention system with what the owner's NPCs detect.

// A remote V's shot one of our officers heard: the star when it sees who fired.
public class TandemHeardShot {
  public let cause: TandemStreamedPoint;
  public let at: Float;
}

// A unit the owner's game spawned for a remote player's heat: on foot, or
// the crew of one of its cars, or the MaxTac of its AV.
public class TandemPoliceUnit {
  public let id: EntityID;
  public let player: Uint32;
  public let since: Float;
  public let stoodDownAt: Float;
  // The car or AV it came in (none for a unit on foot).
  public let vehicle: EntityID;
  // When it was enlisted, on the engine clock our V's hits are stamped
  // with (TandemPolice.OwnHitAt).
  public let enlistedAt: Float;
  // Our V hit it since: it may fight our V, as any NPC our V attacks.
  public let provoked: Bool;
  // It was kept off our V last tick (our V not wanted, not provoked).
  public let spared: Bool;
  // It has been taken off our V at least once (logged once).
  public let keptOff: Bool;
}

// A unit Police.reds sent or turned after a remote V's puppet that our V
// has not attacked: the AI's target selection keeps our V off it while our
// V is not wanted (Threats.reds, TandemPolice.SparesOurV). Written on the
// game thread, read on the AI's job threads.
@addField(NPCPuppet)
public let m_tandemSparesV: Bool;

// When our V last hit it, on the engine clock (Npcs.NoteOwnHit, from
// Combat.reds' DealDamages): vanilla's GetReceivedDamageByPlayerLastTimeStamp
// keeps only the last frame's hits (ProcessDamageReceived clears its history
// on a later frame's damage, final.reds:12820), so a remote V's hit on the
// same officer erased ours before a police tick read it.
@addField(NPCPuppet)
public let m_tandemOwnHitAt: Float;

// A police car or MaxTac AV the owner's game spawned for a remote player's
// heat.
public class TandemPoliceCar {
  public let id: EntityID;
  public let player: Uint32;
  public let record: TweakDBID;
  public let av: Bool;
  // A roadblock ahead of that V (item 10): placed across the road, its
  // crew out beside it, never sent after the puppet.
  public let roadblock: Bool;
  public let since: Float;
  public let stoodDownAt: Float;
  // When it was last told to chase the puppet.
  public let chasedAt: Float;
  // Where it goes out of the V's sight, once its physics are ready for a
  // teleport (TandemVehicles.Teleport): placed on a later tick.
  public let placePending: Bool;
  public let placeAt: Vector4;
  public let placeTurn: EulerAngles;
}

public class TandemPolice {
  private let m_game: GameInstance;
  // Police cars and the AV for a remote V (`police cars off`: a test's switch).
  private let m_carsOn: Bool = true;
  private let m_now: Float;
  private let m_you: Uint32;
  // Our V's level and star state as last sent (-1: not yet).
  private let m_sentStage: Int32;
  private let m_sentState: Int32;
  private let m_last: Float;
  // Following: the host's police that see our V now (their proxies' ids),
  // and the body each was registered with (unregistered by that body: a
  // proxy handed over to us, or gone from the NPC map, is no proxy to look
  // up any more and stayed registered).
  private let m_viewers: array<Uint32>;
  // We followed another owner's police (Watch ran since our game last ran
  // the area).
  private let m_watched: Bool;
  private let m_viewerBodies: array<EntityID>;
  // ...and whether any does now: read by the prevention system's own "police
  // in combat with the player" (PoliceAgentRegistry, below), on any thread.
  private let m_ownersSee: Bool;
  // Owner: units out for remote players, spawn requests on their way (the
  // spawn system's tickets, and whom each is for), the request for spawn
  // points on its way (0: none) and when the next may go.
  private let m_units: array<ref<TandemPoliceUnit>>;
  private let m_tickets: array<Uint32>;
  private let m_ticketPlayers: array<Uint32>;
  // What each ticket is (0 a unit on foot, 1 a car, 2 an AV) and, for a
  // car, the point out of its V's sight it goes to (zero: none).
  private let m_ticketKinds: array<Int32>;
  private let m_ticketPoints: array<Vector4>;
  // For a roadblock, the car's forward across the road there.
  private let m_ticketWays: array<Vector4>;
  private let m_pointsFor: Uint32;
  private let m_pointsAt: Float;
  private let m_nextDispatch: Float;
  // What the request for points is for (0 units, 1 a car, 2 an AV), and the
  // car's record and crew.
  private let m_pointsKind: Int32;
  private let m_pointsVehicle: TweakDBID;
  private let m_pointsCrew: array<TweakDBID>;
  // Which search a car's place is on (TandemPolice.CarSearch): the next one
  // after a search that found nothing, back to the first after a car.
  private let m_carSearch: Int32;
  // Roadblocks (item 10): when the next may be asked for (the level's
  // cooldown), and what the request for a place was made from: that V's
  // car's place and forward, the point ahead looked around, the range's
  // near end.
  private let m_nextRoadblock: Float;
  private let m_roadblockFrom: Vector4;
  private let m_roadblockForward: Vector4;
  private let m_roadblockAskedAt: Float;
  private let m_roadblockTurn: Float;
  private let m_roadblockOrigin: Vector4;
  private let m_roadblockAhead: Float;
  // The try under way (TandemTrafficRules.RoadblockAhead): a try that found
  // no place looks nearer at the next tick.
  private let m_roadblockTry: Int32;
  // Rounds in a row (every try) that found no place.
  private let m_roadblockMissed: Int32;
  // Owner: police cars and AVs out for remote players, when the next car
  // may be asked for, the players an AV came for at this level 5 (one
  // each), whether we asked the spawn system to look for roads (it only
  // does while someone asks, and the prevention system asks only while our
  // own V is chased), and whether our own V was chased last time.
  private let m_cars: array<ref<TandemPoliceCar>>;
  private let m_nextCar: Float;
  private let m_avFor: array<Uint32>;
  private let m_roads: Bool;
  private let m_wasChased: Bool;
  // Owner: each remote player's level as last acted on.
  private let m_heatPlayers: array<Uint32>;
  private let m_heatStages: array<Int32>;
  // When each player's game was last told of a cause (Caused).
  private let m_causePlayers: array<Uint32>;
  private let m_causeAt: array<Float>;
  // Shots of remote Vs our officers heard, not seen yet (HeardShot).
  private let m_heardShots: array<ref<TandemHeardShot>>;
  // Owner: when a remote V was last wanted in our area, or units or cars of
  // ours were out for one (Answering).
  private let m_answeredAt: Float;

  public static func Of(game: GameInstance) -> ref<TandemPolice> {
    let system = GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemSystem") as TandemSystem;
    return IsDefined(system) ? system.Police() : null;
  }

  // In a session where another game runs the world around our V: our own
  // prevention system keeps the score, the stars and the timers, and
  // spawns nothing.
  public static func Follows(game: GameInstance) -> Bool {
    let system = GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemSystem") as TandemSystem;
    return IsDefined(system) && system.You() != 0u && !TandemArea.Owns();
  }

  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
    TandemStreaming.TakePoints(TandemPointKind.PoliceCause());
    this.m_sentStage = -1;
    this.m_sentState = -1;
    this.m_answeredAt = -1000.0;
  }

  private func Prevention() -> ref<PreventionSystem> {
    return GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"PreventionSystem") as PreventionSystem;
  }

  // (test) "police off|on": our lock source on the prevention system, the
  // way quests switch it (the prevention system's OnTogglePreventionSystem).
  public static func Switch(police: ref<PreventionSystem>, on: Bool) -> Void {
    let request = new TogglePreventionSystem();
    request.sourceName = n"TandemTest";
    request.isActive = on;
    police.QueueRequest(request);
  }

  public func Tick(now: Float, you: Uint32, system: ref<TandemSystem>) -> Void {
    this.m_now = now;
    this.m_you = you;
    if you == 0u || now - this.m_last < 0.25 {
      return;
    }
    this.m_last = now;
    this.SendOurs();
    let causes = TandemStreaming.TakePoints(TandemPointKind.PoliceCause());
    for cause in causes {
      if cause.value == 0 {
        this.Caused(cause);
      } else {
        this.Heard(cause);
      }
    }
    this.SeeShooters();
    if TandemArea.Owns() {
      this.Unwatch();
      this.Answer(system);
    } else {
      this.Watch(system);
    }
  }

  // The session is over: nobody is wanted but by their own game, and the
  // units we sent after the others go the game's way.
  public func End() -> Void {
    // (Before the proxies go: TandemSystem.EndStreet runs before the NPCs
    // end.) Our own prevention system is the single-player one again.
    this.Unwatch();
    for unit in this.m_units {
      this.StandDown(unit);
    }
    for car in this.m_cars {
      this.StandDownCar(car);
    }
    this.Roads(false);
    ArrayClear(this.m_units);
    ArrayClear(this.m_cars);
    ArrayClear(this.m_avFor);
    ArrayClear(this.m_tickets);
    ArrayClear(this.m_ticketPlayers);
    ArrayClear(this.m_ticketKinds);
    ArrayClear(this.m_ticketPoints);
    ArrayClear(this.m_ticketWays);
    ArrayClear(this.m_heatPlayers);
    ArrayClear(this.m_heatStages);
    this.m_pointsFor = 0u;
    this.m_sentStage = -1;
    this.m_sentState = -1;
    this.m_answeredAt = -1000.0;
  }

  // (test) "police deed NPC PLAYER": NPC, one of ours, sees that player's V
  // commit a crime (the game's own stimulus, from the puppet straight to it);
  // "police throw NPC": our V's grenade goes off by it and hurts nobody (the
  // throw's mark and its stimulus, no grenade); "police shot": our V's gunshot
  // is heard as ShootEvents gives it out, nothing hit;
  // "police saw NPC": how it reacted and whom it fights; "police call NPC":
  // it calls the police, as its behaviour's CallPolice does.
  private func DeedCommand(command: String, system: ref<TandemSystem>) -> Void {
    if Equals(command, "police shot") {
      let player = GetPlayer(this.m_game);
      player.GetStimBroadcasterComponent().TriggerSingleBroadcast(player, gamedataStimType.Gunshot, player.GetGunshotRange());
      TandemNative.Log("police test: our V's shot heard, nothing hit");
      return;
    }
    let words = StrSplit(command, " ");
    let npc = StringToInt(words[2]);
    let npcs = system.NpcsSync();
    let body = IsDefined(npcs) ? npcs.ProxyBody(npcs.EntityOfNpc(Cast<Uint32>(npc))) as ScriptedPuppet : null;
    if !IsDefined(body) {
      TandemNative.Log(s"police test: no npc \(npc) here");
      return;
    }
    if Equals(words[1], "deed") {
      let player = ArraySize(words) > 3 ? StringToInt(words[3]) : 0;
      let doer = system.PuppetOf(Cast<Uint32>(player));
      // (A passer-by only glances at CrimeWitness, which has no fear tag.)
      StimBroadcasterComponent.SendStimDirectly(doer, body.IsPrevention() ? gamedataStimType.CrimeWitness : gamedataStimType.CombatHit, body);
      TandemNative.Log(s"police test: npc \(npc) sees a crime of player \(player) (puppet here: \(IsDefined(doer)))");
    } else if Equals(words[1], "throw") {
      let attack: stimInvestigateData;
      attack.attackInstigator = GetPlayer(this.m_game);
      this.Prevention().TandemThrew();
      body.GetStimBroadcasterComponent().SendDrirectStimuliToTarget(body, gamedataStimType.Explosion, body, attack);
      TandemNative.Log(s"police test: npc \(npc) sees our V's grenade go off, nobody hurt");
    } else if Equals(words[1], "call") {
      let elsewhere = this.Witnessed(body);
      if !elsewhere {
        PreventionSystem.CrimeWitnessRequestToPreventionSystem(this.m_game, body.GetWorldPosition());
      }
      TandemNative.Log(s"police test: npc \(npc) called the police: \(elsewhere ? "not on our V" : "on our V")");
    } else {
      let ai = body.GetAIControllerComponent();
      let target: wref<GameObject> = null;
      if IsDefined(ai) {
        target = FromVariant<wref<GameObject>>(ai.GetBehaviorArgument(n"CombatTarget"));
      }
      let fights = IsDefined(target) ? system.PlayerOfPuppet(target.GetEntityID()) : 0u;
      let seen = "";
      let reactions = body.GetStimReactionComponent();
      if IsDefined(reactions) {
        let last = reactions.GetReactionCache();
        for reaction in last {
          let to = IsDefined(reaction.stimTarget) ? system.PlayerOfPuppet(reaction.stimTarget.GetEntityID()) : 0u;
          seen += s" \(EnumValueToString("gamedataOutput", Cast<Int64>(EnumInt(reaction.reactionBehaviorName)))) to player \(to),";
        }
      }
      TandemNative.Log(s"police test: npc \(npc) fights player \(fights) (a target: \(IsDefined(target))); reacted:\(seen) end");
    }
  }

  // (test, tools/game.sh cmd police ...)
  public func Command(command: String, system: ref<TandemSystem>) -> Void {
    let police = this.Prevention();
    if !IsDefined(police) {
      return;
    }
    if StrBeginsWith(command, "police cars ") {
      this.m_carsOn = Equals(command, "police cars on");
      TandemNative.Log(s"police: cars and the AV for the others \(this.m_carsOn ? "on" : "off")");
      return;
    }
    if Equals(command, "police shot") || StrBeginsWith(command, "police throw ") || StrBeginsWith(command, "police deed ") || StrBeginsWith(command, "police saw ") || StrBeginsWith(command, "police call ") {
      this.DeedCommand(command, system);
      return;
    }
    if StrBeginsWith(command, "police heat") {
      // The quests' own request: our V is wanted at this level, here.
      let level = StrLen(command) > 12 ? StringToInt(StrAfterFirst(command, "heat ")) : 1;
      let request = new SetWantedLevel();
      request.m_wantedLevel = IntEnum<EPreventionHeatStage>(Clamp(level, 0, 5));
      request.m_forcePlayerPositionAsLastCrimePoint = true;
      police.QueueRequest(request);
      TandemNative.Log(s"police: our wanted level asked: \(level)");
    } else if Equals(command, "police calm") {
      let calm = new PreventionForceDeescalateRequest();
      calm.fakeBlinkingDuration = 0.5;
      calm.telemetryInfo = "tandem test";
      police.QueueRequest(calm);
      TandemNative.Log("police: asked to stand down");
    } else if Equals(command, "police off") || Equals(command, "police on") {
      // The quests' own switch (TogglePreventionSystem, a lock source
      // of ours: the police stay away while any source holds it): a
      // street gunfight's shots drew NCPD into a test's fight
      // (pair-car-gunfight-guest, 2026-12-06). The lock is saved with the
      // game: test reset lifts ours (TestReset.reds).
      TandemPolice.Switch(police, Equals(command, "police on"));
      TandemNative.Log(s"police: \(Equals(command, "police on") ? "on again" : "off") for the test (enabled before: \(police.IsSystemEnabled()))");
    } else {
      let others = "";
      for player in system.PuppetPlayers() {
        others += s" player \(player): \(TandemStreet.HeatStage(player)) (state \(TandemStreet.HeatState(player)))";
      }
      let role = TandemArea.Owns() ? "we answer the others' heat" : "we follow: our own spawns are off";
      let hostile = this.HostileToOurV();
      let cars = 0;
      let avs = 0;
      for car in this.m_cars {
        if car.av {
          avs += 1;
        } else {
          cars += 1;
        }
      }
      // (The last: the prevention system's own list, read from it.)
      let proxies = police.TandemProxyViewers(system.Npcs());
      TandemNative.Log(s"police report: our wanted level \(police.GetHeatStageAsInt()) (state \(EnumInt(police.GetStarState()))), \(role);\(others); \(ArraySize(this.m_units)) unit(s) out for the others (\(hostile) on our V), \(cars) car(s), \(avs) AV(s), \(ArraySize(this.m_tickets)) on their way, \(ArraySize(this.m_viewers)) of the host's police see our V, \(proxies) proxy viewer(s) in our prevention system");
    }
  }

  // ---- every game: our own V's heat ----

  private func SendOurs() -> Void {
    let police = this.Prevention();
    if !IsDefined(police) {
      return;
    }
    let stage = Cast<Int32>(police.GetHeatStageAsInt());
    let state = EnumInt(police.GetStarState());
    if stage == this.m_sentStage && state == this.m_sentState {
      return;
    }
    this.m_sentStage = stage;
    this.m_sentState = state;
    TandemStreet.SendHeat(stage, state);
    TandemNative.Log(s"police: our wanted level \(stage) (state \(state))");
  }

  // The owner of our area saw our puppet commit a crime: our own prevention
  // system scores it, as if its own NPCs had seen our V do it.
  public static func OnCrime(game: GameInstance, event: TandemStreetEvent) -> Void {
    let player = GetPlayer(game);
    if !IsDefined(player) {
      return;
    }
    let system = GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemSystem") as TandemSystem;
    let victim: ref<GameObject>;
    if IsDefined(system) && event.npc != 0u {
      // (A native proxy, our own body handed over in place, is no spawned entity.)
      let npcs = system.NpcsSync();
      victim = IsDefined(npcs) ? npcs.ProxyBody(system.ProxyOfNpc(event.npc)) as GameObject : null;
    }
    TandemNative.Log(s"police: crime seen by the area's owner: kind \(event.reason), npc \(event.npc), flags \(event.flags)");
    // Ours, whoever else is chased here (PreventionSystem.TandemNotOurs).
    let prevention = GameInstance.GetScriptableSystemsContainer(game).Get(n"PreventionSystem") as PreventionSystem;
    if IsDefined(prevention) {
      prevention.TandemOwnAct();
    }
    if event.reason == 1 {
      PreventionSystem.CrimeWitnessRequestToPreventionSystem(game, player.GetWorldPosition());
    } else if event.reason == 2 {
      PreventionSystem.CombatStartedRequestToPreventionSystem(game, IsDefined(victim) ? victim : player);
    } else if IsDefined(victim) {
      PreventionSystem.CreateNewDamageRequest(game, victim, IntEnum<gamedataAttackType>(event.attack), event.amount, event.reason == 4);
    } else {
      PreventionSystem.CrimeWitnessRequestToPreventionSystem(game, player.GetWorldPosition());
    }
  }

  // ---- following: the owner's police and our V ----

  // The owner's police see our V when its NPCs have detected it
  // (NpcStates.detected): our prevention system hears it from their proxies
  // as it would from its own units' senses (active or grey stars, the
  // last known position).
  private func Watch(system: ref<TandemSystem>) -> Void {
    let police = this.Prevention();
    let npcs = system.Npcs();
    if !IsDefined(police) || !IsDefined(npcs) {
      return;
    }
    this.m_watched = true;
    let chased = police.IsChasingPlayer();
    let bit = TandemPolice.BitOf(this.m_you);
    let seen: array<Uint32>;
    let bodies: array<EntityID>;
    if chased {
      for npc in npcs.ProxyIds() {
        if (TandemNative.NpcDetected(npc) & bit) != 0 {
          let id = system.ProxyOfNpc(npc);
          let body = npcs.ProxyBody(id) as ScriptedPuppet;
          if IsDefined(body) && body.IsPrevention() {
            ArrayPush(seen, npc);
            ArrayPush(bodies, id);
            if !ArrayContains(this.m_viewers, npc) {
              PreventionSystem.RegisterAsViewerToPreventionSystem(this.m_game, body);
            }
          }
        }
      }
    }
    let i = 0;
    while i < ArraySize(this.m_viewers) {
      if !ArrayContains(seen, this.m_viewers[i]) {
        this.Unregister(this.m_viewerBodies[i]);
      }
      i += 1;
    }
    this.m_viewers = seen;
    this.m_viewerBodies = bodies;
    this.m_ownersSee = ArraySize(seen) > 0;
  }

  private func Unregister(id: EntityID) -> Void {
    let body = GameInstance.FindEntityByID(this.m_game, id) as ScriptedPuppet;
    if IsDefined(body) {
      PreventionSystem.UnRegisterAsViewerToPreventionSystem(this.m_game, body);
    }
  }

  // Following: the area owner's officers have our V detected now (their
  // senses on the owner's game). Reads only, from any thread.
  public static func OwnersPoliceSee(game: GameInstance) -> Bool {
    let police = TandemPolice.Of(game);
    return IsDefined(police) && police.m_ownersSee;
  }

  // Every proxy we registered as seeing our V, unregistered: our game runs
  // the area again (Watch no longer runs to drop them, and a body still in
  // our world kept our stars from ever going grey), or the session ends.
  private func Unwatch() -> Void {
    this.m_ownersSee = false;
    // Said once as our game takes the area back, none left too (its own
    // watch may have dropped them already: pair-police-area, b32).
    if ArraySize(this.m_viewers) == 0 {
      if this.m_watched {
        this.m_watched = false;
        TandemNative.Log("police: 0 of the other owner's police no longer see our V for our prevention system");
      }
      return;
    }
    this.m_watched = false;
    for id in this.m_viewerBodies {
      this.Unregister(id);
    }
    TandemNative.Log(s"police: \(ArraySize(this.m_viewers)) of the other owner's police no longer see our V for our prevention system");
    ArrayClear(this.m_viewers);
    ArrayClear(this.m_viewerBodies);
    this.m_ownersSee = false;
  }

  public static func BitOf(player: Uint32) -> Int32 {
    let bit = 1;
    let p = 1u;
    while p < player && p < 8u {
      bit *= 2;
      p += 1u;
    }
    return bit;
  }

  // ---- owner: a remote V's heat ----

  // How many units are out for a level (on foot, around the puppet): the
  // game's own fallback when no police car can reach its V.
  private static func UnitsFor(stage: Int32) -> Int32 {
    if stage <= 0 {
      return 0;
    }
    if stage >= 5 {
      return 6;
    }
    return stage + 1;
  }

  // What the game spawns on foot at a level here: the district's heat data
  // (the prevention system's preset, PreventionData.NCPD before it has
  // one). The script's failsafe records, Character.prevention_unit_tier1/2/3,
  // are not in 2.50's TweakDB: a spawn of one always fails.
  private func HeatData(stage: Int32) -> wref<PreventionHeatData_Record> {
    let police = this.Prevention();
    let preset: wref<DistrictPreventionData_Record>;
    if IsDefined(police) {
      preset = police.TandemPreset();
    }
    let heat = TandemPolice.HeatOf(preset, stage);
    if !IsDefined(heat) || heat.GetUnitRecordsPoolCount() == 0 {
      heat = TandemPolice.HeatOf(TweakDBInterface.GetDistrictPreventionDataRecord(t"PreventionData.NCPD"), stage);
    }
    return heat;
  }

  private static func HeatOf(preset: wref<DistrictPreventionData_Record>, stage: Int32) -> wref<PreventionHeatData_Record> {
    if !IsDefined(preset) || stage <= 0 {
      return null;
    }
    if stage == 1 {
      return preset.Heat1();
    }
    if stage == 2 {
      return preset.Heat2();
    }
    if stage == 3 {
      return preset.Heat3();
    }
    if stage == 4 {
      return preset.Heat4();
    }
    return preset.Heat5();
  }

  // As many characters from the level's pool, drawn by weight as the
  // game's own fallback does (PreventionSystem.GetCharacterRecordFromPool).
  private static func DrawRecords(heat: wref<PreventionHeatData_Record>, count: Int32) -> array<TweakDBID> {
    let out: array<TweakDBID>;
    let pool: array<wref<PreventionUnitPoolData_Record>>;
    heat.UnitRecordsPool(pool);
    let sum = 0.0;
    for entry in pool {
      if IsDefined(entry) {
        sum += MaxF(entry.Weight(), 0.0);
      }
    }
    let n = 0;
    while n < count {
      let pick = RandRangeF(0.0, sum);
      let seen = 0.0;
      let chosen = TDBID.None();
      let last = TDBID.None();
      for entry in pool {
        let character: wref<Character_Record> = null;
        if IsDefined(entry) {
          character = entry.CharacterRecord();
        }
        if IsDefined(character) && !TDBID.IsValid(chosen) {
          last = character.GetID();
          seen += MaxF(entry.Weight(), 0.0);
          if pick < seen {
            chosen = last;
          }
        }
      }
      if !TDBID.IsValid(chosen) {
        // Weights of zero, or the draw at the very end: the last one.
        chosen = last;
      }
      if TDBID.IsValid(chosen) {
        ArrayPush(out, chosen);
      }
      n += 1;
    }
    return out;
  }

  private func Answer(system: ref<TandemSystem>) -> Void {
    // Units that died, or went with their part of the world.
    let alive: array<ref<TandemPoliceUnit>>;
    for unit in this.m_units {
      let body = GameInstance.FindEntityByID(this.m_game, unit.id) as ScriptedPuppet;
      if IsDefined(body) && !body.IsDead() && (unit.stoodDownAt == 0.0 || this.m_now - unit.stoodDownAt < 20.0) {
        ArrayPush(alive, unit);
      } else if IsDefined(body) && !body.IsDead() {
        // Stood down and walked off for a while: the game takes it away.
        GameInstance.GetPreventionSpawnSystem(this.m_game).RequestDespawn(unit.id);
      }
    }
    this.m_units = alive;
    this.Spare();
    // Cars and AVs: wrecked, gone, or stood down and driven off for a
    // while (the game takes them away with whoever is still aboard).
    let cars: array<ref<TandemPoliceCar>>;
    for car in this.m_cars {
      let body = GameInstance.FindEntityByID(this.m_game, car.id) as VehicleObject;
      if !IsDefined(body) {
        TandemNative.Log(s"police: \(TandemPolice.KindOf(car)) for player \(car.player) gone");
      } else if body.IsDestroyed() {
        TandemNative.Log(s"police: \(TandemPolice.KindOf(car)) for player \(car.player) destroyed");
      } else if car.stoodDownAt == 0.0 || this.m_now - car.stoodDownAt < 20.0 {
        if car.placePending && TandemVehicles.Teleport(this.m_game, body, car.placeAt, car.placeTurn) {
          car.placePending = false;
          TandemNative.Log(s"police: \(TandemPolice.KindOf(car)) placed out of player \(car.player)'s sight once its physics were ready");
          if car.roadblock {
            this.Dismount(car, body);
          }
        }
        if car.roadblock {
          this.LeftBehind(car, body);
        }
        ArrayPush(cars, car);
      } else {
        GameInstance.GetPreventionSpawnSystem(this.m_game).RequestDespawnVehicleAndPassengers(body);
        TandemNative.Log(s"police: \(TandemPolice.KindOf(car)) for player \(car.player) taken away");
      }
    }
    this.m_cars = cars;
    // A request for spawn points that never came back.
    if this.m_pointsFor != 0u && this.m_now - this.m_pointsAt > 5.0 {
      this.m_pointsFor = 0u;
    }
    // Our own V's chase ending clears the roads the spawn system looks for
    // (PreventionSystem.UpdateStrategyPreCheckRequests): ours too.
    let prevention = this.Prevention();
    let chased = IsDefined(prevention) && prevention.IsChasingPlayer();
    if this.m_wasChased && !chased {
      this.m_roads = false;
    }
    this.m_wasChased = chased;
    let carsWanted = false;
    let answering = ArraySize(this.m_units) > 0 || ArraySize(this.m_cars) > 0 || ArraySize(this.m_tickets) > 0;
    // In a local: ArrayContains on the array a call returns reads some
    // other array (tools/scripts-temporaries.py), so every level was
    // forgotten on the tick it was learnt.
    let here = system.PuppetPlayers();
    for player in here {
      if TandemArea.OwnsAround(player) {
        let stage = TandemStreet.HeatStage(player);
        let was = this.StageOf(player);
        let puppet = system.PuppetOf(player) as ScriptedPuppet;
        if stage != was {
          this.SetStage(player, stage);
          TandemNative.Log(s"police: player \(player) wanted level \(was) -> \(stage)");
          if stage == 0 {
            this.StandDownFor(player);
          }
        }
        if stage < 5 {
          ArrayRemove(this.m_avFor, player);
        }
        if stage > 0 {
          answering = true;
        }
        if IsDefined(puppet) {
          this.Face(player, puppet, stage, system);
          if stage > 0 {
            this.Crews(player, puppet, system);
            this.Dispatch(player, puppet, stage);
            // Cars and the AV: off until proven in game (police-host crashed
            // a job thread 30 ms after the roads were checked for them,
            // 2026-11-21); `police cars on` turns them on for a test.
            if this.m_carsOn && TandemPolice.CarsFor(stage) > 0 {
              carsWanted = true;
              this.SendCar(player, puppet, stage, chased);
            }
            if this.m_carsOn && stage >= 5 {
              this.SendAV(player, puppet);
            }
            if this.m_carsOn {
              this.SendRoadblock(player, puppet, stage);
            }
          }
        }
      }
    }
    if !carsWanted {
      this.Roads(false);
    }
    if answering {
      this.m_answeredAt = this.m_now;
    }
    // A player that left takes its heat with it.
    let i = 0;
    while i < ArraySize(this.m_heatPlayers) {
      if !ArrayContains(here, this.m_heatPlayers[i]) {
        this.StandDownFor(this.m_heatPlayers[i]);
        ArrayRemove(this.m_avFor, this.m_heatPlayers[i]);
        ArrayErase(this.m_heatPlayers, i);
        ArrayErase(this.m_heatStages, i);
      } else {
        i += 1;
      }
    }
  }

  // Our game answers another player's heat: one is wanted in our area, or
  // was within 10 s, or units or cars of ours are still out for one. What
  // the game's prevention system hears then is mostly their chase, not our
  // V's doing (PreventionSystem.TandemNotOurs). Reads only.
  public func Answering() -> Bool {
    return this.m_you != 0u && this.m_now - this.m_answeredAt < 10.0;
  }

  // Everything out for that player stands down: units, cars, the AV.
  private func StandDownFor(player: Uint32) -> Void {
    for unit in this.m_units {
      if unit.player == player {
        this.StandDown(unit);
      }
    }
    for car in this.m_cars {
      if car.player == player {
        this.StandDownCar(car);
      }
    }
  }

  private static func KindOf(car: ref<TandemPoliceCar>) -> String {
    let kind = car.av ? "AV" : car.roadblock ? "roadblock" : "car";
    return s"\(kind) \(TandemNames.Of(car.record))";
  }

  private func StageOf(player: Uint32) -> Int32 {
    let i = ArrayFindFirst(this.m_heatPlayers, player);
    return i < 0 ? 0 : this.m_heatStages[i];
  }

  private func SetStage(player: Uint32, stage: Int32) -> Void {
    let i = ArrayFindFirst(this.m_heatPlayers, player);
    if i < 0 {
      ArrayPush(this.m_heatPlayers, player);
      ArrayPush(this.m_heatStages, stage);
    } else {
      this.m_heatStages[i] = stage;
    }
  }

  // The police around a remote V's puppet look at it as its own heat says:
  // hostile while it is wanted, neutral again when it is not. Never as our
  // V's heat says (Attitudes.reds leaves the police out of what it copies).
  // One turned on a puppet spares our V as our own units do (Spare: the
  // MaxTac an AV set down, the game's own police near the puppet), until
  // our V hits it.
  private func Face(player: Uint32, puppet: ref<ScriptedPuppet>, stage: Int32, system: ref<TandemSystem>) -> Void {
    let mine = puppet.GetAttitudeAgent();
    let ourV = GetPlayer(this.m_game);
    if !IsDefined(mine) || !IsDefined(ourV) {
      return;
    }
    let wanted = stage > 0;
    let oursWanted = TandemPolice.OursWanted(this.m_game);
    for npc in puppet.GetNPCsAroundObject(60.0) {
      let theirs = npc.GetAttitudeAgent();
      if npc.IsPrevention() && IsDefined(theirs) && system.PlayerOfPuppet(npc.GetEntityID()) == 0u {
        let now = theirs.GetAttitudeTowards(mine);
        let ours = this.IsUnit(npc.GetEntityID());
        if wanted && NotEquals(now, EAIAttitude.AIA_Hostile) {
          theirs.SetAttitudeTowards(mine, EAIAttitude.AIA_Hostile);
          mine.SetAttitudeTowards(theirs, EAIAttitude.AIA_Hostile);
          if !ours {
            npc.m_tandemSparesV = TandemPolice.OwnHitAt(npc) <= 0.0;
            // Kept off our V in the same pass, not the next: in between, an
            // officer that saw our V beside the wanted puppet went hostile
            // to it and gave our V a star (police-host-cars, 2026-11-22).
            if npc.m_tandemSparesV && !oursWanted {
              TandemPolice.KeepOff(npc, ourV);
            }
          }
        } else if wanted && !ours && npc.m_tandemSparesV {
          if TandemPolice.OwnHitAt(npc) > 0.0 {
            npc.m_tandemSparesV = false;
            TandemNative.Log(s"police: our V attacked an officer on player \(player): it may fight our V too");
          } else if !oursWanted && TandemPolice.KeepOff(npc, ourV) {
            TandemNative.LogDebug(s"police: an officer on player \(player) turned on our V: kept off it");
          }
        } else if !wanted && Equals(now, EAIAttitude.AIA_Hostile) {
          theirs.SetAttitudeTowards(mine, EAIAttitude.AIA_Neutral);
          mine.SetAttitudeTowards(theirs, EAIAttitude.AIA_Neutral);
          let tracker = npc.GetTargetTrackerComponent();
          if IsDefined(tracker) {
            tracker.RemoveThreat(tracker.MapThreat(puppet));
          }
          if !this.IsUnit(npc.GetEntityID()) {
            npc.m_tandemSparesV = false;
          }
        }
      }
    }
  }

  // When our V last hit this NPC (0: never), by our stamp or vanilla's.
  public static func OwnHitAt(npc: ref<NPCPuppet>) -> Float {
    return MaxF(npc.m_tandemOwnHitAt, npc.GetReceivedDamageByPlayerLastTimeStamp());
  }

  // Our V is wanted by our own game (its own heat: our units and the game's
  // fight it by vanilla's rules then). Reads only: the AI's job threads ask.
  public static func OursWanted(game: GameInstance) -> Bool {
    let police = GameInstance.GetScriptableSystemsContainer(game).Get(n"PreventionSystem") as PreventionSystem;
    return IsDefined(police) && police.GetHeatStageAsInt() > 0u;
  }

  // An NPC sent or turned after a remote V must not take our V for its
  // target: our V is not wanted and has not attacked it. Asked by the AI's
  // target selection on job threads (Threats.reds): reads only.
  public static func SparesOurV(owner: wref<GameObject>, target: wref<GameObject>) -> Bool {
    let unit = owner as NPCPuppet;
    // (Only in a session: a patrol officer Face marked keeps the mark when
    // the session ends while the puppet is wanted; alone, vanilla's rules.)
    if !IsDefined(unit) || !unit.m_tandemSparesV || !TandemNative.IsStarted() || !IsDefined(target) || !target.IsPlayerControlled() {
      return false;
    }
    return !TandemPolice.OursWanted(owner.GetGame());
  }

  // Police sent for one V chase that V only. Vanilla's own target selection
  // turns an NPC hostile to whatever tops its threats
  // (SetTopThreatToCombatTarget.SetCombatTarget), and its helping-an-ally
  // and hostile-stimulus paths turn a fighting NPC on whoever is near
  // (AIActionHelper.TryChangingAttitudeToHostile): nothing kept our V out of
  // that. Each tick, each unit of ours, while our V is not wanted: neutral
  // to our V and our V off its threats and its squad's (as vanilla's combat
  // target check drops a V the police may not fight, final.reds:456663). Our V
  // hitting it is the provocation that ends it, as for any NPC; our V's own
  // heat (that hit's, or any) gives it to vanilla's rules. Threats.reds
  // keeps our V off its targets between ticks.
  private func Spare() -> Void {
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    let wanted = TandemPolice.OursWanted(this.m_game);
    for unit in this.m_units {
      let body = GameInstance.FindEntityByID(this.m_game, unit.id) as NPCPuppet;
      if IsDefined(body) && unit.stoodDownAt == 0.0 {
        if !unit.provoked && TandemPolice.OwnHitAt(body) > unit.enlistedAt {
          unit.provoked = true;
          unit.spared = false;
          body.m_tandemSparesV = false;
          GameObject.ChangeAttitudeToHostile(body, player);
          TargetTrackingExtension.InjectThreat(body, player);
          TandemNative.Log(s"police: our V attacked a unit for player \(unit.player): it fights our V too");
        } else if !unit.provoked {
          body.m_tandemSparesV = true;
          if !wanted {
            if TandemPolice.KeepOff(body, player) && !unit.keptOff {
              unit.keptOff = true;
              TandemNative.Log(s"police: a unit for player \(unit.player) turned on our V: kept off it (our V is not wanted)");
            }
          } else if unit.spared {
            // Our V's own heat: the groups' relation again (the police's
            // to our V's, which vanilla sets by our V's stars).
            TandemPolice.ByGroups(body, player);
            TandemNative.Log(s"police: our V is wanted: a unit for player \(unit.player) may fight it too");
          }
          unit.spared = !wanted;
        }
      }
    }
  }

  // Neutral to our V, our V off its threats and its squad's. True when it
  // had turned on our V.
  private static func KeepOff(body: ref<NPCPuppet>, player: ref<GameObject>) -> Bool {
    let theirs = body.GetAttitudeAgent();
    let ours = player.GetAttitudeAgent();
    let turned = false;
    if IsDefined(theirs) && IsDefined(ours) {
      if Equals(theirs.GetAttitudeTowards(ours), EAIAttitude.AIA_Hostile) {
        theirs.SetAttitudeTowards(ours, EAIAttitude.AIA_Neutral);
        turned = true;
      }
      if Equals(ours.GetAttitudeTowards(theirs), EAIAttitude.AIA_Hostile) {
        ours.SetAttitudeTowards(theirs, EAIAttitude.AIA_Neutral);
      }
    }
    let tracker = body.GetTargetTrackerComponent();
    let threat: TrackedLocation; // assigned on every path: read only after ThreatFromEntity fills it
    if IsDefined(tracker) && tracker.ThreatFromEntity(player, threat) {
      AISquadHelper.RemoveThreatFromSquad(body, threat);
      tracker.RemoveThreat(tracker.MapThreat(player));
      turned = true;
    }
    return turned;
  }

  // The unit looks at our V as its group looks at our V's again.
  private static func ByGroups(body: ref<NPCPuppet>, player: ref<GameObject>) -> Void {
    let theirs = body.GetAttitudeAgent();
    let ours = player.GetAttitudeAgent();
    if !IsDefined(theirs) || !IsDefined(ours) {
      return;
    }
    let relation = GameInstance.GetAttitudeSystem(body.GetGame()).GetAttitudeRelation(theirs.GetAttitudeGroup(), ours.GetAttitudeGroup());
    theirs.SetAttitudeTowards(ours, relation);
  }

  // How many of our units are on our V now (hostile to it, or holding it
  // as a threat): 0 while our V is not wanted and has hit none.
  private func HostileToOurV() -> Int32 {
    let player = GetPlayer(this.m_game);
    let count = 0;
    if !IsDefined(player) {
      return count;
    }
    for unit in this.m_units {
      let body = GameInstance.FindEntityByID(this.m_game, unit.id) as NPCPuppet;
      if IsDefined(body) && !body.IsDead() && unit.stoodDownAt == 0.0 {
        let tracker = body.GetTargetTrackerComponent();
        let threat: TrackedLocation; // assigned on every path: only ThreatFromEntity's answer is read
        if Equals(GameObject.GetAttitudeBetween(body, player), EAIAttitude.AIA_Hostile) || (IsDefined(tracker) && tracker.ThreatFromEntity(player, threat)) {
          count += 1;
        }
      }
    }
    return count;
  }

  // More units for a wanted remote V, a few at a time, at points the
  // game's own spawn system finds around its puppet. A car's crew counts:
  // units on foot fill in for the cars that could not come.
  private func Dispatch(player: Uint32, puppet: ref<ScriptedPuppet>, stage: Int32) -> Void {
    if this.m_now < this.m_nextDispatch || this.m_pointsFor != 0u {
      return;
    }
    let out = this.TicketsFor(player, 0);
    for unit in this.m_units {
      if unit.player == player && unit.stoodDownAt == 0.0 {
        out += 1;
      }
    }
    let wanted = TandemPolice.UnitsFor(stage) - out;
    if wanted <= 0 {
      return;
    }
    if wanted > 2 {
      wanted = 2;
    }
    this.m_nextDispatch = this.m_now + 6.0;
    let heat = this.HeatData(stage);
    let records: array<TweakDBID>;
    if IsDefined(heat) {
      records = TandemPolice.DrawRecords(heat, wanted);
    }
    if ArraySize(records) == 0 {
      TandemNative.Log(s"police: no unit records for level \(stage) here: none sent for player \(player)");
      return;
    }
    // At the distances the game's own units on foot come from.
    let range = heat.SpawnRange();
    let near = range.X > 0.0 ? range.X : 25.0;
    let far = range.Y > near ? range.Y : near + 20.0;
    let origins: array<Vector4>;
    ArrayPush(origins, puppet.GetWorldPosition());
    this.m_pointsFor = player;
    this.m_pointsKind = 0;
    this.m_pointsAt = this.m_now;
    GameInstance.GetPreventionSpawnSystem(this.m_game).FindPursuitPointsRangeAsync(origins, near, far, Cast<Uint32>(wanted), records, true, NavGenAgentSize.Human, this, "OnPursuitPoints");
    TandemNative.Log(s"police: \(wanted) unit(s) asked for player \(player) (level \(stage), \(TandemNames.Of(records[0])), \(near)-\(far) m)");
  }

  // Our tickets of that kind (0 units, 1 cars, 2 AVs) on their way to that
  // player.
  private func TicketsFor(player: Uint32, kind: Int32) -> Int32 {
    let count = 0;
    let i = 0;
    while i < ArraySize(this.m_tickets) {
      if this.m_ticketPlayers[i] == player && this.m_ticketKinds[i] == kind {
        count += 1;
      }
      i += 1;
    }
    return count;
  }

  private func AddTicket(ticket: Uint32, player: Uint32, kind: Int32, point: Vector4, opt way: Vector4) -> Void {
    ArrayPush(this.m_tickets, ticket);
    ArrayPush(this.m_ticketPlayers, player);
    ArrayPush(this.m_ticketKinds, kind);
    ArrayPush(this.m_ticketPoints, point);
    ArrayPush(this.m_ticketWays, way);
  }

  // The spawn system's answer (called by the engine, by name).
  public final func OnPursuitPoints(const spawnPoints: array<Vector3>, const characterRecords: array<TweakDBID>, unitCount: Uint32) -> Int32 {
    let player = this.m_pointsFor;
    let kind = this.m_pointsKind;
    this.m_pointsFor = 0u;
    let system = GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"TandemSystem") as TandemSystem;
    let puppet = IsDefined(system) ? system.PuppetOf(player) : null;
    if player == 0u || !IsDefined(puppet) || TandemStreet.HeatStage(player) == 0 {
      return 0;
    }
    let points: array<Vector4>;
    for point in spawnPoints {
      ArrayPush(points, Cast<Vector4>(point));
    }
    if kind == 1 {
      return this.PlaceCar(player, puppet, points);
    }
    if kind == 2 {
      return this.PlaceAV(player, puppet, points);
    }
    if kind == 3 {
      return this.PlaceRoadblock(player, points);
    }
    if ArraySize(characterRecords) == 0 {
      return 0;
    }
    let sent = 0;
    let spawner = GameInstance.GetPreventionSpawnSystem(this.m_game);
    for at in points {
      if sent < Cast<Int32>(unitCount) {
        let transform: WorldTransform; // assigned on every path: position and orientation set below
        WorldTransform.SetPosition(transform, at);
        WorldTransform.SetOrientationFromDir(transform, Vector4.Normalize2D(puppet.GetWorldPosition() - at));
        let ticket = spawner.RequestUnitSpawn(characterRecords[sent % ArraySize(characterRecords)], transform);
        this.AddTicket(ticket, player, 0, Vector4(0.0, 0.0, 0.0, 0.0));
        sent += 1;
      }
    }
    TandemNative.Log(s"police: \(sent) unit(s) on their way to player \(player)");
    return sent;
  }

  // A spawn request finished: ours (true: the game's own system has no
  // ticket for it and must not look), or the game's.
  public func TakeSpawn(result: SpawnRequestResult) -> Bool {
    let i = ArrayFindFirst(this.m_tickets, result.requestID);
    if i < 0 {
      return false;
    }
    let player = this.m_ticketPlayers[i];
    let kind = this.m_ticketKinds[i];
    let point = this.m_ticketPoints[i];
    let way = this.m_ticketWays[i];
    ArrayErase(this.m_ticketWays, i);
    ArrayErase(this.m_tickets, i);
    ArrayErase(this.m_ticketPlayers, i);
    ArrayErase(this.m_ticketKinds, i);
    ArrayErase(this.m_ticketPoints, i);
    let what = kind == 1 ? "a car" : kind == 2 ? "an AV" : kind == 3 ? "a roadblock" : "a unit";
    if !result.success {
      TandemNative.Log(s"police: \(what) for player \(player) could not spawn");
      TandemDegraded.Fallback("police not spawned", s"\(what) for player \(player) could not spawn");
      if kind == 1 || kind == 3 {
        // Units on foot fill in meanwhile (Dispatch counts the crews).
        this.m_nextCar = this.m_now + 15.0;
      }
      return true;
    }
    let system = GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"TandemSystem") as TandemSystem;
    let puppet = IsDefined(system) ? system.PuppetOf(player) as ScriptedPuppet : null;
    let vehicle: wref<VehicleObject>;
    for spawned in result.spawnedObjects {
      let car = spawned as VehicleObject;
      if IsDefined(car) {
        vehicle = car;
      }
    }
    let vehicleId = IsDefined(vehicle) ? vehicle.GetEntityID() : EntityID.FromHash(0ul);
    let aboard = 0;
    for spawned in result.spawnedObjects {
      let body = spawned as NPCPuppet;
      if IsDefined(body) {
        this.Enlist(body, player, puppet, vehicleId);
        aboard += 1;
      }
    }
    if kind == 0 || !IsDefined(vehicle) {
      return true;
    }
    let car = new TandemPoliceCar();
    car.id = vehicleId;
    car.player = player;
    car.record = vehicle.GetRecordID();
    car.av = kind == 2;
    car.roadblock = kind == 3;
    car.since = this.m_now;
    ArrayPush(this.m_cars, car);
    if car.roadblock {
      this.SetRoadblock(car, vehicle, point, way, aboard);
      return true;
    }
    if car.av {
      TandemNative.Log(s"police: AV \(TandemNames.Of(car.record)) out for player \(player) (\(aboard) aboard)");
      return true;
    }
    if IsDefined(puppet) {
      // Where the spawn system put it is about our V: the point found
      // around the puppet, out of its sight, is about that V.
      let target = puppet.GetWorldPosition();
      if !Vector4.IsXYZZero(point) {
        let at = Vector4(point.X, point.Y, point.Z + 0.3, 1.0);
        let turn = Vector4.ToRotation(Vector4.Normalize2D(target - at));
        if !TandemVehicles.Teleport(this.m_game, vehicle, at, turn) {
          car.placePending = true;
          car.placeAt = at;
          car.placeTurn = turn;
        }
        TandemNative.Log(s"police: car placed out of player \(player)'s sight, \(Vector4.Distance(at, target)) m away\(car.placePending ? " (once its physics are ready)" : "")");
      }
      TandemPolice.Chase(vehicle, puppet, 10.0);
      car.chasedAt = this.m_now;
    }
    TandemNative.Log(s"police: car \(TandemNames.Of(car.record)) chasing player \(player) (\(aboard) aboard)");
    return true;
  }

  // A unit of ours, after that V and nobody else. On foot it starts the
  // fight at once; a crew starts it from its seat, and the game's own
  // behaviour gets it out within 15 m of a target that is not the player
  // (AITargetInUnmountingRangeCond).
  private func Enlist(body: ref<NPCPuppet>, player: Uint32, puppet: ref<ScriptedPuppet>, vehicle: EntityID) -> Void {
    let unit = new TandemPoliceUnit();
    unit.id = body.GetEntityID();
    unit.player = player;
    unit.since = this.m_now;
    unit.vehicle = vehicle;
    unit.enlistedAt = EngineTime.ToFloat(GameInstance.GetEngineTime(this.m_game));
    ArrayPush(this.m_units, unit);
    // Not on our V, which it did not come for (Spare).
    body.m_tandemSparesV = true;
    if IsDefined(puppet) {
      GameObject.ChangeAttitudeToHostile(body, puppet);
      GameObject.ChangeAttitudeToHostile(puppet, body);
      TargetTrackingExtension.InjectThreat(body, puppet);
      if !EntityID.IsDefined(vehicle) {
        NPCPuppet.ChangeHighLevelState(body, gamedataNPCHighLevelState.Combat);
      }
    }
    TandemNative.Log(s"police: unit \(TandemNames.Of(body.GetRecordID())) out for player \(player)");
  }

  private func IsUnit(id: EntityID) -> Bool {
    for unit in this.m_units {
      if unit.id == id {
        return true;
      }
    }
    return false;
  }

  // ---- owner: cars and the AV for a remote V ----

  // Police cars out at a level, at most: none before two stars.
  private static func CarsFor(stage: Int32) -> Int32 {
    if stage < 2 {
      return 0;
    }
    return stage >= 4 ? 2 : 1;
  }

  // The heat table of a level here (its strategies' ranges, the cars'
  // cooldown).
  private func TableFor(stage: Int32) -> wref<PreventionHeatTable_Record> {
    let police = this.Prevention();
    if IsDefined(police) {
      return police.TandemHeatTable(stage);
    }
    return null;
  }

  // The spawn system only finds roads for police cars from the strategies
  // it is asked to check, and the prevention system asks only while our
  // own V is chased (UpdateStrategyPreCheckRequests). While a remote V is
  // wanted and ours is not, we ask, from that V's level; when nobody we
  // answer is, we stop.
  private func Roads(wanted: Bool, opt stage: Int32) -> Void {
    let spawner = GameInstance.GetPreventionSpawnSystem(this.m_game);
    if !wanted {
      if this.m_roads && !this.m_wasChased {
        spawner.ClearStrategyPreCheckRequests();
        TandemNative.Log("police: no more roads to check for police cars");
      }
      this.m_roads = false;
      return;
    }
    if this.m_roads {
      return;
    }
    let table = this.TableFor(stage);
    // All seven, as the game asks: the checker queues every strategy's slot
    // and calls its callback, and a slot never set has none (three asked:
    // a job thread crashed 30 ms later, engine/traffic-police.md §13.102).
    let requests: array<ref<BaseStrategyRequest>>;
    let strategy = 1;
    while strategy <= 7 {
      ArrayPush(requests, TandemPolice.StrategyRequest(table, IntEnum<vehiclePoliceStrategy>(strategy)));
      strategy += 1;
    }
    spawner.SetStrategyPreCheckRequests(requests);
    this.m_roads = true;
    TandemNative.Log(s"police: roads checked for police cars (level \(stage))");
  }

  // As the prevention system makes them (CreateStrategyRequest), from a
  // level's table: strategy N reads StrategyN.
  private static func StrategyRequest(table: wref<PreventionHeatTable_Record>, strategy: vehiclePoliceStrategy) -> ref<BaseStrategyRequest> {
    let data: wref<StrategyData_Record>;
    if IsDefined(table) {
      switch strategy {
        case vehiclePoliceStrategy.DriveTowardsPlayer:
          data = table.Strategy1();
          break;
        case vehiclePoliceStrategy.DriveAwayFromPlayer:
          data = table.Strategy2();
          break;
        case vehiclePoliceStrategy.PatrolNearby:
          data = table.Strategy3();
          break;
        case vehiclePoliceStrategy.InterceptAtNextIntersection:
          data = table.Strategy4();
          break;
        case vehiclePoliceStrategy.GetToPlayerFromAnywhere:
          data = table.Strategy5();
          break;
        case vehiclePoliceStrategy.InitialSearch:
          data = table.Strategy6();
          break;
        default:
          data = table.Strategy7();
      }
    }
    let range = Vector2(80.0, 200.0);
    let angles = Vector2(0.0, 360.0);
    let direct = 50.0;
    if IsDefined(data) {
      range = data.VehicleSpawnDistanceRange();
      angles = data.VehicleSpawnAngleRange();
      direct = data.MinDirectDistance();
    }
    switch strategy {
      case vehiclePoliceStrategy.DriveTowardsPlayer:
        return DriveTowardsPlayerStrategyRequest.Create(range, direct);
      case vehiclePoliceStrategy.DriveAwayFromPlayer:
        return DriveAwayFromPlayerStrategyRequest.Create(range, direct);
      case vehiclePoliceStrategy.PatrolNearby:
        return PatrolNearbyStrategyRequest.Create(range, angles);
      case vehiclePoliceStrategy.InterceptAtNextIntersection:
        return InterceptAtNextIntersectionStrategyRequest.Create(range, direct);
      case vehiclePoliceStrategy.GetToPlayerFromAnywhere:
        return GetToPlayerFromAnywhereStrategyRequest.Create(range, direct);
      case vehiclePoliceStrategy.InitialSearch:
        return InitialSearchStrategyRequest.Create(range, direct);
      default:
        return SearchFromAnywhereStrategyRequest.Create(range, angles);
    }
  }

  // A police car from the level's pool, drawn by weight as the game does
  // (GetVehicleRecordFromPool), and its crew from the car's own passengers
  // (TryGetUnitDataFromVehicleRecord), else from the level's units.
  private func DrawCar(stage: Int32, out crew: array<TweakDBID>) -> wref<Vehicle_Record> {
    let heat = this.HeatData(stage);
    let pool: array<wref<PreventionVehiclePoolData_Record>>;
    if IsDefined(heat) {
      heat.VehicleRecordPool(pool);
    }
    if ArraySize(pool) == 0 {
      heat = TandemPolice.HeatOf(TweakDBInterface.GetDistrictPreventionDataRecord(t"PreventionData.NCPD"), stage);
      if IsDefined(heat) {
        heat.VehicleRecordPool(pool);
      }
    }
    let sum = 0.0;
    for entry in pool {
      if IsDefined(entry) {
        sum += MaxF(entry.Weight(), 0.0);
      }
    }
    let pick = RandRangeF(0.0, sum);
    let seen = 0.0;
    let chosen: wref<Vehicle_Record>;
    for entry in pool {
      let record: wref<Vehicle_Record> = null;
      if IsDefined(entry) {
        record = entry.VehicleRecord();
      }
      if IsDefined(record) && !IsDefined(chosen) {
        seen += MaxF(entry.Weight(), 0.0);
        if pick <= seen {
          chosen = record;
        }
      }
    }
    if !IsDefined(chosen) {
      return null;
    }
    let count = RandRange(chosen.MinVehiclePassengersCount(), chosen.MaxVehiclePassengersCount() + 1);
    let passengers: array<wref<Character_Record>>;
    chosen.PreventionPassengers(passengers);
    let n = 0;
    while n < count {
      if ArraySize(passengers) > 0 {
        let passenger = passengers[RandRange(0, ArraySize(passengers))];
        if IsDefined(passenger) {
          ArrayPush(crew, passenger.GetID());
        }
      }
      n += 1;
    }
    if ArraySize(crew) == 0 && IsDefined(heat) && count > 0 {
      crew = TandemPolice.DrawRecords(heat, count);
    }
    return chosen;
  }

  // A police car for a wanted remote V at two stars and more: first a
  // place for it on the roads around the puppet, out of that V's sight.
  private func SendCar(player: Uint32, puppet: ref<ScriptedPuppet>, stage: Int32, chased: Bool) -> Void {
    if this.m_now < this.m_nextCar || this.m_pointsFor != 0u || this.TicketsFor(player, 1) > 0 {
      return;
    }
    let out = 0;
    for car in this.m_cars {
      if car.player == player && !car.av && !car.roadblock && car.stoodDownAt == 0.0 {
        out += 1;
      }
    }
    if out >= TandemPolice.CarsFor(stage) {
      return;
    }
    let table = this.TableFor(stage);
    let cooldown = IsDefined(table) ? table.VehicleSpawnCooldown() : 0.0;
    this.m_nextCar = this.m_now + (cooldown > 5.0 ? cooldown : 15.0);
    if !chased && !this.m_roads {
      // The spawn system needs a moment to look for roads.
      this.Roads(true, stage);
      this.m_nextCar = this.m_now + 3.0;
      return;
    }
    let crew: array<TweakDBID>;
    let record = this.DrawCar(stage, crew);
    if !IsDefined(record) || ArraySize(crew) == 0 {
      TandemNative.Log(s"police: no police car or crew records for level \(stage) here: on foot only for player \(player)");
      return;
    }
    let heat = this.HeatData(stage);
    let range = IsDefined(heat) ? heat.VehicleSpawnDistanceRange() : Vector2(0.0, 0.0);
    let near = range.X > 0.0 ? range.X : 40.0;
    let far = range.Y > near ? range.Y : near + 60.0;
    let search = this.m_carSearch;
    if search > 0 {
      // The level's range found nothing (drake-ave, 150-250 m: 0 points,
      // 2026-11-21): nearer, still out of that V's sight.
      near = TandemPolice.CarNear();
      far = TandemPolice.CarFar();
    }
    let origins: array<Vector4>;
    ArrayPush(origins, puppet.GetWorldPosition());
    this.m_pointsFor = player;
    this.m_pointsKind = 1;
    this.m_pointsAt = this.m_now;
    this.m_pointsVehicle = record.GetID();
    this.m_pointsCrew = crew;
    // NavGenAgentSize 1 is Vehicle (the RTTI enum; the scripts declare
    // Human alone): points a car fits on. The last search takes a person's
    // (0, the one the game's own units on foot are found with), whose
    // navmesh has the streets too.
    let size = search >= 2 ? 0 : 1;
    GameInstance.GetPreventionSpawnSystem(this.m_game).FindPursuitPointsRangeAsync(origins, near, far, 4u, crew, true, IntEnum<NavGenAgentSize>(size), this, "OnPursuitPoints");
    TandemNative.Log(s"police: a place for a car asked for player \(player) (level \(stage), \(TandemNames.Of(record.GetID())), \(near)-\(far) m, agent size \(size))");
  }

  // A car's place when the level's range has none: this near and far.
  public static func CarNear() -> Float { return 40.0; }
  public static func CarFar() -> Float { return 120.0; }
  // The searches: the level's range, nearer, nearer for a person's size.
  public static func CarSearches() -> Int32 { return 3; }

  // Out of that V's sight: more than 60° off where it looks (the game's
  // forward is +Y turned by yaw: (-sin, cos)).
  private static func OutOfSight(player: Uint32, from: Vector4, point: Vector4) -> Bool {
    let yaw = TandemNative.RemoteYaw(player);
    let dx = point.X - from.X;
    let dy = point.Y - from.Y;
    let length = SqrtF(dx * dx + dy * dy);
    if length < 1.0 {
      return false;
    }
    return (dy * CosF(yaw) - dx * SinF(yaw)) / length < 0.5;
  }

  // The places found: the car is asked for (the game's own chase vehicle,
  // its crew aboard) and goes to the first one out of the V's sight. None:
  // units on foot fill in.
  private func PlaceCar(player: Uint32, puppet: ref<GameObject>, points: array<Vector4>) -> Int32 {
    let from = puppet.GetWorldPosition();
    let place = Vector4(0.0, 0.0, 0.0, 0.0);
    for point in points {
      if Vector4.IsXYZZero(place) && TandemPolice.OutOfSight(player, from, point) {
        place = point;
      }
    }
    if Vector4.IsXYZZero(place) {
      // The next search soon (another range, another size), else the first
      // again after the level's cooldown.
      this.m_carSearch = (this.m_carSearch + 1) % TandemPolice.CarSearches();
      if this.m_carSearch != 0 {
        this.m_nextCar = this.m_now + 2.0;
      }
      TandemNative.Log(s"police: no place for a car out of player \(player)'s sight (\(ArraySize(points)) found): on foot only for now");
      return 0;
    }
    this.m_carSearch = 0;
    let spawner = GameInstance.GetPreventionSpawnSystem(this.m_game);
    let wanted: array<vehiclePoliceStrategy>;
    ArrayPush(wanted, vehiclePoliceStrategy.GetToPlayerFromAnywhere);
    ArrayPush(wanted, vehiclePoliceStrategy.SearchFromAnywhere);
    ArrayPush(wanted, vehiclePoliceStrategy.DriveTowardsPlayer);
    let strategy = spawner.GetRandomAvailableStrategy(wanted);
    if Equals(strategy, vehiclePoliceStrategy.None) {
      TandemNative.Log(s"police: no road the spawn system can bring a car on for player \(player): on foot only for now");
      return 0;
    }
    let stage = TandemStreet.HeatStage(player);
    let request = TandemPolice.StrategyRequest(this.TableFor(stage), strategy);
    let ticket = spawner.RequestChaseVehicle(this.m_pointsVehicle, this.m_pointsCrew, request);
    this.AddTicket(ticket, player, 1, place);
    TandemNative.Log(s"police: car \(TandemNames.Of(this.m_pointsVehicle)) asked for player \(player) (level \(stage), strategy \(EnumInt(strategy)), \(ArraySize(this.m_pointsCrew)) aboard)");
    return 1;
  }

  // The game's own chase (PreventionSystem.ChasePlayer) aimed at the
  // puppet, as the dynamic spawn system sends its chase cars
  // (DynamicSpawnSystem.SpawnCallback): no limit on chasing vehicles,
  // driving stats boosted, and its init command so it starts with it.
  private static func Chase(car: ref<VehicleObject>, target: ref<GameObject>, startSpeed: Float) -> Void {
    let command = new AIVehicleChaseCommand();
    command.target = target;
    command.distanceMin = 3.0;
    command.distanceMax = 10.0;
    command.forcedStartSpeed = startSpeed;
    command.ignoreChaseVehiclesLimit = true;
    command.boostDrivingStats = true;
    let evt = new AICommandEvent();
    evt.command = command;
    car.QueueEvent(evt);
    let ai = car.GetAIComponent();
    if IsDefined(ai) {
      ai.SetInitCmd(command);
    }
  }

  // Each tick, for the cars out for that V: whoever sits in them is ours
  // (a crew the spawn result did not list), and a car whose driver is in
  // and has lost the chase is given it again.
  private func Crews(player: Uint32, puppet: ref<ScriptedPuppet>, system: ref<TandemSystem>) -> Void {
    let target = puppet.GetWorldPosition();
    for car in this.m_cars {
      if car.player == player && car.stoodDownAt == 0.0 {
        let body = GameInstance.FindEntityByID(this.m_game, car.id) as VehicleObject;
        if IsDefined(body) {
          let passengers: array<wref<GameObject>>;
          VehicleComponent.GetAllPassengers(this.m_game, car.id, false, passengers);
          for passenger in passengers {
            let npc = passenger as NPCPuppet;
            // (Not a V's puppet that took the car.)
            if IsDefined(npc) && !npc.IsPlayer() && !npc.IsDead() && system.PlayerOfPuppet(npc.GetEntityID()) == 0u && !this.IsUnit(npc.GetEntityID()) {
              this.Enlist(npc, player, puppet, car.id);
            }
          }
          let position = body.GetWorldPosition();
          if !car.av && !car.roadblock && this.m_now - car.chasedAt > 8.0 && !body.IsChasingTarget() && VehicleComponent.HasActiveDriverMounted(this.m_game, car.id) && Vector4.Distance(position, target) > 30.0 {
            TandemPolice.Chase(body, puppet, -1.0);
            car.chasedAt = this.m_now;
            TandemNative.Log(s"police: car \(TandemNames.Of(car.record)) chasing player \(player) again");
          }
        }
      }
    }
  }

  // The MaxTac AV at five stars, one for each wanted V: landed near its
  // body (RequestAVSpawnAtLocation), at a point found around it.
  private func SendAV(player: Uint32, puppet: ref<ScriptedPuppet>) -> Void {
    if ArrayContains(this.m_avFor, player) || this.m_pointsFor != 0u || this.TicketsFor(player, 2) > 0 {
      return;
    }
    let heat = this.HeatData(5);
    let records: array<TweakDBID>;
    if IsDefined(heat) {
      records = TandemPolice.DrawRecords(heat, 1);
    }
    let origins: array<Vector4>;
    ArrayPush(origins, puppet.GetWorldPosition());
    this.m_pointsFor = player;
    this.m_pointsKind = 2;
    this.m_pointsAt = this.m_now;
    GameInstance.GetPreventionSpawnSystem(this.m_game).FindPursuitPointsRangeAsync(origins, 15.0, 40.0, 4u, records, false, NavGenAgentSize.Human, this, "OnPursuitPoints");
    TandemNative.Log(s"police: a place for an AV asked for player \(player)");
  }

  private func PlaceAV(player: Uint32, puppet: ref<GameObject>, points: array<Vector4>) -> Int32 {
    let from = puppet.GetWorldPosition();
    let place = from;
    let found = false;
    for point in points {
      if !found && TandemPolice.OutOfSight(player, from, point) {
        place = point;
        found = true;
      }
    }
    if !found && ArraySize(points) > 0 {
      place = points[0];
    }
    // The first wave's records, as the prevention system picks them
    // (RequestAVSpawnAtPosition).
    let pick = RandRange(1, 4);
    let record = pick == 1 ? t"Vehicle.max_tac_av1" : pick == 2 ? t"Vehicle.max_tac_av2" : t"Vehicle.max_tac_av3";
    let ticket = GameInstance.GetPreventionSpawnSystem(this.m_game).RequestAVSpawnAtLocation(record, Cast<Vector3>(place));
    ArrayPush(this.m_avFor, player);
    this.AddTicket(ticket, player, 2, Vector4(0.0, 0.0, 0.0, 0.0));
    TandemNative.Log(s"police: AV \(TandemNames.Of(record)) asked for player \(player), \(Vector4.Distance(place, from)) m from it");
    return 1;
  }

  // ---- owner: roadblocks for a remote V (police.md, item 10) ----

  // The prevention system places its own ahead of "the player", our V
  // (SpawnRoadblockade: RequestRoadBlockadeSpawn finds the road in front of
  // the local player, no origin to give). For a remote V wanted here, as
  // the game's rules say when (from three stars, in a vehicle, its stars
  // not blinking, the level's tickets and cooldown): a car of the level's
  // pool across the road ahead of that V's car, its two officers out beside
  // it (numberNPCsPerCar 2). First a place on the roads round a point ahead.
  private func SendRoadblock(player: Uint32, puppet: ref<ScriptedPuppet>, stage: Int32) -> Void {
    if this.m_pointsFor != 0u || this.TicketsFor(player, 3) > 0 {
      return;
    }
    let car: wref<VehicleObject>;
    let mounted = VehicleComponent.GetVehicle(this.m_game, puppet, car) && IsDefined(car);
    let table = this.TableFor(stage);
    let limit = IsDefined(table) ? table.RoadblockT1TicketAmount() : 1;
    if !TandemTrafficRules.RoadblockDue(stage, mounted, TandemStreet.HeatState(player), this.RoadblocksFor(player), limit, this.m_now, this.m_nextRoadblock) {
      return;
    }
    // Held while the ask is out; PlaceRoadblock brings it nearer when no
    // place was found.
    let cooldown = IsDefined(table) ? table.RoadblockT1Cooldown() : 0.0;
    this.m_nextRoadblock = this.m_now + MaxF(cooldown, 30.0);
    this.AskRoadblockPlace(player, car, stage);
  }

  // Its car and crew drawn from the level's pool (TryGetRoadblockDataFromHeatStage),
  // and the spawn system asked for places round the point ahead.
  private func AskRoadblockPlace(player: Uint32, car: ref<VehicleObject>, stage: Int32) -> Void {
    let crew: array<TweakDBID>;
    let record = this.DrawCar(stage, crew);
    if !IsDefined(record) || ArraySize(crew) == 0 {
      TandemNative.Log(s"police: no police car or crew records for a roadblock at level \(stage) here (player \(player))");
      return;
    }
    while ArraySize(crew) > 2 {
      ArrayPop(crew);
    }
    let heat = this.HeatData(stage);
    let range = IsDefined(heat) ? heat.RoadblockadeSpawnRange() : Vector2(0.0, 0.0);
    this.m_roadblockAhead = TandemTrafficRules.RoadblockAhead(range.X, range.Y, this.m_roadblockTry);
    this.m_roadblockFrom = car.GetWorldPosition();
    // How fast it turns since the round's previous try (a car driving
    // circles has no way ahead: RoadblockPick).
    let forward = car.GetWorldForward();
    // steps: a turn rate over the seconds between two tries
    this.m_roadblockTurn = this.m_roadblockTry > 0 ? TandemTrafficRules.RoadblockTurn(this.m_roadblockForward, forward, this.m_now - this.m_roadblockAskedAt) : 0.0;
    this.m_roadblockForward = forward;
    this.m_roadblockAskedAt = this.m_now;
    this.m_roadblockOrigin = TandemTrafficRules.RoadblockOrigin(this.m_roadblockFrom, this.m_roadblockForward, this.m_roadblockAhead);
    this.m_pointsFor = player;
    this.m_pointsKind = 3;
    this.m_pointsAt = this.m_now;
    this.m_pointsVehicle = record.GetID();
    this.m_pointsCrew = crew;
    // Round the car (on the road, as SendCar asks round the puppet), in a
    // ring either side of the distance ahead; 16 places, the one ahead
    // nearest the point ahead taken (PlaceRoadblock).
    let origins: array<Vector4>;
    ArrayPush(origins, this.m_roadblockFrom);
    let near = TandemTrafficRules.RoadblockRingMin(this.m_roadblockAhead);
    let far = TandemTrafficRules.RoadblockRingMax(this.m_roadblockAhead);
    // NavGenAgentSize 1: Vehicle (SendCar), points a car fits on.
    GameInstance.GetPreventionSpawnSystem(this.m_game).FindPursuitPointsRangeAsync(origins, near, far, 16u, crew, false, IntEnum<NavGenAgentSize>(1), this, "OnPursuitPoints");
    TandemNative.Log(s"police: a place for a roadblock asked ahead of player \(player) (level \(stage), \(TandemNames.Of(record.GetID())), \(Vector4.Distance(this.m_roadblockOrigin, this.m_roadblockFrom)) m ahead, round its car at \(near)-\(far) m)");
  }

  private func RoadblocksFor(player: Uint32) -> Int32 {
    let out = 0;
    for car in this.m_cars {
      if car.player == player && car.roadblock && car.stoodDownAt == 0.0 {
        out += 1;
      }
    }
    return out;
  }

  // The places found: the one ahead of the car nearest the point looked
  // round (TandemTrafficRules.RoadblockPick); the car is the game's own
  // chase vehicle, its crew aboard, stopped and set there across the road
  // when it comes (SetRoadblock).
  private func PlaceRoadblock(player: Uint32, points: array<Vector4>) -> Int32 {
    let i = TandemTrafficRules.RoadblockPick(this.m_roadblockFrom, this.m_roadblockForward, this.m_roadblockOrigin, points, this.m_roadblockAhead, this.m_roadblockTurn);
    if i < 0 {
      this.NoRoadblockPlace(player, points);
      return 0;
    }
    this.m_roadblockTry = 0;
    this.m_roadblockMissed = 0;
    let spawner = GameInstance.GetPreventionSpawnSystem(this.m_game);
    let wanted: array<vehiclePoliceStrategy>;
    ArrayPush(wanted, vehiclePoliceStrategy.InterceptAtNextIntersection);
    ArrayPush(wanted, vehiclePoliceStrategy.GetToPlayerFromAnywhere);
    ArrayPush(wanted, vehiclePoliceStrategy.DriveTowardsPlayer);
    let strategy = spawner.GetRandomAvailableStrategy(wanted);
    if Equals(strategy, vehiclePoliceStrategy.None) {
      TandemNative.Log(s"police: no road the spawn system can bring a roadblock on for player \(player)");
      return 0;
    }
    let stage = TandemStreet.HeatStage(player);
    let request = TandemPolice.StrategyRequest(this.TableFor(stage), strategy);
    let ticket = spawner.RequestChaseVehicle(this.m_pointsVehicle, this.m_pointsCrew, request);
    this.AddTicket(ticket, player, 3, points[i], TandemTrafficRules.RoadblockAcross(this.m_roadblockForward));
    TandemNative.Log(s"police: roadblock \(TandemNames.Of(this.m_pointsVehicle)) asked for player \(player), \(Vector4.Distance(points[i], this.m_roadblockFrom)) m ahead of it");
    return 1;
  }

  // The places found, as the log says them: each one's distance from that
  // V's car and its angle off the car's forward (RoadblockPick's reasons).
  private func Bearings(points: array<Vector4>) -> String {
    let out = "";
    for point in points {
      let off = point - this.m_roadblockFrom;
      off.Z = 0.0;
      let way = this.m_roadblockForward;
      way.Z = 0.0;
      out += s", \(Vector4.Length(off)) m at \(Vector4.GetAngleBetween(way, off)) degrees";
    }
    return out;
  }

  // No place round the point ahead (the roads a car fits on are known only
  // as far as our world is streamed): nearer at the next tick, from where
  // that V's car is then; every try done, a new round a little later, and
  // after a few such rounds in a row the roadblock is a fallback.
  private func NoRoadblockPlace(player: Uint32, points: array<Vector4>) -> Void {
    let found = ArraySize(points);
    TandemNative.Log(s"police: no place for a roadblock \(this.m_roadblockAhead) m ahead of player \(player) (\(found) found\(this.Bearings(points)); its car turning \(this.m_roadblockTurn) degrees a second)");
    this.m_roadblockTry += 1;
    if TandemTrafficRules.RoadblockAhead(0.0, 0.0, this.m_roadblockTry) > 0.0 {
      this.m_nextRoadblock = this.m_now;
      return;
    }
    this.m_roadblockTry = 0;
    this.m_nextRoadblock = this.m_now + TandemTrafficRules.RoadblockRetry();
    this.m_roadblockMissed += 1;
    if TandemTrafficRules.RoadblockFallback(this.m_roadblockMissed) {
      this.m_roadblockMissed = 0;
      TandemDegraded.Fallback("police not spawned", s"a roadblock for player \(player): no place on the roads ahead of its car, down to \(this.m_roadblockAhead) m, round after round");
    }
  }

  // The roadblock's car came: it stops what the spawn system told it, is
  // set across the road at its place (once its physics are ready), and
  // its crew get out.
  private func SetRoadblock(car: ref<TandemPoliceCar>, vehicle: ref<VehicleObject>, point: Vector4, way: Vector4, aboard: Int32) -> Void {
    GameInstance.GetPreventionSpawnSystem(this.m_game).InterruptAllActionAndCommands(vehicle);
    let at = Vector4(point.X, point.Y, point.Z + 0.3, 1.0);
    let turn = Vector4.ToRotation(way);
    let placed = TandemVehicles.Teleport(this.m_game, vehicle, at, turn);
    car.placePending = !placed;
    car.placeAt = at;
    car.placeTurn = turn;
    TandemNative.Log(s"police: roadblock \(TandemNames.Of(car.record)) for player \(car.player) across the road (\(aboard) aboard)\(placed ? "" : ", once its physics are ready")");
    if placed {
      this.Dismount(car, vehicle);
    }
  }

  // Set on the road as the game sets its own (HandleRoadblockadeUnitSpawned:
  // ApplyAvgZOffset), and its crew told out of their seats by the AI's own
  // command (AIUnmountCommand, as a mount is asked: MountCommandHandlerTask):
  // units on foot from then, fighting that V's puppet.
  private func Dismount(car: ref<TandemPoliceCar>, vehicle: ref<VehicleObject>) -> Void {
    vehicle.ApplyAvgZOffset();
    let passengers: array<wref<GameObject>>;
    VehicleComponent.GetAllPassengers(this.m_game, car.id, false, passengers);
    let out = 0;
    for passenger in passengers {
      let npc = passenger as NPCPuppet;
      if IsDefined(npc) && this.IsUnit(npc.GetEntityID()) {
        let command = new AIUnmountCommand();
        command.mountData = new MountEventData();
        command.mountData.mountParentEntityId = car.id;
        command.mountData.isInstant = false;
        let evt = new AICommandEvent();
        evt.command = command;
        npc.QueueEvent(evt);
        NPCPuppet.ChangeHighLevelState(npc, gamedataNPCHighLevelState.Combat);
        out += 1;
      }
    }
    TandemNative.Log(s"police: roadblock for player \(car.player): \(out) officer(s) out");
  }

  // A roadblock that V left behind (farther than the game's own despawn
  // distance for its roadblocks): it stands down with its officers, and
  // goes as the cars do.
  private func LeftBehind(car: ref<TandemPoliceCar>, body: ref<VehicleObject>) -> Void {
    if car.stoodDownAt != 0.0 {
      return;
    }
    let system = GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"TandemSystem") as TandemSystem;
    let puppet = IsDefined(system) ? system.PuppetOf(car.player) : null;
    let distance = IsDefined(puppet) ? Vector4.Distance(puppet.GetWorldPosition(), body.GetWorldPosition()) : 100000.0;
    let despawn = TweakDBInterface.GetFloat(t"PreventionSystem.roadblockade_spawn_setup.despawnDistance", 0.0);
    if !TandemTrafficRules.RoadblockLeft(distance, despawn) {
      return;
    }
    TandemNative.Log(s"police: roadblock for player \(car.player) left behind (\(distance) m)");
    for unit in this.m_units {
      if unit.vehicle == car.id {
        this.StandDown(unit);
      }
    }
    this.StandDownCar(car);
  }

  // The chase is over for this car: it stops what it was told and drives
  // off as the game's own do (StartVehicleDeescalationBehavior); its crew
  // stands down as units. The AV leaves on its own.
  private func StandDownCar(car: ref<TandemPoliceCar>) -> Void {
    if car.stoodDownAt != 0.0 {
      return;
    }
    car.stoodDownAt = this.m_now;
    let body = GameInstance.FindEntityByID(this.m_game, car.id) as VehicleObject;
    if IsDefined(body) && !car.av && !car.roadblock && !body.IsDestroyed() {
      GameInstance.GetPreventionSpawnSystem(this.m_game).InterruptAllActionAndCommands(body);
      let panic = new AIVehiclePanicCommand();
      panic.allowSimplifiedMovement = true;
      panic.ignoreTickets = true;
      panic.useSpeedBasedLookupRange = true;
      let evt = new AICommandEvent();
      evt.command = panic;
      body.QueueEvent(evt);
      let ai = body.GetAIComponent();
      if IsDefined(ai) {
        ai.SetInitCmd(panic);
      }
    }
    let what = car.av ? "AV" : car.roadblock ? "roadblock" : "car";
    TandemNative.Log(s"police: \(what) for player \(car.player) stands down");
  }

  // The chase is over for this unit: it forgets the V and walks off, as
  // the game's own units do when the stars are gone.
  private func StandDown(unit: ref<TandemPoliceUnit>) -> Void {
    if unit.stoodDownAt != 0.0 {
      return;
    }
    unit.stoodDownAt = this.m_now;
    let body = GameInstance.FindEntityByID(this.m_game, unit.id) as NPCPuppet;
    if !IsDefined(body) || body.IsDead() {
      return;
    }
    // Back to vanilla's rules with our V.
    body.m_tandemSparesV = false;
    let system = GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"TandemSystem") as TandemSystem;
    let puppet = IsDefined(system) ? system.PuppetOf(unit.player) : null;
    body.StopPoliceBehaviour();
    let tracker = body.GetTargetTrackerComponent();
    if IsDefined(puppet) {
      GameObject.ChangeAttitudeToNeutral(body, puppet);
      GameObject.ChangeAttitudeToNeutral(puppet, body);
      if IsDefined(tracker) {
        tracker.RemoveThreat(tracker.MapThreat(puppet));
      }
    }
    if IsDefined(tracker) {
      tracker.ResetRecentlyDroppedThreat();
    }
    NPCPuppet.ChangeHighLevelState(body, gamedataNPCHighLevelState.Relaxed);
    StatusEffectHelper.ApplyStatusEffect(body, t"PreventionStatusEffect.OnStarDropToZero");
    TandemNative.Log(s"police: unit for player \(unit.player) stands down");
  }

  // ---- owner: whose crime it was ----

  // One of our NPCs calls the police, whoever owns the area: we run that
  // witness, so we say whom it saw. True: not our V, and ours must not be
  // blamed. A remote V's puppet: that player's game is told. Nobody we can
  // name: nobody's star, said. Without another V here: vanilla's rules.
  public func Witnessed(witness: ref<GameObject>) -> Bool {
    if this.m_you == 0u {
      return false;
    }
    let npc = witness as ScriptedPuppet;
    let system = GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"TandemSystem") as TandemSystem;
    if !IsDefined(npc) || !IsDefined(system) {
      return false;
    }
    let others = system.PuppetPlayers();
    let culprit = TandemPolice.CulpritOf(npc);
    if ArraySize(others) == 0 || (IsDefined(culprit) && culprit.IsPlayer()) {
      return false;
    }
    let player = IsDefined(culprit) ? system.PlayerOfPuppet(culprit.GetEntityID()) : 0u;
    if player == 0u {
      TandemNative.Log(s"police: \(TandemNames.Of(npc.GetRecordID())) calls the police on nobody we can name: nobody's star");
      return true;
    }
    TandemStreet.SendCrime(player, 1, 0, 0, 0.0, system.SharedNpcOf(npc.GetEntityID()), 0u, culprit.GetWorldPosition());
    TandemNative.Log(s"police: \(TandemNames.Of(npc.GetRecordID())) calls the police on player \(player)");
    return true;
  }

  // An officer we run turned on a remote V for something it saw that V do.
  // Alone, the officer's fight gives the star at once: that V's game is told,
  // once, while it has none (its own rules refuse a second).
  public func Caused(cause: TandemStreamedPoint) -> Void {
    let system = GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"TandemSystem") as TandemSystem;
    let player = IsDefined(system) ? system.PlayerOfPuppet(cause.other) : 0u;
    if player == 0u || TandemStreet.HeatStage(player) > 0 || !this.CauseDue(player) {
      return;
    }
    let npc = system.SharedNpcOf(cause.entity);
    TandemStreet.SendCrime(player, 2, 1, 0, 0.0, npc, 0u, Vector4(cause.x, cause.y, cause.z, 1.0));
    TandemNative.Log(s"police: our officer \(npc) \(cause.value == 0 ? s"turned on player \(player) for what it saw their V do" : s"heard player \(player) shoot and saw them"): their game is told");
  }

  // An officer of ours heard a remote V's shot (value 1; 2: fired near it or
  // its way). In a fight of its own that V's shots elsewhere count for
  // nothing, as our V's (ReactionManagerComponent.ShouldIgnoreCombatStim).
  public func Heard(cause: TandemStreamedPoint) -> Void {
    let system = GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"TandemSystem") as TandemSystem;
    let player = IsDefined(system) ? system.PlayerOfPuppet(cause.other) : 0u;
    if player == 0u || (cause.value == 1 && !TandemReviveRules.Calm(TandemNative.RemoteVitalsFlags(player))) {
      return;
    }
    let shot = new TandemHeardShot();
    shot.cause = cause;
    shot.at = this.m_now;
    let i = 0;
    while i < ArraySize(this.m_heardShots) {
      if this.m_heardShots[i].cause.entity == cause.entity {
        this.m_heardShots[i] = shot;
        return;
      }
      i += 1;
    }
    ArrayPush(this.m_heardShots, shot);
  }

  // Alone, an officer that heard our V shoot goes for it and gives the star
  // when it sees it: the same here, within 20 s. What the officer does itself
  // stays the game's (it looks into a shot that is not the local player's).
  public func SeeShooters() -> Void {
    let i = ArraySize(this.m_heardShots) - 1;
    while i >= 0 {
      let shot = this.m_heardShots[i];
      let late = this.m_now - shot.at > 20.0;
      let sees = !late && this.OfficerSees(shot.cause.entity, shot.cause.other);
      if sees {
        this.Caused(shot.cause);
      }
      if sees || late {
        ArrayErase(this.m_heardShots, i);
      }
      i -= 1;
    }
  }

  private func OfficerSees(officer: EntityID, shooter: EntityID) -> Bool {
    let body = GameInstance.FindEntityByID(this.m_game, officer) as ScriptedPuppet;
    let doer = GameInstance.FindEntityByID(this.m_game, shooter) as GameObject;
    if !IsDefined(body) || !IsDefined(doer) || !ScriptedPuppet.IsActive(body) {
      return false;
    }
    let senses = body.GetSensesComponent();
    return IsDefined(senses) && senses.IsAgentVisible(doer);
  }

  // The hook's side (ProcessReactionOutput, below), on a job: queued.
  public static func HeardShot(officer: ref<ScriptedPuppet>, shooter: ref<GameObject>, pressing: Bool) -> Void {
    if shooter.IsPlayer() || TandemOwn.IsProxy(officer.GetGame(), officer.GetEntityID()) {
      return;
    }
    TandemStreaming.QueuePoint(TandemPointKind.PoliceCause(), officer.GetEntityID(), shooter.GetEntityID(), n"", shooter.GetWorldPosition(), pressing ? 2 : 1);
  }

  // Not told of in the last 10 s (their star is back here well before).
  private func CauseDue(player: Uint32) -> Bool {
    let i = ArrayFindFirst(this.m_causePlayers, player);
    if i < 0 {
      ArrayPush(this.m_causePlayers, player);
      ArrayPush(this.m_causeAt, this.m_now);
      return true;
    }
    if this.m_now - this.m_causeAt[i] < 10.0 {
      return false;
    }
    this.m_causeAt[i] = this.m_now;
    return true;
  }

  // An NPC answered a hostile stimulus of `doer` (the hook below): queued for
  // the tick when it is an officer we run and a remote V made the stimulus. A
  // copy's answer is its own (TandemCopysOwn); an officer that turned any
  // other way (a threat it took, an ally's fight) names no V's deed.
  public static func SawCause(officer: ref<ScriptedPuppet>, doer: ref<GameObject>) -> Void {
    if !officer.IsPrevention() || doer.IsPlayer() || TandemOwn.IsProxy(officer.GetGame(), officer.GetEntityID()) {
      return;
    }
    TandemStreaming.QueuePoint(TandemPointKind.PoliceCause(), officer.GetEntityID(), doer.GetEntityID(), n"", doer.GetWorldPosition(), 0);
  }

  // An officer took `target` as its combat target: vanilla's moment for the
  // star on our own V, whatever led there. For a remote V only when the
  // officer had just turned to that V's deed.
  public static func TookTarget(officer: ref<ScriptedPuppet>, target: ref<GameObject>) -> Void {
    if officer.IsPrevention() && !target.IsPlayer() && TandemPolice.Answers(officer, target) {
      TandemPolice.SawCause(officer, target);
    }
  }

  // One of its last reactions, begun in the last 20 s, was to an intruder and
  // `doer` made it (BegunAt).
  private static func Answers(officer: ref<ScriptedPuppet>, doer: ref<GameObject>) -> Bool {
    let reactions = officer.GetStimReactionComponent();
    if !IsDefined(reactions) {
      return false;
    }
    let game = officer.GetGame();
    let since = EngineTime.ToFloat(GameInstance.GetSimTime(game)) - 20.0;
    let last = reactions.GetReactionCache();
    for reaction in last {
      if IsDefined(reaction) && TandemPolice.BegunAt(game, reaction) > since && TandemPolice.ToIntruder(reaction.reactionBehaviorName) && TandemPolice.InReaction(game, reaction) == doer {
        return true;
      }
    }
    return false;
  }

  // An officer's ways into a fight: a crime seen, a throw, a warning not
  // heeded. A noise looked into or a look is none.
  private static func ToIntruder(behaviour: gamedataOutput) -> Bool {
    return Equals(behaviour, gamedataOutput.Intruder) || Equals(behaviour, gamedataOutput.ProjectileInvestigate) || Equals(behaviour, gamedataOutput.Reprimand);
  }

  // The V an NPC reacts to (none: null). A crowd's caller is handed the local
  // V as its target whoever it saw: what it reacted to before is kept for it
  // (m_tandemSaw, OnCrowdCallingPoliceEvent below).
  private static func CulpritOf(npc: ref<ScriptedPuppet>) -> ref<GameObject> {
    let now = EngineTime.ToFloat(GameInstance.GetSimTime(npc.GetGame()));
    if npc.m_tandemSawAt > 0.0 && now - npc.m_tandemSawAt < 20.0 {
      return npc.m_tandemSaw;
    }
    return TandemPolice.SeenBy(npc);
  }

  // A crowd's call begun: the reaction is the call, its target the local V.
  private static func CallBegun(reaction: ref<AIReactionData>) -> Bool {
    return IsDefined(reaction) && Equals(reaction.reactionBehaviorName, gamedataOutput.CallPolice) && IsDefined(reaction.stimTarget) && reaction.stimTarget.IsPlayer();
  }

  // After the event: what the caller saw kept, if a call was begun by it.
  public static func KeepSaw(npc: ref<ScriptedPuppet>, saw: ref<GameObject>, desired: ref<AIReactionData>, pending: ref<AIReactionData>) -> Void {
    if IsDefined(npc) && TandemNative.IsStarted() && (TandemPolice.CallBegun(desired) || TandemPolice.CallBegun(pending)) {
      npc.m_tandemSaw = saw;
      npc.m_tandemSawAt = EngineTime.ToFloat(GameInstance.GetSimTime(npc.GetGame()));
    }
  }

  public static func SeenBy(npc: ref<ScriptedPuppet>) -> ref<GameObject> {
    let reactions = npc.GetStimReactionComponent();
    if !IsDefined(reactions) {
      return null;
    }
    let active = reactions.GetActiveReactionData();
    let desired = reactions.GetDesiredReactionData();
    // (Its own call running names the local V, whoever it saw: the mark kept
    // for it, KeepSaw, is over after 20 s.)
    if (!IsDefined(active) && !IsDefined(desired)) || TandemPolice.CallBegun(active) || TandemPolice.CallBegun(desired) {
      return TandemPolice.LastFear(npc.GetGame(), reactions.GetReactionCache());
    }
    let doer = TandemPolice.InReaction(npc.GetGame(), active);
    return IsDefined(doer) ? doer : TandemPolice.InReaction(npc.GetGame(), desired);
  }

  // A passer-by calls once its fright is over, its reaction gone: the V its
  // last one was at, if that was a fright begun in the last 30 s. The last
  // alone: an older one is another crime's. A fright at a car names nobody:
  // who drove it then is not known now. (Its own call is no reaction to
  // anyone: the game hands it the local V.)
  private static func LastFear(game: GameInstance, past: array<ref<AIReactionData>>) -> ref<GameObject> {
    let i = ArraySize(past) - 1;
    while i >= 0 && IsDefined(past[i]) && Equals(past[i].reactionBehaviorName, gamedataOutput.CallPolice) {
      i -= 1;
    }
    if i < 0 || !IsDefined(past[i]) || !TandemPolice.IsFright(past[i].reactionBehaviorName) || IsDefined(past[i].stimTarget as VehicleObject) {
      return null;
    }
    let kept = TweakDBInterface.GetFloat(t"AIGeneralSettings.recentReactionValidTimeStamp", 120.0);
    let left = past[i].recentReactionTimeStamp - EngineTime.ToFloat(GameInstance.GetSimTime(game));
    return left > kept - 30.0 ? TandemPolice.InReaction(game, past[i]) : null;
  }

  private static func IsFright(behaviour: gamedataOutput) -> Bool {
    return Equals(behaviour, gamedataOutput.Panic) || Equals(behaviour, gamedataOutput.Flee) || Equals(behaviour, gamedataOutput.WalkAway) || Equals(behaviour, gamedataOutput.Surrender);
  }

  private static func InReaction(game: GameInstance, data: ref<AIReactionData>) -> ref<GameObject> {
    // (A body found: the game names the local V, whoever killed.)
    if !IsDefined(data) || Equals(data.stimType, gamedataStimType.DeadBody) {
      return null;
    }
    let attack = data.stimInvestigateData;
    return TandemPolice.DoerOf(game, data.stimTarget, attack.attackInstigator as GameObject, TandemPolice.BegunAt(game, data));
  }

  // When a reaction began: vanilla stamps it then with the time it is kept
  // until (CacheReaction). One not begun yet: now.
  private static func BegunAt(game: GameInstance, data: ref<AIReactionData>) -> Float {
    if data.recentReactionTimeStamp > 0.0 {
      return data.recentReactionTimeStamp - TweakDBInterface.GetFloat(t"AIGeneralSettings.recentReactionValidTimeStamp", 120.0);
    }
    return EngineTime.ToFloat(GameInstance.GetSimTime(game));
  }

  // The V behind a stimulus: its source, the driver of a car that is its
  // source, else the attack's instigator. Vanilla fills that last one with the
  // local V where it knows none (a car with no driver), so our V only when it
  // did something in the 10 s before the reaction began (`at`): a caller slow
  // to its phone asks long after.
  public static func DoerOf(game: GameInstance, source: wref<GameObject>, instigator: wref<GameObject>, at: Float) -> ref<GameObject> {
    let car = source as VehicleObject;
    let doer: ref<GameObject> = IsDefined(car) ? VehicleComponent.GetDriver(game, car, car.GetEntityID()) : source;
    if TandemPolice.IsV(game, doer) {
      return doer;
    }
    if !TandemPolice.IsV(game, instigator) || (instigator.IsPlayer() && !TandemPolice.ActedBefore(game, at)) {
      return null;
    }
    return instigator;
  }

  public static func Before(act: Float, at: Float) -> Bool {
    return act > 0.0 && act > at - 10.0 && act < at + 1.0;
  }

  private static func IsV(game: GameInstance, body: wref<GameObject>) -> Bool {
    let system = GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemSystem") as TandemSystem;
    return IsDefined(body) && (body.IsPlayer() || (IsDefined(system) && system.PlayerOfPuppet(body.GetEntityID()) != 0u));
  }

  private static func ActedBefore(game: GameInstance, at: Float) -> Bool {
    let prevention = GameInstance.GetScriptableSystemsContainer(game).Get(n"PreventionSystem") as PreventionSystem;
    return IsDefined(prevention) && prevention.TandemActedBy(at);
  }

  // An officer or a turret of ours opens on someone. True when that is a
  // remote V's puppet: its game hears of the fight, ours is not in it (in an
  // area another game owns, that turret is that game's: it says so there).
  public func Engaged(officer: ref<GameObject>, target: ref<GameObject>) -> Bool {
    if this.m_you == 0u || !IsDefined(target) {
      return false;
    }
    let system = GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"TandemSystem") as TandemSystem;
    let player = IsDefined(system) ? system.PlayerOfPuppet(target.GetEntityID()) : 0u;
    if player == 0u {
      return false;
    }
    if !TandemArea.Owns() {
      return true;
    }
    let npc = IsDefined(officer) ? system.SharedNpcOf(officer.GetEntityID()) : 0u;
    TandemStreet.SendCrime(player, 2, 1, 0, 0.0, npc, 0u, target.GetWorldPosition());
    return true;
  }
}

// ---- the game's prevention system ----

// The district's police data it spawns from (set as V changes district).
@addMethod(PreventionSystem)
public final func TandemPreset() -> wref<DistrictPreventionData_Record> {
  return this.m_preventionPreset;
}

// The heat table of a level in the district's matrix (the strategies'
// ranges, the cooldowns), for a remote V's level.
@addMethod(PreventionSystem)
public final func TandemHeatTable(stage: Int32) -> wref<PreventionHeatTable_Record> {
  if !IsDefined(this.m_preventionDataMatrix) || stage < 0 || stage > 5 {
    return null;
  }
  return this.GetDataTableForHeat(IntEnum<EPreventionHeatStage>(stage));
}

// (test, police report) How many of the viewers our prevention system has
// of our V are proxies of another game's NPCs: only TandemPolice.Watch puts
// those there (a proxy's brain is off), and only while another game runs
// our area.
@addMethod(PreventionSystem)
public final func TandemProxyViewers(npcs: ref<TandemNpcs>) -> Int32 {
  let count = 0;
  if !IsDefined(npcs) {
    return count;
  }
  for viewer in this.m_viewers {
    if IsDefined(viewer) && npcs.IsProxyEntity(viewer.GetEntityID()) {
      count += 1;
    }
  }
  return count;
}

// A follower's V the area owner's officers see is a V the police fight, as
// vanilla reads it: TryUpdateStarState (final.reds:141358) keeps the stars
// active and the last known position on our V while any police agent of its
// registry is in combat with the player, and lets them go grey (2.5 s), then
// searching and lost, otherwise. The owner's officers are proxies here, in
// no agent registry: alone, our stars went grey the moment they came and
// stayed so under their fire. Job thread safe: it only reads (a flag the
// tick sets, TandemPolice.Watch).
@wrapMethod(PoliceAgentRegistry)
public final func IsPoliceInCombatWithPalyer() -> Bool {
  return wrappedMethod() || TandemPolice.OwnersPoliceSee(this.m_game);
}

// ---- another player's chase is not our V's heat ----
//
// Vanilla's prevention system knows one culprit, "the player". Around a
// chase our game runs for another V it hears inputs that name nobody (a
// witness of the fight calling it in: CallPolice and the native
// CrowdCallingPoliceEvent name the local V; a prevention turret opening on
// whatever it follows; the native stolen-vehicle request), and each raises
// a V at no star to one (OnCrimeWitnessRequest, OnCombatStartedRequest,
// OnVehicleStolenRequest: final.reds:141470-141500). Seen in game: units
// and MaxTac out for a guest's puppet 3 m from the host's V, and "our
// wanted level 1" for a V that did nothing (police-host-cars, 2026-11-21;
// which input it was is not in that log: every first star is logged with
// its reason since).
//
// While our game answers another player's heat (TandemPolice.Answering)
// and our V has no star, a first star needs our V to have done something:
// an input vanilla attributes by the hit's instigator (damage, a kill, an
// officer hit, a car it blew up: these mark it, TandemOwnAct), a crime the
// area's owner saw (TandemPolice.OnCrime), or damage it dealt in the last
// 10 s (PlayerPuppet.GetLastDamageInflictedTime: what a witness would have
// seen). A quest's level (SetWantedLevel) always counts. With a star,
// vanilla's rules: the fight is our V's too.

// When our V last did what the prevention system scores (simulation time).
@addField(PreventionSystem)
private let m_tandemOwnActAt: Float;

@addField(PreventionSystem)
private let m_tandemOwnAct: Bool;

@addMethod(PreventionSystem)
public final func TandemOwnAct() -> Void {
  this.m_tandemOwnAct = true;
  this.m_tandemOwnActAt = EngineTime.ToFloat(GameInstance.GetSimTime(this.GetGameInstance()));
}

// A first star for this reason would be another player's chase heard as
// our V's crime. Reads only.
@addMethod(PreventionSystem)
public final func TandemNotOurs(reason: String) -> Bool {
  let game = this.GetGameInstance();
  if NotEquals(this.m_heatStage, EPreventionHeatStage.Heat_0) || Equals(reason, "QuestEvent") || Equals(reason, "DEBUG") || Equals(reason, "KillPrevention") {
    return false;
  }
  let police = TandemPolice.Of(game);
  if !IsDefined(police) || !police.Answering() {
    return false;
  }
  return !this.TandemActed();
}

// Our V did something in the last 10 s: an act that marks it (TandemOwnAct)
// or damage it dealt. Reads only.
@addMethod(PreventionSystem)
public final func TandemActed() -> Bool {
  let game = this.GetGameInstance();
  let now = EngineTime.ToFloat(GameInstance.GetSimTime(game));
  if this.m_tandemOwnAct && now - this.m_tandemOwnActAt < 10.0 {
    return true;
  }
  let player = GetPlayer(game);
  if !IsDefined(player) {
    return false;
  }
  let dealt = EngineTime.ToFloat(player.GetLastDamageInflictedTime());
  return dealt > 0.0 && now - dealt < 10.0;
}

// Our V threw or launched something, on the tick (Throws.reds OnOurThrow):
// asked for what a witness saw alone. It hurts nobody by itself, so it is no
// act of TandemActed's, which lets a star in.
@addField(PreventionSystem)
private let m_tandemThrewAt: Float;

@addMethod(PreventionSystem)
public final func TandemThrew() -> Void {
  this.m_tandemThrewAt = EngineTime.ToFloat(GameInstance.GetSimTime(this.GetGameInstance()));
}

// Our V did what a witness that began to react at `at` could have seen: an
// act that marks it, damage dealt, a throw, each by its last time, in the
// 10 s before (1 s after: the stamps of one frame). Reads only.
@addMethod(PreventionSystem)
public final func TandemActedBy(at: Float) -> Bool {
  let player = GetPlayer(this.GetGameInstance());
  let dealt = IsDefined(player) ? EngineTime.ToFloat(player.GetLastDamageInflictedTime()) : 0.0;
  return TandemPolice.Before(dealt, at) || TandemPolice.Before(this.m_tandemThrewAt, at) || (this.m_tandemOwnAct && TandemPolice.Before(this.m_tandemOwnActAt, at));
}

// A first star asked by the copy of an officer another game runs, our V
// having done nothing: that copy's own reaction, not its officer's. (A
// `Crime` from the officer's game marks our V's act: a witness, a turret. An
// officer there that turns on our puppet unhit says none: police.md, limits.)
// Seen: officers of the host's just come into a partner's sight beside a
// fight, their brains not off yet, took its V as their target for 0.2 s and
// it got a star (round-1, 2026-12-24). Whether anybody is wanted or not. A
// copy our V hit is not its own doing (OwnHitAt: a light hit too, as in single
// player any hit on an officer gives the star).
@addMethod(PreventionSystem)
public final func TandemCopysOwn(requester: wref<GameObject>) -> Bool {
  if NotEquals(this.m_heatStage, EPreventionHeatStage.Heat_0) || !IsDefined(requester) {
    return false;
  }
  if !TandemOwn.IsProxy(this.GetGameInstance(), requester.GetEntityID()) || this.TandemActed() {
    return false;
  }
  let officer = requester as NPCPuppet;
  return !IsDefined(officer) || TandemPolice.OwnHitAt(officer) <= 0.0;
}

// The one place the level changes: nothing of another player's chase gets
// our V its first star, whatever path it came by.
@wrapMethod(PreventionSystem)
private final func ChangeHeatStage(newHeatStage: EPreventionHeatStage, heatChangeReason: String) -> Void {
  if EnumInt(newHeatStage) > 0 && Equals(this.m_heatStage, EPreventionHeatStage.Heat_0) && TandemNative.IsStarted() {
    if this.TandemNotOurs(heatChangeReason) {
      TandemNative.Log(s"police: heat refused for our V (\(heatChangeReason)): it did nothing, the police here are after another player");
      return;
    }
    let police = TandemPolice.Of(this.GetGameInstance());
    let v = GetPlayer(this.GetGameInstance());
    let now = EngineTime.ToFloat(GameInstance.GetSimTime(this.GetGameInstance()));
    let dealt = IsDefined(v) ? now - EngineTime.ToFloat(v.GetLastDamageInflictedTime()) : -1.0;
    TandemNative.Log(s"police: our V gets heat (\(heatChangeReason)): answering another's chase \(IsDefined(police) && police.Answering()), our own act \(this.m_tandemOwnAct ? now - this.m_tandemOwnActAt : -1.0) s ago, our V's last hit \(dealt) s ago");
  }
  wrappedMethod(newHeatStage, heatChangeReason);
}

// Damage and kills, sent when the instigator is our V: its own.
@wrapMethod(PreventionSystem)
protected final func OnPreventionDamage(evt: ref<PreventionDamage>) -> Void {
  // A partner (friendly fire): no crime, and no act that would make the
  // chase after them ours too.
  if TandemCombat.PuppetPlayer(this.GetGameInstance(), evt.target) != 0u {
    return;
  }
  this.TandemOwnAct();
  wrappedMethod(evt);
}

// A car our V shot that blows up (VehicleComponent.OnDeath, m_hitByPlayer).
@wrapMethod(PreventionSystem)
private final func OnVehicleExplosion() -> Void {
  this.TandemOwnAct();
  wrappedMethod();
}

// An officer our V hit (NPCPuppet.OnDamageReceived), an officer that made
// our V its combat target (SetTopThreatToCombatTarget, final.reds 461515),
// or a prevention turret opening on its target: none names what our V did.
// A hit of our V's counts through its damage time (TandemNotOurs); a unit
// sent for another player that turned on our V is not our act
// (police-host-cars, b32: 'our own act 0 s ago' from that request, a first
// star for our V 0.6 s after it was kept off it).
@wrapMethod(PreventionSystem)
protected final func OnCombatStartedRequest(request: ref<PreventionCombatStartedRequest>) -> Void {
  if this.TandemCopysOwn(request.requester) {
    TandemNative.Log("police: an officer's copy turned on our V by itself: not counted, our V did nothing here");
    return;
  }
  if this.TandemNotOurs("EnterCombat") {
    TandemNative.Log(s"police: \(IsDefined(request.requester as SensorDevice) ? "a turret's" : "an officer's") fight not counted against our V: it did nothing, the police here are after another player");
    return;
  }
  wrappedMethod(request);
}

// A witness's call names the local V whoever it saw.
@wrapMethod(PreventionSystem)
protected final func OnCrimeWitnessRequest(request: ref<PreventionCrimeWitnessRequest>) -> Void {
  if this.TandemNotOurs("CrimeWitness") {
    TandemNative.Log("police: a witness's call not counted against our V: it did nothing, the police here are after another player");
    return;
  }
  wrappedMethod(request);
}

// A police vehicle taken: ours when our V sits in one.
@wrapMethod(PreventionSystem)
protected final func OnVehicleStolenRequest(request: ref<PreventionVehicleStolenRequest>) -> Void {
  let game = this.GetGameInstance();
  if VehicleComponent.IsMountedToVehicle(game, GetPlayer(game)) {
    this.TandemOwnAct();
  } else if this.TandemNotOurs("PlayerStoleVehicle") {
    TandemNative.Log("police: a stolen police vehicle not counted against our V: it sits in none, the police here are after another player");
    return;
  }
  wrappedMethod(request);
}

// A game that follows spawns no police of its own: the area's owner does.
@wrapMethod(PreventionSystem)
private final func RequestUnitSpawn(recordID: TweakDBID, spawnTransform: WorldTransform) -> Void {
  if TandemPolice.Follows(this.GetGameInstance()) {
    return;
  }
  wrappedMethod(recordID, spawnTransform);
}

@wrapMethod(PreventionSystem)
private final func SpawnPoliceVehicle() -> Uint32 {
  if TandemPolice.Follows(this.GetGameInstance()) {
    return 0u;
  }
  return wrappedMethod();
}

@wrapMethod(PreventionSystem)
private final func SpawnRoadblockade(heatStage: EPreventionHeatStage) -> Void {
  if TandemPolice.Follows(this.GetGameInstance()) {
    return;
  }
  wrappedMethod(heatStage);
}

@wrapMethod(PreventionSystem)
private final func RequestAVSpawnAtPosition(position: Vector3) -> Void {
  if TandemPolice.Follows(this.GetGameInstance()) {
    return;
  }
  wrappedMethod(position);
}

// The owner's units for a remote V come back through the game's own
// spawn callback: they are ours to register, not the game's.
@wrapMethod(PreventionSystem)
private final func OnPreventionUnitSpawnedRequest(request: ref<PreventionUnitSpawnedRequest>) -> Void {
  let police = TandemPolice.Of(this.GetGameInstance());
  if IsDefined(police) && police.TakeSpawn(request.requestResult) {
    return;
  }
  wrappedMethod(request);
}

// A prevention turret that opens on its target reports a fight with "the
// player", whatever the target. When it is a remote V, that V's game is
// told instead.
@wrapMethod(PreventionSystem)
public final static func CombatStartedRequestToPreventionSystem(context: GameInstance, requester: wref<GameObject>) -> Void {
  let turret = requester as SensorDevice;
  let police = TandemPolice.Of(context);
  if IsDefined(turret) && IsDefined(police) && police.Engaged(turret, turret.GetCurrentlyFollowedTarget()) {
    return;
  }
  wrappedMethod(context, requester);
}

// An NPC turns at once on whoever made a hostile stimulus: a driver, or anyone
// when it is in a workspot. An officer only for some it saw
// (StimFilters.CanTriggerPreventionCombatDirectly: a car rammed or taken, a
// crime, a fight's hit). On our own V vanilla goes on to the star; on a
// remote V's puppet that V's game is told.
// job thread safe: calls the game's method, reads, and queues
// (TandemStreaming.QueuePoint).
@wrapMethod(ReactionManagerComponent)
private final func TryTriggerCombatOrAlertedFromHostileStim(stimEvent: ref<StimuliEvent>, stimData: ref<StimEventTaskData>, reactionData: ref<AIReactionData>, instigator: ref<GameObject>) -> Bool {
  let turned = wrappedMethod(stimEvent, stimData, reactionData, instigator);
  let officer = this.GetOwnerPuppet();
  if turned && TandemNative.IsStarted() && IsDefined(officer) && IsDefined(instigator) {
    TandemPolice.SawCause(officer, instigator);
  }
  return turned;
}

// An officer that takes a gunshot for an intruder's: vanilla turns that to
// looking into it when it is not the local player's (final.reds:69125). Left
// so; a remote V's is queued. Its distance and hearing were judged before.
// job thread safe: calls the game's method, reads, and queues
// (TandemStreaming.QueuePoint).
@wrapMethod(ReactionManagerComponent)
private final func ProcessReactionOutput(stimData: ref<StimEventTaskData>, stimParams: StimParams) -> Void {
  let officer = this.GetOwnerPuppet();
  let output = stimParams.reactionOutput;
  let stim = stimData.cachedEvt;
  if TandemNative.IsStarted() && IsDefined(officer) && officer.IsPrevention() && Equals(output.reactionBehavior, gamedataOutput.Intruder) && StimFilters.IsGunshot(stim.GetStimType()) && IsDefined(stim.sourceObject) {
    let pressing = this.IsTargetPositionClose(stim.sourcePosition, 12.0) || ReactionManagerComponent.InGunshotCone(stim.sourceObject, officer);
    TandemPolice.HeardShot(officer, stim.sourceObject, pressing);
  }
  wrappedMethod(stimData, stimParams);
}

// An officer on its feet turns by its behaviour, not at the stimulus: the fight
// is known when it takes its target.
// job thread safe: calls the game's method, reads, and queues
// (TandemStreaming.QueuePoint).
@wrapMethod(AICombatTargetHelper)
public final static func SetNewCombatTarget(context: ScriptExecutionContext, target: ref<GameObject>) -> Bool {
  let taken = wrappedMethod(context, target);
  let officer = ScriptExecutionContext.GetOwner(context) as ScriptedPuppet;
  if taken && TandemNative.IsStarted() && IsDefined(officer) && IsDefined(target) {
    TandemPolice.TookTarget(officer, target);
  }
  return taken;
}

// What a crowd's caller reacted to before the game hands it the local V as
// the one it saw (Police.reds CulpritOf).
@addField(ScriptedPuppet)
public let m_tandemSaw: wref<GameObject>;

// When (simulation time; 0: no such call): a call broken off leaves it, so it
// counts for 20 s only.
@addField(ScriptedPuppet)
public let m_tandemSawAt: Float;

// Only the one registered caller begins a call here; the others get the
// event too (final.reds IsCaller).
// job thread safe: the game's method, then two fields of this NPC's own body.
@wrapMethod(ReactionManagerComponent)
protected cb func OnCrowdCallingPoliceEvent(evt: ref<CrowdCallingPoliceEvent>) -> Bool {
  let npc = this.GetOwnerPuppet();
  let saw = IsDefined(npc) && TandemNative.IsStarted() ? TandemPolice.SeenBy(npc) : null;
  let result = wrappedMethod(evt);
  TandemPolice.KeepSaw(npc, saw, this.m_desiredReaction, this.m_pendingReaction);
  return result;
}

// An NPC that calls the police names "the player": the local V, whoever it
// saw. When it saw a remote V, that V's game is told instead. A copy's call
// is its own reaction: the witness's own game makes it.
@wrapMethod(CallPolice)
protected func Activate(context: ScriptExecutionContext) -> Void {
  let owner = ScriptExecutionContext.GetOwner(context);
  if IsDefined(owner) && TandemOwn.IsProxy(owner.GetGame(), owner.GetEntityID()) {
    return;
  }
  let police = IsDefined(owner) ? TandemPolice.Of(owner.GetGame()) : null;
  let told = IsDefined(police) && police.Witnessed(owner);
  let caller = owner as ScriptedPuppet;
  if IsDefined(caller) {
    caller.m_tandemSawAt = 0.0;
  }
  if told {
    return;
  }
  wrappedMethod(context);
}
