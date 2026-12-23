#include "tandem/difficulty.hpp"

#include <array>
#include <cmath>

namespace tandem::difficulty {
namespace {
struct Step {
  Enemies enemies;
  float health;
  const char *text;
};
constexpr std::array<Step, 3> kSteps{Step{Enemies::Little, 0.3f, "0.3"},
                                     Step{Enemies::Tougher, 0.6f, "0.6"},
                                     Step{Enemies::Much, 1.0f, "1.0"}};

// The rules carry the health in whole percent.
bool Same(float a, float b) { return std::abs(a - b) < 0.005f; }
} // namespace

Mix MixOf(Preset preset) {
  switch (preset) {
  case Preset::Relaxed:
    return {.enemyScaling = true, .enemyHealth = 0.3f, .stealth = false, .levelGap = 5};
  case Preset::Hard:
    return {.enemyScaling = true, .enemyHealth = 1.0f, .stealth = true, .levelGap = 12};
  default:
    return {};
  }
}

Preset PresetOf(const Mix &mix) {
  for (const auto preset : {Preset::Relaxed, Preset::Normal, Preset::Hard}) {
    const auto of = MixOf(preset);
    if (mix.enemyScaling == of.enemyScaling && Same(mix.enemyHealth, of.enemyHealth) &&
        mix.stealth == of.stealth && mix.levelGap == of.levelGap)
      return preset;
  }
  return Preset::Custom;
}

Enemies EnemiesOf(bool scaling, float health) {
  if (!scaling)
    return Enemies::Solo;
  for (const auto &step : kSteps)
    if (Same(health, step.health))
      return step.enemies;
  return Enemies::Custom;
}

std::string EnemiesValue(Enemies enemies, std::string_view key) {
  if (key == "enemy_scaling" && enemies != Enemies::Custom)
    return enemies == Enemies::Solo ? "off" : "on";
  if (key == "enemy_scaling_health")
    for (const auto &step : kSteps)
      if (step.enemies == enemies)
        return step.text;
  return {};
}

std::string PresetValue(Preset preset, std::string_view key) {
  if (preset != Preset::Relaxed && preset != Preset::Normal && preset != Preset::Hard)
    return {};
  const auto mix = MixOf(preset);
  if (key == "stealth_scaling")
    return mix.stealth ? "on" : "off";
  if (key == "level_gap")
    return std::to_string(mix.levelGap);
  return EnemiesValue(EnemiesOf(mix.enemyScaling, mix.enemyHealth), key);
}
} // namespace tandem::difficulty
