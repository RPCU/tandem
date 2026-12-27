#include "tandem/look_variants.hpp"

#include <algorithm>

namespace tandem::variants {
void Book::Names::Set(std::uint64_t entity, std::uint64_t variant) {
  if (entity == 0)
    return;
  if (variant == 0) {
    if (names.erase(entity) != 0)
      std::erase(order, entity);
    return;
  }
  if (names.insert_or_assign(entity, variant).second) {
    order.push_back(entity);
    if (order.size() > kMost) {
      names.erase(order.front());
      order.pop_front();
    }
  }
}

std::uint64_t Book::Names::Of(std::uint64_t entity) const {
  const auto it = names.find(entity);
  return it == names.end() ? 0 : it->second;
}

void Book::Built(std::uint64_t entity, std::uint64_t variant) { m_built.Set(entity, variant); }
std::uint64_t Book::VariantOf(std::uint64_t entity) const { return m_built.Of(entity); }
void Book::Want(std::uint64_t entity, std::uint64_t variant) {
  m_wanted.Set(entity, variant);
  m_looks.Set(entity, 0);
}
std::uint64_t Book::Wanted(std::uint64_t entity, std::uint64_t look) {
  const auto variant = m_wanted.Of(entity);
  if (variant == 0)
    return 0;
  const auto first = m_looks.Of(entity);
  if (first == 0) {
    m_looks.Set(entity, look);
  } else if (first != look) {
    Want(entity, 0);
    return 0;
  }
  return variant;
}
} // namespace tandem::variants
