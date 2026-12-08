#include "tandem/vrecord.hpp"

#include <algorithm>
#include <charconv>
#include <cmath>
#include <format>

namespace tandem::vrecord {
namespace {
constexpr std::string_view kVersion = "tandem-vrecord 3";
// Written for patch 2.50: its stat numbers are 2.50's (StatFrom250).
constexpr std::string_view kVersion2 = "tandem-vrecord 2";
// Before the items' own state (its lines are a subset): read the same way.
constexpr std::string_view kVersion1 = "tandem-vrecord 1";

// Two floats read the same (a stat's value read back after it was set).
bool Near(float a, float b) { return std::fabs(a - b) <= 1e-3f * std::max(1.0f, std::fabs(b)); }

template <class T> bool Number(std::string_view text, T &out, int base = 10) {
  const auto [end, error] = std::from_chars(text.data(), text.data() + text.size(), out, base);
  return error == std::errc{} && end == text.data() + text.size();
}

// The first word of `line`, and the rest after one space.
std::string_view Word(std::string_view &line) {
  const auto space = line.find(' ');
  const auto word = line.substr(0, space);
  line = space == std::string_view::npos ? std::string_view{} : line.substr(space + 1);
  return word;
}

void WriteSnapshot(std::string &out, std::string_view who, const Snapshot &s) {
  for (const auto &[name, xp] : s.xp)
    out += std::format("{} xp {} {}\n", who, name, xp);
  out += std::format("{} money {}\n", who, s.money);
  for (const auto &[key, n] : s.items)
    out += std::format("{} item {:x} {:x} {}\n", who, key.first, key.second, n);
  for (const auto &[name, level] : s.perks)
    out += std::format("{} perk {} {}\n", who, name, level);
  for (const auto &[name, points] : s.attributes)
    out += std::format("{} attribute {} {}\n", who, name, points);
  for (const auto &[type, unspent] : s.points)
    out += std::format("{} point {} {}\n", who, type, unspent);
  for (const auto recipe : s.recipes)
    out += std::format("{} recipe {:x}\n", who, recipe);
  for (const auto &[slot, key] : s.loadout)
    out += std::format("{} slot {} {:x} {:x}\n", who, slot, key.first, key.second);
  // A float as its shortest text that reads back to the same value.
  for (const auto &[key, data] : s.data) {
    out += std::format("{} data {:x} {:x}\n", who, key.first, key.second);
    for (const auto &[stat, value] : data.stats)
      out += std::format("{} stat {:x} {:x} {} {}\n", who, key.first, key.second, stat, value);
    for (const auto &[slot, part] : data.parts)
      out += std::format("{} part {:x} {:x} {:x} {:x} {:x}\n", who, key.first, key.second, slot,
                         part.first, part.second);
  }
}

bool Key(std::string_view &rest, ItemKey &key) {
  return Number(Word(rest), key.first, 16) && Number(Word(rest), key.second, 16);
}

bool ReadSnapshot(std::string_view what, std::string_view rest, Snapshot &s, bool from250) {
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
} // namespace

bool Gains::Empty() const {
  return xp.empty() && money == 0 && items.empty() && perks.empty() && attributes.empty() &&
         recipes.empty() && loadout.empty();
}

Gains Diff(const Snapshot &baseline, const Snapshot &now) {
  Gains gains;
  for (const auto &[name, xp] : now.xp) {
    const auto it = baseline.xp.find(name);
    const auto was = it == baseline.xp.end() ? 0 : it->second;
    if (xp > was)
      gains.xp[name] = xp - was;
  }
  gains.money = now.money - baseline.money;
  for (const auto &[key, n] : now.items) {
    const auto it = baseline.items.find(key);
    const auto was = it == baseline.items.end() ? 0 : it->second;
    if (n != was)
      gains.items[key] = n - was;
  }
  for (const auto &[key, was] : baseline.items)
    if (!now.items.contains(key))
      gains.items[key] = -was;
  for (const auto &[name, level] : now.perks) {
    const auto it = baseline.perks.find(name);
    if (level > (it == baseline.perks.end() ? 0 : it->second))
      gains.perks[name] = level;
  }
  for (const auto &[name, points] : now.attributes) {
    const auto it = baseline.attributes.find(name);
    if (points > (it == baseline.attributes.end() ? 0 : it->second))
      gains.attributes[name] = points;
  }
  for (const auto recipe : now.recipes)
    if (!baseline.recipes.contains(recipe))
      gains.recipes.insert(recipe);
  for (const auto &[slot, key] : now.loadout) {
    const auto it = baseline.loadout.find(slot);
    if (it == baseline.loadout.end() || it->second != key)
      gains.loadout[slot] = key;
  }
  return gains;
}

bool Matches(const Snapshot &loaded, const Snapshot &baseline) {
  return loaded.xp == baseline.xp && loaded.money == baseline.money &&
         loaded.perks == baseline.perks && loaded.attributes == baseline.attributes &&
         loaded.items == baseline.items;
}

std::string Mismatch(const Snapshot &loaded, const Snapshot &baseline) {
  constexpr std::size_t kShown = 4;
  std::vector<std::string> said;
  std::size_t count = 0;
  const auto note = [&](std::string text) {
    if (said.size() < kShown)
      said.push_back(std::move(text));
    ++count;
  };
  const auto values = [&](std::string_view what, const std::map<std::string, std::int32_t> &have,
                          const std::map<std::string, std::int32_t> &want) {
    std::set<std::string> names;
    for (const auto &[name, n] : have)
      names.insert(name);
    for (const auto &[name, n] : want)
      names.insert(name);
    for (const auto &name : names) {
      const auto a = have.find(name);
      const auto b = want.find(name);
      const auto ours = a == have.end() ? 0 : a->second;
      const auto theirs = b == want.end() ? 0 : b->second;
      if (a == have.end() || b == want.end() || ours != theirs)
        note(std::format("{} {} {} (the record's {})", what, name, ours, theirs));
    }
  };
  values("xp", loaded.xp, baseline.xp);
  if (loaded.money != baseline.money)
    note(std::format("money {} (the record's {})", loaded.money, baseline.money));
  std::set<ItemKey> keys;
  for (const auto &[key, n] : loaded.items)
    keys.insert(key);
  for (const auto &[key, n] : baseline.items)
    keys.insert(key);
  for (const auto &key : keys) {
    const auto a = loaded.items.find(key);
    const auto b = baseline.items.find(key);
    const auto ours = a == loaded.items.end() ? 0 : a->second;
    const auto theirs = b == baseline.items.end() ? 0 : b->second;
    if (a == loaded.items.end() || b == baseline.items.end() || ours != theirs)
      note(std::format("item {:x}:{} {} (the record's {})", key.first, key.second, ours, theirs));
  }
  values("perk", loaded.perks, baseline.perks);
  values("attribute", loaded.attributes, baseline.attributes);
  std::string out;
  for (const auto &text : said)
    out += (out.empty() ? "" : "; ") + text;
  if (count > said.size())
    out += std::format("; {} more", count - said.size());
  return out;
}

bool Fix::Empty() const { return Size() == 0; }

std::size_t Fix::Size() const {
  return xp.size() + (money != 0 ? 1 : 0) + perks.size() + attributes.size() + points.size() +
         items.size() + parts.size() + stats.size() + recipes.size() + loadout.size();
}

Fix Restore(const Snapshot &target, const Snapshot &actual) {
  Fix fix;
  // The development: what the target has more of (never less).
  const auto more = [](const std::map<std::string, std::int32_t> &want,
                       const std::map<std::string, std::int32_t> &have, bool delta) {
    std::map<std::string, std::int32_t> out;
    for (const auto &[name, n] : want) {
      const auto it = have.find(name);
      const auto had = it == have.end() ? 0 : it->second;
      if (n > had)
        out[name] = delta ? n - had : n;
    }
    return out;
  };
  fix.xp = more(target.xp, actual.xp, true);
  fix.perks = more(target.perks, actual.perks, false);
  fix.attributes = more(target.attributes, actual.attributes, false);
  // Points: the target's unspent, plus what the purchases still to make
  // cost (a perk level a "Primary" point, an attribute point an
  // "Attribute" one): a level-up's points at home pay for them already
  // (nothing added), points the session got elsewhere (a reward) do not.
  auto wanted = target.points;
  for (const auto &[perk, level] : fix.perks) {
    const auto it = actual.perks.find(perk);
    wanted["Primary"] += level - (it == actual.perks.end() ? 0 : it->second);
  }
  for (const auto &[attribute, points] : fix.attributes) {
    const auto it = actual.attributes.find(attribute);
    wanted["Attribute"] += points - (it == actual.attributes.end() ? 0 : it->second);
  }
  fix.points = more(wanted, actual.points, true);
  fix.money = target.money - actual.money;
  const auto held = [](const Snapshot &s, const ItemKey &key) {
    const auto it = s.items.find(key);
    return it == s.items.end() ? 0 : it->second;
  };
  // Parts and stats, on the items the V holds now that the target has (a new
  // item's come once it is given and read back).
  std::map<ItemKey, std::int32_t> installs;
  for (const auto &[key, want] : target.data) {
    const auto have = actual.data.find(key);
    if (held(target, key) <= 0 || held(actual, key) <= 0 || have == actual.data.end())
      continue;
    std::set<std::uint64_t> slots;
    for (const auto &[slot, part] : want.parts)
      slots.insert(slot);
    for (const auto &[slot, part] : have->second.parts)
      slots.insert(slot);
    for (const auto slot : slots) {
      const auto w = want.parts.find(slot);
      const auto h = have->second.parts.find(slot);
      const ItemKey wanted = w == want.parts.end() ? ItemKey{} : w->second;
      const ItemKey had = h == have->second.parts.end() ? ItemKey{} : h->second;
      if (wanted == had)
        continue;
      fix.parts.push_back({.item = key, .slot = slot, .part = wanted});
      if (wanted != ItemKey{})
        ++installs[wanted];
    }
    for (const auto &[stat, value] : want.stats) {
      const auto h =
          std::ranges::find(have->second.stats, stat, &std::pair<std::int32_t, float>::first);
      if (h == have->second.stats.end() || !Near(h->second, value))
        fix.stats.push_back({.item = key, .stat = stat, .value = value});
    }
  }
  // Quantities: the target's, counting the parts the installs take.
  std::set<ItemKey> keys;
  for (const auto &[key, n] : target.items)
    keys.insert(key);
  for (const auto &[key, n] : actual.items)
    keys.insert(key);
  for (const auto &[key, n] : installs)
    keys.insert(key);
  for (const auto &key : keys) {
    const auto it = installs.find(key);
    const auto delta =
        held(target, key) - held(actual, key) + (it == installs.end() ? 0 : it->second);
    if (delta != 0)
      fix.items[key] = delta;
  }
  for (const auto recipe : target.recipes)
    if (!actual.recipes.contains(recipe))
      fix.recipes.push_back(recipe);
  // The loadout: slots emptied first (a slot's item may move to another),
  // then each slot given its item (one not held yet waits for its give).
  for (const auto &[slot, key] : actual.loadout)
    if (!target.loadout.contains(slot))
      fix.loadout.push_back({.slot = slot, .item = {}});
  for (const auto &[slot, key] : target.loadout) {
    const auto it = actual.loadout.find(slot);
    if (it == actual.loadout.end() || it->second != key)
      fix.loadout.push_back({.slot = slot, .item = key});
  }
  return fix;
}

std::string Write(const Record &record) {
  std::string out{kVersion};
  out += '\n';
  out += std::format("session {:x}\napplied {}\n", record.session, record.applied ? 1 : 0);
  WriteSnapshot(out, "base", record.baseline);
  WriteSnapshot(out, "now", record.now);
  for (const auto &line : record.ledger)
    if (line.find('\n') == std::string::npos)
      out += std::format("ledger {}\n", line);
  out += "end\n";
  return out;
}

std::int32_t StatFrom250(std::int32_t stat) {
  // 2.51 added TripleTequilaStacks at 1620: the 2.50 stats from
  // TurretFriendlyExtension (1620) on are one further (2.50 and 2.51 RTTI
  // dumps, docs/architecture/release.md "Patch 2.51").
  constexpr std::int32_t kInserted = 1620;
  return stat >= kInserted ? stat + 1 : stat;
}

std::optional<Record> Read(std::string_view text) {
  Record record;
  bool first = true, ended = false, from250 = false;
  while (!text.empty()) {
    const auto newline = text.find('\n');
    auto line = text.substr(0, newline);
    text = newline == std::string_view::npos ? std::string_view{} : text.substr(newline + 1);
    if (!line.empty() && line.back() == '\r')
      line.remove_suffix(1);
    if (first) {
      if (line != kVersion && line != kVersion2 && line != kVersion1)
        return std::nullopt;
      from250 = line != kVersion;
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
    } else if (key == "ledger") {
      record.ledger.emplace_back(line);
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

namespace {
constexpr std::string_view kFileOld = "vrecord.txt";
constexpr std::string_view kFilePrefix = "vrecord-";
constexpr std::string_view kFileSuffix = ".txt";

std::uint64_t StampAt(const Shelved &shelved) { return StampOf(shelved.file).value_or(0); }

// The newest record waiting, or none.
const Shelved *Newest(const std::vector<Shelved> &shelf) {
  const Shelved *newest = nullptr;
  for (const auto &shelved : shelf)
    if (!shelved.record.applied && (!newest || StampAt(shelved) > StampAt(*newest)))
      newest = &shelved;
  return newest;
}
} // namespace

std::optional<std::uint64_t> StampOf(std::string_view file) {
  if (file == kFileOld)
    return 0;
  if (!file.starts_with(kFilePrefix) || !file.ends_with(kFileSuffix))
    return std::nullopt;
  file.remove_prefix(kFilePrefix.size());
  file.remove_suffix(kFileSuffix.size());
  std::uint64_t stamp{};
  if (file.empty() || !std::ranges::all_of(file, [](char c) { return c >= '0' && c <= '9'; }) ||
      !Number(file, stamp))
    return std::nullopt;
  return stamp;
}

std::string FileFor(std::uint64_t stamp, const std::vector<std::string> &taken) {
  for (;; ++stamp) {
    auto file = std::format("{}{}{}", kFilePrefix, stamp, kFileSuffix);
    if (std::ranges::find(taken, file) == taken.end())
      return file;
  }
}

std::optional<std::size_t> Pick(const std::vector<Shelved> &shelf, const Snapshot &loaded) {
  std::optional<std::size_t> pick;
  for (std::size_t i = 0; i < shelf.size(); ++i) {
    if (shelf[i].record.applied || !Matches(loaded, shelf[i].record.baseline))
      continue;
    if (!pick || StampAt(shelf[i]) > StampAt(shelf[*pick]))
      pick = i;
  }
  return pick;
}

std::size_t Waiting(const std::vector<Shelved> &shelf, std::string_view except) {
  return static_cast<std::size_t>(std::ranges::count_if(shelf, [&](const Shelved &shelved) {
    return !shelved.record.applied && (except.empty() || shelved.file != except);
  }));
}

std::string Held(const std::vector<Shelved> &shelf, const Snapshot &loaded) {
  const auto *newest = Newest(shelf);
  if (!newest)
    return {};
  auto why = Mismatch(loaded, newest->record.baseline);
  const auto count = Waiting(shelf);
  return count == 1 ? why : std::format("{} records wait; the newest: {}", count, why);
}

void Put(std::vector<Shelved> &shelf, std::string_view file, const Record &record) {
  const auto at =
      std::ranges::find_if(shelf, [&](const Shelved &shelved) { return shelved.file == file; });
  if (record.applied) {
    if (at != shelf.end())
      shelf.erase(at);
    return;
  }
  if (at != shelf.end())
    at->record = record;
  else
    shelf.push_back({std::string(file), record});
}
} // namespace tandem::vrecord
