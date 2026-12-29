#include "tandem/npcs.hpp"

#include "tandem/regions.hpp"

#include <algorithm>
#include <cmath>
#include <utility>

namespace tandem::npcs {
float QuietRange(bool quiet) { return quiet ? regions::kRadius : regions::kQuietIn; }

Quiet QuietStep(bool unplaced, bool covered, bool quiet, float unplacedSince, float coveredSince,
                float now) {
  Quiet out{.unplacedSince = unplacedSince, .coveredSince = coveredSince};
  if (unplaced) {
    if (out.unplacedSince <= 0.0f)
      out.unplacedSince = now;
  } else {
    out.unplacedSince = 0.0f;
  }
  out.assumeTogether = unplaced && now - out.unplacedSince >= kUnplacedWait;
  if (unplaced && !out.assumeTogether) {
    out.wait = true;
    return out;
  }
  if (!covered || quiet)
    out.coveredSince = 0.0f;
  else if (out.coveredSince <= 0.0f || now < out.coveredSince)
    out.coveredSince = now;
  if (covered && !quiet && now - out.coveredSince >= kCoveredWait)
    out.crowd = Crowd::Off;
  else if (!covered && quiet)
    out.crowd = Crowd::On;
  return out;
}

Density DensityStep(float share, float current) {
  if (!(share > 0.0f) || !(std::fabs(share - current) >= kDensityStep))
    return Density::Keep;
  return share >= kDensityFull ? Density::Reset : Density::Set;
}

bool LedgerOn(bool hides, std::uint32_t you, bool on, std::int32_t deathsNear) {
  return hides && you != 0 && on && deathsNear > 0;
}

bool MayBury(bool dead, bool unconscious, bool defeated, bool known, bool inCombat) {
  return !dead && !unconscious && !defeated && (!known || !inCombat);
}

bool Candidate(std::int32_t count, bool riding, bool dead, bool puppet, bool proxy, bool body,
               bool hidden, float distance) {
  return count < kMaxListed && !riding && !dead && !puppet && !proxy && !body && !hidden &&
         distance <= regions::kShare;
}

UnlistedAs Unlisted(bool ours, bool candidate, float distance, float nearestOther,
                    std::int32_t farTaken) {
  if (ours)
    return distance <= regions::kRadius ? UnlistedAs::Near : UnlistedAs::No;
  if (!candidate)
    return UnlistedAs::No;
  const float nearest = nearestOther >= 0.0f ? std::min(distance, nearestOther) : distance;
  if (nearest <= kUnlistedReach)
    return UnlistedAs::Near;
  return nearest <= regions::kRadius && farTaken < kUnlistedFar ? UnlistedAs::Far : UnlistedAs::No;
}

ShareKind KindOf(bool candidate, bool ours, bool dead, bool keeps) {
  if (candidate)
    return keeps ? ShareKind::Urgent : ShareKind::Candidate;
  if (!ours || dead)
    return ShareKind::Other;
  return keeps ? ShareKind::Kept : ShareKind::Shared;
}

std::vector<Budgeted> Shares(std::span<const float> distances, std::span<const ShareKind> kinds,
                             std::int32_t budget, std::span<const float> others) {
  const auto n = std::min(distances.size(), kinds.size());
  std::vector<Budgeted> out(kinds.size(), Budgeted::Stays);
  std::int32_t room = budget;
  std::vector<std::size_t> order;
  for (std::size_t i = 0; i < n; ++i) {
    if (kinds[i] == ShareKind::Kept || kinds[i] == ShareKind::Urgent)
      --room;
    if (kinds[i] == ShareKind::Urgent)
      out[i] = Budgeted::Admit;
    else if (kinds[i] == ShareKind::Candidate || kinds[i] == ShareKind::Shared)
      order.push_back(i);
  }
  const auto key = [&](std::size_t i) {
    auto metres = distances[i];
    if (i < others.size() && others[i] >= 0.0f)
      metres = std::min(metres, others[i]);
    return kinds[i] == ShareKind::Shared ? metres - kStickMetres : metres;
  };
  std::stable_sort(order.begin(), order.end(),
                   [&](std::size_t a, std::size_t b) { return key(a) < key(b); });
  for (std::size_t k = 0; k < order.size(); ++k) {
    const auto i = order[k];
    const bool in = static_cast<std::int64_t>(k) < room;
    if (kinds[i] == ShareKind::Candidate)
      out[i] = in ? Budgeted::Admit : Budgeted::Waits;
    else if (!in)
      out[i] = Budgeted::Cut;
  }
  return out;
}

Admit AdmitNew(bool unplaced, bool assumeTogether, bool covered, bool ridesUnshared, bool engaged,
               bool vendorBuried, bool hides, bool twin, bool seen, bool placed) {
  if (unplaced && !assumeTogether)
    return Admit::Wait;
  if (covered && ridesUnshared)
    return Admit::Rider;
  if (covered && !engaged && !(seen && !placed))
    return Admit::Hold;
  if (vendorBuried)
    return Admit::HoldBuried;
  if (hides && twin)
    return Admit::HoldTwin;
  return Admit::Announce;
}

Admit AdmitPlaced(twins::Stands stands, bool unplaced, bool assumeTogether, bool covered,
                  bool theirWorld, bool ridesUnshared, bool engaged, bool vendorBuried,
                  float alone) {
  if (unplaced && !assumeTogether)
    return Admit::Wait;
  if (covered && ridesUnshared)
    return Admit::Rider;
  if (vendorBuried)
    return Admit::HoldBuried;
  if (stands >= twins::Stands::Here)
    return Admit::HoldTwin;
  if (stands == twins::Stands::Coming)
    return Admit::Wait;
  if (covered && !engaged) {
    if (alone < kStandInWait)
      return Admit::Wait;
    if (theirWorld)
      return Admit::Hold;
  }
  return Admit::Announce;
}

bool TheirWorld(bool covered, bool close, bool story) { return covered && (close || story); }

bool HoldsNow(float waited, bool seen, bool beside) {
  return waited >= kHoldFresh && (!seen || beside || waited >= kHoldInSight);
}

bool StandInWaits(float ours) { return ours >= 0.f && ours < kHoldFresh; }

bool StandInHere(float since) { return since >= kLoads; }

bool Released(twins::Stands stands, float empty, bool theirWorld) {
  return stands < twins::Stands::Here && empty >= kEmptyWait &&
         !(theirWorld && stands == twins::Stands::No);
}

bool TakeWaits(bool body, bool coming, float waited) {
  return !body && coming && waited < kTakeWait;
}

Ride RideOf(bool mounted, bool shared, bool held, bool keep, bool known, float waited) {
  if (!mounted || shared)
    return Ride::Free;
  if (held)
    return Ride::Rider;
  if (keep)
    return Ride::Free;
  if (known && waited >= kRideWait)
    return Ride::Withdraw;
  return Ride::Wait;
}

std::int32_t Listed(bool ours, std::int32_t count, bool riding, bool dead) {
  if (!ours || riding || dead)
    return 0;
  return kListedSeen | (count < kMaxListed ? kListedShared : 0);
}

bool HoldsSlot(bool ready, bool dead, bool down) { return ready && !dead && !down; }

bool SlotDue(bool waits, float since, float now) {
  return !waits || now - since >= kSlotRetry || now < since;
}

bool SlotIdle(bool seated, bool keptByUs, float speed) {
  return !seated && (!keptByUs || speed < kIdleSpeed);
}

std::int32_t SlotFrom(std::span<const float> distances, const std::vector<bool> &idle,
                      float newcomer) {
  const auto n = std::min(distances.size(), idle.size());
  std::int32_t best = kSlotNone;
  for (std::size_t i = 0; i < n; ++i)
    if (idle[i] && (best < 0 || distances[i] > distances[static_cast<std::size_t>(best)]))
      best = static_cast<std::int32_t>(i);
  if (best < 0)
    return kSlotNone;
  return distances[static_cast<std::size_t>(best)] > newcomer ? best : kSlotWait;
}

bool Reborn(bool sameRecord, float jumped, bool fixed) {
  return !sameRecord || (!fixed && jumped > kRebornJump);
}

std::vector<std::int32_t> IndexIn(std::span<const std::uint64_t> keys,
                                  std::span<const std::uint64_t> table) {
  std::vector<std::pair<std::uint64_t, std::int32_t>> sorted;
  sorted.reserve(table.size());
  for (std::size_t i = 0; i < table.size(); ++i)
    sorted.emplace_back(table[i], static_cast<std::int32_t>(i));
  std::ranges::sort(sorted); // equal keys by index: the first comes first
  std::vector<std::int32_t> out;
  out.reserve(keys.size());
  for (const auto key : keys) {
    const auto it = std::ranges::lower_bound(sorted, std::pair{key, std::int32_t{-1}});
    out.push_back(it != sorted.end() && it->first == key ? it->second : -1);
  }
  return out;
}

std::uint32_t TurnPhase(std::uint32_t npc, std::uint32_t period) {
  if (period <= 1)
    return 0;
  // murmur3's finaliser: every bit of the id moves every bit of the mix.
  std::uint32_t h = npc;
  h ^= h >> 16;
  h *= 0x85ebca6bu;
  h ^= h >> 13;
  h *= 0xc2b2ae35u;
  h ^= h >> 16;
  return static_cast<std::uint32_t>((static_cast<std::uint64_t>(h) * period) >> 32);
}

bool TurnDue(std::uint32_t npc, std::uint32_t round, std::uint32_t period) {
  return period <= 1 || round % period == TurnPhase(npc, period);
}

bool ScaleDue(bool on, std::uint32_t npc, std::uint32_t turn, float scaledAt, float hitAt,
              float ownHitAt, std::int32_t detected, std::int32_t detectedBefore, bool sliced) {
  if (!on)
    return false;
  const bool first = scaledAt <= 0.0f;
  const bool engaged = detected != 0 && detectedBefore == 0;
  // A hit at the moment it was scaled may have come after it in that tick.
  const bool hit = (hitAt > 0.0f && hitAt >= scaledAt) || (ownHitAt > 0.0f && ownHitAt >= scaledAt);
  return first || engaged || hit || TurnDue(npc, turn, sliced ? kScalePasses : kScaleRounds);
}

SampleKind SampleDue(std::uint32_t npc, std::uint32_t turn, bool first, bool settling,
                     bool sliced) {
  if (!first && TurnDue(npc, turn, sliced ? kFullReadPasses : kFullReadRounds))
    return SampleKind::Full;
  return first || settling || TurnDue(npc, turn, sliced ? kSamplePasses : kSampleRounds)
             ? SampleKind::Sample
             : SampleKind::None;
}

bool WakeDue(float wokeAt, float now) { return wokeAt > 0.0f && now - wokeAt >= kWakeCheck; }

bool PaceTakes(std::int32_t done, std::int32_t total, float sinceS, float periodS, float spentUs,
               float budgetUs, bool held) {
  if (done >= total)
    return false;
  const float pace =
      std::isfinite(sinceS) && periodS > 0.0f ? std::clamp(sinceS / periodS, 0.0f, 1.0f) : 1.0f;
  if (static_cast<float>(done) < std::ceil(static_cast<float>(total) * pace))
    return true;
  return !held && std::isfinite(spentUs) && spentUs < budgetUs;
}

bool SliceTakes(std::int32_t done, std::int32_t total, float passS, float spentUs,
                bool roundFrame) {
  return PaceTakes(done, total, passS, kSlicePassS, spentUs, kSliceBudgetUs, roundFrame);
}

bool RoundTakes(std::int32_t done, std::int32_t total, float sinceS, float spentUs) {
  return PaceTakes(done, total, sinceS, kRoundPassS, spentUs, kRoundBudgetUs, false);
}

bool SliceNewPass(std::int32_t done, std::int32_t total, float passS) {
  return total <= 0 || passS < 0.0f || (done >= total && !(passS < kSlicePassS));
}

bool SliceUrgent(float slicedAt, float lastHitAt, float lastOwnHitAt, bool detectionChanged,
                 std::int32_t fresh) {
  const bool never = !(slicedAt > 0.0f);
  const float since = never ? 0.0f : slicedAt;
  return (lastHitAt > 0.0f && lastHitAt >= since) ||
         (lastOwnHitAt > 0.0f && lastOwnHitAt >= since) || detectionChanged ||
         (never && fresh < kSliceFreshPerRound);
}

bool HealthSay(float health, float sent, std::int32_t protect, std::int32_t sentProtect) {
  return std::fabs(health - sent) >= kHealthStep || protect != sentProtect;
}

bool PoiseSay(float poise, float sent) {
  return std::fabs(poise - sent) >= kPoiseStep || (poise <= 0.0f && sent > 0.0f);
}

bool Kept(bool seen, float pendingUntil, float now) { return seen || pendingUntil > now; }

bool CorpseNear(bool dead, float distance) { return dead && distance < kCorpseRange; }

std::uint32_t KillerOf(std::uint32_t named, bool namedOurV, std::uint32_t you,
                       std::uint32_t guestBy, float guestAgo, float ownAgo) {
  const bool own = ownAgo >= 0.f;
  const bool guestLast = guestBy != 0 && guestAgo < kKillCredit && (!own || guestAgo < ownAgo);
  if (namedOurV)
    return guestLast ? guestBy : you;
  if (named != 0)
    return named;
  if (guestLast)
    return guestBy;
  return own && ownAgo < kKillCredit ? you : 0;
}

bool GiveRefused(bool holds, bool dead, bool down, bool bodyDead, bool pinned, bool seated,
                 bool takedown, bool away) {
  return holds || dead || down || bodyDead || pinned || seated || takedown || away;
}

std::int32_t HandFlags(bool inCombat, bool defeated) {
  return (inCombat ? 1 : 0) + (defeated ? 2 : 0);
}

std::uint32_t FightTarget(const std::vector<bool> &fighting, std::uint32_t to) {
  std::uint32_t target = 0;
  for (std::size_t i = 0; i < fighting.size(); ++i) {
    const auto p = static_cast<std::uint32_t>(i + 1);
    if (fighting[i] && (target == 0 || p == to))
      target = p;
  }
  return target;
}

std::int32_t HostileMask(const std::vector<bool> &hostile) {
  std::int32_t mask = 0;
  std::int32_t bit = 1;
  for (const bool h : hostile) {
    if (h)
      mask += bit;
    bit *= 2;
  }
  return mask;
}

bool CarriesEffect(float left, std::int32_t count) {
  return left > kCarriedLeft && count < kCarried;
}

bool StoryNpc(bool marked, std::int32_t affiliation, std::int32_t priority) {
  return marked || (affiliation >= 1 && affiliation <= 5) || priority == kSpawnPriorityQuest;
}

bool AdoptRefused(bool proxyDead, bool bodyDead, bool away) {
  return proxyDead || bodyDead || away;
}

bool JoinsCrowd(bool placed, bool story, bool fighting, bool seated, bool down) {
  return !placed && !story && !fighting && !seated && !down;
}

bool KeepsSeat(bool seated, bool street, bool mine) { return seated && street && mine; }

bool RestoreEffect(bool valid, bool worn) { return valid && !worn; }

RestoreFrom RestoreFromWhom(bool damageOverTime, bool giverHere) {
  if (!damageOverTime)
    return RestoreFrom::Nobody;
  return giverHere ? RestoreFrom::Giver : RestoreFrom::NotPut;
}

bool RestoreTime(bool valid, float remaining) { return valid && remaining > 0.0f; }

bool HostileTo(std::int32_t mask, std::uint32_t player) {
  if (player == 0 || player > 31)
    return false;
  return (mask & (1 << (player - 1))) != 0;
}

std::int32_t AttitudeMask(const std::vector<std::int32_t> &attitudes) {
  std::int32_t mask = proto::kAttitudesUnknown;
  for (std::size_t i = 0; i < attitudes.size() && i < 8; ++i)
    if (attitudes[i] >= 0 && attitudes[i] <= 2)
      mask &= ~((3 - attitudes[i]) << (2 * i));
  return mask;
}

std::int32_t AttitudeOf(std::int32_t mask, std::uint32_t player) {
  if (mask < 0 || player == 0 || player > 8)
    return -1;
  const auto attitude = (mask >> (2 * (player - 1))) & 3;
  return attitude == 3 ? -1 : attitude;
}

std::int32_t MirrorAttitude(std::int32_t said, std::int32_t applied, std::uint32_t player,
                            std::int32_t current) {
  const auto want = AttitudeOf(said, player);
  if (want < 0 || AttitudeOf(applied, player) == want || current == want)
    return -1;
  return want;
}

std::int32_t MirrorApplied(std::int32_t said, std::int32_t applied, std::int32_t present) {
  const std::int32_t before = applied < 0 ? proto::kAttitudesUnknown : applied;
  const std::int32_t now = said < 0 ? proto::kAttitudesUnknown : said;
  std::int32_t mask = 0;
  for (int i = 0; i < 8; ++i)
    mask |= (((present >> i) & 1) != 0 ? now : before) & (3 << (2 * i));
  return mask;
}

bool FightGoesOn(bool fights, float foughtAt, float now) {
  return fights || (foughtAt > 0.0f && now >= foughtAt && now - foughtAt < kAngerCalm);
}

Anger AngerFor(bool drawn, bool culprit, bool fightGoesOn, std::int32_t attitude, float toNpc,
               float toCulprit) {
  const auto within = [&](float reach) {
    return (toNpc >= 0.0f && toNpc <= reach) || (toCulprit >= 0.0f && toCulprit <= reach);
  };
  if (!drawn)
    return culprit && fightGoesOn && attitude == 1 && within(kAngerIn) ? Anger::DrawIn
                                                                       : Anger::None;
  if (!fightGoesOn || !within(kAngerOut) || attitude == 0)
    return Anger::LetGo;
  return attitude == 1 ? Anger::DrawIn : Anger::None;
}

Handed AngerHanded(bool hostile, bool said, bool drawnIn, bool unsaid, bool deed,
                   std::int32_t table) {
  if (!hostile || table == 2)
    return Handed::None;
  const bool did = unsaid ? deed : said && !drawnIn;
  return did ? Handed::Deed : Handed::Drawn;
}

bool EffectDropped(bool dead, bool relicMark, bool ownMarker, bool valid) {
  return (dead && !relicMark) || ownMarker || !valid;
}

bool EffectWaits(float since, float now) { return now - since < kEffectWait; }

bool EffectIsHit(bool debuff, bool covert) { return debuff && !covert; }

Spawn SpawnFor(bool proxy, bool ours, bool placed, float distance) {
  if (proxy)
    return Spawn::Exists;
  if (ours)
    return Spawn::Ours;
  if (placed && distance > kSpawnRange)
    return Spawn::Far;
  return Spawn::Show;
}

std::uint32_t OwnerOr(std::uint32_t owner, std::uint32_t npc) {
  return owner != 0 ? owner : regions::Announcer(npc);
}

bool WatchTwin(bool outranks, std::int32_t pending) { return outranks && pending < kMaxTwins; }

bool TwinDue(float since, float now) { return now - since >= kTwinWait; }

bool TwinCandidate(bool dead, bool down, bool managed) { return !dead && !down && !managed; }

bool OneTooMany(std::int32_t standIns, std::int32_t ours) { return ours > 0 && standIns > ours; }

bool Lendable(bool inScene, bool crowd, bool vendor) { return inScene && !crowd && !vendor; }

std::int32_t Lend(bool lent, bool inScene, float metres, bool ourVHeld, bool ownerTalks) {
  if (!lent)
    return !ownerTalks && inScene && metres >= 0.f && metres <= kLendMetres ? 1 : 0;
  if (ourVHeld && metres >= 0.f)
    return 0;
  return ownerTalks || metres < 0.f || metres > kLendBackMetres ? 2 : 0;
}

bool ControllerDue(float seenAt, float now) { return seenAt > 0.0f && now - seenAt >= kRigLoad; }

bool BodyTakes(std::uint8_t was, std::uint8_t reason) {
  if (reason == proto::kGoneAway || reason == proto::kGoneDisposed)
    return true;
  return reason == proto::kGoneDead && was == proto::kGoneKnockedOut;
}

Shown ShowOutcome(Outcome ours, Outcome owner) {
  if (ours == owner)
    return Shown::Keep;
  if (ours > owner)
    return Shown::Rebody;
  return owner == Outcome::Dead ? Shown::Kill : Shown::Down;
}

bool ReattachDue(float reattachAt, float now) { return reattachAt > 0.0f && now >= reattachAt; }

bool SeatIdle(bool changed, float retryAt, float now) { return !changed || now < retryAt; }

bool Riding(bool mounted, float rodeAt, float now) {
  return mounted || (rodeAt > 0.0f && now - rodeAt < kRodeWait);
}

bool GuardDue(float guardAt, float now) { return now - guardAt >= kGuardEvery || now < guardAt; }

bool GuardOff(std::string_view id, bool over, std::uint32_t player, std::uint32_t you) {
  return id == "slide guard" && !over && (player == you || player == 0);
}

bool SeatWaits(bool hold, bool riding, bool guardOff, bool noStreetSeats, bool street) {
  return hold || (riding && guardOff) || (noStreetSeats && street);
}

bool FollowsSeat(bool ready, bool dead, bool down, bool seen) {
  return !dead && (ready || (seen && !down));
}

float BodySettle(float bodyAt, float now) {
  return now - bodyAt < kBodySettle ? now + kBodyRetry : -1.0f;
}

float SeatGate(bool streetCar, float shownFor, float gateAt, float now) {
  if (streetCar && shownFor < kFreshCar)
    return now + kSeatRetry;
  if (now < gateAt && now >= gateAt - kSeatEvery)
    return gateAt;
  return -1.0f;
}

bool SeatsFirst(float metres, float best) { return best < 0.0f || metres < best; }

bool SeatSaidAgain(bool sameSlot, std::uint32_t sent, std::uint32_t current) {
  return !sameSlot || (current != 0 && current != sent);
}

bool Jumped(float checkedAt, float now, bool rebuilt, bool placed, float moved, float clockAt,
            float clock) {
  if (checkedAt > 0.0f && now - checkedAt > kCheckGap)
    return true;
  if (checkedAt > 0.0f && rebuilt)
    return true;
  if (placed && moved > kJump)
    return true;
  return clockAt > 0.0f && clock - clockAt > kClockSkip;
}

bool Streamed(float jumpedAt, float now) { return jumpedAt > 0.0f && now - jumpedAt < kStreamed; }

Since Orphan(bool dead, bool down, bool shared, float since, float now) {
  if (dead || down || shared)
    return {};
  if (since <= 0.0f)
    return {.since = now};
  return {.since = since, .due = now - since >= kOrphan};
}

Since BodyGone(bool kept, float seenAt, bool body, float since, float now) {
  if (!kept || !(seenAt > 0.0f) || body)
    return {};
  if (since <= 0.0f)
    return {.since = now};
  return {.since = since, .due = now - since >= kGone};
}

Since DownHere(bool ready, bool dead, bool down, bool limp, std::int32_t here, bool held,
               float since, float now) {
  if (!ready || dead || down || limp ||
      ShowOutcome(static_cast<Outcome>(std::clamp(here, 0, 2)), Outcome::Up) != Shown::Rebody)
    return {};
  if (since <= 0.0f)
    return {.since = now};
  return {.since = since, .due = !held && now - since >= kDownAlone};
}

bool WoundDue(bool down, bool ragdolling, float waited) {
  if (waited < 0.0f || ragdolling)
    return true;
  return waited >= (down ? kWoundWaitsRagdoll : kWoundWaitsDeath);
}

bool RecutDue(std::int32_t told, std::int32_t ours, bool cut, bool recut) {
  return cut && !recut && told > 0 && ours > told;
}

Missing MissingFor(bool lost, bool streamed, bool placed, float distance, float first, float now) {
  if (lost)
    return Missing::Spawn;
  if (placed && distance > kSpawnRange)
    return Missing::Far;
  if (first < 0.0f)
    return Missing::Spawn;
  if (now - first < kMissing)
    return Missing::Wait;
  return streamed ? Missing::Spawn : Missing::Fallback;
}

bool Movable(bool ready, bool dead, bool down, bool seatWaits, bool seated) {
  return ready && !dead && !down && !seatWaits && !seated;
}

bool OwnBody(bool gameBody, bool placed, bool movable, bool seen) {
  return gameBody && !placed && movable && !seen;
}

Since Stray(float off, bool ownerInWorkspot, bool pairedWithOurV, float strayAt, float now) {
  const bool stray = off > kStrayFar || (off > kStrayNear && !ownerInWorkspot && !pairedWithOurV);
  if (!stray)
    return {};
  const float since = strayAt <= 0.0f ? now : strayAt;
  return {.since = since, .due = off > kStrayFar || now - since >= kStrayHold};
}

bool PairedWithOurV(bool ourVInWorkspot, bool copyInWorkspot, bool copySynced) {
  return ourVInWorkspot && copyInWorkspot && copySynced;
}

bool PutBack(bool seen, float off, float strayAt, float now) {
  return !seen || now - strayAt > (off > kStrayFar ? kStraySeenFar : kStraySeenNear);
}

bool ControllerBack(bool wants, bool movable, bool mounted, bool inWorkspot, float backAt,
                    float now) {
  if (!wants || !movable || mounted || inWorkspot)
    return false;
  return backAt <= 0.0f || now < backAt || now - backAt >= kControllerBackEvery;
}

bool KeepsController(bool movable, bool mounted, bool inWorkspot) {
  return movable && !mounted && !inWorkspot;
}

Hips ReadHips(bool found, float overRoot) {
  if (!found || overRoot < kHipsLow || overRoot > kHipsHigh)
    return Hips::Unread;
  return overRoot < kHipsUpright ? Hips::Sits : Hips::Upright;
}

Draws DrawsRider(Hips hips, bool judged, bool must, float sat) {
  if (sat < kSitSettle)
    return Draws::Wait;
  if (must || !judged || hips == Hips::Sits)
    return Draws::Draw;
  return sat >= kUprightWait ? Draws::Never : Draws::Wait;
}

bool HidesRider(Hips before, Hips now, bool judged, bool must) {
  return judged && !must && before == Hips::Upright && now == Hips::Upright;
}

Since SeatLost(bool alive, bool inSeat, std::int32_t tries, float since, float now) {
  if (!alive || inSeat || tries >= kSeatTries)
    return {};
  if (since <= 0.0f)
    return {.since = now};
  return {.since = since, .due = now - since >= kSeatLost};
}

Removal RemovalStep(bool quiet, bool detaching, bool hidden, float waited) {
  if (quiet)
    return Removal::Delete;
  if (waited >= 2.0f * kRemovalMost || (waited >= kRemovalMost && !detaching))
    return Removal::Anyway;
  return waited >= kRemovalHide && !hidden && !detaching ? Removal::Hide : Removal::Wait;
}
} // namespace tandem::npcs
