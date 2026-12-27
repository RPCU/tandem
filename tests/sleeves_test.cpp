#include "tandem/sleeves.hpp"

#include <doctest/doctest.h>

#include <array>
#include <set>
#include <string>

using namespace tandem;

TEST_CASE("sleeves: one down to the wrist, by its measure") {
  // The game's own, as their files have them: a man's.
  CHECK(sleeves::Covers({.side = 0.53f, .top = 1.63f}, true));        // Coat_01_basic_03
  CHECK(sleeves::Covers({.side = 0.492f, .top = 1.60f}, true));       // the shortest to the wrist
  CHECK_FALSE(sleeves::Covers({.side = 0.458f, .top = 1.59f}, true)); // Coat_04_rich_02
  CHECK_FALSE(sleeves::Covers({.side = 0.474f, .top = 1.63f}, true)); // the widest to the elbow
  CHECK_FALSE(sleeves::Covers({.side = 0.469f, .top = 1.61f}, true)); // half way down
  // A woman's.
  CHECK(sleeves::Covers({.side = 0.476f, .top = 1.61f}, false));       // Coat_01_basic_03
  CHECK(sleeves::Covers({.side = 0.451f, .top = 1.60f}, false));       // the shortest to the wrist
  CHECK_FALSE(sleeves::Covers({.side = 0.416f, .top = 1.59f}, false)); // Coat_04_rich_02
  CHECK_FALSE(sleeves::Covers({.side = 0.439f, .top = 1.56f}, false)); // half way down
  // Neither sleeve: a tank top, cuffs alone, gloves.
  CHECK_FALSE(sleeves::Covers({.side = 0.17f, .top = 1.54f}, true));
  CHECK_FALSE(sleeves::Covers({.side = 0.49f, .top = 1.26f}, true));
  CHECK_FALSE(sleeves::Covers({.side = 0.6f, .top = 1.15f}, false));
}

TEST_CASE("sleeves: a coat with sleeves decides over the shirt under it") {
  using sleeves::Garment;
  const Garment shirt{.side = 0.509f, .top = 1.63f, .inner = true},
      coat{.side = 0.53f, .top = 1.63f}, toTheElbow{.side = 0.458f, .top = 1.59f},
      vest{.side = 0.25f, .top = 1.6f}, gloves{.side = 0.6f, .top = 1.15f};
  CHECK(sleeves::Covered(std::array{shirt}, true));
  CHECK(sleeves::Covered(std::array{shirt, coat}, true));
  CHECK_FALSE(sleeves::Covered(std::array{shirt, toTheElbow}, true));
  CHECK(sleeves::Covered(std::array{vest, shirt}, true));
  CHECK_FALSE(sleeves::Covered(std::array{gloves, vest}, true));
  CHECK_FALSE(sleeves::Covered({}, true));
}

TEST_CASE("sleeves: both forearms, each bone once, drawn small") {
  std::set<std::string> names;
  int left = 0;
  for (const auto &bone : sleeves::kForearms) {
    CHECK(bone.scale > -2.f);
    CHECK(bone.scale < 1.f);
    CHECK(bone.out > 0.f);
    CHECK(bone.out <= 1.f);
    names.insert(std::string(bone.name));
    left += bone.name.starts_with("l_");
  }
  CHECK(names.size() == sleeves::kBones);
  CHECK(left == 14);
  // The body's rig has these too: the sleeves hang on them.
  for (const auto &name : names)
    CHECK(name.find("elbow") == std::string::npos);
  for (const auto &name : names)
    CHECK(names.contains((name[0] == 'l' ? "r" : "l") + name.substr(1)));
}
