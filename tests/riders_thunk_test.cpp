// The forced places' read's thunk (plugin/src/engine/riders_thunk.hpp;
// engine traffic-police.md §13.231), run here against the engine's own bytes
// of the read: every register set before the call and read after it, the
// stack above the call checked. Any kind but 2: the same as the engine's
// read, flags included. Kind 2: the same but al, which says whether the
// record lies within one of our places, or, attached, within one of them or
// its own sphere by traffic::RiderReach (a margin farther).

#include <doctest/doctest.h>

#if defined(__x86_64__) && defined(__linux__)

#include "../plugin/src/engine/riders_thunk.hpp"

#include "tandem/traffic.hpp"

#include <sys/mman.h>

#include <algorithm>
#include <cmath>
#include <cstddef>
#include <cstring>
#include <limits>
#include <random>
#include <vector>

extern "C" {
void *tandem_riders_resume = nullptr;
std::atomic<std::uint32_t> tandem_riders_first{tandem::plugin::engine::riders::kPlacesMax};
std::atomic<std::uint64_t> tandem_riders_kept{0};
std::atomic<std::uint64_t> tandem_riders_held{0};
float tandem_riders_margin = tandem::traffic::kRiderHoldMargin;

// Every register but rsp: rax rbx rcx rdx rsi rdi rbp r8-r15, the flags, four
// words put on the stack just above the call's return address, xmm0-xmm15.
struct ProbeRegs {
  std::uint64_t gpr[15];
  std::uint64_t flags;
  std::uint64_t canary[4];
  alignas(16) std::uint8_t xmm[16][16];
};
ProbeRegs tandem_probe_in;
ProbeRegs tandem_probe_out;
void *tandem_probe_target = nullptr;
void tandem_probe();
}

static_assert(offsetof(ProbeRegs, flags) == 0x78);
static_assert(offsetof(ProbeRegs, canary) == 0x80);
static_assert(offsetof(ProbeRegs, xmm) == 0xA0);

// The probe (System V: rbx, rbp, r12-r15 are the caller's): loads every
// register from tandem_probe_in, calls tandem_probe_target, stores every
// register to tandem_probe_out.
// clang-format off
__asm__(
    ".intel_syntax noprefix\n"
    ".pushsection .text\n"
    ".globl tandem_probe\n"
    ".p2align 4, 0x90\n"
    "tandem_probe:\n"
    "  push rbx\n  push rbp\n  push r12\n  push r13\n  push r14\n  push r15\n"
    "  push qword ptr [rip + tandem_probe_in + 0x98]\n"
    "  push qword ptr [rip + tandem_probe_in + 0x90]\n"
    "  push qword ptr [rip + tandem_probe_in + 0x88]\n"
    "  push qword ptr [rip + tandem_probe_in + 0x80]\n"
#define XMM_IN(n, off) "  movups xmm" #n ", xmmword ptr [rip + tandem_probe_in + " #off "]\n"
    XMM_IN(0, 0xA0) XMM_IN(1, 0xB0) XMM_IN(2, 0xC0) XMM_IN(3, 0xD0) XMM_IN(4, 0xE0)
    XMM_IN(5, 0xF0) XMM_IN(6, 0x100) XMM_IN(7, 0x110) XMM_IN(8, 0x120) XMM_IN(9, 0x130)
    XMM_IN(10, 0x140) XMM_IN(11, 0x150) XMM_IN(12, 0x160) XMM_IN(13, 0x170) XMM_IN(14, 0x180)
    XMM_IN(15, 0x190)
#define GPR_IN(r, off) "  mov " #r ", qword ptr [rip + tandem_probe_in + " #off "]\n"
    GPR_IN(rax, 0x00) GPR_IN(rbx, 0x08) GPR_IN(rcx, 0x10) GPR_IN(rdx, 0x18) GPR_IN(rsi, 0x20)
    GPR_IN(rdi, 0x28) GPR_IN(rbp, 0x30) GPR_IN(r8, 0x38) GPR_IN(r9, 0x40) GPR_IN(r10, 0x48)
    GPR_IN(r11, 0x50) GPR_IN(r12, 0x58) GPR_IN(r13, 0x60) GPR_IN(r14, 0x68) GPR_IN(r15, 0x70)
    "  call qword ptr [rip + tandem_probe_target]\n"
    "  pushfq\n"
    "  pop qword ptr [rip + tandem_probe_out + 0x78]\n"
#define GPR_OUT(r, off) "  mov qword ptr [rip + tandem_probe_out + " #off "], " #r "\n"
    GPR_OUT(rax, 0x00) GPR_OUT(rbx, 0x08) GPR_OUT(rcx, 0x10) GPR_OUT(rdx, 0x18) GPR_OUT(rsi, 0x20)
    GPR_OUT(rdi, 0x28) GPR_OUT(rbp, 0x30) GPR_OUT(r8, 0x38) GPR_OUT(r9, 0x40) GPR_OUT(r10, 0x48)
    GPR_OUT(r11, 0x50) GPR_OUT(r12, 0x58) GPR_OUT(r13, 0x60) GPR_OUT(r14, 0x68) GPR_OUT(r15, 0x70)
#define XMM_OUT(n, off) "  movups xmmword ptr [rip + tandem_probe_out + " #off "], xmm" #n "\n"
    XMM_OUT(0, 0xA0) XMM_OUT(1, 0xB0) XMM_OUT(2, 0xC0) XMM_OUT(3, 0xD0) XMM_OUT(4, 0xE0)
    XMM_OUT(5, 0xF0) XMM_OUT(6, 0x100) XMM_OUT(7, 0x110) XMM_OUT(8, 0x120) XMM_OUT(9, 0x130)
    XMM_OUT(10, 0x140) XMM_OUT(11, 0x150) XMM_OUT(12, 0x160) XMM_OUT(13, 0x170) XMM_OUT(14, 0x180)
    XMM_OUT(15, 0x190)
    "  pop qword ptr [rip + tandem_probe_out + 0x80]\n"
    "  pop qword ptr [rip + tandem_probe_out + 0x88]\n"
    "  pop qword ptr [rip + tandem_probe_out + 0x90]\n"
    "  pop qword ptr [rip + tandem_probe_out + 0x98]\n"
    "  pop r15\n  pop r14\n  pop r13\n  pop r12\n  pop rbp\n  pop rbx\n"
    "  ret\n"
    ".popsection\n"
    ".att_syntax prefix\n");
// clang-format on
#undef XMM_IN
#undef GPR_IN
#undef GPR_OUT
#undef XMM_OUT

namespace {
namespace riders = tandem::plugin::engine::riders;
namespace traffic = tandem::traffic;
constexpr int kRax = 0, kRcx = 2, kRdx = 3;
// CF PF AF ZF SF OF, and DF.
constexpr std::uint64_t kFlags = 0x8D5 | 0x400;

// The engine's read, copied into executable memory.
struct EngineRead {
  void *code = nullptr;
  EngineRead() {
    void *page = mmap(nullptr, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    REQUIRE(page != MAP_FAILED);
    std::memcpy(page, riders::kInPlacesCode.data(), riders::kInPlacesCode.size());
    REQUIRE(mprotect(page, 4096, PROT_READ | PROT_EXEC) == 0);
    code = page;
  }
  ~EngineRead() { munmap(code, 4096); }
};

ProbeRegs Run(void *target, const ProbeRegs &in) {
  tandem_probe_in = in;
  tandem_probe_target = target;
  tandem_probe();
  return tandem_probe_out;
}

// What the thunk answers for a kind 2 record, as written in the header:
// Place (one of ours), Sphere (attached, its sphere's reach) or None.
enum class Answer { None, Place, Sphere };
Answer Within(const std::uint8_t *population, const std::uint8_t *record, std::uint32_t first) {
  std::uint32_t count = 0;
  std::memcpy(&count, population + riders::kPlaceCount, sizeof count);
  count = std::min(count, riders::kPlacesMax);
  if (first >= count)
    return Answer::None;
  std::uint64_t handle = 0;
  std::memcpy(&handle, record + riders::kRecordHandle, sizeof handle);
  const bool attached = handle != 0;
  float x = 0, y = 0, z = 0;
  std::memcpy(&x, record + riders::kRecordX, sizeof x);
  std::memcpy(&y, record + riders::kRecordY, sizeof y);
  std::memcpy(&z, record + riders::kRecordZ, sizeof z);
  for (std::uint32_t i = first; i < count; ++i) {
    float place[3]{};
    std::memcpy(place, population + riders::kPlaces + 12 * i, sizeof place);
    volatile float dx = place[0] - x;
    volatile float dy = place[1] - y;
    volatile float reach = traffic::RiderReach(attached, place[2]);
    volatile float r2 = reach * reach;
    volatile float d2x = dx * dx;
    volatile float d2y = dy * dy;
    volatile float d2 = d2x + d2y;
    if (!std::isnan(d2) && !std::isnan(r2) && d2 < r2)
      return Answer::Place;
  }
  if (!attached)
    return Answer::None;
  const auto sphere =
      (record[riders::kRecordClass] & riders::kSphereClassMask) == riders::kSphereClassOther
          ? riders::kSphereOther
          : riders::kSphere;
  if (population[sphere + riders::kSphereShape] != 0)
    return Answer::None;
  float c[4]{};
  std::memcpy(c, population + sphere, sizeof c);
  volatile float dx = c[0] - x;
  volatile float dy = c[1] - y;
  volatile float dz = c[2] - z;
  volatile float d2x = dx * dx;
  volatile float d2y = dy * dy;
  volatile float d2z = dz * dz;
  volatile float d2xy = d2x + d2y;
  volatile float d2 = d2xy + d2z;
  volatile float reach = traffic::RiderReach(true, c[3]);
  volatile float r2 = reach * reach;
  if (std::isnan(d2) || std::isnan(r2) || d2 > r2)
    return Answer::None;
  return Answer::Sphere;
}

struct World {
  std::vector<std::uint8_t> population = std::vector<std::uint8_t>(0x20D0);
  std::vector<std::uint8_t> record = std::vector<std::uint8_t>(0x60);

  void Place(std::uint32_t i, float x, float y, float radius) {
    const float place[3]{x, y, radius};
    std::memcpy(population.data() + riders::kPlaces + 12 * i, place, sizeof place);
  }
  void Count(std::uint32_t count) {
    std::memcpy(population.data() + riders::kPlaceCount, &count, sizeof count);
  }
  void At(float x, float y, std::uint8_t kind) {
    std::memcpy(record.data() + riders::kRecordX, &x, sizeof x);
    std::memcpy(record.data() + riders::kRecordY, &y, sizeof y);
    record[riders::kRecordKind] = kind;
  }
  void Height(float z) { std::memcpy(record.data() + riders::kRecordZ, &z, sizeof z); }
  void Attached(std::uint64_t handle) {
    std::memcpy(record.data() + riders::kRecordHandle, &handle, sizeof handle);
  }
  void Sphere(std::size_t at, float x, float y, float z, float radius, std::uint8_t shape) {
    const float sphere[4]{x, y, z, radius};
    std::memcpy(population.data() + at, sphere, sizeof sphere);
    population[at + riders::kSphereShape] = shape;
  }
};

ProbeRegs Noise(std::mt19937_64 &random, const World &world) {
  ProbeRegs in{};
  for (auto &r : in.gpr)
    r = random();
  for (auto &x : in.xmm)
    for (auto &b : x)
      b = static_cast<std::uint8_t>(random());
  for (auto &c : in.canary)
    c = random();
  in.gpr[kRcx] = reinterpret_cast<std::uint64_t>(world.population.data());
  in.gpr[kRdx] = reinterpret_cast<std::uint64_t>(world.record.data());
  return in;
}

void CheckSame(const ProbeRegs &engine, const ProbeRegs &thunk, bool kind2, const ProbeRegs &in) {
  for (int r = 0; r < 15; ++r) {
    CAPTURE(r);
    if (r == kRax && kind2)
      CHECK((engine.gpr[r] >> 8) == (thunk.gpr[r] >> 8));
    else
      CHECK(engine.gpr[r] == thunk.gpr[r]);
  }
  if (!kind2)
    CHECK((engine.flags & kFlags) == (thunk.flags & kFlags));
  CHECK((thunk.flags & 0x400) == 0);
  for (int c = 0; c < 4; ++c) {
    CHECK(engine.canary[c] == in.canary[c]);
    CHECK(thunk.canary[c] == in.canary[c]);
  }
  for (int x = 0; x < 16; ++x) {
    CAPTURE(x);
    CHECK(std::memcmp(engine.xmm[x], thunk.xmm[x], 16) == 0);
  }
}
} // namespace

TEST_CASE("riders thunk: the engine's read for every kind but 2, every register as it leaves "
          "them; kind 2 within our places, only al changed") {
  EngineRead engine;
  tandem_riders_resume = static_cast<std::uint8_t *>(engine.code) + riders::kResumeAt;
  auto *thunk = reinterpret_cast<void *>(&tandem_riders_in_places);
  std::mt19937_64 random(231);
  std::uniform_real_distribution<float> near(-60.0f, 60.0f);
  std::uniform_real_distribution<float> radius(0.0f, 40.0f);
  std::uniform_real_distribution<float> sphereRadius(20.0f, 70.0f);
  int held = 0, missed = 0, inSphere = 0;
  for (int round = 0; round < 20000; ++round) {
    World world;
    // Kinds 0 to 15 and the byte's high bits; kind 2 often.
    const auto kind = static_cast<std::uint8_t>(
        round % 3 == 0 ? (random() & 0xF0) | riders::kRiderKind : random() & 0xFF);
    const bool kind2 = (kind & 0xF) == riders::kRiderKind;
    float x = near(random), y = near(random);
    if (kind2 && round % 97 == 0)
      x = std::numeric_limits<float>::quiet_NaN();
    world.At(x, y, kind);
    world.Height(near(random) / 4);
    // Attached half the time (any handle), the record's class byte and both
    // spheres (sometimes of another shape) around it.
    world.Attached(random() % 2 ? random() | 1 : 0);
    world.record[riders::kRecordClass] = static_cast<std::uint8_t>(random());
    for (const auto at : {riders::kSphere, riders::kSphereOther})
      world.Sphere(at, x + near(random), y + near(random), near(random) / 4, sphereRadius(random),
                   random() % 8 == 0 ? static_cast<std::uint8_t>(random() | 1) : 0);
    // The engine's own read takes at most six places; the thunk's kind 2 is
    // also given counts past that, which it reads as six.
    std::uint32_t count = static_cast<std::uint32_t>(random() % (riders::kPlacesMax + 1));
    if (kind2 && round % 7 == 0)
      count = round % 2 ? 0xFFFFFFFFu : 7 + static_cast<std::uint32_t>(random() % 100);
    world.Count(count);
    for (std::uint32_t i = 0; i < riders::kPlacesMax; ++i)
      world.Place(i, x + near(random) / 2, y + near(random) / 2, radius(random));
    const std::uint32_t firsts[] = {0, 1, 2, 3, 5, 6, 7, 0xFFFFFFFFu};
    const auto first = firsts[random() % std::size(firsts)];
    tandem_riders_first.store(first);
    CAPTURE(round);
    CAPTURE(int(kind));
    CAPTURE(count);
    CAPTURE(first);
    const ProbeRegs in = Noise(random, world);
    const auto kept = tandem_riders_kept.load();
    const auto heldBefore = tandem_riders_held.load();
    const ProbeRegs fromEngine = Run(engine.code, in);
    const ProbeRegs fromThunk = Run(thunk, in);
    CheckSame(fromEngine, fromThunk, kind2, in);
    const auto al = static_cast<std::uint8_t>(fromThunk.gpr[kRax]);
    if (kind2) {
      CHECK(static_cast<std::uint8_t>(fromEngine.gpr[kRax]) == 0);
      const auto within = Within(world.population.data(), world.record.data(), first);
      CHECK(al == (within != Answer::None ? 1 : 0));
      CHECK(tandem_riders_kept.load() == kept + (within == Answer::Place ? 1 : 0));
      CHECK(tandem_riders_held.load() == heldBefore + (within == Answer::Sphere ? 1 : 0));
      (within != Answer::None ? held : missed)++;
      inSphere += within == Answer::Sphere;
    } else {
      CHECK(tandem_riders_kept.load() == kept);
      CHECK(tandem_riders_held.load() == heldBefore);
    }
  }
  // Both answers were tried, many times.
  CHECK(held > 500);
  CHECK(missed > 500);
  CHECK(inSphere > 50);
}

TEST_CASE("riders thunk: a rider within an engine place is the engine's (not held); within ours, "
          "held") {
  EngineRead engine;
  tandem_riders_resume = static_cast<std::uint8_t *>(engine.code) + riders::kResumeAt;
  auto *thunk = reinterpret_cast<void *>(&tandem_riders_in_places);
  std::mt19937_64 random(13231);
  World world;
  world.Place(0, 100, 100, 20); // the GPS route's
  world.Place(1, 0, 0, 25);     // ours
  world.Count(2);
  auto al = [&](float x, float y, std::uint8_t kind, std::uint32_t first) {
    world.At(x, y, kind);
    tandem_riders_first.store(first);
    return static_cast<std::uint8_t>(Run(thunk, Noise(random, world)).gpr[kRax]);
  };
  CHECK(al(3, 4, 0x12, 1) == 1);
  CHECK(al(30, 4, 0x12, 1) == 0);
  CHECK(al(100, 105, 0x12, 1) == 0);
  CHECK(al(100, 105, 0x12, 0) == 1);
  CHECK(al(3, 4, 0x12, riders::kPlacesMax) == 0);
  // Kinds 0 and 1 are the engine's: every place.
  CHECK(al(100, 105, 0x11, 1) == 1);
  CHECK(al(3, 4, 0x10, 1) == 1);
  // Kind 3 (a crowd car): never.
  CHECK(al(3, 4, 0x23, 1) == 0);
  tandem_riders_first.store(riders::kPlacesMax);
}

TEST_CASE("riders thunk: an attached rider is held a margin past our places and its sphere") {
  EngineRead engine;
  tandem_riders_resume = static_cast<std::uint8_t *>(engine.code) + riders::kResumeAt;
  auto *thunk = reinterpret_cast<void *>(&tandem_riders_in_places);
  std::mt19937_64 random(20261207);
  World world;
  world.Place(0, 0, 0, 50); // ours, around the partner
  world.Count(1);
  // V's sphere for kind 2, 85 m (+0x390); the other class's, 40 m (+0x720).
  world.Sphere(riders::kSphere, 0, 0, 0, 85, 0);
  world.Sphere(riders::kSphereOther, 0, 0, 0, 40, 0);
  auto al = [&](float x, bool attached, std::uint8_t cls, std::uint32_t first) {
    world.At(x, 0, 0x12);
    world.Height(0);
    world.Attached(attached ? 0x1234 : 0);
    world.record[riders::kRecordClass] = cls;
    tandem_riders_first.store(first);
    return static_cast<std::uint8_t>(Run(thunk, Noise(random, world)).gpr[kRax]);
  };
  // Our place: 50 m; attached, 60 m.
  CHECK(al(49, false, 0x02, 0) == 1);
  CHECK(al(55, false, 0x02, 0) == 0);
  CHECK(al(55, true, 0x02, 0) == 1);
  // The driver at 85.2 m of pair-glass (2026-12-07): never attached by us,
  // held once attached, up to 95 m.
  CHECK(al(85.2f, false, 0x02, 0) == 0);
  CHECK(al(85.2f, true, 0x02, 0) == 1);
  CHECK(al(94.9f, true, 0x02, 0) == 1);
  CHECK(al(95.1f, true, 0x02, 0) == 0);
  // The other class reads the other sphere: 40 m + 10.
  CHECK(al(85.2f, true, 0x12, 0) == 0);
  // Another shape: not held.
  world.Sphere(riders::kSphere, 0, 0, 0, 85, 1);
  CHECK(al(85.2f, true, 0x02, 0) == 0);
  world.Sphere(riders::kSphere, 0, 0, 0, 85, 0);
  // No place of ours (no partner): the engine's answer, attached or not.
  CHECK(al(49, true, 0x02, riders::kPlacesMax) == 0);
  CHECK(al(85.2f, true, 0x02, 1) == 0);
  tandem_riders_first.store(riders::kPlacesMax);
}

#endif
