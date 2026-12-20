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
  Lobby = 6, // Public sessions (the lobby list)
};
// Where Back (and Esc) leads: the Co-op page from Host, Join, Settings and
// Public sessions, Join from Save, the root from the rest.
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
  LobbyPage = 24,    // Public sessions
  LobbyRefresh = 25, // its Refresh
  LobbyJoin = 26,    // one of its sessions (the script's rows)
  Public = 27,       // our sessions listed or not (tandem.ini's lobby)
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
  std::int32_t saves{};
};
// The page's fixed entries in order. The Join list's recent hosts come
// before them, the Settings page's rows and the Public sessions too: the
// script's. Public sessions out of a session (a guest joins one), the
// Public session switch wherever we host or may (not as a guest).
std::vector<Action> Entries(const MenuState &state);

// The session's status line (Status-* keys): 0 HostAtLoad, 1 HostFailed, 2
// Hosting, 3 JoinAtLoad, 4 in the session, 5 Retrying, 6 JoinFailed, 7
// Connecting, 8 none. `role`, `state`: SessionStatus's.
std::int32_t StatusLine(std::int32_t role, std::int32_t state);
} // namespace tandem::coopmenu
