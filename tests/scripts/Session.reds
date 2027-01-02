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

  // TandemVmSetInt("waiting", SECONDS): a lost line waited for.
  public static func TandemNative_Waiting() -> Bool {
    return TandemVmGetInt("waiting") > 0;
  }

  public static func TandemNative_WaitingDown() -> Void {
    TandemVmSetInt("waitingDown", TandemVmGetInt("waitingDown") + 1);
  }

  public static func TandemNative_WaitingLeft() -> Float {
    return Cast<Float>(TandemVmGetInt("waiting"));
  }

  public static func TandemNative_WaitingFor() -> String {
    return "Pana";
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

  // Where another player's V is (VmSession.At), W 0 while unknown.
  public static func TandemNative_RemotePosition(player: Uint32) -> Vector4 {
    let session = TandemVmGet("session") as VmSession;
    let i = IsDefined(session) ? ArrayFindFirst(session.atPlayers, player) : -1;
    return i >= 0 ? session.atPositions[i] : new Vector4(0.0, 0.0, 0.0, 0.0);
  }

  // TandemVmSetInt("life:PLAYER", N).
  public static func TandemNative_RemoteLife(player: Uint32) -> Int32 {
    return TandemVmGetInt(s"life:\(player)");
  }

  // TandemVmSetInt("puppet:NPC", PLAYER): the player an NPC is the puppet of.
  public static func TandemNative_NpcPuppetId(npc: Uint32) -> Uint32 {
    return Cast<Uint32>(TandemVmGetInt(s"puppet:\(npc)"));
  }

  public static func TandemNative_HoldPuppet(player: Uint32, hold: Bool) -> Void {
    TandemVmSetStr("hold", s"\(player) \(hold)");
  }

  // VmSession.Get().status (VmSession.Status): the session as a test set it.
  public static func TandemNative_SessionStatus() -> TandemStatus {
    let session = TandemVmGet("session") as VmSession;
    let none: TandemStatus;
    return IsDefined(session) ? session.status : none;
  }

  // What the net thread told our scripts (VmSession.Say), taken once.
  public static func TandemNative_TakeEvents() -> array<TandemEvent> {
    let session = VmSession.Get();
    let said = session.events;
    ArrayClear(session.events);
    return said;
  }

  public static func TandemStreaming_TakeStreamed(kind: Int32) -> array<TandemStreamed> {
    let none: array<TandemStreamed>;
    return none;
  }

  // None unless a test says a seat ("seatVehicle": 1 a car, 2 a bike).
  public static func TandemNative_RemoteSeatVehicle(player: Uint32) -> TweakDBID {
    if TandemVmGetInt("seatVehicle") == 2 {
      return t"Vehicle.Bike";
    }
    return TandemVmGetInt("seatVehicle") != 0 ? t"Vehicle.Car" : TDBID.None();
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
    let kinds: array<Int32>;
    let i = 0;
    while i < ArraySize(session.points) {
      if session.kinds[i] == kind {
        ArrayPush(taken, session.points[i]);
      } else {
        ArrayPush(kept, session.points[i]);
        ArrayPush(kinds, session.kinds[i]);
      }
      i += 1;
    }
    session.points = kept;
    session.kinds = kinds;
    return taken;
  }
}

public class VmSession {
  public let players: array<TandemPlayer>;
  public let points: array<TandemStreamedPoint>;
  public let kinds: array<Int32>;
  public let atPlayers: array<Uint32>;
  public let atPositions: array<Vector4>;
  public let status: TandemStatus;
  public let events: array<TandemEvent>;

  // A word of the net thread's (runtime.hpp, ScriptEvent): 1 joined, 2 left,
  // 4 in the session, 7 away, 8 back.
  public static func Say(kind: Int32, player: Uint32, name: String) -> Void {
    let event: TandemEvent;
    event.kind = kind;
    event.player = player;
    event.name = name;
    event.body = 1;
    ArrayPush(VmSession.Get().events, event);
  }

  // Another player's V's place (TandemNative.RemotePosition).
  public static func At(player: Uint32, position: Vector4) -> Void {
    let session = VmSession.Get();
    let i = ArrayFindFirst(session.atPlayers, player);
    if i >= 0 {
      session.atPositions[i] = position;
      return;
    }
    ArrayPush(session.atPlayers, player);
    ArrayPush(session.atPositions, position);
  }

  // What TandemNative.SessionStatus answers: role 0 off, 1 host, 2 join;
  // state 0 off, 1 starting, 2 connecting, 3 in the session, 4 retrying, 5
  // failed.
  public static func Status(role: Int32, state: Int32) -> Void {
    let session = VmSession.Get();
    session.status.role = role;
    session.status.state = state;
  }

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
public static func Say(game: GameInstance, kind: SimpleMessageType, seconds: Float, key: String, text: String, english: String, opt about: String) -> Void {
  TandemVmSetInt("notices", TandemVmGetInt("notices") + 1);
  TandemVmSetStr("notice", s"\(key): \(english)");
  TandemVmSetInt("noticeKind", EnumInt(kind));
}

@addMethod(TandemSystem)
public func VmTestCheckPuppets(seconds: Float) -> Int32 {
  TandemVmSetTime(seconds);
  this.CheckPuppets();
  return ArraySize(this.m_joins);
}

// What the session told, heard: the bodies waited for.
@addMethod(TandemSystem)
public func VmTestHear() -> Int32 {
  this.HandleEvents();
  return ArraySize(this.m_joins);
}

public class TandemVmTestAwayPlayer {
  // Behind a loading screen the session's words wait for the new scripts, and
  // the session is told again after them: Rook lost or back meanwhile is told
  // twice, and is away once, said once, and has one body to come.
  public static func TestToldTwiceAtALoad() -> Void {
    VmScene.Reset();
    TandemVmSetInt("host", 1);
    let system = VmTandemSystem.Register();
    system.m_you = 1u;
    VmSession.Say(7, 2u, "Rook");
    VmSession.Say(7, 2u, "Rook");
    TandemVmEqualInt(system.VmTestHear(), 0, "away: no body to come");
    TandemVmEqualInt(ArraySize(system.m_away), 1, "away once");
    TandemVmEqualInt(TandemVmGetInt("notices"), 1, "said once");
    VmSession.Say(8, 2u, "Rook");
    VmSession.Say(1, 2u, "Rook");
    TandemVmEqualInt(system.VmTestHear(), 1, "back: one body to come");
    TandemVmEqualInt(ArraySize(system.m_away), 0, "nobody away");
  }

  // A player away (its place kept, session.md) has no body here: the check of
  // puppets makes it none (inherited-cars-go 2026-12-24: a puppet of nobody
  // stood by our V from 2 s on, and our cars were handed to it). Back, or one
  // in the session whose puppet never came, it is given one.
  public static func TestNoPuppetWhileAway() -> Void {
    VmScene.Reset();
    TandemVmSetInt("a player in it", 2);
    let system = VmTandemSystem.Register();
    let away = new TandemJoin();
    away.player = 2u;
    ArrayPush(system.m_away, away);
    TandemVmEqualInt(system.VmTestCheckPuppets(100.0), 0, "away");
    TandemVmEqualInt(system.VmTestCheckPuppets(103.0), 0, "3 s on: still none");
    ArrayClear(system.m_away);
    TandemVmEqualInt(system.VmTestCheckPuppets(105.0), 0, "not away: its event may be on its way");
    TandemVmEqualInt(system.VmTestCheckPuppets(108.0), 1, "2 s on: one is made");
    TandemVmSetInt("a player in it", 0);
  }
}
