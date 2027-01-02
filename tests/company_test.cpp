#include "tandem/company.hpp"

#include <doctest/doctest.h>

using namespace tandem::story;

TEST_CASE("company: with the host's quest from near, let go past it or far on one's own") {
  Company company;
  CHECK_FALSE(company.Update({.quest = true, .metres = 200}, 1).with);
  CHECK(company.Update({.quest = true, .metres = 30}, 2).with);
  CHECK(company.Update({.quest = true, .metres = 200}, 3).with);
  CHECK(company.Update({.quest = false, .metres = 200}, 10).with); // between two moments
  CHECK_FALSE(company.Update({.quest = false, .metres = 20}, 16).with);
  CHECK(company.Update({.quest = true, .metres = 20}, 17).with);
  CHECK_FALSE(company.Update({.quest = true, .metres = 500}, 18).with);
}

TEST_CASE("company: not there for anybody while the host is at peace") {
  Company company;
  CHECK(company.Update({.quest = true, .metres = 10}, 1).unseen);
  CHECK_FALSE(company.Update({.quest = true, .fights = true, .metres = 10}, 2).unseen);
  // A scene that holds the host is no fight of its, whoever hunts whom.
  CHECK(company.Update({.quest = true, .fights = true, .tier = 3, .metres = 10}, 3).unseen);
  CHECK_FALSE(company.Update({.quest = false, .metres = 10}, 30).unseen);
}

TEST_CASE("company: brought along past a shut door, to another floor, from afar") {
  SUBCASE("a door") {
    Company company;
    CompanyAsk ask{.quest = true, .metres = 5, .shut = true};
    CHECK_FALSE(company.Update(ask, 1).fetch); // the host is still here
    ask.metres = 12;
    CHECK_FALSE(company.Update(ask, 2).fetch);
    CHECK(company.Update(ask, 4.1f).fetch);
    CHECK_FALSE(company.Update(ask, 8).fetch); // under way: not asked twice
    CHECK_FALSE(company.Update(ask, 19).fetch);
    CHECK(company.Update(ask, 20).fetch); // it did not work: again
  }
  SUBCASE("a lift that left") {
    Company company;
    CompanyAsk ask{.quest = true, .metres = 4};
    company.Update(ask, 1);
    ask.metres = 40;
    ask.up = 39;
    ask.moving = true;
    CHECK_FALSE(company.Update(ask, 20).fetch); // once it stands
    ask.moving = false;
    CHECK_FALSE(company.Update(ask, 21).fetch);
    CHECK(company.Update(ask, 29.1f).fetch);
  }
  SUBCASE("far, unless our V fights or cannot go") {
    Company company;
    CompanyAsk ask{.quest = true, .metres = 4};
    company.Update(ask, 1);
    ask.metres = 100;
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
    Company company;
    for (float now = 1; now < 60; now += 1)
      CHECK_FALSE(company.Update({.quest = true, .metres = 120, .shut = true}, now).fetch);
  }
}

TEST_CASE("company: a guest hurts nobody but the host's enemies while it is at peace") {
  CHECK(PeaceRefuses(true, false, 1, false));
  CHECK_FALSE(PeaceRefuses(true, false, 1, true));   // a guard of the place it sneaks through
  CHECK_FALSE(PeaceRefuses(true, true, 1, false));   // the host fights
  CHECK_FALSE(PeaceRefuses(false, false, 1, false)); // the city
}
