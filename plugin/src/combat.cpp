#include "combat.hpp"
#include "runtime.hpp"

#include "tandem/combat.hpp"
#include "tandem/session.hpp"

#include <format>
#include <string>
#include <utility>
#include <vector>

namespace tandem::plugin {
namespace {
// Scripts drain both every frame; a pile-up means nobody is listening.
constexpr std::size_t kMaxQueued = 512;
} // namespace

Combat &Combat::Get() {
  static Combat combat;
  return combat;
}

void Combat::PushInbound(proto::Message message) {
  std::lock_guard _(m_lock);
  // The session's word to our game: held through a burst or a loading
  // screen (consistency::Admit), lost only by a game that stopped taking it.
  if (Runtime::Get().Takes(m_inbound.size(), kMaxQueued)) {
    m_inbound.push_back({std::move(message), net::NowUs()});
  } else {
    ++m_overflows;
    ++m_inboundDropped;
    m_inboundLost = true;
  }
}

std::vector<proto::Message> Combat::TakeOutbound() {
  std::lock_guard _(m_lock);
  for (auto &due : m_npcStrikes.Due(net::NowUs()))
    Queue(std::move(due));
  return std::exchange(m_outbound, {});
}

std::vector<proto::Message> Combat::TakeInbound() {
  std::vector<Inbound> taken;
  {
    std::lock_guard _(m_lock);
    taken = std::exchange(m_inbound, {});
  }
  const auto now = net::NowUs();
  std::vector<proto::Message> out;
  out.reserve(taken.size());
  for (auto &entry : taken) {
    if (std::holds_alternative<proto::Throw>(entry.message) &&
        now - entry.arrivalUs > combat::kThrowStaleUs) {
      m_staleThrows.fetch_add(1, std::memory_order_relaxed);
      continue;
    }
    // A late word on where a throw is: the next one, or its end, says more.
    if (std::holds_alternative<proto::ThrowPath>(entry.message) &&
        now - entry.arrivalUs > combat::kThrowPathStaleUs)
      continue;
    out.push_back(std::move(entry.message));
  }
  return out;
}

void Combat::NoteLend(const proto::CarLend &lend) {
  std::lock_guard _(m_lock);
  m_lends[lend.player] = lend.lend;
}

proto::Lend Combat::LendOf(proto::PlayerId player) {
  std::lock_guard _(m_lock);
  const auto it = m_lends.find(player);
  return it == m_lends.end() ? proto::Lend::Crew : it->second;
}

void Combat::NotePaint(const proto::CarPaint &paint) {
  std::lock_guard _(m_lock);
  auto &kept = m_paints[paint.player];
  if (kept.paint == paint)
    return;
  kept.paint = paint;
  ++kept.changes;
}

Combat::Paint Combat::PaintOf(proto::PlayerId player) {
  std::lock_guard _(m_lock);
  const auto it = m_paints.find(player);
  return it == m_paints.end() ? Paint{.paint = {.player = player}} : it->second;
}

void Combat::NoteOwnCar(const proto::OwnCar &car) {
  std::lock_guard _(m_lock);
  auto &kept = m_ownCars[car.player];
  if (kept.car == car)
    return;
  kept.car = car;
  ++kept.changes;
}

Combat::OwnCarSaid Combat::OwnCarOf(proto::PlayerId player) {
  std::lock_guard _(m_lock);
  const auto it = m_ownCars.find(player);
  return it == m_ownCars.end() ? OwnCarSaid{.car = {.player = player}} : it->second;
}

void Combat::NoteVendor(const proto::NpcVendor &vendor) {
  std::lock_guard _(m_lock);
  m_vendors.Note(vendor);
}

std::uint64_t Combat::VendorOf(proto::NpcId npc) {
  std::lock_guard _(m_lock);
  return m_vendors.EntityOf(npc);
}

bool Combat::VendorDead(std::uint64_t entity) {
  std::lock_guard _(m_lock);
  return m_vendors.Dead(entity);
}

std::vector<std::uint64_t> Combat::TakeDeadVendors() {
  std::lock_guard _(m_lock);
  return m_vendors.TakeDead();
}

void Combat::ForgetDeadVendors() {
  std::lock_guard _(m_lock);
  m_vendors.ForgetDead();
}

void Combat::RetellDeadVendors() {
  std::lock_guard _(m_lock);
  m_vendors.Retell();
}

void Combat::ClearVendors() {
  std::lock_guard _(m_lock);
  m_vendors.Clear();
}

void Combat::NoteBoss(const proto::BossState &boss) {
  std::lock_guard _(m_lock);
  // A few bosses at a time; a session that met many keeps the latest.
  if (m_bosses.size() >= 64 && !m_bosses.contains(boss.npc))
    m_bosses.clear();
  m_bosses[boss.npc] = boss;
}

proto::BossState Combat::BossOf(proto::NpcId npc) {
  std::lock_guard _(m_lock);
  const auto it = m_bosses.find(npc);
  return it == m_bosses.end() ? proto::BossState{.npc = npc} : it->second;
}

void Combat::ForgetBoss(proto::NpcId npc) {
  std::lock_guard _(m_lock);
  m_bosses.erase(npc);
}

void Combat::NoteAttitude(const proto::NpcAttitude &attitude) {
  std::lock_guard _(m_lock);
  // Ids are never reused in a session: past a few streets' worth, the oldest
  // of the announcers' ranges go first.
  if (m_attitudes.size() >= 1024 && !m_attitudes.contains(attitude.npc))
    m_attitudes.erase(m_attitudes.begin());
  m_attitudes[attitude.npc] = attitude.towards;
}

std::uint16_t Combat::AttitudesOf(proto::NpcId npc) {
  std::lock_guard _(m_lock);
  const auto it = m_attitudes.find(npc);
  return it == m_attitudes.end() ? proto::kAttitudesUnknown : it->second;
}

void Combat::QueueBossAiEvent(const bosses::AiHeard &heard) {
  std::lock_guard _(m_lock);
  // One event of a boss's behaviour reaches each of its components: two of
  // them wrapped (Cerberus's CerberusComponent and ScannerControlComponent)
  // hear it twice, and its proxies play it once. One the behaviour sent
  // again is played again (Cerberus's eye flares, research §13.218).
  if (m_bossAiHeard.size() >= 256) {
    ++m_overflows;
    return;
  }
  const bool fresh = bosses::NewAiEvent(m_bossAiHeard, heard);
  m_bossAiHeard.push_back(heard);
  if (fresh && m_bossAiEvents.size() < 64)
    m_bossAiEvents.push_back({.entity = heard.entity,
                              .name = heard.name,
                              .pulse = m_bossPulses.Heard(heard.entity, heard.name, net::NowUs())});
  else if (fresh)
    ++m_overflows;
}

std::vector<Combat::BossAiEvent> Combat::TakeBossAiEvents() {
  std::lock_guard _(m_lock);
  m_bossAiHeard.clear();
  return std::exchange(m_bossAiEvents, {});
}

void Combat::QueueBossKill(BossKill kill) {
  std::lock_guard _(m_lock);
  if (m_bossKills.size() < 16)
    m_bossKills.push_back(kill);
  else
    ++m_overflows;
}

std::vector<Combat::BossKill> Combat::TakeBossKills() {
  std::lock_guard _(m_lock);
  return std::exchange(m_bossKills, {});
}

void Combat::QueueHandedAttack(HandedAttack attack) {
  std::lock_guard _(m_lock);
  if (m_handedAttacks.size() < 16)
    m_handedAttacks.push_back(attack);
  else
    ++m_overflows;
}

std::vector<Combat::HandedAttack> Combat::TakeHandedAttacks() {
  std::lock_guard _(m_lock);
  return std::exchange(m_handedAttacks, {});
}

void Combat::EndSession() {
  {
    std::lock_guard _(m_lock);
    // What one session said or was to say reaches no other (an area hit on
    // our V, a death for the ledger, a strike on an NPC id the next session
    // gives someone else).
    m_inbound.clear();
    // Except who may drive our cars: the scripts say it once, as they start
    // the plugin (TandemSystem.BeginSession), before the net thread's first
    // session runs this; the net thread keeps it for every session
    // (lastLend). Dropped, no session ever heard it (garage-lend,
    // 2026-12-16).
    std::erase_if(m_outbound, [](const proto::Message &message) {
      return !std::holds_alternative<proto::CarLend>(message);
    });
    m_npcStrikes.Clear();
    m_vendors.Clear();
    m_bosses.clear();
    m_attitudes.clear();
    m_bossAiEvents.clear();
    m_bossAiHeard.clear();
    m_bossKills.clear();
    m_lends.clear();
    m_paints.clear();
    m_ownCars.clear();
    m_partnerShots.Clear();
    m_overflows = 0;
    m_inboundDropped = 0;
    m_inboundLost = false;
  }
  SetRules(proto::kRulesUnsaid);
}

void Combat::Send(proto::Message message) {
  std::lock_guard _(m_lock);
  // Our NPCs', devices' and vehicles' hits on other games' NPCs: merged per
  // pair, a few a second
  // (combat::NpcStrikeMerger; the rest when TakeOutbound finds them due).
  if (const auto *strike = std::get_if<proto::NpcStrike>(&message);
      strike && (strike->flags & proto::kStrikeBy)) {
    for (auto &now : m_npcStrikes.Offer(*strike, net::NowUs()))
      Queue(std::move(now));
    return;
  }
  Queue(std::move(message));
}

void Combat::SendPartnerHit(proto::AreaHit hit, float at) {
  std::lock_guard _(m_lock);
  if (m_partnerShots.SameAsLast(hit.player, hit.weapon, at))
    hit.flags |= proto::kHitSameShot;
  Queue(hit);
}

std::uint32_t Combat::PartnerShot(proto::PlayerId from, bool same) {
  std::lock_guard _(m_lock);
  return m_partnerShots.Arrived(from, same);
}

float Combat::PartnerLands(std::uint32_t shot, float damage, float cap, bool whole) {
  std::lock_guard _(m_lock);
  return m_partnerShots.Lands(shot, damage, cap, whole);
}

void Combat::PartnerLeft(std::uint32_t shot, proto::PlayerId from,
                         combat::PartnerShots::Leaves kind, float lands, float now) {
  std::lock_guard _(m_lock);
  m_partnerShots.Left(shot, from, kind, lands, now);
}

float Combat::PartnerTicks(proto::PlayerId from, combat::PartnerShots::Leaves kind, float damage,
                           float cap, float now) {
  std::lock_guard _(m_lock);
  return m_partnerShots.Ticks(from, kind, damage, cap, now);
}

void Combat::PartnerForget() {
  std::lock_guard _(m_lock);
  m_partnerShots.Forget();
}

void Combat::Queue(proto::Message message) {
  if (m_outbound.size() < kMaxQueued)
    m_outbound.push_back(std::move(message));
  else
    ++m_overflows;
}

Combat::Overflows Combat::TakeOverflows() {
  std::lock_guard _(m_lock);
  const auto inbound = std::exchange(m_inboundDropped, 0);
  const auto dropped = std::exchange(m_overflows, 0);
  std::string which;
  if (inbound)
    which = std::format("combat inbound {}", inbound);
  if (dropped > inbound)
    which += std::format("{}combat {}", which.empty() ? "" : ", ", dropped - inbound);
  return {.dropped = dropped, .inbound = std::exchange(m_inboundLost, false), .which = which};
}
} // namespace tandem::plugin
