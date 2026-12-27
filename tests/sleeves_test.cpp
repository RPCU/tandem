#include "tandem/sleeves.hpp"

#include <doctest/doctest.h>

#include <set>
#include <string>

using namespace tandem;

TEST_CASE("sleeves: one down to the wrist, by its measure") {
  // The game's own, as their files have them.
  CHECK(sleeves::Covers({.side = 0.53f, .top = 1.63f}));       // Coat_01_basic_03
  CHECK(sleeves::Covers({.side = 0.52f, .top = 1.63f}));       // Jacket_19_basic_04
  CHECK(sleeves::Covers({.side = 0.48f, .top = 1.52f}));       // a suit's sleeves, a mesh apart
  CHECK(sleeves::Covers({.side = 0.45f, .top = 1.61f}));       // FormalShirt_02_basic_03
  CHECK_FALSE(sleeves::Covers({.side = 0.42f, .top = 1.59f})); // Coat_04_rich_02: to the elbow
  CHECK_FALSE(sleeves::Covers({.side = 0.17f, .top = 1.54f})); // a tank top
  CHECK_FALSE(sleeves::Covers({.side = 0.47f, .top = 1.26f})); // cuffs alone
  CHECK_FALSE(sleeves::Covers({.side = 0.6f, .top = 1.15f}));  // gloves
}

TEST_CASE("sleeves: both forearms, each bone once, drawn small and never away") {
  std::set<std::string> names;
  int left = 0;
  for (const auto &bone : sleeves::kForearms) {
    CHECK(bone.scale > 0.f);
    CHECK(bone.scale < 1.f);
    names.insert(std::string(bone.name));
    left += bone.name.starts_with("l_");
  }
  CHECK(names.size() == sleeves::kBones);
  CHECK(left == 9);
  for (const auto &name : names)
    CHECK(names.contains((name[0] == 'l' ? "r" : "l") + name.substr(1)));
}
