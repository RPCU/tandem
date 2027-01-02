// A guest's seat in the host's calls (tandem/guest_call.hpp): in, out and back
// as often as it wants, and every way a call ends.

#include "tandem/guest_call.hpp"

#include <doctest/doctest.h>

using tandem::story::CallShown;
using tandem::story::GuestCall;

namespace {
constexpr std::uint64_t kJudy = 11, kPanam = 12;
constexpr std::int32_t kRings = 1, kOn = 2, kOver = 3;
} // namespace

TEST_CASE("the host's call is the host's until a guest takes it, then out and back at will") {
  GuestCall call;
  CHECK_FALSE(call.Live());
  call.Told(kJudy, kRings);
  CHECK(call.Live());
  CHECK(call.Shown(false, 0.f) == CallShown::None);
  call.Take();
  CHECK(call.Shown(false, 0.1f) == CallShown::Rings);
  call.Told(kJudy, kOn); // picked up: the same call
  CHECK(call.Shown(false, 0.2f) == CallShown::On);

  float now = 1.f;
  for (int i = 0; i < 5; ++i) {
    call.HangUp();
    CHECK(call.Left());
    CHECK_FALSE(call.In());
    CHECK(call.Live()); // the host's goes on
    CHECK(call.Shown(false, now) == CallShown::None);
    call.Take();
    CHECK(call.In());
    // The phone's view still closes: back once it has.
    CHECK(call.Shown(false, now + 0.5f) == CallShown::None);
    CHECK(call.Shown(false, now + 1.1f) == CallShown::On);
    now += 3.f;
  }
  call.Told(kJudy, kOver);
  CHECK(call.Shown(false, now) == CallShown::None);
  call.Take(); // none to take
  CHECK_FALSE(call.In());
}

TEST_CASE("the host's call ends while a guest is out, or coming back") {
  GuestCall call;
  call.Told(kJudy, kOn);
  call.Take();
  CHECK(call.Shown(false, 0.f) == CallShown::On);
  call.HangUp();
  CHECK(call.Shown(false, 1.f) == CallShown::None);
  call.Take();
  call.Told(kJudy, kOver);
  CHECK(call.Shown(false, 2.5f) == CallShown::None);
  // The next one is a new call: neither taken nor hung up.
  call.Told(kJudy, kRings);
  CHECK_FALSE(call.In());
  CHECK_FALSE(call.Left());
}

TEST_CASE("a guest that listens to them all: each call comes, one hung up stays off") {
  GuestCall call;
  call.Listen(true);
  call.Told(kJudy, kRings);
  CHECK(call.Shown(false, 0.f) == CallShown::Rings);
  call.HangUp();
  call.Told(kJudy, kOn); // the host picked up: still not ours
  CHECK(call.Shown(false, 5.f) == CallShown::None);
  // A second call, with no end said of the first.
  call.Told(kPanam, kRings);
  CHECK(call.Shown(false, 6.5f) == CallShown::Rings);
  call.Listen(false);
  CHECK(call.Shown(false, 7.f) == CallShown::None);
  CHECK_FALSE(call.Left());
  call.Listen(true);
  call.Clear(false); // our line lost: the choice stays
  CHECK_FALSE(call.Live());
  CHECK(call.Listens());
  call.Clear(true);
  CHECK_FALSE(call.Listens());
}

TEST_CASE("our own call, or our V down, keeps the host's off our phone, and it comes back") {
  GuestCall call;
  call.Told(kJudy, kOn);
  call.Take();
  CHECK(call.Shown(false, 0.f) == CallShown::On);
  CHECK(call.Shown(true, 1.f) == CallShown::None);
  CHECK(call.In()); // the seat is kept
  CHECK(call.Shown(false, 9.f) == CallShown::On);
  CHECK(call.Shown(true, 10.f) == CallShown::None);
  call.Told(kJudy, kOver);
  CHECK(call.Shown(false, 20.f) == CallShown::None);
}
