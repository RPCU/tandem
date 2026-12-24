// The guest's and the host's story rules as Story.reds asks them, without
// the game (docs/architecture/story.md): when the story plays, the host's
// scene tier as a guest lives it, the holds near the host's scene and the
// offer to join from afar, our story flags, a private scene, the journal's
// put-back, what is left over, the reward windows.

#include "tandem/conversations.hpp"
#include "tandem/scene.hpp"
#include "tandem/story.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <initializer_list>
#include <string_view>
#include <vector>

using namespace tandem;

TEST_CASE("story rules: the story plays 2 s after the load") {
  CHECK_FALSE(story::Playing(false, 12.0f, 10.0f));
  CHECK(story::Playing(false, 12.1f, 10.0f));
  CHECK(story::Playing(true, 0.0f, 10.0f));
  CHECK(story::Solo(0, true));
  CHECK_FALSE(story::Solo(0, false));
  CHECK_FALSE(story::Solo(2, true));
  CHECK(story::Live(2, true));
  CHECK_FALSE(story::Live(0, true));
  CHECK_FALSE(story::Live(2, false));
  // A join the co-op menu chose holds our story from the load.
  CHECK(story::HoldsEarly(0, 2, true));
  CHECK_FALSE(story::HoldsEarly(1, 2, true));
  CHECK_FALSE(story::HoldsEarly(0, 1, true));
  CHECK_FALSE(story::HoldsEarly(0, 2, false));
  // A session that ended before the welcome while the join goes on.
  CHECK(story::JoinGoesOn(2, 1));
  CHECK(story::JoinGoesOn(2, 4));
  CHECK_FALSE(story::JoinGoesOn(2, 0));
  CHECK_FALSE(story::JoinGoesOn(2, 5));
  CHECK_FALSE(story::JoinGoesOn(1, 2));
}

TEST_CASE("story rules: a new V's opening holds our V, then lets it go") {
  using story::OpeningHolds;
  // Held: a scene (tier 3 up), no player yet, a workspot, a car (the
  // nomad's drive), the game's own cover; free otherwise.
  CHECK(OpeningHolds(3, true, false, false, false));
  CHECK(OpeningHolds(5, false, false, false, false));
  CHECK(OpeningHolds(1, true, true, false, false));
  CHECK(OpeningHolds(2, true, false, true, false));
  CHECK(OpeningHolds(1, true, false, false, true));
  CHECK_FALSE(OpeningHolds(2, true, false, false, false));
  CHECK_FALSE(OpeningHolds(1, true, false, false, false));
}

TEST_CASE(
    "story rules: the opening watch: let go after 2 s free, no sign in 30 s, long at 10 min") {
  using namespace story;
  constexpr float since = 100.0f;
  // The opening holds our V from 101 s to 140 s, then our V is free: let go
  // 2 s after it became free, not before.
  OpeningWatch watch;
  CHECK(OpeningStep(watch, false, 100.5f, since) == kOpeningGoesOn); // free, not held yet
  CHECK(OpeningStep(watch, true, 101.0f, since) == kOpeningGoesOn);
  CHECK(watch.held);
  CHECK(watch.freeSince == 0.0f);
  CHECK(OpeningStep(watch, true, 140.0f, since) == kOpeningGoesOn);
  CHECK(OpeningStep(watch, false, 140.5f, since) == kOpeningGoesOn);
  CHECK(watch.freeSince == 140.5f);
  CHECK(OpeningStep(watch, false, 142.4f, since) == kOpeningGoesOn);
  // Held again a moment (a fade): the 2 s start over.
  CHECK(OpeningStep(watch, true, 142.45f, since) == kOpeningGoesOn);
  CHECK(OpeningStep(watch, false, 142.5f, since) == kOpeningGoesOn);
  CHECK(OpeningStep(watch, false, 144.4f, since) == kOpeningGoesOn);
  CHECK(OpeningStep(watch, false, 144.5f, since) == kOpeningLetGo);

  // Never held: over 30 s in (rounded), free 2 s by then.
  OpeningWatch unseen;
  CHECK(OpeningStep(unseen, false, 101.0f, since) == kOpeningGoesOn);
  CHECK(OpeningStep(unseen, false, 129.4f, since) == kOpeningGoesOn); // 29 s
  CHECK(OpeningStep(unseen, false, 129.5f, since) == kOpeningNoSign); // 30 s
  CHECK_FALSE(unseen.held);
  // Free only just at 30 s: waits the 2 s.
  OpeningWatch late;
  CHECK(OpeningStep(late, false, 130.0f, since) == kOpeningGoesOn);
  CHECK(OpeningStep(late, false, 131.9f, since) == kOpeningGoesOn);
  CHECK(OpeningStep(late, false, 132.0f, since) == kOpeningNoSign);

  // Held past 10 min: the arrival given up once, the watch goes on, and it
  // still lets our V go after.
  OpeningWatch long_;
  CHECK(OpeningStep(long_, true, 699.4f, since) == kOpeningGoesOn); // 599 s
  CHECK(OpeningStep(long_, true, 699.5f, since) == kOpeningGoesLong);
  CHECK(long_.longPast);
  CHECK(OpeningStep(long_, true, 800.0f, since) == kOpeningGoesOn);
  CHECK(OpeningStep(long_, false, 801.0f, since) == kOpeningGoesOn);
  CHECK(OpeningStep(long_, false, 803.0f, since) == kOpeningLetGo);
  // A free V past 10 min is never "long".
  OpeningWatch freeLong;
  freeLong.held = true;
  freeLong.freeSince = 699.0f;
  CHECK(OpeningStep(freeLong, false, 700.0f, since) == kOpeningGoesOn);
  CHECK_FALSE(freeLong.longPast);
}

TEST_CASE("story rules: clocks") {
  CHECK(story::Every(10.5f, 10.0f, story::kFlagsEvery));
  CHECK_FALSE(story::Every(10.4f, 10.0f, story::kFlagsEvery));
  CHECK(story::kPrivateEvery == 0.5f);
  // Our private scene: every 0.5 s; at once when a scene takes or lets go
  // of our V; each look for 2 s after while its class is not known yet.
  CHECK_FALSE(story::PrivateDue(10.1f, 10.0f, 0, 0, 0.0f, false));
  CHECK(story::PrivateDue(10.5f, 10.0f, 0, 0, 0.0f, false));
  CHECK(story::PrivateDue(10.1f, 10.0f, 2, 0, 0.0f, false));
  CHECK(story::PrivateDue(10.1f, 10.0f, 0, 2, 5.0f, true));
  CHECK(story::PrivateDue(10.2f, 10.1f, 2, 2, 10.1f, false));
  CHECK(story::PrivateDue(12.0f, 11.9f, 2, 2, 10.1f, false));
  CHECK_FALSE(story::PrivateDue(12.2f, 12.1f, 2, 2, 10.1f, false));
  CHECK_FALSE(story::PrivateDue(10.2f, 10.1f, 2, 2, 10.1f, true));
  CHECK_FALSE(story::PrivateDue(10.2f, 10.1f, 1, 1, 10.1f, false));
  CHECK(story::Every(12.0f, 10.0f, story::kCompanionsEvery));
  CHECK_FALSE(story::Every(11.9f, 10.0f, story::kCompanionsEvery));
  // An autosave queued meanwhile is dropped every 5 s (strictly past).
  CHECK_FALSE(story::AutosaveDue(15.0f, 10.0f));
  CHECK(story::AutosaveDue(15.1f, 10.0f));
}

TEST_CASE("story rules: the host's scene tier as a guest lives it") {
  CHECK(story::GuestTier(0, 3, false, false) == 3);
  // A private scene, the host away from its body, our V in another world:
  // no scene here.
  CHECK(story::GuestTier(8, 5, false, false) == 1);
  CHECK(story::GuestTier(0, 5, true, false) == 1);
  CHECK(story::GuestTier(0, 5, false, true) == 1);
  // A braindance or Johnny: a cinematic at least.
  CHECK(story::GuestTier(1, 1, false, false) == 4);
  CHECK(story::GuestTier(2, 3, false, false) == 4);
  CHECK(story::GuestTier(2, 5, false, false) == 5);
  CHECK(story::GuestTier(16, 2, false, false) == 2);
}

TEST_CASE("story rules: holds near the host's scene, the offer to join from afar") {
  using V = std::vector<std::int32_t>;
  CHECK(story::HoldsFor(30.0f, 3, false) == V{0});
  CHECK(story::HoldsFor(10.0f, 4, false) == V{0, 1});
  CHECK(story::HoldsFor(30.1f, 5, false).empty());
  CHECK(story::HoldsFor(-1.0f, 5, false).empty());
  CHECK(story::HoldsFor(0.0f, 2, false).empty());
  // Watching: parked, still and safe, each record once, in the script's order.
  CHECK(story::HoldsFor(-1.0f, 5, true) == V{2, 3, 0, 1});
  CHECK(story::HoldsFor(5.0f, 3, true) == V{0, 2, 3, 1});
  CHECK(story::HoldsFor(5.0f, 4, true) == V{0, 1, 2, 3});
  CHECK(story::HoldsCombat(30.0f, 3));
  CHECK_FALSE(story::HoldsCombat(30.0f, 2));
  CHECK(story::HoldsGod(0.0f, 4));
  CHECK_FALSE(story::HoldsGod(0.0f, 3));
  CHECK_FALSE(story::HoldsGod(-1.0f, 5));
  // Offered when far (or not drawn) from a cinematic; closed below one or
  // while watching; as is in between.
  CHECK(story::JoinOffer(4, false, 100.1f) == 1);
  CHECK(story::JoinOffer(5, false, -1.0f) == 1);
  CHECK(story::JoinOffer(4, false, 100.0f) == 0);
  CHECK(story::JoinOffer(4, false, 50.0f) == 0);
  CHECK(story::JoinOffer(3, false, 500.0f) == 2);
  CHECK(story::JoinOffer(5, true, 500.0f) == 2);
  CHECK(story::NearHost(30.0f));
  CHECK(story::NearHost(0.0f));
  CHECK_FALSE(story::NearHost(30.1f));
  CHECK_FALSE(story::NearHost(-1.0f));
  CHECK(story::TakesPart(150.0f));
  CHECK_FALSE(story::TakesPart(150.1f));
  CHECK_FALSE(story::TakesPart(-1.0f));
}

TEST_CASE("story rules: our story flags, and the host's changes said") {
  CHECK(story::OurFlags(false, false, false, false, false, false, false, false) == 0);
  CHECK(story::OurFlags(true, true, true, false, false, false, false, false) == 11);
  // The moment and its watch are the host's; spectating a guest's.
  CHECK(story::OurFlags(false, false, false, true, true, true, true, false) == 80);
  CHECK(story::OurFlags(false, false, false, true, false, true, false, false) == 0);
  CHECK(story::OurFlags(false, false, false, false, true, true, true, false) == 32);
  CHECK(story::OurFlags(false, false, false, true, true, false, false, true) == 144);
  // A guest's own travel lock is not said.
  CHECK(story::OurFlags(false, false, false, false, false, false, false, true) == 0);
  using V = std::vector<std::int32_t>;
  CHECK(story::HostFlagNews(0, 0).empty());
  CHECK(story::HostFlagNews(0, 2) == V{0});
  CHECK(story::HostFlagNews(2, 0) == V{1});
  CHECK(story::HostFlagNews(0, 1) == V{2});
  CHECK(story::HostFlagNews(1, 0).empty());
  CHECK(story::HostFlagNews(0, 128) == V{3});
  CHECK(story::HostFlagNews(128, 0) == V{4});
  CHECK(story::HostFlagNews(0, 131) == V{0, 2, 3});
  CHECK(story::HostFlagNews(131, 131).empty());
  CHECK(story::HostFlagNews(130, 1) == V{1, 2, 4});
}

TEST_CASE("story rules: a phase's owner by the listed phases above it, a quest's phase aside") {
  using P = story::FreezePhase;
  // As before the `story` lines: the open world first, whatever its depth.
  CHECK(story::OwnerBelow(-1, -1, -1, -1, -1) == P::Story);
  CHECK(story::OwnerBelow(2, -1, -1, -1, -1) == P::World);
  CHECK(story::OwnerBelow(2, 3, 4, -1, -1) == P::World);
  CHECK(story::OwnerBelow(-1, 3, 4, -1, -1) == P::Activity);
  CHECK(story::OwnerBelow(-1, -1, 4, 1, -1) == P::Gig);
  CHECK(story::OwnerBelow(-1, -1, -1, 1, -1) == P::Characters);
  // The root's own phase (path length 0) listed.
  CHECK(story::OwnerBelow(0, -1, -1, -1, -1) == P::World);
  // mq059 under the open-world fixes phase (depth 2 under depth 1), and
  // its own phases under it (the quest's prefix): the story's.
  CHECK(story::OwnerBelow(1, -1, -1, -1, 2) == P::Story);
  // The quest's phase itself listed at the same node path: the story's.
  CHECK(story::OwnerBelow(2, -1, -1, -1, 2) == P::Story);
  // An open-world phase a quest's phase starts in turn is its own again.
  CHECK(story::OwnerBelow(4, -1, -1, -1, 2) == P::World);
  CHECK(story::OwnerBelow(1, 4, -1, -1, 2) == P::Activity);
  // A quest's phase above everything changes nothing below a listed one.
  CHECK(story::OwnerBelow(-1, -1, 3, -1, 1) == P::Gig);
}

TEST_CASE("story rules: the point of no return is told by the host in a session") {
  // The checkpoint flagged pointOfNoReturn is the passing itself; the
  // rewards prompt after an ending the other way the game says it.
  CHECK(story::TellNoReturn(true, false, true, true) == proto::kNoReturnCheckpoint);
  CHECK(story::TellNoReturn(false, true, true, true) == proto::kNoReturnPrompt);
  CHECK(story::TellNoReturn(true, true, true, true) == proto::kNoReturnCheckpoint);
  CHECK(story::TellNoReturn(false, false, true, true) == 0);
  // A guest's game runs no ending; solo, the game's own warning alone.
  CHECK(story::TellNoReturn(true, true, false, true) == 0);
  CHECK(story::TellNoReturn(true, true, true, false) == 0);
  // Whatever it answers, the message carries it.
  CHECK(proto::Fits(proto::NoReturn{.how = story::TellNoReturn(true, false, true, true)}));
  CHECK(proto::Fits(proto::NoReturn{.how = story::TellNoReturn(false, true, true, true)}));
}

TEST_CASE("story rules: the credits end the session of the game they roll on") {
  CHECK(story::CreditsEndSession(true, true));
  // Solo, the game's own credits: nothing of ours.
  CHECK_FALSE(story::CreditsEndSession(true, false));
  CHECK_FALSE(story::CreditsEndSession(false, true));
}

TEST_CASE("story rules: a timed hub's timer, the host's on a guest") {
  // Untimed: nothing begins, nothing runs.
  CHECK(story::TimedStart(0.f, 0.5f, 10'000'000) == 0);
  CHECK(story::TimedProgress(0.f, 5'000'000, 10'000'000) == 0.f);
  // 10 s, a quarter run on the host at 20 s: begun at 17.5 s.
  const auto start = story::TimedStart(10.f, 0.25f, 20'000'000);
  CHECK(start == 17'500'000);
  // The guest hears it at 21 s: 35 % run; at 30 s it ran out.
  CHECK(story::TimedProgress(10.f, start, 21'000'000) == doctest::Approx(0.35f));
  CHECK(story::TimedProgress(10.f, start, 30'000'000) == 1.f);
  // A clock behind the start (a guest's estimate a little short): not begun.
  CHECK(story::TimedProgress(10.f, start, 17'000'000) == 0.f);
  // Progress outside 0 to 1 is held to it; a start never reads "untimed".
  CHECK(story::TimedStart(10.f, 2.f, 20'000'000) == 10'000'000);
  CHECK(story::TimedStart(10.f, 1.f, 5'000'000) == 1);
}

TEST_CASE("story rules: the choice widget's failures, registered after a grace") {
  // Ours to fix: no widget, no hub of that id, its options never spawned.
  for (const int why : {-1, 1, 2}) {
    CHECK_FALSE(story::ChoiceDrawFailed(why, 0.5f));
    CHECK(story::ChoiceDrawFailed(why, story::kChoiceDrawGrace));
  }
  // The game's choice: a hidden hub, a hidden widget (a menu); drawn.
  for (const int why : {0, 3, 4})
    CHECK_FALSE(story::ChoiceDrawFailed(why, 60.f));
}

TEST_CASE("story rules: the host's objectives, news to send") {
  const proto::QuestObjectives none;
  proto::QuestObjectives one{.counters = {{.objective = 7, .value = 1}}};
  CHECK(story::ObjectivesNews(none, one));
  CHECK_FALSE(story::ObjectivesNews(one, one));
  auto counted = one;
  counted.counters[0].value = 2;
  CHECK(story::ObjectivesNews(one, counted));
  // A pin on no NPC: news once it moved 5 m; on an NPC, 25 m (the proxy
  // carries a guest's).
  auto pinned = one;
  pinned.pins = {{.objective = 7, .phase = 3, .position = {0.f, 0.f, 0.f}}};
  CHECK(story::ObjectivesNews(one, pinned));
  auto moved = pinned;
  moved.pins[0].position.x = 4.f;
  CHECK_FALSE(story::ObjectivesNews(pinned, moved));
  moved.pins[0].position.x = 5.f;
  CHECK(story::ObjectivesNews(pinned, moved));
  // 5 m from where it was, up a lift or across the street as along it, and
  // not from the map's middle.
  auto street = pinned, lift = pinned;
  street.pins[0].position = lift.pins[0].position = {900.f, -400.f, 20.f};
  lift.pins[0].position.z += 4.f;
  CHECK_FALSE(story::ObjectivesNews(street, lift));
  lift.pins[0].position.z += 2.f;
  CHECK(story::ObjectivesNews(street, lift));
  auto across = street;
  across.pins[0].position.y -= 6.f;
  CHECK(story::ObjectivesNews(street, across));
  auto onNpc = pinned;
  onNpc.pins[0].npc = 12;
  CHECK(story::ObjectivesNews(pinned, onNpc));
  auto npcMoved = onNpc;
  npcMoved.pins[0].position.y = 20.f;
  CHECK_FALSE(story::ObjectivesNews(onNpc, npcMoved));
  npcMoved.pins[0].position.y = 25.f;
  CHECK(story::ObjectivesNews(onNpc, npcMoved));
  auto other = pinned;
  other.pins[0].variant = 4;
  CHECK(story::ObjectivesNews(pinned, other));
}

TEST_CASE("story rules: a guest's pin for the host's") {
  // The game's own pin resolves where the host's is: nothing of ours.
  CHECK(story::PinFor(true, 3.f) == story::kPinOwn);
  CHECK(story::PinFor(false, story::kPinSameMetres) == story::kPinOwn);
  // Elsewhere, or none: ours, on the proxy when we have it.
  CHECK(story::PinFor(true, 40.f) == story::kPinOnProxy);
  CHECK(story::PinFor(true, -1.f) == story::kPinOnProxy);
  CHECK(story::PinFor(false, -1.f) == story::kPinAtPlace);

  // A pin the game dropped is asked for again, not in the moment before the
  // game takes it, nor for ever.
  CHECK_FALSE(story::PinLost(false, 0.5f, 0));
  CHECK(story::PinLost(false, 1.5f, 0));
  CHECK_FALSE(story::PinLost(true, 1.5f, 0));
  CHECK_FALSE(story::PinLost(false, 1.5f, 1));
  CHECK(story::PinLost(false, 2.5f, 1));
  CHECK_FALSE(story::PinLost(false, 15.f, story::kPinAgain - 1));
  CHECK(story::PinLost(false, 17.f, story::kPinAgain - 1));
  CHECK_FALSE(story::PinLost(false, 1000.f, story::kPinAgain));
}

TEST_CASE("story rules: our own fast travel locks and a join of another player") {
  // A moment that passes holds a join, frozen story or not.
  for (const auto *moment :
       {"InCombat", "InVehicle", "PreventionSystem", "PhoneCall_Restriction"}) {
    CHECK(story::JoinHeldBy(moment, false));
    CHECK(story::JoinHeldBy(moment, true));
  }
  // A quest's lock: the host's (or a game out of a session) is held by it,
  // as vanilla's map is; a frozen guest's own is not (finding 7).
  CHECK(story::JoinHeldBy("a_quest_lock", false));
  CHECK_FALSE(story::JoinHeldBy("a_quest_lock", true));
  // No lock.
  CHECK_FALSE(story::JoinHeldBy("", false));
  CHECK_FALSE(story::JoinHeldBy("None", true));
}

TEST_CASE("story rules: a move of our V with a screen over our world") {
  // Nothing up: it goes, urgent or not, whatever close was asked.
  for (const bool urgent : {false, true}) {
    CHECK(story::MoveOverScreen(false, false, urgent, -1.f) == story::kMoveGo);
    CHECK(story::MoveOverScreen(false, false, urgent, 10.f) == story::kMoveGo);
    // A shop's stop left with no screen: nothing to wait for, given back.
    CHECK(story::MoveOverScreen(false, true, urgent, -1.f) == story::kMoveClear);
  }
  // A screen up, a move that can wait: it waits, as long as the screen
  // stays (a close asked by another move changes nothing), stop or not.
  for (const float closing : {-1.f, 0.f, 2.f, 60.f}) {
    CHECK(story::MoveOverScreen(true, false, false, closing) == story::kMoveWait);
    CHECK(story::MoveOverScreen(true, true, false, closing) == story::kMoveWait);
  }
  // One that cannot: the screen's own close first, then a wait for it...
  CHECK(story::MoveOverScreen(true, false, true, -1.f) == story::kMoveClose);
  CHECK(story::MoveOverScreen(true, true, true, -1.f) == story::kMoveClose);
  CHECK(story::MoveOverScreen(true, false, true, 0.f) == story::kMoveWait);
  CHECK(story::MoveOverScreen(true, false, true, story::kScreenCloseSeconds - 0.1f) ==
        story::kMoveWait);
  // ...and over a screen that refused it, kScreenCloseSeconds on.
  CHECK(story::MoveOverScreen(true, false, true, story::kScreenCloseSeconds) == story::kMoveForce);
  CHECK(story::MoveOverScreen(true, true, true, 30.f) == story::kMoveForce);
}

TEST_CASE("story rules: our V undressed by its quest is private while a scene holds it") {
  for (std::int32_t tier = 2; tier <= 5; ++tier)
    CHECK(story::PrivateUndressed(true, tier));
  // Free of any scene (a quest that never dressed V again): not private.
  CHECK_FALSE(story::PrivateUndressed(true, 1));
  CHECK_FALSE(story::PrivateUndressed(true, 0));
  CHECK_FALSE(story::PrivateUndressed(false, 4));
  // It forces the scene private as `story private on` does: a main quest's
  // scene (class Important, 1: Meredith's) and a home's shower (Minor, 2).
  CHECK(story::PrivateScene(story::PrivateUndressed(true, 4), 4, 1, false));
  CHECK(story::PrivateScene(story::PrivateUndressed(true, 2), 2, 2, false));
  CHECK_FALSE(story::PrivateScene(story::PrivateUndressed(false, 4), 4, 1, false));
}

TEST_CASE("story rules: a private scene") {
  CHECK(story::PrivateScene(true, 0, 0, false));
  // A minor conversation is listened in now (scene-replay.md §14).
  CHECK_FALSE(story::PrivateScene(false, 2, 2, false));
  CHECK(story::PrivateScene(false, 3, 3, false));
  CHECK(story::PrivateScene(false, 2, 4, false));
  CHECK_FALSE(story::PrivateScene(false, 2, 1, false));
  CHECK_FALSE(story::PrivateScene(false, 1, 3, false));
  // Its class unknown a moment: kept while it lasts, never begun.
  CHECK(story::PrivateScene(false, 2, 0, true));
  CHECK_FALSE(story::PrivateScene(false, 2, 0, false));
  CHECK_FALSE(story::PrivateScene(false, 2, 1, true));
}

TEST_CASE("story rules: what runs on a frozen guest") {
  using P = story::FreezePhase;
  using N = story::FrozenNode;
  // The open world always; the story never, whatever the node.
  CHECK(story::RunsFrozen(P::World, N::Plain, true, true));
  CHECK(story::RunsFrozen(P::World, N::WritesStory, true, true));
  CHECK(story::RunsFrozen(P::World, N::Conversation, true, true));
  CHECK_FALSE(story::RunsFrozen(P::Story, N::Plain, false, false));
  CHECK_FALSE(story::RunsFrozen(P::Story, N::WritesStory, false, false));
  CHECK_FALSE(story::RunsFrozen(P::Story, N::Conversation, false, false));
  // A gig apart from the host; an activity where our world leads.
  CHECK_FALSE(story::RunsFrozen(P::Gig, N::Plain, true, false));
  CHECK(story::RunsFrozen(P::Gig, N::Plain, false, true));
  CHECK(story::RunsFrozen(P::Gig, N::Conversation, false, true));
  CHECK_FALSE(story::RunsFrozen(P::Activity, N::Plain, false, true));
  CHECK(story::RunsFrozen(P::Activity, N::Plain, true, false));
  // The side characters (pair-listen-vendor, 2026-12-06): their spawn sets
  // run, grouped or not, so a guest's own Viktor stands at his clinic; a
  // journal entry, a contact or call, a map pin of theirs waits as the
  // story's; a conversation of theirs that is a quest's never starts, one
  // that is ours to have (repeatable, its quest options closed) starts where
  // our world leads (the user, 2026-12-06): near the host the character is
  // the host's.
  CHECK(story::RunsFrozen(P::Characters, N::Plain, true, true));
  CHECK(story::RunsFrozen(P::Characters, N::Plain, false, false));
  CHECK_FALSE(story::RunsFrozen(P::Characters, N::WritesStory, true, true));
  CHECK_FALSE(story::RunsFrozen(P::Characters, N::WritesStory, false, false));
  CHECK_FALSE(story::RunsFrozen(P::Characters, N::Conversation, true, true));
  CHECK_FALSE(story::RunsFrozen(P::Characters, N::Conversation, false, false));
  CHECK(story::RunsFrozen(P::Characters, N::OwnConversation, true, false));
  CHECK(story::RunsFrozen(P::Characters, N::OwnConversation, false, false));
  CHECK_FALSE(story::RunsFrozen(P::Characters, N::OwnConversation, false, true));
  CHECK_FALSE(story::RunsFrozen(P::Characters, N::OwnConversation, true, true));
  // Elsewhere a conversation is the phase's (the story's waits).
  CHECK_FALSE(story::RunsFrozen(P::Story, N::OwnConversation, false, false));
}

TEST_CASE("story rules: a side character's journal node") {
  using N = story::FrozenNode;
  // A vendor's service point (his shop's map icon) runs: the Japantown junk
  // shop's node 6 stands between his gate and his conversation
  // (pair-vendors-apart, 2026-12-22: held, his scene was never reached).
  CHECK(story::CharacterJournal("points_of_interest/service_points/wbr_jpn_junk_01") == N::Plain);
  CHECK(story::CharacterJournal("points_of_interest/service_points/cct_dtn_cloth_01") == N::Plain);
  // Anything else waits as the story's: a quest's entry, another point of
  // interest, a path only like it, none read.
  CHECK(story::CharacterJournal("quests/side_quest/sq_q001_wilson/wilson/meet_wilson") ==
        N::WritesStory);
  CHECK(story::CharacterJournal("points_of_interest/minor_activities/ma_wat_lch_01") ==
        N::WritesStory);
  CHECK(story::CharacterJournal("points_of_interest/service_points") == N::WritesStory);
  CHECK(story::CharacterJournal("x/points_of_interest/service_points/a") == N::WritesStory);
  CHECK(story::CharacterJournal("") == N::WritesStory);
}

TEST_CASE("story rules: what a frozen guest gives back") {
  using P = story::FreezePhase;
  using N = story::FrozenNode;
  // The story's, a gig's, an activity's signals wait for the freeze's end.
  CHECK(story::HeldFrozen(P::Story, N::Plain));
  CHECK(story::HeldFrozen(P::Story, N::Conversation));
  CHECK(story::HeldFrozen(P::Gig, N::Conversation));
  CHECK(story::HeldFrozen(P::Activity, N::Plain));
  // A character's journal, phone or map pin too; its conversation is
  // dropped: the game starts it again as our V comes back.
  CHECK(story::HeldFrozen(P::Characters, N::WritesStory));
  CHECK_FALSE(story::HeldFrozen(P::Characters, N::Conversation));
  CHECK_FALSE(story::HeldFrozen(P::Characters, N::OwnConversation));
}

namespace {
// A frozen guest's freeze end as engine/quests.cpp has it, around one latent
// node (a spawn manager: "In" makes its instance, "Nothing", the engine's
// wake while it waits, finishes it and reads that instance unchecked).
struct FreezeEnd {
  enum Socket { In, Nothing };
  struct Held {
    Socket socket;
    std::uint64_t heldOn;
  };
  bool useRule = true;
  // The instance read as held is 0 whatever the node had (a context's top
  // phase not the node's own: the assumption the plugin's read makes).
  bool blind = false;
  bool frozen = true;
  std::uint64_t instance = 0, nextInstance = 1;
  std::vector<Held> held, taken;
  int starts = 0, finishes = 0, crashes = 0;

  void Node(Socket socket) {
    if (socket == In) {
      if (instance == 0) {
        instance = nextInstance++;
        ++starts;
      }
    } else if (instance == 0) {
      ++crashes; // its finish read the instance it no longer had
    } else {
      instance = 0;
      ++finishes;
    }
  }
  // The engine's call (Detour): run, or held once per socket while frozen.
  void Engine(Socket socket) {
    if (!frozen)
      return Node(socket);
    if (std::none_of(held.begin(), held.end(), [&](const Held &h) { return h.socket == socket; }))
      held.push_back({socket, blind ? 0 : instance});
  }
  // The engine wakes a node while it waits (its instance there).
  void Wake() {
    if (instance != 0)
      Engine(Nothing);
  }
  // SetQuestFreeze(false): the flip, its held list taken under the lock.
  void Flip() {
    frozen = false;
    for (auto &h : held)
      taken.push_back(h);
    held.clear();
  }
  // GiveBack: what the flip took, or (an activity's or gig's give-back, a
  // retried conversation's) what is held now.
  void Replay() {
    auto signals = std::move(taken);
    taken.clear();
    for (auto &h : held)
      signals.push_back(h);
    held.clear();
    for (const auto &h : signals)
      if (!useRule || story::GiveBackStill(h.heldOn, instance, h.socket == Nothing))
        Node(h.socket);
  }
  // Afterwards the engine goes on waking what still waits.
  void Settle() {
    for (int i = 0; i < 4 && !frozen; ++i)
      Wake();
  }
};

enum class Step { Wake, Flip, Replay };

// Every order of the engine's wake, the flip and the replay, after a wake
// held while frozen: how many times the node finished, crashes counted.
std::vector<FreezeEnd> EveryOrder(bool useRule, bool started, bool blind = false) {
  std::vector<Step> steps{Step::Wake, Step::Flip, Step::Replay};
  std::sort(steps.begin(), steps.end());
  std::vector<FreezeEnd> runs;
  do {
    FreezeEnd run;
    run.useRule = useRule;
    run.blind = blind;
    if (started) {
      run.frozen = false;
      run.Node(FreezeEnd::In); // started before the freeze
      run.frozen = true;
      run.Wake(); // held
    } else {
      run.Engine(FreezeEnd::In); // its start held
    }
    for (const auto step : steps)
      step == Step::Wake ? run.Wake() : step == Step::Flip ? run.Flip() : run.Replay();
    run.Replay(); // anything the flip took after a replay
    run.Settle();
    runs.push_back(run);
  } while (std::next_permutation(steps.begin(), steps.end()));
  return runs;
}
} // namespace

TEST_CASE("story rules: a held signal is given back only to the instance it was held on") {
  CHECK(story::GiveBackStill(0, 0, false));                           // a node with no instance
  CHECK(story::GiveBackStill(0x1a6387860, 0x1a6387860, false));       // still waiting
  CHECK(story::GiveBackStill(0x1a6387860, 0x1a6387860, true));        // its finish, still waiting
  CHECK_FALSE(story::GiveBackStill(0x1a6387860, 0, false));           // finished meanwhile
  CHECK_FALSE(story::GiveBackStill(0, 0x1a6387860, false));           // started meanwhile
  CHECK_FALSE(story::GiveBackStill(0x1a6387860, 0x1b13f0ef0, false)); // finished, started again
  // A finish never runs without an instance, whatever was read as held.
  CHECK_FALSE(story::GiveBackStill(0, 0, true));
  CHECK_FALSE(story::GiveBackStill(0x1a6387860, 0, true));

  // A waiting node's held wake: in every order it finishes once, no crash.
  const auto waited = EveryOrder(true, true);
  CHECK(waited.size() == 6);
  for (const auto &run : waited) {
    CHECK(run.crashes == 0);
    CHECK(run.finishes == 1);
    CHECK(run.starts == 1);
    CHECK(run.held.empty());
  }
  // A held start: started once, finished once, in every order.
  for (const auto &run : EveryOrder(true, false)) {
    CHECK(run.crashes == 0);
    CHECK(run.starts == 1);
    CHECK(run.finishes == 1);
  }
  // The instance read as held always 0 (the top phase not the node's):
  // its finish is still never given back without an instance.
  for (const auto &run : EveryOrder(true, true, true)) {
    CHECK(run.crashes == 0);
    CHECK(run.finishes == 1);
  }
  // Without the rule, the engine's wake between the flip and the replay
  // finishes the node, and the held wake reads the instance gone
  // (story-dial-guest, 2026-12-22).
  const auto unruled = EveryOrder(false, true);
  CHECK(std::any_of(unruled.begin(), unruled.end(),
                    [](const FreezeEnd &run) { return run.crashes > 0; }));
}

TEST_CASE("story rules: a phase node is the phase it starts, under the story") {
  using P = story::FreezePhase;
  // ep1_open_world (in no list) starting Dogtown's community, its sandbox
  // activities, Mr. Hands' gigs: each the class of what it starts.
  CHECK(story::StartedPhase(P::Story, P::World) == P::World);
  CHECK(story::StartedPhase(P::Story, P::Activity) == P::Activity);
  CHECK(story::StartedPhase(P::Story, P::Gig) == P::Gig);
  CHECK(story::StartedPhase(P::Story, P::Characters) == P::Characters);
  // Starting a phase in no list (Dogtown's dynamic events): the story's.
  CHECK(story::StartedPhase(P::Story, P::Story) == P::Story);
  // A listed phase's own nodes keep its class, whatever they start: the
  // open world's children run, an activity's wait with it.
  CHECK(story::StartedPhase(P::World, P::Story) == P::World);
  CHECK(story::StartedPhase(P::World, P::Activity) == P::World);
  CHECK(story::StartedPhase(P::Activity, P::World) == P::Activity);
  CHECK(story::StartedPhase(P::Gig, P::Story) == P::Gig);
}

TEST_CASE("story rules: a router, by its graph") {
  using P = story::FreezePhase;
  using N = story::GraphNode;
  const N flow{.gating = true};
  const auto starts = [](P started) {
    return N{.gating = true, .startsResource = true, .started = started};
  };
  const N inlinePhase{.gating = true}; // a phase node with its graph inside
  // ep1_open_world's root graph (2.50, research story.md §13.168): input,
  // hubs, pauses on ep1_active and ep1_side_content, deletion markers, a
  // world toggle, inline phases, and phase nodes starting Dogtown's
  // community (the open world), sandbox (an activity), street stories (a
  // gig), dynamic events (the story's).
  const std::vector<N> openWorld{
      flow,       flow, starts(P::World), starts(P::Activity), starts(P::Gig), starts(P::Story),
      inlinePhase};
  CHECK(story::Router(openWorld, false));
  // One node that writes or acts (a journal entry, a scene, a fact, a
  // spawner): the story's, whatever else it holds.
  auto writes = openWorld;
  writes.push_back(N{.gating = false});
  CHECK_FALSE(story::Router(writes, false));
  // Gating only but starting nothing of the open world (a quest's own
  // structure: its phases are the story's): not one.
  CHECK_FALSE(story::Router(std::vector<N>{flow, starts(P::Story), inlinePhase}, false));
  CHECK_FALSE(story::Router(std::vector<N>{flow, flow}, false));
  // A router's inline phase is the router's own: gating only is enough (the
  // boundaries' variant toggles); one with a fast-travel event waits.
  CHECK(story::Router(std::vector<N>{flow, flow}, true));
  CHECK_FALSE(story::Router(std::vector<N>{flow, N{.gating = false}}, true));
  // Empty or unread: not one.
  CHECK_FALSE(story::Router({}, false));
  CHECK_FALSE(story::Router({}, true));
  // The classes it may hold: flow, phase starts and world toggles; none
  // that writes (the side characters' story writers, a scene, a spawner).
  for (const auto *name : {"questPauseConditionNodeDefinition", "questPhaseNodeDefinition",
                           "questLogicalHubNodeDefinition", "questWorldDataManagerNodeDefinition"})
    CHECK(std::ranges::find(story::kGatingNodes, std::string_view{name}) !=
          story::kGatingNodes.end());
  for (const auto *name : {"questJournalNodeDefinition", "questPhoneManagerNodeDefinition",
                           "questMappinManagerNodeDefinition", "questSceneNodeDefinition",
                           "questFactsDBManagerNodeDefinition", "questSpawnManagerNodeDefinition",
                           "questEventManagerNodeDefinition", "questGameManagerNodeDefinition"})
    CHECK(std::ranges::find(story::kGatingNodes, std::string_view{name}) ==
          story::kGatingNodes.end());
}

TEST_CASE("story rules: a router's own nodes run, each phase it starts is its own") {
  using P = story::FreezePhase;
  // ep1_open_world's pauses on ep1_active and ep1_side_content, its hubs,
  // deletion markers, world toggles and inline phases (the stadium's
  // crowds, the data terminals, the boundaries): the open world's.
  CHECK(story::RouterNode(true, false, P::Story) == P::World);
  // What it starts behind them: the vendors run, the sandbox activities and
  // world encounters follow the leader, Mr. Hands' gigs (the street
  // stories) are a gig's, the dynamic events, convoys and drones (in no
  // list) wait as the story's.
  CHECK(story::RouterNode(true, true, P::World) == P::World);
  CHECK(story::RouterNode(true, true, P::Activity) == P::Activity);
  CHECK(story::RouterNode(true, true, P::Gig) == P::Gig);
  CHECK(story::RouterNode(true, true, P::Story) == P::Story);
  // So, on a guest grouped with the host (its gigs and activities the
  // host's): the gate's node runs, the street stories and sandbox wait for
  // the guest's world to lead; apart they run as its own.
  const auto runs = [](P phase, bool grouped) {
    return story::RunsFrozen(phase, story::FrozenNode::Plain, grouped, grouped);
  };
  CHECK(runs(story::RouterNode(true, false, P::Story), true));
  CHECK(runs(story::RouterNode(true, true, P::World), true));
  CHECK_FALSE(runs(story::RouterNode(true, true, P::Gig), true));
  CHECK_FALSE(runs(story::RouterNode(true, true, P::Activity), true));
  CHECK(runs(story::RouterNode(true, true, P::Gig), false));
  CHECK(runs(story::RouterNode(true, true, P::Activity), false));
  CHECK_FALSE(runs(story::RouterNode(true, true, P::Story), false));
  // A node of another class in a phase taken for a router (an inline
  // phase read through its parent's graph): the story's, whatever it is.
  CHECK(story::RouterNode(false, false, P::World) == P::Story);
  CHECK(story::RouterNode(false, true, P::World) == P::Story);
}

TEST_CASE("story rules: the scenes whose talk choices a frozen guest never gets") {
  // A quest's scene, by the game's own category: main, side, minor, other,
  // and the holocalls (Fool on the Hill's talk with Viktor is minorQuests:
  // pair-listen-vendor, 2026-12-06).
  for (const auto category : std::initializer_list<std::int8_t>{1, 2, 3, 4, 12})
    CHECK(story::StoryScene(category));
  // Not the story's: voicesets, the side characters' default dialogues
  // (dialoguesQuests: their own rules), the open world's (street stories,
  // vendors, dancefloors, city, chats, other), `other`, and no category.
  for (const auto category :
       std::initializer_list<std::int8_t>{0, 5, 6, 7, 8, 9, 10, 11, 13, -1, 14})
    CHECK_FALSE(story::StoryScene(category));
}

TEST_CASE("conversations: a side character's talk with a guest's V, by what it writes") {
  using conversations::Kind;
  // 2.50's default_dialogs.questphase: 61 scenes (71 scene nodes), each once.
  const auto scenes = conversations::Scenes();
  CHECK(scenes.size() == 61);
  for (std::size_t i = 0; i < scenes.size(); ++i)
    for (std::size_t j = i + 1; j < scenes.size(); ++j)
      CHECK(scenes[i].path != scenes[j].path);
  // Viktor's (victor_vector_default.scene, research story.md §13.249): his
  // ripperdoc's shop, his small talk and his mirror run; his debt (fact
  // victor_debt_paid_full) and the chip's talk (q101_delamain_on_silverhand)
  // are closed: choice 840 option 1, 351 option 1, 9 option 0; and the way
  // into the chip's talk, "Let's talk Johnny and the chip." (840 option 0,
  // opened by q101's q101_ask_victor_ab_chip, leading to hub 9: a story
  // topic's way in, research story.md §13.252).
  constexpr std::uint64_t kViktor = 0xdc84f496178163ffull;
  CHECK(conversations::KindOf(kViktor) == Kind::Mixed);
  const auto closed = conversations::ClosedOptions(kViktor);
  REQUIRE(closed.size() == 4);
  CHECK(closed[0].node == 9);
  CHECK(closed[0].index == 0);
  CHECK(closed[1].node == 351);
  CHECK(closed[1].index == 1);
  CHECK(closed[2].node == 840);
  CHECK(closed[2].index == 0);
  CHECK(closed[3].node == 840);
  CHECK(closed[3].index == 1);
  // A running choice node (story.md §13.252): Viktor's hub 840 (9 options)
  // without its options 0 and 1 on a frozen guest; a story scene's none; as
  // it is when not frozen, and for another node or scene.
  CHECK(conversations::OfferedChoices(0x1ff, true, false, kViktor, 840) == 0x1fc);
  CHECK(conversations::OfferedChoices(0x1ff, false, false, kViktor, 840) == 0x1ff);
  CHECK(conversations::OfferedChoices(0x3, true, false, kViktor, 9) == 0x2);
  CHECK(conversations::OfferedChoices(0x7f, true, false, kViktor, 434) == 0x7f);
  CHECK(conversations::OfferedChoices(0x1, true, true, 0x1258af3d5ae68c44ull, 18) == 0);
  CHECK(conversations::OfferedChoices(0x1, false, true, 0x1258af3d5ae68c44ull, 18) == 0x1);
  CHECK(conversations::OfferedChoices(0xff, true, false, 0x16164cf8f5b011ccull, 4) == 0xff);
  // Misty's: mq033's Minor Arcana, its reward hub (3407) and the way in
  // ("Think I found all the Minor Arcana.", 3345 option 0).
  const auto misty = conversations::ClosedOptions(0x42197435e11a4428ull);
  REQUIRE(misty.size() == 6);
  CHECK(misty[1].node == 3345);
  CHECK(misty[1].index == 0);
  // The Little China melee vendor's (wat_lch_melee_01): his mq025 fights'
  // options closed, and the trainer's tease (mq025_trainer_tease_done, the
  // scene's own write) behind its pause for mq025_fist_fight_quest_start
  // (node 63), closed: his shop runs (pair-listen-vendor 2026-12-21: refused
  // whole as a quest's, a guest apart could not buy there).
  constexpr std::uint64_t kMelee = 0xbfabe6d6386f60d8ull;
  CHECK(conversations::KindOf(kMelee) == Kind::Mixed);
  const auto melee = conversations::ClosedOptions(kMelee);
  REQUIRE(melee.size() == 5);
  CHECK(melee[4].node == 63);
  CHECK(melee[4].index == conversations::kGate);
  // A gate is no talk choice: the node's options are left as they are.
  CHECK(conversations::OfferedChoices(0xff, true, false, kMelee, 63) == 0xff);
  CHECK(conversations::OfferedChoices(0xf, true, false, kMelee, 3) == 0x9);
  // Three shops opened by hand (research story.md §13.436), each mixed with
  // its story writes muted (kMute) or behind a closed condition (kGate).
  // The Japantown junk shop (wbr_jpn_junk_01): q105_04c_shop_visited (node
  // 17, as V leaves his hub) muted; his two talk choices untouched.
  constexpr std::uint64_t kJunk = 0xbc9dac342d30e834ull;
  CHECK(conversations::KindOf(kJunk) == Kind::Mixed);
  const auto junk = conversations::ClosedOptions(kJunk);
  REQUIRE(junk.size() == 1);
  CHECK(junk[0].node == 17);
  CHECK(junk[0].index == conversations::kMute);
  CHECK(conversations::OfferedChoices(0x3, true, false, kJunk, 5) == 0x3);
  CHECK(conversations::OfferedChoices(0x3, true, false, kJunk, 17) == 0x3);
  // Zane (cct_dtn_cloth_01): mq030_zane_met (node 43: mq030's pause waits
  // for it) and mq030_zane_discount (node 163) muted; his shop, his
  // wardrobe and his small talk (hubs 6 and 22) all offered.
  constexpr std::uint64_t kZane = 0x03df1f5aae8d7189ull;
  CHECK(conversations::KindOf(kZane) == Kind::Mixed);
  const auto zane = conversations::ClosedOptions(kZane);
  REQUIRE(zane.size() == 2);
  CHECK(zane[0].node == 43);
  CHECK(zane[0].index == conversations::kMute);
  CHECK(zane[1].node == 163);
  CHECK(zane[1].index == conversations::kMute);
  CHECK(conversations::OfferedChoices(0x7, true, false, kZane, 6) == 0x7);
  CHECK(conversations::OfferedChoices(0x7, true, false, kZane, 22) == 0x7);
  // The Kabuki bar's barman (wat_kab_foodshop_02, q004's Evelyn): "Looking
  // for Evelyn." (21.0), "Know Evelyn well?" (21.1, the way to the bribe) and
  // the bribe (76.0) closed; the map pin's conditions 244 and 248 closed;
  // q004's facts the scene keeps (nodes 126, 128, 436, 495) muted: "[Sit]
  // Hey." (3.0) and "What can I get here?" (21.3, his shop) offered.
  constexpr std::uint64_t kBar = 0xcd4694f369eaadd3ull;
  CHECK(conversations::KindOf(kBar) == Kind::Mixed);
  const auto bar = conversations::ClosedOptions(kBar);
  REQUIRE(bar.size() == 9);
  CHECK(bar[3].node == 244);
  CHECK(bar[3].index == conversations::kGate);
  CHECK(bar[4].node == 248);
  CHECK(bar[4].index == conversations::kGate);
  for (std::size_t i = 5; i < bar.size(); ++i)
    CHECK(bar[i].index == conversations::kMute);
  CHECK(conversations::OfferedChoices(0x1, true, false, kBar, 3) == 0x1);
  CHECK(conversations::OfferedChoices(0x1f, true, false, kBar, 21) == 0x1c);
  CHECK(conversations::OfferedChoices(0x3, true, false, kBar, 76) == 0x2);
  // Not frozen: everything, as ever.
  CHECK(conversations::OfferedChoices(0x1f, false, false, kBar, 21) == 0x1f);
  // A quest's, refused whole: Wilson's (sq_q001_wilson's journal), Judy's
  // (a romance's facts), Evelyn's (a call), the guitar shop (q204).
  CHECK(conversations::KindOf(0x369c717539b03d4aull) == Kind::Quest);
  CHECK(conversations::KindOf(0x1c97e7f182a50996ull) == Kind::Quest);
  CHECK(conversations::KindOf(0x7175bcd39a887051ull) == Kind::Quest);
  CHECK(conversations::KindOf(0x0d2f109d4a31a54cull) == Kind::Quest);
  CHECK(conversations::ClosedOptions(0x369c717539b03d4aull).empty());
  // Repeatable: Fingers' and the Northside ripperdoc's shops, Kerry's talk.
  CHECK(conversations::KindOf(0x16164cf8f5b011ccull) == Kind::Repeatable);
  CHECK(conversations::KindOf(0x89143d0f6340cff8ull) == Kind::Repeatable);
  CHECK(conversations::KindOf(0x4b45a1b362363bcfull) == Kind::Repeatable);
  // A scene the table lacks (another quest's, a mod's) is a quest's.
  CHECK(conversations::KindOf(0x1234ull) == Kind::Quest);
  CHECK(conversations::Find(0x1234ull) == nullptr);
  // A shop's vendor record (CRC-32 of the name, its length above it): Wilson's
  // Vendors.wat_lch_gunsmith_01, Viktor's Vendors.wat_lch_medicstore_01; a
  // character with no shop (Judy's), or a scene not in the table: none. A
  // running game's TweakDBID (its TweakDB offset in the top bits) is read
  // down to the record.
  CHECK(conversations::VendorOf(0x369c717539b03d4aull) == 0x1b42fe6b43ull);
  CHECK(conversations::VendorOf(0x1c97e7f182a50996ull) == 0);
  CHECK(conversations::VendorOf(0x1234ull) == 0);
  CHECK(conversations::RecordOf(0xABCDEF1b42fe6b43ull) == 0x1b42fe6b43ull);
  // Every mixed scene closes something; no other kind does.
  for (const auto &scene : scenes)
    CHECK((scene.kind == Kind::Mixed) == !scene.closed.empty());
  // Which may start: a repeatable one; a mixed one once closed here.
  CHECK(conversations::MayRun(Kind::Repeatable, false));
  CHECK(conversations::MayRun(Kind::Mixed, true));
  CHECK_FALSE(conversations::MayRun(Kind::Mixed, false));
  CHECK_FALSE(conversations::MayRun(Kind::Quest, true));
  CHECK(conversations::Name(Kind::Quest) == "a quest's");
}

TEST_CASE("conversations: a vendor whose conversation was refused tells our V once per visit") {
  std::uint64_t told = 0;
  // Nobody beside our V: nothing, and nothing kept.
  CHECK_FALSE(conversations::TellRefusedShop(0, false, told));
  // Wilson beside our V, his conversation refused: told once.
  CHECK(conversations::TellRefusedShop(0x51, true, told));
  CHECK(told == 0x51);
  CHECK_FALSE(conversations::TellRefusedShop(0x51, true, told));
  // A vendor whose conversation runs: nothing, the visit's memory kept.
  CHECK_FALSE(conversations::TellRefusedShop(0x52, false, told));
  CHECK(told == 0x51);
  // Another refused one: told.
  CHECK(conversations::TellRefusedShop(0x53, true, told));
  // Our V walked off (no vendor beside it) and came back: told again.
  CHECK_FALSE(conversations::TellRefusedShop(0, true, told));
  CHECK(told == 0);
  CHECK(conversations::TellRefusedShop(0x53, true, told));
}

TEST_CASE("story rules: the journal put back") {
  CHECK(story::SameState(0, 1));
  CHECK(story::SameState(1, 0));
  CHECK(story::SameState(-1, 1));
  CHECK(story::SameState(3, 3));
  CHECK_FALSE(story::SameState(1, 2));
  CHECK_FALSE(story::SameState(2, 1));
  CHECK_FALSE(story::SameState(2, 3));
  CHECK(story::AnotherPass(1, 3));
  CHECK_FALSE(story::AnotherPass(1, 4));
  CHECK_FALSE(story::AnotherPass(0, 0));
}

namespace {
// The engine's journal rules (research story.md §13.99, decompiled on 2.50:
// 0x1406543ec Active, 0x140d4201c Succeeded/Failed, 0x140654c0c the setter):
// entry 0 is the root folder; parent[i] < i.
struct EngineJournal {
  std::vector<int> parent, state;
  bool SetOne(int e, int want) {
    if (state[e] == want || (want == 4 && state[e] == 1))
      return false;
    state[e] = want;
    return true;
  }
  void End(int e, int want) {
    SetOne(e, want);
    for (int c = 0; c < static_cast<int>(state.size()); ++c)
      if (parent[c] == e && state[c] == 2)
        End(c, want);
  }
  void Change(int e, int want) {
    if (want == 2) {
      std::vector<int> chain;
      for (int a = e; a > 0; a = parent[a])
        chain.insert(chain.begin(), a);
      for (int a : chain)
        SetOne(a, 2);
    } else if (want >= 3) {
      End(e, want);
    } else {
      SetOne(e, want);
    }
  }
  int Depth(int e) const {
    int d = 0;
    for (int a = parent[e]; a >= 0; a = parent[a])
      ++d;
    return d;
  }
};

// TandemStorySystem.RestoreEntries as Story.reds runs it: each pass keeps
// what its changes move (the ancestors of an entry set Active, as they are
// now), then the three phases, the last deepest first. Returns the entries
// not as before.
int Restore(EngineJournal &j, std::vector<int> entries, std::vector<int> befores) {
  int passes = 0, changed = 1;
  while (story::AnotherPass(changed, passes)) {
    const std::size_t count = entries.size();
    for (std::size_t i = 0; i < count; ++i) {
      int want = story::PutBackStep(1, j.state[entries[i]], befores[i]);
      if (want < 0)
        want = story::PutBackStep(3, j.state[entries[i]], befores[i]);
      if (want < 0 ||
          (story::MovesOnSet(want, j.state[entries[i]], 0) & story::kMovesAncestors) == 0)
        continue;
      for (int a = j.parent[entries[i]]; a >= 0; a = j.parent[a])
        if (std::find(entries.begin(), entries.end(), a) == entries.end()) {
          entries.push_back(a);
          befores.push_back(j.state[a]);
        }
    }
    changed = 0;
    for (int phase = 1; phase <= story::kPutBackPhases; ++phase)
      for (int depth = phase == story::kPutBackPhases ? 8 : 0; depth >= 0; --depth)
        for (std::size_t i = 0; i < entries.size(); ++i) {
          if (phase == story::kPutBackPhases && j.Depth(entries[i]) != depth)
            continue;
          const int want = story::PutBackStep(phase, j.state[entries[i]], befores[i]);
          if (want >= 0) {
            j.Change(entries[i], want);
            ++changed;
          }
        }
    ++passes;
  }
  int wrong = 0;
  for (std::size_t i = 0; i < entries.size(); ++i)
    wrong += story::SameState(j.state[entries[i]], befores[i]) ? 0 : 1;
  return wrong;
}
} // namespace

TEST_CASE("story rules: the journal put back in the engine's phases") {
  // Phases: Active (and Failed's way from Inactive), Inactive, the ends.
  CHECK(story::PutBackStep(1, 3, 2) == 2);
  CHECK(story::PutBackStep(1, 1, 4) == 2);
  CHECK(story::PutBackStep(1, 2, 2) == -1);
  CHECK(story::PutBackStep(1, 3, 4) == -1);
  CHECK(story::PutBackStep(2, 2, 0) == 1);
  CHECK(story::PutBackStep(2, 1, 0) == -1);
  CHECK(story::PutBackStep(2, 3, 1) == 1);
  CHECK(story::PutBackStep(3, 2, 3) == 3);
  CHECK(story::PutBackStep(3, 2, 4) == 4);
  CHECK(story::PutBackStep(3, 3, 3) == -1);
  CHECK(story::PutBackStep(3, 2, 2) == -1);
  CHECK(story::PutBackStep(1, -1, 2) == -1); // not in our game
  CHECK(story::PutBackStep(4, 2, 3) == -1);
  // What a change moves beside its entry.
  CHECK(story::MovesOnSet(2, 3, 0) == story::kMovesAncestors);
  CHECK(story::MovesOnSet(2, 1, story::kChoiceGroup) ==
        (story::kMovesAncestors | story::kMovesChoices));
  CHECK(story::MovesOnSet(3, 2, 0) == story::kMovesActiveBelow);
  CHECK(story::MovesOnSet(3, 2, story::kChoiceEntry) ==
        (story::kMovesActiveBelow | story::kMovesSiblings));
  CHECK(story::MovesOnSet(4, 2, story::kChoiceEntry) == story::kMovesActiveBelow);
  CHECK(story::MovesOnSet(1, 2, 0) == 0);
  CHECK(story::MovesOnSet(3, 3, 0) == 0);

  // mq014_zen on every leave (2026-12-22): the quest (1) Active, its hook
  // phase (2) done, a phase below it (3) never reached, an entry (4) under
  // that still Active. The host showed the hook Active and the entry done;
  // phase 3, Inactive on both games, was never touched.
  EngineJournal j{{-1, 0, 1, 2, 3}, {2, 2, 3, 1, 2}};
  j.Change(2, 2);
  j.Change(4, 3);
  REQUIRE(j.state == std::vector<int>{2, 2, 2, 1, 3});
  SUBCASE("parents first, as before: the entry's Active climbs through phase 3 and undoes the "
          "hook's end, every pass") {
    EngineJournal old = j;
    const std::vector<int> entries{1, 2, 4}, befores{2, 3, 2};
    for (int pass = 0; pass < story::kPasses; ++pass)
      for (std::size_t i = 0; i < entries.size(); ++i)
        if (!story::SameState(old.state[entries[i]], befores[i]))
          old.Change(entries[i], befores[i] <= 1 ? 1 : befores[i]);
    CHECK(old.state[2] == 2); // "01_hook expected 3 now 2"
    CHECK(old.state[3] == 2); // never touched, never counted
  }
  SUBCASE("in phases: the hook done again, phase 3 Inactive, the entry Active below it") {
    CHECK(Restore(j, {1, 2, 4}, {2, 3, 2}) == 0);
    CHECK(j.state == std::vector<int>{2, 2, 3, 1, 2});
  }
  SUBCASE("a whole quest done with such an entry (q003_stout and seven others' first leave)") {
    EngineJournal q{{-1, 0, 1, 2, 3}, {2, 3, 3, 1, 2}};
    q.Change(1, 2);
    q.Change(2, 2);
    q.Change(4, 3);
    CHECK(Restore(q, {1, 2, 4}, {3, 3, 2}) == 0);
    CHECK(q.state == std::vector<int>{2, 3, 3, 1, 2});
  }
  SUBCASE("a Failed entry hidden (Inactive) comes back through Active, its parent done") {
    EngineJournal f{{-1, 0, 1, 1}, {2, 3, 4, 3}};
    f.Change(2, 1);
    f.Change(1, 2);
    CHECK(Restore(f, {1, 2, 3}, {3, 4, 3}) == 0);
    CHECK(f.state == std::vector<int>{2, 3, 4, 3});
  }
}

TEST_CASE("story rules: what of the host's story is left over") {
  CHECK(story::LeftOver(false, false, 0, false, 0, false, false, 0) == 0);
  CHECK(story::LeftOver(true, false, 0, false, 0, false, false, 0) == 1);
  CHECK(story::LeftOver(false, true, 0, false, 0, false, false, 0) == 1);
  CHECK(story::LeftOver(false, false, 3, false, 0, false, false, 0) == 1);
  CHECK(story::LeftOver(false, false, 0, true, 0, false, false, 0) == 1);
  CHECK(story::LeftOver(false, false, 0, false, 2, false, false, 0) == 1);
  CHECK(story::LeftOver(false, false, 0, false, 0, true, false, 0) == 16);
  CHECK(story::LeftOver(false, false, 0, false, 0, false, true, 0) == 16);
  CHECK(story::LeftOver(false, false, 0, false, 0, false, false, 1) == 16);
  CHECK(story::LeftOver(true, true, 1, true, 1, true, true, 1) == 17);
}

TEST_CASE("story rules: the reward windows") {
  CHECK(story::Recent(20.0f, 10.0f));
  CHECK_FALSE(story::Recent(20.1f, 10.0f));
  // A clock gone back (a load): not recent.
  CHECK_FALSE(story::Recent(5.0f, 10.0f));
  CHECK(story::Recent(10.0f, 10.0f));
  CHECK(story::OwnRewardKnown(true, false, 7, 15.0f, 10.0f));
  CHECK_FALSE(story::OwnRewardKnown(false, false, 7, 15.0f, 10.0f));
  CHECK_FALSE(story::OwnRewardKnown(true, true, 7, 15.0f, 10.0f));
  CHECK_FALSE(story::OwnRewardKnown(true, false, 0, 15.0f, 10.0f));
  CHECK_FALSE(story::OwnRewardKnown(true, false, 7, 20.1f, 10.0f));
  CHECK(story::OwnRewardKnown(true, false, 7, 20.0f, 10.0f));
}

TEST_CASE("story rules: arriving in a moment") {
  const proto::Vec3 host{0.f, 0.f, 0.f};
  const proto::SceneState none;
  // No moment: 2 m behind the host (facing +Y), its way.
  auto free = story::Arrival(host, 0.f, 0, false, false, true, none);
  CHECK(free.spot.x == doctest::Approx(0.f));
  CHECK(free.spot.y == doctest::Approx(-story::kArriveBehindMetres));
  CHECK(free.yaw == 0.f);
  // Behind it wherever it stands and faces: 2 m, its forward (-sin, cos)
  // pointing away from us, at its height.
  const proto::Vec3 street{-1'240.f, 1'870.f, 34.f};
  for (const float yaw : {0.8f, 2.4f, -1.9f}) {
    CAPTURE(yaw);
    const auto behind = story::Arrival(street, yaw, 0, false, false, true, none);
    const float dx = street.x - behind.spot.x, dy = street.y - behind.spot.y;
    CHECK(-std::sin(yaw) * dx + std::cos(yaw) * dy == doctest::Approx(story::kArriveBehindMetres));
    CHECK(std::hypot(dx, dy) == doctest::Approx(story::kArriveBehindMetres));
    CHECK(behind.spot.z == street.z);
    CHECK(behind.yaw == yaw);
  }
  CHECK_FALSE(free.watch);
  CHECK_FALSE(free.edge);
  // A moment of restrictions alone (tier 1): behind, in it.
  CHECK_FALSE(story::Arrival(host, 0.f, 1, true, false, true, none).watch);
  // A cinematic (tier 5) or a moment only the host's view shows: watching
  // from the start; no staging known: behind.
  const auto cut = story::Arrival(host, 0.f, 5, true, false, true, none);
  CHECK(cut.watch);
  CHECK_FALSE(cut.edge);
  CHECK(story::Arrival(host, 0.f, 3, true, true, true, none).watch);
  // Watching off (tandem.ini spectate = off): in it from our own V.
  CHECK_FALSE(story::Arrival(host, 0.f, 5, true, true, false, none).watch);
  // A conversation staged ahead of the host: at its edge, beside the host,
  // facing its middle, not watching.
  proto::SceneState staged{.scene = 7,
                           .tier = 3,
                           .flags = proto::kSceneStaged,
                           .anchor = {0.f, 5.f, 0.f},
                           .radius = 2.f};
  const auto edge = story::Arrival(host, 0.f, 3, true, false, true, staged);
  CHECK(edge.edge);
  CHECK_FALSE(edge.watch);
  const float fromMiddle = std::hypot(edge.spot.x - 0.f, edge.spot.y - 5.f);
  CHECK(fromMiddle == doctest::Approx(2.f + scene::kSpotBeyondActors));
  CHECK(std::hypot(edge.spot.x, edge.spot.y) >= scene::kSpotClearMetres);
  CHECK(std::hypot(edge.spot.x, edge.spot.y) <= story::kArriveEdgeMetres);
  // Facing the middle: forward (-sin, cos) points at it.
  const float fx = -std::sin(edge.yaw), fy = std::cos(edge.yaw);
  CHECK(fx * (0.f - edge.spot.x) + fy * (5.f - edge.spot.y) == doctest::Approx(fromMiddle));
  // Staged too far from the host to be its moment's edge: behind it.
  staged.anchor = {0.f, 60.f, 0.f};
  const auto far = story::Arrival(host, 0.f, 3, true, false, true, staged);
  CHECK_FALSE(far.edge);
  CHECK(far.spot.y == doctest::Approx(-story::kArriveBehindMetres));
  // A cinematic staged here: watching, and its V parked at the edge.
  staged.anchor = {0.f, 5.f, 0.f};
  const auto watched = story::Arrival(host, 0.f, 5, true, true, true, staged);
  CHECK(watched.watch);
  CHECK(watched.edge);
  // The same moment anywhere in the city: the same edge beside the host.
  staged.anchor = {street.x, street.y + 5.f, street.z};
  const auto there = story::Arrival(street, 0.f, 3, true, false, true, staged);
  CHECK(there.edge);
  // (either side of it: straight behind, the two are as near)
  CHECK(std::fabs(there.spot.x - street.x) ==
        doctest::Approx(std::fabs(edge.spot.x)).epsilon(0.01));
  CHECK(there.spot.y - street.y == doctest::Approx(edge.spot.y).epsilon(0.01));
}

TEST_CASE("story: a watching guest's V rides the host's vehicle in its trunk body slot, else at a "
          "seat slot") {
  using story::Carry;
  // A car with the trunk body slot, free: mounted there (the trunk
  // disposal's place), whatever its seats.
  CHECK(story::CarryWay(true, false, false, 0) == Carry::Trunk);
  CHECK(story::CarryWay(true, false, false, -1) == Carry::Trunk);
  // An AV, the Basilisk, a car with no trunk slot (2.51's files): placed at
  // its first seat slot; none of them: in its cabin by the old offset.
  CHECK(story::CarryWay(false, false, false, 0) == Carry::PlaceAtSlot);
  CHECK(story::CarryWay(false, false, false, 2) == Carry::PlaceAtSlot);
  CHECK(story::CarryWay(false, false, false, -1) == Carry::PlaceInCabin);
  // A body already in the trunk (a quest's, a disposal), or our mount did
  // not hold: placed too.
  CHECK(story::CarryWay(true, true, false, 1) == Carry::PlaceAtSlot);
  CHECK(story::CarryWay(true, false, true, 1) == Carry::PlaceAtSlot);
  CHECK(story::CarryWay(true, false, true, -1) == Carry::PlaceInCabin);
  // The slots, rear first, then none.
  CHECK(story::CarryPlaceSlot(0) == "seat_back_left");
  CHECK(story::CarryPlaceSlot(1) == "seat_back_right");
  CHECK(story::CarryPlaceSlot(2) == "gunner_back_left");
  CHECK(story::CarryPlaceSlot(4) == "seat_front_left");
  CHECK(story::CarryPlaceSlot(5).empty());
  CHECK(story::CarryPlaceSlot(-1).empty());
}
