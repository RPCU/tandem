#include "tandem/combat.hpp"

#include <algorithm>
#include <cmath>

namespace tandem::combat {
float StrikeLoss(const proto::NpcStrike &strike, float health, float maxHealth, bool immortal) {
  if (health <= 0.f)
    return 0.f;
  if (strike.flags & proto::kStrikeInstantKill)
    return health;
  float loss = std::max(strike.damage, 0.f);
  if (strike.flags & proto::kStrikeLeaveOneHp)
    loss = std::max(health - 1.f, 0.f);
  float floor = std::max(maxHealth, 0.f) * std::clamp(strike.minHealth, 0.f, 100.f) / 100.f;
  if (immortal)
    floor = std::max(floor, std::max(maxHealth, 0.f) * 0.01f);
  if (floor > 0.f && health - loss < floor)
    loss = std::max(health - floor, 0.f);
  return std::min(loss, health);
}

bool StrikeKills(const proto::NpcStrike &strike, float loss, float health, bool immortal,
                 bool defeatFirst) {
  if (immortal || defeatFirst || (strike.flags & proto::kStrikeNonlethal))
    return false;
  return (strike.flags & proto::kStrikeInstantKill) || (loss > 0.f && loss >= health - 0.001f);
}

proto::NpcStrike FromHit(const proto::NpcHit &hit) {
  std::uint16_t flags = 0;
  if (hit.flags & proto::kHitWeakSpot)
    flags |= proto::kStrikeWeakSpot;
  if (hit.flags & proto::kHitCritical)
    flags |= proto::kStrikeCritical;
  if (hit.flags & proto::kHitMelee)
    flags |= proto::kStrikeMelee;
  if (hit.flags & proto::kHitLethal)
    flags |= proto::kStrikeInstantKill;
  return {.player = hit.player,
          .npc = hit.npc,
          .damage = hit.damage,
          .flags = flags,
          .attackType = static_cast<std::uint8_t>((hit.flags & proto::kHitMelee) ? 7 : 10),
          .position = hit.position,
          .direction = hit.direction};
}

std::uint64_t MeleeHoldUs(std::uint64_t proxyDelayUs, std::uint64_t transitUs) {
  if (proxyDelayUs <= transitUs)
    return 0;
  return std::min(proxyDelayUs - transitUs, kMaxMeleeHoldUs);
}

PathFix FollowPath(const proto::Vec3 &copy, const proto::ThrowPath &real) {
  const float dx = copy.x - real.position.x, dy = copy.y - real.position.y,
              dz = copy.z - real.position.z;
  const float off = std::sqrt(dx * dx + dy * dy + dz * dz);
  const float speed =
      std::sqrt(real.velocity.x * real.velocity.x + real.velocity.y * real.velocity.y +
                real.velocity.z * real.velocity.z);
  if (!std::isfinite(off) || !std::isfinite(speed))
    return PathFix::None;
  if (speed < kThrowRestSpeed)
    return off > kThrowRestSlack ? PathFix::Place : PathFix::None;
  return off > kThrowPathSlack ? PathFix::Relaunch : PathFix::None;
}

float Allowance(float prevention, float recordMultiplier) {
  return std::max(prevention, 1.f) * std::max(recordMultiplier, 1.f);
}

std::vector<float> CapForwarded(const std::vector<float> &values, const std::vector<float> &sent,
                                bool standIn, float allowance, float oneShotCap) {
  std::vector<float> out(values);
  float total = 0.f;
  for (std::size_t i = 0; i < out.size(); ++i) {
    const float said = i < sent.size() ? sent[i] : 0.f;
    float most = 0.f;
    if (said > 0.f)
      most = std::max(said * allowance * 1.01f, 1.f);
    out[i] = standIn ? said : std::min(out[i], most);
    total += out[i];
  }
  if (oneShotCap > 0.f && total > oneShotCap) {
    const float share = oneShotCap / total;
    for (auto &value : out)
      value *= share;
  }
  return out;
}

bool PartnerShots::SameAsLast(proto::PlayerId victim, std::uint64_t weapon, float at) {
  auto &last = m_sent[victim];
  const bool same = weapon != 0 && at > 0.f && last.weapon == weapon && last.at == at;
  last = {.weapon = weapon, .at = at};
  return same;
}

std::uint32_t PartnerShots::Arrived(proto::PlayerId from, bool same) {
  auto &last = m_last[from];
  if (!same || last == 0) {
    if (++m_shots == 0)
      ++m_shots;
    last = m_shots;
  }
  return last;
}

float PartnerShots::Lands(std::uint32_t shot, float damage, float cap, bool whole) {
  if (!(cap > 0.f) || !(damage > 0.f))
    return damage;
  const float most = whole ? std::max(cap, damage) : cap;
  if (shot == 0)
    return std::min(damage, most);
  auto &taken = m_taken[shot % m_taken.size()];
  if (taken.shot != shot)
    taken = {.shot = shot};
  const float lands = std::min(damage, std::max(most - taken.damage, 0.f));
  taken.damage += lands;
  return lands;
}

void PartnerShots::Left(std::uint32_t shot, proto::PlayerId from, Leaves kind, float lands,
                        float now) {
  if (shot == 0 || kind == Leaves::None)
    return;
  auto &left = m_left[{from, kind}];
  left.at = now;
  if (left.taken.shot != shot) {
    // (Its earlier pellets too, one that left nothing among them.)
    const auto &taken = m_taken[shot % m_taken.size()];
    left.taken = {.shot = shot, .damage = taken.shot == shot ? taken.damage : lands};
  } else {
    left.taken.damage += lands;
  }
}

float PartnerShots::Ticks(proto::PlayerId from, Leaves kind, float damage, float cap, float now) {
  if (!(cap > 0.f) || !(damage > 0.f))
    return damage;
  const auto left = m_left.find({from, kind});
  if (left != m_left.end()) {
    // (Below 0: another world's time.)
    if (const float quiet = now - left->second.at; quiet >= 0.f && quiet <= kQuiet) {
      auto &taken = left->second.taken;
      const float lands = std::min(damage, std::max(cap - taken.damage, 0.f));
      taken.damage += lands;
      left->second.at = now;
      return lands;
    }
    m_left.erase(left);
  }
  return std::min(damage, cap);
}

void PartnerShots::Forget() { m_left.clear(); }

void PartnerShots::Clear() { *this = {}; }

std::vector<float> StartForwarded(const std::vector<float> &values,
                                  const std::vector<float> &sent) {
  float ours = 0.f, theirs = 0.f;
  for (const float value : values)
    ours += value;
  for (const float value : sent)
    theirs += value;
  if (ours > 0.f || !(theirs > 0.f))
    return values;
  std::vector<float> out(std::max(values.size(), sent.size()), 0.f);
  std::copy(sent.begin(), sent.end(), out.begin());
  return out;
}

std::int32_t PickSpot(std::int32_t index, const std::vector<bool> &matches,
                      const std::vector<bool> &dead) {
  const auto n = static_cast<std::int32_t>(matches.size());
  if (index >= 0 && index < n && matches[static_cast<std::size_t>(index)])
    return index;
  for (std::int32_t i = 0; i < n; ++i) {
    const auto at = static_cast<std::size_t>(i);
    if (matches[at] && !(at < dead.size() && dead[at]))
      return i;
  }
  return -1;
}

ShotAim AimOf(bool named, bool combatTarget, bool point, float distance) {
  if (named)
    return ShotAim::Named;
  if (!combatTarget || !point || !(distance >= 0.f) || distance > kShotAtReach)
    return ShotAim::Nobody;
  return ShotAim::CombatTarget;
}

OwnBlow LastBlowOf(float damage, float health, bool nonlethal, bool defeatMechanic) {
  if (!(damage > 0.f) || damage < health - 0.01f)
    return OwnBlow::NotLast;
  return nonlethal && defeatMechanic ? OwnBlow::KnockOut : OwnBlow::Kill;
}

HuntWord HuntWordOf(const Hunt &hunt) {
  if (hunt.found)
    return hunt.countLost && !hunt.held ? HuntWord::In : HuntWord::Keep;
  // (A bad time: no word.)
  if (!hunt.held || hunt.others ||
      !(hunt.quietFor >= (hunt.countLost ? kHuntQuietLost : kHuntQuiet)))
    return HuntWord::Keep;
  return hunt.countLost ? HuntWord::Out : HuntWord::Odd;
}

bool PuppetSeen(std::int32_t stealthFlags, bool spectating) {
  return (stealthFlags & 2) == 0 && !spectating;
}

float PuppetSightHeight(std::int32_t stealthFlags, float chest, float crouch) {
  if ((stealthFlags & 4) != 0)
    return crouch > 0.f ? crouch : kPuppetSightCrouch;
  return chest > 0.f ? chest : kPuppetSightChest;
}

float PuppetSightTick(bool alive, bool hostileToPuppet, float puppetMetres, float ourVMetres) {
  if (!alive || (!hostileToPuppet && !(puppetMetres <= kPuppetSightRange)))
    return 0.f;
  const float from = ourVMetres >= 0.f ? std::min(ourVMetres, 100000.f) : 0.f;
  return std::ceil((from + kPuppetSightStep) / kPuppetSightStep) * kPuppetSightStep;
}

float PuppetLookGap(float cooldown) {
  return cooldown > kPuppetLookGap ? cooldown : kPuppetLookGap;
}

namespace {
bool Recent(float since, float last, float now, float cooldown) {
  return since >= 0.f && since <= last && last <= now && now - last <= PuppetLookGap(cooldown);
}
} // namespace

float PuppetSeenSince(bool seen, float since, float last, float now, float cooldown) {
  if (Recent(since, last, now, cooldown))
    return since;
  return seen ? now : -1.f;
}

float PuppetLineOfSight(bool engineRead, float engineValue, bool seen, float since, float last,
                        float now, float cooldown, float minimum, float rate) {
  float value = engineRead && engineValue > 0.f ? engineValue : 0.f;
  if (seen && Recent(since, last, now, cooldown)) {
    const float start = minimum > 0.f ? -minimum : 0.f;
    const float standIn = start + (rate > 0.f ? rate : 1.f) * (now - since);
    value = std::max(value, standIn);
  }
  return value > 0.f ? value : 0.f;
}

bool KeepsProxyHit(bool onOurV, bool ourVGrabbed) { return onOurV && ourVGrabbed; }

bool InPairedGrab(bool grabTag, bool grabAttack, bool heldByItsGrab) {
  return grabTag || grabAttack || heldByItsGrab;
}

bool OnlyTargetsGameLands(std::string_view effectName, std::string_view effectTag) {
  if (effectName != "melee")
    return false;
  for (const std::string_view tag :
       {"grab", "cerberus_grab_01", "cerberus_grab_back", "kurt_takedown_01", "kurt_takedown_02",
        "kurt_takedown_far_02"})
    if (effectTag == tag)
      return true;
  return false;
}

bool RefusesProxyGrab(bool proxy, bool grab, bool handed) { return proxy && grab && !handed; }

GrabStep OwnersGrab(bool ownerDecides, bool landed, float age) {
  if (!ownerDecides || landed)
    return GrabStep::Send;
  return age < kOwnersGrabWindow ? GrabStep::Hold : GrabStep::Drop;
}

bool OwnerDecidesGrab(bool ownerGrabOn, bool puppetHasCapsule, std::int32_t missesInARow) {
  return ownerGrabOn && puppetHasCapsule && missesInARow < kGrabMissesToFallBack;
}

PairHit OwnersPairHit(bool grab, bool heldByOurPair) {
  if (grab)
    return PairHit::Grab;
  return heldByOurPair ? PairHit::Blow : PairHit::None;
}

bool KeepsPairBlow(bool onOurV, bool ourVGrabbed, bool grabAttack, bool ownerDecided) {
  return KeepsProxyHit(onOurV, ourVGrabbed) && (grabAttack || !ownerDecided);
}

std::vector<float> PairBlow(const std::vector<float> &values, float health, bool heldHere,
                            bool ownersPair) {
  std::vector<float> out(values);
  if (!heldHere) {
    if (ownersPair)
      std::fill(out.begin(), out.end(), 0.f);
    return out;
  }
  float total = 0.f;
  for (const float value : out)
    total += value;
  const float most = std::max(health, 0.f);
  if (total > most) {
    const float share = total > 0.f ? most / total : 0.f;
    for (auto &value : out)
      value *= share;
  }
  return out;
}

bool LeavesPair(float age, bool up, bool ownerDecided, bool ownerInWorkspot) {
  if (!up || age > kPairMax)
    return true;
  return ownerDecided && age > kPairGrace && !ownerInWorkspot;
}

PairEnd OwnersPairEnd(float age, bool npcInWorkspot, bool victimUp, bool victimWasInHalf,
                      bool victimInHalf) {
  if (!npcInWorkspot && age > kPairGrace)
    return PairEnd::NpcOut;
  if (!victimUp)
    return PairEnd::VictimDown;
  if (age > kPairMax)
    return PairEnd::TooLong;
  if (victimWasInHalf && !victimInHalf && age > kPairGrace)
    return PairEnd::VictimLeft;
  if (!victimWasInHalf && age > kPairJoin)
    return PairEnd::NeverJoined;
  return PairEnd::Holds;
}

bool RunsProxyHitStage(ProxyHitStage stage, bool onOurV, bool ourVGrabbed, bool defended) {
  if (KeepsProxyHit(onOurV, ourVGrabbed))
    return true;
  switch (stage) {
  case ProxyHitStage::Reaction:
    return !onOurV || defended;
  case ProxyHitStage::Damage:
  case ProxyHitStage::Effects:
    return false;
  }
  return false;
}

CarShot NpcShotOnCar(std::uint32_t npcOwner, std::uint32_t carOwner, std::uint32_t you,
                     bool handedToUs, bool handedAway) {
  if (you == 0 || carOwner == 0 || npcOwner == 0)
    return CarShot::None;
  if (!handedToUs && (npcOwner != you || handedAway))
    return CarShot::None;
  if (carOwner == you)
    return CarShot::Deal;
  return carOwner == npcOwner ? CarShot::None : CarShot::Tell;
}

bool WornForReal(bool known, std::int32_t stats, std::int32_t statPools, std::int32_t items,
                 std::int32_t otherEffectors, bool aiData) {
  return known && stats == 0 && statPools == 0 && items == 0 && otherEffectors == 0 && !aiData;
}
ProxyHitReport ReportOf(Striker striker, bool friendly, bool friendlyFire, float damage,
                        bool instantKill, bool everyCopy) {
  if ((!(damage > 0.f) && !instantKill) || everyCopy)
    return ProxyHitReport::None;
  const bool spared = friendly && !friendlyFire;
  switch (striker) {
  case Striker::OurV:
    return ProxyHitReport::OurV;
  case Striker::OurNpc:
    return spared ? ProxyHitReport::None : ProxyHitReport::OurNpc;
  case Striker::OurDevice:
    return spared ? ProxyHitReport::None : ProxyHitReport::OurDevice;
  case Striker::OurVehicle:
    return spared ? ProxyHitReport::None : ProxyHitReport::OurVehicle;
  case Striker::Other:
    break;
  }
  return ProxyHitReport::None;
}

ProxyHitReport ForwardsEffectOf(Striker striker, bool everyCopy) {
  switch (striker) {
  case Striker::OurV:
    return ProxyHitReport::OurV;
  case Striker::OurNpc:
    return ProxyHitReport::OurNpc;
  case Striker::OurDevice:
    return everyCopy ? ProxyHitReport::None : ProxyHitReport::OurDevice;
  case Striker::OurVehicle:
    return ProxyHitReport::OurVehicle;
  case Striker::Other:
    break;
  }
  return ProxyHitReport::None;
}

bool PutsStrikersEffect(std::uint16_t by, bool body, bool damageOverTime) {
  const bool npcOnly =
      (by & proto::kStrikeByNpc) && !(by & (proto::kStrikeByDevice | proto::kStrikeByVehicle));
  return body || !npcOnly || !damageOverTime;
}

Striker StrikerOf(const HitFacts &hit) {
  if (hit.vehicleCollision)
    return hit.byOurV ? Striker::OurV : hit.vehicleOurs ? Striker::OurVehicle : Striker::Other;
  if (hit.device)
    return hit.byOurV ? Striker::OurV : hit.byRemoteV ? Striker::Other : Striker::OurDevice;
  if (!hit.instigator)
    return Striker::Other;
  if (hit.byOurV)
    return Striker::OurV;
  return hit.byOurNpc ? Striker::OurNpc : Striker::Other;
}

std::uint16_t StrikerBy(ProxyHitReport report, bool driver) {
  switch (report) {
  case ProxyHitReport::OurNpc:
    return proto::kStrikeByNpc;
  case ProxyHitReport::OurDevice:
    return proto::kStrikeByDevice;
  case ProxyHitReport::OurVehicle:
    return static_cast<std::uint16_t>(proto::kStrikeByVehicle | (driver ? proto::kStrikeByNpc : 0));
  case ProxyHitReport::None:
  case ProxyHitReport::OurV:
    break;
  }
  return 0;
}

bool StrikerFits(std::uint16_t by, proto::NpcId attacker, std::uint64_t source, proto::NpcId npc) {
  if (by & ~proto::kStrikeBy)
    return false;
  const bool byNpc = by & proto::kStrikeByNpc, device = by & proto::kStrikeByDevice,
             vehicle = by & proto::kStrikeByVehicle;
  if (device && (vehicle || byNpc || attacker != 0))
    return false;
  if (attacker != 0 && (!byNpc || attacker == npc))
    return false;
  if (source != 0 && !device && !vehicle)
    return false;
  return !vehicle || source <= 0xFFFF'FFFFULL;
}

bool Special(const proto::NpcStrike &strike) {
  return (strike.flags & (proto::kStrikeInstantKill | proto::kStrikeKillingBlow |
                          proto::kStrikeLeaveOneHp | proto::kStrikeForceDismember)) != 0;
}

proto::NpcStrike Merged(const proto::NpcStrike &earlier, const proto::NpcStrike &later) {
  auto out = later;
  out.damage = std::max(earlier.damage, 0.f) + std::max(later.damage, 0.f);
  out.poise = std::max(earlier.poise, 0.f) + std::max(later.poise, 0.f);
  out.minHealth = std::min(earlier.minHealth, later.minHealth);
  out.flags = static_cast<std::uint16_t>(earlier.flags | later.flags);
  return out;
}

std::vector<proto::NpcStrike> NpcStrikeMerger::Offer(const proto::NpcStrike &strike,
                                                     std::uint64_t nowUs) {
  if (!(strike.flags & proto::kStrikeBy))
    return {strike};
  const std::tuple key{static_cast<std::uint16_t>(strike.flags & proto::kStrikeBy), strike.attacker,
                       strike.source, strike.npc};
  auto it = m_pairs.find(key);
  if (it == m_pairs.end()) {
    if (m_pairs.size() >= kNpcStrikePairs)
      return {strike};
    m_pairs[key] = {.openUs = nowUs};
    return {strike};
  }
  auto &pair = it->second;
  std::vector<proto::NpcStrike> out;
  if (nowUs - pair.openUs >= kNpcStrikeWindowUs) {
    // Its window is over (Due was not asked since): this one goes, with what
    // waited, and opens the next.
    const bool apart = pair.held && ((pair.strike.flags & proto::kStrikeNonlethal) !=
                                     (strike.flags & proto::kStrikeNonlethal));
    if (apart)
      out.push_back(pair.strike);
    out.push_back(pair.held && !apart ? Merged(pair.strike, strike) : strike);
    pair = {.openUs = nowUs};
    return out;
  }
  const bool nonlethal = strike.flags & proto::kStrikeNonlethal;
  if (pair.held && ((pair.strike.flags & proto::kStrikeNonlethal) != 0) != nonlethal) {
    out.push_back(pair.strike);
    pair.held = false;
  }
  if (Special(strike)) {
    out.push_back(pair.held ? Merged(pair.strike, strike) : strike);
    pair.held = false;
    return out;
  }
  pair.strike = pair.held ? Merged(pair.strike, strike) : strike;
  pair.held = true;
  return out;
}

std::vector<proto::NpcStrike> NpcStrikeMerger::Due(std::uint64_t nowUs) {
  std::vector<proto::NpcStrike> out;
  for (auto it = m_pairs.begin(); it != m_pairs.end();) {
    auto &pair = it->second;
    if (nowUs - pair.openUs < kNpcStrikeWindowUs) {
      ++it;
      continue;
    }
    if (!pair.held) {
      it = m_pairs.erase(it);
      continue;
    }
    out.push_back(pair.strike);
    pair = {.openUs = nowUs};
    ++it;
  }
  return out;
}

std::size_t NpcStrikeMerger::Held() const {
  return static_cast<std::size_t>(
      std::ranges::count_if(m_pairs, [](const auto &entry) { return entry.second.held; }));
}

float PartShare(bool boss) { return boss ? kPartBossShare : kPartShare; }

TookPart TookPartIn(const Fallen &fallen) {
  const auto within = [](float ago, float most) { return ago >= 0.f && ago <= most; };
  if (!fallen.byPlayer || fallen.paid || fallen.elsewhere || !within(fallen.metres, kPartReach))
    return TookPart::None;
  if (fallen.share >= PartShare(fallen.boss) && within(fallen.hurtAgo, kPartHurtFor))
    return TookPart::Damage;
  if (within(fallen.effectAgo, kPartEffectFor))
    return TookPart::Effect;
  if (fallen.sameCar)
    return TookPart::Car;
  if (!fallen.fighter || fallen.metres > kPartBesideReach)
    return TookPart::None;
  if (within(fallen.helpAgo, kPartHelpFor) && within(fallen.foughtAgo, kPartFoughtHelping))
    return TookPart::Beside;
  if (within(fallen.foughtAgo, kPartFoughtFor) && within(fallen.deedAgo, kPartDeedFor) &&
      within(fallen.deedMetres, kPartDeedReach))
    return TookPart::Beside;
  return TookPart::None;
}
} // namespace tandem::combat
