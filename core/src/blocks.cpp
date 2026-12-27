#include "tandem/blocks.hpp"

#include <algorithm>
#include <array>
#include <bit>

namespace tandem::blocks {
namespace {
using Pixels = std::array<std::array<std::uint8_t, 4>, 16>;

std::uint64_t Little(const std::uint8_t *at, int bytes) {
  std::uint64_t value = 0;
  for (int i = 0; i < bytes; ++i)
    value |= static_cast<std::uint64_t>(at[i]) << (8 * i);
  return value;
}

// ---- BC1: two colours of 16 bits, two more between them, 2 bits a pixel ----

std::array<int, 3> Colour565(std::uint32_t c) {
  const int r = static_cast<int>(c >> 11 & 31), g = static_cast<int>(c >> 5 & 63),
            b = static_cast<int>(c & 31);
  return {(r * 527 + 23) >> 6, (g * 259 + 33) >> 6, (b * 527 + 23) >> 6};
}

void DecodeBc1(const std::uint8_t *block, bool alwaysFour, Pixels &out) {
  const auto c0 = static_cast<std::uint32_t>(Little(block, 2)),
             c1 = static_cast<std::uint32_t>(Little(block + 2, 2));
  const auto a = Colour565(c0), b = Colour565(c1);
  std::array<std::array<std::uint8_t, 4>, 4> colours{};
  const bool four = alwaysFour || c0 > c1;
  for (std::size_t k = 0; k < 3; ++k) {
    colours[0][k] = static_cast<std::uint8_t>(a[k]);
    colours[1][k] = static_cast<std::uint8_t>(b[k]);
    colours[2][k] = static_cast<std::uint8_t>(four ? (2 * a[k] + b[k] + 1) / 3 : (a[k] + b[k]) / 2);
    colours[3][k] = static_cast<std::uint8_t>(four ? (a[k] + 2 * b[k] + 1) / 3 : 0);
  }
  for (std::size_t i = 0; i < 4; ++i)
    colours[i][3] = four || i < 3 ? 255 : 0;
  auto indices = Little(block + 4, 4);
  for (auto &pixel : out) {
    pixel = colours[indices & 3];
    indices >>= 2;
  }
}

// ---- BC4: two values, six or four more between them, 3 bits a pixel ----

void DecodeBc4(const std::uint8_t *block, Pixels &out, std::size_t channel) {
  const int a = block[0], b = block[1];
  std::array<int, 8> values{a, b, 0, 0, 0, 0, 0, 255};
  const int between = a > b ? 7 : 5;
  for (int i = 1; i < between; ++i)
    values[static_cast<std::size_t>(i) + 1] = ((between - i) * a + i * b + between / 2) / between;
  auto indices = Little(block + 2, 6);
  for (auto &pixel : out) {
    pixel[channel] = static_cast<std::uint8_t>(values[indices & 7]);
    indices >>= 3;
  }
}

// ---- BC7: one of eight modes a block (the Khronos data format's BPTC) ----

struct Mode {
  int subsets, partitionBits, rotationBits, selectionBits, colourBits, alphaBits, endpointP,
      sharedP, indexBits, secondIndexBits;
};
constexpr std::array<Mode, 8> kModes{{
    {3, 4, 0, 0, 4, 0, 1, 0, 3, 0},
    {2, 6, 0, 0, 6, 0, 0, 1, 3, 0},
    {3, 6, 0, 0, 5, 0, 0, 0, 2, 0},
    {2, 6, 0, 0, 7, 0, 1, 0, 2, 0},
    {1, 0, 2, 1, 5, 6, 0, 0, 2, 3},
    {1, 0, 2, 0, 7, 8, 0, 0, 2, 2},
    {1, 0, 0, 0, 7, 7, 1, 0, 4, 0},
    {2, 6, 0, 0, 5, 5, 1, 0, 2, 0},
}};

// Which of a block's two parts each pixel is in, a bit a pixel, and the second
// part's anchor (the pixel whose index is a bit shorter).
constexpr std::array<std::uint16_t, 64> kTwoParts{
    0xCCCC, 0x8888, 0xEEEE, 0xECC8, 0xC880, 0xFEEC, 0xFEC8, 0xEC80, 0xC800, 0xFFEC, 0xFE80,
    0xE800, 0xFFE8, 0xFF00, 0xFFF0, 0xF000, 0xF710, 0x008E, 0x7100, 0x08CE, 0x008C, 0x7310,
    0x3100, 0x8CCE, 0x088C, 0x3110, 0x6666, 0x366C, 0x17E8, 0x0FF0, 0x718E, 0x399C, 0xAAAA,
    0xF0F0, 0x5A5A, 0x33CC, 0x3C3C, 0x55AA, 0x9696, 0xA55A, 0x73CE, 0x13C8, 0x324C, 0x3BDC,
    0x6996, 0xC33C, 0x9966, 0x0660, 0x0272, 0x04E4, 0x4E40, 0x2720, 0xC936, 0x936C, 0x39C6,
    0x639C, 0x9336, 0x9CC6, 0x817E, 0xE718, 0xCCF0, 0x0FCC, 0x7744, 0xEE22,
};
constexpr std::array<std::uint8_t, 64> kTwoAnchor{
    15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 2,  8, 2,  2, 8,
    8,  15, 2,  8,  2,  2,  8,  8,  2,  2,  15, 15, 6,  8,  2,  8,  15, 15, 2, 8,  2, 2,
    2,  15, 15, 6,  6,  2,  6,  8,  15, 15, 2,  2,  15, 15, 15, 15, 15, 2,  2, 15,
};
// Of three, two bits a pixel; the second's and the third's anchors.
constexpr std::array<std::uint32_t, 64> kThreeParts{
    0xAA685050, 0x6A5A5040, 0x5A5A4200, 0x5450A0A8, 0xA5A50000, 0xA0A05050, 0x5555A0A0, 0x5A5A5050,
    0xAA550000, 0xAA555500, 0xAAAA5500, 0x90909090, 0x94949494, 0xA4A4A4A4, 0xA9A59450, 0x2A0A4250,
    0xA5945040, 0x0A425054, 0xA5A5A500, 0x55A0A0A0, 0xA8A85454, 0x6A6A4040, 0xA4A45000, 0x1A1A0500,
    0x0050A4A4, 0xAAA59090, 0x14696914, 0x69691400, 0xA08585A0, 0xAA821414, 0x50A4A450, 0x6A5A0200,
    0xA9A58000, 0x5090A0A8, 0xA8A09050, 0x24242424, 0x00AA5500, 0x24924924, 0x24499224, 0x50A50A50,
    0x500AA550, 0xAAAA4444, 0x66660000, 0xA5A0A5A0, 0x50A050A0, 0x69286928, 0x44AAAA44, 0x66666600,
    0xAA444444, 0x54A854A8, 0x95809580, 0x96969600, 0xA85454A8, 0x80959580, 0xAA141414, 0x96960000,
    0xAAAA1414, 0xA05050A0, 0xA0A5A5A0, 0x96000000, 0x40804080, 0xA9A8A9A8, 0xAAAAAA44, 0x2A4A5254,
};
constexpr std::array<std::uint8_t, 64> kThreeAnchor2{
    3,  3,  15, 15, 8, 3,  15, 15, 8,  8,  6, 6,  6, 5,  3, 3,  3,  3,  8,  15, 3,  3,
    6,  10, 5,  8,  8, 6,  8,  5,  15, 15, 8, 15, 3, 5,  6, 10, 8,  15, 15, 3,  15, 5,
    15, 15, 15, 15, 3, 15, 5,  5,  5,  8,  5, 10, 5, 10, 8, 13, 15, 12, 3,  3,
};
constexpr std::array<std::uint8_t, 64> kThreeAnchor3{
    15, 8, 8, 3,  15, 15, 3,  8,  15, 15, 15, 15, 15, 15, 15, 8,  15, 8,  15, 3,  15, 8,
    15, 8, 3, 15, 6,  10, 15, 15, 10, 8,  15, 3,  15, 10, 10, 8,  9,  10, 6,  15, 8,  15,
    3,  6, 6, 8,  15, 3,  15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 3,  15, 15, 8,
};

constexpr std::array<int, 4> kWeights2{0, 21, 43, 64};
constexpr std::array<int, 8> kWeights3{0, 9, 18, 27, 37, 46, 55, 64};
constexpr std::array<int, 16> kWeights4{0,  4,  9,  13, 17, 21, 26, 30,
                                        34, 38, 43, 47, 51, 55, 60, 64};

int Between(int a, int b, int index, int bits) {
  const auto at = static_cast<std::size_t>(index);
  const int w = bits == 2 ? kWeights2[at] : bits == 3 ? kWeights3[at] : kWeights4[at];
  return ((64 - w) * a + w * b + 32) >> 6;
}

class Bits {
public:
  explicit Bits(const std::uint8_t *block)
      : m_low(Little(block, 8)), m_high(Little(block + 8, 8)) {}
  int Take(int count) {
    const int value = static_cast<int>(m_low & ((1ull << count) - 1));
    if (count > 0) {
      m_low = m_low >> count | m_high << (64 - count);
      m_high >>= count;
    }
    return value;
  }

private:
  std::uint64_t m_low, m_high;
};

int Widened(int value, int bits) {
  value <<= 8 - bits;
  return value | value >> bits;
}

void DecodeBc7(const std::uint8_t *block, Pixels &out) {
  Bits bits(block);
  const int which = std::countr_zero(static_cast<unsigned>(block[0]) | 0x100u);
  if (which >= 8) { // no mode: the format says black
    for (auto &pixel : out)
      pixel = {0, 0, 0, 0};
    return;
  }
  bits.Take(which + 1);
  const auto &mode = kModes[static_cast<std::size_t>(which)];
  const auto partition = static_cast<std::size_t>(bits.Take(mode.partitionBits));
  const int rotation = bits.Take(mode.rotationBits);
  const bool swapped = bits.Take(mode.selectionBits) != 0;
  std::array<std::array<int, 4>, 6> ends{};
  const auto count = static_cast<std::size_t>(2 * mode.subsets);
  for (std::size_t channel = 0; channel < 4; ++channel)
    for (std::size_t e = 0; e < count; ++e)
      ends[e][channel] = bits.Take(channel < 3 ? mode.colourBits : mode.alphaBits);
  int colourBits = mode.colourBits, alphaBits = mode.alphaBits;
  if (mode.endpointP || mode.sharedP) {
    std::array<int, 6> p{};
    for (std::size_t e = 0; e < count; ++e)
      p[e] = mode.endpointP || e % 2 == 0 ? bits.Take(1) : p[e - 1];
    for (std::size_t e = 0; e < count; ++e)
      for (std::size_t channel = 0; channel < 4; ++channel)
        ends[e][channel] = ends[e][channel] << 1 | p[e];
    ++colourBits;
    alphaBits += alphaBits > 0 ? 1 : 0;
  }
  for (std::size_t e = 0; e < count; ++e)
    for (std::size_t channel = 0; channel < 4; ++channel)
      ends[e][channel] = channel < 3     ? Widened(ends[e][channel], colourBits)
                         : alphaBits > 0 ? Widened(ends[e][channel], alphaBits)
                                         : 255;
  const auto partOf = [&](std::size_t pixel) -> std::size_t {
    if (mode.subsets == 2)
      return kTwoParts[partition] >> pixel & 1;
    return mode.subsets == 3 ? kThreeParts[partition] >> (2 * pixel) & 3 : 0;
  };
  const auto isAnchor = [&](std::size_t pixel) {
    return pixel == 0 || (mode.subsets == 2 && pixel == kTwoAnchor[partition]) ||
           (mode.subsets == 3 &&
            (pixel == kThreeAnchor2[partition] || pixel == kThreeAnchor3[partition]));
  };
  std::array<int, 16> first{}, second{};
  for (std::size_t i = 0; i < 16; ++i)
    first[i] = bits.Take(mode.indexBits - (isAnchor(i) ? 1 : 0));
  if (mode.secondIndexBits > 0)
    for (std::size_t i = 0; i < 16; ++i)
      second[i] = bits.Take(mode.secondIndexBits - (i == 0 ? 1 : 0));
  for (std::size_t i = 0; i < 16; ++i) {
    const auto &a = ends[2 * partOf(i)], &b = ends[2 * partOf(i) + 1];
    int colourIndex = first[i], colourWidth = mode.indexBits;
    int alphaIndex = colourIndex, alphaWidth = colourWidth;
    if (mode.secondIndexBits > 0) {
      alphaIndex = second[i];
      alphaWidth = mode.secondIndexBits;
      if (swapped) {
        std::swap(colourIndex, alphaIndex);
        std::swap(colourWidth, alphaWidth);
      }
    }
    for (std::size_t channel = 0; channel < 3; ++channel)
      out[i][channel] =
          static_cast<std::uint8_t>(Between(a[channel], b[channel], colourIndex, colourWidth));
    out[i][3] = static_cast<std::uint8_t>(Between(a[3], b[3], alphaIndex, alphaWidth));
    if (rotation > 0)
      std::swap(out[i][3], out[i][static_cast<std::size_t>(rotation) - 1]);
  }
}
} // namespace

std::optional<std::vector<std::uint8_t>>
Decode(Format format, std::size_t width, std::size_t height, std::span<const std::uint8_t> data) {
  if (width == 0 || height == 0 || data.size() < Bytes(format, width, height))
    return std::nullopt;
  std::vector<std::uint8_t> out(width * height * 4);
  const auto *block = data.data();
  for (std::size_t y = 0; y < height; y += 4)
    for (std::size_t x = 0; x < width; x += 4, block += BlockBytes(format)) {
      Pixels pixels{};
      switch (format) {
      case Format::Bc1:
        DecodeBc1(block, false, pixels);
        break;
      case Format::Bc3:
        DecodeBc1(block + 8, true, pixels);
        DecodeBc4(block, pixels, 3);
        break;
      case Format::Bc4:
        DecodeBc4(block, pixels, 0);
        for (auto &pixel : pixels)
          pixel = {pixel[0], pixel[0], pixel[0], 255};
        break;
      case Format::Bc5:
        DecodeBc4(block, pixels, 0);
        DecodeBc4(block + 8, pixels, 1);
        for (auto &pixel : pixels)
          pixel[3] = 255;
        break;
      case Format::Bc7:
        DecodeBc7(block, pixels);
        break;
      }
      for (std::size_t i = 0; i < 16; ++i)
        if (x + i % 4 < width && y + i / 4 < height)
          std::ranges::copy(pixels[i], out.begin() + static_cast<std::ptrdiff_t>(
                                                         ((y + i / 4) * width + x + i % 4) * 4));
    }
  return out;
}
} // namespace tandem::blocks
