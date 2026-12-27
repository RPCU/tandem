#include "tandem/armpaint.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <array>
#include <cstdlib>
#include <vector>

using namespace tandem;

namespace {
// One colour a block (BC1, both ends the same): 565.
std::vector<std::uint8_t> Flat(std::initializer_list<std::uint16_t> blocks) {
  std::vector<std::uint8_t> out;
  for (const auto c : blocks)
    out.insert(out.end(),
               {static_cast<std::uint8_t>(c), static_cast<std::uint8_t>(c >> 8),
                static_cast<std::uint8_t>(c), static_cast<std::uint8_t>(c >> 8), 0, 0, 0, 0});
  return out;
}
constexpr std::uint16_t kRed = 0xF800, kGreen = 0x07E0, kBlack = 0, kWhite = 0xFFFF;
std::array<int, 4> At(const std::vector<std::uint8_t> &rgba, std::size_t width, std::size_t x,
                      std::size_t y) {
  const auto at = 4 * (y * width + x);
  return {rgba[at], rgba[at + 1], rgba[at + 2], rgba[at + 3]};
}
} // namespace

TEST_CASE("blocks: the plain formats") {
  const auto colours = blocks::Decode(blocks::Format::Bc1, 8, 4, Flat({kRed, kGreen}));
  REQUIRE(colours);
  CHECK(At(*colours, 8, 0, 0) == std::array{255, 0, 0, 255});
  CHECK(At(*colours, 8, 7, 3) == std::array{0, 255, 0, 255});
  // Two ends and what is between them, one index a pixel.
  const std::vector<std::uint8_t> ramp{0xFF, 0xFF, 0, 0, 0b11'10'01'00, 0, 0, 0};
  const auto four = blocks::Decode(blocks::Format::Bc1, 4, 4, ramp);
  REQUIRE(four);
  CHECK(At(*four, 4, 0, 0)[0] == 255);
  CHECK(At(*four, 4, 1, 0)[0] == 0);
  CHECK(At(*four, 4, 2, 0)[0] == 170);
  CHECK(At(*four, 4, 3, 0)[0] == 85);
  // One channel, in all three; two, in red and green.
  const std::vector<std::uint8_t> one{200, 100, 0b00'001'000, 0, 0, 0, 0, 0};
  const auto grey = blocks::Decode(blocks::Format::Bc4, 4, 4, one);
  REQUIRE(grey);
  CHECK(At(*grey, 4, 0, 0) == std::array{200, 200, 200, 255});
  CHECK(At(*grey, 4, 1, 0) == std::array{100, 100, 100, 255});
  auto two = one;
  two.insert(two.end(), {50, 50, 0, 0, 0, 0, 0, 0});
  const auto pair = blocks::Decode(blocks::Format::Bc5, 4, 4, two);
  REQUIRE(pair);
  CHECK(At(*pair, 4, 1, 0) == std::array{100, 50, 0, 255});
}

TEST_CASE("blocks: BC7 by hand") {
  // Mode 6: seven bits a channel and a last one shared, 4 bits a pixel. Both
  // ends alike: one colour, (255, 129, 1, 255).
  std::array<std::uint8_t, 16> block{};
  std::size_t at = 0;
  const auto put = [&](unsigned value, int count) {
    for (int i = 0; i < count; ++i, ++at)
      block[at / 8] = static_cast<std::uint8_t>(block[at / 8] | (value >> i & 1) << at % 8);
  };
  put(1u << 6, 7);
  for (const unsigned channel : {127u, 64u, 0u, 127u}) {
    put(channel, 7);
    put(channel, 7);
  }
  put(3, 2);
  const auto flat = blocks::Decode(blocks::Format::Bc7, 4, 4, block);
  REQUIRE(flat);
  CHECK(At(*flat, 4, 0, 0) == std::array{255, 129, 1, 255});
  CHECK(At(*flat, 4, 3, 3) == std::array{255, 129, 1, 255});
  // No mode at all is black, and too few bytes are no picture.
  CHECK(At(*blocks::Decode(blocks::Format::Bc7, 4, 4, std::array<std::uint8_t, 16>{}), 4, 0, 0) ==
        std::array{0, 0, 0, 0});
  CHECK_FALSE(blocks::Decode(blocks::Format::Bc7, 8, 4, block));
  CHECK_FALSE(blocks::Decode(blocks::Format::Bc1, 0, 4, block));
}

TEST_CASE("armpaint: each colour where the mask has it, the rest as it was") {
  const auto base = Flat({kWhite, kWhite, 0x8410}), mask = Flat({kRed, kGreen, kBlack});
  const auto painted =
      armpaint::Paint({blocks::Format::Bc1, 12, 4, true, base},
                      {blocks::Format::Bc1, 12, 4, true, mask}, 0x0000FF, 0xFFFF00);
  REQUIRE(painted);
  CHECK(At(painted->rgba, 12, 1, 1) == std::array{0, 0, 255, 255});
  CHECK(At(painted->rgba, 12, 5, 1) == std::array{255, 255, 0, 255});
  const auto grey = At(painted->rgba, 12, 9, 1);
  CHECK(std::abs(grey[0] - 132) <= 1);
  CHECK(std::abs(grey[1] - 130) <= 1);
  CHECK(armpaint::Mean(std::array<std::uint8_t, 8>{0, 10, 255, 255, 100, 20, 255, 0}) == 0x320FFF);
  CHECK(armpaint::Mean({}) == 0);
  // A linear colour is written as sRGB: 0x37 of 0xFF in light is 0x80 there.
  const auto half = armpaint::Paint({blocks::Format::Bc1, 4, 4, true, Flat({kWhite})},
                                    {blocks::Format::Bc1, 4, 4, true, Flat({kRed})}, 0x373737, 0);
  REQUIRE(half);
  CHECK(std::abs(At(half->rgba, 4, 0, 0)[0] - 128) <= 1);
  // A mask half the size.
  const auto small =
      armpaint::Paint({blocks::Format::Bc1, 8, 8, true, Flat({kWhite, kWhite, kWhite, kWhite})},
                      {blocks::Format::Bc1, 4, 4, true, Flat({kRed})}, 0xFF0000, 0);
  REQUIRE(small);
  CHECK(At(small->rgba, 8, 7, 7) == std::array{255, 0, 0, 255});
  CHECK_FALSE(armpaint::Paint({blocks::Format::Bc1, 8, 8, true, Flat({kWhite})},
                              {blocks::Format::Bc1, 4, 4, true, Flat({kRed})}, 0, 0));
}

TEST_CASE("armpaint: the size it is made at") {
  CHECK(armpaint::Level(2048, 2048, 12) == 2);
  CHECK(armpaint::Level(4096, 1024, 13) == 3);
  CHECK(armpaint::Level(512, 512, 10) == 0);
  CHECK(armpaint::Level(2048, 2048, 1) == 0); // no smaller one: as it is
}

TEST_CASE("armpaint: every size of a picture, each half the last") {
  armpaint::Painted painted{8, 4, std::vector<std::uint8_t>(8 * 4 * 4, 255)};
  for (std::size_t y = 0; y < 4; ++y) // its left half black
    for (std::size_t x = 0; x < 4; ++x)
      for (std::size_t c = 0; c < 3; ++c)
        painted.rgba[4 * (y * 8 + x) + c] = 0;
  const auto sizes = armpaint::SizesOf(painted);
  REQUIRE(sizes.levels.size() == 4); // 8x4, 4x2, 2x1, 1x1
  std::size_t at = 0, width = 8, height = 4;
  for (const auto &level : sizes.levels) {
    CHECK(level.width == width);
    CHECK(level.height == height);
    CHECK(level.offset == at);
    at += 4 * width * height;
    width = std::max<std::size_t>(1, width / 2);
    height = std::max<std::size_t>(1, height / 2);
  }
  CHECK(sizes.rgba.size() == at);
  CHECK(std::equal(painted.rgba.begin(), painted.rgba.end(), sizes.rgba.begin()));
  const auto pixel = [&](std::size_t level, std::size_t x) {
    const auto *from = sizes.rgba.data() + sizes.levels[level].offset + 4 * x;
    return std::array<int, 4>{from[0], from[1], from[2], from[3]};
  };
  CHECK(pixel(2, 0) == std::array{0, 0, 0, 255});
  CHECK(pixel(2, 1) == std::array{255, 255, 255, 255});
  // Half the light, not half the number.
  CHECK(std::abs(pixel(3, 0)[0] - 188) <= 1);
  CHECK(pixel(3, 0)[3] == 255);
  // An odd side: the last row or column is not lost.
  const auto odd = armpaint::SizesOf({3, 1, {0, 0, 0, 255, 0, 0, 0, 255, 255, 255, 255, 255}});
  REQUIRE(odd.levels.size() == 2);
  CHECK(odd.rgba.size() == 16);
  CHECK(odd.rgba[12] > 100);
}
