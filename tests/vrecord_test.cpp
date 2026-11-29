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

TEST_CASE("v record: its file, written and read back; a cut one is none") {
  Record record{.session = 0x1234abcd, .baseline = Base(), .now = Base(), .ledger = {"q 1 a b"}};
  record.now.money = -3; // read as written, sign and all
  record.now.items[{0xFFFFFFFFFFFFFFFFull, 0xFFFFFFFFu}] = 2;
  const auto text = Write(record);
  const auto back = Read(text);
  REQUIRE(back.has_value());
  CHECK(*back == record);
  // Cut short (a crash while writing): no record.
  CHECK_FALSE(Read(text.substr(0, text.size() / 2)).has_value());
  CHECK_FALSE(Read("").has_value());
  CHECK_FALSE(Read("tandem-vrecord 9\nend\n").has_value());
  CHECK_FALSE(Read("tandem-vrecord 1\nbase money x\nend\n").has_value());
  record.applied = true;
  CHECK(Read(Write(record))->applied);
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
  CHECK(other.Tick({.now = kHomeSettle, .pending = true, .playing = true}) == HomeAction::Held);
  CHECK(other.Tick({.now = 9, .pending = true, .playing = true}) == HomeAction::None);
  CHECK(other.Step() == HomeStep::Held);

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
