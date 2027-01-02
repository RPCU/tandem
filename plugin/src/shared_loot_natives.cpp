// One loot for every player (tandem/loot.hpp; docs/architecture/loot.md,
// "Shared loot"): `TandemShelf` static functions and its structs, declared on
// the script side in scripts/tandem/SharedLootNatives.reds: keep the two in
// sync (tools/check-natives.py reads every pair). The script says what our
// copy of a thing holds (Look, Item, Stat, See) and does what comes back
// (Want); the shelf says it to the session and hears the others. Game thread,
// but for Hides, which the loot window asks from the UI's.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "log.hpp"
#include "mods.hpp"
#include "runtime.hpp"
#include "shared_loot.hpp"

#include "tandem/loot.hpp"

#include <RED4ext/Scripting/Natives/Generated/ent/EntityID.hpp>
#include <RedLib.hpp>

#include <chrono>
#include <cstdint>
#include <mutex>
#include <utility>
#include <vector>

namespace tandem::plugin {
namespace {
std::uint64_t NowUs() {
  return static_cast<std::uint64_t>(std::chrono::duration_cast<std::chrono::microseconds>(
                                        std::chrono::steady_clock::now().time_since_epoch())
                                        .count());
}

struct State {
  std::mutex lock;
  loot::Shelf shelf;
  proto::PlayerId you{};
  // The look under way, and what came of it.
  loot::Shelf::Look look;
  std::vector<loot::Shelf::Held> held;
  std::vector<loot::Shelf::Want> wants;
  std::vector<proto::LootKey> questions;
};
State &Shared() {
  static State s_state;
  return s_state;
}

proto::LootKey LootKeyOf(std::int32_t kind, std::uint64_t id) {
  return {.kind = static_cast<proto::LootKind>(kind), .id = id};
}
} // namespace

void HearSharedLoot(const proto::Message &message) {
  auto &shared = Shared();
  std::lock_guard _(shared.lock);
  if (const auto *list = std::get_if<proto::LootList>(&message)) {
    if (list->flags != 0)
      shared.questions.push_back(list->what);
    else
      shared.shelf.Hear(*list);
  } else if (const auto *taken = std::get_if<proto::LootTaken>(&message)) {
    shared.shelf.Hear(*taken, shared.you);
  }
}

// What to do to our copy of the thing just looked at.
struct TandemShelfWant {
  // 0 into our copy, 1 out of it, 2 its item takes the list's stats
  std::int32_t how{};
  Red::TweakDBID record; // none: not in our game (a mod)
  std::uint32_t seed{};
  std::int32_t quantity{};
  std::int32_t stats{};
};
static_assert(alignof(TandemShelfWant) <= 8, "the script VM aligns struct locals to 8");

// Our V lost a race for it: out of its pack again.
struct TandemShelfBack {
  Red::TweakDBID record;
  std::uint32_t seed{};
  std::int32_t quantity{};
  std::uint32_t winner{};
};
static_assert(alignof(TandemShelfBack) <= 8, "the script VM aligns struct locals to 8");

struct TandemShelf : Red::IScriptable {
  // False: the same session, in a new world (our game loaded a save).
  static bool Begin(std::uint32_t you, bool host) {
    auto &shared = Shared();
    std::lock_guard _(shared.lock);
    if (shared.you == you) {
      shared.shelf.NewWorld();
      return false;
    }
    shared.you = you;
    shared.questions.clear();
    shared.shelf.Begin(NowUs(), host);
    Flush(shared);
    return true;
  }
  static void End() {
    auto &shared = Shared();
    std::lock_guard _(shared.lock);
    shared.shelf.End(NowUs());
    shared.questions.clear();
    shared.you = 0;
  }
  // Host: what guests took from out of our world (loot::Shelf::Far), to our
  // save and back.
  static bool FarChanged() {
    auto &shared = Shared();
    std::lock_guard _(shared.lock);
    return shared.shelf.TakeFarChanged();
  }
  static Red::DynArray<std::uint64_t> Far() {
    auto &shared = Shared();
    std::lock_guard _(shared.lock);
    Red::DynArray<std::uint64_t> out;
    for (const auto value : shared.shelf.Far())
      out.EmplaceBack(value);
    return out;
  }
  static void SetFar(Red::DynArray<std::uint64_t> far_) {
    auto &shared = Shared();
    std::lock_guard _(shared.lock);
    shared.shelf.SetFar({far_.begin(), far_.end()});
  }

  // A look at our copy of a thing: whose word it is, then each item in it.
  static void Look(std::int32_t kind, std::uint64_t id, bool own, bool body, bool loose,
                   bool inReach) {
    auto &shared = Shared();
    std::lock_guard _(shared.lock);
    shared.look = {.what = LootKeyOf(kind, id),
                   .own = own,
                   .body = body,
                   .loose = loose,
                   .inReach = inReach,
                   .nowUs = NowUs()};
    shared.held.clear();
    shared.wants.clear();
  }
  // True: its stats are wanted too (Stat, each, next).
  static bool Item(Red::TweakDBID record, std::uint32_t seed, std::int32_t quantity,
                   bool everyones) {
    auto &shared = Shared();
    std::lock_guard _(shared.lock);
    if (quantity <= 0)
      return false;
    shared.held.push_back(
        {.stack = {.item = {record.value, seed, static_cast<std::uint32_t>(quantity)}, .stats = {}},
         .everyones = everyones});
    return shared.shelf.NeedsStats(shared.look.what, record.value, seed);
  }
  static void Stat(std::int32_t stat, float value) {
    auto &shared = Shared();
    std::lock_guard _(shared.lock);
    if (!shared.held.empty() && shared.held.back().stack.stats.size() < proto::kMaxLootStats)
      shared.held.back().stack.stats.push_back(
          {.stat = static_cast<std::uint16_t>(stat), .value = value});
  }
  // How many things are to be done to our copy (WantAt).
  static std::int32_t See() {
    auto &shared = Shared();
    std::lock_guard _(shared.lock);
    shared.wants = shared.shelf.See(shared.look, shared.held);
    Flush(shared);
    return static_cast<std::int32_t>(shared.wants.size());
  }
  // What it holds once they are done (a Look and its Items again).
  static void Settled() {
    auto &shared = Shared();
    std::lock_guard _(shared.lock);
    shared.shelf.Settled(shared.look.what, shared.held);
  }
  static TandemShelfWant WantAt(std::int32_t index) {
    auto &shared = Shared();
    std::lock_guard _(shared.lock);
    if (index < 0 || static_cast<std::size_t>(index) >= shared.wants.size())
      return {};
    const auto &want = shared.wants[static_cast<std::size_t>(index)];
    const bool give = want.how == loot::Shelf::Want::How::Give;
    return {.how = static_cast<std::int32_t>(want.how),
            .record = give ? Red::TweakDBID(ModRecords::Get().Resolve(
                                 mods::Kind::Item, want.stack.item.record, {}, 0))
                           : Red::TweakDBID(want.stack.item.record),
            .seed = give ? want.stack.item.seed : want.ourSeed,
            .quantity = static_cast<std::int32_t>(want.stack.item.quantity),
            .stats = static_cast<std::int32_t>(want.stack.stats.size())};
  }
  static std::int32_t WantStat(std::int32_t index, std::int32_t stat) {
    const auto said = StatOf(index, stat);
    return said.stat;
  }
  static float WantValue(std::int32_t index, std::int32_t stat) {
    return StatOf(index, stat).value;
  }

  static Red::DynArray<TandemShelfBack> TakeBacks() {
    auto &shared = Shared();
    std::lock_guard _(shared.lock);
    Red::DynArray<TandemShelfBack> out;
    for (const auto &back : shared.shelf.TakeBacks())
      out.EmplaceBack(TandemShelfBack{.record = Red::TweakDBID(back.item.record),
                                      .seed = back.item.seed,
                                      .quantity = static_cast<std::int32_t>(back.item.quantity),
                                      .winner = back.winner});
    return out;
  }
  // Host: the placed things guests ask about, by their entity.
  static Red::DynArray<Red::EntityID> TakeQuestions() {
    auto &shared = Shared();
    std::lock_guard _(shared.lock);
    Red::DynArray<Red::EntityID> out;
    for (const auto &what : std::exchange(shared.questions, {}))
      if (what.kind == proto::LootKind::Placed)
        out.EmplaceBack(Red::EntityID(what.id));
    return out;
  }
  // Host: our world has no such thing now: the list guests left of it in an
  // earlier session, or "none of ours" (told as an addition of nothing).
  static void Absent(Red::EntityID entity) {
    auto &shared = Shared();
    {
      std::lock_guard _(shared.lock);
      if (shared.shelf.OfferFar({.kind = proto::LootKind::Placed, .id = entity.hash})) {
        Flush(shared);
        return;
      }
    }
    Runtime::Get().SubmitLoot(
        proto::LootList{.what = {.kind = proto::LootKind::Placed, .id = entity.hash},
                        .flags = proto::kLootAdd,
                        .stacks = {}});
  }

  // 0 not asked about, 1 asked, 2 our copy holds the list, 3 no answer: our
  // own copy (loot::Shelf::State).
  static std::int32_t StateOf(std::int32_t kind, std::uint64_t id) {
    auto &shared = Shared();
    std::lock_guard _(shared.lock);
    return static_cast<std::int32_t>(shared.shelf.StateOf(LootKeyOf(kind, id)));
  }
  // Whether to look at it now: 0 no, 1 yes, 2 yes, in V's reach.
  static std::int32_t LookAt(std::int32_t kind, std::uint64_t id, float metres) {
    auto &shared = Shared();
    std::lock_guard _(shared.lock);
    return static_cast<std::int32_t>(
        loot::LookAt(metres, shared.shelf.SettledAt(LootKeyOf(kind, id))));
  }
  // What it holds is not shown yet: the list is on its way.
  static bool Hides(std::int32_t kind, std::uint64_t id) {
    auto &shared = Shared();
    std::lock_guard _(shared.lock);
    return shared.shelf.Hides(LootKeyOf(kind, id), NowUs());
  }
  // How many stacks of its list are left (-1: no list here).
  static std::int32_t Left(std::int32_t kind, std::uint64_t id) {
    auto &shared = Shared();
    std::lock_guard _(shared.lock);
    const auto *known = shared.shelf.Known(LootKeyOf(kind, id));
    return known ? static_cast<std::int32_t>(known->size()) : -1;
  }
  static float FellFrom(bool held, bool ammo, float metres, float sinceFall) {
    return loot::FellFrom(held, ammo, metres, sinceFall);
  }

  RTTI_IMPL_TYPEINFO(TandemShelf);
  RTTI_IMPL_ALLOCATOR();

private:
  static void Flush(State &shared) {
    for (auto &word : shared.shelf.TakeWords()) {
      if (const auto *list = std::get_if<proto::LootList>(&word))
        log::Debug("loot: thing {}:{:x}: we say {} stack(s) (flags {:#x})",
                   static_cast<int>(list->what.kind), list->what.id, list->stacks.size(),
                   list->flags);
      else if (const auto *taken = std::get_if<proto::LootTaken>(&word))
        log::Info("loot: our V took {:#x} x{} of thing {}:{:x}", taken->item.record,
                  taken->item.quantity, static_cast<int>(taken->what.kind), taken->what.id);
      Runtime::Get().SubmitLoot(std::move(word));
    }
  }
  static proto::TradeStat StatOf(std::int32_t index, std::int32_t stat) {
    auto &shared = Shared();
    std::lock_guard _(shared.lock);
    if (index < 0 || static_cast<std::size_t>(index) >= shared.wants.size())
      return {};
    const auto &stats = shared.wants[static_cast<std::size_t>(index)].stack.stats;
    return stat >= 0 && static_cast<std::size_t>(stat) < stats.size()
               ? stats[static_cast<std::size_t>(stat)]
               : proto::TradeStat{};
  }
};
} // namespace tandem::plugin

RTTI_DEFINE_CLASS(tandem::plugin::TandemShelfWant, "TandemShelfWant", {
  RTTI_PROPERTY(how);
  RTTI_PROPERTY(record);
  RTTI_PROPERTY(seed);
  RTTI_PROPERTY(quantity);
  RTTI_PROPERTY(stats);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemShelfBack, "TandemShelfBack", {
  RTTI_PROPERTY(record);
  RTTI_PROPERTY(seed);
  RTTI_PROPERTY(quantity);
  RTTI_PROPERTY(winner);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemShelf, "TandemShelf", {
  RTTI_METHOD(Begin);
  RTTI_METHOD(End);
  RTTI_METHOD(FarChanged);
  RTTI_METHOD(Far);
  RTTI_METHOD(SetFar);
  RTTI_METHOD(Look);
  RTTI_METHOD(Item);
  RTTI_METHOD(Stat);
  RTTI_METHOD(See);
  RTTI_METHOD(Settled);
  RTTI_METHOD(WantAt);
  RTTI_METHOD(WantStat);
  RTTI_METHOD(WantValue);
  RTTI_METHOD(TakeBacks);
  RTTI_METHOD(TakeQuestions);
  RTTI_METHOD(Absent);
  RTTI_METHOD(StateOf);
  RTTI_METHOD(LookAt);
  RTTI_METHOD(Hides);
  RTTI_METHOD(Left);
  RTTI_METHOD(FellFrom);
});
