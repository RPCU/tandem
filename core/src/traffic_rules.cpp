#include "tandem/regions.hpp"
#include "tandem/traffic.hpp"

#include <algorithm>
#include <cmath>

namespace tandem::traffic {
float ShareReach(bool racer) { return racer ? kRacerRange : kShareRange; }

float KeepReach(bool racer) { return racer ? kRacerRange : kDropRange; }

bool KeepsShared(bool away, bool taken, float nearest, float reach) {
  return !away && !taken && nearest <= reach;
}

bool MayAnnounce(bool owns, bool racer, bool held, bool away, bool known) {
  return (owns || racer) && !held && !away && !known;
}

bool Shareable(bool wheeled, bool av, bool metro, bool avs, bool playerVehicle, bool managed,
               bool taken) {
  return (wheeled || (avs && av && !metro)) && !playerVehicle && !managed && !taken;
}

bool Waits(bool racer, bool waiting, float nearest, float waitingNear) {
  return !racer && (!waiting || nearest < waitingNear);
}

bool Swaps(float waitingNear, float farNear) { return waitingNear + kSwapMargin <= farNear; }

bool Afoot(bool mounted, bool hidden) { return !mounted && !hidden; }

float RiderReach(bool attached, float radius) {
  return radius + (attached ? kRiderHoldMargin : 0.f);
}

bool WantsRiders(bool mine, float nearestOther, float closing) {
  if (!mine || nearestOther > kRiderReach)
    return false;
  return nearestOther <= kRiderNear || nearestOther - kRiderSeen <= closing * kRiderLead;
}

bool AsksRiders(bool mine, float nearestOther, float closing, bool due, bool asked) {
  return WantsRiders(mine, nearestOther, closing) && (due || !asked);
}

bool LeavesOneSided(bool body, bool away, bool owns, bool seated, bool taken, std::int32_t flags) {
  return !away && !owns && body && !seated && !taken && (flags & 1) != 0;
}

bool Paired(bool owns, float apart, bool claimed) {
  return !owns && !claimed && apart >= 0.f && apart <= kPairMetres;
}

bool OneAnnouncer(proto::TrafficId a, proto::TrafficId b) {
  return proto::TrafficOwner(a) == proto::TrafficOwner(b);
}

namespace {
struct Axis {
  float x, y;
};
// A yaw's forward, degrees (0: +Y, counter-clockwise).
Axis Forward(float yaw) {
  const float r = yaw * 0.01745329f;
  return {-std::sin(r), std::cos(r)};
}
float Along(Axis a, Axis b) { return a.x * b.x + a.y * b.y; }
// How far a car's box reaches along `axis` from its middle.
float Reach(Axis forward, Axis axis) {
  const Axis right{forward.y, -forward.x};
  return kHalfLength * std::abs(Along(forward, axis)) + kHalfWidth * std::abs(Along(right, axis));
}
// Two cars' boxes seen from above, `between` their middles, overlap (no side
// of either parts them).
bool BoxesTouch(Axis between, float yawA, float yawB) {
  const Axis a = Forward(yawA), b = Forward(yawB);
  for (const Axis axis : {a, Axis{a.y, -a.x}, b, Axis{b.y, -b.x}})
    if (std::abs(Along(between, axis)) > Reach(a, axis) + Reach(b, axis))
      return false;
  return true;
}
} // namespace

bool OwnInTheWay(Standing whose, const proto::Vec3 &ours, float oursYaw, const proto::Vec3 &theirs,
                 float theirsYaw) {
  const Axis between{theirs.x - ours.x, theirs.y - ours.y};
  const float apart = std::hypot(between.x, between.y, theirs.z - ours.z);
  if (whose == Standing::World)
    return apart < kOwnMetres;
  if (apart < kPairMetres)
    return true;
  return whose == Standing::OursAlone && apart < kOwnMetres &&
         BoxesTouch(between, oursYaw, theirsYaw);
}

bool YieldsSpot(std::uint32_t ours, std::uint32_t theirs, float seconds) {
  return theirs != 0 && theirs < ours && seconds >= kSpotYields;
}

static_assert(kHeirMetres == regions::kKeep, "an heir is a player that would keep it");

std::int32_t StreamedHeir(std::span<const float> distances) {
  std::int32_t best = -1;
  for (std::size_t i = 0; i < distances.size(); ++i) {
    const float d = distances[i];
    if (d >= 0.f && d <= kHeirMetres && (best < 0 || d < distances[static_cast<std::size_t>(best)]))
      best = static_cast<std::int32_t>(i);
  }
  return best;
}

bool AdoptsOwn(float apart, bool claimed, bool parked) {
  return parked && !claimed && apart >= 0.f && apart <= kPairMetres;
}

bool TakesOver(bool mine, bool claimed, bool seated, std::int32_t flags, float health,
               float apart) {
  const bool whole =
      (flags & (proto::kTrafficDestroyed | proto::kTrafficBurning)) == 0 && health >= 1.f;
  return !seated && (!mine || whole) &&
         AdoptsOwn(apart, claimed, (flags & proto::kTrafficParked) != 0);
}

namespace {
// 16 bits of mark, 18 of x and of y (0.1 m), 12 of z (0.5 m).
constexpr std::uint64_t kSpotMark = 0x7A5Bull << 48;
constexpr float kSpotStep = 0.1f, kSpotRise = 0.5f;
std::uint64_t Step(float value, float step, unsigned bits) {
  const float half = static_cast<float>(1u << (bits - 1));
  return static_cast<std::uint64_t>(std::clamp(std::round(value / step), -half, half - 1.f) + half);
}
float Back(std::uint64_t code, float step, unsigned bits) {
  const auto part = static_cast<float>(code & ((1ull << bits) - 1));
  return (part - static_cast<float>(1u << (bits - 1))) * step;
}
proto::Vec3 SpotOf(std::uint64_t entity) {
  return {Back(entity >> 30, kSpotStep, 18), Back(entity >> 12, kSpotStep, 18),
          Back(entity, kSpotRise, 12)};
}
} // namespace

std::uint64_t SpotId(const proto::Vec3 &at) {
  return kSpotMark | Step(at.x, kSpotStep, 18) << 30 | Step(at.y, kSpotStep, 18) << 12 |
         Step(at.z, kSpotRise, 12);
}

bool AtSpot(std::uint64_t entity, const proto::Vec3 &at) {
  if (entity >> 48 != kSpotMark >> 48)
    return false;
  const auto spot = SpotOf(entity);
  return std::hypot(at.x - spot.x, at.y - spot.y, at.z - spot.z) <= kPairMetres;
}

bool SameSpot(std::uint64_t a, std::uint64_t b) {
  return b >> 48 == kSpotMark >> 48 && AtSpot(a, SpotOf(b));
}

Ours OursStep(bool body, bool away, bool taken, float nearest, float reach) {
  if (!body || !KeepsShared(away, taken, nearest, reach))
    return Ours::Drop;
  return nearest <= kNearRange ? Ours::Near : Ours::Shared;
}

bool HoldAsked(bool away, bool known, bool remote) { return !away && !known && !remote; }

bool RacerOurs(bool held, bool away, bool racing, bool remote) {
  return !held && !away && (racing || remote);
}

bool UnitAboard(std::int32_t flags) {
  return (flags & proto::kTrafficPolice) != 0 &&
         (flags & (proto::kTrafficParked | proto::kTrafficDestroyed)) == 0;
}

bool AnnouncedAnywhere(std::int32_t flags, bool racer) { return racer || UnitAboard(flags); }

Place PlaceStep(float distance, bool racer, std::int32_t count, bool waiting, float waitingNear) {
  if (!(distance <= ShareReach(racer)))
    return Place::Out;
  if (count < kMaxAnnounced)
    return Place::Announce;
  return Waits(racer, waiting, distance, waitingNear) ? Place::Wait : Place::Out;
}

bool Swappable(bool mine, bool seen) { return mine && seen; }

bool Farther(bool racer, float nearest, float farNear) { return !racer && nearest > farNear; }

bool KeptShared(bool mine, bool seen) { return !mine || seen; }

bool YieldLooks(std::int32_t afoot, std::int32_t flags, bool crowd) {
  return afoot > 0 && (flags & 71) == 0 && crowd;
}

bool SpeedSample(float lookedAt, float since) {
  return lookedAt > 0.0f && since > 0.05f && since < 1.0f;
}

float LaneReach(float speed, float measured) {
  return 2.5f + std::clamp(std::max(speed, std::min(measured, 60.0f)) * 1.5f, 5.0f, 25.0f);
}

bool LaneBlocked(const proto::Vec3 &at, const proto::Vec3 &forward, const proto::Vec3 &right,
                 float reach, std::span<const proto::Vec3> afoot) {
  bool blocked = false;
  for (const auto &spot : afoot) {
    const float dx = spot.x - at.x;
    const float dy = spot.y - at.y;
    const float ahead = dx * forward.x + dy * forward.y;
    const float side = std::fabs(dx * right.x + dy * right.y);
    if (ahead > 0.0f && ahead <= reach && side <= kLaneHalf &&
        std::fabs(spot.z - at.z) <= kLaneHeight)
      blocked = true;
  }
  return blocked;
}

Yield YieldStep(bool blocked, bool yields, float clearSince, float now) {
  if (blocked)
    return Yield::Blocked;
  if (!yields)
    return Yield::Keep;
  if (clearSince == 0.0f)
    return Yield::Clearing;
  return now - clearSince > kClearFor ? Yield::DriveOn : Yield::Keep;
}

bool Rebuilt(float rebuiltAt, float now) {
  return rebuiltAt > 0.0f && now - rebuiltAt < kRebuiltFor;
}

bool MissingDue(float since, float now) { return now - since > kMissingFor; }

bool SightPending(float readyFor) { return readyFor >= 0.f && readyFor <= kSightWindow; }

bool ProxyChecked(bool mine, bool claimed, bool own, bool body) {
  return !mine && !claimed && (!own || !body);
}

Gone GoneStep(bool body, bool spawning, float goneSince) {
  if (body)
    return Gone::Present;
  if (spawning)
    return Gone::Spawning;
  return goneSince == 0.0f ? Gone::Since : Gone::Further;
}

bool StillMissing(bool listed, bool found) { return listed && !found; }

float RespawnWait(std::int32_t tries) {
  return std::min(3.0f * std::pow(2.0f, static_cast<float>(tries)), 60.0f);
}

bool RespawnDue(bool asked, float goneSince, float wait, float now) {
  return now - goneSince > (asked ? wait : kFirstAsk);
}

Respawned RespawnSaid(bool first, bool rebuilt, std::int32_t tries) {
  if (first)
    return Respawned::First;
  if (rebuilt && tries == 1)
    return Respawned::Rebuilt;
  return Respawned::Fallback;
}

bool RemoveAsked(bool removeMode, bool playerMounted) { return removeMode && !playerMounted; }

Fade FadeStep(float stood, bool parked, float nearest, float fading) {
  if (fading >= 0.f)
    return fading >= kFadeFor ? Fade::Go : Fade::Wait;
  return stood >= (parked ? kFadeParked : kFadeStood) && nearest >= kFadeNear ? Fade::Out
                                                                              : Fade::Wait;
}

bool RemoveTimed(float density, float removedAt, float now) {
  if (density < kDensityQuiet)
    return false;
  return !(now - removedAt < kRemoveGap && now >= removedAt);
}

bool SeatsPlayer(bool isPlayer, std::uint32_t puppetOf) { return isPlayer || puppetOf != 0; }

bool SeatKept(bool isPlayer, std::uint32_t puppetOf, bool pinned) {
  return SeatsPlayer(isPlayer, puppetOf) || pinned;
}

bool OneSidedOurs(bool placed, bool eligible, bool questMarked, bool questDriven, bool crowd,
                  bool parked, bool police, bool crewed, bool wreck) {
  if (placed || !eligible || questMarked || questDriven)
    return false;
  if (police)
    return !crewed;
  return crowd || parked || wreck;
}

std::uint32_t NextCounter(std::uint32_t last) {
  return (last & 0xFFFFFFu) >= 0xFFFFFFu ? 1u : (last & 0xFFFFFFu) + 1u;
}

bool Orphaned(bool mine, bool listed, bool claimed, std::uint32_t runBy, std::uint32_t you) {
  return !mine && !listed && !claimed && runBy != you;
}

bool TakesLook(bool joining, bool own, bool said, bool differs) {
  return joining && said && differs && own;
}

Wreck WreckStep(bool destroyed, bool wrecked, bool joining) {
  if (destroyed && !wrecked)
    return joining ? Wreck::Put : Wreck::Blow;
  if (!destroyed)
    return Wreck::Health;
  return Wreck::Keep;
}

bool WreckLook(bool look, bool said) { return look && !said; }

float ShownHealth(float health) { return std::clamp(health, kShownMin, 1.0f) * 100.0f; }

std::int32_t Lamps(std::int32_t flags) { return (flags & 32) != 0 ? 2 : 1; }

bool LampsSay(std::int32_t lamps, std::int32_t current, bool destroyed, bool off) {
  return lamps != current && !destroyed && !off;
}

bool LampsCheck(bool off, float lampsAt, float now, std::int32_t flags) {
  return !off && (now - lampsAt >= kLampsEvery || now < lampsAt) && (flags & 4) == 0;
}

bool CarGiveRefused(bool mine, bool claimed, bool boarded, bool remote, bool taken, bool away) {
  return !mine || claimed || boarded || remote || taken || away;
}

bool StaysInOurTraffic(bool crowd, bool managed, bool takerDrivesIt) {
  return crowd && !managed && !takerDrivesIt;
}

bool LeftOnRebuild(std::uint8_t reason) {
  return reason == proto::kEpochLoading || reason == proto::kEpochFastTravel;
}

bool ShownLongEnough(std::uint64_t shownSinceUs, std::uint64_t nowUs) {
  return nowUs >= shownSinceUs && nowUs - shownSinceUs >= kShownBeforeHandoverUs;
}

bool GoesBackToGiver(bool inherited, bool giverHere) { return !inherited && giverHere; }

bool DrivesOn(std::int32_t flags, bool remote) {
  if (remote || (flags & proto::kTrafficDestroyed) != 0)
    return false;
  return (flags & proto::kTrafficParked) == 0 ||
         ((flags & proto::kTrafficLane) != 0 &&
          (flags & (proto::kTrafficAbandoned | proto::kTrafficPolice)) == 0);
}

bool LooksAt(const proto::Vec3 &from, float yaw, const proto::Vec3 &at) {
  const float dx = at.x - from.x, dy = at.y - from.y;
  const float off = std::hypot(dx, dy, at.z - from.z);
  if (!(off <= kLookReach) || !std::isfinite(yaw))
    return false;
  const float flat = std::hypot(dx, dy);
  return off <= kLookBeside || (dy * std::cos(yaw) - dx * std::sin(yaw)) >= kLookCos * flat;
}

bool Shoved(float push) { return push >= kShoved; }

bool LaneAgain(float since, float speed) {
  return since >= kShovedMost || (since >= kShovedFor && speed < 1.f);
}

Glide GlideOff(const proto::Vec3 &off, const proto::Vec3 &from, const proto::Vec3 &to,
               const proto::Vec3 &way, float read, bool known, float seconds) {
  const float before = std::hypot(off.x, off.y, off.z);
  if (!(seconds >= 0.f) || seconds > kGlideGap || !std::isfinite(before))
    return {};
  Glide out;
  const float left = before > 0.f ? std::max(0.f, before - kGlide * seconds) / before : 0.f;
  out.off = {off.x * left, off.y * left, off.z * left};
  const proto::Vec3 step{to.x - from.x, to.y - from.y, to.z - from.z};
  const proto::Vec3 past{step.x - way.x * seconds, step.y - way.y * seconds,
                         step.z - way.z * seconds};
  const float went = std::hypot(step.x, step.y, step.z);
  const float jump = std::hypot(past.x, past.y, past.z);
  // (its own pulling away or braking, 10 m/s², is none; nor is a stop)
  const float least = kHopLeast + 5.f * seconds * seconds;
  if (!known || !(jump >= least) || jump > kHopMost || went < least)
    return out;
  const bool backward = step.x * way.x + step.y * way.y + step.z * way.z < 0.f;
  const float fastest = std::max(std::hypot(way.x, way.y, way.z), read < kHopRead ? read : 0.f);
  if (!backward && went < fastest * seconds + least)
    return out;
  out.hop = true;
  out.off = {out.off.x - past.x, out.off.y - past.y, out.off.z - past.z};
  const float all = std::hypot(out.off.x, out.off.y, out.off.z);
  if (all > kHopMost)
    out.off = {out.off.x * kHopMost / all, out.off.y * kHopMost / all, out.off.z * kHopMost / all};
  return out;
}

bool JoinsNow(float speed, const proto::Vec3 &at, const proto::Vec3 &forward,
              const proto::Vec3 &right, std::span<const proto::Vec3> others) {
  return speed > kJoinStands || !LaneBlocked(at, forward, right, kJoinReach, others);
}

bool JoinOff(std::int32_t flags) {
  return (flags & (proto::kTrafficDestroyed | proto::kTrafficAbandoned)) != 0;
}

Retire RetireStep(bool own, bool defined, bool managed, bool seated, bool claimed, bool mounted) {
  if (own || !defined || !managed)
    return Retire::Leave;
  if (seated || claimed || mounted)
    return claimed ? Retire::Leave : Retire::Reuse;
  return Retire::Delete;
}

Leftover LeftoverStep(bool gate, bool occupied, bool leaving, float freeFor, bool held, bool inView,
                      float distance) {
  if (occupied)
    return Leftover::Occupied;
  if (leaving)
    return Leftover::Leaving;
  if (!(freeFor >= kLeftoverFreeSeconds))
    return Leftover::Unsettled;
  if (held)
    return Leftover::Held;
  if (!(distance >= kLeftoverNear) || (inView && distance < kLeftoverFar))
    return Leftover::Seen;
  if (!gate)
    return Leftover::NoGate;
  return Leftover::Remove;
}

const char *LeftoverWhy(Leftover step) {
  switch (step) {
  case Leftover::Remove:
    return "";
  case Leftover::Occupied:
    return "someone in it";
  case Leftover::Leaving:
    return "a leaving player's body still there";
  case Leftover::Unsettled:
    return "nobody in it for less than 5 s";
  case Leftover::Held:
    return "held kinematic";
  case Leftover::Seen:
    return "in our sight";
  case Leftover::NoGate:
    return "the dispose gate is off";
  }
  return "?";
}

std::int32_t CarFlags(bool driver, bool remote, bool prevention, bool destroyed, bool siren,
                      bool lit, bool panic, bool abandoned) {
  std::int32_t flags = 0;
  if (!driver && !remote)
    flags += 1;
  if (prevention)
    flags += 2;
  if (destroyed)
    flags += 4;
  if (siren)
    flags += 16;
  if (lit)
    flags += 32;
  if (panic)
    flags += 64;
  if (abandoned)
    flags += 128;
  return flags;
}

std::int32_t CarLamps(std::int32_t engine, bool hornOn, float sinceHorn, std::int32_t doors) {
  std::int32_t lamps = 0;
  if (engine > 0)
    lamps |= engine & (proto::kTrafficBrake | proto::kTrafficReverse | proto::kTrafficBlinkLeft |
                       proto::kTrafficBlinkRight);
  if (hornOn || (sinceHorn >= 0.f && sinceHorn < kHornHeld))
    lamps |= proto::kTrafficHorn;
  lamps |= (doors << 8) & proto::kTrafficDoors;
  return lamps;
}

std::int32_t LampTurn(std::int32_t before, std::int32_t after, std::int32_t mask) {
  const bool was = (before & mask) != 0, is = (after & mask) != 0;
  return was == is ? 0 : is ? 1 : -1;
}

bool RoadblockDue(std::int32_t stage, bool mounted, std::int32_t starState, std::int32_t out,
                  std::int32_t limit, float now, float next) {
  return stage >= kRoadblockFrom && mounted && starState != kStarBlinking &&
         out < std::max(limit, 1) && now >= next;
}

namespace {
proto::Vec3 Flat2(const proto::Vec3 &v) {
  const float length = std::sqrt(v.x * v.x + v.y * v.y);
  if (!(length > 1e-4f))
    return {0.f, 1.f, 0.f};
  return {v.x / length, v.y / length, 0.f};
}
} // namespace

float RoadblockAhead(float near, float far, std::int32_t attempt) {
  if (attempt < 0 || attempt >= kRoadblockTries)
    return 0.f;
  if (!(near > 0.f) || !(far >= near)) {
    near = kRoadblockNear;
    far = kRoadblockFar;
  }
  float ahead = (near + far) / 2.f;
  for (std::int32_t i = 0; i < attempt; ++i)
    ahead /= 2.f;
  return std::max(ahead, kRoadblockClosest);
}

proto::Vec3 RoadblockOrigin(const proto::Vec3 &at, const proto::Vec3 &forward, float ahead) {
  if (!(ahead > 0.f))
    ahead = RoadblockAhead(0.f, 0.f, 0);
  const proto::Vec3 way = Flat2(forward);
  return {at.x + way.x * ahead, at.y + way.y * ahead, at.z};
}

float RoadblockRingMin(float ahead) { return std::max(ahead - kRoadblockSearch, 0.f); }
float RoadblockRingMax(float ahead) { return std::max(ahead, 0.f) + kRoadblockSearch; }

float RoadblockTurn(const proto::Vec3 &before, const proto::Vec3 &now, float seconds) {
  if (!(seconds > 0.f) || seconds > kRoadblockTurnWindow)
    return 0.f;
  const proto::Vec3 a = Flat2(before), b = Flat2(now);
  const float dot = std::clamp(a.x * b.x + a.y * b.y, -1.f, 1.f);
  return std::acos(dot) * 57.29578f / seconds;
}

std::int32_t RoadblockPick(const proto::Vec3 &at, const proto::Vec3 &forward,
                           const proto::Vec3 &origin, std::span<const proto::Vec3> points,
                           float ahead, float turn) {
  if (!(ahead > 0.f))
    ahead = RoadblockAhead(0.f, 0.f, 0);
  const proto::Vec3 way = Flat2(forward);
  const bool turning = turn >= kRoadblockTurning;
  std::int32_t best = -1;
  float bestGap = 0.f;
  for (std::size_t i = 0; i < points.size(); ++i) {
    const float dx = points[i].x - at.x;
    const float dy = points[i].y - at.y;
    const float distance = std::sqrt(dx * dx + dy * dy);
    if (distance < ahead / 2.f || (!turning && (dx * way.x + dy * way.y) / distance < 0.7071f))
      continue;
    const float ox = points[i].x - origin.x;
    const float oy = points[i].y - origin.y;
    const float gap = turning ? std::abs(distance - ahead) : ox * ox + oy * oy;
    if (best < 0 || gap < bestGap) {
      best = static_cast<std::int32_t>(i);
      bestGap = gap;
    }
  }
  return best;
}

proto::Vec3 RoadblockAcross(const proto::Vec3 &forward) {
  const proto::Vec3 way = Flat2(forward);
  return {way.y, -way.x, 0.f};
}

bool RoadblockFallback(std::int32_t missedRounds) { return missedRounds >= kRoadblockRounds; }

bool RoadblockLeft(float distance, float despawn) {
  return distance > (despawn > 0.f ? despawn : kRoadblockDespawn);
}

std::int32_t AttackFlags(std::string_view attackType) {
  if (attackType == "Explosion" || attackType == "PressureWave")
    return 2;
  if (attackType == "Melee" || attackType == "QuickMelee" || attackType == "StrongMelee")
    return 4;
  return 0;
}
} // namespace tandem::traffic
