#include "tandem/sim/game.hpp"
#include "tandem/sim/block.hpp"
#include "tandem/sim/golden.hpp"
#include "tandem/sim/looks.hpp"
#include "tandem/sim/virtual_clock.hpp"

#include "tandem/compat.hpp"
#include "tandem/rigpose.hpp"

#include <algorithm>
#include <charconv>
#include <csignal>
#include <format>
#include <fstream>
#include <iostream>
#include <optional>
#include <set>
#include <string_view>
#include <thread>

namespace tandem::sim {
namespace {
namespace p = proto;
using namespace std::chrono_literals;

constexpr std::uint64_t kSecond = 1'000'000;

const Persona &PersonaOr(const std::string &name) {
  if (const auto *persona = PersonaNamed(name))
    return *persona;
  return *PersonaNamed("companion");
}

template <class... Ts> constexpr bool IsAny(const p::Message &message) {
  return (std::holds_alternative<Ts>(message) || ...);
}

volatile std::sig_atomic_t g_stop = 0;
} // namespace

Game::Game(GameOptions options, Coverage &coverage)
    : m_options(std::move(options)), m_coverage(coverage), m_persona(PersonaOr(m_options.persona)),
      m_random(m_options.seed),
      m_v(m_persona, {.host = m_options.host, .pace = m_options.pace, .look = m_options.look},
          m_random.Fork(), &coverage, &m_motion),
      m_social(
          m_persona,
          {.host = m_options.host, .pace = m_options.pace, .car = TweakDBID(SimV::Config{}.car)},
          m_random.Fork(), &coverage),
      m_streets(m_random.Fork(), &coverage),
      m_talk({.pace = m_options.pace}, m_random.Fork(), &coverage) {
  if (m_options.name.empty())
    // (Cut to a name's length, two of a party with seeds of ten digits had one
    // name, and the host gave a silent guest's place to its namesake: sim-fuzz
    // --mix, seeds 126,000 and up.)
    m_options.name = std::format("{}-{}", m_persona.name, m_options.seed % 1'000'000'000);
  std::string motionLog;
  m_motion.Load(m_options.playDir, motionLog);
  Say(motionLog);
  // Every game runs the NPCs round its own V (regions.md): the host's world
  // is also the session's clock and weather, a guest's only its NPCs.
  HostWorld::Config config;
  config.difficulty = static_cast<std::uint8_t>(m_random.Index(4));
  config.host = m_options.host;
  m_world = std::make_unique<HostWorld>(config, m_random.Fork(), &coverage);
  m_world->hitOwnV = [this](const p::PlayerHit &hit) { m_ownHits.push_back(hit); };
  m_world->crimeOwnV = [this](const p::Crime &crime) { m_ownCrimes.push_back(crime); };
  for (const char *feature :
       {"regions.apart", "regions.linked", "regions.give-host", "regions.give-guest",
        "regions.take-host", "regions.take-guest", "regions.inherit-host", "regions.inherit-guest",
        "regions.released-host", "regions.released-guest", "regions.guest-runs",
        "regions.guest-boss", "regions.guest-boss-fights", "regions.hold", "regions.to-guest-owner",
        "regions.weak-spot-to-guest", "regions.refuse-host", "regions.refuse-guest"})
    m_coverage.Declare(feature);
  if (m_options.host) {
    m_world->SetRules(m_social.Rules());
    std::vector<StoryStep> steps;
    if (!m_options.storyFile.empty()) {
      std::string error;
      steps = LoadStory(m_options.storyFile, error);
      if (!error.empty())
        Say("sim: story: " + error + ": the default story instead");
    }
    if (steps.empty())
      steps = DefaultStory();
    m_story = std::make_unique<StoryDirector>(std::move(steps), &coverage, m_options.pace);
  }
  if (m_options.legacyWire)
    m_coverage.Declare("v.hit-as-npc-hit");
  m_coverage.Declare("session.rejoin");
  m_coverage.Declare("session.vanish");
  m_coverage.Declare("session.silent");
  m_coverage.Declare("session.heard-again");
  m_coverage.Declare("session.leave");
  for (const char *feature : {"session.mods-compared", "session.mod-names", "session.substitutes"})
    m_coverage.Declare(feature);
  if (m_options.host)
    for (const char *feature : {"session.host-card", "story.face"})
      m_coverage.Declare(feature);
  else
    m_coverage.Declare("session.host-card-heard");
}

Game::~Game() {
  if (!m_stopped)
    Stop();
}

bool Game::Start(std::string &error) {
  if (!Connect(error))
    return false;
  const auto &link = m_options.link ? *m_options.link : m_persona.link;
  Say(std::format(
      "sim: {} as {} ({}), seed {}{}", m_options.host ? "hosting" : "joining", m_options.name,
      m_persona.what, m_options.seed,
      m_shaper ? std::format(", a bad link: {} ms, {:.0f}% lost", link.latencyMs, link.loss * 100)
               : ""));
  return true;
}

bool Game::Connect(std::string &error) {
  // What this game has installed (compat.hpp compares) and its other mods,
  // a few of a common pool by seed, said as hashes and named when asked.
  // (The body its look has: said female whatever it wore, the game put a
  // man's head and hands on a woman's body, soak-guest, 2026-12-22.)
  Identity identity{m_options.name, m_options.look.body};
  Random install(m_options.seed * 131 + 17);
  identity.install = {.build = "0.0.0+sim",
                      .game = "3.0.88.65183",
                      .scripts = 0x5C21'7700'0000'0000ull | install.Index(2),
                      .tweaks = 0x7EAC'0000'0000'0000ull,
                      .mods = 0,
                      .modCount = 0};
  constexpr std::pair<const char *, std::uint8_t> kPool[] = {
      {"ArchiveXL", mods::kLocal},          {"Codeware", mods::kLocal},
      {"Better Vehicles", mods::kVehicles}, {"Hair Colors", mods::kLooks},
      {"Stash Items", mods::kItems},        {"Immersive Cops", mods::kGameplay}};
  for (const auto &[name, categories] : kPool)
    if (install.Chance(0.6))
      identity.mods.push_back({.hash = CName(name), .categories = categories, .name = name});
  identity.tellsMods = true;
  identity.seat = m_options.seed | 1ull << 63; // the same after its "crash"
  const auto &link = m_options.link ? *m_options.link : m_persona.link;
  const bool shaped = m_options.shape && link.Active();
  m_shaper.reset();
  if (m_options.host) {
    m_endpoint = Endpoint::Host(identity, shaped ? 0 : m_options.port, error, m_options.timing);
    if (m_endpoint && shaped) {
      m_shaper = net::Shaper::Start(m_options.port, "127.0.0.1", m_endpoint->LocalPort(), link,
                                    error, m_options.seed);
      if (!m_shaper)
        m_endpoint.reset();
    }
  } else if (shaped) {
    m_shaper = net::Shaper::Start(0, m_options.address, m_options.port, link, error,
                                  m_options.seed + m_sessions);
    if (m_shaper)
      m_endpoint = Endpoint::Join(identity, "127.0.0.1", m_shaper->Port(), error, m_options.timing);
  } else {
    m_endpoint =
        Endpoint::Join(identity, m_options.address, m_options.port, error, m_options.timing);
  }
  if (!m_endpoint)
    return false;
  if (m_shaper && m_linkCut)
    m_shaper->SetOutage(true);
  m_referee = std::make_unique<Referee>(m_options.host);
  m_referee->Attach(*m_endpoint);
  if (m_cutSinceUs)
    m_referee->NoteCut(true, *m_cutSinceUs);
  if (m_options.wire)
    m_referee->OnJournal([this](const std::string &line) { Say(line); });
  ++m_sessions;
  // A golden trace of each connection (tandem/trace.hpp): NAME.ttrace, then
  // NAME-2.ttrace for the next session.
  if (!m_options.traceFile.empty()) {
    auto path = m_options.traceFile;
    if (m_sessions > 1)
      path.replace_filename(
          std::format("{}-{}{}", path.stem().string(), m_sessions, path.extension().string()));
    m_trace = std::make_unique<trace::Recorder>(
        *m_endpoint,
        trace::Recorder::Options{.path = path, .note = m_options.host ? "sim host" : "sim guest"});
  }
  // The wire as before netcode.md (after the trace starts: its replay sets it too).
  if (m_options.legacyWire)
    m_endpoint->SetCompact(false);
  m_scene = {};
  m_applied = {};
  m_stale.clear();
  m_staleTold.clear();
  // A game hosting on a relay says its host ID to each guest (HostCard): one
  // seed in two plays one.
  if (m_options.host && m_options.seed % 2 == 1) {
    Random card(m_options.seed * 31 + 7);
    p::HostCard said;
    for (auto &byte : said.id)
      byte = static_cast<std::uint8_t>(card.Next() | 1u);
    m_card = said;
    m_endpoint->SetHostCard(said);
    m_coverage.Hit("session.host-card");
  }
  // What our V is, for the new connection (each kept by the endpoint).
  Outbox out;
  m_v.Introduce(out);
  m_social.Introduce(out);
  for (const auto &outgoing : out)
    Deliver(*m_endpoint, outgoing);
  return true;
}

std::uint16_t Game::Port() const {
  if (m_shaper)
    return m_shaper->Port();
  return m_endpoint ? m_endpoint->LocalPort() : 0;
}

void Game::Retire() {
  if (!m_referee)
    return;
  m_referee->End();
  m_violations += m_referee->Violations();
  m_hints += m_referee->Hints();
  for (const auto &[rule, count] : m_referee->Counts())
    m_rules[rule] += count;
  m_coverage.Messages(m_referee->SentCounts(), m_referee->ReceivedCounts());
  for (const auto &finding : m_referee->Take()) {
    Say(finding.Line());
    if (!finding.hint && m_findings.size() < 50)
      m_findings.push_back(finding.Line());
  }
  m_referee.reset();
}

std::uint32_t Game::Violations() const {
  return m_violations + (m_referee ? m_referee->Violations() : 0);
}
std::uint32_t Game::Hints() const { return m_hints + (m_referee ? m_referee->Hints() : 0); }
std::map<std::string, std::uint32_t> Game::Rules() const {
  auto rules = m_rules;
  if (m_referee)
    for (const auto &[rule, count] : m_referee->Counts())
      rules[rule] += count;
  return rules;
}

void Game::Drop(bool goodbye, const std::string &reason, std::uint64_t nowUs) {
  if (goodbye && m_endpoint) {
    m_endpoint->Leave(reason);
    DrainLink();
  }
  Retire();
  m_trace.reset();
  // No goodbye: the endpoint goes as a killed game's does, without a word.
  m_endpoint.reset();
  m_shaper.reset();
  m_silent = {};
  m_scene = {};
  // What our world ran was the session's: gone with it (the host's game
  // inherits what its V is near, regions.md §7).
  m_world->Forget();
  m_holding = false;
  m_scene.holding = false;
  m_rejoinAtUs = nowUs + static_cast<std::uint64_t>(m_random.Between(2.f, 4.f) * 1e6f);
  // With a grace time, a vanished game is back past the timeout (away first).
  if (!goodbye && m_options.timing.grace.count() > 0)
    m_rejoinAtUs +=
        static_cast<std::uint64_t>(
            std::chrono::duration_cast<std::chrono::microseconds>(m_options.timing.timeout)
                .count()) +
        kSecond;
  m_leaveAtUs = 0;
  m_npcsApartUs.reset();
  m_v.Rejoined(nowUs);
  m_social.Rejoined();
  m_streets.Rejoined();
  m_talk.Rejoined();
}

void Game::CutLink(bool cut) {
  m_linkCut = cut;
  if (m_shaper)
    m_shaper->SetOutage(cut);
}

void Game::NoteCut(bool cut) {
  const auto nowUs = net::NowUs();
  if (cut)
    m_cutSinceUs = nowUs;
  else
    m_cutSinceUs.reset();
  if (m_referee)
    m_referee->NoteCut(cut, nowUs);
}

void Game::LoadSave() {
  if (m_stopped || !m_endpoint || !m_endpoint->IsJoined())
    return;
  const auto nowUs = net::NowUs();
  m_coverage.Hit(m_options.host ? "session.load-host" : "session.load-guest");
  Say("sim: a save of ours loads inside the session");
  // What net_thread.cpp does when the new world is up (TakeWorldAnew): our
  // old world's NPCs and bodies said gone (a host's records put right:
  // OurRecordsAnew), our street cars said gone, a guest's resync asked.
  m_endpoint->OurWorldAnew();
  std::vector<p::TrafficId> cars;
  for (const auto &[id, spawn] : m_endpoint->SharedTraffic())
    if (m_endpoint->OwnsTraffic(id))
      cars.push_back(id);
  for (const auto id : cars)
    m_endpoint->SendTrafficGone({.id = id, .reason = p::kTrafficAway});
  if (!m_options.host)
    m_endpoint->AskResync(p::kDomainDevices | p::kDomainWorld | p::kDomainNpcs | p::kDomainPlayers);
  // Our game's new world: none of the old one's NPCs or cars (said gone
  // above), its doors as the save has them, its V as the save left it (up,
  // on foot, empty-handed). Our ids go on counting.
  m_world->Forget();
  m_holding = false;
  m_scene.holding = false;
  m_streets.Rejoined();
  m_social.Rejoined();
  Outbox out;
  m_v.SaveLoaded(nowUs, out);
  Route(out, nowUs);
}

void Game::Stop(const std::string &reason) {
  if (m_stopped)
    return;
  m_stopped = true;
  if (m_endpoint) {
    m_endpoint->Leave(reason);
    DrainLink();
  }
  Retire();
  m_trace.reset();
  m_endpoint.reset();
  m_shaper.reset();
}

void Game::DrainLink() const {
  // Without this a host on a shaped link never said goodbye: its Bye was
  // still in the shaper when the shaper went, and its guests waited for the
  // timeout (5 s) before joining again (sim-fuzz, parties, seed 4023).
  if (!m_shaper)
    return;
  const auto &link = m_options.link ? *m_options.link : m_persona.link;
  const auto heldUs = std::uint64_t{link.latencyMs + link.jitterMs} * 1000 +
                      (link.reorder > 0.f ? net::LinkModel::kReorderHoldUs : 0) + 10'000;
  std::this_thread::sleep_for(std::chrono::microseconds{heldUs});
}

void Game::Flag(const std::string &what, std::uint64_t nowUs) {
  // The same finding is told once a minute.
  auto &last = m_flagged[what];
  if (last != 0 && nowUs - last < 60 * kSecond)
    return;
  last = nowUs;
  ++m_checkFailures;
  const auto line = "sim-check: " + what;
  Say(line);
  if (m_findings.size() < 50)
    m_findings.push_back(line);
}

void Game::OnEvent(const SessionEvent &event, std::uint64_t nowUs, Outbox &out) {
  Applied(event, nowUs);
  std::visit(
      [&](const auto &e) {
        using E = std::decay_t<decltype(e)>;
        if constexpr (std::is_same_v<E, events::Joined>) {
          Say(std::format("sim: in the session as player {}, host {}", e.you, e.host));
          // Our ids past the ones the record held under our player id (the
          // plugin's counters at its welcome, net_thread.cpp).
          if (!m_options.host && m_endpoint) {
            const auto floors = m_endpoint->WelcomeFloors();
            if (m_world)
              m_world->SeedIds(floors.npc);
            m_streets.SeedIds(floors.traffic);
          }
          if (!m_options.host && m_persona.leaveEverySeconds > 0.)
            m_leaveAtUs =
                nowUs + static_cast<std::uint64_t>(m_persona.leaveEverySeconds / m_options.pace *
                                                   m_random.Between(0.7f, 1.3f) * 1e6);
        } else if constexpr (std::is_same_v<E, events::PlayerJoined>) {
          Say(std::format("sim: player {} ({}) joined", e.player.id, e.player.name));
        } else if constexpr (std::is_same_v<E, events::PlayerReturned>) {
          Say(std::format("sim: player {} ({}) is back", e.player.id, e.player.name));
        } else if constexpr (std::is_same_v<E, events::PlayerLeft>) {
          Say(std::format("sim: player {} left", e.player));
          if (m_world)
            m_world->OnPlayerLeft(e.player, nowUs, out);
        } else if constexpr (std::is_same_v<E, events::PlayerAway>) {
          // Away: its game's part is over as at a leave; back: a new game.
          Say(std::format("sim: player {} ({}) {}", e.player.id, e.player.name,
                          e.away ? "away" : "back from away"));
          if (e.away && m_world)
            m_world->OnPlayerLeft(e.player.id, nowUs, out);
        } else if constexpr (std::is_same_v<E, events::HostNpcHold>) {
          // The host freed another player's hold on an NPC our world runs:
          // that player's game left, or is a new one back under its id
          // (Endpoint::FreeHoldsOf), and holds nothing.
          if (m_world && e.hold.player == p::kNoPlayer)
            m_world->LetGo(e.hold.npc, nowUs);
        } else if constexpr (std::is_same_v<E, events::Ended>) {
          Say("sim: session ended: " + e.reason);
        } else if constexpr (std::is_same_v<E, events::Resync>) {
          Say(std::format("sim: resync of domains {:#x} {}", e.domains,
                          e.player == m_scene.self ? "asked" : "sent"));
        } else if constexpr (std::is_same_v<E, events::RemoteMods>) {
          // Mods of theirs we lack: their names asked for the player, and
          // the stand-ins our game shows for their records said to them.
          m_coverage.Hit("session.mods-compared");
          if (e.comparison.theirsOnly.total > 0) {
            m_endpoint->AskModNames(e.player);
            m_endpoint->SendSubstitutes({.owner = e.player,
                                         .kinds = 1u << static_cast<int>(mods::Kind::Vehicle),
                                         .count = e.comparison.theirsOnly.total});
          }
        } else if constexpr (std::is_same_v<E, events::ModNamesFrom>) {
          m_coverage.Hit("session.mod-names");
        } else if constexpr (std::is_same_v<E, events::SubstitutesFrom>) {
          m_coverage.Hit("session.substitutes");
        }
        // Regions (regions.md): every game's world gives, takes and lets go
        // of NPCs as the host's endpoint arbitrates. Given, our body of it
        // stays as a proxy (its owner's states move it); taken, our proxy
        // wakes up as ours.
        const std::string role = m_options.host ? "host" : "guest";
        if constexpr (std::is_same_v<E, events::RegionsChanged>) {
          m_coverage.Hit(e.linked.empty() ? "regions.apart" : "regions.linked");
        } else if constexpr (std::is_same_v<E, events::NpcGive>) {
          p::NpcHandoverState state;
          const auto it = m_scene.npcs.find(e.npc);
          if (m_world->Give(e.npc, e.to, state)) {
            if (it != m_scene.npcs.end()) {
              it->second.ours = false;
              it->second.position = state.position;
            }
            m_endpoint->GiveNpc(std::move(state));
            m_coverage.Hit("regions.give-" + role);
            Say(std::format("sim: npc {} handed to player {}", e.npc, e.to));
          } else {
            m_endpoint->RefuseNpc(e.npc);
            m_coverage.Hit("regions.refuse-" + role);
          }
        } else if constexpr (std::is_same_v<E, events::NpcTake>) {
          const auto &shared = m_endpoint->SharedNpcs();
          const auto spawn = shared.find(e.state.npc);
          if (spawn != shared.end()) {
            m_world->Adopt(e.state, spawn->second, nowUs);
            // (Inherited mid-grapple: still in its holder's arms.)
            if (const auto held = m_endpoint->NpcHolds().find(e.state.npc);
                held != m_endpoint->NpcHolds().end())
              m_world->Held(e.state.npc, held->second, nowUs);
          }
          m_endpoint->AdoptNpc(e.state.npc, spawn != shared.end());
          Say(std::format("sim: npc {} {} from player {}{}", e.state.npc,
                          e.state.flags & p::kHandoverInherited ? "inherited" : "taken",
                          e.state.from, spawn == shared.end() ? ": no record, refused" : ""));
          if (spawn == shared.end())
            m_scene.npcs.erase(e.state.npc);
          m_coverage.Hit(std::string(e.state.flags & p::kHandoverInherited ? "regions.inherit-"
                                                                           : "regions.take-") +
                         role);
        } else if constexpr (std::is_same_v<E, events::NpcOwnerChanged>) {
          if (e.was == m_scene.self) {
            // Another runs it now (our proxy of it stays), or nobody does.
            const bool ran = m_world->Runs(e.npc);
            m_world->Release(e.npc);
            if (const auto it = m_scene.npcs.find(e.npc); it != m_scene.npcs.end()) {
              if (e.owner == p::kNoPlayer)
                m_scene.npcs.erase(it);
              else
                it->second.ours = false;
            }
            if (ran) {
              m_coverage.Hit("regions.released-" + role);
              Say(std::format("sim: npc {} is player {}'s now", e.npc, e.owner));
            }
          }
        }
        // Our world answers what the others do to the NPCs it runs.
        if constexpr (std::is_same_v<E, events::NpcHitBy>) {
          m_world->OnStrike({.player = e.hit.player,
                             .npc = e.hit.npc,
                             .damage = e.hit.damage,
                             .position = e.hit.position,
                             .direction = e.hit.direction},
                            nowUs, out);
        } else if constexpr (std::is_same_v<E, events::Combat>) {
          if (const auto *strike = std::get_if<p::NpcStrike>(&e.message))
            m_world->OnStrike(*strike, nowUs, out);
          else if (const auto *defended = std::get_if<p::Defended>(&e.message))
            m_world->OnDefended(*defended, nowUs);
          else if (const auto *traced = std::get_if<p::HackTraced>(&e.message))
            m_world->OnTraced(*traced, nowUs, out);
          else if (const auto *done = std::get_if<p::HackDone>(&e.message))
            m_world->OnHackDone(*done);
          else if (const auto *weak = std::get_if<p::WeakSpotHit>(&e.message))
            m_world->OnWeakSpot(*weak, nowUs, out);
          else if (const auto *corpse = std::get_if<p::CorpseSeen>(&e.message)) {
            // A body of ours another game sees, or one its owner cannot read:
            // as our copy of it lies, when its rig was measured (RestOf), as
            // the plugin answers only a copy it can read.
            const auto it = m_scene.npcs.find(corpse->npc);
            if (!corpse->bodies.empty()) {
              m_world->OnCorpseSeen(*corpse, nowUs);
            } else if (it != m_scene.npcs.end() && it->second.body) {
              if (auto bodies = RestOf(it->second.record); !bodies.empty())
                out.push_back({p::CorpseSeen{.npc = corpse->npc,
                                             .position = it->second.position,
                                             .yaw = it->second.yaw,
                                             .bodies = std::move(bodies)}});
            }
          }
        } else if constexpr (std::is_same_v<E, events::NpcRamBy>) {
          m_world->OnRam(e.ram, nowUs, out);
        } else if constexpr (std::is_same_v<E, events::NpcEffectBy>) {
          m_world->OnEffect(e.effect, nowUs, out);
        } else if constexpr (std::is_same_v<E, events::NpcHackBy>) {
          m_world->OnHack(e.hack, nowUs, out);
        } else if constexpr (std::is_same_v<E, events::NpcActionBy>) {
          m_world->OnAction(e.action, nowUs, m_scene, m_v.Self(), out);
        } else if constexpr (std::is_same_v<E, events::NoiseBy>) {
          m_world->OnNoise(e.noise, nowUs, m_scene, m_v.Self(), out);
        } else if constexpr (std::is_same_v<E, events::ShotHitBy>) {
          m_world->OnShotHit(e.hit);
        } else if constexpr (std::is_same_v<E, events::Story>) {
          if (!m_story)
            return;
          m_story->On(event);
          // A guest asks to use one of our quest objects: our game's verdict
          // (story.md, "Quest interactions"): done by our V's copy, the
          // guest's own to run, or another's came first.
          if (const auto *ask = std::get_if<p::QuestInteract>(&e.message);
              ask && ask->verdict == p::kInteractAsk) {
            auto answer = *ask;
            const auto roll = m_random.Unit();
            answer.verdict = roll < 0.6    ? p::kInteractPerformed
                             : roll < 0.85 ? p::kInteractLocal
                                           : p::kInteractBusy;
            out.push_back({answer, ask->player});
            m_coverage.Hit("story.interact");
          }
        }
      },
      event);
}

// State the endpoint reports reaches our game once per change: a repeat (a
// resync of what never changed, a late joiner's replay of what it had) is
// applied nowhere (consistency.md, "Idempotent application"). What forgets
// a record (its NPC or player gone) lets the next word be news.
void Game::Applied(const SessionEvent &event, std::uint64_t nowUs) {
  auto &seen = m_applied;
  const auto twice = [&](const std::string &what) {
    Flag(std::format("{} reached our game twice, equal to the last", what), nowUs);
  };
  std::visit(
      [&](const auto &e) {
        using E = std::decay_t<decltype(e)>;
        if constexpr (std::is_same_v<E, events::Combat>) {
          if (const auto *boss = std::get_if<p::BossState>(&e.message)) {
            const auto [it, fresh] = seen.bosses.try_emplace(boss->npc, *boss);
            if (!fresh && it->second == *boss)
              twice(std::format("BossState of npc {}", boss->npc));
            it->second = *boss;
          } else if (const auto *car = std::get_if<p::OwnCar>(&e.message)) {
            const auto [it, fresh] = seen.cars.try_emplace(car->player, *car);
            if (!fresh && it->second == *car)
              twice(std::format("OwnCar of player {}", car->player));
            it->second = *car;
          }
        } else if constexpr (std::is_same_v<E, events::RemoteActivity>) {
          const auto [it, fresh] = seen.activities.try_emplace(e.state.player, e.state);
          if (!fresh && it->second == e.state)
            twice(std::format("Activity of player {}", e.state.player));
          it->second = e.state;
        } else if constexpr (std::is_same_v<E, events::Story>) {
          if (const auto *done = std::get_if<p::OpenWorldDone>(&e.message)) {
            if (seen.openWorld && *seen.openWorld == done->markers)
              twice("OpenWorldDone");
            seen.openWorld = done->markers;
          }
        } else if constexpr (std::is_same_v<E, events::PropRested>) {
          const std::pair key{e.rest.entity, e.rest.part};
          const auto [it, fresh] = seen.rests.try_emplace(key, e.rest);
          if (!fresh && it->second == e.rest)
            twice(std::format("PropRest of prop {:#x}", e.rest.entity));
          it->second = e.rest;
        } else if constexpr (std::is_same_v<E, events::Resync>) {
          // Our game asked for these domains again (Endpoint::AskResync: it
          // missed some, or a save of ours loaded): the endpoint forgot its
          // copies of the others' word, which reaches our game again.
          if (!m_endpoint || e.player != m_endpoint->You())
            return;
          if (e.domains & p::kDomainNpcs)
            seen.bosses.clear();
          if (e.domains & p::kDomainPlayers)
            seen.cars.clear();
        } else if constexpr (std::is_same_v<E, events::HostNpcSpawn>) {
          seen.bosses.erase(e.spawn.npc);
        } else if constexpr (std::is_same_v<E, events::HostNpcGone>) {
          seen.bosses.erase(e.gone.npc);
        } else if constexpr (std::is_same_v<E, events::PlayerLeft>) {
          seen.cars.erase(e.player);
          seen.activities.erase(e.player);
        } else if constexpr (std::is_same_v<E, events::PlayerReturned> ||
                             std::is_same_v<E, events::PlayerJoined>) {
          seen.cars.erase(e.player.id);
          seen.activities.erase(e.player.id);
        } else if constexpr (std::is_same_v<E, events::PlayerAway>) {
          seen.cars.erase(e.player.id);
          seen.activities.erase(e.player.id);
        }
      },
      event);
}

void Game::Route(Outbox &out, std::uint64_t nowUs) {
  std::deque<Outgoing> queue(std::make_move_iterator(out.begin()),
                             std::make_move_iterator(out.end()));
  out.clear();
  const auto self = m_endpoint->You();
  while (!queue.empty()) {
    auto outgoing = std::move(queue.front());
    queue.pop_front();
    auto &message = outgoing.message;
    {
      // Our own V acts on the NPCs our world runs without a message (a
      // game's V hits its own NPCs); on another game's, its request goes to
      // their owner.
      const auto ours = [&](p::NpcId npc) { return m_world->Runs(npc); };
      Outbox more;
      bool handled = true;
      auto *strike = std::get_if<p::NpcStrike>(&message);
      auto *effect = std::get_if<p::NpcEffect>(&message);
      auto *hack = std::get_if<p::NpcHack>(&message);
      auto *action = std::get_if<p::NpcAction>(&message);
      auto *ram = std::get_if<p::NpcRam>(&message);
      if (strike && ours(strike->npc)) {
        strike->player = self;
        m_world->OnStrike(*strike, nowUs, more);
      } else if (effect && ours(effect->npc)) {
        effect->player = self;
        m_world->OnEffect(*effect, nowUs, more);
      } else if (hack && ours(hack->npc)) {
        hack->player = self;
        m_world->OnHack(*hack, nowUs, more);
      } else if (action && ours(action->npc)) {
        action->player = self;
        m_world->OnAction(*action, nowUs, m_scene, m_v.Self(), more);
      } else if (ram && ours(ram->npc)) {
        ram->player = self;
        m_world->OnRam(*ram, nowUs, more);
      } else if (const auto *hit = std::get_if<p::ShotHit>(&message); hit && ours(hit->npc)) {
        // (our world's NPCs never fire at our V through the wire)
      } else if (const auto *reply = std::get_if<p::NpcActionReply>(&message);
                 reply && outgoing.to == self) {
        Outbox back;
        m_v.Heard(*reply, nowUs, m_scene, back);
        more.insert(more.end(), back.begin(), back.end());
      } else if (std::holds_alternative<p::PhoneAction>(message) && m_options.host) {
        // A host has no host to call.
      } else {
        handled = false;
      }
      if (handled) {
        for (auto &next : more)
          queue.push_back(std::move(next));
        continue;
      }
      // A noise: our own NPCs hear it from our V, the others' from its puppet.
      if (auto *noise = std::get_if<p::Noise>(&message)) {
        noise->player = self;
        m_world->OnNoise(*noise, nowUs, m_scene, m_v.Self(), more);
        for (auto &next : more)
          queue.push_back(std::move(next));
      }
      // The host's V on a guest's NPC: its owner's to apply.
      if (m_options.host && (strike || action || hack || effect))
        m_coverage.Hit("regions.to-guest-owner");
      if (m_options.host && std::holds_alternative<p::WeakSpotHit>(message))
        m_coverage.Hit("regions.weak-spot-to-guest");
      // Our world's word our V hears too: its uploads, its poise (and, the
      // host's, its story's other worlds).
      const auto *upload = std::get_if<p::NpcHackState>(&message);
      const auto *poise = std::get_if<p::NpcPoise>(&message);
      if ((upload && ours(upload->npc)) || (poise && ours(poise->npc)) ||
          (m_options.host && std::holds_alternative<p::Elsewhere>(message))) {
        Outbox back;
        m_v.Heard(message, nowUs, m_scene, back);
        for (auto &next : back)
          queue.push_back(std::move(next));
      }
    }
    // A game on the older wire asks for its V's plain hits on another game's
    // NPC as NpcHit (the request NpcStrike superseded; every owner still
    // applies it): its weak spot, critical and melee bits are the same.
    if (const auto *strike = std::get_if<p::NpcStrike>(&message);
        strike && m_options.legacyWire && !m_world->Runs(strike->npc) &&
        (strike->flags & ~(p::kStrikeWeakSpot | p::kStrikeCritical | p::kStrikeMelee)) == 0) {
      message = p::Message(p::NpcHit{.npc = strike->npc,
                                     .damage = strike->damage,
                                     .flags = static_cast<std::uint8_t>(strike->flags),
                                     .position = strike->position,
                                     .direction = strike->direction});
      m_coverage.Hit("v.hit-as-npc-hit");
    }
    // Our rest refused by our own endpoint (not our area, another game
    // speaks for it): the game that pushed it waits for a word that never
    // comes, and lets its copy go to its own physics (soak-host 2026-12-22:
    // 23 of 40 rests never reached the host's game). Said, the first few.
    if (const auto *rest = std::get_if<p::PropRest>(&message)) {
      if (!m_endpoint->SendPropRest(*rest)) {
        if (++m_restsRefused <= 10)
          Say(std::format("sim: our rest of prop {:x} part {} refused by our endpoint (speaker "
                          "{}, our area {})",
                          rest->entity, rest->part,
                          m_endpoint->PropSpeaker(rest->entity, rest->part).value_or(0),
                          m_endpoint->OwnsArea()));
      }
      continue;
    }
    if (!Deliver(*m_endpoint, outgoing) && !m_undeliverable[message.index()]) {
      m_undeliverable[message.index()] = true;
      Say(std::format("sim: {} has no endpoint call as {}", p::NameOf(message),
                      m_options.host ? "host" : "guest"));
    }
  }
}

void Game::Check(std::uint64_t nowUs) {
  if (!m_endpoint || !m_endpoint->IsJoined())
    return;
  // Soak: what the endpoint still keeps of an NPC, a world vehicle or a
  // player 20 s after the session let go of it is kept for good, one more
  // for each that streams out (counted by kind, said once each).
  {
    std::set<std::pair<std::string_view, std::uint64_t>> stale;
    for (const auto &record : m_endpoint->StaleRecords()) {
      const std::pair key{record.what, record.key};
      stale.insert(key);
      const auto since = m_stale.try_emplace(key, nowUs).first->second;
      if (nowUs - since < 20 * kSecond || !m_staleTold.insert(key).second)
        continue;
      if (++m_soak[std::string(record.what)] == 1)
        Say(std::format("sim-soak: the endpoint keeps {} of {:#x}, gone 20 s ago", record.what,
                        record.key));
    }
    std::erase_if(m_stale, [&](const auto &entry) { return !stale.contains(entry.first); });
  }
  // Our world and the session's record of it, every second.
  if (const auto apart = m_world->Check(*m_endpoint); !apart.empty())
    Flag(apart, nowUs);
  if (m_options.host)
    return;
  if (m_endpoint->HostCardHeard())
    m_coverage.Hit("session.host-card-heard");
  // A guest: the proxies its game shows (the scene, from the events) and the
  // session's record of what it must show must agree, once a resync has had
  // time to heal them.
  std::string apart;
  const auto shown = m_endpoint->ProxiedNpcs();
  for (const auto &[id, spawn] : shown)
    if (const auto it = m_scene.npcs.find(id); it == m_scene.npcs.end() || !it->second.live) {
      apart = std::format("npc {} is shared and the game shows no live proxy of it", id);
      break;
    }
  if (apart.empty())
    for (const auto &[id, npc] : m_scene.npcs)
      if (npc.live && !npc.ours && !shown.contains(id)) {
        apart = std::format("npc {} has a live proxy and is not shared", id);
        break;
      }
  if (apart.empty()) {
    m_npcsApartUs.reset();
  } else if (!m_npcsApartUs) {
    m_npcsApartUs = nowUs;
  } else if (nowUs - *m_npcsApartUs > 15 * kSecond) {
    Flag(apart, nowUs);
  }
}

void Game::Step(std::chrono::milliseconds wait) {
  if (m_stopped)
    return;
  auto nowUs = net::NowUs();
  if (!m_endpoint) {
    if (m_rejoinAtUs == 0 || nowUs < m_rejoinAtUs) {
      std::this_thread::sleep_for(wait);
      return;
    }
    std::string error;
    if (!Connect(error)) {
      Say("sim: could not join again: " + error);
      m_rejoinAtUs = nowUs + 5 * kSecond;
      return;
    }
    m_coverage.Hit("session.rejoin");
    Say("sim: joining again");
  }
  Outbox out;
  bool ended = false;
  for (const auto &event : m_endpoint->Update(wait)) {
    nowUs = net::NowUs();
    m_scene.On(event, nowUs);
    OnEvent(event, nowUs, out);
    // (A hit a cut link held up is not applied, as in the game.)
    if (const auto *struck = std::get_if<events::HitByNpc>(&event);
        struck &&
        nowUs - consistency::DealtHereUs(struck->hit.timeUs, m_endpoint->PeekHostNowUs(), nowUs) >
            consistency::kPlayerHitMaxAgeUs)
      continue;
    m_v.On(event, nowUs, m_scene, out);
    m_social.On(event, nowUs, m_scene, m_v, out);
    m_streets.On(event, nowUs, *m_endpoint, out);
    m_talk.On(event);
    ended = ended || std::holds_alternative<events::Ended>(event);
  }
  if (ended) {
    Route(out, nowUs);
    // A guest's game tries again, as the plugin does.
    Drop(false, "", nowUs);
    m_rejoinAtUs = nowUs + 3 * kSecond;
    return;
  }
  nowUs = net::NowUs();
  // Who gives no sign: said, and by a host to its other guests.
  const auto silence = m_silent.Pass(*m_endpoint, nowUs);
  for (const auto player : silence.silent) {
    m_coverage.Hit("session.silent");
    Say(std::format("sim: player {} silent", player));
  }
  for (const auto player : silence.heard)
    if (m_endpoint->Players().contains(player) && !m_endpoint->IsAway(player)) {
      m_coverage.Hit("session.heard-again");
      Say(std::format("sim: player {} heard again", player));
    }
  if (m_endpoint->IsJoined()) {
    m_scene.self = m_endpoint->You();
    m_scene.host = m_endpoint->HostPlayer();
    m_scene.ownsArea = m_endpoint->OwnsArea();
    m_scene.speaksForTurrets =
        !m_endpoint->IsHost() && m_endpoint->TurretSpeaker(m_scene.self) == m_scene.self;
    for (const auto &hit : std::exchange(m_ownHits, {})) {
      m_v.HitBy(hit, nowUs, m_scene, out);
      m_social.HitBy(hit, m_scene, m_v, out);
    }
    for (const auto &crime : std::exchange(m_ownCrimes, {}))
      m_social.OwnCrime(crime, nowUs, out);
    {
      // The session's level scales our NPCs; a time skip agreed moves the
      // host's clock. A guest's world follows the host's rules.
      if (const auto &level = m_endpoint->SessionLevel())
        m_world->SetLevel(level->level);
      if (m_options.host) {
        if (const auto to = m_social.TakeSkip())
          m_world->SkipTo(*to);
        m_social.Clock(m_world->GameTime());
      } else {
        m_world->SetRules(m_endpoint->Rules());
      }
      m_world->Fill(m_scene);
      m_world->Tick(nowUs, m_scene, m_v.Self(), out);
      if (m_story)
        m_story->Tick(nowUs, m_scene, m_v.Self(), out);
      m_world->Fill(m_scene);
      if (!m_options.host && !m_world->Npcs().empty())
        m_coverage.Hit("regions.guest-runs");
      // A guest fighting a boss of its own world holds its region (a gig
      // phase of its own where its V stands: regions.md §9): it ranks first,
      // none of its NPCs is handed over, its group plays its world's quests.
      // Only while that boss fights within a region's radius of our V: a
      // boss merely up held it most of a seed (from the first wave), and the
      // host near it ran nothing there, its crimes unreported (Crime).
      if (!m_options.host) {
        if (m_world->BossUp())
          m_coverage.Hit("regions.guest-boss");
        const bool hold = m_world->BossFights(m_v.Self().position);
        if (hold)
          m_coverage.Hit("regions.guest-boss-fights");
        if (hold != m_holding) {
          m_holding = hold;
          m_scene.holding = hold;
          m_endpoint->SetRegionHold(hold);
          // (Said with it, as the scripts do of a gig: OwnContent.reds.)
          m_endpoint->SendStory(
              p::OwnGig{.quest = hold ? 0x6161u : 0u, .goesOn = static_cast<std::uint8_t>(hold)});
          if (hold)
            m_coverage.Hit("regions.hold");
        }
      }
    }
    // Our streets (while our game runs the area), every wanted V's stars.
    if (m_social.HeatStage() > 0)
      m_scene.heat[m_scene.self] = m_social.HeatStage();
    else
      m_scene.heat.erase(m_scene.self);
    m_streets.Tick(nowUs, m_scene, m_v.Self(), m_endpoint->OwnsArea(), out);
    m_streets.Fill(m_scene);
    m_v.Tick(nowUs, m_scene, out);
    if (m_world && m_v.Rebuilt())
      m_world->Rebuild(nowUs, out);
    m_social.Tick(nowUs, m_scene, m_v, out);
    // A minor conversation now and then (scene-replay.md §14): on foot, up,
    // in the city, no story scene of ours on.
    {
      const auto &self = m_v.Self();
      const bool free = self.life == p::Life::Up && self.place == p::Place::City &&
                        self.seat.vehicle == 0 && self.transit == p::TransitKind::None &&
                        !self.paused && !(m_story && m_story->Play() != 0);
      m_talk.Tick(nowUs, m_endpoint->HostNowUs(), m_scene, self, free, out);
    }
    Outbox seen;
    m_social.Saw(out, nowUs, m_scene, m_v, seen);
    out.insert(out.end(), std::make_move_iterator(seen.begin()),
               std::make_move_iterator(seen.end()));
    Route(out, nowUs);
    m_streets.Reconcile(*m_endpoint);
    // Our scene's actors' faces, ten times a second (their rigs: the bones
    // that moved, the tracks that changed; paced by the endpoint); our
    // conversation's too, for the players listening in (ListenRig).
    const bool storyFaces = m_story && m_story->Play() != 0;
    const auto talking = m_talk.Said();
    if ((storyFaces || talking) && nowUs >= m_nextFaceUs) {
      m_nextFaceUs = nowUs + 100'000;
      static const std::vector<std::uint64_t> kFaceBones = [] {
        std::vector<std::uint64_t> names;
        for (const char *name : {"jaw", "lip_upper", "lip_lower", "eye_l", "eye_r", "brow_l"})
          names.push_back(CName(name));
        return names;
      }();
      const auto rig = rig::RigHash(kFaceBones);
      std::vector<rig::Bone> reference(kFaceBones.size(),
                                       rig::Bone{.rotation = {0.f, 0.f, 0.f, 1.f}});
      std::vector<float> rest(4, 0.f);
      const float t = static_cast<float>(nowUs % 2'000'000) / 1e6f * kPi;
      std::vector<p::NpcId> faced;
      if (storyFaces)
        for (const auto npc : m_story->Cast())
          faced.push_back(npc);
      if (talking)
        for (const auto &actor : talking->actors)
          faced.push_back(actor.npc);
      for (const auto npc : faced) {
        auto face = reference;
        const float open = 0.15f * std::abs(std::sin(t * 3.f + static_cast<float>(npc)));
        face[0].rotation = {std::sin(open / 2.f), 0.f, 0.f, std::cos(open / 2.f)};
        m_endpoint->SendRigPose(npc, p::kRigFace, rig, reference, face);
        std::vector<float> tracks{open, 0.5f * std::sin(t), 0.f, open * 0.5f};
        m_endpoint->SendRigTracks(npc, p::kRigFace, rig, rest, tracks);
        m_coverage.Hit(storyFaces ? "story.face" : "listen.face");
      }
    }
    // A boss is pinned to its game (TandemRegionRules.Pinned): never handed
    // over. So are the host's quest NPCs and its scene's actors (regions.md §9).
    for (const auto &[id, npc] : m_world->Npcs())
      if (npc.Alive() && (npc.spec.boss || (m_options.host && !npc.spec.questItem.empty())))
        m_endpoint->PinNpc(id);
    if (m_story)
      for (const auto npc : m_story->Cast())
        if (m_world->Runs(npc))
          m_endpoint->PinNpc(npc);
    if (m_v.Doing() != m_shownGoal) {
      m_shownGoal = m_v.Doing();
      Say(std::format("sim: v {} (health {:.0f})", NameOf(m_shownGoal), m_v.Health()));
    }
  }
  if (m_referee) {
    m_referee->Tick();
    for (const auto &finding : m_referee->Take()) {
      Say(finding.Line());
      if (!finding.hint && m_findings.size() < 50)
        m_findings.push_back(finding.Line());
    }
  }
  if (nowUs >= m_nextCheckUs) {
    m_nextCheckUs = nowUs + kSecond;
    Check(nowUs);
  }
  // Chaos leaves now and then, half the time with no goodbye.
  if (m_leaveAtUs != 0 && nowUs >= m_leaveAtUs && Others()) {
    const bool vanish = m_random.Chance(m_persona.vanishShare);
    m_coverage.Hit(vanish ? "session.vanish" : "session.leave");
    Say(vanish ? "sim: vanishing (no goodbye)" : "sim: leaving, to join again");
    Drop(!vanish, "chaos leaves", nowUs);
    // Vanished: a killed game, whose next run counts its ids from nothing.
    if (vanish) {
      if (m_world)
        m_world->NewRun();
      m_streets.NewRun();
    }
  }
}

std::string Game::Summary() const {
  std::string rules;
  for (const auto &[rule, count] : Rules())
    rules += std::format(" {} x{}", rule, count);
  return std::format("sim summary: {} ({}), {} session(s), {} violation(s), {} hint(s), {} failed "
                     "check(s){}{}",
                     m_options.name, m_options.host ? "host" : "guest", m_sessions, Violations(),
                     Hints(), m_checkFailures, rules.empty() ? "" : ":", rules);
}

namespace {
// What both games must agree on once the session has had time to heal
// (digests, resyncs, a late joiner's records): the session's own records of
// each game, as each endpoint keeps them. Told once per kind; each differs
// for a while first (a word in flight, a resync's round).
class PairCheck {
public:
  PairCheck(float pace, Coverage &coverage)
      : m_graceUs(static_cast<std::uint64_t>(8'000'000 / std::max(pace, 1.f)) + 4'000'000),
        m_coverage(coverage) {
    for (const char *feature :
         {"listen.came-mid", "listen.walked-off", "listen.from-start", "listen.private-near"})
      m_coverage.Declare(feature);
  }

  void Tick(const Game &host, const Game &guest, std::uint64_t nowUs) {
    if (nowUs < m_nextUs)
      return;
    m_nextUs = nowUs + 250'000;
    const auto *h = host.Wire();
    const auto *g = guest.Wire();
    if (!h || !g || !h->IsJoined() || !g->IsJoined() || !host.Others()) {
      m_since.clear();
      m_joinedUs = 0;
      return;
    }
    if (m_joinedUs == 0)
      m_joinedUs = nowUs;
    const auto hostId = h->You(), guestId = g->You();
    // A summoned car each way (OwnCar: kept by every endpoint, gone with its
    // player; ours is our V's word).
    const auto carOf = [](const auto &cars, p::PlayerId player) -> std::optional<p::OwnCar> {
      const auto it = cars.find(player);
      return it == cars.end() ? std::nullopt : std::optional{it->second};
    };
    auto hostCar = host.V().OwnCarOut();
    if (hostCar)
      hostCar->player = hostId;
    auto guestCar = guest.V().OwnCarOut();
    if (guestCar)
      guestCar->player = guestId;
    Expect("the host's summoned car", carOf(g->OwnCars(), hostId) == hostCar, nowUs);
    Expect("the guest's summoned car", carOf(h->OwnCars(), guestId) == guestCar, nowUs);
    // Each boss the guest is shown, as its owner said it.
    bool bosses = true;
    for (const auto &[npc, state] : h->BossStates())
      if (g->SharedNpcs().contains(npc)) {
        const auto it = g->BossStates().find(npc);
        bosses = bosses && it != g->BossStates().end() && it->second == state;
      }
    for (const auto &[npc, state] : g->BossStates())
      bosses = bosses && h->BossStates().contains(npc);
    Expect("the bosses' states", bosses, nowUs);
    // Where moved props came to rest (the world digest's share of it).
    Expect("the props' rests", h->Props().Digest() == g->Props().Digest(), nowUs);
    // The host's open-world activities done, as the guest's game was told.
    if (const auto *world = host.World()) {
      const auto &heard = guest.Seen().openWorld;
      Expect("the open-world activities done", heard && *heard == world->OpenWorldDone(), nowUs);
    }
    // The host's card, said with the world.
    Expect("the host's card", g->HostCardHeard() == host.Card(), nowUs);
    // The session's rules and level, the dead vendors: the host's word.
    Expect("the session's rules", h->Rules() == g->Rules(), nowUs);
    Expect("the session's level", h->SessionLevel() == g->SessionLevel(), nowUs);
    Expect("the dead vendors", h->DeadVendors() == g->DeadVendors(), nowUs);
    // Each player's kept word (presence.md, garage.md, comms.md, police.md...)
    // as its own game keeps it and the other has it: compared where the
    // player's own endpoint keeps its own.
    const auto players = [&](const std::string &what, const auto &of) {
      bool same = true;
      for (const auto &[owner, other] : {std::pair{h, g}, std::pair{g, h}}) {
        const auto &mine = of(*owner);
        const auto it = mine.find(owner->You());
        if (it == mine.end())
          continue; // its endpoint does not keep its own
        const auto &theirs = of(*other);
        const auto there = theirs.find(owner->You());
        same = same && there != theirs.end() && there->second == it->second;
      }
      Expect(what, same, nowUs);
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
    // Each V's life, none said being up (a late joiner hears only those
    // that are not).
    {
      const auto lifeOf = [](const Endpoint &e, p::PlayerId player) {
        const auto it = e.Lives().find(player);
        return it == e.Lives().end() ? p::Life::Up : it->second.life;
      };
      Expect("the players' lives",
             lifeOf(*h, hostId) == lifeOf(*g, hostId) && lifeOf(*h, guestId) == lifeOf(*g, guestId),
             nowUs);
    }
    // (What each holds of each V's life, for the finding.)
    {
      std::string lives;
      for (const auto *e : {h, g})
        for (const auto &[player, vitals] : e->Lives())
          lives += std::format(" {}:{}={}", e == h ? "host" : "guest", player,
                               static_cast<int>(vitals.life));
      m_detail["the players' lives"] = lives;
    }
    // Each NPC the guest is shown: its records as its owner keeps them.
    const auto npcs = [&](const std::string &what, const auto &of) {
      std::string apart;
      const auto &ours = of(*h);
      const auto &theirs = of(*g);
      for (const auto &[npc, value] : ours)
        if (g->SharedNpcs().contains(npc) && h->NpcOwner(npc) == hostId) {
          const auto it = theirs.find(npc);
          if (it == theirs.end() || !(it->second == value))
            apart += std::format(" {}:{}", npc, it == theirs.end() ? "guest lacks" : "differs");
        }
      for (const auto &[npc, value] : theirs)
        if (!ours.contains(npc) && h->SharedNpcs().contains(npc))
          apart += std::format(" {}:host lacks (player {}'s)", npc, h->NpcOwner(npc));
      m_detail[what] = apart;
      Expect(what, apart.empty(), nowUs);
    };
    // The NPCs the guest shows are in the host's record, held as it says.
    {
      std::string apart;
      for (const auto &[npc, spawn] : g->SharedNpcs()) {
        if (g->NpcOwner(npc) == guestId)
          continue;
        if (!h->SharedNpcs().contains(npc)) {
          apart += std::format(" {}:gone", npc);
          continue;
        }
        const auto held = [&](const Endpoint &e) {
          const auto it = e.NpcHolds().find(npc);
          return it == e.NpcHolds().end() ? p::kNoPlayer : it->second.player;
        };
        if (held(*h) != held(*g))
          apart += std::format(" {}:held {}/{}", npc, held(*h), held(*g));
        if (h->NpcOwner(npc) != g->NpcOwner(npc))
          apart += std::format(" {}:owner {}/{}", npc, h->NpcOwner(npc), g->NpcOwner(npc));
      }
      m_detail["the NPCs the guest shows"] = apart;
      Expect("the NPCs the guest shows", apart.empty(), nowUs);
    }
    // Each NPC's outcome (npcs.md, "Outcomes"): standing, down alive
    // (knocked out) or dead, the same on the game that shows it as on the
    // game that runs it, whatever put it there; a body its owner disposed
    // of or let go is gone from the other game too.
    {
      const auto outcome = [](const SeenNpc &npc) {
        return npc.dead ? "dead" : npc.body ? "down" : "up";
      };
      std::string apart;
      for (const auto &[owner, viewer] :
           {std::pair{&host.Seen(), &guest.Seen()}, std::pair{&guest.Seen(), &host.Seen()}})
        for (const auto &[npc, shown] : viewer->npcs) {
          if (shown.ours)
            continue;
          const auto it = owner->npcs.find(npc);
          const bool runs = it != owner->npcs.end() && it->second.ours;
          if (!runs) {
            if (shown.body) {
              // (What each endpoint keeps of it, for the finding.)
              const auto *shows = viewer == &host.Seen() ? h : g;
              const auto *other = shows == h ? g : h;
              const auto corpse = [&](const Endpoint &e) {
                const auto of = e.CorpseOwners().find(npc);
                return of == e.CorpseOwners().end() ? std::string{"no corpse"}
                                                    : std::format("player {}'s corpse", of->second);
              };
              apart += std::format(
                  " {}:{} shows a body its owner let go ({} there, {}{} on the other, {}, epochs "
                  "{}/{} and {}/{})",
                  npc, shows == h ? "host" : "guest", corpse(*shows), corpse(*other),
                  other->SharedNpcs().contains(npc) ? ", in its record" : "",
                  h->Links().Linked(hostId, guestId) ? "linked" : "apart", h->WorldEpoch(),
                  h->HostEpoch(), g->WorldEpoch(), g->HostEpoch());
            }
            continue;
          }
          if (std::string_view{outcome(it->second)} != outcome(shown))
            apart += std::format(" {}:{} on its owner, {} on the {}", npc, outcome(it->second),
                                 outcome(shown), viewer == &host.Seen() ? "host" : "guest");
        }
      m_detail["the NPCs' outcomes"] = apart;
      Expect("the NPCs' outcomes", apart.empty(), nowUs);
    }
    // Regions (regions.md): one owner per NPC at every moment, a hand-over
    // included (the giver lets go before the receiver wakes it up), and no
    // NPC that nobody runs or that the session gives to another.
    if (const auto *hw = host.World(), *gw = guest.World(); hw && gw) {
      std::string twice;
      for (const auto &[npc, ours] : gw->Npcs())
        if (ours.Alive() && hw->Runs(npc) && hw->Npcs().at(npc).Alive())
          twice += std::format(" {}", npc);
      if (!twice.empty() && !m_told.contains("twice")) {
        m_told.insert("twice");
        m_findings.push_back("sim-check: both games run npc(s)" + twice + " at once");
      }
      std::string orphans;
      for (const auto &[npc, spawn] : h->SharedNpcs()) {
        const auto owner = h->NpcOwner(npc);
        const auto *world = owner == hostId ? hw : owner == guestId ? gw : nullptr;
        if (world && !world->Runs(npc))
          orphans += std::format(" {}:player {}'s, not run", npc, owner);
      }
      for (const auto &[npc, ours] : gw->Npcs())
        if (ours.Alive() && h->NpcOwner(npc) != guestId)
          orphans += std::format(" {}:run by the guest, player {}'s", npc, h->NpcOwner(npc));
      m_detail["the NPCs' owners"] = orphans;
      Expect("the NPCs' owners", orphans.empty(), nowUs);
    }
    // The NPC domain of the digests (consistency.md), record by record: what
    // the guest shows as the host's record has it for that guest (NPCs of
    // the owners linked with it, their health, holds, owners, scales and
    // bosses; their vehicles, statuses, damage and chases).
    {
      std::string apart;
      const auto shownBy = [&](const Endpoint &e, p::PlayerId owner) {
        return owner != guestId && (&e == g || h->Links().Linked(owner, guestId));
      };
      std::set<p::NpcId> ids;
      for (const auto *e : {h, g})
        for (const auto &[npc, spawn] : e->SharedNpcs())
          if (shownBy(*e, e->NpcOwner(npc)))
            ids.insert(npc);
      const auto value = [](const auto &map, p::NpcId npc) {
        const auto it = map.find(npc);
        return it == map.end() ? std::nullopt : std::optional{it->second};
      };
      for (const auto npc : ids) {
        const bool inH = h->SharedNpcs().contains(npc) && shownBy(*h, h->NpcOwner(npc));
        const bool inG = g->SharedNpcs().contains(npc) && shownBy(*g, g->NpcOwner(npc));
        if (inH != inG) {
          apart += std::format(" npc {}:{}", npc, inH ? "host only" : "guest only");
          continue;
        }
        if (h->SharedNpcs().at(npc).record != g->SharedNpcs().at(npc).record)
          apart += std::format(" npc {}:record", npc);
        if (value(h->NpcHealths(), npc) != value(g->NpcHealths(), npc))
          apart += std::format(" npc {}:health", npc);
        if (value(h->NpcHolds(), npc) != value(g->NpcHolds(), npc))
          apart += std::format(" npc {}:hold", npc);
        if (h->NpcOwner(npc) != g->NpcOwner(npc))
          apart += std::format(" npc {}:owner", npc);
        if (value(h->BossStates(), npc) != value(g->BossStates(), npc))
          apart += std::format(" npc {}:boss", npc);
        const auto scale = [&](const Endpoint &e) {
          const auto it = e.NpcScales().find(npc);
          return it == e.NpcScales().end() || it->second.players <= 1 ? 1 : it->second.players;
        };
        if (scale(*h) != scale(*g))
          apart += std::format(" npc {}:scale {}/{}", npc, scale(*h), scale(*g));
      }
      const auto carShown = [&](const Endpoint &e, p::TrafficId car) {
        const auto owner = e.TrafficOwnerOf(car);
        return e.SharedTraffic().contains(car) && owner != guestId &&
               (&e == g || h->Links().Linked(owner, guestId));
      };
      std::set<p::TrafficId> cars;
      for (const auto *e : {h, g})
        for (const auto &[car, spawn] : e->SharedTraffic())
          if (carShown(*e, car))
            cars.insert(car);
      for (const auto car : cars) {
        if (carShown(*h, car) != carShown(*g, car)) {
          apart +=
              std::format(" car {:#x}:{}", car, carShown(*h, car) ? "host only" : "guest only");
          continue;
        }
        // (What the digest hashes of it: health and flags.)
        const auto status =
            [&](const Endpoint &e) -> std::optional<std::pair<float, std::uint16_t>> {
          const auto it = e.TrafficStatuses().find(car);
          const auto flags = e.SharedTraffic().at(car).flags & p::kTrafficStatusMask;
          if (it == e.TrafficStatuses().end() ||
              (it->second.health == 1.f && it->second.flags == flags))
            return std::nullopt; // as it was announced
          return std::pair{it->second.health, static_cast<std::uint16_t>(it->second.flags)};
        };
        if (const auto sh = status(*h), sg = status(*g); sh != sg)
          apart += std::format(" car {:#x}:status {}/{}", car,
                               sh ? std::format("{:.2f},{:#x}", sh->first, sh->second) : "none",
                               sg ? std::format("{:.2f},{:#x}", sg->first, sg->second) : "none");
        const auto chase = [&](const Endpoint &e) {
          const auto it = e.Chases().find(car);
          return it == e.Chases().end() ? std::nullopt : std::optional{it->second};
        };
        if (chase(*h) != chase(*g))
          apart += std::format(" car {:#x}:chase", car);
      }
      m_detail["the NPC domain the guest shows"] = apart;
      Expect("the NPC domain the guest shows", apart.empty(), nowUs);
    }
    // Listen in (scene-replay.md §14): what each listener holds of the
    // other's conversation is what its owner says, while the host counts it
    // in the audience, and nothing otherwise; nothing ever of a romance.
    // Linked and within 30 m of its staging it is in the audience; past
    // 60 m beyond its radius it is not.
    for (const auto &[owner, listener] : {std::pair{&host, &guest}, std::pair{&guest, &host}}) {
      const auto *o = owner->Wire();
      const auto *l = listener->Wire();
      const auto ownerId = o->You(), listenerId = l->You();
      const auto &talk = owner->Talker();
      const auto said = talk.Said();
      const auto heard = l->ListenHeard().find(ownerId);
      const bool holds = heard != l->ListenHeard().end();
      const bool audience = h->ListenAudience().Of(ownerId).contains(listenerId);
      const auto what =
          std::format("what the {} holds of the {}'s conversation",
                      listener == &host ? "host" : "guest", owner == &host ? "host" : "guest");
      std::string apart;
      if (talk.Private() && holds)
        apart = "a romance heard";
      else if (!said && holds)
        apart = std::format("play {} heard, none on", heard->second.play);
      else if (said && audience && !holds)
        apart = std::format("play {} not heard, in its audience", said->play);
      else if (said && !audience && holds)
        apart = std::format("play {} heard, not in its audience", said->play);
      else if (said && holds) {
        // Its cast as the listener shows it (the host names only those).
        std::vector<p::NpcId> cast, got;
        for (const auto &actor : said->actors)
          if (l->OwnsNpc(actor.npc) || l->ProxiedNpcs().contains(actor.npc))
            cast.push_back(actor.npc);
        for (const auto &actor : heard->second.actors)
          got.push_back(actor.npc);
        std::ranges::sort(cast);
        std::ranges::sort(got);
        if (heard->second.play != said->play || heard->second.scene != said->scene ||
            heard->second.flags != said->flags)
          apart = std::format("play {} heard as play {}", said->play, heard->second.play);
        else if (cast != got)
          apart =
              std::format("play {}'s cast {} of {} actor(s)", said->play, got.size(), cast.size());
      }
      const auto &ownerV = owner->V().Self();
      const auto &listenerV = listener->V().Self();
      if (said && apart.empty()) {
        const float metres = Distance(listenerV.position, said->anchor);
        const bool linked = h->Links().Linked(ownerId, listenerId);
        if (linked && metres < 30.f && !audience)
          apart = std::format("play {} not reaching a linked V {:.0f} m away", said->play, metres);
        if (metres > listen::kLeaveMetres + said->radius + 10.f && audience)
          apart = std::format("play {} reaching a V {:.0f} m away", said->play, metres);
      }
      if (talk.Private() && Distance(listenerV.position, ownerV.position) < listen::kSubtitleMetres)
        m_coverage.Hit("listen.private-near");
      m_detail[what] = apart;
      Expect(what, apart.empty(), nowUs);
      // Coverage: heard from its start, joined mid-scene, walked off.
      auto &seen = m_listens[ownerId];
      if (!said || seen.play != said->play)
        seen = {.play = said ? said->play : 0, .startUs = nowUs};
      if (said && holds && !seen.held) {
        seen.held = true;
        m_coverage.Hit(nowUs - seen.startUs > 3'000'000 ? "listen.came-mid" : "listen.from-start");
      } else if (said && !holds && seen.held && !audience) {
        seen.held = false;
        m_coverage.Hit("listen.walked-off");
      }
    }
    npcs("the NPCs' levels", [](const Endpoint &e) -> auto & { return e.NpcLevels(); });
    npcs("the NPCs' scales", [](const Endpoint &e) -> auto & { return e.NpcScales(); });
    npcs("the placed NPCs", [](const Endpoint &e) -> auto & { return e.PlacedNpcs(); });
    npcs("the NPC vendors", [](const Endpoint &e) -> auto & { return e.NpcVendors(); });
  }
  const std::vector<std::string> &Findings() const { return m_findings; }

private:
  void Expect(const std::string &what, bool same, std::uint64_t nowUs) {
    if (same || nowUs - m_joinedUs < m_graceUs) {
      m_since.erase(what);
      return;
    }
    const auto [it, fresh] = m_since.try_emplace(what, nowUs);
    if (nowUs - it->second < m_graceUs || m_told.contains(what))
      return;
    m_told.insert(what);
    const auto detail = m_detail.find(what);
    m_findings.push_back(std::format("sim-check: the two games differ on {} for {:.1f} s{}", what,
                                     static_cast<double>(nowUs - it->second) / 1e6,
                                     detail == m_detail.end() ? "" : " (" + detail->second + ")"));
  }

  std::uint64_t m_graceUs, m_nextUs{}, m_joinedUs{};
  Coverage &m_coverage;
  struct Listening {
    std::uint32_t play{};
    std::uint64_t startUs{};
    bool held{};
  };
  std::map<p::PlayerId, Listening> m_listens; // by the scene's owner
  std::map<std::string, std::uint64_t> m_since;
  std::set<std::string> m_told;
  std::vector<std::string> m_findings;
  std::map<std::string, std::string> m_detail;
};
} // namespace

PairResult RunPair(const PairOptions &options, Coverage &coverage) {
  PairResult result;
  const auto prefixed = [&](std::string prefix) -> std::function<void(const std::string &)> {
    if (!options.log)
      return {};
    return [&, prefix](const std::string &line) { options.log(prefix + line); };
  };
  Game host({.host = true,
             .persona = options.hostPersona,
             .seed = options.seed,
             .port = 0,
             .timing = options.timing,
             .storyFile = options.storyFile,
             .playDir = options.playDir,
             .pace = options.pace,
             .log = prefixed("host: "),
             .traceFile = options.traceDir.empty() ? std::filesystem::path{}
                                                   : options.traceDir / "host.ttrace",
             .wire = options.wire,
             .legacyWire = options.hostLegacy},
            coverage);
  std::string error;
  if (!host.Start(error)) {
    result.findings.push_back("sim-check: the host did not start: " + error);
    ++result.checkFailures;
    return result;
  }
  Game guest({.host = false,
              .persona = options.guestPersona,
              .seed = options.seed * 7919 + 1,
              .address = "127.0.0.1",
              .port = host.Port(),
              .timing = options.timing,
              .playDir = options.playDir,
              .pace = options.pace,
              .log = prefixed("guest: "),
              .traceFile = options.traceDir.empty() ? std::filesystem::path{}
                                                    : options.traceDir / "guest.ttrace",
              .wire = options.wire,
              .legacyWire = options.guestLegacy},
             coverage);
  if (!guest.Start(error)) {
    result.findings.push_back("sim-check: the guest did not start: " + error);
    ++result.checkFailures;
    return result;
  }
  const auto end =
      std::chrono::steady_clock::now() + std::chrono::duration<double>(options.seconds);
  PairCheck check(options.pace, coverage);
  while (std::chrono::steady_clock::now() < end && !g_stop) {
    host.Step(1ms);
    guest.Step(1ms);
    result.joined = result.joined || (guest.Joined() && host.Others());
    check.Tick(host, guest, net::NowUs());
  }
  for (const auto &finding : check.Findings()) {
    result.findings.push_back(finding);
    ++result.checkFailures;
    if (options.log)
      options.log("pair: " + finding);
  }
  guest.Stop();
  // The host hears the goodbye before it goes.
  for (int i = 0; i < 20; ++i)
    host.Step(2ms);
  host.Stop();
  if (options.log) {
    options.log("host: " + host.Summary());
    options.log("guest: " + guest.Summary());
  }
  result.violations = host.Violations() + guest.Violations();
  result.hints = host.Hints() + guest.Hints();
  // (The pair's own findings, counted above, are failed checks too.)
  result.checkFailures += host.CheckFailures() + guest.CheckFailures();
  result.guestSessions = guest.Sessions();
  for (const auto *game : {&host, &guest}) {
    for (const auto &[rule, count] : game->Rules())
      result.rules[rule] += count;
    for (const auto &[what, count] : game->Soak())
      result.soak[(game == &host ? "host: " : "guest: ") + what] += count;
    const auto findings = game->Findings();
    result.findings.insert(result.findings.end(), findings.begin(), findings.end());
  }
  return result;
}

// ---- A party: a host and up to three guests (sim.md, "A party") ----
namespace {
// The networks a party's games play through (sim-fuzz --players).
const std::pair<const char *, net::LinkShape> kPartyLinks[] = {
    {"clean", {}},
    {"wifi", {.latencyMs = 15, .jitterMs = 10, .loss = 0.01f}},
    {"far", {.latencyMs = 120, .jitterMs = 25}},
    {"bad", {.latencyMs = 60, .jitterMs = 40, .loss = 0.06f, .reorder = 0.03f, .burst = 3.f}},
};

// The NPC domain of the digests (consistency.md), record by record: what a
// guest shows as the host's record has it for that guest (the NPCs of the
// owners linked with it, their health, holds, owners, scales and bosses;
// their vehicles, statuses and chases). Each difference names the guest's
// copy where it has a value (LastingDifferences); none: the same.
std::vector<std::string> NpcDomainApart(const Endpoint &h, const Endpoint &g) {
  const auto guestId = g.You();
  std::vector<std::string> apart;
  const auto shownBy = [&](const Endpoint &e, p::PlayerId owner) {
    return owner != guestId && (&e == &g || h.Links().Linked(owner, guestId));
  };
  std::set<p::NpcId> ids;
  for (const auto *e : {&h, &g})
    for (const auto &[npc, spawn] : e->SharedNpcs())
      if (shownBy(*e, e->NpcOwner(npc)))
        ids.insert(npc);
  const auto value = [](const auto &map, p::NpcId npc) {
    const auto it = map.find(npc);
    return it == map.end() ? std::nullopt : std::optional{it->second};
  };
  for (const auto npc : ids) {
    const bool inH = h.SharedNpcs().contains(npc) && shownBy(h, h.NpcOwner(npc));
    const bool inG = g.SharedNpcs().contains(npc) && shownBy(g, g.NpcOwner(npc));
    if (inH != inG) {
      apart.push_back(std::format("npc {}:{} (player {}'s)", npc, inH ? "host only" : "guest only",
                                  inH ? h.NpcOwner(npc) : g.NpcOwner(npc)));
      continue;
    }
    if (const auto here = g.SharedNpcs().at(npc).record; h.SharedNpcs().at(npc).record != here)
      apart.push_back(std::format("npc {}:record {:#x} here", npc, here));
    if (const auto here = value(g.NpcHealths(), npc); value(h.NpcHealths(), npc) != here)
      apart.push_back(std::format("npc {}:health {} here", npc,
                                  here ? std::format("{:.3f},{:#x}", here->health, here->flags)
                                       : std::string{"none"}));
    if (const auto here = value(g.NpcHolds(), npc); value(h.NpcHolds(), npc) != here)
      apart.push_back(
          std::format("npc {}:hold {} here", npc,
                      here ? std::format("{},{}", here->player, static_cast<int>(here->how))
                           : std::string{"none"}));
    if (h.NpcOwner(npc) != g.NpcOwner(npc))
      apart.push_back(std::format("npc {}:owner {}/{}", npc, h.NpcOwner(npc), g.NpcOwner(npc)));
    if (const auto here = value(g.BossStates(), npc); value(h.BossStates(), npc) != here)
      apart.push_back(std::format(
          "npc {}:boss {} here", npc,
          here ? std::format("{:.3f},{},{}", here->health, here->effects.size(), here->spots.size())
               : std::string{"none"}));
  }
  const auto carShown = [&](const Endpoint &e, p::TrafficId car) {
    const auto owner = e.TrafficOwnerOf(car);
    return e.SharedTraffic().contains(car) && owner != guestId &&
           (&e == &g || h.Links().Linked(owner, guestId));
  };
  std::set<p::TrafficId> cars;
  for (const auto *e : {&h, &g})
    for (const auto &[car, spawn] : e->SharedTraffic())
      if (carShown(*e, car))
        cars.insert(car);
  for (const auto car : cars) {
    if (carShown(h, car) != carShown(g, car)) {
      apart.push_back(
          std::format("car {:#x}:{}", car, carShown(h, car) ? "host only" : "guest only"));
      continue;
    }
    const auto chase = [&](const Endpoint &e) {
      const auto it = e.Chases().find(car);
      return it == e.Chases().end() ? std::nullopt : std::optional{it->second};
    };
    if (const auto here = chase(g); chase(h) != here)
      apart.push_back(std::format("car {:#x}:chase {} here", car,
                                  here ? std::format("{},{:#x}", here->target, here->flags)
                                       : std::string{"none"}));
  }
  return apart;
}

// What a party must agree on, with the pair's graces: each guest against
// the host as the golden traces' pairs are (EndpointRecords), every V's life
// and presence on every game, the NPC domain each guest shows, one game per
// NPC across all the worlds at every moment, and each guest's link (the
// busiest 5 s each way; over the budget of netcode.md at the game's own
// pace, a failed check).
class PartyCheck {
public:
  explicit PartyCheck(float pace, std::function<void(const std::string &)> say = {})
      : m_pace(pace),
        m_graceUs(static_cast<std::uint64_t>(8'000'000 / std::max(pace, 1.f)) + 4'000'000),
        m_say(std::move(say)) {}

  // games[0] hosts (nullptr: nobody hosts now), the rest are the guests
  // (nullptr: not started yet).
  void Tick(const std::vector<const Game *> &games, std::uint64_t nowUs) {
    if (nowUs < m_nextUs)
      return;
    m_nextUs = nowUs + 250'000;
    const auto *host = games.empty() ? nullptr : games.front();
    const auto *h = host ? host->Wire() : nullptr;
    if (!h || !h->IsJoined()) {
      m_since.clear();
      m_joinedUs.clear();
      m_links.clear();
      m_roster.clear();
      m_twice.clear();
      m_trails.clear();
      m_domains.clear();
      return;
    }
    const auto hostId = h->You();
    // The games in the session now, by player. (Not one the host keeps the
    // place of alone: its line gone, it has yet to learn that the session is
    // over for it, and runs what the host's game took over: --storm, seed
    // 33013.)
    std::map<p::PlayerId, const Game *> in{{hostId, host}};
    for (std::size_t i = 1; i < games.size(); ++i) {
      const auto *g = games[i] ? games[i]->Wire() : nullptr;
      if (g && g->IsJoined() && h->Players().contains(g->You()) && !h->IsAway(g->You()))
        in[g->You()] = games[i];
    }
    // Whoever comes or goes, the session's own records heal again.
    std::set<p::PlayerId> roster;
    for (const auto &[player, game] : in)
      roster.insert(player);
    if (roster != m_roster) {
      m_roster = roster;
      m_joinedUs["the session"] = nowUs;
    }
    m_touched.clear();
    const auto lifeOf = [](const Endpoint &e, p::PlayerId player) {
      const auto it = e.Lives().find(player);
      return it == e.Lives().end() ? p::Life::Up : it->second.life;
    };
    for (std::size_t i = 1; i < games.size(); ++i) {
      const auto who = std::format("guest {}", i);
      const auto *g = games[i] ? games[i]->Wire() : nullptr;
      if (!g || !g->IsJoined() || !in.contains(g->You())) {
        m_joinedUs.erase(who);
        m_links.erase(who);
        m_domains.erase(who);
        continue;
      }
      m_joinedUs.try_emplace(who, nowUs);
      // (The players' presence: below, a word on its way told from one lost;
      // of two that change twice a second over a line losing 15 %, one was on
      // its way at every look for 6 s: --storm, seed 30027.)
      for (const auto &[what, same] : EndpointRecords(*h, *g))
        if (what != "the players' presence")
          Expect(who, what, same, {}, nowUs);
      std::string lives;
      for (const auto &[player, game] : in)
        if (lifeOf(*h, player) != lifeOf(*g, player))
          lives += std::format(" player {}:{} on the host, {} here", player,
                               static_cast<int>(lifeOf(*h, player)),
                               static_cast<int>(lifeOf(*g, player)));
      Expect(who, "the players' lives", lives.empty(), lives, nowUs);
      ExpectLasting(who, "the NPC domain it shows", NpcDomainApart(*h, *g), nowUs);
      Bandwidth(who, *games[i], in.size() - 1, nowUs);
    }
    // Each V's presence, as its own game keeps it, on every other game: the
    // same, or its owner's last but one while the next is on its way
    // (PresenceTrail).
    std::erase_if(m_trails, [&](const auto &entry) {
      const auto game = in.find(entry.first);
      return game == in.end() || game->second != entry.second.game ||
             game->second->Sessions() != entry.second.sessions;
    });
    for (const auto &[owner, game] : in) {
      const auto &mine = game->Wire()->Presences();
      const auto own = mine.find(owner);
      if (own == mine.end())
        continue; // its endpoint does not keep its own
      const OwnTrail fresh{.game = game, .sessions = game->Sessions()};
      auto &trail = m_trails.try_emplace(owner, fresh).first->second.trail;
      trail.Saw(own->second.revision, nowUs);
      for (std::size_t i = 0; i < games.size(); ++i) {
        const auto *e = games[i] ? games[i]->Wire() : nullptr;
        if (!e || !e->IsJoined() || !in.contains(e->You()) || e->You() == owner)
          continue;
        const auto got = e->Presences().find(owner);
        const bool known = got != e->Presences().end();
        const bool coming = known && got->second.revision < own->second.revision &&
                            trail.InFlight(got->second.revision, nowUs, m_graceUs);
        Expect(i == 0 ? std::string{"the session"} : std::format("guest {}", i),
               std::format("player {}'s presence", owner),
               (known && got->second == own->second) || coming, {}, nowUs);
      }
    }
    // Regions (regions.md): one game per NPC at every moment, whoever hands
    // what to whom, and no NPC that nobody runs or that the session's record
    // gives to another game.
    std::map<p::NpcId, std::pair<p::PlayerId, const Game *>> runner;
    std::string twice;
    std::set<p::NpcId> twiceNow;
    for (const auto &[player, game] : in)
      if (const auto *world = game->World())
        for (const auto &[npc, ours] : world->Npcs())
          if (ours.Alive()) {
            const auto [it, fresh] = runner.try_emplace(npc, player, game);
            if (fresh)
              continue;
            // (Who each record names: the host's, the first runner's, the
            // second's; a rare race in CI, seed 6004, left no other trace.)
            const auto who =
                std::format("{} (players {} and {}; owner by the host {}, by them {} "
                            "and {})",
                            npc, it->second.first, player, h->NpcOwner(npc),
                            it->second.second->Wire()->NpcOwner(npc), game->Wire()->NpcOwner(npc));
            twice += " " + who;
            twiceNow.insert(npc);
            // The seed's log: when each began and how long it lasted.
            if (m_twice.try_emplace(npc, nowUs).second && m_say)
              m_say("party: twice: npc " + who);
          }
    for (auto it = m_twice.begin(); it != m_twice.end();) {
      if (twiceNow.contains(it->first)) {
        ++it;
        continue;
      }
      if (m_say)
        m_say(std::format("party: twice over: npc {} after {:.2f} s", it->first,
                          static_cast<double>(nowUs - it->second) / 1e6));
      it = m_twice.erase(it);
    }
    if (!twice.empty() && m_told.insert("twice").second)
      m_findings.push_back("sim-check: party: two games run npc(s)" + twice + " at once");
    std::string orphans;
    for (const auto &[npc, spawn] : h->SharedNpcs()) {
      const auto owner = h->NpcOwner(npc);
      const auto game = in.find(owner);
      if (game != in.end() && game->second->World() && !game->second->World()->Runs(npc))
        orphans += std::format(" {}:player {}'s, not run", npc, owner);
    }
    for (const auto &[npc, run] : runner)
      if (h->NpcOwner(npc) != run.first)
        orphans +=
            std::format(" {}:run by player {}, player {}'s", npc, run.first, h->NpcOwner(npc));
    Expect("the session", "the NPCs' owners", orphans.empty(), orphans, nowUs);
    // What was not looked at this round (its player left) starts again.
    std::erase_if(m_since, [&](const auto &entry) { return !m_touched.contains(entry.first); });
  }
  // The host's line is gone (--storm): what a guest still in the session shows
  // is as old as the cut, longer than the graces. They count from its end.
  void Cut(std::uint64_t nowUs) { m_joinedUs["the session"] = nowUs; }
  const std::vector<std::string> &Findings() const { return m_findings; }
  double UpKbps() const { return m_upKbps; }
  double DownKbps() const { return m_downKbps; }

private:
  void Expect(const std::string &who, const std::string &what, bool same, const std::string &detail,
              std::uint64_t nowUs) {
    const auto key = who + ": " + what;
    m_touched.insert(key);
    const auto joined = m_joinedUs.find(who);
    const auto session = m_joinedUs.find("the session");
    if (same || (joined != m_joinedUs.end() && nowUs - joined->second < m_graceUs) ||
        (session != m_joinedUs.end() && nowUs - session->second < m_graceUs)) {
      m_since.erase(key);
      return;
    }
    const auto [it, fresh] = m_since.try_emplace(key, nowUs);
    if (nowUs - it->second < m_graceUs || !m_told.insert(key).second)
      return;
    m_findings.push_back(std::format("sim-check: party: {} differs for {:.1f} s{}", key,
                                     static_cast<double>(nowUs - it->second) / 1e6,
                                     detail.empty() ? "" : " (" + detail + ")"));
  }

  // A domain record by record: one same difference past the grace is a
  // failed check, a run of others each healed in time is not
  // (LastingDifferences).
  void ExpectLasting(const std::string &who, const std::string &what,
                     const std::vector<std::string> &differences, std::uint64_t nowUs) {
    const auto key = who + ": " + what;
    auto &seen = m_domains[who];
    const auto joined = m_joinedUs.find(who);
    const auto session = m_joinedUs.find("the session");
    if ((joined != m_joinedUs.end() && nowUs - joined->second < m_graceUs) ||
        (session != m_joinedUs.end() && nowUs - session->second < m_graceUs)) {
      seen.Clear();
      return;
    }
    seen.Saw(differences, nowUs);
    const auto lasting = seen.Lasting(nowUs, m_graceUs);
    if (lasting.empty() || !m_told.insert(key).second)
      return;
    std::string detail;
    for (const auto &difference : lasting)
      detail += " " + difference;
    m_findings.push_back(std::format("sim-check: party: {} differs for {:.1f} s ({})", key,
                                     static_cast<double>(seen.Oldest(nowUs)) / 1e6, detail));
  }

  // A guest's link over 5 s (netcode.md: 256 kbit/s each way for a pair, a
  // fight's NPCs half as much again down, each further player a V more).
  void Bandwidth(const std::string &who, const Game &game, std::size_t others,
                 std::uint64_t nowUs) {
    auto &link = m_links[who];
    const auto traffic = game.Wire()->Traffic();
    if (link.sessions != game.Sessions() || link.others != others) {
      link = Link{.sessions = game.Sessions(), .others = others, .fromUs = nowUs, .from = traffic};
      return;
    }
    if (nowUs - link.fromUs < 5 * kSecond)
      return;
    const double seconds = static_cast<double>(nowUs - link.fromUs) / 1e6;
    const auto delta = traffic - link.from;
    const double up = net::WireKbps(delta, net::kSent, seconds);
    const double down = net::WireKbps(delta, net::kReceived, seconds);
    m_upKbps = std::max(m_upKbps, up);
    m_downKbps = std::max(m_downKbps, down);
    const double downBudget =
        384. + 256. * static_cast<double>(std::max<std::size_t>(others, 1) - 1);
    // (Faster than the game's pace, the goals' own messages come faster too.)
    if (m_pace <= 1.f && (up > 256. || down > downBudget) && m_told.insert(who + " link").second)
      m_findings.push_back(std::format(
          "sim-check: party: {}'s link over {:.0f} s with {} other player(s): up {:.0f} kbit/s "
          "(budget 256), down {:.0f} (budget {:.0f}): {}",
          who, seconds, others, up, down, downBudget, net::Summary(delta, seconds, 5)));
    link.fromUs = nowUs;
    link.from = traffic;
  }

  float m_pace;
  std::uint64_t m_graceUs, m_nextUs{};
  std::function<void(const std::string &)> m_say; // the seed's log
  std::map<p::NpcId, std::uint64_t> m_twice;      // run by two games, since when
  struct Link {
    std::uint32_t sessions{};
    std::size_t others{};
    std::uint64_t fromUs{};
    net::Traffic from;
  };
  std::map<std::string, Link> m_links;
  // Each V's own presence revisions, for the game and session that keeps it.
  struct OwnTrail {
    const Game *game{};
    std::uint32_t sessions{};
    PresenceTrail trail;
  };
  std::map<p::PlayerId, OwnTrail> m_trails;
  std::map<std::string, LastingDifferences> m_domains; // each guest's NPC domain
  std::map<std::string, std::uint64_t> m_joinedUs, m_since;
  std::set<p::PlayerId> m_roster;
  std::set<std::string> m_told, m_touched;
  std::vector<std::string> m_findings;
  double m_upKbps{}, m_downKbps{};
};
} // namespace

namespace {
// A port for a host that quits and hosts again on it: below the ones the
// system gives to sockets that ask for any (32768 up on Linux), or a guest's
// new socket, or another shard's, may have it by then (--storm, seed 33012).
std::uint16_t HostPort(std::uint64_t seed, int attempt) {
  constexpr std::uint64_t kFirst = 12'000, kCount = 20'000;
  return static_cast<std::uint16_t>(
      kFirst + (seed * 7919 + static_cast<std::uint64_t>(attempt) * 131) % kCount);
}
} // namespace

PartyResult RunParty(const PartyOptions &options, Coverage &coverage) {
  PartyResult result;
  auto personas = options.personas;
  if (personas.size() < 2)
    personas.resize(2, "companion");
  if (personas.size() > 4)
    personas.resize(4);
  const auto guestCount = personas.size() - 1;
  const auto say = [&](const std::string &line) {
    if (options.log)
      options.log(line);
  };
  const auto prefixed = [&](std::string prefix) -> std::function<void(const std::string &)> {
    if (!options.log)
      return {};
    return [&, prefix](const std::string &line) { options.log(prefix + line); };
  };
  const auto optionsOf = [&](std::size_t index, std::uint64_t seed, std::uint16_t port,
                             bool again = false) {
    GameOptions game;
    game.host = index == 0;
    game.persona = personas[index];
    game.seed = seed;
    game.port = port;
    game.timing = options.timing;
    game.playDir = options.playDir;
    game.pace = options.pace;
    game.log = prefixed(index == 0 ? std::string{"host: "} : std::format("guest {}: ", index));
    if (index < options.links.size())
      game.link = options.links[index];
    game.wire = options.wire;
    game.legacyWire = index < options.legacy.size() && options.legacy[index];
    if (!options.traceDir.empty())
      game.traceFile = options.traceDir / (index == 0 ? (again ? std::string{"host-again.ttrace"}
                                                               : std::string{"host.ttrace"})
                                                      : std::format("guest-{}.ttrace", index));
    return game;
  };
  const auto fail = [&](const std::string &what) {
    result.findings.push_back("sim-check: party: " + what);
    ++result.checkFailures;
    say("party: " + what);
  };
  // A game that is done with: what its referees and its own checks found.
  const auto collect = [&](const Game &game, bool host) {
    result.violations += game.Violations();
    result.hints += game.Hints();
    result.checkFailures += game.CheckFailures();
    for (const auto &[rule, count] : game.Rules())
      result.rules[rule] += count;
    for (const auto &[what, count] : game.Soak())
      result.soak[(host ? "host: " : "guest: ") + what] += count;
    const auto findings = game.Findings();
    result.findings.insert(result.findings.end(), findings.begin(), findings.end());
    say(game.Summary());
  };

  std::string error;
  std::unique_ptr<Game> host;
  for (int attempt = 0; attempt < 32; ++attempt) {
    host = std::make_unique<Game>(optionsOf(0, options.seed, HostPort(options.seed, attempt)),
                                  coverage);
    if (host->Start(error))
      break;
    host.reset(); // someone has that port: the next
  }
  if (!host) {
    fail("the host did not start: " + error);
    return result;
  }
  const auto port = host->Port();
  std::vector<std::unique_ptr<Game>> guests(guestCount);
  std::vector<bool> joined(guestCount), back(guestCount);
  const auto began = std::chrono::steady_clock::now();
  const auto elapsed = [&] {
    return std::chrono::duration<double>(std::chrono::steady_clock::now() - began).count();
  };
  PartyCheck check(options.pace, options.log);
  bool quit = false, hostAgain = false;
  double hostBackAt = 0.;
  std::vector<bool> loaded(guestCount + 1);
  std::optional<double> cutUntil;
  bool cutOver = false, cutDropped = false;
  std::uint32_t cutSession = 0;
  std::optional<double> hostLoadedAt;
  std::vector<double> startedAt(guestCount, -1.), joinedAt(guestCount, -1.);
  // The storm: until when, each guest's session and id as it began.
  std::optional<double> stormUntil;
  bool stormOver = false;
  std::vector<std::uint32_t> sessionsAtStorm(guestCount);
  std::vector<p::PlayerId> idAtStorm(guestCount);
  std::vector<bool> lostInStorm(guestCount), backFromStorm(guestCount);
  // Each guest's sessions when the host quit: one still in the old session
  // (its goodbye lost, the timeout not yet over) may bear the id the new
  // session gave another (sim-fuzz --players 4, seed 604023: its old world's
  // NPCs counted as the new session's player 3 running the new host's).
  std::vector<std::uint32_t> sessionsAtQuit(guestCount);
  // A guest still knocking when the host quit (its connection made, no
  // Welcome yet) and not welcomed by the time the host hosts again: that
  // same connection is welcomed by the new host (its Hello said again), of
  // the new session with no new Start (sim-fuzz --players 3, seeds 604119
  // and 604146: guests back at once, counted as never back).
  std::vector<bool> knockingAtQuit(guestCount);
  // The game of another release: its Hello says the protocol before ours.
  const auto oldProtocol = static_cast<std::uint16_t>(p::kProtocolVersion - 1);
  std::unique_ptr<Endpoint> stranger;
  bool strangerDone = !options.stranger;
  double strangerSince = 0.;

  // A host that hosted again waits a while past the end for its guests: one
  // that never heard its Bye (lost on its link) learns from the timeout
  // (5 s) and joins again 2 to 4 s later, over its own link.
  constexpr double kBackWithin = 20.;
  const auto waitingForGuests = [&] {
    if (!hostAgain || elapsed() >= hostBackAt + kBackWithin)
      return false;
    for (std::size_t i = 0; i < guestCount; ++i)
      if (guests[i] && !back[i])
        return true;
    return false;
  };
  // A guest's link passes nothing, or does again: every referee is told.
  const auto cutLink = [&](Game &guest, bool cut) {
    guest.CutLink(cut);
    if (host)
      host->NoteCut(cut);
    for (const auto &other : guests)
      if (other)
        other->NoteCut(cut);
  };
  while ((elapsed() < options.seconds || waitingForGuests()) && !g_stop) {
    const double t = elapsed();
    for (std::size_t i = 0; i < guestCount; ++i) {
      const double at =
          (i < options.joinAt.size() ? options.joinAt[i] : 0.15 * static_cast<double>(i)) *
          options.seconds;
      if (guests[i] || t < at)
        continue;
      guests[i] = std::make_unique<Game>(
          optionsOf(i + 1, options.seed * 7919 + 1 + 104'729 * i, port), coverage);
      startedAt[i] = t;
      if (!guests[i]->Start(error))
        fail(std::format("guest {} did not start: {}", i + 1, error));
      if (stormUntil && !stormOver) // (told as the others were)
        cutLink(*guests[i], true);
    }
    if (options.hostQuitsAt > 0. && !quit && host && t >= options.hostQuitsAt * options.seconds) {
      quit = true;
      say("party: the host quits");
      host->Stop("the host quits");
      collect(*host, true);
      host.reset();
      hostBackAt = t + 2.;
      for (std::size_t i = 0; i < guestCount; ++i) {
        sessionsAtQuit[i] = guests[i] ? guests[i]->Sessions() : 0;
        knockingAtQuit[i] = guests[i] && guests[i]->Wire() && !guests[i]->Joined();
      }
    }
    if (!host && t >= hostBackAt) {
      host = std::make_unique<Game>(optionsOf(0, options.seed + 15'485'863, port, true), coverage);
      if (!host->Start(error)) {
        fail("the host could not host again: " + error);
        host.reset();
        break;
      }
      hostAgain = true;
      // (A Welcome the old host sent as it quit has landed by now: one
      // still unwelcomed knocks on the new host.)
      for (std::size_t i = 0; i < guestCount; ++i)
        if (knockingAtQuit[i] && guests[i] && guests[i]->Wire() && !guests[i]->Joined() &&
            guests[i]->Sessions() == sessionsAtQuit[i] && sessionsAtQuit[i] > 0)
          --sessionsAtQuit[i];
      say("party: the host hosts again");
    }
    // A game loads a save of its own inside the session, once.
    for (std::size_t i = 0; i < options.loadsAt.size() && i <= guestCount; ++i) {
      auto *game = i == 0 ? host.get() : guests[i - 1].get();
      if (options.loadsAt[i] <= 0. || loaded[i] || !game ||
          t < options.loadsAt[i] * options.seconds)
        continue;
      if (!game->Joined())
        continue; // not in the session yet: when it is
      loaded[i] = true;
      if (i == 0)
        hostLoadedAt = t;
      say(i == 0 ? std::string{"party: the host loads a save"}
                 : std::format("party: guest {} loads a save", i));
      game->LoadSave();
    }
    // One guest's link passes nothing for a while.
    if (const std::size_t i = options.cutGuest - 1;
        options.cutAt > 0. && i < guestCount && guests[i]) {
      if (!cutUntil && t >= options.cutAt * options.seconds && host && guests[i]->Joined()) {
        cutUntil = t + options.cutSeconds;
        cutSession = guests[i]->Sessions();
        say(std::format("party: guest {}'s link cut", i + 1));
        cutLink(*guests[i], true);
      } else if (cutUntil && !cutOver && t >= *cutUntil) {
        cutOver = true;
        say(std::format("party: guest {}'s link back", i + 1));
        cutLink(*guests[i], false);
      }
    }
    if (options.stormAt > 0. && !stormUntil && t >= options.stormAt * options.seconds) {
      stormUntil = t + options.stormSeconds;
      say("party: the host's line is gone");
      for (std::size_t i = 0; i < guestCount; ++i)
        if (guests[i]) {
          sessionsAtStorm[i] = guests[i]->Sessions();
          idAtStorm[i] = guests[i]->Joined() ? guests[i]->Wire()->You() : p::PlayerId{};
          cutLink(*guests[i], true);
        }
    } else if (stormUntil && !stormOver && t >= *stormUntil) {
      stormOver = true;
      say("party: the host's line is back");
      for (auto &guest : guests)
        if (guest)
          cutLink(*guest, false);
    }
    if (host)
      host->Step(1ms);
    std::vector<const Game *> games{host.get()};
    for (std::size_t i = 0; i < guestCount; ++i) {
      const bool current = guests[i] && (!hostAgain || guests[i]->Sessions() > sessionsAtQuit[i]);
      if (guests[i]) {
        guests[i]->Step(1ms);
        const bool in = host && current && guests[i]->Joined() && guests[i]->Wire() &&
                        host->Wire() && host->Wire()->Players().contains(guests[i]->Wire()->You());
        if (in && !joined[i])
          joinedAt[i] = t;
        joined[i] = joined[i] || in;
        back[i] = back[i] || (in && hostAgain);
        if (stormUntil && idAtStorm[i] != 0 && guests[i]->Sessions() > sessionsAtStorm[i])
          lostInStorm[i] = true;
        if (in && stormOver && !host->Wire()->IsAway(guests[i]->Wire()->You()) &&
            !backFromStorm[i]) {
          backFromStorm[i] = true;
          // Its place was kept: the same player. (A chaos guest leaves for good
          // by itself, a new host gives new ids.)
          const auto id = guests[i]->Wire()->You();
          if (!quit && options.timing.grace.count() > 0 && idAtStorm[i] != 0 && lostInStorm[i] &&
              guests[i]->Sessions() == sessionsAtStorm[i] + 1 && personas[i + 1] != "chaos" &&
              id != idAtStorm[i])
            fail(
                std::format("guest {} was player {} and came back as {}", i + 1, idAtStorm[i], id));
        }
      }
      games.push_back(current ? guests[i].get() : nullptr);
    }
    // Back within the timeout, it stays (session.md, "Liveness"): its game
    // plays on in the session it was cut in, and the host has it.
    if (const auto *cut = options.cutAt > 0. ? guests[options.cutGuest - 1].get() : nullptr;
        cut && cutOver && !cutDropped && !quit && host && host->Wire() && t < *cutUntil + 3. &&
        cut->Wire() && cut->Joined() && cut->Sessions() == cutSession) {
      const auto you = cut->Wire()->You();
      if (!host->Wire()->Players().contains(you) || host->Wire()->IsAway(you)) {
        cutDropped = true;
        fail(std::format("guest {} was dropped, its link back after {:.1f} s", options.cutGuest,
                         options.cutSeconds));
      }
    }
    if (stormUntil && !stormOver)
      check.Cut(net::NowUs());
    check.Tick(games, net::NowUs());
    // A game one protocol behind knocks, once somebody plays: refused in
    // words, the session none the worse.
    if (!strangerDone && !stranger && host && host->Others() && t >= options.seconds / 3. &&
        !quit) {
      stranger = Endpoint::Join({.name = "old-release", .protocol = oldProtocol}, "127.0.0.1", port,
                                error);
      strangerSince = t;
      if (!stranger) {
        fail("the game of another release could not start: " + error);
        strangerDone = true;
      }
    }
    if (stranger) {
      for (const auto &event : stranger->Update(0ms))
        if (const auto *ended = std::get_if<events::Ended>(&event))
          result.refusal = ended->reason;
      if (result.refusal || t - strangerSince > 8.) {
        const auto words = "refused: " + compat::RefusalForGuest(oldProtocol);
        if (!result.refusal)
          fail(std::format("a game of protocol {} was neither let in nor refused in 8 s",
                           oldProtocol));
        else if (*result.refusal != words)
          fail(std::format("a game of protocol {} was told \"{}\", not \"{}\"", oldProtocol,
                           *result.refusal, words));
        else
          say("party: the game of another release was refused in words");
        stranger.reset();
        strangerDone = true;
      }
    }
  }
  for (const auto &finding : check.Findings()) {
    result.findings.push_back(finding);
    ++result.checkFailures;
    say("party: " + finding);
  }
  // Each guest in, and back after the host: a failure says so in words (the
  // fuzz workflow fails a shard on a finding it does not know; a seed that
  // failed on this alone once passed it, seed 4023).
  for (std::size_t i = 0; i < guestCount; ++i) {
    if (!guests[i])
      fail(std::format("guest {} ({}) never started", i + 1, personas[i + 1]));
    else if (!joined[i])
      fail(std::format("guest {} ({}) never joined", i + 1, personas[i + 1]));
    else if (hostAgain && !back[i])
      fail(std::format("guest {} ({}) was not back {:.0f} s after the host hosted again", i + 1,
                       personas[i + 1], kBackWithin));
  }
  for (std::size_t i = 0; i < guestCount && stormOver; ++i) {
    result.stormLost += lostInStorm[i] ? 1 : 0;
    result.stormBack += backFromStorm[i] ? 1 : 0;
    if (!backFromStorm[i])
      fail(std::format("guest {} ({}) was not in the session again after the host's line was back",
                       i + 1, personas[i + 1]));
  }
  if (hostLoadedAt) {
    constexpr double kMetS = PartyResult::kMetS;
    result.loadMetCut = cutUntil && *hostLoadedAt >= *cutUntil - options.cutSeconds - kMetS &&
                        *hostLoadedAt <= *cutUntil + kMetS;
    for (std::size_t i = 0; i < guestCount; ++i)
      result.loadMetJoin =
          result.loadMetJoin || (joinedAt[i] >= 0. && *hostLoadedAt >= startedAt[i] - kMetS &&
                                 *hostLoadedAt <= joinedAt[i] + kMetS);
  }
  result.upKbps = check.UpKbps();
  result.downKbps = check.DownKbps();
  for (auto &guest : guests)
    if (guest)
      guest->Stop();
  // The host hears the goodbyes before it goes.
  if (host) {
    for (int i = 0; i < 20; ++i)
      host->Step(2ms);
    host->Stop();
    collect(*host, true);
  }
  for (std::size_t i = 0; i < guestCount; ++i) {
    if (!guests[i])
      continue;
    collect(*guests[i], false);
    result.guestsJoined += joined[i] ? 1 : 0;
    result.backAfterHost += back[i] ? 1 : 0;
  }
  return result;
}

// ---- tandem-peer sim, sim-fuzz ----
namespace {
template <class... Args> void Log(std::format_string<Args...> format, Args &&...args) {
  std::cout << std::format("[{:>8.3f}] ", net::NowUs() % 100'000'000 / 1e6)
            << std::format(format, std::forward<Args>(args)...) << '\n'
            << std::flush;
}

int SimUsage(std::string_view error) {
  if (!error.empty())
    std::cerr << "tandem-peer: " << error << "\n\n";
  std::cerr << "usage: tandem-peer sim --role host|join [ADDRESS[:PORT]] [options]\n"
               "       tandem-peer sim-fuzz [--seeds K] [--first N] [--seconds S] [options]\n\n"
               "  --role R           host: the game joins us; join: we join ADDRESS (default\n"
               "                     127.0.0.1)\n"
               "  --persona P        companion | loner | chaos | speedrunner | partner (default "
               "companion)\n"
               "  --seed N           the run's seed (default 1): the same seed, the same run\n"
               "  --minutes M        how long (default 5; sim-fuzz: --seconds per pair, 60)\n"
               "  --port N           UDP port (default 27450)\n"
               "  --name NAME        the player's name (default PERSONA-SEED)\n"
               "  --story FILE       host: the story to play (default: the sim's own quest)\n"
               "  --trace-dir DIR    golden traces of each endpoint (tandem/trace.hpp): sim\n"
               "                     DIR/sim.ttrace, sim-fuzz DIR/seed-N/host.ttrace and\n"
               "                     guest.ttrace\n"
               "  --trace FILE       sim: its endpoint's golden trace in FILE (as tandem-peer's\n"
               "                     own --trace; tools/scenario.sh's golden traces)\n"
               "  --play-dir DIR     real play to stitch the V's moves from (default\n"
               "                     recordings/play)\n"
               "  --pace X           goals, leaves and waits X times faster (default 1)\n"
               "  --body B           sim: female | male, a real V's body from --look-keys in\n"
               "                     random clothes (default: male when male.keys is saved,\n"
               "                     else female)\n"
               "  --look-keys DIR    where female.keys / male.keys are kept (default\n"
               "                     ~/.cache/tandem/looks; tandem-peer saves them)\n"
               "  --no-link          no bad link, whatever the persona's\n"
               "  --seeds K          sim-fuzz: K pairs (default 10), personas by seed, from\n"
               "                     --first N (default 1)\n"
               "  --pair HOST:GUEST  sim-fuzz: these personas for every seed\n"
               "  --players N        sim-fuzz: parties of 3 or 4 (a host, N-1 guests arriving\n"
               "                     in turn, networks by seed, the host quitting and hosting\n"
               "                     again, a game of another release refused); default 2\n"
               "  --mix              sim-fuzz --players 3 or 4: a guest's link cut and the last\n"
               "                     guest joining around the moment the host loads a save\n"
               "  --storm            sim-fuzz --players 3 or 4: the host's line gone for 7 s, a\n"
               "                     guest joining in it, the host quitting or loading a save\n"
               "                     as they come back\n"
               "  --real-time        sim-fuzz: on the machine's clock, not a simulated one\n"
               "  --block            sim-fuzz: the block instead (sim.md): the same people and\n"
               "                     parked cars in every game's world, every screen compared,\n"
               "                     --players games, all the seeds side by side\n"
               "  --quiet            sim-fuzz: only each pair's result and what it found\n"
               "  --keep-failed DIR  sim-fuzz: each seed's golden traces and its whole log, the\n"
               "                     games' wire journals in it, under DIR/seed-N, kept for a\n"
               "                     seed that failed (with the command that plays it again)\n";
  return 2;
}

template <class T> std::optional<T> NumberOf(std::string_view text) {
  T value{};
  const auto [end, ec] = std::from_chars(text.data(), text.data() + text.size(), value);
  if (ec != std::errc{} || end != text.data() + text.size())
    return std::nullopt;
  return value;
}

// sim-fuzz --block: every seed's block side by side, a failed one with its
// plan and the command that plays it again.
int FuzzBlocks(std::size_t players, std::uint64_t first, std::uint64_t seeds, double seconds,
               bool quiet) {
  std::vector<BlockOptions> blocks;
  for (std::uint64_t seed = first; seed < first + seeds; ++seed) {
    // (Three games and more settle who names whom between each two of them in
    // turn: six seconds. One seed in five each: the worlds differ, block.hpp.)
    BlockOptions block{.games = players,
                       .seed = seed,
                       .seconds = seconds,
                       .grace = 6.,
                       .differ = seed % 5 < 3 ? static_cast<int>(seed % 5) : 0};
    // One seed in three on a link of the parties'.
    if (seed % 3 == 0)
      block.link = kPartyLinks[seed / 3 % std::size(kPartyLinks)].second;
    if (!quiet && seeds == 1)
      block.log = [](const std::string &line) { Log("{}", line); };
    blocks.push_back(std::move(block));
  }
  SimulateTime();
  const auto results = RunBlocks(blocks);
  std::uint32_t failed = 0;
  std::map<std::string, std::uint32_t> counts;
  double inSight = 0.;
  // Before a V's eyes, over every seed: twice, missing (sum, the longest),
  // and how many of either lasted over a second, over two.
  double twice = 0., missing = 0., longestTwice = 0., longestMissing = 0.;
  std::size_t overOne = 0, overTwo = 0;
  for (std::size_t i = 0; i < results.size(); ++i) {
    const auto &result = results[i];
    for (const auto &[what, count] : result.counts)
      counts[what] += count;
    inSight = std::max(inSight, result.longestInSight);
    twice += result.doubledSeen;
    missing += result.missingSeen;
    longestTwice = std::max(longestTwice, result.longestDoubledSeen);
    longestMissing = std::max(longestMissing, result.longestMissingSeen);
    for (const auto &[lasted, what] : result.seen) {
      overOne += lasted > 1. ? 1 : 0;
      overTwo += lasted > 2. ? 1 : 0;
      if (!quiet)
        Log("sim-fuzz:   seen {:.1f} s, seed {}, {}", lasted, blocks[i].seed, what);
    }
    Log("sim-fuzz: block seed {}, {} games: {} ({} violation(s), {} finding(s){})", blocks[i].seed,
        players, result.Clean() ? "ok" : "FAILED", result.violations, result.findings.size(),
        result.joined ? "" : ", never joined");
    if (result.Clean())
      continue;
    ++failed;
    for (const auto &finding : result.findings)
      Log("sim-fuzz:   {}", finding);
    for (const auto &step : BlockPlan(blocks[i]))
      Log("sim-fuzz:   plan: {}", Describe(step));
    Log("sim-fuzz:   again: tandem-peer sim-fuzz --block --players {} --seeds 1 --first {} "
        "--seconds {}",
        players, blocks[i].seed, seconds);
  }
  std::string what;
  for (const auto &[name, count] : counts)
    what += std::format("{}{} {}", what.empty() ? "" : ", ", name, count);
  Log("sim-fuzz: block: {}; a twin waited {:.1f} s at most before a V's eyes", what, inSight);
  Log("sim-fuzz: block: seen by a V: twice {:.1f} s ({:.1f} at most), missing {:.1f} s ({:.1f} at "
      "most), {} over a second, {} over two",
      twice, longestTwice, missing, longestMissing, overOne, overTwo);
  Log("sim-fuzz: {} of {} seed(s) failed", failed, seeds);
  return failed == 0 ? 0 : 1;
}
} // namespace

int SimMain(std::string_view command, const std::vector<std::string_view> &args) {
  GameOptions options;
  double minutes = 5., seconds = 60.;
  std::uint64_t seeds = 10, first = 1;
  bool roleGiven = false, quiet = false, realTime = false, mix = false, storm = false,
       block = false;
  std::string pairHost, pairGuest; // sim-fuzz --pair HOST:GUEST
  std::size_t players = 2;         // sim-fuzz --players N
  std::optional<proto::Body> body; // sim --body
  std::string lookKeys;            // sim --look-keys
  std::filesystem::path traceDir;  // --trace-dir
  std::filesystem::path traceFile; // sim --trace
  std::filesystem::path keepDir;   // sim-fuzz --keep-failed
  for (std::size_t i = 0; i < args.size(); ++i) {
    const auto flag = args[i];
    if (flag == "--help" || flag == "-h")
      return SimUsage("");
    if (flag == "--no-link") {
      options.shape = false;
      continue;
    }
    if (flag == "--quiet") {
      quiet = true;
      continue;
    }
    if (flag == "--mix") {
      mix = true;
      continue;
    }
    if (flag == "--storm") {
      storm = true;
      continue;
    }
    if (flag == "--real-time") {
      realTime = true;
      continue;
    }
    if (flag == "--block") {
      block = true;
      continue;
    }
    if (!flag.starts_with("--")) {
      auto target = flag;
      if (const auto colon = target.rfind(':'); colon != std::string_view::npos) {
        const auto port = NumberOf<std::uint16_t>(target.substr(colon + 1));
        if (!port)
          return SimUsage(std::format("not a port: {}", target));
        options.port = *port;
        target = target.substr(0, colon);
      }
      options.address = std::string(target);
      continue;
    }
    if (i + 1 >= args.size())
      return SimUsage(std::format("{} needs a value", flag));
    const auto value = args[++i];
    const auto number = [&]<class T>(T &into) {
      const auto parsed = NumberOf<T>(value);
      if (!parsed)
        return false;
      into = *parsed;
      return true;
    };
    bool ok = true;
    if (flag == "--role") {
      roleGiven = value == "host" || value == "join";
      options.host = value == "host";
      ok = roleGiven;
    } else if (flag == "--persona") {
      options.persona = std::string(value);
      ok = PersonaNamed(value) != nullptr;
    } else if (flag == "--seed") {
      ok = number(options.seed);
    } else if (flag == "--minutes") {
      ok = number(minutes);
    } else if (flag == "--seconds") {
      ok = number(seconds);
    } else if (flag == "--port") {
      ok = number(options.port);
    } else if (flag == "--name") {
      options.name = std::string(value);
    } else if (flag == "--story") {
      options.storyFile = std::string(value);
    } else if (flag == "--play-dir") {
      options.playDir = std::string(value);
    } else if (flag == "--body") {
      ok = value == "female" || value == "male";
      body = value == "male" ? proto::Body::Male : proto::Body::Female;
    } else if (flag == "--trace-dir") {
      traceDir = std::string(value);
    } else if (flag == "--trace") {
      traceFile = std::string(value);
    } else if (flag == "--keep-failed") {
      keepDir = std::string(value);
    } else if (flag == "--look-keys") {
      lookKeys = std::string(value);
    } else if (flag == "--pace") {
      ok = number(options.pace) && options.pace > 0.f;
    } else if (flag == "--seeds") {
      ok = number(seeds);
    } else if (flag == "--first") {
      ok = number(first);
    } else if (flag == "--players") {
      ok = number(players) && players >= 2 && players <= 4;
    } else if (flag == "--pair") {
      const auto colon = value.find(':');
      pairHost = std::string(value.substr(0, colon));
      pairGuest = colon == std::string_view::npos ? pairHost : std::string(value.substr(colon + 1));
      ok = PersonaNamed(pairHost) && PersonaNamed(pairGuest);
    } else {
      return SimUsage(std::format("unknown option {}", flag));
    }
    if (!ok)
      return SimUsage(std::format("{}: not a valid value: {}", flag, value));
  }
  std::signal(SIGINT, [](int) { g_stop = 1; });
  std::signal(SIGTERM, [](int) { g_stop = 1; });

  if ((mix || storm) && (command != "sim-fuzz" || players < 3 || (mix && storm)))
    return SimUsage("--mix and --storm are sim-fuzz's, one of them, with --players 3 or 4");
  if (command == "sim-fuzz" && block)
    return FuzzBlocks(players, first, seeds, seconds, quiet);
  if (command == "sim-fuzz") {
    if (!realTime)
      SimulateTime();
    const auto names = PersonaNames();
    Coverage coverage;
    std::uint32_t failed = 0;
    std::map<std::string, std::uint32_t> soak; // every seed's (Game::Soak)
    std::uint32_t metCut = 0, metJoin = 0;     // seeds (PartyResult::loadMet…)
    std::uint32_t stormLost = 0, stormBack = 0;
    // --keep-failed: a seed's lines, every game's (its wire journal too),
    // printed unless --quiet and kept with its traces when it fails.
    std::vector<std::string> seedLines;
    const auto seedLog = [&]() -> std::function<void(const std::string &)> {
      seedLines.clear();
      if (keepDir.empty() && quiet)
        return {};
      if (keepDir.empty())
        return [](const std::string &line) { Log("{}", line); };
      return [&](const std::string &line) {
        auto stamped = std::format("[{:>8.3f}] {}", net::NowUs() % 100'000'000 / 1e6, line);
        if (!quiet)
          std::cout << stamped << '\n' << std::flush;
        seedLines.push_back(std::move(stamped));
      };
    };
    const auto keep = [&](std::uint64_t seed, bool ok, const std::vector<std::string> &findings,
                          const std::string &result) {
      if (keepDir.empty())
        return;
      const auto dir = keepDir / std::format("seed-{}", seed);
      std::error_code ec;
      if (ok) {
        std::filesystem::remove_all(dir, ec);
        return;
      }
      std::filesystem::create_directories(dir, ec);
      std::ofstream file(dir / "log");
      for (const auto &line : seedLines)
        file << line << '\n';
      file << result << '\n';
      for (const auto &finding : findings)
        file << "sim-fuzz:   " << finding << '\n';
      Log("sim-fuzz:   kept in {}; again: tandem-peer sim-fuzz{}{}{} --seeds 1 --first {} "
          "--seconds {} --pace {} --keep-failed DIR",
          dir.string(), realTime ? " --real-time" : "",
          players > 2 ? std::format(" --players {}", players) : std::string{},
          mix     ? " --mix"
          : storm ? " --storm"
                  : "",
          seed, seconds, options.pace);
    };
    for (std::uint64_t seed = first; seed < first + seeds && !g_stop && players > 2; ++seed) {
      // A party (RunParty): its personas, networks and events by seed. One
      // seed in three has the host quit and host again, one in two a game
      // of another release at the door.
      PartyOptions party{.seed = seed,
                         .seconds = seconds,
                         .pace = options.pace,
                         .playDir = options.playDir,
                         .hostQuitsAt = seed % 3 == 0 ? 0.6 : 0.,
                         .stranger = seed % 2 == 0};
      // One seed in four has the host load a save of its own inside the
      // session, one in four the last guest, one in four both.
      // One seed in two hosts with a grace time (session.md, "Away"), its
      // vanished guests back past the timeout: away, then back under their id.
      if (seed % 2 == 1)
        party.timing.grace = 20s;
      party.loadsAt.assign(players, 0.);
      if (seed % 4 == 1 || seed % 4 == 3)
        party.loadsAt[0] = seed % 4 == 1 ? 0.35 : 0.3;
      if (seed % 4 == 2 || seed % 4 == 3)
        party.loadsAt[players - 1] = 0.5;
      party.personas.clear();
      std::string cast;
      for (std::size_t i = 0; i < players; ++i) {
        const auto &persona = names[(seed * (i + 1) + seed / names.size() + i) % names.size()];
        party.personas.push_back(persona);
        // One game in three on the older wire (GameOptions::legacyWire).
        party.legacy.push_back((seed + 2 * i) % 3 == 2);
        // Its network: every other game its persona's own, the rest a
        // profile by seed.
        const auto &[link, shape] = kPartyLinks[(seed / 7 + i * 3) % std::size(kPartyLinks)];
        party.links.push_back((seed + i) % 2 == 0 ? std::optional{shape} : std::nullopt);
        cast += std::format("{}{}{}{}", i == 0 ? "" : " ", persona,
                            (seed + i) % 2 == 0 ? std::format("/{}", link) : "",
                            party.legacy.back() ? "/legacy" : "");
      }
      // One seed in three has a guest's link pass nothing for 4 s: said
      // silent to the others, heard again (session.md, "Silent").
      if (seed % 3 == 1 && !mix && !storm) {
        party.cutAt = 0.4;
        if (auto &link = party.links[party.cutGuest]; !link || !link->Active())
          link = net::LinkShape{.latencyMs = 15, .jitterMs = 10};
        cast += ", guest 1's link cut";
      }
      // --mix: all of it at once, in every seed. The cut begins from 3.5 s
      // before the host's load to 1 s after it, the last guest comes from 1 s
      // before it to 0.5 s after.
      if (mix) {
        const double load = 0.4 * seconds;
        const auto about = [&](std::uint64_t by, double from, double to) {
          return (load + from + (to - from) * static_cast<double>(seed / by % 10) / 9.) / seconds;
        };
        party.hostQuitsAt = 0.;
        party.stranger = false;
        party.loadsAt.assign(players, 0.);
        party.loadsAt[0] = 0.4;
        if (seed % 3 == 0) // (and a guest's load, a moment later)
          party.loadsAt[1] = about(2, 1., 4.);
        party.joinAt.assign(players - 1, 0.);
        if (players == 4)
          party.joinAt[1] = 0.1;
        party.joinAt.back() = about(3, -1., 0.5);
        party.cutGuest = 1 + seed % (players - 2);
        cast += std::format(", guest {}'s link cut", party.cutGuest);
        party.cutAt = about(1, -3.5, 1.);
        party.cutSeconds = 4.3; // within what a link may be gone (4.6 s, session.md)
        if (auto &link = party.links[party.cutGuest]; !link || !link->Active())
          link = net::LinkShape{.latencyMs = 15, .jitterMs = 10};
      }
      // --storm: the host's line gone past the timeout for every guest at
      // once, the last one joining within 3 s of it; as they come back the
      // host quits (and hosts again), or it loads a save in the storm.
      if (storm) {
        const auto about = [&](std::uint64_t by, double from, double to) {
          return (0.3 * seconds + from + (to - from) * static_cast<double>(seed / by % 10) / 9.) /
                 seconds;
        };
        party.stormAt = 0.3;
        party.stranger = false;
        party.hostQuitsAt = seed % 2 == 0 ? about(1, 6., 15.) : 0.;
        party.loadsAt.assign(players, 0.);
        if (seed % 2 == 1)
          party.loadsAt[0] = about(1, -1., 9.);
        if (seed % 3 == 0)
          party.loadsAt[1] = about(2, 8., 14.);
        party.joinAt.assign(players - 1, 0.);
        if (players == 4)
          party.joinAt[1] = 0.1;
        party.joinAt.back() = about(3, -1.5, 3.);
        for (std::size_t i = 1; i < players; ++i)
          if (auto &link = party.links[i]; !link || !link->Active())
            link = net::LinkShape{.latencyMs = 15, .jitterMs = 10};
        cast += ", the host's line gone";
      }
      party.log = seedLog();
      if (!keepDir.empty()) {
        party.traceDir = keepDir / std::format("seed-{}", seed);
        party.wire = true;
      }
      Coverage run;
      const auto result = RunParty(party, run);
      coverage.Merge(run);
      for (const auto &[what, count] : result.soak)
        soak[what] += count;
      metCut += result.loadMetCut ? 1 : 0;
      metJoin += result.loadMetJoin ? 1 : 0;
      stormLost += result.stormLost;
      stormBack += result.stormBack;
      const bool everyone = result.guestsJoined == players - 1 &&
                            (party.hostQuitsAt == 0. || result.backAfterHost == players - 1);
      const bool ok = everyone && result.violations == 0 && result.checkFailures == 0;
      failed += ok ? 0 : 1;
      const auto said = std::format(
          "sim-fuzz: seed {} party {}{}{}{}: {} ({} violation(s), {} hint(s), {} failed "
          "check(s), {} of {} guest(s) joined{}; busiest link up {:.0f} down {:.0f} kbit/s)",
          seed, cast, party.hostQuitsAt > 0. ? ", the host quits" : "",
          party.loadsAt[0] > 0.
              ? (party.loadsAt[players - 1] > 0. ? ", the host and a guest load saves"
                                                 : ", the host loads a save")
              : (party.loadsAt[players - 1] > 0. ? ", a guest loads a save" : ""),
          party.stranger ? ", another release knocks" : "", ok ? "ok" : "FAILED", result.violations,
          result.hints, result.checkFailures, result.guestsJoined, players - 1,
          party.hostQuitsAt > 0. ? std::format(", {} back after the host", result.backAfterHost)
                                 : "",
          result.upKbps, result.downKbps);
      Log("{}", said);
      for (const auto &finding : result.findings)
        Log("sim-fuzz:   {}", finding);
      keep(seed, ok, result.findings, said);
    }
    for (std::uint64_t seed = first; seed < first + seeds && !g_stop && players == 2; ++seed) {
      // Every pairing of personas comes round, each seed its own.
      const auto &hostPersona = pairHost.empty() ? names[seed % names.size()] : pairHost;
      const auto &guestPersona =
          pairGuest.empty() ? names[(seed / names.size() + seed) % names.size()] : pairGuest;
      PairOptions pair{.hostPersona = hostPersona,
                       .guestPersona = guestPersona,
                       .seed = seed,
                       .seconds = seconds,
                       .pace = options.pace,
                       .playDir = options.playDir,
                       .storyFile = options.storyFile,
                       .traceDir =
                           traceDir.empty() ? traceDir : traceDir / std::format("seed-{}", seed),
                       // One host in three and one guest in four on the older
                       // wire (GameOptions::legacyWire).
                       .hostLegacy = seed % 3 == 2,
                       .guestLegacy = seed % 4 == 1};
      pair.log = seedLog();
      if (!keepDir.empty()) {
        pair.traceDir = keepDir / std::format("seed-{}", seed);
        pair.wire = true;
      }
      Coverage run;
      const auto result = RunPair(pair, run);
      coverage.Merge(run);
      for (const auto &[what, count] : result.soak)
        soak[what] += count;
      const bool ok = result.joined && result.violations == 0 && result.checkFailures == 0;
      failed += ok ? 0 : 1;
      const auto said = std::format(
          "sim-fuzz: seed {} host {}{} guest {}{}: {} ({} violation(s), {} hint(s), {} "
          "failed check(s), {} guest session(s){})",
          seed, hostPersona, pair.hostLegacy ? "/legacy" : "", guestPersona,
          pair.guestLegacy ? "/legacy" : "", ok ? "ok" : "FAILED", result.violations, result.hints,
          result.checkFailures, result.guestSessions, result.joined ? "" : ", never joined");
      Log("{}", said);
      for (const auto &finding : result.findings)
        Log("sim-fuzz:   {}", finding);
      keep(seed, ok, result.findings, said);
    }
    for (const auto &line : coverage.Report())
      Log("{}", line);
    // Soak: what the endpoints kept 20 s past its NPC, vehicle or player.
    std::string kept;
    for (const auto &[what, count] : soak)
      kept += std::format("{}{} x{}", kept.empty() ? "" : ", ", what, count);
    Log("sim-fuzz: soak: {}", kept.empty() ? "no record outlived its NPC, vehicle or player by 20 s"
                                           : "records kept 20 s past theirs: " + kept);
    // So that a green run says its subject happened.
    if (metCut + metJoin > 0 || mix)
      Log("sim-fuzz: the host loaded a save within {:.0f} s of a guest's cut link in {} of {} "
          "seed(s), of a guest's join in {}",
          PartyResult::kMetS, metCut, seeds, metJoin);
    if (storm)
      Log("sim-fuzz: the host's line gone: {} guest(s) lost the session, {} of {} in it again",
          stormLost, stormBack, seeds * (players - 1));
    Log("sim-fuzz: {} of {} seed(s) failed", failed, seeds);
    return failed == 0 ? 0 : 1;
  }

  if (!roleGiven)
    return SimUsage("sim needs --role host or --role join");
  // Our V's look: a real V's body keys (saved by tandem-peer from a look
  // heard) in random clothes; without keys the game puts a
  // stand-in body on the puppet, and says so.
  const auto keysDir = LookKeysDir(lookKeys);
  const auto worn = body ? *body : SavedBody(keysDir).value_or(proto::Body::Female);
  const auto keysFile = LookKeysFile(keysDir, worn);
  std::string picked;
  // The clothes by persona, not by seed: the same V at every rejoin
  // (tools/play-session.sh counts its runs in --seed).
  options.look = RandomLook(worn, static_cast<unsigned>(CName(options.persona)),
                            LookKeysOf(lookKeys, worn), {}, &picked);
  if (options.look.look.empty())
    Log("sim: look: {} body, no keys in {} (the game shows a stand-in body):{}",
        worn == proto::Body::Male ? "male" : "female", keysFile.string(), picked);
  else
    Log("sim: look: {} body, {} keys from {}:{}", worn == proto::Body::Male ? "male" : "female",
        options.look.look.size(),
        LoadLookKeys(keysFile).empty() ? "the game's own creator" : keysFile.string(), picked);
  Coverage coverage;
  options.log = [](const std::string &line) { Log("{}", line); };
  if (!traceFile.empty())
    options.traceFile = traceFile;
  else if (!traceDir.empty())
    options.traceFile = traceDir / "sim.ttrace";
  Game game(options, coverage);
  std::string error;
  if (!game.Start(error)) {
    std::cerr << "tandem-peer: " << error << '\n';
    return 1;
  }
  const auto end = std::chrono::steady_clock::now() + std::chrono::duration<double>(minutes * 60.);
  while (!g_stop && std::chrono::steady_clock::now() < end)
    game.Step(5ms);
  game.Stop("tandem-peer stopped");
  for (const auto &line : coverage.Report())
    Log("{}", line);
  Log("{}", game.Summary());
  return game.Violations() == 0 && game.CheckFailures() == 0 ? 0 : 1;
}
} // namespace tandem::sim
