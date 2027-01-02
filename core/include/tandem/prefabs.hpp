#pragma once

// The host's quest prefabs in a guest's world, and every player's story
// gates (docs/architecture/story.md, "Quest prefabs" and "Story gates";
// engine facts: engine-knowledge §13.111, §13.112). Rules only: the plugin
// reads and changes the engine's prefab modes, the scripts read the facts.

#include "tandem/protocol.hpp"

#include <array>
#include <cstdint>
#include <functional>
#include <optional>
#include <set>
#include <vector>

namespace tandem::prefabs {
// What our own game says of one prefab (the quests system's prefab handler).
struct Local {
  bool on{};   // its mode is ForceLoad now
  bool held{}; // one of our own quest phases asked for it (its count)
};
// One change to make in our world: `prefab` on (ForceLoad) or off (Disable).
struct Step {
  std::uint64_t prefab{};
  bool on{};
  friend bool operator==(const Step &, const Step &) = default;
};

// A guest's rule. In the host's world (or grouped with the host, `shown`),
// every prefab of the host's set is on in our world too. The ones we turned
// on are ours: off when the host's set drops one, when the host's world ends
// here, when we leave. One of ours that our own quest asked for meanwhile is
// left on and no longer ours (that quest releases it the engine's way). One
// of ours our own quest turned off (its phase ended) while the host still has
// it is put on again.
// One our own quests have on is never touched, but for those of `own`: our
// own frozen story's that the host's world does not have (the interior of a
// quest the host has not come to, or has left behind). Those are turned off,
// kept in mind (Put), and on again when the host's set has one, when the
// host's world ends here and when we leave, unless our quest let go of it.
class Mirror {
public:
  void Host(const proto::WorldPrefabs &message) {
    m_host = message.prefabs;
    m_heard = true;
  }
  const std::vector<std::uint64_t> &HostSet() const { return m_host; }
  using Query = std::function<Local(std::uint64_t)>;
  // Each check: what to change now (the plugin makes the steps, in order).
  // `own`: the prefabs on here that only story phases stream in
  // (hostworld::StoryPrefabs), given while our V stands beside the host's:
  // where the host's world holds, whatever of ours goes. Apart, our V may
  // stand in one of them: none given.
  std::vector<Step> Update(bool shown, const Query &local,
                           const std::vector<std::uint64_t> &own = {});
  // The session is over or the host vanished: ours off (unless held), the
  // host's set forgotten.
  std::vector<Step> Lift(const Query &local);
  // Our game loaded a save inside the session: its world has none of what
  // we turned on in the one before. Nothing is ours (nothing to turn off:
  // a prefab the new world has on is its own quests'), the host's set
  // stays: the next Update turns on what it wants again.
  void Reload() {
    m_ours.clear();
    m_put.clear();
  }
  const std::set<std::uint64_t> &Ours() const { return m_ours; }
  // Our own story's that we turned off.
  const std::set<std::uint64_t> &Put() const { return m_put; }
  // Ours put on again after our own quest turned them off.
  std::uint32_t Reapplied() const { return m_reapplied; }

private:
  std::vector<Step> Release(bool keepWanted, const Query &local);
  void PutBack(std::vector<Step> &steps, bool wantedOnly, const Query &local);

  std::vector<std::uint64_t> m_host;
  bool m_heard{}; // the host said its set (an empty one too)
  std::set<std::uint64_t> m_ours;
  std::set<std::uint64_t> m_put;
  std::uint32_t m_reapplied{};
};
} // namespace tandem::prefabs

namespace tandem::gates {
// The gates a story keeps closed early (StoryGates' bits).
enum class Gate : std::uint8_t { Watson = 0, Dogtown = 1 };
inline constexpr std::array kGates{Gate::Watson, Gate::Dogtown};
bool Open(std::uint8_t flags, Gate gate);
// The V stands on the gate's inner side now: in Watson (the lockdown's) or in
// Dogtown (its gate's).
bool Inside(std::uint8_t flags, Gate gate);

// At the join, and whenever a story opens one: the gates the host's story
// has open and the guest's keeps closed (told to both players in words).
std::vector<Gate> Behind(std::uint8_t host, std::uint8_t guest);

// In play, a guest meets the barrier the host passed: its story keeps the
// gate closed, the host's has it open, the host's V is on the other side
// and near (it just crossed where the guest stands): the Watson lockdown,
// the guest in Watson and the host out of it; Dogtown, the guest outside
// and the host in.
inline constexpr float kBarrierReach = 250.f;
// The same, wherever the two stand (the gate's sides only).
bool Past(std::uint8_t host, std::uint8_t guest, Gate gate);
std::optional<Gate> Met(std::uint8_t host, std::uint8_t guest, bool hostKnown, float distance);

// Once per crossing: told when the guest meets it, again only once the host
// has been back on the guest's side (or the guest's story opened it).
class Watcher {
public:
  std::optional<Gate> Update(std::uint8_t host, std::uint8_t guest, bool hostKnown, float distance);
  void Clear() { m_told = 0; }

private:
  std::uint8_t m_told{}; // a bit per gate
};

// A guest leaving without the trip home (host_world off, or no join's
// save: story.md, "Stranded at the leave"; with the trip home its own save
// puts it where that save had it). Its V may stand where its own story or
// world has nothing: on the closed side of a gate its story keeps shut
// (`ours`: its StoryGates flags now), or in a prefab of the host's that
// our world dropped at the leave (`lifted`: the mirror turned prefabs off;
// `grounded`: ground found under our V once they went).
enum class Strand : std::uint8_t { None, Gate, Prefab };
// A spot no gate our story keeps closed bars (its Watson / Dogtown sides).
bool OpenSide(std::uint8_t ours, bool inWatson, bool inDogtown);
struct Spot {
  float x{}, y{}, z{};
  bool inWatson{}, inDogtown{};
  friend bool operator==(const Spot &, const Spot &) = default;
};
// Whether our V has ground after the prefabs went (`grounded`): traced
// under it, or its own movement (PlayerState flags `flags`,
// movement::Pack) stands or swims; in the air, in a car or not known, the
// trace alone says it. The trace alone took the test field, our V standing
// on it, for a dropped prefab (prefabs-guest, 2026-12-27).
bool Grounded(bool traced, std::uint16_t flags);
// `joined`: where our V stood at the join (none kept: a crash, an old
// session). On the same sides of the gates as then, no gate strands it: its
// own story had it there (a prologue outside Watson, the Heist, the
// lockdown's own quests), and a guest that joined and left without
// crossing a gate was pulled out of its quest to Watson (2026-12-13, read
// offline).
Strand Stranded(std::uint8_t ours, bool lifted, bool grounded,
                const std::optional<Spot> &joined = std::nullopt);
// Where a stranded V goes: where it joined from (kept at the join: its own
// story had it there, whatever its gates say), else
// the nearest fast-travel point on its open side; none: it stays.
std::optional<Spot> Back(std::uint8_t ours, const std::optional<Spot> &joined,
                         const std::vector<Spot> &points, Spot at);
} // namespace tandem::gates
