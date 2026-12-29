#pragma once

// How many lines of one kind the log takes (docs/architecture/netcode.md,
// "Log levels"): most lines say something another game did, so a game that
// says it without end filled the disk, ten thousand lines a second. A kind is
// a line's format, or a script's line by its first words (KindOfText). Plain
// values and a clock handed in: plugin/src/log.cpp keeps one, under its lock.

#include <cstddef>
#include <cstdint>
#include <string_view>
#include <unordered_map>

namespace tandem {
class LogBudget {
public:
  // Far above what a session says of one thing at once (a street handed over:
  // 96 vehicles, two lines each; the test lists, some 300 lines).
  static constexpr std::uint32_t kLines = 1000;
  static constexpr std::uint64_t kWindowUs = 10'000'000;
  // Kinds counted apart; the ones past them share one.
  static constexpr std::size_t kKinds = 1024;

  struct Answer {
    bool write{};
    std::uint32_t left{}; // of that kind, not written in its window just over
  };
  Answer Take(std::uint64_t kind, std::uint64_t nowUs);

private:
  struct Window {
    std::uint64_t sinceUs{};
    std::uint32_t lines{};
  };
  std::unordered_map<std::uint64_t, Window> m_kinds;
};

std::uint64_t KindOfFormat(std::string_view format);
// The first 32 characters of a line that are no digit: "player 2: on foot"
// and "player 13: on foot" are one kind, however long the number.
std::uint64_t KindOfText(std::string_view line);
} // namespace tandem
