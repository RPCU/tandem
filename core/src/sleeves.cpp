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
} // namespace

const std::array<Bone, kBones> kForearms{{
    {"l_plate_a", 0.5f, 0.1f},
    {"l_plate_b", 0.5f, 0.1f},
    {"l_plate_up_a", 0.6f, 0.7f},
    {"l_plate_up_b", 0.6f, 0.7f},
    {"l_plate_dn_a", 0.6f, 0.7f},
    {"l_plate_dn_b", 0.6f, 0.7f},
    {"l_forearmTwist01_JNT", -0.6f, 1.f},
    {"l_elbow_bend_A_mscl_JNT", -0.6f, 1.f},
    {"l_elbow_bend_B_mscl_JNT", -0.6f, 1.f},
    {"l_forearmTwist02_JNT", 0.1f, 1.f},
    {"l_piston_wrist_aa_JNT", 0.3f, 0.2f},
    {"l_piston_wrist_ab_JNT", 0.3f, 0.2f},
    {"l_piston_wrist_ba_JNT", 0.3f, 0.2f},
    {"l_piston_wrist_bb_JNT", 0.3f, 0.2f},
    {"l_muscle_a", 0.3f, 0.2f},
    {"l_muscle_b", 0.3f, 0.2f},
    {"r_plate_a", 0.5f, 0.1f},
    {"r_plate_b", 0.5f, 0.1f},
    {"r_plate_up_a", 0.6f, 0.7f},
    {"r_plate_up_b", 0.6f, 0.7f},
    {"r_plate_dn_a", 0.6f, 0.7f},
    {"r_plate_dn_b", 0.6f, 0.7f},
    {"r_forearmTwist01_JNT", -0.6f, 1.f},
    {"r_elbow_bend_A_mscl_JNT", -0.6f, 1.f},
    {"r_elbow_bend_B_mscl_JNT", -0.6f, 1.f},
    {"r_forearmTwist02_JNT", 0.1f, 1.f},
    {"r_piston_wrist_aa_JNT", 0.3f, 0.2f},
    {"r_piston_wrist_ab_JNT", 0.3f, 0.2f},
    {"r_piston_wrist_ba_JNT", 0.3f, 0.2f},
    {"r_piston_wrist_bb_JNT", 0.3f, 0.2f},
    {"r_muscle_a", 0.3f, 0.2f},
    {"r_muscle_b", 0.3f, 0.2f},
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
