#include "tandem/vehicle.hpp"

#include "tandem/interpolation.hpp"
#include "tandem/pose.hpp"

#include <algorithm>
#include <cmath>

namespace tandem::sync {
namespace {
float Length(const proto::Vec3 &v) { return std::hypot(v.x, v.y, v.z); }

proto::Vec3 Along(const proto::VehicleState &last, std::uint64_t renderUs) {
  const auto ahead = std::min<std::uint64_t>(renderUs > last.timeUs ? renderUs - last.timeUs : 0,
                                             VehicleTrack::kExtrapolateUs);
  const float dt = static_cast<float>(ahead) / 1e6f;
  return {last.position.x + last.velocity.x * dt, last.position.y + last.velocity.y * dt,
          last.position.z + last.velocity.z * dt};
}
float Dot(const proto::Quat &a, const proto::Quat &b) {
  return a.i * b.i + a.j * b.j + a.k * b.k + a.r * b.r;
}
// `q` or its negative, whichever is on `near`'s side (the same rotation).
proto::Quat Near(const proto::Quat &q, const proto::Quat &near) {
  return Dot(q, near) < 0.f ? proto::Quat{-q.i, -q.j, -q.k, -q.r} : q;
}
// Per second, from `from` to `to` over `seconds`, component by component.
proto::Quat Slope(const proto::Quat &from, const proto::Quat &to, float seconds) {
  return {(to.i - from.i) / seconds, (to.j - from.j) / seconds, (to.k - from.k) / seconds,
          (to.r - from.r) / seconds};
}
float Seconds(std::uint64_t fromUs, std::uint64_t toUs) {
  return toUs > fromUs ? static_cast<float>(toUs - fromUs) / 1e6f : 0.f;
}

// The orientation between states i - 1 and i at `t` (0..1): a cubic through
// both (Hermite on the quaternion's components, normalised), each end's
// slope from the state before it to the state after it (Catmull-Rom, by
// their times), so the turning speed runs on through each state. The slerp
// it replaces stepped there: on a curve, over a crest, and at every state
// whose stamp was a little off, the passenger's whole view jerked. Without
// a neighbour (the newest state), that end's slope is the segment's own; a
// neighbour too far or turned too much is none. A segment itself too long
// or turned too much: the slerp.
proto::Quat Turning(const std::deque<proto::VehicleState> &samples, std::size_t i, float t) {
  const auto &a = samples[i - 1];
  const auto &b = samples[i];
  const float span = Seconds(a.timeUs, b.timeUs);
  if (span <= 0.f || span >= VehicleTrack::kCubicSpanS ||
      pose::Angle(a.orientation, b.orientation) > VehicleTrack::kCubicTurnRad)
    return pose::Slerp(a.orientation, b.orientation, t);
  const auto qa = a.orientation;
  const auto qb = Near(b.orientation, qa);
  const auto chord = Slope(qa, qb, span);
  const auto usable = [](const proto::VehicleState &x, const proto::VehicleState &y) {
    const float gap = Seconds(x.timeUs, y.timeUs);
    return gap > 0.f && gap < VehicleTrack::kCubicSpanS &&
           pose::Angle(x.orientation, y.orientation) <= VehicleTrack::kCubicTurnRad;
  };
  auto slopeA = chord, slopeB = chord;
  if (i >= 2 && usable(samples[i - 2], a))
    slopeA =
        Slope(Near(samples[i - 2].orientation, qa), qb, Seconds(samples[i - 2].timeUs, b.timeUs));
  if (i + 1 < samples.size() && usable(b, samples[i + 1]))
    slopeB =
        Slope(qa, Near(samples[i + 1].orientation, qb), Seconds(a.timeUs, samples[i + 1].timeUs));
  const float t2 = t * t, t3 = t2 * t;
  const float h00 = 2 * t3 - 3 * t2 + 1, h10 = t3 - 2 * t2 + t, h01 = -2 * t3 + 3 * t2,
              h11 = t3 - t2;
  const auto axis = [&](float pa, float ma, float pb, float mb) {
    return h00 * pa + h10 * span * ma + h01 * pb + h11 * span * mb;
  };
  return pose::Normalized(
      {axis(qa.i, slopeA.i, qb.i, slopeB.i), axis(qa.j, slopeA.j, qb.j, slopeB.j),
       axis(qa.k, slopeA.k, qb.k, slopeB.k), axis(qa.r, slopeA.r, qb.r, slopeB.r)});
}

proto::Vec3 Scaled(const proto::Vec3 &v, float s) { return {v.x * s, v.y * s, v.z * s}; }
proto::Vec3 Capped(const proto::Vec3 &v, float most) {
  const float length = Length(v);
  return length > most ? Scaled(v, most / length) : v;
}

// How a correction settles: its pace at most, the time it takes, the
// change of its pace a second at most, and what counts as settled.
struct SettleRule {
  float most, seconds, accel, done;
};
constexpr SettleRule kPlaceSettle{VehicleTrack::kBlendSpeed, VehicleTrack::kSettleSeconds,
                                  VehicleTrack::kSettleAccel, 0.001f};
constexpr SettleRule kTurnSettle{VehicleTrack::kTurnSettleRate, VehicleTrack::kSettleSeconds,
                                 VehicleTrack::kTurnSettleAccel, 0.0002f};

// A correction's offset (metres, or a rotation vector in radians) toward
// nothing over `dt`: its velocity steered toward the pace that ends it in
// about `seconds`, no faster than `most` nor than it can stop from in time,
// that velocity changing by `accel` a second at most: a smooth push, no
// step of the copy's speed.
void Settle(proto::Vec3 &offset, proto::Vec3 &velocity, float dt, const SettleRule &rule) {
  if (dt <= 0.f)
    return;
  const float length = Length(offset);
  proto::Vec3 wanted{};
  if (length > 0.f) {
    const float speed =
        std::min({rule.most, length / rule.seconds, 0.7f * std::sqrt(2.f * rule.accel * length)});
    wanted = Scaled(offset, -speed / length);
  }
  const auto change = Capped({wanted.x - velocity.x, wanted.y - velocity.y, wanted.z - velocity.z},
                             rule.accel * dt);
  velocity = {velocity.x + change.x, velocity.y + change.y, velocity.z + change.z};
  offset = {offset.x + velocity.x * dt, offset.y + velocity.y * dt, offset.z + velocity.z * dt};
  if (Length(offset) < rule.done && Length(velocity) < 10.f * rule.done) {
    offset = {};
    velocity = {};
  }
}

// A rotation as its vector (axis times angle, radians, the short way), and
// back.
proto::Vec3 RotationVector(const proto::Quat &qIn) {
  auto q = pose::Normalized(qIn);
  if (q.r < 0.f)
    q = {-q.i, -q.j, -q.k, -q.r};
  const float s = std::sqrt(q.i * q.i + q.j * q.j + q.k * q.k);
  if (s < 1e-7f)
    return {2.f * q.i, 2.f * q.j, 2.f * q.k};
  const float angle = 2.f * std::atan2(s, q.r);
  return Scaled({q.i, q.j, q.k}, angle / s);
}
proto::Quat FromRotationVector(const proto::Vec3 &v) {
  const float angle = Length(v);
  if (angle < 1e-7f)
    return pose::Normalized({v.x / 2.f, v.y / 2.f, v.z / 2.f, 1.f});
  const float s = std::sin(angle / 2.f) / angle;
  return {v.x * s, v.y * s, v.z * s, std::cos(angle / 2.f)};
}
// The turn from `from` to `to` a second over `seconds` (world axes).
proto::Vec3 Spin(const proto::Quat &from, const proto::Quat &to, float seconds) {
  return seconds > 0.f
             ? Scaled(RotationVector(pose::Multiply(to, pose::Conjugate(from))), 1.f / seconds)
             : proto::Vec3{};
}
// `q` turned on by `spin` for `seconds`.
proto::Quat Spun(const proto::Quat &q, const proto::Vec3 &spin, float seconds) {
  return pose::Normalized(pose::Multiply(FromRotationVector(Scaled(spin, seconds)), q));
}

bool Finite(const proto::Vec3 &v) {
  return std::isfinite(v.x) && std::isfinite(v.y) && std::isfinite(v.z);
}

// A state a car can be in: finite, inside any world (Night City is some
// kilometres across).
bool Sane(const proto::VehicleState &state) {
  constexpr float kWorld = 1.0e6f;
  const auto &at = state.position;
  const auto &turn = state.orientation;
  return Finite(at) && Finite(state.velocity) && std::abs(at.x) < kWorld &&
         std::abs(at.y) < kWorld && std::abs(at.z) < kWorld && std::isfinite(turn.i) &&
         std::isfinite(turn.j) && std::isfinite(turn.k) && std::isfinite(turn.r);
}
} // namespace

void VehicleTrack::Push(const proto::VehicleState &state) {
  // What is drawn goes to the engine as it is (a teleport, the kinematic
  // move of a physics body): a state no car can be in never gets there.
  if (!Sane(state))
    return;
  if (m_haveSeq && static_cast<std::int32_t>(state.seq - m_lastSeq) <= 0)
    return; // late or repeated
  m_lastSeq = state.seq;
  m_haveSeq = true;
  if (!m_samples.empty() && state.timeUs <= m_samples.back().timeUs)
    m_samples.clear(); // the driver's clock jumped: start over
  m_samples.push_back(state);
  while (m_samples.size() > kMaxSamples)
    m_samples.pop_front();
}

VehicleView VehicleTrack::At(std::uint64_t renderUs) {
  VehicleView view;
  if (m_samples.empty())
    return view;
  view.valid = true;
  const float dt = m_lastRenderUs && renderUs > m_lastRenderUs
                       ? std::min(static_cast<float>(renderUs - m_lastRenderUs) / 1e6f, 0.25f)
                       : 0.f;
  m_lastRenderUs = renderUs;
  const auto &first = m_samples.front();
  bool done = false;
  proto::Vec3 spin{}; // the drawing's own turning, rad/s (world axes)
  if (renderUs <= first.timeUs) {
    view.position = first.position;
    view.orientation = first.orientation;
    view.velocity = first.velocity;
    done = true;
  }
  for (std::size_t i = 1; i < m_samples.size() && !done; ++i) {
    const auto &b = m_samples[i];
    if (renderUs > b.timeUs)
      continue;
    const auto &a = m_samples[i - 1];
    const float t =
        static_cast<float>(renderUs - a.timeUs) / static_cast<float>(b.timeUs - a.timeUs);
    const float span = static_cast<float>(b.timeUs - a.timeUs) / 1e6f;
    const auto lerp = [t](const proto::Vec3 &x, const proto::Vec3 &y) {
      return proto::Vec3{x.x + (y.x - x.x) * t, x.y + (y.y - x.y) * t, x.z + (y.z - x.z) * t};
    };
    // A cubic through both states with their velocities (Hermite): a car
    // turning or braking follows its curve between states, not the chord.
    // When the velocities disagree with the motion (a teleport, a crash),
    // the chord.
    const proto::Vec3 chord{(b.position.x - a.position.x) / span,
                            (b.position.y - a.position.y) / span,
                            (b.position.z - a.position.z) / span};
    const auto off = [&](const proto::Vec3 &v) {
      return Length({v.x - chord.x, v.y - chord.y, v.z - chord.z});
    };
    const float allowed = 0.5f * Length(chord) + 2.f;
    if (span > 0.f && span < 0.3f && off(a.velocity) < allowed && off(b.velocity) < allowed) {
      const float t2 = t * t, t3 = t2 * t;
      const float h00 = 2 * t3 - 3 * t2 + 1, h10 = t3 - 2 * t2 + t, h01 = -2 * t3 + 3 * t2,
                  h11 = t3 - t2;
      const auto axis = [&](float pa, float va, float pb, float vb) {
        return h00 * pa + h10 * span * va + h01 * pb + h11 * span * vb;
      };
      view.position = {axis(a.position.x, a.velocity.x, b.position.x, b.velocity.x),
                       axis(a.position.y, a.velocity.y, b.position.y, b.velocity.y),
                       axis(a.position.z, a.velocity.z, b.position.z, b.velocity.z)};
      // Its velocity the cubic's own (its derivative), not the states'
      // blended: over a long segment (a hitch of the driver's frames) the
      // two differ by half a metre a second, and a correction carrying the
      // blend on stepped the copy's speed by that (44 m/s2 in one frame,
      // tests/vehicle_drive_test.cpp).
      const float d00 = 6 * t2 - 6 * t, d10 = 3 * t2 - 4 * t + 1, d01 = -6 * t2 + 6 * t,
                  d11 = 3 * t2 - 2 * t;
      const auto rate = [&](float pa, float va, float pb, float vb) {
        return (d00 * pa + d01 * pb) / span + d10 * va + d11 * vb;
      };
      view.velocity =
          m_asBefore ? lerp(a.velocity, b.velocity)
                     : proto::Vec3{rate(a.position.x, a.velocity.x, b.position.x, b.velocity.x),
                                   rate(a.position.y, a.velocity.y, b.position.y, b.velocity.y),
                                   rate(a.position.z, a.velocity.z, b.position.z, b.velocity.z)};
    } else {
      view.position = lerp(a.position, b.position);
      view.velocity = m_asBefore ? lerp(a.velocity, b.velocity) : chord;
    }
    view.orientation =
        m_asBefore ? pose::Slerp(a.orientation, b.orientation, t) : Turning(m_samples, i, t);
    spin = Spin(a.orientation, b.orientation, span);
    done = true;
  }
  const auto &last = m_samples.back();
  if (!done) {
    // Past the newest state: along its velocity for a while, then held;
    // turning on as it turned from the state before (held, as before 0.4.1:
    // its turning stopped at once, then jumped to the next state's).
    const auto ahead = std::min<std::uint64_t>(renderUs - last.timeUs, kExtrapolateUs);
    view.position = Along(last, renderUs);
    view.velocity = renderUs - last.timeUs > kExtrapolateUs ? proto::Vec3{} : last.velocity;
    view.orientation = last.orientation;
    if (!m_asBefore && m_samples.size() >= 2) {
      const auto &before = m_samples[m_samples.size() - 2];
      const float gap = Seconds(before.timeUs, last.timeUs);
      if (gap > 0.f && gap < kCubicSpanS &&
          pose::Angle(before.orientation, last.orientation) <= kCubicTurnRad) {
        const auto turning = Spin(before.orientation, last.orientation, gap);
        view.orientation = Spun(last.orientation, turning, static_cast<float>(ahead) / 1e6f);
        if (renderUs - last.timeUs <= kExtrapolateUs)
          spin = turning;
      }
    }
    view.extrapolated = true;
  }
  // A correction after a guess settles (Settle): the copy neither jumps nor
  // steps its speed, nor its turning.
  if (m_guess && (!view.extrapolated || m_guess->seq != last.seq)) {
    const auto guess = Along(*m_guess, renderUs);
    const proto::Vec3 gap{guess.x + m_offset.x - view.position.x,
                          guess.y + m_offset.y - view.position.y,
                          guess.z + m_offset.z - view.position.z};
    const auto sinceGuess = renderUs > m_guess->timeUs ? renderUs - m_guess->timeUs : 0;
    const bool guessing = sinceGuess <= kExtrapolateUs;
    if (m_asBefore) {
      m_offset = Length(gap) <= kMaxBlendM ? gap : proto::Vec3{};
    } else if (Length(gap) <= kMaxBlendM) {
      // The copy's velocity as it was drawn, kept: what the new states'
      // drawing lacks of it is the correction's own.
      const auto was = guessing ? m_guess->velocity : proto::Vec3{};
      m_offsetVelocity = Capped({was.x + m_offsetVelocity.x - view.velocity.x,
                                 was.y + m_offsetVelocity.y - view.velocity.y,
                                 was.z + m_offsetVelocity.z - view.velocity.z},
                                kBlendSpeed);
      m_offset = gap;
    } else {
      m_offset = {};
      m_offsetVelocity = {};
    }
    if (!m_asBefore) {
      // The same for its orientation: where the guess had turned to, and
      // how fast it turned.
      const auto ahead = std::min<std::uint64_t>(sinceGuess, kExtrapolateUs);
      const auto guessed =
          Spun(m_guess->orientation, m_guessSpin, static_cast<float>(ahead) / 1e6f);
      const auto drawn = pose::Multiply(FromRotationVector(m_turnOffset), guessed);
      const auto turnGap = RotationVector(pose::Multiply(drawn, pose::Conjugate(view.orientation)));
      if (Length(turnGap) <= kCubicTurnRad) {
        const auto was = guessing ? m_guessSpin : proto::Vec3{};
        m_turnOffset = turnGap;
        m_turnRate = Capped({was.x + m_turnRate.x - spin.x, was.y + m_turnRate.y - spin.y,
                             was.z + m_turnRate.z - spin.z},
                            kTurnSettleRate);
      } else {
        m_turnOffset = {};
        m_turnRate = {};
      }
    }
  } else if (m_asBefore) {
    m_offset = Fade(m_offset, dt, Track::kBlendSeconds, kBlendSpeed);
  } else {
    Settle(m_offset, m_offsetVelocity, dt, kPlaceSettle);
    Settle(m_turnOffset, m_turnRate, dt, kTurnSettle);
  }
  if (view.extrapolated) {
    m_guess = last;
    m_guessSpin = spin;
  } else {
    m_guess.reset();
    m_guessSpin = {};
  }
  view.position = {view.position.x + m_offset.x, view.position.y + m_offset.y,
                   view.position.z + m_offset.z};
  if (Length(m_turnOffset) > 0.f)
    view.orientation =
        pose::Normalized(pose::Multiply(FromRotationVector(m_turnOffset), view.orientation));
  return view;
}

std::uint64_t RenderClock::At(std::uint64_t localUs, std::uint64_t targetUs) {
  const double target = static_cast<double>(targetUs);
  if (!m_have || localUs < m_localUs) {
    m_have = true;
    m_localUs = localUs;
    m_renderUs = target;
    return targetUs;
  }
  const double elapsed = static_cast<double>(localUs - m_localUs);
  m_localUs = localUs;
  const double ahead = m_renderUs + elapsed;
  const double error = target - ahead;
  if (std::abs(error) > static_cast<double>(kSnapUs))
    m_renderUs = target;
  else
    m_renderUs = ahead + std::clamp(error, -kSlew * elapsed, kSlew * elapsed);
  return m_renderUs > 0.0 ? static_cast<std::uint64_t>(m_renderUs) : 0;
}

bool MayDrive(const DriveAsk &ask) {
  if (!ask.ownerInSession)
    return false;
  switch (ask.lend) {
  case proto::Lend::Crew:
    return true;
  case proto::Lend::WithOwner:
    return ask.ownerAboard;
  case proto::Lend::Never:
    return false;
  }
  return false;
}
} // namespace tandem::sync
