// The host's world on a guest and the trip home (docs/architecture/story.md,
// "The host's world"; progression.md, "The trip home"; tandem/hostworld.hpp,
// tandem/vrecord.hpp, progress::Home): `TandemWorldOverlay` static functions,
// declared on the script side in scripts/tandem/HostWorldNatives.reds: keep
// the two in sync (tools/check-natives.py reads every pair). Game thread
// only (HostWorld.reds and VRecord.reds, on the story's tick).

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "degradations.hpp"
#include "engine/quests.hpp"
#include "engine/worldstate.hpp"
#include "log.hpp"
#include "perf.hpp"
#include "runtime.hpp"
#include "story.hpp"
#include "trade.hpp"

#include "tandem/files.hpp"
#include "tandem/hostworld.hpp"
#include "tandem/progress.hpp"
#include "tandem/vrecord.hpp"
#include "tandem/vrecord_writer.hpp"

#include <RedLib.hpp>

#include <algorithm>
#include <chrono>
#include <cstdint>
#include <filesystem>
#include <format>
#include <fstream>
#include <iterator>
#include <optional>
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

// A record waits on disk for its V, the one in hand whose gains the V in
// memory holds already (owing) aside.
bool Pending() {
  auto &story = Story::Get();
  const auto &hand = story.VHand();
  return vrecord::Waiting(story.VShelf(),
                          hand.owing ? std::string_view(hand.file) : std::string_view{}) > 0;
}

// The names of the record files beside tandem.ini (vrecord::StampOf).
std::vector<std::string> RecordFiles() {
  std::vector<std::string> files;
  std::error_code ec;
  for (const auto &entry :
       std::filesystem::directory_iterator(Runtime::Get().config.vrecordDir, ec)) {
    auto name = log::Shown(entry.path().filename());
    if (entry.is_regular_file(ec) && vrecord::StampOf(name))
      files.push_back(std::move(name));
  }
  return files;
}
} // namespace

// The record in hand posted to the writer's thread (the 5 s writes); false:
// no record in force, or no folder for it.
bool WriteVRecordFile();
// The same, waited for (at most `limit`): home, a leave, a save that applied
// the record (progress_natives.cpp LeaveTick). False: not written in time
// (registered: `v record unwritten`) or failed.
bool WriteVRecordFileNow(std::chrono::milliseconds limit);
// How long a waited write may take: a 233 KB record took well under it.
constexpr std::chrono::milliseconds kVRecordWait{3000};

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
  // One to switch off goes now (`bodies` of its people here, the nearest's
  // distance, one in the picture), or waits.
  static bool EntryGoes(std::int32_t index, bool beside, std::int32_t bodies, float nearest,
                        bool seen) {
    return InRange(index, hostworld::Entries().size()) &&
           Story::Get().HostOverlay().GoesNow(static_cast<std::uint16_t>(index), beside, bodies,
                                              nearest, seen);
  }
  static bool EntrySpawner(std::int32_t index) {
    return InRange(index, hostworld::Entries().size()) && hostworld::Entries()[index].spawner;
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
  // The quest prefabs only story phases stream in, and each as it is here.
  static std::int32_t StoryPrefabCount() {
    return static_cast<std::int32_t>(hostworld::StoryPrefabs().size());
  }
  static Red::CString StoryPrefabRef(std::int32_t index) {
    return InRange(index, hostworld::StoryPrefabs().size()) ? Text(hostworld::StoryPrefabs()[index])
                                                            : Text("");
  }
  static void StoryPrefabKey(std::int32_t index, std::uint64_t hash) {
    if (InRange(index, hostworld::StoryPrefabs().size()))
      Story::Get().WorldKeys().StoryPrefab(static_cast<std::uint16_t>(index), hash);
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
  // Nodes and variants our story set that the host's never did: put back to
  // the world data's own state; left as ours, that state not known.
  static std::int32_t NodesPutBack() {
    return static_cast<std::int32_t>(Story::Get().HostOverlay().PutBack());
  }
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
    const auto action = home.Tick(
        {.now = now,
         .session = session,
         .loadedForJoin = loadedForJoin,
         .pending = Pending(),
         .matches = vrecord::Pick(story.VShelf(), story.VLoaded(), story.VStamps(), story.VSave())
                        .has_value(),
         .playing = playing,
         .blocked = blocked,
         .saved = static_cast<std::int8_t>(std::clamp(saved, -1, 1)),
         .given = given});
    if (action == progress::HomeAction::Overlay)
      story.HostWorldUsed() = true;
    // The loaded V's own record in hand for the giving (Give reads it).
    if (action == progress::HomeAction::Give) {
      if (const auto pick =
              vrecord::Pick(story.VShelf(), story.VLoaded(), story.VStamps(), story.VSave())) {
        const auto &shelved = story.VShelf()[*pick];
        story.VHand() = {.record = shelved.record, .file = shelved.file};
        story.VLockersCarried() = shelved.record.lockers;
        log::Info("home: the loaded V's record is {} ({} other(s) wait)", shelved.file,
                  vrecord::Waiting(story.VShelf(), shelved.file));
      }
    }
    if (home.Step() != before)
      log::Info("home: {} -> {}", progress::NameOf(before), progress::NameOf(home.Step()));
    return static_cast<std::int32_t>(action);
  }
  // The story side begins: in a world just loaded (the host's is gone with the
  // old one), or again in this one (`loaded` false: vrecord::Begins).
  static void HomeLoaded(float now, bool loaded) {
    auto &story = Story::Get();
    // The record in force as this load began (the host's world applied):
    // whose our bags of the world before are (OwnBagsAnew).
    story.VBagsRecord() = story.Home().Overlay() ? story.VRecordFile() : std::string();
    story.VLockersCarried().clear();
    story.Home().Loaded(now);
    vrecord::Begins(story.VHand(), story.VJoinStamp(), loaded);
    if (loaded)
      story.VSaveTold() = false;
    story.HostWorldUsed() = false;
    // A save loaded by the player as we waited for a lost line: no waiting in
    // place any more, its saves are the game's (the tries go on, 5 s apart).
    Runtime::Get().ComeBackOver();
    story.HostOverlay().Reset();
  }
  static bool Overlay() { return Story::Get().Home().Overlay(); }
  static std::int32_t HomeStep() { return static_cast<std::int32_t>(Story::Get().Home().Step()); }
  // The leave is the trip home (Leave's Home mode): the host's world applied.
  static bool TripHome() { return Story::Get().HostWorldUsed(); }
  // A storage of our world moves nothing to or from our V (progress::Home).
  static bool StorageLocked() { return Story::Get().Home().StorageLocked(); }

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
  // A vehicle unlocked in the V's garage.
  static void SnapVehicle(std::int32_t which, Red::TweakDBID vehicle) {
    if (auto *s = SnapshotOf(which))
      s->vehicles.insert(IdOf(vehicle));
  }
  // One of the V's own stats the game raises for good (gamedataStatType).
  static void SnapBoost(std::int32_t which, std::int32_t stat, float value) {
    if (auto *s = SnapshotOf(which))
      s->boosts[stat] = value;
  }
  // How many of a kind (vrecord::Used) V used for good, counted.
  static void SnapUsed(std::int32_t which, std::int32_t kind, std::int32_t count) {
    if (auto *s = SnapshotOf(which); s && count > 0)
      s->used[kind] = count;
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
  // ---- the save's stamps (vrecord::Stamps; Story.reds' persistent fields) ----
  // What the save says: told at each load before RecordLoad, and as the
  // running game's change (a join's save, the gains given).
  static void SaveStamps(std::uint64_t owed, std::uint64_t took) {
    auto &story = Story::Get();
    story.VStamps() = {.owed = owed, .took = took};
    // The first told since a load are the save's: only those say what a save
    // on disk holds (RecordLoad); the later ones are the running game's.
    if (!story.VSaveTold()) {
      story.VSaveTold() = true;
      story.VSaveStamps() = story.VStamps();
    }
  }
  // The trades it says our V agreed to (trade::Packed), told with them; and
  // those of the record just given, for the next save.
  static void SaveTrades(Red::DynArray<std::uint64_t> words) {
    Story::Get().VTradesCarried() =
        trade::Unpacked(std::vector<std::uint64_t>(words.begin(), words.end()));
  }
  static Red::DynArray<std::uint64_t> RecordTrades() {
    Red::DynArray<std::uint64_t> words;
    for (const auto word : trade::Packed(Story::Get().VRecord().trades))
      words.PushBack(word);
    return words;
  }
  // The stamp of a join's save about to be written (wall-clock
  // milliseconds, past every record's file): the save carries it as owed,
  // the session's record takes it.
  static std::uint64_t JoinStamp() {
    auto &story = Story::Get();
    const auto wall =
        static_cast<std::uint64_t>(std::chrono::duration_cast<std::chrono::milliseconds>(
                                       std::chrono::system_clock::now().time_since_epoch())
                                       .count());
    story.VJoinStamp() = vrecord::StampOf(vrecord::FileFor(wall, RecordFiles())).value_or(wall);
    return story.VJoinStamp();
  }
  // That save was not written: no stamp.
  static void JoinStampDrop() { Story::Get().VJoinStamp() = 0; }
  // A record given at home goes on as this session's (its gains are on the
  // V in memory, in no save): the baseline is not read again.
  static bool RecordContinues() { return vrecord::Continues(Story::Get().VHand()); }
  // A session began: our record starts from the baseline (SnapClear(0) and
  // Snap…(0, …) before) in a file of its own, named by the join's save's
  // stamp (else the wall clock): a record waiting on disk is never written
  // over. One owing goes on instead (vrecord::Begin).
  static void RecordBegin() {
    auto &story = Story::Get();
    auto &hand = story.VHand();
    auto stamp = story.VJoinStamp();
    story.VJoinStamp() = 0;
    // (No join's save to carry the stamp: the one this world was loaded from.)
    const auto save = stamp == 0 ? story.VSave() : vrecord::SaveSeen{};
    if (stamp == 0)
      stamp = static_cast<std::uint64_t>(std::chrono::duration_cast<std::chrono::milliseconds>(
                                             std::chrono::system_clock::now().time_since_epoch())
                                             .count());
    // The baseline was read into the record in hand (SnapshotOf(0)).
    const auto baseline = hand.record.baseline;
    if (vrecord::Begin(hand, stamp, baseline, RecordFiles()))
      log::Info("home: this session goes on with the record in hand, {} (given at this load, or "
                "the last session's with nothing loaded since: its gains are in no save yet)",
                hand.file);
    else {
      // A record of its own: nothing carried from one given before.
      story.VLockersCarried().clear();
      hand.record.lockers.clear();
      // (But the trades of our V a host may still say again: trade::Keeper.)
      hand.record.trades = story.VTradesCarried();
      hand.record.save = save;
      log::Info("home: this session's record is {} ({} earlier one(s) wait for their V)", hand.file,
                vrecord::Waiting(story.VShelf(), hand.file));
    }
    hand.record.game = std::string(vrecord::kGame);
  }
  // The records waiting for another V than this session's (the player is
  // told at the session's start).
  static std::int32_t RecordsWaiting() {
    auto &story = Story::Get();
    return static_cast<std::int32_t>(vrecord::Waiting(story.VShelf(), story.VRecordFile()));
  }
  // The co-op menu's "set aside" (vrecord::ToSetAside): every record waiting
  // but the one in hand is renamed aside (its last-good copy too), never
  // deleted; answers how many.
  static std::int32_t RecordsSetAside() {
    auto &story = Story::Get();
    const auto &dir = Runtime::Get().config.vrecordDir;
    std::int32_t count = 0;
    for (const auto &file : vrecord::ToSetAside(story.VShelf(), story.VRecordFile())) {
      std::error_code ec;
      const auto aside = vrecord::AsideName(file);
      std::filesystem::rename(dir / file, dir / aside, ec);
      if (ec) {
        log::Warn("home: {} could not be set aside: {}", file, ec.message());
        continue;
      }
      std::filesystem::rename(std::filesystem::path(dir / file).concat(".bak"),
                              std::filesystem::path(dir / aside).concat(".bak"), ec);
      std::erase_if(story.VShelf(),
                    [&](const vrecord::Shelved &shelved) { return shelved.file == file; });
      log::Info("home: {} set aside by the player (now {}): no V takes it", file, aside);
      ++count;
    }
    return count;
  }
  static void RecordLedgerClear() { Story::Get().VRecord().ledger.clear(); }
  // The lockers' items our V took back and no longer has (vrecord::
  // LockerKept), written whole at each snapshot of the V now: those the
  // record given at this load carried, then the script's.
  static void RecordLockerClear() {
    auto &story = Story::Get();
    story.VRecord().lockers = story.VLockersCarried();
  }
  static void RecordLocker(std::uint64_t locker, Red::TweakDBID record, std::uint32_t seed,
                           std::int32_t count) {
    auto &lockers = Story::Get().VRecord().lockers;
    if (count > 0 && lockers.size() < 256)
      lockers.push_back({.locker = locker, .record = IdOf(record), .seed = seed, .count = count});
  }
  static std::int32_t RecordLockerCount() {
    return static_cast<std::int32_t>(Story::Get().VRecord().lockers.size());
  }
  static std::uint64_t RecordLockerEntity(std::int32_t index) {
    const auto &lockers = Story::Get().VRecord().lockers;
    return InRange(index, lockers.size()) ? lockers[index].locker : 0;
  }
  static Red::TweakDBID RecordLockerRecord(std::int32_t index) {
    const auto &lockers = Story::Get().VRecord().lockers;
    return InRange(index, lockers.size()) ? Red::TweakDBID(lockers[index].record)
                                          : Red::TweakDBID();
  }
  static std::uint32_t RecordLockerSeed(std::int32_t index) {
    const auto &lockers = Story::Get().VRecord().lockers;
    return InRange(index, lockers.size()) ? lockers[index].seed : 0u;
  }
  static std::int32_t RecordLockerQuantity(std::int32_t index) {
    const auto &lockers = Story::Get().VRecord().lockers;
    return InRange(index, lockers.size()) ? lockers[index].count : 0;
  }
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
  // Written before the script goes on (a leave: VRecord.reds WriteWhole).
  static bool RecordWriteNow() { return WriteVRecordFileNow(kVRecordWait); }
  // Read at a load (after SaveStamps): every record not applied waits for
  // its V; an applied one, and one the loaded save took already (the game
  // ended between the save and the mark), is removed.
  static bool RecordLoad() {
    auto &story = Story::Get();
    story.VShelf().clear();
    // (a record being given or owing stays in hand: its V is in memory, not
    // this read's)
    if (!vrecord::KeepsHand(story.VHand(), story.Home().Step() == progress::HomeStep::Giving))
      story.VHand() = {};
    const auto &dir = Runtime::Get().config.vrecordDir;
    const auto remove = [](const std::filesystem::path &path) {
      std::error_code ec;
      std::filesystem::remove(path, ec);
      std::filesystem::remove(std::filesystem::path(path).concat(".bak"), ec);
    };
    const auto names = RecordFiles();
    // A write killed before its rename leaves its text beside the file
    // (".new"): the file holds the write before (vrecord::kWriteSteps); a
    // session's first write leaves no file at all, nothing earned yet.
    std::error_code listed;
    for (const auto &entry : std::filesystem::directory_iterator(dir, listed)) {
      const auto name = log::Shown(entry.path().filename());
      if (!name.ends_with(".new"))
        continue;
      const auto file = name.substr(0, name.size() - 4);
      if (!vrecord::StampOf(file))
        continue;
      const bool placed = std::ranges::find(names, file) != names.end();
      log::Warn("home: {} is a write cut short before its rename: removed ({})", name,
                placed ? "its file holds the write before" : "no file yet: nothing earned in it");
      std::error_code ec;
      std::filesystem::remove(entry.path(), ec);
    }
    if (names.empty())
      log::Info("home: no co-op record on disk{}",
                listed ? std::format(" (the folder could not be read: {})", listed.message())
                       : std::string());
    for (const auto &file : names) {
      const auto path = dir / file;
      const auto text = files::ReadWhole(path);
      const auto copy = files::ReadWhole(std::filesystem::path(path).concat(".bak"));
      auto loaded = vrecord::LoadFile(text ? std::optional<std::string_view>(*text) : std::nullopt,
                                      copy.value_or(std::string()));
      switch (loaded.found) {
      case vrecord::Found::Waits: // (loaded.why, as scenarios read it)
        log::Info("home: {} waits for its V", file);
        break;
      case vrecord::Found::LastGood:
      case vrecord::Found::NotOurs:
        log::Warn("home: {} {}", log::Shown(path), loaded.why);
        break;
      case vrecord::Found::Applied:
        log::Info("home: {} {}", file, loaded.why);
        remove(path);
        break;
      }
      if (loaded.record)
        story.VShelf().push_back({file, std::move(*loaded.record)});
    }
    for (const auto &file : vrecord::Taken(story.VShelf(), story.VSaveStamps(), story.VHand())) {
      log::Info("home: {} is in this save already: done with", file);
      remove(dir / file);
      std::erase_if(story.VShelf(),
                    [&](const vrecord::Shelved &shelved) { return shelved.file == file; });
    }
    if (story.VShelf().size() > 1)
      log::Info("home: {} co-op records wait on disk, each for its own V", story.VShelf().size());
    return !story.VShelf().empty();
  }
  static bool RecordPending() { return Pending(); }
  // A load inside the session, once the trip home has said whose our V is:
  // whose copy of the items in the bags our V dropped before the load is
  // real (progress::OwnBagsReal), told to the endpoint (Endpoint::
  // OurBagsAnew, through the net thread). True: the bags'.
  static bool OwnBagsAnew() {
    auto &story = Story::Get();
    const auto &hand = story.VHand();
    const bool bags = progress::OwnBagsReal(hand.owing, hand.file, story.VBagsRecord());
    Runtime::Get().SetOwnBagsAnew(bags);
    return bags;
  }
  static bool RecordMatches() {
    auto &story = Story::Get();
    return vrecord::Pick(story.VShelf(), story.VLoaded(), story.VStamps(), story.VSave())
        .has_value();
  }
  // The held notice, once a game run for each newest record held.
  static bool HeldNews() {
    auto &story = Story::Get();
    return vrecord::HeldNews(story.VHeldSaid(), story.VShelf());
  }
  static Red::CString RecordMismatch() {
    auto &story = Story::Get();
    return Text(vrecord::Held(story.VShelf(), story.VLoaded()));
  }
  // Given (every round made): the V in memory holds the record's gains,
  // no save does yet. Answers the record's stamp, which the next save
  // carries as taken (0: no record in hand, or one of an older build:
  // nothing to carry).
  static std::uint64_t RecordGiven() {
    auto &hand = Story::Get().VHand();
    if (hand.file.empty())
      return 0;
    hand.owing = true;
    return hand.record.stamped ? hand.record.session : 0;
  }
  static bool RecordOwing() { return Story::Get().VHand().owing; }
  // A save of the game was written with the gains: the record is applied
  // (its file marked, removed at the next load).
  static bool RecordApplied() {
    auto &story = Story::Get();
    auto &hand = story.VHand();
    if (!vrecord::Applied(hand, story.VSaveStamps(), story.VStamps()))
      return false;
    // Waited for: a crash after the save must not find the record unmarked
    // (its gains given again).
    const auto written = WriteVRecordFileNow(kVRecordWait);
    hand = {};
    Story::Get().VLockersCarried().clear();
    return written;
  }
  // ---- the items' restore, round by round (vrecord::Restore) ----
  // What is left to set: the record's V now against the V as it stands
  // (snapshot 3, read just before); answers how many steps.
  // `first`: a giving's first round (its count of what it may give anew).
  static std::int32_t FixTake(bool first) {
    auto &story = Story::Get();
    if (first)
      story.VGiving() = {};
    story.VFix() = vrecord::RestoreRound(story.VHand(), story.VActual(), story.VGiving());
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
  // Vehicles to unlock in the garage.
  static std::int32_t FixVehicleCount() {
    return static_cast<std::int32_t>(Story::Get().VFix().vehicles.size());
  }
  static Red::TweakDBID FixVehicle(std::int32_t index) {
    const auto *e = At(Story::Get().VFix().vehicles, index);
    return e ? Red::TweakDBID(*e) : Red::TweakDBID();
  }
  // The V's own stats to raise for good: a stat and what to add.
  static std::int32_t FixBoostCount() {
    return static_cast<std::int32_t>(Story::Get().VFix().boosts.size());
  }
  static std::int32_t FixBoostStat(std::int32_t index) {
    const auto *e = At(Story::Get().VFix().boosts, index);
    return e ? e->first : -1;
  }
  static float FixBoostValue(std::int32_t index) {
    const auto *e = At(Story::Get().VFix().boosts, index);
    return e ? e->second : 0.0f;
  }
  // How many of a kind to use for V (0: none).
  static std::int32_t FixUsed(std::int32_t kind) {
    const auto &used = Story::Get().VFix().used;
    const auto it = used.find(kind);
    return it == used.end() ? 0 : it->second;
  }
  // Copies the last round did not give again (vrecord::GiveOnce).
  static std::int32_t FixAgain() { return Story::Get().VFix().again; }
  // A food's step from the save's counter: the index of its list, and the
  // counter after it.
  static std::int32_t FoodIndex(std::int32_t counter, std::int32_t steps) {
    return vrecord::EatFood(counter, steps).index;
  }
  static std::int32_t FoodCounter(std::int32_t counter, std::int32_t steps) {
    return vrecord::EatFood(counter, steps).counter;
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

  RTTI_IMPL_TYPEINFO(TandemWorldOverlay);
  RTTI_IMPL_ALLOCATOR();
};
namespace {
// The writes' thread (tandem/vrecord_writer.hpp): made at the first write,
// stopped at the unload (StopVRecordWriter). Game thread only. Never
// destroyed: a thread joined by a static's destructor, under the loader's
// lock at the DLL's detach, could wait forever.
vrecord::Writer *g_writer = nullptr;
// The newest post: its number, file and record, put on the shelf once its
// write is reported (vrecord::Put, as the write used to before returning).
struct Posted {
  std::uint64_t seq = 0;
  std::string file;
  std::shared_ptr<const vrecord::Record> record; // the writer's thread reads it too
};
Posted g_posted;
// The writes' failures in a row: said at the first and when the reason
// changes, the state held until a write is made (`v record unwritten`).
std::string g_failing;
std::uint32_t g_failures = 0;
std::string g_said; // the file whose first write was said

void Failed(const std::string &file, const std::string &failed) {
  ++g_failures;
  if (failed != g_failing) {
    g_failing = failed;
    log::Warn("home: our V's record {} could not be written ({}); the file keeps its last write",
              file, failed);
  }
  Degradations::Get().Start("v record unwritten", std::format("{}: {}", file, failed));
}

} // namespace

// What the writer's thread did since the last call, said as the write used
// to say it (game thread).
void ReportVRecordWrites() {
  if (!g_writer)
    return;
  auto &story = Story::Get();
  for (const auto &result : g_writer->TakeResults()) {
    Perf::Get().Add(Work::VRecordWrite, result.us);
    const auto file = result.path.filename().string();
    if (!result.notKept.empty())
      log::Warn("home: {}: its last-good copy not kept ({}): written on", log::Shown(result.path),
                result.notKept);
    TradeRecordWritten(result.seq, result.failed.empty());
    if (!result.failed.empty()) {
      Failed(file, result.failed);
      continue;
    }
    if (g_failures > 0) {
      log::Info("home: our V's record {} written again after {} failed write(s)", file, g_failures);
      Degradations::Get().End("v record unwritten");
      g_failures = 0;
      g_failing.clear();
    }
    if (g_said != file) {
      g_said = file;
      log::Info("home: our V's record {} written ({} bytes; each write beside it, then renamed, "
                "the one before kept as .bak; off the game thread, {:.1f} ms)",
                file, result.bytes, static_cast<double>(result.us) / 1000.0);
    }
    if (result.seq == g_posted.seq)
      vrecord::Put(story.VShelf(), g_posted.file, *g_posted.record);
  }
}

namespace {
// The record in hand posted: its number, 0 when not (none in force, no
// folder: said).
std::uint64_t PostVRecord() {
  ReportVRecordWrites();
  auto &story = Story::Get();
  if (story.VRecordFile().empty())
    return 0; // no record in force: nothing to write
  const auto &dir = Runtime::Get().config.vrecordDir;
  if (dir.empty()) {
    Failed(story.VRecordFile(), "no folder for it (tandem.ini's is not known)");
    return 0;
  }
  if (!vrecord::ReadsAsV(story.VRecord().now)) {
    Failed(story.VRecordFile(), "our V read with no item at all");
    return 0;
  }
  // (Copied here, made text by the writer's thread.)
  std::shared_ptr<const vrecord::Record> record;
  {
    Perf::Scope timed(Work::VRecordText);
    record = std::make_shared<const vrecord::Record>(story.VRecord());
  }
  if (!g_writer)
    g_writer = new vrecord::Writer(vrecord::RecordFiles());
  const auto seq =
      g_writer->Post(dir / story.VRecordFile(), [record] { return vrecord::Write(*record); });
  if (seq)
    g_posted = {.seq = seq, .file = story.VRecordFile(), .record = std::move(record)};
  if (seq)
    TradeRecordPosted(seq);
  return seq;
}
} // namespace

// Beside tandem.ini (a pending record: applied false). The record in hand,
// to its own file (none: no session's record and none being given, nothing
// to write), by the writer's thread: its steps in vrecord::kWriteSteps'
// order, so a kill at any moment leaves a record whole on disk; a text not
// begun when a newer comes is dropped, never the newest.
bool WriteVRecordFile() { return PostVRecord() != 0; }

bool WriteVRecordFileNow(std::chrono::milliseconds limit) {
  const auto seq = PostVRecord();
  if (!seq)
    return false;
  const auto result = g_writer->Wait(seq, limit);
  ReportVRecordWrites();
  if (!result) {
    Failed(g_posted.file, std::format("not written within {} ms", limit.count()));
    return false;
  }
  return result->failed.empty();
}

// At the unload (main.cpp): what waits written, at most kVRecordWait.
void StopVRecordWriter() {
  if (!g_writer)
    return;
  if (!g_writer->Stop(kVRecordWait))
    log::Warn("home: our V's record {} not written within {} ms of the exit", g_posted.file,
              kVRecordWait.count());
  ReportVRecordWrites();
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
  RTTI_METHOD(EntryGoes);
  RTTI_METHOD(EntrySpawner);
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
  RTTI_METHOD(StoryPrefabCount);
  RTTI_METHOD(StoryPrefabRef);
  RTTI_METHOD(StoryPrefabKey);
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
  RTTI_METHOD(NodesPutBack);
  RTTI_METHOD(TogglePass);
  RTTI_METHOD(TogglesPassed);
  RTTI_METHOD(StateReport);
  RTTI_METHOD(HomeTick);
  RTTI_METHOD(HomeLoaded);
  RTTI_METHOD(Overlay);
  RTTI_METHOD(HomeStep);
  RTTI_METHOD(TripHome);
  RTTI_METHOD(StorageLocked);
  RTTI_METHOD(SnapClear);
  RTTI_METHOD(SnapXp);
  RTTI_METHOD(SnapMoney);
  RTTI_METHOD(SnapItem);
  RTTI_METHOD(SnapItemData);
  RTTI_METHOD(SnapItemStat);
  RTTI_METHOD(SnapItemPart);
  RTTI_METHOD(SnapPoints);
  RTTI_METHOD(SnapVehicle);
  RTTI_METHOD(SnapBoost);
  RTTI_METHOD(SnapUsed);
  RTTI_METHOD(SnapRecipe);
  RTTI_METHOD(SnapSlot);
  RTTI_METHOD(SnapPerk);
  RTTI_METHOD(SnapAttribute);
  RTTI_METHOD(SaveStamps);
  RTTI_METHOD(SaveTrades);
  RTTI_METHOD(RecordTrades);
  RTTI_METHOD(JoinStamp);
  RTTI_METHOD(JoinStampDrop);
  RTTI_METHOD(RecordContinues);
  RTTI_METHOD(RecordBegin);
  RTTI_METHOD(RecordsWaiting);
  RTTI_METHOD(RecordsSetAside);
  RTTI_METHOD(RecordLedgerClear);
  RTTI_METHOD(RecordLedger);
  RTTI_METHOD(RecordLedgerCount);
  RTTI_METHOD(RecordLedgerLine);
  RTTI_METHOD(RecordWrite);
  RTTI_METHOD(RecordWriteNow);
  RTTI_METHOD(OwnBagsAnew);
  RTTI_METHOD(RecordLockerClear);
  RTTI_METHOD(RecordLocker);
  RTTI_METHOD(RecordLockerCount);
  RTTI_METHOD(RecordLockerEntity);
  RTTI_METHOD(RecordLockerRecord);
  RTTI_METHOD(RecordLockerSeed);
  RTTI_METHOD(RecordLockerQuantity);
  RTTI_METHOD(RecordLoad);
  RTTI_METHOD(RecordPending);
  RTTI_METHOD(RecordMatches);
  RTTI_METHOD(RecordMismatch);
  RTTI_METHOD(HeldNews);
  RTTI_METHOD(RecordGiven);
  RTTI_METHOD(RecordOwing);
  RTTI_METHOD(RecordApplied);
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
  RTTI_METHOD(FixVehicleCount);
  RTTI_METHOD(FixVehicle);
  RTTI_METHOD(FixBoostCount);
  RTTI_METHOD(FixBoostStat);
  RTTI_METHOD(FixBoostValue);
  RTTI_METHOD(FixUsed);
  RTTI_METHOD(FixAgain);
  RTTI_METHOD(FoodIndex);
  RTTI_METHOD(FoodCounter);
  RTTI_METHOD(FixSlotCount);
  RTTI_METHOD(FixSlotName);
  RTTI_METHOD(FixSlotRecord);
  RTTI_METHOD(FixSlotSeed);
});
