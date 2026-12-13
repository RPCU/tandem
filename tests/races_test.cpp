// Street races' rules without the game (docs/architecture/activities.md,
// "Races"): the standings, a track's checkpoints, the route, what is said,
// who is paid, the HUD's list.

#include "tandem/races.hpp"

#include <doctest/doctest.h>

#include <vector>

using namespace tandem;
using races::Point;
using races::Racer;
using races::Track;

TEST_CASE(
    "races: the standings: finished by time, then checkpoints and who got there first, out last") {
  const Racer done{.who = 3, .checkpoint = 5, .at = 90.0f, .finished = true};
  const Racer faster{.who = 4, .checkpoint = 5, .at = 80.0f, .finished = true};
  const Racer ahead{.who = 2, .checkpoint = 4, .at = 70.0f};
  const Racer behind{.who = 1, .checkpoint = 3, .at = 50.0f};
  const Racer sooner{.who = 5, .checkpoint = 3, .at = 40.0f};
  const Racer out{.who = 6, .checkpoint = 5, .at = 10.0f, .finished = true, .out = true};
  CHECK(races::Ahead(faster, done));
  CHECK(races::Ahead(done, ahead));
  CHECK(races::Ahead(ahead, behind));
  CHECK(races::Ahead(sooner, behind));
  CHECK(races::Ahead(behind, out));
  CHECK_FALSE(races::Ahead(out, behind));
  // A tie: the lower id.
  const Racer twin{.who = 9, .checkpoint = 3, .at = 50.0f};
  CHECK(races::Ahead(behind, twin));
  CHECK_FALSE(races::Ahead(twin, behind));
  const std::vector<Racer> all{behind, out, done, sooner, faster, ahead};
  const auto order = races::Order(all);
  CHECK(order == std::vector<std::int32_t>{4, 2, 5, 3, 0, 1});
  CHECK(races::Order({}).empty());
  CHECK(races::FirstNpc(std::vector<std::uint32_t>{2, races::kNpcBit | 1, races::kNpcBit | 2},
                        std::vector<std::int32_t>{1, 3, 2}) == 2);
  CHECK(races::FirstNpc(std::vector<std::uint32_t>{2}, std::vector<std::int32_t>{1}) ==
        races::kNoPlace);
}

TEST_CASE("races: a checkpoint is passed where the track goes within 25 m, at the time it did") {
  CHECK(races::Through({0, 0, 0}, {10, 0, 0}, {5, 3, 0}, 25.0f) == 0.5f);
  CHECK(races::Through({0, 0, 0}, {10, 0, 0}, {5, 30, 0}, 25.0f) == -1.0f);
  CHECK(races::Through({0, 0, 0}, {10, 0, 0}, {-5, 0, 0}, 25.0f) == 0.0f);
  CHECK(races::Through({0, 0, 0}, {0, 0, 0}, {1, 0, 0}, 25.0f) == 0.0f); // no length
  const std::vector<Point> trail{{0, 0, 0}, {100, 0, 0}, {200, 0, 0}, {300, 0, 0}};
  const std::vector<float> times{0.0f, 1.0f, 2.0f, 3.0f};
  const std::vector<Point> points{{50, 0, 0}, {250, 0, 0}};
  auto t = races::Credit({.from = 1, .scanned = 1, .known = -1}, trail, times, points, 2);
  CHECK(t.checkpoint == 2);
  CHECK(t.at == doctest::Approx(2.5f));
  CHECK(t.from == 3);
  CHECK(t.finished);
  CHECK(t.known == 2);
  // Half the track: one checkpoint, looked at again from the last sample.
  const std::vector<Point> half{{0, 0, 0}, {100, 0, 0}};
  t = races::Credit({.from = 1, .scanned = 1, .known = -1}, half, times, points, 2);
  CHECK(t.checkpoint == 1);
  CHECK(t.at == doctest::Approx(0.5f));
  CHECK(t.scanned == 1);
  CHECK_FALSE(t.finished);
  // Count unknown (0): never finished by count.
  t = races::Credit({.from = 1, .scanned = 1, .known = -1}, trail, times, points, 0);
  CHECK(t.checkpoint == 2);
  CHECK_FALSE(t.finished);
  // Finished already: as it was.
  const Track done{.checkpoint = 7, .at = 1.0f, .finished = true};
  t = races::Credit(done, trail, times, points, 2);
  CHECK(t.checkpoint == 7);
  // A point named later: looked for again from its last crossing.
  const std::vector<Point> more{{50, 0, 0}, {250, 0, 0}, {280, 0, 0}};
  t = races::Credit({.checkpoint = 2, .at = 2.5f, .from = 3, .scanned = 3, .known = 2}, trail,
                    times, more, 3);
  CHECK(t.checkpoint == 3);
  CHECK(t.finished);
  CHECK(races::Finishes(3, 3));
  CHECK_FALSE(races::Finishes(0, 3));
  CHECK_FALSE(races::Finishes(3, 2));
}

TEST_CASE("races: the route: as many pins as the count, one by the start dropped, laps repeated") {
  using V = std::vector<std::int32_t>;
  CHECK(races::FitRoute(std::vector<float>{100, 200, 300}, 3) == V{0, 1, 2});
  // One more, by the start line: dropped.
  CHECK(races::FitRoute(std::vector<float>{100, 10, 200, 300}, 3) == V{0, 2, 3});
  // One more, none by the start: no route.
  CHECK(races::FitRoute(std::vector<float>{100, 60, 200, 300}, 3).empty());
  // Laps.
  CHECK(races::FitRoute(std::vector<float>{100, 200}, 6) == V{0, 1, 0, 1, 0, 1});
  CHECK(races::FitRoute(std::vector<float>{100, 200}, 5).empty());
  CHECK(races::FitRoute(std::vector<float>{100}, 3).empty());
  // The first far away, none, too many.
  CHECK(races::FitRoute(std::vector<float>{3001, 200, 300}, 3).empty());
  CHECK(races::FitRoute(std::vector<float>{}, 3).empty());
  CHECK(races::FitRoute(std::vector<float>{1, 2}, 0).empty());
  CHECK(races::FitRoute(std::vector<float>(65, 1.0f), 65).empty());
}

TEST_CASE("races: what the starter says, and when") {
  CHECK(races::AtAgo(10.0f, 2.0f, 0.0f) == 8.0f);
  CHECK(races::AtAgo(10.0f, -1.0f, 10.0f) == 10.0f);
  CHECK(races::AtAgo(10.0f, -1.0f, 0.0f) == 0.0f);
  CHECK(races::ProgressChanged(2, false, 3, false));
  CHECK(races::ProgressChanged(2, false, 2, true));
  CHECK_FALSE(races::ProgressChanged(2, false, 2, false));
  CHECK(races::StandingsWanted(false, 1));
  CHECK(races::StandingsWanted(true, 0));
  CHECK_FALSE(races::StandingsWanted(false, 0));
  CHECK(races::BoardSay(true, true, 10.0f, 10.0f));
  CHECK_FALSE(races::BoardSay(false, true, 10.0f, 12.9f));
  CHECK(races::BoardSay(false, true, 10.0f, 13.0f));
  CHECK_FALSE(races::BoardSay(false, false, 10.0f, 10.4f));
  CHECK(races::BoardSay(false, false, 10.0f, 10.5f));
  CHECK(races::RacerFlags(true, true) == 3);
  CHECK(races::RacerFlags(false, true) == 2);
  CHECK(races::RacerAgo(4.0f, 10.0f) == 6.0f);
  CHECK(races::RacerAgo(12.0f, 10.0f) == 0.0f);
  CHECK(races::RacerAgo(0.0f, 10.0f) == -1.0f);
  CHECK(races::TheirsKind(2));
  CHECK(races::TheirsKind(4));
  CHECK_FALSE(races::TheirsKind(3));
}

TEST_CASE(
    "races: ours: begun unheard, gone, checkpoints, the route, quiet partners, over, rewards") {
  CHECK(races::BegunUnheard(true, false, 0));
  CHECK(races::BegunUnheard(true, false, 3));
  CHECK_FALSE(races::BegunUnheard(true, true, 0));
  CHECK_FALSE(races::BegunUnheard(true, false, 2));
  CHECK_FALSE(races::BegunUnheard(false, false, 0));
  CHECK(races::RaceGone(false, 2, 10.0f, 5.0f, 0.0f, 13.1f));
  CHECK_FALSE(races::RaceGone(false, 2, 10.0f, 5.0f, 0.0f, 13.0f));
  CHECK_FALSE(races::RaceGone(true, 2, 10.0f, 5.0f, 0.0f, 20.0f));
  CHECK_FALSE(races::RaceGone(false, 1, 10.0f, 5.0f, 0.0f, 20.0f));
  CHECK_FALSE(races::RaceGone(false, 2, 0.0f, 0.0f, 0.0f, 20.0f));
  CHECK_FALSE(races::RaceGone(false, 2, 4.0f, 5.0f, 0.0f, 20.0f)); // seen before this run
  CHECK_FALSE(races::RaceGone(false, 2, 10.0f, 5.0f, 12.0f, 20.0f));
  CHECK(races::CheckpointPassed(3, 2, 2));
  CHECK_FALSE(races::CheckpointPassed(2, 2, 2));
  CHECK_FALSE(races::CheckpointPassed(3, 2, 1));
  CHECK(races::RouteLook(0, 0, 1.0f, 3.0f));
  CHECK_FALSE(races::RouteLook(0, 0, 1.0f, 2.9f));
  CHECK_FALSE(races::RouteLook(5, 0, 1.0f, 3.0f));
  CHECK_FALSE(races::RouteLook(0, 1, 1.0f, 3.0f));
  CHECK(races::GoneQuiet(2, 3, 1, false, false, 1.0f, 16.1f));
  CHECK_FALSE(races::GoneQuiet(2, 3, 1, false, false, 1.0f, 16.0f));
  CHECK_FALSE(races::GoneQuiet(1, 3, 1, false, false, 1.0f, 30.0f));
  CHECK_FALSE(races::GoneQuiet(2, 1, 1, false, false, 1.0f, 30.0f));
  CHECK_FALSE(races::GoneQuiet(2, races::kNpcBit | 1, 1, false, false, 1.0f, 30.0f));
  CHECK_FALSE(races::GoneQuiet(2, 3, 1, true, false, 1.0f, 30.0f));
  CHECK_FALSE(races::GoneQuiet(2, 3, 1, false, true, 1.0f, 30.0f));
  CHECK(races::InfoDue(1.0f, 3.0f));
  CHECK_FALSE(races::InfoDue(1.0f, 2.9f));
  CHECK(races::RaceOver(10.0f, true, 11.0f));
  CHECK(races::RaceOver(10.0f, false, 70.1f));
  CHECK_FALSE(races::RaceOver(10.0f, false, 70.0f));
  CHECK_FALSE(races::RaceOver(0.0f, true, 11.0f));
  CHECK(races::RewardFresh(2, 0.0f, 5.0f));
  CHECK(races::RewardFresh(3, 10.0f, 99.9f));
  CHECK_FALSE(races::RewardFresh(3, 10.0f, 100.0f));
  CHECK_FALSE(races::RewardFresh(1, 0.0f, 5.0f));
  CHECK(races::RewardsChanged(2, 0));
  CHECK_FALSE(races::RewardsChanged(2, 2));
  CHECK_FALSE(races::RewardsChanged(0, 2));
  CHECK(races::PaysJoiner(3, 1, true, 1, 2));
  CHECK_FALSE(races::PaysJoiner(3, 1, true, 2, 2)); // behind an NPC racer
  CHECK_FALSE(races::PaysJoiner(1, 1, true, 1, 2)); // ourselves
  CHECK_FALSE(races::PaysJoiner(races::kNpcBit | 1, 1, true, 1, 2));
  CHECK_FALSE(races::PaysJoiner(3, 1, false, 1, 2));
}

TEST_CASE("races: theirs: one starter at a time, the start, our own rewards; the HUD's list") {
  CHECK(races::OtherStarter(2, 3));
  CHECK_FALSE(races::OtherStarter(2, 2));
  CHECK_FALSE(races::OtherStarter(0, 3));
  CHECK(races::GoHeard(2, 1));
  CHECK_FALSE(races::GoHeard(2, 2));
  CHECK_FALSE(races::GoHeard(1, 0));
  CHECK(races::GoFor(3) == 1);
  CHECK(races::GoFor(1) == 2);
  CHECK(races::GoFor(2) == 2);
  CHECK(races::GoFor(0) == 0);
  CHECK(races::GoFor(4) == 0);
  CHECK(races::OwnPayDue(false, 3));
  CHECK(races::OwnPayDue(false, 4));
  CHECK_FALSE(races::OwnPayDue(true, 3));
  CHECK_FALSE(races::OwnPayDue(false, 2));
  CHECK(races::OwnWon(true, 1, 2));
  CHECK_FALSE(races::OwnWon(true, 2, 2));
  CHECK(races::OwnWon(true, 1, races::kNoPlace));
  CHECK_FALSE(races::OwnWon(true, 2, races::kNoPlace));
  CHECK_FALSE(races::OwnWon(false, 1, 2));
  CHECK(races::StandingsShown(2, 10.0f, 29.9f));
  CHECK_FALSE(races::StandingsShown(2, 10.0f, 30.0f));
  CHECK_FALSE(races::StandingsShown(1, 10.0f, 11.0f));
  CHECK_FALSE(races::StandingsShown(2, 10.0f, 9.0f));
  CHECK(races::MayJoin(false, 0, false));
  CHECK(races::MayJoin(false, 2, false));
  CHECK_FALSE(races::MayJoin(true, 0, false));  // down
  CHECK_FALSE(races::MayJoin(false, 3, false)); // in a scene
  CHECK_FALSE(races::MayJoin(false, 0, true));  // seated in a partner's scene ride
  CHECK(races::OursShown(2, 5.0f, 5.0f));
  CHECK(races::OursShown(3, 5.0f, 5.0f));
  CHECK_FALSE(races::OursShown(4, 5.0f, 5.0f));
  CHECK_FALSE(races::OursShown(2, 5.0f, 6.0f));
  CHECK(races::RacerState(true, true, 5.0f) == 0);
  CHECK(races::RacerState(false, true, 5.0f) == 1);
  CHECK(races::RacerState(false, true, 0.0f) == 2);
  CHECK(races::RacerState(false, false, 5.0f) == 2);
}

TEST_CASE("races: ours each tick: the racing system seen, gone without its end, a point kept") {
  CHECK(races::SeenRunning(true, 3.0f, 9.0f) == 9.0f);
  CHECK(races::SeenRunning(false, 3.0f, 9.0f) == 3.0f);
  CHECK(races::GoneStep(false, true, 5, 5) == races::Gone::Keep);
  CHECK(races::GoneStep(true, true, 5, 0) == races::Gone::Finish);
  CHECK(races::GoneStep(true, false, 5, 5) == races::Gone::Finish); // every checkpoint passed
  CHECK(races::GoneStep(true, false, 5, 4) == races::Gone::Leave);
  CHECK(races::GoneStep(true, false, 0, 4) == races::Gone::Leave); // no count known
  CHECK(races::KeepsPoint(63));
  CHECK_FALSE(races::KeepsPoint(64));
}

TEST_CASE(
    "races: theirs: a starter's word followed, its countdown, out of our car, our progress said") {
  // Not its starter's own word; another starter while we follow one.
  CHECK(races::InfoStep(5, 6, 0, 1, 0, 1) == races::Info::Ignore);
  CHECK(races::InfoStep(5, 5, 7, 1, 1, 1) == races::Info::Ignore);
  // New to us: followed, unless already over.
  CHECK(races::InfoStep(5, 5, 0, 1, 0, 1) == races::Info::Fresh);
  CHECK(races::InfoStep(5, 5, 0, 1, 0, 2) == races::Info::Fresh);
  CHECK(races::InfoStep(5, 5, 0, 1, 0, 3) == races::Info::Ignore);
  CHECK(races::InfoStep(5, 5, 5, 2, 1, 4) == races::Info::Ignore); // its next race, over
  CHECK(races::InfoStep(5, 5, 5, 2, 1, 1) == races::Info::Fresh);
  // The one we follow, whatever its phase.
  CHECK(races::InfoStep(5, 5, 5, 1, 1, 2) == races::Info::Known);
  CHECK(races::InfoStep(5, 5, 5, 1, 1, 4) == races::Info::Known);
  CHECK(races::CountdownHeard(1, false));
  CHECK_FALSE(races::CountdownHeard(1, true));
  CHECK_FALSE(races::CountdownHeard(0, false));
  CHECK_FALSE(races::InfoEnded(2));
  CHECK(races::InfoEnded(3));
  CHECK(races::InfoEnded(4));
  CHECK(races::CarOutStep(true, 2, false, 5.0f, 20.0f) == races::CarOut::In);
  CHECK(races::CarOutStep(false, 1, false, 5.0f, 20.0f) == races::CarOut::In);
  CHECK(races::CarOutStep(false, 2, true, 5.0f, 20.0f) == races::CarOut::In);
  CHECK(races::CarOutStep(false, 2, false, 0.0f, 20.0f) == races::CarOut::Since);
  CHECK(races::CarOutStep(false, 2, false, 10.0f, 20.0f) == races::CarOut::Waiting);
  CHECK(races::CarOutStep(false, 2, false, 10.0f, 20.1f) == races::CarOut::Left);
  CHECK(races::ProgressDue(2, 1, false, false, 9.0f, 10.0f));
  CHECK(races::ProgressDue(2, 2, true, false, 9.0f, 10.0f));
  CHECK(races::ProgressDue(2, 2, false, false, 8.0f, 10.0f));
  CHECK_FALSE(races::ProgressDue(2, 2, false, false, 8.5f, 10.0f));
}
