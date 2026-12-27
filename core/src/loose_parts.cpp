#include "tandem/loose_parts.hpp"

#include <algorithm>

namespace tandem::loose {
std::vector<std::size_t> Stretches(const std::vector<bool> &loose, std::size_t most) {
  std::vector<std::size_t> ends;
  std::size_t held = 0;
  for (std::size_t i = 0; i < loose.size(); ++i) {
    if (!loose[i])
      continue;
    if (held >= std::max<std::size_t>(1, most)) {
      ends.push_back(i);
      held = 0;
    }
    ++held;
  }
  ends.push_back(loose.size());
  return ends;
}
} // namespace tandem::loose
