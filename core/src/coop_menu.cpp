#include "tandem/coop_menu.hpp"

namespace tandem::coopmenu {
Page Up(Page page) {
  if (page == Page::Host || page == Page::Join || page == Page::Settings || page == Page::Lobby)
    return Page::Coop;
  if (page == Page::Save)
    return Page::Join;
  if (page == Page::Screen)
    return Page::Settings;
  return Page::Root;
}

std::vector<Action> Entries(const MenuState &state) {
  using A = Action;
  if (state.page == Page::Root)
    return {A::OpenCoop};
  std::vector<A> out;
  if (state.page == Page::Join) {
    out.push_back(A::EnterAddress);
  } else if (state.page == Page::Lobby) {
    out.push_back(A::LobbyRefresh);
  } else if (state.page == Page::Settings) {
    // A guest's page is its own rows alone: nothing behind another entry.
    if (!state.inSession || state.hosting)
      out.push_back(A::ScreenPage);
  } else if (state.page == Page::Screen) {
  } else if (state.problems) {
    // Co-op is off: nothing to host or join, only the report.
    out.push_back(A::Report);
  } else if (state.inGame) {
    if (state.inSession) {
      if (state.hosting) {
        out.push_back(A::Invite);
        if (state.code)
          out.push_back(A::NewCode);
        out.push_back(A::Public);
      }
      out.push_back(A::Mods);
      out.push_back(A::Leave);
    } else {
      out.push_back(A::HostNow);
      out.push_back(A::JoinPage);
      out.push_back(A::JoinAddress);
      out.push_back(A::LobbyPage);
      out.push_back(A::Public);
      // Records waiting for a save that may be gone: the player's way out.
      if (state.waiting)
        out.push_back(A::SetAside);
    }
    if (state.done)
      out.push_back(A::DoneCoop);
    out.push_back(A::Report);
  } else if (state.page == Page::Coop) {
    if (state.campaign)
      out.push_back(A::ContinueCampaign);
    out.push_back(A::NewHost);
    out.push_back(A::HostPage);
    out.push_back(A::JoinPage);
    out.push_back(A::JoinAddress);
    out.push_back(A::LobbyPage);
    out.push_back(A::Public);
    if (state.fromMenu)
      out.push_back(A::Solo);
    out.push_back(A::Report);
  } else {
    // Host, Save: the V to play (a guest may make a new one).
    if (state.page == Page::Save) {
      if (state.hostKey && state.lastV)
        out.push_back(A::LastV);
      out.push_back(A::NewV);
    }
    if (state.saves > 0)
      out.push_back(A::Continue);
    out.push_back(A::LoadGame);
  }
  if (state.page == Page::Coop)
    out.push_back(A::Settings);
  out.push_back(A::Back);
  return out;
}

std::int32_t StatusLine(std::int32_t role, std::int32_t state) {
  if (role == 1) {
    if (state == 0)
      return 0;
    return state == 5 ? 1 : 2;
  }
  if (role == 2) {
    switch (state) {
    case 0:
      return 3;
    case 3:
      return 4;
    case 4:
      return 5;
    case 5:
      return 6;
    default:
      return 7;
    }
  }
  return 8;
}
std::int32_t RecentRow(std::int32_t presence, std::int32_t reach) {
  if (presence == 2)
    return 1;
  if (presence == 1)
    return 2;
  if (presence == 0 || reach == 0)
    return 3;
  return reach == 1 ? 4 : 0;
}
} // namespace tandem::coopmenu
