#pragma once

// Per-player regions (docs/architecture/regions.md): each game runs the NPCs
// around its own V; players whose Vs are near each other are linked and see
// each other's NPCs as proxies; an NPC changes owner when its owner leaves
// it with another linked player near, or when its owner is gone.
//
// Pure rules, no network: the host's endpoint applies them to the positions
// it relays; tests and the mock player use them directly.

#include "tandem/protocol.hpp"

#include <algorithm>
#include <cstddef>
#include <map>
#include <set>
#include <utility>
#include <vector>

namespace tandem::regions {
// Metres. kTake < kRadius < kKeep < kLose: an NPC between two players does
// not bounce, and a hand-over is asked for before its owner would drop it.
inline constexpr float kRadius = 60.f; // a region: whose crowd and streets these are
// What a game shares of its NPCs around its V, and holds back of its own
// inside a higher-ranked linked player's: the 100 m within which both
// screens show the same people (kShare < kLose; kept by the scripts,
// TandemRegionRules.Share).
inline constexpr float kShare = 100.f;
inline constexpr float kLinkIn = 150.f;  // two Vs closer than this: linked
inline constexpr float kLinkOut = 190.f; // linked Vs farther than this: unlinked
inline constexpr float kKeep = 80.f;     // an owner keeps its NPC while its V is within this
inline constexpr float kTake = 55.f;     // another player takes it over when this close to it
inline constexpr float kLose = 130.f;    // an owner stops sharing an NPC farther than this
// A lower-ranked game's own crowd is off while its V is this deep in a
// higher-ranked linked player's region, and back on beyond the radius.
inline constexpr float kQuietIn = 45.f;
// An owner linked with nobody still tells the host where its NPCs and its
// vehicles are, this often (microseconds): the record a link shows them from.
inline constexpr std::uint64_t kApartStatesUs = 1'000'000;

// An NPC's session id: the announcing game's player id minus one in the top
// 8 bits, that game's own counter below. The host's ids are below 2^24.
inline constexpr std::uint32_t kNpcCounterBits = 24;
inline constexpr proto::NpcId MakeNpcId(proto::PlayerId announcer, std::uint32_t counter) {
  return (((announcer - 1) & 0xFFu) << kNpcCounterBits) | (counter & 0xFFFFFFu);
}
// The counter of our next NPC's id after `last`: never 0 (an id 0 names no
// NPC), never one given before in the session until all 16777215 were. The
// plugin keeps it: a save loaded inside the session makes the scripts anew
// while the session's record still holds the ids they gave (research
// §13.349; traffic::NextCounter for vehicles).
inline constexpr std::uint32_t NextNpcCounter(std::uint32_t last) {
  return (last & 0xFFFFFFu) >= 0xFFFFFFu ? 1u : (last & 0xFFFFFFu) + 1u;
}
// The counter of an NPC's or a vehicle's id (its low 24 bits).
inline constexpr std::uint32_t CounterOf(std::uint32_t id) { return id & 0xFFFFFFu; }
// Host: the highest counters of the NPC and vehicle ids a player id has
// announced in the session (high-water marks: never lowered, the ids gone
// included), told to a game welcomed under that id (Welcome::npcFloor,
// trafficFloor).
struct IdFloors {
  std::uint32_t npc{};
  std::uint32_t traffic{};
  void NoteNpc(proto::NpcId id) { npc = std::max(npc, CounterOf(id)); }
  void NoteTraffic(std::uint32_t id) { traffic = std::max(traffic, CounterOf(id)); }
  bool operator==(const IdFloors &) const = default;
};
// Where such a counter (an NPC's, a vehicle's: 24 bits) stands for a game
// welcomed with `floor` (Welcome::npcFloor, trafficFloor): past every id the
// session's record held under its player id (an earlier run of that game
// that crashed and came back as the same player, or a player that left:
// heirs may still run those), however long the session has run. `last`:
// the counter as it is (0: nothing given in this run of the game); kept when
// ahead already (a link dropped and back, a save loaded: the same run). The
// next id is NextNpcCounter (traffic::NextCounter) of it: past 2^24 - 1 ids
// in a session the counter wraps to 1.
std::uint32_t SeedCounter(std::uint32_t last, std::uint32_t floor);
// The game that announced an NPC: its owner until the host says otherwise.
inline constexpr proto::PlayerId Announcer(proto::NpcId npc) {
  return (npc >> kNpcCounterBits) + 1;
}

// Host: how many ids of the announcer's range `first`..`last` a record keyed
// by id holds, and whether that is `most` or more: a new one of that player's
// is not taken then. A resync's set (NpcSet, TrafficSet) carries no more, and
// a game shares a tenth of it (npcs::kMaxShared, traffic::kMaxAnnounced): only
// a changed game comes there, whose announcements filled the host's memory.
template <class Record>
bool Full(const Record &record, std::uint32_t first, std::uint32_t last, std::size_t most) {
  std::size_t count = 0;
  for (auto at = record.lower_bound(first); at != record.end() && at->first <= last; ++at)
    if (++count >= most)
      return true;
  return false;
}
template <class Record> bool NpcsFull(const Record &record, proto::PlayerId announcer) {
  return Full(record, MakeNpcId(announcer, 0), MakeNpcId(announcer, 0xFFFFFFu), proto::kMaxNpcSet);
}
template <class Record> bool TrafficFull(const Record &record, proto::PlayerId announcer) {
  return Full(record, proto::MakeTrafficId(announcer, 0),
              proto::MakeTrafficId(announcer, 0xFFFFFFu), proto::kMaxTrafficSet);
}

// A placed entity (proto::NpcPlaced) a new NPC of ours would be named with
// is taken while another NPC still shared carries it that our game runs or
// that our game announced, whoever runs it now: one community entry spawns
// several NPCs under one placed id, and one handed over keeps its id (two
// live NPCs under one id, a host's npc 570 handed over and its npc 582 named
// after it: the referee's ids.reused, seat-moves 2026-12-22). One another
// game announced and runs is that game's copy of the person, a twin, which
// gives way once their owners are linked (section 3): not taken. The NPC
// that carries it (0: free); `npc` itself never counts.
struct PlacedNpc {
  proto::NpcId npc{};
  std::uint64_t entity{};
  proto::PlayerId owner{}; // as the session has it now
};
proto::NpcId PlacedHolder(std::uint64_t entity, proto::NpcId npc,
                          const std::vector<PlacedNpc> &shared, proto::PlayerId you);

// The NPCs of one community entry: a community entry with a count posts
// several NPCs under one name (three gang members at a corner, a market's
// stall keepers), and what a script reads of one (TandemPlaced.IdOf: its
// spawner and entry name) is the entry's alone, the same for each of them
// and in every game. Each is announced under a member id of the entry: the
// entry's id plus an index below kEntryMembers. Which of another game's
// members is which of ours is decided by place (twins::Match), as nothing
// a script reads numbers them alike in every game. A static entity's own id
// is an entry of one. Each game names its own under its player's share of
// the indexes, so two games never give two people of an entry one id: a
// death is kept by that id, and the second to die under it was forgotten
// (three alike, each world's own copies named before they met: the block,
// sim.md, 2026-12-24).
inline constexpr std::uint64_t kMembersEach = 64;
inline constexpr std::uint64_t kEntryMembers = 256 * kMembersEach; // a player id a byte (MakeNpcId)
// `member` is one of `entry`'s ids.
// A community entry's id is a multiple of kEntryMembers (TandemPlaced.IdOf
// makes it so), so two entries' members never meet; a static entity's, a hash
// as the game made it, is one person: that id alone.
inline constexpr bool OfEntry(std::uint64_t member, std::uint64_t entry) {
  return entry != 0 && member != 0 &&
         (member == entry || (entry % kEntryMembers == 0 && member - entry < kEntryMembers));
}
// The member id a new NPC of ours, `npc`, is named under: the first index
// free of its announcer's share, from its own counter on. (From the first,
// one another game took over as our world was rebuilt gave its id to the
// next we announced, before we were told of it again.) `taken`: the members
// our game holds (PlacedHolder's: run or announced by it) and the session's
// dead. 0: every one taken. `alone`: a static entity, one person in every
// game: its own id or none. Never so the first of a community entry: two
// games' firsts may be two people, and the second to die under one id was
// forgotten.
std::uint64_t PlacedMember(std::uint64_t entry, const std::vector<std::uint64_t> &taken,
                           proto::NpcId npc, bool alone = false);

// A game's new epoch (proto::Epoch's reason) takes its NPCs out of its
// world: the players left behind inherit those near them, the rest go
// (Endpoint::InheritNpcsOf). Not a join, nor a game that stood still and is
// back (photo mode, kEpochFrozen): its world was not rebuilt, its NPCs are
// where they were, and handed over blind (no target carried) the enemies of
// a fight lost their brain on its game for nothing. Nor a V the game itself
// put elsewhere (kEpochMoved): some may have come along; the others unload
// as V walks away from them, each said by its owner.
inline constexpr bool NpcsLeftOnEpoch(std::uint8_t reason) {
  return reason != proto::kEpochJoin && reason != proto::kEpochFrozen &&
         reason != proto::kEpochMoved;
}

// Where regions overlap the host ranks first, then the lowest player id.
inline constexpr bool Outranks(proto::PlayerId a, proto::PlayerId b, proto::PlayerId host = 1) {
  if (a == b)
    return false;
  if (a == host || b == host)
    return a == host;
  return a < b;
}

// The players that hold their region: a quest of their own world runs where
// their V stands (proto::RegionHold). A holder ranks before anyone who holds
// nothing, the host too; among holders, and among the rest, the rule above.
using Holders = std::set<proto::PlayerId>;
inline bool Outranks(proto::PlayerId a, proto::PlayerId b, proto::PlayerId host,
                     const Holders &holders) {
  const bool holdsA = holders.contains(a), holdsB = holders.contains(b);
  if (holdsA != holdsB)
    return holdsA;
  return Outranks(a, b, host);
}

float Distance(const proto::Vec3 &a, const proto::Vec3 &b);

// Where a V is, when a state of it has been seen.
struct Place {
  proto::Vec3 position;
  bool known{};
};
using Places = std::map<proto::PlayerId, Place>;
// Where a player's remote view is, while it has one (a camera's takeover, a
// car driven remotely: proto::ActivityKind::Remote): what its player sees
// and acts on, away from its body.
using Views = std::map<proto::PlayerId, proto::Vec3>;
// A view farther than this from its V counts for nothing: no remote view
// reaches that far (a car's remote range, a building's chain of cameras).
inline constexpr float kViewReach = 200.f;
// How far from its V a game's own people see another: past the reach the game
// streams them in, and more (police.md, "Crimes").
inline constexpr float kWitnessReach = 400.f;
// How far apart two players are: the nearest of their V's and their view's
// places (`views` may name neither).
float Apart(proto::PlayerId a, const Place &atA, proto::PlayerId b, const Place &atB,
            const Views &views);

// Which players are linked. Two players are linked until both their places
// are known and more than kLinkOut apart, and again once closer than kLinkIn.
// A player that just joined (Wait) is linked with nobody until its first
// place is known, then only with who is within kLinkIn: its link is never
// guessed before its position arrives (a joiner 400 m away was linked for
// a moment and shown 3 of its cars, 2026-11-22).
class Links {
public:
  // a != b. Players never heard of are linked; a waiting one with nobody.
  bool Linked(proto::PlayerId a, proto::PlayerId b) const;
  // The host: from where everyone is now (the keys are the players in the
  // session) and where their remote views are (Apart: a V looking through
  // a camera beside another is linked with it as if it stood there). True
  // when a link formed or broke. A waiting player that is placed waits no
  // more.
  bool Update(const Places &places, const Views &views = {});
  // The host: `player` joined; linked with nobody until Update places it,
  // or until Release (a game that says nothing of where it is: then as any
  // player whose place is unknown).
  void Wait(proto::PlayerId player) { m_waiting.insert(player); }
  void Release(proto::PlayerId player) { m_waiting.erase(player); }
  bool Waiting(proto::PlayerId player) const { return m_waiting.contains(player); }
  // A guest: as the host said (Pairs).
  void Set(const proto::Regions &regions);
  // A guest: did the host's last word name `player` (place it)?
  bool Named(proto::PlayerId player) const { return m_named.contains(player); }
  // What the host sends: every player of `players` paired with itself (so a
  // player linked with nobody is named too), then each linked pair, lower
  // id first.
  std::vector<proto::PlayerId> Pairs(const std::set<proto::PlayerId> &players) const;
  void Forget(proto::PlayerId player);
  void Clear();

private:
  using Pair = std::pair<proto::PlayerId, proto::PlayerId>;
  static Pair Key(proto::PlayerId a, proto::PlayerId b) { return a < b ? Pair{a, b} : Pair{b, a}; }
  // Only what differs from the default: the pairs that are apart.
  std::set<Pair> m_apart;
  // A guest's: the players the host's last Regions named (others: linked).
  std::set<proto::PlayerId> m_named;
  // The host's: players that joined and are not placed yet.
  std::set<proto::PlayerId> m_waiting;
  bool m_fromWire{};
};

// The player that should take this NPC over from its owner now (kNoPlayer:
// it stays): the owner's V is beyond kKeep of it and a player linked with
// the owner has its V within kTake; the highest-ranked such player. Never
// from an owner that holds its region.
proto::PlayerId Taker(const proto::Vec3 &npc, proto::PlayerId owner, const Places &places,
                      const Links &links, proto::PlayerId host = 1, const Holders &holders = {});

// A vehicle is not handed to a player whose V it is on top of: one it has
// just run into, carries on its hood or is about to hit (kHandoverClear from
// the vehicle's origin: half a car and a couple of metres). A car handed
// over wakes up as a real one of the receiver's traffic and drives on, its
// own V on it (a host's V carried 750 m, 2026-11-22). A place not known is
// clear.
inline constexpr float kHandoverClear = 4.f;
inline bool ClearOf(const proto::Vec3 &vehicle, proto::PlayerId player, const Places &places) {
  const auto place = places.find(player);
  return place == places.end() || !place->second.known ||
         Distance(vehicle, place->second.position) > kHandoverClear;
}

// The player that inherits an NPC whose owner is gone (kNoPlayer: nobody is
// near, it goes): the highest-ranked of `candidates` (the players that were
// linked with the owner) whose V is known to be within kKeep of it.
proto::PlayerId Heir(const proto::Vec3 &npc, const Places &places,
                     const std::set<proto::PlayerId> &candidates, proto::PlayerId host = 1,
                     const Holders &holders = {});

// A player's group: itself and every player of `players` linked with it,
// directly or through others. Alone in it: the player is apart.
std::set<proto::PlayerId> GroupOf(proto::PlayerId player, const std::set<proto::PlayerId> &players,
                                  const Links &links);
// Whose world's quests are played in a group: its highest-ranked player (a
// holder first, then the host, then the lowest id).
proto::PlayerId Leader(const std::set<proto::PlayerId> &group, proto::PlayerId host = 1,
                       const Holders &holders = {});

// The game that runs the world around `player` (its new NPCs, its crowd, its
// traffic and police: docs/architecture/traffic.md, "Who owns an area"): the
// highest-ranked player of `players` linked with it that outranks it and
// whose V is within kQuietIn of its V (kRadius for `current`, the area's
// owner until now: the same hysteresis as the crowd), else `player`'s own
// game. A linked player that outranks it while either place is unknown
// covers it (as a guest's crowd was off before regions).
proto::PlayerId AreaOwner(proto::PlayerId player, const std::set<proto::PlayerId> &players,
                          const Places &places, const Links &links, proto::PlayerId host = 1,
                          const Holders &holders = {}, proto::PlayerId current = proto::kNoPlayer);

// ---- The overlap: what a game holds back (regions.md §6) ----

// The region of a linked player that outranks us: its game populates the
// world there (its crowd, its traffic), ours holds its own back.
struct Cover {
  proto::PlayerId by{};
  proto::Vec3 center;
  friend bool operator==(const Cover &, const Cover &) = default;
};
// The covers over `player`'s world: every player of `players` linked with
// it that outranks it and whose place is known, highest rank first.
std::vector<Cover> Covers(proto::PlayerId player, const std::set<proto::PlayerId> &players,
                          const Places &places, const Links &links, proto::PlayerId host = 1,
                          const Holders &holders = {});
// The highest-ranked cover whose V is within `radius` of this point
// (kNoPlayer: none): the game that populates it.
proto::PlayerId CoveredBy(const proto::Vec3 &point, const std::vector<Cover> &covers,
                          float radius = kRadius);

// The share of its crowd a game keeps (the crowd system's density modifier)
// when it cannot keep it out of the covers by place: all of it alone (1),
// the part of its region no cover overlaps as its V nears one, none (0)
// once its V is within kQuietIn of a cover's (`quiet`: it is at none now,
// and stays there until beyond kRadius: the crowd's hysteresis). In steps of
// a tenth, so that a walk does not change it every pass.
float CrowdShare(const proto::Vec3 &self, const std::vector<Cover> &covers, bool quiet);

// Null areas: boxes the crowd system spawns nothing in (pedestrians and
// traffic), one over each cover, kept where that V is. An area is placed
// with a lifetime and placed again before it runs out, or when its V has
// moved a step: it ends by itself if we stop (a crash, a session's end
// nobody tidied up).
inline constexpr float kNullHalf = kRadius; // half the box's side, metres
inline constexpr float kNullHeight = 40.f;  // half its height
inline constexpr float kNullStep = 15.f;    // placed again when its V is this far from its centre
inline constexpr float kNullLife = 12.f;    // seconds an area lasts
inline constexpr float kNullRenew = 8.f;    // placed again after this long
struct NullStep {
  proto::PlayerId by{};
  bool place{}; // true: put the area at `center` (the old one of `by`, if any, goes); false: remove
                // it
  proto::Vec3 center;
  friend bool operator==(const NullStep &, const NullStep &) = default;
};
class NullAreas {
public:
  // What to change now, given the covers and the time (seconds).
  std::vector<NullStep> Update(const std::vector<Cover> &covers, double now);
  // Every area goes (the session ended, the feature was turned off).
  std::vector<NullStep> Clear();
  std::size_t Size() const { return m_areas.size(); }

private:
  struct Area {
    proto::Vec3 center;
    double at{};
  };
  std::map<proto::PlayerId, Area> m_areas;
};
} // namespace tandem::regions
