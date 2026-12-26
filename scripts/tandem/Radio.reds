// The radio (docs/architecture/vehicles.md, "Radio: each V's own on foot, the
// driver's in a car"). On foot each V hears only their own pocket radio:
// nothing is sent, and no remote player's radio plays here (a puppet is an
// NPC, with no pocket radio; a car copy's radio is kept off). In a car the
// driver owns the radio: the driver's game sends it (VehicleRadio) when it
// changes and when a passenger gets in; a passenger's game sets its copy of
// the car to it and keeps its own pocket radio quiet until it gets out. A
// passenger's pick on the radio wheel is the car's: its game says it with the
// same message, and the driver's sets the car's radio to it (TakePicks), which
// every passenger then hears as any change of the driver's. Whoever sits at the
// wheel owns the radio, whosever car it is (a lent one too).
//
// Vanilla (final.reds, 2.50): the car's radio is VehicleObject's
// IsRadioReceiverActive / GetCurrentRadioIndex (an ERadioStationList index) /
// GetRadioReceiverTrackName, set through a VehicleRadioEvent on the car
// (VehicleComponent.OnVehicleRadioEvent, as the radio popup does) or the
// ToggleRadioReceiver / SetRadioReceiverStation natives. The pocket radio
// (PlayerPuppet.GetPocketRadio) goes quiet under a restriction and comes
// back with its station when the restriction is lifted. No playback position
// is exposed to scripts: the station is synced, the driver's song is asked
// for on ours (AudioSystem.RequestSongOnRadioStation) when it differs, and
// its point is read on the driver's game and set on ours through the sound
// engine (TandemNative.RadioSongMs, SeekRadioSong: engine/radio_song.cpp,
// research vehicles.md §13.409).

public class TandemRadio {
  private let m_game: GameInstance;
  private let m_lastPoll: Float;
  // Driver: our car's radio as last sent, when its station last changed,
  // and how many remote players rode with us.
  private let m_sent: Bool;
  private let m_sentOn: Bool;
  private let m_sentStation: Int32;
  private let m_sentTrack: CName;
  private let m_stationSince: Float;
  // Whether the song's point went with it (read from the sound engine), and
  // how many more looks to read it.
  private let m_sentPoint: Bool;
  private let m_pointLooks: Int32;
  private let m_riders: Int32;
  // Driver: our passengers, and each one's radio (RemoteRadioChanges) as last
  // looked at: what it said before it got in is no pick for our car.
  private let m_pickers: array<Uint32>;
  private let m_pickSeen: array<Int32>;
  // Passenger: the car copy we ride in, its driver, the driver's radio as of
  // RemoteRadioChanges m_applied, retries left, the song asked for.
  private let m_rideCar: EntityID;
  private let m_rideDriver: Uint32;
  private let m_applied: Int32;
  private let m_appliedAt: Float;
  private let m_retries: Int32;
  // Our V picked on the radio wheel since the driver's radio was last
  // said (QuickSlotsManager.SendRadioEvent, as a passenger may): the car
  // playing another station is its own choice, kept.
  private let m_ownPick: Bool;
  // When it last picked, until the driver is told what the car plays by then
  // (0: nothing to tell).
  private let m_pickAt: Float;
  private let m_requestedTrack: CName;
  private let m_requestedAt: Float;
  // The driver's song whose point ours was set to (or given up on), and
  // how many more looks to read ours.
  private let m_pointTrack: CName;
  private let m_pointTries: Int32;
  private let m_pocketBlocked: Bool;
  // Copies whose radio we turned off, for the log (once each).
  private let m_silenced: array<EntityID>;

  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
    this.m_applied = -1;
  }

  // The world goes away: our pocket radio back.
  public func Stop() -> Void {
    if EntityID.IsDefined(this.m_rideCar) {
      this.Unride();
    }
    this.m_sent = false;
  }

  // From TandemSystem.Tick; looks four times a second.
  public func Tick(now: Float, system: ref<TandemSystem>) -> Void {
    if now - this.m_lastPoll < 0.25 {
      return;
    }
    this.m_lastPoll = now;
    // Our V's picks on the radio wheel since the last look (always taken:
    // the queue is drained whether we ride or not).
    let picks = TandemStreaming.TakeStreamed(TandemStreamKind.RadioPick());
    let picked = ArraySize(picks) > 0;
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    let car: wref<VehicleObject>;
    let inCar = VehicleComponent.GetVehicle(this.m_game, player, car) && IsDefined(car);
    if inCar {
      this.Aboard(car, now, picked, system);
    } else {
      this.OffWheel();
      this.EndRide();
    }
    this.SilenceCopies(system.CarCopies(), inCar ? car.GetEntityID() : EntityID.FromHash(0ul));
  }

  // At the wheel: the car's radio is ours to send. Another player there:
  // theirs to play.
  private func Aboard(car: wref<VehicleObject>, now: Float, picked: Bool, system: ref<TandemSystem>) -> Void {
    if VehicleComponent.IsDriver(this.m_game, GetPlayer(this.m_game)) {
      this.EndRide();
      this.AtWheel(car, now, system);
      return;
    }
    this.OffWheel();
    let driver = this.DriverOf(car, system);
    if driver != 0u {
      this.Ride(car, driver, now, picked);
    } else {
      this.EndRide();
    }
  }

  private func EndRide() -> Void {
    if EntityID.IsDefined(this.m_rideCar) {
      this.Unride();
    }
  }

  private func AtWheel(car: wref<VehicleObject>, now: Float, system: ref<TandemSystem>) -> Void {
    let riders = TandemRadio.RidersOf(system, car.GetEntityID());
    this.TakePicks(car, riders);
    this.Drive(car, now, ArraySize(riders));
  }

  private func OffWheel() -> Void {
    this.m_sent = false;
    this.m_riders = 0;
    ArrayClear(this.m_pickers);
    ArrayClear(this.m_pickSeen);
  }

  // The remote player whose radio a car we sit in plays: who is at its wheel,
  // else (nobody there) the one whose car it is here; 0: ours or no player's.
  private func DriverOf(car: ref<VehicleObject>, system: ref<TandemSystem>) -> Uint32 {
    let wheel = VehicleComponent.GetDriverMounted(this.m_game, car.GetEntityID());
    let driver = IsDefined(wheel) ? system.PlayerOfPuppet(wheel.GetEntityID()) : 0u;
    return driver != 0u ? driver : system.CarOwnerOf(car.GetEntityID());
  }

  // The remote players who sit in the car we drive: their seat names its owner.
  public static func RidersOf(system: ref<TandemSystem>, car: EntityID) -> array<Uint32> {
    let owner = system.CopyOwnerOf(car);
    if owner == 0u {
      owner = system.You();
    }
    let riders: array<Uint32>;
    let players = system.PuppetPlayers();
    for player in players {
      if TDBID.IsValid(TandemNative.RemoteSeatVehicle(player)) && TandemNative.RemoteSeatOwner(player) == owner {
        ArrayPush(riders, player);
      }
    }
    return riders;
  }

  // A passenger's pick since the last look: the car's radio set to it. The
  // last of several stands.
  private func TakePicks(car: wref<VehicleObject>, riders: array<Uint32>) -> Void {
    let seen: array<Int32>;
    for rider in riders {
      let changes = TandemNative.RemoteRadioChanges(rider);
      let known = ArrayFindFirst(this.m_pickers, rider);
      if known >= 0 && this.m_pickSeen[known] != changes {
        this.TakePick(car, rider);
      }
      ArrayPush(seen, changes);
    }
    this.m_pickers = riders;
    this.m_pickSeen = seen;
  }

  private func TakePick(car: wref<VehicleObject>, rider: Uint32) -> Void {
    let on = TandemNative.RemoteRadioOn(rider);
    let station = on ? TandemNative.RemoteRadioStation(rider) : -1;
    if on && !TandemRadio.IsVanilla(station) {
      return;
    }
    let isOn = car.IsRadioReceiverActive();
    if Equals(on, isOn) && (!on || Cast<Int32>(car.GetCurrentRadioIndex()) == station) {
      return;
    }
    this.SetRadio(car, on, station, false);
    TandemNative.Log(s"radio: our car's radio set to our passenger's pick (player \(rider)): \(TandemRadio.Describe(on, station))");
  }

  // ---- the driver ----

  private func Drive(car: wref<VehicleObject>, now: Float, riders: Int32) -> Void {
    let none = n"None";
    let on = car.IsRadioReceiverActive();
    let station = on ? Cast<Int32>(car.GetCurrentRadioIndex()) : -1;
    // A station a mod added (radioExt numbers its own after the game's):
    // no other game has it, so it is sent as off.
    if on && !TandemRadio.IsVanilla(station) {
      on = false;
      station = -1;
    }
    let track = on ? car.GetRadioReceiverTrackName() : none;
    let stationChanged = !this.m_sent || NotEquals(on, this.m_sentOn) || station != this.m_sentStation;
    let trackChanged = NotEquals(track, this.m_sentTrack);
    let gotIn = riders > this.m_riders;
    this.m_riders = riders;
    // The song's point, once the sound engine plays it (a few looks after
    // its name changes): sent again when it was not yet.
    let pointLate = on && IsNameValid(track) && !this.m_sentPoint && this.m_pointLooks > 0;
    if !stationChanged && !trackChanged && !gotIn && !pointLate {
      return;
    }
    let songMs = on && IsNameValid(track) ? TandemNative.RadioSongMs(car) : -1;
    // Looked for 10 s (four looks a second): a radio song is streamed, its
    // sound posted once its stream is ready, later than the 2 s looked
    // for until 2026-12-21 (pair-radio-point: unread, its post not seen).
    if stationChanged || trackChanged {
      this.m_pointLooks = TandemRadio.PointLooks();
    }
    if songMs < 0 && !stationChanged && !trackChanged && !gotIn {
      this.m_pointLooks -= 1;
      if this.m_pointLooks == 0 && riders > 0 {
        // Our passengers' song plays from its own point: said, with why.
        TandemDegraded.Fallback("radio song unmatched", s"our song's point unread, sent without it: \(TandemNative.RadioSongWhy(car))");
      } else if this.m_pointLooks == 0 {
        TandemNative.Log(s"radio: our song's point still unread after \(TandemRadio.PointLooks() / 4) s: \(TandemNative.RadioSongWhy(car))");
      }
      return;
    }
    this.m_sentPoint = songMs >= 0;
    // A new song on a station we have been on for a while: it begins now.
    // (Right after tuning in, the name read may still be the last station's.)
    let started = trackChanged && !stationChanged && IsNameValid(track) && now - this.m_stationSince > 2.0;
    if stationChanged {
      this.m_stationSince = now;
    }
    TandemNative.SendVehicleRadio(on, station, track, started, songMs);
    this.m_sent = true;
    this.m_sentOn = on;
    this.m_sentStation = station;
    this.m_sentTrack = track;
    TandemNative.Log(s"radio: our car's radio sent: \(TandemRadio.Describe(on, station))\(gotIn ? ", a passenger got in" : "")\(started ? ", a new song" : "")\(songMs >= 0 ? s", its song at \(songMs) ms" : "")\(on && songMs < 0 ? s", its song's point unread (\(TandemNative.RadioSongWhy(car)))" : "")");
  }

  // How many looks (four a second) a song's point is waited for.
  public static func PointLooks() -> Int32 { return 40; }

  // A station every game has: one of the game's own (a mod's come after).
  public static func IsVanilla(station: Int32) -> Bool {
    return station >= 0 && station < RadioStationDataProvider.GetStationsCount();
  }

  // "station 4 (radio_station_09_downtempo)", or "off".
  public static func Describe(on: Bool, station: Int32) -> String {
    if !on {
      return "off";
    }
    let name = NameToString(RadioStationDataProvider.GetStationNameByIndex(station));
    return s"station \(station) (\(name))";
  }

  // ---- a passenger ----

  private func Ride(car: wref<VehicleObject>, driver: Uint32, now: Float, picked: Bool) -> Void {
    if car.GetEntityID() != this.m_rideCar || driver != this.m_rideDriver {
      let none = n"None";
      this.m_rideCar = car.GetEntityID();
      this.m_rideDriver = driver;
      this.m_applied = -1;
      this.m_requestedTrack = none;
      this.m_pointTrack = none;
      this.BlockPocket(true);
      TandemNative.Log(s"radio: riding in player \(driver)'s car: our pocket radio quiet");
    }
    let changes = TandemNative.RemoteRadioChanges(driver);
    // Nothing from the driver yet: the car's radio stays off.
    let wantOn = changes > 0 && TandemNative.RemoteRadioOn(driver);
    let wantStation = wantOn ? TandemNative.RemoteRadioStation(driver) : -1;
    // A station our game lacks (a mod's): the radio off, said once.
    if wantOn && !TandemRadio.IsVanilla(wantStation) {
      if changes != this.m_applied {
        TandemModsNative.ModNote(TandemMods.Radio(), n"", wantStation, driver);
      }
      wantOn = false;
      wantStation = -1;
    }
    let isOn = car.IsRadioReceiverActive();
    let isStation = isOn ? Cast<Int32>(car.GetCurrentRadioIndex()) : -1;
    let matches = wantOn ? (isOn && isStation == wantStation) : !isOn;
    if picked {
      this.m_ownPick = true;
      this.m_pickAt = now;
    }
    // The pick told to the driver once the car plays it (the wheel's event has
    // run); a change of the driver's waits for that.
    if this.m_pickAt > 0.0 {
      if now - this.m_pickAt < 0.5 {
        return;
      }
      this.m_pickAt = 0.0;
      this.SayPick(isOn, isStation, matches);
    }
    if changes != this.m_applied {
      this.m_applied = changes;
      this.m_appliedAt = now;
      this.m_retries = 2;
      this.m_ownPick = false;
      if !matches {
        this.SetRadio(car, wantOn, wantStation, false);
      }
      if wantOn {
        TandemNative.Log(s"radio: player \(driver)'s car set to the driver's \(TandemRadio.Describe(true, wantStation))");
      } else {
        TandemNative.Log(s"radio: player \(driver)'s car radio off, as the driver's");
      }
    } else if !matches && now - this.m_appliedAt > 1.0 {
      // The event did not take, or something turned it back: the natives
      // directly, twice at most (a station index read another way than we
      // think would otherwise restart the stream every second).
      this.m_appliedAt = now;
      let playing = TandemRadio.Describe(isOn, isStation);
      let wanted = TandemRadio.Describe(wantOn, wantStation);
      if this.m_ownPick {
        // Our V picked another station on its radio wheel (vanilla lets a
        // passenger): its own choice, heard here until the driver changes
        // theirs, not set back (twice, then a "radio not matched" fallback
        // for what was no failure). Any other change (the engine's, a
        // scene's) is set back as before.
        if this.m_retries >= 0 {
          this.m_retries = -1;
          TandemNative.Log(s"radio: player \(driver)'s car changed here to \(playing) (the driver's is \(wanted)): ours until the driver changes theirs");
        }
      } else if this.m_retries > 0 {
        this.m_retries -= 1;
        this.SetRadio(car, wantOn, wantStation, true);
        TandemNative.Log(s"radio: player \(driver)'s car was \(playing), set again to \(wanted)");
      } else if this.m_retries == 0 {
        this.m_retries = -1;
        TandemNative.Log(s"radio: player \(driver)'s car stays \(playing) instead of \(wanted): left so");
        TandemDegraded.Fallback("radio not matched", s"player \(driver)'s car stays \(playing) instead of \(wanted)");
      }
    }
    if wantOn && matches {
      this.FollowSong(car, driver, wantStation, now);
      this.FollowPoint(car, driver);
    }
  }

  // Our V's pick as the car plays it here, to the driver's game: ours alone
  // when it is the driver's already, or a station of a mod (theirs may lack it).
  private func SayPick(on: Bool, station: Int32, matches: Bool) -> Void {
    if matches || on && !TandemRadio.IsVanilla(station) {
      return;
    }
    TandemNative.SendVehicleRadio(on, station, n"None", false, -1);
    TandemNative.Log(s"radio: our pick told to the driver (player \(this.m_rideDriver)): \(TandemRadio.Describe(on, station))");
  }

  // The driver's song on our copy of the station, when ours plays another.
  // Each game's stations run their own playlists; the game has no seek, so
  // a song asked for at its start on the driver's side begins here within
  // the network delay, and one asked for later is the same song, behind.
  // The track the driver's car names is its song's key (primaryLocKey: what
  // GetRadioReceiverTrackName answers, compared as is with ours); the
  // station is asked for the song's event, the key's song here
  // (RadioSongEvent: research vehicles.md §13.441).
  private func FollowSong(car: wref<VehicleObject>, driver: Uint32, station: Int32, now: Float) -> Void {
    let track = TandemNative.RemoteRadioTrack(driver);
    if !IsNameValid(track) {
      return;
    }
    if Equals(track, this.m_requestedTrack) {
      this.SongTook(car, track, now);
      return;
    }
    // The radio's songs not read yet: asked once they are.
    if !TandemNative.RadioSongsKnown() {
      return;
    }
    this.m_requestedTrack = track;
    this.m_requestedAt = 0.0;
    if Equals(car.GetRadioReceiverTrackName(), track) {
      return;
    }
    let song = TandemNative.RadioSongEvent(track);
    if !IsNameValid(song) {
      // No song here has the driver's key, or more than one: ours plays
      // its own, said.
      TandemDegraded.Fallback("radio song unmatched", s"player \(driver)'s song not asked for here: \(TandemNative.RadioSongName(track))");
      return;
    }
    let name = RadioStationDataProvider.GetStationNameByIndex(station);
    GameInstance.GetAudioSystem(this.m_game).RequestSongOnRadioStation(name, song);
    this.m_requestedAt = now;
    TandemNative.Log(s"radio: asked for the driver's song \(TandemNative.RadioSongName(track)) on \(NameToString(name)) (\(TandemRadio.SongAge(TandemNative.RemoteRadioTrackAge(driver))))");
  }

  // Once, two seconds after asking: did the driver's song take?
  private func SongTook(car: wref<VehicleObject>, track: CName, now: Float) -> Void {
    if this.m_requestedAt <= 0.0 || now - this.m_requestedAt <= 2.0 {
      return;
    }
    this.m_requestedAt = 0.0;
    let playing = car.GetRadioReceiverTrackName();
    if Equals(playing, track) {
      TandemNative.Log(s"radio: the car now plays the driver's song, \(TandemNative.RadioSongName(track))");
    } else {
      TandemNative.Log(s"radio: the car still plays \(TandemNative.RadioSongName(playing)), not the driver's \(TandemNative.RadioSongName(track))");
    }
  }

  public static func SongAge(age: Float) -> String {
    return age >= 0.0 ? s"it began \(age) s ago for them" : "its start unknown";
  }

  // The driver's song, once ours plays it, moved to the driver's point
  // (their start on the host clock, from their sound engine's point): once
  // per song, when ours is 1.5 s off or more.
  private func FollowPoint(car: wref<VehicleObject>, driver: Uint32) -> Void {
    let track = TandemNative.RemoteRadioTrack(driver);
    let age = TandemNative.RemoteRadioTrackAge(driver);
    if !IsNameValid(track) || Equals(track, this.m_pointTrack) || age < 0.0 || NotEquals(car.GetRadioReceiverTrackName(), track) {
      return;
    }
    let want = Cast<Int32>(age * 1000.0);
    let ours = TandemNative.RadioSongMs(car);
    if ours < 0 {
      // Our song's point unread yet: a few looks, then left where it is.
      if this.m_pointTries <= 0 {
        this.m_pointTries = TandemRadio.PointLooks();
      }
      this.m_pointTries -= 1;
      if this.m_pointTries == 0 {
        this.m_pointTrack = track;
        TandemDegraded.Fallback("radio song unmatched", s"player \(driver)'s song: ours has no point to read");
      }
      return;
    }
    this.m_pointTrack = track;
    this.m_pointTries = 0;
    if Abs(ours - want) < 1500 {
      TandemNative.Log(s"radio: the driver's song plays here at their point (\(ours) ms, theirs \(want) ms)");
    } else if TandemNative.SeekRadioSong(car, want) {
      TandemNative.Log(s"radio: the driver's song moved to their point, \(want) ms (it was at \(ours) ms)");
    } else {
      TandemDegraded.Fallback("radio song unmatched", s"player \(driver)'s song: ours would not move to \(want) ms");
    }
  }

  private func Unride() -> Void {
    let none = EntityID.FromHash(0ul);
    TandemNative.Log(s"radio: out of player \(this.m_rideDriver)'s car: our pocket radio back");
    this.m_rideCar = none;
    this.m_rideDriver = 0u;
    this.m_applied = -1;
    this.m_ownPick = false;
    this.m_pickAt = 0.0;
    this.BlockPocket(false);
  }

  // On, at a station (an ERadioStationList index), or off: the way the
  // radio popup does it (QuickSlotsManager.SendRadioEvent), or the natives.
  private func SetRadio(car: wref<VehicleObject>, on: Bool, station: Int32, direct: Bool) -> Void {
    if direct {
      car.ToggleRadioReceiver(on);
      if on {
        car.SetRadioReceiverStation(Cast<Uint32>(station));
      }
      return;
    }
    let event = new VehicleRadioEvent();
    event.toggle = on;
    event.setStation = on;
    event.station = on ? station : -1;
    car.QueueEvent(event);
  }

  // The pocket radio's own vehicle restriction (PocketRadioRestrictions):
  // it turns off, and once lifted (after vanilla's short unlock delay)
  // plays the station it had again, or stays off if it was.
  private func BlockPocket(block: Bool) -> Void {
    if Equals(block, this.m_pocketBlocked) {
      return;
    }
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    let pocket = player.GetPocketRadio();
    if IsDefined(pocket) {
      pocket.HandleRestriction(PocketRadioRestrictions.VehicleBlockPocketRadio, block);
    }
    this.m_pocketBlocked = block;
  }

  // ---- the others' cars ----

  // A car copy nobody of ours rides in stays silent: the driver's radio is
  // for those aboard. `ours`: the one our V sits in, at its wheel too (a
  // partner's lent to us).
  private func SilenceCopies(copies: array<EntityID>, ours: EntityID) -> Void {
    let entities = GameInstance.GetDynamicEntitySystem();
    for id in copies {
      if id != ours {
        let car = entities.GetEntity(id) as VehicleObject;
        if IsDefined(car) && car.IsRadioReceiverActive() {
          car.ToggleRadioReceiver(false);
          if !ArrayContains(this.m_silenced, id) {
            ArrayPush(this.m_silenced, id);
            TandemNative.Log(s"radio: a car copy's radio turned off (\(EntityID.ToDebugStringDecimal(id)))");
          }
        }
      }
    }
  }
}

// Our V picked on the radio wheel or popup: told to TandemRadio's tick, which
// keeps a passenger's own pick in the driver's car (Ride). Only queued: the
// component's method may be called from wherever the UI runs it.
@wrapMethod(QuickSlotsManager)
public final func SendRadioEvent(toggle: Bool, setStation: Bool, stationIndex: Int32) -> Void {
  TandemStreaming.QueueStreamed(TandemStreamKind.RadioPick(), EntityID.FromHash(0ul), n"None", setStation);
  wrappedMethod(toggle, setStation, stationIndex);
}
