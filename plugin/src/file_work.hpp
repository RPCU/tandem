#pragma once

// File work kept off the game thread (docs/architecture/netcode.md, "Frame
// cost"). Through Wine a file's open, write or rename can take 100 ms and
// more while another process reads it: the test pilot's state, written 20
// times a second from the script tick, froze the driver's game for 116 to
// 280 ms on every ride (riderec-61 to 64). A thread of its own polls the
// command file (tools/game.sh cmd) and writes the pilot's state; the game
// thread only queues and takes, under a lock never held across file work.

#include <filesystem>
#include <functional>
#include <string>

namespace tandem::plugin::filework {
// At load, once the paths are known (main.cpp), and at unload.
void Start(const std::filesystem::path &commandFile, const std::filesystem::path &pilotStateFile);
void Stop();

// Game thread: the oldest command the thread took from the command file
// (its first line, the file then removed), "" when none. Polled every 20 ms.
std::string TakeCommand();

// Any thread: pilot.state replaced whole with this line (a rename, so a
// reader never sees half a line); only the newest line waiting is written.
// False: no pilot state file in this game (not started).
bool WritePilotState(std::string line);
// Any thread: pilot.state removed (the pilot went off), after any write
// queued before it.
void ClearPilotState();
// Any thread: `job` run on the file thread, after the jobs posted before it
// (a test's record written whole: ride_record.cpp). False: the thread is not
// running (not started, or stopped): nothing posted.
bool Post(std::function<void()> job);
} // namespace tandem::plugin::filework
