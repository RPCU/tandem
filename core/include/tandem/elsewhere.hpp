#pragma once

// A V in another world (docs/architecture/elsewhere.md, other worlds), the parts that
// need no game: what a received state may say, and the owner's side, which
// tells when the scene has taken V away from its body and where that body is.
//
// The game decides the place (cyberspace, a braindance, Johnny, someone else:
// scripts/tandem/Elsewhere.reds); the tracker watches V's position. A jump of
// more than kJumpMetres between two samples, outside a vehicle, is a
// teleport: V's body stays where V was just before it (the anchor). A
// teleport is the scene's other world when a place other than the city comes
// with it, or within kLateWorldUs after it; a teleport with none for
// kTeleportUs was a teleport in the city (fast travel, a quest moving V) and
// the body goes with V. In cyberspace and in a braindance V's entity is that
// world's camera (a braindance flies it, final.reds:515134): the body stays
// where the world began even with no jump. Back from the world (its place
// ends), the body follows V again as soon as V is near the anchor or jumps
// (the teleport back), or kReturnUs after the end at the latest.
//
// A teleport's kTeleportUs are counted on the samples' clock, but a sample
// comes only with a script tick, and a loading screen stops those: the body
// is let go at the first sample past them, so a teleport behind a loading
// screen holds it for kTeleportUs plus what is left of the screen (7 s for a
// 5 s screen, 12 s for a join's arrival: pair-listen-vendor, 2026-12-21).
// Meant: nothing is sent of our V behind the screen, and the hold ends on a
// sample of where V stands.
//
// On its way (OnItsWay): from a move of ours that begins before any sample
// shows it (Arriving: a fast travel, a teleport of ours) until the body is
// back, so where our V is said to stand never lags the move. A side
// character's conversation refused only because our V was on its way waits
// and is tried again once it is back (Postponed).

#include "tandem/protocol.hpp"

#include <algorithm>
#include <cstdint>
#include <deque>
#include <optional>
#include <utility>
#include <vector>

namespace tandem::elsewhere {
inline constexpr float kJumpMetres = 50.f;
inline constexpr std::uint64_t kTeleportUs = 3'000'000;
inline constexpr std::uint64_t kLateWorldUs = 4'000'000;
inline constexpr std::uint64_t kReturnUs = 3'000'000;
// How far back our own poses are kept (the pose of the body as it was left).
inline constexpr std::uint64_t kPoseHistoryUs = 5'000'000;

// What a received state may say: an unknown place is the city, the city has
// no flags, settled only with moved, a broken anchor is no place to show a
// body at (moved, not settled: hidden).
proto::Elsewhere Sanitized(proto::Elsewhere state);

// Worlds whose start leaves the body behind, teleport or not.
bool LeavesBody(proto::Place place);

// A player plays as Johnny in place (a takeover in the city, "Johnny
// drives"): the others see Johnny's body where V's stands, not V. One taken
// away from its body (a flashback: moved) is not here at all; one whose
// body was left sitting or lying shows that body, V's.
bool WearsJohnny(proto::Place place, std::uint8_t flags);

// Another player's puppet as Johnny, each look at it: `wears` what its
// state says now (WearsJohnny), `shown` whether its body is Johnny's,
// `leaving` the seconds since his glitch out began (negative: none). His
// glitch out plays kJohnnyLeaveSeconds before V's body is built again.
inline constexpr float kJohnnyLeaveSeconds = 0.3f;
enum class JohnnyStep : std::uint8_t {
  Keep = 0,
  Wear = 1,      // build Johnny's body; it glitches in once there
  GlitchOut = 2, // play his glitch out, begin leaving
  BackToV = 3,   // build their V's body again
  Stay = 4,      // Johnny again while leaving: the leave is off
};
JohnnyStep JohnnyStepOf(bool wears, bool shown, float leaving);

// One sample of our V, every state sent (30 Hz).
struct Sample {
  std::uint64_t timeUs{};
  proto::Vec3 position;
  proto::Quat orientation;
  bool mounted{}; // in a vehicle: its jumps are the vehicle's
  bool settled{}; // sitting or lying (a workspot)
  proto::Place place{};
};

// What to send of our V for this sample.
struct Body {
  bool held{}; // the body is elsewhere: send `position`, `orientation` (not V's), no velocity
  proto::Vec3 position;
  proto::Quat orientation;
  // The body was just left: hold its pose as it was at this time (the
  // sample's clock).
  std::optional<std::uint64_t> holdPoseFrom;
  bool releasePose{}; // back in the body: the live pose again
};

class Tracker {
public:
  Body Feed(const Sample &sample);
  // What the others are told (player unset). Changes only with the place or
  // the flags, not with every sample.
  const proto::Elsewhere &State() const { return m_state; }
  // The body is held, an unexplained teleport included.
  bool Holding() const { return m_moved; }
  // A move of ours begins at `nowUs` (the samples' clock), the jump not seen
  // yet: on its way until a sample shows it (the body held then) or
  // kTeleportUs of samples pass without one (a short move).
  void Arriving(std::uint64_t nowUs);
  // On its way: a move of ours begun, or a jump in the city whose body is
  // held where it was (another world's hold is where V's body really is).
  bool OnItsWay() const;
  void Reset() { *this = {}; }

private:
  struct Kept {
    std::uint64_t timeUs{};
    proto::Vec3 position;
    proto::Quat orientation;
    bool settled{};
  };
  void Leave(const Kept &body, std::uint64_t nowUs, bool confirmed, Body &out);
  void Return(const Sample &sample, Body &out);

  std::optional<Sample> m_last;                             // the previous sample
  std::optional<Kept> m_real;                               // the last sample of V with its body
  std::optional<std::pair<std::uint64_t, Kept>> m_lastJump; // when, and V just before it
  bool m_moved{}, m_confirmed{};
  std::uint64_t m_movedAtUs{}, m_endedAtUs{};
  std::optional<std::uint64_t> m_arrivingAtUs; // a move of ours begun, not seen yet
  proto::Place m_place{};                      // as told (kept on the way back)
  Kept m_anchor;
  proto::Elsewhere m_state;
};

// Our own V's recent poses (the plugin's pose stream), to hold the body's
// pose as it was before the jump. Keeps kPoseHistoryUs behind the newest.
class PoseHistory {
public:
  void Push(std::uint64_t timeUs, const proto::PoseState &pose);
  // The newest pose at or before `timeUs` (the oldest kept when all are
  // newer); nullopt when there is none.
  std::optional<proto::PoseState> At(std::uint64_t timeUs) const;
  std::size_t Size() const { return m_poses.size(); }

private:
  std::deque<std::pair<std::uint64_t, proto::PoseState>> m_poses;
};
// A start refused only because our V was on its way (a side character's
// conversation, its distance or time condition met as V landed, or in the
// frame before the hold ended): tried again once V is back with its body,
// kLandingUs on, when where it landed is told (the net thread's next state
// and distance to the host's V: every few ms). Started then if our world
// leads there; dropped beside the host's V (within regions::kLinkIn: the
// host's world leads, or will as the regions link) or kRetryUs on with ours
// still not leading.
inline constexpr std::uint64_t kLandingUs = 500'000;
inline constexpr std::uint64_t kRetryUs = 3'000'000;
enum class Retry { Wait, Start, Drop };
// `backUs`: since our V is back with its body; `ownLeads`: our world leads
// where it stands (openworld::OwnLeadsNow, our open world's tick);
// `hostApart`: metres to the host's V (below 0: not known).
Retry RetryOf(std::uint64_t backUs, bool ownLeads, float hostApart);

// The starts refused on its way, each once by its node (`Key`), what gives it
// back (`Value`) kept. Never started twice: one the engine ran meanwhile
// (Started) is forgotten, and Take hands each out once.
template <class Key, class Value> class Postponed {
public:
  // Refused on its way: kept, unless kept already (a node the engine wakes
  // again while it waits). True when new.
  bool Refused(const Key &key, Value value) {
    if (Find(key) != m_waiting.end())
      return false;
    m_waiting.emplace_back(key, std::move(value));
    return true;
  }
  // Started since (signalled again once it could run): not tried again.
  void Started(const Key &key) {
    if (const auto it = Find(key); it != m_waiting.end())
      m_waiting.erase(it);
  }
  struct Due {
    std::vector<Value> start, drop;
  };
  // Each tick: `onItsWay` as the regions have it (Tracker::OnItsWay); the
  // rest as RetryOf. What to start, and what to drop, in the order refused.
  Due Take(bool onItsWay, std::uint64_t nowUs, bool ownLeads, float hostApart) {
    Due due;
    if (m_waiting.empty() || onItsWay) {
      m_backAtUs.reset();
      return due;
    }
    if (!m_backAtUs)
      m_backAtUs = nowUs;
    const auto retry = RetryOf(nowUs - std::min(nowUs, *m_backAtUs), ownLeads, hostApart);
    if (retry == Retry::Wait)
      return due;
    auto &to = retry == Retry::Start ? due.start : due.drop;
    for (auto &[key, value] : m_waiting)
      to.push_back(std::move(value));
    Clear();
    return due;
  }
  void Clear() {
    m_waiting.clear();
    m_backAtUs.reset();
  }
  std::size_t Size() const { return m_waiting.size(); }

private:
  auto Find(const Key &key) {
    return std::find_if(m_waiting.begin(), m_waiting.end(),
                        [&](const auto &entry) { return entry.first == key; });
  }
  std::vector<std::pair<Key, Value>> m_waiting;
  std::optional<std::uint64_t> m_backAtUs; // when our V was first seen back
};

// The side characters' gates while our V is on its way: the pause conditions
// of their phase (a distance, time or fact condition) that start a
// character's spawn and conversation as V comes near. A gate already
// waiting (`woken`: its node has an instance, so this is a wake, not its
// first signal) is woken by the engine again each frame while it waits.
// Refused, it waits on, and runs once our V is back and where it landed is
// told (kLandingUs): the engine then starts the conversation itself, in its
// own run. A start held and given back through the held signals' replay
// played its scene without reaching its talk choices (Viktor's choice node
// 840 never ran, no hub: pair-listen-vendor 3 of 3, 2026-12-22); the
// engine's own start showed his hub. A gate's first signal always runs: the
// engine sends it once (what it starts on its way is Postponed's).
//
// It waits too while whose world leads is changing: the freeze decides a
// conversation by the script's lead (read each 3 s) and the regions' (the
// net thread's, at once), and refuses it unless both say ours. Landed at
// the Kabuki bar 690 m from the host, the partner's gate ran 0.4 s before
// the script said ours: the barman's start was refused as the host's and
// never met again (pair-vendors-apart, 2026-12-22). Moving beside the host,
// the other way, the same wait keeps the conversation the host's. At most
// kLeadsSettleUs: two words that never agree (within regions::kLinkIn of the
// host's V, our region not held) leave the gates running as before.
inline constexpr std::uint64_t kLeadsSettleUs = 5'000'000;
class Gates {
public:
  // As the hold is said (Tracker::OnItsWay), each sample and as a move of
  // ours begins, at `nowUs`.
  void Held(bool onItsWay, std::uint64_t nowUs);
  // Whether a gate woken at `nowUs` waits; `scriptLeads` and `regionsLead`:
  // whether our world leads where we stand, by the script's word and by the
  // regions' (openworld::OwnLeadsNow). Notes since when they differ.
  bool Waits(bool woken, std::uint64_t nowUs, bool scriptLeads, bool regionsLead);
  // A new game or session: nothing held.
  void Reset() { *this = {}; }

private:
  bool m_onItsWay{};
  std::optional<std::uint64_t> m_backAtUs;  // when our V was last seen back
  std::optional<std::uint64_t> m_differsAt; // since when the two leads differ
};
} // namespace tandem::elsewhere
