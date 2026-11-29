#pragma once

// The co-op menu's rules (docs/architecture/coop-menu.md): its pages, where
// Back leads, which entries a page has, the session's status line. The
// script (scripts/tandem/Coop.reds) reads the game and the session into
// these values, asks `TandemCoopRules` (plugin/src/coop_natives.cpp,
// CoopNatives.reds) and builds the list from the answers.

#include <cstdint>
#include <string_view>
#include <vector>

namespace tandem::coopmenu {
// TandemCoopPage's numbers.
enum class Page : std::int32_t { Root = 0, Coop = 1, Host = 2, Join = 3, Save = 4, Settings = 5 };
// "root", "coop", "host", "join", "save", "settings".
std::string_view PageName(Page page);
// A name not one of those: Root.
Page PageOf(std::string_view name);
// Where Back (and Esc) leads: the Co-op page from Host, Join and Settings,
// Join from Save, the root from the rest.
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
  std::int32_t saves{};
};
// The page's fixed entries in order. The Join list's recent hosts come
// before them and the Settings page's rows too: the script's.
std::vector<Action> Entries(const MenuState &state);

// The session's status line (Status-* keys): 0 HostAtLoad, 1 HostFailed, 2
// Hosting, 3 JoinAtLoad, 4 in the session, 5 Retrying, 6 JoinFailed, 7
// Connecting, 8 none. `role`, `state`: SessionStatus's.
std::int32_t StatusLine(std::int32_t role, std::int32_t state);
} // namespace tandem::coopmenu
