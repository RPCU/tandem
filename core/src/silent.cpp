#include "tandem/silent.hpp"

#include "tandem/endpoint.hpp"

#include <algorithm>
#include <utility>

namespace tandem {
SilentWatch::News SilentWatch::Look(std::uint64_t nowUs,
                                    const std::vector<proto::PlayerId> &silent) {
  const bool judges = m_stall.Judges(nowUs);
  News news;
  std::vector<proto::PlayerId> said;
  for (const auto player : silent) {
    const bool before = std::ranges::contains(m_said, player);
    if (!before && !judges)
      continue;
    said.push_back(player);
    if (!before)
      news.silent.push_back(player);
  }
  for (const auto player : m_said)
    if (!std::ranges::contains(silent, player))
      news.heard.push_back(player);
  m_said = std::move(said);
  return news;
}

SilentWatch::News SilentWatch::Pass(Endpoint &endpoint, std::uint64_t nowUs) {
  auto news = Look(nowUs, endpoint.SilentPlayers());
  for (const auto player : news.silent)
    endpoint.TellSilent(player, true);
  for (const auto player : news.heard)
    endpoint.TellSilent(player, false);
  return news;
}

SilentWatch::News SilentWatch::End() {
  News news;
  news.heard = std::exchange(m_said, {});
  return news;
}
} // namespace tandem
