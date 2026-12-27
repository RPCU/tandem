// The session as our game lives it (core/include/tandem/session_rules.hpp;
// System.reds asks them through TandemSessionRules).

#include "tandem/session_rules.hpp"
#include "tandem/silent.hpp"

#include <doctest/doctest.h>

using namespace tandem;
using namespace tandem::sessionrules;

TEST_CASE("session rules: the refusals no retry changes") {
  CHECK(JoinRefused("refused: another version of tandem"));
  CHECK(JoinRefused("protocol version 26, ours 27"));
  CHECK(JoinRefused("the session is full (4 players)"));
  CHECK(JoinRefused("no session has this join code (wrong, or expired)"));
  CHECK(JoinRefused("the host is not running Phantom Liberty"));
  CHECK_FALSE(JoinRefused("no answer from the host"));
  CHECK_FALSE(JoinRefused("no session has this join code"));
  CHECK_FALSE(JoinRefused(""));
}

TEST_CASE("session rules: a lost line is told from a host that ended the session") {
  CHECK(EndOf("") == End::WeLeft);
  CHECK(EndOf("the host is gone") == End::Lost);
  CHECK(EndOf("lost the relay") == End::Lost);
  CHECK(EndOf("Rook stopped") == End::HostEnded);
}

TEST_CASE("session rules: a join by code given up says why its last try failed") {
  for (const auto *why : {"the relay did not answer", "could not reach the host",
                          "too many join attempts: try again in a minute"}) {
    CHECK(GivenUpByCode(why) == why);
    CHECK_FALSE(JoinRefused(why)); // tried again until then
  }
  CHECK(GivenUpByCode("") == "the join code led to no session");
}

TEST_CASE("session rules: a guest whose line is lost waits for it, two minutes at most") {
  constexpr std::uint64_t kSecond = 1'000'000;
  ComeBack wait;
  CHECK_FALSE(wait.Waits(5 * kSecond));
  // The host's own word, or a join that never was in: nothing to wait for.
  for (const auto *why : {"the host quits", "left the session", "could not reach the host", ""})
    CHECK_FALSE(wait.Lost(why, true, "Panam", 5 * kSecond));
  CHECK(wait.Left(5 * kSecond) == 0.f);
  // In our own world (host_world off): home already, the saves are ours.
  CHECK_FALSE(wait.Lost("the host is gone", false, "Panam", 5 * kSecond));
  CHECK_FALSE(wait.Waits(5 * kSecond));
  REQUIRE(wait.Lost("the host is gone", true, "Panam", 5 * kSecond));
  CHECK(wait.Host() == "Panam");
  CHECK(wait.Left(5 * kSecond) == doctest::Approx(120.f));
  // Tries that found nobody go on; the time runs from the loss.
  for (const auto *why : {"could not reach the host", "the relay did not answer",
                          "the host is not online", "the session is full"})
    wait.Tried(why);
  CHECK(wait.Left(65 * kSecond) == doctest::Approx(60.f));
  CHECK(wait.Waits(125 * kSecond - 1));
  CHECK_FALSE(wait.Waits(125 * kSecond));
  // A host that says no, in words: at once.
  wait.Tried("refused: your tandem speaks protocol 1");
  CHECK_FALSE(wait.Waits(10 * kSecond));
  REQUIRE(wait.Lost("the host is gone", true, "Panam", 5 * kSecond));
  wait.Back(25 * kSecond);
  CHECK_FALSE(wait.Waits(25 * kSecond));
  CHECK(wait.Host() == "Panam"); // (the welcome's notice names it)
  // Gone again 2 s later: the same two minutes. After 10 s together: anew.
  REQUIRE(wait.Lost("the host is gone", true, "Panam", 27 * kSecond));
  CHECK(wait.Left(27 * kSecond) == doctest::Approx(98.f));
  wait.Back(124 * kSecond);
  CHECK_FALSE(wait.Lost("the host is gone", true, "Panam", 126 * kSecond)); // they are over: home
  REQUIRE(wait.Lost("the host is gone", true, "Panam", 200 * kSecond));
  wait.Back(210 * kSecond);
  REQUIRE(wait.Lost("the host is gone", true, "Panam", 220 * kSecond));
  CHECK(wait.Left(220 * kSecond) == doctest::Approx(120.f));
}

TEST_CASE("session rules: a guest whose V is down waits twenty seconds for the host") {
  constexpr std::uint64_t kSecond = 1'000'000;
  ComeBack wait;
  REQUIRE(wait.Lost("the host is gone", true, "Panam", 5 * kSecond));
  wait.Lies();
  CHECK(wait.Left(5 * kSecond) == doctest::Approx(20.f));
  CHECK(wait.Waits(25 * kSecond - 1));
  CHECK_FALSE(wait.Waits(25 * kSecond));
  // Back within them, as ever; the next loss with our V up is a whole wait.
  REQUIRE(wait.Lost("the host is gone", true, "Panam", 5 * kSecond));
  wait.Lies();
  wait.Back(24 * kSecond);
  REQUIRE(wait.Lost("the host is gone", true, "Panam", 40 * kSecond));
  CHECK(wait.Left(40 * kSecond) == doctest::Approx(120.f));
  // Gone again at once, down again: what is left of the two minutes at most.
  wait.Back(155 * kSecond);
  REQUIRE(wait.Lost("the host is gone", true, "Panam", 157 * kSecond));
  wait.Lies();
  CHECK(wait.Left(157 * kSecond) == doctest::Approx(3.f));
}

TEST_CASE("session rules: the join's watch") {
  // The host: its failure said once.
  CHECK(WatchJoin(kHost, kFailed, false, false, "port in use", "", 0.f) == kHostFailed);
  CHECK(WatchJoin(kHost, kFailed, false, true, "port in use", "", 0.f) == 0);
  CHECK(WatchJoin(kHost, kInSession, false, false, "", "", 100.f) == 0);
  // Not a join the menu chose, or welcomed: nothing, however long.
  CHECK(WatchJoin(kGuest, kRetrying, false, false, "no answer", "", 100.f) == 0);
  CHECK(WatchJoin(kGuest, kInSession, true, false, "", "", 100.f) == 0);
  CHECK(WatchJoin(0, kRetrying, true, false, "no answer", "", 100.f) == 0);
  // The plugin gave up.
  CHECK(WatchJoin(kGuest, kFailed, true, false, "no Phantom Liberty", "", 1.f) == kGiveUp);
  // A retry said once per reason; a refusal gives up at once.
  CHECK(WatchJoin(kGuest, kRetrying, true, false, "no answer", "", 1.f) ==
        (kNoteDetail | kSayRetrying));
  CHECK(WatchJoin(kGuest, kRetrying, true, false, "no answer", "no answer", 1.f) == 0);
  CHECK(WatchJoin(kGuest, kRetrying, true, false, "", "", 1.f) == 0);
  CHECK(WatchJoin(kGuest, kRetrying, true, false, "the session is full", "", 1.f) ==
        (kNoteDetail | kGiveUp));
  // A minute of the world's time: given up, a retry said on the same tick.
  CHECK(WatchJoin(kGuest, 1, true, false, "", "", 60.f) == 0);
  CHECK(WatchJoin(kGuest, 1, true, false, "", "", 60.5f) == kNoAnswer);
  CHECK(WatchJoin(kGuest, kRetrying, true, false, "no answer", "", 61.f) ==
        (kNoteDetail | kSayRetrying | kNoAnswer));
}

TEST_CASE("session rules: the join code on screen, the relay's problem once") {
  CHECK(CodeNotice(0, true, "ABC123", "", "", "") == 0);
  CHECK(CodeNotice(1, false, "ABC123", "", "", "") == 0);
  CHECK(CodeNotice(1, true, "ABC123", "", "ready", "") == 1);
  CHECK(CodeNotice(1, true, "ABC123", "ABC123", "ready", "") == 0);
  CHECK(CodeNotice(1, true, "XYZ789", "ABC123", "ready", "") == 1);
  CHECK(CodeNotice(1, true, "", "", "", "") == 0);
  CHECK(CodeNotice(1, true, "", "", "connecting", "") == 0);
  CHECK(CodeNotice(1, true, "", "", "ready", "") == 0);
  CHECK(CodeNotice(1, true, "", "", "unreachable", "") == 2);
  CHECK(CodeNotice(1, true, "", "", "unreachable", "unreachable") == 0);
}

TEST_CASE("session rules: a player who joins is news after our first 3 s") {
  CHECK_FALSE(JoinNews(0, false, 100.f, 0.f));
  CHECK_FALSE(JoinNews(2, false, 12.f, 10.f));
  CHECK_FALSE(JoinNews(2, false, 13.f, 10.f));
  CHECK(JoinNews(2, false, 13.5f, 10.f));
}

TEST_CASE("session rules: to a host, every player who joins is news") {
  // coop-code, 2026-12-05: the mock joined 2.6 s after the host started.
  CHECK(JoinNews(1, true, 12.6f, 10.f));
  CHECK(JoinNews(1, true, 10.6f, 10.f));
  CHECK_FALSE(JoinNews(0, true, 12.6f, 10.f));
}

TEST_CASE("session rules: the welcome told again after a host's load is no news") {
  // net_thread.cpp: InSession, then a PlayerJoined for each guest still
  // there, read in the same frame (engine time) or the next tick.
  CHECK_FALSE(JoinNews(1, true, 10.f, 10.f));
  CHECK_FALSE(JoinNews(1, true, 10.25f, 10.f));
}

// pair-listen-host, 2026-12-22: the guest joined while its world's time
// stood still; nothing waiting for "playing" started, nothing said why.
TEST_CASE("session rules: a world that stands still while we tick is said, then told") {
  float still = 0.f, before = 0.f;
  std::uint32_t news = 0;
  // 40 ticks a second, the world's time not moving.
  for (int tick = 0; tick < 40 * 20; ++tick) {
    before = still;
    still = StillFor(still, 0.025f, 0.f, false);
    news |= StillNews(before, still);
    if (tick == 40 * 5 - 2)
      CHECK(news == 0);
    if (tick == 40 * 5 + 1)
      CHECK(news == kStillSay);
  }
  CHECK(news == (kStillSay | kStillTell));
  CHECK(still == doctest::Approx(20.f).epsilon(0.01));
  // It runs again: over, said.
  before = still;
  still = StillFor(still, 0.025f, 0.025f, false);
  CHECK(still == 0.f);
  CHECK(StillNews(before, still) == kStillRuns);
}

TEST_CASE(
    "session rules: a loading screen, a menu or a slowed world is not a world standing still") {
  // A menu or the pause menu holds it: nothing counted.
  CHECK(StillFor(4.f, 0.025f, 0.f, true) == 0.f);
  // Our tick stood behind a loading screen for a minute: half a second of it.
  CHECK(StillFor(0.f, 60.f, 0.f, false) == doctest::Approx(kStillStepCap));
  // Slowed (a Kerenzikov, a quest's slow motion): it runs.
  CHECK(StillFor(4.f, 0.025f, 0.025f * 0.1f, false) == 0.f);
  // Slowed to nothing (a time dilation of 1%): it stands.
  CHECK(StillFor(4.f, 0.025f, 0.025f * 0.01f, false) == doctest::Approx(4.025f));
  // Never said: its end is no news.
  CHECK(StillNews(3.f, 0.f) == 0);
}

TEST_CASE("our own net thread's stall: nobody is said silent until it has run again a while") {
  sessionrules::OwnStall stall;
  std::uint64_t now = 1'000'000;
  CHECK_FALSE(stall.Judges(now)); // the session's first moments
  const auto run = [&](std::uint64_t us) {
    bool judges = false;
    for (std::uint64_t t = 0; t < us; t += 20'000)
      judges = stall.Judges(now += 20'000);
    return judges;
  };
  CHECK_FALSE(run(1'400'000));
  CHECK(run(200'000));
  // 3 s with no pass (asleep, starved), then the moment again.
  CHECK_FALSE(stall.Judges(now += 3'000'000));
  CHECK_FALSE(run(1'400'000));
  CHECK(run(200'000));
  CHECK_FALSE(stall.Judges(now - 500'000)); // a clock gone back
}

TEST_CASE("who gives no sign: said once, taken back once, kept through our own stall") {
  using Players = std::vector<proto::PlayerId>;
  SilentWatch watch;
  std::uint64_t now = 1'000'000;
  const auto look = [&](const Players &silent) { return watch.Look(now += 20'000, silent); };
  const auto run = [&](const Players &silent, std::uint64_t us) {
    for (std::uint64_t t = 0; t < us; t += 20'000)
      if (look(silent).Any())
        return true;
    return false;
  };
  // The session's first moments: nobody is believed silent.
  CHECK_FALSE(run({2}, 1'400'000));
  CHECK(run({2}, 200'000));
  CHECK(watch.Said() == Players{2});
  CHECK_FALSE(run({2}, 1'000'000)); // once
  auto news = look({2, 3});
  CHECK(news.silent == Players{3});
  CHECK(news.heard.empty());
  news = look({3});
  CHECK(news.silent.empty());
  CHECK(news.heard == Players{2});
  // Our own thread asleep 3 s: everyone looks silent. Nobody is added, and
  // the one said stays said (no "heard again" that is not true).
  now += 3'000'000;
  CHECK_FALSE(look({2, 3}).Any());
  CHECK(watch.Said() == Players{3});
  CHECK_FALSE(run({2, 3}, 1'400'000));
  // One heard, or gone, meanwhile: taken back at once.
  CHECK(look({2}).heard == Players{3});
  CHECK(run({2}, 200'000));
  // The session's end.
  CHECK(watch.End().heard == Players{2});
  CHECK(watch.Said().empty());
  CHECK_FALSE(watch.End().Any());
}
