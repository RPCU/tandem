#pragma once

// A partner's mantis blades (docs/architecture/players.md, "Arm cyberware").
// The item in a puppet's hand runs a graph of its own on a rig of its own,
// and there it keeps the blades folded in the forearms, whatever it is told
// (pair-arms, 2026-12-24). The rig's own reference pose has them out: where
// the graph hands its pose over, the blades' bones take that one.

#include "tandem/rigpose.hpp"

#include <array>
#include <cstddef>
#include <span>
#include <string_view>

namespace tandem::blades {
// The blades' bones of the game's mantis blades rig, the left arm's then the
// right one's: each hangs from another of them or from the wrist's
// suspension, so they are set in local space, and the wrist and the hand
// stay the graph's.
inline constexpr std::size_t kPerArm = 15;
inline constexpr std::array<std::string_view, 2 * kPerArm> kBones{
    "l_blade01_JNT",
    "l_blade02_JNT",
    "l_blade04_JNT",
    "l_blade03_JNT",
    "l_blade05_JNT",
    "l_bladePiston01_JNT",
    "l_bladeHinge01_JNT",
    "l_bladeHinge01_target",
    "l_bladeHinge02_JNT",
    "l_bladeHinge02_target",
    "l_bladeHinge03_JNT",
    "l_bladeLeftRealSkinn01_JNT",
    "l_bladeLeftRealSkinn02_JNT",
    "l_bladeRightRealSkinn01_JNT",
    "l_bladeRightRealSkinn02_JNT",
    "r_blade01_JNT",
    "r_blade02_JNT",
    "r_blade04_JNT",
    "r_blade03_JNT",
    "r_blade05_JNT",
    "r_bladePiston01_JNT",
    "r_bladeHinge01_JNT",
    "r_bladeHinge01_target",
    "r_bladeHinge02_JNT",
    "r_bladeHinge02_target",
    "r_bladeHinge03_JNT",
    "r_bladeLeftRealSkinn01_JNT",
    "r_bladeLeftRealSkinn02_JNT",
    "r_bladeRightRealSkinn01_JNT",
    "r_bladeRightRealSkinn02_JNT",
};

// How far an arm's blade (its fourth joint) is from what it hangs from at
// the wrist, by its bones 01, 02 and 04, local: about 0.4 m when out.
float Reach(const rig::Bone &first, const rig::Bone &second, const rig::Bone &fourth);

// Folded: nearer than 0.7 of what the reference has.
bool Folded(float reach, float out);

// The pose handed over, `bones` as kBones (`out`: the reference's): an arm
// whose blade is folded takes the reference's whole; one already out, by a
// graph that plays it, is left. Returns how many arms were set.
int Unfold(std::span<rig::Bone, 2 * kPerArm> bones, std::span<const rig::Bone, 2 * kPerArm> out);
} // namespace tandem::blades
