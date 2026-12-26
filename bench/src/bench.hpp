#pragma once

// The bench's own side of the plugin on Linux (bench.cpp, partner.cpp):
// time, the net thread's turns, the wire between the test's games.

#include "tandem/endpoint.hpp"

#include <cstdint>
#include <map>
#include <memory>
#include <string>
#include <vector>

namespace bench {
std::uint64_t NowNs();
void Advance(std::uint64_t ns);
// One pass of the net thread, to its end (nothing without one, or asleep).
void NetPass();
bool NetRuns();
// The endpoint our game's net thread runs (null: none).
tandem::Endpoint *Ours();
// The one it opens (Endpoint::Host, Join), and its end.
std::unique_ptr<tandem::Endpoint> OurEndpoint(tandem::Identity identity, bool host,
                                              tandem::Timing timing);
void OursGone(tandem::Endpoint *endpoint);
// Every line the plugin logged, "warning: " and "error: " before theirs.
std::vector<std::string> &Logged();
// "[date time] [info    ] [     1] [tandem] " at the bench's time, as the game's log has it.
std::string LogStamp();
// The engine's functions asked and not here, and how often.
std::map<std::string, std::uint32_t> &EngineCalls();
// Before each native the scripts call: the net thread's pass between two of
// them, when a test asked for it (TandemBench.NetBetweenNatives).
void BeforeNative();
// After a native that gave the scripts a list: a pass, when a test asked for
// it (TandemBench.NetAfterLists): what they read next is newer than the list.
void AfterList();
} // namespace bench
