#include "perf.hpp"

#include "log.hpp"
#include "tandem/session.hpp"

#include <algorithm>
#include <format>
#include <functional>
#include <string_view>
#include <tuple>
#include <utility>
#include <vector>

namespace tandem::plugin {
namespace {
constexpr const char *kWorkNames[] = {"controller", "pose read",     "pose write",    "net pass",
                                      "log write",  "v record text", "v record write"};
static_assert(std::size(kWorkNames) == static_cast<std::size_t>(Work::Count));
} // namespace

Perf &Perf::Get() {
  static Perf perf;
  // The first report's rates are over the time since the first use (they
  // were over 1 s: "5061/s" for a minute's ticks, 2026-11-26).
  [[maybe_unused]] static const bool started = (perf.m_reportedUs.store(net::NowUs()), true);
  return perf;
}

void Perf::Slot::Add(std::uint64_t value) {
  us.fetch_add(value, std::memory_order_relaxed);
  count.fetch_add(1, std::memory_order_relaxed);
  auto max = maxUs.load(std::memory_order_relaxed);
  while (value > max && !maxUs.compare_exchange_weak(max, value, std::memory_order_relaxed)) {
  }
}

float Perf::TickUs() const {
  return m_tickStartUs ? static_cast<float>(net::NowUs() - m_tickStartUs) : 0.f;
}

void Perf::Mark(int section) {
  const auto now = net::NowUs();
  if (m_section >= 0 && static_cast<std::size_t>(m_section) < kTickSectionCount) {
    const auto i = static_cast<std::size_t>(m_section);
    m_tickUs[i] += now - m_sectionStartUs;
    m_tickMarked[i] = true;
  }
  if (section == 0) {
    if (m_tickStartUs)
      EndTick(now, false); // the last tick never said its end: its sections only
    m_tickStartUs = now;
  }
  if (section < 0 && m_tickStartUs)
    EndTick(now, true);
  m_section = section;
  m_sectionStartUs = now;
}

void Perf::Note(TickNote note, std::int32_t value) {
  if (const auto i = static_cast<std::size_t>(note); i < m_notes.size())
    m_notes[i] = value;
}

void Perf::EndTick(std::uint64_t now, bool ended) {
  const auto tickUs = now - m_tickStartUs;
  m_tickStartUs = 0;
  for (std::size_t i = 0; i < kTickSectionCount; ++i)
    if (m_tickMarked[i])
      m_sections[i].Add(m_tickUs[i]);
  if (ended) {
    m_tick.Add(tickUs);
    if (m_slowTicks && tickUs >= kSlowTickUs) {
      if (m_slowLoggedUs && now - m_slowLoggedUs < 1'000'000) {
        ++m_slowSkipped;
      } else {
        // Its slowest section, then each npc part it ran ("npcs" is their
        // first part: levels, regions' events, hits, animation events).
        std::size_t worst = 0;
        for (std::size_t i = 1; i < kTickSectionCount; ++i)
          if (m_tickUs[i] > m_tickUs[worst])
            worst = i;
        const auto ms = [](std::uint64_t us) { return static_cast<double>(us) / 1000.0; };
        std::string parts;
        for (std::size_t i = 0; i < kTickSectionCount; ++i) {
          const std::string_view name = kTickSections[i];
          // (Any other section once it took 0.3 ms: the scans of a few seconds.)
          if (m_tickMarked[i] && (name == "npcs" || name.starts_with("npc ") ||
                                  name.starts_with("puppets") || m_tickUs[i] >= 300))
            parts += std::format("{}{} {:.2f}", parts.empty() ? "" : ", ", name, ms(m_tickUs[i]));
        }
        const auto note = [this](TickNote n) { return m_notes[static_cast<std::size_t>(n)]; };
        log::Always("perf: slow tick {:.2f} ms, slowest section {} {:.2f} ms; npc parts: {}; "
                    "admitted {} of {} tried, around {}, attached {}, known {}, listed {}, "
                    "scaled {}, sampled {} ({} whole), sliced {}, urgent {}, round {}; {} slow "
                    "tick(s) not logged before",
                    ms(tickUs), kTickSections[worst], ms(m_tickUs[worst]),
                    parts.empty() ? "none" : parts, note(TickNote::Admitted), note(TickNote::Tried),
                    note(TickNote::Around), note(TickNote::Attached), note(TickNote::Known),
                    note(TickNote::Listed), note(TickNote::Scaled), note(TickNote::Sampled),
                    note(TickNote::FullReads), note(TickNote::Sliced), note(TickNote::Urgent),
                    note(TickNote::RoundPhase), m_slowSkipped);
        m_slowLoggedUs = now;
        m_slowSkipped = 0;
      }
    }
  }
  m_tickUs.fill(0);
  m_tickMarked.fill(false);
  m_notes.fill(-1);
}

void Perf::Add(Work work, std::uint64_t us) { m_work[static_cast<std::size_t>(work)].Add(us); }

Perf::Scope::Scope(Work work) : m_work(work), m_startUs(net::NowUs()) {}
Perf::Scope::~Scope() { Perf::Get().Add(m_work, net::NowUs() - m_startUs); }

std::string Perf::Report() {
  const auto now = net::NowUs();
  const auto last = m_reportedUs.exchange(now);
  const double s = last && now > last ? static_cast<double>(now - last) / 1e6 : 1.0;
  const auto take = [](Slot &slot) {
    return std::tuple{slot.us.exchange(0), slot.count.exchange(0), slot.maxUs.exchange(0)};
  };
  std::string out;
  const auto [tickUs, ticks, tickMax] = take(m_tick);
  if (ticks)
    out = std::format("script tick {:.3f} ms mean, {:.2f} ms max, {:.0f}/s",
                      static_cast<double>(tickUs) / static_cast<double>(ticks) / 1000.0,
                      static_cast<double>(tickMax) / 1000.0, static_cast<double>(ticks) / s);
  else
    out = "no script tick";
  // The costliest sections, by mean per tick.
  std::vector<std::pair<double, std::string>> sections;
  // The section whose slowest tick was the slowest: a freeze a few times a
  // minute hides in the means (the command section's 116 to 280 ms, 2026-12-23).
  std::uint64_t worstUs = 0;
  std::size_t worst = 0;
  for (std::size_t i = 0; i < kTickSectionCount; ++i) {
    const auto [us, count, max] = take(m_sections[i]);
    if (count && max > worstUs) {
      worstUs = max;
      worst = i;
    }
    if (count && ticks)
      sections.emplace_back(
          static_cast<double>(us) / static_cast<double>(ticks),
          std::format("{} {:.3f} (max {:.2f})", kTickSections[i],
                      static_cast<double>(us) / static_cast<double>(ticks) / 1000.0,
                      static_cast<double>(max) / 1000.0));
  }
  std::ranges::sort(sections, std::greater<>{});
  if (!sections.empty()) {
    // Those of 5 us and more, the rest as one: six named left 2 ms of a 6 ms
    // tick to nobody (2026-12-26).
    out += "; sections (ms a tick):";
    double rest = 0;
    bool first = true;
    for (const auto &[us, text] : sections) {
      if (us < 5.0) {
        rest += us;
        continue;
      }
      out += std::format("{} {}", first ? "" : ",", text);
      first = false;
    }
    if (rest > 0)
      out += std::format("{} the rest {:.3f}", first ? "" : ",", rest / 1000.0);
  }
  if (worstUs)
    out += std::format("; slowest: {} {:.2f} ms", kTickSections[worst],
                       static_cast<double>(worstUs) / 1000.0);
  std::string work;
  for (std::size_t i = 0; i < static_cast<std::size_t>(Work::Count); ++i) {
    const auto [us, count, max] = take(m_work[i]);
    if (count)
      work += std::format("{}{} {:.1f} us x {:.0f}/s (max {:.2f} ms)", work.empty() ? "" : ", ",
                          kWorkNames[i], static_cast<double>(us) / static_cast<double>(count),
                          static_cast<double>(count) / s, static_cast<double>(max) / 1000.0);
  }
  if (!work.empty())
    out += "; native: " + work;
  return out;
}
} // namespace tandem::plugin
