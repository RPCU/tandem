// What a batch of degradation news says on screen (core/include/tandem/
// degraded.hpp; Degraded.reds asks it through TandemDegradedRules).

#include "tandem/degraded.hpp"

#include <doctest/doctest.h>

using namespace tandem;
using degraded::Notice;

TEST_CASE("degraded rules: the notice by the batch's first entry") {
  // NoticeOf(other, over, fallback, chosen)
  CHECK(degraded::NoticeOf(true, false, false, false) == Notice::Other);
  CHECK(degraded::NoticeOf(true, true, false, false) == Notice::OtherBack);
  CHECK(degraded::NoticeOf(true, false, true, true) == Notice::Other);
  CHECK(degraded::NoticeOf(false, true, true, true) == Notice::Back);
  CHECK(degraded::NoticeOf(false, false, true, true) == Notice::Fallback);
  CHECK(degraded::NoticeOf(false, false, false, true) == Notice::Chosen);
  CHECK(degraded::NoticeOf(false, false, false, false) == Notice::Off);
}

TEST_CASE("degraded rules: only a core feature of ours gone off ends the session") {
  // EndsSession(core, chosen, over, fallback, other)
  CHECK(degraded::EndsSession(true, false, false, false, false));
  CHECK_FALSE(degraded::EndsSession(false, false, false, false, false));
  CHECK_FALSE(degraded::EndsSession(true, true, false, false, false));
  CHECK_FALSE(degraded::EndsSession(true, false, true, false, false));
  CHECK_FALSE(degraded::EndsSession(true, false, false, true, false));
  CHECK_FALSE(degraded::EndsSession(true, false, false, false, true));
}

TEST_CASE("degraded rules: a bad day's notices are paced, the rest told as one count") {
  using degraded::Pace;
  constexpr std::uint64_t s = 1'000'000;
  degraded::Pacer pacer;
  // Three batches one by one (each a few seconds apart, as the plugin hands
  // them out)...
  CHECK(pacer.Next(10 * s, false) == Pace::One);
  CHECK(pacer.Next(16 * s, false) == Pace::One);
  CHECK(pacer.Next(22 * s, false) == Pace::One);
  // ...then what is queued, once, as a count, and nothing for a window.
  CHECK(pacer.Next(28 * s, false) == Pace::Summary);
  CHECK(pacer.QuietUntil() == 28 * s + degraded::kBurstWindowUs);
  CHECK(pacer.Next(40 * s, false) == Pace::Quiet);
  CHECK(pacer.Next(87 * s, false) == Pace::Quiet);
  // A core feature gone off is never held back.
  CHECK(pacer.Next(50 * s, true) == Pace::One);
  // The window over: one by one again.
  CHECK(pacer.Next(88 * s, false) == Pace::One);
  CHECK(pacer.Next(94 * s, false) == Pace::One);
  // A calm day never reaches the count: batches a minute apart.
  degraded::Pacer calm;
  for (std::uint64_t i = 0; i < 10; ++i)
    CHECK(calm.Next(i * 25 * s, false) == Pace::One);
  // A new session starts afresh.
  pacer.Reset();
  CHECK(pacer.Next(95 * s, false) == Pace::One);
}
