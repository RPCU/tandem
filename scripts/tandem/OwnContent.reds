// A guest's own open-world content, done in its own world apart from the
// host while in a session, and made to stand at home (docs/architecture/
// quest-carryover.md, "A guest's own content at home"; core/owncontent.hpp;
// the user, 2026-12-06). With the host's world on, the trip home loads the
// join's save: an NCPD hustle or a gig our V finished itself is open again
// there, and would pay again.
// - In a session (a guest): an activity pin our own game completes while
//   our world leads (OpenWorld.reds' check, TandemStory.OwnWatch), a gig's
//   quest our journal sees succeed while we are apart (the journal hook's
//   queue), each noted in the ledger with the rewards our own world paid
//   for it (the reward hook's queue, matched by core's Tally). The ledger
//   reaches the V record, and home with it.
// - At home (out of a session, the world playing, after a load or the
//   trip home): each noted piece not yet standing is set the way the game
//   itself records it done: the facts its own phases set that the rest of
//   the game reads (a district's bugfixing and community phases, a fixer's
//   loop: the catalogue, core/src/own_catalog.inc), its journal quest
//   Succeeded (JournalManager), its pin CompletedPhase (the engine's own
//   setter, the system's saved state). A gig's graph position is not set
//   (no script call moves a quest phase): its own phases are refused by the
//   quest node hook from then on, in this world, at every load
//   (SendApart; at each attach Story.reds TellGigsApart; core
//   own::ApartGigs): its scene is not set again where it waits. An activity's scene can play again; the rewards our own world
//   paid for it are held back there (Holds, from the reward hook: read
//   only).
// Names checked against the 2.50 scripts (final.reds): QuestsSystem
// GetFactStr/SetFactStr (:46540), JournalManager GetEntryByString (:196683),
// GetEntryHash (:196695), ChangeEntryStateByHash (:196714), JournalEntry
// GetId (:196958); Codeware's MappinSystem.GetAllMappins.

public class TandemOwnContent {
  private let m_game: GameInstance;
  private let m_story: wref<TandemStorySystem>;
  // At home, this load: when the pass next looks, how many passes looked
  // for pins not found yet, whether nothing is left to do.
  private let m_next: Float;
  private let m_tries: Int32;
  private let m_settled: Bool;
  // Content made to stand in this load (when), and our own activities'
  // pins (where): the reward guard's.
  private let m_appliedKeys: array<Uint32>;
  private let m_appliedAt: array<Float>;
  private let m_pinKeys: array<Uint32>;
  private let m_pinAt: array<Vector4>;
  // The pass's scan of our map: point-of-interest pins by their journal
  // path hash.
  private let m_pins: array<ref<IMappin>>;
  private let m_markers: array<Uint32>;
  // The gigs done apart that stand here to tell the quest node hook again
  // (one more stands, the record's ledger came: the attach told the save's,
  // Story.reds TellGigsApart); a test's set holds instead.
  private let m_apartDue: Bool;
  private let m_apartTest: Bool;
  // A gig of our own under way here: the region is ours (HoldForGig). A
  // test's own (story own gig on) needs no quest of the journal.
  private let m_holding: Bool;
  private let m_gigTest: Bool;
  private let m_gigTestDone: Bool;
  // The people of the activities that stand here, still to be sent away in
  // this load (SendAway), and when they are next looked at.
  private let m_people: array<String>;
  private let m_peopleOf: array<String>; // whose they are, asked once a load
  private let m_peopleAt: Float;

  public func Start(game: GameInstance, story: ref<TandemStorySystem>) -> Void {
    this.m_game = game;
    this.m_story = story;
  }

  // The story's tick: at home (solo) the pass, a guest playing its watch.
  public func StoryTick(now: Float, solo: Bool, guest: Bool, apart: Bool) -> Void {
    if this.m_apartDue && !this.m_apartTest {
      this.SendApart();
    }
    if solo {
      this.Home(now);
      this.SendAway(now);
    } else if guest {
      this.Tick(now, apart);
    }
  }

  // ---- in a session (a guest) ----

  // The open world's check (OpenWorld.reds, before the mirror's steps,
  // while it still says which pins it set): our own completions.
  public func Watch(now: Float, ours: Bool, markers: array<Uint32>, phases: array<Int32>) -> Void {
    let done = TandemStory.OwnWatch(ours, markers, phases);
    for marker in done {
      let questDone = this.ActivityQuestDone(marker);
      TandemStory.OwnDone(marker, false, questDone, now);
      TandemNative.Log(s"own: activity \(marker) done by our own game apart from the host\(questDone ? ", its journal quest too" : "")");
    }
    if ArraySize(done) > 0 {
      this.m_story.PersistLedger();
    }
  }

  // The story's tick: our own gigs done (the journal hook's queue), our own
  // world's rewards matched to our content.
  public func Tick(now: Float, apart: Bool) -> Void {
    let changed = TandemStory.OwnJournalTake();
    let noted = 0;
    for hash in changed {
      if this.GigDone(hash, apart) {
        TandemStory.OwnDone(hash, true, true, now);
        TandemNative.Log(s"own: gig \(hash) done by our own game apart from the host");
        noted += 1;
      }
      this.NoteGigMoved(hash, apart, now);
    }
    this.HoldForGig(now);
    noted += TandemStory.OwnTick(now);
    if noted > 0 {
      this.m_story.PersistLedger();
    }
  }

  // The session is over: rewards still waiting for their content are
  // matched (or dropped), nothing more.
  public func Leave(now: Float) -> Void {
    if TandemStory.OwnTick(now + 11.0) > 0 {
      this.m_story.PersistLedger();
    }
    TandemStory.OwnClear();
    this.m_gigTest = false;
    this.Hold(false);
  }

  // An objective of a gig of ours done here (core own::GigHold), not one the
  // apart switch gave back as it was.
  private func NoteGigMoved(hash: Uint32, apart: Bool, now: Float) -> Void {
    let journal = this.m_story.JournalOf();
    let player = GetPlayer(this.m_game);
    if !IsDefined(journal) || !IsDefined(player) {
      return;
    }
    let entry = journal.GetEntry(hash);
    if !IsDefined(entry as JournalQuestObjective) || this.m_story.GivenBackDone(hash) {
      return;
    }
    let quest = this.m_story.QuestOf(entry);
    if IsDefined(quest) && TandemStory.OwnGigMoved(EnumInt(journal.GetQuestType(quest)), EnumInt(journal.GetEntryState(entry)), apart) {
      let at = player.GetWorldPosition();
      TandemStory.OwnGigAt(Cast<Uint32>(journal.GetEntryHash(quest)), at.X, at.Y, at.Z, now);
    }
  }

  // While it goes on, both players are told what becomes of it as the host
  // comes near (GigNotes.reds). A gig the host has done goes on beside it: our
  // game holds the region (regions.md §9). One the host has not done waits:
  // the host's own copy would start over ours as it walks in, and the host's
  // game, which saves, never holds a quest back.
  private func HoldForGig(now: Float) -> Void {
    let quest = TandemStory.OwnGigUnderWay();
    let player = GetPlayer(this.m_game);
    let notes = this.m_story.GigNotes();
    if quest == 0u || !IsDefined(player) {
      this.Hold(false);
      if IsDefined(notes) {
        notes.Ours(0u, false);
      }
      return;
    }
    let journal = this.m_story.JournalOf();
    let entry: wref<JournalEntry> = null;
    if IsDefined(journal) {
      entry = journal.GetEntry(quest);
    }
    // (Waiting beside the host, our journal shows the host's state of it.)
    let active = this.m_gigTest || !this.m_story.Apart() || IsDefined(entry) && Equals(journal.GetEntryState(entry), gameJournalEntryState.Active);
    let at = player.GetWorldPosition();
    let underWay = TandemStory.OwnGigHolds(at.X, at.Y, at.Z, active, this.m_story.HostSceneNear(), now);
    let goesOn = underWay && this.GoesOn(quest);
    this.Hold(goesOn);
    if IsDefined(notes) {
      notes.Ours(underWay ? quest : 0u, goesOn);
    }
  }

  private func GoesOn(questHash: Uint32) -> Bool {
    return this.m_gigTest ? this.m_gigTestDone : this.m_story.HostDid(questHash);
  }

  // Back after a lost line (Story.reds GuestJoin): the host let go of our hold
  // as the line went. Asked for again at the next tick, if the gig goes on.
  public func SayAgain() -> Void {
    this.m_holding = false;
  }

  private func Hold(on: Bool) -> Void {
    if NotEquals(on, this.m_holding) {
      this.m_holding = on;
      TandemRegions.Hold(on);
      TandemNative.Log(on ? "own: a gig of ours the host has done is under way here: the region is ours, the host who comes joins it" : "own: no such gig of ours here any more: the region is held no longer");
    }
  }

  // A journal change that is our own gig's quest succeeding apart (not one
  // the leave's or the apart switch's put-back gave back as it was).
  private func GigDone(hash: Uint32, apart: Bool) -> Bool {
    let journal = this.m_story.JournalOf();
    let entry: wref<JournalEntry> = null;
    if IsDefined(journal) {
      entry = journal.GetEntry(hash);
    }
    if !IsDefined(entry) || !IsDefined(entry as JournalQuest) || this.m_story.GivenBackDone(hash) {
      return false;
    }
    let kind: Int32 = EnumInt(journal.GetQuestType(entry));
    let state: Int32 = EnumInt(journal.GetEntryState(entry));
    return TandemStory.OwnGigDone(kind, state, apart);
  }

  // An activity with a journal quest of its own (the catalogue's): whether
  // our journal has it Succeeded now.
  private func ActivityQuestDone(marker: Uint32) -> Bool {
    let journal = this.m_story.JournalOf();
    let pin: wref<JournalEntry> = null;
    if IsDefined(journal) {
      pin = journal.GetEntry(marker);
    }
    let path = IsDefined(pin) ? TandemStory.OwnQuestPath(pin.GetId()) : "";
    let quest: wref<JournalEntry> = null;
    if StrLen(path) > 0 {
      quest = journal.GetEntryByString(path, "gameJournalQuest");
    }
    return IsDefined(quest) && Equals(journal.GetEntryState(quest), gameJournalEntryState.Succeeded);
  }

  // ---- at home ----

  // A ledger came (a load, the trip home): looked at again.
  public func Again() -> Void {
    ArrayClear(this.m_people);
    ArrayClear(this.m_peopleOf);
    this.m_settled = false;
    this.m_apartDue = true;
    this.m_tries = 0;
    this.m_next = 0.0;
  }

  // Out of a session, the world playing: every 5 s until each noted piece
  // stands and its pin is known (or 12 passes found no pin: a minute).
  public func Home(now: Float) -> Void {
    if this.m_settled || now < this.m_next {
      return;
    }
    this.m_next = now + 5.0;
    let keys = TandemStory.OwnKeys();
    if ArraySize(keys) == 0 || !IsDefined(this.m_story.JournalOf()) {
      this.m_settled = ArraySize(keys) == 0;
      return;
    }
    this.m_tries += 1;
    this.Scan(keys);
    let left = 0;
    for key in keys {
      if !this.Stand(key, now) {
        left += 1;
      } else {
        this.NotePeople(this.IdOf(key));
      }
    }
    this.m_settled = left == 0;
    ArrayClear(this.m_pins);
    ArrayClear(this.m_markers);
  }

  // One noted piece: true when it stands (or is left as it is for good).
  // What to do is core's (own::HomeStep): wait for its pin, leave it, or
  // make it stand now.
  private func Stand(key: Uint32, now: Float) -> Bool {
    let state = TandemStory.OwnStateOf(key);
    let gig = (state & 2) != 0;
    let id = this.IdOf(key);
    let mappin = this.PinOf(gig ? this.PinMarker(id) : key, key);
    let step = TandemStory.OwnHomeStep((state & 8) != 0, IsDefined(mappin), this.m_tries);
    if step != 2 {
      return step == 1;
    }
    let facts = this.SetFacts(id);
    let quest = this.SetQuest(gig ? key : this.QuestHash(id, (state & 4) != 0));
    let pin = this.SetPin(mappin, this.NameOf(id, key));
    TandemStory.OwnApplied(key);
    this.m_story.PersistLedger();
    if gig {
      this.m_apartDue = true;
    }
    if facts > 0 || quest || pin {
      ArrayPush(this.m_appliedKeys, key);
      ArrayPush(this.m_appliedAt, now);
    }
    TandemNative.Log(s"own: \(gig ? "gig" : "activity") \(this.NameOf(id, key)) stands at home: \(facts) fact(s) set, quest set done \(quest), pin set done \(pin) (on our map \(IsDefined(mappin)))");
    if !TandemStory.OwnKnown(id) {
      TandemDegraded.Fallback("own content partly done", s"\(this.NameOf(id, key)): not in the catalogue, its pin only");
    }
    return true;
  }

  // ---- an activity's people (core own::PeopleOf) ----

  // Its phase had them out before our V came by, in the save too: the fight
  // stood there again at home, though its pin says done.
  private func NotePeople(id: String) -> Void {
    if ArrayContains(this.m_peopleOf, id) {
      return;
    }
    ArrayPush(this.m_peopleOf, id);
    let people = TandemStory.OwnPeople(id);
    for ref in people {
      if !ArrayContains(this.m_people, ref) {
        ArrayPush(this.m_people, ref);
      }
    }
    if ArraySize(people) > 0 {
      TandemNative.Log(s"own: the people of activity \(id): \(ArraySize(people)) community(ies) and spawner(s) to be away");
    }
  }

  // Every 5 s until each is seen to: sent away the game's own way, as their
  // phase does at its end. Never while one of them is in our world (a
  // community switched with its people out crashed the game, HostWorld.reds
  // EntryLive): once they have streamed out.
  private func SendAway(now: Float) -> Void {
    if ArraySize(this.m_people) == 0 || now < this.m_peopleAt {
      return;
    }
    this.m_peopleAt = now + 5.0;
    let world = GameInstance.GetWorldStateSystem();
    if !IsDefined(world) || !world.IsReady() {
      return;
    }
    let sent = 0;
    let i = ArraySize(this.m_people) - 1;
    while i >= 0 {
      let state = this.PeopleState(world, this.m_people[i]);
      if state == 2 {
        this.Dismiss(world, this.m_people[i]);
        sent += 1;
      }
      if state >= 1 {
        ArrayErase(this.m_people, i);
      } else {
        TandemNative.LogDebug(s"own: people not sent away yet: \(this.PeopleWhy(world, this.m_people[i]))");
      }
      i -= 1;
    }
    if sent > 0 || ArraySize(this.m_people) == 0 {
      TandemNative.Log(s"own: \(sent) community(ies) and spawner(s) of activities done in co-op sent away, \(ArraySize(this.m_people)) still to see to");
    }
  }

  // 0 not to be told yet (not in our world's record, or its people are out),
  // 1 away already, 2 to be sent away.
  private func PeopleState(world: ref<WorldStateSystem>, people: String) -> Int32 {
    let ref = CreateNodeRef(StrAfterFirst(people, " "));
    if this.IsSpawner(world, people) {
      let spawner = world.GetPopulationSpawner(ref);
      if !IsDefined(spawner) {
        return 0;
      }
      if !spawner.IsActive() {
        return 1;
      }
      let out = this.SpawnerOut(spawner);
      return ArraySize(out) > 0 ? 0 : 2;
    }
    let community = world.GetCommunity(ref);
    if !IsDefined(community) {
      return 0;
    }
    if this.EntriesActive(community) == 0 {
      return 1;
    }
    return TandemHostWorld.PeopleOut(community) ? 0 : 2;
  }

  // A phase may switch a spawner by a community's node (ma_cct_dtn_02's car):
  // what the world has no community of is looked for as a spawner.
  private func IsSpawner(world: ref<WorldStateSystem>, people: String) -> Bool {
    return StrBeginsWith(people, "s ") || !IsDefined(world.GetCommunity(CreateNodeRef(StrAfterFirst(people, " "))));
  }

  private func EntriesActive(community: ref<CommunityWrapper>) -> Int32 {
    let active = 0;
    let entries = community.GetEntries();
    for entry in entries {
      if IsDefined(entry) && entry.IsActive() {
        active += 1;
      }
    }
    return active;
  }

  private func SpawnerOut(spawner: ref<PopulationSpawnerWrapper>) -> array<EntityID> {
    let out = spawner.GetActiveEntityIDs();
    this.AddIds(out, spawner.GetSpawnedEntityIDs());
    this.AddIds(out, spawner.GetRestoredEntityIDs());
    this.AddIds(out, spawner.GetReservedEntityIDs());
    return out;
  }

  private func AddIds(out ids: array<EntityID>, more: array<EntityID>) -> Void {
    for id in more {
      if !ArrayContains(ids, id) {
        ArrayPush(ids, id);
      }
    }
  }

  // How they stand, in words: on or off, how many are out by each list of
  // the engine's (a person may be in several), how many of those stand as
  // bodies and how far the nearest is from our V.
  private func PeopleWhy(world: ref<WorldStateSystem>, people: String) -> String {
    let ref = CreateNodeRef(StrAfterFirst(people, " "));
    let ids: array<EntityID>;
    if this.IsSpawner(world, people) {
      let spawner = world.GetPopulationSpawner(ref);
      if !IsDefined(spawner) {
        return s"not in our world's record: \(people)";
      }
      ids = this.SpawnerOut(spawner);
      return s"\(spawner.IsActive() ? "on" : "off"), \(this.BodiesOf(ids)): \(people)";
    }
    let community = world.GetCommunity(ref);
    let entries = community.GetEntries();
    let lists = [0, 0, 0, 0];
    ids = community.GetActiveEntityIDs();
    let active = ArraySize(ids);
    for entry in entries {
      if IsDefined(entry) {
        let spawned = entry.GetSpawnedEntityIDs();
        let spawning = entry.GetSpawningEntityIDs();
        let restored = entry.GetRestoredEntityIDs();
        let reserved = entry.GetReservedEntityIDs();
        lists[0] += ArraySize(spawned);
        lists[1] += ArraySize(spawning);
        lists[2] += ArraySize(restored);
        lists[3] += ArraySize(reserved);
        this.AddIds(ids, spawned);
        this.AddIds(ids, spawning);
        this.AddIds(ids, restored);
        this.AddIds(ids, reserved);
      }
    }
    return s"\(this.EntriesActive(community)) of \(ArraySize(entries)) entries on, \(this.BodiesOf(ids)) (active \(active), spawned \(lists[0]), spawning \(lists[1]), restored \(lists[2]), reserved \(lists[3])): \(people)";
  }

  private func BodiesOf(ids: array<EntityID>) -> String {
    let bodies = 0;
    let nearest = -1.0;
    let player = GetPlayer(this.m_game);
    for id in ids {
      let body = GameInstance.FindEntityByID(this.m_game, id);
      if IsDefined(body) && IsDefined(player) {
        bodies += 1;
        let distance = Vector4.Distance(body.GetWorldPosition(), player.GetWorldPosition());
        if nearest < 0.0 || distance < nearest {
          nearest = distance;
        }
      }
    }
    return s"\(ArraySize(ids)) out, \(bodies) as bodies\(bodies > 0 ? s", the nearest \(nearest) m off" : "")";
  }

  private func Dismiss(world: ref<WorldStateSystem>, people: String) -> Void {
    let ref = CreateNodeRef(StrAfterFirst(people, " "));
    if this.IsSpawner(world, people) {
      world.DeactivatePopulationSpawner(ref);
    } else {
      world.DeactivateCommunity(ref);
    }
  }

  // The gigs done apart that stand in this world (the ledger's: made to
  // stand here), by their journal id, to the quest node hook: their own
  // phases never run here again (TandemStory.OwnGigsApart, which says what
  // it cannot). Once the journal answers.
  private func SendApart() -> Void {
    if !IsDefined(this.m_story.JournalOf()) {
      return;
    }
    let ids: array<String>;
    let keys = TandemStory.OwnKeys();
    for key in keys {
      let state = TandemStory.OwnStateOf(key);
      let id = (state & 10) == 10 ? this.IdOf(key) : "";
      if StrLen(id) > 0 {
        ArrayPush(ids, id);
      }
    }
    let refused = TandemStory.OwnGigsApart(ids);
    this.m_apartDue = false;
    if ArraySize(ids) > 0 {
      TandemNative.Log(s"own: \(ArraySize(ids)) gig(s) done apart stand here: \(refused) with their quest phases refused");
    }
  }

  // The journal id of a noted piece's entry (its pin's, a gig's quest's;
  // "" not in our game).
  private func IdOf(key: Uint32) -> String {
    let journal = this.m_story.JournalOf();
    let entry: wref<JournalEntry> = null;
    if IsDefined(journal) {
      entry = journal.GetEntry(key);
    }
    return IsDefined(entry) ? entry.GetId() : "";
  }

  private func NameOf(id: String, key: Uint32) -> String {
    return StrLen(id) > 0 ? id : s"\(key)";
  }

  // Its pin on the pass's scan (null: not on our map), its place kept for
  // the reward guard.
  private func PinOf(marker: Uint32, key: Uint32) -> ref<IMappin> {
    let i = ArrayFindFirst(this.m_markers, marker);
    let mappin: ref<IMappin> = i >= 0 ? this.m_pins[i] : null;
    if IsDefined(mappin) && !ArrayContains(this.m_pinKeys, key) {
      ArrayPush(this.m_pinKeys, key);
      ArrayPush(this.m_pinAt, mappin.GetWorldPosition());
    }
    return mappin;
  }

  // Its facts (the catalogue's), each at 1 at least: the value its own
  // phase adds once. Answers how many were set.
  private func SetFacts(id: String) -> Int32 {
    let quests = GameInstance.GetQuestsSystem(this.m_game);
    let set = 0;
    for fact in TandemStory.OwnFacts(id) {
      if quests.GetFactStr(fact) < 1 {
        quests.SetFactStr(fact, 1);
        set += 1;
      }
    }
    return set;
  }

  // An activity's own journal quest (the catalogue's), when it was done in
  // the session (0: none).
  private func QuestHash(id: String, done: Bool) -> Uint32 {
    let path = done ? TandemStory.OwnQuestPath(id) : "";
    let journal = this.m_story.JournalOf();
    let quest: wref<JournalEntry> = null;
    if StrLen(path) > 0 {
      quest = journal.GetEntryByString(path, "gameJournalQuest");
    }
    return IsDefined(quest) ? Cast<Uint32>(journal.GetEntryHash(quest)) : 0u;
  }

  // The journal quest Succeeded, as its own phase leaves it: true when set.
  private func SetQuest(hash: Uint32) -> Bool {
    let journal = this.m_story.JournalOf();
    let quest: wref<JournalEntry> = null;
    if hash != 0u {
      quest = journal.GetEntry(hash);
    }
    if !IsDefined(quest) || Equals(journal.GetEntryState(quest), gameJournalEntryState.Succeeded) {
      return false;
    }
    journal.ChangeEntryStateByHash(hash, gameJournalEntryState.Succeeded, JournalNotifyOption.DoNotNotify);
    return true;
  }

  // Its pin done, the engine's way, read back: true when set. One that
  // would not take is the fallback.
  private func SetPin(mappin: ref<IMappin>, name: String) -> Bool {
    if !IsDefined(mappin) || EnumInt(mappin.GetPhase()) == 0 {
      return false;
    }
    if TandemStory.SetPoiPhase(mappin, 0) && EnumInt(mappin.GetPhase()) == 0 {
      return true;
    }
    TandemDegraded.Fallback("own content partly done", s"\(name): its pin would not take done");
    return false;
  }

  // A gig's pin: its journal hash, by the catalogue's path (0: none).
  private func PinMarker(id: String) -> Uint32 {
    let path = TandemStory.OwnPinPath(id);
    let journal = this.m_story.JournalOf();
    let pin: wref<JournalEntry> = null;
    if StrLen(path) > 0 {
      pin = journal.GetEntryByString(path, "gameJournalPointOfInterestMappin");
    }
    return IsDefined(pin) ? Cast<Uint32>(journal.GetEntryHash(pin)) : 0u;
  }

  // Our map's point-of-interest pins, once a pass, when a piece still has
  // its pin to find.
  private func Scan(keys: array<Uint32>) -> Void {
    ArrayClear(this.m_pins);
    ArrayClear(this.m_markers);
    let system = GameInstance.GetMappinSystem(this.m_game);
    if !IsDefined(system) {
      return;
    }
    let all = system.GetAllMappins();
    for mappin in all {
      let poi = mappin as PointOfInterestMappin;
      let marker = IsDefined(poi) ? poi.GetJournalPathHash() : 0u;
      if marker != 0u && !ArrayContains(this.m_markers, marker) {
        ArrayPush(this.m_pins, mappin);
        ArrayPush(this.m_markers, marker);
      }
    }
  }

  // ---- tests (tools/game.sh cmd story own …; scenario own-hustle-home) ----

  // `story own`: the ledger's own content. `story own finish MARKER`: that
  // activity finished as its own phase finishes it (its pin done the
  // engine's way, its facts, a reward), for the watch's next check to see
  // as ours. `story own reward`: the test's reward again (the guard).
  // `story own apart all`: every gig of the catalogue told to the hook as
  // done apart (own-gig-home); `story own apart off`: the ledger's again.
  // `story own people`: how the people of the activities that stand here are.
  // script logic: a test command's dispatch, no rule.
  public func Command(what: String) -> Void {
    if Equals(what, " apart all") {
      this.m_apartTest = true;
      let all = TandemStory.OwnGigIds();
      TandemNative.Log(s"own: test: \(TandemStory.OwnGigsApart(all)) of \(ArraySize(all)) gig(s) told as done apart");
    } else if Equals(what, " apart off") {
      this.m_apartTest = false;
      this.m_apartDue = true;
      TandemNative.Log("own: test: the ledger's gigs done apart again");
    } else if StrBeginsWith(what, " finish ") {
      this.Finish(Cast<Uint32>(StringToUint64(StrAfterFirst(what, " finish "))));
    } else if Equals(what, " gig on") || Equals(what, " gig theirs") || Equals(what, " gig off") {
      // (on: one the host has not done; theirs: one it has)
      let at = GetPlayer(this.m_game).GetWorldPosition();
      this.m_gigTest = !Equals(what, " gig off");
      this.m_gigTestDone = Equals(what, " gig theirs");
      TandemStory.OwnGigAt(1u, at.X, at.Y, at.Z, EngineTime.ToFloat(GameInstance.GetSimTime(this.m_game)));
      TandemNative.Log(s"own: test: a gig of ours \(this.m_gigTest ? "under way" : "over") here");
    } else if Equals(what, " people") {
      this.SayPeople();
    } else if Equals(what, " reward") {
      this.GiveTestReward();
      TandemNative.Log("own: test: the test's reward given again");
    } else {
      let keys = TandemStory.OwnKeys();
      for key in keys {
        let state = TandemStory.OwnStateOf(key);
        TandemNative.Log(s"own: \(key) \(this.NameOf(this.IdOf(key), key)) gig \((state & 2) != 0) quest done \((state & 4) != 0) stands at home \((state & 8) != 0)");
      }
      TandemNative.Log(s"own: \(ArraySize(keys)) piece(s) of our own content in the ledger; \(TandemStory.OwnGigsReport())");
    }
  }

  private func SayPeople() -> Void {
    let world = GameInstance.GetWorldStateSystem();
    if !IsDefined(world) || !world.IsReady() {
      return;
    }
    for id in this.m_peopleOf {
      let people = TandemStory.OwnPeople(id);
      for ref in people {
        TandemNative.Log(s"own: people of \(id): \(this.PeopleWhy(world, ref))");
      }
    }
    TandemNative.Log("own: people: said");
  }

  private func Finish(marker: Uint32) -> Void {
    let keys: array<Uint32>;
    ArrayPush(keys, marker);
    this.Scan(keys);
    let mappin = this.PinOf(marker, marker);
    let id = this.IdOf(marker);
    let took = IsDefined(mappin) && TandemStory.SetPoiPhase(mappin, 0) && EnumInt(mappin.GetPhase()) == 0;
    let facts = this.SetFacts(id);
    this.GiveTestReward();
    let names = "";
    for fact in TandemStory.OwnFacts(id) {
      names += StrLen(names) > 0 ? s"|\(fact)" : fact;
    }
    TandemNative.Log(s"own: test: activity \(marker) (\(this.NameOf(id, marker))) finished: pin \(took), \(facts) fact(s) set, facts \(StrLen(names) > 0 ? names : "none")");
    ArrayClear(this.m_pins);
    ArrayClear(this.m_markers);
  }

  // The test's reward, the way a quest's questGiveReward node gives one: a
  // RewardEvent on our V (PlayerPuppet.OnRewardEvent, which our reward hook
  // wraps, then pays it with RPGManager.GiveReward). RPGManager.GiveReward
  // alone pays without that event: the hook never heard of it, and no
  // reward was matched to our own content (own-hustle-home, 2026-12-06
  // 21:54).
  private func GiveTestReward() -> Void {
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    let evt = new RewardEvent();
    evt.rewardName = t"QuestRewards.MinigameMoney";
    player.QueueEvent(evt);
  }

  // The reward hook (read only): a reward our own world paid in a session
  // for a piece made to stand here is not paid again a moment after it was
  // (the game's own loops answering its facts) or at its pin (its scene
  // played again). core own::HomeHolds.
  public func Holds(reward: TweakDBID, now: Float) -> Bool {
    let keys = TandemStory.OwnPaidFor(reward);
    if ArraySize(keys) == 0 {
      return false;
    }
    let player = GetPlayer(this.m_game);
    for key in keys {
      let i = ArrayFindFirst(this.m_appliedKeys, key);
      let since = i >= 0 ? now - this.m_appliedAt[i] : -1.0;
      let j = ArrayFindFirst(this.m_pinKeys, key);
      let distance = j >= 0 && IsDefined(player) ? Vector4.Distance(player.GetWorldPosition(), this.m_pinAt[j]) : -1.0;
      if TandemStory.OwnHomeHolds(since, distance) {
        TandemNative.Log(s"own: reward \(TandemNames.Of(reward)) of our own content \(key), paid in co-op already: not paid again");
        return true;
      }
    }
    return false;
  }
}
