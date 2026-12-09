// The forced places' read's thunks (plugin/src/engine/riders_thunk.hpp;
// engine traffic-police.md §13.231), one for each copy of the read in the
// 2.51 exe, run here with every register set before the jump and read after
// it, the stack above the call checked, and where each thunk goes on (a pad
// per target, as `tandem_riders_sites` says). Any kind but 2: where the
// copy's own kind test sends it, every register as that test leaves it. Kind
// 2: "in place" when the record lies within one of our places, or, attached,
// within one of them or its own sphere by traffic::RiderReach (a margin
// farther); else "not in place"; every register as it came.

#include <doctest/doctest.h>

#if defined(__x86_64__) && defined(__linux__)

#include "../plugin/src/engine/riders_thunk.hpp"

#include "tandem/traffic.hpp"

#include <algorithm>
#include <cmath>
#include <cstddef>
#include <cstring>
#include <limits>
#include <random>
#include <vector>

extern "C" {
std::uint64_t tandem_riders_sites[tandem::plugin::engine::riders::kSites]
                                 [tandem::plugin::engine::riders::kTargets]{};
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
// Where a thunk went: the pad of its riders::Target (0xFF: none).
std::uint8_t tandem_probe_landed = 0xFF;
void tandem_probe_pad0();
void tandem_probe_pad1();
void tandem_probe_pad2();
void tandem_probe_pad3();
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
    // The pads: a thunk's target, back to the probe (the stack as the call
    // left it); a store, no flag or register changed.
#define PAD(n)                                                                                     \
  ".globl tandem_probe_pad" #n "\n"                                                                \
  "tandem_probe_pad" #n ":\n"                                                                      \
  "  mov byte ptr [rip + tandem_probe_landed], " #n "\n"                                           \
  "  ret\n"
    PAD(0) PAD(1) PAD(2) PAD(3)
    ".popsection\n"
    ".att_syntax prefix\n");
// clang-format on
#undef XMM_IN
#undef GPR_IN
#undef GPR_OUT
#undef XMM_OUT
#undef PAD

namespace {
namespace riders = tandem::plugin::engine::riders;
namespace traffic = tandem::traffic;
constexpr int kRax = 0;
// The probe's registers: rax rbx rcx rdx rsi rdi rbp r8 … r15.
enum Gpr { Rax, Rbx, Rcx, Rdx, Rsi, Rdi, Rbp, R8, R9, R10, R11, R12, R13, R14, R15 };
constexpr std::uint64_t kCarry = 0x1, kZero = 0x40, kDirection = 0x400;

// Each copy's registers (riders::Site order): its kind's register (-1: read
// from the record, `movzx eax, byte [REC+0x4D]; and al, 0xF`), the
// population's, the record's.
struct SiteRegs {
  int kind, population, record;
};
constexpr SiteRegs kSiteRegs[riders::kSites]{{Rbx, R11, R10}, {R10, Rsi, Rbx}, {-1, R15, R8},
                                             {-1, Rsi, R8},   {R9, R14, R11},  {-1, Rcx, Rdx},
                                             {-1, Rcx, Rdx}};

void Pads() {
  void (*pads[riders::kTargets])() = {&tandem_probe_pad0, &tandem_probe_pad1, &tandem_probe_pad2,
                                      &tandem_probe_pad3};
  for (std::size_t s = 0; s < riders::kSites; ++s)
    for (std::size_t t = 0; t < riders::kTargets; ++t)
      tandem_riders_sites[s][t] = reinterpret_cast<std::uint64_t>(pads[t]);
}

void *Thunk(std::size_t site) {
  void (*thunks[riders::kSites])() = {
      &tandem_riders_site0, &tandem_riders_site1, &tandem_riders_site2, &tandem_riders_site3,
      &tandem_riders_site4, &tandem_riders_site5, &tandem_riders_site6};
  return reinterpret_cast<void *>(thunks[site]);
}

ProbeRegs Run(void *target, const ProbeRegs &in) {
  tandem_probe_in = in;
  tandem_probe_target = target;
  tandem_probe_landed = 0xFF;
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

// Every register random but the site's population, record and kind (its
// register's low byte the record's kind, as the copy's code left it there).
ProbeRegs Noise(std::mt19937_64 &random, const World &world, std::size_t site) {
  ProbeRegs in{};
  for (auto &r : in.gpr)
    r = random();
  for (auto &x : in.xmm)
    for (auto &b : x)
      b = static_cast<std::uint8_t>(random());
  for (auto &c : in.canary)
    c = random();
  const auto &regs = kSiteRegs[site];
  in.gpr[regs.population] = reinterpret_cast<std::uint64_t>(world.population.data());
  in.gpr[regs.record] = reinterpret_cast<std::uint64_t>(world.record.data());
  if (regs.kind >= 0)
    in.gpr[regs.kind] = (in.gpr[regs.kind] & ~0xFFull) | (world.record[riders::kRecordKind] & 0xF);
  return in;
}

// Where the thunk went and every register as the copy's code would have
// them there: `landed` the pad, rax the kind for a site that reads it.
void CheckSite(std::size_t site, const ProbeRegs &in, const ProbeRegs &out, std::uint8_t landed,
               std::uint8_t expected) {
  CAPTURE(site);
  CHECK(int(landed) == int(expected));
  const auto &regs = kSiteRegs[site];
  const std::uint8_t kind =
      regs.kind >= 0 ? static_cast<std::uint8_t>(in.gpr[regs.kind] & 0xFF) : 0xFF;
  for (int r = 0; r < 15; ++r) {
    CAPTURE(r);
    if (r == kRax && regs.kind < 0) {
      const auto *record = reinterpret_cast<const std::uint8_t *>(in.gpr[regs.record]);
      CHECK(out.gpr[r] == (record[riders::kRecordKind] & 0xFu));
    } else {
      CHECK(out.gpr[r] == in.gpr[r]);
    }
  }
  // A register's kind: the flags of `cmp KIND, 2` where the copy goes on.
  if (regs.kind >= 0 && kind != riders::kRiderKind) {
    CHECK(((out.flags & kCarry) != 0) == (kind < 2));
    CHECK((out.flags & kZero) == 0);
  }
  CHECK((out.flags & kDirection) == 0);
  for (int c = 0; c < 4; ++c)
    CHECK(out.canary[c] == in.canary[c]);
  for (int x = 0; x < 16; ++x) {
    CAPTURE(x);
    CHECK(std::memcmp(in.xmm[x], out.xmm[x], 16) == 0);
  }
}

// Where a copy's own code sends a kind; kind 2 by `within`.
std::uint8_t Expected(std::size_t site, std::uint8_t kind, bool within) {
  if (kind == riders::kRiderKind)
    return within ? riders::kIn : riders::kNotIn;
  if (kSiteRegs[site].kind < 0)
    return riders::kLow;
  return kind < 2 ? riders::kLow : riders::kHigh;
}
} // namespace

TEST_CASE("riders thunks: each copy of the read goes on as its own code for every kind but 2, "
          "every register as it leaves them; kind 2 in place within our places") {
  Pads();
  std::mt19937_64 random(231);
  std::uniform_real_distribution<float> near(-60.0f, 60.0f);
  std::uniform_real_distribution<float> radius(0.0f, 40.0f);
  std::uniform_real_distribution<float> sphereRadius(20.0f, 70.0f);
  int held = 0, missed = 0, inSphere = 0;
  for (int round = 0; round < 21000; ++round) {
    const std::size_t site = static_cast<std::size_t>(round) % riders::kSites;
    World world;
    // Kinds 0 to 15 and the byte's high bits; kind 2 often.
    const auto kindByte = static_cast<std::uint8_t>(
        round % 3 == 0 ? (random() & 0xF0) | riders::kRiderKind : random() & 0xFF);
    const auto kind = static_cast<std::uint8_t>(kindByte & 0xF);
    const bool kind2 = kind == riders::kRiderKind;
    float x = near(random), y = near(random);
    if (kind2 && round % 97 == 0)
      x = std::numeric_limits<float>::quiet_NaN();
    world.At(x, y, kindByte);
    world.Height(near(random) / 4);
    // Attached half the time (any handle), the record's class byte and both
    // spheres (sometimes of another shape) around it.
    world.Attached(random() % 2 ? random() | 1 : 0);
    world.record[riders::kRecordClass] = static_cast<std::uint8_t>(random());
    for (const auto at : {riders::kSphere, riders::kSphereOther})
      world.Sphere(at, x + near(random), y + near(random), near(random) / 4, sphereRadius(random),
                   random() % 8 == 0 ? static_cast<std::uint8_t>(random() | 1) : 0);
    // Counts past six too, read as six.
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
    CAPTURE(int(kindByte));
    CAPTURE(count);
    CAPTURE(first);
    const ProbeRegs in = Noise(random, world, site);
    const auto kept = tandem_riders_kept.load();
    const auto heldBefore = tandem_riders_held.load();
    const ProbeRegs out = Run(Thunk(site), in);
    const auto within =
        kind2 ? Within(world.population.data(), world.record.data(), first) : Answer::None;
    CheckSite(site, in, out, tandem_probe_landed, Expected(site, kind, within != Answer::None));
    CHECK(tandem_riders_kept.load() == kept + (within == Answer::Place ? 1 : 0));
    CHECK(tandem_riders_held.load() == heldBefore + (within == Answer::Sphere ? 1 : 0));
    if (kind2) {
      (within != Answer::None ? held : missed)++;
      inSphere += within == Answer::Sphere;
    }
  }
  // Both answers were tried, many times.
  CHECK(held > 500);
  CHECK(missed > 500);
  CHECK(inSphere > 50);
}

TEST_CASE("riders thunks: a rider within an engine place is the engine's (not held); within ours, "
          "held") {
  Pads();
  std::mt19937_64 random(13231);
  World world;
  world.Place(0, 100, 100, 20); // the GPS route's
  world.Place(1, 0, 0, 25);     // ours
  world.Count(2);
  for (std::size_t site = 0; site < riders::kSites; ++site) {
    auto at = [&](float x, float y, std::uint8_t kind, std::uint32_t first) {
      world.At(x, y, kind);
      tandem_riders_first.store(first);
      Run(Thunk(site), Noise(random, world, site));
      return tandem_probe_landed;
    };
    CAPTURE(site);
    CHECK(at(3, 4, 0x12, 1) == riders::kIn);
    CHECK(at(30, 4, 0x12, 1) == riders::kNotIn);
    CHECK(at(100, 105, 0x12, 1) == riders::kNotIn);
    CHECK(at(100, 105, 0x12, 0) == riders::kIn);
    CHECK(at(3, 4, 0x12, riders::kPlacesMax) == riders::kNotIn);
    // Kinds 0 and 1 go on to the copy's own walk, any other kind on as its
    // own test sends it.
    CHECK(at(3, 4, 0x11, 1) == riders::kLow);
    CHECK(at(3, 4, 0x10, 1) == riders::kLow);
    CHECK(at(3, 4, 0x23, 1) == (kSiteRegs[site].kind < 0 ? riders::kLow : riders::kHigh));
  }
  tandem_riders_first.store(riders::kPlacesMax);
}

TEST_CASE("riders thunks: an attached rider is held a margin past our places and its sphere") {
  Pads();
  std::mt19937_64 random(20261207);
  World world;
  world.Place(0, 0, 0, 50); // ours, around the partner
  world.Count(1);
  // V's sphere for kind 2, 85 m (+0x390); the other class's, 40 m (+0x720).
  world.Sphere(riders::kSphere, 0, 0, 0, 85, 0);
  world.Sphere(riders::kSphereOther, 0, 0, 0, 40, 0);
  // The pooling update's copy (what attaches a body).
  const std::size_t site = riders::kPoolingUpdate;
  auto in = [&](float x, bool attached, std::uint8_t cls, std::uint32_t first) {
    world.At(x, 0, 0x12);
    world.Height(0);
    world.Attached(attached ? 0x1234 : 0);
    world.record[riders::kRecordClass] = cls;
    tandem_riders_first.store(first);
    Run(Thunk(site), Noise(random, world, site));
    return tandem_probe_landed == riders::kIn;
  };
  // Our place: 50 m; attached, 60 m.
  CHECK(in(49, false, 0x02, 0));
  CHECK(!in(55, false, 0x02, 0));
  CHECK(in(55, true, 0x02, 0));
  // The driver at 85.2 m of pair-glass (2026-12-07): never attached by us,
  // held once attached, up to 95 m.
  CHECK(!in(85.2f, false, 0x02, 0));
  CHECK(in(85.2f, true, 0x02, 0));
  CHECK(in(94.9f, true, 0x02, 0));
  CHECK(!in(95.1f, true, 0x02, 0));
  // The other class reads the other sphere: 40 m + 10.
  CHECK(!in(85.2f, true, 0x12, 0));
  // Another shape: not held.
  world.Sphere(riders::kSphere, 0, 0, 0, 85, 1);
  CHECK(!in(85.2f, true, 0x02, 0));
  world.Sphere(riders::kSphere, 0, 0, 0, 85, 0);
  // No place of ours (no partner): the engine's answer, attached or not.
  CHECK(!in(49, true, 0x02, riders::kPlacesMax));
  CHECK(!in(85.2f, true, 0x02, 1));
  tandem_riders_first.store(riders::kPlacesMax);
}

#endif
