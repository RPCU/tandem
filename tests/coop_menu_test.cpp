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
  CHECK(coopmenu::Up(Page::More) == Page::Coop);
  CHECK(coopmenu::Up(Page::Lobby) == Page::More);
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
  CHECK(coopmenu::Entries({.page = Page::More, .problems = true}) ==
        V{Action::Report, Action::Back});
  // The main menu's Co-op page: the campaign played last first, Play solo
  // once a session was chosen.
  CHECK(coopmenu::Entries({.page = Page::Coop}) ==
        V{Action::HostPage, Action::JoinPage, Action::Settings, Action::MorePage, Action::Back});
  CHECK(coopmenu::Entries({.page = Page::Coop, .campaign = true, .fromMenu = true}) ==
        V{Action::ContinueCampaign, Action::HostPage, Action::JoinPage, Action::Solo,
          Action::Settings, Action::MorePage, Action::Back});
  // In a game: no session; hosting; joined. Leaving is last, before Back.
  CHECK(coopmenu::Entries({.page = Page::Coop, .inGame = true, .fromMenu = true}) ==
        V{Action::HostNow, Action::JoinPage, Action::Settings, Action::MorePage, Action::Back});
  CHECK(
      coopmenu::Entries(
          {.page = Page::Coop, .inGame = true, .inSession = true, .hosting = true, .code = true}) ==
      V{Action::Invite, Action::Settings, Action::MorePage, Action::Leave, Action::Back});
  CHECK(coopmenu::Entries({.page = Page::Coop, .inGame = true, .inSession = true}) ==
        V{Action::Settings, Action::MorePage, Action::Leave, Action::Back});
}

TEST_CASE("coop menu: More options has what the Co-op page leaves out") {
  CHECK(coopmenu::Entries({.page = Page::More}) ==
        V{Action::JoinAddress, Action::LobbyPage, Action::Public, Action::Report, Action::Back});
  CHECK(
      coopmenu::Entries(
          {.page = Page::More, .inGame = true, .inSession = true, .hosting = true, .code = true}) ==
      V{Action::NewCode, Action::Public, Action::Mods, Action::Report, Action::Back});
  CHECK(
      coopmenu::Entries({.page = Page::More, .inGame = true, .inSession = true, .hosting = true}) ==
      V{Action::Public, Action::Mods, Action::Report, Action::Back});
  CHECK(coopmenu::Entries({.page = Page::More, .inGame = true, .inSession = true, .code = true}) ==
        V{Action::Mods, Action::Report, Action::Back});
  // Records waiting for another V: set aside, in a game out of a session.
  CHECK(coopmenu::Entries({.page = Page::More, .inGame = true, .waiting = true}) ==
        V{Action::JoinAddress, Action::LobbyPage, Action::Public, Action::SetAside, Action::Report,
          Action::Back});
  CHECK(
      coopmenu::Entries({.page = Page::More, .inGame = true, .inSession = true, .waiting = true}) ==
      V{Action::Mods, Action::Report, Action::Back});
  CHECK(coopmenu::Entries({.page = Page::More, .waiting = true}) ==
        coopmenu::Entries({.page = Page::More}));
  // Story quests done in co-op: their list, in a game only, before the report.
  CHECK(coopmenu::Entries({.page = Page::More, .inGame = true, .inSession = true, .done = true}) ==
        V{Action::Mods, Action::DoneCoop, Action::Report, Action::Back});
  CHECK(coopmenu::Entries({.page = Page::More, .done = true}) ==
        coopmenu::Entries({.page = Page::More}));
}

TEST_CASE("coop menu: no page of fixed entries goes past the screen") {
  // Every state at once (11 rows went past the pause menu's screen).
  for (int bits = 0; bits < 1 << 10; ++bits) {
    const auto on = [&](int bit) { return (bits >> bit & 1) != 0; };
    MenuState state{.problems = on(0),
                    .inGame = on(1),
                    .inSession = on(2),
                    .hosting = on(3),
                    .code = on(4),
                    .campaign = on(5),
                    .fromMenu = on(6),
                    .waiting = on(7),
                    .done = on(8),
                    .saves = on(9) ? 3 : 0};
    for (const auto page : {Page::Coop, Page::Host, Page::More}) {
      state.page = page;
      const auto entries = coopmenu::Entries(state);
      CHECK(entries.size() <= (page == Page::Coop ? 7u : 8u));
      CHECK(entries.back() == Action::Back);
    }
  }
}

TEST_CASE("coop menu: the game to host, the V to play") {
  // The V to play: the last V of this host first, a new one; the game's own.
  CHECK(coopmenu::Entries({.page = Page::Save, .hostKey = true, .lastV = true, .saves = 2}) ==
        V{Action::LastV, Action::NewV, Action::Continue, Action::LoadGame, Action::Back});
  CHECK(coopmenu::Entries({.page = Page::Save}) == V{Action::NewV, Action::LoadGame, Action::Back});
  // No host known (Save opened without one): no last V, whatever is found.
  CHECK(coopmenu::Entries({.page = Page::Save, .lastV = true}) ==
        V{Action::NewV, Action::LoadGame, Action::Back});
  // Every way to host on one page, a new game last.
  CHECK(coopmenu::Entries({.page = Page::Host, .hostKey = true, .lastV = true, .saves = 1}) ==
        V{Action::Continue, Action::LoadGame, Action::NewHost, Action::Back});
  CHECK(coopmenu::Entries({.page = Page::Host}) ==
        V{Action::LoadGame, Action::NewHost, Action::Back});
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

TEST_CASE("co-op menu: a join by code goes on once the relay knows it, or says nothing") {
  CHECK(coopmenu::JoinStep(-1, 0.f) == 0); // asked
  CHECK(coopmenu::JoinStep(-1, coopmenu::kCodeWait) == 1);
  CHECK(coopmenu::JoinStep(1, 0.f) == 1);
  CHECK(coopmenu::JoinStep(2, 0.f) == 1);
  CHECK(coopmenu::JoinStep(0, 0.f) == 2); // no session has it: nothing loads
  CHECK(coopmenu::JoinStep(0, 60.f) == 2);
}

TEST_CASE("co-op menu: a setting's next choice") {
  CHECK(coopmenu::ChoiceStep(1, 4, true, false) == 2);
  CHECK(coopmenu::ChoiceStep(1, 4, false, false) == 0);
  // The ends hold with left and right, a click goes round.
  CHECK(coopmenu::ChoiceStep(3, 4, true, false) == 3);
  CHECK(coopmenu::ChoiceStep(0, 4, false, false) == 0);
  CHECK(coopmenu::ChoiceStep(3, 4, true, true) == 0);
  CHECK(coopmenu::ChoiceStep(0, 0, true, true) == 0);
}
