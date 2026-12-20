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

TEST_CASE("session rules: the heir is reachable by everyone, the lowest id of the best way") {
  using sessionrules::HeirCandidate;
  // Nobody can host: no heir.
  const HeirCandidate none[] = {{.id = 2}, {.id = 3, .relayed = true}};
  CHECK(sessionrules::Heir(none, 2) == 0);
  CHECK(sessionrules::Heir(nullptr, 0) == 0);
  // Through the relay before directly; the lowest id among the relayed.
  const HeirCandidate mixed[] = {{.id = 2, .canHost = true, .direct = true},
                                 {.id = 4, .canHost = true, .relayed = true},
                                 {.id = 3, .canHost = true, .relayed = true}};
  CHECK(sessionrules::Heir(mixed, 3) == 3);
  // Directly only: the lowest; one neither relayed nor direct is no heir.
  const HeirCandidate direct[] = {{.id = 5, .canHost = true, .direct = true},
                                  {.id = 2, .canHost = true},
                                  {.id = 4, .canHost = true, .direct = true}};
  CHECK(sessionrules::Heir(direct, 3) == 4);
}
