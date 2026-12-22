#pragma once

// A car's radio between two games (docs/architecture/vehicles.md, "Radio"):
// which song a driver's track names.

#include <cstdint>
#include <span>

namespace tandem::radio {
// One song of the audio metadata's `radio_tracks_metadata` (research
// vehicles.md §13.426, §13.441): its Wwise event (`trackEventName`, the name
// RequestSongOnRadioStation takes) and the key GetRadioReceiverTrackName
// answers for it (`primaryLocKey`, +0x10 of its 0x20 bytes).
struct Track {
  std::uint64_t event{};
  std::uint64_t key{};
};

// What a driver's track (a key: what their car's radio says it plays, sent
// as it is) names in this game's songs.
enum class Named : std::uint8_t {
  Song,    // one song: `event`
  NoTrack, // the key is none: nothing to ask for
  Unknown, // no song has that key here (another game's table, a mod's song)
  Shared,  // songs of more than one event share the key: which is not known
};
struct SongOf {
  Named named{};
  std::uint64_t event{}; // Song: the event to ask for; else 0
  std::uint32_t songs{}; // how many distinct events have the key
};
// The song a key names: one event, however many rows hold it; none, or more
// than one, said as such (never a guess).
SongOf SongForKey(std::span<const Track> tracks, std::uint64_t key);
} // namespace tandem::radio
