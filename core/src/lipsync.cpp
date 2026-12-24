#include "tandem/lipsync.hpp"

#include "tandem/protocol.hpp"
#include "tandem/scene.hpp"

#include <cctype>
#include <cmath>

namespace tandem::lipsync {
std::string LipmapPath(std::string_view voiceLanguage) {
  // The game's codes: two letters, a dash, two letters (en-us, pt-br, zh-cn).
  if (voiceLanguage.size() != 5 || voiceLanguage[2] != '-')
    return {};
  for (std::size_t i = 0; i < voiceLanguage.size(); ++i)
    if (i != 2 && !std::islower(static_cast<unsigned char>(voiceLanguage[i])))
      return {};
  return "base\\localization\\" + std::string(voiceLanguage) + ".lipmap";
}

std::int32_t SpeakingVoice(std::int32_t lookVoice, std::int32_t lookBody,
                           std::int32_t sessionBody) {
  for (const auto kind : {lookVoice, lookBody, sessionBody})
    if (kind == 1 || kind == 2)
      return kind;
  return 0;
}

bool HasClip(std::uint8_t lineFlags) { return (lineFlags & proto::kVoiceOverhead) == 0; }

bool FemaleFirst(std::int32_t voice, std::int32_t voiceMode) {
  if (voice != 1 && voice != 2)
    return false;
  const bool female = voice == 1;
  return voiceMode == 2 ? !female : female;
}

float ClipTime(std::uint64_t nowUs, std::uint64_t startUs) {
  return nowUs <= startUs ? 0.f : static_cast<float>(nowUs - startUs) / 1'000'000.f;
}

bool Plays(float time, float duration) {
  const float length = duration > 0.f ? duration : kMaxSeconds;
  return time >= 0.f && time <= length + kTailSeconds;
}

bool SaidAloud(std::uint8_t style, std::uint8_t expression) {
  // scnDialogLineVisualStyle: radio 2, globalTV 3, innerDialog 5,
  // globalTVAlwaysVisible 8; locVoiceoverExpression: InnerDialog 2, Radio 6,
  // GlobalTV 7 (a call is 1, V on a CB radio 8: V's own mouth).
  const bool silentStyle = style == 2 || style == 3 || style == 5 || style == 8;
  return !silentStyle && expression != 2 && expression != 6 && expression != 7;
}

bool SaysPlain(Miss miss) { return miss == Miss::Fault; }

Miss NoSet(bool lipmapRead) { return lipmapRead ? Miss::NoneMade : Miss::Fault; }

bool PlainClipFits(float duration) {
  return std::isfinite(duration) && duration >= kPlainMinSeconds;
}

bool PlainPlays(float time, float length) {
  return time >= 0.f && time < (length > 0.f ? length : scene::kUnknownLineSeconds);
}

float PlainClipTime(float time, float clipDuration) {
  if (!(clipDuration > 0.f) || !(time > 0.f))
    return clipDuration > 0.f ? 0.1f * clipDuration : 0.f;
  const float span = 0.8f * clipDuration;
  const float into = std::fmod(time, 2.f * span);
  return 0.1f * clipDuration + (into <= span ? into : 2.f * span - into);
}

float PlainStart(std::uint64_t line) {
  // The ids' low digits are alike (…2B6000): mixed first.
  return static_cast<float>((line * 0x9E3779B97F4A7C15ull) >> 54) / 100.f; // 0 to 10.23
}
} // namespace tandem::lipsync
