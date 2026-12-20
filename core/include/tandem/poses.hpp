#pragma once

// V's poses that have no third-person animation (docs/architecture/fpp-poses.md;
// the audit: research engine/story.md §13.183). Many of V's scene and
// workspot poses are authored for the first-person body only: a player's
// puppet on another game is the third-person body, and has no animation of
// them. Decided at run time from the game's own data, never from a list:
//
// - a workspot's final anim sets name the rig each is for
//   (workWorkspotTree.finalAnimsets[].rig): the puppet plays the workspot
//   only when one of them is the puppet's own rig;
// - a scene that holds V in tier 4 (Tier4_FPPCinematic: the scene's own tier
//   data) animates its first-person body: a conversation. The puppet idles
//   on its own graph, standing (seated where a workspot is authored for
//   it); its player actor's body sets (playerActors[].bodyCinematicAnimSets)
//   say whether any is for the puppet's rig, but nothing plays a scene's
//   animation on a puppet outside that scene: such a pose is registered as
//   one we cannot play, and the puppet idles all the same;
// - a scene's animation on V outside a workspot at any tier (tier 3: 47
//   scenes), told by V's own game (PlayerState's kMoveSceneAnim): the same
//   idle.
//
// A pair with an NPC (a boss's grab of that V, a takedown it does) is the
// exception: its V half is authored for the first-person body alone (every
// boss grab's, research combat.md §13.412), but it is a gameplay move of V's
// whole body beside an NPC every game sees, so the puppet shows the pose
// stream (V's own body in the pair, as every move of V reaches it), never
// hidden, never watched.
//
// What is never shown: a body posed by an animation made for another rig.
// The host's V in a first-person-only workspot is watched through its eyes
// by a guest that shares its moment (spectating, reason f), and hidden
// otherwise.

#include <cstdint>
#include <span>

namespace tandem::poses {
// What a workspot or a scene authors for one body.
enum class Authored : std::uint8_t {
  Unknown = 0,         // not read yet (its resource is loading)
  ForBody = 1,         // an anim set for the body's own rig
  FirstPersonOnly = 2, // anim sets, none for that rig
  Unread = 3,          // its data could not be read
};

// From the rigs a resource's anim sets are for (resource path hashes) and
// the rig of the body that would play them. `read`: the resource was read.
Authored ForRig(std::uint64_t bodyRig, std::span<const std::uint64_t> rigs, bool read);

const char *Name(Authored authored);

// What a game knows of another player's V.
struct PoseInput {
  bool workspot{};     // it is in a workspot (its Activity)
  Authored spot{};     // that workspot, for the puppet's rig
  std::uint8_t tier{}; // its scene tier (GameplayTier; a guest's V: 0)
  Authored scene{};    // its scene's player body sets, for the puppet's rig
  bool shared{};       // we share its moment (it is the host, Spectator)
  bool spectate{true}; // tandem.ini spectate, and not declined
  bool rigKnown{true}; // the puppet's own rig was read
  // A scene's animation plays on its V outside a workspot (its game's flag,
  // movement.hpp kMoveSceneAnim): first person only in the whole game
  // (§13.183), tier 3 too (47 scenes, q105's dollhouse), as tier 4.
  bool sceneAnim{};
  bool paired{}; // it plays its half of a pair with an NPC (kActivityPaired)
};

enum class Show : std::uint8_t {
  Body = 0,     // its own animation, or the pose stream
  Workspot = 1, // it plays the workspot on its own graph (authored for it)
  Hidden = 2,   // not shown: no animation of this pose exists for it
  Idle = 3,     // its own idle on its own graph, not the pose stream
};

struct PoseVerdict {
  Show show{};
  bool firstPerson{}; // a pose only its first-person body has
  bool watch{};       // watched through its eyes (spectating, reason f)
  bool unplayable{};  // a third-person animation exists, nothing plays it here
  bool unread{};      // the data could not be read: hidden all the same
  bool paired{};      // its half of a pair with an NPC: the pose stream shows it
};

// How long a first-person pose holds after its signal goes: a scene's
// sections, a workspot's exit into the next, a few seconds of a pose that has
// a third-person animation between two that have none, are not each a
// switch of the picture.
inline constexpr std::uint64_t kPoseHoldUs = 3'000'000;

// One per other player.
class PoseRule {
public:
  PoseVerdict Update(const PoseInput &in, std::uint64_t nowUs);
  const PoseVerdict &Last() const { return m_last; }
  void Reset() { *this = {}; }

private:
  PoseVerdict m_last{};
  bool m_held{};
  std::uint64_t m_lastUs{};
};
} // namespace tandem::poses
