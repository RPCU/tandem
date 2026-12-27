// The seats: the others' puppets in theirs (Reseat on a seat received,
// TrySeat until its vehicle is there, CheckSeat while seated, Remount)
// and ours sent (SendSeat), for TandemSystem's tick. Out of System.reds, so
// that a change here re-runs only the scenarios that check it
// (tools/scenario-inputs.py).
public abstract class TandemSeats {
  // Where our V sits (vehicle record, seat, whose car), when it changes.
  public static func SendSeat(system: ref<TandemSystem>) -> Void {
    let game = system.GetGameInstance();
    let player = GetPlayer(game);
    if !IsDefined(player) {
      return;
    }
    // Set explicitly: a TweakDBID local left unset is not zero in the
    // script VM (on foot the seat went out as a perk's record, 2026-11-18,
    // and puppets of an echoed seat sat in a phantom car, never moving).
    let record = TDBID.None();
    let slot = n"None";
    let owner = 0u;
    let car: wref<VehicleObject>;
    // On the NCART no seat is sent: every game rides its own train
    // (Transit.reds says where we are).
    if VehicleComponent.GetVehicle(game, player, car) && IsDefined(car) && !TandemTransit.IsMetro(game, player, car) {
      record = car.GetRecordID();
      VehicleComponent.GetMountedSlotName(game, player, slot);
      // A copy: its owner's car (driven or parked: a partner's car we ride
      // or drive is theirs everywhere).
      owner = system.CopyOwner(car.GetEntityID());
    } else {
      // Our own car driven remotely (RemoteView.reds): ours, no seat of ours
      // in it; its state streams (SampleLocal), our puppet stays on foot.
      let remote = TandemRemoteView.OurOwnCar(game);
      if IsDefined(remote) {
        record = remote.GetRecordID();
        slot = n"tandemRemote";
      }
    }
    if system.m_sentSeat && record == system.m_sentVehicle && Equals(slot, system.m_sentSlot) && owner == system.m_sentOwner {
      return;
    }
    TandemSeats.SayPlainExit(system, record);
    TandemNative.SendSeat(record, slot, owner, TandemMods.VehicleHint(record));
    TandemNative.Log(s"our seat: \(TandemNames.Of(record)) \(NameToString(slot)) (car of player \(owner))");
    system.m_sentVehicle = record;
    system.m_sentSlot = slot;
    system.m_sentOwner = owner;
    system.m_sentSeat = true;
  }

  // Out of the car our V drove (its seat gone, not a hard exit): said
  // before the seat, so that a car still rolling rolls on (Wheels.reds).
  private static func SayPlainExit(system: ref<TandemSystem>, record: TweakDBID) -> Void {
    if !system.m_sentSeat || TDBID.IsValid(record) || !VehicleComponent.IsDriverSlot(system.m_sentSlot) {
      return;
    }
    let wheels = TandemWheelsSync.Of(system.GetGameInstance());
    if IsDefined(wheels) {
      wheels.PlainExit(system);
    }
  }

  // The player changed seats: out of the old one, their car copy kept only
  // while they drive it, then into the new one as soon as it exists.
  public static func Reseat(system: ref<TandemSystem>, puppet: ref<TandemPuppet>) -> Void {
    let game = system.GetGameInstance();
    let entities = GameInstance.GetDynamicEntitySystem();
    puppet.seatChanges = TandemNative.RemoteSeatChanges(puppet.player);
    let record = TandemNative.RemoteSeatVehicle(puppet.player);
    let owner = TandemNative.RemoteSeatOwner(puppet.player);
    let body = entities.GetEntity(puppet.id) as GameObject;
    let none = EntityID.FromHash(0ul);
    puppet.wantsSeat = false;
    TandemSeats.LeaveSeat(system, puppet, body, TDBID.IsValid(record));
    puppet.seatedIn = none;
    puppet.outOf = none;
    puppet.settleTries = 0;
    puppet.seatRetryAt = 0.0;
    puppet.seatTries = 0;
    puppet.seatYielded = false;
    puppet.adoptUntil = 0.0;
    puppet.copyWaitAt = 0.0;
    TandemSeats.ShowLate(system, puppet, "out of that seat");
    // Hidden for want of a seat: seen again (TrySeat hides it again if the
    // new seat is taken too).
    TandemVisibility.Show(game, puppet.player, n"noseat", 0.3);
    if EntityID.IsDefined(puppet.car) && (owner != puppet.player || !TDBID.IsValid(record) || !TandemSeats.CarOfSeat(puppet, record)) {
      // (in another of its own, the getting out in between not seen while its
      // body was built again: SpawnPuppet) Left parked where it stopped (ProcessLeaving: copies are not deleted).
      let parked = new TandemLeaving();
      parked.player = puppet.player;
      parked.car = puppet.car;
      parked.bodyGone = true;
      parked.since = system.Now();
      ArrayPush(system.m_leaving, parked);
      puppet.car = none;
    }
    puppet.footAgain = 0.0;
    puppet.footFree = false;
    puppet.footAt = !TDBID.IsValid(record) && EntityID.IsDefined(puppet.mountedCar) ? system.Now() : 0.0;
    if !TDBID.IsValid(record) {
      TandemNative.Log(s"player \(puppet.player): on foot");
      return;
    }
    let remotely = TandemRemoteRules.IsRemoteSlot(TandemNative.RemoteSeatSlot(puppet.player));
    let adopted = false;
    if owner == puppet.player && !EntityID.IsDefined(puppet.car) {
      adopted = TandemSeats.OwnCar(system, puppet, record, body, remotely, true);
    }
    if remotely {
      // Its body stays where it stands: no seat (remote-views.md).
      return;
    }
    puppet.seatedSlot = TandemNative.RemoteSeatSlot(puppet.player);
    puppet.wantsSeat = true;
    if adopted {
      // Its driver was put out this frame (TandemTraffic.Evict): the unmount
      // lands first, or the puppet finds the seat taken and sits beside it.
      puppet.seatRetryAt = system.Now() + 0.5;
    }
  }

  // Whether the copy it has is of the vehicle its seat says (one not said yet
  // counts as such).
  public static func CarOfSeat(puppet: ref<TandemPuppet>, record: TweakDBID) -> Bool {
    return !TDBID.IsValid(record) || !TDBID.IsValid(puppet.carRecord) || record == puppet.carRecord;
  }

  // Its car's copy goes where its player's vehicle is; one of another
  // vehicle, about to be parked (Reseat), stays where it was left.
  public static func FollowCar(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, car: ref<GameObject>) -> Void {
    if TandemSeats.CarOfSeat(puppet, TandemNative.RemoteSeatVehicle(puppet.player)) {
      TandemVehicles.Follow(system.GetGameInstance(), car, puppet.player);
      return;
    }
    let moves = system.Moves();
    moves.SettleBody(moves.MoverOf(car.GetEntityID()), car);
  }

  // The body of a car the player drives itself: true when it is the one it
  // took from the street. A vehicle it took from the street is its car: the
  // body we have of it (the real one when we own the area, our proxy
  // otherwise). Else its own car we have a copy of already (its summoned
  // car, the one it left parked): that body, never a second one on top of
  // it (driven remotely, moved by its state from now on). Else, while it
  // gets into a shared car of that record here whose taking we have not
  // heard yet (its Seat and its claim travel apart: the claim goes to the
  // car's owner first, and TrafficGone{taken} comes back later, after a
  // lost packet or through the host to a third game), no copy for up to
  // AdoptWait: a copy spawned there stood in the street car's body, two
  // cars in one place (they collide and burn), the puppet seated in the
  // copy and the street car left empty. Else a copy of its car.
  // `first`: from Reseat (the wait starts), else from TrySeat.
  public static func OwnCar(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, record: TweakDBID, body: ref<GameObject>, remotely: Bool, first: Bool) -> Bool {
    let game = system.GetGameInstance();
    puppet.carRecord = record;
    if IsDefined(system.m_traffic) {
      let taken = system.m_traffic.TakeAdopted(puppet.player);
      if EntityID.IsDefined(taken) && IsDefined(TandemTraffic.Body(game, taken)) {
        puppet.car = taken;
        puppet.carOurs = false;
        puppet.adoptUntil = 0.0;
        TandemNative.Log(s"player \(puppet.player): drives the vehicle it took from the street");
        return true;
      }
    }
    let at = TandemNative.RemoteVehiclePosition(puppet.player);
    if at.W == 0.0 && IsDefined(body) {
      at = body.GetWorldPosition();
    }
    at.W = 1.0;
    let parked = system.TakeParkedCopy(puppet.player, record, at);
    if EntityID.IsDefined(parked) {
      puppet.car = parked;
      puppet.carOurs = GameInstance.GetDynamicEntitySystem().IsManaged(parked);
      puppet.adoptUntil = 0.0;
      if remotely {
        TandemNative.Log(s"player \(puppet.player): drives \(TandemNames.Of(record)) remotely, its parked copy follows it");
      } else {
        TandemNative.Log(s"player \(puppet.player): drives \(TandemNames.Of(record)), its parked copy");
      }
      return false;
    }
    if !remotely && IsDefined(system.m_traffic) && system.m_traffic.StreetCarAt(record, at, TandemSeats.AdoptReach()) {
      if first {
        puppet.adoptUntil = system.Now() + TandemSeats.AdoptWait();
        TandemNative.Log(s"player \(puppet.player): gets into a street \(TandemNames.Of(record)) whose taking is not heard yet: its body waited for");
        return false;
      }
      if system.Now() < puppet.adoptUntil {
        return false;
      }
      TandemNative.Log(s"player \(puppet.player): the street \(TandemNames.Of(record)) it got into was not said taken in \(TandemSeats.AdoptWait()) s: a copy of its own");
      // Two cars where one stands (the street car's body and this copy):
      // the lesser path, said (AGENTS.md, no silent fallback).
      TandemDegraded.Fallback("taken car copied", s"player \(puppet.player)'s street \(TandemNames.Of(record)) was not said taken in \(TandemSeats.AdoptWait()) s: a copy of its car spawned where it stands");
    }
    puppet.adoptUntil = 0.0;
    puppet.carOurs = true;
    puppet.car = TandemVehicles.SpawnCopy(record, at, TandemNative.RemoteVehicleOrientation(puppet.player));
    TandemNative.Log(s"player \(puppet.player): drives \(TandemNames.Of(record))\(remotely ? " remotely" : ""), copy spawning");
    return false;
  }

  // (TrySeat) The body of its own car: none while the street car it got
  // into is waited for (AwaitsOwnCar).
  public static func OwnBody(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, body: ref<GameObject>) -> ref<GameObject> {
    if TandemSeats.AwaitsOwnCar(system, puppet, body) {
      return null;
    }
    return TandemTraffic.Body(system.GetGameInstance(), puppet.car);
  }

  // The street car it got into, waited for (OwnCar): its taking
  // heard (seated half a second later: its driver's unmount lands first),
  // or a copy once the wait is over. True: no seat this time.
  // Its own car's seat (TrySeat asks only then).
  public static func AwaitsOwnCar(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, body: ref<GameObject>) -> Bool {
    if EntityID.IsDefined(puppet.car) || puppet.adoptUntil <= 0.0 {
      return false;
    }
    let adopted = TandemSeats.OwnCar(system, puppet, TandemNative.RemoteSeatVehicle(puppet.player), body, false, false);
    if adopted || !EntityID.IsDefined(puppet.car) {
      puppet.seatRetryAt = system.Now() + (adopted ? 0.5 : 0.2);
      return true;
    }
    return false;
  }

  // How near a shared car of the record a player sits in must stand for its
  // taking to be waited for (the puppet's body at its door, or its first
  // state), and for how long (a claim's round trip through the host to the
  // owner, a lost packet's resend).
  public static func AdoptReach() -> Float {
    return 8.0;
  }

  public static func AdoptWait() -> Float {
    return 3.0;
  }

  // Mounts the puppet once its vehicle exists: their own car's copy, our
  // car (they ride with us), or another player's copy.
  public static func TrySeat(system: ref<TandemSystem>, puppet: ref<TandemPuppet>) -> Void {
    let game = system.GetGameInstance();
    let entities = GameInstance.GetDynamicEntitySystem();
    let body = entities.GetEntity(puppet.id) as GameObject;
    let owner = TandemNative.RemoteSeatOwner(puppet.player);
    let vehicle: wref<GameObject>;
    if owner == puppet.player {
      vehicle = TandemSeats.OwnBody(system, puppet, body);
    } else if owner == system.m_you {
      let ours: wref<VehicleObject>;
      if VehicleComponent.GetVehicle(game, GetPlayer(game), ours) {
        vehicle = ours;
      } else if EntityID.IsDefined(system.m_ownCar) {
        // Our car while we are away from it: a partner took it (garage.md).
        vehicle = GameInstance.FindEntityByID(game, system.m_ownCar) as GameObject;
      }
    } else {
      for other in system.m_puppets {
        if other.player == owner && EntityID.IsDefined(other.car) {
          vehicle = TandemTraffic.Body(game, other.car);
        }
      }
      // A third player's car its owner left parked: the copy nearest to
      // where this partner sits in it.
      if !IsDefined(vehicle) && IsDefined(body) {
        vehicle = system.ParkedCopyOf(owner, TandemNative.RemoteSeatVehicle(puppet.player), body.GetWorldPosition());
      }
    }
    vehicle = TandemSeats.CopyReady(system, puppet, body, vehicle, owner);
    if !IsDefined(body) || !IsDefined(vehicle) {
      return;
    }
    // Their seat is the one our game is putting an NPC out of (a car they
    // took from the street, TandemTraffic.Evict): waited for, never a seat
    // beside it (traffic-host on 2.51, 2026-12-14: the driver's seat still
    // taken 0.5 s after, the puppet sat in the back).
    if TandemTraffic.SeatBeingFreed(system, vehicle, puppet.seatedSlot, body.GetEntityID()) {
      puppet.seatRetryAt = system.Now() + 0.2;
      return;
    }
    // Their seat if it is free here, else another: the seat may be taken in
    // our world (the host's quest vehicle, an NPC seated in a copy), and a
    // seat the scene's own passenger holds is never taken from it.
    let slot = TandemSeats.SlotFor(system, puppet, body, vehicle);
    if !IsNameValid(slot) {
      if !TandemVisibility.IsHidden(game, puppet.player) {
        TandemNative.Log(s"player \(puppet.player): no free seat in player \(owner)'s vehicle here, hidden until one frees");
      }
      TandemVisibility.Hide(game, puppet.player, n"noseat", 0.3);
      puppet.seatRetryAt = system.Now() + 0.5;
      return;
    }
    TandemVisibility.Show(game, puppet.player, n"noseat", 0.3);
    TandemSeats.SitDown(system, puppet, body, vehicle, slot);
    let theirs = NameToString(puppet.seatedSlot);
    let moved = Equals(slot, puppet.seatedSlot) ? "" : " (theirs, " + theirs + ", is taken here)";
    TandemNative.Log(s"player \(puppet.player): seated in \(NameToString(slot))\(moved) of player \(owner)'s car");
    puppet.seatedSlot = slot;
  }

  // The car's copy once a puppet may be seated in it, else null (waited
  // for). A copy just spawned stands at the world's origin until its place is
  // applied; mounted into it then, the puppet stays where it stood, as a
  // fixed offset in the car (13 of 69 first seats, 3 to 13 m off, a driver
  // sitting in the air beside its car, carentry 2026-12-23; none of 71 into a
  // copy already standing): seated once it is there, 2 s at most. A driver's
  // own copy deleted before it sat in it would leave it standing on the road,
  // moved along with its V: another one, after 2 s. Only of a copy we
  // spawned: a car taken from the street is the world's, streams out and back,
  // and a copy would stand in it.
  public static func CopyReady(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, body: ref<GameObject>, vehicle: ref<GameObject>, owner: Uint32) -> ref<GameObject> {
    if !IsDefined(body) {
      return null;
    }
    if puppet.seatFlight != 0 || TandemSeats.Seen(system, puppet) != 0 {
      // One request at a time: still in the seat it was taken out of, or the
      // mount in another car still on its way (Settle ends either wait).
      puppet.seatRetryAt = system.Now() + 0.05;
      return null;
    }
    if IsDefined(vehicle) && IsDefined(system.Going(vehicle.GetEntityID())) {
      // Asked to be deleted: another copy, once it is gone.
      puppet.seatRetryAt = system.Now() + 0.2;
      return null;
    }
    if IsDefined(vehicle) {
      if !TandemSeats.Placed(vehicle) && !TandemSeats.WaitedOut(system, puppet) {
        puppet.seatRetryAt = system.Now() + 0.1;
        return null;
      }
      puppet.copyWaitAt = 0.0;
      return vehicle;
    }
    if owner == puppet.player && puppet.carOurs && EntityID.IsDefined(puppet.car) && TandemSeats.CopyGone(system, puppet, GameInstance.GetDynamicEntitySystem().IsManaged(puppet.car)) {
      let record = TandemNative.RemoteSeatVehicle(puppet.player);
      puppet.car = EntityID.FromHash(0ul);
      TandemNative.Log(s"player \(puppet.player): its \(TandemNames.Of(record))'s copy went before it sat in it: another");
      if TandemSeats.OwnCar(system, puppet, record, body, false, true) {
        puppet.seatRetryAt = system.Now() + 0.5;
      }
    }
    return null;
  }

  // The wait for a copy's place, 2 s at most: then seated all the same, and
  // the seat's check (CheckSeat) puts it right.
  public static func WaitedOut(system: ref<TandemSystem>, puppet: ref<TandemPuppet>) -> Bool {
    let now = system.Now();
    if puppet.copyWaitAt <= 0.0 {
      puppet.copyWaitAt = now;
      return false;
    }
    if now - puppet.copyWaitAt < 2.0 {
      return false;
    }
    TandemNative.Log(s"player \(puppet.player): its car's copy still has no place after 2 s: seated all the same");
    return true;
  }

  // The copy it waits to sit in is gone: neither spawning nor streamed out
  // (`managed`), for 2 s.
  public static func CopyGone(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, managed: Bool) -> Bool {
    let now = system.Now();
    if managed {
      puppet.copyWaitAt = 0.0;
      return false;
    }
    if puppet.copyWaitAt <= 0.0 {
      puppet.copyWaitAt = now;
      return false;
    }
    if now - puppet.copyWaitAt < 2.0 {
      return false;
    }
    puppet.copyWaitAt = 0.0;
    return true;
  }

  // A body's place is applied: not at the world's origin, where a body just
  // spawned reads until then.
  public static func Placed(vehicle: ref<GameObject>) -> Bool {
    let at = vehicle.GetWorldPosition();
    return AbsF(at.X) + AbsF(at.Y) + AbsF(at.Z) > 0.01;
  }

  // A seated puppet must sit in its seat, in its car's frame, whatever moves
  // the car (a copy teleported or moved every frame, our own car). Mounted
  // into a car copy the frame it was placed, the puppet kept the gap
  // between the car's place then and now as a fixed offset: the driver's
  // puppet 2.5 m behind its copy, or 9 m ahead of it through the windscreen
  // (two games, 2026-11-22). Checked 0.3 s after each seat and every 2 s
  // after that: farther than 0.5 m from its seat (the car's own slot), or
  // out of the car where the slot cannot be read, it is seated again (five
  // times at most in a row).
  public static func CheckSeat(system: ref<TandemSystem>, puppet: ref<TandemPuppet>) -> Void {
    let game = system.GetGameInstance();
    puppet.seatCheckAt = system.Now() + 2.0;
    let car = GameInstance.FindEntityByID(game, puppet.seatedIn) as GameObject;
    let body = GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id) as GameObject;
    if !IsDefined(car) || !IsDefined(body) {
      return;
    }
    // Its seat wanted by someone of our world: the host's scene seating its
    // companion where a guest's puppet sits (an NPC on its way reserves the
    // seat, or is mounted there beside it). Given up, once per seat said:
    // seated elsewhere or hidden until a seat frees (TrySeat), never in the
    // scene's way. Not the driver's (Remount).
    if TandemPuppetRules.YieldsSeat(puppet.seatYielded, VehicleComponent.IsDriverSlot(puppet.seatedSlot), TandemVehicles.SeatClaimed(game, car as VehicleObject, puppet.seatedSlot, puppet.id)) {
      puppet.seatYielded = true;
      TandemNative.Log(s"player \(puppet.player): its seat \(NameToString(puppet.seatedSlot)) is wanted here (reserved, or someone mounted in it): given up");
      TandemSeats.OutToWait(system, puppet, body);
      return;
    }
    let at = TandemVehicles.InCar(car, body.GetWorldPosition());
    let seat = TandemVehicles.SeatInCar(car, puppet.seatedSlot);
    let off = seat.W > 0.0 ? Vector4.Length(at - Vector4(seat.X, seat.Y, seat.Z, 0.0))
      : AbsF(at.X) > 1.5 || AbsF(at.Y) > 2.5 || at.Z < -1.0 || at.Z > 2.0 ? Vector4.Length(at) : 0.0;
    if off <= 0.5 {
      puppet.seatTries = 0;
      // In its seat and drawn there: a new body may be built for it again.
      ArrayRemove(system.m_seatRebuilt, puppet.player);
      return;
    }
    if puppet.seatTries >= 5 {
      if puppet.seatTries == 5 {
        puppet.seatTries += 1;
        TandemNative.Log(s"player \(puppet.player): still \(off) m off its seat in its car after 5 tries: left there");
        TandemSeats.OffForGood(system, puppet);
      }
      return;
    }
    puppet.seatTries += 1;
    TandemNative.Log(s"player \(puppet.player): \(off) m off its seat \(NameToString(puppet.seatedSlot)) in its car (at \(at.X) \(at.Y) \(at.Z) in the car, the seat at \(seat.X) \(seat.Y) \(seat.Z), read \(seat.W > 0.0)): seated again (\(puppet.seatTries))");
    TandemSeats.Remount(system, puppet, body, car);
  }

  // A seated puppet mounted again in its seat: unseated, and seated on a
  // later frame. Mounted again in place the engine mostly keeps it where it
  // is (4 drivers of 7 never came back, every passenger unseated did, logs of
  // 2026-12-20 to 23). An empty driver's seat put our riding V at the copy's
  // wheel (our game drove the copy and the host left it behind, 2026-11-22):
  // the game's own switch, 0.2 s after the seat frees, which PassengerSlides
  // now refuses in a car a player drove. Where it would not (no puppet noted
  // at that wheel), the driver of our ride is mounted again in place.
  public static func Remount(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, body: ref<GameObject>, car: ref<GameObject>) -> Void {
    let game = system.GetGameInstance();
    if VehicleComponent.IsDriverSlot(puppet.seatedSlot) && system.Moves().RideParent(system.WorldNow()) == puppet.seatedIn && TandemSeats.PassengerSlides(car as VehicleObject, false, false, false) {
      TandemSeats.Mount(system, puppet, body, car, puppet.seatedSlot);
      puppet.seatCheckAt = system.Now() + 0.3;
      return;
    }
    TandemSeats.OutToWait(system, puppet, body);
  }

  // Out of its seat to be seated again on a later frame. The seat detached
  // its movement controller: said so, or its player getting out in between
  // left the body frozen on foot until its next seat (LeaveSeat).
  public static func OutToWait(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, body: ref<GameObject>) -> Void {
    TandemSeats.Dismount(system, puppet, body, puppet.seatedIn, puppet.seatedSlot);
    puppet.outOf = puppet.seatedIn;
    puppet.seatedIn = EntityID.FromHash(0ul);
    puppet.wantsSeat = true;
    puppet.seatRetryAt = system.Now() + 0.2;
    puppet.seatCheckAt = 0.0;
    puppet.controlled = false;
  }

  // The car whose wheel is this player's: the one its puppet drives, or is
  // out of for a moment (OutToWait), its copy still moved by their word.
  public static func WheelOf(puppet: ref<TandemPuppet>) -> EntityID {
    if !VehicleComponent.IsDriverSlot(puppet.seatedSlot) {
      return EntityID.FromHash(0ul);
    }
    return EntityID.IsDefined(puppet.seatedIn) ? puppet.seatedIn : puppet.outOf;
  }

  // The seat to put it in (TandemVehicles.FreeSlot), never the wheel of
  // another player who is out of it for a moment.
  public static func SlotFor(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, body: ref<GameObject>, vehicle: ref<GameObject>) -> CName {
    let slot = TandemVehicles.FreeSlot(system.GetGameInstance(), vehicle as VehicleObject, puppet.seatedSlot, body.GetEntityID());
    if VehicleComponent.IsDriverSlot(slot) && system.DrivenByOther(vehicle.GetEntityID(), puppet.player) {
      return n"None";
    }
    return slot;
  }

  // Into its seat the engine's way (vehicles.md, "Getting in and out"),
  // just mounted in it: the vehicle's entry played on the body
  // (TandemVehicles.EnterSeat), its pose stream off until it is over
  // (its player's carries the first-person entry), its seat checked after.
  public static func StartEntry(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, body: ref<GameObject>, car: ref<VehicleObject>, slot: CName) -> Void {
    let game = system.GetGameInstance();
    let started = TandemVehicles.EnterSeat(game, body, car, slot);
    let seconds = TandemPuppetRules.SeatMoveSeconds(TandemVehicles.EntrySeconds(game, car));
    TandemNative.SeatMoving(puppet.player, true);
    puppet.seatMoveUntil = system.Now() + seconds;
    puppet.seatMoveCar = car.GetEntityID();
    puppet.seatMoveSlot = slot;
    puppet.seatMoveOut = false;
    puppet.seatCheckAt = puppet.seatMoveUntil + 0.3;
    TandemNative.Log(s"player \(puppet.player): gets into \(NameToString(slot)) the engine's way (\(seconds) s, workspot \(started))");
  }

  // Out of its seat the engine's way onto its feet: the vehicle's exit
  // played on the body (TandemVehicles.ExitSeat), its pose stream off, the
  // seat's mount let go and our controller back once it is over (EndMove).
  public static func StartExit(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, body: ref<GameObject>, car: ref<VehicleObject>) -> Void {
    let game = system.GetGameInstance();
    TandemVehicles.ExitSeat(game, body, car, puppet.seatedSlot);
    let seconds = TandemPuppetRules.SeatMoveSeconds(TandemVehicles.EntrySeconds(game, car));
    TandemNative.SeatMoving(puppet.player, true);
    puppet.seatMoveUntil = system.Now() + seconds;
    puppet.seatMoveCar = car.GetEntityID();
    puppet.seatMoveSlot = puppet.seatedSlot;
    puppet.seatMoveOut = true;
    puppet.controlled = false;
    puppet.reattachAt = puppet.seatMoveUntil + 0.1;
    TandemNative.Log(s"player \(puppet.player): gets out of \(NameToString(puppet.seatedSlot)) the engine's way (\(seconds) s)");
  }

  // A move of the engine's is over (DriveSeat: its time is up; Reseat: a new
  // seat came, `cut`): the pose stream back; out, the seat's mount let go;
  // in, kept when the body sits mounted in the seat's workspot, waited on a
  // moment when it is mounted out of it (the entry's own end into the
  // seat: puppets::SeatMoveEnd), then kept when it is mounted in that
  // seat's slot of the car (what the fallback's mount would do), else
  // seated again at once (fallback `seat move`).
  // script logic: gathers the body's state into the rule's values and acts
  // on its answer; the rule is core's (puppets::SeatMoveEnd).
  public static func EndMove(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, cut: Bool) -> Void {
    let game = system.GetGameInstance();
    let body = GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id) as GameObject;
    let car = GameInstance.FindEntityByID(game, puppet.seatMoveCar) as GameObject;
    let entered = !puppet.seatMoveOut && !cut && IsDefined(body) && IsDefined(car) && puppet.seatedIn == puppet.seatMoveCar;
    let mounted = GameInstance.GetMountingFacility(game).IsMountedToAnything(puppet.id);
    let inSlot = entered && TandemSeats.MountedIn(game, body, puppet.seatMoveCar, puppet.seatMoveSlot);
    let inSpot = entered && GameInstance.GetWorkspotSystem(game).IsInVehicleWorkspot(car, body, puppet.seatMoveSlot);
    let step = entered ? TandemPuppetRules.SeatMoveEnd(mounted, inSlot, inSpot, system.Now() - puppet.seatMoveUntil) : 0;
    if step == 1 {
      // Settling into the seat: asked again next frame, the seat's check
      // after it.
      puppet.seatCheckAt = MaxF(puppet.seatCheckAt, system.Now() + 0.3);
      return;
    }
    puppet.seatMoveUntil = 0.0;
    TandemNative.SeatMoving(puppet.player, false);
    if !IsDefined(body) {
      return;
    }
    if puppet.seatMoveOut {
      TandemSeats.Dismount(system, puppet, body, puppet.seatMoveCar, puppet.seatMoveSlot);
      TandemNative.Log(s"player \(puppet.player): out of its seat (the engine's exit over)");
      return;
    }
    if !entered {
      return;
    }
    if step == 0 {
      TandemNative.Log(s"player \(puppet.player): in its seat \(NameToString(puppet.seatMoveSlot)) (the engine's entry over)");
      return;
    }
    if step == 3 {
      TandemNative.Log(s"player \(puppet.player): in its seat \(NameToString(puppet.seatMoveSlot)) (the engine's entry over, mounted in the seat's slot out of its workspot: its pose stream draws it)");
      return;
    }
    TandemDegraded.Fallback("seat move", s"player \(puppet.player): the engine's entry of \(NameToString(puppet.seatMoveSlot)) left its body \(mounted ? "mounted" : "unmounted")\(inSlot ? "" : mounted ? " elsewhere" : ""), \(inSpot ? "in" : "out of") the seat's workspot: seated again at once");
    TandemSeats.Mount(system, puppet, body, car, puppet.seatMoveSlot);
    puppet.seatCheckAt = system.Now() + 0.3;
  }

  // The body mounted in `slot` of the vehicle `car`, as the mounting
  // facility reads it.
  public static func MountedIn(game: GameInstance, body: ref<GameObject>, car: EntityID, slot: CName) -> Bool {
    let info = GameInstance.GetMountingFacility(game).GetMountingInfoSingleWithObjects(body);
    return info.parentId == car && Equals(info.slotId.id, slot);
  }

  // ---- one seat request at a time (core's SettleSeat) ----

  public static func Mount(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, body: ref<GameObject>, car: ref<GameObject>, slot: CName) -> Void {
    TandemVehicles.Seat(system.GetGameInstance(), body, car, slot);
    puppet.mountedCar = car.GetEntityID();
    puppet.seatFlight = 1;
    puppet.seatFlightAt = system.Now();
  }

  // Out of `car`. In no vehicle yet, the engine would do nothing: Settle takes
  // it out once its mount has landed.
  public static func Dismount(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, body: ref<GameObject>, car: EntityID, slot: CName) -> Void {
    if puppet.seatFlight == 1 && TandemSeats.Seen(system, puppet) == 0 {
      return;
    }
    // Its seat's workspot first, as the game's own forced way out does
    // (PutOut): let go of by its mount alone, out of a car still rolling, the
    // game's controller stayed on the body and refused ours (three such exits
    // of three; none of eight the engine's way), and it stood frozen until it
    // was built again (`seat stuck`, 2026-12-26).
    let inSpot = TandemVehicles.LeaveSeatSpot(system.GetGameInstance(), body, car);
    TandemNative.LogDebug(s"player \(puppet.player): out of \(NameToString(slot)) at once (in a workspot: \(inSpot))\(TandemPuppetDriving.DriverText(TandemNative.BodyDriver(body)))");
    TandemVehicles.Unseat(system.GetGameInstance(), body, car, slot);
    puppet.seatFlight = 2;
    puppet.seatFlightAt = system.Now();
  }

  // The vehicle the engine has this body in, whichever, and its seat there
  // (none: in none; a grapple's or a carrier's mount is no vehicle's).
  public static func VehicleOf(game: GameInstance, id: EntityID, out slot: CName) -> EntityID {
    let info = GameInstance.GetMountingFacility(game).GetMountingInfoSingleWithIds(id);
    slot = info.slotId.id;
    let parent = GameInstance.FindEntityByID(game, info.parentId);
    return IsDefined(parent) && !IsDefined(parent as VehicleObject) ? EntityID.FromHash(0ul) : info.parentId;
  }

  // Where the engine has it (core's SeatSeen): 0 in no vehicle, 1 in the one
  // it was last mounted in, 2 in another (a mount that landed after its next
  // was asked for).
  public static func Seen(system: ref<TandemSystem>, puppet: ref<TandemPuppet>) -> Int32 {
    let slot: CName; // assigned on every path: VehicleOf writes it
    let at = TandemSeats.VehicleOf(system.GetGameInstance(), puppet.id, slot);
    return !EntityID.IsDefined(at) ? 0 : at == puppet.mountedCar ? 1 : 2;
  }

  // Out of the vehicle the engine has this body in, if any.
  public static func OutOfAny(game: GameInstance, id: EntityID) -> Bool {
    let slot: CName; // assigned on every path: VehicleOf writes it
    let at = TandemSeats.VehicleOf(game, id, slot);
    let body = GameInstance.GetDynamicEntitySystem().GetEntity(id) as GameObject;
    if !EntityID.IsDefined(at) || !IsDefined(body) {
      return false;
    }
    TandemVehicles.LeaveSeatSpot(game, body, at);
    TandemVehicles.Unseat(game, body, at, slot);
    return true;
  }

  // Whether a partner's puppet is in this vehicle by the engine, or a mount in
  // it may still land (a leaving one's too), or the engine's own way in or
  // out plays: nothing may be deleted under it.
  public static func PuppetIn(system: ref<TandemSystem>, vehicle: EntityID) -> Bool {
    let game = system.GetGameInstance();
    let slot: CName; // assigned on every path: VehicleOf writes it
    for puppet in system.m_puppets {
      let moves = puppet.seatMoveUntil > 0.0 && puppet.seatMoveCar == vehicle;
      if moves || (puppet.seatFlight == 1 && puppet.mountedCar == vehicle) || TandemSeats.VehicleOf(game, puppet.id, slot) == vehicle {
        return EntityID.IsDefined(vehicle);
      }
    }
    for leaving in system.m_leaving {
      if !leaving.bodyGone && (leaving.mountUntil > 0.0 && leaving.mountedCar == vehicle || TandemSeats.VehicleOf(game, leaving.id, slot) == vehicle) {
        return EntityID.IsDefined(vehicle);
      }
    }
    return false;
  }

  // A leaving body still to wait for before it is deleted: mounted (2 s at
  // most), or a mount asked for it that has not landed (1 s), taken out if it
  // does.
  public static func LeavesSeat(game: GameInstance, leaving: ref<TandemLeaving>, now: Float) -> Bool {
    if leaving.mountUntil <= 0.0 {
      TandemVehicles.ForgetMount(GameInstance.GetDynamicEntitySystem().GetEntity(leaving.id) as GameObject);
    }
    if leaving.mountUntil > 0.0 && TandemSeats.OutOfAny(game, leaving.id) {
      leaving.mountUntil = 0.0;
      leaving.since = now;
      return true;
    }
    if GameInstance.GetMountingFacility(game).IsMountedToAnything(leaving.id) {
      // (back in by itself: out again, deleted the tick it is)
      TandemSeats.OutOfAny(game, leaving.id);
      return now - leaving.since < 2.0;
    }
    return now < leaving.mountUntil;
  }

  // Taken out a moment ago to be seated again: no controller offered by the
  // engine is taken for it (it comes off at the mount, and comes back when
  // its player gets out instead: PutBack).
  public static func InBetween(system: ref<TandemSystem>, puppet: ref<TandemPuppet>) -> Bool {
    return EntityID.IsDefined(puppet.outOf) && system.Now() - puppet.seatFlightAt < 1.0;
  }

  // What its player's word says of its body now (core's SeatWant).
  public static func Wants(puppet: ref<TandemPuppet>) -> Int32 {
    if puppet.seatMoveUntil > 0.0 {
      return 3;
    }
    return EntityID.IsDefined(puppet.seatedIn) ? 1 : puppet.wantsSeat ? 2 : 0;
  }

  // Each tick, before anything else of its seat: what the engine shows set
  // right against its player's word (core's SettleSeat). A body in the car
  // with no seat of its own (a mount that landed after it was taken out) sat
  // there for good, and driven by our controller too it flew off
  // (seat-exit-in-wait, 2026-12-24). A train's seat is Transit.reds' during
  // the ride; still in it after, it is taken out here.
  public static func Settle(system: ref<TandemSystem>, puppet: ref<TandemPuppet>) -> Void {
    let body = GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id);
    if !IsDefined(body) || puppet.transitMode == 1 {
      return;
    }
    let want = TandemSeats.Wants(puppet);
    let answer = TandemPuppetRules.SettleSeat(want, TandemSeats.Seen(system, puppet), puppet.seatFlight, system.Now() - puppet.seatFlightAt, puppet.settleTries, ArrayContains(system.m_seatRebuilt, puppet.player));
    let act = (answer / 4) % 4; // steps: a whole number, the rule's answer
    if act != 0 || answer % 4 != puppet.seatFlight {
      puppet.seatFlightAt = system.Now();
    }
    puppet.seatFlight = answer % 4;
    let again = answer / 32 != puppet.settleTries || puppet.settleTries < 6; // steps: a count, from the same answer
    puppet.settleTries = answer / 32; // steps: the same count
    TandemSeats.Forget(puppet, body as GameObject, want);
    if act != 0 {
      TandemSeats.SetRight(system, puppet, act, again);
    } else if want == 0 && EntityID.IsDefined(puppet.mountedCar) && (answer / 16) % 2 == 1 { // steps: a bit of the answer
      // Out of a seat of ours and on its feet for good (in a seat: once drawn
      // there too, CheckSeat). Not a body just built, not seated yet.
      ArrayRemove(system.m_seatRebuilt, puppet.player);
    }
  }

  // (Settle) While its player's word has it in no seat and no mount of ours is
  // on its way, its own mind is to want none (TandemVehicles.ForgetMount): the
  // request of a mount may reach it after the body was taken out.
  private static func Forget(puppet: ref<TandemPuppet>, body: ref<GameObject>, want: Int32) -> Void {
    if want != 0 && want != 2 || puppet.seatFlight == 1 || !EntityID.IsDefined(puppet.mountedCar) {
      return;
    }
    let done = TandemVehicles.ForgetMount(body);
    if done == 1 || done == 2 && !puppet.mindStays {
      TandemNative.Log(s"player \(puppet.player): its body's own mind wanted back in the car: \(done == 1 ? "that request taken off" : "that request stays, whatever we do")");
    }
    puppet.mindStays = done == 2;
  }

  // (Settle) 1: out of the vehicle it is in; 2: its seat asked for anew; 3: a
  // new body. `said`: in the log (not each of the tries of a body stuck for
  // good).
  public static func SetRight(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, act: Int32, said: Bool) -> Void {
    let game = system.GetGameInstance();
    let body = GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id) as GameObject;
    if !IsDefined(body) {
      return;
    }
    if act == 3 {
      TandemDegraded.Fallback("seat stuck", s"player \(puppet.player): the engine left its body \(TandemSeats.Seen(system, puppet) != 0 ? "in a car it has no seat in" : "out of its seat") after \(TandemSeats.MostTries()) tries: its body built again");
      if !ArrayContains(system.m_seatRebuilt, puppet.player) {
        ArrayPush(system.m_seatRebuilt, puppet.player);
      }
      system.AskRebuild(puppet.player);
      return;
    }
    let slot: CName; // assigned on every path: VehicleOf writes it
    let at = TandemSeats.VehicleOf(game, puppet.id, slot);
    if said {
      TandemNative.Log(act == 2
        ? s"player \(puppet.player): not in its seat \(NameToString(puppet.seatedSlot)) by the engine: asked for anew (\(puppet.settleTries))"
        : s"player \(puppet.player): still in \(NameToString(slot)) of \(at == puppet.mountedCar ? "the car" : "another car") by the engine, not by their word: taken out (\(puppet.settleTries))");
    }
    if act == 1 {
      TandemVehicles.Unseat(game, body, at, slot);
    }
    // The mount detached our controller, if it was on.
    puppet.controlled = false;
    if EntityID.IsDefined(puppet.seatedIn) {
      // Its seat is still its own: seated in it once it is out.
      puppet.outOf = puppet.seatedIn;
      puppet.seatedIn = EntityID.FromHash(0ul);
      puppet.wantsSeat = true;
      puppet.seatRetryAt = system.Now() + 0.2;
      puppet.seatCheckAt = 0.0;
    }
    TandemSeats.PutBack(system, puppet, body);
  }

  // (CheckSeat) Mounted in its seat, drawn beside it whatever was tried: a new
  // body too, once.
  public static func OffForGood(system: ref<TandemSystem>, puppet: ref<TandemPuppet>) -> Void {
    if !ArrayContains(system.m_seatRebuilt, puppet.player) {
      TandemSeats.SetRight(system, puppet, 3, true);
    }
  }

  // Core's kSeatTries, for the log.
  public static func MostTries() -> Int32 {
    return 5;
  }

  // Its player got out, or changed seat, while it was out of its seat to be
  // seated again (OutToWait): its movement controller, which the seat had
  // detached, is put back once it stands on foot.
  public static func PutBack(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, body: ref<GameObject>) -> Void {
    if !puppet.controlled && IsDefined(body) && !puppet.wantsSeat {
      puppet.reattachAt = system.Now() + TandemPuppetRules.ReattachDelay(-1.0);
    }
  }

  // Out of the seat it sat in, for a seat said (Reseat): a move of the
  // engine's still playing ended first; then out the engine's way when its
  // player got out by the door onto its feet (not to another seat: `toSeat`),
  // else at once. Notes whether the new seat was asked for on foot.
  public static func LeaveSeat(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, body: ref<GameObject>, toSeat: Bool) -> Void {
    if puppet.seatMoveUntil > 0.0 {
      TandemSeats.EndMove(system, puppet, true);
    }
    puppet.seatFromFoot = !EntityID.IsDefined(puppet.seatedIn) && puppet.controlled;
    if !EntityID.IsDefined(puppet.seatedIn) || !IsDefined(body) {
      TandemSeats.PutBack(system, puppet, body);
      return;
    }
    let game = system.GetGameInstance();
    let car = GameInstance.FindEntityByID(game, puppet.seatedIn) as VehicleObject;
    let sinceHard = puppet.hardExitAt > 0.0 ? system.Now() - puppet.hardExitAt : -1.0;
    let speed = IsDefined(car) ? Vector4.Length(car.GetLinearVelocity()) : 0.0;
    if IsDefined(car) && !toSeat && TandemSeats.Seen(system, puppet) == 1 && TandemPuppetRules.ExitMove(sinceHard, speed, TandemNative.EngineOn("slide guard")) {
      TandemSeats.StartExit(system, puppet, body, car);
      return;
    }
    TandemSeats.Dismount(system, puppet, body, puppet.seatedIn, puppet.seatedSlot);
    // Mounting detached its movement controller: put ours back once the body
    // is on foot again (DrivePuppets).
    puppet.controlled = false;
    puppet.reattachAt = system.Now() + TandemPuppetRules.ReattachDelay(sinceHard);
  }

  // Seated from afar (farther than an arrival's jump, or just arrived): its
  // player's game is in a loading screen, and the pose we hold is the one
  // before it, a V standing through the car's roof. Hidden until a pose of
  // the seat comes (core's SeatPoseLate; LatePose each tick, DriveBody).
  public static func HideLate(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, body: ref<GameObject>, vehicle: ref<GameObject>) -> Void {
    let far = Vector4.Distance(body.GetWorldPosition(), vehicle.GetWorldPosition());
    let posed = TandemNative.RemotePoseUs(puppet.player);
    if (far <= TandemPuppetDriving.ArrivalJump() && puppet.arrivalAt <= 0.0) || !TandemPuppetRules.SeatPoseLate(posed, posed, 0.0) {
      return;
    }
    puppet.latePoseAt = system.Now();
    puppet.latePoseFrom = posed;
    TandemVisibility.Hide(system.GetGameInstance(), puppet.player, n"latepose", 0.0);
    TandemNative.Log(s"player \(puppet.player): seated from \(Cast<Int32>(far)) m away: hidden until a pose of the seat comes");
  }

  public static func LatePose(system: ref<TandemSystem>, puppet: ref<TandemPuppet>) -> Void {
    if puppet.latePoseAt > 0.0 && !TandemPuppetRules.SeatPoseLate(TandemNative.RemotePoseUs(puppet.player), puppet.latePoseFrom, system.Now() - puppet.latePoseAt) {
      TandemSeats.ShowLate(system, puppet, "its pose of the seat");
    }
  }

  public static func ShowLate(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, why: String) -> Void {
    if puppet.latePoseAt <= 0.0 {
      return;
    }
    TandemNative.Log(s"player \(puppet.player): shown again \(FloatToStringPrec(system.Now() - puppet.latePoseAt, 1)) s after (\(why))");
    puppet.latePoseAt = 0.0;
    TandemVisibility.Show(system.GetGameInstance(), puppet.player, n"latepose", TandemPuppetDriving.ArrivalFade());
  }

  // Mounted in the free seat found (TrySeat): the engine's entry played when
  // it walked there on foot and the vehicle stands still beside it, else at
  // once as before.
  public static func SitDown(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, body: ref<GameObject>, vehicle: ref<GameObject>, slot: CName) -> Void {
    let game = system.GetGameInstance();
    let car = vehicle as VehicleObject;
    let speed = IsDefined(car) ? Vector4.Length(car.GetLinearVelocity()) : 0.0;
    let animate = IsDefined(car) && TandemPuppetRules.EnterMove(puppet.seatFromFoot, Vector4.Distance(body.GetWorldPosition(), vehicle.GetWorldPosition()), speed, TandemNative.EngineOn("slide guard"));
    puppet.seatFromFoot = false;
    TandemSeats.HideLate(system, puppet, body, vehicle);
    TandemSeats.Mount(system, puppet, body, vehicle, slot);
    TandemSeats.NoteDriver(car, slot, puppet.player);
    puppet.seatedIn = vehicle.GetEntityID();
    puppet.outOf = EntityID.FromHash(0ul);
    puppet.wantsSeat = false;
    puppet.seatCheckAt = system.Now() + 0.3;
    if animate {
      TandemSeats.StartEntry(system, puppet, body, car, slot);
    }
  }

  // A player's puppet seated at the wheel: the driver's seat is theirs in
  // that car (PassengerSlides) after they step out.
  public static func NoteDriver(car: ref<VehicleObject>, slot: CName, player: Uint32) -> Void {
    if IsDefined(car) && VehicleComponent.IsDriverSlot(slot) {
      car.tandemPuppetDrove = player;
    }
  }

  // Whether the vehicle state machine may move our V from the passenger's
  // seat to an empty driver's seat (VehicleTransition.
  // PassangerSwitchSeatsCondition: vanilla does it unasked, 0.2 s after the
  // seat frees, there being no other driver than an NPC who leaves). In a
  // session not in a car another player drove: gunfight2-223349 (rc-041b,
  // 2026-12-23), Nova stepped out of her car for a moment and Rook, her
  // passenger, was at once at her wheel on both games ("our seat:
  // seat_front_left (car of player 1)"); Nova could not get back in (seat
  // taken), and Rook drove the host's car. A quest's forced switch and an
  // exit through the far door (validSwitchSeatExitRequest) stay the game's,
  // and so does the way in by the passenger's door to a free wheel (`wayIn`:
  // EnteringDecisions asks for the same switch, over to the wheel): refused
  // too, our V could not drive its own car from that door once a partner
  // had driven it.
  public static func PassengerSlides(car: ref<VehicleObject>, forced: Bool, exiting: Bool, wayIn: Bool) -> Bool {
    return forced || exiting || wayIn || !IsDefined(car) || car.tandemPuppetDrove == 0u || TandemNative.You() == 0u;
  }

  // Whether our V, `seconds` into the state that asks for the switch, is on
  // its way in (EnteringDecisions; a V already seated: PassengerDecisions)
  // to a wheel no player's puppet held since it began: with a partner at
  // the wheel then, on its way out of it or about to take it, our V got in
  // beside them and stays there.
  public static func WayIn(state: ref<VehicleTransition>, car: ref<VehicleObject>, seconds: Float, now: Float) -> Bool {
    return IsDefined(state as EnteringDecisions) && IsDefined(car) && (car.tandemPuppetDrove == 0u || now - car.tandemWheelHeldAt > seconds);
  }

  // The car whose wheel it holds, is out of for a moment, or waits for.
  public static func HeldCar(puppet: ref<TandemPuppet>) -> EntityID {
    let wheel = TandemSeats.WheelOf(puppet);
    return EntityID.IsDefined(wheel) ? wheel : puppet.car;
  }

  // Our own V took the wheel its driver's puppet is out of for a moment (or
  // for want of a seat): the car is ours to drive, not moved by their word.
  public static func WeDrive(game: GameInstance, puppet: ref<TandemPuppet>, car: ref<GameObject>) -> Bool {
    if EntityID.IsDefined(puppet.seatedIn) {
      return false;
    }
    let ride = GameInstance.GetMountingFacility(game).GetMountingInfoSingleWithObjects(GetPlayer(game));
    return ride.parentId == car.GetEntityID() && VehicleComponent.IsDriverSlot(ride.slotId.id);
  }

  // Each tick (DriveSeat): the car whose wheel this puppet holds (seated at
  // it, its exit from it still playing) or waits for (its own car's), noted
  // on the car for WayIn, on the world's clock as the state's own time.
  public static func HoldWheel(system: ref<TandemSystem>, puppet: ref<TandemPuppet>) -> Void {
    let leaves = puppet.seatMoveUntil > 0.0 && puppet.seatMoveOut;
    if !VehicleComponent.IsDriverSlot(leaves ? puppet.seatMoveSlot : puppet.seatedSlot) {
      return;
    }
    let id = leaves ? puppet.seatMoveCar : TandemSeats.HeldCar(puppet);
    if !EntityID.IsDefined(id) || (!leaves && !puppet.wantsSeat && !EntityID.IsDefined(puppet.seatedIn)) {
      return;
    }
    let car = GameInstance.FindEntityByID(system.GetGameInstance(), id) as VehicleObject;
    if IsDefined(car) {
      car.tandemPuppetDrove = puppet.player;
      car.tandemWheelHeldAt = system.WorldNow();
    }
  }
}

// The id of the last player whose puppet sat at this vehicle's wheel (0:
// none): TandemSeats.NoteDriver, read by PassengerSlides.
@addField(VehicleObject)
public let tandemPuppetDrove: Uint32;

// When a player's puppet last held this vehicle's wheel or waited for it
// (the world's clock): TandemSeats.HoldWheel, read by WayIn.
@addField(VehicleObject)
public let tandemWheelHeldAt: Float;

// A passenger's switch to the free driver's seat, kept from taking a
// player's wheel (TandemSeats.PassengerSlides). Only reads: a state of the
// vehicle state machine runs in the puppets' update jobs.
@wrapMethod(VehicleTransition)
protected final const func PassangerSwitchSeatsCondition(const stateContext: ref<StateContext>, const scriptInterface: ref<StateGameScriptInterface>) -> Bool {
  if !wrappedMethod(stateContext, scriptInterface) {
    return false;
  }
  let forced = stateContext.GetTemporaryBoolParameter(n"switchSeats");
  let exiting = stateContext.GetPermanentBoolParameter(n"validSwitchSeatExitRequest");
  let car = scriptInterface.owner as VehicleObject;
  let wayIn = TandemSeats.WayIn(this, car, this.GetInStateTime(), TandemClock.World(scriptInterface.GetGame()));
  return TandemSeats.PassengerSlides(car, forced.value, exiting.value, wayIn);
}
