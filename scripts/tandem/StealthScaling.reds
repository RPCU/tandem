// Stealth scaling (docs/architecture/stealth.md, "Stealth scaling"; the
// numbers: core's tandem/scaling.hpp, through ProgressNatives.reds). The
// host's rule: the NPCs notice the Vs 20 % faster for each extra player in
// the session (x1.2 for two, x1.4 for three, x1.6 for four). Off with the
// host's tandem.ini `stealth_scaling = off`.
//
// The engine's own knob: the detection multiplier of the visible object that
// NPC senses (cameras and turrets too) see a V by, which vanilla sets from
// the V's Visibility stat (PlayerPuppet.UpdateVisibilityModifier queues a
// VisibleObjectDetectionMultEvent, final.reds 45723). Every game puts
// Visibility x the session's multiplier on the Vs its own NPCs see: its V,
// and each puppet (its player's Visibility as said, Stealth.reds Apply).
// Only the NPCs a game runs have senses there (a proxy's are off), so each
// game scales its own NPCs' detection, and follows the session's count as
// players join and leave. Nothing is saved: the event sets the component,
// no stat; at the session's end our V's is its Visibility again. A V the
// NPCs see by a multiplier of their own (the sense component's per target,
// what combat raises) gets ours on top.
//
// Our V's: the game's own value is the base (its Visibility stat, which
// vanilla queues again on each change; camo lowers it, 0 stays 0), ours is
// that times the multiplier, queued again four times a second (core
// scaling::CheckOurSeen): a value vanilla queued holds a quarter of a second
// at most. Nothing reads it back: 2.50's GetDetectionMultiplier writes one
// byte, not the float (research engine/stealth.md §13.255). No visible
// object for a second: degradation "stealth scaling", over once it is back.

public class TandemStealthScaledPuppet {
  public let player: Uint32;
  public let id: EntityID;
  // What its visible object was given (-1: nothing).
  public let wanted: Float;
}

public class TandemStealthScaling {
  private let m_game: GameInstance;
  // The session as last counted, and its multiplier.
  private let m_players: Int32;
  private let m_detection: Float;
  // Our V's visible object carries ours (else vanilla's alone), the last
  // given (-1: none).
  private let m_scaled: Bool;
  private let m_given: Float;
  private let m_misses: Int32;
  private let m_degraded: Bool;
  private let m_puppets: array<ref<TandemStealthScaledPuppet>>;

  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
    this.m_detection = 1.0;
    this.m_given = -1.0;
  }

  public func Detection() -> Float {
    return this.m_detection;
  }

  // Four times a second in a session (TandemStealth.Tick).
  public func Tick(player: ref<PlayerPuppet>, system: ref<TandemSystem>, you: Uint32) -> Void {
    let status = TandemNative.SessionStatus();
    let detection = TandemProgress.DetectionScale(status.players);
    if status.players != this.m_players || detection != this.m_detection {
      TandemNative.Log(s"stealth: detection x\(FloatToStringPrec(detection, 2)) for \(status.players) players (stealth scaling \(TandemProgress.StealthScaling() ? "on" : "off"))");
      this.m_players = status.players;
      this.m_detection = detection;
    }
    this.KeepOurs(player);
    this.KeepPuppets(system, you);
  }

  private func Visibility(v: ref<GameObject>) -> Float {
    return GameInstance.GetStatsSystem(this.m_game).GetStatValue(Cast<StatsObjectID>(v.GetEntityID()), gamedataStatType.Visibility);
  }

  // Our V: Visibility x ours at every check (core scaling::CheckOurSeen);
  // vanilla's alone while we never scaled it (alone, or the rule off).
  private func KeepOurs(player: ref<PlayerPuppet>) -> Void {
    let visibility = this.Visibility(player);
    let hasObject = IsDefined(player.GetVisibleObjectComponent());
    let seen = TandemProgress.CheckOurSeen(visibility, this.m_detection, this.m_scaled, hasObject);
    if seen.send >= 0.0 {
      let event = new VisibleObjectDetectionMultEvent();
      event.multiplier = seen.send;
      player.QueueEvent(event);
      this.m_given = seen.send;
    }
    if this.m_scaled && !seen.scaled && seen.send >= 0.0 {
      TandemNative.Log(s"stealth: our V seen as vanilla's again (Visibility \(visibility))");
    }
    this.m_scaled = seen.scaled;
    if !seen.miss {
      this.Held();
      return;
    }
    this.m_misses += 1;
    if TandemProgress.SeenStuck(this.m_misses) && !this.m_degraded {
      this.m_degraded = true;
      TandemDegraded.State("stealth scaling", s"our V has no visible object to carry a detection multiplier of \(TandemProgress.SeenMultiplier(visibility, this.m_detection)) (Visibility \(visibility) x\(this.m_detection))");
    }
  }

  private func Held() -> Void {
    this.m_misses = 0;
    if this.m_degraded {
      this.m_degraded = false;
      TandemDegraded.Over("stealth scaling");
    }
  }

  // Each puppet: its player's Visibility x ours, given again when either
  // changes or its body is new (a downed body's own value is left to the game).
  private func KeepPuppets(system: ref<TandemSystem>, you: Uint32) -> Void {
    for p in system.PuppetPlayers() {
      let puppet = p == you ? null : system.PuppetOf(p);
      if IsDefined(puppet) {
        let wanted = TandemProgress.SeenMultiplier(TandemNative.RemoteStealthVisibility(p), this.m_detection);
        let entry = this.PuppetEntry(p);
        if NotEquals(entry.id, puppet.GetEntityID()) || entry.wanted != wanted {
          this.Give(puppet, entry, wanted);
        }
      }
    }
  }

  // Stealth.reds Apply, on a change of the player's stealth: the same value.
  public func GivePuppet(p: Uint32, puppet: ref<GameObject>, visibility: Float) -> Void {
    this.Give(puppet, this.PuppetEntry(p), TandemProgress.SeenMultiplier(visibility, this.m_detection));
  }

  private func Give(puppet: ref<GameObject>, entry: ref<TandemStealthScaledPuppet>, wanted: Float) -> Void {
    entry.id = puppet.GetEntityID();
    entry.wanted = wanted;
    if wanted < 0.0 {
      return;
    }
    let event = new VisibleObjectDetectionMultEvent();
    event.multiplier = wanted;
    puppet.QueueEvent(event);
  }

  private func PuppetEntry(p: Uint32) -> ref<TandemStealthScaledPuppet> {
    for entry in this.m_puppets {
      if entry.player == p {
        return entry;
      }
    }
    let entry = new TandemStealthScaledPuppet();
    entry.player = p;
    entry.id = EntityID.FromHash(0ul);
    entry.wanted = -2.0;
    ArrayPush(this.m_puppets, entry);
    return entry;
  }

  // The session is over: our V is seen as vanilla sees it.
  public func End(player: ref<PlayerPuppet>) -> Void {
    if IsDefined(player) && this.m_scaled {
      let visibility = this.Visibility(player);
      if visibility >= 0.0 {
        let event = new VisibleObjectDetectionMultEvent();
        event.multiplier = visibility;
        player.QueueEvent(event);
      }
      TandemNative.Log(s"stealth: session over, our V seen as vanilla's again (Visibility \(visibility))");
    }
    if this.m_degraded {
      TandemDegraded.Over("stealth scaling");
    }
    this.m_scaled = false;
    this.m_given = -1.0;
    this.m_degraded = false;
    this.m_misses = 0;
    this.m_players = 0;
    this.m_detection = 1.0;
    ArrayClear(this.m_puppets);
  }

  // (test) `stealth scale` (WorldCommands.reds): the rule, the count, and
  // the multiplier given to each V's visible object (the engine's getter
  // reads no float back), held when it is the one wanted.
  public func Report(player: ref<PlayerPuppet>, system: ref<TandemSystem>, you: Uint32) -> Void {
    let status = TandemNative.SessionStatus();
    let visibility = this.Visibility(player);
    let wanted = TandemProgress.SeenMultiplier(visibility, this.m_detection);
    let hasObject = IsDefined(player.GetVisibleObjectComponent());
    let held = hasObject && ((!this.m_scaled && this.m_detection == 1.0) || (this.m_scaled && TandemProgress.SeenTaken(this.m_given, wanted)));
    TandemNative.Log(s"stealth scale: rule \(TandemProgress.StealthScaling() ? "on" : "off"), \(status.players) players, detection x\(FloatToStringPrec(this.m_detection, 2)); our V: Visibility \(FloatToStringPrec(visibility, 2)), given \(FloatToStringPrec(this.m_given, 2)), held \(held ? "yes" : "no")");
    for p in system.PuppetPlayers() {
      let puppet = p == you ? null : system.PuppetOf(p);
      if IsDefined(puppet) {
        let theirs = TandemNative.RemoteStealthVisibility(p);
        let entry = this.PuppetEntry(p);
        let theirsWanted = TandemProgress.SeenMultiplier(theirs, this.m_detection);
        let puppetHeld = Equals(entry.id, puppet.GetEntityID()) && TandemProgress.SeenTaken(entry.wanted, theirsWanted);
        TandemNative.Log(s"stealth scale: player \(p)'s puppet: Visibility \(FloatToStringPrec(theirs, 2)), given \(FloatToStringPrec(entry.wanted, 2)), held \(puppetHeld ? "yes" : "no")");
      }
    }
  }
}
