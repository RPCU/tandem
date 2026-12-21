#include "tandem/prop_filters.hpp"

#include <algorithm>

namespace tandem::props {
bool Known(const BodyFilters &filters) {
  if (filters.each.empty())
    return !filters.one.Zero();
  return std::ranges::any_of(filters.each, [](const Filter &f) { return !f.Zero(); });
}

bool ZeroShapeByShape(const BodyFilters &filters) { return !filters.each.empty(); }

bool FilterKeep::Take(std::uint64_t node, std::uint32_t instance, bool held, BodyFilters &out) {
  for (auto &kept : m_kept)
    if (kept.node == node && kept.instance == instance) {
      kept.held = held;
      out = kept.filters;
      return true;
    }
  return false;
}

bool FilterKeep::Keep(std::uint64_t node, std::uint32_t instance, const BodyFilters &filters) {
  if (const auto it = std::ranges::find_if(
          m_kept, [&](const Kept &k) { return k.node == node && k.instance == instance; });
      it != m_kept.end()) {
    it->held = true;
    it->filters = filters;
    return true;
  }
  if (m_kept.size() >= kMost) {
    const auto spare = std::ranges::find_if(m_kept, [](const Kept &k) { return !k.held; });
    if (spare == m_kept.end())
      return false;
    m_kept.erase(spare);
  }
  m_kept.push_back({node, instance, true, filters});
  return true;
}

bool FilterKeep::Sibling(std::uint64_t node, std::uint32_t instance, std::uint32_t shapes,
                         BodyFilters &out) const {
  for (const auto &kept : m_kept)
    if (kept.node == node && kept.instance != instance && kept.filters.shapes == shapes &&
        Known(kept.filters)) {
      out = kept.filters;
      return true;
    }
  return false;
}

std::size_t FilterKeep::Held() const {
  return static_cast<std::size_t>(std::ranges::count_if(m_kept, &Kept::held));
}

const BodyFilters *SiblingOf(std::span<const BodyFilters> read, std::uint32_t shapes) {
  for (const auto &filters : read)
    if (filters.shapes == shapes && Known(filters))
      return &filters;
  return nullptr;
}
} // namespace tandem::props
