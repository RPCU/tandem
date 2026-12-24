#pragma once

// A V in another world (docs/architecture/elsewhere.md, other worlds), the parts that
// need no game: what a received state may say, and the owner's side, which
// tells when the scene has taken V away from its body and where that body is.
//
// The game decides the place (cyberspace, a braindance, Johnny, someone else:
// scripts/tandem/Elsewhere.reds); the tracker watches V's position. A jump of
// more than kJumpMetres between two samples, outside a vehicle, is a
// teleport: V's body stays where V was just before it (the anchor). A
// teleport is the scene's other world when a place other than the city comes
// with it, or within kLateWorldUs after it; a teleport with none for
// kTeleportUs was a teleport in the city (fast travel, a quest moving V) and
// the body goes with V. In cyberspace and in a braindance V's entity is that
// world's camera (a braindance flies it, final.reds:515134): the body stays
// where the world began even with no jump. Back from the world (its place
// ends), the body follows V again as soon as V is near the anchor or jumps
// (the teleport back), or kReturnUs after the end at the latest.
//
// A teleport's kTeleportUs are counted on the samples' clock, but a sample
// comes only with a script tick, and a loading screen stops those: the body
// is let go at the first sample past them, so a teleport behind a loading
// screen holds it for kTeleportUs plus what is left of the screen (7 s for a
// 5 s screen, 12 s for a join's arrival: pair-listen-vendor, 2026-12-21).
// Meant: nothing is sent of our V behind the screen, and the hold ends on a
// sample of where V stands.
//
// On its way (OnItsWay): from a move of ours that begins before any sample
// shows it (Arriving: a fast travel, a teleport of ours) until the body is
// back, so where our V is said to stand never lags the move. Where it stands
// for what starts now (Here: a side character's conversation, judged as its
// node is met, openworld::ConversationLeadOf) is the move's destination from
// the moment it is said, then each sample's place.

#include "tandem/protocol.hpp"

#include <algorithm>
#include <cstdint>
#include <deque>
#include <optional>
#include <utility>
#include <vector>

namespace tandem::elsewhere {
inline constexpr float kJumpMetres = 50.f;
inline constexpr std::uint64_t kTeleportUs = 3'000'000;
inline constexpr std::uint64_t kLateWorldUs = 4'000'000;
inline constexpr std::uint64_t kReturnUs = 3'000'000;
// A sample this close to a move's destination shows the move done (a
// landing's guard may put V a few metres off its spot: Landing.reds).
inline constexpr float kLandedMetres = 10.f;
// How far back our own poses are kept (the pose of the body as it was left).
inline constexpr std::uint64_t kPoseHistoryUs = 5'000'000;

// What a received state may say: an unknown place is the city, the city has
// no flags, settled only with moved, a broken anchor is no place to show a
// body at (moved, not settled: hidden).
proto::Elsewhere Sanitized(proto::Elsewhere state);

// Worlds whose start leaves the body behind, teleport or not.
bool LeavesBody(proto::Place place);

// A player plays as Johnny in place (a takeover in the city, "Johnny
// drives"): the others see Johnny's body where V's stands, not V. One taken
// away from its body (a flashback: moved) is not here at all; one whose
// body was left sitting or lying shows that body, V's.
bool WearsJohnny(proto::Place place, std::uint8_t flags);

// Another player's puppet as Johnny, each look at it: `wears` what its
// state says now (WearsJohnny), `shown` whether its body is Johnny's,
// `leaving` the seconds since his glitch out began (negative: none). His
// glitch out plays kJohnnyLeaveSeconds before V's body is built again.
inline constexpr float kJohnnyLeaveSeconds = 0.3f;
enum class JohnnyStep : std::uint8_t {
  Keep = 0,
  Wear = 1,      // build Johnny's body; it glitches in once there
  GlitchOut = 2, // play his glitch out, begin leaving
  BackToV = 3,   // build their V's body again
  Stay = 4,      // Johnny again while leaving: the leave is off
};
JohnnyStep JohnnyStepOf(bool wears, bool shown, float leaving);

// One sample of our V, every state sent (30 Hz).
struct Sample {
  std::uint64_t timeUs{};
  proto::Vec3 position;
  proto::Quat orientation;
  bool mounted{}; // in a vehicle: its jumps are the vehicle's
  bool settled{}; // sitting or lying (a workspot)
  proto::Place place{};
};

// What to send of our V for this sample.
struct Body {
  bool held{}; // the body is elsewhere: send `position`, `orientation` (not V's), no velocity
  proto::Vec3 position;
  proto::Quat orientation;
  // The body was just left: hold its pose as it was at this time (the
  // sample's clock).
  std::optional<std::uint64_t> holdPoseFrom;
  bool releasePose{}; // back in the body: the live pose again
  // A jump no move of ours announced (Arriving): a quest's teleport.
  bool unsaidJump{};
};

class Tracker {
public:
  Body Feed(const Sample &sample);
  // What the others are told (player unset). Changes only with the place or
  // the flags, not with every sample.
  const proto::Elsewhere &State() const { return m_state; }
  // The body is held, an unexplained teleport included.
  bool Holding() const { return m_moved; }
  // A move of ours begins at `nowUs` (the samples' clock), the jump not seen
  // yet: on its way until a sample shows it (the body held then), a sample
  // shows our V within kLandedMetres of `to`, or kTeleportUs of samples pass
  // without either (a short move). `to`: where the move puts our V, when it
  // knows (a teleport's spot; not a fast travel to a point's node).
  void Arriving(std::uint64_t nowUs, std::optional<proto::Vec3> to = std::nullopt);
  // On its way: a move of ours begun, or a jump in the city whose body is
  // held where it was (another world's hold is where V's body really is).
  bool OnItsWay() const;
  // Where our V stands for what starts at this moment, never where it was
  // before a move: the destination of a move of ours from the moment it is
  // said (Arriving), before the teleport and before any sample shows it;
  // else the last sample's place (the engine's, each script tick: from the
  // jump's sample on, where V landed, behind a loading screen too). Not
  // known (nullopt) while a move of ours to a place not said (a fast
  // travel's node) has not shown in a sample yet, and before any sample.
  std::optional<proto::Vec3> Here() const;
  void Reset() { *this = {}; }

private:
  struct Kept {
    std::uint64_t timeUs{};
    proto::Vec3 position;
    proto::Quat orientation;
    bool settled{};
  };
  void Leave(const Kept &body, std::uint64_t nowUs, bool confirmed, Body &out);
  void Return(const Sample &sample, Body &out);

  std::optional<Sample> m_last;                             // the previous sample
  std::optional<Kept> m_real;                               // the last sample of V with its body
  std::optional<std::pair<std::uint64_t, Kept>> m_lastJump; // when, and V just before it
  bool m_moved{}, m_confirmed{};
  std::uint64_t m_movedAtUs{}, m_endedAtUs{};
  std::optional<std::uint64_t> m_arrivingAtUs; // a move of ours begun, not seen yet
  std::optional<proto::Vec3> m_arrivingTo;     // and where it goes, when said
  proto::Place m_place{};                      // as told (kept on the way back)
  Kept m_anchor;
  proto::Elsewhere m_state;
};

// Our own V's recent poses (the plugin's pose stream), to hold the body's
// pose as it was before the jump. Keeps kPoseHistoryUs behind the newest.
class PoseHistory {
public:
  void Push(std::uint64_t timeUs, const proto::PoseState &pose);
  // The newest pose at or before `timeUs` (the oldest kept when all are
  // newer); nullopt when there is none.
  std::optional<proto::PoseState> At(std::uint64_t timeUs) const;
  std::size_t Size() const { return m_poses.size(); }

private:
  std::deque<std::pair<std::uint64_t, proto::PoseState>> m_poses;
};
} // namespace tandem::elsewhere
