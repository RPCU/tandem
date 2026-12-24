#include "regions.hpp"
#include "runtime.hpp"

#include "log.hpp"

#include "tandem/openworld.hpp"
#include "tandem/regions.hpp"

#include <algorithm>
#include <format>
#include <string_view>
#include <utility>

namespace tandem::plugin {
Regions &Regions::Get() {
  static Regions instance;
  return instance;
}

void Regions::Push(RegionEvent event) {
  std::lock_guard _(m_lock);
  // Scripts drain these every frame: held through a burst or a loading
  // screen (consistency::Admit); past it nobody is listening (the host
  // retries a hand-over that got no answer), counted.
  if (Runtime::Get().Takes(m_events.size(), 512))
    m_events.push_back(std::move(event));
  else
    ++m_eventsDropped;
}

void Regions::SetOwners(std::map<proto::NpcId, proto::PlayerId> owners) {
  std::lock_guard _(m_lock);
  m_owners = std::move(owners);
}

void Regions::SetLinked(std::vector<proto::PlayerId> linked) {
  std::lock_guard _(m_lock);
  m_linked = std::move(linked);
}

void Regions::SetGroup(proto::PlayerId leader, std::set<proto::PlayerId> holders) {
  std::lock_guard _(m_lock);
  m_leader = leader;
  m_holders = std::move(holders);
}

void Regions::SetAreas(std::map<proto::PlayerId, proto::PlayerId> areas) {
  std::lock_guard _(m_lock);
  m_areas = std::move(areas);
}

void Regions::SetPlaces(proto::PlayerId you, std::optional<proto::Vec3> host,
                        std::vector<proto::Vec3> others) {
  std::lock_guard _(m_lock);
  m_you = you;
  m_hostAt = host;
  m_othersAt = std::move(others);
}

void Regions::SetOurPlace(bool onItsWay, std::optional<proto::Vec3> here) {
  std::lock_guard _(m_lock);
  m_onItsWay = onItsWay;
  m_here = here;
}

bool Regions::OnItsWay() {
  std::lock_guard _(m_lock);
  return m_onItsWay;
}

Regions::ConversationLead Regions::ConversationLeadNow() {
  std::lock_guard _(m_lock);
  return {.lead = openworld::ConversationLeadOf(m_leader, m_you, m_holders.contains(m_you), m_here,
                                                m_hostAt, m_othersAt),
          .onItsWay = m_onItsWay,
          .hostApart = m_here && m_hostAt ? regions::Distance(*m_here, *m_hostAt) : -1.f};
}

proto::PlayerId Regions::AreaOwner(proto::PlayerId player) {
  std::lock_guard _(m_lock);
  const auto it = m_areas.find(player);
  return it == m_areas.end() ? proto::kNoPlayer : it->second;
}

bool Regions::IsApart() {
  std::lock_guard _(m_lock);
  return m_leader != proto::kNoPlayer && m_linked.empty();
}

proto::PlayerId Regions::Leader() {
  std::lock_guard _(m_lock);
  return m_leader;
}

bool Regions::Holds(proto::PlayerId player) {
  std::lock_guard _(m_lock);
  return m_holders.contains(player);
}

std::set<proto::PlayerId> Regions::Holders() {
  std::lock_guard _(m_lock);
  return m_holders;
}

std::vector<RegionAnswer> Regions::TakeAnswers() {
  std::lock_guard _(m_lock);
  return std::exchange(m_answers, {});
}

void Regions::Reset() {
  std::lock_guard _(m_lock);
  m_events.clear();
  m_answers.clear();
  m_owners.clear();
  m_linked.clear();
  m_leader = proto::kNoPlayer;
  m_holders.clear();
  m_areas.clear();
  m_you = proto::kNoPlayer;
  m_hostAt.reset();
  m_othersAt.clear();
  m_placed.clear();
  m_deaths.Clear();
  m_deathNews.clear();
  m_looted.Clear();
}

void Regions::Loaded() {
  std::lock_guard _(m_lock);
  m_looted.Loaded(m_deaths);
}

void Regions::NoteLooted(std::uint64_t entity) {
  std::lock_guard _(m_lock);
  m_looted.Note(entity);
}

bool Regions::WasLooted(std::uint64_t entity) {
  std::lock_guard _(m_lock);
  return m_looted.Has(entity);
}

void Regions::NotePlaced(const proto::NpcPlaced &placed) {
  std::lock_guard _(m_lock);
  // Never in play: the lowest id goes, the host's oldest.
  if (m_placed.size() >= 2048 && !m_placed.contains(placed.npc))
    m_placed.erase(m_placed.begin());
  m_placed[placed.npc] = placed.entity;
}

std::uint64_t Regions::PlacedFree(proto::NpcId npc, std::uint64_t entry,
                                  std::vector<std::uint64_t> ours) {
  std::lock_guard _(m_lock);
  std::vector<std::uint64_t> theirs;
  for (const auto &[other, placed] : m_placed) {
    if (other == npc || !regions::OfEntry(placed, entry))
      continue;
    const auto owner = m_owners.find(other);
    if (owner == m_owners.end())
      continue;
    // PlacedHolder's: one our game runs or announced holds it for us.
    if (regions::PlacedHolder(
            placed, npc, {{.npc = other, .entity = placed, .owner = owner->second}}, m_you) != 0)
      ours.push_back(placed);
    else
      theirs.push_back(placed);
  }
  for (const auto &death : m_deaths.InOrder())
    if (regions::OfEntry(death.entity, entry))
      ours.push_back(death.entity);
  return regions::PlacedMember(entry, ours, theirs);
}

std::uint64_t Regions::PlacedOf(proto::NpcId npc) {
  std::lock_guard _(m_lock);
  const auto it = m_placed.find(npc);
  return it == m_placed.end() ? 0 : it->second;
}

void Regions::NoteDeath(const proto::NpcDeath &death) {
  std::lock_guard _(m_lock);
  if (m_deaths.Note(death) && m_deathNews.size() < proto::kMaxDeaths)
    m_deathNews.push_back(death);
}

proto::PlayerId Regions::DiedBy(std::uint64_t entity) {
  std::lock_guard _(m_lock);
  const auto *death = m_deaths.Find(entity);
  return death ? death->by : proto::kNoPlayer;
}

ledger::Deaths::EntryDeaths Regions::EntryDeaths(std::uint64_t entry) {
  std::lock_guard _(m_lock);
  return m_deaths.OfEntry(entry);
}

void Regions::Rewind(std::uint32_t through) {
  std::lock_guard _(m_lock);
  m_deaths.Forget(through);
  m_looted.Keep(m_deaths);
  std::erase_if(m_deathNews, [&](const auto &death) { return death.order <= through; });
}

std::vector<proto::NpcDeath> Regions::Deaths() {
  std::lock_guard _(m_lock);
  return m_deaths.InOrder();
}

std::vector<proto::NpcDeath> Regions::TakeDeaths() {
  std::lock_guard _(m_lock);
  return std::exchange(m_deathNews, {});
}

std::vector<RegionEvent> Regions::Take() {
  std::lock_guard _(m_lock);
  return std::exchange(m_events, {});
}

// A hand-over dropped is retried by the host (its answer never came); said
// all the same, never silent.
Runtime::Overflows Regions::TakeOverflows() {
  std::lock_guard _(m_lock);
  Runtime::Overflows out;
  for (const auto &[name, count] : {std::pair<std::string_view, std::uint32_t>{
                                        "region events", std::exchange(m_eventsDropped, 0)},
                                    {"region answers", std::exchange(m_answersDropped, 0)}})
    if (count) {
      out.dropped += count;
      out.which += std::format("{}{} {}", out.which.empty() ? "" : ", ", name, count);
    }
  return out;
}

void Regions::Answer(RegionAnswer answer) {
  std::lock_guard _(m_lock);
  if (m_answers.size() < 512)
    m_answers.push_back(std::move(answer));
  else
    ++m_answersDropped;
}

proto::PlayerId Regions::OwnerOf(proto::NpcId npc) {
  std::lock_guard _(m_lock);
  const auto it = m_owners.find(npc);
  return it == m_owners.end() ? proto::kNoPlayer : it->second;
}

bool Regions::IsLinked(proto::PlayerId player) {
  std::lock_guard _(m_lock);
  return std::ranges::find(m_linked, player) != m_linked.end();
}

std::vector<proto::PlayerId> Regions::Linked() {
  std::lock_guard _(m_lock);
  return m_linked;
}
} // namespace tandem::plugin
