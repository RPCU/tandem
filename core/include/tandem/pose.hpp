#pragma once

// A V's body pose on the wire (docs/research/pose-streaming.md).
//
// The pose is expressed on the third-person body rig: its 71 bones, the same
// names and parents for the male and the female rig, and all present in the
// first-person player rig the sender animates. What travels is each bone's
// rotation relative to its parent (local), so the receiving body keeps its
// own bone lengths, plus the hips' position relative to the rig's reference
// hips height, so the feet stay on the ground on a taller or shorter body.
//
// Root, Trajectory and reference_joint are not sent: the entity is placed by
// its movement controller, and reference_joint carries a rig-specific frame.

#include "tandem/protocol.hpp"

#include <array>
#include <cstdint>
#include <deque>
#include <optional>
#include <span>
#include <string_view>

namespace tandem::pose {
inline constexpr std::size_t kBones = 71;

// The third-person body rig, in its own order (game 2.50, rigs
// 14264052059588999261 and 10037276762472186253).
extern const std::array<std::string_view, kBones> kBoneNames;
extern const std::array<std::int8_t, kBones> kParents; // -1: none

inline constexpr int kRoot = 0, kTrajectory = 1, kHips = 2, kReferenceJoint = 3;

// WeaponLeft and WeaponRight.
inline constexpr std::array<std::size_t, 2> kWeapons{25, 26};

// A bone is sent unless it is one of the three above.
constexpr bool IsSent(std::size_t bone) {
  return bone != kRoot && bone != kTrajectory && bone != kReferenceJoint;
}
inline constexpr std::size_t kSentBones = kBones - 3;
static_assert(kSentBones == proto::kPoseBones);

// Index of a bone name, or -1.
int BoneIndex(std::string_view name);

struct Pose {
  std::array<proto::Quat, kBones> local{}; // rotation relative to the parent bone
  proto::Vec3 hips{};                      // hips position / the rig's reference hips height
};

// From model-space rotations and the hips' model-space position (both in
// kBoneNames order) and the sender rig's reference hips height (metres).
Pose FromModel(std::span<const proto::Quat, kBones> model, proto::Vec3 hipsPosition,
               float referenceHipsHeight);

// Model-space rotations from local ones (for tests and checks).
std::array<proto::Quat, kBones> ToModel(const Pose &pose);

// Wire form. Unpack returns nullopt on a malformed rotation.
proto::PoseState Pack(const Pose &pose);
std::optional<Pose> Unpack(const proto::PoseState &state);

// A scene actor's pose travels like a player's (scene replay): the same
// bones by name, on the NPC's own rig.
proto::ActorPose ForActor(proto::NpcId npc, const proto::PoseState &state);
proto::PoseState FromActor(const proto::ActorPose &pose);

// Smallest-three quaternion in 6 bytes: index of the largest component (2
// bits) and the other three at 15 bits each.
void PackQuat(const proto::Quat &q, std::uint8_t *out);
proto::Quat UnpackQuat(const std::uint8_t *in);

// The same in 5 bytes (PoseFrame): the index, then 13, 13 and 12 bits.
// Within 0.0015 rad of the original.
void PackQuat5(const proto::Quat &q, std::uint8_t *out);
proto::Quat UnpackQuat5(const std::uint8_t *in);

// A pose stream, delta coded (proto::PoseFrame). One encoder per stream (a
// sender's broadcast, or the host's relay of one player). A key frame goes
// at least every kKeyFrames frames and kKeyUs; between keys only the bones
// further than kThreshold from their key's rotation are sent: as a small
// turn from the key's when it is within half a radian (3 bytes; 2 when each
// of its steps fits 5 bits, the same turn), else whole (5 bytes). A key
// says its time whole, the frames after it the low 32 bits.
class PoseEncoder {
public:
  static constexpr std::uint32_t kKeyFrames = 15;
  static constexpr std::uint64_t kKeyUs = 500'000;
  static constexpr float kThreshold = 0.002f; // rad (0.11 degrees)
  // However slow the cadence, a key at least this often: a frame's short
  // time is completed from its key's (within 2^31 us of it).
  static constexpr std::uint64_t kMaxKeyUs = 1'000'000'000;

  // Another cadence than a V's (a scene actor's stream is slower: scene::Pacer).
  void Pace(std::uint32_t keyFrames, std::uint64_t keyUs, float threshold) {
    m_everyFrames = keyFrames;
    m_everyUs = keyUs;
    m_threshold = threshold;
  }
  // `pose` with its player, seq and timeUs set.
  proto::PoseFrame Encode(const proto::PoseState &pose);
  std::uint64_t Keys() const { return m_keys; }
  std::uint64_t Frames() const { return m_frames; }

private:
  std::array<proto::Quat, proto::kPoseBones> m_key{};
  bool m_haveKey{};
  std::uint32_t m_keySeq{}, m_sinceKey{};
  std::uint64_t m_keyUs{};
  std::uint64_t m_keys{}, m_frames{};
  std::uint32_t m_everyFrames{kKeyFrames};
  std::uint64_t m_everyUs{kKeyUs};
  float m_threshold{kThreshold};
};

// The receiving end: a frame back to a whole PoseState. Keeps the last few
// keys; a frame whose key was lost takes the bones it leaves out from the
// newest key it has (they moved little since: within the threshold of
// theirs), or is dropped when there is none. A frame's time is made whole
// from that key's.
class PoseDecoder {
public:
  static constexpr std::size_t kKeys = 4;
  std::optional<proto::PoseState> Decode(const proto::PoseFrame &frame);
  std::uint32_t OtherKey() const { return m_otherKey; }
  std::uint32_t Dropped() const { return m_dropped; }

private:
  struct Key {
    std::uint32_t seq{};
    std::uint64_t timeUs{};
    std::array<proto::Quat, proto::kPoseBones> bones{};
  };
  std::array<Key, kKeys> m_keys{};
  std::size_t m_count{}, m_next{};
  std::uint32_t m_otherKey{}, m_dropped{};
};

// A small turn from `from` to `to` as a rotation vector, in
// proto::kPoseTurnStep steps (3 signed bytes); false when it does not fit.
bool TurnOf(const proto::Quat &from, const proto::Quat &to, std::int8_t *out);
proto::Quat Turned(const proto::Quat &from, const std::int8_t *turn);

proto::Quat Normalized(const proto::Quat &q);
proto::Quat Multiply(const proto::Quat &a, const proto::Quat &b);
proto::Quat Conjugate(const proto::Quat &q);
proto::Quat Slerp(const proto::Quat &a, const proto::Quat &b, float t);
// Angle between two rotations, radians.
float Angle(const proto::Quat &a, const proto::Quat &b);

// ---- a pose on a body ----

// What a pose is written to: a scene actor's proxy, a puppet on foot, one in
// a seat (its hips where its player's are, or at its own seat's place).
enum class Onto : std::uint8_t { Actor, Foot, Seated, SeatedOwnHips };
// What a body rig brings of its own: its reference hips height, and where
// WeaponLeft and WeaponRight rest on their hands (LocalOffset).
struct BodyRest {
  float hips{1.f};
  std::array<proto::Vec3, 2> grip{};
};
// A body behind a rider (pillion.hpp) by its `weight`: every bone under the
// hips at its own length (`offset`: its place in its parent's frame at rest).
// The clip V is held on there shortens its spine by up to 0.12 m a bone, to
// keep its chest out of its own picture over the handlebars.
struct OwnLengths {
  const std::array<proto::Vec3, kBones> *offset{};
  float weight{};
};
// `pose` written over the local transforms a body's own graph sampled:
// `bone(i)` is body bone i's, with .rotation (i j k r) and .translation,
// floats. Every bone sent turns as the pose says; bones keep their own
// lengths but for the hips and, in a seat, the weapon bones, which the
// body's own seat clips park off the hand (animation.md §13.454, §13.650).
// On foot its graph holds them in the hand and is kept.
template <class Bones>
void WriteOnto(const Pose &pose, const BodyRest &rest, Onto onto, Bones &&bone,
               const OwnLengths &own = {}) {
  for (std::size_t i = 0; i < kBones; ++i) {
    if (!IsSent(i))
      continue;
    auto &out = bone(i).rotation;
    out[0] = pose.local[i].i;
    out[1] = pose.local[i].j;
    out[2] = pose.local[i].k;
    out[3] = pose.local[i].r;
  }
  if (own.offset && own.weight > 0.f) {
    static const auto body = [] {
      std::array<bool, kBones> under{};
      for (std::size_t i = 0; i < kBones; ++i) {
        const int up = kParents[i];
        under[i] = up == kHips || (up >= 0 && under[static_cast<std::size_t>(up)]);
      }
      return under;
    }();
    const float t = own.weight < 1.f ? own.weight : 1.f;
    for (std::size_t i = 0; i < kBones; ++i) {
      if (!body[i])
        continue;
      auto &at = bone(i).translation;
      const auto &its = (*own.offset)[i];
      at[0] += (its.x - at[0]) * t;
      at[1] += (its.y - at[1]) * t;
      at[2] += (its.z - at[2]) * t;
    }
  }
  auto &hips = bone(static_cast<std::size_t>(kHips)).translation;
  if (onto != Onto::SeatedOwnHips) {
    hips[0] = pose.hips.x * rest.hips;
    hips[1] = pose.hips.y * rest.hips;
  }
  hips[2] = pose.hips.z * rest.hips;
  if (onto == Onto::Seated || onto == Onto::SeatedOwnHips)
    for (std::size_t side = 0; side < 2; ++side) {
      auto &grip = bone(kWeapons[side]).translation;
      grip[0] = rest.grip[side].x;
      grip[1] = rest.grip[side].y;
      grip[2] = rest.grip[side].z;
    }
}

// Leans the upper body (from Spine1 up) by `pitch` forward and `roll` to
// its right, radians, about the body's own axes (model space: X right, Y
// forward, Z up), whatever the pose: a hit puppet's flinch (presence.hpp).
// The hips and legs stay where they are.
void LeanSpine(Pose &pose, float pitch, float roll);

// ---- a V aiming from a seat (docs/architecture/vehicle-combat.md, "Hands") ----

// In a seat's combat V's shadow skeleton leans out with its arms resting on
// the door while its first-person arms hold and aim the gun (gunfight-29,
// 2026-12-23: the hands 0.88 m up, the gun 1.23 m). These bones, the
// shoulders down to the weapon bones, are then read from V's own bones.
bool IsAimingArm(std::size_t bone);
// A seat combat mode in which V aims its own gun (a driver's or a
// passenger's; not a vehicle's weapons nor a turret).
bool AimsByHand(proto::SeatCombat mode);
// `model`'s aiming arms turned toward `view`'s by `weight` (0: as they are,
// 1: view's), model space: each bone keeps its model-space direction, so
// the gun points where V's own gun points whatever the chest under it.
void AimArms(std::span<proto::Quat, kBones> model, std::span<const proto::Quat, kBones> view,
             float weight);
// The weight `seconds` later: toward 1 while aiming, toward 0 otherwise,
// across kAimBlendSeconds.
inline constexpr float kAimBlendSeconds = 0.2f;
float AimWeight(float weight, bool aiming, float seconds);
// ---- the arm launcher (docs/architecture/players.md, "Arm cyberware") ----

// V's launcher clips move the left arm alone: its right one stays in the
// rig's reference pose, straight out to the side, where first person never
// shows it (research appearance.md §13.502). `pose`'s right arm, as far as
// it is in that reference pose, hangs at its side instead, the elbow a
// little bent, whatever the chest does; one that the game moves is left.
void RestRightArm(Pose &pose);
// How long the arm may still be out there once the launcher is put away.
inline constexpr float kRestAfterSeconds = 0.3f;
// The seconds left of it, `seconds` later: all of them while it is drawn.
float RestLeft(float left, bool drawn, float seconds);

// ---- on a holocall (docs/architecture/presence.md, "Eyes") ----

// Whether our V, on a call, may be sent in the call's pose: standing or walking
// on its own feet, its hands empty, nothing else of it going on. `movement`:
// the PlayerState flags (movement.hpp); `speed`: m/s over the ground; `was`: it
// is in it (a walk about the limit does not go in and out).
struct CallBody {
  bool call{};
  std::uint16_t movement{};
  float speed{};
  bool hands{};   // something in either hand
  bool combat{};  // in a fight
  bool mounted{}; // in a car, on a bike
  int tier{};     // GameplayTier: 3 and up a scene has the controls
  bool up{};      // not down, not dead
  bool was{};
};
inline constexpr float kCallWalk = 2.3f, kCallWalkUntil = 2.8f;
bool HoldsCall(const CallBody &body);
// How far into it, `seconds` later: in across kCallIn, out across kCallOut.
inline constexpr float kCallIn = 0.6f, kCallOut = 0.2f;
float CallWeight(float weight, bool holds, float seconds);
// Where our V's own bones are, model space (X right, Y forward, Z up).
struct CallReach {
  proto::Vec3 leftArm, rightArm, elbow, wrist, head;
};
// `pose` by `weight` in it: the right hand at the ear, the elbow low, the head
// a little down and toward the hand. Solved from the V's own lengths, so a man's
// and a woman's arm both get there; no animation of the game's is in it. The
// rest of the body is left. A reach that is none (a bone not read) changes
// nothing.
void HoldCall(Pose &pose, const CallReach &reach, float weight);

// A child bone's position in its parent's frame, from both in model space
// (a rig's reference pose): a weapon bone's rest grip off its hand.
proto::Vec3 LocalOffset(proto::Vec3 parentPosition, const proto::Quat &parentRotation,
                        proto::Vec3 childPosition);

// A remote player's recent poses, drawn at a moment in the past (the same
// delay as their position, see interpolation.hpp) between the two around it.
// Past the newest pose it is held.
class PoseTrack {
public:
  static constexpr std::size_t kMaxSamples = 16;

  void Push(const proto::PoseState &state);
  // The pose at `renderUs` (host clock). False before the first pose.
  bool At(std::uint64_t renderUs, Pose &out) const;
  std::uint32_t Received() const { return m_received; }
  // Host clock of the newest pose (0: none).
  std::uint64_t NewestUs() const { return m_samples.empty() ? 0 : m_samples.back().timeUs; }
  // The newest pose's hips over the ground, as a share of the rig's reference
  // hips height (1 standing; 0: no pose).
  float NewestHips() const { return m_samples.empty() ? 0.f : m_samples.back().pose.hips.z; }
  // How far apart the poses come (sender time), smoothed: a far player's
  // come less often (netcode.md, relevance), and are drawn that much later.
  std::uint64_t IntervalUs() const { return static_cast<std::uint64_t>(m_intervalUs); }

private:
  struct Sample {
    std::uint64_t timeUs;
    Pose pose;
  };
  std::deque<Sample> m_samples;
  std::uint32_t m_lastSeq{};
  bool m_haveSeq{};
  std::uint32_t m_received{};
  double m_intervalUs{33'333};
};
} // namespace tandem::pose
