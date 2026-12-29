#pragma once

// The session as our game lives it (docs/architecture/coop-menu.md, the
// join's feedback): a join the co-op menu chose, watched until it is
// welcomed or given up; the host's join code on screen; who is news. The
// script (scripts/tandem/System.reds) reads the session's status into these
// values, asks `TandemSessionRules` (plugin/src/coop_natives.cpp,
// CoopNatives.reds) and does what they answer.

#include <algorithm>
#include <cstdint>
#include <optional>
#include <string>
#include <string_view>

namespace tandem::sessionrules {
// TandemStatus' role and state (natives.cpp SessionStatus).
inline constexpr std::int32_t kHost = 1, kGuest = 2;
inline constexpr std::int32_t kInSession = 3, kRetrying = 4, kFailed = 5;

// A reason no retry changes: the host refused us (another version of
// tandem, the session full, a game without Phantom Liberty), or the relay
// knows no session by that code.
bool JoinRefused(std::string_view detail);

// How a session we were in ended, by its reason (events::Ended), for what a
// guest reads once home: its scripts are made anew by the load between.
// Nothing of it a goodbye says is a lost line ("the host is gone": nothing
// heard for 5 s; the relay gone under it).
enum class End : std::int32_t { WeLeft = 0, Lost = 1, HostEnded = 2 };
End EndOf(std::string_view reason);

// What a join by code given up after its last try says (net_thread.cpp): why
// that try failed (no answer from the relay, the host silent, too many
// tries). A code nobody has is a refusal, said at its first answer; told of
// the code all the same, the player asked a friend for another when it was
// their own line that was down.
std::string_view GivenUpByCode(std::string_view last);

// What the join's watch does now, as bits (WatchJoin): the host could not
// open (said once); a join given up on the plugin's word (it stopped
// trying) or a refusal; a retry said (once per reason); the reason noted;
// a join given up after a minute of the world's time with no answer.
inline constexpr std::uint32_t kHostFailed = 1;
inline constexpr std::uint32_t kGiveUp = 2;
inline constexpr std::uint32_t kSayRetrying = 4;
inline constexpr std::uint32_t kNoteDetail = 8;
inline constexpr std::uint32_t kNoAnswer = 16;
inline constexpr float kJoinGiveUpAfter = 60.f; // seconds of the world's time since the load
// `arriving`: a join the co-op menu chose, not welcomed yet; `said`: the
// reason said last; `sinceLoad`: the world's seconds since the load.
std::uint32_t WatchJoin(std::int32_t role, std::int32_t state, bool arriving, bool hostFailSaid,
                        std::string_view detail, std::string_view said, float sinceLoad);

// A guest whose line is lost waits where it stands (session.md, "Coming back
// by itself"): in the host's world still, its own story frozen, its V's record
// written on, no load, while the net thread tries again. It ends by the
// welcome (Back), the player's leave or a host that refuses us (Over), or
// after kComeBackWithinUs. The host keeps our place longer (kPlayerGrace).
class ComeBack {
public:
  static constexpr std::uint64_t kWithinUs = 120'000'000;
  // ...with our V down: nothing tells a host whose game crashed from a line
  // lost for a moment, and a V lies through no more than this for it.
  static constexpr std::uint64_t kLyingUs = 20'000'000;
  static constexpr std::uint64_t kHeldUs = 10'000'000;
  static constexpr std::uint64_t kTryEveryUs = 1'000'000; // from one try's end to the next
  // A session we were in ended so, now: true when we wait for it (a line lost
  // or a host's game gone without a word; a goodbye is the host's choice).
  // `inHostsWorld`: the host's world applied to ours. Else (host_world off, or
  // no join's save) our own world is home already: nothing to wait in.
  bool Lost(std::string_view why, bool inHostsWorld, std::string host, std::uint64_t nowUs);
  // A try ended so: a host that says no in words ends the wait.
  void Tried(std::string_view why);
  // In the session again. A line that comes and goes: lost again within
  // kHeldUs, the same two minutes go on.
  void Back(std::uint64_t nowUs);
  void Over() { *this = {}; }
  // Our V lies down or out through this wait: kLyingUs from the loss at most.
  void Lies() { m_lies = true; }
  bool Waits(std::uint64_t nowUs) const { return !m_backUs && m_untilUs && nowUs < Until(); }
  // Seconds left (0: not waiting), and whom for.
  float Left(std::uint64_t nowUs) const;
  const std::string &Host() const { return m_host; }

private:
  std::uint64_t Until() const {
    return m_lies ? std::min(*m_untilUs, m_lostUs + kLyingUs) : *m_untilUs;
  }
  std::optional<std::uint64_t> m_untilUs, m_backUs;
  std::uint64_t m_lostUs{};
  bool m_lies{};
  std::string m_host;
};

// The host's join code on screen (ShowCode): 0 nothing, 1 the code (new
// or changed), 2 the relay's problem (no code: said once per problem).
std::int32_t CodeNotice(std::uint32_t you, bool host, std::string_view code,
                        std::string_view shownCode, std::string_view relay,
                        std::string_view shownRelay);

// A player who joins is news once we have been in the session 3 s (those
// already there when we came in are not); to a host, once it has been in
// it half a second (nobody was there before it: a mock joined 2.6 s after
// the host started, coop-code). Before that, a host's are the welcome told
// again after a save it loaded inside the session (net_thread.cpp, at once
// after its InSession): its guests did not join again.
inline constexpr float kJoinNewsAfter = 3.f;
inline constexpr float kJoinNewsHostAfter = 0.5f;
bool JoinNews(std::uint32_t you, bool host, float now, float sessionAt);

// Our world standing still in a session while the script tick runs
// (time.md, "A world that stands still"): its time (GetSimTime) does not
// move, not behind a loading screen or a menu, which stop it as they should
// (and stop our tick: its gap counts kStillStepCap at most). Nothing waiting
// for "playing" would start, and nothing said why (pair-listen-host
// 2026-12-22: a guest's arrival silent for 90 s). The script keeps how long
// it has stood (real seconds) and asks after each tick. A world slowed to
// less than kStillRunning of real time stands still too.
inline constexpr float kStillSayAfter = 5.f;   // logged
inline constexpr float kStillTellAfter = 15.f; // told to the player (degradation registry)
inline constexpr float kStillStepCap = 0.5f;
inline constexpr float kStillRunning = 0.05f;
inline constexpr std::uint32_t kStillSay = 1;
inline constexpr std::uint32_t kStillTell = 2;
inline constexpr std::uint32_t kStillRuns = 4; // it runs again after it was said
// `before`: how long it stood until this tick; `realStep` and `worldStep`:
// how far each clock went since the last tick (durations, each of its own
// clock); `held`: a loading screen, the pause menu or another menu.
float StillFor(float before, float realStep, float worldStep, bool held);
// What the step from `before` to `after` says (kStill* bits).
std::uint32_t StillNews(float before, float after);

// A stall of our own net thread (a pass long after the last: the machine
// asleep, starved) makes every connection look silent: nobody is said
// silent until it has run again for a moment to hear them (the session's
// own judgement of a dead peer waits the same way, session.cpp Poll).
class OwnStall {
public:
  static constexpr std::uint64_t kGapUs = 250'000, kSettleUs = 1'500'000;
  // One pass at `nowUs`: whether silence is believed.
  bool Judges(std::uint64_t nowUs);

private:
  std::uint64_t m_lastUs{}, m_fromUs{};
};
} // namespace tandem::sessionrules
