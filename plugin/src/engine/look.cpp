// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../degradations.hpp"
#include "../log.hpp"
#include "access.hpp"
#include "look.hpp"

#include "tandem/puppet_rules.hpp"

#include <RED4ext/ResourcePath.hpp>
#include <RED4ext/Scripting/Natives/Generated/world/RuntimeSystemEntityAppearanceChanger.hpp>
#include <RedLib.hpp>

#include <format>
#include <functional>
#include <map>
#include <memory>
#include <mutex>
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
  Span<AppearanceKey> none{nullptr, nullptr};
  Span<AppearanceKey> wanted{pending->keys.Data(), pending->keys.Data() + pending->keys.Size()};
  const auto count = static_cast<std::int32_t>(pending->keys.Size());
  const auto id = entity->entityID.hash;
  // The change is asynchronous: the keys live until it says it is done.
  const std::function<void()> done = [pending, id] {
    log::Info("look: entity {:x} dressed ({} keys)", id, pending->keys.Size());
  };
  g_schedule(changer, target, &none, &wanted, done, 0);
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
std::map<std::uint64_t, std::uint64_t> g_applied;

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

std::uint64_t HashOf(const RED4ext::DynArray<AppearanceKey> &keys) {
  std::uint64_t hash = kHashSeed;
  for (const auto &key : keys)
    hash = Mix(Mix(hash, key.resource.hash), key.definition.hash);
  return hash;
}

// `pending`'s keys on `entity`, unless it wears a look already: the same one
// is kept (0), another is refused (puppets::kLookWearsAnother: its body is
// built again). The look is remembered once the engine has it.
std::int32_t Wear(const RED4ext::Handle<RED4ext::ent::Entity> &entity, std::uint64_t hash,
                  std::shared_ptr<PendingChange> pending) {
  const auto id = entity->entityID.hash;
  const auto worn = g_applied.find(id);
  const bool wears = worn != g_applied.end();
  switch (puppets::RelookStep(wears, wears ? worn->second : 0, hash)) {
  case puppets::Relook::Keep:
    return 0;
  case puppets::Relook::Rebuild:
    log::Info("look: entity {:x} wears another look: not given this one on top", id);
    return puppets::kLookWearsAnother;
  case puppets::Relook::Schedule:
    break;
  }
  const auto scheduled = Schedule(entity, std::move(pending));
  if (scheduled >= 0)
    g_applied[id] = hash;
  return scheduled;
}
} // namespace

bool CheckLooks() {
  g_schedule = Find<ScheduleChange>(feature::kLooks, "the appearance changer's schedule",
                                    kScheduleAppearanceChange);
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

std::int32_t ScheduleLook(const RED4ext::Handle<RED4ext::ent::Entity> &entity,
                          const std::vector<proto::AppearanceKey> &keys) {
  if (!entity || keys.empty())
    return -1;
  auto pending = std::make_shared<PendingChange>();
  for (const auto &key : keys) {
    AppearanceKey k{};
    k.resource.hash = key.resource;
    k.definition = RED4ext::CName(key.definition);
    pending->keys.EmplaceBack(k);
  }
  return Wear(entity, HashOf(keys), std::move(pending));
}

void ForgetLook(std::uint64_t entity) { g_applied.erase(entity); }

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
