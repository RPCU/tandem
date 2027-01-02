#include "tandem/pose.hpp"

#include <algorithm>
#include <cmath>

namespace tandem::pose {
// Generated from docs/research/data/skeletons-2.50.txt (the male rig; the female
// rig has the same 71 bones and parents).
const std::array<std::string_view, kBones> kBoneNames = {
    "Root",
    "Trajectory",
    "Hips",
    "reference_joint",
    "Spine",
    "LeftUpLeg",
    "RightUpLeg",
    "Spine1",
    "LeftLeg",
    "RightLeg",
    "Spine2",
    "LeftFoot",
    "RightFoot",
    "Spine3",
    "LeftShoulder",
    "RightShoulder",
    "Neck",
    "LeftArm",
    "RightArm",
    "Neck1",
    "LeftForeArm",
    "RightForeArm",
    "Head",
    "LeftHand",
    "RightHand",
    "WeaponLeft",
    "WeaponRight",
    "LeftHeel",
    "RightHeel",
    "LeftEye",
    "RightEye",
    "LeftInHandThumb",
    "LeftInHandIndex",
    "LeftInHandMiddle",
    "LeftInHandRing",
    "LeftInHandPinky",
    "RightInHandThumb",
    "RightInHandIndex",
    "RightInHandMiddle",
    "RightInHandRing",
    "RightInHandPinky",
    "LeftToeBase",
    "RightToeBase",
    "LeftHandThumb1",
    "LeftHandIndex1",
    "LeftHandMiddle1",
    "LeftHandRing1",
    "LeftHandPinky1",
    "RightHandThumb1",
    "RightHandIndex1",
    "RightHandMiddle1",
    "RightHandRing1",
    "RightHandPinky1",
    "LeftHandThumb2",
    "LeftHandIndex2",
    "LeftHandMiddle2",
    "LeftHandRing2",
    "LeftHandPinky2",
    "RightHandThumb2",
    "RightHandIndex2",
    "RightHandMiddle2",
    "RightHandRing2",
    "RightHandPinky2",
    "LeftHandIndex3",
    "LeftHandMiddle3",
    "LeftHandRing3",
    "LeftHandPinky3",
    "RightHandIndex3",
    "RightHandMiddle3",
    "RightHandRing3",
    "RightHandPinky3",
};

const std::array<std::int8_t, kBones> kParents = {
    -1, 0,  0,  0,  2,  2,  2,  4,  5,  6,  7,  8,  9,  10, 13, 13, 13, 14, 15, 16, 17, 18, 19, 20,
    21, 23, 24, 11, 12, 22, 22, 23, 23, 23, 23, 23, 24, 24, 24, 24, 24, 27, 28, 31, 32, 33, 34, 35,
    36, 37, 38, 39, 40, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52, 54, 55, 56, 57, 59, 60, 61, 62,
};

namespace {
constexpr float kInvSqrt2 = 0.70710678118654752f;
constexpr int kQuatBits = 15;
constexpr std::uint32_t kQuatMax = (1u << kQuatBits) - 1;

proto::Vec3 Rotate(const proto::Quat &q, const proto::Vec3 &v) {
  const proto::Quat p{v.x, v.y, v.z, 0.f};
  const auto r = Multiply(Multiply(q, p), Conjugate(q));
  return {r.i, r.j, r.k};
}

std::int16_t ToFixed(float value) {
  const float scaled = std::round(value * proto::kPoseHipsScale);
  return static_cast<std::int16_t>(std::clamp(scaled, -32767.f, 32767.f));
}
} // namespace

int BoneIndex(std::string_view name) {
  for (std::size_t i = 0; i < kBones; ++i)
    if (kBoneNames[i] == name)
      return static_cast<int>(i);
  return -1;
}

proto::Quat Normalized(const proto::Quat &q) {
  const float length = std::sqrt(q.i * q.i + q.j * q.j + q.k * q.k + q.r * q.r);
  if (!(length > 1e-6f) || !std::isfinite(length))
    return {};
  return {q.i / length, q.j / length, q.k / length, q.r / length};
}

proto::Quat Multiply(const proto::Quat &a, const proto::Quat &b) {
  return {
      a.r * b.i + a.i * b.r + a.j * b.k - a.k * b.j, a.r * b.j - a.i * b.k + a.j * b.r + a.k * b.i,
      a.r * b.k + a.i * b.j - a.j * b.i + a.k * b.r, a.r * b.r - a.i * b.i - a.j * b.j - a.k * b.k};
}

proto::Quat Conjugate(const proto::Quat &q) { return {-q.i, -q.j, -q.k, q.r}; }

proto::Quat Slerp(const proto::Quat &a, const proto::Quat &bIn, float t) {
  auto b = bIn;
  float d = a.i * b.i + a.j * b.j + a.k * b.k + a.r * b.r;
  if (d < 0.f) {
    b = {-b.i, -b.j, -b.k, -b.r};
    d = -d;
  }
  float wa = 1.f - t, wb = t;
  if (d < 0.9995f) {
    const float theta = std::acos(std::min(d, 1.f));
    const float s = std::sin(theta);
    wa = std::sin((1.f - t) * theta) / s;
    wb = std::sin(t * theta) / s;
  }
  return Normalized(
      {wa * a.i + wb * b.i, wa * a.j + wb * b.j, wa * a.k + wb * b.k, wa * a.r + wb * b.r});
}

// The codec's transcendentals (Angle, TurnOf, Turned) in double, rounded
// once to float: libm's float functions differ in their last bit between
// versions and CPUs (glibc 2.39's acosf and atan2f against 2.41's correctly
// rounded ones), which put a bone on the other side of a threshold or a
// step, and a golden trace replayed on another machine sent other bytes.
// The double's own error never reaches a float's last bit but on a value
// within 2^-29 of a rounding boundary.
float Angle(const proto::Quat &a, const proto::Quat &b) {
  const float d = std::abs(a.i * b.i + a.j * b.j + a.k * b.k + a.r * b.r);
  return static_cast<float>(2.0 * std::acos(static_cast<double>(std::min(d, 1.f))));
}

Pose FromModel(std::span<const proto::Quat, kBones> model, proto::Vec3 hipsPosition,
               float referenceHipsHeight) {
  Pose pose;
  for (std::size_t bone = 0; bone < kBones; ++bone) {
    const int parent = kParents[bone];
    const auto q = Normalized(model[bone]);
    pose.local[bone] =
        parent < 0 ? q : Normalized(Multiply(Conjugate(Normalized(model[parent])), q));
  }
  // The hips hang from Root: their position in Root's frame.
  const auto root = Normalized(model[kRoot]);
  auto hips = Rotate(Conjugate(root), hipsPosition);
  const float scale = referenceHipsHeight > 0.1f ? 1.f / referenceHipsHeight : 1.f;
  pose.hips = {hips.x * scale, hips.y * scale, hips.z * scale};
  return pose;
}

std::array<proto::Quat, kBones> ToModel(const Pose &pose) {
  std::array<proto::Quat, kBones> model{};
  for (std::size_t bone = 0; bone < kBones; ++bone) {
    const int parent = kParents[bone];
    model[bone] =
        parent < 0 ? pose.local[bone] : Normalized(Multiply(model[parent], pose.local[bone]));
  }
  return model;
}

void PackQuat(const proto::Quat &qIn, std::uint8_t *out) {
  auto q = Normalized(qIn);
  const float c[4] = {q.i, q.j, q.k, q.r};
  int largest = 0;
  for (int i = 1; i < 4; ++i)
    if (std::abs(c[i]) > std::abs(c[largest]))
      largest = i;
  // q and -q are the same rotation: make the dropped component positive.
  const float sign = c[largest] < 0.f ? -1.f : 1.f;
  std::uint64_t bits = static_cast<std::uint64_t>(largest);
  int shift = 2;
  for (int i = 0; i < 4; ++i) {
    if (i == largest)
      continue;
    // [-1/sqrt2, 1/sqrt2] -> [0, kQuatMax]
    const float unit = std::clamp((c[i] * sign / kInvSqrt2 + 1.f) * 0.5f, 0.f, 1.f);
    bits |= static_cast<std::uint64_t>(std::lround(unit * kQuatMax)) << shift;
    shift += kQuatBits;
  }
  for (std::size_t byte = 0; byte < proto::kPoseRotationBytes; ++byte)
    out[byte] = static_cast<std::uint8_t>(bits >> (8 * byte));
}

proto::Quat UnpackQuat(const std::uint8_t *in) {
  std::uint64_t bits = 0;
  for (std::size_t byte = 0; byte < proto::kPoseRotationBytes; ++byte)
    bits |= static_cast<std::uint64_t>(in[byte]) << (8 * byte);
  const int largest = static_cast<int>(bits & 3);
  float c[4]{};
  float sum = 0.f;
  int shift = 2;
  for (int i = 0; i < 4; ++i) {
    if (i == largest)
      continue;
    const auto value = static_cast<float>((bits >> shift) & kQuatMax) / kQuatMax;
    c[i] = (value * 2.f - 1.f) * kInvSqrt2;
    sum += c[i] * c[i];
    shift += kQuatBits;
  }
  c[largest] = std::sqrt(std::max(0.f, 1.f - sum));
  return Normalized({c[0], c[1], c[2], c[3]});
}

void PackQuat5(const proto::Quat &qIn, std::uint8_t *out) {
  auto q = Normalized(qIn);
  const float c[4] = {q.i, q.j, q.k, q.r};
  int largest = 0;
  for (int i = 1; i < 4; ++i)
    if (std::abs(c[i]) > std::abs(c[largest]))
      largest = i;
  const float sign = c[largest] < 0.f ? -1.f : 1.f;
  constexpr int kBits[3] = {13, 13, 12};
  std::uint64_t bits = static_cast<std::uint64_t>(largest);
  int shift = 2, n = 0;
  for (int i = 0; i < 4; ++i) {
    if (i == largest)
      continue;
    const auto max = (1u << kBits[n]) - 1;
    const float unit = std::clamp((c[i] * sign / kInvSqrt2 + 1.f) * 0.5f, 0.f, 1.f);
    bits |= static_cast<std::uint64_t>(std::lround(unit * static_cast<float>(max))) << shift;
    shift += kBits[n++];
  }
  for (std::size_t byte = 0; byte < proto::kPoseFrameRotationBytes; ++byte)
    out[byte] = static_cast<std::uint8_t>(bits >> (8 * byte));
}

proto::Quat UnpackQuat5(const std::uint8_t *in) {
  std::uint64_t bits = 0;
  for (std::size_t byte = 0; byte < proto::kPoseFrameRotationBytes; ++byte)
    bits |= static_cast<std::uint64_t>(in[byte]) << (8 * byte);
  constexpr int kBits[3] = {13, 13, 12};
  const int largest = static_cast<int>(bits & 3);
  float c[4]{};
  float sum = 0.f;
  int shift = 2, n = 0;
  for (int i = 0; i < 4; ++i) {
    if (i == largest)
      continue;
    const auto max = (1u << kBits[n]) - 1;
    const auto value = static_cast<float>((bits >> shift) & max) / static_cast<float>(max);
    c[i] = (value * 2.f - 1.f) * kInvSqrt2;
    sum += c[i] * c[i];
    shift += kBits[n++];
  }
  c[largest] = std::sqrt(std::max(0.f, 1.f - sum));
  return Normalized({c[0], c[1], c[2], c[3]});
}

// A small turn from `from` to `to` as a rotation vector, in kPoseTurnStep
// steps; false when it does not fit a byte each way.
bool TurnOf(const proto::Quat &from, const proto::Quat &to, std::int8_t *out) {
  auto d = Multiply(Conjugate(from), to);
  if (d.r < 0.f)
    d = {-d.i, -d.j, -d.k, -d.r};
  const float s = std::sqrt(d.i * d.i + d.j * d.j + d.k * d.k);
  const float scale =
      s < 1e-7f
          ? 2.f
          : static_cast<float>(2.0 * std::atan2(static_cast<double>(s), static_cast<double>(d.r)) /
                               static_cast<double>(s));
  const float v[3] = {d.i * scale, d.j * scale, d.k * scale};
  for (int axis = 0; axis < 3; ++axis) {
    const float steps = std::round(v[axis] / proto::kPoseTurnStep);
    if (std::abs(steps) > 127.f)
      return false;
    out[axis] = static_cast<std::int8_t>(steps);
  }
  return true;
}

proto::Quat Turned(const proto::Quat &from, const std::int8_t *turn) {
  const float v[3] = {turn[0] * proto::kPoseTurnStep, turn[1] * proto::kPoseTurnStep,
                      turn[2] * proto::kPoseTurnStep};
  const float angle = std::sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]);
  if (angle < 1e-9f)
    return from;
  const double half = static_cast<double>(angle / 2.f);
  const float s = static_cast<float>(std::sin(half) / static_cast<double>(angle));
  const float c = static_cast<float>(std::cos(half));
  return Normalized(Multiply(from, {v[0] * s, v[1] * s, v[2] * s, c}));
}

namespace {
void SetCode(proto::PoseFrame &frame, std::size_t slot, std::uint8_t code) {
  frame.codes[slot / 4] |= static_cast<std::uint8_t>(code << (2 * (slot % 4)));
}

// A turn whose three steps each fit 5 signed bits: two bytes, x at bit 0.
bool NudgeOf(const std::int8_t *turn, std::uint8_t *out) {
  for (int axis = 0; axis < 3; ++axis)
    if (turn[axis] < -proto::kPoseNudgeSteps || turn[axis] >= proto::kPoseNudgeSteps)
      return false;
  const auto bits =
      static_cast<std::uint16_t>((turn[0] & 31) | (turn[1] & 31) << 5 | (turn[2] & 31) << 10);
  out[0] = static_cast<std::uint8_t>(bits);
  out[1] = static_cast<std::uint8_t>(bits >> 8);
  return true;
}

void NudgeTurn(const std::uint8_t *in, std::int8_t *turn) {
  const auto bits = static_cast<std::uint16_t>(in[0] | in[1] << 8);
  for (int axis = 0; axis < 3; ++axis) {
    const int steps = (bits >> (5 * axis)) & 31;
    turn[axis] = static_cast<std::int8_t>(steps >= 16 ? steps - 32 : steps);
  }
}
} // namespace

proto::PoseFrame PoseEncoder::Encode(const proto::PoseState &pose) {
  proto::PoseFrame frame{.player = pose.player, .seq = pose.seq, .hips = pose.hips};
  const bool key = !m_haveKey || m_sinceKey + 1 >= m_everyFrames || pose.timeUs < m_keyUs ||
                   pose.timeUs - m_keyUs >= std::min(m_everyUs, kMaxKeyUs);
  frame.key = key ? pose.seq : m_keySeq;
  // A key says its time whole; the frames after it its low 32 bits.
  frame.timeUs = key ? pose.timeUs : pose.timeUs & proto::kPoseTimeMask;
  frame.rotations.reserve(proto::kPoseBones * proto::kPoseFrameRotationBytes);
  std::uint8_t packed[proto::kPoseFrameRotationBytes];
  std::int8_t turn[3];
  for (std::size_t slot = 0; slot < proto::kPoseBones; ++slot) {
    const auto q = UnpackQuat(pose.rotations.data() + slot * proto::kPoseRotationBytes);
    if (!key && Angle(q, m_key[slot]) <= m_threshold)
      continue; // kBoneKept
    if (!key && TurnOf(m_key[slot], q, turn)) {
      if (NudgeOf(turn, packed)) {
        SetCode(frame, slot, proto::kBoneNudge);
        frame.rotations.insert(frame.rotations.end(), packed, packed + proto::kPoseNudgeBytes);
        continue;
      }
      SetCode(frame, slot, proto::kBoneTurn);
      frame.rotations.insert(frame.rotations.end(), reinterpret_cast<std::uint8_t *>(turn),
                             reinterpret_cast<std::uint8_t *>(turn) + proto::kPoseTurnBytes);
      continue;
    }
    PackQuat5(q, packed);
    if (key)
      m_key[slot] = UnpackQuat5(packed); // what the receiver will have
    SetCode(frame, slot, proto::kBoneWhole);
    frame.rotations.insert(frame.rotations.end(), packed, packed + sizeof packed);
  }
  ++m_frames;
  if (key) {
    m_haveKey = true;
    m_keySeq = pose.seq;
    m_keyUs = pose.timeUs;
    m_sinceKey = 0;
    ++m_keys;
  } else {
    ++m_sinceKey;
  }
  return frame;
}

std::optional<proto::PoseState> PoseDecoder::Decode(const proto::PoseFrame &frame) {
  const Key *base = nullptr;
  const bool key = frame.key == frame.seq;
  if (!key) {
    // Its own key, else the newest we have (by sequence, wrap-safe).
    for (std::size_t i = 0; i < m_count; ++i)
      if (m_keys[i].seq == frame.key)
        base = &m_keys[i];
    if (!base) {
      for (std::size_t i = 0; i < m_count; ++i)
        if (!base || static_cast<std::int32_t>(m_keys[i].seq - base->seq) > 0)
          base = &m_keys[i];
      if (!base) {
        ++m_dropped;
        return std::nullopt;
      }
      ++m_otherKey;
    }
  }
  Key decoded{.seq = frame.seq, .timeUs = frame.timeUs};
  // Its time whole again: the one with these low 32 bits nearest its key's
  // (within 36 minutes of it: the encoder's keys are seconds apart).
  if (!key) {
    const auto ahead = static_cast<std::int32_t>(static_cast<std::uint32_t>(frame.timeUs) -
                                                 static_cast<std::uint32_t>(base->timeUs));
    decoded.timeUs = static_cast<std::uint64_t>(static_cast<std::int64_t>(base->timeUs) + ahead);
  }
  std::size_t at = 0;
  std::int8_t turn[3];
  for (std::size_t slot = 0; slot < proto::kPoseBones; ++slot) {
    const auto code = frame.Code(slot);
    if (code == proto::kBoneWhole) {
      if (at + proto::kPoseFrameRotationBytes > frame.rotations.size())
        return std::nullopt;
      decoded.bones[slot] = UnpackQuat5(frame.rotations.data() + at);
      at += proto::kPoseFrameRotationBytes;
    } else if (!base) {
      return std::nullopt; // a key with a bone missing: not ours to guess
    } else if (code == proto::kBoneTurn) {
      if (at + proto::kPoseTurnBytes > frame.rotations.size())
        return std::nullopt;
      decoded.bones[slot] = Turned(
          base->bones[slot], reinterpret_cast<const std::int8_t *>(frame.rotations.data() + at));
      at += proto::kPoseTurnBytes;
    } else if (code == proto::kBoneNudge) {
      if (at + proto::kPoseNudgeBytes > frame.rotations.size())
        return std::nullopt;
      NudgeTurn(frame.rotations.data() + at, turn);
      decoded.bones[slot] = Turned(base->bones[slot], turn);
      at += proto::kPoseNudgeBytes;
    } else {
      decoded.bones[slot] = base->bones[slot];
    }
  }
  proto::PoseState state{
      .player = frame.player, .seq = frame.seq, .timeUs = decoded.timeUs, .hips = frame.hips};
  for (std::size_t slot = 0; slot < proto::kPoseBones; ++slot)
    PackQuat(decoded.bones[slot], state.rotations.data() + slot * proto::kPoseRotationBytes);
  if (key) {
    m_keys[m_next] = decoded;
    m_next = (m_next + 1) % kKeys;
    m_count = std::min(m_count + 1, kKeys);
  }
  return state;
}

proto::PoseState Pack(const Pose &pose) {
  proto::PoseState state;
  state.hips = {ToFixed(pose.hips.x), ToFixed(pose.hips.y), ToFixed(pose.hips.z)};
  std::size_t slot = 0;
  for (std::size_t bone = 0; bone < kBones; ++bone) {
    if (!IsSent(bone))
      continue;
    PackQuat(pose.local[bone], state.rotations.data() + slot * proto::kPoseRotationBytes);
    ++slot;
  }
  return state;
}

std::optional<Pose> Unpack(const proto::PoseState &state) {
  Pose pose;
  pose.hips = {state.hips[0] / proto::kPoseHipsScale, state.hips[1] / proto::kPoseHipsScale,
               state.hips[2] / proto::kPoseHipsScale};
  std::size_t slot = 0;
  for (std::size_t bone = 0; bone < kBones; ++bone) {
    if (!IsSent(bone))
      continue; // identity
    const auto q = UnpackQuat(state.rotations.data() + slot * proto::kPoseRotationBytes);
    if (!std::isfinite(q.r))
      return std::nullopt;
    pose.local[bone] = q;
    ++slot;
  }
  return pose;
}

proto::ActorPose ForActor(proto::NpcId npc, const proto::PoseState &state) {
  return {.npc = npc,
          .seq = state.seq,
          .timeUs = state.timeUs,
          .hips = state.hips,
          .rotations = state.rotations};
}

proto::PoseState FromActor(const proto::ActorPose &pose) {
  return {.player = proto::kNoPlayer,
          .seq = pose.seq,
          .timeUs = pose.timeUs,
          .hips = pose.hips,
          .rotations = pose.rotations};
}

void LeanSpine(Pose &pose, float pitch, float roll) {
  if (pitch == 0.f && roll == 0.f)
    return;
  static const int spine = BoneIndex("Spine1");
  if (spine < 0)
    return;
  // The parent's rotation in model space: the locals down from the root.
  proto::Quat parent{};
  std::array<int, kBones> chain{};
  std::size_t depth = 0;
  for (int bone = kParents[static_cast<std::size_t>(spine)]; bone >= 0;
       bone = kParents[static_cast<std::size_t>(bone)])
    chain[depth++] = bone;
  while (depth > 0)
    parent = Multiply(parent, pose.local[static_cast<std::size_t>(chain[--depth])]);
  // Forward is a turn about X the other way round (+X takes Y to Z: back);
  // to the right, a turn about +Y (it takes Z to X).
  const proto::Quat aboutX{std::sin(-pitch / 2.f), 0.f, 0.f, std::cos(-pitch / 2.f)};
  const proto::Quat aboutY{0.f, std::sin(roll / 2.f), 0.f, std::cos(roll / 2.f)};
  const auto lean = Multiply(aboutY, aboutX);
  auto &local = pose.local[static_cast<std::size_t>(spine)];
  local = Normalized(Multiply(Multiply(Multiply(Conjugate(parent), lean), parent), local));
}

bool IsAimingArm(std::size_t bone) {
  static const auto arms = [] {
    std::array<bool, kBones> is{};
    for (const auto *name : {"LeftShoulder", "RightShoulder", "LeftArm", "RightArm", "LeftForeArm",
                             "RightForeArm", "LeftHand", "RightHand", "WeaponLeft", "WeaponRight"})
      if (const int i = BoneIndex(name); i >= 0)
        is[static_cast<std::size_t>(i)] = true;
    return is;
  }();
  return bone < kBones && arms[bone];
}

bool AimsByHand(proto::SeatCombat mode) {
  return mode == proto::SeatCombat::Driver || mode == proto::SeatCombat::Passenger;
}

void AimArms(std::span<proto::Quat, kBones> model, std::span<const proto::Quat, kBones> view,
             float weight) {
  if (!(weight > 0.f))
    return;
  const float t = std::min(weight, 1.f);
  for (std::size_t bone = 0; bone < kBones; ++bone)
    if (IsAimingArm(bone))
      model[bone] = t >= 1.f ? Normalized(view[bone]) : Slerp(model[bone], view[bone], t);
}

float AimWeight(float weight, bool aiming, float seconds) {
  const float step = seconds > 0.f ? seconds / kAimBlendSeconds : 0.f;
  return std::clamp(weight + (aiming ? step : -step), 0.f, 1.f);
}

void RestRightArm(Pose &pose) {
  static const int arm = BoneIndex("RightArm"), forearm = BoneIndex("RightForeArm"),
                   hand = BoneIndex("RightHand");
  if (arm < 0 || forearm < 0 || hand < 0)
    return;
  // The reference's, off the shoulder: a man's; a woman's is within 0.06 rad.
  constexpr proto::Quat kOut{0.00452f, 0.02068f, -0.19811f, 0.97995f};
  // From an arm hanging (1.4 rad off it) to one all the way out.
  constexpr float kNone = 1.2f, kAll = 0.2f;
  auto &upper = pose.local[static_cast<std::size_t>(arm)];
  const float t = std::clamp((kNone - Angle(upper, kOut)) / (kNone - kAll), 0.f, 1.f);
  if (!(t > 0.f))
    return;
  const auto model = ToModel(pose);
  const auto &shoulder = model[static_cast<std::size_t>(kParents[static_cast<std::size_t>(arm)])];
  // Out to the side the arm is half a turn about Y, the palm down. Down from
  // there, the palm inward: 80 degrees more about Y; the forearm forward of
  // it: 15 degrees about X.
  constexpr float kDown = 1.396f, kBend = 0.262f;
  const proto::Quat out{0.f, -1.f, 0.f, 0.f};
  const proto::Quat down{0.f, std::sin(kDown / 2.f), 0.f, std::cos(kDown / 2.f)};
  const proto::Quat bend{std::sin(kBend / 2.f), 0.f, 0.f, std::cos(kBend / 2.f)};
  const auto hanging = Multiply(down, out);
  const auto forward = Multiply(bend, hanging);
  const auto set = [t](proto::Quat &local, const proto::Quat &to) {
    local = t >= 1.f ? Normalized(to) : Slerp(local, Normalized(to), t);
  };
  set(upper, Multiply(Conjugate(shoulder), hanging));
  set(pose.local[static_cast<std::size_t>(forearm)], Multiply(Conjugate(hanging), forward));
  set(pose.local[static_cast<std::size_t>(hand)], {});
}

float RestLeft(float left, bool drawn, float seconds) {
  return drawn ? kRestAfterSeconds : std::max(left - std::max(seconds, 0.f), 0.f);
}

bool HoldsCall(const CallBody &body) {
  // On its feet, not crouched, running, climbing, in the water, in a workspot,
  // felled or in a scene's hands (a lift is a floor like another).
  constexpr std::uint16_t kStand = 1, kMoving = 0x1F, kElsewhere = 32 | 64 | 256 | 512 | 1024;
  return body.call && body.up && !body.hands && !body.combat && !body.mounted && body.tier < 3 &&
         (body.movement & kMoving) == kStand && (body.movement & kElsewhere) == 0 &&
         body.speed <= (body.was ? kCallWalkUntil : kCallWalk);
}

bool CallTurn::Next(bool was, bool free, double now) {
  if (!free) {
    m_since = -1.0;
    return false;
  }
  if (m_since < 0.0)
    m_since = now;
  return was || now - m_since >= kCallSettle;
}

float CallWeight(float weight, bool holds, float seconds) {
  const float step = std::max(seconds, 0.f) / (holds ? kCallIn : kCallOut);
  return std::clamp(weight + (holds ? step : -step), 0.f, 1.f);
}

namespace {
proto::Vec3 Along(const proto::Vec3 &from, const proto::Vec3 &way, float metres) {
  return {from.x + way.x * metres, from.y + way.y * metres, from.z + way.z * metres};
}
proto::Vec3 Between(const proto::Vec3 &from, const proto::Vec3 &to) {
  return {to.x - from.x, to.y - from.y, to.z - from.z};
}
float Dot(const proto::Vec3 &a, const proto::Vec3 &b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
proto::Vec3 Cross(const proto::Vec3 &a, const proto::Vec3 &b) {
  return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x};
}
// Its length, `v` made one metre long (0: too short to have a direction).
float Unit(proto::Vec3 &v) {
  const float length = std::sqrt(Dot(v, v));
  if (!(length > 1e-3f) || !std::isfinite(length))
    return 0.f;
  v = {v.x / length, v.y / length, v.z / length};
  return length;
}
// A right arm's bone along `way`, its palm toward `palm`: the rig's own axes, X
// back up the bone, Z out of the palm (as RestRightArm's).
proto::Quat ArmBone(const proto::Vec3 &way, const proto::Vec3 &palm) {
  const proto::Vec3 x{-way.x, -way.y, -way.z};
  const auto z = palm;
  const auto y = Cross(z, x);
  // From the columns of a rotation, by its largest part.
  const float w = 1.f + x.x + y.y + z.z, i = 1.f + x.x - y.y - z.z, j = 1.f - x.x + y.y - z.z,
              k = 1.f - x.x - y.y + z.z;
  if (w >= i && w >= j && w >= k)
    return Normalized({y.z - z.y, z.x - x.z, x.y - y.x, w});
  if (i >= j && i >= k)
    return Normalized({i, x.y + y.x, z.x + x.z, y.z - z.y});
  if (j >= k)
    return Normalized({x.y + y.x, j, y.z + z.y, z.x - x.z});
  return Normalized({z.x + x.z, y.z + z.y, k, x.y - y.x});
}
} // namespace

void HoldCall(Pose &pose, const CallReach &reach, float weight) {
  static const int arm = BoneIndex("RightArm"), forearm = BoneIndex("RightForeArm"),
                   hand = BoneIndex("RightHand"), head = BoneIndex("Head");
  if (!(weight > 0.f) || arm < 0 || forearm < 0 || hand < 0 || head < 0)
    return;
  auto upperWay = Between(reach.rightArm, reach.elbow), foreWay = Between(reach.elbow, reach.wrist);
  const float upper = Unit(upperWay), fore = Unit(foreWay);
  // Which way the shoulders face, level.
  auto right = Between(reach.leftArm, reach.rightArm);
  right.z = 0.f;
  if (upper == 0.f || fore == 0.f || Unit(right) == 0.f)
    return;
  const proto::Vec3 up{0.f, 0.f, 1.f};
  const auto ahead = Cross(up, right);
  // The wrist beside the jaw, a little ahead, a hand's length from the ear.
  constexpr float kAside = 0.16f, kAhead = 0.11f, kUp = -0.06f;
  const auto beside = Along(Along(Along(reach.head, right, kAside), ahead, kAhead), up, kUp);
  auto to = Between(reach.rightArm, beside);
  float far = Unit(to);
  if (far == 0.f)
    return;
  // No arm folds further than this (38 degrees left between its halves), nor
  // is longer than it is.
  constexpr float kFolded = 0.788f; // cos 38 degrees
  far = std::clamp(far, std::sqrt(upper * upper + fore * fore - 2.f * upper * fore * kFolded),
                   0.98f * (upper + fore));
  // The elbow: on the circle it can be on, low, out a little and ahead.
  const float along = (far * far + upper * upper - fore * fore) / (2.f * far);
  const float off = std::sqrt(std::max(upper * upper - along * along, 0.f));
  auto low = Along(Along(Along({}, up, -0.9f), right, 0.5f), ahead, 0.1f);
  low = Along(low, to, -Dot(low, to));
  if (Unit(low) == 0.f)
    return;
  const auto elbow = Along(Along(reach.rightArm, to, along), low, off);
  const auto wrist = Along(reach.rightArm, to, far);
  upperWay = Between(reach.rightArm, elbow), foreWay = Between(elbow, wrist);
  // The elbow bends about the palm's own axis: the palm faces the head.
  auto bend = Cross(foreWay, upperWay);
  if (Unit(upperWay) == 0.f || Unit(foreWay) == 0.f || Unit(bend) == 0.f)
    return;
  // The fingers at the ear, the palm still to the face.
  auto handWay = Between(wrist, Along(Along(reach.head, right, 0.085f), up, 0.07f));
  if (Unit(handWay) == 0.f)
    return;
  auto palm = Along(bend, handWay, -Dot(bend, handWay));
  if (Unit(palm) == 0.f)
    return;
  const auto model = ToModel(pose);
  const auto parent = [&model](int bone) {
    return model[static_cast<std::size_t>(kParents[static_cast<std::size_t>(bone)])];
  };
  // Slow at both ends.
  const float t = std::min(weight, 1.f), eased = t * t * (3.f - 2.f * t);
  const auto set = [&pose, eased](int bone, const proto::Quat &wanted) {
    auto &local = pose.local[static_cast<std::size_t>(bone)];
    local = eased >= 1.f ? Normalized(wanted) : Slerp(local, Normalized(wanted), eased);
  };
  const auto upperBone = ArmBone(upperWay, bend), foreBone = ArmBone(foreWay, bend);
  set(arm, Multiply(Conjugate(parent(arm)), upperBone));
  set(forearm, Multiply(Conjugate(upperBone), foreBone));
  set(hand, Multiply(Conjugate(foreBone), ArmBone(handWay, palm)));
  // The head: 7 degrees down, 8 toward the hand, about the shoulders' axes.
  constexpr float kDown = -0.122f, kToward = -0.14f;
  const proto::Quat down{right.x * std::sin(kDown / 2.f), right.y * std::sin(kDown / 2.f), 0.f,
                         std::cos(kDown / 2.f)};
  const proto::Quat toward{0.f, 0.f, std::sin(kToward / 2.f), std::cos(kToward / 2.f)};
  const auto now = model[static_cast<std::size_t>(head)];
  set(head, Multiply(Conjugate(parent(head)), Multiply(Multiply(toward, down), now)));
}

proto::Vec3 LocalOffset(proto::Vec3 parentPosition, const proto::Quat &parentRotation,
                        proto::Vec3 childPosition) {
  return Rotate(Conjugate(Normalized(parentRotation)),
                {childPosition.x - parentPosition.x, childPosition.y - parentPosition.y,
                 childPosition.z - parentPosition.z});
}

void PoseTrack::Push(const proto::PoseState &state) {
  // Newest wins; a late or repeated pose is dropped (32-bit wrap-safe).
  if (m_haveSeq && static_cast<std::int32_t>(state.seq - m_lastSeq) <= 0)
    return;
  auto pose = Unpack(state);
  if (!pose)
    return;
  m_lastSeq = state.seq;
  m_haveSeq = true;
  ++m_received;
  if (!m_samples.empty() && state.timeUs <= m_samples.back().timeUs)
    m_samples.clear(); // the sender's clock jumped: start over
  if (!m_samples.empty() && state.timeUs - m_samples.back().timeUs < 2'000'000)
    m_intervalUs +=
        (static_cast<double>(state.timeUs - m_samples.back().timeUs) - m_intervalUs) / 8.0;
  m_samples.push_back({state.timeUs, *pose});
  while (m_samples.size() > kMaxSamples)
    m_samples.pop_front();
}

bool PoseTrack::At(std::uint64_t renderUs, Pose &out) const {
  if (m_samples.empty())
    return false;
  if (renderUs <= m_samples.front().timeUs) {
    out = m_samples.front().pose;
    return true;
  }
  for (std::size_t i = 1; i < m_samples.size(); ++i) {
    const auto &b = m_samples[i];
    if (renderUs > b.timeUs)
      continue;
    const auto &a = m_samples[i - 1];
    const float t =
        static_cast<float>(renderUs - a.timeUs) / static_cast<float>(b.timeUs - a.timeUs);
    for (std::size_t bone = 0; bone < kBones; ++bone)
      out.local[bone] = Slerp(a.pose.local[bone], b.pose.local[bone], t);
    out.hips = {a.pose.hips.x + (b.pose.hips.x - a.pose.hips.x) * t,
                a.pose.hips.y + (b.pose.hips.y - a.pose.hips.y) * t,
                a.pose.hips.z + (b.pose.hips.z - a.pose.hips.z) * t};
    return true;
  }
  out = m_samples.back().pose; // past the newest: hold
  return true;
}
} // namespace tandem::pose
