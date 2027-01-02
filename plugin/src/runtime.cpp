// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "combat.hpp"
#include "comms.hpp"
#include "degradations.hpp"
#include "installed.hpp"
#include "lift_riders.hpp"
#include "log.hpp"
#include "net_thread.hpp"
#include "observer.hpp"
#include "perf.hpp"
#include "recording.hpp"
#include "regions.hpp"
#include "ride_record.hpp"
#include "run_record.hpp"
#include "runtime.hpp"

#include "presence.hpp"
#include "story.hpp"

#include "engine/crowd.hpp"
#include "engine/posestream.hpp"
#include "engine/ride_frame.hpp"

#include "tandem/files.hpp"
#include "tandem/names.hpp"
#include "tandem/observer.hpp"
#include "tandem/props.hpp"
#include "tandem/report.hpp"
#include "tandem/scaling.hpp"
#include "tandem/session.hpp"
#include "tandem/settings.hpp"
#include "tandem/takedowns.hpp"
#include "tandem/weather.hpp"

#include <algorithm>
#include <cmath>
#include <filesystem>
#include <format>
#include <fstream>
#include <random>
#include <sstream>

namespace tandem::plugin {
Runtime &Runtime::Get() {
  static Runtime runtime;
  return runtime;
}

void Runtime::Start(proto::Body body) {
  bool guest = false;
  bool anew = false;
  // The loaded V has the other body: the session's identity (our Hello,
  // the host's roster) and every puppet of us are the old one's, and no
  // message says a body again inside a session.
  bool otherBody = false;
  proto::Body before{};
  {
    std::lock_guard _(m_lock);
    anew = m_net != nullptr;
    if (!anew && m_choice.role == Config::Role::Off)
      return;
    guest = m_choice.role == Config::Role::Join;
    before = m_body;
    otherBody = anew && body != m_body && m_choice.role != Config::Role::Off;
  }
  if (anew) {
    // A save loaded inside the session (TakeWorldAnew): what a guest's
    // story did to the old world is forgotten here, the welcome told again
    // by the net thread. Before it, the welcome itself tells the scripts.
    Story::Get().WorldAnew();
    ForgetActorPoses();
    ForgetPuppetsAnew();
    engine::ForgetPoseWorld();
    {
      // The old world's bodies at rest (PushCorpsePose): none is in this one.
      std::lock_guard _(m_posesLock);
      m_corpses.clear();
      m_corpseArrivals.clear();
      m_corpseAsks.clear();
      m_corpseSeen.Clear();
      m_deathPoses.clear();
    }
    // Our crowd held off where another game ran the old world's street: the
    // new scripts never saw it off (Npcs.reds m_quiet), so nothing turned it
    // on again. Theirs to hold off again where it still is so.
    engine::WantCrowdSpawnersOff(false);
    if (!otherBody) {
      Regions::Get().Loaded();
      m_worldAnew.store(true);
      log::Info("session: a world loaded inside the session: our scripts are new, told the "
                "session again");
      return;
    }
    // The session again as a fresh one, as the game would start it at this
    // load: a guest leaves (Bye) and joins with the new body, a host's
    // guests join it again (their net threads retry every 5 s).
    log::Info("session: a world loaded inside the session with a V of the other body ({} -> "
              "{}): the session starts again for it",
              static_cast<int>(before), static_cast<int>(body));
    Stop();
  }
  // Outside our lock: the recorder's solo drain takes it under its own.
  // (Start and Stop only run on the game thread.)
  Recording::Get().SessionStarting(guest);
  std::lock_guard _(m_lock);
  if (m_net)
    return;
  // The net thread runs on its own copy: tandem.ini's settings, the chosen session.
  auto session = config;
  session.role = m_choice.role;
  session.address = m_choice.address;
  session.port = m_choice.port;
  session.joinCode = m_choice.joinCode;
  session.addressSet = m_choice.addressSet;
  session.hostId = m_choice.hostId;
  m_body = body;
  m_status = {.state = SessionStatus::State::Starting};
  std::string what;
  if (session.role == Config::Role::Host)
    what = std::format(" on UDP {}", session.port);
  else if (!session.joinCode.empty())
    what = std::format(" of code {}", net::DisplayJoinCode(session.joinCode));
  else
    what = std::format(" of {}:{}", session.address, session.port);
  log::Info("session: starting as {}{}", NameOf(session.role), what);
  // The new net thread's watchdog starts from this session's first tick,
  // not from a stamp of the last one's (a false "paused for 5 s", then
  // "back after" minutes).
  m_lastFrameUs.store(0, std::memory_order_relaxed);
  m_net = std::make_unique<NetThread>(session, body);
  Observer::Get().SessionStarted(std::format("{}{}", NameOf(session.role), what));
}

void Runtime::Choose(SessionChoice choice) {
  if (Started()) {
    log::Info("session: stopping for the new choice");
    Stop();
  }
  // Nothing to choose while a startup problem keeps co-op off: the menu
  // says why (CompatProblems), and the game stays the single-player one.
  if (choice.role != Config::Role::Off && Blocked()) {
    log::Warn("session: {} not chosen, co-op is off: {}", NameOf(choice.role), Problems().front());
    if (!Degradations::Get().Local().CoreOff().empty())
      m_coreRefused = true;
    choice = {.fromMenu = choice.fromMenu};
  }
  std::lock_guard _(m_lock);
  m_choice = std::move(choice);
  std::string what;
  if (m_choice.role == Config::Role::Join && !m_choice.joinCode.empty())
    what = std::format(" code {}", net::DisplayJoinCode(m_choice.joinCode));
  else if (m_choice.role == Config::Role::Join)
    what = std::format(" {}:{}", m_choice.address, m_choice.port);
  else if (m_choice.role == Config::Role::Host)
    what = std::format(" on UDP {}", m_choice.port);
  log::Info("session: chosen {}{}{}", NameOf(m_choice.role), what,
            m_choice.fromMenu ? " (co-op menu)" : " (tandem.ini)");
}

std::vector<std::string> Runtime::Problems() const {
  auto problems = installation.startup.problems;
  if (auto expansion = compat::ExpansionProblem(Expansion()); !expansion.empty())
    problems.push_back(std::move(expansion));
  // A core feature this game turned off: co-op would not be right.
  for (const auto &entry : Degradations::Get().Local().CoreOff())
    problems.push_back(degraded::CoreProblem(entry));
  return problems;
}

void Runtime::RecheckChoice() {
  if (Started())
    return;
  const auto choice = Choice();
  if (choice.role != Config::Role::Off && Blocked())
    Choose(choice);
}

void Runtime::SetExpansion(compat::Expansion state) {
  if (m_expansion.exchange(static_cast<std::int32_t>(state)) == static_cast<std::int32_t>(state))
    return;
  constexpr const char *names[] = {"not known", "enabled", "owned, not installed or not enabled",
                                   "not owned"};
  const auto index = static_cast<std::size_t>(state);
  log::Info("Phantom Liberty: {}", index < std::size(names) ? names[index] : "?");
  const auto problem = compat::ExpansionProblem(state);
  if (problem.empty())
    return;
  log::Error("startup check: {}", problem);
  if (!config.compat) {
    log::Warn("startup check: ignored (compat = off in tandem.ini)");
    return;
  }
  // A session tandem.ini or the menu had chosen before the game said so.
  const auto choice = Choice();
  if (choice.role != Config::Role::Off)
    Choose({.fromMenu = choice.fromMenu});
}

void Runtime::NoteDifference(std::string line) {
  std::lock_guard _(m_compatLock);
  if (std::ranges::find(m_differences, line) == m_differences.end() && m_differences.size() < 32)
    m_differences.push_back(std::move(line));
}

void Runtime::ClearDifferences() {
  std::lock_guard _(m_compatLock);
  m_differences.clear();
}

std::vector<std::string> Runtime::Differences() const {
  std::lock_guard _(m_compatLock);
  return m_differences;
}

std::string Runtime::WriteReport(std::string &error) {
  if (installation.game.empty()) {
    error = "the game's folder is not known";
    return {};
  }
  const auto result =
      report::Write({.game = installation.game,
                     .out = installation.game / "red4ext" / "plugins" / "tandem" / "reports",
                     .versions = VersionsText(installation.facts, installation.startup, Expansion(),
                                              installation.install, Differences())});
  if (result.zip.empty()) {
    error = result.error;
    log::Warn("report: {}", error);
    return {};
  }
  std::string names;
  for (const auto &name : result.included)
    names += names.empty() ? name : ", " + name;
  // The path as the player finds it, from the game's folder.
  const auto relative = result.zip.lexically_relative(installation.game).generic_u8string();
  const std::string shown(relative.begin(), relative.end());
  log::Info("report: written to {} ({})", shown, names);
  return shown;
}

bool Runtime::WaitForHost(std::string_view why, std::string host) {
  std::lock_guard _(m_waitLock);
  return m_comeBack.Lost(why, Story::Get().HostWorldUsed(), std::move(host), net::NowUs());
}
void Runtime::ComeBackTried(std::string_view why) {
  std::lock_guard _(m_waitLock);
  m_comeBack.Tried(why);
}
void Runtime::CameBack() {
  std::lock_guard _(m_waitLock);
  m_comeBack.Back(net::NowUs());
}
void Runtime::ComeBackOver() {
  std::lock_guard _(m_waitLock);
  m_comeBack.Over();
}
void Runtime::ComeBackLying() {
  std::lock_guard _(m_waitLock);
  m_comeBack.Lies();
}
bool Runtime::WaitingForHost() const {
  std::lock_guard _(m_waitLock);
  return m_comeBack.Waits(net::NowUs());
}
float Runtime::WaitingLeft() const {
  std::lock_guard _(m_waitLock);
  return m_comeBack.Left(net::NowUs());
}
std::string Runtime::WaitingFor() const {
  std::lock_guard _(m_waitLock);
  return m_comeBack.Host();
}

void Runtime::ResetChoice() {
  Choose({.role = config.role,
          .address = config.address,
          .port = config.port,
          .joinCode = config.joinCode,
          .addressSet = config.addressSet});
}

SessionChoice Runtime::Choice() const {
  std::lock_guard _(m_lock);
  return m_choice;
}

void Runtime::ChooseArrival() {
  std::lock_guard _(m_lock);
  if (m_choice.role != Config::Role::Join)
    return;
  m_choice.arrive = true;
  log::Info("session: the join arrives beside the host");
}

bool Runtime::Arriving() const {
  std::lock_guard _(m_lock);
  return m_choice.arrive;
}

bool Runtime::TakeArrival() {
  std::lock_guard _(m_lock);
  return std::exchange(m_choice.arrive, false);
}

Config::Role Runtime::ChosenRole() const {
  std::lock_guard _(m_lock);
  return m_choice.role;
}

void Runtime::SetStatus(SessionStatus status) {
  std::lock_guard _(m_lock);
  // Not after Stop took the thread away: its last words are not the state.
  if (m_net)
    m_status = std::move(status);
}

SessionStatus Runtime::Status() const {
  std::lock_guard _(m_lock);
  return m_net ? m_status : SessionStatus{};
}

std::vector<hosts::Recent> Runtime::RecentHosts() const {
  std::lock_guard _(m_recentLock);
  if (config.recentFile.empty())
    return {};
  return hosts::ParseRecent(files::ReadWhole(config.recentFile).value_or(std::string()));
}

namespace {
// The recent hosts read, changed and written back under their lock. A file
// that is there and cannot be read is left as it is: written back from an
// empty read it would hold this one host and none of the others.
template <class Change>
void UpdateRecent(const std::filesystem::path &file, std::mutex &lock, Change &&change) {
  std::lock_guard _(lock);
  if (file.empty())
    return;
  const auto text = files::ReadWhole(file);
  if (!text) {
    log::Warn("{} could not be read: left as it is, this host is not remembered",
              log::Shown(file.filename()));
    return;
  }
  auto list = hosts::ParseRecent(*text);
  if (!change(list))
    return;
  if (!files::WriteWhole(file, hosts::FormatRecent(list)))
    log::Warn("could not write {}", log::Shown(file.filename()));
}
} // namespace

void Runtime::RememberHost(const hosts::Target &target, std::string name) {
  UpdateRecent(config.recentFile, m_recentLock, [&](std::vector<hosts::Recent> &list) {
    hosts::Remember(list, target, std::move(name));
    return true;
  });
}

void Runtime::NoteRecentHostId(std::optional<hosts::Target> target, std::string name,
                               std::string id) {
  UpdateRecent(config.recentFile, m_recentLock, [&](std::vector<hosts::Recent> &list) {
    return hosts::NoteHostId(list, target, name, std::move(id));
  });
}

void Runtime::RememberHostById(std::string id, std::string name) {
  UpdateRecent(config.recentFile, m_recentLock, [&](std::vector<hosts::Recent> &list) {
    hosts::RememberById(list, id, std::move(name));
    return true;
  });
}

bool Runtime::JoinByHostId(std::string_view text) {
  const auto id = net::ParseHostId(text);
  if (!id || config.relay.empty()) {
    log::Warn("join by host ID: {}", id ? "no relay in tandem.ini" : "not a host ID");
    return false;
  }
  log::Info("join by host ID through relay {}:{}", config.relay, config.relayPort);
  bool running = false;
  proto::Body body{};
  {
    std::lock_guard _(m_lock);
    running = m_net != nullptr;
    body = m_body;
  }
  Choose({.role = Config::Role::Join,
          .port = config.port,
          .addressSet = false,
          .fromMenu = true,
          .hostId = net::HostIdText(*id)});
  if (running)
    Start(body);
  return true;
}

std::optional<net::HostKey> Runtime::HostKey() {
  std::lock_guard _(m_recentLock);
  if (config.hostKeyFile.empty())
    return std::nullopt;
  // The key is this game's identity for every guest that joined it (their
  // Join list's entry, the V each keeps for this host): once made it is
  // never made again over a file that is there.
  std::error_code error;
  if (std::filesystem::exists(config.hostKeyFile, error) || error) {
    std::ifstream file(config.hostKeyFile);
    std::string text;
    file >> text;
    // Kept as 32 hex digits: the same parser as an ID's.
    if (const auto key = net::ParseHostId(text))
      return *key;
    // There and not read (held by another program, no right to it): no ID
    // this session, the file left alone; the next session asks again.
    if (error || !file.is_open()) {
      Degradations::Get().Fallback("game key", "its file is there and could not be read");
      return std::nullopt;
    }
    // Read and not a key: kept aside (never deleted), a new one made.
    if (!text.empty()) {
      auto aside = config.hostKeyFile;
      aside += ".bad";
      std::filesystem::rename(config.hostKeyFile, aside, error);
      log::Warn("{} is not a host key: kept as {}, a new key is made (guests find this game "
                "under a new host ID)",
                log::Shown(config.hostKeyFile.filename()), log::Shown(aside.filename()));
    }
  }
  // None yet: made once, at random (std::random_device: the system's
  // cryptographic source on Windows), and kept.
  net::HostKey key{};
  std::random_device random;
  for (std::size_t i = 0; i < key.size(); i += 4) {
    const auto word = random();
    for (std::size_t j = 0; j < 4; ++j)
      key[i + j] = static_cast<std::uint8_t>(word >> (8 * j));
  }
  if (!files::WriteWhole(config.hostKeyFile, net::HostIdText(key) + "\n")) {
    Degradations::Get().Fallback("game key", "its file could not be written");
    return std::nullopt;
  }
  log::Info("host key made: {}", log::Shown(config.hostKeyFile.filename()));
  return key;
}

std::uint64_t Runtime::SeatToken() {
  if (const auto key = HostKey())
    return net::SeatTokenOf(*key);
  // (HostKey said why, `game key`: back after a crash, a new player.)
  static const auto once = [] {
    std::random_device random;
    return (std::uint64_t{random()} << 32 | random()) | 1;
  }();
  return once;
}

std::uint64_t Runtime::DealtHereUs(std::uint64_t timeUs) const {
  const auto now = net::NowUs();
  return m_clock.Known() ? consistency::DealtHereUs(timeUs, HostNowUs(), now) : now;
}

namespace {
// A join code asked of the relays (CheckCode): the whole question, at most.
constexpr std::uint32_t kCodeCheckMs = 2500;
} // namespace

void Runtime::QueryPresence(std::vector<net::HostId> ids,
                            std::vector<std::pair<std::string, std::uint16_t>> addresses) {
  if (config.relay.empty())
    ids.clear(); // (only the addresses: no relay to ask)
  if ((ids.empty() && addresses.empty()) || m_presenceBusy.exchange(true))
    return;
  if (m_presenceThread.joinable())
    m_presenceThread.join();
  // The relay as it is now, copied here (the game thread): the settings page
  // may change it while the thread asks.
  m_presenceThread = std::jthread([this, ids = std::move(ids), addresses = std::move(addresses),
                                   relay = config.relay, port = config.relayPort] {
    // The relay first: one round trip answers every host it knows, where
    // the address probes take up to 1.5 s each. Asked after them, the badges
    // a Join list opened with stayed the last answer's for seconds (a host
    // invite only since showed "online: join", coop-host-id 2026-12-21).
    if (!ids.empty()) {
      std::string why;
      const auto states = net::QueryHosts(relay, port, ids, 4000, &why);
      std::size_t known = 0;
      {
        std::lock_guard _(m_presenceLock);
        for (std::size_t i = 0; i < ids.size(); ++i) {
          m_presence[ids[i]] = states[i];
          known += states[i] != net::HostPresence::Unknown;
        }
      }
      log::Info("presence: {} recent host(s) asked of the relay, {} answered{}", ids.size(), known,
                why.empty() ? "" : ": " + why);
    }
    // Then the address hosts, each answering a connect or not.
    std::size_t up = 0;
    for (const auto &[address, at] : addresses) {
      const bool answers = net::Session::Probe(address, at, std::chrono::milliseconds{1500});
      up += answers;
      std::lock_guard _(m_presenceLock);
      m_reachable[{address, at}] = answers;
    }
    if (!addresses.empty())
      log::Info("presence: {} recent host(s) by address probed, {} answered", addresses.size(), up);
    m_presenceBusy = false;
  });
}

void Runtime::ProbeAddress(std::string address, std::uint16_t port) {
  std::lock_guard _(m_presenceLock);
  m_reachable.erase({address, port});
  m_probeQueue.emplace_back(std::move(address), port);
  if (m_probing)
    return; // (the running thread takes it)
  m_probing = true;
  // The last thread found its queue empty and ended: joined at once.
  if (m_probeThread.joinable())
    m_probeThread.join();
  m_probeThread = std::jthread([this] {
    for (;;) {
      std::pair<std::string, std::uint16_t> next;
      {
        std::lock_guard _(m_presenceLock);
        if (m_probeQueue.empty()) {
          m_probing = false;
          return;
        }
        next = std::move(m_probeQueue.front());
        m_probeQueue.erase(m_probeQueue.begin());
      }
      const bool answers =
          net::Session::Probe(next.first, next.second, std::chrono::milliseconds{1500});
      log::Info("presence: {}:{} probed as typed: {}", next.first, next.second,
                answers ? "it answers" : "no answer");
      std::lock_guard _(m_presenceLock);
      m_reachable[next] = answers;
    }
  });
}

void Runtime::CheckCode(std::string_view typed) {
  const auto code = net::NormalizeJoinCode(typed);
  if (!code)
    return;
  std::vector<std::string> relays;
  if (!config.relay.empty()) {
    relays.push_back(std::format("{}:{}", config.relay, config.relayPort));
    relays.insert(relays.end(), config.relayMore.begin(), config.relayMore.end());
  }
  std::lock_guard _(m_presenceLock);
  m_askedCode = *code;
  m_askedRelays = std::move(relays);
  m_askedState = -1;
  ++m_askedNumber;
  if (m_asking)
    return; // (the running thread takes it, once its question is over)
  m_asking = true;
  // The last thread found nothing new and ended: joined at once.
  if (m_codeThread.joinable())
    m_codeThread.join();
  m_codeThread = std::jthread([this] {
    std::uint64_t answered = 0;
    for (;;) {
      std::string asked;
      std::vector<std::string> from;
      {
        std::lock_guard _(m_presenceLock);
        if (answered == m_askedNumber) {
          m_asking = false;
          return;
        }
        answered = m_askedNumber;
        asked = m_askedCode;
        from = m_askedRelays;
      }
      std::string why;
      const auto state = net::CheckCode(from, asked, kCodeCheckMs, &why);
      log::Info("join code: asked of the relay before anything loads: {}{}",
                state == net::CodeState::Found  ? "a session has it"
                : state == net::CodeState::None ? "no session has it"
                                                : "not known",
                why.empty() ? "" : " (" + why + ")");
      std::lock_guard _(m_presenceLock);
      if (answered == m_askedNumber)
        m_askedState = static_cast<std::int32_t>(state);
    }
  });
}

std::int32_t Runtime::CodeStateOf(std::string_view typed) const {
  const auto code = net::NormalizeJoinCode(typed);
  std::lock_guard _(m_presenceLock);
  return code && *code == m_askedCode ? m_askedState : -1;
}

std::int32_t Runtime::ReachableOf(const std::string &address, std::uint16_t port) const {
  std::lock_guard _(m_presenceLock);
  const auto it = m_reachable.find({address, port});
  return it == m_reachable.end() ? -1 : (it->second ? 1 : 0);
}

net::HostPresence Runtime::PresenceOf(const net::HostId &id) const {
  std::lock_guard _(m_presenceLock);
  const auto it = m_presence.find(id);
  return it == m_presence.end() ? net::HostPresence::Unknown : it->second;
}

void Runtime::RememberCodeHost(std::string code, std::string name) {
  UpdateRecent(config.recentFile, m_recentLock, [&](std::vector<hosts::Recent> &list) {
    hosts::RememberCode(list, std::move(code), std::move(name));
    return true;
  });
}

void Runtime::SetRelay(std::string code, std::string status) {
  std::lock_guard _(m_lock);
  m_relayCode = std::move(code);
  m_relayStatus = std::move(status);
}

std::string Runtime::RelayCode() const {
  std::lock_guard _(m_lock);
  return m_relayCode;
}

std::string Runtime::RelayStatus() const {
  std::lock_guard _(m_lock);
  return m_relayStatus;
}

void Runtime::SetRelayDetails(RelayView view) {
  std::lock_guard _(m_lock);
  m_relayView = std::move(view);
}

Runtime::RelayView Runtime::RelayDetails() const {
  std::lock_guard _(m_lock);
  return m_relayView;
}

bool Runtime::JoinByCode(std::string_view text) {
  const auto code = net::NormalizeJoinCode(text);
  if (!code) {
    log::Warn("join by code: what was given is not a join code");
    return false;
  }
  if (config.relay.empty()) {
    log::Warn("join by code: no relay in tandem.ini");
    return false;
  }
  log::Info("join by code {} through relay {}:{}", net::DisplayJoinCode(*code), config.relay,
            config.relayPort);
  bool running = false;
  proto::Body body{};
  {
    std::lock_guard _(m_lock);
    running = m_net != nullptr;
    body = m_body;
  }
  // The code's host, not tandem.ini's address. Choose stops a running
  // session; it is started again at once for the code.
  Choose({.role = Config::Role::Join,
          .port = config.port,
          .joinCode = *code,
          .addressSet = false,
          .fromMenu = true});
  if (running)
    Start(body);
  return true;
}

namespace {
// What a running session was set up with: changed for the next one.
bool ForTheNextSession(std::string_view key) {
  return key == "name" || key == "relay" || key == "relay_token" || key == "story" ||
         key == "time_host" || key == "code";
}
} // namespace

bool Runtime::ChangeSetting(const std::string &key, const std::string &value) {
  if (!settings::IsEditable(key)) {
    log::Warn("setting: {} is not one the settings page changes", key);
    return false;
  }
  auto saved = config;
  for (const auto &[k, v] : m_pendingSettings)
    ApplySetting(saved, k, v, 0);
  if (!ApplySetting(saved, key, value, 0))
    return false;
  const auto read = config.file.empty() ? std::string() : files::ReadWhole(config.file);
  const bool unread = !read.has_value();
  const std::string text = read.value_or(std::string());
  // There and not read (held by another program): the setting applies to
  // this run and the file stays as it is, never rewritten from nothing
  // (every other key of the player's, their relay token, would go).
  if (unread)
    log::Warn("setting: {} could not be read: {} is not saved", log::Shown(config.file.filename()),
              key);
  // Saved as it applies: a name trimmed of its spaces.
  const auto stored = key == "name" ? names::Clean(value).value_or(value) : value;
  const auto updated = settings::SetKey(text, key, stored);
  if (!updated) {
    log::Warn("setting: {} cannot hold that value", key);
    return false;
  }
  const bool later = ForTheNextSession(key) && Started();
  if (later)
    m_pendingSettings.emplace_back(key, stored);
  else
    ApplySetting(config, key, stored, 0);
  if (key == "recorder")
    Recording::Get().SetEnabled(config.recorder);
  if (key == "direct")
    directOn = config.direct;
  if (key == "lobby")
    lobbyPublic = config.lobbyPublic;
  if (key == "link" || key == "pings")
    ConfigureComms(config);
  // A host's rule changed in the pause menu: sent at once (the scripts'
  // tick that sends the rules does not run while the menu pauses the game,
  // instance a 2026-11-28); the tick's later send is the same, a repeat.
  if ((key == "friendly_fire" || key == "enemy_scaling" || key == "enemy_scaling_health" ||
       key == "level_gap" || key == "stealth_scaling" || key == "stealth_scaling_detection" ||
       key == "enemy_damage") &&
      Started() && ChosenRole() == Config::Role::Host) {
    Combat::Get().Send(RulesOf(config));
    log::Info("setting: the session's rules sent at once ({} changed)", key);
  }
  if (key == "code_salt")
    codeSalt = config.codeSalt;
  const auto shown = key == "relay_token" ? std::string("(a token)") : stored;
  if (config.file.empty() || unread) {
    log::Info("setting: {} = {} ({})", key, shown,
              unread ? "this run only" : "no tandem.ini to save it in");
    return true;
  }
  // A whole file or none: written aside, then put in its place.
  if (!files::WriteWhole(config.file, *updated))
    log::Warn("setting: could not write {}", log::Shown(config.file.filename()));
  else
    log::Info("setting: {} = {}{} (saved to {})", key, shown,
              later ? ", from the next session" : "", log::Shown(config.file.filename()));
  return true;
}

std::string Runtime::SavedSetting(std::string_view key) const {
  // Read every frame by some scripts (nameplates): no copy unless a change waits.
  if (m_pendingSettings.empty() || !ForTheNextSession(key))
    return SettingOf(config, key);
  auto saved = config;
  for (const auto &[k, v] : m_pendingSettings)
    ApplySetting(saved, k, v, 0);
  return SettingOf(saved, key);
}

bool Runtime::NameToAsk() const { return !m_nameAsked && names::IsDefault(SavedSetting("name")); }

void Runtime::Stop() {
  // The ride's cars let go (their weak handles: engine memory).
  engine::ForgetRideCars();
  // Our V aims from no seat once the session is over (the next one's
  // scripts say a seat combat only when it changes from none).
  engine::PoseSeatCombat(0);
  for (const auto &[key, value] : m_pendingSettings)
    ApplySetting(config, key, value, 0);
  m_pendingSettings.clear();
  std::unique_ptr<NetThread> net;
  {
    std::lock_guard _(m_lock);
    net = std::move(m_net);
    m_local.reset();
    m_localPose.reset();
    m_localAppearance.reset();
    m_appearances.clear();
    m_localHeld.reset();
    m_localShots.clear();
    m_remoteShots.clear();
    m_held.clear();
    m_localSeat.reset();
    m_localVehicle.reset();
    m_seats.clear();
    m_lastCars.clear();
    m_localTransit.reset();
    m_transits.clear();
    m_localRadios.clear();
    m_localTrack = m_localTrackStartUs = 0;
    m_radios.clear();
    m_localWorld.reset();
    m_hostWorld.reset();
    m_hostWorldChanges = 0;
    m_npcOutbox.clear();
    m_npcStates.clear();
    m_npcEvents.clear();
    m_npcReplies.clear();
    m_actionEvents.clear();
    m_npcDetected.clear();
    m_awarenessOfUs.clear();
    m_localAwareness.reset();
    m_localStealth.reset();
    m_stealth.clear();
    m_localNoises.clear();
    m_noiseGate.Reset();
    m_remoteNoises.clear();
    m_sharedNpcs.clear();
    m_roster.clear();
    m_epochRequest.reset();
    m_lost = {};
    m_hackOutbox.clear();
    m_hackEvents.clear();
    m_lootOutbox.clear();
    m_lootInbox.clear();
    m_deviceOutbox.Clear();
    m_deviceInbox.Clear();
    m_breachOutbox.clear();
    m_breachInbox.clear();
    m_objectOutbox.clear();
    m_objectInbox.clear();
    m_pushInbox.clear();
    m_npcAnimsIn.clear();
    m_npcShotsIn.clear();
    m_localPaused.reset();
    // Nobody pauses us any more: the change count moves so scripts let go.
    m_remoteSilent.clear();
    if (!m_remotePaused.empty()) {
      m_remotePaused.clear();
      ++m_remotePausedChanges;
    }
    m_names.clear();
    // What the old session said is not for the next one.
    m_events.clear();
    m_npcDetected.clear();
    m_status = {};
    m_localTime.reset();
    // Nobody bends time around us any more: the count moves so scripts let go.
    if (!m_remoteTimes.empty()) {
      m_remoteTimes.clear();
      ++m_remoteTimeChanges;
    }
    m_regroupOutbox.clear();
    m_takenFar.Clear();
    m_regroupEvents.clear();
    // Counts keep going (scripts compare them with what they saw).
    m_localVitals.reset();
    if (!m_othersLives.empty()) {
      m_othersLives.clear();
      ++m_othersLivesChanges;
    }
    m_localRevives.clear();
    m_revives.clear();
  }
  const bool hadSession = net != nullptr;
  net.reset(); // joins outside the lock: the net thread takes it too
  ComeBackOver();
  if (hadSession) {
    Recording::Get().SessionStopped();
    Observer::Get().SessionEnded();
  }
  m_you.store(0);
  ForgetNpcPuppets();
  {
    std::lock_guard _(m_heldLock);
    m_heldPuppets.clear();
  }
  {
    // Anything it queued on its way out.
    std::lock_guard _(m_lock);
    m_events.clear();
  }
  {
    std::lock_guard _(m_tracksLock);
    m_tracks.clear();
    m_vehicles.clear();
    m_vehicleViews.clear();
    m_vehiclePace.clear();
  }
  {
    // No light follows another game's colours once the session is over
    // (Lights.reds' End says so too): left, a guest's lights stayed frozen
    // on the host's last colours, their own changes dropped by the hook.
    std::lock_guard _(m_lightsLock);
    m_lightsFollowed.clear();
  }
  std::lock_guard _(m_posesLock);
  m_poses.clear();
  m_actorPoses.clear();
  m_actorOut.clear();
  m_corpses.clear();
  m_corpseArrivals.clear();
}

bool Runtime::Started() const {
  std::lock_guard _(m_lock);
  return m_net != nullptr;
}

void Runtime::SubmitLocal(const proto::PlayerState &state) {
  Observer::Get().Local(state.position);
  // Stamped with the frame's moment, the one its position is of (FrameUs;
  // 0 while the session's clock is unknown: the endpoint stamps it).
  auto stamped = state;
  stamped.timeUs = FrameStampUs();
  std::lock_guard _(m_lock);
  m_local = stamped;
}

std::optional<proto::PlayerState> Runtime::TakeLocal() {
  std::lock_guard _(m_lock);
  return std::exchange(m_local, std::nullopt);
}

void Runtime::SubmitLocalPose(const proto::PoseState &read) {
  // Stamped with the moment of the frame it was read in (FrameUs), as our
  // V's state.
  auto pose = read;
  pose.timeUs = FrameStampUs();
  if (const auto loop = m_poseLoopback.load()) {
    auto looped = pose;
    looped.player = loop;
    looped.timeUs = FrameHostUs();
    std::lock_guard _(m_posesLock);
    looped.seq = ++m_loopSeq;
    m_poses[loop].Push(looped);
  }
  std::lock_guard _(m_lock);
  m_poseHistory.Push(net::NowUs(), pose);
  if (!m_poseHold)
    m_localPose = pose;
}

std::optional<proto::PoseState> Runtime::TakeLocalPose() {
  std::lock_guard _(m_lock);
  if (m_poseHold) {
    // Sent again now and then: a pose is unreliable, and the stream may stop
    // reading (V's entity changes in a replacer).
    const auto now = net::NowUs();
    if (now - m_poseHoldSentUs < 100'000)
      return std::nullopt;
    m_poseHoldSentUs = now;
    return m_poseHold;
  }
  return std::exchange(m_localPose, std::nullopt);
}

void Runtime::HoldLocalPose(std::uint64_t timeUs) {
  std::lock_guard _(m_lock);
  // No pose yet: nothing to hold, the live one goes on (the others hide
  // or show the body by the flags alone).
  m_poseHold = m_poseHistory.At(timeUs);
  m_poseHoldSentUs = 0;
  m_localPose.reset();
}

void Runtime::ReleaseLocalPose() {
  std::lock_guard _(m_lock);
  m_poseHold.reset();
}

bool Runtime::LocalPoseHeld() const {
  std::lock_guard _(m_lock);
  return m_poseHold.has_value();
}

void Runtime::SubmitLocalAppearance(proto::Appearance appearance) {
  std::lock_guard _(m_lock);
  NoteStandIn(appearance);
  m_localAppearance = std::move(appearance);
}

void Runtime::NoteStandIn(const proto::Appearance &appearance) {
  if (!appearance.look.empty() && appearance.body != proto::Body::Unknown)
    m_standIns[appearance.body] = appearance.look;
}

std::vector<proto::AppearanceKey> Runtime::StandInLook(proto::Body body) const {
  std::lock_guard _(m_lock);
  const auto it = m_standIns.find(body);
  return it == m_standIns.end() ? std::vector<proto::AppearanceKey>{} : it->second;
}

std::optional<proto::Appearance> Runtime::TakeLocalAppearance() {
  std::lock_guard _(m_lock);
  return std::exchange(m_localAppearance, std::nullopt);
}

void Runtime::PushRemoteAppearance(const proto::Appearance &appearance) {
  std::lock_guard _(m_lock);
  auto &[changes, latest] = m_appearances[appearance.player];
  ++changes;
  latest = appearance;
  NoteStandIn(appearance);
}

std::optional<proto::Appearance> Runtime::RemoteAppearance(proto::PlayerId player,
                                                           std::uint32_t &changes) {
  std::lock_guard _(m_lock);
  const auto it = m_appearances.find(player);
  changes = it == m_appearances.end() ? 0 : it->second.first;
  if (it == m_appearances.end())
    return std::nullopt;
  return it->second.second;
}

void Runtime::SubmitLocalHeld(const proto::Held &held) {
  std::lock_guard _(m_lock);
  m_localHeld = held;
}

std::optional<proto::Held> Runtime::TakeLocalHeld() {
  std::lock_guard _(m_lock);
  return std::exchange(m_localHeld, std::nullopt);
}

void Runtime::SubmitLocalShot(const proto::Shot &shot) {
  std::lock_guard _(m_lock);
  if (m_localShots.size() < 64)
    m_localShots.push_back(shot);
}

std::vector<proto::Shot> Runtime::TakeLocalShots() {
  std::lock_guard _(m_lock);
  return std::exchange(m_localShots, {});
}

void Runtime::PushRemoteHeld(const proto::Held &held) {
  std::lock_guard _(m_lock);
  auto &[changes, latest] = m_held[held.player];
  ++changes;
  latest = held;
}

std::optional<proto::Held> Runtime::RemoteHeld(proto::PlayerId player, std::uint32_t &changes) {
  std::lock_guard _(m_lock);
  const auto it = m_held.find(player);
  changes = it == m_held.end() ? 0 : it->second.first;
  if (it == m_held.end())
    return std::nullopt;
  return it->second.second;
}

void Runtime::PushRemoteShot(const proto::Shot &shot) {
  std::lock_guard _(m_lock);
  // Scripts drain these every frame; a pile-up means nobody is listening.
  if (Admit(m_remoteShots.size(), 256, Lost::RemoteShots))
    m_remoteShots.push_back({shot, net::NowUs()});
}

std::vector<proto::Shot> Runtime::TakeRemoteShots() {
  std::lock_guard _(m_lock);
  // A shot half a second old (a loading screen, a stall) is not drawn: a
  // burst of muzzle flashes at once would be wrong.
  consistency::DropStale(m_remoteShots, net::NowUs(), 500'000);
  std::vector<proto::Shot> out;
  NoteDepth(13, m_remoteShots.size());
  for (const auto &shot : std::exchange(m_remoteShots, {}))
    out.push_back(shot.value);
  return out;
}

void Runtime::SubmitLocalSeat(const proto::Seat &seat) {
  std::lock_guard _(m_lock);
  m_localSeat = seat;
}

std::optional<proto::Seat> Runtime::TakeLocalSeat() {
  std::lock_guard _(m_lock);
  return std::exchange(m_localSeat, std::nullopt);
}

void Runtime::SubmitLocalVehicle(const proto::VehicleState &vehicle) {
  // Stamped with the frame's moment, the one its position is of (FrameUs;
  // 0 while the session's clock is unknown: the endpoint stamps it).
  auto stamped = vehicle;
  stamped.timeUs = FrameStampUs();
  stamped.worldRate = engine::WorldRate(EngineFrame());
  if (ride::On())
    ride::NoteLocal(stamped, EngineFrame(), net::NowUs(), FrameUs(), FrameStepUs());
  std::lock_guard _(m_lock);
  m_localVehicle = stamped;
}

std::optional<proto::VehicleState> Runtime::TakeLocalVehicle() {
  std::lock_guard _(m_lock);
  return std::exchange(m_localVehicle, std::nullopt);
}

void Runtime::PushRemoteSeat(const proto::Seat &seat) {
  bool changed = false, another = false;
  {
    std::lock_guard _(m_lock);
    auto &[changes, latest] = m_seats[seat.player];
    changed = latest.vehicle != seat.vehicle || latest.owner != seat.owner;
    ++changes;
    latest = seat;
    if (seat.vehicle != 0) {
      // Another car than the last it sat in (the same again: it got back in).
      const std::pair car{seat.vehicle, seat.owner};
      const auto [last, first] = m_lastCars.try_emplace(seat.player, car);
      another = !first && last->second != car;
      last->second = car;
    }
  }
  if (!changed)
    return;
  std::lock_guard _(m_tracksLock);
  if (const auto car = m_vehicles.find(seat.player); car != m_vehicles.end()) {
    car->second.SeatChanged();
    if (another)
      car->second.AnotherCar();
  }
}

std::optional<proto::Seat> Runtime::RemoteSeat(proto::PlayerId player, std::uint32_t &changes) {
  std::lock_guard _(m_lock);
  const auto it = m_seats.find(player);
  changes = it == m_seats.end() ? 0 : it->second.first;
  if (it == m_seats.end())
    return std::nullopt;
  return it->second.second;
}

void Runtime::PushLights(proto::TrafficLights lights) {
  std::lock_guard _(m_lock);
  if (m_lightsIn.size() < 64)
    m_lightsIn.push_back(std::move(lights));
}

std::vector<proto::TrafficLights> Runtime::TakeLights() {
  std::lock_guard _(m_lock);
  return std::exchange(m_lightsIn, {});
}

void Runtime::NoteLightSaid(std::uint64_t entity, std::uint8_t color) {
  std::lock_guard _(m_lightsLock);
  if (m_lightsSaid.size() < 512)
    m_lightsSaid.push_back({.entity = entity, .color = color});
}

std::vector<proto::TrafficLight> Runtime::TakeLightsSaid() {
  std::lock_guard _(m_lightsLock);
  return std::exchange(m_lightsSaid, {});
}

void Runtime::FollowLights(std::vector<std::uint64_t> entities) {
  std::ranges::sort(entities);
  std::lock_guard _(m_lightsLock);
  m_lightsFollowed = std::move(entities);
}

bool Runtime::FollowsLight(std::uint64_t entity) const {
  std::lock_guard _(m_lightsLock);
  return std::ranges::binary_search(m_lightsFollowed, entity);
}

void Runtime::PushRemoteVehicle(const proto::VehicleState &vehicle) {
  const auto arrival = HostNowUs();
  if (ride::On())
    ride::NoteState(vehicle, net::NowUs(), arrival);
  sync::VehicleTrack::Pushed pushed;
  {
    std::lock_guard _(m_tracksLock);
    pushed = m_vehicles[vehicle.player].Push(vehicle);
    // Its own stream's pace (VehicleTrack::kDelaySlew), as a street car's.
    m_vehiclePace.try_emplace(vehicle.player, 30, sync::VehicleTrack::kDelaySlew)
        .first->second.Push(
            {.seq = vehicle.seq, .timeUs = vehicle.timeUs, .position = vehicle.position}, arrival);
  }
  // Rare, each said with its size (after the lock: VehicleOf waits on it).
  using Restart = sync::VehicleTrack::Restart;
  if (pushed.restart == Restart::ClockBack)
    log::Info("car of player {}: its stream started over at state {}: stamped {:.1f} ms before "
              "the newest (the driver's clock went back), {:.2f} m from it",
              vehicle.player, vehicle.seq, -pushed.gapS * 1e3f, pushed.apartM);
  else if (pushed.restart == Restart::NewStream)
    log::Info("car of player {}: a new stream from state {}: {:.1f} ms after the newest (past "
              "its guess), {:.2f} m from where the guess held the car",
              vehicle.player, vehicle.seq, pushed.gapS * 1e3f, pushed.apartM);
  if (pushed.frozen)
    log::Info("car of player {}: its driver's game is frozen (state {} said again): it brakes",
              vehicle.player, vehicle.seq);
}

std::optional<proto::Vec3> Runtime::SaidVehicleVelocity(proto::PlayerId player) {
  std::unique_lock lock(m_tracksLock);
  const auto car = m_vehicles.find(player);
  return car == m_vehicles.end() ? std::nullopt : car->second.SaidVelocity();
}

sync::VehicleView Runtime::VehicleOf(proto::PlayerId player, float stepS) {
  // The frame's moment, not our clock read now (FrameUs).
  const auto localUs = FrameUs();
  const auto now = m_clock.NowUs(localUs);
  std::unique_lock lock(m_tracksLock);
  const auto car = m_vehicles.find(player);
  if (car == m_vehicles.end())
    return {};
  const auto frame = EngineFrame();
  auto &drawn = m_vehicleViews[player];
  if (drawn.localUs != 0 &&
      (frame != 0 ? frame == drawn.frame
                  : localUs >= drawn.localUs && localUs - drawn.localUs < kVehicleViewReuseUs))
    return drawn.view;
  // As far back as its own stream needs (its states come 33 to 85 ms
  // apart, a body's 33: drawn with the body's 66 ms, most frames were
  // guesses past the newest state, riderec-61), no less than its driver's
  // body: that is the pace's floor, so the delay moves by kDelaySlew at
  // most either way, whichever of the two leads.
  std::uint64_t bodyUs = 0;
  if (const auto body = m_tracks.find(player); body != m_tracks.end() && !body->second.Empty())
    bodyUs = body->second.DelayUs();
  std::uint64_t delayUs = std::max<std::uint64_t>(100'000, bodyUs);
  std::uint64_t targetDelayUs = 0;
  if (const auto pace = m_vehiclePace.find(player); pace != m_vehiclePace.end()) {
    pace->second.FloorDelay(bodyUs);
    pace->second.At(now);
    delayUs = pace->second.DelayUs();
    if (ride::On())
      targetDelayUs = pace->second.TargetDelayUs();
  }
  // The moment smoothed: a step of the clock estimate or of the delay is
  // spread over frames, not a jolt of the car (and of a passenger's camera).
  const auto target = now > delayUs ? now - delayUs : 0;
  // The engine's own time this frame moves the copy (none read: the
  // render step).
  if (float engineStep = 0.f; stepS < 0.f && engine::EngineStep(engineStep, frame))
    stepS = engineStep;
  drawn.frame = frame;
  drawn.localUs = localUs;
  drawn.view = m_vehicleSmoothing.load(std::memory_order_relaxed)
                   ? car->second.Draw(localUs, target, stepS)
                   : car->second.At(target, stepS);
  const auto view = drawn.view;
  if (view.valid)
    runs::NoteCar({.player = player,
                   .bodyDelayUs = bodyUs,
                   .delayUs = delayUs,
                   .at = view.position,
                   .turn = view.orientation});
  // A put of the copy (rare), said once with its reason and size: the
  // frames before a new stream's first state are one put, not one a frame.
  using Put = sync::VehicleTrack::Put;
  const auto trace = car->second.LastTrace();
  const bool run = trace.put == Put::BeforeFirst &&
                   (drawn.lastPut == Put::First || drawn.lastPut == Put::BeforeFirst);
  const bool sayPut = trace.put != Put::None && !run;
  const auto snappedUs = trace.momentSnapUs;
  drawn.lastPut = trace.put;
  const auto sayPutNow = [&] {
    if (snappedUs != 0)
      log::Info("car of player {}: its moment taken at once, {:.1f} ms {} its target (more than "
                "{} ms: a step of the clock estimate or of the delay)",
                player, std::abs(static_cast<double>(snappedUs)) / 1e3,
                snappedUs > 0 ? "behind" : "ahead of", sync::RenderClock::kSnapUs / 1000);
    if (!sayPut)
      return;
    static constexpr const char *kWhy[] = {"",
                                           "first drawn or a new stream",
                                           "a frame longer than 1 s not drawn",
                                           "the moment before its stream's first state",
                                           "a jump of the car",
                                           "farther than 20 m off"};
    log::Info("car of player {}: put on its states ({}): {:.2f} m from where it was, moment "
              "{} us, newest state {} us",
              player, kWhy[static_cast<int>(trace.put)], trace.putM, trace.renderUs,
              trace.newestUs);
  };
  if (ride::On()) {
    const ride::Draw note{.player = player,
                          .engineFrame = EngineFrame(),
                          .clockUs = net::NowUs(),
                          .frameUs = localUs,
                          .frameStepUs = FrameStepUs(),
                          .hostNowUs = now,
                          .delayUs = delayUs,
                          .bodyDelayUs = bodyUs,
                          .targetDelayUs = targetDelayUs,
                          .targetUs = target,
                          .trace = car->second.LastTrace(),
                          .view = view};
    // Noted outside the lock: the net thread's PushRemoteVehicle waits on it.
    lock.unlock();
    ride::NoteDraw(note);
    sayPutNow();
    return view;
  }
  lock.unlock();
  sayPutNow();
  return view;
}

void Runtime::SubmitLocalTransit(const proto::Transit &transit) {
  std::lock_guard _(m_lock);
  m_localTransit = transit;
}

std::optional<proto::Transit> Runtime::TakeLocalTransit() {
  std::lock_guard _(m_lock);
  return std::exchange(m_localTransit, std::nullopt);
}

void Runtime::RequestRecording(std::string name) {
  std::lock_guard _(m_lock);
  m_recordingRequest = std::move(name);
}

std::optional<std::string> Runtime::TakeRecordingRequest() {
  std::lock_guard _(m_lock);
  return std::exchange(m_recordingRequest, std::nullopt);
}

void Runtime::PushRemoteTransit(const proto::Transit &transit) {
  std::lock_guard _(m_lock);
  auto &[changes, latest] = m_transits[transit.player];
  ++changes;
  latest = transit;
}

std::optional<proto::Transit> Runtime::RemoteTransit(proto::PlayerId player,
                                                     std::uint32_t &changes) {
  std::lock_guard _(m_lock);
  const auto it = m_transits.find(player);
  changes = it == m_transits.end() ? 0 : it->second.first;
  if (it == m_transits.end() || it->second.second.kind == proto::TransitKind::None)
    return std::nullopt;
  return it->second.second;
}

void Runtime::SubmitLocalRadio(proto::VehicleRadio radio, bool trackStarted, std::int32_t songMs) {
  const auto now = net::NowUs();
  std::lock_guard _(m_lock);
  // The song's start: its point read from the sound engine, else now if it
  // just began, kept while it plays on. On our own clock: a song outlives
  // sessions, each with its own host clock (the net thread puts it on the
  // session's, Runtime::HostOf).
  const auto played = static_cast<std::uint64_t>(songMs) * 1000;
  if (songMs >= 0 && radio.track != 0 && played < now)
    m_localTrackStartUs = now - played;
  else if (trackStarted && radio.track != 0)
    m_localTrackStartUs = now;
  else if (radio.track != m_localTrack)
    m_localTrackStartUs = 0;
  m_localTrack = radio.track;
  radio.trackStartUs = radio.on ? m_localTrackStartUs : 0;
  if (m_localRadios.size() < 16)
    m_localRadios.push_back(radio);
}

std::vector<proto::VehicleRadio> Runtime::TakeLocalRadios() {
  std::lock_guard _(m_lock);
  return std::exchange(m_localRadios, {});
}

void Runtime::PushRemoteRadio(const proto::VehicleRadio &radio) {
  std::lock_guard _(m_lock);
  auto &[changes, latest] = m_radios[radio.player];
  ++changes;
  latest = radio;
}

std::optional<proto::VehicleRadio> Runtime::RemoteRadio(proto::PlayerId player,
                                                        std::uint32_t &changes) {
  std::lock_guard _(m_lock);
  const auto it = m_radios.find(player);
  changes = it == m_radios.end() ? 0 : it->second.first;
  if (it == m_radios.end())
    return std::nullopt;
  return it->second.second;
}

void Runtime::SubmitWorld(const proto::World &world) {
  std::lock_guard _(m_lock);
  m_localWorld = world;
}

std::optional<proto::World> Runtime::TakeWorld() {
  std::lock_guard _(m_lock);
  return std::exchange(m_localWorld, std::nullopt);
}

void Runtime::PushHostWorld(const proto::World &world) {
  std::lock_guard _(m_lock);
  m_hostWorld = world;
  m_hostWorldAtUs = net::PeekNowUs();
  ++m_hostWorldChanges;
}

std::optional<proto::World> Runtime::HostWorld(std::uint32_t &changes) {
  std::lock_guard _(m_lock);
  changes = m_hostWorldChanges;
  if (!m_hostWorld)
    return std::nullopt;
  // As of now: a change of weather has gone on since the word came (a load of
  // ours stood in between, a tick of the script every 2 s).
  return weather::AsOf(*m_hostWorld, static_cast<float>(net::PeekNowUs() - m_hostWorldAtUs) / 1e6f);
}

void Runtime::SubmitLocalPaused(bool paused) {
  {
    std::lock_guard _(m_lock);
    m_localPaused = paused;
  }
  // The frames after the close are timed (NoteEngineFrame): a pause must
  // give the world back without a hitch.
  if (!paused)
    m_afterPauseFrames.store(kAfterPauseFrames, std::memory_order_relaxed);
}

bool Runtime::LoadingShown(std::uint64_t now) const {
  return observer::LoadingShown(LoadingSignUs(), LastGameFrameUs(), now);
}

bool Runtime::SkipHeld(std::uint64_t now) const { return observer::SkipHeld(SkipSignUs(), now); }

bool Runtime::HeldNotStalled(std::uint64_t now) const {
  return observer::HeldNotStalled(m_lastEngineFrameUs.load(std::memory_order_relaxed),
                                  LoadingShown(now) || SkipHeld(now), now);
}

void Runtime::NoteEngineFrame() {
  m_engineFrame.fetch_add(1, std::memory_order_relaxed);
  const auto now = net::NowUs();
  const auto last = m_lastEngineFrameUs.exchange(now, std::memory_order_relaxed);
  m_engineStepUs.store(last != 0 && now >= last ? now - last : 0, std::memory_order_relaxed);
  // A record ends on time even when no car is drawn any more.
  if (ride::On())
    ride::Poll(now);
  if (last == 0 || now < last)
    return;
  // The frame a session started in counts from its start (MarkEngineFrames).
  const auto mark = m_engineMarkUs.load(std::memory_order_relaxed);
  const auto gap = mark > last && mark < now ? now - mark : now - last;
  m_engineFrames.fetch_add(1, std::memory_order_relaxed);
  auto longest = m_engineLongestUs.load(std::memory_order_relaxed);
  while (gap > longest &&
         !m_engineLongestUs.compare_exchange_weak(longest, gap, std::memory_order_relaxed)) {
  }
  // The frames after our pause menu closed: the first's length and the
  // longest, in one line once they are timed.
  const auto left = m_afterPauseFrames.load(std::memory_order_relaxed);
  if (left == 0)
    return;
  const auto index = kAfterPauseFrames - left;
  if (index == 0) {
    m_afterPauseFirstUs = gap;
    m_afterPauseLongestUs = 0;
  }
  if (gap > m_afterPauseLongestUs) {
    m_afterPauseLongestUs = gap;
    m_afterPauseLongestAt = index + 1;
  }
  m_afterPauseFrames.store(left - 1, std::memory_order_relaxed);
  if (left == 1)
    log::Info("pause: after our menu closed, the first frame took {:.1f} ms, the longest of the "
              "next {} {:.1f} ms (frame {})",
              static_cast<double>(m_afterPauseFirstUs) / 1000.0, kAfterPauseFrames,
              static_cast<double>(m_afterPauseLongestUs) / 1000.0, m_afterPauseLongestAt);
}

std::optional<bool> Runtime::TakeLocalPaused() {
  std::lock_guard _(m_lock);
  return std::exchange(m_localPaused, std::nullopt);
}

void Runtime::SetRemotePaused(std::vector<proto::PlayerId> players) {
  std::lock_guard _(m_lock);
  if (players == m_remotePaused)
    return;
  m_remotePaused = std::move(players);
  ++m_remotePausedChanges;
}

void Runtime::SetRemoteSilent(std::vector<proto::PlayerId> players) {
  std::lock_guard _(m_lock);
  m_remoteSilent = std::move(players);
}

std::vector<proto::PlayerId> Runtime::RemoteSilent() {
  std::lock_guard _(m_lock);
  return m_remoteSilent;
}

std::vector<proto::PlayerId> Runtime::RemotePaused(std::uint32_t &changes) {
  std::lock_guard _(m_lock);
  changes = m_remotePausedChanges;
  return m_remotePaused;
}

void Runtime::SubmitLocalTime(const proto::TimeEffect &effect) {
  std::lock_guard _(m_lock);
  m_localTime = effect;
}

std::optional<proto::TimeEffect> Runtime::TakeLocalTime() {
  std::lock_guard _(m_lock);
  return std::exchange(m_localTime, std::nullopt);
}

bool Runtime::PushRemoteTime(const proto::TimeEffect &effect) {
  std::lock_guard _(m_lock);
  if (effect.abilities == 0) {
    ++m_remoteTimeChanges;
    m_remoteTimes.erase(effect.player);
    return true;
  }
  auto &had = m_remoteTimes[effect.player];
  const bool changed = had.abilities != effect.abilities || had.scale != effect.scale;
  had = effect;
  if (changed)
    ++m_remoteTimeChanges;
  return changed;
}

std::map<proto::PlayerId, proto::TimeEffect> Runtime::RemoteTimes(std::uint32_t &changes) {
  std::lock_guard _(m_lock);
  changes = m_remoteTimeChanges;
  return m_remoteTimes;
}

void Runtime::SubmitLocalElsewhere(const proto::Elsewhere &state) {
  std::lock_guard _(m_lock);
  m_localElsewhere = state;
}

std::optional<proto::Elsewhere> Runtime::TakeLocalElsewhere() {
  std::lock_guard _(m_lock);
  return std::exchange(m_localElsewhere, std::nullopt);
}

void Runtime::PushRemoteElsewhere(const proto::Elsewhere &state) {
  std::lock_guard _(m_lock);
  if (state.place == proto::Place::City)
    m_remoteElsewhere.erase(state.player);
  else
    m_remoteElsewhere[state.player] = state;
  ++m_remoteElsewhereChanges;
}

void Runtime::ClearRemoteElsewhere() {
  std::lock_guard _(m_lock);
  if (m_remoteElsewhere.empty())
    return;
  m_remoteElsewhere.clear();
  ++m_remoteElsewhereChanges;
}

std::map<proto::PlayerId, proto::Elsewhere> Runtime::RemoteElsewhere(std::uint32_t &changes) {
  std::lock_guard _(m_lock);
  changes = m_remoteElsewhereChanges;
  return m_remoteElsewhere;
}

void Runtime::NotePlayerName(proto::PlayerId player, std::string name) {
  std::lock_guard _(m_lock);
  m_names[player] = std::move(name);
}

std::string Runtime::PlayerName(proto::PlayerId player) {
  std::lock_guard _(m_lock);
  const auto it = m_names.find(player);
  return it == m_names.end() ? std::string{} : it->second;
}

std::uint32_t Runtime::SubmitRegroup(proto::Regroup offer) {
  std::lock_guard _(m_lock);
  offer.offer = ++m_regroupOffers;
  if (m_regroupOutbox.size() < 16)
    m_regroupOutbox.push_back(std::move(offer));
  return m_regroupOffers;
}

void Runtime::TakenFar(const travel::TakenFar::Place &at) {
  std::lock_guard _(m_lock);
  m_takenFar.Taken(at);
}

std::uint32_t Runtime::TakenFarLoading(bool loading) {
  proto::Regroup offer{.reason = proto::RegroupReason::Teleport};
  {
    std::lock_guard _(m_lock);
    const auto place = m_takenFar.Loading(loading);
    if (!place)
      return 0;
    offer.position = place->position;
    offer.yaw = place->yaw;
  }
  return SubmitRegroup(std::move(offer));
}

bool Runtime::TakenFarStands(const proto::Vec3 &at) {
  std::lock_guard _(m_lock);
  return m_takenFar.Stands(at);
}

void Runtime::TakenFarClear() {
  std::lock_guard _(m_lock);
  m_takenFar.Clear();
}

void Runtime::SubmitRegroupAnswer(const proto::RegroupAnswer &answer) {
  std::lock_guard _(m_lock);
  if (m_regroupOutbox.size() < 16)
    m_regroupOutbox.push_back(answer);
}

std::vector<proto::Message> Runtime::TakeRegroupOutbox() {
  std::lock_guard _(m_lock);
  return std::exchange(m_regroupOutbox, {});
}

void Runtime::PushRegroupEvent(RegroupEvent event) {
  std::lock_guard _(m_lock);
  // Scripts drain these every tick; a pile-up means nobody is listening.
  if (m_regroupEvents.size() < 32)
    m_regroupEvents.push_back(std::move(event));
}

std::vector<RegroupEvent> Runtime::TakeRegroupEvents() {
  std::lock_guard _(m_lock);
  NoteDepth(12, m_regroupEvents.size());
  return std::exchange(m_regroupEvents, {});
}

void Runtime::SubmitNpcSpawn(const proto::NpcSpawn &spawn) {
  std::lock_guard _(m_lock);
  m_npcOutbox.push_back(spawn);
}

void Runtime::SubmitNpcGone(const proto::NpcGone &gone) {
  std::lock_guard _(m_lock);
  m_npcOutbox.push_back(gone);
}

void Runtime::SubmitNpcHealth(const proto::NpcHealth &health) {
  std::lock_guard _(m_lock);
  m_npcOutbox.push_back(health);
}

void Runtime::SubmitNpcHit(const proto::NpcHit &hit) {
  std::lock_guard _(m_lock);
  m_npcOutbox.push_back(hit);
}

void Runtime::SubmitNpcEffect(const proto::NpcEffect &effect) {
  std::lock_guard _(m_lock);
  m_npcOutbox.push_back(effect);
}

void Runtime::SubmitNpcSeat(const proto::NpcSeat &seat) {
  std::lock_guard _(m_lock);
  m_npcOutbox.push_back(seat);
}

void Runtime::SubmitPlayerHit(const proto::PlayerHit &hit) {
  std::lock_guard _(m_lock);
  m_npcOutbox.push_back(hit);
}

void Runtime::PushPlayerHit(const proto::PlayerHit &hit) {
  const auto dealtUs = DealtHereUs(hit.timeUs);
  std::lock_guard _(m_lock);
  if (Admit(m_playerHits.size(), 256, Lost::PlayerHits))
    m_playerHits.push_back({hit, dealtUs});
}

std::vector<proto::PlayerHit> Runtime::TakePlayerHits() {
  std::lock_guard _(m_lock);
  // Hits that waited behind a loading screen, a stall or a cut link (their age
  // counts from when they were dealt) are not applied:
  // every queued hit at once would kill V the moment the world comes back.
  if (const auto stale =
          consistency::DropStale(m_playerHits, net::NowUs(), consistency::kPlayerHitMaxAgeUs))
    log::Info("consistency: {} hit(s) on our V dropped, too old to apply", stale);
  std::vector<proto::PlayerHit> out;
  NoteDepth(14, m_playerHits.size());
  for (const auto &hit : std::exchange(m_playerHits, {}))
    out.push_back(hit.value);
  return out;
}

void Runtime::SubmitShotAt(const proto::NpcShotAt &shot) {
  std::lock_guard _(m_lock);
  m_npcOutbox.push_back(shot);
}

void Runtime::PushShotAt(const proto::NpcShotAt &shot) {
  std::lock_guard _(m_lock);
  if (m_shotsAt.size() < 128)
    m_shotsAt.push_back(shot);
}

std::vector<proto::NpcShotAt> Runtime::TakeShotsAt() {
  std::lock_guard _(m_lock);
  NoteDepth(10, m_shotsAt.size());
  return std::exchange(m_shotsAt, {});
}

void Runtime::SubmitShotHit(const proto::ShotHit &hit) {
  std::lock_guard _(m_lock);
  m_npcOutbox.push_back(hit);
}

void Runtime::PushShotHit(const proto::ShotHit &hit) {
  std::lock_guard _(m_lock);
  if (m_shotHits.size() < 128)
    m_shotHits.push_back(hit);
}

std::vector<proto::ShotHit> Runtime::TakeShotHits() {
  std::lock_guard _(m_lock);
  NoteDepth(11, m_shotHits.size());
  return std::exchange(m_shotHits, {});
}

std::uint8_t Runtime::NpcDetected(proto::NpcId npc) {
  std::lock_guard _(m_lock);
  const auto it = m_npcDetected.find(npc);
  return it == m_npcDetected.end() ? 0 : it->second.first;
}

void Runtime::SubmitNpcStates(proto::NpcStates states, bool partial) {
  // When our game read them: the velocities (NpcVelocities) and the
  // receivers' timeline go by it, not by when the net thread sends them
  // (0 before this session's clock is known: the endpoint stamps it).
  const auto now = HostNowUs();
  states.timeUs = FrameStampUs();
  {
    // Where our NPCs were, for judging the guests' requests (ReachOf).
    std::lock_guard _(m_reachLock);
    for (const auto &entry : states.npcs)
      m_reach.Push(kNpcPuppetBase + entry.npc, now, entry.position);
  }
  std::lock_guard _(m_lock);
  // Taken every net pass (a few ms): more waiting is a stalled net thread,
  // whose oldest go.
  if (m_npcStates.size() >= 8)
    m_npcStates.erase(m_npcStates.begin());
  m_npcStates.push_back({std::move(states), partial});
}

lagcomp::Reach Runtime::ReachOf(proto::PlayerId player, proto::NpcId npc,
                                const proto::Vec3 &puppetAt, const proto::Vec3 &npcAt,
                                float limit) {
  std::uint32_t rttMs = 0;
  for (const auto &info : Status().players)
    if (info.id == player && info.pingMs > 0)
      rttMs = static_cast<std::uint32_t>(info.pingMs);
  const auto now = HostNowUs();
  std::lock_guard _(m_reachLock);
  return lagcomp::Check(m_reach.Of(player), m_reach.Of(kNpcPuppetBase + npc), puppetAt, npcAt, now,
                        rttMs, limit);
}

interact::Reach Runtime::ReachOfObject(proto::PlayerId player, const proto::Vec3 &claimed,
                                       const proto::Vec3 &object, std::uint64_t askedUs,
                                       std::uint64_t arrivalUs) {
  std::uint32_t rttMs = 0;
  for (const auto &info : Status().players)
    if (info.id == player && info.pingMs > 0)
      rttMs = static_cast<std::uint32_t>(info.pingMs);
  std::lock_guard _(m_reachLock);
  return interact::CheckReach(m_reach.Of(player), claimed, object, askedUs, arrivalUs, rttMs);
}

std::vector<proto::Message> Runtime::TakeNpcOutbox() {
  std::lock_guard _(m_lock);
  NoteDepth(6, m_npcOutbox.size());
  return std::exchange(m_npcOutbox, {});
}

std::vector<Runtime::NpcStatesOut> Runtime::TakeNpcStates() {
  std::lock_guard _(m_lock);
  return std::exchange(m_npcStates, {});
}

void Runtime::PushNpcEvent(const NpcEvent &event) {
  std::lock_guard _(m_lock);
  if (Admit(m_npcEvents.size(), 1024, Lost::NpcEvents))
    m_npcEvents.push_back(event);
}

std::vector<NpcEvent> Runtime::TakeNpcEvents() {
  std::lock_guard _(m_lock);
  NoteDepth(1, m_npcEvents.size());
  return std::exchange(m_npcEvents, {});
}

void Runtime::SubmitNpcAction(const proto::NpcAction &action) {
  std::lock_guard _(m_lock);
  m_npcOutbox.push_back(action);
}

void Runtime::SubmitNpcHold(const proto::NpcHold &hold) {
  std::lock_guard _(m_lock);
  m_npcOutbox.push_back(hold);
}

void Runtime::SubmitNpcCue(const proto::NpcCue &cue) {
  std::lock_guard _(m_lock);
  m_npcOutbox.push_back(cue);
}

void Runtime::SubmitNpcActionReply(proto::PlayerId player, const proto::NpcActionReply &reply) {
  std::lock_guard _(m_lock);
  m_npcReplies.emplace_back(player, reply);
}

std::vector<std::pair<proto::PlayerId, proto::NpcActionReply>> Runtime::TakeNpcReplies() {
  std::lock_guard _(m_lock);
  return std::exchange(m_npcReplies, {});
}

void Runtime::PushActionEvent(const ActionEvent &event) {
  std::lock_guard _(m_lock);
  // Scripts drain these every frame; a pile-up means nobody is listening.
  if (m_actionEvents.size() < 256) {
    m_actionEvents.push_back(event);
    if (event.atUs == 0)
      m_actionEvents.back().atUs = net::NowUs();
  }
}

std::vector<ActionEvent> Runtime::TakeActionEvents() {
  std::lock_guard _(m_lock);
  // A player's request that waited behind a stall or a loading screen is void:
  // its V's grab or takedown is over on its game, which may not even be the
  // one now under that id (soak-host 2026-12-05, a stall of 144 s). The
  // endpoint expects no answer past Endpoint::kAskLapsedUs. A let-go stands
  // (takedowns::VoidWhenLate). Answers, holds and cues are state: kept.
  const auto now = net::NowUs();
  std::erase_if(m_actionEvents, [&](const ActionEvent &event) {
    return event.kind == ActionEvent::Kind::Request && now > event.atUs &&
           now - event.atUs > takedowns::kRequestStaleUs && takedowns::VoidWhenLate(event.action);
  });
  NoteDepth(3, m_actionEvents.size());
  return std::exchange(m_actionEvents, {});
}

void Runtime::HoldPuppet(proto::PlayerId player, bool hold) {
  std::lock_guard _(m_heldLock);
  if (hold)
    m_heldPuppets.insert(player);
  else
    m_heldPuppets.erase(player);
}

bool Runtime::IsPuppetHeld(proto::PlayerId player) const {
  std::lock_guard _(m_heldLock);
  return m_heldPuppets.contains(player);
}

Runtime::Placement Runtime::PlacementOf(proto::PlayerId player) const {
  Placement placement;
  {
    std::lock_guard _(m_lock);
    if (const auto seat = m_seats.find(player); seat != m_seats.end())
      placement.seated = seat->second.second.vehicle != 0;
    if (const auto ride = m_transits.find(player); ride != m_transits.end())
      placement.riding = ride->second.second.kind == proto::TransitKind::Metro ||
                         ride->second.second.kind == proto::TransitKind::Along;
  }
  placement.held = IsPuppetHeld(player);
  return placement;
}

void Runtime::SubmitLocalVitals(const proto::Vitals &vitals) {
  std::lock_guard _(m_lock);
  m_localVitals = vitals;
}

std::optional<proto::Vitals> Runtime::TakeLocalVitals() {
  std::lock_guard _(m_lock);
  return std::exchange(m_localVitals, std::nullopt);
}

void Runtime::SetOthersLives(std::vector<proto::Vitals> others) {
  std::lock_guard _(m_lock);
  if (others == m_othersLives)
    return;
  m_othersLives = std::move(others);
  ++m_othersLivesChanges;
}

std::vector<proto::Vitals> Runtime::OthersLives(std::uint32_t &changes) {
  std::lock_guard _(m_lock);
  changes = m_othersLivesChanges;
  return m_othersLives;
}

void Runtime::SubmitRevive(const proto::Revive &revive) {
  std::lock_guard _(m_lock);
  if (m_localRevives.size() < 32)
    m_localRevives.push_back(revive);
}

std::vector<proto::Revive> Runtime::TakeLocalRevives() {
  std::lock_guard _(m_lock);
  return std::exchange(m_localRevives, {});
}

void Runtime::PushRevive(const proto::Revive &revive) {
  std::lock_guard _(m_lock);
  if (m_revives.size() < 32)
    m_revives.push_back(revive);
}

std::vector<proto::Revive> Runtime::TakeRevives() {
  std::lock_guard _(m_lock);
  return std::exchange(m_revives, {});
}

void Runtime::NoteSessionLost() {
  std::lock_guard _(m_lock);
  ++m_sessionLosses;
}

std::uint32_t Runtime::SessionLosses() {
  std::lock_guard _(m_lock);
  return m_sessionLosses;
}

void Runtime::SubmitHack(const proto::Message &message) {
  std::lock_guard _(m_lock);
  if (m_hackOutbox.size() < 256)
    m_hackOutbox.push_back(message);
}

std::vector<proto::Message> Runtime::TakeHackOutbox() {
  std::lock_guard _(m_lock);
  NoteDepth(7, m_hackOutbox.size());
  return std::exchange(m_hackOutbox, {});
}

void Runtime::PushHackEvent(const HackEvent &event) {
  std::lock_guard _(m_lock);
  // Scripts drain these every frame; a pile-up means nobody is listening.
  if (Admit(m_hackEvents.size(), 512, Lost::HackEvents)) {
    m_hackEvents.push_back(event);
    if (event.atUs == 0)
      m_hackEvents.back().atUs = net::NowUs();
  }
}

std::vector<HackEvent> Runtime::TakeHackEvents() {
  std::lock_guard _(m_lock);
  // An NPC's hack on our V that waited behind a loading screen is void (its
  // netrunner is likely gone); so is a guest's upload that waited longer
  // than it lasts (over on its game: soak-host 2026-12-05, a stall of 144 s);
  // upload states and effects are state: kept.
  const auto now = net::NowUs();
  std::erase_if(m_hackEvents, [&](const HackEvent &event) {
    if (now <= event.atUs)
      return false;
    const auto waited = now - event.atUs;
    if (event.kind == HackEvent::Kind::Upload)
      return waited > (event.seconds > 0.f ? static_cast<std::uint64_t>(event.seconds * 1e6f) : 0) +
                          1'000'000;
    return event.kind == HackEvent::Kind::PlayerHack && waited > 3'000'000;
  });
  NoteDepth(4, m_hackEvents.size());
  return std::exchange(m_hackEvents, {});
}

void Runtime::SubmitLoot(proto::Message message) {
  std::lock_guard _(m_lock);
  // (Never a claim: unheard, its thing lay there still for the others.)
  if (m_lootOutbox.size() < 256 || std::holds_alternative<proto::LootTaken>(message))
    m_lootOutbox.push_back(std::move(message));
}

std::vector<proto::Message> Runtime::TakeLootOutbox() {
  std::lock_guard _(m_lock);
  NoteDepth(8, m_lootOutbox.size());
  return std::exchange(m_lootOutbox, {});
}

void Runtime::PushLoot(proto::Message message) {
  std::lock_guard _(m_lock);
  // (Nor who took what: behind a loading screen nothing reads them.)
  if (m_lootInbox.size() < 1024 || std::holds_alternative<proto::LootTaken>(message))
    m_lootInbox.push_back(std::move(message));
}

std::vector<proto::Message> Runtime::TakeLoot() {
  std::lock_guard _(m_lock);
  NoteDepth(5, m_lootInbox.size());
  return std::exchange(m_lootInbox, {});
}

void Runtime::SubmitDevice(proto::Message message) {
  std::lock_guard _(m_lock);
  m_deviceOutbox.Push(std::move(message));
}

std::vector<proto::Message> Runtime::TakeDeviceOutbox() {
  std::lock_guard _(m_lock);
  return m_deviceOutbox.Take(m_deviceOutbox.Size());
}

void Runtime::PushDevice(proto::Message message) {
  std::lock_guard _(m_lock);
  // Room for a whole record at a join (devices::kMaxDevices) and more, held
  // past it through a burst or a loading screen (consistency::Admit); what
  // does not fit is put right by the device digest (`device not matched`).
  const auto past = Takes(m_deviceInbox.Size(), m_deviceInbox.Most());
  m_deviceInbox.Push(std::move(message), past);
}

std::vector<proto::Message> Runtime::TakeDevices() {
  std::lock_guard _(m_lock);
  return m_deviceInbox.Take(devices::kDevicePage);
}

std::uint64_t Runtime::TakeDevicesDropped() {
  std::lock_guard _(m_lock);
  return m_deviceOutbox.TakeDropped() + m_deviceInbox.TakeDropped();
}

void Runtime::SubmitBreach(proto::Breach breach) {
  std::lock_guard _(m_lock);
  if (m_breachOutbox.size() < 64)
    m_breachOutbox.push_back(std::move(breach));
}

std::vector<proto::Breach> Runtime::TakeBreachOutbox() {
  std::lock_guard _(m_lock);
  return std::exchange(m_breachOutbox, {});
}

void Runtime::PushBreach(proto::Message message) {
  std::lock_guard _(m_lock);
  if (Admit(m_breachInbox.size(), 256, Lost::Breaches))
    m_breachInbox.push_back(std::move(message));
}

std::vector<proto::Message> Runtime::TakeBreaches() {
  std::lock_guard _(m_lock);
  return std::exchange(m_breachInbox, {});
}

void Runtime::SubmitObject(proto::Message message) {
  std::lock_guard _(m_lock);
  if (m_objectOutbox.size() < 512)
    m_objectOutbox.push_back(std::move(message));
}

std::vector<proto::Message> Runtime::TakeObjectOutbox() {
  std::lock_guard _(m_lock);
  return std::exchange(m_objectOutbox, {});
}

void Runtime::PushObject(proto::Message message) {
  std::lock_guard _(m_lock);
  if (Admit(m_objectInbox.size(), 1024, Lost::Objects))
    m_objectInbox.push_back(std::move(message));
}

std::vector<proto::Message> Runtime::TakeObjects() {
  std::lock_guard _(m_lock);
  return std::exchange(m_objectInbox, {});
}

void Runtime::PushPropPush(const proto::PropPush &push) {
  std::lock_guard _(m_lock);
  if (Admit(m_pushInbox.size(), 256, Lost::PropPushes))
    m_pushInbox.emplace_back(push, net::NowUs());
}

std::vector<proto::PropPush> Runtime::TakePropPushes() {
  std::lock_guard _(m_lock);
  std::vector<proto::PropPush> out;
  out.reserve(m_pushInbox.size());
  for (auto &[push, at] : m_pushInbox)
    out.push_back(push);
  m_pushInbox.clear();
  return out;
}

std::vector<proto::PropPush> Runtime::TakeUnheardPushes(std::uint64_t nowUs) {
  std::lock_guard _(m_lock);
  std::vector<proto::PropPush> out;
  std::erase_if(m_pushInbox, [&](const auto &entry) {
    if (!props::PushUnheard(entry.second, nowUs))
      return false;
    out.push_back(entry.first);
    return true;
  });
  return out;
}

void Runtime::PushNpcStates(const proto::NpcStates &states, proto::PlayerId you) {
  {
    // Each owner's states list every NPC it shares, ten times a second: an
    // NPC not heard of for a second detects nobody any more.
    const auto now = HostNowUs();
    std::lock_guard _(m_lock);
    m_detectedFor = you;
    for (const auto &entry : states.npcs)
      m_npcDetected[entry.npc] = {entry.detected, now};
    std::erase_if(m_npcDetected, [&](const auto &entry) {
      return static_cast<std::int64_t>(now - entry.second.second) > 1'000'000;
    });
  }
  // Each NPC is a track of its own, drawn like a remote player (one lock
  // for them all: this comes up to 30 times a second with up to 48), with
  // its owner's velocity: a late state is carried on.
  const auto arrival = HostNowUs();
  std::lock_guard _(m_tracksLock);
  for (const auto &entry : states.npcs) {
    proto::PlayerState state;
    state.player = kNpcPuppetBase + entry.npc;
    state.seq = states.seq;
    state.timeUs = states.timeUs;
    state.position = entry.position;
    state.orientation = sync::FromYaw(entry.yaw);
    state.velocity = entry.velocity;
    m_tracks.try_emplace(state.player).first->second.Push(state, arrival);
  }
}

void Runtime::SubmitNpcAnim(const proto::NpcAnim &anim) {
  std::lock_guard _(m_lock);
  // Into the outbox's last message when it is a batch with room, so a state
  // follows its NPC's spawn and the net thread sends one message per batch.
  if (!m_npcOutbox.empty())
    if (auto *batch = std::get_if<proto::NpcAnims>(&m_npcOutbox.back());
        batch && batch->npcs.size() < proto::kMaxNpcAnims) {
      batch->npcs.push_back(anim);
      return;
    }
  m_npcOutbox.push_back(proto::NpcAnims{.npcs = {anim}});
}

void Runtime::SubmitNpcShot(const proto::NpcShot &shot) {
  std::lock_guard _(m_lock);
  m_npcOutbox.push_back(shot);
}

void Runtime::SubmitNpcReaction(const proto::NpcReaction &reaction) {
  std::lock_guard _(m_lock);
  m_npcOutbox.push_back(reaction);
}

void Runtime::SubmitNpcVoice(const proto::NpcVoice &voice) {
  std::lock_guard _(m_lock);
  m_npcOutbox.push_back(voice);
}

void Runtime::PushNpcAnims(const proto::NpcAnims &anims) {
  std::lock_guard _(m_lock);
  for (const auto &anim : anims.npcs)
    if (m_npcAnimsIn.size() < 1024)
      m_npcAnimsIn.push_back(anim);
}

std::vector<proto::NpcAnim> Runtime::TakeNpcAnims() {
  std::lock_guard _(m_lock);
  NoteDepth(2, m_npcAnimsIn.size());
  return std::exchange(m_npcAnimsIn, {});
}

void Runtime::PushNpcShot(const proto::NpcShot &shot) {
  std::lock_guard _(m_lock);
  if (m_npcShotsIn.size() < 256)
    m_npcShotsIn.push_back(shot);
}

std::vector<proto::NpcShot> Runtime::TakeNpcShots() {
  std::lock_guard _(m_lock);
  NoteDepth(9, m_npcShotsIn.size());
  return std::exchange(m_npcShotsIn, {});
}

std::int32_t Runtime::NpcsDetectingUs() {
  const auto now = HostNowUs();
  std::lock_guard _(m_lock);
  // An owner that went quiet (or left): nobody can be hunting us on its say.
  // (Signed: the clock offset may move a stamp a little into the future.)
  const auto you = m_detectedFor;
  const auto ours = you >= 1 && you <= 8 ? static_cast<std::uint8_t>(1u << (you - 1)) : 0;
  std::int32_t detecting = 0;
  for (const auto &[npc, entry] : m_npcDetected)
    if ((entry.first & ours) && static_cast<std::int64_t>(now - entry.second) <= 3'000'000)
      ++detecting;
  return detecting;
}

float Runtime::NpcAwarenessOfUs(proto::NpcId npc) {
  const auto now = HostNowUs();
  std::lock_guard _(m_lock);
  const auto it = m_awarenessOfUs.find(npc);
  if (it == m_awarenessOfUs.end() || static_cast<std::int64_t>(now - it->second.second) > 1'000'000)
    return 0.f;
  return it->second.first;
}

void Runtime::PushNpcAwareness(const proto::NpcAwareness &awareness, proto::PlayerId you) {
  // Each owner lists the NPCs noticing someone, five times a second: one
  // left out is no longer noticing us, and its entry goes stale.
  const auto now = HostNowUs();
  std::lock_guard _(m_lock);
  for (const auto &entry : awareness.entries)
    if (entry.player == you)
      m_awarenessOfUs[entry.npc] = {static_cast<float>(entry.level) / 255.f, now};
  std::erase_if(m_awarenessOfUs, [&](const auto &entry) {
    return static_cast<std::int64_t>(now - entry.second.second) > 400'000;
  });
}

void Runtime::SubmitNpcAwareness(proto::NpcAwareness awareness) {
  std::lock_guard _(m_lock);
  m_localAwareness = std::move(awareness);
}

std::optional<proto::NpcAwareness> Runtime::TakeNpcAwareness() {
  std::lock_guard _(m_lock);
  return std::exchange(m_localAwareness, std::nullopt);
}

void Runtime::SubmitLocalStealth(const proto::Stealth &stealth) {
  std::lock_guard _(m_lock);
  m_localStealth = stealth;
}

std::optional<proto::Stealth> Runtime::TakeLocalStealth() {
  std::lock_guard _(m_lock);
  return std::exchange(m_localStealth, std::nullopt);
}

void Runtime::PushRemoteStealth(const proto::Stealth &stealth) {
  std::lock_guard _(m_lock);
  auto &[changes, latest] = m_stealth[stealth.player];
  ++changes;
  latest = stealth;
}

std::optional<proto::Stealth> Runtime::RemoteStealth(proto::PlayerId player,
                                                     std::uint32_t &changes) {
  std::lock_guard _(m_lock);
  const auto it = m_stealth.find(player);
  changes = it == m_stealth.end() ? 0 : it->second.first;
  if (it == m_stealth.end())
    return std::nullopt;
  return it->second.second;
}

void Runtime::SubmitLocalNoise(const proto::Noise &noise) {
  std::lock_guard _(m_lock);
  // Footsteps come every frame of a run: a few a second are enough for an
  // NPC to hear the V (presence::NoiseGate).
  if (!m_noiseGate.ShouldSend(noise.stim, net::NowUs()))
    return;
  if (m_localNoises.size() < 32)
    m_localNoises.push_back(noise);
}

std::vector<proto::Noise> Runtime::TakeLocalNoises() {
  std::lock_guard _(m_lock);
  return std::exchange(m_localNoises, {});
}

void Runtime::PushRemoteNoise(const proto::Noise &noise) {
  std::lock_guard _(m_lock);
  if (m_remoteNoises.size() < 64)
    m_remoteNoises.push_back({noise, net::NowUs()});
}

std::vector<proto::Noise> Runtime::TakeRemoteNoises() {
  std::lock_guard _(m_lock);
  // A gunshot a second old is not heard now.
  consistency::DropStale(m_remoteNoises, net::NowUs(), 1'000'000);
  std::vector<proto::Noise> out;
  for (const auto &noise : std::exchange(m_remoteNoises, {}))
    out.push_back(noise.value);
  return out;
}

void Runtime::SetShared(const std::map<proto::NpcId, proto::NpcSpawn> &npcs,
                        const std::map<proto::PlayerId, proto::PlayerInfo> &players) {
  std::lock_guard _(m_lock);
  m_sharedNpcs = npcs;
  m_roster = players;
}

bool Runtime::IsNpcShared(proto::NpcId npc) {
  std::lock_guard _(m_lock);
  return m_sharedNpcs.contains(npc);
}

std::vector<proto::NpcSpawn> Runtime::SharedNpcs() {
  std::lock_guard _(m_lock);
  std::vector<proto::NpcSpawn> out;
  out.reserve(m_sharedNpcs.size());
  for (const auto &[id, spawn] : m_sharedNpcs)
    out.push_back(spawn);
  return out;
}

bool Runtime::InRoster(proto::PlayerId player) {
  std::lock_guard _(m_lock);
  return m_roster.contains(player);
}

std::vector<proto::PlayerInfo> Runtime::RosterPlayers() {
  std::lock_guard _(m_lock);
  std::vector<proto::PlayerInfo> out;
  for (const auto &[id, info] : m_roster)
    out.push_back(info);
  return out;
}

void Runtime::RequestEpoch(std::uint8_t reason) {
  if (Observer::On()) {
    constexpr const char *kReasons[] = {"join",      "loading screen",  "fast travel",
                                        "time skip", "frozen and back", "moved"};
    Observer::Get().Note("epoch", reason < std::size(kReasons) ? kReasons[reason] : "?");
  }
  std::lock_guard _(m_lock);
  // (A move says less than a rebuild not taken yet.)
  if (reason == proto::kEpochMoved && m_epochRequest)
    return;
  m_epochRequest = reason;
}

std::optional<std::uint8_t> Runtime::TakeEpochRequest() {
  std::lock_guard _(m_lock);
  return std::exchange(m_epochRequest, std::nullopt);
}

namespace {
constexpr std::array<std::string_view, static_cast<std::size_t>(Runtime::Lost::Count)> kLostNames =
    {
        "remote shots",  "player hits",   "npc events",    "hack events",
        "breaches",      "objects",       "prop pushes",   "street outbox",
        "street events", "wheels outbox", "wheels events",
};
} // namespace

bool Runtime::Takes(std::size_t depth, std::size_t cap) const {
  if (depth < cap)
    return true;
  const auto now = net::NowUs();
  const auto tick = LastGameFrameUs();
  const auto since = tick == 0 || now < tick ? ~std::uint64_t{0} : now - tick;
  return consistency::Admit(depth, cap, since, HeldNotStalled(now));
}

bool Runtime::Admit(std::size_t depth, std::size_t cap, Lost queue) {
  if (Takes(depth, cap))
    return true;
  ++m_lost[static_cast<std::size_t>(queue)];
  return false;
}

bool Runtime::Room(std::size_t depth, std::size_t cap, Lost queue) {
  if (depth < cap)
    return true;
  ++m_lost[static_cast<std::size_t>(queue)];
  return false;
}

Runtime::Overflows Runtime::TakeOverflows() {
  Overflows out;
  std::lock_guard _(m_lock);
  for (std::size_t i = 0; i < m_lost.size(); ++i)
    if (const auto n = std::exchange(m_lost[i], 0)) {
      out.dropped += n;
      out.which += std::format("{}{} {}", out.which.empty() ? "" : ", ", kLostNames[i], n);
    }
  return out;
}

void Runtime::ResetSession() {
  PresenceState::Get().Reset();
  {
    std::lock_guard _(m_reachLock);
    m_reach.Clear();
  }
  {
    std::lock_guard _(m_lock);
    m_localShots.clear();
    m_remoteShots.clear();
    m_npcOutbox.clear();
    m_npcStates.clear();
    m_npcEvents.clear();
    m_playerHits.clear();
    m_hackOutbox.clear();
    m_hackEvents.clear();
    m_npcDetected.clear();
    m_awarenessOfUs.clear();
    m_localAwareness.reset();
    m_localNoises.clear();
    m_noiseGate.Reset();
    m_remoteNoises.clear();
    m_sharedNpcs.clear();
    m_roster.clear();
    m_epochRequest.reset();
    // Bags, claims, revives and offers name the old session's numbers.
    m_lootOutbox.clear();
    m_lootInbox.clear();
    m_deviceOutbox.Clear();
    m_deviceInbox.Clear();
    m_breachOutbox.clear();
    m_breachInbox.clear();
    m_objectOutbox.clear();
    m_objectInbox.clear();
    m_pushInbox.clear();
    m_localRevives.clear();
    m_revives.clear();
    m_regroupOutbox.clear();
    m_takenFar.Clear();
    m_regroupEvents.clear();
    // The street: the next session's ids are other vehicles, and nobody is
    // wanted in it until its game says so.
    m_streetOutbox.clear();
    m_racerSpawns.clear();
    m_trafficStates.clear();
    m_streetEvents.clear();
    m_sharedTraffic.clear();
    m_trafficStatus.clear();
    m_trafficShown.clear();
    m_trafficOwners.clear();
    m_heat.clear();
    // Vehicle combat: the next session's vehicles are named anew (our car
    // too: by our player id in it); the scripts say our car's damage again.
    m_wheelsOutbox.clear();
    m_wheelsEvents.clear();
    m_vehicleDamage.clear();
    m_gunners.clear();
    m_aims.clear();
    m_seatCombat.clear();
    m_bumps.Clear();
    m_streetBumps.Clear();
    m_ownDamage.clear();
    m_ownSaidDestroyed.clear();
    m_ownBodies.Clear();
    // The old host's clock and weather are not the next host's: none until
    // it says its own (the count moves, so World.reds sees a fresh state with
    // nothing in it and leaves our weather be).
    if (m_hostWorld) {
      m_hostWorld.reset();
      ++m_hostWorldChanges;
    }
    // The next session names its players itself (a number may be reused).
    m_names.clear();
  }
  // The NPCs' poses and rig tracks (scenes): the next session's ids are
  // other NPCs.
  ForgetActorPoses();
  // The NPCs' tracks: the next session's ids are other NPCs.
  std::lock_guard _(m_tracksLock);
  std::erase_if(m_tracks, [](const auto &entry) { return entry.first >= kNpcPuppetBase; });
  m_trafficTracks.clear();
  m_trafficPace.clear();
}

void Runtime::SubmitStreet(proto::Message message) {
  std::lock_guard _(m_lock);
  if (Room(m_streetOutbox.size(), 2048, Lost::StreetOut))
    m_streetOutbox.push_back(std::move(message));
}

void Runtime::MarkRacerSpawn(proto::TrafficId id) {
  std::lock_guard _(m_lock);
  if (Room(m_racerSpawns.size(), 2048, Lost::StreetOut))
    m_racerSpawns.insert(id);
}

bool Runtime::TakeRacerSpawn(proto::TrafficId id) {
  std::lock_guard _(m_lock);
  return m_racerSpawns.erase(id) > 0;
}

std::vector<proto::Message> Runtime::TakeStreetOutbox() {
  std::lock_guard _(m_lock);
  return std::exchange(m_streetOutbox, {});
}

void Runtime::SubmitTrafficCars(std::span<const traffic::Car> cars,
                                std::span<const proto::Vec3> viewers, bool nearOnly) {
  // When our game read them (the receivers' timeline goes by it; 0 before
  // this session's clock is known: the endpoint stamps it).
  proto::TrafficStates states{.timeUs = FrameStampUs()};
  states.cars = nearOnly ? traffic::PickNear(cars, viewers) : m_trafficBudget.Pick(cars, viewers);
  if (states.cars.empty())
    return;
  states.worldRate = engine::WorldRate(EngineFrame());
  std::lock_guard _(m_lock);
  // Taken every net pass: more waiting is a stalled net thread.
  if (m_trafficStates.size() >= 8)
    m_trafficStates.erase(m_trafficStates.begin());
  m_trafficStates.push_back(std::move(states));
}

std::vector<proto::TrafficStates> Runtime::TakeTrafficStates() {
  std::lock_guard _(m_lock);
  return std::exchange(m_trafficStates, {});
}

void Runtime::PushStreetEvent(StreetEvent event) {
  if (event.atUs == 0)
    event.atUs = net::NowUs();
  std::lock_guard _(m_lock);
  if (Admit(m_streetEvents.size(), 2048, Lost::StreetEvents))
    m_streetEvents.push_back(std::move(event));
}

std::vector<StreetEvent> Runtime::TakeStreetEvents() {
  std::lock_guard _(m_lock);
  // A hit or a crime that waited behind a loading screen is worth nothing:
  // a pile of them at once would wreck a car, or cost five stars, the
  // moment the world comes back. What is shared is state: always applied.
  const auto now = net::NowUs();
  const auto before = m_streetEvents.size();
  std::erase_if(m_streetEvents, [&](const StreetEvent &event) {
    const bool timed =
        event.kind == StreetEvent::Kind::Hit || event.kind == StreetEvent::Kind::Crime;
    return timed && now > event.atUs && now - event.atUs > 3'000'000;
  });
  if (const auto stale = before - m_streetEvents.size())
    log::Info("consistency: {} vehicle hit(s) or crime(s) dropped, too old to apply", stale);
  return std::exchange(m_streetEvents, {});
}

void Runtime::PushTrafficStates(const proto::TrafficStates &states) {
  const auto arrival = HostNowUs();
  std::lock_guard _(m_tracksLock);
  for (const auto &entry : states.cars) {
    const auto car = traffic::Unpack(entry);
    const proto::VehicleState state{.seq = states.seq,
                                    .timeUs = states.timeUs,
                                    .position = car.position,
                                    .orientation = car.orientation,
                                    .velocity = car.velocity,
                                    .worldRate = states.worldRate};
    // Street cars are drawn as before 0.4.1 (VehicleTrack::SetAsBefore):
    // the follower is proven on player cars only.
    auto [track, added] = m_trafficTracks.try_emplace(entry.id);
    if (added)
      track->second.SetAsBefore(true);
    track->second.Push(state);
    auto &lamps = m_trafficLamps[entry.id];
    if (lamps.empty() || lamps.back().first <= states.timeUs) {
      lamps.emplace_back(states.timeUs, car.lamps);
      if (lamps.size() > 16)
        lamps.erase(lamps.begin());
    }
    m_trafficPace.try_emplace(entry.id, 30)
        .first->second.Push({.seq = state.seq, .timeUs = state.timeUs, .position = state.position},
                            arrival);
  }
}

void Runtime::ForgetTraffic(proto::TrafficId id) {
  std::lock_guard _(m_tracksLock);
  m_trafficTracks.erase(id);
  m_trafficPace.erase(id);
  m_trafficLamps.erase(id);
}

float Runtime::TrafficWorldRate(proto::TrafficId id) {
  std::lock_guard _(m_tracksLock);
  const auto car = m_trafficTracks.find(id);
  return car == m_trafficTracks.end() ? 0.f : car->second.WorldRateAt(UINT64_MAX);
}

sync::VehicleView Runtime::TrafficOf(proto::TrafficId id) {
  // Drawn as far in the past as its own stream needs (sync::Track: transit,
  // the interval between its states, jitter): about 100 ms for a car near
  // a V (30 a second), 200 for a far one (10, or every third round when the
  // street is full: traffic::Budget); 200 for every car before. At the
  // frame's moment (FrameUs).
  const auto local = FrameUs();
  const auto now = m_clock.NowUs(local);
  std::lock_guard _(m_tracksLock);
  const auto car = m_trafficTracks.find(id);
  if (car == m_trafficTracks.end())
    return {};
  std::uint64_t delay = 200'000;
  if (const auto pace = m_trafficPace.find(id); pace != m_trafficPace.end()) {
    pace->second.At(now);
    delay = pace->second.DelayUs();
  }
  const auto target = now > delay ? now - delay : 0;
  return m_vehicleSmoothing.load(std::memory_order_relaxed) ? car->second.Draw(local, target)
                                                            : car->second.At(target);
}

std::uint16_t Runtime::TrafficLampsOf(proto::TrafficId id) {
  // At the same moment TrafficOf draws it: a car's brake lamps light as it
  // is seen slowing, not 100 ms before.
  const auto now = FrameHostUs();
  std::lock_guard _(m_tracksLock);
  const auto lamps = m_trafficLamps.find(id);
  if (lamps == m_trafficLamps.end() || lamps->second.empty())
    return 0;
  std::uint64_t delay = 200'000;
  if (const auto pace = m_trafficPace.find(id); pace != m_trafficPace.end())
    delay = pace->second.DelayUs();
  const auto target = now > delay ? now - delay : 0;
  auto shown = lamps->second.front().second;
  for (const auto &[at, word] : lamps->second)
    if (at <= target)
      shown = word;
  return shown;
}

void Runtime::SetSharedTraffic(const std::map<proto::TrafficId, proto::TrafficSpawn> &traffic,
                               const std::map<proto::TrafficId, proto::TrafficStatus> &status,
                               const std::map<proto::TrafficId, proto::TrafficSpawn> &shown,
                               std::map<proto::TrafficId, proto::PlayerId> owners) {
  std::lock_guard _(m_lock);
  m_sharedTraffic = traffic;
  m_trafficStatus = status;
  m_trafficShown.clear();
  for (const auto &[id, spawn] : shown)
    m_trafficShown.insert(id);
  m_trafficOwners = std::move(owners);
}

std::vector<std::pair<proto::TrafficSpawn, proto::TrafficStatus>> Runtime::SharedTraffic() {
  std::lock_guard _(m_lock);
  std::vector<std::pair<proto::TrafficSpawn, proto::TrafficStatus>> out;
  out.reserve(m_sharedTraffic.size());
  for (const auto &[id, spawn] : m_sharedTraffic) {
    if (!m_trafficShown.contains(id))
      continue; // ours: our game runs it
    // Without a status it stands as it was announced.
    proto::TrafficStatus status{
        .id = id, .flags = static_cast<std::uint16_t>(spawn.flags & proto::kTrafficStatusMask)};
    if (const auto it = m_trafficStatus.find(id); it != m_trafficStatus.end())
      status = it->second;
    out.emplace_back(spawn, status);
  }
  return out;
}

std::vector<Runtime::TrafficRecordEntry> Runtime::TrafficRecord() {
  std::lock_guard _(m_lock);
  std::vector<TrafficRecordEntry> out;
  out.reserve(m_sharedTraffic.size());
  for (const auto &[id, spawn] : m_sharedTraffic) {
    proto::TrafficStatus status{
        .id = id, .flags = static_cast<std::uint16_t>(spawn.flags & proto::kTrafficStatusMask)};
    if (const auto it = m_trafficStatus.find(id); it != m_trafficStatus.end())
      status = it->second;
    const auto owner = m_trafficOwners.find(id);
    out.push_back(
        {.spawn = spawn,
         .status = status,
         .owner = owner != m_trafficOwners.end() ? owner->second : proto::TrafficOwner(id),
         .shown = m_trafficShown.contains(id)});
  }
  // An owner the record names for one it no longer lists (TrafficOwnerOf
  // answers it too).
  for (const auto &[id, owner] : m_trafficOwners)
    if (!m_sharedTraffic.contains(id))
      out.push_back({.spawn = {.id = id}, .status = {.id = id}, .owner = owner, .shown = false});
  return out;
}

bool Runtime::IsTrafficShared(proto::TrafficId id) {
  std::lock_guard _(m_lock);
  return m_sharedTraffic.contains(id);
}

proto::PlayerId Runtime::TrafficOwnerOf(proto::TrafficId id) {
  std::lock_guard _(m_lock);
  if (const auto it = m_trafficOwners.find(id); it != m_trafficOwners.end())
    return it->second;
  return m_sharedTraffic.contains(id) ? proto::TrafficOwner(id) : proto::kNoPlayer;
}

void Runtime::SubmitLocalHeat(const proto::Heat &heat) {
  std::lock_guard _(m_lock);
  m_localHeat = heat;
}

std::optional<proto::Heat> Runtime::TakeLocalHeat() {
  std::lock_guard _(m_lock);
  return std::exchange(m_localHeat, std::nullopt);
}

void Runtime::PushRemoteHeat(const proto::Heat &heat) {
  std::lock_guard _(m_lock);
  if (heat.stage == 0)
    m_heat.erase(heat.player);
  else
    m_heat[heat.player] = heat;
}

proto::Heat Runtime::HeatOf(proto::PlayerId player) {
  std::lock_guard _(m_lock);
  const auto it = m_heat.find(player);
  return it == m_heat.end() ? proto::Heat{.player = player} : it->second;
}

void Runtime::SubmitWheels(proto::Message message) {
  std::lock_guard _(m_lock);
  if (Room(m_wheelsOutbox.size(), 2048, Lost::WheelsOut))
    m_wheelsOutbox.push_back(std::move(message));
}

std::vector<proto::Message> Runtime::TakeWheelsOutbox() {
  std::lock_guard _(m_lock);
  return std::exchange(m_wheelsOutbox, {});
}

// One handed to us starts from what its giver said (its dents, its parts
// off, its tyres), not from nothing.
proto::VehicleDamage &Runtime::OwnEntry(proto::VehicleRef vehicle) {
  auto it = m_ownDamage.find(vehicle);
  if (it == m_ownDamage.end()) {
    const auto heard = m_vehicleDamage.find(vehicle);
    it = m_ownDamage
             .emplace(vehicle,
                      heard == m_vehicleDamage.end() ? proto::VehicleDamage{} : heard->second)
             .first;
    it->second.vehicle = vehicle;
  }
  return it->second;
}

// Our car is another body now: what we said of the one V left is kept for
// it, and this one starts whole or as V left it (vehiclecombat::OwnBodies).
void Runtime::OwnCarIs(proto::VehicleRef vehicle, std::uint64_t body) {
  std::lock_guard _(m_lock);
  m_ownCarRef = vehicle;
  if (body == 0 || m_ownBodies.Body() == body)
    return;
  m_ownSaidDestroyed.erase(vehicle); // nothing said of this body yet
  const auto now = m_ownBodies.Swap(body, OwnEntry(vehicle));
  m_ownDamage[vehicle] = now;
  m_vehicleDamage[vehicle] = now;
}

void Runtime::NoteOwnGrid(proto::VehicleRef vehicle, std::span<const float> cells) {
  std::lock_guard _(m_lock);
  OwnEntry(vehicle).grid = vehiclecombat::PackGrid(cells);
}

void Runtime::NoteOwnPart(proto::VehicleRef vehicle, std::uint64_t part) {
  std::lock_guard _(m_lock);
  auto &damage = OwnEntry(vehicle);
  if (!std::ranges::contains(damage.parts, part) && damage.parts.size() < proto::kMaxDetachedParts)
    damage.parts.push_back(part);
}

proto::VehicleDamage Runtime::OwnDamage(proto::VehicleRef vehicle) {
  std::lock_guard _(m_lock);
  return OwnEntry(vehicle);
}

// What we said is also what DamageOf answers for that vehicle: the
// scripts read one record whoever owns it.
void Runtime::SetOwnDamage(const proto::VehicleDamage &damage) {
  std::lock_guard _(m_lock);
  m_ownDamage[damage.vehicle] = damage;
  m_vehicleDamage[damage.vehicle] = damage;
  m_ownSaidDestroyed[damage.vehicle] = (damage.flags & proto::kDamageDestroyed) != 0;
}

void Runtime::ForgetOwnDamage(proto::VehicleRef vehicle) {
  std::lock_guard _(m_lock);
  m_ownDamage.erase(vehicle);
  m_ownSaidDestroyed.erase(vehicle);
}

std::uint64_t Runtime::OwnExplosion(proto::VehicleRef vehicle, bool destroyed) {
  const auto now = net::NowUs();
  std::lock_guard _(m_lock);
  const auto said = m_ownSaidDestroyed.find(vehicle);
  const bool wasIntact = said != m_ownSaidDestroyed.end() && !said->second;
  const auto body = vehicle == m_ownCarRef ? m_ownBodies.Body() : 0;
  return m_explosions.Note(body, destroyed, wasIntact, now);
}

void Runtime::PushWheelsEvent(WheelsEvent event) {
  if (event.atUs == 0)
    event.atUs = net::NowUs();
  std::lock_guard _(m_lock);
  if (Admit(m_wheelsEvents.size(), 2048, Lost::WheelsEvents))
    m_wheelsEvents.push_back(std::move(event));
}

std::vector<WheelsEvent> Runtime::TakeWheelsEvents() {
  std::lock_guard _(m_lock);
  // A hit, a ram, an exit or a shot that waited behind a loading screen is
  // worth nothing: a pile of them at once would wreck a car, or play a
  // burst of muzzle flashes. What is state is always applied.
  const auto now = net::NowUs();
  const auto before = m_wheelsEvents.size();
  std::erase_if(m_wheelsEvents, [&](const WheelsEvent &event) {
    using Kind = WheelsEvent::Kind;
    const std::uint64_t maxAge = event.kind == Kind::Fire                             ? 500'000
                                 : event.kind == Kind::Exit                           ? 1'000'000
                                 : event.kind == Kind::Hit || event.kind == Kind::Ram ? 1'500'000
                                                                                      : 0;
    return maxAge != 0 && now > event.atUs && now - event.atUs > maxAge;
  });
  if (const auto stale = before - m_wheelsEvents.size())
    log::Info("consistency: {} vehicle hit(s), ram(s), exit(s) or shot(s) dropped, too old", stale);
  return std::exchange(m_wheelsEvents, {});
}

void Runtime::PushVehicleDamage(const proto::VehicleDamage &damage) {
  const auto hostNow = HostNowUs();
  std::lock_guard _(m_lock);
  const auto it = m_vehicleDamage.find(damage.vehicle);
  const auto before =
      it == m_vehicleDamage.end() ? std::nullopt : std::optional<proto::VehicleDamage>(it->second);
  const auto end = vehiclecombat::OnArrival(damage, before, hostNow);
  m_vehicleDamage[damage.vehicle] = damage;
  // Another game's word: it runs that vehicle now, what we said is past.
  m_ownDamage.erase(damage.vehicle);
  if (Admit(m_wheelsEvents.size(), 2048, Lost::WheelsEvents))
    m_wheelsEvents.push_back({.kind = WheelsEvent::Kind::Damage,
                              .player = damage.instigator,
                              .vehicle = damage.vehicle,
                              .a = static_cast<std::int32_t>(end),
                              .id = damage.record,
                              .amount = damage.health,
                              .atUs = net::NowUs()});
}

std::optional<proto::VehicleDamage> Runtime::DamageOf(proto::VehicleRef vehicle) {
  std::lock_guard _(m_lock);
  const auto it = m_vehicleDamage.find(vehicle);
  if (it == m_vehicleDamage.end())
    return std::nullopt;
  return it->second;
}

void Runtime::SetGunner(const proto::Gunner &gunner) {
  std::lock_guard _(m_lock);
  if (gunner.gunner == proto::kNoPlayer) {
    m_gunners.erase(gunner.vehicle);
    m_aims.erase(gunner.vehicle);
  } else {
    m_gunners[gunner.vehicle] = gunner;
  }
}

proto::Gunner Runtime::GunnerOf(proto::VehicleRef vehicle) {
  std::lock_guard _(m_lock);
  const auto it = m_gunners.find(vehicle);
  return it == m_gunners.end() ? proto::Gunner{.vehicle = vehicle} : it->second;
}

void Runtime::PushGunnerAim(const proto::GunnerAim &aim) {
  std::lock_guard _(m_lock);
  auto &kept = m_aims[aim.vehicle];
  // Newest wins (State channel: an old one may come late).
  if (kept.player == aim.player && static_cast<std::int32_t>(aim.seq - kept.seq) <= 0)
    return;
  kept = aim;
}

std::optional<proto::GunnerAim> Runtime::AimOf(proto::VehicleRef vehicle) {
  std::lock_guard _(m_lock);
  const auto it = m_aims.find(vehicle);
  if (it == m_aims.end())
    return std::nullopt;
  return it->second;
}

void Runtime::SetSeatCombat(const proto::VehicleCombat &combat) {
  std::lock_guard _(m_lock);
  if (combat.mode == proto::SeatCombat::None)
    m_seatCombat.erase(combat.player);
  else
    m_seatCombat[combat.player] = combat;
}

proto::VehicleCombat Runtime::SeatCombatOf(proto::PlayerId player) {
  std::lock_guard _(m_lock);
  const auto it = m_seatCombat.find(player);
  return it == m_seatCombat.end() ? proto::VehicleCombat{.player = player} : it->second;
}

void Runtime::NoteContact(proto::PlayerId player, float strength) {
  const auto now = HostNowUs();
  std::lock_guard _(m_lock);
  m_bumps.Contact(player, now, strength);
}

void Runtime::NoteJolt(proto::PlayerId player, float change) {
  const auto now = HostNowUs();
  std::lock_guard _(m_lock);
  m_bumps.Jolted(player, now, change);
}

void Runtime::PushBump(const proto::VehicleBump &bump) {
  const auto now = HostNowUs();
  std::lock_guard _(m_lock);
  m_bumps.Receive(bump, now);
}

void Runtime::NoteStreetContact(proto::TrafficId id, float strength) {
  const auto now = HostNowUs();
  std::lock_guard _(m_lock);
  m_streetBumps.Contact(id, now, strength);
}

void Runtime::PushStreetBump(const proto::TrafficHit &hit) {
  const auto now = HostNowUs();
  std::lock_guard _(m_lock);
  m_streetBumps.Receive(
      {.player = hit.id, .impulse = hit.impulse, .position = hit.position, .atUs = hit.timeUs},
      now);
}

std::vector<vehiclecombat::BumpLedger::Push> Runtime::TakeDueStreetPushes() {
  const auto now = HostNowUs();
  std::lock_guard _(m_lock);
  return m_streetBumps.Due(now);
}

std::vector<vehiclecombat::BumpLedger::Push> Runtime::TakeDuePushes() {
  const auto now = HostNowUs();
  std::lock_guard _(m_lock);
  return m_bumps.Due(now);
}

void Runtime::PushRemotePose(const proto::PoseState &pose) {
  std::lock_guard _(m_posesLock);
  m_poses[pose.player].Push(pose);
}

void Runtime::SeatMoving(proto::PlayerId player, bool moving) {
  if (player == 0)
    return;
  for (auto &slot : m_seatMoving) {
    if (slot.load() == player) {
      if (!moving)
        slot.store(0);
      return;
    }
  }
  if (moving)
    for (auto &slot : m_seatMoving) {
      proto::PlayerId empty = 0;
      if (slot.compare_exchange_strong(empty, player))
        return;
    }
}

bool Runtime::IsSeatMoving(proto::PlayerId player) const {
  if (player == 0)
    return false;
  for (const auto &slot : m_seatMoving)
    if (slot.load(std::memory_order_relaxed) == player)
      return true;
  return false;
}

std::uint64_t Runtime::NewestPoseUs(proto::PlayerId player) {
  std::lock_guard _(m_posesLock);
  const auto it = m_poses.find(player);
  return it == m_poses.end() ? 0 : it->second.NewestUs();
}

revive::PoseSeen Runtime::PoseSeenOf(proto::PlayerId player) {
  const auto now = HostNowUs();
  std::lock_guard _(m_posesLock);
  const auto it = m_poses.find(player);
  if (it == m_poses.end() || it->second.NewestUs() == 0)
    return {};
  const auto newest = it->second.NewestUs();
  return {.heard = true,
          .age = now > newest ? static_cast<float>(now - newest) / 1e6f : 0.f,
          .every = static_cast<float>(it->second.IntervalUs()) / 1e6f,
          .hips = it->second.NewestHips()};
}

bool Runtime::PoseOf(proto::PlayerId player, pose::Pose &out) {
  // A player in a private scene: its puppet shows its own idle (story.hpp);
  // one getting into or out of a seat the engine's way, the vehicle's.
  if (Story::Get().PosePaused(player) || IsSeatMoving(player))
    return false;
  // Drawn as far in the past as the player's position (interpolation.hpp);
  // a loopback pose, with no network, a fixed two frames.
  std::uint64_t delayUs = 33'000;
  {
    std::lock_guard _(m_tracksLock);
    if (const auto it = m_tracks.find(player); it != m_tracks.end() && !it->second.Empty())
      delayUs = it->second.DelayUs();
  }
  // The moment of the frame it is drawn in (FrameUs), as its body's place.
  const auto now = FrameHostUs();
  {
    std::lock_guard _(m_posesLock);
    const auto it = m_poses.find(player);
    if (it == m_poses.end() || !it->second.At(now > delayUs ? now - delayUs : 0, out))
      return false;
  }
  // A puppet that was just hit flinches over whatever it does (presence.hpp).
  const auto lean = PresenceState::Get().LeanOf(player, now);
  pose::LeanSpine(out, lean.pitch, lean.roll);
  return true;
}

void Runtime::SubmitActorPose(proto::NpcId npc, const proto::PoseState &pose) {
  std::lock_guard _(m_posesLock);
  m_actorOut[npc] = pose;
}

void Runtime::PushCorpsePose(const proto::CorpsePose &corpse) {
  std::lock_guard _(m_posesLock);
  m_corpses[corpse.npc] = corpse;
  if (m_corpseArrivals.size() < 64)
    m_corpseArrivals.push_back(corpse);
}

std::vector<proto::CorpsePose> Runtime::TakeCorpseArrivals() {
  std::lock_guard _(m_posesLock);
  return std::exchange(m_corpseArrivals, {});
}

std::optional<proto::CorpsePose> Runtime::CorpseOf(proto::NpcId npc) {
  std::lock_guard _(m_posesLock);
  const auto it = m_corpses.find(npc);
  if (it == m_corpses.end())
    return std::nullopt;
  return it->second;
}

void Runtime::ForgetCorpse(proto::NpcId npc) {
  std::lock_guard _(m_posesLock);
  m_corpses.erase(npc);
}

void Runtime::PushCorpseSeen(const proto::CorpseSeen &seen) {
  std::lock_guard _(m_posesLock);
  if (!seen.bodies.empty())
    m_corpseSeen.Heard(seen, net::NowUs());
  else if (m_corpseAsks.size() < 64)
    m_corpseAsks.push_back(seen.npc);
}

std::vector<proto::NpcId> Runtime::TakeCorpseAsks() {
  std::lock_guard _(m_posesLock);
  return std::exchange(m_corpseAsks, {});
}

void Runtime::AskCorpse(proto::NpcId npc) {
  std::lock_guard _(m_posesLock);
  m_corpseSeen.Asked(npc);
}

std::optional<proto::CorpsePose> Runtime::TakeCorpseSeen(proto::NpcId npc) {
  std::lock_guard _(m_posesLock);
  auto rest = m_corpseSeen.Take(npc, net::NowUs());
  if (rest)
    m_corpses[npc] = *rest;
  return rest;
}

void Runtime::PushDeathPose(const proto::DeathPose &pose) {
  std::lock_guard _(m_posesLock);
  if (m_deathPoses.size() >= 2 * proto::kMaxDeaths && !m_deathPoses.contains(pose.entity))
    m_deathPoses.erase(m_deathPoses.begin());
  m_deathPoses[pose.entity] = pose;
}

std::optional<proto::DeathPose> Runtime::DeathPoseOf(std::uint64_t entity) {
  std::lock_guard _(m_posesLock);
  const auto it = m_deathPoses.find(entity);
  if (it == m_deathPoses.end())
    return std::nullopt;
  return it->second;
}

std::vector<proto::ActorPose> Runtime::TakeActorPoses() {
  std::vector<proto::ActorPose> out;
  std::lock_guard _(m_posesLock);
  out.reserve(m_actorOut.size());
  for (const auto &[npc, state] : m_actorOut)
    out.push_back(pose::ForActor(npc, state));
  m_actorOut.clear();
  return out;
}

void Runtime::PushActorPose(const proto::ActorPose &pose) {
  std::lock_guard _(m_posesLock);
  m_actorPoses[pose.npc].Push(pose::FromActor(pose));
  ++m_actorPosesIn;
}

bool Runtime::ActorPoseOf(proto::NpcId npc, pose::Pose &out) {
  // Drawn as far in the past as the proxy's position.
  std::uint64_t delayUs = 100'000;
  {
    std::lock_guard _(m_tracksLock);
    if (const auto it = m_tracks.find(kNpcPuppetBase + npc);
        it != m_tracks.end() && !it->second.Empty())
      delayUs = it->second.DelayUs();
  }
  const auto now = HostNowUs();
  std::lock_guard _(m_posesLock);
  const auto it = m_actorPoses.find(npc);
  if (it == m_actorPoses.end())
    return false;
  // Its poses come as often as the scene's budget lets its stream go
  // (scene::Pacer): drawn one of their intervals in the past, so that there
  // are two to draw between.
  const auto interval = it->second.IntervalUs();
  if (interval > 50'000)
    delayUs = std::max(delayUs, interval + 20'000);
  // The stream stopped (the scene is over, the host is gone): the proxy is
  // not left frozen in its last pose.
  if (now > it->second.NewestUs() + delayUs + std::max(kActorPoseStaleUs, 3 * interval))
    return false;
  return it->second.At(now > delayUs ? now - delayUs : 0, out);
}

void Runtime::ForgetActorPoses() {
  std::lock_guard _(m_posesLock);
  m_actorPoses.clear();
  m_actorOut.clear();
  m_rigOut.clear();
  m_rigTracks.clear();
  m_trackSets.clear();
}

void Runtime::SubmitRigPose(RigSample sample) {
  const auto key = std::uint64_t{sample.npc} << 8 | sample.part;
  std::lock_guard _(m_posesLock);
  m_rigOut[key] = std::move(sample);
}

std::vector<Runtime::RigSample> Runtime::TakeRigPoses() {
  std::vector<RigSample> out;
  std::lock_guard _(m_posesLock);
  out.reserve(m_rigOut.size());
  for (auto &[key, sample] : m_rigOut)
    out.push_back(std::move(sample));
  m_rigOut.clear();
  return out;
}

void Runtime::PushRigPose(const proto::RigPose &pose) {
  const auto key = std::uint64_t{pose.npc} << 8 | pose.part;
  std::lock_guard _(m_posesLock);
  if (m_rigTracks[key].Push(pose))
    ++m_rigPosesIn;
}

std::size_t Runtime::ApplyRigPose(proto::NpcId npc, std::uint8_t part, std::uint32_t rigHash,
                                  std::span<const rig::Bone> reference, std::span<rig::Bone> pose) {
  const auto key = std::uint64_t{npc} << 8 | part;
  const auto now = HostNowUs();
  std::lock_guard _(m_posesLock);
  const auto it = m_rigTracks.find(key);
  // The stream stopped (the line is over, the scene, the host is gone): the
  // rig's own animation again.
  if (it == m_rigTracks.end() || now > it->second.NewestUs() + 2 * kActorPoseStaleUs)
    return 0;
  return it->second.Apply(now, rigHash, reference, pose);
}

void Runtime::PushRigTracks(const proto::RigTracks &tracks) {
  const auto key = std::uint64_t{tracks.npc} << 8 | tracks.part;
  std::lock_guard _(m_posesLock);
  m_trackSets[key].Push(tracks);
}

std::size_t Runtime::ApplyRigTracks(proto::NpcId npc, std::uint8_t part, std::uint32_t trackHash,
                                    std::span<const float> reference, std::span<float> values) {
  const auto key = std::uint64_t{npc} << 8 | part;
  const auto now = HostNowUs();
  std::lock_guard _(m_posesLock);
  const auto it = m_trackSets.find(key);
  if (it == m_trackSets.end() || now > it->second.NewestUs() + 2 * kActorPoseStaleUs)
    return 0;
  return it->second.Apply(now, trackHash, reference, values);
}

std::uint32_t Runtime::RigPosesReceived() {
  std::lock_guard _(m_posesLock);
  return std::exchange(m_rigPosesIn, 0);
}

std::uint32_t Runtime::ActorPosesReceived() {
  std::lock_guard _(m_posesLock);
  return std::exchange(m_actorPosesIn, 0);
}

std::uint32_t Runtime::PosesReceived(proto::PlayerId player) {
  std::lock_guard _(m_posesLock);
  const auto it = m_poses.find(player);
  return it == m_poses.end() ? 0 : it->second.Received();
}

void Runtime::PushEvent(ScriptEvent event) {
  std::lock_guard _(m_lock);
  m_events.push_back(std::move(event));
}

std::vector<ScriptEvent> Runtime::TakeEvents() {
  std::lock_guard _(m_lock);
  NoteDepth(0, m_events.size());
  return std::exchange(m_events, {});
}

void Runtime::PushRemote(const proto::PlayerState &state, bool recovered) {
  const auto arrival = HostNowUs();
  if (state.player < kNpcPuppetBase) {
    Observer::Get().Remote(state.player, state.position);
    std::lock_guard _(m_reachLock);
    m_reach.Push(state.player, state.timeUs, state.position);
  }
  std::lock_guard _(m_tracksLock);
  m_tracks.try_emplace(state.player).first->second.Push(state, arrival, recovered);
}

void Runtime::ForgetRemote(proto::PlayerId player) {
  {
    std::lock_guard _(m_lock);
    m_appearances.erase(player);
    m_held.erase(player);
    m_seats.erase(player);
    m_lastCars.erase(player);
    m_transits.erase(player);
    m_radios.erase(player);
    m_stealth.erase(player);
    if (m_remoteTimes.erase(player) > 0)
      ++m_remoteTimeChanges;
  }
  {
    std::lock_guard _(m_reachLock);
    m_reach.Forget(player);
  }
  {
    std::lock_guard _(m_tracksLock);
    m_tracks.erase(player);
    m_vehicles.erase(player);
    m_vehicleViews.erase(player);
    m_vehiclePace.erase(player);
  }
  PresenceState::Get().Forget(player);
  // Its last state out of the captures' context (a player gone 20 min stayed
  // in it, "as it said 1287.9 s before", 2026-11-23).
  Observer::Get().Forget(player);
  std::lock_guard _(m_posesLock);
  m_poses.erase(player);
}

sync::View Runtime::ViewOf(proto::PlayerId player) {
  // The moment of the frame it is drawn in (FrameUs), every call of a frame
  // the same, the movement controller's and the scripts'; read at the call,
  // a body moved by the clock's two late reads, not by the engine's step.
  const auto now = FrameHostUs();
  sync::View view;
  {
    std::lock_guard _(m_tracksLock);
    const auto it = m_tracks.find(player);
    if (it != m_tracks.end())
      view = it->second.At(now);
  }
  if (view.valid)
    view.position.z += LiftRiders::Get().Carry(player, now);
  return view;
}

std::vector<std::pair<proto::PlayerId, sync::View>> Runtime::StreamsNear(const proto::Vec3 &at,
                                                                         float flat) {
  const auto now = FrameHostUs();
  std::vector<std::pair<proto::PlayerId, sync::View>> out;
  std::lock_guard _(m_tracksLock);
  for (auto &[player, track] : m_tracks) {
    if (track.Empty())
      continue;
    const auto view = track.At(now);
    if (view.valid && std::hypot(view.position.x - at.x, view.position.y - at.y) <= flat)
      out.emplace_back(player, view);
  }
  return out;
}

std::uint64_t Runtime::DrawnMomentUs(proto::PlayerId player) {
  std::uint32_t changes = 0;
  const auto seat = RemoteSeat(player, changes);
  const auto frameUs = FrameUs();
  const auto now = m_clock.NowUs(frameUs);
  std::lock_guard _(m_tracksLock);
  if (seat && seat->vehicle != 0) {
    // Its own stream (it drives), else its car's owner's.
    for (const auto driver : {player, seat->owner}) {
      const auto drawn = m_vehicleViews.find(driver);
      const auto car = m_vehicles.find(driver);
      if (drawn == m_vehicleViews.end() || car == m_vehicles.end() || !drawn->second.view.valid)
        continue;
      const auto momentUs = car->second.LastTrace().renderUs;
      const auto sinceUs = frameUs > drawn->second.localUs ? frameUs - drawn->second.localUs : 0;
      // (Not drawn for a while: a car left standing, its stream over.)
      if (momentUs != 0 && sinceUs < 100'000)
        return momentUs + sinceUs;
    }
  }
  const auto body = m_tracks.find(player);
  if (body == m_tracks.end() || body->second.Empty())
    return 0;
  const auto delayUs = body->second.DelayUs();
  return now > delayUs ? now - delayUs : 0;
}

std::optional<std::pair<proto::Vec3, proto::Quat>> Runtime::DrawnCar(proto::PlayerId player) {
  std::uint32_t changes = 0;
  const auto seat = RemoteSeat(player, changes);
  if (!seat || seat->vehicle == 0)
    return std::nullopt;
  const auto frameUs = FrameUs();
  std::lock_guard _(m_tracksLock);
  for (const auto driver : {player, seat->owner}) {
    const auto drawn = m_vehicleViews.find(driver);
    if (drawn != m_vehicleViews.end() && drawn->second.view.valid &&
        (frameUs <= drawn->second.localUs || frameUs - drawn->second.localUs < 1'000'000))
      return std::pair{drawn->second.view.position, drawn->second.view.orientation};
  }
  return std::nullopt;
}

std::optional<std::pair<proto::Vec3, proto::Quat>> Runtime::CarNow(proto::PlayerId player) {
  std::uint32_t changes = 0;
  const auto seat = RemoteSeat(player, changes);
  if (!seat || seat->vehicle == 0)
    return std::nullopt;
  for (const auto driver : {player, seat->owner}) {
    {
      std::lock_guard _(m_tracksLock);
      if (!m_vehicles.contains(driver))
        continue;
    }
    if (const auto view = VehicleOf(driver); view.valid)
      return std::pair{view.position, view.orientation};
  }
  return std::nullopt;
}

std::uint64_t Runtime::NewestStateUs(proto::PlayerId player) {
  std::lock_guard _(m_tracksLock);
  const auto it = m_tracks.find(player);
  return it == m_tracks.end() ? 0 : it->second.NewestUs();
}

std::optional<sync::TrackStats> Runtime::StatsOf(proto::PlayerId player) {
  std::lock_guard _(m_tracksLock);
  const auto it = m_tracks.find(player);
  if (it == m_tracks.end())
    return std::nullopt;
  return it->second.Stats();
}

std::uint64_t Runtime::HostNowUs() const { return m_clock.NowUs(net::NowUs()); }

std::uint64_t Runtime::FrameUs() const {
  const auto us = m_lastEngineFrameUs.load(std::memory_order_relaxed);
  return us != 0 ? us : net::NowUs();
}

void Runtime::RegisterPuppet(proto::PlayerId player, std::uint64_t entityHash) {
  UnregisterPuppet(player);
  for (auto &slot : m_puppets) {
    std::uint64_t empty = 0;
    if (slot.entity.compare_exchange_strong(empty, entityHash)) {
      slot.player.store(player);
      slot.wantsController.store(false);
      slot.keepsController.store(false);
      return;
    }
  }
  log::Warn("no room for another puppet (player {})", player);
  Degradations::Get().Fallback("no room", std::format("no puppet slot for player {}", player));
}

void Runtime::UnregisterPuppet(proto::PlayerId player) {
  for (auto &slot : m_puppets) {
    if (slot.player.load() == player && slot.entity.load() != 0) {
      slot.player.store(0);
      slot.entity.store(0);
      slot.wantsController.store(false);
      slot.keepsController.store(false);
    }
  }
}

std::int32_t Runtime::PuppetRoom() const {
  std::int32_t room = 0;
  for (const auto &slot : m_puppets)
    room += slot.entity.load(std::memory_order_acquire) == 0 ? 1 : 0;
  return room;
}

void Runtime::ForgetNpcPuppets() {
  for (auto &slot : m_puppets) {
    if (slot.player.load() >= kNpcPuppetBase && slot.entity.load() != 0) {
      slot.player.store(0);
      slot.entity.store(0);
      slot.wantsController.store(false);
      slot.keepsController.store(false);
    }
  }
}

// A save loaded inside the session (Start, research §13.349): every body of
// the old world went with it, and the scripts that registered and held them
// (no detach ran to let go). Left, an NPC proxy held at the load (a seat it
// waits for, a carry, a workspot) or a V puppet whose activity ended during
// it stayed held under the new body of its id, its controller idle and its
// snaps dropped; a proxy never built again kept its slot, the room of the
// new world's proxies shrinking at each load.
void Runtime::ForgetPuppetsAnew() {
  std::size_t forgotten = 0;
  for (auto &slot : m_puppets) {
    if (slot.entity.load() != 0)
      ++forgotten;
    slot.player.store(0);
    slot.entity.store(0);
    slot.wantsController.store(false);
    slot.keepsController.store(false);
  }
  std::size_t held = 0;
  {
    std::lock_guard _(m_heldLock);
    held = m_heldPuppets.size();
    m_heldPuppets.clear();
  }
  {
    std::lock_guard _(m_snapsLock);
    m_snaps.clear();
  }
  log::Info("session: the old world's {} puppet slot(s) and {} hold(s) forgotten", forgotten, held);
}

proto::PlayerId Runtime::PuppetPlayer(std::uint64_t entityHash) const {
  if (entityHash == 0)
    return 0;
  for (const auto &slot : m_puppets) {
    if (slot.entity.load(std::memory_order_acquire) == entityHash)
      return slot.player.load(std::memory_order_acquire);
  }
  return 0;
}

void Runtime::RequestController(std::uint64_t entityHash) {
  for (auto &slot : m_puppets) {
    if (slot.entity.load() == entityHash)
      slot.wantsController.store(true);
  }
}

bool Runtime::TakeControllerRequest(proto::PlayerId player) {
  for (auto &slot : m_puppets) {
    if (slot.player.load() == player && slot.entity.load() != 0)
      return slot.wantsController.exchange(false);
  }
  return false;
}

void Runtime::KeepPuppetController(proto::PlayerId player, bool keep) {
  for (auto &slot : m_puppets) {
    if (slot.player.load() == player && slot.entity.load() != 0)
      slot.keepsController.store(keep);
  }
}

bool Runtime::RefusesController(proto::PlayerId player) const {
  bool keeps = false;
  for (const auto &slot : m_puppets) {
    if (slot.player.load(std::memory_order_acquire) == player &&
        slot.entity.load(std::memory_order_acquire) != 0) {
      keeps = slot.keepsController.load(std::memory_order_acquire);
      break;
    }
  }
  if (!keeps)
    return false;
  const auto placement = PlacementOf(player);
  return !placement.held && !placement.seated && !placement.riding;
}

void Runtime::RequestSnap(proto::PlayerId player) {
  std::lock_guard _(m_snapsLock);
  m_snaps.insert(player);
}

bool Runtime::TakeSnap(proto::PlayerId player) {
  // A held puppet (a grapple, a carrier, an NPC's workspot) is placed by
  // whoever holds it: a teleport asked for just before is dropped.
  const bool held = IsPuppetHeld(player);
  std::lock_guard _(m_snapsLock);
  return m_snaps.erase(player) != 0 && !held;
}
} // namespace tandem::plugin

namespace tandem::plugin {
namespace {
constexpr const char *kQueueNames[] = {
    "script events", "npc events",   "npc anims",   "action events", "hack events",
    "loot in",       "npc outbox",   "hack outbox", "loot outbox",   "npc shots",
    "shots at us",   "shot reports", "regroups",    "remote shots",  "hits on us"};
static_assert(std::size(kQueueNames) == Runtime::kQueues);
} // namespace

void Runtime::NoteDepth(std::size_t queue, std::size_t depth) {
  if (queue < kQueues && depth > m_queueMax[queue])
    m_queueMax[queue] = static_cast<std::uint32_t>(depth);
}

std::string Runtime::QueueReport() {
  std::string out;
  std::lock_guard _(m_lock);
  for (std::size_t i = 0; i < kQueues; ++i)
    if (const auto max = std::exchange(m_queueMax[i], 0))
      out += std::format("{}{} {}", out.empty() ? "" : ", ", kQueueNames[i], max);
  return out.empty() ? "all empty" : out;
}

void Runtime::RequestPerfReport() {
  if (!Started()) {
    // Solo: no net thread to say it, and nothing on the wire.
    log::Always("perf: {}; queues at most: {}", Perf::Get().Report(), QueueReport());
    return;
  }
  m_perfReport.store(true);
}
} // namespace tandem::plugin
