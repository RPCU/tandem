#include "tandem/blades.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <array>
#include <cmath>
#include <set>
#include <string_view>

using namespace tandem;

namespace {
using Arms = std::array<rig::Bone, 2 * blades::kPerArm>;

rig::Bone At(float x, float y, float z, proto::Quat turn = {0.f, 0.f, 0.f, 1.f}) {
  return {{x, y, z}, turn};
}

// Out: the blade 0.4 m past the wrist; folded: its second joint turned half
// round, the blade back over the forearm.
Arms Out() {
  Arms arms;
  arms.fill(At(0.01f, 0.f, 0.f));
  for (std::size_t arm = 0; arm < 2; ++arm) {
    arms[arm * blades::kPerArm] = At(0.f, 0.05f, 0.f);
    arms[arm * blades::kPerArm + 1] = At(0.f, -0.2f, 0.f);
    arms[arm * blades::kPerArm + 2] = At(0.f, 0.55f, 0.f);
  }
  return arms;
}
Arms In() {
  auto arms = Out();
  for (std::size_t arm = 0; arm < 2; ++arm) {
    arms[arm * blades::kPerArm + 1] = At(0.f, 0.4f, 0.f, {0.f, 0.f, 1.f, 0.f});
    arms[arm * blades::kPerArm + 5] = At(0.3f, 0.f, 0.f);
  }
  return arms;
}
bool Same(const rig::Bone &a, const rig::Bone &b) {
  return a.translation == b.translation && a.rotation == b.rotation;
}
} // namespace

TEST_CASE("a partner's mantis blades: how far the blade is from the wrist") {
  const auto out = Out();
  const auto in = In();
  CHECK(blades::Reach(out[0], out[1], out[2]) == doctest::Approx(0.4f));
  CHECK(blades::Reach(in[0], in[1], in[2]) == doctest::Approx(0.1f));
  CHECK(blades::Folded(0.13f, 0.4f)); // pair-arms, 2026-12-24
  CHECK_FALSE(blades::Folded(0.4f, 0.4f));
  CHECK_FALSE(blades::Folded(NAN, 0.4f));
}

TEST_CASE("a partner's mantis blades: folded they come out, out they are left") {
  const auto out = Out();
  auto pose = In();
  CHECK(blades::Unfold(pose, out) == 2);
  CHECK(std::ranges::equal(pose, out, Same));

  // One arm swung out by the item's own clip: only the other is set.
  pose = In();
  for (std::size_t i = 0; i < blades::kPerArm; ++i)
    pose[i] = out[i];
  pose[3] = At(0.5f, 0.f, 0.f);
  CHECK(blades::Unfold(pose, out) == 1);
  CHECK(pose[3].translation.x == 0.5f);
  CHECK(Same(pose[blades::kPerArm + 1], out[blades::kPerArm + 1]));
  CHECK(blades::Unfold(pose, out) == 0);
}

TEST_CASE("a partner's mantis blades: both arms' bones, each once, in one order") {
  const std::set<std::string_view> all(blades::kBones.begin(), blades::kBones.end());
  CHECK(all.size() == blades::kBones.size());
  for (std::size_t i = 0; i < blades::kPerArm; ++i) {
    CHECK(blades::kBones[i].substr(0, 2) == "l_");
    CHECK(blades::kBones[i + blades::kPerArm].substr(0, 2) == "r_");
    CHECK(blades::kBones[i].substr(2) == blades::kBones[i + blades::kPerArm].substr(2));
  }
}
