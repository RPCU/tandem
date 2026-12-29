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

namespace {
using weather::Follow;
weather::Seen Seen(bool same, float ours, float hosts) {
  return {.same = same, .fresh = true, .ours = ours, .hosts = hosts, .sinceSet = 100.f};
}
} // namespace

TEST_CASE("weather: a guest's sky is laid as it joins, whatever its name says") {
  // Its own weather was changing to the host's: one name, and a fog on the
  // guest for a minute under the host's clear sky (pair-car-paint, 2026-12-27).
  auto seen = Seen(true, 0.1f, 1.f);
  seen.first = true;
  CHECK(weather::FollowHost(seen) == Follow::Lay);
  seen = Seen(false, 1.f, 1.f);
  seen.first = true;
  seen.sinceSet = 0.f;
  CHECK(weather::FollowHost(seen) == Follow::Lay);
  // The name alone to tell by (the engine's feature off), and it agrees.
  seen = Seen(true, -1.f, 1.f);
  seen.first = true;
  CHECK(weather::FollowHost(seen) == Follow::Wait);
}

TEST_CASE("weather: a guest follows a change of the host's, sets back another mod's") {
  // The host's changed (by name): laid, over the host's own time.
  auto seen = Seen(false, 1.f, 0.02f);
  seen.hostChanged = true;
  CHECK(weather::FollowHost(seen) == Follow::Lay);
  // The host's the same: ours changed here is set back past kSettle, however
  // many unchanged repeats came meanwhile.
  CHECK(weather::FollowHost(Seen(false, 1.f, 1.f)) == Follow::SetBack);
  seen = Seen(false, 1.f, 1.f);
  seen.sinceSet = weather::kSettle - 1.f;
  CHECK(weather::FollowHost(seen) == Follow::Wait);
}

TEST_CASE("weather: a sky of the host's name that is elsewhere in its change is laid again") {
  CHECK(weather::FollowHost(Seen(true, 1.f, 1.f)) == Follow::Wait);
  CHECK(weather::FollowHost(Seen(true, 0.4f, 0.45f)) == Follow::Wait); // a word 2 s old
  CHECK(weather::FollowHost(Seen(true, 0.3f, 0.9f)) == Follow::Lay);
  CHECK(weather::FollowHost(Seen(true, 0.3f, 1.f)) == Follow::Lay); // the host skipped time
  // An old word's progress says nothing of now.
  auto seen = Seen(true, 0.6f, 0.3f);
  seen.fresh = false;
  CHECK(weather::FollowHost(seen) == Follow::Wait);
}

TEST_CASE("weather: what the host says of its change") {
  // The cycle's quarter of an hour of the game: under two minutes of ours.
  CHECK(weather::BlendSeconds(0.25f, true) == doctest::Approx(112.5f));
  CHECK(weather::BlendSeconds(10.f, false) == 10.f);
  const auto change = weather::Said({.to = 5, .from = 7, .blend = 60.f, .progress = 0.5f});
  CHECK((change.to == 5 && change.from == 7 && change.blend == 60.f && change.progress == 0.5f));
  for (const auto &over : {weather::Sky{.to = 5, .from = 7, .blend = 60.f, .progress = 1.f},
                           weather::Sky{.to = 5, .from = 5, .blend = 60.f, .progress = 0.5f},
                           weather::Sky{.to = 5, .from = 7, .blend = 0.f, .progress = 0.5f},
                           weather::Sky{.to = 5,
                                        .from = 7,
                                        .blend = 60.f,
                                        .progress = std::numeric_limits<float>::quiet_NaN()}}) {
    const auto said = weather::Said(over);
    CHECK((said.to == 5 && said.from == 0 && said.blend == 0.f && said.progress == 1.f));
  }
  CHECK(weather::Said({.to = 5, .from = 7, .blend = 1e9f, .progress = 0.5f}).blend ==
        proto::kMaxWeatherBlend);
}

TEST_CASE("weather: a word of the host's is laid as of now, never past the change's end") {
  // The load of pair-weather (2026-12-27): a word 7 s old of a change of 90 s,
  // laid as if it were of now, left the partner's fog 8 points behind.
  const proto::World said{
      .weather = 5, .weatherFrom = 7, .weatherBlend = 90.f, .weatherProgress = 0.4f};
  CHECK(weather::AsOf(said, 7.2f).weatherProgress == doctest::Approx(0.48f));
  CHECK(weather::AsOf(said, 0.f) == said);
  CHECK(weather::AsOf(said, -3.f) == said);
  // Over meanwhile: the state itself, with no change to lay.
  const auto over = weather::AsOf(said, 200.f);
  CHECK((over.weather == 5 && over.weatherFrom == 0 && over.weatherProgress == 1.f));
  // No change, or a world that stands still: as said.
  CHECK(weather::AsOf({.weather = 5}, 60.f) == proto::World{.weather = 5});
  auto paused = said;
  paused.timePaused = true;
  CHECK(weather::AsOf(paused, 30.f) == paused);
}
