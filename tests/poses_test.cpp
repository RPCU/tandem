// V's first-person-only poses without the game (docs/architecture/fpp-poses.md):
// the run-time rule against the audit of the game's own data (research
// engine/story.md §13.183, docs/research/data/v-poses-2.50.tsv, written by
// tools/archive/poses.py), what a puppet then shows, and the spectator's
// reason (f).

#include "tandem/poses.hpp"
#include "tandem/story.hpp"

#include <doctest/doctest.h>

#include <array>
#include <cstdint>
#include <fstream>
#include <map>
#include <sstream>
#include <string>
#include <vector>

using namespace tandem;
using poses::Authored;
using poses::Show;

namespace {
// The puppets' body rigs, as the plugin reads them from a puppet's root
// component: player_{wa,ma}_tpp.ent animate the humanoid base rigs
// (base\characters\base_entities\woman_base\woman_base.rig, man_base.rig;
// their FNV-1a 64 path hashes; Probe.reds' MaleRig measured the man's).
constexpr std::uint64_t kWomanBase = 10037276762472186253ull;
constexpr std::uint64_t kManBase = 14264052059588999261ull;
// The first-person body's (player_{wa,ma}_fpp.ent): player_woman_skeleton.rig,
// player_man_skeleton.rig.
constexpr std::uint64_t kWomanFpp = 13436309421072981438ull;
constexpr std::uint64_t kManFpp = 7304775167351189356ull;

struct Row {
  std::string kind, gender, verdict, what, path;
  std::vector<std::uint64_t> rigs;
};

std::vector<Row> Audit() {
  std::ifstream file(TANDEM_SOURCE_DIR "/docs/research/data/v-poses-2.50.tsv");
  std::vector<Row> rows;
  std::string line;
  while (std::getline(file, line)) {
    if (line.empty() || line[0] == '#')
      continue;
    std::istringstream fields(line);
    Row row;
    std::string tiers, rigs;
    std::getline(fields, row.kind, '\t');
    std::getline(fields, row.gender, '\t');
    std::getline(fields, row.verdict, '\t');
    std::getline(fields, row.what, '\t');
    std::getline(fields, tiers, '\t');
    std::getline(fields, rigs, '\t');
    std::getline(fields, row.path, '\t');
    std::istringstream list(rigs);
    std::string hex;
    while (std::getline(list, hex, ','))
      if (!hex.empty())
        row.rigs.push_back(std::stoull(hex, nullptr, 16));
    rows.push_back(std::move(row));
  }
  return rows;
}
} // namespace

TEST_CASE("a workspot is authored for a body when one of its anim sets is for that body's rig") {
  // The wheelchair of q101_07c (the first person's two rigs only), the floor
  // of the same scene (the base rigs too).
  const std::array wheelchair{kManFpp, kWomanFpp};
  const std::array floor{kManBase, kWomanBase, kManFpp, kWomanFpp};
  CHECK(poses::ForRig(kWomanBase, wheelchair, true) == Authored::FirstPersonOnly);
  CHECK(poses::ForRig(kManBase, wheelchair, true) == Authored::FirstPersonOnly);
  CHECK(poses::ForRig(kWomanBase, floor, true) == Authored::ForBody);
  CHECK(poses::ForRig(kManBase, floor, true) == Authored::ForBody);
  // The first-person body itself: the wheelchair is its own.
  CHECK(poses::ForRig(kWomanFpp, wheelchair, true) == Authored::ForBody);
  // Unread data, or a puppet whose rig was not read: never "authored".
  CHECK(poses::ForRig(kWomanBase, floor, false) == Authored::Unread);
  CHECK(poses::ForRig(0, floor, true) == Authored::Unread);
  CHECK(poses::ForRig(kWomanBase, std::span<const std::uint64_t>{}, true) ==
        Authored::FirstPersonOnly);
}

TEST_CASE("the run-time rule agrees with the audit of every workspot V can be in") {
  const auto rows = Audit();
  REQUIRE(rows.size() > 100);
  std::map<std::string, int> seen;
  for (const auto &row : rows) {
    if (row.kind != "workspot" && row.kind != "scene-workspot")
      continue;
    if (row.verdict != "tpp" && row.verdict != "partial" && row.verdict != "fpp-only")
      continue;
    const auto body = row.gender == "wa" ? kWomanBase : kManBase;
    const auto authored = poses::ForRig(body, row.rigs, true);
    // "partial": a set for the base rig, some of the tree's animations not in
    // it (the workspot falls back to its own entries for the rest): a body.
    const auto expected = row.verdict == "fpp-only" ? Authored::FirstPersonOnly : Authored::ForBody;
    INFO(row.path, " ", row.gender, " ", row.verdict);
    CHECK(authored == expected);
    ++seen[row.verdict];
  }
  CHECK(seen["fpp-only"] > 0);
  CHECK(seen["tpp"] > 0);
  // The case that started it: the wheelchair, first person only, for both bodies.
  int wheelchairs = 0;
  for (const auto &row : rows)
    if (row.path.find("player__sit_wheelchair__sit_around__01.workspot") != std::string::npos &&
        row.kind == "workspot") {
      CHECK(poses::ForRig(row.gender == "wa" ? kWomanBase : kManBase, row.rigs, true) ==
            Authored::FirstPersonOnly);
      ++wheelchairs;
    }
  CHECK(wheelchairs == 2);
}

TEST_CASE("a puppet shows a workspot authored for it, hides one that is not, holds across a gap") {
  poses::PoseRule rule;
  std::uint64_t now = 1'000'000;
  poses::PoseInput in{.workspot = true, .spot = Authored::Unknown};
  // Loading: nothing known yet, its own animation.
  auto v = rule.Update(in, now);
  CHECK(v.show == Show::Body);
  CHECK_FALSE(v.firstPerson);
  // A bench authored for the puppet's rig: played on its own graph.
  in.spot = Authored::ForBody;
  v = rule.Update(in, now += 250'000);
  CHECK(v.show == Show::Workspot);
  // The wheelchair: hidden; the host's in a moment we share: watched.
  in.spot = Authored::FirstPersonOnly;
  in.shared = true;
  v = rule.Update(in, now += 250'000);
  CHECK(v.show == Show::Hidden);
  CHECK(v.firstPerson);
  CHECK(v.watch);
  // The next workspot loading: still the wheelchair's verdict.
  in.spot = Authored::Unknown;
  v = rule.Update(in, now += 250'000);
  CHECK(v.show == Show::Hidden);
  CHECK(v.watch);
  // Lying on the floor (authored) for a second, between two first-person
  // poses: held, no switch of the picture.
  in.spot = Authored::ForBody;
  v = rule.Update(in, now += 1'000'000);
  CHECK(v.show == Show::Hidden);
  CHECK(v.watch);
  in.spot = Authored::FirstPersonOnly;
  v = rule.Update(in, now += 250'000);
  CHECK(v.watch);
  // Up and free: held kPoseHoldUs, then its own body again.
  in.workspot = false;
  v = rule.Update(in, now += 250'000);
  CHECK(v.firstPerson);
  v = rule.Update(in, now += poses::kPoseHoldUs);
  CHECK_FALSE(v.firstPerson);
  CHECK(v.show == Show::Body);
  CHECK_FALSE(v.watch);
  // Not in a moment we share, or spectating off: hidden, never watched.
  in.workspot = true;
  in.spot = Authored::FirstPersonOnly;
  in.shared = false;
  v = rule.Update(in, now += 250'000);
  CHECK(v.show == Show::Hidden);
  CHECK_FALSE(v.watch);
  in.shared = true;
  in.spectate = false;
  CHECK_FALSE(rule.Update(in, now += 250'000).watch);
}

TEST_CASE("a conversation's first-person cinematic shows the body idle; unreadable data none") {
  poses::PoseRule rule;
  std::uint64_t now = 1'000'000;
  // Tier 4 (Tier4_FPPCinematic), no workspot: a conversation. Its own idle,
  // never hidden, never a forced watch (the user, 2026-11-28).
  poses::PoseInput in{.tier = 4, .scene = Authored::FirstPersonOnly, .shared = true};
  auto v = rule.Update(in, now);
  CHECK(v.show == Show::Idle);
  CHECK_FALSE(v.firstPerson);
  CHECK_FALSE(v.watch);
  CHECK_FALSE(v.unplayable);
  // Its player actor has a set for the puppet's rig: nothing plays it outside
  // the scene, said as such; idle all the same.
  in.scene = Authored::ForBody;
  v = rule.Update(in, now += 250'000);
  CHECK(v.show == Show::Idle);
  CHECK(v.unplayable);
  // Seated in a workspot authored for the puppet during the conversation:
  // the workspot, not the idle.
  in.workspot = true;
  in.spot = Authored::ForBody;
  v = rule.Update(in, now += 250'000);
  CHECK(v.show == Show::Workspot);
  // The wheelchair in it: hidden and watched (f), held 3 s after.
  in.spot = Authored::FirstPersonOnly;
  v = rule.Update(in, now += 250'000);
  CHECK(v.show == Show::Hidden);
  CHECK(v.watch);
  in.workspot = false;
  v = rule.Update(in, now += 250'000);
  CHECK(v.show == Show::Hidden);
  v = rule.Update(in, now += poses::kPoseHoldUs);
  CHECK(v.show == Show::Idle);
  // Tier 3 and below: its own body (the pose stream, its own graph).
  in.tier = 3;
  v = rule.Update(in, now += 250'000);
  CHECK(v.show == Show::Body);
  // ... unless its game says a scene's animation plays on its V (tier 3:
  // q105's dollhouse): first person only, idle, never unplayable.
  in.sceneAnim = true;
  in.scene = Authored::ForBody;
  v = rule.Update(in, now += 250'000);
  CHECK(v.show == Show::Idle);
  CHECK_FALSE(v.unplayable);
  CHECK_FALSE(v.firstPerson);
  // A workspot it sits in wins over the flag, as over the tier.
  in.workspot = true;
  in.spot = Authored::ForBody;
  v = rule.Update(in, now += 250'000);
  CHECK(v.show == Show::Workspot);
  in.workspot = false;
  in.sceneAnim = false;
  v = rule.Update(in, now += 250'000);
  CHECK(v.show == Show::Body);
  // A workspot whose data cannot be read, or a puppet whose rig cannot:
  // hidden, said as unread.
  in = {.workspot = true, .spot = Authored::Unread};
  v = rule.Update(in, now += poses::kPoseHoldUs);
  CHECK(v.show == Show::Hidden);
  CHECK(v.unread);
  in = {.workspot = true, .spot = Authored::ForBody, .rigKnown = false};
  v = rule.Update(in, now += 250'000);
  CHECK(v.unread);
}

TEST_CASE("a boss's grab: its V half is the first person's alone, the pose stream shows it") {
  // animal_boss_grab_player.workspot (melee.es' `grab` finisher, the animals'
  // boss and Sasquatch): sets for player_{man,woman}_skeleton.rig; man_base,
  // man_big, man_fat and woman_base listed with no anim set, which the
  // run-time read and the audit leave out (research combat.md §13.412).
  const std::array grab{kManFpp, kWomanFpp};
  CHECK(poses::ForRig(kWomanBase, grab, true) == Authored::FirstPersonOnly);
  CHECK(poses::ForRig(kManBase, grab, true) == Authored::FirstPersonOnly);
  int grabs = 0;
  for (const auto &row : Audit())
    if (row.path.find("0x511d8ea2cd40c016") != std::string::npos ||
        row.path.find("0x08055a033756aed9") != std::string::npos) {
      INFO(row.path, " ", row.gender);
      CHECK(row.verdict == "fpp-only");
      CHECK(poses::ForRig(row.gender == "wa" ? kWomanBase : kManBase, row.rigs, true) ==
            Authored::FirstPersonOnly);
      ++grabs;
    }
  CHECK(grabs == 4);

  poses::PoseRule rule;
  std::uint64_t now = 1'000'000;
  // Its game says the pair (kActivityPaired): the pose stream, never hidden,
  // never watched, whatever the workspot authors or whether it is read.
  poses::PoseInput in{.workspot = true, .spot = Authored::Unknown, .shared = true, .paired = true};
  auto v = rule.Update(in, now);
  CHECK(v.show == Show::Body);
  CHECK(v.paired);
  in.spot = Authored::FirstPersonOnly;
  v = rule.Update(in, now += 250'000);
  CHECK(v.show == Show::Body);
  CHECK_FALSE(v.firstPerson);
  CHECK_FALSE(v.watch);
  // Without the flag (a game of protocol 54): hidden, a first-person pose.
  in.paired = false;
  v = rule.Update(in, now += 250'000);
  CHECK(v.show == Show::Hidden);
  CHECK(v.firstPerson);
  // Paired again: shown at once, no hold of the hidden pose before it.
  in.paired = true;
  v = rule.Update(in, now += 250'000);
  CHECK(v.show == Show::Body);
  // Up after the pair: its own body, no hold after it.
  in = {};
  v = rule.Update(in, now += 250'000);
  CHECK(v.show == Show::Body);
  CHECK_FALSE(v.firstPerson);
  CHECK_FALSE(v.paired);
}

TEST_CASE("first-person poses: a workspot before the puppet's rig is known is not read yet") {
  poses::PoseRule rule;
  std::uint64_t now = 1'000'000;
  // The rig still looked for: nothing read, nothing hidden, nothing said.
  poses::PoseInput in{.workspot = true, .spot = Authored::Unknown, .rigKnown = false};
  auto v = rule.Update(in, now);
  CHECK(v.show == Show::Body);
  CHECK_FALSE(v.unread);
  CHECK_FALSE(v.firstPerson);
  // Found: the workspot read for it, played.
  in = {.workspot = true, .spot = Authored::ForBody};
  v = rule.Update(in, now += 250'000);
  CHECK(v.show == Show::Workspot);
  // Never found (given up): read against no rig, unreadable.
  poses::PoseRule lost;
  in = {.workspot = true, .spot = Authored::Unread, .rigKnown = false};
  v = lost.Update(in, now += 250'000);
  CHECK(v.show == Show::Hidden);
  CHECK(v.unread);
}

TEST_CASE("spectating (g): the player chooses the host's eyes in a conversation, and back") {
  using Change = story::Spectator::Change;
  using Why = story::Spectator::Why;
  story::SpectateInput in{.on = true,
                          .hostMoment = true,
                          .grouped = true,
                          .hostTier = 4,
                          .hostKnown = true,
                          .host = {0.f, 0.f, 0.f},
                          .guest = {3.f, 0.f, 0.f}};
  story::Spectator spectator;
  // A tier 4 conversation: played from our own V.
  CHECK(spectator.Update(in) == Change::None);
  CHECK_FALSE(spectator.Watching());
  in.chosen = true;
  CHECK(spectator.Update(in) == Change::Start);
  CHECK(spectator.Reason() == Why::Chosen);
  // A first-person-only pose in it names its own reason; over, the choice.
  in.hostPose = true;
  CHECK(spectator.Update(in) == Change::None);
  CHECK(spectator.Reason() == Why::Pose);
  in.hostPose = false;
  CHECK(spectator.Update(in) == Change::None);
  CHECK(spectator.Reason() == Why::Chosen);
  // Pressed again: our own V (the script clears its choice).
  CHECK(spectator.Leave() == Change::Stop);
  in.chosen = false;
  CHECK(spectator.Update(in) == Change::None);
  CHECK_FALSE(spectator.Watching());
  // Chosen again later in the same moment: watched again.
  in.chosen = true;
  CHECK(spectator.Update(in) == Change::Start);
  // The moment over: never.
  in.hostMoment = false;
  CHECK(spectator.Update(in) == Change::Stop);
}

TEST_CASE("spectating (f): a guest that shares the moment watches the host's first-person pose") {
  using Change = story::Spectator::Change;
  using Why = story::Spectator::Why;
  story::SpectateInput in{.on = true,
                          .hostMoment = true,
                          .grouped = true,
                          .hostTier = 3,
                          .hostKnown = true,
                          .host = {0.f, 0.f, 0.f},
                          .guest = {3.f, 0.f, 0.f}};
  story::Spectator spectator;
  CHECK(spectator.Update(in) == Change::None);
  CHECK(spectator.Shared());
  in.hostPose = true;
  CHECK(spectator.Update(in) == Change::Start);
  CHECK(spectator.Reason() == Why::Pose);
  // A cutscene in it is (a), the pose again (f) after it.
  in.hostWatch = true;
  in.hostTier = 5;
  CHECK(spectator.Update(in) == Change::None);
  CHECK(spectator.Reason() == Why::Cutscene);
  in.hostWatch = false;
  in.hostTier = 4;
  CHECK(spectator.Update(in) == Change::None);
  CHECK(spectator.Reason() == Why::Pose);
  // "Stop watching": declined until the pose is over.
  CHECK(spectator.Leave() == Change::Stop);
  CHECK(spectator.Update(in) == Change::None);
  in.hostPose = false;
  CHECK(spectator.Update(in) == Change::None);
  in.hostPose = true;
  CHECK(spectator.Update(in) == Change::Start);
  // Not a moment we share (we never stood in it): never watched.
  story::Spectator far;
  in.guest = {200.f, 0.f, 0.f};
  CHECK(far.Update(in) == Change::None);
  CHECK_FALSE(far.Watching());
  // A private scene: never.
  in.guest = {3.f, 0.f, 0.f};
  in.hostPrivate = true;
  CHECK(story::Spectator{}.Update(in) == Change::None);
}
