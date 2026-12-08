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
// dropped the hash.) The code of each is compared with what was measured:
// any difference turns the feature off.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "rarity.hpp"

#include <RED4ext/RTTISystem.hpp>
#include <RED4ext/Scripting/Natives/entEntity.hpp>
#include <RED4ext/TweakDB.hpp>

#include <windows.h>

#include <cstring>
#include <format>

namespace tandem::plugin::engine {
namespace {
constexpr auto kFeature = feature::kNpcRarity;

// Address-library hashes (2.51; the same on 2.50).
constexpr std::uint32_t kGetRarity = 2703957113;   // gamePuppet.GetNPCRarity's native
constexpr std::uint32_t kApplyRarity = 1543507853; // its record's stat modifiers onto the body

constexpr std::uint32_t kPuppetSize = 0x618;
constexpr std::uint32_t kStats = 0x568;       // the stats system's handle
constexpr std::uint32_t kAppliedSize = 0x584; // the DynArray at +0x578: its size
constexpr std::uint32_t kRarity = 0x588;      // gamedataNPCRarity
constexpr std::uint32_t kRarityId = 0x58C;    // its record's TweakDBID
constexpr std::int32_t kNone = 9;             // gamedataNPCRarity.Invalid

struct Code {
  std::uint32_t hash;
  std::uint32_t offset;
  const char *bytes; // hex, no relative operands
  const char *what;
};

// Measured on 2.51 (2.50: the record's checks at +0x06/+0x12 of hash
// 3567983931, the list at +0x2E and the stats system at +0xAC of the apply).
constexpr Code kCode[] = {
    // mov eax,[rcx+588h]: the rarity.
    {kGetRarity, 0x08, "8b8188050000", "the rarity's read"},
    // cmp dword [rcx+58Ch],0; mov r14,rcx … cmp byte [rcx+590h],0 … mov
    // rdx,[rcx+58Ch]: its record's id, read for the record.
    {kApplyRarity, 0x13, "83b98c05000000", "the rarity's apply"},
    {kApplyRarity, 0x1A, "4c8bf1", "the rarity's apply"},
    {kApplyRarity, 0x23, "80b99005000000", "the rarity's apply"},
    {kApplyRarity, 0x30, "488b918c050000", "the rarity's apply"},
    // lea rcx,[r14+578h]: the list of its modifiers; mov rcx,[r14+568h]:
    // the stats system they go through.
    {kApplyRarity, 0xB2, "498d8e78050000", "the rarity's apply"},
    {kApplyRarity, 0x215, "498b8e68050000", "the rarity's apply"},
};

// gamedataNPCRarity's records, by value.
constexpr const char *kRecords[] = {"NPCRarity.Boss",   "NPCRarity.Elite",   "NPCRarity.MaxTac",
                                    "NPCRarity.Normal", "NPCRarity.Officer", "NPCRarity.Rare",
                                    "NPCRarity.Trash",  "NPCRarity.Weak"};

int Nibble(char c) {
  if (c >= '0' && c <= '9')
    return c - '0';
  if (c >= 'a' && c <= 'f')
    return c - 'a' + 10;
  return -1;
}

// The function behind a jump stub (a lone jmp rel32: 2.51 puts some
// address-library entries on one).
std::uintptr_t Follow(std::uintptr_t entry) {
  for (int i = 0; i < 4 && entry && *reinterpret_cast<const std::uint8_t *>(entry) == 0xE9; ++i)
    entry += 5 + *reinterpret_cast<const std::int32_t *>(entry + 1);
  return entry;
}

bool CodeMatches(const Code &code) {
  const auto base = Follow(FindAddress(kFeature, code.what, code.hash));
  if (!base)
    return false;
  const auto *at = reinterpret_cast<const std::uint8_t *>(base + code.offset);
  std::size_t i = 0;
  for (const char *p = code.bytes; *p; p += 2, ++i) {
    const int high = Nibble(p[0]), low = p[1] ? Nibble(p[1]) : -1;
    if (high < 0 || low < 0 || at[i] != static_cast<std::uint8_t>(high << 4 | low)) {
      FeatureOff(kFeature,
                 std::format("{} differs from 2.51 at +0x{:X}", code.what, code.offset + i));
      return false;
    }
  }
  return true;
}

using ApplyFn = void (*)(void *puppet);

ApplyFn Get() {
  static const ApplyFn s_apply = []() -> ApplyFn {
    bool ok = ClassSizeIs(kFeature, "gamePuppet", kPuppetSize);
    for (const auto &code : kCode)
      ok = CodeMatches(code) && ok; // every mismatch named
    // Called as void (gamePuppet *): its body, past any jump stub.
    const auto apply = Follow(Resolve(kApplyRarity));
    if (!ok || !apply)
      return nullptr;
    FeatureOn(kFeature);
    log::Info("npc rarity: on (2.51: gamePuppet +0x{:X} the rarity, +0x{:X} its record)", kRarity,
              kRarityId);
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
  auto &current = *reinterpret_cast<std::int32_t *>(base + kRarity);
  std::uint64_t currentId = 0;
  std::memcpy(&currentId, base + kRarityId, sizeof(currentId));
  // (A record's id is its name's hash and length: TweakDB's offset beside
  // them is not compared.)
  constexpr std::uint64_t kKey = 0xFF'FFFF'FFFF;
  if (current == rarity && (currentId & kKey) == (record.value & kKey))
    return 0;
  current = rarity;
  std::memcpy(base + kRarityId, &record.value, sizeof(record.value));
  // Its modifiers, when the body has none (it had no rarity when it
  // attached) and is attached (its stats system is there).
  const auto applied = *reinterpret_cast<const std::uint32_t *>(base + kAppliedSize);
  const auto stats = *reinterpret_cast<const std::uintptr_t *>(base + kStats);
  if (rarity == kNone || applied != 0 || stats == 0)
    return 1;
  if (!Apply(apply, entity)) {
    why = "the engine's apply failed";
    return 1;
  }
  return 2;
}
} // namespace tandem::plugin::engine
