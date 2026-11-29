#include "tandem/coop_menu.hpp"

namespace tandem::coopmenu {
std::string_view PageName(Page page) {
  switch (page) {
  case Page::Coop:
    return "coop";
  case Page::Host:
    return "host";
  case Page::Join:
    return "join";
  case Page::Save:
    return "save";
  case Page::Settings:
    return "settings";
  default:
    return "root";
  }
}

Page PageOf(std::string_view name) {
  if (name == "coop")
    return Page::Coop;
  if (name == "host")
    return Page::Host;
  if (name == "join")
    return Page::Join;
  if (name == "save")
    return Page::Save;
  if (name == "settings")
    return Page::Settings;
  return Page::Root;
}

Page Up(Page page) {
  if (page == Page::Host || page == Page::Join || page == Page::Settings)
    return Page::Coop;
  if (page == Page::Save)
    return Page::Join;
  return Page::Root;
}

std::vector<Action> Entries(const MenuState &state) {
  using A = Action;
  if (state.page == Page::Root)
    return {A::OpenCoop};
  std::vector<A> out;
  if (state.page == Page::Join) {
    out.push_back(A::EnterAddress);
  } else if (state.page == Page::Settings) {
  } else if (state.problems) {
    // Co-op is off: nothing to host or join, only the report.
    out.push_back(A::Report);
  } else if (state.inGame) {
    if (state.inSession) {
      if (state.hosting) {
        out.push_back(A::Invite);
        if (state.code)
          out.push_back(A::NewCode);
      }
      out.push_back(A::Mods);
      out.push_back(A::Leave);
    } else {
      out.push_back(A::HostNow);
      out.push_back(A::JoinPage);
      out.push_back(A::JoinAddress);
    }
    out.push_back(A::Report);
  } else if (state.page == Page::Coop) {
    if (state.campaign)
      out.push_back(A::ContinueCampaign);
    out.push_back(A::NewHost);
    out.push_back(A::HostPage);
    out.push_back(A::JoinPage);
    out.push_back(A::JoinAddress);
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
} // namespace tandem::coopmenu
