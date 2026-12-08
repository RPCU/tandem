// The trip home, without the game (docs/architecture/progression.md, "The
// trip home"): the V's record (its gains, its file, the baseline match), the
// leave's Home mode (never a save of the host's world, our save loaded at
// once, an exit by the record alone) and the two ends of the trip (the
// join's save before the overlay, the record given back after a load).

#include "tandem/progress.hpp"
#include "tandem/vrecord.hpp"

#include <doctest/doctest.h>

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

TEST_CASE("v record: the gains are what the V earned since its baseline") {
  const auto base = Base();
  auto now = base;
  now.xp["Level"] += 800;
  now.xp["Assault"] += 50;
  now.xp["Hacking"] = 20; // a skill first raised in the session
  now.money = 4200;       // spent more than earned
  now.items.erase({0xAAull, 7});
  now.items[{0xBBull, 0}] = 12; // ammo used
  now.items[{0xCCull, 99}] = 1; // an iconic looted
  now.perks["Body_Left_Milestone_1"] = 2;
  now.attributes["Reflexes"] = 4;
  now.recipes.insert(0x22);
  now.loadout["Weapon1"] = {0xCCull, 99};
  const auto gains = Diff(base, now);
  CHECK(gains.xp ==
        std::map<std::string, std::int32_t>{{"Assault", 50}, {"Hacking", 20}, {"Level", 800}});
  CHECK(gains.money == -800);
  CHECK(gains.items.at({0xAAull, 7}) == -1);
  CHECK(gains.items.at({0xBBull, 0}) == -18);
  CHECK(gains.items.at({0xCCull, 99}) == 1);
  CHECK(gains.perks.at("Body_Left_Milestone_1") == 2);
  CHECK(gains.attributes.at("Reflexes") == 4);
  CHECK(gains.recipes == std::set<std::uint64_t>{0x22});
  CHECK(gains.loadout.at("Weapon1") == ItemKey{0xCCull, 99});
  CHECK(Diff(base, base).Empty());
  // XP is never taken back (a respec is the game's own, at home).
  now = base;
  now.xp["Level"] -= 10;
  CHECK(Diff(base, now).xp.empty());
}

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
  record.applied = true;
  CHECK(Read(Write(record))->applied);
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
  CHECK(text.starts_with("tandem-vrecord 3\n"));
  CHECK(Read(text)->now.data.at({0xAAull, 7}).stats[0].first == 1700);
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
  // Round 1, the V as loaded: everything given.
  auto fix = Restore(target, home);
  CHECK(fix.xp == std::map<std::string, std::int32_t>{
                      {"CoolSkill", 40}, {"Level", 9000}, {"StreetCred", 300}});
  CHECK(fix.money == 1234);
  CHECK(fix.perks == std::map<std::string, std::int32_t>{{"Body_Left_Milestone_1", 2},
                                                         {"Cool_Right_Perk_1", 1}});
  CHECK(fix.attributes == std::map<std::string, std::int32_t>{{"Strength", 6}});
  // The unspent point more, and what the purchases still to make cost (two
  // perk levels, an attribute point): none of it paid by a level-up yet.
  CHECK(fix.points == std::map<std::string, std::int32_t>{{"Attribute", 1}, {"Primary", 3}});
  CHECK(fix.Size() == 9);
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
