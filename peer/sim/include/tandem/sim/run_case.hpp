#pragma once

// A recorded run as test cases (docs/architecture/recordings.md, "A run as a
// case"): one game's wire trace replayed through today's core, each thing it
// was told moves (a player, an NPC, a partner's car, a street car) with each
// state and when it came, and that game's own frames beside it; one of them,
// over some seconds, as a file tests/ride_replay.hpp reads.

#include "tandem/protocol.hpp"
#include "tandem/run_frames.hpp"
#include "tandem/trace.hpp"

#include <cstdint>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

namespace tandem::sim {
enum class Mover : std::uint8_t { Player, Npc, Car, Street };
std::string_view NameOf(Mover mover); // "player", "npc", "car", "street"

struct Told {
  std::uint64_t hostUs{}; // when it came, on the host's clock
  proto::PlayerState state;
  bool recovered{}; // events::RemoteState
};
struct Moved {
  Mover mover{};
  std::uint32_t id{};
  std::vector<Told> states;
  double Seconds() const;
  double Metres() const; // along its states
  double Fastest() const;
};
struct Heard {
  std::vector<Moved> things; // most metres first
  std::uint64_t startUs{};   // the first state's arrival, on the host's clock
  trace::Report report;      // the replay's: a diff may mean other states
};
Heard HeardIn(const trace::Trace &trace);

struct CaseOptions {
  std::string what;
  std::uint64_t fromUs{}, toUs{UINT64_MAX}; // on the host's clock
  // No frame file (a mock player's trace, an old one): frames made up, this
  // many a second, even.
  double fps{60.0};
};
// The host's clock at a time of the wall clock, by a run's frame file (its
// first line); none when no frame of it knew the host's.
std::optional<std::uint64_t> HostAtWall(const std::vector<runs::Entry> &entries,
                                        std::uint64_t wallMs);
// "" and `error` when there is nothing of it then.
std::string CaseOf(const Moved &thing, const std::vector<runs::Entry> &frames,
                   const CaseOptions &options, std::string &error);

// tandem-peer run-case TRACE [options].
int RunCaseMain(const std::vector<std::string> &args);
} // namespace tandem::sim
