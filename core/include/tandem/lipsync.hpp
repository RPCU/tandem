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

// The voice a V speaks with (1 female, 2 male, 0 not known): the voice
// tone chosen at its creation, which its look says (`lookVoice`, its brain
// gender: a body of one kind may speak with the other's voice), else its
// look's body (`lookBody`, a look of a game before protocol 55), else its
// body in the session (`sessionBody`, no look heard yet). Its lines play in
// that recording and its mouth follows that clip (scene-replay.md §5).
std::int32_t SpeakingVoice(std::int32_t lookVoice, std::int32_t lookBody, std::int32_t sessionBody);

// Whether the female clip is tried first: the one of the voice the puppet
// speaks with (as TandemStory.VoiceGender picks it: `voice` 1 female, 2
// male, other unknown, SpeakingVoice's; `voiceMode` tandem.ini
// scene_voice_gender, 0 the game's pick, 1 the speaker's voice, 2 swapped).
// The engine tries the other when the first is not in the set.
bool FemaleFirst(std::int32_t voice, std::int32_t voiceMode);

// Whether a V's line voiced from the host's scene replay (SceneLine
// `lineFlags`, kVoice*) has a clip to look for: not a bark
// (kVoiceOverhead: the host's V's own line while no scene holds it,
// scene::Stage). V has no voiceset scene (none of the 1,058 the archive's
// path list names is V's), so no screenplay names a clip for one: its puppet's mouth stays still as
// its own game leaves it, and nothing is said (no `v lipsync`).
bool HasClip(std::uint8_t lineFlags);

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
