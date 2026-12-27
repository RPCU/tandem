#pragma once

// The parts of a body that hang from no other (a garment, a hand, a hair):
// as parts are put on it the engine hangs each from the body's root, from a
// list of 192 on its stack with no check, and one more crashes the game
// (docs/research/engine/appearance.md §13.533). A body with more is handed to
// it a stretch of its parts at a time (engine/partsguard.hpp).

#include <cstddef>
#include <vector>

namespace tandem::loose {
// The engine's list, and the most a stretch has: the parts may change between
// our count and the engine's.
inline constexpr std::size_t kEngineRoom = 192, kStretch = 160;
// Where each stretch of the body's parts ends, the last at their number.
// `loose`: whether each part hangs from no other, in the engine's order. One
// stretch for a body the engine has room for. `most`: how many of them a
// stretch has (a test's is shorter, so that every body goes in several).
std::vector<std::size_t> Stretches(const std::vector<bool> &loose, std::size_t most = kStretch);
} // namespace tandem::loose
