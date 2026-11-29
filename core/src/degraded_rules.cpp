// What a batch of degradation news says on screen (core/include/tandem/
// degraded.hpp; Degraded.reds asks it through TandemDegradedRules).

#include "tandem/degraded.hpp"

namespace tandem::degraded {
Notice NoticeOf(bool other, bool over, bool fallback, bool chosen) {
  if (other)
    return over ? Notice::OtherBack : Notice::Other;
  if (over)
    return Notice::Back;
  if (fallback)
    return Notice::Fallback;
  if (chosen)
    return Notice::Chosen;
  return Notice::Off;
}

bool EndsSession(bool core, bool chosen, bool over, bool fallback, bool other) {
  return core && !chosen && !over && !fallback && !other;
}
} // namespace tandem::degraded
