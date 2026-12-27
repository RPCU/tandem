#pragma once

// A value that threads copy while another replaces it: counted references
// above all (an engine handle's copy is not atomic: read as it is taken out,
// it counts a reference on a counter already freed). The lock is held for the
// copy or the swap only; what goes away is let go by the caller, after it: no
// destructor, so no engine call, ever runs under it.

#include <mutex>
#include <utility>

namespace tandem {
template <class T> class Guarded {
public:
  T Copy() const {
    std::lock_guard lock(m_mutex);
    return m_value;
  }

  // The new one in, the old one out.
  [[nodiscard]] T Exchange(T value) {
    {
      std::lock_guard lock(m_mutex);
      std::swap(m_value, value);
    }
    return value;
  }

private:
  mutable std::mutex m_mutex;
  T m_value{};
};
} // namespace tandem
