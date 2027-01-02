// A player that goes to another (a join, an arrival, brought along, a regroup,
// a respawn beside a partner) goes and comes with the glitch Johnny Silverhand
// has in the game (docs/architecture/travel.md, "The glitch"; the user,
// 2027-01-02). Only the game's own effects, by name or path
// (research engine/presence.md §13.665):
// - the others: Johnny's teleport effect (the one his scenes play as he leaves)
//   at the place the body left and where it comes, and his appearing glitch on
//   the body, which V's own third-person template has;
// - the one who goes: the glitch the game's scenes lay over their own cuts
//   (fast_travel_glitch, on V's first-person body), cut where it is clear.
//
// When, for whom: core's (puppets::PutThere, JumpOf, GuestUnseen,
// GlitchOnScreen). Nothing is sent: a body's jump is read from its player's
// place. Each effect ends by itself. Owned by TandemTravel (Travel.reds).

// What was last seen of one player's going.
public class TandemGlitchBody {
  public let player: Uint32;
  public let at: Vector4;
  // (The exact clock: a tick's step.)
  public let seenAt: Double;
  // Its last jump: what it looks like (JumpOf), since when; its coming to play.
  public let way: Int32;
  public let jumpedAt: Float;
  public let owed: Bool;
  // When the glitch on its body began (0: none).
  public let onAt: Float;
}

public class TandemGlitch {
  private let m_game: GameInstance;
  private let m_bodies: array<ref<TandemGlitchBody>>;
  private let m_startedAt: Float;
  // Our own screen's: when it began (0: none), one owed once the world is up,
  // and our black over a near move, until our V stands there.
  private let m_screenAt: Float;
  private let m_comes: Bool;
  private let m_darkAt: Float;

  public static func New(game: GameInstance) -> ref<TandemGlitch> {
    let glitch = new TandemGlitch();
    glitch.m_game = game;
    glitch.m_startedAt = TandemClock.Real(game);
    return glitch;
  }

  public static func Of(game: GameInstance) -> ref<TandemGlitch> {
    let travel = TandemTravel.Of(game);
    return IsDefined(travel) ? travel.Glitch() : null;
  }

  // ---- the game's effects ----

  // On V's first-person body: 1.3 s, its strength back to 0 at 0.82 s.
  public static func ScreenEffect() -> CName { return n"fast_travel_glitch"; }
  public static func ScreenSeconds() -> Float { return 0.82; }
  // On V's third-person body: Johnny's.
  public static func BodyEffect() -> CName { return n"johnny_appear_glitch"; }
  public static func BodySeconds() -> Float { return 0.5; }
  // At the place a V leaves (0.17 s, with its sound), and where it comes.
  public static func GoneEffect() -> ResRef { return r"base\\fx\\characters\\main_npc\\johnny_silverhand\\johnny_teleport_start.effect"; }
  public static func ComeEffect() -> ResRef { return r"base\\fx\\characters\\main_npc\\johnny_silverhand\\johnny_teleport_end.effect"; }

  // An effect of the game's in the world, at the height of a body's chest and
  // a little before it as we see it: it bends what is drawn behind it.
  public static func At(game: GameInstance, feet: Vector4, path: ResRef) -> Bool {
    let spot = Vector4(feet.X, feet.Y, feet.Z + 1.0, 1.0);
    let local = GetPlayer(game);
    if IsDefined(local) {
      let toUs = local.GetWorldPosition() - feet;
      toUs.Z = 0.0;
      toUs.W = 0.0;
      if Vector4.Length2D(toUs) > 1.0 {
        spot += Vector4.Normalize(toUs) * 0.4;
      }
    }
    spot.W = 1.0;
    let resource: FxResource; // assigned on every path: its one field set at once
    ResourceAsyncRef.SetPath(resource.effect, path);
    let transform = WorldTransform();
    WorldTransform.SetPosition(transform, spot);
    WorldTransform.SetOrientation(transform, EulerAngles.ToQuat(TandemYawAngles(0.0)));
    if !IsDefined(GameInstance.GetFxSystem(game).SpawnEffect(resource, transform)) {
      TandemDegraded.Fallback("glitch missing", s"no effect at (\(spot.X), \(spot.Y), \(spot.Z))");
      return false;
    }
    return true;
  }

  // ---- the others: a player's body ----

  private func Body(player: Uint32) -> ref<TandemGlitchBody> {
    for body in this.m_bodies {
      if body.player == player {
        return body;
      }
    }
    return null;
  }

  // Each tick of a player's puppet (DriveBody): its player's word of where it
  // stands, whether it jumped, and the end of the glitch on its body.
  public static func Follow(system: ref<TandemSystem>, puppet: ref<TandemPuppet>) -> Void {
    let glitch = TandemGlitch.Of(system.GetGameInstance());
    if IsDefined(glitch) {
      glitch.FollowBody(system, puppet, system.Now());
    }
  }

  public func FollowBody(system: ref<TandemSystem>, puppet: ref<TandemPuppet>, now: Float) -> Void {
    let body = this.Body(puppet.player);
    let at = TandemNative.RemotePosition(puppet.player);
    let exact = TandemClock.RealSeconds(this.m_game);
    if at.W == 0.0 {
      return;
    }
    if !IsDefined(body) {
      body = new TandemGlitchBody();
      body.player = puppet.player;
      ArrayPush(this.m_bodies, body);
      // One that came after us: its first body here appears as one that joins.
      if now - this.m_startedAt > 15.0 {
        this.Jumped(system, body, at, 1000.0, now);
      }
    } else if !EntityID.IsDefined(puppet.seatedIn) && TandemPuppetRules.PutThere(Vector4.Distance(at, body.at), TandemClock.Between(body.seenAt, exact)) {
      this.Jumped(system, body, at, Vector4.Distance(at, body.at), now);
    }
    body.at = at;
    body.seenAt = exact;
    this.EndOnBody(system, body, now);
  }

  private func Jumped(system: ref<TandemSystem>, body: ref<TandemGlitchBody>, at: Vector4, metres: Float, now: Float) -> Void {
    body.way = this.WayOf(body.player, at, metres, true);
    body.jumpedAt = now;
    body.owed = body.way == 2;
    TandemNative.Log(s"glitch: player \(body.player) put \(RoundF(metres)) m away: \(body.way == 2 ? "goes and comes with Johnny's glitch" : "no glitch")");
  }

  // (core's JumpOf, asked with what our game says now.)
  private func WayOf(player: Uint32, at: Vector4, metres: Float, wasPut: Bool) -> Int32 {
    let local = GetPlayer(this.m_game);
    let tier = IsDefined(local) ? PlayerPuppet.GetSceneTier(local) : 0;
    return TandemPuppetRules.JumpOf(wasPut, metres, TandemStorySystem.Watches(this.m_game), tier, TandemVisibility.IsHidden(this.m_game, player), this.Unseen(player, at));
  }

  // A guest nobody sees (story::Company), at `at`, in the host's quest.
  // script logic: gathers the host's state, its own or as it says; the rule is core's (GuestUnseen)
  private func Unseen(player: Uint32, at: Vector4) -> Bool {
    let story = TandemStorySystem.Get(this.m_game);
    let local = GetPlayer(this.m_game);
    if !IsDefined(story) || !IsDefined(local) {
      return false;
    }
    if TandemNative.IsHost() {
      return TandemPuppetRules.GuestUnseen(story.OurQuest(), local.IsInCombat(), PlayerPuppet.GetSceneTier(local), Vector4.Distance(at, local.GetWorldPosition()));
    }
    let host = story.HostPlayer();
    if player == host {
      return false;
    }
    return TandemPuppetRules.GuestUnseen(story.HostsQuest(), (TandemPresence.Flags(host) & 4) != 0, story.TierOf(host), Vector4.Distance(at, TandemNative.RemotePosition(host)));
  }

  // Its body is put `metres` away now (SnapPuppet): 0 as it is, 1 out of sight
  // for the jump, 2 with the glitch.
  public static func WayOfJump(system: ref<TandemSystem>, player: Uint32, to: Vector4, metres: Float) -> Int32 {
    let game = system.GetGameInstance();
    let glitch = TandemGlitch.Of(game);
    if !IsDefined(glitch) {
      return TandemPuppetRules.JumpOf(false, metres, TandemStorySystem.Watches(game), 0, false, false);
    }
    let body = glitch.Body(player);
    if IsDefined(body) && body.owed && system.Now() - body.jumpedAt < 1.5 {
      return body.way;
    }
    return glitch.WayOf(player, to, metres, false);
  }

  // Gone from `from` (its feet), its body hidden in the same tick.
  public static func Gone(game: GameInstance, player: Uint32, from: Vector4) -> Void {
    TandemGlitch.At(game, from, TandemGlitch.GoneEffect());
    TandemNative.Log(s"glitch: player \(player) gone from there, Johnny's way");
  }

  // Its body, still hidden, is to be shown (the arrival's hide over): its
  // glitch begins first. True: shown a moment later.
  public static func Comes(system: ref<TandemSystem>, puppet: ref<TandemPuppet>) -> Bool {
    let glitch = TandemGlitch.Of(system.GetGameInstance());
    return IsDefined(glitch) && glitch.Begin(system, puppet.player, n"arrival");
  }

  // Shown for the first time where its player went (a body built there).
  public static func Shown(game: GameInstance, player: Uint32) -> Void {
    let glitch = TandemGlitch.Of(game);
    let system = TandemSystem.Of(game);
    if IsDefined(glitch) && IsDefined(system) {
      glitch.Begin(system, player, n"None");
    }
  }

  // The glitch of its coming, once per jump. Not for a body that stays hidden
  // for a reason other than `reason`.
  private func Begin(system: ref<TandemSystem>, player: Uint32, reason: CName) -> Bool {
    let body = this.Body(player);
    if !IsDefined(body) || !body.owed || TandemVisibility.HiddenBut(this.m_game, player, reason) {
      return false;
    }
    let puppet = system.PuppetOf(player);
    // (No body there yet: as it is built and shown.)
    if !IsDefined(puppet) {
      return false;
    }
    body.owed = false;
    // (Its jump long past: another reason hid it since.)
    if system.Now() - body.jumpedAt > 20.0 {
      return false;
    }
    this.BeginOn(puppet, body, system.Now());
    return true;
  }

  private func BeginOn(puppet: ref<GameObject>, body: ref<TandemGlitchBody>, now: Float) -> Void {
    TandemGlitch.At(this.m_game, puppet.GetWorldPosition(), TandemGlitch.ComeEffect());
    GameObjectEffectHelper.StartEffectEvent(puppet, TandemGlitch.BodyEffect(), false);
    body.onAt = MaxF(now, 0.001);
    TandemNative.Log(s"glitch: player \(body.player) comes, Johnny's way (\(NameToString(TandemGlitch.BodyEffect())) on its body)");
  }

  // Johnny's scenes end it themselves: its loop broken, then off for good.
  private func EndOnBody(system: ref<TandemSystem>, body: ref<TandemGlitchBody>, now: Float) -> Void {
    if body.onAt == 0.0 || now - body.onAt < TandemGlitch.BodySeconds() {
      return;
    }
    let puppet = system.PuppetOf(body.player);
    if now - body.onAt < TandemGlitch.BodySeconds() * 2.0 {
      if IsDefined(puppet) {
        GameObjectEffectHelper.BreakEffectLoopEvent(puppet, TandemGlitch.BodyEffect());
      }
      return;
    }
    body.onAt = 0.0;
    if IsDefined(puppet) {
      GameObjectEffectHelper.StopEffectEvent(puppet, TandemGlitch.BodyEffect());
    }
  }

  // ---- our own screen ----

  // Our V goes to a partner: the glitch now; `comes`: again once the loading
  // screen is over (Arrived).
  public func Leaves(comes: Bool) -> Void {
    this.m_comes = comes;
    this.Screen("going", false);
  }

  // The same, for a move that is not the travel's (a respawn).
  public static func Ours(game: GameInstance) -> Void {
    let glitch = TandemGlitch.Of(game);
    if IsDefined(glitch) {
      glitch.Leaves(false);
    }
  }

  private func Screen(what: String, moment: Bool) -> Void {
    let local = GetPlayer(this.m_game);
    if !IsDefined(local) || !TandemPuppetRules.GlitchOnScreen(TandemStorySystem.Watches(this.m_game), PlayerPuppet.GetSceneTier(local), moment) {
      return;
    }
    GameObjectEffectHelper.StartEffectEvent(local, TandemGlitch.ScreenEffect(), false);
    this.m_screenAt = MaxF(TandemClock.Real(this.m_game), 0.001);
    TandemNative.Log(s"glitch: on our screen, \(what)");
  }

  // Our black over a move within the loaded world (MoveInTheDark): up again as
  // soon as our V stands there, a second at most; the curtain lifts by itself
  // should no tick of ours come.
  public func Dark(curtain: ref<TandemCurtain>) -> Void {
    curtain.Close(0.05);
    curtain.Open(0.3, 1.0);
    this.m_darkAt = MaxF(TandemClock.Real(this.m_game), 0.001);
  }

  // `up`: the loading screen of our trip is over. `moment`: into a moment only
  // the host's view shows.
  public func Tick(now: Float, up: Bool, moment: Bool) -> Void {
    if this.m_screenAt > 0.0 && now - this.m_screenAt >= TandemGlitch.ScreenSeconds() {
      this.EndScreen();
    }
    if this.m_comes && up && this.m_screenAt == 0.0 {
      this.m_comes = false;
      this.Screen("coming", moment);
    }
    if this.m_darkAt > 0.0 && now - this.m_darkAt >= 0.3 {
      this.Lift(now);
    }
  }

  private func Lift(now: Float) -> Void {
    if now - this.m_darkAt < 1.0 && TandemLanding.Holds(this.m_game) {
      return;
    }
    this.m_darkAt = 0.0;
    let story = TandemStorySystem.Get(this.m_game);
    let curtain = IsDefined(story) ? story.Curtain() : null;
    if IsDefined(curtain) && !TandemStorySystem.Watches(this.m_game) {
      curtain.Open(0.3, 0.0);
    }
  }

  private func EndScreen() -> Void {
    this.m_screenAt = 0.0;
    let local = GetPlayer(this.m_game);
    if IsDefined(local) {
      GameObjectEffectHelper.StopEffectEvent(local, TandemGlitch.ScreenEffect());
    }
  }

  // The trip given up: nothing to come.
  public func GivenUp() -> Void {
    this.m_comes = false;
  }

  // The session is over: nothing left on, on our V nor on a partner's body.
  public func Clear() -> Void {
    this.m_comes = false;
    this.m_darkAt = 0.0;
    if this.m_screenAt > 0.0 {
      this.EndScreen();
    }
    let system = TandemSystem.Of(this.m_game);
    for body in this.m_bodies {
      let puppet = IsDefined(system) && body.onAt > 0.0 ? system.PuppetOf(body.player) : null;
      if IsDefined(puppet) {
        GameObjectEffectHelper.StopEffectEvent(puppet, TandemGlitch.BodyEffect());
      }
    }
    ArrayClear(this.m_bodies);
  }

  // ---- test commands ----

  // tools/game.sh cmd: glitch ours | glitch partner (the first one: gone, then
  // back on the spot) | glitch ours NAME | glitch partner NAME (one effect by
  // its name) | glitch off NAME.
  public func Command(system: ref<TandemSystem>, command: String) -> Void {
    let words = StrSplit(command, " ");
    let who = ArraySize(words) > 1 ? words[1] : "";
    let name = ArraySize(words) > 2 ? StringToName(words[2]) : n"None";
    let players = system.PuppetPlayers();
    let player = ArraySize(players) > 0 ? players[0] : 0u;
    let partner = system.PuppetOf(player);
    let local = GetPlayer(this.m_game);
    if Equals(who, "off") {
      GameObjectEffectHelper.StopEffectEvent(local, name);
      if IsDefined(partner) {
        GameObjectEffectHelper.StopEffectEvent(partner, name);
      }
    } else if Equals(who, "ours") && IsNameValid(name) {
      GameObjectEffectHelper.StartEffectEvent(local, name, false);
    } else if Equals(who, "ours") {
      this.Leaves(false);
    } else if !IsDefined(partner) {
      TandemNative.Log("glitch: no partner's body here");
    } else if IsNameValid(name) {
      GameObjectEffectHelper.StartEffectEvent(partner, name, false);
    } else {
      this.Show(system, player, partner);
    }
  }

  // (test) A partner gone from where it stands, and back there.
  private func Show(system: ref<TandemSystem>, player: Uint32, partner: ref<GameObject>) -> Void {
    let body = this.Body(player);
    if !IsDefined(body) {
      return;
    }
    body.owed = true;
    body.jumpedAt = system.Now();
    TandemGlitch.Gone(this.m_game, player, partner.GetWorldPosition());
    TandemVisibility.Hide(this.m_game, player, n"arrival", 0.0);
    TandemPuppetDriving.ArriveIn(system, player, 1.0);
  }
}
