#pragma once

// A partner's styled arms in the two colours of its own style (docs/
// architecture/players.md, "Arm cyberware"; research appearance.md §13.532).
// The renderer has one pair of colours for the scene, our own V's. A brand's
// plates are a picture in light grey where a style's colour goes, a mask that
// says which of the two goes there (red the first, green the second), and
// their own look elsewhere: put together here into a picture of that
// partner's own.

#include "tandem/blocks.hpp"

#include <cstddef>
#include <cstdint>
#include <optional>
#include <span>
#include <vector>

namespace tandem::armpaint {
// No side of a made picture is longer (1 MB each at most on the video card).
inline constexpr std::size_t kLongest = 512;

// One of the game's pictures at some size, compressed; `gamma`: its values are
// sRGB's, as the engine reads it.
struct Picture {
  blocks::Format format{};
  std::size_t width{}, height{};
  bool gamma{};
  std::span<const std::uint8_t> data;
};
struct Painted {
  std::size_t width{}, height{};
  std::vector<std::uint8_t> rgba; // sRGB
};
// A picture's middle colour, 0xRRGGBB: for the log, and to tell an empty one.
std::uint32_t Mean(std::span<const std::uint8_t> rgba);
// `base` with `first` and `second` (0xRRGGBB, linear) where `mask` has them,
// at the base's size. None: one of the two cannot be read.
std::optional<Painted> Paint(const Picture &base, const Picture &mask, std::uint32_t first,
                             std::uint32_t second);
// The picture and each half of it down to one pixel, one after the other, as a
// texture on the video card has them.
struct Sizes {
  struct Level {
    std::size_t width{}, height{}, offset{};
  };
  std::vector<Level> levels;
  std::vector<std::uint8_t> rgba;
};
Sizes SizesOf(const Painted &painted);

// How many times a side is halved for the picture to be no longer than
// kLongest; `levels`: how many sizes there are.
std::size_t Level(std::size_t width, std::size_t height, std::size_t levels);
} // namespace tandem::armpaint
