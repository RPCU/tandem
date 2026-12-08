// The physics backlog watch (docs/research/engine/time.md §13.100, measured
// on 2.50 with tools/re, read-only; re-measured offline on the 2.51 exe).
//
// The physics system (a global, not an RTTI class) has 256 scene slots: a
// generation byte each at +0x38, a buffered-command queue pointer each at
// +0x140, the scene pointers at +0x948; +0x08 is a bitmap of free slots, +0x28
// how many slots were ever used. A queue counts its entries at +0x40 (0x30
// bytes each from +0x88, room for 0xFFFF) and fills a 1 MiB arena from
// +0x300060 (bytes used at +0x80, bounded). The append bumps the count with
// no bound check; the physics update drains it every frame.
//
// Nothing here is called by name: the code that says so is compared byte for
// byte with what was measured, and any difference turns the watch off
// (PhysicsBacklog returns -1). On 2.51 the queue's append, the slot's queue
// and the slot check (2.50: hashes 3646232200, 3069123790, 3811643879) are
// inlined and gone from the address library: the slot's creation, which
// still has its hash, writes every offset the watch reads.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "physics.hpp"

#include <windows.h>

#include <cstddef>

namespace tandem::plugin::engine {
namespace {
// Address-library hashes (2.51).
constexpr std::uint32_t kPhysicsSystem = 3885377886; // the global holding the system
constexpr std::uint32_t kSlotCreate = 2330137828;    // system, take a slot, make its queue

constexpr std::uint32_t kSlots = 256;
constexpr std::uint32_t kFreeBitmap = 0x08, kSlotsUsed = 0x28, kQueues = 0x140;
constexpr std::uint32_t kEntryCount = 0x40;

// One stretch of a function's code as measured on 2.51 (no relative
// operands in it).
struct Code {
  std::uint32_t hash;
  std::uint32_t offset;
  const char *bytes; // hex
  const char *what;
};

// All in the slot's creation (0x1406A3580 on 2.51; 2.50: 0x140A0DDAC).
constexpr Code kCode[] = {
    // mov r9d,[r14+28]; lea r11,[r14+8]; cmp r9d,100h: the slots ever used at
    // +0x28, the free bitmap at +0x08, 256 slots.
    {kSlotCreate, 0x15, "458b4e284d8d5e084181f900010000", "slots"},
    // movzx eax,byte [r9+r14+38]: the generations at +0x38.
    {kSlotCreate, 0xD1, "430fb6443138", "slot generations"},
    // mov rsi,rax; mov edi,0FFFFh; mov [rax+40],ebp; lea rbx,[rax+88];
    // mov qword [rax+80],0: a new queue, its count at +0x40, 0xFFFF entries
    // from +0x88.
    {kSlotCreate, 0x106, "488bf0bfffff0000896840488d988800000048c7808000000000000000",
     "queue entries"},
    // add rbx,30h; sub rdi,1: entries of 0x30 bytes.
    {kSlotCreate, 0x12B, "4883c3304883ef01", "queue entry size"},
    // mov rcx,[r14+r12*8+140]: the queue pointers at +0x140.
    {kSlotCreate, 0x149, "4b8b8ce640010000", "slot -> queue"},
    // lea rcx,[rsi+88]; xor edx,edx; mov r8d,2FFFD0h: 0xFFFF entries of 0x30
    // bytes cleared.
    {kSlotCreate, 0x175, "488d8e8800000033d241b8d0ff2f00", "queue size"},
};

int Nibble(char c) {
  if (c >= '0' && c <= '9')
    return c - '0';
  if (c >= 'a' && c <= 'f')
    return c - 'a' + 10;
  return -1;
}

bool CodeMatches(const Code &code) {
  const auto base = Resolve(code.hash);
  if (!base) {
    log::Error("physics watch: {} (hash {}) not in this game's address list", code.what, code.hash);
    return false;
  }
  const auto *at = reinterpret_cast<const std::uint8_t *>(base + code.offset);
  std::size_t i = 0;
  for (const char *p = code.bytes; *p;) {
    const int high = Nibble(p[0]), low = p[1] ? Nibble(p[1]) : -1;
    if (high < 0 || low < 0) {
      log::Error("physics watch: bad pattern for {}", code.what);
      return false;
    }
    if (at[i] != static_cast<std::uint8_t>(high << 4 | low)) {
      log::Error("physics watch: {} differs from 2.51 at +0x{:X}", code.what, code.offset + i);
      return false;
    }
    ++i;
    p += 2;
  }
  return true;
}

std::uintptr_t g_system = 0; // the global's address (0: watch off)

// The fullest live queue's count, or -1 when something could not be read.
// No C++ objects with destructors in a __try function.
std::int32_t ReadBacklog(std::uintptr_t global) {
  __try {
    const auto system = *reinterpret_cast<const std::uintptr_t *>(global);
    if (!system)
      return 0; // no world yet
    const auto *bytes = reinterpret_cast<const std::uint8_t *>(system);
    auto used = *reinterpret_cast<const std::uint32_t *>(bytes + kSlotsUsed);
    if (used > kSlots)
      used = kSlots;
    std::uint32_t most = 0;
    for (std::uint32_t slot = 0; slot < used; ++slot) {
      const auto free =
          *reinterpret_cast<const std::uint64_t *>(bytes + kFreeBitmap + (slot >> 6) * 8);
      if (free >> (slot & 63) & 1)
        continue;
      const auto *queue =
          *reinterpret_cast<const std::uint8_t *const *>(bytes + kQueues + slot * 8);
      if (!queue)
        continue;
      const auto count = *reinterpret_cast<const volatile std::uint32_t *>(queue + kEntryCount);
      if (count > most)
        most = count;
    }
    return most > 0x7FFFFFFF ? 0x7FFFFFFF : static_cast<std::int32_t>(most);
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return -1;
  }
}
} // namespace

std::int32_t PhysicsBacklog() {
  static const bool s_on = [] {
    bool ok = true;
    for (const auto &code : kCode)
      ok = CodeMatches(code) && ok; // every mismatch named at once
    g_system = ok ? Resolve(kPhysicsSystem) : 0;
    if (ok && !g_system) {
      log::Error("physics watch: the physics system's global (hash {}) not found", kPhysicsSystem);
      ok = false;
    }
    if (ok)
      log::Info("physics watch: on (2.51 layout: queues at +0x140, {} entries each)",
                kPhysicsQueueCapacity);
    else
      log::Warn("physics watch: off (layout check failed); a long pause is not watched");
    if (ok)
      FeatureOn(feature::kPhysics);
    else
      FeatureOff(feature::kPhysics, "the physics queues' code differs from 2.51");
    return ok;
  }();
  if (!s_on)
    return -1;
  const auto backlog = ReadBacklog(g_system);
  static bool s_unreadable = false;
  if (backlog < 0 && !s_unreadable) {
    s_unreadable = true;
    log::Warn("physics watch: the queues could not be read (logged once)");
  }
  return backlog;
}

bool CheckPhysics() { return PhysicsBacklog() >= 0; }
} // namespace tandem::plugin::engine
