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

#include <algorithm>
#include <atomic>
#include <cmath>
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

// The moment of a game's frame on our own clock: the last frame's plus this
// frame's own step (the engine's, which its world and every body in it moved
// by), steered toward the clock as read now by kSteer of the difference, at
// most kMostSteer of the step; past kJumpUs, the clock's. Read at the call,
// our clock is late by however long the frame had run (0 to 8 ms): a car
// stamped or drawn by it moved by the engine's step but its moments by that
// step plus the difference of two such delays, its speed 1.5 to 3 m/s off
// from frame to frame at 14 m/s (ride passes on anya, 2026-12-23). Steered,
// the moment keeps a constant share of that delay and its jitter averages
// out (docs/architecture/smoothing.md, "A frame's moment").
class FrameMoment {
public:
  static constexpr double kSteer = 0.02;
  static constexpr double kMostSteer = 0.015;
  static constexpr std::uint64_t kJumpUs = 250'000;

  // A frame begins: `stepUs` its own step (0 on a game's first), `clockUs`
  // our clock read now. The frame's moment.
  std::uint64_t Frame(std::uint64_t stepUs, std::uint64_t clockUs) {
    if (!m_have) {
      m_have = true;
      m_us = clockUs;
      return m_us;
    }
    const double ahead = static_cast<double>(m_us) + static_cast<double>(stepUs);
    const double off = static_cast<double>(clockUs) - ahead;
    if (off > static_cast<double>(kJumpUs) || -off > static_cast<double>(kJumpUs)) {
      ++m_jumps;
      m_us = clockUs;
      return m_us;
    }
    const double most = kMostSteer * static_cast<double>(stepUs);
    const double moved = ahead + std::clamp(kSteer * off, -most, most);
    m_us = moved > 0.0 ? static_cast<std::uint64_t>(moved + 0.5) : 0;
    return m_us;
  }
  std::uint64_t Us() const { return m_us; }
  bool Have() const { return m_have; }
  std::uint32_t Jumps() const { return m_jumps; }

private:
  std::uint64_t m_us{};
  bool m_have{};
  std::uint32_t m_jumps{};
};

// The moment a body is drawn or read at by any update of an engine frame,
// whatever its stage or thread. Once our tick noted this engine frame: the
// frame's moment (FrameMoment). Before our tick in the next frame (the
// movement controllers and the pose reads and writes run in the Buckets
// group, our tick in PostBuckets: research/engine/re.md §13.229): the last
// moment plus this frame's step, unknown until our tick. Two guesses of it,
// each graded at the tick by the moment then noted: the last frame's step
// (right while frames are even, a frame cap's: wrong by the difference of
// two steps), and our clock read at the frame's first such call less how far
// such a read runs ahead of the frame's moment (right while those reads keep
// their place in the frame). Mixed by their errors, each weighted by the
// other's mean square (kLearn), the read's from a quarter step off: none
// switched to at once. 0 (the clock read
// at the call) before the first tick and its step, or when our tick missed
// frames (a pause menu, a loading screen). Every call of a frame the same: a body's step
// from one frame to the next is the engine's, not the difference of two
// reads of the clock 0 to 8 ms late. Not thread-safe: the caller locks.
class AheadMoment {
public:
  static constexpr double kLearn = 1.0 / 16;
  static constexpr std::uint64_t kUngradedUs = 50'000; // a guess off by more: not graded

  // Our tick in engine frame `frame`: the moment FrameMoment gave, its step.
  void Noted(std::uint64_t frame, std::uint64_t momentUs, std::uint64_t stepUs) {
    if (m_guessFrame == frame && m_notedUs != 0 && frame == m_frame + 1) {
      const double truth = static_cast<double>(momentUs);
      const double byStep = static_cast<double>(m_notedUs + m_stepUs) - truth;
      const double lead = static_cast<double>(m_readUs) - truth;
      const double byRead = lead - m_lead;
      const double most = static_cast<double>(kUngradedUs);
      if (m_graded == 0) {
        // The read trusted by what it shows, from none: a quarter step off.
        m_lead = lead;
        m_byReadSq = 0.0625 * static_cast<double>(stepUs) * static_cast<double>(stepUs);
        ++m_graded;
      } else if (std::abs(byStep) <= most && std::abs(byRead) <= most) {
        m_byStepSq += (byStep * byStep - m_byStepSq) * kLearn;
        m_byReadSq += (byRead * byRead - m_byReadSq) * kLearn;
        m_lead += byRead * kLearn;
        ++m_graded;
      } else if (std::abs(byStep) <= most) {
        m_lead = lead; // the reads moved in their frame: their place learnt anew
      }
      // Else a hitch or the moment's jump (FrameMoment::kJumpUs): no guess's
      // fault, graded it would sway the mix for seconds.
    }
    m_frame = frame;
    m_notedUs = momentUs;
    m_stepUs = stepUs;
  }

  // An update of engine frame `frame`, our clock reading `nowUs`: the moment
  // to draw for, 0 when none fits.
  std::uint64_t At(std::uint64_t frame, std::uint64_t nowUs) {
    if (m_notedUs == 0)
      return 0;
    if (frame == m_frame)
      return m_notedUs;
    if (frame != m_frame + 1 || m_stepUs == 0)
      return 0; // frames missed, or no step known yet (a game's first frame)
    if (m_guessFrame == frame)
      return m_guessUs;
    const double noted = static_cast<double>(m_notedUs);
    const double step = static_cast<double>(m_stepUs);
    double guess = noted + step;
    if (m_graded > 0) {
      const double byRead =
          std::clamp(static_cast<double>(nowUs) - m_lead, noted + 0.5 * step, noted + 2.0 * step);
      const double both = m_byStepSq + m_byReadSq;
      const double onStep = both > 0.0 ? m_byReadSq / both : 1.0;
      guess = onStep * guess + (1.0 - onStep) * byRead;
    }
    m_guessFrame = frame;
    m_readUs = nowUs;
    m_guessUs = std::max(static_cast<std::uint64_t>(guess + 0.5), m_notedUs + 1);
    return m_guessUs;
  }

  // The share of the last step in the guess (1 until graded), for a log.
  double OnStep() const {
    const double both = m_byStepSq + m_byReadSq;
    return m_graded > 0 && both > 0.0 ? m_byReadSq / both : 1.0;
  }

private:
  std::uint64_t m_frame{}, m_notedUs{}, m_stepUs{};
  std::uint64_t m_guessFrame{~std::uint64_t{0}}, m_guessUs{}, m_readUs{};
  double m_lead{}, m_byStepSq{}, m_byReadSq{};
  std::uint32_t m_graded{};
};

} // namespace tandem::clock
