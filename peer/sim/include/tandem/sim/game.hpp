#pragma once

// One simulated game (docs/architecture/sim.md): an Endpoint with a referee
// on its wire, a simulated V with a persona, and as host its world (NPCs,
// time, weather) and a scripted story, all from one seed. It plays against
// the real game (tandem-peer sim) or against another simulated game in the
// same process (RunPair: task test, task sim:fuzz).

#include "tandem/endpoint.hpp"
#include "tandem/shaping.hpp"
#include "tandem/silent.hpp"
#include "tandem/sim/coverage.hpp"
#include "tandem/sim/motion.hpp"
#include "tandem/sim/player.hpp"
#include "tandem/sim/referee.hpp"
#include "tandem/sim/social.hpp"
#include "tandem/sim/story.hpp"
#include "tandem/sim/streets.hpp"
#include "tandem/sim/talk.hpp"
#include "tandem/sim/world.hpp"
#include "tandem/trace.hpp"

#include <algorithm>
#include <chrono>
#include <cstdint>
#include <deque>
#include <filesystem>
#include <functional>
#include <map>
#include <memory>
#include <optional>
#include <set>
#include <string>
#include <string_view>
#include <vector>

namespace tandem::sim {
struct GameOptions {
  bool host{};
  std::string persona{"companion"};
  std::uint64_t seed{1};
  std::string name; // "": PERSONA-SEED
  std::string address{"127.0.0.1"};
  std::uint16_t port{proto::kDefaultPort}; // host: 0, any free one (Game::Port)
  Timing timing{};
  std::string storyFile; // host: "" the default story (story.hpp)
  std::filesystem::path playDir{"recordings/play"};
  float pace{1.f};  // goals and leaves this many times faster
  bool shape{true}; // the persona's own link, through net::Shaper
  // Our V's look (SimV::Config::look); tandem-peer sim: a real V's (looks.hpp).
  proto::Appearance look{.body = proto::Body::Female};
  // Every line worth a log: findings, goals, the session.
  std::function<void(const std::string &)> log;
  // A golden trace of the endpoint (tandem/trace.hpp), "": none.
  std::filesystem::path traceFile;
  // The referee's wire journal in the log (Referee::OnJournal; sim.md, "The
  // wire journal").
  bool wire{};
  // This game's network, each way, instead of its persona's (RunParty).
  std::optional<net::LinkShape> link;
  // The wire as before netcode.md (Endpoint::SetCompact(false): whole states,
  // poses and NPC lists, a scene's actors as ActorPose) and its V's hits on
  // another game's NPCs as NpcHit, the older request every owner still
  // applies: the plain twins of the compact forms cross (sim.md, "Coverage").
  bool legacyWire{};
};

class Game {
public:
  Game(GameOptions options, Coverage &coverage);
  ~Game();
  Game(const Game &) = delete;
  Game &operator=(const Game &) = delete;

  bool Start(std::string &error);
  // One frame; `wait`: how long the endpoint may block for traffic.
  void Step(std::chrono::milliseconds wait = std::chrono::milliseconds{0});
  // Leaves with a goodbye; the run's message counts go to the coverage.
  void Stop(const std::string &reason = "sim stopped");
  // A save of ours loads inside the session (the pause menu, the death
  // screen's reload: research §13.349), as the plugin's net thread meets it
  // (Runtime::TakeWorldAnew): Endpoint::OurWorldAnew, our street cars said
  // gone, a guest's resync of devices, world, NPCs and players; our game's
  // new world has none of the old one's NPCs, cars, doors or V's state.
  // Not joined: nothing.
  void LoadSave();
  // Our link passes nothing, either way, until it is back (a game with a
  // shaped link only: GameOptions::link); a new try to join neither.
  void CutLink(bool cut);
  // A link of the party's, this game's or another's, was cut or is back: for
  // the referee (Referee::NoteCut).
  void NoteCut(bool cut);

  bool Joined() const { return m_endpoint && m_endpoint->IsJoined(); }
  std::uint16_t Port() const;
  bool Others() const { return !m_scene.players.empty(); }
  // What the referees found (every connection of the run), and the sim's
  // own consistency checks (sim-check: lines) that failed.
  std::uint32_t Violations() const;
  std::uint32_t Hints() const;
  std::uint32_t CheckFailures() const { return m_checkFailures; }
  std::map<std::string, std::uint32_t> Rules() const;
  std::vector<std::string> Findings() const { return m_findings; } // violations, the first 50
  const SimV &V() const { return m_v; }
  const HostWorld *World() const { return m_world.get(); }
  const Scene &Seen() const { return m_scene; }
  const Talk &Talker() const { return m_talk; }
  // Host: the card it says (none: it hosts on no relay).
  std::optional<proto::HostCard> Card() const { return m_card; }
  const Endpoint *Wire() const { return m_endpoint.get(); }
  std::uint32_t Sessions() const { return m_sessions; }
  // Soak: the kinds of record the endpoint kept 20 s past their NPC, world
  // vehicle or player (Endpoint::StaleRecords), and how many of each.
  const std::map<std::string, std::uint32_t> &Soak() const { return m_soak; }
  std::string Summary() const;

private:
  bool Connect(std::string &error);
  void Drop(bool goodbye, const std::string &reason, std::uint64_t nowUs);
  void Route(Outbox &out, std::uint64_t nowUs);
  void OnEvent(const SessionEvent &event, std::uint64_t nowUs, Outbox &out);
  void Applied(const SessionEvent &event, std::uint64_t nowUs);
  void Check(std::uint64_t nowUs);
  void Flag(const std::string &what, std::uint64_t nowUs);
  void Say(const std::string &line) const {
    if (m_options.log)
      m_options.log(line);
  }
  void Retire(); // the current referee's counts into the totals
  // After a goodbye: our shaped link delivers what is already on it (a
  // real network does) before it goes with us.
  void DrainLink() const;

  GameOptions m_options;
  Coverage &m_coverage;
  const Persona &m_persona;
  Random m_random;
  Motion m_motion;
  SimV m_v;
  Social m_social;
  Streets m_streets;
  Talk m_talk;
  std::unique_ptr<HostWorld> m_world;
  std::unique_ptr<StoryDirector> m_story;
  std::unique_ptr<net::Shaper> m_shaper;
  SilentWatch m_silent; // who gives no sign, as the plugin's net thread
  std::unique_ptr<Endpoint> m_endpoint;
  std::unique_ptr<trace::Recorder> m_trace; // (before the endpoint goes)
  std::unique_ptr<Referee> m_referee;
  bool m_linkCut{};                          // CutLink, for the next connection too
  std::optional<std::uint64_t> m_cutSinceUs; // NoteCut, for a session that starts in it
  Scene m_scene;
  std::vector<proto::PlayerHit> m_ownHits; // our world's NPCs on our V
  std::vector<proto::Crime> m_ownCrimes;   // our V's crimes our world's witnesses saw
  // Totals of the referees retired so far.
  std::uint32_t m_violations{}, m_hints{};
  std::map<std::string, std::uint32_t> m_rules;
  std::vector<std::uint64_t> m_sent, m_received;
  std::vector<std::string> m_findings;
  std::uint32_t m_checkFailures{}, m_sessions{};
  std::map<std::string, std::uint64_t> m_flagged;
  std::map<std::pair<std::string_view, std::uint64_t>, std::uint64_t> m_stale; // since when
  std::set<std::pair<std::string_view, std::uint64_t>> m_staleTold;
  std::map<std::string, std::uint32_t> m_soak;
  std::map<std::size_t, bool> m_undeliverable;
  std::uint32_t m_restsRefused{}; // our rests our own endpoint refused
  std::optional<std::uint64_t> m_npcsApartUs;
  std::uint64_t m_rejoinAtUs{}, m_leaveAtUs{}, m_nextCheckUs{}, m_nextFaceUs{};
  Goal m_shownGoal{Goal::Count};
  bool m_stopped{};
  bool m_holding{}; // a guest's: our region held (RegionHold), while a boss of ours is up
  std::optional<proto::HostCard> m_card;
  // The last of each state the endpoint reported (Applied).
  struct AppliedState {
    std::map<proto::NpcId, proto::BossState> bosses;
    std::map<proto::PlayerId, proto::OwnCar> cars;
    std::map<proto::PlayerId, proto::Activity> activities;
    std::optional<std::vector<std::uint32_t>> openWorld;
    std::map<std::pair<std::uint64_t, std::uint8_t>, proto::PropRest> rests;
  } m_applied;
};

// A simulated host and a simulated guest in one process, over loopback.
struct PairOptions {
  std::string hostPersona{"companion"}, guestPersona{"companion"};
  std::uint64_t seed{1};
  double seconds{20.};
  float pace{1.f};
  Timing timing{};
  std::filesystem::path playDir{"recordings/play"};
  std::string storyFile;
  std::function<void(const std::string &)> log; // lines prefixed "host: ", "guest: "
  std::filesystem::path traceDir;   // golden traces: host.ttrace, guest.ttrace ("": none)
  bool wire{};                      // each game's wire journal in the log (GameOptions::wire)
  bool hostLegacy{}, guestLegacy{}; // GameOptions::legacyWire of each
};
struct PairResult {
  bool joined{};
  std::uint32_t violations{}, hints{}, checkFailures{}, guestSessions{};
  std::map<std::string, std::uint32_t> rules;
  std::map<std::string, std::uint32_t> soak; // Game::Soak, "host: " or "guest: " before each
  std::vector<std::string> findings;
};
PairResult RunPair(const PairOptions &options, Coverage &coverage);

// A party in one process, over loopback: a host and one to three guests,
// each through a network of its own, the guests arriving one after the
// other (a join mid-session), the host quitting and hosting again on its
// port (the guests' games try again, as the plugin does), a game of another
// release knocking and being refused in words. Refereed on every wire and
// checked game against game (PartyCheck, game.cpp; sim.md, "A party").

// The revisions a V's own presence went through, each when a party's check
// first saw it (every 250 ms). A copy on another game that is behind is on
// its way while the owner's next revision after it came less than
// `withinUs` ago: a V whose health falls through a fight changes faster
// than a lossy link's resends bring it (sim-fuzz --players 3, seed 903027).
// A copy that stays behind, or holds other words for the same revision, is
// still a difference.
class PresenceTrail {
public:
  void Saw(std::uint32_t revision, std::uint64_t nowUs) {
    if (!m_seen.empty() && revision < m_seen.back().first)
      m_seen.clear(); // a new endpoint counts from 1 again
    if (m_seen.empty() || revision > m_seen.back().first)
      m_seen.emplace_back(revision, nowUs);
    while (m_seen.size() > 256)
      m_seen.pop_front();
  }
  bool InFlight(std::uint32_t copy, std::uint64_t nowUs, std::uint64_t withinUs) const {
    auto next = m_seen.begin();
    while (next != m_seen.end() && next->first <= copy)
      ++next;
    // (Before the first revision seen, only the one right after the copy's
    // tells when it came.)
    if (next == m_seen.end() || (next == m_seen.begin() && next->first != copy + 1))
      return false;
    return nowUs - next->second < withinUs;
  }

private:
  std::deque<std::pair<std::uint32_t, std::uint64_t>> m_seen; // revision, first seen
};

// The differences a party's check sees in one domain at each look (every
// 250 ms), each since the first look that saw it: the domain differs for
// good when one same difference lasts past the grace, not while one message
// on its way follows another. A fight on a lossy link (6% lost in bursts)
// kept a guest's NPC domain apart for 6.5 s in a row, npc 16, 17, 19 and 18
// said gone on the host and each heard 0.4 to 2.1 s later (sim-fuzz
// --players 3, seed 703027). A difference names its copy's value where it
// has one: a copy catching up is a new difference each time it moves.
class LastingDifferences {
public:
  // This look's differences; one not among them has healed.
  void Saw(const std::vector<std::string> &now, std::uint64_t nowUs) {
    std::map<std::string, std::uint64_t> kept;
    for (const auto &difference : now) {
      const auto old = m_since.find(difference);
      kept.emplace(difference, old == m_since.end() ? nowUs : old->second);
    }
    m_since = std::move(kept);
  }
  // Those seen at every look for `withinUs` or longer, in order.
  std::vector<std::string> Lasting(std::uint64_t nowUs, std::uint64_t withinUs) const {
    std::vector<std::string> lasting;
    for (const auto &[difference, since] : m_since)
      if (nowUs - since >= withinUs)
        lasting.push_back(difference);
    return lasting;
  }
  // How long the oldest has lasted (0: none).
  std::uint64_t Oldest(std::uint64_t nowUs) const {
    std::uint64_t oldest = 0;
    for (const auto &[difference, since] : m_since)
      oldest = std::max(oldest, nowUs - since);
    return oldest;
  }
  void Clear() { m_since.clear(); }

private:
  std::map<std::string, std::uint64_t> m_since; // difference, first seen
};

struct PartyOptions {
  std::vector<std::string> personas{"companion", "companion", "companion"}; // [0] hosts
  std::uint64_t seed{1};
  double seconds{30.};
  float pace{1.f};
  Timing timing{};
  std::filesystem::path playDir{"recordings/play"};
  std::function<void(const std::string &)> log; // lines prefixed "host: ", "guest N: "
  // Each game's network ([0] the host's); none: its persona's.
  std::vector<std::optional<net::LinkShape>> links;
  // When each guest starts, as a share of the run (guest k: 0.15 * (k - 1)).
  std::vector<double> joinAt;
  // The host quits at this share of the run and hosts again 2 s later, a new
  // world on the same port (0: it stays).
  double hostQuitsAt{0.};
  // A game one protocol behind tries to join a third into the run.
  bool stranger{};
  // When each game ([0] the host, [k] guest k) loads a save of its own
  // inside the session (Game::LoadSave), as a share of the run (0: never).
  std::vector<double> loadsAt;
  // Guest `cutGuest`'s link (one of its own: `links`) passes nothing for
  // `cutSeconds` from this share of the run (0: never): said silent, heard
  // again before the timeout.
  double cutAt{0.}, cutSeconds{4.};
  std::size_t cutGuest{1};
  // The host's line is gone for `stormSeconds` from this share of the run
  // (0: never): no guest's link passes anything, whether in the session,
  // joining or starting then. Past the timeout: each loses the session and
  // must be back in it, and keeps its id with a grace time (timing.grace).
  double stormAt{0.}, stormSeconds{7.};
  // Golden traces of every game (tandem/trace.hpp), "": none: host.ttrace,
  // guest-K.ttrace (guest-K-2.ttrace its next session), host-again.ttrace
  // the host that hosts again.
  std::filesystem::path traceDir;
  bool wire{}; // each game's wire journal in the log (GameOptions::wire)
  // Each game's GameOptions::legacyWire ([0] the host; none: off).
  std::vector<bool> legacy;
};
struct PartyResult {
  std::uint32_t guestsJoined{};  // guests that were in the session at some point
  std::uint32_t backAfterHost{}; // ...and in the host's second session
  std::uint32_t violations{}, hints{}, checkFailures{};
  std::optional<std::string> refusal; // what the stranger was told
  // The host's load fell in a guest's cut or within kMetS of it; a guest was
  // joining as the host loaded (from kMetS before its Start to as long after
  // its Welcome).
  static constexpr double kMetS = 2.;
  bool loadMetCut{}, loadMetJoin{};
  // The storm: guests that lost the session in it, guests in the session after it.
  std::uint32_t stormLost{}, stormBack{};
  double upKbps{}, downKbps{}; // the busiest 5 s of a guest's link, each way
  std::map<std::string, std::uint32_t> rules;
  std::map<std::string, std::uint32_t> soak; // Game::Soak, "host: " or "guest: " before each
  std::vector<std::string> findings;
};
PartyResult RunParty(const PartyOptions &options, Coverage &coverage);

// tandem-peer sim ... and sim-fuzz ... (args after the command word).
int SimMain(std::string_view command, const std::vector<std::string_view> &args);
} // namespace tandem::sim
