#include "tandem/session_rules.hpp"

#include <algorithm>
#include <utility>

namespace tandem::sessionrules {
End EndOf(std::string_view reason) {
  if (reason.empty())
    return End::WeLeft;
  const bool lost = reason == "the host is gone" || reason.find("relay") != std::string_view::npos;
  return lost ? End::Lost : End::HostEnded;
}

bool JoinRefused(std::string_view detail) {
  return detail.starts_with("refused") || detail.starts_with("protocol version") ||
         detail.starts_with("the session is full") ||
         detail == "no session has this join code (wrong, or expired)" ||
         detail.starts_with("the host is not");
}

std::string_view GivenUpByCode(std::string_view last) {
  return last.empty() ? "the join code led to no session" : last;
}

std::uint32_t WatchJoin(std::int32_t role, std::int32_t state, bool arriving, bool hostFailSaid,
                        std::string_view detail, std::string_view said, float sinceLoad) {
  if (role == kHost)
    return state == kFailed && !hostFailSaid ? kHostFailed : 0;
  if (role != kGuest || state == kInSession || !arriving)
    return 0;
  // The plugin stopped trying (another version, no Phantom Liberty, a code
  // three times: GivenUpByCode).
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

bool ComeBack::Lost(std::string_view why, bool inHostsWorld, std::string host,
                    std::uint64_t nowUs) {
  if (why != "the host is gone" || !inHostsWorld) {
    Over();
    return false;
  }
  if (!m_untilUs || !m_backUs || nowUs - *m_backUs >= kHeldUs)
    m_untilUs = nowUs + kWithinUs;
  m_backUs.reset();
  m_lostUs = nowUs;
  m_lies = false;
  m_host = std::move(host);
  return Waits(nowUs);
}

void ComeBack::Back(std::uint64_t nowUs) {
  if (Waits(nowUs))
    m_backUs = nowUs;
  else
    Over();
}

void ComeBack::Tried(std::string_view why) {
  if (why.starts_with("refused"))
    Over();
}

float ComeBack::Left(std::uint64_t nowUs) const {
  return Waits(nowUs) ? static_cast<float>(Until() - nowUs) / 1e6f : 0.f;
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
float StillFor(float before, float realStep, float worldStep, bool held) {
  if (held || (realStep > 0.f && worldStep >= kStillRunning * realStep))
    return 0.f;
  return before + std::clamp(realStep, 0.f, kStillStepCap);
}

std::uint32_t StillNews(float before, float after) {
  std::uint32_t news = 0;
  if (before < kStillSayAfter && after >= kStillSayAfter)
    news |= kStillSay;
  if (before < kStillTellAfter && after >= kStillTellAfter)
    news |= kStillTell;
  if (before >= kStillSayAfter && after < kStillSayAfter)
    news |= kStillRuns;
  return news;
}

bool OwnStall::Judges(std::uint64_t nowUs) {
  if (m_lastUs == 0 || nowUs < m_lastUs || nowUs - m_lastUs > kGapUs)
    m_fromUs = nowUs + kSettleUs;
  m_lastUs = nowUs;
  return nowUs >= m_fromUs;
}
} // namespace tandem::sessionrules
