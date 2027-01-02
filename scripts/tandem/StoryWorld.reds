// The host's quest interiors in a guest's world, and the story's gates
// (docs/architecture/story.md, "Quest prefabs" and "Story gates";
// engine-knowledge §13.111, §13.112). Once a second, in a session, from
// Story.reds' tick (the game thread):
// - Quest prefabs: the host's game reads which prefabs its quests have
//   loaded (the quests system's prefab handler) and sends them when they
//   change; a guest grouped with the host loads the same ones in its own
//   world, the engine's way, and puts back what it loaded when it goes apart
//   or leaves (TandemStory.PrefabsTick, PrefabsLift; core/prefabs.hpp
//   Mirror). A game whose layout check failed loads nothing: a guest near
//   the host while the host's quests have some on is told it cannot see
//   them (the fallback).
// - Story gates: each game says where its own story lets its V go (the
//   Watson lockdown lifted: fact q101_done; Dogtown's gate open: fact
//   ep1_side_content) and which side of each its V is on (its district).
//   At the join both players are told in words what the host's story has
//   open and the guest's keeps closed; in play, a guest that stands at the
//   closed side while the host is past it is told how to follow (in the
//   host's car: the copy carries it across), never moved through.
// Names checked against the 2.50 scripts (final.reds lines in the comments).

public class TandemStoryWorld {
  private let m_game: GameInstance;
  private let m_story: wref<TandemStorySystem>;
  private let m_lastCheck: Float;
  // Quest prefabs: how many of the host's are on here (guest, last check),
  // how many the host's set has (as heard), whether the fallback was said
  // for this set, whether "unavailable" was logged.
  private let m_ours: Int32;
  private let m_hostPrefabs: Int32;
  private let m_missingTold: Bool;
  private let m_unavailableLogged: Bool;
  // Our game cannot load quest prefabs (the layout check failed), as of the
  // last check.
  private let m_unavailable: Bool;
  // Story gates: ours as last read (-1: not yet), the players whose join
  // notes were said this session.
  private let m_ourGates: Int32;
  private let m_noted: array<Uint32>;
  // Host: the guests whose gates we heard (noted once ours are read).
  private let m_heard: array<Uint32>;
  // The observer (tandem.ini observer = on): the district record last told.
  private let m_district: String;
  // Where our V joined from (Joined), and the stranded check a leave
  // without the trip home asks for (its time, 0: none; prefabs lifted).
  private let m_joinedAt: Vector4;
  private let m_joinedWhere: Int32;
  private let m_joined: Bool;
  private let m_strandAt: Float;
  private let m_strandLifted: Bool;

  public func Start(game: GameInstance, story: ref<TandemStorySystem>) -> Void {
    this.m_game = game;
    this.m_story = story;
    this.m_ourGates = -1;
    this.m_joinedAt = Vector4(0.0, 0.0, 0.0, 0.0);
    this.m_joinedWhere = 0;
    this.m_joined = false;
    this.m_strandAt = 0.0;
  }

  // ---- stranded at the leave (story.md, "Stranded at the leave") ----

  // A guest's join: where our V stands, a place our own story has it.
  public func Joined() -> Void {
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    this.m_joinedAt = player.GetWorldPosition();
    this.m_joinedWhere = this.Where();
    this.m_joined = true;
  }

  // Once a tick after a leave without the trip home: a second after the
  // host's prefabs went off (their ground with them), our V where our own
  // story and world have nothing is taken back, behind the fast travel's
  // loading screen (TandemTravel.GoBack): where it joined from, else the
  // nearest fast-travel point on its open side (core gates::Stranded, Back).
  // script logic: engine glue: the reads (gates, ground, the points'
  // districts) passed to core, its answer made through Travel.reds.
  public func StrandTick(now: Float) -> Void {
    if this.m_strandAt <= 0.0 || now < this.m_strandAt {
      return;
    }
    // Not under a screen over our world (Screens.reds): asked again next tick.
    if !TandemScreens.FreeToMove(this.m_game, false, "the strand's way back") {
      return;
    }
    this.m_strandAt = 0.0;
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    let ours = this.OurGates();
    let at = player.GetWorldPosition();
    let hit: TraceResult;
    let below = Vector4(at.X, at.Y, at.Z - 3.0, 1.0);
    let from = Vector4(at.X, at.Y, at.Z + 0.5, 1.0);
    // Streets and floors are Static, open ground a height field of its own
    // group; how our V moves says the rest (core gates::Grounded).
    let queries = GameInstance.GetSpatialQueriesSystem(this.m_game);
    let traced = queries.SyncRaycastByCollisionGroup(from, below, n"Static", hit, true, false) && TraceResult.IsValid(hit) || queries.SyncRaycastByCollisionGroup(from, below, n"Terrain", hit, true, false) && TraceResult.IsValid(hit);
    let psm = GameInstance.GetBlackboardSystem(this.m_game).GetLocalInstanced(player.GetEntityID(), GetAllBlackboardDefs().PlayerStateMachine);
    // (On the sides of the gates it joined from, no gate strands it: its
    // own story had it there.)
    let strand = TandemStory.Stranded(ours, this.m_strandLifted, traced, TandemMovement.Flags(psm), this.m_joined, (this.m_joinedWhere & 4) != 0, (this.m_joinedWhere & 8) != 0);
    if strand == 0 {
      return;
    }
    let travel = TandemTravel.Of(this.m_game);
    if IsDefined(travel) {
      travel.PointsForStrand();
    }
    let back = TandemStory.StrandBack(ours, this.m_joined, this.m_joinedAt.X, this.m_joinedAt.Y, this.m_joinedAt.Z, (this.m_joinedWhere & 4) != 0, (this.m_joinedWhere & 8) != 0, at.X, at.Y, at.Z);
    let why = strand == 1 ? "past a gate our story keeps shut" : "in a prefab of the host's our world dropped";
    if back == -2 || !IsDefined(travel) {
      TandemNative.Log(s"stranded: our V is \(why), and no place of our own story to go back to");
      TandemDegraded.Fallback("stranded", why);
      return;
    }
    let host = this.m_story.NameOf(this.m_story.HostPlayer());
    if back == -1 {
      travel.GoBack(this.m_joinedAt, -1);
      TandemNative.Log(s"stranded: our V was \(why): back where it joined from");
    } else {
      travel.GoBack(at, back);
      TandemNative.Log(s"stranded: our V was \(why), no join spot kept: to the nearest fast-travel point of our own");
    }
    this.m_story.Notice("Strand-Back", host);
  }

  // Once a second while in a session and the world plays.
  public func Tick(now: Float, isHost: Bool, grouped: Bool) -> Void {
    if now - this.m_lastCheck < 1.0 {
      return;
    }
    this.m_lastCheck = now;
    this.Prefabs(isHost, grouped);
    this.Gates(isHost, grouped);
    if TandemNative.ObserverOn() {
      this.ObserveDistrict();
    }
  }

  // ---- the observer's story trail ----

  // The district records the game's district manager names (2.51's
  // TweakDB: 132 District records, these 38 found by name; the rest a
  // venue's or a quest's), here so our table names them in the logs and
  // the observer's summary (Districts.Kabuki read as
  // <TDBID:B76E3717:10>, 2026-12-21).
  public static func NamedDistricts() -> array<TweakDBID> {
    return [t"Districts.Afterlife", t"Districts.ArasakaWaterfront", t"Districts.Arroyo",
      t"Districts.Badlands", t"Districts.BiotechnicaFlats", t"Districts.CharterHill",
      t"Districts.CityCenter", t"Districts.Clouds", t"Districts.Coastview",
      t"Districts.CorpoPlaza", t"Districts.Dogtown", t"Districts.Downtown", t"Districts.Embers",
      t"Districts.Glen", t"Districts.Heywood", t"Districts.JacksonPlains",
      t"Districts.JapanTown", t"Districts.Kabuki", t"Districts.LagunaBend",
      t"Districts.LittleChina", t"Districts.MorroRock", t"Districts.NorthBadlands",
      t"Districts.NorthOaks", t"Districts.Northside", t"Districts.Pacifica",
      t"Districts.RanchoCoronado", t"Districts.RedPeaks", t"Districts.RockyRidge",
      t"Districts.SantaClara", t"Districts.SantoDomingo", t"Districts.SierraSonora",
      t"Districts.SouthBadlands", t"Districts.VistaDelRey", t"Districts.Watson",
      t"Districts.Wellsprings", t"Districts.WestWindEstate", t"Districts.Westbrook",
      t"Districts.Yucca"];
  }

  // The district record our V is in (the prevention system's district
  // manager, as Where reads it), told to the observer when it changes.
  private func ObserveDistrict() -> Void {
    let name = "";
    let prevention = GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"PreventionSystem") as PreventionSystem;
    if IsDefined(prevention) {
      let district = prevention.GetCurrentDistrict();
      if IsDefined(district) {
        let record: wref<District_Record> = district.GetDistrictRecord();
        if IsDefined(record) {
          let id = record.GetID();
          name = TandemNames.Of(id);
          let named = TandemStoryWorld.NamedDistricts();
          if NotEquals(name, this.m_district) && !ArrayContains(named, id) {
            TandemNative.LogDebug(s"story: district \(name) is none of the named ones (TandemStoryWorld.NamedDistricts)");
          }
        }
      }
    }
    if NotEquals(name, this.m_district) {
      this.m_district = name;
      TandemNative.ObserveDistrict(name);
    }
  }

  // ---- quest prefabs ----

  private func Prefabs(isHost: Bool, grouped: Bool) -> Void {
    // The host's world is everywhere, as its nodes and people are: apart too.
    let world = !isHost && TandemWorldOverlay.Overlay();
    // Our own story's go only once our V stands with the host's: one that
    // joined from a save inside a quest's interior stood in one of them, and
    // its floor went under it while its way to the host still loaded.
    let away = this.m_story.DistanceToHost();
    let beside = world && grouped && away >= 0.0 && away < 15.0 && !TandemTravel.OnTheWay(this.m_game);
    let count = TandemStory.PrefabsTick(isHost, grouped || world, beside);
    this.m_unavailable = count < 0;
    if count < 0 {
      if !this.m_unavailableLogged {
        this.m_unavailableLogged = true;
        TandemNative.Log(s"prefabs: unavailable here (\(TandemStory.PrefabsReport()))");
      }
      // The fallback: the host's quest has an interior we cannot load and
      // we are near it (the NPC links' reach), once per set the host says.
      // Spectating on, we watch it instead (Spectate.reds, reason e) and
      // its own notice says so: one notice, not two.
      let distance = this.m_story.DistanceToHost();
      if !isHost && grouped && !TandemStory.SpectateOn() && this.m_hostPrefabs > 0 && !this.m_missingTold && distance >= 0.0 && distance < 150.0 {
        this.m_missingTold = true;
        this.m_story.Notice("Prefabs-Missing", this.m_story.NameOf(this.m_story.HostPlayer()));
        TandemNative.Log(s"prefabs: the host's quests have \(this.m_hostPrefabs) on, we cannot load them: told");
      }
      return;
    }
    if !isHost && count != this.m_ours {
      TandemNative.Log(s"prefabs: \(count) of the host's quest prefab(s) on in our world (\(grouped ? "grouped" : "apart"))");
      this.m_ours = count;
    }
  }

  // The host's set changed (Story.reds, event 45).
  public func OnHostPrefabs(count: Int32) -> Void {
    TandemNative.Log(s"prefabs: the host's quests have \(count) prefab(s) on");
    this.m_hostPrefabs = count;
    this.m_missingTold = false;
  }

  // The host's quests have interiors on that our game cannot load (its
  // layout check failed here): a guest watches them (Spectate.reds, (e)).
  public func CannotLoad() -> Bool {
    return this.m_unavailable && this.m_hostPrefabs > 0;
  }

  // ---- story gates ----

  // A gate our own story keeps closed lies between our V and the host's:
  // the Watson lockdown (one of us in Watson, the other not) or Dogtown's
  // gate (one of us inside). Spectating never carries our V across it, nor
  // joins the host there by a loading screen; a quest taking the host from
  // beside us is not followed either. The in-play notice says how: in the
  // host's car (Gates).
  public func GateBetween() -> Bool {
    if this.m_ourGates < 0 {
      return false;
    }
    let host = TandemStory.GatesOf(this.m_story.HostPlayer());
    if host < 0 {
      return false;
    }
    let behind = TandemStory.GatesBehind(host, this.m_ourGates);
    if (behind & 1) != 0 && (host & 4) != (this.m_ourGates & 4) {
      return true;
    }
    return (behind & 2) != 0 && (host & 8) != (this.m_ourGates & 8);
  }

  // A gate our own story keeps closed and the host's does not: it may be on
  // the other side of it, wherever it stood last.
  public func GateMayLie() -> Bool {
    let host = TandemStory.GatesOf(this.m_story.HostPlayer());
    return this.m_ourGates >= 0 && host >= 0 && TandemStory.GatesBehind(host, this.m_ourGates) != 0;
  }

  // Where our own story lets our V go, and where it is (StoryGates' bits).
  public func OurGates() -> Int32 {
    let flags = 0;
    let quests = GameInstance.GetQuestsSystem(this.m_game);
    // Playing for Time done: Act 2, the lockdown lifted (vanilla reads the
    // fact too, HubMenuUtility.CreateMenuData, final.reds:332681).
    if quests.GetFact(n"q101_done") >= 1 {
      flags += 1;
    }
    // Dogtown's gate (combat_zone_gate.questphase's pause condition).
    if quests.GetFact(n"ep1_side_content") >= 1 {
      flags += 2;
    }
    return flags + this.Where();
  }

  // 4 our V in Watson, 8 in Dogtown, 0 elsewhere: the district the
  // prevention system's district manager has (PreventionSystem.
  // GetCurrentDistrict, final.reds:138920; District.IsDogTown, :193970;
  // District_Record.ParentDistrict, :51044).
  private func Where() -> Int32 {
    let prevention = GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"PreventionSystem") as PreventionSystem;
    if !IsDefined(prevention) {
      return 0;
    }
    let district = prevention.GetCurrentDistrict();
    if !IsDefined(district) {
      return 0;
    }
    if district.IsDogTown() {
      return 8;
    }
    let record: wref<District_Record> = district.GetDistrictRecord();
    let depth = 0;
    while IsDefined(record) && depth < 4 {
      if Equals(record.Type(), gamedataDistrict.Watson) {
        return 4;
      }
      record = record.ParentDistrict();
      depth += 1;
    }
    return 0;
  }

  public static func Describe(flags: Int32) -> String {
    return s"Watson lockdown \((flags & 1) != 0 ? "lifted" : "on"), Dogtown \((flags & 2) != 0 ? "open" : "shut"), in Watson \((flags & 4) != 0), in Dogtown \((flags & 8) != 0)";
  }

  private func Gates(isHost: Bool, grouped: Bool) -> Void {
    let flags = this.OurGates();
    if flags != this.m_ourGates {
      this.m_ourGates = flags;
      TandemStory.SendGates(flags);
      TandemNative.Log(s"gates: ours now: \(TandemStoryWorld.Describe(flags))");
    }
    let host = this.m_story.HostPlayer();
    if isHost {
      for player in this.m_heard {
        this.Note(player);
      }
      return;
    }
    this.Note(host);
    // The host's world on ours (HostWorld.reds): its gates are ours, open
    // where the host's are; the ride along is the fallback without it.
    if !grouped || TandemWorldOverlay.Overlay() {
      return;
    }
    // In play: we stand at the closed side of a gate the host is past.
    let hostGates = TandemStory.GatesOf(host);
    if hostGates < 0 {
      return;
    }
    let met = TandemStory.GateMet(hostGates, flags, this.m_story.DistanceToHost());
    let name = this.m_story.NameOf(host);
    if met == 1 {
      this.m_story.Notice("Gates-WatsonMet", name);
      TandemNative.Log("gates: at the Watson lockdown our story keeps, the host past it: told to ride along");
    } else if met == 2 {
      this.m_story.Notice("Gates-DogtownMet", name);
      TandemNative.Log("gates: at Dogtown's gate our story keeps shut, the host inside: told to ride along");
    }
  }

  // A player's gates heard (Story.reds, event 46).
  public func OnGates(player: Uint32, flags: Int32) -> Void {
    TandemNative.Log(s"gates: \(this.m_story.NameOf(player)) says \(TandemStoryWorld.Describe(flags))");
    if !ArrayContains(this.m_heard, player) {
      ArrayPush(this.m_heard, player);
    }
    this.Note(player);
  }

  // The join notes between us and `player`, once a session: a guest hears
  // what the host's story has open and its own keeps closed, the host hears
  // the same of each guest. The lockdown first: a story still in it has not
  // reached Dogtown either.
  private func Note(player: Uint32) -> Void {
    if player == 0u || ArrayContains(this.m_noted, player) || this.m_ourGates < 0 {
      return;
    }
    let isHost = this.m_story.IsHostInSession();
    if !isHost && player != this.m_story.HostPlayer() {
      return;
    }
    // The host's world on the guest (host_world, on both by default): the
    // guest's gates become the host's as it joins; nothing to say.
    if TandemWorldOverlay.Enabled() {
      return;
    }
    let theirs = TandemStory.GatesOf(player);
    if theirs < 0 {
      return;
    }
    ArrayPush(this.m_noted, player);
    let behind = isHost ? TandemStory.GatesBehind(this.m_ourGates, theirs) : TandemStory.GatesBehind(theirs, this.m_ourGates);
    let name = this.m_story.NameOf(player);
    if (behind & 1) != 0 {
      this.m_story.Notice(isHost ? "Gates-WatsonBehindHost" : "Gates-WatsonBehind", name);
    } else if (behind & 2) != 0 {
      this.m_story.Notice(isHost ? "Gates-DogtownBehindHost" : "Gates-DogtownBehind", name);
    }
    let what = "the same gates open";
    if behind != 0 {
      what = "behind the host's story:";
      if (behind & 1) != 0 {
        what += " the Watson lockdown";
      }
      if (behind & 2) != 0 {
        what += " Dogtown";
      }
    }
    TandemNative.Log(s"gates: with \(name): \(what)");
  }

  // A player left: its notes may be said again if it comes back.
  public func OnPlayerGone(player: Uint32) -> Void {
    ArrayRemove(this.m_noted, player);
    ArrayRemove(this.m_heard, player);
  }

  // The session is over (a guest: before its journal goes back): what we
  // loaded of the host's world, off again; everything forgotten. `now` is
  // Story.reds' clock (sim time), the one StrandTick is given.
  public func Leave(isGuest: Bool, now: Float) -> Void {
    if isGuest && TandemWorldOverlay.TripHome() {
      // One way home: our own save loads next, its world and our V where
      // it had them; the host's prefabs are forgotten, none turned off in
      // place, no stranded step.
      let left = TandemStory.PrefabsForget();
      TandemNative.Log(s"prefabs: \(left) of the host's quest prefab(s) not turned off in place: the trip home loads our own save");
    } else if isGuest {
      let off = TandemStory.PrefabsLift();
      if off > 0 {
        TandemNative.Log(s"prefabs: \(off) of the host's quest prefab(s) off again (leave)");
      }
      // The second way home (host_world off, or no join's save): our V may
      // stand where our own story has nothing: checked a second on, the
      // prefabs gone.
      this.m_strandAt = now + 1.0;
      this.m_strandLifted = off > 0;
    }
    this.m_ours = 0;
    this.m_hostPrefabs = 0;
    this.m_missingTold = false;
    this.m_unavailable = false;
    this.m_ourGates = -1;
    ArrayClear(this.m_noted);
    ArrayClear(this.m_heard);
  }

  // `cmd story prefabs`, `cmd story gates`.
  public func Report(what: String) -> Void {
    if Equals(what, "prefabs") {
      TandemNative.Log(s"story: quest prefabs here: \(TandemStory.PrefabsReport())");
      return;
    }
    let host = this.m_story.HostPlayer();
    TandemNative.Log(s"story: gates ours \(TandemStoryWorld.Describe(this.OurGates())); the host's \(TandemStory.GatesOf(host)); the host \(this.m_story.DistanceToHost()) m away");
  }
}
