#pragma once

// The host's V taken far by its story (a quest's teleport, a fade), the
// others told at once (docs/architecture/travel.md, "Taken somewhere else").
//
// The word used to wait until our V had stood a second there, in case the
// quest moves it on. A far move brings a loading screen first, and behind
// it our scripts stand still: 16 s in pair-along-line (2026-12-24), the
// partner beside a body that says "Loading", then its own loading screen
// after ours. So the move is kept here as it happens, and the net thread,
// which runs on, says it as our loading screen shows. Moved on meanwhile:
// said again once our V stands. No loading screen (a move close by): said
// once it stands, as before.

#include "tandem/protocol.hpp"

#include <cstdint>
#include <optional>

namespace tandem::travel {
class TakenFar {
public:
  // Nearer than this to the place said, our V stands where it was said to.
  static constexpr float kThereM = 100.f;

  struct Place {
    proto::Vec3 position;
    float yaw{};
    friend bool operator==(const Place &, const Place &) = default;
  };

  // The script: our V was taken to `at`, and nothing of ours explains it.
  void Taken(const Place &at);
  // The net thread, each pass: our loading screen shows (`loading`): the
  // place to say now, once.
  std::optional<Place> Loading(bool loading);
  // The script: our V has stood a second at `at`: say it now? Not when it
  // was said already, and there it is.
  bool Stands(const proto::Vec3 &at);
  // Explained after all (a moment of ours, our V down), or the session over.
  void Clear() { m_taken.reset(), m_said.reset(); }

private:
  std::optional<Place> m_taken; // not said yet
  std::optional<Place> m_said;  // said behind the loading screen
};

// A guest hears that offer: does it go along, unasked?
enum class Along : std::int32_t {
  Offered = 0, // no: offered as any (not beside it, or it cannot follow)
  Goes = 1,    // at once
  Waits = 2,   // once the host's loading screen is over (a gate may lie between)
  Gated = 3,   // offered: a gate our story keeps closed lies between
};
struct AlongAsk {
  bool taken{};       // the host's V, taken by its story (reason 3)
  bool grouped{};     // the story's group: the host's V and ours
  float beside{};     // seconds since our V stood beside it
  bool gateBetween{}; // our story's closed gate between our V and where it says it is
  bool gateMayLie{};  // our story keeps a gate closed that the host's does not
  bool hostLoads{};   // the host is behind its loading screen: it does not know its side yet
  bool locked{};      // our game's fast travel is locked (combat, a vehicle, a call)
};
inline constexpr float kBesideSeconds = 8.f;
Along GoesAlong(const AlongAsk &ask);
} // namespace tandem::travel
