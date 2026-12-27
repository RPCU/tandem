// The shared world (docs/architecture/world.md, milestone 4): the host's game time,
// weather and its rain's wetness, followed by every guest. Weather by name through Codeware's
// WeatherSystem (engine-knowledge.md / coop-quests-world.md §8).

public class TandemWorld {
  private let m_game: GameInstance;
  private let m_lastCheck: Float;
  private let m_lastSent: Float;
  private let m_sentTime: Int32;
  private let m_sentWeather: CName;
  private let m_sentAt: Float;
  private let m_applied: Int32;
  // Guest: how far the host's clock moved ours in all (our own would say
  // the game time minus this), and whether the host's weather is on (the
  // game's own weather cycle is off while it is).
  private let m_timeOffset: Int32;
  // Guest: the real time of our last look at the host's world (a gap over
  // 3 s: our ticks stopped, a loading screen or a hitch).
  private let m_lastFollowReal: Float;
  // Guest: our ticks stood (a loading screen) since the host's last time we
  // used: the next one sets our clock to the second, looked for every tick.
  private let m_exactNext: Bool;
  private let m_weatherSet: Bool;
  // Guest: when we last set the host's weather, and how often our weather
  // left it on its own since (another mod changing it here: WeatherSwitcher).
  private let m_weatherSetAt: Float;
  // The host's weather we last set (a change of the host's is a new name).
  private let m_hostWeather: CName;
  // Guest: the host's sky is still to be laid here: a join, a load of ours
  // (a new object), or our ticks stood (a loading screen).
  private let m_skyLaid: Bool;
  private let m_overrides: Int32;
  private let m_overrideSince: Float;
  private let m_overrideSaid: Bool;

  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
  }

  public func Tick(now: Float) -> Void {
    if now - this.m_lastCheck < 2.0 && !this.m_exactNext {
      return;
    }
    this.m_lastCheck = now;
    if TandemNative.IsHost() {
      this.Share(now);
    } else {
      this.Follow(now);
    }
  }

  // The recorder, solo (System.reds RecordTick): what a host would share.
  public func RecordTick(now: Float) -> Void {
    if now - this.m_lastCheck < 2.0 {
      return;
    }
    this.m_lastCheck = now;
    this.Share(now);
  }

  public static func GameSeconds(game: GameInstance) -> Int32 {
    return GameTime.GetSeconds(GameInstance.GetTimeSystem(game).GetGameTime());
  }

  public static func Weather(game: GameInstance) -> CName {
    let state = GameInstance.GetWeatherSystem(game).GetWeatherState();
    return IsDefined(state) ? state.name : n"";
  }

  // Host: on a weather change or a time jump at once, else every 10 s.
  private func Share(now: Float) -> Void {
    let time = TandemWorld.GameSeconds(this.m_game);
    let weather = TandemWorld.Weather(this.m_game);
    // Game time runs ~8 times faster than real time: a jump is a clock
    // that moved much more (or less) than that since the last sample.
    // steps: game minutes expected, against a jump of 300 s
    let expected = this.m_sentTime + Cast<Int32>((now - this.m_sentAt) * 8.0);
    let jumped = AbsF(Cast<Float>(time - expected)) > 300.0;
    let changed = NotEquals(weather, this.m_sentWeather);
    if this.m_lastSent > 0.0 && !changed && !jumped && now - this.m_lastSent < 10.0 {
      return;
    }
    // With the rain's wetness as our weather system holds it (world.md, "Rain").
    TandemNative.SendWorld(time, weather, GameInstance.GetTimeSystem(this.m_game).IsPausedState(), GameInstance.GetWeatherSystem(this.m_game));
    if this.m_lastSent == 0.0 || changed || jumped {
      TandemNative.Log(s"world: shared time \(time) s, weather \(NameToString(weather))");
    }
    this.m_lastSent = now;
    this.m_sentTime = time;
    this.m_sentAt = now;
    this.m_sentWeather = weather;
  }

  // Guest: the host's clock when ours is more than a minute off (a set every
  // time would restart lighting blends), to the second after a loading
  // screen, then its sky (FollowSky).
  private func Follow(now: Float) -> Void {
    let changes = TandemNative.HostWorldChanges();
    // A host's time that came while our ticks stood (a loading screen: our
    // clock stopped, the host's ran on) is as old as the stop, up to 80
    // game seconds for a 10 s screen: set to it, our clock stayed that far
    // behind, under the minute that moves it (pair-world, 2026-12-22: 63 s
    // apart, set to a time sent before the partner's 11.5 s screen). The
    // next one (every 10 s) is used instead, and to the second: our clock
    // is behind by the whole screen, and a set just after one is not seen
    // (looked for every tick until it comes, a frame old, not two seconds).
    let real = TandemClock.Real(this.m_game);
    let waited = this.m_lastFollowReal > 0.0 && real - this.m_lastFollowReal > 3.0;
    this.m_lastFollowReal = real;
    if waited {
      this.m_exactNext = true;
      this.m_skyLaid = false;
    }
    if changes == 0 {
      return;
    }
    let fresh = changes != this.m_applied;
    this.m_applied = changes;
    if fresh && waited {
      TandemNative.LogDebug(s"world: the host's time \(TandemNative.HostGameTime()) s came while our ticks stood (a loading screen): its next is used");
    }
    if fresh && !waited {
      let host = TandemNative.HostGameTime();
      let ours = TandemWorld.GameSeconds(this.m_game);
      let bar = this.m_exactNext ? 5 : 60;
      this.m_exactNext = false;
      // Our bed moved our clock and the others are asked (Activities.reds):
      // it stays until they answer.
      let activities = TandemActivities.Of(this.m_game);
      let held = IsDefined(activities) && (activities.HoldsClock() || activities.UndoesSkip(host));
      if held && IsDefined(activities) && activities.UndoesSkip(host) {
        TandemNative.Log(s"world: the host's time \(host) s is from before our shared skip: left");
      }
      if host >= 0 && Abs(host - ours) > bar && !held {
        GameInstance.GetTimeSystem(this.m_game).SetGameTimeBySeconds(host);
        this.m_timeOffset += host - ours;
        TandemNative.Log(s"world: time set to the host's (\(host) s, was \(ours) s)\(bar < 60 ? " after our loading screen" : "")");
      }
      // The rain's wetness, the host's: our weather system carries on from
      // it (core weather::SetsWetness decides, the native logs at debug).
      TandemNative.FollowRainWetness(GameInstance.GetWeatherSystem(this.m_game));
    }
    this.FollowSky(now, fresh);
  }

  // Our sky is the host's, by where it is and not by the name it goes to:
  // laid at once as we join and after every load and loading screen, in the
  // middle of the host's change when it is in one, and at each change of the
  // host's, over the host's own time (world.md, "Weather"). It is the host's
  // alone: when ours leaves it with no change of the host's (another mod set
  // ours: WeatherSwitcher, a console command), it is set back, and the player
  // is told once.
  private func FollowSky(now: Float, fresh: Bool) -> Void {
    let weather = TandemNative.HostWeather();
    if !IsNameValid(weather) {
      return;
    }
    let system = GameInstance.GetWeatherSystem(this.m_game);
    let same = Equals(weather, TandemWorld.Weather(this.m_game));
    // steps: a weather's blend of seconds
    let follow = TandemNative.FollowHostWeather(system, same, fresh, !this.m_skyLaid, NotEquals(weather, this.m_hostWeather), now - this.m_weatherSetAt);
    if follow == 0 {
      if same {
        this.m_skyLaid = true;
        this.m_hostWeather = weather;
      }
      return;
    }
    // (Without the engine's own: Codeware's, a blend from what we have.)
    let ok = TandemNative.LayHostWeather(system) || system.SetWeather(weather, this.m_skyLaid && follow == 1 ? 10.0 : 0.0, 100u);
    this.m_skyLaid = true;
    this.m_weatherSet = this.m_weatherSet || ok;
    this.m_weatherSetAt = now;
    this.m_hostWeather = weather;
    if follow == 2 {
      this.Overridden(now);
    }
    TandemNative.Log(s"world: weather to the host's \(NameToString(weather)) (\(ok))\(follow == 2 ? ": ours was changed here" : "")");
  }

  // Our weather left the host's three times in a minute: a mod of ours
  // does it. Said once a session.
  private func Overridden(now: Float) -> Void {
    if now - this.m_overrideSince > 60.0 {
      this.m_overrideSince = now;
      this.m_overrides = 0;
    }
    this.m_overrides += 1;
    if this.m_overrides >= 3 && !this.m_overrideSaid {
      this.m_overrideSaid = true;
      TandemText.Notice(this.m_game, "World-WeatherIsHost");
    }
  }

  // Guest: the session is over. Our weather is the game's to cycle again at
  // once (SetWeather turned the cycle off: a save made now would keep it
  // off for good). Our clock goes back to what it would say had the host
  // never set it, only when we left by choice (ours): a host that is lost
  // may be back in seconds, and a clock that jumps twice is worse than one
  // that is ahead meanwhile.
  public func End(ours: Bool) -> Void {
    if this.m_weatherSet {
      let ok = GameInstance.GetWeatherSystem(this.m_game).ResetWeather(false, 10.0);
      this.m_weatherSet = false;
      TandemNative.Log(s"world: our weather is the game's again (\(ok))");
    }
    if ours && Abs(this.m_timeOffset) > 60 {
      let own = TandemWorld.GameSeconds(this.m_game) - this.m_timeOffset;
      if own > 0 {
        GameInstance.GetTimeSystem(this.m_game).SetGameTimeBySeconds(own);
        TandemNative.Log(s"world: our own clock back (\(own) s; the host's was \(this.m_timeOffset) s ahead)");
      }
      this.m_timeOffset = 0;
    }
    this.m_applied = 0;
    this.m_lastFollowReal = 0.0;
    this.m_exactNext = false;
    this.m_hostWeather = n"";
    this.m_skyLaid = false;
    this.m_overrides = 0;
    this.m_overrideSaid = false;
  }

  // The host's weather is still on (no save meanwhile: Saves.reds).
  public func Borrowed() -> Bool {
    return this.m_weatherSet;
  }
}
