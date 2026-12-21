#pragma once
// The point of the song a car's radio plays: read on the driver's game, set
// on a passenger's (radio_song.cpp; research vehicles.md §13.409, measured
// on 2.51 offline).

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include <RED4ext/Api/v1/PluginHandle.hpp>
#include <RED4ext/Api/v1/Sdk.hpp>

#include <cstdint>
#include <string>

namespace tandem::plugin::engine {
// At plugin load: the sound engine's PostEvent hooked when its code is the
// one measured, to keep the playing ids of the sounds whose point can be
// read, and to ask that point of the radio's songs. A pass-through
// otherwise. For the startup line: "hooked" or
// "off (why)".
std::string InstallRadioSong(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
void RemoveRadioSong(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
// At the first frame (access.cpp). Off on a mismatch, with the reason.
bool CheckRadioSong();
// Every frame (main.cpp), game thread: the radio's songs read from the
// audio metadata once it is loaded, after which each of their posts asks
// the sound engine for its point.
void RunRadioSong();

// Game thread. The point, in ms from its start, of the song the vehicle's
// radio plays; -1 when the feature is off, the radio plays nothing, or its
// song's point cannot be read.
std::int32_t RadioSongMs(void *vehicle);
// Game thread. Why the point of the vehicle's song is read or not, in words
// (feature off, no song, its sound not seen posted, posted without a point).
std::string RadioSongWhy(void *vehicle);
// Moves the vehicle's song to `ms` from its start; false when it cannot.
bool SeekRadioSong(void *vehicle, std::int32_t ms);
} // namespace tandem::plugin::engine
