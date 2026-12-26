#pragma once

// How fast the host's world runs, from the clock its World messages say
// (time-menus, time-tutorial: no menu of the host's slows it). A host sends
// one every 10 s, and at a join the last it said, up to 10 s old: the time
// from that one to the next is no measure (81 game seconds "in 1.0 s", rate
// 77.99 for 8.1, time-tutorial 2026-12-25), so it starts at the second.

#include <cstdint>
#include <optional>

namespace tandem::sim {
struct Pace {
  std::int32_t gameSeconds;
  double realSeconds;
  double Rate() const { return gameSeconds / realSeconds; }
};

class HostPace {
public:
  // A World heard at `nowSeconds` (real time): the pace since the one
  // before, when that one was fresh and over a second ago.
  std::optional<Pace> Heard(std::int32_t gameSeconds, double nowSeconds) {
    std::optional<Pace> pace;
    if (m_heard >= 2 && nowSeconds - m_at > 1.0)
      pace = Pace{gameSeconds - m_game, nowSeconds - m_at};
    if (m_heard < 2)
      ++m_heard;
    m_game = gameSeconds;
    m_at = nowSeconds;
    return pace;
  }

private:
  int m_heard{};
  std::int32_t m_game{};
  double m_at{};
};
} // namespace tandem::sim
