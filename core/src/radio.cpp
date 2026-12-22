#include "tandem/radio.hpp"

#include <algorithm>
#include <vector>

namespace tandem::radio {
SongOf SongForKey(std::span<const Track> tracks, std::uint64_t key) {
  if (key == 0)
    return {Named::NoTrack, 0, 0};
  std::vector<std::uint64_t> events;
  for (const auto &track : tracks)
    if (track.key == key && track.event != 0 &&
        std::find(events.begin(), events.end(), track.event) == events.end())
      events.push_back(track.event);
  const auto songs = static_cast<std::uint32_t>(events.size());
  if (songs == 0)
    return {Named::Unknown, 0, 0};
  if (songs > 1)
    return {Named::Shared, 0, songs};
  return {Named::Song, events.front(), 1};
}
} // namespace tandem::radio
