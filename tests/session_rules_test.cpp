// The session as our game lives it (core/include/tandem/session_rules.hpp;
// System.reds asks them through TandemSessionRules).

#include "tandem/session_rules.hpp"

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
