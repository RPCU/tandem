#pragma once

// The rain's wetness (docs/architecture/world.md, "Rain"; research
// time.md §13.341, measured on 2.51 offline with tools/re, read-only): the
// weather runtime system (worldRuntimeSystemWeather, 0x230 bytes) keeps
// the moisture rain built up at +0x100 and how far puddles grew at +0x104
// (0..1). Its update adds to both while it rains (+0x108, the intensity,
// times the area's speeds at +0x10C and +0x110) and dries them when it
// does not (+0x114, +0x118), clamped to 0..1: written values carry on from
// there. The script interface (worldWeatherScriptInterface,
// `GameInstance.GetWeatherSystem`) holds the system at +0x40; its
// GetRainMoisture and GetRainPuddles blend each value with a quest's
// override (+0x120 its weight, +0x124 and +0x128 its values), which is
// left alone here.

#include "tandem/weather.hpp"

namespace RED4ext {
struct IScriptable;
}

namespace tandem::plugin::engine {
// The startup check (engine/access.cpp): the two classes' sizes and the
// code of the update's integration and of the two script getters as
// measured; the feature "rain wetness" is on or off after it.
bool CheckWeather();

// Game thread. `system`: the weather script interface. False when the
// feature is off or `system` is not one.
bool ReadRainWetness(RED4ext::IScriptable *system, float &moisture, float &puddles);
// Sets both (each clamped to 0..1; a negative one is left as it is).
bool SetRainWetness(RED4ext::IScriptable *system, float moisture, float puddles);

// The sky as it stands (feature "weather change"; research time.md
// §13.541): the weather system keeps the state it goes to and the one it
// leaves, and the environment how far each is blended in. The cycle's or a
// set weather's; an area's own weather over it (+0x84) is its place's, not
// read. Game thread. False when the feature is off or nothing is set yet.
bool ReadSky(RED4ext::IScriptable *system, weather::Sky &sky);
// Puts a sky here as the engine restores one from a save: the state it
// leaves, the one it goes to, how far; no change (from 0): the state at once.
// Our own weather cycle stops, as with Codeware's SetWeather. False: off, or
// a state this game has not (another game's mod).
bool LaySky(RED4ext::IScriptable *system, const weather::Sky &sky);
} // namespace tandem::plugin::engine
