#pragma once

// What keeps a guest's V from its weapons, its phone, its legs or its menus
// (docs/architecture/story.md, "A guest's locks"; the user, 2027-01-02: "it
// needs to be coherent else a guest can be just locked of everything"). One
// rule: a lock holds while its reason does.
//
//  - The host's moment close by, and the host's eyes: story::Restrictions, the
//    one ledger that puts them on and takes them off.
//  - Our V's own doing (a seat, a body carried, a call, water): the game's.
//  - Our own story: none in a session. It waits frozen, so nothing of it would
//    ever lift what it put on our V: what it left is taken off as we arrive.
//
// Locks watches the rest: a restriction on a V free to act with none of those
// reasons is lifted, and said.

#include <cstdint>
#include <map>
#include <span>
#include <vector>

namespace tandem::story {

// What our V wears that keeps something from it: a restriction's record, or a
// lock on fast travel (its reason's hash). Held: by the ledger (ours, or
// wanted and there already).
struct LockOn {
  std::uint64_t id{};
  bool held{};
};

struct LockFacts {
  bool frozen{};  // our own story waits
  bool apart{};   // our own gigs run
  bool busy{};    // our V is not free: a scene, a seat, down, water, a takeover...
  bool call{};    // a call is on our phone
  bool contest{}; // a fist fight or a shooting range of ours runs
};

// Has it a reason to be there now.
bool LockLives(const LockOn &lock, const LockFacts &facts);

// Without one for this long, our V free all the while: lifted.
inline constexpr float kLockStray = 3.f;

class Locks {
public:
  // Once a second or so: those to lift now, as indices of `on`.
  std::vector<std::int32_t> Update(std::span<const LockOn> on, const LockFacts &facts, float now);
  void Clear() { m_since.clear(); }

private:
  std::map<std::uint64_t, float> m_since; // without a reason since
};

} // namespace tandem::story
