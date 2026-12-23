// Riding on the back of a partner's bike (tandem/pillion.hpp).

#include "tandem/pillion.hpp"

#include <doctest/doctest.h>

#include <limits>

using namespace tandem;
using pillion::Offer;

namespace {
// A partner sits on a bike that stands still, its back seat free.
pillion::Asked Waiting() {
  return {.inSession = true,
          .bike = true,
          .driverSeat = true,
          .partnerRides = true,
          .hasBack = true,
          .backFree = true,
          .speed = 0.f};
}
} // namespace

TEST_CASE("pillion: the seat behind a partner is offered on its bike") {
  CHECK(pillion::OfferFor(Waiting()) == Offer::Back);
}

TEST_CASE("pillion: everything else is the game's own answer") {
  for (auto field : {&pillion::Asked::inSession, &pillion::Asked::bike, &pillion::Asked::driverSeat,
                     &pillion::Asked::partnerRides}) {
    auto asked = Waiting();
    asked.*field = false;
    CHECK(pillion::OfferFor(asked) == Offer::Game);
    // whatever the back seat is
    asked.hasBack = asked.backFree = false;
    CHECK(pillion::OfferFor(asked) == Offer::Game);
  }
}

TEST_CASE("pillion: a partner is never thrown off its bike for want of a back seat") {
  auto full = Waiting(); // a third player is on it
  full.backFree = false;
  CHECK(pillion::OfferFor(full) == Offer::None);
  auto without = Waiting(); // built with the switch off, or a layout mismatch
  without.hasBack = false;
  CHECK(pillion::OfferFor(without) == Offer::None);
  auto rolling = Waiting();
  rolling.speed = pillion::kBoardSpeed;
  CHECK(pillion::OfferFor(rolling) == Offer::None);
  rolling.speed = std::numeric_limits<float>::quiet_NaN();
  CHECK(pillion::OfferFor(rolling) == Offer::None);
}

TEST_CASE("pillion: a passenger without its seat is never put at the handlebars") {
  CHECK_FALSE(pillion::MayTakeInstead(true, true, false));
  CHECK(pillion::MayTakeInstead(true, true, true));   // it is the rider
  CHECK(pillion::MayTakeInstead(true, false, false)); // the back seat itself
  CHECK(pillion::MayTakeInstead(false, true, false)); // a car, as before
}

TEST_CASE("pillion: every family of bikes has its seat behind the rider, none for a bike unknown") {
  for (auto family : {"sportbike1_vehicle", "sportbike2_vehicle", "sportbike3_vehicle"}) {
    const auto seat = pillion::SeatOffset(family);
    REQUIRE(seat);
    CHECK(seat->x == 0.f);
    CHECK(seat->y < -0.25f);
    CHECK(seat->y > -0.6f);
    CHECK(seat->z >= 0.f);
  }
  CHECK_FALSE(pillion::SeatOffset("sport1_vehicle"));
  CHECK_FALSE(pillion::SeatOffset(""));
}
