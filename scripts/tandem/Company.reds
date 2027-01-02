// A guest in the host's story (docs/architecture/story.md, "In the host's
// company"): one rule for every quest and moment, core's story::Company. This
// gathers what it asks about and does what it answers: our V unseen by our own
// world while the host is at peace, and brought beside the host, asked nothing,
// when its quest left ours behind (a shut door, a lift, the distance). One that
// walks off itself is let go.
//
// Owned by the story system, ticked four times a second before the watching
// (Story.reds GuestTick). The host's half (our puppet unseen by its people, our
// acts on who is no enemy of its refused): Stealth.reds, Restrictions.reds.
public class TandemCompany {
  private let m_game: GameInstance;
  private let m_story: wref<TandemStorySystem>;
  private let m_last: Float;
  private let m_bits: Int32;
  // A door of the host's story shut between us, as last looked at.
  private let m_shut: Bool;
  // Our V made unseen by us.
  private let m_unseen: Bool;
  private let m_card: ref<TandemStoryCard>;
  // The host's cars its V drove itself.
  private let m_drove: array<EntityID>;

  // What our HUD says of it (StoryCard.reds).
  public func Card() -> ref<TandemStoryCard> {
    return this.m_card;
  }

  public func Start(game: GameInstance, story: ref<TandemStorySystem>) -> Void {
    this.m_game = game;
    this.m_story = story;
    this.m_card = new TandemStoryCard();
    TandemStoryCard.Sweep();
    TandemStory.CompanyClear();
  }

  // The host's V drove it itself: no car its quest drives.
  public func HostDrove(car: EntityID) -> Bool {
    return ArrayContains(this.m_drove, car);
  }

  private func NoteDriven(system: ref<TandemSystem>, host: Uint32) -> Void {
    let car = system.CarOf(host);
    if system.DrivenByOther(car, 0u) && !ArrayContains(this.m_drove, car) {
      ArrayPush(this.m_drove, car);
      if ArraySize(this.m_drove) > 32 {
        ArrayErase(this.m_drove, 0);
      }
    }
  }

  // In the host's company now: what its quest leaves behind is fetched.
  public func With() -> Bool {
    return (this.m_bits & 1) != 0;
  }

  public func Tick(now: Float) -> Void {
    if now - this.m_last < 0.25 && now >= this.m_last {
      return;
    }
    this.m_last = now;
    let player = GetPlayer(this.m_game);
    let system = TandemSystem.Of(this.m_game);
    if !IsDefined(player) || !IsDefined(system) {
      return;
    }
    let host = this.m_story.HostPlayer();
    this.NoteDriven(system, host);
    let at = TandemNative.RemotePosition(host);
    let here = player.GetWorldPosition();
    let fights = (TandemPresence.Flags(host) & 4) != 0;
    let rides = TandemNative.RemoteTransitKind(host) != 0 || TandemRemoteView.Seated(host);
    let shut = this.ShutIn(at, here);
    let bits = TandemStory.CompanyUpdate(this.m_story.HostsQuest(), fights, this.m_story.TierOf(host), at.W >= 0.5, at.X, at.Y, at.Z, here.X, here.Y, here.Z, shut, rides, TandemNative.RemotePlacement(host), this.Busy(player, host), player.IsInCombat(), now);
    if (bits & 3) != (this.m_bits & 3) {
      TandemNative.Log(s"company: \((bits & 1) != 0 ? "with the host in its quest" : "on our own")\((bits & 2) != 0 ? ", not there for anybody" : "")");
    }
    this.m_bits = bits;
    // (Down, our V stays unseen as its fall has it: it was shot where it lay.)
    this.Unseen(player, (bits & 2) != 0 || this.m_unseen && this.Down());
    this.m_card.Tag(TandemNoticeLine.UnseenSign((bits & 2) != 0 && !this.m_story.Spectate().Watching()) ? "Company-Unseen" : "", this.m_story.NameOf(host));
    if (bits & 4) != 0 {
      TandemNative.Log(s"company: the host's quest left our V behind (\(this.m_story.DistanceToHost()) m, \(at.Z - here.Z) m up, a door shut \(shut)): brought along");
      TandemTravel.BringAlong(this.m_game, host);
      this.m_card.Show("Company-Along", this.m_story.NameOf(host));
    }
  }

  private func ShutIn(host: Vector4, ours: Vector4) -> Bool {
    let devices = TandemDevices.Get(this.m_game);
    this.m_shut = host.W >= 0.5 && IsDefined(devices) && devices.ShutBetween(host, ours);
    return this.m_shut;
  }

  // We are brought past the door the host's story shut between us: no offer of it
  // (Travel.reds WatchDoors). One shut elsewhere by us is still offered.
  public func Fetches() -> Bool {
    return this.With() && this.m_shut;
  }

  private func Down() -> Bool {
    let revive = TandemRevive.Of(this.m_game);
    return IsDefined(revive) && revive.IsDown();
  }

  // Our V cannot be moved now, or is where the host's picture is.
  // script logic: gathers one answer for core (CompanyAsk.busy), no rule.
  private func Busy(player: ref<PlayerPuppet>, host: Uint32) -> Bool {
    let world = this.m_story.World();
    let held = VehicleComponent.IsMountedToVehicle(this.m_game, player) || TandemTravel.Seated(this.m_game, player) || this.Down() || PlayerPuppet.GetSceneTier(player) >= 3;
    let away = TandemElsewhere.IsElsewhere(this.m_game, host) || TandemElsewhere.Inside(this.m_game) || (IsDefined(world) && world.GateBetween());
    return held || away || this.m_story.Spectate().Watching() || TandemScreens.Up(this.m_game) || TandemTravel.OnTheWay(this.m_game);
  }

  // Again when the game shows it meanwhile (the grace after a load over, an
  // optical camo's end, a revive): it stayed seen with the tag up.
  private func Unseen(player: ref<PlayerPuppet>, on: Bool) -> Void {
    if on && !player.IsInvisible() {
      player.SetInvisible(true);
      this.m_unseen = true;
    } else if !on && this.m_unseen {
      this.m_unseen = false;
      if !this.m_story.Spectate().Parks() {
        player.SetInvisible(false);
      }
    }
  }

  // The session is over, or the host gone.
  public func Leave() -> Void {
    let player = GetPlayer(this.m_game);
    if IsDefined(player) {
      this.Unseen(player, false);
    }
    this.m_bits = 0;
    this.m_shut = false;
    this.m_card.Clear();
    TandemStory.CompanyClear();
  }
}
