#pragma once

// The population system's forced places' read with a car's riders, in
// assembly (riders.cpp; engine facts docs/research/engine/traffic-police.md
// §13.231). Include it in one translation unit of a program: it defines the
// thunks' code.
//
// The read (on 2.50 a leaf, 0x1403C3BDC; on 2.51 inlined into each of its
// callers, seven copies in six functions): an entity's record is in place
// when it is of kind 0 or 1 (+0x4D & 0xF) and within one of the forced places
// (+0x1C80, 12 bytes each: x, y, radius; the count at +0x1CC8). Each copy
// starts with that kind test, then walks the places, and goes on at its
// "in place" or "not in place" code. A kind 2 entity (a car's riders) is
// never in place for the engine: the test sends it to "not in place".
//
// Each copy's kind test is hooked (riders.cpp: a 5-byte jump to the copy's
// thunk below, which runs the instructions the jump took, as they were):
// - any kind but 2 goes on as the engine's code would, every register and
//   the flags as that code leaves them;
// - kind 2: `tandem_riders_test` (the population, the record) says whether
//   it is within one of our places (the forced places from
//   `tandem_riders_first` to the count, at most 6), or, only while we have a
//   place, attached (its handle at +0x20) and within a margin
//   (`tandem_riders_margin`) past one of our places' radius or past its own
//   sphere's (the one the pooling update reads for kind 2: +0x720 when
//   `+0x4C & 0x18` is 0x10, else +0x390; x, y, z, radius; another shape when
//   its byte +0x384 is set, then not held). Then the copy's "in place" code,
//   else its "not in place" code, every register as the kind test left it.
//   Without the margin a rider at its sphere's edge was attached in sight and
//   detached out of range every half second (§13.231).
//
// The copies' code goes on at addresses riders.cpp fills in
// `tandem_riders_sites` (per copy: kinds 0 and 1, kinds past 2, in place,
// not in place) before any hook. The callers keep volatile registers across
// the copies (the compiler knew what each copy writes), so no C++ runs there:
// the test saves and gives back every register it uses (rax, rcx, rdx, r8,
// xmm0-xmm3) and writes only its own frame, its answer in the record's slot
// the thunk pushed, `tandem_riders_kept` and `tandem_riders_held`. The test
// has unwind data (`.seh_*`) on Windows; the per-copy thunks have none (a
// stack walk from inside one stops being right past it).
// tests/riders_thunk_test.cpp runs every copy's thunk on Linux with every
// register set: where each kind goes, and every register as it came (rax as
// the copy's own kind test sets it).

#include <array>
#include <atomic>
#include <cstddef>
#include <cstdint>

namespace tandem::plugin::engine::riders {
// The layout the thunks read (their immediates below say the same).
constexpr std::size_t kPlaces = 0x1C80;
constexpr std::size_t kPlaceCount = 0x1CC8;
constexpr std::uint32_t kPlacesMax = 6;
constexpr std::size_t kRecordX = 0x40;
constexpr std::size_t kRecordY = 0x44;
constexpr std::size_t kRecordZ = 0x48;
constexpr std::size_t kRecordClass = 0x4C;
constexpr std::size_t kRecordKind = 0x4D;
constexpr std::size_t kRecordHandle = 0x20;
constexpr std::uint8_t kRiderKind = 2;
// A kind 2 entity's sphere: +0x720 when `class & 0x18` is 0x10, else +0x390;
// its x, y, z, radius, and a byte at +0x384 for another shape.
constexpr std::size_t kSphere = 0x390;
constexpr std::size_t kSphereOther = 0x720;
constexpr std::uint8_t kSphereClassMask = 0x18;
constexpr std::uint8_t kSphereClassOther = 0x10;
constexpr std::size_t kSphereShape = 0x384;
constexpr std::size_t kSphereRadius = 0xC;

// The copies, in `tandem_riders_sites` order. Each copy's kind test is one
// of two forms: the kind already in a register's low byte (`cmp KIND, 2`,
// then a branch: kinds 0 and 1 to the places' walk), or read from the
// record (`movzx eax, byte [REC+0x4D]; and al, 0xF`, then the copy's own
// compare, where the thunk goes on for any kind but 2).
enum Site : std::size_t {
  kSpawnPriority,    // 4174257692: bl the kind, r11 the population, r10 the record
  kSpawnPriority2,   // 3528596192: r10b, rsi, rbx
  kRequestClass,     // 326636206: [r8+0x4D], r15, r8
  kPoolLookup,       // 2217678090: [r8+0x4D], rsi, r8
  kPoolingUpdate,    // 770118628: r9b, r14, r11
  kCancellingState2, // 3044219385: [rdx+0x4D], rcx, rdx
  kCancellingState3, // 3044219385: [rdx+0x4D], rcx, rdx
  kSites,
};
// Where each copy's code goes on, in `tandem_riders_sites[site]`.
enum Target : std::size_t {
  kLow,   // kinds 0 and 1 (the places' walk); the record form: every kind but 2
  kHigh,  // kinds past 2 (the record form: unused, as kLow)
  kIn,    // in place
  kNotIn, // not in place
  kTargets,
};
// The thunks, by site (`tandem_riders_sites` order).
constexpr std::array<const char *, kSites> kSiteNames{
    "a spawn priority's",        "another spawn priority's", "a spawn request's class's",
    "the pool's lookup's",       "the pooling update's",     "the cancelling's (state 2)",
    "the cancelling's (state 3)"};
} // namespace tandem::plugin::engine::riders

extern "C" {
// Per copy, its targets (riders::Target), set before its hook.
extern std::uint64_t tandem_riders_sites[tandem::plugin::engine::riders::kSites]
                                        [tandem::plugin::engine::riders::kTargets];
// The first forced place that is ours (kPlacesMax: none), at each reference
// update.
extern std::atomic<std::uint32_t> tandem_riders_first;
// Riders our places held (a count for the log).
extern std::atomic<std::uint64_t> tandem_riders_kept;
// Attached riders held past their sphere (a count for the log).
extern std::atomic<std::uint64_t> tandem_riders_held;
// How much farther an attached rider is held (m; traffic::kRiderHoldMargin).
extern float tandem_riders_margin;
// The hooks' detours, by site. Not C functions: only a copy's own jump
// reaches one.
void tandem_riders_site0();
void tandem_riders_site1();
void tandem_riders_site2();
void tandem_riders_site3();
void tandem_riders_site4();
void tandem_riders_site5();
void tandem_riders_site6();
}

static_assert(sizeof(std::atomic<std::uint32_t>) == 4 &&
              std::atomic<std::uint32_t>::is_always_lock_free);
static_assert(sizeof(std::atomic<std::uint64_t>) == 8 &&
              std::atomic<std::uint64_t>::is_always_lock_free);
static_assert(tandem::plugin::engine::riders::kTargets == 4); // 32 bytes a site below

#if defined(_WIN32)
#define TANDEM_RIDERS_SECTION ".text\n"
#define TANDEM_RIDERS_SECTION_END ""
#define TANDEM_RIDERS_FUNC(name) ".def " name "; .scl 2; .type 32; .endef\n"
#define TANDEM_RIDERS_SEH(line) line "\n"
#else
#define TANDEM_RIDERS_SECTION ".pushsection .text\n"
#define TANDEM_RIDERS_SECTION_END ".popsection\n"
#define TANDEM_RIDERS_FUNC(name) ""
#define TANDEM_RIDERS_SEH(line) ""
#endif

// A site's target, `tandem_riders_sites[site][target]`.
#define TANDEM_RIDERS_TO(site, target)                                                             \
  "qword ptr [rip + tandem_riders_sites + " #site "*32 + " #target "*8]"

// Kind 2 at a site: the test with (population, record), then the site's "in
// place" or "not in place" code, every register as it came.
#define TANDEM_RIDERS_KIND2(site, population, record)                                              \
  "  push " population "\n"                                                                        \
  "  push " record "\n"                                                                            \
  "  call tandem_riders_test\n"                                                                    \
  "  cmp byte ptr [rsp], 0\n"                                                                      \
  "  lea rsp, [rsp + 16]\n"                                                                        \
  "  jne tandem_riders_in" #site "\n"                                                              \
  "  jmp " TANDEM_RIDERS_TO(site, 3) "\n"                                                          \
                                     "tandem_riders_in" #site ":\n"                                \
                                     "  jmp " TANDEM_RIDERS_TO(site, 2) "\n"

// A site whose kind is a register's low byte: `cmp KIND, 2`, kinds 0 and 1
// to kLow, past 2 to kHigh, the flags as the engine's compare left them.
#define TANDEM_RIDERS_SITE_REG(site, kind, population, record)                                     \
  ".globl tandem_riders_site" #site "\n" TANDEM_RIDERS_FUNC(                                       \
      "tandem_riders_site" #site) ".p2align 4, 0x90\n"                                             \
                                  "tandem_riders_site" #site ":\n"                                 \
                                  "  cmp " kind ", 2\n"                                            \
                                  "  jb tandem_riders_low" #site "\n"                              \
                                  "  je tandem_riders_kind2_" #site "\n"                           \
                                  "  jmp " TANDEM_RIDERS_TO(                                       \
                                      site, 1) "\n"                                                \
                                               "tandem_riders_low" #site ":\n"                     \
                                               "  jmp " TANDEM_RIDERS_TO(                          \
                                                   site, 0) "\n"                                   \
                                                            "tandem_riders_kind2_" #site           \
                                                            ":\n" TANDEM_RIDERS_KIND2(             \
                                                                site, population, record)

// A site that reads the kind from the record: the engine's `movzx eax, byte
// [REC+0x4D]; and al, 0xF`, then any kind but 2 to kLow (the copy's own
// compare, which sets the flags again).
#define TANDEM_RIDERS_SITE_RECORD(site, population, record)                                        \
  ".globl tandem_riders_site" #site "\n" TANDEM_RIDERS_FUNC(                                       \
      "tandem_riders_site" #site) ".p2align 4, 0x90\n"                                             \
                                  "tandem_riders_site" #site ":\n"                                 \
                                  "  movzx eax, byte ptr [" record " + 0x4d]\n"                    \
                                  "  and al, 0x0f\n"                                               \
                                  "  cmp al, 2\n"                                                  \
                                  "  je tandem_riders_kind2_" #site "\n"                           \
                                  "  jmp " TANDEM_RIDERS_TO(site, 0) "\n"                          \
                                                                     "tandem_riders_kind2_" #site  \
                                                                     ":\n" TANDEM_RIDERS_KIND2(    \
                                                                         site, population, record)

// clang-format off
__asm__(
    ".intel_syntax noprefix\n"
    TANDEM_RIDERS_SECTION

    // The test: [rsp+8] the record, [rsp+16] the population (pushed by a
    // site's thunk); its answer (0 or 1) written over the record's slot.
    ".globl tandem_riders_test\n"
    TANDEM_RIDERS_FUNC("tandem_riders_test")
    ".p2align 4, 0x90\n"
    "tandem_riders_test:\n"
    TANDEM_RIDERS_SEH(".seh_proc tandem_riders_test")
    "  sub rsp, 0x68\n"
    TANDEM_RIDERS_SEH(".seh_stackalloc 0x68")
    TANDEM_RIDERS_SEH(".seh_endprologue")
    "  movups xmmword ptr [rsp], xmm0\n"
    "  movups xmmword ptr [rsp + 0x10], xmm1\n"
    "  movups xmmword ptr [rsp + 0x20], xmm2\n"
    "  movups xmmword ptr [rsp + 0x30], xmm3\n"
    "  mov qword ptr [rsp + 0x40], rax\n"
    "  mov qword ptr [rsp + 0x48], rcx\n"
    "  mov qword ptr [rsp + 0x50], rdx\n"
    "  mov qword ptr [rsp + 0x58], r8\n"
    "  mov byte ptr [rsp + 0x60], 0\n"
    "  mov rdx, qword ptr [rsp + 0x70]\n"
    "  mov rcx, qword ptr [rsp + 0x78]\n"
    // The margin, xmm3: an attached rider's (its handle set), else none.
    "  xorps xmm3, xmm3\n"
    "  cmp qword ptr [rdx + 0x20], 0\n"
    "  je 0f\n"
    "  movss xmm3, dword ptr [rip + tandem_riders_margin]\n"
    "0:\n"
    "  mov eax, dword ptr [rip + tandem_riders_first]\n"
    "  mov r8d, dword ptr [rcx + 0x1cc8]\n"
    "  cmp r8d, 6\n"
    "  jbe 1f\n"
    "  mov r8d, 6\n"
    "1:\n"
    "  cmp eax, r8d\n"
    "  jae 9f\n"
    "  sub r8d, eax\n"
    "  lea rax, [rax + rax*2]\n"
    "  lea rcx, [rcx + rax*4 + 0x1c80]\n"
    // As the engine reads a place: (x - px)^2 + (y - py)^2 < (radius +
    // margin)^2; unordered (a NaN) is not within.
    "2:\n"
    "  movss xmm2, dword ptr [rcx]\n"
    "  subss xmm2, dword ptr [rdx + 0x40]\n"
    "  movss xmm0, dword ptr [rcx + 4]\n"
    "  subss xmm0, dword ptr [rdx + 0x44]\n"
    "  movss xmm1, dword ptr [rcx + 8]\n"
    "  addss xmm1, xmm3\n"
    "  mulss xmm1, xmm1\n"
    "  mulss xmm2, xmm2\n"
    "  mulss xmm0, xmm0\n"
    "  addss xmm2, xmm0\n"
    "  ucomiss xmm2, xmm1\n"
    "  jp 3f\n"
    "  jb 8f\n"
    "3:\n"
    "  add rcx, 12\n"
    "  dec r8d\n"
    "  jnz 2b\n"
    // In none of ours: an attached rider within its sphere's radius + margin
    // (as the engine's test, <=; another shape, or a NaN: not held).
    "  cmp qword ptr [rdx + 0x20], 0\n"
    "  je 9f\n"
    "  mov rcx, qword ptr [rsp + 0x78]\n"
    "  mov al, byte ptr [rdx + 0x4c]\n"
    "  and al, 0x18\n"
    "  cmp al, 0x10\n"
    "  mov eax, 0x720\n"
    "  mov r8d, 0x390\n"
    "  cmovne eax, r8d\n"
    "  add rcx, rax\n"
    "  cmp byte ptr [rcx + 0x384], 0\n"
    "  jne 9f\n"
    "  movss xmm2, dword ptr [rcx]\n"
    "  subss xmm2, dword ptr [rdx + 0x40]\n"
    "  movss xmm0, dword ptr [rcx + 4]\n"
    "  subss xmm0, dword ptr [rdx + 0x44]\n"
    "  movss xmm1, dword ptr [rcx + 8]\n"
    "  subss xmm1, dword ptr [rdx + 0x48]\n"
    "  mulss xmm2, xmm2\n"
    "  mulss xmm0, xmm0\n"
    "  mulss xmm1, xmm1\n"
    "  addss xmm2, xmm0\n"
    "  addss xmm2, xmm1\n"
    "  movss xmm0, dword ptr [rcx + 0xc]\n"
    "  addss xmm0, xmm3\n"
    "  mulss xmm0, xmm0\n"
    "  ucomiss xmm2, xmm0\n"
    "  jp 9f\n"
    "  ja 9f\n"
    "  mov byte ptr [rsp + 0x60], 1\n"
    "  lock inc qword ptr [rip + tandem_riders_held]\n"
    "  jmp 9f\n"
    "8:\n"
    "  mov byte ptr [rsp + 0x60], 1\n"
    "  lock inc qword ptr [rip + tandem_riders_kept]\n"
    "9:\n"
    "  movzx eax, byte ptr [rsp + 0x60]\n"
    "  mov qword ptr [rsp + 0x70], rax\n"
    "  movups xmm0, xmmword ptr [rsp]\n"
    "  movups xmm1, xmmword ptr [rsp + 0x10]\n"
    "  movups xmm2, xmmword ptr [rsp + 0x20]\n"
    "  movups xmm3, xmmword ptr [rsp + 0x30]\n"
    "  mov rax, qword ptr [rsp + 0x40]\n"
    "  mov rcx, qword ptr [rsp + 0x48]\n"
    "  mov rdx, qword ptr [rsp + 0x50]\n"
    "  mov r8, qword ptr [rsp + 0x58]\n"
    "  add rsp, 0x68\n"
    "  ret\n"
    TANDEM_RIDERS_SEH(".seh_endproc")

    // The seven copies (riders::Site order).
    TANDEM_RIDERS_SITE_REG(0, "bl", "r11", "r10")
    TANDEM_RIDERS_SITE_REG(1, "r10b", "rsi", "rbx")
    TANDEM_RIDERS_SITE_RECORD(2, "r15", "r8")
    TANDEM_RIDERS_SITE_RECORD(3, "rsi", "r8")
    TANDEM_RIDERS_SITE_REG(4, "r9b", "r14", "r11")
    TANDEM_RIDERS_SITE_RECORD(5, "rcx", "rdx")
    TANDEM_RIDERS_SITE_RECORD(6, "rcx", "rdx")
    TANDEM_RIDERS_SECTION_END
    ".att_syntax prefix\n");
// clang-format on

#undef TANDEM_RIDERS_SITE_RECORD
#undef TANDEM_RIDERS_SITE_REG
#undef TANDEM_RIDERS_KIND2
#undef TANDEM_RIDERS_TO
