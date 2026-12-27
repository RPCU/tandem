#include "tandem/optics.hpp"

#include "tandem/interpolation.hpp"

#include <algorithm>
#include <cmath>
#include <limits>
#include <numbers>

namespace tandem::optics {
namespace {
constexpr auto kOptics = static_cast<std::uint32_t>(proto::RemoteSort::Optics);
constexpr float kDegrees = std::numbers::pi_v<float> / 180.f;
// A look-at this near a ray (m) lies on it.
constexpr float kOnRay = 1.5f;

Why Common(const Ask &ask, float reach) {
  if (!ask.session)
    return Why::NoSession;
  if (!ask.linked)
    return Why::NotLinked;
  if (ask.theyElsewhere)
    return Why::Elsewhere;
  if (ask.ourDown || ask.ourMounted || ask.ourScene || ask.ourRemote)
    return Why::Busy;
  if (ask.theyLook)
    return Why::Chained;
  if (!(ask.distance >= 0.f) || ask.distance > reach)
    return Why::Far;
  return Why::Yes;
}

// How far `point` lies from the ray from `from` along `direction` (a point
// behind it: its distance to `from`). A ray of no direction: infinitely.
float FromRay(const proto::Vec3 &point, const proto::Vec3 &from, const proto::Vec3 &direction) {
  const float length = std::hypot(direction.x, direction.y, direction.z);
  if (!(length > 0.f))
    return std::numeric_limits<float>::infinity();
  const proto::Vec3 d{direction.x / length, direction.y / length, direction.z / length};
  const proto::Vec3 v{point.x - from.x, point.y - from.y, point.z - from.z};
  const float along = std::max(0.f, v.x * d.x + v.y * d.y + v.z * d.z);
  const proto::Vec3 foot{from.x + d.x * along, from.y + d.y * along, from.z + d.z * along};
  return std::hypot(point.x - foot.x, point.y - foot.y, point.z - foot.z);
}
} // namespace

Why MayLook(const Ask &ask) { return Common(ask, kReach); }

Why KeepLooking(const Ask &ask) {
  const auto why = Common(ask, kLeaveReach);
  if (why != Why::Yes)
    return why;
  return ask.silent > kSilentSeconds ? Why::Silent : Why::Yes;
}

const char *KeyOf(Why why) {
  switch (why) {
  case Why::Yes:
    return "Optics-Looking";
  case Why::NoSession:
    return "Optics-Gone";
  case Why::NotLinked:
    return "Optics-NotLinked";
  case Why::Elsewhere:
    return "Optics-Elsewhere";
  case Why::Far:
    return "Optics-Far";
  case Why::Busy:
    return "Optics-Busy";
  case Why::Chained:
    return "Optics-Chained";
  case Why::Silent:
    return "Optics-Silent";
  }
  return "Optics-Gone";
}

bool EyesJump(const proto::Vec3 &from, const proto::Vec3 &to, float seconds) {
  const float dx = to.x - from.x, dy = to.y - from.y, dz = to.z - from.z;
  // The fastest cars do 90 m/s; a seat's camera goes 3 m and more at once.
  return std::sqrt(dx * dx + dy * dy + dz * dz) > 1.f + 100.f * std::clamp(seconds, 0.f, 0.5f);
}

bool Looks(const proto::Activity &activity, proto::PlayerId target) {
  return target != proto::kNoPlayer && TargetOf(activity) == target;
}

proto::PlayerId TargetOf(const proto::Activity &activity) {
  if (activity.kind != proto::ActivityKind::Remote || activity.entry != kOptics ||
      activity.device == 0 || activity.device > proto::kMaxPlayerId ||
      activity.device == activity.player)
    return proto::kNoPlayer;
  return static_cast<proto::PlayerId>(activity.device);
}

std::vector<proto::PlayerId>
WatchersOf(const std::map<proto::PlayerId, proto::Activity> &activities, proto::PlayerId player) {
  std::vector<proto::PlayerId> out;
  for (const auto &[id, activity] : activities)
    if (id != player && Looks(activity, player))
      out.push_back(id);
  return out;
}

bool Shares(std::int32_t watchers, bool privateScene, bool elsewhere) {
  return watchers > 0 && !privateScene && !elsewhere;
}

Turn Turned(Turn turn, bool vertical, float value, bool mouse, float zoom) {
  if (!std::isfinite(value))
    return turn;
  const float scale = (mouse ? kMouseDegrees : kPadDegrees) /
                      std::max(1.f, std::isfinite(zoom) ? std::fabs(zoom) : 1.f);
  // A mouse moved right (a positive value) turns the gaze right: its yaw,
  // counted left, goes down. Up is up.
  if (vertical)
    turn.pitch = std::clamp(turn.pitch + value * scale, -kMaxTurnPitch, kMaxTurnPitch);
  else
    turn.yaw = std::clamp(turn.yaw - value * scale, -kMaxTurnYaw, kMaxTurnYaw);
  return turn;
}

float PitchOf(const proto::Quat &q) {
  return std::asin(std::clamp(2.f * (q.r * q.i + q.j * q.k), -1.f, 1.f));
}

Eye EyeOf(const proto::Vec3 &position, const proto::Quat &view, Turn turn) {
  const float yaw = sync::YawOf(view) + turn.yaw * kDegrees;
  const float pitch = std::clamp(PitchOf(view) + turn.pitch * kDegrees, -kMaxPitch * kDegrees,
                                 kMaxPitch * kDegrees);
  // Yaw about up (Z), then pitch about the turned right (X): no roll. The
  // engine looks along +Y.
  const float cz = std::cos(yaw / 2.f), sz = std::sin(yaw / 2.f);
  const float cx = std::cos(pitch / 2.f), sx = std::sin(pitch / 2.f);
  Eye eye;
  eye.orientation = {cz * sx, sz * sx, sz * cx, cz * cx};
  const proto::Vec3 forward{-std::sin(yaw) * std::cos(pitch), std::cos(yaw) * std::cos(pitch),
                            std::sin(pitch)};
  eye.position = {position.x + forward.x * kEyeAhead, position.y + forward.y * kEyeAhead,
                  position.z + forward.z * kEyeAhead};
  return eye;
}

Follows FollowsOf(bool found, const proto::Vec3 &lookAt, const proto::Vec3 &at,
                  const proto::Vec3 &forward, const proto::Vec3 &own,
                  const proto::Vec3 &ownForward) {
  if (!found)
    return Follows::Nothing;
  const float optics = FromRay(lookAt, at, forward);
  const float ours = FromRay(lookAt, own, ownForward);
  if (optics <= kOnRay && optics <= ours)
    return Follows::Optics;
  if (ours <= kOnRay)
    return Follows::Own;
  return Follows::Neither;
}
} // namespace tandem::optics
