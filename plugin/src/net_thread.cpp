#include "net_thread.hpp"

#include "activity.hpp"
#include "campaign.hpp"
#include "combat.hpp"
#include "comms.hpp"
#include "degradations.hpp"
#include "device_hacks.hpp"
#include "log.hpp"
#include "mods.hpp"
#include "optics.hpp"
#include "perf.hpp"
#include "presence.hpp"
#include "recording.hpp"
#include "regions.hpp"
#include "run_record.hpp"
#include "runtime.hpp"
#include "stall.hpp"
#include "story.hpp"
#include "trade.hpp"

#include "tandem/campaigns.hpp"
#include "tandem/combat.hpp"
#include "tandem/compat.hpp"
#include "tandem/consistency.hpp"
#include "tandem/endpoint.hpp"
#include "tandem/hosts.hpp"
#include "tandem/lobby.hpp"
#include "tandem/lookup.hpp"
#include "tandem/net_traffic.hpp"
#include "tandem/play.hpp"
#include "tandem/recorder.hpp"
#include "tandem/report.hpp"
#include "tandem/session_note.hpp"
#include "tandem/session_rules.hpp"
#include "tandem/silent.hpp"
#include "tandem/trace.hpp"
#include "tandem/traffic.hpp"

#include <chrono>
#include <format>
#include <fstream>
#include <map>
#include <optional>
#include <thread>
#include <utility>
#include <vector>

namespace tandem::plugin {
using namespace std::chrono_literals;

// Our V's state and pose wait this long at most for each other (one datagram).
constexpr std::uint64_t kCoalesceUs = 8'000;

// The session's record of the street, for the scripts: every shared
// vehicle, the ones we show as proxies, who runs each (traffic.md).
void ShareStreet(Runtime &runtime, const Endpoint &endpoint) {
  std::map<proto::TrafficId, proto::PlayerId> owners;
  for (const auto &[id, spawn] : endpoint.SharedTraffic())
    owners[id] = endpoint.TrafficOwnerOf(id);
  runtime.SetSharedTraffic(endpoint.SharedTraffic(), endpoint.TrafficStatuses(),
                           endpoint.ProxiedTraffic(), std::move(owners));
}

namespace {
// How this guest joins its host, for hosts::WelcomedBy and CardTarget.
hosts::Joined JoinedOf(const Config &config) {
  return {.hostId = config.hostId,
          .joinCode = config.joinCode,
          .address = {config.address, config.port}};
}

// A partner's stream of views through its optics ended: its one line.
void OpticsEnded(const Optics::Ended &ended, const char *why) {
  log::Info("optics: player {}'s views end ({}): {}", ended.player, why, ended.stats.Text());
}
} // namespace

struct NetThread::Impl {
  Config config;
  proto::Body body{};
  std::jthread thread;
  // The watchdog: since when the game thread is silent (0: it ticks). Kept
  // across sessions: a guest whose join timed out during a loading screen
  // started a new session, and the "back" line never came (the scenarios
  // wait for it: vendor-guest, 2026-11-21).
  std::uint64_t silentSinceUs = 0;
  // The silence so far is a pause: the engine's own frames still ran.
  bool silencePaused = false;
  // What we last handed an endpoint that it keeps for the session: a new
  // session (a guest joining again) starts from them.
  std::optional<proto::Appearance> lastAppearance;
  std::optional<proto::Held> lastHeld;
  // Who may drive our cars (said once by the scripts): again for each session.
  std::optional<proto::CarLend> lastLend;
  // Our car's custom paint (said by the scripts when it changes): again too.
  std::optional<proto::CarPaint> lastPaint;
  // Our summoned car (said by the scripts when it changes): again too.
  std::optional<proto::OwnCar> lastOwnCar;
  std::optional<proto::Seat> lastSeat;
  // When a full inbound combat queue last made us ask the host again, and
  // whether an ask is still owed (one came within 10 s of the last).
  std::uint64_t overflowResyncUs{};
  bool overflowResyncOwed{};
  std::optional<proto::VehicleRadio> lastRadio; // its song's start on our own clock
  std::optional<proto::Stealth> lastStealth;
  bool lastPaused{};
  std::optional<proto::TimeEffect> lastTime;
  std::optional<proto::Transit> lastTransit;
  std::optional<proto::Heat> lastHeat;
  std::optional<proto::Elsewhere> lastElsewhere;
  std::optional<proto::Activity> lastActivity;
  // Guest through a relay: the session's secret, to join again after the
  // code expired, and the relay replica that held it; when that one stays
  // away, where else the session may be.
  net::Rejoin rejoin;
  // Host on a relay: this game's host key (host.key), its ID bound there.
  // Guest: the host's card heard and noted on its recent entry.
  std::optional<net::HostKey> hostKey;
  std::optional<proto::HostCard> cardNoted;
  // Guest: the secret died (the host's game restarted: the relay has no
  // session for it), and the host's card gave its ID: joined again by it.
  std::optional<net::HostId> rejoinHostId;
  // ...with that secret: an invite-only host takes its own guests back.
  std::optional<net::RelaySecret> rejoinWas;
  // Host: its session noted beside its key; the one a crash ended.
  net::SessionNote sessionNote;
  std::optional<net::RelaySecret> sessionLeft;
  // Consistency: what the player is told (never twice in a short while),
  // and whether our last session was lost (to say we are back).
  consistency::NoticeGate notices;

  // Gameplay recording (tandem/play.hpp): our V as this game sends it, in a
  // file next to the DLL. Kept across sessions; tapped on each endpoint.
  play::Writer recorder;
  std::string recordingName;

  void Tap(Endpoint &endpoint) {
    endpoint.SetTap([this, e = &endpoint](const proto::Message &message) {
      recorder.Add(e->HostNowUs(), message);
    });
  }

  // Starts a recording named `name` ("": stops the one going).
  void Record(const std::string &name, Endpoint &endpoint) {
    if (recorder.IsOpen()) {
      endpoint.SetTap({});
      log::Info("recording: {} stopped, {} messages, {:.1f} s ({})", recordingName,
                recorder.Count(), static_cast<double>(recorder.LastUs()) / 1e6,
                log::Shown(recorder.Path()));
      recorder.Close();
    }
    if (name.empty())
      return;
    const auto path = config.commandFile.parent_path() / "recordings" / (name + ".tplay");
    std::string error;
    if (!recorder.Open(
            path, {.startHostUs = endpoint.HostNowUs(), .player = endpoint.You(), .body = body},
            error)) {
      log::Warn("recording: {}", error);
      return;
    }
    recordingName = name;
    // What the others already know of our V (look, held items, seat...).
    for (const auto &message : endpoint.LocalSnapshot())
      recorder.Add(endpoint.HostNowUs(), message);
    Tap(endpoint);
    log::Info("recording: {} started ({})", name, log::Shown(path));
  }

  // Something serious, on screen (System.reds shows it the game's way), at
  // most once per `gapUs` for each key.
  void Notice(std::string_view key, std::string text, std::uint64_t gapUs = 60'000'000) {
    if (!notices.Allow(key, net::NowUs(), gapUs))
      return;
    log::Info("notice: {}", text);
    Runtime::Get().PushEvent({ScriptEvent::Kind::Notice, 0, std::move(text), {}});
  }

  static std::string Domains(std::uint8_t domains) {
    std::string out;
    for (const auto &[bit, name] : {std::pair{proto::kDomainWorld, "world"},
                                    {proto::kDomainNpcs, "npcs"},
                                    {proto::kDomainStory, "story"},
                                    {proto::kDomainPlayers, "players"},
                                    {proto::kDomainDevices, "devices"}})
      if (domains & bit)
        out += out.empty() ? name : std::string(", ") + name;
    return out.empty() ? "nothing" : out;
  }

  static const char *EpochReason(std::uint8_t reason) {
    switch (reason) {
    case proto::kEpochLoading:
      return "loading screen";
    case proto::kEpochFastTravel:
      return "fast travel";
    case proto::kEpochTimeSkip:
      return "time skip";
    case proto::kEpochFrozen:
      return "back from a standstill";
    case proto::kEpochMoved:
      return "moved far by the game";
    default:
      return "join";
    }
  }

  // Once in the session, joining again goes by its secret alone: the code
  // has likely expired, and a host that restarted has a new code anyway (a
  // stale code would only spend the relay's lookups). A secret the relay no
  // longer knows is dropped (Run): then the host's ID, tandem.ini's or its
  // card's, else the code.
  std::optional<net::RelayOptions> RelayOf() {
    if (config.relay.empty())
      return std::nullopt;
    net::RelayOptions options{.address = config.relay,
                              .port = config.relayPort,
                              .more = config.relayMore,
                              .token = config.relayToken,
                              .code = config.joinCode,
                              .direct = Runtime::Get().directOn,
                              .keepCode = KeepsCode(config),
                              .codeSalt = Runtime::Get().codeSalt};
    // Host IDs (campaigns): a host binds its ID, open to a join by it unless
    // its campaign is invite only; a guest joins a recent host by its ID.
    if (config.role == Config::Role::Host) {
      options.hostKey = hostKey;
      options.hostOpen = config.campaign != Config::Campaign::Invite;
      options.was = sessionLeft;
    } else if (rejoin.Known()) {
      auto host = config.hostId.empty() ? std::nullopt : net::ParseHostId(config.hostId);
      if (!host && cardNoted)
        host = cardNoted->id;
      return rejoin.Next(std::move(options), host);
    } else if (!config.hostId.empty()) {
      options.hostId = net::ParseHostId(config.hostId);
      options.was = rejoinWas;
    } else if (rejoinHostId) {
      options.hostId = rejoinHostId;
      options.was = rejoinWas;
    }
    return options;
  }

  // The relay link's state for scripts (Runtime::RelayStatus).
  static std::string StatusText(const net::RelayStatus &status) {
    if (status.state == net::RelayStatus::State::Ready)
      return "ready";
    return status.error.empty() ? "connecting" : status.error;
  }

  std::optional<proto::Vitals> lastVitals;
  std::optional<proto::Presence> lastPresence;
  std::optional<std::vector<std::uint64_t>> lastStatusVisuals;

  // The others here with their lives, for the game thread (Revive.reds). Cheap:
  // the runtime keeps it only when it changed.
  static void PublishLives(const Endpoint &endpoint) {
    auto others = endpoint.OthersHere();
    for (auto &vitals : others)
      vitals.revision = 0; // only life and flags matter to the scripts
    Runtime::Get().SetOthersLives(std::move(others));
  }

  // The other players in their pause menu, for the game thread.
  static void PublishPaused(const Endpoint &endpoint) {
    std::vector<proto::PlayerId> others;
    for (const auto player : endpoint.Paused())
      if (player != endpoint.You())
        others.push_back(player);
    Runtime::Get().SetRemotePaused(std::move(others));
  }

  // What the co-op menu shows: the state, and everyone with their ping.
  void Publish(SessionStatus::State state, const std::string &detail,
               const Endpoint *endpoint = nullptr) {
    SessionStatus status{.state = state, .detail = detail};
    if (endpoint) {
      status.you = endpoint->You();
      status.host = endpoint->HostPlayer();
      for (const auto &[id, info] : endpoint->Players()) {
        const auto link = endpoint->LinkStatsOf(id);
        status.players.push_back(
            {id, info.name, link ? static_cast<std::int32_t>(link->rttMs) : -1});
      }
    }
    Runtime::Get().SetStatus(std::move(status));
  }

  // A guest whose session ends (host gone, unreachable, timed out) tries
  // again every 5 s for as long as the game runs: a host that crashed or
  // restarted is joined again without touching the guest's game. A join
  // code that never led into a session (wrong, expired) is tried 3 times:
  // each try costs one of the relay's limited code lookups.
  // One in the host's world waits in place for it (sessionrules::ComeBack),
  // its tries a second apart; the wait over, its game goes home and the join
  // ends with the host's world (progress_natives.cpp LeaveTick).
  void Run(std::stop_token stop) {
    // The stall report (stall.hpp) watches this thread while it runs.
    struct Gone {
      ~Gone() { stall::NetGone(); }
    } gone;
    for (int codeTries = 1;; ++codeTries) {
      stall::NetBeat(stall::kSession);
      const auto ended = Session(stop);
      if (stop.stop_requested())
        return;
      if (config.role != Config::Role::Join) {
        Publish(SessionStatus::State::Failed, ended);
        return;
      }
      Runtime::Get().ComeBackTried(ended);
      // Another tandem release than the host's, or no Phantom Liberty on
      // one side: trying again changes nothing.
      if (compat::IsFinalRefusal(ended)) {
        log::Warn("not joining again: {}", ended);
        Publish(SessionStatus::State::Failed, ended);
        return;
      }
      // Joined again by the session's secret, the relay has no session for
      // it any more (the host's game left or restarted with a new one): it
      // is dead. The host's ID from its card finds its new session once it
      // is back (asked every 5 s, as tandem.ini's ID; the code if the host
      // is not open to a join by its ID), else tandem.ini's ID or the code;
      // with none, nothing can.
      const auto was = rejoin.Secret();
      if (rejoin.Ended(ended)) {
        rejoinWas = was;
        rejoinHostId.reset();
        if (cardNoted)
          rejoinHostId = cardNoted->id;
        codeTries = 0;
        if (!rejoinHostId && config.hostId.empty() && config.joinCode.empty()) {
          log::Warn("not joining again: {}, and no host ID or join code finds its new session",
                    ended);
          Runtime::Get().ComeBackOver();
          Publish(SessionStatus::State::Failed, std::string(net::kRelayNoSession));
          return;
        }
        log::Info("the session's secret is gone from the relay: joining again by the host's {}",
                  rejoinHostId || !config.hostId.empty() ? "ID" : "join code");
      } else if (rejoinHostId && !rejoin.Known() && config.hostId.empty() &&
                 !config.joinCode.empty() &&
                 ended.find(net::kRelayHostNotOpen) != std::string::npos) {
        // Not open to a join by its card's ID (invite only): the code, its
        // 3 tries.
        rejoinHostId.reset();
        codeTries = 0;
      }
      if (!config.joinCode.empty() && !rejoin.Known() && codeTries >= 3) {
        log::Warn("not joining again: code {} led to no session: {}",
                  net::DisplayJoinCode(config.joinCode), ended);
        Runtime::Get().ComeBackOver();
        Publish(SessionStatus::State::Failed, std::string(sessionrules::GivenUpByCode(ended)));
        return;
      }
      Publish(SessionStatus::State::Retrying, ended);
      const auto pause = std::chrono::steady_clock::now() +
                         (Runtime::Get().WaitingForHost()
                              ? std::chrono::microseconds{sessionrules::ComeBack::kTryEveryUs}
                              : std::chrono::microseconds{5s});
      while (std::chrono::steady_clock::now() < pause && !stop.stop_requested()) {
        stall::NetBeat(stall::kRetry);
        std::this_thread::sleep_for(100ms);
      }
      if (stop.stop_requested())
        return;
      log::Info("joining again");
    }
  }

  // The session's names as addresses in digits, each looked up on a thread
  // of its own while this one stays stoppable: the host's (`address`, a
  // guest's) and the relays'. Answers "" when it may go on,
  // or why not: the host's name is not known, or the relay's when the
  // session needs it (`relayNeeded`: a guest by code or host ID), or its
  // lookup is still out after kLookupWait. A relay not needed that is not
  // known fails in words (RelayOptions::failed) and the session goes on: a
  // host on a LAN with no name servers hosts with tandem.ini's relay set
  // (it did before the lookups moved off this thread).
  std::string LookUp(std::stop_token stop, std::string *address, net::RelayOptions *relay,
                     bool relayNeeded) {
    constexpr auto kLookupWait = 8s;
    struct Asked {
      net::Lookup lookup;
      std::string *into{};  // the name, replaced by its digits
      std::uint16_t port{}; // a relay of `more`: "digits:port"
      bool more{};
    };
    std::vector<Asked> asked;
    if (address && !address->empty())
      asked.push_back({net::Lookup(*address), address});
    if (relay && !relay->address.empty())
      asked.push_back({net::Lookup(relay->address), &relay->address});
    if (relay)
      for (auto &more : relay->more) {
        std::string name;
        std::uint16_t port{};
        if (net::ParseRelayAddress(more, name, port))
          asked.push_back({net::Lookup(name), &more, port, true});
      }
    const auto until = std::chrono::steady_clock::now() + kLookupWait;
    const auto out = [&] {
      return std::ranges::any_of(asked, [](const Asked &a) { return !a.lookup.Done(); });
    };
    while (out() && !stop.stop_requested() && std::chrono::steady_clock::now() < until) {
      stall::NetBeat(stall::kSession);
      std::this_thread::sleep_for(20ms);
    }
    if (stop.stop_requested())
      return {};
    std::string unknown;
    for (auto &a : asked) {
      if (const auto digits = a.lookup.Address()) {
        *a.into = a.more ? std::format("{}:{}", *digits, a.port) : *digits;
        continue;
      }
      if (a.more)
        continue;
      // Not known, or still out: never handed on as a name (whoever takes
      // it would look it up again, on this thread). The words that lookup
      // would have had (Session::Connect, RelayLink).
      const bool host = a.into == address;
      const auto words =
          std::format("{} {}", host ? "unknown host" : "unknown relay", a.lookup.Name());
      if ((host || relayNeeded) && unknown.empty())
        unknown = words;
      else if (!host && relay) {
        log::Warn("session: {}: on without the relay", words);
        relay->failed = words;
      }
    }
    // Another relay not known or still out: this session does without it.
    if (relay)
      std::erase_if(relay->more, [&](const std::string &more) {
        return std::ranges::any_of(asked, [&](const Asked &a) {
          return a.more && a.into == &more && !a.lookup.Address();
        });
      });
    return unknown;
  }

  // Runs one session; answers why it ended.
  std::string Session(std::stop_token stop) {
    auto &runtime = Runtime::Get();
    // Nothing queued for or from the last session reaches this one, nor
    // its clock: none until this one's is known (a guest's Welcome).
    runtime.ForgetClock();
    runtime.ResetSession();
    Regions::Get().Reset();
    // The partners' views too: another session counts its looks from one again
    // (a view of an earlier look than the last heard is dropped) and has
    // another clock.
    for (const auto &ended : Optics::Get().Clear())
      OpticsEnded(ended, "another session");
    // (A session that ended without the endpoint's word, ours left: its
    // vendors, hits and rules.)
    Combat::Get().EndSession();
    std::string error;
    // (Without Phantom Liberty no session starts, unless compat = off: then
    // the other side refuses us, in words.)
    const Identity identity{.name = config.name,
                            .body = body,
                            .install = runtime.installation.install,
                            .mods = ModRecords::Get().OursForIdentity(),
                            .tellsMods = true,
                            .expansion = runtime.Expansion() != compat::Expansion::Disabled &&
                                         runtime.Expansion() != compat::Expansion::Missing,
                            .settlesTrades = true,
                            .seat = runtime.SeatToken()};
    ModRecords::Get().Ended();
    runtime.ClearDifferences();
    report::SessionSummary summary{
        .build = runtime.installation.install.build,
        .role = NameOf(config.role),
        .startedUtc = std::format("{:%Y-%m-%d %H:%M:%S}", std::chrono::floor<std::chrono::seconds>(
                                                              std::chrono::system_clock::now()))};
    const auto startedAt = std::chrono::steady_clock::now();
    // Hosting on a relay: this game's host ID, bound there and told to the
    // guests (proto::HostCard).
    if (config.role == Config::Role::Host && !config.relay.empty() && !hostKey) {
      if ((hostKey = runtime.HostKey())) {
        sessionNote = net::SessionNote(config.hostKeyFile.parent_path() / "session.key");
        if ((sessionLeft = sessionNote.Left()))
          log::Info("this game's last session was cut short: its guests are let back in this one");
      }
    }
    auto relay = RelayOf();
    // A guest with a join code (or a recent host's ID) goes through the
    // relay, after the address when tandem.ini gives one; without, to the
    // address only.
    const bool byCode = !config.joinCode.empty() || !config.hostId.empty();
    JoinTarget target{.address = !byCode || config.addressSet ? config.address : "",
                      .port = config.port};
    // The names (the host's, the relays') looked up off this thread
    // (tandem/lookup.hpp): the game thread waits for this one when the
    // player leaves or quits, and a lookup with the name servers out of
    // reach takes seconds nobody can call off.
    // (A guest by address goes without the relay: its name is not asked.)
    const bool guest = config.role == Config::Role::Join;
    if (const auto unknown = LookUp(stop, guest ? &target.address : nullptr,
                                    relay && (!guest || byCode) ? &*relay : nullptr, guest);
        !unknown.empty() || stop.stop_requested()) {
      if (stop.stop_requested())
        return "left before the session began";
      log::Error("could not start the session: {}", unknown);
      runtime.PushEvent({ScriptEvent::Kind::SessionEnded, 0, unknown, {}});
      return unknown;
    }
    if (byCode)
      target.relay = relay;
    std::unique_ptr<Endpoint> endpoint;
    if (config.role == Config::Role::Host) {
      endpoint = Endpoint::Host(
          identity, config.port, error,
          {.grace = kPlayerGrace, .guests = static_cast<std::size_t>(config.maxPlayers - 1)},
          relay);
    } else if (byCode && !relay)
      error = "a join code needs a relay (relay = host:port in tandem.ini)";
    else
      endpoint = Endpoint::Join(identity, target, error);
    if (!endpoint) {
      log::Error("could not start the session: {}", error);
      runtime.PushEvent({ScriptEvent::Kind::SessionEnded, 0, error, {}});
      return error;
    }
    // Golden traces (tandem.ini golden = on, docs/architecture/recordings.md):
    // everything this session's endpoint hears, says and decides, from its
    // first call on; tools/scenario.sh fetches them. Gone before the endpoint.
    // A test game's run record (run_record.hpp) is the same trace in a folder
    // of its own, with the frames beside it; golden = on: its folder's, the
    // frames there too.
    std::unique_ptr<trace::Recorder> golden;
    if (config.golden || config.RunRecord()) {
      const auto folder =
          config.commandFile.parent_path() / "recordings" / (config.golden ? "golden" : "runs");
      if (!config.golden)
        runs::Prepare(folder);
      auto path =
          folder /
          std::format("{}-{}.ttrace",
                      record::SegmentName(std::chrono::duration_cast<std::chrono::seconds>(
                                              std::chrono::system_clock::now().time_since_epoch())
                                              .count()),
                      NameOf(config.role));
      golden = std::make_unique<trace::Recorder>(
          *endpoint, trace::Recorder::Options{
                         .path = path, .note = "game " + runtime.installation.install.build});
      if (golden->Failed()) {
        log::Warn("golden: {}", golden->Error());
        golden.reset();
      } else {
        log::Info("golden: tracing this session to {}", log::Shown(path));
        if (config.RunRecord())
          runs::Begin(path.replace_extension(".tframes"), NameOf(config.role));
      }
    }
    if (config.role == Config::Role::Host && relay && hostKey)
      endpoint->SetHostCard({.id = net::HostIdOf(*hostKey)});
    Publish(config.role == Config::Role::Host ? SessionStatus::State::InSession
                                              : SessionStatus::State::Connecting,
            {}, endpoint.get());
    std::string endReason, refusal;
    bool wasIn = false;                        // hosting, or welcomed by a host
    std::optional<std::uint32_t> tradesOfLoad; // our save's trades at the table (TradeLink)
    bool clockUnsure = false;                  // `host clock` registered (Endpoint::ClockUnsure)
    netcode::FrozenWatch frozen;               // our game frozen while our car moves
    // Host: our new world is asked about the old record's devices (its log
    // line once it is over).
    bool devicesAnew = false;
    if (recorder.IsOpen())
      Tap(*endpoint);
    if (runtime.config.sceneKbps != 0)
      endpoint->SetSceneBudget(runtime.config.sceneKbps * 125);
    // The host's level_gap (progress::SessionLevelOf), as this session began.
    endpoint->SetLevelGap(config.levelGap);
    // The recorder (recording.hpp): everything this endpoint says. Before
    // the repeats below, so a segment starts with our V's look and seat.
    if (Recording::Get().Enabled())
      endpoint->SetRecordTap([](const proto::Message &message) { Recording::Get().Add(message); });
    if (lastAppearance)
      endpoint->SetLocalAppearance(*lastAppearance);
    if (lastHeld)
      endpoint->SetLocalHeld(*lastHeld);
    if (lastLend)
      endpoint->SendCombat(*lastLend);
    if (lastPaint)
      endpoint->SendCombat(*lastPaint);
    if (lastOwnCar)
      endpoint->SendCombat(*lastOwnCar);
    // What this game runs without (degradations.hpp): said to the session
    // from its start and at every change.
    auto degradedSeen = Degradations::Get().Local().Changes();
    auto degradedSaid = Degradations::Get().Local().Wire();
    // Moved props the session's full record of rests could not keep; the
    // same for broken pieces and devices.
    std::uint64_t propsUnrecorded = 0, piecesForgotten = 0, devicesUnrecorded = 0;
    std::uint64_t breaksDropped = 0, breaksUnshown = 0;
    // Dropped bags past the session's full record of them (host).
    std::uint64_t bagsUnrecorded = 0;
    // Guest: device words the plugin's queues dropped, the host's record to
    // ask again (rate-limited).
    bool devicesResyncOwed = false;
    std::uint64_t devicesResyncUs = 0;
    endpoint->SendCombat(degradedSaid);
    if (lastSeat)
      endpoint->SetLocalSeat(*lastSeat);
    // Our radio's song start goes on the session's clock: said once that is
    // known (below).
    bool radioSaid = false;
    if (lastStealth)
      endpoint->SetLocalStealth(*lastStealth);
    if (lastPaused)
      endpoint->SetLocalPaused(true);
    if (lastTime)
      endpoint->SetLocalTimeEffect(*lastTime);
    if (lastTransit)
      endpoint->SetLocalTransit(*lastTransit);
    if (lastHeat)
      endpoint->SetLocalHeat(*lastHeat);
    if (lastElsewhere)
      endpoint->SetLocalElsewhere(*lastElsewhere);
    if (lastActivity)
      endpoint->SetLocalActivity(*lastActivity);
    if (lastVitals)
      endpoint->SetLocalVitals(*lastVitals);
    // (Through the mark below: a session that begins behind a loading screen.)
    presence::LoadingMark loadingMark;
    bool loadingSaid = false;
    if (const auto presence = loadingMark.Step(lastPresence, false, net::NowUs()))
      endpoint->SetLocalPresence(*presence);
    if (lastStatusVisuals)
      endpoint->SetLocalStatusVisuals(*lastStatusVisuals);
    // Comms: whom we share tags with, and our waypoint, from the start.
    endpoint->SetLocalLink(Comms::Get().SessionLink());
    if (const auto waypoint = Comms::Get().OwnWaypoint())
      endpoint->SetLocalWaypoint(*waypoint);
    if (config.role == Config::Role::Host)
      log::Info("hosting on UDP {}{}", config.port,
                relay ? std::format(", and through relay {}:{}", relay->address, relay->port) : "");
    else if (target.address.empty())
      log::Info("joining code {} through relay {}:{}", net::DisplayJoinCode(config.joinCode),
                config.relay, config.relayPort);
    else
      log::Info("joining {}:{}{}", config.address, config.port,
                target.relay ? " (through the relay if it does not answer)" : "");
    // The relay as last logged and handed to scripts.
    std::optional<net::RelayStatus> relayShown;
    // What this session's relay link was told last (it starts from RelayOf).
    bool directApplied = runtime.directOn;
    std::uint32_t newCodesAsked = runtime.newCodeRequests.load();
    // The lobby list: what the relay was told of our session (none: private).
    std::optional<net::RelayListing> listingSaid;

    auto nextReport = std::chrono::steady_clock::now() + 10s;
    std::optional<proto::PlayerState> pendingLocal;
    std::optional<proto::PoseState> pendingPose;
    std::uint64_t pendingSinceUs = 0, lastPoseUs = 0;
    // Once a minute (and on tools/game.sh cmd perf): the traffic, the
    // netcode's counters, the frame cost, the queues (netcode.md).
    auto nextMinute = std::chrono::steady_clock::now() + 60s;
    auto lastTraffic = endpoint->Traffic();
    auto lastTrafficUs = net::NowUs();
    std::uint64_t notFinite = 0; // messages dropped so (Endpoint::NetCounters), as last said
    auto nextStatus = std::chrono::steady_clock::now() + 500ms;
    bool ended = false;
    SilentWatch silentWatch;
    // Our game announced or removed NPCs of its own: the owners the scripts
    // read change with them.
    bool announced = false;
    // Who runs the world round each V, as the scripts last read it.
    std::map<proto::PlayerId, proto::PlayerId> areasSaid;
    std::uint32_t reportedRequests = 0;
    std::uint64_t reportedPropWords = 0;

    while (!stop.stop_requested() && !ended) {
      stall::NetBeat(stall::kPass);
      // Watchdog (runtime.hpp): one line when the game thread stops ticking,
      // one when it comes back. A pause menu or a loading screen stops the
      // script tick while the engine's frames run on: that is "paused"; so
      // is the game's own loading screen while the engine's frames stop
      // behind it (the world streaming, up to observer::kLoadingStallUs:
      // Runtime::HeldNotStalled); a crash or a hang stops both: "silent".
      if (const auto last = runtime.LastGameFrameUs(); last) {
        const auto now = net::NowUs();
        const bool framesRun = runtime.HeldNotStalled(now);
        if (!silentSinceUs && now - last > 5'000'000) {
          silentSinceUs = last;
          silencePaused = framesRun;
          if (framesRun && runtime.LoadingShown(now))
            log::Info("watchdog: game thread paused for 5 s (the game's loading screen)");
          else if (framesRun && runtime.SkipHeld(now))
            log::Info("watchdog: game thread held for 5 s (the game's time skip: its world "
                      "rebuilt, the engine's frames stopped behind it, {:.1f} s ago)",
                      static_cast<double>(now - runtime.SkipSignUs()) / 1e6);
          else if (framesRun && lastVitals && lastVitals->life == proto::Life::Out)
            // The death menu pauses the game as the pause menu does: a lost
            // session's death screen waits for its player (soak-host's 78 to
            // 315 s, 2026-12-05, read as a hang).
            log::Info("watchdog: game thread paused for 5 s (our V is out: its death screen, "
                      "or a pause menu; the engine's frames run)");
          else if (framesRun)
            log::Info("watchdog: game thread paused for 5 s (a pause menu or a loading screen: "
                      "the engine's frames run)");
          else {
            log::Warn("watchdog: game thread silent for 5 s (crashed or hung: the engine's "
                      "frames stopped too)");
            stall::GameSilent(now - last);
          }
        } else if (silentSinceUs && silencePaused && !framesRun && now - last > 5'000'000) {
          silencePaused = false;
          log::Warn("watchdog: game thread silent: the engine's frames stopped too, {:.1f} s into "
                    "the pause (crashed or hung)",
                    static_cast<double>(now - silentSinceUs) / 1e6);
          stall::GameSilent(now - silentSinceUs);
        } else if (silentSinceUs && now - last < 1'000'000) {
          log::Info("watchdog: game thread back after {:.1f} s",
                    static_cast<double>(last - silentSinceUs) / 1e6);
          silentSinceUs = 0;
        }
      }
      // 2 ms: states go out within a frame of the game handing them over.
      // `shared`: what the scripts' checks compare with changed.
      bool shared = std::exchange(announced, false);
      bool street = false;
      // A world loaded inside the session (Runtime::TakeWorldAnew): the
      // scripts are new and know nothing of it. The welcome again, as at a
      // join: who we are, who is here (their puppets, the story's others),
      // and a guest's story as its record has it (the host's journal, call,
      // hub, scene, restrictions, prefabs, activities, world: none of them
      // said again by the host, whose world did not change). Before the
      // welcome there is nothing to tell: it comes the usual way.
      if (runtime.TakeWorldAnew() && wasIn && endpoint->IsJoined()) {
        // Our old world's NPCs and bodies are not in this one, and the new
        // scripts know none of them: gone for everyone (else the others
        // kept them frozen for good, and a new id of ours met an old one).
        // Host: our records of the world we publish are the old world's
        // too: its devices asked of our new game, its bags of ours gone,
        // its breaches forgotten, the ledger's deaths and the dead vendors
        // before it forgotten for everyone (OurRecordsAnew, WorldRewound:
        // our game hears it from the combat inbox, as a guest's does).
        const auto devicesBefore = endpoint->Devices().Size();
        const auto bagsBefore = endpoint->WorldItems().size();
        const auto deathsBefore = endpoint->Deaths().Size();
        endpoint->OurWorldAnew();
        if (endpoint->IsHost()) {
          devicesAnew = endpoint->DevicesAnew();
          const auto &rewound = endpoint->Rewound();
          log::Info("session: our old world's records: {} device(s) asked of our new world, {} "
                    "bag(s) of ours gone ({} kept), {} death(s) up to {} forgotten (load {})",
                    devicesBefore, bagsBefore - endpoint->WorldItems().size(),
                    endpoint->WorldItems().size(), deathsBefore - endpoint->Deaths().Size(),
                    rewound ? rewound->deaths : 0u, rewound ? rewound->loads : 0u);
        }
        const auto you = endpoint->You();
        runtime.PushEvent({ScriptEvent::Kind::InSession, you, {}, body});
        Story::Get().PushInbound(
            {.kind = StoryInbound::Kind::InSession, .player = you, .host = endpoint->HostPlayer()});
        std::size_t others = 0;
        for (const auto &[id, player] : endpoint->Players()) {
          if (id == you)
            continue;
          ++others;
          // Away, its place kept: told so, or the new scripts built a body
          // for nobody. (The story and comms let go of it as it went.)
          if (endpoint->IsAway(id)) {
            log::Info("session: player {} ({}) is still away: our new scripts told so", id,
                      player.name);
            runtime.PushEvent({ScriptEvent::Kind::PlayerAway, id, player.name, player.body});
            continue;
          }
          runtime.PushEvent({ScriptEvent::Kind::PlayerJoined, id, player.name, player.body});
          Story::Get().PushInbound({.kind = StoryInbound::Kind::Joined, .player = id});
        }
        // Our street vehicles were the old world's bodies: gone with it.
        // The new scripts know none of them and would never say so (their
        // proxies stood frozen on the other screens, their ids taken):
        // said gone now, before the scripts hear the session again. The
        // ones near a partner went to that player at our loading screen
        // (Endpoint::InheritTrafficOf); the others' come back by the new
        // scripts' check (SharedTraffic).
        std::vector<proto::TrafficId> ours;
        for (const auto &[id, spawn] : endpoint->SharedTraffic())
          if (endpoint->OwnsTraffic(id))
            ours.push_back(id);
        for (const auto id : ours)
          endpoint->SendTrafficGone({.id = id, .reason = proto::kTrafficAway});
        // A host's own story is its new world's: of its record, only what
        // the others said of theirs (their flags: busy in a private scene,
        // watching through our eyes; their gates), which they say again
        // only when it changes. Without it, a guest busy at the load kept
        // its puppet's pose held when its scene ended, and one watching
        // our moment got no view from us (read offline, 2026-12-14).
        const auto othersOwn = [&](const proto::Message &message) {
          if (const auto *state = std::get_if<proto::StoryState>(&message))
            return state->player != you;
          if (const auto *gates = std::get_if<proto::StoryGates>(&message))
            return gates->player != you;
          return false;
        };
        std::size_t told = 0;
        for (auto &message : endpoint->StoryNow()) {
          if (endpoint->IsHost() && !othersOwn(message))
            continue;
          Story::Get().PushInbound(
              {.kind = StoryInbound::Kind::Message, .message = std::move(message)});
          ++told;
        }
        // The partners' waypoints, said only when they move: shown again.
        // A guest's world is its save's, none of what the session changed
        // in it: the host's devices, its world, its NPCs and the players as
        // the host has them, asked again. (No epoch: our NPCs and vehicles
        // are said gone above, not handed to heirs.)
        Comms::Get().WorldAnew(endpoint->Waypoints());
        if (!endpoint->IsHost())
          endpoint->AskResync(proto::kDomainDevices | proto::kDomainWorld | proto::kDomainNpcs |
                              proto::kDomainPlayers);
        shared = true;
        log::Info("session: our world anew, the welcome told again (player {}, {} other(s), {} "
                  "story message(s), {} street vehicle(s) of the old world said gone)",
                  you, others, told, ours.size());
      }
      // The trip home's verdict on our bags of the world before that load.
      if (const auto bags = runtime.TakeOwnBagsAnew(); bags >= 0 && endpoint->IsJoined()) {
        log::Info("loot: our bags of the world before the load: {}",
                  bags == 1 ? "shown to our new world (our V is given the record they left)"
                            : "taken to nobody (our pack is a save's, from before them)");
        endpoint->OurBagsAnew(bags == 1);
      }
      if (devicesAnew && !endpoint->DevicesAnew()) {
        devicesAnew = false;
        log::Info("devices: our new world has answered for the old record: {} device(s) kept",
                  endpoint->Devices().Size());
      }
      stall::NetBeat(stall::kUpdate);
      for (const auto &event : endpoint->Update(2ms)) {
        std::visit(
            [&](const auto &e) {
              using E = std::decay_t<decltype(e)>;
              if constexpr (std::is_same_v<E, events::Joined>) {
                log::Info("in the session as player {} (host {}{})", e.you, e.host,
                          endpoint->ThroughRelay() ? ", through the relay" : "");
                if (const auto secret = endpoint->RelaySessionSecret();
                    secret && !endpoint->IsHost()) {
                  const auto relay = endpoint->Relay();
                  rejoin.Joined(*secret, relay ? relay->at : std::string());
                }
                wasIn = true;
                runtime.CameBack(); // if we waited
                // Our ids from now on: past any the session's record held
                // under our player id (an earlier run of our game that
                // crashed, a player that left: heirs may still run those).
                if (!endpoint->IsHost()) {
                  const auto floors = endpoint->WelcomeFloors();
                  SeedNpcIds(floors.npc);
                  SeedTrafficIds(floors.traffic);
                }
                // Nothing silent: one line at the session's start and end,
                // and the player is told again what holds.
                Degradations::Get().BeginSession();
                if (const auto line = Degradations::Get().Local().Summary();
                    line == "degraded: none")
                  log::Info("session start: {}", line);
                else
                  log::Warn("session start: {}", line);
                runtime.NotePlayerName(e.you, config.name);
                runtime.SetYou(e.you);
                Recording::Get().Joined(endpoint->IsHost(), e.you, e.host);
                runtime.PushEvent({ScriptEvent::Kind::InSession, e.you, {}, body});
                Publish(SessionStatus::State::InSession, {}, endpoint.get());
                // Joined: worth offering again (the host's name comes with the
                // roster), on the entry of the way we came (hosts::WelcomedBy):
                // a host-ID join moves that host's line first, never adds an
                // address row; a code's waits for the host's name.
                if (!endpoint->IsHost()) {
                  using Entry = hosts::Welcome::Entry;
                  const auto entry = hosts::WelcomedBy(JoinedOf(config), {}).entry;
                  if (entry == Entry::ById)
                    runtime.RememberHostById(config.hostId, {});
                  else if (entry == Entry::ByAddress)
                    runtime.RememberHost({config.address, config.port}, {});
                }
                shared = true;
                Story::Get().PushInbound(
                    {.kind = StoryInbound::Kind::InSession, .player = e.you, .host = e.host});
                Comms::Get().PushInbound({.kind = CommsInbound::Kind::InSession, .player = e.you});
              } else if constexpr (std::is_same_v<E, events::PlayerJoined>) {
                log::Info("{} joined (player {}, body {})", e.player.name, e.player.id,
                          static_cast<int>(e.player.body));
                runtime.NotePlayerName(e.player.id, e.player.name);
                if (!endpoint->IsHost() && e.player.id == endpoint->HostPlayer()) {
                  // The host, offered again next time, and our V as the one
                  // we join it with (campaigns.hpp): by address, or by its
                  // name when we came with a join code; by its ID when we
                  // came by it (hosts::WelcomedBy).
                  const auto welcome = hosts::WelcomedBy(JoinedOf(config), e.player.name);
                  using Entry = hosts::Welcome::Entry;
                  if (welcome.entry == Entry::ById)
                    runtime.RememberHostById(config.hostId, e.player.name);
                  else if (welcome.entry == Entry::ByAddress)
                    runtime.RememberHost({config.address, config.port}, e.player.name);
                  else if (welcome.entry == Entry::ByCode)
                    runtime.RememberCodeHost(config.joinCode, e.player.name);
                  if (!welcome.key.empty())
                    campaign::JoinedWith(welcome.key);
                }
                shared = true;
                runtime.PushEvent(
                    {ScriptEvent::Kind::PlayerJoined, e.player.id, e.player.name, e.player.body});
                Story::Get().PushInbound(
                    {.kind = StoryInbound::Kind::Joined, .player = e.player.id});
                Comms::Get().PushInbound(
                    {.kind = CommsInbound::Kind::Joined, .player = e.player.id});
              } else if constexpr (std::is_same_v<E, events::PlayerLeft>) {
                log::Info("player {} left", e.player);
                shared = true;
                runtime.ForgetRemote(e.player);
                runtime.PushEvent({ScriptEvent::Kind::PlayerLeft, e.player, {}, {}});
                // Its view, for those who looked through its optics.
                if (const auto ended = Optics::Get().Forget(e.player))
                  OpticsEnded(*ended, "it left");
                // Its car's paint goes with it (a namesake's car is stock).
                Combat::Get().PushInbound(proto::CarPaint{.player = e.player});
                // And its summoned car: no one's now (its copy stays parked).
                Combat::Get().PushInbound(proto::OwnCar{.player = e.player});
                // And what its game ran without.
                Combat::Get().PushInbound(proto::Degraded{.player = e.player});
                Story::Get().PushInbound({.kind = StoryInbound::Kind::Left, .player = e.player});
                Comms::Get().PushInbound({.kind = CommsInbound::Kind::Left, .player = e.player});
              } else if constexpr (std::is_same_v<E, events::NamedAs>) {
                // Another player has our name: the session shows us as "V (2)".
                log::Info("the session shows us as {} ({} is taken)", e.shown, e.asked);
                runtime.NotePlayerName(endpoint->You(), e.shown);
                runtime.PushEvent({ScriptEvent::Kind::Renamed, endpoint->You(), e.shown, {}});
              } else if constexpr (std::is_same_v<E, events::PlayerAway>) {
                // Its place kept (session.md, "Away"): its body goes as at a
                // leave and comes back as at a join, under the same id.
                shared = true;
                if (e.away) {
                  log::Info("player {} away: silent past the timeout, its place kept {} s",
                            e.player.id, kPlayerGrace.count() / 1000);
                  runtime.ForgetRemote(e.player.id);
                  runtime.PushEvent(
                      {ScriptEvent::Kind::PlayerAway, e.player.id, e.player.name, e.player.body});
                  Combat::Get().PushInbound(proto::CarPaint{.player = e.player.id});
                  Combat::Get().PushInbound(proto::OwnCar{.player = e.player.id});
                  Combat::Get().PushInbound(proto::Degraded{.player = e.player.id});
                  Story::Get().PushInbound(
                      {.kind = StoryInbound::Kind::Left, .player = e.player.id});
                  Comms::Get().PushInbound(
                      {.kind = CommsInbound::Kind::Left, .player = e.player.id});
                } else {
                  log::Info("player {} back from away ({})", e.player.id, e.player.name);
                  runtime.NotePlayerName(e.player.id, e.player.name);
                  runtime.PushEvent(
                      {ScriptEvent::Kind::PlayerBack, e.player.id, e.player.name, e.player.body});
                  Story::Get().PushInbound(
                      {.kind = StoryInbound::Kind::Joined, .player = e.player.id});
                  Comms::Get().PushInbound(
                      {.kind = CommsInbound::Kind::Joined, .player = e.player.id});
                }
              } else if constexpr (std::is_same_v<E, events::PlayerReturned>) {
                // Its puppet and seat stay; its new game sends its look again.
                log::Info("{} is back on a new connection (player {})", e.player.name, e.player.id);
              } else if constexpr (std::is_same_v<E, events::RemoteInstall>) {
                // Another player's game against ours: told on screen, kept
                // for the menu and the report; never a reason to refuse.
                log::Info("{} (player {}) runs tandem {}, game {}, scripts {:016x}, tweaks "
                          "{:016x}, {} other mod(s) {:016x}",
                          e.name, e.player, e.install.build,
                          e.install.game.empty() ? "?" : e.install.game, e.install.scripts,
                          e.install.tweaks, e.install.modCount, e.install.mods);
                for (const auto &line : e.differences) {
                  runtime.NoteDifference(line);
                  summary.notes.push_back(line);
                  Notice(line, line, 600'000'000);
                }
              } else if constexpr (std::is_same_v<E, events::RemoteMods>) {
                ModRecords::Get().OnCompared(e);
                if (e.comparison.Differ())
                  summary.notes.push_back(mods::Describe(e.comparison, e.name));
              } else if constexpr (std::is_same_v<E, events::ModNamesFrom>) {
                ModRecords::Get().OnNames(e);
              } else if constexpr (std::is_same_v<E, events::SubstitutesFrom>) {
                ModRecords::Get().OnSeen(e);
              } else if constexpr (std::is_same_v<E, events::JoinRefused>) {
                // Anyone who reaches the port is refused as often as it asks,
                // under as many names: what is kept and shown of it is bounded
                // (a notice every 5 s at most, 64 notes in the report).
                runtime.NoteDifference(e.notice);
                if (summary.notes.size() < 64)
                  summary.notes.push_back(e.notice);
                if (notices.Allow("refused", net::NowUs(), 5'000'000))
                  Notice("refused " + e.name, e.notice);
              } else if constexpr (std::is_same_v<E, events::RemoteState>) {
                runtime.PushRemote(e.state, e.recovered);
              } else if constexpr (std::is_same_v<E, events::RemotePose>) {
                runtime.PushRemotePose(e.pose);
              } else if constexpr (std::is_same_v<E, events::HostActorPose>) {
                runtime.PushActorPose(e.pose);
              } else if constexpr (std::is_same_v<E, events::RemoteHeld>) {
                runtime.PushRemoteHeld(e.held);
              } else if constexpr (std::is_same_v<E, events::RemoteShot>) {
                runtime.PushRemoteShot(e.shot);
              } else if constexpr (std::is_same_v<E, events::RemoteSeat>) {
                log::Info("player {}: seat {:#x} in vehicle {:#x} of player {}", e.seat.player,
                          e.seat.seat, e.seat.vehicle, e.seat.owner);
                runtime.PushRemoteSeat(e.seat);
              } else if constexpr (std::is_same_v<E, events::RemoteVehicle>) {
                runtime.PushRemoteVehicle(e.vehicle);
              } else if constexpr (std::is_same_v<E, events::RemoteTransit>) {
                log::Info("player {}: ride {} (flags {:#x}, station {} next {}, seat {:#x})",
                          e.transit.player, static_cast<int>(e.transit.kind), e.transit.flags,
                          e.transit.at, e.transit.next, e.transit.seat);
                runtime.PushRemoteTransit(e.transit);
              } else if constexpr (std::is_same_v<E, events::HostNpcSeat>) {
                runtime.PushNpcEvent({.kind = NpcEvent::Kind::Seat,
                                      .spawn = {.npc = e.seat.npc, .appearance = e.seat.seat},
                                      .player = e.seat.owner});
              } else if constexpr (std::is_same_v<E, events::RemoteVehicleRadio>) {
                log::Info("player {}: car radio {}, station {}, track {:#x}{}", e.radio.player,
                          e.radio.on ? "on" : "off", e.radio.station, e.radio.track,
                          e.radio.trackStartUs ? " (start known)" : "");
                runtime.PushRemoteRadio(e.radio);
              } else if constexpr (std::is_same_v<E, events::HostWorld>) {
                runtime.PushHostWorld(e.world);
              } else if constexpr (std::is_same_v<E, events::HostNpcSpawn>) {
                shared = true;
                runtime.PushNpcEvent({NpcEvent::Kind::Spawn, e.spawn, 0});
              } else if constexpr (std::is_same_v<E, events::HostNpcGone>) {
                shared = true;
                runtime.PushNpcEvent(
                    {.kind = NpcEvent::Kind::Gone,
                     .spawn = {.npc = e.gone.npc},
                     .reason = e.gone.reason,
                     .player = e.gone.killer,
                     // (128: a body shown again, HostNpcGone::retold)
                     .flags = static_cast<std::uint8_t>(e.gone.flags | (e.retold ? 128 : 0))});
                runtime.ForgetRemote(kNpcPuppetBase + e.gone.npc);
              } else if constexpr (std::is_same_v<E, events::HostNpcHealth>) {
                runtime.PushNpcEvent({.kind = NpcEvent::Kind::Health,
                                      .spawn = {.npc = e.health.npc},
                                      .amount = e.health.health,
                                      .flags = e.health.flags});
              } else if constexpr (std::is_same_v<E, events::NpcEffectBy>) {
                for (const auto effect : e.effect.effects)
                  runtime.PushNpcEvent({.kind = NpcEvent::Kind::Effect,
                                        .spawn = {.npc = e.effect.npc, .record = effect},
                                        .player = e.effect.player,
                                        .flags = static_cast<std::uint8_t>(e.effect.by >> 8),
                                        .attacker = e.effect.attacker,
                                        .source = e.effect.source});
              } else if constexpr (std::is_same_v<E, events::NpcHitBy>) {
                // An older guest's hit: applied as a strike (Outcomes.reds).
                Combat::Get().PushInbound(combat::FromHit(e.hit));
              } else if constexpr (std::is_same_v<E, events::Combat>) {
                // A street race's word: Races.reds (activity.hpp), not the hits'.
                if (const auto *race = std::get_if<proto::Race>(&e.message))
                  Activities::Get().PushRace({.kind = RaceNote::Kind::Heard, .race = *race});
                // Another game's traffic lights: Lights.reds (TandemStreet).
                else if (const auto *lights = std::get_if<proto::TrafficLights>(&e.message))
                  runtime.PushLights(*lights);
                // A body's rest: drawn on our copy (Corpses.reds).
                else if (const auto *corpse = std::get_if<proto::CorpsePose>(&e.message))
                  runtime.PushCorpsePose(*corpse);
                // A body its owner cannot read: asked of us, or told to us.
                else if (const auto *seen = std::get_if<proto::CorpseSeen>(&e.message))
                  runtime.PushCorpseSeen(*seen);
                // A ledger death's body at rest: Ledger.reds lays its body so.
                else if (const auto *pose = std::get_if<proto::DeathPose>(&e.message))
                  runtime.PushDeathPose(*pose);
                else {
                  // The host's save load: forgotten here at once, not when
                  // the scripts drain the inbox (TandemFight.TakeEvents runs
                  // in TandemOutcomes.Tick, after TandemNpcs.Share): the
                  // host's new scripts' first share asked DiedBy before it,
                  // and buried for good every NPC of the old world's deaths
                  // that its reload ran again (a replayed fight's enemies,
                  // its quest waiting on them). Applied again in its order
                  // with the inbox (an older death or vendor still there is
                  // below the new floor, or forgotten again).
                  if (const auto *rewound = std::get_if<proto::WorldRewound>(&e.message)) {
                    Regions::Get().Rewind(rewound->deaths);
                    Combat::Get().ForgetDeadVendors();
                  }
                  Combat::Get().PushInbound(e.message);
                }
              } else if constexpr (std::is_same_v<E, events::Trade>) {
                TradeLink::Get().PushInbound(e.message);
              } else if constexpr (std::is_same_v<E, events::NpcActionBy>) {
                const auto &a = e.action;
                runtime.PushActionEvent({.kind = ActionEvent::Kind::Request,
                                         .npc = a.npc,
                                         .player = a.player,
                                         .action = static_cast<std::uint8_t>(a.kind),
                                         .name = a.name,
                                         .item = a.item,
                                         .amount = a.amount,
                                         .direction = a.direction,
                                         .atUs = runtime.DealtHereUs(a.timeUs)});
              } else if constexpr (std::is_same_v<E, events::NpcActionAnswered>) {
                const auto &r = e.reply;
                runtime.PushActionEvent({.kind = ActionEvent::Kind::Reply,
                                         .npc = r.npc,
                                         .action = static_cast<std::uint8_t>(r.kind),
                                         .accepted = r.accepted,
                                         .reason = r.reason});
              } else if constexpr (std::is_same_v<E, events::HostNpcHold>) {
                const auto &h = e.hold;
                runtime.PushActionEvent({.kind = ActionEvent::Kind::Hold,
                                         .npc = h.npc,
                                         .player = h.player,
                                         .action = static_cast<std::uint8_t>(h.how),
                                         .name = h.name});
              } else if constexpr (std::is_same_v<E, events::HostNpcCue>) {
                runtime.PushActionEvent({.kind = ActionEvent::Kind::Cue,
                                         .npc = e.cue.npc,
                                         .player = e.cue.player,
                                         .action = static_cast<std::uint8_t>(e.cue.cue)});
              } else if constexpr (std::is_same_v<E, events::NpcHackBy>) {
                runtime.PushHackEvent({.kind = HackEvent::Kind::Upload,
                                       .npc = e.hack.npc,
                                       .player = e.hack.player,
                                       .action = e.hack.action,
                                       .flags = e.hack.flags,
                                       .seconds = static_cast<float>(e.hack.uploadMs) / 1000.f,
                                       .atUs = runtime.DealtHereUs(e.hack.timeUs)});
              } else if constexpr (std::is_same_v<E, events::HostNpcHackState>) {
                runtime.PushHackEvent({.kind = HackEvent::Kind::State,
                                       .npc = e.state.npc,
                                       .player = e.state.player,
                                       .action = e.state.action,
                                       .state = static_cast<std::int32_t>(e.state.step),
                                       .seconds = static_cast<float>(e.state.uploadMs) / 1000.f});
              } else if constexpr (std::is_same_v<E, events::HostNpcStatus>) {
                runtime.PushHackEvent({.kind = HackEvent::Kind::Status,
                                       .npc = e.status.npc,
                                       .player = e.status.player,
                                       .action = e.status.effect,
                                       .state = e.status.applied ? 1 : 0});
              } else if constexpr (std::is_same_v<E, events::HostPlayerHack>) {
                log::Info("npc {} hacks our V ({:#x})", e.hack.npc, e.hack.action);
                runtime.PushHackEvent({.kind = HackEvent::Kind::PlayerHack,
                                       .npc = e.hack.npc,
                                       .player = e.hack.player,
                                       .action = e.hack.action,
                                       .flags = e.hack.flags,
                                       .atUs = runtime.DealtHereUs(e.hack.timeUs)});
              } else if constexpr (std::is_same_v<E, events::VehicleHackOn>) {
                log::Info("player {} hacked the car we drive ({})", e.hack.player,
                          static_cast<int>(e.hack.hack));
                runtime.PushHackEvent({.kind = HackEvent::Kind::Car,
                                       .player = e.hack.player,
                                       .state = static_cast<std::int32_t>(e.hack.hack),
                                       .seconds = e.hack.seconds});
              } else if constexpr (std::is_same_v<E, events::TrafficHacked>) {
                log::Info("player {} hacked vehicle {:#x} ({}, {:.1f} s{})", e.hack.player,
                          e.hack.id, static_cast<int>(e.hack.hack), e.hack.seconds,
                          e.ours ? ", ours to apply" : "");
                runtime.PushHackEvent({.kind = HackEvent::Kind::Traffic,
                                       .npc = e.hack.id,
                                       .player = e.hack.player,
                                       .state = static_cast<std::int32_t>(e.hack.hack),
                                       .flags = e.ours ? 1 : 0,
                                       .seconds = e.hack.seconds});
              } else if constexpr (std::is_same_v<E, events::HitByNpc>) {
                runtime.PushPlayerHit(e.hit);
              } else if constexpr (std::is_same_v<E, events::ShotAtUs>) {
                runtime.PushShotAt(e.shot);
              } else if constexpr (std::is_same_v<E, events::ShotHitBy>) {
                runtime.PushShotHit(e.hit);
              } else if constexpr (std::is_same_v<E, events::TrafficSpawned>) {
                street = true;
                runtime.PushStreetEvent(
                    {.kind = StreetEvent::Kind::Spawn, .spawn = e.spawn, .flags = e.spawn.flags});
              } else if constexpr (std::is_same_v<E, events::TrafficMoved>) {
                runtime.PushTrafficStates(e.states);
              } else if constexpr (std::is_same_v<E, events::TrafficLeft>) {
                street = true;
                if (e.gone.reason == proto::kTrafficTaken)
                  log::Info("street: vehicle {:#x} is player {}'s car now", e.gone.id,
                            e.gone.player);
                runtime.PushStreetEvent({.kind = StreetEvent::Kind::Gone,
                                         .spawn = {.id = e.gone.id},
                                         .reason = e.gone.reason,
                                         .player = e.gone.player});
                runtime.ForgetTraffic(e.gone.id);
              } else if constexpr (std::is_same_v<E, events::TrafficChanged>) {
                street = true;
                runtime.PushStreetEvent({.kind = StreetEvent::Kind::Status,
                                         .spawn = {.id = e.status.id},
                                         .flags = e.status.flags,
                                         .amount = e.status.health});
              } else if constexpr (std::is_same_v<E, events::TrafficGive>) {
                street = true;
                log::Info("street: the host asks us to give vehicle {:#x} to player {}", e.id,
                          e.to);
                runtime.PushStreetEvent(
                    {.kind = StreetEvent::Kind::Give, .spawn = {.id = e.id}, .player = e.to});
              } else if constexpr (std::is_same_v<E, events::TrafficTake>) {
                street = true;
                const auto &s = e.state;
                log::Info("street: vehicle {:#x} is ours now (from player {}{})", s.id, s.from,
                          (s.handover & proto::kHandoverInherited) ? ", inherited" : "");
                // Ours to move now: the giver's track is of no use (a new one
                // starts if it is ever another game's again).
                runtime.ForgetTraffic(s.id);
                runtime.PushStreetEvent({.kind = StreetEvent::Kind::Take,
                                         .spawn = {.id = s.id,
                                                   .position = s.position,
                                                   .orientation = s.orientation,
                                                   .flags = s.flags},
                                         .flags = s.flags,
                                         .reason = s.handover,
                                         .player = s.from,
                                         .amount = s.health,
                                         .vector = s.velocity});
              } else if constexpr (std::is_same_v<E, events::TrafficOwnerChanged>) {
                street = true;
                log::Info("street: vehicle {:#x} is run by player {} now (was {})", e.id, e.owner,
                          e.was);
                runtime.PushStreetEvent({.kind = StreetEvent::Kind::Owner,
                                         .spawn = {.id = e.id},
                                         .reason = static_cast<std::int32_t>(e.was),
                                         .player = e.owner});
              } else if constexpr (std::is_same_v<E, events::TrafficHitBy>) {
                if ((e.hit.flags & proto::kTrafficHitCollision) != 0)
                  runtime.PushStreetBump(e.hit);
                runtime.PushStreetEvent({.kind = StreetEvent::Kind::Hit,
                                         .spawn = {.id = e.hit.id, .position = e.hit.position},
                                         .flags = e.hit.flags,
                                         .player = e.hit.player,
                                         .amount = e.hit.damage,
                                         .vector = e.hit.impulse,
                                         .atUs = runtime.DealtHereUs(e.hit.timeUs)});
              } else if constexpr (std::is_same_v<E, events::RemoteHeat>) {
                log::Info("player {}: wanted level {} (state {})", e.heat.player, e.heat.stage,
                          static_cast<int>(e.heat.state));
                runtime.PushRemoteHeat(e.heat);
              } else if constexpr (std::is_same_v<E, events::RemoteVehicleDamage>) {
                const auto &d = e.damage;
                log::Info("wheels: vehicle {:#x} of player {}: health {:.2f}, flags {:#x}, tyres "
                          "{:#x}, {} part(s) off",
                          d.vehicle, endpoint->VehicleOwner(d.vehicle), d.health, d.flags, d.tyres,
                          d.parts.size());
                runtime.PushVehicleDamage(d);
              } else if constexpr (std::is_same_v<E, events::VehicleHitBy>) {
                runtime.PushWheelsEvent({.kind = WheelsEvent::Kind::Hit,
                                         .player = e.hit.player,
                                         .vehicle = e.hit.vehicle,
                                         .a = e.hit.flags,
                                         .b = e.hit.tyre,
                                         .c = e.hit.window,
                                         .amount = e.hit.damage,
                                         .position = e.hit.position,
                                         .vector = e.hit.direction,
                                         .atUs = runtime.DealtHereUs(e.hit.timeUs)});
              } else if constexpr (std::is_same_v<E, events::RemoteVehicleExit>) {
                log::Info("wheels: player {} left vehicle {:#x} {} (kind {}, flags {})",
                          e.exit.player, e.exit.vehicle,
                          e.exit.kind == proto::ExitKind::Normal ? "by a plain exit"
                                                                 : "the hard way",
                          static_cast<int>(e.exit.kind), e.exit.flags);
                runtime.PushWheelsEvent({.kind = WheelsEvent::Kind::Exit,
                                         .player = e.exit.player,
                                         .vehicle = e.exit.vehicle,
                                         .a = static_cast<std::int32_t>(e.exit.kind),
                                         .b = e.exit.flags,
                                         .vector = e.exit.velocity,
                                         .atUs = runtime.DealtHereUs(e.exit.timeUs)});
              } else if constexpr (std::is_same_v<E, events::RemoteVehicleCombat>) {
                runtime.SetSeatCombat(e.combat);
                runtime.PushWheelsEvent({.kind = WheelsEvent::Kind::Combat,
                                         .player = e.combat.player,
                                         .vehicle = e.combat.vehicle,
                                         .a = static_cast<std::int32_t>(e.combat.mode),
                                         .id = e.combat.weapon});
              } else if constexpr (std::is_same_v<E, events::RemoteMountedFire>) {
                runtime.PushWheelsEvent({.kind = WheelsEvent::Kind::Fire,
                                         .player = e.fire.player,
                                         .vehicle = e.fire.vehicle,
                                         .id = e.fire.weapon,
                                         .id2 = e.fire.slot,
                                         .position = e.fire.target});
              } else if constexpr (std::is_same_v<E, events::GunnerChanged>) {
                log::Info("wheels: vehicle {:#x}: gunner {}", e.gunner.vehicle, e.gunner.gunner);
                runtime.SetGunner(e.gunner);
                runtime.PushWheelsEvent({.kind = WheelsEvent::Kind::Gunner,
                                         .player = e.gunner.gunner,
                                         .vehicle = e.gunner.vehicle,
                                         .id = e.gunner.seat});
              } else if constexpr (std::is_same_v<E, events::RemoteGunnerAim>) {
                runtime.PushGunnerAim(e.aim);
              } else if constexpr (std::is_same_v<E, events::VehicleBumpBy>) {
                runtime.PushBump(e.bump);
              } else if constexpr (std::is_same_v<E, events::NpcRamBy>) {
                runtime.PushWheelsEvent({.kind = WheelsEvent::Kind::Ram,
                                         .player = e.ram.player,
                                         .a = e.ram.flags,
                                         .npc = e.ram.npc,
                                         .position = e.ram.position,
                                         .vector = e.ram.velocity,
                                         .atUs = runtime.DealtHereUs(e.ram.timeUs)});
              } else if constexpr (std::is_same_v<E, events::ChaseChanged>) {
                log::Info("wheels: vehicle {:#x} chases player {}", e.chase.vehicle,
                          e.chase.target);
                runtime.PushWheelsEvent({.kind = WheelsEvent::Kind::Chase,
                                         .player = e.chase.target,
                                         .vehicle = e.chase.vehicle,
                                         .a = e.chase.flags});
              } else if constexpr (std::is_same_v<E, events::CrimeReported>) {
                log::Info("police: our V's crime seen by the area's owner (kind {}, npc {})",
                          static_cast<int>(e.crime.kind), e.crime.npc);
                runtime.PushStreetEvent(
                    {.kind = StreetEvent::Kind::Crime,
                     .spawn = {.id = e.crime.traffic, .position = e.crime.position},
                     .flags = e.crime.flags,
                     .reason = static_cast<std::int32_t>(e.crime.kind),
                     .amount = e.crime.amount,
                     .npc = e.crime.npc,
                     .attack = e.crime.attackType,
                     .atUs = runtime.DealtHereUs(e.crime.timeUs)});
              } else if constexpr (std::is_same_v<E, events::HostNpcStates>) {
                runtime.PushNpcStates(e.states, endpoint->You());
              } else if constexpr (std::is_same_v<E, events::HostNpcAwareness>) {
                runtime.PushNpcAwareness(e.awareness, endpoint->You());
              } else if constexpr (std::is_same_v<E, events::RemoteStealth>) {
                log::Info("player {}: stealth flags {:#x}, visibility {:.2f}, camo {:#x}",
                          e.stealth.player, e.stealth.flags, e.stealth.visibility, e.stealth.camo);
                runtime.PushRemoteStealth(e.stealth);
              } else if constexpr (std::is_same_v<E, events::NoiseBy>) {
                runtime.PushRemoteNoise(e.noise);
              } else if constexpr (std::is_same_v<E, events::HostNpcAnims>) {
                runtime.PushNpcAnims(e.anims);
              } else if constexpr (std::is_same_v<E, events::HostNpcShot>) {
                runtime.PushNpcShot(e.shot);
              } else if constexpr (std::is_same_v<E, events::HostNpcReaction>) {
                PresenceState::Get().PushReaction(e.reaction);
              } else if constexpr (std::is_same_v<E, events::HostNpcVoice>) {
                PresenceState::Get().PushVoice(e.voice, net::NowUs());
              } else if constexpr (std::is_same_v<E, events::RemotePresence>) {
                PresenceState::Get().PushRemote(e.presence);
              } else if constexpr (std::is_same_v<E, events::RemoteCue>) {
                PresenceState::Get().PushCue(e.cue, net::NowUs());
              } else if constexpr (std::is_same_v<E, events::RemoteHitTaken>) {
                PresenceState::Get().PushHitTaken(e.hit, net::NowUs());
              } else if constexpr (std::is_same_v<E, events::RemoteStatusVisuals>) {
                log::Info("player {}: {} status effect(s) show on its V (revision {})",
                          e.visuals.player, e.visuals.records.size(), e.visuals.revision);
                PresenceState::Get().PushStatusVisuals(e.visuals);
              } else if constexpr (std::is_same_v<E, events::RemoteAppearance>) {
                log::Info("player {}: look of {} keys and {} items (revision {})",
                          e.appearance.player, e.appearance.look.size(), e.appearance.items.size(),
                          e.appearance.revision);
                runtime.PushRemoteAppearance(e.appearance);
              } else if constexpr (std::is_same_v<E, events::PauseChanged>) {
                log::Info("player {} {} (pause menu)", e.pause.player,
                          e.pause.paused ? "paused" : "resumed");
                PublishPaused(*endpoint);
              } else if constexpr (std::is_same_v<E, events::RegroupOffered>) {
                log::Info("player {} offers to join them (offer {}, reason {}, point {:#x}, at "
                          "({:.1f}, {:.1f}, {:.1f}))",
                          e.offer.from, e.offer.offer, static_cast<int>(e.offer.reason),
                          e.offer.point, e.offer.position.x, e.offer.position.y,
                          e.offer.position.z);
                runtime.PushRegroupEvent({.kind = RegroupEvent::Kind::Offer, .offer = e.offer});
              } else if constexpr (std::is_same_v<E, events::RegroupAnswered>) {
                log::Info("player {} {} our offer {}", e.answer.from,
                          e.answer.accepted ? "accepted" : "declined", e.answer.offer);
                runtime.PushRegroupEvent({.kind = RegroupEvent::Kind::Answer, .answer = e.answer});
              } else if constexpr (std::is_same_v<E, events::RemoteVitals>) {
                log::Info("player {}: life {} (flags {:#x})", e.vitals.player,
                          static_cast<int>(e.vitals.life), e.vitals.flags);
              } else if constexpr (std::is_same_v<E, events::ReviveBy>) {
                log::Info("player {} revives our V: step {}", e.revive.player,
                          static_cast<int>(e.revive.step));
                runtime.PushRevive(e.revive);
              } else if constexpr (std::is_same_v<E, events::SessionLost>) {
                log::Info("session lost: no V is up (loss {})", e.over.round);
                runtime.NoteSessionLost();
              } else if constexpr (std::is_same_v<E, events::Listened>) {
                // Another player's conversation we listen in on: the story
                // script's (its bodies come as HostActorPose).
                Story::Get().PushInbound(
                    {.kind = StoryInbound::Kind::Message, .message = e.message});
              } else if constexpr (std::is_same_v<E, events::Story>) {
                // The host's camera is a stream: straight to its track, not
                // through the script's queue.
                if (const auto *camera = std::get_if<proto::SceneCamera>(&e.message))
                  Story::Get().PushCamera(*camera, runtime.HostNowUs());
                else if (const auto *face = std::get_if<proto::RigPose>(&e.message))
                  runtime.PushRigPose(*face);
                else if (const auto *tracks = std::get_if<proto::RigTracks>(&e.message))
                  runtime.PushRigTracks(*tracks);
                else
                  Story::Get().PushInbound(
                      {.kind = StoryInbound::Kind::Message, .message = e.message});
              } else if constexpr (std::is_same_v<E, events::RemoteTimeEffect>) {
                if (runtime.PushRemoteTime(e.effect))
                  log::Info("player {}: time abilities {:#x} (world speed {:.2f})", e.effect.player,
                            e.effect.abilities, e.effect.scale);
              } else if constexpr (std::is_same_v<E, events::RemoteElsewhere>) {
                log::Info("player {}: place {} (flags {:#x}, body at {:.1f} {:.1f} {:.1f})",
                          e.state.player, static_cast<int>(e.state.place), e.state.flags,
                          e.state.anchor.x, e.state.anchor.y, e.state.anchor.z);
                runtime.PushRemoteElsewhere(e.state);
              } else if constexpr (std::is_same_v<E, events::RemoteActivity>) {
                log::Info("player {}: busy {} (flags {:#x}, workspot {:#x} entry {}, device {:#x})",
                          e.state.player, static_cast<int>(e.state.kind), e.state.flags,
                          e.state.workspot, e.state.entry, e.state.device);
                Activities::Get().PushRemote(e.state);
              } else if constexpr (std::is_same_v<E, events::TimeSkipAsked>) {
                log::Info("player {} asks to skip time to {} (request {}, reason {})", e.skip.from,
                          e.skip.toSeconds, e.skip.request, static_cast<int>(e.skip.reason));
                Activities::Get().PushEvent({.kind = SkipEvent::Kind::Asked, .skip = e.skip});
              } else if constexpr (std::is_same_v<E, events::TimeSkipVoted>) {
                log::Info("player {} {} our time skip {}", e.vote.from,
                          e.vote.accepted ? "accepted" : "declined", e.vote.request);
                Activities::Get().PushEvent({.kind = SkipEvent::Kind::Voted, .vote = e.vote});
              } else if constexpr (std::is_same_v<E, events::TimeSkipEnded>) {
                log::Info("time skip {} of player {}: outcome {} (by {}, why {}), {} -> {}",
                          e.result.request, e.result.asker, static_cast<int>(e.result.outcome),
                          e.result.by, e.result.why, e.result.fromSeconds, e.result.toSeconds);
                Activities::Get().PushEvent({.kind = SkipEvent::Kind::Ended, .result = e.result});
              } else if constexpr (std::is_same_v<E, events::WorldItemAppeared>) {
                log::Info("loot: world item {} dropped by player {} ({} stacks, token {})",
                          e.item.id, e.item.dropper, e.item.stacks.size(), e.item.token);
                runtime.PushLoot(e.item);
              } else if constexpr (std::is_same_v<E, events::WorldItemTakenBy>) {
                log::Info("loot: world item {} stack {} taken by player {}", e.taken.id,
                          e.taken.stack, e.taken.taker);
                runtime.PushLoot(e.taken);
              } else if constexpr (std::is_same_v<E, events::LootListed>) {
                log::Debug("loot: thing {}:{:x} holds {} stack(s)",
                           static_cast<int>(e.list.what.kind), e.list.what.id,
                           e.list.stacks.size());
                runtime.PushLoot(e.list);
              } else if constexpr (std::is_same_v<E, events::LootTakenBy>) {
                log::Info("loot: player {} took {:#x} x{} of thing {}:{:x}{}", e.taken.taker,
                          e.taken.item.record, e.taken.item.quantity,
                          static_cast<int>(e.taken.what.kind), e.taken.what.id,
                          e.taken.refused > 0
                              ? std::format(" ({} of a claim refused)", e.taken.refused)
                              : "");
                runtime.PushLoot(e.taken);
              } else if constexpr (std::is_same_v<E, events::LootAsked>) {
                // A body's owner answers; a placed thing, our own game
                // (HearSharedLoot: a list with flags is a question).
                if (!e.body)
                  runtime.PushLoot(
                      proto::LootList{.what = e.what, .flags = proto::kLootInsist, .stacks = {}});
              } else if constexpr (std::is_same_v<E, events::SharedItemFrom>) {
                log::Info("loot: player {} shares item {:#x} x{} ({}, npc {})", e.item.player,
                          e.item.item.record, e.item.item.quantity,
                          e.item.kind == proto::kSharedOnCorpse ? "on a corpse" : "looted",
                          e.item.npc);
                runtime.PushLoot(e.item);
              } else if constexpr (std::is_same_v<E, events::HostDevice>) {
                runtime.PushDevice(e.state);
              } else if constexpr (std::is_same_v<E, events::DeviceAsked>) {
                auto asked = e.state;
                asked.how = proto::kDeviceAsk;
                runtime.PushDevice(asked);
              } else if constexpr (std::is_same_v<E, events::DeviceRequested>) {
                log::Info("devices: player {} operated {:x} ({:#x}): status {}, flags {:#x}, "
                          "value {}",
                          e.use.player, e.use.entity, e.use.cls, static_cast<int>(e.use.status),
                          e.use.flags, e.use.value);
                runtime.PushDevice(e.use);
              } else if constexpr (std::is_same_v<E, events::DeviceHacked>) {
                log::Info("devices: player {}'s hack (kind {}) of {:x} ({:#x}): {:.1f} s left of "
                          "{:.1f}, ours to play",
                          e.hack.player, static_cast<int>(e.hack.kind), e.hack.entity, e.hack.cls,
                          e.left, e.hack.seconds);
                device_hacks::Push(
                    {.hack = e.hack, .hostNowUs = endpoint->HostNowUs(), .heardUs = net::NowUs()});
              } else if constexpr (std::is_same_v<E, events::BreachBy>) {
                log::Info("breach: player {}'s of network {:x} ({:#x}), npc {}: {} daemon(s), "
                          "{} trap(s), flags {:#x}: ours to apply",
                          e.breach.player, e.breach.entity, e.breach.cls, e.breach.npc,
                          e.breach.programs.size(), e.breach.traps.size(), e.breach.flags);
                runtime.PushBreach(e.breach);
              } else if constexpr (std::is_same_v<E, events::BreachAnswered>) {
                log::Info("breach: the host's answer on network {:x}, npc {}: verdict {}, by "
                          "player {}",
                          e.result.entity, e.result.npc, static_cast<int>(e.result.verdict),
                          e.result.by);
                runtime.PushBreach(e.result);
              } else if constexpr (std::is_same_v<E, events::Fractured>) {
                runtime.PushObject(e.fracture);
              } else if constexpr (std::is_same_v<E, events::PropsMoved>) {
                runtime.PushObject(e.states);
              } else if constexpr (std::is_same_v<E, events::PropRested>) {
                runtime.PushObject(e.rest);
              } else if constexpr (std::is_same_v<E, events::PropPushed>) {
                runtime.PushPropPush(e.push);
              } else if constexpr (std::is_same_v<E, events::PropPushRefused>) {
                log::Info("props: player {} cannot give our push on {:x} part {}: {}",
                          e.refused.owner, e.refused.entity, e.refused.part,
                          e.refused.reason == proto::PropRefusal::Broken ? "broken in its world"
                          : e.refused.reason == proto::PropRefusal::Late
                              ? "its world took no word of it in time, ours to say"
                          : e.refused.reason == proto::PropRefusal::Yours
                              ? "our game speaks for it already, ours to say"
                              : "no such body in its world, ours to say");
                runtime.PushObject(e.refused);
              } else if constexpr (std::is_same_v<E, events::DeviceFired>) {
                runtime.PushObject(e.fire);
              } else if constexpr (std::is_same_v<E, events::TurretHeld>) {
                runtime.PushObject(e.hands);
              } else if constexpr (std::is_same_v<E, events::TurretRefused>) {
                log::Info("turrets: our claim on {:x} refused: player {} holds it", e.busy.entity,
                          e.busy.holder);
                runtime.PushObject(e.busy);
              } else if constexpr (std::is_same_v<E, events::DevicesReset>) {
                log::Info("devices: the host sends its record again");
                runtime.PushDevice(proto::DeviceSet{});
              } else if constexpr (std::is_same_v<E, events::Resync>) {
                if (e.player == endpoint->You()) {
                  log::Info("resync: asking the host for {} (our copy differed from its digest)",
                            Domains(e.domains));
                  // The world alone heals silently (a clock, a weather).
                  if (e.domains &
                      (proto::kDomainNpcs | proto::kDomainStory | proto::kDomainPlayers))
                    Notice("resync", "Resyncing with the host...");
                } else {
                  log::Info("resync: player {} asked for {}", e.player, Domains(e.domains));
                }
              } else if constexpr (std::is_same_v<E, events::EpochChanged>) {
                log::Info("epoch: player {}'s world was rebuilt ({}, epoch {})", e.epoch.player,
                          EpochReason(e.epoch.reason), e.epoch.epoch);
              } else if constexpr (std::is_same_v<E, events::RegionsChanged>) {
                std::string who;
                for (const auto player : e.linked)
                  who += (who.empty() ? "" : ", ") + std::to_string(player);
                log::Info("regions: linked with {} (leader: player {})",
                          who.empty() ? std::string("nobody: our world is our own")
                                      : "player " + who,
                          e.leader);
                shared = true;
                Regions::Get().SetLinked(e.linked);
                Regions::Get().Push({.kind = RegionEvent::Kind::Linked});
              } else if constexpr (std::is_same_v<E, events::NpcGive>) {
                Regions::Get().Push(
                    {.kind = RegionEvent::Kind::Give, .npc = e.npc, .player = e.to});
              } else if constexpr (std::is_same_v<E, events::NpcTake>) {
                log::Info("regions: npc {} is ours to run, from player {} ({})", e.state.npc,
                          e.state.from,
                          e.state.flags & proto::kHandoverInherited ? "inherited" : "handed over");
                shared = true;
                // Its track ends here: our game moves it from now on.
                runtime.ForgetRemote(kNpcPuppetBase + e.state.npc);
                Regions::Get().Push({.kind = RegionEvent::Kind::Take,
                                     .npc = e.state.npc,
                                     .player = e.state.from,
                                     .state = e.state});
              } else if constexpr (std::is_same_v<E, events::NpcOwnerChanged>) {
                log::Info("regions: npc {} is now run by player {} (was {})", e.npc, e.owner,
                          e.was);
                shared = true;
                Regions::Get().Push({.kind = RegionEvent::Kind::Owner,
                                     .npc = e.npc,
                                     .player = e.owner,
                                     .was = e.was});
              } else if constexpr (std::is_same_v<E, events::MarkFrom>) {
                log::Info("comms: player {} pinged (mark {}, kind {}, target {}:{:#x}, at ({:.1f}, "
                          "{:.1f}, {:.1f}))",
                          e.mark.from, e.mark.id, static_cast<int>(e.mark.kind),
                          static_cast<int>(e.mark.target.kind), e.mark.target.id, e.mark.position.x,
                          e.mark.position.y, e.mark.position.z);
                Comms::Get().PushInbound({.kind = CommsInbound::Kind::Message, .message = e.mark});
              } else if constexpr (std::is_same_v<E, events::TagFrom>) {
                log::Info("comms: player {} {} {} target(s) ({})", e.tag.from,
                          e.tag.on ? "tagged" : "untagged", e.tag.targets.size(),
                          e.tag.reason == proto::TagReason::Reveal ? "reveal" : "scan");
                Comms::Get().PushInbound({.kind = CommsInbound::Kind::Message, .message = e.tag});
              } else if constexpr (std::is_same_v<E, events::RemoteLink>) {
                log::Info("comms: player {}'s link: mode {}, {} listed", e.link.player,
                          static_cast<int>(e.link.mode), e.link.players.size());
                Comms::Get().PushInbound({.kind = CommsInbound::Kind::Message, .message = e.link});
              } else if constexpr (std::is_same_v<E, events::RemoteWaypoint>) {
                log::Info("comms: player {}'s waypoint: kind {} at ({:.1f}, {:.1f}, {:.1f})",
                          e.waypoint.player, static_cast<int>(e.waypoint.kind),
                          e.waypoint.position.x, e.waypoint.position.y, e.waypoint.position.z);
                Comms::Get().PushInbound(
                    {.kind = CommsInbound::Kind::Message, .message = e.waypoint});
              } else if constexpr (std::is_same_v<E, events::RemoteOptics>) {
                // A partner's view, through whose optics we look: a line as
                // its stream begins and one as it ends (OpticsEnded), with its
                // count, never one a view.
                if (Optics::Get().Push(e.view, runtime.HostNowUs()))
                  log::Info("optics: player {}'s views begin (play {}, seq {})", e.view.player,
                            e.view.camera.play, e.view.camera.seq);
              } else if constexpr (std::is_same_v<E, events::LinkDeclined>) {
                log::Info("comms: player {} did not take our link request (reason {})",
                          e.decline.from, e.decline.reason);
                Comms::Get().PushInbound(
                    {.kind = CommsInbound::Kind::Message, .message = e.decline});
              } else if constexpr (std::is_same_v<E, events::Ended>) {
                Regions::Get().Reset();
                for (const auto &ended : Optics::Get().Clear())
                  OpticsEnded(ended, "the session ended");
                Story::Get().PushInbound({.kind = StoryInbound::Kind::Ended});
                Comms::Get().PushInbound({.kind = CommsInbound::Kind::Ended});
                log::Info("session ended: {}", e.reason);
                // Our line, or the host's game, gone without a word: waited
                // for (before the scripts hear the end).
                if (wasIn && !endpoint->IsHost()) {
                  const auto host = endpoint->Players().find(endpoint->HostPlayer());
                  if (runtime.WaitForHost(e.reason, host != endpoint->Players().end()
                                                        ? host->second.name
                                                        : std::string()))
                    log::Info("session: waiting for the host, {:.0f} s at most, trying again",
                              runtime.WaitingLeft());
                }
                runtime.SetYou(0);
                runtime.SetRemotePaused({});
                runtime.SetOthersLives({});
                // Nobody of this session is anywhere for us any more.
                runtime.ClearRemoteElsewhere();
                Activities::Get().EndSession();
                // The session's vendors, lends and rules (an NPC id or a
                // player number the next one reuses is someone else's).
                Combat::Get().EndSession();
                // Our seat and ride are said again to the next session
                // only when they name nobody of this one.
                if (lastSeat && !consistency::CarriesOver(*lastSeat))
                  lastSeat.reset();
                if (lastTransit && !consistency::CarriesOver(*lastTransit))
                  lastTransit.reset();
                // The next session's players start afresh (a restarted host
                // counts its states from the start again).
                for (const auto &[id, info] : endpoint->Players())
                  if (id != endpoint->You())
                    runtime.ForgetRemote(id);
                runtime.PushEvent({ScriptEvent::Kind::SessionEnded, 0, e.reason, {}});
                // Refused for our version or for Phantom Liberty: said on
                // screen (the session's end is only said to a player who
                // was in it).
                if (compat::IsFinalRefusal(e.reason)) {
                  const std::string_view words = e.reason;
                  const auto text =
                      "Could not join: " +
                      std::string(words.substr(words.starts_with("refused: ") ? 9 : 0));
                  refusal = text;
                  summary.notes.push_back(text);
                  Notice("version", text);
                }
                endReason = e.reason;
                runtime.ForgetClock();
                runtime.ResetSession();
                ended = true;
              }
            },
            event);
      }
      stall::NetBeat(stall::kTake);
      const Perf::Scope pass(Work::NetPass);
      if (street && !ended)
        ShareStreet(runtime, *endpoint);
      summary.peakPlayers = std::max(summary.peakPlayers, endpoint->Players().size());
      // Who gives no sign (the party entry's "Waiting for signal...").
      // (Host: the other guests hear it from us, SilentWatch::Pass.)
      if (const auto news = ended ? silentWatch.End() : silentWatch.Pass(*endpoint, net::NowUs());
          news.Any()) {
        for (const auto player : news.silent)
          log::Info("player {} silent: nothing from its connection for 3 s", player);
        for (const auto player : news.heard)
          log::Info("player {} no longer silent", player);
        runtime.SetRemoteSilent(silentWatch.Said());
      }
      // Events dropped because a queue was full (the game was not taking
      // them: a stall, a loading screen): a fallback of the catalogue, never
      // a log line alone; a guest whose game missed the session's word on
      // its NPCs, the world or the players asks the host for it again.
      {
        const auto combat = Combat::Get().TakeOverflows();
        std::uint32_t lost = combat.dropped;
        std::string which = combat.which;
        for (const auto &more : {runtime.TakeOverflows(), Regions::Get().TakeOverflows(),
                                 Activities::Get().TakeOverflows()}) {
          lost += more.dropped;
          if (!more.which.empty())
            which += (which.empty() ? "" : ", ") + more.which;
        }
        if (lost)
          Degradations::Get().Fallback(
              "events dropped",
              std::format(
                  "{} event(s) dropped, a queue was full (the game was not taking them): {}", lost,
                  which));
        // Once in 10 s at most: while the game is still not taking them,
        // what the host sends again would only be dropped again. An overflow
        // inside those 10 s (the last ask's answer dropped too, the game
        // still stalled) keeps the ask owed until they are over: taken and
        // forgotten, the game missed that answer for good.
        overflowResyncOwed = overflowResyncOwed || combat.inbound;
        if (ended || endpoint->IsHost()) {
          overflowResyncOwed = false;
        } else if (overflowResyncOwed && endpoint->IsJoined() &&
                   net::NowUs() - overflowResyncUs >= 10'000'000) {
          overflowResyncOwed = false;
          overflowResyncUs = net::NowUs();
          endpoint->AskResync(proto::kDomainNpcs | proto::kDomainWorld | proto::kDomainPlayers);
        }
      }
      // Our world was rebuilt (a fast travel, Consistency.reds).
      if (const auto reason = runtime.TakeEpochRequest(); reason && !ended) {
        endpoint->BumpEpoch(*reason);
        log::Info("epoch: our world was rebuilt ({}), epoch {}", EpochReason(*reason),
                  endpoint->WorldEpoch());
      }

      if (auto status = endpoint->Relay()) {
        status->codeSecondsLeft = 0; // not a change worth a line
        if (hostKey && status->hostBound != net::HostPresence::Unknown)
          if (const auto secret = endpoint->RelaySessionSecret();
              secret && !sessionNote.Keep(*secret, net::NowUs()))
            Degradations::Get().Fallback("game key", "its session could not be noted beside it");
        if (status != relayShown) {
          if (!status->code.empty() && (!relayShown || relayShown->code != status->code))
            log::Info("join code {} (relay {}:{}, replica {})", net::DisplayJoinCode(status->code),
                      config.relay, config.relayPort, status->at);
          if (!status->error.empty() && (!relayShown || relayShown->error != status->error))
            log::Warn("relay: {}", status->error);
          else if (status->state == net::RelayStatus::State::Ready &&
                   (!relayShown || relayShown->state != status->state))
            log::Info("relay: registered");
          if (status->direct != (relayShown ? relayShown->direct : 0))
            log::Info("relay: {} direct path(s) up", status->direct);
          if (status->nat != (relayShown ? relayShown->nat : net::NatMapping::Unknown))
            log::Info("relay: connection check: public {}{}, {}", status->publicAddress,
                      status->portKept ? " (our own port)" : "",
                      status->nat == net::NatMapping::Stable ? "direct connections likely"
                                                             : "relay only (symmetric NAT)");
          runtime.SetRelay(status->code.empty() ? "" : net::DisplayJoinCode(status->code),
                           StatusText(*status));
          runtime.SetRelayDetails({.kept = status->codeKept,
                                   .check = std::string(net::DirectOutlook(*status)),
                                   .direct = static_cast<std::int32_t>(status->direct),
                                   .listed = static_cast<std::int32_t>(status->listed)});
          if (status->listed != (relayShown ? relayShown->listed : net::ListedState::Off) &&
              status->listed != net::ListedState::Pending)
            log::Info("relay: lobby list: {}", status->listed == net::ListedState::Listed
                                                   ? "our session is listed"
                                               : status->listed == net::ListedState::Refused
                                                   ? "the relay refused our listing"
                                                   : "our session is not listed");
          relayShown = status;
        }
      }
      // The settings page's `direct`, and the co-op menu's New join code.
      if (const bool direct = runtime.directOn; direct != directApplied) {
        endpoint->SetDirect(direct);
        directApplied = direct;
      }
      if (const auto asked = runtime.newCodeRequests.load(); asked != newCodesAsked) {
        newCodesAsked = asked;
        endpoint->NewRelayCode();
      }
      // A public session (lobby = public, the co-op menu's switch) listed
      // with its players, said again as they come and go; private: taken off.
      {
        std::optional<net::RelayListing> listing;
        if (runtime.lobbyPublic && endpoint->IsHost())
          listing = lobby::ListingOf(config.name, endpoint->Players().size(), tandem::kMaxPlayers,
                                     {.protocol = proto::kProtocolVersion,
                                      .game = lobby::GameOf(compat::kGamePatch),
                                      .release = lobby::ReleaseOf(compat::Release())},
                                     runtime.Expansion() == compat::Expansion::Enabled);
        if (listing != listingSaid) {
          endpoint->SetRelayListing(listing);
          if (listing.has_value() != listingSaid.has_value())
            log::Info("relay: our session {} the lobby list", listing ? "goes on" : "leaves");
          listingSaid = std::move(listing);
        }
      }

      // The session's clock for the game's stamps, before anything it
      // queued is taken: none until it is known (tandem/host_clock.hpp).
      runtime.FollowClock(endpoint->IsJoined() && !ended,
                          static_cast<std::int64_t>(endpoint->HostNowUs()) -
                              static_cast<std::int64_t>(net::NowUs()));
      if (const bool unsure = endpoint->ClockUnsure() && !ended; unsure != clockUnsure) {
        clockUnsure = unsure;
        if (unsure)
          Degradations::Get().Start("host clock",
                                    "the host's welcome came late and no ping was answered in 3 s");
        else
          Degradations::Get().End("host clock");
      }
      if (auto request = runtime.TakeRecordingRequest())
        Record(*request, *endpoint);
      // Our V's state (the script tick) and pose (the animation job) come a
      // few ms apart: the first waits up to kCoalesceUs for the other, so
      // both go in one datagram (netcode.md: 32 bytes of headers saved 30
      // times a second). Without a pose stream the state goes at once.
      if (auto local = runtime.TakeLocal()) {
        Story::Get().FilterLocal(*local); // a private scene: held where it began
        if (!pendingLocal)
          pendingSinceUs = net::NowUs();
        pendingLocal = local;
      }
      // A private scene, or a game standing still (photo mode, a menu that
      // stops it): no poses, so the others' puppet idles on its own graph.
      if (auto pose = runtime.TakeLocalPose();
          pose && !Story::Get().Private() && !Activities::Get().LocalFrozen()) {
        if (!pendingPose && !pendingLocal)
          pendingSinceUs = net::NowUs();
        pendingPose = pose;
        lastPoseUs = net::NowUs();
      }
      // (A guest's first state, said as the session began, waits for the
      // Welcome: the endpoint drops one sent before it, and its game says
      // nothing more behind the loading screen.)
      if ((pendingLocal || pendingPose) && endpoint->IsJoined()) {
        const auto nowUs = net::NowUs();
        const bool poseLive = lastPoseUs && nowUs - lastPoseUs < 200'000;
        if ((pendingLocal && pendingPose) || (pendingLocal && !poseLive) ||
            nowUs - pendingSinceUs >= kCoalesceUs) {
          if (pendingLocal)
            endpoint->SendLocalState(*std::exchange(pendingLocal, std::nullopt));
          if (pendingPose)
            endpoint->SendLocalPose(*std::exchange(pendingPose, std::nullopt));
        }
      }
      for (const auto &pose : runtime.TakeActorPoses())
        if (!Story::Get().Private())
          endpoint->SendActorPose(pose);
      for (const auto &sample : runtime.TakeRigPoses())
        if (!Story::Get().Private() && sample.reference) {
          endpoint->SendRigPose(sample.npc, sample.part, sample.hash, *sample.reference,
                                sample.pose);
          if (sample.trackReference && !sample.tracks.empty())
            endpoint->SendRigTracks(sample.npc, sample.part, sample.trackHash,
                                    *sample.trackReference, sample.tracks);
        }
      if (const auto camera = Story::Get().TakeCamera(); camera && !Story::Get().Private())
        endpoint->SendSceneCamera(*camera);
      // Our eyes, for those looking through them (never a private scene's).
      if (const auto view = Optics::Get().Take(); view && !Story::Get().Private())
        endpoint->SendOpticsView(*view);
      for (const auto &ended : Optics::Get().Quiet(runtime.HostNowUs()))
        OpticsEnded(ended, "none since");
      if (auto appearance = runtime.TakeLocalAppearance()) {
        lastAppearance = *appearance;
        endpoint->SetLocalAppearance(std::move(*appearance));
      }
      if (auto held = runtime.TakeLocalHeld()) {
        lastHeld = *held;
        endpoint->SetLocalHeld(*held);
      }
      for (const auto &shot : runtime.TakeLocalShots())
        endpoint->SendLocalShot(shot);
      if (auto seat = runtime.TakeLocalSeat()) {
        lastSeat = *seat;
        endpoint->SetLocalSeat(*seat);
        frozen.Out(); // until a state of the car we drive now
      }
      if (auto vehicle = runtime.TakeLocalVehicle()) {
        endpoint->SendLocalVehicle(*vehicle);
        frozen.Said(*vehicle);
      } else if (const auto nowUs = net::NowUs(); runtime.LoadingShown(nowUs)) {
        frozen.Out(); // no freeze: another world comes, its own states after it
      } else if (frozen.Due(nowUs, runtime.LastGameFrameUs())) {
        endpoint->RepeatLocalVehicle();
      }
      if (auto transit = runtime.TakeLocalTransit()) {
        lastTransit = *transit;
        endpoint->SetLocalTransit(*transit);
        log::Info("our ride {} (flags {:#x}, station {} next {})", static_cast<int>(transit->kind),
                  transit->flags, transit->at, transit->next);
      }
      // Each one said (a repeat is for a passenger getting in); before the
      // session's clock is known, the last once it is.
      const auto sayRadio = [&](proto::VehicleRadio radio) {
        radio.trackStartUs = runtime.HostOf(radio.trackStartUs);
        endpoint->SetLocalVehicleRadio(radio);
        radioSaid = true;
      };
      for (const auto &radio : runtime.TakeLocalRadios()) {
        lastRadio = radio;
        radioSaid = false;
        if (endpoint->IsJoined())
          sayRadio(radio);
      }
      if (lastRadio && !radioSaid && endpoint->IsJoined())
        sayRadio(*lastRadio);
      if (auto paused = runtime.TakeLocalPaused()) {
        lastPaused = *paused;
        endpoint->SetLocalPaused(*paused);
        log::Info("our pause menu {}", *paused ? "opened: pausing everyone" : "closed");
      }
      if (auto time = runtime.TakeLocalTime()) {
        if (!lastTime || lastTime->abilities != time->abilities || lastTime->scale != time->scale)
          log::Info("our time abilities {:#x} (world speed {:.2f})", time->abilities, time->scale);
        lastTime = *time;
        endpoint->SetLocalTimeEffect(*time);
      }
      if (auto away = runtime.TakeLocalElsewhere()) {
        lastElsewhere = *away;
        endpoint->SetLocalElsewhere(*away);
        log::Info("our place {} (flags {:#x})", static_cast<int>(away->place), away->flags);
      }
      if (auto busy = Activities::Get().TakeLocal()) {
        lastActivity = *busy;
        endpoint->SetLocalActivity(*busy);
        log::Info("our V busy {} (flags {:#x}, workspot {:#x})", static_cast<int>(busy->kind),
                  busy->flags, busy->workspot);
      }
      for (const auto &message : Activities::Get().TakeOutbound())
        std::visit(
            [&](const auto &m) {
              using M = std::decay_t<decltype(m)>;
              if constexpr (std::is_same_v<M, SkipAsk>) {
                const auto request = endpoint->AskTimeSkip(m.reason, m.fromSeconds, m.toSeconds);
                log::Info("asked to skip time {} -> {} (request {}, reason {})", m.fromSeconds,
                          m.toSeconds, request, static_cast<int>(m.reason));
              } else if constexpr (std::is_same_v<M, SkipAnswer>) {
                endpoint->AnswerTimeSkip(m.asker, m.request, m.accepted, m.why);
              } else {
                endpoint->WithdrawTimeSkip();
              }
            },
            message);
      if (auto world = runtime.TakeWorld())
        endpoint->SetWorld(*world);
      for (const auto &message : runtime.TakeNpcOutbox()) {
        // (The record's owners follow at the next pass: `announced`.)
        if (std::holds_alternative<proto::NpcSpawn>(message) ||
            std::holds_alternative<proto::NpcGone>(message))
          announced = true;
        if (const auto *spawn = std::get_if<proto::NpcSpawn>(&message))
          endpoint->SendNpcSpawn(*spawn);
        else if (const auto *gone = std::get_if<proto::NpcGone>(&message))
          endpoint->SendNpcGone(*gone);
        else if (const auto *health = std::get_if<proto::NpcHealth>(&message))
          endpoint->SendNpcHealth(*health);
        else if (const auto *hit = std::get_if<proto::NpcHit>(&message))
          endpoint->SendNpcHit(*hit);
        else if (const auto *effect = std::get_if<proto::NpcEffect>(&message))
          endpoint->SendNpcEffect(*effect);
        else if (const auto *seat = std::get_if<proto::NpcSeat>(&message))
          endpoint->SendNpcSeat(*seat);
        else if (const auto *action = std::get_if<proto::NpcAction>(&message))
          endpoint->SendNpcAction(*action);
        else if (const auto *hold = std::get_if<proto::NpcHold>(&message))
          endpoint->SendNpcHold(*hold);
        else if (const auto *cue = std::get_if<proto::NpcCue>(&message))
          endpoint->SendNpcCue(*cue);
        else if (const auto *anims = std::get_if<proto::NpcAnims>(&message))
          endpoint->SendNpcAnims(*anims);
        else if (const auto *shot = std::get_if<proto::NpcShot>(&message))
          endpoint->SendNpcShot(*shot);
        else if (const auto *reaction = std::get_if<proto::NpcReaction>(&message))
          endpoint->SendNpcReaction(*reaction);
        else if (const auto *voice = std::get_if<proto::NpcVoice>(&message))
          endpoint->SendNpcVoice(*voice);
        else if (const auto *hit = std::get_if<proto::PlayerHit>(&message);
                 hit && !endpoint->SendPlayerHit(*hit))
          log::Info("hit on player {} dropped: not in the session, not our NPC's, or its game "
                    "does not show it",
                    hit->player);
        else if (const auto *shot = std::get_if<proto::NpcShotAt>(&message);
                 shot && !endpoint->SendNpcShotAt(*shot))
          log::Info("shot at player {} dropped: not in the session, not our NPC's, or its game "
                    "does not show it",
                    shot->player);
        else if (const auto *report = std::get_if<proto::ShotHit>(&message))
          endpoint->SendShotHit(*report);
      }
      for (const auto &message : runtime.TakeHackOutbox()) {
        if (const auto *hack = std::get_if<proto::NpcHack>(&message))
          endpoint->SendNpcHack(*hack);
        else if (const auto *state = std::get_if<proto::NpcHackState>(&message))
          endpoint->SendNpcHackState(*state);
        else if (const auto *status = std::get_if<proto::NpcStatus>(&message))
          endpoint->SendNpcStatus(*status);
        else if (const auto *player = std::get_if<proto::PlayerHack>(&message))
          endpoint->SendPlayerHack(*player);
        else if (const auto *car = std::get_if<proto::VehicleHack>(&message))
          endpoint->SendVehicleHack(*car);
        else if (const auto *street = std::get_if<proto::TrafficHack>(&message))
          endpoint->SendTrafficHack(*street);
      }
      for (const auto &[player, reply] : runtime.TakeNpcReplies())
        endpoint->SendNpcActionReply(player, reply);
      // Our answers on hand-overs, after what our game said of its NPCs (a
      // pin follows its spawn).
      for (auto &answer : Regions::Get().TakeAnswers()) {
        shared = true;
        if (auto *state = std::get_if<proto::NpcHandoverState>(&answer)) {
          log::Info("regions: npc {} handed over to player {}", state->npc, state->to);
          endpoint->GiveNpc(std::move(*state));
        } else if (const auto *refuse = std::get_if<RegionRefuse>(&answer)) {
          endpoint->RefuseNpc(refuse->npc);
        } else if (const auto *adopt = std::get_if<RegionAdopt>(&answer)) {
          if (!adopt->accepted)
            log::Warn("regions: npc {} could not be taken over, it goes", adopt->npc);
          endpoint->AdoptNpc(adopt->npc, adopt->accepted);
        } else if (const auto *pin = std::get_if<RegionPin>(&answer)) {
          endpoint->PinNpc(pin->npc);
        } else if (const auto *hold = std::get_if<RegionHeld>(&answer)) {
          log::Info("regions: our region is {}",
                    hold->held ? "held (a quest of our own runs here)" : "no longer held");
          endpoint->SetRegionHold(hold->held);
        }
      }
      if (shared && !ended) {
        // What our game shows as proxies (the NPCs of the owners linked with
        // us), and who runs every NPC of the session's record, ours too.
        runtime.SetShared(endpoint->ProxiedNpcs(), endpoint->Players());
        std::map<proto::NpcId, proto::PlayerId> owners;
        for (const auto &[npc, spawn] : endpoint->SharedNpcs())
          owners[npc] = endpoint->NpcOwner(npc);
        Regions::Get().SetOwners(std::move(owners));
        Regions::Get().SetLinked(endpoint->Linked());
        Regions::Get().SetGroup(endpoint->RegionLeader(), endpoint->RegionHolders());
      }
      // Who runs each area changes with where the Vs stand (UpdateAreas, each
      // arbitration), not only with what sets `shared`: read at the links'
      // change, before the next arbitration, a guest kept its own area while
      // it stood 2 m from the host's V, and ran its own traffic lights
      // (pair-traffic-lights, b32).
      if (!ended && endpoint->AreaOwners() != areasSaid) {
        areasSaid = endpoint->AreaOwners();
        Regions::Get().SetAreas(areasSaid);
      }
      // Where the other Vs stand, every pass: the quest freeze judges whose
      // world leads where our V stands as a side character's conversation
      // starts (Regions::ConversationLeadNow), right after a teleport too.
      if (!ended) {
        std::optional<proto::Vec3> hostAt;
        std::vector<proto::Vec3> othersAt;
        for (const auto &[player, place] : endpoint->Places()) {
          if (player == endpoint->You() || !place.known)
            continue;
          othersAt.push_back(place.position);
          if (player == endpoint->HostPlayer())
            hostAt = place.position;
        }
        Regions::Get().SetPlaces(endpoint->You(), hostAt, std::move(othersAt));
      }
      for (auto &npcs : runtime.TakeNpcStates())
        endpoint->SendNpcStates(std::move(npcs.states), npcs.partial);
      // The street: what its owner says of its vehicles, then where they are.
      bool streetSaid = false;
      for (const auto &message : runtime.TakeStreetOutbox()) {
        if (const auto *spawn = std::get_if<proto::TrafficSpawn>(&message)) {
          endpoint->SendTrafficSpawn(*spawn, runtime.TakeRacerSpawn(spawn->id));
          streetSaid = true;
        } else if (const auto *gone = std::get_if<proto::TrafficGone>(&message)) {
          endpoint->SendTrafficGone(*gone);
          runtime.ForgetTraffic(gone->id);
          streetSaid = true;
        } else if (const auto *status = std::get_if<proto::TrafficStatus>(&message)) {
          endpoint->SendTrafficStatus(*status);
          streetSaid = true;
        } else if (const auto *hit = std::get_if<proto::TrafficHit>(&message)) {
          endpoint->SendTrafficHit(*hit);
        } else if (const auto *claim = std::get_if<proto::TrafficClaim>(&message)) {
          endpoint->ClaimTraffic(claim->id, claim->seat);
          streetSaid = true;
        } else if (const auto *given = std::get_if<proto::TrafficHandoverState>(&message)) {
          log::Info("street: vehicle {:#x} given to player {}", given->id, given->to);
          endpoint->GiveTraffic(*given);
          streetSaid = true;
        } else if (const auto *done = std::get_if<proto::TrafficHandoverDone>(&message)) {
          endpoint->AnswerTraffic(done->id, done->accepted);
          streetSaid = true;
        } else if (const auto *crime = std::get_if<proto::Crime>(&message);
                   crime && !endpoint->SendCrime(*crime)) {
          log::Info("crime of player {} dropped: not in the session", crime->player);
        }
      }
      if (streetSaid)
        ShareStreet(runtime, *endpoint);
      for (auto &cars : runtime.TakeTrafficStates())
        endpoint->SendTrafficStates(std::move(cars));
      // Vehicle combat: what our game says of its vehicles and our V in them.
      for (auto &message : runtime.TakeWheelsOutbox())
        std::visit(
            [&](auto &m) {
              using M = std::decay_t<decltype(m)>;
              if constexpr (std::is_same_v<M, proto::VehicleDamage>)
                endpoint->SetVehicleDamage(m);
              else if constexpr (std::is_same_v<M, proto::VehicleHit>)
                endpoint->SendVehicleHit(m);
              else if constexpr (std::is_same_v<M, proto::VehicleExit>)
                endpoint->SendVehicleExit(m);
              else if constexpr (std::is_same_v<M, proto::VehicleCombat>)
                endpoint->SetLocalVehicleCombat(m);
              else if constexpr (std::is_same_v<M, proto::MountedFire>)
                endpoint->SendMountedFire(m);
              else if constexpr (std::is_same_v<M, proto::GunnerRequest>)
                endpoint->AskGunner(m.vehicle, m.seat, m.leave);
              else if constexpr (std::is_same_v<M, proto::Gunner>)
                endpoint->FreeGunner(m.vehicle); // our game could not seat them
              else if constexpr (std::is_same_v<M, proto::GunnerAim>)
                endpoint->SendGunnerAim(m);
              else if constexpr (std::is_same_v<M, proto::VehicleBump>)
                endpoint->SendVehicleBump(m);
              else if constexpr (std::is_same_v<M, proto::NpcRam>)
                endpoint->SendNpcRam(m);
              else if constexpr (std::is_same_v<M, proto::Chase>)
                endpoint->SendChase(m);
            },
            message);
      if (auto heat = runtime.TakeLocalHeat()) {
        lastHeat = heat;
        if (heat->stage == 0)
          lastHeat.reset();
        endpoint->SetLocalHeat(*heat);
        log::Info("our wanted level {} (state {})", heat->stage, static_cast<int>(heat->state));
      }
      if (auto awareness = runtime.TakeNpcAwareness())
        endpoint->SendNpcAwareness(std::move(*awareness));
      if (auto stealth = runtime.TakeLocalStealth()) {
        lastStealth = *stealth;
        endpoint->SetLocalStealth(*stealth);
      }
      for (const auto &noise : runtime.TakeLocalNoises())
        endpoint->SendNoise(noise);
      for (auto &[message, to] : Story::Get().TakeOutbound()) {
        // Listen in (scene-replay.md §14): our conversation, not the story's.
        if (std::holds_alternative<proto::ListenScene>(message) ||
            std::holds_alternative<proto::ListenLine>(message))
          endpoint->SendListen(std::move(message));
        else
          endpoint->SendStory(std::move(message), to);
      }
      for (auto &message : Comms::Get().TakeOutbound()) {
        if (auto *mark = std::get_if<proto::Mark>(&message))
          endpoint->SendMark(*mark);
        else if (auto *tag = std::get_if<proto::Tag>(&message))
          endpoint->SendTag(std::move(*tag));
        else if (auto *link = std::get_if<proto::Link>(&message))
          endpoint->SetLocalLink(std::move(*link));
        else if (const auto *waypoint = std::get_if<proto::Waypoint>(&message))
          endpoint->SetLocalWaypoint(*waypoint);
        else if (const auto *decline = std::get_if<proto::LinkDecline>(&message))
          endpoint->SendLinkDecline(*decline);
      }
      // Other mods: what our game shows of others' records, names asked for.
      for (const auto &told : ModRecords::Get().TakeTold())
        endpoint->SendSubstitutes(told);
      for (const auto player : ModRecords::Get().TakeNameAsks())
        endpoint->AskModNames(player);
      for (auto &message : runtime.TakeRegroupOutbox()) {
        if (auto *offer = std::get_if<proto::Regroup>(&message))
          endpoint->SendRegroup(std::move(*offer));
        else if (const auto *answer = std::get_if<proto::RegroupAnswer>(&message))
          endpoint->SendRegroupAnswer(*answer);
      }
      for (auto &message : runtime.TakeDeviceOutbox()) {
        if (const auto *state = std::get_if<proto::DeviceState>(&message)) {
          if (state->how == proto::kDeviceAsk)
            endpoint->AskDevice(*state);
          else
            endpoint->ReportDevice(*state);
        } else if (const auto *use = std::get_if<proto::DeviceUse>(&message)) {
          endpoint->UseDevice(*use);
        } else if (const auto *hack = std::get_if<proto::DeviceHack>(&message)) {
          endpoint->SendDeviceHack(*hack);
        }
      }
      for (const auto &message : runtime.TakeObjectOutbox()) {
        if (const auto *fracture = std::get_if<proto::Fracture>(&message))
          endpoint->SendFracture(*fracture);
        else if (const auto *fire = std::get_if<proto::DeviceFire>(&message))
          endpoint->SendDeviceFire(*fire);
        else if (const auto *hands = std::get_if<proto::TurretHands>(&message))
          endpoint->SendTurretHands(*hands);
        else if (const auto *states = std::get_if<proto::PropStates>(&message))
          endpoint->SendPropStates(*states);
        else if (const auto *rest = std::get_if<proto::PropRest>(&message))
          endpoint->SendPropRest(*rest);
        else if (const auto *push = std::get_if<proto::PropPush>(&message))
          endpoint->SendPropPush(*push);
        else if (const auto *refused = std::get_if<proto::PropRefused>(&message))
          endpoint->SendPropRefused(*refused);
      }
      // Another V's pushes our script took no word of in time (our world
      // stands still: a menu, our V's death screen, a loading screen):
      // answered, theirs to say, never left to wait (props::PushUnheard).
      for (const auto &push : runtime.TakeUnheardPushes(net::NowUs())) {
        log::Info("props: player {}'s push on {:x} part {}: our world took no word of it in "
                  "{} ms: answered, theirs to say",
                  push.player, push.entity, push.part, props::kPushUnheardUs / 1000);
        endpoint->SendPropRefused({.player = push.player,
                                   .entity = push.entity,
                                   .part = push.part,
                                   .reason = proto::PropRefusal::Late});
      }
      // Past the session's full record the oldest rests are forgotten: a
      // player who comes later sees such a prop where its sector puts it
      // (props.md), a lesser path, told.
      if (const auto refused = endpoint->Props().Refused(); refused > propsUnrecorded) {
        propsUnrecorded = refused;
        Degradations::Get().Fallback(
            "prop not recorded",
            std::format("the session's record of moved props is full ({} kept): the {} oldest "
                        "forgotten",
                        endpoint->Props().Size(), refused));
      }
      if (const auto forgotten = endpoint->Fractures().Forgotten(); forgotten > piecesForgotten) {
        piecesForgotten = forgotten;
        Degradations::Get().Fallback(
            "prop not recorded",
            std::format("the session's record of broken pieces is full ({} kept): the {} oldest "
                        "forgotten",
                        endpoint->Fractures().Size(), forgotten));
      }
      // A guest's breaks past the host's rate, not relayed: the other games
      // keep those pieces whole. More pieces of a known break that a guest
      // our V is not linked with told: not for our world (devices.md, "Who
      // hears"), a debug line.
      if (const auto dropped = endpoint->FracturesDropped(); dropped != breaksDropped) {
        if (dropped > breaksDropped)
          Degradations::Get().Fallback(
              "break not relayed",
              std::format("{} break(s) a guest told past {} a second not relayed: those pieces "
                          "stay whole in the other games",
                          dropped - breaksDropped, devices::kHostFracturesPerSecond));
        breaksDropped = dropped;
      }
      if (const auto unshown = endpoint->FracturesUnshown(); unshown != breaksUnshown) {
        if (unshown > breaksUnshown)
          log::Debug("glass: {} more piece(s) of known breaks, told by a guest our V is not "
                     "linked with: not for our world",
                     unshown - breaksUnshown);
        breaksUnshown = unshown;
      }
      // A device word past the plugin's queues (the game takes a page a
      // tick, devices::kDevicePage): lost, so told.
      // A guest asks the host's record again (DeviceSet: its endpoint's
      // record, which had the words, is replaced, so the game hears them
      // anew): its digest matched the host's and nothing else would have
      // put the copies right until each device came into its world again.
      // At most every 10 s, owed until then.
      if (const auto dropped = runtime.TakeDevicesDropped(); dropped > 0) {
        devicesResyncOwed = devicesResyncOwed || !endpoint->IsHost();
        Degradations::Get().Fallback(
            "device not matched",
            std::format("{} device word(s) did not fit the plugin's queues: {}", dropped,
                        endpoint->IsHost() ? "those devices stay as our game has them"
                                           : "the host's device record asked again"));
      }
      if (devicesResyncOwed && endpoint->IsJoined() && !endpoint->IsHost() &&
          net::NowUs() - devicesResyncUs >= 10'000'000) {
        devicesResyncOwed = false;
        devicesResyncUs = net::NowUs();
        endpoint->AskResync(proto::kDomainDevices);
      }
      if (const auto refused = endpoint->Devices().Refused(); refused > devicesUnrecorded) {
        devicesUnrecorded = refused;
        Degradations::Get().Fallback(
            "device not recorded",
            std::format("the session's record of devices is full ({} kept): {} new ones not kept",
                        endpoint->Devices().Size(), refused));
      }
      if (const auto refused = endpoint->WorldItemsRefused(); refused > bagsUnrecorded) {
        bagsUnrecorded = refused;
        Degradations::Get().Fallback(
            "loot not shared",
            std::format("the session's record of dropped bags is full: {} bag(s) left in their "
                        "dropper's world alone",
                        refused));
      }
      runtime.SetFractureRecord(static_cast<std::uint32_t>(endpoint->Fractures().Size()),
                                endpoint->Fractures().Digest());
      for (auto &breach : runtime.TakeBreachOutbox()) {
        log::Info("breach: ours of network {:x} ({:#x}), npc {}: {} daemon(s), {} trap(s), "
                  "flags {:#x}",
                  breach.entity, breach.cls, breach.npc, breach.programs.size(),
                  breach.traps.size(), breach.flags);
        endpoint->SendBreach(std::move(breach));
      }
      for (auto &message : runtime.TakeLootOutbox()) {
        if (auto *item = std::get_if<proto::WorldItem>(&message))
          endpoint->DropWorldItem(std::move(*item));
        else if (const auto *taken = std::get_if<proto::WorldItemTaken>(&message))
          endpoint->TakeWorldItem(taken->id, taken->stack);
        else if (const auto *shared = std::get_if<proto::SharedItem>(&message))
          endpoint->SendSharedItem(*shared);
        else if (auto *list = std::get_if<proto::LootList>(&message)) {
          // An addition of nothing: our world has no such thing.
          if (list->flags == proto::kLootAdd && list->stacks.empty())
            endpoint->LootAbsent(list->what);
          else
            endpoint->OfferLoot(std::move(*list));
        } else if (const auto *claim = std::get_if<proto::LootTaken>(&message))
          endpoint->TakeLoot(*claim);
      }
      if (auto vitals = runtime.TakeLocalVitals()) {
        lastVitals = *vitals;
        endpoint->SetLocalVitals(*vitals);
        log::Info("our V: life {} (flags {:#x})", static_cast<int>(vitals->life), vitals->flags);
      }
      for (const auto &revive : runtime.TakeLocalRevives())
        endpoint->SendRevive(revive);
      auto ourPresence = PresenceState::Get().TakeLocal();
      if (ourPresence)
        lastPresence = *ourPresence;
      const auto passUs = net::NowUs();
      if (auto presence =
              loadingMark.Step(std::move(ourPresence), runtime.LoadingShown(passUs), passUs)) {
        const bool loading = (presence->flags & proto::kPresenceLoading) != 0;
        if (loading != std::exchange(loadingSaid, loading))
          log::Info("our V {} for the others",
                    loading ? "behind a loading screen" : "out of its loading screen");
        endpoint->SetLocalPresence(*presence);
      }
      // Taken far by its story: said as the loading screen shows, not after it.
      if (const auto offer = runtime.TakenFarLoading(loadingSaid))
        log::Info("travel: our V taken far, behind its loading screen: offered to everyone (offer "
                  "{}, reason 3)",
                  offer);
      for (const auto &cue : PresenceState::Get().TakeLocalCues())
        endpoint->SendLocalCue(cue);
      for (const auto &hit : PresenceState::Get().TakeLocalHitsTaken())
        endpoint->SendLocalHitTaken(hit);
      if (auto visuals = PresenceState::Get().TakeStatusVisuals()) {
        lastStatusVisuals = *visuals;
        endpoint->SetLocalStatusVisuals(std::move(*visuals));
      }
      if (!ended)
        PublishLives(*endpoint);
      // Guest: the host's card (its host ID on the relay), kept on its recent
      // entry once its name is known, and our V noted for it by the ID.
      if (!endpoint->IsHost())
        if (const auto card = endpoint->HostCardHeard(); card && card != cardNoted) {
          const auto host = endpoint->Players().find(endpoint->HostPlayer());
          if (host != endpoint->Players().end() && !host->second.name.empty()) {
            cardNoted = card;
            const auto id = net::HostIdText(card->id);
            runtime.NoteRecentHostId(hosts::CardTarget(JoinedOf(config)), host->second.name, id);
            campaign::JoinedWith(campaigns::HostOfId(id));
            log::Info("the host's ID heard: {}…", id.substr(0, 8));
          }
        }
      for (auto &message : TradeLink::Get().TakeOutbound())
        endpoint->SendTrade(message);
      // Host: the trades a guest's game ended in, kept in our save for its
      // return another evening; those of our save, once a session and load.
      if (endpoint->IsHost() && endpoint->IsJoined()) {
        auto &link = TradeLink::Get();
        if (tradesOfLoad != link.LeftOverLoad()) {
          const auto saved = link.SavedLeftOver();
          tradesOfLoad = saved.load;
          endpoint->KeepTrades(saved.words);
          if (const auto kept = endpoint->Trades().Count(); !saved.words.empty())
            log::Info("trade: our save holds trades a guest has yet to answer: {} at the table",
                      kept);
        }
        link.PublishLeftOver(*tradesOfLoad, endpoint->TradesLeftOver());
      }
      for (auto &message : Combat::Get().TakeOutbound()) {
        // A race's moments, from our own clock (StageRaceStandings, SendRace).
        if (auto *race = std::get_if<proto::Race>(&message)) {
          race->timeUs = runtime.HostOf(race->timeUs);
          for (auto &entry : race->entries)
            entry.timeUs = runtime.HostOf(entry.timeUs);
        }
        if (const auto *lend = std::get_if<proto::CarLend>(&message))
          lastLend = *lend;
        if (const auto *paint = std::get_if<proto::CarPaint>(&message))
          lastPaint = *paint;
        if (const auto *car = std::get_if<proto::OwnCar>(&message))
          lastOwnCar = *car;
        if (!endpoint->SendCombat(message))
          if (const auto *area = std::get_if<proto::AreaHit>(&message))
            log::Info("hit on player {} dropped: not in the session, or friendly fire is off",
                      area->player);
      }
      // A state of ours started or ended: the session is told (a fallback
      // counted changes nothing of what it is told).
      if (const auto changes = Degradations::Get().Local().Changes(); changes != degradedSeen) {
        degradedSeen = changes;
        if (auto wire = Degradations::Get().Local().Wire(); !(wire == degradedSaid)) {
          degradedSaid = std::move(wire);
          endpoint->SendCombat(degradedSaid);
        }
      }
      Combat::Get().SetRules(endpoint->Rules());

      stall::NetBeat(stall::kReport);
      if (const auto now = std::chrono::steady_clock::now(); now >= nextStatus && !ended) {
        nextStatus = now + 500ms;
        Publish(endpoint->IsJoined() ? SessionStatus::State::InSession
                                     : SessionStatus::State::Connecting,
                {}, endpoint.get());
      }
      if (const auto now = std::chrono::steady_clock::now();
          now >= nextMinute || runtime.TakePerfReport()) {
        const bool asked = now < nextMinute;
        if (!asked)
          nextMinute = now + 60s;
        const auto traffic = endpoint->Traffic();
        const auto delta = traffic - lastTraffic;
        const auto nowUs = net::NowUs();
        const double seconds = static_cast<double>(nowUs - lastTrafficUs) / 1e6;
        lastTraffic = traffic;
        lastTrafficUs = nowUs;
        const auto c = endpoint->Counters();
        const auto line = std::format(
            "traffic: {}; poses {} keys of {} frames ({} thinned), {} over another key; states "
            "held {}, thinned {}; npcs {} compact, {} whole",
            net::Summary(delta, seconds), c.poseKeys, c.poseFrames, c.poseSkipped, c.poseOtherKey,
            c.statesHeld, c.statesSkipped, c.npcMotions, c.npcWhole);
        const auto perf = std::format("perf: {}; queues at most: {}", Perf::Get().Report(),
                                      runtime.QueueReport());
        if (c.notFinite != std::exchange(notFinite, c.notFinite))
          log::Warn("net: {} message(s) of this session dropped: a place, a damage or a speed in "
                    "them is no number, or a kind no game has",
                    c.notFinite);
        if (asked) {
          log::Always("{}", line);
          log::Always("{}", perf);
        } else {
          log::Info("{}", line);
          log::Info("{}", perf);
        }
        if (log::Enabled(log::Level::Debug))
          log::Debug("traffic table ({:.0f} s):\n{}", seconds, net::Table(delta, seconds));
      }
      if (const auto now = std::chrono::steady_clock::now(); now >= nextReport) {
        nextReport = now + 10s;
        const auto link = endpoint->HostLinkStats();
        if (link) {
          summary.rttMs = static_cast<std::int32_t>(link->rttMs);
          summary.lossPercent = link->packetLoss * 100;
        }
        log::Debug(
            "{} player(s){}", endpoint->Players().size(),
            link ? std::format(", rtt {} ms, loss {:.1f}%", link->rttMs, link->packetLoss * 100)
                 : "");
        // Consistency: only when something happened.
        if (const auto &checks = endpoint->Checks(); checks.Requests() != reportedRequests) {
          reportedRequests = checks.Requests();
          log::Info("consistency: {} digest mismatch(es), {} resync(s) asked", checks.Mismatches(),
                    checks.Requests());
        }
        if (endpoint->Fenced())
          log::Info("consistency: {} guest request(s) aimed at an older world dropped",
                    endpoint->Fenced());
        // Host: another game's prop words our game never sees (props.md,
        // "Who speaks"): a rest refused leaves our instance to our physics.
        if (const auto &words = endpoint->PropWordsRefusedBy();
            words.Total() != reportedPropWords) {
          reportedPropWords = words.Total();
          log::Info("props: other games' words refused here: states {} (another game spoke) {} "
                    "(not its area), rests {} (another game spoke) {} (not its area) {} (the "
                    "record's already)",
                    words.statesOther, words.statesArea, words.restsOther, words.restsArea,
                    words.restsSame);
        }
        for (const auto &[id, info] : endpoint->Players()) {
          if (id == endpoint->You())
            continue;
          if (const auto stats = runtime.StatsOf(id))
            log::Debug("  player {}: {} states, {} dropped, {} poses, drawn {} ms behind (jitter "
                       "{} ms, transit {} ms, every {} ms)",
                       id, stats->received, stats->dropped, runtime.PosesReceived(id),
                       stats->delayUs / 1000, stats->jitterUs / 1000, stats->transitUs / 1000,
                       stats->intervalUs / 1000);
        }
      }
    }
    runtime.SetYou(0);
    runtime.ForgetClock();
    // Nobody in this session pauses us any more; its code is gone.
    runtime.SetRemotePaused({});
    // (A last pass may have written it after Runtime::Stop cleared it.)
    runtime.SetRemoteSilent({});
    runtime.ClearRemoteElsewhere();
    Activities::Get().EndSession();
    runtime.SetRelay("", "");
    summary.relay = endpoint->ThroughRelay() || (endpoint->IsHost() && relay.has_value());
    summary.seconds = static_cast<std::uint64_t>(std::chrono::duration_cast<std::chrono::seconds>(
                                                     std::chrono::steady_clock::now() - startedAt)
                                                     .count());
    summary.ended = !endReason.empty()      ? endReason
                    : stop.stop_requested() ? "left (the co-op menu, or the game closed)"
                                            : "the session ended";
    summary.mismatches = endpoint->Checks().Mismatches();
    summary.resyncs = endpoint->Checks().Requests();
    if (wasIn) {
      const auto line = Degradations::Get().Local().Summary();
      if (line == "degraded: none") {
        log::Info("session end: {}", line);
      } else {
        log::Warn("session end: {}", line);
        summary.notes.push_back(line);
      }
    }
    Degradations::Get().EndSession();
    // For the bug report (tandem/report.hpp): the last session only. Not a
    // guest's tries at a host that is gone: they would write over the
    // session that mattered every 5 s.
    if (wasIn || !refusal.empty())
      if (std::ofstream file(config.commandFile.parent_path() / "last-session.txt",
                             std::ios::trunc);
          file)
        file << report::Format(summary);
    // After the session's own reset, so the menu still says it.
    if (!refusal.empty())
      runtime.NoteDifference(refusal);
    if (clockUnsure)
      Degradations::Get().End("host clock");
    endpoint->Leave(stop.stop_requested() ? "left the session" : "the game closed");
    if (config.role == Config::Role::Host) {
      sessionNote.Over();
      sessionLeft.reset();
    }
    if (golden) {
      log::Info("golden: {} entries, {} KB{}", golden->Entries(), golden->Bytes() >> 10,
                golden->Full() || golden->Failed() ? " (" + golden->Error() + ")" : "");
      golden.reset();
    }
    // (A try that never joined leaves nothing: a guest whose host is gone
    // tries again every few seconds, and the oldest runs went for them.)
    runs::End(wasIn || config.golden);
    // Stopped (the co-op menu's Leave, another choice, the game left): the
    // story side ends its session too (a guest gets its own story back).
    if (stop.stop_requested() && !ended) {
      Story::Get().PushInbound({.kind = StoryInbound::Kind::Ended});
      Comms::Get().PushInbound({.kind = CommsInbound::Kind::Ended});
    }
    return endReason.empty() ? std::string("the session ended") : endReason;
  }
};

NetThread::NetThread(Config config, proto::Body body) : m_impl(std::make_unique<Impl>()) {
  m_impl->config = std::move(config);
  m_impl->body = body;
  m_impl->thread = std::jthread([impl = m_impl.get()](std::stop_token stop) { impl->Run(stop); });
}

NetThread::~NetThread() {
  m_impl->thread.request_stop();
  if (m_impl->thread.joinable())
    m_impl->thread.join();
}
} // namespace tandem::plugin
