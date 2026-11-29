#include "tandem/vrecord.hpp"

#include <charconv>
#include <format>

namespace tandem::vrecord {
namespace {
constexpr std::string_view kVersion = "tandem-vrecord 1";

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
  for (const auto recipe : s.recipes)
    out += std::format("{} recipe {:x}\n", who, recipe);
  for (const auto &[slot, key] : s.loadout)
    out += std::format("{} slot {} {:x} {:x}\n", who, slot, key.first, key.second);
}

bool ReadSnapshot(std::string_view what, std::string_view rest, Snapshot &s) {
  if (what == "xp" || what == "perk" || what == "attribute") {
    const auto name = Word(rest);
    std::int32_t n{};
    if (name.empty() || !Number(rest, n))
      return false;
    (what == "xp" ? s.xp : what == "perk" ? s.perks : s.attributes)[std::string(name)] = n;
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
    const auto slot = Word(rest);
    std::uint64_t record{};
    std::uint32_t seed{};
    if (slot.empty() || !Number(Word(rest), record, 16) || !Number(rest, seed, 16))
      return false;
    s.loadout[std::string(slot)] = {record, seed};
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

std::optional<Record> Read(std::string_view text) {
  Record record;
  bool first = true, ended = false;
  while (!text.empty()) {
    const auto newline = text.find('\n');
    auto line = text.substr(0, newline);
    text = newline == std::string_view::npos ? std::string_view{} : text.substr(newline + 1);
    if (!line.empty() && line.back() == '\r')
      line.remove_suffix(1);
    if (first) {
      if (line != kVersion)
        return std::nullopt;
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
      if (!ReadSnapshot(what, line, key == "base" ? record.baseline : record.now))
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
} // namespace tandem::vrecord
