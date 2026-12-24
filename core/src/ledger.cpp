#include "tandem/ledger.hpp"

#include "tandem/consistency.hpp"
#include "tandem/regions.hpp"

#include <algorithm>

namespace tandem::ledger {
std::optional<proto::NpcDeath> Deaths::Record(proto::NpcDeath death, proto::PlayerId by,
                                              std::uint64_t hostUs) {
  if (death.entity == 0 || !Takes(death))
    return std::nullopt;
  death.npc = 0;
  death.by = by;
  death.order = m_next++;
  death.timeUs = hostUs;
  m_deaths[death.entity] = death;
  Trim();
  return death;
}

bool Deaths::Note(const proto::NpcDeath &death) {
  if (death.entity == 0 || death.order == 0 || death.order <= m_floor || !Takes(death))
    return false;
  if (const auto kept = m_deaths.find(death.entity);
      kept != m_deaths.end() && kept->second.order >= death.order)
    return false; // (a stale word: the kept one is newer)
  m_deaths[death.entity] = death;
  m_next = std::max(m_next, death.order + 1);
  Trim();
  return m_deaths.contains(death.entity);
}

bool Deaths::Takes(const proto::NpcDeath &death) const {
  const auto kept = m_deaths.find(death.entity);
  return kept == m_deaths.end() || ((kept->second.flags & proto::kDeathKnockedOut) != 0 &&
                                    (death.flags & proto::kDeathKnockedOut) == 0);
}

const proto::NpcDeath *Deaths::Find(std::uint64_t entity) const {
  const auto it = m_deaths.find(entity);
  return it == m_deaths.end() ? nullptr : &it->second;
}

Deaths::EntryDeaths Deaths::OfEntry(std::uint64_t entry) const {
  EntryDeaths out;
  std::uint32_t oldest = 0;
  for (const auto &[entity, death] : m_deaths) {
    if (!regions::OfEntry(entity, entry))
      continue;
    ++out.count;
    if (out.by != 1 && (death.by == 1 || oldest == 0 || death.order < oldest)) {
      out.by = death.by;
      oldest = death.order;
    }
  }
  return out;
}

std::vector<proto::NpcDeath> Deaths::InOrder() const {
  std::vector<proto::NpcDeath> out;
  out.reserve(m_deaths.size());
  for (const auto &[entity, death] : m_deaths)
    out.push_back(death);
  std::ranges::sort(out, {}, &proto::NpcDeath::order);
  return out;
}

std::uint32_t Deaths::Digest() const {
  consistency::Hasher hash;
  for (const auto &[entity, death] : m_deaths)
    hash.Add(entity).Add(std::uint64_t{death.order}).Add(std::uint64_t{death.flags});
  return hash.Value();
}

bool Deaths::Forget(std::uint32_t through) {
  m_floor = std::max(m_floor, through);
  m_next = std::max(m_next, through + 1);
  return std::erase_if(m_deaths,
                       [&](const auto &entry) { return entry.second.order <= through; }) != 0;
}

void Deaths::Clear() {
  m_deaths.clear();
  m_next = 1;
  m_floor = 0;
}

void Deaths::Trim() {
  while (m_deaths.size() > proto::kMaxDeaths) {
    const auto oldest = std::ranges::min_element(
        m_deaths, {}, [](const auto &entry) { return entry.second.order; });
    m_floor = std::max(m_floor, oldest->second.order);
    m_deaths.erase(oldest);
  }
}

bool ShowsBody(const proto::NpcDeath &death, proto::PlayerId you, std::uint64_t hostUs) {
  if (death.by == you || death.order == 0)
    return false;
  // (A death stamped after our clock's reading of the host's is recent.)
  return hostUs <= death.timeUs || hostUs - death.timeUs < kBodyForUs;
}

void Looted::Loaded(const Deaths &deaths) {
  for (const auto &death : deaths.InOrder())
    m_entities.insert(death.entity);
}

void Looted::Keep(const Deaths &deaths) {
  std::erase_if(m_entities, [&](std::uint64_t entity) { return deaths.Find(entity) == nullptr; });
}

bool LootTaken(std::int32_t before, std::int32_t now, float laidFor) {
  if (before < 0 || now < 0)
    return laidFor > kLootUnknown;
  return laidFor >= kLootLocked && now < before;
}

std::vector<proto::NpcDeath> Bodies(const std::vector<proto::NpcDeath> &deaths, proto::PlayerId you,
                                    std::uint64_t hostUs, const proto::Vec3 &at,
                                    const std::vector<std::uint64_t> &shown) {
  std::vector<std::pair<float, proto::NpcDeath>> close;
  for (const auto &death : deaths) {
    if (!ShowsBody(death, you, hostUs))
      continue;
    const bool has = std::ranges::find(shown, death.entity) != shown.end();
    const float distance = regions::Distance(at, death.position);
    if (distance < (has ? kBodyOut : kBodyIn))
      close.emplace_back(distance, death);
  }
  std::ranges::sort(close, [](const auto &a, const auto &b) {
    return a.first != b.first ? a.first < b.first : a.second.order < b.second.order;
  });
  if (close.size() > kMaxBodies)
    close.resize(kMaxBodies);
  std::vector<proto::NpcDeath> out;
  for (auto &entry : close)
    out.push_back(std::move(entry.second));
  return out;
}
} // namespace tandem::ledger
