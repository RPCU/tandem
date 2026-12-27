#include "tandem/weather.hpp"

#include "tandem/protocol.hpp"

#include <cmath>

namespace tandem::weather {
bool SetsWetness(float ours, float hosts) {
  if (hosts == proto::kNoWetness || !proto::WetnessFits(hosts) || !std::isfinite(ours) ||
      ours < 0.f || ours > 1.f)
    return false;
  return std::fabs(ours - hosts) > kWetnessSlack;
}

float BlendSeconds(float blend, bool gameHours) {
  return gameHours ? blend * 3600.f / kDayRate : blend;
}

Sky Said(Sky sky) {
  if (sky.from == 0 || sky.from == sky.to || !(sky.blend > 0.f) || !(sky.progress >= 0.f) ||
      !(sky.progress < 1.f))
    return {.to = sky.to};
  sky.blend = std::fmin(sky.blend, proto::kMaxWeatherBlend);
  return sky;
}

proto::World AsOf(proto::World said, float seconds) {
  if (said.weatherFrom == 0 || said.timePaused || !(said.weatherBlend > 0.f) || !(seconds > 0.f))
    return said;
  said.weatherProgress += seconds / said.weatherBlend;
  if (!(said.weatherProgress < 1.f)) {
    said.weatherFrom = 0;
    said.weatherBlend = 0.f;
    said.weatherProgress = 1.f;
  }
  return said;
}

Follow FollowHost(const Seen &seen) {
  if (!seen.same) {
    if (seen.first || seen.hostChanged)
      return Follow::Lay;
    return seen.sinceSet > kSettle ? Follow::SetBack : Follow::Wait;
  }
  if (seen.ours < 0.f)
    return Follow::Wait; // the same name is all we can tell
  if (seen.first)
    return Follow::Lay;
  return seen.fresh && std::fabs(seen.ours - seen.hosts) > kSkySlack ? Follow::Lay : Follow::Wait;
}
} // namespace tandem::weather
