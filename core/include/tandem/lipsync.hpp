#pragma once

// A V's line on its puppet's face (docs/architecture/fpp-poses.md, "V's
// face"; research docs/research/engine/story.md §13.331): the line's own
// lipsync clip, named in its scene's screenplay, found in the set its scene
// gives V's actor (or the voice language's lipmap gives it), played on the
// puppet's face by the plugin, frame by frame, from the line's start. The
// rules here; the plugin (engine/lipsync.cpp) reads the game and acts.

#include <cstdint>
#include <string>
#include <string_view>

namespace tandem::lipsync {
// Where the set holding a line's clip comes from.
enum class Source : std::uint8_t {
  Lipmap, // the voice language's lipmap names it (scene, actor's voicetag)
  Scene,  // the scene's own reference to its actor's set: its English one
  None,   // neither: the clip is not played (v lipsync)
};
// `lipmapEntry`: the lipmap has the scene and the actor's voicetag. The
// scene's own reference names the English set (`lipsync\en\…`, read in the
// cooked scenes): a clip of another language's voice would not follow it.
Source SetSource(bool lipmapEntry, std::string_view voiceLanguage);

// The voice language's lipmap (the depot path the game's localization
// loads, `base\localization\<code>.lipmap`; research §13.331); empty for a
// code that is not one (empty, or not a plain `xx-xx`).
std::string LipmapPath(std::string_view voiceLanguage);

// Whether the female clip is tried first: the one of the voice the puppet
// speaks with (as TandemStory.VoiceGender picks it: `body` 1 female, 2
// male, other unknown; `voiceMode` tandem.ini scene_voice_gender, 0 the
// game's pick, 1 the body's, 2 swapped). The engine tries the other when
// the first is not in the set.
bool FemaleFirst(std::int32_t body, std::int32_t voiceMode);

// How long past its clip's length a line is still pushed (the voice may end
// a little after: the engine holds the clip's last frame meanwhile).
inline constexpr float kTailSeconds = 0.25f;
// The clip's time, in seconds, `nowUs` on the clock its start was read on.
float ClipTime(std::uint64_t nowUs, std::uint64_t startUs);
// Whether the clip is still pushed at `time` (its length `duration`: not
// positive, unknown: kMaxSeconds).
inline constexpr float kMaxSeconds = 60.f;
bool Plays(float time, float duration);
} // namespace tandem::lipsync
