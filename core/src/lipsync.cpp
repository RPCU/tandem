#include "tandem/lipsync.hpp"

#include "tandem/protocol.hpp"

#include <cctype>

namespace tandem::lipsync {
Source SetSource(bool lipmapEntry, std::string_view voiceLanguage) {
  if (lipmapEntry)
    return Source::Lipmap;
  return voiceLanguage == "en-us" ? Source::Scene : Source::None;
}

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
} // namespace tandem::lipsync
