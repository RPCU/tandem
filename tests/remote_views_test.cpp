// A V's remote view without the game (docs/architecture/remote-views.md):
// the rules of RemoteView.reds and its callers, tandem/remote_views.hpp.

#include "tandem/remote_views.hpp"

#include <doctest/doctest.h>

#include <cstdint>

using namespace tandem;
using namespace tandem::remote_views;

namespace {
constexpr std::int32_t kOther = 0, kCamera = 1, kTurret = 2, kVehicle = 3, kDevice = 4, kOptics = 5;

proto::Activity Remote(proto::PlayerId player, std::uint32_t sort, proto::Vec3 view,
                       std::uint32_t traffic = 0) {
  return proto::Activity{.player = player,
                         .kind = proto::ActivityKind::Remote,
                         .entry = sort,
                         .anchor = view,
                         .traffic = traffic};
}

proto::Activity Busy(proto::PlayerId player, proto::ActivityKind kind, std::uint32_t traffic = 0) {
  return proto::Activity{
      .player = player, .kind = kind, .anchor = {5.f, 6.f, 7.f}, .traffic = traffic};
}
} // namespace

TEST_CASE("remote views: what our V controls, from what the game says it holds") {
  CHECK(SortOf(true, true, false, false, false) == kCamera);
  CHECK(SortOf(true, false, true, false, false) == kTurret);
  CHECK(SortOf(true, false, false, false, false) == kDevice); // a sniper nest, a quest's device
  // The takeover's object comes first: a car driven remotely beside it is not read.
  CHECK(SortOf(true, true, false, true, false) == kCamera);
  CHECK(SortOf(true, false, false, true, false) == kDevice);
  CHECK(SortOf(false, false, false, true, false) == kVehicle);
  CHECK(SortOf(false, false, false, false, false) == kNone);
  // Only a held object is a camera or a turret.
  CHECK(SortOf(false, true, true, false, false) == kNone);
  // A partner's eyes, only with nothing else held (a takeover or a car
  // begun while looking: the look ends, optics.hpp's Busy).
  CHECK(SortOf(false, false, false, false, true) == kOptics);
  CHECK(SortOf(true, true, false, false, true) == kCamera);
  CHECK(SortOf(false, false, false, true, true) == kVehicle);
}

TEST_CASE("remote views: the takeover's NoCameraControl is our view, not the story's") {
  CHECK(IsOwnRestriction(true, false, true, kCamera, false));
  CHECK(IsOwnRestriction(true, false, true, kTurret, false));
  CHECK(IsOwnRestriction(true, false, true, kDevice, false));
  CHECK(IsOwnRestriction(true, false, true, kOther, false));
  // Another restriction, no view, a car driven remotely, the quest's takeover.
  CHECK_FALSE(IsOwnRestriction(false, false, true, kCamera, false));
  CHECK_FALSE(IsOwnRestriction(true, false, false, kNone, false));
  CHECK_FALSE(IsOwnRestriction(true, false, true, kVehicle, false));
  CHECK_FALSE(IsOwnRestriction(true, false, true, kCamera, true));
  // Through a partner's optics our V is held still and its camera too: both ours.
  CHECK(IsOwnRestriction(true, false, true, kOptics, false));
  CHECK(IsOwnRestriction(false, true, true, kOptics, false));
  // NoMovement under a device's takeover, or with no view, is the story's.
  CHECK_FALSE(IsOwnRestriction(false, true, true, kCamera, false));
  CHECK_FALSE(IsOwnRestriction(false, true, false, kNone, false));
}

TEST_CASE("remote views: our bubble is centred on the view while there is one") {
  const Point view{10.f, 20.f, 30.f, 1.f}, body{1.f, 2.f, 3.f, 1.f};
  CHECK(Centre(true, view, body) == view);
  CHECK(Centre(false, view, body) == body);
}

TEST_CASE("remote views: another player's, from its activity") {
  Others others;
  others[2] = Remote(2, kTurret, {10.f, -4.f, 3.f}, 17);
  others[3] = Busy(3, proto::ActivityKind::Workspot);
  others[4] = Remote(4, kCamera, {0.f, 0.f, 0.f}); // its view not said
  others[5] = Remote(5, 300, {1.f, 0.f, 0.f});     // entry as said, beyond int8

  SUBCASE("sort") {
    CHECK(SortOf(others, 2) == kTurret);
    CHECK(SortOf(others, 3) == kNone); // busy, not in a view
    CHECK(SortOf(others, 4) == kCamera);
    CHECK(SortOf(others, 5) == 300);
    CHECK(SortOf(others, 9) == kNone); // not heard
  }
  SUBCASE("view") {
    CHECK(ViewOf(others, 2) == Point{10.f, -4.f, 3.f, 1.f});
    CHECK(ViewOf(others, 3) == Point{}); // an anchor is no view
    CHECK(ViewOf(others, 4) == Point{}); // at the origin: none
    CHECK(ViewOf(others, 5) == Point{1.f, 0.f, 0.f, 1.f});
    CHECK(ViewOf(others, 9) == Point{});
  }
  SUBCASE("its bubble's centre") {
    const Point body{100.f, 200.f, 5.f, 1.f};
    CHECK(CentreOf(others, 2, body) == Point{10.f, -4.f, 3.f, 1.f});
    CHECK(CentreOf(others, 3, body) == body);
    CHECK(CentreOf(others, 4, body) == body);
    // A body not known (W 0) stays so.
    CHECK(CentreOf(others, 9, Point{}) == Point{});
  }
}

TEST_CASE("remote views: seated is a seat that is not the remote drive's") {
  CHECK(Seated(true, false));
  CHECK_FALSE(Seated(true, true)); // its own car driven remotely: on foot
  CHECK_FALSE(Seated(false, false));
  CHECK_FALSE(Seated(false, true));
}

TEST_CASE("remote views: who drives a shared vehicle remotely") {
  Others others;
  others[2] = Busy(2, proto::ActivityKind::Workspot, 7); // traffic only counts in a view
  others[3] = Remote(3, kVehicle, {1.f, 1.f, 1.f}, 7);
  others[4] = Remote(4, kVehicle, {2.f, 2.f, 2.f}, 7);
  others[5] = Remote(5, kVehicle, {3.f, 3.f, 3.f}, 9);
  CHECK(RemoteDriverOf(others, 7) == 3); // the first in player order
  CHECK(RemoteDriverOf(others, 9) == 5);
  CHECK(RemoteDriverOf(others, 8) == 0);
  CHECK(RemoteDriverOf(others, 0) == 0); // no shared vehicle
  others[6] = Remote(6, kVehicle, {3.f, 3.f, 3.f}, 0);
  CHECK(RemoteDriverOf(others, 0) == 0);
  CHECK(RemoteDriverOf(Others{}, 7) == 0);
}

TEST_CASE("remote views: whose a car is for a takeover") {
  CHECK(TakenBy(1, 2, 3) == 2); // a copy: its owner's
  CHECK(TakenBy(1, 0, 3) == 3); // driven remotely by another
  CHECK(TakenBy(1, 0, 0) == 0); // ours to take
  CHECK(TakenBy(0, 2, 3) == 0); // no session
}

TEST_CASE("remote views: a refused takeover's words") {
  CHECK(RefusedTheirs(2, 2, 0));       // its copy here, nobody of ours owns it
  CHECK_FALSE(RefusedTheirs(2, 2, 1)); // a car of ours it rides
  CHECK_FALSE(RefusedTheirs(2, 3, 0)); // another's copy it drives
  CHECK_FALSE(RefusedTheirs(2, 0, 0)); // a shared car it drives remotely
}

TEST_CASE("remote views: our own car driven remotely") {
  CHECK(OurOwnCar(0, 0, true, false)); // our garage's
  CHECK(OurOwnCar(0, 0, false, true)); // one our V took
  CHECK(OurOwnCar(0, 0, true, true));
  CHECK_FALSE(OurOwnCar(0, 0, false, false)); // a world car
  CHECK_FALSE(OurOwnCar(2, 0, true, false));  // a partner's copy
  CHECK_FALSE(OurOwnCar(0, 5, true, true));   // a shared world vehicle
}

TEST_CASE("remote views: our view sampled against the last") {
  CHECK(Changed(kCamera, true, true, kCamera) == Change::Same);
  CHECK(Changed(kNone, true, false, kNone) == Change::Same);
  CHECK(Changed(kNone, true, true, kCamera) == Change::Viewing);
  CHECK(Changed(kCamera, false, true, kCamera) == Change::Viewing); // along a chain
  CHECK(Changed(kCamera, true, true, kTurret) == Change::Viewing);
  CHECK(Changed(kCamera, false, false, kNone) == Change::Back);
  CHECK(Changed(kOther, false, false, kNone) == Change::Back);
  CHECK(Changed(kNone, false, false, kNone) == Change::Store);
}

TEST_CASE("remote views: a held device that is no sensor device, said once") {
  CHECK(SayUnshared(true, kDevice, false, false));
  CHECK_FALSE(SayUnshared(true, kDevice, false, true)); // said for this one
  CHECK_FALSE(SayUnshared(true, kDevice, true, false)); // a sniper nest's aim travels
  CHECK_FALSE(SayUnshared(true, kCamera, false, false));
  CHECK_FALSE(SayUnshared(true, kVehicle, false, false));
  CHECK_FALSE(SayUnshared(false, kDevice, false, false));
}

TEST_CASE("remote views: said again each 8 m, or when anything else changed") {
  constexpr std::int32_t kRemoteKind = 9, kWorkspot = 1;
  CHECK(SayView(kRemoteKind, kVehicle, kVehicle, 0xA, 0xA, 7, 7, 0.f) == Say::Hold);
  CHECK(SayView(kRemoteKind, kVehicle, kVehicle, 0xA, 0xA, 7, 7, 7.999f) == Say::Hold);
  CHECK(SayView(kRemoteKind, kVehicle, kVehicle, 0xA, 0xA, 7, 7, 8.f) == Say::Again);
  CHECK(SayView(kRemoteKind, kVehicle, kVehicle, 0xA, 0xA, 7, 8, 0.f) == Say::Again); // handed
  CHECK(SayView(kRemoteKind, kCamera, kTurret, 0xA, 0xA, 0, 0, 0.f) == Say::Again);
  CHECK(SayView(kRemoteKind, kCamera, kCamera, 0xA, 0xB, 0, 0, 0.f) == Say::New);
  CHECK(SayView(kWorkspot, kCamera, kCamera, 0xA, 0xA, 0, 0, 0.f) == Say::New);
  CHECK(SayView(0, 0, kCamera, 0, 0xA, 0, 0, 0.f) == Say::New);
}

TEST_CASE("remote views: our V is not slowed in a view, dead or mounted") {
  CHECK(SelfFactor(0.5f, false, false) == 0.5f);
  CHECK(SelfFactor(0.5f, false, true) == 1.0f);
  CHECK(SelfFactor(0.5f, true, false) == 1.0f);
  CHECK(SelfFactor(0.9989f, false, true) == 1.0f);
  // At 0.999 or more it is its own speed already: kept as given.
  CHECK(SelfFactor(0.999f, false, true) == 0.999f);
  CHECK(SelfFactor(1.0f, false, true) == 1.0f);
  CHECK(SelfFactor(1.0f, false, false) == 1.0f);
}
