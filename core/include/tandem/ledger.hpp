#pragma once

// The death ledger (docs/architecture/regions.md §14): the placed NPCs that
// died in the session, so that the same dead stay dead in every game, also
// where its player was not there to see it. An NPC is in it by the id its
// owner named (proto::NpcPlaced: a member id of its entity's or community
// entry's, regions::OfEntry); the random crowd never is.
//
//   Deaths   the ledger as one endpoint has it: the host's is the record
//            (it stamps and orders every death), a guest's what it heard.
//            Bounded: the newest proto::kMaxDeaths by the host's order.
//   Body     whether a game shows a body where an NPC of the ledger fell.
//
// It lasts the session: nothing of it is written to a save (the games keep
// their own copy of each dead NPC hidden, they never kill it).

#include "tandem/protocol.hpp"

#include <cstddef>
#include <cstdint>
#include <map>
#include <optional>
#include <set>
#include <vector>

namespace tandem::ledger {
// A body is shown where a placed NPC fell for this long after its death
// (host clock): after it the place is empty, as the game leaves it once its
// player has been away.
inline constexpr std::uint64_t kBodyForUs = 600'000'000;
// ...to a V within kBodyIn of it, until that V is beyond kBodyOut; at most
// kMaxBodies at a time (the nearest).
inline constexpr float kBodyIn = 70.f;
inline constexpr float kBodyOut = 100.f;
inline constexpr std::size_t kMaxBodies = 8;

class Deaths {
public:
  // The host: a death its owner reported (its NPC's), stamped and kept.
  // None: that entity is in the ledger already (a knock-out its death
  // follows is stamped anew: Takes), or names none.
  std::optional<proto::NpcDeath> Record(proto::NpcDeath death, proto::PlayerId by,
                                        std::uint64_t hostUs);
  // Anyone: the host's word (stamped). True when it is news.
  bool Note(const proto::NpcDeath &death);

  bool Has(std::uint64_t entity) const { return m_deaths.contains(entity); }
  // Whether `death` is news for its entity: none kept, or a knock-out kept
  // that this death follows (the NPC killed where it lay; never back from
  // dead to knocked out: npcs::BodyTakes).
  bool Takes(const proto::NpcDeath &death) const;
  const proto::NpcDeath *Find(std::uint64_t entity) const;
  // The deaths of a community entry's members (regions::OfEntry: each NPC
  // of an entry with a count is in the ledger by its own member id, and our
  // own copies of them all go by the entry's): how many, and whose game
  // ran one of them (the host's if it ran any, as a quest NPC of ours is
  // kept out only for the host's: else the oldest's; kNoPlayer: none).
  struct EntryDeaths {
    std::size_t count{};
    proto::PlayerId by{proto::kNoPlayer};
    friend bool operator==(const EntryDeaths &, const EntryDeaths &) = default;
  };
  EntryDeaths OfEntry(std::uint64_t entry) const;
  // Oldest first, as a late joiner is told.
  std::vector<proto::NpcDeath> InOrder() const;
  // The same on the host and on a guest that heard everything.
  std::uint32_t Digest() const;
  std::size_t Size() const { return m_deaths.size(); }
  bool Empty() const { return m_deaths.empty(); }
  // The order of the newest death stamped or heard (0: none yet).
  std::uint32_t LastOrder() const { return m_next - 1; }
  // The host's save load inside the session (proto::WorldRewound): every
  // death up to order `through` is forgotten, and none that old is taken
  // again; the orders go on (a later death of one of those NPCs is a new
  // entry, numbered after them). The digests of the host and of a guest
  // that forgot the same agree. True when one was dropped.
  bool Forget(std::uint32_t through);
  void Clear();

private:
  // Beyond the cap the oldest goes (the lowest order).
  void Trim();

  std::map<std::uint64_t, proto::NpcDeath> m_deaths; // by entity
  std::uint32_t m_next{1};
  // The highest order ever dropped: nothing that old comes back.
  std::uint32_t m_floor{};
};

// Whether the game of player `you` shows a body for this death now: not its
// own kill's (its world has the real one), only while it is recent.
bool ShowsBody(const proto::NpcDeath &death, proto::PlayerId you, std::uint64_t hostUs);

// The placed NPCs whose body our V may have looted here: laid once more, it
// would be rolled and looted once more, so it is laid with nothing on it. By
// person, never by its death's age: a knock-out its death follows is stamped
// anew (Deaths::Record), and it is the same body. Let go once the session
// holds no death of it (the host's save load): it lives, and dies anew.
class Looted {
public:
  // Our V took something of its body.
  void Note(std::uint64_t entity) { m_entities.insert(entity); }
  // A save of ours loaded inside the session: our V has what it had when it
  // saved, looted from any of the dead of now for all we know.
  void Loaded(const Deaths &deaths);
  void Keep(const Deaths &deaths);
  bool Has(std::uint64_t entity) const { return m_entities.contains(entity); }
  void Clear() { m_entities.clear(); }

private:
  std::set<std::uint64_t> m_entities;
};

// Whether our V took something of a body laid `laidFor` seconds ago: it held
// `before` things at the last look (below 0: none yet) and holds `now` (below
// 0: it is not here). Nobody loots it in its first kLootLocked seconds (what
// it loses then fell from its hands). Not known counts as taken: never looked
// at by kLootUnknown, or gone.
inline constexpr float kLootLocked = 2.f;
inline constexpr float kLootUnknown = 2.5f;
bool LootTaken(std::int32_t before, std::int32_t now, float laidFor);

// The deaths whose body the game of `you` shows with its V at `at`: those
// ShowsBody accepts within kBodyIn (kBodyOut for the ones in `shown`, which
// it shows already), the nearest kMaxBodies.
std::vector<proto::NpcDeath> Bodies(const std::vector<proto::NpcDeath> &deaths, proto::PlayerId you,
                                    std::uint64_t hostUs, const proto::Vec3 &at,
                                    const std::vector<std::uint64_t> &shown);
} // namespace tandem::ledger
