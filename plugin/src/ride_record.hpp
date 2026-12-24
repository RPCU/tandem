#pragma once

// (test: "vehicle ride record SECONDS", vehicles.md "The ride's frame") The
// remote car's drawing, frame by frame, with what it drew from, every
// remote VehicleState as it came, and our own car's states as we stamp
// them, for SECONDS, to a CSV of its own (recordings/ride-HHMMSS.csv next to
// the command file), never the log: what a replay through core needs to say
// which term moves a passenger's car unevenly. Any thread.

#include "tandem/protocol.hpp"
#include "tandem/vehicle.hpp"

#include <cstdint>
#include <filesystem>
#include <string>

namespace tandem::plugin::ride {
// Starts a record of `seconds` (at most 60) into `directory`; false when one
// runs. Its file is written when the time is up, by the first call after it.
bool Start(float seconds, const std::filesystem::path &directory);
bool On();
// The file the last record went to ("" before the first).
std::string LastFile();

// One draw of a remote car (Runtime::VehicleOf).
struct Draw {
  proto::PlayerId player{};
  std::uint64_t engineFrame{};
  std::uint64_t clockUs{};     // our clock read at the call (net::NowUs)
  std::uint64_t frameUs{};     // the frame's beginning on our clock (Runtime::FrameUs)
  std::uint64_t frameStepUs{}; // it less the last frame's (Runtime::FrameStepUs)
  std::uint64_t hostNowUs{};   // the host clock at the frame's moment
  std::uint64_t delayUs{};
  std::uint64_t bodyDelayUs{};   // the driver's body's: the delay's floor
  std::uint64_t targetDelayUs{}; // the delay the body's track moves toward
  std::uint64_t targetUs{};      // hostNow less the delay
  sync::VehicleTrack::Trace trace;
  sync::VehicleView view;
};
void NoteDraw(const Draw &draw);
// A remote car's state as it came (Runtime::PushRemoteVehicle).
void NoteState(const proto::VehicleState &state, std::uint64_t clockUs, std::uint64_t hostNowUs);
// Our own car's state as we stamp it (Runtime::SubmitLocalVehicle).
void NoteLocal(const proto::VehicleState &state, std::uint64_t engineFrame, std::uint64_t clockUs,
               std::uint64_t frameUs, std::uint64_t frameStepUs);
// What a drawn frame shows (the camera watch, in PreRenderUpdate): the car
// our V is mounted to where it is drawn, and the camera in its frame (along,
// across, up), with the dashboard's move on the screen, and the forward
// speed and share of top speed in its runtime data (assumed fields: NaN when
// unread).
void NoteSeen(std::uint64_t engineFrame, std::uint64_t clockUs, std::uint64_t frameUs,
              float worldStepS, std::uint64_t frameStepUs, float x, float y, float z, float along,
              float across, float up, double dashPx, float forward, float share);
// Writes the file when the time is up (Runtime::NoteEngineFrame calls it on
// every engine frame, so a record ends even when no car is drawn any more).
void Poll(std::uint64_t clockUs);
} // namespace tandem::plugin::ride
