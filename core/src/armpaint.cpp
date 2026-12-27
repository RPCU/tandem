#include "tandem/armpaint.hpp"

#include <algorithm>
#include <array>
#include <cmath>
#include <string_view>
#include <utility>

namespace tandem::armpaint {
namespace {
float ToLinear(float value) {
  return value <= 0.04045f ? value / 12.92f : std::pow((value + 0.055f) / 1.055f, 2.4f);
}
float ToGamma(float value) {
  return value <= 0.0031308f ? value * 12.92f : 1.055f * std::pow(value, 1.f / 2.4f) - 0.055f;
}

using Curve = std::array<float, 256>;
Curve CurveOf(bool gamma) {
  Curve curve{};
  for (std::size_t i = 0; i < curve.size(); ++i) {
    const auto value = static_cast<float>(i) / 255.f;
    curve[i] = gamma ? ToLinear(value) : value;
  }
  return curve;
}

// 4096 steps of light to 8 bits of sRGB: no power a pixel.
constexpr std::size_t kSteps = 4096;
const std::array<std::uint8_t, kSteps + 1> &Darkroom() {
  static const auto s_steps = [] {
    std::array<std::uint8_t, kSteps + 1> steps{};
    for (std::size_t i = 0; i <= kSteps; ++i)
      steps[i] = static_cast<std::uint8_t>(
          std::lround(255.f * ToGamma(static_cast<float>(i) / static_cast<float>(kSteps))));
    return steps;
  }();
  return s_steps;
}

std::array<float, 3> Light(std::uint32_t rgb) {
  return {static_cast<float>(rgb >> 16 & 255) / 255.f, static_cast<float>(rgb >> 8 & 255) / 255.f,
          static_cast<float>(rgb & 255) / 255.f};
}

void Big(std::vector<std::uint8_t> &out, std::uint32_t value) {
  for (int shift = 24; shift >= 0; shift -= 8)
    out.push_back(static_cast<std::uint8_t>(value >> shift));
}

std::uint32_t Crc(std::span<const std::uint8_t> data) {
  static const auto s_table = [] {
    std::array<std::uint32_t, 256> table{};
    for (std::uint32_t n = 0; n < 256; ++n) {
      std::uint32_t c = n;
      for (int k = 0; k < 8; ++k)
        c = c & 1 ? 0xEDB88320u ^ c >> 1 : c >> 1;
      table[n] = c;
    }
    return table;
  }();
  std::uint32_t crc = 0xFFFFFFFFu;
  for (const auto byte : data)
    crc = s_table[(crc ^ byte) & 255] ^ crc >> 8;
  return ~crc;
}

void Chunk(std::vector<std::uint8_t> &out, std::string_view type,
           std::span<const std::uint8_t> data) {
  Big(out, static_cast<std::uint32_t>(data.size()));
  const auto from = out.size();
  out.insert(out.end(), type.begin(), type.end());
  out.insert(out.end(), data.begin(), data.end());
  Big(out, Crc(std::span(out).subspan(from)));
}
} // namespace

std::size_t Level(std::size_t width, std::size_t height, std::size_t levels) {
  std::size_t level = 0;
  while (level + 1 < levels && std::max(width, height) >> level > kLongest)
    ++level;
  return level;
}

std::uint32_t Mean(std::span<const std::uint8_t> rgba) {
  std::array<std::uint64_t, 3> sum{};
  for (std::size_t i = 0; i + 3 < rgba.size(); i += 4)
    for (std::size_t c = 0; c < 3; ++c)
      sum[c] += rgba[i + c];
  const auto pixels = std::max<std::uint64_t>(1, rgba.size() / 4);
  return static_cast<std::uint32_t>(sum[0] / pixels << 16 | sum[1] / pixels << 8 | sum[2] / pixels);
}

std::optional<Painted> Paint(const Picture &base, const Picture &mask, std::uint32_t first,
                             std::uint32_t second) {
  auto plate = blocks::Decode(base.format, base.width, base.height, base.data);
  const auto where = blocks::Decode(mask.format, mask.width, mask.height, mask.data);
  if (!plate || !where)
    return std::nullopt;
  const auto baseCurve = CurveOf(base.gamma), maskCurve = CurveOf(mask.gamma);
  const auto one = Light(first), two = Light(second);
  const auto &toGamma = Darkroom();
  for (std::size_t y = 0; y < base.height; ++y)
    for (std::size_t x = 0; x < base.width; ++x) {
      const auto at =
          4 * (y * mask.height / base.height * mask.width + x * mask.width / base.width);
      const float a = maskCurve[(*where)[at]];
      const float b = std::min(maskCurve[(*where)[at + 1]], 1.f - a);
      auto *pixel = plate->data() + 4 * (y * base.width + x);
      for (std::size_t c = 0; c < 3; ++c) {
        const float light = baseCurve[pixel[c]] * (1.f - a - b + a * one[c] + b * two[c]);
        pixel[c] = toGamma[static_cast<std::size_t>(
            std::clamp(light, 0.f, 1.f) * static_cast<float>(kSteps) + 0.5f)];
      }
    }
  return Painted{base.width, base.height, std::move(*plate)};
}

std::vector<std::uint8_t> Png(const Painted &painted) {
  std::vector<std::uint8_t> out{0x89, 'P', 'N', 'G', '\r', '\n', 0x1A, '\n'};
  std::vector<std::uint8_t> head;
  Big(head, static_cast<std::uint32_t>(painted.width));
  Big(head, static_cast<std::uint32_t>(painted.height));
  head.insert(head.end(), {8, 6, 0, 0, 0}); // 8 bits, RGBA
  Chunk(out, "IHDR", head);
  // Each row after a filter byte (none), in blocks that are not compressed:
  // read back at once in memory, never kept.
  const auto row = 4 * painted.width;
  std::vector<std::uint8_t> rows;
  rows.reserve((row + 1) * painted.height);
  for (std::size_t y = 0; y < painted.height; ++y) {
    rows.push_back(0);
    const auto from = painted.rgba.begin() + static_cast<std::ptrdiff_t>(y * row);
    rows.insert(rows.end(), from, from + static_cast<std::ptrdiff_t>(row));
  }
  std::vector<std::uint8_t> packed{0x78, 0x01};
  packed.reserve(rows.size() + rows.size() / 65535 * 5 + 16);
  std::uint32_t low = 1, high = 0;
  for (std::size_t at = 0; at < rows.size();) {
    const auto size = std::min<std::size_t>(65535, rows.size() - at);
    packed.push_back(at + size == rows.size() ? 1 : 0);
    packed.push_back(static_cast<std::uint8_t>(size));
    packed.push_back(static_cast<std::uint8_t>(size >> 8));
    packed.push_back(static_cast<std::uint8_t>(~size));
    packed.push_back(static_cast<std::uint8_t>(~size >> 8));
    for (std::size_t i = at; i < at + size; ++i) {
      packed.push_back(rows[i]);
      low = (low + rows[i]) % 65521;
      high = (high + low) % 65521;
    }
    at += size;
  }
  Big(packed, high << 16 | low);
  Chunk(out, "IDAT", packed);
  Chunk(out, "IEND", {});
  return out;
}
} // namespace tandem::armpaint
