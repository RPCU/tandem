// A V's line on its puppet's face (tandem/lipsync.hpp): which set, which
// clip first, how long it is pushed.

#include "tandem/lipsync.hpp"
#include "tandem/protocol.hpp"
#include "tandem/scene.hpp"

#include <doctest/doctest.h>

#include <cmath>

using namespace tandem;

TEST_CASE("lipsync: the voice language's lipmap") {
  CHECK(lipsync::LipmapPath("en-us") == "base\\localization\\en-us.lipmap");
  CHECK(lipsync::LipmapPath("pt-br") == "base\\localization\\pt-br.lipmap");
  CHECK(lipsync::LipmapPath("").empty());
  CHECK(lipsync::LipmapPath("en").empty());
  CHECK(lipsync::LipmapPath("EN-US").empty());
  CHECK(lipsync::LipmapPath("en-us\\..").empty());
  CHECK(lipsync::LipmapPath("en_us").empty());
}

TEST_CASE("lipsync: the clip of the voice the puppet speaks with first") {
  CHECK(lipsync::FemaleFirst(1, 1));
  CHECK_FALSE(lipsync::FemaleFirst(2, 1));
  // tandem.ini scene_voice_gender = swapped: the other voice, its clip.
  CHECK_FALSE(lipsync::FemaleFirst(1, 2));
  CHECK(lipsync::FemaleFirst(2, 2));
  // off: the game picks the voice; the body's clip first.
  CHECK(lipsync::FemaleFirst(1, 0));
  CHECK_FALSE(lipsync::FemaleFirst(0, 1));
}

TEST_CASE("lipsync: a V speaks with its voice tone, not its body") {
  // A male body with a female voice (Appearance.voice, protocol 55): her
  // recording, her clip first.
  CHECK(lipsync::SpeakingVoice(1, 2, 2) == 1);
  CHECK(lipsync::FemaleFirst(lipsync::SpeakingVoice(1, 2, 2), 1));
  CHECK(lipsync::SpeakingVoice(2, 1, 1) == 2);
  CHECK_FALSE(lipsync::FemaleFirst(lipsync::SpeakingVoice(2, 1, 1), 1));
  // A look without a voice tone (a game of 54): its look's body.
  CHECK(lipsync::SpeakingVoice(0, 2, 1) == 2);
  // No look heard yet: its body in the session.
  CHECK(lipsync::SpeakingVoice(0, 0, 1) == 1);
  // Nothing known (or out of range): unknown, the game's own pick.
  CHECK(lipsync::SpeakingVoice(0, 0, 0) == 0);
  CHECK(lipsync::SpeakingVoice(3, -1, 7) == 0);
  CHECK(lipsync::SpeakingVoice(3, 0, 2) == 2);
}

TEST_CASE("lipsync: the clip's time and its end") {
  CHECK(lipsync::ClipTime(5'500'000, 5'000'000) == doctest::Approx(0.5f));
  CHECK(lipsync::ClipTime(4'000'000, 5'000'000) == 0.f);
  CHECK(lipsync::Plays(0.f, 3.f));
  CHECK(lipsync::Plays(3.2f, 3.f));
  CHECK_FALSE(lipsync::Plays(3.3f, 3.f));
  CHECK_FALSE(lipsync::Plays(-0.1f, 3.f));
  // An unknown length: kMaxSeconds at most.
  CHECK(lipsync::Plays(30.f, 0.f));
  CHECK_FALSE(lipsync::Plays(lipsync::kMaxSeconds + 1.f, 0.f));
}

TEST_CASE("lipsync: a V's bark has no clip to look for, a scene's line and a holocall's do") {
  CHECK(lipsync::HasClip(0));
  CHECK(lipsync::HasClip(tandem::proto::kVoiceHolocall));
  CHECK_FALSE(lipsync::HasClip(tandem::proto::kVoiceOverhead));
}

TEST_CASE("lipsync: a line without its own clip moves the mouth as long as it is said") {
  CHECK(lipsync::PlainPlays(0.f, 2.5f));
  CHECK(lipsync::PlainPlays(2.4f, 2.5f));
  // No tail: the mouth stops with the sound.
  CHECK_FALSE(lipsync::PlainPlays(2.5f, 2.5f));
  CHECK_FALSE(lipsync::PlainPlays(-0.1f, 2.5f));
  // Its length not known: until its stop, a voiced line's most at the latest.
  CHECK(lipsync::PlainPlays(20.f, 0.f));
  CHECK_FALSE(lipsync::PlainPlays(scene::kUnknownLineSeconds, 0.f));
}

TEST_CASE("lipsync: the stand-in clip goes there and back, never a jump, never its ends") {
  constexpr float clip = 4.f;
  CHECK(lipsync::PlainClipTime(0.f, clip) == doctest::Approx(0.4f));
  CHECK(lipsync::PlainClipTime(3.2f, clip) == doctest::Approx(3.6f));
  CHECK(lipsync::PlainClipTime(6.4f, clip) == doctest::Approx(0.4f));
  float before = lipsync::PlainClipTime(0.f, clip);
  for (int frame = 1; frame < 60 * 30; ++frame) {
    const float now = lipsync::PlainClipTime(static_cast<float>(frame) / 60.f, clip);
    CHECK(now >= 0.4f - 1e-3f);
    CHECK(now <= 3.6f + 1e-3f);
    CHECK(std::abs(now - before) < 0.02f); // a frame's time, not more
    before = now;
  }
  CHECK(lipsync::PlainClipTime(1.f, 0.f) == 0.f);
  // Two lines of one conversation begin apart.
  const float first = lipsync::PlainStart(0x14CAC22F732B6000ull);
  const float second = lipsync::PlainStart(0x14CACA48532B6000ull);
  CHECK(std::abs(first - second) > 0.1f);
  CHECK(first >= 0.f);
  CHECK(first < 10.24f);
}

TEST_CASE("lipsync: the plain movement is said only where the line's own clip was to be had") {
  CHECK(lipsync::SaysPlain(lipsync::Miss::Fault));
  CHECK_FALSE(lipsync::SaysPlain(lipsync::Miss::NoneMade));
  // A lipmap that was read and names no set of V's for the scene is the
  // game's own answer; one that did not load is not.
  CHECK(lipsync::NoSet(true) == lipsync::Miss::NoneMade);
  CHECK(lipsync::NoSet(false) == lipsync::Miss::Fault);
  CHECK(lipsync::PlainClipFits(lipsync::kPlainMinSeconds));
  CHECK_FALSE(lipsync::PlainClipFits(1.f));
  CHECK_FALSE(lipsync::PlainClipFits(0.f));
}

TEST_CASE("lipsync: a line heard only in V's head or on a radio moves no mouth") {
  CHECK(lipsync::SaidAloud(0, 0));       // spoken
  CHECK(lipsync::SaidAloud(1, 0));       // overhead
  CHECK(lipsync::SaidAloud(0, 1));       // on the phone
  CHECK(lipsync::SaidAloud(0, 8));       // V on a CB radio
  CHECK_FALSE(lipsync::SaidAloud(5, 2)); // inner dialog, as most are marked
  CHECK_FALSE(lipsync::SaidAloud(5, 0)); // by its style alone
  CHECK_FALSE(lipsync::SaidAloud(0, 2)); // by its expression alone
  CHECK_FALSE(lipsync::SaidAloud(2, 0));
  CHECK_FALSE(lipsync::SaidAloud(0, 7));
}
