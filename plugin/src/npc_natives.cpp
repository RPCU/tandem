// NPCs' rules (tandem/npcs.hpp; docs/architecture/npcs.md, regions.md):
// `TandemNpcRules` static functions, declared on the script side in
// scripts/tandem/NpcNatives.reds: keep the two in sync
// (tools/check-natives.py reads every pair). Pure: they only convert and
// call core, any thread may call them (Npcs.reds' hooks among them).

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "tandem/npcs.hpp"

#include <RedLib.hpp>

#include <algorithm>
#include <cstdint>
#include <vector>

namespace tandem::plugin {
// Our crowd under a cover, each pass (npcs::QuietStep). Plain fields only
// (the script VM aligns struct locals to 8).
struct TandemNpcQuiet {
  float unplacedSince{};
  float coveredSince{};
  bool assumeTogether{};
  bool wait{};          // nothing more this pass
  std::int32_t crowd{}; // 0 keep, 1 off, 2 on
};
static_assert(alignof(TandemNpcQuiet) <= 8, "the script VM aligns struct locals to 8");

twins::Stands StandsOf(std::int32_t stands) {
  return static_cast<twins::Stands>(std::clamp(stands, 0, 3));
}

// A timer (npcs::Since): since when (0: not so), and whether it ran out.
struct TandemNpcSince {
  float since{};
  bool due{};
};
static_assert(alignof(TandemNpcSince) <= 8, "the script VM aligns struct locals to 8");

namespace {
std::vector<bool> Bools(const Red::DynArray<bool> &values) {
  return {values.begin(), values.end()};
}

TandemNpcSince Of(const npcs::Since &since) { return {.since = since.since, .due = since.due}; }
} // namespace

struct TandemNpcRules : Red::IScriptable {
  // Our crowd under a cover (npcs::QuietRange, QuietStep, DensityStep: 0
  // keep, 1 set, 2 the game's own).
  static float QuietRange(bool quiet) { return npcs::QuietRange(quiet); }
  static TandemNpcQuiet QuietStep(bool unplaced, bool covered, bool quiet, float unplacedSince,
                                  float coveredSince, float now) {
    const auto q = npcs::QuietStep(unplaced, covered, quiet, unplacedSince, coveredSince, now);
    return {.unplacedSince = q.unplacedSince,
            .coveredSince = q.coveredSince,
            .assumeTogether = q.assumeTogether,
            .wait = q.wait,
            .crowd = static_cast<std::int32_t>(q.crowd)};
  }
  static std::int32_t DensityStep(float share, float current) {
    return static_cast<std::int32_t>(npcs::DensityStep(share, current));
  }

  // Sharing the NPCs we run (npcs::kMaxShared, kNearRange, kNearInterval).
  static std::int32_t MaxShared() { return npcs::kMaxShared; }
  static float NearRange() { return npcs::kNearRange; }
  static float NearInterval() { return npcs::kNearInterval; }
  static bool LedgerOn(bool hides, std::uint32_t you, bool on, std::int32_t deathsNear) {
    return npcs::LedgerOn(hides, you, on, deathsNear);
  }
  static bool MayBury(bool dead, bool unconscious, bool defeated, bool known, bool inCombat) {
    return npcs::MayBury(dead, unconscious, defeated, known, inCombat);
  }
  static bool Candidate(std::int32_t count, bool riding, bool dead, bool puppet, bool proxy,
                        bool body, bool hidden, float distance) {
    return npcs::Candidate(count, riding, dead, puppet, proxy, body, hidden, distance);
  }
  static std::int32_t Unlisted(bool ours, bool candidate, float distance, float nearestOther,
                               std::int32_t farTaken) {
    return static_cast<std::int32_t>(
        npcs::Unlisted(ours, candidate, distance, nearestOther, farTaken));
  }
  // The budget (npcs::KindOf: 0 not counted, 1 candidate, 2 shared, 3 kept,
  // 4 a candidate shared whatever;
  // Shares, per NPC: 0 stays, 1 admit, 2 waits, 3 cut; CountOf: how many
  // of a verdict).
  static std::int32_t ShareKind(bool candidate, bool ours, bool dead, bool keeps) {
    return static_cast<std::int32_t>(npcs::KindOf(candidate, ours, dead, keeps));
  }
  static Red::DynArray<std::int32_t> Shares(Red::DynArray<float> distances,
                                            Red::DynArray<std::int32_t> kinds, std::int32_t budget,
                                            Red::DynArray<float> others) {
    const std::vector<float> d(distances.begin(), distances.end());
    const std::vector<float> o(others.begin(), others.end());
    std::vector<npcs::ShareKind> k;
    for (const auto kind : kinds)
      k.push_back(kind >= 0 && kind <= 4 ? static_cast<npcs::ShareKind>(kind)
                                         : npcs::ShareKind::Other);
    Red::DynArray<std::int32_t> out;
    for (const auto verdict : npcs::Shares(d, k, budget, o))
      out.EmplaceBack(static_cast<std::int32_t>(verdict));
    return out;
  }
  static std::int32_t CountOf(Red::DynArray<std::int32_t> values, std::int32_t value) {
    return static_cast<std::int32_t>(std::count(values.begin(), values.end(), value));
  }
  // 0 wait, 1 rider, 2 hold, 3 hold (buried vendor), 4 hold (twin), 5 announce.
  static std::int32_t AdmitNew(bool unplaced, bool assumeTogether, bool covered, bool ridesUnshared,
                               bool engaged, bool vendorBuried, bool hides, bool twin, bool seen,
                               bool placed) {
    return static_cast<std::int32_t>(npcs::AdmitNew(unplaced, assumeTogether, covered,
                                                    ridesUnshared, engaged, vendorBuried, hides,
                                                    twin, seen, placed));
  }
  // The same answers, for one placed in the world, by who stands in for it
  // here (`stands`: TandemRegions.StandsFor).
  static std::int32_t AdmitPlaced(std::int32_t stands, bool unplaced, bool assumeTogether,
                                  bool covered, bool theirWorld, bool ridesUnshared, bool engaged,
                                  bool vendorBuried, float alone) {
    return static_cast<std::int32_t>(npcs::AdmitPlaced(StandsOf(stands), unplaced, assumeTogether,
                                                       covered, theirWorld, ridesUnshared, engaged,
                                                       vendorBuried, alone));
  }
  static float TheirPeople() { return npcs::kTheirPeople; }
  static bool TheirWorld(bool covered, bool close, bool story) {
    return npcs::TheirWorld(covered, close, story);
  }
  static bool TakeWaits(bool body, bool coming, float waited) {
    return npcs::TakeWaits(body, coming, waited);
  }
  static bool HoldsNow(float waited, bool seen, bool beside) {
    return npcs::HoldsNow(waited, seen, beside);
  }
  static bool Released(std::int32_t stands, float empty, bool theirWorld) {
    return npcs::Released(StandsOf(stands), empty, theirWorld);
  }
  // 0 free, 1 rider, 2 waits for its vehicle, 3 leaves the shared world.
  static std::int32_t RideOf(bool mounted, bool shared, bool held, bool keep, bool known,
                             float waited) {
    return static_cast<std::int32_t>(npcs::RideOf(mounted, shared, held, keep, known, waited));
  }
  // 1 seen, 2 in this round's states.
  static std::int32_t Listed(bool ours, std::int32_t count, bool riding, bool dead) {
    return npcs::Listed(ours, count, riding, dead);
  }
  static bool Reborn(bool sameRecord, float jumped, bool fixed) {
    return npcs::Reborn(sameRecord, jumped, fixed);
  }
  static bool WakeDue(float wokeAt, float now) { return npcs::WakeDue(wokeAt, now); }
  // The share round's lookups, one pass a list (npcs::IndexIn).
  static Red::DynArray<std::int32_t> IndexIn(Red::DynArray<std::uint64_t> keys,
                                             Red::DynArray<std::uint64_t> table) {
    const std::vector<std::uint64_t> k(keys.begin(), keys.end());
    const std::vector<std::uint64_t> t(table.begin(), table.end());
    Red::DynArray<std::int32_t> out;
    for (const auto index : npcs::IndexIn(k, t))
      out.EmplaceBack(index);
    return out;
  }
  static bool SliceTakes(std::int32_t done, std::int32_t total, float passS, float spentUs,
                         bool roundFrame) {
    return npcs::SliceTakes(done, total, passS, spentUs, roundFrame);
  }
  static bool RoundTakes(std::int32_t done, std::int32_t total, float sinceS, float spentUs) {
    return npcs::RoundTakes(done, total, sinceS, spentUs);
  }
  static bool SliceNewPass(std::int32_t done, std::int32_t total, float passS) {
    return npcs::SliceNewPass(done, total, passS);
  }
  static bool SliceUrgent(float slicedAt, float lastHitAt, float lastOwnHitAt,
                          bool detectionChanged, std::int32_t fresh) {
    return npcs::SliceUrgent(slicedAt, lastHitAt, lastOwnHitAt, detectionChanged, fresh);
  }
  // The share's work on each NPC's turn (npcs::ScaleDue, SampleDue).
  static bool ScaleDue(bool on, std::uint32_t npc, std::int32_t turn, float scaledAt, float hitAt,
                       float ownHitAt, std::int32_t detected, std::int32_t detectedBefore,
                       bool sliced) {
    return npcs::ScaleDue(on, npc, static_cast<std::uint32_t>(turn), scaledAt, hitAt, ownHitAt,
                          detected, detectedBefore, sliced);
  }
  static std::int32_t SampleDue(std::uint32_t npc, std::int32_t turn, bool first, bool settling,
                                bool sliced) {
    return static_cast<std::int32_t>(
        npcs::SampleDue(npc, static_cast<std::uint32_t>(turn), first, settling, sliced));
  }
  static bool HealthSay(float health, float sent, std::int32_t protect, std::int32_t sentProtect) {
    return npcs::HealthSay(health, sent, protect, sentProtect);
  }
  static bool PoiseSay(float poise, float sent) { return npcs::PoiseSay(poise, sent); }
  static bool Kept(bool seen, float pendingUntil, float now) {
    return npcs::Kept(seen, pendingUntil, now);
  }
  static bool CorpseNear(bool dead, float distance) { return npcs::CorpseNear(dead, distance); }
  // Whose kill an NPC we run is (npcs::KillerOf).
  static std::uint32_t KillerOf(std::uint32_t named, bool namedOurV, std::uint32_t you,
                                std::uint32_t guestBy, float guestAgo, float ownAgo) {
    return npcs::KillerOf(named, namedOurV, you, guestBy, guestAgo, ownAgo);
  }

  // Hand-overs (regions.md §4).
  static bool GiveRefused(bool holds, bool dead, bool down, bool bodyDead, bool pinned, bool seated,
                          bool takedown, bool away) {
    return npcs::GiveRefused(holds, dead, down, bodyDead, pinned, seated, takedown, away);
  }
  static std::int32_t HandFlags(bool inCombat, bool defeated) {
    return npcs::HandFlags(inCombat, defeated);
  }
  static std::uint32_t FightTarget(Red::DynArray<bool> fighting, std::uint32_t to) {
    return npcs::FightTarget(Bools(fighting), to);
  }
  static std::int32_t HostileMask(Red::DynArray<bool> hostile) {
    return npcs::HostileMask(Bools(hostile));
  }
  static bool CarriesEffect(float left, std::int32_t count) {
    return npcs::CarriesEffect(left, count);
  }
  static bool StoryNpc(bool marked, std::int32_t affiliation, std::int32_t priority) {
    return npcs::StoryNpc(marked, affiliation, priority);
  }
  static bool AdoptRefused(bool proxyDead, bool bodyDead, bool away) {
    return npcs::AdoptRefused(proxyDead, bodyDead, away);
  }
  static bool JoinsCrowd(bool placed, bool story, bool fighting, bool seated, bool down) {
    return npcs::JoinsCrowd(placed, story, fighting, seated, down);
  }
  static bool KeepsSeat(bool seated, bool street, bool mine) {
    return npcs::KeepsSeat(seated, street, mine);
  }
  static bool RestoreEffect(bool valid, bool worn) { return npcs::RestoreEffect(valid, worn); }
  static std::int32_t RestoreFromWhom(bool damageOverTime, bool giverHere) {
    return static_cast<std::int32_t>(npcs::RestoreFromWhom(damageOverTime, giverHere));
  }
  static bool RestoreTime(bool valid, float remaining) {
    return npcs::RestoreTime(valid, remaining);
  }
  static bool HostileTo(std::int32_t mask, std::uint32_t player) {
    return npcs::HostileTo(mask, player);
  }
  static std::int32_t AttitudeMask(Red::DynArray<std::int32_t> attitudes) {
    return npcs::AttitudeMask({attitudes.begin(), attitudes.end()});
  }
  static std::int32_t AttitudeOf(std::int32_t mask, std::uint32_t player) {
    return npcs::AttitudeOf(mask, player);
  }
  static std::int32_t MirrorAttitude(std::int32_t said, std::int32_t applied, std::uint32_t player,
                                     std::int32_t current) {
    return npcs::MirrorAttitude(said, applied, player, current);
  }
  static std::int32_t MirrorApplied(std::int32_t said, std::int32_t applied, std::int32_t present) {
    return npcs::MirrorApplied(said, applied, present);
  }
  // A gang's anger: 0 nothing, 1 it turns on that V too, 2 it lets go.
  static bool FightGoesOn(bool fights, float foughtAt, float now) {
    return npcs::FightGoesOn(fights, foughtAt, now);
  }
  static std::int32_t AngerFor(bool drawn, bool culprit, bool fightGoesOn, std::int32_t attitude,
                               float toNpc, float toCulprit) {
    return static_cast<std::int32_t>(
        npcs::AngerFor(drawn, culprit, fightGoesOn, attitude, toNpc, toCulprit));
  }
  // Of one handed over: 0 nothing, 1 that V was drawn in, 2 it did it.
  static std::int32_t AngerHanded(bool hostile, bool said, bool drawnIn, bool unsaid, bool deed,
                                  std::int32_t table) {
    return static_cast<std::int32_t>(
        npcs::AngerHanded(hostile, said, drawnIn, unsaid, deed, table));
  }
  static bool EffectDropped(bool dead, bool relicMark, bool ownMarker, bool valid) {
    return npcs::EffectDropped(dead, relicMark, ownMarker, valid);
  }
  static bool EffectWaits(float since, float now) { return npcs::EffectWaits(since, now); }
  static bool EffectIsHit(bool debuff, bool covert) { return npcs::EffectIsHit(debuff, covert); }

  // Proxies: 0 its proxy exists, 1 we run it, 2 too far, 3 show it.
  static std::int32_t SpawnFor(bool proxy, bool ours, bool placed, float distance) {
    return static_cast<std::int32_t>(npcs::SpawnFor(proxy, ours, placed, distance));
  }
  static std::uint32_t OwnerOr(std::uint32_t owner, std::uint32_t npc) {
    return npcs::OwnerOr(owner, npc);
  }
  static bool WatchTwin(bool outranks, std::int32_t pending) {
    return npcs::WatchTwin(outranks, pending);
  }
  static bool TwinDue(float since, float now) { return npcs::TwinDue(since, now); }
  static bool TwinCandidate(bool dead, bool down, bool managed) {
    return npcs::TwinCandidate(dead, down, managed);
  }
  static bool StandInWaits(float ours) { return npcs::StandInWaits(ours); }
  static bool StandInHere(float since) { return npcs::StandInHere(since); }
  static bool OneTooMany(std::int32_t standIns, std::int32_t ours) {
    return npcs::OneTooMany(standIns, ours);
  }
  static bool Lendable(bool inScene, bool crowd, bool vendor) {
    return npcs::Lendable(inScene, crowd, vendor);
  }
  static std::int32_t Lend(bool lent, bool inScene, float metres, bool ourVHeld, bool ownerTalks) {
    return npcs::Lend(lent, inScene, metres, ourVHeld, ownerTalks);
  }
  static bool ControllerDue(float seenAt, float now) { return npcs::ControllerDue(seenAt, now); }
  // No puppet slot free (npcs::HoldsSlot, SlotDue, SlotIdle, SlotFrom: an
  // index, -1 the new one waits, -2 none idle).
  static bool HoldsSlot(bool ready, bool dead, bool down) {
    return npcs::HoldsSlot(ready, dead, down);
  }
  static bool SlotDue(bool waits, float since, float now) {
    return npcs::SlotDue(waits, since, now);
  }
  static bool SlotIdle(bool seated, bool keptByUs, float speed) {
    return npcs::SlotIdle(seated, keptByUs, speed);
  }
  static std::int32_t SlotFrom(Red::DynArray<float> distances, Red::DynArray<bool> idle,
                               float newcomer) {
    const std::vector<float> d(distances.begin(), distances.end());
    return npcs::SlotFrom(d, Bools(idle), newcomer);
  }
  // An NPC's outcome (0 up, 1 down alive, 2 dead): 0 keep, 1 down, 2 kill,
  // 3 a new body.
  static std::int32_t ShowOutcome(std::int32_t ours, std::int32_t owner) {
    const auto of = [](std::int32_t v) { return static_cast<npcs::Outcome>(std::clamp(v, 0, 2)); };
    return static_cast<std::int32_t>(npcs::ShowOutcome(of(ours), of(owner)));
  }

  // Seats.
  static bool ReattachDue(float reattachAt, float now) {
    return npcs::ReattachDue(reattachAt, now);
  }
  static bool SeatIdle(bool changed, float retryAt, float now) {
    return npcs::SeatIdle(changed, retryAt, now);
  }
  static bool Riding(bool mounted, float rodeAt, float now) {
    return npcs::Riding(mounted, rodeAt, now);
  }
  static bool GuardDue(float guardAt, float now) { return npcs::GuardDue(guardAt, now); }
  static bool GuardOff(Red::CString id, bool over, std::uint32_t player, std::uint32_t you) {
    return npcs::GuardOff(id.c_str(), over, player, you);
  }
  static bool SeatWaits(bool hold, bool riding, bool guardOff, bool noStreetSeats, bool street) {
    return npcs::SeatWaits(hold, riding, guardOff, noStreetSeats, street);
  }
  static bool FollowsSeat(bool ready, bool dead, bool down, bool seen) {
    return npcs::FollowsSeat(ready, dead, down, seen);
  }
  static float BodySettle(float bodyAt, float now) { return npcs::BodySettle(bodyAt, now); }
  static float SeatGate(bool streetCar, float shownFor, float gateAt, float now) {
    return npcs::SeatGate(streetCar, shownFor, gateAt, now);
  }
  static bool SeatsFirst(float metres, float best) { return npcs::SeatsFirst(metres, best); }
  static bool SeatSaidAgain(bool sameSlot, std::uint32_t sent, std::uint32_t current) {
    return npcs::SeatSaidAgain(sameSlot, sent, current);
  }
  static float SeatEvery() { return npcs::kSeatEvery; }

  // The consistency checks.
  static bool Jumped(float checkedAt, float now, bool rebuilt, bool placed, float moved,
                     float clockAt, float clock) {
    return npcs::Jumped(checkedAt, now, rebuilt, placed, moved, clockAt, clock);
  }
  static bool Streamed(float jumpedAt, float now) { return npcs::Streamed(jumpedAt, now); }
  static TandemNpcSince Orphan(bool dead, bool down, bool shared, float since, float now) {
    return Of(npcs::Orphan(dead, down, shared, since, now));
  }
  static TandemNpcSince DownHere(bool ready, bool dead, bool down, bool limp, std::int32_t here,
                                 bool held, float since, float now) {
    return Of(npcs::DownHere(ready, dead, down, limp, here, held, since, now));
  }
  static bool WoundDue(bool down, bool ragdolling, float waited) {
    return npcs::WoundDue(down, ragdolling, waited);
  }
  static bool RecutDue(std::int32_t told, std::int32_t ours, bool cut, bool recut) {
    return npcs::RecutDue(told, ours, cut, recut);
  }
  static TandemNpcSince BodyGone(bool kept, float seenAt, bool body, float since, float now) {
    return Of(npcs::BodyGone(kept, seenAt, body, since, now));
  }
  static std::int32_t MissingFor(bool lost, bool streamed, bool placed, float distance, float first,
                                 float now) {
    return static_cast<std::int32_t>(
        npcs::MissingFor(lost, streamed, placed, distance, first, now));
  }
  static bool Movable(bool ready, bool dead, bool down, bool seatWaits, bool seated) {
    return npcs::Movable(ready, dead, down, seatWaits, seated);
  }
  static bool OwnBody(bool gameBody, bool placed, bool movable, bool seen) {
    return npcs::OwnBody(gameBody, placed, movable, seen);
  }
  static TandemNpcSince Stray(float off, bool ownerInWorkspot, bool pairedWithOurV, float strayAt,
                              float now) {
    return Of(npcs::Stray(off, ownerInWorkspot, pairedWithOurV, strayAt, now));
  }
  static bool PairedWithOurV(bool ourVInWorkspot, bool copyInWorkspot, bool copySynced) {
    return npcs::PairedWithOurV(ourVInWorkspot, copyInWorkspot, copySynced);
  }
  static bool PutBack(bool seen, float off, float strayAt, float now) {
    return npcs::PutBack(seen, off, strayAt, now);
  }
  static bool ControllerBack(bool wants, bool movable, bool mounted, bool inWorkspot, float backAt,
                             float now) {
    return npcs::ControllerBack(wants, movable, mounted, inWorkspot, backAt, now);
  }
  static bool KeepsController(bool movable, bool mounted, bool inWorkspot) {
    return npcs::KeepsController(movable, mounted, inWorkspot);
  }
  static float SeatCheck() { return npcs::kSeatCheck; }
  static TandemNpcSince SeatLost(bool alive, bool inSeat, std::int32_t tries, float since,
                                 float now) {
    return Of(npcs::SeatLost(alive, inSeat, tries, since, now));
  }
  static std::int32_t ReadHips(bool found, float overRoot) {
    return static_cast<std::int32_t>(npcs::ReadHips(found, overRoot));
  }
  static std::int32_t DrawsRider(std::int32_t hips, bool judged, bool must, float sat) {
    return static_cast<std::int32_t>(
        npcs::DrawsRider(static_cast<npcs::Hips>(hips), judged, must, sat));
  }
  static bool HidesRider(std::int32_t before, std::int32_t now, bool judged, bool must) {
    return npcs::HidesRider(static_cast<npcs::Hips>(before), static_cast<npcs::Hips>(now), judged,
                            must);
  }

  RTTI_IMPL_TYPEINFO(TandemNpcRules);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace tandem::plugin

RTTI_DEFINE_CLASS(tandem::plugin::TandemNpcQuiet, "TandemNpcQuiet", {
  RTTI_PROPERTY(unplacedSince);
  RTTI_PROPERTY(coveredSince);
  RTTI_PROPERTY(assumeTogether);
  RTTI_PROPERTY(wait);
  RTTI_PROPERTY(crowd);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemNpcSince, "TandemNpcSince", {
  RTTI_PROPERTY(since);
  RTTI_PROPERTY(due);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemNpcRules, "TandemNpcRules", {
  RTTI_METHOD(QuietRange);
  RTTI_METHOD(QuietStep);
  RTTI_METHOD(DensityStep);
  RTTI_METHOD(MaxShared);
  RTTI_METHOD(NearRange);
  RTTI_METHOD(NearInterval);
  RTTI_METHOD(LedgerOn);
  RTTI_METHOD(MayBury);
  RTTI_METHOD(Candidate);
  RTTI_METHOD(Unlisted);
  RTTI_METHOD(ShareKind);
  RTTI_METHOD(Shares);
  RTTI_METHOD(CountOf);
  RTTI_METHOD(AdmitNew);
  RTTI_METHOD(AdmitPlaced);
  RTTI_METHOD(TheirPeople);
  RTTI_METHOD(TheirWorld);
  RTTI_METHOD(TakeWaits);
  RTTI_METHOD(HoldsNow);
  RTTI_METHOD(Released);
  RTTI_METHOD(RideOf);
  RTTI_METHOD(Listed);
  RTTI_METHOD(Reborn);
  RTTI_METHOD(WakeDue);
  RTTI_METHOD(SliceTakes);
  RTTI_METHOD(SliceNewPass);
  RTTI_METHOD(RoundTakes);
  RTTI_METHOD(SliceUrgent);
  RTTI_METHOD(IndexIn);
  RTTI_METHOD(ScaleDue);
  RTTI_METHOD(SampleDue);
  RTTI_METHOD(HealthSay);
  RTTI_METHOD(PoiseSay);
  RTTI_METHOD(Kept);
  RTTI_METHOD(CorpseNear);
  RTTI_METHOD(KillerOf);
  RTTI_METHOD(GiveRefused);
  RTTI_METHOD(HandFlags);
  RTTI_METHOD(FightTarget);
  RTTI_METHOD(HostileMask);
  RTTI_METHOD(CarriesEffect);
  RTTI_METHOD(StoryNpc);
  RTTI_METHOD(AdoptRefused);
  RTTI_METHOD(JoinsCrowd);
  RTTI_METHOD(KeepsSeat);
  RTTI_METHOD(RestoreEffect);
  RTTI_METHOD(RestoreFromWhom);
  RTTI_METHOD(RestoreTime);
  RTTI_METHOD(HostileTo);
  RTTI_METHOD(AttitudeMask);
  RTTI_METHOD(AttitudeOf);
  RTTI_METHOD(MirrorAttitude);
  RTTI_METHOD(MirrorApplied);
  RTTI_METHOD(FightGoesOn);
  RTTI_METHOD(AngerFor);
  RTTI_METHOD(AngerHanded);
  RTTI_METHOD(EffectDropped);
  RTTI_METHOD(EffectIsHit);
  RTTI_METHOD(EffectWaits);
  RTTI_METHOD(SpawnFor);
  RTTI_METHOD(OwnerOr);
  RTTI_METHOD(WatchTwin);
  RTTI_METHOD(TwinDue);
  RTTI_METHOD(TwinCandidate);
  RTTI_METHOD(OneTooMany);
  RTTI_METHOD(StandInWaits);
  RTTI_METHOD(StandInHere);
  RTTI_METHOD(Lendable);
  RTTI_METHOD(Lend);
  RTTI_METHOD(ControllerDue);
  RTTI_METHOD(HoldsSlot);
  RTTI_METHOD(SlotDue);
  RTTI_METHOD(SlotIdle);
  RTTI_METHOD(SlotFrom);
  RTTI_METHOD(ShowOutcome);
  RTTI_METHOD(ReattachDue);
  RTTI_METHOD(SeatIdle);
  RTTI_METHOD(Riding);
  RTTI_METHOD(GuardDue);
  RTTI_METHOD(GuardOff);
  RTTI_METHOD(SeatWaits);
  RTTI_METHOD(FollowsSeat);
  RTTI_METHOD(BodySettle);
  RTTI_METHOD(SeatGate);
  RTTI_METHOD(SeatsFirst);
  RTTI_METHOD(SeatSaidAgain);
  RTTI_METHOD(SeatEvery);
  RTTI_METHOD(Jumped);
  RTTI_METHOD(Streamed);
  RTTI_METHOD(Orphan);
  RTTI_METHOD(BodyGone);
  RTTI_METHOD(DownHere);
  RTTI_METHOD(WoundDue);
  RTTI_METHOD(RecutDue);
  RTTI_METHOD(MissingFor);
  RTTI_METHOD(Movable);
  RTTI_METHOD(OwnBody);
  RTTI_METHOD(Stray);
  RTTI_METHOD(PairedWithOurV);
  RTTI_METHOD(PutBack);
  RTTI_METHOD(ControllerBack);
  RTTI_METHOD(KeepsController);
  RTTI_METHOD(SeatCheck);
  RTTI_METHOD(SeatLost);
  RTTI_METHOD(ReadHips);
  RTTI_METHOD(DrawsRider);
  RTTI_METHOD(HidesRider);
});
