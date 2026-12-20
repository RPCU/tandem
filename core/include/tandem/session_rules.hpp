#pragma once

// The session as our game lives it (docs/architecture/coop-menu.md, the
// join's feedback): a join the co-op menu chose, watched until it is
// welcomed or given up; the host's join code on screen; who is news. The
// script (scripts/tandem/System.reds) reads the session's status into these
// values, asks `TandemSessionRules` (plugin/src/coop_natives.cpp,
// CoopNatives.reds) and does what they answer.

#include <cstddef>
#include <cstdint>
#include <string_view>

namespace tandem::sessionrules {
// TandemStatus' role and state (natives.cpp SessionStatus).
inline constexpr std::int32_t kHost = 1, kGuest = 2;
inline constexpr std::int32_t kInSession = 3, kRetrying = 4, kFailed = 5;

// A reason no retry changes: the host refused us (another version of
// tandem, the session full, a game without Phantom Liberty), or the relay
// knows no session by that code.
bool JoinRefused(std::string_view detail);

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

// Host migration (session.md, "Host migration"): of the guests present (not
// away) that can host (a card with a port), the heir: one every other can
// reach through the relay (a host ID) first, then one reached directly (an
// address the host's link sees), the lowest id within each; 0 when none can.
struct HeirCandidate {
  std::uint8_t id{};
  bool canHost{}; // its card has a port
  bool relayed{}; // its card has a host ID
  bool direct{};  // the host reaches it directly (not through a relay)
};
std::uint8_t Heir(const HeirCandidate *candidates, std::size_t count);
} // namespace tandem::sessionrules
