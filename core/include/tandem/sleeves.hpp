#pragma once

// A partner's gorilla arms under a long sleeve (docs/architecture/players.md,
// "Arm cyberware"; research appearance.md §13.531). Their forearms are thicker
// than an arm: below the elbow their skin came through a long coat
// (arms-colours, 2026-12-27), and that skin is one piece with the thumb's
// base, so it cannot be left out. The arms have a rig of their own, whose
// bones no garment hangs on: those of the forearm drawn small bring it in
// under the cloth, the elbow's cover and the hand as they are.

#include <array>
#include <cstddef>
#include <span>
#include <string_view>

namespace tandem::sleeves {
struct Bone {
  std::string_view name;
  float scale; // under a sleeve, about the bone itself
  // How far from the forearm's axis it is, of what it was: a plate's bone is at
  // the skin, and what hangs on it alone comes in with it.
  float out;
};
// Leaves of the rig but one, whose pistons are here too, and none the body's rig
// has: a bone of that name is one with the body's, and the sleeve on it goes
// along (the elbow's made every sleeve a waist, 2026-12-27). At these the
// forearm is 17 mm or more inside a man's coat and 12 inside a woman's suit,
// the tightest sleeve looked at, from a hand's breadth below the elbow to the
// cuff, measured on the game's own meshes in their bind pose. Below nought a
// bone's share is turned inward: what hangs on the forearm's own bone, which
// the sleeve is on too, comes in by the others alone.
inline constexpr std::size_t kBones = 28;
extern const std::array<Bone, kBones> kForearms;

// A garment's mesh in its bind pose: how far to the side it goes, and how high;
// `inner`: a shirt, that a coat may be worn over.
struct Garment {
  float side{}; // metres from the middle, the farther side
  float top{};  // metres over the ground
  bool inner{};
};

// Whether a garment is a sleeve down to the wrist: from the shoulder's height
// on, and as far as the game's long ones go. By its measure: the game's own tag
// `LongSleeve` is on a coat that ends at the elbow too.
bool Covers(const Garment &garment, bool male);
// Whether what a body wears covers its forearms. A coat with sleeves of its own
// decides: a shirt's under it may not be drawn, and its measure does not say.
bool Covered(std::span<const Garment> worn, bool male);
} // namespace tandem::sleeves
