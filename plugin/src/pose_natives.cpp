// V's first-person-only poses (docs/architecture/fpp-poses.md): what a
// workspot or a scene authors for a puppet's body, read from the resource
// itself (engine/poses.hpp), and the rule of what another player's puppet
// shows (tandem/poses.hpp). `TandemPoses` static functions, declared on the
// script side in scripts/tandem/PoseNatives.reds: keep the two in sync
// (tools/check-natives.py reads every pair). Game thread (Poses.reds' tick),
// on resources and components the script holds.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "engine/poses.hpp"
#include "log.hpp"
#include "runtime.hpp"
#include "story.hpp"

#include "tandem/movement.hpp"
#include "tandem/poses.hpp"
#include "tandem/session.hpp"

#include <RED4ext/Scripting/Natives/CResource.hpp>
#include <RedLib.hpp>

#include <map>
#include <vector>

namespace tandem::plugin {
namespace {
std::map<std::uint32_t, poses::PoseRule> g_rules; // game thread
} // namespace

struct TandemPoses : Red::IScriptable {
  // A loaded workspot, for a body on `bodyRig`: poses::Authored (1 authored
  // for it, 2 first person only, 3 unreadable).
  static std::int32_t WorkspotPose(Red::Handle<Red::CResource> resource, std::uint64_t bodyRig) {
    const auto rigs = engine::WorkspotRigs(resource.GetPtr());
    const auto authored =
        poses::ForRig(bodyRig, rigs ? *rigs : std::vector<std::uint64_t>{}, rigs.has_value());
    log::Debug("poses: workspot {:#x}: {} rig(s), {} for body rig {:#x}",
               resource ? resource->path.hash : 0, rigs ? rigs->size() : 0, poses::Name(authored),
               bodyRig);
    return static_cast<std::int32_t>(authored);
  }

  // A loaded scene's player actors' body anim sets (resource path hashes);
  // none: no player actor plays one; [0]: not a scene, or unreadable.
  static Red::DynArray<std::uint64_t> SceneBodySets(Red::Handle<Red::CResource> resource) {
    Red::DynArray<std::uint64_t> out;
    const auto sets = engine::SceneBodySets(resource.GetPtr());
    if (!sets) {
      out.PushBack(0);
      return out;
    }
    for (const auto set : *sets)
      out.PushBack(set);
    return out;
  }

  // A loaded anim set's rig; 0: not an anim set, or unreadable.
  static std::uint64_t AnimSetRig(Red::Handle<Red::CResource> resource) {
    return engine::AnimSetRig(resource.GetPtr()).value_or(0);
  }

  // The rigs a scene's sets are for, for a body on `bodyRig`
  // (poses::ForRig): poses::Authored.
  static std::int32_t RigsPose(std::uint64_t bodyRig, Red::DynArray<std::uint64_t> rigs,
                               bool read) {
    std::vector<std::uint64_t> list(rigs.begin(), rigs.end());
    return static_cast<std::int32_t>(poses::ForRig(bodyRig, list, read));
  }

  // One player's puppet, each tick (poses::PoseRule): what it shows (bits 0-1:
  // 0 its body, 1 the workspot, 2 hidden), 4 a first-person pose, 8 watched
  // through its eyes, 16 a third-person animation nothing plays here, 32 its
  // data unread, 64 a scene's animation plays on that V (its game's
  // kMoveSceneAnim, as drawn: protocol 55), 128 its half of a pair with an
  // NPC (the pose stream shows it). `spot`, `scene`: poses::Authored;
  // `paired`: kActivityPaired.
  static std::int32_t PoseUpdate(std::uint32_t player, bool workspot, std::int32_t spot,
                                 std::int32_t tier, std::int32_t scene, bool shared, bool spectate,
                                 bool rigKnown, bool paired) {
    const poses::PoseInput in{.workspot = workspot,
                              .spot = static_cast<poses::Authored>(spot & 3),
                              .tier = static_cast<std::uint8_t>(tier),
                              .scene = static_cast<poses::Authored>(scene & 3),
                              .shared = shared,
                              .spectate = spectate,
                              .rigKnown = rigKnown,
                              .sceneAnim =
                                  movement::Unpack(Runtime::Get().ViewOf(player).flags).sceneAnim,
                              .paired = paired};
    const auto v = g_rules[player].Update(in, net::NowUs());
    return static_cast<std::int32_t>(v.show) | (v.firstPerson ? 4 : 0) | (v.watch ? 8 : 0) |
           (v.unplayable ? 16 : 0) | (v.unread ? 32 : 0) | (in.sceneAnim ? 64 : 0) |
           (v.paired ? 128 : 0);
  }

  // Guest: the scene the host's replay names (its resource path hash; 0:
  // none, 1: one with no name).
  static std::uint64_t HostScene() { return Story::Get().Replay().State().scene; }

  // That player is gone (or the session is over: player 0, every one).
  static void PoseForget(std::uint32_t player) {
    if (player == 0)
      g_rules.clear();
    else
      g_rules.erase(player);
  }

  // poses::Authored, in words (the log's).
  static Red::CString PoseName(std::int32_t authored) {
    return Red::CString(poses::Name(static_cast<poses::Authored>(authored & 3)));
  }

  RTTI_IMPL_TYPEINFO(TandemPoses);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace tandem::plugin

RTTI_DEFINE_CLASS(tandem::plugin::TandemPoses, "TandemPoses", {
  RTTI_METHOD(WorkspotPose);
  RTTI_METHOD(SceneBodySets);
  RTTI_METHOD(AnimSetRig);
  RTTI_METHOD(RigsPose);
  RTTI_METHOD(PoseUpdate);
  RTTI_METHOD(HostScene);
  RTTI_METHOD(PoseForget);
  RTTI_METHOD(PoseName);
});
