// The HUD's warning line, one notice at a time (core/include/tandem/
// notices.hpp; Text.reds asks it through TandemNoticeLine).

#include "tandem/notices.hpp"

#include <doctest/doctest.h>

using namespace tandem;
using notices::Line;
using notices::Notice;
using notices::Said;

namespace {
constexpr std::uint64_t kS = 1'000'000;

Notice Of(const char *key, const char *text, std::int32_t importance, float seconds = 5.0f) {
  return {.key = key, .text = text, .kind = 0, .seconds = seconds, .importance = importance};
}

// A line whose tick runs: `Next` every 100 ms from `from` to `to`, what it
// handed out last (if any).
std::optional<Notice> Run(Line &line, std::uint64_t from, std::uint64_t to) {
  std::optional<Notice> last;
  for (auto t = from; t <= to; t += 100'000)
    if (auto next = line.Next(t))
      last = next;
  return last;
}
} // namespace

TEST_CASE("notices: a free line shows at once; one said while another is up waits its time") {
  Line line;
  line.Next(10 * kS);
  CHECK(line.Push(10 * kS, Of("Revive-Down", "Mina is down", 2)) == Said::Now);
  CHECK(line.Push(10 * kS + 200'000, Of("Trade-Asks", "Mina wants to trade", 2)) == Said::Waits);
  CHECK(line.Waiting() == 1);
  // Not before the first has had its reading time.
  CHECK_FALSE(Run(line, 10 * kS + 300'000, 10 * kS + notices::kReadUs - 100'000));
  const auto next = line.Next(10 * kS + notices::kReadUs);
  REQUIRE(next);
  CHECK(next->key == "Trade-Asks");
  CHECK(next->seconds == 5.0f);
  CHECK(line.Waiting() == 0);
  // And the line is taken again from then.
  CHECK(line.Push(10 * kS + notices::kReadUs + 100'000, Of("Saves-Failed", "x", 2)) == Said::Waits);
}

TEST_CASE("notices: a short notice keeps the line only its own time") {
  Line line;
  line.Next(kS);
  CHECK(line.Push(kS, Of("A", "a", 1, 1.0f)) == Said::Now);
  line.Next(kS + 900'000);
  CHECK(line.Push(kS + 900'000, Of("B", "b", 1)) == Said::Waits);
  line.Next(2 * kS);
  // The first was up for its second: the line was free, B went up with Next.
  CHECK(line.Waiting() == 0);
}

TEST_CASE("notices: with no tick nothing waits (a menu, a loading screen)") {
  Line line;
  // Never ticked.
  CHECK(line.Push(kS, Of("A", "a", 1)) == Said::Now);
  CHECK(line.Push(kS + 1, Of("B", "b", 1)) == Said::Now);
  // Ticked, then silent for more than the gap.
  line.Next(5 * kS);
  CHECK(line.Push(5 * kS, Of("C", "c", 1)) == Said::Now);
  CHECK(line.Push(5 * kS + notices::kTickGapUs + 1, Of("D", "d", 1)) == Said::Now);
  CHECK(line.Waiting() == 0);
}

TEST_CASE("notices: the same words are a repeat, the same key takes its place") {
  Line line;
  line.Next(kS);
  CHECK(line.Push(kS, Of("Exit-Saving", "Saving…", 2)) == Said::Now);
  CHECK(line.Push(kS + 100'000, Of("Exit-Saving", "Saving…", 2)) == Said::Repeat);
  CHECK(line.Push(kS + 200'000, Of("Exit-Saving", "Saved", 2)) == Said::Now);
  // Another kind with the same words is not a repeat.
  Notice bad = Of("", "Saved", 2);
  bad.kind = 1;
  CHECK(line.Push(kS + 300'000, bad) == Said::Waits);
  // Waiting: a newer one of the same key replaces the older, in its place.
  CHECK(line.Push(kS + 400'000, Of("Trade-Asks", "Mina wants to trade", 2)) == Said::Waits);
  CHECK(line.Push(kS + 500'000, Of("Trade-Asks", "Ravi wants to trade", 2)) == Said::Waits);
  CHECK(line.Waiting() == 2);
  // The in-place change did not give the first more time.
  const auto first = line.Next(kS + notices::kReadUs);
  REQUIRE(first);
  CHECK(first->text == "Saved");
  CHECK(first->kind == 1);
  const auto second = line.Next(kS + 2 * notices::kReadUs);
  REQUIRE(second);
  CHECK(second->text == "Ravi wants to trade");
}

TEST_CASE("notices: a more important one takes the line; a notice barely seen comes back") {
  Line line;
  line.Next(kS);
  CHECK(line.Push(kS, Of("Session-Joined", "Mina joined", 1)) == Said::Now);
  line.Next(kS + 500'000);
  // Up for half a second: it is shown again after the one that took over.
  CHECK(line.Push(kS + 500'000, Of("Revive-Down", "Mina is down", 2)) == Said::Now);
  CHECK(line.Waiting() == 1);
  const auto back = Run(line, kS + 600'000, kS + 500'000 + notices::kReadUs);
  REQUIRE(back);
  CHECK(back->key == "Session-Joined");

  // Up for longer than a glance: read, not shown again.
  Line other;
  other.Next(kS);
  CHECK(other.Push(kS, Of("Session-Joined", "Mina joined", 1)) == Said::Now);
  other.Next(kS + notices::kGlanceUs);
  CHECK(other.Push(kS + notices::kGlanceUs, Of("Revive-Down", "Mina is down", 2)) == Said::Now);
  CHECK(other.Waiting() == 0);
  // A less important one never takes the line.
  CHECK(other.Push(kS + notices::kGlanceUs + 1, Of("Session-Left", "Ravi left", 1)) == Said::Waits);
}

TEST_CASE("notices: the most important waits least, each in the order it came") {
  Line line;
  line.Next(kS);
  CHECK(line.Push(kS, Of("A", "a", 2)) == Said::Now);
  CHECK(line.Push(kS + 1, Of("B", "b", 1)) == Said::Waits);
  CHECK(line.Push(kS + 2, Of("C", "c", 2)) == Said::Waits);
  CHECK(line.Push(kS + 3, Of("D", "d", 2)) == Said::Waits);
  std::string order;
  for (std::uint64_t t = kS + notices::kReadUs; line.Waiting() > 0; t += notices::kReadUs) {
    const auto next = line.Next(t);
    REQUIRE(next);
    order += next->key;
  }
  CHECK(order == "CDB");
}

TEST_CASE("notices: no more than kMost wait; the oldest of the least important makes room") {
  Line line;
  line.Next(kS);
  CHECK(line.Push(kS, Of("On", "on", 2)) == Said::Now);
  const char *keys[] = {"K0", "K1", "K2", "K3", "K4", "K5"};
  for (std::size_t i = 0; i < notices::kMost; ++i)
    CHECK(line.Push(kS + 1 + i, Of(keys[i], keys[i], i == 1 || i == 3 ? 1 : 2)) == Said::Waits);
  CHECK(line.Waiting() == notices::kMost);
  // One no more important than the least of them is dropped itself.
  CHECK(line.Push(kS + 10, Of("Low", "low", 1)) == Said::Dropped);
  CHECK(line.Lost().empty());
  // A more important one takes the place of the oldest least important.
  CHECK(line.Push(kS + 11, Of("High", "high", 2)) == Said::Waits);
  CHECK(line.Lost() == "K1");
  CHECK(line.Waiting() == notices::kMost);
  line.Clear();
  CHECK(line.Waiting() == 0);
  CHECK(line.Push(kS + 12, Of("After", "after", 0)) == Said::Now);
}

TEST_CASE("notices: longer words keep the line longer, never past the notice's own time") {
  CHECK(notices::ReadUs(Of("A", "Mina is down", 2)) == notices::kReadUs);
  // 60 bytes: 1 s and 50 ms a byte.
  const std::string sixty(60, 'x');
  CHECK(notices::ReadUs(Of("A", sixty.c_str(), 2, 10.0f)) == 4 * kS);
  CHECK(notices::ReadUs(Of("A", sixty.c_str(), 2, 3.0f)) == 3 * kS);
  const std::string page(400, 'x');
  CHECK(notices::ReadUs(Of("A", page.c_str(), 2, 5.0f)) == 5 * kS);
  // No time of its own: the words' time.
  CHECK(notices::ReadUs(Of("A", "a", 2, 0.0f)) == notices::kReadUs);

  Line line;
  line.Next(kS);
  CHECK(line.Push(kS, Of("A", sixty.c_str(), 2, 10.0f)) == Said::Now);
  CHECK(line.Push(kS + 1, Of("B", "b", 2)) == Said::Waits);
  CHECK_FALSE(Run(line, kS + 100'000, 5 * kS - 100'000));
  CHECK(line.Next(5 * kS));
}

TEST_CASE("notices: one that waited too long, or another session's, is never shown") {
  Line line;
  line.Next(0);
  CHECK(line.Push(100'000, Of("A", "the first", 1)) == Said::Now);
  auto late = Of("B", "said before a long menu", 1);
  late.session = 2;
  CHECK(line.Push(200'000, late) == Said::Waits);
  // No tick for longer than a notice may wait (a menu): past when it resumes.
  CHECK_FALSE(line.Next(200'000 + notices::kWaitUs + kS, 2));
  CHECK(line.Stale() == 1);
  CHECK(line.Waiting() == 0);

  // Said in session 2, its turn after the session's end: dropped; one said
  // out of a session, or in the session we are in, has its turn.
  line.Clear();
  line.Next(0, 2);
  CHECK(line.Push(100'000, Of("A", "the first", 1)) == Said::Now);
  auto theirs = Of("B", "a partner's news", 1);
  theirs.session = 2;
  CHECK(line.Push(200'000, theirs) == Said::Waits);
  CHECK(line.Push(300'000, Of("C", "the session ended", 1)) == Said::Waits);
  const auto next = Run(line, 400'000, 4 * kS);
  // (Run ticks out of a session: session 0.)
  REQUIRE(next);
  CHECK(next->key == "C");
  CHECK(line.Waiting() == 0);
  line.Clear();
  line.Next(0, 2);
  CHECK(line.Push(100'000, Of("A", "the first", 1)) == Said::Now);
  CHECK(line.Push(200'000, theirs) == Said::Waits);
  std::optional<Notice> kept;
  for (auto t = 300'000ull; t <= 4 * kS && !kept; t += 100'000)
    kept = line.Next(t, 2);
  REQUIRE(kept);
  CHECK(kept->key == "B");
}
