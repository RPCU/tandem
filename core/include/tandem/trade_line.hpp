#pragma once

// What a V's record says of a trade it agreed to (vrecord::Record,
// trade::Keeper, docs/architecture/trade.md, "A party gone").

#include <cstdint>
#include <vector>

namespace tandem::trade {
// `mine`, `theirs`: what each side held as we agreed (SideHash), so that a
// line never stands for another trade of the same number.
struct Line {
  bool applied{};     // else held: agreed to, no commit applied yet
  std::uint32_t id{}; // proto::TradeId
  std::uint64_t mine{}, theirs{};
  friend bool operator==(const Line &, const Line &) = default;
};
using Lines = std::vector<Line>;
inline constexpr std::size_t kLinesKept = 8; // the newest
} // namespace tandem::trade
