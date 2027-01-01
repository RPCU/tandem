// Engine access that fails soft: see access.hpp.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../degradations.hpp"
#include "../log.hpp"
#include "access.hpp"
#include "animation.hpp"
#include "armtint.hpp"
#include "communities.hpp"
#include "conversations.hpp"
#include "crowd.hpp"
#include "dissolve.hpp"
#include "guards.hpp"
#include "hooks.hpp"
#include "journal.hpp"
#include "lamps.hpp"
#include "lipsync.hpp"
#include "look.hpp"
#include "mappins.hpp"
#include "nodeprops.hpp"
#include "ownlook.hpp"
#include "physics.hpp"
#include "poses.hpp"
#include "posestream.hpp"
#include "prefabs.hpp"
#include "quests.hpp"
#include "radio_song.hpp"
#include "ragdoll.hpp"
#include "rarity.hpp"
#include "ride_frame.hpp"
#include "riders.hpp"
#include "scenelook.hpp"
#include "scenes.hpp"
#include "scenetest.hpp"
#include "slots.hpp"
#include "storychoices.hpp"
#include "turret.hpp"
#include "variants.hpp"
#include "vehiclemove.hpp"
#include "weather.hpp"
#include "workspots.hpp"
#include "worldstate.hpp"

#include <RED4ext/RTTISystem.hpp>

#include <windows.h>

#include <atomic>
#include <cstring>
#include <format>
#include <mutex>
#include <vector>

namespace tandem::plugin::engine {
namespace {
enum class State { On, Off, NotAsked };
struct Entry {
  std::string name;
  State state;
  std::string why;
};
// In the order first heard of: the summary's order.
std::mutex g_lock;
std::vector<Entry> g_features;
std::atomic_bool g_checked{false};

// The summary's order (a feature not listed here comes after these).
constexpr std::string_view kOrder[] = {
    feature::kMovement,
    feature::kClipLengths,
    feature::kLooks,
    feature::kLookKeys,
    feature::kLookShape,
    feature::kOwnLook,
    feature::kLookVariants,
    feature::kArmTint,
    feature::kThirdPerson,
    feature::kPoseStream,
    feature::kQuestNodes,
    feature::kQuestFreeze,
    feature::kPrefabs,
    feature::kWorldNodes,
    feature::kCommunitySwitch,
    feature::kWorkspots,
    feature::kPhysics,
    feature::kTransformGuard,
    feature::kDismembermentGuard,
    feature::kSlideGuard,
    feature::kDisposeGate,
    feature::kTrace,
    feature::kVehicleMove,
    feature::kRideFrame,
    feature::kEngineTime,
    feature::kBodySlots,
    feature::kBikeSeat,
    feature::kCrowdSpawners,
    feature::kRagdoll,
    feature::kActivityMarks,
    feature::kPoseData,
    feature::kSceneTest,
    feature::kScenePrivacy,
    feature::kSceneSections,
    feature::kSceneFades,
    feature::kConversationOptions,
    feature::kVehicleTeleportGuard,
    feature::kVehicleCameraGuard,
    feature::kRootOwnerGuard,
    feature::kPartsGuard,
    feature::kPartnerRiders,
    feature::kNpcRarity,
    feature::kKinematicForceGuard,
    feature::kTargetingGuard,
    feature::kHunterCount,
    feature::kPartnerHits,
    feature::kRainWetness,
    feature::kWeatherChange,
    feature::kVehicleLamps,
    feature::kLipsync,
    feature::kDissolve,
    feature::kVehicleTurretAim,
    feature::kRadioSongPosition,
    feature::kPropFilters,
};

// Under g_lock: the entries in the summary's order.
std::vector<const Entry *> Ordered() {
  std::vector<const Entry *> out;
  for (const auto name : kOrder)
    for (const auto &entry : g_features)
      if (entry.name == name)
        out.push_back(&entry);
  for (const auto &entry : g_features) {
    bool listed = false;
    for (const auto name : kOrder)
      listed = listed || entry.name == name;
    if (!listed)
      out.push_back(&entry);
  }
  return out;
}

// Under g_lock.
Entry *EntryOf(std::string_view feature) {
  for (auto &entry : g_features)
    if (entry.name == feature)
      return &entry;
  return nullptr;
}

RED4ext::CClass *ClassOf(const char *name) {
  auto *rtti = RED4ext::CRTTISystem::Get();
  return rtti ? rtti->GetClass(name) : nullptr;
}

// The byte MarkThirdPerson writes (natives.cpp): gamePuppetPS +0x72, not a
// property. Measured on 2.50 and again on 2.51 (research animation.md
// §13.284): the class is 0x78 bytes, the byte sits between the properties at
// +0x71 and +0x74, and the game's `GetTpp()` native reads it; MarkThirdPerson
// asks GetTpp once after its first write.
void CheckThirdPerson() {
  bool ok = ClassSizeIs(feature::kThirdPerson, "gamePuppetPS", 0x78);
  ok = PropertyAt(feature::kThirdPerson, "gamePuppetPS", "hasQuickHackBegunUpload", 0x71) && ok;
  ok = PropertyAt(feature::kThirdPerson, "gamePuppetPS", "hasAlternativeName", 0x74) && ok;
  auto *object = ClassOf("gameObject");
  if (!object || !object->GetProperty("persistentState")) {
    FeatureOff(feature::kThirdPerson, "gameObject has no persistentState property");
    ok = false;
  }
  if (ok)
    FeatureOn(feature::kThirdPerson);
}
} // namespace

std::uintptr_t Resolve(std::uint32_t hash) {
  using Resolver = std::uintptr_t (*)(std::uint32_t);
  static const Resolver s_resolve = [] {
    const auto module = GetModuleHandleW(L"RED4ext.dll");
    return module ? reinterpret_cast<Resolver>(GetProcAddress(module, "RED4ext_ResolveAddress"))
                  : nullptr;
  }();
  return s_resolve ? s_resolve(hash) : 0;
}

std::uintptr_t FindAddress(std::string_view feature, const char *what, std::uint32_t hash) {
  const auto address = Resolve(hash);
  if (!address)
    FeatureOff(feature,
               std::format("{} (hash {}) is not in this game's address library", what, hash));
  return address;
}

void FeatureOn(std::string_view feature) {
  std::lock_guard _(g_lock);
  if (!EntryOf(feature))
    g_features.push_back({std::string(feature), State::On, {}});
}

void FeatureOff(std::string_view feature, std::string_view reason) {
  {
    std::lock_guard _(g_lock);
    auto *entry = EntryOf(feature);
    if (entry && entry->state == State::Off)
      return;
    if (entry)
      *entry = {std::string(feature), State::Off, std::string(reason)};
    else
      g_features.push_back({std::string(feature), State::Off, std::string(reason)});
  }
  log::Error("engine: {} is off: {}", feature, reason);
  // Never silently (degradations.hpp): the player and the others are told,
  // and a core feature off means no session.
  Degradations::Get().Start(feature, reason);
}

void FeatureNotAsked(std::string_view feature, std::string_view why) {
  std::lock_guard _(g_lock);
  if (!EntryOf(feature))
    g_features.push_back({std::string(feature), State::NotAsked, std::string(why)});
}

void FeatureSwitchedOff(std::string_view feature, std::string_view why) {
  FeatureNotAsked(feature, why);
  // Unless it is off for a reason nobody chose (kept: Registry::Start).
  if (!FeatureIsOff(feature))
    Degradations::Get().Start(feature, why, true);
}

bool FeatureIsOff(std::string_view feature) {
  std::lock_guard _(g_lock);
  const auto *entry = EntryOf(feature);
  return entry && entry->state == State::Off;
}

bool FeatureIsOn(std::string_view feature) {
  std::lock_guard _(g_lock);
  const auto *entry = EntryOf(feature);
  return entry && entry->state == State::On;
}

bool ClassSizeIs(std::string_view feature, const char *type, std::uint32_t expected) {
  auto *found = ClassOf(type);
  if (found && found->size == expected)
    return true;
  FeatureOff(feature, found ? std::format("{} is 0x{:X} bytes, measured as 0x{:X} on 2.50", type,
                                          found->size, expected)
                            : std::format("class {} not found", type));
  // (FeatureOff keeps the first reason only: every mismatch is still named.)
  if (found)
    log::Error("layout check: {} is 0x{:X} bytes, measured as 0x{:X} on 2.50", type, found->size,
               expected);
  else
    log::Error("layout check: class {} not found", type);
  return false;
}

bool PropertyAt(std::string_view feature, const char *type, const char *property,
                std::uint32_t expected) {
  auto *found = ClassOf(type);
  const auto *field = found ? found->GetProperty(property) : nullptr;
  if (field && field->valueOffset == expected)
    return true;
  const auto reason = field ? std::format("{}.{} is at +0x{:X}, measured at +0x{:X} on 2.50", type,
                                          property, field->valueOffset, expected)
                            : std::format("{}.{} not found", type, property);
  FeatureOff(feature, reason);
  log::Error("layout check: {}", reason);
  return false;
}

bool InGameImage(std::uintptr_t address) {
  static const auto s_begin = reinterpret_cast<std::uintptr_t>(GetModuleHandleW(nullptr));
  static const auto s_end = [] {
    const auto *dos = reinterpret_cast<const IMAGE_DOS_HEADER *>(s_begin);
    const auto *nt = reinterpret_cast<const IMAGE_NT_HEADERS *>(s_begin + dos->e_lfanew);
    return s_begin + nt->OptionalHeader.SizeOfImage;
  }();
  return address >= s_begin && address < s_end;
}

namespace {
// Whether `size` bytes at `at` are committed memory that may be read.
bool Readable(std::uintptr_t at, std::size_t size) {
  MEMORY_BASIC_INFORMATION info{};
  if (!at || VirtualQuery(reinterpret_cast<const void *>(at), &info, sizeof info) != sizeof info)
    return false;
  const DWORD bad = PAGE_NOACCESS | PAGE_GUARD;
  const auto end = reinterpret_cast<std::uintptr_t>(info.BaseAddress) + info.RegionSize;
  return info.State == MEM_COMMIT && !(info.Protect & bad) && at + size <= end;
}

// Where the jump at `at` goes, 0 when `at` starts with none: `jmp rel32`,
// `jmp [rip+rel32]`, `mov rax, imm64; jmp rax` (the forms hooking libraries
// write).
std::uintptr_t JumpOf(std::uintptr_t at) {
  if (!Readable(at, 12))
    return 0;
  const auto *code = reinterpret_cast<const std::uint8_t *>(at);
  std::int32_t rel = 0;
  if (code[0] == 0xE9) {
    std::memcpy(&rel, code + 1, sizeof rel);
    return at + 5 + static_cast<std::uintptr_t>(static_cast<std::intptr_t>(rel));
  }
  if (code[0] == 0xFF && code[1] == 0x25) {
    std::memcpy(&rel, code + 2, sizeof rel);
    const auto slot = at + 6 + static_cast<std::uintptr_t>(static_cast<std::intptr_t>(rel));
    std::uintptr_t target = 0;
    if (Readable(slot, sizeof target))
      std::memcpy(&target, reinterpret_cast<const void *>(slot), sizeof target);
    return target;
  }
  if (code[0] == 0x48 && code[1] == 0xB8 && code[10] == 0xFF && code[11] == 0xE0) {
    std::uintptr_t target = 0;
    std::memcpy(&target, code + 2, sizeof target);
    return target;
  }
  return 0;
}
} // namespace

std::uintptr_t CodeOf(std::uintptr_t entry, int most) {
  for (int i = 0; i < most && InGameImage(entry); ++i) {
    const auto *code = reinterpret_cast<const std::uint8_t *>(entry);
    if (code[0] != 0xE9)
      break;
    std::int32_t rel = 0;
    std::memcpy(&rel, code + 1, sizeof rel);
    const auto target = entry + 5 + static_cast<std::uintptr_t>(static_cast<std::intptr_t>(rel));
    if (!InGameImage(target))
      break; // a hook: this function's code past its patch is the engine's
    entry = target;
  }
  return entry;
}

std::string HookedBy(std::uintptr_t at) {
  auto target = JumpOf(at);
  if (!target || InGameImage(target))
    return {};
  // Through the relays (a hooking library's trampoline pages, no module's).
  for (int i = 0; i < 4; ++i) {
    HMODULE module = nullptr;
    wchar_t path[MAX_PATH]{};
    if (GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS |
                               GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                           reinterpret_cast<LPCWSTR>(target), &module) &&
        GetModuleFileNameW(module, path, MAX_PATH)) {
      const wchar_t *base = path;
      for (const wchar_t *c = path; *c; ++c)
        if (*c == L'\\' || *c == L'/')
          base = c + 1;
      std::string name;
      for (; *base; ++base)
        name.push_back(*base < 128 ? static_cast<char>(*base) : '?');
      return name;
    }
    const auto next = JumpOf(target);
    if (!next)
      break;
    target = next;
  }
  return "unknown code";
}

void CheckAccess() {
  if (g_checked.load(std::memory_order_relaxed))
    return;
  // The game's classes are registered long before the first frame; were they
  // not, the checks wait for them (ten seconds of frames at most).
  static std::uint32_t s_waited = 0;
  if (!ClassOf("entEntity") && ++s_waited < 600)
    return;
  CheckMovement();
  CheckClipLengths();
  CheckLooks();
  CheckLookShape();
  CheckOwnLook();
  CheckLookVariants();
  CheckArmTint();
  CheckThirdPerson();
  CheckPoseStream();
  CheckQuests();
  CheckPrefabs();
  CheckWorldState();
  CheckCommunities();
  CheckWorkspots();
  CheckVehicleMove();
  CheckRideFrame();
  CheckPhysics();
  CheckDismembermentGuard();
  CheckSlideGuard();
  CheckVehicleTeleportGuard();
  CheckPartnerRiders();
  CheckDisposeGate();
  CheckBodySlots();
  CheckBikeSeat();
  CheckCrowdSpawners();
  CheckNodeProps();
  CheckRagdoll();
  CheckRarity();
  CheckWeather();
  CheckJournal();
  CheckLamps();
  CheckTurretAim();
  CheckRadioSong();
  CheckActivityMarks();
  CheckPoseData();
  CheckSceneTest();
  CheckScenePrivacy();
  CheckConversations();
  CheckStoryChoices();
  CheckLipsync();
  CheckDissolve();
  CheckSceneSections();
  CheckSceneFades();
  g_checked = true;
  const auto summary = AccessSummary();
  if (FeaturesOff().empty())
    log::Info("{}", summary);
  else
    log::Warn("{}", summary);
}

bool AccessChecked() { return g_checked.load(); }

std::string AccessSummary() {
  std::lock_guard _(g_lock);
  int on = 0, off = 0, notAsked = 0;
  std::string list;
  for (const auto *found : Ordered()) {
    const auto &entry = *found;
    if (!list.empty())
      list += ", ";
    list += entry.name;
    switch (entry.state) {
    case State::On:
      ++on;
      list += " on";
      break;
    case State::Off:
      ++off;
      list += std::format(" OFF ({})", entry.why);
      break;
    case State::NotAsked:
      ++notAsked;
      list += std::format(" not asked ({})", entry.why);
      break;
    }
  }
  return std::format("engine: {} features on, {} off{}{}: {}", on, off,
                     notAsked ? std::format(", {} not asked for", notAsked) : "",
                     g_checked.load() ? "" : " (not checked yet)", list);
}

std::string FeaturesOff() {
  std::lock_guard _(g_lock);
  std::string list;
  for (const auto *entry : Ordered())
    if (entry->state == State::Off)
      list += (list.empty() ? "" : ", ") + entry->name;
  return list;
}
} // namespace tandem::plugin::engine
