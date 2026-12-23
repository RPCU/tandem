#pragma once

// A real ride on other machines and another link: the driver's own
// submissions as recorded, but the passenger's frames, the transit, its
// jitter, the losses and the passenger's own stalls drawn from a seed.
// Deterministic: the same seed is the same ride everywhere (no <random>
// distribution). docs/architecture/recordings.md, "Mixed machines".

#include "ride_replay.hpp"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <sstream>
#include <string>
#include <utility>
#include <vector>

namespace tandem::ride {
// (splitmix64: seeds next to each other draw nothing alike.)
struct Dice {
  std::uint64_t state;
  double Next() {
    auto z = state += 0x9E3779B97F4A7C15ull;
    z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ull;
    z = (z ^ (z >> 27)) * 0x94D049BB133111EBull;
    return static_cast<double>((z ^ (z >> 31)) >> 11) / static_cast<double>(1ull << 53);
  }
  double In(double low, double high) { return low + (high - low) * Next(); }
};

struct Mix {
  std::uint64_t seed{};
  double fps{}, uneven{};          // the passenger's frames, each off by up to this share
  double transitMs{}, jitterMs{};  // each state: transit, and up to this much more
  double loss{};                   // of its datagrams
  double readUs{};                 // the frame's moment read up to this late
  double stallEveryS{}, stallMs{}; // the passenger's own (0: none)

  static Mix Of(std::uint64_t seed) {
    Dice dice{seed * 1'000'003};
    Mix mix{.seed = seed};
    // As many slow machines as fast ones.
    mix.fps = 20.0 * std::pow(7.2, dice.Next()); // 20 to 144
    mix.uneven = dice.In(0.02, 0.4);
    mix.transitMs = 5.0 * std::pow(24.0, dice.Next()); // 5 to 120
    mix.jitterMs = dice.In(0.0, 40.0);
    mix.loss = dice.Next() < 0.4 ? 0.0 : dice.In(0.0, 0.05);
    mix.readUs = dice.In(50.0, 500.0);
    if (dice.Next() < 0.5) {
      mix.stallEveryS = dice.In(4.0, 9.0);
      mix.stallMs = dice.In(100.0, 600.0);
    }
    return mix;
  }
  std::string Say() const {
    std::ostringstream text;
    text.precision(3);
    text << "seed " << seed << ": " << fps << " fps +-" << uneven * 100 << " %, " << transitMs
         << " ms +" << jitterMs << ", " << loss * 100 << " % lost, moment read " << readUs
         << " us late";
    if (stallEveryS > 0)
      text << ", stalls of " << stallMs << " ms every " << stallEveryS << " s";
    return text.str();
  }
};

inline Cut Mixed(const Cut &from, const Mix &mix) {
  Dice dice{(mix.seed * 1'000'003) ^ 0xA5A5A5A500000000ull};
  Cut cut{.driver = from.driver, .events = {}};
  std::vector<Event> events;
  for (std::size_t n = 0; n < cut.driver.size(); ++n) {
    // Sent at the driver's next net pass, 2 to 12 ms after its frame.
    const double late = dice.In(2.0, 12.0) + mix.transitMs + dice.In(0.0, mix.jitterMs);
    if (dice.Next() < mix.loss)
      continue;
    events.push_back(
        {.hostUs = cut.driver[n].timeUs + static_cast<std::uint64_t>(late * 1e3), .submitted = n});
  }
  if (events.empty())
    return cut;
  const auto bodyUs = static_cast<std::uint64_t>(
      (std::max(65.0, mix.transitMs + 33.0) + std::min(mix.jitterMs, 100.0)) * 1e3);
  const auto endUs = cut.driver.back().timeUs;
  double at = static_cast<double>(events.front().hostUs) + 1'000.0;
  double nextStall = at + mix.stallEveryS * 1e6;
  double step = 1e6 / mix.fps;
  while (at < static_cast<double>(endUs)) {
    const auto us = static_cast<std::uint64_t>(at + dice.In(0.0, mix.readUs));
    events.push_back({.frame = true,
                      .hostUs = us,
                      .localUs = us,
                      // The engine's step: held at its longest through a stall.
                      .stepS = std::min(static_cast<float>(step / 1e6), 0.066f),
                      .bodyUs = bodyUs});
    step = 1e6 / mix.fps * dice.In(1.0 - mix.uneven, 1.0 + mix.uneven);
    if (mix.stallEveryS > 0 && at + step >= nextStall) {
      step += mix.stallMs * 1e3;
      nextStall += mix.stallEveryS * 1e6;
    }
    at += step;
  }
  // A state that came by a frame's moment was there for it.
  std::ranges::stable_sort(events, [](const Event &a, const Event &b) {
    return std::pair(a.hostUs, a.frame) < std::pair(b.hostUs, b.frame);
  });
  cut.events = std::move(events);
  return cut;
}
} // namespace tandem::ride
