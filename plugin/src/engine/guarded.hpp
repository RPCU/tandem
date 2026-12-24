#pragma once

#include <windows.h>

#include <cstddef>
#include <cstdint>
#include <cstring>
#include <type_traits>

// The plugin's one guard against a fault: a read of the game's memory, or a
// call into it, at an address that may be gone or not laid out as measured.
//
// Every guard goes through here (tools/guards-check.py: no other __try in
// plugin/). Built without /EHa, clang covers only the calls inside a __try: a
// plain read there faults through it, a memcpy too, and with no call inside
// the handler is left out altogether (13 of our 51 were, the DLL of
// 189e31ac1, 2026-12-24). So the body runs in a function of its own, never
// inlined: the call to it is what the __try holds, and a fault anywhere in it
// is caught.
namespace tandem::plugin::engine {
template <class R, class Body> __declspec(noinline) R RunGuarded(Body &body) { return body(); }

// What `body` returns, or `failed` when it faults. It ends where it faulted,
// with no destructor run: no lock, string or handle of its own inside, and
// what it wrote to captured variables before that may or may not be there.
template <class R, class Body>
__declspec(noinline) R Guarded(std::type_identity_t<R> failed, Body body) {
  static_assert(std::is_trivially_destructible_v<R> && std::is_trivially_destructible_v<Body>);
  __try {
    return RunGuarded<R>(body);
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return failed;
  }
}

// `size` bytes from `from`. False: not all of them could be read (or written).
inline bool CopyOut(const void *from, void *to, std::size_t size) {
  return Guarded<bool>(false, [=] {
    std::memcpy(to, from, size);
    return true;
  });
}

// The T at `address`. False: no user address, or not readable.
template <class T> bool ReadAt(std::uintptr_t address, T &value) {
  if (address < 0x10000 || address > 0x00007FFFFFFFFFF0)
    return false;
  return CopyOut(reinterpret_cast<const void *>(address), &value, sizeof(T));
}
} // namespace tandem::plugin::engine
