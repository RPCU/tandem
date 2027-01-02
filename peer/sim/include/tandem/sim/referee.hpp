#pragma once

// The referee (docs/architecture/sim.md): every message one game receives
// from another, checked against the protocol and the authority table
// (docs/ARCHITECTURE.md). It watches an Endpoint's wire (Endpoint::SetWireTap)
// from one side, host or guest, keeps its own record of what was said either
// way, and reports each breach with the rule it broke.
//
// Two kinds of finding:
// - a violation (`referee: [rule] ...`): the other game did what the
//   protocol forbids. Certain, whatever the network does: every scenario
//   rejects such a line.
// - a hint (`referee-hint: [rule] ...`): legal on the wire but suspect (a
//   state held for very long, a burst, a health bar that fell more often
//   than it was hit). Counted and shown, never a failure by itself.
//
// Needs no network: tests feed it messages (tests/referee_test.cpp).

#include "tandem/endpoint.hpp"
#include "tandem/protocol.hpp"
#include "tandem/regions.hpp"

#include <array>
#include <cstdint>
#include <deque>
#include <functional>
#include <map>
#include <optional>
#include <set>
#include <string>
#include <tuple>
#include <vector>

namespace tandem::sim {
struct Finding {
  std::string rule; // "authority.host-only", "ids.unknown-npc"...
  std::string text;
  bool hint{};
  std::uint64_t atUs{};
  // "referee: [rule] text", or "referee-hint: ...".
  std::string Line() const;
};

class Referee {
public:
  // Every time below is in microseconds.
  struct Limits {
    // Rates, per sender and message type, over `rateWindowUs`.
    std::uint64_t rateWindowUs{3'000'000};
    float playerStateHz{80.f}, poseHz{80.f}, vehicleHz{80.f}, shotHz{60.f};
    // NPC states: 30 a second an owner, a dense list in up to 4 messages,
    // three owners relayed by a host (netcode.md, NPC motion).
    float npcStatesHz{240.f}, awarenessHz{15.f}, digestHz{3.f}, pingHz{6.f};
    // A V's noises (each kind gated by its game, footsteps to 4 a second)
    // and its thrown objects' paths (4 a second an object in flight).
    float noiseHz{40.f}, throwPathHz{24.f};
    // A turret in a player's hands (5 a second while held).
    float turretHandsHz{12.f};
    // NPC voice lines: 10 a second an owner, three owners relayed by a host.
    float npcVoiceHz{32.f};
    // A game's moving props: 10 a second while any moves (props.md).
    float propStatesHz{14.f};
    float eventsHz{400.f};      // every reliable message together (hint)
    float bytesPerSecond{2e5f}; // everything together (hint)
    // At the game's digests (3 s); Attach raises it for an endpoint whose
    // digests come faster (a guest may ask once per digest).
    std::uint32_t resyncsPer10s{6};
    // Sizes (encoded bytes).
    std::size_t playerStateBytes{64};
    std::size_t stateBytes{1372}; // beyond it ENet fragments, reliably
    // Two members of one community entry at one post, told after this long
    // (0: never, ids.one-person): the block's games alone (block.cpp), whose
    // worlds stand a step apart; in a real world two posts may be as near.
    std::uint64_t onePostUs{};
    // A state held and never released.
    std::uint64_t takedownHoldUs{30'000'000};
    std::uint64_t grappleHoldUs{300'000'000};
    std::uint64_t timeEffectUs{180'000'000};
    std::uint64_t reviveUs{30'000'000};
    std::uint64_t downUs{600'000'000};
    std::uint64_t outUs{180'000'000};
    std::uint64_t ringingUs{120'000'000};
    std::uint64_t holdAfterLeaveUs{2'000'000};
    // A guest's shot, action or upload while its V is down or out.
    std::uint64_t downGraceUs{1'500'000};
    // A host's Epoch is acknowledged within this.
    std::uint64_t epochAckUs{5'000'000};
    // A domain's digest may differ for this long (two digests, a resync,
    // its cooldown); Attach sets both from the endpoint's timings.
    std::uint64_t digestGraceUs{20'000'000};
    std::uint64_t digestSilenceUs{20'000'000};
    // A state's time against the host clock.
    std::uint64_t clockSkewUs{3'000'000};
    // ...and the lag a reliable one may add behind it: a one-shot lost and
    // sent again, and again, on a lossy link (each wait doubled) comes late,
    // made on the right clock; past the session's timeout the link is gone.
    // Attach sets it from the endpoint's timeout.
    std::uint64_t reliableLagUs{5'000'000};
    // A vehicle moved by a V that sits in someone else's.
    std::uint64_t seatGraceUs{1'500'000};
    // An NPC still in the host's states this long after it went.
    std::uint64_t goneGraceUs{3'000'000};
    // An owner's word to us (a hit, a cue, a shot, its animations) on an NPC
    // that left our view this long ago (authority.not-shared).
    std::uint64_t notSharedGraceUs{1'000'000};
  };
  struct Options {
    // What we send is lost or doubled on purpose (--drop, --dup, the chaos
    // persona): the other side's resyncs and repeats are our doing.
    bool faulty{};
    Limits limits{};
  };

  Referee(bool host, Options options);
  explicit Referee(bool host) : Referee(host, Options{}) {}

  // Watches this endpoint's wire from now on (the endpoint must outlive
  // the referee's use; call Tick() now and then for what time alone finds).
  void Attach(Endpoint &endpoint);
  void Tick();

  // The same, fed by hand. `nowUs`: a steady clock; `hostUs`: the host
  // clock at the same moment (0: unknown). `ours`: our own digest at this
  // point of the stream (a guest receiving a Digest).
  void Received(proto::PlayerId from, const proto::Message &message, std::uint64_t nowUs,
                std::uint64_t hostUs = 0, const proto::Digest *ours = nullptr);
  void Sent(proto::PlayerId to, const proto::Message &message, std::uint64_t nowUs);
  void Tick(std::uint64_t nowUs);
  // The session is over: nothing more is owed, time finds nothing more.
  void End() { m_ended = true; }

  // A link of the session was cut, or passes words again: told by what cut it
  // (a party), it needs no steady speech before to be known for a cut.
  void NoteCut(bool cut, std::uint64_t nowUs);

  // Called with every finding as it is made (also those Take() no longer
  // keeps), on the thread that fed the referee.
  void OnFinding(std::function<void(const Finding &)> callback) {
    m_onFinding = std::move(callback);
  }
  // The wire journal (sim.md, "The wire journal"): each message of the
  // ownership domains the tap sees either way (the session's players, NPC
  // spawns, owners, hand-overs, sets, gones, reactions, epochs, regions,
  // resyncs; shared vehicles' spawns, owners, hand-overs, claims, sets and
  // gones), in a line with what this referee believes after it (who runs
  // the NPC or the vehicle, whether it still shares the NPC with us).
  // Unset: nothing formatted.
  void OnJournal(std::function<void(const std::string &)> callback) {
    m_onJournal = std::move(callback);
  }
  // The line the journal gives a message, "" for one of another domain.
  // `sent`: ours to `peer`; else `peer`'s to us.
  std::string JournalLine(bool sent, proto::PlayerId peer, const proto::Message &message) const;
  // Findings since the last call, in order.
  std::vector<Finding> Take();
  std::uint32_t Violations() const { return m_violations; }
  std::uint32_t Hints() const { return m_hints; }
  // How often each rule was broken (violations and hints).
  const std::map<std::string, std::uint32_t> &Counts() const { return m_counts; }
  // Messages seen, by Message alternative.
  const std::vector<std::uint64_t> &ReceivedCounts() const { return m_received; }
  const std::vector<std::uint64_t> &SentCounts() const { return m_sent; }

  bool IsHost() const { return m_host; }
  proto::PlayerId Self() const { return m_self; }

private:
  struct Npc {
    std::uint64_t record{}, appearance{};
    bool live{};
    bool dead{}; // it died, or its body was disposed of
    std::uint8_t goneReason{};
    std::uint64_t goneUs{};
    bool lateFlagged{};
    // Its spawn was heard or said (record and look known): an NPC first
    // heard of by its NpcGone (out of view before our game ever saw it)
    // has no record to compare.
    bool announced{};
    proto::Vec3 position; // where it was announced (last said)
  };
  struct Held {
    proto::PlayerId player{};
    proto::NpcHoldKind how{};
    std::uint64_t sinceUs{};
    bool flagged{};
  };
  struct Since {
    std::uint64_t sinceUs{};
    bool flagged{};
  };
  struct LifeOf {
    proto::Life life{};
    std::uint64_t sinceUs{};
    bool flagged{};
  };
  struct Rate {
    std::deque<std::uint64_t> times;
    std::uint64_t flaggedUs{};
  };
  using TypeAndPlayer = std::pair<std::size_t, proto::PlayerId>;

  void Add(std::string rule, std::string text, bool hint = false);
  void Hint(std::string rule, std::string text) { Add(std::move(rule), std::move(text), true); }
  void Forget(proto::PlayerId player);
  void CheckValues(const proto::Message &message, std::uint64_t hostUs);
  void CheckRate(proto::PlayerId from, const proto::Message &message, std::size_t bytes);
  void CheckSequence(proto::PlayerId from, const proto::Message &message);
  void CheckNpcStriker(proto::PlayerId striker, std::uint16_t by, proto::NpcId attacker,
                       std::uint64_t source, proto::NpcId npc);
  void CheckOneShot(proto::PlayerId from, const proto::Message &message,
                    const std::vector<std::byte> &bytes);
  // scene-replay.md §14: a listen-in scene, line or body of `owner`.
  void CheckListen(proto::PlayerId owner, const proto::Message &message, const char *name);
  void FromGuest(proto::PlayerId from, const proto::Message &message);
  void FromHost(const proto::Message &message, const proto::Digest *ours);
  // Both directions: the session's record as said on the wire.
  void Note(const proto::Message &message, bool sent);
  void NeedNpc(proto::NpcId npc, const char *what);
  // An owner's word on an NPC that left our view (authority.not-shared).
  void NeedShown(proto::NpcId npc, const char *what);
  void NeedPlayer(proto::PlayerId player, const char *what);
  void ForgetGone(proto::PlayerId player);
  // A player's lasting word (its car, its activity) while it is in the session.
  void NeedPresent(proto::PlayerId player, const char *what);
  // A word an NPC says alive (a boss's state, its scripted kill).
  void NeedAlive(proto::NpcId npc, const char *what);
  // Who runs an NPC: its announcer, until the host says otherwise. The same
  // for a shared vehicle (traffic.md, "Who owns an area").
  proto::PlayerId OwnerOf(proto::NpcId npc) const;
  proto::PlayerId CarOwnerOf(proto::TrafficId car) const;
  void Moved(proto::PlayerId subject);
  // Alive in the session now. A host alone tells nobody its NPCs' ends: its
  // own endpoint, watched, knows them.
  bool Shared(proto::NpcId npc) const;

  bool m_host{};
  Options m_options;
  Endpoint *m_endpoint{};
  std::uint64_t m_nowUs{};
  proto::PlayerId m_self{proto::kNoPlayer}, m_hostPlayer{proto::kNoPlayer};
  bool m_welcomed{}, m_ended{}, m_left{};

  std::vector<Finding> m_new;
  std::function<void(const Finding &)> m_onFinding;
  std::function<void(const std::string &)> m_onJournal;
  std::uint32_t m_violations{}, m_hints{};
  std::map<std::string, std::uint32_t> m_counts;
  std::vector<std::uint64_t> m_received, m_sent;

  // The record.
  std::set<proto::PlayerId> m_players, m_everPlayers;
  std::set<proto::PlayerId> m_away; // the host's PlayerAway: its place kept
  // A name on the State channel that no roster has brought yet (it rides
  // another channel than the roster: NeedPlayer), what named it and when.
  std::map<proto::PlayerId, std::pair<std::string, std::uint64_t>> m_unknownEarly;
  // ...and an NPC no spawn has brought yet (NeedNpc): what named it, when,
  // and from whom (the game whose spawn would bring it, or the host's relay).
  struct NpcEarly {
    std::string what;
    std::uint64_t us{};
    proto::PlayerId from{proto::kNoPlayer};
  };
  std::map<proto::NpcId, NpcEarly> m_unknownNpcEarly;
  proto::PlayerId m_from{proto::kNoPlayer}; // the sender of the message being read
  // ...and an unreliable word on one gone "away" (NeedShown): what to tell, since when.
  std::map<proto::NpcId, std::pair<std::string, std::uint64_t>> m_notShownEarly;
  bool m_lossy{};               // the message at hand travels on the State channel
  std::uint64_t m_hostNowUs{};  // the host clock as it came (0: unknown)
  std::uint64_t m_welcomedUs{}; // a guest's: when the host welcomed us
  std::map<proto::NpcId, Npc> m_npcs;
  std::map<proto::NpcId, proto::PlayerId> m_owners;        // NpcOwner said so
  std::set<proto::NpcId> m_given;                          // handed to us, not yet run
  std::map<proto::TrafficId, proto::PlayerId> m_carOwners; // TrafficOwnership said so
  std::set<proto::TrafficId> m_carsKnown; // announced, moved or given in this session
  // Handed to us, not yet run: by whom, and whether inherited (a refusal
  // gives it back to its giver, traffic.md; an inherited one goes).
  struct CarGift {
    proto::PlayerId from{};
    bool inherited{};
  };
  std::map<proto::TrafficId, CarGift> m_carsGiven;
  // A shared vehicle's last owner before a hand-over, and when it moved.
  // (Each game that ran it, and when it stopped: a vehicle can change hands
  // twice within a link's delay, each old owner's word crossing a move.)
  std::map<proto::TrafficId, std::map<proto::PlayerId, std::uint64_t>> m_carWas;
  // Whether `player` stopped running `car` less than `withinUs` ago.
  bool CarRanBy(proto::TrafficId car, proto::PlayerId player, std::uint64_t withinUs) const;
  // How long the message at hand may lag a move its sender had not heard of.
  std::uint64_t CrossingUs() const;
  // ...and an NPC's: its old owner's word may cross the host's move of it
  // (an heir named as its world was rebuilt: it says its NPCs went).
  // (Each game that ran it, as a vehicle's: it can change hands twice within
  // a link's delay too.)
  std::map<proto::NpcId, std::map<proto::PlayerId, std::uint64_t>> m_npcWas;
  // Whether `player` stopped running `npc` less than `withinUs` ago.
  bool NpcRanBy(proto::NpcId npc, proto::PlayerId player, std::uint64_t withinUs) const;
  // A guest's: the NPCs it gave away, and to whom, until the host names the
  // new owner (a request again means our state was lost: it is asked again).
  std::map<proto::NpcId, proto::PlayerId> m_gaveAway;
  // ...and when: a request the host passed on before our gift reached it
  // may come after its word placing the NPC (a few seconds' grace).
  std::map<proto::NpcId, std::uint64_t> m_gaveAwayUs;
  std::map<proto::TrafficId, proto::PlayerId> m_carsGaveAway; // ...and its vehicles
  // The host's: who last gave a vehicle to whom, and when (a resend of that
  // state is the same word, not another's).
  struct CarGiven {
    proto::PlayerId from{}, to{};
    std::uint64_t atUs{};
  };
  std::map<proto::TrafficId, CarGiven> m_carGivenBy;
  std::map<proto::NpcId, Held> m_holds;
  std::map<proto::NpcId, std::uint64_t> m_heldUntilUs; // a hold of another's that our word ended
  std::map<proto::PlayerId, LifeOf> m_lives;
  std::map<proto::PlayerId, Since> m_time;
  std::map<proto::PlayerId, std::pair<proto::Seat, std::uint64_t>> m_seats;
  // Since when a player streams a vehicle while seated in another's (Moved).
  std::map<proto::PlayerId, std::uint64_t> m_seatMovesUs;
  // Since when a player acts on the State channel while down or out (FromGuest).
  std::map<proto::PlayerId, std::uint64_t> m_actingDownUs;
  std::map<std::pair<proto::PlayerId, proto::PlayerId>, Since> m_revives; // reviver, target
  std::map<proto::PlayerId, std::uint64_t> m_wasDownUs;                   // last seen down at
  std::map<proto::PlayerId, std::uint64_t> m_leftUs;                      // left the roster at
  // A game back under a player id we knew (its join epoch), when: its old
  // game's holds are freed (Endpoint::FreeHoldsOf).
  std::map<proto::PlayerId, std::uint64_t> m_returnedUs;
  std::optional<Since> m_ringing;
  // One-shots.
  std::set<std::pair<std::uint64_t, std::uint32_t>> m_rewards;
  std::set<std::uint32_t> m_gameOvers;
  std::set<std::tuple<proto::PlayerId, std::uint64_t, std::uint32_t>> m_sharedItems;
  std::set<std::pair<proto::PlayerId, std::uint32_t>> m_dropTokens;
  // Guest: the ledger's deaths as the host said them (entity: its order).
  std::map<std::uint64_t, std::pair<std::uint32_t, std::uint8_t>> m_deaths; // order, flags
  // ...and the host's last save load said (WorldRewound): its count and the
  // ledger's last order at it (none: no load heard).
  std::optional<proto::WorldRewound> m_rewound;
  std::set<std::pair<proto::NpcId, std::uint64_t>> m_shotsAt;
  // The device hacks heard (devices.md): who holds each device, until when.
  std::map<std::pair<std::uint64_t, std::uint64_t>, std::pair<proto::PlayerId, std::uint64_t>>
      m_deviceHacks;
  // Each owner's listen-in scene as last heard (scene-replay.md §14), and
  // when one ended.
  std::map<proto::PlayerId, proto::ListenScene> m_listen;
  std::map<proto::PlayerId, std::uint64_t> m_listenEndedUs;
  // When each NPC was last of an owner's cast, and bodies of NPCs not of it
  // yet (their cast may still be on its way: another channel).
  std::map<std::pair<proto::PlayerId, proto::NpcId>, std::uint64_t> m_listenCastUs, m_listenEarly;
  // When each connection last said anything: a game silent since a body
  // came may have vanished with its cast unsent (a reliable word is never
  // resent once its game is gone).
  std::map<proto::PlayerId, std::uint64_t> m_heardUs;
  // The last time a game that spoke steadily was not heard for over a second,
  // its link cut: how long, until when. A word said meanwhile is later by as much (LagUs).
  struct Cut {
    std::uint64_t lastedUs{}, overUs{};
  };
  std::map<proto::PlayerId, Cut> m_cuts;
  std::optional<Cut> m_toldCut;                  // NoteCut's, once it is over
  std::optional<std::uint64_t> m_toldCutSinceUs; // the one that goes on now
  // Its states without such a gap: how many, since when.
  struct Steady {
    std::uint32_t states{};
    std::uint64_t sinceUs{};
  };
  std::map<proto::PlayerId, Steady> m_steady;
  bool SpokeSteadily(proto::PlayerId from) const;
  std::map<proto::PlayerId, std::uint64_t> m_silentUs;        // PlayerSilent, not heard again yet
  std::uint64_t CutUs(std::uint64_t agoUs = 3'000'000) const; // of a cut over for less than agoUs
  std::uint64_t LagUs() const;
  std::map<TypeAndPlayer, std::pair<std::vector<std::byte>, std::uint64_t>> m_lastOneShot;
  // World items: who took each stack.
  std::map<proto::WorldItemId, std::vector<proto::PlayerId>> m_items;
  // What each thing holds still, as the host's list and its grants say.
  std::map<proto::LootKey, std::map<std::pair<std::uint64_t, std::uint32_t>, std::uint32_t>> m_loot;
  std::map<std::tuple<proto::LootKey, std::uint64_t, std::uint32_t>, std::uint32_t> m_lootClaimed;
  // Sequences and rates, by message type and player.
  std::map<TypeAndPlayer, std::uint32_t> m_seqs;
  // Each one's car: its last state, and when it first came.
  std::map<proto::PlayerId, std::pair<proto::VehicleState, std::uint64_t>> m_carSaid;
  std::map<TypeAndPlayer, Rate> m_rates;
  std::map<proto::PlayerId, Rate> m_events;
  std::deque<std::pair<std::uint64_t, std::size_t>> m_bytes;
  std::size_t m_bytesInWindow{};
  std::uint64_t m_bytesFlaggedUs{};
  // Requests of ours awaiting the host's answer (guest).
  std::map<std::pair<proto::NpcId, proto::NpcActionKind>, std::uint32_t> m_asked;
  std::set<std::pair<proto::NpcId, proto::NpcActionKind>> m_askedOnDead;
  std::set<std::pair<proto::WorldItemId, std::uint8_t>> m_claimed;
  std::set<std::pair<proto::NpcId, std::uint64_t>> m_uploads;
  // Breach Protocol: our breaches awaiting the host's answer (network, NPC),
  // and who breached each network as the host said.
  std::map<std::tuple<std::uint64_t, std::uint64_t, proto::NpcId>, std::uint32_t> m_breachesAsked;
  std::map<std::pair<std::uint64_t, std::uint64_t>, proto::PlayerId> m_breached;
  // Turrets: those we claimed (guest); the host's refusals in a row of each
  // guest's claim on one (host).
  std::set<std::uint64_t> m_turretsClaimed;
  struct TurretRefusals {
    std::uint64_t firstUs{}, lastUs{};
    std::uint32_t count{};
    bool reported{};
  };
  std::map<std::pair<proto::PlayerId, std::uint64_t>, TurretRefusals> m_turretRefusals;
  // Turrets in our hands (guest): since when, our last word on each.
  struct TurretHeld {
    std::uint64_t firstUs{}, lastUs{};
  };
  std::map<std::uint64_t, TurretHeld> m_turretsHeld;
  // The host's card, the open-world activities it said done (guest).
  std::optional<proto::HostCard> m_hostCard;
  std::set<std::uint32_t> m_openWorld;
  std::deque<std::uint64_t> m_pings;
  std::uint32_t m_offers{}; // the Regroup offers we made
  // Epochs.
  std::map<proto::PlayerId, std::uint32_t> m_epochs;
  std::uint32_t m_ourEpoch{1}, m_hostEpoch{};
  std::map<proto::PlayerId, Since> m_epochOwed; // host: guests that owe an acknowledgement
  // Digests.
  std::array<Since, 4> m_differs{};
  std::uint64_t m_lastDigestUs{};
  bool m_digestSilent{};
  std::map<std::pair<proto::PlayerId, std::uint8_t>, std::deque<std::uint64_t>> m_resyncs;
  // Hits we dealt and health drops heard, per NPC (guest; a hint).
  std::map<proto::NpcId, std::pair<std::uint32_t, std::uint32_t>> m_hitsAndDrops;
  std::map<proto::NpcId, float> m_health;
  std::uint64_t m_othersFoughtUs{};
  // Throws: each thrower's objects that ended, how and when (an end after
  // an explosion or a pickup is a second end; kept a minute).
  // Who answered an ask how a body lies (CorpseSeen), by its NPC.
  void CheckSeen(proto::PlayerId from, const proto::CorpseSeen &seen);
  std::map<proto::NpcId, std::set<proto::PlayerId>> m_restAsked;
  void CheckThrow(proto::PlayerId from, const proto::Message &message);
  std::map<std::pair<proto::PlayerId, std::uint32_t>, std::pair<proto::ThrowEndKind, std::uint64_t>>
      m_throwEnds;
  std::set<std::pair<proto::PlayerId, std::uint32_t>> m_thrown; // throws said, by thrower
  // A player's kept word numbered by its game (Presence, Heat, Link...): the
  // last revision of each, by message type and subject (a player, a vehicle).
  void CheckRevision(proto::PlayerId from, const proto::Message &message);
  std::map<TypeAndPlayer, std::pair<std::uint32_t, std::vector<std::byte>>> m_revisions;
  // Host: each NPC's last attack on a player (a hit, a shot at it) and its
  // traces and hacks on a V (what a Defended, a HackTraced, a HackDone
  // answers); the trade commits sent to each player (what its Applied
  // answers).
  std::map<std::pair<proto::NpcId, proto::PlayerId>, std::uint64_t> m_attacks, m_traces, m_hacks;
  std::set<std::pair<proto::PlayerId, proto::TradeId>> m_commits;
  // Guest: the trades we are in (asked, or asked into), our time skip
  // requests, whether the other game's Install came.
  std::set<proto::TradeId> m_trades;
  std::set<std::uint32_t> m_skipsAsked;
  bool m_installHeard{};
  // Each player's link consent (comms.md) and when it last changed: a tag
  // goes only to the players linked with its sender.
  std::map<proto::PlayerId, std::pair<proto::Link, std::uint64_t>> m_links;
  // Guest: whose optics our own Activity last said we look through (none:
  // kNoPlayer), and when it changed: the host passes us that player's view
  // alone (OpticsView, remote-views.md).
  proto::PlayerId m_looksAt{};
  std::uint64_t m_looksAtUs{};
  // Placed NPCs by their entity: one entity is one living NPC at a time.
  std::map<std::uint64_t, proto::NpcId> m_placed;
  // Two living NPCs of one placed entity, of two owners: legal while the
  // owners are apart (each world its own: regions.md, section 7, a late
  // joiner), merged within kTwinMergeUs of their link (section 3, Twins).
  struct Twin {
    proto::NpcId a{}, b{};
    std::uint64_t linkedUs{};
  };
  std::map<std::uint64_t, Twin> m_twins;
  // Two living NPCs named as members of one community entry
  // (regions::OfEntry) and announced at one post: one person twice, whoever
  // runs each. Since when they could be seen together (0: their owners
  // apart).
  std::map<std::pair<proto::NpcId, proto::NpcId>, std::uint64_t> m_samePost;
  // The links, as the host's last Regions says them, and when each player
  // last came into the host's links.
  regions::Links m_regionLinks;
  std::map<proto::PlayerId, std::uint64_t> m_linkedWithHostUs;
  // A guest apart from the host (a turret's speaker may be: v56), or linked
  // with it less than kLinkGraceUs, and twice a reliable message's lag, ago
  // (its word as apart still on its way).
  static constexpr std::uint64_t kLinkGraceUs = 2'000'000;
  bool ApartFromHost(proto::PlayerId player) const;
};

// "PlayerState", "NpcStrike"... for a Message index.
const char *MessageName(std::size_t index);

// A message of the wire journal's domains in one line (Referee::OnJournal),
// "" for one of another domain; each NPC and vehicle it names followed by
// what the callbacks say of it (none: its id).
std::string Describe(const proto::Message &message,
                     const std::function<std::string(proto::NpcId)> &npcBelief = {},
                     const std::function<std::string(proto::TrafficId)> &carBelief = {});

// Who may send a message (by Message index): only the host, only a guest,
// or either, checked by its own rules (the sender's name, the NPC's owner).
// Every message has one: referee.cpp does not compile without it.
enum class Speaker : std::uint8_t { Host, Guest, Either };
Speaker SpeakerOf(std::size_t index);
} // namespace tandem::sim
