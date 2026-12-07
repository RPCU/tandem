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
// Our V's is checked four times a second: vanilla queues its own value again
// when the Visibility stat changes, ours follows a quarter of a second
// later. Not taken for a second (no visible object, the engine keeps
// another value): degradation "stealth scaling", over once it holds.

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
  // Our V's visible object carries ours (else vanilla's alone).
  private let m_scaled: Bool;
  private let m_misses: Int32;
  private let m_degraded: Bool;
  private let m_puppets: array<ref<TandemStealthScaledPuppet>>;

  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
    this.m_detection = 1.0;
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

  // Our V: Visibility x ours, until it holds. Vanilla's alone while we never
  // scaled it (alone in the session, or the rule off).
  private func KeepOurs(player: ref<PlayerPuppet>) -> Void {
    if this.m_detection == 1.0 && !this.m_scaled {
      return;
    }
    let visibility = this.Visibility(player);
    let wanted = TandemProgress.SeenMultiplier(visibility, this.m_detection);
    let current = TandemStealthScaling.OursNow(player);
    if TandemProgress.SeenTaken(current, wanted) {
      this.Held(current);
      return;
    }
    this.m_misses += 1;
    if TandemProgress.SeenStuck(this.m_misses) && !this.m_degraded {
      this.m_degraded = true;
      TandemDegraded.State("stealth scaling", s"our V's visible object holds a detection multiplier of \(current), not \(wanted) (Visibility \(visibility) x\(this.m_detection))");
    }
    let event = new VisibleObjectDetectionMultEvent();
    event.multiplier = wanted;
    player.QueueEvent(event);
    if this.m_detection != 1.0 {
      this.m_scaled = true;
    }
  }

  private func Held(current: Float) -> Void {
    this.m_misses = 0;
    if this.m_degraded {
      this.m_degraded = false;
      TandemDegraded.Over("stealth scaling");
    }
    if this.m_detection == 1.0 && this.m_scaled {
      this.m_scaled = false;
      TandemNative.Log(s"stealth: our V seen as vanilla's again (detection multiplier \(current))");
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
    this.m_degraded = false;
    this.m_misses = 0;
    this.m_players = 0;
    this.m_detection = 1.0;
    ArrayClear(this.m_puppets);
  }

  // Our V's visible object's multiplier now (-1: none).
  private static func OursNow(player: ref<PlayerPuppet>) -> Float {
    let seen = player.GetVisibleObjectComponent();
    return IsDefined(seen) ? seen.GetDetectionMultiplier() : -1.0;
  }

  // A puppet's (its grafted senseVisibleObjectComponent, Stealth.reds; -1:
  // none).
  private static func PuppetNow(puppet: ref<GameObject>) -> Float {
    let multiplier = -1.0;
    for component in puppet.GetComponents() {
      let visible = component as VisibleObjectComponent;
      if IsDefined(visible) && Equals(component.GetClassName(), n"senseVisibleObjectComponent") {
        multiplier = visible.GetDetectionMultiplier();
      }
    }
    return multiplier;
  }

  // (test) `stealth scale` (WorldCommands.reds): the rule, the count, and
  // each V's visible object as our NPCs see it.
  public func Report(player: ref<PlayerPuppet>, system: ref<TandemSystem>, you: Uint32) -> Void {
    let status = TandemNative.SessionStatus();
    let visibility = this.Visibility(player);
    let wanted = TandemProgress.SeenMultiplier(visibility, this.m_detection);
    let current = TandemStealthScaling.OursNow(player);
    let held = (!this.m_scaled && this.m_detection == 1.0) || TandemProgress.SeenTaken(current, wanted);
    TandemNative.Log(s"stealth scale: rule \(TandemProgress.StealthScaling() ? "on" : "off"), \(status.players) players, detection x\(FloatToStringPrec(this.m_detection, 2)); our V: Visibility \(FloatToStringPrec(visibility, 2)), multiplier \(FloatToStringPrec(current, 2)), held \(held ? "yes" : "no")");
    for p in system.PuppetPlayers() {
      let puppet = p == you ? null : system.PuppetOf(p);
      if IsDefined(puppet) {
        let theirs = TandemNative.RemoteStealthVisibility(p);
        let multiplier = TandemStealthScaling.PuppetNow(puppet);
        let given = TandemProgress.SeenMultiplier(theirs, this.m_detection);
        TandemNative.Log(s"stealth scale: player \(p)'s puppet: Visibility \(FloatToStringPrec(theirs, 2)), multiplier \(FloatToStringPrec(multiplier, 2)), held \(TandemProgress.SeenTaken(multiplier, given) ? "yes" : "no")");
      }
    }
  }
}
