#pragma once

// 0.4.0's own reader of a V's record, its lines as released (tag 0.4.0,
// core/src/vrecord.cpp and vrecord.hpp: the types it fills and what Read
// calls, nothing changed but `inline`). A player who goes back to 0.4.0
// reads a newer build's file with this: tests/vrecord_test.cpp holds what
// it makes of one. Never edited to follow today's.

#include <charconv>
#include <cstdint>
#include <map>
#include <optional>
#include <set>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace v040 {
using ItemKey = std::pair<std::uint64_t, std::uint32_t>;
inline constexpr std::string_view kGame = "2.51";
struct ItemData {
  std::vector<std::pair<std::int32_t, float>> stats;
  std::map<std::uint64_t, ItemKey> parts;
  friend bool operator==(const ItemData &, const ItemData &) = default;
};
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
  std::set<std::uint64_t> vehicles;               // the garage's unlocked vehicles (TweakDBID)
  // The V's own stats the game raises for good by a saved modifier (a
  // gamedataStatType number → what it reads: cyberware capacity, which its
  // shards add to).
  std::map<std::int32_t, float> boosts;
  friend bool operator==(const Snapshot &, const Snapshot &) = default;
};
struct LockerKept {
  std::uint64_t locker{}; // the locker's entity id (a placed device: the same in every load)
  std::uint64_t record{};
  std::uint32_t seed{};
  std::int32_t count{};
  friend bool operator==(const LockerKept &, const LockerKept &) = default;
};
struct Record {
  // Its session's stamp (version 4: the wall-clock number its file is named
  // by, the one the join's save carries, `Stamps::owed`; before: a number
  // of the host clock, never a save's).
  std::uint64_t session{};
  Snapshot baseline, now;
  std::vector<std::string> ledger;
  std::vector<LockerKept> lockers;
  bool applied{};
  // `session` is a stamp a save may carry (version 4 on).
  bool stamped{true};
  // The game patch its numbers are (stats, perks, proficiencies are the
  // game's enum numbers): this build's, as written or once read (a record
  // of 2.50 is moved to 2.51's numbers by Read); any other is not ours to
  // give (Judge: held).
  std::string game{kGame};
  friend bool operator==(const Record &, const Record &) = default;
};

inline constexpr std::string_view kVersion = "tandem-vrecord 4";
// Written for patch 2.51, before the save stamps (its session is no stamp).
inline constexpr std::string_view kVersion3 = "tandem-vrecord 3";
// Written for patch 2.50: its stat numbers are 2.50's (StatFrom250).
inline constexpr std::string_view kVersion2 = "tandem-vrecord 2";
// Before the items' own state (its lines are a subset): read the same way.
inline constexpr std::string_view kVersion1 = "tandem-vrecord 1";

template <class T> bool Number(std::string_view text, T &out, int base = 10) {
  const auto [end, error] = std::from_chars(text.data(), text.data() + text.size(), out, base);
  return error == std::errc{} && end == text.data() + text.size();
}

// The first word of `line`, and the rest after one space.
inline std::string_view Word(std::string_view &line) {
  const auto space = line.find(' ');
  const auto word = line.substr(0, space);
  line = space == std::string_view::npos ? std::string_view{} : line.substr(space + 1);
  return word;
}

inline std::int32_t StatFrom250(std::int32_t stat) {
  // 2.51 added TripleTequilaStacks at 1620: the 2.50 stats from
  // TurretFriendlyExtension (1620) on are one further (2.50 and 2.51 RTTI
  // dumps, docs/architecture/release.md "Patch 2.51").
  constexpr std::int32_t kInserted = 1620;
  return stat >= kInserted ? stat + 1 : stat;
}

inline bool Key(std::string_view &rest, ItemKey &key) {
  return Number(Word(rest), key.first, 16) && Number(Word(rest), key.second, 16);
}

inline bool ReadSnapshot(std::string_view what, std::string_view rest, Snapshot &s, bool from250) {
  if (what == "xp" || what == "perk" || what == "attribute" || what == "point") {
    const auto name = Word(rest);
    std::int32_t n{};
    if (name.empty() || !Number(rest, n))
      return false;
    (what == "xp"      ? s.xp
     : what == "perk"  ? s.perks
     : what == "point" ? s.points
                       : s.attributes)[std::string(name)] = n;
    return true;
  }
  if (what == "money")
    return Number(rest, s.money);
  if (what == "item") {
    std::uint64_t record{};
    std::uint32_t seed{};
    std::int32_t n{};
    if (!Number(Word(rest), record, 16) || !Number(Word(rest), seed, 16) || !Number(rest, n))
      return false;
    s.items[{record, seed}] = n;
    return true;
  }
  if (what == "recipe") {
    std::uint64_t recipe{};
    if (!Number(rest, recipe, 16))
      return false;
    s.recipes.insert(recipe);
    return true;
  }
  if (what == "vehicle") {
    std::uint64_t vehicle{};
    if (!Number(rest, vehicle, 16))
      return false;
    s.vehicles.insert(vehicle);
    return true;
  }
  if (what == "boost") {
    std::int32_t stat{};
    float value{};
    if (!Number(Word(rest), stat))
      return false;
    const auto [end, error] = std::from_chars(rest.data(), rest.data() + rest.size(), value);
    if (error != std::errc{} || end != rest.data() + rest.size())
      return false;
    s.boosts[stat] = value;
    return true;
  }
  if (what == "slot") {
    // The slot is "AREA INDEX" (two words): the record and the seed are the
    // last two words, the slot all before them.
    const auto last = rest.rfind(' ');
    const auto middle = last == std::string_view::npos ? last : rest.rfind(' ', last - 1);
    if (middle == std::string_view::npos || middle == 0)
      return false;
    const auto slot = rest.substr(0, middle);
    std::uint64_t record{};
    std::uint32_t seed{};
    if (!Number(rest.substr(middle + 1, last - middle - 1), record, 16) ||
        !Number(rest.substr(last + 1), seed, 16))
      return false;
    s.loadout[std::string(slot)] = {record, seed};
    return true;
  }
  if (what == "data") {
    ItemKey key;
    if (!Key(rest, key) || !rest.empty())
      return false;
    s.data[key];
    return true;
  }
  if (what == "stat") {
    ItemKey key;
    std::int32_t stat{};
    float value{};
    if (!Key(rest, key) || !Number(Word(rest), stat))
      return false;
    const auto [end, error] = std::from_chars(rest.data(), rest.data() + rest.size(), value);
    if (error != std::errc{} || end != rest.data() + rest.size())
      return false;
    s.data[key].stats.emplace_back(from250 ? StatFrom250(stat) : stat, value);
    return true;
  }
  if (what == "part") {
    ItemKey key, part;
    std::uint64_t slot{};
    if (!Key(rest, key) || !Number(Word(rest), slot, 16) || !Key(rest, part) || !rest.empty())
      return false;
    s.data[key].parts[slot] = part;
    return true;
  }
  return false;
}

inline std::optional<Record> Read(std::string_view text) {
  Record record;
  record.game.clear();
  bool first = true, ended = false, from250 = false;
  while (!text.empty()) {
    const auto newline = text.find('\n');
    auto line = text.substr(0, newline);
    text = newline == std::string_view::npos ? std::string_view{} : text.substr(newline + 1);
    if (!line.empty() && line.back() == '\r')
      line.remove_suffix(1);
    if (first) {
      if (line != kVersion && line != kVersion3 && line != kVersion2 && line != kVersion1)
        return std::nullopt;
      from250 = line == kVersion2 || line == kVersion1;
      record.stamped = line == kVersion;
      // Versions 1 to 3 name no game: 2.50's are moved to 2.51's numbers
      // here, 3 was written for 2.51.
      if (!record.stamped)
        record.game = "2.51";
      first = false;
      continue;
    }
    if (line.empty())
      continue;
    if (line == "end") {
      ended = true;
      break;
    }
    const auto key = Word(line);
    if (key == "session") {
      if (!Number(line, record.session, 16))
        return std::nullopt;
    } else if (key == "applied") {
      record.applied = line == "1";
    } else if (key == "game") {
      if (line.empty())
        return std::nullopt;
      record.game = line;
    } else if (key == "ledger") {
      record.ledger.emplace_back(line);
    } else if (key == "locker") {
      LockerKept kept;
      auto locker = Word(line), item = Word(line), seed = Word(line);
      if (!Number(locker, kept.locker, 16) || !Number(item, kept.record, 16) ||
          !Number(seed, kept.seed) || !Number(line, kept.count) || kept.count <= 0)
        return std::nullopt;
      record.lockers.push_back(kept);
    } else if (key == "base" || key == "now") {
      const auto what = Word(line);
      if (!ReadSnapshot(what, line, key == "base" ? record.baseline : record.now, from250))
        return std::nullopt;
    } else {
      return std::nullopt;
    }
  }
  // A record cut short (a crash while writing) is no record.
  if (first || !ended)
    return std::nullopt;
  return record;
}
} // namespace v040
