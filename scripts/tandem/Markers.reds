// Where the other Vs are (docs/architecture/players.md, Inside the plugin): one
// marker per remote player, in the world, on the minimap and on the world
// map, the way the game marks your own car.
//
// The marker is a mappin of the game's own, attached to an entity so the
// mappin system moves it every frame: the player's puppet on foot, the car
// it sits in while seated (the "vehMappin" slot every vehicle has, the one
// the game uses for your car's marker). It is registered as soon as the
// puppet exists and unregistered when the player leaves.
//
// Its variant is gamedataMappinVariant.CPO_RemotePlayerVariant, the variant
// the game itself has for a remote player (PlayerPuppet.RegisterRemoteMappin,
// from the cut multiplayer: never registered in a single-player game), so the
// UI changes below touch no other marker. The single-player UI has no
// widget for it: each container is told to draw it with a vanilla one (the
// world: the quest marker widget with your car's profile; the minimap: the
// point-of-interest widget), with a vanilla icon, and labelled with the
// player's name (world label, world map tooltip), its icon in the player's
// colour (TandemMarkers.ColorOf: by id). Its definition is
// Mappins.TandemPlayerMappin (tweaks/tandem/markers.tweak: the game's
// remote player definition, shown in the world, on the minimap and on the
// map), or the game's own when the tweak is missing.

public class TandemMarker {
  public let player: Uint32;
  public let name: String;
  public let puppet: EntityID;
  // The entity the mappin hangs on (the puppet or its car); none: waiting.
  public let attachedTo: EntityID;
  public let inCar: Bool;
  public let mappin: NewMappinID;
  // Not shown for now: the player is in another world (Elsewhere.reds).
  public let suppressed: Bool;
  // When its mappin was registered, and how often again (dropped).
  public let registeredAt: Float;
  public let dropped: Int32;
  // Hung low, over a body that lies (its mappin made again on a change).
  public let low: Bool;
  // Their wanted level and star state as last logged (police.md).
  public let wanted: Int32;
  public let wantedState: Int32;
}

public class TandemMarkersTick extends DelayCallback {
  public let markers: wref<TandemMarkers>;
  // Its chain: a start anew (Add) ends the one before, should it come back.
  public let chain: Int32;

  public func Call() -> Void {
    if IsDefined(this.markers) {
      this.markers.Tick(this.chain);
    }
  }
}

public class TandemMarkers extends ScriptableSystem {
  private let m_markers: array<ref<TandemMarker>>;
  private let m_lastTick: Float;
  private let m_chain: Int32;
  private let m_reported: Bool;
  // The mappins taken back in the last 30 s, and when (TakeOff).
  private let m_offIds: array<NewMappinID>;
  private let m_offAt: array<Float>;
  // (test, markers distance) until when the world labels log what they hold.
  private let m_probeUntil: Float;

  // The icon (a part of the game's mappin atlas, as MappinUIUtils names them).
  public static func Icon() -> CName {
    return n"fixer";
  }

  public static func IsOurs(variant: gamedataMappinVariant) -> Bool {
    return Equals(variant, gamedataMappinVariant.CPO_RemotePlayerVariant);
  }

  // Each player's colour, by id (the same in every game): the marker's icon
  // in the world and on the minimap, so four markers tell four players
  // apart at a glance; pings, team target and quickhacks (Comms.reds) share
  // it. The hues of the game's own HUD. Ids go round 1..8 (a session's
  // players come and go): one colour each. The 8th, sky blue, was chosen as
  // the farthest from the other seven under normal vision and simulated
  // protanopia, deuteranopia and tritanopia (docs/architecture/players.md).
  public static func ColorOf(player: Uint32) -> HDRColor {
    switch player {
      case 1u: return HDRColor(0.369, 0.965, 1.0, 1.0); // cyan
      case 2u: return HDRColor(1.0, 0.882, 0.31, 1.0); // yellow
      case 3u: return HDRColor(0.369, 1.0, 0.565, 1.0); // green
      case 4u: return HDRColor(1.0, 0.38, 0.75, 1.0); // pink
      case 5u: return HDRColor(1.0, 0.56, 0.2, 1.0); // orange
      case 6u: return HDRColor(0.66, 0.5, 1.0, 1.0); // violet
      case 7u: return HDRColor(1.0, 0.33, 0.33, 1.0); // red
      case 8u: return HDRColor(0.55, 0.75, 1.0, 1.0); // sky blue
      default: return HDRColor(1.0, 1.0, 1.0, 1.0); // nobody's
    }
  }

  // A player's icon as it is drawn now: their colour, or while they are
  // wanted (police.md, "The partner's stars") the police lights' red and
  // blue in turn while the police see them, and their colour and the stars'
  // grey in turn while the police search (EStarState: the game greys its
  // own stars then).
  public static func TintOf(player: Uint32) -> HDRColor {
    let own = TandemMarkers.ColorOf(player);
    if TandemStreet.HeatStage(player) <= 0 {
      return own;
    }
    let now = EngineTime.ToFloat(GameInstance.GetEngineTime(GetGameInstance()));
    let first = (Cast<Int32>(now * 2.0) % 2) == 0;
    let state = TandemStreet.HeatState(player);
    if state == 2 || state == 3 {
      return first ? own : HDRColor(0.55, 0.55, 0.55, 1.0);
    }
    return first ? HDRColor(1.0, 0.24, 0.27, 1.0) : HDRColor(0.27, 0.53, 1.0, 1.0);
  }

  // A wanted player's line on the world map (empty: not wanted).
  public static func WantedText(player: Uint32) -> String {
    let stage = TandemStreet.HeatStage(player);
    if player == 0u || stage <= 0 {
      return "";
    }
    let state = TandemStreet.HeatState(player);
    return TandemText.F(state == 2 || state == 3 ? "Marker-WantedSearching" : "Marker-Wanted", s"\(stage)");
  }

  // Ours or a ping's or a waypoint's (Comms.reds): drawn the same way.
  public static func IsTandem(variant: gamedataMappinVariant) -> Bool {
    return TandemMarkers.IsOurs(variant) || TandemComms.IsOurs(variant);
  }

  public static func Get(game: GameInstance) -> ref<TandemMarkers> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemMarkers") as TandemMarkers;
  }

  // The one distance every display shows to a player (players.md, "Player
  // markers"): the world label, the off-screen arrow and the party entry.
  // From our V, not the camera (a car's or a watch camera stands metres to
  // kilometres from it), in 3D, to where the session has that V now (the
  // drawn moment, TandemNative.RemotePosition), not to its puppet or our
  // copy of its car: a body held, hidden, parked where it was left or a
  // frame behind shows a stale distance. A V in another world is where its
  // body was left, as its entry says. -1: we know of no place for it.
  public static func DistanceTo(game: GameInstance, player: Uint32) -> Float {
    let ours = GetPlayer(game);
    if !IsDefined(ours) || player == 0u {
      return -1.0;
    }
    let at = TandemMarkers.PlaceOf(game, player);
    if at.W == 0.0 {
      return -1.0;
    }
    return Vector4.Distance(ours.GetWorldPosition(), at);
  }

  // Where DistanceTo measures to (W 0: nowhere known).
  public static func PlaceOf(game: GameInstance, player: Uint32) -> Vector4 {
    let away = TandemElsewhere.Get(game);
    let known = IsDefined(away) ? away.Find(player) : null;
    let system = GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemSystem") as TandemSystem;
    let body = IsDefined(system) ? system.PuppetOf(player) : null;
    if IsDefined(known) && known.place != 0 && IsDefined(body) {
      let left = body.GetWorldPosition();
      left.W = 1.0;
      return left;
    }
    let at = TandemNative.RemotePosition(player);
    if at.W == 0.0 && IsDefined(body) {
      at = body.GetWorldPosition();
      at.W = Vector4.IsZero(at) ? 0.0 : 1.0;
    }
    return at;
  }

  // A distance as the world label writes it: metres, kilometres with one
  // decimal from 1 km, rounded as the party entry rounds it.
  public static func LabelText(far: Float) -> String {
    let metres = TandemPresence.RoundedMetres(far);
    return metres < 1000 ? TandemText.F("Marker-Metres", s"\(metres)") : TandemText.F("Marker-Kilometres", s"\(metres / 1000).\((metres % 1000) / 100)");
  }

  // A player's label distance: DistanceTo, else (no place known yet) the
  // mappin's own.
  public static func LabelDistance(player: Uint32, mappinFar: Float) -> Float {
    let far = TandemMarkers.DistanceTo(GetGameInstance(), player);
    return far >= 0.0 ? far : mappinFar;
  }

  public static func Probing(game: GameInstance) -> Bool {
    let markers = TandemMarkers.Get(game);
    return IsDefined(markers) && markers.m_probeUntil > EngineTime.ToFloat(GameInstance.GetSimTime(game));
  }

  // (test: tools/game.sh cmd markers distance; scenario pair-marker-distance)
  // for the first remote player: what the party entry holds and what the
  // world label holds (the label logs itself for 1.5 s), against the true
  // distance (DistanceTo) and the puppet's; each off when it differs by more
  // than max(5 m, 5 %).
  public func DistanceReport() -> Void {
    let game = this.GetGameInstance();
    let system = GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemSystem") as TandemSystem;
    let players = IsDefined(system) ? system.PuppetPlayers() : [];
    if ArraySize(players) == 0 {
      TandemNative.Log("markers distance: no remote player");
      return;
    }
    let player = players[0];
    this.m_probeUntil = EngineTime.ToFloat(GameInstance.GetSimTime(game)) + 1.5;
    let truth = TandemMarkers.DistanceTo(game, player);
    let ours = GetPlayer(game);
    let body = system.PuppetOf(player);
    let puppet = IsDefined(body) && IsDefined(ours) ? Vector4.Distance(ours.GetWorldPosition(), body.GetWorldPosition()) : -1.0;
    let presence = TandemPresenceSync.Of(game);
    let hud = IsDefined(presence) ? presence.Hud() : null;
    let shown = false;
    let text = IsDefined(hud) ? hud.DistanceText(player, shown) : "";
    let parsed = TandemMarkers.ParseMetres(text);
    let mappins = GameInstance.GetMappinSystem(game);
    let mappinFar = -1.0;
    for marker in this.m_markers {
      if marker.player == player && marker.mappin.value != 0ul {
        let mappin = mappins.GetMappin(marker.mappin);
        if IsDefined(mappin) {
          mappinFar = mappin.GetDistanceToPlayer();
        }
      }
    }
    TandemNative.Log(s"markers distance: player \(player): true \(FloatToStringPrec(truth, 1)) m, puppet \(FloatToStringPrec(puppet, 1)) m, mappin \(FloatToStringPrec(mappinFar, 1)) m; party \"\(text)\" = \(FloatToStringPrec(parsed, 0)) m \(shown ? "shown" : "hidden") \(TandemMarkers.Verdict(parsed, truth)); puppet \(TandemMarkers.Verdict(puppet, truth)); mappin \(TandemMarkers.Verdict(mappinFar, truth))");
  }

  // "off" when a distance differs from the truth by more than max(5 m, 5 %).
  public static func Verdict(seen: Float, truth: Float) -> String {
    if seen < 0.0 || truth < 0.0 {
      return "unknown";
    }
    return AbsF(seen - truth) > MaxF(5.0, truth * 0.05) ? "off" : "ok";
  }

  // The last number in a distance text ("124 m", "1.2 km", "124M",
  // "1.2KM", a name before it), in metres; -1 when there is none. The last:
  // a name may hold digits ("Nova (2)  7M" read as 2 m, pair-marker-
  // distance 2026-11-29).
  public static func ParseMetres(text: String) -> Float {
    let digits = "";
    let i = 0;
    let n = StrLen(text);
    let started = false;
    let inNumber = false;
    let unit = "";
    while i < n {
      let c = StrMid(text, i, 1);
      let isDigit = StrLen(c) == 1 && StrFindFirst("0123456789.", c) >= 0;
      if isDigit && !inNumber {
        digits = c;
        inNumber = true;
        started = true;
      } else if isDigit {
        digits += c;
      } else if inNumber {
        unit = StrLower(StrMid(text, i, 3));
        inNumber = false;
      }
      i += 1;
    }
    if !started {
      return -1.0;
    }
    let value = StringToFloat(digits, -1.0);
    if StrContains(unit, "k") {
      value *= 1000.0;
    }
    return value;
  }

  // The car carrying a player who rides along with no seat (Transit Along):
  // ours when we carry them, else our copy of the carrier's car; null when
  // they do not ride along or no such car is here.
  public static func CarrierCar(game: GameInstance, player: Uint32) -> ref<VehicleObject> {
    if TandemNative.RemoteTransitKind(player) != 4 {
      return null;
    }
    let carrier = TandemNative.RemoteTransitCarrier(player);
    let system = GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemSystem") as TandemSystem;
    if carrier == 0u || !IsDefined(system) {
      return null;
    }
    if carrier == system.You() {
      let ours: wref<VehicleObject>;
      if VehicleComponent.GetVehicle(game, GetPlayer(game), ours) && IsDefined(ours) {
        return ours;
      }
      return null;
    }
    return TandemTraffic.Body(game, system.CarOf(carrier));
  }

  // ---- from TandemSystem: a puppet came, a puppet goes ----

  public static func Show(game: GameInstance, player: Uint32, name: String, puppet: EntityID) -> Void {
    let markers = TandemMarkers.Get(game);
    if IsDefined(markers) {
      markers.Add(player, name, puppet);
    }
  }

  // A player's marker off for now (on: false, back), its puppet kept.
  public static func Suppress(game: GameInstance, player: Uint32, on: Bool) -> Void {
    let markers = TandemMarkers.Get(game);
    if IsDefined(markers) {
      markers.SetSuppressed(player, on);
    }
  }

  public func SetSuppressed(player: Uint32, on: Bool) -> Void {
    for marker in this.m_markers {
      if marker.player == player && NotEquals(marker.suppressed, on) {
        marker.suppressed = on;
        if on {
          this.Unregister(marker);
        }
        TandemNative.Log(s"marker: player \(player) \(on ? "off for now" : "back")");
      }
    }
  }

  public static func Hide(game: GameInstance, player: Uint32) -> Void {
    let markers = TandemMarkers.Get(game);
    if IsDefined(markers) {
      markers.Remove(player);
    }
  }

  // ---- from the UI ----

  // The player a mappin marks, by name ("" if it is not one of ours).
  public static func NameOf(mappin: wref<IMappin>) -> String {
    if IsDefined(mappin) && TandemComms.IsOurs(mappin.GetVariant()) {
      return TandemComms.LabelOf(mappin);
    }
    if !IsDefined(mappin) || !TandemMarkers.IsOurs(mappin.GetVariant()) {
      return "";
    }
    let markers = TandemMarkers.Get(GetGameInstance());
    return IsDefined(markers) ? markers.PlayerName(mappin.GetNewMappinID()) : "";
  }


  // The player a mappin marks (0 if it is not one of ours): Travel.reds.
  public static func PlayerOf(mappin: wref<IMappin>) -> Uint32 {
    if !IsDefined(mappin) || !TandemMarkers.IsOurs(mappin.GetVariant()) {
      return 0u;
    }
    let markers = TandemMarkers.Get(GetGameInstance());
    if !IsDefined(markers) {
      return 0u;
    }
    let id = mappin.GetNewMappinID();
    for marker in markers.m_markers {
      if marker.mappin.value != 0ul && marker.mappin.value == id.value {
        return marker.player;
      }
    }
    return 0u;
  }

  public func PlayerName(id: NewMappinID) -> String {
    for marker in this.m_markers {
      if marker.mappin.value != 0ul && marker.mappin.value == id.value {
        return marker.name;
      }
    }
    return "";
  }

  // ---- the markers ----

  public func Add(player: Uint32, name: String, puppet: EntityID) -> Void {
    this.Remove(player);
    let marker = new TandemMarker();
    marker.player = player;
    marker.name = name;
    marker.puppet = puppet;
    ArrayPush(this.m_markers, marker);
    if !this.m_reported {
      this.m_reported = true;
      this.ReportDefinition();
    }
    // A tick may be pending; else (none yet, or lost with the last world)
    // start one.
    let now = this.Now();
    if this.m_lastTick == 0.0 || now < this.m_lastTick || now - this.m_lastTick > 1.0 {
      this.m_chain += 1;
      this.Tick(this.m_chain);
    }
  }

  public func Remove(player: Uint32) -> Void {
    let kept: array<ref<TandemMarker>>;
    for marker in this.m_markers {
      if marker.player == player {
        this.Unregister(marker);
        TandemNative.Log(s"marker: player \(player) removed");
      } else {
        ArrayPush(kept, marker);
      }
    }
    this.m_markers = kept;
  }

  // Four times a second while there are markers: register the waiting ones,
  // move each to the car its player sits in, or back to the body.
  public func Tick(chain: Int32) -> Void {
    if chain != this.m_chain {
      return;
    }
    this.TakeOff(this.Now());
    if ArraySize(this.m_markers) == 0 && ArraySize(this.m_offIds) == 0 {
      this.m_lastTick = 0.0;
      return;
    }
    this.m_lastTick = this.Now();
    let game = this.GetGameInstance();
    let entities = GameInstance.GetDynamicEntitySystem();
    // The settings page's switch (Settings.reds), read as it changes.
    let shown = TandemSettings.Markers();
    for marker in this.m_markers {
      let body = entities.GetEntity(marker.puppet) as GameObject;
      let stage = TandemStreet.HeatStage(marker.player);
      let state = stage > 0 ? TandemStreet.HeatState(marker.player) : 0;
      if stage != marker.wanted || state != marker.wantedState {
        marker.wanted = stage;
        marker.wantedState = state;
        TandemNative.Log(s"marker: player \(marker.player) wanted \(stage) (state \(state)): \(stage > 0 ? "drawn in the police's colours" : "its own colour")");
      }
      if !shown {
        if marker.mappin.value != 0ul {
          this.Unregister(marker);
        }
      } else if IsDefined(body) && !marker.suppressed {
        let target: wref<GameObject> = body;
        let car: wref<VehicleObject>;
        let inCar = VehicleComponent.GetVehicle(game, marker.puppet, car) && IsDefined(car);
        if inCar {
          target = car;
        } else {
          // Riding along with no seat (Transit.reds): its body is hidden and
          // still; the marker goes on the car that carries it.
          let carrier = TandemMarkers.CarrierCar(game, marker.player);
          if IsDefined(carrier) {
            target = carrier;
            inCar = true;
          }
        }
        // The game drops a registration when its queue is full (a save
        // loading with many mods): asked again (core's PinLost, 1 to 16 s).
        if marker.mappin.value != 0ul && TandemStory.PinLost(IsDefined(GameInstance.GetMappinSystem(game).GetMappin(marker.mappin)), this.m_lastTick - marker.registeredAt, marker.dropped) {
          marker.dropped += 1;
          TandemNative.Log(s"marker: player \(marker.player)'s was dropped by the game: registered again (\(marker.dropped))");
          this.Unregister(marker);
        }
        if !EntityID.IsDefined(marker.attachedTo) || marker.attachedTo != target.GetEntityID() || !inCar && NotEquals(marker.low, TandemPartyHud.LyingNow(game, marker.player)) {
          this.Unregister(marker);
          this.Register(marker, target, inCar);
        }
      }
    }
    let tick = new TandemMarkersTick();
    tick.markers = this;
    tick.chain = chain;
    GameInstance.GetDelaySystem(game).DelayCallback(tick, 0.25, false);
  }

  // A marker taken back that the game has all the same (the request to take
  // it off dropped too, or its registration late): taken off again, else it
  // would stay with nobody to move it. As Objectives.reds does its pins.
  public func TakeOff(now: Float) -> Void {
    let mappins = GameInstance.GetMappinSystem(this.GetGameInstance());
    let i = ArraySize(this.m_offIds) - 1;
    while i >= 0 {
      if now - this.m_offAt[i] > 30.0 || now < this.m_offAt[i] {
        ArrayErase(this.m_offIds, i);
        ArrayErase(this.m_offAt, i);
      } else if now > this.m_offAt[i] && IsDefined(mappins.GetMappin(this.m_offIds[i])) {
        mappins.UnregisterMappin(this.m_offIds[i]);
      }
      i -= 1;
    }
  }

  private func Register(marker: ref<TandemMarker>, target: wref<GameObject>, inCar: Bool) -> Void {
    let data: MappinData;
    data.mappinType = TandemMarkers.Definition();
    data.variant = gamedataMappinVariant.CPO_RemotePlayerVariant;
    data.active = true;
    data.visibleThroughWalls = true;
    let slot = n"vehMappin";
    let offset = Vector3(0.0, 0.0, 0.0);
    if !inCar {
      // Above the head: the slot NPC markers use, when the body has it (V's
      // cutscene body may not), else 2 m above its feet (0.7 m lying).
      let transform: WorldTransform; // assigned on every path: read only when GetSlotTransform filled it
      let slots = target.GetUISlotComponent();
      if IsDefined(slots) && slots.GetSlotTransform(n"roleMappin", transform) {
        slot = n"roleMappin";
        marker.low = TandemPartyHud.LyingNow(this.GetGameInstance(), marker.player);
      } else {
        slot = n"";
        marker.low = TandemPartyHud.LyingNow(this.GetGameInstance(), marker.player);
        offset = Vector3(0.0, 0.0, marker.low ? 0.7 : 2.0);
      }
    }
    marker.mappin = GameInstance.GetMappinSystem(this.GetGameInstance()).RegisterMappinWithObject(data, target, slot, offset);
    marker.attachedTo = target.GetEntityID();
    marker.registeredAt = this.Now();
    marker.inCar = inCar;
    let place = inCar ? "their car" : "the puppet";
    let at = NameToString(slot);
    let registered = marker.mappin.value != 0ul;
    TandemNative.Log(s"marker: player \(marker.player) (\(marker.name)) on \(place), slot '\(at)', registered \(registered)");
  }

  private func Unregister(marker: ref<TandemMarker>) -> Void {
    if marker.mappin.value != 0ul {
      GameInstance.GetMappinSystem(this.GetGameInstance()).UnregisterMappin(marker.mappin);
      ArrayPush(this.m_offIds, marker.mappin);
      ArrayPush(this.m_offAt, this.Now());
    }
    let none: NewMappinID;
    let nobody = EntityID.FromHash(0ul);
    marker.mappin = none;
    marker.attachedTo = nobody;
  }

  public static func Definition() -> TweakDBID {
    return IsDefined(TweakDBInterface.GetMappinDefinitionRecord(t"Mappins.TandemPlayerMappin"))
      ? t"Mappins.TandemPlayerMappin" : t"Mappins.CPO_RemotePlayerMappinDefinition";
  }

  // (tools/game.sh cmd markers) every marker and where the mappin system has it.
  public func Report() -> Void {
    this.ReportDefinition();
    if ArraySize(this.m_markers) == 0 {
      TandemNative.Log("markers: none");
    }
    let mappins = GameInstance.GetMappinSystem(this.GetGameInstance());
    for marker in this.m_markers {
      if marker.mappin.value == 0ul {
        TandemNative.Log(s"markers: player \(marker.player) (\(marker.name)) waiting for the puppet");
      } else {
        let mappin = mappins.GetMappin(marker.mappin);
        if IsDefined(mappin) {
          let at = mappin.GetWorldPosition();
          let place = marker.inCar ? "their car" : "the puppet";
          TandemNative.Log(s"markers: player \(marker.player) (\(marker.name)) on \(place) at (\(at.X), \(at.Y), \(at.Z)), \(mappin.GetDistanceToPlayer()) m away, visible \(mappin.IsVisible())");
        } else {
          TandemNative.Log(s"markers: player \(marker.player) (\(marker.name)) registered, but the mappin system has no such mappin");
        }
      }
    }
  }

  private func ReportDefinition() -> Void {
    let id = TandemMarkers.Definition();
    let record = TweakDBInterface.GetMappinDefinitionRecord(id);
    if IsDefined(record) {
      TandemNative.Log(s"markers: definition \(TandemNames.Of(id)): in world \(record.ShowInWorld()), minimap \(record.ShowOnMinimap()), map \(record.ShowOnMap()), range \(record.VisibilityRange())");
    } else {
      TandemNative.Log(s"markers: no definition record \(TandemNames.Of(id))");
    }
  }

  private func Now() -> Float {
    return EngineTime.ToFloat(GameInstance.GetSimTime(this.GetGameInstance()));
  }
}

// ---- the game's UI, for our variant only ----

// In the world: the quest marker widget, with your car's profile.
@wrapMethod(WorldMappinsContainerController)
public func CreateMappinUIProfile(mappin: wref<IMappin>, mappinVariant: gamedataMappinVariant, customData: ref<MappinControllerCustomData>) -> MappinUIProfile {
  if TandemMarkers.IsTandem(mappinVariant) {
    return MappinUIProfile.Create(r"base\\gameplay\\gui\\widgets\\mappins\\quest\\default_mappin.inkwidget", t"MappinUISpawnProfile.Always", t"WorldMappinUIProfile.Vehicle");
  }
  return wrappedMethod(mappin, mappinVariant, customData);
}

// On the minimap: the point-of-interest widget, at any distance.
@wrapMethod(MinimapContainerController)
public func CreateMappinUIProfile(mappin: wref<IMappin>, mappinVariant: gamedataMappinVariant, customData: ref<MappinControllerCustomData>) -> MappinUIProfile {
  if TandemMarkers.IsTandem(mappinVariant) {
    return MappinUIProfile.Create(r"base\\gameplay\\gui\\widgets\\minimap\\minimap_poi_mappin.inkwidget", t"MappinUISpawnProfile.Always", t"MinimapMappinUIProfile.Default");
  }
  return wrappedMethod(mappin, mappinVariant, customData);
}

// Its colour on the minimap (the world's: QuestMappinController.OnUpdate).
@wrapMethod(MinimapPOIMappinController)
protected func Update() -> Void {
  wrappedMethod();
  let player = TandemMarkers.PlayerOf(this.GetMappin());
  if player != 0u {
    inkWidgetRef.SetTintColor(this.iconWidget, TandemMarkers.TintOf(player));
  }
}

// The icon, everywhere (world, minimap, world map).
@wrapMethod(MappinUIUtils)
public final static func MappinToTexturePart(mappinVariant: gamedataMappinVariant) -> CName {
  if TandemMarkers.IsOurs(mappinVariant) {
    return TandemMarkers.Icon();
  }
  if TandemComms.IsOurs(mappinVariant) {
    return n"dynamic_event"; // each kind's own: Comms.reds, UpdateIcon
  }
  return wrappedMethod(mappinVariant);
}

// The distance line of a world label that held a mark of ours, taken from the
// game for good. The engine writes it on every frame of its own, outside
// OnUpdate, and once we had written it the game showed its raw format there
// ("{0, number, 0}M", for as long as nobody moved: optics, 2026-12-23), so
// the game's reference to it is emptied (its writer then does nothing) and
// we write it for whatever mark the pooled controller holds next.
@addField(QuestMappinController)
private let m_tandemText: inkTextRef;
@addField(QuestMappinController)
private let m_tandemNoText: inkTextRef;
@addField(QuestMappinController)
private let m_tandemTaken: Bool;
// Its name was written last (TandemFits: no flicker at the limit).
@addField(QuestMappinController)
private let m_tandemNamed: Bool;

// (test, markers distance) when this label last logged what it holds.
@addField(QuestMappinController)
private let m_tandemProbedAt: Float;

@addMethod(QuestMappinController)
public func TandemTakeText() -> Void {
  if !this.m_tandemTaken && inkWidgetRef.IsValid(this.distanceText) {
    this.m_tandemText = this.distanceText;
    this.distanceText = this.m_tandemNoText;
    this.m_tandemTaken = true;
  }
}

// Whether the name fits before the distance where the mark is drawn: at a
// screen edge, where the game holds it, the distance alone as under its own
// quest marks (the party list and the colour say who).
@addMethod(QuestMappinController)
public func TandemFits(player: Uint32, name: String) -> Bool {
  let distance = TandemMarkers.LabelText(TandemMarkers.LabelDistance(player, this.GetDistanceToPlayer()));
  this.m_tandemNamed = TandemPartyHud.LabelNamed(GetGameInstance(), this.GetMappin().GetWorldPosition(), this.isCurrentlyClamped, TandemText.F("Marker-Distance", name, distance), this.m_tandemNamed);
  return this.m_tandemNamed;
}

// What the world label holds now: a player's (`player`), a ping's (a name
// alone), or another mark's on a controller of ours.
@addMethod(QuestMappinController)
public func TandemWrite(player: Uint32, name: String, withName: Bool) -> Void {
  let ownLine = inkWidgetRef.IsValid(this.displayName);
  // A player's or a ping's, its name written or left out (TandemFits).
  let ours = player != 0u || NotEquals(name, "");
  if ownLine {
    // The game's own name line: ours, or none, on a mark of ours.
    if withName {
      inkTextRef.SetText(this.displayName, name);
      inkWidgetRef.SetVisible(this.displayName, true);
    } else if ours {
      inkWidgetRef.SetVisible(this.displayName, false);
    }
  }
  if this.m_tandemTaken {
    // As the game writes it: metres, kilometres with one decimal from 1 km.
    // A player's: the one distance (TandemMarkers.DistanceTo), not the
    // mappin's to the body or car copy it hangs on.
    let distance = TandemMarkers.LabelText(TandemMarkers.LabelDistance(player, this.GetDistanceToPlayer()));
    inkTextRef.SetText(this.m_tandemText, withName && !ownLine ? TandemText.F("Marker-Distance", name, distance) : distance);
    inkWidgetRef.SetVisible(this.m_tandemText, ours || this.ShouldShowDistance());
  }
}

@addMethod(QuestMappinController)
public func TandemNoLabel() -> Void {
  if inkWidgetRef.IsValid(this.displayName) {
    inkWidgetRef.SetVisible(this.displayName, false);
  }
  if this.m_tandemTaken {
    inkWidgetRef.SetVisible(this.m_tandemText, false);
  }
}

// The world label: the player's name where the game writes a marker's name,
// else before the distance.
@wrapMethod(QuestMappinController)
protected cb func OnUpdate() -> Bool {
  // By its variant: on its first update the marker's id is not kept yet
  // (Register), and no player is found for it.
  let mappin = this.GetMappin();
  let ours = IsDefined(mappin) && TandemMarkers.IsTandem(mappin.GetVariant());
  if ours {
    this.TandemTakeText();
  }
  let result = wrappedMethod();
  let name = TandemMarkers.NameOf(mappin);
  let player = TandemMarkers.PlayerOf(mappin);
  if player != 0u {
    // A player's marker in their colour (a ping's is its sender's: Comms.reds,
    // UpdateIcon; tinting it here made it white).
    inkWidgetRef.SetTintColor(this.iconWidget, TandemMarkers.TintOf(player));
  }
  // One name over a player: none with nameplates = off, the nameplate's
  // where it shows (PartyHud.reds), else the marker's. Pings keep theirs.
  let withName = NotEquals(name, "") && !(player != 0u && (TandemSettings.NameplateMode() == 2 || TandemPartyHud.PlateShown(GetGameInstance(), player)));
  // Held at the screen's edge while the party list says where they are: the
  // icon alone (its label sat on the list).
  if player != 0u && this.isCurrentlyClamped && TandemPartyHud.EntrySaysWhere(GetGameInstance(), player) {
    // (Written all the same: `markers distance` reads it.)
    this.TandemWrite(player, name, false);
    this.TandemNoLabel();
  } else {
    this.TandemWrite(player, name, withName && this.TandemFits(player, name));
  }
  if ours || this.m_tandemTaken {
    // The engine updates a mark only when it changed: ours each frame, so
    // that it follows the nameplate and the distance of two Vs standing
    // still (vanilla asks the same from its own OnUpdate).
    this.RequestForcedUpdate();
  }
  // (test, markers distance) what the label holds, once a second while asked.
  if player != 0u && this.m_tandemTaken && TandemMarkers.Probing(GetGameInstance()) {
    let now = EngineTime.ToFloat(GameInstance.GetSimTime(GetGameInstance()));
    if now - this.m_tandemProbedAt >= 1.0 || now < this.m_tandemProbedAt {
      this.m_tandemProbedAt = now;
      let held = inkTextRef.GetText(this.m_tandemText);
      let parsed = TandemMarkers.ParseMetres(held);
      let truth = TandemMarkers.DistanceTo(GetGameInstance(), player);
      TandemNative.Log(s"markers distance: player \(player)'s world label \"\(held)\" = \(FloatToStringPrec(parsed, 0)) m \(inkWidgetRef.IsVisible(this.m_tandemText) ? "shown" : "hidden"), true \(FloatToStringPrec(truth, 1)) m, the mappin's own \(FloatToStringPrec(this.GetDistanceToPlayer(), 1)) m: \(TandemMarkers.Verdict(parsed, truth))");
    }
  }
  return result;
}

// A partner's marker is not drawn while its nameplate has its icon, name and
// distance, nor on the face of one near (TandemPartyHud, core's MarkerHidden).
@wrapMethod(QuestMappinController)
private func UpdateVisibility() -> Void {
  wrappedMethod();
  let player = TandemMarkers.PlayerOf(this.GetMappin());
  if player != 0u && (TandemPartyHud.MarkerOff(GetGameInstance(), player) || this.isCurrentlyClamped && TandemPartyHud.ListInTheWay(GetGameInstance(), player, this.GetMappin().GetWorldPosition())) {
    this.SetRootVisible(false);
  }
}

// On the world map: shown whatever the zoom and filters (no map filter
// group knows the variant).
@wrapMethod(BaseWorldMapMappinController)
private final func GetDesiredOpacityAndInteractivity(out opacity: Float, out interactive: Bool) {
  wrappedMethod(opacity, interactive);
  let mappin = this.GetMappin();
  if IsDefined(mappin) && TandemMarkers.IsTandem(mappin.GetVariant()) {
    opacity = 1.0;
    interactive = true;
  }
}

// The world map tooltip: the player's name.
@wrapMethod(WorldMapMenuGameController)
private final func UpdateTooltip(tooltipType: WorldMapTooltipType, controller: wref<BaseWorldMapMappinController>) {
  wrappedMethod(tooltipType, controller);
  if IsDefined(controller) {
    let mappin = controller.GetMappin();
    let name = TandemMarkers.NameOf(mappin);
    if NotEquals(name, "") && IsDefined(this.m_tooltipController) {
      let description = TandemComms.DescriptionOf(mappin);
      let wanted = TandemMarkers.WantedText(TandemMarkers.PlayerOf(mappin));
      if StrLen(description) == 0 {
        description = StrLen(wanted) > 0 ? wanted : TandemText.Get("Marker-Description");
      }
      this.m_tooltipController.TandemTitle(name, description);
    }
  }
}

@addMethod(WorldMapTooltipContainer)
public final func TandemTitle(title: String, description: String) -> Void {
  let tooltip = this.m_defaultTooltipController as WorldMapTooltipController;
  if IsDefined(tooltip) {
    tooltip.TandemTitle(title, description);
  }
}

@addMethod(WorldMapTooltipController)
public final func TandemTitle(title: String, description: String) -> Void {
  inkTextRef.SetText(this.m_titleText, title);
  inkTextRef.SetText(this.m_descText, description);
}
