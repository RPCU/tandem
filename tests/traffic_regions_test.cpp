// World vehicles of several owners through real endpoints over loopback UDP
// (docs/architecture/traffic.md, "Who owns an area"): a guest that owns its
// area shares its traffic, the players linked with it show proxies, every
// request goes to the vehicle's owner, and a vehicle is handed over when
// players part, with its state and its driver, never popped or doubled.

#include "ports.hpp"
#include "tandem/endpoint.hpp"
#include "tandem/mods.hpp"
#include "tandem/traffic.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <functional>

using namespace std::chrono_literals;
using namespace tandem;

namespace {
using proto::MakeTrafficId;
using test::NextPort;

constexpr Timing kQuick{
    .timeout = 1000ms, .takeover = 400ms, .digest = 100ms, .resyncCooldown = 200ms};
// For a test that runs one game alone a while (another's endpoint not
// updated): nobody is taken for gone meanwhile.
constexpr Timing kPatient{
    .timeout = 5000ms, .takeover = 400ms, .digest = 100ms, .resyncCooldown = 200ms};

// What one game does with its endpoint's street events: the proxies it
// shows, the vehicles it runs, and its answers to hand-overs (as Traffic.reds).
struct Game {
  Endpoint *endpoint{};
  std::set<proto::TrafficId> proxies, running;
  std::map<proto::TrafficId, proto::Vec3> where; // the vehicles we run
  std::map<proto::TrafficId, proto::TrafficHandoverState> took;
  std::set<proto::NpcId> npcProxies, npcs;
  std::vector<proto::TrafficId> asked;
  std::vector<proto::TrafficGone> left;
  std::vector<proto::Chase> chases;
  int duplicateSpawns{}, strayGones{}, moved{}, hits{}, vehicleHits{}, statuses{}, lost{};
  bool refuse{}, fail{};
  // holdGives: a give asked of us waits (Give, by the test).
  bool holdGives{};
  std::vector<events::TrafficGive> heldGives;
  // late: a take is not answered (our game is behind a loading screen); the
  // test answers for it (held).
  bool late{};
  std::vector<proto::TrafficId> held;

  void Announce(std::uint32_t counter, proto::Vec3 at, std::uint16_t flags = 0,
                bool racer = false) {
    const auto id = MakeTrafficId(endpoint->You(), counter);
    running.insert(id);
    endpoint->SendTrafficSpawn({.id = id, .record = 500 + counter, .position = at, .flags = flags},
                               racer);
    where[id] = at;
  }
  void Drive(proto::TrafficId id, proto::Vec3 at) {
    where[id] = at;
    endpoint->SendTrafficStates({.cars = {{.id = id, .position = at}}});
  }

  void Give(const events::TrafficGive &give) {
    // Our body stays as its proxy.
    running.erase(give.id);
    proxies.insert(give.id);
    endpoint->GiveTraffic({.id = give.id,
                           .to = give.to,
                           .position = where[give.id],
                           .velocity = {0.f, 7.f, 0.f},
                           .health = 0.6f,
                           .flags = proto::kTrafficLights});
  }

  void See(const std::vector<SessionEvent> &events) {
    for (const auto &event : events) {
      if (const auto *spawn = std::get_if<events::TrafficSpawned>(&event)) {
        duplicateSpawns += proxies.insert(spawn->spawn.id).second ? 0 : 1;
      } else if (const auto *gone = std::get_if<events::TrafficLeft>(&event)) {
        left.push_back(gone->gone);
        const bool known = proxies.erase(gone->gone.id) + running.erase(gone->gone.id) > 0;
        strayGones += known ? 0 : 1;
      } else if (const auto *m = std::get_if<events::TrafficMoved>(&event)) {
        moved += static_cast<int>(m->states.cars.size());
      } else if (std::holds_alternative<events::TrafficChanged>(event)) {
        ++statuses;
      } else if (std::holds_alternative<events::TrafficHitBy>(event)) {
        ++hits;
      } else if (std::holds_alternative<events::VehicleHitBy>(event)) {
        ++vehicleHits;
      } else if (const auto *chase = std::get_if<events::ChaseChanged>(&event)) {
        chases.push_back(chase->chase);
      } else if (const auto *give = std::get_if<events::TrafficGive>(&event)) {
        asked.push_back(give->id);
        if (holdGives) {
          heldGives.push_back(*give);
          continue;
        }
        if (refuse) {
          endpoint->AnswerTraffic(give->id, false);
          continue;
        }
        Give(*give);
      } else if (const auto *take = std::get_if<events::TrafficTake>(&event)) {
        if (late) {
          held.push_back(take->state.id);
          continue;
        }
        if (fail) {
          proxies.erase(take->state.id);
          endpoint->AnswerTraffic(take->state.id, false);
          continue;
        }
        // Our proxy is the real vehicle now.
        proxies.erase(take->state.id);
        running.insert(take->state.id);
        took[take->state.id] = take->state;
        where[take->state.id] = take->state.position;
        endpoint->AnswerTraffic(take->state.id, true);
      } else if (const auto *owner = std::get_if<events::TrafficOwnerChanged>(&event)) {
        if (owner->was == endpoint->You() && running.erase(owner->id) > 0) {
          proxies.insert(owner->id);
          ++lost; // taken from us without our giving it (our world was rebuilt)
        }
      } else if (const auto *spawn = std::get_if<events::HostNpcSpawn>(&event)) {
        npcProxies.insert(spawn->spawn.npc);
      } else if (const auto *take = std::get_if<events::NpcTake>(&event)) {
        npcProxies.erase(take->state.npc);
        npcs.insert(take->state.npc);
        endpoint->AdoptNpc(take->state.npc, true);
      } else if (const auto *owner = std::get_if<events::NpcOwnerChanged>(&event)) {
        if (owner->was == endpoint->You() && npcs.erase(owner->npc) > 0)
          npcProxies.insert(owner->npc);
      }
    }
  }
};

struct Session {
  std::unique_ptr<Endpoint> host, a, b;
  Game h, ga, gb;

  std::vector<Game *> Games() {
    std::vector<Game *> out{&h};
    if (a)
      out.push_back(&ga);
    if (b)
      out.push_back(&gb);
    return out;
  }
  bool Until(const std::function<bool()> &done, std::chrono::milliseconds limit = 3s) {
    const auto deadline = std::chrono::steady_clock::now() + limit;
    while (std::chrono::steady_clock::now() < deadline) {
      for (auto *game : Games())
        game->See(game->endpoint->Update(1ms));
      if (done())
        return true;
    }
    return false;
  }
  void For(std::chrono::milliseconds time) {
    Until([] { return false; }, time);
  }
};

void Place(Endpoint &endpoint, float x) { endpoint.SendLocalState({.position = {x, 0.f, 0.f}}); }

std::unique_ptr<Session> Start(bool three = false, Timing timing = kQuick) {
  const auto port = NextPort();
  std::string error;
  auto s = std::make_unique<Session>();
  s->host = Endpoint::Host({"host"}, port, error, timing);
  s->a = Endpoint::Join({"a"}, "127.0.0.1", port, error, timing);
  REQUIRE((s->host && s->a));
  if (three) {
    s->b = Endpoint::Join({"b"}, "127.0.0.1", port, error, timing);
    REQUIRE(s->b);
  }
  s->h.endpoint = s->host.get();
  s->ga.endpoint = s->a.get();
  s->gb.endpoint = s->b.get();
  REQUIRE(s->Until([&] {
    return s->a->Players().size() == (three ? 3u : 2u) && (!three || s->b->Players().size() == 3u);
  }));
  return s;
}

std::set<proto::TrafficId> Keys(const std::map<proto::TrafficId, proto::TrafficSpawn> &cars) {
  std::set<proto::TrafficId> out;
  for (const auto &[id, spawn] : cars)
    out.insert(id);
  return out;
}
} // namespace

TEST_CASE("a guest that owns its area shares its vehicles with the players linked with it") {
  auto s = Start(true);
  Place(*s->host, 0);
  Place(*s->a, 600);
  Place(*s->b, 0);
  // Apart: a runs its own street; the host keeps the record, nobody shows it.
  REQUIRE(s->Until([&] { return s->a->OwnsArea() && s->a->Linked().empty(); }));
  s->ga.Announce(1, {600.f, 10.f, 0.f});
  s->ga.Announce(2, {610.f, 0.f, 0.f}, proto::kTrafficParked);
  const auto one = MakeTrafficId(s->a->You(), 1), two = MakeTrafficId(s->a->You(), 2);
  REQUIRE(s->Until([&] { return s->host->SharedTraffic().size() == 2; }));
  s->ga.Drive(one, {600.f, 12.f, 0.f});
  s->For(300ms);
  // Where it is, all the same (once a second): a link shows it from there.
  CHECK(s->host->SharedTraffic().at(one).position.y == doctest::Approx(12.f));
  CHECK(s->h.proxies.empty());
  CHECK(s->gb.proxies.empty());
  CHECK(s->host->ProxiedTraffic().empty());
  CHECK(s->host->TrafficOwnerOf(one) == s->a->You());
  CHECK(s->a->OwnsTraffic(one));

  // a comes within 150 m: the host and b show both, with a's states.
  Place(*s->a, 120);
  REQUIRE(s->Until([&] { return s->h.proxies.size() == 2 && s->gb.proxies.size() == 2; }));
  CHECK(Keys(s->host->ProxiedTraffic()) == std::set<proto::TrafficId>{one, two});
  CHECK(Keys(s->b->ProxiedTraffic()) == std::set<proto::TrafficId>{one, two});
  CHECK(s->a->ProxiedTraffic().empty());
  s->ga.Drive(one, {118.f, 12.f, 0.f});
  s->a->SendTrafficStatus({.id = one, .health = 0.5f, .flags = proto::kTrafficLights});
  REQUIRE(s->Until([&] { return s->h.moved > 0 && s->gb.moved > 0 && s->gb.statuses > 0; }));
  CHECK(s->ga.moved == 0); // never its own back
  CHECK(s->host->TrafficStatuses().at(one).health == doctest::Approx(0.5f));

  // Nobody else speaks for a's vehicles.
  s->b->SendTrafficSpawn({.id = MakeTrafficId(s->a->You(), 9), .record = 1});
  s->b->SendTrafficStatus({.id = one, .health = 0.f, .flags = proto::kTrafficDestroyed});
  s->b->SendTrafficGone({.id = two});
  s->host->SendTrafficGone({.id = two});
  s->For(300ms);
  CHECK(s->host->SharedTraffic().size() == 2);
  CHECK(s->host->TrafficStatuses().at(one).health == doctest::Approx(0.5f));

  // Deep in the host's region a's game no longer announces new vehicles
  // (the host's does), but still speaks for its own.
  Place(*s->a, 20);
  REQUIRE(s->Until([&] { return !s->a->OwnsArea(); }));
  s->ga.Announce(3, {20.f, 5.f, 0.f});
  s->a->SendTrafficGone({.id = two});
  s->For(300ms);
  CHECK_FALSE(s->host->SharedTraffic().contains(MakeTrafficId(s->a->You(), 3)));
  CHECK_FALSE(s->host->SharedTraffic().contains(two));
  CHECK_FALSE(s->h.proxies.contains(two));
  CHECK(s->h.duplicateSpawns + s->gb.duplicateSpawns == 0);
  CHECK(s->h.strayGones + s->gb.strayGones == 0);

  // Except a police car with its crew aboard (traffic::UnitAboard): its
  // units are a's NPCs, shared, seated in its proxy. Not one parked.
  s->ga.Announce(4, {20.f, 8.f, 0.f}, proto::kTrafficPolice);
  s->ga.Announce(5, {20.f, 11.f, 0.f}, proto::kTrafficPolice | proto::kTrafficParked);
  REQUIRE(
      s->Until([&] { return s->host->SharedTraffic().contains(MakeTrafficId(s->a->You(), 4)); }));
  s->For(300ms);
  CHECK_FALSE(s->host->SharedTraffic().contains(MakeTrafficId(s->a->You(), 5)));

  // And a racer of a's (or a car its V drives remotely: traffic::RacerOurs),
  // as Traffic.reds announces it: its partners follow it wherever it goes.
  s->ga.Announce(6, {20.f, 14.f, 0.f}, 0, true);
  REQUIRE(
      s->Until([&] { return s->host->SharedTraffic().contains(MakeTrafficId(s->a->You(), 6)); }));

  // Apart again: their proxies go.
  Place(*s->a, 600);
  REQUIRE(s->Until([&] { return s->h.proxies.empty() && s->gb.proxies.empty(); }));
  CHECK(s->host->SharedTraffic().contains(one)); // still a's, in the record
}

TEST_CASE("hits, claims, tyres, rams and chases of a guest's vehicle reach that guest") {
  auto s = Start(true);
  Place(*s->host, 0);
  Place(*s->a, 300);
  Place(*s->b, 280);
  REQUIRE(s->Until([&] { return s->a->OwnsArea() && s->a->Linked().size() == 1; }));
  s->ga.Announce(1, {290.f, 0.f, 0.f});
  s->ga.Announce(2, {295.f, 0.f, 0.f});
  const auto one = MakeTrafficId(s->a->You(), 1), two = MakeTrafficId(s->a->You(), 2);
  REQUIRE(s->Until([&] { return s->gb.proxies.size() == 2; }));
  CHECK(s->h.proxies.empty()); // the host is 300 m away: not linked

  // b's ram and its shot at a tyre: to a, not the host.
  s->b->SendTrafficHit({.id = one, .damage = 200.f, .flags = proto::kTrafficHitCollision});
  s->b->SendVehicleHit(
      {.vehicle = proto::StreetCar(one), .flags = proto::kVehicleHitTyre, .tyre = 1});
  REQUIRE(s->Until([&] { return s->ga.hits == 1 && s->ga.vehicleHits == 1; }));
  CHECK(s->h.hits + s->h.vehicleHits == 0);
  // a's own hit on its vehicle is its game's.
  s->a->SendTrafficHit({.id = one, .damage = 5.f});
  s->For(200ms);
  CHECK(s->ga.hits == 1);

  // a's chase after b: b hears it; b cannot say a's vehicle chases.
  s->a->SendChase({.vehicle = one, .target = s->b->You(), .flags = proto::kChaseRamming});
  REQUIRE(s->Until([&] { return !s->gb.chases.empty(); }));
  CHECK(s->gb.chases.back().target == s->b->You());
  CHECK(s->b->Chases().contains(one));
  s->b->SendChase({.vehicle = one, .target = s->a->You()});
  s->For(200ms);
  CHECK(s->host->Chases().at(one).target == s->b->You());

  // b gets into a's second car: a decides, everyone hears whose it is.
  s->b->ClaimTraffic(two, 1);
  REQUIRE(s->Until([&] {
    return !s->ga.left.empty() && !s->gb.left.empty() && !s->host->SharedTraffic().contains(two);
  }));
  CHECK(s->ga.left.back().reason == proto::kTrafficTaken);
  CHECK(s->ga.left.back().player == s->b->You());
  CHECK(s->gb.left.back().player == s->b->You());
  // A second claim on it finds nothing.
  s->host->ClaimTraffic(two, 1);
  s->For(200ms);
  CHECK(s->ga.left.size() == 1);

  // The chase ends with its target.
  s->a->SendChase({.vehicle = one, .target = proto::kNoPlayer});
  REQUIRE(s->Until([&] { return s->gb.chases.back().target == proto::kNoPlayer; }));
}

TEST_CASE("a chase's target leaves: the game that runs the vehicle ends it, the host says nothing "
          "to it") {
  auto s = Start(true);
  Place(*s->host, 0);
  Place(*s->a, 300);
  Place(*s->b, 280);
  REQUIRE(s->Until([&] { return s->a->OwnsArea() && s->a->Linked().size() == 1; }));
  s->ga.Announce(1, {290.f, 0.f, 0.f});
  const auto one = MakeTrafficId(s->a->You(), 1);
  REQUIRE(s->Until([&] { return s->gb.proxies.contains(one); }));
  s->a->SendChase({.vehicle = one, .target = s->b->You()});
  REQUIRE(s->Until([&] { return s->host->Chases().contains(one) && !s->gb.chases.empty(); }));

  // What a's game hears from now on (the referee's authority.not-owner: the
  // host sent Chase about a vehicle a's game runs, a party of four).
  int heard = 0;
  s->a->SetWireTap([&](Endpoint::Wire way, proto::PlayerId, const proto::Message &message) {
    if (way == Endpoint::Wire::In && std::holds_alternative<proto::Chase>(message))
      ++heard;
  });
  s->ga.chases.clear();
  s->b->Leave("bye");
  REQUIRE(s->Until([&] { return !s->host->Chases().contains(one) && !s->ga.chases.empty(); }));
  s->For(300ms);
  CHECK(s->ga.chases.back().target == proto::kNoPlayer); // a's own record ended it
  CHECK_FALSE(s->a->Chases().contains(one));
  CHECK(heard == 0);
}

TEST_CASE("players part: a vehicle goes to the one beside it with its state and its driver") {
  auto s = Start(true);
  Place(*s->host, 0);
  Place(*s->a, 70);
  Place(*s->b, 400);
  REQUIRE(s->Until([&] { return s->a->Linked().size() == 1 && s->a->OwnsArea(); }));
  s->ga.Announce(1, {30.f, 0.f, 0.f}, proto::kTrafficLights);
  const auto car = MakeTrafficId(s->a->You(), 1);
  // Its driver: a's NPC, seated in it.
  const auto driver = regions::MakeNpcId(s->a->You(), 1);
  s->a->SendNpcSpawn({.npc = driver, .record = 9, .position = {30.f, 0.f, 0.f}});
  s->a->SendNpcSeat({.npc = driver, .owner = proto::TrafficSeatOwner(car), .seat = 7});
  s->ga.npcs.insert(driver);
  REQUIRE(s->Until([&] { return s->h.proxies.contains(car) && s->h.npcProxies.contains(driver); }));
  // Meeting moves nothing: both keep what they run.
  s->For(500ms);
  CHECK(s->ga.asked.empty());
  CHECK(s->a->OwnsTraffic(car));

  // a walks off; the host stands 30 m from the car: the host runs it now.
  Place(*s->a, 140);
  REQUIRE(s->Until([&] { return s->h.running.contains(car) && s->host->OwnsTraffic(car); }));
  REQUIRE(s->Until([&] { return s->host->TrafficHandovers() == 1; }));
  // The state came with it.
  const auto &state = s->h.took.at(car);
  CHECK(state.from == s->a->You());
  CHECK(state.health == doctest::Approx(0.6f));
  CHECK(state.velocity.y == doctest::Approx(7.f));
  CHECK((state.handover & proto::kHandoverInherited) == 0);
  // No pop: the giver's body is a proxy, the receiver's proxy runs.
  CHECK(s->ga.proxies == std::set<proto::TrafficId>{car});
  CHECK(s->ga.running.empty());
  CHECK(s->h.proxies.empty());
  // Its driver went with it, still in its seat.
  REQUIRE(s->Until([&] { return s->host->NpcOwner(driver) == 1u && s->h.npcs.contains(driver); }));
  CHECK(s->a->NpcOwner(driver) == 1u);
  REQUIRE(s->Until([&] { return s->a->TrafficOwnerOf(car) == 1u; }));
  // The record says how it stood when given.
  CHECK(s->host->TrafficStatuses().at(car).health == doctest::Approx(0.6f));

  // The new owner's word counts, the old owner's no longer.
  s->h.Drive(car, {32.f, 0.f, 0.f});
  REQUIRE(s->Until([&] { return s->ga.moved > 0; }));
  s->a->SendTrafficGone({.id = car});
  s->a->SendTrafficStatus({.id = car, .health = 0.f});
  s->For(200ms);
  CHECK(s->host->SharedTraffic().contains(car));
  // A hit on it from a goes to its new owner.
  s->a->SendTrafficHit({.id = car, .damage = 50.f});
  REQUIRE(s->Until([&] { return s->h.hits == 1; }));

  // And back: the host walks off, a comes back to it.
  Place(*s->host, -60);
  Place(*s->a, 45); // 13 m from the car: not on top of it (regions::ClearOf)
  REQUIRE(s->Until([&] { return s->ga.running.contains(car) && s->a->OwnsTraffic(car); }));
  REQUIRE(s->Until([&] { return s->host->TrafficOwnerOf(car) == s->a->You(); }));
  CHECK(s->h.proxies == std::set<proto::TrafficId>{car});
  // b, far off all along, never saw any of it.
  CHECK(s->gb.proxies.empty());
  CHECK(s->h.duplicateSpawns + s->ga.duplicateSpawns + s->gb.duplicateSpawns == 0);
  CHECK(s->h.strayGones + s->ga.strayGones + s->gb.strayGones == 0);
}

TEST_CASE("a vehicle on top of a player's V is not handed to that player until it is clear") {
  auto s = Start(true);
  Place(*s->host, 0);
  Place(*s->a, 70);
  Place(*s->b, 400);
  REQUIRE(s->Until([&] { return s->a->Linked().size() == 1 && s->a->OwnsArea(); }));
  // a's car, 2 m from the host's V: it ran into it, or carries it.
  s->ga.Announce(1, {2.f, 0.f, 0.f});
  const auto car = MakeTrafficId(s->a->You(), 1);
  REQUIRE(s->Until([&] { return s->h.proxies.contains(car); }));
  // a walks off: any other car would be the host's now. This one stays a's.
  Place(*s->a, 140);
  s->For(1500ms);
  CHECK(s->ga.asked.empty());
  CHECK(s->a->OwnsTraffic(car));
  CHECK(s->host->TrafficHandovers() == 0);
  // It drives clear of the host's V: handed over like any other.
  s->ga.Drive(car, {30.f, 0.f, 0.f});
  REQUIRE(s->Until([&] { return s->h.running.contains(car) && s->host->OwnsTraffic(car); }));
}

TEST_CASE("a vehicle driven remotely is its driver's game's, and stays so while it drives") {
  auto s = Start(true);
  Place(*s->host, 0);
  Place(*s->a, 70);
  Place(*s->b, 400);
  REQUIRE(s->Until([&] { return s->a->Linked().size() == 1 && s->a->OwnsArea(); }));
  // The host's car, 40 m from the host's V and 30 m from a's: a's quickhack
  // takes control of it (its game drives its proxy, its V stays put).
  s->h.Announce(1, {40.f, 0.f, 0.f});
  const auto car = MakeTrafficId(s->host->You(), 1);
  REQUIRE(s->Until([&] { return s->ga.proxies.contains(car); }));
  const auto vehicle = static_cast<std::uint32_t>(proto::RemoteSort::Vehicle);
  s->a->SetLocalActivity({.kind = proto::ActivityKind::Remote,
                          .device = 77,
                          .entry = vehicle,
                          .anchor = {40.f, 0.f, 0.f},
                          .traffic = car});
  // Handed to a at once (no distance rule), with its state.
  REQUIRE(s->Until([&] { return s->ga.running.contains(car) && s->a->OwnsTraffic(car); }));
  REQUIRE(s->Until([&] { return s->host->TrafficOwnerOf(car) == s->a->You(); }));
  CHECK(s->h.proxies.contains(car));
  CHECK(s->h.asked == std::vector<proto::TrafficId>{car}); // given once, by the host
  s->h.asked.clear();
  // a drives it beside the host's V and away from its own: the rule that
  // gives a car to the V beside it does not take it from its driver.
  s->ga.Drive(car, {10.f, 0.f, 0.f});
  Place(*s->a, 140);
  s->For(1500ms);
  CHECK(s->a->OwnsTraffic(car));
  CHECK(s->h.asked.empty());
  CHECK(s->ga.asked.empty());
  // b's takeover of it meanwhile asks nothing of a (its game refuses it).
  s->b->SetLocalActivity({.kind = proto::ActivityKind::Remote, .entry = vehicle, .traffic = car});
  s->For(500ms);
  CHECK(s->a->OwnsTraffic(car));
  CHECK(s->ga.asked.empty());
  s->b->SetLocalActivity({});
  // Out of the car: a car like any other, the host's again by the usual rule.
  s->a->SetLocalActivity({});
  REQUIRE(s->Until([&] { return s->h.running.contains(car) && s->host->OwnsTraffic(car); }));
  CHECK(s->h.duplicateSpawns + s->ga.duplicateSpawns + s->gb.duplicateSpawns == 0);
}

TEST_CASE("a vehicle handed to a third player: the others show it from its new owner") {
  auto s = Start(true);
  Place(*s->host, 0);
  Place(*s->a, -40);
  Place(*s->b, 60);
  REQUIRE(s->Until([&] { return s->a->Linked().size() == 2 && s->b->OwnsArea(); }));
  s->gb.Announce(1, {50.f, 0.f, 0.f});
  const auto car = MakeTrafficId(s->b->You(), 1);
  REQUIRE(s->Until([&] { return s->h.proxies.contains(car) && s->ga.proxies.contains(car); }));
  // b leaves; the host outranks a: the host takes it, a sees the new owner.
  Place(*s->b, 140);
  REQUIRE(s->Until([&] { return s->h.running.contains(car); }));
  REQUIRE(s->Until([&] { return s->a->TrafficOwnerOf(car) == 1u; }));
  CHECK(s->ga.proxies.contains(car));
  CHECK(s->ga.duplicateSpawns == 0);
}

// A claim the host passed on to the vehicle's owner, which gave it away
// before the claim reached it: `claimer` 'a' or the host, b gives the car
// to `taker`.
void ClaimCrossesGive(bool hostTakes, bool hostClaims) {
  auto s = Start(true);
  Place(*s->host, 0);
  Place(*s->a, -40.f);
  Place(*s->b, hostTakes ? 60.f : 100.f);
  REQUIRE(s->Until([&] { return s->a->Linked().size() == 2 && s->b->OwnsArea(); }));
  const float at = hostTakes ? 50.f : 80.f;
  s->gb.Announce(1, {at, 0.f, 0.f});
  const auto car = MakeTrafficId(s->b->You(), 1);
  REQUIRE(s->Until([&] { return s->h.proxies.contains(car) && s->ga.proxies.contains(car); }));
  if (!hostTakes)
    Place(*s->a, 75.f); // 5 m from the car, the host 80 m: a takes it
  s->For(1600ms);       // shown long enough everywhere (traffic::ShownLongEnough)
  // b walks off; the host asks b to give the car, b's game takes its time.
  s->gb.holdGives = true;
  Place(*s->b, hostTakes ? 140.f : 170.f);
  REQUIRE(s->Until([&] { return !s->gb.heldGives.empty(); }));
  // A V gets into it: the host passes the claim on to b, which has not
  // heard it yet when its game gives the car.
  auto &claimer = hostClaims ? *s->host : *s->a;
  claimer.ClaimTraffic(car, 1);
  const auto deadline = std::chrono::steady_clock::now() + 200ms;
  while (std::chrono::steady_clock::now() < deadline) {
    s->h.See(s->host->Update(1ms));
    s->ga.See(s->a->Update(1ms));
  }
  s->gb.Give(s->gb.heldGives.front());
  // The claim is granted all the same, by the car's new owner.
  const auto taken = [&](const Game &game) {
    return std::ranges::any_of(game.left, [&](const proto::TrafficGone &gone) {
      return gone.id == car && gone.reason == proto::kTrafficTaken && gone.player == claimer.You();
    });
  };
  REQUIRE(s->Until([&] { return taken(s->h) && taken(s->ga) && taken(s->gb); }));
  CHECK_FALSE(s->host->SharedTraffic().contains(car));
  CHECK_FALSE(s->a->OwnsTraffic(car));
  CHECK(s->h.running.empty());
  CHECK(s->ga.running.empty());
}

TEST_CASE("a claim that crosses its car's hand-over goes on to the new owner") {
  SUBCASE("the host takes the car, a guest claims it") { ClaimCrossesGive(true, false); }
  SUBCASE("the host takes the car and claims it") { ClaimCrossesGive(true, true); }
  SUBCASE("the guest that takes the car claims it") { ClaimCrossesGive(false, false); }
}

TEST_CASE("a vehicle handed over keeps its dents: its new owner's word is newer than its giver's") {
  auto s = Start(true);
  Place(*s->host, 0);
  Place(*s->a, -40);
  Place(*s->b, 60);
  REQUIRE(s->Until([&] { return s->a->Linked().size() == 2 && s->b->OwnsArea(); }));
  // The host numbers its damage states first (its own car), b later: b's
  // count is ahead of the host's.
  s->host->SetVehicleDamage({.vehicle = proto::PlayerCar(s->host->You()), .health = 0.9f});
  s->For(300ms);
  s->gb.Announce(1, {50.f, 0.f, 0.f});
  const auto car = MakeTrafficId(s->b->You(), 1);
  const auto named = proto::StreetCar(car);
  REQUIRE(s->Until([&] { return s->h.proxies.contains(car) && s->ga.proxies.contains(car); }));
  const auto gridOn = [&](Endpoint &endpoint, std::size_t cell) -> int {
    const auto &damages = endpoint.VehicleDamages();
    const auto it = damages.find(named);
    return it == damages.end() ? -1 : it->second.grid[cell];
  };
  // b's car is dented in a crash on b's screen: everyone shows its dents.
  proto::VehicleDamage dented{.vehicle = named, .record = 501};
  dented.grid[13] = 200;
  for (std::uint8_t i = 1; i <= 5; ++i) {
    dented.grid[0] = i;
    s->b->SetVehicleDamage(dented);
  }
  REQUIRE(s->Until([&] { return gridOn(*s->a, 13) == 200 && gridOn(*s->a, 0) == 5; }));
  const auto given = s->a->VehicleDamages().at(named).revision;

  // b leaves: the host runs it now, and its next dent reaches a.
  Place(*s->b, 140);
  REQUIRE(s->Until([&] { return s->host->OwnsTraffic(car) && s->a->TrafficOwnerOf(car) == 1u; }));
  auto more = dented;
  more.grid[1] = 255;
  s->host->SetVehicleDamage(more);
  REQUIRE(s->Until([&] { return gridOn(*s->a, 1) == 255; }));
  CHECK(gridOn(*s->a, 13) == 200);
  CHECK(vehiclecombat::Supersedes({.revision = given}, s->a->VehicleDamages().at(named)));
}

TEST_CASE("a vehicle is handed only to a game that has shown it a while (its body)") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 70);
  REQUIRE(s->Until([&] { return s->a->Linked().size() == 1 && s->a->OwnsArea(); }));
  // a announces a car 100 m from its V and 30 m from the host's: the host's
  // by the distance rule, but its game has no body for it yet.
  s->ga.Announce(1, {-30.f, 0.f, 0.f});
  const auto car = MakeTrafficId(s->a->You(), 1);
  REQUIRE(s->Until([&] { return s->h.proxies.contains(car); }));
  s->For(800ms);
  CHECK(s->ga.asked.empty());
  CHECK(s->a->OwnsTraffic(car));
  // Shown long enough: handed over, and taken.
  REQUIRE(s->Until([&] { return s->h.running.contains(car) && s->host->OwnsTraffic(car); }, 5s));
  CHECK(s->ga.asked.size() == 1);
}

TEST_CASE("an owner may refuse; a receiver that cannot run it gives it back to its giver") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 70);
  REQUIRE(s->Until([&] { return s->a->Linked().size() == 1 && s->a->OwnsArea(); }));
  s->ga.Announce(1, {30.f, 0.f, 0.f});
  const auto car = MakeTrafficId(s->a->You(), 1);
  REQUIRE(s->Until([&] { return s->h.proxies.contains(car); }));
  // a refuses (its V is getting in): asked again only after a while.
  s->ga.refuse = true;
  Place(*s->a, 140);
  REQUIRE(s->Until([&] { return !s->ga.asked.empty(); }, 5s));
  s->For(1500ms);
  CHECK(s->ga.asked.size() == 1);
  CHECK(s->a->OwnsTraffic(car));
  // a gives it, the host cannot run it (no body there): back to a, which
  // runs it again where it stands; the host shows it again. Never dropped,
  // never announced anew (pair-crowd-crossings 2026-12-05).
  s->ga.refuse = false;
  s->h.fail = true;
  REQUIRE(s->Until([&] { return s->ga.asked.size() == 2; }, 8s));
  REQUIRE(s->Until([&] {
    return s->ga.running.contains(car) && s->a->OwnsTraffic(car) &&
           s->host->TrafficOwnerOf(car) == s->a->You() && s->h.proxies.contains(car);
  }));
  CHECK(s->host->SharedTraffic().contains(car));
  CHECK((s->ga.took.at(car).handover & proto::kHandoverInherited) != 0);
  CHECK(s->ga.left.empty());
  // Left alone a while: not offered again at once.
  s->For(1500ms);
  CHECK(s->ga.asked.size() == 2);
  // Then given again, and taken.
  s->h.fail = false;
  REQUIRE(s->Until([&] { return s->h.running.contains(car) && s->host->OwnsTraffic(car); }, 8s));
  CHECK(s->ga.asked.size() == 3);
  CHECK(s->h.duplicateSpawns + s->ga.duplicateSpawns == 0);
  CHECK(s->h.strayGones + s->ga.strayGones == 0);
}

TEST_CASE("a guest that took a car and refuses to give it on keeps running it") {
  // Pass 6: its refusal of the give was read as a refusal of the take it
  // had accepted long before, and its endpoint forgot the car its game
  // still ran (the others' copies frozen, hand-overs asked for ever).
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 70);
  REQUIRE(s->Until([&] { return s->a->Linked().size() == 1; }));
  // The host's car beside a's V: a takes it.
  s->h.Announce(1, {100.f, 0.f, 0.f});
  const auto car = MakeTrafficId(s->host->You(), 1);
  REQUIRE(s->Until([&] { return s->ga.running.contains(car) && s->a->OwnsTraffic(car); }, 8s));
  // The host's V goes to it, a's away: asked to give it, a's game refuses.
  s->ga.refuse = true;
  Place(*s->host, 110);
  Place(*s->a, 220);
  REQUIRE(s->Until([&] { return !s->ga.asked.empty(); }, 8s));
  s->For(500ms);
  CHECK(s->a->OwnsTraffic(car));
  CHECK(s->a->SharedTraffic().contains(car));
  CHECK(s->host->TrafficOwnerOf(car) == s->a->You());
  CHECK(s->ga.left.empty());
}

TEST_CASE("a taker that answers late: its refusal still sends the vehicle back, once") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 70);
  REQUIRE(s->Until([&] { return s->a->Linked().size() == 1 && s->a->OwnsArea(); }));
  // a's car 30 m from the host's V: the host's by the distance rule, but its
  // game does not answer the take (a loading screen).
  s->h.late = true;
  s->ga.Announce(1, {-30.f, 0.f, 0.f});
  const auto car = MakeTrafficId(s->a->You(), 1);
  REQUIRE(s->Until([&] { return s->h.held.size() == 1; }, 8s));
  CHECK(s->h.held.front() == car);
  // The host's retries run out with no answer: the session still says the
  // host runs it.
  s->For(4500ms);
  CHECK(s->h.held.size() == 1); // told once
  CHECK(s->host->TrafficOwnerOf(car) == 1u);
  // The host's game is back and cannot run it (no body there): back to a,
  // never left with nobody, never dropped.
  s->h.late = false;
  s->h.proxies.erase(car);
  s->host->AnswerTraffic(car, false);
  REQUIRE(s->Until([&] {
    return s->ga.running.contains(car) && s->a->OwnsTraffic(car) &&
           s->host->TrafficOwnerOf(car) == s->a->You() && s->h.proxies.contains(car);
  }));
  CHECK(s->host->SharedTraffic().contains(car));
  CHECK(s->ga.left.empty());
  // Said twice: nothing more happens to it.
  s->host->AnswerTraffic(car, false);
  s->For(500ms);
  CHECK(s->a->OwnsTraffic(car));
  CHECK(s->host->SharedTraffic().contains(car));
  CHECK(s->ga.left.empty());
  CHECK(s->h.strayGones + s->ga.strayGones == 0);
}

TEST_CASE("a guest taker says nothing for its game: a state sent again waits for its answer") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 70);
  REQUIRE(s->Until([&] { return s->a->Linked().size() == 1; }));
  // The host's car 30 m from a's V: a's by the distance rule; a's game does
  // not answer.
  s->ga.late = true;
  s->h.Announce(1, {100.f, 0.f, 0.f});
  const auto car = MakeTrafficId(s->host->You(), 1);
  REQUIRE(s->Until([&] { return s->ga.held.size() == 1; }, 8s));
  // Sent again by the host, a second later, three times: a's endpoint does
  // not accept in its game's place, and its game is told once.
  s->For(4500ms);
  CHECK(s->ga.held.size() == 1);
  // a's game refuses, late: back to the host, which runs it again.
  s->ga.late = false;
  s->ga.proxies.erase(car);
  s->a->AnswerTraffic(car, false);
  REQUIRE(s->Until([&] { return s->h.running.contains(car) && s->host->OwnsTraffic(car); }));
  CHECK(s->host->SharedTraffic().contains(car));
  CHECK(s->h.left.empty());
  // A duplicate of that answer changes nothing.
  s->a->AnswerTraffic(car, false);
  s->For(500ms);
  CHECK(s->host->OwnsTraffic(car));
  CHECK(s->host->SharedTraffic().contains(car));
  CHECK(s->h.strayGones + s->ga.strayGones == 0);
}

TEST_CASE("a give sent again after our game took the car and gave it on is not taken twice") {
  auto s = Start(false, kPatient);
  Place(*s->host, 0);
  Place(*s->a, 70);
  REQUIRE(s->Until([&] { return s->a->Linked().size() == 1; }));
  s->ga.late = true;
  s->h.Announce(1, {100.f, 0.f, 0.f});
  const auto car = MakeTrafficId(s->host->You(), 1);
  REQUIRE(s->Until([&] { return s->ga.held.size() == 1; }, 8s));
  // a's answer is slow: the host sends its give again a second later, and
  // a's endpoint has not heard that yet.
  const auto until = std::chrono::steady_clock::now() + 1500ms;
  while (std::chrono::steady_clock::now() < until)
    s->h.See(s->host->Update(1ms));
  // a's game takes the car, then gives it on at once: the host's V came up
  // to it, and keeps it.
  Place(*s->host, 95);
  s->a->AnswerTraffic(car, true);
  s->a->GiveTraffic({.id = car, .to = s->host->You(), .position = {100.f, 0.f, 0.f}});
  REQUIRE(s->Until([&] { return s->host->OwnsTraffic(car) && s->h.running.contains(car); }));
  s->For(500ms);
  // The give heard again was the old one: a runs nothing (two games ran the
  // car, the referee's authority.not-owner in parties of four).
  CHECK_FALSE(s->a->OwnsTraffic(car));
  CHECK(s->ga.held.size() == 1);
  CHECK(s->host->TrafficOwnerOf(car) == s->host->You());
}

namespace {
// A car of `game`'s with two riders in it, announced; its id.
proto::TrafficId WithRiders(Game &game, proto::Vec3 at) {
  game.Announce(1, at);
  const auto car = MakeTrafficId(game.endpoint->You(), 1);
  for (const std::uint32_t n : {1u, 2u}) {
    const auto rider = regions::MakeNpcId(game.endpoint->You(), n);
    game.endpoint->SendNpcSpawn({.npc = rider, .record = 9, .position = at});
    game.endpoint->SendNpcSeat(
        {.npc = rider, .owner = proto::TrafficSeatOwner(car), .seat = 6 + n});
    game.npcs.insert(rider);
  }
  return car;
}
} // namespace

TEST_CASE("a car and its riders are given only to a player that was told of them") {
  // outcomes-defeat-credit-host, 2026-12-26: a street car of the host's left
  // its world by itself 1.4 s after a guest joined, before the link that tells
  // the guest of the host's street, and was given to it with its two riders
  // (ids.unknown-npc). The referee watches both endpoints.
  for (const bool bodyLeft : {true, false}) {
    CAPTURE(bodyLeft);
    const auto port = NextPort();
    std::string error;
    auto s = std::make_unique<Session>();
    s->host = Endpoint::Host({"host"}, port, error, kQuick);
    REQUIRE(s->host);
    s->h.endpoint = s->host.get();
    // The host plays, its street shared, before the guest joins: linked with
    // nobody until it says where it is (regions::Links::Wait).
    Place(*s->host, 0);
    const auto car = WithRiders(s->h, {30.f, 0.f, 0.f});
    s->For(400ms);
    s->a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kQuick);
    REQUIRE(s->a);
    s->ga.endpoint = s->a.get();
    REQUIRE(s->Until([&] { return s->a->Players().size() == 2; }));
    REQUIRE(s->host->Linked().empty());
    REQUIRE(s->ga.proxies.empty());
    // Traffic.reds HandsLost: its body is gone here, a partner's V near it.
    s->h.fail = bodyLeft;
    s->h.Give({.id = car, .to = s->a->You()});
    s->For(500ms);
    // Nothing of it reaches the guest.
    CHECK(s->ga.took.empty());
    CHECK(s->ga.left.empty());
    CHECK(s->ga.npcs.empty());
    CHECK(s->ga.npcProxies.empty());
    // As with nobody near: gone when its giver has no body of it any more,
    // else its giver's still. Its riders were never anybody else's.
    CHECK(s->host->SharedTraffic().contains(car) == !bodyLeft);
    CHECK(s->h.running.contains(car) == !bodyLeft);
    for (const std::uint32_t n : {1u, 2u}) {
      const auto rider = regions::MakeNpcId(s->host->You(), n);
      CHECK(s->host->NpcOwner(rider) == s->host->You());
      CHECK(s->h.npcs.contains(rider));
      s->host->SendNpcGone({.npc = rider}); // the host's game says so itself
    }
    CHECK(s->host->SharedNpcs().empty());
    // Told of them, it is given what stands: the link, the shown while.
    if (!bodyLeft) {
      Place(*s->a, 45);
      REQUIRE(s->Until([&] { return s->ga.proxies.contains(car); }));
      s->h.Give({.id = car, .to = s->a->You()});
      REQUIRE(s->Until([&] { return s->ga.running.contains(car); }));
      CHECK(s->host->TrafficOwnerOf(car) == s->a->You());
    }
  }
}

TEST_CASE("a guest gives a car to a third player that was not told of it: it stays the giver's") {
  auto s = Start(true);
  Place(*s->host, 0);
  Place(*s->a, 120);
  Place(*s->b, 900);
  REQUIRE(s->Until([&] { return s->a->Linked().size() == 1 && s->a->OwnsArea(); }));
  const auto car = WithRiders(s->ga, {125.f, 0.f, 0.f});
  const auto rider = regions::MakeNpcId(s->a->You(), 1);
  REQUIRE(s->Until([&] { return s->h.proxies.contains(car) && s->h.npcProxies.size() == 2; }));
  s->ga.Give({.id = car, .to = s->b->You()});
  REQUIRE(s->Until([&] { return s->ga.running.contains(car); }));
  s->For(300ms);
  CHECK(s->a->OwnsTraffic(car));
  CHECK(s->host->TrafficOwnerOf(car) == s->a->You());
  CHECK(s->host->NpcOwner(rider) == s->a->You());
  CHECK(s->ga.npcs.contains(rider));
  CHECK(s->h.proxies == std::set<proto::TrafficId>{car}); // the host shows it all along
  CHECK(s->gb.took.empty());
  CHECK(s->gb.left.empty());
  CHECK(s->gb.npcs.empty());
  CHECK(s->h.duplicateSpawns + s->ga.duplicateSpawns == 0);
  // An NPC on foot the same: with nobody to run it, it goes.
  s->a->GiveNpc({.npc = rider, .to = s->b->You()});
  REQUIRE(s->Until([&] { return !s->host->SharedNpcs().contains(rider); }));
  CHECK(s->gb.npcs.empty());
  // And given again later, to one that was: its give is heard.
  s->ga.Give({.id = car, .to = s->host->You()});
  REQUIRE(s->Until([&] { return s->h.running.contains(car); }));
}

TEST_CASE("an owner that vanishes: its vehicles go to the player near them, the rest go") {
  auto s = Start(true);
  Place(*s->host, 0);
  Place(*s->a, 70);
  Place(*s->b, 60);
  REQUIRE(s->Until([&] { return s->a->Linked().size() == 2 && s->a->OwnsArea(); }));
  s->ga.Announce(1, {30.f, 0.f, 0.f});
  s->ga.Announce(2, {40.f, 300.f, 0.f});
  const auto near = MakeTrafficId(s->a->You(), 1), far = MakeTrafficId(s->a->You(), 2);
  REQUIRE(
      s->Until([&] { return s->host->SharedTraffic().size() == 2 && s->gb.proxies.size() == 2; }));
  // a is gone without a goodbye.
  s->a.reset();
  REQUIRE(s->Until([&] { return s->h.running.contains(near); }, 4s));
  CHECK(s->host->OwnsTraffic(near));
  CHECK((s->h.took.at(near).handover & proto::kHandoverInherited) != 0);
  REQUIRE(s->Until([&] { return !s->host->SharedTraffic().contains(far); }));
  REQUIRE(
      s->Until([&] { return s->b->TrafficOwnerOf(near) == 1u && !s->gb.proxies.contains(far); }));
  CHECK(s->gb.proxies == std::set<proto::TrafficId>{near});
  CHECK(s->host->TrafficInherited() == 1);
}

TEST_CASE("a car of the lanes that says no driver is still one for who inherits it") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 70);
  REQUIRE(s->Until([&] { return s->a->Linked().size() == 1 && s->a->OwnsArea(); }));
  constexpr std::uint16_t kEmpty = proto::kTrafficParked | proto::kTrafficLights;
  s->ga.Announce(1, {30.f, 0.f, 0.f}, kEmpty | proto::kTrafficLane);
  s->ga.Announce(2, {40.f, 0.f, 0.f}, kEmpty);
  s->ga.Announce(3, {20.f, 0.f, 0.f}, proto::kTrafficLights | proto::kTrafficLane);
  const auto lane = MakeTrafficId(s->a->You(), 1), parked = MakeTrafficId(s->a->You(), 2),
             killed = MakeTrafficId(s->a->You(), 3);
  // The third one's driver, shot at the wheel.
  const auto driver = regions::MakeNpcId(s->a->You(), 1);
  s->a->SendNpcSpawn({.npc = driver, .record = 9, .position = {20.f, 0.f, 0.f}});
  s->a->SendNpcSeat({.npc = driver,
                     .owner = proto::TrafficSeatOwner(killed),
                     .seat = mods::NameHash("seat_front_left")});
  s->ga.npcs.insert(driver);
  REQUIRE(s->Until([&] { return s->h.npcProxies.contains(driver) && s->h.proxies.size() == 3; }));
  // It says "no driver" of all three as they stand.
  s->a->SendNpcHealth({.npc = driver, .health = 0.f});
  s->a->SendTrafficStatus({.id = lane, .health = 0.9f, .flags = kEmpty});
  s->a->SendTrafficStatus({.id = killed, .flags = kEmpty});
  REQUIRE(s->Until([&] {
    const auto &said = s->host->TrafficStatuses();
    return said.contains(lane) && said.contains(killed) && s->host->NpcHealths().contains(driver);
  }));
  s->a.reset();
  REQUIRE(s->Until([&] { return s->h.running.size() == 3; }, 4s));
  const auto drives = [&](proto::TrafficId id) {
    return traffic::DrivesOn(s->h.took.at(id).flags, false);
  };
  CHECK(drives(lane));
  CHECK_FALSE(drives(parked));
  CHECK_FALSE(drives(killed));
}

TEST_CASE("an owner whose world is rebuilt leaves its vehicles to who stays") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 70);
  REQUIRE(s->Until([&] { return s->a->Linked().size() == 1 && s->a->OwnsArea(); }));
  s->ga.Announce(1, {10.f, 0.f, 0.f});
  const auto car = MakeTrafficId(s->a->You(), 1);
  REQUIRE(s->Until([&] { return s->h.proxies.contains(car); }));
  s->a->BumpEpoch(proto::kEpochFastTravel);
  REQUIRE(s->Until([&] { return s->h.running.contains(car) && s->ga.lost == 1; }));
  CHECK(s->a->TrafficOwnerOf(car) == 1u);
  CHECK(s->ga.proxies.contains(car));
}

// As an NPC's (regions_endpoint_test.cpp, seed 6004): a give that reached a
// world rebuilt before it was answered is that new world's to answer.
TEST_CASE("a taker whose world is rebuilt before it answers keeps what it takes into the new one") {
  auto s = Start(true);
  Place(*s->host, 0);
  Place(*s->a, 70);
  Place(*s->b, 85);
  REQUIRE(s->Until([&] { return s->a->Linked().size() == 2 && s->b->Linked().size() == 2; }));
  // The host's car beside a and b: a's by the rule (it outranks b); a's game
  // is rebuilding its world (a fast travel) as the give comes, and answers
  // after its Epoch has gone.
  s->ga.late = true;
  s->h.Announce(1, {100.f, 0.f, 0.f});
  const auto car = MakeTrafficId(s->host->You(), 1);
  REQUIRE(s->Until([&] { return s->ga.held.size() == 1; }, 8s));
  s->a->BumpEpoch(proto::kEpochFastTravel);
  s->ga.late = false;
  s->ga.proxies.erase(car);
  s->ga.running.insert(car);
  s->a->AnswerTraffic(car, true);
  s->For(500ms);
  // Its new world runs it, and nobody else (b, beside it, inherited it
  // before: two games drove one car).
  CHECK(s->host->TrafficOwnerOf(car) == s->a->You());
  CHECK(s->a->OwnsTraffic(car));
  CHECK(s->ga.lost == 0);
  CHECK_FALSE(s->gb.running.contains(car));
  CHECK_FALSE(s->h.running.contains(car));
}

TEST_CASE("a time skip or a frozen game keeps its vehicles: its traffic still drives them") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 70);
  REQUIRE(s->Until([&] { return s->a->Linked().size() == 1 && s->a->OwnsArea(); }));
  s->ga.Announce(1, {10.f, 0.f, 0.f});
  s->h.Announce(1, {60.f, 0.f, 0.f});
  const auto theirs = MakeTrafficId(s->a->You(), 1), ours = MakeTrafficId(1, 1);
  REQUIRE(s->Until([&] { return s->h.proxies.contains(theirs) && s->ga.proxies.contains(ours); }));
  // Both worlds rebuilt by the skip (pair-world 2026-12-05), then a's frozen.
  s->host->BumpEpoch(proto::kEpochTimeSkip);
  s->a->BumpEpoch(proto::kEpochTimeSkip);
  s->a->BumpEpoch(proto::kEpochFrozen);
  s->For(1s);
  CHECK(s->host->TrafficOwnerOf(theirs) == s->a->You());
  CHECK(s->host->TrafficOwnerOf(ours) == 1u);
  CHECK(s->a->TrafficOwnerOf(ours) == 1u);
  CHECK(s->ga.lost == 0);
  CHECK(s->h.lost == 0);
  CHECK(s->host->TrafficInherited() == 0);
  CHECK(s->h.proxies.contains(theirs));
  CHECK(s->ga.proxies.contains(ours));
}

TEST_CASE("the host's record of a guest's vehicles is healed when a spawn was lost") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 600);
  REQUIRE(s->Until([&] { return s->a->OwnsArea() && s->a->Linked().empty(); }));
  // Everything a says is lost for a moment: its spawn never arrives.
  s->a->SetFaults({.drop = 1.0});
  s->ga.Announce(1, {600.f, 0.f, 0.f});
  s->For(100ms);
  s->a->SetFaults({});
  CHECK(s->host->SharedTraffic().empty());
  // The owned digest differs twice: a sends its set again.
  REQUIRE(s->Until([&] { return s->host->SharedTraffic().size() == 1; }, 5s));
  // And a vehicle a no longer has (its removal lost) leaves the record.
  s->a->SetFaults({.drop = 1.0});
  s->a->SendTrafficGone({.id = MakeTrafficId(s->a->You(), 1)});
  s->For(100ms);
  s->a->SetFaults({});
  REQUIRE(s->Until([&] { return s->host->SharedTraffic().empty(); }, 5s));
}

TEST_CASE("a late joiner sees a guest's vehicles, and who runs them, when it is near") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 70);
  REQUIRE(s->Until([&] { return s->a->Linked().size() == 1 && s->a->OwnsArea(); }));
  s->ga.Announce(1, {30.f, 0.f, 0.f});
  s->h.Announce(1, {40.f, 10.f, 0.f});
  const auto theirs = MakeTrafficId(s->a->You(), 1), ours = MakeTrafficId(1, 1);
  REQUIRE(s->Until([&] { return s->h.proxies.contains(theirs) && s->ga.proxies.contains(ours); }));
  // The host's own vehicle goes to a when the host leaves it.
  Place(*s->host, -90);
  REQUIRE(s->Until([&] { return s->ga.running.contains(ours); }));
  // b joins near both.
  std::string error;
  s->b = Endpoint::Join({"b"}, "127.0.0.1", s->host->LocalPort(), error, kQuick);
  REQUIRE(s->b);
  s->gb.endpoint = s->b.get();
  REQUIRE(s->Until([&] { return s->b->IsJoined(); }));
  Place(*s->b, 35);
  REQUIRE(s->Until([&] {
    return s->gb.proxies == std::set<proto::TrafficId>{theirs, ours} &&
           s->b->TrafficOwnerOf(ours) == s->a->You();
  }));
  CHECK(s->gb.duplicateSpawns == 0);
}
