// The host's world on a guest and the trip home (docs/architecture/story.md,
// "The host's world"; progression.md, "The trip home"; tandem/hostworld.hpp,
// tandem/vrecord.hpp, progress::Home): `TandemWorldOverlay` static functions,
// declared on the script side in scripts/tandem/HostWorldNatives.reds: keep
// the two in sync (tools/check-natives.py reads every pair). Game thread
// only (HostWorld.reds and VRecord.reds, on the story's tick).

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "log.hpp"
#include "runtime.hpp"
#include "story.hpp"

#include "tandem/hostworld.hpp"
#include "tandem/progress.hpp"
#include "tandem/vrecord.hpp"

#include <RedLib.hpp>

#include <algorithm>
#include <cstdint>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <sstream>
#include <string>
#include <system_error>
#include <utility>

namespace tandem::plugin {
namespace {
Red::CString Text(std::string_view text) { return Red::CString(std::string(text).c_str()); }

bool InRange(std::int32_t index, std::size_t size) {
  return index >= 0 && static_cast<std::size_t>(index) < size;
}

// 0 the record's baseline, 1 the V now, 2 the V as loaded.
vrecord::Snapshot *SnapshotOf(std::int32_t which) {
  auto &story = Story::Get();
  switch (which) {
  case 0:
    return &story.VRecord().baseline;
  case 1:
    return &story.VRecord().now;
  case 2:
    return &story.VLoaded();
  default:
    return nullptr;
  }
}

std::uint64_t IdOf(Red::TweakDBID id) { return id.value; }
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
  // The session is over: no overlay any more.
  static void OverlayEnd() { Story::Get().HostOverlay().Reset(); }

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
                   .pending = story.VRecordPending(),
                   .matches = vrecord::Matches(story.VLoaded(), story.VRecord().baseline),
                   .playing = playing,
                   .blocked = blocked,
                   .saved = static_cast<std::int8_t>(std::clamp(saved, -1, 1)),
                   .given = given});
    if (action == progress::HomeAction::Overlay)
      story.HostWorldUsed() = true;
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
  // `which`: 0 the baseline, 1 the V now, 2 the V as loaded.
  static void SnapClear(std::int32_t which) {
    if (auto *s = SnapshotOf(which))
      *s = {};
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
  // baseline (SnapClear(0) and Snap…(0, …) before), the V now the same.
  static void RecordBegin(std::uint64_t session) {
    auto &record = Story::Get().VRecord();
    record.session = session;
    record.now = record.baseline;
    record.ledger.clear();
    record.applied = false;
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
  // Read at a load: a record not applied waits for its V.
  static bool RecordLoad() {
    auto &story = Story::Get();
    const auto &path = Runtime::Get().config.vrecordFile;
    std::ifstream in(path, std::ios::binary);
    if (!in) {
      story.VRecordPending() = false;
      return false;
    }
    std::stringstream text;
    text << in.rdbuf();
    const auto record = vrecord::Read(text.str());
    if (!record) {
      log::Warn("home: {} is not a record of ours: left as it is", path.string());
      story.VRecordPending() = false;
      return false;
    }
    story.VRecord() = *record;
    story.VRecordPending() = !record->applied;
    return story.VRecordPending();
  }
  static bool RecordPending() { return Story::Get().VRecordPending(); }
  static bool RecordMatches() {
    auto &story = Story::Get();
    return vrecord::Matches(story.VLoaded(), story.VRecord().baseline);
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
  static std::int32_t GainItemCount() {
    return static_cast<std::int32_t>(Story::Get().VGains().items.size());
  }
  static Red::TweakDBID GainItemRecord(std::int32_t index) {
    const auto &items = Story::Get().VGains().items;
    return InRange(index, items.size())
               ? Red::TweakDBID(std::next(items.begin(), index)->first.first)
               : Red::TweakDBID();
  }
  static std::uint32_t GainItemSeed(std::int32_t index) {
    const auto &items = Story::Get().VGains().items;
    return InRange(index, items.size()) ? std::next(items.begin(), index)->first.second : 0u;
  }
  static std::int32_t GainItemQuantity(std::int32_t index) {
    const auto &items = Story::Get().VGains().items;
    return InRange(index, items.size()) ? std::next(items.begin(), index)->second : 0;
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
bool WriteVRecordFile() {
  auto &story = Story::Get();
  const auto &path = Runtime::Get().config.vrecordFile;
  if (path.empty())
    return false;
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
  story.VRecordPending() = !story.VRecord().applied;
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
  RTTI_METHOD(HomeTick);
  RTTI_METHOD(HomeLoaded);
  RTTI_METHOD(Overlay);
  RTTI_METHOD(HomeStep);
  RTTI_METHOD(TripHome);
  RTTI_METHOD(SnapClear);
  RTTI_METHOD(SnapXp);
  RTTI_METHOD(SnapMoney);
  RTTI_METHOD(SnapItem);
  RTTI_METHOD(SnapPerk);
  RTTI_METHOD(SnapAttribute);
  RTTI_METHOD(RecordBegin);
  RTTI_METHOD(RecordLedgerClear);
  RTTI_METHOD(RecordLedger);
  RTTI_METHOD(RecordLedgerCount);
  RTTI_METHOD(RecordLedgerLine);
  RTTI_METHOD(RecordWrite);
  RTTI_METHOD(RecordLoad);
  RTTI_METHOD(RecordPending);
  RTTI_METHOD(RecordMatches);
  RTTI_METHOD(RecordApplied);
  RTTI_METHOD(GainsTake);
  RTTI_METHOD(GainMoney);
  RTTI_METHOD(GainXpCount);
  RTTI_METHOD(GainXpName);
  RTTI_METHOD(GainXpAmount);
  RTTI_METHOD(GainItemCount);
  RTTI_METHOD(GainItemRecord);
  RTTI_METHOD(GainItemSeed);
  RTTI_METHOD(GainItemQuantity);
  RTTI_METHOD(GainPerkCount);
  RTTI_METHOD(GainPerkName);
  RTTI_METHOD(GainPerkLevel);
  RTTI_METHOD(GainAttributeCount);
  RTTI_METHOD(GainAttributeName);
  RTTI_METHOD(GainAttributePoints);
});
