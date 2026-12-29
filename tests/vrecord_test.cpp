// The trip home, without the game (docs/architecture/progression.md, "The
// trip home", "Save progression"): the V's record (its file, whose it is by
// the save's stamps and the baseline match, what is left to give), the
// leave's Home mode (never a save of the host's world, our save loaded at
// once, an exit by the record alone) and the two ends of the trip (the
// join's save before the overlay, the record given back after a load).

#include "tandem/compat.hpp"
#include "tandem/progress.hpp"
#include "tandem/vrecord.hpp"
#include "vrecord_040.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <cstdint>
#include <format>
#include <iterator>
#include <map>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

using namespace tandem;
using namespace tandem::vrecord;
using namespace tandem::progress;

namespace {
Snapshot Base() {
  Snapshot s;
  s.xp = {{"Level", 12000}, {"StreetCred", 3000}, {"Assault", 400}};
  s.money = 5000;
  s.items = {{{0xAAull, 7}, 1}, {{0xBBull, 0}, 30}};
  s.perks = {{"Body_Left_Milestone_1", 1}};
  s.attributes = {{"Strength", 5}};
  s.recipes = {0x11};
  s.loadout = {{"Weapon1", {0xAAull, 7}}};
  return s;
}
} // namespace

TEST_CASE("v record: it is given only to the V it was taken from") {
  const auto base = Base();
  CHECK(Matches(base, base));
  auto other = base;
  other.money += 1;
  CHECK_FALSE(Matches(other, base)); // played on, or another save
  other = base;
  other.xp["Level"] += 1;
  CHECK_FALSE(Matches(other, base));
  other = base;
  other.loadout.clear(); // what it wears is not who it is
  other.recipes.insert(0x99);
  CHECK(Matches(other, base));
}

TEST_CASE("v record: a read with no item is no V's, never written as one") {
  CHECK(ReadsAsV(Base()));
  CHECK_FALSE(ReadsAsV({}));
  auto stripped = Base();
  stripped.items.clear();
  CHECK_FALSE(ReadsAsV(stripped));
  // What it would have cost at home.
  CHECK(Restore(stripped, Base()).items.size() == Base().items.size());
}

TEST_CASE("v record: a held record says what differs") {
  const auto base = Base();
  CHECK(Mismatch(base, base).empty());
  auto other = base;
  other.xp["Level"] += 5;
  other.money -= 2;
  CHECK(Mismatch(other, base) ==
        "xp Level 12005 (the record's 12000); money 4998 (the record's 5000)");
  other = base;
  other.items[{0xBBull, 0}] = 29;
  other.items[{0xCCull, 3}] = 1;
  other.perks.clear();
  other.attributes["Strength"] = 6;
  other.xp.erase("Assault"); // not read
  CHECK(Mismatch(other, base) == "xp Assault 0 (the record's 400); item bb:0 29 (the record's 30); "
                                 "item cc:3 1 (the record's 0); perk Body_Left_Milestone_1 0 (the "
                                 "record's 1); 1 more");
}

TEST_CASE("v record: its file, written and read back; a cut one is none") {
  Record record{.session = 0x1234abcd, .baseline = Base(), .now = Base(), .ledger = {"q 1 a b"}};
  record.now.money = -3; // read as written, sign and all
  record.now.items[{0xFFFFFFFFFFFFFFFFull, 0xFFFFFFFFu}] = 2;
  // The game's slots are "AREA INDEX", two words (a record of them was
  // refused after a crash, 2026-11-29: hostworld-crash).
  record.baseline.loadout["11 0"] = {0x2a2d6e4f8bull, 0x44d8cc83u};
  record.now.loadout["15 2"] = {0x1dce69a3aaull, 0};
  // What a locker of our save still holds that our V took back and sold.
  record.lockers = {
      {.locker = 0xF00DCAFE12345678ull, .record = 0x2a2d6e4f8bull, .seed = 7, .count = 1},
      {.locker = 0xF00DCAFE12345678ull, .record = 0x1dce69a3aaull, .count = 3}};
  const auto text = Write(record);
  const auto back = Read(text);
  REQUIRE(back.has_value());
  CHECK(*back == record);
  // Cut short (a crash while writing): no record.
  CHECK_FALSE(Read(text.substr(0, text.size() / 2)).has_value());
  CHECK_FALSE(Read("").has_value());
  CHECK_FALSE(Read("tandem-vrecord 9\nend\n").has_value());
  CHECK_FALSE(Read("tandem-vrecord 1\nbase money x\nend\n").has_value());
  // A slot line short of its record or seed, or with no slot: refused.
  CHECK(Read("tandem-vrecord 2\nbase slot 11 0 2a 44\nend\n").has_value());
  CHECK_FALSE(Read("tandem-vrecord 2\nbase slot 2a 44\nend\n").has_value());
  CHECK_FALSE(Read("tandem-vrecord 2\nbase slot 11 0 2a 1ffffffff\nend\n").has_value());
  CHECK_FALSE(Read("tandem-vrecord 2\nbase slot 11 0 2a x\nend\n").has_value());
  // A locker line short of a word, or of no count: refused.
  CHECK(Read("tandem-vrecord 2\nlocker 1 2a 0 1\nend\n").has_value());
  CHECK_FALSE(Read("tandem-vrecord 2\nlocker 1 2a 0\nend\n").has_value());
  CHECK_FALSE(Read("tandem-vrecord 2\nlocker 1 2a 0 0\nend\n").has_value());
  record.applied = true;
  CHECK(Read(Write(record))->applied);
}

TEST_CASE("v record: what came after version 4 stands after its end, whole or none") {
  Record record{.session = 0x1234abcd, .baseline = Base(), .now = Base(), .ledger = {"7 9"}};
  // Nothing to put in it: the file is what version 4 wrote, byte for byte.
  const auto plain = Write(record);
  CHECK(plain.ends_with("ledger 7 9\nend\n"));
  record.now.used = {{0, 3}, {2, 1}};
  const auto text = Write(record);
  CHECK(text == plain.substr(0, plain.size() - 4) +
                    "ledger more\nend\nmore\nused 0 3\nused 2 1\nmore-end\n");
  CHECK(Read(text) == record);
  // Cut anywhere, between `end` and `more` too: no record (its last-good
  // copy is read), the last line's end aside.
  for (std::size_t cut = 0; cut + 1 < text.size(); ++cut)
    CHECK_FALSE(Read(std::string_view(text).substr(0, cut)).has_value());
  // Nothing whole anywhere: what stands before `end` is still good, on this
  // build as on an older one; the last-good copy comes first.
  auto main = record;
  main.now.used.clear();
  const auto cut = std::string_view(text).substr(0, text.size() - 12);
  CHECK(ReadMain(cut) == main);
  CHECK(ReadBest(cut, "") == main);
  CHECK(ReadBest(cut, text) == record);
  CHECK_FALSE(ReadMain(std::string_view(text).substr(0, plain.size() / 2)).has_value());
  const auto torn = LoadFile(cut, "");
  CHECK(torn.found == Found::LastGood);
  CHECK(torn.record == main);
  CHECK(LoadFile(cut, text).record == record);
  // A line of a later build is passed over; one we know and cannot read is not.
  const std::string head = "tandem-vrecord 4\ngame 2.51\nend\n";
  CHECK(Read(head + "more\nlater 1 2 x\nused 1 2\nmore-end\n")->now.used ==
        std::map<std::int32_t, std::int32_t>{{1, 2}});
  CHECK(Read(head + "more\nmore-end\n").has_value());
  CHECK(Read(head + "more\nused 4 2\nmore-end\n")->now.used.empty()); // a later kind
  for (const char *bad :
       {"used 0", "used x 1", "used 0 0", "used 0 -2", "used -1 1", "used 0 1001"})
    CHECK_FALSE(Read(head + "more\n" + bad + "\nmore-end\n").has_value());
  // No block: an older record, nothing used.
  CHECK(Read(head)->now.used.empty());
}

TEST_CASE("v record: 0.4.0 reads a newer file as its own, all but what it never knew") {
  Record record{.session = 0x1234abcd, .baseline = Base(), .now = Base(), .ledger = {"7 9"}};
  record.now.boosts = {{837, 42.5f}};
  record.now.data[{0xBBull, 0}] = {.stats = {{4, 1.5f}}, .parts = {{9, {0xCCull, 3}}}};
  const auto without = v040::Read(Write(record));
  REQUIRE(without.has_value());
  record.now.used = {{0, 3}, {2, 1}};
  const auto text = Write(record);
  const auto same = [&](std::string_view file) {
    const auto old = v040::Read(file);
    REQUIRE(old.has_value());
    CHECK(old->session == without->session);
    CHECK(old->baseline == without->baseline);
    CHECK(old->now == without->now);
    CHECK(old->lockers == without->lockers);
    CHECK_FALSE(old->applied);
    // One ledger line more, "more": no two numbers, so the script that
    // gives the ledger back passes over it (VRecord.reds, as in 0.4.0).
    CHECK(old->ledger == std::vector<std::string>{"7 9", "more"});
  };
  same(text);
  CHECK(without->now.money == record.now.money);
  CHECK(without->now.items == std::map<v040::ItemKey, std::int32_t>(record.now.items));
  // Cut anywhere after its `end`: the older part is still good.
  for (auto cut = text.find("\nend\n") + 4; cut <= text.size(); ++cut)
    same(std::string_view(text).substr(0, cut));
}

TEST_CASE("v record: what was used for good is given once, round by round") {
  Snapshot home = Base();
  Snapshot target = home;
  target.used = {{0, 3}, {1, 1}};
  auto fix = Restore(target, home);
  CHECK(fix.used == target.used);
  CHECK(fix.Size() == 2);
  // Given this round, read back on the next; one used at home since counts
  // for nothing more, and nothing is taken back.
  home.used = {{0, 3}};
  CHECK(Restore(target, home).used == std::map<std::int32_t, std::int32_t>{{1, 1}});
  // One of three there already (a round cut short, one used at home): the
  // two missing, no more.
  home.used = {{0, 1}, {1, 1}};
  CHECK(Restore(target, home).used == std::map<std::int32_t, std::int32_t>{{0, 2}});
  home.used = {{0, 4}, {1, 1}};
  CHECK(Restore(target, home).Empty());
  // No part in whose record it is.
  CHECK(Matches(home, Base()));
}

TEST_CASE("v record: a copy given once is never given again, whatever the pack says") {
  const ItemKey food{0xF00Dull, 0}, gun{0x61ull, 5}, scope{0x5Cull, 9}, junk{0x7Full, 0};
  const auto home = Base();
  auto target = home;
  target.items[food] = 1; // caught in the pack by the record's last write
  target.items[junk] = 3;
  target.items[gun] = 1;
  target.items[scope] = 1; // one in the pack, one on the gun
  target.data[gun] = {.stats = {}, .parts = {{4, scope}}};
  Hand hand{.record = {.now = target}, .file = "vrecord-1.txt"};
  Giving giving;
  auto v = home;
  auto fix = RestoreRound(hand, v, giving);
  CHECK(fix.items == std::map<ItemKey, std::int32_t>{{food, 1}, {junk, 3}, {gun, 1}, {scope, 1}});
  CHECK(fix.again == 0);
  // The game used the food as it came; the gun is held now, its scope wanted:
  // a second copy of the scope, its first giving.
  for (const auto &[key, n] : fix.items)
    v.items[key] += n;
  v.items.erase(food);
  v.data[gun] = {};
  fix = RestoreRound(hand, v, giving);
  CHECK(fix.items == std::map<ItemKey, std::int32_t>{{scope, 1}});
  CHECK(fix.parts.size() == 1);
  CHECK(fix.again == 1);
  // Installed: nothing left to do, though the food is not in the pack.
  v.data[gun].parts[4] = scope;
  for (int round = 0; round < 5; ++round) {
    fix = RestoreRound(hand, v, giving);
    CHECK(fix.Empty());
    CHECK(fix.again == 1);
  }
  // And the boosts' turn comes, though the pack still lacks the food.
  hand.record.now.boosts = {{837, 14.f}};
  v.boosts = {{837, 10.f}};
  CHECK(RestoreRound(hand, v, giving).boosts ==
        std::vector<std::pair<std::int32_t, float>>{{837, 4.f}});
  hand.record.now.boosts.clear();
  // What the V has too much of is still taken, and what was taken may be
  // given back, no more.
  v.items[junk] = 5;
  fix = RestoreRound(hand, v, giving);
  CHECK(fix.items == std::map<ItemKey, std::int32_t>{{junk, -2}});
  v.items[junk] = 0;
  CHECK(RestoreRound(hand, v, giving).items == std::map<ItemKey, std::int32_t>{{junk, 2}});
  CHECK(RestoreRound(hand, v, giving).items.empty());
  // The next load is another giving: this V has none of it yet.
  Giving next;
  CHECK(RestoreRound(hand, home, next).items.at(food) == 1);
  // No record in hand: nothing, as RestoreFor.
  Giving idle;
  CHECK(RestoreRound(Hand{}, v, idle).Empty());
  CHECK_FALSE(idle.begun);
}

TEST_CASE("v record: a boost waits for no item but the capacity booster in its slot") {
  const ItemKey gun{0x61ull, 5}, coat{0xC0ull, 6}, scope{0x5Cull, 9};
  auto v = Base();
  v.boosts = {{837, 10.f}};
  auto target = v;
  target.boosts = {{837, 14.f}};
  target.items[gun] = 1;
  target.data[gun] = {.stats = {}, .parts = {{4, scope}}}; // that part never fits
  Hand hand{.record = {.now = target}, .file = "vrecord-1.txt"};
  const std::vector<std::pair<std::int32_t, float>> lacks{{837, 4.f}};
  Giving giving;
  auto fix = RestoreRound(hand, v, giving);
  CHECK(fix.items.at(gun) == 1);
  CHECK(fix.boosts == lacks); // beside the items
  v.boosts[837] += 4.f;
  v.items[gun] = 1;
  v.data[gun] = {};
  for (int round = 0; round < 8; ++round) { // the part still wanted, the boost once
    fix = RestoreRound(hand, v, giving);
    CHECK(fix.parts.size() == 1);
    CHECK(fix.boosts.empty());
  }
  // Other capacity gained and a capacity shard unused in the pack: both come.
  const ItemKey shard{0xCA9ull, 0};
  v = Base();
  v.boosts = {{837, 10.f}};
  target = v;
  target.boosts = {{837, 14.f}};
  target.items[shard] = 1;
  hand.record.now = target;
  Giving pack;
  fix = RestoreRound(hand, v, pack);
  CHECK(fix.items.at(shard) == 1);
  CHECK(fix.boosts == lacks);
  v.boosts[837] += 4.f + 2.f; // given, and the shard used as it came
  CHECK(RestoreRound(hand, v, pack).Empty());
  // A worn coat that never comes says nothing to it either.
  const auto booster = std::format("{} 0", kBoosterArea);
  const auto worn = [&](const std::string &slot, bool want, bool have) {
    v = Base();
    v.boosts = {{837, 10.f}};
    target = v;
    target.boosts = {{837, 14.f}};
    if (want) {
      target.items[coat] = 1;
      target.loadout[slot] = coat;
    }
    if (have) {
      v.items[coat] = 1;
      v.loadout[slot] = coat;
    }
    hand.record.now = target;
  };
  worn("3 0", true, false);
  Giving garment;
  CHECK(RestoreRound(hand, v, garment).boosts == lacks);
  // The capacity booster has its share in the stat: until it is on, or off as
  // the record has it, no boost, in any round.
  for (const bool want : {true, false}) {
    worn(booster, want, !want);
    Giving implant;
    for (int round = 0; round < 8; ++round) {
      fix = RestoreRound(hand, v, implant);
      CHECK(fix.boosts.empty());
      CHECK_FALSE(fix.loadout.empty());
    }
  }
  worn(booster, true, true); // on: what lacks beside it
  Giving on;
  CHECK(RestoreRound(hand, v, on).boosts == lacks);
  // The level a stat rests on is no item: it is waited for.
  hand.record.now.xp["Level"] = v.xp["Level"] + 100;
  Giving level;
  CHECK(RestoreRound(hand, v, level).boosts.empty());
}

TEST_CASE("v record: a gun given at home keeps the factory parts it is built with") {
  // Our own (seed 5) and its copy, given as seed 6: the game builds that one
  // with the same parts at other seeds, and takes no receiver off a gun.
  const ItemKey ours{0x61ull, 5}, copy{0x61ull, 6}, mod{0x5Cull, 9};
  const auto parts = [](std::uint32_t seed) {
    return std::map<std::uint64_t, ItemKey>{
        {1, {0x501ull, seed}}, {2, {0x502ull, seed}}, {3, {0x503ull, seed}}};
  };
  auto v = Base();
  v.items[ours] = 1;
  v.data[ours] = {.stats = {}, .parts = parts(50)};
  v.data[ours].parts[4] = mod;
  auto target = v;
  target.items[copy] = 1;
  target.data[copy] = {.stats = {}, .parts = parts(50)};
  Hand hand{.record = {.now = target}, .file = "vrecord-1.txt"};
  Giving giving;
  auto fix = RestoreRound(hand, v, giving);
  CHECK(fix.items == std::map<ItemKey, std::int32_t>{{copy, 1}});
  v.items[copy] = 1;
  v.data[copy] = {.stats = {}, .parts = parts(60)};
  CHECK(RestoreRound(hand, v, giving).Empty());
  // A mod the session fitted to it is no factory part: given and fitted.
  hand.record.now.data[copy].parts[4] = {0x5Cull, 11};
  Giving fitted;
  fitted.held = {ours};
  fitted.begun = true;
  fitted.left[{0x5Cull, 11}] = 1;
  fix = RestoreRound(hand, v, fitted);
  CHECK(fix.items == std::map<ItemKey, std::int32_t>{{{0x5Cull, 11}, 1}});
  CHECK(fix.parts.size() == 1);
  // Ours sold in the session: its twin in the save the record began on tells.
  hand.record.baseline = hand.record.now = target;
  hand.record.baseline.items.erase(copy);
  hand.record.baseline.data.erase(copy);
  hand.record.now.items.erase(ours);
  hand.record.now.data.erase(ours);
  Giving sold;
  sold.held = {ours};
  sold.begun = true;
  fix = RestoreRound(hand, v, sold);
  CHECK(fix.parts.empty());
  CHECK(fix.items == std::map<ItemKey, std::int32_t>{{ours, -1}});
  // On our own a mod changed for its like in the session is another one.
  hand.record = {.now = target};
  v.items.erase(copy);
  v.data.erase(copy);
  hand.record.now.data[ours].parts[4] = {0x5Cull, 12};
  Giving own;
  fix = RestoreRound(hand, v, own);
  REQUIRE(fix.parts.size() == 1);
  CHECK(fix.parts[0].item == ours);
  CHECK(fix.parts[0].part == ItemKey{0x5Cull, 12});
}

TEST_CASE("v record: a scope of ours fitted to the session's new gun comes home on it") {
  const ItemKey gun{0x61ull, 5}, scope{0x5Cull, 9};
  auto v = Base();
  v.items[scope] = 1; // in our save's pack
  auto target = v;
  target.items.erase(scope);
  target.items[gun] = 1;
  target.data[gun] = {.stats = {}, .parts = {{4, scope}}};
  Hand hand{.record = {.now = target}, .file = "vrecord-1.txt"};
  Giving giving;
  for (int round = 0; round < 7; ++round) {
    const auto fix = RestoreRound(hand, v, giving);
    CHECK(fix.again == 0);
    if (fix.Empty())
      break;
    for (const auto &[key, n] : fix.items)
      if ((v.items[key] += n) == 0)
        v.items.erase(key);
    if (v.items.contains(gun))
      v.data.try_emplace(gun);
    for (const auto &part : fix.parts)
      if (v.items.contains(part.part)) { // installed from the pack
        v.data[part.item].parts[part.slot] = part.part;
        if (--v.items[part.part] == 0)
          v.items.erase(part.part);
      }
  }
  CHECK(v == target);
}

TEST_CASE("v record: a food eaten in the session is worth the game's own next step at home") {
  const std::int32_t health[] = {2, 3, 5, 7, 9}; // Items.PermanentHealthFood.healthIncreasePerUse
  // `eaten` foods from a save's counter: what they add in all, and the counter.
  const auto eat = [&](std::int32_t counter, int eaten) {
    std::int32_t added = 0;
    for (int i = 0; i < eaten; ++i) {
      const auto step = EatFood(counter, 5);
      added += health[step.index];
      counter = step.counter;
    }
    return std::pair{added, counter};
  };
  CHECK(eat(0, 5) == std::pair{26, 4});
  CHECK(eat(3, 1) == std::pair{7, 4});
  CHECK(eat(3, 2) == std::pair{16, 4}); // the counter stands still: the count alone tells the fifth
  CHECK(eat(3, 3) == std::pair{25, 4}); // a sixth: the last value again, as the game gives it
  CHECK(eat(4, 1) == std::pair{9, 4});
  CHECK(eat(4, 2) == std::pair{18, 4});
  CHECK(eat(4, 3) == std::pair{27, 4});
  // A list or a counter that is not the game's: never out of the list.
  CHECK(EatFood(9, 5) == FoodStep{4, 4});
  CHECK(EatFood(-1, 5) == FoodStep{0, 1});
  CHECK(EatFood(2, 0) == FoodStep{0, 0});
}

TEST_CASE("v records: each session's own file, never a waiting one's") {
  CHECK(StampOf("vrecord-1733500000123.txt") == 1733500000123ull);
  CHECK(StampOf("vrecord.txt") == 0ull); // an older build's: the oldest
  CHECK_FALSE(StampOf("vrecord-.txt").has_value());
  CHECK_FALSE(StampOf("vrecord-12a.txt").has_value());
  CHECK_FALSE(StampOf("vrecord-12.txt.new").has_value()); // a write cut short
  CHECK_FALSE(StampOf("tandem.ini").has_value());
  CHECK(FileFor(42, {}) == "vrecord-42.txt");
  // A file there already (two sessions begun in the same millisecond, a
  // clock set back): never written over.
  CHECK(FileFor(42, {"vrecord-42.txt", "vrecord-43.txt", "vrecord.txt"}) == "vrecord-44.txt");
}

TEST_CASE("v records: each loaded V takes its own; the others wait") {
  // Session 1 from save A crashed; save B loaded (A's record held); a
  // session joined from B: its record is a file of its own.
  const auto a = Base();
  auto b = Base();
  b.money = 100;
  b.xp["Level"] = 500;
  Record one{.session = 1, .baseline = a, .now = a};
  one.now.money += 900;
  std::vector<Shelved> shelf;
  Put(shelf, "vrecord-1000.txt", one);
  CHECK(Waiting(shelf) == 1);
  CHECK_FALSE(Pick(shelf, b).has_value()); // B is not A's V: held
  CHECK(Held(shelf, b) == "xp Level 500 (the record's 12000); money 100 (the record's 5000)");
  Record two{.session = 2, .baseline = b, .now = b};
  two.now.xp["Level"] += 70;
  const auto file = FileFor(2000, {"vrecord-1000.txt"});
  CHECK(Waiting(shelf, file) == 1); // the player is told one waits
  Put(shelf, file, two);
  Put(shelf, file, two); // written again every 5 s: still one
  REQUIRE(shelf.size() == 2);
  CHECK(shelf[0].record == one); // A's record untouched
  CHECK(Waiting(shelf) == 2);
  CHECK(Waiting(shelf, file) == 1);
  auto c = b; // B played on: neither
  c.money = 7;
  CHECK_FALSE(Pick(shelf, c).has_value());
  CHECK(Held(shelf, c) == "2 records wait; the newest: money 7 (the record's 100)");
  // Set aside from the co-op menu: every one waiting but the one in hand,
  // under a name that is not a record's (never read again).
  CHECK(ToSetAside(shelf) == std::vector<std::string>{"vrecord-1000.txt", file});
  CHECK(ToSetAside(shelf, file) == std::vector<std::string>{"vrecord-1000.txt"});
  CHECK(AsideName("vrecord-1000.txt") == "aside-vrecord-1000.txt");
  CHECK_FALSE(StampOf(AsideName("vrecord-1000.txt")).has_value());
  // B loaded (the trip home): B's record, never A's.
  CHECK(Pick(shelf, b) == 1u);
  two.applied = true;
  Put(shelf, file, two); // applied: done with
  REQUIRE(shelf.size() == 1);
  CHECK_FALSE(Pick(shelf, b).has_value());
  // A loaded at last: A's record, as it was.
  REQUIRE(Pick(shelf, a) == 0u);
  CHECK(shelf[0].record.now.money == a.money + 900);
  one.applied = true;
  Put(shelf, "vrecord-1000.txt", one);
  CHECK(shelf.empty());
  CHECK(Held(shelf, a).empty());
}

TEST_CASE("v records: two from the same save, the newest is given") {
  const auto a = Base();
  Record older{.session = 1, .baseline = a, .now = a};
  older.now.money += 1;
  Record newer{.session = 2, .baseline = a, .now = a};
  newer.now.money += 2;
  // Read from disk in any order: the stamp decides, not the order.
  const std::vector<Shelved> shelf{{"vrecord-900.txt", newer}, {"vrecord.txt", older}};
  CHECK(Pick(shelf, a) == 0u);
  const std::vector<Shelved> reversed{{"vrecord.txt", older}, {"vrecord-900.txt", newer}};
  CHECK(Pick(reversed, a) == 1u);
  // An applied one is never given again.
  auto applied = newer;
  applied.applied = true;
  const std::vector<Shelved> done{{"vrecord-900.txt", applied}, {"vrecord.txt", older}};
  CHECK(Pick(done, a) == 1u);
  CHECK(Waiting(done) == 1);
}

TEST_CASE("v record: an item's own state, written and read back exactly") {
  Record record{.session = 1, .baseline = Base(), .now = Base()};
  // Quality, an upgrade, a loot roll that needs every digit, a negative one.
  record.now.data[{0xAAull, 7}] = {
      .stats = {{1207, 0.123456789f}, {1, 3.0f}, {2, 1.5f}, {7, -10.0f}},
      .parts = {{0x5C09E5Eull, {0x5C0BEull, 0x1234}}}};
  record.now.data[{0xCCull, 1}] = {}; // a unique item with nothing of its own
  const auto back = Read(Write(record));
  REQUIRE(back.has_value());
  CHECK(*back == record);
  CHECK(back->now.data.at({0xAAull, 7}).stats[0].second == 0.123456789f); // the same float
  // The order the stats are set back in is kept (inputs first).
  CHECK(back->now.data.at({0xAAull, 7}).stats[1].first == 1);
  // A record of the version before (no items' own state) is still read.
  CHECK(Read("tandem-vrecord 1\nsession 1\napplied 0\nbase money 5\nend\n").has_value());
  CHECK_FALSE(Read("tandem-vrecord 2\nnow stat aa 7 1 x\nend\n").has_value());
  CHECK_FALSE(Read("tandem-vrecord 2\nnow part aa 7 1 2\nend\n").has_value());
}

TEST_CASE("v record: a record written for 2.50 reads its stats as 2.51 numbers them") {
  // 2.51 added TripleTequilaStacks at 1620: 2.50's 1620 on are one further.
  CHECK(StatFrom250(1619) == 1619); // TriggerWoundedChance, before it
  CHECK(StatFrom250(1620) == 1621); // TurretFriendlyExtension
  CHECK(StatFrom250(1711) == 1712);
  const auto old = Read("tandem-vrecord 2\nnow data aa 7\nnow stat aa 7 1619 1\n"
                        "now stat aa 7 1700 2\nend\n");
  REQUIRE(old.has_value());
  CHECK(old->now.data.at({0xAAull, 7}).stats ==
        std::vector<std::pair<std::int32_t, float>>{{1619, 1.0f}, {1701, 2.0f}});
  // What this build writes is read back as it was.
  Record record{.session = 1, .baseline = Base(), .now = Base()};
  record.now.data[{0xAAull, 7}] = {.stats = {{1700, 2.0f}}};
  const auto text = Write(record);
  CHECK(text.starts_with("tandem-vrecord 4\n"));
  CHECK(Read(text)->now.data.at({0xAAull, 7}).stats[0].first == 1700);
  // Version 3 was written for 2.51: its numbers as they are.
  const auto three = Read("tandem-vrecord 3\nnow data aa 7\nnow stat aa 7 1700 2\nend\n");
  REQUIRE(three.has_value());
  CHECK(three->now.data.at({0xAAull, 7}).stats[0].first == 1700);
}

TEST_CASE("v record: the items come back exactly, round by round") {
  const ItemKey gun{0xAAull, 7}, scope{0x5C0BEull, 3}, rifle{0xDDull, 42}, mod{0x30Dull, 9};
  const std::uint64_t scopeSlot = 0x51, modSlot = 0x52;
  // At home: the gun as before the session (Rare, no scope, in slot 41 0),
  // a scope loose in the backpack.
  Snapshot home = Base();
  home.items[scope] = 1;
  home.data[gun] = {.stats = {{10, 1.0f}, {20, 2.0f}, {30, 0.0f}}};
  home.loadout = {{"41 0", gun}, {"12 0", {0xEEull, 0}}};
  // In the session: the gun upgraded (its tier and upgrades, in that order),
  // the scope installed on it; a rifle looted, upgraded, a mod gained and
  // installed on it; the rifle in slot 41 1, the face slot emptied; a spec.
  Snapshot target = home;
  target.items.erase(scope);
  target.items[rifle] = 1;
  target.data[gun] = {.stats = {{10, 1.0f}, {20, 3.0f}, {30, 1.0f}}, .parts = {{scopeSlot, scope}}};
  target.data[rifle] = {.stats = {{10, 0.5f}, {20, 4.0f}}, .parts = {{modSlot, mod}}};
  target.loadout = {{"41 0", gun}, {"41 1", rifle}};
  target.recipes.insert(0x77);

  // Round 1: what the V holds is set; the rifle and its mod are given.
  auto fix = Restore(target, home);
  CHECK(fix.items ==
        std::map<ItemKey, std::int32_t>{{rifle, 1}}); // the scope: installed, not taken
  CHECK(fix.parts == std::vector<Fix::Part>{{.item = gun, .slot = scopeSlot, .part = scope}});
  CHECK(fix.stats == std::vector<Fix::Stat>{{.item = gun, .stat = 20, .value = 3.0f},
                                            {.item = gun, .stat = 30, .value = 1.0f}});
  CHECK(fix.recipes == std::vector<std::uint64_t>{0x77});
  CHECK(fix.loadout ==
        std::vector<Fix::Slot>{{.slot = "12 0", .item = {}}, {.slot = "41 1", .item = rifle}});
  CHECK(fix.Size() == 7);

  // Round 2, read back: the gun is done, the rifle came as the game made it
  // (its default roll, no mod), its slot waits no more; its mod is given to
  // be installed.
  Snapshot after = target;
  after.items[rifle] = 1;
  after.data[rifle] = {.stats = {{10, 0.2f}, {20, 2.0f}}};
  after.loadout = {{"41 0", gun}, {"41 1", rifle}};
  fix = Restore(target, after);
  CHECK(fix.items == std::map<ItemKey, std::int32_t>{{mod, 1}});
  CHECK(fix.parts == std::vector<Fix::Part>{{.item = rifle, .slot = modSlot, .part = mod}});
  CHECK(fix.stats == std::vector<Fix::Stat>{{.item = rifle, .stat = 10, .value = 0.5f},
                                            {.item = rifle, .stat = 20, .value = 4.0f}});
  CHECK(fix.recipes.empty());
  CHECK(fix.loadout.empty());
  // Round 3: all as the session left it.
  CHECK(Restore(target, target).Empty());
  // A value read back a hair off (the stats system's own sums) is the same.
  after = target;
  after.data[rifle].stats[0].second = 0.5f + 1e-5f;
  CHECK(Restore(target, after).Empty());
}

TEST_CASE("v record: the development comes back exactly, never taken back") {
  Snapshot home = Base();
  home.points = {{"Primary", 1}, {"Attribute", 0}};
  Snapshot target = home;
  target.xp["Level"] += 9000; // two levels: their points spent on a perk
  target.xp["StreetCred"] += 300;
  target.xp["CoolSkill"] = 40; // first raised in the session
  target.money += 1234;
  target.perks["Body_Left_Milestone_1"] = 2;
  target.perks["Cool_Right_Perk_1"] = 1;
  target.attributes["Strength"] = 6;
  target.points["Primary"] = 2; // one more unspent than at home
  // Round 1, the V as loaded: the XP first (its level-ups give points), the
  // money; no perk, attribute or point yet.
  auto fix = Restore(target, home);
  CHECK(fix.xp == std::map<std::string, std::int32_t>{
                      {"CoolSkill", 40}, {"Level", 9000}, {"StreetCred", 300}});
  CHECK(fix.money == 1234);
  CHECK(fix.perks.empty());
  CHECK(fix.attributes.empty());
  CHECK(fix.points.empty());
  CHECK(fix.Size() == 4);
  // Round 2, the XP read back, its two level-ups' points with it (one
  // attribute point, two perk points): the purchases, and only the points
  // the level-ups did not pay.
  Snapshot levelled = home;
  levelled.xp = target.xp;
  levelled.money = target.money;
  levelled.points = {{"Primary", 3}, {"Attribute", 1}};
  fix = Restore(target, levelled);
  CHECK(fix.xp.empty());
  CHECK(fix.perks == std::map<std::string, std::int32_t>{{"Body_Left_Milestone_1", 2},
                                                         {"Cool_Right_Perk_1", 1}});
  CHECK(fix.attributes == std::map<std::string, std::int32_t>{{"Strength", 6}});
  // The target's two unspent and two perk levels to buy: four, three there.
  CHECK(fix.points == std::map<std::string, std::int32_t>{{"Primary", 1}});
  // No level-up at home (XP that crossed no level): every point is added.
  levelled.points = home.points;
  fix = Restore(target, levelled);
  CHECK(fix.points == std::map<std::string, std::int32_t>{{"Attribute", 1}, {"Primary", 3}});
  // Read back: one perk took, the points it lacked for the other are what
  // is left to add; the rest is as the session left it.
  Snapshot after = target;
  after.perks.erase("Cool_Right_Perk_1");
  after.points["Primary"] = 0;
  fix = Restore(target, after);
  CHECK(fix.xp.empty());
  CHECK(fix.money == 0);
  CHECK(fix.perks == std::map<std::string, std::int32_t>{{"Cool_Right_Perk_1", 1}});
  CHECK(fix.points == std::map<std::string, std::int32_t>{{"Primary", 3}});
  // Paid by the level-ups at home already: nothing added.
  after.points["Primary"] = 3;
  CHECK(Restore(target, after).points.empty());
  // Never taken back: more XP, perks, points at home, or eddies spent.
  after = target;
  after.xp["Level"] += 5;
  after.perks["Other"] = 1;
  after.points["Primary"] = 9;
  CHECK(Restore(target, after).Empty());
  after.money += 50; // more eddies than the session left: taken
  CHECK(Restore(target, after).money == -50);
  // The file keeps the points.
  Record record{.session = 2, .baseline = home, .now = target, .ledger = {}};
  CHECK(Read(Write(record)) == record);
}

TEST_CASE("v record: a Relic perk is paid in Espionage points, never in a Primary one") {
  // Keys as the script writes them (gamedataNewPerkType, a number): 76 a
  // Relic milestone (3 points), 77 a Relic perk (1), 1 any other perk.
  Snapshot home = Base();
  home.points = {{"Primary", 0}, {"Attribute", 0}, {"Espionage", 0}};
  Snapshot target = home;
  target.perks["76"] = 1;
  target.perks["77"] = 1;
  target.perks["1"] = 1;
  const auto fix = Restore(target, home);
  CHECK(fix.points == std::map<std::string, std::int32_t>{{"Espionage", 4}, {"Primary", 1}});
  // The Espionage level-ups at home paid for them: nothing added.
  Snapshot levelled = home;
  levelled.points["Espionage"] = 4;
  CHECK(Restore(target, levelled).points == std::map<std::string, std::int32_t>{{"Primary", 1}});
}

TEST_CASE("v record: a part taken off, an item sold, a slot not yet fillable") {
  const ItemKey gun{0xAAull, 7}, scope{0x5C0BEull, 3};
  Snapshot home = Base();
  home.data[gun] = {.parts = {{0x51, scope}}};
  Snapshot target = home;
  target.data[gun].parts.clear(); // the scope taken off and sold
  target.items.erase({0xBBull, 0});
  target.loadout["41 2"] = {0x999ull, 1}; // an item the V does not hold (yet)
  const auto fix = Restore(target, home);
  CHECK(fix.parts == std::vector<Fix::Part>{{.item = gun, .slot = 0x51, .part = {}}});
  CHECK(fix.items == std::map<ItemKey, std::int32_t>{{{0xBBull, 0}, -30}});
  // Asked for, and left to its give: Restore never drops what is not done.
  CHECK(fix.loadout == std::vector<Fix::Slot>{{.slot = "41 2", .item = {0x999ull, 1}}});
  // The target's item gone from the V (taken in the session) has no state to set.
  Snapshot sold = home;
  sold.items.erase(gun);
  CHECK(Restore(sold, home).parts.empty());
}

TEST_CASE("home: our V is not read in the frames after its pack changed") {
  using namespace progress;
  Leave leave(LeaveMode::Home);
  CHECK(leave.Tick({.now = 0.0, .session = true}) == LeaveAction::None);
  // A shard picked up as the host quit: gone from the pack, its effect not on
  // our V yet. Read then, it was in neither, and lost.
  CHECK(leave.Tick({.now = 1.0, .settling = true}) == LeaveAction::None);
  CHECK(leave.Tick({.now = 1.25, .settling = true}) == LeaveAction::None);
  CHECK(leave.Tick({.now = 1.5}) == LeaveAction::Load);
  // A pack that never rests is waited for no longer than that.
  Leave busy(LeaveMode::Home);
  busy.Tick({.now = 0.0, .session = true});
  CHECK(busy.Tick({.now = 1.0, .settling = true}) == LeaveAction::None);
  CHECK(busy.Tick({.now = 1.0 + kLeavePackBy, .settling = true}) == LeaveAction::Load);
  // Back in the session meanwhile (the link came back): nothing under way.
  Leave back(LeaveMode::Home);
  back.Tick({.now = 0.0, .session = true});
  back.Tick({.now = 1.0, .settling = true});
  CHECK(back.Tick({.now = 1.2, .session = true}) == LeaveAction::None);
  CHECK(back.Tick({.now = 9.0, .settling = true}) == LeaveAction::None);
  // The 5 s write waits for it too, 2 s at most.
  CHECK_FALSE(WritesNow(4.9, 100.0, 100.0));
  CHECK(WritesNow(5.0, 0.6, 100.0));
  CHECK_FALSE(WritesNow(5.0, 0.1, 100.0));
  CHECK(WritesNow(7.0, 0.1, 100.0));
}

TEST_CASE("v record: a gain is written as soon as the pack rests, not at the next 5 s") {
  // The longest a gain waits, whenever it comes after a write: the pack's
  // rest, or the writes' distance. (A story tick is 0.1 s.)
  const auto waits = [](double at) {
    for (double now = at; now < at + 10; now += 0.1)
      if (WritesNow(now, now - at, now - at))
        return now - at;
    return 10.0;
  };
  CHECK(waits(4.0) <= kPackSettle + 0.11);
  CHECK(waits(2.0) <= kPackSettle + 0.11);
  CHECK(waits(0.1) <= kGainWriteEvery + 0.11);
  // One already in the last write asks for none.
  CHECK_FALSE(WritesNow(3.0, 3.1, 3.1));
  // Our V using or losing things, no gain: the steady write.
  CHECK_FALSE(WritesNow(3.0, 0.6, 50.0));
  // A stream of gains, one every 0.7 s for a minute: 2 s apart at least, none
  // waits longer than that and the pack's rest.
  double last = 0, gain = 0, unwritten = -1, worst = 0;
  int writes = 0;
  for (double now = 0.1; now < 60; now += 0.1) {
    if (now - gain >= 0.7) {
      gain = now;
      if (unwritten < 0)
        unwritten = now;
    }
    if (WritesNow(now - last, now - gain, now - gain)) {
      if (unwritten >= 0)
        worst = std::max(worst, now - unwritten);
      unwritten = -1;
      CHECK(now - last >= kGainWriteEvery - 1e-9);
      last = now;
      ++writes;
    }
  }
  CHECK(worst <= kGainWriteEvery + 0.8);
  CHECK(writes <= 30);
  // A pack that never rests: 7 s, as before.
  CHECK_FALSE(WritesNow(6.9, 0.1, 0.1));
  CHECK(WritesNow(7.0, 0.1, 0.1));
}

TEST_CASE("leave, home: no save of the host's world, our own save loaded at once") {
  Leave leave(LeaveMode::Home);
  LeaveInput in{.now = 0, .session = true};
  CHECK(leave.Tick(in) == LeaveAction::None);
  CHECK(leave.Locked());
  // The host vanished, or we left: our save at once, never a save first,
  // whatever is left of the session.
  in.session = false;
  in.now = 1;
  in.left = kLeftStory | kLeftBodies;
  CHECK(leave.Tick(in) == LeaveAction::Load);
  CHECK(leave.Locked()); // until the world is loaded
  in.now = 100;
  in.left = 0;
  CHECK(leave.Tick(in) == LeaveAction::None);
  CHECK(leave.Locked());
  leave.Reset();
  CHECK_FALSE(leave.Locked());
  CHECK_FALSE(leave.Owed());

  // The pause menu's Exit: no load either, the record is what it owes.
  Leave exit(LeaveMode::Home);
  exit.Tick({.now = 0, .session = true});
  CHECK(exit.Tick({.now = 1, .session = false, .save = true}) == LeaveAction::Saved);
  CHECK(exit.Locked());
  // A checkpoint's join again: a session, and its own leave later.
  CHECK(exit.Tick({.now = 2, .session = true}) == LeaveAction::None);
  CHECK(exit.Step() == LeaveStep::Session);
  CHECK(exit.Tick({.now = 3, .session = false}) == LeaveAction::Load);
}

TEST_CASE("home: the join's save comes before the host's world") {
  Home home;
  // Joined in place: our world to disk first; the host's waits for it.
  CHECK(home.Tick({.now = 0, .session = true}) == HomeAction::JoinSave);
  CHECK_FALSE(home.Overlay());
  CHECK(home.Tick({.now = 1, .session = true}) == HomeAction::None);
  CHECK(home.Tick({.now = 2, .session = true, .saved = 1}) == HomeAction::Overlay);
  CHECK(home.Overlay());
  CHECK(home.Tick({.now = 3, .session = true}) == HomeAction::None);
  // Out: no overlay any more.
  CHECK(home.Tick({.now = 4, .session = false}) == HomeAction::None);
  CHECK_FALSE(home.Overlay());

  // Loaded for the join (the co-op menu's): that save is this world.
  Home menu;
  CHECK(menu.Tick({.now = 0, .session = true, .loadedForJoin = true}) == HomeAction::Overlay);
  CHECK(menu.Overlay());

  // The join's save failed, or no word of it: our own world this session.
  Home failed;
  failed.Tick({.now = 0, .session = true});
  CHECK(failed.Tick({.now = 1, .session = true, .saved = -1}) == HomeAction::NoOverlay);
  CHECK_FALSE(failed.Overlay());
  Home silent;
  silent.Tick({.now = 0, .session = true});
  CHECK(silent.Tick({.now = kHomeSavedBy, .session = true}) == HomeAction::NoOverlay);
}

TEST_CASE("home: after a load the record is given to its V, then saved") {
  Home home;
  home.Loaded(10);
  // The loading screen: not yet; then 2 s of play.
  CHECK(home.Tick({.now = 11, .pending = true, .matches = true}) == HomeAction::None);
  CHECK(home.Tick({.now = 12, .pending = true, .matches = true, .playing = true}) ==
        HomeAction::None);
  CHECK(home.Tick({.now = 12 + kHomeSettle, .pending = true, .matches = true, .playing = true}) ==
        HomeAction::Give);
  CHECK(home.Step() == HomeStep::Giving);
  CHECK(home.Tick({.now = 15, .playing = true}) == HomeAction::None);
  CHECK(home.Tick({.now = 16, .playing = true, .given = true}) == HomeAction::None);
  // In combat: the save waits, then is asked.
  CHECK(home.Tick({.now = 17, .playing = true, .blocked = true}) == HomeAction::None);
  CHECK(home.Tick({.now = 18, .playing = true}) == HomeAction::Save);
  CHECK(home.Tick({.now = 19, .playing = true}) == HomeAction::None);
  CHECK(home.Tick({.now = 20, .playing = true, .saved = 1}) == HomeAction::Applied);
  CHECK(home.Step() == HomeStep::Idle);

  // Another V, or the same played on: the record waits, said once.
  Home other;
  other.Loaded(0);
  CHECK(other.Tick({.now = 0, .pending = true, .playing = true}) == HomeAction::None);
  CHECK(other.Tick({.now = kHomeSettle, .pending = true, .playing = true}) == HomeAction::None);
  CHECK(other.Tick({.now = kHomeHeldAfter, .pending = true, .playing = true}) == HomeAction::Held);
  CHECK(other.Tick({.now = kHomeHeldAfter + 1, .pending = true, .playing = true}) ==
        HomeAction::None);
  CHECK(other.Step() == HomeStep::Held);

  // A V read too early (its first frames), read again: given once it matches.
  Home late;
  late.Loaded(0);
  CHECK(late.Tick({.now = 0, .pending = true, .playing = true}) == HomeAction::None);
  CHECK(late.Tick({.now = kHomeSettle, .pending = true, .playing = true}) == HomeAction::None);
  CHECK(late.Tick({.now = kHomeSettle + 1, .pending = true, .matches = true, .playing = true}) ==
        HomeAction::Give);

  // Nothing waiting: nothing to do.
  Home none;
  none.Loaded(0);
  CHECK(none.Tick({.now = kHomeSettle, .playing = true}) == HomeAction::None);
  CHECK(none.Step() == HomeStep::Idle);

  // Given, the save never written: the player is told.
  Home lost;
  lost.Loaded(0);
  lost.Tick({.now = 0, .pending = true, .matches = true, .playing = true});
  lost.Tick({.now = kHomeSettle, .pending = true, .matches = true, .playing = true});
  lost.Tick({.now = 3, .playing = true, .given = true});
  CHECK(lost.Tick({.now = 4, .playing = true}) == HomeAction::Save);
  CHECK(lost.Tick({.now = 4 + kHomeSavedBy, .playing = true}) == HomeAction::SaveFailed);
}

// The game's clock is minutes old at least when a world loads, and a world
// loads more than once a run.
TEST_CASE("home: each load, and each wait, counts from its own start") {
  Home home;
  home.Loaded(1000);
  const auto give = [&](double from) {
    HomeInput in{.now = from, .pending = true, .matches = true, .playing = true};
    CHECK(home.Tick(in) == HomeAction::None);
    in.now = from + kHomeSettle;
    CHECK(home.Tick(in) == HomeAction::Give);
    // Giving took 3 minutes (a big stash): the save's waits start after it.
    CHECK(home.Tick({.now = from + 200, .playing = true, .given = true}) == HomeAction::None);
  };
  give(1000);
  // In a fight: asked again until kHomeSaveBy, then the player is told, once.
  CHECK(home.Tick({.now = 1200 + kHomeSaveBy - 1, .playing = true, .blocked = true}) ==
        HomeAction::None);
  CHECK(home.Tick({.now = 1200 + kHomeSaveBy, .playing = true, .blocked = true}) ==
        HomeAction::SaveFailed);
  CHECK(home.Step() == HomeStep::Idle);
  CHECK(home.Tick({.now = 1200 + kHomeSaveBy + 1, .playing = true}) == HomeAction::None);

  // Loaded again: given again (its record still waits), the save asked anew
  // and waited for from there.
  home.Loaded(2000);
  give(2000);
  CHECK(home.Tick({.now = 2201, .playing = true}) == HomeAction::Save);
  CHECK(home.Tick({.now = 2201 + kHomeSavedBy - 1, .playing = true}) == HomeAction::None);
  CHECK(home.Tick({.now = 2201 + kHomeSavedBy, .playing = true}) == HomeAction::SaveFailed);
  CHECK(home.Step() == HomeStep::Idle);
  home.Loaded(3000);
  give(3000);
  CHECK(home.Tick({.now = 3201, .playing = true}) == HomeAction::Save);

  // Another V's record: held after kHomeHeldAfter of play, not at once.
  Home other;
  other.Loaded(1000);
  CHECK(other.Tick({.now = 1000, .pending = true, .playing = true}) == HomeAction::None);
  CHECK(other.Tick({.now = 1000 + kHomeHeldAfter - 1, .pending = true, .playing = true}) ==
        HomeAction::None);
  CHECK(other.Tick({.now = 1000 + kHomeHeldAfter, .pending = true, .playing = true}) ==
        HomeAction::Held);

  // A join's save has kHomeSavedBy from the join.
  Home join;
  CHECK(join.Tick({.now = 1000, .session = true}) == HomeAction::JoinSave);
  CHECK(join.Tick({.now = 1000 + kHomeSavedBy - 1, .session = true}) == HomeAction::None);
  CHECK(join.Tick({.now = 1000 + kHomeSavedBy, .session = true}) == HomeAction::NoOverlay);
  CHECK(join.Tick({.now = 1100, .session = false}) == HomeAction::None);
  CHECK(join.Step() == HomeStep::Idle);
  CHECK(join.Tick({.now = 1200, .session = true}) == HomeAction::JoinSave);
}

// ---- Save progression (docs/architecture/progression.md) ----

TEST_CASE("v record: version 4 names its game; older ones read, never by a stamp") {
  CHECK(kGame == compat::kGamePatch);
  Record record{.session = 1765600000123ull, .baseline = Base(), .now = Base()};
  record.now.vehicles = {0xCA5ull, 0xB1CEull};
  record.now.boosts = {{837, 42.5f}};
  record.baseline.boosts = {{837, 36.0f}};
  const auto text = Write(record);
  CHECK(text.starts_with("tandem-vrecord 4\n"));
  const auto back = Read(text);
  REQUIRE(back.has_value());
  CHECK(*back == record);
  CHECK(back->stamped);
  CHECK(back->game == "2.51");
  // Version 3 (0.2.x, patch 2.51): read as it was, its session no stamp.
  const auto three = Read("tandem-vrecord 3\nsession 7b\napplied 0\nbase money 5\n"
                          "now money 9\nnow xp 0 120\nend\n");
  REQUIRE(three.has_value());
  CHECK_FALSE(three->stamped);
  CHECK(three->game == "2.51");
  CHECK(three->now.money == 9);
  CHECK(three->now.vehicles.empty());
  // Version 2 (patch 2.50): its numbers moved to 2.51's, given as ours.
  const auto two = Read("tandem-vrecord 2\nsession 1\napplied 0\nend\n");
  REQUIRE(two.has_value());
  CHECK(two->game == "2.51");
  CHECK_FALSE(two->stamped);
  // A save's stamp that happens to be an old record's number takes nothing.
  CHECK(Judge(*three, three->baseline, {.owed = 0x7b, .took = 0x7b}) == Verdict::Give);
  Snapshot other;
  other.money = 77;
  CHECK(Judge(*three, other, {.owed = 0x7b}) == Verdict::Held);
  // Bad lines.
  CHECK_FALSE(Read("tandem-vrecord 4\ngame\nend\n").has_value());
  CHECK_FALSE(Read("tandem-vrecord 4\nnow vehicle zz\nend\n").has_value());
  CHECK_FALSE(Read("tandem-vrecord 4\nnow boost 837 x\nend\n").has_value());
}

TEST_CASE("v record: a record of another game patch waits, never given") {
  Record record{.session = 5, .baseline = Base(), .now = Base()};
  record.game = "2.60";
  const auto back = Read(Write(record));
  REQUIRE(back.has_value());
  CHECK(back->game == "2.60");
  // Its own save, its own V: still held (its enum numbers are 2.60's).
  CHECK(Judge(*back, Base(), {.owed = 5}) == Verdict::Held);
  const std::vector<Shelved> shelf{{"vrecord-5.txt", *back}};
  CHECK_FALSE(Pick(shelf, Base(), {.owed = 5}).has_value());
  CHECK(Held(shelf, Base()) == "written on game patch 2.60 (this build gives 2.51's)");
  // No game named (a version 4 file without the line): not ours either.
  const auto none = Read("tandem-vrecord 4\nsession 5\napplied 0\nend\n");
  REQUIRE(none.has_value());
  CHECK(Judge(*none, {}, {.owed = 5}) == Verdict::Held);
  // The save that took it says so whatever the game: done with.
  CHECK(Judge(*back, Base(), {.took = 5}) == Verdict::Done);
}

TEST_CASE("v record: the trades V agreed to, beside its items, in the block after its end") {
  Record record;
  record.session = 7;
  record.now.money = 5;
  record.trades = {{.applied = true, .id = 0x200001, .mine = 0xAB, .theirs = ~0ull},
                   {.id = 0x200002, .mine = 1, .theirs = 0}};
  const auto text = Write(record);
  CHECK(text.find("end\nmore\ntrade applied 200001 ab ffffffffffffffff\n"
                  "trade held 200002 1 0\nmore-end\n") != std::string::npos);
  CHECK(Read(text) == record);
  const auto end = text.find("\nend\n") + 5;
  for (const std::string bad : {"trade", "trade held", "trade held 1 2", "trade maybe 1 2 3",
                                "trade held x 2 3", "trade held 1 2 3 4"})
    CHECK_FALSE(Read(text.substr(0, end) + "more\n" + bad + "\nmore-end\n").has_value());
  // A session that goes on with it keeps them; another begins with none.
  Hand hand{.record = record, .file = "vrecord-7.txt"};
  CHECK(Begin(hand, 9, {}, {}));
  CHECK(hand.record.trades == record.trades);
  hand.record.applied = true;
  CHECK_FALSE(Begin(hand, 9, {}, {}));
  CHECK(hand.record.trades.empty());
}

TEST_CASE("v record: the save says whose it is, and that it took it") {
  const auto base = Base();
  Record record{.session = 1000, .baseline = base, .now = base};
  record.now.money += 500;
  // The join's save (owed): given, even when the V reads unlike the
  // baseline (a mod's item at the load, a patch's change).
  auto drifted = base;
  drifted.items[{0x30Dull, 0}] = 1;
  CHECK(Judge(record, drifted, {.owed = 1000}) == Verdict::Give);
  CHECK(Judge(record, drifted, {}) == Verdict::Held);
  CHECK(Judge(record, drifted, {.owed = 999}) == Verdict::Held);
  // A save with no stamp whose V is the baseline (the one a join of the
  // co-op menu loaded): given.
  CHECK(Judge(record, base, {}) == Verdict::Give);
  // The save written with the gains: done, never given again, even though
  // an older save of the same V would match.
  CHECK(Judge(record, record.now, {.took = 1000}) == Verdict::Done);
  CHECK(Judge(record, base, {.took = 1000}) == Verdict::Done);
  // The game ended between that save and the record's mark: at the next
  // load the record is done with, not held for ever.
  std::vector<Shelved> shelf{{"vrecord-1000.txt", record}};
  CHECK(Taken(shelf, {.took = 1000}) == std::vector<std::string>{"vrecord-1000.txt"});
  CHECK(Taken(shelf, {.took = 7}).empty());
  CHECK(Taken(shelf, {}).empty());
  CHECK_FALSE(Pick(shelf, base, {.took = 1000}).has_value());
  // Two records the V could take: the one its save is owed, not the newest.
  Record newer{.session = 2000, .baseline = base, .now = base};
  shelf.push_back({"vrecord-2000.txt", newer});
  CHECK(Pick(shelf, base, {}) == 1u);
  CHECK(Pick(shelf, base, {.owed = 1000}) == 0u);
  CHECK(Pick(shelf, drifted, {.owed = 1000}) == 0u);
}

TEST_CASE("v record: a join of the co-op menu comes home to its save whatever its V reads") {
  // The save the menu loaded has no stamp (it was on disk before the
  // session was chosen). Its V read for the session half a second after the
  // load, without what the game or a mod gives it in its first seconds: no
  // later read was ever that baseline, and the gains waited for good.
  const auto base = Base();
  Record record{.session = 1000, .baseline = base, .now = base};
  record.now.money += 500;
  record.save = {.seconds = 88520.906, .playthrough = "6af7457fbbc2a37b"};
  auto settled = base;
  settled.items[{0x30Dull, 0}] = 1;
  const SaveSeen same{.seconds = 88520.906, .playthrough = "6af7457fbbc2a37b"};
  CHECK(Judge(record, settled, {}) == Verdict::Held);
  CHECK(Judge(record, settled, {}, same) == Verdict::Give);
  // (The trip home's load does not always know the playthrough.)
  CHECK(Judge(record, settled, {}, {.seconds = 88520.906}) == Verdict::Give);
  // Another save of that playthrough, another playthrough, a world whose
  // save nobody told: as before.
  CHECK(Judge(record, settled, {}, {.seconds = 88530., .playthrough = same.playthrough}) ==
        Verdict::Held);
  CHECK(Judge(record, settled, {}, {.seconds = 88520.906, .playthrough = "0123"}) == Verdict::Held);
  CHECK(Judge(record, settled, {}, {}) == Verdict::Held);
  CHECK_FALSE(SameSave({}, {}));
  // Taken by the save already, or another patch's: never given by it.
  CHECK(Judge(record, settled, {.took = 1000}, same) == Verdict::Done);
  auto old = record;
  old.game = "2.99";
  CHECK(Judge(old, settled, {}, same) == Verdict::Held);
  CHECK(Pick({{"vrecord-1000.txt", record}}, settled, {}, same) == 0u);

  // In its file, after the end: 0.4.0 passes over it.
  const auto text = Write(record);
  CHECK(text.find("\nend\nmore\nsave 88520.906 6af7457fbbc2a37b\nmore-end\n") != std::string::npos);
  CHECK(Read(text) == record);
  record.save.playthrough.clear();
  CHECK(Read(Write(record)) == record);
  CHECK_FALSE(Read("tandem-vrecord 4\nsession 1\napplied 0\nledger more\nend\nmore\n"
                   "save soon\nmore-end\n"));
}

TEST_CASE("v record: a session begun on gains no save holds goes on with their record") {
  const auto base = Base();
  // Session 1 crashed: its record waits. The game started again, the
  // co-op menu's join loads the save: the record is given (no save: the
  // session's lock is on), then the session begins.
  Record one{.session = 1000, .baseline = base, .now = base};
  one.now.money += 500;
  Hand hand{.record = one, .file = "vrecord-1000.txt", .owing = true};
  auto later = one.now; // the V in memory: with session 1's gains
  CHECK(Begin(hand, 2000, later, {"vrecord-1000.txt"}));
  CHECK(hand.file == "vrecord-1000.txt");
  CHECK(hand.record.session == 1000);  // the stamp the save on disk is owed
  CHECK(hand.record.baseline == base); // the save's V, not the V with gains
  CHECK_FALSE(hand.owing);
  CHECK_FALSE(hand.record.applied);
  // Session 2 earns; home by the same save: both sessions' gains, once.
  hand.record.now.money += 70;
  CHECK(Judge(hand.record, base, {.owed = 1000}) == Verdict::Give);
  const auto fix = Restore(hand.record.now, base);
  CHECK(fix.money == 570);
  // Nothing owing: a new record, its file's stamp its session.
  Hand fresh;
  CHECK_FALSE(Begin(fresh, 2000, later, {"vrecord-1000.txt", "vrecord-2000.txt"}));
  CHECK(fresh.file == "vrecord-2001.txt");
  CHECK(fresh.record.session == 2001);
  CHECK(fresh.record.baseline == later);
  CHECK(fresh.record.now == later);
  CHECK(fresh.record.stamped);
  CHECK(fresh.record.game == kGame);
}

TEST_CASE("v record: a checkpoint's join again goes on with the session's record") {
  // Session 1 in the host's world: its record in hand (not owing). The
  // checkpoint leaves without a load and joins again: the same record goes
  // on, its baseline the join's save's V, never a second record from the V
  // with session 1's gains (which no save would ever match).
  const auto base = Base();
  Hand hand;
  CHECK_FALSE(Begin(hand, 1000, base, {}));
  hand.record.now.money += 300;
  const auto file = hand.file;
  auto later = hand.record.now;
  CHECK(Continues(hand));
  CHECK(Begin(hand, 2000, later, {file}));
  CHECK(hand.file == file);
  CHECK(hand.record.baseline == base);
  hand.record.now.money += 40;
  CHECK(Judge(hand.record, base, {.owed = hand.record.session}) == Verdict::Give);
  CHECK(Restore(hand.record.now, base).money == 340);
  // Applied (a home save holds it) or emptied by a load: a new one.
  hand.record.applied = true;
  CHECK_FALSE(Continues(hand));
  CHECK_FALSE(Continues(Hand{}));
}

TEST_CASE("v record: a held record is said once a game run, a new one again") {
  const auto base = Base();
  std::vector<Shelved> shelf;
  std::string said;
  CHECK_FALSE(HeldNews(said, shelf));
  shelf.push_back({"vrecord-1000.txt", Record{.session = 1000, .baseline = base, .now = base}});
  CHECK(HeldNews(said, shelf));
  CHECK_FALSE(HeldNews(said, shelf)); // the next load of the run: not again
  shelf.push_back({"vrecord-2000.txt", Record{.session = 2000, .baseline = base, .now = base}});
  CHECK(HeldNews(said, shelf));
  CHECK_FALSE(HeldNews(said, shelf));
}

TEST_CASE("v record: a write cut short leaves the last-good copy") {
  Record record{.session = 9, .baseline = Base(), .now = Base()};
  const auto before = Write(record);
  record.now.money += 40;
  const auto after = Write(record);
  CHECK(ReadBest(after, before)->now.money == record.now.money);
  // The file torn (a power loss while it was replaced): the write before.
  CHECK(ReadBest(after.substr(0, after.size() / 3), before)->now.money == Base().money);
  CHECK(ReadBest("", before).has_value());
  CHECK_FALSE(ReadBest("", "").has_value());
  CHECK_FALSE(StampOf("vrecord-9.txt.bak").has_value()); // never read as a record
}

namespace {
// One record file on disk, its last-good copy and the text written beside
// it (none: no such file).
struct Disk {
  std::optional<std::string> file, copy, aside;
};
constexpr std::size_t kWhole = std::string::npos;
// One step of a write of `text`, cut after `cut` bytes of what it writes
// (kWhole: made whole). A copy and a write may be torn anywhere; a rename
// is made whole or not at all.
void Step(Disk &disk, WriteStep step, const std::string &text, std::size_t cut) {
  switch (step) {
  case WriteStep::KeepLastGood:
    if (disk.file) // (no file yet: the copy fails, the last one stays)
      disk.copy = disk.file->substr(0, cut);
    break;
  case WriteStep::WriteAside:
    disk.aside = text.substr(0, cut);
    break;
  case WriteStep::PutInPlace:
    if (cut == kWhole) {
      disk.file = disk.aside;
      disk.aside.reset();
    }
    break;
  }
}
// The write of `text`, killed in its step `killed` after `cut` bytes (no
// kill: every step whole).
void WriteKilled(Disk &disk, const std::string &text, std::size_t killed, std::size_t cut) {
  for (std::size_t i = 0; i < std::size(kWriteSteps); ++i) {
    if (i == killed) {
      Step(disk, kWriteSteps[i], text, cut);
      return;
    }
    Step(disk, kWriteSteps[i], text, kWhole);
  }
}
// What a load reads of it: only a file by its record name is listed.
std::optional<Loaded> LoadOf(const Disk &disk) {
  if (!disk.file)
    return std::nullopt;
  return LoadFile(std::string_view(*disk.file), disk.copy.value_or(""));
}
} // namespace

TEST_CASE("v record: a kill between or inside any two steps of a write leaves a record whole") {
  Record first{.session = 9, .baseline = Base(), .now = Base()};
  Record second = first;
  second.now.money += 40;
  Record third = second;
  third.now.money += 7;
  const auto one = Write(first), two = Write(second), three = Write(third);
  const auto cuts = [](const std::string &text) {
    return std::vector<std::size_t>{0, 1, text.size() / 2, text.size() - 1, kWhole};
  };
  // A session's first write: killed before its rename, no file (nothing
  // earned yet); after it, the record.
  for (std::size_t k = 0; k < std::size(kWriteSteps); ++k)
    for (const auto cut : cuts(one)) {
      Disk disk;
      WriteKilled(disk, one, k, cut);
      const auto loaded = LoadOf(disk);
      const bool placed = kWriteSteps[k] == WriteStep::PutInPlace && cut == kWhole;
      CHECK(loaded.has_value() == placed);
      if (loaded) {
        CHECK(loaded->found == Found::Waits);
        CHECK(loaded->record->now.money == first.now.money);
      }
    }
  // A later write killed anywhere, then the next one killed anywhere after
  // what it left: the load reads the write before or the one made, never
  // none, never another's, never marked applied.
  for (std::size_t k = 0; k <= std::size(kWriteSteps); ++k)
    for (const auto cut : cuts(two))
      for (std::size_t k3 = 0; k3 <= std::size(kWriteSteps); ++k3)
        for (const auto cut3 : cuts(three)) {
          Disk disk;
          WriteKilled(disk, one, std::size(kWriteSteps), kWhole);
          WriteKilled(disk, two, k, cut);
          const bool twoPlaced = k == std::size(kWriteSteps) ||
                                 (kWriteSteps[k] == WriteStep::PutInPlace && cut == kWhole);
          const auto between = LoadOf(disk);
          REQUIRE(between.has_value());
          CHECK(between->found == Found::Waits);
          CHECK(between->record->now.money == (twoPlaced ? second : first).now.money);
          WriteKilled(disk, three, k3, cut3);
          const bool threePlaced = k3 == std::size(kWriteSteps) ||
                                   (kWriteSteps[k3] == WriteStep::PutInPlace && cut3 == kWhole);
          const auto after = LoadOf(disk);
          REQUIRE(after.has_value());
          CHECK(after->found != Found::NotOurs);
          CHECK(after->found != Found::Applied);
          CHECK(after->record->now.money == (threePlaced ? third
                                             : twoPlaced ? second
                                                         : first)
                                                .now.money);
        }
}

TEST_CASE("v record: an applied mark killed before its rename leaves the save to say it took it") {
  Record record{.session = 9, .baseline = Base(), .now = Base()};
  Disk disk;
  WriteKilled(disk, Write(record), std::size(kWriteSteps), kWhole);
  Record applied = record;
  applied.applied = true;
  for (std::size_t k = 0; k < std::size(kWriteSteps); ++k) {
    Disk killed = disk;
    WriteKilled(killed, Write(applied), k, kWhole);
    const auto loaded = LoadOf(killed);
    if (kWriteSteps[k] == WriteStep::PutInPlace) {
      CHECK(loaded->found == Found::Applied); // the rename made: removed, and said why
      CHECK(loaded->why.find("given and saved already") != std::string::npos);
      continue;
    }
    // Not yet marked: it waits, and the save that holds the gains says so.
    REQUIRE(loaded->found == Found::Waits);
    const std::vector<Shelved> shelf{{"vrecord-9.txt", *loaded->record}};
    CHECK(Taken(shelf, {.took = 9}) == std::vector<std::string>{"vrecord-9.txt"});
    CHECK(Taken(shelf, {}).empty());
  }
}

TEST_CASE("v record: each file a load drops says why") {
  Record record{.session = 9, .baseline = Base(), .now = Base()};
  const auto text = Write(record);
  CHECK(LoadFile(std::string_view(text), "").found == Found::Waits);
  const auto torn = LoadFile(std::string_view(text).substr(0, 10), text);
  CHECK(torn.found == Found::LastGood);
  CHECK(torn.why.find("cut short") != std::string::npos);
  const auto unreadable = LoadFile(std::nullopt, text);
  CHECK(unreadable.found == Found::LastGood);
  CHECK(unreadable.why.find("could not be read") != std::string::npos);
  const auto foreign = LoadFile(std::string_view("hello"), "");
  CHECK(foreign.found == Found::NotOurs);
  CHECK_FALSE(foreign.record.has_value());
  CHECK_FALSE(foreign.why.empty());
  record.applied = true;
  const auto applied = LoadFile(std::string_view(Write(record)), "");
  CHECK(applied.found == Found::Applied);
  CHECK_FALSE(applied.record.has_value());
  CHECK_FALSE(applied.why.empty());
}

TEST_CASE("v record: the garage's vehicles and the boosts come back, the boosts last") {
  Snapshot home = Base();
  home.vehicles = {0xA1};
  home.boosts = {{837, 30.0f}};
  Snapshot target = home;
  target.xp["Level"] += 9000;
  target.vehicles = {0xA1, 0xB2}; // bought in the session
  target.boosts = {{837, 44.0f}}; // two levels' capacity and two shards'
  // Round 1: the XP and the vehicle; no boost while anything else is left.
  auto fix = Restore(target, home);
  CHECK(fix.vehicles == std::vector<std::uint64_t>{0xB2});
  CHECK(fix.boosts.empty());
  CHECK_FALSE(fix.Empty());
  // All else as the session left it, the levels' own share read back: only
  // what the shards added is left.
  Snapshot after = target;
  after.boosts = {{837, 38.0f}};
  fix = Restore(target, after);
  CHECK(fix.boosts == std::vector<std::pair<std::int32_t, float>>{{837, 6.0f}});
  CHECK(fix.Size() == 1);
  after.boosts = {{837, 44.0f}};
  CHECK(Restore(target, after).Empty());
  // Never taken back; a stat the V does not read is left alone.
  after.boosts = {{837, 50.0f}};
  after.vehicles.insert(0xC3);
  CHECK(Restore(target, after).Empty());
  after.boosts.clear();
  CHECK(Restore(target, after).Empty());
}

TEST_CASE("home: a session begun on a load gives the waiting record first") {
  // The co-op menu's join after a crash in a session: the save loads, the
  // session is there before the world plays.
  Home home;
  home.Loaded(0);
  CHECK(home.Tick({.now = 1, .session = true, .loadedForJoin = true, .pending = true}) ==
        HomeAction::None); // the loading screen
  CHECK_FALSE(home.Overlay());
  CHECK(home.Tick({.now = 2,
                   .session = true,
                   .loadedForJoin = true,
                   .pending = true,
                   .matches = true,
                   .playing = true}) == HomeAction::None);
  CHECK(home.Tick({.now = 2 + kHomeSettle,
                   .session = true,
                   .loadedForJoin = true,
                   .pending = true,
                   .matches = true,
                   .playing = true}) == HomeAction::Give);
  CHECK(home.Tick({.now = 6, .session = true, .loadedForJoin = true, .playing = true}) ==
        HomeAction::None);
  CHECK_FALSE(home.Overlay());
  // Given: the host's world, no save between (the record goes on).
  CHECK(home.Tick(
            {.now = 7, .session = true, .loadedForJoin = true, .playing = true, .given = true}) ==
        HomeAction::Overlay);
  CHECK(home.Overlay());

  // A record of another V waits: said, then the session (10 s at most).
  Home other;
  other.Loaded(0);
  CHECK(other.Tick({.now = kHomeSettle,
                    .session = true,
                    .loadedForJoin = true,
                    .pending = true,
                    .playing = true}) == HomeAction::None);
  CHECK(other.Tick({.now = kHomeHeldAfter,
                    .session = true,
                    .loadedForJoin = true,
                    .pending = true,
                    .playing = true}) == HomeAction::Held);
  CHECK(other.Tick({.now = kHomeHeldAfter + 0.1,
                    .session = true,
                    .loadedForJoin = true,
                    .pending = true,
                    .playing = true}) == HomeAction::Overlay);

  // Nothing waiting: the session at once, as before.
  Home none;
  none.Loaded(0);
  CHECK(none.Tick({.now = 0, .session = true, .loadedForJoin = true}) == HomeAction::Overlay);
}

TEST_CASE("home: our world's stash moves nothing while the V's record is in force") {
  // Why: the record is the V alone; the stash (and a car's trunk, the same
  // storage) at home is the save's as it was. The join's save: the V holds
  // the gun, the stash a rifle.
  const ItemKey gun{0xAAull, 7}, rifle{0xDDull, 42};
  const Snapshot save = Base();
  // In the host's world the gun put in the stash: at home it is taken from
  // the V, and the save's stash never had it: gone.
  Snapshot deposit = save;
  deposit.items.erase(gun);
  deposit.loadout.clear();
  CHECK(Restore(deposit, save).items == std::map<ItemKey, std::int32_t>{{gun, -1}});
  // The rifle taken out: given at home, and the save's stash still has it:
  // twice.
  Snapshot withdrawal = save;
  withdrawal.items[rifle] = 1;
  CHECK(Restore(withdrawal, save).items == std::map<ItemKey, std::int32_t>{{rifle, 1}});

  // So the storage screen moves nothing from the join's save to the gains
  // given at home (VendorDataManager.TransferItem, Trade.reds).
  Home home;
  CHECK_FALSE(home.StorageLocked()); // solo
  CHECK(home.Tick({.now = 0, .session = true}) == HomeAction::JoinSave);
  CHECK(home.StorageLocked()); // the join's save: its V is the record's start
  CHECK(home.Tick({.now = 1, .session = true, .saved = 1}) == HomeAction::Overlay);
  CHECK(home.StorageLocked()); // the host's world
  CHECK(home.Tick({.now = 2, .session = false}) == HomeAction::None);
  home.Loaded(3);
  CHECK_FALSE(home.StorageLocked()); // our save loading: whatever moves now is lost with the load
  CHECK(home.Tick({.now = 3, .pending = true, .matches = true, .playing = true}) ==
        HomeAction::None);
  CHECK(home.Tick({.now = 3 + kHomeSettle, .pending = true, .matches = true, .playing = true}) ==
        HomeAction::Give);
  CHECK(home.StorageLocked()); // the rounds: a move between two would be given again or taken
  CHECK(home.Tick({.now = 7, .playing = true, .given = true}) == HomeAction::None);
  CHECK(home.Step() == HomeStep::Saving);
  CHECK_FALSE(
      home.StorageLocked()); // given: the save to come holds the V and the stash as they are
  CHECK(home.Tick({.now = 8, .playing = true}) == HomeAction::Save);
  CHECK(home.Tick({.now = 9, .playing = true, .saved = 1}) == HomeAction::Applied);
  CHECK_FALSE(home.StorageLocked());

  // The join's save failed: our own world, saved at the leave as before.
  Home failed;
  failed.Tick({.now = 0, .session = true});
  CHECK(failed.Tick({.now = 1, .session = true, .saved = -1}) == HomeAction::NoOverlay);
  CHECK_FALSE(failed.StorageLocked());
  // Another V loaded: its record waits, given to nobody.
  Home other;
  other.Loaded(0);
  other.Tick({.now = kHomeSettle, .pending = true, .playing = true});
  other.Tick({.now = kHomeHeldAfter, .pending = true, .playing = true});
  CHECK(other.Step() == HomeStep::Held);
  CHECK_FALSE(other.StorageLocked());
}

// The whole journey, as a model: the game's saves (each with its V and its
// stamps), the records on disk, joins from in game and from the menu,
// crashes at any point, saves that fail, the game ended between a save and
// the record's mark; and what V does with its things meanwhile: stacks and
// parts found, guns found (some with a part of their own), parts fitted,
// taken off and moved between old and new guns, things sold, dropped and
// traded, and those the game uses the moment they come (a permanent food; a
// carry, a cyberware capacity, a skill, a point shard; junk V's perk takes
// apart; a money shard), the record written before, amid or after that. The
// trip home is the real one, round by round (RestoreRound), on a game that
// does what each round asks and then uses what came. After every load the V
// is exactly what was last made durable (a save's word in solo, a record's
// write in a session): every item once, what was used for good once, a skill
// shard's XP once. Lost, never given twice, only of what came in the frames
// around the record's last write, before a leave or a crash:
// - a carry shard gone from the pack whose effect has not come yet;
// - what a point shard still in the pack gives, and a capacity shard when XP
//   or perks come home too, hidden by a larger lack (the stat and the unspent
//   points are read, not counted);
// - what junk (components) or a money shard still in the pack turns into:
//   the next round takes it, the record's V had none of it.
namespace {
constexpr std::int32_t kCapacity = 837; // the V's own boosted stat
constexpr ItemKey kStack{0xBBull, 0}, kCarryShard{0xCA44ull, 0}, kCapacityShard{0xCA9ull, 0},
    kSkillShard{0x5C1ull, 0}, kPointShard{0x901ull, 0}, kJunk{0x7Full, 0}, kMoneyShard{0x3Dull, 0},
    kComponent{0xC0ull, 0};
constexpr std::int32_t kSkillXp = 100; // what a skill shard gives
constexpr std::uint64_t kFood = 0xF00Dull, kGun = 0x6000ull, kPart = 0x9A47ull;

bool ComesUsed(const ItemKey &key) {
  return key == kCarryShard || key == kCapacityShard || key == kSkillShard || key == kPointShard ||
         key == kJunk || key == kMoneyShard || key.first == kFood;
}
// A weapon mod: destroyed when taken off or replaced (a scope is not).
bool IsMod(const ItemKey &part) { return part.first == kPart && part.second == 2; }
// The part a gun has as the game makes it, by its seed (none: {0, 0}).
ItemKey OwnPart(const ItemKey &gun) {
  return gun.second % 2 == 0 ? ItemKey{} : ItemKey{kPart, gun.second % 3};
}

// What stands or falls with a load: V, and what it used for good as the
// game holds it (`v.used` only counts).
struct ModelV {
  Snapshot v;
  std::map<std::int32_t, std::int32_t> raised; // Used → how many, in all

  void Add(const ItemKey &key, std::int32_t n) {
    auto &held = v.items[key];
    held += n;
    REQUIRE(held >= 0);
    if (held == 0)
      v.items.erase(key);
    if (key.first != kGun)
      return;
    if (n < 0) {
      v.data.erase(key); // its parts go with it
      return;
    }
    auto &parts = v.data[key].parts;
    parts.clear();
    if (OwnPart(key) != ItemKey{})
      parts[1] = OwnPart(key);
  }
  // A part from the pack into a slot ({0, 0}: taken off); what was there
  // goes to the pack, or nowhere (a mod).
  void Fit(const ItemKey &gun, std::uint64_t slot, const ItemKey &part) {
    if (part != ItemKey{})
      Add(part, -1);
    auto &parts = v.data[gun].parts;
    if (const auto old = parts.find(slot); old != parts.end()) {
      if (!IsMod(old->second))
        Add(old->second, 1);
      parts.erase(old);
    }
    if (part != ItemKey{})
      parts[slot] = part;
  }
  void UseForGood(std::int32_t kind) {
    ++raised[kind];
    ++v.used[kind];
  }
};

struct ModelSave {
  ModelV held;
  Stamps stamps;
};
struct Model {
  std::vector<ModelSave> saves;
  std::vector<Shelved> shelf; // the records on disk
  ModelV now;                 // the running game's
  Stamps stamps;              // its persistent stamps, in memory
  Hand hand;
  bool session{};
  // In the pack until the game uses it, as it came; and the carry shards
  // out of the pack whose effect is still to come.
  std::vector<ItemKey> came;
  std::int32_t effects{};
  // What a load must bring back, and the capacity and point shards among it
  // that were still in the pack.
  ModelV durable;
  std::int32_t capacityToCome{}, pointsToCome{};
  std::uint32_t guns{};
  std::int32_t mostRounds{};
  std::uint64_t clock{1000};
  std::uint32_t seed{};

  std::uint32_t Next() {
    seed = seed * 1664525u + 1013904223u;
    return seed >> 8;
  }
  bool Chance(std::uint32_t outOf) { return Next() % outOf == 0; }
  template <class T> const T &Any(const std::vector<T> &of) { return of[Next() % of.size()]; }
  std::vector<std::string> Files() const {
    std::vector<std::string> files;
    for (const auto &shelved : shelf)
      files.push_back(shelved.file);
    return files;
  }

  // The game uses one of what came (its event reaches V), a carry shard in
  // two steps; false: nothing to use.
  bool UseOne() {
    if (effects > 0 && (came.empty() || Chance(2))) {
      --effects;
      now.UseForGood(static_cast<std::int32_t>(Used::CarryShard));
      return true;
    }
    if (came.empty())
      return false;
    const auto key = came.front();
    came.erase(came.begin());
    now.Add(key, -1);
    if (key == kCarryShard)
      ++effects;
    else if (key == kCapacityShard)
      now.v.boosts[kCapacity] += 2.f;
    else if (key == kSkillShard)
      now.v.xp["Level"] += kSkillXp;
    else if (key == kPointShard)
      ++now.v.points["Primary"];
    else if (key == kJunk)
      now.Add(kComponent, 3);
    else if (key == kMoneyShard)
      now.v.money += 50;
    else
      now.UseForGood(1 + static_cast<std::int32_t>(key.second));
    return true;
  }
  void Come(const ItemKey &key, std::int32_t n) {
    now.Add(key, n);
    if (ComesUsed(key))
      came.insert(came.end(), static_cast<std::size_t>(n), key);
  }
  std::vector<ItemKey> Held(bool guns_) const {
    std::vector<ItemKey> held;
    for (const auto &[key, n] : now.v.items)
      if (guns_ ? key.first == kGun : !ComesUsed(key))
        held.push_back(key);
    return held;
  }
  std::vector<ItemKey> Parts() const {
    std::vector<ItemKey> parts;
    for (const auto &[key, n] : now.v.items)
      if (key.first == kPart)
        parts.push_back(key);
    return parts;
  }

  void Earn() {
    now.v.money += 1 + static_cast<std::int64_t>(Next() % 5);
    now.v.xp["Level"] += 10;
    const auto held = Held(true);
    switch (Next() % 14) {
    case 12:
      Come(Any(std::vector{kSkillShard, kPointShard, kJunk, kMoneyShard}), 1);
      break;
    case 0:
      Come(kStack, 1 + static_cast<std::int32_t>(Next() % 3));
      break;
    case 1:
      Come({kFood, Next() % 3}, 1);
      break;
    case 2:
      Come(kCarryShard, 1);
      break;
    case 3:
      Come(kCapacityShard, 1);
      break;
    case 4:
    case 5:
    case 13:
      UseOne();
      break;
    case 6:
      // (A seed of its own, far from any other: the game's are random.)
      Come({kGun, ++guns * 1000}, 1);
      break;
    case 7:
      Come({kPart, Next() % 3}, 1);
      break;
    case 8:
    case 9:
      if (const auto parts = Parts(); !held.empty() && !parts.empty())
        now.Fit(Any(held), 1 + Next() % 2, Any(parts));
      break;
    case 10:
      if (!held.empty())
        now.Fit(Any(held), 1 + Next() % 2, {});
      break;
    default:
      // Sold or dropped; or traded, for a part.
      if (const auto things = Held(false); !things.empty()) {
        now.Add(Any(things), -1);
        if (Chance(3))
          Come({kPart, Next() % 3}, 1);
      }
      break;
    }
  }

  // The V as it must come back from what is written now: what came and is in
  // the pack will be used once more, at home.
  void MakeDurable() {
    durable = now;
    capacityToCome = pointsToCome = 0;
    for (const auto &key : came) {
      durable.Add(key, -1);
      if (key == kCarryShard)
        ++durable.raised[static_cast<std::int32_t>(Used::CarryShard)];
      else if (key == kCapacityShard)
        ++capacityToCome;
      else if (key == kPointShard)
        ++pointsToCome;
      else if (key == kSkillShard)
        durable.v.xp["Level"] += kSkillXp;
      else if (key.first == kFood)
        ++durable.raised[1 + static_cast<std::int32_t>(key.second)];
    }
  }
  // `base`: the V of the save a record was given to (none: no record).
  void CheckDurable(const std::optional<Snapshot> &base) const {
    auto a = now.v, b = durable.v;
    const auto capacity = a.boosts[kCapacity];
    auto wanted = b.boosts[kCapacity];
    // A shard's own, still to come: added where only items lacked, else (XP,
    // perks: the boosts wait) hidden by a larger lack. Never more than both.
    const auto toCome = 2.f * static_cast<float>(base ? capacityToCome : 0);
    CHECK(capacity <= wanted + toCome);
    if (base)
      wanted = std::max(wanted, base->boosts.at(kCapacity) + toCome);
    CHECK(capacity >= wanted);
    // Unspent points: all of them when XP was all V lacked for (given in one
    // round with the shard), else the larger lack hides the shard's.
    const auto points = a.points["Primary"], written = b.points["Primary"];
    CHECK(points <= written + (base ? pointsToCome : 0));
    CHECK(points >=
          (base ? std::max(written, base->points.at("Primary") + pointsToCome) : written));
    a.used.clear();
    b.used.clear();
    a.boosts.clear();
    b.boosts.clear();
    a.points.clear();
    b.points.clear();
    CHECK(a == b);
    CHECK(now.raised == durable.raised);
  }
  // A record begun anew counts from here (VRecord.reds, with its baseline).
  void BeginRecord(std::uint64_t stamp) {
    if (!Continues(hand))
      now.v.used.clear();
    Begin(hand, stamp, now.v, Files());
  }
  // The record's 5 s write (or the save keys', or the way out's).
  void Write() {
    hand.record.now = now.v;
    Put(shelf, hand.file, hand.record);
    MakeDurable();
  }
  // A save of the game: its word marks a record owing applied. `marked`
  // false: the game ended between the save and the mark.
  void Save(bool marked = true) {
    while (UseOne()) // (the game saves between two of its frames' events)
      ;
    saves.push_back({now, stamps});
    MakeDurable();
    if (hand.owing && marked) {
      hand.record.applied = true;
      Put(shelf, hand.file, hand.record);
      hand = {};
    }
  }
  // One round of the trip home, as VRecord.reds makes it.
  void Round(const Fix &fix) {
    auto &v = now.v;
    for (const auto &[kind, more] : fix.xp)
      v.xp[kind] += more;
    for (const auto &[kind, more] : fix.points)
      v.points[kind] += more;
    v.money += fix.money;
    for (const auto &[key, n] : fix.items) {
      if (n > 0)
        Come(key, n);
      else
        now.Add(key, n);
    }
    for (const auto &part : fix.parts) {
      if (!v.data.contains(part.item))
        continue;
      if (part.part == ItemKey{} || v.items.contains(part.part))
        now.Fit(part.item, part.slot, part.part);
    }
    for (const auto &[kind, n] : fix.used)
      for (std::int32_t i = 0; i < n; ++i)
        now.UseForGood(kind);
    for (const auto &[stat, more] : fix.boosts)
      v.boosts[stat] += more;
    while (UseOne()) // what came is used before the next round reads the V
      ;
  }
  void GiveHome() {
    const auto saved = now.v.money;
    Giving giving;
    for (std::int32_t round = 1;; ++round) {
      const auto fix = RestoreRound(hand, now.v, giving);
      if (fix.Empty())
        break;
      mostRounds = std::max(mostRounds, round);
      REQUIRE(round <= 7); // as many as VRecord.reds makes
      Round(fix);
    }
    CHECK(now.v.money >= saved); // never below the save
  }
  // The newest save loads (a crash, a leave, an exit and a start): the
  // records its save took are done with, the one it is owed (or whose
  // baseline it is) is given. `join`: a session begins on this load (no
  // save after the giving).
  void Load(bool join) {
    session = false;
    hand = {};
    came.clear();
    effects = 0;
    now = saves.back().held;
    now.v.used.clear();
    stamps = saves.back().stamps;
    for (const auto &file : Taken(shelf, stamps))
      std::erase_if(shelf, [&](const Shelved &shelved) { return shelved.file == file; });
    std::optional<Snapshot> base;
    if (const auto pick = Pick(shelf, now.v, stamps)) {
      hand = {.record = shelf[*pick].record, .file = shelf[*pick].file};
      base = now.v;
      GiveHome();
      stamps = {.owed = 0, .took = hand.record.session};
      hand.owing = true;
    }
    CheckDurable(base);
    if (hand.owing && !join && !Chance(4)) // the save after the gains (one in four fails)
      Save(!Chance(5));
    if (join)
      Join(false);
  }
  // The story side begins again in the world it is in (a session left, another
  // begun, no load between): the records read again from disk.
  std::uint64_t joinStamp{};
  void Again() {
    Begins(hand, joinStamp, false);
    for (const auto &file : Taken(shelf, stamps, hand))
      std::erase_if(shelf, [&](const Shelved &shelved) { return shelved.file == file; });
  }
  void Join(bool save) {
    if (save) {
      // From in game: the join's save first, stamped (one in six fails:
      // no host's world, no record this session).
      const auto stamp = ++clock;
      if (Chance(6)) {
        Again();
        return;
      }
      stamps.owed = joinStamp = stamp;
      Save();
      Again();
      CHECK(joinStamp == stamp); // one stamp: the save's and its record's
      BeginRecord(joinStamp);
      joinStamp = 0;
    } else {
      BeginRecord(++clock);
    }
    session = true;
    Write();
  }
  void Step() {
    if (session) {
      switch (Next() % 8) {
      case 0:
        Write(); // the way out: written, then our save loads
        Load(false);
        break;
      case 1:
        Load(Chance(2)); // a crash; half the time straight back in
        break;
      case 2:
      case 3:
        Write();
        break;
      default:
        for (int i = 0; i < 3; ++i)
          Earn();
        break;
      }
      return;
    }
    switch (Next() % 8) {
    case 0:
      Join(true);
      break;
    case 1:
      Load(true); // the co-op menu's join
      break;
    case 2:
      Load(false); // a crash, or a reload
      break;
    case 3:
      Save();
      break;
    default:
      for (int i = 0; i < 3; ++i)
        Earn();
      break;
    }
  }
};
} // namespace

TEST_CASE("v journeys: joins, crashes and failed saves lose nothing and give nothing twice") {
  std::int32_t mostRounds = 0;
  for (std::uint32_t seed = 1; seed <= 300; ++seed) {
    CAPTURE(seed);
    Model model;
    model.seed = seed;
    model.now.v = Base();
    model.now.v.boosts = {{kCapacity, 10.f}};
    model.now.v.points = {{"Primary", 2}};
    model.Save();
    for (int step = 0; step < 400; ++step) {
      CAPTURE(step);
      model.Step();
      // Never two records for one V to choose from, never one left behind
      // by a save that took it.
      CHECK(model.shelf.size() <= 1);
    }
    model.Load(false);
    if (model.hand.owing) // the save failed: the next one keeps them
      model.Save();
    CHECK(model.shelf.empty());
    model.CheckDurable(std::nullopt);
    mostRounds = std::max(mostRounds, model.mostRounds);
  }
  // The rounds the script makes are enough with some to spare.
  CHECK(mostRounds >= 3);
  CHECK(mostRounds <= 6);
}

// A join 0.9 s after the load (instance c, 2026-12-27): its save refused, the
// last session's gains given inside it, in no save.
namespace {
struct GivenInASession {
  std::vector<Shelved> disk; // the records' files
  Stamps save;               // the newest save on disk's
  Snapshot saved = Base();   // and its V
  Hand hand;
  Stamps running;
  Stamps loaded; // the loaded save's (VSaveStamps)
  std::uint64_t joinStamp{};

  GivenInASession() {
    Record record{.session = 1000, .baseline = Base(), .now = Base()};
    record.now.money += 777;
    disk = {{"vrecord-1000.txt", record}};
    save = loaded = {.owed = 1000, .took = 0};
    // Given: the running game's V has them, its stamps say so (RecordGiven).
    hand = {.record = record, .file = "vrecord-1000.txt", .owing = true};
    running = {.owed = 0, .took = 1000};
  }
  // As hostworld_natives.cpp: HomeLoaded, then RecordLoad with those stamps.
  void StoryBegins(bool load) {
    if (load)
      running = loaded = save;
    Begins(hand, joinStamp, load);
    for (const auto &file : Taken(disk, loaded, hand))
      std::erase_if(disk, [&](const Shelved &shelved) { return shelved.file == file; });
  }
  // What a start after a crash gives: the money the V has then.
  std::int64_t MoneyAtTheNextLoad() {
    StoryBegins(true);
    const auto pick = Pick(disk, saved, save);
    return pick ? disk[*pick].record.now.money : saved.money;
  }
};
} // namespace

TEST_CASE("home: gains given in a session outlive it, no save holding them") {
  const auto with = Base().money + 777;
  // That session crashed: the record is there, given again.
  GivenInASession crash;
  CHECK(crash.MoneyAtTheNextLoad() == with);
  // Ended, and another join begun with no load between, its save refused too;
  // then the crash. (The record went by the running game's stamps: no save
  // held the gains, and nothing on disk did any more.)
  GivenInASession again;
  again.StoryBegins(false);
  REQUIRE(again.disk.size() == 1);
  CHECK(again.hand.owing);
  again.StoryBegins(false); // and a third
  CHECK(again.MoneyAtTheNextLoad() == with);
  // Given then, saved, and loaded once more: not twice.
  again.save = {.owed = 0, .took = 1000};
  again.saved.money = with;
  CHECK(again.MoneyAtTheNextLoad() == with);
  CHECK(again.disk.empty());
}

// A join chosen inside a session: "home first", our own save loads and the join
// begins with it, the gains given in the new session, no save between
// (instance c, 2026-12-27 12:02).
TEST_CASE("home: gains carried into a session joined from another outlive every way on") {
  const auto with = Base().money + 777;
  const auto carried = [] {
    GivenInASession s;
    // The host's world applies: the record goes on as this session's, in force
    // again (Begin), its writes with what the V earns there.
    CHECK(Begin(s.hand, 3000, s.saved, {"vrecord-1000.txt"}));
    s.hand.record.now.money += 23;
    Put(s.disk, s.hand.file, s.hand.record);
    return s;
  };
  // A crash there: both sessions' gains, by the one record.
  auto crash = carried();
  CHECK(crash.MoneyAtTheNextLoad() == with + 23);
  // That session ends and another begins with no load and no save between
  // (whatever led there: a load that never came): the running game's stamps say
  // the record is taken, no save does; it stays.
  auto again = carried();
  again.StoryBegins(false);
  REQUIRE(again.disk.size() == 1);
  CHECK(again.MoneyAtTheNextLoad() == with + 23);
  // Its gains saved at home, at last: once.
  again.save = {.owed = 0, .took = 1000};
  again.saved.money = with + 23;
  CHECK(again.MoneyAtTheNextLoad() == with + 23);
  CHECK(again.disk.empty());
}

TEST_CASE("home: gains given in a session, held by the next join's save, are not given twice") {
  GivenInASession second;
  const auto with = Base().money + 777;
  // The second join's save is written: the V with the gains, the record taken,
  // the new session owed.
  second.joinStamp = 2000;
  second.running.owed = 2000;
  second.save = second.running;
  second.saved.money = with;
  second.StoryBegins(false);
  // The save's own stamp is the new session's record's.
  CHECK(second.joinStamp == 2000);
  // Its word came (RecordApplied): the hand is empty, the session's record new.
  second.hand = {};
  Snapshot baseline = Base();
  baseline.money = with;
  CHECK_FALSE(Begin(second.hand, second.joinStamp, baseline, {"vrecord-1000.txt"}));
  CHECK(second.hand.record.session == second.save.owed);
  // The game ended before the first record's file was marked: the save took it.
  CHECK(second.MoneyAtTheNextLoad() == with);
  CHECK(second.disk.empty());
}

// The save is written, the record's file could not be marked (a full disk), and
// more sessions follow before the next load.
TEST_CASE("home: a record a save holds goes at the next read, its mark unwritten") {
  GivenInASession s;
  CHECK(Applied(s.hand, s.loaded, s.running));
  CHECK(s.hand.record.applied);
  CHECK_FALSE(Applied(s.hand, s.loaded, s.running)); // once
  s.save = s.running;
  s.saved.money += 777;
  // The next session, no load between: done with, not waiting for ever once a
  // later record's stamp takes its place in the save.
  s.StoryBegins(false);
  CHECK(s.disk.empty());
  s.save.took = 2000;
  CHECK(s.MoneyAtTheNextLoad() == Base().money + 777);
}

// Saved with the gains, then the player loads the save before them: that save's
// own word, told first (Story.reds Begin), is the one its records go by.
TEST_CASE("home: an older save loaded after the gains were saved speaks for itself") {
  // The record's file could not be marked: still the older save's, given to it.
  GivenInASession back;
  const auto older = back.save;
  CHECK(Applied(back.hand, back.loaded, back.running));
  back.save = older; // (its V the one before the gains, `saved`)
  CHECK(back.MoneyAtTheNextLoad() == Base().money + 777);
  REQUIRE(back.disk.size() == 1);
  // And the save with them, loaded again: not twice.
  back.save = {.owed = 0, .took = 1000};
  back.saved.money += 777;
  CHECK(back.MoneyAtTheNextLoad() == Base().money + 777);
  CHECK(back.disk.empty());
}

TEST_CASE("home: a join's stamp and a record in hand end with their world") {
  GivenInASession other;
  other.joinStamp = 2000;
  other.StoryBegins(true); // another save loaded
  CHECK(other.joinStamp == 0);
  CHECK(other.hand.file.empty());
  // Its next session's record takes a stamp of its own.
  Begin(other.hand, 3000, Base(), {"vrecord-1000.txt"});
  CHECK(other.hand.record.session == 3000);
  // Nothing given: a session begun again keeps no record in hand either.
  GivenInASession plain;
  plain.hand.owing = false;
  plain.StoryBegins(false);
  CHECK(plain.hand.file.empty());
}

TEST_CASE("home: a read of the records mid-giving keeps the record in hand") {
  // hostworld-save, 2026-12-20: the test reset read the records from disk
  // while the gains were given round by round; the hand let go, the next
  // round took an empty record for the V's target and took every eddie,
  // item and slot of the V in memory.
  Hand hand;
  hand.file = "vrecord-1797780630645.txt";
  hand.record.now = Base();
  hand.record.now.money += 777;
  CHECK(KeepsHand(hand, true));        // being given: kept
  CHECK_FALSE(KeepsHand(hand, false)); // a load, nothing given: let go
  hand.owing = true;
  CHECK(KeepsHand(hand, false));        // given, in no save yet: kept
  CHECK_FALSE(KeepsHand(Hand{}, true)); // nothing in hand: nothing kept

  // A round's steps: the record's V against the V as it stands.
  const auto fix = RestoreFor(hand, Base());
  CHECK(fix.money == 777);
  CHECK(fix.items.empty());
  CHECK(fix.loadout.empty());
  // No record in hand: no step at all, never the empty V for a target.
  const auto none = RestoreFor(Hand{}, Base());
  CHECK(none.Empty());
  CHECK(none.money == 0);
}
