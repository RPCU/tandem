// The host's open-world activities on a guest's map (docs/architecture/
// story.md, "Open-world activities"; engine facts §13.167, §13.168). The
// NCPD scanner's activities (hustles, reported crimes, gang watches,
// outposts, hidden stashes: the pins the game's own
// MinimapPOIMappinController.IsNcpdScanner names, final.reds (2.50):434330)
// and Dogtown's (its world encounters, its sandbox activities' bounties and
// gang watches; core openworld::IsActivityPin) belong to the world whose
// game leads where the players stand: the host's while a guest is grouped
// with it, the guest's own apart or leading its group (regions.md §9). Every
// three seconds, in a session, from Story.reds' tick (the game thread):
// - Host: its done pins (their phase CompletedPhase) by their journal path
//   hash (the same in every game), sent when they change
//   (TandemStory.ActivitiesSend).
// - Guest, grouped: its own activity phases wait, as its gigs do
//   (TandemStory.ActivitiesGrouped: the host's game runs the activity and
//   its NPCs, shown as proxies); each of its pins shows the host's state,
//   done or open, by the engine's own phase setter (TandemStory.SetPoiPhase;
//   core/openworld.hpp Mirror says which), and an activity the host's world
//   finishes with us near the host is credited in our ledger once.
// - Guest, apart (or leaving): every pin we set goes back to its own phase,
//   and our own activities run (their held signals given back). Nothing of
//   the host's is in our save: the session never saves, and the leave puts
//   the pins back before saving unlocks. A pin the player tracked when we set
//   it done (the engine's setter untracks it, §13.167) is tracked again with
//   it, the system's own tracker (§13.168), unless the player has tracked
//   another pin since.
// - Dogtown's airdrops and El Capitan's car deliveries (pins with no
//   phase, shown while they run: openworld::IsRunningPin, §13.168): the
//   host's, where each stands, sent with its done set every ten seconds
//   (TandemStory.ActivitiesRunning); a grouped guest's map shows each as
//   "NAME's activity" in the host's colour (TandemComms.PlaceMarker), gone
//   with the host's drop, apart, or at the leave.
// Names checked against the 2.50 scripts and Codeware (MappinSystem
// .GetAllMappins); final.reds lines in the comments.

public class TandemOpenWorld {
  private let m_game: GameInstance;
  private let m_story: wref<TandemStorySystem>;
  private let m_lastCheck: Float;
  private let m_lastScan: Float;
  // Our activity pins as of the last scan (every 30 s, or at once when
  // the host's set changed): parallel arrays.
  private let m_pins: array<ref<IMappin>>;
  private let m_markers: array<Uint32>;
  // How many of them are Phantom Liberty's (Dogtown's), for the report.
  private let m_dogtown: Int32;
  // Guest: how many of ours show the host's state (last check), the size
  // of the host's set as heard, our activities' last word to the freeze.
  private let m_shown: Int32;
  private let m_hostDone: Int32;
  private let m_waiting: Bool;
  private let m_toldWaiting: Bool;
  // Pins the engine would not set, or track again, said once each.
  private let m_refused: array<Uint32>;
  private let m_untracked: array<Uint32>;
  // Pins put back whose player's track is to be given back: at the next
  // check, on the pin as a fresh scan has it (TrackLater). Given back in
  // the same call as the phase, the track did not read back
  // (openworld-track, 2026-11-28).
  private let m_trackLater: array<Uint32>;
  // Guest, after a put-back (apart, the leave): what was put back, looked
  // at again until m_liftUntil (the engine's own rules may move a pin
  // again: the journal's put-back, our own quests given their signals).
  private let m_lifted: array<TandemActivityStep>;
  private let m_liftUntil: Float;
  private let m_liftCheck: Float;
  // Host: when our running pins were last read. Guest: the host's running
  // pins on our map (by marker) and their mappins.
  private let m_lastRunning: Float;
  private let m_runningMarkers: array<Uint32>;
  private let m_runningIds: array<NewMappinID>;

  public func Start(game: GameInstance, story: ref<TandemStorySystem>) -> Void {
    this.m_game = game;
    this.m_story = story;
    this.m_lastScan = -100.0;
  }

  // The id of the journal folder a pin's entry is in ("" none), found the
  // game's own way from a pin to its entry (WorldMapMenuGameController
  // .GetMappinJournalEntry, final.reds (2.50):355395): Dogtown's sandbox
  // activities are told apart by it ("sandbox_activities", §13.168).
  private static func FolderOf(journal: ref<JournalManager>, entry: wref<JournalEntry>) -> String {
    let folder: wref<JournalEntry> = null;
    if IsDefined(entry) {
      folder = journal.GetParentEntry(entry);
    }
    return IsDefined(folder) ? folder.GetId() : "";
  }

  // Every three seconds while in a session and the world plays.
  public func Tick(now: Float, isHost: Bool, grouped: Bool) -> Void {
    if now - this.m_lastCheck < 3.0 {
      return;
    }
    this.m_lastCheck = now;
    if now - this.m_lastScan >= 30.0 {
      this.Scan(now);
    }
    let phases = this.Phases();
    if isHost {
      this.ReadRunning(now);
      TandemStory.ActivitiesSend(this.m_markers, phases);
      return;
    }
    // Whose world leads where we stand: the host's while grouped with it
    // (regions.md §9: the group's leader), ours apart or leading
    // (openworld::LeadOf).
    let leader = TandemRegions.Leader();
    let lead = TandemStory.ActivitiesLead(grouped, leader, this.m_story.You(), this.m_story.HostPlayer());
    let waiting = lead > 0;
    TandemStory.ActivitiesGrouped(waiting);
    // Our gigs too (quest-carryover.md, "Whose gig is it", rule (a)): ours
    // run where the regions make our world lead, the host's while it does
    // (their journal entries change hands: Story.reds SetApart). By the
    // leader alone: `grouped` is our gigs' own state, which this sets.
    let ours = TandemStory.ActivitiesLead(true, leader, this.m_story.You(), this.m_story.HostPlayer()) == 0;
    this.m_story.FollowLead(ours);
    // A side character's mixed conversation: its quest options closed on
    // our game while our quests are frozen (core conversations.hpp).
    TandemStory.KeepConversations();
    if NotEquals(waiting, this.m_waiting) || !this.m_toldWaiting {
      this.m_waiting = waiting;
      this.m_toldWaiting = true;
      TandemNative.Log(s"openworld: our NCPD activities \(waiting ? "wait: the host's world leads here" : "run: ours lead here") (leader \(leader))");
    }
    // The pins show the host's world only while it is the one that leads
    // (a third player holding its region leads a world we have no word of:
    // ours stay ours).
    let mirrored = lead == 2;
    // Pins we just put back stay our own while ours lead (the host's
    // again once it leads: the steps below).
    if mirrored {
      ArrayClear(this.m_lifted);
    } else if ArraySize(this.m_lifted) > 0 {
      this.Rewatch(now);
      phases = this.Phases();
    }
    this.ShowRunning(mirrored);
    // After the phase is ours again: the tracks put-backs give back.
    this.TrackLater();
    this.Credit(mirrored);
    // Our own game's completions while ours lead (OwnContent.reds), asked
    // while the mirror still says which pins it set.
    let own = this.m_story.Own();
    if IsDefined(own) {
      own.Watch(now, lead == 0, this.m_markers, phases);
    }
    let steps = TandemStory.ActivitiesSteps(mirrored, this.m_markers, phases, this.Tracked());
    if ArraySize(steps) > 0 {
      let set = this.Apply(steps);
      TandemNative.Log(s"openworld: \(set) of \(ArraySize(steps)) pin(s) set \(mirrored ? "to the host's" : "back to our own (apart)")");
      if !mirrored {
        this.Watch(steps, now);
      }
    }
  }

  // Every activity pin our map has, by its journal path hash.
  private func Scan(now: Float) -> Void {
    this.m_lastScan = now;
    ArrayClear(this.m_pins);
    ArrayClear(this.m_markers);
    let system = GameInstance.GetMappinSystem(this.m_game);
    if !IsDefined(system) {
      return;
    }
    let journal = GameInstance.GetJournalManager(this.m_game);
    if !IsDefined(journal) {
      return;
    }
    this.m_dogtown = 0;
    let all = system.GetAllMappins();
    for mappin in all {
      let poi = mappin as PointOfInterestMappin;
      if IsDefined(poi) {
        let marker = poi.GetJournalPathHash();
        let entry: wref<JournalEntry> = null;
        if marker != 0u {
          entry = journal.GetEntry(marker);
        }
        if marker != 0u && !ArrayContains(this.m_markers, marker) && TandemStory.ActivityPin(EnumInt(mappin.GetVariant()), TandemOpenWorld.FolderOf(journal, entry)) {
          ArrayPush(this.m_pins, mappin);
          ArrayPush(this.m_markers, marker);
          if IsDefined(entry) && journal.IsEp1Entry(entry) {
            this.m_dogtown += 1;
          }
        }
      }
    }
  }

  // Host: our running pins (airdrops, car deliveries) shown now, where
  // each stands, for the next ActivitiesSend (every ten seconds).
  private func ReadRunning(now: Float) -> Void {
    if now - this.m_lastRunning < 10.0 {
      return;
    }
    this.m_lastRunning = now;
    let markers: array<Uint32>;
    let xs: array<Float>;
    let ys: array<Float>;
    let zs: array<Float>;
    let system = GameInstance.GetMappinSystem(this.m_game);
    let journal = GameInstance.GetJournalManager(this.m_game);
    if IsDefined(system) && IsDefined(journal) {
      let all = system.GetAllMappins();
      for mappin in all {
        let poi = mappin as PointOfInterestMappin;
        let marker = IsDefined(poi) ? poi.GetJournalPathHash() : 0u;
        let entry: wref<JournalEntry> = null;
        if marker != 0u {
          entry = journal.GetEntry(marker);
        }
        if marker != 0u && mappin.IsActive() && mappin.IsVisible() && TandemStory.RunningPin(EnumInt(mappin.GetVariant()), TandemOpenWorld.FolderOf(journal, entry)) {
          let at = mappin.GetWorldPosition();
          ArrayPush(markers, marker);
          ArrayPush(xs, at.X);
          ArrayPush(ys, at.Y);
          ArrayPush(zs, at.Z);
        }
      }
    }
    TandemStory.ActivitiesRunning(markers, xs, ys, zs);
  }

  // Guest: the host's running pins on our map while its world leads where
  // we stand (none else): each new one marked, each gone unmarked.
  private func ShowRunning(mirrored: Bool) -> Void {
    let wanted = TandemStory.ActivitiesHostRunning(mirrored);
    let keep: array<Uint32>;
    for pin in wanted {
      ArrayPush(keep, pin.marker);
    }
    let i = ArraySize(this.m_runningMarkers) - 1;
    while i >= 0 {
      if !ArrayContains(keep, this.m_runningMarkers[i]) {
        this.Unmark(i);
      }
      i -= 1;
    }
    let comms = TandemComms.Of(this.m_game);
    if !IsDefined(comms) {
      return;
    }
    let host = this.m_story.HostPlayer();
    for pin in wanted {
      if !ArrayContains(this.m_runningMarkers, pin.marker) {
        let label = TandemText.F("OpenWorld-HostRunning", this.m_story.NameOf(host));
        ArrayPush(this.m_runningIds, comms.PlaceMarker(Vector4(pin.x, pin.y, pin.z, 1.0), n"dynamic_event", label, host));
        ArrayPush(this.m_runningMarkers, pin.marker);
        TandemNative.Log(s"openworld: the host's running activity \(pin.marker) shown on our map at (\(pin.x), \(pin.y), \(pin.z))");
      }
    }
  }

  private func Unmark(i: Int32) -> Void {
    GameInstance.GetMappinSystem(this.m_game).UnregisterMappin(this.m_runningIds[i]);
    TandemNative.Log(s"openworld: the host's running activity \(this.m_runningMarkers[i]) off our map");
    ArrayErase(this.m_runningIds, i);
    ArrayErase(this.m_runningMarkers, i);
  }

  // Each scanned pin's phase now (gamedataMappinPhase).
  private func Phases() -> array<Int32> {
    let out: array<Int32>; // assigned on every path
    for mappin in this.m_pins {
      ArrayPush(out, IsDefined(mappin) ? EnumInt(mappin.GetPhase()) : -1);
    }
    return out;
  }

  // Whether the player tracks each scanned pin now.
  private func Tracked() -> array<Bool> {
    let out: array<Bool>; // assigned on every path
    for mappin in this.m_pins {
      ArrayPush(out, IsDefined(mappin) && mappin.IsPlayerTracked());
    }
    return out;
  }

  // Sets each step's pin the engine's way, read back: answers how many
  // took. One that does not is our own pin left as our game has it, said
  // once (the fallback). A step that gives the player's track back tracks
  // the pin after.
  private func Apply(steps: array<TandemActivityStep>) -> Int32 {
    let set = 0;
    for step in steps {
      let marker = step.marker;
      let phase = step.phase;
      // Not on our map now: nothing shows it.
      let i = ArrayFindFirst(this.m_markers, marker);
      let mappin: ref<IMappin> = i >= 0 ? this.m_pins[i] : null;
      if IsDefined(mappin) {
        let took = TandemStory.SetPoiPhase(mappin, phase) && EnumInt(mappin.GetPhase()) == phase;
        if took {
          set += 1;
        } else if !ArrayContains(this.m_refused, marker) {
          ArrayPush(this.m_refused, marker);
          TandemDegraded.Fallback("activity not marked", s"pin \(marker) would not take phase \(phase)");
        }
      }
      if step.track && !ArrayContains(this.m_trackLater, marker) {
        ArrayPush(this.m_trackLater, marker);
        // Scanned afresh before the next check gives the track back.
        this.m_lastScan = -100.0;
      }
    }
    this.m_shown = set;
    return set;
  }

  // The player tracked this pin when we set it done: tracked again the
  // system's own way and read back (IsPlayerTracked), unless the player
  // has tracked another pin since (theirs wins).
  private func TrackAgain(marker: Uint32, mappin: ref<IMappin>) -> Void {
    let system = GameInstance.GetMappinSystem(this.m_game);
    if !IsDefined(system) || !IsDefined(mappin) {
      this.Untracked(marker, "its pin is not on our map");
      return;
    }
    let current = system.GetManuallyTrackedMappinID();
    let id = mappin.GetNewMappinID();
    if current.value != 0ul && current.value != id.value {
      TandemNative.Log(s"openworld: activity \(marker) left untracked: the player tracks another pin");
      return;
    }
    if TandemStory.TrackPin(system, id.value) && mappin.IsPlayerTracked() {
      TandemNative.Log(s"openworld: activity \(marker) tracked again");
    } else {
      // What the system holds now against the pin's id: which half failed.
      let held = system.GetManuallyTrackedMappinID();
      this.Untracked(marker, s"the engine's tracker did not take it (pin id \(id.value), the system tracks \(held.value))");
    }
  }

  // The tracks to give back (Apply), each on its pin as the last scan has
  // it.
  private func TrackLater() -> Void {
    for marker in this.m_trackLater {
      let i = ArrayFindFirst(this.m_markers, marker);
      let mappin: ref<IMappin> = i >= 0 ? this.m_pins[i] : null;
      this.TrackAgain(marker, mappin);
    }
    ArrayClear(this.m_trackLater);
  }

  // A track we could not give back: the fallback, said once a pin.
  private func Untracked(marker: Uint32, why: String) -> Void {
    TandemNative.Log(s"openworld: activity \(marker) not tracked again: \(why)");
    if !ArrayContains(this.m_untracked, marker) {
      ArrayPush(this.m_untracked, marker);
      TandemDegraded.Fallback("activity untracked", s"pin \(marker): \(why)");
    }
  }

  // What the host's world finished since the last check: ours too when we
  // were grouped with it and near its V (the reward rule's 150 m), once.
  private func Credit(mirrored: Bool) -> Void {
    let added = TandemStory.ActivitiesAdded();
    if ArraySize(added) == 0 {
      return;
    }
    let distance = this.m_story.DistanceToHost();
    let near = TandemStory.ActivityCredited(mirrored, distance);
    for marker in added {
      if !near {
        TandemNative.Log(s"openworld: the host's world finished activity \(marker), we were not with it (\(distance) m)");
      } else {
        // Our own state of it: 3 done in our world, else 1 not started.
        this.m_story.NoteActivity(marker, TandemStory.ActivityOwnState(marker, this.PhaseOf(marker)));
      }
    }
    // The pins may have come or gone with it.
    this.m_lastScan = -100.0;
  }

  // A scanned pin's phase now (-1: not on our map).
  private func PhaseOf(marker: Uint32) -> Int32 {
    let i = ArrayFindFirst(this.m_markers, marker);
    let mappin: ref<IMappin> = i >= 0 ? this.m_pins[i] : null;
    return IsDefined(mappin) ? EnumInt(mappin.GetPhase()) : -1;
  }

  // The host's set changed (Story.reds, event 47): looked at next check,
  // our pins scanned again first (as the scan's own word says: a journal
  // change may make the map's pins anew, Leave).
  public func OnHost(count: Int32) -> Void {
    if count != this.m_hostDone {
      TandemNative.Log(s"openworld: the host's world has \(count) NCPD activit\(count == 1 ? "y" : "ies") done");
    }
    this.m_hostDone = count;
    this.m_lastCheck = -100.0;
    this.m_lastScan = -100.0;
  }

  // The session is over (a guest: after its journal went back): every pin
  // we set, back to its own phase; our activities run again.
  public func Leave(isGuest: Bool, now: Float) -> Void {
    ArrayClear(this.m_lifted);
    let i = ArraySize(this.m_runningMarkers) - 1;
    while i >= 0 {
      this.Unmark(i);
      i -= 1;
    }
    if isGuest && TandemWorldOverlay.TripHome() {
      // One way home: our own save loads next, its pins with it; what the
      // host's set changed is forgotten, nothing set back in place.
      let forgot = TandemStory.ActivitiesLift();
      TandemNative.Log(s"openworld: \(ArraySize(forgot)) pin(s) not set back in place: the trip home loads our own save");
      TandemStory.ActivitiesGrouped(true);
    } else if isGuest {
      // A fresh scan: the journal's put-back, just before, may have made
      // the map's pins anew (the ones scanned in the session then show
      // nothing: set back, read back, and the map's own still done,
      // openworld-guest 2026-11-28).
      this.Scan(now);
      let steps = TandemStory.ActivitiesLift();
      if ArraySize(steps) > 0 {
        TandemNative.Log(s"openworld: \(this.Apply(steps)) of \(ArraySize(steps)) pin(s) back to our own (leave)");
        this.Watch(steps, now);
      }
      TandemStory.ActivitiesGrouped(true);
    }
    this.m_shown = 0;
    this.m_hostDone = 0;
    this.m_toldWaiting = false;
    this.m_lastScan = -100.0;
    ArrayClear(this.m_pins);
    ArrayClear(this.m_markers);
    ArrayClear(this.m_refused);
    ArrayClear(this.m_untracked);
  }

  // Out of a session, the seconds after a guest's leave: a pin put back
  // that the engine moved again (its journal entry's put-back) is set to
  // its own phase once more, said; then nothing is kept.
  public func AfterLeave(now: Float) -> Void {
    if (ArraySize(this.m_lifted) == 0 && ArraySize(this.m_trackLater) == 0) || now - this.m_liftCheck < 1.0 {
      return;
    }
    this.m_liftCheck = now;
    this.Rewatch(now);
    // The tracks the leave's put-back gives back, on a fresh scan.
    if ArraySize(this.m_trackLater) > 0 {
      this.Scan(now);
      this.TrackLater();
    }
    // Out of a session nothing keeps the scan (the next session scans anew).
    ArrayClear(this.m_pins);
    ArrayClear(this.m_markers);
  }

  // Pins just put back to our own (apart, the leave): watched for 9 s.
  private func Watch(steps: array<TandemActivityStep>, now: Float) -> Void {
    ArrayClear(this.m_lifted);
    for step in steps {
      ArrayPush(this.m_lifted, step);
    }
    this.m_liftUntil = now + 9.0;
    this.m_liftCheck = now;
  }

  // A watched pin the engine moved again (the map's own pin, scanned
  // afresh: the journal's put-back may make it anew) is set back to our
  // own phase once more, said with what it had moved to.
  private func Rewatch(now: Float) -> Void {
    if ArraySize(this.m_lifted) == 0 {
      return;
    }
    this.Scan(now);
    for step in this.m_lifted {
      let i = ArrayFindFirst(this.m_markers, step.marker);
      let mappin: ref<IMappin> = i >= 0 ? this.m_pins[i] : null;
      if IsDefined(mappin) && EnumInt(mappin.GetPhase()) != step.phase {
        let was = EnumInt(mappin.GetPhase());
        let took = TandemStory.SetPoiPhase(mappin, step.phase) && EnumInt(mappin.GetPhase()) == step.phase;
        TandemNative.Log(s"openworld: pin \(step.marker) moved to phase \(was) after its put-back, set back to our own \(step.phase) (\(took))");
      }
    }
    if now >= this.m_liftUntil {
      ArrayClear(this.m_lifted);
    }
  }

  // `cmd story activities` (counts); `cmd story activity open` and
  // `… done` (our nearest pin not done, or done: its marker, phase,
  // distance, tracked); `cmd story activity MARKER` (that pin, by its
  // decimal hash); `… track MARKER` (tracks it the system's way, as the
  // world map does), `… untrack` (the player's track off).
  public func Report(what: String) -> Void {
    if ArraySize(this.m_pins) == 0 {
      this.Scan(0.0);
    }
    if Equals(what, "untrack") {
      let system = GameInstance.GetMappinSystem(this.m_game);
      if IsDefined(system) {
        system.UntrackMappin();
      }
      TandemNative.Log("openworld: the player's track is off");
      return;
    }
    if StrBeginsWith(what, "track ") {
      this.TrackFor(StrAfterFirst(what, "track "));
      return;
    }
    if Equals(what, "") {
      let done = 0;
      for mappin in this.m_pins {
        if IsDefined(mappin) && EnumInt(mappin.GetPhase()) == 0 {
          done += 1;
        }
      }
      TandemNative.Log(s"openworld: \(ArraySize(this.m_pins)) NCPD activity pins here, \(done) shown done; \(TandemStory.ActivitiesReport())");
      TandemNative.Log(s"openworld: \(this.m_dogtown) of them Dogtown's");
      return;
    }
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    let at = player.GetWorldPosition();
    let wantOpen = Equals(what, "open");
    let wantDone = Equals(what, "done");
    let best = -1;
    let bestDistance = 1000000.0;
    let i = 0;
    while i < ArraySize(this.m_pins) {
      let mappin = this.m_pins[i];
      if IsDefined(mappin) {
        let phase = EnumInt(mappin.GetPhase());
        let fits = wantOpen ? phase != 0 : (wantDone ? phase == 0 : Equals(s"\(this.m_markers[i])", what));
        let where = mappin.GetWorldPosition();
        let distance = Vector4.Distance(at, where);
        if fits && distance < bestDistance {
          bestDistance = distance;
          best = i;
        }
      }
      i += 1;
    }
    if best < 0 {
      TandemNative.Log(s"openworld: no \(what) NCPD activity pin on our map");
      return;
    }
    let found = this.m_pins[best];
    TandemNative.Log(s"openworld: activity \(this.m_markers[best]) phase \(EnumInt(found.GetPhase())) at \(bestDistance) m (\(what)), tracked \(found.IsPlayerTracked() ? "yes" : "no")");
    let place = found.GetWorldPosition();
    TandemNative.Log(s"openworld: activity \(this.m_markers[best]) stands on \(place.X) \(place.Y) \(place.Z)");
  }

  // `cmd story activity track MARKER`: that pin tracked as the world map
  // tracks one (the system's own tracker), read back.
  private func TrackFor(what: String) -> Void {
    let i = 0;
    while i < ArraySize(this.m_pins) {
      if Equals(s"\(this.m_markers[i])", what) {
        let mappin = this.m_pins[i];
        if !IsDefined(mappin) {
          TandemNative.Log(s"openworld: activity \(what) tracked by the test: no");
          return;
        }
        let system = GameInstance.GetMappinSystem(this.m_game);
        let id = mappin.GetNewMappinID();
        let took = IsDefined(system) && TandemStory.TrackPin(system, id.value) && mappin.IsPlayerTracked();
        TandemNative.Log(s"openworld: activity \(what) tracked by the test: \(took ? "yes" : "no")");
        return;
      }
      i += 1;
    }
    TandemNative.Log(s"openworld: no \(what) NCPD activity pin on our map");
  }
}
