// The game-thread side of a session: samples the local V, spawns and removes
// the other players' puppets, and hands each puppet to the plugin's movement
// controller. Movement itself happens in the plugin, on the animation thread.

public class TandemPuppet {
  public let player: Uint32;
  public let name: String;
  public let id: EntityID;
  public let controlled: Bool;
  public let record: String;
  public let body: Int32;
  public let dressed: Bool;
  public let seenAt: Float;
  public let dressedAt: Float;
  // A body look is on it (theirs, or a stand-in): V's templates have no
  // meshes of their own, and clothes alone would float in the air.
  public let bodyOn: Bool;
  // The items its hands put away at their last change (TandemWeapons.Discard).
  public let putAway: array<ItemID>;
  // The last items its hands held (NoteGiven): one of them on the ground is
  // a copy it let fall.
  public let given: array<ItemID>;
  public let lookRetryAt: Float;
  // Hidden while its clothes come (Dressing.reds), since that time of the
  // world; and whether it was built in place of another body of its player.
  public let undressed: Bool;
  public let undressedAt: Float;
  public let again: Bool;
  // The looks received for this player that the puppet wears (0: ours, as a
  // stand-in), and the clothes it was given.
  public let appearanceChanges: Int32;
  public let worn: array<TweakDBID>;
  // When its head is counted, once a body (TandemDressing.CheckHead; 0: done).
  public let headAt: Float;
  // The held items received for this player that the puppet holds.
  public let heldChanges: Int32;
  // What its hands were last asked to hold, and when they are looked at
  // again (0: not due): a second ask while the first item still spawns
  // took it away, the hand stayed empty (presence-audio, 2026-11-21).
  public let askedRight: TweakDBID;
  public let askedLeft: TweakDBID;
  public let armCheckAt: Float;
  // The two make a pair the game dual wields (TandemWeapons.IsPair).
  public let dual: Bool;
  // Its own arms hidden while an arm cyberware is drawn in its hand
  // (TandemArms.Drive), and when they are looked at again.
  public let armsHidden: Bool;
  public let armsCheckAt: Float;
  // The parts we switched off (only those are switched on again).
  public let armsOff: array<CName>;
  // The arm cyberware in its hand, since when none of its hands was seen,
  // the looks in a row that found them, and that they are missing, said.
  public let armsDrawn: TweakDBID;
  public let armsDrawnAt: Float;
  public let armsSeen: Int32;
  public let armsMissing: Bool;
  // The drawn arms we put on its body ourselves (TandemArms.Other; 0 none),
  // and that they wait for another look's arms under them (MakeRoom).
  public let armsPut: Int32;
  public let armsWait: Bool;
  // Its feet as its look goes on: 0 not asked yet, 1 flat, 2 in shoes; and as
  // they are on its body (TandemOutfit.Feet).
  public let feet: Int32;
  public let feetPut: Int32;
  // The holstered parts its look has under a drawn one's name, by themselves:
  // a drawn one's may have their very names (TandemArms.KindOn).
  public let armsOwn: array<wref<IComponent>>;
  // TandemArms.Reach as its hands were first seen.
  public let armsReach: Float;
  // Its mantis blades' bones are held out (TandemArms.Blades).
  public let armsBlades: Bool;
  // Its drawn arm's parts held back until they are in its own colours, and
  // since when it is drawn (TandemArmColours.Paint).
  public let armsUnpainted: array<wref<IComponent>>;
  public let armsHeldAt: Float;
  // Its look's arms are new on the same body until then (TandemArms.Fresh).
  public let armsFreshUntil: Float;
  public let armsPainted: Bool;
  // Its gorilla arms' forearms are looked after under a sleeve.
  public let armsSleeves: Bool;
  // Asks refused in a row (the body not there yet): asked again sooner.
  public let armRefused: Int32;
  // (a puppet) how many times a taken ask was looked at again since.
  public let armRechecks: Int32;
  // Vehicles: the seats received for this player that the puppet sits in;
  // the copy of their car while they drive it; where the puppet is mounted;
  // a seat waiting for its vehicle to exist.
  public let seatChanges: Int32;
  public let car: EntityID;
  public let seatedIn: EntityID;
  // The car it is out of for a moment, to be seated in it again
  // (TandemSeats.OutToWait).
  public let outOf: EntityID;
  // The vehicle we last mounted it in, our last request (1 in, 2 out) while
  // the engine has not shown it done, and when (TandemSeats.Settle).
  public let mountedCar: EntityID;
  // Its body's own mind (TandemSeats.Forget) keeps the mount we took off:
  // said.
  public let mindStays: Bool;
  // On foot since it got out of a seat, until our controller is seen to move
  // it (TandemPuppetDriving.OnFoot; 0: not watched); when it was handed over
  // again (0: not).
  public let footAt: Float;
  public let footAgain: Float;
  // The watch (`footAt`) in which the idle controller gave way to ours (TakesIdle).
  public let footIdle: Float;
  // Out of its seat, its body seen free of the seat's controller since.
  public let footFree: Bool;
  // On its feet without our controller, no seat in it, since then
  // (TandemPuppetDriving.WatchLost; 0: ours is on it); when it is looked at
  // next.
  public let lostAt: Float;
  public let lostCheckAt: Float;
  public let seatFlight: Int32;
  public let seatFlightAt: Float;
  public let settleTries: Int32;
  public let seatedSlot: CName;
  public let wantsSeat: Bool;
  // Out of a seat: our movement controller goes back on at this time.
  public let reattachAt: Float;
  // No free seat for it in the vehicle it rides here (a quest NPC sits
  // there): hidden until one frees; tried again at this time.
  public let seatRetryAt: Float;
  // Seated: when its place in its seat is checked next (CheckSeat), and how
  // many times it was seated again for being off it.
  public let seatCheckAt: Float;
  public let seatTries: Int32;
  // It gave its seat up to someone of our world (TandemSeats.CheckSeat):
  // once per seat it is said in.
  public let seatYielded: Bool;
  // Until when its car's body waits for the street car it got into to be
  // said taken (TandemSeats.OwnCar; 0: not waiting).
  public let adoptUntil: Float;
  // Since when its car's copy, found, has no place yet or, gone, is waited
  // for (TandemSeats.WaitedOut, CopyGone; 0: not waiting).
  public let copyWaitAt: Float;
  // Seated from afar, hidden until a pose of the seat comes (TandemSeats.
  // HideLate; 0: not), and the newest pose's time when it was seated.
  public let latePoseAt: Float;
  public let latePoseFrom: Uint64;
  // Its car's body is one we spawned, not a car of the world.
  public let carOurs: Bool;
  // The vehicle its player's seat said when that copy became its car's
  // (TandemSeats.CarOfSeat): not the copy's own record, which another game's
  // stand-in for a mod's vehicle may differ from.
  public let carRecord: TweakDBID;
  // Getting into or out of a seat the engine's way (TandemSeats.StartEntry,
  // StartExit; vehicles.md, "Getting in and out"): until when (0: none), in
  // which car and seat, out or in; whether the seat it is due was asked for
  // while it stood on foot; its player's last hard way out of a seat
  // (VehicleExit, Wheels.reds; 0: none).
  public let seatMoveUntil: Float;
  public let seatMoveCar: EntityID;
  public let seatMoveSlot: CName;
  // On the back of a bike (TandemPillion.DriveHold): it holds its rider, or
  // rests its hands on its thighs when `pillionRider` is false.
  public let pillionHolds: Bool;
  public let pillionRider: Bool;
  public let seatMoveOut: Bool;
  public let seatFromFoot: Bool;
  public let hardExitAt: Float;
  // Rides (Transit.reds): the rides received we acted on; on the NCART, 1
  // seated in a train of ours, 2 hidden and carried along; that train; when
  // the hidden body was last placed; the notices shown; its last station.
  public let transitChanges: Int32;
  public let transitMode: Int32;
  public let transitTrain: EntityID;
  public let transitPlacedAt: Float;
  public let transitNoticed: Bool;
  public let transitSkipNoticed: Bool;
  public let transitAt: Int32;
  public let stance: gamedataNPCStanceState;
  public let stanceFeature: CName;
  // Its attitude group (Attitudes.reds), as read back once set.
  public let grouped: Bool;
  public let group: CName;
  // It was in a boss's grab here (Grabs.reds EndPairs): not to be teleported.
  public let wasPaired: Bool;
  // Teleports the movement controller asked for (SnapPuppet).
  public let snaps: Int32;
  // When the body was last put where its player is (SnapPuppet; 0: never).
  public let snapAt: Float;
  // An arrival from afar (a fast travel, a join, a respawn) is not a pop:
  // hidden as it jumps, faded in at its new place from this time (0: none).
  public let arrivalAt: Float;
  // Its collider off while our V touches it (PuppetDriving.reds
  // DriveContact), on the body it was turned off on.
  public let colliderOff: Bool;
  public let colliderBody: EntityID;
  // Its influence obstacle on (PuppetDriving.reds DriveObstacle), on the
  // body it was set on.
  public let obstacleOn: Bool;
  public let obstacleBody: EntityID;
  // Its body kept by our controller against the game's own (PuppetDriving
  // .reds DriveBody), on the body it was told for.
  public let keepsBody: Bool;
  public let keptBody: EntityID;
  // Consistency (CheckPuppets): since when its player is not in the session.
  public let orphanSince: Float;
}

// A puppet on its way out, removed over several frames: deleting a vehicle
// with a body mounted in it, then the body, in one frame froze the game
// (2026-11-18, engine hang dump, all threads waiting).
public class TandemLeaving {
  public let player: Uint32;
  public let id: EntityID;
  public let car: EntityID;
  // A mount asked for its body may still land until then (0: none).
  public let mountUntil: Float;
  // In which vehicle (a passenger's is not its own car).
  public let mountedCar: EntityID;
  public let since: Float;
  public let bodyGone: Bool;
  // Left as its session ended: `player` is that session's number, which
  // the next one may give someone else (its car is nobody's then).
  public let ended: Bool;
}

// A player who joined before V's bodies were ready.
public class TandemJoin {
  public let player: Uint32;
  public let name: String;
  public let body: Int32;
}

public class TandemTick extends DelayCallback {
  public let system: wref<TandemSystem>;
  // The chain it belongs to: a session starting or ending starts a new one.
  public let gen: Int32;

  public func Call() -> Void {
    if IsDefined(this.system) {
      this.system.OnTick(this.gen);
    }
  }
}

public class TandemSystem extends ScriptableSystem {
  private let m_inGame: Bool;
  // The two clocks exact at the last tick, and the steps since the one
  // before (StepClocks).
  private let m_worldSeconds: Double;
  private let m_realSeconds: Double;
  private let m_clocksRead: Bool;
  private let m_frameSeconds: Float;
  private let m_realFrameSeconds: Float;
  public let m_puppets: array<ref<TandemPuppet>>;
  // Exact (TandemClock.RealSeconds): our V's velocity is a step over it.
  private let m_lastSampleTime: Double;
  private let m_lastPosition: Vector4;
  private let m_haveLast: Bool;
  public let m_probe: ref<TandemProbe>;
  // Our V on the back of a bike (TandemPillion.DriveOwn).
  public let m_pillionHolds: Bool;
  public let m_pillionRider: Bool;
  public let m_pillionUnarmed: Bool;
  public let m_pillionPosed: Bool;
  // When it began to get on (0: on nobody's), and that it has sat there.
  public let m_pillionOnAt: Float;
  public let m_pillionSat: Bool;
  // When its picture there is said (0: it does not sit yet, -1: said).
  public let m_pillionEyesAt: Float;
  // (test, "vehicle pillion look") a look of its own, radians to the right.
  public let m_pillionLookTest: Bool;
  public let m_pillionLook: Float;
  // (test, PillionTest.reds) the bike beside our V.
  public let m_pillionTestBike: EntityID;
  public let m_pillionSaved: ref<TandemPillionSaved>;
  // The bikes given a back seat (TandemPillion.Give), those that could
  // not take it, how often a seat could not be taken back, and the last body
  // there that is no player's.
  public let m_pillionBikes: array<EntityID>;
  // Cars whose back doors we opened to our V (TandemPillion.DriveDoors).
  public let m_openDoors: array<EntityID>;
  // The V's own intro before the join chosen for it (JoinCode.reds).
  private let m_intro: ref<TandemIntro>;
  public let m_doorTurn: Int32;
  public let m_pillionRefused: array<EntityID>;
  public let m_pillionTries: Int32;
  public let m_pillionStranger: EntityID;
  public let m_bodies: ref<TandemBodies>;
  public let m_joins: array<ref<TandemJoin>>;
  // The players away, their places kept (session.md, "Away"): named when
  // they leave for good, their bodies gone meanwhile.
  public let m_away: array<ref<TandemJoin>>;
  // Other games said back to normal, not yet told (Degraded.reds).
  public let m_degradedBack: array<ref<TandemDegradedBack>>;
  // What another game runs without, told once its player has a name.
  public let m_degradedTheirs: array<ref<TandemDegradedTheirs>>;
  private let m_lastCommandCheck: Float;
  private let m_attachedAt: Float;
  // (tools/game.sh cmd record NAME) a record every puppet spawns from.
  public let m_recordOverride: String;
  // Players whose puppet is a stand-in body (TandemStandIn{Wa,Ma}: no look
  // of theirs, none of that body seen), and the puppets to build again,
  // as one or as their V, once DrivePuppets is done with the list.
  private let m_standInPlayers: array<Uint32>;
  private let m_rebuild: array<Uint32>;
  // Whose body was built again because no seat request would do (TandemSeats.
  // Settle): once, until one sits or stands right.
  public let m_seatRebuilt: array<Uint32>;
  // Players shown as Johnny (Elsewhere.reds: playing him in place), their
  // puppet built from Character.TandemJohnny.
  private let m_johnnyPlayers: array<Uint32>;
  public let m_gates: ref<TandemGates>;
  public let m_vehicleProbe: ref<TandemVehicleProbe>;
  // (test) TouchProbe.reds.
  public let m_touchProbe: ref<TandemTouchProbe>;
  public let m_vehicleChurn: ref<TandemVehicleChurn>;
  // (test) a ride measured every frame (RideWatch.reds).
  public let m_rideWatch: ref<TandemRideWatch>;
  // (test) Whether other Vs' puppets hold their weapons (GripWatch.reds),
  // on a game with test = on.
  public let m_gripWatch: ref<TandemGripWatch>;
  // Bodies asked for that are not here yet (TandemEntities.Create).
  private let m_asked: array<ref<TandemAsked>>;
  // (test) each one's arrival said (command "bodies watch").
  private let m_askedWatched: Bool;
  // How the vehicles other games run are moved here (VehicleMoves.reds).
  private let m_moves: ref<TandemVehicleMoves>;
  // Bodies someone sat in that a session left over (Leftovers.reds).
  private let m_leftovers: ref<TandemLeftovers>;
  private let m_savesRead: Bool;
  public let m_leaving: array<ref<TandemLeaving>>;
  // Bodies to delete once they exist (Entities.reds).
  private let m_deleting: array<ref<TandemDeleting>>;
  private let m_deletingSaid: Bool;
  // Those hidden while they wait for their scene (Entities.reds).
  private let m_hiding: ref<TandemHiding>;
  // Our own V's vehicle (Aboard.reds): the last it was in and its seat, one
  // whose deletion was put off for it; since when it sits in none, and the
  // steps taken.
  public let m_aboardIn: EntityID;
  public let m_aboardSlot: MountingSlotId;
  // (one slot for each gated deletion the plugin serves a frame)
  private let m_aboardGoes: [EntityID; 4];
  // The vehicles asked to be deleted, until they are gone (Going): nobody is
  // seated in one any more, and its wait counts from the first ask.
  private let m_going: array<ref<TandemDeleting>>;
  public let m_aboardLostAt: Float;
  public let m_aboardLostSteps: Int32;
  public let m_rideCar: EntityID;
  public let m_rideSlot: CName;
  // (test) "ride npc": the NPC to seat in our vehicle once it exists.
  public let m_rideNpc: EntityID;
  public let m_rideNpcSeated: Bool;
  public let m_rideNpcSlot: CName;
  private let m_world: ref<TandemWorld>;
  private let m_pause: ref<TandemPause>;
  // Our pause menu is up, in a session or not (TandemPause.MenuOpened).
  private let m_pauseMenuUp: Bool;
  private let m_radio: ref<TandemRadio>;
  // Cars' custom paint (Paint.reds).
  public let m_paint: ref<TandemPaint>;
  // Summoned cars (Summons.reds): ours said, the others' shown from their arrival.
  public let m_summons: ref<TandemSummons>;
  public let m_time: ref<TandemTime>;
  // The NCART, rides and quest vehicles (Transit.reds).
  public let m_transit: ref<TandemTransit>;
  // World vehicles (Traffic.reds: kept for the game's whole run, it knows
  // every vehicle of our world) and police heat (Police.reds).
  public let m_traffic: ref<TandemTraffic>;
  // The traffic lights in step with our area owner's (Lights.reds).
  public let m_lights: ref<TandemLights>;
  public let m_police: ref<TandemPolice>;
  // A remote V in our security areas (Trespass.reds).
  private let m_trespass: ref<TandemTrespass>;
  // Vehicle combat (Wheels.reds: damage, hits, exits, guns, collisions, chases).
  public let m_wheels: ref<TandemWheelsSync>;
  // Our V and the others in other worlds (Elsewhere.reds), and why each
  // puppet is hidden (PuppetVisibility.reds: private scenes, other worlds).
  public let m_elsewhere: ref<TandemElsewhere>;
  private let m_visibility: ref<TandemVisibility>;
  public let m_travel: ref<TandemTravel>;
  // A move of our V with a screen over our world (Screens.reds).
  private let m_screens: ref<TandemScreens>;
  // Time skips, workspots, menus, photo mode (Activities.reds).
  public let m_activities: ref<TandemActivities>;
  // V's first-person-only poses on the others' puppets (Poses.reds).
  private let m_poses: ref<TandemFppPoses>;
  // Pings, the link, shared tags, waypoints (Comms.reds).
  public let m_comms: ref<TandemComms>;
  // Through a partner's optics (Optics.reds).
  public let m_optics: ref<TandemOptics>;
  public let m_proxyTests: array<ref<TandemProxyTest>>;
  public let m_npcs: ref<TandemNpcs>;
  // Stealth, detection and combat per player, camo, noises (Stealth.reds).
  private let m_stealth: ref<TandemStealth>;
  // Down, revive, respawn (Revive.reds).
  public let m_revive: ref<TandemRevive>;
  // Seen and heard: the puppets' sounds, flinches, the party HUD (Presence.reds).
  public let m_presence: ref<TandemPresenceSync>;
  // Hit outcomes: strikes, wounds, poise, difficulty, area hits (Outcomes.reds).
  private let m_outcomes: ref<TandemOutcomes>;
  // (test) hostile NPCs spawned by "npc hostile", and those made hostile.
  public let m_testNpcs: array<EntityID>;
  public let m_testHostile: array<EntityID>;
  // (test) each "npc hostile" NPC and puppet made hostile (pairs).
  public let m_testPairNpc: array<EntityID>;
  public let m_testPairBody: array<EntityID>;
  // (test) "npc hostile puppets late": a puppet that comes after the NPC
  // was set up is left to the reports, as in npcs-shoot-puppet 2026-12-21.
  public let m_hostileLate: Bool;
  // (test) "npc hostile unaware": hostile to our V alone, given no threat.
  public let m_hostileUnaware: Bool;
  // (test) "npc hostile … standing": they hold their position.
  public let m_hostileStands: Bool;
  // "test reset" (TestReset.reds): one known state before each scenario.
  private let m_testReset: ref<TandemTestReset>;
  private let m_testScreens: ref<TandemTestScreens>;
  // (test) What a partner's puppet wears, watched (OutfitTest.reds).
  public let m_clothesWatch: ref<TandemClothesWatch>;
  public let m_dressWatch: ref<TandemDressWatch>;
  // Our teleports held while the ground streams in (Landing.reds).
  private let m_landing: ref<TandemLanding>;
  // The test pilot (Pilot.reds): our V played by tools/pilot.
  public let m_pilot: ref<TandemPilot>;
  private let m_lastHostileReport: Float;
  // (test) the attitude group puppets are put in instead of their own
  // ("puppet group NAME"; "puppet group" alone: their own again).
  public let m_puppetGroup: CName;
  public let m_attitudes: ref<TandemAttitudes>;
  // (test) "npc hostile": its attitude to our V (hostile unless "npc hostile puppets").
  public let m_hostileToV: Bool;
  public let m_hostileReports: Int32;
  // (test) "npc threats npc": our NPCs weigh puppets as vanilla weighs an
  // NPC, not as players (Threats.reds; read from the AI's job threads).
  private let m_threatsAsNpcs: Bool;
  // Car copies their drivers left (kept: see ProcessLeaving), and whose car
  // each is (0: no one's, its owner left the session).
  public let m_parked: array<EntityID>;
  public let m_parkedOwner: array<Uint32>;
  // Garages (docs/architecture/garage.md): the last car of our own our V
  // drove (a partner may drive it while we are away from it), the partner's
  // car our V is at the wheel of now, the one we were refused (said once),
  // and the partners our own game refused to follow at our wheel.
  public let m_ownCar: EntityID;
  public let m_wheel: EntityID;
  private let m_wheelRefused: EntityID;
  private let m_refusedDrivers: array<Uint32>;
  // Whose car each parked copy was (Wheels.reds: a parked car is still its
  // last driver's, its damage included).
  public let m_parkedOwners: array<Uint32>;
  private let m_playing: Bool;
  // Our world standing still in the session while we tick (WatchStill):
  // how long, in real seconds; the clocks at the last tick, exact (a float
  // world clock past 262 144 s moves by 1/32 s: at 40 ticks a second one
  // in five read a world standing still); said in the log; the registry's
  // id while told ("": not).
  private let m_stillFor: Float;
  private let m_stillReal: Double;
  private let m_stillWorld: Double;
  private let m_stillRead: Bool;
  private let m_stillSaid: Bool;
  private let m_stillId: String;
  // Our look as last sent.
  private let m_sentItems: array<TweakDBID>;
  private let m_sentArms: String;
  private let m_sentStyle: String;
  // Our game's nudity setting as the partners were dressed by it (0: not read
  // yet, 1 shown, 2 hidden).
  private let m_nudity: Int32;
  // When whose colours the styled arms are in is looked at next (ArmColours.reds).
  public let armColoursAt: Float;
  private let m_sentAppearance: Bool;
  private let m_lastAppearanceCheck: Float;
  // What our V holds, as last sent.
  private let m_sentRight: TweakDBID;
  private let m_sentLeft: TweakDBID;
  private let m_sentHeld: Bool;
  // Our player id in the session, and our seat as last sent.
  public let m_you: Uint32;
  public let m_sentVehicle: TweakDBID;
  public let m_sentSlot: CName;
  public let m_sentOwner: Uint32;
  public let m_sentSeat: Bool;
  // A game is loaded (our V in a world that is not the main menu's): the
  // co-op menu can start a session in it.
  private let m_attached: Bool;
  // The current tick chain (TandemTick.gen): whoever bumps it starts the
  // new chain (BeginSession, EndSession, the attach).
  private let m_tickGen: Int32;
  // The chain of the tick running now (OnTick): its next tick is scheduled
  // only while it is still the current one (Next).
  private let m_tickRunning: Int32;
  // Ticks so far (TandemPause.Frame: a world paused takes commands there).
  private let m_ticks: Int32;
  // (test) A command run from the frame while this tick stands still
  // (Pause.reds TakeCommandWhilePaused): `test query world` says "paused".
  private let m_commandStill: Bool;
  // (test) "test query health low": the lowest our V's health went since
  // the last "test query health", read every tick once one was asked.
  private let m_healthWatch: Bool;
  private let m_healthLow: Float;
  // The recorder, solo (RecordTick): its own world and NPC senders, set up
  // on the first tick of a game; when the pose source was last set; our
  // V's life as last recorded.
  public let m_recordReady: Bool;
  private let m_recordWorld: ref<TandemWorld>;
  private let m_recordNpcs: ref<TandemNpcs>;
  // recorder_full (RecordSolo.reds): our V's time effects and our fast
  // travels, followed by senders of the recorder's own.
  public let m_recordTime: ref<TandemTime>;
  public let m_recordTravel: ref<TandemTravel>;
  private let m_recordPoseAt: Float;
  private let m_recordLife: Int32;
  // When we got into the current session (join notices come after it).
  private let m_sessionAt: Float;
  // A lost line waited for (SayWaiting): said, and the seconds left then.
  private let m_waited: Bool;
  private let m_waitSaidAt: Float;
  // Our V was down or out when we left a session: it is dying the game's
  // way (death screen, reload); nothing stands it up meanwhile (Revive.reds).
  private let m_leftDown: Bool;
  // Consistency (CheckPuppets): when the puppets were last checked against
  // the session's players, and the players without one, since when.
  private let m_lastPuppetCheck: Float;
  private let m_missingPlayers: array<Uint32>;
  private let m_missingSince: array<Float>;
  // A guest's saves: locked in a session, and the way back to its own
  // (Saves.reds).
  public let m_saves: ref<TandemSaves>;
  // Trade with the player beside us (Trade.reds).
  public let m_trade: ref<TandemTradeTable>;
  // The other players in the game's phone (PhoneContacts.reds).
  public let m_phoneContacts: ref<TandemPhoneContacts>;
  // Shops: our own vendor behind a partner's (Vendors.reds).
  public let m_vendors: ref<TandemVendors>;
  // The prompts on a player's body and on a partner's vendor, as the game's
  // own interactions (Prompts.reds).
  public let m_prompts: ref<TandemPrompts>;
  // Host: the join code last said on screen, and the relay's last problem
  // said (ShowCode).
  private let m_codeShown: String;
  private let m_relayShown: String;
  // Hosting was just chosen in the co-op menu: its code is copied as it
  // comes (ShowCode).
  public let m_copyCode: Bool;
  // ...asked for: waited for until then before the notice (0: not).
  private let m_copyUntil: Float;
  // A co-op campaign (docs/architecture/coop-menu.md, "Campaigns"): a world
  // the co-op menu hosted, saved with it. It opens to friends as it loads,
  // by the host's rule (tandem.ini campaign), Continue or Load game alike.
  private persistent let m_campaign: Bool;
  // Read and set by TandemCampaigns (Campaigns.reds): the field stays private,
  // as saves know it.
  public func Campaign() -> Bool {
    return this.m_campaign;
  }
  public func SetCampaign(on: Bool) -> Void {
    this.m_campaign = on;
  }
  // Its notice, said once the world plays (not behind the loading screen).
  public let m_campaignNotice: String;
  // A join the co-op menu chose, before its first welcome (WatchJoin): the
  // last problem said; a host that could not open, said.
  private let m_joinSaid: String;
  private let m_hostFailSaid: Bool;

  public func OnAttach() -> Void {
    if TandemNative.IsConfigured() {
      TandemNative.Log("system attached");
    }
    this.Moves();
    this.m_traffic = new TandemTraffic();
    this.m_traffic.Start(this.GetGameInstance());
    this.m_lights = new TandemLights();
    this.m_lights.Start(this.GetGameInstance());
    this.m_police = new TandemPolice();
    this.m_police.Start(this.GetGameInstance());
    this.m_trespass = new TandemTrespass();
    this.m_wheels = new TandemWheelsSync();
    this.m_wheels.Start(this.GetGameInstance());
    // Made here, not at its first use: hooks that may run on job threads
    // ask for it (tools/scripts-threads.py).
    this.m_outcomes = new TandemOutcomes();
    this.m_outcomes.Start(this.GetGameInstance());
    if Equals(TandemNative.Setting("test"), "on") {
      this.m_gripWatch = new TandemGripWatch();
    }
  }

  // The world goes: on a save loaded too, where OnPlayerDetach does not run
  // (the engine drops its request; research §13.349). The bodies queued to
  // be removed or hidden were that world's: left queued, the next world's
  // frames disposed of them (or of a body of its own under the same id).
  public func OnDetach() -> Void {
    TandemWheels.ForgetDisposals();
    TandemArmColours.End(this.GetGameInstance());
    this.Leftovers().Forget();
    if IsDefined(this.m_optics) {
      this.m_optics.WorldGoes();
    }
    // A join's save asked in this world: its word is that world's.
    if IsDefined(this.m_joinSave) {
      this.m_joinSave.Stop();
      this.m_joinSave = null;
    }
  }

  // Bodies someone sat in that a session left over: each goes once settled
  // and out of sight (Leftovers.reds; made at its first ask).
  public func Leftovers() -> ref<TandemLeftovers> {
    if !IsDefined(this.m_leftovers) {
      this.m_leftovers = new TandemLeftovers();
    }
    return this.m_leftovers;
  }

  // No session: the parked car copies (a partner's car, a summoned car's old
  // copy, one a leaving puppet's car became) are no one's any more, ours to
  // remove once settled (Leftovers.reds), off the parked list.
  private func LeaveParked() -> Void {
    if ArraySize(this.m_parked) == 0 {
      return;
    }
    let now = this.Now();
    for id in this.m_parked {
      this.Leftovers().Add(id, now);
    }
    ArrayClear(this.m_parked);
    ArrayClear(this.m_parkedOwner);
    ArrayClear(this.m_parkedOwners);
  }

  // A left-over copy removed (Leftovers.reds): off the parked list if it is
  // on it (a session started since).
  public func ForgetParked(id: EntityID) -> Void {
    let i = ArrayFindFirst(this.m_parked, id);
    if i < 0 {
      return;
    }
    ArrayErase(this.m_parked, i);
    if i < ArraySize(this.m_parkedOwner) {
      ArrayErase(this.m_parkedOwner, i);
    }
    if i < ArraySize(this.m_parkedOwners) {
      ArrayErase(this.m_parkedOwners, i);
    }
  }

  // How the vehicles other games run are moved here (VehicleMoves.reds):
  // made at attach (the scripts' tests make it at their first ask).
  public func Moves() -> ref<TandemVehicleMoves> {
    if !IsDefined(this.m_moves) {
      this.m_moves = new TandemVehicleMoves();
      ArrayResize(this.m_moves.m_touchBodies, 8);
      ArrayResize(this.m_moves.m_touches, 8);
      this.m_moves.system = this;
    }
    return this.m_moves;
  }

  public func Wheels() -> ref<TandemWheelsSync> {
    return this.m_wheels;
  }

  public func Traffic() -> ref<TandemTraffic> {
    return this.m_traffic;
  }

  public func Police() -> ref<TandemPolice> {
    return this.m_police;
  }

  // The session's world vehicles and police units go with it.
  private func EndStreet() -> Void {
    if IsDefined(this.m_traffic) {
      this.m_traffic.End();
    }
    if IsDefined(this.m_police) {
      this.m_police.End();
    }
    if IsDefined(this.m_wheels) {
      this.m_wheels.End();
    }
    if IsDefined(this.m_lights) {
      this.m_lights.End();
    }
  }

  public static func Of(game: GameInstance) -> ref<TandemSystem> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemSystem") as TandemSystem;
  }

  // A V attached to a world. The main menu's background scene attaches one
  // too, so the game's own pre-game flag decides. (Codeware's session events
  // were tried: they do not reach a system after a save loads.)
  private final func OnPlayerAttach(request: ref<PlayerAttachRequest>) -> Void {
    if GameInstance.GetSystemRequestsHandler().IsPreGame() {
      // (Said with no role too: the test tools wait for it to click Continue,
      // and a game with role = off never got past its menu: solo, recorder.)
      TandemNative.Log("main menu world: not a game");
      return;
    }
    let player = GetPlayer(this.GetGameInstance());
    if !IsDefined(player) {
      return;
    }
    this.m_attached = true;
    this.m_leftDown = false;
    // Before anything starts: without Phantom Liberty the plugin drops the
    // session tandem.ini chose (and keeps the recorder off), and the player is told why nothing starts.
    let wanted = TandemNative.IsConfigured();
    TandemCoop.ReportExpansion();
    if wanted && !TandemNative.IsConfigured() {
      TandemCoop.Notice(this.GetGameInstance(), "Session-NeedsExpansion");
    }
    // The same for a core feature this game version turned off (Degraded.reds).
    TandemDegradedSay.SayRefused(this.GetGameInstance());
    this.m_saves = new TandemSaves();
    this.m_saves.Start(this.GetGameInstance(), this);
    // A co-op campaign opens as it loads (the session chosen before the
    // start below).
    TandemCampaigns.OpenCampaign(this);
    // The recorder (its own key, solo or not) learns a game is loaded: it
    // starts if it is on (now, or when the co-op menu switches it on).
    this.m_recordReady = false;
    this.m_playing = false;
    this.m_attachedAt = this.WorldNow();
    TandemNative.RecorderStart(Equals(player.GetResolvedGenderName(), n"Male") ? 2 : 1);
    if TandemIntro.Holds(this.GetGameInstance()) {
      // A join chosen for a V whose intro is not over: solo until it is.
      this.m_intro = new TandemIntro();
      this.m_intro.Start(this);
      this.m_tickGen += 1;
      this.Schedule(0.25);
    } else if TandemNative.IsConfigured() {
      this.BeginSession();
    } else {
      // No session: commands only (the co-op menu needs nothing), and the
      // recorder's senders when it is on (RecordTick).
      this.m_tickGen += 1;
      this.Schedule(0.25);
    }
  }

  // The chosen session, in this game, now (at the load, or from the co-op
  // menu in game).
  public func BeginSession() -> Void {
    if this.m_inGame || !this.m_attached {
      return;
    }
    // No session chosen: the plugin refused it (co-op is off, a startup
    // check failed: Coop.reds says why). The game stays as it is.
    if !TandemNative.IsConfigured() {
      return;
    }
    let player = GetPlayer(this.GetGameInstance());
    if !IsDefined(player) {
      return;
    }
    let body = Equals(player.GetResolvedGenderName(), n"Male") ? 2 : 1;
    TandemNative.Log(s"in game, body \(body)");
    TandemNative.Start(body);
    // Where our V is, at once: the tick that says it stands still behind the
    // loading screen, and a host placed nowhere when a guest joins links it
    // with everyone on a guess (regions.md, "A late joiner": a guest's own
    // cars held back and removed until the host's first state), as is a
    // guest placed nowhere for 2 s (sent once welcomed: net_thread.cpp).
    TandemNative.SendLocalState(player.GetWorldPosition(), player.GetWorldOrientation(), Vector4(0.0, 0.0, 0.0, 0.0), 0, 0);
    this.m_inGame = true;
    this.m_joinSaid = "";
    this.m_hostFailSaid = false;
    // (What this game runs without is said by TandemDegradedSay.Tick, each
    // by name, from the session's start: Degraded.reds.)
    this.m_haveLast = false;
    this.m_playing = false;
    this.StillReset();
    this.m_sentAppearance = false;
    this.m_sentHeld = false;
    this.m_sentSeat = false;
    this.m_attachedAt = this.WorldNow();
    // Who may drive our cars (tandem.ini lend): said once, kept by the
    // endpoint for whoever joins.
    TandemProgress.SendCarLend(TandemProgress.OwnLend());
    this.m_wheel = EntityID.FromHash(0ul);
    this.m_wheelRefused = EntityID.FromHash(0ul);
    ArrayClear(this.m_refusedDrivers);
    this.m_bodies = new TandemBodies();
    this.m_bodies.Start(this.GetGameInstance());
    TandemPillion.SessionStarts(this);
    this.m_world = new TandemWorld();
    this.m_world.Start(this.GetGameInstance());
    this.m_pause = new TandemPause();
    this.m_pause.Start(this.GetGameInstance());
    if this.m_pauseMenuUp {
      this.m_pause.MenuUpAtStart();
    }
    this.m_radio = new TandemRadio();
    this.m_radio.Start(this.GetGameInstance());
    this.m_paint = new TandemPaint();
    this.m_paint.Start(this.GetGameInstance());
    this.m_summons = new TandemSummons();
    this.m_summons.Start(this.GetGameInstance());
    this.m_time = new TandemTime();
    this.m_time.Start(this.GetGameInstance());
    this.m_transit = new TandemTransit();
    this.m_transit.Start(this.GetGameInstance());
    this.m_visibility = new TandemVisibility();
    this.m_visibility.Start(this.GetGameInstance());
    this.m_elsewhere = new TandemElsewhere();
    this.m_elsewhere.Start(this.GetGameInstance());
    this.m_screens = new TandemScreens();
    this.m_screens.Start(this.GetGameInstance());
    this.m_travel = new TandemTravel();
    this.m_travel.Start(this.GetGameInstance());
    this.m_activities = new TandemActivities();
    this.m_activities.Start(this.GetGameInstance(), this);
    this.m_poses = new TandemFppPoses();
    this.m_poses.Start(this.GetGameInstance(), this);
    this.m_comms = new TandemComms();
    this.m_comms.Start(this.GetGameInstance(), this);
    this.m_optics = new TandemOptics();
    this.m_optics.Start(this.GetGameInstance(), this);
    this.m_npcs = new TandemNpcs();
    this.m_npcs.Start(this.GetGameInstance());
    this.m_attitudes = new TandemAttitudes();
    this.m_attitudes.Start(this.GetGameInstance());
    this.m_stealth = new TandemStealth();
    this.m_stealth.Start(this.GetGameInstance());
    this.m_prompts = new TandemPrompts();
    this.m_prompts.Start(this.GetGameInstance(), this);
    this.m_revive = new TandemRevive();
    this.m_revive.Start(this.GetGameInstance(), this);
    this.m_presence = new TandemPresenceSync();
    this.m_presence.Start(this.GetGameInstance());
    this.m_trade = new TandemTradeTable();
    this.m_trade.Start(this.GetGameInstance(), this);
    this.m_phoneContacts = new TandemPhoneContacts();
    this.m_phoneContacts.Start(this.GetGameInstance(), this);
    this.m_vendors = new TandemVendors();
    this.m_vendors.Start(this.GetGameInstance(), this);
    if TandemNative.IsProbe() {
      this.m_probe = new TandemProbe();
      this.m_probe.Start(this.GetGameInstance());
    }
    this.m_tickGen += 1;
    this.Schedule(0.0);
    // The story side (Story.reds), which only starts with a session.
    let story = TandemStorySystem.Get(this.GetGameInstance());
    if IsDefined(story) {
      story.Begin();
    }
    let loot = TandemLoot.Get(this.GetGameInstance());
    if IsDefined(loot) {
      loot.Begin();
    }
    // Devices and world objects (Devices.reds).
    let devices = TandemDevices.Get(this.GetGameInstance());
    if IsDefined(devices) {
      devices.Begin();
    }
    // Its time beside "in game" (the observer's first tick: observer.md).
    TandemNative.Log("session: our systems begun");
  }

  // A body the story lent our V went (the training simulation's, Johnny's:
  // a replacer) while V's own stays: the world stays, and the session with
  // it. Its detach asks the systems the same as V's own, and a host leaving
  // the tutorial ended everyone's session (2026-12-31). Vanilla tells them
  // apart the same way (PlayerDevelopmentSystem.OnPlayerDetach).
  public static func LentBodyWent(game: GameInstance, request: ref<PlayerDetachRequest>) -> Bool {
    let main = GameInstance.GetPlayerSystem(game).GetLocalPlayerMainGameObject();
    return IsDefined(main) && EntityID.IsDefined(request.ownerID) && NotEquals(request.ownerID, main.GetEntityID());
  }

  private final func OnPlayerDetach(request: ref<PlayerDetachRequest>) -> Void {
    if TandemSystem.LentBodyWent(this.GetGameInstance(), request) {
      TandemNative.Log("a body the story lent our V went, V's own stays: the session goes on");
      return;
    }
    this.m_attached = false;
    // The world goes, and Codeware's bodies with it.
    ArrayClear(this.m_deleting);
    this.Hiding().Forget();
    ArrayClear(this.m_going);
    TandemAboard.Forget(this);
    TandemWheels.ForgetDisposals();
    this.m_tickGen += 1;
    if IsDefined(this.m_saves) {
      this.m_saves.Stop();
    }
    this.EndRecording();
    TandemNative.RecorderLeft();
    if !this.m_inGame {
      return;
    }
    TandemNative.Log("left the game");
    this.EndSession(false);
    // The bodies it just handed over go with their world as well, and the
    // vehicles it put off for whoever sat in them.
    ArrayClear(this.m_deleting);
    ArrayClear(this.m_going);
    TandemAboard.Forget(this);
    TandemWheels.ForgetDisposals();
  }

  // Out of the session, its puppets, proxies and borrowed state with it.
  // worldStays: we stay in this game (the co-op menu's Leave), so bodies go
  // the careful way and the game's own NPCs come back; else the world is
  // going away with them.
  private func EndSession(worldStays: Bool) -> Void {
    if !this.m_inGame {
      return;
    }
    // The thread probe's findings of this session, in the log.
    TandemNative.ThreadsReport();
    TandemNative.PoseSource(null);
    TandemPillion.Forget(this);
    // Guest: every device the session changed, back as our own save had it
    // (before the plugin stops: nothing of this goes to anyone).
    let devices = TandemDevices.Get(this.GetGameInstance());
    if IsDefined(devices) {
      devices.End(worldStays);
    }
    this.m_inGame = false;
    this.m_you = 0u;
    this.StillReset();
    if IsDefined(this.m_travel) {
      this.m_travel.WorldStill("");
    }
    this.RemoveAllPuppets();
    TandemArmColours.End(this.GetGameInstance());
    TandemPillion.TakeBack(this, worldStays);
    this.ForgetCarOwners();
    this.EndStreet();
    // (The parked copies follow from the tick: LeaveParked, a leaving
    // puppet's car is parked a few frames on.)
    if !worldStays {
      // Nothing left to delete step by step.
      ArrayClear(this.m_leaving);
    }
    if IsDefined(this.m_npcs) {
      if worldStays {
        this.m_npcs.End();
      } else {
        this.m_npcs.Stop();
      }
    }
    this.m_npcs = null;
    // Our own weather and clock back (not for a world that is going away).
    if IsDefined(this.m_world) && worldStays {
      this.m_world.End(true);
    }
    this.m_world = null;
    TandemAttitudes.End(this.m_attitudes, worldStays);
    this.m_attitudes = null;
    if IsDefined(this.m_stealth) {
      this.m_stealth.End();
    }
    this.m_stealth = null;
    if IsDefined(this.m_revive) {
      // Down or out and leaving (the menu's Leave, another session): our V
      // dies the game's normal way, in the world that stays.
      if worldStays && this.m_revive.DieIfDown("we left the session") {
        this.m_leftDown = true;
      }
      this.m_revive.Stop();
    }
    this.m_revive = null;
    if IsDefined(this.m_presence) {
      this.m_presence.Stop();
    }
    this.m_presence = null;
    if IsDefined(this.m_trade) {
      this.m_trade.End(worldStays);
    }
    this.m_trade = null;
    if IsDefined(this.m_phoneContacts) {
      this.m_phoneContacts.Stop();
    }
    this.m_phoneContacts = null;
    if IsDefined(this.m_vendors) {
      this.m_vendors.End();
    }
    this.m_vendors = null;
    if IsDefined(this.m_prompts) {
      this.m_prompts.Stop();
    }
    this.m_prompts = null;
    ArrayClear(this.m_joins);
    if IsDefined(this.m_pause) {
      this.m_pause.Stop();
      this.m_pause = null;
    }
    if IsDefined(this.m_radio) {
      this.m_radio.Stop();
      this.m_radio = null;
    }
    this.m_paint = null;
    this.m_summons = null;
    if IsDefined(this.m_time) {
      this.m_time.Stop();
      this.m_time = null;
    }
    if IsDefined(this.m_transit) {
      this.m_transit.End();
    }
    this.m_transit = null;
    if IsDefined(this.m_elsewhere) {
      this.m_elsewhere.Stop();
      this.m_elsewhere = null;
    }
    // (Whoever is still out of our V's way would stay so in the world that
    // stays: npc-absent-armed, 2026-12-24, left through the co-op menu.)
    TandemVisibility.Leave(this.m_visibility, worldStays);
    this.m_visibility = null;
    if IsDefined(this.m_travel) {
      this.m_travel.Stop();
      this.m_travel = null;
    }
    this.m_screens = null;
    if IsDefined(this.m_activities) {
      this.m_activities.Stop();
      this.m_activities = null;
    }
    if IsDefined(this.m_poses) {
      this.m_poses.Stop();
      this.m_poses = null;
    }
    if IsDefined(this.m_optics) {
      this.m_optics.Stop();
      this.m_optics = null;
    }
    TandemSeatHacks.End(this.GetGameInstance(), worldStays);
    if IsDefined(this.m_comms) {
      this.m_comms.Stop();
      this.m_comms = null;
    }
    if IsDefined(this.m_bodies) {
      this.m_bodies.Stop();
      this.m_bodies = null;
    }
    if IsDefined(this.m_probe) {
      this.m_probe.Stop();
      this.m_probe = null;
    }
    TandemNative.Stop();
    this.m_tickGen += 1;
    if worldStays && this.m_attached {
      // Bodies on their way out, and commands.
      this.Schedule(0.25);
    }
  }

  public func LeftDown() -> Bool {
    return this.m_leftDown;
  }

  // Our V is up (Revive.reds ClearDown): no death after leaving is pending,
  // whatever an earlier session left.
  public func ClearLeftDown() -> Void {
    if this.m_leftDown {
      this.m_leftDown = false;
      TandemNative.Log("revive: our V is up: no death after leaving pending");
    }
  }

  // No save while our V is down or out (or dying after it left down): a
  // game killed there reloads from before the fight, like any death
  // (ScriptableSystem.IsSavingLocked, final.reds:48411; the save locks ask
  // every scriptable system).
  // A guest never saves in a session, whatever tandem.ini's `story` says:
  // its world is the host's and it plays at the host's difficulty
  // (Outcomes.reds), and a game killed there must load its own save as it
  // was. Nor while the host's difficulty is still on after a session.
  // The test pilot played in this game (Pilot.reds): nothing of a test
  // reaches the player's saves, until the game ends. Out of a session, until
  // our own world is back (Saves.reds). The rule: progress::SavingLocked.
  // Nor, a host too, while a restriction of ours is on our V (HoldsOurV).
  public func IsSavingLocked() -> Bool {
    let cleaning = false;
    if IsDefined(this.m_saves) {
      cleaning = this.m_saves.Locked();
    }
    return TandemNative.Waiting() || TandemSaveRules.SavingLocked(TandemPilotNative.SavesLocked(), this.m_leftDown, this.ReviveDown() || this.HoldsOurV(), this.m_inGame, this.m_you, TandemNative.IsHost(), cleaning, this.FollowsHost());
  }

  // Our V is down or out now, or kneels at a revive (Revive.reds: its
  // crouch is the hold's, never a save's).
  private func ReviveDown() -> Bool {
    let down = false;
    if IsDefined(this.m_revive) {
      down = this.m_revive.IsDown() || this.m_revive.Kneeling();
    }
    return down;
  }

  // A restriction of ours without an end of its own is on our V: held at a
  // partner's optics (Optics.reds: NoMovement, NoCameraControl), kept from the
  // car a downed partner sits in (Revive.reds). A save keeps a V's status
  // effects, and nothing takes ours off at a load: V could not move, or not get
  // in a car, ever again. (Vanilla's camera takeover locks saving as well.)
  private func HoldsOurV() -> Bool {
    return (IsDefined(this.m_optics) && this.m_optics.Holds()) || (IsDefined(this.m_revive) && this.m_revive.KeepsOffCar());
  }

  // The host's difficulty is still on (Outcomes.reds).
  private func FollowsHost() -> Bool {
    let follows = false;
    if IsDefined(this.m_outcomes) {
      follows = this.m_outcomes.FollowsHost();
    }
    return follows;
  }

  // What a session left in our game (the bits are core/progress.hpp's
  // kLeft*): while any is set, no save. Parked car copies are not counted:
  // they are never deleted (deleting one froze the game) and never saved
  // (persistState off).
  // Level and enemy scaling modifiers on NPCs of ours count (never saved,
  // but a save waits for them to be off all the same): progress::LeftOver.
  public func LeftOver() -> Int32 {
    let story = 0;
    let system = TandemStorySystem.Get(this.GetGameInstance());
    if IsDefined(system) {
      story = system.LeftOver();
    }
    let npcs = 0;
    let levels = 0;
    let scaling = 0;
    let quiet = false;
    if IsDefined(this.m_npcs) {
      npcs = this.m_npcs.Count();
      levels = this.m_npcs.Levels().On();
      scaling = this.m_npcs.Scaling().On();
      quiet = this.m_npcs.Quiet();
    }
    let borrowed = false;
    if IsDefined(this.m_world) {
      borrowed = this.m_world.Borrowed();
    }
    let before = 0;
    for leaving in this.m_leaving {
      if leaving.ended {
        before += 1;
      }
    }
    return TandemSaveRules.LeftOverBits(story, this.FollowsHost(), ArraySize(this.m_puppets), ArraySize(this.m_leaving), npcs, levels, scaling, borrowed, quiet, this.m_leftDown, this.ReviveDown(), this.Hosting(), before);
  }

  // A session of ours runs, begun since the one whose leave Saves.reds follows.
  public func Hosting() -> Bool {
    return this.m_inGame && TandemNative.IsHost();
  }

  // A session is being joined and has not let us in (or never will).
  public func Joining() -> Bool {
    return this.m_inGame && !TandemNative.IsHost() && this.You() == 0u;
  }

  // ---- the co-op menu, in game (Coop.reds) ----

  public func InWorld() -> Bool {
    return this.m_attached;
  }

  public func InSession() -> Bool {
    return this.m_inGame;
  }

  // The session chosen while our world is still the host's (a guest of an
  // applied world who hosts or joins another at once, from its session or as
  // it leaves): chosen as our own save is asked to load, begun in that world,
  // as one chosen in the main menu. Begun in this one, a save of the host's
  // world, or the V's gains of the next session in no record.
  // 0 none, 1 host, 2 join an address, 3 a code, 4 a host's ID.
  private let m_afterHome: Int32;
  private let m_afterTarget: String;
  private let m_afterPort: Int32;

  private func AfterHome(kind: Int32, target: String, port: Int32) -> Bool {
    if !TandemWorldOverlay.TripHome() {
      return false;
    }
    let parsed = TandemNative.ParseAddress(target);
    if kind == 2 && StrLen(parsed.address) == 0 {
      return false;
    }
    TandemNative.Log("save: home first: the session chosen begins in our own world, once our save has loaded");
    let step = TandemProgress.LeaveStep();
    this.CoopLeaveSaying("Session-HomeFirst");
    this.m_afterHome = kind;
    this.m_afterTarget = target;
    this.m_afterPort = port;
    if step != 1 {
      // The load is on its way already, or no leave step was to ask for it.
      if step != 5 {
        GameInstance.GetSystemRequestsHandler().LoadLastCheckpoint(true);
      }
      this.HomeLoads();
    }
    return true;
  }

  // Our own save is asked to load (Saves.reds): the session chosen meanwhile,
  // begun by the world it loads (OnPlayerAttach).
  public func HomeLoads() -> Void {
    let kind = this.m_afterHome;
    this.m_afterHome = 0;
    let chosen = true;
    if kind == 1 {
      TandemNative.StartHost(this.m_afterPort);
    } else if kind == 2 {
      let target = TandemNative.ParseAddress(this.m_afterTarget);
      TandemNative.Join(target.address, target.port);
    } else if kind == 3 {
      chosen = TandemNative.JoinByCode(this.m_afterTarget);
    } else if kind == 4 {
      chosen = TandemNative.JoinByHost(this.m_afterTarget);
    }
    if !chosen {
      TandemCoop.Notice(this.GetGameInstance(), "Session-NeedsRelay");
    } else if kind > 1 {
      TandemNative.ChooseArrival();
    }
  }

  // Host this game now (port 0: tandem.ini's), out of any session it was in.
  public func CoopHost(port: Int32) -> Bool {
    this.PendingJoin().Drop();
    this.JoinSave().Drop();
    if this.AfterHome(1, "", port) {
      return true;
    }
    this.EndSession(true);
    TandemNative.StartHost(port);
    this.m_copyCode = true;
    this.BeginSession();
    return this.m_inGame;
  }

  // Join "address[:port]", or a join code (through tandem.ini's relay), now.
  // False: neither (nothing changed), or a code with no relay set (then out
  // of the session it was in).
  // Once in, our V goes beside the host, no prompt (Travel.reds Arrive).
  public func CoopJoin(address: String) -> Bool {
    this.PendingJoin().Drop();
    if this.AfterHome(TandemCoop.IsCode(address) ? 3 : 2, address, 0) {
      return true;
    }
    if this.SaveBeforeJoin(1, address) {
      return true;
    }
    if TandemCoop.IsCode(address) {
      this.EndSession(true);
      if !TandemNative.JoinByCode(address) {
        return false;
      }
      TandemNative.ChooseArrival();
      this.BeginSession();
      return this.m_inGame;
    }
    let target = TandemNative.ParseAddress(address);
    if StrLen(target.address) == 0 {
      return false;
    }
    this.EndSession(true);
    TandemNative.Join(target.address, target.port);
    TandemNative.ChooseArrival();
    this.BeginSession();
    return this.m_inGame;
  }

  // A recent host joined by its host ID through the relay, now, no code
  // (Coop.reds: its Join list says it is joinable). False: no relay.
  public func CoopJoinHost(id: String) -> Bool {
    this.PendingJoin().Drop();
    if this.AfterHome(4, id, 0) {
      return true;
    }
    if this.SaveBeforeJoin(2, id) {
      return true;
    }
    this.EndSession(true);
    if !TandemNative.JoinByHost(id) {
      return false;
    }
    TandemNative.ChooseArrival();
    this.BeginSession();
    return this.m_inGame;
  }

  // A join by code the pause menu asked, waiting for the relay's word: gone
  // on with here once that menu is closed (JoinCode.reds).
  private let m_pendingJoin: ref<TandemPendingJoin>;
  public func PendingJoin() -> ref<TandemPendingJoin> {
    if !IsDefined(this.m_pendingJoin) {
      this.m_pendingJoin = new TandemPendingJoin();
    }
    return this.m_pendingJoin;
  }

  private func TickPendingJoin() -> Void {
    let step = this.PendingJoin().Step(this.RealFrameSeconds());
    if step == 0 {
      return;
    }
    let code = this.PendingJoin().Take();
    if step == 1 {
      TandemNative.Log(s"coop: the pause menu closed: joining \(TandemCoop.InLog(code))");
      this.CoopJoin(code);
      return;
    }
    TandemNative.Log(s"coop: the pause menu closed: no game has the join code \(TandemCoop.InLog(code))");
    TandemCoop.Notice(this.GetGameInstance(), "Session-NoGameHasCode", StrUpper(code));
  }

  // A join from in game with the host's world on: our own world is saved
  // first (progression.md, "The trip home"), the join follows the game's
  // word (JoinAfterSave). True: held for that save.
  private let m_joinSaved: Bool;
  private let m_joinSave: ref<TandemJoinSave>;
  private func JoinSave() -> ref<TandemJoinSave> {
    if !IsDefined(this.m_joinSave) {
      this.m_joinSave = new TandemJoinSave();
      this.m_joinSave.Start(this.GetGameInstance());
    }
    return this.m_joinSave;
  }

  private func SaveBeforeJoin(kind: Int32, target: String) -> Bool {
    if this.m_joinSaved {
      this.m_joinSaved = false;
      return false;
    }
    return this.JoinSave().SaveThenJoin(this, kind, target, this.Now());
  }

  // The intro is over and our V saved (TandemIntro): the join chosen in the
  // main menu, as one from in game: our own world saved, then the host's.
  public func JoinAfterIntro(saved: Bool) -> Void {
    this.m_intro = null;
    this.BeginSession();
    let story = TandemStorySystem.Get(this.GetGameInstance());
    let world = IsDefined(story) ? story.HostWorld() : null;
    if IsDefined(world) {
      world.Record().JoinSaved(saved);
    }
  }

  // Our V is in this world, no session on.
  public func AloneInWorld() -> Bool {
    return this.m_attached && !this.m_inGame;
  }

  // The save before a join is written (or not): the join now. Without it
  // the host's world does not apply this session (VRecord.reds). The
  // session's record is told once the join began it (the story side's
  // record is made anew as a session begins: told before, a story off
  // since a leave lost the word).
  public func JoinAfterSave(kind: Int32, target: String, saved: Bool) -> Void {
    TandemNative.Log(s"host world: our own world \(saved ? "is saved" : "could not be saved"): joining now");
    this.m_joinSaved = true;
    if kind == 2 {
      this.CoopJoinHost(target);
    } else {
      this.CoopJoin(target);
    }
    this.m_joinSaved = false;
    let story = TandemStorySystem.Get(this.GetGameInstance());
    let world = IsDefined(story) ? story.HostWorld() : null;
    if IsDefined(world) {
      world.Record().JoinSaved(saved);
    }
  }

  // Join by address's answer (Coop.reds): joined now, directly, and saved
  // as last_address. Returns why not, in words ("": joined).
  public func CoopJoinDirect(typed: String) -> String {
    let target = TandemCoop.TakeAddress(typed);
    if StrLen(target) == 0 {
      return TandemCoop.DirectRefusal(TandemCoop.DirectText(typed));
    }
    this.CoopJoin(target);
    return "";
  }

  // Leaving is never refused: a player can always quit the game anyway. A
  // V that is down or out when it leaves dies the game's way (EndSession):
  // leaving is no way out of being down.
  public func CoopLeave() -> Void {
    this.CoopLeaveSaying("Session-YouLeft");
  }

  // The same, with the notice of the way out (the pause menu's Exit, a
  // checkpoint: Saves.reds).
  public func CoopLeaveSaying(notice: String) -> Void {
    this.PendingJoin().Drop();
    this.JoinSave().Drop();
    if IsDefined(this.m_saves) {
      this.m_saves.Chosen();
    }
    TandemSessionRules.NoteEnd("");
    this.EndSession(true);
    TandemNative.Leave();
    TandemCoop.Notice(this.GetGameInstance(), notice);
  }

  // The game's own exit is next (Saves.reds): end the session now, our
  // goodbye with it. Going to the main menu detaches no player in 2.50 (the
  // menu stands on a live world), so OnPlayerDetach never ended it: a host
  // kept hosting from the main menu, its guests on a world gone (exit-host).
  // The ending's credits roll on our game (Story.reds: the final boards):
  // the session ends as at an exit, the guests go home (decision 5 of
  // story-coop.md). Each tick, and each frame (TandemPause.Frame): the
  // world may stand still under the credits' menu, as under the pause
  // menu, and after them the main menu detaches no player.
  public func EndForCredits() -> Void {
    if !TandemStory.CreditsEndSession(this.m_inGame) {
      return;
    }
    TandemNative.Log("story: the credits roll: the session ends here, every guest goes home");
    this.EndSession(false);
    TandemNative.Leave();
  }

  // Our game passed a point of no return (its quest system's checkpoint, or
  // the rewards prompt): as the host of a session, its guests are told
  // (story::TellNoReturn). Each tick.
  private func TellNoReturn() -> Void {
    if TandemStory.TellNoReturn(TandemNative.IsHost(), this.m_inGame) {
      TandemNative.Log("story: our point of no return: the guests are told the ending follows");
    }
  }

  public func EndForExit() -> Void {
    if !this.m_inGame {
      return;
    }
    TandemNative.Log("left the game (the game's exit)");
    this.EndSession(false);
    TandemNative.Leave();
  }

  // A checkpoint's save is made (Saves.reds): the session it left, joined
  // again. False: none was kept.
  public func CoopRejoin() -> Bool {
    if !TandemProgress.Rejoin() {
      return false;
    }
    this.BeginSession();
    return this.m_inGame;
  }

  // The pause menu's Exit saves our V first (Saves.reds): a guest in a
  // session, or a session's gains not on disk yet. Reads only.
  public func ExitOwes() -> Bool {
    return IsDefined(this.m_saves) && this.m_saves.ExitOwes();
  }

  // The pause menu's Exit, or a guest's Save, asked while our tick stands still
  // (Pause.reds).
  public func TakeAsked() -> Void {
    if IsDefined(this.m_saves) {
      this.m_saves.TakeExit();
      this.m_saves.TakeSave();
    }
  }

  // Why our V cannot be saved now, once out of the session: a key of
  // Text.reds ("Exit-Why-*"), "" when it can. Reads only (the pause menu's
  // wrap asks it). Our own locks (a session's, scripts': reason Script) are
  // not counted: the leave steps take them off.
  public func SaveBlocker() -> String {
    let reasons = this.SaveLockReasons();
    switch TandemSaveRules.SaveBlockerOf(TandemProgress.LeaveStep() == 6, this.m_leftDown, this.ReviveDown(), TandemPilotNative.SavesLocked(), reasons) {
      case 1:
        return "Exit-Why-Dirty";
      case 2:
        return "Exit-Why-Down";
      case 3:
        return "Exit-Why-Other";
      case 4:
        return "Exit-Why-Combat";
      case 5:
        return "Exit-Why-Scene";
      default:
        break;
    }
    return "";
  }

  // The game's save locks now, by their gameSaveLockReason's names.
  public func SaveLockReasons() -> array<String> {
    let locks: array<gameSaveLock>;
    GameInstance.IsSavingLocked(this.GetGameInstance(), locks);
    let reasons: array<String>;
    for lock in locks {
      ArrayPush(reasons, EnumValueToString("gameSaveLockReason", Cast<Int64>(EnumInt(lock.reason))));
    }
    return reasons;
  }

  // The world's time since our V came into it, or a session last began in it.
  public func SinceAttach() -> Float {
    return this.WorldNow() - this.m_attachedAt;
  }

  // The game's save locks, named (for the log: `cmd exit check`).
  public func SaveLockNames() -> String {
    let locks: array<gameSaveLock>;
    GameInstance.IsSavingLocked(this.GetGameInstance(), locks);
    let names = "";
    for lock in locks {
      names += s"\(StrLen(names) > 0 ? ", " : "")\(EnumValueToString("gameSaveLockReason", Cast<Int64>(EnumInt(lock.reason))))";
    }
    return StrLen(names) > 0 ? names : "none";
  }

  // A checkpoint may begin now (Saves.reds): "" yes, else why not (for the
  // log). Not while the world is loading, our V in a vehicle (a ride ends
  // with the session) or when no save could be made.
  public func CheckpointBlocker() -> String {
    if !this.m_playing {
      return "not playing yet";
    }
    let player = GetPlayer(this.GetGameInstance());
    if !IsDefined(player) {
      return "no V";
    }
    if VehicleComponent.IsMountedToVehicle(this.GetGameInstance(), player) {
      return "in a vehicle";
    }
    let why = this.SaveBlocker();
    return StrLen(why) > 0 ? TandemText.English(why) : "";
  }

  // tools/game.sh cmd exit check | exit menu|desktop [anyway] [dry] |
  // checkpoint [dry] (Saves.reds): what the pause menu's Exit would do, or a
  // checkpoint now; "anyway" answers its "exit anyway or stay" with exit.
  public func SavesCommand(command: String) -> Void {
    if !IsDefined(this.m_saves) {
      TandemNative.Log("saves: no world");
      return;
    }
    let dry = StrEndsWith(command, " dry");
    let anyway = StrContains(command, " anyway");
    if Equals(command, "save") || Equals(command, "save dry") {
      // As the quick save key: held for the tick when ours (a guest in a
      // session), else the game's own save, which a command never makes.
      if !TandemProgress.AskSave() {
        TandemNative.Log("save: not a guest in a session: the game's own save (not made by a command)");
      } else if dry {
        TandemProgress.TakeSave();
        this.m_saves.GuestSave(true);
      }
      return;
    }
    if StrBeginsWith(command, "checkpoint") {
      let why = this.CheckpointBlocker();
      if StrLen(why) > 0 {
        TandemNative.Log(s"checkpoint: not now: \(why)");
      } else {
        this.m_saves.BeginCheckpoint(dry);
      }
      return;
    }
    let blocker = this.SaveBlocker();
    TandemNative.Log(s"exit: owes a save \(this.ExitOwes()), blocked by \(StrLen(blocker) > 0 ? TandemText.English(blocker) : "nothing"), the game's locks: \(this.SaveLockNames())");
    if Equals(command, "exit check") {
      return;
    }
    let exit = StrBeginsWith(command, "exit desktop") ? 2 : 1;
    if this.ExitOwes() && StrLen(blocker) > 0 {
      // The pause menu would ask the player (Coop.reds); a command does not,
      // unless it says the answer.
      TandemNative.Log("exit: the pause menu would ask: exit anyway or stay");
      if anyway {
        this.m_saves.ExitWithoutSave(exit, dry);
      }
      return;
    }
    this.m_saves.BeginExit(exit, dry);
  }

  // ---- the recorder, solo (plugin/src/recording.hpp) ----

  // What this game would tell a guest, written by the recorder instead of
  // sent: our V (sampled as in a session: SampleLocal and the senders after
  // it), the world's time and weather, the NPCs around V, our V's life.
  // Reads only: nothing in the game changes.
  private func RecordTick() -> Void {
    let game = this.GetGameInstance();
    let player = GetPlayer(game);
    if !IsDefined(player) {
      return;
    }
    TandemNative.RecorderTick(true);
    let now = this.Now();
    if !this.m_recordReady {
      this.m_recordReady = true;
      this.m_haveLast = false;
      this.m_sentAppearance = false;
      this.m_sentHeld = false;
      this.m_sentSeat = false;
      this.m_recordLife = -1;
      this.m_recordPoseAt = -10.0;
      this.m_recordWorld = new TandemWorld();
      this.m_recordWorld.Start(game);
      this.m_recordNpcs = new TandemNpcs();
      this.m_recordNpcs.Start(game);
      TandemNative.Log("recorder: recording solo play");
      // The story side records too (recorder_full): begun now, the streams
      // on (its attach, before them, did not begin it).
      let story = TandemStorySystem.Get(game);
      if IsDefined(story) {
        story.Begin();
      }
    }
    this.SampleLocal();
    this.SendAppearance();
    this.SendHeld();
    TandemSeats.SendSeat(this);
    this.m_recordWorld.RecordTick(this.WorldNow());
    this.m_recordNpcs.RecordTick(now);
    this.RecordFull(game, now);
    // Down or dead is a death for the index (0 up, 2 out: proto::Life).
    let life = player.IsDead() ? 2 : 0;
    if life != this.m_recordLife {
      this.m_recordLife = life;
      TandemNative.SendVitals(life, 0);
    }
    // The pose stream reads our V's body only while it is the source.
    if now - this.m_recordPoseAt >= 0.5 || now < this.m_recordPoseAt {
      this.m_recordPoseAt = now;
      TandemNative.PoseSource(TandemNative.RecorderPose() ? player : null);
    }
    TandemNative.RecorderTick(false);
  }

  // recorder_full: our V's time effects, our fast travels and the devices
  // around it, as a host says them (the story and loot record from their
  // own systems' ticks: Story.reds, Loot.reds).
  private func RecordFull(game: GameInstance, now: Float) -> Void {
    let streams = TandemNative.RecorderStreams();
    if TandemRecord.Runs(streams, TandemRecord.TimeBit()) {
      if !IsDefined(this.m_recordTime) {
        this.m_recordTime = new TandemTime();
        this.m_recordTime.Start(game);
      }
      this.m_recordTime.RecordTick();
    }
    if TandemRecord.Runs(streams, TandemRecord.TravelBit()) {
      if !IsDefined(this.m_recordTravel) {
        this.m_recordTravel = new TandemTravel();
        this.m_recordTravel.Start(game);
      }
      this.m_recordTravel.RecordTick(now);
    }
    let devices = TandemDevices.Get(game);
    if IsDefined(devices) && TandemRecord.Runs(streams, TandemRecord.DevicesBit()) {
      devices.RecordTick(now);
    }
  }

  // The recorder's own travel follower (the fast travel wrap, Travel.reds).
  public func RecordTravel() -> ref<TandemTravel> {
    return this.m_recordTravel;
  }

  private func EndRecording() -> Void {
    if !this.m_recordReady {
      return;
    }
    this.m_recordReady = false;
    this.m_recordWorld = null;
    this.m_recordNpcs = null;
    this.m_recordTime = null;
    if IsDefined(this.m_recordTravel) {
      this.m_recordTravel.Stop();
      this.m_recordTravel = null;
    }
    let devices = TandemDevices.Get(this.GetGameInstance());
    if IsDefined(devices) {
      devices.RecordEnd();
    }
    if !this.m_inGame {
      TandemNative.PoseSource(null);
      TandemPillion.Forget(this);
    }
  }

  // delay 0 s: the next frame. A new chain (after a bump of m_tickGen), or
  // the running one's next tick through Next.
  protected func Schedule(delay: Float) -> Void {
    let tick = new TandemTick();
    tick.system = this;
    tick.gen = this.m_tickGen;
    // Real time (false): not slowed by time dilation.
    GameInstance.GetDelaySystem(this.GetGameInstance()).DelayCallback(tick, delay, false);
  }

  // The shared pause menu (Pause.reds): driven every frame by the plugin,
  // since this tick stands still while the world is paused.
  public func PauseSync() -> ref<TandemPause> {
    return this.m_pause;
  }

  public func NotePauseMenu(up: Bool) -> Void {
    this.m_pauseMenuUp = up;
    if up && IsDefined(this.m_revive) {
      this.m_revive.MenuOpens();
    }
  }

  // (test) The running test reset, watched every frame too (TandemPause.Frame).
  public func TestReset() -> ref<TandemTestReset> {
    return this.m_testReset;
  }

  // (test) What the reset closes (TestScreens.reds).
  public func TestScreens() -> ref<TandemTestScreens> {
    if !IsDefined(this.m_testScreens) {
      this.m_testScreens = new TandemTestScreens();
    }
    return this.m_testScreens;
  }

  public func Stealth() -> ref<TandemStealth> {
    return this.m_stealth;
  }

  // Other worlds (Elsewhere.reds), and the puppets hidden for a reason.
  public func Elsewhere() -> ref<TandemElsewhere> {
    return this.m_elsewhere;
  }

  public func Landing() -> ref<TandemLanding> {
    if !IsDefined(this.m_landing) {
      this.m_landing = new TandemLanding();
    }
    return this.m_landing;
  }

  public func Visibility() -> ref<TandemVisibility> {
    return this.m_visibility;
  }

  // Scripted transit and quest vehicles (Transit.reds): our V's ride.
  public func Transit() -> ref<TandemTransit> {
    return this.m_transit;
  }

  public func Paint() -> ref<TandemPaint> {
    return this.m_paint;
  }

  public func Summons() -> ref<TandemSummons> {
    return this.m_summons;
  }

  // Slowed time (Time.reds), driven by Tick.
  public func TimeSync() -> ref<TandemTime> {
    return this.m_time;
  }

  // Guest: our hit takes the last of this proxy's health here (Combat.reds):
  // its owner decides what it is.
  public func LastOfHealth(npc: Uint32, damage: Float, health: Float, knockOut: Bool) -> Void {
    if IsDefined(this.m_npcs) && this.m_you != 0u {
      this.m_npcs.LastOfHealth(npc, damage, health, knockOut);
    }
  }

  // The NPCs shared in this session (host: ours; guest: the proxies).
  public func NpcsSync() -> ref<TandemNpcs> {
    return this.m_you != 0u ? this.m_npcs : null;
  }

  // The world runs (past the loading screen, see Tick).
  public func IsPlaying() -> Bool {
    return this.m_playing;
  }

  // ---- a world that stands still (docs/architecture/time.md) ----

  private func StillReset() -> Void {
    if StrLen(this.m_stillId) > 0 {
      TandemDegraded.Over(this.m_stillId);
    }
    this.m_stillFor = 0.0;
    this.m_stillRead = false;
    this.m_stillSaid = false;
    this.m_stillId = "";
  }

  // Each tick of a session: our world's time not moving while we tick, no
  // loading screen or menu over it (sessionrules::StillFor). Nothing that
  // waits for "playing" or for the world starts meanwhile, and nothing said
  // why (pair-listen-host 2026-12-22: a guest's arrival silent for 90 s):
  // logged after 5 s, then told to every player through the registry
  // (`world stopped`: the game's time system stopped it, not a menu;
  // `world still`: the game says nothing of why), the arrival waiting in
  // words (Travel.WorldStill); all of it over once it runs again, and what
  // waited goes on by itself.
  private func WatchStill() -> Void {
    let real = TandemClock.RealSeconds(this.GetGameInstance());
    let world = TandemClock.WorldSeconds(this.GetGameInstance());
    if !this.m_stillRead {
      this.m_stillReal = real;
      this.m_stillWorld = world;
      this.m_stillRead = true;
      return;
    }
    let realStep = TandemClock.Between(this.m_stillReal, real);
    let worldStep = TandemClock.Between(this.m_stillWorld, world);
    this.m_stillReal = real;
    this.m_stillWorld = world;
    let before = this.m_stillFor;
    this.m_stillFor = TandemSessionRules.StillFor(before, realStep, worldStep, this.WorldHeld());
    let news = TandemSessionRules.StillNews(before, this.m_stillFor);
    if (news & 4) != 0 {
      TandemNative.Log(s"world: our world runs again after \(RoundF(before)) s standing still");
      this.StillReset();
      if IsDefined(this.m_travel) {
        this.m_travel.WorldStill("");
      }
      return;
    }
    let stopped = this.WorldStopped();
    let why = stopped ? "the game's time system stopped it, not a menu" : "the game says nothing of why";
    if (news & 1) != 0 {
      this.m_stillSaid = true;
      TandemNative.Log(s"world: our world's time stands still for 5 s while we tick, no loading screen or menu over it (\(why); \(this.StillDetail())): what waits for it waits\(this.m_playing ? "" : ", playing not reached")");
      if IsDefined(this.m_travel) {
        this.m_travel.WorldStill(why);
      }
      // A shop's screen gone from view without its close stops it (Time.reds).
      TandemTime.GiveBackMenuStop(this.GetGameInstance());
    }
    if (news & 2) != 0 {
      let reason = s"our world's time stood still for 15 s (\(why))";
      if stopped {
        TandemDegraded.State("world stopped", reason);
        this.m_stillId = "world stopped";
      } else {
        TandemDegraded.State("world still", reason);
        this.m_stillId = "world still";
      }
    }
    // The arrival waits in words before "playing" too (Travel.Tick runs once
    // playing).
    if this.m_stillSaid && !this.m_playing && IsDefined(this.m_travel) {
      this.m_travel.StillTick(this.Now(), this.m_you);
    }
  }

  // A pause menu (ours or a partner's, Pause.reds), another menu over the
  // world, or a tutorial popup ("WELCOME TO CYBERPUNK 2077!", its CONTINUE):
  // it stands still as it should. The popup stops our world itself
  // (TutorialPopupGameController.PauseGame: dilation UI_TutorialPopup at 0,
  // unset at its close; a guest's world is its own, Time.reds), and it was
  // said as a fault after 15 s (`world stopped`, a new V's first minute,
  // coop-new-guest 2026-12-23). Still once it is gone: a fault again.
  private func WorldHeld() -> Bool {
    let game = this.GetGameInstance();
    let handler = GameInstance.GetSystemRequestsHandler();
    return (IsDefined(handler) && handler.IsGamePaused()) || TandemDialogue.MenuOpen(game) || TandemSystem.PopupShown(game) || TandemTime.ScanSlows(game);
  }

  // A tutorial popup up (UIGameData.Popup_IsShown, the game's own), or its
  // pause of our world on.
  public static func PopupShown(game: GameInstance) -> Bool {
    let ui = GameInstance.GetBlackboardSystem(game).Get(GetAllBlackboardDefs().UIGameData);
    return (IsDefined(ui) && ui.GetBool(GetAllBlackboardDefs().UIGameData.Popup_IsShown)) || GameInstance.GetTimeSystem(game).IsTimeDilationActive(n"UI_TutorialPopup");
  }

  // A tutorial popup that stops the game while it is read (its settings'
  // pauseGame: TutorialPopupGameController.PauseGame, dilation
  // UI_TutorialPopup at 0), up now, or that stop on. With another player in
  // the session the stop is unset at once (Time.reds
  // DropMenus): the settings still say it. The player reads it as in a menu
  // (Presence.reds: the others see "In a menu"). A popup that leaves the game
  // running (a hint in a corner) is not one.
  public static func PopupPauses(game: GameInstance) -> Bool {
    return StrLen(TandemSystem.PopupPausedBy(game)) > 0;
  }

  // (PopupPauses, the log) which of the two says such a popup is up: its
  // stop ("the popup's stop", the dilation) or the blackboard ("the popup's
  // blackboard", Popup_IsShown with pauseGame); "" when neither.
  public static func PopupPausedBy(game: GameInstance) -> String {
    if GameInstance.GetTimeSystem(game).IsTimeDilationActive(n"UI_TutorialPopup") {
      return "the popup's stop (UI_TutorialPopup)";
    }
    let ui = GameInstance.GetBlackboardSystem(game).Get(GetAllBlackboardDefs().UIGameData);
    if !IsDefined(ui) || !ui.GetBool(GetAllBlackboardDefs().UIGameData.Popup_IsShown) {
      return "";
    }
    let settings = FromVariant<PopupSettings>(ui.GetVariant(GetAllBlackboardDefs().UIGameData.Popup_Settings));
    return settings.pauseGame ? "the popup's blackboard (Popup_IsShown, pauseGame)" : "";
  }

  // The game's time system paused, or its time slowed to nothing.
  private func WorldStopped() -> Bool {
    let time = GameInstance.GetTimeSystem(this.GetGameInstance());
    return time.IsPausedState() || (time.IsTimeDilationActive() && time.GetActiveTimeDilation() < 0.05);
  }

  // For the log: the time system's state and our V's scene tier.
  private func StillDetail() -> String {
    let time = GameInstance.GetTimeSystem(this.GetGameInstance());
    let player = GetPlayer(this.GetGameInstance());
    let tier = IsDefined(player) ? PlayerPuppet.GetSceneTier(player) : -1;
    return s"time paused \(time.IsPausedState()), dilation \(time.IsTimeDilationActive() ? FloatToStringPrec(time.GetActiveTimeDilation(), 3) : "none"), scene tier \(tier)";
  }

  // The remote players who have a puppet here.
  public func PuppetPlayers() -> array<Uint32> {
    let out: array<Uint32>;
    for puppet in this.m_puppets {
      ArrayPush(out, puppet.player);
    }
    return out;
  }

  // Fast travel together and regroup (Travel.reds).
  public func Travel() -> ref<TandemTravel> {
    return this.m_travel;
  }

  public func Screens() -> ref<TandemScreens> {
    return this.m_screens;
  }

  public func Presence() -> ref<TandemPresenceSync> {
    return this.m_presence;
  }

  public func Poses() -> ref<TandemFppPoses> {
    return this.m_poses;
  }

  public func Activities() -> ref<TandemActivities> {
    return this.m_activities;
  }

  // Our look again at the next check (Activities.reds: out of a mirror, the
  // ripperdoc, the wardrobe), the face and hair too; an unchanged one goes
  // to nobody.
  public func RefreshLook() -> Void {
    this.m_sentAppearance = false;
  }

  public func Trade() -> ref<TandemTradeTable> {
    return this.m_trade;
  }

  public func PhoneContacts() -> ref<TandemPhoneContacts> {
    return this.m_phoneContacts;
  }

  public func Vendors() -> ref<TandemVendors> {
    return this.m_vendors;
  }

  public func Prompts() -> ref<TandemPrompts> {
    return this.m_prompts;
  }

  // Pings, the link, shared tags, waypoints (Comms.reds).
  public func Comms() -> ref<TandemComms> {
    return this.m_comms;
  }

  // Through a partner's optics (Optics.reds).
  public func Optics() -> ref<TandemOptics> {
    return this.m_optics;
  }

  public func Revive() -> ref<TandemRevive> {
    return this.m_revive;
  }

  private func DrainStreamed() -> Void {
    if IsDefined(this.m_traffic) {
      this.m_traffic.Drain();
    }
    let devices = TandemDevices.Get(this.GetGameInstance());
    if IsDefined(devices) {
      devices.Drain();
    }
    // What broke, and a device's fire (Objects.reds).
    TandemObjectSync.Tick(this.GetGameInstance(), this.m_playing ? this.m_you : 0u);
    // The Ping quickhack's network pulses: shared with the linked while in
    // a session (Comms.reds), else only taken off the queue.
    let pings = TandemStreaming.TakeStreamed(TandemStreamKind.NetworkPing());
    if IsDefined(this.m_comms) && this.m_playing && this.m_you != 0u {
      for ping in pings {
        if Equals(ping.cls, n"npc") {
          this.m_comms.NetworkScanned(ping.entity);
        } else {
          this.m_comms.NetworkPinged(ping.entity, Equals(ping.cls, n"scan"));
        }
      }
    }
  }

  // The running tick's next one, unless this tick started a new chain (a
  // session begun or ended in it: a join from the co-op menu or a command,
  // BeginSession's bump): that chain goes on alone. Before, the running
  // tick scheduled its next one on the new chain's number, and a guest that
  // joined from a running game ticked twice in every frame from then on
  // (578 script ticks for 289 engine frames, 2026-12-23).
  protected func Next(delay: Float) -> Bool {
    if this.m_tickGen != this.m_tickRunning {
      return false;
    }
    this.Schedule(delay);
    return true;
  }

  public func OnTick(gen: Int32) -> Void {
    // An older chain (a session started or ended since), or no game.
    if gen != this.m_tickGen || !this.m_attached {
      return;
    }
    this.m_tickRunning = gen;
    // The thread probe's bracket (plugin/src/threads.hpp): a hook of
    // tools/scripts-threads.known that runs on another thread between these
    // two ran beside the tick.
    TandemNative.ScriptTickBegin();
    this.m_ticks += 1;
    this.TickOnce();
    if this.m_healthWatch {
      this.WatchHealth();
    }
    TandemNative.ScriptTickEnd();
  }

  // (test) TestQuery.reds: "health" starts the watch from VALUE, "health
  // low" reads it.
  public func StartHealthWatch(percent: Float) -> Void {
    this.m_healthWatch = true;
    this.m_healthLow = percent;
  }

  public func HealthLow(out percent: Float) -> Bool {
    percent = this.m_healthLow;
    return this.m_healthWatch;
  }

  private func WatchHealth() -> Void {
    let player = GetPlayer(this.GetGameInstance());
    if !IsDefined(player) {
      return;
    }
    let now = GameInstance.GetStatPoolsSystem(this.GetGameInstance()).GetStatPoolValue(Cast<StatsObjectID>(player.GetEntityID()), gamedataStatPoolType.Health, true);
    if now < this.m_healthLow {
      this.m_healthLow = now;
    }
  }

  // A test game never saves (`saves = off`, which tools/instance.sh and
  // tools/game.sh write for their roles): locked from its first tick, as
  // the pilot locks it. A hosting test game autosaved in the fight that
  // killed its V, and every start after loaded that save (2026-11-22).
  private func LockTestSaves() -> Void {
    if this.m_savesRead {
      return;
    }
    this.m_savesRead = true;
    if Equals(TandemNative.Setting("saves"), "off") {
      TandemPilotNative.LockSaves();
      SaveLocksManager.RequestSaveLockAdd(this.GetGameInstance(), n"TandemTest");
      GameInstance.GetAutoSaveSystem(this.GetGameInstance()).InvalidateAutoSaveRequests();
      TandemNative.Log("saves: off (a test game: saving is locked until it ends)");
    }
  }

  private func TickOnce() -> Void {
    this.StepClocks();
    this.LockTestSaves();
    // Our V out of a combat nobody holds it in, in a session and after it.
    if this.m_playing {
      TandemHunted.Tick(this.GetGameInstance(), this.Now(), this.m_you);
    }
    // What the world streamed in and out since, session or not (queued by
    // wraps that may run on job threads: StreamingNatives.reds).
    this.DrainStreamed();
    TandemAboard.Tick(this);
    this.TickDeleting();
    this.Hiding().Tick(this.GetGameInstance(), this.Now());
    if this.m_askedWatched {
      this.BodiesWaiting();
    }
    // Bodies someone sat in that a session left over, session or not.
    this.Leftovers().Sweep(this, this.Now());
    // The waiting notices, each in its turn, session or not
    // (Text.reds).
    TandemText.Tick(this.GetGameInstance());
    if !this.m_inGame {
      // No session: bodies of the last one on their way out, commands
      // (tools/game.sh cmd coop ...), and the recorder's senders, every
      // frame while it records.
      this.ProcessLeaving();
      this.LeaveParked();
      // The bodies the session held kinematic (a partner's car copy, a
      // proxy, our own car a partner drove) get their physics back: nothing
      // moves them any more (they stayed frozen where the session left them
      // until the world went: the in-session tick alone let them go).
      this.Moves().TickHeld();
      // Our V's mounts are the session's news only (TandemTraffic.Tick).
      if IsDefined(this.m_traffic) {
        this.m_traffic.DropMounts();
      }
      this.HandleCommand();
      // A join waiting for the save of our own world (HostWorld.reds).
      this.JoinSave().Tick(this, this.Now());
      this.TickPendingJoin();
      // (test) The settle watch solo too (TestReset.reds): a teleport after
      // a coop leave, or the partner's, waited for its line in vain
      // (devices-barrel-record, 2026-11-29); and the solo reset's way out
      // of a seat (StartSolo).
      if IsDefined(this.m_testReset) {
        this.m_testReset.Tick(this.Now());
      }
      this.Landing().CheckFall(this.GetGameInstance(), this.Now());
      // A breach held for a host that is no longer there is the game's own.
      TandemBreach.Tick(this.GetGameInstance(), this.Now(), 0u);
      if IsDefined(this.m_saves) {
        this.m_saves.Tick();
      }
      // As in a session (tools/game.sh waits for this line).
      if !this.m_playing && this.WorldNow() - this.m_attachedAt > 2.0 {
        this.m_playing = true;
        TandemNative.Log("playing (solo)");
        TandemCampaigns.SayCampaign(this);
      }
      // The test pilot plays without a session too, every frame.
      if this.PilotOn() {
        this.m_pilot.Tick();
      }
      // (test) "npc hostile" gangers without a session too (record-drain's
      // run with the session off): hostile to our V as in one.
      if ArraySize(this.m_testNpcs) > 0 {
        this.TickHostileTests();
      }
      if TandemNative.Recording() {
        this.RecordTick();
        this.Next(0.0);
      } else {
        this.EndRecording();
        this.Next(this.PilotOn() ? 0.0 : 0.25);
      }
      return;
    }
    // In a session the recorder hears what the session sends: the solo
    // senders stand down (the session's own run instead).
    if this.m_recordReady {
      this.EndRecording();
    }
    // The world's clock stands still behind the loading screen: two seconds
    // of it mean the player is in (tools/game.sh waits for this line).
    if !this.m_playing && this.WorldNow() - this.m_attachedAt > 2.0 {
      this.m_playing = true;
      TandemNative.Log("playing");
      TandemCampaigns.SayCampaign(this);
      if IsDefined(this.m_pause) {
        this.m_pause.SetReady();
      }
    }
    this.WatchStill();
    // Each section's cost (plugin/src/perf.hpp kTickSections: the same order).
    TandemNative.PerfMark(0);
    this.SampleLocal();
    this.CheckWheel();
    this.SendAppearance();
    this.SendHeld();
    TandemSeats.SendSeat(this);
    TandemNative.PerfMark(1);
    // The world's clock and weather: on the world's time, as the clock runs.
    if IsDefined(this.m_world) {
      this.m_world.Tick(this.WorldNow());
    }
    TandemNative.PerfMark(2);
    // Not behind the loading screen: listing NPCs while the world streams in
    // hung the load (2026-11-18).
    // Only in a session (m_you: this game's player id while in one): a
    // guest between sessions has its own world back.
    if IsDefined(this.m_npcs) && this.m_playing && this.m_you != 0u {
      // On real time: under our own slow motion (Time.reds) the world's
      // clock runs slower, and the others must hear of our NPCs as often.
      this.m_npcs.Tick(this.Now(), this.m_you);
    }
    TandemNative.PerfMark(3);
    if IsDefined(this.m_stealth) && this.m_playing && this.m_you != 0u {
      this.m_stealth.Tick(this.Now(), this.m_you, this.m_npcs);
    }
    TandemNative.PerfMark(4);
    TandemHacks.Tick(this.GetGameInstance(), this.Now(), this.m_playing ? this.m_you : 0u);
    TandemSeatHacks.Tick(this, TandemClock.Real(this.GetGameInstance()), this.m_playing);
    TandemBreach.Tick(this.GetGameInstance(), this.Now(), this.m_playing ? this.m_you : 0u);
    TandemNative.PerfMark(5);
    // Grapples, takedowns, carried bodies (Takedowns.reds); 0: not in a session.
    // On the world's time: their waits are the animations'.
    TandemTakedowns.Get(this.GetGameInstance()).Tick(this.WorldNow(), this.m_playing && IsDefined(this.m_npcs) ? this.m_you : 0u);
    TandemNative.PerfMark(6);
    if IsDefined(this.m_revive) && this.m_playing {
      this.m_revive.Tick(this.Now(), this.m_you);
    }
    // Devices (Devices.reds); 0: not in a session yet, or the world loads.
    let devices = TandemDevices.Get(this.GetGameInstance());
    if IsDefined(devices) {
      devices.Tick(this.Now(), this.m_playing ? this.m_you : 0u);
    }
    TandemNative.PerfMark(7);
    if IsDefined(this.m_bodies) {
      this.m_bodies.Tick();
    }
    TandemPillion.DriveSeats(this);
    TandemPillion.DriveDoors(this);
    TandemPillion.DriveOwn(this);
    TandemNative.PerfMark(8);
    this.HandleEvents();
    this.SpawnJoined();
    if this.m_playing {
      this.ShowCode();
      this.WatchJoin();
    }
    TandemNative.PerfMark(9);
    // Where the cars were drawn last frame, before anything moves them.
    if IsDefined(this.m_rideWatch) {
      this.m_rideWatch.Tick(this.GetGameInstance(), TandemClock.WorldSeconds(this.GetGameInstance()), this.m_puppets);
    }
    if IsDefined(this.m_gripWatch) && this.m_playing {
      this.m_gripWatch.Tick(this.GetGameInstance(), TandemClock.WorldSeconds(this.GetGameInstance()), this.m_puppets);
    }
    // (the perf line's parts of the "puppets" section: plugin/src/perf.hpp)
    TandemNative.PerfMark(42);
    if this.m_playing && this.m_you != 0u {
      this.CheckPuppets();
    }
    // The street, before the puppets' seats: a vehicle a player took is
    // that player's car copy from this frame on.
    if this.m_playing && this.m_you != 0u {
      TandemNative.PerfMark(43);
      if IsDefined(this.m_traffic) {
        this.m_traffic.Tick(this.Now(), this.m_you, this);
      }
      TandemNative.PerfMark(44);
      if IsDefined(this.m_lights) {
        this.m_lights.Tick(this.Now(), this.m_you);
      }
      // The police dispatch at the world's pace, as the game's own does.
      TandemNative.PerfMark(45);
      if IsDefined(this.m_police) {
        this.m_police.Tick(this.WorldNow(), this.m_you, this);
      }
      TandemNative.PerfMark(46);
      if IsDefined(this.m_trespass) {
        this.m_trespass.Tick(this.GetGameInstance(), this, this.Now());
      }
      TandemNative.PerfMark(47);
      if IsDefined(this.m_wheels) {
        this.m_wheels.Tick(this.Now(), this.m_you, this);
      }
    }
    TandemNative.PerfMark(10);
    TandemPuppetDriving.DrivePuppets(this);
    TandemArmColours.Tick(this, this.m_puppets);
    // What the puppets are heard doing, their flinches, the party HUD
    // (Presence.reds), on real time as the NPCs are.
    TandemNative.PerfMark(55);
    if IsDefined(this.m_presence) && this.m_playing {
      this.m_presence.Tick(this.Now(), this, this.m_you);
    }
    TandemNative.PerfMark(10);
    this.FollowLentCars();
    // Summoned cars (Summons.reds): after the seats (a car its owner got
    // into is its Seat's), before the held bodies are let go.
    if IsDefined(this.m_summons) && this.m_playing {
      this.m_summons.Tick(this.Now(), this.m_you, this);
    }
    this.Moves().TickHeld();
    this.Moves().TickCamera();
    this.Rebuild();
    TandemNative.PerfMark(11);
    // Our ride and the others' (the NCART, rides, quest scene vehicles).
    if IsDefined(this.m_transit) && this.m_playing {
      this.m_transit.Tick(this.Now(), this, this.m_puppets);
    }
    TandemNative.PerfMark(12);
    if IsDefined(this.m_elsewhere) {
      this.m_elsewhere.Tick(this.Now(), this, this.m_playing ? this.m_you : 0u);
    }
    TandemNative.PerfMark(13);
    if IsDefined(this.m_visibility) {
      this.m_visibility.Tick(this.Now(), this);
    }
    TandemNative.PerfMark(14);
    // The car radio (Radio.reds): the driver's for everyone aboard.
    if IsDefined(this.m_radio) && this.m_playing {
      this.m_radio.Tick(this.Now(), this);
    }
    TandemNative.PerfMark(15);
    // Cars' custom paint (Paint.reds): ours said, the others' on their copies.
    if IsDefined(this.m_paint) && this.m_playing {
      this.m_paint.Tick(this.Now(), this);
    }
    if IsDefined(this.m_travel) && this.m_playing {
      this.m_travel.Tick(this.Now(), this.m_you);
    }
    // Before the activities: they play a workspot only once it is known to
    // be authored for the puppet's body.
    if IsDefined(this.m_poses) && this.m_playing {
      this.m_poses.Tick(this.Now(), this.m_you);
    }
    if IsDefined(this.m_activities) && this.m_playing {
      this.m_activities.Tick(this.Now(), this.m_you);
    }
    if IsDefined(this.m_comms) && this.m_playing {
      this.m_comms.Tick(this.Now(), this.m_you);
    }
    if IsDefined(this.m_optics) && this.m_playing {
      this.m_optics.Tick(this.Now(), this.m_you);
    }
    TandemNative.PerfMark(16);
    // Slowed time (Time.reds): every frame, in the script tick, once the
    // world runs and we are in a session. (It ran from the plugin's
    // per-frame call before: the game crashed there loading a save and froze
    // right after "playing", 2026-11-18.)
    if IsDefined(this.m_time) {
      this.m_time.Frame(this.m_playing && this.m_you != 0u);
    }
    // Other mods (Mods.reds): what our game shows otherwise, said.
    if this.m_playing {
      TandemMods.Tick(this.GetGameInstance());
    }

    if IsDefined(this.m_saves) {
      this.m_saves.Tick();
    }
    this.TellNoReturn();
    this.EndForCredits();
    // Trade with the player beside us (0: not in a session, nothing open).
    if IsDefined(this.m_trade) && this.m_playing {
      this.m_trade.Tick(this.Now(), this.m_you);
    }
    // What a row of the phone asked for, once it has closed.
    if IsDefined(this.m_phoneContacts) && this.m_playing {
      this.m_phoneContacts.Tick();
    }
    // Shops (after the trade's prompt, which comes first).
    if IsDefined(this.m_vendors) && this.m_playing {
      this.m_vendors.Tick(this.Now(), this.m_you);
    }
    // What revive, trade and the shops offered this tick, on the game's own
    // interactions (after the three).
    if IsDefined(this.m_prompts) && this.m_playing {
      this.m_prompts.Tick(this.Now());
    }
    TandemNative.PerfMark(17);
    this.TickAttitudes();
    TandemThreats.Renewed(this.GetGameInstance());
    TandemNative.PerfMark(18);
    this.ProcessLeaving();
    TandemNative.PerfMark(19);
    this.DrawShots();
    TandemNative.PerfMark(20);
    this.TickProxyTests();
    this.TickHostileTests();
    TandemNative.PerfMark(21);
    // What started to run on a lesser path since the last tick, ours and the
    // others': on screen (Degraded.reds; it may leave the session, as a
    // command below may).
    // (And while our world stands still, playing or not: that it does is
    // among them, WatchStill.)
    if this.m_playing || StrLen(this.m_stillId) > 0 {
      TandemDegradedSay.Tick(this.GetGameInstance(), this);
    }
    TandemNative.PerfMark(22);
    this.HandleCommand();
    TandemNative.PerfMark(23);
    this.JoinSave().Tick(this, this.Now());
    this.TickPendingJoin();
    TandemNative.PerfMark(24);
    if this.PilotOn() {
      this.m_pilot.Tick();
    }
    TandemNative.PerfMark(25);
    if IsDefined(this.m_testReset) {
      this.m_testReset.Tick(this.Now());
    }
    if IsDefined(this.m_clothesWatch) {
      this.m_clothesWatch.Tick(this.Now());
    }
    if IsDefined(this.m_dressWatch) {
      this.m_dressWatch.Tick(this);
    }
    TandemNative.PerfMark(26);
    this.Landing().CheckFall(this.GetGameInstance(), this.Now());
    if IsDefined(this.m_probe) {
      this.m_probe.Tick();
    }
    if IsDefined(this.m_vehicleProbe) {
      this.m_vehicleProbe.Tick();
    }
    if IsDefined(this.m_touchProbe) && this.m_touchProbe.Tick() {
      this.m_touchProbe = null;
    }
    if IsDefined(this.m_vehicleChurn) {
      this.m_vehicleChurn.Tick();
    }
    TandemNative.PerfMark(-1);
    this.Next(0.0);
  }

  // ---- commands from the developer (tools/game.sh cmd), twice a second ----

  public func PilotOn() -> Bool {
    return IsDefined(this.m_pilot) && this.m_pilot.IsOn();
  }

  private func HandleCommand() -> Void {
    // Real time: the sim time is dilated (a shop's or the stash's screen
    // slows the world to 0.05, and twice a second became every 9 s).
    let now = EngineTime.ToFloat(GameInstance.GetEngineTime(this.GetGameInstance()));
    // The poses and the ride's seat twice a second; a command every frame
    // (tools/game.sh cmd: it was taken twice a second, 0.23 s of waiting on
    // average for each of a scenario's commands and queries; a file's
    // existence asked, a stat, when there is none).
    let due = now - this.m_lastCommandCheck >= 0.45;
    if due {
      this.m_lastCommandCheck = now;
      if this.m_inGame {
        this.BindPoses();
        TandemRideCommands.SeatRideNpc(this);
      }
    }
    let command = TandemNative.TakeCommand();
    if Equals(command, "") {
      return;
    }
    this.RunCommand(command);
  }

  // (test) "teleport: settled at …" once our V stands still with the world
  // running after this (TestReset.reds): tools/scenario.sh waits for it.
  public func ArmSettle() -> Void {
    if !IsDefined(this.m_testReset) {
      this.m_testReset = new TandemTestReset();
    }
    this.m_testReset.Arm(this.GetGameInstance(), this.Now());
  }

  // (test) The settle watch, and the teleport's spot held while the ground
  // streams in (Landing.reds).
  public func ArmSettleAt(to: Vector4) -> Void {
    this.ArmSettle();
    this.Landing().GuardSpot(this.GetGameInstance(), to, "the teleport command", this.Now(), false, 0u);
  }

  public func Ticks() -> Int32 {
    return this.m_ticks;
  }

  // (test) A command while this tick stands still (Pause.reds).
  public func RunCommandStill(command: String) -> Void {
    this.m_commandStill = true;
    this.RunCommand(command);
    this.m_commandStill = false;
  }

  public func CommandStill() -> Bool {
    return this.m_commandStill;
  }

  // Also from the pause menu (Coop.reds), which takes the commands while the
  // world, and so our tick, is paused. The session's and the harness's
  // commands are here; each domain's test commands in a file of its own,
  // tried in this order: RideCommands.reds, WorldCommands.reds (bosses),
  // ServiceCommands.reds, ProbeCommands.reds, WorldCommands.reds,
  // RideCommands.reds (MoreCommand), PartyCommands.reds; so that a change
  // to one re-runs only the scenarios that send its commands
  // (tools/scenario-inputs.py). Each function stays small: past about 98
  // branches the script VM died at the next command that ran through one
  // (2026-11-22; 2026-11-29 at 103, an access violation in the VM right
  // after "test choice"); tools/scripts-size.py keeps them under the limit.
  public func RunCommand(command: String) -> Void {
    if TandemRideCommands.Command(this, command) || TandemWorldCommands.BossCommand(this, command) || TandemBladeTest.Command(this.GetGameInstance(), command) || TandemFollowerTest.Command(this.GetGameInstance(), command) || TandemPathTest.Command(this.GetGameInstance(), command) || TandemTourTest.Command(this.GetGameInstance(), command) || TandemStoryTest.Command(this.GetGameInstance(), command) {
      return;
    }
    if TandemServiceCommands.Command(this, command) {
      return;
    }
    if StrBeginsWith(command, "coop") {
      this.CoopCommand(command);
    } else if Equals(command, "test choice") {
      // (test) a dialogue's choices on screen, a call up (Dialogue.reds).
      TandemNative.Log(TandemDialogue.TestChoice(this.GetGameInstance()));
    } else if StrBeginsWith(command, "test query") || StrBeginsWith(command, "parity") {
      // (test) the game's own state for a scenario's checks, solo too
      // (TestQuery.reds); "parity [M]": all of it around every V, for
      // tools/world-compare.py (Parity.reds).
      TandemTestQuery.Run(this.GetGameInstance(), this, command);
    } else if StrBeginsWith(command, "fixture") {
      // (test) what stands around our V at a scenario's spot, solo too (Fixtures.reds).
      TandemFixtures.Command(this.GetGameInstance(), command);
    } else if Equals(command, "test reset") && !this.m_inGame {
      // Solo (tools/scenario.sh asks): TestReset.reds.
      if !IsDefined(this.m_testReset) {
        this.m_testReset = new TandemTestReset();
      }
      this.m_testReset.StartSolo(this.GetGameInstance(), this, this.Now());
    } else if !this.m_inGame && !TandemSystem.SoloCommand(command) {
      TandemNative.Log(s"not in a session: \(command)");
    } else if TandemProbeCommands.Command(this, command) || TandemWorldCommands.Command(this, command) {
      // (taken)
    } else if Equals(command, "god heal") {
      // (test) our V's health back to full (a fight's next part starts whole).
      let healed = GetPlayer(this.GetGameInstance());
      GameInstance.GetStatPoolsSystem(this.GetGameInstance()).RequestSettingStatPoolMaxValue(Cast<StatsObjectID>(healed.GetEntityID()), gamedataStatPoolType.Health, null);
      TandemNative.Log("god heal: health full");
    } else if Equals(command, "god on") || Equals(command, "god off") || Equals(command, "god immortal") {
      // (test) our V cannot die (a test fight must not end the session);
      // "god immortal": it takes its hits, its health drops, but not to death.
      let player = GetPlayer(this.GetGameInstance());
      let gods = GameInstance.GetGodModeSystem(this.GetGameInstance());
      // In a session our V would go down at the end of its health: "god
      // immortal" and "god on" keep it up (Revive.reds).
      if IsDefined(this.m_revive) {
        this.m_revive.TestImmortal(!Equals(command, "god off"));
      }
      // V's own god modes, and the override that counts over a quest's
      // (GodMode.reds).
      if Equals(command, "god immortal") {
        gods.RemoveGodMode(player.GetEntityID(), gameGodModeType.Invulnerable, n"Default");
        let c = gods.AddGodMode(player.GetEntityID(), gameGodModeType.Immortal, n"Default");
        TandemGodMode.Set(this.GetGameInstance(), player, 1);
        TandemNative.Log(s"god immortal: immortal \(c)");
      } else if Equals(command, "god on") {
        let a = gods.AddGodMode(player.GetEntityID(), gameGodModeType.Invulnerable, n"Default");
        let b = gods.AddGodMode(player.GetEntityID(), gameGodModeType.Immortal, n"Default");
        TandemGodMode.Set(this.GetGameInstance(), player, 2);
        let has = gods.HasGodMode(player.GetEntityID(), gameGodModeType.Invulnerable);
        TandemNative.Log(s"god on: invulnerable \(a), immortal \(b), has \(has)");
      } else {
        gods.RemoveGodMode(player.GetEntityID(), gameGodModeType.Invulnerable, n"Default");
        gods.RemoveGodMode(player.GetEntityID(), gameGodModeType.Immortal, n"Default");
        TandemGodMode.Set(this.GetGameInstance(), player, 0);
      }
      TandemNative.Log(s"\(command)");
    } else if Equals(command, "test reset") {
      if !IsDefined(this.m_testReset) {
        this.m_testReset = new TandemTestReset();
      }
      this.m_testReset.Start(this.GetGameInstance(), this, this.Now());
    } else if Equals(command, "where") {
      let player = GetPlayer(this.GetGameInstance());
      let at = player.GetWorldPosition();
      TandemNative.Log(s"where: \(at.X) \(at.Y) \(at.Z) yaw \(player.GetWorldYaw()), time \(TandemWorld.GameSeconds(this.GetGameInstance())) s, weather \(NameToString(TandemWorld.Weather(this.GetGameInstance())))");
    } else if StrBeginsWith(command, "teleport") {
      // teleport home | teleport X Y Z [YAW]
      let space = " ";
      let words = StrSplit(command, space);
      let to = Vector4(-915.0, 1879.5, 36.3, 1.0);
      let yaw = 0.0;
      if ArraySize(words) >= 4 {
        let x = words[1];
        let y = words[2];
        let z = words[3];
        to = Vector4(StringToFloat(x), StringToFloat(y), StringToFloat(z), 1.0);
        if ArraySize(words) >= 5 {
          let w = words[4];
          yaw = StringToFloat(w);
        }
      }
      // A test's move: not offered to the others (Travel.reds WatchJump).
      TandemTravel.ExpectMove(this.GetGameInstance(), to);
      // Looking level, as fast travel does before its teleport: a test that
      // asks what V looks at (props look) must not see the pitch the last
      // scene left (the ground, the sky).
      let mover = GetPlayer(this.GetGameInstance());
      mover.GetFPPCameraComponent().ResetPitch();
      GameInstance.GetTeleportationFacility(this.GetGameInstance()).Teleport(mover, to, TandemYawAngles(yaw));
      TandemNative.Log(s"teleport: (\(to.X), \(to.Y), \(to.Z)) yaw \(yaw)");
      this.ArmSettleAt(to);
    } else if !TandemRideCommands.MoreCommand(this, command) && !TandemPartyCommands.Command(this, command) {
      TandemNative.Log(s"unknown command: \(command)");
    }
  }

  // Commands that make sense without a session.
  private static func SoloCommand(command: String) -> Bool {
    // story world: our own world's facts, read solo too (after the trip
    // home: hostworld-leave). story activities, story activity …: our map's
    // NCPD pins, read (or tracked) solo too (after the trip home:
    // own-hustle-home). story own …: our own content's ledger and its test
    // reward, solo too (the reward earned in co-op is not paid again after
    // the trip home: own-hustle-home). test reload: our save loaded again.
    // npc hostile …, record watch …: record-drain's run without a session.
    // weather mod …: a game's own weather before it joins (pair-weather).
    return Equals(command, "where") || StrBeginsWith(command, "teleport") || StrBeginsWith(command, "god ") || StrBeginsWith(command, "story world") || Equals(command, "story activities") || StrBeginsWith(command, "story activity ") || Equals(command, "story own") || StrBeginsWith(command, "story own ") || Equals(command, "test reload") || StrBeginsWith(command, "npc hostile") || StrBeginsWith(command, "record watch ") || StrBeginsWith(command, "weather mod ") || TandemSystem.RecordCommand(command);
  }

  // recorder_full, solo (RecordSolo.reds): the commands that make what it
  // records (a device's change, a drop, a fast travel; "time" is taken
  // before: ServiceCommands).
  private static func RecordCommand(command: String) -> Bool {
    let full = TandemRecord.Runs(TandemNative.RecorderStreams(), TandemRecord.DevicesBit());
    return full && (StrBeginsWith(command, "device") || StrBeginsWith(command, "loot") || Equals(command, "travel"));
  }

  // coop status | coop host [PORT] | coop join ADDRESS[:PORT] | coop address
  // [ADDRESS[:PORT]] | coop leave |
  // coop settings | coop set KEY VALUE | coop mods [names]: what the pause menu's co-op page
  // does, without the menu. The menu
  // pages themselves (coop menu, coop pick) are the menus' own (Coop.reds).
  private func CoopCommand(command: String) -> Void {
    let words = StrSplit(command, " ");
    let verb = "status";
    let arg = "";
    if ArraySize(words) > 1 {
      verb = words[1];
    }
    if ArraySize(words) > 2 {
      arg = words[2];
    }
    if Equals(verb, "status") {
      TandemCoop.LogStatus();
    } else if Equals(verb, "host") {
      let hosting = this.CoopHost(StringToInt(arg, 0));
      TandemNative.Log(s"coop: host, in session \(hosting)");
    } else if Equals(verb, "join") {
      let joining = this.CoopJoin(arg);
      TandemNative.Log(s"coop: join \(arg), in session \(joining)");
    } else if Equals(verb, "address") {
      // Join by address's answer, without the popup (empty: the last one).
      let refusal = this.CoopJoinDirect(arg);
      TandemNative.Log(s"coop: address \(arg): \(StrLen(refusal) > 0 ? refusal : "joining")");
    } else if Equals(verb, "leave") {
      this.CoopLeave();
      TandemNative.Log("coop: left the session");
    } else if Equals(verb, "report") {
      TandemNative.Log(s"coop: report: \(TandemNative.WriteReport())");
    } else if Equals(verb, "campaign") {
      TandemCampaigns.CampaignCommand(this, arg);
    } else if TandemSettings.Command(command) || TandemMods.Command(command) {
      return;
    } else {
      TandemNative.Log(s"coop: \(verb) needs the co-op menu open (the pause menu's or the main menu's)");
    }
  }

  // Body poses (plugin: engine/posestream.cpp): which V is read, which body
  // draws which player. Repeated twice a second: entities come and go.
  private func BindPoses() -> Void {
    TandemNative.PoseSource(GetPlayer(this.GetGameInstance()));
    let entities = GameInstance.GetDynamicEntitySystem();
    for puppet in this.m_puppets {
      TandemNative.PoseBind(puppet.player, entities.GetEntity(puppet.id));
    }
  }

  // ---- our V ----

  // The player whose car this is, when it is a copy we made; 0 otherwise.
  // (measure) the hit, collider and sense components of an entity, named,
  // with whether they are on.
  public static func HitParts(entity: ref<Entity>) -> String {
    let out = "";
    for c in entity.GetComponents() {
      let kind = NameToString(c.GetClassName());
      if StrContains(kind, "Hit") || StrContains(kind, "Collider") || StrContains(kind, "sense") || StrContains(kind, "Targeting") {
        out += s" \(kind):\(NameToString(c.GetName()))\(c.IsEnabled() ? "" : "(off)")";
      }
    }
    return out;
  }

  // What we keep of player N's puppet (none: no such puppet).
  public func PuppetFor(player: Uint32) -> ref<TandemPuppet> {
    for puppet in this.m_puppets {
      if puppet.player == player {
        return puppet;
      }
    }
    return null;
  }

  // A remote player's puppet in our world (null if none).
  public func PuppetOf(player: Uint32) -> ref<GameObject> {
    for puppet in this.m_puppets {
      if puppet.player == player {
        return GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id) as GameObject;
      }
    }
    return null;
  }

  // The remote players' puppets' entities (what PlayerOfPuppet knows), for
  // the NPCs' round lookup (Npcs.reds LookUp).
  public func PuppetIds() -> array<EntityID> {
    let ids: array<EntityID>;
    for puppet in this.m_puppets {
      ArrayPush(ids, puppet.id);
    }
    return ids;
  }

  // The remote player a puppet entity is (0: none).
  public func PlayerOfPuppet(id: EntityID) -> Uint32 {
    for puppet in this.m_puppets {
      if puppet.id == id {
        return puppet.player;
      }
    }
    return 0u;
  }

  // (test, Threats.reds) puppets weighed as NPCs ("npc threats npc").
  public func ThreatsAsNpcs() -> Bool {
    return this.m_threatsAsNpcs;
  }

  public func SetThreatsAsNpcs(asNpcs: Bool) -> Void {
    this.m_threatsAsNpcs = asNpcs;
  }

  // (test) a hostile NPC spawned there, brain on, made hostile to every
  // puppet (and to our V if hostileToV) by TickHostileTests: "npc hostile",
  // "npc threats spawn".
  public func SpawnTestHostile(record: TweakDBID, at: Vector4, facing: Quaternion, hostileToV: Bool) -> EntityID {
    this.m_hostileToV = hostileToV;
    let spec = new DynamicEntitySpec();
    spec.recordID = record;
    spec.position = at;
    spec.orientation = facing;
    spec.alwaysSpawned = true;
    spec.persistState = false;
    spec.persistSpawn = false;
    spec.spawnInView = true;
    spec.active = true;
    ArrayPush(spec.tags, n"Tandem.Test");
    let id = TandemEntities.Create(spec);
    ArrayPush(this.m_testNpcs, id);
    return id;
  }

  // Hit outcomes (Outcomes.reds), and the session's NPCs for them.
  public func Outcomes() -> ref<TandemOutcomes> {
    return this.m_outcomes;
  }

  // Traffic lights (Lights.reds; Parity.reds).
  public func Lights() -> ref<TandemLights> {
    return this.m_lights;
  }

  public func Npcs() -> ref<TandemNpcs> {
    return this.m_you != 0u ? this.m_npcs : null;
  }

  // The host NPC a proxy in our world stands for (0: none; Combat.reds).
  // The proxy of a host NPC in our world, alive or dead (Loot.reds).
  public func ProxyOfNpc(npc: Uint32) -> EntityID {
    let none = EntityID.FromHash(0ul);
    return IsDefined(this.m_npcs) ? this.m_npcs.ProxyEntity(npc) : none;
  }

  public func NpcOfProxy(id: EntityID) -> Uint32 {
    return IsDefined(this.m_npcs) && this.m_you != 0u ? this.m_npcs.NpcOfProxy(id) : 0u;
  }

  // Quickhacks (Hacks.reds): session NPCs by id and entity, the player whose
  // car a copy is, our player id (0: not in a session).
  public func NpcEntity(npc: Uint32) -> EntityID {
    return IsDefined(this.m_npcs) && this.m_you != 0u ? this.m_npcs.EntityOfNpc(npc) : EntityID();
  }

  public func NpcOf(id: EntityID) -> Uint32 {
    return IsDefined(this.m_npcs) && this.m_you != 0u ? this.m_npcs.NpcOfEntity(id) : 0u;
  }

  public func PlayerOfCar(id: EntityID) -> Uint32 {
    return this.CarOwner(id);
  }

  public func You() -> Uint32 {
    return this.m_you;
  }

  // Host: the id one of our NPCs is shared under (0: none; Combat.reds).
  public func SharedNpcOf(id: EntityID) -> Uint32 {
    return IsDefined(this.m_npcs) && this.m_you != 0u ? this.m_npcs.NpcOf(id) : 0u;
  }

  // Whose game runs that NPC: a live proxy's owner's, ours for any other of
  // our world, shared yet or not. 0: a V's puppet (an NPCPuppet too), a
  // proxy whose NPC is dead.
  public func NpcRunBy(id: EntityID) -> Uint32 {
    if !IsDefined(this.m_npcs) || this.m_you == 0u || this.PlayerOfPuppet(id) != 0u {
      return 0u;
    }
    if this.m_npcs.IsProxyEntity(id) {
      let npc = this.m_npcs.NpcOfProxy(id);
      return npc != 0u ? TandemRegions.OwnerOf(npc) : 0u;
    }
    return this.m_you;
  }

  // Guest: a hit of the host's NPC on our V, run by our damage system.
  public func IsForwardedHit(hit: ref<gameHitEvent>) -> Bool {
    return IsDefined(this.m_npcs) && this.m_npcs.IsForwarded(hit);
  }

  public func ForwardedPierce(hit: ref<gameHitEvent>, out pierce: Float) -> Bool {
    return IsDefined(this.m_npcs) && this.m_npcs.ForwardedPierce(hit, pierce);
  }

  public func ForwardedSent(hit: ref<gameHitEvent>, out sent: array<Float>) -> Bool {
    return IsDefined(this.m_npcs) && this.m_npcs.ForwardedSent(hit, sent);
  }

  public func ForgetForwardedHit(hit: ref<gameHitEvent>) -> Void {
    if IsDefined(this.m_npcs) {
      this.m_npcs.Forget(hit);
    }
  }

  // (test reset) every test's leftovers here and in the modules this owns:
  // spawned NPCs and probes, test worlds and abilities, the revive cooldown.
  public func ClearTestState() -> Void {
    if IsDefined(this.m_pilot) {
      this.m_pilot.Off("test reset");
    }
    // A phone a failed scenario left open stops the world's tick (every
    // later reset failed, 2026-11-21).
    if IsDefined(this.m_phoneContacts) {
      this.m_phoneContacts.Command("phone close");
    }
    // What a session says once (its rules, comms, our level, the party
    // HUD's layout) is said again: each scenario reads it after its reset,
    // in a session an earlier one began.
    if IsDefined(this.m_outcomes) {
      this.m_outcomes.ResayForTests();
    }
    if IsDefined(this.m_comms) && this.m_you != 0u {
      this.m_comms.ResayForTests();
    }
    if IsDefined(this.m_npcs) && IsDefined(this.m_npcs.Levels()) {
      this.m_npcs.Levels().ResayForTests();
    }
    if IsDefined(this.m_npcs) {
      let inherited = this.m_npcs.DeleteInheritedForTests();
      if inherited > 0 {
        TandemNative.Log(s"test reset: \(inherited) NPC(s) taken over from other players deleted");
      }
    }
    if IsDefined(this.m_presence) && IsDefined(this.m_presence.Hud()) {
      this.m_presence.Hud().ResayForTests();
    }
    if IsDefined(this.m_presence) {
      this.m_presence.ResayForTests();
    }
    let story = TandemStorySystem.Get(this.GetGameInstance());
    if IsDefined(story) && IsDefined(story.Scenes()) {
      story.Scenes().ResayForTests();
    }
    let shots = TandemShots.Of(this.GetGameInstance());
    if IsDefined(shots) {
      shots.ResayForTests();
    }
    let reactions = TandemReactionsSync.Of(this.GetGameInstance());
    if IsDefined(reactions) {
      reactions.ResayForTests();
    }
    // Puppets weighed as players again ("npc threats npc" of a failed one).
    this.m_threatsAsNpcs = false;
    let entities = GameInstance.GetDynamicEntitySystem();
    if IsDefined(this.m_time) {
      this.m_time.ResetTest();
    }
    if IsDefined(this.m_elsewhere) {
      this.m_elsewhere.Command("elsewhere test off");
    }
    if IsDefined(this.m_revive) {
      this.m_revive.Command("revive fresh");
    }
    // A test kind of busy or a test contest an earlier scenario set.
    if IsDefined(this.m_activities) {
      this.m_activities.ClearTest();
    }
    if IsDefined(this.m_vehicleProbe) {
      this.RunCommand("vehicle probe stop");
    }
    this.m_touchProbe = null;
    if IsDefined(this.m_vehicleChurn) {
      this.RunCommand("vehicle churn stop");
    }
    if this.m_askedWatched {
      this.WatchBodies(false);
    }
    for id in this.m_testNpcs {
      TandemEntities.Delete(id);
    }
    ArrayClear(this.m_testNpcs);
    ArrayClear(this.m_testHostile);
    ArrayClear(this.m_testPairNpc);
    ArrayClear(this.m_testPairBody);
    this.m_hostileLate = false;
    this.m_hostileUnaware = false;
    this.m_hostileStands = false;
    this.m_hostileReports = 0;
    for test in this.m_proxyTests {
      TandemEntities.Delete(test.id);
    }
    ArrayClear(this.m_proxyTests);
    if EntityID.IsDefined(this.m_rideNpc) {
      TandemEntities.Delete(this.m_rideNpc);
      this.m_rideNpc = EntityID.FromHash(0ul);
    }
    // "npc spawn" gangers and "npc hostile" NPCs.
    TandemEntities.DeleteTagged(n"Tandem.Test");
    this.m_recordOverride = "";
    this.m_puppetGroup = n"None";
    TandemNative.Log("test reset: test NPCs, worlds, abilities and revive state cleared");
  }

  // (test reset) car copies nobody drives any more: the parked ones and any
  // left by an earlier scenario's player (never one a leaving puppet's
  // removal still holds, nor one a puppet drives).
  public func ClearTestCars() -> Void {
    let entities = GameInstance.GetDynamicEntitySystem();
    let deleted = 0;
    for id in entities.GetTaggedIDs(n"Tandem.Vehicle") {
      let leaving = false;
      for gone in this.m_leaving {
        if gone.car == id {
          leaving = true;
        }
      }
      if this.CarOwner(id) == 0u && !leaving {
        TandemEntities.Delete(id);
        deleted += 1;
      }
    }
    ArrayClear(this.m_parked);
    ArrayClear(this.m_parkedOwner);
    ArrayClear(this.m_parkedOwners);
    this.m_rideCar = EntityID.FromHash(0ul);
    this.Leftovers().ClearTest();
    TandemNative.Log(s"test reset: \(deleted) car copies deleted");
  }

  private func CarOwner(id: EntityID) -> Uint32 {
    for puppet in this.m_puppets {
      if EntityID.IsDefined(puppet.car) && puppet.car == id {
        return puppet.player;
      }
    }
    return 0u;
  }

  // Whose car a copy is, driven or parked (0: ours, the world's, or no
  // one's: its owner left).
  public func CopyOwner(id: EntityID) -> Uint32 {
    let owner = this.CarOwner(id);
    if owner != 0u {
      return owner;
    }
    let i = 0;
    while i < ArraySize(this.m_parked) {
      if this.m_parked[i] == id && i < ArraySize(this.m_parkedOwner) {
        return this.m_parkedOwner[i];
      }
      i += 1;
    }
    return 0u;
  }

  // A remote player is at the wheel of this car here (Summons.reds: a
  // partner drives a summoned car by its owner's word).
  public func PartnerAtWheel(id: EntityID) -> Bool {
    return this.DrivenByOther(id, 0u);
  }

  // Our garage's summoned car (Summons.reds): the car of our own a partner
  // may drive while we are away from it (FollowLentCars), as the last one
  // our V drove is, while our V sits in no car.
  public func NoteOwnCar(id: EntityID) -> Void {
    let game = this.GetGameInstance();
    let player = GetPlayer(game);
    let car: wref<VehicleObject>;
    if IsDefined(player) && !VehicleComponent.GetVehicle(game, player, car) {
      this.m_ownCar = id;
    }
  }

  // A copy of `owner`'s car made for its summoned car (Summons.reds): a
  // parked copy of theirs, as one they left (their Seat takes it again).
  public func ParkCopy(id: EntityID, owner: Uint32) -> Void {
    ArrayPush(this.m_parked, id);
    ArrayPush(this.m_parkedOwner, owner);
    ArrayPush(this.m_parkedOwners, owner);
  }

  // A remote player's puppet sits in this car here.
  public func SeatedInBy(id: EntityID) -> Bool {
    for puppet in this.m_puppets {
      if EntityID.IsDefined(puppet.seatedIn) && puppet.seatedIn == id {
        return true;
      }
    }
    return false;
  }

  // What keeps an old copy (empty: nothing): its owner's car here, someone
  // seated in it, a leaving puppet's removal, our V in it (Summons.reds:
  // RemoveOldCopy, the sweep's log and test query summons oldwhy).
  public func OldCopyHeld(id: EntityID) -> String {
    let game = this.GetGameInstance();
    if !EntityID.IsDefined(id) {
      return "no entity";
    }
    if this.CarOwner(id) != 0u {
      return s"player \(this.CarOwner(id))'s car here";
    }
    if this.SeatedInBy(id) {
      return "a puppet seated in it";
    }
    for gone in this.m_leaving {
      if gone.car == id {
        return "a leaving player's car";
      }
    }
    let player = GetPlayer(game);
    let car = TandemTraffic.Body(game, id);
    if IsDefined(car) && VehicleComponent.IsVehicleOccupied(game, car) {
      return "occupied (the vehicle's own count)";
    }
    if IsDefined(player) && IsDefined(car) && VehicleComponent.IsMountedToProvidedVehicle(game, player.GetEntityID(), car) {
      return "our V in it";
    }
    return "";
  }

  // A partner's old summoned car (Summons.reds Sweep): deleted when it is no
  // one's car here (no puppet drives it, no leaving puppet's removal holds
  // it), nobody sits in it, and our V is not in it; out of the parked list.
  // Its caller has seen it free of anyone for TandemSummons.FreeSeconds (a
  // copy freed 0.3 s after an unmount froze the game: engine/vehicles.md
  // §13.101). False: kept.
  public func RemoveOldCopy(id: EntityID) -> Bool {
    if NotEquals(this.OldCopyHeld(id), "") {
      return false;
    }
    let i = ArrayFindFirst(this.m_parked, id);
    if i >= 0 {
      ArrayErase(this.m_parked, i);
      if i < ArraySize(this.m_parkedOwner) {
        ArrayErase(this.m_parkedOwner, i);
      }
      if i < ArraySize(this.m_parkedOwners) {
        ArrayErase(this.m_parkedOwners, i);
      }
    }
    TandemEntities.Delete(id);
    return true;
  }

  // The parked copy of `owner`'s car of that record nearest to `near` (30 m
  // at most), out of the parked list: its owner gets back in (Reseat).
  public func TakeParkedCopy(owner: Uint32, record: TweakDBID, near: Vector4) -> EntityID {
    let none = EntityID.FromHash(0ul);
    let car = this.ParkedCopyOf(owner, record, near);
    if !IsDefined(car) {
      return none;
    }
    let id = car.GetEntityID();
    let i = ArrayFindFirst(this.m_parked, id);
    if i < 0 {
      return none;
    }
    ArrayErase(this.m_parked, i);
    if i < ArraySize(this.m_parkedOwner) {
      ArrayErase(this.m_parkedOwner, i);
    }
    if i < ArraySize(this.m_parkedOwners) {
      ArrayErase(this.m_parkedOwners, i);
    }
    return id;
  }

  // A remote player other than `owner` is at the wheel of this car here.
  public func DrivenByOther(id: EntityID, owner: Uint32) -> Bool {
    for puppet in this.m_puppets {
      if puppet.player != owner && EntityID.IsDefined(id) && TandemSeats.WheelOf(puppet) == id {
        return true;
      }
    }
    return false;
  }

  // The parked copy of `owner`'s car of that record nearest to `near` (30 m
  // at most): the one a partner sat in, in its own game.
  public func ParkedCopyOf(owner: Uint32, record: TweakDBID, near: Vector4) -> ref<GameObject> {
    let entities = GameInstance.GetDynamicEntitySystem();
    let best: ref<GameObject>;
    let bestDistance = 30.0;
    let i = 0;
    while i < ArraySize(this.m_parked) && i < ArraySize(this.m_parkedOwner) {
      if this.m_parkedOwner[i] == owner {
        let car = entities.GetEntity(this.m_parked[i]) as VehicleObject;
        if IsDefined(car) && car.GetRecordID() == record {
          let distance = Vector4.Distance(car.GetWorldPosition(), near);
          if distance < bestDistance {
            best = car;
            bestDistance = distance;
          }
        }
      }
      i += 1;
    }
    return best;
  }

  // Our V at the wheel of a partner's car (its copy here), once per car: by
  // its owner's word (tandem.ini lend there: crew, only with them aboard,
  // never; a car whose owner left is no one's). Allowed: our game drives it
  // and says where it is, as for our own (SampleLocal), and every other game
  // moves its own copy, the owner's game its real car (FollowLentCars).
  // Refused: out of the seat where the car stands.
  private func CheckWheel() -> Void {
    let game = this.GetGameInstance();
    let player = GetPlayer(game);
    let none = EntityID.FromHash(0ul);
    if !IsDefined(player) || this.m_you == 0u {
      return;
    }
    let car: wref<VehicleObject>;
    let at = none;
    if VehicleComponent.GetVehicle(game, player, car) && IsDefined(car) && VehicleComponent.IsDriver(game, player) {
      at = car.GetEntityID();
    }
    let owner = EntityID.IsDefined(at) ? this.CopyOwner(at) : 0u;
    if owner == 0u {
      if EntityID.IsDefined(this.m_wheel) {
        TandemNative.Log("garage: our V left a partner's wheel");
      }
      this.m_wheel = none;
      if !EntityID.IsDefined(at) {
        this.m_wheelRefused = none;
      }
      return;
    }
    if at == this.m_wheel || at == this.m_wheelRefused {
      return;
    }
    let name = this.NameOf(owner);
    let aboard = TandemRemoteView.Seated(owner) && TandemNative.RemoteSeatOwner(owner) == owner;
    let present = this.HasPuppet(owner);
    let lend = TandemProgress.CarLendOf(owner);
    let storys = TandemPillion.StoryWheel(game, car, n"seat_front_left");
    if storys || !TandemProgress.MayDrive(lend, aboard, present) {
      this.m_wheelRefused = at;
      let slot = n"None";
      VehicleComponent.GetMountedSlotName(game, player, slot);
      TandemVehicles.Unseat(game, player, at, slot);
      TandemCoop.Notice(game, storys ? "Seats-StoryDrives" : !present ? "Garage-LendLeft" : lend == 1 ? "Garage-LendAboard" : "Garage-LendKept", name);
      TandemNative.Log(s"garage: \(name)'s car refused (the story's \(storys), lend \(lend), owner aboard \(aboard), in the session \(present)): our V out of the seat");
      return;
    }
    this.m_wheel = at;
    TandemNative.Log(s"garage: our V takes \(name)'s wheel (lend \(lend), owner aboard \(aboard)): our game drives it now");
  }

  // Our own word on a partner at our car's wheel (our game's check of what
  // theirs checked: a word changed in between is refused here too).
  private func LendsTo(driver: Uint32, car: EntityID) -> Bool {
    let game = this.GetGameInstance();
    let ours: wref<VehicleObject>;
    let aboard = VehicleComponent.GetVehicle(game, GetPlayer(game), ours) && IsDefined(ours) && ours.GetEntityID() == car;
    return TandemProgress.MayDrive(TandemProgress.OwnLend(), aboard, true);
  }

  // Cars a partner drives that are not their own (garage.md): moved to where
  // the driver's game says, here as everywhere: our copy of a third
  // player's car, or our own real car, which our game no longer drives.
  private func FollowLentCars() -> Void {
    let game = this.GetGameInstance();
    for puppet in this.m_puppets {
      let wheel = TandemSeats.WheelOf(puppet);
      if EntityID.IsDefined(wheel) {
        let owner = TandemNative.RemoteSeatOwner(puppet.player);
        if owner != puppet.player && owner != 0u {
          let allowed = owner != this.m_you || this.LendsTo(puppet.player, wheel);
          if !allowed {
            if !ArrayContains(this.m_refusedDrivers, puppet.player) {
              ArrayPush(this.m_refusedDrivers, puppet.player);
              TandemNative.Log(s"garage: \(this.NameOf(puppet.player)) at our car's wheel against our word (lend \(TandemProgress.OwnLend())): not followed");
            }
          } else {
            let car = GameInstance.FindEntityByID(game, wheel) as GameObject;
            if IsDefined(car) && !TandemSeats.WeDrive(game, puppet, car) {
              TandemVehicles.Follow(game, car, puppet.player);
            }
          }
        }
      }
    }
  }

  private func NameOf(player: Uint32) -> String {
    let name = TandemNative.PlayerName(player);
    return StrLen(name) > 0 ? name : s"player \(player)";
  }

  // tools/game.sh cmd garage: who lends what (the rest is Garage.reds').
  public func LogLends() -> Void {
    let words = ["crew", "owner", "never"];
    let own = TandemProgress.OwnLend();
    let line = s"garage: our cars lent to \(words[Clamp(own, 0, 2)])";
    for puppet in this.m_puppets {
      let lend = TandemProgress.CarLendOf(puppet.player);
      line += s"; \(this.NameOf(puppet.player)): \(words[Clamp(lend, 0, 2)])";
    }
    let wheel = EntityID.IsDefined(this.m_wheel) ? s", at the wheel of player \(this.CopyOwner(this.m_wheel))'s car" : "";
    TandemNative.Log(s"\(line)\(wheel), \(ArraySize(this.m_parked)) parked copies");
  }

  // For Radio.reds: whose copy a car is (0: ours or the world's), and every car
  // copy we made (driven or parked).
  public func CarOwnerOf(id: EntityID) -> Uint32 {
    return this.CarOwner(id);
  }

  // Whose car a copy is, driven or parked (0: ours, the world's, no one's).
  public func CopyOwnerOf(id: EntityID) -> Uint32 {
    return this.CopyOwner(id);
  }

  // The copy of the vehicle a remote player is in (none: no copy here).
  public func CarOf(player: Uint32) -> EntityID {
    for puppet in this.m_puppets {
      if puppet.player == player {
        return puppet.car;
      }
    }
    let none = EntityID.FromHash(0ul);
    return none;
  }

  // The vehicle a remote player's puppet sits in here (none: on foot, or no
  // seat for it here): their own car's copy, a third player's, or ours.
  public func SeatedIn(player: Uint32) -> EntityID {
    for puppet in this.m_puppets {
      if puppet.player == player && EntityID.IsDefined(puppet.seatedIn) {
        return puppet.seatedIn;
      }
    }
    let none = EntityID.FromHash(0ul);
    return none;
  }

  // Whose car a copy is, driven or parked (0: ours or the world's).
  public func LastCarOwnerOf(id: EntityID) -> Uint32 {
    let owner = this.CarOwner(id);
    if owner != 0u {
      return owner;
    }
    for leaving in this.m_leaving {
      if EntityID.IsDefined(leaving.car) && leaving.car == id && !leaving.ended {
        return leaving.player;
      }
    }
    let i = ArrayFindFirst(this.m_parked, id);
    return i >= 0 && i < ArraySize(this.m_parkedOwners) ? this.m_parkedOwners[i] : 0u;
  }

  // The copy of a player's car here: the one it drives, else the last it
  // left parked (none: no copy).
  public func LastCarOf(player: Uint32) -> EntityID {
    let car = this.CarOf(player);
    if EntityID.IsDefined(car) {
      return car;
    }
    for leaving in this.m_leaving {
      if leaving.player == player && EntityID.IsDefined(leaving.car) && !leaving.ended {
        car = leaving.car;
      }
    }
    if EntityID.IsDefined(car) {
      return car;
    }
    let i = ArraySize(this.m_parked) - 1;
    while i >= 0 {
      if i < ArraySize(this.m_parkedOwners) && this.m_parkedOwners[i] == player {
        return this.m_parked[i];
      }
      i -= 1;
    }
    return car;
  }

  public func CarCopies() -> array<EntityID> {
    let copies: array<EntityID>;
    for puppet in this.m_puppets {
      if EntityID.IsDefined(puppet.car) {
        ArrayPush(copies, puppet.car);
      }
    }
    for car in this.m_parked {
      ArrayPush(copies, car);
    }
    return copies;
  }

  // What our V holds, every frame (two slot reads), sent when it changes.
  private func SendHeld() -> Void {
    let player = GetPlayer(this.GetGameInstance());
    if !IsDefined(player) {
      return;
    }
    let right = TandemWeapons.Held(player, t"AttachmentSlots.WeaponRight");
    let left = TandemWeapons.Held(player, t"AttachmentSlots.WeaponLeft");
    if this.m_sentHeld && right == this.m_sentRight && left == this.m_sentLeft {
      return;
    }
    TandemNative.SendHeld(right, left, TandemMods.ItemHint(right), TandemMods.ItemHint(left));
    TandemNative.PoseLauncher(!TDBID.IsValid(right) && TandemArms.IsLauncher(left));
    this.m_sentRight = right;
    this.m_sentLeft = left;
    this.m_sentHeld = true;
  }

  // Our look, to the others: once, then whenever the clothes shown change
  // (checked every 2 s).
  private func SendAppearance() -> Void {
    if this.m_sentAppearance && this.Now() - this.m_lastAppearanceCheck < 2.0 {
      return;
    }
    this.m_lastAppearanceCheck = this.Now();
    let game = this.GetGameInstance();
    this.FollowNudity(TandemOutfit.Nudity(game));
    let player = GetPlayer(game);
    if !IsDefined(player) {
      return;
    }
    let shown = TandemOutfit.Shown(player);
    // The arms of the arm cyberware it wears (a ripperdoc's change): its
    // puppet built again with them on the others' games (RelookStep).
    let arms = TandemArms.Ours(player);
    let style = TandemArms.Style(game);
    if this.m_sentAppearance && TandemOutfit.Same(shown, this.m_sentItems) && Equals(arms, this.m_sentArms) && Equals(style, this.m_sentStyle) {
      return;
    }
    let male = Equals(player.GetResolvedGenderName(), n"Male");
    // The voice tone apart from the body: the creation state's brain gender,
    // which the game keeps in play (the mirror reads it, final.reds 378326).
    let state = GameInstance.GetCharacterCustomizationSystem(game).GetState();
    let voiceMale = IsDefined(state) ? state.IsBrainGenderMale() : male;
    let keys = TandemNative.SubmitAppearance(state, male, voiceMale, arms, TandemArms.Element(player), TandemArmColours.Ours(game, false), TandemArmColours.Ours(game, true), shown, TandemMods.ItemHints(shown));
    this.m_sentItems = shown;
    this.m_sentArms = arms;
    this.m_sentStyle = style;
    this.m_sentAppearance = true;
    TandemNative.Log(s"our look sent: \(keys) keys, \(ArraySize(shown)) clothes, arms \(arms), voice \(voiceMale ? "male" : "female")");
  }

  // Our nudity setting changed in play: every partner dressed again by it
  // (TandemOutfit.Modest), as at a change of their clothes.
  private func FollowNudity(nudity: Int32) -> Void {
    if this.m_nudity == nudity {
      return;
    }
    if this.m_nudity != 0 {
      TandemNative.Log(s"nudity setting now \(nudity == 1 ? "shown" : "hidden"): \(ArraySize(this.m_puppets)) partner(s) dressed by it");
      for puppet in this.m_puppets {
        if puppet.dressed && puppet.appearanceChanges > 0 {
          this.Redress(puppet);
        }
      }
    }
    this.m_nudity = nudity;
  }

  private func SampleLocal() -> Void {
    let game = this.GetGameInstance();
    let player = GetPlayer(game);
    if !IsDefined(player) {
      return;
    }
    // Real time, not the world's: under our own slow motion (Time.reds) the
    // world's clock runs slower, and states (host-clock stamped) would thin
    // out and carry a velocity too high.
    // Exact: a float clock past 65 536 s moves by 1/128 s, and the
    // velocity below came out 12 % off every other state (time.md).
    let now = TandemClock.RealSeconds(game);
    let dt = this.m_haveLast ? TandemClock.Between(this.m_lastSampleTime, now) : 0.0;
    // 30 states a second.
    if this.m_haveLast && dt < 0.0333 {
      return;
    }

    let position = player.GetWorldPosition();
    let velocity = Vector4(0.0, 0.0, 0.0, 0.0);
    if this.m_haveLast && dt > 0.0 {
      velocity.X = (position.X - this.m_lastPosition.X) / dt;
      velocity.Y = (position.Y - this.m_lastPosition.Y) / dt;
      velocity.Z = (position.Z - this.m_lastPosition.Z) / dt;
    }
    this.m_lastPosition = position;
    this.m_lastSampleTime = now;
    this.m_haveLast = true;

    let psm = GameInstance.GetBlackboardSystem(game).GetLocalInstanced(player.GetEntityID(), GetAllBlackboardDefs().PlayerStateMachine);
    let locomotion = IsDefined(psm) ? psm.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Locomotion) : 0;

    // In another world away from its body (Elsewhere.reds): the body, as it
    // was, is what the others see (standing still where it was left).
    let orientation = player.GetWorldOrientation();
    let flags = TandemMovement.Flags(psm);
    if IsDefined(this.m_elsewhere) {
      let vehicle: wref<VehicleObject>;
      let mounted = VehicleComponent.GetVehicle(game, player, vehicle) && IsDefined(vehicle);
      let body = this.m_elsewhere.Sample(position, orientation, mounted);
      if body.held {
        position = Vector4(body.x, body.y, body.z, 1.0);
        orientation.i = body.i;
        orientation.j = body.j;
        orientation.k = body.k;
        orientation.r = body.r;
        velocity = Vector4(0.0, 0.0, 0.0, 0.0);
        flags = 0;
      }
    }

    // How we move beyond walking (Movement.reds): the puppet's placement.
    TandemNative.SendLocalState(position, orientation, velocity, locomotion, flags);

    // Driving our own car, or riding a vehicle our game moves for us (an
    // AI, a scene: Transit.reds): its transform, for the copies elsewhere.
    // Also a partner's car our V is at the wheel of (CheckWheel), and our
    // own car while we ride in it with nobody at its wheel (a partner drove
    // it: where it stopped is where it is, for everyone).
    let car: wref<VehicleObject>;
    let remote = TandemRemoteView.OurOwnCar(game);
    if IsDefined(remote) && !VehicleComponent.GetVehicle(game, player, car) {
      // Our own car driven remotely: its transform, as when we drive it.
      TandemNative.SendVehicle(remote.GetWorldPosition(), remote.GetWorldOrientation(), TandemClock.RealVelocity(game, remote.GetLinearVelocity()));
    } else if VehicleComponent.GetVehicle(game, player, car) && IsDefined(car) {
      let id = car.GetEntityID();
      let own = this.CopyOwner(id) == 0u;
      let driving = VehicleComponent.IsDriver(game, player);
      if own && driving {
        this.m_ownCar = id;
      }
      if (own && (driving || IsDefined(TandemTransit.Carried(game, this))))
        || (driving && EntityID.IsDefined(this.m_wheel) && id == this.m_wheel)
        || (!driving && EntityID.IsDefined(this.m_ownCar) && id == this.m_ownCar && !this.DrivenByOther(id, 0u) && !this.RolledByWord(id)) {
        TandemNative.SendVehicle(car.GetWorldPosition(), car.GetWorldOrientation(), TandemClock.RealVelocity(game, car.GetLinearVelocity()));
      }
    }
  }

  // A car rolling on by a player's word (TandemWheelsSync.RollsByWord):
  // that stream alone moves it.
  public func RolledByWord(id: EntityID) -> Bool {
    let wheels = this.Wheels();
    return IsDefined(wheels) && wheels.RollsByWord(id);
  }

  // ---- the others ----

  // A lost line waited for: said as it begins and every 10 s, with what is
  // left; the wait over, the leave steps say the rest (Saves.reds).
  private func SayWaiting() -> Void {
    let left = TandemNative.WaitingLeft();
    if left <= 0.0 {
      if this.m_waited && this.m_you == 0u && TandemNative.You() == 0u {
        this.m_waited = false;
        TandemNative.Log("session: waited for the host in vain: home");
      }
      return;
    }
    if this.m_you != 0u {
      return;
    }
    if !this.m_waited || this.m_waitSaidAt - left >= 10.0 {
      this.m_waited = true;
      this.m_waitSaidAt = left;
      TandemCoop.Notice(this.GetGameInstance(), this.ReviveDown() ? "Session-WaitingDown" : "Session-Waiting", TandemNative.WaitingFor(), IntToString(CeilF(left)));
    }
  }

  private func HandleEvents() -> Void {
    this.SayWaiting();
    for event in TandemNative.TakeEvents() {
      switch event.kind {
        case 1:
          this.AwaitBody(event.player, event.name, event.body);
          // Those already there when we came in are not news, nor a
          // host's guests told again after its load (session_rules.hpp).
          if TandemSessionRules.JoinNews(this.m_you, TandemNative.IsHost(), this.Now(), this.m_sessionAt) {
            TandemCoop.Notice(this.GetGameInstance(), "Session-PlayerJoined", event.name);
          }
          break;
        case 2:
          this.NoticeLeft(event.player);
          this.NoticeAwayLeft(event.player);
          this.ForgetPlayer(event.player);
          break;
        case 7:
          // Away: its body goes as at a leave, its place is kept. (Lost
          // while a save loaded: heard again with the session, said once.)
          if !this.PlayerAway(event.player) {
            TandemCoop.Notice(this.GetGameInstance(), "Session-PlayerAway", event.name);
            let away = new TandemJoin();
            away.player = event.player;
            away.name = event.name;
            away.body = event.body;
            ArrayPush(this.m_away, away);
          }
          this.ForgetPlayer(event.player);
          break;
        case 8:
          // Back under the same id: its body comes again as at a join.
          TandemCoop.Notice(this.GetGameInstance(), "Session-PlayerBack", event.name);
          this.ForgetAway(event.player);
          this.AwaitBody(event.player, event.name, event.body);
          break;
        case 4:
          this.m_you = event.player;
          TandemSessionRules.NoteEnd("");
          if IsDefined(this.m_revive) {
            this.m_revive.InSession();
          }
          // What each says once a session, said again in this one.
          if IsDefined(this.m_npcs) {
            this.m_npcs.SessionStarted();
          }
          if IsDefined(this.m_time) {
            this.m_time.SessionStarted();
          }
          this.m_sessionAt = this.Now();
          this.m_codeShown = "";
          this.m_relayShown = "";
          // A join chosen in the co-op menu: our V goes beside the host first
          // (Travel.reds), and that arrival says we joined.
          let status = TandemNative.SessionStatus();
          let host = status.host;
          if this.m_waited {
            // Back after a lost line, where our V stands.
            this.m_waited = false;
            TandemNative.Log("session: back by itself, in place");
            TandemCoop.Notice(this.GetGameInstance(), "Session-BackWith", TandemNative.WaitingFor());
          } else if !TandemNative.IsHost() && TandemNative.TakeArrival() && IsDefined(this.m_travel) && host != 0u && host != event.player {
            this.m_travel.ArriveBeside(host);
          } else {
            TandemCoop.NoticeInSession(this.GetGameInstance());
          }
          break;
        case 3:
          TandemNative.Log(s"session ended: \(event.name)");
          if this.m_you != 0u {
            TandemSessionRules.NoteEnd(event.name);
          }
          // A lost line is waited for in place (session.md, "Coming back by
          // itself"): people and partners go as at any end, the host's
          // devices and weather stay as they are.
          let waiting = TandemNative.Waiting();
          if waiting && this.m_you != 0u {
            this.m_waitSaidAt = -1.0;
          } else if this.m_you != 0u {
            TandemText.NoticeReason(this.GetGameInstance(), "Session-Ended", event.name);
          }
          this.m_you = 0u;
          ArrayClear(this.m_away);
          // Nor a body of theirs still to be made: nobody's now.
          ArrayClear(this.m_joins);
          ArrayClear(this.m_rebuild);
          // Guest: the devices the session changed, back as our own save
          // had them (Devices.reds); the world stays.
          let ended = TandemDevices.Get(this.GetGameInstance());
          if IsDefined(ended) && !waiting {
            ended.End(true);
          }
          if IsDefined(this.m_time) {
            this.m_time.End();
          }
          // Our weather is the game's again (the clock waits: the host may
          // be back in a moment).
          if IsDefined(this.m_world) && !waiting {
            this.m_world.End(false);
          }
          // Seated in a partner's scene ride: out, while the copy is still
          // where it was.
          if IsDefined(this.m_transit) {
            this.m_transit.LeaveRide();
            this.m_transit.End();
          }
          this.RemoveAllPuppets();
          this.ForgetCarOwners();
          this.EndStreet();
          if IsDefined(this.m_npcs) {
            this.m_npcs.End();
          }
          if IsDefined(this.m_stealth) {
            this.m_stealth.End();
          }
          if IsDefined(this.m_revive) {
            this.m_revive.SessionEnded(event.name);
          }
          if IsDefined(this.m_elsewhere) {
            this.m_elsewhere.End();
          }
          if IsDefined(this.m_visibility) {
            this.m_visibility.End();
          }
          if IsDefined(this.m_presence) {
            this.m_presence.End();
          }
          ArrayClear(this.m_standInPlayers);
          ArrayClear(this.m_johnnyPlayers);
          ArrayClear(this.m_missingPlayers);
          ArrayClear(this.m_missingSince);
          break;
        case 5:
          // Something serious, said once (the plugin keeps it rare).
          TandemText.NoticeReason(this.GetGameInstance(), "", event.name);
          break;
        case 6:
          // Another player has our name: the host shows us as "V (2)".
          let asked = TandemNative.Setting("name");
          TandemCoop.Notice(this.GetGameInstance(), "Session-Renamed", asked, event.name);
          break;
        default:
          break;
      }
    }
  }

  // ---- co-op campaigns (docs/architecture/coop-menu.md, "Campaigns") ----

  // Feedback while a join the co-op menu chose has not been welcomed yet
  // (TandemNative.Arriving), and for a host that could not open: in words,
  // once each. A refusal (another version, the session full, a wrong code)
  // gives up at once; anything else after a minute of the world's time.
  // Given up, the player is out of the session in its own world.
  private func WatchJoin() -> Void {
    let status = TandemNative.SessionStatus();
    let watch = TandemSessionRules.WatchJoin(status.role, status.state, TandemNative.Arriving(), this.m_hostFailSaid, status.detail, this.m_joinSaid, this.WorldNow() - this.m_attachedAt);
    if (watch & 1) != 0 {
      this.m_hostFailSaid = true;
      TandemNative.Log(s"session: could not host: \(status.detail)");
      TandemText.NoticeReason(this.GetGameInstance(), "Session-HostFailed", status.detail);
    }
    if (watch & 30) == 0 {
      return;
    }
    let target = StrLen(status.joinCode) > 0 ? TandemText.F("Status-CodeTarget", status.joinCode) : s"\(status.address):\(status.port)";
    let english = StrLen(status.joinCode) > 0 ? TandemText.FE(true, "Status-CodeTarget", status.joinCode) : target;
    if StrLen(status.hostId) > 0 {
      // A recent host joined by its ID: its name.
      target = TandemCoop.NameOfHostId(status.hostId);
      english = target;
    }
    // (sessionrules::WatchJoin: 2 the plugin stopped trying, or a refusal
    // no retry changes; 4 a retry said once per reason, 8 that reason
    // noted; 16 a minute with no answer.)
    if (watch & 8) != 0 {
      this.m_joinSaid = status.detail;
    }
    if (watch & 2) != 0 {
      this.GiveUpJoin(target, english, TandemText.Reason(status.detail), status.detail);
      return;
    }
    if (watch & 4) != 0 {
      TandemText.Say(this.GetGameInstance(), SimpleMessageType.Neutral, 5.0, "Session-JoinRetrying", TandemText.F("Session-JoinRetrying", target, TandemText.Reason(status.detail)), TandemText.FE(true, "Session-JoinRetrying", english, status.detail));
    }
    if (watch & 16) != 0 {
      this.GiveUpJoin(target, english, TandemText.Get("Reason-NoAnswer"), TandemText.English("Reason-NoAnswer"));
    }
  }

  // A reason no retry changes: the host refused us (another version of
  // tandem, the session full, a game without Phantom Liberty), or the relay
  // knows no session by that code.
  public static func JoinRefused(detail: String) -> Bool {
    return TandemSessionRules.JoinRefused(detail);
  }

  private func GiveUpJoin(target: String, english: String, reason: String, reasonEnglish: String) -> Void {
    TandemNative.Log(s"join: given up on \(english): \(reasonEnglish)");
    this.EndSession(true);
    TandemNative.Leave();
    TandemText.Say(this.GetGameInstance(), SimpleMessageType.Neutral, 8.0, "Session-JoinGaveUp", TandemText.F("Session-JoinGaveUp", target, reason), TandemText.FE(true, "Session-JoinGaveUp", english, reasonEnglish));
  }

  // Host: the join code on screen as soon as the relay gives it, and again
  // when it changes (New join code); it stays in the pause menu (its panel,
  // Invite). Without a code, the relay's problem once, in words.
  private func ShowCode() -> Void {
    if this.m_you == 0u {
      return;
    }
    let code = TandemNative.RelayCode();
    let relay = TandemNative.RelayStatus();
    let notice = TandemSessionRules.CodeNotice(this.m_you, TandemNative.IsHost(), code, this.m_codeShown, relay, this.m_relayShown);
    if notice == 1 {
      // Copied for the player who just chose to host (never when a co-op
      // campaign opens on its own), and said once it is known.
      if this.m_copyCode {
        this.m_copyCode = false;
        this.m_copyUntil = this.Now() + 2.0;
        TandemNative.CopyCode(code);
      }
      if this.Now() < this.m_copyUntil && TandemNative.CodeCopied() < 0 {
        return;
      }
      let copied = this.m_copyUntil > 0.0 && TandemNative.CodeCopied() == 1;
      this.m_copyUntil = 0.0;
      this.m_codeShown = code;
      TandemText.NoticeAs(this.GetGameInstance(), SimpleMessageType.Neutral, 12.0, copied ? "Session-CodeCopied" : "Session-Code", code);
    } else if notice == 2 {
      this.m_relayShown = relay;
      TandemText.NoticeReason(this.GetGameInstance(), "Session-NoCode", relay);
    }
  }

  // ---- consistency (docs/architecture/consistency.md, Consistency) ----

  // Our puppets against the session's players: a puppet whose player is no
  // longer in the session goes; a player in it with no puppet (none on its
  // way) gets one, but one away: its place kept, its body gone (session.md).
  // Each waits 2 s first, in case the event is on its way.
  private func CheckPuppets() -> Void {
    let now = this.Now();
    if now - this.m_lastPuppetCheck < 1.0 {
      return;
    }
    this.m_lastPuppetCheck = now;
    let orphans: array<Uint32>;
    for puppet in this.m_puppets {
      if TandemSync.InSession(puppet.player) {
        puppet.orphanSince = 0.0;
      } else if puppet.orphanSince <= 0.0 {
        puppet.orphanSince = now;
      } else if now - puppet.orphanSince >= 2.0 {
        ArrayPush(orphans, puppet.player);
      }
    }
    for player in orphans {
      TandemNative.Log(s"consistency: puppet of player \(player) has no player in the session, removed");
      this.RemovePuppet(player);
      this.LetGoCars(player);
    }
    let missing: array<Uint32>;
    let since: array<Float>;
    for info in TandemSync.Players() {
      if info.player != this.m_you && !this.HasPuppet(info.player) && !this.JoinPending(info.player) && !this.PlayerAway(info.player) {
        let first = now;
        let i = 0;
        while i < ArraySize(this.m_missingPlayers) {
          if this.m_missingPlayers[i] == info.player {
            first = this.m_missingSince[i];
          }
          i += 1;
        }
        if now - first >= 2.0 {
          TandemNative.Log(s"consistency: player \(info.player) in the session had no puppet, spawning one");
          let join = new TandemJoin();
          join.player = info.player;
          join.name = info.name;
          join.body = info.body;
          ArrayPush(this.m_joins, join);
        } else {
          ArrayPush(missing, info.player);
          ArrayPush(since, first);
        }
      }
    }
    this.m_missingPlayers = missing;
    this.m_missingSince = since;
  }

  private func HasPuppet(player: Uint32) -> Bool {
    for puppet in this.m_puppets {
      if puppet.player == player {
        return true;
      }
    }
    return false;
  }

  private func PlayerAway(player: Uint32) -> Bool {
    for away in this.m_away {
      if away.player == player {
        return true;
      }
    }
    return false;
  }

  private func JoinPending(player: Uint32) -> Bool {
    for join in this.m_joins {
      if join.player == player {
        return true;
      }
    }
    return false;
  }

  // A player's body to be made, once: one that came (back) while a save
  // loaded is told by its own word and with the session told again.
  private func AwaitBody(player: Uint32, name: String, body: Int32) -> Void {
    if this.JoinPending(player) {
      return;
    }
    let join = new TandemJoin();
    join.player = player;
    join.name = name;
    join.body = body;
    ArrayPush(this.m_joins, join);
  }

  // Joins wait for V's bodies (their donors are captured in the first second).
  private func SpawnJoined() -> Void {
    if ArraySize(this.m_joins) == 0 || !IsDefined(this.m_bodies) || !this.m_bodies.Ready() {
      return;
    }
    for join in this.m_joins {
      this.SpawnPuppet(join.player, join.name, join.body);
    }
    ArrayClear(this.m_joins);
  }

  private func SpawnPuppet(player: Uint32, name: String, body: Int32) -> Void {
    // A body built again (a stand-in, their V back) while its player drives
    // keeps the copy of their car: parking it and spawning another put two
    // cars in one place (2026-11-19, vanish-drive: the game stopped right
    // after). The new body is seated in it as soon as it is dressed.
    let none = EntityID.FromHash(0ul);
    let keptCar = EntityID.FromHash(0ul);
    let keptRecord = TDBID.None();
    for old in this.m_puppets {
      if old.player == player && EntityID.IsDefined(old.car) && TandemNative.RemoteSeatOwner(player) == player
        && TDBID.IsValid(TandemNative.RemoteSeatVehicle(player)) {
        keptCar = old.car;
        keptRecord = old.carRecord;
        old.car = none;
      }
    }
    let before = ArraySize(this.m_puppets);
    this.RemovePuppet(player);
    let again = ArraySize(this.m_puppets) < before;
    let game = this.GetGameInstance();
    // So did the wait for its clothes (Dressing.reds).
    TandemVisibility.Show(game, player, n"undressed", 0.0);
    // An arrival's hide belonged to the old body (its fade-in time with it).
    TandemVisibility.Show(game, player, n"arrival", 0.0);
    // So did its wait for a pose of the seat (TandemSeats.HideLate): the new
    // body has none, and nothing else would show it.
    TandemVisibility.Show(game, player, n"latepose", 0.0);
    let local = GetPlayer(game);
    if !IsDefined(local) {
      return;
    }

    // Where the network says they are, else beside us until their first state.
    let position = TandemNative.RemotePosition(player);
    if position.W == 0.0 {
      position = local.GetWorldPosition();
      position.X += 2.0;
    }
    position.W = 1.0;

    let spec = new DynamicEntitySpec();
    let record = Equals(this.m_recordOverride, "") ? TandemNative.PuppetRecord(body) : this.m_recordOverride;
    if ArrayContains(this.m_standInPlayers, player) && Equals(this.m_recordOverride, "") {
      record = body == 2 ? "Character.TandemStandInMa" : "Character.TandemStandInWa";
      // A whole body: not hidden for want of a look.
      TandemVisibility.Show(game, player, n"nolook", 0.3);
    }
    record = this.JohnnyOr(player, record);
    spec.recordID = TDBID.Create(record);
    if IsDefined(this.m_npcs) {
      this.m_npcs.WatchSpotRecord(spec.recordID);
    }
    spec.position = position;
    spec.orientation = local.GetWorldOrientation();
    spec.alwaysSpawned = true;
    spec.persistState = false;
    spec.persistSpawn = false;
    spec.spawnInView = true;
    spec.active = true;
    ArrayPush(spec.tags, n"Tandem.Puppet");

    let id = TandemEntities.Create(spec);
    if !EntityID.IsDefined(id) {
      TandemNative.Log(s"could not spawn a puppet for player \(player) (\(TandemNative.PuppetRecord(body)))");
      return;
    }

    let puppet = new TandemPuppet();
    puppet.player = player;
    puppet.name = name;
    puppet.id = id;
    puppet.record = record;
    puppet.body = body;
    // (In another by now: left alone until the new body is dressed, then
    // parked, TandemSeats.Reseat.)
    puppet.car = keptCar;
    puppet.carRecord = keptRecord;
    puppet.again = again;
    puppet.carOurs = GameInstance.GetDynamicEntitySystem().IsManaged(keptCar);
    if EntityID.IsDefined(keptCar) {
      TandemNative.Log(s"player \(player): the new body keeps the copy of their car");
    }
    ArrayPush(this.m_puppets, puppet);
    TandemNative.RegisterPuppet(player, id);
    TandemNative.Log(s"spawning \(name) (player \(player), \(record))");
    TandemMarkers.Show(game, player, name, id);
  }

  // A puppet's attitude group, once its body is in the world: its own
  // (Attitudes.reds), or the one "puppet group NAME" set (test).
  public func Group(puppet: ref<TandemPuppet>) -> Void {
    let body = GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id) as GameObject;
    if !IsDefined(this.m_attitudes) || !IsDefined(body) || !body.IsAttached() || !IsDefined(body.GetAttitudeAgent()) {
      return;
    }
    let wanted = IsNameValid(this.m_puppetGroup) ? this.m_puppetGroup : this.m_attitudes.Claim(puppet.player);
    puppet.group = this.m_attitudes.Put(body, wanted);
    puppet.grouped = true;
    TandemNative.Log(s"player \(puppet.player): puppet in the \(NameToString(puppet.group)) attitude group");
  }

  private func TickAttitudes() -> Void {
    if !IsDefined(this.m_attitudes) {
      return;
    }
    let bodies: array<ref<GameObject>>;
    // A puppet stays in the squad the engine puts it in: taken out (every
    // 2 s), no NPC of ours ever saw it again (TandemSquads, research §13.205).
    for puppet in this.m_puppets {
      let body = GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id) as GameObject;
      if IsDefined(body) {
        ArrayPush(bodies, body);
      }
    }
    // The NPCs that came since the last tick (taken off their queue with or
    // without puppets), then the 2 s scan.
    this.m_attitudes.Spawned(this.Now(), bodies);
    // (Our V drawn into a partner's fight is let go of as it calms, that partner
    // gone since; at once when the session is lost.)
    let anger = this.m_attitudes.Anger();
    if this.m_you == 0u {
      anger.End();
    }
    if ArraySize(this.m_puppets) > 0 || anger.DrewIn() {
      this.m_attitudes.Tick(this.Now(), bodies);
    }
    // The proxies, as their owners' NPCs see each V.
    this.m_attitudes.Mirror(this.Now(), this.NpcsSync(), this.m_you);
  }

  public func Attitudes() -> ref<TandemAttitudes> {
    return this.m_attitudes;
  }

  // (test, tools/game.sh cmd puppet attitude) each puppet's attitude group,
  // and how the NPCs around V see it next to how they see V (EAIAttitude:
  // 0 friendly, 1 neutral, 2 hostile), with the two group relations.
  public func ReportAttitudes() -> Void {
    let game = this.GetGameInstance();
    let player = GetPlayer(game);
    if ArraySize(this.m_puppets) == 0 || !IsDefined(player) {
      TandemNative.Log("puppet attitude: no puppet");
      return;
    }
    let system = GameInstance.GetAttitudeSystem(game);
    let vGroup = player.GetAttitudeAgent().GetAttitudeGroup();
    let npcs = player.GetNPCsAroundObject(60.0);
    for puppet in this.m_puppets {
      let body = GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id) as GameObject;
      if !IsDefined(body) || !IsDefined(body.GetAttitudeAgent()) {
        TandemNative.Log(s"puppet attitude: player \(puppet.player) has no body yet");
      } else {
        let group = body.GetAttitudeAgent().GetAttitudeGroup();
        let count = 0;
        let same = 0;
        let shown = 0;
        for npc in npcs {
          if this.PlayerOfPuppet(npc.GetEntityID()) == 0u && IsDefined(npc.GetAttitudeAgent()) {
            count += 1;
            let toV = GameObject.GetAttitudeBetween(npc, player);
            let toPuppet = GameObject.GetAttitudeBetween(npc, body);
            let npcGroup = npc.GetAttitudeAgent().GetAttitudeGroup();
            if Equals(toV, toPuppet) {
              same += 1;
            }
            if NotEquals(toV, toPuppet) || shown < 5 {
              shown += 1;
              TandemNative.Log(s"puppet attitude: npc \(EntityID.ToDebugStringDecimal(npc.GetEntityID())) (\(NameToString(npcGroup))) to V \(EnumInt(toV)), to player \(puppet.player) \(EnumInt(toPuppet)); group relations \(EnumInt(system.GetAttitudeRelation(npcGroup, vGroup)))/\(EnumInt(system.GetAttitudeRelation(npcGroup, group)))");
            }
          }
        }
        TandemNative.Log(s"puppet attitude: player \(puppet.player) in \(NameToString(group)) (V in \(NameToString(vGroup))), \(count) NPCs, \(same) see it as V, V to it \(EnumInt(GameObject.GetAttitudeBetween(player, body))), it to V \(EnumInt(GameObject.GetAttitudeBetween(body, player)))");
      }
    }
  }

  // What each puppet is made of, for the log (tools/game.sh cmd inspect).
  public func Inspect() -> Void {
    // The anim feature names a live NPC's state machine uses (the NPC V
    // looks at; a puppet's own are empty).
    let game = this.GetGameInstance();
    let target = GameInstance.GetTargetingSystem(game).GetLookAtObject(GetPlayer(game), false, false) as NPCPuppet;
    if IsDefined(target) {
      let states = target.FindComponentByType(n"NPCStatesComponent");
      if IsDefined(states) {
        let names = (states as NPCStatesComponent).TandemFeatureNames();
        TandemNative.Log(s"inspect: the NPC in view uses state features\(TandemBodies.Names(names))");
      }
    } else {
      TandemNative.Log("inspect: no NPC in view");
    }
    let entities = GameInstance.GetDynamicEntitySystem();
    for puppet in this.m_puppets {
      let entity = entities.GetEntity(puppet.id);
      if !IsDefined(entity) {
        TandemNative.Log(s"inspect player \(puppet.player): no entity");
      } else {
        let cutscene = Equals(entity.GetTemplatePath(), r"base\\characters\\entities\\player\\player_ma_tpp_cutscene.ent")
          || Equals(entity.GetTemplatePath(), r"base\\characters\\entities\\player\\player_wa_tpp_cutscene.ent");
        let meshes = 0;
        let enabled = 0;
        let names = "";
        for component in entity.GetComponents() {
          if StrContains(NameToString(component.GetClassName()), "Mesh") {
            meshes += 1;
            if component.IsEnabled() {
              enabled += 1;
            }
            names += s" \(NameToString(component.GetName()))\(component.IsEnabled() ? "" : "(off)")";
          }
        }
        let position = entity.GetWorldPosition();
        let transactions = GameInstance.GetTransactionSystem(this.GetGameInstance());
        let slots = "";
        for slot in TandemOutfit.Slots() {
          let item = transactions.GetItemInSlot(entity as GameObject, slot);
          if IsDefined(item) {
            slots += s" \(TandemNames.Of(slot))=\(TandemNames.Of(ItemID.GetTDBID(item.GetItemID())))";
          }
        }
        let ps = (entity as GameObject).GetPS() as GamePuppetPS;
        TandemNative.Log(s"inspect player \(puppet.player): slots\(slots), tpp \(IsDefined(ps) && ps.GetTpp()), crouch \(IsDefined(ps) && ps.IsCrouch())");
        let components = entity.GetComponents();
        TandemNative.Log(s"inspect player \(puppet.player): cutscene template \(cutscene), at (\(position.X), \(position.Y), \(position.Z)), \(ArraySize(components)) components, \(meshes) meshes, \(enabled) on:\(names)");
      }
    }
  }

  // V's bodies have no meshes until a look is applied. For now every remote
  // V wears ours (the mock player has none to send): only a body of our
  // gender can wear it.
  public func Dress(puppet: ref<TandemPuppet>) -> Void {
    if !StrBeginsWith(puppet.record, "Character.TandemPuppet") || Equals(puppet.record, "Character.TandemPuppetTest") {
      puppet.dressed = true;
      return;
    }
    let entity = GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id);
    if !IsDefined(entity) {
      return;
    }
    let game = this.GetGameInstance();
    if puppet.seenAt == 0.0 {
      puppet.seenAt = this.Now();
    }
    // Third person first (as NCO found): items given before take FPP looks.
    TandemNative.MarkThirdPerson(entity);
    // The puppet's inventory takes a moment after it appears; the player's
    // look may take a moment too.
    let changes = TandemNative.RemoteAppearanceChanges(puppet.player);
    if this.Now() - puppet.seenAt < 0.5 || (changes == 0 && this.Now() - puppet.seenAt < 5.0) {
      return;
    }
    puppet.dressed = true;
    puppet.dressedAt = this.Now();
    if TandemNative.IsMirror() {
      TandemNative.MirrorPlayerTo(entity);
    }
    if changes > 0 {
      this.Redress(puppet);
      return;
    }
    // No look from them (an older peer): a whole body first (StandIn), then
    // our clothes if our body is theirs.
    if this.StandIn(puppet, entity, "no look received") < 0 {
      return;
    }
    let localMale = Equals(GetPlayer(game).GetResolvedGenderName(), n"Male");
    if Equals(localMale, puppet.body == 2) {
      puppet.worn = TandemOutfit.Shown(GetPlayer(game));
      let on = TandemOutfit.WearPreview(entity as GameObject, puppet.worn);
      TandemDressing.Begin(this, puppet, false);
      TandemNative.Log(s"player \(puppet.player): no look received, wearing our clothes (\(on))");
    }
  }

  public func IsStandInRecord(record: String) -> Bool {
    return StrBeginsWith(record, "Character.TandemStandIn");
  }

  // Playing as Johnny: his body, whole (no look of V's to wait for); else
  // `record`, theirs.
  private func JohnnyOr(player: Uint32, record: String) -> String {
    if !ArrayContains(this.m_johnnyPlayers, player) || !Equals(this.m_recordOverride, "") {
      return record;
    }
    if !IsDefined(TweakDBInterface.GetCharacterRecord(TDBID.Create(TandemBodies.JohnnyRecord()))) {
      TandemDegraded.Fallback("johnny look", s"player \(player) plays as Johnny: \(TandemBodies.JohnnyRecord()) is not in TweakDB, their V shows");
      return record;
    }
    TandemVisibility.Show(this.GetGameInstance(), player, n"nolook", 0.0);
    return TandemBodies.JohnnyRecord();
  }

  // A player plays as Johnny in place, or is V again (Elsewhere.reds): its
  // puppet built again, as his body or as their V.
  public func WearJohnny(wearer: Uint32, on: Bool) -> Void {
    if Equals(on, ArrayContains(this.m_johnnyPlayers, wearer)) {
      return;
    }
    if on {
      ArrayPush(this.m_johnnyPlayers, wearer);
    } else {
      ArrayRemove(this.m_johnnyPlayers, wearer);
    }
    if !ArrayContains(this.m_rebuild, wearer) {
      ArrayPush(this.m_rebuild, wearer);
    }
    if on {
      TandemNative.Log(s"player \(wearer): plays as Johnny: his body");
    } else {
      TandemNative.Log(s"player \(wearer): is V again: their body");
    }
  }

  // This player's puppet was in a boss's grab, over now (SnapPuppet).
  public func NotePaired(player: Uint32) -> Void {
    for puppet in this.m_puppets {
      if puppet.player == player {
        puppet.wasPaired = true;
      }
    }
  }

  // This player's puppet built again on the next tick (Rebuild).
  public func AskRebuild(player: Uint32) -> Void {
    if !ArrayContains(this.m_rebuild, player) {
      ArrayPush(this.m_rebuild, player);
    }
  }

  // Puppets to build again (a stand-in body, or their V back), the way the
  // "respawn" command does: same player, same name, a new body.
  private func Rebuild() -> Void {
    if ArraySize(this.m_rebuild) == 0 {
      return;
    }
    for player in this.m_rebuild {
      for puppet in this.m_puppets {
        if puppet.player == player && !this.JoinPending(player) {
          let join = new TandemJoin();
          join.player = puppet.player;
          join.name = puppet.name;
          join.body = puppet.body;
          ArrayPush(this.m_joins, join);
          TandemNative.Log(s"player \(player): puppet built again (\(ArrayContains(this.m_standInPlayers, player) ? "a stand-in body" : "their V"))");
        }
      }
    }
    ArrayClear(this.m_rebuild);
  }

  // A whole body for a puppet whose player's look gave none (no
  // character-creator keys, as the mock player's random look; or they
  // failed): the last real look of that body seen (ours or another
  // player's), else ours when our body is theirs. With none at all the
  // puppet stays hidden (PuppetVisibility.reds, n"nolook") until a look
  // comes: clothes alone are never shown. Answers the keys scheduled, -1
  // when nothing was.
  public func StandIn(puppet: ref<TandemPuppet>, entity: ref<Entity>, why: String) -> Int32 {
    let game = this.GetGameInstance();
    if puppet.bodyOn {
      return 0;
    }
    let lesser = Equals(why, "no look received") ? "look not received" : "stand-in look";
    let keys = TandemNative.ApplyStandInLook(entity, puppet.body);
    if keys == -3 {
      puppet.lookRetryAt = 0.0; // still loading: the next tick
      TandemVisibility.Hide(game, puppet.player, n"nolook", 0.0);
      return -1;
    }
    let from = "the last look of that body seen";
    if keys < 0 {
      let localMale = Equals(GetPlayer(game).GetResolvedGenderName(), n"Male");
      if Equals(localMale, puppet.body == 2) {
        keys = TandemNative.ApplyLook(entity, GameInstance.GetCharacterCustomizationSystem(game).GetState(), localMale);
        from = "ours";
      }
    }
    if keys < 0 {
      // Last: a whole NPC body of V's skeleton in place of V's (the donor's
      // own look: TandemStandIn{Wa,Ma}, tweaks/tandem/puppet.tweak), built
      // once DrivePuppets is done. Hidden meanwhile; hidden for good only if
      // even that body cannot be built.
      if !ArrayContains(this.m_standInPlayers, puppet.player) {
        ArrayPush(this.m_standInPlayers, puppet.player);
        if !ArrayContains(this.m_rebuild, puppet.player) {
          ArrayPush(this.m_rebuild, puppet.player);
        }
        TandemNative.Log(s"player \(puppet.player): \(why), and no V body to stand in: the donor's body instead");
        TandemDegraded.Fallback(lesser, s"player \(puppet.player): \(why), and no V body to stand in: the donor's body instead");
      } else if !TandemVisibility.IsHidden(game, puppet.player) {
        TandemNative.Log(s"player \(puppet.player): \(why), and no stand-in body at all: hidden until a look comes");
        TandemDegraded.Fallback(lesser, s"player \(puppet.player): \(why), and no stand-in body at all: hidden until a look comes");
      }
      TandemVisibility.Hide(game, puppet.player, n"nolook", 0.0);
      return -1;
    }
    puppet.bodyOn = true;
    TandemVisibility.Show(game, puppet.player, n"nolook", 0.3);
    TandemNative.Log(s"player \(puppet.player): \(why): a stand-in body (\(from), \(keys) keys)");
    TandemDegraded.Fallback(lesser, s"player \(puppet.player): \(why): a stand-in body (\(from))");
    return keys;
  }

  // (experiment) pacify each test proxy as soon as it exists; report how it
  // behaves (its high-level AI state, whether it sees V as hostile).
  // (test) each "npc hostile" NPC, once it exists: hostile to our V and to
  // every remote player's puppet.
  // script logic: a test command's upkeep of live entities (attitudes,
  // threats, its report lines): engine calls only, nothing for core to decide.
  private func TickHostileTests() -> Void {
    let report = this.Now() - this.m_lastHostileReport >= 5.0;
    if report {
      this.m_lastHostileReport = this.Now();
    }
    for id in this.m_testNpcs {
      let npc = GameInstance.GetDynamicEntitySystem().GetEntity(id) as ScriptedPuppet;
      if report && IsDefined(npc) {
        let player = GetPlayer(this.GetGameInstance());
        let tracker = npc.GetTargetTrackerComponent();
        let threats = -1;
        let all = -1;
        if IsDefined(tracker) {
          let hostile = tracker.GetHostileThreats(false);
          let every = tracker.GetThreats(false);
          threats = ArraySize(hostile);
          all = ArraySize(every);
        }
        let towards = "";
        for puppet in this.m_puppets {
          let body = GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id) as GameObject;
          if IsDefined(body) {
            towards += s" player \(puppet.player): attitude \(EnumInt(GameObject.GetAttitudeBetween(npc, body))), detection \(npc.GetSensesComponent().GetDetection(body.GetEntityID())), visible \(npc.GetSensesComponent().IsAgentVisible(body)), \(TandemThreats.SeenObjectLine(body)), \(TandemThreats.SightLine(npc, body)), \(TandemThreats.ThreatLine(npc, body)), \(this.Now() - puppet.seenAt) s since it appeared, \(puppet.snapAt > 0.0 ? this.Now() - puppet.snapAt : -1.0) s since it jumped";
          }
        }
        let target = FromVariant<wref<GameObject>>(npc.GetAIControllerComponent().GetBehaviorArgument(n"CombatTarget"));
        let targetName = !IsDefined(target) ? "none" : target == player ? "our V" : this.PlayerOfPuppet(target.GetEntityID()) != 0u ? s"player \(this.PlayerOfPuppet(target.GetEntityID()))'s puppet" : EntityID.ToDebugStringDecimal(target.GetEntityID());
        TandemNative.Log(s"npc hostile: combat target \(targetName), \(all) threat(s) in all;\(towards); V detection \(npc.GetSensesComponent().GetDetection(player.GetEntityID())), visible \(npc.GetSensesComponent().IsAgentVisible(player)); its senses on \(npc.GetSensesComponent().IsEnabled())");
        TandemNative.Log(s"npc hostile: \(Vector4.Distance(npc.GetWorldPosition(), player.GetWorldPosition())) m from V, state \(EnumInt(npc.GetHighLevelStateFromBlackboard())), \(threats) hostile threat(s), dead \(npc.IsDead()), defeated \(ScriptedPuppet.IsDefeated(npc))");
        // Can it walk to each V (research §13.197): the puppets, then ours.
        for puppet in this.m_puppets {
          let body = GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id) as GameObject;
          if IsDefined(body) {
            TandemNative.Log(s"npc hostile: reach player \(puppet.player), \(Vector4.Distance(npc.GetWorldPosition(), body.GetWorldPosition())) m off: \(TandemThreats.ReachLine(npc, body))");
          }
        }
        TandemNative.Log(s"npc hostile: reach our V: \(TandemThreats.ReachLine(npc, player))");
        // Threats again, now that it has surely settled: the puppets, and
        // after 10 s our V too (control: do injected threats work at all?).
        this.m_hostileReports += 1;
        // As vanilla's "inject combat target" does: hostile, a threat, and
        // a persistent one (it would otherwise drop while out of sight).
        // Its target is the body itself (AIActionHelper.SetCommandCombatTarget):
        // the tracker is told where the puppet is now, each report. Injected
        // while the puppet stood 80 m off unseen, the threat kept that spot
        // (InjectThreat skips a known threat): when the puppet came beside
        // them, the gangers ran back to it and every shot of theirs was
        // aimed to miss (pair-combat-target 2026-12-06, research §13.232).
        let source = Cast<Uint32>(TweakDBInterface.GetAIThreatPersistenceSourceRecord(t"AIThreatPersistenceSource.CommandInjectCombatTarget").EnumValue());
        for puppet in this.m_puppets {
          let body = GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id) as GameObject;
          if IsDefined(body) && !this.m_hostileUnaware {
            GameObject.ChangeAttitudeToHostile(npc, body);
            GameObject.ChangeAttitudeToHostile(body, npc);
            TargetTrackingExtension.InjectThreat(npc, body);
            if IsDefined(tracker) {
              let known: TrackedLocation; // assigned on every path: read only after ThreatFromEntity fills it
              let at = body.GetWorldPosition();
              if tracker.ThreatFromEntity(body, known) && Vector4.Distance(known.location.position, at) > 5.0 {
                TandemNative.Log(s"npc hostile: player \(puppet.player)'s puppet believed \(Vector4.Distance(known.location.position, at)) m from where it is (seen \(known.visible)): told");
              }
              tracker.AddThreat(body, true, at, 1.0, -1.0, false);
            }
            TargetTrackingExtension.SetThreatPersistence(npc, body, true, source);
          }
        }
        // And to our V, both ways, as to the puppets: a quest character's
        // own attitude came back over ours (sts_ep1_12's droid neutral,
        // Placide friendly, a few seconds after the spawn: no boss bar on
        // our HUD, boss-pl-droid 2026-11-29).
        if this.m_hostileToV {
          let toV = EnumInt(GameObject.GetAttitudeBetween(npc, player));
          GameObject.ChangeAttitudeToHostile(npc, player);
          GameObject.ChangeAttitudeToHostile(player, npc);
          TandemNative.Log(s"npc hostile: attitude to our V \(toV), hostile again");
        } else if !npc.IsDead() && NotEquals(GameObject.GetAttitudeBetween(npc, player), EAIAttitude.AIA_Neutral) {
          // Hostile to the puppets only: neutral to our V again, whatever
          // its record's own attitude brought back (a boss left alone with
          // our V before the partner joins, boss-late-join).
          let toV = EnumInt(GameObject.GetAttitudeBetween(npc, player));
          GameObject.ChangeAttitudeToNeutral(npc, player);
          GameObject.ChangeAttitudeToNeutral(player, npc);
          TandemNative.Log(s"npc hostile: attitude to our V \(toV), neutral again (to the puppets only)");
        }
      }
      if IsDefined(npc) && this.m_hostileStands && (report || !ArrayContains(this.m_testHostile, id)) {
        TandemWorldCommands.HoldStill(npc);
      }
      if IsDefined(npc) && !ArrayContains(this.m_testHostile, id) {
        ArrayPush(this.m_testHostile, id);
        let agent = npc.GetAttitudeAgent();
        let player = GetPlayer(this.GetGameInstance());
        agent.SetAttitudeTowards(player.GetAttitudeAgent(), this.m_hostileToV ? EAIAttitude.AIA_Hostile : EAIAttitude.AIA_Neutral);
        if this.m_hostileToV {
          player.GetAttitudeAgent().SetAttitudeTowards(agent, EAIAttitude.AIA_Hostile);
        }
        let groups = s"npc \(NameToString(agent.GetAttitudeGroup())), V \(NameToString(player.GetAttitudeAgent().GetAttitudeGroup()))";
        for puppet in this.m_puppets {
          let body = GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id) as GameObject;
          if IsDefined(body) && this.HostileToPuppet(npc, body) {
            groups += s", player \(puppet.player) \(NameToString(body.GetAttitudeAgent().GetAttitudeGroup()))";
          }
        }
        TandemNative.Log(s"npc hostile: now hostile (attitude groups: \(groups))");
      } else if IsDefined(npc) && !this.m_hostileLate {
        // A puppet that came after the NPC was made hostile: as at the
        // spawn. The mock joined 0.2 s after it (npcs-shoot-puppet
        // 2026-12-21): only the reports turned the NPC on it, 5 s later
        // ("… late" keeps that order: npcs-shoot-puppet-late).
        for puppet in this.m_puppets {
          let body = GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id) as GameObject;
          if IsDefined(body) && this.HostileToPuppet(npc, body) {
            TandemNative.Log(s"npc hostile: player \(puppet.player)'s puppet came after the spawn: made hostile as at the spawn");
          }
        }
      }
    }
  }

  // (test) an "npc hostile" NPC and a puppet, once per pair: hostile to
  // each other (one call sets the pair both ways, research npcs.md §13.17,
  // read from the code: the second call keeps it so if not), the puppet a
  // threat of the NPC's. True when first made.
  private func HostileToPuppet(npc: ref<ScriptedPuppet>, body: ref<GameObject>) -> Bool {
    if this.m_hostileUnaware {
      return false;
    }
    let i = 0;
    while i < ArraySize(this.m_testPairNpc) {
      if this.m_testPairNpc[i] == npc.GetEntityID() && this.m_testPairBody[i] == body.GetEntityID() {
        return false;
      }
      i += 1;
    }
    ArrayPush(this.m_testPairNpc, npc.GetEntityID());
    ArrayPush(this.m_testPairBody, body.GetEntityID());
    let agent = npc.GetAttitudeAgent();
    agent.SetAttitudeTowards(body.GetAttitudeAgent(), EAIAttitude.AIA_Hostile);
    body.GetAttitudeAgent().SetAttitudeTowards(agent, EAIAttitude.AIA_Hostile);
    // Their V is its threat, not ours: does it fight a puppet?
    TargetTrackingExtension.InjectThreat(npc, body);
    return true;
  }

  private func TickProxyTests() -> Void {
    for test in this.m_proxyTests {
      let npc = GameInstance.GetDynamicEntitySystem().GetEntity(test.id) as ScriptedPuppet;
      if IsDefined(npc) && !test.pacified {
        test.pacified = true;
        TandemNative.Log(s"proxy test: pacified:\(TandemProxies.Pacify(npc))");
      }
    }
  }

  // What the player holds, in the puppet's hands. The same items asked
  // again within 3 s are left to spawn (`again` asks anyway).
  public func Rearm(puppet: ref<TandemPuppet>, again: Bool) -> Void {
    let entity = GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id) as GameObject;
    if !IsDefined(entity) {
      return;
    }
    puppet.heldChanges = TandemNative.RemoteHeldChanges(puppet.player);
    let right = this.HandOf(puppet.player, false);
    let left = this.HandOf(puppet.player, true);
    if !again && puppet.armCheckAt > 0.0 && right == puppet.askedRight && left == puppet.askedLeft {
      TandemNative.LogDebug(s"player \(puppet.player): holds the same again, still spawning");
      return;
    }
    puppet.askedRight = right;
    puppet.askedLeft = left;
    // What its hands put away at the change before this one leaves its
    // inventory now; what they put away now, at the next (Weapons.reds).
    puppet.putAway = TandemWeapons.Shed(entity, puppet.putAway, right, left);
    let ok = TandemWeapons.Hold(entity, t"AttachmentSlots.WeaponRight", right) && TandemWeapons.Hold(entity, t"AttachmentSlots.WeaponLeft", left);
    // Refused (a puppet just built again, its body not there yet): asked
    // again in half a second, not 3 (its shots and charges of those 3 s
    // had no weapon to be drawn from: presence-ricochet, 2026-11-21).
    puppet.armRefused = ok ? 0 : puppet.armRefused + 1;
    puppet.armCheckAt = this.Now() + (ok ? 3.0 : 0.5);
    TandemNative.Log(s"player \(puppet.player): holds \(TandemNames.Of(right)) / \(TandemNames.Of(left)) (\(ok))");
    // Two weapons the game pairs: the body and the weapons animate as a
    // dual wielding V's (Weapons.reds), from the Held alone, so a late
    // joiner's puppet and one built again get it with their items.
    let dual = TandemWeapons.IsPair(right, left);
    if NotEquals(dual, puppet.dual) {
      TandemNative.Log(s"player \(puppet.player): \(dual ? "dual wields" : "no longer dual wields") (the body's and the weapons' animation wrappers set)");
    }
    puppet.dual = dual;
    TandemWeapons.DualWield(entity, dual);
  }

  // What a puppet's hand holds: its player's, but nothing while it lies in
  // our workspot (Revive.reds): it let its gun fall there, a copy anyone
  // could take (revive-game, 2026-12-24).
  private func HandOf(player: Uint32, left: Bool) -> TweakDBID {
    if IsDefined(this.m_revive) && this.m_revive.LiesInOurSpot(player) {
      return TDBID.None();
    }
    return TandemNative.RemoteHeld(player, left);
  }

  // What the puppets' hands hold now, kept to know it on the ground (the loot
  // watch, four times a second).
  public func NoteGiven() -> Void {
    for puppet in this.m_puppets {
      let body = GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id) as GameObject;
      if IsDefined(body) {
        puppet.given = TandemWeapons.AddGiven(puppet.given, TandemWeapons.HeldItem(body, t"AttachmentSlots.WeaponRight"));
        puppet.given = TandemWeapons.AddGiven(puppet.given, TandemWeapons.HeldItem(body, t"AttachmentSlots.WeaponLeft"));
      }
    }
  }

  // Whose puppet was given this very item (0: nobody's).
  public func GivenTo(item: ItemID) -> Uint32 {
    for puppet in this.m_puppets {
      if TandemWeapons.WasGiven(puppet.given, item) {
        return puppet.player;
      }
    }
    return 0u;
  }

  // The seeds of the guns of this record given to puppets, for the log
  // ("": none).
  public func GivenSeeds(record: TweakDBID) -> String {
    let seeds = "";
    for puppet in this.m_puppets {
      for item in puppet.given {
        if ItemID.GetTDBID(item) == record {
          seeds += s" \(ItemID.GetRngSeed(item))";
        }
      }
    }
    return seeds;
  }

  // (test) The first puppet with something in its right hand drops it, as the
  // game makes a body drop its weapon.
  public func DropPuppetGun() -> String {
    for puppet in this.m_puppets {
      let body = GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id) as ScriptedPuppet;
      if IsDefined(body) {
        let item = TandemWeapons.HeldItem(body, t"AttachmentSlots.WeaponRight");
        if ItemID.IsValid(item) {
          body.DropWeapons();
          return s"player \(puppet.player)'s puppet, \(TandemNames.Of(ItemID.GetTDBID(item))) seed \(ItemID.GetRngSeed(item))";
        }
      }
    }
    return "no puppet holds anything";
  }

  // Its hands asked again now: it lies down in our workspot, or no longer
  // (Revive.reds LiesInOurs).
  public func RearmPlayer(player: Uint32) -> Void {
    for puppet in this.m_puppets {
      if puppet.player == player {
        this.Rearm(puppet, true);
      }
    }
  }

  // A puppet's hand was used for something else (a grenade's copy thrown
  // from its left hand, which took out what that hand held: Throws.reds):
  // its hands are checked against its player's in half a second, as after
  // an ask. Nothing else asks them again while its player's hold the same.
  public func RecheckArms(player: Uint32) -> Void {
    for puppet in this.m_puppets {
      if puppet.player == player {
        puppet.armCheckAt = this.Now() + 0.5;
        puppet.armRechecks = 0;
      }
    }
  }

  // An item a puppet's hand let go of outside Rearm (a grenade's copy took
  // its left hand: Throws.reds): out of its inventory at its next ask, with
  // Rearm's own put away (TandemWeapons.Shed: never one a hand holds then).
  public func PutAway(player: Uint32, item: ItemID) -> Void {
    for puppet in this.m_puppets {
      if puppet.player == player {
        ArrayPush(puppet.putAway, item);
      }
    }
  }

  // 3 s after an ask: a hand without what it was asked for is asked again.
  public func CheckArmed(puppet: ref<TandemPuppet>) -> Void {
    puppet.armCheckAt = 0.0;
    let entity = GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id) as GameObject;
    if !IsDefined(entity) {
      return;
    }
    let right = TandemWeapons.Held(entity, t"AttachmentSlots.WeaponRight");
    let left = TandemWeapons.Held(entity, t"AttachmentSlots.WeaponLeft");
    if right != puppet.askedRight || left != puppet.askedLeft {
      TandemNative.Log(s"player \(puppet.player): hands hold \(TandemNames.Of(right)) / \(TandemNames.Of(left)) after the ask: asked again");
      let refused = puppet.armRefused;
      this.Rearm(puppet, true);
      // Once for an ask that was taken: a hand that cannot hold it waits
      // for the next change. A refused one is asked again, 8 times at most.
      // A taken ask is checked again after it, three times at most (the
      // hands were still empty 3 s after the first: outcomes-offhand,
      // 2026-11-22, and nothing looked again).
      puppet.armRechecks += 1;
      if puppet.armRefused > 8 || ((refused == 0 || puppet.armRefused == 0) && puppet.armRechecks > 3) {
        puppet.armCheckAt = 0.0;
        puppet.armRefused = 0;
        puppet.armRechecks = 0;
      }
    } else if puppet.dual {
      puppet.armRechecks = 0;
      // Both are in its hands: the weapons' wrappers once more, for the one
      // that landed last (the game's own refresh came with each).
      TandemWeapons.DualWield(entity, true);
      TandemNative.Log(s"player \(puppet.player): dual wielding, a weapon in each hand (\(TandemNames.Of(right)) / \(TandemNames.Of(left)))");
    }
  }

  // The others' shots, on their puppets' weapons.
  private func DrawShots() -> Void {
    let entities = GameInstance.GetDynamicEntitySystem();
    for shot in TandemNative.TakeShots() {
      for puppet in this.m_puppets {
        if puppet.player == shot.player {
          let entity = entities.GetEntity(puppet.id) as GameObject;
          if IsDefined(entity) {
            TandemDressing.Needed(this, shot.player);
            TandemWeapons.Fire(entity, shot.left, shot.effect);
            if IsDefined(this.m_presence) {
              this.m_presence.Fired(shot.player, entity, shot.left, shot.effect, EngineTime.ToFloat(GameInstance.GetEngineTime(this.GetGameInstance())));
            }
          }
        }
      }
    }
  }

  // The player's own look: face and body (skipped by the plugin when
  // unchanged), then their clothes in place of the previous ones.
  // script logic: a chain of the natives' answers (puppets::RelookStep, PieceStep), each with its engine call
  public func Redress(puppet: ref<TandemPuppet>) -> Void {
    let entity = GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id) as GameObject;
    if !IsDefined(entity) {
      return;
    }
    puppet.appearanceChanges = TandemNative.RemoteAppearanceChanges(puppet.player);
    // What their game shows (a shower: underwear, or less), never more; our
    // own game's censorship on top (Outfit.reds).
    let items = TandemOutfit.Modest(this.GetGameInstance(), TandemNative.RemoteItems(puppet.player));
    // Johnny's body (Elsewhere.reds): his own look, theirs again when V is.
    if Equals(puppet.record, TandemBodies.JohnnyRecord()) {
      return;
    }
    // A stand-in body (no look of theirs before): their V again once their
    // look has a body; until then it keeps the donor's own clothes.
    if this.IsStandInRecord(puppet.record) {
      if TandemNative.RemoteLookKeys(puppet.player) > 0 {
        ArrayRemove(this.m_standInPlayers, puppet.player);
        if !ArrayContains(this.m_rebuild, puppet.player) {
          ArrayPush(this.m_rebuild, puppet.player);
        }
        TandemNative.Log(s"player \(puppet.player): their look has a body now: their V again");
      }
      return;
    }
    let had = puppet.bodyOn;
    let keys = TandemNative.ApplyRemoteLook(entity, puppet.player);
    if keys == -3 {
      // Its pieces still load (their class is read first, puppets::PieceStep):
      // the change is not taken, so it is asked for again on the next tick.
      puppet.appearanceChanges = -1;
      return;
    }
    if keys == -4 {
      // Its arms alone are others (a glamdoc's style), exchanged on this body:
      // the drawn ones go first, and come back in the new style.
      TandemArms.MakeRoom(puppet, entity as ScriptedPuppet);
      puppet.appearanceChanges = -1;
      return;
    }
    puppet.armsWait = false;
    if keys == -2 {
      // Another look than the one this body wears (their hair after a
      // mirror, an arm after a ripperdoc, their own after a stand-in's): the
      // engine would add it to the one worn, both showing (puppets::
      // RelookStep). Nothing was scheduled: a new body, dressed once.
      if !ArrayContains(this.m_rebuild, puppet.player) {
        ArrayPush(this.m_rebuild, puppet.player);
      }
      TandemNative.Log(s"player \(puppet.player): their look changed: its body built again for it");
      return;
    }
    if keys >= 0 {
      // Theirs (0: what it already wears).
      puppet.bodyOn = true;
      puppet.armsFreshUntil = had && keys > 0 ? this.Now() + 1.5 : 0.0;
      TandemVisibility.Show(this.GetGameInstance(), puppet.player, n"nolook", 0.3);
      TandemOutfit.Shape(entity, puppet.player, items);
      puppet.feet = TandemOutfit.Shod(entity, items) ? 2 : 1;
    } else {
      // No keys, or they failed: never their clothes on no body.
      this.StandIn(puppet, entity, "their look has no body");
    }
    if !TandemOutfit.Same(items, puppet.worn) && !this.LeftDressed(puppet, items) {
      TandemOutfit.Change(entity, puppet.worn, items);
      puppet.worn = items;
    }
    TandemDressing.Begin(this, puppet, had);
    TandemNative.Log(s"player \(puppet.player): their look (\(keys) keys scheduled, \(ArraySize(items)) clothes)");
  }

  // Their V is someone else for now (a braindance, Johnny): what it wears there
  // is not for the body it left here, which was undressed in its chair (Judy's,
  // 2027-01-01). Their own clothes are told again as it comes back.
  private func LeftDressed(puppet: ref<TandemPuppet>, items: array<TweakDBID>) -> Bool {
    return ArraySize(items) == 0 && ArraySize(puppet.worn) > 0 && TandemElsewhere.IsElsewhere(this.GetGameInstance(), puppet.player);
  }

  // The remote player's stance on the NPC body, through the NPC state machine
  // (NPCPuppet.ChangeStanceState: the stance anim feature + puppet blackboard).
  public func Pose(puppet: ref<TandemPuppet>) -> Void {
    let stance = gamedataNPCStanceState.Stand;
    switch TandemNative.RemoteStance(puppet.player) {
      case 1:  // Crouch
      case 11: // CrouchSprint
      case 12: // CrouchDodge
        stance = gamedataNPCStanceState.Crouch;
        break;
      default:
        stance = gamedataNPCStanceState.Stand;
    }
    if Equals(stance, puppet.stance) {
      return;
    }
    let body = GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id) as NPCPuppet;
    if IsDefined(body) {
      // An NPC's stance shows through anim wrappers (inCrouch, inCover,
      // inSwim, inVehicle: NPCStatesComponent.GetAnimWrapperNameBasedOnStanceState),
      // weighted 1 on the body and what it holds. The state machine's own
      // call is kept for the puppet's blackboard (it needs AI to do more).
      NPCPuppet.ChangeStanceState(body, stance);
      for wrapper in [n"inCrouch", n"inCover", n"inSwim", n"inVehicle"] {
        AnimationControllerComponent.SetAnimWrapperWeightOnOwnerAndItems(body, wrapper, 0.0);
      }
      let wrapper = NPCStatesComponent.GetAnimWrapperNameBasedOnStanceState(stance);
      if IsNameValid(wrapper) {
        AnimationControllerComponent.SetAnimWrapperWeightOnOwnerAndItems(body, wrapper, 1.0);
      }
      puppet.stance = stance;
      TandemNative.Log(s"player \(puppet.player): stance \(EnumValueToString("gamedataNPCStanceState", Cast<Int64>(EnumInt(stance))))");
    }
  }

  // Real time: what a player waits through (TandemClock).
  public func Now() -> Float {
    return TandemClock.Real(this.GetGameInstance());
  }

  // The world's time: for what the world paces (TandemClock).
  public func WorldNow() -> Float {
    return TandemClock.World(this.GetGameInstance());
  }

  // The world's and real time since the last tick, exact (TandemClock
  // WorldSeconds): the same for every caller in a tick; 0 on the first.
  public func FrameSeconds() -> Float {
    return this.m_frameSeconds;
  }

  public func RealFrameSeconds() -> Float {
    return this.m_realFrameSeconds;
  }

  private func StepClocks() -> Void {
    let world = TandemClock.WorldSeconds(this.GetGameInstance());
    let real = TandemClock.RealSeconds(this.GetGameInstance());
    this.m_frameSeconds = this.m_clocksRead ? TandemClock.Between(this.m_worldSeconds, world) : 0.0;
    this.m_realFrameSeconds = this.m_clocksRead ? TandemClock.Between(this.m_realSeconds, real) : 0.0;
    this.m_worldSeconds = world;
    this.m_realSeconds = real;
    this.m_clocksRead = true;
  }

  private func NoticeLeft(player: Uint32) -> Void {
    for puppet in this.m_puppets {
      if puppet.player == player {
        TandemCoop.Notice(this.GetGameInstance(), "Session-PlayerLeft", puppet.name);

      }
    }
  }

  // A player away whose grace time ended: named as it leaves.
  private func NoticeAwayLeft(player: Uint32) -> Void {
    for away in this.m_away {
      if away.player == player {
        TandemCoop.Notice(this.GetGameInstance(), "Session-PlayerLeft", away.name);
      }
    }
    this.ForgetAway(player);
  }

  private func ForgetAway(player: Uint32) -> Void {
    let kept: array<ref<TandemJoin>>;
    for away in this.m_away {
      if away.player != player {
        ArrayPush(kept, away);
      }
    }
    this.m_away = kept;
  }

  // Everything of another player here goes: it left, or is away.
  private func ForgetPlayer(player: Uint32) -> Void {
    // A join not built yet is not built (a joiner told someone is away).
    let pending: array<ref<TandemJoin>>;
    for join in this.m_joins {
      if join.player != player {
        ArrayPush(pending, join);
      }
    }
    this.m_joins = pending;
    // Their throws' copies first, while the puppet that threw them is
    // still there.
    let throws = TandemThrows.Of(this.GetGameInstance());
    if IsDefined(throws) {
      throws.Left(player);
    }
    this.RemovePuppet(player);
    this.LetGoCars(player);
    if IsDefined(this.m_elsewhere) {
      this.m_elsewhere.Forget(player);
    }
    if IsDefined(this.m_visibility) {
      this.m_visibility.Forget(player);
    }
    if IsDefined(this.m_presence) {
      this.m_presence.Forget(player);
    }
    ArrayRemove(this.m_standInPlayers, player);
    ArrayRemove(this.m_johnnyPlayers, player);
    ArrayRemove(this.m_seatRebuilt, player);
  }

  // Its body only: built again (SpawnPuppet), it keeps its parked cars.
  private func RemovePuppet(player: Uint32) -> Void {
    TandemNative.ClearMirrors();
    let kept: array<ref<TandemPuppet>>;
    for puppet in this.m_puppets {
      if puppet.player == player {
        this.Leave(puppet);
      } else {
        ArrayPush(kept, puppet);
      }
    }
    this.m_puppets = kept;
  }

  // Its parked cars are no one's now: it left, nobody drives them off. Not for
  // a body built again: its player got into a second copy of the car it had
  // parked, one in the other (garage-summon, 2026-12-26).
  private func LetGoCars(player: Uint32) -> Void {
    let i = 0;
    while i < ArraySize(this.m_parkedOwner) {
      if this.m_parkedOwner[i] == player {
        this.m_parkedOwner[i] = 0u;
      }
      i += 1;
    }
  }

  // Out of the plugin's hands at once (no more poses or movement), out of
  // its seat, then deleted by ProcessLeaving once nothing is mounted.
  private func Leave(puppet: ref<TandemPuppet>) -> Void {
    let game = this.GetGameInstance();
    TandemNative.PoseBind(puppet.player, null);
    // Its blades too, drawn or not: held by their address, which another
    // V's blades, our own, may get next (TandemArms.Blades).
    puppet.armsBlades = false;
    TandemNative.PoseBlades(puppet.player, null);
    puppet.armsSleeves = false;
    TandemNative.PoseSleeves(puppet.player, null, null, false);
    TandemNative.UnregisterPuppet(puppet.player);
    TandemNative.SeatMoving(puppet.player, false);
    TandemMarkers.Hide(game, puppet.player);
    if IsDefined(this.m_presence) {
      this.m_presence.Forget(puppet.player);
    }
    if IsDefined(this.m_attitudes) {
      this.m_attitudes.Release(puppet.player);
    }
    let body = GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id) as GameObject;
    // By the engine's word, not ours: it may sit in a car it had got out of.
    TandemSeats.OutOfAny(game, puppet.id);
    // Our own V riding in their car: its driver is gone (it may have
    // vanished without a word) and the copy will never move again. Out of
    // it at once, where it stands.
    let local = GetPlayer(game);
    if IsDefined(local) && EntityID.IsDefined(puppet.car) {
      let ride = GameInstance.GetMountingFacility(game).GetMountingInfoSingleWithObjects(local);
      if EntityID.IsDefined(ride.parentId) && ride.parentId == puppet.car {
        TandemVehicles.Unseat(game, local, puppet.car, ride.slotId.id);
        TandemNative.Log(s"player \(puppet.player): gone at the wheel, our V let out of their car");
      }
    }
    let leaving = new TandemLeaving();
    leaving.player = puppet.player;
    leaving.id = puppet.id;
    leaving.car = puppet.car;
    leaving.since = this.Now();
    // Its mount still on its way: waited for, not deleted under it.
    leaving.mountUntil = puppet.seatFlight == 1 ? this.Now() + 1.0 : 0.0;
    leaving.mountedCar = puppet.mountedCar;
    ArrayPush(this.m_leaving, leaving);
    TandemNative.Log(s"player \(puppet.player): leaving (seated \(EntityID.IsDefined(puppet.seatedIn)), car \(EntityID.IsDefined(puppet.car)))");
  }

  // TandemEntities.Delete of a body that does not exist yet, or has a
  // teleport of ours queued: kept until it does, or it has run (Entities.reds).
  public func DeleteLater(id: EntityID) -> Void {
    for waiting in this.m_deleting {
      if waiting.id == id {
        return;
      }
    }
    // (marked as going, whoever asks: a vehicle refused at its last moment
    // too, which waits on from its first ask)
    this.NoteGoing(id);
    ArrayPush(this.m_deleting, this.Going(id));
    if !this.m_deletingSaid {
      this.m_deletingSaid = true;
      TandemNative.Log(s"entities: body \(EntityID.ToDebugString(id)) deleted before it exists or with a teleport of ours queued: deleted when it can (said once; the others in debug)");
    } else {
      TandemNative.LogDebug(s"entities: body \(EntityID.ToDebugString(id)) deleted before it exists or with a teleport of ours queued: deleted when it can");
    }
  }

  // A body of ours was asked for (TandemEntities.Create).
  public func Asked(id: EntityID) -> Void {
    if ArraySize(this.m_asked) >= 128 {
      ArrayErase(this.m_asked, 0);
    }
    let asked = new TandemAsked();
    asked.id = id;
    asked.at = this.Now();
    ArrayPush(this.m_asked, asked);
  }

  // (test) Each body's arrival said, or no more; test reset ends it.
  public func WatchBodies(on: Bool) -> Void {
    this.m_askedWatched = on;
    if on {
      ArrayClear(this.m_asked);
    }
    TandemNative.Log(s"bodies watch: \(on ? "on" : "off")");
  }

  // How many bodies of ours were asked for in the last seconds and do not
  // exist yet (one whose record never spawns stops counting after
  // TandemEntities.WaitLimit).
  public func BodiesWaiting() -> Int32 {
    if ArraySize(this.m_asked) == 0 {
      return 0;
    }
    let entities = GameInstance.GetDynamicEntitySystem();
    let now = this.Now();
    let kept: array<ref<TandemAsked>>;
    for asked in this.m_asked {
      if entities.IsManaged(asked.id) && !entities.IsSpawned(asked.id) && now - asked.at < TandemEntities.WaitLimit() {
        ArrayPush(kept, asked);
      } else if this.m_askedWatched {
        TandemNative.Log(TandemEntities.ArrivalLine(asked, entities, now));
      }
    }
    this.m_asked = kept;
    return ArraySize(kept);
  }

  // ---- vehicles other games run: how their bodies are moved here ----
  // (docs/architecture/vehicles.md, "How a copy is moved"; the moves
  // themselves: VehicleMoves.reds)

  private func Hiding() -> ref<TandemHiding> {
    if !IsDefined(this.m_hiding) {
      this.m_hiding = new TandemHiding();
    }
    return this.m_hiding;
  }

  // The plugin's frame: a vehicle's deletion refused at its last moment
  // (TandemEntities.DeleteNow), for the tick. No array is resized: the plugin
  // serves four a frame at most (wheels_natives.cpp kGatedPerFrame), and each
  // tick empties the slots. (Here, not in Aboard.reds: the game's scripts
  // write a fixed array's element in their own object alone.)
  public func Refused(vehicle: EntityID) -> Void {
    let i = 0;
    while i < 4 {
      if !EntityID.IsDefined(this.m_aboardGoes[i]) || this.m_aboardGoes[i] == vehicle {
        this.m_aboardGoes[i] = vehicle;
        return;
      }
      i += 1;
    }
    TandemDegraded.Fallback("car left behind", "more than four vehicles refused at their last moment between two ticks: one stays");
  }

  // This vehicle was asked to be deleted, and is not gone yet (none: it was
  // not).
  public func Going(id: EntityID) -> ref<TandemDeleting> {
    for going in this.m_going {
      if going.id == id {
        return going;
      }
    }
    return null;
  }

  private func WaitsToGo(id: EntityID) -> Bool {
    for deleting in this.m_deleting {
      if deleting.id == id {
        return true;
      }
    }
    return false;
  }

  public func NoteGoing(id: EntityID) -> Void {
    if IsDefined(this.Going(id)) {
      return;
    }
    let going = new TandemDeleting();
    going.id = id;
    going.since = this.Now();
    ArrayPush(this.m_going, going);
  }

  // Each tick: the refused ones asked again first, then the marks of those
  // that go no more taken off.
  public func AskRefusedAgain() -> Void {
    let i = 0;
    while i < 4 {
      if EntityID.IsDefined(this.m_aboardGoes[i]) {
        this.DeleteLater(this.m_aboardGoes[i]);
        this.m_aboardGoes[i] = EntityID.FromHash(0ul);
      }
      i += 1;
    }
    let gone = ArraySize(this.m_going) - 1;
    while gone >= 0 {
      let going = this.m_going[gone];
      // Given up by the plugin (its scene refused it 600 times, said there):
      // it stays, and may be sat in again. For 30 ticks nobody's: between the
      // plugin's hands and a list of ours it is in neither for a moment.
      going.nobodys = this.WaitsToGo(going.id) || TandemWheels.VehicleWaits(going.id) ? 0 : going.nobodys + 1;
      if going.nobodys > 30 || !GameInstance.GetDynamicEntitySystem().IsManaged(going.id) {
        ArrayErase(this.m_going, gone);
      }
      gone -= 1;
    }
  }

  public func ForgetRefused() -> Void {
    let i = 0;
    while i < 4 {
      this.m_aboardGoes[i] = EntityID.FromHash(0ul);
      i += 1;
    }
  }

  private func TickDeleting() -> Void {
    if ArraySize(this.m_deleting) == 0 {
      return;
    }
    let entities = GameInstance.GetDynamicEntitySystem();
    let now = this.Now();
    let kept: array<ref<TandemDeleting>>;
    for deleting in this.m_deleting {
      if entities.IsManaged(deleting.id) && !TandemAboard.MayGo(this, deleting) {
        ArrayPush(kept, deleting);
      } else if !entities.IsManaged(deleting.id) {
        TandemNative.LogDebug(s"entities: body \(EntityID.ToDebugString(deleting.id)) never came (no stub)");
      } else if entities.IsSpawned(deleting.id) && TandemEntities.DeleteGated(deleting.id) {
        TandemNative.LogDebug(s"entities: body \(EntityID.ToDebugString(deleting.id)) handed to the gated deletion \(now - deleting.since) s after it was asked");
      } else if (entities.IsSpawned(deleting.id) && !TandemWheels.TeleportPending(deleting.id) && !TandemEntities.GateFull(deleting.id)) || (!entities.IsSpawned(deleting.id) && now - deleting.since > TandemEntities.WaitLimit()) {
        TandemNative.LogDebug(s"entities: body \(EntityID.ToDebugString(deleting.id)) deleted \(now - deleting.since) s after it was asked");
        entities.DeleteEntity(deleting.id);
      } else {
        ArrayPush(kept, deleting);
      }
    }
    this.m_deleting = kept;
  }

  // One step per frame: the body when it is no longer mounted (or after
  // 2 s), then, the next frame, its car, once nobody else sits in it.
  private func ProcessLeaving() -> Void {
    if ArraySize(this.m_leaving) == 0 {
      return;
    }
    let game = this.GetGameInstance();
    let entities = GameInstance.GetDynamicEntitySystem();
    let kept: array<ref<TandemLeaving>>;
    for leaving in this.m_leaving {
      if !leaving.bodyGone {
        if TandemSeats.LeavesSeat(game, leaving, this.Now()) {
          ArrayPush(kept, leaving);
        } else {
          TandemNative.Log(s"player \(leaving.player): deleting the body");
          TandemEntities.Delete(leaving.id);
          leaving.bodyGone = true;
          ArrayPush(kept, leaving);
        }
      } else if EntityID.IsDefined(leaving.car) {
        // Car copies are not deleted: deleting one that has had a body
        // seated in it froze the game, even after the body got out
        // (2026-11-18, two hang dumps; engine-knowledge.md §13.6). It stays
        // parked where the driver left it; parked cars belong to the host
        // later (ARCHITECTURE authority table).
        let owner = leaving.ended ? 0u : leaving.player;
        this.EmptyCar(leaving.car, owner);
        ArrayPush(this.m_parked, leaving.car);
        // Still theirs while they are in the session (a partner may drive it),
        // their body built again and not there yet included.
        ArrayPush(this.m_parkedOwner, owner != 0u && this.HasPuppet(owner) ? owner : 0u);
        ArrayPush(this.m_parkedOwners, owner);
        TandemNative.Log(s"player \(leaving.player): car left parked");
      } else {
        TandemNative.Log(s"removed player \(leaving.player)");
      }
    }
    this.m_leaving = kept;
  }

  // Takes every puppet out of a car its driver left, but those still in it
  // by their own seat (a partner at the wheel of `owner`'s car, its riders).
  private func EmptyCar(car: EntityID, owner: Uint32) -> Void {
    let game = this.GetGameInstance();
    let none = EntityID.FromHash(0ul);
    for puppet in this.m_puppets {
      let stays = owner != 0u && puppet.player != owner && TandemNative.RemoteSeatOwner(puppet.player) == owner && TDBID.IsValid(TandemNative.RemoteSeatVehicle(puppet.player));
      if puppet.outOf == car && !stays {
        puppet.outOf = none;
      }
      if EntityID.IsDefined(puppet.seatedIn) && puppet.seatedIn == car && !stays {
        let body = GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id) as GameObject;
        if IsDefined(body) {
          TandemSeats.Dismount(this, puppet, body, car, puppet.seatedSlot);
        }
        puppet.seatedIn = none;
        puppet.controlled = false;
        puppet.reattachAt = this.Now() + 0.5;
      }
    }
  }

  public func RemoveAllPuppets() -> Void {
    TandemNative.ClearMirrors();
    for puppet in this.m_puppets {
      this.Leave(puppet);
    }
    ArrayClear(this.m_puppets);
    ArrayClear(this.m_seatRebuilt);
  }

  // The session is over, its player numbers with it: the next session may
  // give them to others, who must not inherit these cars, their damage or
  // their hits' blame (Wheels.reds). The cars stay parked, nobody's.
  private func ForgetCarOwners() -> Void {
    for leaving in this.m_leaving {
      leaving.ended = true;
    }
    let i = 0;
    while i < ArraySize(this.m_parkedOwners) {
      this.m_parkedOwners[i] = 0u;
      i += 1;
    }
    i = 0;
    while i < ArraySize(this.m_parkedOwner) {
      this.m_parkedOwner[i] = 0u;
      i += 1;
    }
  }

}

// The two clocks, in seconds (docs/architecture/time.md, "Timers"). Real
// (engine) time is what a player waits through: a prompt, an offer's lapse,
// a cooldown, an answer from another game; no slow motion stretches it.
// The world's (sim) time is slowed by a menu, the scanner or a time bubble
// and stands still behind a loading screen: for what the world paces (an
// animation, the police, the clock). A field set from one is only ever
// compared with the same one.
public abstract class TandemClock {
  public static func Real(game: GameInstance) -> Float {
    return EngineTime.ToFloat(GameInstance.GetEngineTime(game));
  }

  public static func World(game: GameInstance) -> Float {
    return EngineTime.ToFloat(GameInstance.GetSimTime(game));
  }

  // The same clocks exact, for a step between two moments. Real and World
  // are floats: at 74 000 s of a save's world time a float steps by 1/128 s
  // (1/64 past 131 072 s), so a frame's step read from them came out 0.031
  // and 0.039 s in turn at 30 fps (2026-12-23), and a velocity made from it
  // 12 % off every other frame. EngineTime is a count of ticks: its double,
  // and a difference of two, is exact. A step: Between(then, now).
  public static func WorldSeconds(game: GameInstance) -> Double {
    return EngineTime.ToDouble(GameInstance.GetSimTime(game));
  }

  public static func RealSeconds(game: GameInstance) -> Double {
    return EngineTime.ToDouble(GameInstance.GetEngineTime(game));
  }

  public static func Between(from: Double, to: Double) -> Float {
    return Cast<Float>(to - from);
  }

  // A velocity of our physics (a car's GetLinearVelocity: metres a second of
  // our world's time) in metres a second of real time, as every stream says
  // it: in our slow motion (a scan's: 0.03) our car crawls while its physics
  // still reads 25 m/s, and the others' copies ran 20 m ahead of it and were
  // put back (tests/vehicle_test.cpp, "whose driver's world a scan slows").
  public static func RealVelocity(game: GameInstance, velocity: Vector4) -> Vector4 {
    let times = GameInstance.GetTimeSystem(game);
    if !IsDefined(times) || !times.IsTimeDilationActive() {
      return velocity;
    }
    let factor = times.GetActiveTimeDilation();
    return factor >= 0.0 ? velocity * factor : velocity;
  }
}

// A rotation about the vertical axis only. EulerAngles is a native struct
// whose script definition redscript does not trust: constructing it with
// arguments may be undefined behaviour (its warning), so set the field.
public func TandemYawAngles(yaw: Float) -> EulerAngles {
  let angles: EulerAngles; // assigned on every path: each field below
  angles.Pitch = 0.0;
  angles.Roll = 0.0;
  angles.Yaw = yaw;
  return angles;
}
