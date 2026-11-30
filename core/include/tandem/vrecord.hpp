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

// A unique item's own state (a weapon, a garment, a cyberware): the stats
// the game keeps on it as saved modifiers (gamedataStatType numbers: its
// loot rolls, tier, upgrades, level), in the order they are set back
// (inputs before what is derived from them), and its parts (mods, scopes,
// shards) by attachment slot (TweakDBID) → the part's own key.
struct ItemData {
  std::vector<std::pair<std::int32_t, float>> stats;
  std::map<std::uint64_t, ItemKey> parts;
  friend bool operator==(const ItemData &, const ItemData &) = default;
};

// The V's tier 1 at one moment.
struct Snapshot {
  std::map<std::string, std::int32_t> xp;         // proficiency → total XP
  std::int64_t money{};                           // eurodollars (Items.money)
  std::map<ItemKey, std::int32_t> items;          // the backpack (money aside) → quantity
  std::map<ItemKey, ItemData> data;               // the unique items' own state
  std::map<std::string, std::int32_t> perks;      // perk → level bought
  std::map<std::string, std::int32_t> attributes; // attribute → points
  std::map<std::string, std::int32_t> points;     // development point type → unspent
  std::set<std::uint64_t> recipes;                // crafting specs known (TweakDBID)
  std::map<std::string, ItemKey> loadout;         // equipment slot ("AREA INDEX") → item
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

// What is left to make the V as it stands (`actual`, read on the trip home)
// the record's V (`target`, its V at the end of the session): its XP,
// money, perks, attributes and unspent points, its items' quantities and
// own state, the loadout and the crafting specs, each the game's own way
// (the development system's requests, the transaction system, the item
// modification system, the stats system's saved modifiers, the equipment
// and crafting systems). Asked again each round until empty: a step made
// this round (XP given, an item given, a part installed) is read back on
// the next, and what depends on it (a level-up's points, a new item's own
// state, its slot) comes then. Never taken back: XP, perks, attributes,
// points (the game's own respec, at home).
struct Fix {
  std::map<std::string, std::int32_t> xp;         // proficiency → XP to add
  std::int64_t money{};                           // + given, - taken
  std::map<std::string, std::int32_t> perks;      // perk → the level to reach
  std::map<std::string, std::int32_t> attributes; // attribute → the points to reach
  std::map<std::string, std::int32_t> points;     // point type → unspent to add
  // Given (+) or taken (-), so that each quantity is the target's once the
  // installs below have taken their parts from the backpack.
  std::map<ItemKey, std::int32_t> items;
  struct Part {
    ItemKey item;
    std::uint64_t slot{};
    ItemKey part; // {0, 0}: the slot emptied
    friend bool operator==(const Part &, const Part &) = default;
  };
  std::vector<Part> parts; // on items the V holds now
  struct Stat {
    ItemKey item;
    std::int32_t stat{};
    float value{}; // what it must read
    friend bool operator==(const Stat &, const Stat &) = default;
  };
  std::vector<Stat> stats;            // on items the V holds now, in the target's order
  std::vector<std::uint64_t> recipes; // to learn
  struct Slot {
    std::string slot;
    ItemKey item; // {0, 0}: emptied
    friend bool operator==(const Slot &, const Slot &) = default;
  };
  std::vector<Slot> loadout; // the slots emptied first, then those given an item
  bool Empty() const;
  std::size_t Size() const;
};
Fix Restore(const Snapshot &target, const Snapshot &actual);

// The loaded V is the record's baseline: the same XP, money, perks,
// attributes and items. A V that differs is another save, or the same one
// played on: the record waits (`v record held`).
bool Matches(const Snapshot &loaded, const Snapshot &baseline);

// What keeps the loaded V from the record's baseline, for the log of a
// held record: up to four of its differences, each "xp Level 1234 (the
// record's 1200)", "money …", "item RECORD:SEED …", "perk …", "attribute
// …", then how many more; empty when they match.
std::string Mismatch(const Snapshot &loaded, const Snapshot &baseline);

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

// A line-based text, one value a line ("xp Level 1234"), a version first
// (version 1, before the items' own state, is read too).
std::string Write(const Record &record);
std::optional<Record> Read(std::string_view text);
} // namespace tandem::vrecord
