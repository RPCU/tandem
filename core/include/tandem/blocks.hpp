#pragma once

// The game's compressed pictures as plain ones: the formats its textures of
// colours and masks have (BC1, BC3's colour, BC4, BC5, BC7), read on the
// processor. For a picture made from the player's own files while the game
// runs (tandem/armpaint.hpp).

#include <cstddef>
#include <cstdint>
#include <optional>
#include <span>
#include <vector>

namespace tandem::blocks {
enum class Format : std::uint8_t { Bc1, Bc3, Bc4, Bc5, Bc7 };

// A block of 4 by 4 pixels, in bytes.
constexpr std::size_t BlockBytes(Format format) {
  return format == Format::Bc1 || format == Format::Bc4 ? 8 : 16;
}
constexpr std::size_t Bytes(Format format, std::size_t width, std::size_t height) {
  return (width + 3) / 4 * ((height + 3) / 4) * BlockBytes(format);
}

// RGBA, 8 bits each, row by row. One channel (BC4) is in all three colours,
// two (BC5) in red and green. None: fewer bytes than the picture needs.
std::optional<std::vector<std::uint8_t>>
Decode(Format format, std::size_t width, std::size_t height, std::span<const std::uint8_t> data);
} // namespace tandem::blocks
