#include "tandem/session_rules.hpp"

namespace tandem::sessionrules {
bool JoinRefused(std::string_view detail) {
  return detail.starts_with("refused") || detail.starts_with("protocol version") ||
         detail.starts_with("the session is full") ||
         detail == "no session has this join code (wrong, or expired)" ||
         detail.starts_with("the host is not");
}

std::uint32_t WatchJoin(std::int32_t role, std::int32_t state, bool arriving, bool hostFailSaid,
                        std::string_view detail, std::string_view said, float sinceLoad) {
  if (role == kHost)
    return state == kFailed && !hostFailSaid ? kHostFailed : 0;
  if (role != kGuest || state == kInSession || !arriving)
    return 0;
  // The plugin stopped trying (another version, no Phantom Liberty, a code
  // that led to no session three times).
  if (state == kFailed)
    return kGiveUp;
  std::uint32_t out = 0;
  if (state == kRetrying && !detail.empty() && detail != said) {
    if (JoinRefused(detail))
      return kNoteDetail | kGiveUp;
    out |= kNoteDetail | kSayRetrying;
  }
  if (sinceLoad > kJoinGiveUpAfter)
    out |= kNoAnswer;
  return out;
}

std::int32_t CodeNotice(std::uint32_t you, bool host, std::string_view code,
                        std::string_view shownCode, std::string_view relay,
                        std::string_view shownRelay) {
  if (you == 0 || !host)
    return 0;
  if (!code.empty())
    return code != shownCode ? 1 : 0;
  if (!relay.empty() && relay != "connecting" && relay != "ready" && relay != shownRelay)
    return 2;
  return 0;
}

bool JoinNews(std::uint32_t you, bool host, float now, float sessionAt) {
  return you != 0 && now - sessionAt > (host ? kJoinNewsHostAfter : kJoinNewsAfter);
}
std::uint8_t Heir(const HeirCandidate *candidates, std::size_t count) {
  std::uint8_t best = 0;
  int bestRank = 0;
  for (std::size_t i = 0; i < count; ++i) {
    const auto &c = candidates[i];
    const int rank = !c.canHost ? 0 : c.relayed ? 2 : c.direct ? 1 : 0;
    if (rank > bestRank || (rank == bestRank && rank > 0 && c.id < best)) {
      best = c.id;
      bestRank = rank;
    }
  }
  return best;
}
} // namespace tandem::sessionrules
