#pragma once

// Riding on the back of a partner's bike (docs/architecture/vehicles.md, "On
// the back of a bike"): who is offered the seat behind the rider, where that
// seat is on each kind of bike, and when its passenger comes off. The
// scripts read the world into these values and do what they answer
// (`TandemPillion`, plugin/src/body_natives.cpp, BodyNatives.reds).

#include "tandem/pose.hpp"
#include "tandem/protocol.hpp"

#include <array>
#include <cstdint>
#include <optional>
#include <string_view>

namespace tandem::pillion {
// What a V asking for the driver's seat of a vehicle gets: the game's own
// answer (alone, a car, an empty bike, an NPC's bike); the seat behind the
// partner who sits on it; nothing (never the partner thrown off its bike).
enum class Offer : std::uint8_t { Game = 0, Back = 1, None = 2 };
struct Asked {
  bool inSession{};
  bool bike{};
  bool driverSeat{};   // the seat asked for is the rider's
  bool partnerRides{}; // a partner's puppet holds that seat
  bool hasBack{};      // the bike has our seat (given it)
  bool backFree{};     // nobody sits in it nor is on the way to it
  float speed{};       // m/s
};
inline constexpr float kBoardSpeed = 1.f; // m/s, as puppets::kSeatMoveStill
Offer OfferFor(const Asked &asked);

// The seat a passenger's puppet takes when it is not where its player says
// (its own bike here has no back seat: a mismatch, the switch off): never the
// rider's, which would hand it the bike.
bool MayTakeInstead(bool bike, bool driverSeat, bool askedDriverSeat);

// The back seat from the rider's, in the frame of the rider's seat slot:
// metres to the right, forward and up. By the bike's seating template
// (VehicleDataPackage.seatingTemplateOverride: its three families). None:
// a bike we do not know has no room we know of.
std::optional<proto::Vec3> SeatOffset(std::string_view seatingTemplate);

// The rider left the bike the hard way (its VehicleExit), the bike going at
// `speed` m/s: whether the one behind comes off with it. Thrown, knocked off
// or blown up: always, the bike goes down. Jumped off or dead: a bike still
// moving falls with nobody to steer it; one at a stand keeps its passenger.
inline constexpr float kFallSpeed = 3.f; // m/s
bool FallsWith(proto::ExitKind rider, float speed);

// How our V is thrown then: with the bike's own speed, capped, and up.
inline constexpr float kThrowMost = 12.f, kThrowUp = 3.f; // m/s
proto::Vec3 Throw(const proto::Vec3 &velocity);

// ---- the pose behind the rider ----

// The game has no passenger's animation for a bike: the body behind the
// rider gets on with the rider's own clip one seat back, and is then held on
// that clip's last frame, crouched to handlebars it does not hold (the
// sitting and riding clips are the driver's alone: seen in game, 2026-12-24).
// This gives it a posture of its own, whatever clip is under it: sat up on
// its seat, its feet where the clip has them on the bike, its hands on the
// rider's waist, its knees round the rider's hips. Drawn on a puppet by
// every game and on our own V, in first person too (engine/posestream.cpp):
// one rule, so our V's head is where the others see it. Nothing of it travels.

// A body's own bones, from its rig's reference pose: each bone's place in
// its parent's frame (metres) and its rotation there; the hips' height.
struct Body {
  std::array<proto::Vec3, pose::kBones> offset{};
  std::array<proto::Quat, pose::kBones> rest{};
  float hips{1.f};
};

// `pose` made the passenger's by `weight` (0: as it is, 1: whole). `seat`:
// from the rider's seat to this one, in the body's own axes (X right, Y
// forward, Z up), as SeatOffset gives it. `alone` (0 to 1): the rider got
// off, the hands rest on its own thighs instead of the rider's waist. `look`:
// where it looks (below), radians to the right; none: where `pose` has its
// head turned.
void SitBehind(pose::Pose &pose, const Body &body, const proto::Vec3 &seat, float weight,
               float alone = 0.f, std::optional<float> look = std::nullopt);

// ---- where the one behind looks ----

// The game turns the first-person camera, not V's body: its head and trunk
// face ahead whatever the look (129 degrees each way, 2026-12-24). So our V's
// look, `yaw` radians to the right of straight ahead, is put into its pose
// and into the one it sends: the head turns with it as far as a neck does,
// and SitBehind turns the trunk after the head, on every game alike.
inline constexpr float kLookAside = 1.2f; // rad, 69 degrees
// How far the trunk turns for a head turned `aside`, both to the right: not
// at all for a glance, then softly, this far at most. The hips stay on the
// seat, the hands on the rider, the head and the eyes where they are.
inline constexpr float kGlance = 0.30f, kTrunkMost = 0.35f; // rad: 17, 20 degrees
float TrunkTurn(float aside);
// The head of `pose` turned by `weight` to look that way, level.
void LookAside(pose::Pose &pose, const Body &body, float yaw, float weight);
// The look `seconds` later on its way from `now` to `wanted` (told some ten
// times a second, drawn every frame), quick at first and never a jump.
inline constexpr float kLookSettles = 0.12f, kLookFastest = 5.f; // s; rad/s
float EaseLook(float now, float wanted, float seconds);

// ---- our own V's eyes behind a rider, in first person ----

// The game hangs the first-person camera on a joint of V's rig beside its
// spine, which its clips keep near the head bone; SitBehind, which sits the
// body up, does not move it. The eyes'
// place is where the rig's own reference pose has them from the head bone
// (`rest`: 0.04 m ahead of it and 0.04 m under it, both bodies), from the
// head bone as the body is now posed.
//
// How far to move that joint, in the frame of the joint it hangs from
// (`hangs`: that frame's turn in the body's axes), so that the eyes go from
// `eyes` by `weight` of the way to the head's; all model space, metres.
proto::Vec3 EyesToHead(const proto::Vec3 &eyes, const proto::Vec3 &head, const proto::Vec3 &rest,
                       const proto::Quat &hangs, float weight);

// What our V sees of the rider, from where the picture is taken in the game
// (`eyes`, in the axes of our V's own seat). The rider's body one seat ahead
// (`seat` as SeatOffset gives it): a man at a stand on the Arch, by its clip;
// the heads of both bodies in every clip on the three bikes are within 0.13 m
// of his, nearly all lower. The trunk, the neck, the head, the arms to the
// elbows, a clothed body's width round its bones.
struct Rider {
  proto::Vec3 hips, chest, neck, head;
  std::array<proto::Vec3, 2> shoulder, elbow;
};
Rider RiderAhead(const proto::Vec3 &seat);
// How far that body is along a level look `yaw` radians to the right of
// straight ahead, metres; kNothing when it is not in that way.
inline constexpr float kNothing = 9.f;
float ToRider(const Rider &rider, const proto::Vec3 &eyes, float yaw);

// What is wrong with the eyes there ("": nothing): off V's own head, lower
// than anyone sits, the rider's body before them (looking ahead over its
// shoulder or past its head is as it should be; 45 and 90 degrees to either
// side, nothing of it is near).
inline constexpr float kEyesOff = 0.08f;    // m from where V's head has them
inline constexpr float kEyesLeast = 0.55f;  // m over V's own seat
inline constexpr float kRiderAhead = 0.30f; // m, looking straight ahead
inline constexpr float kRiderAside = 0.60f; // m, 45 and 90 degrees each way
std::string_view EyesFault(const Rider &rider, const proto::Vec3 &eyes, const proto::Vec3 &meant);

// Where each bone of a posed body is, model space (metres).
std::array<proto::Vec3, pose::kBones> Places(const pose::Pose &pose, const Body &body);

// The body behind the rider holds it: while it sits there, from the second
// half of its getting on (the entry's clip still playing for `left`
// seconds), and not once it gets off.
inline constexpr float kHoldBefore = 1.3f; // s before the entry's end
bool Holds(bool sitsBehind, bool gettingOff, float left);

// Its leg is over the bike in the pose the clip has it in: a foot on each
// side, neither above the seat. From then on it sits up, before that clip
// bends it down to the handlebars: later, its chest goes 0.2 m into the
// rider's back on the Arch (0.6 to 1.0 s into the clip's 1.4).
bool LegOver(const pose::Pose &pose, const Body &body);
// Whether it sits up now: its leg over, or held for so long (`waited`
// seconds, from Holds) that the getting on is done whatever the clip shows.
inline constexpr float kOverMost = kHoldBefore + 0.2f; // s
bool SitsUp(bool legOver, float waited);

// The weight `seconds` later: toward 1 while the body sits there, toward 0
// as it gets on or off, across kSettleSeconds.
inline constexpr float kSettleSeconds = 0.35f;
float SettleWeight(float weight, bool seated, float seconds);
} // namespace tandem::pillion
