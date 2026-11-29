// Our saves now (core/include/tandem/progress.hpp; System.reds asks them):
// when saving is locked, what a session left, why a save cannot be made.

#include "tandem/progress.hpp"

#include <doctest/doctest.h>

#include <string_view>
#include <vector>

using namespace tandem;

TEST_CASE("saving: locked for the pilot, our V down, a guest in a session, our world not back, the "
          "host's difficulty") {
  // savingLocked(pilot, leftDown, down, inGame, you, host, cleaning, followsHost)
  CHECK_FALSE(progress::SavingLocked(false, false, false, false, 0, false, false, false));
  CHECK(progress::SavingLocked(true, false, false, false, 0, false, false, false));
  CHECK(progress::SavingLocked(false, true, false, false, 0, false, false, false));
  CHECK(progress::SavingLocked(false, false, true, false, 0, false, false, false));
  CHECK(progress::SavingLocked(false, false, false, true, 2, false, false, false));
  CHECK_FALSE(progress::SavingLocked(false, false, false, true, 1, true, false, false)); // the host
  CHECK_FALSE(progress::SavingLocked(false, false, false, true, 0, false, false, false));
  CHECK(progress::SavingLocked(false, false, false, false, 0, false, true, false));
  CHECK(progress::SavingLocked(false, false, false, false, 0, false, false, true));
}

TEST_CASE("saving: what a session left adds its bits to the story's") {
  using namespace progress;
  CHECK(LeftOver(0, false, 0, 0, 0, 0, 0, false, false, false, false) == 0);
  CHECK(LeftOver(kLeftStory | kLeftHolds, false, 0, 0, 0, 0, 0, false, false, false, false) ==
        (kLeftStory | kLeftHolds));
  CHECK(LeftOver(0, true, 0, 0, 0, 0, 0, false, false, false, false) == kLeftDifficulty);
  CHECK(LeftOver(0, false, 1, 0, 0, 0, 0, false, false, false, false) == kLeftBodies);
  CHECK(LeftOver(0, false, 0, 1, 0, 0, 0, false, false, false, false) == kLeftBodies);
  CHECK(LeftOver(0, false, 0, 0, 3, 0, 0, false, false, false, false) == kLeftBodies);
  CHECK(LeftOver(0, false, 0, 0, 0, 2, 0, false, false, false, false) == kLeftLevels);
  CHECK(LeftOver(0, false, 0, 0, 0, 0, 1, false, false, false, false) == kLeftLevels);
  CHECK(LeftOver(0, false, 0, 0, 0, 0, 0, true, false, false, false) == kLeftWorld);
  CHECK(LeftOver(0, false, 0, 0, 0, 0, 0, false, true, false, false) == kLeftWorld);
  CHECK(LeftOver(0, false, 0, 0, 0, 0, 0, false, false, true, false) == kLeftDown);
  CHECK(LeftOver(0, false, 0, 0, 0, 0, 0, false, false, false, true) == kLeftDown);
  CHECK(LeftOver(kLeftStory, true, 1, 1, 1, 1, 1, true, true, true, true) ==
        (kLeftStory | kLeftDifficulty | kLeftBodies | kLeftLevels | kLeftWorld | kLeftDown));
}

TEST_CASE(
    "saving: why a save cannot be made: our world, our V down, the pilot, then the game's locks") {
  using V = std::vector<std::string_view>;
  const V none{};
  CHECK(progress::SaveBlocker(false, false, false, false, none) == progress::Blocker::None);
  CHECK(progress::SaveBlocker(true, true, true, true, none) == progress::Blocker::Dirty);
  CHECK(progress::SaveBlocker(false, true, false, true, none) == progress::Blocker::Down);
  CHECK(progress::SaveBlocker(false, false, true, false, none) == progress::Blocker::Down);
  CHECK(progress::SaveBlocker(false, false, false, true, none) == progress::Blocker::Other);
  // Ours (Script) and none are not counted.
  CHECK(progress::SaveBlocker(false, false, false, false, V{"Script", "Nothing"}) ==
        progress::Blocker::None);
  CHECK(progress::SaveBlocker(false, false, false, false, V{"Scene"}) == progress::Blocker::Scene);
  CHECK(progress::SaveBlocker(false, false, false, false, V{"Quest"}) == progress::Blocker::Scene);
  CHECK(progress::SaveBlocker(false, false, false, false, V{"Tier"}) == progress::Blocker::Scene);
  CHECK(progress::SaveBlocker(false, false, false, false, V{"Boundary"}) ==
        progress::Blocker::Other);
  // A scene's wins over another's; combat over both.
  CHECK(progress::SaveBlocker(false, false, false, false, V{"Boundary", "Scene"}) ==
        progress::Blocker::Scene);
  CHECK(progress::SaveBlocker(false, false, false, false, V{"Scene", "Boundary"}) ==
        progress::Blocker::Scene);
  CHECK(progress::SaveBlocker(false, false, false, false, V{"Scene", "Combat"}) ==
        progress::Blocker::Combat);
}
