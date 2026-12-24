#pragma once

// Who gives no sign, said once (session.md, "Silent"): the pass of whoever
// runs an Endpoint, the plugin's net thread and the simulated games alike.

#include "tandem/protocol.hpp"
#include "tandem/session_rules.hpp"

#include <cstdint>
#include <vector>

namespace tandem {
class Endpoint;

class SilentWatch {
public:
  struct News {
    std::vector<proto::PlayerId> silent, heard; // since the last pass
    bool Any() const { return !silent.empty() || !heard.empty(); }
  };

  // One pass at `nowUs`: who is newly silent of `silent`
  // (Endpoint::SilentPlayers), who no longer is. While our own thread's
  // stall makes everyone look silent (sessionrules::OwnStall) nobody is
  // added, and one already said stays said.
  News Look(std::uint64_t nowUs, const std::vector<proto::PlayerId> &silent);
  // The same of an endpoint's players; a host's other guests are told
  // (Endpoint::TellSilent; from a guest it says nothing).
  News Pass(Endpoint &endpoint, std::uint64_t nowUs);
  // The session ended: nobody is waited for.
  News End();
  // Who is said silent now.
  const std::vector<proto::PlayerId> &Said() const { return m_said; }

private:
  sessionrules::OwnStall m_stall;
  std::vector<proto::PlayerId> m_said;
};
} // namespace tandem
