#pragma once

// A guest's V's record: what it earned in the host's world (tier 1,
// docs/architecture/quest-carryover.md), carried over the load of its own
// save on the trip home (docs/architecture/progression.md, "The trip
// home"). Rules only: the scripts read the V and give it its gains the
// game's own way; this keeps the record, its file and what to give.

#include <cstdint>
#include <map>
#include <optional>
#include <set>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace tandem::vrecord {
// An item by its own id: its record (TweakDBID, 64 bits) and seed.
using ItemKey = std::pair<std::uint64_t, std::uint32_t>;

// The V's tier 1 at one moment.
struct Snapshot {
  std::map<std::string, std::int32_t> xp;         // proficiency → total XP
  std::int64_t money{};                           // eurodollars (Items.money)
  std::map<ItemKey, std::int32_t> items;          // the backpack (money aside) → quantity
  std::map<std::string, std::int32_t> perks;      // perk → level bought
  std::map<std::string, std::int32_t> attributes; // attribute → points
  std::set<std::uint64_t> recipes;                // known recipes (TweakDBID)
  std::map<std::string, ItemKey> loadout;         // equipment slot → item
  friend bool operator==(const Snapshot &, const Snapshot &) = default;
};

// What to give a V that is the baseline again.
struct Gains {
  std::map<std::string, std::int32_t> xp;         // > 0 only
  std::int64_t money{};                           // may be negative (spent)
  std::map<ItemKey, std::int32_t> items;          // + given, - taken
  std::map<std::string, std::int32_t> perks;      // the level to reach
  std::map<std::string, std::int32_t> attributes; // the points to reach
  std::set<std::uint64_t> recipes;
  std::map<std::string, ItemKey> loadout; // the slots whose item changed
  bool Empty() const;
  friend bool operator==(const Gains &, const Gains &) = default;
};

Gains Diff(const Snapshot &baseline, const Snapshot &now);

// The loaded V is the record's baseline: the same XP, money, perks,
// attributes and items. A V that differs is another save, or the same one
// played on: the record waits (`v record held`).
bool Matches(const Snapshot &loaded, const Snapshot &baseline);

// The record as written beside tandem.ini: the session it came from, its
// baseline, the V now, the ledger's lines noted in the session (the
// story system's own text, given back as they were), and whether it was
// applied (and saved) already.
struct Record {
  std::uint64_t session{}; // a number for this session (host clock at the join)
  Snapshot baseline, now;
  std::vector<std::string> ledger;
  bool applied{};
  friend bool operator==(const Record &, const Record &) = default;
};

// A line-based text, one value a line ("xp Level 1234"), a version first.
std::string Write(const Record &record);
std::optional<Record> Read(std::string_view text);
} // namespace tandem::vrecord
