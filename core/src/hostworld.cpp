#include "tandem/hostworld.hpp"

#include <algorithm>
#include <array>
#include <string>

namespace tandem::hostworld {
namespace {
constexpr std::string_view kFacts[] = {
#define TANDEM_WORLD_FACT(name) name,
#define TANDEM_WORLD_ENTRY(ref, entry, phases)
#define TANDEM_WORLD_NODE(ref)
#define TANDEM_WORLD_VARIANT(prefab, name)
#include "host_world_catalog.inc"
#undef TANDEM_WORLD_FACT
#undef TANDEM_WORLD_ENTRY
#undef TANDEM_WORLD_NODE
#undef TANDEM_WORLD_VARIANT
};
constexpr Entry kEntries[] = {
#define TANDEM_WORLD_FACT(name)
#define TANDEM_WORLD_ENTRY(ref, entry, phases) {ref, entry, phases},
#define TANDEM_WORLD_NODE(ref)
#define TANDEM_WORLD_VARIANT(prefab, name)
#include "host_world_catalog.inc"
#undef TANDEM_WORLD_FACT
#undef TANDEM_WORLD_ENTRY
#undef TANDEM_WORLD_NODE
#undef TANDEM_WORLD_VARIANT
};
constexpr std::string_view kNodes[] = {
#define TANDEM_WORLD_FACT(name)
#define TANDEM_WORLD_ENTRY(ref, entry, phases)
#define TANDEM_WORLD_NODE(ref) ref,
#define TANDEM_WORLD_VARIANT(prefab, name)
#include "host_world_catalog.inc"
#undef TANDEM_WORLD_FACT
#undef TANDEM_WORLD_ENTRY
#undef TANDEM_WORLD_NODE
#undef TANDEM_WORLD_VARIANT
};
struct VariantName {
  std::string_view prefab, name;
};
constexpr VariantName kVariantNames[] = {
#define TANDEM_WORLD_FACT(name)
#define TANDEM_WORLD_ENTRY(ref, entry, phases)
#define TANDEM_WORLD_NODE(ref)
#define TANDEM_WORLD_VARIANT(prefab, name) {prefab, name},
#include "host_world_catalog.inc"
#undef TANDEM_WORLD_FACT
#undef TANDEM_WORLD_ENTRY
#undef TANDEM_WORLD_NODE
#undef TANDEM_WORLD_VARIANT
};
static_assert(std::size(kFacts) <= proto::kMaxHostWorldFacts);
static_assert(std::size(kEntries) <= proto::kMaxHostWorldEntries);
static_assert(std::size(kNodes) <= proto::kMaxHostWorldNodes);
static_assert(std::size(kVariantNames) <= proto::kMaxHostWorldVariants);
static_assert(std::size(kEntries) < 0xFFFF && std::size(kFacts) < 0xFFFF);

// The variants by their prefab's index in the list of prefabs (each once,
// in the catalogue's order, which is sorted by prefab).
struct VariantTable {
  std::vector<std::string_view> prefabs;
  std::vector<Variant> variants;
};
const VariantTable &Table() {
  static const VariantTable table = [] {
    VariantTable t;
    for (const auto &v : kVariantNames) {
      if (t.prefabs.empty() || t.prefabs.back() != v.prefab)
        t.prefabs.push_back(v.prefab);
      t.variants.push_back(
          {.prefab = static_cast<std::uint16_t>(t.prefabs.size() - 1), .name = v.name});
    }
    return t;
  }();
  return table;
}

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
  for (const auto node : kNodes)
    hash = Fnv(hash, node);
  for (const auto &variant : kVariantNames)
    hash = Fnv(Fnv(hash, variant.prefab), variant.name);
  return hash;
}

bool Contains(std::string_view text, std::string_view part) {
  const auto lower = [](char c) { return c >= 'A' && c <= 'Z' ? static_cast<char>(c + 32) : c; };
  return std::ranges::search(text, part, {}, lower, lower).begin() != text.end();
}
} // namespace

std::span<const std::string_view> Facts() { return kFacts; }
std::span<const Entry> Entries() { return kEntries; }
std::span<const std::string_view> Nodes() { return kNodes; }
std::span<const std::string_view> Prefabs() { return Table().prefabs; }
std::span<const Variant> Variants() { return Table().variants; }

std::uint64_t NameHash(std::string_view name) {
  if (name.empty() || name == "None")
    return 0;
  std::uint64_t hash = 14695981039346656037ull;
  for (const char c : name) {
    hash ^= static_cast<std::uint8_t>(c);
    hash *= 1099511628211ull;
  }
  return hash;
}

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

// ---- world nodes and prefab variants ----

Keys::Keys() : m_nodes(std::size(kNodes), 0), m_prefabs(Table().prefabs.size(), 0) {}

void Keys::Node(std::uint16_t index, std::uint64_t hash) {
  if (index < m_nodes.size())
    m_nodes[index] = hash;
}

void Keys::Prefab(std::uint16_t index, std::uint64_t hash) {
  if (index < m_prefabs.size())
    m_prefabs[index] = hash;
}

std::uint64_t Keys::NodeHash(std::uint16_t index) const {
  return index < m_nodes.size() ? m_nodes[index] : 0;
}

std::uint64_t Keys::PrefabHash(std::uint16_t index) const {
  return index < m_prefabs.size() ? m_prefabs[index] : 0;
}

std::size_t Keys::Resolved() const {
  return static_cast<std::size_t>(std::ranges::count_if(m_nodes, [](auto h) { return h != 0; }) +
                                  std::ranges::count_if(m_prefabs, [](auto h) { return h != 0; }));
}

std::vector<Shown> Keys::NodesOf(const WorldState &state) const {
  std::map<std::uint64_t, bool> shown;
  for (const auto &node : state.nodes)
    if (node.node != 0)
      shown[node.node] = node.show;
  std::vector<Shown> out(m_nodes.size(), Shown::Unset);
  for (std::size_t i = 0; i < m_nodes.size(); ++i)
    if (const auto it = shown.find(m_nodes[i]); m_nodes[i] != 0 && it != shown.end())
      out[i] = it->second ? Shown::Shown : Shown::Hidden;
  return out;
}

std::vector<Shown> Keys::VariantsOf(const WorldState &state) const {
  std::map<std::uint64_t, const WorldState::Prefab *> prefabs;
  for (const auto &prefab : state.prefabs)
    if (prefab.node != 0)
      prefabs[prefab.node] = &prefab;
  const auto &variants = Table().variants;
  std::vector<Shown> out(variants.size(), Shown::Unset);
  for (std::size_t i = 0; i < variants.size(); ++i) {
    const auto hash = PrefabHash(variants[i].prefab);
    const auto it = prefabs.find(hash);
    if (hash == 0 || it == prefabs.end())
      continue;
    const auto name = NameHash(variants[i].name);
    for (const auto &variant : it->second->variants)
      if (variant.name == name)
        out[i] = variant.show ? Shown::Shown : Shown::Hidden;
  }
  return out;
}

proto::HostWorldNodes NodesMessage(const std::vector<Shown> &nodes,
                                   const std::vector<Shown> &variants) {
  proto::HostWorldNodes out{.catalogue = CatalogueHash()};
  const auto said = [](const std::vector<Shown> &states, std::vector<proto::HostWorldNode> &list,
                       std::size_t max) {
    for (std::size_t i = 0; i < states.size() && list.size() < max; ++i)
      if (states[i] != Shown::Unset)
        list.push_back({.index = static_cast<std::uint16_t>(i),
                        .show = static_cast<std::uint8_t>(states[i] == Shown::Shown)});
  };
  said(nodes, out.nodes, proto::kMaxHostWorldNodes);
  said(variants, out.variants, proto::kMaxHostWorldVariants);
  return out;
}

bool Overlay::HostNodes(const proto::HostWorldNodes &message) {
  m_nodesHeard = true;
  m_nodesSameCatalogue = message.catalogue == CatalogueHash();
  if (!m_nodesSameCatalogue)
    return false;
  m_hostNodes.assign(std::size(kNodes), Shown::Unset);
  m_hostVariants.assign(Table().variants.size(), Shown::Unset);
  const auto take = [](const std::vector<proto::HostWorldNode> &list, std::vector<Shown> &into) {
    for (const auto &node : list)
      if (node.index < into.size())
        into[node.index] = node.show ? Shown::Shown : Shown::Hidden;
  };
  take(message.nodes, m_hostNodes);
  take(message.variants, m_hostVariants);
  return true;
}

std::optional<bool> Overlay::Want(std::uint16_t index, Shown ours, const std::vector<Shown> &host,
                                  std::map<std::uint16_t, Shown> &before,
                                  std::set<std::uint16_t> &oursOnly) {
  if (!NodesUsable() || index >= host.size())
    return std::nullopt;
  before.try_emplace(index, ours);
  const auto theirs = host[index];
  if (theirs == Shown::Unset) {
    if (ours != Shown::Unset)
      oursOnly.insert(index);
    return std::nullopt;
  }
  oursOnly.erase(index);
  if (ours == theirs)
    return std::nullopt;
  return theirs == Shown::Shown;
}

std::optional<bool> Overlay::WantNode(std::uint16_t index, Shown ours) {
  return Want(index, ours, m_hostNodes, m_beforeNodes, m_oursOnlyNodes);
}

std::optional<bool> Overlay::WantVariant(std::uint16_t index, Shown ours) {
  return Want(index, ours, m_hostVariants, m_beforeVariants, m_oursOnlyVariants);
}

std::optional<Shown> Overlay::BeforeNode(std::uint16_t index) const {
  const auto it = m_beforeNodes.find(index);
  return it == m_beforeNodes.end() ? std::nullopt : std::optional<Shown>(it->second);
}

std::optional<Shown> Overlay::BeforeVariant(std::uint16_t index) const {
  const auto it = m_beforeVariants.find(index);
  return it == m_beforeVariants.end() ? std::nullopt : std::optional<Shown>(it->second);
}
} // namespace tandem::hostworld
