#include "tandem/vrecord.hpp"

#include <algorithm>
#include <charconv>
#include <cmath>
#include <format>
#include <iterator>

namespace tandem::vrecord {
namespace {
constexpr std::string_view kVersion = "tandem-vrecord 4";
// Written for patch 2.51, before the save stamps (its session is no stamp).
constexpr std::string_view kVersion3 = "tandem-vrecord 3";
// Written for patch 2.50: its stat numbers are 2.50's (StatFrom250).
constexpr std::string_view kVersion2 = "tandem-vrecord 2";
// Before the items' own state (its lines are a subset): read the same way.
constexpr std::string_view kVersion1 = "tandem-vrecord 1";
// The block after `end` (Write).
constexpr std::string_view kMore = "more", kMoreEnd = "more-end";
// A trade's line there.
constexpr std::string_view kHeld = "held", kApplied = "applied";

// Two floats read the same (a stat's value read back after it was set).
// (One that is not a number, or infinite, reads the same only as itself:
// |inf - inf| is no number, and a record holding such a stat asked for it
// again every round, to the last. tests/vrecord_fuzz_test.cpp.)
bool Near(float a, float b) {
  if (!std::isfinite(a) || !std::isfinite(b))
    return (std::isnan(a) && std::isnan(b)) || a == b;
  return std::fabs(a - b) <= 1e-3f * std::max(1.0f, std::fabs(b));
}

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
  for (const auto vehicle : s.vehicles)
    out += std::format("{} vehicle {:x}\n", who, vehicle);
  // A float as its shortest text that reads back to the same value.
  for (const auto &[stat, value] : s.boosts)
    out += std::format("{} boost {} {}\n", who, stat, value);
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
} // namespace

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

FoodStep EatFood(std::int32_t counter, std::int32_t steps) {
  const auto last = std::max(steps - 1, 0);
  const auto index = std::clamp(counter, 0, last);
  return {.index = index, .counter = std::min(index + 1, last)};
}

bool Fix::Empty() const { return Size() == 0; }

std::size_t Fix::Size() const {
  return xp.size() + (money != 0 ? 1 : 0) + perks.size() + attributes.size() + points.size() +
         items.size() + parts.size() + stats.size() + recipes.size() + loadout.size() +
         vehicles.size() + boosts.size() + used.size();
}

namespace {
// What a perk level costs, by its key (the script's gamedataNewPerkType as
// a number): a Relic perk (Espionage_Central_Milestone_1 76 ..
// Espionage_Right_Perk_1_1 84, final-2.51.reds 4111-4119) is paid in
// "Espionage" points, 3 for a milestone (76, 81, 83: IsEspionageMilestonePerk,
// 40851); any other one "Primary" point (BuyNewPerk, 40615).
std::pair<const char *, std::int32_t> PerkCost(const std::string &perk) {
  std::int32_t type = -1;
  const auto [end, error] = std::from_chars(perk.data(), perk.data() + perk.size(), type);
  if (error != std::errc{} || end != perk.data() + perk.size() || type < 76 || type > 84)
    return {"Primary", 1};
  return {"Espionage", type == 76 || type == 81 || type == 83 ? 3 : 1};
}
} // namespace

namespace {
// The boosts last: a stat reads as the target's only on the target's level,
// perks and capacity booster (kBoosterArea), so what it lacks is counted once
// nothing of those is left (counted before, their share would be added for
// good). No other item says anything to them, worn or in the pack: one that
// cannot be settled keeps no boost back.
void BoostsLast(Fix &fix, const Snapshot &target, const Snapshot &actual) {
  if (!fix.boosts.empty() || !fix.xp.empty() || !fix.perks.empty() || !fix.attributes.empty() ||
      !fix.points.empty() || !fix.used.empty())
    return;
  const auto prefix = std::format("{} ", kBoosterArea);
  const auto isSlot = [&](const auto &step) { return step.slot.starts_with(prefix); };
  const auto booster = [&](const ItemKey &key) {
    const auto in = [&](const auto &slot) {
      return slot.first.starts_with(prefix) && slot.second == key;
    };
    return std::ranges::any_of(target.loadout, in) || std::ranges::any_of(actual.loadout, in);
  };
  const auto isStep = [&](const auto &step) { return booster(step.item); };
  if (std::ranges::any_of(fix.loadout, isSlot) ||
      std::ranges::any_of(fix.items, [&](const auto &item) { return booster(item.first); }) ||
      std::ranges::any_of(fix.parts, isStep) || std::ranges::any_of(fix.stats, isStep))
    return;
  for (const auto &[stat, value] : target.boosts) {
    const auto it = actual.boosts.find(stat);
    if (it != actual.boosts.end() && value > it->second && !Near(it->second, value))
      fix.boosts.emplace_back(stat, value - it->second);
  }
}
} // namespace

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
  // XP first: its level-ups give points, read back on the next round
  // before the points still lacking are counted (counted now, they would
  // be added and then given again by the level-ups).
  if (fix.xp.empty()) {
    fix.perks = more(target.perks, actual.perks, false);
    fix.attributes = more(target.attributes, actual.attributes, false);
    // Points: the target's unspent, plus what the purchases still to make
    // cost (a perk level a "Primary" point, a Relic one "Espionage" ones:
    // PerkCost; an attribute point an "Attribute" one): a level-up's points
    // at home pay for them already (nothing added), points the session got
    // elsewhere (a reward) do not.
    auto wanted = target.points;
    for (const auto &[perk, level] : fix.perks) {
      const auto it = actual.perks.find(perk);
      const auto [kind, each] = PerkCost(perk);
      wanted[kind] += each * (level - (it == actual.perks.end() ? 0 : it->second));
    }
    for (const auto &[attribute, points] : fix.attributes) {
      const auto it = actual.attributes.find(attribute);
      wanted["Attribute"] += points - (it == actual.attributes.end() ? 0 : it->second);
    }
    fix.points = more(wanted, actual.points, true);
  }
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
  for (const auto vehicle : target.vehicles)
    if (!actual.vehicles.contains(vehicle))
      fix.vehicles.push_back(vehicle);
  // What was used for good and not given to this V yet, never taken back.
  for (const auto &[kind, n] : target.used) {
    const auto it = actual.used.find(kind);
    const auto had = it == actual.used.end() ? 0 : it->second;
    if (n > had)
      fix.used[kind] = n - had;
  }
  BoostsLast(fix, target, actual);
  return fix;
}

void GiveOnce(Giving &giving, Fix &fix, const Snapshot &target, const Snapshot &actual) {
  if (!giving.begun) {
    giving.begun = true;
    auto &left = giving.left;
    for (const auto &[key, n] : target.items)
      left[key] += n;
    for (const auto &[key, n] : actual.items)
      left[key] -= n;
    // The parts to install, on items held now or given later.
    for (const auto &[item, want] : target.data) {
      const auto count = target.items.find(item);
      if (count == target.items.end() || count->second <= 0)
        continue;
      const auto have = actual.data.find(item);
      for (const auto &[slot, part] : want.parts) {
        const bool fitted = have != actual.data.end() && have->second.parts.contains(slot) &&
                            have->second.parts.at(slot) == part;
        if (part != ItemKey{} && !fitted)
          ++left[part];
      }
    }
  }
  for (auto it = fix.items.begin(); it != fix.items.end();) {
    auto &[key, delta] = *it;
    if (delta > 0) {
      auto &left = giving.left[key];
      const auto give = std::clamp(left, 0, delta);
      fix.again += delta - give;
      left -= give;
      delta = give;
    } else {
      giving.left[key] -= delta; // taken: it may be given back
    }
    it = delta == 0 ? fix.items.erase(it) : std::next(it);
  }
  // (A copy left out was the last thing missing: the boosts' turn.)
  BoostsLast(fix, target, actual);
}

std::string Write(const Record &record) {
  std::string out{kVersion};
  out += '\n';
  out += std::format("session {:x}\napplied {}\n", record.session, record.applied ? 1 : 0);
  if (record.game.find_first_of(" \n\r") == std::string::npos && !record.game.empty())
    out += std::format("game {}\n", record.game);
  WriteSnapshot(out, "base", record.baseline);
  WriteSnapshot(out, "now", record.now);
  for (const auto &line : record.ledger)
    if (line.find('\n') == std::string::npos)
      out += std::format("ledger {}\n", line);
  for (const auto &kept : record.lockers)
    out += std::format("locker {:x} {:x} {} {}\n", kept.locker, kept.record, kept.seed, kept.count);
  std::string more;
  for (const auto &[kind, n] : record.now.used)
    more += std::format("used {} {}\n", kind, n);
  for (const auto &trade : record.trades)
    more += std::format("trade {} {:x} {:x} {:x}\n", trade.applied ? kApplied : kHeld, trade.id,
                        trade.mine, trade.theirs);
  if (record.save.seconds > 0. &&
      record.save.playthrough.find_first_of(" \r\n") == std::string::npos)
    more += std::format("save {:.3f} {}\n", record.save.seconds, record.save.playthrough);
  if (!more.empty())
    out += std::format("ledger {}\n", kMore);
  out += "end\n";
  if (!more.empty())
    out += std::format("{}\n{}{}\n", kMore, more, kMoreEnd);
  return out;
}

namespace {
// The next line of `text`, taken off it (its line end aside).
std::string_view Line(std::string_view &text) {
  const auto newline = text.find('\n');
  auto line = text.substr(0, newline);
  text = newline == std::string_view::npos ? std::string_view{} : text.substr(newline + 1);
  if (!line.empty() && line.back() == '\r')
    line.remove_suffix(1);
  return line;
}

// The block after `end` into `record`: false when it is cut short, or a
// line it knows is not one.
bool ReadMore(std::string_view text, bool announced, Record &record) {
  if (Line(text) != kMore)
    return !announced;
  while (!text.empty()) {
    auto line = Line(text);
    if (line == kMoreEnd)
      return true;
    const auto key = Word(line);
    if (key == "trade") {
      trade::Line trade;
      const auto step = Word(line), id = Word(line), mine = Word(line);
      if ((step != kHeld && step != kApplied) || !Number(id, trade.id, 16) ||
          !Number(mine, trade.mine, 16) || !Number(line, trade.theirs, 16))
        return false;
      trade.applied = step == kApplied;
      if (record.trades.size() < trade::kLinesKept)
        record.trades.push_back(trade);
    } else if (key == "used") {
      std::int32_t kind{}, n{};
      if (!Number(Word(line), kind) || !Number(line, n) || kind < 0 || n <= 0 || n > kUsedMost)
        return false;
      if (kind < kUsedKinds) // a later build's kind: nothing here can give it
        record.now.used[kind] = n;
    } else if (key == "save") {
      const auto seconds = Word(line);
      const auto [end, error] =
          std::from_chars(seconds.data(), seconds.data() + seconds.size(), record.save.seconds);
      if (error != std::errc{} || end != seconds.data() + seconds.size())
        return false;
      record.save.playthrough = line;
    }
  }
  return false;
}
} // namespace

std::int32_t StatFrom250(std::int32_t stat) {
  // 2.51 added TripleTequilaStacks at 1620: the 2.50 stats from
  // TurretFriendlyExtension (1620) on are one further (2.50 and 2.51 RTTI
  // dumps, docs/architecture/release.md "Patch 2.51").
  constexpr std::int32_t kInserted = 1620;
  return stat >= kInserted ? stat + 1 : stat;
}

namespace {
// `block`: the block after `end` too, whole; false: left aside.
std::optional<Record> ReadAll(std::string_view text, bool block) {
  Record record;
  record.game.clear();
  bool first = true, ended = false, from250 = false, more = false;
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
      if (line == kMore)
        more = true;
      else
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
  if (first || !ended || (block && !ReadMore(text, more, record)))
    return std::nullopt;
  return record;
}
} // namespace

std::optional<Record> Read(std::string_view text) { return ReadAll(text, true); }
std::optional<Record> ReadMain(std::string_view text) { return ReadAll(text, false); }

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

bool SameSave(const SaveSeen &a, const SaveSeen &b) {
  return a.seconds > 0. && b.seconds > 0. && std::abs(a.seconds - b.seconds) < kSameSaveWithin &&
         (a.playthrough.empty() || b.playthrough.empty() || a.playthrough == b.playthrough);
}

Verdict Judge(const Record &record, const Snapshot &loaded, const Stamps &stamps,
              const SaveSeen &now) {
  if (record.stamped && stamps.took != 0 && stamps.took == record.session)
    return Verdict::Done;
  if (record.game != kGame)
    return Verdict::Held;
  if (record.stamped && stamps.owed != 0 && stamps.owed == record.session)
    return Verdict::Give;
  if (SameSave(record.save, now))
    return Verdict::Give;
  return Matches(loaded, record.baseline) ? Verdict::Give : Verdict::Held;
}

std::optional<std::size_t> Pick(const std::vector<Shelved> &shelf, const Snapshot &loaded,
                                const Stamps &stamps, const SaveSeen &now) {
  std::optional<std::size_t> pick;
  for (std::size_t i = 0; i < shelf.size(); ++i) {
    const auto &record = shelf[i].record;
    if (record.applied || Judge(record, loaded, stamps, now) != Verdict::Give)
      continue;
    // The one the save is owed, whatever else matches.
    if (record.stamped && stamps.owed != 0 && stamps.owed == record.session)
      return i;
    if (!pick || StampAt(shelf[i]) > StampAt(shelf[*pick]))
      pick = i;
  }
  return pick;
}

std::vector<std::string> Taken(const std::vector<Shelved> &shelf, const Stamps &stamps,
                               const Hand &hand) {
  std::vector<std::string> files;
  for (const auto &shelved : shelf)
    if (!shelved.record.applied && !(hand.owing && shelved.file == hand.file) &&
        Judge(shelved.record, {}, stamps) == Verdict::Done)
      files.push_back(shelved.file);
  return files;
}

bool Continues(const Hand &hand) { return !hand.file.empty() && !hand.record.applied; }

bool KeepsHand(const Hand &hand, bool giving) {
  return hand.owing || (giving && !hand.file.empty());
}

bool Applied(Hand &hand, Stamps &saved, const Stamps &running) {
  if (!hand.owing)
    return false;
  hand.owing = false;
  hand.record.applied = true;
  saved = running;
  return true;
}

void Begins(Hand &hand, std::uint64_t &joinStamp, bool loaded) {
  if (loaded)
    joinStamp = 0;
  if (loaded || !KeepsHand(hand, false))
    hand = {};
}

Fix RestoreFor(const Hand &hand, const Snapshot &actual) {
  return hand.file.empty() ? Fix{} : Restore(hand.record.now, actual);
}

namespace {
// How far above its twin's a second item's seed may be (the next free one); the
// game's own are random 32-bit numbers, never this near by chance.
constexpr std::uint32_t kTwinSeeds = 32;
// The record's V, a second item of one seed with the factory parts the game
// built it with. It goes home under the next seed (VRecord.reds NameItems), and
// its receiver, barrel, magazines follow that seed; swapped for the record's
// own, a magazine came off and stayed off, a receiver refused
// (hostworld-saved-home-twin, 2026-12-24). Factory parts are known by its twin,
// an item of the same record and a seed just below, in the record or in the save
// it began on (ours sold since): two or more the very same, seeds too, in the
// same slots. One alone may be a mod moved from there, given and fitted as ever.
Snapshot AsBuilt(const Record &record, const Snapshot &actual, const std::set<ItemKey> &held) {
  auto target = record.now;
  // An item of `s` built from the same seed as `want`: two of its parts or
  // more are the very same in the same slots, `slot`'s among them.
  const auto twin = [](const Snapshot &s, const ItemKey &key, const ItemData &want,
                       std::uint64_t slot) {
    const auto from = key.second > kTwinSeeds ? key.second - kTwinSeeds : 0;
    for (auto it = s.data.lower_bound({key.first, from}); it != s.data.end() && it->first < key;
         ++it) {
      const auto same = [&](const auto &part) {
        const auto theirs = it->second.parts.find(part.first);
        return theirs != it->second.parts.end() && theirs->second == part.second;
      };
      if (same(*want.parts.find(slot)) && std::ranges::count_if(want.parts, same) >= 2)
        return true;
    }
    return false;
  };
  for (auto &[key, want] : target.data) {
    const auto have = actual.data.find(key);
    if (held.contains(key) || have == actual.data.end())
      continue;
    const auto as = want;
    for (auto &[slot, part] : want.parts)
      if (const auto it = have->second.parts.find(slot);
          it != have->second.parts.end() && it->second.first == part.first &&
          (twin(record.now, key, as, slot) || twin(record.baseline, key, as, slot)))
        part = it->second;
  }
  return target;
}
} // namespace

Fix RestoreRound(const Hand &hand, const Snapshot &actual, Giving &giving) {
  if (hand.file.empty())
    return {};
  if (!giving.begun)
    for (const auto &[key, n] : actual.items)
      giving.held.insert(key);
  const auto target = AsBuilt(hand.record, actual, giving.held);
  auto fix = Restore(target, actual);
  GiveOnce(giving, fix, target, actual);
  return fix;
}

bool Begin(Hand &hand, std::uint64_t stamp, const Snapshot &baseline,
           const std::vector<std::string> &taken) {
  if (Continues(hand)) {
    hand.owing = false;
    hand.record.applied = false;
    return true;
  }
  hand.owing = false;
  hand.file = FileFor(stamp, taken);
  hand.record = {};
  // The file's own stamp: the one a save carries.
  hand.record.session = StampOf(hand.file).value_or(stamp);
  hand.record.baseline = baseline;
  hand.record.now = baseline;
  return false;
}

bool HeldNews(std::string &said, const std::vector<Shelved> &shelf) {
  const auto *newest = Newest(shelf);
  if (!newest || newest->file == said)
    return false;
  said = newest->file;
  return true;
}

std::optional<Record> ReadBest(std::string_view text, std::string_view copy) {
  if (auto record = Read(text))
    return record;
  if (auto record = Read(copy))
    return record;
  if (auto record = ReadMain(text))
    return record;
  return ReadMain(copy);
}

std::string_view NameOf(WriteStep step) {
  switch (step) {
  case WriteStep::KeepLastGood:
    return "keep the last good";
  case WriteStep::WriteAside:
    return "write aside";
  case WriteStep::PutInPlace:
    return "put in place";
  }
  return "?";
}

Loaded LoadFile(std::optional<std::string_view> text, std::string_view copy) {
  Loaded loaded;
  if (text)
    loaded.record = Read(*text);
  if (!loaded.record) {
    loaded.record = Read(copy);
    // Neither whole: what one still says before its end, not lost with
    // the block after it.
    if (!loaded.record) {
      loaded.record = ReadBest(text.value_or(std::string_view{}), copy);
      if (loaded.record && !loaded.record->applied) {
        loaded.found = Found::LastGood;
        loaded.why = "was cut short after its end, and no whole copy reads: what it says before "
                     "it is read (what V used for good in the session is not)";
        return loaded;
      }
    }
    if (!loaded.record) {
      loaded.found = Found::NotOurs;
      loaded.why = !text ? "could not be read, and no last-good copy reads: left as it is"
                         : "is not a record of ours, nor its last-good copy: left as it is";
      return loaded;
    }
    loaded.found = Found::LastGood;
    loaded.why = !text ? "could not be read: its last-good copy is read"
                       : "was cut short: its last-good copy is read";
  } else {
    loaded.found = Found::Waits;
    loaded.why = "waits for its V";
  }
  if (loaded.record->applied) {
    loaded.found = Found::Applied;
    loaded.why =
        std::format("was given and saved already (session {}): removed", loaded.record->session);
    loaded.record.reset();
  }
  return loaded;
}

std::size_t Waiting(const std::vector<Shelved> &shelf, std::string_view except) {
  return static_cast<std::size_t>(std::ranges::count_if(shelf, [&](const Shelved &shelved) {
    return !shelved.record.applied && (except.empty() || shelved.file != except);
  }));
}

std::vector<std::string> ToSetAside(const std::vector<Shelved> &shelf, std::string_view except) {
  std::vector<std::string> files;
  for (const auto &shelved : shelf)
    if (!shelved.record.applied && (except.empty() || shelved.file != except))
      files.push_back(shelved.file);
  return files;
}

std::string AsideName(std::string_view file) { return std::string("aside-").append(file); }

std::string Held(const std::vector<Shelved> &shelf, const Snapshot &loaded) {
  const auto *newest = Newest(shelf);
  if (!newest)
    return {};
  auto why = newest->record.game != kGame
                 ? std::format("written on game patch {} (this build gives {}'s)",
                               newest->record.game.empty() ? "?" : newest->record.game, kGame)
                 : Mismatch(loaded, newest->record.baseline);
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
