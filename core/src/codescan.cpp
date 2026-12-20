#include "tandem/codescan.hpp"

namespace tandem::codescan {
namespace {
struct Token {
  bool any{};
  std::uint8_t byte{};
};

int Nibble(char c) {
  if (c >= '0' && c <= '9')
    return c - '0';
  if (c >= 'a' && c <= 'f')
    return c - 'a' + 10;
  if (c >= 'A' && c <= 'F')
    return c - 'A' + 10;
  return -1;
}

// The pattern's bytes; empty when it is not Valid.
std::vector<Token> Parse(std::string_view pattern) {
  std::vector<Token> out;
  std::size_t runs = 0, run = 0;
  bool inRun = false;
  for (std::size_t i = 0; i < pattern.size();) {
    if (pattern[i] == ' ') {
      ++i;
      continue;
    }
    if (i + 1 >= pattern.size())
      return {};
    if (pattern[i] == '?' && pattern[i + 1] == '?') {
      if (!inRun) {
        ++runs;
        run = 0;
      }
      inRun = true;
      if (++run > 4)
        return {};
      out.push_back({.any = true});
    } else {
      const int high = Nibble(pattern[i]), low = Nibble(pattern[i + 1]);
      if (high < 0 || low < 0)
        return {};
      inRun = false;
      out.push_back({.byte = static_cast<std::uint8_t>(high << 4 | low)});
    }
    i += 2;
  }
  if (runs > 1)
    return {};
  return out;
}
} // namespace

bool Valid(std::string_view pattern) { return !Parse(pattern).empty(); }

std::vector<Match> FindAll(std::span<const std::uint8_t> code, std::string_view pattern) {
  const auto tokens = Parse(pattern);
  std::vector<Match> out;
  if (tokens.empty() || tokens.size() > code.size())
    return out;
  for (std::size_t at = 0; at + tokens.size() <= code.size(); ++at) {
    std::uint32_t value = 0;
    unsigned shift = 0;
    bool same = true;
    for (std::size_t i = 0; i < tokens.size() && same; ++i) {
      if (tokens[i].any) {
        value |= static_cast<std::uint32_t>(code[at + i]) << shift;
        shift += 8;
      } else {
        same = code[at + i] == tokens[i].byte;
      }
    }
    if (same)
      out.push_back({at, value});
  }
  return out;
}

std::optional<std::uint32_t> Derive(std::span<const std::uint8_t> code, std::string_view pattern) {
  const auto found = FindAll(code, pattern);
  if (found.empty())
    return std::nullopt;
  for (const auto &match : found)
    if (match.value != found.front().value)
      return std::nullopt;
  return found.front().value;
}
} // namespace tandem::codescan
