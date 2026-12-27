// A street a real run saw, played to our game (tools/street-replay.py,
// docs/architecture/testing.md, "A recorded street"): the case's game is a
// real endpoint, ours the whole of our scripts on the plugin's own natives.
// What the engine does is the living world's (a body 0.23 s after it is asked
// for) and this file's: a seat is taken when asked for (VmRides, Riders.reds),
// a shared car's body is where its owner says.

@addMethod(TandemTraffic)
public func VmStreetPlaces() -> Void {
  // (Filled anew before each use; a car gone since is on it until then, and
  // the bench's check of the bodies' owners would read it as a second one.)
  ArrayClear(this.m_theirs);
  for car in this.m_cars {
    let body = GameInstance.FindEntityByID(this.m_game, car.body);
    if !car.mine && IsDefined(body) {
      let to = TandemStreet.Position(car.id);
      if to.W != 0.0 {
        to.W = 1.0;
        // (Turned as its owner says: what is ahead of it goes by that.)
        let turn = Quaternion.ToEulerAngles(TandemStreet.Orientation(car.id));
        TandemVmPlace(body, car.body, to, turn.Yaw);
      }
    }
  }
}

// Where the engine put a standing car that joined its lanes (TandemDriveOn),
// one after the other as that run's were: the case's `# joins:`.
@addMethod(TandemTraffic)
public func VmStreetJoins() -> Void {
  let joins = StrSplit(TandemBench.Env("TANDEM_STREET_JOINS"), ";");
  for car in this.m_cars {
    let body = GameInstance.FindEntityByID(this.m_game, car.body) as VmCar;
    let n = TandemVmGetInt("street joined");
    if car.mine && IsDefined(body) && body.vmWoken > 0 && n < ArraySize(joins) {
      body.vmWoken = 0;
      TandemVmSetInt("street joined", n + 1);
      let to = StrSplit(joins[n], " ");
      if ArraySize(to) == 4 {
        TandemVmPlace(body, car.body, new Vector4(StringToFloat(to[0]), StringToFloat(to[1]), StringToFloat(to[2]), 1.0), StringToFloat(to[3]));
      }
    }
  }
}

// Who sits in it here, for `street list`.
@wrapMethod(TandemTraffic)
private func Seated(body: ref<VehicleObject>, inWorld: Bool) -> Int32 {
  if TandemVmGetInt("street") == 0 {
    return wrappedMethod(body, inWorld);
  }
  return inWorld ? VmRides.Taken(body.GetEntityID(), n"None", EntityID.FromHash(0ul)) : 0;
}

// When a rider's body came: the game says it by the line of its health, which
// needs its records.
@addMethod(TandemNpcs)
public func VmStreetBodies() -> Void {
  for proxy in this.m_proxies {
    let key = s"a body of \(proxy.npc)";
    if TandemVmGetInt(key) == 0 && IsDefined(this.ProxyBody(proxy.id)) {
      TandemVmSetInt(key, 1);
      TandemNative.Log(s"levels: proxy \(proxy.npc) has its body (the replay's word)");
    }
  }
}

// `--every S`: a seat every S seconds at most, whatever core says; the one
// whose turn it was asks again.
@addField(TandemNpcs)
public let vmSeatFrom: Float;

@wrapMethod(TandemNpcs)
private func SeatNow(proxy: ref<TandemNpcProxy>, now: Float) -> Void {
  if TandemVmGetInt("street") == 1 {
    if now < this.vmSeatFrom {
      return;
    }
    this.vmSeatFrom = now + StringToFloat(TandemBench.Env("TANDEM_STREET_EVERY"));
  }
  wrappedMethod(proxy, now);
}

public class TandemVmTestRealReplay {
  public static func TestTheStreet() -> Void {
    let path = TandemBench.Env("TANDEM_STREET");
    if Equals(path, "") {
      return; // (its own task's: task street:replay)
    }
    let host = TandemBench.Partner("Pana", true);
    let system = VmBench.Start(2, new Vector4(0.0, 0.0, 0.0, 1.0));
    TandemVmSetInt("street", 1);
    TandemVmSetInt("riders", 1);
    TandemVmSet("GetMountingFacility", new VmRides());
    let seconds = TandemBench.PartnerStreet(host, path);
    TandemVmAssert(seconds > 0.0, s"\(path) is a street");
    // Vehicles of our own left standing there ("x y z yaw[ all];…", the case's `# own:`).
    let own = StrSplit(TandemBench.Env("TANDEM_STREET_OWN"), ";");
    let n = 0;
    while n < ArraySize(own) {
      let at = StrSplit(own[n], " ");
      if ArraySize(at) >= 4 {
        let ours = VmTraffic.World(41000ul + Cast<Uint64>(n), new Vector4(StringToFloat(at[0]), StringToFloat(at[1]), StringToFloat(at[2]), 1.0));
        ours.vmPlayers = true;
        TandemVmPlace(ours, ours.GetEntityID(), ours.GetWorldPosition(), StringToFloat(at[3]));
        if ArraySize(at) == 5 {
          system.m_ownCar = ours.GetEntityID();
        }
        system.Traffic().VmTestLive(ours);
      }
      n += 1;
    }
    let player = GetPlayer(GetGameInstance());
    let frames = CeilF(seconds * 30.0);
    let i = 0;
    while i < frames {
      let at = TandemBench.StreetPlace(host);
      let yaw = at.W;
      at.W = 1.0;
      TandemVmPlace(player, EntityID.FromHash(1ul), at, yaw);
      TandemBench.Frame(33.333);
      TandemVmFrame(0.033333);
      system.Traffic().VmStreetPlaces();
      system.Traffic().VmStreetJoins();
      system.Npcs().VmStreetBodies();
      if i % 60 == 30 {
        system.Traffic().ListReport();
      }
      i += 1;
    }
    TandemVmEqualInt(TandemBench.StreetRefused(host), 0, "cars the session would not take");
    TandemVmSetInt("riders", 0);
    TandemVmSetInt("street", 0);
  }
}
