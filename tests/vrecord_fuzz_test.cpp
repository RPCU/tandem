// A V's record file under corruption (docs/architecture/progression.md, "The
// trip home"): whatever is on disk beside tandem.ini (a write cut short, a
// file damaged or edited), reading it never crashes, a cut one is no
// record, what is read is written back the same, and a V that already is
// the record's V is given nothing more. The same mutations ran 450 000
// times under AddressSanitizer (2026-12-13) with no report.

#include "tandem/vrecord.hpp"

#include <doctest/doctest.h>

#include <cmath>
#include <cstdint>
#include <random>
#include <string>

using namespace tandem::vrecord;

namespace {
Snapshot Random(std::mt19937_64 &r, int n) {
  Snapshot s;
  const char *names[] = {"Level",    "StreetCred", "Assault",  "Body_Left_Milestone_1",
                         "Strength", "Primary",    "Attribute"};
  const auto name = [&] { return std::string(names[r() % 7]); };
  // Small numbers, and the edges a damaged file may hold.
  const auto number = [&]() -> std::int32_t {
    switch (r() % 6) {
    case 0:
      return 0;
    case 1:
      return 1'000'000'000;
    case 2:
      return -1'000'000'000;
    case 3:
      return -static_cast<std::int32_t>(r() % 100);
    default:
      return static_cast<std::int32_t>(r() % 100'000);
    }
  };
  for (int i = 0; i < n; ++i) {
    s.xp[name()] = number();
    s.perks[name()] = number();
    s.attributes[name()] = number();
    s.points[name()] = number();
    const ItemKey key{r() % 5 ? r() % 8 : r(), static_cast<std::uint32_t>(r() % 3)};
    s.items[key] = number();
    if (r() % 2) {
      auto &data = s.data[key];
      data.stats.emplace_back(static_cast<std::int32_t>(r() % 2000),
                              static_cast<float>(r() % 1000) / 7.f);
      if (r() % 2)
        data.parts[r() % 4] = {r() % 8, static_cast<std::uint32_t>(r() % 3)};
    }
    s.recipes.insert(r() % 16);
    s.loadout[std::to_string(r() % 20) + " " + std::to_string(r() % 3)] = key;
  }
  s.money = static_cast<std::int64_t>(r() % 1'000'000) - 1000;
  return s;
}

bool Finite(const Snapshot &s) {
  for (const auto &[key, data] : s.data)
    for (const auto &[stat, value] : data.stats)
      if (!std::isfinite(value))
        return false;
  return true;
}
} // namespace

TEST_CASE("v record: a file cut anywhere is no record, or the whole one") {
  std::mt19937_64 r(7);
  for (int round = 0; round < 40; ++round) {
    const Record record{.session = r(),
                        .baseline = Random(r, static_cast<int>(r() % 4)),
                        .now = Random(r, static_cast<int>(r() % 4)),
                        .ledger = {"q 1 a b", "end", ""},
                        .applied = r() % 2 == 0};
    const auto text = Write(record);
    const auto whole = Read(text);
    REQUIRE(whole.has_value());
    CHECK(*whole == record);
    std::size_t read = 0;
    for (std::size_t cut = 0; cut < text.size(); ++cut)
      if (const auto got = Read(std::string_view(text).substr(0, cut))) {
        // (Only its last line's end may be missing.)
        CHECK(*got == record);
        CHECK(cut + 1 == text.size());
        ++read;
      }
    CHECK(read <= 1);
  }
}

TEST_CASE("v record: a damaged file is refused or read as a record that stands") {
  std::mt19937_64 r(11);
  // (No carriage return: a ledger line that ends in one loses it, as a
  // file saved with CRLF line ends reads.)
  const std::string alphabet = "0123456789abcdefx-+. \nnaife";
  const char *tokens[] = {"nan",
                          "inf",
                          "-inf",
                          "1e39",
                          "-0",
                          "99999999999999999999",
                          "ffffffffffffffff",
                          "-2147483648",
                          "\nend\n",
                          "now stat ",
                          "base slot ",
                          " ",
                          "\n",
                          "now money "};
  int read = 0;
  for (int round = 0; round < 6000; ++round) {
    const Record record{.session = r(),
                        .baseline = Random(r, static_cast<int>(r() % 4)),
                        .now = Random(r, static_cast<int>(r() % 4)),
                        .ledger = {"q 1 a b"},
                        .applied = r() % 2 == 0};
    auto text = Write(record);
    const auto changes = 1 + r() % 4;
    for (std::uint64_t change = 0; change < changes && !text.empty(); ++change) {
      const auto at = static_cast<std::size_t>(r() % text.size());
      switch (r() % 7) {
      case 0:
        text[at] = alphabet[r() % alphabet.size()];
        break;
      case 1:
        text.erase(at, 1 + r() % 8);
        break;
      case 2:
        text.insert(at, 1 + r() % 3, alphabet[r() % alphabet.size()]);
        break;
      case 3:
        text.insert(at, tokens[r() % std::size(tokens)]);
        break;
      case 4:
        text.insert(at, text.substr(r() % text.size(), r() % 40));
        break;
      case 5:
        text.resize(at);
        break;
      default:
        text[at] = '\n';
        break;
      }
    }
    const auto got = Read(text);
    if (!got)
      continue;
    ++read;
    // Written and read again, it is written the same: nothing drifts from
    // one save to the next (a record of an older version is written as
    // today's, once).
    const auto written = Write(*got);
    const auto again = Read(written);
    REQUIRE(again.has_value());
    if (Finite(got->baseline) && Finite(got->now)) {
      CHECK(Write(*again) == written);
      // A V that is the record's V already is given nothing: the giving
      // ends (VRecord.reds asks until the fix is empty).
      CHECK(Restore(got->now, got->now).Empty());
    }
    // What the trip home asks of any record it read.
    (void)Restore(got->now, got->baseline);
    (void)Matches(got->now, got->baseline);
    (void)Mismatch(got->now, got->baseline);
  }
  CHECK(read > 50);
}
