#pragma once

// Devices and world objects (docs/architecture/devices.md): the session's
// record of every device anyone touched or asked about. The host's is the
// authority (its game reports what its devices are, guests' requests are
// judged against it); a guest's is its copy of the host's word.
//
// Platform-independent: the endpoint uses it on both sides, the plugin and
// the mock player on top of it.

#include "tandem/comms.hpp"
#include "tandem/protocol.hpp"

#include <compare>
#include <cstdint>
#include <deque>
#include <map>
#include <optional>
#include <set>
#include <utility>
#include <vector>

namespace tandem::devices {
// A device's name: its entity's static id and its persistent state's class.
struct Key {
  std::uint64_t entity{};
  std::uint64_t cls{};
  friend auto operator<=>(const Key &, const Key &) = default;
};
inline Key KeyOf(const proto::DeviceState &state) { return {state.entity, state.cls}; }
inline Key KeyOf(const proto::DeviceUse &use) { return {use.entity, use.cls}; }

// What a device is (status, state bits, value), whoever said it and how.
struct What {
  std::int8_t status{};
  std::uint16_t flags{};
  std::int32_t value{proto::kDeviceNoValue};
  friend bool operator==(const What &, const What &) = default;
};
inline What WhatOf(const proto::DeviceState &state) {
  return {state.status, state.flags, state.value};
}
inline What WhatOf(const proto::DeviceUse &use) { return {use.status, use.flags, use.value}; }

// The record is bounded: a guest cannot fill the host's memory by asking
// about devices that do not exist.
inline constexpr std::size_t kMaxDevices = 4096;

class Ledger {
public:
  // Host: our game says what a device is now (`state.by`: who made it so).
  // The record to send to everyone when it is new or changed (its revision
  // counted here; quiet when it is new and nobody's doing: the device was
  // like that); nullopt for a repeat, or when the record is full.
  // `quiet`: our new world's answer after a save loaded inside the session
  // (Anew): a change is a record to set, never one to play (a barrel its
  // save has blown up would blow up on every screen).
  std::optional<proto::DeviceState> Report(proto::DeviceState state, bool quiet = false);

  // Host: a guest's request to make a device something.
  enum class Verdict {
    Grant, // ours to apply: nobody else changed it since what the guest saw
    Stale, // someone else did: void, the guest gets the record back
    Same,  // it is that already
    Full,  // unknown device and no room for it
  };
  Verdict Judge(const proto::DeviceUse &use) const;

  // Guest: the host's word. False for what we have already (a repeat, a
  // resync of what never changed) or what is older than what we have.
  bool Accept(const proto::DeviceState &state);

  const proto::DeviceState *Find(const Key &key) const;
  const std::map<Key, proto::DeviceState> &All() const { return m_devices; }
  std::size_t Size() const { return m_devices.size(); }
  void Clear() { m_devices.clear(); }
  // Host: a device our new world has nothing of (Anew); true if it was kept.
  bool Forget(const Key &key) { return m_devices.erase(key) > 0; }
  // The same on the host and on a guest that has every record.
  std::uint32_t Digest() const;
  // Host: new devices a full record left out (Report, Judge's Full), told
  // as `device not recorded`.
  std::uint64_t Refused() const { return m_refused; }
  void Refuse() { ++m_refused; }

private:
  std::map<Key, proto::DeviceState> m_devices;
  std::uint64_t m_refused{};
};

// Host: a save of ours loaded inside the session (Endpoint::OurWorldAnew,
// research §13.349): the record is our old world's. Our new world's game is
// asked about every device it holds, as a guest's question is
// (DeviceAsked): each it has a state for says it again (Answer: a change is
// set quietly on every copy); once our game is heard in its new world (its
// V's state, or an answer) and kAnewGraceUs has passed, the ones it said
// nothing of are forgotten (Due), and every guest is sent the record again
// (DeviceSet): its copy of those goes back to what its own save had, as for
// a device the session never touched. Nothing is emptied in between: a
// guest sees the old word until the new one replaces it.
//
// The grace runs from our game's first answer: its devices answer only once
// its new world plays (Devices.reds, past the loading screen). Our V's
// state comes behind the loading screen already: from it, only a backstop
// (kAnewBackstopUs) for a new world that has none of the record's devices.
// Started at our V's first state (until pass 5, 2026-12-15), the grace ran
// out behind a typical loading screen and every device was forgotten, the
// guests' copies snapped back to their saves until the late answers came.
inline constexpr std::uint64_t kAnewGraceUs = 3'000'000;
inline constexpr std::uint64_t kAnewBackstopUs = 30'000'000;
// A question our game has not answered for this long is forgotten (the
// endpoint's asks: its answer, if it ever comes, is then recorded).
inline constexpr std::uint64_t kAskForgetUs = kAnewBackstopUs;
class Anew {
public:
  // The questions: every device of the record (kept until answered or due),
  // with the grace our game has once it answers (Timing::anewGrace).
  void Begin(const Ledger &record, std::uint64_t graceUs = kAnewGraceUs,
             std::uint64_t backstopUs = kAnewBackstopUs);
  bool Asking() const { return m_on; }
  // Our game's word on a device: true when it answers our question (taken
  // off the list). The first starts the grace.
  bool Answer(const Key &key, std::uint64_t nowUs);
  // Our V is in its new world (its state, maybe behind the loading screen):
  // the backstop starts (once).
  void Heard(std::uint64_t nowUs);
  // The grace is over: the devices never answered, and the questions end.
  // None: not over yet (or nothing asked).
  std::optional<std::vector<Key>> Due(std::uint64_t nowUs);
  void Clear();

private:
  std::set<Key> m_asked;
  bool m_on{};
  bool m_answered{};
  std::uint64_t m_graceUs{kAnewGraceUs};
  std::uint64_t m_backstopUs{kAnewBackstopUs};
  std::uint64_t m_untilUs{}; // 0: our game not heard yet
};

// A device of a quest's or a player's turned (devices.md, "Turned"): its
// own state says its attitude was changed (SensorDeviceControllerPS
// IsAttitudeChanged: the Friendly Mode quickhack and a breach's daemon, the
// game's SetDeviceFriendly or SetDeviceNeutral; and a quest's
// QuestForceAttitude), or a player holds it (the takeover). A quest's forces
// any group (q112, q115, q301, mq015... set "hostile", "neutral",
// "friendly", "player"): turned only when that group is friendly to the
// player's. A player's turn after a quest's is a player's.
bool Turned(bool controlled, bool attitudeChanged, bool questForced, bool questFriendly);

// The plugin's queues of device words between the game thread and the net
// thread (Runtime): bounded; taken a page at a time by the game (a whole
// record of questions at a host's load would make it answer thousands in
// one tick, past the answers' queue); what does not fit is counted, never
// silently (`device not matched`).
inline constexpr std::size_t kDevicePage = 512;
class Queue {
public:
  explicit Queue(std::size_t most) : m_most(most) {}
  // False: full, counted (TakeDropped). `pastCap`: the caller's
  // consistency::Admit takes it past the cap (a burst, a loading screen).
  bool Push(proto::Message message, bool pastCap = false);
  std::size_t Most() const { return m_most; }
  // The oldest `most`, in order; the rest wait.
  std::vector<proto::Message> Take(std::size_t most);
  std::size_t Size() const { return m_items.size(); }
  std::uint64_t TakeDropped() { return std::exchange(m_dropped, 0); }
  void Clear() { m_items.clear(); }

private:
  std::deque<proto::Message> m_items;
  std::size_t m_most;
  std::uint64_t m_dropped{};
};

// Host: who breached what (Breach Protocol, devices.md). A network is
// breached once for everyone, and so is an NPC through the quickhack: the
// first breach of each is granted, any later one refused, whoever asks.
// The device record has the last word on a network: an access point it
// holds as breached by someone else (the host's world, another player) is
// refused too.
class Breaches {
public:
  using Verdict = proto::BreachVerdict;
  Verdict Judge(const Key &network, proto::PlayerId player, const Ledger &record) const;
  Verdict JudgeNpc(proto::NpcId npc) const;
  // Granted: remembered for good (a breach outlives its breacher).
  void Note(const Key &network, proto::PlayerId player) { m_networks.emplace(network, player); }
  void NoteNpc(proto::NpcId npc, proto::PlayerId player) { m_npcs.emplace(npc, player); }
  // Who breached it first (kNoPlayer: nobody, or the host's world).
  proto::PlayerId By(const Key &network, const Ledger &record) const;
  proto::PlayerId ByNpc(proto::NpcId npc) const;
  std::size_t Size() const { return m_networks.size() + m_npcs.size(); }
  // Host: our old world's networks' breaches (a save loaded inside the
  // session): they are as our new world has them (the record's word). Its
  // NPCs' stay: their ids are never used again, and a guest's NPC breached
  // still runs in that guest's world.
  void ForgetNetworks() { m_networks.clear(); }

private:
  std::map<Key, proto::PlayerId> m_networks;
  std::map<proto::NpcId, proto::PlayerId> m_npcs;
};

// What a granted breach makes of its access point's record: breached and
// open, by the breacher (from what the record has, else on).
proto::DeviceState BreachedState(const Key &network, proto::PlayerId player,
                                 const proto::DeviceState *record);

// The breacher's side of the host's grant (devices.md, "Breach Protocol"):
// a won breach pays its rewards (the datamine's money, components and
// shards) only once the host has granted it. One hold per minigame won,
// with each network (or the NPC) it breached, settled once each is
// answered: granted for all of them, it is paid; refused for any (someone
// was first: vanilla offers no breach of a device one of whose networks is
// breached), it is not, and `by` names the first refusal's breacher. The
// host's game holds its own the same way (its answer comes at once).
// Unanswered for kBreachHoldUs (a host that froze), or the session over:
// paid, as alone, unless a refusal was heard already.
inline constexpr std::uint64_t kBreachHoldUs = 3'000'000;
class BreachHolds {
public:
  struct Target {
    Key network;
    proto::NpcId npc{};
    friend auto operator<=>(const Target &, const Target &) = default;
  };
  struct Decision {
    std::uint32_t hold{};
    bool paid{};
    proto::PlayerId by{}; // refused: who breached it first (kNoPlayer: the host's world)
    bool answered{};      // false: nobody answered (the hold ran out, the session ended)
                          // before a refusal
    friend bool operator==(const Decision &, const Decision &) = default;
  };
  // Our breach `hold` waits for the host's word on `target` too.
  void Hold(std::uint32_t hold, Target target, std::uint64_t nowUs);
  // The host's answer on one target of our oldest hold that waits for it:
  // the hold it settles, if any.
  std::optional<Decision> Answer(const proto::BreachResult &result);
  // The holds the host left unanswered for kBreachHoldUs.
  std::vector<Decision> Expire(std::uint64_t nowUs);
  // The session is over: every hold is settled (our world is our own again).
  std::vector<Decision> End();
  std::size_t Size() const { return m_holds.size(); }

private:
  struct Held {
    std::uint32_t hold{};
    std::vector<Target> waiting;
    proto::PlayerId by{};
    std::uint64_t sinceUs{};
    bool refused{};
  };
  std::vector<Held> m_holds;
};

// ---- A device's fire: who speaks for a turret (devices.md) ----
//
// The game that speaks for the turrets around `player`: its copy of each
// fires on its own and it says each one's aim and shots (DeviceFire), which
// every other copy there follows and draws. The host, for itself and for a
// guest linked with it (the host's world is the one played there); for a
// guest apart from the host, the game that owns that guest's area
// (regions::AreaOwner: its own, or a guest that outranks it near it; none
// known: its own). So two guests near each other and far from the host see
// one turret fire one way, at whichever of them it took.
proto::PlayerId TurretSpeaker(proto::PlayerId player, proto::PlayerId host, bool linkedWithHost,
                              proto::PlayerId areaOwner);
// Host: where a guest's word on a turret goes. A speaker's own Aim, Shot or
// Idle (`player` speaks for itself) is passed to the players linked with
// it (Relay); a Seen or Lost goes to the speaker of its sender: our own
// game (Ours) when that is us, the speaker's (Speaker) when it is another
// guest; anything else goes nowhere (Drop: a word not that game's to say,
// or a copy that fires on its own and tells nobody).
enum class FireRoute : std::uint8_t { Drop, Ours, Speaker, Relay };
FireRoute RouteFire(proto::DeviceFireKind kind, proto::PlayerId player, proto::PlayerId speaker,
                    proto::PlayerId host);
// A guest: whether a turret's word the host passed us is ours to apply. Its
// fire (Idle, Aim, Shot) from our speaker only (the host's says none:
// kNoPlayer); a Seen or Lost of another player's copy when we speak.
bool HearsFire(proto::DeviceFireKind kind, proto::PlayerId from, proto::PlayerId you,
               proto::PlayerId speaker, proto::PlayerId host);

// ---- A turret in a player's hands (devices.md) ----
//
// A held device no id names in every game (spawned: a dynamic EntityID) is
// named by where it stands, packed in 64 bits: the top bit set, then x, y
// and z in quarter metres, 21 bits each (±262 km). Each game takes its own
// sensor device within kPlaceReach of that place as the one held.
inline constexpr float kPlaceReach = 1.5f;
std::uint64_t PlaceKey(const proto::Vec3 &place);
proto::Vec3 PlaceOf(std::uint64_t key);
//
// Host: who holds each turret, first come. A player's word (TurretHands)
// makes it the holder of a turret nobody holds; it holds it until its let-go
// (reliable), its leaving or until unheard of for kTurretClaimUs. Another
// player's word on it meanwhile is not passed on: a claim is refused (its
// game is told who holds it, at most once per kTurretHoldUs while it keeps
// claiming), a let-go is dropped (it would free the holder's copies).
// kTurretClaimUs outlasts a copy's silence (kTurretHandsHoldS): the holder's
// words go on the State channel, and 1.1 s of them lost (a lossy link's
// outage) gave the turret to another player while the holder still held it
// in its game, both at the turret 1.5 s (sim-fuzz --players 4, seed 6019).
inline constexpr std::uint64_t kTurretHoldUs =
    static_cast<std::uint64_t>(proto::kTurretHandsHoldS * 1'000'000.f);
inline constexpr std::uint64_t kTurretClaimUs = 3 * kTurretHoldUs;
class TurretHolds {
public:
  enum class Verdict : std::uint8_t {
    Pass,   // passed on: the holder's word, or a turret nobody holds
    Refuse, // a claim on another's turret: its game is told (`holder`)
    Drop,   // not passed on, nobody told
  };
  struct Answer {
    Verdict verdict{};
    proto::PlayerId holder{}; // Refuse: who holds it
    friend bool operator==(const Answer &, const Answer &) = default;
  };
  Answer On(proto::PlayerId player, const proto::TurretHands &hands, std::uint64_t nowUs);
  // Who holds a turret now (kNoPlayer: nobody).
  proto::PlayerId Holder(std::uint64_t entity, std::uint64_t nowUs) const;
  // A player left: what it held is free.
  void Forget(proto::PlayerId player);
  std::uint64_t Refused() const { return m_refused; }

private:
  struct Hold {
    proto::PlayerId player{};
    std::uint64_t heardUs{};
  };
  std::map<std::uint64_t, Hold> m_holds;
  // When each (player, turret) claim was last refused.
  std::map<std::pair<proto::PlayerId, std::uint64_t>, std::uint64_t> m_refusedUs;
  std::uint64_t m_refused{};
};

// ---- Glass and breakable scenery (devices.md) ----
//
// A break is told by the game that saw it and replayed by the others.
// Replaying one breaks the piece here too, which our game sees as a break
// of its own: Fractures tells the two apart, and one pane shattering in
// many pieces from the stream of them.

// What a game may say (a magazine through a glass front), and what the host
// passes on for each guest.
inline constexpr double kFractureBurst = 24, kFracturesPerSecond = 12;
inline constexpr double kHostFractureBurst = 48, kHostFracturesPerSecond = 24;
// Two breaks this close, this soon after each other, are one piece going.
inline constexpr float kFractureSpot = 0.75f;
inline constexpr std::uint64_t kFractureWindowUs = 1'500'000;
// A break this close to one we just replayed is that replay's own.
inline constexpr float kFractureEcho = 1.5f;
inline constexpr std::uint64_t kFractureEchoUs = 2'000'000;
inline constexpr std::size_t kMaxFractureSpots = 256, kMaxFracturedParts = 4096;

// Another game's break as it happens: heard within kBreakFreshUs of its
// time (proto::Fracture::timeUs, the host clock; one stamped ahead of ours,
// two guesses of one clock, too). Its pieces fall now, and the game that
// runs the area follows them (props.md). An older one (a late joiner's
// replay of the session's record, one that waited for our V) broke long
// ago where it was told: its pieces lie where the record has them, and our
// replay's falling pieces are followed by nobody (pair-crowd-crossings
// 2026-12-06: a joiner replayed a pole the host broke 52 s before, ran its
// area at its join, and told 28 pieces moving that the host had at rest or
// let go: "prop not held" there). Unstamped (0): not as it happens.
inline constexpr std::uint64_t kBreakFreshUs = 2'000'000;
bool FreshBreak(std::uint64_t brokeUs, std::uint64_t hostNowUs);

class Fractures {
public:
  // Our game saw something break. True: to tell the others (not the echo of
  // a break we replayed, not a piece already told, within our rate).
  // `whole`: our world showed that named part whole right before it broke
  // (a world node's instance: the engine mends one, streamed in whole again
  // after a break, props-node-break 2026-12-05), so a part known broken broke
  // anew: told again, unless it is the echo of a replay within
  // kFractureEchoUs.
  bool Ours(const proto::Fracture &fracture, std::uint64_t nowUs, bool whole = false);
  // Another game's break. True: ours to replay (not one that broke here
  // already, by our own doing or an earlier word). `whole`: that named part
  // stands whole in our world now, whatever broke it before: replayed.
  bool Theirs(const proto::Fracture &fracture, std::uint64_t nowUs, bool whole = false);
  // Another game's break that waited (our V far, its entity not streamed
  // in) replayed only now: what our game sees of it from now is its echo.
  void Replaying(const proto::Fracture &fracture, std::uint64_t nowUs) {
    Note(fracture, nowUs, false);
  }
  // When our game last saw a named part of this entity break this session
  // (told, or another game's replayed here); none: never.
  std::optional<std::uint64_t> BrokeAt(std::uint64_t entity) const;
  // Whether our game saw a named part of this entity break in an earlier
  // session of this run (the world keeps its wreck; props::PartHereOf).
  bool BrokeEarlier(std::uint64_t entity) const { return m_earlier.contains(entity); }
  // A new session: nothing is remembered but the entities broken
  // (BrokeEarlier, up to kMaxFracturedParts).
  void Clear();
  std::uint64_t Told() const { return m_told; }
  std::uint64_t Replayed() const { return m_replayed; }
  std::uint64_t Echoes() const { return m_echoes; }
  std::uint64_t Repeats() const { return m_repeats; }
  std::uint64_t Held() const { return m_held; }

private:
  struct Spot {
    proto::Vec3 at;
    std::uint64_t atUs{};
    bool ours{};
  };
  enum class Whose { Anyone, Ours, Theirs };
  using Part = std::pair<std::uint64_t, std::uint64_t>; // entity, component
  const Spot *Near(const proto::Vec3 &at, float within, std::uint64_t nowUs, std::uint64_t window,
                   Whose whose) const;
  void Note(const proto::Fracture &fracture, std::uint64_t nowUs, bool ours);
  // Pieces with no name of their own, lately: where, and whose word.
  std::deque<Spot> m_spots;
  // The named parts broken this session: whether ours told it first, when.
  struct Broke {
    bool ours{};
    std::uint64_t atUs{};
  };
  std::map<Part, Broke> m_parts;
  std::set<std::uint64_t> m_earlier;
  comms::Limiter m_rate{kFractureBurst, kFracturesPerSecond};
  std::uint64_t m_told{}, m_replayed{}, m_echoes{}, m_repeats{}, m_held{};
};

// What broke in the session, for who was not there (devices.md, "Glass and
// breakable scenery"): one entry per piece, a named part by its entity and
// component, a nameless piece by the metre cell it broke in. The host keeps
// every break it relays, a guest every break the host sent it (its own
// back too), so the two match and the world digest covers them. Full: a
// new piece takes the place of the oldest (Forgotten counts those: a player
// who comes later sees them whole).
inline constexpr std::size_t kMaxFractureRecord = 2048;
inline constexpr float kFractureCell = 1.f;

class FractureRecord {
public:
  // True: a piece new to the record, kept (oldest first in InOrder).
  bool Note(const proto::Fracture &fracture);
  bool Has(const proto::Fracture &fracture) const { return m_keys.contains(KeyOf(fracture)); }
  bool Full() const { return m_keys.size() >= kMaxFractureRecord; }
  bool Empty() const { return m_keys.empty(); }
  std::size_t Size() const { return m_keys.size(); }
  // The same on the host and on a guest that heard everything, whatever
  // the order it heard it in.
  std::uint32_t Digest() const;
  const std::vector<proto::Fracture> &InOrder() const { return m_order; }
  std::uint64_t Forgotten() const { return m_forgotten; }

private:
  using Piece = std::pair<std::uint64_t, std::uint64_t>; // entity, component (or cell)
  static Piece KeyOf(const proto::Fracture &fracture);
  std::set<Piece> m_keys;
  std::vector<proto::Fracture> m_order;
  std::uint32_t m_sum{};
  std::uint64_t m_forgotten{};
};

// Guest: when to ask for the record again. As for the other domains
// (consistency::Checker): it must differ twice in a row, and is asked for at
// most once per cooldown.
class DigestCheck {
public:
  explicit DigestCheck(std::uint64_t cooldownUs = 5'000'000) : m_cooldownUs(cooldownUs) {}
  bool Compare(const proto::DeviceDigest &host, const proto::DeviceDigest &ours,
               std::uint64_t nowUs);
  std::uint32_t Mismatches() const { return m_mismatches; }
  std::uint32_t Requests() const { return m_requests; }

private:
  std::uint64_t m_cooldownUs;
  bool m_last{};
  std::uint64_t m_askedUs{};
  std::uint32_t m_mismatches{}, m_requests{};
};

// ---- A device's quickhack, on every copy (devices.md) ----
//
// Host: the hacks that hold each device. A hack of a device that another
// player's hack holds (its length not run out) is a double: not passed on,
// so the device glitches once everywhere (vanilla greys a glitching
// device's quickhacks out; two players within a ping both got theirs
// through). The same player's again, or anyone's once it ran out, passes.
// A hack at once (no length) holds for kHackAtOnceHoldUs. At most
// kMaxDeviceHacks held: the one that ends first makes room.
inline constexpr std::size_t kMaxDeviceHacks = 256;
inline constexpr std::uint64_t kHackAtOnceHoldUs = 1'000'000;
class Hacks {
public:
  enum class Verdict : std::uint8_t { Pass, Double };
  Verdict Judge(const proto::DeviceHack &hack, std::uint64_t nowUs);
  // Who holds a device now (kNoPlayer: nobody).
  proto::PlayerId Holder(const Key &key, std::uint64_t nowUs) const;
  std::uint64_t Doubled() const { return m_doubled; }
  std::size_t Size() const { return m_holds.size(); }

private:
  struct Hold {
    proto::PlayerId player{};
    std::uint64_t untilUs{};
  };
  std::map<Key, Hold> m_holds;
  std::uint64_t m_doubled{};
};

// Another game's hack, heard at `hostNowUs`: what is left of it (seconds)
// for our copy to play, or nullopt when it is over and is not played (what
// it did is in the device's state). A hack that lasts is played with what
// is left on the host clock, at least kHackLeastS (its end then comes with
// the host's copy's); one at once within kHackLateS of its start.
inline constexpr float kHackLeastS = 0.25f, kHackLateS = 3.f;
std::optional<float> HackLeft(float seconds, std::uint64_t startUs, std::uint64_t hostNowUs);

// How long a hack's action waits for its investigators (devices.md, "Who
// comes to look"): 0, run at once. An NPC walks to a distracting device
// only if the device lists it as a willing investigator
// (ReactionManagerComponent.ShouldStimBeProcessed drops the Distract
// stimulus for anyone else), a list the quickhack wheel's hover fills (the
// device's area effect run over its stim range). A hack played without that
// hover (another player's on our copy, a test's) has it filled first (the
// NPCs within its stimulus range), and its action runs kPrimeS later: a distraction, a
// screen's glitch, a radio's noise, when at least kHackLeastS of it is left
// after the wait. The rest bring nobody to look, or happen at once.
inline constexpr float kPrimeS = 0.3f;
float PrimeSeconds(std::int32_t kind, float leftS);

// Whether a hack's kind lures NPCs to look (a distraction, a screen's
// glitch, a radio's noise): its device's glitch is the lure. Another kind's
// glitch is what it left (a trap set off stays glitching, spent:
// ActivatedDeviceTransfromAnim.OnActivateDevice, ShouldGlitchOnActivation).
bool Lures(std::int32_t kind);

// Whether our copy, told to glitch (the session's word, a guest's
// request), leaves that glitch to another player's hack it plays: one that
// lures, with time left (`playingLeftS`), glitches the device itself when
// its action runs (kPrimeS later), its look, sound and stimulus at once, as
// the hacker's quickhack does in vanilla. The quest's glitch on top
// (QuestStartGlitch) started the look before it, a second time (a vending
// machine dropped its junk twice), and the NPCs it called stood still
// (pair-device-distract-guest, 2026-12-05).
bool GlitchIsTheHacks(std::int32_t kind, float playingLeftS);

// Whether our copy plays a hack heard of another game: only a copy in our
// world (else its state follows the session's word as it comes), and not
// one that plays a hack still (ours or another's: it glitches once).
enum class Replay : std::uint8_t { Play, NotHere, Playing };
Replay ReplayOf(bool loaded, float playingLeftS);

// The glitch bit our look takes our copy to have (kDeviceGlitching). Every
// copy plays a hack for its length on the host clock (its own timer): for
// kGlitchHoldS after the hack our copy played (ours or a replay) ended
// (`endedAgoS` in [0, kGlitchHoldS)), the copy counts as glitching while the
// session's word has it so, or says nothing yet. So the end of a hack is
// never told as a change of ours (the host's copy ends itself), and our
// copy is not made to glitch again while the host's keeps glitching longer
// (vanilla holds it while that game's NPCs investigate it). A word that the
// glitch is over ends the hold (the script forgets the hack).
inline constexpr float kGlitchHoldS = 30.f;
std::uint16_t SeenFlags(std::uint16_t flags, bool known, std::uint16_t wanted, float endedAgoS);

// The state bits a guest tells the host of a change of its copy (its V's
// doing): after the hack its copy played ended (`endedAgoS` in [0,
// kGlitchHoldS), as SeenFlags), without the glitch bit. That glitch is the
// hack's, which every copy plays and ends on its own; told, the host's copy
// would glitch again on request, its word holding both copies glitching
// (the game sets the hacked bit as a glitch ends: "on, hacked+glitching"
// told, both TVs glitching and marked for good, pair-device-glitch
// 2026-12-05; an activation's at once, pair-device-steam).
std::uint16_t ToldFlags(std::uint16_t flags, float endedAgoS);

// Whether our copy's state bits are the session's word. Where our world
// exposes every device's quickhacks by default (the ping preset's
// QuickHacksExposedByDefault), our look cannot read a device's own exposure
// and never sets kDeviceExposed: the bit is not compared, so a breached
// access point the host has "exposed+breached" matches ours (breach-host,
// 2026-11-29).
// A lift our copy has at rest (`canPause` false: its cabin arrived before the
// word that the host's quest holds it on its way came) cannot be paused:
// kDevicePaused is not compared, and its floor says the rest.
bool Matches(std::uint16_t flags, std::uint16_t wanted, bool exposedByDefault,
             bool canPause = true);

// A lift's movement as the game keeps it (gamePlatformMovementState): 0
// stopped, 1 paused (a quest holds it: QuestStopElevator, the lift of V's
// megabuilding in the prologue, Arasaka Tower's), 2 and 3 on its way. The
// game's own IsMoving says no of a paused lift, and its active floor is
// still the one it left: read as "at the floor it left", the host said so
// mid-ride, a guest's copy (which no quest pauses) was sent back there on
// arrival, and a guest's request started a ride on the lift the host's
// quest held. No copy starts a ride on a lift that is not stopped.
inline bool LiftRides(std::int32_t movement) { return movement != 0; }
// The floor a lift's record names: where it goes while it moves (every
// game's cabin leaves together), where it is at rest; paused, what the
// record named before (`last`, < 0: never read): a pause changes nothing.
// Its target is no help then: unsaved, 0 until its first ride, -1 after
// each (research devices.md, "m_targetFloor").
// An automatic door (EDoorType.AUTOMATIC) our copy closed by itself, the
// session's word still open (devices.md, "Automatic doors"): its closing is
// each game's own (the game closes it once nobody is in its doorway; on the
// host the other Vs' puppets count), so a guest neither asks the host for it
// nor is put back open. Only its opening is asked, at most once a pass: a
// busy doorway asked twice a pass, and a guest's V standing in it had the
// host's copy shut on it. `flags` our copy's bits, `wanted` the word's.
bool ClosesItself(bool automaticDoor, std::uint16_t flags, std::uint16_t wanted);
// A guest's own state of a device, kept for the session's end (PutBack):
// its bits as read, but an automatic door's never open. Its opening is the
// door's own doing for whoever stands in its doorway (ClosesItself's other
// half): read open at the first look (our V beside it as the session
// began), the leave put it back open, a door that shuts itself opened by
// our own world's "put back" (devices-guest, 2026-12-21: the test field's
// door, open by itself at the first look, was the own state, and the leave
// had nothing to put back).
std::uint16_t OwnFlags(bool automaticDoor, std::uint16_t flags);

// Host: whether our camera tells our security system where a guest's V's
// puppet is now (devices.md, "A camera's watch"), while that guest's copy of
// it has its V locked: once every kCameraFeedS, while our system is in
// combat already (the alarm is the session's word), our camera on and not
// turned. `sinceFedS` since the last (negative: a clock gone back, fed).
inline constexpr float kCameraFeedS = 1.f;
bool CameraFeeds(bool combat, bool on, bool turned, float sinceFedS);

// Guest: whether our copy of a camera that follows our V has lost it, our V
// `distance` m from it, past its senses' reach `senseRange` (its sense
// cone's far end; 0 or less: unknown, kept). Vanilla loses a followed target
// at once when its senses stop seeing it out of that range
// (SensorDevice.OnSenseVisibilityEvent, IsCurrentTargetOutOfSenseRange);
// that event never came for a V gone 230 m off (pair-devices-camera-watch,
// 2026-12-21: the copy followed it 30 s on, the host fed its puppet).
bool CameraLosesTarget(float distance, float senseRange);

// What our copy of a lift does for the session's word on its pause
// (kDevicePaused; `movement` our copy's gamePlatformMovementState): +1 hold
// it (QuestStopElevator: on its way, not held), -1 let it go
// (QuestResumeElevator: held, the word says not), 0 nothing (at rest: it
// arrived, nothing to hold; or it is so already).
inline std::int32_t LiftPause(std::int32_t movement, bool paused) {
  if (paused && (movement == 2 || movement == 3))
    return 1;
  if (!paused && movement == 1)
    return -1;
  return 0;
}
inline std::int32_t LiftFloor(std::int32_t movement, std::int32_t target, std::int32_t active,
                              std::int32_t last) {
  if (movement == 0)
    return active;
  if (movement == 1)
    return last >= 0 ? last : active;
  return target >= 0 ? target : active;
}

// Whether our game tells the session of an action its device's state just
// started (its Notify): a kind we play on the others' copies (`kind`, a
// DeviceHackKind; < 0: another action), done by our own V (a replay's
// executor is a puppet, a quest's nobody), as it starts. A timed action's
// completion (its length 0) is its end; an overload, an activation or a
// radio's blast may come at once (the script drops a repeat that is the
// end of ours; a blast has none).
bool TellsHack(std::int32_t kind, bool started, bool byOurV);

// Whether our V's action just queued (`seconds` long) on a device our V's
// hack holds until `untilS` (0: none of ours; script seconds, as `nowS`) is
// that hack's end, not another: an overload's or an activation's end is the
// same action at no length (OnDelayedActionEvent), until 1 s past it; a
// distraction's comes back at its full length as its time runs out
// (pair-device-distract-streamed 2026-12-21: told again 0.05 to 0.09 s
// after its end, the partner's copy played it anew and was never unmarked),
// within kHackEndS of it either way. Our V cannot hack a device again
// while its hack holds.
inline constexpr float kHackEndS = 0.5f;
bool OurHackEnds(float seconds, float untilS, float nowS);

// Whether another player's hack is marked on a device in our world ("Hacked
// by NAME", devices.md "A partner's hack, marked"): while a hack of theirs
// our copy plays holds (`playing`: a distraction, an overload, a trap set
// off, kHackMarkLeastS at least), or the device glitches, on any device
// (the hacker's lure: unless `kind`, the hack of theirs that left it so, is
// one that lures nobody, Lures; < 0: none known); turned (friendly) or
// switched off by a quickhack (`hacked`) on an enemy's device only.
inline constexpr float kHackMarkLeastS = 5.f;
bool Marked(std::int8_t status, std::uint16_t flags, bool enemy, bool playing, std::int32_t kind);
} // namespace tandem::devices
