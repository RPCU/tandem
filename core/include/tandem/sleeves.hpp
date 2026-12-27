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
};
// Each a leaf of the rig: nothing hangs from it. At these the forearm is 14 mm
// or more inside a coat's sleeve where it was 8 mm, measured on the game's own
// meshes in their bind pose, and nothing past the wrist moves.
inline constexpr std::size_t kBones = 18;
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
