#pragma once

// The rain on every game (docs/architecture/world.md, "Rain"): the host's
// weather state by name, and the wetness its rain built up. The weather
// system adds to its moisture and puddles while it rains and dries them
// when it stops, each game at its own pace from its own history (research
// world.md §13.341); a guest takes the host's two values, and its own
// weather system carries on from them.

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
} // namespace tandem::weather
