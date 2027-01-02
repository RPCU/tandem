#include "tandem/company.hpp"

#include <doctest/doctest.h>

using namespace tandem;
using namespace tandem::story;

namespace {
// Our V at `ours`, the host at `host`, along a street.
CompanyAsk At(float host, float ours = 0) {
  return {.quest = true, .known = true, .host = {host, 0, 0}, .ours = {ours, 0, 0}};
}
} // namespace

TEST_CASE("company: with the host's quest from near, and while it lasts") {
  Company company;
  CHECK_FALSE(company.Update(At(200), 1).with);
  CHECK(company.Update(At(30), 2).with);
  CHECK(company.Update(At(200), 3).with); // it went: left behind is still with it
  auto over = At(200);
  over.quest = false;
  CHECK(company.Update(over, 10).with); // between two moments
  CHECK_FALSE(company.Update(over, 16).with);
  CHECK(company.Update(At(20), 17).with);
  CHECK(company.Update(At(2000), 18).with);                // its quest took it across the city
  CHECK_FALSE(Company{}.Update({.quest = true}, 40).with); // nowhere yet
}

TEST_CASE("company: in its quest by what holds the host, or by where it stands") {
  using namespace proto;
  CHECK_FALSE(InQuest({}));
  CHECK(InQuest({.tier = 2}));
  CHECK(InQuest({.ride = true, .place = 3000}));
  CHECK(InQuest({.kept = true, .holds = true, .place = 3000}));
  CHECK(InQuest({.flags = kStoryMoment | kStoryWatch, .place = 3000}));
  // At its objective with no sign at all (Clouds, the lift to Mikoshi's access).
  CHECK(InQuest({.place = 15}));
  CHECK_FALSE(InQuest({.place = 90}));
  // No time skip, no summons, no fast travel: for hours of free roam.
  for (const std::uint8_t flags : {kStoryMoment, kStoryNoFastTravel}) {
    CHECK(InQuest({.flags = flags}));
    CHECK(InQuest({.flags = flags, .kept = true, .place = 200}));
    CHECK_FALSE(InQuest({.flags = flags, .kept = true, .place = 900}));
  }
  // A call in the street keeps it from fast travel too.
  CHECK_FALSE(InQuest({.flags = kStoryNoFastTravel | kStoryInCall}));
}

TEST_CASE("company: left by a host that goes on elsewhere, found again there") {
  Company company;
  const auto free = [](float host, float ours = 0) {
    auto ask = At(host, ours);
    ask.quest = false;
    return ask;
  };
  SUBCASE("it stayed: brought there") {
    company.Update(At(5), 1);
    CHECK_FALSE(company.Update(free(1500), 60).with); // the drive: nobody's quest
    CHECK(company.Update(At(3000), 200).with);
    CHECK(company.Update(At(3000), 208.1f).fetch);
  }
  SUBCASE("it went on its own way") {
    company.Update(At(5), 1);
    company.Update(free(1500, 90), 60);
    CHECK_FALSE(company.Update(At(3000, 90), 200).with);
  }
  SUBCASE("long ago") {
    company.Update(At(5), 1);
    company.Update(free(1500), 60);
    CHECK_FALSE(company.Update(free(1500), 320).with);
    CHECK_FALSE(company.Update(At(3000), 330).with);
  }
}

TEST_CASE("company: one that walks off by itself is let go, and back in once near") {
  Company company;
  company.Update(At(5), 1);
  for (float gone = 10; gone <= 150; gone += 10) {
    const auto answer = company.Update(At(5, -gone), 2 + gone / 4);
    CHECK_FALSE(answer.fetch);
    CHECK(answer.with == (gone + 5 <= kCompanyNear));
    CHECK(answer.unseen == answer.with);
  }
  CHECK(company.Update(At(5, -20), 60).with);
  // Nor is it fetched up the stairs it climbed itself.
  CompanyAsk upstairs = At(5);
  company.Update(upstairs, 61);
  upstairs.ours = {20, 0, 8};
  for (float now = 62; now < 90; now += 1)
    CHECK_FALSE(company.Update(upstairs, now).fetch);
}

TEST_CASE("company: both go, the host farther: left behind") {
  Company company;
  company.Update(At(5), 1);
  CHECK_FALSE(company.Update(At(130, 40), 2).fetch);
  CHECK(company.Update(At(130, 40), 10.1f).fetch);
}

TEST_CASE("company: a convoy counts for neither; the one that turns off is let go") {
  Company company;
  company.Update(At(5), 1);
  float now = 1;
  for (float way = 0; way <= 2000; way += 10, now += 0.5f)
    CHECK(company.Update(At(way + 50, way), now).with);
  for (float back = 0; back <= 80; back += 10, now += 1)
    CHECK_FALSE(company.Update(At(2050, 2000 - back), now).fetch);
  CHECK_FALSE(company.Update(At(2050, 1900), now).with);
}

TEST_CASE("company: not there for anybody while the host is at peace") {
  Company company;
  auto ask = At(10);
  CHECK(company.Update(ask, 1).unseen);
  ask.fights = true;
  CHECK_FALSE(company.Update(ask, 2).unseen);
  ask.tier = 3; // a scene that holds the host is no fight of its, whoever hunts whom
  CHECK(company.Update(ask, 3).unseen);
  CHECK_FALSE(company.Update({.known = true, .host = {10, 0, 0}}, 30).unseen);
}

TEST_CASE("company: brought along past a shut door, to another floor, from afar") {
  Company company;
  SUBCASE("a door") {
    auto ask = At(5);
    ask.doors = {{8, 0.5f, 0}};
    CHECK_FALSE(company.Update(ask, 1).fetch); // the host is still here
    ask.host.x = 12.5f;
    CHECK_FALSE(company.Update(ask, 2).fetch);
    CHECK(company.Update(ask, 4.1f).fetch);
    CHECK_FALSE(company.Update(ask, 8).fetch); // under way: not asked twice
    CHECK_FALSE(company.Update(ask, 19).fetch);
    CHECK(company.Update(ask, 20).fetch); // it did not work: again
  }
  SUBCASE("no door of the story's in the way") {
    auto ask = At(5);
    company.Update(ask, 1);
    ask.host.x = 25;
    for (const proto::Vec3 door : {proto::Vec3{12, 6, 0}, {-1, 0, 0}, {12, 0, 8}, {30, 0, 0}}) {
      ask.doors = {door};
      for (float now = 2; now < 20; now += 0.5f)
        CHECK_FALSE(company.Update(ask, now).fetch);
    }
    ask.doors = {{12, 1, 0}}; // a side door of the corridor: each sees the other
    ask.sees = true;
    for (float now = 20; now < 40; now += 0.5f)
      CHECK_FALSE(company.Update(ask, now).fetch);
  }
  SUBCASE("a door by us, and the host gone round the corner") {
    auto ask = At(5);
    company.Update(ask, 1);
    ask.doors = {{0, 6, 0}};
    ask.host = {32, 0, 0};
    company.Update(ask, 2);
    CHECK_FALSE(company.Update(ask, 7).fetch);
    CHECK(company.Update(ask, 8.1f).fetch);
  }
  SUBCASE("stairs: our V has legs, and comes") {
    auto ask = At(5);
    company.Update(ask, 1);
    ask.host = {30, 0, 5};
    for (float now = 2; now < 20; now += 1)
      CHECK_FALSE(company.Update(ask, now).fetch);
    ask.ours.x = 8;
    CHECK_FALSE(company.Update(ask, 23).fetch);
    CHECK_FALSE(company.Update(ask, 40).fetch);
    CHECK(company.Update(ask, 43.1f).fetch);
  }
  SUBCASE("the host sits down in a scene: no lift") {
    auto ask = At(5);
    company.Update(ask, 1);
    ask.host.x = 100;
    ask.carried = true;
    CHECK_FALSE(company.Update(ask, 2).fetch);
    CHECK_FALSE(company.Update(ask, 4).fetch);
    CHECK(company.Update(ask, 12.1f).fetch);
  }
  SUBCASE("a lift that left") {
    auto ask = At(4);
    company.Update(ask, 1);
    ask.host.z = 39;
    ask.moving = true;
    CHECK_FALSE(company.Update(ask, 20).fetch); // once it stands
    ask.moving = false;
    CHECK_FALSE(company.Update(ask, 21).fetch);
    CHECK(company.Update(ask, 29.1f).fetch);
  }
  SUBCASE("far, unless our V fights or cannot go") {
    company.Update(At(4), 1);
    auto ask = At(100);
    ask.weFight = true;
    company.Update(ask, 2);
    CHECK_FALSE(company.Update(ask, 20).fetch);
    ask.weFight = false;
    ask.busy = true;
    CHECK_FALSE(company.Update(ask, 40).fetch);
    ask.busy = false;
    company.Update(ask, 41);
    CHECK(company.Update(ask, 49.1f).fetch);
  }
  SUBCASE("never one that was not with it") {
    auto ask = At(120);
    ask.doors = {{5, 0, 0}};
    for (float now = 1; now < 60; now += 1)
      CHECK_FALSE(company.Update(ask, now).fetch);
  }
}

TEST_CASE("company: a door shut between the two, not one of the room they stand in") {
  const proto::Vec3 ours{0, 0, 0}, host{9, 0, 0};
  CHECK(DoorBetween(host, ours, {1, 0, 0}));
  CHECK(DoorBetween(host, ours, {1, 1.5f, 1}));     // we stand aside of it
  CHECK_FALSE(DoorBetween(host, ours, {-1, 0, 0})); // behind us
  CHECK_FALSE(DoorBetween(host, ours, {0, 1, 0}));  // beside us
  CHECK_FALSE(DoorBetween(host, ours, {10, 0, 0})); // behind the host
  CHECK_FALSE(DoorBetween(host, ours, {4, 5, 0}));  // in the room's side wall
  CHECK_FALSE(DoorBetween(host, ours, {5, 30, 0}));
}

TEST_CASE("company: a guest hurts nobody but the host's enemies while it is at peace") {
  PeaceAsk ask{.quest = true, .tier = 1};
  CHECK(PeaceRefuses(ask));
  ask.hostile = true;
  CHECK_FALSE(PeaceRefuses(ask)); // a guard of the place it sneaks through
  ask.duel = true;
  CHECK(PeaceRefuses(ask)); // its opponent in the ring
  CHECK_FALSE(PeaceRefuses({.quest = true, .fights = true, .tier = 1}));
  CHECK(PeaceRefuses({.quest = true, .fights = true, .tier = 1, .quests = true}));
  CHECK_FALSE(PeaceRefuses({.tier = 1, .quests = true})); // the city
}

TEST_CASE("company: no wheel of a cab, a scene's ride or the quest's car") {
  CHECK(StoryWheel(2, false, false));
  CHECK(StoryWheel(3, false, true));
  CHECK(StoryWheel(0, true, false));
  CHECK_FALSE(StoryWheel(0, true, true));   // the host's own car, in its quest
  CHECK_FALSE(StoryWheel(0, false, false)); // a partner's, lent
}
