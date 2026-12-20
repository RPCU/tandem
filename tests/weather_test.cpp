// The rain's wetness on a guest: the host's (tandem/weather.hpp).

#include "tandem/protocol.hpp"
#include "tandem/weather.hpp"

#include <doctest/doctest.h>

#include <limits>

using namespace tandem;

TEST_CASE("weather: a guest takes the host's wetness when it is off by more than the slack") {
  CHECK(weather::SetsWetness(0.f, 0.8f));         // it joined: dry streets, the host's wet
  CHECK(weather::SetsWetness(1.f, 0.5f));         // the host's dried more
  CHECK_FALSE(weather::SetsWetness(0.5f, 0.51f)); // the same rain since: left alone
  CHECK_FALSE(weather::SetsWetness(0.5f, 0.5f));
  CHECK(weather::SetsWetness(0.5f, 0.5f + weather::kWetnessSlack + 0.01f));
}

TEST_CASE("weather: nothing is set from a word without wetness, or onto one we cannot read") {
  CHECK_FALSE(weather::SetsWetness(0.f, proto::kNoWetness));
  CHECK_FALSE(weather::SetsWetness(0.f, 1.5f));
  CHECK_FALSE(weather::SetsWetness(-1.f, 0.8f)); // ours unreadable (the feature is off)
  CHECK_FALSE(weather::SetsWetness(std::numeric_limits<float>::quiet_NaN(), 0.8f));
  CHECK_FALSE(weather::SetsWetness(0.f, std::numeric_limits<float>::quiet_NaN()));
}

TEST_CASE("weather: a guest blends into a change of the host's, sets back another mod's") {
  using weather::Follow;
  // The host's changed (by name), or never set here: blended into.
  CHECK(weather::FollowHost(true, true, 100.f) == Follow::Blend);
  CHECK(weather::FollowHost(false, false, 0.f) == Follow::Blend);
  // The host's the same: ours changed here past the blend is set back,
  // however many unchanged repeats came meanwhile.
  CHECK(weather::FollowHost(false, true, weather::kSettle + 1.f) == Follow::SetBack);
  // Within the blend: left alone.
  CHECK(weather::FollowHost(false, true, weather::kSettle - 1.f) == Follow::Wait);
}
