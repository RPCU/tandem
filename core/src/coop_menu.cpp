#include "tandem/coop_menu.hpp"

#include <algorithm>

namespace tandem::coopmenu {
Page Up(Page page) {
  switch (page) {
  case Page::Host:
  case Page::Join:
  case Page::Settings:
  case Page::More:
    return Page::Coop;
  case Page::Save:
    return Page::Join;
  case Page::Screen:
    return Page::Settings;
  case Page::Lobby:
    return Page::More;
  default:
    return Page::Root;
  }
}

namespace {
using A = Action;

// The Co-op page: play together, or, in a session, bring someone in or leave.
void CoopEntries(const MenuState &state, std::vector<A> &out) {
  if (state.inSession) {
    if (state.hosting)
      out.push_back(A::Invite);
    out.insert(out.end(), {A::Settings, A::MorePage, A::Leave});
    return;
  }
  if (state.inGame) {
    out.push_back(A::HostNow);
  } else {
    if (state.campaign)
      out.push_back(A::ContinueCampaign);
    out.push_back(A::HostPage);
  }
  out.push_back(A::JoinPage);
  if (state.fromMenu && !state.inGame)
    out.push_back(A::Solo);
  out.insert(out.end(), {A::Settings, A::MorePage});
}

void MoreEntries(const MenuState &state, std::vector<A> &out) {
  if (!state.inSession)
    out.insert(out.end(), {A::JoinAddress, A::LobbyPage, A::Public});
  if (state.inSession && state.hosting) {
    if (state.code)
      out.push_back(A::NewCode);
    out.push_back(A::Public);
  }
  if (state.inSession)
    out.push_back(A::Mods);
  // Records waiting for a save that may be gone: the player's way out.
  if (state.inGame && !state.inSession && state.waiting)
    out.push_back(A::SetAside);
  if (state.inGame && state.done)
    out.push_back(A::DoneCoop);
  out.push_back(A::Report);
}
} // namespace

std::vector<Action> Entries(const MenuState &state) {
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
    if (state.page == Page::Coop)
      out.push_back(A::Settings);
  } else if (state.page == Page::Coop) {
    CoopEntries(state, out);
  } else if (state.page == Page::More) {
    MoreEntries(state, out);
  } else {
    // The game to host, or the V to join with (a guest may make a new one):
    // this host's last first, then the game's own.
    if (state.page == Page::Save) {
      if (state.hostKey && state.lastV)
        out.push_back(A::LastV);
      out.push_back(A::NewV);
    }
    if (state.saves > 0)
      out.push_back(A::Continue);
    out.push_back(A::LoadGame);
    if (state.page == Page::Host)
      out.push_back(A::NewHost);
  }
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
std::int32_t JoinStep(std::int32_t state, float waited) {
  if (state == 0)
    return 2;
  return state < 0 && waited < kCodeWait ? 0 : 1;
}

std::int32_t ChoiceStep(std::int32_t index, std::int32_t count, bool up, bool round) {
  if (count <= 0)
    return 0;
  const auto next = index + (up ? 1 : -1);
  return round ? (next + count) % count : std::clamp(next, 0, count - 1);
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
