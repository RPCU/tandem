#pragma once

// The run record (docs/architecture/recordings.md): a test game's every
// session, kept small, so that a question asked later is answered offline.
// Two files in recordings/runs/, TIME-ROLE: the wire trace (.ttrace, the
// net thread's trace::Recorder) and, here, the frames (.tframes,
// tandem/run_frames.hpp). On in a test game (tandem.ini test = on, unless
// run_record = off), never in a player's. Lines are built under a lock of
// ours, no engine call inside; the file thread writes them once a second.

#include "tandem/protocol.hpp"
#include "tandem/run_frames.hpp"

#include <filesystem>
#include <string>

namespace tandem::plugin::runs {
// Makes the folder and lets the oldest runs go (past kMostFiles or kMostBytes
// in it). Net thread, before a session's files are opened.
void Prepare(const std::filesystem::path &folder);
// A session's frames to `file` until End. Net thread.
void Begin(const std::filesystem::path &file, const std::string &role);
// `keep` false: its files, the wire trace beside them too (closed by then),
// are removed.
void End(bool keep);
bool On();

// Any thread; nothing when off.
void NoteFrame(const tandem::runs::Frame &frame); // PreBuckets, once a frame
void NoteCar(const tandem::runs::Car &car);       // Runtime::VehicleOf, as drawn
void NoteBody(const tandem::runs::Body &body);    // the movement controller
void NotePlaced(std::uint32_t id, tandem::runs::Holder holder);
} // namespace tandem::plugin::runs
