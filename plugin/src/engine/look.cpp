// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../degradations.hpp"
#include "../log.hpp"
#include "access.hpp"
#include "guarded.hpp"
#include "look.hpp"
#include "lookkind.hpp"

#include "tandem/puppet_rules.hpp"

#include <RED4ext/ResourcePath.hpp>
#include <RED4ext/Scripting/Natives/Generated/world/RuntimeSystemEntityAppearanceChanger.hpp>
#include <RED4ext/SharedSpinLock.hpp>
#include <RedLib.hpp>

#include <algorithm>
#include <array>
#include <atomic>
#include <cstring>
#include <format>
#include <functional>
#include <map>
#include <memory>
#include <mutex>
#include <optional>
#include <shared_mutex>
#include <string>
#include <string_view>

namespace tandem::plugin::engine {
namespace {
// world::EntityAppearanceChangeParameter::Key: one appearance part.
struct AppearanceKey {
  RED4ext::ResourcePath resource; // 00
  RED4ext::CName definition;      // 08
};
static_assert(sizeof(AppearanceKey) == 0x10);

template <class T> struct Span {
  T *begin;
  T *end;
};

// AppearanceChangeSystem_ChangeAppearance2 (Codeware's name for the hash):
// (changer, entity, old keys, new keys, on done, I/O priority).
constexpr std::uint32_t kScheduleAppearanceChange = 386815609;
using ScheduleChange = void (*)(RED4ext::world::RuntimeSystemEntityAppearanceChanger *,
                                RED4ext::WeakHandle<RED4ext::ent::Entity> &, Span<AppearanceKey> *,
                                Span<AppearanceKey> *, const std::function<void()> &,
                                std::uint32_t);

// gameuiICharacterCustomizationState virtual slots (byte offsets in its
// vtable), the ones NCO dressed remote players with on 2.5. Not in RTTI:
// each slot is compared with the function it holds on 2.50, named by its
// address-library hash (read in the exe's vtable of
// gameuiCharacterCustomizationState, 0x14324eb28; the RTTI native
// IsBodyGenderMale, 0x142a23578, is `call [rax+0x120]`). A vtable with
// another function in any of the four turns "look keys" off before a slot
// is called. IsBodyGenderMale is also checked against what the game says.
// Measured again on 2.51: the vtable (0x14494EEF0) holds the same four
// hashes in the same slots (0x1430D0AC0, 0x1430D1030, 0x1430D11F0,
// 0x1430D13B0; no jump stubs), with the same arguments and key entries.
// (Their changed offsets +0x78…+0x88 are stack slots, not the state's.)
// The schedule (386815609, 0x14176E470 on 2.51) takes the same six
// arguments, the callback still an MSVC std::function (impl at +0x38).
constexpr std::size_t kIsBodyGenderMale = 0x120;
constexpr std::size_t kGetHeadKeys = 0x190;
constexpr std::size_t kGetBodyKeys = 0x1A0;
constexpr std::size_t kGetArmsKeys = 0x1B0;
struct SlotCheck {
  std::size_t offset;
  std::uint32_t hash; // of the function in that slot on 2.50 and 2.51
  const char *what;
  std::uintptr_t address; // in this game (CheckLooks), 0 when not found
};
SlotCheck g_slots[] = {
    {kIsBodyGenderMale, 4921241, "the state's IsBodyGenderMale", 0}, // 0x14075b594
    {kGetHeadKeys, 3766105236, "the state's head keys getter", 0},   // 0x14075c9f8
    {kGetBodyKeys, 56573295, "the state's body keys getter", 0},     // 0x1409ce0b8
    {kGetArmsKeys, 110771572, "the state's arms keys getter", 0},    // 0x14075bfb8
};
ScheduleChange g_schedule = nullptr; // CheckLooks

using IsMaleFn = bool (*)(const void *);
using GetKeysFn = bool (*)(const void *, RED4ext::CName group, bool thirdPerson,
                           RED4ext::DynArray<AppearanceKey> &);

template <class Fn> Fn Slot(const void *object, std::size_t offset) {
  const auto *vtable = *reinterpret_cast<void *const *const *>(object);
  return reinterpret_cast<Fn>(vtable[offset / sizeof(void *)]);
}

// The groups that make a whole third-person V: head, body, arms. `arms`: the
// arms group (puppets::ArmsGroup: the arm cyberware worn, holstered); one
// the state gives no keys for is the plain arms (fallback "arms look").
void CollectKeys(const void *state, bool male, std::string_view arms,
                 RED4ext::DynArray<AppearanceKey> &keys) {
  const auto head = Slot<GetKeysFn>(state, kGetHeadKeys);
  const auto body = Slot<GetKeysFn>(state, kGetBodyKeys);
  const auto armsKeys = Slot<GetKeysFn>(state, kGetArmsKeys);
  for (const char *group : {"TPP", "face", "hairs"})
    head(state, group, true, keys);
  if (male)
    head(state, "beards", true, keys);
  for (const char *group : {"TPP_Body", "breast", "lifted_feet", "flat_feet"})
    body(state, group, true, keys);
  const auto before = keys.Size();
  const std::string group(arms.empty() ? "holstered_default" : arms);
  armsKeys(state, RED4ext::CName(group.c_str()), true, keys);
  if (keys.Size() == before && group != "holstered_default") {
    Degradations::Get().Fallback(
        "arms look",
        std::format("no third-person keys for the arms group {}: the plain arms", group));
    armsKeys(state, "holstered_default", true, keys);
  }
  armsKeys(state, "nails", true, keys);
}

// What the asynchronous change reads until it is done.
struct PendingChange {
  RED4ext::DynArray<AppearanceKey> keys;
  RED4ext::Handle<RED4ext::game::ui::ICharacterCustomizationState> state;
  // What it takes off, and set once it is done (on the engine's thread).
  RED4ext::DynArray<AppearanceKey> old;
  std::atomic<bool> done{false};
};
} // namespace

namespace {
// Whether the state's vtable holds the measured functions in the four slots.
// Game thread; compared once per vtable.
bool SlotsMatch(const void *object) {
  static const std::uintptr_t *s_seen = nullptr;
  static bool s_ok = false;
  const auto *vtable = *reinterpret_cast<const std::uintptr_t *const *>(object);
  if (vtable == s_seen)
    return s_ok;
  s_seen = vtable;
  s_ok = InGameImage(reinterpret_cast<std::uintptr_t>(vtable));
  std::size_t differs = 0;
  for (const auto &slot : g_slots)
    if (s_ok && (!slot.address || vtable[slot.offset / sizeof(void *)] != slot.address)) {
      s_ok = false;
      differs = slot.offset;
    }
  if (!s_ok)
    FeatureOff(feature::kLookKeys,
               std::format("the customization state's vtable is not the one measured on 2.51 "
                           "(slot +0x{:X})",
                           differs));
  return s_ok;
}

bool UsableState(const RED4ext::Handle<RED4ext::game::ui::ICharacterCustomizationState> &state,
                 bool male) {
  if (!FeatureIsOn(feature::kLookKeys))
    return false;
  if (!state) {
    log::Warn("look: no customization state");
    return false;
  }
  const auto *type = state->GetType();
  if (!type || type->GetName() != RED4ext::CName("gameuiCharacterCustomizationState")) {
    log::Warn("look: not a character customization state");
    return false;
  }
  const void *raw = state.GetPtr();
  if (!SlotsMatch(raw))
    return false;
  if (Slot<IsMaleFn>(raw, kIsBodyGenderMale)(raw) != male) {
    log::Error("look: the state's vtable is not the one measured (IsBodyGenderMale disagrees), "
               "not used");
    return false;
  }
  return true;
}

std::int32_t Schedule(const RED4ext::Handle<RED4ext::ent::Entity> &entity,
                      std::shared_ptr<PendingChange> pending) {
  if (!FeatureIsOn(feature::kLooks) || !g_schedule)
    return -1;
  auto *changer = Red::GetRuntimeSystem<Red::world::RuntimeSystemEntityAppearanceChanger>();
  if (!changer) {
    log::Warn("look: no appearance changer");
    return -1;
  }
  RED4ext::WeakHandle<RED4ext::ent::Entity> target = entity;
  Span<AppearanceKey> old{pending->old.Data(), pending->old.Data() + pending->old.Size()};
  Span<AppearanceKey> wanted{pending->keys.Data(), pending->keys.Data() + pending->keys.Size()};
  const auto count = static_cast<std::int32_t>(pending->keys.Size());
  const auto id = entity->entityID.hash;
  // The change is asynchronous: the keys live until it says it is done.
  const std::function<void()> done = [pending, id] {
    pending->done = true;
    log::Info("look: entity {:x} dressed ({} keys)", id, pending->keys.Size());
  };
  g_schedule(changer, target, &old, &wanted, done, 0);
  log::Info("look: {} keys scheduled on entity {:x}", count, id);
  return count;
}

// The look each entity wears: the hash of the keys scheduled on it (game
// thread only). The schedule is given no old keys, so it only adds: on 2.51
// (0x14176E470) it makes one job per old key and one per new key, and the
// game's own callers fill the old list with the keys to take off (0x1431FA941:
// a head group's keys, from the state's getter, into the old or the new list
// by a flag). A second, different look on the same entity would be worn over
// the first (puppets::RelookStep).
// The keys themselves for a player's look (empty for a state's), and the change
// that put its last ones on.
struct WornLook {
  std::uint64_t hash;
  std::vector<proto::AppearanceKey> keys;
  std::shared_ptr<PendingChange> change;
};
std::map<std::uint64_t, WornLook> g_applied;
// The parts on each entity beside its look that change while it lives
// (ScheduleParts, game thread), by which they are.
struct WornParts {
  std::vector<proto::AppearanceKey> keys;
  std::shared_ptr<PendingChange> change;
};
std::map<std::pair<std::uint64_t, Parts>, WornParts> g_parts;
// The shape each entity's morph target manager was asked for (game thread).
std::map<std::uint64_t, std::vector<proto::ShapePart>> g_shaped;

std::uint64_t Mix(std::uint64_t hash, std::uint64_t value) {
  return (hash ^ value) * 0x100000001B3;
}
constexpr std::uint64_t kHashSeed = 0xCBF29CE484222325;

std::uint64_t HashOf(const std::vector<proto::AppearanceKey> &keys) {
  std::uint64_t hash = kHashSeed;
  for (const auto &key : keys)
    hash = Mix(Mix(hash, key.resource), key.definition);
  return hash;
}

// The keys whose resource is an appearance (lookkind.hpp); nothing while one
// still loads: asked again.
std::optional<std::vector<proto::AppearanceKey>>
Wearable(const std::vector<proto::AppearanceKey> &keys) {
  std::vector<proto::AppearanceKey> out;
  bool waits = false; // (every one asked for at once)
  for (const auto &key : keys) {
    const auto piece = PieceOf(key.resource);
    waits = waits || piece == puppets::Piece::Wait;
    if (piece == puppets::Piece::Wear)
      out.push_back(key);
  }
  if (waits)
    return std::nullopt;
  return out;
}

void Release(const std::vector<proto::AppearanceKey> &keys) {
  for (const auto &key : keys)
    ReleasePiece(key.resource);
}

std::uint64_t HashOf(const RED4ext::DynArray<AppearanceKey> &keys) {
  std::uint64_t hash = kHashSeed;
  for (const auto &key : keys)
    hash = Mix(Mix(hash, key.resource.hash), key.definition.hash);
  return hash;
}

void Fill(const std::vector<proto::AppearanceKey> &from, RED4ext::DynArray<AppearanceKey> &to) {
  for (const auto &key : from) {
    AppearanceKey k{};
    k.resource.hash = key.resource;
    k.definition = RED4ext::CName(key.definition);
    to.EmplaceBack(k);
  }
}

// The arms of the look `worn` exchanged for the other's on the body it is on
// (puppets::ArmsAlone); None: not possible. puppets::kLookArmsOut: a drawn arm
// is on it; kLookLoading: the last change is not done: ask again.
std::optional<std::int32_t> SwapArms(const RED4ext::Handle<RED4ext::ent::Entity> &entity,
                                     WornLook &worn, std::uint64_t hash,
                                     const std::vector<proto::AppearanceKey> &keys) {
  const auto swap = puppets::ArmsAlone(worn.keys, keys);
  if (!swap)
    return std::nullopt;
  if (const auto drawn = g_parts.find({entity->entityID.hash, Parts::Arms});
      drawn != g_parts.end()) {
    if (!drawn->second.keys.empty())
      return puppets::kLookArmsOut;
    if (!drawn->second.change->done)
      return puppets::kLookLoading;
  }
  if (worn.change && !worn.change->done)
    return puppets::kLookLoading;
  auto pending = std::make_shared<PendingChange>();
  Fill(swap->off, pending->old);
  Fill(swap->on, pending->keys);
  const auto scheduled = Schedule(entity, pending);
  if (scheduled < 0)
    return std::nullopt;
  worn = {hash, keys, std::move(pending)};
  log::Info("look: entity {:x}: its arms alone are others, {} keys for {}, on the same body",
            entity->entityID.hash, swap->on.size(), swap->off.size());
  return scheduled;
}

// For the log: which keys (their place in the look, resource:definition) one
// look has and the other has not.
std::string Differs(const std::vector<proto::AppearanceKey> &worn,
                    const std::vector<proto::AppearanceKey> &wanted) {
  if (worn.empty() || wanted.empty())
    return {};
  std::string out;
  const auto say = [&](char sign, const auto &look, const auto &other) {
    for (std::size_t i = 0; i < look.size(); ++i)
      if (!std::ranges::contains(other, look[i]))
        out += std::format(" {}{}/{:x}:{:x}", sign, i, look[i].resource, look[i].definition);
  };
  say('-', worn, wanted);
  say('+', wanted, worn);
  return std::format(" ({} keys, then {}:{})", worn.size(), wanted.size(),
                     out.empty() ? " the same, in another order" : out);
}

// `pending`'s keys on `entity`, unless it wears a look already: the same one
// is kept (0; under other names too, SameLook), another is refused (puppets::kLookWearsAnother: its
// body is built again) unless its arms alone differ (SwapArms). The look is remembered once the
// engine has it.
std::int32_t Wear(const RED4ext::Handle<RED4ext::ent::Entity> &entity, std::uint64_t hash,
                  std::shared_ptr<PendingChange> pending,
                  const std::vector<proto::AppearanceKey> &keys = {}) {
  const auto id = entity->entityID.hash;
  const auto worn = g_applied.find(id);
  const bool wears = worn != g_applied.end();
  switch (puppets::RelookStep(wears, wears ? worn->second.hash : 0, hash)) {
  case puppets::Relook::Keep:
    return 0;
  case puppets::Relook::Rebuild:
    if (puppets::SameLook(worn->second.keys, keys)) {
      worn->second.hash = hash;
      return 0;
    }
    if (const auto swapped = SwapArms(entity, worn->second, hash, keys))
      return *swapped;
    log::Info("look: entity {:x} wears another look: not given this one on top{}", id,
              Differs(worn->second.keys, keys));
    return puppets::kLookWearsAnother;
  case puppets::Relook::Schedule:
    break;
  }
  const auto scheduled = Schedule(entity, pending);
  if (scheduled >= 0)
    g_applied[id] = {hash, keys, std::move(pending)};
  return scheduled;
}

// ---- the shape: the state's morph targets (research appearance.md §13.501) ----

// gameuiCustomizationMorph (censorship first) and gameuiCustomizationGroup,
// by the RTTI; the state's arrays of groups by the code that puts a group's
// morphs on a body (its virtual slots +0x1C8, +0x1D0, +0x1D8).
struct Morph {
  std::uint8_t censorship[0x10];
  std::uint64_t region;
  std::uint64_t target;
};
constexpr std::uint32_t kMorphSize = 0x20, kMorphRegion = 0x10, kMorphTarget = 0x18;
static_assert(sizeof(Morph) == kMorphSize && __builtin_offsetof(Morph, region) == kMorphRegion &&
              __builtin_offsetof(Morph, target) == kMorphTarget);
struct MorphArray {
  const Morph *entries;
  std::uint32_t capacity;
  std::uint32_t size;
};
struct Group {
  std::uint64_t name;
  std::uint8_t appearances[0x10];
  MorphArray morphs;
};
constexpr std::uint32_t kGroupSize = 0x28, kGroupMorphs = 0x18;
static_assert(sizeof(Group) == kGroupSize && __builtin_offsetof(Group, morphs) == kGroupMorphs);
constexpr std::size_t kStateLock = 0x40, kHeadGroups = 0x70, kBodyGroups = 0x80, kArmsGroups = 0x90;
// (state, its array of groups, a name, third person): the group of that name
// there, or of the name its perspectives give it (a woman's
// `holstered_default` is `holstered_default_tpp`); null: none.
using GroupOf = const Group *(*)(const void *, const void *, std::uint64_t, bool);
constexpr std::uint32_t kGroupLookup = 816722662; // 0x1430D1C40
GroupOf g_groupOf = nullptr;                      // CheckLookShape
struct ShapeCode {
  const char *what;
  std::uint32_t hash;
  std::size_t offset;
  std::uint8_t bytes[8];
  std::size_t size;
};
constexpr ShapeCode kShapeCode[] = {
    // lea rdx, [rbp+0x70]; lea rbx, [rax+0x18]
    {"the head morphs' groups", 699868017, 0x30, {0x48, 0x8D, 0x55, 0x70}, 4},
    {"the head morphs' array", 699868017, 0x50, {0x48, 0x8D, 0x58, 0x18}, 4},
    {"the head morphs' lock", 699868017, 0x20, {0x48, 0x83, 0xC1, 0x40}, 4},
    {"the body morphs' groups", 867181453, 0x30, {0x48, 0x8D, 0x95, 0x80, 0, 0, 0}, 7},
    {"the arms morphs' groups", 897786770, 0x30, {0x48, 0x8D, 0x95, 0x90, 0, 0, 0}, 7},
    // mov rax, [rcx+0xA0] (its perspectives); add rax, 0x28 (a group)
    {"the group lookup", kGroupLookup, 0, {0x48, 0x8B, 0x81, 0xA0, 0, 0, 0}, 7},
    {"the group lookup's step", kGroupLookup, 0x55, {0x48, 0x83, 0xC0, 0x28}, 4},
};

struct GroupAsked {
  std::size_t array;
  std::uint64_t name;
};
struct RawShape {
  std::uint32_t count = 0;
  proto::ShapePart parts[proto::kMaxShapeParts] = {};
};

// The regions of these groups that have a target of their own. False:
// unreadable.
bool ReadShape(const std::uint8_t *state, const std::array<GroupAsked, 6> &asked, RawShape &out) {
  return Guarded<bool>(false, [&] {
    const auto none = RED4ext::CName("None").hash;
    for (const auto &group : asked) {
      const auto *found = g_groupOf(state, state + group.array, group.name, true);
      if (!found)
        continue;
      if (found->morphs.size > 64 || (found->morphs.size && !found->morphs.entries))
        return false;
      for (std::uint32_t i = 0; i < found->morphs.size; ++i) {
        const auto &morph = found->morphs.entries[i];
        bool have = !morph.region || !morph.target || morph.target == none;
        for (std::uint32_t k = 0; k < out.count; ++k)
          have = have || out.parts[k].region == morph.region;
        if (!have && out.count < proto::kMaxShapeParts)
          out.parts[out.count++] = {morph.region, morph.target};
      }
    }
    return true;
  });
}
} // namespace

bool CheckLooks() {
  g_schedule = Find<ScheduleChange>(feature::kLooks, "the appearance changer's schedule",
                                    kScheduleAppearanceChange);
  if (!CheckLookPieces())
    g_schedule = nullptr; // (said) never a look whose pieces are not known
  if (g_schedule)
    FeatureOn(feature::kLooks);
  bool keys = true;
  for (auto &slot : g_slots) {
    slot.address = FindAddress(feature::kLookKeys, slot.what, slot.hash);
    keys = slot.address && keys;
  }
  if (keys)
    FeatureOn(feature::kLookKeys);
  return g_schedule && keys;
}

std::vector<proto::AppearanceKey>
CollectLook(const RED4ext::Handle<RED4ext::game::ui::ICharacterCustomizationState> &state,
            bool male, std::string_view arms) {
  if (!UsableState(state, male))
    return {};
  RED4ext::DynArray<AppearanceKey> keys;
  CollectKeys(state.GetPtr(), male, arms, keys);
  std::vector<proto::AppearanceKey> out;
  for (const auto &key : keys)
    out.push_back({key.resource.hash, key.definition.hash});
  return out;
}

std::vector<proto::AppearanceKey>
CollectDrawn(const RED4ext::Handle<RED4ext::game::ui::ICharacterCustomizationState> &state,
             bool male, const std::vector<std::string> &groups) {
  std::vector<proto::AppearanceKey> out;
  if (groups.empty() || groups.front().empty() || !UsableState(state, male))
    return out;
  RED4ext::DynArray<AppearanceKey> keys;
  const void *raw = state.GetPtr();
  for (const auto &group : groups)
    Slot<GetKeysFn>(raw, kGetArmsKeys)(raw, RED4ext::CName(group.c_str()), true, keys);
  for (const auto &key : keys) {
    const proto::AppearanceKey k{key.resource.hash, key.definition.hash};
    if (std::ranges::find(out, k) == out.end() && out.size() < proto::kMaxDrawnKeys)
      out.push_back(k);
  }
  return out;
}

std::int32_t ScheduleLook(const RED4ext::Handle<RED4ext::ent::Entity> &entity,
                          const std::vector<proto::AppearanceKey> &asked) {
  if (!entity || asked.empty() || !FeatureIsOn(feature::kLooks))
    return -1;
  const auto wearable = Wearable(asked);
  if (!wearable)
    return puppets::kLookLoading;
  const auto &keys = *wearable;
  if (keys.empty())
    return -1;
  auto pending = std::make_shared<PendingChange>();
  Fill(keys, pending->keys);
  const auto scheduled = Wear(entity, HashOf(keys), std::move(pending), keys);
  Release(keys);
  return scheduled;
}

std::int32_t ScheduleParts(const RED4ext::Handle<RED4ext::ent::Entity> &entity, Parts which,
                           const std::vector<proto::AppearanceKey> &asked) {
  if (!entity || !FeatureIsOn(feature::kLooks))
    return -1;
  const auto wearable = Wearable(asked);
  if (!wearable)
    return kPartsBusy;
  const auto &keys = *wearable;
  if (keys.empty() && !asked.empty())
    return -1;
  const std::pair id{entity->entityID.hash, which};
  const auto worn = g_parts.find(id);
  if (worn == g_parts.end() ? keys.empty() : worn->second.keys == keys)
    return 0;
  // (Its look's own arms still on their way: a drawn one's come after them.)
  if (const auto look = g_applied.find(entity->entityID.hash);
      look != g_applied.end() && look->second.change && !look->second.change->done)
    return kPartsBusy;
  auto pending = std::make_shared<PendingChange>();
  if (worn != g_parts.end()) {
    if (!worn->second.change->done)
      return kPartsBusy;
    Fill(worn->second.keys, pending->old);
  }
  Fill(keys, pending->keys);
  const auto scheduled = Schedule(entity, pending);
  if (scheduled >= 0)
    g_parts[id] = {keys, std::move(pending)};
  Release(keys);
  return scheduled;
}

void ForgetLook(std::uint64_t entity) {
  for (const auto which : {Parts::Arms, Parts::Feet})
    g_parts.erase({entity, which});
  g_applied.erase(entity);
  g_shaped.erase(entity);
}

bool CheckLookShape() {
  const auto f = feature::kLookShape;
  bool ok = ClassSizeIs(f, "gameuiCustomizationGroup", kGroupSize);
  ok = PropertyAt(f, "gameuiCustomizationGroup", "name", 0) && ok;
  ok = PropertyAt(f, "gameuiCustomizationGroup", "morphs", kGroupMorphs) && ok;
  ok = ClassSizeIs(f, "gameuiCustomizationMorph", kMorphSize) && ok;
  ok = PropertyAt(f, "gameuiCustomizationMorph", "regionName", kMorphRegion) && ok;
  ok = PropertyAt(f, "gameuiCustomizationMorph", "targetName", kMorphTarget) && ok;
  const auto lookup = FindAddress(f, "the state's lookup of a group", kGroupLookup);
  ok = lookup && ok;
  for (const auto &code : kShapeCode) {
    const auto at = FindAddress(f, code.what, code.hash);
    ok = at && ok;
    std::array<std::uint8_t, 8> bytes{};
    if (at &&
        (!InGameImage(at + code.offset + bytes.size()) ||
         !CopyOut(reinterpret_cast<const void *>(at + code.offset), bytes.data(), code.size) ||
         std::memcmp(bytes.data(), code.bytes, code.size) != 0)) {
      FeatureOff(
          f, std::format("{} is not the code measured on 2.51 (+0x{:X})", code.what, code.offset));
      ok = false;
    }
  }
  if (!ok)
    return false;
  g_groupOf = reinterpret_cast<GroupOf>(lookup);
  FeatureOn(f);
  return true;
}

std::vector<proto::ShapePart>
CollectShape(const RED4ext::Handle<RED4ext::game::ui::ICharacterCustomizationState> &state,
             bool male, std::string_view arms) {
  if (!FeatureIsOn(feature::kLookShape) || !g_groupOf || !UsableState(state, male))
    return {};
  auto *raw = reinterpret_cast<std::uint8_t *>(state.GetPtr());
  const std::string holstered(arms.empty() ? "holstered_default" : arms);
  // (Never the group "genitals", as in the look's keys.)
  const std::array<GroupAsked, 6> asked{{
      {kHeadGroups, RED4ext::CName("TPP").hash},
      {kHeadGroups, RED4ext::CName("face").hash},
      {kBodyGroups, RED4ext::CName("TPP_Body").hash},
      {kBodyGroups, RED4ext::CName("breast").hash},
      {kArmsGroups, RED4ext::CName(holstered.c_str()).hash},
      {kArmsGroups, RED4ext::CName("nails").hash},
  }};
  RawShape read;
  bool ok = false;
  {
    // The state's own lock, as its getters take it; nothing of the engine's
    // that waits is called under it (the lookup walks two arrays).
    auto &lock = *reinterpret_cast<RED4ext::SharedSpinLock *>(raw + kStateLock);
    std::shared_lock _(lock);
    ok = ReadShape(raw, asked, read);
  }
  if (!ok) {
    FeatureOff(feature::kLookShape, "the state's groups could not be read");
    return {};
  }
  return {read.parts, read.parts + read.count};
}

std::vector<proto::ShapePart> TakeShapeSteps(std::uint64_t entity,
                                             const std::vector<proto::ShapePart> &shape) {
  auto &worn = g_shaped[entity];
  auto steps = puppets::ShapeSteps(worn, shape);
  worn = shape;
  return steps;
}

std::int32_t
ApplyLook(const RED4ext::Handle<RED4ext::ent::Entity> &entity,
          const RED4ext::Handle<RED4ext::game::ui::ICharacterCustomizationState> &state,
          bool male) {
  if (!entity || !UsableState(state, male))
    return -1;
  auto pending = std::make_shared<PendingChange>();
  pending->state = state;
  CollectKeys(state.GetPtr(), male, "holstered_default", pending->keys);
  if (pending->keys.Size() == 0) {
    log::Warn("look: the state resolved no appearance keys");
    return 0;
  }
  const auto hash = HashOf(pending->keys);
  return Wear(entity, hash, std::move(pending));
}
} // namespace tandem::plugin::engine
