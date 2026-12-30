#pragma once

// A remote driver's car: its recent states, and where to draw the copy now.
// Drawn in the past as far as its own stream needs (kDelaySlew). The
// states give a reference: a cubic
// through the two states around that moment and their velocities, its
// orientation on a cubic too (the slopes their neighbours give: the turning
// speed runs on through each state); past the newest state, on along its
// velocity and turning for as long as a normal gap between states lasts,
// then easing down (kEaseAccel), never running on at full speed. The copy
// drawn follows the reference, its position and velocity continuous from
// frame to frame: what the states say the car did (their velocities' own
// change: a car braking, turning, stopping at a wall) it does at once; any
// other change of the reference (a guess left for the states, a hitch of
// the driver's game that froze its car while the clock ran, a hitch of our
// own) it takes out at kCorrectAccel at most, along the motion, never
// backwards while the car moves. Metres apart (kSnapM): put there.
// docs/architecture/vehicles.md, "VehicleTrack".
//
// And whose wheel it is (docs/architecture/garage.md): who may drive a
// partner's car.

#include "tandem/interpolation.hpp"
#include "tandem/protocol.hpp"

#include <cstdint>
#include <deque>
#include <optional>

namespace tandem::sync {
struct VehicleView {
  bool valid{};
  proto::Vec3 position;
  proto::Quat orientation;
  proto::Vec3 velocity;
  bool extrapolated{};
  float worldRate{}; // how fast its driver's world ran then (0: not known)
};

// May a partner take the wheel of `owner`'s car? Its owner's word
// (proto::CarLend; Crew when it said none), whether the owner sits in that
// car now, and whether the owner is still in the session (a car whose owner
// left is no one's: nobody drives it off).
struct DriveAsk {
  proto::Lend lend{proto::Lend::Crew};
  bool ownerAboard{};
  bool ownerInSession{};
};
bool MayDrive(const DriveAsk &ask);

// The moment a remote car is drawn at, frame after frame: it runs with our
// own clock and moves toward the target (the host clock less the delay) by
// at most a tenth of the time that passed, so a step of the clock estimate or
// of the delay is spread over frames instead of moving the car at once (at
// 20 m/s a car moves 2 cm a millisecond: under a passenger's camera a 10 ms
// step was a 20 cm jolt). A target farther than kSnapUs is taken at once.
class RenderClock {
public:
  static constexpr std::uint64_t kSnapUs = 250'000;
  static constexpr double kSlew = 0.1;

  std::uint64_t At(std::uint64_t localUs, std::uint64_t targetUs);
  // The last At's snap: how far the moment was from its target when taken
  // at once (us, below 0: behind it), else 0.
  std::int64_t SnappedUs() const { return m_snappedUs; }

private:
  std::uint64_t m_localUs{};
  double m_renderUs{};
  bool m_have{};
  std::int64_t m_snappedUs{};
};

class VehicleTrack {
public:
  // (as before 0.4.1, SetAsBefore) On along the velocity this long, then
  // held; a correction faded, a bigger one than kMaxBlendM a snap.
  static constexpr std::uint64_t kExtrapolateUs = 500'000;
  // A car is drawn as far back as its own stream needs (a sync::Track fed
  // with its states: transit, their interval, twice the jitter, an interval
  // more on loss, at most Track::kMaxDelayUs), its driver's body's delay
  // the floor it moves toward (Track::FloorDelay). The delay moves by at
  // most kDelaySlew of the time passing, either way, whichever leads: the
  // copy's speed is that much off meanwhile (a body's grows at
  // Track::kDelayGrow, 10 %: a car 10 % slow is seen). Twice as much is a
  // change of speed one may see; half, twice as long extrapolated before
  // the delay holds the next state.
  static constexpr double kDelaySlew = 0.03;
  static constexpr float kMaxBlendM = 5.f;
  static constexpr float kBlendSpeed = 6.f; // m/s at most
  static constexpr std::size_t kMaxSamples = 32;
  // Past the newest state: on at its speed (CarryS) for kCarryGaps times the usual
  // gap between states (kFirstGapS until one is measured), then slowing at
  // kEaseAccel (m/s2) until it stands.
  static constexpr float kCarryGaps = 1.5f;
  static constexpr float kFirstGapS = 0.033f;
  static constexpr float kEaseAccel = 8.f;
  // The copy's acceleration beyond what the states' velocities show, at
  // most (m/s2, under 1 g: a passenger's camera rides in it), its correction
  // toward the reference kCorrectSpeed fast at most and over about
  // kSettleSeconds; its orientation's the same (rad/s2, rad/s), plus
  // kTurnPerAccel rad/s2 a m/s2 the states' velocities change by (a crash
  // spins). A copy kSnapM off, or turned over from it
  // (kTurnSnapRad), is put on the reference.
  // The fade it replaces moved at 6 m/s from its first frame, and a hitch
  // of the driver's game ran the copy 6.4 m on and snapped it back in one
  // frame (ride passes, 2026-12-23; tests/vehicle_drive_test.cpp).
  static constexpr float kCorrectAccel = 8.f;
  static constexpr float kCorrectSpeed = 10.f;
  static constexpr float kSettleSeconds = 0.25f;
  static constexpr float kTurnSettleRate = 1.f;
  static constexpr float kTurnSettleAccel = 4.f;
  static constexpr float kTurnPerAccel = 0.2f;
  // A change the states show faster than this (m/s2: a wall, a crash) is
  // taken at once even from a guess the copy was on.
  static constexpr float kImpactAccel = 30.f;
  // Nothing heard, and not that its driver's game is frozen (below): its
  // states are lost while it drives on, so does the copy, this long, then
  // eased down (kEaseAccel).
  static constexpr float kLostCarryS = 1.f;
  // The newest state said again (its number and all): the driver's game is
  // frozen, its car with it (netcode::FrozenWatch). The copy brakes this
  // hard (m/s2) and gets going again as hard once the states are back:
  // stopped at 8 it ran 32 m past a car at 25 m/s frozen 2 s and was put
  // back; stopped at 18 and off again at 8 it fell 20 m behind (528 cases
  // on recorded drives: 0 jumps, 0.4.0's 139).
  static constexpr float kFrozenAccel = 18.f;
  // Ahead of a frozen car by less than this, the copy waits for it (at 40
  // m/s it takes 44 m to stop); kSnapM is for a car that may be elsewhere.
  static constexpr float kFrozenSnapM = 80.f;
  static constexpr float kFrozenNearM = 3.f;
  // Our own world moved this much less than the time that went by, nothing
  // heard meanwhile: every game stood (a pause menu), no time for the copy.
  static constexpr float kStoodS = 0.1f;
  // Said to be in another car: a state this near where the car it left would
  // be is still that one's (a late one), so many of them at most.
  static constexpr float kOldCarM = 0.5f;
  static constexpr std::uint8_t kMostOldStates = 8;
  // The states' change of velocity their pace held back in a frame is owed
  // (taken in the frames after) from this much (m/s); less goes to the
  // correction.
  static constexpr float kOwedMs = 0.5f;
  // A car heard again within this long of its newest state, no farther from
  // it than a car gets to meanwhile (Reached: at the faster of the two
  // states' speeds, sped up by kReachAccel, and kReachM), is the same car
  // (Push): eased, never put. Later, when less than kMaxBlendM off its guess.
  static constexpr float kHeardAgainS = 2.f;
  static constexpr float kReachAccel = 10.f; // m/s2
  static constexpr float kReachM = 0.5f;
  static constexpr float kSnapM = 20.f;
  // Unheard longer or farther off than those, but heard on its own way: both
  // states driving (kLineMs) and heading alike (kLineTurn, the cosine), the
  // car within kLineSideM of the line of its heading through where the guess
  // holds it, kLineM ahead or behind at most, silent for kLineS at most. The
  // copy goes over the road its car drove, so it is eased (30 m in some 4 s
  // at kCorrectSpeed), not put; put after all once its car turns off, the
  // copy that far to its side.
  static constexpr float kLineS = 5.f;
  static constexpr float kLineM = 45.f;
  static constexpr float kLineSideM = 3.f;
  static constexpr float kLineMs = 3.f;
  static constexpr float kLineTurn = 0.95f;
  // Turned over (the up axes this far apart) or this far round, put; a
  // corner taken while unheard is eased.
  static constexpr float kTurnSnapRad = 1.f;
  static constexpr float kTurnMostRad = 2.4f;
  // Given no step (tests; a game whose engine time we cannot read), a
  // frame moves the copy by its render step, kMaxFrameS at most (the
  // engine's own longest: riderec-61's world steps never passed 66.0 ms),
  // the rest corrected; one longer than kResetS (not drawn meanwhile)
  // starts on the reference.
  static constexpr float kMaxFrameS = 0.066f;
  static constexpr float kResetS = 1.f;
  // Longer between two states, or a bigger turn (a teleport, a crash's
  // spin): their orientation is slerped, not on the cubic.
  static constexpr float kCubicSpanS = 0.3f;
  static constexpr float kCubicTurnRad = 0.5f;

  // What Push did beyond keeping the state: started the stream over from
  // it (the driver's clock went back: a stamp not past the newest's), or a
  // new stream (later than the guess lasts, not where it holds the car);
  // the gap to the newest state (below 0: before it) and how far the state
  // is from the guess. Rare: the plugin logs each.
  enum class Restart : std::uint8_t { None, ClockBack, NewStream };
  struct Pushed {
    Restart restart{Restart::None};
    float gapS{};
    float apartM{};
    bool frozen{}; // said again for the first time: its driver's game is frozen
  };
  Pushed Push(const proto::VehicleState &state);
  // Its driver left the car or took another (proto::Seat): the states after
  // the silence are a new stream, however soon and near. One said while the
  // states still come changes nothing.
  void SeatChanged();
  // Its driver took another car: the next state is that one's, whatever the
  // gap (the car it left may still roll as the same stream, vehicle-combat.md).
  void AnotherCar() {
    m_anotherCar = true;
    m_oldStates = 0;
  }
  // Where the car is drawn at `renderUs` (host clock, the car's delay
  // applied). Called once a frame: the reference is the states at
  // `renderUs`; the copy moves on from the last frame by `stepS` of motion,
  // the engine's own undilated step this frame (FrameInfo.details), and
  // changes speed at its bounds over it. That step is the world's on a
  // normal frame, to the microsecond, with none of our clock read's spread;
  // in slow motion the real time (the driver's car is not slowed); in a
  // freeze of ours the engine's, held as the world's (66 ms at most): the
  // copy moves that much and catches up as a car can. Below 0: the render
  // step, kMaxFrameS at most.
  VehicleView At(std::uint64_t renderUs, float stepS = -1.f);
  // The same, the moment smoothed (RenderClock): `targetUs` on the host
  // clock, `localUs` our own clock now.
  VehicleView Draw(std::uint64_t localUs, std::uint64_t targetUs, float stepS = -1.f) {
    const auto renderUs = m_clock.At(localUs, targetUs);
    const auto view = At(renderUs, stepS);
    m_trace.momentSnapUs = m_clock.SnappedUs();
    return view;
  }
  bool Empty() const { return m_samples.empty(); }
  // The newest state's own velocity: its car's, not the copy's (which may
  // wait for it, eased to a stand in a silence).
  std::optional<proto::Vec3> SaidVelocity() const {
    return m_samples.empty() ? std::nullopt : std::optional(m_samples.back().velocity);
  }
  // How fast its game's world ran at a moment (proto::UnpackRate): between two
  // states the faster of theirs; 0 when neither knows.
  float WorldRateAt(std::uint64_t renderUs) const;
  // (tests) Drawn as before 0.4.1: the orientation slerped between the two
  // states, on at full speed 500 ms past the newest, a correction faded
  // exponentially (Fade): a drive measured both ways
  // (tests/vehicle_drive_test.cpp).
  void SetAsBefore(bool on) { m_asBefore = on; }

  // What the states say at a moment, before the copy follows it.
  struct Reference {
    proto::Vec3 position;
    proto::Vec3 velocity;
    proto::Quat orientation;
    float accel{};  // m/s2 the states' own velocities change by
    float change{}; // m/s they change by over its span
    bool extrapolated{};
    bool onChord{};          // between states, on the chord (the ride record)
    std::uint32_t fromSeq{}; // extrapolated: from this state
    // The states' own velocity there (between two: blended), what a copy
    // put on the reference takes; never the chord's (a jump's distance over
    // its gap is no car's speed).
    proto::Vec3 statesVelocity;
  };
  Reference ReferenceAt(std::uint64_t renderUs) const;
  // A state later than this past the newest one (a usual gap's while, then
  // the time a car takes to stop at kEaseAccel) ends a silence: not where
  // the guess holds the car, nor where it could have got to (kHeardAgainS),
  // it starts a new stream (Push).
  float GuessLastsS() const;
  // Could the car have gone from the one to the other in that time?
  static bool Reached(const proto::VehicleState &from, const proto::VehicleState &to);
  // Heard again on its own way (kLineS): `guess` where it was held to be.
  static bool OnItsWay(const proto::VehicleState &from, const proto::VehicleState &to,
                       const proto::Vec3 &guess);
  // From `a` to `b` faster than both their speeds by more than the cubic
  // allows (Between), over kMaxFrameS at least (a stamp and its world
  // differ by up to one engine step): a jump of the car, put there, never
  // eased.
  static bool Jumped(const proto::VehicleState &a, const proto::VehicleState &b);

  // What the last At drew from (the ride record, plugin/src/ride_record.cpp):
  // the moment, the newest state's stamp, how many states lie past the
  // moment, the reference's branch (Branch) and how far the copy is off it
  // (before 0.4.1, SetAsBefore: the fading correction's size).
  enum class Branch : std::uint8_t { None, First, Cubic, Chord, Along, Held };
  // Why the copy was put on its reference rather than moved to it: never
  // drawn or a new stream (First), a long frame not drawn (kResetS), the
  // moment before the stream's first state, a jump of the car, or farther
  // than kSnapM. `putM`: how far from where the copy was (0 if it never
  // was). Rare: the plugin logs each (Runtime::VehicleOf).
  enum class Put : std::uint8_t { None, First, Long, BeforeFirst, Jump, Snap };
  struct Trace {
    std::uint64_t renderUs{};
    std::uint64_t newestUs{};
    std::uint32_t ahead{};
    Branch branch{Branch::None};
    float offsetM{};
    Put put{Put::None};
    float putM{};
    std::int64_t momentSnapUs{}; // Draw's moment taken at once (RenderClock::kSnapUs)
  };
  const Trace &LastTrace() const { return m_trace; }

private:
  VehicleView AtBefore(std::uint64_t renderUs);
  // How long the guess goes on at the newest state's speed: a usual gap's
  // while (kCarryGaps); longer when its states are lost (kLostCarryS), or,
  // once its driver's game is known frozen or its driver out of it, up to
  // where the copy had got by then (ToldS).
  float CarryS() const;
  float ToldS() const; // past the newest state, the moment that was known
  std::uint64_t DrawnUpTo() const;
  // The way and the speed `aheadS` past the newest state, at `speed` in it.
  struct Glide {
    float way{}, speed{};
    bool braking{}; // for a frozen game
  };
  static Glide On(float speed, float carryS, float ease, float aheadS);
  Glide GlideOn(float speed, float aheadS) const;
  static float StepOf(float sinceS, float stepS); // a frame's motion
  float EaseAccel() const { return m_frozen ? kFrozenAccel : kEaseAccel; }

  Trace m_trace;
  std::deque<proto::VehicleState> m_samples;
  std::uint32_t m_lastSeq{};
  bool m_haveSeq{};
  bool m_seatChanged{};
  bool m_anotherCar{};
  std::uint8_t m_oldStates{};
  bool m_frozen{};
  std::uint64_t m_heldUs{};      // of the time past the newest state, what every game stood
  bool m_resumed{};              // back from a freeze, the copy not on its car yet
  bool m_onLine{};               // heard again on its way, far off: the same (OnItsWay)
  std::uint64_t m_onLineUs{};    // ... from this state on
  std::uint64_t m_knownFromUs{}; // the moment drawn when either was learnt
  float m_gapS{kFirstGapS};      // the usual gap between states
  std::uint64_t m_lastRenderUs{};
  // The copy as drawn last, and the reference it followed.
  bool m_haveDrawn{};
  // The newest state At checked for a jump (Jumped).
  std::uint32_t m_checkedSeq{};
  bool m_haveChecked{};
  proto::Vec3 m_drawnPosition{}, m_drawnVelocity{}, m_drawnSpin{};
  proto::Quat m_drawnOrientation{0.f, 0.f, 0.f, 1.f};
  Reference m_reference;
  proto::Vec3 m_referenceSpin{};
  proto::Vec3 m_owed{}; // the states' change of velocity the bound held back
  float m_owedAccel{};  // the pace the states showed it at (m/s2), paid at it
  // (as before) a correction's offset; the guess left.
  proto::Vec3 m_offset{};
  std::optional<proto::VehicleState> m_guess;
  RenderClock m_clock;
  bool m_asBefore{};
};

// A partner's car as our game draws it: its states (VehicleTrack), its own
// stream's pace (a sync::Track fed with them, VehicleTrack::kDelaySlew) and
// the moment drawn. The plugin's Runtime and the ride replays
// (tests/ride_replay_test.cpp) run this same code.
class RemoteCar {
public:
  // `arrivalHostUs`: when it came, on the host clock.
  VehicleTrack::Pushed Push(const proto::VehicleState &state, std::uint64_t arrivalHostUs);
  struct Drawn {
    VehicleView view;
    std::uint64_t delayUs{};
    std::uint64_t targetDelayUs{}; // the delay it moves toward
    std::uint64_t targetUs{};      // the host's now less the delay
  };
  // Once a frame: `localUs` the frame's moment on our clock, `hostNowUs` the
  // same on the host's. As far back as its own stream needs (its states come
  // 33 to 85 ms apart, a body's 33: drawn with the body's 66 ms, most frames
  // were guesses past the newest state, riderec-61), no less than its
  // driver's body, `bodyDelayUs` (0: none known): the pace's floor, so the
  // delay moves by kDelaySlew at most either way, whichever of the two
  // leads. `stepS`: VehicleTrack::At. `smooth`: the moment through a
  // RenderClock (off: a test's).
  Drawn Draw(std::uint64_t localUs, std::uint64_t hostNowUs, std::uint64_t bodyDelayUs,
             float stepS = -1.f, bool smooth = true);
  void SeatChanged() { m_car.SeatChanged(); }
  void AnotherCar() { m_car.AnotherCar(); }
  const VehicleTrack &Car() const { return m_car; }

private:
  VehicleTrack m_car;
  Track m_pace{30, VehicleTrack::kDelaySlew};
};
} // namespace tandem::sync
