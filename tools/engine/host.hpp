// The game's program (and its libraries) mapped into a Linux process: its
// functions are called as they are, its Windows imports answered by win32.cpp.
// Nothing of the game is in the repository or written to disk
// (docs/architecture/testing.md, "The engine outside the game").
#pragma once
#include <cstddef>
#include <cstdint>
#define MS __attribute__((ms_abi))
using u8 = uint8_t;
using u16 = uint16_t;
using u32 = uint32_t;
using u64 = uint64_t;
using i32 = int32_t;
using i64 = int64_t;
void *Win32(const char *name);    // our answer to an import, or null
void HostThreadInit();            // the thread's Windows block (gs) and TLS
u64 HostModule(const char *name); // a mapped file's base by its name, or 0
extern bool g_verbose, g_threads;
extern "C" {
u64 host_map(const char *path);
u64 host_export(u64 base, const char *name);
int host_call(u64 va, const u64 *args, int n, u64 *out); // out: rax, xmm0; 0 when it returned
u64 host_callback(u64 (*fn)(u64 *regs));                 // regs: rcx rdx r8 r9 stack xmm0-3
void host_import(const char *name, u64 fn);              // before host_map
void host_option(const char *name, int value);           // "verbose", "threads"
const char *host_fault();                                // the last fault, in words
}
