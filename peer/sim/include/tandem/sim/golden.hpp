#pragma once

// Golden traces checked (docs/architecture/recordings.md, "Golden traces"):
// each trace replayed through today's core (tandem/trace.hpp) under the
// referee, and a host's and a guest's traces of one session compared as
// the simulated pairs are (PairCheck): what each endpoint keeps of the
// other, at each digest the guest heard, once the session had time to heal.

#include "tandem/endpoint.hpp"
#include "tandem/trace.hpp"

#include <string>
#include <utility>
#include <vector>

namespace tandem::sim {
// What both games must agree on, as each endpoint keeps it: (what, same).
// The bosses, the props' rests, the session's rules and level, the dead
// vendors, each player's kept word, each NPC the guest is shown.
std::vector<std::pair<std::string, bool>> EndpointRecords(const Endpoint &host,
                                                          const Endpoint &guest);

struct GoldenResult {
  std::vector<std::string> lines; // what to print: each trace's summary, then its findings
  std::size_t diffs{}, violations{}, pairFindings{}, traces{};
  std::size_t clockOff{}; // trace::Report::clockOff, every trace's
  bool Clean() const { return diffs == 0 && violations == 0 && pairFindings == 0; }
};

// Replays these traces (one session's: at most one host's) and checks them.
GoldenResult ReplayGolden(const std::vector<trace::Trace> &traces);
} // namespace tandem::sim
