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
Pace Pacer::Next(std::uint64_t nowUs, bool endsSession) {
  std::erase_if(m_saidUs, [&](std::uint64_t at) { return nowUs - at >= kBurstWindowUs; });
  if (endsSession) {
    m_saidUs.push_back(nowUs);
    return Pace::One;
  }
  if (nowUs < m_quietUntilUs)
    return Pace::Quiet;
  if (m_saidUs.size() < kBurst) {
    m_saidUs.push_back(nowUs);
    return Pace::One;
  }
  // The burst is spent: one count, then quiet for a whole window.
  m_quietUntilUs = nowUs + kBurstWindowUs;
  m_saidUs.clear();
  return Pace::Summary;
}

void Pacer::Reset() {
  m_saidUs.clear();
  m_quietUntilUs = 0;
}
} // namespace tandem::degraded
