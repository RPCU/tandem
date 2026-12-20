#pragma once

// The rain on every game (docs/architecture/world.md, "Rain"): the host's
// weather state by name, and the wetness its rain built up. The weather
// system adds to its moisture and puddles while it rains and dries them
// when it stops, each game at its own pace from its own history (research
// world.md §13.341); a guest takes the host's two values, and its own
// weather system carries on from them.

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

// What a guest whose weather is not the host's does (World.reds Follow):
// Blend into the host's when the host's changed since we last set it
// (`hostChanged`: by its name, not by a word of the host's coming, which the
// unchanged 10 s repeat does too) or we never set it (`set` false); SetBack
// (at once, above the usual priority) when ours left it with no change of
// the host's, kSettle s after we set it (another mod: WeatherSwitcher, a
// console call); else Wait: still blending. A repeat landing in the check of
// another mod's change counted it as a blend (mods-weather, 1 in 7 per
// change, 2026-12-20).
inline constexpr float kSettle = 15.f;
enum class Follow : std::int32_t { Wait = 0, Blend = 1, SetBack = 2 };
Follow FollowHost(bool hostChanged, bool set, float sinceSet);
} // namespace tandem::weather
