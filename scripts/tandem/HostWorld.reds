// The host's world on a guest (docs/architecture/story.md, "The host's
// world"): the host reads the catalogue's world-visible facts and story
// community entries from its own world and says them; a guest sets the
// host's in its own, the engine's way (QuestsSystem.SetFact, Codeware's
// WorldStateSystem), and its own open world rebuilds the host's. Nothing is
// put back: the trip home loads the guest's own save (VRecord.reds,
// progression.md "The trip home"). Rules in core (tandem/hostworld.hpp),
// asked through TandemWorldOverlay (HostWorldNatives.reds).

public class TandemHostWorld {
  private let m_game: GameInstance;
  private let m_story: wref<TandemStorySystem>;
  private let m_record: ref<TandemVRecord>;
  // Where each pass is (a few facts and entries a tick).
  private let m_fact: Int32;
  private let m_entry: Int32;
  // Host: said once this session.
  private let m_said: Bool;
  private let m_lastSend: Float;
  // Guest: the overlay said on, and the entries that would not take.
  private let m_on: Bool;
  private let m_refused: array<Int32>;
  // Entries switched no faster than one each 0.25 s (m_nextChange), and
  // none while its people are in our world (said once a session).
  private let m_now: Float;
  private let m_nextChange: Float;
  private let m_liveSaid: Bool;
  // A join waiting for the save of our own world (SaveThenJoin).
  private let m_joinKind: Int32;
  private let m_joinTarget: String;
  private let m_joinSaving: Bool;
  // The game's word on that save, for the tick: 0 none yet, 1 written, -1 failed.
  private let m_joinResult: Int32;
  private let m_listening: Bool;

  public func Start(game: GameInstance, story: ref<TandemStorySystem>) -> Void {
    this.m_game = game;
    this.m_story = story;
    this.m_record = new TandemVRecord();
    this.m_record.Start(game, story);
    this.m_fact = 0;
    this.m_entry = 0;
    this.m_said = false;
    this.m_on = false;
  }

  public func Record() -> ref<TandemVRecord> {
    return this.m_record;
  }

  // On the story's tick (ten times a second).
  public func Tick(now: Float, isHost: Bool, inSession: Bool, playing: Bool) -> Void {
    this.m_now = now;
    if this.m_joinSaving && this.m_joinResult != 0 {
      let success = this.m_joinResult > 0;
      this.m_joinSaving = false;
      this.m_joinResult = 0;
      this.m_record.JoinSaved(success);
      let system = GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"TandemSystem") as TandemSystem;
      if IsDefined(system) {
        system.JoinAfterSave(this.m_joinKind, this.m_joinTarget, success);
      }
    }
    this.m_record.Tick(now, isHost, inSession, playing);
    if !TandemWorldOverlay.Enabled() || !inSession || !playing {
      if !inSession {
        this.m_said = false;
        this.m_liveSaid = false;
        if this.m_on {
          this.m_on = false;
          TandemWorldOverlay.OverlayEnd();
        }
      }
      return;
    }
    if isHost {
      this.HostTick(now);
    } else {
      this.GuestTick();
    }
  }

  // ---- host ----

  private func HostTick(now: Float) -> Void {
    let quests = GameInstance.GetQuestsSystem(this.m_game);
    let facts = TandemWorldOverlay.FactCount();
    let i = 0;
    while i < 40 && i < facts {
      let index = this.m_fact % facts;
      TandemWorldOverlay.HostFact(index, quests.GetFact(StringToName(TandemWorldOverlay.FactName(index))));
      this.m_fact = (this.m_fact + 1) % facts;
      i += 1;
    }
    let world = GameInstance.GetWorldStateSystem();
    let entries = TandemWorldOverlay.EntryCount();
    if IsDefined(world) && world.IsReady() {
      i = 0;
      while i < 64 && i < entries {
        let index = this.m_entry % entries;
        let phase = "";
        let active = this.EntryActive(world, index, phase);
        TandemWorldOverlay.HostEntry(index, active, phase);
        this.m_entry = (this.m_entry + 1) % entries;
        i += 1;
      }
    }
    // Once a pass of the facts has been read, at most once a second.
    if now - this.m_lastSend >= 1.0 && (this.m_said || this.m_fact < 40) {
      this.m_lastSend = now;
      TandemWorldOverlay.HostSend(!this.m_said);
      this.m_said = true;
    }
  }

  // An entry of the catalogue in our world now: active, and the one phase
  // it names (several or none: "").
  private func EntryActive(world: ref<WorldStateSystem>, index: Int32, out phase: String) -> Bool {
    phase = "";
    let community = world.GetCommunity(CreateNodeRef(TandemWorldOverlay.EntryRef(index)));
    if !IsDefined(community) {
      return false;
    }
    let name = TandemWorldOverlay.EntryName(index);
    let entries = community.GetEntries();
    let any = false;
    for entry in entries {
      if IsDefined(entry) {
        if StrLen(name) == 0 {
          any = any || entry.IsActive();
        } else if Equals(NameToString(entry.GetName()), name) {
          let phases = entry.GetPhases();
          if ArraySize(phases) == 1 {
            phase = NameToString(phases[0]);
          }
          return entry.IsActive();
        }
      }
    }
    return any;
  }

  // ---- guest ----

  // script logic: engine glue (reads and sets facts and community entries in
  // chunks); what to set is core's (hostworld::Overlay, through WantFact/WantEntry).
  private func GuestTick() -> Void {
    if !TandemWorldOverlay.Overlay() || !TandemWorldOverlay.Usable() {
      return;
    }
    let entriesOn = TandemWorldOverlay.EntriesOn();
    if !this.m_on {
      this.m_on = true;
      TandemNative.Log(s"host world: the host's world applies here now (its facts\(entriesOn ? " and story entries" : "; its story entries not, tandem.ini host_entries = off"))");
      if !entriesOn {
        TandemDegraded.Chosen("host entries", "tandem.ini host_entries = off");
      }
    }
    let quests = GameInstance.GetQuestsSystem(this.m_game);
    let facts = TandemWorldOverlay.FactCount();
    let i = 0;
    while i < 40 && i < facts {
      let index = this.m_fact % facts;
      let name = TandemWorldOverlay.FactName(index);
      let ours = quests.GetFact(StringToName(name));
      let wanted = TandemWorldOverlay.WantFact(index, ours);
      if wanted != ours {
        quests.SetFact(StringToName(name), wanted);
        TandemNative.LogDebug(s"host world: fact \(name) \(ours) -> \(wanted)");
      }
      this.m_fact = (this.m_fact + 1) % facts;
      i += 1;
    }
    let world = GameInstance.GetWorldStateSystem();
    if !entriesOn || !IsDefined(world) || !world.IsReady() {
      return;
    }
    let entries = TandemWorldOverlay.EntryCount();
    i = 0;
    while i < 64 && i < entries {
      let index = this.m_entry % entries;
      this.ApplyEntry(world, index);
      this.m_entry = (this.m_entry + 1) % entries;
      i += 1;
    }
  }

  // An entry whose people are in our world (spawned, spawning, restored or
  // reserved): switched off under them, a job thread still reading one of
  // them read a freed entity (exe+0x22ca442 under 0x1404d2254, the
  // 2026-11-29 crash, 2 s after a run of entries off). Such an entry is
  // left until its people have streamed out; the engine spawns an entry
  // switched on by itself, as a quest's node does.
  private func EntryLive(world: ref<WorldStateSystem>, index: Int32) -> Bool {
    let community = world.GetCommunity(CreateNodeRef(TandemWorldOverlay.EntryRef(index)));
    if !IsDefined(community) {
      return false;
    }
    // Any people of the community, not only the entry's: its entries share
    // their spots and areas (the crash came again on entries whose own lists
    // were empty, 2026-11-29 18:04 and 18:07).
    let active = community.GetActiveEntityIDs();
    if ArraySize(active) > 0 {
      return true;
    }
    let entries = community.GetEntries();
    for entry in entries {
      if IsDefined(entry) {
        let spawned = entry.GetSpawnedEntityIDs();
        let spawning = entry.GetSpawningEntityIDs();
        let restored = entry.GetRestoredEntityIDs();
        let reserved = entry.GetReservedEntityIDs();
        if ArraySize(spawned) > 0 || ArraySize(spawning) > 0 || ArraySize(restored) > 0 || ArraySize(reserved) > 0 {
          return true;
        }
      }
    }
    return false;
  }

  private func ApplyEntry(world: ref<WorldStateSystem>, index: Int32) -> Void {
    if ArrayContains(this.m_refused, index) || this.m_now < this.m_nextChange {
      return;
    }
    let phase = "";
    let ours = this.EntryActive(world, index, phase);
    let act = TandemWorldOverlay.WantEntry(index, ours);
    if act == 0 {
      return;
    }
    let ref = CreateNodeRef(TandemWorldOverlay.EntryRef(index));
    let name = TandemWorldOverlay.EntryName(index);
    if this.EntryLive(world, index) {
      // Asked again at its next pass (about 7 s), until its people are gone.
      if !this.m_liveSaid {
        this.m_liveSaid = true;
        TandemDegraded.Fallback("host entry", s"\(TandemWorldOverlay.EntryRef(index)) \(name) and others: their people are in our world, switched once they stream out");
      }
      return;
    }
    if !IsDefined(world.GetCommunity(ref)) {
      // Not streamed in our world, or not resolved by this ref: said once.
      ArrayPush(this.m_refused, index);
      TandemDegraded.Fallback("host entry", s"\(TandemWorldOverlay.EntryRef(index)) \(name): no such community here");
      return;
    }
    if act == 1 {
      if StrLen(name) == 0 {
        world.ActivateCommunity(ref);
      } else {
        world.ActivateCommunity(ref, StringToName(name));
        let wantedPhase = TandemWorldOverlay.WantPhase(index);
        if StrLen(wantedPhase) > 0 {
          world.SetCommunityPhase(ref, StringToName(name), StringToName(wantedPhase));
        }
      }
    } else {
      if StrLen(name) == 0 {
        world.DeactivateCommunity(ref);
      } else {
        world.DeactivateCommunity(ref, StringToName(name));
      }
    }
    this.m_nextChange = this.m_now + 0.25;
    TandemNative.LogDebug(s"host world: entry \(TandemWorldOverlay.EntryRef(index)) \(name) \(act == 1 ? "on" : "off")");
  }

  // ---- the join's save (progression.md, "The trip home", step 1) ----

  // A join from in game: our own world goes to disk first, then the join
  // (kind 1 an address or code, 2 a host ID). True: held for the save.
  public func SaveThenJoin(kind: Int32, target: String) -> Bool {
    // A test game never saves (saves = off): nothing to keep, no save.
    if !TandemWorldOverlay.Enabled() || !TandemWorldOverlay.SavesOn() || this.m_joinSaving {
      return false;
    }
    this.m_joinKind = kind;
    this.m_joinTarget = target;
    this.m_joinSaving = true;
    this.m_joinResult = 0;
    let handler = GameInstance.GetSystemRequestsHandler();
    if !this.m_listening {
      handler.RegisterToCallback(n"OnSavingComplete", this, n"OnJoinSaved");
      this.m_listening = true;
    }
    TandemNative.Log("host world: saving our own world before the join");
    TandemCoop.Notice(this.m_game, "HostWorld-JoinSaving");
    handler.QuickSave();
    return true;
  }

  // game thread only: a system requests handler callback, as Saves.reds'
  // OnSavingComplete; it only records and hands the join to the tick.
  protected cb func OnJoinSaved(success: Bool, locks: array<gameSaveLock>) -> Bool {
    TandemNative.HookRan(n"HostWorld.TandemHostWorld.OnJoinSaved");
    if this.m_joinSaving {
      this.m_joinResult = success ? 1 : -1;
    }
    return false;
  }

  public func Stop() -> Void {
    if this.m_listening {
      GameInstance.GetSystemRequestsHandler().UnregisterFromCallback(n"OnSavingComplete", this, n"OnJoinSaved");
      this.m_listening = false;
    }
    this.m_record.Stop();
  }

  // tools/game.sh cmd world [facts|entries|before]: the overlay's state.
  public func Report(what: String) -> Void {
    let quests = GameInstance.GetQuestsSystem(this.m_game);
    TandemNative.Log(s"world: enabled \(TandemWorldOverlay.Enabled()), heard \(TandemWorldOverlay.Heard()), usable \(TandemWorldOverlay.Usable()), overlay \(TandemWorldOverlay.Overlay()), home step \(TandemWorldOverlay.HomeStep()), trip home \(TandemWorldOverlay.TripHome()), facts changed \(TandemWorldOverlay.FactsChanged()), entries changed \(TandemWorldOverlay.EntriesChanged()), record pending \(TandemWorldOverlay.RecordPending())");
    if Equals(what, "facts") || Equals(what, "before") {
      let facts = TandemWorldOverlay.FactCount();
      let i = 0;
      while i < facts {
        let name = TandemWorldOverlay.FactName(i);
        let value = quests.GetFact(StringToName(name));
        let before = TandemWorldOverlay.BeforeFact(i);
        if Equals(what, "facts") && value != 0 {
          TandemNative.Log(s"world: fact \(name) = \(value)");
        } else if Equals(what, "before") && before != -2147483648 {
          TandemNative.Log(s"world: before \(name) = \(before)");
        }
        i += 1;
      }
    }
  }

  // tools/game.sh cmd world fact NAME: one fact's value now.
  public func ReportFact(name: String) -> Void {
    TandemNative.Log(s"world: fact \(name) = \(GameInstance.GetQuestsSystem(this.m_game).GetFact(StringToName(name)))");
  }
}
