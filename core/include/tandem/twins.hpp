#pragma once

// Twins (docs/architecture/regions.md §3): a placed NPC exists in every
// game. When another game's NPC is shown here as a proxy, our own copy of
// the same person gives way to it. Which of our NPCs is that person:
//
//   1. by identity: the owner said its NPC is placed (proto::NpcPlaced, a
//      member id of the entity's or community entry's id, the same in every
//      game: regions::OfEntry) and ours of that entry: that one, wherever
//      each of them stands; the NPCs of one entry pair nearest first, one
//      to one (an entry with a count, several alike);
//   2. else by record and place, one to one: among the proxies with no
//      identity and our NPCs with none (a dynamic id), of the same record
//      and within kReach of each other, the nearest pairs first. A proxy
//      takes one of ours at most and one of ours goes to one proxy at most,
//      so two identical guards side by side are two pairs, never one of ours
//      taken twice or the wrong one of two.
//
// One of ours with a static id is never matched by place: its twin's owner
// would have named it.

#include "tandem/protocol.hpp"

#include <cstdint>
#include <span>
#include <vector>

namespace tandem::twins {
// How far apart two copies of one placed NPC may stand (metres): the same
// post, a step taken in one game and not in the other.
inline constexpr float kReach = 2.5f;

// A proxy that came (theirs), or one of our own NPCs that could be its twin.
struct Body {
  std::uint64_t record{}; // its character record
  proto::Vec3 position;
  std::uint64_t entity{}; // theirs: its member id; ours: its entry's (0: none)
  // Ours only: in a fight, hurt, down: never given up, whatever matches.
  bool busy{};
};

struct Pair {
  std::size_t theirs{}; // index in `theirs`
  std::size_t ours{};   // index in `ours`
  bool identity{};      // matched by static id (rule 1)
  friend bool operator==(const Pair &, const Pair &) = default;
};

// The pairs, in the order of `theirs`.
std::vector<Pair> Match(std::span<const Body> theirs, std::span<const Body> ours,
                        float reach = kReach);

// Whether someone stands in here for one of our own copies of a community
// entry's people (`ours`, every one of that entry in our world; `self`, which
// of them): another game's NPC of it, or one we run on a body we spawned
// (`theirs`), one for one (Match). `here`: which of theirs have their body in
// our world. Coming: the session has it, its body is not here (yet, or it
// failed: ours must go on standing there); Here: it is, somewhere; Beside:
// within `reach` of ours.
enum class Stands : std::uint8_t { No = 0, Coming = 1, Here = 2, Beside = 3 };
Stands StandsFor(std::span<const Body> theirs, const std::vector<bool> &here,
                 std::span<const Body> ours, std::size_t self, float reach = kReach);
} // namespace tandem::twins
