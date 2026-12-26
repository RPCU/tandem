#pragma once

// A teleport of ours held until its ground is there (docs/architecture/
// travel.md, "Landing"; Landing.reds asks it each tick through
// TandemStory.Landing*, StoryNatives.reds).
//
// A teleport puts our V on its spot at once; what it should stand on may
// come later: the ground streaming in (from far off: coop-arrive-load
// 2026-11-21, boss-cerberus 2026-12-21, call 2026-12-23 at 1080p with the
// crowd at High), or a body of our world that is not there yet: a lift's
// cabin our copy has at another floor or has not placed, a platform or a
// train that moved on (pair-devices-lift-paused, 2026-12-22: the partner
// sent beside our V in a lift's cabin at the top, its own cabin elsewhere,
// fell 44 m).
// One rule, every teleport of ours: until the spot's ground is there, our
// V dropped more than kDropMetres under the spot (falling, near it) is put
// back on it, as often as it takes. The ground is there when a trace down
// the static collision under the spot (the script's, once a tick while
// WantsGround) finds:
// - for a spot that stands on something (`hold`: a floor, a partner on the
//   ground or carried), a floor within kFloorMetres under it;
// - for a spot that may be in the air (a test's teleport, a partner in
//   the air), any ground within kGroundMetres: our V falls to it, its own
//   fall;
// - either, water between the spot and that ground: our V falls in.
// The trace does not see what is not static collision: a lift's cabin, a
// moving platform, a vehicle (its roof, a boat), the water's surface. A
// spot on those is proven by our V standing there: the guard is over once
// our V has stood still on something near the spot (kStoodSeconds at any
// height, kLandedSeconds at the spot's height), or swims. With a partner
// named, the spot moves with it (its cabin, its platform): our V goes
// where its ground is now. Put back kFeetHolds times beside a partner and
// dropping still, the spot is the partner's own place, its feet, which
// stand on something (2 m behind it is often off a ledge, a balcony, a
// bridge or outside a small lift cabin).
// Not proven in kWaitSeconds (a world that never streams the spot, a body
// that never comes, a spot under its own surface), our V falling still is
// put back on ground it knows (Return): where it stood before the teleport,
// else its partner's present place, each guarded as a new spot; none left,
// landing lost, left to the game's own rescue. Proven
// with our V already fallen through (it fell before the collision came:
// more than kDropMetres under the spot, or under the ground found):
// put back on it once, then over once it is seen there, above that ground.
// The teleport lands a few ticks later (until then V is read where it
// was): nothing is judged until our V is seen near the spot, or
// kArriveSeconds; seen near once, our V gone from it (more than kNearMetres
// off: its own way, a quest's or the game's teleport) ends the guard.
// Only a V that falls is put back: in the air by its state machine (or
// unknown), or "on the ground" while it drops faster than kCarrySpeed.
// One carried (a moving lift, a workspot, a scene: movement::Placement
// Platform), standing, climbing or swimming is never fallen, whatever its
// height (pair-devices-lift 2026-12-22: our V stood at the top of a lift's
// shaft, rode its cabin down 45 m 20 s after the teleport, and was put back
// up as fallen, into the empty shaft).
// Times count the ticks the game runs (each at most kTickCap): a loading
// screen does not eat them.

#include "tandem/movement.hpp"
#include "tandem/protocol.hpp"

#include <cstdint>

namespace tandem::landing {
inline constexpr float kDropMetres = 2.5f;  // more than a step down: its ground is missing
inline constexpr float kLevelMetres = 0.5f; // standing at the spot's height
inline constexpr float kNearMetres = 10.f;  // horizontally from the spot
inline constexpr float kFloorMetres = kDropMetres + kLevelMetres; // a floor under a spot
// Under the ground the trace found by more than this, falling: through it
// (a floor that came while our V was 0.1 to 2.5 m under the spot ended the
// guard, and our V fell on below it unwatched: the C++ review of
// 2026-12-23, 14 to 155 of 201 arrival moments lost at 30 fps). Falling
// under it by less: no decision, traced again next tick (ending the guard
// there lost a V the engine does not lift onto the floor: CI 2026-12-24,
// 15 to 44 of 201 at 20 to 120 fps).
inline constexpr float kUnderMetres = 0.1f;
inline constexpr float kGroundMetres = 500.f; // the trace's reach under a spot
inline constexpr float kFallMetres = 45.f;    // a fall again after a put-back on found ground
inline constexpr float kStoodSeconds = 1.f;
inline constexpr float kLandedSeconds = 0.25f;
inline constexpr float kWaitSeconds = 60.f;
// After kWaitSeconds, how long a V not falling that tick (just put back)
// waits for its next fall to be put on known ground (optics 42 2026-12-23:
// the 60 s ran out on the tick after a hold, the guard let go, and V fell
// 110 m to the game's rescue with no landing lost said).
inline constexpr float kSpareSeconds = 5.f;
inline constexpr float kArriveSeconds = 3.f;
inline constexpr float kCarrySpeed = 4.f;  // m/s down: faster is a fall, not a ride
inline constexpr float kStillSpeed = 0.5f; // m/s up or down: standing still
// How long a put-back has to be seen at its spot before a fall counts
// again (the teleport lands a few ticks later: until then V is read where
// it was).
inline constexpr float kLandSeconds = 2.f;
inline constexpr float kTickCap = 0.1f;
inline constexpr int kFeetHolds = 2;
// How near our V a spot must be for a trace down there to mean something
// (Travel.PlainHopMetres: a hop seen as it goes, within the world around
// our V); farther, the collision may not be there yet.
inline constexpr float kTraceMetres = 40.f;
// The trace under the spot this tick (Step's `groundBelow`): metres from
// the spot down to the static collision it hit, or one of these.
inline constexpr float kNotTraced = -2.f; // none this tick
inline constexpr float kNoGround = -1.f;  // traced: nothing within kGroundMetres

enum class Act : std::int32_t {
  None = 0,
  Hold = 1,  // dropped under a spot whose ground is not there yet: put back on Target()
  Back = 2,  // fallen through before its ground came: put back on Target(), once
  Lost = 3,  // still falling at the end: left to the game's own rescue
  Stood = 4, // the hold is over: it stood at the spot's height (once, after a Hold)
  Feet = 5,  // held kFeetHolds times beside a partner: put on Target(), its own place now
  // No ground in kWaitSeconds: put on Target(), where our V stood before the
  // teleport (ReturnedTo From) or its partner's present place (Partner),
  // guarded there as a new spot.
  Return = 6,
};

// Where a Return put our V.
enum class Returned : std::int32_t { None = 0, From = 1, Partner = 2 };

// Whether a partner standing this way stands on something our V can stand
// on beside it (a floor, a cabin, lying down); not in the air, climbing, on
// a ladder or swimming.
bool StandsOn(movement::Placement placement);

// Whether our V, its PlayerState flags `flags` (movement::Pack) as a
// teleport of ours starts, stands on the ground there: that place is a
// Return's (Guard::Start's `from`). Carried (a lift, a car, a scene),
// in the air, climbing, swimming, down or not known: no.
bool StoodOnGround(std::uint16_t flags);

// Before a teleport beside a partner standing as `partnerStands` says:
// whether our V goes to the partner's own place rather than the spot behind
// it, whose trace down found no ground (`groundBehind`) `metresAway` from
// our V. A trace far off proves nothing (its collision not streamed yet):
// the spot behind then, and the hold moves to the feet if it must.
bool ToFeet(float metresAway, bool groundBehind, bool partnerStands);

// Our V waiting for a lost line (session.md, "Coming back by itself") falls,
// put out of a car at speed or on a bridge: set on the ground `below` metres
// under it (-1: none traced) before it falls deep. In a seat, swimming, on a
// ladder: no.
inline constexpr float kSetDownFrom = 2.f;
bool SetDown(std::uint16_t flags, bool seated, float below);

class Guard {
public:
  // Our V just sent to `spot`. `hold`: the spot stands on something.
  // `partner`: where the partner it was sent beside stood then (W of the
  // script's vector 0: none, the spot is fixed). A spot on the partner
  // (ToFeet) is at its feet already. `from`: where our V stood on the
  // ground before the teleport (null: not known, not on the ground), the
  // first Return's place.
  void Start(const proto::Vec3 &spot, bool hold, const proto::Vec3 *partner, float nowSeconds,
             const proto::Vec3 *from = nullptr);
  // Each tick: our V `at`; the partner where it stands now and whether it
  // stands on something (no partner, or not heard: the spot as it was);
  // our V's own PlayerState flags (movement::Pack; 0: not known); the trace
  // under Target() when WantsGround asked for one (`groundBelow`: metres
  // down to the static collision, kNoGround, or kNotTraced) and whether
  // water lies between the spot and that ground (`water`).
  Act Step(const proto::Vec3 &at, const proto::Vec3 *partner, bool partnerStands, float nowSeconds,
           std::uint16_t ourFlags = 0, float groundBelow = kNotTraced, bool water = false);
  bool Active() const { return m_active; }
  // Whether this tick wants the trace under Target(): a guard that runs, its
  // ground not found yet.
  bool WantsGround() const { return m_active && !m_proven; }
  bool Proven() const { return m_proven; }
  // Where to put our V back: the spot, moved as its partner moved.
  proto::Vec3 Target() const { return m_target; }
  int Holds() const { return m_holds; }
  int Backs() const { return m_backs; }
  bool AtFeet() const { return m_atFeet; }
  // The last Return's place (None: none yet).
  Returned ReturnedTo() const { return m_returned; }

private:
  // A spot guarded anew (a Return's): its own wait, arrival and proof.
  void Restart(const proto::Vec3 &spot, const proto::Vec3 *partner);

  proto::Vec3 m_spot, m_partnerFrom, m_target, m_from;
  bool m_active{}, m_hold{}, m_withPartner{}, m_atFeet{}, m_haveZ{}, m_backLanding{};
  bool m_arrived{}, m_proven{}, m_haveFrom{}, m_triedPartner{};
  Returned m_returned{};
  float m_last{}, m_elapsed{}, m_stood{}, m_still{}, m_landed{}, m_lastZ{}, m_landing{};
  // How far under the spot a put-back's ground is (Back): seen above it, landed.
  float m_ground{kDropMetres};
  int m_holds{}, m_backs{};
};
} // namespace tandem::landing
