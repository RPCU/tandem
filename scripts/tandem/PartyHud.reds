// The party HUD (docs/architecture/presence.md): one entry per linked
// partner on the game's HUD layer, and a nameplate over each puppet.
//
// Built in script from the game's own ink widgets, fonts and colour styles
// (a custom .inkwidget from an archive crashed the client:
// engine-knowledge.md §9), on Codeware's HUD layer window, as the co-op
// menu's panel is (Coop.reds). Never interactive: it takes no input.
//
// An entry, like the game's own companion and boss bars, says the name, the
// health, and one line of state (down with the revive countdown, out, in a
// scene, elsewhere, in a menu), then the distance and an arrow when the
// camera does not see them, all in the partner's own colour
// (TandemMarkers.ColorOf). Only partners we are linked with have one
// (comms.md, the link: TandemCommsNative.LinkState): a link broken or a
// partner gone takes it away at the next frame. Health is the entry's
// alone: the nameplate over a puppet's head is the marker's icon, its name
// and the distance (the world marker is not drawn then), for every
// partner, linked or not; everyone else keeps their marker (Markers.reds).
// What it says is decided in core (tandem/presence.hpp: StatusOf, BearingOf,
// ProjectOf, NameplateLookOf), tested there.
//
// The nameplate follows tandem.ini nameplates: near (to 12 m, gone at 20 m),
// always (at any distance in view, smaller and fainter far away; only near
// ones while our V talks, scene tier 2), off.
//
// Hidden in photo mode, in cinematic scenes (our tier 3 and up), in a
// braindance, when the game hides its own HUD and when we are not in a
// session; the list alone with party_hud = off.
//
// The list's place (presence.md, Layout): top left under the game's health
// bar and buffs; below the holocall, compact, while a call is up; compact
// while the dialogue choice hub is up; hidden when there is no room. The
// places and sizes here are in the HUD's units (3840 x 2160 at 16:9), but
// the layer's window is in the game window's pixels: the list and the
// nameplates are drawn at the window's scale (Measure), so they are the
// same share of the screen at 720p as at 2160p, and the list keeps to the
// left edge at any aspect, as the health bar does.
//
// The nameplates are placed by the engine's own screen projection
// (inkScreenProjection, what the game's nameplate, damage numbers and
// subtitles over a head use): the engine follows the body's slot and gives
// the place in the HUD's own units, at its own field of view, aspect and
// scale, every frame. Only an inkProjectedHUDGameController can register
// one, and none can be made from script (a game controller comes from a
// widget library), so the game's damage numbers controller carries ours
// (presence.md, "The engine's projection": why that one). Our own
// projection (core: presence::ProjectOf, on the camera system's numbers)
// stays as the fallback, taken by itself when the carrier is not there,
// registers nothing, or says something far from ours for 3 s; one log line
// says which places the plates, `presence hud projection auto|engine|script`
// picks.

// A point the engine projects for us: a puppet's head, with its nameplate,
// or its chest (in view or not: nothing to place).
public class TandemPlateAnchor {
  public let projection: ref<inkScreenProjection>;
  // The plate the place goes to, while the engine places it.
  public let plate: wref<inkWidget>;
  // As last told, in the carrier's units (the HUD's).
  public let x: Float;
  public let y: Float;
  public let uvX: Float;
  public let uvY: Float;
  public let distance: Float;
  public let inScreen: Bool;
  public let updates: Int32;
  // The engine's currentPosition is in window pixels; our plates and the
  // root are in the HUD's own space (3840 x 2160 at 16:9): window pixels
  // times this (measured 2026-11-22 at 1280 x 720: 246 275 for our 729 827).
  public let toHost: Float = 1.0;
  // Half the plate's width as drawn, and the frame's: its line stays inside.
  public let half: Float;
  public let wide: Float;

  // The engine's word, each time it projects (inkScreenProjection.
  // RegisterListener, as the damage numbers listen to theirs).
  // job thread safe: writes this anchor's own numbers, which the tick only reads (a value one frame old at worst), and its own plate's margin, as every vanilla projection listener does
  protected cb func OnProjected(projection: ref<inkScreenProjection>) -> Bool {
    let at = projection.currentPosition;
    let uv = projection.uvPosition;
    this.x = at.X * this.toHost;
    this.y = at.Y * this.toHost;
    this.uvX = uv.X;
    this.uvY = uv.Y;
    this.distance = projection.distanceToCamera;
    this.inScreen = projection.IsInScreen();
    this.updates += 1;
    if IsDefined(this.plate) {
      this.plate.SetMargin(inkMargin(TandemPlateAnchor.Inside(this.x, this.half, this.wide), this.y, 0.0, 0.0));
    }
  }

  // `x` moved inwards so that a line `half` wide on each side stays in a frame
  // `wide` across (0: not known, as it is); wider than the frame, its middle.
  public static func Inside(x: Float, half: Float, wide: Float) -> Float {
    if wide <= 0.0 {
      return x;
    }
    return half * 2.0 >= wide ? wide * 0.5 : ClampF(x, half, wide - half);
  }
}

// RegisterScreenProjection, UnregisterScreenProjection and WakeUp are
// protected natives of the projected controllers: reached through the
// damage numbers controller, which listens to each projection of its own
// (SetShouldNotifyProjections(false): no handler of its own is handed
// ours) and sleeps between hits (EnableSleeping).
@addMethod(DamageDigitsGameController)
public func TandemProject(data: inkScreenProjectionData) -> ref<inkScreenProjection> {
  return this.RegisterScreenProjection(data);
}

@addMethod(DamageDigitsGameController)
public func TandemUnproject(projection: ref<inkScreenProjection>) -> Void {
  this.UnregisterScreenProjection(projection);
}

@addMethod(DamageDigitsGameController)
public func TandemWake() -> Void {
  this.WakeUp();
}

public class TandemPartyEntry {
  // Each of its texts as last given to its widget (Say).
  public let said: array<String>;

  // A text of ours on its widget, once until it changes: the HUD's tick says
  // them all each frame. `slot`: this text's own.
  public func Say(widget: wref<inkText>, slot: Int32, text: String) -> Bool {
    if ArraySize(this.said) <= slot {
      ArrayResize(this.said, slot + 1);
    }
    if Equals(this.said[slot], text) {
      return false;
    }
    this.said[slot] = text;
    if IsDefined(widget) {
      widget.SetText(text);
    }
    return true;
  }

  public let player: Uint32;
  public let root: ref<inkVerticalPanel>;
  public let name: ref<inkText>;
  public let state: ref<inkText>;
  // Down and we revive them: "Reviving 7 s", in the state's place.
  public let time: ref<inkText>;
  public let bar: ref<inkRectangle>;
  public let where: ref<inkHorizontalPanel>;
  public let arrow: ref<inkCanvas>;
  public let distance: ref<inkText>;
  // The nameplate over the puppet.
  public let plate: ref<inkVerticalPanel>;
  // One line: the marker's icon, the name, the distance.
  public let plateIcon: ref<inkImage>;
  public let plateName: ref<inkText>;
  public let plateFar: ref<inkText>;
  public let plateMetres: Int32;
  // The world marker is not drawn this frame (Markers.reds,
  // UpdateVisibility; core's MarkerHidden).
  public let markerOff: Bool;
  // The body's head slot, asked once per body (HeadOf); lying, as last said.
  public let headSlot: ref<IPositionProvider>;
  public let headBody: wref<GameObject>;
  public let low: Bool;
  // The marker slot's component of the car it sits in, found once per car
  // (CarSlots): none found, looked for again a second later.
  public let carSlots: wref<SlotComponent>;
  public let carSlotsOf: wref<GameObject>;
  public let carSlotsAt: Float;
  // Under the name: why a V that stands there does not play (in a menu, a
  // remote view), up close whatever the nameplates mode (time.md, menus).
  public let plateSign: ref<inkText>;
  public let signOn: Bool;
  // Seated in our car or in a car near ours: no plate, its roof marker says
  // who (presence.md, Party HUD).
  public let carHides: Bool;
  // A wanted partner's stars beside the name (police.md, "The partner's
  // stars"); the game's own art once taken from its wanted bar.
  public let stars: ref<inkHorizontalPanel>;
  public let starImages: array<ref<inkImage>>;
  public let starsArt: Bool;
  public let wanted: Int32;
  public let wantedState: Int32;
  // What it does (DoingKey), as last logged, and its text.
  public let doing: String;
  public let doingText: String;
  // What it shows, as last logged.
  public let status: Int32;
  public let health: Int32;
  public let inView: Bool;
  public let side: Int32;
  public let metres: Int32;
  public let plateOn: Bool;
  public let linked: Bool;
  public let loggedAt: Float;
  public let shown: Bool;
  // The nameplate this frame (Markers.reds hides the marker's name under it).
  public let plateNow: Bool;
  // The engine's projections of the body (none: ours places the plate).
  public let head: ref<TandemPlateAnchor>;
  public let chest: ref<TandemPlateAnchor>;
  public let anchoredTo: wref<GameObject>;
  public let slot: CName;
  // No slot on the body: a world point, moved each tick.
  public let fixed: Bool;
  // The engine places the plate this frame; as last logged.
  public let byEngine: Bool;
  public let loggedEngine: Bool;
  // Our own projection of the head this frame (0..1 from the top left),
  // and how far the engine's is from it (the carrier's units; -1: unknown).
  public let ownX: Float;
  public let ownY: Float;
  public let ownSeen: Bool;
  public let ownFar: Float;
  public let apart: Float;
  // Since when the engine's stands far from ours (-1: it does not).
  public let apartSince: Float;
  public let woken: Bool;
}

public class TandemPartyHud {
  private let m_game: GameInstance;
  private let m_pathSince: Float;
  private let m_pathTold: Bool;
  private let m_pathTicks: Int32;
  private let m_root: ref<inkVerticalPanel>;
  private let m_plates: ref<inkCanvas>;
  private let m_entries: array<ref<TandemPartyEntry>>;
  private let m_visible: Bool;
  private let m_why: String;
  private let m_left: Float;
  private let m_top: Float;
  // The camera's field of view is read as vertical (true, the default) or
  // horizontal (research engine/presence.md, 13.35).
  private let m_fovVertical: Bool;
  private let m_now: Float;
  // Our V's scene tier, as Hidden read it.
  private let m_tier: Int32;
  // Below a holocall (HUD units, top left).
  private let m_callLeft: Float;
  private let m_callTop: Float;
  // What the list yields to now (Layout), as last logged; shown or why not.
  private let m_layout: String;
  private let m_compact: Bool;
  private let m_listOn: Bool;
  private let m_listWhy: String;
  // The test commands' cases (presence hud holocall|boss|choices|hudhidden
  // on|off|auto): -1 auto, 0 off, 1 on.
  private let m_force: array<Int32>;
  // The game's HUD modules (Scan).
  private let m_scannedAt: Float;
  // The game's wanted bar's star art (its atlas), once found on the HUD.
  private let m_starArt: Bool;
  private let m_starAtlas: ResRef;
  private let m_boss: wref<inkWidget>;
  private let m_modules: array<wref<inkWidget>>;
  private let m_modulesLogged: Int32;
  // The HUD in its own units, and the screen's aspect (Measure).
  private let m_width: Float;
  private let m_height: Float;
  private let m_aspect: Float;
  // The game's window in pixels, which are the HUD layer window's units,
  // and a HUD unit in them (1 at 2160p, 1/3 at 720p).
  private let m_windowWidth: Float;
  private let m_windowHeight: Float;
  private let m_scale: Float;
  // What the game says of its own UI scale (logged beside ours).
  private let m_inverse: Float;
  // The engine's projection: the controller that carries ours (Scan), our
  // canvas under its root, its root's size (its units), the body slot the
  // head is read from, the path asked (0 auto, 1 engine, 2 ours), why the
  // engine's was given up ("": it was not), and the path as last logged.
  private let m_host: wref<DamageDigitsGameController>;
  private let m_projected: ref<inkCanvas>;
  private let m_hostWidth: Float;
  private let m_hostHeight: Float;
  private let m_slot: CName;
  private let m_projection: Int32;
  private let m_tripped: String;
  private let m_path: String;
  // Who holds the world paused (Pause.reds), drawn every frame by the
  // plugin's frame call while the world stands still: our tick and the
  // game's notification queue both wait for the world (time.md, menus).
  private let m_pauseNote: ref<inkText>;
  private let m_pauseText: String;
  // The camera of this tick, for the world labels (LabelNamed).
  private let m_eye: Vector4;
  private let m_eyeForward: Vector4;
  private let m_eyeRight: Vector4;
  private let m_eyeHalf: Float;

  // Where the list starts from the left, in the HUD's 3840: clear of the strip
  // along the edge where the game holds marks, whose icon lay on a name
  // (revive-game, 2026-12-24: it ends at 40 of 1280 pixels, 120 here).
  public static func ListLeft() -> Float {
    return 168.0;
  }

  public static func BarWidth() -> Float {
    return 420.0;
  }

  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
    // Under the player's own health bar and buffs (the HUD's space is
    // 3840 x 2160 whatever the screen).
    this.m_left = TandemPartyHud.ListLeft();
    this.m_top = 340.0;
    // Below the holo portrait, which takes the left column under the
    // health bar (a first pick: presence.md, Layout, to check on screen).
    this.m_callLeft = TandemPartyHud.ListLeft();
    this.m_callTop = 1080.0;
    this.m_why = "no session";
    this.m_listOn = true;
    this.m_modulesLogged = -1;
    this.m_force = [-1, -1, -1, -1];
    this.m_width = 3840.0;
    this.m_height = 2160.0;
    this.m_aspect = 16.0 / 9.0;
    this.m_windowWidth = 3840.0;
    this.m_windowHeight = 2160.0;
    this.m_scale = 1.0;
    this.m_fovVertical = true;
    this.m_hostWidth = 3840.0;
    this.m_hostHeight = 2160.0;
    // Where the marker is (Markers.reds): the plate takes its label's place.
    this.m_slot = n"roleMappin";
    this.m_path = "-";
    TandemPartyHud.Sweep(this.Window());
  }

  // Every widget of ours but the curtains (which sweep their own) that a
  // system of the world before left on the HUD's window: a save loaded in a
  // session ends none of them (research re.md §13.349), and two lists, or
  // "NAME paused the game", would stay drawn.
  public static func Sweep(window: wref<inkCompoundWidget>) -> Void {
    if !IsDefined(window) {
      return;
    }
    let swept = 0;
    for name in [n"tandem_party", n"tandem_nameplates", n"tandem_paused_by", n"tandem_race"] {
      let tries = 0;
      while tries < 4 && IsDefined(window.GetWidgetByPathName(name)) {
        window.RemoveChildByName(name);
        tries += 1;
      }
      swept += tries;
    }
    if swept > 0 {
      TandemNative.Log(s"hud: \(swept) widget(s) left on the HUD layer by the world before, taken off");
    }
  }

  public func Stop() -> Void {
    this.Clear();
    if IsDefined(this.m_root) {
      this.m_root.Reparent(null);
    }
    if IsDefined(this.m_plates) {
      this.m_plates.Reparent(null);
    }
    if IsDefined(this.m_projected) {
      this.m_projected.Reparent(null);
    }
    if IsDefined(this.m_pauseNote) {
      this.m_pauseNote.Reparent(null);
    }
    this.m_pauseNote = null;
    this.m_pauseText = "";
    this.m_root = null;
    this.m_plates = null;
    this.m_projected = null;
    this.m_host = null;
  }

  public func Clear() -> Void {
    for entry in this.m_entries {
      this.Remove(entry);
    }
    ArrayClear(this.m_entries);
  }

  public func Forget(player: Uint32) -> Void {
    let kept: array<ref<TandemPartyEntry>>;
    for entry in this.m_entries {
      if entry.player == player {
        this.Remove(entry);
        TandemNative.Log(s"hud: player \(player)'s entry removed");
      } else {
        ArrayPush(kept, entry);
      }
    }
    this.m_entries = kept;
  }

  private func Remove(entry: ref<TandemPartyEntry>) -> Void {
    // (Its plate back under our own canvas.)
    this.Unanchor(entry);
    if IsDefined(entry.root) && IsDefined(this.m_root) {
      this.m_root.RemoveChild(entry.root);
    }
    if IsDefined(entry.plate) && IsDefined(this.m_plates) {
      this.m_plates.RemoveChild(entry.plate);
    }
  }

  // Photo mode came on or went (heard at once: our tick stands still there).
  public func Refresh() -> Void {
    this.Apply();
  }

  // Whether a player's nameplate shows now (Markers.reds: one name over a
  // player, the plate's where it shows, else the marker's).
  // (test, markers distance) the party entry's distance text as it holds
  // it now, and whether it is on screen ("" with no entry).
  public func DistanceText(player: Uint32, out shown: Bool) -> String {
    shown = false;
    for entry in this.m_entries {
      if entry.player == player && IsDefined(entry.distance) {
        shown = this.m_visible && IsDefined(entry.where) && entry.where.IsVisible() && entry.root.IsVisible();
        return entry.distance.GetText();
      }
    }
    return "";
  }

  public func PlateOn(player: Uint32) -> Bool {
    if !this.m_visible {
      return false;
    }
    for entry in this.m_entries {
      if entry.player == player {
        return entry.plateNow;
      }
    }
    return false;
  }

  public static func PlateShown(game: GameInstance, player: Uint32) -> Bool {
    let presence = TandemPresenceSync.Of(game);
    let hud = IsDefined(presence) ? presence.Hud() : null;
    return IsDefined(hud) && hud.PlateOn(player);
  }

  // The partner's world marker is not drawn now: its nameplate says it all,
  // or it stands near, in the frame.
  public static func MarkerOff(game: GameInstance, player: Uint32) -> Bool {
    let presence = TandemPresenceSync.Of(game);
    let hud = IsDefined(presence) ? presence.Hud() : null;
    return IsDefined(hud) && hud.MarkerOffNow(player);
  }

  // Whether the world label of a mark at `at` writes its name too (core's
  // LabelNamed): not held at an edge, and inside the frame there.
  public static func LabelNamed(game: GameInstance, at: Vector4, held: Bool, text: String, named: Bool) -> Bool {
    let presence = TandemPresenceSync.Of(game);
    let hud = IsDefined(presence) ? presence.Hud() : null;
    return IsDefined(hud) ? hud.LabelNamedAt(at, held, text, named) : !held;
  }

  public func LabelNamedAt(at: Vector4, held: Bool, text: String, named: Bool) -> Bool {
    let x = -1.0;
    if this.m_visible && this.m_eyeHalf > 0.0 {
      let point = TandemPresence.Project(this.m_eye, this.m_eyeForward, this.m_eyeRight, this.m_eyeHalf, this.m_fovVertical, this.m_aspect, at);
      x = point.x;
    }
    return TandemPresence.LabelNamed(held, x, text, this.m_aspect, named);
  }

  public func MarkerOffNow(player: Uint32) -> Bool {
    if !this.m_visible {
      return false;
    }
    for entry in this.m_entries {
      if entry.player == player {
        return entry.markerOff;
      }
    }
    return false;
  }

  // The partner's entry says where they are (its arrow and distance) now:
  // their marker, held at the screen's edge, needs no label of its own, which
  // sat on the list (revive-game, 2026-12-24).
  public static func EntrySaysWhere(game: GameInstance, player: Uint32) -> Bool {
    let presence = TandemPresenceSync.Of(game);
    let hud = IsDefined(presence) ? presence.Hud() : null;
    if !IsDefined(hud) || !hud.m_visible || !hud.m_listOn {
      return false;
    }
    for entry in hud.m_entries {
      if entry.player == player {
        return entry.root.IsVisible() && entry.where.IsVisible();
      }
    }
    return false;
  }

  // (test query hud rects) "NAME LEFT TOP RIGHT BOTTOM" of a widget as it is
  // laid out, "" when it is not shown. `scale`: its tree's (the place told has
  // it, the size does not).
  public static func RectOf(name: String, widget: wref<inkWidget>, scale: Float) -> String {
    if !IsDefined(widget) || !widget.IsVisible() {
      return "";
    }
    let from = WidgetUtils.LocalToGlobal(widget, Vector2(0.0, 0.0));
    let size = widget.GetDesiredSize();
    return s"\(name) \(RoundF(from.X)) \(RoundF(from.Y)) \(RoundF(from.X + size.X * scale)) \(RoundF(from.Y + size.Y * scale))";
  }

  // The texts of the party list as they are drawn, and the down line's
  // ("|" between; "none").
  public func Rects() -> String {
    let all: array<String>;
    ArrayPush(all, TandemDownBar.Rect());
    if this.m_visible && this.m_listOn {
      for entry in this.m_entries {
        if entry.root.IsVisible() {
          ArrayPush(all, TandemPartyHud.RectOf(s"name\(entry.player)", entry.name, this.m_scale));
          ArrayPush(all, TandemPartyHud.RectOf(s"state\(entry.player)", entry.state, this.m_scale));
          ArrayPush(all, TandemPartyHud.RectOf(s"time\(entry.player)", entry.time, this.m_scale));
          if entry.where.IsVisible() {
            ArrayPush(all, TandemPartyHud.RectOf(s"distance\(entry.player)", entry.distance, this.m_scale));
          }
        }
      }
    }
    let value = "";
    for one in all {
      if StrLen(one) > 0 {
        value += (StrLen(value) > 0 ? "|" : "") + one;
      }
    }
    return StrLen(value) > 0 ? value : "none";
  }

  // (test) One of the game's own widgets: "NAME hidden", or "NAME shown LEFT
  // TOP RIGHT BOTTOM", its corners as the widget itself places them.
  public static func GameWidget(name: String, widget: wref<inkWidget>) -> String {
    // (Faded out is hidden too: the call's portrait goes by its opacity.)
    if !IsDefined(widget) || !widget.IsVisible() || widget.GetOpacity() <= 0.0 {
      return name + " hidden";
    }
    let from = WidgetUtils.LocalToGlobal(widget, Vector2(0.0, 0.0));
    let to = WidgetUtils.LocalToGlobal(widget, widget.GetDesiredSize());
    return s"\(name) shown \(RoundF(from.X)) \(RoundF(from.Y)) \(RoundF(to.X)) \(RoundF(to.Y))";
  }

  // (test) What the list yields to as the game draws it (`test query hud
  // game`): the call view, the boss bar, the choice hub, "|" between. Read
  // from the widgets, never from the signals Layout follows nor what
  // `presence hud` forces.
  public static func GameWidgets() -> String {
    let call: wref<inkWidget> = null;
    let boss: wref<inkWidget> = null;
    let choices: wref<inkWidget> = null;
    let layer = GameInstance.GetInkSystem().GetLayer(n"inkHUDLayer");
    if IsDefined(layer) {
      for controller in layer.GetGameControllers() {
        if IsDefined(controller as NewHudPhoneGameController) {
          call = (controller as NewHudPhoneGameController).TandemCallView();
        } else if IsDefined(controller as BossHealthBarGameController) {
          boss = (controller as BossHealthBarGameController).GetRootWidget();
        } else if IsDefined(controller as dialogWidgetGameController) {
          choices = (controller as dialogWidgetGameController).TandemHub();
        }
      }
    }
    return TandemPartyHud.GameWidget("call", call) + "|" + TandemPartyHud.GameWidget("boss", boss) + "|" + TandemPartyHud.GameWidget("choices", choices);
  }

  // The partner's head is down near its feet (HeadOf).
  public static func LyingNow(game: GameInstance, player: Uint32) -> Bool {
    let presence = TandemPresenceSync.Of(game);
    let hud = IsDefined(presence) ? presence.Hud() : null;
    if IsDefined(hud) {
      for entry in hud.m_entries {
        if entry.player == player {
          return entry.low;
        }
      }
    }
    return false;
  }

  // The game hides its HUD's damage numbers (a loading screen's or a fade's
  // end, a menu, a scene, our V downed): what our player sees is not the
  // world they play in. False before the HUD is found.
  public static func GameCovers(game: GameInstance) -> Bool {
    let presence = TandemPresenceSync.Of(game);
    let hud = IsDefined(presence) ? presence.Hud() : null;
    return IsDefined(hud) && hud.Covered();
  }

  // (`presence hud hudhidden on|off|auto` forces it too: time-mod-slowmo.)
  public func Covered() -> Bool {
    return this.Forced(3, IsDefined(this.m_host) && !this.HostShown());
  }

  // ---- widgets ----

  private func Window() -> wref<inkCompoundWidget> {
    let layer = GameInstance.GetInkSystem().GetLayer(n"inkHUDLayer");
    if IsDefined(layer) {
      return layer.GetVirtualWindow();
    }
    return null;
  }

  private func Build() -> Bool {
    if IsDefined(this.m_root) && IsDefined(this.m_plates) {
      return true;
    }
    let window = this.Window();
    if !IsDefined(window) {
      return false;
    }
    let plates = new inkCanvas();
    plates.SetName(n"tandem_nameplates");
    plates.SetAnchor(inkEAnchor.Fill);
    plates.SetInteractive(false);
    plates.Reparent(window);
    this.m_plates = plates;
    let root = new inkVerticalPanel();
    root.SetName(n"tandem_party");
    root.SetFitToContent(true);
    root.SetAnchor(inkEAnchor.TopLeft);
    // Scaled about its top left corner (Layout).
    root.SetRenderTransformPivot(Vector2(0.0, 0.0));
    root.SetMargin(inkMargin(this.m_left, this.m_top, 0.0, 0.0));
    root.SetInteractive(false);
    root.Reparent(window);
    this.m_root = root;
    TandemNative.Log("hud: party widget built on the HUD layer");
    return true;
  }

  // The world held paused by another player's pause menu: who, centred near
  // the top of the screen until it runs again ("": nobody). Called every
  // frame (TandemPause.Frame); the widget changes only with the text. True:
  // the note is on screen.
  public func PausedBy(text: String) -> Bool {
    if Equals(text, this.m_pauseText) {
      return IsDefined(this.m_pauseNote) && StrLen(text) > 0;
    }
    this.m_pauseText = text;
    if !IsDefined(this.m_pauseNote) {
      let window = this.Window();
      if !IsDefined(window) || StrLen(text) == 0 {
        return false;
      }
      let note = TandemPartyHud.Text(n"tandem_paused_by", 44, n"Medium", n"MainColors.Blue", 0u);
      note.SetAnchor(inkEAnchor.TopCenter);
      note.SetAnchorPoint(Vector2(0.5, 0.0));
      note.SetHAlign(inkEHorizontalAlign.Center);
      note.Reparent(window);
      this.m_pauseNote = note;
    }
    let scale = this.m_scale > 0.0 ? this.m_scale : 1.0;
    this.m_pauseNote.SetScale(Vector2(scale, scale));
    this.m_pauseNote.SetMargin(inkMargin(0.0, 260.0 * scale, 0.0, 0.0));
    this.m_pauseNote.SetText(text);
    this.m_pauseNote.SetVisible(StrLen(text) > 0);
    TandemNative.Log(StrLen(text) > 0 ? s"hud: paused note shown [\(text)]" : "hud: paused note gone");
    return StrLen(text) > 0;
  }

  // A text in the HUD's font: in a colour of the game's style (`style`), or
  // in a player's own colour (`player`, when not 0).
  private static func Text(name: CName, size: Int32, weight: CName, style: CName, player: Uint32) -> ref<inkText> {
    let text = new inkText();
    text.SetName(name);
    text.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    text.SetFontStyle(weight);
    text.SetFontSize(size);
    text.SetLetterCase(textLetterCase.UpperCase);
    TandemPartyHud.Tint(text, style, player);
    text.SetFitToContent(true);
    text.SetInteractive(false);
    return text;
  }

  private static func Block(name: CName, width: Float, height: Float, style: CName, player: Uint32, opacity: Float) -> ref<inkRectangle> {
    let block = new inkRectangle();
    block.SetName(name);
    block.SetSize(Vector2(width, height));
    TandemPartyHud.Tint(block, style, player);
    block.SetOpacity(opacity);
    block.SetInteractive(false);
    return block;
  }

  // The player's identity colour, the same in every game and on every mark
  // of theirs (marker, pings, quickhacks), else the game's style colour.
  private static func Tint(widget: ref<inkWidget>, style: CName, player: Uint32) -> Void {
    if player != 0u {
      widget.SetTintColor(TandemMarkers.ColorOf(player));
    } else {
      widget.SetStyle(r"base\\gameplay\\gui\\common\\main_colors.inkstyle");
      widget.BindProperty(n"tintColor", style);
    }
  }

  private func Entry(player: Uint32) -> ref<TandemPartyEntry> {
    for entry in this.m_entries {
      if entry.player == player {
        return entry;
      }
    }
    let entry = new TandemPartyEntry();
    entry.player = player;
    entry.status = -1;
    entry.health = -1;
    entry.metres = -1;
    entry.slot = n"None";
    entry.apart = -1.0;
    entry.apartSince = -1.0;

    let root = new inkVerticalPanel();
    root.SetName(n"tandem_party_entry");
    root.SetFitToContent(true);
    root.SetMargin(inkMargin(0.0, 0.0, 0.0, 28.0));
    root.SetInteractive(false);
    root.SetVisible(false);
    root.Reparent(this.m_root);
    entry.root = root;

    // The name, as the game writes a character's over its bar, and beside
    // it a wanted partner's stars (the game's wanted bar's own).
    let title = new inkHorizontalPanel();
    title.SetName(n"title");
    title.SetFitToContent(true);
    title.SetInteractive(false);
    title.Reparent(root);
    entry.name = TandemPartyHud.Text(n"name", 38, n"Medium", n"", player);
    entry.name.Reparent(title);
    let stars = new inkHorizontalPanel();
    stars.SetName(n"stars");
    stars.SetFitToContent(true);
    stars.SetVAlign(inkEVerticalAlign.Center);
    stars.SetMargin(inkMargin(16.0, 0.0, 0.0, 0.0));
    stars.SetInteractive(false);
    stars.SetVisible(false);
    stars.Reparent(title);
    entry.stars = stars;
    let i = 0;
    while i < 5 {
      let star = new inkImage();
      star.SetName(n"star");
      star.SetSize(Vector2(30.0, 30.0));
      star.SetMargin(inkMargin(0.0, 0.0, 4.0, 0.0));
      star.SetInteractive(false);
      star.Reparent(stars);
      ArrayPush(entry.starImages, star);
      i += 1;
    }
    entry.wanted = -1;

    // The health bar: a dim track and its fill.
    let track = new inkCanvas();
    track.SetName(n"health");
    track.SetSize(Vector2(TandemPartyHud.BarWidth(), 10.0));
    track.SetMargin(inkMargin(0.0, 6.0, 0.0, 6.0));
    track.SetInteractive(false);
    track.Reparent(root);
    let back = TandemPartyHud.Block(n"track", TandemPartyHud.BarWidth(), 10.0, n"", player, 0.25);
    back.Reparent(track);
    entry.bar = TandemPartyHud.Block(n"fill", TandemPartyHud.BarWidth(), 10.0, n"", player, 1.0);
    entry.bar.Reparent(track);

    // One line of state: down, out, in a scene, elsewhere, in a menu (the
    // HUD's red: it says something is wrong).
    entry.state = TandemPartyHud.Text(n"state", 30, n"Regular", n"MainColors.Red", 0u);
    entry.state.SetVisible(false);
    entry.state.Reparent(root);
    // What is left of our revive of them: larger, in the game's light colour.
    entry.time = TandemPartyHud.Text(n"time", 38, n"Medium", n"MainColors.White", 0u);
    entry.time.SetVisible(false);
    entry.time.Reparent(root);

    // Off screen: an arrow turned their way, and how far.
    let where = new inkHorizontalPanel();
    where.SetName(n"where");
    where.SetFitToContent(true);
    where.SetInteractive(false);
    where.SetVisible(false);
    where.Reparent(root);
    entry.where = where;
    // A chevron of two bars, pointing up, turned about its centre.
    let arrow = new inkCanvas();
    arrow.SetName(n"arrow");
    arrow.SetSize(Vector2(32.0, 32.0));
    arrow.SetMargin(inkMargin(0.0, 4.0, 14.0, 0.0));
    arrow.SetRenderTransformPivot(Vector2(0.5, 0.5));
    arrow.SetInteractive(false);
    arrow.Reparent(where);
    let leftBar = TandemPartyHud.Block(n"left", 5.0, 22.0, n"", player, 1.0);
    leftBar.SetAnchor(inkEAnchor.Centered);
    leftBar.SetAnchorPoint(Vector2(0.5, 0.5));
    leftBar.SetRenderTransformPivot(Vector2(0.5, 0.5));
    leftBar.SetTranslation(Vector2(-6.0, 0.0));
    leftBar.SetRotation(35.0);
    leftBar.Reparent(arrow);
    let rightBar = TandemPartyHud.Block(n"right", 5.0, 22.0, n"", player, 1.0);
    rightBar.SetAnchor(inkEAnchor.Centered);
    rightBar.SetAnchorPoint(Vector2(0.5, 0.5));
    rightBar.SetRenderTransformPivot(Vector2(0.5, 0.5));
    rightBar.SetTranslation(Vector2(6.0, 0.0));
    rightBar.SetRotation(-35.0);
    rightBar.Reparent(arrow);
    entry.arrow = arrow;
    entry.distance = TandemPartyHud.Text(n"distance", 30, n"Regular", n"", player);
    entry.distance.Reparent(where);

    // The nameplate: the marker's icon, the name and the distance on one
    // line, centred over the head; scaled about its foot.
    let plate = new inkVerticalPanel();
    plate.SetName(n"tandem_nameplate");
    plate.SetFitToContent(true);
    plate.SetAnchor(inkEAnchor.TopLeft);
    plate.SetAnchorPoint(Vector2(0.5, 1.0));
    plate.SetRenderTransformPivot(Vector2(0.5, 1.0));
    plate.SetInteractive(false);
    plate.SetVisible(false);
    plate.Reparent(this.m_plates);
    entry.plate = plate;
    let line = new inkHorizontalPanel();
    line.SetName(n"line");
    line.SetFitToContent(true);
    line.SetHAlign(inkEHorizontalAlign.Center);
    line.SetInteractive(false);
    line.Reparent(plate);
    entry.plateIcon = new inkImage();
    entry.plateIcon.SetName(n"icon");
    entry.plateIcon.SetAtlasResource(r"base\\gameplay\\gui\\common\\icons\\mappin_icons.inkatlas");
    entry.plateIcon.SetTexturePart(TandemMarkers.Icon());
    entry.plateIcon.SetSize(Vector2(40.0, 40.0));
    entry.plateIcon.SetVAlign(inkEVerticalAlign.Center);
    entry.plateIcon.SetMargin(inkMargin(0.0, 0.0, 10.0, 0.0));
    entry.plateIcon.SetInteractive(false);
    entry.plateIcon.Reparent(line);
    entry.plateName = TandemPartyHud.Text(n"name", 32, n"Medium", n"", player);
    entry.plateName.SetVAlign(inkEVerticalAlign.Center);
    entry.plateName.Reparent(line);
    entry.plateFar = TandemPartyHud.Text(n"distance", 26, n"Regular", n"", player);
    entry.plateFar.SetVAlign(inkEVerticalAlign.Center);
    entry.plateFar.SetMargin(inkMargin(12.0, 0.0, 0.0, 0.0));
    entry.plateFar.Reparent(line);
    entry.plateMetres = -1;
    entry.plateSign = TandemPartyHud.Text(n"sign", 26, n"Regular", n"", player);
    entry.plateSign.SetHAlign(inkEHorizontalAlign.Center);
    entry.plateSign.SetVisible(false);
    entry.plateSign.Reparent(plate);

    ArrayPush(this.m_entries, entry);
    TandemNative.Log(s"hud: entry for player \(player) (\(TandemPartyHud.NameOf(player)))");
    return entry;
  }

  // ---- a wanted partner's stars (police.md, "The partner's stars") ----

  // The star art of the game's own wanted bar: the atlas of its first
  // star's icon (StarController's star_active part).
  private func TakeStarArt(bar: ref<WantedBarGameController>) -> Void {
    if this.m_starArt {
      return;
    }
    let icon = bar.TandemStarIcon();
    if !IsDefined(icon) {
      return;
    }
    let atlas = icon.textureAtlas;
    if ResourceAsyncRef.IsEmpty(atlas) {
      return;
    }
    this.m_starAtlas = ResourceAsyncRef.GetPath(atlas);
    this.m_starArt = true;
    TandemNative.Log(s"hud: a wanted partner's stars in the game's own art (its wanted bar's atlas, part \(NameToString(icon.GetTexturePart())))");
  }

  // The partner's stars beside its name, as the game draws its own: red
  // while the police see them, grey while they search, fading in and out
  // when about to give up (EStarState). Its level (0: not wanted).
  private func Wanted(entry: ref<TandemPartyEntry>, player: Uint32, now: Float) -> Int32 {
    let stage = Clamp(TandemStreet.HeatStage(player), 0, 5);
    let state = stage > 0 ? TandemStreet.HeatState(player) : 0;
    if this.m_starArt && !entry.starsArt {
      for star in entry.starImages {
        star.SetAtlasResource(this.m_starAtlas);
        star.SetTexturePart(n"star_active");
      }
      entry.starsArt = true;
    }
    let changed = stage != entry.wanted || state != entry.wantedState;
    if changed {
      entry.wanted = stage;
      entry.wantedState = state;
      let style = state == 2 || state == 3 ? n"MainColors.Grey" : n"MainColors.Red";
      let i = 0;
      for star in entry.starImages {
        star.SetVisible(i < stage);
        TandemPartyHud.Tint(star, style, 0u);
        i += 1;
      }
      if stage > 0 && !this.m_starArt {
        TandemDegraded.Fallback("wanted stars", s"player \(player): the game's wanted bar was not found on the HUD, its level written instead");
      }
      TandemNative.Log(s"hud: player \(player) wanted: \(stage) star(s), state \(state), \(this.m_starArt ? "drawn with the game's star art" : "written")");
    }
    entry.stars.SetVisible(stage > 0 && this.m_starArt);
    // About to give up: the stars fade in and out, as the game's blink.
    entry.stars.SetOpacity(state == 3 ? 0.4 + 0.6 * AbsF(SinF(now * 3.0)) : 1.0);
    return stage;
  }

  public static func NameOf(player: Uint32) -> String {
    let name = TandemNative.PlayerName(player);
    return StrLen(name) > 0 ? name : TandemText.Unnamed(player);
  }

  // The state line (in English for the log: scenarios read it).
  // `place`: a V elsewhere's proto::Place (status 3), a remote view's sort
  // (status 6, RemoteView.reds).
  public static func StateText(status: Int32, place: Int32, reviveLeft: Float, opt english: Bool) -> String {
    switch status {
      case 1:
        return reviveLeft >= 0.0 ? TandemText.FE(english, "Party-Reviving", s"\(CeilF(reviveLeft))") : TandemText.T(english, "Party-Down");
      case 2:
        return TandemText.T(english, "Party-Out");
      case 3:
        return TandemText.T(english, TandemPartyHud.PlaceKey(place));
      case 4:
        return TandemText.T(english, "Party-Scene");
      case 5:
        return TandemText.T(english, "Party-Menu");
      case 6:
        return TandemText.T(english, TandemRemoteView.PartyKey(place));
      case 7:
        return TandemText.T(english, "Party-Silent");
      case 8:
        return TandemText.T(english, "Party-Loading");
      default:
        return "";
    }
  }

  // What a partner who is up and about does, that a body out of sight does
  // not say: its scanner slows time (proto::kTimeScanning, 8; everyone near
  // is slowed with it, and is told whose it was once a session only), it is
  // in combat (proto::kPresenceCombat, 4: someone hostile has seen it), or an
  // enemy is noticing it (proto::kPresenceNoticed, 16).
  public static func DoingKey(status: Int32, flags: Int32, abilities: Int32) -> String {
    if status != 0 {
      return "";
    }
    if (abilities & 8) != 0 {
      return "Party-Scanning";
    }
    if (flags & 4) != 0 {
      return "Party-Combat";
    }
    return (flags & 16) != 0 ? "Party-Noticed" : "";
  }

  // Its text; read and logged (scenarios read it) on a change only: the
  // English of a key builds all our texts, 2.3 ms on each tick of a
  // partner's fight (perf's "drive presence", 2026-12-27).
  private func SayDoing(entry: ref<TandemPartyEntry>, doing: String) -> String {
    if NotEquals(doing, entry.doing) {
      entry.doing = doing;
      entry.doingText = StrLen(doing) > 0 ? TandemText.Get(doing) : "";
      TandemNative.LogDebug(s"hud: player \(entry.player) doing: \(StrLen(doing) > 0 ? TandemText.English(doing) : "nothing to say")");
    }
    return entry.doingText;
  }

  // Where a V elsewhere is (proto::Place, Elsewhere.reds).
  public static func PlaceKey(place: Int32) -> String {
    switch place {
      case 1:
        return "Party-Cyberspace";
      case 2:
        return "Party-Braindance";
      case 3:
        return "Party-Johnny";
      case 4:
        return "Party-OtherBody";
      default:
        return "Party-Elsewhere";
    }
  }

  // ---- where the list sits, and what it yields to (presence.md, Layout) ----

  // The space kept free above the bottom left corner: the game's hotkeys
  // (phone, consumable, grenade) and its radio toast.
  public static func BottomClear() -> Float {
    return 420.0;
  }

  // How tall an entry is, full (name, bar, state, where) or compact (name,
  // bar, and the state when there is one).
  public static func EntryHeight(compact: Bool) -> Float {
    return compact ? 110.0 : 170.0;
  }

  // A test command's answer for case `i` (0 holocall, 1 boss bar, 2 choice
  // hub, 3 the game's HUD hidden), else what the game says.
  private func Forced(i: Int32, auto: Bool) -> Bool {
    let forced = this.m_force[i];
    return forced < 0 ? auto : forced == 1;
  }

  // A holocall or an audio call is up (the phone's own blackboard: the
  // phase NewHudPhoneGameController shows its holo for), or a call between
  // players drawn the same way (Holocall.reds).
  private func HoloCall() -> Bool {
    if TandemComms.HolocallUp(this.m_game) {
      return true;
    }
    let board = GameInstance.GetBlackboardSystem(this.m_game).Get(GetAllBlackboardDefs().UI_ComDevice);
    if !IsDefined(board) {
      return false;
    }
    let value = board.GetVariant(GetAllBlackboardDefs().UI_ComDevice.PhoneCallInformation);
    if !IsDefined(value) {
      return false;
    }
    let call = FromVariant<PhoneCallInformation>(value);
    return Equals(call.callPhase, questPhoneCallPhase.IncomingCall) || Equals(call.callPhase, questPhoneCallPhase.StartCall);
  }

  // The dialogue choice hub is up: dialogWidgetGameController's blackboard, or
  // one of ours its widget holds, which the board loses at once (the list
  // stayed full beside it, hud-layout 2026-12-24).
  private func Choices() -> Bool {
    let story = TandemStorySystem.Get(this.m_game);
    let dialogue = IsDefined(story) ? story.Dialogue() : null;
    if IsDefined(dialogue) && dialogue.HoldsHub() {
      return true;
    }
    let board = GameInstance.GetBlackboardSystem(this.m_game).Get(GetAllBlackboardDefs().UIInteractions);
    if !IsDefined(board) {
      return false;
    }
    let value = board.GetVariant(GetAllBlackboardDefs().UIInteractions.DialogChoiceHubs);
    if !IsDefined(value) {
      return false;
    }
    let hubs = FromVariant<DialogChoiceHubs>(value);
    return ArraySize(hubs.choiceHubs) > 0;
  }

  // The game's HUD modules on the HUD layer (Codeware's controllers), found
  // again every 2 s: the boss bar, and the health bar, minimap and quest
  // tracker whose visibility says whether the game shows its HUD.
  private func Scan(now: Float) -> Void {
    if this.m_scannedAt > 0.0 && now >= this.m_scannedAt && now - this.m_scannedAt < 2.0 {
      return;
    }
    this.m_scannedAt = now;
    this.m_boss = null;
    ArrayClear(this.m_modules);
    let layer = GameInstance.GetInkSystem().GetLayer(n"inkHUDLayer");
    if !IsDefined(layer) {
      return;
    }
    let host: wref<DamageDigitsGameController>;
    for controller in layer.GetGameControllers() {
      let module = controller as inkGameController;
      if IsDefined(module) {
        if IsDefined(module as BossHealthBarGameController) {
          this.m_boss = module.GetRootWidget();
        } else if IsDefined(module as DamageDigitsGameController) {
          host = module as DamageDigitsGameController;
        } else if IsDefined(module as WantedBarGameController) {
          this.TakeStarArt(module as WantedBarGameController);
        } else if IsDefined(module as healthbarWidgetGameController) || IsDefined(module as MinimapContainerController) || IsDefined(module as QuestTrackerGameController) {
          ArrayPush(this.m_modules, module.GetRootWidget());
        }
      }
    }
    if this.m_modulesLogged != ArraySize(this.m_modules) {
      this.m_modulesLogged = ArraySize(this.m_modules);
      TandemNative.Log(s"hud: the game's HUD modules followed: \(ArraySize(this.m_modules)) (health bar, minimap, quest tracker), boss bar \(IsDefined(this.m_boss) ? "found" : "not found")");
    }
    // Another carrier (the HUD was built again): ours start over on it.
    if host != this.m_host {
      this.Unproject();
      this.m_host = host;
    }
  }

  // ---- the engine's projection (presence.md, "The engine's projection") ----

  // Every projection of ours given back, the plates under our own canvas.
  private func Unproject() -> Void {
    for entry in this.m_entries {
      this.Unanchor(entry);
    }
    if IsDefined(this.m_projected) {
      this.m_projected.Reparent(null);
    }
    this.m_projected = null;
  }

  // The carrier's root and everything above it is shown.
  private func HostShown() -> Bool {
    let widget: wref<inkWidget> = this.m_host.GetRootWidget();
    let depth = 0;
    while IsDefined(widget) && depth < 16 {
      if !widget.IsVisible() {
        return false;
      }
      widget = widget.GetParentWidget();
      depth += 1;
    }
    return true;
  }

  // Whether the engine places the nameplates this frame, said in the log
  // when it changes; our canvas under the carrier's root, built once.
  private func Engine() -> Bool {
    let why = "";
    if this.m_projection == 2 {
      why = "asked: presence hud projection script";
    } else if this.m_projection == 0 && StrLen(this.m_tripped) > 0 {
      why = this.m_tripped;
    } else if !IsDefined(this.m_host) {
      why = "no DamageDigitsGameController on the HUD layer";
    } else if !this.HostShown() {
      why = "the game hides its damage numbers' widget";
    } else if !IsDefined(this.m_projected) {
      let root = this.m_host.GetRootCompoundWidget();
      if IsDefined(root) {
        let canvas = new inkCanvas();
        canvas.SetName(n"tandem_nameplates_projected");
        canvas.SetAnchor(inkEAnchor.Fill);
        canvas.SetInteractive(false);
        canvas.Reparent(root);
        this.m_projected = canvas;
        let size = root.GetSize();
        this.m_hostWidth = size.X > 0.0 ? size.X : this.m_width;
        this.m_hostHeight = size.Y > 0.0 ? size.Y : this.m_height;
      } else {
        why = "the damage numbers' controller has no root to draw under";
      }
    }
    let path = Equals(why, "") ? s"the engine's screen projection (carried by DamageDigitsGameController, its root \(RoundF(this.m_hostWidth)) x \(RoundF(this.m_hostHeight)), slot '\(NameToString(this.m_slot))')" : s"our own projection (\(why))";
    if NotEquals(path, this.m_path) {
      this.m_path = path;
      this.m_pathSince = this.m_now;
      this.m_pathTold = false;
      this.m_pathTicks = 0;
      TandemNative.Log(s"hud: nameplates placed by \(path)");
      if Equals(why, "") {
        TandemDegraded.Over("nameplate projection");
      }
    }
    // Our own projection is the lesser path (degradations.md), told once it
    // has lasted 5 s: the game hides the damage numbers' widget for a
    // moment around a loading screen or a menu (2 s, 2026-11-22), which is
    // not a degradation.
    // (Counted in ticks of ours, not seconds: a loading screen stops the
    // ticks, and its seconds are not the widget's absence: regroup, 2026-11-22.)
    if NotEquals(why, "") {
      this.m_pathTicks += 1;
    }
    // The game hiding its damage numbers (downed, a menu, a loading screen,
    // a scene: respawn-viktor and regroup, 2026-11-22) is the HUD's own
    // state, not the engine path failing: our plates follow it either way.
    let hidden = Equals(why, "the game hides its damage numbers' widget");
    if NotEquals(why, "") && !hidden && !this.m_pathTold && this.m_pathTicks >= 100 && this.m_now - this.m_pathSince >= 5.0 {
      this.m_pathTold = true;
      TandemDegraded.State("nameplate projection", why);
    }
    if NotEquals(why, "") {
      this.Unproject();
    }
    return Equals(why, "");
  }

  // One projection of `body`: its slot lifted by `lift`, or the world point
  // `at` when it has no such slot.
  private func ProjectionOf(body: ref<GameObject>, component: CName, slot: CName, lift: Float, at: Vector4) -> ref<TandemPlateAnchor> {
    let anchor = new TandemPlateAnchor();
    let window = this.m_width * this.m_scale;
    anchor.toHost = window > 0.0 ? this.m_hostWidth / window : 1.0;
    // (Every field set: the VM does not clear a local.)
    let data: inkScreenProjectionData;
    if IsNameValid(slot) {
      data.entity = body;
      data.fixedWorldOffset = Vector4(0.0, 0.0, lift, 0.0);
    } else {
      data.entity = null;
      data.fixedWorldOffset = Vector4(0.0, 0.0, 0.0, 0.0);
    }
    data.slotComponentName = component;
    data.slotName = slot;
    data.slotFallbackName = slot;
    data.staticWorldPosition = at;
    data.userData = anchor;
    data.adjustWithDistance = false;
    data.extraOffsetAtMaxDistance = Vector3(0.0, 0.0, 0.0);
    anchor.projection = this.m_host.TandemProject(data);
    if !IsDefined(anchor.projection) {
      return null;
    }
    anchor.projection.RegisterListener(anchor, n"OnProjected");
    anchor.projection.SetEnabled(true);
    return anchor;
  }

  // The engine follows `body` for this entry: its head (the slot the
  // marker sits in, else a point over its head) and its chest, 1 m lower. A
  // body seated in `car`: the car's marker slot (PlateHead), no chest (the
  // body's own, ours, says whether it is in the frame).
  private func Anchor(entry: ref<TandemPartyEntry>, body: ref<GameObject>, feet: Vector4, car: ref<VehicleObject>, head: Vector4) -> Void {
    let target = body;
    if IsDefined(car) {
      target = car;
    }
    let chest = feet;
    chest.Z += 1.0;
    if IsDefined(entry.head) && entry.anchoredTo == target {
      if entry.fixed {
        entry.head.projection.SetStaticWorldPosition(head);
        if IsDefined(entry.chest) {
          entry.chest.projection.SetStaticWorldPosition(chest);
        }
      }
      return;
    }
    this.Unanchor(entry);
    if IsDefined(car) {
      this.AnchorOnCar(entry, car, head);
      return;
    }
    let slot = n"None";
    let component = n"None";
    let height = 2.0;
    let transform: WorldTransform; // assigned on every path: read only when GetSlotTransform filled it
    let slots = body.GetUISlotComponent();
    if IsNameValid(this.m_slot) && IsDefined(slots) && slots.GetSlotTransform(this.m_slot, transform) {
      slot = this.m_slot;
      component = slots.GetName();
      let there = WorldPosition.ToVector4(WorldTransform.GetWorldPosition(transform));
      height = there.Z - feet.Z;
      // Measured on a body that lies (downed), sits or is mid-jump, the
      // slot's height above the feet is no standing one, and the lift from
      // it put the plate at the top of the screen once the body stood
      // (respawn-point, 2026-11-22): a standing chest's or the usual one.
      if height < 1.0 || height > 1.8 {
        height = 1.35;
      }
    }
    // The slot sits where the game hangs a marker (roleMappin: at the chest,
    // 2026-11-22: the plate drew on Panam's chest); the plate goes 2 m above
    // the feet, as our own projection and the world point put it.
    entry.head = this.ProjectionOf(body, component, slot, 2.0 - height, head);
    if !IsDefined(entry.head) {
      this.m_tripped = "RegisterScreenProjection gave nothing";
      return;
    }
    entry.chest = this.ProjectionOf(body, component, slot, 1.0 - height, chest);
    this.m_host.TandemWake();
    entry.anchoredTo = body;
    entry.slot = slot;
    entry.fixed = !IsNameValid(slot);
    entry.apart = -1.0;
    entry.apartSince = -1.0;
    entry.woken = false;
    let how = entry.fixed ? s"no slot '\(NameToString(this.m_slot))' on the body: a world point over its head, moved each tick" : s"slot '\(NameToString(slot))' of '\(NameToString(component))', \(FloatToStringPrec(height, 2)) m above the feet";
    TandemNative.Log(s"hud: player \(entry.player)'s nameplate anchored by the engine: \(how)");
  }

  // (Anchor) a seated body's plate on its car's marker slot, followed by
  // the engine as the car moves; a car without it: the world point, moved
  // each tick.
  private func AnchorOnCar(entry: ref<TandemPartyEntry>, car: ref<VehicleObject>, head: Vector4) -> Void {
    let slot = n"None";
    let component = n"None";
    let slots = TandemPartyHud.MarkerSlots(car);
    if IsDefined(slots) {
      slot = TandemPartyHud.CarSlot();
      component = slots.GetName();
    }
    entry.head = this.ProjectionOf(car, component, slot, 0.0, head);
    if !IsDefined(entry.head) {
      this.m_tripped = "RegisterScreenProjection gave nothing";
      return;
    }
    this.m_host.TandemWake();
    entry.anchoredTo = car;
    entry.slot = slot;
    entry.fixed = !IsNameValid(slot);
    entry.apart = -1.0;
    entry.apartSince = -1.0;
    entry.woken = false;
    let how = entry.fixed ? s"seated, no marker slot on the car (its slot components: \(TandemPartyHud.SlotComponentNames(car))): a world point moved each tick" : s"seated: slot '\(NameToString(slot))' of '\(NameToString(component))' of the car, where its marker hangs";
    TandemNative.Log(s"hud: player \(entry.player)'s nameplate anchored by the engine: \(how)");
  }

  // The slot the game hangs a car's marker on (your car's, ours on a
  // partner's car: Markers.reds), at its roof.
  public static func CarSlot() -> CName {
    return n"vehMappin";
  }

  // The car's slot component that holds its marker slot: the UI slots
  // component on most bodies; on a car another one (a Lexington copy's UI
  // slots had none, platecheck2 2026-12-23, while the game's own marker hung
  // on its roof): the first slot component that has it. None: null.
  public static func MarkerSlots(car: ref<GameObject>) -> ref<SlotComponent> {
    if !IsDefined(car) {
      return null;
    }
    let transform: WorldTransform; // assigned on every path: read only when GetSlotTransform filled it
    let ui = car.GetUISlotComponent();
    if IsDefined(ui) && ui.GetSlotTransform(TandemPartyHud.CarSlot(), transform) {
      return ui;
    }
    let components = car.GetComponents();
    for component in components {
      let slots = component as SlotComponent;
      if IsDefined(slots) && slots.GetSlotTransform(TandemPartyHud.CarSlot(), transform) {
        return slots;
      }
    }
    return null;
  }

  // (the log) the names of a body's slot components.
  public static func SlotComponentNames(car: ref<GameObject>) -> String {
    let names = "";
    let components = car.GetComponents();
    for component in components {
      if IsDefined(component as SlotComponent) {
        names += StrLen(names) > 0 ? s", \(NameToString(component.GetName()))" : NameToString(component.GetName());
      }
    }
    return StrLen(names) > 0 ? names : "none";
  }

  // Where the nameplate hangs: over the head of a body on foot (`above`,
  // TandemPresence.PlatePoint); over a seated one, the car's marker slot (`roof`, read: `onRoof`), where our
  // marker hangs too. 2 m above a seated body's origin stood about a metre
  // over the roof: behind a chase camera, at the road's vanishing point
  // ahead of the car (ride-4, gunfight, 2026-12-23).
  public static func PlateHead(above: Vector4, onRoof: Bool, roof: Vector4) -> Vector4 {
    if onRoof {
      return Vector4(roof.X, roof.Y, roof.Z, 1.0);
    }
    return above;
  }

  // Over the head of `body`, wherever its pose puts it (the Head slot, as
  // the senses read it), else 2 m above `feet`.
  private func HeadOf(entry: ref<TandemPartyEntry>, body: ref<GameObject>, feet: Vector4) -> Vector4 {
    let head = Vector4(0.0, 0.0, 0.0, 0.0);
    let known = false;
    if IsDefined(body) {
      if entry.headBody != body {
        entry.headBody = body;
        entry.headSlot = IPositionProvider.CreateSlotPositionProvider(body, n"Head");
      }
      known = IsDefined(entry.headSlot) && entry.headSlot.CalculatePosition(head);
    }
    let above = TandemPresence.PlatePoint(feet, head, known);
    let low = above.Z - feet.Z < 1.2;
    if NotEquals(low, entry.low) {
      entry.low = low;
      TandemNative.Log(s"hud: player \(entry.player)'s nameplate \(low ? "down with its head" : "over its head again"), \(FloatToStringPrec(above.Z - feet.Z, 2)) m above the feet");
    }
    return above;
  }

  // The slot component that holds `car`'s marker slot (MarkerSlots), kept
  // while the partner sits in that car: a car whose UI slots have none had
  // all its components copied and walked every frame.
  public static func CarSlots(entry: ref<TandemPartyEntry>, car: ref<GameObject>, now: Float) -> ref<SlotComponent> {
    if entry.carSlotsOf != car || !IsDefined(entry.carSlots) && AbsF(now - entry.carSlotsAt) >= 1.0 {
      entry.carSlotsOf = car;
      entry.carSlotsAt = now;
      entry.carSlots = TandemPartyHud.MarkerSlots(car);
    }
    return entry.carSlots;
  }

  // A seated partner shows no nameplate (core's SeatedPlateHidden) as the
  // marker on its car's roof names it: with markers off (`markers`), only in
  // our own car.
  public static func CarHides(seated: Bool, inOurCar: Bool, markers: Bool, far: Float) -> Bool {
    return (markers || inOurCar) && TandemPresence.SeatedPlateHidden(seated, inOurCar, far);
  }

  // (Tick) the car `body` is seated in (none on foot), and its marker
  // slot's place in `roof` when it has one.
  private func SeatedCar(entry: ref<TandemPartyEntry>, body: ref<GameObject>, out roof: Vector4, out onRoof: Bool) -> ref<VehicleObject> {
    onRoof = false;
    let car: wref<VehicleObject>;
    if !IsDefined(body) || !VehicleComponent.GetVehicle(this.m_game, body.GetEntityID(), car) || !IsDefined(car) {
      entry.carSlotsOf = null;
      entry.carSlots = null;
      return null;
    }
    let transform: WorldTransform; // assigned on every path: read only when GetSlotTransform filled it
    let slots = TandemPartyHud.CarSlots(entry, car, this.m_now);
    if IsDefined(slots) && slots.GetSlotTransform(TandemPartyHud.CarSlot(), transform) {
      roof = WorldPosition.ToVector4(WorldTransform.GetWorldPosition(transform));
      onRoof = true;
    }
    return car;
  }

  private func Unlisten(anchor: ref<TandemPlateAnchor>) -> Void {
    if !IsDefined(anchor) || !IsDefined(anchor.projection) {
      return;
    }
    anchor.plate = null;
    anchor.projection.UnregisterListener(anchor, n"OnProjected");
    anchor.projection.SetEnabled(false);
    if IsDefined(this.m_host) {
      this.m_host.TandemUnproject(anchor.projection);
    }
    anchor.projection = null;
  }

  private func Unanchor(entry: ref<TandemPartyEntry>) -> Void {
    this.PlateUnder(entry, false);
    this.Unlisten(entry.head);
    this.Unlisten(entry.chest);
    entry.head = null;
    entry.chest = null;
    entry.anchoredTo = null;
    entry.apart = -1.0;
    entry.apartSince = -1.0;
  }

  // The plate under the carrier's root, where the engine's listener places
  // it, or back under our own canvas.
  private func PlateUnder(entry: ref<TandemPartyEntry>, engine: Bool) -> Void {
    if Equals(entry.byEngine, engine) {
      return;
    }
    entry.byEngine = engine;
    if !IsDefined(entry.plate) {
      return;
    }
    if engine {
      entry.plate.Reparent(this.m_projected);
      entry.plate.SetMargin(inkMargin(TandemPlateAnchor.Inside(entry.head.x, entry.head.half, entry.head.wide), entry.head.y, 0.0, 0.0));
      entry.head.plate = entry.plate;
    } else {
      if IsDefined(entry.head) {
        entry.head.plate = null;
      }
      entry.plate.SetVisible(false);
      entry.plate.Reparent(this.m_plates);
    }
  }

  // The engine's place for the head against ours, when ours has the head
  // well inside the frame: never told, off screen, or a quarter of the
  // screen's height away, its controller is woken after 1 s (it sleeps
  // between hits) and the engine's projection given up after 3 s.
  private func Compare(entry: ref<TandemPartyEntry>, now: Float) -> Void {
    let window = this.m_width * this.m_scale;
    if IsDefined(entry.head) && window > 0.0 {
      entry.head.toHost = this.m_hostWidth / window;
    }
    let inside = entry.ownSeen && entry.ownX > 0.15 && entry.ownX < 0.85 && entry.ownY > 0.15 && entry.ownY < 0.85;
    let wrong = false;
    entry.apart = -1.0;
    if entry.head.updates == 0 {
      wrong = inside;
    } else {
      let dx = entry.head.x - entry.ownX * this.m_hostWidth;
      let dy = entry.head.y - entry.ownY * this.m_hostHeight;
      entry.apart = SqrtF(dx * dx + dy * dy);
      wrong = inside && (!entry.head.inScreen || entry.apart > 0.25 * this.m_hostHeight);
    }
    if !wrong {
      entry.apartSince = -1.0;
      entry.woken = false;
      return;
    }
    if entry.apartSince < 0.0 {
      entry.apartSince = now;
      return;
    }
    let what = entry.head.updates == 0 ? "never told" : s"at \(RoundF(entry.head.x)) \(RoundF(entry.head.y)) (in screen \(entry.head.inScreen)), ours at \(RoundF(entry.ownX * this.m_hostWidth)) \(RoundF(entry.ownY * this.m_hostHeight))";
    if now - entry.apartSince >= 1.0 && !entry.woken {
      entry.woken = true;
      this.m_host.TandemWake();
      TandemNative.Log(s"hud: the engine's projection of player \(entry.player) \(what): its controller woken");
    }
    if now - entry.apartSince >= 3.0 && this.m_projection == 0 {
      this.m_tripped = s"the engine's projection of player \(entry.player) \(what) for 3 s";
    }
  }

  // (test query nameplate car) The plate of a seated partner against the car
  // its body is mounted in, where the picture shows both: measured from the
  // car's own place on the ground, never from the point the plate hangs on.
  // script logic: a test query's reading of what is on screen, decides nothing
  private func OverCar(entry: ref<TandemPartyEntry>) -> String {
    let system = TandemSystem.Of(this.m_game);
    let body = IsDefined(system) ? system.PuppetOf(entry.player) : null;
    let car: wref<VehicleObject>;
    if !IsDefined(body) || !VehicleComponent.GetVehicle(this.m_game, body.GetEntityID(), car) || !IsDefined(car) {
      return "in no car";
    }
    let ground = car.GetWorldPosition();
    let metre = ground;
    metre.Z += 1.0;
    let foot = TandemPresence.Project(this.m_eye, this.m_eyeForward, this.m_eyeRight, this.m_eyeHalf, this.m_fovVertical, this.m_aspect, ground);
    let top = TandemPresence.Project(this.m_eye, this.m_eyeForward, this.m_eyeRight, this.m_eyeHalf, this.m_fovVertical, this.m_aspect, metre);
    if !top.visible {
      return "its car out of view";
    }
    let engine = entry.byEngine && IsDefined(entry.head) && this.m_hostWidth > 0.0 && this.m_hostHeight > 0.0;
    let x = engine ? entry.head.x / this.m_hostWidth : entry.ownX;
    let y = engine ? entry.head.y / this.m_hostHeight : entry.ownY;
    return TandemPartyHud.OverText(x, y, foot.x, foot.y, top.y, this.m_windowWidth, this.m_windowHeight);
  }

  // How far a point of the picture (0..1) is beside and over another, in
  // metres at that one's distance: `topY`, the point 1 m over it.
  public static func OverText(x: Float, y: Float, footX: Float, footY: Float, topY: Float, wide: Float, high: Float) -> String {
    let metre = (footY - topY) * high;
    if metre < 1.0 {
      return "its car too far to measure";
    }
    let beside = AbsF(x - footX) * wide / metre;
    let over = (footY - y) * high / metre;
    return s"\(FloatToStringPrec(beside, 2)) m beside and \(FloatToStringPrec(over, 2)) m over its car, \(RoundF(metre)) px a metre";
  }

  // (test query nameplate [path|apart|car] [player N]) Where a player's
  // nameplate is and what placed it, both projections of the same tick:
  // path: engine, script; apart: the engine's from ours, percent of the
  // screen's height (none: ours placed it).
  public func PlateQuery(whose: Uint32, part: String) -> String {
    for entry in this.m_entries {
      if whose == 0u || entry.player == whose {
        let on = entry.plateNow ? "on" : "off";
        if Equals(part, "path") {
          return entry.byEngine ? "engine" : "script";
        }
        if Equals(part, "car") {
          return s"plate \(on), \(this.OverCar(entry))";
        }
        if Equals(part, "apart") {
          return entry.byEngine && entry.apart >= 0.0 ? FloatToStringPrec(100.0 * entry.apart / this.m_hostHeight, 2) : "none";
        }
        if !entry.byEngine {
          return s"script \(RoundF(entry.ownX * this.m_windowWidth)) \(RoundF(entry.ownY * this.m_windowHeight)) of \(RoundF(this.m_windowWidth)) x \(RoundF(this.m_windowHeight)) px, in view \(entry.ownSeen), plate \(on)";
        }
        let anchor = entry.head;
        let within = anchor.x >= 0.0 && anchor.x <= this.m_hostWidth && anchor.y >= 0.0 && anchor.y <= this.m_hostHeight;
        return s"engine \(RoundF(anchor.x)) \(RoundF(anchor.y)) of \(RoundF(this.m_hostWidth)) x \(RoundF(this.m_hostHeight)), within \(within), in screen \(anchor.inScreen), uv \(FloatToStringPrec(anchor.uvX, 2)) \(FloatToStringPrec(anchor.uvY, 2)), distance \(FloatToStringPrec(anchor.distance, 1)) (ours \(FloatToStringPrec(entry.ownFar, 1)) m), slot '\(NameToString(entry.slot))', told \(anchor.updates) times; ours \(RoundF(entry.ownX * this.m_hostWidth)) \(RoundF(entry.ownY * this.m_hostHeight)), in view \(entry.ownSeen); apart \(RoundF(entry.apart)) units (\(RoundF(entry.apart * this.m_scale)) px, \(FloatToStringPrec(100.0 * entry.apart / this.m_hostHeight, 2)) % of the height), plate \(on)";
      }
    }
    return "none";
  }

  // The game hides its whole HUD (cinematic camera, the empty context, a
  // taxi ride...): every module we follow is hidden. One module turned off
  // in the game's settings does not count.
  private func GameHudHidden() -> Bool {
    if ArraySize(this.m_modules) == 0 {
      return false;
    }
    for module in this.m_modules {
      if IsDefined(module) && module.IsVisible() {
        return false;
      }
    }
    return true;
  }

  // A HUD unit in the game window's pixels: the HUD is 2160 units tall
  // (3840 wide on a screen narrower than 16:9). The HUD layer's virtual
  // window, where our widgets are, is in pixels: at 1280 x 720 the list
  // was drawn three times too large, 96 340 at mid-screen (two games,
  // 2026-11-21).
  public static func WindowScale(game: GameInstance) -> Float {
    let window = GameInstance.GetUISystem(game).GetCurrentWindowSize();
    if window.X <= 0.0 || window.Y <= 0.0 {
      return 1.0;
    }
    return MinF(window.X / 3840.0, window.Y / 2160.0);
  }

  // The window, the scale, and the HUD's size in its own units (3840 x
  // 2160 at 16:9, wider at 21:9, taller at 16:10) with the screen's aspect.
  private func Measure() -> Void {
    let ui = GameInstance.GetUISystem(this.m_game);
    let window = ui.GetCurrentWindowSize();
    this.m_inverse = ui.GetInverseUIScale();
    if window.X > 0.0 && window.Y > 0.0 {
      this.m_scale = TandemPartyHud.WindowScale(this.m_game);
      this.m_windowWidth = window.X;
      this.m_windowHeight = window.Y;
      this.m_aspect = window.X / window.Y;
      this.m_width = window.X / this.m_scale;
      this.m_height = window.Y / this.m_scale;
    } else {
      this.m_scale = 1.0;
      this.m_windowWidth = 3840.0;
      this.m_windowHeight = 2160.0;
      this.m_aspect = 16.0 / 9.0;
      this.m_width = 3840.0;
      this.m_height = 2160.0;
    }
  }

  // Where the list goes this frame, compact or not, shown or not.
  private func Layout(linked: Int32) -> Void {
    this.Measure();
    let call = this.Forced(0, this.HoloCall());
    let boss = this.Forced(1, IsDefined(this.m_boss) && this.m_boss.IsVisible());
    let choices = this.Forced(2, this.Choices());
    let compact = call || choices;
    let left = call ? this.m_callLeft : this.m_left;
    let top = call ? this.m_callTop : this.m_top;
    let why = "";
    if !TandemSettings.PartyHud() {
      why = "party_hud off";
    } else if top + Cast<Float>(linked) * TandemPartyHud.EntryHeight(compact) > this.m_height - TandemPartyHud.BottomClear() {
      why = "no room";
    }
    this.m_compact = compact;
    this.m_listOn = Equals(why, "");
    this.m_root.SetScale(Vector2(this.m_scale, this.m_scale));
    this.m_root.SetMargin(inkMargin(left * this.m_scale, top * this.m_scale, 0.0, 0.0));
    let place = call ? "below the holocall" : "under the health bar";
    let yields = (call ? ", holocall up" : "") + (choices ? ", choice hub up" : "") + (boss ? ", boss bar up (top centre: nothing to yield)" : "");
    let layout = s"\(place) (\(compact ? "compact" : "full")) at \(left) \(top), HUD \(RoundF(this.m_width)) x \(RoundF(this.m_height)) drawn at \(this.m_scale) (window \(RoundF(this.m_windowWidth)) x \(RoundF(this.m_windowHeight)), the game's inverse UI scale \(this.m_inverse))\(yields)";
    if NotEquals(layout, this.m_layout) {
      this.m_layout = layout;
      TandemNative.Log(s"hud: layout \(layout)");
    }
    if NotEquals(why, this.m_listWhy) {
      this.m_listWhy = why;
      TandemNative.Log(Equals(why, "") ? "hud: party list shown" : s"hud: party list hidden (\(why))");
    }
  }

  // ---- every frame of the session ----

  // Why the HUD of ours is hidden now ("": it is shown).
  private func Hidden(you: Uint32, count: Int32, now: Float) -> String {
    this.m_tier = 0;
    if you == 0u || count == 0 {
      return "no session";
    }
    this.Scan(now);
    if this.Forced(3, this.GameHudHidden()) {
      return "the game's HUD is hidden";
    }
    let presence = TandemPresenceSync.Of(this.m_game);
    if GameInstance.GetPhotoModeSystem(this.m_game).IsPhotoModeActive() || (IsDefined(presence) && presence.InPhotoMode()) {
      return "photo mode";
    }
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return "no player";
    }
    let psm = GameInstance.GetBlackboardSystem(this.m_game).GetLocalInstanced(player.GetEntityID(), GetAllBlackboardDefs().PlayerStateMachine);
    if IsDefined(psm) {
      this.m_tier = psm.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier);
    }
    if this.m_tier >= 3 {
      return "cinematic";
    }
    let braindance = GameInstance.GetBlackboardSystem(this.m_game).Get(GetAllBlackboardDefs().Braindance);
    if IsDefined(braindance) && braindance.GetBool(GetAllBlackboardDefs().Braindance.IsActive) {
      return "braindance";
    }
    return "";
  }

  private func Apply() -> Void {
    if !IsDefined(this.m_root) {
      return;
    }
    let photo = GameInstance.GetPhotoModeSystem(this.m_game).IsPhotoModeActive();
    let presence = TandemPresenceSync.Of(this.m_game);
    if IsDefined(presence) && presence.InPhotoMode() {
      photo = true;
    }
    let show = this.m_visible && !photo;
    this.m_root.SetVisible(show && this.m_listOn);
    this.m_plates.SetVisible(show);
    if IsDefined(this.m_projected) {
      this.m_projected.SetVisible(show);
    }
  }

  // test reset: the layout, the list's state and the game's modules are
  // said again (scenarios read them, a session keeps them).
  public func ResayForTests() -> Void {
    this.m_layout = "";
    this.m_listWhy = "-";
    this.m_modulesLogged = -1;
    this.m_why = "-";
    // The path chosen again from the start, and said again.
    this.m_projection = 0;
    this.m_tripped = "";
    this.m_path = "-";
    this.m_slot = n"roleMappin";
    this.Unproject();
    // The test commands' forced cases back to the game's word (a failed
    // hud-layout left a holocall and a choice hub forced up).
    let i = 0;
    while i < ArraySize(this.m_force) {
      this.m_force[i] = -1;
      i += 1;
    }
  }

  public func Tick(now: Float, system: ref<TandemSystem>, you: Uint32) -> Void {
    this.m_now = now;
    let players = system.PuppetPlayers();
    let why = this.Hidden(you, ArraySize(players), now);
    if NotEquals(why, this.m_why) {
      this.m_why = why;
      TandemNative.Log(Equals(why, "") ? s"hud: party shown (\(ArraySize(players)) partners)" : s"hud: party hidden (\(why))");
    }
    this.m_visible = Equals(why, "");
    if you == 0u || ArraySize(players) == 0 || !this.Build() {
      this.Apply();
      return;
    }
    let linkedCount = 0;
    for player in players {
      if TandemCommsNative.LinkState(player) == 3 {
        linkedCount += 1;
      }
    }
    this.Layout(linkedCount);
    this.Apply();
    if !this.m_visible {
      return;
    }
    let cameras = GameInstance.GetCameraSystem(this.m_game);
    let camera = this.CameraPosition(cameras);
    let forward = cameras.GetActiveCameraForward();
    let right = cameras.GetActiveCameraRight();
    // GetActiveCameraFOV is the vertical angle (vanilla's own fallback for
    // it is 0.89 rad, 51 degrees: the height of an 80 degree wide 16:9
    // frame). Bearing wants half the horizontal one.
    let half = Deg2Rad(cameras.GetActiveCameraFOV()) * 0.5;
    if half <= 0.01 {
      half = this.m_fovVertical ? 0.445 : Deg2Rad(40.0);
    }
    let wide = this.m_fovVertical ? TandemPartyHud.HorizontalHalf(half, this.m_aspect) : half;
    this.m_eye = camera;
    this.m_eyeForward = forward;
    this.m_eyeRight = right;
    this.m_eyeHalf = half;
    let story = TandemStorySystem.Get(this.m_game);
    let away = TandemElsewhere.Get(this.m_game);
    let revive = TandemRevive.Of(this.m_game);
    let paused = TandemNative.PausedPlayers();
    let silent = TandemNative.SilentPlayers();
    // The settings page's choice, read as it changes.
    let plates = TandemSettings.NameplateMode();
    let engine = this.Engine();
    let ourCar: wref<VehicleObject>;
    VehicleComponent.GetVehicle(this.m_game, GetPlayer(this.m_game), ourCar);
    for player in players {
      let body = system.PuppetOf(player);
      let entry = this.Entry(player);
      let known = IsDefined(away) ? away.Find(player) : null;
      let place = IsDefined(known) ? known.place : 0;
      let flags = TandemPresence.Flags(player);
      // A remote view (RemoteView.reds): its body stands, its eyes are on a
      // camera, a turret or a car; the entry says which (status 6, `place`
      // its sort then).
      let sort = TandemRemoteView.SortOf(player);
      let status = TandemPresence.Status(TandemNative.RemoteLife(player), place, IsDefined(story) ? story.TierOf(player) : 0, IsDefined(story) ? story.StoryFlagsOf(player) : 0, ArrayContains(paused, player), flags, sort >= 0, ArrayContains(silent, player));
      if status == 6 {
        place = sort;
      }
      let health = TandemPresence.Health(player);
      if health < 0.0 {
        health = 1.0; // never heard: an older game, or a mock player that says nothing
      }
      if status == 1 || status == 2 {
        health = 0.0;
      }
      // Linked (both consent, comms.md): its entry and its health; else its
      // name over the head alone.
      let linked = TandemCommsNative.LinkState(player) == 3;
      entry.root.SetVisible(linked);
      entry.root.SetMargin(inkMargin(0.0, 0.0, 0.0, this.m_compact ? 12.0 : 28.0));
      let left = IsDefined(revive) ? revive.HoldLeft(player) : -1.0;
      entry.Say(entry.name, 0, TandemPartyHud.NameOf(player));
      entry.bar.SetSize(Vector2(TandemPartyHud.BarWidth() * ClampF(health, 0.0, 1.0), 10.0));
      let text = TandemPartyHud.StateText(status, place, left);
      let stage = this.Wanted(entry, player, now);
      if StrLen(text) == 0 && stage > 0 && !this.m_starArt {
        text = TandemText.F("Party-Wanted", s"\(stage)");
      }
      let abilities = TandemNative.TimeAbilities(player);
      let doing = this.SayDoing(entry, TandemPartyHud.DoingKey(status, flags, abilities));
      if StrLen(text) == 0 {
        text = doing;
      }
      entry.Say(entry.state, 1, text);
      let timed = status == 1 && left >= 0.0;
      entry.state.SetVisible(!timed && StrLen(text) > 0);
      entry.Say(entry.time, 2, timed ? text : "");
      entry.time.SetVisible(timed);

      // Where they are: the body here, hidden or not (a V elsewhere has
      // its body where it was left). A body just spawned stands at the
      // world's origin until it is put in place: their own position then.
      let where = IsDefined(body) ? body.GetWorldPosition() : TandemNative.RemotePosition(player);
      if IsDefined(body) && Vector4.IsZero(where) {
        where = TandemNative.RemotePosition(player);
      }
      let bearing = TandemPresence.Bearing(camera, forward, wide, where);
      let hiddenBody = TandemVisibility.IsHidden(this.m_game, player);
      // Seen: the chest or the head inside the frame (the feet of a body a
      // few metres away are below its bottom edge).
      let chest = where;
      chest.Z += 1.0;
      let roof = Vector4(0.0, 0.0, 0.0, 1.0);
      let onRoof = false;
      let car = this.SeatedCar(entry, body, roof, onRoof);
      let head = TandemPartyHud.PlateHead(this.HeadOf(entry, body, where), onRoof, roof);
      let point = TandemPresence.Project(camera, forward, right, half, this.m_fovVertical, this.m_aspect, head);
      let atChest = TandemPresence.Project(camera, forward, right, half, this.m_fovVertical, this.m_aspect, chest);
      let headSeen = point.visible;
      let seen = point.visible || atChest.visible;
      // (The fade stays on our own distance: the engine's distanceToCamera
      // is only logged until its unit is seen, test query nameplate.)
      let far = bearing.distance;
      entry.ownFar = far;
      entry.ownX = point.x;
      entry.ownY = point.y;
      entry.ownSeen = point.visible;
      // The engine's word for it, once it has told the head's place (ours
      // until then, and when it is given up).
      if engine && IsDefined(body) {
        this.Anchor(entry, body, where, car, head);
      } else {
        this.Unanchor(entry);
      }
      let placed = IsDefined(entry.head) && entry.head.updates > 0;
      // (Compared only as near as one is drawn: at 185 m, a partner just put
      // far away, the engine told no place for 3 s, and our own was taken for
      // the rest of the session, 2026-12-28.)
      if IsDefined(entry.head) {
        if TandemPresence.NameplateOpacity(far, plates) > 0.0 || TandemPresence.StandingSign(status, far) > 0.0 {
          this.Compare(entry, now);
        } else {
          entry.apart = -1.0;
          entry.apartSince = -1.0;
          entry.woken = false;
        }
      }
      this.PlateUnder(entry, placed);
      if placed {
        headSeen = entry.head.inScreen;
        seen = headSeen || atChest.visible;
        if IsDefined(entry.chest) && entry.chest.updates > 0 {
          seen = headSeen || entry.chest.inScreen;
        }
      }
      let off = !seen || hiddenBody;
      entry.where.SetVisible(linked && off && !this.m_compact);
      // The distance written: the one every display shows (Markers.reds,
      // DistanceTo: from our V to where the session has them), not the
      // camera's to the body; the arrow keeps the camera's bearing.
      let shownFar = TandemMarkers.DistanceTo(this.m_game, player);
      let metres = TandemPresence.RoundedMetres(shownFar >= 0.0 ? shownFar : bearing.distance);
      if linked && off {
        entry.arrow.SetRotation(Rad2Deg(bearing.angle));
        entry.distance.SetText(metres < 1000 ? TandemText.F("Party-Metres", s"\(metres)") : TandemText.F("Party-Kilometres", s"\(metres / 1000).\((metres % 1000) / 100)"));
      }

      // The nameplate, over the head (point): near, always (only the near
      // ones while our V talks), or off.
      let mode = plates;
      if mode == 1 && this.m_tier >= 2 {
        mode = 0;
      }
      let opacity = TandemPresence.NameplateOpacity(far, mode);
      // The sign of a V standing in a menu or a remote view (core decides).
      let sign = TandemPresence.StandingSign(status, far);
      // A V seated in a car (or riding along on one, as its marker): none
      // in ours or near, its roof marker names it (core decides).
      let holder: wref<VehicleObject> = car;
      if !IsDefined(holder) {
        holder = TandemMarkers.CarrierCar(this.m_game, player);
      }
      let seated = IsDefined(holder);
      let inOurCar = seated && IsDefined(ourCar) && holder.GetEntityID() == ourCar.GetEntityID();
      let carHides = TandemPartyHud.CarHides(seated, inOurCar, TandemSettings.Markers(), far);
      // (Nor over the eyes we look through.)
      let ourEyes = TandemStorySystem.LooksThrough(this.m_game, player);
      let plateOn = IsDefined(body) && !hiddenBody && !ourEyes && headSeen && (opacity > 0.0 || sign > 0.0) && status != 3 && !carHides;
      if NotEquals(carHides, entry.carHides) {
        entry.carHides = carHides;
        TandemNative.Log(carHides ? s"hud: player \(player)'s nameplate left to its car's marker (\(inOurCar ? "in our car" : "seated near"))" : s"hud: player \(player)'s nameplate no longer held by a car");
      }
      let signOn = plateOn && sign > 0.0;
      entry.plate.SetVisible(plateOn);
      entry.plateNow = plateOn && opacity > 0.0;
      entry.markerOff = TandemPresence.MarkerHidden(plateOn, seated, seen && !hiddenBody && IsDefined(body), far);
      entry.plateIcon.SetVisible(TandemSettings.Markers());
      entry.plateName.SetVisible(opacity > 0.0);
      entry.plateFar.SetVisible(opacity > 0.0);
      entry.plateSign.SetVisible(signOn);
      if signOn {
        entry.Say(entry.plateSign, 3, TandemPartyHud.StateText(status, place, left));
      }
      if NotEquals(signOn, entry.signOn) {
        entry.signOn = signOn;
        let said = TandemPartyHud.StateText(status, place, left, true);
        TandemNative.Log(signOn ? s"hud: player \(player)'s sign shown [\(said)]" : s"hud: player \(player)'s sign gone");
      }
      if plateOn {
        // A sign alone (nameplates off) at its full size up close.
        let scale = opacity > 0.0 ? TandemPresence.NameplateScale(far, mode) : 1.0;
        opacity = MaxF(opacity, sign);
        if placed {
          // Under the carrier's root: its units, its scale; the place is
          // the engine's listener's (TandemPlateAnchor.OnProjected).
          entry.plate.SetScale(Vector2(scale, scale));
          entry.head.half = entry.plate.GetDesiredWidth() * scale * 0.5;
          entry.head.wide = this.m_hostWidth;
        } else {
          entry.plate.SetMargin(inkMargin(TandemPlateAnchor.Inside(point.x * this.m_windowWidth, entry.plate.GetDesiredWidth() * scale * this.m_scale * 0.5, this.m_windowWidth), point.y * this.m_windowHeight, 0.0, 0.0));
          entry.plate.SetScale(Vector2(scale * this.m_scale, scale * this.m_scale));
        }
        entry.plate.SetOpacity(opacity);
        entry.Say(entry.plateName, 4, TandemPartyHud.NameOf(player));
        entry.plateIcon.SetTintColor(TandemMarkers.TintOf(player));
        if metres != entry.plateMetres {
          entry.plateMetres = metres;
          entry.plateFar.SetText(TandemMarkers.LabelText(Cast<Float>(metres)));
        }
      }

      // The log proves the state (scenarios read it): on a change of what
      // is shown, at most twice a second (a link change at once).
      let percent = Cast<Int32>(health * 100.0);
      let changed = status != entry.status || Equals(off, entry.inView) || NotEquals(plateOn, entry.plateOn) || AbsF(Cast<Float>(percent - entry.health)) >= 10.0 || (off && bearing.side != entry.side) || NotEquals(placed, entry.loggedEngine) || !entry.shown;
      let relinked = NotEquals(linked, entry.linked);
      if relinked || changed && now - entry.loggedAt >= 0.5 {
        entry.loggedAt = now;
        entry.shown = true;
        entry.status = status;
        entry.inView = !off;
        entry.plateOn = plateOn;
        entry.loggedEngine = placed;
        entry.linked = linked;
        entry.health = percent;
        entry.side = bearing.side;
        entry.metres = metres;
        this.Log(entry, TandemPartyHud.StateText(status, place, left, true));
      }
    }
  }

  // The active camera's position; our V's eyes when the camera system has
  // none (the transform is not left unset: AGENTS.md, value-type locals).
  private func CameraPosition(cameras: ref<CameraSystem>) -> Vector4 {
    let eyes = Vector4(0.0, 0.0, 0.0, 1.0);
    let player = GetPlayer(this.m_game);
    if IsDefined(player) {
      eyes = player.GetWorldPosition();
      eyes.Z += 1.7;
    }
    let frame = Transform.Create(eyes);
    if !IsDefined(cameras) || !cameras.GetActiveCameraWorldTransform(frame) {
      return eyes;
    }
    return Transform.GetPosition(frame);
  }

  // Half the horizontal field of view of a frame `aspect` wide (width /
  // height) whose half vertical angle is `half` (radians): the frame's
  // half width at a distance of 1 is tan(half) * aspect.
  public static func HorizontalHalf(half: Float, aspect: Float) -> Float {
    let w = TanF(half) * (aspect > 0.0 ? aspect : 16.0 / 9.0);
    // atan(w) = asin(w / sqrt(1 + w^2)), without relying on AtanF's
    // argument order.
    return AsinF(w / SqrtF(1.0 + w * w));
  }

  private func Log(entry: ref<TandemPartyEntry>, state: String) -> Void {
    let where = entry.inView ? "in view" : s"off screen (arrow side \(entry.side))";
    let plate = entry.plateOn ? "on" : "off";
    let by = entry.loggedEngine ? "the engine" : "our projection";
    TandemNative.Log(s"hud: player \(entry.player) \"\(TandemPartyHud.NameOf(entry.player))\" health \(entry.health) % status \(TandemPartyHud.StatusName(entry.status))\(StrLen(state) > 0 ? s" [\(state)]" : ""), \(entry.metres) m, \(where), nameplate \(plate), \(entry.linked ? "linked: in the party list" : "not linked: no entry"), placed by \(by)");
  }

  public static func StatusName(status: Int32) -> String {
    switch status {
      case 0:
        return "up";
      case 1:
        return "down";
      case 2:
        return "out";
      case 3:
        return "elsewhere";
      case 4:
        return "scene";
      case 5:
        return "menu";
      case 6:
        return "remote";
      case 7:
        return "silent";
      case 8:
        return "loading";
      default:
        return "?";
    }
  }

  // ---- developer commands (tools/game.sh cmd presence hud ...) ----

  public func Command(command: String, system: ref<TandemSystem>) -> Void {
    if StrBeginsWith(command, "at ") {
      // presence hud at X Y: where the party widget sits (HUD units).
      let rest = StrAfterFirst(command, "at ");
      this.m_left = StringToFloat(StrBeforeFirst(rest, " "));
      this.m_top = StringToFloat(StrAfterFirst(rest, " "));
      if IsDefined(this.m_root) {
        this.m_root.SetMargin(inkMargin(this.m_left * this.m_scale, this.m_top * this.m_scale, 0.0, 0.0));
      }
      TandemNative.Log(s"hud: party widget at \(this.m_left) \(this.m_top)");
    } else if Equals(command, "fov v") || Equals(command, "fov h") {
      this.m_fovVertical = Equals(command, "fov v");
      TandemNative.Log(s"hud: the camera's field of view read as \(this.m_fovVertical ? "vertical" : "horizontal")");
    } else if StrBeginsWith(command, "projection ") {
      // presence hud projection auto|engine|script: what places the
      // nameplates (engine: never given up for standing apart from ours).
      let asked = StrAfterFirst(command, "projection ");
      this.m_projection = Equals(asked, "engine") ? 1 : (Equals(asked, "script") ? 2 : 0);
      this.m_tripped = "";
      this.m_path = "-";
      TandemNative.Log(s"hud: projection asked: \(this.m_projection == 1 ? "engine" : (this.m_projection == 2 ? "script" : "auto"))");
    } else if StrBeginsWith(command, "slot ") {
      // presence hud slot NAME|none: the body slot the engine reads the
      // head from (none: the world point 2 m above the feet).
      let asked = StrAfterFirst(command, "slot ");
      this.m_slot = Equals(asked, "none") ? n"None" : StringToName(asked);
      this.m_path = "-";
      this.Unproject();
      TandemNative.Log(s"hud: the engine reads the head from slot '\(NameToString(this.m_slot))'");
    } else if StrBeginsWith(command, "call-at ") {
      // presence hud call-at X Y: where the list goes below a holocall.
      let rest = StrAfterFirst(command, "call-at ");
      this.m_callLeft = StringToFloat(StrBeforeFirst(rest, " "));
      this.m_callTop = StringToFloat(StrAfterFirst(rest, " "));
      TandemNative.Log(s"hud: below a holocall, the list goes at \(this.m_callLeft) \(this.m_callTop)");
    } else if this.ForceCommand(command) {
      return;
    } else if Equals(command, "camera") {
      // What the engine's own projection says of each puppet's head, next
      // to ours: one run settles the field of view's convention.
      let cameras = GameInstance.GetCameraSystem(this.m_game);
      let camera = this.CameraPosition(cameras);
      for player in system.PuppetPlayers() {
        let body = system.PuppetOf(player);
        if IsDefined(body) {
          let head = body.GetWorldPosition();
          head.Z += 2.0;
          let theirs = cameras.ProjectPoint(head);
          let half = Deg2Rad(cameras.GetActiveCameraFOV()) * 0.5;
          let h = TandemPresence.Project(camera, cameras.GetActiveCameraForward(), cameras.GetActiveCameraRight(), half, false, 16.0 / 9.0, head);
          let v = TandemPresence.Project(camera, cameras.GetActiveCameraForward(), cameras.GetActiveCameraRight(), half, true, 16.0 / 9.0, head);
          TandemNative.Log(s"hud: camera fov \(cameras.GetActiveCameraFOV()); player \(player)'s head: engine ProjectPoint (\(theirs.X) \(theirs.Y) \(theirs.Z) \(theirs.W)); ours as horizontal (\(h.x) \(h.y) \(h.visible)), as vertical (\(v.x) \(v.y) \(v.visible))");
        }
      }
    } else {
      this.Report();
    }
  }

  // presence hud holocall|boss|choices|hudhidden on|off|auto: force a case
  // the list yields to (scenario hud-layout screenshots each).
  private func ForceCommand(command: String) -> Bool {
    let cases = ["holocall", "boss", "choices", "hudhidden"];
    let i = 0;
    while i < ArraySize(cases) {
      if StrBeginsWith(command, cases[i] + " ") {
        let value = StrAfterFirst(command, " ");
        this.m_force[i] = Equals(value, "on") ? 1 : (Equals(value, "off") ? 0 : -1);
        TandemNative.Log(s"hud: \(cases[i]) forced \(Equals(value, "on") || Equals(value, "off") ? value : "auto")");
        return true;
      }
      i += 1;
    }
    return false;
  }

  public func Report() -> Void {
    TandemNative.Log(s"hud: layout \(this.m_layout); list \(this.m_listOn ? "shown" : s"hidden (\(this.m_listWhy))")");
    let modes = ["near", "always", "off"];
    TandemNative.Log(s"hud: party \(this.m_visible ? "shown" : s"hidden (\(this.m_why))"), \(ArraySize(this.m_entries)) entries, widget \(IsDefined(this.m_root) ? "built" : "not built"), at \(this.m_left) \(this.m_top), nameplates \(modes[TandemSettings.NameplateMode()])");
    TandemNative.Log(s"hud: nameplates placed by \(this.m_path)");
    for entry in this.m_entries {
      this.Log(entry, TandemPartyHud.StateText(entry.status, 0, -1.0, true));
    }
  }
}

// The game's wanted bar's first star icon (its art for a wanted partner's
// stars: TandemPartyHud.TakeStarArt).
@addMethod(WantedBarGameController)
public func TandemStarIcon() -> wref<inkImage> {
  if ArraySize(this.starsWidget) == 0 {
    return null;
  }
  let first = this.starsWidget[0];
  let star = inkWidgetRef.GetController(first) as StarController;
  if IsDefined(star) {
    return star.TandemIcon();
  }
  return null;
}

@addMethod(StarController)
public func TandemIcon() -> wref<inkImage> {
  return inkWidgetRef.Get(this.m_icon) as inkImage;
}

// (test) The call view on screen (the portrait's), nothing while none is.
@addMethod(NewHudPhoneGameController)
public final func TandemCallView() -> wref<inkWidget> {
  let view = this.m_holoAudioCallLogicController;
  if !IsDefined(view) || !this.GetRootWidget().IsVisible() || !view.GetRootWidget().IsVisible() {
    return null;
  }
  return view.TandemPortrait();
}

@addMethod(HoloAudioCallLogicController)
public final func TandemPortrait() -> wref<inkWidget> {
  return inkWidgetRef.Get(this.m_AvatarControllerRef);
}

// (test) The first choice hub on screen, nothing while none is.
@addMethod(dialogWidgetGameController)
public final func TandemHub() -> wref<inkWidget> {
  // (TandemRootVisible, not m_root: null here, Dialogue.reds; read "hidden"
  // with the hub on screen, hud-layout 2026-12-24.)
  if !this.TandemRootVisible() || ArraySize(this.m_hubControllers) == 0 || !IsDefined(this.m_hubControllers[0]) {
    return null;
  }
  return this.m_hubControllers[0].GetRootWidget();
}
