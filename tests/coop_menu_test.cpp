// The co-op menu's rules without the game (docs/architecture/coop-menu.md):
// where Back leads, each page's entries, the status line.

#include "tandem/coop_menu.hpp"

#include <doctest/doctest.h>

#include <vector>

using namespace tandem;
using coopmenu::Action;
using coopmenu::MenuState;
using coopmenu::Page;
using V = std::vector<Action>;

TEST_CASE("coop menu: Back's page") {
  CHECK(coopmenu::Up(Page::Host) == Page::Coop);
  CHECK(coopmenu::Up(Page::Join) == Page::Coop);
  CHECK(coopmenu::Up(Page::Settings) == Page::Coop);
  CHECK(coopmenu::Up(Page::Lobby) == Page::Coop);
  CHECK(coopmenu::Up(Page::Save) == Page::Join);
  CHECK(coopmenu::Up(Page::Screen) == Page::Settings);
  CHECK(coopmenu::Up(Page::Coop) == Page::Root);
  CHECK(coopmenu::Up(Page::Root) == Page::Root);
}

TEST_CASE("coop menu: each page's entries") {
  // The root: our one entry, nothing after it (the menu's own are there).
  CHECK(coopmenu::Entries({.page = Page::Root, .problems = true}) == V{Action::OpenCoop});
  // Join and Settings: after the hosts and the rows, whatever else holds.
  CHECK(coopmenu::Entries({.page = Page::Join, .problems = true, .inGame = true}) ==
        V{Action::EnterAddress, Action::Back});
  // The host's settings lead to one's own; a guest's are its own already.
  CHECK(coopmenu::Entries({.page = Page::Settings, .inGame = true}) ==
        V{Action::ScreenPage, Action::Back});
  CHECK(coopmenu::Entries({.page = Page::Settings, .inSession = true, .hosting = true}) ==
        V{Action::ScreenPage, Action::Back});
  CHECK(coopmenu::Entries({.page = Page::Settings, .inSession = true}) == V{Action::Back});
  CHECK(coopmenu::Entries({.page = Page::Screen, .problems = true}) == V{Action::Back});
  // Public sessions: after its rows, Refresh, either menu.
  CHECK(coopmenu::Entries({.page = Page::Lobby}) == V{Action::LobbyRefresh, Action::Back});
  CHECK(coopmenu::Entries({.page = Page::Lobby, .inGame = true}) ==
        V{Action::LobbyRefresh, Action::Back});
  // Co-op off: the report only (and the settings on the Co-op page).
  CHECK(coopmenu::Entries({.page = Page::Coop, .problems = true}) ==
        V{Action::Report, Action::Settings, Action::Back});
  CHECK(coopmenu::Entries({.page = Page::Host, .problems = true, .saves = 3}) ==
        V{Action::Report, Action::Back});
  // In a game: hosting, with a code; joined; no session.
  CHECK(
      coopmenu::Entries(
          {.page = Page::Coop, .inGame = true, .inSession = true, .hosting = true, .code = true}) ==
      V{Action::Invite, Action::NewCode, Action::Public, Action::Mods, Action::Leave,
        Action::Report, Action::Settings, Action::Back});
  CHECK(
      coopmenu::Entries({.page = Page::Coop, .inGame = true, .inSession = true, .hosting = true}) ==
      V{Action::Invite, Action::Public, Action::Mods, Action::Leave, Action::Report,
        Action::Settings, Action::Back});
  CHECK(coopmenu::Entries({.page = Page::Coop, .inGame = true, .inSession = true, .code = true}) ==
        V{Action::Mods, Action::Leave, Action::Report, Action::Settings, Action::Back});
  CHECK(coopmenu::Entries({.page = Page::Coop, .inGame = true}) ==
        V{Action::HostNow, Action::JoinPage, Action::JoinAddress, Action::LobbyPage, Action::Public,
          Action::Report, Action::Settings, Action::Back});
  // Records waiting for another V: set aside, out of a session only.
  CHECK(coopmenu::Entries({.page = Page::Coop, .inGame = true, .waiting = true}) ==
        V{Action::HostNow, Action::JoinPage, Action::JoinAddress, Action::LobbyPage, Action::Public,
          Action::SetAside, Action::Report, Action::Settings, Action::Back});
  CHECK(
      coopmenu::Entries({.page = Page::Coop, .inGame = true, .inSession = true, .waiting = true}) ==
      V{Action::Mods, Action::Leave, Action::Report, Action::Settings, Action::Back});
  CHECK(coopmenu::Entries({.page = Page::Coop, .waiting = true}) ==
        V{Action::NewHost, Action::HostPage, Action::JoinPage, Action::JoinAddress,
          Action::LobbyPage, Action::Public, Action::Report, Action::Settings, Action::Back});
  // Story quests done in co-op: their list, in a game only, before the report.
  CHECK(coopmenu::Entries({.page = Page::Coop, .inGame = true, .done = true}) ==
        V{Action::HostNow, Action::JoinPage, Action::JoinAddress, Action::LobbyPage, Action::Public,
          Action::DoneCoop, Action::Report, Action::Settings, Action::Back});
  CHECK(coopmenu::Entries({.page = Page::Coop, .inGame = true, .inSession = true, .done = true}) ==
        V{Action::Mods, Action::Leave, Action::DoneCoop, Action::Report, Action::Settings,
          Action::Back});
  CHECK(coopmenu::Entries({.page = Page::Coop, .done = true}) ==
        coopmenu::Entries({.page = Page::Coop}));
  // The main menu's Co-op page.
  CHECK(coopmenu::Entries({.page = Page::Coop}) ==
        V{Action::NewHost, Action::HostPage, Action::JoinPage, Action::JoinAddress,
          Action::LobbyPage, Action::Public, Action::Report, Action::Settings, Action::Back});
  CHECK(coopmenu::Entries({.page = Page::Coop, .campaign = true, .fromMenu = true}) ==
        V{Action::ContinueCampaign, Action::NewHost, Action::HostPage, Action::JoinPage,
          Action::JoinAddress, Action::LobbyPage, Action::Public, Action::Solo, Action::Report,
          Action::Settings, Action::Back});
  // The V to play: the last V of this host first, a new one; the game's own.
  CHECK(coopmenu::Entries({.page = Page::Save, .hostKey = true, .lastV = true, .saves = 2}) ==
        V{Action::LastV, Action::NewV, Action::Continue, Action::LoadGame, Action::Back});
  CHECK(coopmenu::Entries({.page = Page::Save}) == V{Action::NewV, Action::LoadGame, Action::Back});
  // No host known (Save opened without one): no last V, whatever is found.
  CHECK(coopmenu::Entries({.page = Page::Save, .lastV = true}) ==
        V{Action::NewV, Action::LoadGame, Action::Back});
  CHECK(coopmenu::Entries({.page = Page::Host, .hostKey = true, .lastV = true, .saves = 1}) ==
        V{Action::Continue, Action::LoadGame, Action::Back});
}

TEST_CASE("coop menu: the status line") {
  CHECK(coopmenu::StatusLine(1, 0) == 0);
  CHECK(coopmenu::StatusLine(1, 5) == 1);
  CHECK(coopmenu::StatusLine(1, 3) == 2);
  CHECK(coopmenu::StatusLine(1, 1) == 2);
  CHECK(coopmenu::StatusLine(2, 0) == 3);
  CHECK(coopmenu::StatusLine(2, 3) == 4);
  CHECK(coopmenu::StatusLine(2, 4) == 5);
  CHECK(coopmenu::StatusLine(2, 5) == 6);
  CHECK(coopmenu::StatusLine(2, 1) == 7);
  CHECK(coopmenu::StatusLine(2, 2) == 7);
  CHECK(coopmenu::StatusLine(0, 3) == 8);
}

TEST_CASE("co-op menu: a recent host's row, by the relay's word or its address's probe") {
  // RecentRow(presence, reach)
  CHECK(coopmenu::RecentRow(-1, -1) == 0); // nothing known: its plain label
  CHECK(coopmenu::RecentRow(2, -1) == 1);
  CHECK(coopmenu::RecentRow(1, -1) == 2);
  CHECK(coopmenu::RecentRow(0, -1) == 3);
  CHECK(coopmenu::RecentRow(-1, 0) == 3); // its probe unanswered: offline
  CHECK(coopmenu::RecentRow(-1, 1) == 4);
}
