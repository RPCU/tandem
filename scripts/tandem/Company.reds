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
  // Host: metres to our quest's objective, and when last looked.
  private let m_place: Float;
  private let m_placeAt: Float;
  // The story's shut doors by us, at the last tick.
  private let m_doors: Int32;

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

  // Metres from `at` to the objective our journal tracks, a quest's of the story
  // (-1: none, or nowhere). A frozen guest's journal is the host's.
  // script logic: reads the map, no rule.
  private func PlaceFrom(at: Vector4) -> Float {
    let journal = GameInstance.GetJournalManager(this.m_game);
    let objective = journal.GetTrackedEntry() as JournalQuestObjectiveBase;
    if !IsDefined(objective) {
      return -1.0;
    }
    let entry: wref<JournalEntry> = objective;
    while IsDefined(entry) && !IsDefined(entry as JournalQuest) {
      entry = journal.GetParentEntry(entry);
    }
    let quest = entry as JournalQuest;
    if !IsDefined(quest) || EnumInt(quest.GetType()) > EnumInt(gameJournalQuestType.MinorQuest) {
      return -1.0;
    }
    let places: array<Vector3>;
    GameInstance.GetMappinSystem(this.m_game).GetQuestMappinPositionsByObjective(Cast<Uint32>(journal.GetEntryHash(objective)), places);
    let nearest = -1.0;
    for place in places {
      let metres = Vector4.Distance(at, Vector4(place.X, place.Y, place.Z, 1.0));
      nearest = nearest < 0.0 || metres < nearest ? metres : nearest;
    }
    return nearest;
  }

  // Host: our V is in its quest, here and now (asked for each guest's hit).
  public func OurQuest(flags: Int32, tier: Int32, kept: ref<TandemRestrictions>) -> Bool {
    let player = GetPlayer(this.m_game);
    let now = TandemStorySystem.NowOf(this.m_game);
    if IsDefined(player) && (now - this.m_placeAt >= 0.5 || now < this.m_placeAt) {
      this.m_placeAt = now;
      this.m_place = this.PlaceFrom(player.GetWorldPosition());
    }
    return TandemStory.InQuest(flags, tier, false, kept.Kept(), kept.Holds(), this.m_place);
  }

  // Guest: the host's is. (Its private scenes too: nobody's to disturb, and
  // nobody is brought there.)
  private func HostsQuest(host: Uint32, at: Vector4) -> Bool {
    let kept = TandemStory.RestrictHostSet();
    let holds = false;
    for effect in kept {
      holds = holds || !TandemRestrictions.Loose(TweakDBInterface.GetStatusEffectRecord(effect));
    }
    let place = this.m_story.Mirroring() ? this.PlaceFrom(at) : -1.0;
    let ride = TandemNative.RemoteTransitKind(host) == 3;
    return at.W >= 0.5 && this.m_story.Grouped() && TandemStory.InQuest(this.m_story.StoryFlagsOf(host), this.m_story.TierOf(host), ride, ArraySize(kept) > 0, holds, place);
  }

  // Nothing between our eyes and the host's, no door either.
  private func Sees(at: Vector4, here: Vector4) -> Bool {
    let hit: TraceResult;
    let from = Vector4(here.X, here.Y, here.Z + 1.6, 1.0);
    let to = Vector4(at.X, at.Y, at.Z + 1.6, 1.0);
    let queries = GameInstance.GetSpatialQueriesSystem(this.m_game);
    let wall = queries.SyncRaycastByQueryPreset(from, to, n"Sight Blocker", hit) && TraceResult.IsValid(hit);
    return !wall && !(queries.SyncRaycastByCollisionGroup(from, to, n"Static", hit, true, false) && TraceResult.IsValid(hit));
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
    let sees = this.SeesPastDoors(at, here);
    let bits = TandemStory.CompanyUpdate(this.HostsQuest(host, at), fights, this.m_story.TierOf(host), at.W >= 0.5, at.X, at.Y, at.Z, here.X, here.Y, here.Z, sees, rides, TandemNative.RemotePlacement(host), this.Busy(player, host), player.IsInCombat(), now);
    if (bits & 3) != (this.m_bits & 3) {
      TandemNative.Log(s"company: \((bits & 1) != 0 ? "with the host in its quest" : "on our own")\((bits & 2) != 0 ? ", not there for anybody" : "")");
    }
    this.m_bits = bits;
    this.Unseen(player, (bits & 2) != 0 || this.FellUnseen());
    this.m_card.Tag(TandemNoticeLine.UnseenSign((bits & 2) != 0 && !this.m_story.Spectate().Watching()) ? "Company-Unseen" : "", this.m_story.NameOf(host));
    if (bits & 4) != 0 {
      TandemNative.Log(s"company: the host's quest left our V behind (\(this.m_story.DistanceToHost()) m, \(at.Z - here.Z) m up, \(this.m_doors) of its doors shut by us): brought along");
      TandemTravel.BringAlong(this.m_game, host);
      this.m_card.Show("Company-Along", this.m_story.NameOf(host));
    }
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

  // Down, our V stays unseen as its fall has it: it was shot where it lay.
  private func FellUnseen() -> Bool {
    return this.m_unseen && this.Down();
  }

  // The story's shut doors by us, told to the rule; whether we see the host all
  // the same (false too with no such door: not looked at).
  private func SeesPastDoors(at: Vector4, here: Vector4) -> Bool {
    let devices = TandemDevices.Get(this.m_game);
    let doors: array<Vector4>;
    if IsDefined(devices) {
      doors = devices.ShutDoors(40.0);
    }
    for door in doors {
      TandemStory.CompanyDoor(door.X, door.Y, door.Z);
    }
    this.m_doors = ArraySize(doors);
    this.m_shut = at.W >= 0.5 && TandemDevices.AnyBetween(doors, at, here);
    return this.m_doors > 0 && at.W >= 0.5 && this.Sees(at, here);
  }

  // Our V cannot be moved now, or is where the host's picture is.
  // script logic: gathers one answer for core (CompanyAsk.busy), no rule.
  private func Busy(player: ref<PlayerPuppet>, host: Uint32) -> Bool {
    let world = this.m_story.World();
    let held = VehicleComponent.IsMountedToVehicle(this.m_game, player) || TandemTravel.Seated(this.m_game, player) || this.Down() || PlayerPuppet.GetSceneTier(player) >= 3;
    let away = TandemElsewhere.IsElsewhere(this.m_game, host) || TandemElsewhere.Inside(this.m_game) || (IsDefined(world) && world.GateBetween());
    let alone = (this.m_story.StoryFlagsOf(host) & 8) != 0;
    return held || away || alone || this.m_story.Spectate().Watching() || TandemScreens.Up(this.m_game) || TandemTravel.OnTheWay(this.m_game);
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
