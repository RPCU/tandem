#include "tandem/prefabs.hpp"

#include "tandem/movement.hpp"

#include <algorithm>

namespace tandem::prefabs {
std::vector<Step> Mirror::Update(bool shown, const Query &local,
                                 const std::vector<std::uint64_t> &own) {
  std::vector<Step> steps = Release(shown, local);
  PutBack(steps, shown, local);
  if (!shown)
    return steps;
  // A set at the bound may be cut: what it lacks says nothing.
  if (m_heard && m_host.size() < proto::kMaxWorldPrefabs)
    for (const auto prefab : own)
      if (!std::ranges::binary_search(m_host, prefab) && !m_ours.contains(prefab) &&
          local(prefab).on) {
        m_put.insert(prefab);
        steps.push_back({prefab, false});
      }
  for (const auto prefab : m_host) {
    const auto here = local(prefab);
    if (m_ours.contains(prefab)) {
      if (here.held) {
        m_ours.erase(prefab); // our own quest's now as well: it releases it
        continue;
      }
      if (!here.on) {
        ++m_reapplied; // our own quest's phase turned it off
        steps.push_back({prefab, true});
      }
      continue;
    }
    if (here.on || here.held)
      continue; // our own quest's: never ours to touch
    m_ours.insert(prefab);
    steps.push_back({prefab, true});
  }
  return steps;
}

std::vector<Step> Mirror::Lift(const Query &local) {
  auto steps = Release(false, local);
  PutBack(steps, false, local);
  m_host.clear();
  m_heard = false;
  return steps;
}

// Our own story's that we turned off: on again when the host's set has one
// (`wantedOnly`) or the host's world is no more here; forgotten when our own
// quest let go of it.
void Mirror::PutBack(std::vector<Step> &steps, bool wantedOnly, const Query &local) {
  std::erase_if(m_put, [&](std::uint64_t prefab) {
    const auto here = local(prefab);
    if (!here.held || here.on)
      return true;
    if (wantedOnly && !std::ranges::binary_search(m_host, prefab))
      return false;
    steps.push_back({prefab, true});
    return true;
  });
}

std::vector<Step> Mirror::Release(bool keepWanted, const Query &local) {
  std::vector<Step> steps;
  for (auto it = m_ours.begin(); it != m_ours.end();) {
    const auto prefab = *it;
    if (keepWanted && std::ranges::binary_search(m_host, prefab)) {
      ++it;
      continue;
    }
    const auto here = local(prefab);
    // Our own quest asked for it meanwhile: left on, its to release. Else
    // off, whatever our read of its mode says: one read as off already is
    // turned off again (a no-op), and one we could not read (an unknown
    // node's, the handler's arrays) is not left on at the leave
    // (prefabs-guest: on all session long, no step at the leave, 2026-11-29).
    if (!here.held)
      steps.push_back({prefab, false});
    it = m_ours.erase(it);
  }
  return steps;
}
} // namespace tandem::prefabs

namespace tandem::gates {
namespace {
std::uint8_t OpenBit(Gate gate) {
  return gate == Gate::Watson ? proto::kGateWatsonOpen : proto::kGateDogtownOpen;
}
std::uint8_t InBit(Gate gate) {
  return gate == Gate::Watson ? proto::kGateInWatson : proto::kGateInDogtown;
}
std::uint8_t Bit(Gate gate) { return static_cast<std::uint8_t>(1u << static_cast<unsigned>(gate)); }
} // namespace

bool Open(std::uint8_t flags, Gate gate) { return (flags & OpenBit(gate)) != 0; }
bool Inside(std::uint8_t flags, Gate gate) { return (flags & InBit(gate)) != 0; }

std::vector<Gate> Behind(std::uint8_t host, std::uint8_t guest) {
  std::vector<Gate> out;
  for (const auto gate : kGates)
    if (Open(host, gate) && !Open(guest, gate))
      out.push_back(gate);
  return out;
}

bool Past(std::uint8_t host, std::uint8_t guest, Gate gate) {
  if (!Open(host, gate) || Open(guest, gate))
    return false;
  // Watson's lockdown keeps the guest in; Dogtown's gate keeps it out.
  const bool guestKept = gate == Gate::Watson ? Inside(guest, gate) : !Inside(guest, gate);
  const bool hostPast = gate == Gate::Watson ? !Inside(host, gate) : Inside(host, gate);
  return guestKept && hostPast;
}

std::optional<Gate> Met(std::uint8_t host, std::uint8_t guest, bool hostKnown, float distance) {
  if (!hostKnown || !(distance >= 0.f) || distance > kBarrierReach)
    return std::nullopt;
  for (const auto gate : kGates)
    if (Past(host, guest, gate))
      return gate;
  return std::nullopt;
}

std::optional<Gate> Watcher::Update(std::uint8_t host, std::uint8_t guest, bool hostKnown,
                                    float distance) {
  // Re-armed once the host is on our side again or our story opened it (not
  // by distance: walking off and back is the same crossing).
  for (const auto gate : kGates)
    if (!Past(host, guest, gate))
      m_told &= static_cast<std::uint8_t>(~Bit(gate));
  const auto met = Met(host, guest, hostKnown, distance);
  if (!met || (m_told & Bit(*met)))
    return std::nullopt;
  m_told |= Bit(*met);
  return met;
}

bool OpenSide(std::uint8_t ours, bool inWatson, bool inDogtown) {
  // The lockdown keeps a V in Watson; Dogtown's gate keeps it out.
  if (!Open(ours, Gate::Watson) && !inWatson)
    return false;
  if (!Open(ours, Gate::Dogtown) && inDogtown)
    return false;
  return true;
}

bool Grounded(bool traced, std::uint16_t flags) {
  const auto move = movement::Unpack(flags);
  const auto placement = movement::PlacementOf(move);
  return traced || (move.known && ((placement == movement::Placement::Ground &&
                                    move.detailed != movement::Detailed::NotInBaseLocomotion) ||
                                   placement == movement::Placement::Swim));
}

Strand Stranded(std::uint8_t ours, bool lifted, bool grounded, const std::optional<Spot> &joined) {
  const bool inWatson = Inside(ours, Gate::Watson), inDogtown = Inside(ours, Gate::Dogtown);
  const bool asJoined = joined && joined->inWatson == inWatson && joined->inDogtown == inDogtown;
  if (!asJoined && !OpenSide(ours, inWatson, inDogtown))
    return Strand::Gate;
  if (lifted && !grounded)
    return Strand::Prefab;
  return Strand::None;
}

std::optional<Spot> Back(std::uint8_t ours, const std::optional<Spot> &joined,
                         const std::vector<Spot> &points, Spot at) {
  if (joined)
    return joined;
  std::optional<Spot> best;
  float bestDistance = 0.f;
  for (const auto &point : points) {
    if (!OpenSide(ours, point.inWatson, point.inDogtown))
      continue;
    const float dx = point.x - at.x, dy = point.y - at.y, dz = point.z - at.z;
    const float distance = dx * dx + dy * dy + dz * dz;
    if (!best || distance < bestDistance) {
      best = point;
      bestDistance = distance;
    }
  }
  return best;
}
} // namespace tandem::gates
