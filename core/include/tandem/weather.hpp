#pragma once

// The rain on every game (docs/architecture/world.md, "Rain"): the host's
// weather state by name, and the wetness its rain built up. The weather
// system adds to its moisture and puddles while it rains and dries them
// when it stops, each game at its own pace from its own history (research
// world.md §13.341); a guest takes the host's two values, and its own
// weather system carries on from them.

#include "tandem/protocol.hpp"

#include <cstdint>

namespace tandem::weather {
// How far a guest's wetness may be from the host's before it is set: the
// two games add the same rain between the host's words (10 s apart), so
// what differs is a guest's own history (it joined, or blended into the
// host's weather). Set at every word, a value 1% off would only jitter.
inline constexpr float kWetnessSlack = 0.02f;

// Whether a guest sets its wetness (moisture or puddles, 0..1) to the
// host's: the host said one (not proto::kNoWetness), ours is readable
// (0..1), and they are more than kWetnessSlack apart.
bool SetsWetness(float ours, float hosts);

// Where a sky is: the state it goes to, the one it leaves, how long the
// change takes (real seconds) and how far it is (0..1; 1: there). The game
// names a state from the first instant of the change to it, and the change
// takes minutes: two skies of one name can look nothing alike (fog on a
// guest for a minute after its join, the host's sky clear: 2026-12-27).
struct Sky {
  std::uint64_t to{}, from{};
  float blend{};
  float progress{1.f};
};
// A change's length in real seconds: the game's own cycle counts in game
// hours, of a day that runs kDayRate times as fast; a set weather in seconds.
inline constexpr float kDayRate = 8.f;
float BlendSeconds(float blend, bool gameHours);
// What the host says of its sky: its change, or none when it is over or its
// numbers are no change's.
Sky Said(Sky sky);
// The host's word `seconds` after it was said: its change has gone on since,
// to its end at most (then no change is left to lay). A world that stood
// still as it was said is left as it is.
proto::World AsOf(proto::World said, float seconds);

// What a guest does about its sky (World.reds Follow). Lay: the host's put
// here as it stands, in the middle of its change if it is in one. SetBack:
// the same, and another mod changed ours (WeatherSwitcher, a console call):
// it left the host's kSettle s after we set it, with no change of the host's
// name. Wait: ours is the host's, or its next word tells.
struct Seen {
  bool first{};       // nothing laid yet: a join, a load of ours, a loading screen since
  bool hostChanged{}; // the host's name is not the one we laid
  bool same{};        // ours goes to the host's state
  bool fresh{};       // a word of the host's just came (its progress is of now)
  float ours{-1.f};   // how far ours is (below 0: not readable)
  float hosts{1.f};
  float sinceSet{};
};
inline constexpr float kSettle = 15.f;
// How far apart two skies of one change may be before a guest lays the
// host's again (its words are read as of now, AsOf): seen as a jump past this.
inline constexpr float kSkySlack = 0.15f;
enum class Follow : std::int32_t { Wait = 0, Lay = 1, SetBack = 2 };
Follow FollowHost(const Seen &seen);
} // namespace tandem::weather
