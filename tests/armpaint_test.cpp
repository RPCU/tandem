#include "tandem/armpaint.hpp"

#include <doctest/doctest.h>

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

TEST_CASE("armpaint: a PNG, its rows whole") {
  armpaint::Painted painted{300, 70, std::vector<std::uint8_t>(300 * 70 * 4)};
  for (std::size_t i = 0; i < painted.rgba.size(); ++i)
    painted.rgba[i] = static_cast<std::uint8_t>(i * 7);
  const auto png = armpaint::Png(painted);
  const auto big = [&](std::size_t at) {
    return static_cast<std::uint32_t>(png[at]) << 24 | png[at + 1] << 16 | png[at + 2] << 8 |
           png[at + 3];
  };
  CHECK(png[1] == 'P');
  CHECK(big(16) == 300);
  CHECK(big(20) == 70);
  // The end mark's known sum, and the rows out of their plain blocks.
  CHECK(big(png.size() - 4) == 0xAE426082u);
  std::vector<std::uint8_t> rows;
  std::size_t at = 33 + 8 + 2;
  for (bool last = false; !last;) {
    last = png[at] == 1;
    const std::size_t size = png[at + 1] | png[at + 2] << 8;
    CHECK((size ^ (png[at + 3] | png[at + 4] << 8)) == 0xFFFF);
    rows.insert(rows.end(), png.begin() + static_cast<std::ptrdiff_t>(at + 5),
                png.begin() + static_cast<std::ptrdiff_t>(at + 5 + size));
    at += 5 + size;
  }
  REQUIRE(rows.size() == (300 * 4 + 1) * 70);
  CHECK(rows[0] == 0);
  CHECK(rows[1] == painted.rgba[0]);
  CHECK(rows[(300 * 4 + 1) * 69 + 1] == painted.rgba[300 * 4 * 69]);
}
