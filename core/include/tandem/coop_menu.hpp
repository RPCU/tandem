#pragma once

// The co-op menu's rules (docs/architecture/coop-menu.md): where Back
// leads, which entries a page has, the session's status line. The
// script (scripts/tandem/Coop.reds) reads the game and the session into
// these values, asks `TandemCoopRules` (plugin/src/coop_natives.cpp,
// CoopNatives.reds) and builds the list from the answers.

#include <cstdint>
#include <vector>

namespace tandem::coopmenu {
// TandemCoopPage's numbers.
enum class Page : std::int32_t {
  Root = 0,
  Coop = 1,
  Host = 2,
  Join = 3,
  Save = 4,
  Settings = 5,
  Lobby = 6,  // Public sessions (the lobby list)
  Screen = 7, // the settings that only change one's own name and screen
  More = 8,   // what is rarely needed: addresses, public sessions, reports
};
// Where Back (and Esc) leads: the Co-op page from Host, Join, Settings and
// More options, Join from Save, Settings from Screen, More options from
// Public sessions, the root from the rest.
Page Up(Page page);

// TandemCoopAction's numbers.
enum class Action : std::int32_t {
  OpenCoop = 0,
  Back = 1,
  HostPage = 2,
  JoinPage = 3,
  EnterAddress = 4,
  JoinRecent = 5,
  Continue = 6,
  LoadGame = 7,
  Solo = 8,
  HostNow = 9,
  Invite = 10,
  Leave = 11,
  Recorder = 12,
  Settings = 13,
  Setting = 14,
  Report = 15,
  NewCode = 16,
  JoinAddress = 17,
  Mods = 18,
  NewHost = 19,
  NewV = 20,
  ContinueCampaign = 21,
  LastV = 22,
  SetAside = 23,
  DoneCoop = 24,     // the pause menu: the story quests done in co-op (carry::DoneInCoop)
  LobbyPage = 25,    // Public sessions
  LobbyRefresh = 26, // its Refresh
  LobbyJoin = 27,    // one of its sessions (the script's rows)
  Public = 28,       // our sessions listed or not (tandem.ini's lobby)
  ScreenPage = 29,   // the settings page's Name and screen
  MorePage = 30,     // More options
  JoinCopied = 31,   // the Join list's first: a code found in the clipboard (the script's row)
  LobbyMore = 32,    // Public sessions' next six (the script's row)
};

struct MenuState {
  Page page{};
  bool problems{};  // a startup check failed: co-op is off
  bool inGame{};    // the pause menu (a world is loaded)
  bool inSession{}; // in a session now
  bool hosting{};   // the session's role is host
  bool code{};      // the relay gave us a join code
  bool campaign{};  // a co-op campaign was played last (its save is known)
  bool fromMenu{};  // the session was chosen in the co-op menu (Solo goes back)
  bool hostKey{};   // the Save page knows its host (a recent host's key)
  bool lastV{};     // the V that host was last joined with is known
  bool waiting{};   // co-op records wait for another V (vrecord::Waiting): SetAside
  bool done{};      // our V's ledger has story quests done in co-op (DoneCoop)
  std::int32_t saves{};
};
// The page's fixed entries in order. The Join list's recent hosts come
// before them, the Settings page's rows and the Public sessions too: the
// script's. The Co-op page holds what a player comes for, at most 7 entries
// with Back (11 rows went past the pause menu's screen); the rest is behind
// More options, the bug report too while co-op works. Public sessions out
// of a session (a guest joins one), the Public session switch wherever we
// host or may (not as a guest).
std::vector<Action> Entries(const MenuState &state);

// The session's status line (Status-* keys): 0 HostAtLoad, 1 HostFailed, 2
// Hosting, 3 JoinAtLoad, 4 in the session, 5 Retrying, 6 JoinFailed, 7
// Connecting, 8 none. `role`, `state`: SessionStatus's.
std::int32_t StatusLine(std::int32_t role, std::int32_t state);

// A recent host's row on the Join list: 0 its plain label, 1 joinable by
// its ID, 2 online but not open to a join by it, 3 offline, 4 online (an
// address host's probe answered). `presence`: the relay's word on its ID
// (-1 none, 0 offline, 1 online, 2 joinable); `reach`: its address's probe
// when it has no ID and no code (-1 none, 0 unanswered, 1 answered). An
// unanswered probe is offline: picking it loads nothing.
std::int32_t RecentRow(std::int32_t presence, std::int32_t reach);
// What the menu does with a join by code once a V, or the join, is picked
// (JoinStep), by what the relay said of the code (`state`: net::CodeState, -1
// not answered yet; `waited`: seconds since it was asked): 0 wait for it, 1
// go on, 2 say that no game has it and ask again. A relay that says nothing
// holds nobody: the join itself then says what is wrong, in words.
inline constexpr float kCodeWait = 4.f;
std::int32_t JoinStep(std::int32_t state, float waited);
// A setting's next choice of `count` from `index`, up or down: past the last
// or before the first, round again (`round`, a click) or where it is.
std::int32_t ChoiceStep(std::int32_t index, std::int32_t count, bool up, bool round);
// Recent hosts shown at most, the latest: with a copied code before them, a
// code to type and Back after, the list stays on the screen.
inline constexpr std::int32_t kRecentShown = 6;
} // namespace tandem::coopmenu
