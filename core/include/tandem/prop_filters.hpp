#pragma once

// The simulation filters of the world node bodies a game holds touching
// nothing (docs/architecture/props.md, "A held body's collisions"; research
// devices.md §13.437): what each had before it was zeroed, put back at its
// release, kept after it; where a body whose shapes read zero gets its own
// back; how its zero and its put back are written.

#include <cstddef>
#include <cstdint>
#include <span>
#include <vector>

namespace tandem::props {
// A shape's simulation filter (physicsSimulationFilter: two u64).
struct Filter {
  std::uint64_t mask1{}, mask2{};
  bool Zero() const { return mask1 == 0 && mask2 == 0; }
  friend bool operator==(const Filter &, const Filter &) = default;
};

// A body's filters as its shapes have them: one on every shape (`each`
// empty: written through SetSimulationFilter, every shape at once), or each
// shape's own (written shape by shape); `shapes`, how many it has.
struct BodyFilters {
  Filter one;
  std::vector<Filter> each;
  std::uint32_t shapes{};
};

// Whether a body's filters are a known one: not every shape zero (a body
// that reads zero on every shape was zeroed already, ours or a write that
// went astray: nothing of its own to put back).
bool Known(const BodyFilters &filters);

// How a held body's zero is written: with the same writes as its put back
// (shape by shape when its shapes differ, else every shape at once). The
// engine queues a body's writes keyed by code, actor and shape, a write on
// a key already queued replacing that one's value in place, the rest in
// order (research §13.437): a zero on every shape and a put back shape by
// shape are different keys, so a release, a hold and a release in one
// queue leave the zero last: the body let go with no collision falls
// through the floor once woken, and the next hold reads zero on every
// shape (the likely way of spectate-ride-av 2026-12-21; not seen).
bool ZeroShapeByShape(const BodyFilters &filters);

// The filters of the bodies held, kept per node and instance: put back at
// a release and kept after it (a hold again before that write is applied
// would read the zero still queued). At most kMost; the oldest let go is
// dropped for a new one; one held is never dropped.
class FilterKeep {
public:
  static constexpr std::size_t kMost = 256;

  // The filters kept for a body, now marked held or let go. False: none.
  bool Take(std::uint64_t node, std::uint32_t instance, bool held, BodyFilters &out);
  // A body's filters kept, held. False: every one kept is held.
  bool Keep(std::uint64_t node, std::uint32_t instance, const BodyFilters &filters);
  // The filters of another instance of `node` with `shapes` shapes, known:
  // an instanced node's instances are its one mesh's, so their colliders and
  // those colliders' own filters are the same (worldInstancedDestructible
  // MeshNode: one `staticMesh`, one `filterDataSource`). False: none kept.
  bool Sibling(std::uint64_t node, std::uint32_t instance, std::uint32_t shapes,
               BodyFilters &out) const;
  std::size_t Held() const;
  std::size_t Size() const { return m_kept.size(); }

private:
  struct Kept {
    std::uint64_t node{};
    std::uint32_t instance{};
    bool held{};
    BodyFilters filters;
  };
  std::vector<Kept> m_kept; // oldest first
};

// Of the filters read from other instances of the same node (`read`, one
// per instance read, in order), the first known one with `shapes` shapes.
// Null: none.
const BodyFilters *SiblingOf(std::span<const BodyFilters> read, std::uint32_t shapes);
} // namespace tandem::props
