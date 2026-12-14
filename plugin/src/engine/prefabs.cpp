// Quest prefabs (engine-knowledge §13.111, read offline on the 2.50 exe with
// tools/re, the handler's place checked live on 2.50; every offset below
// re-read offline on the 2.51 exe, unchanged: §13.256; addresses are 2.51's,
// 2.50's in brackets).
//
//   questQuestsSystem (RTTI 0x300): +0x100 Handle<questQuestPrefabsHandler>
//     (made in the system's init: 0x142c3f8c6 [0x140697564]).
//   questQuestPrefabsHandler (RTTI 0xF0, a worldIQuestPrefabStateListener):
//     +0x30  SharedSpinLock, held by every change a phase makes
//     +0x60  SortedMap<GlobalNodeRef u64, i32>: keys (DynArray: +0x60
//            entries, +0x6C size), counts at +0x70: how many of our running
//            phases asked for each prefab (a phase's start counts up, inlined
//            at 0x142c597ba [0x1406996c0], its end down, 0x142c599d0
//            [0x140698f24]; at 0 the entry goes)
//     +0xB0  DynArray<{u64 GlobalNodeRef, u8 mode}> (16 bytes each: the
//            layout of questQuestPrefabsEntry, 0x10, which CDPR's cancelled
//            multiplayer replicated as questQuestsSystemReplicatedState.
//            replicatedQuestPrefabs): every prefab ever set and its mode now,
//            worldQuestPrefabLoadingMode {Disable 0, ForceLoad 1}
//     +0xC8  the world streaming system (worldRuntimeSystemWorldStreaming,
//            RTTI 0x3E0), which streams each prefab's sectors (sector
//            descriptors carry questPrefabNodeRef) in or out on its update.
//   SetMode(handler, GlobalNodeRef, mode): hash 660547284 (0x142c5a150, the
//     body, no jump stub [0x140699498]):
//     the entry's mode (added when new; nothing when it already has that
//     mode), then the pair queued for the streaming system (its own lock).
//     A phase's count going 0→1 calls it with ForceLoad, 1→0 with Disable;
//     the replicated state's apply (0x142c424d0 [0x142c9f548], MP leftover) calls it for
//     every pair it is given. Calling it ourselves is the same path.
//
//   A phase's end: hash 3229161081 (0x142c598c0): takes the lock (+0x30, the
//     engine's spin lock 4056026290 called at +0x28), counts each of its
//     prefabs down in the keys (+0x60 entries, +0x6C size, 8 bytes each; read
//     at +0x15A) and calls SetMode (at +0x1B9) on the same handler.
//
// Game thread only. Reads are guarded (SEH) and sized; the layout checks:
// at startup the RTTI sizes and the engine's own reads of every offset we
// read (kReads, SetMode's and a phase end's code, and their calls); at the
// first use the class of the object at +0x100 and at +0xC8
// (ISerializable::GetNativeType).

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "prefabs.hpp"

#include <RED4ext/GameEngine.hpp>
#include <RED4ext/RTTISystem.hpp>
#include <RED4ext/SharedSpinLock.hpp>

#include <windows.h>

#include <algorithm>
#include <cstring>
#include <format>

namespace tandem::plugin::engine {
namespace {
constexpr std::uint32_t kSetMode = 660547284;
constexpr std::size_t kSystemSize = 0x300, kSystemHandler = 0x100;
constexpr std::size_t kHandlerSize = 0xF0, kHandlerLock = 0x30, kHandlerCounts = 0x60,
                      kHandlerModes = 0xB0, kHandlerStreaming = 0xC8;
constexpr std::size_t kEntrySize = 0x10, kStreamingSize = 0x3E0;
constexpr std::uint32_t kMaxEntries = 8192;
constexpr std::uint8_t kDisable = 0, kForceLoad = 1;

// The engine's own reads of the handler's fields we read (2.51; no relative
// operand in them).
constexpr std::uint32_t kPhaseEnd = 3229161081, kSpinLock = 4056026290;
constexpr std::size_t kEndLockCall = 0x28, kEndSetModeCall = 0x1B9;
struct Bytes {
  const char *what;
  std::uint32_t hash;
  std::size_t offset;
  const char *hex;
};
constexpr Bytes kReads[] = {
    // mov rdx,[rcx+0B0h]; mov r13,rcx; mov r8d,[rcx+0BCh]: the modes'
    // entries and size.
    {"SetMode (the modes)", kSetMode, 0x12, "488b91b00000004c8be9448b81bc000000"},
    // shl r9,4 … cmp [rax],rbx: 16-byte entries, the prefab first.
    {"SetMode (16-byte entries)", kSetMode, 0x29, "49c1e104"},
    {"SetMode (the entry's prefab)", kSetMode, 0x35, "483918"},
    // mov edx,[rcx+0B8h]: the modes' capacity.
    {"SetMode (the modes' capacity)", kSetMode, 0x71, "8b91b8000000"},
    // cmp [rax+8],sil … mov [rax+8],sil: the entry's mode byte.
    {"SetMode (the entry's mode)", kSetMode, 0x105, "40387008"},
    {"SetMode (the entry's mode set)", kSetMode, 0x10B, "40887008"},
    // mov rcx,[r13+0C8h]: the streaming system the pair is queued for.
    {"SetMode (the streaming system)", kSetMode, 0x120, "498b8dc8000000"},
    // add rcx,30h, then the spin lock's call (kEndLockCall): the lock.
    {"a phase's end (the lock)", kPhaseEnd, 0x18, "4883c130"},
    // mov r8d,[r13+6Ch]; mov r14d,[rsp+80h]; mov rax,[r13+60h];
    // sub r8d,r14d; dec r8d; shl r8,3; lea rcx,[rax+r14*8]: the keys of
    // the prefabs our phases hold (entries +0x60, size +0x6C, 8 bytes each).
    {"a phase's end (the held prefabs)", kPhaseEnd, 0x15A,
     "458b456c448bb42480000000498b4560452bc641ffc849c1e0034a8d0cf0"},
};

using SetModeFn = void (*)(void *handler, std::uint64_t prefab, std::uint8_t mode);

struct ArrayHead {
  std::uintptr_t entries;
  std::uint32_t capacity;
  std::uint32_t size;
};
struct ModeEntry {
  std::uint64_t prefab;
  std::uint8_t mode;
  std::uint8_t pad[7];
};
static_assert(sizeof(ModeEntry) == kEntrySize);

// ---- guarded reads (no C++ objects with destructors in __try functions) ----

bool CopyOut(const void *from, void *to, std::size_t size) {
  __try {
    std::memcpy(to, from, size);
    return true;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}

template <class T> bool ReadAt(std::uintptr_t address, T &value) {
  if (address < 0x10000 || address > 0x00007FFFFFFFFFF0)
    return false;
  return CopyOut(reinterpret_cast<const void *>(address), &value, sizeof(T));
}

RED4ext::CClass *NativeTypeOf(void *object) {
  __try {
    return static_cast<RED4ext::ISerializable *>(object)->GetNativeType();
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return nullptr;
  }
}

// CheckPrefabs (the first frame): the RTTI sizes and SetMode.
SetModeFn g_setMode = nullptr;
bool g_startupOk = false;
// What was found at the check: the handler, or why not.
bool g_checked = false;
bool g_ok = false;
std::string g_why = "not checked yet";

void *QuestsSystem() {
  auto *engine = RED4ext::CGameEngine::Get();
  auto *type = RED4ext::CRTTISystem::Get()->GetClass("questIQuestsSystem");
  if (!engine || !engine->framework || !engine->framework->gameInstance || !type)
    return nullptr;
  return engine->framework->gameInstance->GetSystem(type);
}

// Every size, so the log names each mismatch at once.
bool SizesMatch() {
  const auto f = feature::kPrefabs;
  bool ok = ClassSizeIs(f, "questQuestsSystem", kSystemSize);
  ok = ClassSizeIs(f, "questQuestPrefabsHandler", kHandlerSize) && ok;
  ok = ClassSizeIs(f, "questQuestPrefabsEntry", kEntrySize) && ok;
  ok = ClassSizeIs(f, "worldRuntimeSystemWorldStreaming", kStreamingSize) && ok;
  return ok;
}

int Nibble(char c) {
  if (c >= '0' && c <= '9')
    return c - '0';
  if (c >= 'a' && c <= 'f')
    return c - 'a' + 10;
  return -1;
}

// A stretch of the engine's code as measured.
bool Same(const Bytes &bytes) {
  const auto base = FindAddress(feature::kPrefabs, bytes.what, bytes.hash);
  const std::size_t n = std::strlen(bytes.hex) / 2;
  if (!base || !InGameImage(base + bytes.offset + n - 1))
    return false;
  const auto *at = reinterpret_cast<const std::uint8_t *>(base + bytes.offset);
  for (std::size_t i = 0; i < n; ++i) {
    const int high = Nibble(bytes.hex[2 * i]), low = Nibble(bytes.hex[2 * i + 1]);
    if (high < 0 || low < 0 || at[i] != static_cast<std::uint8_t>(high << 4 | low)) {
      log::Error("prefabs: {} differs from 2.51 at +0x{:X}", bytes.what, bytes.offset + i);
      return false;
    }
  }
  return true;
}

// Where the call (E8 rel32) at `at` lands.
std::uintptr_t CallTarget(std::uintptr_t at) {
  std::int32_t rel = 0;
  std::memcpy(&rel, reinterpret_cast<const void *>(at + 1), sizeof rel);
  return at + 5 + static_cast<std::uintptr_t>(static_cast<std::intptr_t>(rel));
}

// The handler's offsets as the engine's code reads them: "" when they are
// 2.51's, else what differs.
std::string ReadsDiffer() {
  const auto f = feature::kPrefabs;
  bool ok = true;
  for (const auto &bytes : kReads)
    ok = Same(bytes) && ok; // every mismatch named at once
  if (!ok)
    return "the engine's reads of the prefab handler differ from 2.51";
  const auto end = FindAddress(f, "a phase's end", kPhaseEnd);
  const auto spinLock = FindAddress(f, "the engine's spin lock", kSpinLock);
  const auto setMode = reinterpret_cast<std::uintptr_t>(g_setMode);
  if (!end || !spinLock || !setMode || !InGameImage(end + kEndSetModeCall + 4))
    return "a phase's end or the spin lock is not in this game";
  if (CallTarget(end + kEndLockCall) != spinLock)
    return "a phase's end does not take the handler's lock (+0x30) as on 2.51";
  if (CallTarget(end + kEndSetModeCall) != setMode)
    return "a phase's end does not call SetMode as on 2.51";
  return "";
}

// The handler of the quests system now (it lives as long as the game
// instance: looked up at each call, its class checked once).
void *Handler() {
  auto *system = QuestsSystem();
  std::uintptr_t handler = 0;
  if (!g_startupOk) {
    g_why = "its layouts or SetMode differ from 2.51 (said at startup)";
    return nullptr;
  }
  if (!system || !ReadAt(reinterpret_cast<std::uintptr_t>(system) + kSystemHandler, handler) ||
      !handler)
    return nullptr;
  if (!g_checked) {
    g_checked = true;
    auto *rtti = RED4ext::CRTTISystem::Get();
    std::uintptr_t streaming = 0;
    if (NativeTypeOf(reinterpret_cast<void *>(handler)) !=
        rtti->GetClass("questQuestPrefabsHandler"))
      g_why = "the quests system holds no questQuestPrefabsHandler where 2.51 has it";
    else if (!ReadAt(handler + kHandlerStreaming, streaming) || !streaming ||
             NativeTypeOf(reinterpret_cast<void *>(streaming)) !=
                 rtti->GetClass("worldRuntimeSystemWorldStreaming"))
      g_why = "the prefab handler does not lead to the world streaming system as on 2.51";
    else {
      g_ok = true;
      g_why = "as on 2.51";
    }
    if (g_ok)
      log::Info("prefabs: the quests system's prefab handler is as measured on 2.51");
    else
      FeatureOff(feature::kPrefabs, g_why);
    if (!g_ok)
      log::Error("prefabs: {}: quest prefabs are not shared (a guest cannot see the host's "
                 "quest interiors)",
                 g_why);
  }
  return g_ok ? reinterpret_cast<void *>(handler) : nullptr;
}

RED4ext::SharedSpinLock *LockOf(void *handler) {
  return reinterpret_cast<RED4ext::SharedSpinLock *>(reinterpret_cast<std::uintptr_t>(handler) +
                                                     kHandlerLock);
}

// The handler's arrays, copied (under its lock).
bool ReadModes(void *handler, std::vector<ModeEntry> &out) {
  ArrayHead head{};
  if (!ReadAt(reinterpret_cast<std::uintptr_t>(handler) + kHandlerModes, head) ||
      head.size > kMaxEntries || head.size > head.capacity)
    return false;
  out.resize(head.size);
  return head.size == 0 ||
         CopyOut(reinterpret_cast<const void *>(head.entries), out.data(), head.size * kEntrySize);
}
bool ReadHeld(void *handler, std::vector<std::uint64_t> &out) {
  ArrayHead head{};
  if (!ReadAt(reinterpret_cast<std::uintptr_t>(handler) + kHandlerCounts, head) ||
      head.size > kMaxEntries || head.size > head.capacity)
    return false;
  out.resize(head.size);
  return head.size == 0 || CopyOut(reinterpret_cast<const void *>(head.entries), out.data(),
                                   head.size * sizeof(std::uint64_t));
}
} // namespace

bool CheckPrefabs() {
  const bool sizes = SizesMatch();
  g_setMode = Find<SetModeFn>(feature::kPrefabs, "the prefab handler's SetMode", kSetMode);
  g_startupOk = sizes && g_setMode;
  if (g_startupOk) {
    const auto differ = ReadsDiffer();
    if (!differ.empty()) {
      FeatureOff(feature::kPrefabs, differ);
      g_startupOk = false;
    }
  }
  if (g_startupOk)
    FeatureOn(feature::kPrefabs);
  else
    log::Error("prefabs: quest prefabs are not shared (a guest cannot see the host's quest "
               "interiors)");
  return g_startupOk;
}

bool QuestPrefabsAvailable() { return Handler() != nullptr; }

bool QuestPrefabsOn(std::vector<std::uint64_t> &out) {
  out.clear();
  auto *handler = Handler();
  if (!handler)
    return false;
  std::vector<ModeEntry> modes;
  auto *lock = LockOf(handler);
  lock->Lock();
  const bool read = ReadModes(handler, modes);
  lock->Unlock();
  if (!read)
    return false;
  for (const auto &entry : modes)
    if (entry.mode == kForceLoad && entry.prefab != 0)
      out.push_back(entry.prefab);
  std::ranges::sort(out);
  out.erase(std::unique(out.begin(), out.end()), out.end());
  return true;
}

std::optional<QuestPrefabHere> QuestPrefabState(std::uint64_t prefab) {
  auto *handler = Handler();
  if (!handler)
    return std::nullopt;
  std::vector<ModeEntry> modes;
  std::vector<std::uint64_t> held;
  auto *lock = LockOf(handler);
  lock->Lock();
  const bool read = ReadModes(handler, modes) && ReadHeld(handler, held);
  lock->Unlock();
  if (!read)
    return std::nullopt;
  QuestPrefabHere here;
  for (const auto &entry : modes)
    if (entry.prefab == prefab)
      here.on = entry.mode == kForceLoad;
  here.held = std::ranges::find(held, prefab) != held.end();
  return here;
}

bool SetQuestPrefab(std::uint64_t prefab, bool on) {
  auto *handler = Handler();
  if (!handler || prefab == 0)
    return false;
  auto *lock = LockOf(handler);
  lock->Lock();
  g_setMode(handler, prefab, on ? kForceLoad : kDisable);
  lock->Unlock();
  return true;
}

std::string QuestPrefabsReport() {
  auto *handler = Handler();
  if (!handler)
    return std::format("prefabs: unavailable ({})", g_why);
  std::vector<ModeEntry> modes;
  std::vector<std::uint64_t> held;
  auto *lock = LockOf(handler);
  lock->Lock();
  const bool read = ReadModes(handler, modes) && ReadHeld(handler, held);
  lock->Unlock();
  if (!read)
    return "prefabs: the handler's arrays could not be read";
  const auto on =
      std::ranges::count_if(modes, [](const ModeEntry &entry) { return entry.mode == kForceLoad; });
  return std::format("prefabs: {} known to our quests, {} on, {} asked for by our own phases",
                     modes.size(), on, held.size());
}
} // namespace tandem::plugin::engine
