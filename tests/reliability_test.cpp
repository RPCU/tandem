// Reliability on real connections (docs/architecture/netcode.md,
// "Reliability"): large reliable messages cut into fragments and put back
// whole over a lossy link, a session kept alive by ENet's pings alone, an
// outage shorter than the timeout ridden out, a longer one ending the
// session cleanly and a new join working once the link is back.

#include "ports.hpp"
#include "slowdown.hpp"
#include "tandem/endpoint.hpp"
#include "tandem/session.hpp"
#include "tandem/session_rules.hpp"
#include "tandem/shaping.hpp"
#include "tandem/sim/virtual_clock.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <chrono>
#include <functional>
#include <optional>
#include <vector>

using namespace std::chrono_literals;
using namespace tandem;

namespace {
// 150 ms each way, 5 % lost in bursts, some overtaken: the worst link the
// netcode is tuned for.
constexpr net::LinkShape kWorst{
    .latencyMs = 150, .jitterMs = 50, .loss = 0.05f, .reorder = 0.03f, .burst = 4};

struct Pair {
  std::unique_ptr<Endpoint> host, guest;
  std::unique_ptr<net::Shaper> shaper;
  bool guestEnded{};
  std::vector<events::Story> stories;
  std::uint32_t states{};

  Pair(const net::LinkShape &shape, Timing timing = {}, std::optional<Timing> guests = {}) {
    std::string error;
    host = Endpoint::Host({"host"}, 0, error, timing);
    REQUIRE_MESSAGE(host, error);
    shaper = net::Shaper::Start(0, "127.0.0.1", host->LocalPort(), shape, error, 77);
    REQUIRE_MESSAGE(shaper, error);
    Join(guests.value_or(timing));
  }
  void Join(Timing timing) {
    std::string error;
    guest = Endpoint::Join({"guest"}, "127.0.0.1", shaper->Port(), error, timing);
    REQUIRE_MESSAGE(guest, error);
    guestEnded = false;
  }
  bool Pump(std::chrono::milliseconds time, const std::function<bool()> &done) {
    const auto deadline = std::chrono::steady_clock::now() + time;
    while (std::chrono::steady_clock::now() < deadline && !done()) {
      host->Update(1ms);
      for (auto &event : guest->Update(1ms)) {
        if (std::holds_alternative<events::Ended>(event))
          guestEnded = true;
        else if (auto *story = std::get_if<events::Story>(&event))
          stories.push_back(std::move(*story));
        else if (std::holds_alternative<events::RemoteState>(event))
          ++states;
      }
    }
    return done();
  }
  bool Joined() { return guest->IsJoined() && host->Players().size() == 2; }
};

proto::Journal Snapshot(std::size_t entries) {
  proto::Journal journal{.snapshot = true};
  for (std::size_t i = 0; i < entries; ++i)
    journal.entries.push_back(
        {.hash = static_cast<std::uint32_t>(0x9E3779B9u * (i + 1)), .state = 2, .notify = 0});
  return journal;
}
} // namespace

TEST_CASE("a large journal snapshot crosses a bad link whole, in fragments") {
  for (const std::size_t entries : {std::size_t{1000}, proto::kMaxJournalEntries}) {
    CAPTURE(entries);
    Pair pair(kWorst);
    REQUIRE(pair.Pump(test::Patience(15s), [&] { return pair.Joined(); }));
    const auto snapshot = Snapshot(entries);
    const auto bytes = proto::Encode(snapshot).size();
    const auto start = std::chrono::steady_clock::now();
    pair.host->SendStory(snapshot);
    const auto whole = [&] {
      for (const auto &story : pair.stories)
        if (const auto *journal = std::get_if<proto::Journal>(&story.message);
            journal && journal->snapshot && journal->entries.size() == entries)
          return true;
      return false;
    };
    REQUIRE(pair.Pump(test::Patience(30s), whole));
    const auto took = std::chrono::duration<double>(std::chrono::steady_clock::now() - start);
    MESSAGE(entries, " entries (", bytes / 1024, " KiB, ", (bytes + 1023) / 1024,
            " fragments of 1 KiB or so) across 150 ms / 5 %: ", took.count(), " s");
    for (const auto &story : pair.stories)
      if (const auto *journal = std::get_if<proto::Journal>(&story.message);
          journal && journal->snapshot)
        CHECK(*journal == snapshot);
    // A thousand entries are a join's worth: there in a few round trips.
    if (entries == 1000)
      CHECK(took.count() < 3.0);
    CHECK_FALSE(pair.guestEnded);
  }
}

TEST_CASE("a quiet session stays up on pings alone, over a lossy link") {
  const Timing timing{.timeout = 2'000ms, .takeover = 800ms};
  Pair pair({.latencyMs = 80, .jitterMs = 20, .loss = 0.05f, .burst = 3}, timing);
  REQUIRE(pair.Pump(test::Patience(10s), [&] { return pair.Joined(); }));
  pair.Pump(6s, [] { return false; }); // three timeouts with nothing to say
  CHECK_FALSE(pair.guestEnded);
  CHECK(pair.Joined());
}

TEST_CASE("a partner that sends no state but whose connection answers is never said silent") {
  // Still, in a menu, paused or behind a loading screen: its game says
  // nothing for as long as that lasts, its net thread answers ENet's pings.
  // Over a lossy link, for longer than the timeout.
  Pair pair({.latencyMs = 80, .jitterMs = 20, .loss = 0.03f, .burst = 2});
  REQUIRE(pair.Pump(test::Patience(15s), [&] { return pair.Joined(); }));
  // (One pass of this test starved on a busy machine is ours, not theirs.)
  sessionrules::OwnStall stall;
  bool said = false;
  pair.Pump(12s, [&] {
    if (stall.Judges(net::NowUs()))
      said = said || !pair.host->SilentPlayers().empty() || !pair.guest->SilentPlayers().empty();
    return said;
  });
  CHECK_FALSE(said);
  CHECK_FALSE(pair.guestEnded);
}

TEST_CASE("a cut connection is said silent on both sides before its timeout, and heard again") {
  const Timing timing{.timeout = 4'000ms, .takeover = 800ms, .silent = 1'500ms};
  Pair pair({.latencyMs = 30, .jitterMs = 10}, timing);
  REQUIRE(pair.Pump(test::Patience(10s), [&] { return pair.Joined(); }));
  CHECK(pair.host->SilentPlayers().empty());
  pair.shaper->SetOutage(true);
  CHECK(pair.Pump(test::Patience(3s), [&] {
    return pair.host->SilentPlayers() == std::vector{pair.guest->You()} &&
           pair.guest->SilentPlayers() == std::vector{pair.host->You()};
  }));
  CHECK_FALSE(pair.guestEnded);
  pair.shaper->SetOutage(false);
  CHECK(pair.Pump(test::Patience(3s), [&] {
    return pair.host->SilentPlayers().empty() && pair.guest->SilentPlayers().empty();
  }));
  CHECK_FALSE(pair.guestEnded);
}

TEST_CASE("a join begun before the host listens gets in once it does, before its time is up") {
  // ENet's connect tries back off (0, 0.5, 1.5, 3.5 s); capped like any
  // reliable resend (session.cpp, CapResends): one every 200 ms here.
  const Timing timing{.timeout = 2'000ms, .takeover = 800ms};
  const auto port = test::NextPort();
  std::string error;
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error, timing);
  REQUIRE_MESSAGE(guest, error);
  bool ended = false;
  const auto pumpGuest = [&] {
    for (const auto &event : guest->Update(1ms))
      ended |= std::holds_alternative<events::Ended>(event);
  };
  // Nobody listens for 1.6 s: ENet's own next try would be at 3.5 s, past
  // the join's 2 s.
  const auto start = std::chrono::steady_clock::now();
  while (std::chrono::steady_clock::now() - start < 1600ms)
    pumpGuest();
  REQUIRE_FALSE(ended);
  auto host = Endpoint::Host({"host"}, port, error, timing);
  REQUIRE_MESSAGE(host, error);
  while (!ended && !guest->IsJoined() && std::chrono::steady_clock::now() - start < 3s) {
    host->Update(1ms);
    pumpGuest();
  }
  CHECK(guest->IsJoined());
  CHECK_FALSE(ended);
}

TEST_CASE("a join whose host's answers are lost for a while gets in once they pass, before its "
          "time is up") {
  // The host's answer to a connect is tried again as ENet backs off (0, 0.5,
  // 1.5, 3.5 s), and the guest's own tries are ignored once the host knows
  // the connection: two or three answers lost, and the next came past the
  // join's time. sim-fuzz seed 503240: a game of another release told
  // "could not reach the host", never its refusal (session.cpp, CapResends:
  // one every 300 ms here).
  const Timing timing{.timeout = 3'000ms, .takeover = 800ms};
  std::string error;
  auto host = Endpoint::Host({"host"}, 0, error, timing);
  REQUIRE_MESSAGE(host, error);
  auto shaper = net::Shaper::Start(0, "127.0.0.1", host->LocalPort(), {.latencyMs = 5}, error, 77);
  REQUIRE_MESSAGE(shaper, error);
  shaper->SetBackOutage(true);
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", shaper->Port(), error, timing);
  REQUIRE_MESSAGE(guest, error);
  bool ended = false;
  const auto pump = [&] {
    host->Update(1ms);
    for (const auto &event : guest->Update(1ms))
      ended |= std::holds_alternative<events::Ended>(event);
  };
  // The host hears the join; its answers are lost for 1.7 s: ENet's own
  // next try would be at 3.5 s, past the join's 3 s.
  const auto start = std::chrono::steady_clock::now();
  while (std::chrono::steady_clock::now() - start < 1700ms)
    pump();
  REQUIRE_FALSE(ended);
  REQUIRE_FALSE(guest->IsJoined());
  shaper->SetBackOutage(false);
  while (!ended && !(guest->IsJoined() && host->Players().size() == 2) &&
         std::chrono::steady_clock::now() - start < 3s)
    pump();
  CHECK(guest->IsJoined());
  CHECK(host->Players().size() == 2);
  CHECK_FALSE(ended);
}

// Fuzz seed 10531 (its cut lasts 4 s): the host heard its guest again, and
// dropped it 0.1 s later. Both timeouts counted from the last
// acknowledgement: up to half a second before the cut, or a lost one more,
// and the next one waits for a resend, up to half a second after it.
TEST_CASE("a friend whose link is back within five seconds stays, one that is gone goes") {
  Pair pair({.latencyMs = 30, .jitterMs = 10});
  REQUIRE(pair.Pump(test::Patience(10s), [&] { return pair.Joined(); }));
  const auto play = [&](std::chrono::milliseconds time) {
    const auto until = std::chrono::steady_clock::now() + time;
    while (std::chrono::steady_clock::now() < until && !pair.guestEnded &&
           pair.host->Players().size() == 2) {
      pair.guest->SendLocalState({});
      pair.host->SendLocalState({});
      pair.Pump(33ms, [] { return false; });
    }
  };
  // Cut at any moment between two pings (0.5 s apart), a word of each side
  // lost with it.
  const auto step = tandem::sim::TimeIsReal() ? 200ms : 50ms;
  std::size_t entries = 0;
  for (auto wait = 1'000ms; wait < 1'500ms; wait += step) {
    CAPTURE(wait.count());
    play(wait);
    pair.stories.clear();
    pair.shaper->SetOutage(true);
    pair.host->SendStory(Snapshot(++entries));
    play(4'600ms);
    pair.shaper->SetOutage(false);
    play(1'500ms);
    REQUIRE_FALSE(pair.guestEnded);
    REQUIRE(pair.Joined());
    // And hears what it missed, once. (Its digests may differ twice before
    // the journal is there: it asks for a resync, which also says that no
    // scene plays, no restriction is on and no prefab: SendDomainsTo.)
    std::size_t journals = 0;
    for (const auto &story : pair.stories) {
      if (const auto *journal = std::get_if<proto::Journal>(&story.message)) {
        ++journals;
        // (The resync's, first: in the order of the host's record.)
        CHECK(std::ranges::is_permutation(journal->entries, Snapshot(entries).entries));
      } else {
        INFO(proto::NameOf(story.message));
        CHECK((story.message == proto::Message(proto::SceneState{}) ||
               std::holds_alternative<proto::StoryRestrictions>(story.message) ||
               std::holds_alternative<proto::WorldPrefabs>(story.message)));
      }
    }
    CHECK(journals == 1);
  }
  const auto cut = std::chrono::steady_clock::now();
  pair.shaper->SetOutage(true);
  REQUIRE(pair.Pump(test::Patience(6s),
                    [&] { return pair.guestEnded && pair.host->Players().size() == 1; }));
  CHECK(std::chrono::steady_clock::now() - cut < test::Patience(5'200ms));
}

TEST_CASE("a guest that is heard and does not hear the host goes, by itself or by the host") {
  // After how long each side ended it, the way back cut (0: it did not).
  struct Ends {
    double guest{}, host{};
  };
  const auto play = [](Timing guests) {
    Pair pair({.latencyMs = 30, .jitterMs = 10}, {}, guests);
    REQUIRE(pair.Pump(test::Patience(10s), [&] { return pair.Joined(); }));
    const auto cut = std::chrono::steady_clock::now();
    pair.shaper->SetBackOutage(true); // what the host says is lost
    Ends ends;
    while (std::chrono::steady_clock::now() - cut < test::Patience(12s) && ends.host == 0.) {
      pair.guest->SendLocalState({});
      pair.host->SendLocalState({});
      pair.Pump(33ms, [] { return false; });
      const std::chrono::duration<double> after = std::chrono::steady_clock::now() - cut;
      if (pair.guestEnded && ends.guest == 0.)
        ends.guest = after.count();
      if (pair.host->Players().size() == 1)
        ends.host = after.count();
    }
    return ends;
  };
  const double slow = test::Slowdown();
  // It hears nothing for 5 s and leaves; its goodbye gets through.
  const auto leaves = play({});
  CHECK(leaves.guest > 4.);
  CHECK(leaves.guest < 5.4 * slow);
  CHECK(leaves.host >= leaves.guest);
  CHECK(leaves.host < 10.6 * slow);
  // One that stays and speaks on: the host waits for an acknowledgement
  // twice as long as for a word.
  const auto stays = play({.timeout = 30'000ms});
  CHECK(stays.guest == 0.);
  CHECK(stays.host > 9.);
  CHECK(stays.host < 10.6 * slow);
}

// A peer's silence counts from its connection, not from the first try of it.
TEST_CASE("a join answered later than the timeout stays; a host gone as it connects is given up") {
  std::string error;
  const auto host = net::Session::Listen(0, 4, error, 1'000ms);
  REQUIRE_MESSAGE(host, error);
  const auto shaper =
      net::Shaper::Start(0, "127.0.0.1", host->LocalPort(), {.latencyMs = 30}, error, 5);
  REQUIRE_MESSAGE(shaper, error);
  const auto guest = net::Session::Connect("127.0.0.1", shaper->Port(), error, 1'000ms, 5'000ms);
  REQUIRE_MESSAGE(guest, error);
  int connected = 0, ended = 0;
  const auto pump = [&](std::chrono::milliseconds time, const auto &done) {
    const auto until = std::chrono::steady_clock::now() + time;
    while (std::chrono::steady_clock::now() < until && !done()) {
      host->Poll(1ms);
      for (const auto &event : guest->Poll(1ms)) {
        connected += event.kind == net::Event::Kind::Connected ? 1 : 0;
        ended += event.kind == net::Event::Kind::Disconnected ? 1 : 0;
      }
    }
  };
  shaper->SetOutage(true);
  pump(1'600ms, [] { return false; });
  CHECK(connected + ended == 0);
  shaper->SetOutage(false);
  pump(test::Patience(2'000ms), [&] { return connected + ended > 0; });
  REQUIRE(connected == 1);
  // Its first acknowledgement gives the round trip as measured, not ENet's
  // first guess of 500 ms wearing off.
  guest->Send(1, proto::Hello{});
  pump(300ms, [] { return false; });
  const auto stats = guest->StatsOf(1);
  REQUIRE(stats);
  CHECK(stats->rttMs < 100);
  pump(2'200ms, [] { return false; });
  CHECK(ended == 0);

  // Another join: the host goes in the moment it is connected.
  const auto late = net::Session::Connect("127.0.0.1", shaper->Port(), error, 1'000ms, 5'000ms);
  REQUIRE_MESSAGE(late, error);
  std::optional<std::chrono::steady_clock::time_point> since, over;
  const auto until = std::chrono::steady_clock::now() + test::Patience(4s);
  while (std::chrono::steady_clock::now() < until && !over) {
    host->Poll(1ms);
    for (const auto &event : late->Poll(1ms)) {
      if (event.kind == net::Event::Kind::Connected) {
        since = std::chrono::steady_clock::now();
        shaper->SetOutage(true);
      } else if (event.kind == net::Event::Kind::Disconnected) {
        over = std::chrono::steady_clock::now();
      }
    }
  }
  REQUIRE((since && over));
  CHECK(*over - *since < test::Patience(1'300ms));
}

// From the first try to being in the session, over the chaos persona's line
// (item 99: the host's Welcome 3 s late, sim-fuzz seeds 7019 and 30319).
TEST_CASE("a join over a line that loses a seventh is quick nearly every time") {
  const int joins = tandem::sim::TimeIsReal() ? 20 : 400;
  std::vector<double> took;
  std::string error;
  for (int i = 0; i < joins; ++i) {
    const auto host = Endpoint::Host({"host"}, 0, error);
    REQUIRE_MESSAGE(host, error);
    const auto shaper = net::Shaper::Start(
        0, "127.0.0.1", host->LocalPort(),
        {.latencyMs = 40, .jitterMs = 60, .loss = 0.15f, .reorder = 0.05f}, error, 1000 + i);
    REQUIRE_MESSAGE(shaper, error);
    const auto from = std::chrono::steady_clock::now();
    const auto guest = Endpoint::Join({"guest"}, "127.0.0.1", shaper->Port(), error);
    REQUIRE_MESSAGE(guest, error);
    const auto after = [&] {
      return std::chrono::duration<double>(std::chrono::steady_clock::now() - from).count();
    };
    while (!guest->IsJoined() && after() < 10.) {
      host->Update(1ms);
      guest->Update(1ms);
    }
    took.push_back(after());
  }
  std::ranges::sort(took);
  const auto share = [&](double part) {
    return took[static_cast<std::size_t>(part * static_cast<double>(took.size() - 1))];
  };
  MESSAGE("joins at 40 ms, 15 % lost: median ", share(0.5), " s, 90 % ", share(0.9), ", 99 % ",
          share(0.99), ", longest ", took.back());
  CHECK(share(0.5) < 0.8 * test::Slowdown());
  CHECK(share(0.9) < 1.5 * test::Slowdown());
  CHECK(took.back() < 5. * test::Slowdown());
}

// What the quicker resends must not do: pour out while nobody answers (a game
// that stands still, a line that got slow at once), or say things twice on a
// line that loses nothing.
TEST_CASE("a peer that stands still is not flooded, a good line hears nothing twice") {
  struct Line {
    std::unique_ptr<net::Session> host, guest;
    std::unique_ptr<net::Shaper> shaper;
    net::PeerId there{};

    explicit Line(const net::LinkShape &shape) {
      std::string error;
      host = net::Session::Listen(0, 1, error);
      REQUIRE_MESSAGE(host, error);
      shaper = net::Shaper::Start(0, "127.0.0.1", host->LocalPort(), shape, error, 9);
      REQUIRE_MESSAGE(shaper, error);
      guest = net::Session::Connect("127.0.0.1", shaper->Port(), error);
      REQUIRE_MESSAGE(guest, error);
      Run(3s, true);
      REQUIRE(there != 0);
    }
    void Run(std::chrono::milliseconds time, bool both) {
      const auto until = std::chrono::steady_clock::now() + time;
      while (std::chrono::steady_clock::now() < until) {
        if (both)
          host->Poll(1ms);
        for (const auto &event : guest->Poll(1ms)) {
          CHECK(event.kind != net::Event::Kind::Disconnected);
          if (event.kind == net::Event::Kind::Connected)
            there = event.peer;
        }
      }
    }
    // Bytes the guest put on the wire for `words` reliable words, 50 ms apart
    // or at once, in `time` after them.
    std::uint64_t Say(int words, bool apart, std::chrono::milliseconds time, bool both) {
      const auto from = guest->TrafficSoFar().wire[net::kSent].bytes;
      for (int i = 0; i < words; ++i) {
        guest->Send(there, proto::Epoch{.player = 2, .epoch = static_cast<std::uint32_t>(i)});
        if (apart)
          Run(50ms, both);
      }
      Run(time, both);
      return guest->TrafficSoFar().wire[net::kSent].bytes - from;
    }
  };
  Line quick({.latencyMs = 5, .jitterMs = 5});
  const auto answered = quick.Say(40, false, 2s, true);
  const auto still = quick.Say(40, false, 2s, false);
  MESSAGE("40 words: ", answered, " bytes, ", still, " in 2 s to a host that stands still");
  CHECK(still < 9 * answered); // tries at 0, 0.1, 0.2, 0.3, 0.5, 0.9, 1.4, 1.9 s at most
  quick.Run(2s, true);          // and it goes on
  CHECK(quick.Say(40, false, 2s, true) < 2 * answered);

  for (const auto &[what, shape] :
       {std::pair{"15 ms, 10 of jitter", net::LinkShape{.latencyMs = 15, .jitterMs = 10}},
        std::pair{"120 ms, 25 of jitter", net::LinkShape{.latencyMs = 120, .jitterMs = 25}},
        std::pair{
            "40 ms, 60 of jitter, 15 % lost",
            net::LinkShape{.latencyMs = 40, .jitterMs = 60, .loss = 0.15f, .reorder = 0.05f}}}) {
    Line line(shape);
    const int words = tandem::sim::TimeIsReal() ? 60 : 600;
    const auto lost = line.shaper->Stats().lost, passed = line.shaper->Stats().passed;
    const auto bytes = line.Say(words, true, 1s, true);
    MESSAGE(what, ": ", static_cast<double>(bytes) / words, " bytes on the wire a word, ",
            line.shaper->Stats().lost - lost, " datagrams lost of ",
            line.shaper->Stats().passed + line.shaper->Stats().lost - lost - passed);
  }
}

TEST_CASE("an outage shorter than the timeout is ridden out; a longer one ends, and joining works "
          "again") {
  const Timing timing{.timeout = 2'000ms, .takeover = 800ms};
  Pair pair({.latencyMs = 30, .jitterMs = 10, .loss = 0.01f}, timing);
  REQUIRE(pair.Pump(test::Patience(10s), [&] { return pair.Joined(); }));
  const auto send = [&](int frames) {
    for (int i = 0; i < frames; ++i) {
      pair.guest->SendLocalState({.position = {static_cast<float>(i), 0.f, 0.f}});
      pair.host->SendLocalState({.position = {0.f, static_cast<float>(i), 0.f}});
      pair.Pump(33ms, [] { return false; });
    }
  };
  send(10);
  // 1.2 s of nothing either way (a Wi-Fi drop): the session holds, and the
  // states flow again.
  pair.shaper->SetOutage(true);
  send(36);
  pair.shaper->SetOutage(false);
  const auto before = pair.states;
  send(30);
  CHECK_FALSE(pair.guestEnded);
  CHECK(pair.Joined());
  CHECK(pair.states > before + 10);
  // 3 s: longer than the timeout. Both sides end it on their own.
  pair.shaper->SetOutage(true);
  REQUIRE(pair.Pump(test::Patience(6s),
                    [&] { return pair.guestEnded && pair.host->Players().size() == 1; }));
  pair.shaper->SetOutage(false);
  // The game's net thread joins again (net_thread.cpp, every 5 s): a new
  // session, the player back in.
  pair.Join(timing);
  CHECK(pair.Pump(test::Patience(10s), [&] { return pair.Joined(); }));
}
