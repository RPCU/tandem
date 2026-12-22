// A V's line on its puppet's face (tandem/lipsync.hpp): which set, which
// clip first, how long it is pushed.

#include "tandem/lipsync.hpp"
#include "tandem/protocol.hpp"

#include <doctest/doctest.h>

using namespace tandem;
using lipsync::Source;

TEST_CASE("lipsync: the lipmap's set first, the scene's own only for an English voice") {
  CHECK(lipsync::SetSource(true, "fr-fr") == Source::Lipmap);
  CHECK(lipsync::SetSource(true, "en-us") == Source::Lipmap);
  CHECK(lipsync::SetSource(false, "en-us") == Source::Scene);
  CHECK(lipsync::SetSource(false, "fr-fr") == Source::None);
  CHECK(lipsync::SetSource(false, "") == Source::None);
}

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
