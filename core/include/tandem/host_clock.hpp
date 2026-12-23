#pragma once

// The host clock as a game's own threads stamp with it
// (docs/architecture/smoothing.md, "A game stamps only with its session's
// clock").
//
// The endpoint keeps the session's offset (Endpoint::HostNowUs); the game
// thread stamps what it hands the net thread with a copy of it, published
// each net pass. That copy is this session's or none: unknown until the
// session's clock is (a host: from its start; a guest: from its Welcome),
// and forgotten when a session ends or a try fails. A stamp made while it
// is unknown is 0, which the endpoint stamps as it sends; a moment of our
// own (a song's start, an explosion) is kept on our own clock and put on
// the host's where the endpoint is (HostOf). The endpoint also refuses a
// "now" stamp from outside its session's clock (Stale): one queued before
// the Welcome, or made with an earlier session's offset.

#include <atomic>
#include <cstdint>
#include <limits>

namespace tandem::clock {

// How far a game's "now" stamp may be from its session's clock: its copy of
// the offset is a net pass old, the endpoint slews its own, and a replay's
// start (a golden trace's) is read a moment after the game's.
inline constexpr std::uint64_t kStampSlackUs = 1'000'000;

// A "now" stamp (NpcStates, TrafficStates, a shot at a V, a question, a
// line) the endpoint stamps again as it sends it: none (0), one from before
// its session's clock was known (`sinceUs`: the Welcome's host time; a
// host's start), or one ahead of its clock (`hostNowUs`), each by more than
// kStampSlackUs: queued before the Welcome, or made with an earlier
// session's offset.
constexpr bool Stale(std::uint64_t stampUs, std::uint64_t sinceUs, std::uint64_t hostNowUs) {
  return stampUs == 0 || stampUs + kStampSlackUs < sinceUs || stampUs > hostNowUs + kStampSlackUs;
}

// The offset as the game's threads read it; set by the net thread only.
class HostClock {
public:
  // Each net pass: the endpoint's offset (its HostNowUs less NowUs), known
  // once the endpoint is in its session (joined) and not over.
  void Follow(bool known, std::int64_t offsetUs) {
    m_offset.store(known && offsetUs != kUnknown ? offsetUs : kUnknown);
  }
  // The session ended, a try failed, a new one begins.
  void Forget() { m_offset.store(kUnknown); }
  bool Known() const { return m_offset.load() != kUnknown; }

  // Now on the host clock, for reading what the others stamped: our own
  // clock while unknown (a host's own is its clock).
  std::uint64_t NowUs(std::uint64_t localUs) const {
    const auto offset = m_offset.load();
    return Shifted(localUs, offset == kUnknown ? 0 : offset);
  }
  // A "now" stamp for what we send: 0 while unknown (the endpoint stamps it).
  std::uint64_t StampUs(std::uint64_t localUs) const {
    const auto offset = m_offset.load();
    return offset == kUnknown ? 0 : Shifted(localUs, offset);
  }
  // A moment kept on our own clock (net::NowUs), on the host's: 0 for 0
  // (none) or while unknown.
  std::uint64_t HostOf(std::uint64_t localUs) const {
    const auto offset = m_offset.load();
    if (localUs == 0 || offset == kUnknown)
      return 0;
    const auto host = Shifted(localUs, offset);
    return host == 0 ? 1 : host;
  }

private:
  static constexpr std::int64_t kUnknown = std::numeric_limits<std::int64_t>::min();
  static std::uint64_t Shifted(std::uint64_t us, std::int64_t offset) {
    const auto shifted = static_cast<std::int64_t>(us) + offset;
    return shifted > 0 ? static_cast<std::uint64_t>(shifted) : 0;
  }
  std::atomic<std::int64_t> m_offset{kUnknown};
};

} // namespace tandem::clock
