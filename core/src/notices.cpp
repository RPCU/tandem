// The HUD's warning line, one notice at a time (tandem/notices.hpp; its
// doctests in tests/notices_test.cpp).

#include "tandem/notices.hpp"

#include <algorithm>
#include <deque>

namespace tandem::notices {
bool Line::Ticked(std::uint64_t nowUs) const {
  return m_everNext && nowUs - std::min(nowUs, m_nextUs) <= kTickGapUs;
}

std::uint64_t ReadUs(const Notice &notice) {
  const auto words = std::max(kReadUs, kReadBaseUs + kReadPerByteUs * notice.text.size());
  if (notice.seconds <= 0.0f)
    return words;
  return std::min(words, static_cast<std::uint64_t>(notice.seconds * 1'000'000.0f));
}

void Line::Show(std::uint64_t nowUs, const Notice &notice) {
  m_on = notice;
  m_shownUs = nowUs;
  m_freeUs = nowUs + ReadUs(notice);
}

Said Line::Push(std::uint64_t nowUs, Notice notice) {
  m_lost.clear();
  notice.saidUs = nowUs;
  // Nothing hands out what waits, or nothing is up: on the line at once.
  if (!Ticked(nowUs) || nowUs >= m_freeUs) {
    Show(nowUs, notice);
    return Said::Now;
  }
  if (notice.text == m_on.text && notice.kind == m_on.kind)
    return Said::Repeat;
  // The same notice with other words (a count, a name): in its place, on
  // the time the first one started.
  if (!notice.key.empty() && notice.key == m_on.key) {
    m_on = notice;
    m_freeUs = std::max(m_freeUs, m_shownUs + ReadUs(m_on));
    return Said::Now;
  }
  if (notice.importance > m_on.importance) {
    if (nowUs - m_shownUs < kGlanceUs)
      m_waiting.push_front(m_on);
    Show(nowUs, notice);
    return Said::Now;
  }
  for (auto &waiting : m_waiting) {
    const bool sameKey = !notice.key.empty() && notice.key == waiting.key;
    if (sameKey || (notice.text == waiting.text && notice.kind == waiting.kind)) {
      waiting = notice;
      return Said::Waits;
    }
  }
  if (m_waiting.size() >= kMost) {
    auto least =
        std::min_element(m_waiting.begin(), m_waiting.end(), [](const Notice &a, const Notice &b) {
          return a.importance < b.importance;
        });
    if (least->importance >= notice.importance)
      return Said::Dropped;
    m_lost = least->key.empty() ? least->text : least->key;
    m_waiting.erase(least);
  }
  m_waiting.push_back(std::move(notice));
  return Said::Waits;
}

std::optional<Notice> Line::Next(std::uint64_t nowUs, std::uint32_t session) {
  m_nextUs = nowUs;
  m_everNext = true;
  // Past: waited too long, or said in a session we are no longer in.
  m_stale = std::erase_if(m_waiting, [&](const Notice &waiting) {
    return nowUs - std::min(nowUs, waiting.saidUs) > kWaitUs ||
           (waiting.session != 0 && waiting.session != session);
  });
  if (m_waiting.empty() || nowUs < m_freeUs)
    return std::nullopt;
  // The most important first, each in the order it came.
  auto best =
      std::max_element(m_waiting.begin(), m_waiting.end(), [](const Notice &a, const Notice &b) {
        return a.importance < b.importance;
      });
  Notice notice = std::move(*best);
  m_waiting.erase(best);
  Show(nowUs, notice);
  return notice;
}

void Line::Clear() {
  m_waiting.clear();
  m_on = {};
  m_shownUs = m_freeUs = 0;
  m_lost.clear();
  m_stale = 0;
}
} // namespace tandem::notices
