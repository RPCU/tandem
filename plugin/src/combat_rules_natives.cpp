// Combat's rules (tandem/combat.hpp; docs/architecture/combat.md):
// `TandemCombatRules` static functions, declared on the script side in
// scripts/tandem/CombatNatives.reds: keep the two in sync
// (tools/check-natives.py reads every pair). Pure: they only convert and
// call core, any thread may call them.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "tandem/combat.hpp"
#include "tandem/scaling.hpp"

#include <RedLib.hpp>

#include <cstdint>
#include <vector>

namespace tandem::plugin {
namespace {
combat::Striker StrikerNamed(std::int32_t striker) {
  return striker >= 1 && striker <= 4 ? static_cast<combat::Striker>(striker)
                                      : combat::Striker::Other;
}
} // namespace

struct TandemCombatRules : Red::IScriptable {
  // A hit another game computed, on our V (combat::Allowance, CapForwarded).
  static float Allowance(float prevention, float recordMultiplier) {
    return combat::Allowance(prevention, recordMultiplier);
  }
  static Red::DynArray<float> CapForwarded(Red::DynArray<float> values, Red::DynArray<float> sent,
                                           bool standIn, float allowance, float oneShotCap) {
    const std::vector<float> v(values.begin(), values.end());
    const std::vector<float> s(sent.begin(), sent.end());
    Red::DynArray<float> out;
    for (const float value : combat::CapForwarded(v, s, standIn, allowance, oneShotCap))
      out.EmplaceBack(value);
    return out;
  }
  // The damage a forwarded hit on our V starts with (combat::StartForwarded).
  static Red::DynArray<float> StartForwarded(Red::DynArray<float> values,
                                             Red::DynArray<float> sent) {
    const std::vector<float> v(values.begin(), values.end());
    const std::vector<float> s(sent.begin(), sent.end());
    Red::DynArray<float> out;
    for (const float value : combat::StartForwarded(v, s))
      out.EmplaceBack(value);
    return out;
  }
  // Another V's fire on a weak spot of our NPC (combat::PickSpot).
  static std::int32_t PickSpot(std::int32_t index, Red::DynArray<bool> matches,
                               Red::DynArray<bool> dead) {
    return combat::PickSpot(index, std::vector<bool>(matches.begin(), matches.end()),
                            std::vector<bool>(dead.begin(), dead.end()));
  }
  // Whom one of our NPC's shots is at (combat::AimOf): 0 nobody, 1 the
  // target it names, 2 its combat target.
  static std::int32_t ShotAim(bool named, bool combatTarget, bool point, float distance) {
    return static_cast<std::int32_t>(combat::AimOf(named, combatTarget, point, distance));
  }
  // Our hit on a proxy (combat::LastBlowOf): 0 not its last, 1 a kill, 2 a
  // knock-out.
  static std::int32_t LastBlow(float damage, float health, bool nonlethal, bool defeatMechanic) {
    return static_cast<std::int32_t>(combat::LastBlowOf(damage, health, nonlethal, defeatMechanic));
  }
  // Our V's combat, asked of who hunts it (combat::HuntWordOf): 0 as it is,
  // 1 in, 2 out, 3 as it is and odd.
  static std::int32_t HuntWord(bool held, bool others, bool found, bool countLost, float quietFor) {
    return static_cast<std::int32_t>(combat::HuntWordOf({.held = held,
                                                         .others = others,
                                                         .found = found,
                                                         .countLost = countLost,
                                                         .quietFor = quietFor}));
  }
  // Whether our NPCs see a remote V's puppet (combat::PuppetSeen).
  static bool PuppetSeen(std::int32_t stealthFlags, bool spectating) {
    return combat::PuppetSeen(stealthFlags, spectating);
  }
  // How high over its feet our NPCs look at a remote V's puppet
  // (combat::PuppetSightHeight).
  static float PuppetSightHeight(std::int32_t stealthFlags, float chest, float crouch) {
    return combat::PuppetSightHeight(stealthFlags, chest, crouch);
  }
  // How far from our V our NPC's senses trace every target (combat::PuppetSightTick).
  static float PuppetSightTick(bool alive, bool hostileToPuppet, float puppetMetres,
                               float ourVMetres) {
    return combat::PuppetSightTick(alive, hostileToPuppet, puppetMetres, ourVMetres);
  }
  // Since when our NPC has seen a remote V's puppet (combat::PuppetSeenSince),
  // and the line of sight its shot at it reads (combat::PuppetLineOfSight).
  static float PuppetSeenSince(bool seen, float since, float last, float now, float cooldown) {
    return combat::PuppetSeenSince(seen, since, last, now, cooldown);
  }
  static float PuppetLineOfSight(bool engineRead, float engineValue, bool seen, float since,
                                 float last, float now, float cooldown, float minimum, float rate) {
    return combat::PuppetLineOfSight(engineRead, engineValue, seen, since, last, now, cooldown,
                                     minimum, rate);
  }
  // A proxy's own hit on our V kept: a paired grab's blow (combat::KeepsProxyHit).
  static bool KeepsProxyHit(bool onOurV, bool ourVGrabbed) {
    return combat::KeepsProxyHit(onOurV, ourVGrabbed);
  }
  // Our V in a proxy's paired grab for one of its hits (combat::InPairedGrab).
  static bool InPairedGrab(bool grabTag, bool grabAttack, bool heldByItsGrab) {
    return combat::InPairedGrab(grabTag, grabAttack, heldByItsGrab);
  }
  // An attack of ours that only its target's game lands (a grab whose sweep
  // finds a player alone): its record's effect name and tag
  // (combat::OnlyTargetsGameLands).
  static bool OnlyTargetsGameLands(Red::CName effectName, Red::CName effectTag) {
    const char *name = effectName.ToString();
    const char *tag = effectTag.ToString();
    return combat::OnlyTargetsGameLands(name ? name : "", tag ? tag : "");
  }
  // Guest: a proxy's own grab refused, made only when its owner handed it
  // (combat::RefusesProxyGrab).
  static bool RefusesProxyGrab(bool proxy, bool grab, bool handed) {
    return combat::RefusesProxyGrab(proxy, grab, handed);
  }
  // The NPC's owner: a boss's grab at a puppet, each tick (combat::OwnersGrab):
  // 0 hand it to that V's game, 1 hold, 2 drop (it missed here).
  static std::int32_t OwnersGrab(bool ownerDecides, bool landed, float age) {
    return static_cast<std::int32_t>(combat::OwnersGrab(ownerDecides, landed, age));
  }
  // Whether our sweep decides a boss's grab at a puppet (combat::OwnerDecidesGrab).
  static bool OwnerDecidesGrab(bool ownerGrabOn, bool puppetHasCapsule, std::int32_t missesInARow) {
    return combat::OwnerDecidesGrab(ownerGrabOn, puppetHasCapsule, missesInARow);
  }
  // The owner: a hit on a remote V's puppet as a boss's pair sees it
  // (combat::OwnersPairHit): 0 not the pair's, 1 the grab, 2 a blow of ours.
  static std::int32_t OwnersPairHit(bool grab, bool heldByOurPair) {
    return static_cast<std::int32_t>(combat::OwnersPairHit(grab, heldByOurPair));
  }
  // A proxy's own hit on our V kept: its paired grab's, a blow only of one
  // handed to us (combat::KeepsPairBlow).
  static bool KeepsPairBlow(bool onOurV, bool ourVGrabbed, bool grabAttack, bool ownerDecided) {
    return combat::KeepsPairBlow(onOurV, ourVGrabbed, grabAttack, ownerDecided);
  }
  // A pair's blow its owner sent, on our V (combat::PairBlow).
  static Red::DynArray<float> PairBlow(Red::DynArray<float> values, float health, bool heldHere,
                                       bool ownersPair) {
    const std::vector<float> v(values.begin(), values.end());
    Red::DynArray<float> out;
    for (const float value : combat::PairBlow(v, health, heldHere, ownersPair))
      out.EmplaceBack(value);
    return out;
  }
  // Our V out of a boss's pair now (combat::LeavesPair).
  static bool LeavesPair(float age, bool up, bool ownerDecided, bool ownerInWorkspot) {
    return combat::LeavesPair(age, up, ownerDecided, ownerInWorkspot);
  }
  // Owner: how our NPC's half of a pair with a puppet ends now
  // (combat::OwnersPairEnd, as its PairEnd).
  static std::int32_t OwnersPairEnd(float age, bool npcInWorkspot, bool victimUp,
                                    bool victimWasInHalf, bool victimInHalf) {
    return static_cast<std::int32_t>(
        combat::OwnersPairEnd(age, npcInWorkspot, victimUp, victimWasInHalf, victimInHalf));
  }
  // A stage of a proxy's own hit run here (combat::RunsProxyHitStage): 0
  // damage, 1 hit reaction, 2 status effects and returned damage.
  static bool RunsProxyHitStage(std::int32_t stage, bool onOurV, bool ourVGrabbed, bool defended) {
    return combat::RunsProxyHitStage(static_cast<combat::ProxyHitStage>(stage), onOurV, ourVGrabbed,
                                     defended);
  }
  // An NPC's shot that struck a player's car (combat::NpcShotOnCar).
  static std::int32_t NpcShotOnCar(std::uint32_t npcOwner, std::uint32_t carOwner,
                                   std::uint32_t you, bool handedToUs, bool handedAway) {
    return static_cast<std::int32_t>(
        combat::NpcShotOnCar(npcOwner, carOwner, you, handedToUs, handedAway));
  }
  // What a hit on a proxy sends its owner (combat::ReportOf), and a status
  // effect on it (combat::ForwardsEffectOf); striker as combat::Striker.
  static std::int32_t ReportOf(std::int32_t striker, bool friendly, bool friendlyFire, float damage,
                               bool instantKill, bool everyCopy) {
    return static_cast<std::int32_t>(combat::ReportOf(StrikerNamed(striker), friendly, friendlyFire,
                                                      damage, instantKill, everyCopy));
  }
  static std::int32_t ForwardsEffectOf(std::int32_t striker, bool everyCopy) {
    return static_cast<std::int32_t>(combat::ForwardsEffectOf(StrikerNamed(striker), everyCopy));
  }
  // Who struck (combat::StrikerOf), and the kStrikeBy bits naming a
  // reported striker (combat::StrikerBy).
  static std::int32_t StrikerOf(bool instigator, bool byOurV, bool byRemoteV, bool byOurNpc,
                                bool vehicleCollision, bool vehicleOurs, bool device) {
    return static_cast<std::int32_t>(combat::StrikerOf({.instigator = instigator,
                                                        .byOurV = byOurV,
                                                        .byRemoteV = byRemoteV,
                                                        .byOurNpc = byOurNpc,
                                                        .vehicleCollision = vehicleCollision,
                                                        .vehicleOurs = vehicleOurs,
                                                        .device = device}));
  }
  static std::int32_t StrikerBy(std::int32_t report, bool driver) {
    const auto answer = report >= 1 && report <= 4 ? static_cast<combat::ProxyHitReport>(report)
                                                   : combat::ProxyHitReport::None;
    return combat::StrikerBy(answer, driver);
  }
  // A status effect another game's striker put on our NPC's proxy, put on
  // our NPC (combat::PutsStrikersEffect).
  static bool PutsStrikersEffect(std::int32_t by, bool body, bool damageOverTime) {
    return combat::PutsStrikersEffect(static_cast<std::uint16_t>(by), body, damageOverTime);
  }
  // A remote V's status effect worn for real by its puppet: a mark
  // (combat::WornForReal).
  static bool WornForReal(bool known, std::int32_t stats, std::int32_t statPools,
                          std::int32_t items, std::int32_t otherEffectors, bool aiData) {
    return combat::WornForReal(known, stats, statPools, items, otherEffectors, aiData);
  }

  // Our V's part in an enemy a player brought down (combat::TookPartIn: 0
  // none, 1 damage, 2 an effect, 3 the same car, 4 beside; seconds ago, < 0
  // never).
  static std::int32_t TookPart(bool byPlayer, bool paid, bool elsewhere, float metres, bool boss,
                               bool fighter, float share, float hurtAgo, float effectAgo,
                               bool sameCar, float foughtAgo, float deedAgo, float deedMetres,
                               float helpAgo) {
    return static_cast<std::int32_t>(combat::TookPartIn({.byPlayer = byPlayer,
                                                         .paid = paid,
                                                         .elsewhere = elsewhere,
                                                         .metres = metres,
                                                         .boss = boss,
                                                         .fighter = fighter,
                                                         .share = share,
                                                         .hurtAgo = hurtAgo,
                                                         .effectAgo = effectAgo,
                                                         .sameCar = sameCar,
                                                         .foughtAgo = foughtAgo,
                                                         .deedAgo = deedAgo,
                                                         .deedMetres = deedMetres,
                                                         .helpAgo = helpAgo}));
  }
  static float PartShare(bool boss) { return combat::PartShare(boss); }

  // Whether a hit on our V is an enemy's (scaling::IsEnemyHit).
  static bool IsEnemyHit(std::int32_t by, bool hostile, bool scripted) {
    return scaling::IsEnemyHit(static_cast<scaling::Attacker>(by), hostile, scripted);
  }
  static float EnemyHitTimes(float times, float damage, bool weapon, float oneShot) {
    return scaling::EnemyHitTimes(times, damage, weapon, oneShot);
  }

  RTTI_IMPL_TYPEINFO(TandemCombatRules);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace tandem::plugin

RTTI_DEFINE_CLASS(tandem::plugin::TandemCombatRules, "TandemCombatRules", {
  RTTI_METHOD(IsEnemyHit);
  RTTI_METHOD(EnemyHitTimes);
  RTTI_METHOD(Allowance);
  RTTI_METHOD(CapForwarded);
  RTTI_METHOD(StartForwarded);
  RTTI_METHOD(PickSpot);
  RTTI_METHOD(ShotAim);
  RTTI_METHOD(LastBlow);
  RTTI_METHOD(HuntWord);
  RTTI_METHOD(PuppetSeen);
  RTTI_METHOD(PuppetSightHeight);
  RTTI_METHOD(PuppetSightTick);
  RTTI_METHOD(PuppetSeenSince);
  RTTI_METHOD(PuppetLineOfSight);
  RTTI_METHOD(KeepsProxyHit);
  RTTI_METHOD(InPairedGrab);
  RTTI_METHOD(OnlyTargetsGameLands);
  RTTI_METHOD(RefusesProxyGrab);
  RTTI_METHOD(OwnersGrab);
  RTTI_METHOD(OwnerDecidesGrab);
  RTTI_METHOD(OwnersPairHit);
  RTTI_METHOD(KeepsPairBlow);
  RTTI_METHOD(PairBlow);
  RTTI_METHOD(LeavesPair);
  RTTI_METHOD(OwnersPairEnd);
  RTTI_METHOD(RunsProxyHitStage);
  RTTI_METHOD(NpcShotOnCar);
  RTTI_METHOD(ReportOf);
  RTTI_METHOD(ForwardsEffectOf);
  RTTI_METHOD(StrikerOf);
  RTTI_METHOD(StrikerBy);
  RTTI_METHOD(PutsStrikersEffect);
  RTTI_METHOD(WornForReal);
  RTTI_METHOD(TookPart);
  RTTI_METHOD(PartShare);
});
