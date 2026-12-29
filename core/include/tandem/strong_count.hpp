#pragma once

// The engine's weak handle to a thing that others let go of: a count of who
// holds it, 0 once it is gone, its memory given to something else (docs/
// research/engine/appearance.md §13.530).

#include <atomic>
#include <cstdint>

namespace tandem {
// One more holds it. False: it is gone, and must not be looked at.
inline bool TakeStrong(std::int32_t &count) {
  std::atomic_ref<std::int32_t> held(count);
  for (auto now = held.load(std::memory_order_relaxed); now != 0;)
    if (held.compare_exchange_weak(now, now + 1, std::memory_order_acquire))
      return true;
  return false;
}
} // namespace tandem
