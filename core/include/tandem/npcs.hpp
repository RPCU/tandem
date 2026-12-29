#pragma once

// NPCs' rules (docs/architecture/npcs.md, regions.md): what our game does with
// the NPCs it runs and the proxies it shows, as the scripts
// (scripts/tandem/Npcs.reds) used to decide it. Our crowd under a cover,
// which of our NPCs are announced or held back, what of them is said again,
// when a hand-over is refused and what goes with it, a proxy's spawn, seat
// and consistency checks. The scripts read the game into these values and
// act on the answers, through `TandemNpcRules` (plugin/src/npc_natives.cpp,
// NpcNatives.reds). Times are the script's seconds (Float), distances
// metres; floats are `float`, as the script's.

#include "tandem/twins.hpp"

#include <cstdint>
#include <span>
#include <string_view>
#include <vector>

namespace tandem::npcs {
// ---- Our crowd where a higher-ranked player's region covers ours (§6) ----

// How deep a cover's V must be to quiet our crowd (regions::kQuietIn), and
// how far it must go to bring it back (regions::kRadius).
float QuietRange(bool quiet);

// A player that outranks us and has said nothing of where it is is taken to
// be with us after this; a cover holds this long before our crowd goes (at
// a join the others' places are not all known yet: a guest 1 km away was
// covered for 0.14 s, regions-apart).
inline constexpr float kUnplacedWait = 3.0f;
inline constexpr float kCoveredWait = 1.0f;

enum class Crowd : std::uint8_t {
  Keep = 0,
  Off = 1, // covered a second: our crowd, traffic and parked cars go
  On = 2,  // no longer covered: back as the single-player game's
};

struct Quiet {
  float unplacedSince{}; // 0: nobody unplaced
  float coveredSince{};  // 0: not covered (or quiet already)
  bool assumeTogether{}; // the unplaced player is taken to be with us
  bool wait{};           // unplaced, not assumed yet: nothing more this pass
  Crowd crowd{Crowd::Keep};
};
// Each pass: whether one that outranks us is unplaced, whether a cover is
// within QuietRange of our V, whether our crowd is off now, and the times
// the last pass kept.
Quiet QuietStep(bool unplaced, bool covered, bool quiet, float unplacedSince, float coveredSince,
                float now);

// The "density" overlap: the share of our crowd regions::CrowdShare gives,
// against the one set now. Changed in steps of kDensityStep (no change on
// every step of a walk); from kDensityFull up, the game's own density again.
inline constexpr float kDensityStep = 0.05f;
inline constexpr float kDensityFull = 0.95f;
enum class Density : std::uint8_t { Keep = 0, Set = 1, Reset = 2 };
Density DensityStep(float share, float current);

// ---- Sharing the NPCs we run (Share) ----

// A game shows each NPC another game runs by a body in one of the plugin's
// puppet slots (Runtime::kMaxPuppets), the other Vs' puppets among them.
// An owner shares at most what a receiver can hold (kMaxShared, Shares):
// sharing up to 160 at the Kabuki market (124 to 130 NPCs within 100 m,
// riders and the unlisted near ones with them) took every slot of a guest,
// whose last proxies stood without our controller ("no room", proof-seated
// 2026-12-06).
inline constexpr std::int32_t kPuppetSlots = 128;
inline constexpr std::int32_t kOtherVs = 3; // kMaxPlayers - 1 (npcs_test)
inline constexpr std::int32_t kMaxShared = kPuppetSlots - kOtherVs;
// What one round's states carry at most (the nearest first; protocol.hpp
// kMaxNpcsShared: a busy street had 78 within the 100 m share).
inline constexpr std::int32_t kMaxListed = 160;
// Within this of a V an NPC's place goes 30 times a second, not 10.
inline constexpr float kNearRange = 35.0f;
inline constexpr float kNearInterval = 0.03f;

// The session's dead are looked for around us (Ledger.reds): our world is
// the shared one here (`hides`), in a session, the ledger on, and a death
// lies near.
bool LedgerOn(bool hides, std::uint32_t you, bool on, std::int32_t deathsNear);
// Our own copy of a placed NPC the session says died may be buried: not one
// lying here, nor one of ours in a fight (`known`: we run it).
bool MayBury(bool dead, bool unconscious, bool defeated, bool known, bool inCombat);

// An NPC we do not run yet is looked at: room in this round, not on the
// NCART, alive, not a remote player's puppet, a proxy, a body of the
// ledger's or one we hold back, and within the share (regions::kShare).
bool Candidate(std::int32_t count, bool riding, bool dead, bool puppet, bool proxy, bool body,
               bool hidden, float distance);
// An NPC that came into our world and the targeting system does not list
// (Npcs.reds RefreshUnlisted) is looked at by the rounds: one we run while
// within our region (regions::kRadius); otherwise a Candidate (`candidate`)
// within kUnlistedReach of our V or of the nearest other V (`nearestOther`,
// negative: none), and past that, within the region of either, while fewer
// than kUnlistedFar such far ones are taken this refresh (`farTaken`).
// Crowd as any other: two passers-by of a community entry 18 m from the
// Vs, never listed on either game, were each game's own and unshared, on
// its own screen only for the whole run (pair-crowd-same, 2026-12-23; crowd
// had been left out for the puppet slots, which the budget now keeps:
// Shares). A scene's actor (Misty at her counter, held by her
// dialogue: never listed) talks within a few metres; the street's crowd,
// held-back copies and bodies the list also lacked (105 on a guest, 80 on
// its host) took every puppet slot when all within 60 m were taken
// (pair-glass, 2026-12-06). A MaxTac trooper the host spawned 4 m from the
// partner's V, 31 m from its own, was never listed: never shared, its blows
// reached the partner from no proxy (pair-arms, 2026-12-06). A body spawned
// 2 m from one the list had, 15.9 m from our V, was never listed nor
// looked at (pair-device-distract, 2026-12-21; an NPC 34 m off was listed:
// the list's range is not the limit).
enum class UnlistedAs : std::uint8_t { No = 0, Near = 1, Far = 2 };
inline constexpr float kUnlistedReach = 12.0f;
inline constexpr std::int32_t kUnlistedFar = 8;
UnlistedAs Unlisted(bool ours, bool candidate, float distance, float nearestOther,
                    std::int32_t farTaken);

// The budget: which of the NPCs a round looks at are shared, so that a
// receiver holds every proxy of ours (kMaxShared). Each NPC's kind
// (ShareKind): not counted (neither ours nor a candidate, or ours dead or
// knocked out: its proxy holds no slot), a candidate, one we share, or one
// we share or a candidate that is shared whatever the budget (a quest NPC,
// a police unit, one in a fight, a proxy taken over: Npcs.reds
// KeepsShared). The kept ones
// first, then the nearest to any V: `distances` from ours, `others` (if
// given) from the nearest other V (negative: none), the nearer counts. A
// car's riders 70 m from our V and 10 m from the partner's ranked with
// what is 70 m from ours, behind the street around our V
// (pair-partner-riders, 2026-12-06). One we share counts kStickMetres
// nearer than it is (a step's difference swaps nothing). Per NPC: Stays (as it is: one
// we share kept, or not counted), Admit (a candidate looked at), Waits (a
// candidate past the budget), Cut (one we share past it: it leaves the
// shared world, a candidate again). The kept and those not counted are
// never cut.
enum class ShareKind : std::uint8_t { Other = 0, Candidate = 1, Shared = 2, Kept = 3, Urgent = 4 };
ShareKind KindOf(bool candidate, bool ours, bool dead, bool keeps);
inline constexpr float kStickMetres = 10.0f;
enum class Budgeted : std::uint8_t { Stays = 0, Admit = 1, Waits = 2, Cut = 3 };
std::vector<Budgeted> Shares(std::span<const float> distances, std::span<const ShareKind> kinds,
                             std::int32_t budget, std::span<const float> others = {});

enum class Admit : std::uint8_t {
  Wait = 0,       // a player that may cover it is unplaced: not this round
  Rider = 1,      // covered, in a vehicle we hold back: it follows its vehicle
  Hold = 2,       // covered and doing nothing a player would miss: held back
  HoldBuried = 3, // our copy of a vendor the session says died
  HoldTwin = 4,   // a placed NPC another game runs (its proxy is here)
  Announce = 5,   // ours: added to the shared world
};
// A candidate: covered (a higher-ranked player's region), whether one may
// be is unknown (`unplaced`, until assumeTogether), it rides a vehicle we do
// not share, it is engaged (TandemRegionRules.Engaged), a buried vendor,
// whether our world is the shared one (`hides`) where it is a twin, whether
// our V sees it (`seen`) and whether it is placed in the world (`placed`: a
// static or community entry's, which the covering game has too). A person
// one V sees exists for both: a covered one our V sees that is not placed
// is announced, not held back (held back, it walked on unannounced on our
// screen only until out of sight, 20 s at most: the woman of the first
// trailer's split shot, 2026-12-23). A placed one is held for its twin.
Admit AdmitNew(bool unplaced, bool assumeTogether, bool covered, bool ridesUnshared, bool engaged,
               bool vendorBuried, bool hides, bool twin, bool seen, bool placed);

// A candidate placed in the world where our world is the shared one, by who
// stands in for it here (twins::Stands). Its place is never left empty: it is
// held back once its stand-in's body is here (HoldTwin), waits where it
// stands while that body is on its way (Wait), and where nobody stands in
// for it, it is ours to share where no higher-ranked player's region covers
// it. Where one does, that player's world decides (`theirWorld`): its game
// has its people loaded there and this one is not among them (a camp it
// cleared, a place its quest emptied), so ours is held back, after
// kStandInWait (`alone`: how long nobody has stood in for it): that player
// may have just travelled there, its people still coming. Only past
// kTheirPeople from its V may its game not have them loaded (it streams them
// within some 85 to 95 m, and a region covers 100: a guest 95 m from the
// host had nobody at such a post, the block, sim.md, 2026-12-24): ours is
// shared there after that wait.
inline constexpr float kStandInWait = 1.5f;
inline constexpr float kTheirPeople = 80.f;
Admit AdmitPlaced(twins::Stands stands, bool unplaced, bool assumeTogether, bool covered,
                  bool theirWorld, bool ridesUnshared, bool engaged, bool vendorBuried,
                  float alone);
// Whether another player's world decides who stands there: a region over it,
// and its V within kTheirPeople (`close`), or one of the story's or a quest's
// people (`story`: ours may have it where the other's story moved it on; a
// guest's own is never shown to the others there).
bool TheirWorld(bool covered, bool close, bool story);
// One waiting to be held back for `waited` s goes now: a second after our
// game first saw it (SuppressSoon), and out of our V's sight, or into its
// stand-in standing beside it (`beside`); in sight with none beside it,
// after kHoldInSight.
inline constexpr float kHoldFresh = 1.0f;
inline constexpr float kHoldInSight = 20.0f;
bool HoldsNow(float waited, bool seen, bool beside);
// The stand-in for one of ours that stands in its place is asked for once
// ours may go (kHoldFresh after our game first saw it, `ours` s ago; below 0:
// none stands there): asked for at once, the two stood there together until
// then, before our V where it had just travelled (the block, 2026-12-24).
bool StandInWaits(float ours);
// The stand-in's body counts as here once it has been attached for kLoads
// (`since`: seconds; below 0: not attached): it fades in over that (Npcs.reds
// Ready). Ours then goes at once where it stands beside it, no fade.
inline constexpr float kLoads = 0.6f;
bool StandInHere(float since);
// One of ours held back comes back: its stand-in's body has not been here
// for `empty` s (it went, it never came); not where another player's world
// has nobody there (TheirWorld).
inline constexpr float kEmptyWait = 1.0f;
bool Released(twins::Stands stands, float empty, bool theirWorld);
// One handed to us whose body is not here yet (its spawn waits, StandInWaits,
// or loads) is taken once it is, for kTakeWait at most: refused at once, it
// was gone for everyone. (Under the checks' 2 s: they take its proxy away,
// ours by the record.)
inline constexpr float kTakeWait = 1.5f;
bool TakeWaits(bool body, bool coming, float waited);

// Seated in a vehicle (traffic.md, "Occupants"), an NPC of ours is shared
// together with that vehicle: its seat (NpcSeat) names a vehicle the others
// have. One whose vehicle is not shared waits this long (the car announced
// a round after its driver got in) before it leaves the shared world.
inline constexpr float kRideWait = 2.0f;
enum class Ride : std::uint8_t {
  Free = 0,     // on foot, or its vehicle shared (its seat sent): as any other
  Rider = 1,    // in a vehicle we hold back (taken out with whoever sits in
                // it): never shared; one shared leaves at once
  Wait = 2,     // in a vehicle not shared: a new one is not announced, one
                // shared keeps its place up to kRideWait
  Withdraw = 3, // shared, its vehicle still not after kRideWait: it leaves the
                // shared world, a candidate again (Wait until its vehicle is)
};
// `mounted` in a vehicle; `shared`: that vehicle is shared, carries our V,
// or holds the seat it was sent in; `held`: we hold that vehicle back
// (Traffic.reds); `keep`: one that stays shared whatever it rides (a quest
// NPC, a police unit, one in a fight, down, a proxy taken over): its copies
// stand, the `workspot unread` fallback; `known`: we share it, its vehicle
// unshared for `waited` s.
Ride RideOf(bool mounted, bool shared, bool held, bool keep, bool known, float waited);

// One we run this round (`ours`): 1 it is seen (kept past what one message
// carries), 2 it is in this round's states (room left).
inline constexpr std::int32_t kListedSeen = 1, kListedShared = 2;
std::int32_t Listed(bool ours, std::int32_t count, bool riding, bool dead);

// One we run whose entity is another NPC now: the engine gave its entity id
// to another body (a crowd NPC 510 m off, after our V's teleport, came back
// under the id of one we announced there, in another record and look; its
// receiver never showed it: pair-crowd-crossings 2026-12-06). Its record
// changed (`sameRecord` false), or it moved more than kRebornJump since the
// last round (`jumped`; below 0: no place yet) while nothing fixes who it is
// (`fixed`: a placed id, a pin, a body we spawned): gone from the shared
// world, a candidate again.
inline constexpr float kRebornJump = 200.0f; // a car at 300 km/h covers 8 m a round
bool Reborn(bool sameRecord, float jumped, bool fixed);

// The share round's work that runs less often than every round goes to
// each NPC on its own turn: one round in every `period` (TurnDue), counted
// in share rounds, so a round that comes late or a frame that skips one
// leaves nobody out. Done for every NPC on the same round, it made a spike:
// 35 to 109 ms in 28 of the host's 32 slow ticks with 125 NPCs shared
// (pair-crowd-crossings, 2026-12-23). The turn comes from a mix of the id,
// so consecutive ids and ids of one stride (multiples of 5, of 18) spread
// as evenly as any (npcs_test: the busiest round at most about 1.5 times
// the mean). The periods keep each NPC's rate: the rounds run at 10 Hz at
// most, every 0.1 to 0.13 s. In a session that work runs in each NPC's
// slice (npcs.md, "The round in slices"), its turn counted in the slices'
// passes of kSlicePassS (`sliced`): the same rates per NPC.
inline constexpr std::uint32_t kScaleRounds = 5;     // enemy scaling (was every NPC at 2 Hz)
inline constexpr std::uint32_t kSampleRounds = 3;    // the animation sample (every 0.25 s or more)
inline constexpr std::uint32_t kFullReadRounds = 18; // the animation's full read (every 2 s)
inline constexpr std::uint32_t kScalePasses = 2;     // scaling in the slices (0.5 s)
inline constexpr std::uint32_t kSamplePasses = 1;    // the sample in the slices (0.25 s)
inline constexpr std::uint32_t kFullReadPasses = 8;  // the full read in the slices (2 s)
// Which of a period's rounds is this NPC's turn (0 .. period - 1).
std::uint32_t TurnPhase(std::uint32_t npc, std::uint32_t period);
bool TurnDue(std::uint32_t npc, std::uint32_t round, std::uint32_t period);
// Scaled this round or slice (on: scaling in a session; `turn`: the round,
// or the pass when `sliced`): on its turn, and at once
// for one not scaled yet (scaledAt 0: new to us, a new body), one that has
// just detected a V or gone into combat with one (`detected`, its players'
// mask, non-zero where `detectedBefore` was zero), or one hit since it was
// last scaled (hitAt: a guest's hit, ownHitAt: our V's; 0 none): an event
// never waits for the turn.
bool ScaleDue(bool on, std::uint32_t npc, std::uint32_t turn, float scaledAt, float hitAt,
              float ownHitAt, std::int32_t detected, std::int32_t detectedBefore, bool sliced);
// The animation sample this round or slice (`turn`, `sliced` as ScaleDue):
// 0 none, 1 the sample, 2 the full read.
// Its first sample, and one settling after an event, are not kept waiting.
enum class SampleKind : std::int32_t { None = 0, Sample = 1, Full = 2 };
SampleKind SampleDue(std::uint32_t npc, std::uint32_t turn, bool first, bool settling, bool sliced);

// For each key its index in `table` (the first of equal entries), -1 none:
// the share round's lookups in one pass a list (Npcs.reds LookUp: the NPCs
// we run, the puppets, the proxies, the held back, by entity hash), where a
// walk of the list per NPC made 150 x 125 steps a round.
std::vector<std::int32_t> IndexIn(std::span<const std::uint64_t> keys,
                                  std::span<const std::uint64_t> table);

// Taken over this long ago: did its brain come back (wokeAt 0: checked)?
inline constexpr float kWakeCheck = 1.5f;
bool WakeDue(float wokeAt, float now);

// The share's slower part (its health, look, sight, attitudes, level, seat;
// npcs.md, "The round in slices"), spread over frames: a pass over the NPCs
// we run every kSlicePassS, kSliceBudgetUs of a frame at most. A frame takes
// one more while the pass is behind its pace (done of total by passS of
// kSlicePassS: at 30 fps the budget stretches, nobody waits past the pass),
// else while the frame's slices took less than the budget, never on the
// frame of the share round itself (`roundFrame`) unless behind.
inline constexpr float kSlicePassS = 0.25f;
inline constexpr float kSliceBudgetUs = 2500.0f;
bool SliceTakes(std::int32_t done, std::int32_t total, float passS, float spentUs, bool roundFrame);
// The share round itself over frames (npcs.md, "The round in slices"):
// Around and Budget on its first frame, then its NPCs, a frame taking them
// while it spent under kRoundBudgetUs, all of them by kRoundPassS after
// the round began whatever the budget (a frame behind its pace takes the
// due ones), the rest of the round (Sweep, the states) once all are done.
inline constexpr float kRoundPassS = 0.045f;
inline constexpr float kRoundBudgetUs = 2500.0f;
bool RoundTakes(std::int32_t done, std::int32_t total, float sinceS, float spentUs);
// Both: `done` of `total` by the pace of `periodS` (`sinceS` into it),
// else while under `budgetUs`, never while `held`.
bool PaceTakes(std::int32_t done, std::int32_t total, float sinceS, float periodS, float spentUs,
               float budgetUs, bool held);
// A new pass begins: the last one done and its kSlicePassS over (or none;
// or the clock went back: new scripts, a session again).
bool SliceNewPass(std::int32_t done, std::int32_t total, float passS);
// Never waits for its slice: hit since its last slice (a guest's or our
// V's; a hit in the frame of its slice too), whose detection changed this
// round, or new to us (never sliced) while fewer than kSliceFreshPerRound
// new ones went first this round (`fresh`): a partner who joins makes
// every NPC new at once, the rest wait for their slice.
inline constexpr std::int32_t kSliceFreshPerRound = 12;
bool SliceUrgent(float slicedAt, float lastHitAt, float lastOwnHitAt, bool detectionChanged,
                 std::int32_t fresh);

// Said again: health on a change of a hundredth or when whether our game
// can kill it changes; poise on a change of kPoiseStep or when it breaks.
inline constexpr float kHealthStep = 0.01f;
inline constexpr float kPoiseStep = 0.05f;
bool HealthSay(float health, float sent, std::int32_t protect, std::int32_t sentProtect);
bool PoiseSay(float poise, float sent);

// Not listed this round: kept while seen or while a body spawned again for
// it may be missing (pendingUntil); else a corpse within kCorpseRange of our
// V stays known (reported dead once), anything else is gone.
inline constexpr float kCorpseRange = 120.0f; // the share, and 20 m
bool Kept(bool seen, float pendingUntil, float now);
bool CorpseNear(bool dead, float distance);

// Whose kill an NPC we run is (Npcs.reds KillerOf, DefeatedBy). `named`:
// the player the game names as its killer (0: none, or no V: a car, a fall,
// another NPC), `namedOurV`: that is our own V (`you`). The game names our
// V for a death it cannot place (a guest's strike or takedown finished
// it): a guest's hit after our V's last one, within kKillCredit s, is the
// kill. With no V named, the latest hit of the last kKillCredit s, a
// guest's (`guestBy`, `guestAgo`) or our V's (`ownAgo`, below 0: none),
// and 0 when neither: our V's own hit counts as a guest's does
// (pair-car-gunfight 2026-12-21: the driver's ganger, shot down from the
// car, ragdolled into the street and died naming no V: "killer: player 0").
inline constexpr float kKillCredit = 8.0f;
std::uint32_t KillerOf(std::uint32_t named, bool namedOurV, std::uint32_t you,
                       std::uint32_t guestBy, float guestAgo, float ownAgo);

// ---- Hand-over (regions.md §4: Give, Take, Restore) ----

// Ours for now: we hold our region, a corpse or a body knocked out, a quest
// NPC (pinned), seated, held in a takedown, or our V is in another world.
bool GiveRefused(bool holds, bool dead, bool down, bool bodyDead, bool pinned, bool seated,
                 bool takedown, bool away);
// The flags a hand-over carries (proto::kHandoverCombat, kHandoverDefeated).
std::int32_t HandFlags(bool inCombat, bool defeated);
// Whom it fights, per player (index i: player i + 1): the new owner first,
// else the first (0: nobody).
std::uint32_t FightTarget(const std::vector<bool> &fighting, std::uint32_t to);
// Whom it is hostile to, as a mask (bit i: player i + 1).
std::int32_t HostileMask(const std::vector<bool> &hostile);
// A status effect that goes with it: time left, and room for it (kCarried).
inline constexpr std::int32_t kCarried = 8;
inline constexpr float kCarriedLeft = 0.1f;
bool CarriesEffect(float left, std::int32_t count);

// A quest's or the story's NPC, which never changes owner (regions.md §9:
// pinned) and which the ledger never buries for a partner's kill: a quest
// marked it (IsQuest: SetAsQuestImportantEvent, there only while the quest
// points at it), its record has a quest affiliation
// (gamedataNPCQuestAffiliation: MainQuest 1 .. StreetStory 5; General 0,
// Count 6, Invalid 7 and none, -1, are not one), or its record's spawn
// priority is Quest (gamedataSpawnableObjectPriority: Crowd 0, Quest 1,
// Regular 2; -1 none). The priority is what the story's own characters
// carry: Jackie, Judy, Panam, Takemura, Misty, Rogue and Evelyn have it and
// no affiliation (2.51's TweakDB: 2275 records Quest, 6852 Regular, 530
// Crowd; 2807 with an affiliation).
inline constexpr std::int32_t kSpawnPriorityQuest = 1;
bool StoryNpc(bool marked, std::int32_t affiliation, std::int32_t priority);

// An NPC handed to us is refused when its proxy here is a corpse, its body
// died, or our V is in another world.
bool AdoptRefused(bool proxyDead, bool bodyDead, bool away);
// An NPC handed to us that no community posted (another game's crowd), no
// story character, not fighting, seated or down, joins our crowd's walk
// (the quests' "Join Crowd" command) instead of standing where it was
// taken over: a community's NPC keeps its record's default behaviour.
bool JoinsCrowd(bool placed, bool story, bool fighting, bool seated, bool down);
// A rider of a shared vehicle handed to us with it keeps its seat (it
// drives our car now); any other seat is the giver's vehicle's.
bool KeepsSeat(bool seated, bool street, bool mine);
// What came with it, put on its body: an effect our game has, not worn yet;
// its time left, when it has some.
bool RestoreEffect(bool valid, bool worn);
// Whom it is put on it from. A damage over time's ticks are its putter's:
// that game's own effect goes on ticking on its proxy, sent as strikes. From
// nobody, ours ticked beside them, twice the damage, and ended the NPC by
// nobody's hand; from its giver's body here (a V's puppet: its hits here are
// dropped, one game computes each) it burns and hurts nothing; with no such
// body (its giver gone) it is not put on. Anything else: from nobody.
enum class RestoreFrom : std::uint8_t { NotPut = 0, Nobody = 1, Giver = 2 };
RestoreFrom RestoreFromWhom(bool damageOverTime, bool giverHere);
bool RestoreTime(bool valid, float remaining);
// Hostile to that player (bit player - 1 of the mask).
bool HostileTo(std::int32_t mask, std::uint32_t player);

// ---- Attitudes (npcs.md, "Attitudes") ----
// Our NPC's attitude to each V (index i: player i + 1, eight at most;
// EAIAttitude: 0 friendly, 1 neutral, 2 hostile; anything else: no such V
// here) as its owner's word: two bits per player, 3 unknown
// (proto::NpcAttitude::towards).
std::int32_t AttitudeMask(const std::vector<std::int32_t> &attitudes);
// The attitude to that player a word gives (-1: unknown, no player, no word).
std::int32_t AttitudeOf(std::int32_t mask, std::uint32_t player);
// A proxy: the attitude to give it towards that player's V (ours, or a
// puppet) from its owner's word `said`, when that word changed since the
// one last applied (`applied`, -1: none yet) and the proxy is not there
// already (`current`); -1: leave it (what our game changed since the
// owner's last word stays, a shot at us before its word).
std::int32_t MirrorAttitude(std::int32_t said, std::int32_t applied, std::uint32_t player,
                            std::int32_t current);
// The word applied after a round: the owner's for the players whose V was
// there (`present`, bit player - 1), the one applied before for the others
// (a puppet that comes later still gets its owner's word).
std::int32_t MirrorApplied(std::int32_t said, std::int32_t applied, std::int32_t present);

// ---- A gang's anger (npcs.md, "Whom a provoked gang fights") ----

// A neutral NPC that one V turned on itself (`culprit`: that V is here and
// the NPC is hostile to it) turns on every other V close to the fight too,
// on the game that runs the NPC (the user, 2026-12-24). Close: within
// kAngerIn of the NPC or of the V that did it, whichever is nearer (below 0:
// not here). Less than the 50 m to which an NPC sees a puppet
// (combat::kPuppetSightRange), so whoever is drawn in can be fought; drawn
// in, until past kAngerOut of both, more than those 50 m, so that nobody is
// let go of while still shot at and nobody flickers at the edge. Only while
// the fight goes on; it is over for them kAngerCalm after the NPC calmed.
// Hostile is not seen: the NPC still has to find them. Only a neutral NPC
// is turned (`attitude`: EAIAttitude, 0 friendly, 1 neutral, 2 hostile): an
// ally of that V stays one, and one a quest makes its friend meanwhile is
// let go of.
inline constexpr float kAngerIn = 40.0f, kAngerOut = 60.0f, kAngerCalm = 5.0f;
enum class Anger : std::uint8_t { None = 0, DrawIn = 1, LetGo = 2 };
bool FightGoesOn(bool fights, float foughtAt, float now);
Anger AngerFor(bool drawn, bool culprit, bool fightGoesOn, std::int32_t attitude, float toNpc,
               float toCulprit);
// What its new owner takes a V's place to be, of an NPC handed over that is
// hostile to that V (`hostile`). Its old owner said whether it was hostile
// to that V (`said`; not: made so by the hand-over itself, for the V it
// fights, which did nothing) and whether that V was drawn in (`drawnIn`); if
// it could not (`unsaid`: it left, or had no body to
// read), drawn in, unless this game saw that V's deed itself (`deed`): the
// one who did it may be forgiven with the calm, nobody innocent fought for
// good. An enemy by its group's own table (`table`: that relation) is
// nobody's deed.
enum class Handed : std::uint8_t { None = 0, Drawn = 1, Deed = 2 };
Handed AngerHanded(bool hostile, bool said, bool drawnIn, bool unsaid, bool deed,
                   std::int32_t table);

// A status effect another player's hit put on our NPC: dropped when its
// body is dead (but for the Relic's marks), it is a guest's own XP marker,
// or our game lacks it. One waiting for its player's puppet waits this long.
bool EffectDropped(bool dead, bool relicMark, bool ownMarker, bool valid);
// Whether a status effect another player put on our NPC counts as that
// player's hit for whose kill or defeat it is (the last hit of the last
// 8 s: TandemNpcs.KillerOf): a harmful one (its record's gameplay tags hold
// Debuff) that is not a covert quickhack's (CovertQuickhacked: a ping, a
// whistle, a memory wipe mark or lure, they hurt nobody). So an NPC that
// Detonate Grenade's own grenade, a burn or a madness ends on its owner's
// game is the caster's kill, whose own game the end's killer never names.
bool EffectIsHit(bool debuff, bool covert);
inline constexpr float kEffectWait = 10.0f;
bool EffectWaits(float since, float now);

// ---- Proxies (Follow, FollowSeat) ----

// A spawn announced: never two proxies of one NPC; one we run (handed over
// before its announcement came) is none; one beyond kSpawnRange of our V
// waits for the checks (we just joined and the host does not know yet where
// we are).
inline constexpr float kSpawnRange = 250.0f;
enum class Spawn : std::uint8_t { Exists = 0, Ours = 1, Far = 2, Show = 3 };
Spawn SpawnFor(bool proxy, bool ours, bool placed, float distance);
// Its owner as the session has it; until it says, the game that announced
// it (regions::Announcer).
std::uint32_t OwnerOr(std::uint32_t owner, std::uint32_t npc);
// Its twin among our own NPCs is looked for (MergeTwins) when its owner
// outranks us, kMaxTwins at a time; after kTwinWait (its owner's word on what
// it is comes by another queue).
inline constexpr std::int32_t kMaxTwins = 64;
inline constexpr float kTwinWait = 0.3f;
bool WatchTwin(bool outranks, std::int32_t pending);
bool TwinDue(float since, float now);
// One of ours may be a twin: alive, not knocked out, not a body we took over.
bool TwinCandidate(bool dead, bool down, bool managed);
// One placed that we took over is a twin only when those who stand in for its
// entry's people outnumber our own copies of them (each person one of ours):
// else it is another person of its group.
bool OneTooMany(std::int32_t standIns, std::int32_t ours);
// One of ours held back (behind another game's proxy, or covered by its
// region) that a scene holds, no crowd and no stall's vendor (a side
// character in its default dialogue: its talk choice is on our body) is
// lendable: hidden by the fade, which can be undone, never for good.
bool Lendable(bool inScene, bool crowd, bool vendor);
// A lendable one is lent to our V near it: shown, its brain on, the proxy
// that stands in for it out of sight, so our V talks to it as its owner's V
// does (scene-replay.md §14, "A guest talks to an NPC another game runs").
// 1: lend it (a scene holds it, within kLendMetres); 2: give it back
// (beyond kLendBackMetres, or its body gone: `metres` negative), never
// while a scene holds our V (a conversation under way); 0: as it is.
// `ownerTalks`: its owner's V is in a conversation with it (we listen in,
// Listen.reds): never lent then, and given back if lent (unless our V's own
// talk with it goes on): lent, our own copy's talk choices stood on our
// choice widget beside the host's hub shown here, its options twice (the
// listen showcase, 2026-12-23).
inline constexpr float kLendMetres = 6.f, kLendBackMetres = 10.f;
std::int32_t Lend(bool lent, bool inScene, float metres, bool ourVHeld, bool ownerTalks);
// Its controller once its body has had kRigLoad to load.
inline constexpr float kRigLoad = 2.0f;
bool ControllerDue(float seenAt, float now);
// A proxy's body needs a puppet slot and none is free (the owners of a
// session of more than two together past kMaxShared): the farthest idle
// proxy that holds one gives it up, if farther than the new one, and takes
// one again once one is free. Idle: not seated, and in a workspot or
// mounted (they place it: our controller is off it) or standing
// (kIdleSpeed). The answer: its index; kSlotWait: the new one waits (every
// idle one is nearer), asked again after kSlotRetry; kSlotNone: none idle,
// a true "no room".
inline constexpr float kIdleSpeed = 0.3f;
inline constexpr float kSlotRetry = 1.0f;
inline constexpr std::int32_t kSlotWait = -1, kSlotNone = -2;
// A proxy holds a slot once ready (Npcs.reds Ready), until dead or down.
bool HoldsSlot(bool ready, bool dead, bool down);
// One waiting for a slot is asked again kSlotRetry on.
bool SlotDue(bool waits, float since, float now);
bool SlotIdle(bool seated, bool keptByUs, float speed);
std::int32_t SlotFrom(std::span<const float> distances, const std::vector<bool> &idle,
                      float newcomer);

// ---- An NPC's outcome (npcs.md, "Outcomes") ----

// Where an NPC is, worst last: up, down alive (knocked out, or defeated),
// dead. Its owner's game decides it, whatever put it there (a weapon, a
// quickhack, a takedown, a fall); every other game shows it.
enum class Outcome : std::uint8_t { Up = 0, Down = 1, Dead = 2 };
// A body's later word from its owner (an NpcGone after a knock-out or a
// death, `was`: kGoneKnockedOut or kGoneDead): a knocked-out NPC may still
// die, any body may be disposed of or go. Never back up the scale (a death
// is not a knock-out again), never twice.
bool BodyTakes(std::uint8_t was, std::uint8_t reason);
// What our proxy does to show its owner's outcome, against what its body is
// here (`ours`). Keep: the same. Down: laid down (unconscious, or limp for a
// defeat). Kill: killed. Rebody: its body cannot go back up the scale (dead
// here, a knock-out or alive there; down here, up there): a new body
// takes its place, down if its owner says so (Npcs.reds Rebody).
enum class Shown : std::uint8_t { Keep = 0, Down = 1, Kill = 2, Rebody = 3 };
Shown ShowOutcome(Outcome ours, Outcome owner);

// Seats. Out of a seat, our controller goes back on at reattachAt (once its
// body is off it); a seat is looked at again from retryAt.
bool ReattachDue(float reattachAt, float now);
bool SeatIdle(bool changed, float retryAt, float now);
// Our V rides, or got out less than kRodeWait ago (a proxy seated 1.5 s
// after our V left a seat took the game down, §13.154).
inline constexpr float kRodeWait = 5.0f;
bool Riding(bool mounted, float rodeAt, float now);
// The slide guard's state is asked again this often (and after a clock
// that went back); an entry of it that is not over, ours or the session's,
// means it is off.
inline constexpr float kGuardEvery = 5.0f;
bool GuardDue(float guardAt, float now);
bool GuardOff(std::string_view id, bool over, std::uint32_t player, std::uint32_t you);
// It waits out of sight rather than sit: held (a test, or the guard off),
// our V riding with the guard off, or a street seat with street seats off.
bool SeatWaits(bool hold, bool riding, bool guardOff, bool noStreetSeats, bool street);
// Its seat is followed once its body is here (`seen`), before our controller
// (kRigLoad): a seat said is taken kBodySettle after the body came, not
// kRigLoad + kBodySettle (the riders of a car passing 14 m from the
// partner sat 3 and 4 s after their bodies came, the car gone by:
// pair-partner-riders, 2026-12-06); never a body laid down (down) before
// it is ready, nor a dead one.
bool FollowsSeat(bool ready, bool dead, bool down, bool seen);
// Not in the frames its body comes: seated kBodySettle after it came
// (`bodyAt`, when its body was first seen here), looked at again kBodyRetry
// later.
inline constexpr float kBodySettle = 1.0f;
inline constexpr float kBodyRetry = 0.25f;
float BodySettle(float bodyAt, float now); // when to look again, -1: settled
// One seat at a time, game-wide (kSeatEvery), and none into a street car's
// body that came less than kFreshCar ago: when to look again, -1: seat it.
// One a second let a queue grow without end where our V rides through
// traffic: 188 riders came in 134 s, 67 never sat, 90 % of the others within
// 10.8 s, and 29 % of the moving cars within 25 m had nobody inside; four a
// second keep up (that log's arrivals reckoned: 1 never, 90 % within 1.6 s,
// 2026-12-26). The rate was one a second for a crash that took three seated in one
// tick, since answered by the slide guard (engine/npcs.md §13.154).
inline constexpr float kSeatEvery = 0.25f;
inline constexpr float kFreshCar = 2.0f;
inline constexpr float kSeatRetry = 0.5f;
float SeatGate(bool streetCar, float shownFor, float gateAt, float now);
// Several proxies past those gates in one tick: the one whose vehicle is
// nearest our V takes the seat (`best`: the nearest so far, negative: none).
// In arrival order, a car passing 10 m from our V had its riders seated 6 s
// after they came, behind six others' (pair-partner-riders, 2026-12-06).
bool SeatsFirst(float metres, float best);
// The owner's side: one seated in a vehicle its seat was said in is said
// again when its seat changed (`sameSlot` false) or that vehicle is shared
// under another id now (`current`: the seat owner it has today; 0: none
// known, as sent). The crowd gives a car's entity to another car, shared
// under a new id: a rider seated in it while our traffic still named the
// old car was said in that one and kept it, its proxy standing in the
// street beside the car's copy for good (proof-seated, 2026-12-06).
bool SeatSaidAgain(bool sameSlot, std::uint32_t sent, std::uint32_t current);

// ---- A proxy against the session's record (Check; consistency.md) ----

// The place our V left streamed out: a gap in the checks (a loading screen),
// a rebuild of our world, a move of more than kJump, a skip of the clock of
// more than kClockSkip (game seconds). Bodies lost within kStreamed of it are
// no fallback.
inline constexpr float kCheckGap = 3.0f;
inline constexpr float kJump = 150.0f;
inline constexpr float kClockSkip = 600.0f;
inline constexpr float kStreamed = 60.0f;
// checkedAt, clockAt 0: no check before; `placed`: our V's place was known
// before (`moved` from it).
bool Jumped(float checkedAt, float now, bool rebuilt, bool placed, float moved, float clockAt,
            float clock);
bool Streamed(float jumpedAt, float now);

// A timer: since when (0: not so), and whether it ran out.
struct Since {
  float since{};
  bool due{};
};
// A live proxy whose NPC the session no longer shares goes after kOrphan (a
// corpse or a knocked-out body stays where it fell).
inline constexpr float kOrphan = 2.0f;
// A proxy our own game put down (`here`: npcs::Outcome, an effect or a
// takedown that ran on it here) while its owner says it stands (ready, not
// dead, knocked out, limp for a defeat) gets a new body standing after
// kDownAlone (Rebody), unless a takedown of ours still holds it.
inline constexpr float kDownAlone = 5.0f;
Since DownHere(bool ready, bool dead, bool down, bool limp, std::int32_t here, bool held,
               float since, float now);
// An owner's cut on our copy (Outcomes.reds ShowWounds), `waited` s after it
// came. The owner's cut takes its ragdoll's bodies; a copy's cut put on its
// body before it ragdolled took none (pair-arms 2026-12-21: 3 bodies cut on
// the owner, a copy of 21 against 20 told). So a copy is cut once it
// ragdolls; one alive waits kWoundWaitsDeath for its death first (its owner
// cuts in the frame it kills, and says the death on its next sweep), one
// dead or down kWoundWaitsRagdoll for its ragdoll (a corpse told forces
// one), then it is cut as it is. A clock gone back cuts at once.
inline constexpr float kWoundWaitsDeath = 0.5f;
inline constexpr float kWoundWaitsRagdoll = 10.0f;
bool WoundDue(bool down, bool ragdolling, float waited);
// A copy laid with more ragdoll bodies than its owner told (`told`, `ours`;
// -1 unknown) after its cuts were put on (`cut`) is cut again once
// (`recut`: done already), then laid.
bool RecutDue(std::int32_t told, std::int32_t ours, bool cut, bool recut);
Since Orphan(bool dead, bool down, bool shared, float since, float now);
// A proxy whose body is gone (it existed once) is spawned again after kGone.
inline constexpr float kGone = 3.0f;
Since BodyGone(bool kept, float seenAt, bool body, float since, float now);
// What the session shares and we lack (`first`: missing since then;
// negative once it waited beyond kSpawnRange of our V). One just lost is
// spawned at once. One beyond kSpawnRange of our V waits (Far): its spawn
// was put off (SpawnFor Far) or it is as far as one we would not show;
// within it again, it is spawned at once, as its spawn would have been. Any
// other is spawned after kMissing: a fallback (pair-car-hack 2026-12-06: six
// NPCs the host's V drove past, announced 253-257 m off, were respawned as
// fallbacks). Within kStreamed of the place our V left streamed out
// (`streamed`: npcs::Streamed), one missing that long is spawned with no
// fallback, as a body lost then: an NPC of ours the world's rebuild took and
// the session handed to another game had no body here and no proxy yet
// (story-noreturn-pl, 2026-12-20: a scene's time skip, npc 3 run by the
// guest from then).
inline constexpr float kMissing = 2.0f;
enum class Missing : std::uint8_t { Wait = 0, Far = 1, Spawn = 2, Fallback = 3 };
Missing MissingFor(bool lost, bool streamed, bool placed, float distance, float first, float now);

// A proxy far from where its owner says is put back: moved by our
// controller (ready, alive, standing, not seated nor waiting for a seat).
bool Movable(bool ready, bool dead, bool down, bool seatWaits, bool seated);
// A proxy whose body is the game's own (`gameBody`, the script's `native`: an
// NPC of ours handed over in place), not placed (a dynamic id), movable and
// out of sight gets a body of ours (Rebody): the game takes its own back once
// our V is gone, and our V going is why it was handed over (a crowd manager
// despawns its agents out of its area, vehicles.md §13.192; a spawner streams
// its own out). Nothing streams ours out.
bool OwnBody(bool gameBody, bool placed, bool movable, bool seen);
// Over kStrayFar at once; over kStrayNear for kStrayHold when its owner sits
// in no workspot and it plays no pair with our V (PairedWithOurV: a
// boss's finisher on our V takes the copy with it, research §13.209). `due`: put it back if out of
// sight, or in sight past kStraySeenFar (far) or kStraySeenNear.
inline constexpr float kStrayFar = 20.0f;
inline constexpr float kStrayNear = 3.0f;
inline constexpr float kStrayHold = 2.0f;
inline constexpr float kStraySeenFar = 20.0f;
inline constexpr float kStraySeenNear = 10.0f;
Since Stray(float off, bool ownerInWorkspot, bool pairedWithOurV, float strayAt, float now);
// A copy plays one sync animation with our V: both in a workspot, the copy
// under WorkspotStatus.SyncAnimation (vanilla's own pair test,
// ReactionManagerComponent's bump, final.reds 72529).
bool PairedWithOurV(bool ourVInWorkspot, bool copyInWorkspot, bool copySynced);
bool PutBack(bool seen, float off, float strayAt, float now);
// Our controller back on a proxy whose body the engine's idle controller
// moves again (`wants`: the idle one ran for it, the plugin's hook): a
// controller of the game's took the move component's one slot from ours
// and let go (a behaviour action's, research §13.211). Not while it is
// not ours to move (Movable), mounted or in a workspot (those place it);
// at most every kControllerBackEvery (backAt 0: never).
inline constexpr float kControllerBackEvery = 0.5f;
bool ControllerBack(bool wants, bool movable, bool mounted, bool inWorkspot, float backAt,
                    float now);
// Our controller keeps the slot against the game's own controllers (the
// plugin's AttachController hook refuses theirs): the proxy's behaviour
// tree runs with its brain off, and its combat moves walked a knife
// fighter's copy 6.5 to 7 m off its owner's NPC, so the guest's block met
// a swing from nowhere (research §13.219). Only while it is ours to move
// (Movable), not mounted and not in a workspot; a hold, a seat or a ride
// (the plugin's placement) lets theirs in at once.
bool KeepsController(bool movable, bool mounted, bool inWorkspot);
// A proxy seated here stays in its seat of the body its vehicle has here now
// (looked at every kSeatCheck). Out of it (`inSeat` false: the mount undone
// or never taken, or that body replaced) for kSeatLost: seated again, as a
// seat its owner just said, kSeatTries times in a row at most. A dead or
// knocked-out one is the engine's to lay out of its seat. (proof-seated
// 2026-12-05: two riders seated in a street car's copy were out of its seats
// 4 s on, nothing said, the copy empty while its owner's car had both.)
inline constexpr float kSeatCheck = 0.5f;
inline constexpr float kSeatLost = 1.0f;
inline constexpr std::int32_t kSeatTries = 5;
Since SeatLost(bool alive, bool inSeat, std::int32_t tries, float since, float now);
// A rider in its seat is drawn by its bones, not by what it was told: its
// hips' height over its body's root. Two games through Watson, 2026-12-26:
// 0.65 to 0.68 m sitting, 0.86 to 1.01 upright through the car's roof (28 of
// 31 in view), told the seat's stance and animations alike. A body the camera
// has not seen reads as upright, or as nonsense: it is animated while it is
// looked at. In its seat's own workspot, as the engine seats its riders, 0.04
// to 0.16. Not judged (`judged` false: a bike's, whose hips were not
// measured; a player's own passenger; a quest's), and one that must be seen
// (`must`: it fights, or acts in a scene): drawn kSitSettle after it sat.
enum class Hips : std::uint8_t { Unread = 0, Sits = 1, Upright = 2 };
inline constexpr float kHipsLow = -0.3f, kHipsUpright = 0.8f, kHipsHigh = 1.2f; // m
Hips ReadHips(bool found, float overRoot);
enum class Draws : std::uint8_t { Wait = 0, Draw = 1, Never = 2 };
inline constexpr float kSitSettle = 0.3f, kUprightWait = 5.f; // s
// `sat`: seconds since it was told to sit. Never: kept out of sight, said;
// looked at still, and drawn should its hips come down.
Draws DrawsRider(Hips hips, bool judged, bool must, float sat);
// One drawn already, upright at two looks: out of sight again.
bool HidesRider(Hips before, Hips now, bool judged, bool must);
// A character's body of ours to delete, waiting on the game's frame for its
// scene (npcs.md, "Bodies taken away"). `quiet`: the dispose gate lets it
// (attached, no scene request pending, the scene not detaching) and no
// teleport of ours is queued on it: deleted. Else it waits; after
// kRemovalHide hidden, once, so nobody sees it stand (never while the scene
// detaches: it is leaving, and nothing on it is to be switched then); after kRemovalMost
// deleted all the same, unless the scene is detaching at that moment, twice
// that at most: a body is never left standing.
enum class Removal : std::uint8_t { Wait = 0, Hide = 1, Delete = 2, Anyway = 3 };
inline constexpr float kRemovalHide = 0.25f;
inline constexpr float kRemovalMost = 2.0f;
Removal RemovalStep(bool quiet, bool detaching, bool hidden, float waited);
} // namespace tandem::npcs
