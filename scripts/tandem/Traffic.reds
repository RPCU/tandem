// World vehicles: traffic, parked cars, police cars (docs/architecture/traffic.md).
// Each is run by one game, as an NPC is (docs/architecture/regions.md): the
// area owner that announced it (TandemArea, the regions' area owner), until
// the host hands it over. Our game announces each vehicle of our world near
// a player while it owns our area (TandemStreet.SendSpawn), and says where
// the ones it runs are ten times a second and how each stands (health,
// wreck, siren). The vehicles another game runs are shown as proxies: a copy
// of the same record moved to where its owner says, or our own instance
// when it is a placed vehicle (the same EntityID in every game).
//
// Hand-over (event 6 give, 7 take, 8 owner changed): both games already
// have a body for the vehicle. The giver keeps its body as the proxy
// (stopped in its lane, moved by the new owner's states); the receiver's
// proxy becomes the real one, woken up with the giver's velocity and sent
// back into traffic. Its driver and passengers are handed over with it
// (Npcs.reds keeps them seated). Nothing is spawned or deleted.
//
// A vehicle a player gets into becomes that player's car under the usual
// rule (Vehicles.reds): the first claim wins (TandemStreet.Claim, decided by
// the game that runs it), and every game hands the body it has (the real
// car at the owner's, the proxy elsewhere) to that player's seat as its car
// copy.

// Who runs the world around a player: its NPCs, its traffic, its police.
// The area owner of per-player regions (docs/architecture/regions.md, "The
// area owner"; Endpoint::AreaOwner). Traffic and police are written against
// this alone.
public abstract class TandemArea {
  // Our game runs the world around our V.
  public static func Owns() -> Bool {
    return TandemRegions.OwnsArea();
  }

  // Our game runs the world around that player's V (its puppet here).
  public static func OwnsAround(player: Uint32) -> Bool {
    let you = TandemNative.You();
    return you != 0u && TandemRegions.AreaOwner(player) == you;
  }
}

// A car of ours nobody else has that stands in our V's sight (FadesOut): where,
// since when, and when it began to be drawn out (0.0: not yet).
public class TandemFade {
  public let body: EntityID;
  public let at: Vector4;
  public let since: Float;
  public let outAt: Float;
}

public class TandemCar {
  public let id: Uint32;
  // Ours: the real vehicle. Others': the proxy (a copy we spawned, our own
  // instance of a placed vehicle, or a vehicle of ours we gave away).
  public let body: EntityID;
  public let record: TweakDBID;
  public let appearance: CName;
  // Where it was parked as its game announced it (traffic::SpotId; a placed
  // one's own id; none: it drove).
  public let spot: EntityID;
  // Ours, in an area we run: another game shares its own of that spot since
  // then, and when that is looked for next (SpotTwin).
  public let twinSince: Float;
  public let twinAt: Float;
  // proto::kTraffic*: 1 parked, 2 police, 4 destroyed, 8 burning, 16 siren,
  // 32 lights, 64 panic, 128 abandoned.
  public let flags: Int32;
  // The quest's of the game that announced it (proto::kTrafficQuest, 512).
  public let quests: Bool;
  public let health: Float;
  // Our game runs it (we announced it, or it was handed to us).
  public let mine: Bool;
  // Ours: listed this round.
  public let seen: Bool;
  // A proxy whose body is a vehicle of our world (our own placed instance,
  // or one we ran and gave away): never spawned, never deleted.
  public let own: Bool;
  // A crowd car of ours we gave away: held out of its lane while it is a
  // proxy (TandemHold), back into traffic when it is ours again.
  public let held: Bool;
  // Ours, handed over standing with its driver: it waits for the way ahead to
  // be clear before it joins our lanes (JoinLane), asked last at.
  public let joins: Bool;
  public let joinAt: Float;
  // Ours, pushed out of its lane by a partner's car: since when (0.0: not).
  public let shovedAt: Float;
  // Ours, handed over: when.
  public let takenAt: Float;
  // Proxies: its body exists and shows how the owner says it stands, since
  // when (our clock).
  public let ready: Bool;
  public let readyAt: Float;
  // Proxies: its body newly ready, not yet seen coming into our sight
  // (looked for each tick for a second: ComingInSight).
  public let sightPending: Bool;
  // Proxies: a body of our own world, taken for it, may have another look
  // than its owner's: when Repaint looks at it next (0: no need).
  public let repaintAt: Float;
  public let wrecked: Bool;
  public let siren: Bool;
  // Proxies: our V drives it remotely (Drive leaves it to our game).
  public let remote: Bool;
  // Proxies: its headlights as we last set them (0 not yet, 1 off, 2 on).
  public let lamps: Int32;
  // When its headlights were last checked against its owner's (Drive).
  public let lampsAt: Float;
  // Our V is getting in: we no longer move it (the claim is on its way).
  public let claimed: Bool;
  // Someone has sat in it here: its body is never deleted (engine-knowledge §13.6).
  public let seated: Bool;
  // Its body is our copy a session left, standing in our world already
  // (Reclaim): not dissolved in as it comes in sight.
  public let reclaimed: Bool;
  // Proxies: where we last put it. Ours: where we last said it stands, how
  // it turned and moved (its last state, for HandsLost).
  public let turn: Quaternion;
  public let velocity: Vector4;
  // (ours) What it was at its last state (Said): a car of the traffic's
  // lanes (a traffic slot, IsCrowdVehicle), one the crowd parked
  // (IsVehicleParked), in our view at its last look (twice a second), and
  // when that look was: what LastSeen says of a car that left our world.
  public let lane: Bool;
  public let crowdParked: Bool;
  // (ours) an AV (AVObject) at its last state: its game flies it on its
  // own path, which a body another game spawned does not follow (three
  // handed over in flight stood still in the sky, pair-partner-riders
  // 2026-12-23): never given while it flies (OnGive, HandsLost).
  public let path: Bool;
  public let inView: Bool;
  public let viewAt: Float;
  // (ours) As it was told last (Told): where its body was (W 0.0: not told
  // yet), when, how fast it went; and how far from its body it is told while
  // it glides over a jump (traffic::GlideOff).
  public let toldFrom: Vector4;
  public let toldExact: Double;
  public let toldVelocity: Vector4;
  // The speed of its last step, by its places (its velocity may read 0 in the
  // traffic's hands; W 0.0: none yet, or that step was a jump).
  public let toldWay: Vector4;
  public let toldOff: Vector4;
  // (ours) Its headlights, and when they are read next (Lit).
  public let lit: Bool;
  public let litAt: Float;
  public let x: Float;
  public let y: Float;
  public let z: Float;
  // Another game's, its body put off: when it was last tried (AskPutOff).
  public let triedAt: Float;
  // Another game's, bodiless: since when it has not moved (CheckBody).
  public let stoodAt: Float;
  // Proxies, the consistency checks: since when its body is missing (0: not so).
  public let goneSince: Float;
  // (ours) Its body gone since, looked for on another one (ComesBack).
  public let lostAt: Float;
  public let lostExact: Double;
  public let sought: Bool;
  // (ours) First shared (0: taken from another game).
  public let sharedAt: Float;
  // (a proxy) how many times its body was spawned again in a row.
  public let goneTries: Int32;
  // (a proxy) when our body became its proxy (BecomeProxy; 0: never): the
  // session's record the scripts read may not say so yet (JustGiven).
  public let givenAt: Float;
  // (a proxy) how its body is moved (TandemVehicleMoves.MoveBody).
  public let move: ref<TandemMoved>;
  // (ours) stopped for a partner's V on foot in its lane; since when the
  // lane is clear again (0: it is not).
  public let yields: Bool;
  public let clearSince: Float;
  // (ours) its speed as it moved between two looks (a car the traffic
  // system drives on its lane may read no velocity of its own), and when
  // it was last looked at.
  public let speed: Float;
  public let lookedAt: Float;
  // The same exact (TandemClock.RealSeconds): the speed is a step over it.
  public let lookedExact: Double;
  // Lamps, horn and doors (traffic.md, "Lamps, horn and doors"). Ours: its
  // horn count as last seen (VehicleObject.tandemHorns) and when it last
  // grew, its open doors and when they were read. A proxy: the word its
  // body shows (TrafficEntry lamps bits; 0 on a new body).
  public let horns: Int32;
  public let hornAt: Float;
  public let doors: Int32;
  public let doorsAt: Float;
  public let signals: Int32;
}

// A body a player took (TrafficGone taken): that player's car copy here,
// for System.reds to seat its puppet in instead of spawning another.
public class TandemAdopted {
  public let player: Uint32;
  public let body: EntityID;
  // How it was moved as a proxy (its kinematic hold, handed to its car
  // copy's mover when taken: TakeAdopted).
  public let move: ref<TandemMoved>;
  public let at: Float;
}

// An NPC put out of a car a player took (TandemTraffic.Evict), watched for
// a while: a rider the car's occupant spawner had just spawned for a
// partner near it was still being seated when it was put out, and its seat
// came back after (traffic-host on 2.51, 2026-12-14: both riders seated
// again, the driver's seat taken 0.5 s later, the guest's puppet in the
// back). Put out again while it is back in the car.
public class TandemEvicted {
  public let npc: EntityID;
  public let vehicle: EntityID;
  public let slot: CName;
  public let until: Float;
}

public class TandemTraffic {
  private let m_game: GameInstance;
  // Every vehicle attached in our world (VehicleObject.OnGameAttached).
  private let m_live: array<wref<VehicleObject>>;
  // Each of m_live's record and place, read from the engine once a tick
  // (LiveRead), its tick; -1: m_live changed since.
  private let m_liveRecords: array<TweakDBID>;
  private let m_livePlaces: array<Vector4>;
  private let m_liveReadAt: Float;
  // The vehicles we run and the proxies we show, in one list (`mine`).
  private let m_cars: array<ref<TandemCar>>;
  // Those of them other games run, for the walk over ours (ShareOurs): each
  // of ours looks for its spot's twin among them (LowestAtSpot).
  private let m_theirs: array<ref<TandemCar>>;
  private let m_last: Float;
  // The moving vehicles of ours near a V (Share): where they are goes 30
  // times a second between two rounds (ShareNear; traffic.md, Near either V).
  private let m_lastNear: Float;
  private let m_nearBodies: array<wref<VehicleObject>>;
  private let m_nearCars: array<ref<TandemCar>>;
  // Ours shared this round, and their bodies (Riders); our world's clock and its
  // rate at this round's start: read once, not for each car (NoteClock).
  private let m_roundCars: array<ref<TandemCar>>;
  private let m_roundBodies: array<wref<VehicleObject>>;
  private let m_exact: Double;
  private let m_rate: Float;
  private let m_nearIds: array<Uint32>;
  private let m_nearSignals: array<Int32>;
  private let m_nearViewers: array<Vector4>;
  // This round's states (Share: Send), and the nearest one of ours left out
  // of a full share (ShareNew: Place, SwapFar).
  private let m_sendIds: array<Uint32>;
  private let m_sendPositions: array<Vector4>;
  private let m_sendOrientations: array<Quaternion>;
  private let m_sendVelocities: array<Vector4>;
  private let m_sendSignals: array<Int32>;
  private let m_waiting: wref<VehicleObject>;
  private let m_waitingNear: Float;
  private let m_lastCheck: Float;
  private let m_now: Float;
  // When a body last took its owner's look (Repaint).
  private let m_repaintedAt: Float;
  // Riders: when the riders near the other Vs were last asked, and how many
  // cars were asked then (said when it changes).
  private let m_ridersAt: Float;
  private let m_ridersAsked: Int32;
  // The bodies of the cars of ours whose riders were last asked for
  // (Riders): their seats are read every NPC round (AskedRiders).
  private let m_askedBodies: array<EntityID>;
  // TandemSync.Rebuilds() as Check last saw it, and when it moved.
  private let m_streetRebuilds: Int32;
  private let m_rebuiltAt: Float;
  // (street list) proxies whose body came or went in sight within 50 m,
  // and rounds a removal of ours waited for being in sight.
  private let m_popIn: Int32;
  // ...of which the game's dissolve brought in (DissolveIn).
  private let m_dissolved: Int32;
  private let m_popOut: Int32;
  private let m_popWaited: Int32;
  // (street list) hand-overs refused because our traffic drives the car
  // (OnGive, traffic::StaysInOurTraffic).
  private let m_keptInTraffic: Int32;
  // Our own removed this round (Remove: a few a round).
  private let m_removedAt: Float;
  private let m_removedNow: Int32;
  // Proxy bodies asked for in this quarter second (MaySpawn).
  private let m_spawnAt: Float;
  private let m_spawnNow: Int32;
  private let m_spawnTickAt: Float;
  // When a body put off was last asked for (AskPutOff).
  private let m_lateAt: Float;
  private let m_spawnTick: Int32;
  // (test: vehicle lamps sync off) no headlight read or set.
  private let m_lampsOff: Bool;
  private let m_you: Uint32;
  // Vehicles that are a player's car now (ours too): never shared again.
  private let m_taken: array<EntityID>;
  // Cars of our own world that were some shared car's body, and where that
  // one was parked (TandemCar.spot): moved since, each is announced again as
  // the car of that spot.
  private let m_spotBodies: array<EntityID>;
  private let m_spots: array<EntityID>;
  private let m_adopted: array<ref<TandemAdopted>>;
  private let m_evicted: array<ref<TandemEvicted>>;
  // The vehicle our V sat in when the session started was noted (Tick).
  private let m_mountNoted: Bool;
  // Proxies, the checks: vehicles shared that we do not show, since when.
  private let m_missingIds: array<Uint32>;
  private let m_missingSince: array<Float>;
  // Rams already told, by body: one hit per contact, not one per frame.
  private let m_ramBodies: array<EntityID>;
  private let m_ramAt: array<Float>;
  // Hand-overs so far (the report).
  private let m_given: Int32;
  private let m_taken2: Int32;
  // The overlap (regions.md §6): our crowd cars inside a higher-ranked
  // linked player's region are held back (not announced while in there);
  // how many now, those still in our world (their riders are not shared
  // either: Npcs.reds RideOf), and the ones asked to despawn
  // (overlap_despawn).
  private let m_heldBack: Int32;
  private let m_heldBodies: array<EntityID>;
  // Those of them made kinematic (NoteHeld).
  private let m_stilled: array<EntityID>;
  // Those of them standing in our V's sight (FadesOut).
  private let m_fades: array<ref<TandemFade>>;
  private let m_despawnAsked: array<EntityID>;
  // Those of ours we took out of our world, until they are gone (Leaves).
  private let m_leaving: array<EntityID>;
  private let m_despawn: Bool;
  private let m_despawnRead: Bool;
  // tandem.ini own_crowd (Npcs.reds KeepsOwnCrowd), read once.
  private let m_keepRead: Bool;
  private let m_keep: Bool;
  private let m_despawnMode: String;
  // How many of our own vehicles were taken out of our world (Remove).
  private let m_removed: Int32;
  // Ours: how many times a car stopped for a partner's V on foot.
  private let m_yields: Int32;
  // Ours: how many shared vehicles gave their place to a nearer one.
  private let m_swapped: Int32;

  // (test reset) the hand-overs the scenarios read start at 0: earlier
  // scenarios' counted in the next (wheels-guest-area read 12 taken over
  // for its 3, 2026-11-29).
  public func ClearTest() -> Void {
    this.m_given = 0;
    this.m_taken2 = 0;
  }

  public static func ShareRange() -> Float {
    return TandemTrafficRules.ShareReach(false);
  }

  // traffic.hpp kNearRange: within this of a V a car of ours goes 30 times
  // a second (the native keeps the moving ones, nearest first).
  public static func NearRange() -> Float {
    return TandemTrafficRules.CarNearRange();
  }

  public static func NearInterval() -> Float {
    return TandemTrafficRules.CarNearInterval();
  }

  public static func DropRange() -> Float {
    return TandemTrafficRules.KeepReach(false);
  }

  // 96: a Kabuki crossing had 71 vehicles of ours within the share range,
  // most of them parked (they cost nothing until they move), and the cap
  // left 23 of them out (2026-11-23; 48 before).
  public static func MaxShared() -> Int32 {
    return TandemTrafficRules.CarsMax();
  }

  // The NPC racers of a street race of ours that partners race in
  // (Races.reds): shared as far as a race spreads.
  public static func RacerRange() -> Float {
    return TandemTrafficRules.ShareReach(true);
  }

  // The vehicles of our world now.
  public func Live() -> array<wref<VehicleObject>> {
    return this.m_live;
  }

  public static func Of(game: GameInstance) -> ref<TandemTraffic> {
    let system = GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemSystem") as TandemSystem;
    return IsDefined(system) ? system.Traffic() : null;
  }

  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
    // Fixed slots, never resized: Bumped runs in a vehicle's own event (two
    // vehicles' at once may; AGENTS.md, hooks on job threads).
    ArrayResize(this.m_ramBodies, 16);
    ArrayResize(this.m_ramAt, 16);
  }

  // ---- every game: the vehicles of our world ----

  // Every tick, session or not (TandemSystem.OnTick): the vehicles that came
  // and went since, as their wraps queued them (job threads while the world
  // streams in: VehicleObject.OnGameAttached, OnDetach).
  public func Drain() -> Void {
    let streamed = TandemStreaming.TakeStreamed(TandemStreamKind.Vehicle());
    for event in streamed {
      if event.attached {
        // Gone again since: its detach is further down the queue.
        let vehicle = GameInstance.FindEntityByID(this.m_game, event.entity) as VehicleObject;
        if IsDefined(vehicle) && !ArrayContains(this.m_live, vehicle) {
          ArrayPush(this.m_live, vehicle);
          this.m_liveReadAt = -1.0;
        }
      } else {
        this.Detached(event.entity);
      }
    }
  }

  // No session (TandemSystem's tick): our V's mounts queued since are
  // nobody's news. Left queued, every mount of a solo game was replayed at
  // the next session's first tick, and each of those bodies' ids (the crowd
  // gives them again) read as a player's car, never shared. The vehicle our
  // V sits in when a session starts is noted there (Tick).
  public func DropMounts() -> Void {
    TandemStreaming.TakeStreamed(TandemStreamKind.Mounted());
    this.m_mountNoted = false;
  }

  private func Detached(entity: EntityID) -> Void {
    // A dynamic body a player took that left our world: its id is not that
    // car's any more (the crowd gives ids again, DropMounts), and a new car
    // under it read as a player's for the rest of the session: never shared
    // nor taken out where another game runs the street (Eligible), a car on
    // our screen alone. A placed car keeps its id: still that car. Nor a
    // body that is still a player's car here (a partner's copy is the body
    // it took from our street, the car it left parked, our V's own): out of
    // the list, back in our world it would be announced as our traffic, a
    // second car on the others' screens.
    let system = TandemSystem.Of(this.m_game);
    if !EntityID.IsStatic(entity) && IsDefined(system) && system.LastCarOwnerOf(entity) == 0u
      && entity != system.m_ownCar {
      ArrayRemove(this.m_taken, entity);
    }
    this.ForgetSpot(entity);
    // It has left (Leaves): its id may be another car's within the second.
    ArrayRemove(this.m_leaving, entity);
    let i = ArraySize(this.m_live) - 1;
    while i >= 0 {
      let vehicle = this.m_live[i];
      if !IsDefined(vehicle) || vehicle.GetEntityID() == entity {
        ArrayErase(this.m_live, i);
        this.m_liveReadAt = -1.0;
      }
      i -= 1;
    }
  }

  public func Tick(now: Float, you: Uint32, system: ref<TandemSystem>) -> Void {
    this.m_now = now;
    this.m_you = you;
    if you == 0u {
      return;
    }
    for mounted in TandemStreaming.TakeStreamed(TandemStreamKind.Mounted()) {
      this.PlayerMounts(mounted.entity, mounted.cls);
    }
    // The vehicle our V sat in before the session (its mount was dropped,
    // DropMounts): ours, never announced as a world vehicle.
    if !this.m_mountNoted {
      this.m_mountNoted = true;
      let rider = GetPlayer(this.m_game);
      let ride: wref<VehicleObject>;
      if IsDefined(rider) && VehicleComponent.GetVehicle(this.m_game, rider, ride) && IsDefined(ride) {
        let seat = n"None";
        VehicleComponent.GetMountedSlotName(this.m_game, rider, seat);
        this.PlayerMounts(ride.GetEntityID(), seat);
      }
    }
    this.TakeEvents(system);
    // Ours: announced while we own our area, said for as long as we run them.
    if now - this.m_last >= 0.1 {
      this.m_last = now;
      this.m_lastNear = now;
      this.Share(system);
    } else if now - this.m_lastNear >= TandemTraffic.NearInterval() {
      this.m_lastNear = now;
      this.ShareNear();
    }
    // Theirs: the proxies follow.
    this.Drive();
    this.Shoves();
    if now - this.m_lastCheck >= 1.0 {
      this.m_lastCheck = now;
      this.Check();
    }
    this.AskPutOff();
    // Bodies nobody asked for after a while are parked cars like any other.
    let kept: array<ref<TandemAdopted>>;
    for adopted in this.m_adopted {
      if now - adopted.at < 15.0 {
        ArrayPush(kept, adopted);
      }
    }
    this.m_adopted = kept;
    this.KeepEvicted();
  }

  // Seconds an NPC put out of a taken car is watched (TandemEvicted), and
  // a puppet waits for that seat (TandemSeats.TrySeat).
  public static func EvictWatch() -> Float {
    return 3.0;
  }

  // Our game is putting an NPC out of `slot` of `vehicle` (Evict): the
  // seat frees within EvictWatch.
  public func Evicting(vehicle: EntityID, slot: CName) -> Bool {
    for evicted in this.m_evicted {
      if evicted.vehicle == vehicle && Equals(evicted.slot, slot) && this.m_now < evicted.until {
        return true;
      }
    }
    return false;
  }

  // `slot` of `vehicle` is not free for `child` yet, and our game is
  // putting an NPC out of it (TandemSeats.TrySeat waits).
  public static func SeatBeingFreed(system: ref<TandemSystem>, vehicle: ref<GameObject>, slot: CName, child: EntityID) -> Bool {
    return IsDefined(system.m_traffic) && system.m_traffic.Evicting(vehicle.GetEntityID(), slot) && !TandemVehicles.FreeFor(system.GetGameInstance(), vehicle as VehicleObject, slot, child);
  }

  // The NPCs put out of a taken car (TandemEvicted): one back in it is put
  // out again, until EvictWatch has passed.
  private func KeepEvicted() -> Void {
    if ArraySize(this.m_evicted) == 0 {
      return;
    }
    let kept: array<ref<TandemEvicted>>;
    let mounting = GameInstance.GetMountingFacility(this.m_game);
    for evicted in this.m_evicted {
      if this.m_now < evicted.until {
        ArrayPush(kept, evicted);
        let info = mounting.GetMountingInfoSingleWithIds(evicted.npc);
        let npc = info.parentId == evicted.vehicle ? GameInstance.FindEntityByID(this.m_game, evicted.npc) as ScriptedPuppet : null;
        let body = IsDefined(npc) ? GameInstance.FindEntityByID(this.m_game, evicted.vehicle) as VehicleObject : null;
        if IsDefined(body) {
          this.PutOut(npc, body, info.slotId.id, 1.0);
          TandemNative.Log(s"street: \(TandemNames.Of(npc.GetRecordID())) back in \(NameToString(info.slotId.id)) of the vehicle taken: put out again");
        }
      }
    }
    this.m_evicted = kept;
  }

  // The riders of our crowd cars near another V (engine facts
  // traffic-police.md §13.217, §13.221; traffic.md, "Occupants"): the engine
  // spawns a crowd car's riders near our camera only and keeps bodies in our
  // world near our V only, so a car of ours near a partner far from us had
  // nobody at its wheel on either game. Twice a second the other Vs' places
  // (the viewers past the first, our V) go to the population system, which
  // keeps the bodies near them in our world, and each car of ours near one
  // of them has its occupant spawner spawn its riders; the seats are then
  // read and shared as near our V (OurRiders, Npcs.reds RefreshSeated). A
  // car just come within reach is asked on its round, not up to half a
  // second later (traffic::AsksRiders).
  private func Riders(viewers: array<Vector4>) -> Void {
    let due = !(this.m_now - this.m_ridersAt < TandemTrafficRules.RiderInterval() && this.m_now >= this.m_ridersAt);
    let others: array<Vector4>;
    let i = 1;
    while i < ArraySize(viewers) {
      ArrayPush(others, viewers[i]);
      i += 1;
    }
    if due {
      this.m_ridersAt = this.m_now;
      TandemWheels.SetPartnerPlaces(others);
      ArrayClear(this.m_askedBodies);
    }
    this.AskRiders(others, due);
    let asked = ArraySize(this.m_askedBodies);
    if asked != this.m_ridersAsked {
      this.m_ridersAsked = asked;
      TandemNative.LogDebug(s"street: \(asked) car(s) of ours near another V asked for their riders");
    }
  }

  // Each car of ours of this round (ShareOurs), asked for its riders if it is time.
  private func AskRiders(others: array<Vector4>, due: Bool) -> Void {
    let i = 0;
    while i < ArraySize(this.m_roundCars) {
      let car = this.m_roundCars[i];
      let asked = ArrayContains(this.m_askedBodies, car.body);
      if this.AsksFor(car, others, due, asked) && TandemWheels.SpawnRiders(this.m_roundBodies[i]) {
        ArrayPush(this.m_askedBodies, car.body);
      }
      i += 1;
    }
  }

  // Whether a car of ours is asked for its riders now: how far the nearest other V
  // is and how fast it comes nearer, to core's rule (traffic::AsksRiders).
  // (Where it is and how it goes: this round's, Said.)
  private func AsksFor(car: ref<TandemCar>, others: array<Vector4>, due: Bool, asked: Bool) -> Bool {
    if asked && !due {
      return false;
    }
    let here = Vector4(car.x, car.y, car.z, 1.0);
    let nearest = 1000000.0;
    let to = here;
    for other in others {
      let far = Vector4.Distance(here, other);
      if far < nearest {
        nearest = far;
        to = other - here;
      }
    }
    let closing = nearest > 1.0 && nearest < 1000.0 ? Vector4.Dot(car.velocity, to) / nearest : 0.0;
    return TandemTrafficRules.AsksRiders(car.mine, nearest, closing, due, asked);
  }

  // The session is over: the others' vehicles go, ours are our own again.
  public func End() -> Void {
    let none: array<Vector4>;
    TandemWheels.SetPartnerPlaces(none);
    let entities = GameInstance.GetDynamicEntitySystem();
    let kept = 0;
    for car in this.m_cars {
      if !car.mine {
        this.Retire(car);
      } else {
        // A body we spawned that became ours (handed over, inherited): it
        // goes once settled and out of sight (LeaveSpawned).
        kept += this.LeaveSpawned(car) ? 1 : 0;
        // One stopped in its lane for a partner on foot drives on (left in
        // the crowd's "stop" pattern it stood there for as long as it lived).
        this.Unyield(car);
      }
    }
    let spawned = entities.GetTaggedIDs(n"Tandem.Traffic");
    TandemNative.Log(s"street: session over: \(kept) vehicle(s) of ours on bodies we spawned left over to go, \(ArraySize(spawned)) spawned vehicle bodies in all");
    // The proxies kept for reuse go as any body a session left over: no other
    // session's car takes one but where it stands (Reclaim).
    let system = TandemSystem.Of(this.m_game);
    if IsDefined(system) {
      system.Leftovers().EndSpares();
    }
    ArrayClear(this.m_cars);
    ArrayClear(this.m_taken);
    // (m_spots stays: a car moved in this session is announced in the next as
    // the car of its first spot; one that leaves our world is forgotten by
    // Drain, session or not.)
    // (the next session notes the vehicle our V sits in again: Tick)
    this.m_mountNoted = false;
    ArrayClear(this.m_adopted);
    ArrayClear(this.m_evicted);
    ArrayClear(this.m_missingIds);
    ArrayClear(this.m_missingSince);
    let slot = 0;
    while slot < ArraySize(this.m_ramBodies) {
      this.m_ramBodies[slot] = EntityID.FromHash(0ul);
      this.m_ramAt[slot] = 0.0;
      slot += 1;
    }
    ArrayClear(this.m_despawnAsked);
    ArrayClear(this.m_leaving);
    ArrayClear(this.m_heldBodies);
    this.LetStilledGo();
    this.m_heldBack = 0;
    this.m_swapped = 0;
    this.m_removed = 0;
  }

  // A car of ours on a body we spawned (a proxy handed over to us, or
  // inherited from a player that is gone) leaving our street: spawned
  // always, nothing else would ever take that body out of our world (nine,
  // then sixteen such cars stood about the host after two leaves, and its
  // street thinned: pair-partner-riders 2026-12-23). It goes as a body
  // someone sat in does: once nobody is in it for 5 s and out of our sight
  // (Leftovers.reds, the plugin's gated removal). Not a car a player took
  // or claimed, nor a quest's. True when left over.
  private func LeaveSpawned(car: ref<TandemCar>) -> Bool {
    if !car.mine || car.claimed || ArrayContains(this.m_taken, car.body) || !GameInstance.GetDynamicEntitySystem().IsManaged(car.body) {
      return false;
    }
    let body = TandemTraffic.Body(this.m_game, car.body);
    let system = TandemSystem.Of(this.m_game);
    if IsDefined(body) && body.IsQuest() || !IsDefined(system) {
      return false;
    }
    system.Leftovers().AddLeft(car.body, system.Now(), "a car of ours on a body we spawned");
    return true;
  }

  // Proxies kept to be the next of their record until they go.
  private func Spares() -> Int32 {
    let system = TandemSystem.Of(this.m_game);
    if !IsDefined(system) {
      return 0;
    }
    let spares = system.Leftovers().Spares(TDBID.None());
    return ArraySize(spares);
  }

  public func Count() -> Int32 {
    return ArraySize(this.m_cars);
  }

  // (test, tools/game.sh cmd street count) what we share or show.
  public func Report() -> String {
    let parked = 0;
    let wrecks = 0;
    let own = 0;
    let mine = 0;
    let bodies = 0;
    for car in this.m_cars {
      if !car.mine && IsDefined(TandemTraffic.Body(this.m_game, car.body)) {
        bodies += 1;
      }
      if (car.flags & 1) != 0 {
        parked += 1;
      }
      if (car.flags & 4) != 0 {
        wrecks += 1;
      }
      if car.own {
        own += 1;
      }
      if car.mine {
        mine += 1;
      }
    }
    let area = TandemArea.Owns() ? "ours" : s"player \(TandemRegions.AreaOwner(this.m_you))'s";
    let shared = TandemStreet.Shared();
    return s"count: \(ArraySize(this.m_cars)) (\(mine) run by us, \(ArraySize(this.m_cars) - mine) shown as proxies; \(parked) parked, \(wrecks) wrecks, \(own) bodies of our own world), area \(area), \(ArraySize(shared)) proxies in the session's record, \(ArraySize(this.m_live)) vehicles in our world, \(ArraySize(this.m_taken)) taken by players, \(this.Spares()) proxies kept for reuse, \(this.m_given) given, \(this.m_taken2) taken over, \(bodies) proxy body(ies) here, \(this.m_yields) stop(s) for a player on foot, \(this.m_swapped) swapped for a nearer one, \(this.m_removed) of our own removed (another game's street)";
  }

  // A vehicle of our world we hold back (ShareNew, the last round): never
  // shared, and taken out with whoever sits in it.
  public func HoldsBack(body: EntityID) -> Bool {
    return ArrayContains(this.m_heldBodies, body);
  }

  // The shared vehicle a body is (0: none), whoever runs it.
  // The shared vehicles' bodies within `reach` of `at`, added to `bodies`.
  public func BodiesNear(at: Vector4, reach: Float, out bodies: array<ref<VehicleObject>>) -> Void {
    for car in this.m_cars {
      let body = TandemTraffic.Body(this.m_game, car.body);
      if IsDefined(body) && Vector4.Distance(body.GetWorldPosition(), at) < reach {
        ArrayPush(bodies, body);
      }
    }
  }

  public func IdOfBody(body: EntityID) -> Uint32 {
    for car in this.m_cars {
      if car.body == body {
        return car.id;
      }
    }
    return 0u;
  }

  // The shared vehicles our game runs within `reach` of `at`, 6 at most.
  public func OursNear(at: Vector4, reach: Float) -> array<EntityID> {
    let near: array<EntityID>;
    for car in this.m_cars {
      if car.mine && ArraySize(near) < 6 && Vector4.Distance(Vector4(car.x, car.y, car.z, 1.0), at) < reach {
        ArrayPush(near, car.body);
      }
    }
    return near;
  }

  // A car our V took (it got in): a player's car from then on, never shared.
  public func Taken(body: EntityID) -> Bool {
    return ArrayContains(this.m_taken, body);
  }

  // (test, RemoteView.reds) the nearest vehicle body we know within
  // `within` metres: a shared one (ours or a proxy) first, else one of our
  // world's.
  public func NearestBody(at: Vector4, within: Float) -> ref<VehicleObject> {
    let best: ref<VehicleObject>;
    let bestFar = within;
    for car in this.m_cars {
      let body = TandemTraffic.Body(this.m_game, car.body);
      if IsDefined(body) && this.TestCar(body) {
        let where = body.GetWorldPosition();
        let far = Vector4.Distance(at, where);
        if far < bestFar {
          best = body;
          bestFar = far;
        }
      }
    }
    if IsDefined(best) {
      return best;
    }
    for vehicle in this.m_live {
      if IsDefined(vehicle) && this.TestCar(vehicle) {
        let where = vehicle.GetWorldPosition();
        let far = Vector4.Distance(at, where);
        if far < bestFar {
          best = vehicle;
          bestFar = far;
        }
      }
    }
    return best;
  }

  // The nearest body within `within` m of a shared vehicle another game
  // runs (our proxy of it), else none.
  public func NearestProxyBody(at: Vector4, within: Float) -> ref<VehicleObject> {
    let best: ref<VehicleObject>;
    let bestFar = within;
    for car in this.m_cars {
      let body = TandemTraffic.Body(this.m_game, car.body);
      if !car.mine && IsDefined(body) && this.TestCar(body) {
        let far = Vector4.Distance(at, body.GetWorldPosition());
        if far < bestFar {
          best = body;
          bestFar = far;
        }
      }
    }
    return best;
  }

  // (test) a car the test commands may take: no quest's (Judy's van parked
  // by the test field never burned, street blow, and fell through the
  // street once taken over, remote car: proof-wreck, pair-remote-car, b32)
  // and none the game keeps from dying.
  private func TestCar(body: ref<VehicleObject>) -> Bool {
    let gods = GameInstance.GetGodModeSystem(this.m_game);
    let id = body.GetEntityID();
    return !body.IsQuest() && !TandemTraffic.GameKeeps(gods, id, gameGodModeType.Immortal) && !TandemTraffic.GameKeeps(gods, id, gameGodModeType.Invulnerable);
  }

  // A god mode of the game's (its record's Immortal or Invulnerable tag,
  // source n"Default": VehicleComponent.SetImmortalityMode), not the one
  // Spare gives every proxy (n"TandemProxy"): counted, no proxy was a test
  // car and remote car theirs found none within 120 m (pair-remote-car,
  // 2026-12-05).
  private static func GameKeeps(gods: ref<GodModeSystem>, id: EntityID, kind: gameGodModeType) -> Bool {
    let sources = gods.GetGodModeSources(id, kind);
    for source in sources {
      if NotEquals(source, n"TandemProxy") {
        return true;
      }
    }
    return false;
  }

  // Our quest has it: marked so, kept from dying, or held by a scene.
  private static func OfAQuest(game: GameInstance, body: ref<VehicleObject>) -> Bool {
    let gods = GameInstance.GetGodModeSystem(game);
    let id = body.GetEntityID();
    return body.IsQuest() || body.IsInQuestOrScenePhysicsState() || TandemTraffic.GameKeeps(gods, id, gameGodModeType.Immortal) || TandemTraffic.GameKeeps(gods, id, gameGodModeType.Invulnerable);
  }

  // A partner's quest's vehicle, still on the street: theirs to board first. A
  // guest took the wheel of the Delamain before the host got in, and the cab
  // never left for Konpeki (2027-01-02).
  public static func PartnersQuests(game: GameInstance, body: EntityID) -> Bool {
    let traffic = TandemTraffic.Of(game);
    if !IsDefined(traffic) {
      return false;
    }
    for car in traffic.m_cars {
      if car.body == body {
        return car.quests;
      }
    }
    return false;
  }

  // The shared vehicle a body is the proxy of (0: none, or one we run).
  public func ProxyOfBody(body: EntityID) -> Uint32 {
    for car in this.m_cars {
      if car.body == body && !car.mine {
        return car.id;
      }
    }
    return 0u;
  }

  // Our game runs it.
  public func Mine(id: Uint32) -> Bool {
    let car = this.Find(id);
    return IsDefined(car) && car.mine;
  }

  public func BodyOf(id: Uint32) -> EntityID {
    for car in this.m_cars {
      if car.id == id {
        return car.body;
      }
    }
    return EntityID.FromHash(0ul);
  }

  // How long its body has stood here as a proxy shown (0: not yet; a
  // vehicle of ours: long enough).
  public func ShownFor(id: Uint32) -> Float {
    let car = this.Find(id);
    if !IsDefined(car) {
      return 0.0;
    }
    if car.mine {
      return 1000.0;
    }
    return car.ready ? this.m_now - car.readyAt : 0.0;
  }

  // A proxy (NPC or puppet) was seated in it here.
  public func MarkSeated(id: Uint32) -> Void {
    let car = this.Find(id);
    if IsDefined(car) {
      car.seated = true;
    }
  }

  // The body `player` took from the street, once: its car copy from now on.
  public func TakeAdopted(player: Uint32) -> EntityID {
    let i = 0;
    while i < ArraySize(this.m_adopted) {
      if this.m_adopted[i].player == player {
        let body = this.m_adopted[i].body;
        // Moved by the player's states from now on, still held kinematic:
        // its proxy's mover lets go without giving its physics back (that
        // release, half a second on, dropped the copy's mover's hold for a
        // frame).
        let system = TandemSystem.Of(this.m_game);
        if IsDefined(system) {
          system.Moves().HandOver(this.m_adopted[i].move, body);
        }
        ArrayErase(this.m_adopted, i);
        return body;
      }
      i += 1;
    }
    return EntityID.FromHash(0ul);
  }

  // A shared vehicle of `record` (ours or a proxy) has its body within
  // `within` m of `at`: a player getting in there is taking it
  // (TandemSeats.OwnCar waits for its TrafficGone{taken}).
  public func StreetCarAt(record: TweakDBID, at: Vector4, within: Float) -> Bool {
    for car in this.m_cars {
      if car.record == record {
        let body = TandemTraffic.Body(this.m_game, car.body);
        if IsDefined(body) && Vector4.Distance(body.GetWorldPosition(), at) <= within {
          return true;
        }
      }
    }
    return false;
  }

  // That player's V drives this shared vehicle remotely (its remote view,
  // RemoteView.reds: kind 9, the vehicle it drives).
  public static func DrivesRemotely(player: Uint32, id: Uint32) -> Bool {
    let others = TandemActivity.Others();
    for busy in others {
      if busy.player == player && busy.kind == 9 && busy.traffic == id {
        return true;
      }
    }
    return false;
  }

  // A vehicle's body, whoever made it: a copy of ours, or the world's.
  public static func Body(game: GameInstance, id: EntityID) -> ref<VehicleObject> {
    if !EntityID.IsDefined(id) {
      return null;
    }
    let body = GameInstance.GetDynamicEntitySystem().GetEntity(id) as VehicleObject;
    if !IsDefined(body) {
      body = GameInstance.FindEntityByID(game, id) as VehicleObject;
    }
    return body;
  }

  private func Find(id: Uint32) -> ref<TandemCar> {
    for car in this.m_cars {
      if car.id == id {
        return car;
      }
    }
    return null;
  }

  private func FindBody(body: EntityID) -> ref<TandemCar> {
    for car in this.m_cars {
      if car.body == body {
        return car;
      }
    }
    return null;
  }

  private func Forget(id: Uint32) -> Void {
    let i = 0;
    while i < ArraySize(this.m_cars) {
      if this.m_cars[i].id == id {
        ArrayErase(this.m_cars, i);
        return;
      }
      i += 1;
    }
  }

  // ---- our V gets into a vehicle ----

  // From VehicleObject.OnMountingEvent (queued: it may run on a job thread),
  // for our own V: a shared vehicle becomes ours if we are first (the answer
  // is a Gone event, taken).
  private func PlayerMounts(body: EntityID, slot: CName) -> Void {
    let car = this.FindBody(body);
    if IsDefined(car) && !car.claimed {
      car.claimed = true;
      TandemStreet.Claim(car.id, slot);
      TandemNative.Log(s"street: our V gets into vehicle \(car.id) (\(NameToString(slot))): claiming it");
    }
    // One left over to go, its vehicle no longer shared: our V's car, it
    // stays where V parks it.
    let system = TandemSystem.Of(this.m_game);
    if IsDefined(system) {
      system.Leftovers().TakeSpare(body);
    }
    // Ours from now on, shared or not: never announced as a world vehicle.
    if !ArrayContains(this.m_taken, body) {
      ArrayPush(this.m_taken, body);
    }
  }

  // ---- events from the session ----

  private func TakeEvents(system: ref<TandemSystem>) -> Void {
    for event in TandemStreet.TakeEvents() {
      if event.kind == 1 {
        this.OnSpawn(event);
      } else if event.kind == 2 {
        this.OnGone(event, system);
      } else if event.kind == 3 {
        this.OnStatus(event);
      } else if event.kind == 4 {
        this.OnHit(event, system);
      } else if event.kind == 5 {
        TandemPolice.OnCrime(this.m_game, event);
      } else if event.kind == 6 {
        this.OnGive(event);
      } else if event.kind == 7 {
        this.OnTake(event);
      } else if event.kind == 8 {
        this.OnOwner(event);
      }
    }
  }

  // A vehicle another game runs, shown from now on.
  private func OnSpawn(event: TandemStreetEvent) -> Void {
    if IsDefined(this.Find(event.id)) {
      return;
    }
    let car = new TandemCar();
    car.id = event.id;
    car.record = event.record;
    car.appearance = event.appearance;
    car.spot = event.entity;
    car.flags = event.flags & 511;
    car.quests = (event.flags & 512) != 0;
    car.health = 1.0;
    car.x = event.x;
    car.y = event.y;
    car.z = event.z;
    let at = Vector4(event.x, event.y, event.z, 1.0);
    let turn = Quaternion(event.i, event.j, event.k, event.r);
    // A placed vehicle is the same entity in every game: ours is its body.
    // Not our own instance our V took (sits in, drives, or left as its
    // car): that is a player's car here, and as a proxy it would be pulled
    // to where the owner's instance stands, our V with it; a copy shows the
    // owner's instance instead.
    let placed = EntityID.IsDefined(event.entity) && !ArrayContains(this.m_taken, event.entity) ? GameInstance.FindEntityByID(this.m_game, event.entity) as VehicleObject : null;
    if IsDefined(placed) && !GameInstance.GetDynamicEntitySystem().IsManaged(event.entity) {
      car.body = event.entity;
      car.own = true;
      TandemNative.Log(s"street: vehicle \(car.id) is our own placed \(TandemNames.Of(car.record))");
    } else {
      car.body = this.Reuse(car.record, car.appearance, at, turn);
      // A body kept because someone sat in it is still never deleted
      // (Retire; engine/vehicles.md §13.101): the mark follows the body.
      car.seated = EntityID.IsDefined(car.body);
      if !car.seated && !this.Reclaim(car, at, turn) {
        this.AdoptOwn(car, at);
      }
      // Not into a car of our own that stands there (the same parked car or
      // wreck in both worlds): ours goes first, out of sight, and the
      // check below spawns the proxy then (two bodies in one place collide
      // and burn).
      if !EntityID.IsDefined(car.body) && this.SpawnsAt(at, turn, car.record) {
        car.body = TandemTraffic.SpawnProxy(car.record, car.appearance, at, turn);
      }
      TandemNative.Log(s"street: vehicle \(car.id) \(TandemNames.Of(car.record)) of player \(TandemStreet.RunBy(car.id)) (flags \(car.flags)) spawning at (\(event.x), \(event.y), \(event.z))");
    }
    ArrayPush(this.m_cars, car);
  }

  // A proxy's life is its owner's: immortal here (the god mode the game
  // gives a quest's car tagged Immortal) until its owner says it is
  // destroyed, or until it is ours to run.
  public static func Spare(game: GameInstance, body: ref<VehicleObject>, on: Bool) -> Void {
    let gods = GameInstance.GetGodModeSystem(game);
    let id = body.GetEntityID();
    let has = gods.HasGodMode(id, gameGodModeType.Immortal);
    if on && !has {
      gods.AddGodMode(id, gameGodModeType.Immortal, n"TandemProxy");
    } else if !on && has {
      gods.RemoveGodMode(id, gameGodModeType.Immortal, n"TandemProxy");
    }
  }

  private static func SpawnProxy(record: TweakDBID, appearance: CName, position: Vector4, orientation: Quaternion) -> EntityID {
    let spec = new DynamicEntitySpec();
    spec.recordID = record;
    if IsNameValid(appearance) {
      spec.appearanceName = appearance;
    }
    spec.position = position;
    spec.orientation = orientation;
    spec.alwaysSpawned = true;
    spec.persistState = false;
    spec.persistSpawn = false;
    spec.spawnInView = true;
    spec.active = true;
    ArrayPush(spec.tags, n"Tandem.Traffic");
    return TandemEntities.Create(spec);
  }

  // A few proxy bodies asked for at a time: some seventy asked for in one
  // tick (our V come into an area another game shares 96 vehicles of) took
  // the game down there, twice (2026-11-23, 0xc0000005 at +0x22CA324, a lock
  // taken through null under the spawns). Eight a quarter second, two a
  // tick (an area of 96 shared in 3 s; four a quarter second before, 6 s:
  // traffic.md, Proxy bodies).
  private func MaySpawn() -> Bool {
    if this.SpawnsSpent() {
      return false;
    }
    this.m_spawnTick += 1;
    this.m_spawnNow += 1;
    return true;
  }

  // MaySpawn would say no now (its windows moved on as it moves them, no
  // spawn taken): where a body could go is not worth asking (OwnNear) until
  // the spawns come back. Every car announced to us at once (some forty
  // when our V comes into another game's street) asked it each, and each
  // asked the engine of every vehicle of our world: 26 to 87 ms in one tick
  // (the partner's `puppets` on pair-crowd-crossings, 2026-12-23).
  private func SpawnsSpent() -> Bool {
    if this.m_now - this.m_spawnAt >= 0.25 || this.m_now < this.m_spawnAt {
      this.m_spawnAt = this.m_now;
      this.m_spawnNow = 0;
    }
    if this.m_now != this.m_spawnTickAt {
      this.m_spawnTickAt = this.m_now;
      this.m_spawnTick = 0;
    }
    return this.m_spawnNow >= 8 || this.m_spawnTick >= 2;
  }

  // A proxy body of `record` may be asked for at `at` now: a spawn left
  // this moment, nothing of ours there (OwnNear, asked only then).
  private func SpawnsAt(at: Vector4, turn: Quaternion, record: TweakDBID) -> Bool {
    return !this.SpawnsSpent() && !this.OwnNear(at, turn, record) && this.MaySpawn();
  }

  // Each vehicle of our world's record and place, read once this tick (the
  // same answers within it: nothing of ours moves an unshared vehicle in a
  // tick, and a body we teleport, Reuse's, is a car's by then).
  private func LiveRead() -> Void {
    if this.m_liveReadAt == this.m_now && ArraySize(this.m_livePlaces) == ArraySize(this.m_live) {
      return;
    }
    this.m_liveReadAt = this.m_now;
    ArrayClear(this.m_liveRecords);
    ArrayClear(this.m_livePlaces);
    for vehicle in this.m_live {
      if IsDefined(vehicle) {
        ArrayPush(this.m_liveRecords, vehicle.GetRecordID());
        ArrayPush(this.m_livePlaces, vehicle.GetWorldPosition());
      } else {
        ArrayPush(this.m_liveRecords, TDBID.None());
        ArrayPush(this.m_livePlaces, Vector4(0.0, 0.0, 0.0, 0.0));
      }
    }
  }

  // A shared car beyond our streaming (250 m): its body would stream out
  // again; asked for when our V comes near (after our fast travel, cars 770 m
  // behind were spawned again every few seconds, regroup 2026-11-27).
  private func FarFromUs(car: ref<TandemCar>) -> Bool {
    let player = GetPlayer(this.m_game);
    return IsDefined(player) && Vector4.Distance(player.GetWorldPosition(), Vector4(car.x, car.y, car.z, 1.0)) > 250.0;
  }

  // Whose a vehicle of our world we do not share is (traffic::Standing): a
  // player's stays where it stands, any other goes in time.
  private func StandingOf(vehicle: ref<VehicleObject>) -> Int32 {
    let system = TandemSystem.Of(this.m_game);
    let id = vehicle.GetEntityID();
    let summoned = TandemSummons.OurCar(this.m_game);
    if IsDefined(summoned) && summoned.GetEntityID() == id || IsDefined(system) && (id == system.m_ownCar || system.LastCarOwnerOf(id) != 0u) {
      return 1;
    }
    return vehicle.IsPlayerVehicle() ? 2 : 0;
  }

  // A vehicle of our own world we do not share stands in the way of a body at
  // `at`, turned `turn` (traffic::OwnInTheWay: 5 m, less for a player's), or
  // the body of another proxy within 2.5 m (copies spawned onto each other
  // flickered and burnt on one game, 2026-11-23).
  // Or one of ours of `record` we share within PairMetres (2.5 m): each
  // world's own car at one parking place, which neither may remove (a
  // quest's: Judy's van at the test field, both shared after a join and
  // each shown twice on both screens, proof-dents 2026-12-21); the one of
  // the game that does not run the area leaves the share (Paired).
  // (The place first: our cars' bodies looked for only among the vehicles
  // within 5 m, our own of another record never looked at; LiveRead.)
  private func OwnNear(at: Vector4, turn: Quaternion, record: TweakDBID) -> Bool {
    this.LiveRead();
    let i = 0;
    while i < ArraySize(this.m_live) {
      let vehicle = this.m_live[i];
      if Vector4.Distance(this.m_livePlaces[i], at) < 5.0 && IsDefined(vehicle) && !IsDefined(this.FindBody(vehicle.GetEntityID())) {
        let angles = Quaternion.ToEulerAngles(turn);
        if TandemTrafficRules.OwnInTheWay(this.StandingOf(vehicle), this.m_livePlaces[i], vehicle.GetWorldYaw(), at, angles.Yaw) {
          return true;
        }
      }
      i += 1;
    }
    for car in this.m_cars {
      let reach = car.mine ? (car.record == record ? TandemTrafficRules.PairMetres() : -1.0) : 2.5;
      let other = reach > 0.0 ? TandemTraffic.Body(this.m_game, car.body) : null;
      if IsDefined(other) {
        let there = other.GetWorldPosition();
        if Vector4.Distance(there, at) < reach {
          return true;
        }
      }
    }
    return false;
  }

  // Where another game's car stands as its owner says (its last state, else
  // where it was announced).
  private func Spot(car: ref<TandemCar>) -> Vector4 {
    let there = TandemStreet.Position(car.id);
    if there.W == 0.0 {
      there = Vector4(car.x, car.y, car.z, 1.0);
    }
    there.W = 1.0;
    return there;
  }

  // The car of `car`'s record another game announced nearest to `here`
  // (none: null).
  private func PairOf(car: ref<TandemCar>, here: Vector4) -> ref<TandemCar> {
    let nearest: ref<TandemCar>;
    let best = -1.0;
    for other in this.m_cars {
      // (Two cars one game announced are two cars, one of them handed to us since:
      // taken as a pair at a light, its driver found its seat taken by the other's
      // for good. pair-near-cars, 2026-12-27.)
      if !other.mine && other.record == car.record && !TandemTrafficRules.OneAnnouncer(car.id, other.id) {
        let d = this.PairApart(car, other, here);
        if best < 0.0 || d < best {
          best = d;
          nearest = other;
        }
      }
    }
    return nearest;
  }

  // How far another game's car is from ours of its record at `here`: none
  // where each game announced its own parked at one spot (traffic::SameSpot),
  // moved since or not.
  private func PairApart(car: ref<TandemCar>, other: ref<TandemCar>, here: Vector4) -> Float {
    return TandemTrafficRules.SameSpot(car.spot, other.spot) ? 0.0 : Vector4.Distance(here, this.Spot(other));
  }

  // In an area we run: the car of `car`'s spot and record another game runs
  // in its own, ours to give way to (traffic::YieldsSpot; null: none, or not
  // yet, or it gives way there). Looked for once a second.
  private func SpotTwin(car: ref<TandemCar>) -> ref<TandemCar> {
    if this.m_now < car.twinAt || !EntityID.IsDefined(car.spot) {
      return null;
    }
    car.twinAt = this.m_now + 1.0;
    let twin = this.LowestAtSpot(car);
    if !IsDefined(twin) {
      car.twinSince = 0.0;
      return null;
    }
    car.twinSince = car.twinSince <= 0.0 ? this.m_now : car.twinSince;
    return TandemTrafficRules.YieldsSpot(car.id, twin.id, this.m_now - car.twinSince) ? twin : null;
  }

  // Of the other games' cars of `car`'s spot and record, the lowest id (not
  // one our V gets into: its body is our V's way in).
  private func LowestAtSpot(car: ref<TandemCar>) -> ref<TandemCar> {
    let twin: ref<TandemCar>;
    for other in this.m_theirs {
      let same = !other.mine && !other.claimed && other.record == car.record && TandemTrafficRules.SameSpot(car.spot, other.spot);
      if same && (!IsDefined(twin) || other.id < twin.id) {
        twin = other;
      }
    }
    return twin;
  }

  // No other game's body (TakesPair): one a player got into, that player's car
  // wherever the other's of its spot was driven, or one our V drives remotely.
  // Driven past one of its record, that one became its car, it left the share,
  // was announced anew by the game it came from and taken again, 28 times in
  // 9 s, standing on that game's screen (pair-remote-car, 2026-12-25).
  private func InAPlayersHands(car: ref<TandemCar>, body: ref<VehicleObject>) -> Bool {
    return car.claimed || body.IsVehicleRemoteControlled() || ArrayContains(this.m_taken, car.body);
  }

  // One car of ours with another game's of its record at its spot, where
  // that game runs our area (traffic::Paired): theirs is the shared one, and
  // our body becomes its proxy body, the one body there moving as its owner
  // says. Its proxy's body before (put off by OwnNear, or come before ours)
  // retired. True when ours leaves the share.
  private func TakesPair(car: ref<TandemCar>, body: ref<VehicleObject>, owns: Bool) -> Bool {
    if !IsDefined(body) || this.InAPlayersHands(car, body) {
      return false;
    }
    // (Nor one of our traffic's passing there, our own driver at its wheel:
    // the pair's rider would find its seat taken for good.)
    if !owns && TandemTraffic.InLane(body) {
      return false;
    }
    let here = body.GetWorldPosition();
    let pair = owns ? this.SpotTwin(car) : this.PairOf(car, here);
    if !IsDefined(pair) || !owns && !TandemTrafficRules.Paired(owns, this.PairApart(car, pair, here), pair.claimed) {
      return false;
    }
    this.Unyield(car);
    this.TakeAsBody(pair, body);
    // Ours keeps no body: the body is the pair's now. Kept, LeaveSpawned
    // left it over as ours as it left the share, and the leftovers removed
    // the pair's proxy body once out of sight; the pair's check spawned it
    // again 3 s later (riderec2, 2026-12-23).
    car.body = EntityID.FromHash(0ul);
    TandemNative.Log(s"street: vehicle \(car.id) \(TandemNames.Of(car.record)) of ours is vehicle \(pair.id) of player \(TandemStreet.RunBy(pair.id)) at its spot: left to that game's, our body its proxy now (\(Vector4.Distance(here, this.Spot(pair))) m from it)");
    return true;
  }

  // A car of our own world nobody is shown, of a bodiless parked proxy's
  // record at its spot (traffic::AdoptsOwn), taken as its body. True when
  // taken.
  // (The record and the place first, read once a tick: LiveRead.)
  private func AdoptOwn(car: ref<TandemCar>, at: Vector4) -> Bool {
    let entities = GameInstance.GetDynamicEntitySystem();
    this.LiveRead();
    let i = 0;
    while i < ArraySize(this.m_live) {
      let vehicle = this.m_live[i];
      if this.m_liveRecords[i] == car.record && IsDefined(vehicle) && TandemTrafficRules.AdoptsOwn(this.ApartOf(car, vehicle.GetEntityID(), this.m_livePlaces[i], at), car.claimed, this.StandsThere(car)) {
        let id = vehicle.GetEntityID();
        let free = !IsDefined(this.FindBody(id)) && !ArrayContains(this.m_taken, id) && !entities.IsManaged(id) && this.StandsParked(vehicle, id);
        let body = TandemTraffic.Body(this.m_game, id);
        if free && IsDefined(body) {
          this.TakeAsBody(car, body);
          TandemNative.Log(s"street: vehicle \(car.id) \(TandemNames.Of(car.record)) of player \(TandemStreet.RunBy(car.id)) takes our unshared copy of it at its spot as its body");
          return true;
        }
      }
      i += 1;
    }
    return false;
  }

  // Another game's car, where its owner says it is now: since when it has not
  // moved.
  private func NoteStanding(car: ref<TandemCar>, said: Vector4) -> Void {
    if car.stoodAt <= 0.0 || Vector4.Distance(said, Vector4(car.x, car.y, car.z, 1.0)) > 0.5 {
      car.stoodAt = this.m_now;
    }
  }

  // Another game's car that stands: parked, or somebody at its wheel and not
  // moved for 3 s (Check). One placed with its driver is not parked by its
  // flags: our own copy of it on the very spot kept its body put off for good,
  // its driver waiting for a seat ("workspot not entered", 2026-12-26).
  private func StandsThere(car: ref<TandemCar>) -> Bool {
    return (car.flags & 1) != 0 || car.stoodAt > 0.0 && this.m_now - car.stoodAt >= 3.0;
  }

  // How far our own copy `id` at `there` is from the car standing at `at`:
  // none at all where that car was parked as its game announced it, wherever
  // it was moved since (each world has its own copy at that spot; a placed
  // one goes by its own id, the same in every game).
  private func ApartOf(car: ref<TandemCar>, id: EntityID, there: Vector4, at: Vector4) -> Float {
    // (Ours moved too while another shared car had it for its body: by the
    // spot it was first known by.)
    let same = EntityID.IsDefined(id) && TandemTrafficRules.SameSpot(car.spot, this.SpotOf(id, true, there));
    return same || TandemTrafficRules.AtSpot(car.spot, there.X, there.Y, there.Z) ? 0.0 : Vector4.Distance(there, at);
  }

  // A car of our own world is the body of the one parked at `spot`.
  private func NoteSpot(body: EntityID, spot: EntityID) -> Void {
    if !EntityID.IsDefined(spot) || ArrayContains(this.m_spotBodies, body) || GameInstance.GetDynamicEntitySystem().IsManaged(body) {
      return;
    }
    if ArraySize(this.m_spotBodies) >= 256 {
      ArrayErase(this.m_spotBodies, 0);
      ArrayErase(this.m_spots, 0);
    }
    ArrayPush(this.m_spotBodies, body);
    ArrayPush(this.m_spots, spot);
  }

  // One that left our world: its id may be another car's within the second
  // (the crowd gives them again), which stands at a spot of its own.
  private func ForgetSpot(body: EntityID) -> Void {
    let i = ArrayFindFirst(this.m_spotBodies, body);
    if i >= 0 {
      ArrayErase(this.m_spotBodies, i);
      ArrayErase(this.m_spots, i);
    }
  }

  // Those gone from our world (Check): one that streams in again stands at
  // its spot, and an id may be another's by then.
  private func ForgetSpots() -> Void {
    let i = ArraySize(this.m_spotBodies) - 1;
    while i >= 0 {
      if !IsDefined(GameInstance.FindEntityByID(this.m_game, this.m_spotBodies[i])) {
        ArrayErase(this.m_spotBodies, i);
        ArrayErase(this.m_spots, i);
      }
      i -= 1;
    }
  }

  // What a car of ours is announced as: a placed one by its own id, the same
  // in every game; one parked by its spot (traffic::SpotId), the one it was
  // first known by if it was moved since: each world has its own copy there.
  private func SpotOf(body: EntityID, parked: Bool, at: Vector4) -> EntityID {
    if EntityID.IsStatic(body) {
      return body;
    }
    let i = ArrayFindFirst(this.m_spotBodies, body);
    if parked && i >= 0 {
      return this.m_spots[i];
    }
    return parked ? TandemTrafficRules.SpotId(at.X, at.Y, at.Z) : EntityID.FromHash(0ul);
  }

  // A car of our own world that streamed in where a body we spawned stands
  // for that very car (another game's proxy, asked for while ours was still
  // out of our world; or one we took over): it is that car's body from now
  // on, and the one we spawned goes. A quest's, a placed or an unmarked one
  // never leaves our world, and stood beside it, two cars in one place for
  // good (the block, sim.md, 2026-12-24). Not while someone sits in the
  // spawned one, nor for one we run that is hurt (ours is whole). True when
  // it is that car.
  private func TakesOver(vehicle: ref<VehicleObject>, id: EntityID) -> Bool {
    let entities = GameInstance.GetDynamicEntitySystem();
    if entities.IsManaged(id) || ArrayContains(this.m_taken, id) || !this.StandsParked(vehicle, id) {
      return false;
    }
    let there = vehicle.GetWorldPosition();
    let record = vehicle.GetRecordID();
    for car in this.m_cars {
      // (Another player's: its body may be asked for and not here yet, or put
      // off, OwnNear.)
      let may = car.record == record && this.OnSpawned(car);
      let old = may ? TandemTraffic.Body(this.m_game, car.body) : null;
      if may && (IsDefined(old) || !car.mine) {
        let at = car.mine ? old.GetWorldPosition() : this.Spot(car);
        if TandemTrafficRules.TakesOver(car.mine, car.claimed || ArrayContains(this.m_taken, car.body), car.seated || IsDefined(old) && this.Occupied(old), car.flags, car.health, this.ApartOf(car, id, there, at)) {
          this.TakeOver(car, vehicle, old);
          return true;
        }
      }
    }
    return false;
  }

  // A vehicle of our world on its way out: we took it out of our world
  // (Remove: gone a frame or more later), or it is gone while our list still
  // holds it. Taken as a car's body, it left that car with none until the
  // next check (the bench, 2026-12-24: a row of parked cars without a body).
  // Not one only asked to go (AskDespawn, overlap_despawn = ask): whether the
  // engine does as asked is not known, and one that stays is that car's copy.
  private func Leaves(id: EntityID) -> Bool {
    return ArrayContains(this.m_leaving, id) || !IsDefined(TandemTraffic.Body(this.m_game, id));
  }

  private func NoteLeaving(id: EntityID) -> Void {
    if ArraySize(this.m_leaving) >= 64 {
      ArrayErase(this.m_leaving, 0);
    }
    ArrayPush(this.m_leaving, id);
  }

  // Those gone by now (Check): an id may be another's later.
  private func ForgetLeft() -> Void {
    let i = ArraySize(this.m_leaving) - 1;
    while i >= 0 {
      if !IsDefined(TandemTraffic.Body(this.m_game, this.m_leaving[i])) {
        ArrayErase(this.m_leaving, i);
      }
      i -= 1;
    }
  }

  // One the crowd's traffic drives.
  private static func InLane(vehicle: ref<VehicleObject>) -> Bool {
    return vehicle.IsCrowdVehicle() && !vehicle.IsVehicleParked();
  }

  // One the traffic spawned for its lanes, its slot there yet, lost or not: no
  // parking spot is its own. It comes flagged parked (its driver not in it
  // yet), and the traffic puts the next of its record at the same place: by
  // that "spot" the two were one car, and one handed over was put into the
  // other from 53 m off (one thrown up on its tail; 46 of a night's 80 such
  // pairs were over 5 m apart, 2026-12-27).
  private static func OfTheLanes(vehicle: ref<VehicleObject>) -> Bool {
    return TandemTraffic.InLane(vehicle) || !vehicle.IsVehicleParked() && TandemWheels.CrowdSpawned(vehicle);
  }

  // A vehicle of our world that stands parked, to stay (Leaves): nobody at its wheel, still,
  // not in a lane of the traffic's (one passing a parked car of its record
  // is no copy of it).
  private func StandsParked(vehicle: ref<VehicleObject>, id: EntityID) -> Bool {
    return !TandemTraffic.InLane(vehicle) && !this.Leaves(id) && !vehicle.IsPlayerMounted() && !VehicleComponent.HasActiveDriverMounted(this.m_game, id) && Vector4.Length(vehicle.GetLinearVelocity()) < 0.5;
  }

  // Its body is none of our world's: one we spawned, here or on its way (one
  // we run must be here), or none yet. (Nor what traffic::TakesOver refuses
  // anyway, before its body is looked up: a street full of one record asked for
  // every one of them, for each vehicle not shared, ten times a second.)
  private func OnSpawned(car: ref<TandemCar>) -> Bool {
    if (car.flags & 1) == 0 || car.claimed || car.seated {
      return false;
    }
    return !EntityID.IsDefined(car.body) || GameInstance.GetDynamicEntitySystem().IsManaged(car.body);
  }

  private func TakeOver(car: ref<TandemCar>, vehicle: ref<VehicleObject>, old: ref<VehicleObject>) -> Void {
    if car.mine {
      let at = old.GetWorldPosition();
      let turn = old.GetWorldOrientation();
      this.Unyield(car);
      car.body = vehicle.GetEntityID();
      this.NoteSpot(car.body, car.spot);
      // The spawned one first: two bodies in one place collide and burn.
      TandemEntities.Delete(old.GetEntityID());
      // Where it stands now, if it was moved.
      if Vector4.Distance(vehicle.GetWorldPosition(), at) > 0.5 {
        TandemVehicles.Teleport(this.m_game, vehicle, at, Quaternion.ToEulerAngles(turn));
      }
    } else {
      this.TakeAsBody(car, vehicle);
    }
    TandemNative.Log(s"street: vehicle \(car.id) \(TandemNames.Of(car.record)): our own copy of it streamed in: its body now, the one we spawned gone");
  }

  // `body`, of our own world, the proxy body of another game's `car` from
  // now on: moved as its owner says. Its body before retired.
  private func TakeAsBody(car: ref<TandemCar>, body: ref<VehicleObject>) -> Void {
    let id = body.GetEntityID();
    if EntityID.IsDefined(car.body) && car.body != id {
      this.Retire(car);
    }
    car.body = id;
    car.goneSince = 0.0;
    car.goneTries = 0;
    car.reclaimed = true;
    this.NoteSpot(id, car.spot);
    this.BecomeProxy(car, body);
    car.repaintAt = this.m_now;
  }

  // A retired proxy of the same record, put where the new one is.
  // Of the same look only: an appearance changed on a body the moment it is
  // reused detaches its old components while the scene detaches others (the
  // arrival crash, engine/vehicles.md §13.157, came with such changes).
  private func Reuse(record: TweakDBID, appearance: CName, position: Vector4, orientation: Quaternion) -> EntityID {
    let system = TandemSystem.Of(this.m_game);
    if !IsDefined(system) {
      return EntityID.FromHash(0ul);
    }
    for spare in system.Leftovers().Spares(record) {
      let body = TandemTraffic.Body(this.m_game, spare);
      let same = IsDefined(body) && (!IsNameValid(appearance) || Equals(body.GetCurrentAppearanceName(), appearance));
      // (one whose physics are not ready is not teleported: TandemVehicles.Teleport)
      // (not one a player sits in: its body stays where it was retired)
      if same && TandemWheels.PhysicsReady(body) && !this.PlayerIn(body) {
        system.Leftovers().TakeSpare(spare);
        this.UnseatProxies(body);
        TandemVehicles.Teleport(this.m_game, body, position, Quaternion.ToEulerAngles(orientation));
        return spare;
      }
    }
    return EntityID.FromHash(0ul);
  }

  // A body of ours a session left over (Leftovers.reds), of this car's
  // record and within 5 m of where its owner says it stands: our copy of it
  // from the session before (a wreck burnt here as there, a car someone sat
  // in), taken back as its proxy body. Left over, it stood in its own way:
  // OwnNear put the proxy off until it went, and a leftover goes only out
  // of our sight (proof-wreck: a partner that came back had no body for the
  // wreck before its eyes for 22 s, 2026-12-21). The body before, if any,
  // deleted. True when taken.
  private func Reclaim(car: ref<TandemCar>, at: Vector4, turn: Quaternion) -> Bool {
    let system = TandemSystem.Of(this.m_game);
    if !IsDefined(system) {
      return false;
    }
    let id = system.Leftovers().TakeBack(car.record, at, 5.0);
    let body = TandemTraffic.Body(this.m_game, id);
    if !IsDefined(body) {
      return false;
    }
    if EntityID.IsDefined(car.body) && car.body != id {
      TandemEntities.Delete(car.body);
    }
    this.UnseatProxies(body);
    TandemVehicles.Teleport(this.m_game, body, at, Quaternion.ToEulerAngles(turn));
    car.body = id;
    car.seated = true;
    car.reclaimed = true;
    car.ready = false;
    car.wrecked = false;
    car.goneSince = 0.0;
    TandemNative.Log(s"street: vehicle \(car.id) takes back our body of it a session left (\(TandemNames.Of(car.record)))");
    return true;
  }

  // A player (our V, a partner's puppet) sits in `body`: its seats read as
  // Remove reads them, and the puppets' own seats (TandemSystem.SeatedInBy).
  private func PlayerIn(body: ref<VehicleObject>) -> Bool {
    let system = TandemSystem.Of(this.m_game);
    if !IsDefined(body) || !IsDefined(system) {
      return false;
    }
    if system.SeatedInBy(body.GetEntityID()) {
      return true;
    }
    let mounting = GameInstance.GetMountingFacility(this.m_game);
    let seats: array<wref<VehicleSeat_Record>>;
    VehicleComponent.GetSeats(this.m_game, body, seats);
    for seat in seats {
      let slotId: MountingSlotId;
      slotId.id = seat.SeatName();
      let info = mounting.GetMountingInfoSingleWithIds(EntityID.FromHash(0ul), body.GetEntityID(), slotId);
      let child = EntityID.IsDefined(info.childId) ? GameInstance.FindEntityByID(this.m_game, info.childId) as GameObject : null;
      if IsDefined(child) && TandemTrafficRules.SeatsPlayer(child.IsPlayer(), system.PlayerOfPuppet(child.GetEntityID())) {
        return true;
      }
    }
    return false;
  }

  // A retired body taken for another vehicle: an NPC proxy left seated in it
  // (its NpcSeat out lost, or still on its way) is out of its seat first,
  // not carried to the new vehicle's place (its owner's states move it on).
  private func UnseatProxies(body: ref<VehicleObject>) -> Void {
    let system = TandemSystem.Of(this.m_game);
    if !IsDefined(body) || !IsDefined(system) {
      return;
    }
    let mounting = GameInstance.GetMountingFacility(this.m_game);
    let seats: array<wref<VehicleSeat_Record>>;
    VehicleComponent.GetSeats(this.m_game, body, seats);
    for seat in seats {
      let slotId: MountingSlotId;
      slotId.id = seat.SeatName();
      let info = mounting.GetMountingInfoSingleWithIds(EntityID.FromHash(0ul), body.GetEntityID(), slotId);
      let npc = EntityID.IsDefined(info.childId) ? GameInstance.FindEntityByID(this.m_game, info.childId) as ScriptedPuppet : null;
      if IsDefined(npc) && system.NpcOfProxy(npc.GetEntityID()) != 0u {
        TandemVehicles.LeaveSeatSpot(this.m_game, npc, body.GetEntityID());
        TandemVehicles.Unseat(this.m_game, npc, body.GetEntityID(), slotId.id);
        TandemNative.Log(s"street: npc \(system.NpcOfProxy(npc.GetEntityID())) was still seated in a retired body taken again: out of its seat");
      }
    }
  }

  // The plugin, as it finally removes a body of ours it was asked to
  // (wheels_natives.cpp RunDisposals, up to 10 s after Remove queued it while
  // the scene refused it): someone of ours got into it since (our V, a
  // partner's puppet, a pinned NPC), so it stays. A car deleted with someone
  // seated froze the game (research engine/vehicles.md §13.101). Game thread.
  public static func DisposalHeld(entity: ref<Entity>) -> Bool {
    let vehicle = entity as VehicleObject;
    let game = GetGameInstance();
    let system = TandemSystem.Of(game);
    if !IsDefined(vehicle) || !IsDefined(system) {
      return false;
    }
    let id = vehicle.GetEntityID();
    let player = GetPlayer(game);
    if system.SeatedInBy(id) || TandemAboard.Holds(system, id) || (IsDefined(player) && VehicleComponent.IsMountedToProvidedVehicle(game, player.GetEntityID(), vehicle)) {
      return true;
    }
    let mounting = GameInstance.GetMountingFacility(game);
    let seats: array<wref<VehicleSeat_Record>>;
    VehicleComponent.GetSeats(game, vehicle, seats);
    for seat in seats {
      let slotId: MountingSlotId;
      slotId.id = seat.SeatName();
      let info = mounting.GetMountingInfoSingleWithIds(EntityID.FromHash(0ul), id, slotId);
      let npc = EntityID.IsDefined(info.childId) ? GameInstance.FindEntityByID(game, info.childId) as ScriptedPuppet : null;
      if IsDefined(npc) && TandemTrafficRules.SeatKept(npc.IsPlayer(), system.PlayerOfPuppet(npc.GetEntityID()), TandemRegionRules.Pinned(npc)) {
        return true;
      }
    }
    return false;
  }

  // No longer shared: out of range, removed, or a player's car now.
  private func OnGone(event: TandemStreetEvent, system: ref<TandemSystem>) -> Void {
    let car = this.Find(event.id);
    if !IsDefined(car) {
      return;
    }
    this.Forget(event.id);
    if event.reason != 1 {
      // A proxy goes; a vehicle we ran is our world's again.
      if !car.mine {
        this.Retire(car);
      }
      return;
    }
    // Taken: it is that player's car from now on.
    if !ArrayContains(this.m_taken, car.body) {
      ArrayPush(this.m_taken, car.body);
    }
    let body = TandemTraffic.Body(this.m_game, car.body);
    // A player's car from now on, its life its driver's game's word
    // (Wheels.reds), ours if we took it: no proxy's immortality left on it
    // (Spare; it could not burn or blow up as its owner's does).
    if !car.mine && IsDefined(body) {
      TandemTraffic.Spare(this.m_game, body, false);
    }
    if event.player == this.m_you {
      TandemNative.Log(s"street: vehicle \(car.id) is ours now");
      return;
    }
    TandemNative.Log(s"street: vehicle \(car.id) is player \(event.player)'s car now");
    // We were getting in too and lost: out again.
    let player = GetPlayer(this.m_game);
    if car.claimed && IsDefined(player) && IsDefined(body) && VehicleComponent.IsMountedToProvidedVehicle(this.m_game, player.GetEntityID(), body) {
      let slot = n"None";
      VehicleComponent.GetMountedSlotName(this.m_game, player, slot);
      TandemVehicles.Unseat(this.m_game, player, car.body, slot);
      TandemNative.Log(s"street: player \(event.player) had vehicle \(car.id) first: our V is out of it");
    }
    this.Unyield(car);
    if car.mine && IsDefined(body) {
      this.Evict(body, system);
    }
    if car.held && IsDefined(body) {
      body.TandemHold(false);
    }
    let adopted = new TandemAdopted();
    adopted.player = event.player;
    adopted.body = car.body;
    adopted.move = car.move;
    adopted.at = this.m_now;
    ArrayPush(this.m_adopted, adopted);
  }

  // Owner: whoever sat in a vehicle a player took is out of it, beside its
  // door, with the game's own reaction to a hijack. Each seat is read as the
  // seat check reads it (VehicleComponent.IsSlotOccupied: the mounting
  // facility's child of that slot), not through GetAllPassengers
  // (final.reds:89773, which decompiles to a read of the first mounting
  // only) and without skipping DES-managed NPCs (a driver tandem spawned):
  // the old way put no one out of a car whose seat a player's puppet then
  // found taken (traffic-host, 2026-11-21). Players' Vs and
  // puppets stay, and an NPC another game runs (our proxy of it) is its
  // owner's to move.
  // (test, street blow|park) the car a player would blow up, or put by a mine, near
  // our V: an ordinary car we run (BlowRefusal), within `within` m, one
  // standing before one driving (a driving one may leave the 120 m range
  // before it blows), the nearest first. None: why, car by car (the test
  // field's only parked car near V is Judy's van, a quest's: a car of ours
  // within 40 m was passing traffic's luck, 2026-12-05). `parked`: only a
  // car with nobody at its wheel (CarFlags' 1) and standing: a driven car
  // stopped in traffic thrown over was righted and driven on by its AI, no
  // dent on either game (proof-dents, 2026-12-21: 16777730, flags 32,
  // 5.4 m/s six seconds on); nor a car of the traffic's lanes.
  private func TestCarNear(within: Float, verb: String, parked: Bool) -> ref<TandemCar> {
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      TandemNative.Log(s"\(verb): no V of ours");
      return null;
    }
    let here = player.GetWorldPosition();
    let best: ref<TandemCar>;
    let bestScore = 0.0;
    // Cars passed over, by BlowRefusal's answer (0: none of those).
    let refused: array<Int32> = [0, 0, 0, 0, 0, 0];
    let nearest = -1.0;
    // (parked) Ordinary cars passed over for a driver or for moving.
    let driven = 0;
    let heavy = 0;
    for car in this.m_cars {
      let body = TandemTraffic.Body(this.m_game, car.body);
      let refusal = this.BlowRefusal(car, body);
      refused[refusal] += 1;
      if refusal == 0 {
        let d = Vector4.Distance(body.GetWorldPosition(), here);
        let velocity = body.GetLinearVelocity();
        let moving = Vector4.Length(velocity) > 1.0;
        // Nor a car of the traffic's lanes (a traffic slot): one stopped in
        // its lane far from V reads no driver (none mounted) and still, and
        // the traffic moves it on its rails whatever pushes it (16777586
        // drove on at 11 m/s, 16777228 never moved and was despawned with
        // two others of its road, proof-dents 2026-12-21).
        let free = (this.FlagsOf(body) & 1) != 0 && !moving && !body.IsCrowdVehicle();
        if parked && !free {
          driven += 1;
        }
        // (parked) Nor a truck or a bike: a car as a blast dents it
        // (OrdinaryCar).
        if parked && free && !TandemTraffic.OrdinaryCar(body) {
          free = false;
          heavy += 1;
        }
        // Any standing car in range before any driving one; (parked) one in
        // our view before any other: a parked car thrown out of every view
        // left our world before it landed (16777619, proof-dents
        // 2026-12-21: no longer shared, on neither game's list after).
        let score = d + (moving ? within : 0.0) + (parked && !TandemSummons.InView(this.m_game, body) ? within : 0.0);
        if nearest < 0.0 || d < nearest {
          nearest = d;
        }
        if d < within && (!parked || free) && (!IsDefined(best) || score < bestScore) {
          best = car;
          bestScore = score;
        }
      }
    }
    if !IsDefined(best) {
      let busy = parked ? s", \(driven) of them driven, moving or in a traffic lane, \(heavy) trucks or bikes" : "";
      TandemNative.Log(s"\(verb): no car within \(within) m of our V (\(ArraySize(this.m_cars)) shared: \(refused[0]) ordinary of ours\(busy), the nearest \(nearest) m off; \(refused[1]) another game's, \(refused[2]) without a body, \(refused[3]) wrecks, \(refused[4]) police or a player's, \(refused[5]) a quest's or immortal)");
    }
    return best;
  }

  // (test, street park) A car of the kind a blast is seen to dent: a car,
  // not a bike nor one of Kaukaz's trucks (Bratsk, Zeya). A Barghest
  // container truck (a Bratsk) 3 m from a mine's blast took no dent, and
  // the engine reported no deformation at all (proof-dents 2026-12-22),
  // where the same kind of mine dented a Colby and a Hella parked near it,
  // 7.85 and 5.07 on both games (pair-devices-mine 2026-12-21).
  public static func OrdinaryCar(body: ref<VehicleObject>) -> Bool {
    let record = body.GetRecord();
    if !IsDefined(record) || !IsDefined(record.Type()) || !Equals(record.Type().Type(), gamedataVehicleType.Car) {
      return false;
    }
    let model = gamedataVehicleModel.Invalid;
    if IsDefined(record.Model()) {
      model = record.Model().Type();
    }
    return NotEquals(model, gamedataVehicleModel.Bratsk) && NotEquals(model, gamedataVehicleModel.Zeya);
  }

  // Why one of ours left the share (Share): its body out of our world (the
  // crowd despawned it), its entity another car now (the crowd reused it),
  // or out of every V's reach.
  private func GoneWhy(car: ref<TandemCar>) -> String {
    let body = TandemTraffic.Body(this.m_game, car.body);
    if !IsDefined(body) {
      return s"its body is out of our world (\(this.LastSeen(car)))";
    }
    if body.GetRecordID() != car.record {
      return "its entity is another car now";
    }
    return "out of every V's reach";
  }

  // (test, street blow) its health set to none: the game burns it and blows
  // it up its own way (proof-wreck).
  public func BlowNearest(within: Float) -> Void {
    let car = this.TestCarNear(within, "street blow", false);
    let best = IsDefined(car) ? TandemTraffic.Body(this.m_game, car.body) : null;
    if !IsDefined(best) {
      return;
    }
    GameInstance.GetStatPoolsSystem(this.m_game).RequestSettingStatPoolValue(Cast<StatsObjectID>(best.GetEntityID()), gamedataStatPoolType.Health, 0.0, null);
    let at = best.GetWorldPosition();
    let player = GetPlayer(this.m_game);
    let velocity = best.GetLinearVelocity();
    TandemNative.Log(s"street blow: car \(car.id) \(TandemNames.Of(best.GetRecordID())) at \(at.X) \(at.Y) \(at.Z), \(Vector4.Distance(at, player.GetWorldPosition())) m off, \(Vector4.Length(velocity)) m/s: no health left");
  }

  // (test, street park M X Y Z) an ordinary parked car of ours within M m
  // of our V, never a lane car, a truck or a bike (TestCarNear,
  // OrdinaryCar), put at X Y Z, its yaw kept:
  // beside a mine, whose blast dents it (by hand: pair-devices-mine compares
  // the cars a blast dents where they stand). A blast and traffic's
  // crashes dented cars on both games (pair-devices-mine, pair-partner-
  // riders); a push of ours shoved one on its wheels, and one lifted to be
  // dropped hung where it was put, its physics never taken (16777536,
  // 16777713, proof-dents 2026-12-21).
  public func ParkAt(within: Float, to: Vector4) -> Void {
    let car = this.TestCarNear(within, "street park", true);
    let best = IsDefined(car) ? TandemTraffic.Body(this.m_game, car.body) : null;
    if !IsDefined(best) {
      return;
    }
    let at = best.GetWorldPosition();
    let moved = TandemVehicles.Teleport(this.m_game, best, to, Quaternion.ToEulerAngles(best.GetWorldOrientation()));
    TandemNative.Log(s"street park: car \(car.id) \(TandemNames.Of(best.GetRecordID())) from \(at.X) \(at.Y) \(at.Z) to \(to.X) \(to.Y) \(to.Z): \(moved ? "put there" : "not moved, its physics not ready")");
  }

  // (test, street blow) why a shared car is not one to blow up: 0 it is
  // (an ordinary car we run), 1 another game runs it, 2 no body here, 3 a
  // wreck, 4 a police car or one a V is getting into, 5 a quest's or one the
  // game keeps from dying (TestCar).
  private func BlowRefusal(car: ref<TandemCar>, body: ref<VehicleObject>) -> Int32 {
    if !car.mine {
      return 1;
    }
    if !IsDefined(body) {
      return 2;
    }
    if body.IsDestroyed() {
      return 3;
    }
    if (car.flags & 2) != 0 || car.claimed {
      return 4;
    }
    return this.TestCar(body) ? 0 : 5;
  }

  // The NPCs seated in the vehicles of ours we share within `range` of
  // `here`, each seat read as Seated reads it (Npcs.reds shares them with
  // their vehicle: RefreshSeated). Reads only.
  public func OurRiders(here: Vector4, range: Float) -> array<ref<NPCPuppet>> {
    let riders: array<ref<NPCPuppet>>;
    for car in this.m_cars {
      let body = car.mine ? TandemTraffic.Body(this.m_game, car.body) : null;
      if IsDefined(body) && Vector4.Distance(body.GetWorldPosition(), here) <= range {
        this.RidersOf(body, riders);
      }
    }
    return riders;
  }

  // The NPCs seated in the cars of ours whose riders were last asked for
  // near another V (Riders), read every NPC round rather than twice a
  // second: they came for a partner a car passes, and a rider shared half
  // a second late was seated on its game after the car had gone by
  // (pair-partner-riders, 2026-12-06). Reads only.
  public func AskedRiders() -> array<ref<NPCPuppet>> {
    let riders: array<ref<NPCPuppet>>;
    for id in this.m_askedBodies {
      let body = TandemTraffic.Body(this.m_game, id);
      if IsDefined(body) {
        this.RidersOf(body, riders);
      }
    }
    return riders;
  }

  // Each NPC in the world seated in `body`, seat by seat, into `riders`.
  private func RidersOf(body: ref<VehicleObject>, out riders: array<ref<NPCPuppet>>) -> Void {
    let mounting = GameInstance.GetMountingFacility(this.m_game);
    let seats: array<wref<VehicleSeat_Record>>;
    VehicleComponent.GetSeats(this.m_game, body, seats);
    for seat in seats {
      let slotId: MountingSlotId;
      slotId.id = seat.SeatName();
      let info = mounting.GetMountingInfoSingleWithIds(EntityID.FromHash(0ul), body.GetEntityID(), slotId);
      let npc = EntityID.IsDefined(info.childId) ? GameInstance.FindEntityByID(this.m_game, info.childId) as NPCPuppet : null;
      if IsDefined(npc) {
        ArrayPush(riders, npc);
      }
    }
  }

  // (test, street list) how many seats of this body hold an NPC or a V in
  // the world (`inWorld`), or one mounted there whose body is not in it: a
  // crowd car's rider the engine keeps detached while the car is far from
  // our camera, shown by nobody (FindEntityByID does not find it; the
  // owner cannot share it; engine/traffic-police.md §13.217).
  private func Seated(body: ref<VehicleObject>, inWorld: Bool) -> Int32 {
    let seats: array<wref<VehicleSeat_Record>>;
    VehicleComponent.GetSeats(this.m_game, body, seats);
    let mounting = GameInstance.GetMountingFacility(this.m_game);
    let taken = 0;
    for seat in seats {
      let slotId: MountingSlotId;
      slotId.id = seat.SeatName();
      let info = mounting.GetMountingInfoSingleWithIds(EntityID.FromHash(0ul), body.GetEntityID(), slotId);
      if EntityID.IsDefined(info.childId) && Equals(IsDefined(GameInstance.FindEntityByID(this.m_game, info.childId)), inWorld) {
        taken += 1;
      }
    }
    return taken;
  }

  private func Evict(body: ref<VehicleObject>, system: ref<TandemSystem>) -> Void {
    let seats: array<wref<VehicleSeat_Record>>;
    VehicleComponent.GetSeats(this.m_game, body, seats);
    let npcs = IsDefined(system) ? system.Npcs() : null;
    let mounting = GameInstance.GetMountingFacility(this.m_game);
    let side = 0.0;
    let evicted = 0;
    for seat in seats {
      let slot = seat.SeatName();
      let slotId: MountingSlotId;
      slotId.id = slot;
      // (child, parent, slot): no child, this vehicle's slot.
      let info = mounting.GetMountingInfoSingleWithIds(EntityID.FromHash(0ul), body.GetEntityID(), slotId);
      let npc = EntityID.IsDefined(info.childId) ? GameInstance.FindEntityByID(this.m_game, info.childId) as ScriptedPuppet : null;
      if IsDefined(npc) {
        let shared = IsDefined(npcs) ? npcs.NpcOf(npc.GetEntityID()) : 0u;
        if npc.IsPlayer() || (IsDefined(system) && system.PlayerOfPuppet(npc.GetEntityID()) != 0u) {
          TandemNative.Log(s"street: a player stays in \(NameToString(slot))");
        } else if shared != 0u && !npcs.Owns(shared) {
          TandemNative.Log(s"street: npc \(shared) in \(NameToString(slot)) is another game's: left to its owner");
        } else {
          side += 1.0;
          this.PutOut(npc, body, slot, side);
          let hijack = new VehicleHijackEvent();
          hijack.driverAllowedToGetAggressive = VehicleComponent.IsDriverSlot(slot);
          npc.QueueEvent(hijack);
          evicted += 1;
          let watched = new TandemEvicted();
          watched.npc = npc.GetEntityID();
          watched.vehicle = body.GetEntityID();
          watched.slot = slot;
          watched.until = this.m_now + TandemTraffic.EvictWatch();
          ArrayPush(this.m_evicted, watched);
          TandemNative.Log(s"street: \(TandemNames.Of(npc.GetRecordID())) put out of \(NameToString(slot))");
        }
      }
    }
    if evicted == 0 {
      TandemNative.Log(s"street: nobody to put out of the vehicle taken (\(ArraySize(seats)) seats)");
    }
    body.QueueEvent(new StealVehicleEvent());
  }

  // Out of its seat and beside the car's left side, `side` places along.
  private func PutOut(npc: ref<ScriptedPuppet>, body: ref<VehicleObject>, slot: CName, side: Float) -> Void {
    TandemVehicles.Unseat(this.m_game, npc, body.GetEntityID(), slot);
    let spot = body.GetWorldPosition() - body.GetWorldRight() * (1.6 + 0.6 * side);
    GameInstance.GetTeleportationFacility(this.m_game).Teleport(npc, spot, Quaternion.ToEulerAngles(body.GetWorldOrientation()));
  }

  // A proxy no longer shown. Deleted when nobody ever sat in it, else kept
  // for the next vehicle of its record (a body that has had an occupant
  // must not be deleted, §13.6); a body of our own world stays (and a crowd
  // car we held drives on).
  private func Retire(car: ref<TandemCar>) -> Void {
    let gone = TandemTraffic.Body(this.m_game, car.body);
    if IsDefined(gone) && !car.own && TandemSight.Seen(this.m_game, gone, 1.5, 2.5) {
      this.m_popOut += 1;
    }
    if car.held {
      let body = TandemTraffic.Body(this.m_game, car.body);
      if IsDefined(body) {
        body.TandemHold(false);
      }
      car.held = false;
    }
    // No proxy any more: its life is its own again (Spare; a body of our
    // own world, a placed car, kept the proxy's immortality after the
    // session, and one kept for reuse stood there indestructible). One our
    // V got into (`claimed`: retired by a TrafficGone away or removed that
    // crossed our claim, or the session's end) is our V's car from now on,
    // mortal as any (it kept the proxy's god mode for good: an
    // indestructible car).
    if IsDefined(gone) {
      TandemTraffic.Spare(this.m_game, gone, false);
    }
    // Someone mounted in it (IMountingFacility.IsMountedToAnything asks
    // whether its argument is mounted as a child, which a car never is).
    let occupied = IsDefined(gone) && this.Seated(gone, true) + this.Seated(gone, false) > 0;
    // traffic::RetireStep: 1 kept for the next of its record, 2 deleted.
    let step = TandemTrafficRules.RetireStep(car.own, EntityID.IsDefined(car.body), GameInstance.GetDynamicEntitySystem().IsManaged(car.body), car.seated, car.claimed, occupied);
    if step == 1 {
      // Never deleted at once (a car deleted just after an unmount froze the
      // game, engine/vehicles.md §13.6, §13.416): the leftovers' gated
      // removal, once settled and out of sight. Kept until the session's
      // end instead, it stood on one game alone, shared with nobody.
      let system = TandemSystem.Of(this.m_game);
      if IsDefined(system) {
        system.Leftovers().AddSpare(car.body, car.record, system.Now());
      }
    } else if step == 2 {
      TandemEntities.Delete(car.body);
    }
  }

  private func OnStatus(event: TandemStreetEvent) -> Void {
    let car = this.Find(event.id);
    if !IsDefined(car) || car.mine {
      return;
    }
    car.health = event.amount;
    // The lasting flags follow; what a vehicle is (police) stays.
    car.flags = (car.flags & 2) | (event.flags & 253);
    if car.ready {
      let body = TandemTraffic.Body(this.m_game, car.body);
      if IsDefined(body) {
        this.Show(car, body, false);
      }
    }
  }

  // A body of our own world taken for another game's vehicle (TakeAsBody) gets
  // its owner's look: it was shown as ready at once, so Show never put it on,
  // and one in six of them kept a paint of its own (37 of 672 cars listed on
  // both games, 2026-12-27). One body at a time, half a second apart: an
  // arrival takes dozens in one tick. Not while somebody sits in it: the
  // engine sets a car's riders up with its look (§13.217).
  private func Repaint(car: ref<TandemCar>, body: ref<VehicleObject>) -> Void {
    if this.m_now - this.m_repaintedAt < 0.5 && this.m_now >= this.m_repaintedAt {
      return;
    }
    let mine = TandemCarLooks.Drawn(body);
    if !TandemTrafficRules.TakesLook(true, car.own, IsNameValid(car.appearance), NotEquals(car.appearance, mine)) {
      car.repaintAt = 0.0;
    } else if this.Occupied(body) {
      car.repaintAt = this.m_now + 2.0;
    } else {
      car.repaintAt = 0.0;
      this.m_repaintedAt = this.m_now;
      body.ScheduleAppearanceChange(car.appearance);
      TandemNative.LogDebug(s"street: vehicle \(car.id) takes its owner's look \(NameToString(car.appearance)) (ours \(NameToString(mine)))");
    }
  }

  // Proxies: the body as the owner says it stands. `joining`: it stood so
  // before we saw it (a wreck is put there, not blown up again).
  private func Show(car: ref<TandemCar>, body: ref<VehicleObject>, joining: Bool) -> Void {
    let pools = GameInstance.GetStatPoolsSystem(this.m_game);
    let id = Cast<StatsObjectID>(body.GetEntityID());
    let destroyed = (car.flags & 4) != 0;
    // Its owner's look (paint, a wreck's own): a body we reused, our own
    // instance of a placed car or a wreck we put there has ours otherwise
    // (an overturned wreck yellow here and red on its owner's, 2026-11-23).
    let mine = TandemCarLooks.Drawn(body);
    // Its end is its owner's word: here it shows damage (smoke, fire) and
    // never dies by itself, as the game keeps a quest's car (its record's
    // Immortal tag, VehicleComponent.SetImmortalityMode). A crash into our
    // world's cars or a fire burnt proxies out here only, their wrecks and
    // parts on one screen (2026-11-22).
    TandemTraffic.Spare(this.m_game, body, !destroyed);
    // Only on our own instance of a placed car (a spawned body has its
    // owner's look from its spec, a reused one is of the same look).
    if TandemTrafficRules.TakesLook(joining, car.own, IsNameValid(car.appearance), NotEquals(car.appearance, mine)) {
      body.ScheduleAppearanceChange(car.appearance);
      TandemNative.LogDebug(s"street: vehicle \(car.id) takes its owner's look \(NameToString(car.appearance)) (ours \(NameToString(mine)))");
    }
    // traffic::WreckStep: 1 a wreck put there, 2 blown up, 3 its health.
    let wreck = TandemTrafficRules.WreckStep(destroyed, car.wrecked, joining);
    if wreck == 1 {
      car.wrecked = true;
      let state = body.GetVehiclePS();
      if IsDefined(state) {
        state.SetIsDestroyed(true);
      }
      // The wreck's look is its owner's, when it said one.
      let record = body.GetRecord();
      let look = IsDefined(record) ? record.DestroyedAppearance() : n"None";
      if TandemTrafficRules.WreckLook(IsNameValid(look), IsNameValid(car.appearance)) {
        body.ScheduleAppearanceChange(look);
      }
      TandemNative.Log(s"street: vehicle \(car.id) is a wreck");
    } else if wreck == 2 {
      car.wrecked = true;
      // Out of our kinematic hold first (TandemVehicleMoves.Unhold).
      let system = TandemSystem.Of(this.m_game);
      if IsDefined(system) {
        system.Moves().Unhold(car.move, body.GetEntityID());
      }
      // The game's own end of a vehicle: explosion, fire, sound, wreck.
      pools.RequestSettingStatPoolMinValue(id, gamedataStatPoolType.Health, null);
      TandemNative.Log(s"street: vehicle \(car.id) blows up");
    } else if wreck == 3 {
      // Its health shows by itself (smoke, then fire: the game's damage stages).
      pools.RequestSettingStatPoolValue(id, gamedataStatPoolType.Health, TandemTrafficRules.ShownHealth(car.health), null, true);
    }
    let siren = (car.flags & 16) != 0;
    if NotEquals(siren, car.siren) {
      car.siren = siren;
      body.ToggleSiren(siren);
    }
    let lamps = TandemTrafficRules.Lamps(car.flags);
    if TandemTrafficRules.LampsSay(lamps, car.lamps, destroyed, this.m_lampsOff) {
      car.lamps = lamps;
      TandemTraffic.SetHeadlights(body, lamps == 2);
    }
  }

  // ---- hand-overs (traffic.md, "Who owns an area") ----

  // The host asks us to give one of ours to `to` (our V is leaving it, theirs
  // is near). Its state is read and our body stays as its proxy: nothing
  // pops. Not while a player is getting in, nor while our V is elsewhere.
  private func OnGive(event: TandemStreetEvent) -> Void {
    let car = this.Find(event.id);
    let body = IsDefined(car) ? TandemTraffic.Body(this.m_game, car.body) : null;
    let player = GetPlayer(this.m_game);
    let boarded = IsDefined(body) && IsDefined(player) && VehicleComponent.IsMountedToProvidedVehicle(this.m_game, player.GetEntityID(), body);
    // Not one our V drives remotely either (the host hands it to nobody
    // then: remote-views.md; a word that crossed its start).
    let remote = IsDefined(body) && body.IsVehicleRemoteControlled();
    if !IsDefined(car) || !IsDefined(body) || TandemTrafficRules.CarGiveRefused(car.mine, car.claimed, boarded, remote, ArrayContains(this.m_taken, car.body), TandemElsewhere.AwayFromBody(this.m_game)) {
      TandemStreet.Answer(event.id, false);
      TandemNative.Log(s"street: handover of vehicle \(event.id) to player \(event.player) refused");
      return;
    }
    // A crowd car our traffic system drives stays ours: it keeps it in its
    // lane whatever moves it, so our body could not follow its new owner
    // (traffic::StaysInOurTraffic). So does an AV of our world: our game
    // flies it on its own path, which the taker's spawned body would not
    // (it stood still in the sky, pair-partner-riders 2026-12-23). The host
    // asks again later; the taker shows it meanwhile. Given only when the
    // taker drives it remotely.
    if TandemTrafficRules.StaysInOurTraffic(body.IsCrowdVehicle() || IsDefined(body as AVObject), GameInstance.GetDynamicEntitySystem().IsManaged(car.body), TandemTraffic.DrivesRemotely(event.player, car.id)) {
      TandemStreet.Answer(event.id, false);
      this.m_keptInTraffic += 1;
      TandemNative.LogDebug(s"street: vehicle \(event.id) stays ours: our game moves it (its lane or its path; player \(event.player) shows it)");
      return;
    }
    let pools = GameInstance.GetStatPoolsSystem(this.m_game);
    let health = pools.GetStatPoolValue(Cast<StatsObjectID>(car.body), gamedataStatPoolType.Health, true) / 100.0;
    let flags = this.FlagsOf(body);
    let at = body.GetWorldPosition();
    TandemStreet.Give(car.id, event.player, at, body.GetWorldOrientation(), body.GetLinearVelocity(), health, flags);
    // Our body is its proxy from now on.
    this.BecomeProxy(car, body);
    this.m_given += 1;
    TandemNative.Log(s"street: handover out: vehicle \(car.id) to player \(event.player), health \(health), flags \(flags)");
  }

  // A vehicle we ran is another game's now: our body stays as its proxy.
  // A car of our crowd is held out of its lane (the traffic system would
  // drive it against the new owner's states).
  private func BecomeProxy(car: ref<TandemCar>, body: ref<VehicleObject>) -> Void {
    this.Unyield(car);
    car.joins = false;
    car.mine = false;
    car.ready = true;
    car.givenAt = this.m_now;
    car.wrecked = body.IsDestroyed();
    TandemTraffic.Spare(this.m_game, body, !car.wrecked);
    car.health = 1.0;
    let at = body.GetWorldPosition();
    car.x = at.X;
    car.y = at.Y;
    car.z = at.Z;
    if !GameInstance.GetDynamicEntitySystem().IsManaged(car.body) {
      car.own = true;
      if body.IsCrowdVehicle() {
        body.TandemHold(true);
        car.held = true;
      }
    }
  }

  // Why a vehicle handed to us cannot be run here ("" if it can): no body
  // of it here, or our V away from its body; or an AV whose body we
  // spawned (a proxy): nothing flies it on a path here, it would stand
  // still in the sky (pair-partner-riders 2026-12-23), unless our V drives
  // it remotely.
  private func NotRunHere(car: ref<TandemCar>, body: ref<VehicleObject>) -> String {
    if !IsDefined(car) || !IsDefined(body) || TandemElsewhere.AwayFromBody(this.m_game) {
      return "no body here";
    }
    if IsDefined(body as AVObject) && GameInstance.GetDynamicEntitySystem().IsManaged(car.body) && !body.IsVehicleRemoteControlled() {
      return "an AV our copy cannot fly";
    }
    return "";
  }

  // A car handed to us whose spot is that of one of our own world we run
  // already (it was moved, its game's world was read anew, and we announced
  // our copy at the old place): one car, ours its body now, where it was moved
  // to; what we announced leaves the share. A wreck, or one with somebody in
  // it, keeps the body that shows it: ours goes from our world (Doubled; known
  // limit: not a quest's, which nothing of ours takes out).
  private func JoinOurs(car: ref<TandemCar>, body: ref<VehicleObject>) -> ref<VehicleObject> {
    let ours = this.OursAtSpot(car);
    let own = IsDefined(ours) ? TandemTraffic.Body(this.m_game, ours.body) : null;
    let entities = GameInstance.GetDynamicEntitySystem();
    if !IsDefined(own) || !entities.IsManaged(car.body) || this.Occupied(own) {
      return body;
    }
    let keeps = this.KeepsBody(car, body);
    if keeps && !this.OneSided(own, ours.body, entities) {
      return body;
    }
    this.Unyield(ours);
    // (At once: bodiless in the share, it would be handed to a partner near.)
    this.Forget(ours.id);
    TandemStreet.SendGone(ours.id, 0);
    if keeps {
      TandemNative.Log(s"street: vehicle \(car.id) handed to us is vehicle \(ours.id) of ours, a wreck or taken: ours goes");
      return body;
    }
    this.TakeOver(car, own, body);
    TandemNative.Log(s"street: vehicle \(car.id) handed to us is vehicle \(ours.id) of ours, moved: one car now");
    return own;
  }

  // No other body can stand in for its own: a wreck, or somebody sits in it.
  private func KeepsBody(car: ref<TandemCar>, body: ref<VehicleObject>) -> Bool {
    return (car.flags & 4) != 0 || this.Occupied(body);
  }

  // One of our crowd's parked and empty, shared by nobody, whose spot is that of a car
  // that stands here on another body and keeps it (KeepsBody; one we run and
  // that is hurt too, TakesOver): the same car twice. Ours goes, seen or not.
  private func Doubled(vehicle: ref<VehicleObject>, body: EntityID, at: Vector4, entities: ref<DynamicEntitySystem>) -> Bool {
    let twin = this.OtherAtSpot(vehicle.GetRecordID(), body, at);
    let there = IsDefined(twin) ? TandemTraffic.Body(this.m_game, twin.body) : null;
    if !IsDefined(there) || !(twin.mine && twin.health < 1.0 || this.KeepsBody(twin, there)) {
      return false;
    }
    // (Parked and empty: one that drives by has no spot, SpotOf gave the
    // place it passes.)
    return this.StandsParked(vehicle, body) && !this.Occupied(vehicle) && this.OneSided(vehicle, body, entities);
  }

  // The car of `record` on another body that was parked where `body` was.
  private func OtherAtSpot(record: TweakDBID, body: EntityID, at: Vector4) -> ref<TandemCar> {
    let spot = EntityID.FromHash(0ul);
    let read = false;
    for car in this.m_cars {
      if car.record == record && car.body != body {
        if !read {
          spot = this.SpotOf(body, true, at);
          read = true;
        }
        if TandemTrafficRules.SameSpot(car.spot, spot) {
          return car;
        }
      }
    }
    return null;
  }

  private func Occupied(body: ref<VehicleObject>) -> Bool {
    return body.IsVehicleRemoteControlled() || this.PlayerIn(body) || this.Seated(body, true) + this.Seated(body, false) > 0;
  }

  // Another car we run, of `car`'s spot and record.
  private func OursAtSpot(car: ref<TandemCar>) -> ref<TandemCar> {
    for other in this.m_cars {
      let ours = other.mine && other.id != car.id && other.record == car.record;
      if ours && TandemTrafficRules.SameSpot(car.spot, other.spot) && !ArrayContains(this.m_taken, other.body) {
        return other;
      }
    }
    return null;
  }

  // A vehicle we showed is ours to run from now on (handed over, or
  // inherited from an owner that is gone): the giver's state goes on our
  // body, which drives on. Same body: nothing pops.
  private func OnTake(told: TandemStreetEvent) -> Void {
    let event = told;
    let speed = TandemTraffic.StreetSpeed(Vector4(event.dx, event.dy, event.dz, 0.0), event.flags);
    if speed.X != event.dx || speed.Y != event.dy {
      TandemNative.Log(s"street: vehicle \(event.id) handed over at \(Vector4.Length(Vector4(event.dx, event.dy, event.dz, 0.0))) m/s, no speed of a street's: taken at \(Vector4.Length(speed)) m/s");
      event.dx = speed.X;
      event.dy = speed.Y;
      event.dz = speed.Z;
    }
    let car = this.Find(event.id);
    let body = IsDefined(car) ? TandemTraffic.Body(this.m_game, car.body) : null;
    let why = this.NotRunHere(car, body);
    if NotEquals(why, "") {
      // Nothing here to run: its giver takes it back (traffic::GoesBackToGiver)
      // and the host shows it here again, or it goes for everyone rather
      // than stay with an owner that does not run it (one inherited from
      // a player that is gone).
      if IsDefined(car) {
        this.Forget(car.id);
        this.Retire(car);
      }
      TandemStreet.Answer(event.id, false);
      TandemNative.Log(s"street: handover in: vehicle \(event.id) from player \(event.player) refused, \(why)");
      return;
    }
    car.mine = true;
    car.joins = false;
    car.seen = true;
    car.claimed = false;
    car.givenAt = 0.0;
    car.flags = event.flags;
    car.health = event.amount;
    TandemTraffic.Spare(this.m_game, body, false);
    body = this.JoinOurs(car, body);
    let inherited = (event.reason & 16) != 0;
    // Given to us because our V drives it remotely (remote-views.md): it is
    // where we drive it already, and our V's hands drive it, not traffic.
    let remote = body.IsVehicleRemoteControlled();
    if remote {
      let system = TandemSystem.Of(this.m_game);
      if IsDefined(system) {
        system.Moves().ReleaseBody(body.GetEntityID());
      }
      body.PhysicsWakeUp();
    } else if !inherited {
      // Where the giver left it (our proxy was drawn a little in the past).
      TandemVehicles.Teleport(this.m_game, body, Vector4(event.x, event.y, event.z, 1.0), Quaternion.ToEulerAngles(Quaternion(event.i, event.j, event.k, event.r)));
    }
    let pools = GameInstance.GetStatPoolsSystem(this.m_game);
    if (event.flags & 4) == 0 {
      pools.RequestSettingStatPoolValue(Cast<StatsObjectID>(car.body), gamedataStatPoolType.Health, TandemTrafficRules.ShownHealth(event.amount), null, true);
    }
    if car.held {
      // One of our own crowd's, given and back: into its lane again.
      body.TandemHold(false);
      car.held = false;
    } else if TandemTrafficRules.DrivesOn(event.flags, remote) {
      // A car on the move with a driver: it keeps the giver's speed and
      // joins our traffic (as a cab does when it goes free, final.reds:217147).
      this.JoinLane(car, body, Vector4(event.x, event.y, event.z, 1.0), Vector4(event.dx, event.dy, event.dz, 0.0));
    }
    car.own = false;
    car.takenAt = this.m_now;
    car.shovedAt = 0.0;
    // Told from where its giver left it.
    car.toldFrom = Vector4(event.x, event.y, event.z, 1.0);
    car.toldExact = TandemClock.WorldSeconds(this.m_game);
    car.toldVelocity = Vector4(event.dx, event.dy, event.dz, 0.0);
    car.toldWay = Vector4(event.dx, event.dy, event.dz, 1.0);
    car.toldOff = Vector4(0.0, 0.0, 0.0, 0.0);
    TandemStreet.Answer(event.id, true);
    this.m_taken2 += 1;
    TandemNative.Log(s"street: handover in: vehicle \(car.id) from player \(event.player)\(inherited ? " (inherited)" : "")\(remote ? " (our V drives it remotely)" : ""), health \(event.amount), \(Vector4.Length(Vector4(event.dx, event.dy, event.dz, 0.0))) m/s");
  }

  // A car handed to us goes into our lanes (TandemDriveOn): at once, or, when
  // it stands out of our sight and a car or a V is close ahead of it, once the
  // way is clear (traffic::JoinsNow): the engine puts it on its lane some
  // metres ahead, whoever stands there. One we see drives off by itself, a
  // wreck ahead or not, as any car of the game's.
  private func JoinLane(car: ref<TandemCar>, body: ref<VehicleObject>, at: Vector4, velocity: Vector4) -> Void {
    let waited = car.joins;
    car.joins = !this.DrivesOntoItsLane(body) && !TandemTrafficRules.JoinsNow(Vector4.Length(velocity), at, body.GetWorldForward(), body.GetWorldRight(), this.Around(car));
    car.joinAt = this.m_now;
    if !car.joins {
      body.TandemDriveOn(velocity);
    }
    if NotEquals(waited, car.joins) {
      TandemNative.LogDebug(s"street: vehicle \(car.id) \(car.joins ? "waits: the way ahead of it is taken" : "joins its lane, the way ahead clear")");
    }
  }

  // In our V's sight within 40 m, or by it, the engine has never put a joining
  // car farther on: it drives (research traffic-police.md §13.561).
  private func DrivesOntoItsLane(body: ref<VehicleObject>) -> Bool {
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return false;
    }
    let off = Vector4.Distance(player.GetWorldPosition(), body.GetWorldPosition());
    return off < 15.0 || off < 40.0 && TandemSummons.InView(this.m_game, body);
  }

  // (ours) One that waits asks again twice a second; a wreck, or one whose
  // driver got out, a player's or driven remotely, no more.
  private func JoinWaiting(car: ref<TandemCar>, body: ref<VehicleObject>, flags: Int32, taken: Bool) -> Void {
    if !car.joins {
      return;
    }
    if taken || car.claimed || body.IsVehicleRemoteControlled() || TandemTrafficRules.JoinOff(flags) {
      car.joins = false;
    } else if this.m_now - car.joinAt >= 0.5 {
      this.JoinLane(car, body, body.GetWorldPosition(), Vector4(0.0, 0.0, 0.0, 0.0));
      if car.joins {
        this.GiveToWhoSees(car, body, flags);
      }
    }
  }

  // One that still waits, unseen by our V, before a partner that looks at it:
  // that partner's game takes it. Its camera sees it, so there it drives onto its
  // lane (DrivesOntoItsLane), whatever stands ahead; here the engine would
  // put it into that. Not one that came to us in the last 10 s.
  private func GiveToWhoSees(car: ref<TandemCar>, body: ref<VehicleObject>, flags: Int32) -> Void {
    let system = TandemSystem.Of(this.m_game);
    if !IsDefined(system) || this.m_now - car.takenAt < 10.0 && this.m_now >= car.takenAt {
      return;
    }
    let at = body.GetWorldPosition();
    let others = system.PuppetPlayers();
    for other in others {
      let puppet = system.PuppetOf(other);
      if IsDefined(puppet) && TandemTrafficRules.LooksAt(puppet.GetWorldPosition(), TandemNative.RemoteYaw(other), at) {
        let health = GameInstance.GetStatPoolsSystem(this.m_game).GetStatPoolValue(Cast<StatsObjectID>(car.body), gamedataStatPoolType.Health, true) / 100.0;
        // (Its driver may be out of it by the engine's word, far from our
        // camera: given as one that drives, LostFlags.)
        TandemStreet.Give(car.id, other, at, body.GetWorldOrientation(), Vector4(0.0, 0.0, 0.0, 0.0), health, TandemTraffic.LostFlags(true, flags));
        this.BecomeProxy(car, body);
        this.m_given += 1;
        TandemNative.Log(s"street: vehicle \(car.id) waits with the way ahead taken: handed to player \(other), who sees it");
        return;
      }
    }
  }

  // Where every other car we know stands, and every V.
  private func Around(car: ref<TandemCar>) -> array<Vector4> {
    let others: array<Vector4>;
    for other in this.m_cars {
      if other.id != car.id && (other.x != 0.0 || other.y != 0.0) {
        ArrayPush(others, Vector4(other.x, other.y, other.z, 1.0));
      }
    }
    let player = GetPlayer(this.m_game);
    if IsDefined(player) {
      ArrayPush(others, player.GetWorldPosition());
    }
    let system = TandemSystem.Of(this.m_game);
    if IsDefined(system) {
      let players = system.PuppetPlayers();
      for one in players {
        let puppet = system.PuppetOf(one);
        if IsDefined(puppet) {
          ArrayPush(others, puppet.GetWorldPosition());
        }
      }
    }
    return others;
  }

  // Whoever runs a vehicle changed. Ours without our giving it (our world
  // was rebuilt, an heir near it took it): our body is its proxy now.
  private func OnOwner(event: TandemStreetEvent) -> Void {
    let car = this.Find(event.id);
    if !IsDefined(car) || !car.mine || event.player == this.m_you {
      return;
    }
    let body = TandemTraffic.Body(this.m_game, car.body);
    if IsDefined(body) {
      this.BecomeProxy(car, body);
    } else {
      car.mine = false;
      car.ready = false;
    }
    TandemNative.Log(s"street: vehicle \(car.id) is no longer ours (now player \(event.player)'s)");
  }

  // ---- proxies follow ----

  // A proxy's body newly ready that comes in our sight within 50 m: drawn in
  // by the game's dissolve (traffic.md, "Coming into sight"). Looked for on
  // each tick for a second (traffic::SightPending): on its first frame a body
  // may not stand where its owner says yet.
  private func ComingInSight(car: ref<TandemCar>, body: ref<VehicleObject>) -> Void {
    if TandemSight.Seen(this.m_game, body, 1.5, 2.5) {
      car.sightPending = false;
      this.m_popIn += 1;
      if TandemTraffic.DissolveIn(body) {
        this.m_dissolved += 1;
      }
    } else if !TandemTrafficRules.SightPending(this.m_now - car.readyAt) {
      car.sightPending = false;
    }
  }

  private func Drive() -> Void {
    let system = TandemSystem.Of(this.m_game);
    if !IsDefined(system) {
      return;
    }
    // (A car's own world matters only while ours is slowed.)
    let times = GameInstance.GetTimeSystem(this.m_game);
    let slowed = IsDefined(times) && times.IsTimeDilationActive();
    for car in this.m_cars {
      if !car.mine && !car.claimed {
        let body = TandemTraffic.Body(this.m_game, car.body);
        // A proxy just spawned is found before it is attached, and its
        // components are set up by the attach: ToggleHorn on it read a null
        // (a guest's script thread, 2026-12-20; research vehicles.md
        // §13.417). It is ready once attached.
        if IsDefined(body) && !body.IsAttached() {
          body = null;
        }
        // Our V drives it remotely (the take control quickhack): ours to
        // move until the host hands it to us (remote-views.md), a frame or
        // two; never pulled back to its owner's states meanwhile.
        if IsDefined(body) && body.IsVehicleRemoteControlled() {
          if !car.remote {
            car.remote = true;
            system.Moves().ReleaseBody(body.GetEntityID());
            body.PhysicsWakeUp();
            TandemNative.Log(s"street: our V drives vehicle \(car.id) remotely: no longer moved to its owner's states");
          }
          body = null;
        } else if car.remote {
          car.remote = false;
        }
        if IsDefined(body) {
          if !car.ready {
            car.ready = true;
            car.readyAt = this.m_now;
            car.sightPending = !car.own && !car.reclaimed;
            this.Show(car, body, true);
            car.signals = 0;
            // (read by tools/run-judge.py)
            TandemNative.LogDebug(s"street: vehicle \(car.id)'s body is here");
          }
          if car.sightPending {
            this.ComingInSight(car, body);
          }
          if car.repaintAt > 0.0 && this.m_now >= car.repaintAt {
            this.Repaint(car, body);
          }
          this.FollowSignals(car, body);
          // The game sets a copy's lights up after it came (and its own
          // state may darken them): checked against the owner's every 2 s.
          if TandemTrafficRules.LampsCheck(this.m_lampsOff, car.lampsAt, this.m_now, car.flags) {
            car.lampsAt = this.m_now;
            let lit = (car.flags & 32) != 0;
            if NotEquals(TandemTraffic.HeadlightsOn(body), lit) {
              TandemTraffic.SetHeadlights(body, lit);
            }
          }
          let at = TandemStreet.Position(car.id);
          // By the engine's kinematic move, a teleport for a jump; a car at
          // rest where its owner says is left alone (TandemVehicleMoves.MoveBody).
          if at.W != 0.0 {
            car.x = at.X;
            car.y = at.Y;
            car.z = at.Z;
            at.W = 1.0;
            if !IsDefined(car.move) {
              car.move = new TandemMoved();
              car.move.players = true;
            }
            car.move.worldRate = slowed ? TandemStreet.WorldRate(car.id) : 0.0;
            system.Moves().MoveBody(car.move, body, at, TandemStreet.Orientation(car.id));
          } else {
            system.Moves().SettleBody(car.move, body);
          }
        }
      }
    }
  }

  // Once a second: our proxies against the session's record
  // (docs/ARCHITECTURE.md, Consistency). A vehicle shared with no proxy is
  // spawned; a proxy its owner no longer shares goes; a proxy whose body is
  // gone (streamed out, our fast travel) is spawned again.
  private func Check() -> Void {
    this.ForgetSpots();
    this.ForgetLeft();
    // Our world rebuilt (a fast travel, a respawn, a time skip; as the NPCs'
    // check, Npcs.reds): the bodies it took with it come back as the first
    // of their kind, no fallback (15 after our own fast travel, regroup
    // 2026-11-27).
    let rebuilds = TandemSync.Rebuilds();
    if rebuilds != this.m_streetRebuilds {
      this.m_streetRebuilds = rebuilds;
      this.m_rebuiltAt = this.m_now;
    }
    let rebuilt = TandemTrafficRules.Rebuilt(this.m_rebuiltAt, this.m_now);
    // The shown list and who runs each from one snapshot of the session's
    // record (TandemStreet.Record): Shared() then RunBy() were two, and the
    // net thread could replace the record between them.
    let record = TandemStreet.Record();
    let ids: array<Uint32>;
    let known: array<Uint32>;
    let owners: array<Uint32>;
    for entry in record {
      ArrayPush(known, entry.id);
      ArrayPush(owners, entry.owner);
      if entry.shown {
        ArrayPush(ids, entry.id);
        let car = this.Find(entry.id);
        if !IsDefined(car) {
          this.CheckMissing(entry);
        } else if TandemTrafficRules.ProxyChecked(car.mine, car.claimed, car.own, IsDefined(TandemTraffic.Body(this.m_game, car.body))) {
          this.CheckBody(car, rebuilt);
        }
      }
    }
    // What is no longer missing is forgotten.
    let keptIds: array<Uint32>;
    let keptSince: array<Float>;
    let i = 0;
    while i < ArraySize(this.m_missingIds) {
      let id = this.m_missingIds[i];
      if TandemTrafficRules.StillMissing(ArrayContains(ids, id), IsDefined(this.Find(id))) {
        ArrayPush(keptIds, id);
        ArrayPush(keptSince, this.m_missingSince[i]);
      }
      i += 1;
    }
    this.m_missingIds = keptIds;
    this.m_missingSince = keptSince;
    // A proxy of a vehicle no longer shared (its removal was lost). Ours are
    // never in the list (we run them); nor is one we gave a moment ago, as
    // the record may say yet (JustGiven, kept until the one snapshot has run
    // in game).
    let orphans: array<ref<TandemCar>>;
    for car in this.m_cars {
      let at = ArrayFindFirst(known, car.id);
      let runBy = at >= 0 ? owners[at] : 0u;
      if !this.JustGiven(car) && TandemTrafficRules.Orphaned(car.mine, ArrayContains(ids, car.id), car.claimed, runBy, this.m_you) {
        ArrayPush(orphans, car);
      }
    }
    for car in orphans {
      this.Forget(car.id);
      this.Retire(car);
      TandemNative.Log(s"street: check: vehicle \(car.id) is no longer shared: proxy removed");
    }
    // (Our own crowd's vehicles where another game runs the street are
    // held back and counted in Share.)
  }

  // One whose body became its proxy within the last second (BecomeProxy: a
  // give, or taken from us): the record the scripts read (Shared, then
  // RunBy, from snapshots the net thread replaces meanwhile; one snapshot
  // since, TandemStreet.Record) may not show
  // it yet, and it read as an orphan in the very tick it was given: our
  // own car left in the world untracked, its proxy spawned again 3 s later
  // (2 of 12 handovers, fixj 2026-12-23). Only that judgement waits: one
  // gone for real goes by its TrafficGone, an orphan still after it.
  private func JustGiven(car: ref<TandemCar>) -> Bool {
    return car.givenAt > 0.0 && this.m_now >= car.givenAt && this.m_now - car.givenAt < 1.0;
  }

  // A vehicle shared with no proxy (Check): noted, then spawned after
  // kMissingFor.
  private func CheckMissing(entry: TandemStreetCar) -> Void {
    let i = ArrayFindFirst(this.m_missingIds, entry.id);
    if i < 0 {
      ArrayPush(this.m_missingIds, entry.id);
      ArrayPush(this.m_missingSince, this.m_now);
    } else if TandemTrafficRules.MissingDue(this.m_missingSince[i], this.m_now) {
      let event: TandemStreetEvent;
      event.kind = 1;
      event.id = entry.id;
      event.record = entry.record;
      event.appearance = entry.appearance;
      event.entity = entry.entity;
      event.x = entry.x;
      event.y = entry.y;
      event.z = entry.z;
      event.i = entry.i;
      event.j = entry.j;
      event.k = entry.k;
      event.r = entry.r;
      event.flags = entry.flags;
      event.reason = 0;
      event.player = 0u;
      event.amount = entry.health;
      event.dx = 0.0;
      event.dy = 0.0;
      event.dz = 0.0;
      event.npc = 0u;
      event.attack = 0;
      this.OnSpawn(event);
      let spawned = this.Find(entry.id);
      if IsDefined(spawned) {
        spawned.health = entry.health;
      }
      TandemNative.Log(s"street: check: vehicle \(entry.id) is shared and had no proxy: spawned");
    }
  }

  // A proxy whose body is of our making, or of our world and gone (Check):
  // its body there, else asked for again in time.
  private func CheckBody(car: ref<TandemCar>, rebuilt: Bool) -> Void {
    // A body of our own world we gave away (a hand-over: our real car
    // became its proxy) that our crowd then took out of the world: a
    // proxy body of our making from now on, spawned as any other. The
    // parked cars a host handed to a guest by the test field were gone
    // on the host and shown on the guest (20 of them, 2026-11-22).
    if car.own {
      car.own = false;
      car.goneSince = 0.0;
      // Our world's body went with our crowd, as crowd cars do: the
      // proxy is a first body, not a respawn (it was waited for 3 s and
      // said "street body respawned", garage-summon-other 2026-11-28).
      car.body = EntityID.FromHash(0ul);
      TandemNative.Log(s"street: check: vehicle \(car.id)'s body of our own world is gone: a proxy of ours instead");
    }
    // Where its owner says it is now: with no body to follow its states, a car
    // that had driven on was judged by where it was announced, and one come to
    // stand there kept its body put off for good (OwnNear: its driver waited
    // 20 s for a seat, pair-crowd-crossings 2026-12-24).
    let said = this.Spot(car);
    this.NoteStanding(car, said);
    car.x = said.X;
    car.y = said.Y;
    car.z = said.Z;
    let body = TandemTraffic.Body(this.m_game, car.body);
    // A body that does not come is asked for again later each time (3 s,
    // 6, 12… up to a minute), the one before it deleted first: asked for
    // every 5 s with the old ones left to come, 181 bodies in 90 s ended
    // in the engine's crash on a riding guest (2026-11-22).
    let wait = TandemTrafficRules.RespawnWait(car.goneTries);
    let step = TandemTrafficRules.GoneStep(IsDefined(body), GameInstance.GetDynamicEntitySystem().IsSpawning(car.body), car.goneSince);
    if step == 0 {
      car.goneSince = 0.0;
      car.goneTries = 0;
    } else if step == 1 {
      car.goneSince = 0.0;
    } else if step == 2 {
      car.goneSince = this.m_now;
    } else if this.Reclaim(car, Vector4(car.x, car.y, car.z, 1.0), TandemStreet.Orientation(car.id)) {
      // Our copy of it a session left stands there: its body again.
      car.goneSince = 0.0;
    } else if this.AdoptOwn(car, this.Spot(car)) {
      // Our own copy of it stands there, never shared (TakeAsBody).
      car.goneSince = 0.0;
    } else if this.PutOff(car) {
      // Ours still stands there (see OnSpawn), or this moment's spawns
      // are spent: after it.
      car.goneSince = this.m_now;
    } else if TandemTrafficRules.RespawnDue(EntityID.IsDefined(car.body), car.goneSince, wait, this.m_now) {
      this.Respawn(car, rebuilt, wait);
    }
  }

  // The bodies put off as our V came into another game's street, eight a
  // second, the nearest first. Left to the check alone, in one tick a second,
  // they came two a second in no order: 48 cars in 25 s, one 16 m from our V
  // the 28th (pair-listen-npc, 2026-12-27). One that must still wait (ours
  // stands there) is tried again a second later.
  private func AskPutOff() -> Void {
    if this.m_now >= this.m_lateAt && this.m_now - this.m_lateAt < TandemTraffic.LateEvery() || this.SpawnsSpent() {
      return;
    }
    this.m_lateAt = this.m_now;
    let car = this.NearestPutOff();
    if !IsDefined(car) {
      return;
    }
    car.triedAt = this.m_now;
    // (Noted long enough ago: core traffic::RespawnDue, a first body.)
    car.goneSince = MaxF(this.m_now - 1.0, 0.001);
    this.CheckBody(car, false);
  }

  public static func LateEvery() -> Float {
    return 0.125;
  }

  private func NearestPutOff() -> ref<TandemCar> {
    let player = GetPlayer(this.m_game);
    let nearest: ref<TandemCar>;
    if !IsDefined(player) {
      return nearest;
    }
    let here = player.GetWorldPosition();
    let best = 250.0;
    for car in this.m_cars {
      if !EntityID.IsDefined(car.body) && !car.own && !car.mine && !car.claimed && (car.triedAt <= 0.0 || AbsF(this.m_now - car.triedAt) >= 1.0) {
        let far = Vector4.Distance(here, Vector4(car.x, car.y, car.z, 1.0));
        if far < best {
          best = far;
          nearest = car;
        }
      }
    }
    return nearest;
  }

  // (test: `npc riders near`) The driven cars of the others in our V's view within
  // 30 m: how many have somebody in them as it sees them, how many were told a
  // rider nobody sees, how many none (pair-near-cars).
  public func RidersNear(npcs: ref<TandemNpcs>) -> Void {
    let here = GetPlayer(this.m_game).GetWorldPosition();
    let counts: array<Int32> = [0, 0, 0];
    let which = "";
    for car in this.m_cars {
      let body = car.mine || (car.flags & 1) != 0 || car.wrecked ? null : TandemTraffic.Body(this.m_game, car.body);
      if IsDefined(body) && Vector4.Distance(here, body.GetWorldPosition()) < 30.0 && TandemSight.Seen(this.m_game, body, 1.5, 1.0) {
        let why = "";
        let seen = npcs.SeenIn(car.id, body, why);
        counts[seen] += 1;
        if seen < 2 {
          which += s"; \(car.id) \(seen == 0 ? "nobody told" : why) at \(Cast<Int32>(Vector4.Distance(here, body.GetWorldPosition()))) m";
        }
      }
    }
    TandemNative.Log(s"npc riders near: \(counts[0] + counts[1] + counts[2]) cars: \(counts[2]) with somebody, \(counts[1]) told and not seen, \(counts[0]) with nobody told\(which)");
  }

  // A gone body's spawn waits (CheckBody): ours stands there, its first was
  // put off and this moment's spawns are spent, or it is beyond our
  // streaming.
  private func PutOff(car: ref<TandemCar>) -> Bool {
    return !EntityID.IsDefined(car.body) && this.SpawnsSpent() || this.OwnNear(Vector4(car.x, car.y, car.z, 1.0), TandemStreet.Orientation(car.id), car.record) || !EntityID.IsDefined(car.body) && !this.MaySpawn() || this.FarFromUs(car);
  }

  // A proxy's body asked for again (CheckBody), the one before deleted.
  private func Respawn(car: ref<TandemCar>, rebuilt: Bool, wait: Float) -> Void {
    // A body never asked for (its first was put off: MaySpawn, OwnNear) is
    // no respawn.
    let first = !EntityID.IsDefined(car.body);
    TandemEntities.Delete(car.body);
    if !first {
      car.goneTries += 1;
    }
    let at = TandemStreet.Position(car.id);
    if at.W == 0.0 {
      at = Vector4(car.x, car.y, car.z, 1.0);
    }
    at.W = 1.0;
    car.body = TandemTraffic.SpawnProxy(car.record, car.appearance, at, TandemStreet.Orientation(car.id));
    car.ready = false;
    car.reclaimed = false;
    car.wrecked = false;
    car.siren = false;
    car.seated = false;
    car.goneSince = 0.0;
    let said = TandemTrafficRules.RespawnSaid(first, rebuilt, car.goneTries);
    if said == 0 {
      TandemNative.LogDebug(s"street: check: vehicle \(car.id)'s body asked for (put off before)");
    } else if said == 1 {
      TandemNative.LogDebug(s"street: check: vehicle \(car.id)'s body went with our rebuilt world: spawned again");
    } else {
      TandemNative.Log(s"street: check: vehicle \(car.id)'s body was gone for \(wait) s: spawned again (\(car.goneTries) in a row)");
      TandemDegraded.Fallback("street body respawned", s"vehicle \(car.id)'s body was gone for \(wait) s (\(car.goneTries) in a row)");
    }
  }

  // ---- ours: share the vehicles around the players ----

  // Between two rounds: where the cars of ours near a V are now (the list
  // Share made). Only reads them, and one native call.
  private func ShareNear() -> Void {
    let ids: array<Uint32>;
    let positions: array<Vector4>;
    let orientations: array<Quaternion>;
    let velocities: array<Vector4>;
    let signals: array<Int32>;
    let n = ArraySize(this.m_nearIds);
    let i = 0;
    this.NoteClock();
    while i < n {
      let body = this.m_nearBodies[i];
      if IsDefined(body) {
        ArrayPush(ids, this.m_nearIds[i]);
        let car = this.m_nearCars[i];
        ArrayPush(positions, this.Told(car, body.GetWorldPosition(), body.GetLinearVelocity()));
        ArrayPush(orientations, body.GetWorldOrientation());
        ArrayPush(velocities, this.InRealTime(car.toldVelocity));
        ArrayPush(signals, this.m_nearSignals[i]);
      }
      i += 1;
    }
    if ArraySize(ids) > 0 {
      TandemStreet.SendNearStates(ids, positions, orientations, velocities, signals, this.m_nearViewers);
    }
  }

  // Our world's clock and its rate, for every car told this tick (TandemClock).
  private func NoteClock() -> Void {
    this.m_exact = TandemClock.WorldSeconds(this.m_game);
    let unit = TandemClock.RealVelocity(this.m_game, Vector4(1.0, 0.0, 0.0, 0.0));
    this.m_rate = unit.X;
  }

  private func InRealTime(velocity: Vector4) -> Vector4 {
    return this.m_rate == 1.0 ? velocity : velocity * this.m_rate;
  }

  private func Share(system: ref<TandemSystem>) -> Void {
    this.NoteClock();
    ArrayClear(this.m_roundCars);
    ArrayClear(this.m_roundBodies);
    ArrayClear(this.m_nearBodies);
    ArrayClear(this.m_nearCars);
    ArrayClear(this.m_nearIds);
    ArrayClear(this.m_nearSignals);
    ArrayClear(this.m_sendIds);
    ArrayClear(this.m_sendPositions);
    ArrayClear(this.m_sendOrientations);
    ArrayClear(this.m_sendVelocities);
    ArrayClear(this.m_sendSignals);
    this.m_waiting = null;
    this.m_waitingNear = 0.0;
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    let owns = TandemArea.Owns();
    let entities = GameInstance.GetDynamicEntitySystem();
    let pools = GameInstance.GetStatPoolsSystem(this.m_game);
    let viewers: array<Vector4>;
    ArrayPush(viewers, player.GetWorldPosition());
    // The partners' Vs on foot here: our traffic stops for them (Yield).
    let afoot: array<Vector4>;
    let mounting = GameInstance.GetMountingFacility(this.m_game);
    let others = system.PuppetPlayers();
    for other in others {
      let puppet = system.PuppetOf(other);
      if IsDefined(puppet) {
        let where = puppet.GetWorldPosition();
        ArrayPush(viewers, where);
        if TandemTrafficRules.Afoot(mounting.IsMountedToAnything(puppet.GetEntityID()), TandemVisibility.IsHidden(this.m_game, other)) {
          ArrayPush(afoot, where);
        }
      }
    }
    // The vehicle our V is in is ours (Seat, VehicleState): from now on.
    let mounted: wref<VehicleObject>;
    if VehicleComponent.GetVehicle(this.m_game, player, mounted) {
      if IsDefined(mounted) {
        if !ArrayContains(this.m_taken, mounted.GetEntityID()) {
          ArrayPush(this.m_taken, mounted.GetEntityID());
        }
      }
    }
    // Our V in another world (Elsewhere.reds): nothing around it is the city's.
    let away = TandemElsewhere.AwayFromBody(this.m_game);
    this.ShareOurs(owns, away, entities, pools, viewers, afoot);
    this.Riders(viewers);
    let heldBack = this.ShareNew(owns, away, entities, viewers);
    this.SwapFar(viewers);
    this.m_waiting = null;
    if heldBack != this.m_heldBack {
      this.m_heldBack = heldBack;
      TandemNative.Log(s"street: \(heldBack) crowd vehicle(s) of our own held back (inside a higher-ranked player's region)");
    }
    let kept: array<ref<TandemCar>>;
    for car in this.m_cars {
      if TandemTrafficRules.KeptShared(car.mine, car.seen) {
        ArrayPush(kept, car);
      } else {
        // Out of everyone's range: a car of our world like any other. One
        // on a body we spawned (handed over or inherited) is nobody's
        // else: it goes once settled and out of sight (LeaveSpawned).
        this.Unyield(car);
        this.LeaveSpawned(car);
        TandemStreet.SendGone(car.id, 0);
        TandemNative.LogDebug(s"street: vehicle \(car.id) \(TandemNames.Of(car.record)) no longer shared: \(this.GoneWhy(car))");
      }
    }
    this.m_cars = kept;
    this.m_nearViewers = viewers;
    if ArraySize(this.m_sendIds) > 0 {
      TandemStreet.SendStates(this.m_sendIds, this.m_sendPositions, this.m_sendOrientations, this.m_sendVelocities, this.m_sendSignals, viewers);
    }
  }

  // This round's states (Share): one more.
  private func Send(id: Uint32, at: Vector4, orientation: Quaternion, velocity: Vector4, signals: Int32) -> Void {
    ArrayPush(this.m_sendIds, id);
    ArrayPush(this.m_sendPositions, at);
    ArrayPush(this.m_sendOrientations, orientation);
    ArrayPush(this.m_sendVelocities, velocity);
    ArrayPush(this.m_sendSignals, signals);
  }

  // (ours) What it shows now: the lamps its engine lit, its horn (its own
  // component's honk, or the crowd's traffic honked it lately), its open
  // doors, read twice a second (TandemTrafficRules.CarLamps).
  private func SignalsOf(car: ref<TandemCar>, body: ref<VehicleObject>) -> Int32 {
    let horns = body.tandemHorns;
    if horns != car.horns {
      car.horns = horns;
      car.hornAt = this.m_now;
    }
    if this.m_now - car.doorsAt >= 0.5 {
      car.doorsAt = this.m_now;
      car.doors = TandemTraffic.OpenDoors(body);
    }
    let since = car.hornAt > 0.0 ? this.m_now - car.hornAt : -1.0;
    return TandemTrafficRules.CarLamps(TandemStreet.ReadLamps(body), TandemTraffic.HornOn(body), since, car.doors);
  }

  // (a proxy) Its owner's lamps, horn and doors on its body: what changed
  // since it last showed them.
  private func FollowSignals(car: ref<TandemCar>, body: ref<VehicleObject>) -> Void {
    let word = TandemStreet.LampsOf(car.id);
    if word == car.signals {
      return;
    }
    let lamps = TandemStreet.ApplyLamps(body.GetAccessoryController(), car.signals, word);
    let horn = TandemTrafficRules.LampTurn(car.signals, word, 16);
    if horn != 0 {
      body.ToggleHorn(horn > 0);
    }
    TandemTraffic.TurnDoors(body, car.signals, word);
    TandemNative.LogDebug(s"street: vehicle \(car.id) signals \(car.signals) -> \(word) (lamps \(lamps))");
    car.signals = word;
  }

  // The cars other games run, for this walk over ours.
  private func NoteTheirs() -> Void {
    ArrayClear(this.m_theirs);
    for car in this.m_cars {
      if !car.mine {
        ArrayPush(this.m_theirs, car);
      }
    }
  }

  // The body of one of ours (null: another game's, or none here).
  private func OursBody(car: ref<TandemCar>) -> ref<VehicleObject> {
    if !car.mine {
      return null;
    }
    return TandemTraffic.Body(this.m_game, car.body);
  }

  // Ours whose body went, on their new one or looked for (ComesBack), first
  // in a round.
  private func FindBack() -> Void {
    for car in this.m_cars {
      car.sought = this.ComesBack(car, this.OursBody(car)) == 2;
      if car.sought {
        car.seen = true;
      }
    }
  }

  private func RunsNow(car: ref<TandemCar>) -> Bool {
    return car.mine && !car.sought;
  }

  // (ours) A lane car whose body went is mostly back at once under another
  // entity: the engine's traffic makes it again where it was, 0.3 to 0.6 s
  // later. Given away as gone and shared again as a new one, two bodies of it
  // stood in one place on the partner's screen and flew apart (178 of 1099
  // cars in 17 minutes, a V killed: 2026-12-31). 0: its body is here, or it
  // went; 1: found again, the same car on its new body; 2: looked for, for
  // 0.8 s (its proxies drive on meanwhile).
  // script logic: a search of our world's bodies; what is one car is a
  // record, a look and 8 m.
  private func ComesBack(car: ref<TandemCar>, body: ref<VehicleObject>) -> Int32 {
    if !car.mine || IsDefined(body) && body.GetRecordID() == car.record {
      car.lostAt = 0.0;
      return 0;
    }
    if !car.lane || (car.flags & 132) != 0 || ArrayContains(this.m_taken, car.body) {
      return 0;
    }
    if car.lostAt <= 0.0 || this.m_now < car.lostAt {
      car.lostAt = MaxF(this.m_now, 0.001);
      car.lostExact = this.m_exact;
    }
    let since = this.m_now - car.lostAt;
    if since > 0.8 {
      return 0;
    }
    let gone = TandemClock.Between(car.lostExact, this.m_exact);
    let way = TandemTraffic.StreetSpeed(car.velocity, car.flags);
    let last = Vector4(car.x, car.y, car.z, 1.0);
    let ahead = Vector4(car.x + way.X * gone, car.y + way.Y * gone, car.z + way.Z * gone, 1.0);
    let bodies = this.KnownBodies();
    let best = 8.0;
    let found: ref<VehicleObject>;
    for vehicle in this.m_live {
      if IsDefined(vehicle) && vehicle.GetRecordID() == car.record && !ArrayContains(bodies, vehicle.GetEntityID()) {
        let at = vehicle.GetWorldPosition();
        let near = MinF(Vector4.Distance(at, last), Vector4.Distance(at, ahead));
        if near < best && Equals(TandemCarLooks.Drawn(vehicle), car.appearance) {
          best = near;
          found = vehicle;
        }
      }
    }
    if !IsDefined(found) {
      return 2;
    }
    car.body = found.GetEntityID();
    car.lostAt = 0.0;
    TandemNative.Log(s"street: vehicle \(car.id) \(TandemNames.Of(car.record)) of ours is back on another body after \(since) s, \(best) m off: the same car still");
    return 1;
  }

  // The ones we run (Share), wherever their body is (a proxy we woke up
  // included): kept while near enough a V.
  private func ShareOurs(owns: Bool, away: Bool, entities: ref<DynamicEntitySystem>, pools: ref<StatPoolsSystem>, viewers: array<Vector4>, afoot: array<Vector4>) -> Void {
    let racing = TandemRaces.AnyRacers(this.m_game);
    this.NoteTheirs();
    this.FindBack();
    for car in this.m_cars {
      let body = this.OursBody(car);
      if this.RunsNow(car) && !this.HandsLost(car, body) {
        car.seen = false;
        let range = TandemTrafficRules.KeepReach(TandemRaces.RacerOf(racing, this.m_game, body));
        // The crowd reuses a vehicle entity for another car (its record
        // changes under the same id): the one we shared is gone, the new one
        // is announced as any other (a Quartz shared, a Hella on the screen
        // that runs it, 2026-11-23).
        if IsDefined(body) {
          if body.GetRecordID() != car.record {
            body = null;
          }
        }
        let taken = ArrayContains(this.m_taken, car.body);
        let flags = 0;
        if IsDefined(body) {
          flags = this.FlagsLit(body, this.Lit(car, body));
        }
        // One of ours standing where another game runs our area (shared
        // before that game's region came over it): that game's own car
        // stands there, so ours goes from both worlds, as a new one of ours
        // would (OneSided; a wreck yellow here and red there, two cars in
        // one place, 2026-11-23). One that drives leaves by itself.
        if TandemTrafficRules.LeavesOneSided(IsDefined(body), away, owns, car.seated, taken, flags) && this.OneSided(body, car.body, entities) && this.Remove(body, car.body) {
          body = null;
        }
        if this.TakesPair(car, body, owns) {
          body = null;
        }
        let nearest = 1000000.0;
        let at = Vector4(0.0, 0.0, 0.0, 1.0);
        if IsDefined(body) {
          at = body.GetWorldPosition();
          nearest = TandemTraffic.Nearest(at, viewers);
        }
        let step = TandemTrafficRules.OursStep(IsDefined(body), away, taken, nearest, range);
        if step > 0 {
          car.seen = true;
          this.Say(car, flags, pools);
          this.Yield(car, body, afoot);
          this.ShovedAgain(car, body, flags, taken);
          this.JoinWaiting(car, body, flags, taken);
          let signals = this.SignalsOf(car, body);
          this.Said(car, body, at);
          ArrayPush(this.m_roundCars, car);
          ArrayPush(this.m_roundBodies, body);
          let told = this.Told(car, at, car.velocity);
          this.Send(car.id, told, car.turn, this.InRealTime(car.toldVelocity), signals);
          if step == 2 {
            ArrayPush(this.m_nearBodies, body);
            ArrayPush(this.m_nearCars, car);
            ArrayPush(this.m_nearIds, car.id);
            ArrayPush(this.m_nearSignals, signals);
          }
        }
      }
    }
  }

  // (ours) Where the others are told it is: where its body is, but for a while
  // after the engine put it farther along its lane in one frame, out of our
  // sight (traffic::GlideOff): it glides there on a partner's screen.
  // (`at`, `velocity`: its body's now; the clock: NoteClock.)
  private func Told(car: ref<TandemCar>, at: Vector4, velocity: Vector4) -> Vector4 {
    let step = TandemClock.Between(car.toldExact, this.m_exact);
    if car.toldFrom.W <= 0.0 {
      car.toldVelocity = velocity;
    } else if step > 0.0 {
      let off = TandemTrafficRules.GlideOff(car.toldOff, car.toldFrom, at, car.toldWay, Vector4.Length(velocity), car.toldWay.W > 0.0, step);
      car.toldOff = Vector4(off.X, off.Y, off.Z, 0.0);
      if off.W > 0.0 {
        // (The step after a jump is no jump; it is told at the speed it had.)
        car.toldWay.W = 0.0;
        TandemNative.LogDebug(s"street: vehicle \(car.id) was put \(Vector4.Distance(car.toldFrom, at)) m on by our traffic: told gliding there");
      } else {
        let way = (at - car.toldFrom) * (1.0 / step);
        car.toldWay = Vector4(way.X, way.Y, way.Z, 1.0);
        car.toldVelocity = velocity;
      }
    }
    car.toldFrom = Vector4(at.X, at.Y, at.Z, 1.0);
    car.toldExact = this.m_exact;
    return Vector4(at.X + car.toldOff.X, at.Y + car.toldOff.Y, at.Z + car.toldOff.Z, 1.0);
  }

  // (ours) Its state as we say it: kept for HandsLost.
  private func Said(car: ref<TandemCar>, body: ref<VehicleObject>, at: Vector4) -> Void {
    car.x = at.X;
    car.y = at.Y;
    car.z = at.Z;
    car.turn = body.GetWorldOrientation();
    // (The physics' own: a hand-over puts it on a body, whose world may run
    // at full speed; each stream says it in real time, RealVelocity.)
    car.velocity = body.GetLinearVelocity();
    car.lane = body.IsCrowdVehicle();
    car.crowdParked = body.IsVehicleParked();
    car.path = IsDefined(body as AVObject);
    if this.m_now - car.viewAt >= 0.5 || this.m_now < car.viewAt {
      car.viewAt = this.m_now;
      car.inView = TandemSummons.InView(this.m_game, body);
    }
  }

  // (ours) What a car that left our world was at its last state, and where
  // our V stood: which of the game's systems let it go (a lane car the
  // traffic despawns out of view, a parked one, a community's or a
  // quest's: proof-dents 2026-12-21, three cars of one road gone in 1.2 s,
  // the one thrown among them).
  private func LastSeen(car: ref<TandemCar>) -> String {
    let player = GetPlayer(this.m_game);
    let away = -1.0;
    if IsDefined(player) {
      away = Vector4.Distance(player.GetWorldPosition(), Vector4(car.x, car.y, car.z, 1.0));
    }
    let kind = car.lane ? "a car of the traffic's lanes" : car.crowdParked ? "a car the crowd parked" : car.path ? "an AV on its own path" : "neither a lane car nor one the crowd parked";
    let view = car.inView ? "in our view" : "out of our view";
    return s"\(kind), \(view) \(this.m_now - car.viewAt) s before, our V \(away) m off, at \(Vector4.Length(car.velocity)) m/s";
  }

  // One whose body left may go on in a partner's world: not one a player took,
  // nor an AV, nor one shared a moment ago, of which nobody has a body yet: a
  // taker refuses it (109 of 115 refusals came 0.1 to 0.3 s after its first
  // sight, 2026-12-31; the host's own hand-overs wait for this,
  // traffic::ShownLongEnough).
  private func MayGoOn(car: ref<TandemCar>) -> Bool {
    let fresh = car.sharedAt > 0.0 && this.m_now >= car.sharedAt && this.m_now - car.sharedAt < 1.5;
    return !fresh && !car.path && !ArrayContains(this.m_taken, car.body);
  }

  // One of ours whose body left our world by itself (streamed out, out of
  // our view; its entity another car's now), given as it last stood to the
  // partner whose V is nearest it (traffic::StreamedHeir): its proxy there
  // stays, the car with it, and here it is that game's from now on, its
  // proxy body asked for as any other (CheckBody). Not one a player took,
  // nor an AV (`path`): the heir's body would stand still in the sky; it
  // goes from every world instead, as it would leave their reach anyway.
  // True when given.
  private func HandsLost(car: ref<TandemCar>, body: ref<VehicleObject>) -> Bool {
    if IsDefined(body) && body.GetRecordID() == car.record {
      return false;
    }
    let system = TandemSystem.Of(this.m_game);
    if !IsDefined(system) || !this.MayGoOn(car) {
      return false;
    }
    let at = Vector4(car.x, car.y, car.z, 1.0);
    let others = system.PuppetPlayers();
    let distances: array<Float>;
    for other in others {
      let puppet = system.PuppetOf(other);
      let there = IsDefined(puppet) ? puppet.GetWorldPosition() : at;
      ArrayPush(distances, IsDefined(puppet) ? Vector4.Distance(there, at) : -1.0);
    }
    let heir = TandemTrafficRules.StreamedHeir(distances);
    if heir < 0 {
      return false;
    }
    let to = others[heir];
    TandemStreet.Give(car.id, to, at, car.turn, TandemTraffic.StreetSpeed(car.velocity, car.flags), car.health, TandemTraffic.LostFlags(car.lane && !car.crowdParked, car.flags));
    this.Unyield(car);
    car.mine = false;
    car.own = false;
    car.held = false;
    car.ready = false;
    car.body = EntityID.FromHash(0ul);
    car.goneSince = 0.0;
    car.goneTries = 0;
    ArrayPush(this.m_theirs, car);
    this.m_given += 1;
    TandemNative.Log(s"street: vehicle \(car.id) \(TandemNames.Of(car.record)) of ours left our world by itself (\(this.LastSeen(car))): handed to player \(to), its V \(distances[heir]) m off");
    return true;
  }

  // A street car's speed as it is handed over. The engine puts a lane car
  // farther on in one frame, or parts two that stand in one another, and its
  // body then says 40 m/s, once 38980 (2026-12-31): set on the taker's body it
  // shot off and blew up what it met. Over 30 m/s (the police's: 70): its way,
  // at 15; over 70: none, it starts from rest.
  public static func StreetSpeed(velocity: Vector4, flags: Int32) -> Vector4 {
    let speed = Vector4.Length(velocity);
    if speed <= 30.0 || (flags & 2) != 0 && speed <= 70.0 {
      return velocity;
    }
    let part = speed > 70.0 ? 0.0 : 15.0 / speed;
    return Vector4(velocity.X * part, velocity.Y * part, velocity.Z * part, 0.0);
  }

  // How a car that left our world by itself is given: one of the traffic's
  // lanes drives, though the engine keeps its driver out of it far from our
  // camera (CarFlags' "no driver": not parked). Given as parked, the taker's
  // game never sent it into its lanes: it stood there with a queue behind it
  // (four of the lane cars given in two minutes, 25 to 51 s until the drive's
  // end, pair-traffic-drivers 2026-12-26). Not a wreck nor an abandoned one.
  public static func LostFlags(lane: Bool, flags: Int32) -> Int32 {
    return lane && (flags & 132) == 0 ? flags - (flags & 1) : flags;
  }

  // The bodies of the cars we know (ours and the proxies), listed once for a
  // round: each vehicle of our world walked every car for its own (FindBody),
  // a third of the round's script work in a street of a hundred.
  private func KnownBodies() -> array<EntityID> {
    let bodies: array<EntityID>;
    for car in this.m_cars {
      ArrayPush(bodies, car.body);
    }
    return bodies;
  }

  // One of ours held back, taken out of our world now, or asked to despawn;
  // tried again at the next round. True: gone.
  private func HeldGoes(vehicle: ref<VehicleObject>, body: EntityID, doubled: Bool) -> Bool {
    if !doubled && this.KeepsOwnCrowd() {
      return false;
    }
    if this.Remove(vehicle, body, doubled) {
      return true;
    }
    if !doubled && TandemSight.Seen(this.m_game, vehicle, 1.5, 2.5) && this.FadesOut(vehicle, body) {
      return true;
    }
    this.AskDespawn(vehicle, body);
    return false;
  }

  // One of ours that stands before our V's eyes, where another game runs the
  // street: nobody else has it, and it would stay while our V looks. Drawn out
  // by the game's dissolve, then removed (traffic::FadeStep). True: gone.
  private func FadesOut(vehicle: ref<VehicleObject>, body: EntityID) -> Bool {
    let at = vehicle.GetWorldPosition();
    let fade: ref<TandemFade>;
    for one in this.m_fades {
      if one.body == body {
        fade = one;
      }
    }
    if !IsDefined(fade) {
      if ArraySize(this.m_fades) >= 32 {
        ArrayErase(this.m_fades, 0);
      }
      fade = new TandemFade();
      fade.body = body;
      fade.at = at;
      fade.since = this.m_now;
      ArrayPush(this.m_fades, fade);
    }
    if Vector4.Distance(fade.at, at) > 0.5 {
      fade.at = at;
      fade.since = this.m_now;
    }
    let step = TandemTrafficRules.FadeStep(this.m_now - fade.since, vehicle.IsVehicleParked(), Vector4.Distance(GetPlayer(this.m_game).GetWorldPosition(), at), fade.outAt > 0.0 ? this.m_now - fade.outAt : -1.0);
    if step == 1 {
      fade.outAt = MaxF(this.m_now, 0.001);
      TandemTraffic.Dissolve(vehicle, false);
      TandemNative.LogDebug(s"street: our \(TandemNames.Of(vehicle.GetRecordID())) \(EntityID.ToDebugString(body)) stands in our sight and nobody else has it: drawn out");
    }
    return step == 2 && this.Remove(vehicle, body, true);
  }

  // New ones (Share), only where our game runs the area around our V (deep
  // in a higher-ranked player's region, its game announces the street).
  // How many of ours are held back.
  private func ShareNew(owns: Bool, away: Bool, entities: ref<DynamicEntitySystem>, viewers: array<Vector4>) -> Int32 {
    let live: array<wref<VehicleObject>>;
    let heldBack = 0;
    ArrayClear(this.m_heldBodies);
    let bodies = this.KnownBodies();
    let racing = TandemRaces.AnyRacers(this.m_game);
    for vehicle in this.m_live {
      if IsDefined(vehicle) {
        let body = vehicle.GetEntityID();
        let at = vehicle.GetWorldPosition();
        let known = this.Shares(vehicle, body, away, bodies);
        let remote = vehicle.IsVehicleRemoteControlled();
        // A car of our own crowd inside a higher-ranked linked player's
        // region: that game runs the street there. Ours is held back (it
        // is announced once it has driven out, if we run our area then),
        // and with overlap_despawn = remove (the default) taken out of our
        // world, with whoever sits in it: no car exists here that the game
        // running the street does not have (a riding guest's own traffic
        // drove beside the host's and crashed into its copies, 2026-11-22).
        // So is any other car of our own making there (a parked crowd car),
        // when another game runs our area.
        let doubled = !known && this.Doubled(vehicle, body, at, entities);
        let held = TandemTrafficRules.HoldAsked(away, known, remote) && (doubled || this.TheirStreets(owns, vehicle, body, at, entities));
        if held && !doubled {
          heldBack += 1;
        }
        // own_crowd = keep (Npcs.reds): not announced, and left as the engine
        // runs it.
        let removed = held && this.HeldGoes(vehicle, body, doubled);
        if !removed {
          ArrayPush(live, vehicle);
        }
        this.NoteHeld(vehicle, body, held, removed);
        // A racer of our street race is ours to share wherever it drives; so
        // is a car our V drives remotely (remote-views.md).
        let racer = TandemTrafficRules.RacerOurs(held, away, TandemRaces.RacerOf(racing, this.m_game, vehicle), remote);
        if TandemTrafficRules.MayAnnounce(this.Announces(owns, vehicle, racer), racer, held, away, known) && this.Eligible(vehicle, body, entities, true) {
          this.Place(vehicle, body, at, racer, viewers, bodies);
        }
      }
    }
    this.m_live = live;
    this.m_liveReadAt = -1.0;
    return heldBack;
  }

  // A new one of ours is announced where we run the area; a racer of ours
  // (or a car our V drives remotely) and a police car with its crew aboard
  // anywhere, as the endpoint lets them (traffic::AnnouncedAnywhere): its
  // units stay shared in a police car, seated in its proxy once it is.
  private func Announces(owns: Bool, vehicle: ref<VehicleObject>, racer: Bool) -> Bool {
    if owns || racer {
      return true;
    }
    return vehicle.IsPrevention() && TandemTrafficRules.AnnouncedAnywhere(this.FlagsOf(vehicle), false);
  }

  // One held back and still in our world (HoldsBack).
  // It stands still and kinematic meanwhile: the others' cars come in where it
  // drove (an arrival: ten of ours gone in 12 s, two a second at most), and two
  // bodies of which one has its physics threw each other into the air
  // (2027-01-01). Given its physics back once it is ours again.
  private func NoteHeld(vehicle: ref<VehicleObject>, body: EntityID, held: Bool, removed: Bool) -> Void {
    let i = ArrayFindFirst(this.m_stilled, body);
    if held && !removed {
      ArrayPush(this.m_heldBodies, body);
      if i < 0 && !vehicle.IsPlayerMounted() && TandemWheels.CanHold() {
        vehicle.TandemHold(true);
        if TandemWheels.Hold(vehicle, true) {
          ArrayPush(this.m_stilled, body);
        }
      }
    } else if i >= 0 {
      ArrayErase(this.m_stilled, i);
      if !removed {
        TandemWheels.Hold(vehicle, false);
        vehicle.TandemHold(false);
      }
    }
  }

  // One of them goes: as the engine knows it.
  private func PhysicsBack(vehicle: ref<VehicleObject>, body: EntityID) -> Void {
    if ArrayContains(this.m_stilled, body) {
      TandemWheels.Hold(vehicle, false);
    }
  }

  // The session is over in a world that stays: they drive on.
  private func LetStilledGo() -> Void {
    for body in this.m_stilled {
      let vehicle = TandemTraffic.Body(this.m_game, body);
      if IsDefined(vehicle) {
        TandemWheels.Hold(vehicle, false);
        vehicle.TandemHold(false);
      }
    }
    ArrayClear(this.m_stilled);
  }

  // One of our list's (KnownBodies): already, or our own copy of one, from
  // now on.
  private func Shares(vehicle: ref<VehicleObject>, body: EntityID, away: Bool, out bodies: array<EntityID>) -> Bool {
    if ArrayContains(bodies, body) {
      return true;
    }
    if away || !this.TakesOver(vehicle, body) {
      return false;
    }
    ArrayPush(bodies, body);
    return true;
  }

  // One of ours where another game runs the street, its crowd's or its own.
  private func TheirStreets(owns: Bool, vehicle: ref<VehicleObject>, body: EntityID, at: Vector4, entities: ref<DynamicEntitySystem>) -> Bool {
    return this.HeldBack(vehicle, body, at, owns, entities) || this.OneSidedThere(owns, vehicle, body, entities);
  }

  // A car of our own making where another game runs our area (OneSided).
  private func OneSidedThere(owns: Bool, vehicle: ref<VehicleObject>, body: EntityID, entities: ref<DynamicEntitySystem>) -> Bool {
    return !owns && this.OneSided(vehicle, body, entities);
  }

  // A new one of ours within reach of a V (ShareNew): announced while the
  // share has room, else the nearest one left out waits for a place
  // (SwapFar).
  // (`bodies`: ShareNew's list, the new car's added.)
  private func Place(vehicle: ref<VehicleObject>, body: EntityID, at: Vector4, racer: Bool, viewers: array<Vector4>, out bodies: array<EntityID>) -> Void {
    let near = TandemTraffic.Nearest(at, viewers);
    let place = TandemTrafficRules.PlaceStep(near, racer, ArraySize(this.m_cars), IsDefined(this.m_waiting), this.m_waitingNear);
    if place == 1 {
      let known = this.Announce(vehicle, body, at, racer);
      ArrayPush(bodies, body);
      this.Send(known.id, at, vehicle.GetWorldOrientation(), TandemClock.RealVelocity(this.m_game, vehicle.GetLinearVelocity()), this.SignalsOf(known, vehicle));
    } else if place == 2 {
      this.m_waiting = vehicle;
      this.m_waitingNear = near;
    }
  }

  // The nearest first (Share): with the share full (kMaxAnnounced), a
  // vehicle of ours left out nearer a V than the farthest one shared by 20 m
  // or more (no flicker at the edge) takes its place, one a round. Parked
  // cars by the start of a drive held the share full while the traffic
  // around the riders went unshared (a ride's host: 53 vehicles, 48 shared,
  // 2026-11-22).
  private func SwapFar(viewers: array<Vector4>) -> Void {
    let waiting = this.m_waiting;
    if !IsDefined(waiting) {
      return;
    }
    let far: ref<TandemCar>;
    let farNear = 0.0;
    let racing = TandemRaces.AnyRacers(this.m_game);
    for car in this.m_cars {
      if TandemTrafficRules.Swappable(car.mine, car.seen) {
        let farBody = TandemTraffic.Body(this.m_game, car.body);
        if IsDefined(farBody) {
          let d = TandemTraffic.Nearest(farBody.GetWorldPosition(), viewers);
          if TandemTrafficRules.Farther(TandemRaces.RacerOf(racing, this.m_game, farBody), d, farNear) {
            far = car;
            farNear = d;
          }
        }
      }
    }
    if !IsDefined(far) {
      return;
    }
    if !TandemTrafficRules.Swaps(this.m_waitingNear, farNear) {
      return;
    }
    far.seen = false;
    let i = ArraySize(this.m_sendIds) - 1;
    while i >= 0 {
      if this.m_sendIds[i] == far.id {
        ArrayErase(this.m_sendIds, i);
        ArrayErase(this.m_sendPositions, i);
        ArrayErase(this.m_sendOrientations, i);
        ArrayErase(this.m_sendVelocities, i);
        ArrayErase(this.m_sendSignals, i);
      }
      i -= 1;
    }
    let at = waiting.GetWorldPosition();
    let swapped = this.Announce(waiting, waiting.GetEntityID(), at, false);
    this.Send(swapped.id, at, waiting.GetWorldOrientation(), TandemClock.RealVelocity(this.m_game, waiting.GetLinearVelocity()), this.SignalsOf(swapped, waiting));
    this.m_swapped += 1;
    TandemNative.LogDebug(s"street: vehicle \(far.id) (\(farNear) m from the nearest V) gives its place to a nearer one (\(this.m_waitingNear) m)");
  }

  // A vehicle of our world shared from now on (TrafficSpawn).
  // `racer` (RacerOurs): the endpoint announces it whatever area we own.
  private func Announce(vehicle: ref<VehicleObject>, body: EntityID, at: Vector4, racer: Bool) -> ref<TandemCar> {
    let known = new TandemCar();
    // The plugin's counter: a save loaded inside the session makes this
    // script anew, while the session still holds the ids it gave.
    known.id = TandemStreet.NewId(this.m_you);
    known.body = body;
    known.record = vehicle.GetRecordID();
    known.appearance = TandemCarLooks.Drawn(vehicle);
    if NotEquals(known.appearance, vehicle.GetCurrentAppearanceName()) {
      TandemNative.LogDebug(s"street: vehicle \(known.id) says \(NameToString(vehicle.GetCurrentAppearanceName())), drawn \(NameToString(known.appearance)): told as drawn");
    }
    known.flags = this.FlagsOf(vehicle);
    known.health = 1.0;
    known.mine = true;
    known.sharedAt = MaxF(this.m_now, 0.001);
    known.seen = true;
    known.x = at.X;
    known.y = at.Y;
    known.z = at.Z;
    known.turn = vehicle.GetWorldOrientation();
    ArrayPush(this.m_cars, known);
    let lanes = TandemTraffic.OfTheLanes(vehicle);
    let entity = this.SpotOf(body, (known.flags & 1) != 0 && !lanes, at);
    known.spot = entity;
    this.NoteSpot(body, entity);
    // (256: a car of the lanes, for whoever runs it next, proto::kTrafficLane.)
    TandemStreet.SendSpawn(known.id, known.record, known.appearance, entity, at, vehicle.GetWorldOrientation(), known.flags + (lanes ? 256 : 0) + (TandemTraffic.OfAQuest(this.m_game, vehicle) ? 512 : 0), racer);
    return known;
  }

  // Ours: a traffic car we run stops for a partner's V on foot in its lane,
  // as the game's own traffic stops for our V (which the native traffic
  // system sees by itself; a partner's puppet it drove through: a host's V
  // was run over by a guest's car and carried 750 m, 2026-11-22). The
  // game's own way to stop a car in its lane (the `stop` pattern of
  // OnStuckEvent, final.reds:88428) and its horn; on its way again a second
  // after the lane is clear. Not a car in a panic, a wreck, the police, nor
  // one with nobody at the wheel. The lane ahead: 1.8 m to each side, from
  // the car's nose to 1.5 s of its speed ahead (5 m at least, 25 m at most).
  private func Yield(car: ref<TandemCar>, body: ref<VehicleObject>, afoot: array<Vector4>) -> Void {
    let blocked = false;
    if ArraySize(afoot) == 0 {
      car.lookedAt = 0.0;
    }
    // The lane and the timers: traffic::YieldLooks, LaneReach, LaneBlocked,
    // YieldStep.
    if TandemTrafficRules.YieldLooks(ArraySize(afoot), car.flags, body.IsCrowdVehicle()) {
      let at = body.GetWorldPosition();
      let forward = body.GetWorldForward();
      let right = body.GetWorldRight();
      let velocity = body.GetLinearVelocity();
      let exact = TandemClock.RealSeconds(this.m_game);
      let since = TandemClock.Between(car.lookedExact, exact);
      if TandemTrafficRules.SpeedSample(car.lookedAt, since) {
        car.speed = Vector4.Distance(at, Vector4(car.x, car.y, car.z, 1.0)) / since;
      }
      car.x = at.X;
      car.y = at.Y;
      car.z = at.Z;
      car.lookedAt = this.m_now;
      car.lookedExact = exact;
      let reach = TandemTrafficRules.LaneReach(Vector4.Length(velocity), car.speed);
      blocked = TandemTrafficRules.LaneBlocked(at, forward, right, reach, afoot);
    }
    let step = TandemTrafficRules.YieldStep(blocked, car.yields, car.clearSince, this.m_now);
    if step == 1 {
      car.clearSince = 0.0;
      if !car.yields {
        car.yields = true;
        this.m_yields += 1;
        body.TandemYield(true);
        if this.m_yields == 1 {
          TandemNative.Log(s"street: vehicle \(car.id) stops for a player on foot in its lane (the first of this session)");
        } else {
          TandemNative.LogDebug(s"street: vehicle \(car.id) stops for a player on foot in its lane (\(this.m_yields) so far)");
        }
      }
    } else if step == 2 {
      car.clearSince = this.m_now;
    } else if step == 3 {
      this.Unyield(car);
      TandemNative.LogDebug(s"street: vehicle \(car.id) drives on, its lane clear");
    }
  }

  private func Unyield(car: ref<TandemCar>) -> Void {
    if car.yields {
      car.yields = false;
      car.clearSince = 0.0;
      let body = TandemTraffic.Body(this.m_game, car.body);
      if IsDefined(body) && !car.held {
        body.TandemYield(false);
      }
    }
  }

  // (test, street list) How many of its riders wait for the NPC budget.
  private func BudgetRiders(body: ref<VehicleObject>) -> Int32 {
    let system = TandemSystem.Of(this.m_game);
    let npcs = IsDefined(system) ? system.Npcs() : null;
    let riders: array<ref<NPCPuppet>>;
    this.RidersOf(body, riders);
    let waiting = 0;
    for rider in riders {
      if IsDefined(npcs) && npcs.WaitsForBudget(rider.GetEntityID()) {
        waiting += 1;
      }
    }
    return waiting;
  }

  // (test: `street list`) every shared vehicle as we have it: who runs it,
  // where its body is, and for a proxy how far that is from where its
  // owner says. One line each: two games' lists are compared by id.
  public func ListReport() -> Void {
    let bodies = 0;
    // Proxies wrecked here and not on their owner's game (a crash or a fire
    // of our own world's).
    let burnt = 0;
    // Where our V is (two games' lists are compared around both Vs), with
    // the world's time (lists of two games taken a moment apart).
    let player = GetPlayer(this.m_game);
    let here = IsDefined(player) ? player.GetWorldPosition() : Vector4(0.0, 0.0, 0.0, 1.0);
    TandemNative.Log(s"street list: our V at \(here.X) \(here.Y) \(here.Z)");
    for car in this.m_cars {
      let body = TandemTraffic.Body(this.m_game, car.body);
      if IsDefined(body) {
        bodies += 1;
        if !car.mine && body.IsDestroyed() && (car.flags & 4) == 0 {
          burnt += 1;
        }
        let at = body.GetWorldPosition();
        let off = -1.0;
        if !car.mine {
          let to = TandemStreet.Position(car.id);
          if to.W != 0.0 {
            to.W = 1.0;
            off = Vector4.Distance(at, to);
          }
        }
        let velocity = body.GetLinearVelocity();
        // Who sits in it, as this game shows it (proof-seated: the same
        // count on both games), read seat by seat as Evict reads them;
        // `detached`: riders mounted whose bodies are out of the world.
        let seated = this.Seated(body, true);
        // `waiting`: riders of ours on our screen only, past the budget of
        // NPCs a game can show (npcs.md, "The budget").
        let detached = this.Seated(body, false);
        let waiting = car.mine ? this.BudgetRiders(body) : 0;
        TandemNative.Log(s"street list: \(car.id) \(car.mine ? "ours" : "proxy") \(TandemNames.Of(car.record)) \(NameToString(TandemCarLooks.Drawn(body))) at \(at.X) \(at.Y) \(at.Z) yaw \(body.GetWorldYaw()) flags \(car.flags) off \(off) v \(velocity.X) \(velocity.Y) lamps \((!this.m_lampsOff && TandemTraffic.HeadlightsOn(body)) ? 1 : 0) wreck \(body.IsDestroyed() ? 1 : 0) detached \(detached) waiting \(waiting) seats \(seated) \(TandemTraffic.DentsOf(car.id))");
      } else {
        let spot = this.Spot(car);
        TandemNative.Log(s"street list: \(car.id) \(car.mine ? "ours" : "proxy") \(TandemNames.Of(car.record)) no body at \(spot.X) \(spot.Y) \(spot.Z)");
      }
    }
    // The vehicles of our own world nobody else is shown, within 150 m of
    // our V, and why (held back in another game's area, not shared by kind,
    // farther than the share range from every V, the share's cap).
    // (Not tandem's own spawns: the players' car copies and the proxies.)
    let unshared = 0;
    let owns = TandemArea.Owns();
    let entities = GameInstance.GetDynamicEntitySystem();
    for vehicle in this.m_live {
      if IsDefined(vehicle) && !IsDefined(this.FindBody(vehicle.GetEntityID())) && !ArrayContains(this.m_taken, vehicle.GetEntityID()) && !entities.IsManaged(vehicle.GetEntityID()) && !vehicle.IsPlayerMounted() {
        let at = vehicle.GetWorldPosition();
        if Vector4.Distance(at, here) <= TandemTraffic.DropRange() {
          let body = vehicle.GetEntityID();
          let why = this.HeldBack(vehicle, body, at, owns, entities) ? "held back" : !this.Eligible(vehicle, body, entities, true) ? "not shared" : !owns ? "another game's area" : ArraySize(this.m_cars) >= TandemTraffic.MaxShared() ? "cap" : "not yet";
          let velocity = vehicle.GetLinearVelocity();
          TandemNative.Log(s"street list: own \(TandemNames.Of(vehicle.GetRecordID())) at \(at.X) \(at.Y) \(at.Z) unshared (\(why)) v \(velocity.X) \(velocity.Y) entity \(EntityID.ToDebugStringDecimal(body))");
          unshared += 1;
        }
      }
    }
    TandemNative.Log(s"street list: \(ArraySize(this.m_cars)) vehicle(s), \(bodies) with a body, \(unshared) of our own unshared within \(TandemTraffic.DropRange()) m, \(burnt) proxies wrecked here only; in sight within 50 m since the start: \(this.m_popIn) came (\(this.m_dissolved) dissolved in), \(this.m_popOut) went, \(this.m_popWaited) removal round(s) of ours waited for it; \(this.m_keptInTraffic) hand-over(s) refused, our traffic driving the car");
    this.SpawnedReport(here);
  }

  // (street list) The vehicle bodies tandem spawned (tag Tandem.Traffic:
  // proxies, and the ones that became ours, handed over or inherited) and
  // the NPC bodies (Tandem.Proxy) still in our world: spawned always
  // (alwaysSpawned), a body of ours off our list is never deleted in this
  // world (ShareOurs, End). Whether they pile up from session to session,
  // and how near: the thin street of joins 3 to 5 (pair-partner-riders,
  // 2026-12-23).
  private func SpawnedReport(here: Vector4) -> Void {
    let entities = GameInstance.GetDynamicEntitySystem();
    let ids = entities.GetTaggedIDs(n"Tandem.Traffic");
    let system = TandemSystem.Of(this.m_game);
    let listed = 0;
    let off = 0;
    let left = 0;
    let near = 0;
    let seated = 0;
    for id in ids {
      if this.Listed(id) {
        listed += 1;
      } else {
        let body = TandemTraffic.Body(this.m_game, id);
        if IsDefined(body) {
          off += 1;
          left += IsDefined(system) && IsDefined(system.Leftovers().Find(id)) ? 1 : 0;
          near += Vector4.Distance(body.GetWorldPosition(), here) <= 150.0 ? 1 : 0;
          seated += this.Seated(body, true) > 0 ? 1 : 0;
        }
      }
    }
    let npcs = entities.GetTaggedIDs(n"Tandem.Proxy");
    TandemNative.Log(s"street list: spawned bodies: \(ArraySize(ids)) vehicle(s) (\(listed) on our list, \(off) in our world off it: \(left) left over to go, \(off - left) nobody tracks; \(near) within 150 m of our V, \(seated) with someone seated), \(ArraySize(npcs)) NPC(s)");
  }

  // (test: `street leave untracked`) the spawned vehicle bodies no list of
  // ours holds (left by a build before LeaveSpawned, in a world never
  // loaded since), left over to go once settled and out of sight.
  public func LeaveUntracked() -> Void {
    let system = TandemSystem.Of(this.m_game);
    if !IsDefined(system) {
      return;
    }
    let ids = GameInstance.GetDynamicEntitySystem().GetTaggedIDs(n"Tandem.Traffic");
    let left = 0;
    for id in ids {
      if !this.Listed(id) && !IsDefined(system.Leftovers().Find(id)) {
        system.Leftovers().AddLeft(id, system.Now(), "a spawned car nobody tracked");
        left += 1;
      }
    }
    TandemNative.Log(s"street leave untracked: \(left) spawned vehicle body(ies) left over to go");
  }

  // A spawned body one of our lists holds: a vehicle shared, one a player
  // took (its car copy's), one a player got into. (One kept for reuse is on
  // the leftovers' list.)
  private func Listed(id: EntityID) -> Bool {
    for car in this.m_cars {
      if car.body == id {
        return true;
      }
    }
    for adopted in this.m_adopted {
      if adopted.body == id {
        return true;
      }
    }
    return ArrayContains(this.m_taken, id);
  }

  // (test: `street lanes`) the cars we run that someone drives, nearest
  // first five, and how often one stopped for a partner on foot.
  public func LanesReport() -> Void {
    let player = GetPlayer(this.m_game);
    let here = IsDefined(player) ? player.GetWorldPosition() : Vector4(0.0, 0.0, 0.0, 1.0);
    let said = 0;
    for car in this.m_cars {
      if car.mine && (car.flags & 5) == 0 && said < 5 {
        let body = TandemTraffic.Body(this.m_game, car.body);
        if IsDefined(body) {
          let at = body.GetWorldPosition();
          let velocity = body.GetLinearVelocity();
          TandemNative.Log(s"street lanes: vehicle \(car.id) at \(at.X) \(at.Y) \(at.Z) yaw \(body.GetWorldYaw()), \(Vector4.Distance(at, here)) m from our V, \(Vector4.Length(velocity)) m/s, crowd \(body.IsCrowdVehicle()), stopped for a player \(car.yields)");
          said += 1;
        }
      }
    }
    TandemNative.Log(s"street lanes: \(said) driven car(s) of ours listed, \(this.m_yields) stop(s) for a player on foot in this session");
  }

  // A car of our own crowd that our game keeps out of the shared world: a
  // traffic car (not parked there before, not a quest's, the police's or a
  // player's) inside the region of a linked player that outranks us, or
  // anywhere near while that player's game runs our area.
  private func HeldBack(vehicle: ref<VehicleObject>, body: EntityID, at: Vector4, owns: Bool, entities: ref<DynamicEntitySystem>) -> Bool {
    if !vehicle.IsCrowdVehicle() || !this.Eligible(vehicle, body, entities, false) || vehicle.IsQuest() || vehicle.IsPrevention() || vehicle.IsDestroyed() {
      return false;
    }
    if !owns {
      return true;
    }
    let unplaced = false;
    return TandemRegionRules.CoveredBy(at, TandemRegionRules.Radius(), unplaced) != 0u;
  }

  // A car of our own making where another game runs the street, beside
  // the crowd's (HeldBack): a parked crowd car of ours, a parked police
  // car, a traffic car its driver left (its slot lost, its stub still the
  // crowd's: TandemWheels.CrowdSpawned); that game's world has its own there. Not a placed one (the same
  // in every game: shared by its own id), nor a quest's, nor a police car
  // with its crew aboard (a unit on the move: Police.reds). A wreck of ours
  // goes too, only the population system's way (it spawned it: FindStub,
  // RemoveEntity: TandemWheels.DisposeBySystem, else left), out of sight:
  // left, it was one game's wreck and parts while the other's street had its
  // own car there. (27 disposed in one tick with a burning wreck among them
  // took the game down before the dispose gate and the stub path, §13.157.)
  private func OneSided(vehicle: ref<VehicleObject>, body: EntityID, entities: ref<DynamicEntitySystem>) -> Bool {
    return TandemTrafficRules.OneSidedOurs(EntityID.IsStatic(body), this.Eligible(vehicle, body, entities, false), vehicle.IsQuest(), vehicle.IsInQuestOrScenePhysicsState(), vehicle.IsCrowdVehicle() || TandemWheels.CrowdSpawned(vehicle), vehicle.IsVehicleParked(), vehicle.IsPrevention(), VehicleComponent.HasActiveDriverMounted(this.m_game, body), vehicle.IsDestroyed());
  }

  // (overlap_despawn = remove, the default) Out of our world at once: the
  // vehicle and the NPCs in its seats (our crowd's driver and passengers;
  // never a player or a puppet). True when it was removed.
  // `inSight`: even before the player's eyes (one car standing twice).
  private func Remove(vehicle: ref<VehicleObject>, body: EntityID, opt inSight: Bool) -> Bool {
    this.ReadDespawn();
    if !TandemTrafficRules.RemoveAsked(Equals(this.m_despawnMode, "remove"), vehicle.IsPlayerMounted()) {
      return false;
    }
    // Never before the player's eyes: it goes once out of sight.
    if !inSight && TandemSight.Seen(this.m_game, vehicle, 1.5, 2.5) {
      this.m_popWaited += 1;
      return false;
    }
    // Not in the 5 s after our crowd's density changed: the traffic system
    // takes its own cars away then, and the game died in the tick we
    // disposed of one just after our crowd went off (2026-11-23, the same
    // crash as below, our V arriving in another game's area). Two a second:
    // 27 parked cars disposed in one tick (our V just come into another
    // game's area) and the game died in that tick, and again at 30 a second
    // (2026-11-23, 0xc0000005 at +0x22CA324, a lock taken through null; a
    // burning wreck among them the first time). (traffic::RemoveTimed)
    let system = TandemSystem.Of(this.m_game);
    let npcs: ref<TandemNpcs>;
    if IsDefined(system) {
      npcs = system.Npcs();
    }
    let density = 1000.0;
    if IsDefined(npcs) {
      density = npcs.DensityFor();
    }
    if !TandemTrafficRules.RemoveTimed(density, this.m_removedAt, this.m_now) {
      return false;
    }
    this.m_removedAt = this.m_now;
    this.m_removedNow += 1;
    this.PhysicsBack(vehicle, body);
    let mounting = GameInstance.GetMountingFacility(this.m_game);
    let seats: array<wref<VehicleSeat_Record>>;
    VehicleComponent.GetSeats(this.m_game, vehicle, seats);
    for seat in seats {
      let slotId: MountingSlotId;
      slotId.id = seat.SeatName();
      let info = mounting.GetMountingInfoSingleWithIds(EntityID.FromHash(0ul), body, slotId);
      let npc = EntityID.IsDefined(info.childId) ? GameInstance.FindEntityByID(this.m_game, info.childId) as ScriptedPuppet : null;
      if IsDefined(npc) {
        let puppetOf = 0u;
        if IsDefined(system) {
          puppetOf = system.PlayerOfPuppet(npc.GetEntityID());
        }
        // (a quest's NPC, a boss or a police unit aboard keeps it too:
        // disposed with the car, a story's passenger was gone for good)
        if TandemTrafficRules.SeatKept(npc.IsPlayer(), puppetOf, TandemRegionRules.Pinned(npc)) {
          return false;
        }
      }
    }
    for seat in seats {
      let slotId: MountingSlotId;
      slotId.id = seat.SeatName();
      let info = mounting.GetMountingInfoSingleWithIds(EntityID.FromHash(0ul), body, slotId);
      let npc = EntityID.IsDefined(info.childId) ? GameInstance.FindEntityByID(this.m_game, info.childId) as ScriptedPuppet : null;
      if IsDefined(npc) {
        TandemWheels.Dispose(npc);
      }
    }
    this.m_removed += 1;
    TandemNative.LogDebug(s"street: our \(TandemNames.Of(vehicle.GetRecordID())) \(EntityID.ToDebugString(body)) removed (another game runs the street here)");
    let goes = vehicle.IsDestroyed() ? TandemWheels.DisposeBySystem(vehicle) : TandemWheels.Dispose(vehicle);
    if goes {
      this.NoteLeaving(body);
    }
    return goes;
  }

  private func KeepsOwnCrowd() -> Bool {
    if !this.m_keepRead {
      this.m_keepRead = true;
      this.m_keep = Equals(TandemNative.Setting("own_crowd"), "keep");
    }
    return this.m_keep;
  }

  private func ReadDespawn() -> Void {
    if !this.m_despawnRead {
      this.m_despawnRead = true;
      this.m_despawnMode = TandemNative.Setting("overlap_despawn");
      this.m_despawn = Equals(this.m_despawnMode, "ask");
    }
  }

  // (overlap_despawn = ask) A held back car is asked to leave, once:
  // the prevention system's own despawn of a vehicle and its passengers,
  // which waits until nobody looks.
  private func AskDespawn(vehicle: ref<VehicleObject>, body: EntityID) -> Void {
    this.ReadDespawn();
    if !this.m_despawn || ArrayContains(this.m_despawnAsked, body) {
      return;
    }
    if ArraySize(this.m_despawnAsked) >= 256 {
      ArrayErase(this.m_despawnAsked, 0);
    }
    ArrayPush(this.m_despawnAsked, body);
    GameInstance.GetPreventionSpawnSystem(this.m_game).RequestDespawnVehicleAndPassengers(vehicle);
    TandemNative.LogDebug(s"street: asked our crowd vehicle \(EntityID.ToDebugString(body)) to despawn (held back)");
  }

  // (test) the overlap as the street has it.
  public func OverlapReport() -> String {
    let gone = 0;
    for body in this.m_despawnAsked {
      if !IsDefined(GameInstance.FindEntityByID(this.m_game, body)) {
        gone += 1;
      }
    }
    return s"overlap: street: area \(TandemArea.Owns() ? "ours" : "another game's"), \(this.m_heldBack) crowd vehicle(s) of our own held back, \(ArraySize(this.m_despawnAsked)) asked to despawn (\(gone) gone since)";
  }

  // One of ours this round: how it stands, said when it changed.
  private func Say(car: ref<TandemCar>, flags: Int32, pools: ref<StatPoolsSystem>) -> Void {
    let health = pools.GetStatPoolValue(Cast<StatsObjectID>(car.body), gamedataStatPoolType.Health, true) / 100.0;
    if AbsF(health - car.health) >= 0.02 || flags != car.flags {
      car.health = health;
      car.flags = flags;
      TandemStreet.SendStatus(car.id, health, flags);
    }
  }

  // A vehicle of the world that is nobody's (not a player's garage car,
  // not a copy or a proxy we made, not one a player took): a car or a bike,
  // and with avs any AV, never the NCART (traffic::Shareable). The share
  // takes every AV (the MaxTac AV of police.md item 5, its crew seated in
  // its proxy; a quest's; one the sectors place goes by its static id);
  // what our game removes where another runs the street does not.
  private func Eligible(vehicle: ref<VehicleObject>, body: EntityID, entities: ref<DynamicEntitySystem>, avs: Bool) -> Bool {
    return TandemTrafficRules.Shareable(IsDefined(vehicle as WheeledObject), IsDefined(vehicle as AVObject), IsDefined(vehicle as ncartMetroObject), avs, vehicle.IsPlayerVehicle(), entities.IsManaged(body), ArrayContains(this.m_taken, body));
  }

  private func FlagsOf(vehicle: ref<VehicleObject>) -> Int32 {
    return this.FlagsLit(vehicle, !this.m_lampsOff && TandemTraffic.HeadlightsOn(vehicle));
  }

  // (ours) Its headlights, read twice a second: its controller is looked up by
  // name in the persistency system, for each car of a street ten times a second.
  private func Lit(car: ref<TandemCar>, body: ref<VehicleObject>) -> Bool {
    if this.m_now >= car.litAt || car.litAt - this.m_now > 0.5 {
      car.litAt = this.m_now + 0.45;
      car.lit = !this.m_lampsOff && TandemTraffic.HeadlightsOn(body);
    }
    return car.lit;
  }

  private func FlagsLit(vehicle: ref<VehicleObject>, lit: Bool) -> Int32 {
    // Driven remotely (the take control quickhack): driven, no driver in it
    // (traffic::CarFlags).
    let state = vehicle.GetVehiclePS();
    let siren = false;
    if IsDefined(state) {
      siren = state.GetSirenState();
    }
    return TandemTrafficRules.CarFlags(VehicleComponent.HasActiveDriverMounted(this.m_game, vehicle.GetEntityID()), vehicle.IsVehicleRemoteControlled(), vehicle.IsPrevention(), vehicle.IsDestroyed(), siren, lit, vehicle.IsPerformingPanicDriving(), vehicle.IsAbandoned());
  }

  // (street list) Its dents and parts off as the session has them: its
  // owner's word (said by us when we run it): the sum of its destruction
  // grid's 16 cells (0..16) and how many parts came off.
  public static func DentsOf(id: Uint32) -> String {
    let named = TandemWheels.StreetOf(id);
    let sum = 0.0;
    let cell = 0;
    while cell < 16 {
      sum += TandemWheels.GridCell(named, cell);
      cell += 1;
    }
    let parts = TandemWheels.Parts(named);
    return s"dents \(sum) parts \(ArraySize(parts))";
  }

  // A proxy whose body came in our sight (a link formed, a car newly
  // shared near us): the game's own dissolve brings it in instead of a pop
  // (TandemWheels.DissolveEvent; parity.md row 2). Never held back: the car
  // is there at once, drawn in. False when the feature "dissolve" is off.
  public static func DissolveIn(body: ref<VehicleObject>) -> Bool {
    return TandemTraffic.Dissolve(body, true);
  }

  public static func Dissolve(body: ref<VehicleObject>, shown: Bool) -> Bool {
    let evt = TandemWheels.DissolveEvent(shown) as Event;
    if !IsDefined(evt) {
      return false;
    }
    body.QueueEvent(evt);
    return true;
  }

  // Its headlights, as its controller's state has them (on or high beams):
  // a crowd car lights them itself by the hour and the weather, a copy of
  // it here does not (one car's lit on its owner's screen, dark on the
  // other, 2026-11-23).
  public static func HeadlightsOn(vehicle: ref<VehicleObject>) -> Bool {
    // Lit: a light mode, and the car on (a parked crowd car has the mode On
    // and its state Disabled: dark).
    let state = TandemTraffic.ControllerOf(vehicle);
    return IsDefined(state) && NotEquals(state.GetHeadLightMode(), vehicleELightMode.Off) && Equals(state.GetState(), vehicleEState.On);
  }

  // Its open doors, one bit each (1 << EVehicleDoor: the four seats, the
  // trunk, the hood), as its persistent state has them.
  public static func OpenDoors(vehicle: ref<VehicleObject>) -> Int32 {
    let state = vehicle.GetVehiclePS();
    let doors = 0;
    if !IsDefined(state) {
      return doors;
    }
    let bit = 1;
    let door = 0;
    while door < 6 {
      if Equals(state.GetDoorState(IntEnum<EVehicleDoor>(door)), VehicleDoorState.Open) {
        doors += bit;
      }
      bit *= 2;
      door += 1;
    }
    return doors;
  }

  // Its horn held by its own component (a quest's honk, a player's, its
  // driver's honks in a panic).
  public static func HornOn(vehicle: ref<VehicleObject>) -> Bool {
    let component = vehicle.GetVehicleComponent();
    return IsDefined(component) && component.m_hornOn;
  }

  // A proxy's doors opened and closed as its owner's (bits 256 << door of
  // `before` to `after`): the quests' own door event, on its persistent
  // state (VehicleComponent.CreateAndSendDefaultStateEvent does the same).
  public static func TurnDoors(vehicle: ref<VehicleObject>, before: Int32, after: Int32) -> Void {
    let state = vehicle.GetVehiclePS();
    if !IsDefined(state) {
      return;
    }
    let bit = 256;
    let door = 0;
    while door < 6 {
      let turn = TandemTrafficRules.LampTurn(before, after, bit);
      if turn != 0 {
        let evt = new VehicleQuestChangeDoorStateEvent();
        evt.door = IntEnum<EVehicleDoor>(door);
        evt.newState = turn > 0 ? EQuestVehicleDoorState.ForceOpen : EQuestVehicleDoorState.ForceClose;
        GameInstance.GetPersistencySystem(vehicle.GetGame()).QueuePSEvent(state.GetID(), state.GetClassName(), evt);
      }
      bit *= 2;
      door += 1;
    }
  }

  private static func ControllerOf(vehicle: ref<VehicleObject>) -> ref<vehicleControllerPS> {
    let id = CreatePersistentID(vehicle.GetEntityID(), n"VehicleController");
    return GameInstance.GetPersistencySystem(vehicle.GetGame()).GetConstAccessToPSObject(id, n"gamevehicleControllerPS") as vehicleControllerPS;
  }

  // Its headlights: 0 off, 1 on, 2 high beams (CarShown.reds).
  public static func LightMode(vehicle: ref<VehicleObject>) -> Int32 {
    let state = TandemTraffic.ControllerOf(vehicle);
    return IsDefined(state) && Equals(state.GetState(), vehicleEState.On) ? EnumInt(state.GetHeadLightMode()) : 0;
  }

  public static func PutLights(vehicle: ref<VehicleObject>, mode: Int32) -> Void {
    TandemTraffic.SetHeadlights(vehicle, mode > 0);
    let state = TandemTraffic.ControllerOf(vehicle);
    if mode > 1 && IsDefined(state) {
      state.SetHeadLightMode(vehicleELightMode.HighBeams);
    }
  }

  // The owner's headlights on our body: the controller's mode, and its lamps
  // (the quests' own toggle, VehicleLightQuestToggleEvent).
  private static func SetHeadlights(vehicle: ref<VehicleObject>, on: Bool) -> Void {
    let state = TandemTraffic.ControllerOf(vehicle);
    // Lit takes the mode and the car on: a copy came Disabled (a parked
    // crowd car's state) and stayed dark with the mode On (2026-11-23).
    if IsDefined(state) {
      state.SetHeadLightMode(on ? vehicleELightMode.On : vehicleELightMode.Off);
      if on && NotEquals(state.GetState(), vehicleEState.On) {
        state.SetState(vehicleEState.On);
      }
    }
    let lamps = vehicle.GetAccessoryController();
    if IsDefined(lamps) {
      lamps.ToggleLights(on, vehicleELightType.Head);
    }
    TandemNative.LogDebug(s"street: vehicle \(EntityID.ToDebugString(vehicle.GetEntityID())) headlights \(on ? "on" : "off") (controller state \(IsDefined(state)), lamps \(IsDefined(lamps)))");
  }

  // (test: vehicle lamps [on|off|engine|mode]) the three vehicles nearest
  // our V: who runs it, its controller's light mode and state; on/off: the
  // quests' toggle of its headlights; engine: its controller's state On;
  // mode: its light mode On.
  public func LampsCommand(command: String) -> Void {
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    let here = player.GetWorldPosition();
    let words = StrSplit(command, " ");
    let what = ArraySize(words) >= 3 ? words[2] : "";
    if Equals(what, "sync") {
      this.m_lampsOff = ArraySize(words) >= 4 && Equals(words[3], "off");
      TandemNative.Log(s"vehicle lamps: headlights followed \(!this.m_lampsOff)");
      return;
    }
    let said = 0;
    let used: array<Uint32>;
    while said < 3 {
      let best: ref<TandemCar>;
      let bestAt = 30.0;
      for car in this.m_cars {
        let body = TandemTraffic.Body(this.m_game, car.body);
        if IsDefined(body) && !ArrayContains(used, car.id) && Vector4.Distance(body.GetWorldPosition(), here) < bestAt {
          best = car;
          bestAt = Vector4.Distance(body.GetWorldPosition(), here);
        }
      }
      if !IsDefined(best) {
        break;
      }
      ArrayPush(used, best.id);
      let body = TandemTraffic.Body(this.m_game, best.body);
      let state = TandemTraffic.ControllerOf(body);
      if Equals(what, "on") || Equals(what, "off") {
        let lamps = body.GetAccessoryController();
        if IsDefined(lamps) {
          lamps.ToggleLights(Equals(what, "on"), vehicleELightType.Head);
        }
      } else if Equals(what, "engine") && IsDefined(state) {
        state.SetState(vehicleEState.On);
      } else if Equals(what, "mode") && IsDefined(state) {
        state.SetHeadLightMode(vehicleELightMode.On);
      }
      let mode = IsDefined(state) ? EnumInt(state.GetHeadLightMode()) : -1;
      let run = IsDefined(state) ? EnumInt(state.GetState()) : -1;
      TandemNative.Log(s"vehicle lamps: \(best.id) \(best.mine ? "ours" : "proxy") \(TandemNames.Of(best.record)) \(Cast<Int32>(bestAt)) m, flags \(best.flags), mode \(mode), state \(run), accessory \(IsDefined(body.GetAccessoryController()))\(StrLen(what) > 0 ? s": \(what)" : "")");
      said += 1;
    }
  }

  private static func Nearest(point: Vector4, viewers: array<Vector4>) -> Float {
    let best = 1000000.0;
    for viewer in viewers {
      let distance = Vector4.Distance(point, viewer);
      if distance < best {
        best = distance;
      }
    }
    return best;
  }

  // Ours: a player's game hit one of our vehicles (its proxy there). The
  // damage is theirs to compute and ours to apply; the driver reacts as to
  // any hit or bump, and the outcome goes back to everyone as state.
  private func OnHit(event: TandemStreetEvent, system: ref<TandemSystem>) -> Void {
    let car = this.Find(event.id);
    if !IsDefined(car) || !car.mine {
      return;
    }
    let body = TandemTraffic.Body(this.m_game, car.body);
    if !IsDefined(body) || body.IsDestroyed() {
      return;
    }
    let by = system.PuppetOf(event.player);
    if event.amount > 0.0 {
      GameInstance.GetStatPoolsSystem(this.m_game).RequestChangingStatPoolValue(Cast<StatsObjectID>(car.body), gamedataStatPoolType.Health, -event.amount, by, false, false);
    }
    let push = Vector4(event.dx, event.dy, event.dz, 0.0);
    if (event.flags & 1) != 0 {
      body.PhysicsWakeUp();
      body.TandemBumped(Vector4.Length(push));
    } else {
      body.TandemShotAt(Vector4(event.x, event.y, event.z, 1.0));
    }
    TandemNative.Log(s"street: player \(event.player) hit vehicle \(car.id) for \(event.amount) (flags \(event.flags))");
  }

  // ---- a player's game: what our V does to a vehicle another game runs ----

  // Our hit landed on a proxy: tell its owner.
  public func OurHit(vehicle: ref<VehicleObject>, hit: ref<gameHitEvent>) -> Void {
    if this.m_you == 0u {
      return;
    }
    let id = this.ProxyOfBody(vehicle.GetEntityID());
    let by = hit.attackData.GetInstigator();
    if id == 0u || !IsDefined(by) || !by.IsPlayer() {
      return;
    }
    let damage = hit.attackComputed.GetTotalAttackValue(gamedataStatPoolType.Health);
    if damage <= 0.0 {
      return;
    }
    // 2 a blast, 4 melee (traffic::AttackFlags).
    let kind = hit.attackData.GetAttackType();
    let flags = TandemTrafficRules.AttackFlags(EnumValueToString("gamedataAttackType", Cast<Int64>(EnumInt(kind))));
    TandemStreet.SendHit(id, damage, flags, hit.hitPosition, hit.hitDirection);
  }

  // No street car but `id` within `reach` of `at` (a copy to be put there).
  public func NoneAt(id: EntityID, at: Vector4, reach: Float) -> Bool {
    for car in this.m_cars {
      if car.body != id && (car.x != 0.0 || car.y != 0.0) && Vector4.Distance(Vector4(car.x, car.y, car.z, 1.0), at) < reach {
        return false;
      }
    }
    return true;
  }

  // A partner's car (its copy here) pushed a street car we run: felt here, not
  // to be given again (BumpLedger). One in the traffic's hands is not moved by it.
  public func FeltRam(vehicle: ref<VehicleObject>, other: ref<VehicleObject>, impact: Float) -> Void {
    let system = TandemSystem.Of(this.m_game);
    if this.m_you == 0u || impact <= 0.5 || !IsDefined(other) || !IsDefined(system) || vehicle.IsInTrafficPhysicsState() {
      return;
    }
    if system.LastCarOwnerOf(other.GetEntityID()) == 0u {
      return;
    }
    let car = this.FindBody(vehicle.GetEntityID());
    if IsDefined(car) && car.mine {
      TandemWheels.NoteStreetContact(car.id, impact);
    }
  }

  // The street cars we run that a partner's car pushed on its screen: pushed
  // here too by what ours did not feel, out of their lane, which they join
  // again a moment later (ShovedAgain).
  private func Shoves() -> Void {
    for push in TandemWheels.TakeStreetPushes() {
      let car = this.Find(push.player);
      let body = IsDefined(car) && car.mine ? TandemTraffic.Body(this.m_game, car.body) : null;
      let way = Vector4(push.dx, push.dy, push.dz, 0.0);
      if IsDefined(body) && !car.claimed && !ArrayContains(this.m_taken, car.body) && !body.IsDestroyed() && TandemTrafficRules.Shoved(Vector4.Length(way)) {
        this.Shove(car, body, way);
      }
    }
  }

  private func Shove(car: ref<TandemCar>, body: ref<VehicleObject>, way: Vector4) -> Void {
    let driven = TandemTraffic.InLane(body) || body.IsInTrafficPhysicsState();
    let speed = body.GetLinearVelocity();
    if driven {
      // Out of the traffic's hands (Hold takes it out), on with its speed.
      TandemWheels.Hold(body, true);
      TandemWheels.Hold(body, false);
      way = way + speed;
      car.shovedAt = MaxF(this.m_now, 0.001);
    }
    body.PhysicsWakeUp();
    let impulse = new PhysicalImpulseEvent();
    impulse.radius = 1.0;
    let at = body.GetWorldPosition();
    impulse.worldPosition.X = at.X;
    impulse.worldPosition.Y = at.Y;
    impulse.worldPosition.Z = at.Z + 0.5;
    let mass = body.GetTotalMass();
    impulse.worldImpulse.X = way.X * mass;
    impulse.worldImpulse.Y = way.Y * mass;
    impulse.worldImpulse.Z = 0.0;
    body.QueueEvent(impulse);
    TandemNative.Log(s"street: vehicle \(car.id) of ours pushed by a partner's car\(driven ? ", out of its lane" : "")");
  }

  // (ours) One pushed out of its lane goes back into the traffic, once it
  // stands: not a wreck, nor one whose driver the hit knocked out or drove off.
  private func ShovedAgain(car: ref<TandemCar>, body: ref<VehicleObject>, flags: Int32, taken: Bool) -> Void {
    if car.shovedAt <= 0.0 || !TandemTrafficRules.LaneAgain(this.m_now - car.shovedAt, Vector4.Length(body.GetLinearVelocity())) {
      return;
    }
    car.shovedAt = 0.0;
    if !taken && !car.claimed && !TandemTrafficRules.JoinOff(flags) && !body.TandemDriverOut() {
      this.JoinLane(car, body, body.GetWorldPosition(), Vector4(0.0, 0.0, 0.0, 0.0));
      TandemNative.LogDebug(s"street: vehicle \(car.id) back into the traffic after the push");
    }
  }

  // The car our V drives and a proxy bumped into each other: our game ran
  // our car's side; the push goes to the vehicle's owner.
  // The slot whose time is the smallest (-1: no slot).
  public static func OldestSlot(at: array<Float>) -> Int32 {
    let best = -1;
    let i = 0;
    while i < ArraySize(at) {
      if best < 0 || at[i] < at[best] {
        best = i;
      }
      i += 1;
    }
    return best;
  }

  public func Bumped(vehicle: ref<VehicleObject>, other: ref<VehicleObject>, impact: Float, normal: Vector3) -> Void {
    if this.m_you == 0u || !IsDefined(other) || impact <= 0.5 {
      return;
    }
    let player = GetPlayer(this.m_game);
    let mine: wref<VehicleObject>;
    if !IsDefined(player) || !VehicleComponent.GetVehicle(this.m_game, player, mine) || !IsDefined(mine) {
      return;
    }
    let proxy = mine == vehicle ? other : vehicle;
    if mine != vehicle && mine != other {
      return;
    }
    let id = this.ProxyOfBody(proxy.GetEntityID());
    if id == 0u {
      return; // ours: our own game runs both sides
    }
    // One that has its weight here is free from now on (Ramming).
    let hit = this.Find(id);
    let system = TandemSystem.Of(this.m_game);
    if IsDefined(hit) && IsDefined(hit.move) && hit.move.ram > 0 && IsDefined(system) {
      system.Moves().Touched(proxy.GetEntityID(), impact);
    }
    // One per contact.
    let body = proxy.GetEntityID();
    let i = ArrayFindFirst(this.m_ramBodies, body);
    if i >= 0 && this.m_now - this.m_ramAt[i] < 0.4 {
      return;
    }
    // Its slot, else the one told longest ago (a free one first: time 0).
    if i < 0 {
      i = TandemTraffic.OldestSlot(this.m_ramAt);
      if i < 0 {
        return;
      }
      this.m_ramBodies[i] = body;
    }
    this.m_ramAt[i] = this.m_now;
    // Away from our car, as hard as the game says it hit.
    let way = proxy.GetWorldPosition() - mine.GetWorldPosition();
    way.Z = 0.0;
    way = Vector4.Normalize(way) * impact;
    TandemStreet.SendHit(id, 0.0, 1, proxy.GetWorldPosition(), way);
    TandemNative.Log(s"street: our car rammed vehicle \(id) at \(impact) m/s");
  }
}

// ---- the game's own vehicles, as they come and go ----

// As the world streams in, on job threads during a load: queued only,
// taken by TandemTraffic.Drain on the game thread's tick.
@wrapMethod(VehicleObject)
protected cb func OnGameAttached() -> Bool {
  let result = wrappedMethod();
  TandemStreaming.QueueStreamed(TandemStreamKind.Vehicle(), this.GetEntityID(), n"None", true);
  return result;
}

@wrapMethod(VehicleObject)
protected cb func OnDetach() -> Bool {
  TandemStreaming.QueueStreamed(TandemStreamKind.Vehicle(), this.GetEntityID(), n"None", false);
  return wrappedMethod();
}

// The crowd's traffic honks a car (its update queues the event, research
// vehicles.md §13.400): counted on the car itself, which the owner's round
// reads (TandemTraffic.SignalsOf) to say its horn.
@addField(VehicleObject)
public let tandemHorns: Int32;

// job thread safe: writes only its own vehicle's counter, read on the tick.
@wrapMethod(VehicleObject)
protected cb func OnTrafficAudioEvent(evt: ref<TrafficAudioEvent>) -> Bool {
  if Equals(evt.audioAction, audioTrafficVehicleAudioAction.Horn) || Equals(evt.audioAction, audioTrafficVehicleAudioAction.HornForced) {
    this.tandemHorns += 1;
  }
  return wrappedMethod(evt);
}

// Our V gets into a vehicle: a shared one becomes ours (on the tick).
@wrapMethod(VehicleObject)
protected cb func OnMountingEvent(evt: ref<MountingEvent>) -> Bool {
  let result = wrappedMethod(evt);
  let child = GameInstance.FindEntityByID(this.GetGame(), evt.request.lowLevelMountingInfo.childId) as GameObject;
  if IsDefined(child) && child.IsPlayer() {
    TandemStreaming.QueueStreamed(TandemStreamKind.Mounted(), this.GetEntityID(), evt.request.lowLevelMountingInfo.slotId.id, true);
  }
  return result;
}

// Our hit on a vehicle another game owns goes to its owner.
@wrapMethod(VehicleObject)
protected func DamagePipelineFinalized(evt: ref<gameHitEvent>) -> Void {
  wrappedMethod(evt);
  let traffic = TandemTraffic.Of(this.GetGame());
  if IsDefined(traffic) {
    traffic.OurHit(this, evt);
  }
}

// A bump between the car our V drives and a shared vehicle.
@wrapMethod(VehicleObject)
protected cb func OnVehicleBumpEvent(evt: ref<VehicleBumpEvent>) -> Bool {
  TandemNative.HookRan(n"Traffic.VehicleObject.OnVehicleBumpEvent");
  let result = wrappedMethod(evt);
  let traffic = TandemTraffic.Of(this.GetGame());
  if IsDefined(traffic) {
    traffic.Bumped(this, evt.hitVehicle, evt.impactVelocityChange, evt.hitNormal);
    traffic.FeltRam(this, evt.hitVehicle, evt.impactVelocityChange);
  }
  return result;
}

// Owner: the game's own reactions of a traffic vehicle, for a hit that
// happened on another player's screen.
@addMethod(VehicleObject)
public final func TandemBumped(impact: Float) -> Void {
  if impact > 0.0 && this.IsInTrafficPhysicsState() {
    this.HandleTrafficBump(impact);
  }
}

@addMethod(VehicleObject)
public final func TandemShotAt(from: Vector4) -> Void {
  if VehicleComponent.HasActiveDriverMounted(this.GetGame(), this.GetEntityID()) && !this.IsPrevention() && this.CanStartPanicDriving() {
    this.TriggerDrivingPanicBehavior(from);
  }
}

// A crowd car of ours given to another game: held out of its lane while it
// is a proxy there (the traffic system would drive it against the owner's
// states, which teleport it), and back into its lane when it is ours again
// ("stop" and "normal" are the game's own patterns: OnStuckEvent,
// OnCrowdSettingsEvent).
// (Its driver knocked out by a hit: the game's own mark, it stays put.)
@addMethod(VehicleObject)
public final func TandemDriverOut() -> Bool {
  return this.m_driverUnconscious;
}

@addMethod(VehicleObject)
public final func TandemTrafficPattern() -> CName {
  return this.m_drivingTrafficPattern;
}

@addMethod(VehicleObject)
public final func TandemHold(held: Bool) -> Void {
  if IsDefined(this.m_crowdMemberComponent) {
    this.m_drivingTrafficPattern = held ? n"stop" : n"normal";
    this.m_crowdMemberComponent.ChangeMoveType(this.m_drivingTrafficPattern);
  }
}

// A traffic car we run, stopped in its lane for a partner's V on foot and
// sent on again (TandemTraffic.Yield): the crowd's own patterns, and the
// horn a driver gives a V in its way (VehicleComponent.PlayDelayedHonk, as
// OnVehicleDestructionEvent does, final.reds:88440).
@addMethod(VehicleObject)
public final func TandemYield(stop: Bool) -> Void {
  if IsDefined(this.m_crowdMemberComponent) {
    this.m_drivingTrafficPattern = stop ? n"stop" : n"normal";
    this.m_crowdMemberComponent.ChangeMoveType(this.m_drivingTrafficPattern);
    if stop && IsDefined(this.m_vehicleComponent) {
      this.m_vehicleComponent.PlayDelayedHonk(1.0, 0.6);
    }
  }
}

// A proxy we run from now on, handed over on the move: it keeps the giver's
// speed (the push of its mass times that velocity, as Wheels.reds pushes a
// car) and joins our traffic the way a cab does when it goes free
// (DelamainTaxi.GoToFreeRoam, final.reds:217147).
@addMethod(VehicleObject)
public final func TandemDriveOn(velocity: Vector4) -> Void {
  // Ours from now on: out of the kinematic state our proxies are held in
  // (TandemVehicleMoves.MoveBody), then awake.
  let system = TandemSystem.Of(this.GetGame());
  if IsDefined(system) {
    system.Moves().ReleaseBody(this.GetEntityID());
  }
  this.PhysicsWakeUp();
  if Vector4.Length(velocity) > 0.5 {
    let impulse = new PhysicalImpulseEvent();
    impulse.radius = 1.0;
    let at = this.GetWorldPosition();
    impulse.worldPosition.X = at.X;
    impulse.worldPosition.Y = at.Y;
    impulse.worldPosition.Z = at.Z + 0.5;
    let mass = this.GetTotalMass();
    impulse.worldImpulse.X = velocity.X * mass;
    impulse.worldImpulse.Y = velocity.Y * mass;
    impulse.worldImpulse.Z = velocity.Z * mass;
    this.QueueEvent(impulse);
  }
  let ai = this.GetAIComponent();
  if IsDefined(ai) {
    let command = new AIVehicleJoinTrafficCommand();
    command.needDriver = false;
    command.useKinematic = true;
    ai.SendCommand(command);
  }
}
