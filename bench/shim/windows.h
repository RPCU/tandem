#pragma once

// What two diagnostics of the plugin name of Windows; no memory is readable
// here, and a source that needs more is not in the bench (bench/CMakeLists.txt).

#include <cstddef>
#include <cstdint>

struct MEMORY_BASIC_INFORMATION {
  std::uint32_t State{}, Protect{};
};
inline constexpr std::uint32_t MEM_COMMIT = 0x1000, PAGE_READONLY = 2, PAGE_READWRITE = 4,
                               PAGE_EXECUTE_READ = 0x20, PAGE_GUARD = 0x100;
inline std::size_t VirtualQuery(const void *, MEMORY_BASIC_INFORMATION *, std::size_t) { return 0; }

// The thread probe's (threads.cpp): the bench's clock, a number per thread.
std::uint64_t GetTickCount64();
std::uint32_t GetCurrentThreadId();
