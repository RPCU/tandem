#include "tandem/blades.hpp"

#include <algorithm>
#include <cmath>

namespace tandem::blades {
namespace {
// v turned by the unit quaternion q.
proto::Vec3 Turned(const proto::Quat &q, const proto::Vec3 &v) {
  const float x = 2.f * (q.j * v.z - q.k * v.y);
  const float y = 2.f * (q.k * v.x - q.i * v.z);
  const float z = 2.f * (q.i * v.y - q.j * v.x);
  return {v.x + q.r * x + q.j * z - q.k * y, v.y + q.r * y + q.k * x - q.i * z,
          v.z + q.r * z + q.i * y - q.j * x};
}

proto::Vec3 Under(const rig::Bone &parent, const proto::Vec3 &point) {
  const auto turned = Turned(parent.rotation, point);
  return {parent.translation.x + turned.x, parent.translation.y + turned.y,
          parent.translation.z + turned.z};
}
} // namespace

float Reach(const rig::Bone &first, const rig::Bone &second, const rig::Bone &fourth) {
  const auto at = Under(first, Under(second, fourth.translation));
  return std::sqrt(at.x * at.x + at.y * at.y + at.z * at.z);
}

bool Folded(float reach, float out) { return std::isfinite(reach) && reach < 0.7f * out; }

int Unfold(std::span<rig::Bone, 2 * kPerArm> bones, std::span<const rig::Bone, 2 * kPerArm> out) {
  int set = 0;
  for (std::size_t arm = 0; arm < 2; ++arm) {
    const auto from = out.subspan(arm * kPerArm, kPerArm);
    const auto to = bones.subspan(arm * kPerArm, kPerArm);
    if (!Folded(Reach(to[0], to[1], to[2]), Reach(from[0], from[1], from[2])))
      continue;
    std::ranges::copy(from, to.begin());
    ++set;
  }
  return set;
}
} // namespace tandem::blades
