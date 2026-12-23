// The host clock as the game stamps with it (tandem/host_clock.hpp), and a
// guest's stamps across sessions: a real host and guest over loopback UDP.

#include "ports.hpp"
#include "slowdown.hpp"
#include "tandem/endpoint.hpp"
#include "tandem/host_clock.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <chrono>
#include <cstdlib>
#include <functional>
#include <optional>
#include <string>
#include <vector>

using namespace std::chrono_literals;
using namespace tandem;

TEST_CASE("the game's copy of the host clock: none until known, forgotten at the end") {
  clock::HostClock game;
  CHECK_FALSE(game.Known());
  CHECK(game.NowUs(5'000'000) == 5'000'000); // our own clock, for reading
  CHECK(game.StampUs(5'000'000) == 0);       // the endpoint stamps it
  CHECK(game.HostOf(4'000'000) == 0);

  game.Follow(false, 7'000'000); // not in a session yet: its offset is nobody's
  CHECK_FALSE(game.Known());
  CHECK(game.StampUs(5'000'000) == 0);

  game.Follow(true, 7'000'000);
  CHECK(game.Known());
  CHECK(game.NowUs(5'000'000) == 12'000'000);
  CHECK(game.StampUs(5'000'000) == 12'000'000);
  CHECK(game.HostOf(4'000'000) == 11'000'000); // a moment of ours, on the host's clock
  CHECK(game.HostOf(0) == 0);                  // none stays none

  game.Follow(true, -3'000'000); // a host whose clock is behind ours
  CHECK(game.StampUs(5'000'000) == 2'000'000);
  CHECK(game.HostOf(1'000'000) == 1); // before its clock began: long ago, not none

  game.Forget(); // the session ended, or a try failed
  CHECK_FALSE(game.Known());
  CHECK(game.StampUs(5'000'000) == 0);
  CHECK(game.NowUs(5'000'000) == 5'000'000);
}

TEST_CASE("a stamp from outside the session's clock is stamped again") {
  constexpr std::uint64_t since = 100'000'000, now = 160'000'000;
  CHECK(clock::Stale(0, since, now));
  CHECK_FALSE(clock::Stale(now, since, now));
  CHECK_FALSE(clock::Stale(since, since, now));
  CHECK_FALSE(clock::Stale(now + clock::kStampSlackUs, since, now)); // a pass old offset
  CHECK_FALSE(clock::Stale(since - clock::kStampSlackUs, since, now));
  CHECK(clock::Stale(since - clock::kStampSlackUs - 1, since, now)); // before the Welcome
  CHECK(clock::Stale(now + clock::kStampSlackUs + 1, since, now));   // another session's
  CHECK(clock::Stale(1, since, now));
}

namespace {
using test::NextPort;

// A machine whose clock reads `aheadUs` more than ours (another host's).
class AheadClock : public net::ClockSource {
public:
  explicit AheadClock(std::uint64_t aheadUs) : m_aheadUs(aheadUs) {}
  std::uint64_t Now() override { return Steady() + m_aheadUs; }
  std::uint64_t Peek() override { return Steady() + m_aheadUs; }

private:
  static std::uint64_t Steady() {
    return static_cast<std::uint64_t>(std::chrono::duration_cast<std::chrono::microseconds>(
                                          std::chrono::steady_clock::now().time_since_epoch())
                                          .count());
  }
  std::uint64_t m_aheadUs;
};

// An endpoint and the clock its machine runs on (nullptr: ours).
struct OnClock {
  Endpoint *endpoint;
  net::ClockSource *clock;
};

std::vector<SessionEvent> UpdateOn(const OnClock &side) {
  net::SetThreadClock(side.clock);
  auto events = side.endpoint->Update(1ms);
  net::SetThreadClock(nullptr);
  return events;
}

// Runs every side until `done` holds; `pass` after each round (the
// plugin's net pass: the game's copy of the clock follows the guest's).
bool PumpOn(std::vector<OnClock> sides,
            const std::function<bool(std::size_t, const std::vector<SessionEvent> &)> &done,
            const std::function<void()> &pass, std::chrono::milliseconds limit = 3s) {
  const auto deadline = std::chrono::steady_clock::now() + test::Patience(limit);
  bool finished = false;
  while (!finished && std::chrono::steady_clock::now() < deadline) {
    for (std::size_t i = 0; i < sides.size(); ++i)
      finished = done(i, UpdateOn(sides[i])) || finished;
    pass();
  }
  return finished;
}

std::unique_ptr<Endpoint> HostOn(net::ClockSource *machine, std::uint16_t port) {
  std::string error;
  net::SetThreadClock(machine);
  auto host = Endpoint::Host({"host"}, port, error);
  net::SetThreadClock(nullptr);
  REQUIRE_MESSAGE(host, error);
  return host;
}

proto::QuestInteract Ask(std::uint32_t n, std::uint64_t timeUs) {
  return {.target = 0x1000 + n,
          .choice = 0x2000 + n,
          .seq = n,
          .position = {1.f, 2.f, 3.f},
          .timeUs = timeUs,
          .verdict = proto::kInteractAsk};
}

std::int64_t Signed(std::uint64_t us) { return static_cast<std::int64_t>(us); }
} // namespace

// hostworld-crash, 2026-12-22: a guest's TrafficStates reached the host
// 7854 s behind its clock seconds after a join that followed two failed
// tries. The game stamped with its copy of the offset, unknown (0: its own
// clock) until the net pass after the Welcome, never reset between
// sessions; what it queued before was sent once joined.
TEST_CASE("a rejoin stamps nothing with an earlier session's clock, nor its own") {
  constexpr std::uint64_t kHour = 3'600'000'000ULL;
  AheadClock machineA(5 * kHour), machineB(1 * kHour);
  clock::HostClock game; // the plugin's Runtime copy, set by its net pass
  Endpoint *current = nullptr;
  const auto pass = [&] {
    if (current)
      game.Follow(current->IsJoined(), Signed(current->HostNowUs()) - Signed(net::NowUs()));
  };
  const auto heardBy = [](std::vector<proto::QuestInteract> &asks) {
    return [&asks](std::size_t i, const std::vector<SessionEvent> &events) {
      if (i == 0)
        for (const auto &event : events)
          if (const auto *story = std::get_if<events::Story>(&event))
            if (const auto *ask = std::get_if<proto::QuestInteract>(&story->message))
              asks.push_back(*ask);
      return false;
    };
  };

  // Session one, with host A (5 h ahead of us).
  const auto portA = NextPort();
  auto hostA = HostOn(&machineA, portA);
  std::string error;
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", portA, error);
  REQUIRE_MESSAGE(guest, error);
  current = guest.get();
  REQUIRE(PumpOn(
      {{hostA.get(), &machineA}, {guest.get(), nullptr}},
      [&](std::size_t, const auto &) { return game.Known(); }, pass));
  const auto offsetA = Signed(guest->HostNowUs()) - Signed(net::NowUs());
  CHECK(std::llabs(offsetA - Signed(5 * kHour)) < 50'000);
  std::vector<proto::QuestInteract> atA;
  guest->SendStory(Ask(1, game.StampUs(net::NowUs())));
  PumpOn({{hostA.get(), &machineA}, {guest.get(), nullptr}}, heardBy(atA), pass, 300ms);
  REQUIRE(atA.size() == 1);
  CHECK(std::llabs(Signed(atA[0].timeUs) - Signed(net::NowUs() + 5 * kHour)) < 500'000);

  // It ends (the plugin forgets the clock), and a try fails: nobody there.
  guest->Leave("left the session");
  current = nullptr;
  guest.reset();
  hostA.reset();
  game.Forget();
  auto lost = Endpoint::Join({"guest"}, "127.0.0.1", NextPort(), error,
                             Timing{.timeout = 1000ms, .takeover = 400ms});
  REQUIRE_MESSAGE(lost, error);
  current = lost.get();
  std::optional<std::string> reason;
  PumpOn(
      {{lost.get(), nullptr}},
      [&](std::size_t, const std::vector<SessionEvent> &events) {
        for (const auto &event : events)
          if (const auto *ended = std::get_if<events::Ended>(&event))
            reason = ended->reason;
        return reason.has_value();
      },
      pass);
  CHECK(reason == "could not reach the host");
  CHECK_FALSE(game.Known()); // a try that failed knew no clock
  current = nullptr;
  lost.reset();
  game.Forget();

  // Session two, with host B (1 h ahead). What the game stamped before the
  // Welcome: with its copy of the clock (none: 0), with session one's
  // offset (a copy never reset), with its own clock (the copy at 0).
  const auto portB = NextPort();
  auto hostB = HostOn(&machineB, portB);
  auto again = Endpoint::Join({"guest"}, "127.0.0.1", portB, error);
  REQUIRE_MESSAGE(again, error);
  current = again.get();
  const auto queuedNone = game.StampUs(net::NowUs());
  const auto queuedStale = static_cast<std::uint64_t>(Signed(net::NowUs()) + offsetA);
  const auto queuedOwn = net::NowUs();
  CHECK(queuedNone == 0);
  REQUIRE(PumpOn(
      {{hostB.get(), &machineB}, {again.get(), nullptr}},
      [&](std::size_t, const auto &) { return game.Known(); }, pass));
  CHECK(std::llabs(Signed(again->HostNowUs()) - Signed(net::NowUs() + kHour)) < 50'000);

  // Taken after it (the net pass of the Welcome), and one stamped since.
  again->SendStory(Ask(2, queuedNone));
  again->SendStory(Ask(3, queuedStale));
  again->SendStory(Ask(4, queuedOwn));
  again->SendStory(Ask(5, game.StampUs(net::NowUs())));
  std::vector<proto::QuestInteract> atB;
  PumpOn({{hostB.get(), &machineB}, {again.get(), nullptr}}, heardBy(atB), pass, 300ms);
  REQUIRE(atB.size() == 4);
  const auto hostNow = Signed(net::NowUs() + kHour);
  for (const auto &ask : atB) {
    INFO("ask " << ask.seq << " stamped " << (Signed(ask.timeUs) - hostNow) / 1000
                << " ms from host B's clock");
    CHECK(std::llabs(Signed(ask.timeUs) - hostNow) < 500'000);
  }
  CHECK(again->Restamped() == 2); // session one's and our own clock's
}

TEST_CASE("a frame's moment: the engine's step, steered to the clock read late at the call") {
  constexpr std::uint64_t kStep = 33'333;
  clock::FrameMoment moment;
  CHECK(moment.Frame(0, 10'000'000) == 10'000'000); // the first: the clock's
  // Read 0 to 8 ms late each frame (a fixed pattern): every step stays
  // within 0.2 ms of the engine's, where the clock's own were 8 ms off.
  std::uint64_t engine = 10'000'000, last = moment.Us();
  for (int i = 1; i <= 300; ++i) {
    engine += kStep;
    const std::uint64_t late = (i * 2'654'435'761u) % 8'000;
    const auto now = moment.Frame(kStep, engine + late);
    const auto step = static_cast<std::int64_t>(now - last);
    CHECK(std::llabs(step - static_cast<std::int64_t>(kStep)) <= 200);
    last = now;
  }
  // ...and keeps about the mean delay behind the engine's moment.
  CHECK(std::llabs(static_cast<std::int64_t>(moment.Us() - engine) - 4'000) < 1'500);

  // A true offset (a clock 40 ms ahead of the steps): taken out at most
  // kMostSteer of each step (0.5 ms a frame: 1.5 % of a car's speed), in
  // a few seconds, never backwards.
  std::uint64_t clockAhead = engine + 4'000 + 40'000;
  int frames = 0;
  last = moment.Us();
  while (moment.Us() + 1'000 < clockAhead && frames < 1'000) {
    engine += kStep;
    clockAhead += kStep;
    const auto now = moment.Frame(kStep, clockAhead);
    CHECK(now - last >= kStep);
    CHECK(now - last <=
          kStep + static_cast<std::uint64_t>(clock::FrameMoment::kMostSteer * kStep) + 1);
    last = now;
    ++frames;
  }
  CHECK(frames > 60);
  CHECK(frames < 400); // under 14 s
  CHECK(moment.Jumps() == 0);

  // A step of 0 (a second tick in one engine frame): it stays.
  CHECK(moment.Frame(0, clockAhead + 1'000) == last);
  // Past kJumpUs (the engine's time stood through a pause): the clock's.
  CHECK(moment.Frame(kStep, clockAhead + 2'000'000) == clockAhead + 2'000'000);
  CHECK(moment.Jumps() == 1);
}

TEST_CASE("before our tick in a frame: one moment for every call, the better guess of its step") {
  clock::AheadMoment ahead;
  CHECK(ahead.At(1, 5'000'000) == 0); // nothing noted: the clock read at the call
  ahead.Noted(1, 5'000'000, 0);
  CHECK(ahead.At(1, 5'004'000) == 5'000'000); // in or after our tick: the noted moment
  CHECK(ahead.At(2, 5'020'000) == 0);         // a game's first frame: no step yet
  ahead.Noted(2, 5'016'667, 16'667);
  // Before our tick in the next frame: the last step on, whatever the clock
  // says, and the same answer to every call of that frame.
  CHECK(ahead.At(3, 5'036'000) == 5'033'334);
  CHECK(ahead.At(3, 5'041'000) == 5'033'334);
  CHECK(ahead.At(5, 5'070'000) == 0); // our tick missed frames: the clock's

  // Uneven frames (±20 %), the controller's read always 3 ms into its
  // frame: the read is trusted, the step left.
  clock::AheadMoment uneven;
  std::uint64_t moment = 10'000'000, frame = 1;
  uneven.Noted(frame, moment, 16'667);
  long long worst = 0;
  for (int i = 0; i < 200; ++i) {
    const std::uint64_t step = 13'334 + (static_cast<std::uint64_t>(i) * 2'654'435'761u) % 6'667;
    const auto guess = uneven.At(frame + 1, moment + step + 3'000);
    moment += step;
    uneven.Noted(++frame, moment, step);
    if (i >= 50)
      worst = std::max(worst, std::llabs(static_cast<std::int64_t>(guess - moment)));
  }
  CHECK(uneven.OnStep() < 0.05);
  CHECK(worst < 300);

  // Even frames, the read 0 to 8 ms into its frame: the step is trusted.
  clock::AheadMoment even;
  moment = 10'000'000;
  frame = 1;
  even.Noted(frame, moment, 16'667);
  worst = 0;
  for (int i = 0; i < 200; ++i) {
    const std::uint64_t late = (static_cast<std::uint64_t>(i) * 2'654'435'761u) % 8'000;
    const auto guess = even.At(frame + 1, moment + 16'667 + late);
    moment += 16'667;
    even.Noted(++frame, moment, 16'667);
    if (i >= 50)
      worst = std::max(worst, std::llabs(static_cast<std::int64_t>(guess - moment)));
  }
  CHECK(even.OnStep() > 0.95);
  CHECK(worst < 300);
}
