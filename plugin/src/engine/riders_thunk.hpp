#pragma once

// The population system's forced places' read (0x1403C3BDC on 2.50) with a
// car's riders, in assembly (riders.cpp; engine facts
// docs/research/engine/traffic-police.md §13.231). Include it in one
// translation unit of a program: it defines the thunk's code. Game 2.51 has no
// such function any more (inlined into its callers): the bytes below are
// 2.50's, kept for the test and the rework; riders.cpp leaves the hook off.
//
// The read is a leaf: (rcx the population system, rdx an entity's record)
// -> al, true when the entity is of kind 0 or 1 (+0x4D & 0xF) and within one
// of the forced places (+0x1C80, 12 bytes each: x, y, radius; the count at
// +0x1CC8). Its seven callers in the exe keep volatile registers across the
// call (rdx, r9, r10, r11: the compiler knew the leaf writes only rax, rcx,
// r8, xmm0-xmm2 and the flags), so no C++ may run in its place: a C++ detour
// clobbered rdx and every game crashed (§13.231).
//
// The thunk (the hook's detour; the hook overwrites the read's first two
// instructions, `mov al, [rdx+0x4D]` and `and al, 0xF`, 5 bytes):
// - runs those two itself, then any kind but 2 goes on in the engine's read
//   at its sixth byte (`cmp al, 1`) with every register as the read would
//   have had it there: the engine's read, whole, as if not hooked;
// - kind 2 (a car's riders; the engine's answer is false, writing only al
//   and the flags): within one of our places (the forced places from
//   `tandem_riders_first` to the count, at most 6), al = 1, else 0; and,
//   only while we have a place, a rider already attached (its handle at
//   +0x20) is held a margin farther (`tandem_riders_margin`): past each of
//   our places' radius, and past its own sphere's (the one the pooling update
//   reads for kind 2: +0x720 when `+0x4C & 0x18` is 0x10, else +0x390; x, y,
//   z, radius; another shape when its byte +0x384 is set, then not held).
//   Without it a rider at its sphere's edge (a car standing 85 m from V) was
//   attached in sight and detached out of range every half second (§13.231).
//   Every other register (rax's upper bytes, rcx, r8, xmm0-xmm3 included) is
//   saved on the stack and given back as it came; only al and the flags
//   change. It reads what the engine's read and its sphere test read (the
//   record's x, y, z at +0x40, its handle, the places, the count, the
//   sphere) and our globals, writes only its own stack frame,
//   `tandem_riders_kept` and `tandem_riders_held`. Its frame has unwind data
//   (`.seh_*`) on Windows.
// tests/riders_thunk_test.cpp runs it on Linux against the engine's bytes
// (`kInPlacesCode`) with every register set: identical for every kind but 2,
// identical but al for kind 2.

#include <array>
#include <atomic>
#include <cstdint>

namespace tandem::plugin::engine::riders {
// The read, whole (0x59 bytes; the startup check, and what the test runs).
constexpr std::array<std::uint8_t, 0x59> kInPlacesCode{
    0x8A, 0x42, 0x4D, 0x24, 0x0F, 0x3C, 0x01, 0x77, 0x17, 0x48, 0x8D, 0x81, 0x80, 0x1C, 0x00,
    0x00, 0x8B, 0x48, 0x48, 0x4C, 0x8D, 0x04, 0x49, 0x4A, 0x8D, 0x0C, 0x80, 0x48, 0x3B, 0xC1,
    0x75, 0x03, 0x32, 0xC0, 0xC3, 0xF3, 0x0F, 0x10, 0x10, 0xF3, 0x0F, 0x5C, 0x52, 0x40, 0xF3,
    0x0F, 0x10, 0x40, 0x04, 0xF3, 0x0F, 0x5C, 0x42, 0x44, 0xF3, 0x0F, 0x10, 0x48, 0x08, 0xF3,
    0x0F, 0x59, 0xC9, 0xF3, 0x0F, 0x59, 0xD2, 0xF3, 0x0F, 0x59, 0xC0, 0xF3, 0x0F, 0x58, 0xD0,
    0x0F, 0x2F, 0xD1, 0x72, 0x06, 0x48, 0x83, 0xC0, 0x0C, 0xEB, 0xC5, 0xB0, 0x01, 0xC3};
// The bytes the hook overwrites (the thunk runs them): where it goes on.
constexpr std::size_t kResumeAt = 5;
// The layout the thunk reads (its immediates below say the same).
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
// A kind 2 entity's sphere (the pooling update's sub-list getter, 0x1403C3B84):
// +0x720 when `class & 0x18` is 0x10, else +0x390; its x, y, z, radius, and a
// byte at +0x384 for another shape (the sphere test, 0x1403C3C48).
constexpr std::size_t kSphere = 0x390;
constexpr std::size_t kSphereOther = 0x720;
constexpr std::uint8_t kSphereClassMask = 0x18;
constexpr std::uint8_t kSphereClassOther = 0x10;
constexpr std::size_t kSphereShape = 0x384;
constexpr std::size_t kSphereRadius = 0xC;
// The sub-list getter whole (0x23 bytes) and the sphere test up to its ret
// (0x47 bytes), as measured on 2.50: what the thunk does as they do.
constexpr std::array<std::uint8_t, 0x23> kSphereOfCode{
    0xF6, 0x42, 0x4D, 0x0F, 0x4C, 0x8B, 0xC9, 0x74, 0x1A, 0x8A, 0x4A, 0x4C,
    0xB8, 0x20, 0x07, 0x00, 0x00, 0x80, 0xE1, 0x18, 0xBA, 0x90, 0x03, 0x00,
    0x00, 0x80, 0xF9, 0x10, 0x0F, 0x45, 0xC2, 0x49, 0x03, 0xC1, 0xC3};
constexpr std::array<std::uint8_t, 0x47> kInSphereCode{
    0x80, 0xB9, 0x84, 0x03, 0x00, 0x00, 0x00, 0x75, 0x3E, 0xF3, 0x0F, 0x10, 0x11, 0xF3, 0x0F,
    0x10, 0x59, 0x08, 0xF3, 0x0F, 0x10, 0x41, 0x04, 0xF3, 0x0F, 0x10, 0x69, 0x0C, 0xF3, 0x0F,
    0x5C, 0x12, 0xF3, 0x0F, 0x5C, 0x5A, 0x08, 0xF3, 0x0F, 0x5C, 0x42, 0x04, 0x0F, 0x28, 0xE2,
    0x0F, 0x14, 0xDD, 0x0F, 0x14, 0xE0, 0xF3, 0x0F, 0x59, 0xED, 0x0F, 0x16, 0xE3, 0x66, 0x0F,
    0x3A, 0x40, 0xE4, 0x7F, 0x0F, 0x2F, 0xEC, 0x0F, 0x93, 0xC0, 0xC3};
} // namespace tandem::plugin::engine::riders

extern "C" {
// The read + kResumeAt, set before the hook.
extern void *tandem_riders_resume;
// The first forced place that is ours (kPlacesMax: none), at each reference
// update.
extern std::atomic<std::uint32_t> tandem_riders_first;
// Riders our places held (a count for the log).
extern std::atomic<std::uint64_t> tandem_riders_kept;
// Attached riders held past their sphere (a count for the log).
extern std::atomic<std::uint64_t> tandem_riders_held;
// How much farther an attached rider is held (m; traffic::kRiderHoldMargin).
extern float tandem_riders_margin;
// The hook's detour. Not a C function: only the read's own jump reaches it.
void tandem_riders_in_places();
}

static_assert(sizeof(std::atomic<std::uint32_t>) == 4 &&
              std::atomic<std::uint32_t>::is_always_lock_free);
static_assert(sizeof(std::atomic<std::uint64_t>) == 8 &&
              std::atomic<std::uint64_t>::is_always_lock_free);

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

// clang-format off
__asm__(
    ".intel_syntax noprefix\n"
    TANDEM_RIDERS_SECTION
    ".globl tandem_riders_in_places\n"
    TANDEM_RIDERS_FUNC("tandem_riders_in_places")
    ".p2align 4, 0x90\n"
    "tandem_riders_in_places:\n"
    // The read's own first two instructions.
    "  mov al, byte ptr [rdx + 0x4d]\n"
    "  and al, 0x0f\n"
    "  cmp al, 2\n"
    "  je tandem_riders_kind2\n"
    // Any other kind: the read goes on at `cmp al, 1`, al = the kind.
    "  jmp qword ptr [rip + tandem_riders_resume]\n"

    ".globl tandem_riders_kind2\n"
    TANDEM_RIDERS_FUNC("tandem_riders_kind2")
    ".p2align 4, 0x90\n"
    "tandem_riders_kind2:\n"
    TANDEM_RIDERS_SEH(".seh_proc tandem_riders_kind2")
    "  sub rsp, 0x58\n"
    TANDEM_RIDERS_SEH(".seh_stackalloc 0x58")
    TANDEM_RIDERS_SEH(".seh_endprologue")
    "  movups xmmword ptr [rsp], xmm0\n"
    "  movups xmmword ptr [rsp + 0x10], xmm1\n"
    "  movups xmmword ptr [rsp + 0x20], xmm2\n"
    "  movups xmmword ptr [rsp + 0x30], xmm3\n"
    "  mov qword ptr [rsp + 0x40], rcx\n"
    "  mov qword ptr [rsp + 0x48], r8\n"
    "  mov qword ptr [rsp + 0x50], rax\n"
    // The answer, in the saved rax's low byte: the engine's (false) unless
    // the rider is within one of ours.
    "  mov byte ptr [rsp + 0x50], 0\n"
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
    "  mov rcx, qword ptr [rsp + 0x40]\n"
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
    "  mov byte ptr [rsp + 0x50], 1\n"
    "  lock inc qword ptr [rip + tandem_riders_held]\n"
    "  jmp 9f\n"
    "8:\n"
    "  mov byte ptr [rsp + 0x50], 1\n"
    "  lock inc qword ptr [rip + tandem_riders_kept]\n"
    "9:\n"
    "  movups xmm0, xmmword ptr [rsp]\n"
    "  movups xmm1, xmmword ptr [rsp + 0x10]\n"
    "  movups xmm2, xmmword ptr [rsp + 0x20]\n"
    "  movups xmm3, xmmword ptr [rsp + 0x30]\n"
    "  mov rcx, qword ptr [rsp + 0x40]\n"
    "  mov r8, qword ptr [rsp + 0x48]\n"
    "  mov rax, qword ptr [rsp + 0x50]\n"
    "  add rsp, 0x58\n"
    "  ret\n"
    TANDEM_RIDERS_SEH(".seh_endproc")
    TANDEM_RIDERS_SECTION_END
    ".att_syntax prefix\n");
// clang-format on
