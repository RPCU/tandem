#pragma once

// The lobby list's rules (docs/architecture/coop-menu.md, "Public
// sessions"; the relay's side: docs/architecture/relay.md, "The lobby
// list"): what our public session tells the relay, whether a listed
// session can be joined from here and why not, and the order the page
// shows them in. The plugin walks the list (net::ListSessions) and the
// script shows what these answer (LobbyNatives.reds).

#include "tandem/relay.hpp"

#include <array>
#include <cstddef>
#include <cstdint>
#include <string>
#include <string_view>
#include <vector>

namespace tandem::lobby {
// "2.51" -> {2, 51}; "0.4.0" -> {0, 4, 0}: parts past 255, or missing, are 0.
std::array<std::uint8_t, 2> GameOf(std::string_view patch);
std::array<std::uint8_t, 3> ReleaseOf(std::string_view release);
// And back, to show: "2.51", "0.4.0".
std::string GameText(const std::array<std::uint8_t, 2> &game);
std::string ReleaseText(const std::array<std::uint8_t, 3> &release);

// A name cut to at most `bytes` bytes, at a character (never inside a UTF-8
// sequence).
std::string CutName(std::string_view name, std::size_t bytes = net::kMaxListedName);

// What our game is, against which a listed session is judged.
struct Ours {
  std::uint16_t protocol{};
  std::array<std::uint8_t, 2> game{};
  std::array<std::uint8_t, 3> release{};
};

// Our session's listing: the host's name (cut), the players in it (with
// the host) and the most it takes, our build, Phantom Liberty there.
net::RelayListing ListingOf(std::string_view name, std::size_t players, std::size_t max,
                            const Ours &ours, bool expansion);

// Whether a listed session can be joined from here (TandemLobbyFit's
// numbers): its protocol must be ours (the only hard gate between games),
// its game patch ours, Phantom Liberty there (every game needs it), a place
// free.
enum class Fit : std::int32_t {
  Joinable = 0,
  Full = 1,
  OtherVersion = 2, // another tandem protocol: their release says which
  OtherGame = 3,    // another game patch
  NoExpansion = 4,
};
Fit FitOf(const net::ListedSession &session, const Ours &ours);

// The page's rows: our own session out (its code `ownCode`), joinable ones
// first (the fuller first: a game going on, then by name, then code), then
// the others by why (full, another version, another game, no Phantom
// Liberty), then name; `most` at most.
std::vector<net::ListedSession> Arrange(std::vector<net::ListedSession> sessions, const Ours &ours,
                                        std::string_view ownCode, std::size_t most);

// A refresh asked `sinceMs` after the last one began goes ahead (each walk
// spends list requests at the relay: a page's Refresh pressed again and
// again waits out kRefreshEveryMs).
inline constexpr std::uint32_t kRefreshEveryMs = 3'000;
bool RefreshNow(bool busy, bool everDone, std::uint64_t sinceMs);
} // namespace tandem::lobby
