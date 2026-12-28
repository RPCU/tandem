// See handle_watch.hpp. Measured on 2.51 (offline); hashes from the address
// library.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "guarded.hpp"
#include "handle_watch.hpp"

#include "tandem/session.hpp"

#include <RED4ext/ISerializable.hpp>
#include <RED4ext/RTTITypes.hpp>

#include <windows.h>

#include <array>
#include <atomic>
#include <cstdint>
#include <cstring>
#include <format>
#include <intrin.h>
#include <memory>
#include <string_view>
#include <utility>

namespace tandem::plugin::engine {
namespace {
constexpr std::string_view kFeature = feature::kTrace;
// A Handle's release (0x140288DE0, 71586 calls in the exe): strong count at the
// counter's +0, weak at +4; the last one destroys the object.
constexpr std::uint32_t kReleaseHandle = 1228612078;
// The same of a pointer that is no ISerializable's (0x1402A20E0, 9198 calls): it
// answers whether it was the last, its caller destroys.
constexpr std::uint32_t kReleaseShared = 2816742918;
// What gives a counter back to the allocator (0x14028DA70), once no weak
// reference is left.
constexpr std::uint32_t kFreeCounter = 3174633806;
struct Code {
  std::uint32_t hash;
  std::uint32_t offset;
  const char *bytes; // hex, no relative operands
  const char *what;
};
constexpr Code kCode[] = {
    // push rbx; sub rsp,30h; mov rdx,[rcx+8]; mov rbx,rcx
    {kReleaseHandle, 0x00, "40534883ec30488b5108488bd9", "a handle's release"},
    // push rbx; sub rsp,20h; mov rdx,[rcx+8]; mov rbx,rcx
    {kReleaseShared, 0x00, "40534883ec20488b5108488bd9", "a shared pointer's release"},
    // sub rsp,38h; mov r9,rcx
    {kFreeCounter, 0x00, "4883ec384c8bc9", "what frees a handle's counter"},
};

struct Counter {
  std::atomic<std::uint32_t> strong, weak;
};
static_assert(sizeof(Counter) == 8 && std::atomic<std::uint32_t>::is_always_lock_free);
struct Pointer {
  void *instance;
  Counter *counter;
};
using ReleaseHandle = void (*)(Pointer *);
using ReleaseShared = bool (*)(Pointer *);
using FreeCounter = void (*)(Counter *);
ReleaseHandle g_handle = nullptr;
ReleaseShared g_shared = nullptr;
FreeCounter g_free = nullptr;
void *g_handleTarget = nullptr, *g_sharedTarget = nullptr;

// A counter whose last strong reference went: a weak one of ours keeps it.
struct Kept {
  Counter *counter = nullptr;
  const void *object = nullptr;
  std::uint64_t type = 0; // the class's name; 0: a shared pointer's
  const void *from = nullptr;
  std::uint32_t thread = 0;
  std::uint64_t atUs = 0;
};
struct Slot {
  std::atomic_flag busy;
  Kept kept;
};
constexpr std::size_t kSlots = 1u << 19, kPerFrame = kSlots / 64;
std::unique_ptr<Slot[]> g_slots;
std::atomic<std::uint64_t> g_next{0}, g_caught{0}, g_late{0};
constexpr std::uint64_t kSaid = 40; // reports with their stack, each kind
constexpr std::uint32_t kGone = 0x80000000u;

struct Held {
  explicit Held(Slot &slot) : slot(slot) {
    while (slot.busy.test_and_set(std::memory_order_acquire))
      YieldProcessor();
  }
  ~Held() { slot.busy.clear(std::memory_order_release); }
  Slot &slot;
};

std::string Where(const void *at) {
  HMODULE module = nullptr;
  char path[MAX_PATH]{};
  if (!GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS |
                              GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                          static_cast<const char *>(at), &module) ||
      !GetModuleFileNameA(module, path, MAX_PATH))
    return std::format("{}", at);
  const char *slash = std::strrchr(path, '\\');
  return std::format("{}+{:#x}", slash ? slash + 1 : path,
                     reinterpret_cast<std::uintptr_t>(at) -
                         reinterpret_cast<std::uintptr_t>(module));
}

std::string Stack() {
  void *frames[28]{};
  const auto count = RtlCaptureStackBackTrace(1, 28, frames, nullptr);
  std::string text;
  for (std::uint16_t i = 0; i < count; ++i)
    text += (i ? " < " : "") + Where(frames[i]);
  return text;
}

std::string Told(const Kept &kept) {
  return std::format("{} {} let go for the last time {:.3f} s ago on thread {} from {}",
                     kept.type ? RED4ext::CName(kept.type).ToString() : "a shared pointer's",
                     kept.object, static_cast<double>(net::NowUs() - kept.atUs) / 1e6, kept.thread,
                     Where(kept.from));
}

// Ours let go; the counter goes back as the engine gives it back. (An object
// brought back to life meanwhile only loses our weak reference.)
void Drop(const Kept &kept) {
  if (!kept.counter)
    return;
  const auto strong = kept.counter->strong.load(std::memory_order_relaxed);
  if (strong >= kGone) {
    const auto n = g_late.fetch_add(1, std::memory_order_relaxed) + 1;
    if (n <= kSaid)
      log::Warn("handle watch: released {} time(s) too often, by code of its own: {}", 0u - strong,
                Told(kept));
  }
  if (kept.counter->weak.fetch_sub(1) == 1)
    g_free(kept.counter);
}

void Keep(const Pointer &pointer, const void *from, bool handle) {
  Kept kept{.counter = pointer.counter,
            .object = pointer.instance,
            .from = from,
            .thread = GetCurrentThreadId(),
            .atUs = net::NowUs()};
  if (handle && pointer.instance)
    if (auto *type = static_cast<RED4ext::ISerializable *>(pointer.instance)->GetType())
      kept.type = type->GetName().hash;
  pointer.counter->weak.fetch_add(1);
  auto &slot = g_slots[g_next.fetch_add(1, std::memory_order_relaxed) % kSlots];
  {
    Held _(slot);
    std::swap(slot.kept, kept);
  }
  Drop(kept);
}

// A release of what has no reference left: said, and not done (it would write
// into a counter that is free, or another object's by now).
void Caught(const Pointer &pointer, std::uint32_t strong, bool handle) {
  const auto n = g_caught.fetch_add(1, std::memory_order_relaxed) + 1;
  if (n > kSaid)
    return;
  Kept found;
  for (std::size_t i = 0; i < kSlots && !found.counter; ++i) {
    auto &slot = g_slots[i];
    if (slot.kept.counter != pointer.counter)
      continue;
    Held _(slot);
    if (slot.kept.counter == pointer.counter)
      found = slot.kept;
  }
  log::Warn("handle watch: a {} released with no reference left (count {:#x}, object {}) on thread "
            "{}: {}",
            handle ? "handle" : "shared pointer", strong, pointer.instance, GetCurrentThreadId(),
            found.counter ? Told(found) : "not among those kept");
  log::Warn("handle watch: by {}", Stack());
}

// True: not to be done.
bool Watch(const Pointer *pointer, const void *from, bool handle) {
  if (!pointer->counter)
    return false;
  const auto strong = pointer->counter->strong.load(std::memory_order_relaxed);
  if (strong == 1)
    Keep(*pointer, from, handle);
  else if (strong == 0 || strong >= kGone) {
    Caught(*pointer, strong, handle);
    return true;
  }
  return false;
}

// alone: nothing: a test probe, only with handle_watch = on.
void DetourHandle(Pointer *pointer) {
  if (!Watch(pointer, _ReturnAddress(), true))
    g_handle(pointer);
}
// alone: nothing: a test probe, only with handle_watch = on.
bool DetourShared(Pointer *pointer) {
  return !Watch(pointer, _ReturnAddress(), false) && g_shared(pointer);
}

int Nibble(char c) {
  if (c >= '0' && c <= '9')
    return c - '0';
  return c >= 'a' && c <= 'f' ? c - 'a' + 10 : -1;
}

// Whether the code there is the one measured (said when not).
bool CodeMatches(const Code &code) {
  const auto base = FindAddress(kFeature, code.what, code.hash);
  if (!base)
    return false;
  std::array<std::uint8_t, 32> bytes{};
  const auto size = std::strlen(code.bytes) / 2;
  const auto at = base + code.offset;
  bool same = size <= bytes.size() && InGameImage(at) && InGameImage(at + size - 1) &&
              CopyOut(reinterpret_cast<const void *>(at), bytes.data(), size);
  for (std::size_t i = 0; same && i < size; ++i)
    same = bytes[i] == (Nibble(code.bytes[2 * i]) << 4 | Nibble(code.bytes[2 * i + 1]));
  if (!same)
    FeatureOff(kFeature, std::format("{} differs from 2.51 at +0x{:X} (or another mod's hook)",
                                     code.what, code.offset));
  return same;
}
} // namespace

std::string InstallHandleWatch(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle,
                               bool asked) {
  if (!asked)
    return "off";
  bool ok = true;
  for (const auto &code : kCode)
    ok = CodeMatches(code) && ok; // every mismatch named
  if (!ok)
    return "off (code differs from 2.51)";
  const auto release = FindAddress(kFeature, "a handle's release", kReleaseHandle);
  const auto shared = FindAddress(kFeature, "a shared pointer's release", kReleaseShared);
  g_free = Find<FreeCounter>(kFeature, "what frees a handle's counter", kFreeCounter);
  g_slots = std::make_unique<Slot[]>(kSlots);
  g_handleTarget = reinterpret_cast<void *>(release);
  g_sharedTarget = reinterpret_cast<void *>(shared);
  if (!sdk->hooking->Attach(handle, g_handleTarget, reinterpret_cast<void *>(&DetourHandle),
                            reinterpret_cast<void **>(&g_handle)))
    g_handleTarget = nullptr;
  if (!sdk->hooking->Attach(handle, g_sharedTarget, reinterpret_cast<void *>(&DetourShared),
                            reinterpret_cast<void **>(&g_shared)))
    g_sharedTarget = nullptr;
  const auto said = std::format("handles {}, shared pointers {}", g_handleTarget ? "on" : "off",
                                g_sharedTarget ? "on" : "off");
  log::Info("handle watch: {}", said);
  return said;
}

void RemoveHandleWatch(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  if (g_handleTarget)
    sdk->hooking->Detach(handle, g_handleTarget);
  if (g_sharedTarget)
    sdk->hooking->Detach(handle, g_sharedTarget);
  g_handleTarget = g_sharedTarget = nullptr;
}

void RunHandleWatch() {
  if (!g_handleTarget && !g_sharedTarget)
    return;
  static std::size_t s_at = 0;
  for (std::size_t i = 0; i < kPerFrame; ++i) {
    auto &slot = g_slots[s_at];
    s_at = (s_at + 1) % kSlots;
    Kept wrong;
    {
      Held _(slot);
      if (slot.kept.counter && slot.kept.counter->strong.load(std::memory_order_relaxed) >= kGone)
        std::swap(wrong, slot.kept);
    }
    Drop(wrong);
  }
  static std::uint64_t s_saidUs = net::NowUs(), s_last = 0;
  const auto now = net::NowUs();
  if (now - s_saidUs < 10'000'000)
    return;
  const auto next = g_next.load(std::memory_order_relaxed);
  const auto rate = static_cast<double>(next - s_last) * 1e6 / static_cast<double>(now - s_saidUs);
  log::Info("handle watch: {:.0f} objects a second let go, each kept about {:.1f} s; {} released "
            "with no reference left, {} found so later",
            rate, rate > 0 ? static_cast<double>(kSlots) / rate : 0.0, g_caught.load(),
            g_late.load());
  s_saidUs = now;
  s_last = next;
}
} // namespace tandem::plugin::engine
