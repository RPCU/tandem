// Through a partner's optics (docs/architecture/remote-views.md, "Through a
// partner's optics"; engine facts: docs/research/engine/devices.md §13.414;
// the rules: core tandem/optics.hpp through OpticsNatives.reds): a linked V
// looks through another player's eyes, a remote view of its own, and scans
// and quickhacks what it sees there with its own deck.
//
// - Watcher: the phone's "See through NAME's optics" (PhoneContacts.reds,
//   action 5) or `optics look NAME`. Our V stays where it stood, held as
//   the camera takeover holds it (TakeOverControlSystem: NoMovement and
//   NoCameraControl, its third-person body shown, the audio listener on the
//   camera); a camera body of ours (Spectate.reds' simple_free_camera)
//   follows the partner's streamed view, a little ahead of its eyes, its
//   puppet's head hidden; our own look on it and the frame: Gaze.reds. Our Activity says it (RemoteView.reds sort 5):
//   the host links us where the view is (regions.md), the time bubble
//   centres there (Time.reds), the partners' party HUD says it. The look
//   ends with its key (TandemLeaveKey), a rule's no (the link, the distance, our V
//   down, in a car or a scene, the partner elsewhere or silent), the
//   session.
// - Watched: while someone looks through ours (their activities), our game
//   sends the active camera every frame (never in a private scene nor from
//   another world: optics::Shares) and says who watches.
// - Quickhacks: our scanner and quickhacks are our game's own, against the
//   proxies our game shows (Hacks.reds sends their effects to each NPC's
//   owner, costs and cooldowns our deck's). Whether the targeting system
//   aims from the view or from our V's eyes is measured each second while
//   looking (CheckAim: optics own eyes when it is our V's).
//
// tools/game.sh cmd optics look [NAME] | optics off | optics report |
// optics turn YAW PITCH | optics hack [RECORD] (what the look-at finds).

public class TandemOptics {
  private let m_game: GameInstance;
  private let m_system: wref<TandemSystem>;
  // Whose optics we look through (0: none), since when (real time), where
  // the view is, our own look on it and the frame that says whose it is.
  private let m_target: Uint32;
  private let m_since: Float;
  private let m_place: Vector4;
  private let m_gaze: ref<TandemGaze>;
  // What we did to our V and the partner's puppet (undone on leaving).
  private let m_held: Bool;
  private let m_listening: Bool;
  private let m_headHidden: Bool;
  // The head parts hidden at the last check (KeepHeadHidden).
  private let m_headParts: array<ref<IVisualComponent>>;
  // The partner's puppet, left out of what the look finds while the picture
  // is its eyes' (none: nobody left out). The hooks read it.
  private let m_body: EntityID;
  // The vehicle that partner sits in, left out the same way: the glass and the
  // dashboard round its eyes hid the street behind them from our scanner.
  private let m_theirRide: EntityID;
  // The camera body asked for, live (the picture is its), its fault said.
  private let m_camera: EntityID;
  private let m_cameraAsked: Bool;
  private let m_cameraLive: Bool;
  private let m_cameraLogged: Bool;
  // The leave key: pressed while looking, released (OnAction notes it, the
  // tick acts).
  private let m_leaveArmed: Bool;
  private let m_leaveHeld: Bool;
  // The scanner or the quickhack panel is up, as of the last frame: the leave
  // key is theirs (F opens the panel and runs the hack, a pad's X too).
  private let m_keyTheirs: Bool;
  private let m_leaveAsked: Bool;
  // When the rules were last asked (4 a second), the aim last measured
  // (CheckAim: once a second), what it followed, twice in a row.
  private let m_checkedAt: Float;
  private let m_aimedAt: Float;
  private let m_follows: Int32;
  private let m_ownTwice: Int32;
  private let m_ownEyes: Bool;
  // (test) What the look last found through the view, and when (real time):
  // `optics hack` asks for it.
  private let m_seen: EntityID;
  private let m_seenAt: Float;
  // Watched: who looked through ours at the last tick; views sent.
  private let m_watchers: array<Uint32>;
  private let m_sent: Int32;

  public func Start(game: GameInstance, system: ref<TandemSystem>) -> Void {
    this.m_game = game;
    this.m_system = system;
    this.m_gaze = TandemGaze.New(game);
    TandemGazeFrame.Sweep();
    this.m_place = Vector4(0.0, 0.0, 0.0, 0.0);
  }

  public func Stop() -> Void {
    this.Leave("");
    ArrayClear(this.m_watchers);
  }

  public static func Of(game: GameInstance) -> ref<TandemOptics> {
    let system = GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemSystem") as TandemSystem;
    return IsDefined(system) ? system.Optics() : null;
  }

  // Our V is held where it stands (no save meanwhile: TandemSystem.HoldsOurV).
  public func Holds() -> Bool {
    return this.m_held;
  }

  // Whose optics our V looks through (0: none). Read only: RemoteView.reds
  // asks it from the takeover's hook too.
  public static func Looking(game: GameInstance) -> Uint32 {
    let optics = TandemOptics.Of(game);
    return IsDefined(optics) ? optics.m_target : 0u;
  }

  // Where the view is (W 0: none yet).
  public static func ViewPlace(game: GameInstance) -> Vector4 {
    let optics = TandemOptics.Of(game);
    return IsDefined(optics) ? optics.m_place : Vector4(0.0, 0.0, 0.0, 0.0);
  }

  // The body or the vehicle left out that `scanner` (the scanner's own word) or
  // `target` (what is chosen) is; else the body.
  public static func LeftOut(game: GameInstance, scanner: EntityID, target: EntityID) -> EntityID {
    let optics = TandemOptics.Of(game);
    if !IsDefined(optics) {
      return EntityID.FromHash(0ul);
    }
    let theirs = EntityID.IsDefined(optics.m_theirRide) && (scanner == optics.m_theirRide || target == optics.m_theirRide);
    return theirs ? optics.m_theirRide : optics.m_body;
  }

  // The vehicle the partner whose eyes we look from sits in (none: on foot, or
  // our own eyes): no quickhack target of ours, as our own ride is none.
  public static func TheirRide(game: GameInstance) -> EntityID {
    let optics = TandemOptics.Of(game);
    return IsDefined(optics) ? optics.m_theirRide : EntityID.FromHash(0ul);
  }

  // The world goes, a save loaded mid-look too (Stop does not run then): the
  // hold and the camera go with it, the audio listener is the game's, not the
  // world's (whether a load resets it is not measured): given back.
  public func WorldGoes() -> Void {
    this.m_gaze.End();
    if this.m_held {
      GameInstance.GetAudioSystem(this.m_game).SetBDCameraListenerOverride(false);
    }
  }

  // test reset: our own eyes, at once.
  public static func LeaveForReset(game: GameInstance) -> Void {
    let optics = TandemOptics.Of(game);
    if IsDefined(optics) {
      optics.Leave("");
    }
  }

  public func NameOf(player: Uint32) -> String {
    let name = TandemNative.PlayerName(player);
    return StrLen(name) > 0 ? name : TandemText.Unnamed(player);
  }

  // ---- the watcher ----

  // What the rules read of both Vs, asked as a look begins (`begin`) or
  // goes on: 0 yes, else why not (optics::Why).
  // script logic: gathers the game's answers into the rule's values; the
  // rule is core's (optics::MayLook, KeepLooking).
  private func RulesSay(player: Uint32, begin: Bool) -> Int32 {
    let v = GetPlayer(this.m_game);
    let system = this.m_system;
    if !IsDefined(v) || !IsDefined(system) {
      return 1;
    }
    let puppet = system.PuppetOf(player);
    // Its body made anew under a look (a stuck seat, another look) is not here
    // for a moment: it is still a player of ours, and its view still comes.
    let players = system.PuppetPlayers();
    let session = system.InSession() && (IsDefined(puppet) || !begin && ArrayContains(players, player));
    let linked = TandemCommsNative.LinkState(player) == 3;
    let elsewhere = TandemElsewhere.IsElsewhere(this.m_game, player);
    let theyLook = TandemOpticsRules.TargetOf(player) != 0u;
    // Where its V is (TandemMarkers.PlaceOf: the drawn view, else its
    // puppet; a puppet the engine places has no drawn view: Optics-Far at
    // 2 m, optics-hack 2026-12-20).
    let at = TandemMarkers.PlaceOf(this.m_game, player);
    let distance = at.W < 0.5 ? -1.0 : Vector4.Distance(at, v.GetWorldPosition());
    let revive = system.Revive();
    let down = IsDefined(revive) && revive.IsDown();
    let mounted = VehicleComponent.IsMountedToVehicle(this.m_game, v);
    let psm = v.GetPlayerStateMachineBlackboard();
    let tier = IsDefined(psm) ? psm.GetInt(GetAllBlackboardDefs().PlayerStateMachine.HighLevel) : 0;
    let scene = (tier >= 2 && tier <= 5) || TandemElsewhere.Inside(this.m_game);
    let ours = TandemRemoteView.Ours(this.m_game);
    let remote = ours.on && ours.sort != 5;
    let view = TandemOpticsRules.View(player);
    // Since this look began, or its last view if that is later: a second look at
    // the same partner is not ended by the last view of the first.
    let looked = TandemClock.Real(this.m_game) - this.m_since;
    let silent = view.age < 0.0 ? looked : MinF(view.age, looked);
    if begin {
      return TandemOpticsRules.MayLook(session, linked, elsewhere, theyLook, distance, down, mounted, scene, remote, 0.0);
    }
    return TandemOpticsRules.KeepLooking(session, linked, elsewhere, theyLook, distance, down, mounted, scene, remote, silent);
  }

  // Look through `player`'s optics (the phone's row, the command): told why
  // not when a rule says no.
  public func Look(player: Uint32) -> Bool {
    if player == 0u || player == this.m_target {
      return false;
    }
    let why = this.RulesSay(player, true);
    if why != 0 {
      TandemText.Notice(this.m_game, TandemOpticsRules.KeyOf(why), this.NameOf(player));
      TandemNative.Log(s"optics: no look through \(this.NameOf(player))'s optics: \(TandemOpticsRules.KeyOf(why))");
      return false;
    }
    if this.m_target != 0u {
      this.Leave("");
    }
    let v = GetPlayer(this.m_game);
    // Said first: our hold below is our remote view's (RemoteView.reds
    // IsOwnRestriction reads it), never a scene's.
    this.m_target = player;
    this.m_since = TandemClock.Real(this.m_game);
    this.m_checkedAt = this.m_since;
    this.m_aimedAt = this.m_since;
    this.m_follows = -1;
    this.m_ownTwice = 0;
    this.m_seen = EntityID.FromHash(0ul);
    this.m_seenAt = 0.0;
    this.m_leaveAsked = false;
    this.m_leaveArmed = false;
    this.m_leaveHeld = false;
    this.m_place = TandemMarkers.PlaceOf(this.m_game, player);
    // As the takeover holds V (TakeOverControlSystem.RegisterSystemOnInput,
    // EnablePlayerTPPRepresenation; §13.414): still, its camera not its own,
    // its third-person body drawn, the audio listener on the camera.
    StatusEffectHelper.ApplyStatusEffect(v, t"GameplayRestriction.NoMovement");
    StatusEffectHelper.ApplyStatusEffect(v, t"GameplayRestriction.NoCameraControl");
    v.QueueEvent(new ActivateTPPRepresentationEvent());
    GameInstance.GetAudioSystem(this.m_game).SetBDCameraListenerOverride(true);
    this.m_held = true;
    if !this.m_listening {
      this.m_listening = true;
      TandemLeaveKey.Listen(v, this, true);
    }
    TandemText.Hint(this.m_game, n"TandemOptics", TandemOfferKey.Name(), true, TandemText.Get("Optics-Leave"), inkInputHintHoldIndicationType.Press);
    TandemNative.Log(s"optics: looking through \(this.NameOf(player))'s optics (player \(player)), our V held where it stands");
    return true;
  }

  // Our own eyes again (`key`: the notice that says why; empty: none).
  public func Leave(key: String) -> Void {
    if this.m_target == 0u {
      return;
    }
    let target = this.m_target;
    this.m_target = 0u;
    this.m_place = Vector4(0.0, 0.0, 0.0, 0.0);
    this.m_seen = EntityID.FromHash(0ul);
    this.m_seenAt = 0.0;
    this.ReleaseCamera();
    this.LeaveOutBoth(EntityID.FromHash(0ul), EntityID.FromHash(0ul));
    this.ShowHead(target);
    let v = GetPlayer(this.m_game);
    if IsDefined(v) && this.m_listening {
      TandemLeaveKey.Listen(v, this, false);
    }
    this.m_listening = false;
    TandemText.Hint(this.m_game, n"TandemOptics", TandemOfferKey.Name(), false, "", inkInputHintHoldIndicationType.Press);
    if IsDefined(v) && this.m_held {
      StatusEffectHelper.RemoveStatusEffect(v, t"GameplayRestriction.NoMovement");
      StatusEffectHelper.RemoveStatusEffect(v, t"GameplayRestriction.NoCameraControl");
      // (The takeover keeps V's third-person body in a car's third-person
      // camera: our look never begins in a car.)
      v.QueueEvent(new DeactivateTPPRepresentationEvent());
      GameInstance.GetAudioSystem(this.m_game).SetBDCameraListenerOverride(false);
    }
    this.m_held = false;
    if this.m_ownEyes {
      this.m_ownEyes = false;
      TandemDegraded.Over("optics own eyes");
    }
    if StrLen(key) > 0 {
      TandemText.Notice(this.m_game, key, this.NameOf(target));
    }
    TandemNative.Log(s"optics: our own eyes again (\(StrLen(key) > 0 ? key : "left")), \(this.m_sent) view(s) of ours sent meanwhile");
  }

  // The leave key: only noted here, done on the tick.
  // script logic: whose the key is; the rules are TandemLeaveKey's.
  // job thread safe: writes fields of its own; Tick acts on them.
  protected cb func OnAction(action: ListenerAction, consumer: ListenerActionConsumer) -> Bool {
    if this.m_target == 0u {
      return false;
    }
    let name = ListenerAction.GetName(action);
    if Equals(name, n"Choice1") || Equals(name, TandemOfferKey.Name()) {
      let step = TandemLeaveKey.Step(this.m_game, action, this.m_leaveArmed, this.m_leaveHeld, this.m_since);
      // (F is the scanned device's while its prompt is up: the phone key is not.)
      let theirs = this.m_keyTheirs && Equals(name, n"Choice1");
      if step == 1 {
        this.m_leaveArmed = !theirs;
      } else if step == 2 && !theirs {
        this.m_leaveArmed = false;
        this.m_leaveAsked = true;
      } else if step > 2 {
        this.m_leaveHeld = step == 3;
      }
    }
    return false;
  }

  // Each frame while looking: the rules 4 times a second, the picture.
  private func Watch(now: Float) -> Void {
    this.m_keyTheirs = TandemGaze.Scans(GetPlayer(this.m_game));
    if this.m_leaveAsked {
      this.m_leaveAsked = false;
      TandemNative.Log("optics: the player leaves the view");
      this.Leave("Optics-Left");
      return;
    }
    if now - this.m_checkedAt >= 0.25 {
      this.m_checkedAt = now;
      let why = this.RulesSay(this.m_target, false);
      if why != 0 {
        this.Leave(TandemOpticsRules.KeyOf(why));
        return;
      }
      if this.m_headHidden {
        this.KeepHeadHidden();
      }
    }
    this.Frame();
    if this.m_cameraLive {
      this.LeaveOutTheirs();
      this.See(now);
    }
    if this.m_cameraLive && now - this.m_aimedAt >= 1.0 {
      this.m_aimedAt = now;
      this.CheckAim();
    }
  }

  // The partner's puppet as it is now (made anew, gone), and the vehicle it
  // sits in (got in, got out), out of the look.
  private func LeaveOutTheirs() -> Void {
    let none = EntityID.FromHash(0ul);
    let puppet = IsDefined(this.m_system) ? this.m_system.PuppetOf(this.m_target) : null;
    let ride: wref<VehicleObject>;
    let seated = IsDefined(puppet) && VehicleComponent.GetVehicle(this.m_game, puppet, ride) && IsDefined(ride);
    this.LeaveOutBoth(IsDefined(puppet) ? puppet.GetEntityID() : none, seated ? ride.GetEntityID() : none);
  }

  // What the look passes through (none: nothing), as the game leaves a camera's
  // own body out while V looks through it (Device.TakeControlOverCamera;
  // §13.414) and a driver's car out of the driver's look. Our V's look alone;
  // its shots' collision, everyone's, stays. SeatHacks.reds keeps the scanner's
  // word off both too.
  private func LeaveOutBoth(body: EntityID, ride: EntityID) -> Void {
    if body == this.m_body && ride == this.m_theirRide {
      return;
    }
    let v = GetPlayer(this.m_game);
    if body != this.m_body {
      this.Swap(v, this.m_body, body);
      this.m_body = body;
      TandemNative.Log(EntityID.IsDefined(body) ? s"optics: the look passes through the partner's body \(EntityID.ToDebugStringDecimal(body))" : "optics: the look finds every body again");
    }
    if ride != this.m_theirRide {
      this.Swap(v, this.m_theirRide, ride);
      this.m_theirRide = ride;
      TandemNative.Log(EntityID.IsDefined(ride) ? s"optics: the look passes through the partner's vehicle \(EntityID.ToDebugStringDecimal(ride))" : "optics: the partner is in no vehicle the look passes through");
    }
    let hud = IsDefined(v) ? v.GetHudManager() : null;
    if IsDefined(hud) {
      hud.TandemLookAgain();
    }
  }

  private func Swap(v: ref<PlayerPuppet>, was: EntityID, now: EntityID) -> Void {
    let targeting = GameInstance.GetTargetingSystem(this.m_game);
    if !IsDefined(v) || !IsDefined(targeting) {
      return;
    }
    if EntityID.IsDefined(was) {
      targeting.RemoveIgnoredLookAtEntity(v, was);
    }
    if EntityID.IsDefined(now) {
      targeting.AddIgnoredLookAtEntity(v, now);
    }
  }

  // What the look finds through the view, for `optics hack`.
  private func See(now: Float) -> Void {
    let v = GetPlayer(this.m_game);
    let hud = IsDefined(v) ? v.GetHudManager() : null;
    if IsDefined(hud) {
      hud.TandemLookPast(this.m_body);
      hud.TandemLookPast(this.m_theirRide);
      let seen = hud.TandemLookedAt();
      if EntityID.IsDefined(seen) && seen != this.m_body && seen != this.m_theirRide {
        this.m_seen = seen;
        this.m_seenAt = now;
      }
    }
  }

  // The partner's view on our camera body (Spectate.reds GuestFrame's way).
  private func Frame() -> Void {
    let view = TandemOpticsRules.View(this.m_target);
    // None yet, or a gap: the last picture stays (the rules end a long one).
    // Nor one of a look before (the plugin draws on it for a second): our own
    // eyes until a view of this one came.
    if !view.on || view.age > TandemClock.Real(this.m_game) - this.m_since {
      return;
    }
    // 0.3 m before their eyes: their puppet's head and hit shapes behind it,
    // never the look's first hit.
    let ride = GameInstance.FindEntityByID(this.m_game, this.m_theirRide) as GameObject;
    let eye = this.m_gaze.Step(Vector4(view.x, view.y, view.z, 1.0), Quaternion(view.i, view.j, view.k, view.r), ride, true, 0.3);
    let position = Vector4(eye.x, eye.y, eye.z, 1.0);
    let orientation = Quaternion(eye.i, eye.j, eye.k, eye.r);
    this.m_place = Vector4(view.x, view.y, view.z, 1.0);
    if !this.m_cameraAsked {
      let spec = new DynamicEntitySpec();
      spec.templatePath = r"base\\entities\\cameras\\simple_free_camera.ent";
      spec.position = position;
      spec.orientation = orientation;
      spec.alwaysSpawned = true;
      spec.persistState = false;
      spec.persistSpawn = false;
      spec.spawnInView = true;
      spec.active = true;
      ArrayPush(spec.tags, n"Tandem.Optics");
      this.m_camera = TandemEntities.Create(spec);
      this.m_cameraAsked = true;
      this.m_cameraLogged = false;
      TandemNative.Log("optics: a camera for the partner's view asked for");
      return;
    }
    let body = GameInstance.FindEntityByID(this.m_game, this.m_camera);
    if !IsDefined(body) {
      return;
    }
    let lens = body.FindComponentByType(n"gameCameraComponent") as CameraComponent;
    if !IsDefined(lens) {
      if !this.m_cameraLogged {
        this.m_cameraLogged = true;
        TandemNative.Log("optics: the camera body has no camera component: our own eyes");
        TandemDegraded.Fallback("scene camera missing", "the optics camera body has no camera component: our own eyes");
        this.Leave("Optics-Silent");
      }
      return;
    }
    let object = body as GameObject;
    if IsDefined(object) {
      GameInstance.GetTeleportationFacility(this.m_game).Teleport(object, position, Quaternion.ToEulerAngles(orientation));
    } else {
      let placed: WorldTransform; // assigned on every path
      WorldTransform.SetPosition(placed, position);
      WorldTransform.SetOrientation(placed, orientation);
      body.SetWorldTransform(placed);
    }
    lens.SetFOV(view.fov);
    if !this.m_cameraLive {
      this.m_cameraLive = true;
      // (shouldOverrideAudioListeners: the listener follows, as Spectate's.)
      lens.Activate(0.0, true);
      TandemSoundMix.OwnEars(GameInstance.GetAudioSystem(this.m_game));
      TandemNative.Log(s"optics: watching through the partner's camera (fov \(view.fov))");
      this.m_gaze.Begin(this.NameOf(this.m_target), n"TandemOptics", "Optics-Leave");
    }
    if !this.m_headHidden && IsDefined(this.m_system) {
      this.m_headHidden = true;
      this.KeepHeadHidden();
    }
  }

  // The partner's puppet's head, out of the picture: again 4 times a second
  // while we look, for what came since (a look, clothes, a body built anew).
  // Said when what is hidden changes, with what still shows.
  private func KeepHeadHidden() -> Void {
    let puppet = this.m_system.PuppetOf(this.m_target);
    let parts = TandemSpectate.HeadParts(this.m_game, puppet);
    let news = ArraySize(parts) != ArraySize(this.m_headParts);
    for part in parts {
      part.TemporaryHide(true);
      news = news || !ArrayContains(this.m_headParts, part);
    }
    this.m_headParts = parts;
    if news {
      TandemNative.Log(s"optics: the partner's puppet's head hidden (\(ArraySize(parts)) parts), \(this.HeadShown())");
    }
  }

  // "still shown 0", or how many head parts of the partner's puppet the view
  // still draws and their names.
  private func HeadShown() -> String {
    let shown = TandemSpectate.StillShown(this.m_system.PuppetOf(this.m_target), this.m_headParts);
    let names = "";
    for name in shown {
      names += s" \(name)";
    }
    return s"still shown \(ArraySize(shown))\(names)";
  }

  public func Gaze() -> ref<TandemGaze> {
    return this.m_gaze;
  }

  // (test) `test query optics head`: "hidden N still shown M: names" of the
  // partner we look through ("none": we look through nobody's eyes).
  public func QueryHead() -> String {
    if !this.m_headHidden || !IsDefined(this.m_system) || !IsDefined(this.m_system.PuppetOf(this.m_target)) {
      return "none";
    }
    return s"hidden \(ArraySize(this.m_headParts)) \(this.HeadShown())";
  }

  // (test) `test query optics eyes`: how far the picture is from the head of the
  // partner's puppet as drawn, the eyes' lead included (0.3 m), and whether it
  // sits: "0.31 m on foot"; "none": no picture.
  public func QueryEyes() -> String {
    let body = GameInstance.FindEntityByID(this.m_game, this.m_camera);
    let puppet = IsDefined(this.m_system) ? this.m_system.PuppetOf(this.m_target) : null;
    if !this.m_cameraLive || !IsDefined(body) || !IsDefined(puppet) {
      return "none";
    }
    let head = TandemOptics.HeadOf(puppet);
    return s"\(FloatToStringPrec(Vector4.Distance(body.GetWorldPosition(), head), 2)) m \(EntityID.IsDefined(this.m_theirRide) ? "seated" : "on foot")";
  }

  private static func HeadOf(puppet: ref<GameObject>) -> Vector4 {
    let head: WorldTransform; // assigned on every path: read only once the slot filled it
    let body = puppet as ScriptedPuppet;
    let slots = IsDefined(body) ? body.GetSlotComponent() : null;
    if IsDefined(slots) && slots.GetSlotTransform(n"Head", head) {
      return WorldPosition.ToVector4(WorldTransform.GetWorldPosition(head));
    }
    let at = puppet.GetWorldPosition();
    at.Z += 1.65;
    return at;
  }

  private func ShowHead(player: Uint32) -> Void {
    if this.m_headHidden {
      this.m_headHidden = false;
      ArrayClear(this.m_headParts);
      // A puppet hidden whole for a reason of its own keeps its meshes
      // hidden (PuppetVisibility.reds): that reason shows them again.
      if IsDefined(this.m_system) && !TandemVisibility.IsHidden(this.m_game, player) {
        TandemSpectate.HideHeadOf(this.m_game, this.m_system.PuppetOf(player), false);
      }
    }
  }

  private func ReleaseCamera() -> Void {
    this.m_gaze.End();
    if this.m_cameraLive {
      this.m_cameraLive = false;
      let body = GameInstance.FindEntityByID(this.m_game, this.m_camera);
      let lens = IsDefined(body) ? body.FindComponentByType(n"gameCameraComponent") as CameraComponent : null;
      if IsDefined(lens) {
        lens.Deactivate(0.0, true);
      }
    }
    if this.m_cameraAsked {
      this.m_cameraAsked = false;
      TandemEntities.Delete(this.m_camera);
    }
  }

  // Where the targeting system's look-at lies (§13.414: no script moves it
  // in a takeover, the engine casts it): along the view's ray, the scanner
  // and quickhacks reach what the view shows; along our own V's eyes', they
  // do not (optics own eyes, said after twice in a row, over once it is the
  // view's).
  private func CheckAim() -> Void {
    let v = GetPlayer(this.m_game);
    let body = GameInstance.FindEntityByID(this.m_game, this.m_camera);
    if !IsDefined(v) || !IsDefined(body) {
      return;
    }
    let targeting = GameInstance.GetTargetingSystem(this.m_game);
    let target = targeting.GetLookAtObject(v, false, false);
    let lookAt = targeting.GetLookAtPosition(v, false, false);
    let own = v.GetWorldPosition();
    own.Z += 1.65;
    let follows = TandemOpticsRules.Follows(IsDefined(target), lookAt, body.GetWorldPosition(), body.GetWorldForward(), own, v.GetWorldForward());
    this.m_ownTwice = follows == 2 ? this.m_ownTwice + 1 : 0;
    if follows != this.m_follows {
      this.m_follows = follows;
      let whose = IsDefined(target) && target.GetEntityID() == this.m_body ? "the partner's own body, " : "";
      let what = IsDefined(target) ? s" (\(whose)\(NameToString(target.GetClassName())), \(Vector4.Distance(target.GetWorldPosition(), body.GetWorldPosition())) m from it)" : "";
      TandemNative.Log(s"optics: the look-at follows \(TandemOptics.FollowsName(follows))\(what)");
    }
    if this.m_ownTwice >= 2 && !this.m_ownEyes {
      this.m_ownEyes = true;
      TandemDegraded.State("optics own eyes", "the targeting look-at lies on our own V's eyes' ray, not the optics view's");
    } else if follows == 1 && this.m_ownEyes {
      this.m_ownEyes = false;
      TandemDegraded.Over("optics own eyes");
    }
  }

  public static func FollowsName(follows: Int32) -> String {
    switch follows {
      case 0:
        return "nothing";
      case 1:
        return "the optics view";
      case 2:
        return "our own V's eyes";
      default:
        return "neither ray";
    }
  }

  // A hack of a car's with a range of its own.
  public static func IsCarHack(hack: ref<ScriptableDeviceAction>) -> Bool {
    return IsDefined(hack as VehicleOverrideForceBrakes) || IsDefined(hack as VehicleOverrideExplode) || IsDefined(hack as VehicleOverrideAccelerate) || IsDefined(hack as ToggleTakeOverControl);
  }

  // ---- the watched ----

  // Each frame: our view for those looking through ours; who they are, said.
  private func Share(you: Uint32) -> Void {
    let watchers = TandemOpticsRules.Watchers();
    for player in watchers {
      if !ArrayContains(this.m_watchers, player) {
        TandemText.Notice(this.m_game, "Optics-Watched", this.NameOf(player));
        TandemNative.Log(s"optics: player \(player) looks through our optics");
      }
    }
    for player in this.m_watchers {
      if !ArrayContains(watchers, player) {
        TandemText.Notice(this.m_game, "Optics-WatchEnded", this.NameOf(player));
        TandemNative.Log(s"optics: player \(player) no longer looks through our optics");
      }
    }
    this.m_watchers = watchers;
    if ArraySize(watchers) == 0 || you == 0u {
      return;
    }
    let cameras = GameInstance.GetCameraSystem(this.m_game);
    let transform: Transform; // assigned on every path
    if IsDefined(cameras) && cameras.GetActiveCameraWorldTransform(transform) {
      let at = Transform.GetPosition(transform);
      let q = Transform.GetOrientation(transform);
      let elsewhere = TandemElsewhere.Inside(this.m_game) || TandemElsewhere.AwayFromBody(this.m_game);
      if TandemOpticsRules.Submit(at.X, at.Y, at.Z, q.i, q.j, q.k, q.r, cameras.GetActiveCameraFOV(), elsewhere) {
        this.m_sent += 1;
      }
    }
  }

  // ---- every tick (System.reds, each frame while playing) ----

  public func Tick(now: Float, you: Uint32) -> Void {
    this.Share(you);
    if this.m_target != 0u {
      this.Watch(TandemClock.Real(this.m_game));
    }
  }

  // ---- tools/game.sh cmd optics ... (the scenarios) ----

  public func Command(command: String) -> Void {
    if Equals(command, "optics off") {
      this.Leave("Optics-Left");
    } else if Equals(command, "optics report") {
      this.Report();
    } else if StrBeginsWith(command, "optics turn ") {
      this.m_gaze.Turn(StrAfterFirst(command, "optics turn "));
    } else if StrBeginsWith(command, "optics hack") {
      this.HackLookAt(StrLen(command) > 12 ? StrAfterFirst(command, "optics hack ") : "QuickHack.OverheatLvl1Hack");
    } else if StrBeginsWith(command, "optics look") {
      let name = StrLen(command) > 12 ? StrAfterFirst(command, "optics look ") : "";
      let player = this.PlayerNamed(name);
      if player == 0u {
        TandemNative.Log(s"optics: no player named \(name)");
      } else {
        TandemNative.Log(s"optics: look through \(this.NameOf(player))'s optics: \(this.Look(player))");
      }
    } else {
      TandemNative.Log("optics: look [NAME] | off | report | turn YAW PITCH | hack [RECORD]");
    }
  }

  // (test) What the targeting look-at finds, quickhacked as the quickhack
  // menu runs one from our V (Hacks.reds TandemHacksTest: cost, upload,
  // effect; a proxy's goes to its owner). Between two hits of the look, what
  // it found last, as long as the open panel would keep it (SeatHacks.reds).
  private func HackLookAt(record: String) -> Void {
    let v = GetPlayer(this.m_game);
    let target = IsDefined(v) ? GameInstance.GetTargetingSystem(this.m_game).GetLookAtObject(v, true, true) as ScriptedPuppet : null;
    if IsDefined(target) && target.GetEntityID() == this.m_body {
      TandemNative.Log("optics hack: the look rests on the partner's own body: no target");
      target = null;
    }
    if !IsDefined(target) && IsDefined(v) {
      target = this.Kept(v);
    }
    if !IsDefined(target) {
      TandemNative.Log("optics hack: nothing looked at");
      return;
    }
    let run = new ExecutePuppetActionEvent();
    run.actionID = TDBID.Create(record);
    target.QueueEvent(run);
    TandemNative.Log(s"optics hack: \(record) on \(EntityID.ToDebugStringDecimal(target.GetEntityID())), \(Vector4.Distance(target.GetWorldPosition(), v.GetWorldPosition())) m from our V");
  }

  // What the look found last, while the panel would keep it (else null).
  public func Kept(v: ref<PlayerPuppet>) -> ref<ScriptedPuppet> {
    let metres = TandemSeatHacks.MetresTo(v, this.m_seen, this.m_body);
    let lost = TandemClock.Real(this.m_game) - this.m_seenAt;
    if TandemWheels.SeatTargetOf(false, true, metres >= 0.0, metres, lost) != 1 {
      return null;
    }
    TandemNative.Log(s"optics hack: the look lost it \(lost) s ago, kept");
    return GameInstance.FindEntityByID(this.m_game, this.m_seen) as ScriptedPuppet;
  }

  private func PlayerNamed(name: String) -> Uint32 {
    if !IsDefined(this.m_system) {
      return 0u;
    }
    let players = this.m_system.PuppetPlayers();
    for player in players {
      if StrLen(name) == 0 || Equals(TandemNative.PlayerName(player), name) {
        return player;
      }
    }
    return 0u;
  }

  public func Report() -> Void {
    let view = TandemOpticsRules.View(this.m_target);
    TandemNative.Log(s"optics: looking through player \(this.m_target) (camera live \(this.m_cameraLive), view heard \(view.on), \(view.age) s old, gaze \(this.m_gaze.Query()), the look-at follows \(TandemOptics.FollowsName(this.m_follows)))");
    TandemNative.Log(s"optics: \(ArraySize(this.m_watchers)) player(s) look through ours, \(this.m_sent) view(s) sent");
    for player in this.m_watchers {
      TandemNative.Log(s"optics: player \(player) (\(this.NameOf(player))) looks through ours");
    }
  }
}

// ---- judged from the partner's eyes ----
// The game's own look, its scanner's and the quickhack panel's, is cast from the
// picture (CheckAim), turned by us or not. What its scripts judge from our V's
// body instead, 200 m away it may be, is judged from those eyes here (research
// devices.md §13.670).

// The next target of the panel (its left and right, the nearest as it opens):
// the game turns our V's camera to it; ours is the picture.
@wrapMethod(HUDManager)
private final func LookAtNewTarget(lookAtComponent: wref<TargetingComponent>, vecToNextObject: Vector4) -> Void {
  let game = this.GetGameInstance();
  let eyes = TandemOptics.ViewPlace(game);
  if eyes.W < 0.5 || !IsDefined(lookAtComponent) {
    wrappedMethod(lookAtComponent, vecToNextObject);
    return;
  }
  let request = this.FillLookAtRequestData(lookAtComponent);
  if NotEquals(this.m_lookatRequest.lookAtTarget, request.lookAtTarget) {
    this.m_lookatRequest = request;
    this.m_quickHackTarget = lookAtComponent.GetEntity().GetEntityID();
    TandemGazeRules.Toward(eyes, request.lookAtTarget);
    if this.ResolveCurrentTarget() {
      this.ReactToTargetChanged();
    }
  }
}

// A car's quickhacks reach 100 m from our V: from those eyes. Refused for that
// reason alone (LocKey#7003, which a car driven remotely has too), one they are
// near enough to is allowed; one they are too far from is refused.
// job thread safe: changes only the actions made for this call.
@wrapMethod(VehicleComponentPS)
protected func GetQuickHackActions(out outActions: array<ref<DeviceAction>>, const context: script_ref<GetActionsContext>) -> Void {
  wrappedMethod(outActions, context);
  let eyes = TandemOptics.ViewPlace(this.GetGameInstance());
  let car = this.GetOwnerEntity();
  if eyes.W < 0.5 || !IsDefined(car) || car.IsVehicleRemoteControlled() {
    return;
  }
  let near = Vector4.Distance(eyes, car.GetWorldPosition()) < TweakDBInterface.GetFloat(t"player.vehicleQuickHacks.maxRange", 0.0);
  for action in outActions {
    let hack = action as ScriptableDeviceAction;
    if TandemOptics.IsCarHack(hack) {
      if !near {
        hack.SetInactiveWithReason(false, "LocKey#7003");
      } else if hack.IsInactive() && Equals(hack.GetInactiveReason(), "LocKey#7003") {
        hack.SetActive();
      }
    }
  }
}

// Someone in a car is scanned within 25 m of our V: of those eyes.
// job thread safe: reads only.
@wrapMethod(ScriptedPuppet)
public const func ShouldShowScanner() -> Bool {
  let eyes = TandemOptics.ViewPlace(this.GetGame());
  if eyes.W < 0.5 || wrappedMethod() {
    return wrappedMethod();
  }
  let scanner = this.m_scanningComponent;
  let near = Vector4.Distance(eyes, this.GetWorldPosition()) <= TweakDBInterface.GetFloat(t"player.vehicleQuickHacks.distanceAllowedToScanCiviliansInCars", 25.0);
  return near && IsDefined(scanner) && !scanner.IsBraindanceBlocked() && !scanner.IsPhotoModeBlocked();
}
