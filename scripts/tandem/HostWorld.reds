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
  private let m_entriesRead: Bool; // host: each looked at once in this world
  // Host: said once this session.
  private let m_said: Bool;
  private let m_lastSend: Float;
  // Guest: the overlay said on, and the entries that would not take (no
  // such community here: tried again 30 s after, m_refusedAt; said once a
  // session each, m_refusedSaid).
  private let m_on: Bool;
  private let m_refused: array<Int32>;
  private let m_refusedAt: array<Float>;
  private let m_refusedSaid: array<Int32>;
  // Entries switched no faster than one each 0.1 s (m_nextChange), and
  // none off while its people stand near our V or in its picture (said once a
  // session).
  private let m_now: Float;
  private let m_nextChange: Float;
  // Of this session: entries switched off and on, those that wait for their
  // people to leave our world, and since when (SayEntries).
  private let m_entriesOff: Int32;
  private let m_entriesOn: Int32;
  private let m_waits: array<Int32>;
  private let m_waitsAt: array<Float>;
  private let m_liveSaid: Bool;
  // World nodes and prefab variants (HostWorldNodes): the catalogue's refs
  // resolved in our world (m_key: the next one, nodes then prefabs); our
  // world's state read once a second; the guest's pass over nodes then
  // variants, a few switches a tick; what it did, said when it changes.
  private let m_key: Int32;
  private let m_keysSaid: Bool;
  private let m_lastState: Float;
  private let m_stateRead: Bool;
  private let m_nodesSaid: Bool;
  // (test) variants `story world variant` switched, "REF NAME", and whether
  // each was shown before: put back by the test reset.
  private let m_staged: array<String>;
  private let m_stagedShown: array<Bool>;
  private let m_node: Int32;
  private let m_nodesLeft: Int32;
  private let m_nodeRefused: array<Int32>;
  private let m_nodesSwitched: Int32;
  private let m_nodesLine: String;
  private let m_nodeRefusedSaid: Bool;
  private let m_passSaid: Bool;
  private let m_oursOnlySaid: Bool;
  // The second way home chosen (tandem.ini host_world = off), registered.
  private let m_offChosen: Bool;

  public func Start(game: GameInstance, story: ref<TandemStorySystem>) -> Void {
    this.m_game = game;
    this.m_story = story;
    this.m_record = new TandemVRecord();
    this.m_record.Start(game, story);
    this.m_fact = 0;
    this.m_entry = 0;
    this.m_entriesRead = false;
    this.m_said = false;
    this.m_on = false;
    // tandem.ini's choice, said from the start: a game started again after a
    // crash in a session has it too (hostworld-crash-facts).
    if TandemWorldOverlay.Enabled() && !TandemWorldOverlay.EntriesOn() {
      TandemDegraded.Chosen("host entries", "tandem.ini host_entries = off");
    }
  }

  public func Record() -> ref<TandemVRecord> {
    return this.m_record;
  }

  // One way home (story-coop.md, decision 7): the trip home. A guest whose
  // tandem.ini keeps its own world takes the second way, in place (the
  // journal, pins and prefabs put back, `leave`, the gates' notices, the
  // stranded step): kept selectable until hostworld-* pass in game, and
  // registered as the switch it is.
  private func OwnWorldChosen(isHost: Bool, inSession: Bool) -> Void {
    if inSession && !isHost && !TandemWorldOverlay.Enabled() && !this.m_offChosen {
      this.m_offChosen = true;
      TandemDegraded.Chosen("host world", "tandem.ini host_world = off: our own world, the way home in place");
    }
  }

  // On the story's tick (ten times a second).
  public func Tick(now: Float, isHost: Bool, inSession: Bool, playing: Bool) -> Void {
    this.m_now = now;
    this.m_record.Tick(now, isHost, inSession, playing);
    this.OwnWorldChosen(isHost, inSession);
    if !TandemWorldOverlay.Enabled() || !inSession || !playing {
      if !inSession {
        this.m_said = false;
        this.m_liveSaid = false;
        this.m_nodesSaid = false;
        // (the keys' line said each session, not once a game run: a game
        // that joined before said none at its next join, scenarios-patterns)
        this.m_keysSaid = false;
        this.m_stateRead = false;
        this.m_nodeRefusedSaid = false;
        this.m_passSaid = false;
        this.m_oursOnlySaid = false;
        this.m_nodesLine = "";
        ArrayClear(this.m_refused);
        ArrayClear(this.m_refusedAt);
        ArrayClear(this.m_refusedSaid);
        if this.m_on {
          this.m_on = false;
          this.SayEntries();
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

  // script logic: engine glue (reads our facts, entries and world state a
  // chunk a tick, and says them on core's word: hostworld::Reader and
  // NodesMessage decide what changed).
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
        // A community our world does not find now is not said off: the
        // guest switched an entry it has off when ours was only out of
        // reach. Its last word stands (none: off, as before).
        // A spawner of one NPC or car, which a guest only switches off: one
        // our world does not find is said on, so that the guest leaves its own.
        let ref = CreateNodeRef(TandemWorldOverlay.EntryRef(index));
        let found = IsDefined(world.GetCommunity(ref)) || IsDefined(world.GetPopulationSpawner(ref));
        if found || TandemWorldOverlay.EntrySpawner(index) {
          TandemWorldOverlay.HostEntry(index, active || !found, phase);
        }
        this.m_entry = (this.m_entry + 1) % entries;
        this.m_entriesRead = this.m_entriesRead || this.m_entry == 0;
        i += 1;
      }
    }
    // Once a pass of the facts has been read, and one of the entries (some
    // 8 s: a guest takes those not said for off), at most once a second.
    let read = this.m_entriesRead || entries == 0 || !IsDefined(world) || !world.IsReady();
    if now - this.m_lastSend >= 1.0 && (this.m_said || this.m_fact < 40 && read) {
      this.m_lastSend = now;
      TandemWorldOverlay.HostSend(!this.m_said);
      this.m_said = true;
    }
    // Our world nodes and variants, read and said once a second.
    if this.ResolveKeys() && now - this.m_lastState >= 1.0 {
      this.m_lastState = now;
      if TandemWorldOverlay.StateRead() {
        TandemWorldOverlay.HostNodesSend(!this.m_nodesSaid);
        this.m_nodesSaid = true;
      }
    }
  }

  // ---- world nodes and prefab variants (both ends) ----

  private func GlobalRef(ref: String) -> GlobalNodeRef {
    return ResolveNodeRef(CreateNodeRef(ref), Cast<GlobalNodeRef>(GlobalNodeID.GetRoot()));
  }

  // A ref's global node hash in our world (0: it names nothing here).
  private func GlobalHash(ref: String) -> Uint64 {
    let global = this.GlobalRef(ref);
    if !GlobalNodeRef.IsDefined(global) {
      return 0ul;
    }
    let id = Cast<EntityID>(global);
    return EntityID.ToHash(id);
  }

  // The catalogue's nodes and prefabs (the variants', then the quest prefabs
  // only the story streams in: TandemStory.PrefabsTick's) resolved, 64 a tick; true once all are.
  private func ResolveKeys() -> Bool {
    let nodes = TandemWorldOverlay.NodeCount();
    let prefabs = nodes + TandemWorldOverlay.PrefabCount();
    let total = prefabs + TandemWorldOverlay.StoryPrefabCount();
    let i = 0;
    while i < 64 && this.m_key < total {
      if this.m_key < nodes {
        TandemWorldOverlay.NodeKey(this.m_key, this.GlobalHash(TandemWorldOverlay.NodeRef(this.m_key)));
      } else if this.m_key < prefabs {
        TandemWorldOverlay.PrefabKey(this.m_key - nodes, this.GlobalHash(TandemWorldOverlay.PrefabRef(this.m_key - nodes)));
      } else {
        TandemWorldOverlay.StoryPrefabKey(this.m_key - prefabs, this.GlobalHash(TandemWorldOverlay.StoryPrefabRef(this.m_key - prefabs)));
      }
      this.m_key += 1;
      i += 1;
    }
    if this.m_key < total {
      return false;
    }
    if !this.m_keysSaid {
      this.m_keysSaid = true;
      TandemNative.Log(s"host world: \(TandemWorldOverlay.KeysResolved()) of the catalogue's \(total) story world nodes and prefabs name a node in our world");
    }
    return true;
  }

  // script logic: engine glue (reads our world's state once a second and
  // switches what differs, a few a tick); what to set is core's
  // (hostworld::Overlay, through WantNode/WantVariant).
  private func NodesTick(world: ref<WorldStateSystem>) -> Void {
    if !TandemWorldOverlay.NodesUsable() || !this.ResolveKeys() {
      return;
    }
    if this.m_now - this.m_lastState >= 1.0 {
      this.m_lastState = this.m_now;
      // Unavailable: the feature `world nodes` is off, and says so itself.
      this.m_stateRead = TandemWorldOverlay.StateRead();
    }
    if !this.m_stateRead {
      return;
    }
    let nodes = TandemWorldOverlay.NodeCount();
    let total = nodes + TandemWorldOverlay.VariantCount();
    // (A quest's own node switches a dozen at once.)
    this.m_nodesLeft = 4;
    let i = 0;
    while i < 64 && i < total && this.m_nodesLeft > 0 {
      this.ApplyNode(world, this.m_node, nodes);
      this.m_node = (this.m_node + 1) % total;
      if this.m_node == 0 {
        this.NodesPassDone();
      }
      i += 1;
    }
  }

  // `index`: a node (below `nodes`), else a variant.
  // script logic: engine glue (what to set is core's, WantNode and
  // WantVariant; the rest guards the engine call: our pace, a ref that names
  // nothing here). Near our V too, as a quest does it before the player's eyes:
  // the quest node only queues the change for the streaming (research story.md
  // §13.660); until 2027-01-02 one within 250 m waited, and a guest beside the
  // host never saw what the host's quest changed around them.
  private func ApplyNode(world: ref<WorldStateSystem>, index: Int32, nodes: Int32) -> Void {
    if ArrayContains(this.m_nodeRefused, index) {
      return;
    }
    let isNode = index < nodes;
    let i = isNode ? index : index - nodes;
    let want = isNode ? TandemWorldOverlay.WantNode(i, TandemWorldOverlay.NodeNow(i)) : TandemWorldOverlay.WantVariant(i, TandemWorldOverlay.VariantNow(i));
    if want < 0 {
      return;
    }
    let ref = isNode ? TandemWorldOverlay.NodeRef(i) : TandemWorldOverlay.PrefabRef(TandemWorldOverlay.VariantPrefab(i));
    let what = isNode ? ref : s"\(ref) \(TandemWorldOverlay.VariantName(i))";
    let resolved = isNode ? TandemWorldOverlay.NodeResolved(i) : TandemWorldOverlay.VariantResolved(i);
    if !resolved {
      ArrayPush(this.m_nodeRefused, index);
      if !this.m_nodeRefusedSaid {
        this.m_nodeRefusedSaid = true;
        TandemDegraded.Fallback("host world node", s"\(what) and others: no such node in our world");
      }
      return;
    }
    // The freeze lets these two node types through only when it knows
    // them: without that the switch is refused like any story node, and
    // was counted as done and tried again at every pass.
    if !TandemWorldOverlay.TogglePass(true) {
      ArrayPush(this.m_nodeRefused, index);
      if !this.m_passSaid {
        this.m_passSaid = true;
        TandemDegraded.Fallback("host world node", s"\(what) and others: the quest freeze cannot let world nodes through");
      }
      return;
    }
    this.Switch(world, isNode, ref, TandemWorldOverlay.VariantName(i), want == 1);
    TandemWorldOverlay.TogglePass(false);
    this.m_nodesLeft -= 1;
    this.m_nodesSwitched += 1;
    TandemNative.LogDebug(s"host world: \(isNode ? "node" : "variant") \(what) \(want == 1 ? "shown" : "hidden")");
  }

  // Codeware's: each executes the quest node a quest would (let through our
  // quest freeze by TogglePass).
  private func Switch(world: ref<WorldStateSystem>, isNode: Bool, ref: String, variant: String, show: Bool) -> Void {
    if isNode {
      world.ToggleNode(CreateNodeRef(ref), show);
    } else {
      world.ToggleVariant(CreateNodeRef(ref), StringToName(variant), show);
    }
  }

  // A whole pass over the nodes and variants: what it did, said when it
  // changed; those our story alone set, said once a session.
  private func NodesPassDone() -> Void {
    let oursOnly = TandemWorldOverlay.OursOnly();
    let line = s"host world: the host's world nodes and variants here: \(this.m_nodesSwitched) switched, \(ArraySize(this.m_nodeRefused)) not in our world, \(TandemWorldOverlay.NodesPutBack()) of our own story's put back as the world has them, \(oursOnly) our own story's alone";
    if !Equals(line, this.m_nodesLine) {
      this.m_nodesLine = line;
      TandemNative.Log(line);
    }
    if oursOnly > 0 && !this.m_oursOnlySaid {
      this.m_oursOnlySaid = true;
      TandemDegraded.Fallback("host world node", s"\(oursOnly) world nodes or prefab variants our own story set and the host's never did: left as ours");
    }
  }

  // An entry of the catalogue in our world now: active, and the one phase
  // it names (several or none: "").
  private func EntryActive(world: ref<WorldStateSystem>, index: Int32, out phase: String) -> Bool {
    phase = "";
    let ref = CreateNodeRef(TandemWorldOverlay.EntryRef(index));
    let community = world.GetCommunity(ref);
    if !IsDefined(community) {
      // (A phase may switch a spawner by a community's node: People.reds.)
      let spawner = world.GetPopulationSpawner(ref);
      return IsDefined(spawner) && spawner.IsActive();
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
    if !IsDefined(world) || !world.IsReady() {
      return;
    }
    this.NodesTick(world);
    if !entriesOn {
      return;
    }
    let entries = TandemWorldOverlay.EntryCount();
    i = 0;
    // (The pass stops at a switch: the next one waits its turn, not a pass.)
    while i < 64 && i < entries && this.m_now >= this.m_nextChange {
      let index = this.m_entry % entries;
      this.ApplyEntry(world, index);
      this.m_entry = (this.m_entry + 1) % entries;
      i += 1;
    }
  }

  // An entry to switch off that the host's world had, whose people would vanish
  // before our V's eyes: one of its community near our V or in its picture
  // (hostworld::Overlay::GoesNow; our own story's people go at once, beside
  // the host). The
  // engine's ids for them are no sign (they stay with every body gone), and
  // no crash hangs on it any more: the switch is queued for the community
  // system's own pass (People.reds), not run beside it as Codeware's, which
  // read a stub gone (2026-11-29).
  private func EntryLive(index: Int32) -> Bool {
    let look = TandemPeople.Look(this.m_game, s"c \(TandemWorldOverlay.EntryRef(index))");
    let story = TandemStorySystem.Get(this.m_game);
    let away = IsDefined(story) ? story.DistanceToHost() : -1.0;
    return !TandemWorldOverlay.EntryGoes(index, away >= 0.0 && away < 100.0, look.bodies, look.nearest, look.seen);
  }

  // script logic: engine glue (what to do is core's, WantEntry; the rest
  // guards the engine call: our pace, its people in our world, a community
  // our world does not find now, tried again later).
  private func ApplyEntry(world: ref<WorldStateSystem>, index: Int32) -> Void {
    let refused = ArrayFindFirst(this.m_refused, index);
    if refused >= 0 && this.m_now - this.m_refusedAt[refused] < 30.0 {
      return;
    }
    let phase = "";
    let ours = this.EntryActive(world, index, phase);
    let act = TandemWorldOverlay.WantEntry(index, ours);
    this.NoteWait(index, act == 2 && this.EntryLive(index));
    if act == 0 {
      return;
    }
    let ref = CreateNodeRef(TandemWorldOverlay.EntryRef(index));
    let name = TandemWorldOverlay.EntryName(index);
    if ArrayContains(this.m_waits, index) {
      // Asked again at its next pass (about 7 s), until our V cannot see it.
      if !this.m_liveSaid {
        this.m_liveSaid = true;
        TandemDegraded.Fallback("host entry", s"\(TandemWorldOverlay.EntryRef(index)) \(name) and others: their people stand near our V or in its picture, switched off once they do not");
      }
      return;
    }
    if !IsDefined(world.GetCommunity(ref)) && IsDefined(world.GetPopulationSpawner(ref)) {
      // Its one NPC or car is the host's to show (its proxy), never ours to
      // put beside it: only switched off.
      if act == 1 {
        return;
      }
    } else if !IsDefined(world.GetCommunity(ref)) {
      // Not streamed in our world, or not resolved by this ref: tried
      // again 30 s later (we may have come near it), said once.
      if refused >= 0 {
        this.m_refusedAt[refused] = this.m_now;
      } else {
        ArrayPush(this.m_refused, index);
        ArrayPush(this.m_refusedAt, this.m_now);
      }
      if !ArrayContains(this.m_refusedSaid, index) {
        ArrayPush(this.m_refusedSaid, index);
        TandemDegraded.Fallback("host entry", s"\(TandemWorldOverlay.EntryRef(index)) \(name): no such community here");
      }
      return;
    }
    if refused >= 0 {
      ArrayErase(this.m_refused, refused);
      ArrayErase(this.m_refusedAt, refused);
    }
    let people = s"c \(TandemWorldOverlay.EntryRef(index))\(StrLen(name) > 0 ? s" \(name)" : "")";
    let wanted = act == 1 && StrLen(name) > 0 ? TandemWorldOverlay.WantPhase(index) : "";
    let phase = StrLen(wanted) > 0 ? StringToName(wanted) : n"None";
    if !TandemPeople.Switch(people, act == 1, phase) {
      return; // (the entry "community switch" says why)
    }
    this.m_entriesOn += act == 1 ? 1 : 0;
    this.m_entriesOff += act == 1 ? 0 : 1;
    this.m_nextChange = this.m_now + 0.1;
    TandemNative.LogDebug(s"host world: entry \(TandemWorldOverlay.EntryRef(index)) \(name) \(act == 1 ? "on" : "off")");
  }

  // An entry the host's word asks to switch waits, or no longer does.
  private func NoteWait(index: Int32, waits: Bool) -> Void {
    let at = ArrayFindFirst(this.m_waits, index);
    if waits && at < 0 {
      ArrayPush(this.m_waits, index);
      ArrayPush(this.m_waitsAt, this.m_now);
    } else if !waits && at >= 0 {
      ArrayErase(this.m_waits, at);
      ArrayErase(this.m_waitsAt, at);
    }
  }

  // The session's end: what became of the entries the host's word asked for.
  private func SayEntries() -> Void {
    let waiting = ArraySize(this.m_waits);
    let missing = ArraySize(this.m_refused);
    let words = "";
    let i = 0;
    while i < waiting && i < 5 {
      let index = this.m_waits[i];
      words += s"; \(TandemWorldOverlay.EntryRef(index)) \(TandemWorldOverlay.EntryName(index)) \(this.m_now - this.m_waitsAt[i]) s";
      i += 1;
    }
    TandemNative.Log(s"host world: story entries of this session: \(this.m_entriesOff + this.m_entriesOn + waiting + missing) asked, \(this.m_entriesOff) switched off, \(this.m_entriesOn) on, \(missing) not in our world, \(waiting) waiting for their people to the end\(words)");
    this.m_entriesOff = 0;
    this.m_entriesOn = 0;
    ArrayClear(this.m_waits);
    ArrayClear(this.m_waitsAt);
  }

  public func Stop() -> Void {
    this.m_record.Stop();
  }

  // tools/game.sh cmd world [facts|entries|before]: the overlay's state.
  public func Report(what: String) -> Void {
    let quests = GameInstance.GetQuestsSystem(this.m_game);
    TandemNative.Log(s"world: enabled \(TandemWorldOverlay.Enabled()), heard \(TandemWorldOverlay.Heard()), usable \(TandemWorldOverlay.Usable()), overlay \(TandemWorldOverlay.Overlay()), home step \(TandemWorldOverlay.HomeStep()), trip home \(TandemWorldOverlay.TripHome()), facts changed \(TandemWorldOverlay.FactsChanged()), entries changed \(TandemWorldOverlay.EntriesChanged()), record pending \(TandemWorldOverlay.RecordPending()), a checkpoint of this playthrough \(GameInstance.GetSystemRequestsHandler().HasLastCheckpoint())");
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

  // tools/game.sh cmd story world nodes: the world nodes' and variants' state.
  // With the host's word: how many still differ from it now (read afresh),
  // and how many of those are not in our world.
  // script logic: a test command's report (counts what core's WantNode and
  // WantVariant still ask, and why each waits).
  public func ReportNodes() -> Void {
    let differ = 0;
    let missing = 0;
    if TandemWorldOverlay.NodesUsable() && this.m_key > 0 && TandemWorldOverlay.StateRead() {
      let nodes = TandemWorldOverlay.NodeCount();
      let total = nodes + TandemWorldOverlay.VariantCount();
      let index = 0;
      while index < total {
        let isNode = index < nodes;
        let i = isNode ? index : index - nodes;
        let want = isNode ? TandemWorldOverlay.WantNode(i, TandemWorldOverlay.NodeNow(i)) : TandemWorldOverlay.WantVariant(i, TandemWorldOverlay.VariantNow(i));
        if want >= 0 {
          differ += 1;
          let resolved = isNode ? TandemWorldOverlay.NodeResolved(i) : TandemWorldOverlay.VariantResolved(i);
          missing += resolved ? 0 : 1;
        }
        index += 1;
      }
    }
    TandemNative.Log(s"world: \(TandemWorldOverlay.StateReport()); keys \(this.m_key) asked, \(TandemWorldOverlay.KeysResolved()) resolved; the host's word usable \(TandemWorldOverlay.NodesUsable()); \(this.m_nodesSwitched) switched, \(differ) differ from the host's now (\(missing) not in our world: switchable left \(differ - missing)), \(TandemWorldOverlay.NodesPutBack()) of our own story's put back, \(TandemWorldOverlay.OursOnly()) our own story's alone, \(TandemWorldOverlay.TogglesPassed()) let through the freeze");
  }

  // tools/game.sh cmd story world variant REF NAME [show|hide]: one prefab
  // variant of the catalogue, its state in our world and what the host's
  // word still asks of it; with a third word, switched here first as our
  // story would (pair-hostworld-nodes: two test saves stand at one point of
  // the story, so nothing differs by itself). Not on a guest: its freeze
  // refuses it, and the overlay would put the host's back. Only a test game
  // (`test = on`) switches: a player's save would keep it.
  public func Variant(text: String) -> Void {
    let words = StrSplit(text, " ");
    if ArraySize(words) < 2 {
      TandemNative.Log("world: variant: REF NAME [show|hide]");
      return;
    }
    let index = this.VariantOf(words[0], words[1]);
    if index < 0 {
      TandemNative.Log(s"world: variant \(words[0]) \(words[1]): none of the catalogue's");
      return;
    }
    if ArraySize(words) > 2 {
      this.Stage(index, words[0], words[1], Equals(words[2], "show"));
      return;
    }
    let now = TandemWorldOverlay.StateRead() ? TandemWorldOverlay.VariantNow(index) : -2;
    TandemNative.Log(s"world: variant \(words[0]) \(words[1]): \(this.StateWord(now)) here, the host's word asks \(this.AskedWord(TandemWorldOverlay.WantVariant(index, now)))");
  }

  private func Stage(index: Int32, ref: String, name: String, show: Bool) -> Void {
    if NotEquals(TandemNative.Setting("test"), "on") {
      TandemNative.Log("world: variant: not switched, not a test game (test = on)");
      return;
    }
    if this.m_on {
      TandemNative.Log("world: variant: not switched, we are a guest in the host's world");
      return;
    }
    let piece = s"\(ref) \(name)";
    if !ArrayContains(this.m_staged, piece) {
      ArrayPush(this.m_staged, piece);
      ArrayPush(this.m_stagedShown, TandemWorldOverlay.StateRead() && TandemWorldOverlay.VariantNow(index) == 1);
    }
    this.Switch(GameInstance.GetWorldStateSystem(), false, ref, name, show);
    TandemNative.Log(s"world: variant \(piece): switched here to \(show ? "show" : "hide")");
  }

  // The test reset: what `story world variant` switched, as it was (hidden
  // where no quest had set it: the same to see).
  public func ClearTest() -> Void {
    let i = 0;
    while i < ArraySize(this.m_staged) {
      let piece = this.m_staged[i];
      this.Switch(GameInstance.GetWorldStateSystem(), false, StrBeforeFirst(piece, " "), StrAfterFirst(piece, " "), this.m_stagedShown[i]);
      TandemNative.Log(s"test reset: world variant \(piece) \(this.m_stagedShown[i] ? "shown" : "hidden") again");
      i += 1;
    }
    ArrayClear(this.m_staged);
    ArrayClear(this.m_stagedShown);
  }

  private func VariantOf(ref: String, name: String) -> Int32 {
    let i = 0;
    while i < TandemWorldOverlay.VariantCount() {
      if Equals(TandemWorldOverlay.VariantName(i), name) && Equals(TandemWorldOverlay.PrefabRef(TandemWorldOverlay.VariantPrefab(i)), ref) {
        return i;
      }
      i += 1;
    }
    return -1;
  }

  // As VariantNow says it (-2: our world's state not readable).
  private func StateWord(now: Int32) -> String {
    switch now {
      case 1:
        return "shown";
      case 0:
        return "hidden";
      case -1:
        return "never set";
    }
    return "not readable";
  }

  private func AskedWord(want: Int32) -> String {
    if want < 0 {
      return "nothing";
    }
    return want == 1 ? "it shown" : "it hidden";
  }

  // tools/game.sh cmd world fact NAME: one fact's value now.
  public func ReportFact(name: String) -> Void {
    TandemNative.Log(s"world: fact \(name) = \(GameInstance.GetQuestsSystem(this.m_game).GetFact(StringToName(name)))");
  }
}

// The join's save (progression.md, "The trip home", step 1): a join from in
// game saves our own world first, then joins. TandemSystem's own (its tick
// runs solo too): the story side runs only in a session, so a join from a
// solo world, or after the co-op menu's leave ended the story, asked a
// save whose word no tick ever read, and the join waited for ever
// (hostworld-saved-home, 2026-12-21); a solo world had no host world to ask
// it at all, and joined with no save of its own world.
//
// The save is not refused at the first look: a join 0.9 s after a load met the
// game's lock of a world just loaded, and played the whole session without the
// host's world, the last session's gains given inside it (instance c,
// 2026-12-27). It waits, a bounded time, for those gains to be given and saved
// and for a lock that passes (core: progress::JoinHoldOf). Asked again
// meanwhile, the last join asked is the one made; a leave, or hosting, drops it.
// A new V made for a join (Create a new V) saved as its opening lets it go,
// before our quests are frozen and the session's story joined: its way home,
// and what is left of it when the session is lost. The game's own quick save,
// with the join's stamp as TandemJoinSave's. The player walks its own world
// meanwhile; a scene or a fight that locks saving is waited out.
public class TandemNewVSave {
  private let m_game: GameInstance;
  private let m_story: wref<TandemStorySystem>;
  private let m_since: Float;
  private let m_askedAt: Float;
  private let m_result: Int32;
  private let m_listening: Bool;
  private let m_owedBefore: Uint64;
  private let m_said: Bool;
  // How long a lock is waited out.
  private let m_patience: Float;

  public func Begin(game: GameInstance, story: ref<TandemStorySystem>, now: Float, patience: Float) -> Void {
    this.m_patience = patience;
    this.m_game = game;
    this.m_story = story;
    this.m_since = now;
    TandemNative.Log("new V: its own save before it joins");
    TandemText.Notice(game, "HostWorld-NewVSaving");
  }

  // 0 not yet, 1 saved, -1 not to be (locked past `patience`, or no word in 30 s).
  // script logic: engine glue, two waits of its own
  public func Step(now: Float) -> Int32 {
    if this.m_askedAt > 0.0 {
      if this.m_result == 0 && now - this.m_askedAt < 30.0 {
        return 0;
      }
      let saved = this.m_result > 0;
      this.Answered(saved);
      TandemNative.Log(saved ? "new V: saved: its way home" : "new V: its save failed, or the game never answered");
      return saved ? 1 : -1;
    }
    let locks = this.Locks();
    // (A record given to this V goes on for some rounds, then its own save.)
    let home = TandemWorldOverlay.HomeStep();
    let gives = home == 4 || home == 5 || home == 3 && TandemWorldOverlay.RecordPending();
    if gives && now - this.m_since < 30.0 {
      return 0;
    }
    if NotEquals(locks, "none") {
      if !this.m_said {
        this.m_said = true;
        TandemNative.Log(s"new V: its save waits (\(locks))");
      }
      if now - this.m_since < this.m_patience {
        return 0;
      }
      TandemNative.Log(s"new V: no save could be made in \(RoundF(this.m_patience)) s (\(locks)): it joins without one");
      return -1;
    }
    this.m_askedAt = MaxF(now, 0.001);
    this.m_owedBefore = this.m_story.RecordOwed();
    this.m_story.RecordStamps(TandemWorldOverlay.JoinStamp(), this.m_story.RecordTook());
    this.AskSave();
    return 0;
  }

  protected func Locks() -> String {
    let system = TandemSystem.Of(this.m_game);
    return IsDefined(system) ? system.SaveLockNames() : "no system";
  }

  protected func AskSave() -> Void {
    let handler = GameInstance.GetSystemRequestsHandler();
    handler.RegisterToCallback(n"OnSavingComplete", this, n"OnNewVSaved");
    this.m_listening = true;
    handler.QuickSave();
  }

  // game thread only: as TandemJoinSave's; it only records.
  protected cb func OnNewVSaved(success: Bool, locks: array<gameSaveLock>) -> Bool {
    this.m_result = success ? 1 : -1;
    return false;
  }

  private func Answered(saved: Bool) -> Void {
    this.Stop();
    if !saved {
      this.m_story.RecordStamps(this.m_owedBefore, this.m_story.RecordTook());
      TandemWorldOverlay.JoinStampDrop();
    }
  }

  public func Stop() -> Void {
    if this.m_listening {
      GameInstance.GetSystemRequestsHandler().UnregisterFromCallback(n"OnSavingComplete", this, n"OnNewVSaved");
      this.m_listening = false;
    }
  }
}

public class TandemJoinSave {
  private let m_game: GameInstance;
  // The join waiting for the save (kind 1 an address or code, 2 a host ID).
  private let m_kind: Int32;
  private let m_target: String;
  // Waiting to ask the save; the save asked. Dropped: its word comes, no join.
  private let m_waiting: Bool;
  private let m_saving: Bool;
  private let m_dropped: Bool;
  private let m_waitSaid: Bool;
  // The game's word on that save, for the tick: 0 none yet, 1 written, -1 failed.
  private let m_result: Int32;
  // When the join, then its save was asked (TandemSystem's clock): a save the
  // game never answers ends as failed.
  private let m_askedAt: Float;
  private let m_listening: Bool;
  // What our save was owed before the join's save's stamp (put back when
  // that save is not written).
  private let m_owedBefore: Uint64;

  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
  }

  // A join from in game: our own world goes to disk first, then the join.
  // True: held for the save.
  public func SaveThenJoin(system: ref<TandemSystem>, kind: Int32, target: String, now: Float) -> Bool {
    // A test game never saves (saves = off): nothing to keep, no save.
    if !TandemWorldOverlay.Enabled() || !TandemWorldOverlay.SavesOn() {
      return false;
    }
    this.m_kind = kind;
    this.m_target = target;
    this.m_dropped = false;
    if this.m_waiting || this.m_saving {
      TandemNative.Log("host world: a join asked again while our own world is saved: this one is made");
      return true;
    }
    this.m_waiting = true;
    this.m_waitSaid = false;
    this.m_result = 0;
    this.m_askedAt = now;
    TandemCoop.Notice(this.m_game, "HostWorld-JoinSaving");
    this.Hold(system, now);
    return true;
  }

  // No join after all (a leave, hosting): one waiting is forgotten; a save
  // asked is written all the same, a plain save of our own world.
  public func Drop() -> Void {
    if this.m_waiting {
      this.m_waiting = false;
      TandemNative.Log("host world: the join waiting for the save of our own world is dropped");
    } else if this.m_saving && !this.m_dropped {
      this.m_dropped = true;
      TandemNative.Log("host world: the join is dropped, the save of our own world goes on");
    }
  }

  private func Hold(system: ref<TandemSystem>, now: Float) -> Void {
    let locks = system.SaveLockReasons();
    let home = TandemWorldOverlay.HomeStep();
    // The player's wait is real time; the time since the load is the world's own.
    let waited = now - this.m_askedAt; // steps: a wait, not a frame's step
    let hold = TandemSaveRules.JoinHoldOf(waited, system.SinceAttach(), home, TandemWorldOverlay.RecordPending(), TandemProgress.LeaveStep() == 1, locks);
    if hold == 0 {
      if !this.m_waitSaid {
        this.m_waitSaid = true;
        TandemNative.Log(s"host world: the join waits to save our own world (save locks: \(system.SaveLockNames()); the way home: step \(home))");
      }
      return;
    }
    this.m_waiting = false;
    this.m_saving = true;
    if hold == 2 {
      // Never a save asked under a lock (the game's quick save key checks
      // them first, final-2.51.reds 350973): it may never be answered.
      TandemNative.Log(s"host world: our own world cannot be saved now (\(system.SaveLockNames()); asked \(RoundF(waited)) s ago): the join goes on without it");
      this.m_owedBefore = 0ul;
      this.m_result = -1;
      return;
    }
    this.m_askedAt = now;
    // The save says which session it is the home of (the stamp its record
    // takes): the record is given to this save whatever its V reads like.
    let story = TandemStorySystem.Get(this.m_game);
    if IsDefined(story) {
      this.m_owedBefore = story.RecordOwed();
      story.RecordStamps(TandemWorldOverlay.JoinStamp(), story.RecordTook());
    }
    TandemNative.Log("host world: saving our own world before the join");
    this.AskSave();
  }

  // The game's own quick save, its word to OnJoinSaved.
  protected func AskSave() -> Void {
    let handler = GameInstance.GetSystemRequestsHandler();
    if !this.m_listening {
      handler.RegisterToCallback(n"OnSavingComplete", this, n"OnJoinSaved");
      this.m_listening = true;
    }
    handler.QuickSave();
  }

  // game thread only: a system requests handler callback, as Saves.reds'
  // OnSavingComplete; it only records and hands the join to the tick.
  protected cb func OnJoinSaved(success: Bool, locks: array<gameSaveLock>) -> Bool {
    TandemNative.HookRan(n"HostWorld.TandemJoinSave.OnJoinSaved");
    if this.m_saving {
      this.m_result = success ? 1 : -1;
    }
    return false;
  }

  // On TandemSystem's tick, in a session or not. The save's word (none in
  // 30 s: as failed, the join goes on, our own world this session, said;
  // never a join waiting for ever): the join now.
  public func Tick(system: ref<TandemSystem>, now: Float) -> Void {
    if this.m_waiting {
      this.Hold(system, now);
    }
    if !this.m_saving {
      return;
    }
    if this.m_result == 0 && now - this.m_askedAt >= 30.0 {
      TandemNative.Log("host world: no word of the save of our own world in 30 s: as not saved");
      this.m_result = -1;
    }
    if this.m_result == 0 {
      return;
    }
    let success = this.m_result > 0;
    this.m_saving = false;
    this.m_result = 0;
    this.Answered(success && !this.m_dropped);
    if this.m_dropped {
      this.m_dropped = false;
      return;
    }
    system.JoinAfterSave(this.m_kind, this.m_target, success);
  }

  // The save's word came, or none was asked. Not `kept` (no such save, or no
  // session of it): nothing is owed its stamp.
  private func Answered(kept: Bool) -> Void {
    let asked = this.m_listening;
    this.Stop();
    if kept {
      return;
    }
    let story = TandemStorySystem.Get(this.m_game);
    if IsDefined(story) && asked {
      story.RecordStamps(this.m_owedBefore, story.RecordTook());
    }
    TandemWorldOverlay.JoinStampDrop();
  }

  public func Stop() -> Void {
    if this.m_listening {
      GameInstance.GetSystemRequestsHandler().UnregisterFromCallback(n"OnSavingComplete", this, n"OnJoinSaved");
      this.m_listening = false;
    }
  }
}
