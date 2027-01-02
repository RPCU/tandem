#include "tandem/gaze.hpp"

#include "tandem/pose.hpp"

#include <algorithm>
#include <cmath>
#include <numbers>
#include <tuple>
#include <utility>

namespace tandem::gaze {
namespace {
// A view no narrower than this is through no scope (a V's own is 50 and more).
constexpr float kPlainFov = 45.f;
constexpr float kDegrees = std::numbers::pi_v<float> / 180.f;

// Yaw about up (Z), then pitch about the turned right (X): no lean. The engine
// looks along +Y.
proto::Quat Level(float yaw, float pitch) {
  const float cz = std::cos(yaw * kDegrees / 2.f), sz = std::sin(yaw * kDegrees / 2.f);
  const float cx = std::cos(pitch * kDegrees / 2.f), sx = std::sin(pitch * kDegrees / 2.f);
  return {cz * sx, sz * sx, sz * cx, cz * cx};
}

proto::Quat Back(const proto::Quat &q) { return {-q.i, -q.j, -q.k, q.r}; }

// The short way round.
float Wrap(float degrees) { return std::remainder(degrees, 360.f); }

// `part` of the turn `q`, from none.
proto::Quat PartOf(proto::Quat q, float part) {
  if (q.r < 0.f)
    q = {-q.i, -q.j, -q.k, -q.r};
  const float sine = std::sqrt(q.i * q.i + q.j * q.j + q.k * q.k);
  if (sine < 1e-6f)
    return {0.f, 0.f, 0.f, 1.f};
  const float half = std::atan2(sine, q.r) * part;
  const float scale = std::sin(half) / sine;
  return {q.i * scale, q.j * scale, q.k * scale, std::cos(half)};
}

proto::Vec3 Rotated(const proto::Quat &q, const proto::Vec3 &v) {
  const auto p = pose::Multiply(pose::Multiply(q, {v.x, v.y, v.z, 0.f}), Back(q));
  return {p.i, p.j, p.k};
}

// Which way it points: degrees left and up. (Not sync::YawOf, a body's: that is
// where its right points, another way with the head leant.)
std::pair<float, float> AnglesOf(const proto::Vec3 &v) {
  return {std::atan2(-v.x, v.y) / kDegrees, std::atan2(v.z, std::hypot(v.x, v.y)) / kDegrees};
}

float Ease(float t) { return t * t * (3.f - 2.f * t); }
} // namespace

proto::Vec3 Ahead(const proto::Quat &q) {
  return {2.f * (q.i * q.j - q.r * q.k), 1.f - 2.f * (q.i * q.i + q.k * q.k),
          2.f * (q.j * q.k + q.r * q.i)};
}

Tune TuneOf(const Settings &settings) {
  const auto sound = [](float value, float otherwise) {
    return std::isfinite(value) && value > 0.f ? value : otherwise;
  };
  const float zoom = std::clamp(kPlainFov / sound(settings.fov, kPlainFov), 1.f, 10.f);
  const float mouse = sound(settings.mouseScale, 0.01f) / zoom;
  const float pad = sound(settings.padScale, 10.f) / zoom;
  // (Right is a positive count, and turns the yaw, counted left, down.)
  return {.mouseX = -mouse * sound(settings.mouseX, 5.f) * (settings.mouseInvertX ? -1.f : 1.f),
          .mouseY = mouse * sound(settings.mouseY, 5.f) * (settings.mouseInvertY ? -1.f : 1.f),
          .padX = -pad * sound(settings.padX, 10.f) * (settings.padInvertX ? -1.f : 1.f),
          .padY = pad * sound(settings.padY, 10.f) * (settings.padInvertY ? -1.f : 1.f)};
}

bool Allowed(bool inHead, std::int32_t tier) { return tier < 5 && (inHead || tier < 3); }

void Look::Clear() {
  const auto tune = m_tune;
  *this = {};
  m_tune = tune;
}

void Look::Input(bool vertical, bool mouse, float value) {
  if (!std::isfinite(value))
    return;
  if (mouse) {
    (vertical ? m_mousePitch : m_mouseYaw) += value * (vertical ? m_tune.mouseY : m_tune.mouseX);
  } else {
    (vertical ? m_stickY : m_stickX) = std::clamp(value, -1.f, 1.f);
    (vertical ? m_stickYAge : m_stickXAge) = 0.f;
  }
}

void Look::Turn(float yaw, float pitch) {
  m_mouseYaw += yaw;
  m_mousePitch += pitch;
}

void Look::Toward(const proto::Vec3 &from, const proto::Vec3 &to) {
  const proto::Vec3 way{to.x - from.x, to.y - from.y, to.z - from.z};
  if (!(std::hypot(way.x, way.y, way.z) > 0.1f))
    return;
  m_to = way;
  m_toward = true;
  m_towardLeft = kTowardSeconds;
}

proto::Quat Look::Step(const Frame &frame) {
  const float seconds = std::clamp(frame.seconds, 0.f, 0.25f);
  // What came since the last frame.
  float yaw = std::exchange(m_mouseYaw, 0.f), pitch = std::exchange(m_mousePitch, 0.f);
  if (m_stickXAge < kStickSeconds)
    yaw += m_stickX * m_tune.padX * seconds;
  if (m_stickYAge < kStickSeconds)
    pitch += m_stickY * m_tune.padY * seconds;
  m_stickXAge += seconds;
  m_stickYAge += seconds;
  if (!frame.allowed) {
    Clear();
    return frame.view;
  }
  const proto::Quat none{0.f, 0.f, 0.f, 1.f};
  const auto car = frame.rides ? pose::Normalized(frame.car) : none;
  const auto theirs = pose::Multiply(Back(car), pose::Normalized(frame.view));
  const auto [theirYaw, theirPitch] = AnglesOf(Ahead(theirs));
  if (m_mode != Mode::Theirs && frame.rides != m_rides) {
    // In or out of a vehicle: the same way in the world.
    const auto was = pose::Multiply(m_rides ? m_car : none, Level(m_yaw, m_pitch));
    std::tie(m_yaw, m_pitch) = AnglesOf(Rotated(Back(car), Ahead(was)));
    if (m_mode == Mode::Back) {
      m_mode = Mode::Own;
      m_idle = kHoldSeconds;
    }
  }
  m_rides = frame.rides;
  m_car = car;

  const bool turned = yaw != 0.f || pitch != 0.f;
  if (turned)
    m_toward = false;
  if (turned || m_toward || (m_mode == Mode::Back && frame.holds)) {
    if (m_mode == Mode::Theirs) {
      m_yaw = theirYaw;
      m_pitch = theirPitch;
      m_lean = 1.f;
    }
    m_mode = Mode::Own;
    m_idle = 0.f;
  }
  if (m_mode == Mode::Theirs) {
    m_offYaw = m_offPitch = 0.f;
    return frame.view;
  }

  if (m_mode == Mode::Own) {
    m_yaw = Wrap(m_yaw + yaw);
    // (A look that begins past the limit, theirs, is not thrown back to it.)
    m_pitch =
        std::clamp(m_pitch + pitch, std::min(-kMaxPitch, m_pitch), std::max(kMaxPitch, m_pitch));
    if (m_toward) {
      const auto [toYaw, toPitch] = AnglesOf(Rotated(Back(car), m_to));
      const float part = m_towardLeft > seconds ? seconds / m_towardLeft : 1.f;
      m_yaw = Wrap(m_yaw + Wrap(toYaw - m_yaw) * part);
      m_pitch += (std::clamp(toPitch, -kMaxPitch, kMaxPitch) - m_pitch) * part;
      m_towardLeft -= seconds;
      m_toward = m_towardLeft > 0.f;
    }
    m_lean = std::max(0.f, m_lean - seconds / kLevelSeconds);
    m_idle = turned || m_toward || frame.holds ? 0.f : m_idle + seconds;
    if (m_idle >= kHoldSeconds) {
      m_mode = Mode::Back;
      m_back = m_idle - kHoldSeconds;
      m_backYaw = Wrap(m_yaw - theirYaw);
      m_backPitch = m_pitch - theirPitch;
      m_backLean = m_lean;
    }
  } else {
    m_back += seconds;
  }
  if (m_mode == Mode::Back) {
    const float part = Ease(std::min(1.f, m_back / kBackSeconds));
    m_yaw = Wrap(theirYaw + m_backYaw * (1.f - part));
    m_pitch = theirPitch + m_backPitch * (1.f - part);
    m_lean = m_backLean + (1.f - m_backLean) * part;
    if (m_back >= kBackSeconds) {
      m_mode = Mode::Theirs;
      m_offYaw = m_offPitch = 0.f;
      return frame.view;
    }
  }
  m_offYaw = Wrap(m_yaw - theirYaw);
  m_offPitch = m_pitch - theirPitch;
  const auto lean = pose::Multiply(Back(Level(theirYaw, theirPitch)), theirs);
  return pose::Normalized(
      pose::Multiply(car, pose::Multiply(Level(m_yaw, m_pitch), PartOf(lean, m_lean))));
}
} // namespace tandem::gaze
