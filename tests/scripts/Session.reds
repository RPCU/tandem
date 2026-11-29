// The session as the tests set it: our plugin's most called natives answer
// from the runner's per-test state (a test sets what it needs), and the
// notices our V would see are recorded instead of shown.

public abstract class VmStubsSession {
  // TandemVmSetInt("host", 1): we host.
  public static func TandemNative_IsHost() -> Bool {
    return TandemVmGetInt("host") != 0;
  }

  public static func TandemNative_IsConfigured() -> Bool {
    return true;
  }

  // TandemVmSetInt("you", N): our player id.
  public static func TandemNative_You() -> Uint32 {
    return Cast<Uint32>(TandemVmGetInt("you"));
  }

  // TandemVmSetStr("setting:KEY", value).
  public static func TandemNative_Setting(key: String) -> String {
    return TandemVmGetStr("setting:" + key);
  }

  public static func TandemNative_HookRan(name: CName) -> Void {}

  public static func TandemNative_PlayerName(player: Uint32) -> String {
    return TandemVmGetStr(s"name:\(player)");
  }

  // The players VmSession.Join added.
  public static func TandemNative_SessionPlayers() -> array<TandemPlayer> {
    let session = TandemVmGet("session") as VmSession;
    let none: array<TandemPlayer>;
    return IsDefined(session) ? session.players : none;
  }

  public static func TandemNative_EntityHex(entity: EntityID) -> String {
    return EntityID.ToDebugString(entity);
  }

  public static func TandemNative_RemoteSeatVehicle(player: Uint32) -> TweakDBID {
    return TDBID.None();
  }

  public static func TandemNative_RemoteSeatSlot(player: Uint32) -> CName {
    return n"None";
  }

  // What TandemStreaming queued for a kind (VmSession.Queue), taken once.
  public static func TandemStreaming_TakePoints(kind: Int32) -> array<TandemStreamedPoint> {
    let session = TandemVmGet("session") as VmSession;
    let none: array<TandemStreamedPoint>;
    if !IsDefined(session) {
      return none;
    }
    let taken: array<TandemStreamedPoint>;
    let kept: array<TandemStreamedPoint>;
    let i = 0;
    while i < ArraySize(session.points) {
      if session.kinds[i] == kind {
        ArrayPush(taken, session.points[i]);
      } else {
        ArrayPush(kept, session.points[i]);
      }
      i += 1;
    }
    session.points = kept;
    let kinds: array<Int32>;
    for point in kept {
      ArrayPush(kinds, -1);
    }
    session.kinds = kinds;
    return taken;
  }
}

public class VmSession {
  public let players: array<TandemPlayer>;
  public let points: array<TandemStreamedPoint>;
  public let kinds: array<Int32>;

  public static func Get() -> ref<VmSession> {
    let session = TandemVmGet("session") as VmSession;
    if !IsDefined(session) {
      session = new VmSession();
      TandemVmSet("session", session);
    }
    return session;
  }

  public static func Join(id: Uint32, name: String) -> Void {
    let player: TandemPlayer;
    player.id = id;
    player.name = name;
    ArrayPush(VmSession.Get().players, player);
    TandemVmSetStr(s"name:\(id)", name);
  }

  public static func Queue(kind: Int32, point: TandemStreamedPoint) -> Void {
    let session = VmSession.Get();
    ArrayPush(session.points, point);
    ArrayPush(session.kinds, kind);
  }
}

// Our system with what a test says: the cars' owners, the other players'
// puppets, the puppets' visibility.
public class VmTandemSystem extends TandemSystem {
  public let vmCopyOwner: Uint32;
  public let vmCarOwner: Uint32;
  public let vmPlayers: array<Uint32>;
  public let vmPuppets: array<ref<GameObject>>;
  public let vmVisibility: ref<VmVisibility>;

  public func CopyOwnerOf(id: EntityID) -> Uint32 {
    return this.vmCopyOwner;
  }

  public func CarOwnerOf(id: EntityID) -> Uint32 {
    return this.vmCarOwner;
  }

  public func PuppetPlayers() -> array<Uint32> {
    return this.vmPlayers;
  }

  public func PuppetOf(player: Uint32) -> ref<GameObject> {
    let i = ArrayFindFirst(this.vmPlayers, player);
    return i >= 0 ? this.vmPuppets[i] : null;
  }

  public func Visibility() -> ref<TandemVisibility> {
    if !IsDefined(this.vmVisibility) {
      this.vmVisibility = new VmVisibility();
    }
    return this.vmVisibility;
  }

  public func Puppet(player: Uint32, puppet: ref<GameObject>) -> Void {
    ArrayPush(this.vmPlayers, player);
    ArrayPush(this.vmPuppets, puppet);
  }

  public static func Register() -> ref<VmTandemSystem> {
    let system = new VmTandemSystem();
    TandemVmSet("system:TandemSystem", system);
    return system;
  }
}

// Each hide and show asked of a puppet: "+player reason", "-player reason".
public class VmVisibility extends TandemVisibility {
  public let vmLog: array<String>;

  public func Add(player: Uint32, reason: CName, fade: Float) -> Void {
    ArrayPush(this.vmLog, s"+\(player) \(NameToString(reason))");
  }

  public func Remove(player: Uint32, reason: CName, fade: Float) -> Void {
    ArrayPush(this.vmLog, s"-\(player) \(NameToString(reason))");
  }
}

// A notice is recorded (its key, its English with {1} {2} filled), not shown.
@replaceMethod(TandemText)
public static func Say(game: GameInstance, kind: SimpleMessageType, seconds: Float, key: String, text: String, english: String) -> Void {
  TandemVmSetInt("notices", TandemVmGetInt("notices") + 1);
  TandemVmSetStr("notice", s"\(key): \(english)");
}
