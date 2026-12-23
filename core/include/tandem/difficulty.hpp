#pragma once

// The co-op difficulty as the settings page shows it (docs/architecture/
// coop-menu.md, "Settings"): one row for the whole, Relaxed, Normal or Hard,
// and one for how tough enemies are, over the rules tandem.ini holds
// (enemy_scaling, enemy_scaling_health, stealth_scaling, level_gap: each
// kept as it is, so an older file reads as before). Values that are none of
// these are the player's own mix (Custom). The script
// (scripts/tandem/Settings.reds) asks `TandemCoopRules`
// (plugin/src/coop_natives.cpp).

#include <cstdint>
#include <string>
#include <string_view>

namespace tandem::difficulty {
// The host's rules that make the difficulty.
struct Mix {
  bool enemyScaling{true};
  float enemyHealth{0.6f}; // per extra player (scaling::kHealthPerPlayer)
  bool stealth{true};
  std::uint8_t levelGap{8}; // 0: the plain mean (progress::kDefaultLevelGap)
};

enum class Preset : std::int32_t { Relaxed = 0, Normal = 1, Hard = 2, Custom = 3 };
// Normal is tandem.ini's defaults.
Mix MixOf(Preset preset);
Preset PresetOf(const Mix &mix);

// How tough enemies are for each extra player near them. Solo: enemy
// scaling off.
enum class Enemies : std::int32_t { Solo = 0, Little = 1, Tougher = 2, Much = 3, Custom = 4 };
Enemies EnemiesOf(bool scaling, float health);

// What tandem.ini's `key` becomes when the preset, or the enemies' step, is
// picked, as the file writes it. "" when it leaves that key alone (Custom,
// a key it does not hold; with Solo, the health, kept for later).
std::string PresetValue(Preset preset, std::string_view key);
std::string EnemiesValue(Enemies enemies, std::string_view key);
} // namespace tandem::difficulty
