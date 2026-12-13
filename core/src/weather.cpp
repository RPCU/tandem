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
} // namespace tandem::weather
