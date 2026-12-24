#pragma once
// A V's line on its puppet's face (core tandem/lipsync.hpp; research
// docs/research/engine/story.md §13.331): the line's own lipsync clip, as
// a running scene plays it on its actor, without a scene. The plugin loads
// the line's scene (its screenplay names the clip, its player actor the
// voicetag), the set (the voice language's lipmap entry), attaches the set to the puppet's animated
// components
// (`entSceneAnimSetEvent`, add) and, every frame of the line, hands its
// face graph an `animMixerSlotParams` with the clip at the line's time
// (`entAnimGraphCustomDataEvent`), which the facial mixer slot plays in its
// lipsync slot; at the line's end the set is detached (the same event,
// remove). Feature `lipsync` (the three classes' sizes, the code that reads
// the hand-built fields); off, or a line whose clip cannot be played,
// registers `v lipsync`. A line without its own clip (a bark, one the game
// made none for, a failed load) moves the mouth plainly for as long as it is
// said: another clip of V's, there and back. Game thread only.

#include <cstdint>
#include <string>

#include <RED4ext/Handle.hpp>
#include <RED4ext/Scripting/Natives/entEntity.hpp>

namespace tandem::plugin::engine {
// The first frame (CheckAccess).
bool CheckLipsync();
// A V's line begins on `speaker` (its puppet): `line` the line's string id,
// `scene` its scene's path hash (0: not known), `ownClip` false for a bark
// (lipsync::HasClip), `femaleFirst` which clip (lipsync::FemaleFirst),
// `seekSeconds` how far into the line it is now, `length` its seconds (0:
// not known), `voiceLanguage` the voice-over setting (`en-us`…). A line already on
// that speaker is replaced.
void LipsyncSpeak(const RED4ext::Handle<RED4ext::ent::Entity> &speaker, std::uint64_t line,
                  std::uint64_t scene, bool ownClip, bool femaleFirst, float seekSeconds,
                  float length, const std::string &voiceLanguage);
// The line on this entity stops (its voice was stopped; `line` 0: any).
void LipsyncStop(std::uint64_t entity, std::uint64_t line);
// Every frame (main.cpp): each line moves on, loads, plays or ends (a
// speaker gone ends its line).
void RunLipsync();
} // namespace tandem::plugin::engine
