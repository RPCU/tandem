#include "lift_riders.hpp"

#include "runtime.hpp"

#include "tandem/movement.hpp"

#include <algorithm>
#include <cmath>
#include <utility>

namespace tandem::plugin {
namespace {
// A cabin nobody told of for this long (its script stopped) carries nobody.
constexpr std::uint64_t kStaleUs = 1'000'000;
} // namespace

LiftRiders &LiftRiders::Get() {
  static LiftRiders instance;
  return instance;
}

std::vector<proto::PlayerId> LiftRiders::Seen(std::uint64_t lift, const lifts::Cabin &cabin) {
  auto &runtime = Runtime::Get();
  // Read first: the tracks' lock is never taken under ours.
  const auto now = runtime.FrameHostUs();
  auto views = runtime.StreamsNear(cabin.at, lifts::kBeside + 4.f);
  std::erase_if(views, [&](const auto &entry) {
    const auto placed = runtime.PlacementOf(entry.first);
    return placed.seated || placed.riding;
  });

  std::vector<proto::PlayerId> riders;
  std::lock_guard _(m_lock);
  auto &known = m_lifts[lift];
  const float dt =
      known.lastUs != 0 && now > known.lastUs ? static_cast<float>(now - known.lastUs) / 1e6f : 0.f;
  known.lastUs = now;
  for (const auto &[player, view] : views) {
    // In another lift already.
    if (const auto carried = m_carried.find(player);
        carried != m_carried.end() && carried->second.lift != lift)
      continue;
    auto &body = known.bodies[player];
    const float flat = std::hypot(view.position.x - cabin.at.x, view.position.y - cabin.at.y);
    if (body.flat >= 0.f && dt > 0.f)
      body.nearing += ((body.flat - flat) / dt - body.nearing) * std::min(dt / 0.3f, 1.f);
    body.flat = flat;
    const auto move = movement::Unpack(view.flags);
    auto onFoot = move;
    onFoot.elevator = false;
    const float up = body.rider.Step(
        cabin,
        {.at = view.position,
         .inLift = move.known && move.elevator,
         .air = move.known && movement::PlacementOf(onFoot) == movement::Placement::Air},
        dt);
    body.aboard = body.rider.Rides() || lifts::Inside(cabin, view.position);
    body.beside = !body.aboard && lifts::Beside(cabin, view.position);
    if (body.rider.Idle()) {
      m_carried.erase(player);
      continue;
    }
    m_carried[player] = {.up = up, .atUs = now, .rides = body.rider.Rides(), .lift = lift};
    if (body.rider.Rides())
      riders.push_back(player);
  }
  // Gone from here (or from the session).
  std::erase_if(known.bodies, [&](const auto &entry) {
    const bool here =
        std::ranges::any_of(views, [&](const auto &view) { return view.first == entry.first; });
    if (!here)
      if (const auto carried = m_carried.find(entry.first);
          carried != m_carried.end() && carried->second.lift == lift)
        m_carried.erase(carried);
    return !here;
  });
  return riders;
}

bool LiftRiders::Carries(std::uint64_t lift) const {
  std::lock_guard _(m_lock);
  return std::ranges::any_of(m_carried,
                             [&](const auto &entry) { return entry.second.lift == lift; });
}

void LiftRiders::Forget(std::uint64_t lift) {
  std::lock_guard _(m_lock);
  m_lifts.erase(lift);
  std::erase_if(m_carried, [&](const auto &entry) { return entry.second.lift == lift; });
}

void LiftRiders::Clear() {
  std::lock_guard _(m_lock);
  m_lifts.clear();
  m_carried.clear();
  m_awaited = 0;
}

float LiftRiders::Carry(proto::PlayerId player, std::uint64_t nowUs) const {
  std::lock_guard _(m_lock);
  const auto it = m_carried.find(player);
  if (it == m_carried.end() || nowUs > it->second.atUs + kStaleUs)
    return 0.f;
  return it->second.up;
}

bool LiftRiders::Rides(proto::PlayerId player) const {
  std::lock_guard _(m_lock);
  const auto it = m_carried.find(player);
  return it != m_carried.end() && it->second.rides;
}

bool LiftRiders::Aboard(std::uint64_t lift) const {
  std::lock_guard _(m_lock);
  const auto it = m_lifts.find(lift);
  return it != m_lifts.end() && std::ranges::any_of(it->second.bodies, [](const auto &entry) {
           return entry.first < kNpcPuppetBase && entry.second.aboard;
         });
}

bool LiftRiders::Waits(std::uint64_t lift, float waited) {
  std::lock_guard _(m_lock);
  const auto it = m_lifts.find(lift);
  if (it == m_lifts.end())
    return false;
  for (const auto &[player, body] : it->second.bodies) {
    if (player >= kNpcPuppetBase || !body.beside || !lifts::Waits(body.nearing, waited))
      continue;
    if (waited <= 0.f)
      m_awaited = player;
    return true;
  }
  return false;
}

proto::PlayerId LiftRiders::TakeAwaited() {
  std::lock_guard _(m_lock);
  return std::exchange(m_awaited, 0);
}
} // namespace tandem::plugin
