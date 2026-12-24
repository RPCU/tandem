// Objectives a guest can read (docs/architecture/story-coop.md plan 5;
// story.md, "Journal, tracker, markers"): what the journal mirror cannot
// carry by entry states.
//
// - Counters ("3/5"): the quest system's, with no script setter
//   (JournalManager.GetObjectiveCurrentCounter). The host sends each active
//   objective's (proto::QuestObjectives); a guest's tracker, its quest
//   details and its journal show the host's (the wraps below, which only
//   read) and are redrawn when they change.
// - The tracked objective's pin on an entity its quest spawned: on the
//   guest the entity is a proxy (another entity id) or nothing, so the
//   game's own pin points nowhere. The host sends where its pin is and the
//   NPC it is on; a guest whose own pin does not resolve there gets a quest
//   pin of ours, on the NPC's proxy or at the place, which takes the game's
//   own pin's tracking (story::PinFor).
public class TandemObjectives {
  private let m_game: GameInstance;
  private let m_journal: wref<JournalManager>;
  private let m_listening: Bool;
  private let m_nextAt: Float;
  // Host: the objectives with a counter, and their values.
  private let m_counterIds: array<Uint32>;
  private let m_counterValues: array<Int32>;
  // Guest: the host's set changed (redraw the trackers, place the pins).
  private let m_dirty: Bool;
  // Guest: our pins, by the host's objective: their id, how placed
  // (story::PinFor), the proxy one is on.
  private let m_pinObjectives: array<Uint32>;
  private let m_pinIds: array<NewMappinID>;
  private let m_pinModes: array<Int32>;
  private let m_pinOn: array<EntityID>;
  // When each was asked for, and how often again (story::PinLost).
  private let m_pinAt: array<Float>;
  private let m_pinAgain: array<Int32>;
  // Pins taken back, and when: the full queue drops that request too, and a
  // registration only late would come after it, a marker nobody takes off.
  // Looked for a while longer (TakeOff).
  private let m_offIds: array<NewMappinID>;
  private let m_offAt: array<Float>;
  private let m_now: Float;
  // Host: the last set sent (its sizes), and the test counter (story
  // objectives test: the tracked objective's counter said as 3).
  private let m_sentCounters: Int32;
  private let m_sentPins: Int32;
  private let m_testCounter: Bool;

  public func Start(game: GameInstance, journal: wref<JournalManager>) -> Void {
    this.m_game = game;
    this.m_journal = journal;
  }

  public func Stop() -> Void {
    this.Unlisten();
    this.ClearPins();
    ArrayClear(this.m_counterIds);
    ArrayClear(this.m_counterValues);
  }

  // ---- host ----

  public func HostStart() -> Void {
    if !this.m_listening && IsDefined(this.m_journal) {
      this.m_journal.RegisterScriptCallback(this, n"OnCounter", gameJournalListenerType.Counter);
      this.m_listening = true;
    }
    ArrayClear(this.m_counterIds);
    ArrayClear(this.m_counterValues);
    this.m_nextAt = 0.0;
    this.m_testCounter = false;
  }

  private func Unlisten() -> Void {
    if this.m_listening && IsDefined(this.m_journal) {
      this.m_journal.UnregisterScriptCallback(this, n"OnCounter");
    }
    this.m_listening = false;
  }

  // job thread safe: calls TandemStory.CounterSeen, a native that only
  // queues (the tick reads the counter).
  protected cb func OnCounter(hash: Uint32, className: CName, notifyOption: JournalNotifyOption, changeType: JournalChangeType) -> Bool {
    TandemStory.CounterSeen(hash);
    return false;
  }

  // The host's journal snapshot (Story.reds HostTick): each entry with a
  // counter among them.
  public func FromSnapshot(hashes: array<Uint32>) -> Void {
    ArrayClear(this.m_counterIds);
    ArrayClear(this.m_counterValues);
    for hash in hashes {
      let objective = this.m_journal.GetEntry(hash) as JournalQuestObjective;
      if IsDefined(objective) && objective.HasCounter() {
        ArrayPush(this.m_counterIds, hash);
        ArrayPush(this.m_counterValues, 0);
      }
    }
    this.m_nextAt = 0.0;
  }

  // Twice a second: the counters seen to change, then the whole set (the
  // active objectives' counters, the tracked objective's pin), sent when it
  // is news (story::ObjectivesNews).
  public func HostTick(now: Float) -> Void {
    if now < this.m_nextAt && this.m_nextAt - now <= 0.5 {
      return;
    }
    this.m_nextAt = now + 0.5;
    let seen = TandemStory.CountersSeen();
    for hash in seen {
      if !ArrayContains(this.m_counterIds, hash) && ArraySize(this.m_counterIds) < 128 {
        ArrayPush(this.m_counterIds, hash);
        ArrayPush(this.m_counterValues, 0);
      }
    }
    TandemStory.ObjectivesBegin();
    let counters = this.SayCounters();
    let pins = this.HostPin() ? 1 : 0;
    if TandemStory.ObjectivesSend() {
      this.m_sentCounters = counters;
      this.m_sentPins = pins;
      TandemNative.LogDebug(s"objectives: the host's set sent (\(counters) counters, \(pins) pins)");
    }
  }

  // The active objectives' counters into the set being built (the tracked
  // one's as 3 under the test); how many.
  private func SayCounters() -> Int32 {
    let counters = 0;
    let tracked: wref<JournalQuestObjective> = null;
    if this.m_testCounter {
      tracked = this.m_journal.GetTrackedEntry() as JournalQuestObjective;
    }
    let trackedHash = IsDefined(tracked) ? Cast<Uint32>(this.m_journal.GetEntryHash(tracked)) : 0u;
    let i = 0;
    while i < ArraySize(this.m_counterIds) {
      let objective = this.m_journal.GetEntry(this.m_counterIds[i]) as JournalQuestObjective;
      if this.m_counterIds[i] != trackedHash && IsDefined(objective) && Equals(this.m_journal.GetEntryState(objective), gameJournalEntryState.Active) {
        TandemStory.ObjectiveCounter(this.m_counterIds[i], this.m_journal.GetObjectiveCurrentCounter(objective));
        counters += 1;
      }
      i += 1;
    }
    if trackedHash != 0u {
      TandemStory.ObjectiveCounter(trackedHash, 3);
      counters += 1;
    }
    return counters;
  }

  // story objectives [test]: what the host says, or what we read of it.
  public func Command(test: Bool, host: Bool) -> Void {
    if host {
      if test {
        this.m_testCounter = true;
        this.m_nextAt = 0.0;
      }
      TandemNative.Log(s"objectives: host, \(this.m_sentCounters) counters and \(this.m_sentPins) pins said\(this.m_testCounter ? ", the tracked objective's counter as 3" : "")");
      return;
    }
    let tracked = this.m_journal.GetTrackedEntry();
    let counter = IsDefined(tracked) ? TandemStory.HostCounter(Cast<Uint32>(this.m_journal.GetEntryHash(tracked))) : -1;
    let hostPins = TandemStory.HostPins();
    TandemNative.Log(s"objectives: guest, the host's tracked objective's counter \(counter), the host's pins \(ArraySize(hostPins)), ours \(ArraySize(this.m_pinIds))");
  }

  // The tracked objective's pin, when it is on an entity (an NPC, a car, a
  // device the quest spawned): a static one resolves on every game.
  private func HostPin() -> Bool {
    let objective = this.m_journal.GetTrackedEntry() as JournalQuestObjective;
    if !IsDefined(objective) {
      return false;
    }
    let phase = this.m_journal.GetParentEntry(objective);
    if !IsDefined(phase) {
      return false;
    }
    let mappin = GameInstance.GetMappinSystem(this.m_game).GetMappinFromObjective(phase, objective);
    if !IsDefined(mappin) || !mappin.IsQuestMappin() || mappin.IsStatic() || !(mappin.IsQuestNPCMappin() || mappin.IsQuestEntityMappin()) {
      return false;
    }
    let system = TandemSystem.Of(this.m_game);
    let npcs = IsDefined(system) ? system.Npcs() : null;
    let npc = IsDefined(npcs) ? npcs.NpcOf(mappin.GetEntityID()) : 0u;
    let at = mappin.GetWorldPosition();
    TandemStory.ObjectivePin(Cast<Uint32>(this.m_journal.GetEntryHash(objective)), Cast<Uint32>(this.m_journal.GetEntryHash(phase)), npc, EnumInt(mappin.GetVariant()), at.X, at.Y, at.Z);
    return true;
  }

  // ---- guest ----

  // The host's set changed (event 49).
  public func OnHostObjectives() -> Void {
    this.m_dirty = true;
  }

  // Twice a second, and at once when the host's set changed: the trackers
  // redrawn with the host's counters, our pins placed.
  public func GuestTick(now: Float) -> Void {
    if !this.m_dirty && now < this.m_nextAt && this.m_nextAt - now <= 0.5 {
      return;
    }
    this.m_nextAt = now + 0.5;
    this.m_now = now;
    this.TakeOff();
    if this.m_dirty {
      this.m_dirty = false;
      this.RedrawTracker();
    }
    // Our journal is the host's only under the freeze.
    if TandemStory.Frozen() {
      this.PlacePins(now);
    } else {
      if ArraySize(this.m_pinIds) > 0 {
        this.ClearPins();
      }
    }
  }

  private func RedrawTracker() -> Void {
    let layer = GameInstance.GetInkSystem().GetLayer(n"inkHUDLayer");
    if !IsDefined(layer) {
      return;
    }
    for controller in layer.GetGameControllers() {
      let tracker = controller as QuestTrackerGameController;
      if IsDefined(tracker) {
        tracker.TandemRedraw();
      }
    }
  }

  // script logic: places, moves and takes back the game's pins as
  // story::PinFor answers for each of the host's; what each takes is read
  // from our game (our own pin, the proxy).
  private func PlacePins(now: Float) -> Void {
    let pins = TandemStory.HostPins();
    let mappins = GameInstance.GetMappinSystem(this.m_game);
    let kept: array<Uint32>;
    for pin in pins {
      let at = Vector4(pin.x, pin.y, pin.z, 1.0);
      let objective = this.m_journal.GetEntry(pin.objective);
      let phase = this.m_journal.GetEntry(pin.phase);
      let own: wref<IMappin>;
      if IsDefined(objective) && IsDefined(phase) {
        own = mappins.GetMappinFromObjective(phase, objective);
      }
      let ownDistance = -1.0;
      if IsDefined(own) {
        let ownAt = own.GetWorldPosition();
        if ownAt.X != 0.0 || ownAt.Y != 0.0 || ownAt.Z != 0.0 {
          ownDistance = Vector4.Distance(ownAt, at);
        }
      }
      let proxy: wref<GameObject>;
      if pin.npc != 0u {
        let system = TandemSystem.Of(this.m_game);
        let npcs = IsDefined(system) ? system.Npcs() : null;
        if IsDefined(npcs) {
          proxy = GameInstance.FindEntityByID(this.m_game, npcs.EntityOfNpc(pin.npc)) as GameObject;
        }
      }
      let mode = TandemStory.PinFor(IsDefined(proxy), ownDistance);
      if mode != 0 {
        ArrayPush(kept, pin.objective);
        let index = ArrayFindFirst(this.m_pinObjectives, pin.objective);
        let onId = IsDefined(proxy) ? proxy.GetEntityID() : EntityID.FromHash(0ul);
        if index >= 0 && (this.m_pinModes[index] != mode || (mode == 1 && this.m_pinOn[index] != onId)) {
          this.Unpin(index);
          index = -1;
        }
        let again = 0;
        if index >= 0 && this.Lost(index, now) {
          again = this.m_pinAgain[index] + 1;
          this.Unpin(index);
          index = -1;
        }
        if index < 0 {
          let data: MappinData;
          data.mappinType = t"Mappins.QuestDynamicMappinDefinition";
          data.variant = IntEnum<gamedataMappinVariant>(pin.variant);
          data.active = true;
          let id = mode == 1 ? mappins.RegisterMappinWithObject(data, proxy, n"roleMappin") : mappins.RegisterMappin(data, at);
          ArrayPush(this.m_pinObjectives, pin.objective);
          ArrayPush(this.m_pinIds, id);
          ArrayPush(this.m_pinModes, mode);
          ArrayPush(this.m_pinOn, onId);
          ArrayPush(this.m_pinAt, now);
          ArrayPush(this.m_pinAgain, again);
          TandemNative.Log(s"objectives: our pin for the host's objective \(pin.objective) \(mode == 1 ? s"on its NPC \(pin.npc)" : "at its place")");
          if IsDefined(own) {
            mappins.SetMappinTrackingAlternative(own.GetNewMappinID(), id);
          }
        } else {
          if mode == 2 {
            mappins.SetMappinPosition(this.m_pinIds[index], at);
          }
        }
      }
    }
    let i = ArraySize(this.m_pinObjectives) - 1;
    while i >= 0 {
      if !ArrayContains(kept, this.m_pinObjectives[i]) {
        this.Unpin(i);
      }
      i -= 1;
    }
  }

  // The game dropped our pin's registration (its mappin queue was full, a
  // save loading): the guest had no quest marker until its next objective.
  private func Lost(index: Int32, now: Float) -> Bool {
    let found = IsDefined(GameInstance.GetMappinSystem(this.m_game).GetMappin(this.m_pinIds[index]));
    if !TandemStory.PinLost(found, now - this.m_pinAt[index], this.m_pinAgain[index]) {
      return false;
    }
    TandemNative.Log(s"objectives: our pin for the host's objective \(this.m_pinObjectives[index]) was dropped by the game: placed again (\(this.m_pinAgain[index] + 1))");
    return true;
  }

  // The pins taken back in the last 30 s that the game has all the same (the
  // request to take one off dropped, or its registration late): taken off
  // again.
  private func TakeOff() -> Void {
    let mappins = GameInstance.GetMappinSystem(this.m_game);
    let i = ArraySize(this.m_offIds) - 1;
    while i >= 0 {
      if this.m_now - this.m_offAt[i] > 30.0 || this.m_now < this.m_offAt[i] {
        ArrayErase(this.m_offIds, i);
        ArrayErase(this.m_offAt, i);
      } else if this.m_now > this.m_offAt[i] && IsDefined(mappins.GetMappin(this.m_offIds[i])) {
        mappins.UnregisterMappin(this.m_offIds[i]);
      }
      i -= 1;
    }
  }

  private func Unpin(index: Int32) -> Void {
    GameInstance.GetMappinSystem(this.m_game).UnregisterMappin(this.m_pinIds[index]);
    ArrayPush(this.m_offIds, this.m_pinIds[index]);
    ArrayPush(this.m_offAt, this.m_now);
    ArrayErase(this.m_pinObjectives, index);
    ArrayErase(this.m_pinIds, index);
    ArrayErase(this.m_pinModes, index);
    ArrayErase(this.m_pinOn, index);
    ArrayErase(this.m_pinAt, index);
    ArrayErase(this.m_pinAgain, index);
  }

  // The session's end, our leave: our pins go.
  public func ClearPins() -> Void {
    let i = ArraySize(this.m_pinObjectives) - 1;
    while i >= 0 {
      this.Unpin(i);
      i -= 1;
    }
    this.m_dirty = true;
  }
}

// The host's counter of an objective while we show the host's story (our
// quest system frozen under it; else ours): the trackers below show it.
public static func TandemHostCounter(entry: wref<JournalQuestObjectiveBase>, ours: Int32) -> Int32 {
  if !IsDefined(entry) || !TandemStory.Frozen() {
    return ours;
  }
  let journal = GameInstance.GetJournalManager(GetGameInstance());
  let host = IsDefined(journal) ? TandemStory.HostCounter(Cast<Uint32>(journal.GetEntryHash(entry))) : -1;
  return host >= 0 ? host : ours;
}

// The tracker redrawn (its own update, as on the journal's Counter
// callback; story tick only).
@addMethod(QuestTrackerGameController)
public final func TandemRedraw() -> Void {
  this.UpdateTrackerData();
}

// job thread safe: reads the host's counter (a native that only reads),
// then the wrapped call.
@wrapMethod(QuestTrackerObjectiveLogicController)
public final func SetData(const objectiveTitle: script_ref<String>, isTracked: Bool, isOptional: Bool, currentCounter: Int32, totalCounter: Int32, objectiveEntry: wref<JournalQuestObjective>, isQuestType: Bool) -> Void {
  wrappedMethod(objectiveTitle, isTracked, isOptional, TandemHostCounter(objectiveEntry, currentCounter), totalCounter, objectiveEntry, isQuestType);
}

// job thread safe: as above.
@wrapMethod(QuestDetailsObjectiveController)
public final func Setup(objective: wref<JournalQuestObjective>, journalManager: wref<JournalManager>, currentCounter: Int32, totalCounter: Int32, opt isTracked: Bool) -> Void {
  wrappedMethod(objective, journalManager, TandemHostCounter(objective, currentCounter), totalCounter, isTracked);
}

// job thread safe: as above.
@wrapMethod(ABaseQuestObjectiveWrapper)
public final func Init(questObjective: wref<JournalQuestObjectiveBase>, objectiveStatus: gameJournalEntryState, isTracked: Bool, uniqueId: Int32, currentCounter: Int32, totalCounter: Int32) -> Void {
  wrappedMethod(questObjective, objectiveStatus, isTracked, uniqueId, TandemHostCounter(questObjective, currentCounter), totalCounter);
}
