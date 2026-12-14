// The plugin's English sentences, known again for the player's language:
// what the real producers say goes through wording::Of.

#include "ports.hpp"
#include "tandem/compat.hpp"
#include "tandem/session.hpp"
#include "tandem/wording.hpp"

#include <doctest/doctest.h>

#include <format>

using namespace tandem;
using wording::Said;

TEST_CASE("a refused join's notice for the host is known, with who and their build") {
  CHECK(wording::Of(compat::RefusalForHost("Jackie", 45, "0.3.0+abc")) ==
        Said{"Said-RefusedVersion", "Jackie", "0.3.0+abc"});
  CHECK(wording::Of(compat::RefusalForHost("Jackie", 45, "")) ==
        Said{"Said-RefusedVersionNoBuild", "Jackie", ""});
  // A Hello we could not read: nobody's name.
  CHECK(wording::Of(compat::RefusalForHost("", 6, "")) == Said{"Said-StrangerVersion", "", ""});
  CHECK(wording::Of(compat::ExpansionRefusalForHost("Jackie", false)) ==
        Said{"Said-RefusedTheirExpansion", "Jackie", ""});
  CHECK(wording::Of(compat::ExpansionRefusalForHost("Jackie", true)) ==
        Said{"Said-RefusedOurExpansion", "Jackie", ""});
  // A name with the sentence's own words in it is still one name.
  CHECK(wording::Of(compat::ExpansionRefusalForHost("V could not join", false)).a ==
        "V could not join");
}

TEST_CASE("what two installations differ in is known") {
  const proto::Install ours{
      .build = "0.3.1+aaa", .game = "3.0.88.65183", .scripts = 1, .tweaks = 1};
  auto theirs = ours;
  theirs.build = "0.3.0+bbb";
  theirs.game = "3.0.80.1";
  auto lines = compat::Differences(ours, theirs, "Judy");
  REQUIRE(lines.size() == 2);
  CHECK(wording::Of(lines[0]) == Said{"Said-DiffersBuild", "Judy", "0.3.0+bbb"});
  CHECK(wording::Of(lines[1]) == Said{"Said-DiffersGame", "Judy", "3.0.80.1"});
  const auto files = [&](std::uint64_t scripts, std::uint64_t tweaks) {
    auto other = ours;
    other.scripts = scripts;
    other.tweaks = tweaks;
    const auto said = compat::Differences(ours, other, "Judy");
    REQUIRE(said.size() == 1);
    return wording::Of(said[0]);
  };
  CHECK(files(2, 2) == Said{"Said-DiffersScriptsTweaks", "Judy", ""});
  CHECK(files(2, 1) == Said{"Said-DiffersScripts", "Judy", ""});
  CHECK(files(1, 2) == Said{"Said-DiffersTweaks", "Judy", ""});
}

TEST_CASE("every startup problem is known") {
  // Another game version, every needed mod missing, then too old; no
  // scripts, no tweaks.
  compat::Facts facts{.game = compat::Version{1, 2, 3, 4}};
  auto startup = compat::Check(facts);
  REQUIRE(startup.problems.size() >= 3);
  for (const auto &problem : startup.problems) {
    CAPTURE(problem);
    CHECK_FALSE(wording::Of(problem).key.empty());
  }
  CHECK(wording::Of(startup.problems.front()) ==
        Said{"Said-GameVersion", std::string(compat::kGamePatch), "1.2.3.4"});
  bool missing = false, old = false;
  for (const auto &need : compat::kRequirements) {
    if (!need.needed)
      continue;
    facts.mods.push_back(
        {.name = std::string(need.name), .present = true, .version = compat::Version{0, 0, 1}});
  }
  for (const auto &problem : startup.problems)
    missing |= wording::Of(problem).key == "Said-ModMissing";
  startup = compat::Check(facts);
  for (const auto &problem : startup.problems) {
    CAPTURE(problem);
    const auto said = wording::Of(problem);
    CHECK_FALSE(said.key.empty());
    if (said.key == "Said-ModOld") {
      old = true;
      CHECK_FALSE(said.a.empty());
      CHECK_FALSE(said.b.empty());
    }
  }
  CHECK(missing);
  CHECK(old);
  compat::Facts bare{.game = compat::kGame, .scripts = false, .tweaks = false};
  bool scripts = false, tweaks = false;
  for (const auto &problem : compat::Check(bare).problems) {
    scripts |= wording::Of(problem).key == "Said-ScriptsMissing";
    tweaks |= wording::Of(problem).key == "Said-TweaksMissing";
  }
  CHECK(scripts);
  CHECK(tweaks);
  CHECK(wording::Of(compat::ExpansionProblem(compat::Expansion::Disabled)).key ==
        "Said-ExpansionDisabled");
  CHECK(wording::Of(compat::ExpansionProblem(compat::Expansion::Missing)).key ==
        "Said-ExpansionMissing");
}

TEST_CASE("why a session could not start is known") {
  // A port already taken, as the session says it.
  const auto port = test::NextPort();
  std::string error, second;
  const auto first = net::Session::Listen(port, 2, error);
  REQUIRE_MESSAGE(first, error);
  const auto again = net::Session::Listen(port, 2, second);
  if (!again)
    CHECK(wording::Of(second) == Said{"Reason-ListenPort", std::to_string(port), ""});
  CHECK(wording::Of("unknown host no-such.example") ==
        Said{"Reason-UnknownHost", "no-such.example", ""});
  CHECK(wording::Of("unknown relay relay.example.org") ==
        Said{"Reason-UnknownRelay", "relay.example.org", ""});
  CHECK(wording::Of("the relay refused us (error 9)") == Said{"Reason-RelayError", "9", ""});
  CHECK(wording::Of("could not create a UDP socket").key == "Reason-Socket");
  CHECK(wording::Of("a join code needs a relay (relay = host:port in tandem.ini)").key ==
        "Reason-NeedsRelay");
  CHECK(wording::Of("the session ended").key == "Reason-Ended");
}

TEST_CASE("a text that is no sentence of ours is left as it is") {
  for (const std::string_view text :
       {"", "hello", "unknown host ", "could not listen on UDP port ", "the session ended.",
        "Jackie could not join", "x's game is version , yours is 2"})
    CHECK(wording::Of(text) == Said{});
}
