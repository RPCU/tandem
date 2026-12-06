#pragma once

// The population system's forced places' read (0x1403C3BDC on 2.50) with a
// car's riders, in assembly (riders.cpp; engine facts
// docs/research/engine/traffic-police.md §13.231). Include it in one
// translation unit of a program: it defines the thunk's code.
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
//   `tandem_riders_first` to the count, at most 6), al = 1, else 0. Every
//   other register (rax's upper bytes, rcx, r8, xmm0-xmm2 included) is saved
//   on the stack and given back as it came; only al and the flags change.
//   It reads what the engine's read reads (the record's x, y at +0x40,
//   +0x44, the places, the count) and our two globals, writes only its own
//   stack frame and `tandem_riders_kept`. Its frame has unwind data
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
constexpr std::size_t kRecordKind = 0x4D;
constexpr std::uint8_t kRiderKind = 2;
} // namespace tandem::plugin::engine::riders

extern "C" {
// The read + kResumeAt, set before the hook.
extern void *tandem_riders_resume;
// The first forced place that is ours (kPlacesMax: none), at each reference
// update.
extern std::atomic<std::uint32_t> tandem_riders_first;
// Riders our places held (a count for the log).
extern std::atomic<std::uint64_t> tandem_riders_kept;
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
    "  sub rsp, 0x48\n"
    TANDEM_RIDERS_SEH(".seh_stackalloc 0x48")
    TANDEM_RIDERS_SEH(".seh_endprologue")
    "  movups xmmword ptr [rsp], xmm0\n"
    "  movups xmmword ptr [rsp + 0x10], xmm1\n"
    "  movups xmmword ptr [rsp + 0x20], xmm2\n"
    "  mov qword ptr [rsp + 0x30], rcx\n"
    "  mov qword ptr [rsp + 0x38], r8\n"
    "  mov qword ptr [rsp + 0x40], rax\n"
    // The answer, in the saved rax's low byte: the engine's (false) unless
    // the rider is within one of ours.
    "  mov byte ptr [rsp + 0x40], 0\n"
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
    // As the engine reads a place: (x - px)^2 + (y - py)^2 < radius^2;
    // unordered (a NaN) is not within.
    "2:\n"
    "  movss xmm2, dword ptr [rcx]\n"
    "  subss xmm2, dword ptr [rdx + 0x40]\n"
    "  movss xmm0, dword ptr [rcx + 4]\n"
    "  subss xmm0, dword ptr [rdx + 0x44]\n"
    "  movss xmm1, dword ptr [rcx + 8]\n"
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
    "  jmp 9f\n"
    "8:\n"
    "  mov byte ptr [rsp + 0x40], 1\n"
    "  lock inc qword ptr [rip + tandem_riders_kept]\n"
    "9:\n"
    "  movups xmm0, xmmword ptr [rsp]\n"
    "  movups xmm1, xmmword ptr [rsp + 0x10]\n"
    "  movups xmm2, xmmword ptr [rsp + 0x20]\n"
    "  mov rcx, qword ptr [rsp + 0x30]\n"
    "  mov r8, qword ptr [rsp + 0x38]\n"
    "  mov rax, qword ptr [rsp + 0x40]\n"
    "  add rsp, 0x48\n"
    "  ret\n"
    TANDEM_RIDERS_SEH(".seh_endproc")
    TANDEM_RIDERS_SECTION_END
    ".att_syntax prefix\n");
// clang-format on
