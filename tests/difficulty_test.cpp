// The co-op difficulty's presets over tandem.ini's rules (docs/architecture/
// coop-menu.md, "Settings").

#include "tandem/difficulty.hpp"
#include "tandem/progress.hpp"
#include "tandem/scaling.hpp"
#include "tandem/settings.hpp"

#include <doctest/doctest.h>

#include <string>

using namespace tandem;
using difficulty::Enemies;
using difficulty::Mix;
using difficulty::Preset;

TEST_CASE("difficulty: Normal is what tandem.ini holds untouched") {
  const auto normal = difficulty::MixOf(Preset::Normal);
  CHECK(normal.enemyScaling);
  CHECK(normal.enemyHealth == scaling::kHealthPerPlayer);
  CHECK(normal.stealth);
  CHECK(normal.levelGap == progress::kDefaultLevelGap);
  CHECK(difficulty::PresetOf(Mix{}) == Preset::Normal);
}

TEST_CASE("difficulty: a preset picked is read back as that preset") {
  for (const auto preset : {Preset::Relaxed, Preset::Normal, Preset::Hard}) {
    // As the page does: each key's value written, then read.
    const auto value = [&](const char *key) {
      CHECK(settings::IsEditable(key));
      return difficulty::PresetValue(preset, key);
    };
    const Mix read{.enemyScaling = value("enemy_scaling") == "on",
                   .enemyHealth = std::stof(value("enemy_scaling_health")),
                   .stealth = value("stealth_scaling") == "on",
                   .levelGap = static_cast<std::uint8_t>(std::stoi(value("level_gap")))};
    CHECK(difficulty::PresetOf(read) == preset);
  }
  CHECK(difficulty::PresetValue(Preset::Hard, "friendly_fire") == "");
  CHECK(difficulty::PresetValue(Preset::Custom, "level_gap") == "");
}

TEST_CASE("difficulty: harder is never easier in any part") {
  const auto relaxed = difficulty::MixOf(Preset::Relaxed);
  const auto normal = difficulty::MixOf(Preset::Normal);
  const auto hard = difficulty::MixOf(Preset::Hard);
  CHECK(relaxed.enemyHealth < normal.enemyHealth);
  CHECK(normal.enemyHealth < hard.enemyHealth);
  CHECK(relaxed.levelGap < normal.levelGap);
  CHECK(normal.levelGap < hard.levelGap);
}

TEST_CASE("difficulty: one part changed is the player's own mix") {
  CHECK(difficulty::PresetOf({.enemyScaling = false}) == Preset::Custom);
  CHECK(difficulty::PresetOf({.enemyHealth = 1.0f}) == Preset::Custom);
  CHECK(difficulty::PresetOf({.stealth = false}) == Preset::Custom);
  CHECK(difficulty::PresetOf({.levelGap = 0}) == Preset::Custom);
}

TEST_CASE("difficulty: every set of rules 0.4.0's page could leave, and others, reads as itself") {
  // Its rows (scaling and stealth on or off, a gap of 8, 5, 12 or off) and
  // healths written by hand: Custom but for the presets' own.
  int presets = 0;
  for (const bool scaling : {true, false})
    for (const bool stealth : {true, false})
      for (const int gap : {8, 5, 12, 0, 10})
        for (const float health : {0.6f, 0.f, 0.3f, 1.f, 1.4f, 2.5f}) {
          const Mix mix{.enemyScaling = scaling,
                        .enemyHealth = health,
                        .stealth = stealth,
                        .levelGap = static_cast<std::uint8_t>(gap)};
          const auto preset = difficulty::PresetOf(mix);
          if (preset == Preset::Custom)
            continue;
          ++presets;
          const auto of = difficulty::MixOf(preset);
          CHECK(of.enemyScaling == scaling);
          CHECK(of.enemyHealth == health);
          CHECK(of.stealth == stealth);
          CHECK(of.levelGap == gap);
        }
  CHECK(presets == 3);
}

TEST_CASE("difficulty: how tough enemies are") {
  CHECK(difficulty::EnemiesOf(false, 0.6f) == Enemies::Solo);
  CHECK(difficulty::EnemiesOf(true, 0.3f) == Enemies::Little);
  CHECK(difficulty::EnemiesOf(true, 0.6f) == Enemies::Tougher);
  CHECK(difficulty::EnemiesOf(true, 1.0f) == Enemies::Much);
  CHECK(difficulty::EnemiesOf(true, 2.0f) == Enemies::Custom);
  // Solo keeps the health it had; any other step puts scaling on.
  CHECK(difficulty::EnemiesValue(Enemies::Solo, "enemy_scaling") == "off");
  CHECK(difficulty::EnemiesValue(Enemies::Solo, "enemy_scaling_health") == "");
  CHECK(difficulty::EnemiesValue(Enemies::Much, "enemy_scaling") == "on");
  CHECK(difficulty::EnemiesValue(Enemies::Much, "enemy_scaling_health") == "1.0");
  CHECK(difficulty::EnemiesValue(Enemies::Custom, "enemy_scaling") == "");
}
