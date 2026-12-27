// Body pose streaming: the two places of the engine's per-entity animation
// job that tandem uses (docs/research/engine-knowledge.md §13.2–13.3b,
// measured on game 2.50; functions by address-library hash).
//
//   EntityJob(animatedObject, params)      hash 2251364700
//     runs every graph instance of one entity (update, sample, commit), then
//     converts the entity's pose to model space. After it returns the pose is
//     complete: the local V's is read there.
//   Commit(graphInstance, params, sampled, lod)   hash 2074943978
//     copies one graph's sampled pose (local space, in its rig's bone order)
//     into the entity's pose. A puppet's root instance gets the remote
//     player's rotations written into `sampled` before the copy, so the
//     puppet's own deformation, shadow and face graphs follow them.
//
// Layouts (2.50; measured again on 2.51: both functions at their hashes,
// 0x1438A6360 and 0x1438AC3B0, same arguments and the same fields read; the
// component, animated object, skeleton and graph instance offsets below read
// live on a 2.51 game. Anything else turns the feature off, logged):
//   entAnimatedComponent (RTTI size 0x2B0): +0x178 animated object (root
//     component only), +0x270 graph instance.
//   animated object: +0x08 skeleton, +0x18 pose.
//   skeleton: +0x00 reference transforms (local), +0x08 count,
//     +0x20 bone names (CName), +0x60 signature (changes on rebuild).
//   pose: +0x00 transforms (48 bytes: translation, rotation, scale).
//   graph instance: +0x40 its anim::Rig.
//   sampled pose: +0x00 bone count, +0x30 transforms; +0x0C float track
//     count, +0x38 float tracks (read from the code: a face's tracks are
//     used only once the first sampled face passes its check, FaceTracksOk).
// Read again in Ghidra on 2.51 (2026-12-13): the commit copies 0x30-byte
// transforms from sampled +0x30 and 4-byte tracks from sampled +0x38, and
// reads its rig at instance +0x40 (the rig's bone parents +0x40, names
// +0x50); the entity job takes the skeleton at object +0x08 (its names
// +0x20) and the pose at +0x18. Not seen in those two: the sampled pose's
// counts (+0x00, +0x0C), the skeleton's count +0x08 and signature +0x60, the
// component's +0x178 and +0x270; a wrong one of those stops the stream (a
// count that is not the rig's, a guarded read), it does not write.
// Both functions run on animation job threads: nothing here touches the
// engine beyond these buffers, and every read of them is guarded.
//
// Scene replay (docs/architecture/scene-replay.md) uses the same two places
// for the actors of the host's story scene: on the host an actor NPC's pose
// is read after its entity job, as V's is; on a guest it is written into its
// proxy's root instance at the commit, as a remote player's is on a puppet.
// The humanoid NPC rigs carry the body rig's bones under the same names (the
// man and woman base rigs are the very rigs V's third-person body uses:
// docs/research/data/skeletons-2.50.txt), so the wire pose is the same; an
// NPC whose skeleton lacks one of them is not read, and its proxy keeps its
// own animation. Not yet verified in game on NPCs.
//
// Other rigs (tandem.ini scene_rigs, on by default; not yet run in game): a
// speaking actor's face (the entity's "face_rig" animated component, whose
// graph instance turns the facial tracks into its ~290 joints) and the body
// of an actor that is not on the humanoid rig are read and written at the
// commit of that component's own graph instance, whole rig, local space, by
// bone index: the host's NPC and its proxy are the same record and
// appearance, so the same rig resource (checked: the hash of its bone names
// and their count). What travels is the bones off the rig's reference pose
// (tandem/rigpose.hpp).

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../degradations.hpp"
#include "../log.hpp"
#include "../perf.hpp"
#include "../runtime.hpp"
#include "access.hpp"
#include "guarded.hpp"
#include "lookkind.hpp"
#include "posestream.hpp"

#include "tandem/blades.hpp"
#include "tandem/pillion.hpp"
#include "tandem/pose.hpp"
#include "tandem/rigpose.hpp"
#include "tandem/sleeves.hpp"

#include <RED4ext/RTTISystem.hpp>
#include <RED4ext/Scripting/Natives/Generated/Box.hpp>
#include <RED4ext/Scripting/Natives/animRig.hpp>

#include <windows.h>

#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstring>
#include <format>
#include <map>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <type_traits>
#include <vector>

namespace tandem::plugin::engine {
namespace {
constexpr std::uint32_t kEntityJob = 2251364700;
constexpr std::uint32_t kCommit = 2074943978;

constexpr std::size_t kComponentSize = 0x2B0;
constexpr std::size_t kComponentObject = 0x178;
constexpr std::size_t kComponentInstance = 0x270;
constexpr std::size_t kObjectSkeleton = 0x08, kObjectPose = 0x18;
constexpr std::size_t kSkeletonReference = 0x00, kSkeletonCount = 0x08, kSkeletonNames = 0x20,
                      kSkeletonSignature = 0x60;
constexpr std::size_t kInstanceRig = 0x40;
constexpr std::size_t kSampledCount = 0x00, kSampledBones = 0x30;
constexpr std::size_t kSampledTrackCount = 0x0C, kSampledTracks = 0x38;
constexpr std::uint32_t kMaxBones = 1024;
constexpr auto kSendInterval = std::chrono::microseconds(33'333); // 30 Hz

struct Transform {
  float translation[4];
  float rotation[4];
  float scale[4];
};
static_assert(sizeof(Transform) == 48);

using EntityJob = void (*)(void *object, void *params);
using Commit = void (*)(void *instance, void *params, void *sampled, std::uint32_t lod);
EntityJob g_originalJob = nullptr;
Commit g_originalCommit = nullptr;
void *g_jobTarget = nullptr;
void *g_commitTarget = nullptr;
std::atomic_bool g_layoutChecked{false}, g_layoutOk{false};

// ---- bindings (game thread writes, job threads read) ----

std::atomic<std::uintptr_t> g_sourceObject{0};
struct Binding {
  std::atomic<std::uintptr_t> instance{0};
  std::atomic<std::uint32_t> player{0};
};
std::array<Binding, Runtime::kMaxPuppets> g_bindings;

// Scene actors: NPCs read (host), proxies written (guest).
constexpr std::size_t kMaxActors = 16;
std::array<Binding, kMaxActors> g_actorBindings; // `player` holds the NPC's id

// The puppets on the back of a bike (PoseBehindRider): the game thread says
// who holds its rider, the job that writes a puppet's pose moves its weight.
struct Behind {
  std::atomic<std::uint32_t> player{0};
  std::atomic_bool holds{false}, rider{true};
  std::atomic_bool over{false};   // its leg is over the bike (pillion::LegOver)
  std::atomic<float> waited{0.f}; // s it holds with its leg not over yet
  std::atomic<float> x{0.f}, y{0.f}, z{0.f};
  std::atomic<float> weight{0.f}, alone{0.f};
  std::atomic<std::int64_t> movedNs{0};
};
std::array<Behind, Runtime::kMaxPuppets> g_behind;
std::atomic_int g_behindCount{0}; // 0: nobody ever was, no table is looked at
// Our own V behind a rider: its root graph instance, and its entry in
// g_behind under an id no player has.
constexpr std::uint32_t kOurV = 0xFFFFFFFF;
std::atomic<std::uintptr_t> g_ownBehind{0};
std::atomic_int g_ownArms{0}; // PoseOwnBehindArms
// What it sees from there (OwnEyesBehind), written with its pose.
struct OwnView {
  pillion::Rider rider{};
  proto::Vec3 meant{};
  float weight = 0.f; // 0: not held
  // Where its body looks now (pillion::EaseLook), and its bones at rest, for
  // the pose it sends (ReadSource).
  float look = 0.f;
  pillion::Body body{};
};
std::mutex g_ownViewLock;
OwnView g_ownView;
std::atomic<float> g_ownLook{0.f}; // the look the script told last
void ForgetOwnView() {
  std::lock_guard _(g_ownViewLock);
  g_ownView.weight = g_ownView.look = 0.f;
}

struct Hold {
  float weight = 0.f, alone = 0.f;
  // While it waits for its leg to be over: told by the pose written next.
  std::atomic_bool *over = nullptr;
  proto::Vec3 seat{};
  float since = 0.f;         // s since this body's pose before
  std::optional<float> look; // our own V's; a puppet's is in its pose
};
Hold HoldOf(std::uint32_t player) {
  if (g_behindCount.load(std::memory_order_acquire) == 0)
    return {};
  for (auto &slot : g_behind) {
    if (slot.player.load(std::memory_order_acquire) != player)
      continue;
    const auto now = std::chrono::duration_cast<std::chrono::nanoseconds>(
                         std::chrono::steady_clock::now().time_since_epoch())
                         .count();
    const auto last = slot.movedNs.exchange(now, std::memory_order_acq_rel);
    const float since = last == 0 ? 0.f : std::min(static_cast<float>(now - last) * 1e-9f, 0.1f);
    const float was = slot.weight.load(std::memory_order_relaxed);
    const bool holds = slot.holds.load(std::memory_order_acquire), waits = holds && !(was > 0.f);
    // Cleaned while nobody holds: a pose written as the hold ended may have
    // said its leg is over after it was let go.
    if (!holds)
      slot.over.store(false, std::memory_order_relaxed);
    const float waited = waits ? slot.waited.load(std::memory_order_relaxed) + since : 0.f;
    slot.waited.store(waited, std::memory_order_relaxed);
    const bool sits =
        holds && (!waits || pillion::SitsUp(slot.over.load(std::memory_order_relaxed), waited));
    const float weight = pillion::SettleWeight(was, sits, since);
    slot.weight.store(weight, std::memory_order_relaxed);
    const float alone = pillion::SettleWeight(slot.alone.load(std::memory_order_relaxed),
                                              !slot.rider.load(std::memory_order_acquire), since);
    slot.alone.store(alone, std::memory_order_relaxed);
    return {weight,
            alone,
            waits ? &slot.over : nullptr,
            {slot.x.load(std::memory_order_relaxed), slot.y.load(std::memory_order_relaxed),
             slot.z.load(std::memory_order_relaxed)},
            since};
  }
  return {};
}

std::uint32_t BoundActor(std::uintptr_t instance) {
  for (const auto &binding : g_actorBindings)
    if (binding.instance.load(std::memory_order_acquire) == instance)
      return binding.player.load(std::memory_order_acquire);
  return 0;
}

std::uint32_t BoundPlayer(std::uintptr_t instance) {
  for (const auto &binding : g_bindings)
    if (binding.instance.load(std::memory_order_acquire) == instance)
      return binding.player.load(std::memory_order_acquire);
  return 0;
}

// ---- counters ----

std::atomic_uint64_t g_reads{0}, g_readSkips{0}, g_writes{0}, g_writeMisses{0};
std::atomic_uint64_t g_actorReads{0}, g_actorSkips{0}, g_actorWrites{0}, g_actorMisses{0};
// (g_writeMisses: no pose for the player yet, or a reduced level of detail)

// The hips' place off the root in model space (metres, x and y: across and
// along the body), the largest since the last report: V's as read, a
// puppet's as written, a seated puppet's apart (test: `pose stream`).
struct HipsSeen {
  float x = 0.f, y = 0.f, z = 0.f;
  void Note(float nx, float ny, float nz) {
    if (std::hypot(nx, ny) >= std::hypot(x, y))
      x = nx, y = ny, z = nz;
  }
};
std::mutex g_hipsLock;
HipsSeen g_hipsRead, g_hipsWritten, g_hipsSeated;
// A seated puppet's hips (PoseSeatedHips): 0 where its player's are, 1 the
// height only (across and along: the puppet's own, in its seat).
std::atomic_int g_seatedHips{0};

template <class... Args>
void Once(std::atomic_bool &flag, std::format_string<Args...> f, Args &&...a) {
  if (!flag.exchange(true))
    log::Warn(f, std::forward<Args>(a)...);
}

// ---- guarded copies (guarded.hpp) ----

// Whether the pointer a graph instance holds at +0x40 is an animRig: its
// vtable lies in the game's image and its class says so. Job threads, once
// per rig address (the maps below remember the answer); guarded. (Called
// under the maps' locks: GetType only answers the class, it cannot wait.)
RED4ext::CClass *g_rigClass = nullptr; // CheckPoseStream
bool IsRig(std::uintptr_t address) {
  std::uintptr_t vtable = 0;
  if (!g_rigClass || !ReadAt(address, vtable) || !InGameImage(vtable))
    return false;
  return Guarded<bool>(false, [&] {
    auto *type = reinterpret_cast<RED4ext::ISerializable *>(address)->GetType();
    return type && type->IsA(g_rigClass);
  });
}

// ---- the read side: the local V's skeleton, mapped to the body rig ----

struct SourceMap {
  std::uintptr_t skeleton = 0;
  std::uint64_t signature = 0;
  bool usable = false;
  std::array<std::uint32_t, pose::kBones> index{}; // body bone -> skeleton entry
  // body bone -> V's own entry (not its shadow_ copy): the arms it aims with
  // from a seat (pose::IsAimingArm).
  std::array<std::uint32_t, pose::kBones> own{};
  float referenceHips = 1.f;
};
SourceMap g_source; // job threads, under g_sourceLock
// Our V aims its own gun from a seat (PoseSeatCombat), and how far its arms
// are its own bones' (pose::AimWeight; under g_sourceLock).
std::atomic_bool g_aimByHand{false};
float g_aimWeight = 0.f;
// Our V has its launcher out (PoseLauncher), and how long its right arm may
// be out to the side yet (pose::RestLeft; under g_sourceLock).
std::atomic_bool g_launcher{false};
// On a holocall with nothing else to do (PoseCall), and how far its sent pose is
// in the call's (pose::CallWeight; under g_sourceLock).
std::atomic_bool g_call{false};
float g_callWeight = 0.f;
float g_restLeft = 0.f;
std::mutex g_sourceLock;
std::chrono::steady_clock::time_point g_lastSend{};
std::atomic_bool g_warnedSource{false};

// The body bone's entry in V's skeleton: its shadow_ copy when there is one
// (the same pose without the first-person camera pull), else the bone itself.
bool MapSource(std::uintptr_t skeleton, SourceMap &map) {
  std::uint32_t count = 0;
  std::uintptr_t names = 0, reference = 0;
  if (!ReadAt(skeleton + kSkeletonCount, count) || !ReadAt(skeleton + kSkeletonNames, names) ||
      !ReadAt(skeleton + kSkeletonReference, reference) || count == 0 || count > kMaxBones)
    return false;
  std::vector<std::uint64_t> hashes(count);
  if (!CopyOut(reinterpret_cast<const void *>(names), hashes.data(), count * 8))
    return false;
  for (std::size_t bone = 0; bone < pose::kBones; ++bone) {
    const std::string name(pose::kBoneNames[bone]);
    const auto plain = RED4ext::CName(name.c_str()).hash;
    const auto shadow = RED4ext::CName(("shadow_" + name).c_str()).hash;
    int found = -1, foundPlain = -1;
    for (std::uint32_t i = 0; i < count; ++i) {
      if (hashes[i] == shadow)
        found = static_cast<int>(i);
      else if (hashes[i] == plain && foundPlain < 0)
        foundPlain = static_cast<int>(i);
    }
    if (found < 0)
      found = foundPlain;
    map.own[bone] = static_cast<std::uint32_t>(foundPlain >= 0 ? foundPlain : found);
    if (found < 0) {
      Once(g_warnedSource, "pose stream: V's skeleton has no {} ({} entries): not sent", name,
           count);
      return false;
    }
    map.index[bone] = static_cast<std::uint32_t>(found);
  }
  Transform hips{};
  if (!ReadAt(reference + map.index[pose::kHips] * sizeof(Transform), hips) ||
      !(hips.translation[2] > 0.3f && hips.translation[2] < 2.f))
    return false;
  map.referenceHips = hips.translation[2];
  return true;
}

void ReadSource(std::uintptr_t object) {
  const auto now = std::chrono::steady_clock::now();
  std::uintptr_t skeleton = 0, poseObject = 0, transforms = 0;
  std::uint64_t signature = 0;
  if (!ReadAt(object + kObjectSkeleton, skeleton) || !ReadAt(object + kObjectPose, poseObject) ||
      !ReadAt(poseObject, transforms) || !ReadAt(skeleton + kSkeletonSignature, signature))
    return;

  std::array<std::uint32_t, pose::kBones> index{}, own{};
  float referenceHips = 1.f, aimWeight = 0.f, callWeight = 0.f;
  bool restArm = false;
  {
    std::lock_guard _(g_sourceLock);
    if (now - g_lastSend < kSendInterval)
      return;
    const float since = std::min(std::chrono::duration<float>(now - g_lastSend).count(), 1.f);
    g_aimWeight = pose::AimWeight(g_aimWeight, g_aimByHand.load(std::memory_order_relaxed), since);
    aimWeight = g_aimWeight;
    g_restLeft = pose::RestLeft(g_restLeft, g_launcher.load(std::memory_order_relaxed), since);
    restArm = g_restLeft > 0.f;
    g_callWeight = pose::CallWeight(g_callWeight, g_call.load(std::memory_order_relaxed), since);
    callWeight = g_callWeight;
    if (g_source.skeleton != skeleton || g_source.signature != signature) {
      g_source = {};
      g_source.skeleton = skeleton;
      g_source.signature = signature;
      g_source.usable = MapSource(skeleton, g_source);
      log::Info("pose stream: V's skeleton {:#x} ({}), {}", skeleton, signature,
                g_source.usable ? "mapped" : "not usable");
    }
    if (!g_source.usable) {
      g_readSkips.fetch_add(1, std::memory_order_relaxed);
      return;
    }
    g_lastSend = now;
    index = g_source.index;
    own = g_source.own;
    referenceHips = g_source.referenceHips;
  }

  std::array<proto::Quat, pose::kBones> model{};
  std::array<proto::Vec3, pose::kBones> places{};
  for (std::size_t bone = 0; bone < pose::kBones; ++bone) {
    Transform t{};
    if (!ReadAt(transforms + index[bone] * sizeof(Transform), t)) {
      g_readSkips.fetch_add(1, std::memory_order_relaxed);
      return;
    }
    model[bone] = {t.rotation[0], t.rotation[1], t.rotation[2], t.rotation[3]};
    places[bone] = {t.translation[0], t.translation[1], t.translation[2]};
  }
  const auto &hips = places[pose::kHips];
  if (aimWeight > 0.f) {
    // Aiming from a seat: the arms that hold and aim the gun are V's own
    // (its shadow's rest on the door), each in its own model direction.
    auto view = model;
    for (std::size_t bone = 0; bone < pose::kBones; ++bone) {
      if (!pose::IsAimingArm(bone))
        continue;
      Transform t{};
      if (!ReadAt(transforms + own[bone] * sizeof(Transform), t)) {
        g_readSkips.fetch_add(1, std::memory_order_relaxed);
        return;
      }
      view[bone] = {t.rotation[0], t.rotation[1], t.rotation[2], t.rotation[3]};
    }
    pose::AimArms(model, view, aimWeight);
  }
  auto sent = pose::FromModel(model, hips, referenceHips);
  if (restArm)
    pose::RestRightArm(sent);
  if (callWeight > 0.f) {
    // The pose that goes out alone: our own V's body, in our mirror or our photo
    // mode, is not touched.
    static const int leftArm = pose::BoneIndex("LeftArm"), rightArm = pose::BoneIndex("RightArm"),
                     elbow = pose::BoneIndex("RightForeArm"), wrist = pose::BoneIndex("RightHand"),
                     head = pose::BoneIndex("Head");
    const auto at = [&places](int bone) { return places[static_cast<std::size_t>(bone)]; };
    pose::HoldCall(sent, {at(leftArm), at(rightArm), at(elbow), at(wrist), at(head)}, callWeight);
  }
  if (g_ownBehind.load(std::memory_order_acquire) != 0) {
    // Behind a rider: the look its body has no part in (pillion::LookAside).
    std::lock_guard _(g_ownViewLock);
    if (g_ownView.weight > 0.f)
      pillion::LookAside(sent, g_ownView.body, g_ownView.look, g_ownView.weight);
  }
  Runtime::Get().SubmitLocalPose(pose::Pack(sent));
  g_reads.fetch_add(1, std::memory_order_relaxed);
  {
    std::lock_guard _(g_hipsLock);
    g_hipsRead.Note(hips.x, hips.y, hips.z);
  }
}

// ---- the read side, scene actors: an NPC's skeleton, mapped the same way ----

struct ActorSource {
  std::atomic<std::uintptr_t> object{0};
  std::atomic<std::uint32_t> npc{0};
  // Its skeleton is not the humanoid body: read by its rig instead (below).
  std::atomic_bool otherRig{false};
  std::mutex lock; // the rest: job threads
  SourceMap map;
  std::chrono::steady_clock::time_point lastSend{};
};
std::array<ActorSource, kMaxActors> g_actorSources;
std::atomic_int g_actorSourceCount{0}; // 0: the job detour looks at no table

void ReadActor(ActorSource &source, std::uintptr_t object) {
  const auto npc = source.npc.load(std::memory_order_acquire);
  const auto now = std::chrono::steady_clock::now();
  std::uintptr_t skeleton = 0, poseObject = 0, transforms = 0;
  std::uint64_t signature = 0;
  if (npc == 0 || !ReadAt(object + kObjectSkeleton, skeleton) ||
      !ReadAt(object + kObjectPose, poseObject) || !ReadAt(poseObject, transforms) ||
      !ReadAt(skeleton + kSkeletonSignature, signature))
    return;

  std::array<std::uint32_t, pose::kBones> index{};
  float referenceHips = 1.f;
  {
    std::lock_guard _(source.lock);
    if (now - source.lastSend < kSendInterval)
      return;
    if (source.map.skeleton != skeleton || source.map.signature != signature) {
      source.map = {};
      source.map.skeleton = skeleton;
      source.map.signature = signature;
      source.map.usable = MapSource(skeleton, source.map);
      log::Info("pose stream: actor {}'s skeleton {:#x} ({}), {}", npc, skeleton, signature,
                source.map.usable ? "mapped" : "not a body the stream knows: not sent");
      source.otherRig.store(!source.map.usable, std::memory_order_release);
    }
    if (!source.map.usable) {
      g_actorSkips.fetch_add(1, std::memory_order_relaxed);
      return;
    }
    source.lastSend = now;
    index = source.map.index;
    referenceHips = source.map.referenceHips;
  }

  std::array<proto::Quat, pose::kBones> model{};
  proto::Vec3 hips{};
  for (std::size_t bone = 0; bone < pose::kBones; ++bone) {
    Transform t{};
    if (!ReadAt(transforms + index[bone] * sizeof(Transform), t)) {
      g_actorSkips.fetch_add(1, std::memory_order_relaxed);
      return;
    }
    model[bone] = {t.rotation[0], t.rotation[1], t.rotation[2], t.rotation[3]};
    if (bone == pose::kHips)
      hips = {t.translation[0], t.translation[1], t.translation[2]};
  }
  Runtime::Get().SubmitActorPose(npc, pose::Pack(pose::FromModel(model, hips, referenceHips)));
  g_actorReads.fetch_add(1, std::memory_order_relaxed);
}

// alone: nothing: it only reads, and only a source or an actor a session named.
void DetourJob(void *object, void *params) {
  g_originalJob(object, params);
  const auto address = reinterpret_cast<std::uintptr_t>(object);
  const auto source = g_sourceObject.load(std::memory_order_acquire);
  if (source != 0 && address == source) {
    const Perf::Scope timed(Work::PoseRead);
    ReadSource(source);
  } else if (g_actorSourceCount.load(std::memory_order_acquire) > 0)
    for (auto &actor : g_actorSources)
      if (actor.object.load(std::memory_order_acquire) == address) {
        ReadActor(actor, address);
        break;
      }
}

// ---- the write side: a puppet's rig ----

struct TargetMap {
  std::uintptr_t rig = 0;
  bool checked = false, usable = false;
  std::uint32_t count = 0;
  std::array<int, pose::kBones> index{}; // body bone -> rig bone, -1 none
  float referenceHips = 1.f;
  float forearm = 0.f; // LeftHand's distance from LeftForeArm in the reference
  // WeaponLeft's and WeaponRight's rest grip off their hands (the rig's
  // reference, in the hand's frame), written on a puppet with the
  // rotations: the gun sits in the hand the body is drawn with.
  std::array<int, 2> weapon{-1, -1};
  std::array<proto::Vec3, 2> grip{};
  pillion::Body body{}; // its bones at rest, for a body behind a rider
  bool behind = false;  // `body` read
  // V's own rig: the joint its first-person camera hangs on (the slot
  // `camera` of player_*_fpp.ent), the one above it whose place we write (the
  // look's target hangs there too), the head, and the camera from the head
  // in the reference pose. -1: a rig with no camera.
  int eyes = -1, eyesFrom = -1, head = -1;
  proto::Vec3 eyesRest{};
};
std::mutex g_targetLock;
std::vector<TargetMap> g_targets;

// A bone of a sampled pose in model space: up the rig's parents. False: a
// chain that does not end.
struct Placed {
  proto::Vec3 at{};
  proto::Quat turn{};
};
bool PlaceOf(const std::int16_t *parents, const Transform *bones, std::uint32_t count, int bone,
             Placed &out) {
  out = {};
  for (std::uint32_t steps = 0; steps < count; ++steps) {
    if (bone < 0)
      return true;
    if (static_cast<std::uint32_t>(bone) >= count)
      return false;
    const auto &t = bones[bone].translation, &r = bones[bone].rotation;
    const auto turn = pose::Normalized({r[0], r[1], r[2], r[3]});
    // (pose::LocalOffset takes a point into a frame; the frame's inverse
    // brings it out)
    const auto carried = pose::LocalOffset({}, pose::Conjugate(turn), out.at);
    out.at = {t[0] + carried.x, t[1] + carried.y, t[2] + carried.z};
    out.turn = pose::Normalized(pose::Multiply(turn, out.turn));
    std::int16_t parent = -1;
    if (!CopyOut(&parents[bone], &parent, sizeof(parent)))
      return false;
    bone = parent;
  }
  return false;
}

bool MapTarget(std::uintptr_t rigAddress, TargetMap &map) {
  if (!IsRig(rigAddress))
    return false;
  const auto *rig = reinterpret_cast<const RED4ext::anim::Rig *>(rigAddress);
  const auto &names = rig->boneNames;
  const auto &reference = rig->referencePoseMS;
  if (names.Size() == 0 || names.Size() > kMaxBones || reference.Size() != names.Size())
    return false;
  map.count = names.Size();
  int mapped = 0;
  for (std::size_t bone = 0; bone < pose::kBones; ++bone) {
    const std::string name(pose::kBoneNames[bone]);
    const RED4ext::CName wanted(name.c_str());
    map.index[bone] = -1;
    for (std::uint32_t i = 0; i < names.Size(); ++i)
      if (names[i] == wanted) {
        map.index[bone] = static_cast<int>(i);
        ++mapped;
        break;
      }
  }
  const int hips = map.index[pose::kHips];
  const int forearm = map.index[pose::BoneIndex("LeftForeArm")];
  const int hand = map.index[pose::BoneIndex("LeftHand")];
  if (hips < 0 || forearm < 0 || hand < 0)
    return false;
  map.referenceHips = reference[hips].Translation.Z;
  for (std::size_t side = 0; side < 2; ++side) {
    const auto bone =
        static_cast<std::size_t>(pose::BoneIndex(side == 0 ? "WeaponLeft" : "WeaponRight"));
    const int weapon = map.index[bone];
    const int parent = map.index[static_cast<std::size_t>(pose::kParents[bone])];
    if (weapon < 0 || parent < 0)
      return false;
    const auto &w = reference[weapon].Translation, &h = reference[parent].Translation;
    const auto &r = reference[parent].Rotation;
    map.weapon[side] = weapon;
    map.grip[side] = pose::LocalOffset({h.X, h.Y, h.Z}, {r.i, r.j, r.k, r.r}, {w.X, w.Y, w.Z});
  }
  map.body.hips = map.referenceHips;
  map.behind = mapped == static_cast<int>(pose::kBones) && rig->referencePoseLS;
  for (std::size_t bone = 0; map.behind && bone < pose::kBones; ++bone) {
    std::remove_cvref_t<decltype(rig->referencePoseLS[0])> t{};
    if (!CopyOut(&rig->referencePoseLS[map.index[bone]], &t, sizeof(t))) {
      map.behind = false;
      break;
    }
    map.body.offset[bone] = {t.Translation.X, t.Translation.Y, t.Translation.Z};
    map.body.rest[bone] = {t.Rotation.i, t.Rotation.j, t.Rotation.k, t.Rotation.r};
  }
  const auto named = [&](const char *name) {
    const RED4ext::CName wanted(name);
    for (std::uint32_t i = 0; i < names.Size(); ++i)
      if (names[i] == wanted)
        return static_cast<int>(i);
    return -1;
  };
  map.eyes = named("Torso_fppCamera_Aim_JNT");
  map.eyesFrom = named("Torso_fppCamera_Control_GRP");
  map.head = map.index[pose::BoneIndex("Head")];
  if (map.eyes >= 0 && map.eyesFrom >= 0 && map.head >= 0) {
    const auto &eye = reference[map.eyes].Translation, &head = reference[map.head].Translation;
    map.eyesRest = {eye.X - head.X, eye.Y - head.Y, eye.Z - head.Z};
    // The rig's parents are as measured: up them, the reference's own local
    // places come to its model ones. Else V keeps the clip's eyes.
    static_assert(sizeof(*rig->referencePoseLS) == sizeof(Transform));
    std::vector<Transform> rest(names.Size());
    bool parented = rig->parentIndices && rig->referencePoseLS &&
                    CopyOut(rig->referencePoseLS, rest.data(), rest.size() * sizeof(Transform));
    for (const int bone : {map.head, map.eyes}) {
      Placed at;
      const auto &want = reference[bone].Translation;
      parented = parented && PlaceOf(rig->parentIndices, rest.data(), names.Size(), bone, at) &&
                 std::hypot(at.at.x - want.X, at.at.y - want.Y, at.at.z - want.Z) < 0.02f;
    }
    if (!parented) {
      map.eyes = -1;
      log::Error("pose stream: rig {:#x}: its bones' parents are not as measured: V's eyes stay "
                 "where the clip has them behind a rider",
                 rigAddress);
    }
  } else {
    map.eyes = -1;
  }
  const auto &a = reference[forearm].Translation, &b = reference[hand].Translation;
  map.forearm =
      std::sqrt((a.X - b.X) * (a.X - b.X) + (a.Y - b.Y) * (a.Y - b.Y) + (a.Z - b.Z) * (a.Z - b.Z));
  log::Info("pose stream: puppet rig {:#x}: {} bones, {} of {} body bones, hips {:.3f} m, "
            "seated weapon grips {:.3f} / {:.3f} m off the hands",
            rigAddress, names.Size(), mapped, pose::kBones, map.referenceHips,
            std::hypot(map.grip[0].x, map.grip[0].y, map.grip[0].z),
            std::hypot(map.grip[1].x, map.grip[1].y, map.grip[1].z));
  return mapped == static_cast<int>(pose::kBones) && map.referenceHips > 0.3f;
}

// The sampled pose must be the rig's, in local space: its bone count is the
// rig's, and LeftHand sits a forearm's length from its parent (in model space
// it would be a metre from the root).
bool CheckSampled(const TargetMap &map, const Transform *bones, std::uint32_t count) {
  if (count != map.count)
    return false;
  const auto &hand = bones[map.index[pose::BoneIndex("LeftHand")]].translation;
  const float length = std::sqrt(hand[0] * hand[0] + hand[1] * hand[1] + hand[2] * hand[2]);
  const bool local = std::abs(length - map.forearm) < 0.25f * map.forearm;
  log::Info("pose stream: sampled pose of {} bones, LeftHand {:.3f} m from its parent (forearm "
            "{:.3f}): {}",
            count, length, map.forearm, local ? "local space, writes on" : "NOT local space, off");
  return local;
}

std::atomic_bool g_warnedTarget{false};

// `remote` written into the sampled pose of a body rig's root instance.
// False: not written (the rig does not take poses, or a lower level of detail).
// `onto`: what it writes to (a scene actor's proxy, a puppet on foot or seated).
// `hold`: a body behind a rider holds it; `remote` null, over the pose the
// graph hands over (the game's own clip as it gets on or off).
enum class Onto { Actor, Foot, Seated, SeatedOwnHips };
bool WritePose(const pose::Pose *streamed, std::uintptr_t instance, void *sampled,
               Onto onto = Onto::Actor, const Hold &hold = {}) {
  std::uintptr_t rig = 0, bonesAddress = 0;
  std::uint32_t count = 0;
  const auto base = reinterpret_cast<std::uintptr_t>(sampled);
  if (!ReadAt(instance + kInstanceRig, rig) || !ReadAt(base + kSampledCount, count) ||
      !ReadAt(base + kSampledBones, bonesAddress) || count == 0 || count > kMaxBones ||
      bonesAddress < 0x10000 || (bonesAddress & 0xF) != 0)
    return false;
  auto *bones = reinterpret_cast<Transform *>(bonesAddress);

  TargetMap map;
  {
    std::lock_guard _(g_targetLock);
    TargetMap *found = nullptr;
    for (auto &target : g_targets)
      if (target.rig == rig)
        found = &target;
    if (!found) {
      g_targets.push_back({});
      found = &g_targets.back();
      found->rig = rig;
      found->usable = MapTarget(rig, *found);
    }
    // Checked on a full pose: a far puppet may be sampled with fewer bones.
    if (found->usable && !found->checked && count == found->count) {
      found->checked = true;
      found->usable = CheckSampled(*found, bones, count);
    }
    map = *found;
  }
  if (!map.usable) {
    Once(g_warnedTarget, "pose stream: a puppet's rig does not take poses (see above)");
    return false;
  }
  if (!map.checked || count != map.count)
    return false; // a lower level of detail

  pose::Pose remote;
  if (streamed) {
    remote = *streamed;
  } else {
    for (std::size_t bone = 0; bone < pose::kBones; ++bone) {
      const auto &r = bones[map.index[bone]].rotation;
      remote.local[bone] = pose::Normalized({r[0], r[1], r[2], r[3]});
    }
    const auto &at = bones[map.index[pose::kHips]].translation;
    const float scale = 1.f / map.referenceHips;
    remote.hips = {at[0] * scale, at[1] * scale, at[2] * scale};
  }
  if (hold.over && map.behind)
    hold.over->store(pillion::LegOver(remote, map.body), std::memory_order_relaxed);
  if (hold.weight > 0.f && map.behind) {
    if (!streamed && instance == g_ownBehind.load(std::memory_order_acquire)) {
      const auto rider = pillion::RiderAhead(hold.seat);
      std::lock_guard _(g_ownViewLock);
      g_ownView.rider = rider;
      g_ownView.body = map.body;
    }
    pillion::SitBehind(remote, map.body, hold.seat, hold.weight, hold.alone, hold.look);
  }

  for (std::size_t bone = 0; bone < pose::kBones; ++bone) {
    if (!pose::IsSent(bone))
      continue;
    const auto &q = remote.local[bone];
    auto &out = bones[map.index[bone]];
    out.rotation[0] = q.i;
    out.rotation[1] = q.j;
    out.rotation[2] = q.k;
    out.rotation[3] = q.r;
  }
  // The trunk's and the limbs' own lengths behind a rider: the clip V is held
  // on there shortens its spine by up to 0.12 m a bone, to keep its chest out
  // of its own picture over the handlebars.
  if (hold.weight > 0.f && map.behind) {
    static const auto body = [] {
      std::array<bool, pose::kBones> under{};
      for (std::size_t bone = 0; bone < pose::kBones; ++bone) {
        const int up = pose::kParents[bone];
        under[bone] = up == pose::kHips || (up >= 0 && under[static_cast<std::size_t>(up)]);
      }
      return under;
    }();
    const float t = std::min(hold.weight, 1.f);
    for (std::size_t bone = 0; bone < pose::kBones; ++bone) {
      if (!body[bone])
        continue;
      auto &at = bones[map.index[bone]].translation;
      const auto &rest = map.body.offset[bone];
      at[0] += (rest.x - at[0]) * t;
      at[1] += (rest.y - at[1]) * t;
      at[2] += (rest.z - at[2]) * t;
    }
  }
  auto &hips = bones[map.index[pose::kHips]].translation;
  if (onto != Onto::SeatedOwnHips) {
    hips[0] = remote.hips.x * map.referenceHips;
    hips[1] = remote.hips.y * map.referenceHips;
  }
  hips[2] = remote.hips.z * map.referenceHips;
  if (onto == Onto::Seated || onto == Onto::SeatedOwnHips) {
    // A seated V's weapon bones at their rest grip: the puppet's own graph
    // moves them off the hand in a seat (0.42 m, gunfight-29, 2026-12-23).
    // On foot its graph holds them in the hand (0.08 m) and is kept.
    for (std::size_t side = 0; side < 2; ++side) {
      auto &grip = bones[map.weapon[side]].translation;
      grip[0] = map.grip[side].x;
      grip[1] = map.grip[side].y;
      grip[2] = map.grip[side].z;
    }
  }
  if (onto != Onto::Actor) {
    std::lock_guard _(g_hipsLock);
    (onto == Onto::Foot ? g_hipsWritten : g_hipsSeated).Note(hips[0], hips[1], hips[2]);
  }
  return true;
}

void WritePuppet(std::uint32_t player, std::uintptr_t instance, void *sampled) {
  pose::Pose remote;
  const auto onto = !Runtime::Get().PlacementOf(player).seated          ? Onto::Foot
                    : g_seatedHips.load(std::memory_order_relaxed) == 1 ? Onto::SeatedOwnHips
                                                                        : Onto::Seated;
  const auto hold = HoldOf(player);
  const bool streamed = Runtime::Get().PoseOf(player, remote);
  // (no pose while the game's own clip gets it on or off the bike: its hands
  // and knees go to the rider, or leave it, over that clip)
  if (!streamed && (hold.weight > 0.f || hold.over))
    WritePose(nullptr, instance, sampled, Onto::Foot, hold);
  if (streamed && WritePose(&remote, instance, sampled, onto, hold))
    g_writes.fetch_add(1, std::memory_order_relaxed);
  else // no pose for the player yet, or a reduced level of detail
    g_writeMisses.fetch_add(1, std::memory_order_relaxed);
}

// Our own V's eyes behind a rider: the camera's joint to where its head now
// is (pillion::EyesToHead), in the pose the graph hands over, so that the
// game's own camera, look and shake start from there.
void MoveEyes(const TargetMap &map, Transform *bones, float weight) {
  const auto *rig = reinterpret_cast<const RED4ext::anim::Rig *>(map.rig);
  const auto *parents = rig->parentIndices;
  std::int16_t above = -1;
  Placed head, eyes, hangs;
  if (map.eyes < 0 || !parents || !CopyOut(&parents[map.eyesFrom], &above, sizeof(above)) ||
      !PlaceOf(parents, bones, map.count, map.head, head) ||
      !PlaceOf(parents, bones, map.count, map.eyes, eyes) ||
      !PlaceOf(parents, bones, map.count, above, hangs))
    return;
  const auto move = pillion::EyesToHead(eyes.at, head.at, map.eyesRest, hangs.turn, weight);
  auto &at = bones[map.eyesFrom].translation;
  at[0] += move.x;
  at[1] += move.y;
  at[2] += move.z;
  std::lock_guard _(g_ownViewLock);
  g_ownView.meant = {head.at.x + map.eyesRest.x, head.at.y + map.eyesRest.y,
                     head.at.z + map.eyesRest.z};
  g_ownView.weight = weight;
}

// Our own V behind a rider: its hands and knees to the rider, over the
// game's own pose of it, and its eyes to its head.
void WriteOwn(std::uintptr_t instance, void *sampled) {
  auto hold = HoldOf(kOurV);
  if (hold.weight > 0.f) {
    std::lock_guard _(g_ownViewLock);
    g_ownView.look =
        pillion::EaseLook(g_ownView.look, g_ownLook.load(std::memory_order_relaxed), hold.since);
    hold.look = g_ownView.look;
  }
  const int arms = g_ownArms.load(std::memory_order_relaxed);
  if (!(hold.weight > 0.f))
    ForgetOwnView();
  if (!(hold.weight > 0.f || hold.over) || arms == 1 ||
      !WritePose(nullptr, instance, sampled, Onto::Foot, hold) || !(hold.weight > 0.f))
    return;
  static const int left = pose::BoneIndex("LeftArm"), right = pose::BoneIndex("RightArm");
  std::uintptr_t rig = 0, address = 0;
  if (!ReadAt(instance + kInstanceRig, rig) ||
      !ReadAt(reinterpret_cast<std::uintptr_t>(sampled) + kSampledBones, address))
    return;
  TargetMap map;
  {
    std::lock_guard _(g_targetLock);
    for (const auto &target : g_targets)
      if (target.rig == rig)
        map = target;
  }
  if (!map.usable)
    return;
  auto *bones = reinterpret_cast<Transform *>(address);
  MoveEyes(map, bones, hold.weight);
  if (arms == 2)
    for (const int arm : {left, right}) {
      auto &scale = bones[map.index[arm]].scale;
      scale[0] = scale[1] = scale[2] = 0.001f;
    }
}

// A scene actor's proxy: the host's pose of that NPC while its stream lasts.
bool WriteActor(std::uint32_t npc, std::uintptr_t instance, void *sampled) {
  pose::Pose remote;
  if (Runtime::Get().ActorPoseOf(npc, remote) && WritePose(&remote, instance, sampled)) {
    g_actorWrites.fetch_add(1, std::memory_order_relaxed);
    return true;
  }
  g_actorMisses.fetch_add(1, std::memory_order_relaxed);
  return false;
}

// ---- other rigs: a face, a body that is not the humanoid one ----

constexpr std::size_t kMaxRigs = 40;
constexpr auto kRigReadInterval = std::chrono::microseconds(40'000); // 25 a second at most

// One graph instance read (host) or written (guest), whole rig.
struct RigSlot {
  std::atomic<std::uintptr_t> instance{0};
  std::atomic<std::uint32_t> npc{0};
  std::atomic<std::uint8_t> part{0};
  std::atomic_bool source{false};
  std::mutex lock;           // the rest: job threads; the game thread when it rebinds
  std::uintptr_t mapped = 0; // the anim::Rig the fields below are of
  bool usable = false;
  std::uint32_t hash = 0;
  std::shared_ptr<const std::vector<rig::Bone>> reference;
  std::vector<std::uint8_t> skip; // Root, Trajectory: the entity is placed by its NPC states
  std::vector<rig::Bone> scratch;
  std::chrono::steady_clock::time_point lastRead{};
  // Its float tracks (a face's): the rig's track names' hash and reference
  // values; none when the rig has none.
  std::uint32_t trackHash = 0;
  std::shared_ptr<const std::vector<float>> trackReference;
  std::vector<float> trackScratch;
};
std::array<RigSlot, kMaxRigs> g_rigSlots;
std::atomic_int g_rigCount{0}; // 0: the commit detour looks at no table
std::atomic_uint64_t g_rigReads{0}, g_rigWrites{0}, g_rigBones{0};

RigSlot *RigSlotOf(std::uintptr_t instance) {
  for (auto &slot : g_rigSlots)
    if (slot.instance.load(std::memory_order_acquire) == instance)
      return &slot;
  return nullptr;
}

// The rig's bones by name and its reference pose, local space. Under the
// slot's lock.
bool MapRig(std::uintptr_t rigAddress, RigSlot &slot) {
  if (!IsRig(rigAddress))
    return false;
  const auto *resource = reinterpret_cast<const RED4ext::anim::Rig *>(rigAddress);
  const auto &names = resource->boneNames;
  const auto count = names.Size();
  if (count == 0 || count > proto::kMaxRigBones || !resource->referencePoseLS)
    return false;
  std::vector<std::uint64_t> hashes(count);
  auto reference = std::make_shared<std::vector<rig::Bone>>(count);
  slot.skip.assign(count, 0);
  for (std::uint32_t i = 0; i < count; ++i) {
    hashes[i] = names[i].hash;
    const auto &t = resource->referencePoseLS[i];
    (*reference)[i] = {{t.Translation.X, t.Translation.Y, t.Translation.Z},
                       {t.Rotation.i, t.Rotation.j, t.Rotation.k, t.Rotation.r}};
    if (names[i] == RED4ext::CName("Root") || names[i] == RED4ext::CName("Trajectory"))
      slot.skip[i] = 1;
  }
  slot.hash = rig::RigHash(hashes);
  slot.reference = std::move(reference);
  slot.trackHash = 0;
  slot.trackReference.reset();
  const auto &trackNames = resource->trackNames;
  const auto &trackValues = resource->referenceTracks;
  if (trackNames.Size() > 0 && trackNames.Size() <= proto::kMaxRigTracks &&
      trackValues.Size() == trackNames.Size()) {
    std::vector<std::uint64_t> trackHashes(trackNames.Size());
    auto values = std::make_shared<std::vector<float>>(trackNames.Size());
    for (std::uint32_t i = 0; i < trackNames.Size(); ++i) {
      trackHashes[i] = trackNames[i].hash;
      (*values)[i] = trackValues[i];
    }
    slot.trackHash = rig::RigHash(trackHashes);
    slot.trackReference = std::move(values);
  }
  return true;
}

// A face's float tracks at the commit: 0 not checked yet, 1 used, 2 off (the
// first sampled face did not match its rig: logged once).
std::atomic_int g_faceTracks{0};
std::atomic_uint64_t g_trackReads{0}, g_trackWrites{0};

// The first full sampled face decides: its track count is its rig's, the
// pointer is one, and every value is a number of a track's size.
bool FaceTracksOk(const RigSlot &slot, std::uintptr_t tracks, std::uint32_t count) {
  const auto expected = slot.trackReference->size();
  std::vector<float> values(expected);
  bool ok = count == expected && tracks >= 0x10000 && (tracks & 0x3) == 0 &&
            CopyOut(reinterpret_cast<const void *>(tracks), values.data(), expected * 4);
  for (std::size_t i = 0; ok && i < expected; ++i)
    ok = std::isfinite(values[i]) && std::abs(values[i]) < 64.f;
  log::Info("pose stream: a sampled face has {} float tracks at {:#x} (its rig {}): {}", count,
            tracks, expected, ok ? "face tracks on" : "NOT the measured layout, face tracks off");
  return ok;
}

// The float tracks of a slot's sampled face, when they are its rig's.
float *FaceTracks(RigSlot &slot, void *sampled) {
  if (slot.part.load(std::memory_order_acquire) != proto::kRigFace || !slot.trackReference ||
      g_faceTracks.load(std::memory_order_acquire) == 2)
    return nullptr;
  std::uint32_t count = 0;
  std::uintptr_t tracks = 0;
  const auto base = reinterpret_cast<std::uintptr_t>(sampled);
  if (!ReadAt(base + kSampledTrackCount, count) || !ReadAt(base + kSampledTracks, tracks))
    return nullptr;
  if (g_faceTracks.load(std::memory_order_acquire) == 0) {
    int unchecked = 0;
    if (g_faceTracks.compare_exchange_strong(unchecked, 3)) { // 3: this thread checks
      g_faceTracks.store(FaceTracksOk(slot, tracks, count) ? 1 : 2, std::memory_order_release);
    }
  }
  if (g_faceTracks.load(std::memory_order_acquire) != 1 || count != slot.trackReference->size() ||
      tracks < 0x10000 || (tracks & 0x3) != 0)
    return nullptr;
  return reinterpret_cast<float *>(tracks);
}

// The sampled pose of a slot's instance: its bones, when it is the whole rig.
Transform *RigBones(RigSlot &slot, std::uintptr_t instance, void *sampled, std::uint32_t &count) {
  std::uintptr_t address = 0, bonesAddress = 0;
  const auto base = reinterpret_cast<std::uintptr_t>(sampled);
  if (!ReadAt(instance + kInstanceRig, address) || !ReadAt(base + kSampledCount, count) ||
      !ReadAt(base + kSampledBones, bonesAddress) || address == 0 || count == 0 ||
      count > proto::kMaxRigBones || bonesAddress < 0x10000 || (bonesAddress & 0xF) != 0)
    return nullptr;
  if (slot.mapped != address) {
    slot.mapped = address;
    slot.usable = MapRig(address, slot);
    log::Info("pose stream: npc {}'s {} rig {:#x}: {} bones, {}", slot.npc.load(),
              slot.part.load() == proto::kRigFace ? "face" : "body", address,
              slot.reference ? slot.reference->size() : 0, slot.usable ? "mapped" : "not usable");
  }
  // A far character is sampled with fewer bones: nothing then.
  if (!slot.usable || !slot.reference || count != slot.reference->size())
    return nullptr;
  return reinterpret_cast<Transform *>(bonesAddress);
}

bool ActorIsOtherRig(std::uint32_t npc);

// Host: the rig's pose as its graph hands it over, for the guests.
void ReadRig(RigSlot &slot, std::uintptr_t instance, void *sampled) {
  const auto npc = slot.npc.load(std::memory_order_acquire);
  const auto part = slot.part.load(std::memory_order_acquire);
  // A body is read this way only when it is not the humanoid one.
  if (npc == 0 || (part == proto::kRigBody && !ActorIsOtherRig(npc)))
    return;
  const std::unique_lock guard(slot.lock, std::try_to_lock);
  if (!guard.owns_lock())
    return;
  const auto now = std::chrono::steady_clock::now();
  if (now - slot.lastRead < kRigReadInterval)
    return;
  std::uint32_t count = 0;
  const auto *bones = RigBones(slot, instance, sampled, count);
  if (!bones)
    return;
  slot.lastRead = now;
  std::vector<Transform> raw(count);
  if (!CopyOut(bones, raw.data(), count * sizeof(Transform)))
    return;
  std::vector<rig::Bone> pose(count);
  for (std::uint32_t i = 0; i < count; ++i)
    pose[i] = slot.skip[i]
                  ? (*slot.reference)[i]
                  : rig::Bone{{raw[i].translation[0], raw[i].translation[1], raw[i].translation[2]},
                              {raw[i].rotation[0], raw[i].rotation[1], raw[i].rotation[2],
                               raw[i].rotation[3]}};
  Runtime::RigSample sample{npc, part, slot.hash, slot.reference, std::move(pose)};
  if (const auto *tracks = FaceTracks(slot, sampled)) {
    std::vector<float> values(slot.trackReference->size());
    if (CopyOut(tracks, values.data(), values.size() * sizeof(float))) {
      sample.trackHash = slot.trackHash;
      sample.trackReference = slot.trackReference;
      sample.tracks = std::move(values);
      g_trackReads.fetch_add(1, std::memory_order_relaxed);
    }
  }
  Runtime::Get().SubmitRigPose(std::move(sample));
  g_rigReads.fetch_add(1, std::memory_order_relaxed);
}

// Guest: what the host said of the rig's bones, over the rig's own pose.
bool WriteRig(RigSlot &slot, std::uintptr_t instance, void *sampled) {
  const auto npc = slot.npc.load(std::memory_order_acquire);
  if (npc == 0)
    return false;
  const std::unique_lock guard(slot.lock, std::try_to_lock);
  if (!guard.owns_lock())
    return false;
  std::uint32_t count = 0;
  auto *bones = RigBones(slot, instance, sampled, count);
  if (!bones)
    return false;
  slot.scratch.resize(count);
  for (std::uint32_t i = 0; i < count; ++i)
    slot.scratch[i] = {
        {bones[i].translation[0], bones[i].translation[1], bones[i].translation[2]},
        {bones[i].rotation[0], bones[i].rotation[1], bones[i].rotation[2], bones[i].rotation[3]}};
  // Its float tracks first: the face may solve its joints from them.
  bool tracksWritten = false;
  if (auto *tracks = FaceTracks(slot, sampled)) {
    slot.trackScratch.resize(slot.trackReference->size());
    if (CopyOut(tracks, slot.trackScratch.data(), slot.trackScratch.size() * sizeof(float)) &&
        Runtime::Get().ApplyRigTracks(npc, slot.part.load(), slot.trackHash, *slot.trackReference,
                                      slot.trackScratch) > 0 &&
        CopyOut(slot.trackScratch.data(), tracks, slot.trackScratch.size() * sizeof(float))) {
      tracksWritten = true;
      g_trackWrites.fetch_add(1, std::memory_order_relaxed);
    }
  }
  const auto written =
      Runtime::Get().ApplyRigPose(npc, slot.part.load(), slot.hash, *slot.reference, slot.scratch);
  if (written == 0)
    return tracksWritten;
  for (std::uint32_t i = 0; i < count; ++i) {
    if (slot.skip[i])
      continue;
    const auto &bone = slot.scratch[i];
    bones[i].translation[0] = bone.translation.x;
    bones[i].translation[1] = bone.translation.y;
    bones[i].translation[2] = bone.translation.z;
    bones[i].rotation[0] = bone.rotation.i;
    bones[i].rotation[1] = bone.rotation.j;
    bones[i].rotation[2] = bone.rotation.k;
    bones[i].rotation[3] = bone.rotation.r;
  }
  g_rigWrites.fetch_add(1, std::memory_order_relaxed);
  g_rigBones.fetch_add(written, std::memory_order_relaxed);
  return true;
}

void CommitRig(std::uintptr_t address, void *sampled) {
  if (g_rigCount.load(std::memory_order_acquire) <= 0)
    return;
  if (auto *slot = RigSlotOf(address)) {
    if (slot->source.load(std::memory_order_acquire))
      ReadRig(*slot, address, sampled);
    else
      WriteRig(*slot, address, sampled);
  }
}

// ---- a partner's mantis blades (tandem/blades.hpp) ----

// The graph instance of the blades on one puppet, and where its rig has
// their bones. Written on the game thread with the instance off and under the
// lock; a commit that finds the lock taken leaves that frame as it is.
struct BladeSlot {
  std::atomic<std::uintptr_t> instance{0};
  std::atomic<std::uint32_t> player{0};
  std::mutex lock;
  std::uintptr_t rigAt = 0; // the anim::Rig the rest is of
  std::uint32_t count = 0;  // its bones
  std::array<std::uint32_t, blades::kBones.size()> at{};
  std::array<rig::Bone, blades::kBones.size()> out{};
  bool said = false;
};
std::array<BladeSlot, 8> g_blades;
std::atomic_int g_bladeCount{0}; // 0: the commit detour looks at no table

// Its rig is the mantis blades' (every bone by name): where they are and
// their reference pose.
bool MapBlades(std::uintptr_t address, BladeSlot &slot) {
  if (!IsRig(address))
    return false;
  const auto *resource = reinterpret_cast<const RED4ext::anim::Rig *>(address);
  const auto &names = resource->boneNames;
  if (names.Size() == 0 || names.Size() > kMaxBones || !resource->referencePoseLS)
    return false;
  for (std::size_t b = 0; b < blades::kBones.size(); ++b) {
    const RED4ext::CName wanted(blades::kBones[b].data());
    std::uint32_t i = 0;
    while (i < names.Size() && names[i] != wanted)
      ++i;
    if (i == names.Size())
      return false;
    const auto &t = resource->referencePoseLS[i];
    slot.at[b] = i;
    slot.out[b] = {{t.Translation.X, t.Translation.Y, t.Translation.Z},
                   {t.Rotation.i, t.Rotation.j, t.Rotation.k, t.Rotation.r}};
  }
  slot.rigAt = address;
  slot.count = names.Size();
  return true;
}

void CommitBlades(std::uintptr_t instance, void *sampled) {
  if (g_bladeCount.load(std::memory_order_acquire) <= 0)
    return;
  for (auto &slot : g_blades) {
    if (slot.instance.load(std::memory_order_acquire) != instance)
      continue;
    const Perf::Scope timed(Work::PoseWrite);
    const std::unique_lock guard(slot.lock, std::try_to_lock);
    std::uintptr_t rigAddress = 0, bonesAddress = 0;
    std::uint32_t count = 0;
    const auto base = reinterpret_cast<std::uintptr_t>(sampled);
    // Another rig at the same address (its item gone), or a far body sampled
    // with fewer bones: nothing.
    if (!guard.owns_lock() || slot.instance.load(std::memory_order_acquire) != instance ||
        !ReadAt(instance + kInstanceRig, rigAddress) || rigAddress != slot.rigAt ||
        !ReadAt(base + kSampledCount, count) || count != slot.count ||
        !ReadAt(base + kSampledBones, bonesAddress) || bonesAddress < 0x10000 ||
        (bonesAddress & 0xF) != 0)
      return;
    auto *bones = reinterpret_cast<Transform *>(bonesAddress);
    std::array<rig::Bone, blades::kBones.size()> pose;
    for (std::size_t b = 0; b < pose.size(); ++b) {
      Transform t;
      if (!CopyOut(&bones[slot.at[b]], &t, sizeof(t)))
        return;
      pose[b] = {{t.translation[0], t.translation[1], t.translation[2]},
                 {t.rotation[0], t.rotation[1], t.rotation[2], t.rotation[3]}};
    }
    const float before = blades::Reach(pose[0], pose[1], pose[2]);
    const int arms = blades::Unfold(pose, slot.out);
    if (!slot.said) {
      slot.said = true;
      log::Info("pose stream: player {}'s blades {:.2f} m from the wrist in their own pose, {:.2f} "
                "when out: {}",
                slot.player.load(), before, blades::Reach(slot.out[0], slot.out[1], slot.out[2]),
                arms > 0 ? "put out" : "left to it");
    }
    if (arms == 0)
      return;
    for (std::size_t b = 0; b < pose.size(); ++b) {
      auto &bone = bones[slot.at[b]];
      bone.translation[0] = pose[b].translation.x;
      bone.translation[1] = pose[b].translation.y;
      bone.translation[2] = pose[b].translation.z;
      bone.rotation[0] = pose[b].rotation.i;
      bone.rotation[1] = pose[b].rotation.j;
      bone.rotation[2] = pose[b].rotation.k;
      bone.rotation[3] = pose[b].rotation.r;
    }
    return;
  }
}

// ---- a partner's gorilla arms under a sleeve (tandem/sleeves.hpp) ----

// As BladeSlot: the arms' own graph instance on one puppet, where its rig has
// the forearms' bones, and whether a sleeve covers them now.
struct SleeveSlot {
  std::atomic<std::uintptr_t> instance{0};
  std::atomic<std::uint32_t> player{0};
  std::atomic_bool covered{false};
  std::mutex lock;
  std::uintptr_t rigAt = 0;
  std::uint32_t count = 0;
  std::array<std::uint32_t, sleeves::kBones> at{};
  std::array<std::array<float, 2>, sleeves::kBones> aside{}; // where each is under a sleeve
};
std::array<SleeveSlot, 8> g_sleeves;
std::atomic_int g_sleeveCount{0};

// Its rig is the gorilla arms' (every bone by name): where they are.
bool MapForearms(std::uintptr_t address, SleeveSlot &slot) {
  if (!IsRig(address))
    return false;
  const auto *resource = reinterpret_cast<const RED4ext::anim::Rig *>(address);
  const auto &names = resource->boneNames;
  if (names.Size() == 0 || names.Size() > kMaxBones || !resource->referencePoseLS)
    return false;
  for (std::size_t b = 0; b < sleeves::kBones; ++b) {
    const RED4ext::CName wanted(sleeves::kForearms[b].name.data());
    std::uint32_t i = 0;
    while (i < names.Size() && names[i] != wanted)
      ++i;
    if (i == names.Size())
      return false;
    slot.at[b] = i;
    // (Along x is the forearm's length, for all that these hang from.)
    const auto &rest = resource->referencePoseLS[i].Translation;
    slot.aside[b] = {rest.Y * sleeves::kForearms[b].out, rest.Z * sleeves::kForearms[b].out};
  }
  slot.rigAt = address;
  slot.count = names.Size();
  return true;
}

// Set, not multiplied: the graph has each at 1. A plate that opens for a blow
// stays shut under the sleeve.
void CommitSleeves(std::uintptr_t instance, void *sampled) {
  if (g_sleeveCount.load(std::memory_order_acquire) <= 0)
    return;
  for (auto &slot : g_sleeves) {
    if (slot.instance.load(std::memory_order_acquire) != instance)
      continue;
    if (!slot.covered.load(std::memory_order_acquire))
      return;
    const Perf::Scope timed(Work::PoseWrite);
    const std::unique_lock guard(slot.lock, std::try_to_lock);
    std::uintptr_t rigAddress = 0, bonesAddress = 0;
    std::uint32_t count = 0;
    const auto base = reinterpret_cast<std::uintptr_t>(sampled);
    if (!guard.owns_lock() || slot.instance.load(std::memory_order_acquire) != instance ||
        !ReadAt(instance + kInstanceRig, rigAddress) || rigAddress != slot.rigAt ||
        !ReadAt(base + kSampledCount, count) || count != slot.count ||
        !ReadAt(base + kSampledBones, bonesAddress) || bonesAddress < 0x10000 ||
        (bonesAddress & 0xF) != 0)
      return;
    auto *bones = reinterpret_cast<Transform *>(bonesAddress);
    Transform last;
    if (!CopyOut(&bones[slot.count - 1], &last, sizeof(last)))
      return;
    for (std::size_t b = 0; b < sleeves::kBones; ++b) {
      auto &bone = bones[slot.at[b]];
      bone.translation[1] = slot.aside[b][0];
      bone.translation[2] = slot.aside[b][1];
      for (int axis = 0; axis < 3; ++axis)
        bone.scale[axis] = sleeves::kForearms[b].scale;
    }
    return;
  }
}

// alone: nothing: it writes only on bodies bound to a player or an actor.
void DetourCommit(void *instance, void *params, void *sampled, std::uint32_t lod) {
  const auto address = reinterpret_cast<std::uintptr_t>(instance);
  if (const auto player = BoundPlayer(address)) {
    const Perf::Scope timed(Work::PoseWrite);
    WritePuppet(player, address, sampled);
  } else if (address == g_ownBehind.load(std::memory_order_acquire)) {
    const Perf::Scope timed(Work::PoseWrite);
    WriteOwn(address, sampled);
  } else if (const auto npc = BoundActor(address)) {
    // No humanoid pose for it: a body on another rig, maybe.
    if (!WriteActor(npc, address, sampled))
      CommitRig(address, sampled);
  } else {
    CommitRig(address, sampled);
    CommitBlades(address, sampled);
    CommitSleeves(address, sampled);
  }
  g_originalCommit(instance, params, sampled, lod);
}

bool ActorIsOtherRig(std::uint32_t npc) {
  for (const auto &source : g_actorSources)
    if (source.npc.load(std::memory_order_acquire) == npc &&
        source.object.load(std::memory_order_acquire) != 0)
      return source.otherRig.load(std::memory_order_acquire);
  return false;
}

// ---- game thread ----

// What the hooks read of the SDK's anim::Rig (2.50).
static_assert(__builtin_offsetof(RED4ext::anim::Rig, referencePoseLS) == 0x48);
static_assert(__builtin_offsetof(RED4ext::anim::Rig, boneNames) == 0x50);
static_assert(__builtin_offsetof(RED4ext::anim::Rig, referencePoseMS) == 0x60);
static_assert(__builtin_offsetof(RED4ext::anim::Rig, trackNames) == 0xE8);
static_assert(__builtin_offsetof(RED4ext::anim::Rig, referenceTracks) == 0xF8);

bool LayoutOk() {
  if (!g_layoutChecked.exchange(true)) {
    // Every check, so the log names each mismatch at once: class sizes and
    // property offsets from RTTI, measured on 2.50 (the same on 2.51).
    const auto f = feature::kPoseStream;
    bool ok = ClassSizeIs(f, "entAnimatedComponent", kComponentSize);
    ok = ClassSizeIs(f, "animRig", sizeof(RED4ext::anim::Rig)) && ok;
    ok = PropertyAt(f, "entAnimatedComponent", "rig", 0x138) && ok;
    ok = PropertyAt(f, "entAnimatedComponent", "graph", 0x150) && ok;
    ok = PropertyAt(f, "animRig", "boneNames", 0x50) && ok;
    ok = PropertyAt(f, "animRig", "referencePoseMS", 0x60) && ok;
    ok = PropertyAt(f, "animRig", "trackNames", 0xE8) && ok;
    ok = PropertyAt(f, "animRig", "referenceTracks", 0xF8) && ok;
    g_rigClass = RED4ext::CRTTISystem::Get()->GetClass("animRig");
    g_layoutOk = ok;
    if (!ok)
      log::Error("pose stream: entAnimatedComponent or animRig differ from 2.51: poses are off");
  }
  return g_layoutOk && g_jobTarget && g_commitTarget;
}

// The entity's animated component of that name ("root", "face_rig").
std::uintptr_t AnimatedComponent(const RED4ext::Handle<RED4ext::ent::Entity> &entity,
                                 const char *name) {
  static auto *animatedClass = RED4ext::CRTTISystem::Get()->GetClass("entAnimatedComponent");
  if (!entity || !animatedClass)
    return 0;
  for (const auto &component : entity->components)
    if (component && component->name == RED4ext::CName(name) &&
        component->GetType()->IsA(animatedClass))
      return reinterpret_cast<std::uintptr_t>(component.GetPtr());
  return 0;
}

// The entity's root animated component.
std::uintptr_t RootComponent(const RED4ext::Handle<RED4ext::ent::Entity> &entity) {
  return AnimatedComponent(entity, "root");
}
} // namespace

bool InstallPoseStream(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  const auto f = feature::kPoseStream;
  g_jobTarget = Find<void *>(f, "the entity animation job", kEntityJob);
  g_commitTarget = Find<void *>(f, "the pose commit", kCommit);
  if (!g_jobTarget || !g_commitTarget) {
    g_jobTarget = g_commitTarget = nullptr;
    return false;
  }
  if (!sdk->hooking->Attach(handle, g_jobTarget, reinterpret_cast<void *>(&DetourJob),
                            reinterpret_cast<void **>(&g_originalJob))) {
    FeatureOff(f, "could not hook the animation job");
    g_jobTarget = g_commitTarget = nullptr;
    return false;
  }
  if (!sdk->hooking->Attach(handle, g_commitTarget, reinterpret_cast<void *>(&DetourCommit),
                            reinterpret_cast<void **>(&g_originalCommit))) {
    FeatureOff(f, "could not hook the pose commit");
    sdk->hooking->Detach(handle, g_jobTarget);
    g_jobTarget = g_commitTarget = nullptr;
    return false;
  }
  log::Info("pose stream: hooks on");
  return true;
}

bool CheckPoseStream() {
  // Not installed (tandem.ini pose = off, or a hash missing): said already.
  if (!g_jobTarget || !g_commitTarget)
    return false;
  if (!LayoutOk())
    return false;
  FeatureOn(feature::kPoseStream);
  return true;
}

void RemovePoseStream(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  g_sourceObject = 0;
  for (auto &binding : g_bindings)
    binding.instance = 0;
  ClearPoseActors();
  if (g_commitTarget)
    sdk->hooking->Detach(handle, g_commitTarget);
  if (g_jobTarget)
    sdk->hooking->Detach(handle, g_jobTarget);
  g_jobTarget = g_commitTarget = nullptr;
}

void SetPoseSource(const RED4ext::Handle<RED4ext::ent::Entity> &entity) {
  if (!entity) {
    if (g_sourceObject.exchange(0) != 0)
      PoseSeatCombat(0);
    return;
  }
  if (!LayoutOk())
    return;
  const auto component = RootComponent(entity);
  std::uintptr_t object = 0;
  if (component)
    ReadAt(component + kComponentObject, object);
  if (g_sourceObject.exchange(object) != object) {
    log::Info("pose stream: reading V (animated object {:#x})", object);
    // Another V (a save loaded): its scripts start from no seat combat and
    // say nothing until it changes, so the aim of the V before ends here.
    PoseSeatCombat(0);
  }
}

void BindPosePuppet(std::uint32_t player, const RED4ext::Handle<RED4ext::ent::Entity> &entity) {
  std::uintptr_t instance = 0;
  if (entity && LayoutOk()) {
    if (const auto component = RootComponent(entity))
      ReadAt(component + kComponentInstance, instance);
  }
  Binding *slot = nullptr;
  for (auto &binding : g_bindings)
    if (binding.player.load() == player && binding.instance.load() != 0)
      slot = &binding;
  if (!slot && instance != 0)
    for (auto &binding : g_bindings)
      if (binding.instance.load() == 0) {
        slot = &binding;
        break;
      }
  if (!slot) {
    if (instance != 0) {
      log::Warn("pose stream: no room to bind player {}", player);
      Degradations::Get().Fallback("no room", std::format("no pose slot for player {}", player));
    }
    return;
  }
  if (slot->instance.load() == instance && slot->player.load() == player)
    return;
  // Another body, or none: it holds nobody until it is said to again.
  for (auto &behind : g_behind)
    if (behind.player.load(std::memory_order_relaxed) == player) {
      behind.holds.store(false, std::memory_order_release);
      behind.weight.store(0.f, std::memory_order_relaxed);
    }
  slot->player.store(player, std::memory_order_release);
  slot->instance.store(instance, std::memory_order_release);
  if (instance)
    log::Info("pose stream: player {} drawn on graph instance {:#x}", player, instance);
}

void SetPoseActorSource(std::uint32_t npc, const RED4ext::Handle<RED4ext::ent::Entity> &entity) {
  std::uintptr_t object = 0;
  if (npc != 0 && entity && LayoutOk())
    if (const auto component = RootComponent(entity))
      ReadAt(component + kComponentObject, object);
  ActorSource *slot = nullptr;
  for (auto &source : g_actorSources)
    if (source.npc.load() == npc && source.object.load() != 0)
      slot = &source;
  if (!slot && object != 0)
    for (auto &source : g_actorSources)
      if (source.object.load() == 0) {
        slot = &source;
        break;
      }
  if (!slot) {
    if (object != 0) {
      log::Warn("pose stream: no room to read actor {}", npc);
      Degradations::Get().Fallback("no room", std::format("no pose slot to read actor {}", npc));
    }
    return;
  }
  if (slot->object.load() == object && slot->npc.load() == npc)
    return;
  // Off first: a job thread never reads a slot half changed.
  if (slot->object.exchange(0) != 0)
    g_actorSourceCount.fetch_sub(1);
  slot->npc.store(npc, std::memory_order_release);
  slot->otherRig.store(false, std::memory_order_release);
  if (object != 0) {
    slot->object.store(object, std::memory_order_release);
    g_actorSourceCount.fetch_add(1);
    log::Info("pose stream: reading actor {} (animated object {:#x})", npc, object);
  } else
    log::Info("pose stream: actor {} no longer read", npc);
}

void BindPoseActor(std::uint32_t npc, const RED4ext::Handle<RED4ext::ent::Entity> &entity) {
  std::uintptr_t instance = 0;
  if (npc != 0 && entity && LayoutOk())
    if (const auto component = RootComponent(entity))
      ReadAt(component + kComponentInstance, instance);
  Binding *slot = nullptr;
  for (auto &binding : g_actorBindings)
    if (binding.player.load() == npc && binding.instance.load() != 0)
      slot = &binding;
  if (!slot && instance != 0)
    for (auto &binding : g_actorBindings)
      if (binding.instance.load() == 0) {
        slot = &binding;
        break;
      }
  if (!slot) {
    if (instance != 0) {
      log::Warn("pose stream: no room to bind actor {}", npc);
      Degradations::Get().Fallback("no room", std::format("no pose slot for actor {}", npc));
    }
    return;
  }
  if (slot->instance.load() == instance && slot->player.load() == npc)
    return;
  slot->instance.store(0, std::memory_order_release);
  slot->player.store(npc, std::memory_order_release);
  slot->instance.store(instance, std::memory_order_release);
  log::Info("pose stream: actor {} {}", npc,
            instance ? std::format("drawn on graph instance {:#x}", instance)
                     : std::string("released: its own animation again"));
}

void BindPoseRig(std::uint32_t npc, std::uint8_t part, bool source,
                 const RED4ext::Handle<RED4ext::ent::Entity> &entity) {
  std::uintptr_t instance = 0;
  if (npc != 0 && entity && LayoutOk())
    if (const auto component =
            AnimatedComponent(entity, part == proto::kRigFace ? "face_rig" : "root"))
      ReadAt(component + kComponentInstance, instance);
  RigSlot *slot = nullptr;
  for (auto &candidate : g_rigSlots)
    if (candidate.npc.load() == npc && candidate.part.load() == part &&
        candidate.source.load() == source && candidate.instance.load() != 0)
      slot = &candidate;
  if (!slot && instance != 0)
    for (auto &candidate : g_rigSlots)
      if (candidate.instance.load() == 0) {
        slot = &candidate;
        break;
      }
  if (!slot) {
    if (instance != 0) {
      log::Warn("pose stream: no room for npc {}'s {} rig", npc,
                part == proto::kRigFace ? "face" : "body");
      Degradations::Get().Fallback("no room", std::format("no rig slot for npc {}", npc));
    }
    return;
  }
  if (slot->instance.load() == instance && slot->npc.load() == npc)
    return;
  // Off first, then under the lock: a job thread never sees it half changed.
  if (slot->instance.exchange(0) != 0)
    g_rigCount.fetch_sub(1);
  {
    std::lock_guard guard(slot->lock);
    slot->npc.store(npc, std::memory_order_release);
    slot->part.store(part, std::memory_order_release);
    slot->source.store(source, std::memory_order_release);
    slot->mapped = 0;
    slot->usable = false;
    slot->reference.reset();
    slot->trackHash = 0;
    slot->trackReference.reset();
    slot->lastRead = {};
  }
  if (instance != 0) {
    slot->instance.store(instance, std::memory_order_release);
    g_rigCount.fetch_add(1);
  }
  log::Info("pose stream: npc {}'s {} rig {}", npc, part == proto::kRigFace ? "face" : "body",
            instance == 0
                ? std::string("let go")
                : std::format("{} on graph instance {:#x}", source ? "read" : "written", instance));
}

bool HoldBladesOut(std::uint32_t player, const RED4ext::Handle<RED4ext::ent::Entity> &entity) {
  static auto *animatedClass = RED4ext::CRTTISystem::Get()->GetClass("entAnimatedComponent");
  BladeSlot *slot = nullptr;
  for (auto &candidate : g_blades)
    if (candidate.player.load() == player && candidate.instance.load() != 0)
      slot = &candidate;
  std::uintptr_t instance = 0, rigAddress = 0;
  // The engine puts the item's components on the body that holds it: every
  // animated one is asked for its rig.
  BladeSlot found;
  if (player != 0 && entity && animatedClass && LayoutOk())
    for (const auto &component : entity->components) {
      std::uintptr_t candidate = 0;
      if (component && component->GetType()->IsA(animatedClass) &&
          ReadAt(reinterpret_cast<std::uintptr_t>(component.GetPtr()) + kComponentInstance,
                 candidate) &&
          candidate != 0 && ReadAt(candidate + kInstanceRig, rigAddress) &&
          MapBlades(rigAddress, found)) {
        instance = candidate;
        break;
      }
    }
  if (slot && slot->instance.load() == instance && slot->rigAt == found.rigAt)
    return true;
  if (slot) {
    slot->instance.store(0, std::memory_order_release);
    g_bladeCount.fetch_sub(1);
  }
  if (instance == 0)
    return false;
  if (!slot)
    for (auto &candidate : g_blades)
      if (candidate.instance.load() == 0) {
        slot = &candidate;
        break;
      }
  if (!slot)
    return false;
  {
    std::lock_guard guard(slot->lock);
    slot->player.store(player, std::memory_order_release);
    slot->rigAt = found.rigAt;
    slot->count = found.count;
    slot->at = found.at;
    slot->out = found.out;
    slot->said = false;
  }
  slot->instance.store(instance, std::memory_order_release);
  g_bladeCount.fetch_add(1);
  log::Info("pose stream: player {}'s mantis blades on graph instance {:#x}", player, instance);
  return true;
}

namespace {
// A mesh's measure in its bind pose, by its path: read once from the mesh the
// body already has loaded.
std::map<std::uint64_t, sleeves::Garment> g_garments;

// What of a garment is read, by its class; a mesh's box by the SDK's place for
// it. Any other than measured: nothing is (SlimForearms says no).
struct GarmentLayout {
  RED4ext::CClass *garment = nullptr;
  std::size_t mesh = 0, mask = 0;
  bool ok = false;
};
constexpr std::size_t kMeshBox = 0x40;
const GarmentLayout &GarmentsOf() {
  static const GarmentLayout s_layout = [] {
    auto *rtti = RED4ext::CRTTISystem::Get();
    GarmentLayout layout{rtti->GetClass("entGarmentSkinnedMeshComponent")};
    auto *mesh = rtti->GetClass("CMesh");
    auto *box = mesh ? mesh->GetProperty("boundingBox") : nullptr;
    auto *path = layout.garment ? layout.garment->GetProperty("mesh") : nullptr;
    auto *mask = layout.garment ? layout.garment->GetProperty("chunkMask") : nullptr;
    layout.ok = path && mask && box && box->valueOffset == kMeshBox;
    if (layout.ok) {
      layout.mesh = path->valueOffset;
      layout.mask = mask->valueOffset;
    } else {
      log::Error(
          "pose stream: a garment's or a mesh's layout is not 2.51's: sleeves not looked at");
    }
    return layout;
  }();
  return s_layout;
}

// Whether a garment of this body goes down to its wrists, and the farthest
// one. One whose mesh still loads is none yet.
bool InSleeves(const RED4ext::ent::Entity &body, bool male, sleeves::Garment &widest) {
  const auto &layout = GarmentsOf();
  std::vector<sleeves::Garment> worn;
  for (const auto &component : body.components) {
    if (!component || !component->isEnabled || !component->GetType()->IsA(layout.garment))
      continue;
    const auto at = reinterpret_cast<std::uintptr_t>(component.GetPtr());
    const auto path = *reinterpret_cast<const std::uint64_t *>(at + layout.mesh);
    const std::string_view name(component->name.ToString());
    // Not drawn, whole; and an arm is no sleeve of itself.
    if (path == 0 || *reinterpret_cast<const std::uint64_t *>(at + layout.mask) == 0 ||
        name.starts_with("a0_"))
      continue;
    auto known = g_garments.find(path);
    if (known == g_garments.end()) {
      const auto mesh = LoadedResource(path);
      if (!mesh || mesh->GetType()->GetName() != "CMesh")
        continue;
      const auto *box = reinterpret_cast<const RED4ext::Box *>(
          reinterpret_cast<std::uintptr_t>(mesh.GetPtr()) + kMeshBox);
      known = g_garments
                  .emplace(path, sleeves::Garment{.side = std::max(-box->Min.X, box->Max.X),
                                                  .top = box->Max.Z,
                                                  .inner = name.starts_with("t1_")})
                  .first;
    }
    worn.push_back(known->second);
    if (sleeves::Covers(known->second, male) && known->second.side > widest.side)
      widest = known->second;
  }
  return sleeves::Covered(worn, male);
}
} // namespace

bool SlimForearms(std::uint32_t player, const RED4ext::Handle<RED4ext::ent::Entity> &entity,
                  const RED4ext::Handle<RED4ext::ent::Entity> &body, bool male) {
  static auto *animatedClass = RED4ext::CRTTISystem::Get()->GetClass("entAnimatedComponent");
  SleeveSlot *slot = nullptr;
  for (auto &candidate : g_sleeves)
    if (candidate.player.load() == player && candidate.instance.load() != 0)
      slot = &candidate;
  std::uintptr_t instance = 0, rigAddress = 0;
  SleeveSlot found;
  if (player != 0 && entity && body && animatedClass && LayoutOk() && GarmentsOf().ok)
    for (const auto &component : entity->components) {
      std::uintptr_t candidate = 0;
      if (component && component->GetType()->IsA(animatedClass) &&
          ReadAt(reinterpret_cast<std::uintptr_t>(component.GetPtr()) + kComponentInstance,
                 candidate) &&
          candidate != 0 && ReadAt(candidate + kInstanceRig, rigAddress) &&
          MapForearms(rigAddress, found)) {
        instance = candidate;
        break;
      }
    }
  if (instance == 0) {
    if (slot && !entity) { // let go; one not found now may be on the other entity
      slot->instance.store(0, std::memory_order_release);
      g_sleeveCount.fetch_sub(1);
    }
    return false;
  }
  if (!slot || slot->instance.load() != instance || slot->rigAt != found.rigAt) {
    if (slot) {
      slot->instance.store(0, std::memory_order_release);
      g_sleeveCount.fetch_sub(1);
    }
    for (auto &candidate : g_sleeves)
      if (!slot && candidate.instance.load() == 0)
        slot = &candidate;
    if (!slot)
      return false;
    {
      std::lock_guard guard(slot->lock);
      slot->player.store(player, std::memory_order_release);
      slot->covered.store(false, std::memory_order_release);
      slot->rigAt = found.rigAt;
      slot->count = found.count;
      slot->at = found.at;
      slot->aside = found.aside;
    }
    slot->instance.store(instance, std::memory_order_release);
    g_sleeveCount.fetch_add(1);
  }
  sleeves::Garment widest{};
  const bool covered = InSleeves(*body.GetPtr(), male, widest);
  if (slot->covered.exchange(covered, std::memory_order_acq_rel) != covered)
    log::Info("pose stream: player {}'s forearms {}", player,
              covered ? std::format("small, under a sleeve {:.2f} m to the side", widest.side)
                      : std::string("as they are: no sleeve down to the wrist"));
  return true;
}

void ClearPoseActors() {
  for (auto &source : g_actorSources)
    if (source.object.exchange(0) != 0)
      g_actorSourceCount.fetch_sub(1);
  for (auto &binding : g_actorBindings)
    binding.instance.store(0, std::memory_order_release);
  for (auto &slot : g_rigSlots)
    if (slot.instance.exchange(0) != 0)
      g_rigCount.fetch_sub(1);
}

void ForgetPoseWorld() {
  g_sourceObject.store(0, std::memory_order_release);
  for (auto &slot : g_blades)
    if (slot.instance.exchange(0) != 0)
      g_bladeCount.fetch_sub(1);
  for (auto &slot : g_sleeves)
    if (slot.instance.exchange(0) != 0)
      g_sleeveCount.fetch_sub(1);
  for (auto &binding : g_bindings)
    binding.instance.store(0, std::memory_order_release);
  ClearPoseActors();
}

std::string PoseActorsReport() {
  int sources = 0, bound = 0;
  for (const auto &source : g_actorSources)
    sources += source.object.load() != 0;
  for (const auto &binding : g_actorBindings)
    bound += binding.instance.load() != 0;
  int rigs = 0;
  for (const auto &slot : g_rigSlots)
    rigs += slot.instance.load() != 0;
  return std::format(
      "{} actor(s) read ({} poses, {} skipped), {} proxy(ies) posed ({} writes, {} "
      "without a pose), {} poses heard; {} other rig(s) bound ({} reads, {} writes "
      "of {} bones, {} rig poses heard); face tracks {} ({} reads, {} writes)",
      sources, g_actorReads.exchange(0), g_actorSkips.exchange(0), bound, g_actorWrites.exchange(0),
      g_actorMisses.exchange(0), Runtime::Get().ActorPosesReceived(), rigs, g_rigReads.exchange(0),
      g_rigWrites.exchange(0), g_rigBones.exchange(0), Runtime::Get().RigPosesReceived(),
      g_faceTracks.load() == 1   ? "on"
      : g_faceTracks.load() == 2 ? "off"
                                 : "not checked",
      g_trackReads.exchange(0), g_trackWrites.exchange(0));
}

void PoseBehindRider(std::uint32_t player, bool holds, bool rider, bool mounted, float x, float y,
                     float z) {
  if (player == 0)
    return;
  Behind *mine = nullptr;
  for (auto &slot : g_behind)
    if (slot.player.load(std::memory_order_relaxed) == player)
      mine = &slot;
  if (!mine && !holds)
    return;
  for (auto &slot : g_behind) // (only the game thread takes a slot)
    if (!mine && (slot.player.load(std::memory_order_relaxed) == 0 ||
                  (!slot.holds.load(std::memory_order_relaxed) &&
                   slot.weight.load(std::memory_order_relaxed) == 0.f)))
      mine = &slot;
  if (!mine)
    return;
  if (holds) {
    mine->x.store(x, std::memory_order_relaxed);
    mine->y.store(y, std::memory_order_relaxed);
    mine->z.store(z, std::memory_order_relaxed);
  }
  if (!holds) { // (here too: HoldOf runs for a drawn body alone)
    mine->over.store(false, std::memory_order_relaxed);
    mine->waited.store(0.f, std::memory_order_relaxed);
  }
  mine->rider.store(rider, std::memory_order_release);
  mine->holds.store(holds, std::memory_order_release);
  if (!mounted)
    mine->weight.store(0.f, std::memory_order_relaxed);
  if (mine->player.load(std::memory_order_relaxed) != player) {
    mine->weight.store(0.f, std::memory_order_relaxed);
    mine->alone.store(rider ? 0.f : 1.f, std::memory_order_relaxed);
    mine->movedNs.store(0, std::memory_order_relaxed);
    mine->player.store(player, std::memory_order_release);
    g_behindCount.fetch_add(1, std::memory_order_acq_rel);
  }
}

void PoseOwnBehindRider(const RED4ext::Handle<RED4ext::ent::Entity> &entity, bool holds, bool rider,
                        bool mounted, float x, float y, float z, float look) {
  g_ownLook.store(look, std::memory_order_relaxed);
  std::uintptr_t instance = 0;
  if (entity && mounted && LayoutOk())
    if (const auto component = RootComponent(entity))
      ReadAt(component + kComponentInstance, instance);
  // Off the bike: its address is not kept, another body may get it.
  g_ownBehind.store(instance, std::memory_order_release);
  if (instance == 0)
    ForgetOwnView();
  PoseBehindRider(kOurV, holds && instance != 0, rider, instance != 0, x, y, z);
}

float OwnEyesBehind(pillion::Rider &rider, proto::Vec3 &meant) {
  std::lock_guard _(g_ownViewLock);
  rider = g_ownView.rider;
  meant = g_ownView.meant;
  return g_ownView.weight;
}

void PoseOwnBehindArms(int mode) { g_ownArms.store(mode, std::memory_order_relaxed); }

void PoseSeatedHips(int mode) {
  g_seatedHips = mode;
  log::Info("pose stream: a seated puppet's hips {}",
            mode == 1 ? "keep their own place across and along (the height is its player's)"
                      : "are where its player's are");
}

void PoseSeatCombat(int mode) {
  const bool aims = pose::AimsByHand(static_cast<proto::SeatCombat>(mode));
  if (g_aimByHand.exchange(aims) != aims)
    log::Info("pose stream: our V {} (seat combat mode {})",
              aims ? "aims from its seat: its arms are read from its own bones, blended in"
                   : "no longer aims from a seat: its arms are its shadow's again",
              mode);
}

void PoseLauncher(bool drawn) {
  if (g_launcher.exchange(drawn) != drawn)
    log::Info("pose stream: our V's launcher {}",
              drawn ? "is out: its right arm, which the game leaves out to the side, is sent "
                      "hanging"
                    : "is put away");
}

void PoseCall(bool holds) {
  if (g_call.exchange(holds) != holds)
    log::Info("pose stream: our V {}", holds
                                           ? "is on a call, its hands free: sent with its hand at "
                                             "its ear"
                                           : "is no longer sent in the call's pose");
}

void PoseStreamReport() {
  {
    std::lock_guard _(g_hipsLock);
    const auto say = [](const HipsSeen &h) {
      return std::format("({:.2f}, {:.2f}, {:.2f}) {:.2f} m off", h.x, h.y, h.z,
                         std::hypot(h.x, h.y));
    };
    log::Info("pose stream: hips farthest off the root since the last report: V's read {}, "
              "a puppet's on foot {}, seated {}",
              say(g_hipsRead), say(g_hipsWritten), say(g_hipsSeated));
    g_hipsRead = g_hipsWritten = g_hipsSeated = {};
  }
  log::Info("pose stream: {} poses read ({} skipped), {} written ({} without a pose yet), "
            "source {:#x}, loopback player {}",
            g_reads.exchange(0), g_readSkips.exchange(0), g_writes.exchange(0),
            g_writeMisses.exchange(0), g_sourceObject.load(), Runtime::Get().PoseLoopback());
}
} // namespace tandem::plugin::engine
