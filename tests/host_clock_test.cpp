// The host clock as the game stamps with it (tandem/host_clock.hpp), and a
// guest's stamps across sessions: a real host and guest over loopback UDP.

#include "ports.hpp"
#include "slowdown.hpp"
#include "tandem/endpoint.hpp"
#include "tandem/host_clock.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdlib>
#include <functional>
#include <optional>
#include <string>
#include <utility>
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

// sim-fuzz --mix, seed 30781 (2026-12-24): a guest's link was cut 0.16 s after
// its Welcome, and its first ping was answered 5.3 s later. Any first answer
// was the best so far: the middle of its round trip put the guest's clock
// 2.5 s back for the 1.2 s until the next, and its V stood still for all.
TEST_CASE("the first ping's answer, held up for a second, does not move a clock the Welcome set") {
  constexpr std::uint64_t kHour = 3'600'000'000ULL;
  AheadClock machine(kHour);
  const auto port = NextPort();
  auto host = HostOn(&machine, port);
  std::string error;
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(guest, error);
  const auto off = [&] {
    return std::llabs(Signed(guest->HostNowUs()) - Signed(net::NowUs() + kHour));
  };
  REQUIRE(PumpOn(
      {{host.get(), &machine}, {guest.get(), nullptr}},
      [&](std::size_t, const auto &) { return guest->IsJoined(); }, [] {}));
  CHECK(off() < 50'000);
  // The host hears nothing for a second: the ping waits, its answer is as old.
  PumpOn({{guest.get(), nullptr}}, [](std::size_t, const auto &) { return false; }, [] {}, 1000ms);
  long long worst = 0;
  PumpOn(
      {{host.get(), &machine}, {guest.get(), nullptr}},
      [&](std::size_t, const auto &) {
        worst = std::max(worst, off());
        return false;
      },
      [] {}, 200ms);
  CHECK(worst < 100'000);
}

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

namespace {
// A host of our own, whose answers a test holds back as a lossy link does.
struct SlowHost {
  std::unique_ptr<net::Session> session;
  std::unique_ptr<Endpoint> guest;
  net::PeerId peer{};
  std::optional<proto::Welcome> welcome; // made at the Hello, not sent yet
  std::vector<std::uint64_t> pings;      // not answered yet
  std::vector<proto::PlayerState> states;
  int answered{}, resyncs{};
  bool ended{};

  // The host's clock: far from the guest's own, so that none is right by chance.
  static std::uint64_t Now() { return net::NowUs() + 1'000'000'000; }

  SlowHost() {
    const auto port = NextPort();
    std::string error;
    session = net::Session::Listen(port, 2, error);
    REQUIRE_MESSAGE(session, error);
    guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error);
    REQUIRE_MESSAGE(guest, error);
    guest->SetCompact(false); // every state goes, whole
  }
  void Answer(std::uint64_t pingUs) {
    session->Send(peer, proto::Pong{pingUs, Now()});
    ++answered;
  }
  bool Pump(std::chrono::milliseconds time, const std::function<bool()> &done) {
    const auto deadline = std::chrono::steady_clock::now() + time;
    while (std::chrono::steady_clock::now() < deadline && !done()) {
      for (const auto &event : session->Poll(1ms)) {
        if (event.kind != net::Event::Kind::Received)
          continue;
        peer = event.peer;
        if (std::holds_alternative<proto::Hello>(*event.message))
          welcome = proto::Welcome{.you = 2, .host = 1, .hostTimeUs = Now()};
        else if (const auto *ping = std::get_if<proto::Ping>(&*event.message))
          pings.push_back(ping->sentUs);
        else if (const auto *state = std::get_if<proto::PlayerState>(&*event.message))
          states.push_back(*state);
        else if (std::holds_alternative<proto::ResyncRequest>(*event.message))
          ++resyncs;
      }
      for (const auto &event : guest->Update(1ms))
        ended = ended || std::holds_alternative<events::Ended>(event);
      // As a game does: its V's state, whenever it may.
      guest->SendLocalState({.position = {1.f, 2.f, 3.f}});
    }
    return done();
  }
  double ClockOffS() const {
    return (static_cast<double>(guest->HostNowUs()) - static_cast<double>(Now())) / 1e6;
  }
};
} // namespace

TEST_CASE("a Welcome 3 s under way: the guest is in once a ping told the host's time") {
  SlowHost host;
  REQUIRE(host.Pump(test::Patience(5s), [&] { return host.welcome.has_value(); }));
  host.Pump(3s, [] { return false; });
  CHECK_FALSE(host.guest->IsJoined());
  host.session->Send(host.peer, *host.welcome);
  // The first ping is lost.
  REQUIRE(host.Pump(test::Patience(5s), [&] { return !host.pings.empty(); }));
  host.pings.clear();
  CHECK_FALSE(host.guest->IsJoined());
  CHECK(host.states.empty());
  // What the host says meanwhile is not lost.
  host.session->Send(host.peer, proto::Roster{{{1, "host"}, {2, "guest"}}});
  REQUIRE(host.Pump(test::Patience(5s), [&] { return !host.pings.empty(); }));
  host.Answer(host.pings.back());
  REQUIRE(host.Pump(test::Patience(5s), [&] { return host.guest->IsJoined(); }));
  CHECK(std::abs(host.ClockOffS()) < 0.25);
  CHECK_FALSE(host.guest->ClockUnsure());
  CHECK(host.guest->Players().size() == 2);
  // Its very first state is on the host's clock, and none after it jumps.
  REQUIRE(host.Pump(test::Patience(5s), [&] {
    for (const auto ping : std::exchange(host.pings, {}))
      host.Answer(ping);
    return host.states.size() >= 5 && host.answered >= 3;
  }));
  const auto &first = host.states.front();
  for (const auto &state : host.states) {
    CHECK(state.timeUs >= host.welcome->hostTimeUs + 3'000'000);
    CHECK(state.timeUs >= first.timeUs);
  }
  CHECK(std::abs(host.ClockOffS()) < 0.25);
  CHECK_FALSE(host.ended);
}

TEST_CASE("a Welcome that came at once is taken at once, with no ping answered") {
  SlowHost host;
  REQUIRE(host.Pump(test::Patience(5s), [&] { return host.welcome.has_value(); }));
  host.session->Send(host.peer, *host.welcome);
  REQUIRE(host.Pump(test::Patience(5s), [&] { return host.guest->IsJoined(); }));
  CHECK(host.answered == 0);
}

TEST_CASE("a late Welcome and no ping ever answered: the guest is in all the same") {
  SlowHost host;
  REQUIRE(host.Pump(test::Patience(5s), [&] { return host.welcome.has_value(); }));
  host.Pump(700ms, [] { return false; });
  host.session->Send(host.peer, *host.welcome);
  host.Pump(1s, [] { return false; });
  CHECK_FALSE(host.guest->IsJoined());
  REQUIRE(host.Pump(test::Patience(5s), [&] { return host.guest->IsJoined(); }));
  CHECK(host.answered == 0);
  // Asked no oftener than once in: all of them may reach a host in one go.
  CHECK(host.pings.size() >= 2);
  CHECK(host.pings.size() <= 8);
  // Said as a lesser path, until a ping is answered.
  CHECK(host.guest->ClockUnsure());
  // Behind by the Welcome's way at most, not by the wait too.
  CHECK(host.ClockOffS() < 0.0);
  CHECK(host.ClockOffS() > -0.7 * test::Slowdown() - 0.5);
  host.Answer(host.pings.back());
  REQUIRE(host.Pump(test::Patience(5s), [&] { return !host.guest->ClockUnsure(); }));
}

TEST_CASE("more said before a late Welcome is taken than is kept: asked again") {
  SlowHost host;
  REQUIRE(host.Pump(test::Patience(5s), [&] { return host.welcome.has_value(); }));
  host.Pump(700ms, [] { return false; });
  host.session->Send(host.peer, *host.welcome);
  const proto::Roster roster{{{1, "host"}, {2, "guest"}}};
  for (int i = 0; i < 4200; ++i)
    host.session->Send(host.peer, roster);
  REQUIRE(host.Pump(test::Patience(10s), [&] { return host.guest->IsJoined(); }));
  REQUIRE(host.Pump(test::Patience(5s), [&] { return host.resyncs > 0; }));
  CHECK(host.guest->Players().size() == 2);
}
