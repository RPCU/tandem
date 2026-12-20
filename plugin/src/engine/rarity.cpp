// An NPC body's rarity (rarity.hpp; docs/research/engine/combat.md §13.223,
// measured on 2.51 offline with tools/re, read-only; 2.50 alike).
//
// gamePuppet (0x618 bytes): +0x568 the stats system's handle (set when it
// attaches), +0x578 a DynArray of the rarity's modifiers put on it (its size
// at +0x584), +0x588 the rarity, +0x58C its NPCRarity record's id (a
// TweakDBID: GetNPCRarityRecord reads it, 0 none). The native
// GetNPCRarity reads +0x588; the apply (hash 1543507853) checks +0x58C and
// its length byte +0x590, reads the record, then puts each of its stat
// modifiers on the body by its entity id through the stats system at
// +0x568, listing them at +0x578. (2.50 read the record in a function of
// its own, hash 3567983931, called by the apply; 2.51 inlined it and
// dropped the hash.)
//
// The offsets are derived at startup, not compared (milestone 12, update
// resistance; tandem/codescan.hpp, engine-access.md "Derived offsets"):
// each is read out of the instruction the engine itself reads the field
// with, looked for in the first bytes of its function. A patch that moves
// a field, or the code reading it inside its function, keeps the feature
// on. What keeps a match on another instruction from passing: both reads
// of the record's id agree, its length byte is 4 bytes after it, the
// modifiers' DynArray holds its size 12 bytes in, and every field lies
// inside gamePuppet as RTTI sizes it. Anything else turns the feature off.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "rarity.hpp"
#include "tandem/codescan.hpp"

#include <RED4ext/RTTISystem.hpp>
#include <RED4ext/Scripting/Natives/entEntity.hpp>
#include <RED4ext/TweakDB.hpp>

#include <windows.h>

#include <cstring>
#include <format>
#include <optional>
#include <string>

namespace tandem::plugin::engine {
namespace {
constexpr auto kFeature = feature::kNpcRarity;

// Address-library hashes (2.51; the same on 2.50).
constexpr std::uint32_t kGetRarity = 2703957113;   // gamePuppet.GetNPCRarity's native
constexpr std::uint32_t kApplyRarity = 1543507853; // its record's stat modifiers onto the body

constexpr std::int32_t kNone = 9; // gamedataNPCRarity.Invalid

// gamePuppet's fields the feature reads and writes, as this game's code
// reads them (Derived).
struct Layout {
  std::uint32_t rarity{};  // gamedataNPCRarity (2.51: +0x588)
  std::uint32_t id{};      // its record's TweakDBID (+0x58C)
  std::uint32_t applied{}; // the DynArray of the modifiers put on (+0x578)
  std::uint32_t stats{};   // the stats system's handle (+0x568)
};
Layout g_layout;

// One offset out of the engine's code: `pattern` (hex, `??` the
// displacement) in the first `window` bytes of the function at `hash`
// (past a jump stub); `measured` its value on 2.51, logged when this game's
// differs. A pattern without `??` is an instruction that must be there.
struct Derived {
  std::uint32_t hash;
  std::uint32_t window;
  const char *pattern;
  std::uint32_t measured;
  const char *what;
};
constexpr Derived kDerived[] = {
    // mov eax,[rcx+X]: the rarity.
    {kGetRarity, 0x20, "8b81????????", 0x588, "the rarity's read"},
    // cmp dword [rcx+X],0: its record's id, tested.
    {kApplyRarity, 0x60, "83b9????????00", 0x58C, "the record id's test"},
    // mov r14,rcx: the body kept for the reads through r14 below.
    {kApplyRarity, 0x60, "4c8bf1", 0, "the body kept"},
    // cmp byte [rcx+X],0: the id's length byte.
    {kApplyRarity, 0x60, "80b9????????00", 0x590, "the record id's length"},
    // mov rdx,[rcx+X]: the id read for the record.
    {kApplyRarity, 0x60, "488b91????????", 0x58C, "the record id's read"},
    // lea rcx,[r14+X]: the list of its modifiers.
    {kApplyRarity, 0x260, "498d8e????????", 0x578, "the modifiers' list"},
    // mov rcx,[r14+X]: the stats system they go through.
    {kApplyRarity, 0x260, "498b8e????????", 0x568, "the stats system"},
};
enum : std::size_t { kReadRarity, kTestId, kKeptBody, kIdLength, kReadId, kList, kStats };

// gamedataNPCRarity's records, by value.
constexpr const char *kRecords[] = {"NPCRarity.Boss",   "NPCRarity.Elite",   "NPCRarity.MaxTac",
                                    "NPCRarity.Normal", "NPCRarity.Officer", "NPCRarity.Rare",
                                    "NPCRarity.Trash",  "NPCRarity.Weak"};

// The function behind a jump stub (a lone jmp rel32: 2.51 puts some
// address-library entries on one).
std::uintptr_t Follow(std::uintptr_t entry) {
  for (int i = 0; i < 4 && entry && *reinterpret_cast<const std::uint8_t *>(entry) == 0xE9; ++i)
    entry += 5 + *reinterpret_cast<const std::int32_t *>(entry + 1);
  return entry;
}

std::optional<std::uint32_t> DeriveOne(const Derived &derived) {
  const auto base = Follow(FindAddress(kFeature, derived.what, derived.hash));
  if (!base)
    return std::nullopt;
  if (!InGameImage(base + derived.window - 1)) {
    FeatureOff(kFeature, std::format("{}: its function is not in the game's image", derived.what));
    return std::nullopt;
  }
  const auto value = codescan::Derive(
      {reinterpret_cast<const std::uint8_t *>(base), derived.window}, derived.pattern);
  if (!value) {
    FeatureOff(kFeature, std::format("{} ({}) is not in its function's first 0x{:X} bytes, or is "
                                     "read there two ways",
                                     derived.what, derived.pattern, derived.window));
    return std::nullopt;
  }
  if (*value != derived.measured)
    log::Info("npc rarity: {} at +0x{:X} in this game (2.51: +0x{:X})", derived.what, *value,
              derived.measured);
  return value;
}

// This game's layout, from its code; none (the feature off, said why) when
// a read is missing or the reads disagree.
std::optional<Layout> DeriveLayout() {
  std::uint32_t found[std::size(kDerived)]{};
  bool ok = true;
  for (std::size_t i = 0; i < std::size(kDerived); ++i) {
    const auto value = DeriveOne(kDerived[i]);
    ok = value.has_value() && ok; // every miss named
    found[i] = value.value_or(0);
  }
  if (!ok)
    return std::nullopt;
  const Layout layout{.rarity = found[kReadRarity],
                      .id = found[kTestId],
                      .applied = found[kList],
                      .stats = found[kStats]};
  auto *puppet = RED4ext::CRTTISystem::Get()->GetClass("gamePuppet");
  const std::uint32_t size = puppet ? puppet->size : 0;
  std::string wrong;
  if (found[kReadId] != layout.id)
    wrong = std::format("the record's id is tested at +0x{:X} and read at +0x{:X}", layout.id,
                        found[kReadId]);
  else if (found[kIdLength] != layout.id + 4)
    wrong = std::format("the id's length byte at +0x{:X} is not 4 bytes after the id (+0x{:X})",
                        found[kIdLength], layout.id);
  else if (!size)
    wrong = "gamePuppet is not in RTTI";
  else
    for (const auto end :
         {layout.rarity + 4, layout.id + 8, layout.applied + 16, layout.stats + 16})
      if (end > size)
        wrong = std::format("a field ends at +0x{:X}, past gamePuppet's 0x{:X} bytes", end, size);
  if (!wrong.empty()) {
    FeatureOff(kFeature, wrong);
    return std::nullopt;
  }
  return layout;
}

using ApplyFn = void (*)(void *puppet);

ApplyFn Get() {
  static const ApplyFn s_apply = []() -> ApplyFn {
    const auto layout = DeriveLayout();
    // Called as void (gamePuppet *): its body, past any jump stub.
    const auto apply = Follow(Resolve(kApplyRarity));
    if (!layout || !apply)
      return nullptr;
    g_layout = *layout; // written once, before any caller can read it
    FeatureOn(kFeature);
    log::Info("npc rarity: on (gamePuppet +0x{:X} the rarity, +0x{:X} its record, derived from "
              "the game's code)",
              g_layout.rarity, g_layout.id);
    return reinterpret_cast<ApplyFn>(apply);
  }();
  return s_apply;
}

// No C++ objects with destructors in a __try function.
bool Apply(ApplyFn apply, void *puppet) {
  __try {
    apply(puppet);
    return true;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}
} // namespace

bool CheckRarity() { return Get() != nullptr; }

int SetRarity(RED4ext::ent::Entity *entity, std::int32_t rarity, std::string &why) {
  const auto apply = Get();
  if (!apply) {
    why = "the feature is off";
    return -1;
  }
  static auto *puppetClass = RED4ext::CRTTISystem::Get()->GetClass("gamePuppet");
  if (!entity || !puppetClass || !entity->GetType()->IsA(puppetClass)) {
    why = "not a puppet";
    return -1;
  }
  if (rarity < 0 || (rarity > 7 && rarity != kNone)) {
    why = std::format("no rarity {}", rarity);
    return -1;
  }
  RED4ext::TweakDBID record;
  if (rarity != kNone) {
    record = RED4ext::TweakDBID(kRecords[rarity]);
    RED4ext::Handle<RED4ext::IScriptable> found;
    auto *tweaks = RED4ext::TweakDB::Get();
    if (!tweaks || !tweaks->TryGetRecord(record, found) || !found) {
      why = std::format("no record {}", kRecords[rarity]);
      return -1;
    }
  }
  auto *base = reinterpret_cast<std::uint8_t *>(entity);
  auto &current = *reinterpret_cast<std::int32_t *>(base + g_layout.rarity);
  std::uint64_t currentId = 0;
  std::memcpy(&currentId, base + g_layout.id, sizeof(currentId));
  // (A record's id is its name's hash and length: TweakDB's offset beside
  // them is not compared.)
  constexpr std::uint64_t kKey = 0xFF'FFFF'FFFF;
  if (current == rarity && (currentId & kKey) == (record.value & kKey))
    return 0;
  current = rarity;
  std::memcpy(base + g_layout.id, &record.value, sizeof(record.value));
  // Its modifiers, when the body has none (it had no rarity when it
  // attached) and is attached (its stats system is there).
  const auto applied = *reinterpret_cast<const std::uint32_t *>(base + g_layout.applied + 0xC);
  const auto stats = *reinterpret_cast<const std::uintptr_t *>(base + g_layout.stats);
  if (rarity == kNone || applied != 0 || stats == 0)
    return 1;
  if (!Apply(apply, entity)) {
    why = "the engine's apply failed";
    return 1;
  }
  return 2;
}
} // namespace tandem::plugin::engine
