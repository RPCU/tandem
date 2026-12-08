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
// (version 1, before the items' own state, is read too; versions 1 and 2
// were written for patch 2.50, their stat numbers moved by StatFrom250).
std::string Write(const Record &record);
std::optional<Record> Read(std::string_view text);
// A gamedataStatType number of patch 2.50 as patch 2.51 numbers it.
std::int32_t StatFrom250(std::int32_t stat);

// ---- The records on disk (progression.md, "The records waiting") ----
// Each session's record is a file of its own beside tandem.ini,
// "vrecord-<stamp>.txt" (the stamp: the session's start, wall-clock
// milliseconds; an older build's "vrecord.txt" reads as stamp 0). A record
// not applied waits for its V: a new session's record never takes its file,
// and each loaded V takes only the record taken from it.
struct Shelved {
  std::string file; // its name beside tandem.ini
  Record record;
  friend bool operator==(const Shelved &, const Shelved &) = default;
};

// A record's file name: its stamp; any other name is not a record's.
std::optional<std::uint64_t> StampOf(std::string_view file);

// The file of a new session's record begun at `stamp`: "vrecord-<stamp>.txt",
// the stamp moved on past every name in `taken` (the files there now).
std::string FileFor(std::uint64_t stamp, const std::vector<std::string> &taken);

// The record the loaded V takes: of those waiting (not applied) whose
// baseline it is (Matches), the newest by its file's stamp; none: no record
// is this V's (each waits on).
std::optional<std::size_t> Pick(const std::vector<Shelved> &shelf, const Snapshot &loaded);

// How many records wait (not applied), the one in `except` aside (the
// session's own, being written).
std::size_t Waiting(const std::vector<Shelved> &shelf, std::string_view except = {});

// Why the loaded V takes none of the records waiting, for the log of a held
// record: the newest's Mismatch, after their count when there are several
// ("2 records wait; the newest: xp Level …"); empty when none waits.
std::string Held(const std::vector<Shelved> &shelf, const Snapshot &loaded);

// The shelf once `record` is written to `file`: a record waiting there is
// replaced, an applied one leaves the shelf (given: its file is done with).
void Put(std::vector<Shelved> &shelf, std::string_view file, const Record &record);
} // namespace tandem::vrecord
