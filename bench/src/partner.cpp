// The other games of a script test (docs/architecture/script-bench.md):
// real endpoints on a wire of the bench's own, each with what little of a
// game answers the session (its V's place, its cars and NPCs, the hand-overs
// asked of it), refereed as every endpoint of the suite is. `TandemBench`,
// declared for the tests in tests/scripts/Bench.reds, drives them and the
// clock.

#include "bench.hpp"

#include "engine/guards.hpp"
#include "regions.hpp"
#include "runtime.hpp"

#include "tandem/endpoint.hpp"
#include "tandem/regions.hpp"
#include "tandem/session.hpp"
#include "tandem/sim/referee.hpp"
#include "tandem/traffic.hpp"

#include <RedLib.hpp>

#include <algorithm>
#include <cmath>
#include <deque>
#include <format>
#include <map>
#include <memory>
#include <optional>
#include <set>

namespace bench {
namespace {
using namespace tandem;

proto::Quat YawOf(float degrees) {
  const float half = degrees * 3.14159265f / 360.f;
  return {0.f, 0.f, std::sin(half), std::cos(half)};
}
proto::Vec3 PlaceOf(const Red::Vector4 &v) { return {v.X, v.Y, v.Z}; }

struct Car {
  traffic::Car now;
  float health{1.f};
  std::uint16_t flags{};
};
struct Npc {
  proto::Vec3 position, velocity;
  float yaw{};
};

struct Game {
  std::string name;
  std::unique_ptr<Endpoint> endpoint;
  std::unique_ptr<sim::Referee> referee;
  net::PeerId peer{}; // its number at the host (a guest's own host is 1)
  bool linkedUp{};    // its connection stands
  bool placed{};
  proto::PlayerState v;
  std::map<proto::TrafficId, Car> cars;
  std::map<proto::NpcId, Npc> npcs;
  std::set<proto::TrafficId> gone; // taken off by its owner or the session
  std::uint32_t carCounter{}, npcCounter{}, seq{};
  std::uint64_t nextStatesUs{};
  bool refusesHandovers{};
  std::map<proto::TradeId, bool> trades; // open once both agreed to trade
  std::uint32_t tradeCounter{};
  // Announced to it so far (a body recreated is announced again).
  std::int32_t npcSpawns{}, carSpawns{};
};

struct Posted {
  std::uint64_t dueNs{};
  Endpoint *to{};
  net::PeerId from{}; // as the receiver numbers the sender
  net::Event event;
};

struct Bench {
  Endpoint *ours{};
  bool weHost{};
  std::vector<std::unique_ptr<Game>> games;
  std::deque<Posted> wire;
  std::uint64_t latencyNs{20'000'000};
  // What the reliable channels take more: a state may come before the word
  // it is about (a resend on a lossy link).
  std::uint64_t reliableLagNs{};
  net::PeerId peers{};
  std::int32_t passes{2};
  // The net thread runs a pass before every Nth native (0: only between frames).
  std::int32_t between{};
  // And after each native that answers a list.
  bool afterLists{};
  std::int32_t calls{};
  bool inFrame{};
  std::vector<std::string> findings;
};
Bench &The() {
  static Bench bench;
  return bench;
}

Game *HostGame() {
  for (auto &game : The().games)
    if (game->endpoint && game->endpoint->IsHost())
      return game.get();
  return nullptr;
}
Endpoint *HostEndpoint() {
  if (The().weHost)
    return The().ours;
  auto *host = HostGame();
  return host ? host->endpoint.get() : nullptr;
}

void Post(Endpoint *to, net::PeerId from, net::Event event) {
  event.peer = from;
  auto due = NowNs() + The().latencyNs;
  if (event.message && proto::ChannelOf(*event.message) != proto::Channel::State)
    due += The().reliableLagNs;
  The().wire.push_back({due, to, from, std::move(event)});
}

// What each endpoint sent, on its way to the other end. The host numbers its
// guests from 1, a guest its host 1; our own number as a guest is 1000.
constexpr net::PeerId kUs = 1000;
void Collect() {
  auto &bench = The();
  auto *host = HostEndpoint();
  if (!host || !host->OfflineSession())
    return;
  for (auto &sent : host->OfflineSession()->TakeSent()) {
    Endpoint *to = sent.peer == kUs ? bench.ours : nullptr;
    for (auto &game : bench.games)
      if (game->endpoint && !game->endpoint->IsHost() && game->peer == sent.peer)
        to = game->endpoint.get();
    if (to && to != host)
      Post(to, 1, {.kind = net::Event::Kind::Received, .message = std::move(sent.message)});
  }
  const auto guest = [&](Endpoint *endpoint, net::PeerId peer) {
    for (auto &sent : endpoint->OfflineSession()->TakeSent())
      Post(host, peer, {.kind = net::Event::Kind::Received, .message = std::move(sent.message)});
  };
  if (!bench.weHost && bench.ours && bench.ours->OfflineSession())
    guest(bench.ours, kUs);
  for (auto &game : bench.games)
    if (game->endpoint && !game->endpoint->IsHost())
      guest(game->endpoint.get(), game->peer);
}

void Deliver() {
  auto &bench = The();
  std::deque<Posted> later;
  for (auto &posted : bench.wire) {
    if (posted.dueNs > NowNs())
      later.push_back(std::move(posted));
    else if (posted.to && posted.to->OfflineSession())
      posted.to->OfflineSession()->Inject(std::move(posted.event));
  }
  bench.wire = std::move(later);
}

void Forget(const Endpoint *endpoint) {
  std::erase_if(The().wire, [&](const Posted &posted) { return posted.to == endpoint; });
}

void Answer(Game &game, const SessionEvent &event) {
  auto &endpoint = *game.endpoint;
  const auto us = endpoint.You();
  std::visit(
      [&]<class E>(const E &e) {
        if constexpr (std::is_same_v<E, events::HostNpcSpawn>) {
          ++game.npcSpawns;
        } else if constexpr (std::is_same_v<E, events::TrafficSpawned>) {
          ++game.carSpawns;
        } else if constexpr (std::is_same_v<E, events::TrafficGive>) {
          const auto it = game.cars.find(e.id);
          if (it == game.cars.end() || game.refusesHandovers) {
            endpoint.AnswerTraffic(e.id, false);
            return;
          }
          const auto &car = it->second;
          endpoint.GiveTraffic({.id = e.id,
                                .to = e.to,
                                .position = car.now.position,
                                .orientation = car.now.orientation,
                                .velocity = car.now.velocity,
                                .health = car.health,
                                .flags = car.flags});
        } else if constexpr (std::is_same_v<E, events::TrafficTake>) {
          endpoint.AnswerTraffic(e.state.id, !game.refusesHandovers);
          if (!game.refusesHandovers)
            game.cars[e.state.id] = {.now = {.id = e.state.id,
                                             .position = e.state.position,
                                             .orientation = e.state.orientation,
                                             .velocity = {}},
                                     .health = e.state.health,
                                     .flags = e.state.flags};
        } else if constexpr (std::is_same_v<E, events::TrafficOwnerChanged>) {
          if (e.owner != us)
            game.cars.erase(e.id);
        } else if constexpr (std::is_same_v<E, events::TrafficLeft>) {
          game.cars.erase(e.gone.id);
        } else if constexpr (std::is_same_v<E, events::NpcGive>) {
          const auto it = game.npcs.find(e.npc);
          if (it == game.npcs.end() || game.refusesHandovers)
            endpoint.RefuseNpc(e.npc);
          else
            endpoint.GiveNpc({.npc = e.npc,
                              .to = e.to,
                              .position = it->second.position,
                              .yaw = it->second.yaw,
                              .health = 1.f,
                              .poise = 1.f});
        } else if constexpr (std::is_same_v<E, events::NpcTake>) {
          endpoint.AdoptNpc(e.state.npc, !game.refusesHandovers);
          if (!game.refusesHandovers)
            game.npcs[e.state.npc] = {.position = e.state.position, .yaw = e.state.yaw};
        } else if constexpr (std::is_same_v<E, events::NpcOwnerChanged>) {
          if (e.owner != us)
            game.npcs.erase(e.npc);
        } else if constexpr (std::is_same_v<E, events::Trade>) {
          if (const auto *trade = std::get_if<proto::Trade>(&e.message)) {
            if (trade->verb == proto::TradeVerb::Request) {
              game.trades[trade->id] = true;
              endpoint.SendTrade(proto::Trade{
                  .id = trade->id, .to = trade->from, .verb = proto::TradeVerb::Accept});
            } else if (trade->verb == proto::TradeVerb::Accept) {
              game.trades[trade->id] = true;
            } else if (trade->verb == proto::TradeVerb::Close) {
              game.trades.erase(trade->id);
            }
          }
        } else if constexpr (std::is_same_v<E, events::Ended>) {
          game.linkedUp = false;
        }
      },
      event);
}

void Step(Game &game) {
  if (!game.endpoint)
    return;
  auto &endpoint = *game.endpoint;
  const auto nowUs = NowNs() / 1000;
  const float dt = 1.f / 60.f;
  for (const auto &event : endpoint.Update())
    Answer(game, event);
  // What it gave away, or the session took from it, is not its to say.
  std::erase_if(game.cars, [&](const auto &car) { return !endpoint.OwnsTraffic(car.first); });
  if (game.referee) {
    game.referee->Tick();
    for (const auto &finding : game.referee->Take())
      if (!finding.hint)
        The().findings.push_back(std::format("{}: [{}] {}", game.name, finding.rule, finding.text));
  }
  if (!endpoint.IsJoined() || !game.placed)
    return;
  (void)dt;
  endpoint.SendLocalState(game.v);
  if (nowUs < game.nextStatesUs)
    return;
  const float step = game.nextStatesUs ? 0.1f : 0.f;
  game.nextStatesUs = nowUs + 100'000;
  proto::TrafficStates cars{.seq = ++game.seq};
  for (auto &[id, car] : game.cars) {
    car.now.position.x += car.now.velocity.x * step;
    car.now.position.y += car.now.velocity.y * step;
    if (cars.cars.size() < proto::kMaxTrafficPerState)
      cars.cars.push_back(traffic::Pack(car.now));
  }
  if (!cars.cars.empty())
    endpoint.SendTrafficStates(std::move(cars));
  proto::NpcStates npcs{.seq = ++game.seq};
  for (auto &[id, npc] : game.npcs) {
    npc.position.x += npc.velocity.x * step;
    npc.position.y += npc.velocity.y * step;
    npcs.npcs.push_back(
        {.npc = id, .position = npc.position, .yaw = npc.yaw, .velocity = npc.velocity});
    if (npcs.npcs.size() == proto::kMaxNpcsPerState)
      break;
  }
  if (!npcs.npcs.empty())
    endpoint.SendNpcStates(std::move(npcs));
}

void Connect(Game &game) {
  auto *host = HostEndpoint();
  if (!host || host == game.endpoint.get())
    return;
  Post(host, game.peer, {.kind = net::Event::Kind::Connected});
  Post(game.endpoint.get(), 1, {.kind = net::Event::Kind::Connected});
  game.linkedUp = true;
}

// Our own endpoint and a partner's hosting: joined to each other when both
// are there.
void ConnectUs() {
  auto &bench = The();
  auto *host = HostGame();
  if (!bench.ours || bench.weHost || !host)
    return;
  Post(host->endpoint.get(), kUs, {.kind = net::Event::Kind::Connected});
  Post(bench.ours, 1, {.kind = net::Event::Kind::Connected});
}

void Watch(Game &game, bool host) {
  game.referee = std::make_unique<sim::Referee>(host);
  game.referee->Attach(*game.endpoint);
}

Game *Of(std::uint32_t game) {
  auto &games = The().games;
  return game < games.size() && games[game]->endpoint ? games[game].get() : nullptr;
}
} // namespace

Endpoint *Ours() { return The().ours; }

std::unique_ptr<Endpoint> OurEndpoint(Identity identity, bool host, Timing timing) {
  auto endpoint = Endpoint::Offline(std::move(identity), host, timing);
  auto &bench = The();
  bench.ours = endpoint.get();
  bench.weHost = host;
  if (host) {
    for (auto &game : bench.games)
      if (game->endpoint && !game->endpoint->IsHost())
        Connect(*game);
  } else {
    ConnectUs();
  }
  return endpoint;
}

// Our endpoint goes: the other end hears its last words, then the end.
void OursGone(Endpoint *endpoint) {
  auto &bench = The();
  if (bench.ours != endpoint)
    return;
  Collect();
  Forget(endpoint);
  if (bench.weHost) {
    for (auto &game : bench.games)
      if (game->endpoint && game->linkedUp)
        Post(game->endpoint.get(), 1, {.kind = net::Event::Kind::Disconnected});
  } else if (auto *host = HostGame()) {
    Post(host->endpoint.get(), kUs, {.kind = net::Event::Kind::Disconnected});
  }
  bench.ours = nullptr;
}

void BeforeNative() {
  auto &bench = The();
  if (bench.between <= 0 || !bench.inFrame || ++bench.calls % bench.between != 0)
    return;
  Collect();
  Deliver();
  NetPass();
}

void AfterList() {
  auto &bench = The();
  if (!bench.afterLists || !bench.inFrame)
    return;
  Collect();
  Deliver();
  NetPass();
}

// The scripts of the tests: TandemBench.*.
struct TandemBench : Red::IScriptable {
  // Our game as tandem.ini has it: 1 host, 2 join, and its other keys.
  static void Role(std::int32_t role) {
    auto &runtime = plugin::Runtime::Get();
    runtime.config.role = role == 1   ? plugin::Config::Role::Host
                          : role == 2 ? plugin::Config::Role::Join
                                      : plugin::Config::Role::Off;
    runtime.config.address = "192.0.2.1";
    runtime.config.addressSet = true;
    runtime.config.name = "Us";
    // Nowhere: the files a session writes beside it (last-session.txt).
    runtime.config.commandFile = "/dev/null/tandem/command.txt";
    runtime.installation.facts.game = compat::kGame;
    runtime.installation.install.build = compat::Build();
    runtime.SetExpansion(compat::Expansion::Enabled);
    runtime.ResetChoice();
  }
  static bool Setting(Red::CString key, Red::CString value) {
    return plugin::ApplySetting(plugin::Runtime::Get().config, key.c_str(), value.c_str(), 0);
  }
  // A frame of `ms`: the engine's sign of life, what the wire owes, the
  // other games, the net thread's passes; the scripts' tick runs after it.
  static void Frame(float ms) {
    auto &bench = The();
    Advance(static_cast<std::uint64_t>(static_cast<double>(ms) * 1e6));
    plugin::Runtime::Get().NoteEngineFrame();
    plugin::engine::RunDisposals();
    Net();
    bench.inFrame = true;
  }
  // The wire and the net thread alone (no engine frame): a stall of ours.
  static void Net() {
    auto &bench = The();
    bench.inFrame = false;
    for (std::int32_t pass = 0; pass < std::max(bench.passes, 1); ++pass) {
      Collect();
      Deliver();
      for (auto &game : bench.games)
        Step(*game);
      Collect();
      Deliver();
      NetPass();
    }
  }
  static void Latency(float ms) {
    The().latencyNs = static_cast<std::uint64_t>(static_cast<double>(ms) * 1e6);
  }
  static void ReliableLag(float ms) {
    The().reliableLagNs = static_cast<std::uint64_t>(static_cast<double>(ms) * 1e6);
  }
  // A net pass before every Nth native the scripts call in a frame: the
  // session's record changes between two of them (0: never).
  static void NetBetweenNatives(std::int32_t every) { The().between = every; }
  // One after every native that gave them a list, too: a list and what is
  // read next of the session never come from one moment.
  static void NetAfterLists(bool on) { The().afterLists = on; }
  static double Seconds() { return static_cast<double>(NowNs()) / 1e9; }

  // Another game: our host (when we join), or a guest of the session. Its
  // number here.
  static std::uint32_t Partner(Red::CString name, bool hosts) {
    auto &bench = The();
    auto game = std::make_unique<Game>();
    game->name = name.c_str();
    Identity identity{.name = name.c_str(), .body = proto::Body::Female};
    identity.install.build = compat::Build();
    // (A host keeps a lost guest's place, as the plugin's does.)
    Timing timing;
    if (hosts)
      timing.grace = kPlayerGrace;
    game->endpoint = Endpoint::Offline(identity, hosts, timing);
    game->peer = ++bench.peers;
    game->v.orientation = {0.f, 0.f, 0.f, 1.f};
    Watch(*game, hosts);
    bench.games.push_back(std::move(game));
    auto &made = *bench.games.back();
    if (hosts)
      ConnectUs();
    else
      Connect(made);
    return static_cast<std::uint32_t>(bench.games.size() - 1);
  }
  // It leaves with a goodbye, or its link goes dead (it says nothing more).
  static void PartnerLeaves(std::uint32_t number, bool goodbye) {
    auto *game = Of(number);
    if (!game)
      return;
    if (goodbye)
      game->endpoint->Leave();
    Collect();
    Forget(game->endpoint.get());
    if (game->endpoint->IsHost()) {
      if (The().ours)
        Post(The().ours, 1, {.kind = net::Event::Kind::Disconnected});
    } else if (auto *host = HostEndpoint()) {
      Post(host, game->peer, {.kind = net::Event::Kind::Disconnected});
    }
    game->referee->End();
    game->endpoint.reset();
    game->linkedUp = false;
  }
  static std::uint32_t PartnerId(std::uint32_t number) {
    auto *game = Of(number);
    return game ? game->endpoint->You() : 0;
  }
  static void PartnerAt(std::uint32_t number, Red::Vector4 position, float yaw,
                        Red::Vector4 velocity) {
    auto *game = Of(number);
    if (!game)
      return;
    game->placed = true;
    game->v.position = PlaceOf(position);
    game->v.orientation = YawOf(yaw);
    game->v.velocity = PlaceOf(velocity);
  }
  static void PartnerRefuses(std::uint32_t number, bool refuses) {
    if (auto *game = Of(number))
      game->refusesHandovers = refuses;
  }
  // A car and an NPC of its world, shared from now on (0: it runs no area).
  static std::uint32_t PartnerCar(std::uint32_t number, Red::TweakDBID record,
                                  Red::Vector4 position, float yaw, Red::Vector4 velocity,
                                  std::int32_t flags) {
    auto *game = Of(number);
    if (!game || !game->endpoint->IsJoined())
      return 0;
    const auto id = proto::MakeTrafficId(game->endpoint->You(), ++game->carCounter);
    game->endpoint->SendTrafficSpawn(
        {.id = id,
         .record = record.value,
         // (As Traffic.reds says one that stands parked.)
         .entity = (flags & 1) != 0 ? traffic::SpotId(PlaceOf(position)) : std::uint64_t{0},
         .position = PlaceOf(position),
         .orientation = YawOf(yaw),
         .flags = static_cast<std::uint16_t>(flags)});
    if (!game->endpoint->OwnsTraffic(id))
      return 0;
    game->cars[id] = {.now = {.id = id,
                              .position = PlaceOf(position),
                              .orientation = YawOf(yaw),
                              .velocity = PlaceOf(velocity)},
                      .flags = static_cast<std::uint16_t>(flags)};
    return id;
  }
  static void PartnerCarLamps(std::uint32_t number, std::uint32_t id, std::int32_t lamps) {
    if (auto *game = Of(number); game && game->cars.contains(id))
      game->cars[id].now.lamps = static_cast<std::uint16_t>(lamps);
  }
  static void PartnerCarGone(std::uint32_t number, std::uint32_t id, std::int32_t reason) {
    auto *game = Of(number);
    if (!game)
      return;
    game->cars.erase(id);
    game->endpoint->SendTrafficGone({.id = id, .reason = static_cast<std::uint8_t>(reason)});
  }
  static std::uint32_t PartnerNpc(std::uint32_t number, Red::TweakDBID record,
                                  Red::Vector4 position, float yaw) {
    auto *game = Of(number);
    if (!game || !game->endpoint->IsJoined())
      return 0;
    const auto id = regions::MakeNpcId(game->endpoint->You(), ++game->npcCounter);
    game->endpoint->SendNpcSpawn(
        {.npc = id, .record = record.value, .position = PlaceOf(position), .yaw = yaw});
    game->npcs[id] = {.position = PlaceOf(position), .yaw = yaw};
    return id;
  }
  static void PartnerNpcGone(std::uint32_t number, std::uint32_t id, std::int32_t reason) {
    auto *game = Of(number);
    if (!game)
      return;
    game->npcs.erase(id);
    game->endpoint->SendNpcGone({.npc = id, .reason = static_cast<std::uint8_t>(reason)});
  }
  // What it knows: the cars shown to it (`own`: those it runs), who runs one.
  static Red::DynArray<std::uint32_t> PartnerCars(std::uint32_t number, bool own) {
    Red::DynArray<std::uint32_t> out;
    if (auto *game = Of(number)) {
      if (own)
        for (const auto &[id, car] : game->cars)
          out.PushBack(id);
      else
        for (const auto &[id, car] : game->endpoint->ProxiedTraffic())
          out.PushBack(id);
    }
    return out;
  }
  static Red::DynArray<std::uint32_t> PartnerNpcs(std::uint32_t number) {
    Red::DynArray<std::uint32_t> out;
    if (auto *game = Of(number))
      for (const auto &[id, npc] : game->npcs)
        out.PushBack(id);
    return out;
  }
  // It asks player `to` to trade; whether a trade of its is open.
  static void PartnerTrade(std::uint32_t number, std::uint32_t to) {
    auto *game = Of(number);
    if (!game)
      return;
    const auto id = proto::MakeTradeId(game->endpoint->You(), ++game->tradeCounter);
    game->trades[id] = false;
    game->endpoint->SendTrade(proto::Trade{.id = id, .to = to, .verb = proto::TradeVerb::Request});
  }
  static std::int32_t PartnerTrades(std::uint32_t number) {
    auto *game = Of(number);
    return !game ? 0
                 : static_cast<std::int32_t>(std::ranges::count_if(
                       game->trades, [](const auto &trade) { return trade.second; }));
  }
  // The cars of player `of` it knows.
  static std::int32_t PartnerSeesCarsOf(std::uint32_t number, std::uint32_t of) {
    auto *game = Of(number);
    if (!game)
      return 0;
    std::int32_t cars = 0;
    for (const auto &[id, spawn] : game->endpoint->SharedTraffic())
      cars += game->endpoint->TrafficOwnerOf(id) == of;
    return cars;
  }
  static std::int32_t PartnerHeard(std::uint32_t number, bool cars) {
    auto *game = Of(number);
    return !game ? 0 : cars ? game->carSpawns : game->npcSpawns;
  }
  static std::uint32_t PartnerSeesOwner(std::uint32_t number, std::uint32_t car) {
    auto *game = Of(number);
    return game ? game->endpoint->TrafficOwnerOf(car) : 0;
  }
  // What the referees found against our game since the last call, and what
  // the plugin logged.
  static Red::DynArray<Red::CString> Findings() {
    Red::DynArray<Red::CString> out;
    for (const auto &line : std::exchange(The().findings, {}))
      out.PushBack(line.c_str());
    return out;
  }
  static Red::DynArray<Red::CString> EngineAsked() {
    Red::DynArray<Red::CString> out;
    for (const auto &[name, times] : EngineCalls())
      out.PushBack(std::format("{} ({})", name, times).c_str());
    return out;
  }
  static Red::DynArray<Red::CString> Log() {
    Red::DynArray<Red::CString> out;
    for (const auto &line : std::exchange(Logged(), {}))
      out.PushBack(line.c_str());
    return out;
  }

  RTTI_IMPL_TYPEINFO(TandemBench);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace bench

RTTI_DEFINE_CLASS(bench::TandemBench, "TandemBench", {
  RTTI_METHOD(Role);
  RTTI_METHOD(Setting);
  RTTI_METHOD(Frame);
  RTTI_METHOD(Net);
  RTTI_METHOD(Latency);
  RTTI_METHOD(ReliableLag);
  RTTI_METHOD(NetBetweenNatives);
  RTTI_METHOD(NetAfterLists);
  RTTI_METHOD(Seconds);
  RTTI_METHOD(Partner);
  RTTI_METHOD(PartnerLeaves);
  RTTI_METHOD(PartnerId);
  RTTI_METHOD(PartnerAt);
  RTTI_METHOD(PartnerRefuses);
  RTTI_METHOD(PartnerCar);
  RTTI_METHOD(PartnerCarLamps);
  RTTI_METHOD(PartnerCarGone);
  RTTI_METHOD(PartnerNpc);
  RTTI_METHOD(PartnerNpcGone);
  RTTI_METHOD(PartnerCars);
  RTTI_METHOD(PartnerNpcs);
  RTTI_METHOD(PartnerTrade);
  RTTI_METHOD(PartnerTrades);
  RTTI_METHOD(PartnerSeesCarsOf);
  RTTI_METHOD(PartnerHeard);
  RTTI_METHOD(PartnerSeesOwner);
  RTTI_METHOD(Findings);
  RTTI_METHOD(EngineAsked);
  RTTI_METHOD(Log);
});
