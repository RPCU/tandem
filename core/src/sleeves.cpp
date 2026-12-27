#include "tandem/sleeves.hpp"

namespace tandem::sleeves {
namespace {
// The bind pose of the player's rigs: the elbow and the wrist to the side; a
// sleeve starts over the elbow, at the shoulder.
constexpr float kElbow = 0.36f, kWrist = 0.466f, kShoulder = 1.35f, kDown = 0.8f;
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

bool Covers(const Garment &garment) {
  return garment.top >= kShoulder && garment.side >= kElbow + kDown * (kWrist - kElbow);
}
} // namespace tandem::sleeves
