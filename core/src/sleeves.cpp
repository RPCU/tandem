#include "tandem/sleeves.hpp"

#include <algorithm>

namespace tandem::sleeves {
namespace {
// How far to the side a sleeve goes: every garment of the game's for a V's
// torso read (112 with sleeves, 2026-12-27). A man's to the elbow or just past
// it end at 0.474 m, cuff and all, the shortest to the wrist at 0.489; a
// woman's at 0.446 and 0.451.
constexpr float kLongMan = 0.482f, kLongWoman = 0.4485f;
constexpr float kShoulder = 1.35f; // a sleeve is on from here: no glove or cuff
constexpr float kAnySleeve = 0.3f; // past the shoulder's seam
constexpr float kPlates = 0.7f, kElbowAndTwist = 0.3f;
} // namespace

const std::array<Bone, kBones> kForearms{{
    {"l_plate_a", kPlates},
    {"l_plate_b", kPlates},
    {"l_plate_up_a", kPlates},
    {"l_plate_up_b", kPlates},
    {"l_plate_dn_a", kPlates},
    {"l_plate_dn_b", kPlates},
    {"l_forearmTwist01_JNT", kElbowAndTwist},
    {"l_elbow_bend_A_mscl_JNT", kElbowAndTwist},
    {"l_elbow_bend_B_mscl_JNT", kElbowAndTwist},
    {"r_plate_a", kPlates},
    {"r_plate_b", kPlates},
    {"r_plate_up_a", kPlates},
    {"r_plate_up_b", kPlates},
    {"r_plate_dn_a", kPlates},
    {"r_plate_dn_b", kPlates},
    {"r_forearmTwist01_JNT", kElbowAndTwist},
    {"r_elbow_bend_A_mscl_JNT", kElbowAndTwist},
    {"r_elbow_bend_B_mscl_JNT", kElbowAndTwist},
}};

bool Covers(const Garment &garment, bool male) {
  return garment.top >= kShoulder && garment.side >= (male ? kLongMan : kLongWoman);
}

bool Covered(std::span<const Garment> worn, bool male) {
  const auto sleeved = [](const Garment &garment) {
    return !garment.inner && garment.top >= kShoulder && garment.side >= kAnySleeve;
  };
  const bool coat = std::ranges::any_of(worn, sleeved);
  return std::ranges::any_of(worn, [&](const Garment &garment) {
    return Covers(garment, male) && (!coat || !garment.inner);
  });
}
} // namespace tandem::sleeves
