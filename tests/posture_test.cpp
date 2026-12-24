// A guest's posture towards the host's story and the one offer on its key,
// without the game (docs/architecture/story-coop.md, "The model";
// story::Posture). Its parts keep their own tests: InMoment and Spectator
// in restrictions_test.cpp and poses_test.cpp, HoldsFor and JoinOffer in
// story_rules_test.cpp. Here: that the posture is those rules exactly, and
// that the offers never share the key.

#include "tandem/story.hpp"

#include <doctest/doctest.h>

#include <vector>

using namespace tandem;
using story::Offer;
using story::Stance;
using Change = story::Spectator::Change;
using Why = story::Spectator::Why;

namespace {
// A guest `metres` from a host in a conversation (tier 3), grouped.
story::PostureInput Beside(float metres, std::uint8_t tier = 3) {
  story::PostureInput in;
  in.watch = story::SpectateInput{.on = true,
                                  .hostMoment = true,
                                  .grouped = true,
                                  .hostTier = tier,
                                  .hostKnown = true,
                                  .host = {0.f, 0.f, 0.f},
                                  .guest = {metres, 0.f, 0.f}};
  in.tier = tier;
  in.distance = metres;
  in.guestTier = tier;
  return in;
}
} // namespace

TEST_CASE("posture: free, in the moment, watching, as the parts say") {
  using V = std::vector<std::int32_t>;
  story::Posture posture;
  // No moment on the host's side: free, nothing held, nothing offered.
  auto in = Beside(10.f, 1);
  in.watch.hostMoment = false;
  auto answer = posture.Update(in);
  CHECK(answer.stance == Stance::Free);
  CHECK(answer.holds.empty());
  CHECK(answer.offer == Offer::None);
  CHECK(answer.change == Change::None);
  CHECK_FALSE(answer.inMomentChanged);

  // A conversation beside us: in the moment from our own V, weapons lowered
  // (HoldsFor), the host's eyes offered.
  answer = posture.Update(Beside(10.f));
  CHECK(answer.stance == Stance::InMoment);
  CHECK(answer.inMoment);
  CHECK(answer.inMomentChanged);
  CHECK(posture.InMoment());
  CHECK(answer.holds == story::HoldsFor(10.f, 3, false));
  CHECK(answer.holds == V{0});
  CHECK(answer.offer == Offer::Eyes);
  // The same again: no change said twice.
  answer = posture.Update(Beside(10.f));
  CHECK_FALSE(answer.inMomentChanged);

  // Walking along its edge: in until 50 m (InMoment's hysteresis is kept
  // by the posture), out beyond, in again only within 40 m.
  CHECK(posture.Update(Beside(45.f)).stance == Stance::InMoment);
  CHECK(posture.Update(Beside(51.f)).stance == Stance::Free);
  CHECK(posture.Update(Beside(45.f)).stance == Stance::Free);
  CHECK(posture.Update(Beside(39.f)).stance == Stance::InMoment);

  // The scene becomes a cutscene only the host's view shows: watching, our
  // V parked (the spectating holds), out of the moment's own restraints,
  // the key is "Stop watching".
  in = Beside(10.f, 5);
  in.watch.hostWatch = true;
  answer = posture.Update(in);
  CHECK(answer.change == Change::Start);
  CHECK(answer.stance == Stance::Watching);
  CHECK(answer.why == Why::Cutscene);
  CHECK_FALSE(answer.inMoment);
  CHECK(answer.inMomentChanged);
  CHECK(answer.holds == story::HoldsFor(10.f, 5, true));
  CHECK(answer.offer == Offer::StopWatching);
  answer = posture.Update(in);
  CHECK(answer.change == Change::None);
  CHECK(answer.stance == Stance::Watching);

  // "Stop watching": our own V again at once, declined until the reason ends.
  CHECK(posture.Leave() == Change::Stop);
  CHECK(posture.Answer().stance != Stance::Watching);
  answer = posture.Update(in);
  CHECK(answer.stance == Stance::InMoment);
  CHECK(answer.change == Change::None);
  CHECK(answer.offer == Offer::None); // tier 5: no eyes to offer, we declined them

  // Our game loads a save inside the session, in the moment: free at once
  // (the V that plays wears nothing of ours), in it again at the next
  // answer, said as a change so its holds go on again; what the player
  // declined stays declined.
  posture.Reload();
  CHECK(posture.Answer().stance == Stance::Free);
  CHECK_FALSE(posture.InMoment());
  answer = posture.Update(in);
  CHECK(answer.stance == Stance::InMoment);
  CHECK(answer.inMomentChanged);
  CHECK(answer.change == Change::None);
  CHECK(posture.Watch().Declined());

  // The moment ends: free; the session's end forgets everything.
  in = Beside(10.f, 1);
  in.watch.hostMoment = false;
  CHECK(posture.Update(in).stance == Stance::Free);
  CHECK(posture.Lift() == Change::None);
}

TEST_CASE("posture: the session's end, a load, our restrictions lifted: nothing of it is left") {
  auto cut = Beside(10.f, 5);
  cut.watch.hostWatch = true;
  const auto nothingOnTheKey = [](const story::Posture &posture) {
    CHECK(posture.Answer().offer == Offer::None);
    CHECK(posture.Answer().why == Why::None);
    CHECK_FALSE(posture.Answer().joinGated);
    CHECK_FALSE(posture.Answer().joinLapsed);
    CHECK_FALSE(posture.Chosen());
  };
  // The host vanished while we watched its cutscene: our own V, no key.
  story::Posture watching;
  REQUIRE(watching.Update(cut).stance == Stance::Watching);
  CHECK(watching.Lift() == Change::Stop);
  CHECK(watching.Answer().stance == Stance::Free);
  nothingOnTheKey(watching);
  // The next session's cutscene is watched as the first was.
  CHECK(watching.Update(cut).change == Change::Start);

  // The same with the host's eyes chosen, and after a "Stop watching" of
  // the old session: the next one starts with neither.
  story::Posture chosen;
  chosen.Update(Beside(10.f));
  chosen.Taken(Offer::Eyes);
  REQUIRE(chosen.Update(Beside(10.f)).stance == Stance::Watching);
  CHECK(chosen.Lift() == Change::Stop);
  nothingOnTheKey(chosen);
  CHECK(chosen.Update(Beside(10.f)).stance == Stance::InMoment);
  REQUIRE(chosen.Update(cut).stance == Stance::Watching);
  CHECK(chosen.Leave() == Change::Stop);
  nothingOnTheKey(chosen);
  REQUIRE(chosen.Watch().Declined());
  chosen.Lift();
  CHECK(chosen.Update(cut).stance == Stance::Watching);

  // An offer shown (or gated) in the old session is shown again in the new.
  auto far = Beside(150.f, 4);
  story::Posture asked;
  REQUIRE(asked.Update(far).offer == Offer::Join);
  asked.Lift();
  nothingOnTheKey(asked);
  CHECK(asked.Update(far).offer == Offer::Join);
  far.gate = true;
  story::Posture gated;
  REQUIRE(gated.Update(far).joinGated);
  gated.Lift();
  nothingOnTheKey(gated);
  CHECK(gated.Update(far).joinGated);

  // A load inside the session, watching: free, holding nothing, until the
  // next answer starts the watch again.
  story::Posture loaded;
  REQUIRE(loaded.Update(cut).stance == Stance::Watching);
  loaded.Reload();
  CHECK(loaded.Answer().stance == Stance::Free);
  CHECK(loaded.Answer().change == Change::None);
  CHECK(loaded.Answer().why == Why::None);
  CHECK(loaded.Answer().holds.empty());
  CHECK(loaded.Update(cut).change == Change::Start);

  // Our restrictions lifted: out of the moment, a watch goes on.
  story::Posture moment;
  REQUIRE(moment.Update(Beside(10.f)).stance == Stance::InMoment);
  moment.LeaveMoment();
  CHECK(moment.Answer().stance == Stance::Free);
  CHECK_FALSE(moment.Answer().inMoment);
  CHECK_FALSE(moment.InMoment());
  CHECK(moment.Update(Beside(10.f)).inMomentChanged);
  REQUIRE(moment.Update(cut).stance == Stance::Watching);
  moment.LeaveMoment();
  CHECK(moment.Answer().stance == Stance::Watching);
}

TEST_CASE("posture: a private scene, another world, apart: never in, never watching") {
  for (int which = 0; which < 3; ++which) {
    story::Posture posture;
    auto in = Beside(5.f, 5);
    in.watch.hostWatch = true;
    if (which == 0)
      in.watch.hostPrivate = true;
    else if (which == 1)
      in.watch.ourAway = in.away = true;
    else
      in.watch.grouped = false;
    const auto answer = posture.Update(in);
    INFO("case " << which);
    CHECK(answer.stance != Stance::Watching);
    CHECK(answer.offer != Offer::Eyes);
    CHECK(answer.offer != Offer::StopWatching);
    // (A private scene's area still holds a guest inside it: InMoment's
    // rule, by the host's raw tier; apart or away, never.)
    if (which != 0)
      CHECK(answer.stance == Stance::Free);
  }
}

TEST_CASE("posture: the host's eyes, chosen on the key and given back") {
  story::Posture posture;
  auto answer = posture.Update(Beside(10.f));
  REQUIRE(answer.offer == Offer::Eyes);
  // Another offer's press is not this one's.
  posture.Taken(Offer::Join);
  CHECK_FALSE(posture.Chosen());
  posture.Taken(Offer::Eyes);
  CHECK(posture.Chosen());
  answer = posture.Update(Beside(10.f));
  CHECK(answer.change == Change::Start);
  CHECK(answer.why == Why::Chosen);
  CHECK(answer.offer == Offer::StopWatching);
  // "Stop watching" undoes the choice: offered again, not declined for good.
  CHECK(posture.Leave() == Change::Stop);
  CHECK_FALSE(posture.Chosen());
  answer = posture.Update(Beside(10.f));
  CHECK(answer.stance == Stance::InMoment);
  CHECK(answer.offer == Offer::Eyes);
  // Chosen, then the moment ends: the choice goes with it.
  posture.Taken(Offer::Eyes);
  CHECK(posture.Update(Beside(10.f)).stance == Stance::Watching);
  auto over = Beside(10.f, 1);
  over.watch.hostMoment = false;
  answer = posture.Update(over);
  CHECK(answer.change == Change::Stop);
  CHECK_FALSE(posture.Chosen());
  // Not offered: spectating off, a cutscene (tier 5), our eyes coming back.
  auto off = Beside(10.f);
  off.watch.on = false;
  CHECK(story::Posture{}.Update(off).offer == Offer::None);
  story::Posture finishing;
  auto back = Beside(10.f);
  back.finishing = true;
  CHECK(finishing.Update(back).offer == Offer::None);
  back.finishing = false;
  CHECK(finishing.Update(back).offer == Offer::Eyes);
}

TEST_CASE("posture: the join, far from the host's cinematic, once a scene") {
  story::Posture posture;
  // Tier 4, 150 m away: offered (JoinOffer 1).
  auto far = Beside(150.f, 4);
  REQUIRE(story::JoinOffer(4, false, 150.f) == 1);
  auto answer = posture.Update(far);
  CHECK(answer.stance == Stance::Free);
  CHECK(answer.offer == Offer::Join);
  CHECK_FALSE(answer.joinGated);
  // Taken (the regroup is under way): closed, not offered again this scene.
  posture.Taken(Offer::Join);
  CHECK(posture.Answer().offer == Offer::None);
  CHECK(posture.Update(far).offer == Offer::None);
  // Walked within reach (JoinOffer 0): spent, not offered again this scene
  // (pressed beside the host it was a loading screen to where we stood).
  story::Posture walked;
  CHECK(walked.Update(far).offer == Offer::Join);
  CHECK(walked.Update(Beside(90.f, 4)).offer == Offer::None);
  CHECK(walked.Update(far).offer == Offer::None);
  // The cinematic ends (JoinOffer 2), another begins: offered anew.
  CHECK(posture.Update(Beside(150.f, 3)).offer == Offer::None);
  CHECK(posture.Update(far).offer == Offer::Join);
  // The host not drawn at all counts as far.
  story::Posture unseen;
  auto hidden = Beside(150.f, 5);
  hidden.watch.hostKnown = false;
  hidden.distance = -1.f;
  CHECK(unseen.Update(hidden).offer == Offer::Join);

  // A gate our own story keeps closed lies between: said once, never
  // offered for this scene, even with the gate gone.
  story::Posture gated;
  far.gate = true;
  answer = gated.Update(far);
  CHECK(answer.offer == Offer::None);
  CHECK(answer.joinGated);
  answer = gated.Update(far);
  CHECK_FALSE(answer.joinGated);
  far.gate = false;
  CHECK(gated.Update(far).offer == Offer::None);
  // The next cinematic is asked again.
  CHECK(gated.Update(Beside(150.f, 2)).offer == Offer::None);
  CHECK(gated.Update(far).offer == Offer::Join);
}

TEST_CASE("posture: a place to watch a staged scene from, once a play") {
  // Tier 3, staged 20 m across at the origin; our V 45 m from the host and
  // from the stage's middle: beyond its actors by more than 4 m, within 60.
  const auto staged = [](float metres) {
    auto in = Beside(metres);
    in.staged = true;
    in.anchor = {0.f, 0.f, 0.f};
    in.radius = 10.f;
    in.sceneOn = true;
    in.sceneTier = 3;
    in.scenePlay = 1;
    return in;
  };
  story::Posture posture;
  auto answer = posture.Update(staged(45.f));
  CHECK(answer.offer == Offer::Place);
  // At the scene (within its actors + 4 m) or 60 m and beyond: closed.
  CHECK(posture.Update(staged(14.f)).offer != Offer::Place);
  // Shown once a play: not again when we walk back out.
  CHECK(posture.Update(staged(45.f)).offer != Offer::Place);
  // A new play of a scene: offered anew; taken: closed for that play.
  auto next = staged(45.f);
  next.scenePlay = 2;
  CHECK(posture.Update(next).offer == Offer::Place);
  posture.Taken(Offer::Place);
  CHECK(posture.Update(next).offer != Offer::Place);
  // Never: no staged scene, a tier 2 one, the scene not replayed here, far,
  // our V in a vehicle (the place is a teleport: a seat holds against it).
  for (int which = 0; which < 5; ++which) {
    story::Posture none;
    auto in = staged(which == 3 ? 60.f : 45.f);
    if (which == 0)
      in.staged = false;
    else if (which == 1)
      in.sceneTier = 2;
    else if (which == 2)
      in.sceneOn = false;
    else if (which == 4)
      in.watch.inVehicle = true;
    INFO("case " << which);
    CHECK(none.Update(in).offer != Offer::Place);
  }
}

TEST_CASE("posture: one offer on the key, the first that holds; one that waits is not spent") {
  // A staged cinematic (tier 4), the host not drawn (far for the join), our
  // V 45 m from the stage: the join and the place both hold. The join is
  // the offer; the place comes up when the join is taken, unspent. (Until
  // 2026-12-13 both hints were up on one key; one press took two offers at
  // tier 4 on 2026-11-29.)
  const auto both = [] {
    auto in = Beside(45.f, 4);
    in.watch.hostKnown = false;
    in.distance = -1.f;
    in.staged = true;
    in.anchor = {0.f, 0.f, 0.f};
    in.radius = 10.f;
    in.sceneOn = true;
    in.sceneTier = 4;
    in.scenePlay = 7;
    return in;
  };
  story::Posture posture;
  CHECK(posture.Update(both()).offer == Offer::Join);
  CHECK(posture.Update(both()).offer == Offer::Join);
  posture.Taken(Offer::Place); // not the offer on the key: nothing
  CHECK(posture.Update(both()).offer == Offer::Join);
  posture.Taken(Offer::Join);
  CHECK(posture.Update(both()).offer == Offer::Place);

  // A join offer let pass is spent for its scene: the place that waited
  // comes up (before 2026-12-14 an ignored join kept it down for the whole
  // cinematic). Said once; not offered again until the next cinematic.
  story::Posture ignored;
  auto at = both();
  at.nowUs = 1'000'000;
  CHECK(ignored.Update(at).offer == Offer::Join);
  at.nowUs += story::kJoinOfferForUs - 1;
  auto lapsed = ignored.Update(at);
  CHECK(lapsed.offer == Offer::Join);
  CHECK_FALSE(lapsed.joinLapsed);
  at.nowUs += 1;
  lapsed = ignored.Update(at);
  CHECK(lapsed.offer == Offer::Place);
  CHECK(lapsed.joinLapsed);
  at.nowUs += 1'000'000;
  lapsed = ignored.Update(at);
  CHECK(lapsed.offer == Offer::Place);
  CHECK_FALSE(lapsed.joinLapsed);
  ignored.Taken(Offer::Place);
  CHECK(ignored.Update(at).offer != Offer::Join);
  // The cinematic ends (JoinOffer 2) and another begins: the join anew.
  auto ended = at;
  ended.guestTier = 3;
  CHECK(ignored.Update(ended).offer != Offer::Join);
  at.scenePlay = 8;
  at.nowUs += 1'000'000;
  CHECK(ignored.Update(at).offer == Offer::Join);

  // The place before the host's eyes; the eyes once the place is taken.
  story::Posture near;
  auto in = Beside(30.f);
  in.staged = true;
  in.anchor = {0.f, 0.f, 0.f};
  in.radius = 10.f;
  in.sceneOn = true;
  in.sceneTier = 3;
  in.scenePlay = 1;
  CHECK(near.Update(in).offer == Offer::Place);
  near.Taken(Offer::Eyes); // not on the key
  CHECK_FALSE(near.Chosen());
  near.Taken(Offer::Place);
  CHECK(near.Update(in).offer == Offer::Eyes);

  // Looking through the scene's camera: its key first; the place that
  // would be offered waits and is shown after, not counted as shown.
  story::Posture camera;
  in.sceneCamera = true;
  CHECK(camera.Update(in).offer == Offer::LeaveCamera);
  CHECK(camera.Update(in).offer == Offer::LeaveCamera);
  in.sceneCamera = false;
  CHECK(camera.Update(in).offer == Offer::Place);
  // Shown, then the camera: the place is spent, not shown again after it.
  in.sceneCamera = true;
  CHECK(camera.Update(in).offer == Offer::LeaveCamera);
  in.sceneCamera = false;
  CHECK(camera.Update(in).offer != Offer::Place);

  // Watching: "Stop watching" alone, whatever else would hold.
  story::Posture watching;
  auto cut = both();
  cut.watch.hostKnown = true;
  cut.watch.guest = {10.f, 0.f, 0.f};
  cut.watch.hostTier = 5;
  cut.watch.hostWatch = true;
  cut.tier = 5;
  cut.guestTier = 5;
  cut.sceneCamera = true;
  const auto answer = watching.Update(cut);
  CHECK(answer.stance == Stance::Watching);
  CHECK(answer.offer == Offer::StopWatching);
}
