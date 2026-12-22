#pragma once

// A teleport of ours held until its ground is there (docs/architecture/
// travel.md, "Landing"; Landing.reds asks it each tick through
// TandemStory.Landing*, StoryNatives.reds).
//
// A teleport puts our V on its spot at once; what it should stand on may
// come later: the ground streaming in (from far off: coop-arrive-load
// 2026-11-21, boss-cerberus 2026-12-21), or a body of our world that is
// not there yet: a lift's cabin our copy has at another floor or has not
// placed, a platform or a train that moved on (pair-devices-lift-paused,
// 2026-12-22: the partner sent beside our V in a lift's cabin at the top,
// its own cabin elsewhere, fell 44 m). Two holds:
// - while the spot stands on something (a floor, a partner on the ground
//   or carried), our V dropped more than kDropMetres under it is put back
//   at once: no fall long enough to hurt, until it has stood at the spot's
//   height kStoodSeconds (its ground came) or kHoldSeconds went by
//   (landing lost). With a partner named, the spot moves with it (its
//   cabin, its platform): our V goes where its ground is now. Put back
//   kFeetHolds times beside a partner and dropping still, the spot is the
//   partner's own place, its feet, which stand on something (2 m behind
//   it is often off a ledge, a balcony, a bridge or outside a small lift
//   cabin), and its hold starts again;
// - for kGuardSeconds, a fall of more than kFallMetres under the spot is
//   put back, kFallBacks times at most (the hold's end or a spot in the
//   air: a test's teleport up, a partner jumping).
// Times count the ticks the game runs (each at most kTickCap): a loading
// screen does not eat them.

#include "tandem/movement.hpp"
#include "tandem/protocol.hpp"

#include <cstdint>

namespace tandem::landing {
inline constexpr float kDropMetres = 2.5f;  // more than a step down: its ground is missing
inline constexpr float kLevelMetres = 0.5f; // standing at the spot's height
inline constexpr float kNearMetres = 10.f;  // horizontally from the spot
inline constexpr float kFallMetres = 45.f;  // more than any drop to a landing below
inline constexpr float kStoodSeconds = 1.f;
inline constexpr float kHoldSeconds = 15.f;
inline constexpr float kGuardSeconds = 30.f;
inline constexpr int kFallBacks = 5;
inline constexpr float kTickCap = 0.1f;
inline constexpr int kFeetHolds = 2;
// How near our V a spot must be for a trace down there to mean something
// (Travel.PlainHopMetres: a hop seen as it goes, within the world around
// our V); farther, the collision may not be there yet.
inline constexpr float kTraceMetres = 40.f;

enum class Act : std::int32_t {
  None = 0,
  Hold = 1,  // dropped under a spot that stands on something: put back on Target()
  Back = 2,  // a long fall: put back on Target()
  Lost = 3,  // still falling at the end: left to the game's own rescue
  Stood = 4, // the hold is over: it stood at the spot's height (once, after a Hold)
  Feet = 5,  // held kFeetHolds times beside a partner: put on Target(), its own place now
};

// Whether a partner standing this way stands on something our V can stand
// on beside it (a floor, a cabin, lying down); not in the air, climbing, on
// a ladder or swimming.
bool StandsOn(movement::Placement placement);

// Before a teleport beside a partner standing as `partnerStands` says:
// whether our V goes to the partner's own place rather than the spot behind
// it, whose trace down found no ground (`groundBehind`) `metresAway` from
// our V. A trace far off proves nothing (its collision not streamed yet):
// the spot behind then, and the hold moves to the feet if it must.
bool ToFeet(float metresAway, bool groundBehind, bool partnerStands);

class Guard {
public:
  // Our V just sent to `spot`. `hold`: the spot stands on something.
  // `partner`: where the partner it was sent beside stood then (W of the
  // script's vector 0: none, the spot is fixed). A spot on the partner
  // (ToFeet) is at its feet already.
  void Start(const proto::Vec3 &spot, bool hold, const proto::Vec3 *partner, float nowSeconds);
  // Each tick: our V `at`; the partner where it stands now and whether it
  // stands on something (no partner, or not heard: the spot as it was).
  Act Step(const proto::Vec3 &at, const proto::Vec3 *partner, bool partnerStands, float nowSeconds);
  bool Active() const { return m_active; }
  // Where to put our V back: the spot, moved as its partner moved.
  proto::Vec3 Target() const { return m_target; }
  int Holds() const { return m_holds; }
  int Backs() const { return m_backs; }
  bool AtFeet() const { return m_atFeet; }

private:
  proto::Vec3 m_spot, m_partnerFrom, m_target;
  bool m_active{}, m_holding{}, m_withPartner{}, m_atFeet{};
  float m_last{}, m_elapsed{}, m_holdFrom{}, m_stood{};
  int m_holds{}, m_backs{};
};
} // namespace tandem::landing
