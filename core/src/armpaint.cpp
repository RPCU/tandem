#include "tandem/armpaint.hpp"

#include <algorithm>
#include <array>
#include <cmath>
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

Sizes SizesOf(const Painted &painted) {
  Sizes sizes;
  sizes.levels.push_back({painted.width, painted.height, 0});
  sizes.rgba = painted.rgba;
  const auto curve = CurveOf(true);
  const auto &toGamma = Darkroom();
  for (auto from = sizes.levels.back(); from.width > 1 || from.height > 1;
       from = sizes.levels.back()) {
    const Sizes::Level to{std::max<std::size_t>(1, from.width / 2),
                          std::max<std::size_t>(1, from.height / 2), sizes.rgba.size()};
    sizes.rgba.resize(to.offset + 4 * to.width * to.height);
    const auto *source = sizes.rgba.data() + from.offset;
    auto *pixel = sizes.rgba.data() + to.offset;
    // What of the larger one each pixel covers: two each way, three at an odd
    // side's end.
    const auto span = [](std::size_t i, std::size_t small, std::size_t large) {
      return std::pair{i * large / small, (i + 1) * large / small};
    };
    for (std::size_t y = 0; y < to.height; ++y)
      for (std::size_t x = 0; x < to.width; ++x, pixel += 4) {
        const auto [top, bottom] = span(y, to.height, from.height);
        const auto [left, right] = span(x, to.width, from.width);
        std::array<float, 3> light{};
        float alpha = 0.f;
        for (auto j = top; j < bottom; ++j)
          for (auto i = left; i < right; ++i) {
            const auto *one = source + 4 * (j * from.width + i);
            for (std::size_t c = 0; c < 3; ++c)
              light[c] += curve[one[c]];
            alpha += one[3];
          }
        const auto count = static_cast<float>((bottom - top) * (right - left));
        for (std::size_t c = 0; c < 3; ++c)
          pixel[c] = toGamma[static_cast<std::size_t>(
              std::clamp(light[c] / count, 0.f, 1.f) * static_cast<float>(kSteps) + 0.5f)];
        pixel[3] = static_cast<std::uint8_t>(std::lround(alpha / count));
      }
    sizes.levels.push_back(to);
  }
  return sizes;
}
} // namespace tandem::armpaint
