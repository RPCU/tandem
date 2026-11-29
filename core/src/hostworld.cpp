#include "tandem/hostworld.hpp"

#include <algorithm>
#include <array>
#include <string>

namespace tandem::hostworld {
namespace {
constexpr std::string_view kFacts[] = {
#define TANDEM_WORLD_FACT(name) name,
#define TANDEM_WORLD_ENTRY(ref, entry, phases)
#include "host_world_catalog.inc"
#undef TANDEM_WORLD_FACT
#undef TANDEM_WORLD_ENTRY
};
constexpr Entry kEntries[] = {
#define TANDEM_WORLD_FACT(name)
#define TANDEM_WORLD_ENTRY(ref, entry, phases) {ref, entry, phases},
#include "host_world_catalog.inc"
#undef TANDEM_WORLD_FACT
#undef TANDEM_WORLD_ENTRY
};
static_assert(std::size(kFacts) <= proto::kMaxHostWorldFacts);
static_assert(std::size(kEntries) <= proto::kMaxHostWorldEntries);
static_assert(std::size(kEntries) < 0xFFFF && std::size(kFacts) < 0xFFFF);

constexpr std::uint32_t Fnv(std::uint32_t hash, std::string_view text) {
  for (const char c : text) {
    hash ^= static_cast<std::uint8_t>(c);
    hash *= 16777619u;
  }
  return hash ^ 0xFFu; // a separator, so "ab","c" and "a","bc" differ
}

constexpr std::uint32_t Hash() {
  std::uint32_t hash = 2166136261u;
  for (const auto fact : kFacts)
    hash = Fnv(hash, fact);
  for (const auto &entry : kEntries)
    hash = Fnv(Fnv(Fnv(hash, entry.ref), entry.entry), entry.phases);
  return hash;
}

bool Contains(std::string_view text, std::string_view part) {
  const auto lower = [](char c) { return c >= 'A' && c <= 'Z' ? static_cast<char>(c + 32) : c; };
  return std::ranges::search(text, part, {}, lower, lower).begin() != text.end();
}
} // namespace

std::span<const std::string_view> Facts() { return kFacts; }
std::span<const Entry> Entries() { return kEntries; }

std::uint32_t CatalogueHash() {
  static const std::uint32_t hash = Hash();
  return hash;
}

std::optional<std::uint16_t> FactIndex(std::string_view name) {
  for (std::size_t i = 0; i < std::size(kFacts); ++i)
    if (kFacts[i] == name)
      return static_cast<std::uint16_t>(i);
  return std::nullopt;
}

std::vector<std::string_view> PhasesOf(const Entry &entry) {
  std::vector<std::string_view> out;
  std::string_view rest = entry.phases;
  while (!rest.empty()) {
    const auto bar = rest.find('|');
    out.push_back(rest.substr(0, bar));
    if (bar == std::string_view::npos)
      break;
    rest.remove_prefix(bar + 1);
  }
  return out;
}

std::uint8_t PhaseIndex(const Entry &entry, std::string_view phase) {
  if (phase.empty() || phase == "None")
    return 0;
  const auto phases = PhasesOf(entry);
  for (std::size_t i = 0; i < phases.size() && i < 254; ++i)
    if (phases[i] == phase)
      return static_cast<std::uint8_t>(i + 1);
  return 0;
}

bool IsVsOwn(std::string_view fact) {
  static constexpr std::array kParts{
      "tutorial", "debug", "corpo", "nomad", "street_kid", "_female", "_male",  "gender",
      "lifepath", "holo",  "phone", "_msg",  "johnny",     "wanted",  "police", "prevention",
      "romance",  "lover", "kiss",  "codex", "glossary",   "message", "call",   "char_entry"};
  for (const std::string_view part : kParts)
    if (Contains(fact, part))
      return true;
  for (const std::string_view prefix : {"CP77", "CYB", "GOG", "player_", "test", "audio_", "sms_"})
    if (fact.starts_with(prefix))
      return true;
  if (fact == "ep1_installed" || fact == "ep1_preorder" || fact == "ep1_standalone" ||
      fact == "game_was_loaded")
    return true;
  // A save's own migration flags are CamelCase (IconicReworkCompleted, Perks2).
  if (fact.size() > 2 && fact[0] >= 'A' && fact[0] <= 'Z') {
    std::size_t i = 1;
    while (i < fact.size() && fact[i] >= 'a' && fact[i] <= 'z')
      ++i;
    if (i > 1 && i < fact.size() && fact[i] >= 'A' && fact[i] <= 'Z')
      return true;
  }
  return false;
}

void Reader::Fact(std::uint16_t index, std::int32_t value) {
  if (index >= std::size(kFacts))
    return;
  const auto it = m_facts.find(index);
  const std::int32_t was = it == m_facts.end() ? 0 : it->second;
  if (was == value)
    return;
  if (value == 0)
    m_facts.erase(index);
  else
    m_facts[index] = value;
  m_changed = true;
}

void Reader::Entry(std::uint16_t index, bool active, std::string_view phase) {
  if (index >= std::size(kEntries))
    return;
  const auto it = m_active.find(index);
  if (!active) {
    if (it != m_active.end()) {
      m_active.erase(it);
      m_changed = true;
    }
    return;
  }
  const auto p = PhaseIndex(kEntries[index], phase);
  if (it == m_active.end() || it->second != p) {
    m_active[index] = p;
    m_changed = true;
  }
}

std::size_t Reader::ActiveEntries() const { return m_active.size(); }

proto::HostWorld Reader::Take() {
  proto::HostWorld out{.catalogue = CatalogueHash()};
  for (const auto &[index, value] : m_facts)
    out.facts.push_back({.index = index, .value = value});
  for (const auto &[index, phase] : m_active)
    out.entries.push_back({.index = index, .phase = phase});
  m_changed = false;
  return out;
}

bool Overlay::Host(const proto::HostWorld &message) {
  m_heard = true;
  m_sameCatalogue = message.catalogue == CatalogueHash();
  if (!m_sameCatalogue)
    return false;
  m_hostFacts.assign(std::size(kFacts), 0);
  m_hostEntries.assign(std::size(kEntries), 0);
  for (const auto &fact : message.facts)
    if (fact.index < m_hostFacts.size())
      m_hostFacts[fact.index] = fact.value;
  for (const auto &entry : message.entries)
    if (entry.index < m_hostEntries.size())
      m_hostEntries[entry.index] = static_cast<std::uint8_t>(1 + std::min<int>(entry.phase, 253));
  return true;
}

std::optional<std::int32_t> Overlay::WantFact(std::uint16_t index, std::int32_t ours) {
  if (!Usable() || index >= m_hostFacts.size())
    return std::nullopt;
  m_beforeFacts.try_emplace(index, ours);
  if (ours == m_hostFacts[index])
    return std::nullopt;
  ++m_factsChanged;
  return m_hostFacts[index];
}

Act Overlay::WantEntry(std::uint16_t index, bool ours) {
  if (!Usable() || index >= m_hostEntries.size())
    return Act::None;
  m_beforeEntries.try_emplace(index, ours);
  const bool host = m_hostEntries[index] != 0;
  if (host == ours)
    return Act::None;
  ++m_entriesChanged;
  return host ? Act::Activate : Act::Deactivate;
}

std::string_view Overlay::WantPhase(std::uint16_t index) const {
  if (!Usable() || index >= m_hostEntries.size() || m_hostEntries[index] < 2)
    return {};
  const auto phases = PhasesOf(kEntries[index]);
  const std::size_t p = m_hostEntries[index] - 2;
  return p < phases.size() ? phases[p] : std::string_view{};
}

std::optional<std::int32_t> Overlay::BeforeFact(std::uint16_t index) const {
  const auto it = m_beforeFacts.find(index);
  if (it == m_beforeFacts.end())
    return std::nullopt;
  return it->second;
}

std::optional<bool> Overlay::BeforeEntry(std::uint16_t index) const {
  const auto it = m_beforeEntries.find(index);
  if (it == m_beforeEntries.end())
    return std::nullopt;
  return it->second;
}
} // namespace tandem::hostworld
