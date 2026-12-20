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

Follow FollowHost(bool hostChanged, bool set, float sinceSet) {
  if (hostChanged || !set)
    return Follow::Blend;
  return sinceSet > kSettle ? Follow::SetBack : Follow::Wait;
}
} // namespace tandem::weather
