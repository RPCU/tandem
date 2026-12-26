#include "tandem/netcode.hpp"

#include "tandem/interpolation.hpp"
#include "tandem/pose.hpp"

#include <algorithm>
#include <cmath>
#include <numbers>
#include <set>

namespace tandem::netcode {
namespace {
constexpr float kTwoPi = 2.f * std::numbers::pi_v<float>;

float Distance(const proto::Vec3 &a, const proto::Vec3 &b) {
  return std::hypot(a.x - b.x, a.y - b.y, a.z - b.z);
}

float Length(const proto::Vec3 &v) { return std::hypot(v.x, v.y, v.z); }

float AngleBetween(float a, float b) {
  float d = std::fmod(std::abs(a - b), kTwoPi);
  return d > std::numbers::pi_v<float> ? kTwoPi - d : d;
}

// A gap a frame shorter than asked still counts: frames come every 16-33 ms
// and do not fall on the interval.
constexpr std::uint64_t kSlackUs = 12'000;
// A V or car this far from where its last state sent puts it now (moving
// on at that velocity) is sent at once, near or far (a teleport, a fast
// travel, regions' places): the receivers would draw it where it no longer
// is until the next state is due.
constexpr float kJumpM = 5.f;

template <class State> bool Jumped(const State &state, const State &last) {
  const float seconds = static_cast<float>(state.timeUs - last.timeUs) / 1e6f;
  const proto::Vec3 expected{last.position.x + last.velocity.x * seconds,
                             last.position.y + last.velocity.y * seconds,
                             last.position.z + last.velocity.z * seconds};
  return Distance(state.position, expected) >= kJumpM;
}
} // namespace

std::uint64_t PoseIntervalUs(float nearest) {
  if (nearest <= 80.f)
    return 0;
  if (nearest <= 200.f)
    return 66'667;
  if (nearest <= 400.f)
    return 200'000;
  return 1'000'000;
}

std::uint64_t StateIntervalUs(float nearest) {
  if (nearest <= 80.f)
    return 0;
  if (nearest <= 200.f)
    return 66'667;
  return 200'000;
}

bool Gate::Due(std::uint64_t nowUs, std::uint64_t intervalUs) {
  if (intervalUs != 0 && m_any && nowUs - m_lastUs + kSlackUs < intervalUs)
    return false;
  m_any = true;
  m_lastUs = nowUs;
  return true;
}

bool IsStill(const proto::PlayerState &state, const proto::PlayerState &last) {
  return Distance(state.position, last.position) < 0.01f && Length(state.velocity) < 0.05f &&
         Length(last.velocity) < 0.05f &&
         AngleBetween(sync::YawOf(state.orientation), sync::YawOf(last.orientation)) < 0.005f &&
         state.stance == last.stance && state.flags == last.flags;
}

bool IsStill(const proto::VehicleState &state, const proto::VehicleState &last) {
  const auto &a = state.orientation, &b = last.orientation;
  const float dot = std::abs(a.i * b.i + a.j * b.j + a.k * b.k + a.r * b.r);
  return Distance(state.position, last.position) < 0.01f && Length(state.velocity) < 0.05f &&
         Length(last.velocity) < 0.05f && dot > 0.99999f;
}

template <class State>
std::vector<State> StillGate<State>::Offer(const State &state, std::uint64_t relevanceUs) {
  std::vector<State> out;
  if (m_last && IsStill(state, *m_last)) {
    // Standing: now and then, so the receiver knows it is there.
    if (state.timeUs - m_last->timeUs < std::max(kStillIntervalUs, relevanceUs)) {
      m_held = state;
      ++m_heldCount;
      return out;
    }
  } else if (m_last && relevanceUs && state.timeUs - m_last->timeUs + kSlackUs < relevanceUs &&
             !Jumped(state, *m_last)) {
    // Far away: fewer states, the motion between them is the receiver's.
    m_held.reset();
    return out;
  } else if (m_held &&
             state.timeUs - m_held->timeUs <= std::max(kStillIntervalUs, relevanceUs) + kSlackUs) {
    // Off again: from where, and when, it last stood. Not after a pause in
    // the offers (our V elsewhere, a loading screen): that one is stale, the
    // receiver would draw V back there for a moment.
    out.push_back(*m_held);
  }
  m_held.reset();
  out.push_back(state);
  m_last = state;
  return out;
}

namespace {
std::array<std::int16_t, 3> Centimetres(const proto::Vec3 &v) {
  const auto one = [](float x) {
    return static_cast<std::int16_t>(std::clamp(std::round(x * 100.f), -32767.f, 32767.f));
  };
  return {one(v.x), one(v.y), one(v.z)};
}

proto::Vec3 Metres(const std::array<std::int16_t, 3> &v) {
  return {v[0] / 100.f, v[1] / 100.f, v[2] / 100.f};
}

std::uint16_t Turn(float yaw) {
  float turn = std::fmod(yaw, kTwoPi);
  if (turn < 0)
    turn += kTwoPi;
  return static_cast<std::uint16_t>(std::lround(turn / kTwoPi * 65536.f) & 0xFFFF);
}

float Yaw(std::uint16_t turn) {
  float yaw = static_cast<float>(turn) / 65536.f * kTwoPi;
  return yaw > std::numbers::pi_v<float> ? yaw - kTwoPi : yaw;
}
} // namespace

proto::PlayerMotion Compact(const proto::PlayerState &state) {
  return {.player = state.player,
          .seq = state.seq,
          .timeUs = state.timeUs,
          .position = state.position,
          .yaw = Turn(sync::YawOf(state.orientation)),
          .velocity = Centimetres(state.velocity),
          .stance = state.stance,
          .flags = state.flags};
}

proto::PlayerState Whole(const proto::PlayerMotion &motion) {
  return {.player = motion.player,
          .seq = motion.seq,
          .timeUs = motion.timeUs,
          .position = motion.position,
          .orientation = sync::FromYaw(Yaw(motion.yaw)),
          .velocity = Metres(motion.velocity),
          .stance = motion.stance,
          .flags = motion.flags};
}

proto::VehicleMotion Compact(const proto::VehicleState &state) {
  proto::VehicleMotion motion{.player = state.player,
                              .seq = state.seq,
                              .timeUs = state.timeUs,
                              .position = state.position,
                              .velocity = Centimetres(state.velocity),
                              .worldRate = state.worldRate};
  pose::PackQuat5(state.orientation, motion.orientation.data());
  return motion;
}

proto::VehicleState Whole(const proto::VehicleMotion &motion) {
  return {.player = motion.player,
          .seq = motion.seq,
          .timeUs = motion.timeUs,
          .position = motion.position,
          .orientation = pose::UnpackQuat5(motion.orientation.data()),
          .velocity = Metres(motion.velocity),
          .worldRate = motion.worldRate};
}

namespace {
// The step back to the state before: its time in 100 µs, its place in mm.
// Nullopt: too far back (over 6.5 s, or 32 m: a teleport) to say so.
struct Back {
  std::uint16_t timeBack{};
  std::array<std::int16_t, 3> offset{};
};
std::optional<Back> StepBack(std::uint64_t timeUs, const proto::Vec3 &position,
                             std::uint64_t beforeUs, const proto::Vec3 &before) {
  if (beforeUs >= timeUs || timeUs - beforeUs >= 65535ull * 100)
    return std::nullopt;
  const proto::Vec3 d{before.x - position.x, before.y - position.y, before.z - position.z};
  constexpr float kMax = 32.767f;
  if (std::abs(d.x) > kMax || std::abs(d.y) > kMax || std::abs(d.z) > kMax)
    return std::nullopt;
  const auto mm = [](float m) { return static_cast<std::int16_t>(std::lround(m * 1000.f)); };
  return Back{.timeBack = static_cast<std::uint16_t>(
                  std::max<std::uint64_t>(1, (timeUs - beforeUs + 50) / 100)),
              .offset = {mm(d.x), mm(d.y), mm(d.z)}};
}

proto::Vec3 Forward(const proto::Vec3 &position, const std::array<std::int16_t, 3> &offset) {
  return {position.x + offset[0] / 1000.f, position.y + offset[1] / 1000.f,
          position.z + offset[2] / 1000.f};
}
} // namespace

proto::PlayerMotion Compact(const proto::PlayerState &state, const proto::PlayerState *before) {
  auto motion = Compact(state);
  if (before)
    if (const auto back = StepBack(state.timeUs, state.position, before->timeUs, before->position))
      motion.before = {.timeBack = back->timeBack,
                       .offset = back->offset,
                       .yaw = Turn(sync::YawOf(before->orientation)),
                       .velocity = Centimetres(before->velocity)};
  return motion;
}

proto::VehicleMotion Compact(const proto::VehicleState &state, const proto::VehicleState *before) {
  auto motion = Compact(state);
  if (before)
    if (const auto back =
            StepBack(state.timeUs, state.position, before->timeUs, before->position)) {
      motion.before = {.timeBack = back->timeBack,
                       .offset = back->offset,
                       .velocity = Centimetres(before->velocity)};
      pose::PackQuat5(before->orientation, motion.before.orientation.data());
    }
  return motion;
}

std::optional<proto::PlayerState> Before(const proto::PlayerMotion &motion) {
  const auto &b = motion.before;
  if (b.timeBack == 0 || motion.timeUs <= b.timeBack * 100ull)
    return std::nullopt;
  auto state = Whole(motion);
  state.seq = motion.seq - 1;
  state.timeUs = motion.timeUs - b.timeBack * 100ull;
  state.position = Forward(motion.position, b.offset);
  state.orientation = sync::FromYaw(Yaw(b.yaw));
  state.velocity = Metres(b.velocity);
  return state;
}

std::optional<proto::VehicleState> Before(const proto::VehicleMotion &motion) {
  const auto &b = motion.before;
  if (b.timeBack == 0 || motion.timeUs <= b.timeBack * 100ull)
    return std::nullopt;
  return proto::VehicleState{.player = motion.player,
                             .seq = motion.seq - 1,
                             .timeUs = motion.timeUs - b.timeBack * 100ull,
                             .position = Forward(motion.position, b.offset),
                             .orientation = pose::UnpackQuat5(b.orientation.data()),
                             .velocity = Metres(b.velocity),
                             .worldRate = motion.worldRate};
}

void FrozenWatch::Said(const proto::VehicleState &state) {
  m_moving = std::hypot(state.velocity.x, state.velocity.y, state.velocity.z) > kMovingMs;
}

bool FrozenWatch::Due(std::uint64_t nowUs, std::uint64_t tickUs) {
  if (!m_moving || tickUs == 0 || nowUs < tickUs + kAfterUs || nowUs >= tickUs + kForUs ||
      nowUs < m_lastUs + kEveryUs)
    return false;
  m_lastUs = nowUs;
  return true;
}

template class StillGate<proto::PlayerState>;
template class StillGate<proto::VehicleState>;

std::optional<proto::NpcMotion> NpcCoder::Encode(const proto::NpcStates &states, bool partial) {
  const auto frame = ++m_frame;
  proto::NpcMotion motion{.seq = states.seq, .timeUs = states.timeUs};
  if (!states.npcs.empty()) {
    proto::Vec3 low = states.npcs.front().position, high = low;
    for (const auto &entry : states.npcs) {
      low = {std::min(low.x, entry.position.x), std::min(low.y, entry.position.y),
             std::min(low.z, entry.position.z)};
      high = {std::max(high.x, entry.position.x), std::max(high.y, entry.position.y),
              std::max(high.z, entry.position.z)};
    }
    constexpr float kRange = 32767.f * kStep;
    if (high.x - low.x > 2 * kRange || high.y - low.y > 2 * kRange || high.z - low.z > 2 * kRange)
      return std::nullopt;
    motion.origin = {std::round((low.x + high.x) / 2), std::round((low.y + high.y) / 2),
                     std::round((low.z + high.z) / 2)};
  }
  std::set<proto::NpcId> listed;
  for (const auto &entry : states.npcs) {
    listed.insert(entry.npc);
    const auto quantize = [&](float value, float origin) {
      return static_cast<std::int16_t>(
          std::clamp(std::round((value - origin) / kStep), -32767.f, 32767.f));
    };
    proto::NpcMove move{
        .npc = entry.npc,
        .offset = {quantize(entry.position.x, motion.origin.x),
                   quantize(entry.position.y, motion.origin.y),
                   quantize(entry.position.z, motion.origin.z)},
        .yaw = Turn(entry.yaw),
        .detected = entry.detected,
        .velocity = Centimetres(entry.velocity),
    };
    const auto read = Dequantize(motion, move);
    const auto it = m_sent.find(entry.npc);
    if (it != m_sent.end()) {
      const auto &sent = it->second;
      // A change of pace is sent too: one that stopped is not carried on.
      const bool changed = Distance(read.position, sent.position) > kMoveM ||
                           AngleBetween(read.yaw, sent.yaw) > kTurnRad ||
                           Distance(read.velocity, sent.velocity) > kSpeedMs ||
                           read.detected != sent.detected;
      if (!changed && frame - sent.frame < kRefreshFrames)
        continue;
    }
    motion.npcs.push_back(move);
    // A newcomer's next refresh falls on a frame of its own: they spread.
    const auto at = it == m_sent.end() ? frame - entry.npc % kRefreshFrames : frame;
    m_sent[entry.npc] = {read.position, read.yaw, read.velocity, read.detected, at};
  }
  // Out of a whole list (not shared, or out of range): new again if it
  // comes back. A partial list says nothing of the others.
  if (!partial)
    std::erase_if(m_sent, [&](const auto &sent) { return !listed.contains(sent.first); });
  return motion;
}

proto::NpcEntry Dequantize(const proto::NpcMotion &motion, const proto::NpcMove &move) {
  return {.npc = move.npc,
          .position = {motion.origin.x + move.offset[0] * NpcCoder::kStep,
                       motion.origin.y + move.offset[1] * NpcCoder::kStep,
                       motion.origin.z + move.offset[2] * NpcCoder::kStep},
          .yaw = Yaw(move.yaw),
          .detected = move.detected,
          .velocity = Metres(move.velocity)};
}

proto::NpcStates Read(const proto::NpcMotion &motion) {
  proto::NpcStates states{.seq = motion.seq, .timeUs = motion.timeUs};
  states.npcs.reserve(motion.npcs.size());
  for (const auto &move : motion.npcs)
    states.npcs.push_back(Dequantize(motion, move));
  return states;
}

namespace {
template <class Message, class List>
std::vector<Message> SplitList(Message message, List Message::*list, std::size_t per) {
  std::vector<Message> out;
  auto &all = message.*list;
  if (all.size() <= per) {
    out.push_back(std::move(message));
    return out;
  }
  for (std::size_t from = 0; from < all.size(); from += per) {
    Message part = message;
    auto &entries = part.*list;
    entries.assign(all.begin() + static_cast<std::ptrdiff_t>(from),
                   all.begin() + static_cast<std::ptrdiff_t>(std::min(all.size(), from + per)));
    out.push_back(std::move(part));
  }
  return out;
}
} // namespace

std::vector<proto::NpcMotion> Split(proto::NpcMotion motion) {
  return SplitList(std::move(motion), &proto::NpcMotion::npcs, kNpcsPerMotion);
}

std::vector<proto::NpcStates> Split(proto::NpcStates states) {
  return SplitList(std::move(states), &proto::NpcStates::npcs, kNpcsPerStates);
}

void NpcVelocities::Fill(proto::NpcStates &states) {
  // Two reads further apart than this say nothing of its pace now; nearer
  // than this, the game's own frame jitter is most of it.
  constexpr std::uint64_t kMaxGapUs = 400'000, kMinGapUs = 8'000;
  // Faster is a teleport (a hand-over, a quest moving it), not a pace.
  constexpr float kMaxSpeed = 40.f;
  for (auto &entry : states.npcs) {
    auto &last = m_last[entry.npc];
    if (entry.velocity == proto::Vec3{} && last.timeUs != 0 && states.timeUs > last.timeUs) {
      const auto gap = states.timeUs - last.timeUs;
      if (gap < kMinGapUs)
        continue; // read twice in a frame: the first stands
      if (gap <= kMaxGapUs) {
        const float seconds = static_cast<float>(gap) / 1e6f;
        const proto::Vec3 v{(entry.position.x - last.position.x) / seconds,
                            (entry.position.y - last.position.y) / seconds,
                            (entry.position.z - last.position.z) / seconds};
        if (Length(v) <= kMaxSpeed)
          entry.velocity = v;
      }
    }
    last = {entry.position, states.timeUs};
  }
}
} // namespace tandem::netcode
