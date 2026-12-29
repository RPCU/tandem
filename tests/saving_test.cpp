// Our saves now (core/include/tandem/progress.hpp; System.reds asks them):
// when saving is locked, what a session left, why a save cannot be made.

#include "tandem/progress.hpp"

#include <doctest/doctest.h>

#include <string_view>
#include <vector>

using namespace tandem;

TEST_CASE("saving: locked for the pilot, our V down, a guest in a session, our world not back, the "
          "host's difficulty") {
  // savingLocked(pilot, leftDown, down, inGame, you, host, cleaning, followsHost)
  CHECK_FALSE(progress::SavingLocked(false, false, false, false, 0, false, false, false));
  CHECK(progress::SavingLocked(true, false, false, false, 0, false, false, false));
  CHECK(progress::SavingLocked(false, true, false, false, 0, false, false, false));
  CHECK(progress::SavingLocked(false, false, true, false, 0, false, false, false));
  CHECK(progress::SavingLocked(false, false, false, true, 2, false, false, false));
  CHECK_FALSE(progress::SavingLocked(false, false, false, true, 1, true, false, false)); // the host
  CHECK_FALSE(progress::SavingLocked(false, false, false, true, 0, false, false, false));
  CHECK(progress::SavingLocked(false, false, false, false, 0, false, true, false));
  CHECK(progress::SavingLocked(false, false, false, false, 0, false, false, true));
}

TEST_CASE("saving: what a session left adds its bits to the story's") {
  using namespace progress;
  CHECK(LeftOver(0, false, 0, 0, 0, 0, 0, false, false, false, false) == 0);
  CHECK(LeftOver(kLeftStory | kLeftHolds, false, 0, 0, 0, 0, 0, false, false, false, false) ==
        (kLeftStory | kLeftHolds));
  CHECK(LeftOver(0, true, 0, 0, 0, 0, 0, false, false, false, false) == kLeftDifficulty);
  CHECK(LeftOver(0, false, 1, 0, 0, 0, 0, false, false, false, false) == kLeftBodies);
  CHECK(LeftOver(0, false, 0, 1, 0, 0, 0, false, false, false, false) == kLeftBodies);
  CHECK(LeftOver(0, false, 0, 0, 3, 0, 0, false, false, false, false) == kLeftBodies);
  CHECK(LeftOver(0, false, 0, 0, 0, 2, 0, false, false, false, false) == kLeftLevels);
  CHECK(LeftOver(0, false, 0, 0, 0, 0, 1, false, false, false, false) == kLeftLevels);
  CHECK(LeftOver(0, false, 0, 0, 0, 0, 0, true, false, false, false) == kLeftWorld);
  CHECK(LeftOver(0, false, 0, 0, 0, 0, 0, false, true, false, false) == kLeftWorld);
  CHECK(LeftOver(0, false, 0, 0, 0, 0, 0, false, false, true, false) == kLeftDown);
  CHECK(LeftOver(0, false, 0, 0, 0, 0, 0, false, false, false, true) == kLeftDown);
  CHECK(LeftOver(kLeftStory, true, 1, 1, 1, 1, 1, true, true, true, true) ==
        (kLeftStory | kLeftDifficulty | kLeftBodies | kLeftLevels | kLeftWorld | kLeftDown));
}

// The tester's log of 2026-12-27: out of a session as a guest, hosting 0.3 s
// later, a player and our own NPCs shared with it were counted as left behind.
TEST_CASE("saving: hosting already, only what the session before left counts") {
  using namespace progress;
  const auto hosting = [](std::uint32_t story, std::int32_t leaving, std::int32_t before) {
    return LeftOver(story, false, 1, leaving, 12, 3, 2, true, true, false, true, true, before);
  };
  CHECK(hosting(0, 0, 0) == 0);
  CHECK(hosting(0, 2, 0) == 0); // the new session's own guest leaves
  // A body of the session before is still there, or its story, or its difficulty.
  CHECK(hosting(0, 2, 1) == kLeftBodies);
  CHECK(hosting(kLeftStory, 0, 0) == kLeftStory);
  CHECK(LeftOver(0, true, 1, 0, 1, 0, 0, false, false, true, false, true, 0) ==
        (kLeftDifficulty | kLeftDown));
}

TEST_CASE(
    "saving: why a save cannot be made: our world, our V down, the pilot, then the game's locks") {
  using V = std::vector<std::string_view>;
  const V none{};
  CHECK(progress::SaveBlocker(false, false, false, false, none) == progress::Blocker::None);
  CHECK(progress::SaveBlocker(true, true, true, true, none) == progress::Blocker::Dirty);
  CHECK(progress::SaveBlocker(false, true, false, true, none) == progress::Blocker::Down);
  CHECK(progress::SaveBlocker(false, false, true, false, none) == progress::Blocker::Down);
  CHECK(progress::SaveBlocker(false, false, false, true, none) == progress::Blocker::Other);
  // Ours (Script) and none are not counted.
  CHECK(progress::SaveBlocker(false, false, false, false, V{"Script", "Nothing"}) ==
        progress::Blocker::None);
  CHECK(progress::SaveBlocker(false, false, false, false, V{"Scene"}) == progress::Blocker::Scene);
  CHECK(progress::SaveBlocker(false, false, false, false, V{"Quest"}) == progress::Blocker::Scene);
  CHECK(progress::SaveBlocker(false, false, false, false, V{"Tier"}) == progress::Blocker::Scene);
  CHECK(progress::SaveBlocker(false, false, false, false, V{"Boundary"}) ==
        progress::Blocker::Other);
  // A scene's wins over another's; combat over both.
  CHECK(progress::SaveBlocker(false, false, false, false, V{"Boundary", "Scene"}) ==
        progress::Blocker::Scene);
  CHECK(progress::SaveBlocker(false, false, false, false, V{"Scene", "Boundary"}) ==
        progress::Blocker::Scene);
  CHECK(progress::SaveBlocker(false, false, false, false, V{"Scene", "Combat"}) ==
        progress::Blocker::Combat);
}

TEST_CASE(
    "saves' tick: the exit owes a save while a guest, the leave steps under way, or one owed") {
  using progress::LeaveStep;
  CHECK(progress::ExitOwes(true, LeaveStep::Solo, false));
  CHECK_FALSE(progress::ExitOwes(false, LeaveStep::Solo, false));
  CHECK_FALSE(progress::ExitOwes(false, LeaveStep::Session, false));
  CHECK(progress::ExitOwes(false, LeaveStep::Cleaning, false));
  CHECK(progress::ExitOwes(false, LeaveStep::Waiting, false));
  CHECK(progress::ExitOwes(false, LeaveStep::Saving, false));
  // The load of the save is asked: nothing is owed by then.
  CHECK_FALSE(progress::ExitOwes(false, LeaveStep::Loading, false));
  CHECK(progress::ExitOwes(false, LeaveStep::Dirty, false));
  CHECK(progress::ExitOwes(false, LeaveStep::Solo, true));
}

TEST_CASE("saves' tick: the offer ends, a session again, idle ticks, the game's locks asked") {
  using progress::LeaveStep;
  CHECK_FALSE(progress::OfferEnds(false, true, 10.f, 5.f));
  CHECK(progress::OfferEnds(true, true, 1.f, 5.f));
  CHECK(progress::OfferEnds(true, false, 5.5f, 5.f));
  CHECK_FALSE(progress::OfferEnds(true, false, 5.f, 5.f));

  CHECK(progress::SessionAgain(true, LeaveStep::Solo));
  CHECK(progress::SessionAgain(true, LeaveStep::Cleaning));
  CHECK_FALSE(progress::SessionAgain(true, LeaveStep::Session));
  CHECK_FALSE(progress::SessionAgain(false, LeaveStep::Cleaning));

  CHECK(progress::SavesIdle(false, LeaveStep::Solo, 0));
  CHECK(progress::SavesIdle(false, LeaveStep::Loading, 0));
  CHECK(progress::SavesIdle(false, LeaveStep::Dirty, 0));
  CHECK_FALSE(progress::SavesIdle(false, LeaveStep::Solo, 1));
  CHECK_FALSE(progress::SavesIdle(false, LeaveStep::Cleaning, 0));
  CHECK_FALSE(progress::SavesIdle(false, LeaveStep::Waiting, 0));
  CHECK_FALSE(progress::SavesIdle(true, LeaveStep::Solo, 0));

  CHECK(progress::SayLeft(0, 0, false));
  CHECK_FALSE(progress::SayLeft(5, 5, true));
  CHECK(progress::SayLeft(4, 5, true));

  CHECK(progress::AsksGameLocks(false, LeaveStep::Waiting));
  CHECK_FALSE(progress::AsksGameLocks(false, LeaveStep::Cleaning));
  CHECK_FALSE(progress::AsksGameLocks(true, LeaveStep::Waiting));
}

TEST_CASE("saves' tick: the offer after clean, each action's notice, the checkpoint's period") {
  using progress::LeaveAction;
  using progress::LeaveNotice;
  using progress::LeaveStep;
  CHECK(progress::OffersSave(false, progress::LeaveMode::Stay));
  CHECK_FALSE(progress::OffersSave(true, progress::LeaveMode::Stay));
  CHECK_FALSE(progress::OffersSave(false, progress::LeaveMode::Save));

  // The trip home needs a save of our own world on disk. A world loaded for
  // the join is one only when the game has a checkpoint of its playthrough:
  // a new V made for the join has none.
  CHECK(progress::OwnSaveOnDisk(true, 0, true, false, true));
  CHECK_FALSE(progress::OwnSaveOnDisk(true, 0, true, false, false));
  // A join from in game: by its save's word alone.
  CHECK(progress::OwnSaveOnDisk(true, 1, false, false, false));
  CHECK_FALSE(progress::OwnSaveOnDisk(true, 0, false, false, true));
  CHECK_FALSE(progress::OwnSaveOnDisk(true, -1, false, false, true));
  // A test game never saves: its disk is its own world.
  CHECK(progress::OwnSaveOnDisk(false, 0, false, false, false));
  // A world loaded inside the session: that save is on disk, as a menu
  // join's (its playthrough's checkpoint).
  CHECK(progress::OwnSaveOnDisk(true, 0, false, true, true));
  CHECK_FALSE(progress::OwnSaveOnDisk(true, 0, false, true, false));

  // A guest's load inside the session: its bags of the world before are
  // real only when the loaded V is given the record they left.
  CHECK(progress::OwnBagsReal(true, "vrecord-5.txt", "vrecord-5.txt"));
  // Another save loaded (the record held: nothing given).
  CHECK_FALSE(progress::OwnBagsReal(false, "", "vrecord-5.txt"));
  // An earlier session's record given: its V had the items back.
  CHECK_FALSE(progress::OwnBagsReal(true, "vrecord-3.txt", "vrecord-5.txt"));
  // host_world off, or no record in force: the pack is a save's.
  CHECK_FALSE(progress::OwnBagsReal(true, "vrecord-5.txt", ""));
  CHECK_FALSE(progress::OwnBagsReal(false, "", ""));

  CHECK(progress::NoticeOf(LeaveAction::SaveFailed, false, 0) == LeaveNotice::Failed);
  CHECK(progress::NoticeOf(LeaveAction::SaveFailed, true, 0) == LeaveNotice::None);
  CHECK(progress::NoticeOf(LeaveAction::GaveUp, false, 0) == LeaveNotice::WhenYouCan);
  CHECK(progress::NoticeOf(LeaveAction::GaveUp, true, 0) == LeaveNotice::None);
  CHECK(progress::NoticeOf(LeaveAction::Dirty, true, progress::kLeftBodies) ==
        LeaveNotice::NotRestored);
  // The story alone says its own (Story.reds GuestLeave).
  CHECK(progress::NoticeOf(LeaveAction::Dirty, false, progress::kLeftStory) == LeaveNotice::None);
  CHECK(
      progress::NoticeOf(LeaveAction::Dirty, false, progress::kLeftStory | progress::kLeftHolds) ==
      LeaveNotice::NotRestored);
  CHECK(progress::NoticeOf(LeaveAction::Saved, false, 0) == LeaveNotice::None);

  CHECK_FALSE(progress::CheckpointDue(0, false, LeaveStep::Session, true, 1000.f, 0.f));
  CHECK_FALSE(progress::CheckpointDue(5, true, LeaveStep::Session, true, 1000.f, 0.f));
  CHECK_FALSE(progress::CheckpointDue(5, false, LeaveStep::Cleaning, true, 1000.f, 0.f));
  CHECK_FALSE(progress::CheckpointDue(5, false, LeaveStep::Session, false, 1000.f, 0.f));
  CHECK_FALSE(progress::CheckpointDue(5, false, LeaveStep::Session, true, 299.f, 0.f));
  CHECK(progress::CheckpointDue(5, false, LeaveStep::Session, true, 300.f, 0.f));
  CHECK(progress::CheckpointDue(5, false, LeaveStep::Session, true, 400.f, 50.f));
}

TEST_CASE("a guest's save in a session: only a guest's is ours; the host and a player alone save "
          "the game's way") {
  CHECK(progress::SaveIsOurs(2, false));
  CHECK_FALSE(progress::SaveIsOurs(1, true));  // the host
  CHECK_FALSE(progress::SaveIsOurs(0, false)); // alone, or out of the session (the leave's locks)
  CHECK_FALSE(progress::SaveIsOurs(0, true));
}

TEST_CASE("a join waits for the save of our own world, a bounded time") {
  using progress::HomeStep;
  using progress::JoinHold;
  using progress::JoinHoldOf;
  using progress::LockLasts;
  CHECK_FALSE(LockLasts("LoadingScreen"));
  CHECK_FALSE(LockLasts("PlayerStateMachine"));
  CHECK_FALSE(LockLasts("Script"));
  for (const auto *lock : {"Combat", "Scene", "Quest", "Tier", "NotEnoughSpace", "GameServices"})
    CHECK(LockLasts(lock));

  // Nothing in the way: the save at once, as ever.
  CHECK(JoinHoldOf({.sinceLoad = 300}) == JoinHold::Save);
  // 0.9 s after the load, whatever the lock is: waited out, then saved.
  for (const bool lasting : {false, true}) {
    CHECK(JoinHoldOf({.sinceLoad = 0.9f, .blocked = true, .lasting = lasting}) == JoinHold::Wait);
    CHECK(JoinHoldOf({.waited = 6, .sinceLoad = 6.9f, .lasting = lasting}) == JoinHold::Save);
    CHECK(JoinHoldOf({.waited = 13, .sinceLoad = 13.9f, .blocked = true, .lasting = lasting}) ==
          JoinHold::Wait);
    CHECK(JoinHoldOf({.waited = 14.2f, .sinceLoad = 15.1f, .blocked = true, .lasting = lasting}) ==
          JoinHold::Without);
  }
  // Later: a fight or a scene answers at once, a passing lock within 10 s.
  CHECK(JoinHoldOf({.sinceLoad = 300, .blocked = true, .lasting = true}) == JoinHold::Without);
  CHECK(JoinHoldOf({.waited = 9, .sinceLoad = 300, .blocked = true}) == JoinHold::Wait);
  CHECK(JoinHoldOf({.waited = 10, .sinceLoad = 300, .blocked = true}) == JoinHold::Without);
  // A guest's own session holds its lock until it ends: at once.
  CHECK(JoinHoldOf({.sinceLoad = 5, .blocked = true, .session = true}) == JoinHold::Without);

  // The last session's gains first, given and saved, locked or not.
  CHECK(JoinHoldOf({.sinceLoad = 0.9f, .home = HomeStep::Settling, .pending = true}) ==
        JoinHold::Wait);
  CHECK(JoinHoldOf({.waited = 5, .sinceLoad = 6, .home = HomeStep::Giving, .blocked = true}) ==
        JoinHold::Wait);
  CHECK(JoinHoldOf({.waited = 8, .sinceLoad = 9, .home = HomeStep::Saving}) == JoinHold::Wait);
  CHECK(JoinHoldOf({.waited = 9, .sinceLoad = 10}) == JoinHold::Save);
  // Nothing of ours settles, or another V's record waits: no wait for it.
  CHECK(JoinHoldOf({.sinceLoad = 2, .home = HomeStep::Settling}) == JoinHold::Save);
  CHECK(JoinHoldOf({.sinceLoad = 20, .home = HomeStep::Held, .pending = true}) == JoinHold::Save);
  // Never for ever, and a fight that holds their save holds no join.
  CHECK(JoinHoldOf({.waited = 30, .sinceLoad = 31, .home = HomeStep::Saving}) == JoinHold::Without);
  CHECK(JoinHoldOf({.waited = 20,
                    .sinceLoad = 21,
                    .home = HomeStep::Saving,
                    .blocked = true,
                    .lasting = true}) == JoinHold::Without);
  // The world stands still under a menu: its clock does not end the wait.
  CHECK(JoinHoldOf({.waited = 30, .sinceLoad = 1, .blocked = true}) == JoinHold::Without);
}

TEST_CASE("a guest's save in a session: its V alone in the host's world, a checkpoint in its own, "
          "never the host's world") {
  using progress::GuestSave;
  using progress::GuestSaveOf;
  using progress::HomeStep;
  // guest, overlay, home, underway, rejoinable, blocked
  CHECK(GuestSaveOf(false, true, HomeStep::Session, false, true, false) == GuestSave::Game);
  // The host's world: the record, whatever else holds (combat, a car, no
  // rejoin): nothing leaves, nothing of the world is written.
  CHECK(GuestSaveOf(true, true, HomeStep::Session, false, true, false) == GuestSave::Character);
  CHECK(GuestSaveOf(true, true, HomeStep::Session, false, false, true) == GuestSave::Character);
  // An exit or a checkpoint saves already: before anything else.
  CHECK(GuestSaveOf(true, true, HomeStep::Session, true, true, false) == GuestSave::Underway);
  CHECK(GuestSaveOf(true, false, HomeStep::Idle, true, true, false) == GuestSave::Underway);
  // The join's save on its way: our world goes to disk now, nothing more.
  CHECK(GuestSaveOf(true, false, HomeStep::JoinSaving, false, true, false) ==
        GuestSave::JoinSaving);
  // Our own world (host_world off, or the join's save failed): the leave
  // puts it back, the save, the join again; only when that join can be made
  // and the leave can begin.
  CHECK(GuestSaveOf(true, false, HomeStep::Idle, false, true, false) == GuestSave::Checkpoint);
  // A record waiting for this V is given before the host's world (a session
  // begun as the world loads): a moment, never a leave to save.
  CHECK(GuestSaveOf(true, false, HomeStep::Settling, false, true, false) == GuestSave::JoinSaving);
  CHECK(GuestSaveOf(true, false, HomeStep::Giving, false, true, false) == GuestSave::JoinSaving);
  CHECK(GuestSaveOf(true, false, HomeStep::Session, false, true, false) == GuestSave::Checkpoint);
  CHECK(GuestSaveOf(true, false, HomeStep::Idle, false, false, false) == GuestSave::NoRejoin);
  CHECK(GuestSaveOf(true, false, HomeStep::Idle, false, false, true) == GuestSave::NoRejoin);
  CHECK(GuestSaveOf(true, false, HomeStep::Idle, false, true, true) == GuestSave::Blocked);
  CHECK(std::string_view(progress::NameOf(GuestSave::Character)) == "character");
  CHECK(std::string_view(progress::NameOf(GuestSave::Blocked)) == "blocked");
}
