// The moment list without the game (docs/architecture/scripted-moments.md,
// "The moment list"): keys and lines as the exception file writes them
// (dist/exceptions.txt, `moment KEY watch|play`), and which entry decides
// for what the host's V is in.

#include "tandem/moments.hpp"

#include <doctest/doctest.h>

#include <fstream>
#include <sstream>
#include <string>

using namespace tandem;

namespace {
// A stand-in for the engine's ResourcePath hash: the path's length and its
// first letter, never 0.
std::uint64_t FakeHash(std::string_view path) {
  return path.empty() ? 0 : (path.size() << 8) | static_cast<unsigned char>(path.front());
}

// A `moment` line of the exception file, as the plugin reads it.
std::optional<moments::Entry> Line(std::string_view text, std::string &error) {
  const auto line = exceptions::ParseLine(text, error);
  if (!line)
    return std::nullopt;
  return moments::OfException(*line, FakeHash, error);
}
} // namespace

TEST_CASE("moment list keys: scene and phase paths or hashes, a piece of the journal path") {
  using moments::Kind;
  using moments::Verdict;
  std::string error;
  const auto scene = moments::ParseKey(R"( scene:base\quest\main_quests\q005\scenes\x.scene )",
                                       Verdict::Watch, FakeHash, error);
  REQUIRE(scene);
  CHECK(scene->kind == Kind::Scene);
  CHECK(scene->hash == FakeHash(R"(base\quest\main_quests\q005\scenes\x.scene)"));
  const auto phase = moments::ParseKey("PHASE:0x00ab12", Verdict::Play, FakeHash, error);
  REQUIRE(phase);
  CHECK(phase->kind == Kind::Phase);
  CHECK(phase->hash == 0xab12);
  const auto quest = moments::ParseKey("quest:Q101_", Verdict::Watch, FakeHash, error);
  REQUIRE(quest);
  CHECK(quest->kind == Kind::Quest);
  CHECK(quest->text == "q101_");

  for (const auto *bad : {"q101_", "quest:", "npc:jackie", "scene:"}) {
    error.clear();
    CHECK_FALSE(moments::ParseKey(bad, Verdict::Watch, FakeHash, error));
    CHECK_FALSE(error.empty());
  }
  // A path with no hash (no hasher): refused, not a match for everything.
  CHECK_FALSE(moments::ParseKey("scene:a.scene", Verdict::Watch, nullptr, error));
}

TEST_CASE("moment lines of the exception file: a key, a verdict, a comment") {
  std::string error;
  const auto line =
      Line("moment quest:q005_heist watch  # the AV crash: no seat; 2026-12-01", error);
  REQUIRE(line);
  CHECK(line->verdict == moments::Verdict::Watch);
  CHECK(line->kind == moments::Kind::Quest);
  CHECK(line->note == "the AV crash: no seat");
  const auto play = Line("moment phase:0x20 play", error);
  REQUIRE(play);
  CHECK(play->verdict == moments::Verdict::Play);
  CHECK(play->hash == 0x20);
  CHECK_FALSE(Line("   # only a comment", error));
  CHECK(error.empty());
  CHECK_FALSE(Line("", error));
  CHECK(error.empty());
  // Not a verdict of a moment; no verdict; not a moment's key; another kind.
  CHECK_FALSE(Line("moment quest:q001 skip", error));
  CHECK_FALSE(error.empty());
  CHECK_FALSE(Line("moment quest:q001", error));
  CHECK_FALSE(error.empty());
  CHECK_FALSE(Line("moment npc:jackie watch", error));
  CHECK_FALSE(error.empty());
  CHECK_FALSE(Line("actor judy private", error));
  CHECK_FALSE(error.empty());
}

TEST_CASE("the list's verdict: the scene before the phase before the quest, watch on a tie") {
  using moments::Verdict;
  std::string error;
  moments::List list;
  for (const auto *line :
       {"moment quest:q005_ watch", "moment phase:0x20 play", "moment phase:0x21 watch",
        "moment scene:0x30 play", "moment scene:0x31 watch", "moment scene:0x31 play"})
    list.Add(*Line(line, error));
  CHECK(list.Size() == 6);
  CHECK(list.HasPhases());

  const moments::Entry *matched = nullptr;
  CHECK(list.Of({}) == Verdict::None);
  CHECK(list.Of({.quest = "quests/main_quest/prologue/Q005_heist/escape"}, &matched) ==
        Verdict::Watch);
  REQUIRE(matched);
  CHECK(matched->kind == moments::Kind::Quest);
  // A phase in that quest marked play: the phase decides.
  CHECK(list.Of({.phases = {0x99, 0x20}, .quest = "q005_heist"}) == Verdict::Play);
  CHECK(list.Of({.phases = {0x20, 0x21}}) == Verdict::Watch);
  // The scene decides over both.
  CHECK(list.Of({.scene = 0x30, .phases = {0x21}, .quest = "q005_heist"}) == Verdict::Play);
  CHECK(list.Of({.scene = 0x31}) == Verdict::Watch);
  CHECK(list.Of({.scene = 0x32, .phases = {0x22}, .quest = "q101_"}, &matched) == Verdict::None);
  CHECK(matched == nullptr);

  moments::List quests;
  quests.Add(*Line("moment quest:q101 watch", error));
  CHECK_FALSE(quests.HasPhases());
}

TEST_CASE("the shipped exception file's moment lines are moments") {
  std::ifstream file(TANDEM_SOURCE_DIR "/dist/exceptions.txt");
  REQUIRE(file.good());
  std::stringstream text;
  text << file.rdbuf();
  std::vector<std::string> errors;
  const auto list = exceptions::Parse(text.str(), &errors);
  CHECK(errors.empty());
  for (const auto &entry : list.Entries()) {
    if (entry.kind != exceptions::Kind::Moment)
      continue;
    std::string error;
    INFO("moment " << entry.key);
    CHECK(moments::OfException(entry, FakeHash, error));
    CHECK(error.empty());
  }
}
