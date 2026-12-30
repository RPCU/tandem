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

// The car turned from `a` to `b`: near enough in time, turned little enough,
// and driven there. Put there by its game (Jumped), the way it then faces is
// no turning: read as one (0.5 rad in a gap: 15 rad/s) it spun the copy 136
// degrees past its car, back after 0.4 s.
bool TurnsInto(const proto::VehicleState &a, const proto::VehicleState &b) {
  const float gap = Seconds(a.timeUs, b.timeUs);
  return gap > 0.f && gap < VehicleTrack::kCubicSpanS &&
         pose::Angle(a.orientation, b.orientation) <= VehicleTrack::kCubicTurnRad &&
         !VehicleTrack::Jumped(a, b);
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
  auto slopeA = chord, slopeB = chord;
  if (i >= 2 && TurnsInto(samples[i - 2], a))
    slopeA =
        Slope(Near(samples[i - 2].orientation, qa), qb, Seconds(samples[i - 2].timeUs, b.timeUs));
  if (i + 1 < samples.size() && TurnsInto(b, samples[i + 1]))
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
proto::Vec3 Plus(const proto::Vec3 &a, const proto::Vec3 &b) {
  return {a.x + b.x, a.y + b.y, a.z + b.z};
}
proto::Vec3 Minus(const proto::Vec3 &a, const proto::Vec3 &b) {
  return {a.x - b.x, a.y - b.y, a.z - b.z};
}
float DotV(const proto::Vec3 &a, const proto::Vec3 &b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
proto::Vec3 Capped(const proto::Vec3 &v, float most) {
  const float length = Length(v);
  return length > most ? Scaled(v, most / length) : v;
}

// The pace a correction of `offset` wants (toward nothing): about
// kSettleSeconds' worth, no faster than `most` nor than it can stop from at
// `accel`.
proto::Vec3 Wanted(const proto::Vec3 &offset, float most, float accel) {
  const float length = Length(offset);
  if (length <= 0.f)
    return {};
  const float speed = std::min(
      {most, length / VehicleTrack::kSettleSeconds, 0.7f * std::sqrt(2.f * accel * length)});
  return Scaled(offset, -speed / length);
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
proto::Vec3 Rotate(const proto::Quat &q, const proto::Vec3 &v) {
  const auto p =
      pose::Multiply(pose::Multiply(q, proto::Quat{v.x, v.y, v.z, 0.f}), pose::Conjugate(q));
  return {p.i, p.j, p.k};
}

// Between states a and b at `t` (0..1), `span` seconds apart: a cubic
// through both with their velocities (Hermite), so a car turning or braking
// follows its curve, its velocity the cubic's own; when the velocities
// disagree with the motion (a teleport, a crash, a hitch that froze the
// car while the clock ran), the chord.
// True on the cubic.
bool Between(const proto::VehicleState &a, const proto::VehicleState &b, float t, float span,
             proto::Vec3 &position, proto::Vec3 &velocity, bool blendVelocity) {
  const auto lerp = [t](const proto::Vec3 &x, const proto::Vec3 &y) {
    return proto::Vec3{x.x + (y.x - x.x) * t, x.y + (y.y - x.y) * t, x.z + (y.z - x.z) * t};
  };
  const auto chord = Scaled(Minus(b.position, a.position), 1.f / span);
  const auto off = [&](const proto::Vec3 &v) { return Length(Minus(v, chord)); };
  const float allowed = 0.5f * Length(chord) + 2.f;
  if (span < 0.3f && off(a.velocity) < allowed && off(b.velocity) < allowed) {
    const float t2 = t * t, t3 = t2 * t;
    const float h00 = 2 * t3 - 3 * t2 + 1, h10 = t3 - 2 * t2 + t, h01 = -2 * t3 + 3 * t2,
                h11 = t3 - t2;
    const auto axis = [&](float pa, float va, float pb, float vb) {
      return h00 * pa + h10 * span * va + h01 * pb + h11 * span * vb;
    };
    position = {axis(a.position.x, a.velocity.x, b.position.x, b.velocity.x),
                axis(a.position.y, a.velocity.y, b.position.y, b.velocity.y),
                axis(a.position.z, a.velocity.z, b.position.z, b.velocity.z)};
    // Its velocity the cubic's own (its derivative), not the states'
    // blended: over a long segment the two differ by half a metre a second.
    const float d00 = 6 * t2 - 6 * t, d10 = 3 * t2 - 4 * t + 1, d01 = -6 * t2 + 6 * t,
                d11 = 3 * t2 - 2 * t;
    const auto rate = [&](float pa, float va, float pb, float vb) {
      return (d00 * pa + d01 * pb) / span + d10 * va + d11 * vb;
    };
    velocity = blendVelocity
                   ? lerp(a.velocity, b.velocity)
                   : proto::Vec3{rate(a.position.x, a.velocity.x, b.position.x, b.velocity.x),
                                 rate(a.position.y, a.velocity.y, b.position.y, b.velocity.y),
                                 rate(a.position.z, a.velocity.z, b.position.z, b.velocity.z)};
    return true;
  }
  position = lerp(a.position, b.position);
  velocity = blendVelocity ? lerp(a.velocity, b.velocity) : chord;
  return false;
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
  constexpr float kFastest = 1000.f; // m/s: no car's, nor any shot's
  return Finite(at) && Finite(state.velocity) && Length(state.velocity) < kFastest &&
         std::abs(at.x) < kWorld && std::abs(at.y) < kWorld && std::abs(at.z) < kWorld &&
         std::isfinite(turn.i) && std::isfinite(turn.j) && std::isfinite(turn.k) &&
         std::isfinite(turn.r);
}

// The turning a state carries on with: from the state before it, when near
// enough and turned little enough (else none).
proto::Vec3 TurningOf(const std::deque<proto::VehicleState> &samples) {
  if (samples.size() < 2)
    return {};
  const auto &before = samples[samples.size() - 2];
  const auto &last = samples.back();
  if (!TurnsInto(before, last))
    return {};
  return Spin(before.orientation, last.orientation, Seconds(before.timeUs, last.timeUs));
}

// One lies on its side or its roof against the other (the angle between
// their up axes), whatever way each heads.
bool TurnedOver(const proto::Quat &a, const proto::Quat &b) {
  const proto::Vec3 up{0.f, 0.f, 1.f};
  return DotV(Rotate(a, up), Rotate(b, up)) < std::cos(VehicleTrack::kTurnSnapRad);
}

constexpr std::uint64_t kSpinProbeUs = 1'000; // the reference's turning, read over this
constexpr float kTurningSpeed = 0.5f;         // m/s: slower, a car's path no longer turns with it
} // namespace

VehicleTrack::Pushed VehicleTrack::Push(const proto::VehicleState &state) {
  Pushed pushed;
  // What is drawn goes to the engine as it is (a teleport, the kinematic
  // move of a physics body): a state no car can be in never gets there.
  if (!Sane(state))
    return pushed;
  if (m_haveSeq && state.seq == m_lastSeq && !m_samples.empty() &&
      state.timeUs == m_samples.back().timeUs) {
    // Said again: its driver's game is frozen (kFrozenAccel).
    if (!m_frozen && !m_seatChanged) {
      m_frozen = pushed.frozen = true;
      m_knownFromUs = DrawnUpTo();
    }
    return pushed;
  }
  if (m_haveSeq && static_cast<std::int32_t>(state.seq - m_lastSeq) <= 0)
    return pushed; // late or repeated
  m_lastSeq = state.seq;
  m_haveSeq = true;
  if (!m_samples.empty() && state.timeUs <= m_samples.back().timeUs) {
    // The driver's clock jumped: start over.
    pushed = {.restart = Restart::ClockBack,
              .gapS = -Seconds(state.timeUs, m_samples.back().timeUs),
              .apartM = Length(Minus(state.position, m_samples.back().position))};
    m_samples.clear();
    m_frozen = m_resumed = m_onLine = false;
  }
  // The driver stopped sending: a state later than its newest one's guess
  // lasts (carried on, then eased down to a stand, ReferenceAt), and not
  // where that guess holds the car, starts a new stream, drawn from where it
  // is (a car parked and driven elsewhere, a ride after a walk), not joined
  // to the last one. A car heard again where it stood (a long frame of its
  // driver's at a wall) goes on: the copy keeps settling, never put. "Where":
  // off by less than a speed too small to owe (kOwedMs) covers in a usual
  // gap, whatever the gap (a car parked 20 s and moved 8 m is elsewhere).
  // Nor is one heard again soon (kHeardAgainS) no farther than a car gets to
  // in that time (Reached): a frozen game's car stands behind where the
  // guess ran on, one whose states were lost braked, turned or drove on
  // unheard. It is eased, never put: a new stream put it 2.7 m off in a
  // frame where 0.4.0 faded it over, 6 m off where both did (84 losses and
  // 84 freezes on recorded drives; tests/vehicle_test.cpp has their
  // shapes). Turned over meanwhile (TurnedOver, not a corner taken: set upright
  // by its game), or its driver out of it (SeatChanged: another car's
  // states), it is put.
  // A late last state of the car it left, where that one would be by then,
  // is still that one's: the next car's comes after it.
  const bool oldCars = m_anotherCar && !m_samples.empty() &&
                       Length(Minus(state.position, ReferenceAt(state.timeUs).position)) < kOldCarM;
  const bool anotherCar = m_anotherCar && !oldCars;
  if (!m_asBefore && !m_samples.empty() &&
      (anotherCar || Seconds(m_samples.back().timeUs, state.timeUs) > GuessLastsS())) {
    const auto guess = ReferenceAt(state.timeUs);
    const float apart = Length(Minus(state.position, guess.position));
    const float gapS = Seconds(m_samples.back().timeUs, state.timeUs);
    // Later than kHeardAgainS (a game frozen for seconds), only near its
    // guess, as 0.4.0 faded it whatever the silence.
    // Known frozen, it never was silent, and its car stood: near the guess
    // that ran on, and near where it froze (put elsewhere by a loading
    // screen or a fast travel, it is not). A second's way of room: the first
    // states back may be lost.
    const auto &last = m_samples.back();
    const float speed = std::max(Length(last.velocity), Length(state.velocity));
    const bool near = m_frozen
                          ? apart < kFrozenSnapM && Length(Minus(state.position, last.position)) <=
                                                        speed * 1.f + kFrozenNearM
                      : gapS <= kHeardAgainS ? apart < kSnapM && Reached(last, state)
                                             : apart < kMaxBlendM;
    const bool line = !m_frozen && !near && OnItsWay(last, state, guess.position);
    const bool same =
        (near || line) && !m_seatChanged && !TurnedOver(state.orientation, guess.orientation);
    if (anotherCar || (apart > kOwedMs * m_gapS && !same)) {
      pushed = {.restart = Restart::NewStream, .gapS = gapS, .apartM = apart};
      m_samples.clear();
      m_haveDrawn = false;
      m_frozen = m_resumed = m_onLine = false; // no car to wait for any more
    } else if (line && same) {
      m_onLine = true;
      m_onLineUs = state.timeUs;
    }
  }
  m_resumed = m_resumed || m_frozen;
  m_seatChanged = m_frozen = false;
  // (Not for ever: the same car after all, its owner's word changed.)
  m_anotherCar = oldCars && ++m_oldStates < kMostOldStates;
  m_heldUs = 0;
  if (!m_samples.empty()) {
    // The usual gap between states, a long one (a hitch, a loss) aside.
    const float gap = Seconds(m_samples.back().timeUs, state.timeUs);
    if (gap < 0.2f)
      m_gapS += 0.2f * (std::clamp(gap, 0.016f, 0.1f) - m_gapS);
  }
  m_samples.push_back(state);
  while (m_samples.size() > kMaxSamples)
    m_samples.pop_front();
  return pushed;
}

bool VehicleTrack::Reached(const proto::VehicleState &from, const proto::VehicleState &to) {
  const float gapS = Seconds(from.timeUs, to.timeUs);
  const float speed = std::max(Length(from.velocity), Length(to.velocity));
  return Length(Minus(to.position, from.position)) <=
         (speed + kReachAccel * gapS / 2.f) * gapS + kReachM;
}

bool VehicleTrack::OnItsWay(const proto::VehicleState &from, const proto::VehicleState &to,
                            const proto::Vec3 &guess) {
  const float was = Length(from.velocity), now = Length(to.velocity);
  if (Seconds(from.timeUs, to.timeUs) > kLineS || was < kLineMs || now < kLineMs ||
      DotV(from.velocity, to.velocity) < kLineTurn * was * now || !Reached(from, to))
    return false;
  const auto off = Minus(to.position, guess);
  const auto way = Scaled(to.velocity, 1.f / now);
  const float along = DotV(off, way);
  return Length(off) < kLineM && Length(Minus(off, Scaled(way, along))) < kLineSideM;
}

void VehicleTrack::SeatChanged() {
  m_seatChanged = true;
  m_frozen = false;
  m_knownFromUs = DrawnUpTo();
}

std::uint64_t VehicleTrack::DrawnUpTo() const {
  return std::max(m_lastRenderUs - std::min(m_heldUs, m_lastRenderUs),
                  m_samples.empty() ? 0 : m_samples.back().timeUs);
}

float VehicleTrack::StepOf(float sinceS, float stepS) {
  return stepS >= 0.f && std::isfinite(stepS) ? stepS : std::min(sinceS, kMaxFrameS);
}

float VehicleTrack::ToldS() const {
  return std::max(kCarryGaps * m_gapS, Seconds(m_samples.back().timeUs, m_knownFromUs));
}

float VehicleTrack::CarryS() const {
  const float lost = std::max(kCarryGaps * m_gapS, kLostCarryS);
  return m_frozen || m_seatChanged ? std::min(ToldS(), lost) : lost;
}

// At `speed` for `carryS`, then slowing.
VehicleTrack::Glide VehicleTrack::On(float speed, float carryS, float ease, float aheadS) {
  if (aheadS <= carryS)
    return {.way = speed * aheadS, .speed = speed};
  const float easing = aheadS - carryS, stop = speed / ease;
  if (easing >= stop)
    return {.way = speed * carryS + speed * stop / 2.f, .speed = 0.f};
  return {.way = speed * carryS + speed * easing - 0.5f * ease * easing * easing,
          .speed = speed - ease * easing};
}

VehicleTrack::Glide VehicleTrack::GlideOn(float speed, float aheadS) const {
  const float lost = std::max(kCarryGaps * m_gapS, kLostCarryS);
  if (!m_frozen && !m_seatChanged)
    return On(speed, lost, kEaseAccel, aheadS);
  const float until = ToldS();
  if (aheadS <= until)
    return On(speed, lost, kEaseAccel, aheadS);
  // Told late (the first repeats lost, over a second of silence): it was
  // easing down by then, and goes on from there, never up to speed again.
  const auto then = On(speed, lost, kEaseAccel, until);
  auto now = On(then.speed, 0.f, EaseAccel(), aheadS - until);
  now.way += then.way;
  now.braking = m_frozen && now.speed > 0.f;
  return now;
}

float VehicleTrack::GuessLastsS() const {
  if (m_samples.empty())
    return 0.f;
  return kCarryGaps * m_gapS + Length(m_samples.back().velocity) / kEaseAccel;
}

bool VehicleTrack::Jumped(const proto::VehicleState &a, const proto::VehicleState &b) {
  // Faster than both states' speeds by more than the cubic allows them to
  // be off the chord (Between): a teleport, a quest's placing. Slower (a
  // frozen driver's car, a wall) is motion. Over one capped engine step at
  // least: a state's stamp (its frame's start, read by us) and its world
  // (the engine's steps, kMaxFrameS at most) disagree by up to one step,
  // most around a stall of the driver's game (a 66 ms step between stamps
  // 20 ms apart: 52 m/s at 16, put 4.25 m back on a passenger, ride 72).
  // So skewed, the chord is at most twice the speed: never a jump.
  if (Seconds(a.timeUs, b.timeUs) <= 0.f)
    return false;
  const float span = std::max(Seconds(a.timeUs, b.timeUs), kMaxFrameS);
  const float chord = Length(Minus(b.position, a.position)) / span;
  const float allowed = 0.5f * chord + 2.f;
  return chord - Length(a.velocity) > allowed && chord - Length(b.velocity) > allowed;
}

VehicleTrack::Reference VehicleTrack::ReferenceAt(std::uint64_t renderUs) const {
  Reference ref;
  if (m_samples.empty())
    return ref;
  const auto &first = m_samples.front();
  if (renderUs <= first.timeUs) {
    // Before the stream's first state: on its path into it (a new stream's
    // car drawn arriving at its speed, standing if it stands).
    ref.position = Plus(first.position, Scaled(first.velocity, -Seconds(renderUs, first.timeUs)));
    ref.velocity = first.velocity;
    ref.statesVelocity = first.velocity;
    ref.orientation = first.orientation;
    return ref;
  }
  for (std::size_t i = 1; i < m_samples.size(); ++i) {
    const auto &b = m_samples[i];
    if (renderUs > b.timeUs)
      continue;
    const auto &a = m_samples[i - 1];
    const float span = Seconds(a.timeUs, b.timeUs);
    const float t =
        static_cast<float>(renderUs - a.timeUs) / static_cast<float>(b.timeUs - a.timeUs);
    ref.statesVelocity = Plus(a.velocity, Scaled(Minus(b.velocity, a.velocity), t));
    ref.change = Length(Minus(b.velocity, a.velocity));
    ref.accel = ref.change / span;
    if (Jumped(a, b)) {
      // Not flown across: on from `a` as its state says until `b`'s moment
      // (At then puts the copy there).
      ref.onChord = true;
      ref.position = Plus(a.position, Scaled(a.velocity, t * span));
      ref.velocity = a.velocity;
      ref.statesVelocity = a.velocity;
      ref.orientation = a.orientation;
      return ref;
    }
    ref.onChord = !Between(a, b, t, span, ref.position, ref.velocity, false);
    ref.orientation = Turning(m_samples, i, t);
    return ref;
  }
  // Past the newest state: on at its speed for a usual gap's while, then
  // easing down until it stands; its path turning with it, as it turned.
  const auto &last = m_samples.back();
  ref.extrapolated = true;
  ref.fromSeq = last.seq;
  const float ahead = Seconds(last.timeUs + m_heldUs, renderUs);
  const float s0 = Length(last.velocity);
  if (m_samples.size() >= 2) {
    // What its velocity did since the state before (a wall: a stop).
    const auto &before = m_samples[m_samples.size() - 2];
    ref.change = Length(Minus(last.velocity, before.velocity));
    ref.accel = ref.change / Seconds(before.timeUs, last.timeUs);
  }
  const auto glide = GlideOn(s0, ahead);
  const float travelled = glide.way, speed = glide.speed;
  if (glide.braking)
    ref.accel = std::max(ref.accel, kFrozenAccel); // the copy brakes as hard
  const auto spin = TurningOf(m_samples);
  const bool turnsAlong = s0 > kTurningSpeed;
  ref.orientation =
      Spun(last.orientation, spin, turnsAlong ? travelled / s0 : std::min(ahead, CarryS()));
  ref.position = last.position;
  if (turnsAlong) {
    const auto unit = Scaled(last.velocity, 1.f / s0);
    const int pieces = std::clamp(static_cast<int>(travelled / 0.5f) + 1, 1, 64);
    const float piece = travelled / static_cast<float>(pieces);
    for (int k = 0; k < pieces; ++k) {
      const auto turned =
          FromRotationVector(Scaled(spin, (static_cast<float>(k) + 0.5f) * piece / s0));
      ref.position = Plus(ref.position, Scaled(Rotate(turned, unit), piece));
    }
    ref.velocity = Scaled(Rotate(FromRotationVector(Scaled(spin, travelled / s0)), unit), speed);
    ref.accel = std::max(ref.accel, speed * speed * Length(spin) / s0); // and its turn
  } else {
    ref.position = Plus(ref.position, Scaled(last.velocity, std::min(ahead, CarryS())));
    ref.velocity = ahead < CarryS() ? last.velocity : proto::Vec3{};
  }
  ref.statesVelocity = ref.velocity;
  return ref;
}

float VehicleTrack::WorldRateAt(std::uint64_t renderUs) const {
  std::uint8_t rate = 0;
  for (std::size_t i = 0; i < m_samples.size(); ++i) {
    const bool next = i + 1 < m_samples.size();
    if (next && m_samples[i + 1].timeUs < renderUs)
      continue;
    rate = m_samples[i].worldRate;
    if (next && m_samples[i].timeUs < renderUs)
      rate = std::max(rate, m_samples[i + 1].worldRate);
    break;
  }
  return proto::UnpackRate(rate);
}

VehicleView VehicleTrack::At(std::uint64_t renderUs, float stepS) {
  if (m_asBefore)
    return AtBefore(renderUs);
  VehicleView view;
  m_trace = {.renderUs = renderUs};
  if (m_samples.empty())
    return view;
  m_trace.newestUs = m_samples.back().timeUs;
  for (const auto &sample : m_samples)
    m_trace.ahead += sample.timeUs > renderUs;
  float dt = m_haveDrawn && renderUs > m_lastRenderUs ? Seconds(m_lastRenderUs, renderUs) : 0.f;
  // Our own world stood still (its step far under the time that went by) and
  // nothing was heard meanwhile: the driver's stood too (a player's pause
  // menu stops every game, and each resumes some frames apart). That time
  // is none for the copy: on from where it was, at its speed.
  if (const float step = StepOf(dt, stepS);
      m_samples.back().timeUs < renderUs && dt - step > kStoodS) {
    m_heldUs += static_cast<std::uint64_t>((dt - step) * 1e6f);
    dt = step;
  }
  const auto ref = ReferenceAt(renderUs);
  m_trace.branch = renderUs <= m_samples.front().timeUs ? Branch::First
                   : !ref.extrapolated          ? (ref.onChord ? Branch::Chord : Branch::Cubic)
                   : Length(ref.velocity) > 0.f ? Branch::Along
                                                : Branch::Held;
  const auto spin = Spin(ref.orientation, ReferenceAt(renderUs + kSpinProbeUs).orientation,
                         static_cast<float>(kSpinProbeUs) / 1e6f);
  // Put on the reference: the first frame, after a long one not drawn,
  // before the stream's first state (nothing to follow yet), or as the
  // moment passes a state the car jumped to (Jumped: a jump looks like one;
  // only a freeze is eased).
  // Each state checked once, as the moment reaches it or as it comes if it
  // comes late (a jump heard after its moment is put there too).
  bool jumped = false;
  // (Past it: at its very moment the reference is still the one before it.)
  for (std::size_t i = 1; i < m_samples.size() && m_samples[i].timeUs < renderUs; ++i) {
    const auto &b = m_samples[i];
    if (m_haveChecked && static_cast<std::int32_t>(b.seq - m_checkedSeq) <= 0)
      continue;
    jumped = jumped || Jumped(m_samples[i - 1], b);
    m_checkedSeq = b.seq;
    m_haveChecked = true;
  }
  jumped = jumped && m_haveDrawn;
  // After a long frame its car is where it was, or near: from there, not put
  // (our game stood, the driver's played again before ours).
  if (m_haveDrawn && dt > kResetS && !jumped &&
      Length(Minus(ref.position, m_drawnPosition)) < kMaxBlendM &&
      !TurnedOver(ref.orientation, m_drawnOrientation))
    dt = StepOf(dt, stepS);
  if (!m_haveDrawn || dt > kResetS || renderUs <= m_samples.front().timeUs || jumped) {
    m_owedAccel = 0.f;
    m_trace.put = !m_haveDrawn                           ? Put::First
                  : dt > kResetS                         ? Put::Long
                  : renderUs <= m_samples.front().timeUs ? Put::BeforeFirst
                                                         : Put::Jump;
    m_trace.putM = m_lastRenderUs != 0 ? Length(Minus(ref.position, m_drawnPosition)) : 0.f;
    m_owed = {};
    m_drawnPosition = ref.position;
    m_drawnVelocity = ref.statesVelocity;
    m_drawnOrientation = ref.orientation;
    m_drawnSpin = spin;
    m_haveDrawn = true;
  } else if (dt > 0.f) {
    // What the states' velocities show (a car braking, turning, stopping at
    // a wall) the copy does as they show it; the rest of the reference's
    // change, and the pace that brings the copy back onto it (from where it
    // was off the last frame's), at kCorrectAccel at most. From one guess
    // to the next, or between a guess and the states, the change the states
    // show is taken at once if it is an impact's, else at its pace.
    const bool sameKind = ref.extrapolated == m_reference.extrapolated &&
                          (!ref.extrapolated || ref.fromSeq == m_reference.fromSeq);
    // Leaving a guess, the change is the states' since the state it came
    // from, over every state heard since: late states arrive together, and
    // the pair that held a wall's stop (6.4 m/s to 0) may never be the
    // reference's own (the copy ran on 3.2 m into the wall at 8 m/s2).
    float change = ref.change, accel = ref.accel;
    if (!sameKind && m_reference.extrapolated) {
      for (const auto &from : m_samples) {
        if (from.seq != m_reference.fromSeq)
          continue;
        const auto &newest = m_samples.back();
        const float since = Length(Minus(ref.statesVelocity, from.velocity));
        const float spanS = Seconds(from.timeUs, std::min(renderUs, newest.timeUs));
        if (since > change && spanS > 0.f) {
          change = since;
          accel = std::max(accel, since / spanS);
        }
        break;
      }
    }
    // Pairs the moment passed with no frame of ours in them: their change of
    // speed too was shown. A frame of ours as long as a pair stepped over the
    // one a slow motion ended in (0.5 to 17 m/s within 34 ms): taken for a
    // correction, the copy fell 6.75 m behind its car (2026-12-26).
    float passed = 0.f;
    if (!m_reference.extrapolated)
      for (std::size_t i = 1; i < m_samples.size() && m_samples[i - 1].timeUs < renderUs; ++i) {
        const auto &a = m_samples[i - 1], &b = m_samples[i];
        if (b.timeUs > m_lastRenderUs && !Jumped(a, b))
          passed =
              std::max(passed, Length(Minus(b.velocity, a.velocity)) / Seconds(a.timeUs, b.timeUs));
      }
    const bool impact = !sameKind && accel > kImpactAccel;
    // The frame's step as the engine timed it (the rider's world moves by
    // it on a normal frame): the motion drawn and the speed's change both
    // over it, so the bounds hold as the rider sees them.
    const float moved = StepOf(dt, stepS);
    // The pace the states show; what they showed and the bound held back
    // (m_owed) at the pace they showed it, after their pair has passed (a
    // stop within one gap: 485 m/s2 for one frame, the rest dropped to
    // kCorrectAccel, 3.8 m into the wall and back over 2 s).
    const float pace = std::max({sameKind ? std::max(ref.accel, m_reference.accel) : accel,
                                 sameKind ? m_owedAccel : 0.f, passed});
    const float shown = impact ? change : pace * moved;
    {
      // What the bound held back is owed, taken in the frames after at the
      // same pace while the reference stays of one kind (a wall's stop
      // between two states: 14 m/s in one frame, the bound 4 m/s a frame;
      // dropped, the copy took the rest at kCorrectAccel and went 3.5 m
      // through the wall). A change no state showed (a frozen driver's
      // chord) is owed back as the reference returns: none is taken. A
      // frame our world moved less than (a hitch of ours) owes nothing: what
      // it held back goes to the correction, at kCorrectAccel; so does a
      // rest under kOwedMs (the cubic's own pace past the states' mean: paid
      // in a lump on top of the correction, the weave's copy passed 1.25 g).
      const auto owed =
          Plus(Minus(ref.velocity, m_reference.velocity), sameKind ? m_owed : proto::Vec3{});
      const auto at = Capped(owed, shown);
      const auto rest = Minus(owed, at);
      m_owed = dt - moved > 0.002f || Length(rest) < kOwedMs ? proto::Vec3{} : rest;
      m_owedAccel = Length(m_owed) > 0.f ? (impact ? accel : pace) : 0.f;
      const float correct = m_resumed ? kFrozenAccel : kCorrectAccel;
      auto wanted = Wanted(Minus(m_drawnPosition, m_reference.position), kCorrectSpeed, correct);
      // Never backwards while the car moves (a stopped one: slowly).
      const float speed = Length(ref.velocity);
      if (speed > 1e-6f) {
        const auto unit = Scaled(ref.velocity, 1.f / speed);
        const float along = DotV(wanted, unit), most = std::max(0.8f * speed, 0.5f - speed);
        if (along < -most)
          wanted = Minus(wanted, Scaled(unit, along + most));
      }
      const auto from = Plus(m_drawnVelocity, at);
      const auto velocity =
          Plus(from, Capped(Minus(Plus(ref.velocity, wanted), from), correct * moved));
      auto position = Plus(m_drawnPosition, Scaled(Plus(m_drawnVelocity, velocity), moved / 2.f));
      const float off = Length(Minus(position, ref.position));
      if (off < 0.3f && !ref.extrapolated)
        m_resumed = false; // back on its car
      if (off < kMaxBlendM && renderUs > m_onLineUs)
        m_onLine = false;
      // Its car turned off the line the copy follows it on: through what
      // stands in the corner, or put there. Put.
      const auto aside = Minus(position, ref.position);
      const bool offLine =
          m_onLine && speed > 1e-6f &&
          Length(Minus(aside, Scaled(ref.velocity, DotV(aside, ref.velocity) / (speed * speed)))) >
              kLineSideM;
      if (offLine || off > (m_frozen || m_resumed ? kFrozenSnapM : m_onLine ? kLineM : kSnapM)) {
        m_onLine = false;
        m_trace.put = Put::Snap;
        m_trace.putM = off;
        position = ref.position;
        m_drawnVelocity = ref.statesVelocity;
      } else if (off < 0.001f && Length(Minus(velocity, ref.velocity)) < 0.01f) {
        position = ref.position;
        m_drawnVelocity = ref.velocity;
      } else {
        m_drawnVelocity = velocity;
      }
      m_drawnPosition = position;
      // Never more than the copy's velocity is off the reference's.
      const float apart = Length(Minus(m_drawnVelocity, ref.velocity)), owing = Length(m_owed);
      if (owing > apart)
        m_owed = Scaled(m_owed, apart / owing);
    }
    {
      const auto at = Capped(Minus(spin, m_referenceSpin), kTurnPerAccel * shown);
      const auto turnOff = RotationVector(
          pose::Multiply(m_drawnOrientation, pose::Conjugate(m_reference.orientation)));
      // (A corner taken unheard, a quarter turn off: faster at first.)
      const auto wanted =
          Wanted(turnOff, std::max(kTurnSettleRate, Length(turnOff)), kTurnSettleAccel);
      const auto from = Plus(m_drawnSpin, at);
      const auto rate =
          Plus(from, Capped(Minus(Plus(spin, wanted), from), kTurnSettleAccel * moved));
      auto orientation = Spun(m_drawnOrientation, Scaled(Plus(m_drawnSpin, rate), 0.5f), moved);
      const float off = pose::Angle(orientation, ref.orientation);
      if (TurnedOver(orientation, ref.orientation) || off > kTurnMostRad ||
          (off < 0.0002f && Length(Minus(rate, spin)) < 0.002f)) {
        orientation = ref.orientation;
        m_drawnSpin = spin;
      } else {
        m_drawnSpin = rate;
      }
      m_drawnOrientation = orientation;
    }
  }
  m_lastRenderUs = renderUs;
  m_reference = ref;
  m_referenceSpin = spin;
  view.valid = true;
  view.position = m_drawnPosition;
  view.velocity = m_drawnVelocity;
  view.orientation = m_drawnOrientation;
  view.extrapolated = ref.extrapolated;
  view.worldRate = WorldRateAt(renderUs);
  m_trace.offsetM = Length(Minus(m_drawnPosition, ref.position));
  return view;
}

// As before 0.4.1 (SetAsBefore): the orientation slerped, on at full speed
// 500 ms past the newest state then held, a correction after a guess faded
// (Fade), a bigger one than kMaxBlendM a snap.
VehicleView VehicleTrack::AtBefore(std::uint64_t renderUs) {
  VehicleView view;
  m_trace = {.renderUs = renderUs};
  if (m_samples.empty())
    return view;
  m_trace.newestUs = m_samples.back().timeUs;
  for (const auto &sample : m_samples)
    m_trace.ahead += sample.timeUs > renderUs;
  view.valid = true;
  const float dt = m_lastRenderUs && renderUs > m_lastRenderUs
                       ? std::min(static_cast<float>(renderUs - m_lastRenderUs) / 1e6f, 0.25f)
                       : 0.f;
  m_lastRenderUs = renderUs;
  const auto &first = m_samples.front();
  bool done = false;
  if (renderUs <= first.timeUs) {
    view.position = first.position;
    view.orientation = first.orientation;
    view.velocity = first.velocity;
    m_trace.branch = Branch::First;
    done = true;
  }
  for (std::size_t i = 1; i < m_samples.size() && !done; ++i) {
    const auto &b = m_samples[i];
    if (renderUs > b.timeUs)
      continue;
    const auto &a = m_samples[i - 1];
    const float t =
        static_cast<float>(renderUs - a.timeUs) / static_cast<float>(b.timeUs - a.timeUs);
    m_trace.branch =
        Between(a, b, t, Seconds(a.timeUs, b.timeUs), view.position, view.velocity, true)
            ? Branch::Cubic
            : Branch::Chord;
    view.orientation = pose::Slerp(a.orientation, b.orientation, t);
    done = true;
  }
  const auto &last = m_samples.back();
  if (!done) {
    view.position = Along(last, renderUs);
    const bool held = renderUs - last.timeUs > kExtrapolateUs;
    view.velocity = held ? proto::Vec3{} : last.velocity;
    view.orientation = last.orientation;
    view.extrapolated = true;
    m_trace.branch = held ? Branch::Held : Branch::Along;
  }
  if (m_guess && (!view.extrapolated || m_guess->seq != last.seq)) {
    const auto guess = Along(*m_guess, renderUs);
    const proto::Vec3 gap{guess.x + m_offset.x - view.position.x,
                          guess.y + m_offset.y - view.position.y,
                          guess.z + m_offset.z - view.position.z};
    m_offset = Length(gap) <= kMaxBlendM ? gap : proto::Vec3{};
  } else {
    m_offset = Fade(m_offset, dt, Track::kBlendSeconds, kBlendSpeed);
  }
  if (view.extrapolated)
    m_guess = last;
  else
    m_guess.reset();
  view.position = Plus(view.position, m_offset);
  m_trace.offsetM = Length(m_offset);
  return view;
}

std::uint64_t RenderClock::At(std::uint64_t localUs, std::uint64_t targetUs) {
  const double target = static_cast<double>(targetUs);
  m_snappedUs = 0;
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
  if (std::abs(error) > static_cast<double>(kSnapUs)) {
    m_snappedUs = static_cast<std::int64_t>(error);
    m_renderUs = target;
  } else
    m_renderUs = ahead + std::clamp(error, -kSlew * elapsed, kSlew * elapsed);
  return m_renderUs > 0.0 ? static_cast<std::uint64_t>(m_renderUs) : 0;
}

VehicleTrack::Pushed RemoteCar::Push(const proto::VehicleState &state,
                                     std::uint64_t arrivalHostUs) {
  const auto pushed = m_car.Push(state);
  m_pace.Push({.seq = state.seq, .timeUs = state.timeUs, .position = state.position},
              arrivalHostUs);
  return pushed;
}

RemoteCar::Drawn RemoteCar::Draw(std::uint64_t localUs, std::uint64_t hostNowUs,
                                 std::uint64_t bodyDelayUs, float stepS, bool smooth) {
  Drawn drawn;
  m_pace.FloorDelay(bodyDelayUs);
  m_pace.At(hostNowUs);
  drawn.delayUs = m_pace.DelayUs();
  drawn.targetDelayUs = m_pace.TargetDelayUs();
  drawn.targetUs = hostNowUs > drawn.delayUs ? hostNowUs - drawn.delayUs : 0;
  // The moment smoothed: a step of the clock estimate or of the delay is
  // spread over frames, not a jolt of the car (and of a passenger's camera).
  drawn.view =
      smooth ? m_car.Draw(localUs, drawn.targetUs, stepS) : m_car.At(drawn.targetUs, stepS);
  return drawn;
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
