#include "tandem/log_budget.hpp"

#include <algorithm>

namespace tandem {
namespace {
constexpr std::uint64_t kSeed = 14695981039346656037ull, kPrime = 1099511628211ull;
constexpr std::uint64_t Mix(std::uint64_t hash, char c) {
  return (hash ^ static_cast<std::uint8_t>(c)) * kPrime;
}
} // namespace

LogBudget::Answer LogBudget::Take(std::uint64_t kind, std::uint64_t nowUs) {
  if (kind == 0 || (!m_kinds.contains(kind) && m_kinds.size() >= kKinds))
    kind = 0;
  auto &window = m_kinds[kind];
  Answer answer;
  if (window.lines == 0 || nowUs < window.sinceUs || nowUs - window.sinceUs >= kWindowUs) {
    answer.left = window.lines - std::min(window.lines, kLines);
    window = {nowUs, 0};
  }
  // (Never round to 0: the next line would begin a window of its own.)
  window.lines += window.lines < ~std::uint32_t{0};
  answer.write = window.lines <= kLines;
  return answer;
}

std::uint64_t KindOfFormat(std::string_view format) {
  auto hash = kSeed;
  for (const char c : format)
    hash = Mix(hash, c);
  return hash;
}

std::uint64_t KindOfText(std::string_view line) {
  auto hash = kSeed;
  int words = 0;
  for (const char c : line) {
    if (c >= '0' && c <= '9')
      continue;
    hash = Mix(hash, c);
    if (++words == 32)
      break;
  }
  return hash;
}
} // namespace tandem
