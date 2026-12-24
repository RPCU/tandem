#pragma once

// A V's line on its puppet's face (docs/architecture/fpp-poses.md, "V's
// face"; research docs/research/engine/story.md §13.331): the line's own
// lipsync clip, named in its scene's screenplay, found in the set the voice
// language's lipmap gives V's actor in that scene, played on the
// puppet's face by the plugin, frame by frame, from the line's start. Most of
// V's lines have none (14,165 of 19,216 voiced, English, research
// story.md §13.496): the plain movement below. The
// rules here; the plugin (engine/lipsync.cpp) reads the game and acts.

#include <cstdint>
#include <string>
#include <string_view>

namespace tandem::lipsync {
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
// scene::Stage): its scene is not said, so no screenplay is known to name
// its clip. Its puppet's mouth moves plainly (below).
bool HasClip(std::uint8_t lineFlags);

// Whether a V's line moves its mouth at all, by how its scene has it said
// (`scnDialogLineEvent`: `style` its scnDialogLineVisualStyle, `expression`
// its locVoiceoverExpression): not one heard in V's head only, nor from a
// radio or a screen. A bark's scene is not known: it moves.
bool SaidAloud(std::uint8_t style, std::uint8_t expression);

// ---- a line without its own clip: the plain movement ----
//
// The puppet plays a stretch of another line's clip of V's, there and back,
// for as long as the line is said: a mouth that talks, not these words.

// Why a line's own clip does not play.
enum class Miss : std::uint8_t {
  NoneMade, // the game has none for it (or a bark: HasClip)
  Fault,    // there may be one, and it could not be had
};
// Whether the plain movement is still said as `v lipsync`: only where the
// line's own clip was to be had. A line the game made no clip for is as
// good on its puppet as it can be.
bool SaysPlain(Miss miss);
// No set in the lipmap for V in the line's scene: the game made none, once
// the lipmap was read. (The set the scene itself names, `lipsync\en\…`, is
// in no archive.)
Miss NoSet(bool lipmapRead);

// V's voicetag in the lipmaps (`scnPlayerActorDef.voicetagId` of a scene's
// V): the sets listed under it are V's own.
inline constexpr std::uint64_t kVoicetagV = 1103967280742240864ull;
// A clip long enough to move the mouth by, and how many of V's sets (the
// lipmap's order) are tried for one.
inline constexpr float kPlainMinSeconds = 2.f;
inline constexpr std::size_t kPlainTries = 8;
bool PlainClipFits(float duration);

// Whether the mouth still moves `time` seconds into a line of `length`
// seconds (not positive: its end is not known, scene::kUnknownLineSeconds;
// its stop ends it sooner). No tail: it stops with the sound.
bool PlainPlays(float time, float length);
// The stand-in clip's time `time` seconds into the line: there and back
// between a tenth and nine tenths of it (its ends are a mouth at rest), so
// it never jumps.
float PlainClipTime(float time, float clipDuration);
// Where in that a line begins, in seconds: its own place, so that two lines
// one after the other do not make the same faces.
float PlainStart(std::uint64_t line);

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
