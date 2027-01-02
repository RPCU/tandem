// What may pop up on the player's screen, and when (core/include/tandem/
// notices.hpp; Text.reds asks it through TandemNoticeLine).

#include "tandem/notices.hpp"

#include <doctest/doctest.h>

#include <map>
#include <set>

using namespace tandem;
using notices::Class;
using notices::Line;
using notices::Notice;
using notices::Said;

namespace {
constexpr std::uint64_t kS = 1'000'000;
constexpr std::uint64_t kT0 = 1000 * kS;

Notice Of(const char *key, const char *text, const char *about = "", float seconds = 5.0f,
          std::uint32_t session = 0) {
  return {.key = key, .text = text, .about = about, .seconds = seconds, .session = session};
}

// A line ticked every 100 ms: what came up, and when.
struct Screen {
  Line line;
  std::uint64_t now = kT0;
  std::uint32_t session = 1;
  std::string up; // the key on screen
  std::vector<std::string> shown;

  Screen() { line.Next(now, session, 0); }
  Said Say(Notice notice, std::int32_t level = 0) {
    return line.Push(now, std::move(notice), level);
  }
  void Run(double seconds, std::uint32_t holds = 0) {
    const auto to = now + static_cast<std::uint64_t>(seconds * 1e6);
    while (now < to) {
      now += 100'000;
      const auto next = line.Next(now, session, holds);
      if (next.gone)
        up.clear();
      if (next.has) {
        up = next.what.key;
        shown.push_back(up);
      }
    }
  }
};
using Keys = std::vector<std::string>;
} // namespace

TEST_CASE("notices: the table has each key once, and a family of one kind") {
  std::set<std::string_view> keys;
  std::map<std::string_view, bool> families;
  std::size_t quiet = 0;
  for (const auto &rule : notices::Rules()) {
    INFO(rule.key);
    CHECK(keys.insert(rule.key).second);
    if (!rule.family.empty())
      CHECK(families.emplace(rule.family, rule.each).first->second == rule.each);
    // A Quiet row is there to end its family, nothing else.
    if (rule.klass == Class::Quiet) {
      CHECK_FALSE(rule.family.empty());
      ++quiet;
    }
  }
  CHECK(quiet < 12);
}

TEST_CASE("notices: what never pops up") {
  // Technical: the status panel and the log have them.
  for (const char *key :
       {"Degraded-Off", "Degraded-Fallback", "Degraded-Many", "Degraded-Other", "Degraded-Back",
        "Degraded-Chosen", "Mods-Replaced-Weapon", "Mods-DifferWhere", "Session-Resync",
        "Levels-Scaled", "Scaling-On",
        // What the player sees, or just did.
        "Session-JoinedOf", "Session-Hosting", "Session-YouLeft", "Elsewhere-Braindance",
        "Revive-Down", "Revive-PlayerUp", "Comms-LinkSent", "Comms-LinkAsked", "Phone-Invited",
        "Trade-Asked", "Story-SceneStarted", "Spectate-Ask", "Scene-InScene", "Race-Offer",
        "Travel-Along", "Transit-Riding", "Activities-Photo", "No-SuchKey"}) {
    INFO(key);
    CHECK(notices::RuleOf(key).klass == Class::Quiet);
  }
  Screen screen;
  CHECK(screen.Say(Of("Degraded-Fallback", "x")) == Said::Quiet);
  CHECK(screen.line.Idle(screen.now));
  // A core failure is never silent, nor what would be lost.
  for (const char *key : {"Session-CoreOff", "Degraded-CoreEnded", "Session-Ended",
                          "Story-NotRestored", "Saves-Failed", "Exit-NotSaved", ""})
    CHECK(notices::RuleOf(key).klass == Class::Now);
}

TEST_CASE("notices: one at a time, with a breath between, the most important first") {
  Screen screen;
  CHECK(screen.Say(Of("Session-PlayerJoined", "Mina joined", "Mina")) == Said::Waits);
  screen.Run(0.1);
  CHECK(screen.up == "Session-PlayerJoined");
  screen.Run(1.5);
  screen.Say(Of("Garage-Kept", "New vehicle"));
  screen.Say(Of("Strand-Back", "Back"));
  // A glance waits for the other's end and 3 s more.
  screen.Run(4.0);
  CHECK(screen.shown.size() == 1);
  screen.Run(1.0);
  CHECK(screen.shown == Keys{"Session-PlayerJoined", "Garage-Kept"});
  // What must be read takes its place; one seen for a second does not come back.
  screen.Run(1.5);
  screen.Say(Of("Saves-Failed", "Not saved"));
  screen.Run(0.1);
  CHECK(screen.up == "Saves-Failed");
  screen.Run(12);
  CHECK(screen.shown == Keys{"Session-PlayerJoined", "Garage-Kept", "Saves-Failed", "Strand-Back"});
  screen.Run(4);
  CHECK(screen.line.Idle(screen.now));
}

TEST_CASE("notices: a glance barely seen comes back after what took its place") {
  Screen screen;
  screen.Say(Of("Garage-Kept", "New vehicle"));
  screen.Run(0.5);
  screen.Say(Of("Saves-Failed", "Not saved"));
  screen.Run(15);
  CHECK(screen.shown == Keys{"Garage-Kept", "Saves-Failed", "Garage-Kept"});
}

TEST_CASE(
    "notices: held back in a conversation, a cinematic, a fight, a menu; dropped if none ends") {
  for (const auto hold :
       {notices::kTalks, notices::kFilm, notices::kFights, notices::kMenu, notices::kCovered}) {
    INFO(hold);
    Screen screen;
    screen.Run(0.1, hold);
    screen.Say(Of("Garage-Kept", "New vehicle"));
    screen.Run(10, hold);
    CHECK(screen.shown.empty());
    // Calm for a second and a half: choices come and go within a conversation.
    screen.Run(1.0);
    screen.Run(0.2, hold);
    screen.Run(1.3);
    CHECK(screen.shown.empty());
    screen.Run(0.5);
    CHECK(screen.shown == Keys{"Garage-Kept"});

    screen.Say(Of("Strand-Back", "Back"));
    screen.Run(46, hold);
    CHECK(screen.line.Waiting() == 0);
    screen.Run(10);
    CHECK(screen.shown.size() == 1);
  }
}

TEST_CASE("notices: what must be read shows in a fight or a talk, and waits out a film") {
  Screen screen;
  screen.Say(Of("Revive-PlayerDown", "Mina is down", "Mina"));
  screen.Run(0.2, notices::kFights | notices::kTalks);
  CHECK(screen.up == "Revive-PlayerDown");
  screen.Run(10);
  screen.Say(Of("Saves-Failed", "Not saved"));
  screen.Run(200, notices::kFilm);
  CHECK(screen.shown.size() == 1);
  screen.Run(0.2);
  CHECK(screen.up == "Saves-Failed");
}

TEST_CASE("notices: a reply is now or never") {
  Screen screen;
  screen.Say(Of("Interact-Busy", "Mina is busy"));
  screen.Run(0.1, notices::kFights | notices::kMenu);
  CHECK(screen.up == "Interact-Busy");
  // The next act's answer takes its place at once.
  screen.Say(Of("Interact-TooFar", "Too far"));
  screen.Run(0.1);
  CHECK(screen.up == "Interact-TooFar");
  // The same one pressed again and again says it once.
  CHECK(screen.Say(Of("Interact-TooFar", "Too far")) == Said::Repeat);
  screen.Run(6);
  CHECK(screen.Say(Of("Interact-TooFar", "Too far")) == Said::Waits);
  screen.Run(3, notices::kCovered);
  screen.Run(3);
  CHECK(screen.shown.size() == 2);

  // No tick (a stopped world's menu): shown at once.
  Line still;
  CHECK(still.Push(kT0, Of("Trade-TableFull", "Full")) == Said::Now);
  CHECK(still.Push(kT0, Of("Garage-Kept", "x")) == Said::Waits);
}

TEST_CASE("notices: a repeat is dropped, several alike are one") {
  Screen screen;
  screen.Say(Of("Session-PlayerJoined", "Mina joined", "Mina"));
  screen.Run(10);
  CHECK(screen.Say(Of("Session-PlayerJoined", "Mina joined", "Mina")) == Said::Repeat);
  // Another player's is no repeat.
  CHECK(screen.Say(Of("Session-PlayerJoined", "Ravi joined", "Ravi")) == Said::Waits);
  screen.Run(10);
  // Lost, back, lost before anybody looked: the last word alone.
  screen.Run(0.1, notices::kFights);
  screen.Say(Of("Session-PlayerAway", "lost", "Mina"));
  screen.Say(Of("Session-PlayerBack", "back", "Mina"));
  screen.Say(Of("Session-PlayerLeft", "left", "Mina"));
  CHECK(screen.line.Waiting() == 1);
  screen.Run(5);
  CHECK(screen.up == "Session-PlayerLeft");
  // The countdown of a lost connection, said again every ten seconds.
  screen.Run(10);
  screen.Say(Of("Session-Waiting", "lost (60 s)", "Mina"));
  screen.Run(10);
  CHECK(screen.Say(Of("Session-Waiting", "lost (50 s)", "Mina")) == Said::Repeat);
}

TEST_CASE("notices: gone at once when its reason ends") {
  Screen screen;
  screen.Say(Of("Revive-PlayerDown", "Mina is down", "Mina"));
  screen.Run(1);
  CHECK(screen.Say(Of("Revive-PlayerUp", "Mina is up", "Ravi")) == Said::Quiet);
  screen.Run(0.1);
  CHECK(screen.up == "Revive-PlayerDown");
  screen.Say(Of("Revive-PlayerUp", "Mina is up", "Mina"));
  screen.Run(0.1);
  CHECK(screen.up.empty());
  // Down again just after: told again.
  CHECK(screen.Say(Of("Revive-PlayerDown", "Mina is down", "Mina")) == Said::Waits);
  screen.Run(10);

  // An offer answered, up or waiting.
  screen.Say(Of("Travel-Asks", "Mina asks", "Mina", 15));
  screen.Run(1);
  CHECK(screen.up == "Travel-Asks");
  screen.line.End("regroup");
  screen.Run(0.1);
  CHECK(screen.up.empty());
  screen.Say(Of("Travel-Asks", "Mina asks", "Mina", 15));
  screen.line.End("regroup");
  CHECK(screen.line.Waiting() == 0);
  // Answered with a press that did nothing: why.
  screen.Say(Of("Travel-Asks", "Mina asks", "Mina", 15));
  screen.Run(5);
  screen.Say(Of("Travel-GetUp", "Get up first", "Mina"));
  screen.line.End("regroup");
  screen.Run(0.1);
  CHECK(screen.up == "Travel-GetUp");
  screen.Run(10);
  // One nobody could see in its time is past.
  screen.Say(Of("Travel-Asks", "Mina asks", "Mina", 15));
  screen.Run(16, notices::kTalks);
  CHECK(screen.line.Waiting() == 0);
  CHECK(screen.line.Dropped().empty());
}

TEST_CASE("notices: an offer sounds, nothing else does") {
  for (const auto &rule : notices::Rules()) {
    if (rule.klass == Class::Quiet)
      continue;
    Line line;
    line.Next(kT0, 0, 0);
    Notice notice = Of(std::string(rule.key).c_str(), "x");
    CHECK(line.Push(kT0, notice) == Said::Waits);
    const auto next = line.Next(kT0 + 1, 0, 0);
    REQUIRE(next.has);
    CHECK(next.sound == (rule.klass == Class::Offer));
  }
}

TEST_CASE("notices: a load or the session's end takes what is past with it") {
  Screen screen;
  screen.Say(Of("Session-PlayerJoined", "Mina joined", "Mina", 5, 1));
  screen.Run(1);
  screen.Say(Of("Garage-Kept", "New vehicle", "", 5, 1));
  screen.Say(Of("Session-Ended", "Ended", "", 5, 1));
  screen.session = 0;
  screen.Run(0.1, notices::kLoading);
  CHECK(screen.up.empty());
  CHECK(screen.line.Waiting() == 1);
  // What still holds is read once the world is back.
  screen.Run(40, notices::kLoading);
  screen.Run(0.1);
  CHECK(screen.up == "Session-Ended");
  // The next session's own.
  screen.session = 2;
  screen.Run(10);
  screen.Say(Of("Garage-Kept", "New vehicle", "", 5, 1));
  screen.Run(5);
  CHECK(screen.shown.back() == "Session-Ended");
}

TEST_CASE("notices: the player's setting") {
  Screen screen;
  CHECK(screen.Say(Of("Garage-Kept", "x"), 1) == Said::Hidden);
  CHECK(screen.Say(Of("Interact-Busy", "x"), 1) == Said::Waits);
  CHECK(screen.Say(Of("Interact-TooFar", "x"), 2) == Said::Hidden);
  CHECK(screen.Say(Of("Trade-Asks", "x"), 2) == Said::Waits);
  CHECK(screen.Say(Of("Saves-Failed", "x"), 2) == Said::Waits);
}

TEST_CASE("notices: a few wait at most, the least important makes room") {
  Screen screen;
  screen.Run(0.1, notices::kFilm);
  for (const char *key : {"Saves-Failed", "Garage-Kept", "Strand-Back", "Session-Ended"})
    screen.Say(Of(key, "x"));
  CHECK(screen.line.Waiting() == notices::kMost);
  screen.Say(Of("Story-NotRestored", "x"));
  CHECK(screen.line.Waiting() == notices::kMost);
  CHECK(screen.line.Dropped() == Keys{"Garage-Kept"});
}

TEST_CASE("notices: up for as long as its words need, and short") {
  const std::string longest(200, 'x');
  for (const auto klass : {Class::Glance, Class::Reply, Class::Offer, Class::Now}) {
    CHECK(notices::ShowUs(klass, "x") >= 2 * kS);
    CHECK(notices::ShowUs(klass, longest) <= 7 * kS);
    CHECK(notices::ShowUs(klass, longest) > notices::ShowUs(klass, "x"));
  }
  CHECK(notices::ShowUs(Class::Glance, std::string(50, 'x')) == 4 * kS);
}

TEST_CASE("notices: a sign is steady, and one told at its start goes by itself") {
  auto watched = notices::kWatchedSign;
  std::uint64_t t = kT0;
  const auto run = [&](notices::Sign &sign, double seconds, bool on) {
    bool up = false;
    for (const auto to = t + static_cast<std::uint64_t>(seconds * 1e6); t < to; t += 100'000)
      up = sign.Up(t, on);
    return up;
  };
  CHECK_FALSE(run(watched, 1.4, true));
  CHECK(run(watched, 0.3, true));
  CHECK(run(watched, 600, true));
  CHECK(run(watched, 1.0, false)); // a flap
  CHECK(run(watched, 1.0, true));
  CHECK_FALSE(run(watched, 1.7, false));

  auto unseen = notices::kUnseenSign;
  // A tier that flaps shows nothing.
  for (int i = 0; i < 20; ++i) {
    CHECK_FALSE(run(unseen, 2, true));
    CHECK_FALSE(run(unseen, 2, false));
  }
  CHECK(run(unseen, 3.2, true));
  CHECK_FALSE(run(unseen, 5, true));
  CHECK_FALSE(run(unseen, 600, true)); // told once for the whole stretch
  CHECK_FALSE(run(unseen, 2, false));
  CHECK(run(unseen, 3.2, true)); // minutes later: again
  CHECK_FALSE(run(unseen, 10, false));
  CHECK_FALSE(run(unseen, 10, true)); // not so soon
  unseen.Reset();
  CHECK(run(unseen, 3.2, true));
}

TEST_CASE("notices: the story's line is not said twice in a row") {
  notices::Cards cards;
  CHECK(cards.Due(kT0, "Company-Along"));
  CHECK(cards.Due(kT0 + kS, "Company-Eyes"));
  CHECK_FALSE(cards.Due(kT0 + 40 * kS, "Company-Along"));
  CHECK(cards.Due(kT0 + 46 * kS, "Company-Along"));
  cards.Clear();
  CHECK(cards.Due(kT0 + 47 * kS, "Company-Along"));
}
