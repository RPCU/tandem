#pragma once

// Physics props (docs/architecture/props.md): a placed prop with a physics
// body that something moved is the area owner's, as its NPCs and its street
// are. Who speaks for a moving prop, the session's record of where moved
// props came to rest, how a moving one is packed and drawn.

#include "tandem/protocol.hpp"

#include <cstdint>
#include <deque>
#include <map>
#include <optional>
#include <span>
#include <utility>
#include <vector>

namespace tandem::props {
// A game speaks for a moving prop until this long after its last word: no
// other game's word about it is passed on meanwhile (first word wins), and
// a game that holds its instance to another's word lets it go to its own
// physics this long after that word stopped (its speaker vanished).
inline constexpr std::uint64_t kHoldUs = 2'000'000;
// Our instance of a prop another game runs, pushed by our V: put back where
// it stood when that game said nothing of it for this long.
inline constexpr std::uint64_t kPushAnswerUs = 2'000'000;
// A prop that moved less than kRestMove in kRestUs is at rest.
inline constexpr float kRestMove = 0.01f;
inline constexpr std::uint64_t kRestUs = 500'000;
// One that stayed within kSettleMove of where it stood for kSettleUs is
// settled: rocking or jittering on what it lies on, never under kRestMove
// (FollowOf).
inline constexpr float kSettleMove = 0.1f;
inline constexpr std::uint64_t kSettleUs = 2'000'000;
// One followed this long is let be wherever it is (a slow roll, a body that
// rides another).
inline constexpr std::uint64_t kFollowMostUs = 20'000'000;
// Shared within this of a V that sees the owner (regions::kShare).
inline constexpr float kShareRange = 100.f;
// The session's record of rests: the most a late joiner is sent.
inline constexpr std::size_t kMaxRecord = 1024;
// The most moving props a game follows as its own (the script's
// TandemPropSync.MaxMoving): a push past them is refused (AnswerPush `full`).
inline constexpr std::size_t kMaxFollowed = 32;
// A moving prop is drawn this far in the past (two of its owner's rounds:
// smooth on a lost packet), extrapolated at most kExtrapolateUs past its
// last state, then held.
inline constexpr std::uint64_t kDrawDelayUs = 200'000;
inline constexpr std::uint64_t kExtrapolateUs = 250'000;
// Its owner's states: ten a second while any moves.
inline constexpr std::uint64_t kStatesEveryUs = 100'000;
// A prop's rotation speed on the wire (PropEntry.spin): steps of 1/500 rad/s,
// to ±65 rad/s (a tumbling crate turns a few times a second at most).
inline constexpr float kSpinStep = 1.f / 500.f;

// A prop's name in every game: its placed entity and its body's index, or a
// world node's name (NodeId) and the body's instance index.
using Key = std::pair<std::uint64_t, std::uint8_t>;

// World node props (props.md, "World nodes"; research devices.md §13.212):
// the street's clutter is mostly bodies of instanced destructible mesh
// nodes, which have no entity and no global id. A node's name in every game
// is the FNV-1a 64 of its setup's position (x y z) and orientation (i j k
// r), the 28 bytes as stored (little-endian floats), which every game loads
// from the same sector and copies verbatim (tools/archive/sectors.py
// prop_id writes the same). A body is that name and its instance's index.
std::uint64_t NodeId(const proto::Vec3 &position, const proto::Quat &orientation);
// A node holds at most this many bodies (its broken-instance bitset).
inline constexpr std::size_t kMaxNodeBodies = 256;
// A node body physics moves this fast (m/s) has been touched: nobody tells
// a node's touch (no entity, no PhysicalCollisionEvent), so its game finds
// it moving. Slower is a body settling, or at rest.
inline constexpr float kNodeTouchSpeed = 0.5f;
// Whether a node body as its game reads it is a new touch to follow: physics
// moves it (simulated, not kinematic: one held to another game's word is
// kinematic), within kShareRange of our V, and either fast enough or woken
// since the last read (`woke`: its node's hit listener woke that instance,
// the engine's own first touch; research §13.213), which a read finds at
// any time after, however briefly the body moved (props-host 2026-12-05: a
// bag pushed into the box beside it stopped before the scan came round).
bool NodeTouched(bool simulated, bool kinematic, float speed, float fromV, bool woke);
// A world node's instance that broke is told as any break (proto::Fracture,
// devices.md "Glass and breakable scenery": each game breaks its own, its
// debris its own): the node's name as the entity, the instance tagged as
// the component (no destruction component's name hash has this tag).
inline constexpr std::uint64_t kNodePartTag = 0x4E4F'4445'0000'0000ull; // "NODE"
std::uint64_t NodePart(std::uint8_t instance);
// The instance a Fracture's component names, if it is a node's.
std::optional<std::uint8_t> NodePartOf(std::uint64_t component);
// The engine's fracture notice (gameDestructibleSpotsSystem.OnNotifyAboutFracture,
// which our game tells as a piece of the world that broke) comes from an
// instanced node too: once, when an instance wakes or breaks, at the node's
// own place (or an instance's), for a node whose systemsToNotifyFlags has
// kNotifyFracture; the engine clears that bit from its instance's copy as it
// sends it (research §13.242). Such a notice is not told: a node's break is
// told by its name (NodePart), a wake is no break (props-guest 2026-12-06: a
// cardboard pile held to another game's word, told as a break at its node).
inline constexpr std::uint16_t kNotifyFracture = 0x8;
// How near the node's place (or an instance's) the notice lands.
inline constexpr float kNoticeReach = 0.05f;
// Whether a fracture notice `distance` m from an instanced node's place (or
// an instance's) is that node's: its node asks for it (`asked`, the node's
// flags) and its instance has sent it (`left`, the instance's copy).
bool NodesNotice(float distance, std::uint16_t asked, std::uint16_t left);

// A break is the game's that runs the prop (or a V's real hit's), never our
// placing's: our instance of a world node held to another game's word, or
// put somewhere by us (a rest, a put back), takes no damage while so, nor
// kShieldUs after it is given back to our physics. A rest put where our
// world has something else (another prop, a pose that sinks it into the
// ground) shoves it once its collisions are back, and the destructible bag
// broke on the guest 0.4 s after its rest was put, told as a break no game
// decided (props-guest 2026-12-06). Its hits still wake it; another game's
// break is still replayed (NodeBreak passes by the shield).
inline constexpr std::uint64_t kShieldUs = 1'000'000;
inline constexpr std::uint64_t kShieldHeld = ~std::uint64_t{0};
// Until when a node instance is shielded: while `held` (held or being put),
// until it is let go (kShieldHeld); given back at `nowUs`, kShieldUs more.
std::uint64_t ShieldUntil(bool held, std::uint64_t nowUs);
// Whether a hit at `nowUs` on an instance shielded until `untilUs` is
// damage-free.
bool Shielded(std::uint64_t untilUs, std::uint64_t nowUs);

// A touch on our instance of a prop another game runs, step by step (the
// scripts' Answer, each tick): told to its owner (PropPush) once the prop
// moved kRestMove from where it stood; put back there when its owner said
// nothing kPushAnswerUs after the tell; dropped when it never moved within
// kPushAnswerUs of the touch: nothing diverged, nothing to tell or put back
// (soak-guest 2026-12-05: a hit in a fight that moved nothing was told at
// 0 m/s, put back as a fallback, and the put back was a touch again).
// `sinceUs`: since the tell when told, else since the touch.
enum class Kick : std::uint8_t { Wait = 0, Tell = 1, PutBack = 2, Drop = 3 };
Kick KickStep(bool told, float moved, std::uint64_t sinceUs);
// One of ours, each tick it is followed (the scripts' FollowOne): Moving
// (its state told each round), Rest (under kRestMove for kRestUs: told at
// rest), Settled (within kSettleMove for kSettleUs) or Long (followed
// kFollowMostUs): told at rest where it is and put to sleep there. Without
// the last two a piece that never rests is told moving for as long as it
// lives (pair-crowd-crossings 2026-12-21: a lamp post's piece 19 told
// moving for over a minute, the other game's copy held moving all along).
// `stillUs`: since it last moved kRestMove; `settlingUs`: since it last
// moved kSettleMove; `followedUs`: since it was first followed.
enum class Follow : std::uint8_t { Moving = 0, Rest = 1, Settled = 2, Long = 3 };
Follow FollowOf(std::uint64_t stillUs, std::uint64_t settlingUs, std::uint64_t followedUs);
// After our put back the body settles by its own physics (put where it was
// found moving: it falls; given its collisions back where it overlaps
// something: it is shoved), and its game finds it moving or touched again:
// that is not a new touch. Within kPutBackSettleUs of our put back only our
// own V's touch (or its car's) is told; any other is the settling, left to
// our physics (pair-aggro 2026-12-06: one part put back 28 times, each put
// back found moving 0.27 s later and told again, its owner silent).
// `sincePutBackUs`: since our last put back of that body (none: the most).
inline constexpr std::uint64_t kPutBackSettleUs = 3'000'000;
bool TouchAfterPutBack(bool byOurV, std::uint64_t sincePutBackUs);

// Another game's push on a prop ours runs waits for our script to give it.
// Not taken kPushUnheardUs after it reached us (our world stands still: a
// menu, our V's death screen, a loading screen; or our script dropped it as
// late, past proto::kPropPushMaxAgeUs) it is answered, never left to wait
// (proto::PropRefusal::Late): its pusher's game speaks for the prop, and
// ours puts it at that game's rest once our world runs again (pair-aggro
// 2026-12-06: the host on its death screen, a guest's pushes never answered,
// each part put back 2 s later). Under kPropPushMaxAgeUs, past which our
// script drops a push as late.
inline constexpr std::uint64_t kPushUnheardUs = 300'000;
bool PushUnheard(std::uint64_t receivedUs, std::uint64_t nowUs);

// What ours answers another game's push on a prop ours runs (the scripts'
// Give), or a push given whose body went before a state of it was told
// (Follow): every push gets one, never silence. Give: ours gives it the
// speed and follows it (its states answer). Moving: ours follows it already
// (its states answer). Broken (proto::PropRefusal::Broken): broken in our
// world. Absent (proto::PropRefusal::Absent): no such body here, a body that
// is gone (it reads the origin), or none ours could follow (`full`): its
// pusher's game speaks for it. A body that went was given and dropped in
// the same tick, nothing told (pair-arms 2026-12-06: the host's body of an
// entity read 0 0 0, each push "given here" then "gone here", the guest's
// put back 2 s later, three times).
enum class PushAnswer : std::uint8_t { Give = 0, Moving = 1, Broken = 2, Absent = 3 };
PushAnswer AnswerPush(bool body, bool broken, bool gone, bool following, bool full);

// An entity's parts (a Key's index) in every game: its physical meshes,
// then its colliders (`solid` of them), then the pieces its destruction
// components' fractures freed, component by component. A whole component
// names no part: no game tells one (the owner follows pieces only), so a
// part means the same body on every game once both fractured it. Another
// game's word on `part`, ours having `solid` bodies and `pieces` freed by
// the fractured components before `next`, the first destruction component
// of ours not counted (None: no other), is a body here (Here); past those:
// - `next` Whole (not fractured here): its piece of a fracture not played
//   here yet (the break is told beside its pieces' motion, the engine
//   fractures a frame or more after TriggerDestruction: boss-sasquatch
//   2026-12-06, 16 pieces of a pole told in the tick its break was
//   replayed): Wait for it up to kFractureWaitUs after the first word that
//   waited, then none here (Absent: the lesser path). But one our game
//   broke this session (`brokeUs` ago, by our hand or a replay; kNeverBroke:
//   never) and shows whole again (our world mended it: streamed in again,
//   a reload) is the session's break: Break ours again (its own trigger),
//   once each time it comes back whole (`rebroke`: ours did already and
//   it has not fractured since; Props.reds PartHere), and Wait for its
//   pieces.
// - Unfreed (fractured here, its pieces not freed): Wait within
//   kFractureWaitUs of our break (of the first word when ours is not
//   known), then Gone: they went (a pole's debris times out after 20 to
//   50 s, research devices.md §13.222).
// - None: Gone when no piece of ours is left of a break our game played
//   (its destruction component went with its debris: proof-seated
//   2026-12-06, the partner's pole replayed 54 s before the host's, mended
//   by its reload, broke anew; 45 of the host's pieces "no physical body of
//   that index here"), else Absent. A break our game saw in an earlier
//   session (`brokeEarlier`: the world keeps its wreck, a session's start
//   forgets its breaks) is one too: pair-device-shortcircuit 2026-12-21, a
//   lamp post the host broke in the scenario before, its debris gone, the
//   partner's pieces of it "prop not held" on the host.
// Gone is no lesser path: each game's debris is its own (props.md).
inline constexpr std::uint64_t kFractureWaitUs = 2'000'000;
inline constexpr std::uint64_t kNeverBroke = UINT64_MAX;
enum class PartHere : std::uint8_t { Here = 0, Wait = 1, Absent = 2, Gone = 3, Break = 4 };
enum class Uncounted : std::uint8_t { None = 0, Whole = 1, Unfreed = 2 };
PartHere PartHereOf(std::int32_t part, std::int32_t solid, std::int32_t pieces, Uncounted next,
                    std::uint64_t sinceUs, std::uint64_t brokeUs, bool rebroke,
                    bool brokeEarlier = false);

// A prop as its owner's game has it now.
struct Prop {
  std::uint64_t entity{};
  std::uint8_t part{};
  proto::Vec3 position;
  proto::Quat orientation;
  proto::Vec3 velocity;
  proto::Vec3 spin; // rotation speed, rad/s about world axes
};
proto::PropEntry Pack(const Prop &prop);
Prop Unpack(const proto::PropEntry &entry);
std::array<std::int16_t, 3> PackSpin(const proto::Vec3 &spin);
proto::Vec3 UnpackSpin(const std::array<std::int16_t, 3> &packed);
// The rotation speed that turned `from` into `to` in `seconds` (the shorter
// way: a body read every tick turns less than half a turn between reads);
// none for a non-positive time or a non-finite pose.
proto::Vec3 SpinOf(const proto::Quat &from, const proto::Quat &to, float seconds);
// `orientation` turned at `spin` for `seconds` (negative: back).
proto::Quat Turn(const proto::Quat &orientation, const proto::Vec3 &spin, float seconds);

// Who speaks for each moving prop (the host's arbitration; a guest keeps
// the same of the others' words, to stay silent about a prop another game
// runs and to hold its own instance to that game's word).
// Why a game's word on a prop was taken or not (Speakers::Try): Other,
// another game speaks for it; Area, none does and that game does not run
// the area round its V.
enum class Claimed : std::uint8_t { Taken = 0, Other = 1, Area = 2 };

class Speakers {
public:
  // Taken: `player` may speak for the prop now (none does, or it does
  // already), and it is noted as its speaker. `ownsArea`: whether that
  // game runs the area round its V (a game that does not, asks: PropPush).
  Claimed Try(const Key &key, proto::PlayerId player, std::uint64_t nowUs, bool ownsArea);
  bool Claim(const Key &key, proto::PlayerId player, std::uint64_t nowUs, bool ownsArea) {
    return Try(key, player, nowUs, ownsArea) == Claimed::Taken;
  }
  // Its speaker, while it speaks (kHoldUs after its last word).
  std::optional<proto::PlayerId> Of(const Key &key, std::uint64_t nowUs) const;
  // Another game's word heard (a guest): that game speaks for it.
  void Heard(const Key &key, proto::PlayerId player, std::uint64_t nowUs);
  // A player left: it speaks for nothing any more.
  void Forget(proto::PlayerId player);
  void Expire(std::uint64_t nowUs);
  void Clear() { m_speakers.clear(); }
  std::size_t Size() const { return m_speakers.size(); }

private:
  struct Speaker {
    proto::PlayerId player{};
    std::uint64_t lastUs{};
  };
  std::map<Key, Speaker> m_speakers;
};

// The host's account of where each push went (Endpoint::OnPropPush): the
// game it was routed to answers it, with its refusal (PropRefused), even
// once the pusher's area went to another game meanwhile. Without it a
// refusal was read against the area's owner at the time it came: the host
// refused a push routed to it while the pusher's V was still in its area
// (no body of the prop here), the pusher's V had parted half a second
// before, the refusal was dropped as not the area owner's, and the pusher
// put its part back 2 s later (pair-listen-far 2026-12-22). Kept
// kRoutedUs, past every wait of the pusher (kPushAnswerUs); bounded.
inline constexpr std::uint64_t kRoutedUs = 4'000'000;
inline constexpr std::size_t kMaxRouted = 256;
class Routed {
public:
  void Note(const Key &key, proto::PlayerId pusher, proto::PlayerId to, std::uint64_t nowUs);
  // The game `pusher`'s push on the prop went to, within kRoutedUs.
  std::optional<proto::PlayerId> To(const Key &key, proto::PlayerId pusher,
                                    std::uint64_t nowUs) const;
  // Answered: its routing goes.
  void Answered(const Key &key, proto::PlayerId pusher);
  // A player left: neither its pushes nor those routed to it wait.
  void Forget(proto::PlayerId player);
  std::size_t Size() const { return m_routes.size(); }

private:
  struct Route {
    proto::PlayerId to{};
    std::uint64_t atUs{};
  };
  std::map<std::pair<Key, proto::PlayerId>, Route> m_routes;
};

// Where moved props came to rest in the session: the host keeps every rest
// it accepted, a guest every rest the host sent it (its own back too), in
// the same order, so the two match and the world digest covers them. Full:
// a prop new to the record takes the place of the oldest recorded (Refused
// counts those forgotten: a player who comes later sees them where their
// sector puts them).
class Record {
public:
  // True: news (a prop new to the record, or another rest of one it knows).
  bool Note(const proto::PropRest &rest);
  const proto::PropRest *Find(const Key &key) const;
  bool Knows(const Key &key) const { return m_rests.contains(key); }
  bool Full() const { return m_rests.size() >= kMaxRecord; }
  bool Empty() const { return m_rests.empty(); }
  std::size_t Size() const { return m_rests.size(); }
  std::uint64_t Refused() const { return m_refused; }
  std::uint32_t Digest() const;
  // Every rest, in the order the props were first recorded.
  std::vector<proto::PropRest> InOrder() const;
  // Those within `radius` of `at`, the nearest `most` (the scripts' check of
  // what streamed in).
  std::vector<proto::PropRest> Around(const proto::Vec3 &at, float radius, std::size_t most) const;
  void Clear();

private:
  std::map<Key, proto::PropRest> m_rests;
  std::vector<Key> m_order;
  std::uint64_t m_refused{};
};

// A rest of the record put on our body, by the owner's word or by the
// scripts' check of what streamed in (once a second, Props.reds Check): put
// once. Again only for another rest of it, or once the check saw it gone
// or out of its reach (streamed out: in again where its sector puts it). A
// body that does not stay where it is put (a part its whole entity holds, a
// body put in mid-air that falls) is left alone after, never put in a loop
// (props-node-break 2026-12-05: a lamp's part put there once a second).
inline constexpr float kPutOff = 0.05f; // a body this far from its rest is put there
class Placed {
public:
  // Whether the rest `rest` of `key` is to be put on our body now at `pose`.
  bool Due(const Key &key, const proto::Vec3 &rest, const proto::Vec3 &pose) const;
  // That rest put on its body.
  void Put(const Key &key, const proto::Vec3 &rest) { m_put.insert_or_assign(key, rest); }
  // Its body is not in our world (not streamed in).
  void Gone(const Key &key) { m_put.erase(key); }
  // Those farther than `radius` from `at` are forgotten (out of the
  // check's reach).
  void Keep(const proto::Vec3 &at, float radius);
  void Clear() { m_put.clear(); }
  std::size_t Size() const { return m_put.size(); }

private:
  std::map<Key, proto::Vec3> m_put;
};

// A rest of a prop our game runs, told: in the record, and put already (our
// body lies there). The check of what streamed in puts it again only once
// the body streamed out and in; not marked, it put our own prop back on our
// rest whenever it moved on unfollowed after it (devices-vending,
// police-host-cars 2026-12-16: a vending machine's part, a fence's, held
// kinematic over and over). True: news for the record (Record::Note).
bool TellOwnRest(Record &record, Placed &placed, const proto::PropRest &rest);

// One prop another game runs, as its states arrived: drawn kDrawDelayUs in
// the past, linear between two states; its orientation turned on from each
// of them at its own spin and blended (a prop that tumbles more than half a
// turn between two states turns the way it does, not the shorter way back),
// carried on along its last velocity and spin at most kExtrapolateUs, then
// held.
class Track {
public:
  // A state older than the newest is dropped (the State channel reorders).
  bool Add(std::uint64_t timeUs, const Prop &prop);
  std::optional<Prop> At(std::uint64_t timeUs) const;
  bool Empty() const { return m_samples.empty(); }
  std::uint64_t LastUs() const { return m_samples.empty() ? 0 : m_samples.back().first; }

private:
  std::deque<std::pair<std::uint64_t, Prop>> m_samples;
};

// The owner's moving props for one PropStates: the nearest to a V first,
// at most kMaxPropsPerState (the rest wait for the next round: a prop far
// from every V is drawn a round later, never starved since a round's pick
// rotates the ones left out to the front).
class Budget {
public:
  std::vector<proto::PropEntry> Pick(std::span<const Prop> moving,
                                     std::span<const proto::Vec3> viewers);

private:
  std::map<Key, std::uint32_t> m_waited;
};

// Whether a prop at `at` is within kShareRange of one of `viewers`.
bool Near(const proto::Vec3 &at, std::span<const proto::Vec3> viewers);
} // namespace tandem::props
