#pragma once

// The host's world on a guest (docs/architecture/story.md, "The host's
// world"; engine facts: engine-knowledge §13.191). Rules only: the scripts
// read and set the facts (QuestsSystem) and the community entries
// (Codeware's WorldStateSystem); this says which, and what to do.
//
// The catalogue (core/src/host_world_catalog.inc) is generated from the
// game data by tools/archive/worldstate.py: the world-visible facts (written
// by the story, read by the open world a frozen guest runs) and the
// community entries only story phases switch. Both games compile the same
// one in; a message carries its hash.

#include "tandem/protocol.hpp"

#include <cstdint>
#include <map>
#include <optional>
#include <span>
#include <string_view>
#include <vector>

namespace tandem::hostworld {
// A community entry of the story's: the community's node ref (its text, for
// CreateNodeRef), the entry ("None": the whole community), the phases the
// story sets it to ("a|b", empty: none named).
struct Entry {
  std::string_view ref;
  std::string_view entry;
  std::string_view phases;
};

std::span<const std::string_view> Facts();
std::span<const Entry> Entries();
// FNV-1a 32 over every name of the catalogue, in order.
std::uint32_t CatalogueHash();
std::optional<std::uint16_t> FactIndex(std::string_view name);
// An entry's phases, split; the phase index for a name (1-based, 0: not one).
std::vector<std::string_view> PhasesOf(const Entry &entry);
std::uint8_t PhaseIndex(const Entry &entry, std::string_view phase);

// Classification of a fact name the catalogue does not hold (a mod's, a
// later patch's): never overlaid. Exposed for the doctests and the tool's
// rules, mirrored from tools/archive/worldstate.py's NOT_WORLD: a V's, an
// install's or a save's own.
bool IsVsOwn(std::string_view fact);

// The host: what its game reads, a part at a time (the scripts read a few
// facts and entries a tick). Message() is the whole state; Changed() says
// whether it differs from what was last taken.
class Reader {
public:
  void Fact(std::uint16_t index, std::int32_t value);
  // `phase`: the one phase the entry names now (empty: none, or several).
  void Entry(std::uint16_t index, bool active, std::string_view phase);
  bool Changed() const { return m_changed; }
  // The state to send (and Changed() false until the next difference).
  proto::HostWorld Take();
  std::size_t ActiveEntries() const;

private:
  std::map<std::uint16_t, std::int32_t> m_facts;  // non-zero only
  std::map<std::uint16_t, std::uint8_t> m_active; // active entry → phase (0: none)
  bool m_changed{};
};

// What a guest's game should do to one fact or entry now.
enum class Act : std::int32_t { None = 0, Activate = 1, Deactivate = 2 };

// A guest's overlay. Every catalogue fact takes the host's value, every
// story entry the host's active state (and its phase when said). Nothing is
// put back: the trip home loads the guest's own save (progression.md, "The
// trip home"). What our game had before the first change is kept, for the
// scenarios' check of the save after the trip home (Before*).
class Overlay {
public:
  // The host's word. False when it cannot be applied (another catalogue).
  bool Host(const proto::HostWorld &message);
  bool Heard() const { return m_heard; }
  bool Usable() const { return m_heard && m_sameCatalogue; }
  // Our game's value now; the value to set (none: leave it).
  std::optional<std::int32_t> WantFact(std::uint16_t index, std::int32_t ours);
  // Our entry's state now; what to do.
  Act WantEntry(std::uint16_t index, bool ours);
  // The phase to set on an entry we keep active (empty: none).
  std::string_view WantPhase(std::uint16_t index) const;
  // What our game had at its first read (the save's world), for the check.
  std::optional<std::int32_t> BeforeFact(std::uint16_t index) const;
  std::optional<bool> BeforeEntry(std::uint16_t index) const;
  std::size_t FactsChanged() const { return m_factsChanged; }
  std::size_t EntriesChanged() const { return m_entriesChanged; }
  void Reset() { *this = Overlay{}; }

private:
  bool m_heard{}, m_sameCatalogue{};
  std::vector<std::int32_t> m_hostFacts;   // by catalogue index
  std::vector<std::uint8_t> m_hostEntries; // 0 inactive, 1 + phase index… (phase+1)
  std::map<std::uint16_t, std::int32_t> m_beforeFacts;
  std::map<std::uint16_t, bool> m_beforeEntries;
  std::size_t m_factsChanged{}, m_entriesChanged{};
};
} // namespace tandem::hostworld
