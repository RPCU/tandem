#pragma once

#include <cstdint>

// Simulated time, for tandem-tests and `tandem-peer sim-fuzz`: a wait costs
// nothing, thirty seconds of a session take the time its endpoints compute,
// and a busy machine no longer changes what a game sees. Every thread that
// waits (enet_host_service, a socket select, sleep_for) hands the clock on;
// once all of them wait and no socket has anything to read, it jumps to the
// first of their deadlines. The sockets stay real. Neither core nor ENet
// knows: the linker sends their calls here (peer/CMakeLists.txt,
// tandem_simulated_time).
// docs/architecture/testing.md, "Simulated time".

namespace tandem::sim {
// From the machine's clock (how every program starts) to a simulated one,
// which goes on from the same moment.
void SimulateTime();
bool TimeIsReal();
// Simulated time begins again: what is played next is played as at the start
// of a program (a fuzz's seed as when it runs alone). With no session alive.
void RestartTime();
// How often a RealTime (below) was taken so far.
std::uint64_t RealTimesTaken();

// The machine's clock for as long as it lives: for what measures the
// machine, or waits for a thread that blocks on something else than time or
// a socket. Taken before any session is made: simulated time runs ahead of
// the machine's, so the clock goes back here.
class RealTime {
public:
  RealTime();
  ~RealTime();
  RealTime(const RealTime &) = delete;
  RealTime &operator=(const RealTime &) = delete;
};
} // namespace tandem::sim
