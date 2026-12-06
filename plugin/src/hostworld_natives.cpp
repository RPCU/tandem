// The host's world on a guest and the trip home (docs/architecture/story.md,
// "The host's world"; progression.md, "The trip home"; tandem/hostworld.hpp,
// tandem/vrecord.hpp, progress::Home): `TandemWorldOverlay` static functions,
// declared on the script side in scripts/tandem/HostWorldNatives.reds: keep
// the two in sync (tools/check-natives.py reads every pair). Game thread
// only (HostWorld.reds and VRecord.reds, on the story's tick).

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "engine/quests.hpp"
#include "engine/worldstate.hpp"
#include "log.hpp"
#include "runtime.hpp"
#include "story.hpp"

#include "tandem/hostworld.hpp"
#include "tandem/progress.hpp"
#include "tandem/vrecord.hpp"

#include <RedLib.hpp>

#include <algorithm>
#include <chrono>
#include <cstdint>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <sstream>
#include <string>
#include <system_error>
#include <utility>
#include <vector>

namespace tandem::plugin {
namespace {
Red::CString Text(std::string_view text) { return Red::CString(std::string(text).c_str()); }

bool InRange(std::int32_t index, std::size_t size) {
  return index >= 0 && static_cast<std::size_t>(index) < size;
}

// 0 the record's baseline, 1 the V now, 2 the V as loaded, 3 the V as it
// stands on the trip home (each round of the items' restore).
vrecord::Snapshot *SnapshotOf(std::int32_t which) {
  auto &story = Story::Get();
  switch (which) {
  case 0:
    return &story.VRecord().baseline;
  case 1:
    return &story.VRecord().now;
  case 2:
    return &story.VLoaded();
  case 3:
    return &story.VActual();
  default:
    return nullptr;
  }
}

std::uint64_t IdOf(Red::TweakDBID id) { return id.value; }

// -1 never set by a quest, 0 hidden, 1 shown.
std::int32_t ShownOf(const std::vector<hostworld::Shown> &states, std::int32_t index) {
  return InRange(index, states.size()) ? static_cast<std::int32_t>(states[index]) : -1;
}
hostworld::Shown ShownFrom(std::int32_t value) {
  return value < 0    ? hostworld::Shown::Unset
         : value == 0 ? hostworld::Shown::Hidden
                      : hostworld::Shown::Shown;
}
// What to set: -1 leave it, 0 hide, 1 show.
std::int32_t WantOf(std::optional<bool> want) { return want ? (*want ? 1 : 0) : -1; }

// The `index`th entry of a fix's list, or nothing.
template <class List> const typename List::value_type *At(const List &list, std::int32_t index) {
  return InRange(index, list.size()) ? &*std::next(list.begin(), index) : nullptr;
}

// A development list of the fix: 0 XP, 1 perks, 2 attributes, 3 points.
const std::map<std::string, std::int32_t> *DevList(std::int32_t list) {
  auto &fix = Story::Get().VFix();
  switch (list) {
  case 0:
    return &fix.xp;
  case 1:
    return &fix.perks;
  case 2:
    return &fix.attributes;
  case 3:
    return &fix.points;
  default:
    return nullptr;
  }
}

// The names of the record files beside tandem.ini (vrecord::StampOf).
std::vector<std::string> RecordFiles() {
  std::vector<std::string> files;
  std::error_code ec;
  for (const auto &entry :
       std::filesystem::directory_iterator(Runtime::Get().config.vrecordDir, ec)) {
    auto name = entry.path().filename().string();
    if (entry.is_regular_file(ec) && vrecord::StampOf(name))
      files.push_back(std::move(name));
  }
  return files;
}
} // namespace

// The record written by the leave's Home mode before our save is loaded (or
// the game exits): progress_natives.cpp LeaveTick.
bool WriteVRecordFile();

struct TandemWorldOverlay : Red::IScriptable {
  // ---- the catalogue ----
  static std::int32_t FactCount() { return static_cast<std::int32_t>(hostworld::Facts().size()); }
  static Red::CString FactName(std::int32_t index) {
    return InRange(index, hostworld::Facts().size()) ? Text(hostworld::Facts()[index]) : Text("");
  }
  static std::int32_t EntryCount() {
    return static_cast<std::int32_t>(hostworld::Entries().size());
  }
  // The community's node ref (for CreateNodeRef) and the entry ("": the
  // whole community).
  static Red::CString EntryRef(std::int32_t index) {
    return InRange(index, hostworld::Entries().size()) ? Text(hostworld::Entries()[index].ref)
                                                       : Text("");
  }
  static Red::CString EntryName(std::int32_t index) {
    if (!InRange(index, hostworld::Entries().size()))
      return Text("");
    const auto entry = hostworld::Entries()[index].entry;
    return Text(entry == "None" ? std::string_view{} : entry);
  }
  // tandem.ini host_world.
  static bool Enabled() { return Runtime::Get().config.hostWorld; }
  // tandem.ini host_entries (off: the host's facts alone).
  static bool EntriesOn() { return Runtime::Get().config.hostEntries; }
  // tandem.ini saves (off: a test game, which never saves).
  static bool SavesOn() { return Runtime::Get().config.saves; }

  // ---- host ----
  static void HostFact(std::int32_t index, std::int32_t value) {
    if (InRange(index, hostworld::Facts().size()))
      Story::Get().HostReader().Fact(static_cast<std::uint16_t>(index), value);
  }
  // `phase`: the one phase the entry names now ("": none, or several).
  static void HostEntry(std::int32_t index, bool active, Red::CString phase) {
    if (InRange(index, hostworld::Entries().size()))
      Story::Get().HostReader().Entry(static_cast<std::uint16_t>(index), active, phase.c_str());
  }
  // Our world's state, sent when it changed or when `first` (once a
  // session); answers how many active entries it holds.
  static std::int32_t HostSend(bool first) {
    auto &story = Story::Get();
    auto &reader = story.HostReader();
    if (first || reader.Changed()) {
      auto world = reader.Take();
      log::Info("host world: our world's {} facts set, {} story entries active, said to the guests",
                world.facts.size(), world.entries.size());
      story.Send(std::move(world));
    }
    return static_cast<std::int32_t>(reader.ActiveEntries());
  }

  // ---- guest ----
  // The host's word was heard, of our catalogue.
  static bool Heard() { return Story::Get().HostOverlay().Heard(); }
  static bool Usable() { return Story::Get().HostOverlay().Usable(); }
  // The value to set (`ours` when nothing is to be done).
  static std::int32_t WantFact(std::int32_t index, std::int32_t ours) {
    if (!InRange(index, hostworld::Facts().size()))
      return ours;
    return Story::Get()
        .HostOverlay()
        .WantFact(static_cast<std::uint16_t>(index), ours)
        .value_or(ours);
  }
  // 0 nothing, 1 activate, 2 deactivate.
  static std::int32_t WantEntry(std::int32_t index, bool ours) {
    if (!InRange(index, hostworld::Entries().size()))
      return 0;
    return static_cast<std::int32_t>(
        Story::Get().HostOverlay().WantEntry(static_cast<std::uint16_t>(index), ours));
  }
  static Red::CString WantPhase(std::int32_t index) {
    if (!InRange(index, hostworld::Entries().size()))
      return Text("");
    return Text(Story::Get().HostOverlay().WantPhase(static_cast<std::uint16_t>(index)));
  }
  // Our own world's value at its first read (-2147483648: never read).
  static std::int32_t BeforeFact(std::int32_t index) {
    if (!InRange(index, hostworld::Facts().size()))
      return INT32_MIN;
    return Story::Get()
        .HostOverlay()
        .BeforeFact(static_cast<std::uint16_t>(index))
        .value_or(INT32_MIN);
  }
  // -1 never read, 0 inactive, 1 active.
  static std::int32_t BeforeEntry(std::int32_t index) {
    if (!InRange(index, hostworld::Entries().size()))
      return -1;
    const auto before = Story::Get().HostOverlay().BeforeEntry(static_cast<std::uint16_t>(index));
    return before ? (*before ? 1 : 0) : -1;
  }
  static std::int32_t FactsChanged() {
    return static_cast<std::int32_t>(Story::Get().HostOverlay().FactsChanged());
  }
  static std::int32_t EntriesChanged() {
    return static_cast<std::int32_t>(Story::Get().HostOverlay().EntriesChanged());
  }
  // The session is over: no overlay any more, and the host's word on its
  // nodes is said afresh to the next session.
  static void OverlayEnd() {
    Story::Get().HostOverlay().Reset();
    Story::Get().NodesSent().reset();
  }

  // ---- world nodes and prefab variants (HostWorldNodes) ----
  static std::int32_t NodeCount() { return static_cast<std::int32_t>(hostworld::Nodes().size()); }
  static Red::CString NodeRef(std::int32_t index) {
    return InRange(index, hostworld::Nodes().size()) ? Text(hostworld::Nodes()[index]) : Text("");
  }
  static std::int32_t PrefabCount() {
    return static_cast<std::int32_t>(hostworld::Prefabs().size());
  }
  static Red::CString PrefabRef(std::int32_t index) {
    return InRange(index, hostworld::Prefabs().size()) ? Text(hostworld::Prefabs()[index])
                                                       : Text("");
  }
  static std::int32_t VariantCount() {
    return static_cast<std::int32_t>(hostworld::Variants().size());
  }
  // The variant's prefab (its index in the prefabs), -1: none.
  static std::int32_t VariantPrefab(std::int32_t index) {
    return InRange(index, hostworld::Variants().size()) ? hostworld::Variants()[index].prefab : -1;
  }
  // "None": the prefab's own visibility.
  static Red::CString VariantName(std::int32_t index) {
    return InRange(index, hostworld::Variants().size()) ? Text(hostworld::Variants()[index].name)
                                                        : Text("");
  }
  // The catalogue's refs as our game resolves them (0: nothing here).
  static void NodeKey(std::int32_t index, std::uint64_t hash) {
    if (InRange(index, hostworld::Nodes().size()))
      Story::Get().WorldKeys().Node(static_cast<std::uint16_t>(index), hash);
  }
  static void PrefabKey(std::int32_t index, std::uint64_t hash) {
    if (InRange(index, hostworld::Prefabs().size()))
      Story::Get().WorldKeys().Prefab(static_cast<std::uint16_t>(index), hash);
  }
  static std::int32_t KeysResolved() {
    return static_cast<std::int32_t>(Story::Get().WorldKeys().Resolved());
  }
  static bool NodeResolved(std::int32_t index) {
    return InRange(index, hostworld::Nodes().size()) &&
           Story::Get().WorldKeys().NodeHash(static_cast<std::uint16_t>(index)) != 0;
  }
  static bool VariantResolved(std::int32_t index) {
    return InRange(index, hostworld::Variants().size()) &&
           Story::Get().WorldKeys().PrefabHash(hostworld::Variants()[index].prefab) != 0;
  }
  // Our world's state now (questWorldStateSystem), by catalogue index.
  // False: unavailable (the feature is off) or not read this time.
  static bool StateRead() {
    auto &story = Story::Get();
    hostworld::WorldState state;
    if (!engine::ReadWorldState(state))
      return false;
    story.NodesNow() = story.WorldKeys().NodesOf(state);
    story.VariantsNow() = story.WorldKeys().VariantsOf(state);
    return true;
  }
  // -1 never set by a quest, 0 hidden, 1 shown (as last read).
  static std::int32_t NodeNow(std::int32_t index) {
    return ShownOf(Story::Get().NodesNow(), index);
  }
  static std::int32_t VariantNow(std::int32_t index) {
    return ShownOf(Story::Get().VariantsNow(), index);
  }
  // Host: our world's nodes and variants as last read, said when they
  // changed or when `first`; answers how many are set.
  static std::int32_t HostNodesSend(bool first) {
    auto &story = Story::Get();
    auto message = hostworld::NodesMessage(story.NodesNow(), story.VariantsNow());
    const auto count = static_cast<std::int32_t>(message.nodes.size() + message.variants.size());
    if (first || !story.NodesSent() || *story.NodesSent() != message) {
      log::Info("host world: our world's {} world nodes and {} prefab variants set by our story, "
                "said to the guests",
                message.nodes.size(), message.variants.size());
      story.NodesSent() = message;
      story.Send(std::move(message));
    }
    return count;
  }
  // Guest: the host's word on them heard, of our catalogue.
  static bool NodesUsable() { return Story::Get().HostOverlay().NodesUsable(); }
  // What to set on one whose state here is `ours` (-1/0/1): -1 leave it,
  // 0 hide, 1 show.
  static std::int32_t WantNode(std::int32_t index, std::int32_t ours) {
    if (!InRange(index, hostworld::Nodes().size()))
      return -1;
    return WantOf(
        Story::Get().HostOverlay().WantNode(static_cast<std::uint16_t>(index), ShownFrom(ours)));
  }
  static std::int32_t WantVariant(std::int32_t index, std::int32_t ours) {
    if (!InRange(index, hostworld::Variants().size()))
      return -1;
    return WantOf(
        Story::Get().HostOverlay().WantVariant(static_cast<std::uint16_t>(index), ShownFrom(ours)));
  }
  // Nodes and variants our story set that the host's never did.
  static std::int32_t OursOnly() {
    return static_cast<std::int32_t>(Story::Get().HostOverlay().OursOnly());
  }
  // Codeware's ToggleNode and ToggleVariant between TogglePass(true) and
  // (false): their quest node runs through our quest freeze (quests.hpp).
  static bool TogglePass(bool on) { return engine::PassWorldToggles(on); }
  static std::int32_t TogglesPassed() {
    return static_cast<std::int32_t>(
        std::min<std::uint64_t>(engine::WorldTogglesPassed(), INT32_MAX));
  }
  static Red::CString StateReport() { return Text(engine::WorldStateReport()); }

  // ---- the trip home's ends (progress::Home) ----
  // Returns a progress::HomeAction: 0 none, 1 join save, 2 overlay, 3 no
  // overlay, 4 give, 5 save, 6 applied, 7 held, 8 save failed.
  static std::int32_t HomeTick(float now, bool session, bool loadedForJoin, bool playing,
                               bool blocked, std::int32_t saved, bool given) {
    auto &story = Story::Get();
    auto &home = story.Home();
    const auto before = home.Step();
    const auto action =
        home.Tick({.now = now,
                   .session = session,
                   .loadedForJoin = loadedForJoin,
                   .pending = vrecord::Waiting(story.VShelf()) > 0,
                   .matches = vrecord::Pick(story.VShelf(), story.VLoaded()).has_value(),
                   .playing = playing,
                   .blocked = blocked,
                   .saved = static_cast<std::int8_t>(std::clamp(saved, -1, 1)),
                   .given = given});
    if (action == progress::HomeAction::Overlay)
      story.HostWorldUsed() = true;
    // The loaded V's own record in hand for the giving (Give reads it).
    if (action == progress::HomeAction::Give) {
      if (const auto pick = vrecord::Pick(story.VShelf(), story.VLoaded())) {
        const auto &shelved = story.VShelf()[*pick];
        story.VRecord() = shelved.record;
        story.VRecordFile() = shelved.file;
        log::Info("home: the loaded V's record is {} ({} other(s) wait)", shelved.file,
                  vrecord::Waiting(story.VShelf(), shelved.file));
      }
    }
    if (home.Step() != before)
      log::Info("home: {} -> {}", progress::NameOf(before), progress::NameOf(home.Step()));
    return static_cast<std::int32_t>(action);
  }
  // A world was loaded: the host's world is gone with the old one.
  static void HomeLoaded(float now) {
    auto &story = Story::Get();
    story.Home().Loaded(now);
    story.HostWorldUsed() = false;
    story.HostOverlay().Reset();
  }
  static bool Overlay() { return Story::Get().Home().Overlay(); }
  static std::int32_t HomeStep() { return static_cast<std::int32_t>(Story::Get().Home().Step()); }
  // The leave is the trip home (Leave's Home mode): the host's world applied.
  static bool TripHome() { return Story::Get().HostWorldUsed(); }

  // ---- the V's record (tandem/vrecord.hpp) ----
  // `which`: 0 the baseline, 1 the V now, 2 the V as loaded, 3 the V on
  // the trip home. The V now keeps its items' own state: it is read a few
  // items a tick (SnapItemData), never cleared whole.
  static void SnapClear(std::int32_t which) {
    if (auto *s = SnapshotOf(which)) {
      auto data = which == 1 ? std::move(s->data) : decltype(s->data){};
      *s = {};
      s->data = std::move(data);
    }
  }
  // A unique item's own state, read again: its stats (in the order to set
  // them back) and parts follow.
  static void SnapItemData(std::int32_t which, Red::TweakDBID record, std::uint32_t seed) {
    if (auto *s = SnapshotOf(which))
      s->data[{IdOf(record), seed}] = {};
  }
  static void SnapItemStat(std::int32_t which, Red::TweakDBID record, std::uint32_t seed,
                           std::int32_t stat, float value) {
    if (auto *s = SnapshotOf(which))
      s->data[{IdOf(record), seed}].stats.emplace_back(stat, value);
  }
  static void SnapItemPart(std::int32_t which, Red::TweakDBID record, std::uint32_t seed,
                           Red::TweakDBID slot, Red::TweakDBID part, std::uint32_t partSeed) {
    if (auto *s = SnapshotOf(which))
      s->data[{IdOf(record), seed}].parts[IdOf(slot)] = {IdOf(part), partSeed};
  }
  // Unspent development points of a type (gamedataDevelopmentPointType).
  static void SnapPoints(std::int32_t which, Red::CString type, std::int32_t unspent) {
    if (auto *s = SnapshotOf(which))
      s->points[type.c_str()] = unspent;
  }
  static void SnapRecipe(std::int32_t which, Red::TweakDBID recipe) {
    if (auto *s = SnapshotOf(which))
      s->recipes.insert(IdOf(recipe));
  }
  // `slot`: "AREA INDEX" (gamedataEquipmentArea, the slot's index).
  static void SnapSlot(std::int32_t which, Red::CString slot, Red::TweakDBID record,
                       std::uint32_t seed) {
    if (auto *s = SnapshotOf(which))
      s->loadout[slot.c_str()] = {IdOf(record), seed};
  }
  static void SnapXp(std::int32_t which, Red::CString name, std::int32_t xp) {
    if (auto *s = SnapshotOf(which))
      s->xp[name.c_str()] = xp;
  }
  static void SnapMoney(std::int32_t which, std::int32_t money) {
    if (auto *s = SnapshotOf(which))
      s->money = money;
  }
  static void SnapItem(std::int32_t which, Red::TweakDBID record, std::uint32_t seed,
                       std::int32_t quantity) {
    if (auto *s = SnapshotOf(which); s && quantity > 0)
      s->items[{IdOf(record), seed}] += quantity;
  }
  static void SnapPerk(std::int32_t which, Red::CString name, std::int32_t level) {
    if (auto *s = SnapshotOf(which); s && level > 0)
      s->perks[name.c_str()] = level;
  }
  static void SnapAttribute(std::int32_t which, Red::CString name, std::int32_t points) {
    if (auto *s = SnapshotOf(which))
      s->attributes[name.c_str()] = points;
  }
  // A session began: its number (host clock), our record starts from the
  // baseline (SnapClear(0) and Snap…(0, …) before), the V now the same, in
  // a file of its own: a record waiting on disk is never written over.
  static void RecordBegin(std::uint64_t session) {
    auto &story = Story::Get();
    auto &record = story.VRecord();
    record.session = session;
    record.now = record.baseline;
    record.ledger.clear();
    record.applied = false;
    const auto stamp =
        static_cast<std::uint64_t>(std::chrono::duration_cast<std::chrono::milliseconds>(
                                       std::chrono::system_clock::now().time_since_epoch())
                                       .count());
    story.VRecordFile() = vrecord::FileFor(stamp, RecordFiles());
    log::Info("home: this session's record is {} ({} earlier one(s) wait for their V)",
              story.VRecordFile(), vrecord::Waiting(story.VShelf(), story.VRecordFile()));
  }
  // The records waiting for another V than this session's (the player is
  // told at the session's start).
  static std::int32_t RecordsWaiting() {
    auto &story = Story::Get();
    return static_cast<std::int32_t>(vrecord::Waiting(story.VShelf(), story.VRecordFile()));
  }
  static void RecordLedgerClear() { Story::Get().VRecord().ledger.clear(); }
  static void RecordLedger(Red::CString line) {
    Story::Get().VRecord().ledger.emplace_back(line.c_str());
  }
  static std::int32_t RecordLedgerCount() {
    return static_cast<std::int32_t>(Story::Get().VRecord().ledger.size());
  }
  static Red::CString RecordLedgerLine(std::int32_t index) {
    const auto &ledger = Story::Get().VRecord().ledger;
    return InRange(index, ledger.size()) ? Text(ledger[index]) : Text("");
  }
  static bool RecordWrite() { return WriteVRecordFile(); }
  // Read at a load: every record not applied waits for its V; an applied
  // one (given, and saved or the player told to save) is removed.
  static bool RecordLoad() {
    auto &story = Story::Get();
    story.VShelf().clear();
    story.VRecordFile().clear();
    const auto &dir = Runtime::Get().config.vrecordDir;
    for (const auto &file : RecordFiles()) {
      const auto path = dir / file;
      std::ifstream in(path, std::ios::binary);
      if (!in)
        continue;
      std::stringstream text;
      text << in.rdbuf();
      in.close();
      const auto record = vrecord::Read(text.str());
      if (!record) {
        log::Warn("home: {} is not a record of ours: left as it is", path.string());
        continue;
      }
      if (record->applied) {
        std::error_code ec;
        std::filesystem::remove(path, ec);
        continue;
      }
      story.VShelf().push_back({file, *record});
    }
    if (story.VShelf().size() > 1)
      log::Info("home: {} co-op records wait on disk, each for its own V", story.VShelf().size());
    return !story.VShelf().empty();
  }
  static bool RecordPending() { return vrecord::Waiting(Story::Get().VShelf()) > 0; }
  static bool RecordMatches() {
    auto &story = Story::Get();
    return vrecord::Pick(story.VShelf(), story.VLoaded()).has_value();
  }
  static Red::CString RecordMismatch() {
    auto &story = Story::Get();
    return Text(vrecord::Held(story.VShelf(), story.VLoaded()));
  }
  // Given: marked applied on disk at once (the running game holds them now).
  static bool RecordApplied() {
    Story::Get().VRecord().applied = true;
    return RecordWrite();
  }
  // The gains to give, worked out once (before the giving).
  static void GainsTake() {
    auto &story = Story::Get();
    story.VGains() = vrecord::Diff(story.VRecord().baseline, story.VRecord().now);
  }
  static std::int32_t GainMoney() {
    return static_cast<std::int32_t>(
        std::clamp<std::int64_t>(Story::Get().VGains().money, INT32_MIN, INT32_MAX));
  }
  static std::int32_t GainXpCount() {
    return static_cast<std::int32_t>(Story::Get().VGains().xp.size());
  }
  static Red::CString GainXpName(std::int32_t index) {
    const auto &xp = Story::Get().VGains().xp;
    return InRange(index, xp.size()) ? Text(std::next(xp.begin(), index)->first) : Text("");
  }
  static std::int32_t GainXpAmount(std::int32_t index) {
    const auto &xp = Story::Get().VGains().xp;
    return InRange(index, xp.size()) ? std::next(xp.begin(), index)->second : 0;
  }
  // ---- the items' restore, round by round (vrecord::Restore) ----
  // What is left to set: the record's V now against the V as it stands
  // (snapshot 3, read just before); answers how many steps.
  static std::int32_t FixTake() {
    auto &story = Story::Get();
    story.VFix() = vrecord::Restore(story.VRecord().now, story.VActual());
    return static_cast<std::int32_t>(story.VFix().Size());
  }
  // The development's steps: a name and a number each (XP to add, the
  // level or points to reach, the unspent points to add).
  static std::int32_t FixCount(std::int32_t list) {
    const auto *m = DevList(list);
    return m ? static_cast<std::int32_t>(m->size()) : 0;
  }
  static Red::CString FixName(std::int32_t list, std::int32_t index) {
    const auto *m = DevList(list);
    const auto *e = m ? At(*m, index) : nullptr;
    return e ? Text(e->first) : Text("");
  }
  static std::int32_t FixAmount(std::int32_t list, std::int32_t index) {
    const auto *m = DevList(list);
    const auto *e = m ? At(*m, index) : nullptr;
    return e ? e->second : 0;
  }
  // + to give, - to take.
  static std::int32_t FixMoney() {
    return static_cast<std::int32_t>(
        std::clamp<std::int64_t>(Story::Get().VFix().money, INT32_MIN, INT32_MAX));
  }
  static std::int32_t FixItemCount() {
    return static_cast<std::int32_t>(Story::Get().VFix().items.size());
  }
  static Red::TweakDBID FixItemRecord(std::int32_t index) {
    const auto *e = At(Story::Get().VFix().items, index);
    return e ? Red::TweakDBID(e->first.first) : Red::TweakDBID();
  }
  static std::uint32_t FixItemSeed(std::int32_t index) {
    const auto *e = At(Story::Get().VFix().items, index);
    return e ? e->first.second : 0u;
  }
  // + to give, - to take.
  static std::int32_t FixItemQuantity(std::int32_t index) {
    const auto *e = At(Story::Get().VFix().items, index);
    return e ? e->second : 0;
  }
  static std::int32_t FixPartCount() {
    return static_cast<std::int32_t>(Story::Get().VFix().parts.size());
  }
  static Red::TweakDBID FixPartItem(std::int32_t index) {
    const auto *e = At(Story::Get().VFix().parts, index);
    return e ? Red::TweakDBID(e->item.first) : Red::TweakDBID();
  }
  static std::uint32_t FixPartItemSeed(std::int32_t index) {
    const auto *e = At(Story::Get().VFix().parts, index);
    return e ? e->item.second : 0u;
  }
  static Red::TweakDBID FixPartSlot(std::int32_t index) {
    const auto *e = At(Story::Get().VFix().parts, index);
    return e ? Red::TweakDBID(e->slot) : Red::TweakDBID();
  }
  // The part to install (none: the slot emptied).
  static Red::TweakDBID FixPartRecord(std::int32_t index) {
    const auto *e = At(Story::Get().VFix().parts, index);
    return e ? Red::TweakDBID(e->part.first) : Red::TweakDBID();
  }
  static std::uint32_t FixPartSeed(std::int32_t index) {
    const auto *e = At(Story::Get().VFix().parts, index);
    return e ? e->part.second : 0u;
  }
  static std::int32_t FixStatCount() {
    return static_cast<std::int32_t>(Story::Get().VFix().stats.size());
  }
  static Red::TweakDBID FixStatItem(std::int32_t index) {
    const auto *e = At(Story::Get().VFix().stats, index);
    return e ? Red::TweakDBID(e->item.first) : Red::TweakDBID();
  }
  static std::uint32_t FixStatItemSeed(std::int32_t index) {
    const auto *e = At(Story::Get().VFix().stats, index);
    return e ? e->item.second : 0u;
  }
  static std::int32_t FixStatType(std::int32_t index) {
    const auto *e = At(Story::Get().VFix().stats, index);
    return e ? e->stat : -1;
  }
  static float FixStatValue(std::int32_t index) {
    const auto *e = At(Story::Get().VFix().stats, index);
    return e ? e->value : 0.0f;
  }
  static std::int32_t FixRecipeCount() {
    return static_cast<std::int32_t>(Story::Get().VFix().recipes.size());
  }
  static Red::TweakDBID FixRecipe(std::int32_t index) {
    const auto *e = At(Story::Get().VFix().recipes, index);
    return e ? Red::TweakDBID(*e) : Red::TweakDBID();
  }
  static std::int32_t FixSlotCount() {
    return static_cast<std::int32_t>(Story::Get().VFix().loadout.size());
  }
  static Red::CString FixSlotName(std::int32_t index) {
    const auto *e = At(Story::Get().VFix().loadout, index);
    return e ? Text(e->slot) : Text("");
  }
  // The item to equip there (none: the slot emptied).
  static Red::TweakDBID FixSlotRecord(std::int32_t index) {
    const auto *e = At(Story::Get().VFix().loadout, index);
    return e ? Red::TweakDBID(e->item.first) : Red::TweakDBID();
  }
  static std::uint32_t FixSlotSeed(std::int32_t index) {
    const auto *e = At(Story::Get().VFix().loadout, index);
    return e ? e->item.second : 0u;
  }
  static std::int32_t GainPerkCount() {
    return static_cast<std::int32_t>(Story::Get().VGains().perks.size());
  }
  static Red::CString GainPerkName(std::int32_t index) {
    const auto &perks = Story::Get().VGains().perks;
    return InRange(index, perks.size()) ? Text(std::next(perks.begin(), index)->first) : Text("");
  }
  static std::int32_t GainPerkLevel(std::int32_t index) {
    const auto &perks = Story::Get().VGains().perks;
    return InRange(index, perks.size()) ? std::next(perks.begin(), index)->second : 0;
  }
  static std::int32_t GainAttributeCount() {
    return static_cast<std::int32_t>(Story::Get().VGains().attributes.size());
  }
  static Red::CString GainAttributeName(std::int32_t index) {
    const auto &attributes = Story::Get().VGains().attributes;
    return InRange(index, attributes.size()) ? Text(std::next(attributes.begin(), index)->first)
                                             : Text("");
  }
  static std::int32_t GainAttributePoints(std::int32_t index) {
    const auto &attributes = Story::Get().VGains().attributes;
    return InRange(index, attributes.size()) ? std::next(attributes.begin(), index)->second : 0;
  }

  RTTI_IMPL_TYPEINFO(TandemWorldOverlay);
  RTTI_IMPL_ALLOCATOR();
};
// Written beside tandem.ini (a pending record: applied false).
// The record in hand, to its own file (none: no session's record and none
// being given, nothing to write).
bool WriteVRecordFile() {
  auto &story = Story::Get();
  const auto &dir = Runtime::Get().config.vrecordDir;
  if (dir.empty() || story.VRecordFile().empty())
    return false;
  const auto path = dir / story.VRecordFile();
  const auto tmp = std::filesystem::path(path).concat(".new");
  {
    std::ofstream out(tmp, std::ios::binary | std::ios::trunc);
    out << vrecord::Write(story.VRecord());
    if (!out)
      return false;
  }
  std::error_code ec;
  std::filesystem::rename(tmp, path, ec);
  if (ec)
    return false;
  vrecord::Put(story.VShelf(), story.VRecordFile(), story.VRecord());
  return true;
}
} // namespace tandem::plugin

RTTI_DEFINE_CLASS(tandem::plugin::TandemWorldOverlay, "TandemWorldOverlay", {
  RTTI_METHOD(FactCount);
  RTTI_METHOD(FactName);
  RTTI_METHOD(EntryCount);
  RTTI_METHOD(EntryRef);
  RTTI_METHOD(EntryName);
  RTTI_METHOD(Enabled);
  RTTI_METHOD(EntriesOn);
  RTTI_METHOD(SavesOn);
  RTTI_METHOD(HostFact);
  RTTI_METHOD(HostEntry);
  RTTI_METHOD(HostSend);
  RTTI_METHOD(Heard);
  RTTI_METHOD(Usable);
  RTTI_METHOD(WantFact);
  RTTI_METHOD(WantEntry);
  RTTI_METHOD(WantPhase);
  RTTI_METHOD(BeforeFact);
  RTTI_METHOD(BeforeEntry);
  RTTI_METHOD(FactsChanged);
  RTTI_METHOD(EntriesChanged);
  RTTI_METHOD(OverlayEnd);
  RTTI_METHOD(NodeCount);
  RTTI_METHOD(NodeRef);
  RTTI_METHOD(PrefabCount);
  RTTI_METHOD(PrefabRef);
  RTTI_METHOD(VariantCount);
  RTTI_METHOD(VariantPrefab);
  RTTI_METHOD(VariantName);
  RTTI_METHOD(NodeKey);
  RTTI_METHOD(PrefabKey);
  RTTI_METHOD(KeysResolved);
  RTTI_METHOD(NodeResolved);
  RTTI_METHOD(VariantResolved);
  RTTI_METHOD(StateRead);
  RTTI_METHOD(NodeNow);
  RTTI_METHOD(VariantNow);
  RTTI_METHOD(HostNodesSend);
  RTTI_METHOD(NodesUsable);
  RTTI_METHOD(WantNode);
  RTTI_METHOD(WantVariant);
  RTTI_METHOD(OursOnly);
  RTTI_METHOD(TogglePass);
  RTTI_METHOD(TogglesPassed);
  RTTI_METHOD(StateReport);
  RTTI_METHOD(HomeTick);
  RTTI_METHOD(HomeLoaded);
  RTTI_METHOD(Overlay);
  RTTI_METHOD(HomeStep);
  RTTI_METHOD(TripHome);
  RTTI_METHOD(SnapClear);
  RTTI_METHOD(SnapXp);
  RTTI_METHOD(SnapMoney);
  RTTI_METHOD(SnapItem);
  RTTI_METHOD(SnapItemData);
  RTTI_METHOD(SnapItemStat);
  RTTI_METHOD(SnapItemPart);
  RTTI_METHOD(SnapPoints);
  RTTI_METHOD(SnapRecipe);
  RTTI_METHOD(SnapSlot);
  RTTI_METHOD(SnapPerk);
  RTTI_METHOD(SnapAttribute);
  RTTI_METHOD(RecordBegin);
  RTTI_METHOD(RecordsWaiting);
  RTTI_METHOD(RecordLedgerClear);
  RTTI_METHOD(RecordLedger);
  RTTI_METHOD(RecordLedgerCount);
  RTTI_METHOD(RecordLedgerLine);
  RTTI_METHOD(RecordWrite);
  RTTI_METHOD(RecordLoad);
  RTTI_METHOD(RecordPending);
  RTTI_METHOD(RecordMatches);
  RTTI_METHOD(RecordMismatch);
  RTTI_METHOD(RecordApplied);
  RTTI_METHOD(GainsTake);
  RTTI_METHOD(GainMoney);
  RTTI_METHOD(GainXpCount);
  RTTI_METHOD(GainXpName);
  RTTI_METHOD(GainXpAmount);
  RTTI_METHOD(FixTake);
  RTTI_METHOD(FixCount);
  RTTI_METHOD(FixName);
  RTTI_METHOD(FixAmount);
  RTTI_METHOD(FixMoney);
  RTTI_METHOD(FixItemCount);
  RTTI_METHOD(FixItemRecord);
  RTTI_METHOD(FixItemSeed);
  RTTI_METHOD(FixItemQuantity);
  RTTI_METHOD(FixPartCount);
  RTTI_METHOD(FixPartItem);
  RTTI_METHOD(FixPartItemSeed);
  RTTI_METHOD(FixPartSlot);
  RTTI_METHOD(FixPartRecord);
  RTTI_METHOD(FixPartSeed);
  RTTI_METHOD(FixStatCount);
  RTTI_METHOD(FixStatItem);
  RTTI_METHOD(FixStatItemSeed);
  RTTI_METHOD(FixStatType);
  RTTI_METHOD(FixStatValue);
  RTTI_METHOD(FixRecipeCount);
  RTTI_METHOD(FixRecipe);
  RTTI_METHOD(FixSlotCount);
  RTTI_METHOD(FixSlotName);
  RTTI_METHOD(FixSlotRecord);
  RTTI_METHOD(FixSlotSeed);
  RTTI_METHOD(GainPerkCount);
  RTTI_METHOD(GainPerkName);
  RTTI_METHOD(GainPerkLevel);
  RTTI_METHOD(GainAttributeCount);
  RTTI_METHOD(GainAttributeName);
  RTTI_METHOD(GainAttributePoints);
});
