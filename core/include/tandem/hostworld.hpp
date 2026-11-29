#pragma once

// The host's world on a guest (docs/architecture/story.md, "The host's
// world"; engine facts: engine-knowledge §13.191). Rules only: the scripts
// read and set the facts (QuestsSystem) and the community entries
// (Codeware's WorldStateSystem); this says which, and what to do.
//
// The catalogue (core/src/host_world_catalog.inc) is generated from the
// game data by tools/archive/worldstate.py: the world-visible facts (written
// by the story, read by the open world a frozen guest runs), the
// community entries only story phases switch, and the world nodes and
// prefab variants only story phases show, hide or toggle (their state is
// questWorldStateSystem's, §13.193). Both games compile the same one in; a
// message carries its hash.

#include "tandem/protocol.hpp"

#include <cstdint>
#include <map>
#include <optional>
#include <set>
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

// The world nodes only the story shows or hides (node refs, for
// CreateNodeRef), the prefabs whose variants only the story toggles (each
// once), and those variants: a prefab's index and the variant's name.
struct Variant {
  std::uint16_t prefab{};
  std::string_view name;
};
std::span<const std::string_view> Nodes();
std::span<const std::string_view> Prefabs();
std::span<const Variant> Variants();
// A name's CName hash (FNV-1a 64; "None" and "" are 0), as the variants'
// states are keyed.
std::uint64_t NameHash(std::string_view name);

// What a game's questWorldStateSystem holds (§13.193), as the plugin read
// it: every world node a quest showed or hid (its global node hash), and
// every prefab's variants a quest toggled (the variant's CName hash).
struct WorldState {
  struct Node {
    std::uint64_t node{};
    bool show{};
  };
  struct VariantState {
    std::uint64_t name{};
    bool show{};
  };
  struct Prefab {
    std::uint64_t node{};
    std::vector<VariantState> variants;
  };
  std::vector<Node> nodes;
  std::vector<Prefab> prefabs;
};

// A catalogue node's or variant's state in one game's world: never set by a
// quest (the world's own), hidden, shown.
enum class Shown : std::int8_t { Unset = -1, Hidden = 0, Shown = 1 };

// The catalogue's node and prefab refs as this game resolves them (a global
// node hash each; 0: it names nothing here), and what a WorldState says of
// the catalogue's nodes and variants, by their indices.
class Keys {
public:
  Keys();
  void Node(std::uint16_t index, std::uint64_t hash);
  void Prefab(std::uint16_t index, std::uint64_t hash);
  std::uint64_t NodeHash(std::uint16_t index) const;
  std::uint64_t PrefabHash(std::uint16_t index) const;
  // How many nodes and prefabs were resolved to something.
  std::size_t Resolved() const;
  std::vector<Shown> NodesOf(const WorldState &state) const;
  std::vector<Shown> VariantsOf(const WorldState &state) const;

private:
  std::vector<std::uint64_t> m_nodes, m_prefabs;
};

// The host's world nodes and variants to say (the ones its quests set).
proto::HostWorldNodes NodesMessage(const std::vector<Shown> &nodes,
                                   const std::vector<Shown> &variants);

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

  // The host's world nodes and variants (HostWorldNodes). False when they
  // cannot be applied (another catalogue).
  bool HostNodes(const proto::HostWorldNodes &message);
  bool NodesHeard() const { return m_nodesHeard; }
  bool NodesUsable() const { return m_nodesHeard && m_nodesSameCatalogue; }
  // Our world's state of a node or variant now; what to set (true: show,
  // false: hide; none: leave it). One the host's story never set is left
  // as ours: its default is the world data's, which is not known here
  // (counted: OursOnly).
  std::optional<bool> WantNode(std::uint16_t index, Shown ours);
  std::optional<bool> WantVariant(std::uint16_t index, Shown ours);
  std::optional<Shown> BeforeNode(std::uint16_t index) const;
  std::optional<Shown> BeforeVariant(std::uint16_t index) const;
  // Nodes and variants our story set that the host's never did (left as ours).
  std::size_t OursOnly() const { return m_oursOnlyNodes.size() + m_oursOnlyVariants.size(); }
  void Reset() { *this = Overlay{}; }

private:
  std::optional<bool> Want(std::uint16_t index, Shown ours, const std::vector<Shown> &host,
                           std::map<std::uint16_t, Shown> &before,
                           std::set<std::uint16_t> &oursOnly);

  bool m_heard{}, m_sameCatalogue{};
  bool m_nodesHeard{}, m_nodesSameCatalogue{};
  std::vector<Shown> m_hostNodes, m_hostVariants; // by catalogue index
  std::map<std::uint16_t, Shown> m_beforeNodes, m_beforeVariants;
  std::set<std::uint16_t> m_oursOnlyNodes, m_oursOnlyVariants;
  std::vector<std::int32_t> m_hostFacts;   // by catalogue index
  std::vector<std::uint8_t> m_hostEntries; // 0 inactive, 1 + phase index… (phase+1)
  std::map<std::uint16_t, std::int32_t> m_beforeFacts;
  std::map<std::uint16_t, bool> m_beforeEntries;
  std::size_t m_factsChanged{}, m_entriesChanged{};
};
} // namespace tandem::hostworld
