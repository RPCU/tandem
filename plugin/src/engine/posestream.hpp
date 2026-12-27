#pragma once
// Body pose streaming (docs/research/pose-streaming.md, fifth and sixth
// passes): read the local V's pose after the engine animated it, write a
// remote player's pose on their puppet where the graph hands its result over.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include <RED4ext/Api/v1/PluginHandle.hpp>
#include <RED4ext/Api/v1/Sdk.hpp>
#include <RED4ext/Scripting/Natives/entEntity.hpp>

#include "tandem/pillion.hpp"

#include <cstdint>
#include <string>

namespace tandem::plugin::engine {
// At plugin load: hook the entity animation job and the pose commit (by
// address-library hash). They do nothing until a source or a puppet is bound.
bool InstallPoseStream(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
void RemovePoseStream(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
// At the first frame (access.hpp): the animated component's and the rig's
// layouts. Off: nothing is bound, the hooks only call the engine's functions
// (no pose is read or written; bodies keep their locomotion animation).
bool CheckPoseStream();

// Game thread. The local V whose pose is read (null: none). Cheap: call it
// again whenever (the animation objects persist while the entity lives).
void SetPoseSource(const RED4ext::Handle<RED4ext::ent::Entity> &entity);
// Game thread. The puppet that shows `player`'s pose (null entity: unbind).
void BindPosePuppet(std::uint32_t player, const RED4ext::Handle<RED4ext::ent::Entity> &entity);
// Game thread. `player`'s puppet rides on the back of a bike, `x` `y` `z`
// metres from its rider's seat (pillion::SeatOffset): it holds the rider
// (`holds`), or lets go; `rider` false: nobody is ahead of it. Drawn over its pose, and over the
// game's own clips as it gets on and off (pillion::SitBehind).
// `mounted` false: it is off the bike (a fall, put out): let go at once, not
// faded over whatever its body does next.
void PoseBehindRider(std::uint32_t player, bool holds, bool rider, bool mounted, float x, float y,
                     float z);
// Game thread. The same for our own V (`entity`), in first and third
// person: its rig has the body's bones. `look`: where it looks, radians to
// the right of straight ahead, for its body and the pose it sends.
void PoseOwnBehindRider(const RED4ext::Handle<RED4ext::ent::Entity> &entity, bool holds, bool rider,
                        bool mounted, float x, float y, float z, float look);
// What our V sees from there: the rider's body, and where its own eyes are
// meant to be (its head's), in the axes of its own seat, metres. Returns the
// pose's weight; 0: not held.
float OwnEyesBehind(pillion::Rider &rider, proto::Vec3 &meant);
// (test) our V's arms there: 0 hold the rider, 1 as the game's clip has
// them, 2 not drawn.
void PoseOwnBehindArms(int mode);
// Game thread. `player`'s puppet holds mantis blades (`entity`: its body, or
// the item): their bones are put out while their own graph has them folded
// (tandem/blades.hpp). True: found on it. Null entity: let go.
bool HoldBladesOut(std::uint32_t player, const RED4ext::Handle<RED4ext::ent::Entity> &entity);
// Game thread. `player`'s gorilla arms (`entity`: the item, or its puppet)
// under the sleeves of `body`: while one reaches the wrist, their forearms are
// drawn small enough for it (tandem/sleeves.hpp). True: found on it. Null
// entity: let go.
bool SlimForearms(std::uint32_t player, const RED4ext::Handle<RED4ext::ent::Entity> &entity,
                  const RED4ext::Handle<RED4ext::ent::Entity> &body, bool male);
// Log counters and checks since the last report.
void PoseStreamReport();
// (test) a seated puppet's hips: 0 its player's, 1 their height only.
void PoseSeatedHips(int mode);
// Our V's seat combat (proto::SeatCombat, as sent): while it aims its own
// gun from a seat, its arms are read from its own bones, not its shadow's
// (pose::AimsByHand; vehicle-combat.md, "Hands"). Any thread.
void PoseSeatCombat(int mode);
// Our V has its arm launcher out, its right hand empty: that arm is sent
// hanging (pose::RestRightArm). Any thread.
void PoseLauncher(bool drawn);
// Our V is on a holocall with nothing else to do (pose::HoldsCall): it is sent
// with its hand at its ear (pose::HoldCall). Any thread.
void PoseCall(bool holds);

// Scene replay (docs/architecture/scene-replay.md), game thread. Host: the
// NPC whose body is read as actor `npc` (null entity: no longer). Guest: the
// proxy that shows actor `npc`'s pose while its stream lasts (null: its own
// animation again). Both need the hooks (tandem.ini pose = on) and the same
// layout checks as a player's pose; without them they do nothing.
void SetPoseActorSource(std::uint32_t npc, const RED4ext::Handle<RED4ext::ent::Entity> &entity);
void BindPoseActor(std::uint32_t npc, const RED4ext::Handle<RED4ext::ent::Entity> &entity);
// Another rig of actor `npc` (part: proto::kRigFace its face, kRigBody a
// body that is not the humanoid one). source: the host's NPC, read at its
// rig's commit (a body only when its skeleton is not the humanoid one);
// else a guest's proxy, written there while the host's stream lasts. Null
// entity: let go. ClearPoseActors lets go of all.
void BindPoseRig(std::uint32_t npc, std::uint8_t part, bool source,
                 const RED4ext::Handle<RED4ext::ent::Entity> &entity);
void ClearPoseActors();
// A save loaded inside the session (Runtime::Start again): every body read
// or written was the old world's, kept by its address only; one the new
// world builds at that address would take another's pose. Our V and each
// puppet are bound again by the scripts' next BindPoses (twice a second).
void ForgetPoseWorld();
// Counters since the last report, in one line.
std::string PoseActorsReport();
} // namespace tandem::plugin::engine
