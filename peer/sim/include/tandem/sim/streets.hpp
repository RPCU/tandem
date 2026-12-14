#pragma once

// The world vehicles a simulated game runs (docs/architecture/traffic.md,
// vehicle-combat.md): the traffic, parked cars and police cars round its V
// while its game owns the area (Endpoint::OwnsArea), shared as proxies with
// the players linked to it. Each moves down its street and is said ten
// times a second; it takes the others' hits and quickhacks, burns and is a
// wreck, is claimed by a V that gets in, gives a chase to a wanted V, and
// is handed over when another game takes the area. The street's traffic
// lights change and are said round our V.
//
// It writes protocol messages to an Outbox as the other models do; the
// hand-overs answer the endpoint's events directly (Endpoint::GiveTraffic,
// AnswerTraffic).

#include "tandem/endpoint.hpp"
#include "tandem/sim/coverage.hpp"
#include "tandem/sim/names.hpp"
#include "tandem/sim/scene.hpp"

#include <cstdint>
#include <map>
#include <set>
#include <string>

namespace tandem::sim {
class Streets {
public:
  Streets(Random random, Coverage *coverage);

  // One frame: `owns` our game runs the area round our V now.
  void Tick(std::uint64_t nowUs, const Scene &scene, const SeenPlayer &self, bool owns,
            Outbox &out);
  // What the session tells this game about vehicles (hits, hacks, claims,
  // hand-overs: answered on `endpoint`).
  void On(const SessionEvent &event, std::uint64_t nowUs, Endpoint &endpoint, Outbox &out);
  // Our vehicles into the scene the V reads (with the others' it heard).
  void Fill(Scene &scene) const;
  // A new session: nothing of ours is shared any more.
  void Rejoined();
  // Our game was killed (HostWorld::NewRun), and our Welcome's floor
  // (Welcome::trafficFloor): the counter as the plugin's.
  void NewRun() { m_counter = 0; }
  void SeedIds(std::uint32_t floor) { m_counter = regions::SeedCounter(m_counter, floor); }
  // What the endpoint did not take as ours (our game no longer runs the
  // area: a spawn it refused) is not ours to run.
  void Reconcile(const Endpoint &endpoint);
  std::size_t Count() const { return m_cars.size(); }

private:
  struct Car {
    proto::TrafficId id{};
    std::uint64_t record{};
    proto::Vec3 position;
    float yaw{}, speed{}, health{1.f};
    std::uint16_t flags{};
    std::uint64_t brakedUntilUs{}, wreckUs{};
    proto::PlayerId chasing{};
    std::uint32_t damageRevision{};
  };
  void Hit(std::string_view feature) {
    if (m_coverage)
      m_coverage->Hit(feature);
  }
  void Spawn(std::uint64_t nowUs, const SeenPlayer &self, Outbox &out);
  void Status(Car &car, Outbox &out);

  Random m_random;
  Coverage *m_coverage{};
  proto::PlayerId m_self{};
  std::map<proto::TrafficId, Car> m_cars;
  std::set<proto::TrafficId> m_dropped; // ours once, no longer
  std::uint32_t m_counter{}, m_seq{};
  std::uint64_t m_nextStatesUs{}, m_nextSpawnUs{}, m_nextLightsUs{}, m_nextChangeUs{};
  std::map<std::uint64_t, std::uint8_t> m_lights; // the street's lights by entity
};
} // namespace tandem::sim
