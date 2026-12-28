#pragma once

// Hit outcomes' queues between the net thread and the game thread
// (scripts/tandem/Outcomes.reds through plugin/src/combat_natives.cpp). Kept
// apart from Runtime, like the story: its own messages (proto::IsCombat).

#include "tandem/bosses.hpp"
#include "tandem/combat.hpp"
#include "tandem/protocol.hpp"
#include "tandem/vendors.hpp"

#include <atomic>
#include <cstdint>
#include <map>
#include <mutex>
#include <string>
#include <vector>

namespace tandem::plugin {
class Combat {
public:
  static Combat &Get();

  // Net thread: what the session says (NpcStrike from a guest, which a
  // guest's older NpcHit also becomes; NpcWound, NpcPoise, Difficulty,
  // Rules from the host; AreaHit on our V; the others' Throw and ThrowEnd;
  // a guest's Defended), and what we have to say.
  void PushInbound(proto::Message message);
  std::vector<proto::Message> TakeOutbound();
  // Net thread: the session's rules as the endpoint knows them now.
  void SetRules(proto::Rules rules) { m_rules.store(Packed(rules), std::memory_order_relaxed); }

  // Game thread. A throw that waited longer than combat::kThrowStaleUs (a
  // stall, a loading screen) is dropped here: its copy would fly late.
  std::vector<proto::Message> TakeInbound();
  void Send(proto::Message message);
  // Any thread (combat::PartnerShots): our V's hit on another V, at `at` of
  // the game's time, marked when it is of the same shot as the last; the
  // number of the shot a hit of `from` that arrived is of; what of a
  // partner's hit on our V lands.
  void SendPartnerHit(proto::AreaHit hit, float at);
  std::uint32_t PartnerShot(proto::PlayerId from, bool same);
  float PartnerLands(std::uint32_t shot, float damage, float cap, bool whole);
  void PartnerLeft(std::uint32_t shot, proto::PlayerId from, combat::PartnerShots::Leaves kind,
                   float lands, float now);
  float PartnerTicks(proto::PlayerId from, combat::PartnerShots::Leaves kind, float damage,
                     float cap, float now);
  void PartnerForget();
  proto::Rules Rules() const {
    const auto rules = m_rules.load(std::memory_order_relaxed);
    return {.flags = static_cast<std::uint8_t>(rules & 0xFF),
            .enemyHealth = static_cast<std::uint8_t>((rules >> 8) & 0xFF),
            .levelGap = static_cast<std::uint8_t>((rules >> 16) & 0xFF),
            .detection = static_cast<std::uint8_t>((rules >> 24) & 0xFF),
            .enemyDamage = static_cast<std::uint16_t>((rules >> 32) & 0xFFFF)};
  }
  // Throws dropped as stale since the start.
  std::uint32_t StaleThrows() const { return m_staleThrows.load(std::memory_order_relaxed); }
  // Who may drive each player's cars (proto::CarLend, as the session said
  // it; Crew for a player that said nothing). Game thread: noted as the
  // scripts take the session's word.
  void NoteLend(const proto::CarLend &lend);
  proto::Lend LendOf(proto::PlayerId player);
  // The custom paint of each player's car (proto::CarPaint; stock for a
  // player that said nothing), noted the same way, and how many times that
  // player's has changed here (the scripts apply a paint once).
  struct Paint {
    proto::CarPaint paint;
    std::uint32_t changes{};
  };
  void NotePaint(const proto::CarPaint &paint);
  Paint PaintOf(proto::PlayerId player);
  // Each player's summoned car out in the world (proto::OwnCar; none for a
  // player that said nothing), noted the same way, with its changes.
  struct OwnCarSaid {
    proto::OwnCar car;
    std::uint32_t changes{};
  };
  void NoteOwnCar(const proto::OwnCar &car);
  OwnCarSaid OwnCarOf(proto::PlayerId player);
  // The session's vendors (proto::NpcVendor, tandem/vendors.hpp), noted the
  // same way: each shared NPC's placed entity, the vendors that died.
  void NoteVendor(const proto::NpcVendor &vendor);
  std::uint64_t VendorOf(proto::NpcId npc);
  bool VendorDead(std::uint64_t entity);
  std::vector<std::uint64_t> TakeDeadVendors();
  // The host's save load: no vendor said dead before it is dead now.
  void ForgetDeadVendors();
  // Our scripts begin anew: the dead vendors held are news again (vendors::Book::Retell).
  void RetellDeadVendors();
  void ClearVendors();
  // Each boss's scripted state its owner said (proto::BossState,
  // bosses.md), noted the same way for Bosses.reds; none: an empty one.
  void NoteBoss(const proto::BossState &boss);
  proto::BossState BossOf(proto::NpcId npc);
  void ForgetBoss(proto::NpcId npc);
  // Each shared NPC's attitude to each V its owner said (proto::NpcAttitude,
  // npcs.md "Attitudes"), noted the same way for Attitudes.reds; none:
  // proto::kAttitudesUnknown.
  void NoteAttitude(const proto::NpcAttitude &attitude);
  std::uint16_t AttitudesOf(proto::NpcId npc);
  // Any thread (a boss's component's AI event handler, a behaviour task):
  // what a boss's behaviour did that its proxies must do too, queued for
  // Bosses.reds' tick. An AI event its components heard (entity, CName
  // hash; each event its behaviour sent once, however many of its
  // components heard it: bosses::NewAiEvent); a scripted kill of a target
  // (the NPC's entity, the target's, where it sends it).
  struct BossAiEvent {
    std::uint64_t entity{};
    std::uint64_t name{};
    bool pulse{}; // its behaviour sent it again within bosses::kPulseWithinUs
  };
  struct BossKill {
    std::uint64_t npc{};
    std::uint64_t target{};
    proto::Vec3 position;
  };
  void QueueBossAiEvent(const bosses::AiHeard &heard);
  std::vector<BossAiEvent> TakeBossAiEvents();
  void QueueBossKill(BossKill kill);
  std::vector<BossKill> TakeBossKills();
  // Any thread (the AI's attack sub action, on a job thread): an attack an
  // NPC of ours started at a puppet that only that V's game lands
  // (combat::OnlyTargetsGameLands), queued for Shots.reds' tick, which
  // hands it over (NpcShotAt, kShotAtMelee). `action`: the
  // AISubActionAttackWithWeapon record. `landed`: not an attack started but
  // one whose hit found the puppet's capsule here (the damage pipeline's
  // job: combat::OwnersGrab), `action` none.
  struct HandedAttack {
    std::uint64_t npc{};
    std::uint64_t target{};
    std::uint64_t action{};
    bool landed{};
  };
  void QueueHandedAttack(HandedAttack attack);
  std::vector<HandedAttack> TakeHandedAttacks();
  // Net thread: what our queues dropped, full, since the last take (nobody
  // took them: a long stall, a loading screen), and whether any of it was
  // the session's word to our game (inbound: the guest asks the host again).
  struct Overflows {
    std::uint32_t dropped{};
    bool inbound{};
    std::string which; // "combat inbound 3, combat 1"
  };
  Overflows TakeOverflows();
  // Net thread, at a session's end: its vendors, lends, paints and rules are not
  // the next one's (an NPC id or a player number it reuses is someone
  // else, and its host says its own rules).
  void EndSession();

private:
  std::map<proto::PlayerId, proto::Lend> m_lends;
  std::map<proto::PlayerId, Paint> m_paints;
  std::map<proto::PlayerId, OwnCarSaid> m_ownCars;
  vendors::Book m_vendors;
  std::map<proto::NpcId, proto::BossState> m_bosses;
  std::map<proto::NpcId, std::uint16_t> m_attitudes;
  std::vector<BossAiEvent> m_bossAiEvents;
  std::vector<bosses::AiHeard> m_bossAiHeard; // since the last take, every copy
  bosses::PulseBook m_bossPulses;
  combat::NpcStrikeMerger m_npcStrikes; // under m_lock
  combat::PartnerShots m_partnerShots;  // under m_lock
  void Queue(proto::Message message);   // under m_lock
  std::vector<BossKill> m_bossKills;
  std::vector<HandedAttack> m_handedAttacks;
  struct Inbound {
    proto::Message message;
    std::uint64_t arrivalUs{};
  };
  std::mutex m_lock;
  std::vector<Inbound> m_inbound;
  std::vector<proto::Message> m_outbound;
  // proto::Rules in one word (none said yet: proto::kRulesUnsaid).
  static constexpr std::uint64_t Packed(const proto::Rules &rules) {
    return std::uint64_t{rules.flags} | std::uint64_t{rules.enemyHealth} << 8 |
           std::uint64_t{rules.levelGap} << 16 | std::uint64_t{rules.detection} << 24 |
           std::uint64_t{rules.enemyDamage} << 32;
  }
  std::atomic<std::uint64_t> m_rules{Packed(proto::kRulesUnsaid)};
  std::atomic<std::uint32_t> m_staleThrows{};
  std::uint32_t m_overflows{};      // under m_lock
  std::uint32_t m_inboundDropped{}; // under m_lock, of m_overflows
  bool m_inboundLost{};
};
} // namespace tandem::plugin
