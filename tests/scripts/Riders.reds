// scripts/tandem/Npcs.reds' riders outside the game: a proxy whose owner says
// it sits in a vehicle is out of sight until it sits there (WaitUnseen,
// ShowSitting), one seat at a time (npcs::kSeatEvery), and never stays so.
// The seat itself is the engine's: "riders" has a mount taken at once.

// The rules as core/src/npcs.cpp answers them.
public abstract class VmStubsRiders {
  public static func TandemNpcRules_FollowsSeat(ready: Bool, dead: Bool, down: Bool, seen: Bool) -> Bool {
    return !dead && (ready || (seen && !down));
  }

  public static func TandemNpcRules_ReattachDue(reattachAt: Float, now: Float) -> Bool {
    return reattachAt > 0.0 && now >= reattachAt;
  }

  public static func TandemNpcRules_SeatIdle(changed: Bool, retryAt: Float, now: Float) -> Bool {
    return !changed || now < retryAt;
  }

  public static func TandemNpcRules_Riding(mounted: Bool, rodeAt: Float, now: Float) -> Bool {
    return mounted;
  }

  public static func TandemNpcRules_GuardDue(guardAt: Float, now: Float) -> Bool {
    return false;
  }

  public static func TandemNpcRules_SeatWaits(hold: Bool, riding: Bool, guardOff: Bool, noStreetSeats: Bool, street: Bool) -> Bool {
    return hold || (riding && guardOff) || (noStreetSeats && street);
  }

  public static func TandemNpcRules_BodySettle(bodyAt: Float, now: Float) -> Float {
    return now - bodyAt < 1.0 ? now + 0.25 : -1.0;
  }

  public static func TandemNpcRules_SeatGate(streetCar: Bool, shownFor: Float, gateAt: Float, now: Float) -> Float {
    if streetCar && shownFor < 2.0 {
      return now + 0.5;
    }
    return now < gateAt && now >= gateAt - 0.25 ? gateAt : -1.0;
  }

  public static func TandemNpcRules_ReadHips(found: Bool, overRoot: Float) -> Int32 {
    return !found || overRoot < -0.3 || overRoot > 1.2 ? 0 : overRoot < 0.8 ? 1 : 2;
  }

  public static func TandemNpcRules_DrawsRider(hips: Int32, judged: Bool, must: Bool, sat: Float) -> Int32 {
    if sat < 0.29 {
      return 0;
    }
    return must || !judged || hips == 1 ? 1 : sat >= 5.0 ? 2 : 0;
  }

  public static func TandemNpcRules_HidesRider(before: Int32, now: Int32, judged: Bool, must: Bool) -> Bool {
    return judged && !must && before == 2 && now == 2;
  }

  public static func TandemNpcRules_SeatsFirst(metres: Float, best: Float) -> Bool {
    return best < 0.0 || metres < best;
  }

  public static func TandemNpcRules_SeatEvery() -> Float {
    return 0.25;
  }

  public static func TandemNpcRules_SeatCheck() -> Float {
    return 0.5;
  }

  public static func TandemNpcRules_ControllerDue(seenAt: Float, now: Float) -> Bool {
    return seenAt > 0.0 && now - seenAt >= 2.0;
  }

  public static func TandemRegions_EffectsOf(npc: Uint32) -> array<TandemRegionEffect> {
    let none: array<TandemRegionEffect>;
    return none;
  }

  public static func TandemNpcRules_JoinsCrowd(placed: Bool, story: Bool, fighting: Bool, seated: Bool, down: Bool) -> Bool {
    return false;
  }

  public static func TandemRegions_Adopt(npc: Uint32, accepted: Bool) -> Void {}

  public static func TandemNpcRules_AdoptRefused(dead: Bool, bodyDead: Bool, away: Bool) -> Bool {
    return dead || bodyDead || away;
  }

  public static func TandemNpcRules_KeepsSeat(seated: Bool, street: Bool, mine: Bool) -> Bool {
    return seated && street && mine;
  }

  public static func TandemNpcRules_SeatLost(alive: Bool, inSeat: Bool, tries: Int32, since: Float, now: Float) -> TandemNpcSince {
    let answer: TandemNpcSince;
    answer.since = 0.0;
    answer.due = false;
    if alive && !inSeat && tries < 5 {
      answer.since = since <= 0.0 ? now : since;
      answer.due = since > 0.0 && now - since >= 1.0;
    }
    return answer;
  }
}

// Its hips over its root: "hips N" in centimetres, else those of one that sits.
@wrapMethod(TandemNpcs)
public static func Bones(body: ref<ScriptedPuppet>) -> Vector4 {
  if TandemVmGetInt("riders") == 0 {
    return wrappedMethod(body);
  }
  let said = TandemVmGetInt(s"hips \(EntityID.GetHash(body.GetEntityID()))");
  let hips = said == 0 ? 0.67 : Cast<Float>(said) / 100.0;
  return new Vector4(hips, hips + 0.3, 0.0, 1.0);
}

// The seat's workspot itself is the engine's: "spots" counts who is in one.
@wrapMethod(TandemVehicles)
public static func SeatSpot(game: GameInstance, child: ref<GameObject>, car: ref<VehicleObject>, slot: CName) -> Bool {
  if TandemVmGetInt("riders") == 0 {
    return wrappedMethod(game, child, car, slot);
  }
  TandemVmSetInt("spots", TandemVmGetInt("spots") + 1);
  TandemVmSetInt("spots asked", TandemVmGetInt("spots asked") + 1);
  return true;
}

@wrapMethod(TandemVehicles)
public static func LeaveSeatSpot(game: GameInstance, child: ref<GameObject>, parentID: EntityID) -> Bool {
  if TandemVmGetInt("riders") == 0 {
    return wrappedMethod(game, child, parentID);
  }
  TandemVmSetInt("spots", TandemVmGetInt("spots") - 1);
  return true;
}

// Each body's vehicle and seat.
public class VmRides extends VmMounting {
  public let vmRiders: array<EntityID>;
  public let vmCars: array<EntityID>;
  public let vmSlots: array<CName>;

  public final func IsMountedToAnything(child: EntityID) -> Bool {
    return ArrayContains(this.vmRiders, child);
  }

  // How many of a car's riders sit in `slot` (none: in any), but for `child`.
  public static func Taken(car: EntityID, slot: CName, child: EntityID) -> Int32 {
    let rides = VmRides.Get();
    let taken = 0;
    let i = 0;
    while i < ArraySize(rides.vmCars) {
      if rides.vmCars[i] == car && rides.vmRiders[i] != child && (Equals(slot, n"None") || Equals(rides.vmSlots[i], slot)) {
        taken += 1;
      }
      i += 1;
    }
    return taken;
  }

  public static func Get() -> ref<VmRides> {
    return TandemVmGet("GetMountingFacility") as VmRides;
  }

  public static func In(child: EntityID, car: EntityID) -> Bool {
    let rides = VmRides.Get();
    let i = ArrayFindFirst(rides.vmRiders, child);
    return i >= 0 && rides.vmCars[i] == car;
  }
}

@wrapMethod(TandemVehicles)
public static func FreeSlot(game: GameInstance, vehicle: ref<VehicleObject>, wanted: CName, child: EntityID) -> CName {
  if TandemVmGetInt("riders") == 0 {
    return wrappedMethod(game, vehicle, wanted, child);
  }
  if TandemVmGetInt("street") == 1 {
    return IsDefined(vehicle) && VmRides.Taken(vehicle.GetEntityID(), wanted, child) == 0 ? wanted : n"None";
  }
  let taken = IsDefined(vehicle) && ArrayContains(VmRides.Get().vmCars, vehicle.GetEntityID()) && !VmRides.In(child, vehicle.GetEntityID());
  if taken && TandemVmGetInt("a back seat") == 1 {
    return n"seat_back_left";
  }
  return IsDefined(vehicle) && !taken ? wanted : n"None";
}

@wrapMethod(TandemVehicles)
public static func Seat(game: GameInstance, child: ref<GameObject>, parent: ref<GameObject>, slot: CName) -> Void {
  if TandemVmGetInt("riders") == 0 {
    wrappedMethod(game, child, parent, slot);
    return;
  }
  ArrayPush(VmRides.Get().vmRiders, child.GetEntityID());
  ArrayPush(VmRides.Get().vmCars, parent.GetEntityID());
  ArrayPush(VmRides.Get().vmSlots, slot);
}

@wrapMethod(TandemVehicles)
public static func Unseat(game: GameInstance, child: ref<GameObject>, parentID: EntityID, slot: CName) -> Void {
  if TandemVmGetInt("riders") == 0 {
    wrappedMethod(game, child, parentID, slot);
    return;
  }
  let rides = VmRides.Get();
  let i = ArrayFindFirst(rides.vmRiders, child.GetEntityID());
  if i >= 0 {
    ArrayErase(rides.vmRiders, i);
    ArrayErase(rides.vmCars, i);
    ArrayErase(rides.vmSlots, i);
  }
}

@wrapMethod(VehicleComponent)
public final static func IsMountedToProvidedVehicle(gi: GameInstance, ownerID: EntityID, vehicle: wref<VehicleObject>) -> Bool {
  if TandemVmGetInt("riders") == 0 {
    return wrappedMethod(gi, ownerID, vehicle);
  }
  return IsDefined(vehicle) && VmRides.In(ownerID, vehicle.GetEntityID());
}

@wrapMethod(VehicleComponent)
public final static func SetAnimsetOverrideForPassenger(passenger: wref<GameObject>, vehicleID: EntityID, slotName: CName, value: Float) -> array<CName> {
  let none: array<CName>;
  return TandemVmGetInt("riders") == 0 ? wrappedMethod(passenger, vehicleID, slotName, value) : none;
}

// What is animated out of our camera's sight, by whose wish: "awake ID".
@wrapMethod(GameObject)
public final static func ToggleForcedVisibilityInAnimSystemEvent(owner: ref<GameObject>, sourceName: CName, isVisibe: Bool, opt transitionTime: Float) -> Void {
  if TandemVmGetInt("riders") == 0 || NotEquals(sourceName, n"tandem_rider") {
    wrappedMethod(owner, sourceName, isVisibe, transitionTime);
    return;
  }
  let key = s"awake \(EntityID.GetHash(owner.GetEntityID()))";
  TandemVmSetInt(key, TandemVmGetInt(key) + (isVisibe ? 1 : -1));
}

public class VmPaysNothing extends PlayerDevelopmentSystem {
  public final func QueueRequest(request: ref<ScriptableSystemRequest>) -> Void {}
}

// Its death itself is the engine's.
@wrapMethod(TandemNpcs)
private func DieHere(proxy: ref<TandemNpcProxy>, body: ref<ScriptedPuppet>, killer: Uint32, pool: Bool) -> Void {
  if TandemVmGetInt("riders") == 0 {
    wrappedMethod(proxy, body, killer, pool);
  }
}

// The stance as the animations were last told it.
public class VmStates extends NPCStatesComponent {
  public let vmStance: Int32;

  protected final func GetReplicatedStanceState() -> Int32 {
    return this.vmStance;
  }

  public final func GetReplicatedUpperBodyState() -> Int32 {
    return 0;
  }

  protected final func SetReplicatedStanceState(stance: Int32) -> Bool {
    this.vmStance = stance;
    return true;
  }
}

@wrapMethod(NPCStatesComponent)
private final func UpdateStanceState() -> Void {
  if TandemVmGetInt("riders") == 0 {
    wrappedMethod();
    return;
  }
  TandemVmSetInt("stance told", TandemVmGetInt("stance told") + 1);
}

@addMethod(ScriptedPuppet)
public func VmStands() -> Void {
  let states = new VmStates();
  states.vmStance = EnumInt(gamedataNPCStanceState.Stand);
  this.m_statesComponent = states;
}

@addMethod(TandemNpcAnims)
public func VmFights(npc: Uint32, on: Bool) -> Void {
  let proxy = this.FindProxy(npc);
  if !IsDefined(proxy) {
    proxy = new TandemNpcAnimProxy();
    proxy.npc = npc;
    ArrayPush(this.m_proxies, proxy);
  }
  proxy.anim.highLevel = on ? 2 : 5;
}

@addMethod(TandemSystem)
public func VmTraffic(traffic: ref<TandemTraffic>) -> Void {
  this.m_traffic = traffic;
}

// A tick of the seats, as Follow asks them.
@addMethod(TandemNpcs)
public func VmTestSeats(now: Float) -> Void {
  this.m_now = now;
  this.m_seatBid = null;
  this.m_seatBidMetres = -1.0;
  for proxy in this.m_proxies {
    if TandemNpcRules.FollowsSeat(proxy.ready, proxy.dead, proxy.down, proxy.seenAt > 0.0) {
      this.FollowSeat(proxy, now);
    }
  }
  if IsDefined(this.m_seatBid) {
    this.SeatNow(this.m_seatBid, now);
  }
}

@addMethod(TandemNpcs)
public func VmTestFights(npc: Uint32, on: Bool) -> Void {
  this.m_anims.VmFights(npc, on);
}

// The reactions of these tests ("reactions"), and the seat's own animations,
// which are the engine's: what is asked of them.
@wrapMethod(TandemReactionsSync)
public static func Of(game: GameInstance) -> ref<TandemReactionsSync> {
  let ours = TandemVmGet("reactions") as TandemReactionsSync;
  return IsDefined(ours) ? ours : wrappedMethod(game);
}

@wrapMethod(TandemReactionsSync)
private func DiesSeated(npc: Uint32, body: ref<NPCPuppet>, knockedOut: Bool) -> Void {
  TandemVmSetStr("slumps", TandemVmGetStr("slumps") + s"\(npc) \(knockedOut);");
}

@wrapMethod(TandemReactionsSync)
public static func SeatDeath(game: GameInstance, body: ref<NPCPuppet>) -> Int32 {
  return TandemVmGetInt("seat death");
}

@addMethod(TandemReactionsSync)
public func VmTestSlump(body: ref<NPCPuppet>, now: Float) -> String {
  let said = "";
  for death in this.m_deaths {
    said += s"\(this.SeatedDeath(death, body, now));";
  }
  return said;
}

@addMethod(TandemReactionsSync)
public func VmTestStart() -> Void {
  this.m_game = GetGameInstance();
}

@addMethod(TandemNpcs)
public func VmTestKnockOut(npc: Uint32) -> Void {
  this.KnockOut(npc, 0u);
}

@addMethod(TandemNpcs)
public func VmTestSlot(npc: Uint32) -> CName {
  return this.FindProxy(npc).seatedSlot;
}

@addMethod(TandemNpcs)
public func VmTestSeatNow(npc: Uint32, now: Float) -> Void {
  this.SeatNow(this.FindProxy(npc), now);
}

// A new body for it, `id` once the game has made it.
@addMethod(TandemNpcs)
public func VmTestRebody(npc: Uint32, id: EntityID, now: Float) -> Void {
  let proxy = this.FindProxy(npc);
  this.Rebody(proxy, false, "got up on its owner's game");
  proxy.id = id;
  proxy.seenAt = now;
}

@addMethod(TandemNpcs)
public func VmTestTaken(npc: Uint32) -> Void {
  let event: TandemRegionEvent;
  event.kind = 2;
  event.npc = npc;
  event.player = 1u;
  this.Take(event);
}

@addMethod(TandemNpcs)
public func VmTestBeaten(npc: Uint32) -> Void {
  this.FindProxy(npc).defeated = true;
}

@addMethod(TandemNpcs)
public func VmTestAttach(npc: Uint32, now: Float) -> Void {
  this.m_now = now;
  let proxy = this.FindProxy(npc);
  this.Attach(proxy, this.ProxyBody(proxy.id) as ScriptedPuppet, now);
}

@wrapMethod(TandemNpcs)
private func SlotFor(proxy: ref<TandemNpcProxy>, body: ref<ScriptedPuppet>, now: Float) -> Bool {
  return TandemVmGetInt("riders") == 1 ? true : wrappedMethod(proxy, body, now);
}

@addMethod(TandemNpcs)
public func VmTestReady(npc: Uint32) -> Void {
  this.FindProxy(npc).ready = true;
}

@addMethod(TandemNpcs)
public func VmTestRecord(npc: Uint32, record: TweakDBID) -> Void {
  this.FindProxy(npc).record = record;
}

@addMethod(TandemNpcs)
public func VmTestSeatedIn(npc: Uint32) -> Bool {
  return EntityID.IsDefined(this.FindProxy(npc).seatedIn);
}

public class TandemVmTestRiders {
  // Our V at the origin, looking along y; riders 1 and 2 of cars 501 and
  // 502, each car's body there for long, both their own said at 100.0, their
  // bodies come then.
  private static func Begin(first: Float, second: Float) -> ref<TandemNpcs> {
    VmScene.Reset();
    TandemVmSetInt("riders", 1);
    TandemVmSetInt("a hiding", 1);
    TandemVmSetInt("stance told", 0);
    TandemVmSetInt("spots", 0);
    TandemVmSetStr("fallback", "");
    TandemVmSet("GetMountingFacility", new VmRides());
    TandemVmSet("scenes", new VmNobodyInAScene());
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let system = VmTandemSystem.Register();
    system.Visibility().Start(GetGameInstance());
    let traffic = new TandemTraffic();
    traffic.VmTestStart(200.0, 2u);
    system.VmTraffic(traffic);
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestLedger();
    TandemVmSet("system:TandemTakedowns", new TandemTakedowns());
    TandemVmSet("system:PlayerDevelopmentSystem", new VmPaysNothing());
    TandemVmTestRiders.Rider(npcs, traffic, 1u, first);
    TandemVmTestRiders.Rider(npcs, traffic, 2u, second);
    return npcs;
  }

  private static func Rider(npcs: ref<TandemNpcs>, traffic: ref<TandemTraffic>, n: Uint32, y: Float) -> Void {
    let at = new Vector4(0.0, y, 0.0, 1.0);
    let car = VmTraffic.Car(500u + n, VmScene.Car(9500ul + Cast<Uint64>(n), t"Vehicle.Test", at), 32, 1.0);
    car.ready = true;
    car.readyAt = 1.0;
    traffic.VmTestAdd(car);
    let body = VmScene.Npc(9600ul + Cast<Uint64>(n), t"Character.Test", at);
    body.VmStands();
    npcs.VmTestProxy(n, body.GetEntityID()).seenAt = 100.0;
    npcs.VmTestSeatEvent(n, TandemVmTestRiders.Street(n), n"seat_front_left");
  }

  private static func Street(n: Uint32) -> Uint32 {
    return 2147483648u | (500u + n);
  }

  private static func Body(n: Uint32) -> ref<VmNpc> {
    return GameInstance.FindEntityByID(GetGameInstance(), EntityID.FromHash(9600ul + Cast<Uint64>(n))) as VmNpc;
  }

  private static func Away(n: Uint32) -> Bool {
    return TandemVisibility.IsAway(TandemVmTestRiders.Body(n));
  }

  private static func Stance(n: Uint32) -> gamedataNPCStanceState {
    return TandemVmTestRiders.Body(n).GetStatesComponent().GetCurrentStanceState();
  }

  private static func Done() -> Void {
    TandemVmSetInt("riders", 0);
    TandemVmSetInt("a hiding", 0);
  }

  // Two riders, one seat at a time: the second is out of sight until its turn.
  public static func TestTheSecondWaitsUnseen() -> Void {
    let npcs = TandemVmTestRiders.Begin(20.0, 30.0);
    npcs.VmTestSeats(100.0);
    TandemVmAssert(TandemVmTestRiders.Away(1u) && TandemVmTestRiders.Away(2u), "out of sight from the tick their bodies came");
    npcs.VmTestSeats(101.0);
    TandemVmAssert(npcs.VmTestSeatedIn(1u) && !npcs.VmTestSeatedIn(2u), "the nearer one seated");
    npcs.VmTestSeats(101.2);
    TandemVmAssert(TandemVmTestRiders.Away(2u) && !npcs.VmTestSeatedIn(2u), "the other waits unseen");
    npcs.VmTestSeats(101.3);
    TandemVmAssert(npcs.VmTestSeatedIn(2u), "its turn");
    npcs.VmTestSeats(102.0);
    npcs.VmTestSeats(102.4);
    npcs.VmTestSeats(102.8);
    TandemVmAssert(!TandemVmTestRiders.Away(2u), "seen, seated");
    TandemVmEqualStr(TandemVmGetStr("fallback"), "", "no fallback");
    TandemVmTestRiders.Done();
  }

  // Seated before its rig has loaded (its controller not on yet: not
  // `ready`): it is told to sit at once, and again once loaded, and seen only
  // then.
  public static func TestSitsBeforeItIsSeen() -> Void {
    let npcs = TandemVmTestRiders.Begin(20.0, 30.0);
    npcs.VmTestSeats(100.0);
    npcs.VmTestSeats(101.0);
    TandemVmAssert(Equals(TandemVmTestRiders.Stance(1u), gamedataNPCStanceState.Vehicle), "the stance that sits, before it is ready");
    TandemVmAssert(TandemVmTestRiders.Away(1u), "its rig loading: not seen yet");
    TandemVmEqualInt(TandemVmGetInt("stance told"), 1, "told once");
    npcs.VmTestSeats(101.9);
    TandemVmAssert(TandemVmTestRiders.Away(1u), "nor yet");
    TandemVmSetInt("stance told", 0);
    npcs.VmTestFights(2u, true); // (its rival out of the count)
    npcs.VmTestSeats(102.0);
    TandemVmAssert(TandemVmGetInt("stance told") >= 1, "loaded: told again, the same stance or not");
    TandemVmAssert(TandemVmTestRiders.Away(1u), "the pose takes a moment");
    TandemVmEqualInt(TandemVmGetInt("spots"), 0, "its mount may not have landed");
    npcs.VmTestSeats(102.4);
    TandemVmEqualInt(TandemVmGetInt("spots"), 2, "then its seat's workspot, each its own");
    TandemVmAssert(TandemVmTestRiders.Away(1u), "whose pose takes a moment too");
    npcs.VmTestSeats(102.8);
    TandemVmAssert(!TandemVmTestRiders.Away(1u), "seen, sitting");
    TandemVmTestRiders.Done();
  }

  private static func Hips(n: Uint32, centimetres: Int32) -> Void {
    TandemVmSetInt(s"hips \(EntityID.GetHash(EntityID.FromHash(9600ul + Cast<Uint64>(n))))", centimetres);
  }

  // Told as any other and upright in its seat all the same (through the roof,
  // 2026-12-26): never drawn, said once; drawn when it sits after all. One
  // that fights is drawn.
  public static func TestUprightInItsSeatIsNeverDrawn() -> Void {
    let npcs = TandemVmTestRiders.Begin(20.0, 30.0);
    TandemVmTestRiders.Hips(1u, 95);
    TandemVmTestRiders.Hips(2u, 101);
    let t = 100.0;
    while t < 119.0 {
      npcs.VmTestSeats(t);
      TandemVmAssert(TandemVmTestRiders.Away(1u) && TandemVmTestRiders.Away(2u), s"out of sight at \(t)");
      t += 0.25;
    }
    TandemVmAssert(npcs.VmTestSeatedIn(1u) && npcs.VmTestSeatedIn(2u), "in their seats");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("fallback"), "rider upright: "), "said");
    TandemVmSetStr("fallback", "");
    npcs.VmTestSeats(120.0);
    TandemVmEqualStr(TandemVmGetStr("fallback"), "", "once");
    TandemVmTestRiders.Hips(1u, 67);
    npcs.VmTestFights(2u, true);
    npcs.VmTestSeats(121.0);
    TandemVmAssert(!TandemVmTestRiders.Away(1u), "it sits: drawn");
    TandemVmAssert(!TandemVmTestRiders.Away(2u), "it fights: seen");
    TandemVmTestRiders.Hips(1u, 0);
    TandemVmTestRiders.Hips(2u, 0);
    TandemVmTestRiders.Done();
  }

  // A bike's rider is judged as a car's: drawn in the saddle (0.15 m,
  // street-biker 2026-12-27) as soon. One whose hips never say so is drawn all
  // the same after 5 s, and stays: no bike rides with nobody on it.
  public static func TestABikersHipsDecideToo() -> Void {
    let npcs = TandemVmTestRiders.Begin(20.0, 30.0);
    let n = 1u;
    while n <= 2u {
      let id = EntityID.FromHash(9500ul + Cast<Uint64>(n));
      let car = GameInstance.FindEntityByID(GetGameInstance(), id) as GameObject;
      TandemVmPlace(new VmBike(), id, car.GetWorldPosition(), 0.0);
      n += 1u;
    }
    TandemVmTestRiders.Hips(1u, 15);
    TandemVmTestRiders.Hips(2u, 95);
    let first = -1.0;
    let second = -1.0;
    let t = 100.0;
    while t < 125.0 {
      npcs.VmTestSeats(t);
      if first < 0.0 && !TandemVmTestRiders.Away(1u) {
        first = t;
      }
      if second < 0.0 && !TandemVmTestRiders.Away(2u) {
        second = t;
      }
      TandemVmAssert(second < 0.0 || !TandemVmTestRiders.Away(2u), s"drawn once, it stays: \(t)");
      t += 0.25;
    }
    TandemVmAssert(first > 0.0 && first < 104.0, s"in the saddle: drawn at \(first)");
    TandemVmAssert(second >= first + 3.0 && second < 112.0, s"never said to sit: drawn later, at \(second)");
    TandemVmAssert(StrContains(TandemVmGetStr("fallback"), "on a bike: drawn as it is"), "said");
    TandemVmTestRiders.Hips(1u, 0);
    TandemVmTestRiders.Hips(2u, 0);
    TandemVmTestRiders.Done();
  }

  // Its seat's workspot did not take it (a passenger, its car's body replaced,
  // 2026-12-26: out of sight for good): into it again 5 s later, and drawn once
  // it sits, nothing said.
  public static func TestOneNotTakenByItsSeatIsPutInItAgain() -> Void {
    let npcs = TandemVmTestRiders.Begin(20.0, 30.0);
    TandemVmSetInt("spots asked", 0);
    TandemVmTestRiders.Hips(1u, 95);
    let t = 100.0;
    while t < 112.0 {
      npcs.VmTestSeats(t);
      if TandemVmGetInt("spots asked") >= 3 {
        TandemVmTestRiders.Hips(1u, 15);
      }
      t += 0.25;
    }
    TandemVmEqualInt(TandemVmGetInt("spots asked"), 3, "each once, that one again");
    TandemVmAssert(!TandemVmTestRiders.Away(1u), "it sits: drawn");
    TandemVmEqualStr(TandemVmGetStr("fallback"), "", "nothing said");
    TandemVmTestRiders.Hips(1u, 0);
    TandemVmTestRiders.Done();
  }

  // Drawn, and upright later in our view: out of sight at the second look.
  // Out of its car, on foot: seen again.
  public static func TestOneThatRisesGoesAndIsSeenOnFoot() -> Void {
    let npcs = TandemVmTestRiders.Begin(20.0, 30.0);
    let t = 100.0;
    while t < 104.0 {
      npcs.VmTestSeats(t);
      t += 0.25;
    }
    TandemVmAssert(!TandemVmTestRiders.Away(1u), "drawn");
    TandemVmTestRiders.Hips(1u, 95);
    while t < 106.0 {
      npcs.VmTestSeats(t);
      t += 0.25;
    }
    TandemVmAssert(TandemVmTestRiders.Away(1u), "upright: out of sight");
    let spots = TandemVmGetInt("spots");
    npcs.VmTestSeatEvent(1u, 0u, n"None");
    npcs.VmTestSeats(106.5);
    npcs.VmTestSeats(107.0);
    TandemVmAssert(!TandemVmTestRiders.Away(1u), "out of its car: seen");
    TandemVmEqualInt(TandemVmGetInt("spots"), spots - 1, "out of its seat's workspot too");
    TandemVmTestRiders.Hips(1u, 0);
    TandemVmTestRiders.Done();
  }

  // Out of its seat on our copy alone (a fright, 2026-12-26): out of sight at the
  // first look, seated again, drawn again.
  public static func TestOneThatSlipsOutIsUnseenUntilItSitsAgain() -> Void {
    let npcs = TandemVmTestRiders.Begin(20.0, 30.0);
    let t = 100.0;
    while t < 104.0 {
      npcs.VmTestSeats(t);
      t += 0.25;
    }
    TandemVmAssert(!TandemVmTestRiders.Away(1u), "drawn");
    let rides = VmRides.Get();
    let i = ArrayFindFirst(rides.vmRiders, EntityID.FromHash(9601ul));
    ArrayErase(rides.vmRiders, i);
    ArrayErase(rides.vmCars, i);
    npcs.VmTestSeats(t);
    npcs.VmTestSeats(t + 0.5);
    TandemVmAssert(TandemVmTestRiders.Away(1u), "out of its seat: out of sight");
    t += 0.75;
    while t < 109.0 {
      npcs.VmTestSeats(t);
      t += 0.25;
    }
    TandemVmAssert(npcs.VmTestSeatedIn(1u) && !TandemVmTestRiders.Away(1u), "seated again, drawn");
    TandemVmEqualStr(TandemVmGetStr("fallback"), "", "no fallback");
    TandemVmTestRiders.Done();
  }

  private static func AwakeCount(n: Uint32) -> Int32 {
    return TandemVmGetInt(s"awake \(9600ul + Cast<Uint64>(n))");
  }

  // Animated whether our camera sees it or not from its mount to its way out,
  // drawn or not: let go of once drawn, the engine lost its body (2027-01-02).
  public static func TestAwakeForAsLongAsItSits() -> Void {
    TandemVmSetInt("awake 9601", 0);
    let npcs = TandemVmTestRiders.Begin(20.0, 30.0);
    npcs.VmTestSeats(100.0);
    TandemVmEqualInt(TandemVmTestRiders.AwakeCount(1u), 0, "no seat yet");
    npcs.VmTestSeats(101.0);
    TandemVmEqualInt(TandemVmTestRiders.AwakeCount(1u), 1, "from its mount");
    let t = 101.2;
    while t < 140.0 {
      npcs.VmTestSeats(t);
      t += 0.2;
    }
    TandemVmAssert(!TandemVmTestRiders.Away(1u), "drawn");
    TandemVmEqualInt(TandemVmTestRiders.AwakeCount(1u), 1, "still, and asked once");
    npcs.VmTestSeatEvent(1u, 0u, n"None");
    npcs.VmTestSeats(t);
    TandemVmAssert(!npcs.VmTestSeatedIn(1u), "got out");
    TandemVmEqualInt(TandemVmTestRiders.AwakeCount(1u), 0, "let go of");
    TandemVmTestRiders.Done();
  }

  // Mounted and its body kilometres off its car (9 of 59, pair-near-cars
  // 2026-12-27: shown, and never seen): taken out and seated again, its wait
  // counted from then.
  public static func TestOneMountedFarFromItsCarSitsAgain() -> Void {
    let npcs = TandemVmTestRiders.Begin(20.0, 30.0);
    let t = 100.0;
    while t < 130.0 {
      npcs.VmTestSeats(t);
      t += 0.25;
    }
    let body = TandemVmTestRiders.Body(1u);
    TandemVmPlace(body, body.GetEntityID(), new Vector4(-16351.0, -14557.0, -16348.0, 1.0), 0.0);
    let spots = TandemVmGetInt("spots asked");
    while t < 132.0 {
      npcs.VmTestSeats(t);
      t += 0.25;
    }
    TandemVmAssert(TandemVmTestRiders.Away(1u), "nobody there: said to be out of its seat");
    TandemVmPlace(body, body.GetEntityID(), new Vector4(0.0, 20.0, 0.0, 1.0), 0.0);
    while t < 136.0 {
      npcs.VmTestSeats(t);
      t += 0.25;
    }
    TandemVmAssert(npcs.VmTestSeatedIn(1u) && !TandemVmTestRiders.Away(1u), "seated again, seen");
    TandemVmAssert(TandemVmGetInt("spots asked") > spots, "its seat's workspot asked again");
    TandemVmEqualStr(TandemVmGetStr("fallback"), "", "never said to wait 30 s");
    TandemVmTestRiders.Done();
  }

  // No controller of ours on a body still to be seated in a street car: on it
  // before the mount, the seat has to take it off again. Ours once it is on
  // foot. One that fights has it at once.
  public static func TestNoneOfOursBeforeItsSeat() -> Void {
    let npcs = TandemVmTestRiders.Begin(20.0, 30.0);
    TandemVmSetInt("attached", 0);
    npcs.VmTestSeats(100.0);
    npcs.VmTestAttach(1u, 100.5);
    TandemVmEqualInt(TandemVmGetInt("attached"), 0, "not before its seat");
    npcs.VmTestSeats(101.0);
    npcs.VmTestSeats(102.0);
    TandemVmAssert(npcs.VmTestSeatedIn(1u), "seated");
    TandemVmEqualInt(TandemVmGetInt("attached"), 0, "nor in it");
    npcs.VmTestSeatEvent(1u, 0u, n"None");
    npcs.VmTestSeats(103.0);
    npcs.VmTestSeats(104.0);
    TandemVmEqualInt(TandemVmGetInt("attached"), 1, "on foot: ours");
    npcs = TandemVmTestRiders.Begin(20.0, 30.0);
    npcs.VmTestFights(2u, true);
    npcs.VmTestAttach(2u, 100.5);
    TandemVmEqualInt(TandemVmGetInt("attached"), 2, "it fights: ours");
    TandemVmTestRiders.Done();
  }

  // Out of its car before it ever sat there: ours then, on foot.
  public static func TestOnFootBeforeItSatIsOurs() -> Void {
    let npcs = TandemVmTestRiders.Begin(20.0, 30.0);
    TandemVmSetInt("attached", 0);
    npcs.VmTestSeats(100.0);
    npcs.VmTestAttach(1u, 100.2);
    npcs.VmTestSeatEvent(1u, 0u, n"None");
    npcs.VmTestSeats(100.5);
    npcs.VmTestSeats(100.7);
    TandemVmEqualInt(TandemVmGetInt("attached"), 1, "ours");
    TandemVmAssert(!TandemVmTestRiders.Away(1u), "seen");
    TandemVmTestRiders.Done();
  }

  // One our V looks at before one nearer behind its back.
  public static func TestInViewFirst() -> Void {
    let npcs = TandemVmTestRiders.Begin(-15.0, 30.0);
    npcs.VmTestSeats(100.0);
    npcs.VmTestSeats(101.0);
    TandemVmAssert(npcs.VmTestSeatedIn(2u) && !npcs.VmTestSeatedIn(1u), "the one in view");
    npcs.VmTestSeats(102.0);
    TandemVmAssert(npcs.VmTestSeatedIn(1u), "then the other");
    TandemVmTestRiders.Done();
  }

  // Its car's body comes after 19.9 s: nobody saw it without a driver, nothing
  // is said, and it is seated (said 0.8 s after its car came,
  // pair-crowd-crossings 2026-12-24).
  public static func TestACarThatComesLate() -> Void {
    let npcs = TandemVmTestRiders.Begin(20.0, 30.0);
    TandemVmRemove(GameInstance.FindEntityByID(GetGameInstance(), EntityID.FromHash(9502ul)));
    npcs.VmTestSeats(100.0);
    npcs.VmTestSeats(119.5);
    VmScene.Car(9502ul, t"Vehicle.Test", new Vector4(0.0, 30.0, 0.0, 1.0));
    npcs.VmTestSeats(121.0);
    TandemVmEqualStr(TandemVmGetStr("fallback"), "", "its car there for 1.5 s: nothing said");
    npcs.VmTestSeats(122.0);
    TandemVmAssert(npcs.VmTestSeatedIn(2u), "seated");
    TandemVmTestRiders.Done();
  }

  // Its car stands or drives here, its seat never free: a car without its
  // driver, said 20 s after its body came.
  public static func TestASeatNeverFree() -> Void {
    let npcs = TandemVmTestRiders.Begin(20.0, 30.0);
    ArrayPush(VmRides.Get().vmRiders, EntityID.FromHash(9799ul));
    ArrayPush(VmRides.Get().vmCars, EntityID.FromHash(9502ul));
    npcs.VmTestSeats(100.0);
    npcs.VmTestSeats(119.0);
    TandemVmEqualStr(TandemVmGetStr("fallback"), "", "19 s: nothing said yet");
    npcs.VmTestSeats(120.0);
    TandemVmAssert(StrContains(TandemVmGetStr("fallback"), "vehicle in 20 s: out of sight"), s"said: \(TandemVmGetStr("fallback"))");
    TandemVmTestRiders.Done();
  }

  // Its street car never comes: said after 60 s,
  // once, and it stays out of sight, never a person standing in the road; its
  // car there after all, it is seated.
  public static func TestACarThatNeverComes() -> Void {
    let npcs = TandemVmTestRiders.Begin(20.0, 30.0);
    let car = GameInstance.FindEntityByID(GetGameInstance(), EntityID.FromHash(9502ul));
    TandemVmRemove(car);
    npcs.VmTestSeats(100.0);
    npcs.VmTestSeats(110.0);
    TandemVmAssert(TandemVmTestRiders.Away(2u), "10 s: still waits");
    TandemVmEqualStr(TandemVmGetStr("fallback"), "", "nothing said yet");
    npcs.VmTestSeats(159.0);
    TandemVmEqualStr(TandemVmGetStr("fallback"), "", "59 s: it may still come");
    npcs.VmTestSeats(160.0);
    TandemVmAssert(TandemVmTestRiders.Away(2u), "60 s: still unseen");
    TandemVmAssert(StrContains(TandemVmGetStr("fallback"), "in 60 s, no body of it here"), s"said: \(TandemVmGetStr("fallback"))");
    TandemVmSetStr("fallback", "");
    npcs.VmTestSeats(241.0);
    TandemVmAssert(TandemVmTestRiders.Away(2u), "and stays unseen");
    TandemVmEqualStr(TandemVmGetStr("fallback"), "", "said once");
    VmScene.Car(9502ul, t"Vehicle.Test", new Vector4(0.0, 30.0, 0.0, 1.0));
    npcs.VmTestSeats(242.0);
    TandemVmAssert(npcs.VmTestSeatedIn(2u), "its car came: seated");
    npcs.VmTestSeats(242.4);
    npcs.VmTestSeats(242.8);
    TandemVmAssert(!TandemVmTestRiders.Away(2u), "and seen, sitting");
    TandemVmTestRiders.Done();
  }

  // A passenger of a player's own car is somebody to that player: after 20 s
  // seen standing where its owner's sits.
  public static func TestAPlayersPassengerIsSeenLate() -> Void {
    let npcs = TandemVmTestRiders.Begin(20.0, 30.0);
    npcs.VmTestSeatEvent(2u, 1u, n"seat_front_right");
    npcs.VmTestSeats(100.0);
    npcs.VmTestSeats(110.0);
    TandemVmAssert(TandemVmTestRiders.Away(2u), "10 s: waits");
    npcs.VmTestSeats(120.0);
    TandemVmAssert(!TandemVmTestRiders.Away(2u), "20 s: seen");
    TandemVmAssert(StrContains(TandemVmGetStr("fallback"), "seen standing"), "said");
    TandemVmTestRiders.Done();
  }

  // Late, it keeps its place before the others: its car there at last,
  // it is seated before a nearer one that has just come.
  public static func TestALateOneKeepsItsPlace() -> Void {
    let npcs = TandemVmTestRiders.Begin(20.0, 60.0);
    TandemVmRemove(GameInstance.FindEntityByID(GetGameInstance(), EntityID.FromHash(9501ul)));
    TandemVmRemove(GameInstance.FindEntityByID(GetGameInstance(), EntityID.FromHash(9502ul)));
    npcs.VmTestSeats(100.0);
    npcs.VmTestSeats(160.0);
    TandemVmAssert(TandemVmTestRiders.Away(2u), "waited too long: still unseen");
    npcs.VmTestSeatEvent(1u, TandemVmTestRiders.Street(1u), n"seat_front_left");
    npcs.VmTestSeats(161.0);
    VmScene.Car(9501ul, t"Vehicle.Test", new Vector4(0.0, 20.0, 0.0, 1.0));
    VmScene.Car(9502ul, t"Vehicle.Test", new Vector4(0.0, 60.0, 0.0, 1.0));
    npcs.VmTestSeats(162.0);
    TandemVmAssert(npcs.VmTestSeatedIn(2u) && !npcs.VmTestSeatedIn(1u), "the one that waited longest");
    TandemVmTestRiders.Done();
  }

  // Its seat said again counts its wait from there; its owner's out of the
  // car before it was seated here: on foot, seen at once.
  public static func TestSaidAgainOrTakenBack() -> Void {
    let npcs = TandemVmTestRiders.Begin(20.0, 30.0);
    TandemVmRemove(GameInstance.FindEntityByID(GetGameInstance(), EntityID.FromHash(9502ul)));
    npcs.VmTestSeats(100.0);
    npcs.VmTestSeats(120.0);
    TandemVmAssert(TandemVmTestRiders.Away(2u), "waited too long: still unseen");
    npcs.VmTestSeatEvent(2u, TandemVmTestRiders.Street(2u), n"seat_front_right");
    npcs.VmTestSeats(121.0);
    TandemVmAssert(TandemVmTestRiders.Away(2u), "another seat said: a new wait");
    npcs.VmTestSeatEvent(2u, 0u, n"None");
    npcs.VmTestSeats(122.0);
    TandemVmAssert(!TandemVmTestRiders.Away(2u), "its owner's got out: on foot, seen");
    TandemVmTestRiders.Done();
  }

  private static func Ragdolls(body: ref<Entity>) -> Int32 {
    let count = 0;
    for evt in TandemVmQueued(body) {
      if StrContains(NameToString(evt.GetClassName()), "Ragdoll") {
        count += 1;
      }
    }
    return count;
  }

  // Knocked out in its seat: slumped there as one killed is, no ragdoll of ours
  // (it hung half through its car); killed as it lies so, not slumped twice; on
  // a bike (3: none of the seat's) a ragdoll, as before.
  public static func TestKnockedOutInItsSeatSlumps() -> Void {
    let npcs = TandemVmTestRiders.Begin(20.0, 30.0);
    let reactions = new TandemReactionsSync();
    reactions.VmTestStart();
    TandemVmSet("reactions", reactions);
    TandemVmSetStr("slumps", "");
    TandemVmSetInt("seat death", 1);
    let t = 100.0;
    while t < 104.0 {
      npcs.VmTestSeats(t);
      t += 0.25;
    }
    let one = GameInstance.FindEntityByID(GetGameInstance(), EntityID.FromHash(9601ul)) as NPCPuppet;
    let two = GameInstance.FindEntityByID(GetGameInstance(), EntityID.FromHash(9602ul)) as NPCPuppet;
    npcs.VmTestKnockOut(1u);
    TandemVmEqualInt(TandemVmTestRiders.Ragdolls(one), 0, "no ragdoll");
    TandemVmEqualStr(reactions.VmTestSlump(one, 0.1), "1;", "looked at again");
    TandemVmEqualStr(TandemVmGetStr("slumps"), "1 true;", "slumped, knocked out");
    TandemVmAssert(one.tandemSlumped, "falls once out of it");
    TandemVmTestRiders.Hips(1u, 10);
    TandemVmEqualStr(reactions.VmTestSlump(one, 2.0), "2;", "over: it sits");
    TandemVmEqualInt(TandemVmTestRiders.Ragdolls(one), 0, "still no ragdoll");
    TandemVmTestRiders.Hips(1u, 85);
    TandemVmEqualStr(reactions.VmTestSlump(one, 2.1), "2;", "over: it stands");
    TandemVmEqualInt(TandemVmTestRiders.Ragdolls(one), 1, "a ragdoll after all");
    TandemVmAssert(!one.tandemSlumped, "as any other");
    TandemVmTestRiders.Hips(1u, 0);
    reactions.Died(1u);
    TandemVmSetInt("seat death", 3);
    npcs.VmTestKnockOut(2u);
    TandemVmEqualInt(TandemVmTestRiders.Ragdolls(two), 1, "on a bike: a ragdoll");
    TandemVmSet("reactions", null);
    TandemVmTestRiders.Done();
  }

  // Knocked out while it waits: its body is seen.
  public static func TestKnockedOutWhileItWaits() -> Void {
    let npcs = TandemVmTestRiders.Begin(20.0, 30.0);
    npcs.VmTestSeats(100.0);
    TandemVmAssert(TandemVmTestRiders.Away(2u), "waits");
    npcs.VmTestKnockOut(2u);
    TandemVmAssert(!TandemVmTestRiders.Away(2u), "seen where it falls");
    npcs.VmTestReady(2u);
    npcs.VmTestSeats(100.5);
    npcs.VmTestSeats(101.5);
    TandemVmAssert(!TandemVmTestRiders.Away(2u), "and stays seen, its seat still said");
    npcs.VmTestSeats(103.0);
    npcs.VmTestSeats(104.0);
    TandemVmAssert(npcs.VmTestSeatedIn(1u), "the other has its seat");
    TandemVmAssert(!npcs.VmTestSeatedIn(2u), "it lies where it fell, never lifted into the car");
    TandemVmTestRiders.Done();
  }

  // Knocked out in the tick that chose it for a seat: not seated either.
  public static func TestKnockedOutAsItsTurnComes() -> Void {
    let npcs = TandemVmTestRiders.Begin(20.0, 30.0);
    npcs.VmTestSeats(100.0);
    npcs.VmTestKnockOut(1u);
    npcs.VmTestSeatNow(1u, 101.0);
    TandemVmAssert(!npcs.VmTestSeatedIn(1u), "not seated");
    TandemVmTestRiders.Done();
  }

  // A new body as it waits, and out of its car on its owner's game before it
  // sat: seen, its controller held no more.
  public static func TestANewBodyIsHeldNoMore() -> Void {
    let npcs = TandemVmTestRiders.Begin(20.0, 30.0);
    npcs.VmTestSeats(100.0);
    TandemVmAssert(StrEndsWith(TandemVmGetStr("hold"), " true"), "held while it waits");
    let next = VmScene.Npc(9612ul, t"Character.Test", new Vector4(0.0, 30.0, 0.0, 1.0));
    next.VmStands();
    npcs.VmTestRebody(2u, next.GetEntityID(), 100.2);
    TandemVmSetStr("hold", StrEndsWith(TandemVmGetStr("hold"), " false") ? "let go" : "held");
    npcs.VmTestSeatEvent(2u, 0u, n"None");
    npcs.VmTestSeats(100.5);
    TandemVmAssert(!TandemVisibility.IsAway(next), "seen on foot");
    TandemVmAssert(NotEquals(TandemVmGetStr("hold"), "held"), "and moves");
    TandemVmTestRiders.Done();
  }

  // Beaten in its seat, up again on its owner's game: its new body waits
  // unseen for the seat from the start, then sits.
  public static func TestItsNewBodyWaitsForItsSeat() -> Void {
    let npcs = TandemVmTestRiders.Begin(20.0, 30.0);
    npcs.VmTestSeats(100.0);
    npcs.VmTestSeats(101.0);
    npcs.VmTestSeats(102.0);
    npcs.VmTestSeats(102.4);
    npcs.VmTestSeats(102.8);
    TandemVmAssert(npcs.VmTestSeatedIn(1u) && !TandemVmTestRiders.Away(1u), "seen in its seat");
    let next = VmScene.Npc(9611ul, t"Character.Test", new Vector4(0.0, 20.0, 0.0, 1.0));
    next.VmStands();
    npcs.VmTestRebody(1u, next.GetEntityID(), 110.0);
    npcs.VmTestSeats(110.0);
    TandemVmAssert(TandemVisibility.IsAway(next), "unseen from the tick it came");
    npcs.VmTestSeats(111.0);
    TandemVmAssert(npcs.VmTestSeatedIn(1u), "seated");
    npcs.VmTestSeats(112.0);
    npcs.VmTestSeats(112.4);
    npcs.VmTestSeats(112.8);
    TandemVmAssert(!TandemVisibility.IsAway(next), "seen, sitting");
    TandemVmTestRiders.Done();
  }

  // Its seat taken as it came, it sat in another: in its own once that is free.
  public static func TestInItsOwnSeatOnceFree() -> Void {
    let npcs = TandemVmTestRiders.Begin(20.0, 30.0);
    let rides = VmRides.Get();
    let car = EntityID.FromHash(9501ul);
    ArrayPush(rides.vmRiders, EntityID.FromHash(9699ul));
    ArrayPush(rides.vmCars, car);
    TandemVmSetInt("a back seat", 1);
    npcs.VmTestSeats(100.0);
    npcs.VmTestSeats(101.0);
    TandemVmAssert(Equals(npcs.VmTestSlot(1u), n"seat_back_left"), "the driver's taken: in the back");
    npcs.VmTestSeats(110.0);
    TandemVmAssert(Equals(npcs.VmTestSlot(1u), n"seat_back_left"), "taken still: it stays");
    ArrayErase(rides.vmRiders, 0);
    ArrayErase(rides.vmCars, 0);
    let at = 120.0;
    while at < 124.0 {
      npcs.VmTestSeats(at);
      at += 0.5;
    }
    TandemVmAssert(npcs.VmTestSeatedIn(1u) && Equals(npcs.VmTestSlot(1u), n"seat_front_left"), "free: at the wheel");
    TandemVmAssert(!TandemVmTestRiders.Away(1u), "and seen");
    TandemVmSetInt("a back seat", 0);
    TandemVmTestRiders.Done();
  }

  // Dead while it waits: its body is seen.
  public static func TestDeadWhileItWaits() -> Void {
    let npcs = TandemVmTestRiders.Begin(20.0, 30.0);
    npcs.VmTestSeats(100.0);
    TandemVmAssert(TandemVmTestRiders.Away(2u), "waits");
    npcs.Die(2u, 0u, true);
    TandemVmAssert(!TandemVmTestRiders.Away(2u), "seen where it dies");
    TandemVmTestRiders.Done();
  }

  // Handed to us while it waits: ours, seen.
  public static func TestHandedToUsWhileItWaits() -> Void {
    let npcs = TandemVmTestRiders.Begin(20.0, 30.0);
    npcs.VmTestSeats(100.0);
    TandemVmAssert(TandemVmTestRiders.Away(2u), "waits");
    npcs.VmTestTaken(2u);
    TandemVmAssert(npcs.VmTestRuns(2u), "ours to run");
    TandemVmAssert(!TandemVmTestRiders.Away(2u), "and seen");
    TandemVmTestRiders.Done();
  }

  // Its owner's lies beaten in its seat (a crash) while it waits: still said
  // to sit, it waits unseen as any other (four stood by their cars, up to 7 s,
  // pair-riders-seated 2026-12-24); out of its car there, it is seen.
  public static func TestBeatenInItsSeatWaitsUnseen() -> Void {
    let npcs = TandemVmTestRiders.Begin(20.0, 30.0);
    npcs.VmTestSeats(100.0);
    npcs.VmTestBeaten(2u);
    npcs.VmTestSeats(101.0);
    npcs.VmTestSeats(101.5);
    TandemVmAssert(TandemVmTestRiders.Away(2u), "still waits unseen");
    npcs.VmTestSeats(102.0);
    npcs.VmTestSeats(102.4);
    npcs.VmTestSeats(102.8);
    TandemVmAssert(npcs.VmTestSeatedIn(2u) && !TandemVmTestRiders.Away(2u), "seen in its seat");
    TandemVmTestRiders.Done();
    npcs = TandemVmTestRiders.Begin(20.0, 30.0);
    npcs.VmTestSeats(100.0);
    npcs.VmTestBeaten(2u);
    npcs.VmTestSeatEvent(2u, 0u, n"None");
    npcs.VmTestSeats(100.5);
    TandemVmAssert(!TandemVmTestRiders.Away(2u), "thrown out there: seen on the ground");
    TandemVmTestRiders.Done();
  }

  // One that fights is seen, seated or not, and is seated first.
  public static func TestAFighterIsSeen() -> Void {
    let npcs = TandemVmTestRiders.Begin(20.0, 60.0);
    npcs.VmTestSeats(100.0);
    TandemVmAssert(TandemVmTestRiders.Away(2u), "calm: waits unseen");
    npcs.VmTestFights(2u, true);
    npcs.VmTestSeats(100.5);
    TandemVmAssert(!TandemVmTestRiders.Away(2u), "it fights: seen");
    npcs.VmTestSeats(101.0);
    TandemVmAssert(npcs.VmTestSeatedIn(2u) && !npcs.VmTestSeatedIn(1u), "and seated before a nearer one");
    TandemVmTestRiders.Done();
  }

  // One a scene holds (a quest's, a conversation's rider) is seen.
  public static func TestOneInASceneIsSeen() -> Void {
    let npcs = TandemVmTestRiders.Begin(20.0, 30.0);
    npcs.VmTestSeats(100.0);
    TandemVmAssert(TandemVmTestRiders.Away(1u), "waits unseen");
    TandemVmSet("scenes", new VmScenes());
    npcs.VmTestSeats(100.5);
    TandemVmAssert(!TandemVmTestRiders.Away(1u), "a scene holds it: seen");
    TandemVmSet("scenes", new VmNobodyInAScene());
    TandemVmTestRiders.Done();
  }

  // A street car's crowd driver is in its voice set's scene while it swears at
  // a bump: still unseen (it stood in the road for the line's 1.5 s,
  // pair-riders-seated 2026-12-24). A story character is seen in its scene,
  // in a street car too, and a crowd one in a player's car.
  public static func TestALineIsNoScene() -> Void {
    let npcs = TandemVmTestRiders.Begin(20.0, 30.0);
    VmScene.Character(t"Character.VmCrowdDriver").vmCrowd = true;
    VmScene.Character(t"Character.VmFriend").vmCrowd = false;
    npcs.VmTestRecord(1u, t"Character.VmCrowdDriver");
    npcs.VmTestRecord(2u, t"Character.VmFriend");
    TandemVmSet("scenes", new VmScenes());
    npcs.VmTestSeats(100.0);
    TandemVmAssert(TandemVmTestRiders.Away(1u), "it says a line: out of sight until it sits");
    TandemVmAssert(!TandemVmTestRiders.Away(2u), "a story character in a scene: seen");
    npcs.VmTestSeatEvent(1u, 3u, n"seat_front_right");
    npcs.VmTestSeats(100.5);
    TandemVmAssert(!TandemVmTestRiders.Away(1u), "in a player's car: seen");
    TandemVmSet("scenes", new VmNobodyInAScene());
    TandemVmTestRiders.Done();
  }

  // A rider of a player's own car is seated before any of the street's.
  public static func TestAPlayersPassengerFirst() -> Void {
    let npcs = TandemVmTestRiders.Begin(20.0, 60.0);
    TandemVmSetInt("player's car", 9502);
    npcs.VmTestSeatEvent(2u, 3u, n"seat_front_right");
    npcs.VmTestSeats(100.0);
    npcs.VmTestSeats(101.0);
    TandemVmAssert(npcs.VmTestSeatedIn(2u) && !npcs.VmTestSeatedIn(1u), "the player's passenger");
    TandemVmSetInt("player's car", 0);
    TandemVmTestRiders.Done();
  }

  // Shown by another rule while it waits (one lent given back): out of sight
  // again; its wait over while ours stands in for it: not shown.
  public static func TestNoOtherRuleUndoesIt() -> Void {
    let npcs = TandemVmTestRiders.Begin(20.0, 30.0);
    npcs.VmTestSeats(100.0);
    TandemVisibility.Absent(GetGameInstance(), TandemVmTestRiders.Body(2u), false);
    npcs.VmTestSeats(100.5);
    TandemVmAssert(TandemVmTestRiders.Away(2u), "out of sight again");
    npcs.VmTestLentProxy(2u);
    npcs.VmTestSeatEvent(2u, 0u, n"None");
    npcs.VmTestSeats(101.0);
    TandemVmAssert(TandemVmTestRiders.Away(2u), "ours is lent in its place: it stays away");
    TandemVmTestRiders.Done();
  }
}

@addMethod(TandemNpcs)
public func VmTestLentProxy(npc: Uint32) -> Void {
  ArrayPush(this.m_lentIds, EntityID.FromHash(1234ul));
  ArrayPush(this.m_lentProxies, npc);
}

@wrapMethod(TandemSystem)
public func CarOf(player: Uint32) -> EntityID {
  let car = TandemVmGetInt("player's car");
  return car != 0 ? EntityID.FromHash(Cast<Uint64>(car)) : wrappedMethod(player);
}

// Nobody in a scene, or everybody (VmScenes).
public class VmNobodyInAScene extends SceneSystemInterface {
  public func IsEntityInScene(entityId: EntityID) -> Bool {
    return false;
  }
}
