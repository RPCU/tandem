#include "tandem/sim/streets.hpp"

#include "tandem/traffic.hpp"

#include <algorithm>
#include <cmath>

namespace tandem::sim {
namespace {
namespace p = proto;

constexpr std::uint64_t kSecond = 1'000'000;
// Records of 2.50's TweakDB (Vehicle.v_standard25_mizutani_hozuki is none:
// a real guest took it for another mod's car, soak-guest 2026-12-01).
constexpr const char *kRecords[] = {
    "Vehicle.v_standard2_makigai_maimai", "Vehicle.v_standard3_chevalier_emperor",
    "Vehicle.v_standard2_archer_hella", "Vehicle.v_sportbike1_yaiba_kusanagi"};
constexpr const char *kPolice = "Vehicle.v_standard3_chevalier_emperor_police";
// The street's traffic lights (placed devices: the same ids in every game).
constexpr std::uint64_t kLightBase = 0x7A11'0000'0000'0000ull;
constexpr float kShare = 120.f, kDrop = 170.f; // spawned within, gone beyond
} // namespace

Streets::Streets(Random random, Coverage *coverage) : m_random(random), m_coverage(coverage) {
  for (std::uint64_t i = 1; i <= 3; ++i)
    m_lights[kLightBase + i] = static_cast<std::uint8_t>(i % 3);
  if (m_coverage)
    for (const char *feature :
         {"traffic.spawn", "traffic.parked", "traffic.police", "traffic.move", "traffic.away",
          "traffic.hit", "traffic.burning", "traffic.wreck", "traffic.removed", "traffic.hacked",
          "traffic.taken", "traffic.given", "traffic.adopted", "traffic.let-go", "traffic.chase",
          "traffic.chase-over", "traffic.lights", "traffic.damage"})
      m_coverage->Declare(feature);
}

void Streets::Reconcile(const Endpoint &endpoint) {
  for (auto it = m_cars.begin(); it != m_cars.end();) {
    if (endpoint.OwnsTraffic(it->first)) {
      ++it;
      continue;
    }
    m_dropped.insert(it->first);
    it = m_cars.erase(it);
  }
}

void Streets::Rejoined() {
  m_cars.clear();
  m_dropped.clear();
}

void Streets::Fill(Scene &scene) const {
  for (const auto id : m_dropped)
    scene.traffic.erase(id);
  for (const auto &[id, car] : m_cars)
    scene.traffic[id] = SeenCar{.id = id,
                                .record = car.record,
                                .position = car.position,
                                .yaw = car.yaw,
                                .flags = car.flags,
                                .health = car.health,
                                .ours = true};
}

void Streets::Spawn(std::uint64_t nowUs, const SeenPlayer &self, Outbox &out) {
  // Our range by the session's word on who we are (our V's id lags a frame
  // after a rejoin under another id: a car of the old range, another's).
  Car car{.id = p::MakeTrafficId(m_self, ++m_counter)};
  const float angle = m_random.Between(0.f, 2.f * kPi);
  car.position =
      self.position + p::Vec3{std::cos(angle), std::sin(angle), 0.f} * m_random.Between(40.f, 90.f);
  car.yaw = m_random.Between(-kPi, kPi);
  const auto roll = m_random.Unit();
  if (roll < 0.25) {
    car.flags = p::kTrafficParked;
    Hit("traffic.parked");
  } else if (roll < 0.45) {
    car.flags = p::kTrafficPolice | p::kTrafficLights;
    Hit("traffic.police");
  } else if (m_random.Chance(0.5)) {
    car.flags = p::kTrafficLights;
  }
  car.record = TweakDBID(
      (car.flags & p::kTrafficPolice) ? kPolice : kRecords[m_random.Index(std::size(kRecords))]);
  car.speed = (car.flags & p::kTrafficParked) ? 0.f : m_random.Between(6.f, 12.f);
  out.push_back({p::TrafficSpawn{.id = car.id,
                                 .record = car.record,
                                 .appearance = CName("default"),
                                 .position = car.position,
                                 .orientation = QuatOfYaw(car.yaw),
                                 .flags = car.flags}});
  m_cars[car.id] = car;
  m_nextSpawnUs = nowUs + 2 * kSecond;
  Hit("traffic.spawn");
}

void Streets::Status(Car &car, Outbox &out) {
  out.push_back(
      {p::TrafficStatus{.id = car.id,
                        .health = car.health,
                        .flags = static_cast<std::uint16_t>(car.flags & p::kTrafficStatusMask)}});
}

void Streets::Tick(std::uint64_t nowUs, const Scene &scene, const SeenPlayer &self, bool owns,
                   Outbox &out) {
  m_self = scene.self;
  if (m_self == p::kNoPlayer)
    return;
  const float dt = 0.1f;
  // Our street while our game runs the area round our V: a few cars.
  if (owns && self.heard && self.place == p::Place::City && m_cars.size() < 4 &&
      nowUs >= m_nextSpawnUs)
    Spawn(nowUs, self, out);
  // The street's lights: one changes now and then; all of them every 5 s.
  if (owns && nowUs >= m_nextChangeUs) {
    m_nextChangeUs = nowUs + 8 * kSecond;
    auto &light = m_lights[kLightBase + 1 + m_random.Index(m_lights.size())];
    light = static_cast<std::uint8_t>((light + 1) % 3);
    p::TrafficLights changed;
    for (const auto &[entity, color] : m_lights)
      if (&color == &light)
        changed.lights.push_back({entity, color});
    out.push_back({changed});
  }
  if (owns && nowUs >= m_nextLightsUs) {
    m_nextLightsUs = nowUs + 5 * kSecond;
    p::TrafficLights all{.full = true};
    for (const auto &[entity, color] : m_lights)
      all.lights.push_back({entity, color});
    out.push_back({all});
    Hit("traffic.lights");
  }
  if (nowUs < m_nextStatesUs)
    return;
  m_nextStatesUs = nowUs + 100'000;
  p::TrafficStates states;
  for (auto it = m_cars.begin(); it != m_cars.end();) {
    auto &car = it->second;
    // A wreck is cleared after a while; a car far from us goes.
    if (car.wreckUs != 0 && nowUs - car.wreckUs > 20 * kSecond) {
      out.push_back({p::TrafficGone{.id = car.id, .reason = p::kTrafficRemoved}});
      m_dropped.insert(car.id);
      it = m_cars.erase(it);
      Hit("traffic.removed");
      continue;
    }
    if (Distance(car.position, self.position) > kDrop) {
      out.push_back({p::TrafficGone{.id = car.id, .reason = p::kTrafficAway}});
      m_dropped.insert(car.id);
      it = m_cars.erase(it);
      Hit("traffic.away");
      continue;
    }
    // Down its street, turning back when it is far from us; braked by a hack.
    const bool moves = car.speed > 0.f && car.wreckUs == 0 && nowUs >= car.brakedUntilUs;
    if (moves) {
      if (Distance(car.position, self.position) > kShare)
        car.yaw = YawTo(car.position, self.position);
      car.position = car.position + Forward(car.yaw) * (car.speed * dt);
      states.cars.push_back(traffic::Pack({.id = car.id,
                                           .position = car.position,
                                           .orientation = QuatOfYaw(car.yaw),
                                           .velocity = Forward(car.yaw) * car.speed}));
      Hit("traffic.move");
    }
    // A police car chases a wanted V near it, and gives up when it is not.
    if (car.flags & p::kTrafficPolice) {
      proto::PlayerId wanted = p::kNoPlayer;
      for (const auto &[player, stage] : scene.heat) {
        const auto *seen = player == m_self ? &self : scene.Find(player);
        if (stage > 0 && seen && Distance(seen->position, car.position) < 100.f)
          wanted = player;
      }
      if (wanted != car.chasing) {
        car.chasing = wanted;
        out.push_back(
            {p::Chase{.vehicle = car.id,
                      .target = wanted,
                      .flags = wanted != p::kNoPlayer ? p::kChaseShooting : std::uint8_t{0}}});
        Hit(wanted != p::kNoPlayer ? "traffic.chase" : "traffic.chase-over");
        if (wanted != p::kNoPlayer)
          car.flags |= p::kTrafficSiren;
        else
          car.flags &= static_cast<std::uint16_t>(~p::kTrafficSiren);
        Status(car, out);
      }
    }
    ++it;
  }
  if (!states.cars.empty()) {
    if (states.cars.size() > p::kMaxTrafficPerState)
      states.cars.resize(p::kMaxTrafficPerState);
    states.seq = ++m_seq;
    out.push_back({std::move(states)});
  }
}

void Streets::On(const SessionEvent &event, std::uint64_t nowUs, Endpoint &endpoint, Outbox &out) {
  std::visit(
      [&](const auto &e) {
        using E = std::decay_t<decltype(e)>;
        if constexpr (std::is_same_v<E, events::TrafficHitBy>) {
          // Another V's bullets or car on one of ours: it loses health, burns,
          // is a wreck (its driver flees first).
          const auto it = m_cars.find(e.hit.id);
          if (it == m_cars.end() || it->second.wreckUs != 0)
            return;
          auto &car = it->second;
          Hit("traffic.hit");
          car.health = std::max(0.f, car.health - e.hit.damage / 400.f);
          car.flags |= p::kTrafficPanic;
          if (car.health < 0.3f && car.health > 0.f && !(car.flags & p::kTrafficBurning)) {
            car.flags |= p::kTrafficBurning;
            Hit("traffic.burning");
          }
          if (car.health <= 0.f) {
            car.flags = static_cast<std::uint16_t>((car.flags | p::kTrafficDestroyed) &
                                                   ~p::kTrafficBurning);
            car.wreckUs = nowUs;
            car.speed = 0.f;
            Hit("traffic.wreck");
          }
          Status(car, out);
          // What its status does not say: its windows, its tyres, its dents.
          p::VehicleDamage damage{
              .vehicle = p::StreetCar(car.id),
              .revision = ++car.damageRevision,
              .record = car.record,
              .health = car.health,
              .flags = static_cast<std::uint8_t>(
                  car.wreckUs ? p::kDamageDestroyed
                              : (car.flags & p::kTrafficBurning ? p::kDamageBurning : 0)),
              .windows = static_cast<std::uint8_t>(1u << m_random.Index(4)),
              .explodedUs = car.wreckUs,
              .instigator = e.hit.player};
          damage.grid[m_random.Index(damage.grid.size())] = 200;
          out.push_back({damage});
          Hit("traffic.damage");
        } else if constexpr (std::is_same_v<E, events::TrafficHacked>) {
          if (const auto it = m_cars.find(e.hack.id); it != m_cars.end() && e.ours) {
            it->second.brakedUntilUs = nowUs + static_cast<std::uint64_t>(e.hack.seconds * 1e6f);
            Hit("traffic.hacked");
          }
        } else if constexpr (std::is_same_v<E, events::TrafficLeft>) {
          // A V got in: it is that player's car now, no longer ours to run.
          if (m_cars.erase(e.gone.id) > 0) {
            m_dropped.insert(e.gone.id);
            if (e.gone.reason == p::kTrafficTaken)
              Hit("traffic.taken");
          }
        } else if constexpr (std::is_same_v<E, events::TrafficGive>) {
          // Another game runs this area now: our car goes to it as it stands.
          const auto it = m_cars.find(e.id);
          if (it == m_cars.end() || it->second.wreckUs != 0) {
            endpoint.AnswerTraffic(e.id, false);
            return;
          }
          const auto &car = it->second;
          endpoint.GiveTraffic({.id = car.id,
                                .to = e.to,
                                .position = car.position,
                                .orientation = QuatOfYaw(car.yaw),
                                .velocity = Forward(car.yaw) * car.speed,
                                .health = car.health,
                                .flags = car.flags});
          m_dropped.insert(car.id);
          m_cars.erase(it);
          Hit("traffic.given");
        } else if constexpr (std::is_same_v<E, events::TrafficTake>) {
          // One we run from now on: its proxy wakes with the giver's state.
          const auto &state = e.state;
          const auto spawn = endpoint.SharedTraffic().find(state.id);
          Car car{.id = state.id,
                  .record = spawn != endpoint.SharedTraffic().end() ? spawn->second.record : 0,
                  .position = state.position,
                  .yaw = YawOf(state.orientation),
                  .speed = (state.flags & p::kTrafficParked) ? 0.f : Length(state.velocity),
                  .health = state.health,
                  .flags = state.flags};
          if (car.speed <= 0.f && !(state.flags & p::kTrafficParked))
            car.speed = 8.f;
          // Its chase goes on with it (the session keeps it across the
          // hand-over): ours to end now.
          if (const auto chase = endpoint.Chases().find(state.id); chase != endpoint.Chases().end())
            car.chasing = chase->second.target;
          m_cars[car.id] = car;
          m_dropped.erase(car.id);
          endpoint.AnswerTraffic(state.id, true);
          Hit("traffic.adopted");
        } else if constexpr (std::is_same_v<E, events::TrafficOwnerChanged>) {
          // Ours no longer (another game took it, or it left the record).
          if (e.was == m_self && m_cars.erase(e.id) > 0) {
            m_dropped.insert(e.id);
            Hit("traffic.let-go");
          }
        }
      },
      event);
}
} // namespace tandem::sim
