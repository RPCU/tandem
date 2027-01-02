#pragma once

// The other games' bodies that ride a lift of our world, drawn standing in
// our own cabin (tandem/lifts.hpp; docs/architecture/devices.md, "Riding a
// lift"). Lifts.reds says each tick where a cabin is; Runtime::ViewOf adds
// what this keeps to a body's place, for the movement controller (an
// animation thread) as for the scripts.

#include "tandem/lifts.hpp"
#include "tandem/protocol.hpp"

#include <cstdint>
#include <map>
#include <mutex>
#include <vector>

namespace tandem::plugin {
class LiftRiders {
public:
  static LiftRiders &Get();

  // Game thread: a cabin where it is now. The bodies that ride it: the others'
  // Vs (their player ids) and the NPC proxies (their puppet ids).
  std::vector<proto::PlayerId> Seen(std::uint64_t lift, const lifts::Cabin &cabin);
  // Whether any body is still drawn off its stream by this lift.
  bool Carries(std::uint64_t lift) const;
  // The lift is no longer in our world; the session is over.
  void Forget(std::uint64_t lift);
  void Clear();

  // Any thread: how far above its stream this body is drawn now (m).
  float Carry(proto::PlayerId player, std::uint64_t nowUs) const;
  bool Rides(proto::PlayerId player) const;
  // Whether another player's V is in this cabin.
  bool Aboard(std::uint64_t lift) const;
  // Whether this lift, asked to leave `waited` seconds ago, waits for a V
  // beside it; that V is kept for TakeAwaited.
  bool Waits(std::uint64_t lift, float waited);
  // Game thread: the V a lift began to wait for since the last call (0 none).
  proto::PlayerId TakeAwaited();

private:
  struct Body {
    lifts::Rider rider;
    bool aboard{}, beside{};
    float flat{-1.f};
    float nearing{}; // m/s toward the cabin
  };
  struct Lift {
    std::uint64_t lastUs{};
    std::map<proto::PlayerId, Body> bodies;
  };
  struct Carried {
    float up{};
    std::uint64_t atUs{};
    bool rides{};
    std::uint64_t lift{};
  };

  mutable std::mutex m_lock; // never held while a lock of Runtime's is taken
  std::map<std::uint64_t, Lift> m_lifts;
  std::map<proto::PlayerId, Carried> m_carried;
  proto::PlayerId m_awaited{};
};
} // namespace tandem::plugin
