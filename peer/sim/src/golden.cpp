#include "tandem/sim/golden.hpp"
#include "tandem/sim/referee.hpp"

#include <format>
#include <map>
#include <memory>
#include <set>

namespace tandem::sim {
namespace p = tandem::proto;

std::vector<std::pair<std::string, bool>> EndpointRecords(const Endpoint &h, const Endpoint &g) {
  std::vector<std::pair<std::string, bool>> out;
  const auto hostId = h.You();
  // Each boss the guest is shown, as its owner said it.
  bool bosses = true;
  for (const auto &[npc, state] : h.BossStates())
    if (g.SharedNpcs().contains(npc)) {
      const auto it = g.BossStates().find(npc);
      bosses = bosses && it != g.BossStates().end() && it->second == state;
    }
  for (const auto &[npc, state] : g.BossStates())
    bosses = bosses && h.BossStates().contains(npc);
  out.emplace_back("the bosses' states", bosses);
  // The device record (its digest heals a guest's copy; a host's own save
  // load puts it right: devices::Anew, DeviceSet).
  out.emplace_back("the device record", h.Devices().Digest() == g.Devices().Digest());
  // Where moved props came to rest (the world digest's share of it).
  out.emplace_back("the props' rests", h.Props().Digest() == g.Props().Digest());
  // The session's rules and level, the dead vendors: the host's word.
  out.emplace_back("the session's rules", h.Rules() == g.Rules());
  out.emplace_back("the session's level", h.SessionLevel() == g.SessionLevel());
  out.emplace_back("the dead vendors", h.DeadVendors() == g.DeadVendors());
  // Each player's kept word (presence.md, garage.md, comms.md, police.md...)
  // as its own game keeps it and the other has it: compared where the
  // player's own endpoint keeps its own.
  const auto players = [&](const std::string &what, const auto &of) {
    bool same = true;
    for (const auto &[owner, other] : {std::pair{&h, &g}, std::pair{&g, &h}}) {
      const auto &mine = of(*owner);
      const auto it = mine.find(owner->You());
      if (it == mine.end())
        continue; // its endpoint does not keep its own
      const auto &theirs = of(*other);
      const auto there = theirs.find(owner->You());
      same = same && there != theirs.end() && there->second == it->second;
    }
    out.emplace_back(what, same);
  };
  players("the players' presence", [](const Endpoint &e) -> auto & { return e.Presences(); });
  players("the players' status visuals",
          [](const Endpoint &e) -> auto & { return e.StatusVisualsOf(); });
  players("the players' car lending", [](const Endpoint &e) -> auto & { return e.CarLends(); });
  players("the players' car paint", [](const Endpoint &e) -> auto & { return e.CarPaints(); });
  players("the players' degradations",
          [](const Endpoint &e) -> auto & { return e.Degradations(); });
  players("the players' heat", [](const Endpoint &e) -> auto & { return e.Heats(); });
  players("the players' links", [](const Endpoint &e) -> auto & { return e.CommsLinks(); });
  players("the players' waypoints", [](const Endpoint &e) -> auto & { return e.Waypoints(); });
  players("the players' activities", [](const Endpoint &e) -> auto & { return e.Activities(); });
  // Each V's life and flags, none said being up (a game keeps no "up" of a
  // V it knows nothing of, nor a repeat's revision: the whole Vitals
  // differed in 13 real sessions where both games showed the same life).
  {
    const auto lifeOf = [](const Endpoint &e, p::PlayerId player) {
      const auto it = e.Lives().find(player);
      return it == e.Lives().end() ? std::pair{p::Life::Up, std::uint8_t{0}}
                                   : std::pair{it->second.life, it->second.flags};
    };
    out.emplace_back("the players' lives", lifeOf(h, hostId) == lifeOf(g, hostId) &&
                                               lifeOf(h, g.You()) == lifeOf(g, g.You()));
  }
  // Each NPC the guest is shown: its records as its owner keeps them.
  const auto npcs = [&](const std::string &what, const auto &of) {
    bool same = true;
    const auto &ours = of(h);
    const auto &theirs = of(g);
    for (const auto &[npc, value] : ours)
      if (g.SharedNpcs().contains(npc) && h.NpcOwner(npc) == hostId) {
        const auto it = theirs.find(npc);
        same = same && it != theirs.end() && it->second == value;
      }
    for (const auto &[npc, value] : theirs)
      same = same && (ours.contains(npc) || !h.SharedNpcs().contains(npc));
    out.emplace_back(what, same);
  };
  npcs("the NPCs' levels", [](const Endpoint &e) -> auto & { return e.NpcLevels(); });
  npcs("the NPCs' scales", [](const Endpoint &e) -> auto & { return e.NpcScales(); });
  npcs("the placed NPCs", [](const Endpoint &e) -> auto & { return e.PlacedNpcs(); });
  npcs("the NPC vendors", [](const Endpoint &e) -> auto & { return e.NpcVendors(); });
  return out;
}

namespace {
// PairCheck's rule: told once per kind, after the session had 12 s to heal
// and the two differed 12 s on end (on the guest's clock).
class PairExpect {
public:
  void Check(const Endpoint &h, const Endpoint &g, std::uint64_t nowUs) {
    if (!h.IsJoined() || !g.IsJoined() || h.Players().size() < 2) {
      m_since.clear();
      m_joinedUs = 0;
      return;
    }
    if (m_joinedUs == 0)
      m_joinedUs = nowUs;
    for (const auto &[what, same] : EndpointRecords(h, g)) {
      if (same || nowUs - m_joinedUs < kGraceUs) {
        m_since.erase(what);
        continue;
      }
      const auto [it, fresh] = m_since.try_emplace(what, nowUs);
      if (nowUs - it->second < kGraceUs || m_told.contains(what))
        continue;
      m_told.insert(what);
      findings.push_back(std::format("pair: the two games differ on {} for {:.1f} s", what,
                                     static_cast<double>(nowUs - it->second) / 1e6));
    }
  }
  std::vector<std::string> findings;

private:
  static constexpr std::uint64_t kGraceUs = 12'000'000;
  std::uint64_t m_joinedUs{};
  std::map<std::string, std::uint64_t> m_since;
  std::set<std::string> m_told;
};

struct Replay {
  std::unique_ptr<trace::Replayer> replayer;
  std::unique_ptr<Referee> referee;
  std::vector<std::string> findings;
};
} // namespace

GoldenResult ReplayGolden(const std::vector<trace::Trace> &traces) {
  GoldenResult result;
  result.traces = traces.size();
  std::vector<Replay> replays;
  replays.reserve(traces.size()); // (each step's callback points into its Replay)
  for (const auto &trace : traces) {
    auto &r = replays.emplace_back();
    r.replayer = std::make_unique<trace::Replayer>(trace);
    r.referee = std::make_unique<Referee>(trace.header.host);
    r.referee->Attach(r.replayer->Wire());
    // Attach's limits, but the sends it is shown are the recorded ones the
    // replay's stand for (a stamp a microsecond off is not the game's).
    {
      auto *referee = r.referee.get();
      auto *replayer = r.replayer.get();
      auto &endpoint = r.replayer->Wire();
      const bool host = trace.header.host;
      endpoint.SetWireTap([referee, replayer, &endpoint,
                           host](Endpoint::Wire wire, p::PlayerId peer, const p::Message &message) {
        const auto now = net::PeekNowUs();
        if (wire == Endpoint::Wire::Out) {
          if (const auto recorded = replayer->RecordedFor(message))
            referee->Sent(peer, *recorded, now);
          else
            referee->Sent(peer, message, now);
        } else if (!host && std::holds_alternative<p::Digest>(message)) {
          const auto ours = endpoint.LocalDigest();
          referee->Received(peer, message, now, endpoint.PeekHostNowUs(), &ours);
        } else {
          referee->Received(peer, message, now, endpoint.PeekHostNowUs());
        }
      });
    }
    auto *referee = r.referee.get();
    auto *findings = &r.findings;
    r.replayer->OnStep([referee, findings] {
      referee->Tick();
      for (const auto &finding : referee->Take())
        if (!finding.hint)
          findings->push_back(finding.Line());
    });
  }
  // A host's and a guest's: the guest stepped, the host brought to each
  // digest the guest heard (the same round), then compared.
  Replay *host = nullptr, *guest = nullptr;
  for (auto &r : replays) {
    if (r.replayer->Wire().IsHost())
      host = host ? host : &r;
    else
      guest = guest ? guest : &r;
  }
  PairExpect pair;
  if (host && guest) {
    while (guest->replayer->Step()) {
      for (const auto &heard : guest->replayer->StepHeard()) {
        const auto *digest = std::get_if<p::Digest>(&heard);
        if (!digest)
          continue;
        const auto you = guest->replayer->Wire().You();
        bool reached = false;
        while (!reached && host->replayer->Step())
          for (const auto &[to, sent] : host->replayer->StepSent())
            if (const auto *d = std::get_if<p::Digest>(&sent);
                d && d->seq >= digest->seq && (to == you || to == p::kNoPlayer))
              reached = true;
        pair.Check(host->replayer->Wire(), guest->replayer->Wire(), guest->replayer->NowUs());
      }
    }
  }
  for (auto &r : replays)
    r.replayer->Run();
  for (auto &r : replays) {
    const auto &trace_ = r.replayer->Result();
    result.diffs += trace_.diffCount;
    result.clockOff += trace_.clockOff;
    result.violations += r.findings.size();
    result.lines.push_back(std::format("{}: {}; {} referee violation(s)",
                                       r.replayer->Wire().IsHost() ? "host" : "guest",
                                       trace_.Summary(), r.findings.size()));
    for (const auto &diff : trace_.diffs)
      result.lines.push_back("  diff " + diff.Line());
    for (const auto &finding : r.findings)
      result.lines.push_back("  " + finding);
  }
  result.pairFindings = pair.findings.size();
  for (const auto &finding : pair.findings)
    result.lines.push_back(finding);
  return result;
}
} // namespace tandem::sim
