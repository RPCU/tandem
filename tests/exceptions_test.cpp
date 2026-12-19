// The exception file without the game (docs/architecture/story-coop.md,
// "The exception rule"): its lines, the lists the plugin takes from it, and
// the shipped file's verdicts, the same as the code and tandem.ini's
// defaults held until 2026-12-13 (the phase lists: openworld_test.cpp; the
// moment lines: moments_test.cpp).

#include "tandem/exceptions.hpp"

#include <doctest/doctest.h>

#include <fstream>
#include <sstream>
#include <string>
#include <vector>

using namespace tandem;
using exceptions::Kind;

namespace {
exceptions::List Shipped(std::vector<std::string> *errors = nullptr) {
  std::ifstream file(TANDEM_SOURCE_DIR "/dist/exceptions.txt");
  REQUIRE(file.good());
  std::stringstream text;
  text << file.rdbuf();
  return exceptions::Parse(text.str(), errors);
}
} // namespace

TEST_CASE("exception lines: a kind, a key, a verdict, and the comment's three parts") {
  std::string error;
  const auto line = exceptions::ParseLine(
      R"(  phase Base/Open_World/Fixers/open_world_fixers.questphase World  # the open world; 2026-12-06; §13.250)",
      error);
  REQUIRE(line);
  CHECK(line->kind == Kind::Phase);
  // A path's case and slashes do not count.
  CHECK(line->key == R"(base\open_world\fixers\open_world_fixers.questphase)");
  CHECK(line->verdict == "world");
  CHECK(line->why == "the open world");
  CHECK(line->date == "2026-12-06");
  CHECK(line->section == "§13.250");

  // The comment is not needed to read a line (the check asks for it).
  const auto bare = exceptions::ParseLine("actor Judy private", error);
  REQUIRE(bare);
  CHECK(bare->kind == Kind::Actor);
  CHECK(bare->key == "Judy");
  CHECK(bare->why.empty());
  CHECK(bare->section.empty());
  const auto why = exceptions::ParseLine("contact judy host # romance", error);
  REQUIRE(why);
  CHECK(why->why == "romance");
  CHECK(why->date.empty());

  // A moment's key keeps its own form (tandem/moments.hpp reads it).
  const auto moment = exceptions::ParseLine(R"(moment scene:base\q\x.scene watch)", error);
  REQUIRE(moment);
  CHECK(moment->key == R"(scene:base\q\x.scene)");

  // Blank lines and comments are no error.
  for (const auto *nothing : {"", "   ", "# a comment", "   # phase x world"}) {
    CHECK_FALSE(exceptions::ParseLine(nothing, error));
    CHECK(error.empty());
  }
  // An unknown kind, a verdict of another kind, a part missing, one too many.
  for (const auto *bad :
       {"npc jackie private", "phase a.questphase private", "actor judy host",
        "contact judy private", "scene a.scene world", "interact Items.x watch",
        "moment quest:q101 gig", "phase a.questphase", "phase", "phase a.questphase world gig"}) {
    INFO(bad);
    CHECK_FALSE(exceptions::ParseLine(bad, error));
    CHECK_FALSE(error.empty());
  }
}

TEST_CASE("an exception list: keys by verdict, a verdict by key, lines added and taken out") {
  std::vector<std::string> errors;
  auto list = exceptions::Parse("# head\n"
                                "phase a\\b.questphase world\r\n"
                                "phase a\\c.questphase gig # why; 2026-12-06; §13.250\n"
                                "nonsense here\n"
                                "scene a\\s.scene private\n"
                                "scene a\\t.scene public\n"
                                "interact Items.Thing host\n"
                                "interact Items.Other allow",
                                &errors);
  CHECK(list.Size() == 6);
  REQUIRE(errors.size() == 1);
  CHECK(errors[0].starts_with("line 4: "));
  CHECK(list.Keys(Kind::Phase, "world") == std::vector<std::string>{R"(a\b.questphase)"});
  CHECK(list.Keys(Kind::Phase, "activity").empty());
  CHECK(list.Keys(Kind::Scene, "public") == std::vector<std::string>{R"(a\t.scene)"});
  CHECK(list.Keys(Kind::Interact, "allow") == std::vector<std::string>{"Items.Other"});
  CHECK(list.Of(Kind::Phase, "A/C.questphase") == "gig");
  CHECK(list.Of(Kind::Phase, "a\\d.questphase").empty());
  // A UTF-8 byte order mark before the first line is not part of it.
  errors.clear();
  const auto marked = exceptions::Parse("\xEF\xBB\xBFphase a\\b.questphase world\n", &errors);
  CHECK(errors.empty());
  CHECK(marked.Keys(Kind::Phase, "world") == std::vector<std::string>{R"(a\b.questphase)"});
  // The same key under another kind is another entry.
  CHECK(list.Of(Kind::Scene, "a\\b.questphase").empty());

  // tandem.ini adds lines; a bad one is refused and said.
  std::string error;
  CHECK(list.AddLine("actor misty private", error));
  CHECK(list.AddLine("", error));
  CHECK_FALSE(list.AddLine("actor misty", error));
  CHECK_FALSE(error.empty());
  CHECK(list.Size() == 7);
  // One the running game cannot resolve is taken out; a kind replaced whole.
  CHECK(list.Remove(Kind::Phase, "A\\B.questphase"));
  CHECK_FALSE(list.Remove(Kind::Phase, "a\\b.questphase"));
  CHECK(list.Of(Kind::Phase, "a\\b.questphase").empty());
  list.Drop(Kind::Interact);
  CHECK(list.Keys(Kind::Interact, "host").empty());
  CHECK(list.Size() == 4);
}

TEST_CASE("the shipped exception file: every line read, the verdicts of 2026-12-13") {
  std::vector<std::string> errors;
  const auto list = Shipped(&errors);
  for (const auto &error : errors)
    FAIL_CHECK(error);
  // Every entry says why, when, and where the failed general attempt is
  // recorded (story-coop.md, "The exception rule").
  for (const auto &entry : list.Entries()) {
    INFO(exceptions::NameOf(entry.kind) << " " << entry.key);
    CHECK_FALSE(entry.why.empty());
    CHECK(entry.date.size() == 10);
    CHECK(entry.section.starts_with("§13."));
  }
  // The romance partners of the scenes (tandem.ini private_actors' default
  // until now) and of the phone (Phone.reds HostOnly's list until now).
  CHECK(list.Keys(Kind::Actor, "private") ==
        std::vector<std::string>{"judy", "panam", "river", "kerry", "meredith", "prostitute"});
  // (`meredith`, in that list too, matched no contact of the game: Meredith
  // Stout's is `stout`; task exceptions:check refuses a stale entry.)
  CHECK(list.Keys(Kind::Contact, "host") ==
        std::vector<std::string>{"judy", "panam", "river", "kerry"});
  // What was empty stays empty: no moment, no public scene, no quest object.
  CHECK(list.Keys(Kind::Moment, "watch").empty());
  CHECK(list.Keys(Kind::Moment, "play").empty());
  // The two nights no signal tells (research story.md §13.347).
  CHECK(list.Keys(Kind::Scene, "private") ==
        std::vector<std::string>{R"(base\quest\side_quests\sq028\scenes\sq028_05_sex.scene)",
                                 R"(base\quest\side_quests\sq030\scenes\sq030_09_pier.scene)"});
  CHECK(list.Keys(Kind::Scene, "public").empty());
  // V's homes' interaction scenes, which no signal tells (research
  // apartments.md §13.392; plugin/src/activity_natives.cpp's list until
  // 2026-12-18).
  const auto homes = list.Keys(Kind::Scene, "home");
  CHECK(homes.size() == 13);
  CHECK(homes.front() == R"(base\quest\minor_quests\mq000\scenes\mq000_01_apartment.scene)");
  CHECK(list.Keys(Kind::Interact, "host").empty());
  CHECK(list.Keys(Kind::Interact, "allow").empty());
  // 53 phases (2 of them the story's), 6 actors, 4 contacts, 2 private
  // scenes, 13 homes' scenes.
  CHECK(list.Size() == 53 + 6 + 4 + 2 + 13);
}

TEST_CASE("a contact that is the host's alone: by the start of its id, any case") {
  const auto list = Shipped();
  for (const auto *contact : {"judy", "Judy_Alvarez", "panam", "river_ward", "kerry", "KERRY_x"})
    CHECK(exceptions::HostOnlyContact(list, contact));
  // Not inside the id, not another contact, not the scenes' own list.
  for (const auto *contact : {"", "jackie", "regina_jones", "misty", "the_judy", "joytoy", "stout"})
    CHECK_FALSE(exceptions::HostOnlyContact(list, contact));
  CHECK_FALSE(exceptions::HostOnlyContact({}, "judy"));
}
