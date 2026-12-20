#include "tandem/lipsync.hpp"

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

bool FemaleFirst(std::int32_t body, std::int32_t voiceMode) {
  if (body != 1 && body != 2)
    return false;
  const bool female = body == 1;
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
