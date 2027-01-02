// What keeps a guest's V from acting, and for how long (tandem/locks.hpp;
// story::Restrictions' own ends: restrictions_test.cpp).

#include "tandem/locks.hpp"
#include "tandem/records.hpp"
#include "tandem/story.hpp"

#include <doctest/doctest.h>

#include <vector>

using namespace tandem;
using story::LockFacts;
using story::LockLives;
using story::LockOn;

namespace {
constexpr auto kNoCombat = records::Id("GameplayRestriction.NoCombat");
constexpr auto kNoJump = records::Id("GameplayRestriction.NoJump");
constexpr auto kNoMovement = records::Id("GameplayRestriction.NoMovement");
constexpr auto kNoPhone = records::Id("GameplayRestriction.NoPhone");
constexpr LockFacts kFree{.frozen = true};
using V = std::vector<std::int32_t>;
using Effects = std::vector<std::uint64_t>;
} // namespace

TEST_CASE("a lock on a guest's V lives with its reason") {
  for (const auto id : {kNoCombat, kNoJump, kNoMovement, kNoPhone}) {
    CHECK_FALSE(LockLives({.id = id}, kFree));
    CHECK(LockLives({.id = id, .held = true}, kFree)); // the host's moment has it
    CHECK(LockLives({.id = id}, {.frozen = true, .busy = true}));
    CHECK(LockLives({.id = id}, {.frozen = true, .apart = true})); // a gig of ours runs
    CHECK(LockLives({.id = id}, {}));                              // our own story does
  }
  const LockOn call{.id = records::Id("GameplayRestriction.PhoneCallRestriction")};
  CHECK(LockLives(call, {.frozen = true, .call = true}));
  CHECK_FALSE(LockLives(call, kFree));
  CHECK_FALSE(LockLives(call, {.apart = true}));
  const LockOn fists{.id = records::Id("GameplayRestriction.FistFight")};
  CHECK(LockLives(fists, {.frozen = true, .contest = true}));
  CHECK_FALSE(LockLives(fists, kFree));
  // The scanner's walk, a blade held to throw: the game's, kept from nothing.
  CHECK(LockLives({.id = records::Id("GameplayRestriction.FocusModeLocomotion")}, kFree));
  // The id as the game has it: its offset in the TweakDB above the name's part.
  CHECK(LockLives({.id = records::Id("GameplayRestriction.NoRadialMenus") | 0x12'3400'0000'0000ull},
                  kFree));
}

TEST_CASE("a lock with no reason left is lifted after a while, one that has one never") {
  story::Locks locks;
  const std::vector<LockOn> on{{.id = kNoJump, .held = true}, {.id = kNoCombat}};
  CHECK(locks.Update(on, kFree, 10.f).empty());
  CHECK(locks.Update(on, kFree, 12.f).empty());
  CHECK(locks.Update(on, kFree, 13.f) == V{1});
  // Back again: counted anew.
  CHECK(locks.Update(on, kFree, 14.f).empty());
  // A reason for a moment in between: counted anew.
  CHECK(locks.Update(on, {.frozen = true, .busy = true}, 16.f).empty());
  CHECK(locks.Update(on, kFree, 17.f).empty());
  CHECK(locks.Update(on, kFree, 19.f).empty());
  CHECK(locks.Update(on, kFree, 20.f) == V{1});
  // The clock gone back (a load).
  locks.Update(on, kFree, 21.f);
  CHECK(locks.Update(on, kFree, 3.f).empty());
}

TEST_CASE("the host's moment ends here at once however it ends, but for its quest's own beat") {
  constexpr std::uint64_t s = 1'000'000;
  story::Restrictions r;
  r.Host({.player = 1, .effects = {kNoCombat, kNoJump}});
  CHECK(r.Update(true, {}, true, 10 * s).apply.size() == 2);

  // Its quest's tier down and up again within a second, our V beside it: nothing moves.
  CHECK(r.Update(false, {}, true, 10 * s + 900'000).Empty());
  CHECK(r.Update(true, {}, true, 11 * s).Empty());
  // Down for good: off, a moment later.
  CHECK(r.Update(false, {}, true, 12 * s).Empty());
  CHECK(r.Update(false, {}, true, 12 * s + 600'000).remove.size() == 2);
  CHECK(r.OursCount() == 0);

  // Walked off, taken away (a teleport), or in the host's eyes: at once.
  r.Update(true, {}, true, 20 * s);
  CHECK(r.Update(false, {}, false, 20 * s + 100'000).remove.size() == 2);

  // In the host's eyes, then out of them: the parked V's holds go at once, what
  // the moment asks for too stays, and nothing of either is left behind.
  r.Update(true, {}, true, 30 * s);
  auto change = r.Update(false, {kNoMovement, kNoCombat}, false, 31 * s);
  CHECK(change.apply == Effects{kNoMovement});
  CHECK(change.remove == Effects{kNoJump});
  change = r.Update(true, {}, true, 32 * s);
  CHECK(change.apply == Effects{kNoJump});
  CHECK(change.remove == Effects{kNoMovement});
  CHECK(r.Lift().remove.size() == 2);
  CHECK(r.OursCount() == 0);

  // Watched from the start, the host's moment over as we look: at once.
  r.Update(false, {kNoMovement, kNoCombat}, false, 40 * s);
  CHECK(r.Update(false, {}, true, 40 * s + 250'000).remove.size() == 2);
}

TEST_CASE("one only offered the host's eyes is no spectator: free but beside the scene") {
  const auto ask = [](float metres, std::uint8_t tier, bool elsewhere) {
    story::PostureInput in;
    in.watch = story::SpectateInput{.on = true,
                                    .hostMoment = true,
                                    .hostWatch = true,
                                    .grouped = true,
                                    .hostElsewhere = elsewhere,
                                    .hostTier = tier,
                                    .hostKnown = true,
                                    .host = {0.f, 0.f, 0.f},
                                    .guest = {metres, 0.f, 0.f}};
    in.tier = tier;
    in.distance = metres;
    in.guestTier = tier;
    return in;
  };
  story::Posture posture;
  posture.Update(ask(10.f, 5, false)); // a cutscene beside us
  REQUIRE(posture.Watch().Watching());
  CHECK(posture.Holds(false).size() == 4); // looked at: our V parked
  CHECK(posture.Holds(true) == V{0, 1});
  posture.Update(ask(100.f, 5, false)); // we walk on
  CHECK(posture.Holds(true).empty());
  CHECK_FALSE(posture.Answer().beside);
}

TEST_CASE("a V on the line of the scene's hold does not have its weapons on and off") {
  story::Posture posture;
  story::PostureInput in;
  in.guestTier = in.tier = 3;
  in.distance = 29.f;
  CHECK(posture.Update(in).holds == V{0});
  in.distance = 33.f;
  CHECK(posture.Update(in).holds == V{0});
  in.distance = 36.f;
  CHECK(posture.Update(in).holds.empty());
  in.distance = 33.f;
  CHECK(posture.Update(in).holds.empty());
  in.distance = 29.f;
  CHECK(posture.Update(in).holds == V{0});
  in.distance = -1.f; // the host's body gone
  CHECK(posture.Update(in).holds.empty());
}
