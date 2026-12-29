#include "tandem/vehicle_combat.hpp"

#include <algorithm>
#include <cmath>

namespace tandem::vehiclecombat {
std::array<std::uint8_t, proto::kDamageGrid> PackGrid(std::span<const float> cells) {
  std::array<std::uint8_t, proto::kDamageGrid> out{};
  for (std::size_t i = 0; i < out.size() && i < cells.size(); ++i) {
    const float cell = std::isfinite(cells[i]) ? std::clamp(cells[i], 0.f, 1.f) : 0.f;
    out[i] = static_cast<std::uint8_t>(std::lround(cell * 255.f));
  }
  return out;
}

float GridCell(const std::array<std::uint8_t, proto::kDamageGrid> &grid, std::size_t cell) {
  return cell < grid.size() ? static_cast<float>(grid[cell]) / 255.f : 0.f;
}

namespace {
// A point's move for its value: the left column's go right, the right
// column's left, the back row's forward, the front row's back.
float AcrossOf(std::size_t point) { return point % 3 == 0 ? 1.f : point % 3 == 2 ? -1.f : 0.f; }
float AlongOf(std::size_t point) {
  const auto inLayer = point % kGridLayerPoints;
  return inLayer < 3 ? 1.f : inLayer > 11 ? -1.f : 0.f;
}

// One cell as the engine computes it: 1 less the area of the unit square
// whose corners are its four points, each moved by its value.
float CellOf(std::span<const float> points, std::size_t cell) {
  const std::size_t a = cell + (cell >> 1) + (cell >> 3) * 3;
  const auto at = [&](std::size_t point) {
    return point < points.size() && std::isfinite(points[point]) ? points[point] : 0.f;
  };
  const std::size_t b = a + 1, c = a + 3, d = a + 4;
  const float ax = AcrossOf(a) * at(a), ay = AlongOf(a) * at(a);
  const float bx = AcrossOf(b) * at(b) + 1.f, by = AlongOf(b) * at(b);
  const float cx = AcrossOf(c) * at(c), cy = AlongOf(c) * at(c) + 1.f;
  const float dx = AcrossOf(d) * at(d) + 1.f, dy = AlongOf(d) * at(d) + 1.f;
  const float first = (cx - dx) * (ay - dy) - (cy - dy) * (ax - dx);
  const float second = (dy - ay) * (bx - ax) - (dx - ax) * (by - ay);
  return 1.f - (std::abs(first * 0.5f) + std::abs(second * 0.5f));
}

bool MovesNothing(std::size_t inLayer) { return inLayer == 4 || inLayer == 7 || inLayer == 10; }
} // namespace

std::array<float, proto::kDamageGrid> GridCells(std::span<const float> points) {
  std::array<float, proto::kDamageGrid> cells{};
  for (std::size_t cell = 0; cell < cells.size(); ++cell)
    cells[cell] = CellOf(points, cell);
  return cells;
}

std::array<float, kGridPoints>
GridPoints(const std::array<std::uint8_t, proto::kDamageGrid> &grid) {
  std::array<float, kGridPoints> points{};
  const std::size_t perLayer = grid.size() / 2;
  for (std::size_t layer = 0; layer < 2; ++layer) {
    const auto error = [&] {
      float sum = 0.f;
      for (std::size_t cell = layer * perLayer; cell < (layer + 1) * perLayer; ++cell) {
        const float off = CellOf(points, cell) - GridCell(grid, cell);
        sum += off * off;
      }
      return sum;
    };
    // Each point in turn a step further in or out while that brings the
    // layer's cells closer; the step halves when no point's does.
    float best = error();
    for (float step = 0.25f; step >= 1.f / 1024.f;) {
      bool closer = false;
      for (std::size_t inLayer = 0; inLayer < kGridLayerPoints; ++inLayer) {
        if (MovesNothing(inLayer))
          continue;
        auto &point = points[layer * kGridLayerPoints + inLayer];
        for (const float move : {step, -step}) {
          const float was = point;
          const float next = std::clamp(was + move, 0.f, 1.f);
          if (next == was)
            continue;
          point = next;
          if (const float now = error(); now < best - 1e-9f) {
            best = now;
            closer = true;
            break;
          }
          point = was;
        }
      }
      if (!closer)
        step *= 0.5f;
    }
  }
  return points;
}

std::uint32_t GridStamp(const std::array<std::uint8_t, proto::kDamageGrid> &grid) {
  std::uint32_t stamp = 2166136261u; // FNV-1a
  for (const auto cell : grid)
    stamp = (stamp ^ cell) * 16777619u;
  return stamp;
}

float GridApart(const std::array<std::uint8_t, proto::kDamageGrid> &grid,
                std::span<const float> cells) {
  const auto set = GridCells(GridPoints(grid));
  float apart = 0.f;
  for (std::size_t i = 0; i < cells.size() && i < set.size(); ++i) {
    const float cell = std::isfinite(cells[i]) ? std::clamp(cells[i], 0.f, 1.f) : 0.f;
    apart = std::max(apart, std::abs(cell - set[i]));
  }
  return apart;
}

int WindowBit(std::string_view component) {
  static constexpr std::array<std::string_view, 6> kWindows{"window_f",  "window_fl", "window_fr",
                                                            "window_bl", "window_br", "window_b"};
  for (std::size_t i = 0; i < kWindows.size(); ++i) {
    const auto name = kWindows[i];
    if (component == name || (component.size() > name.size() && component.starts_with(name) &&
                              component[name.size()] == '_'))
      return static_cast<int>(i);
  }
  return -1;
}

Dent DentStep(bool shared, bool ours, bool part, float apart) {
  if (!shared)
    return Dent::Ignore;
  if (ours)
    return part ? Dent::SayPart : Dent::SayGrid;
  if (part)
    return Dent::LostHere;
  return apart > kDentApart ? Dent::PutBack : Dent::Ignore;
}

proto::VehicleDamage OwnBodies::Swap(std::uint64_t body, const proto::VehicleDamage &said) {
  if (body == m_body)
    return said;
  if (m_body != 0) {
    // Full: the bodies kept are forgotten (said whole if V returns to one).
    if (m_kept.size() >= kMaxOwnBodies && !m_kept.contains(m_body))
      m_kept.clear();
    m_kept[m_body] = said;
  }
  m_body = body;
  proto::VehicleDamage now{.vehicle = said.vehicle};
  if (const auto it = m_kept.find(body); it != m_kept.end()) {
    now = it->second;
    now.vehicle = said.vehicle;
    m_kept.erase(it);
  }
  return now;
}

std::uint64_t Explosions::Note(std::uint64_t body, bool destroyed, bool wasIntact,
                               std::uint64_t nowUs) {
  if (!destroyed) {
    m_at.erase(body); // whole again: its next explosion is another
    return 0;
  }
  if (const auto it = m_at.find(body); body != 0 && it != m_at.end())
    return it->second;
  // Seen whole, then blown up: now. Else its first word is a wreck: when
  // it blew up is nobody's to say.
  const auto at = wasIntact ? nowUs : 0;
  if (body != 0) {
    if (m_at.size() >= kMaxOwnBodies)
      m_at.clear();
    m_at[body] = at;
  }
  return at;
}

void OwnBodies::Clear() {
  m_body = 0;
  m_kept.clear();
}

bool Supersedes(const proto::VehicleDamage &kept, const proto::VehicleDamage &incoming) {
  // A player's game counts its car's revisions from 1 again when it starts
  // again (back from a crash under its player id): its first word is newer
  // than anything its old game said. (A shared vehicle's new owner counts on
  // from its giver's.)
  if (!proto::IsStreetCar(incoming.vehicle) && incoming.revision == 1 && kept.revision != 1)
    return true;
  return static_cast<std::int32_t>(incoming.revision - kept.revision) > 0;
}

Destruction OnArrival(const proto::VehicleDamage &incoming,
                      const std::optional<proto::VehicleDamage> &before, std::uint64_t hostNowUs) {
  if ((incoming.flags & proto::kDamageDestroyed) == 0)
    return Destruction::None;
  if (before && (before->flags & proto::kDamageDestroyed) != 0)
    return Destruction::None; // a wreck already: nothing blows up twice
  const bool fresh =
      incoming.explodedUs != 0 &&
      (hostNowUs <= incoming.explodedUs || hostNowUs - incoming.explodedUs <= kFreshExplosionUs);
  return fresh ? Destruction::Explode : Destruction::Wreck;
}

proto::VehicleDamage Apply(proto::VehicleDamage state, const proto::VehicleHit &hit,
                           float maxHealth, std::uint64_t hostNowUs) {
  if ((state.flags & proto::kDamageDestroyed) != 0)
    return state; // a wreck takes nothing more
  ++state.revision;
  if (maxHealth > 0.f && hit.damage > 0.f && std::isfinite(hit.damage))
    state.health = std::max(0.f, state.health - hit.damage / maxHealth);
  if ((hit.flags & proto::kVehicleHitTyre) != 0 && hit.tyre >= 0 && hit.tyre < 8)
    state.tyres = static_cast<std::uint8_t>(state.tyres | (1u << hit.tyre));
  if ((hit.flags & proto::kVehicleHitWindow) != 0 && hit.window >= 0 && hit.window < 8)
    state.windows = static_cast<std::uint8_t>(state.windows | (1u << hit.window));
  // The game's last damage stage burns, then the vehicle blows up.
  if (state.health <= 0.f) {
    state.flags =
        static_cast<std::uint8_t>((state.flags & ~proto::kDamageBurning) | proto::kDamageDestroyed);
    state.explodedUs = hostNowUs;
    state.instigator = hit.player;
  } else if (state.health < 0.1f) {
    state.flags |= proto::kDamageBurning;
  }
  return state;
}

proto::ExitKind Classify(const ExitSeen &seen) {
  using proto::ExitKind;
  if (seen.destroyed && (seen.forced || seen.collision || seen.death))
    return ExitKind::Exploded;
  if (seen.death)
    return ExitKind::Dead;
  if (seen.collision || seen.forced)
    return seen.bike ? ExitKind::Knocked : ExitKind::Thrown;
  if (seen.speed)
    return ExitKind::Bail;
  return ExitKind::Normal;
}

bool Rolls(proto::ExitKind kind, float speed, bool driver) {
  // Only a vehicle nobody drives any more rolls on: a passenger jumping out
  // leaves the driver at the wheel. A wreck stays where it blew up. A plain
  // exit too (an unmount, a step out of a car still rolling): parked where
  // the driver got out, the host's car left at 15.6 m/s stood still on the
  // guest's game while it rolled on 45 m on the host's (a142, 2026-12-23
  // 17:39).
  return driver && kind != proto::ExitKind::Exploded && std::isfinite(speed) && speed >= kRollSpeed;
}

std::uint8_t RamFlags(float relativeSpeed, bool crowd) {
  if (!std::isfinite(relativeSpeed))
    return 0;
  std::uint8_t flags = 0;
  if (relativeSpeed >= kKnockdownSpeed)
    flags |= proto::kRamKnockdown;
  if (relativeSpeed >= (crowd ? kCrowdKillSpeed : kKillSpeed))
    flags |= proto::kRamLethal;
  return flags;
}

bool CollisionOurs(bool copy, bool weDrive, bool partnerDrives) {
  return weDrive || (!copy && !partnerDrives);
}

void BumpLedger::Contact(proto::PlayerId other, std::uint64_t atUs, float strength) {
  Keep(other, {.atUs = atUs, .strength = strength});
}

void BumpLedger::Jolted(proto::PlayerId other, std::uint64_t atUs, float change) {
  Keep(other, {.atUs = atUs, .strength = change, .own = true});
}

void BumpLedger::Keep(proto::PlayerId other, const Touch &touch) {
  if (!std::isfinite(touch.strength) || touch.strength <= 0.f)
    return;
  if (m_touches.size() >= 64 && !m_touches.contains(other))
    m_touches.clear(); // (street cars come and go: the old ones' are long past)
  auto &touches = m_touches[other];
  if (touches.size() >= 8)
    touches.erase(touches.begin());
  touches.push_back(touch);
}

BumpLedger::Touch BumpLedger::Felt(const proto::VehicleBump &bump) const {
  Touch felt;
  float own = 0.f;
  const auto it = m_touches.find(bump.player);
  if (it == m_touches.end())
    return felt;
  for (const auto &touch : it->second) {
    const auto gap = touch.atUs > bump.atUs ? touch.atUs - bump.atUs : bump.atUs - touch.atUs;
    if (gap > kWindowUs)
      continue;
    felt.atUs = std::max(felt.atUs, touch.atUs);
    (touch.own ? own : felt.strength) += touch.strength;
  }
  felt.strength = std::max(felt.strength, own);
  return felt;
}

void BumpLedger::Receive(const proto::VehicleBump &bump, std::uint64_t nowUs) {
  if (nowUs > bump.atUs && nowUs - bump.atUs > kStaleUs)
    return;
  if (m_held.size() < 32)
    m_held.push_back(bump);
}

std::vector<BumpLedger::Push> BumpLedger::Due(std::uint64_t nowUs) {
  std::vector<Push> out;
  std::vector<proto::VehicleBump> keep;
  for (const auto &bump : m_held) {
    if (nowUs > bump.atUs && nowUs - bump.atUs > kStaleUs)
      continue; // too old to push anything now
    auto push = bump.impulse;
    if (!std::isfinite(push.x) || !std::isfinite(push.y) || !std::isfinite(push.z))
      continue;
    const float length = std::sqrt(push.x * push.x + push.y * push.y + push.z * push.z);
    if (length <= 0.f)
      continue;
    if (length > kMaxImpulse) {
      const float scale = kMaxImpulse / length;
      push = {push.x * scale, push.y * scale, push.z * scale};
    }
    const float told = std::min(length, kMaxImpulse);
    const auto felt = Felt(bump);
    const float missing = told - felt.strength;
    if (felt.atUs != 0 && missing < kLeast)
      continue; // our game ran this contact itself
    if (nowUs < bump.atUs + kWindowUs && (felt.atUs == 0 || nowUs < felt.atUs + kSettleUs)) {
      keep.push_back(bump); // our side of it, or more of it, may still come
      continue;
    }
    if (felt.atUs != 0) {
      const float rest = missing / told;
      push = {push.x * rest, push.y * rest, push.z * rest};
    }
    // Felt now: a second report of the same contact pushes nothing more.
    Contact(bump.player, bump.atUs, kMaxImpulse);
    out.push_back({.from = bump.player, .impulse = push, .position = bump.position});
  }
  m_held = std::move(keep);
  return out;
}

void BumpLedger::Forget(proto::PlayerId player) {
  m_touches.erase(player);
  std::erase_if(m_held, [&](const proto::VehicleBump &bump) { return bump.player == player; });
}

void BumpLedger::Clear() {
  m_touches.clear();
  m_held.clear();
}

proto::Gunner Turrets::Change(proto::VehicleRef vehicle, proto::PlayerId gunner,
                              std::uint64_t seat) {
  proto::Gunner state{.vehicle = vehicle, .gunner = gunner, .seat = seat, .revision = ++m_revision};
  if (gunner == proto::kNoPlayer)
    m_seats.erase(vehicle);
  else
    m_seats[vehicle] = state;
  return state;
}

std::vector<proto::Gunner> Turrets::Ask(const proto::GunnerRequest &request) {
  std::vector<proto::Gunner> changed;
  // Never its owner (its own car's guns are its own). A shared vehicle's
  // owner is not its announcer once handed over: the endpoint refuses its
  // owner's own asks (pass 6: its announcer, a passenger now, was refused).
  if (request.player == proto::kNoPlayer ||
      (!proto::IsStreetCar(request.vehicle) &&
       request.player == proto::OwnerOfVehicle(request.vehicle)))
    return changed;
  const auto it = m_seats.find(request.vehicle);
  if (request.leave) {
    if (it != m_seats.end() && it->second.gunner == request.player)
      changed.push_back(Change(request.vehicle, proto::kNoPlayer, 0));
    return changed;
  }
  if (it != m_seats.end()) {
    if (it->second.gunner != request.player)
      return changed; // taken: the asker hears who has it
    if (it->second.seat == request.seat)
      return changed; // asked twice: it has it already
  }
  // One seat per V: one it held elsewhere is free again.
  std::vector<proto::VehicleRef> held;
  for (const auto &[vehicle, seat] : m_seats)
    if (seat.gunner == request.player && vehicle != request.vehicle)
      held.push_back(vehicle);
  for (const auto vehicle : held)
    changed.push_back(Change(vehicle, proto::kNoPlayer, 0));
  changed.push_back(Change(request.vehicle, request.player, request.seat));
  return changed;
}

std::vector<proto::Gunner> Turrets::Release(proto::PlayerId player) {
  std::vector<proto::VehicleRef> held;
  for (const auto &[vehicle, seat] : m_seats)
    if (seat.gunner == player)
      held.push_back(vehicle);
  std::vector<proto::Gunner> changed;
  for (const auto vehicle : held)
    changed.push_back(Change(vehicle, proto::kNoPlayer, 0));
  return changed;
}

std::optional<proto::Gunner> Turrets::Free(proto::VehicleRef vehicle) {
  if (!m_seats.contains(vehicle))
    return std::nullopt;
  return Change(vehicle, proto::kNoPlayer, 0);
}

void Turrets::Set(const proto::Gunner &gunner) {
  m_revision = std::max(m_revision, gunner.revision);
  if (gunner.gunner == proto::kNoPlayer)
    m_seats.erase(gunner.vehicle);
  else
    m_seats[gunner.vehicle] = gunner;
}
bool RidesWithPartner(bool session, bool seated, bool driving, proto::PlayerId driver,
                      proto::PlayerId owner) {
  return session && seated && !driving && (driver != 0 || owner != 0);
}

SeatTarget SeatTargetOf(bool found, bool panel, bool there, float metres, float lost) {
  if (found)
    return SeatTarget::AsFound;
  const bool keep = panel && there && metres <= kSeatHoldMetres && lost <= kSeatHoldSeconds;
  return keep ? SeatTarget::Keep : SeatTarget::None;
}
} // namespace tandem::vehiclecombat
