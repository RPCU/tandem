// The record players of V's bought homes (Corpo Plaza, the Glen, Japantown;
// activities.md, "V's homes"). Each game's own apartment scene plays one: the
// needle falls, a fact goes on, and a signpost of the game's audio starts the
// music (`q204_02_waking_up_vinyl_START`), which an emitter of the world
// beside the record player lets out. That emitter is in every game that
// stands there: a partner's music is started here by the very event the
// signpost posts (research apartments.md §13.540), and stopped the same way.
public class TandemRecordMusic {
  private let m_game: GameInstance;
  private let m_lookedAt: Float;
  // Ours, as last looked at.
  private let m_ours: Bool;
  // TandemPresence.RecordStep's word: 1 a partner's plays here, 2 hushed.
  private let m_step: Int32;

  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
  }

  public static func On() -> CName {
    return n"mus_q204_js_apartment_vinyl_01_START";
  }

  public static func Off() -> CName {
    return n"mus_q204_js_apartment_vinyl_02_STOP";
  }

  // proto::kPresenceRecord (64) while our V's plays.
  public func Flag() -> Int32 {
    return this.m_ours ? 64 : 0;
  }

  // Twice a second.
  public func Tick(now: Float, system: ref<TandemSystem>) -> Void {
    if now - this.m_lookedAt < 0.5 && now >= this.m_lookedAt {
      return;
    }
    this.m_lookedAt = now;
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    let at = player.GetWorldPosition();
    let ours = TandemPresence.PlaysRecord(GameInstance.GetQuestsSystem(this.m_game).GetFact(n"dlc6_apart_ch_vinyl_start_active"), at);
    if NotEquals(ours, this.m_ours) {
      this.m_ours = ours;
      TandemNative.Log(s"records: our V's record player \(ours ? "plays: said to the others" : "is silent again")");
    }
    let near = false;
    for other in system.PuppetPlayers() {
      let body = system.PuppetOf(other);
      let metres = IsDefined(body) ? Vector4.Distance(body.GetWorldPosition(), at) : -1.0;
      near = near || TandemPresence.RecordNear(this.m_step != 0, (TandemPresence.Flags(other) & 64) != 0, metres);
    }
    this.Set(TandemPresence.RecordStep(this.m_step, ours, near), ours);
  }

  private func Set(step: Int32, ours: Bool) -> Void {
    if step == this.m_step {
      return;
    }
    let played = this.m_step == 1;
    this.m_step = step;
    if step == 1 {
      GameInstance.GetAudioSystem(this.m_game).Play(TandemRecordMusic.On());
      TandemNative.Log("records: a partner's record player plays: its music started here");
    } else if played && !ours {
      // (Ours begun over it: the music is our scene's now, to stop too.)
      GameInstance.GetAudioSystem(this.m_game).Play(TandemRecordMusic.Off());
      TandemNative.Log("records: a partner's record player is silent or far: its music stopped here");
    }
  }

  // The session ended: a partner's music with it.
  public func End() -> Void {
    this.Set(0, this.m_ours);
    this.m_ours = false;
  }
}
