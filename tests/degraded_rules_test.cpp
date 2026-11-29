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
