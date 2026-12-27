#pragma once

// World vehicles shared by their area's owner (docs/architecture/traffic.md):
// how a moving one is packed into a TrafficEntry, and which ones go into each
// TrafficStates when the street holds more than a packet does.

#include "tandem/protocol.hpp"

#include <array>
#include <cstdint>
#include <map>
#include <span>
#include <string_view>
#include <vector>

namespace tandem::traffic {
// A rotation in 6 bytes: i, j, k of the unit quaternion with r >= 0 (q and -q
// are the same rotation), each in 1/32767. r comes back as the rest of the
// unit length. The error stays under 0.01 degree.
std::array<std::int16_t, 3> PackOrientation(const proto::Quat &orientation);
proto::Quat UnpackOrientation(const std::array<std::int16_t, 3> &packed);

// A velocity in cm/s, clamped to +-327 m/s (nothing on a road goes faster).
std::array<std::int16_t, 3> PackVelocity(const proto::Vec3 &velocity);
proto::Vec3 UnpackVelocity(const std::array<std::int16_t, 3> &packed);

// A shared vehicle as its owner's game has it now.
struct Car {
  proto::TrafficId id{};
  proto::Vec3 position;
  proto::Quat orientation;
  proto::Vec3 velocity;
  std::uint16_t lamps{}; // proto::kTraffic{Brake,...,DoorOpen}
};

proto::TrafficEntry Pack(const Car &car);
Car Unpack(const proto::TrafficEntry &entry);

// How far from a player a world vehicle is shared, and how far it must go
// before it is dropped again (hysteresis: a car at the edge does not flicker).
inline constexpr float kShareRange = 120.f;
inline constexpr float kDropRange = 150.f;
// The most proxies a game is asked to show at once.
inline constexpr std::size_t kMaxShared = 48;
// Slower than this for kRestUs, a car is at rest: it leaves the stream until
// it moves again (one last state says where it stopped).
inline constexpr float kRestSpeed = 0.15f;

// Picks what goes into this round's TrafficStates. Every car that moved
// since it was last sent is a candidate; when they do not all fit, the ones
// nearest to a player go every round and the others take turns in what is
// left, so a far car is refreshed less often but never starved. Cars at
// rest are sent once when they stop, then once every `kRestEvery` rounds
// (the State channel may have lost the last one), and at once when their
// lamps, horn or doors change.
class Budget {
public:
  static constexpr std::uint32_t kRestEvery = 20; // 2 s at 10 Hz
  // The share of a packet the nearest cars always get.
  static constexpr std::size_t kNearShare = 3; // of 4

  // `viewers`: where the players are. Returns at most `max` entries.
  std::vector<proto::TrafficEntry> Pick(std::span<const Car> cars,
                                        std::span<const proto::Vec3> viewers,
                                        std::size_t max = proto::kMaxTrafficPerState);
  // A car is gone: forget what was said of it.
  void Forget(proto::TrafficId id);
  void Clear();

private:
  struct Said {
    proto::Vec3 position;
    std::uint32_t round{};
    bool resting{};
    std::uint16_t lamps{};
  };
  std::map<proto::TrafficId, Said> m_said;
  std::uint32_t m_round{};
};

// Between two rounds (30 times a second): the moving cars within kNearRange
// of a player, nearest first, at most `max` (traffic.md, Near either V: the
// kinematic path follows them closely where a V could touch them).
inline constexpr float kNearRange = 50.f;
inline constexpr std::size_t kNearMax = 16;
std::vector<proto::TrafficEntry> PickNear(std::span<const Car> cars,
                                          std::span<const proto::Vec3> viewers,
                                          std::size_t max = kNearMax);

// Whether a world vehicle at `distance` metres from the nearest player is
// shared, given whether it is now.
constexpr bool InRange(float distance, bool shared) {
  return distance <= (shared ? kDropRange : kShareRange);
}

// The distance from `point` to the nearest of `viewers` (a large number
// when there is none).
float Nearest(const proto::Vec3 &point, std::span<const proto::Vec3> viewers);

// ---- The rules Traffic.reds asks (TandemTrafficRules, StreetNatives.reds;
// core/src/traffic_rules.cpp, tests/traffic_rules_test.cpp). Times are the
// script's seconds, distances metres, floats `float` as the script's. ----

// The racers of a street race of ours are shared as far as a race spreads;
// at most kMaxAnnounced of ours at once (a Kabuki crossing had 71 within the
// share, most of them parked); between two rounds the near ones every
// kNearInterval.
inline constexpr float kRacerRange = 1500.f;
inline constexpr std::int32_t kMaxAnnounced = 96;
inline constexpr float kNearInterval = 0.03f;
// How far a new one of ours is shared (ShareReach), and one shared kept
// (KeepReach): kShareRange, kDropRange, or kRacerRange for a racer.
float ShareReach(bool racer);
float KeepReach(bool racer);
// One we run stays shared: our V in the city, not a player's car now, near
// enough a V.
bool KeepsShared(bool away, bool taken, float nearest, float reach);
// A vehicle of our world not shared yet may be announced: our area (or a
// racer of ours, a car our V drives remotely), not held back, our V in the
// city, not known.
bool MayAnnounce(bool owns, bool racer, bool held, bool away, bool known);
// A vehicle of our world that may be shared: a car or a bike (wheeled), or,
// with avs, an AV (the police's, the MaxTac AV of police.md item 5, a
// quest's, any: one the sectors place has a static id, which the others
// take their own instance of as its body, as a parked car), never the
// NCART (metro); and nobody's: not a player's garage car, not a body we
// made (a copy, a proxy), not one a player took. Without avs (what our game
// removes where another runs the street, OneSided and HeldBack): cars and
// bikes alone.
bool Shareable(bool wheeled, bool av, bool metro, bool avs, bool playerVehicle, bool managed,
               bool taken);
// The share full: the nearest one left out (not a racer) waits for a place,
// and takes the farthest one's when it is kSwapMargin nearer a V.
inline constexpr float kSwapMargin = 20.f;
bool Waits(bool racer, bool waiting, float nearest, float waitingNear);
bool Swaps(float waitingNear, float farNear);

// Share, once a round. A partner's V on foot here (in no vehicle, not
// hidden): our traffic stops for it.
bool Afoot(bool mounted, bool hidden);
// The riders of a crowd car of ours near another V, far from our camera
// (engine facts traffic-police.md §13.221): its occupant spawner is asked to
// spawn them within kRiderReach of the nearest other V, and the population
// system keeps every body within kRiderKeep of each other V in our world
// (one of its forced places). Both twice a second (`due`); a car within
// reach not asked since the last of those (`asked` false) is asked on the
// round it comes, not up to kRiderInterval later (a car the crowd spawned
// 29 m from the partner had its riders asked 0.54 s after its copy came
// there: pair-partner-riders, 2026-12-06).
// 85 m: the crowd puts a street's cars some 80 m from us, and their riders are
// seen on the partner's game 2.9 s after they exist here. Asked for at 45 m, 4 s
// after their car was told, they came as it drove past (pair-near-cars, 2026-12-27:
// 6.9 s in the median of 100, 3 of 12 cars gone by with nobody at the wheel).
inline constexpr float kRiderReach = 85.f;
// Past kRiderNear only for a car that comes: at the speed it closes in at, within
// kRiderSeen of that V in kRiderLead s or less (their 3.3 s, and some). For every
// car within 85 m the owner's tick cost 0.5 ms more: each rider is an NPC of its
// (pair-near-cars, 2026-12-27).
inline constexpr float kRiderNear = 45.f, kRiderSeen = 30.f, kRiderLead = 5.f;
inline constexpr float kRiderKeep = 90.f;
inline constexpr float kRiderInterval = 0.5f;
// While we keep a place, a rider already attached is held kRiderHoldMargin
// past each place's radius and past its own range (its kind's sphere, about
// 85 m around our V): the population system attaches one in sight within
// that range and detaches it out of range past 60 m, so the driver of a car
// standing at the range's edge (85.2 m) came and went every half second, its
// copy on the partner's game leaving its seat (pair-glass, 2026-12-07; engine
// facts traffic-police.md §13.231). The radius the population system's read
// takes for a rider (the thunk in plugin/src/engine/riders_thunk.hpp does as
// this says; tests/riders_thunk_test.cpp checks it against this).
inline constexpr float kRiderHoldMargin = 10.f;
float RiderReach(bool attached, float radius);
// `closing`: metres a second nearer that V (< 0: farther).
bool WantsRiders(bool mine, float nearestOther, float closing);
bool AsksRiders(bool mine, float nearestOther, float closing, bool due, bool asked);
// One of ours standing where another game runs our area goes from both
// worlds (if OneSided and Remove agree): its body here, our V in the city,
// nobody of ours seated in it or taking it, nobody at its wheel (flags & 1).
bool LeavesOneSided(bool body, bool away, bool owns, bool seated, bool taken, std::int32_t flags);
// Two games' cars of one record at one spot are one car: each world's own
// at the same parking place (Judy's van, a gang's parked cars at the test
// field), which neither may take out of its world (a quest's, placed or
// unmarked: OneSidedOurs). Where another game runs our area (`owns` false),
// ours within kPairMetres of a car of that record another game announced
// (`apart`, below 0: none) leaves the share, and our body becomes that
// car's proxy body: its copy goes from the others' screens, and here the one
// body there moves as its owner says (driven off or rammed on the game that
// runs it). Not while our V gets into that car's proxy (`claimed`): its
// body is our V's way in; asked again the next round. Before the pair is
// taken, no proxy within kPairMetres of one of ours of its record (OwnNear).
// Shared on both sides, each car showed twice on both screens after a
// join (proof-dents, 2026-12-21: 16777608 and 67109536 at -916 1847).
inline constexpr float kPairMetres = 2.5f;
bool Paired(bool owns, float apart, bool claimed);
// Whether one game announced both: two cars of its world, never such a pair,
// whoever runs them now.
bool OneAnnouncer(proto::TrafficId a, proto::TrafficId b);
// A vehicle standing in our world keeps another game's car, bodiless here,
// without its body (Traffic.reds `OwnNear`): two bodies in one place collide
// and burn. One of our world's own, on its way out of it: within
// kOwnMetres. A player's (its own, or a partner's copy) stays: within that
// reach for good, a car stopped beside or behind it had no body here for as
// long as it stood, its riders waiting for a seat ("workspot not entered",
// pair-pillion-ride 2026-12-26: a guest back in the session, its car and its
// bike parked 3.7 m from two cars of the host's traffic). One every game has
// is solid to the car's owner too, which keeps the two apart as it does two of
// its own (kPairMetres); one of ours the others do not have, only where the
// two would touch (their boxes, a car's size each).
enum class Standing : std::uint8_t { World = 0, Players = 1, OursAlone = 2 };
inline constexpr float kOwnMetres = 5.0f;
inline constexpr float kHalfLength = 2.5f;
inline constexpr float kHalfWidth = 1.05f;
bool OwnInTheWay(Standing whose, const proto::Vec3 &ours, float oursYaw, const proto::Vec3 &theirs,
                 float theirsYaw);
// Two games that each run their own area, in sight of each other's street,
// share each its own copy of the car of one spot (SameSpot, one record): no
// Paired there (each `owns`), and once either was moved both were seen on
// both screens (the block, sim.md, 2026-12-24). Ours gives way when the other
// is the lower id, the same answer in both games, once both stood for
// kSpotYields: by then a game that does not run the area gave way by Paired,
// never both.
inline constexpr float kSpotYields = 2.f;
bool YieldsSpot(std::uint32_t ours, std::uint32_t theirs, float seconds);
// A proxy without a body, parked, within kPairMetres (`apart`, below 0: none)
// of a car of its record of our own world nobody is shown (never shared, or
// out of the share): that car is the proxy's, our copy of it, taken as its
// body (OwnNear put the proxy off for it, and that car, a quest's, placed or
// unmarked, never goes: the owner's car stood still here while it was
// driven off there). Not while our V gets into it (`claimed`).
bool AdoptsOwn(float apart, bool claimed, bool parked);
// A car of our own world that streamed in where a body we spawned stands for
// that very car (AdoptsOwn, `apart`): it takes that body's place. The body:
// another game's car's proxy, or one we run (`mine`: taken over), then only
// whole (ours is: not a wreck, not burning, its health full), and never one
// someone sat in (`seated`: never deleted).
bool TakesOver(bool mine, bool claimed, bool seated, std::int32_t flags, float health, float apart);
// Where a car of the world was parked when its game announced it, as an
// entity id (TrafficSpawn::entity, 0 until then for one no sector places: a
// game that knows nothing of it finds no such entity). Every game has its own
// copy of a parked car at that spot; one that streams in there once the car
// was driven off or rammed is known by it, and by its record. To 0.1 m (0.5 m
// of height), within 13 km of the map's middle.
std::uint64_t SpotId(const proto::Vec3 &at);
// `entity` is a spot (SpotId) and `at` is within kPairMetres of it.
bool AtSpot(std::uint64_t entity, const proto::Vec3 &at);
// Two cars parked at one spot as each game announced its own: one car.
bool SameSpot(std::uint64_t a, std::uint64_t b);
// A car of ours whose body left our world by itself (the population system
// streamed it out, out of our view, or gave its entity to another car): the
// partner whose V stands nearest, within kHeirMetres (regions::kKeep: where
// an owner keeps its NPC) of where we last had it, runs it from now on (its
// proxy body there stays, and the car with it); none: it goes for everyone
// (TrafficGone). Gone with a partner beside it, its proxy vanished before
// that partner's eyes (proof-dents, 2026-12-21: 16777544 thrown out of our
// view, out of our world 5 s later). `distances`: each partner's V from
// that spot (below 0: not here). The index, -1: none.
inline constexpr float kHeirMetres = 80.f;
std::int32_t StreamedHeir(std::span<const float> distances);
// One of ours this round: dropped, shared (KeepsShared), or shared and within
// kNearRange of a V (sent between two rounds too).
enum class Ours : std::uint8_t { Drop = 0, Shared = 1, Near = 2 };
Ours OursStep(bool body, bool away, bool taken, float nearest, float reach);
// A new one of our world: whether its hold is asked (HeldBack, OneSided):
// our V in the city, not known, not driven remotely.
bool HoldAsked(bool away, bool known, bool remote);
// A racer of our street race, or a car our V drives remotely: ours to share
// wherever it drives, unless held back or our V away.
bool RacerOurs(bool held, bool away, bool racing, bool remote);
// A police car with its crew aboard (CarFlags: kTrafficPolice, a driver,
// not a wreck): announced by the game that runs it wherever it stands, our
// area or not. Its units stay shared in any vehicle (npcs::RideOf keeps a
// police unit), and their copies sit in its proxy only once it is shared;
// it is never held back (a unit on the move, OneSidedOurs). A guest's
// officer in its own police car inside the host's region stood beside the
// host's V in no car (`workspot unread`, pair-car-gunfight-guest
// 2026-12-21).
bool UnitAboard(std::int32_t flags);
// A new one of ours announced whatever area we own (Endpoint::SendTrafficSpawn
// and Traffic.reds `Announces` alike): a racer of ours or a car our V drives
// remotely (`racer`, RacerOurs: a race's partners follow it wherever it
// goes), or a police car with its crew aboard (UnitAboard). The endpoint
// refused a racer the script announced outside our area: its partners never
// had the starter's NPC racers once a higher-ranked region came over it.
bool AnnouncedAnywhere(std::int32_t flags, bool racer);
// A new one that may be announced, `distance` metres from the nearest V,
// with `count` shared: out of reach, announced (room left of kMaxAnnounced), or
// waiting for a place (Waits).
enum class Place : std::uint8_t { Out = 0, Announce = 1, Wait = 2 };
Place PlaceStep(float distance, bool racer, std::int32_t count, bool waiting, float waitingNear);
// The share full: the farthest of ours shared this round, not a racer, gives
// its place (Swaps). Swappable: ours and shared this round; Farther: farther
// than the farthest so far.
bool Swappable(bool mine, bool seen);
bool Farther(bool racer, float nearest, float farNear);
// After the round: a proxy is kept; one of ours not shared this round goes.
bool KeptShared(bool mine, bool seen);

// Yield: a crowd car we run (not driverless, the police, a wreck, in a
// panic: flags & 71) stops for a partner's V on foot in its lane, 1.8 m to
// each side, from its nose to 1.5 s of its speed ahead (5 m at least, 25 at
// most, measured over a sample of 0.05 to 1 s when the engine says less),
// within 2.5 m of height; on its way kClearFor after the lane is clear.
inline constexpr float kLaneHalf = 1.8f;
inline constexpr float kLaneHeight = 2.5f;
inline constexpr float kClearFor = 1.0f;
bool YieldLooks(std::int32_t afoot, std::int32_t flags, bool crowd);
bool SpeedSample(float lookedAt, float since);
float LaneReach(float speed, float measured);
bool LaneBlocked(const proto::Vec3 &at, const proto::Vec3 &forward, const proto::Vec3 &right,
                 float reach, std::span<const proto::Vec3> afoot);
enum class Yield : std::uint8_t {
  Keep = 0,
  Blocked = 1,  // the clear timer goes; it stops if it was not stopped
  Clearing = 2, // its lane clear: timed from now
  DriveOn = 3,  // clear long enough: on its way
};
Yield YieldStep(bool blocked, bool yields, float clearSince, float now);

// The checks once a second: a world rebuilt kRebuiltFor ago took bodies with
// it (no fallback); one shared with no proxy is spawned after kMissingFor; a
// proxy body gone is asked for again after RespawnWait (3 s, 6, 12... up to
// a minute; a body never asked for, after kFirstAsk).
inline constexpr float kRebuiltFor = 20.f;
inline constexpr float kMissingFor = 2.f;
inline constexpr float kFirstAsk = 0.25f;
bool Rebuilt(float rebuiltAt, float now);
bool MissingDue(float since, float now);
// Coming into sight: a proxy's body newly ready is looked for in our sight
// on each tick for kSightWindow s (a body one frame old may not stand where
// its owner says yet: three proxies 20-28 m ahead in view, none counted on
// their ready frame, traffic-link-dissolve 2026-12-20), then no more.
inline constexpr float kSightWindow = 1.f;
bool SightPending(float readyFor);
// A proxy of ours to check: not ours to run, not being taken, and a body of
// our own making (or one of our world's that is gone).
bool ProxyChecked(bool mine, bool claimed, bool own, bool body);
// A proxy checked: its body there (the wait starts over), being spawned (not
// gone), gone from now (timed), or gone a while (put off or due).
enum class Gone : std::uint8_t { Present = 0, Spawning = 1, Since = 2, Further = 3 };
Gone GoneStep(bool body, bool spawning, float goneSince);
// A vehicle noted missing is forgotten unless it is still shared and has no
// proxy.
bool StillMissing(bool listed, bool found);
float RespawnWait(std::int32_t tries);
bool RespawnDue(bool asked, float goneSince, float wait, float now);
// What a body spawned again is: its first (put off before), one that went
// with our rebuilt world (the first try after it), else a fallback.
enum class Respawned : std::uint8_t { First = 0, Rebuilt = 1, Fallback = 2 };
Respawned RespawnSaid(bool first, bool rebuilt, std::int32_t tries);
// Remove (overlap_despawn = remove): one of ours taken out of our world, its
// seats' NPCs with it. Asked in that mode, nobody of ours mounted in it;
// then (once out of sight) timed: not within kDensityQuiet of our crowd's
// density change (`density`: seconds since), kRemoveGap at least after the
// last; never with a player or a player's puppet in a seat.
inline constexpr float kDensityQuiet = 5.0f;
inline constexpr float kRemoveGap = 0.5f;
bool RemoveAsked(bool removeMode, bool playerMounted);
// One of those that stands in our V's sight, `stood` seconds in one place: it
// would stay for as long as our V looks, on our screen alone (96 s in the
// middle of a road, pair-near-cars 2026-12-27). Drawn out by the game's dissolve
// after kFadeStood (kFadeParked for a parked one), not with our V beside it
// (kFadeNear); gone kFadeFor after that began (`fading`: seconds since, below
// 0: not yet).
enum class Fade : std::uint8_t { Wait = 0, Out = 1, Go = 2 };
inline constexpr float kFadeStood = 4.0f;
inline constexpr float kFadeParked = 10.0f;
inline constexpr float kFadeNear = 4.0f;
inline constexpr float kFadeFor = 1.0f;
Fade FadeStep(float stood, bool parked, float nearest, float fading);
bool RemoveTimed(float density, float removedAt, float now);
bool SeatsPlayer(bool isPlayer, std::uint32_t puppetOf);
// Whoever sits there keeps the vehicle in our world: a player, a player's
// puppet, or an NPC that never changes hands (a quest's, a boss, a police
// unit: regions.md, pinned).
bool SeatKept(bool isPlayer, std::uint32_t puppetOf, bool pinned);
// A vehicle of our own making that our game takes out of its world where
// another game runs the street (traffic.md, one-sided): only what is
// positively the population's own. `crowd`: it has a traffic slot
// (VehicleObject.IsCrowdVehicle); `parked`: its stub is the crowd's parked
// kind (IsVehicleParked: the stub's class is <PARKED_CROWD>, engine
// vehicles.md §13.345); `police` without its crew; a wreck. Never a placed
// one, one a quest marked, nor one a quest or scene drives (the physics
// state's quest bit): a car spawned by a quest is none of the kinds above
// whatever its mark.
bool OneSidedOurs(bool placed, bool eligible, bool questMarked, bool questDriven, bool crowd,
                  bool parked, bool police, bool crewed, bool wreck);
// The counter of our next shared vehicle's id (proto::MakeTrafficId, 24
// bits), after `last`: never 0, never one given before in the session until
// all 16777215 were (the plugin keeps it: a save loaded inside the session
// makes the scripts anew, while the session's record still holds the ids
// they gave).
std::uint32_t NextCounter(std::uint32_t last);
// A proxy of a vehicle no longer shared (not ours, not being taken, not run
// by us).
bool Orphaned(bool mine, bool listed, bool claimed, std::uint32_t runBy, std::uint32_t you);

// A proxy as its owner says it stands. Its owner's look on our own instance
// of a placed car, as it joins; a wreck put there (joining) or blown up the
// game's way, else its health shown (kShownMin to all of it, percents); its
// lamps (2 lit, 1 dark) said on change, checked every kLampsEvery.
inline constexpr float kShownMin = 0.02f;
inline constexpr float kLampsEvery = 2.f;
bool TakesLook(bool joining, bool own, bool said, bool differs);
enum class Wreck : std::uint8_t { Keep = 0, Put = 1, Blow = 2, Health = 3 };
Wreck WreckStep(bool destroyed, bool wrecked, bool joining);
bool WreckLook(bool look, bool said);
float ShownHealth(float health);
std::int32_t Lamps(std::int32_t flags);
bool LampsSay(std::int32_t lamps, std::int32_t current, bool destroyed, bool off);
bool LampsCheck(bool off, float lampsAt, float now, std::int32_t flags);

// Hand-overs (traffic.md, "Who owns an area"): ours to give unless being
// taken, our V in it or driving it remotely, a player's car, our V away.
bool CarGiveRefused(bool mine, bool claimed, bool boarded, bool remote, bool taken, bool away);
// A crowd car of our own world (`crowd`, not a body tandem spawned:
// `managed`) is driven by our traffic system, which keeps it in its lane
// whatever moves it: given away, our body (the proxy then) would stall
// against its new owner's moves and be teleported (pair-crowd-crossings,
// pair-device-shortcircuit, 2026-12-01/02). So it stays ours, driven by our
// traffic and mirrored by the others, unless the taker drives it remotely
// (the take control quickhack: that game must run it; our body then
// follows by teleports, the `vehicle teleported` fallback).
bool StaysInOurTraffic(bool crowd, bool managed, bool takerDrivesIt);
// A world rebuilt (an `Epoch`'s reason): its vehicles go to heirs only when
// its V left them (a load, a fast travel). After a time skip or a frozen
// game its V stands where it stood and its traffic still drives its crowd
// cars: they stay its own, and what its game lost it says gone itself.
// Inherited, such a car became its proxy there, held in its lane against
// the heir's moves and teleported (pair-world 2026-12-05: the host's
// Vehicle.v_standard2_thorton_colby_poor after the 3 h skip).
bool LeftOnRebuild(std::uint8_t reason);
// The host hands a vehicle to a taker only once the taker's game has shown
// it kShownBeforeHandoverUs (its proxy's body spawns over a few frames).
// Given sooner, the taker had no body to wake and refused it, the car went
// for everyone and its giver announced it again under a new id, handed and
// refused four times a second (pair-crowd-crossings 2026-12-05).
inline constexpr std::uint64_t kShownBeforeHandoverUs = 1'500'000;
bool ShownLongEnough(std::uint64_t shownSinceUs, std::uint64_t nowUs);
// A taker that refuses what it was given (no body here): the vehicle goes
// back to its giver, whose body is still there as its proxy, and is left
// alone a while; it goes for everyone only when there is no giver to take
// it back (inherited from an owner gone or rebuilt, or this was already
// its way back: both kHandoverInherited) or the giver left.
bool GoesBackToGiver(bool inherited, bool giverHere);
// Taken: one with a driver goes into our lanes, at the giver's speed. So does
// a car of the lanes (kTrafficLane) that says "no driver": the engine keeps it
// out of the car far from its owner's camera. Three inherited as parked, one of
// them at 13 m/s, stood for good, two lanes of traffic behind them
// (pair-near-cars 2026-12-27). Not a wreck, one whose driver got out, or the
// police's.
bool DrivesOn(std::int32_t flags, bool remote);
// It joins our lanes (AIVehicleJoinTrafficCommand) now: out of our camera's
// sight the engine puts a car on the lane some way ahead in one frame (82 of
// 165 handed over: 4.85 m in most, 7 at most), whoever stands there: two
// cars stood in one another for 14 s (pair-traffic-drivers 2026-12-26). So a
// standing one waits while a car or a V is within kJoinReach ahead of it (7 m
// and a car's length); one on the move joins at once, and one we see too
// (Traffic.reds DrivesOntoItsLane): it drives there.
inline constexpr float kJoinReach = 12.0f;
inline constexpr float kJoinStands = 0.5f; // m/s
bool JoinsNow(float speed, const proto::Vec3 &at, const proto::Vec3 &forward,
              const proto::Vec3 &right, std::span<const proto::Vec3> others);
// (a waiting one, each round) Not any more: a wreck, its driver out of it.
bool JoinOff(std::int32_t flags);
// A partner's V stands at `from`, turned by `yaw` (radians): its own camera
// sees a car at `at`, by all we know of where it looks: within kLookReach and
// kLookHalf either side, or kLookBeside from it. A waiting car goes to that
// game: seen there, it drives onto its lane.
inline constexpr float kLookReach = 40.0f;
inline constexpr float kLookBeside = 12.0f;
inline constexpr float kLookCos = 0.8f; // 37 degrees either side
bool LooksAt(const proto::Vec3 &from, float yaw, const proto::Vec3 &at);
// A car of ours a partner's car ran into on its screen, `push` m/s: out of its
// lane and pushed from kShoved on (less is its driver's business: a honk);
// into the traffic again kShovedFor after, once it stands, or in time anyway.
inline constexpr float kShoved = 2.0f;
inline constexpr float kShovedFor = 2.5f;
inline constexpr float kShovedMost = 8.0f;
bool Shoved(float push);
bool LaneAgain(float since, float speed);
// A car of ours the engine put farther along its lane in one frame: one that
// joins the traffic out of our camera's sight (82 of 165 handed over, moving ones too,
// 2026-12-26 and 27: 4.85 m ahead in most, 7 at most; none within 45
// degrees of where our V faced, none nearer than 20 m). Our V never sees it, a
// partner may: it is told gliding there. `off`: how far from its body it is
// told, before; `from` to `to` in `seconds`: this step. A jump is a step that
// stands out, by kHopLeast to kHopMost, against the one before (`way`, its
// speed) and against the speed it reads (`read`, m/s: 0 for one in the
// traffic's hands, 150 for the jump itself, so never alone the measure). Not after a
// jump, nor with no step before it (`known` false): that way goes on. It is
// added to `off` whole, never past kHopMost in all, and goes away at kGlide.
inline constexpr float kHopLeast = 1.5f;
inline constexpr float kHopMost = 8.0f;  // (moves::kSnap: beyond, a teleport)
inline constexpr float kGlide = 3.0f;    // m/s
inline constexpr float kHopRead = 60.0f; // m/s: faster is the jump's own
inline constexpr float kGlideGap = 0.6f; // s: no word for longer, no jump read
struct Glide {
  proto::Vec3 off;
  bool hop{};
};
Glide GlideOff(const proto::Vec3 &off, const proto::Vec3 &from, const proto::Vec3 &to,
               const proto::Vec3 &way, float read, bool known, float seconds);
// A proxy no longer shown: a body of our world, or not ours to delete, is
// left; one that has had an occupant is kept for the next of its record
// (§13.6; not one being taken); else deleted.
enum class Retire : std::uint8_t { Leave = 0, Reuse = 1, Delete = 2 };
Retire RetireStep(bool own, bool defined, bool managed, bool seated, bool claimed, bool mounted);
// A body someone sat in, left over by a session (a partner's car copy, a
// proxy kept for reuse; traffic.md, "Left over"): removed once settled and
// out of sight. In order: someone in it (by any account, a stale mount
// included), a leaving player's body still there, nobody in it for less
// than kLeftoverFreeSeconds (a car copy deleted 0.3 s after an unmount froze
// the game: research vehicles.md §13.6, §13.101), held kinematic, in our
// camera's view within kLeftoverFar or within kLeftoverNear at all, the
// dispose gate off (its removal waits for a quiet scene, §13.157: without
// it the body stays); else removed.
enum class Leftover : std::uint8_t {
  Remove = 0,
  Occupied = 1,
  Leaving = 2,
  Unsettled = 3,
  Held = 4,
  Seen = 5,
  NoGate = 6,
};
inline constexpr float kLeftoverFreeSeconds = 5.f;
inline constexpr float kLeftoverNear = 40.f;
inline constexpr float kLeftoverFar = 120.f;
Leftover LeftoverStep(bool gate, bool occupied, bool leaving, float freeFor, bool held, bool inView,
                      float distance);
// Its words for a log ("" for Remove).
const char *LeftoverWhy(Leftover step);

// Police roadblocks for a remote V wanted in our area (police.md, "Being
// wanted in an area another game owns", item 10). Due as the prevention
// system's own (ShouldSpawnRoadblockade, TryGetRoadblockDataFromHeatStage):
// from three stars, that V in a vehicle, its stars not blinking (EStarState
// 3), fewer of ours out for it than the level's tickets
// (RoadblockT1TicketAmount, at least one), the level's cooldown over.
inline constexpr std::int32_t kRoadblockFrom = 3;
inline constexpr std::int32_t kStarBlinking = 3;
bool RoadblockDue(std::int32_t stage, bool mounted, std::int32_t starState, std::int32_t out,
                  std::int32_t limit, float now, float next);
// How far ahead its place is looked for, try `attempt` (from 0): the
// middle of the level's RoadblockadeSpawnRange (kRoadblockNear to
// kRoadblockFar when the level has none), then half as far at each try that
// found no place, never nearer than kRoadblockClosest; 0 past
// kRoadblockTries. The roads a car fits on are known only as far as the
// host's world is streamed: 300 m ahead found none, 40 to 120 m did
// (police-host-roadblock, 2026-12-20).
inline constexpr float kRoadblockNear = 80.f;
inline constexpr float kRoadblockFar = 160.f;
inline constexpr float kRoadblockClosest = 40.f;
inline constexpr std::int32_t kRoadblockTries = 3;
float RoadblockAhead(float near, float far, std::int32_t attempt);
// The point looked round: `ahead` metres (RoadblockAhead) ahead of that V
// on its car's way, on the ground plane.
proto::Vec3 RoadblockOrigin(const proto::Vec3 &at, const proto::Vec3 &forward, float ahead);
// The places are asked for round that V's car (on the road: the navigation
// query starts from it), in a ring kRoadblockSearch either side of `ahead`:
// asked round the point ahead itself (in a block, or off the road's
// height), every try found none at drake-ave, while a car's places round
// the puppet came at 40-120 m (police-host-roadblock, 2026-12-20).
inline constexpr float kRoadblockSearch = 30.f;
float RoadblockRingMin(float ahead);
float RoadblockRingMax(float ahead);
// How fast that V's car turns, in degrees a second: its forward at the
// round's previous try (`before`, `seconds` ago) and now; 0 when unknown (no
// try within kRoadblockTurnWindow).
inline constexpr float kRoadblockTurnWindow = 2.f;
float RoadblockTurn(const proto::Vec3 &before, const proto::Vec3 &now, float seconds);
// Which place found: one ahead of that V (within 45 degrees of its car's
// forward) at least half of `ahead` from it, the nearest to the origin; -1
// when none is. A car turning kRoadblockTurning degrees a second or more
// (`turn`, RoadblockTurn) has no way ahead its forward says: any place at
// least half of `ahead` away, the nearest to `ahead` from it (a V driving a
// 12 m circle at 8 m/s, 38 degrees a second, had its two places of every
// try off its forward, round after round, and the roadblock was the
// fallback: police-host-roadblock 2026-12-21).
inline constexpr float kRoadblockTurning = 15.f;
std::int32_t RoadblockPick(const proto::Vec3 &at, const proto::Vec3 &forward,
                           const proto::Vec3 &origin, std::span<const proto::Vec3> points,
                           float ahead, float turn = 0.f);
// Every try found no place: asked again this many seconds later, from
// where that V's car is then (the level's cooldown is for a roadblock
// placed).
inline constexpr float kRoadblockRetry = 10.f;
// A round that found no place is not yet a fallback: the next one, from
// where that V's car is then, places it (a V driving circles had the places
// of one round all behind it, the next round placed it 11 s later at 93 m,
// police-host-roadblock 2026-12-21). `police not spawned` once this many
// rounds in a row found none.
inline constexpr std::int32_t kRoadblockRounds = 3;
bool RoadblockFallback(std::int32_t missedRounds);
// The car's forward across the road: that V's way turned a quarter.
proto::Vec3 RoadblockAcross(const proto::Vec3 &forward);
// Taken away once that V is farther than the game's own
// roadblockade_spawn_setup.despawnDistance (kRoadblockDespawn when unread)
// from it: the V went past or elsewhere, as the game's own roadblocks go.
inline constexpr float kRoadblockDespawn = 200.f;
bool RoadblockLeft(float distance, float despawn);

// What a vehicle says of itself (TrafficSpawn, TrafficStatus flags): 1 no
// driver (and not driven remotely), 2 police, 4 a wreck, 16 its siren, 32
// lit, 64 in a panic, 128 abandoned.
std::int32_t CarFlags(bool driver, bool remote, bool prevention, bool destroyed, bool siren,
                      bool lit, bool panic, bool abandoned);
// Our hit on a proxy (gamedataAttackType's name): 2 a blast, 4 melee, 0 else.
std::int32_t AttackFlags(std::string_view attackType);

// Lamps, horn and doors (TrafficEntry::lamps; traffic.md, "Lamps, horn and
// doors"). What one of ours shows now: `engine` the lamps its engine lit
// (kTrafficBrake | kTrafficReverse | kTrafficBlink*, as the plugin reads
// them; < 0 when it cannot: none), its horn sounding (`hornOn`: its own
// component's, a quest's or a player's honk; `sinceHorn`: seconds since the
// crowd's traffic last honked it, < 0 never), `doors` one bit per open door
// (1 << EVehicleDoor, six).
inline constexpr float kHornHeld = 1.f; // a traffic honk shown this long
std::int32_t CarLamps(std::int32_t engine, bool hornOn, float sinceHorn, std::int32_t doors);
// A proxy's: what turns between the word it shows (`before`) and its
// owner's (`after`) for the bits of `mask`: 1 on, -1 off, 0 the same.
std::int32_t LampTurn(std::int32_t before, std::int32_t after, std::int32_t mask);
} // namespace tandem::traffic
