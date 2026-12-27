#pragma once

// Hit outcomes (docs/architecture/combat.md, "Game rules hold for every hit"): how
// the host applies a guest's hit on its NPC by the rules the guest's game
// measured it with. Platform-independent, so the plugin and the mock player
// apply a strike the same way and the rules are tested on Linux.

#include "tandem/protocol.hpp"

#include <array>
#include <cstdint>
#include <map>
#include <string_view>
#include <tuple>
#include <utility>
#include <vector>

namespace tandem::combat {
// The health points a guest's strike takes from the host's NPC, which has
// `health` of `maxHealth` points now. As the game's StatPoolsManager does:
//   - an instant kill (finisher, the Kill flag) takes everything;
//   - a hit the attacker's game capped to leave 1 HP (finisher grace, the
//     bleeding perk) leaves 1 HP of the host's health, whatever the proxy
//     had (it trails the host's by a round trip);
//   - the attack's minimum health percentage (AttackData
//     .GetMinimumHealthPercent) is never gone under, and an immortal NPC
//     (god mode Immortal) keeps 1 %;
//   - never more than it has.
// Non-lethal hits take their damage too: the NPC's defeat mechanic knocks
// it out instead of killing it (the host's game decides, from the flag).
float StrikeLoss(const proto::NpcStrike &strike, float health, float maxHealth, bool immortal);

// Whether the owner's game kills its NPC outright for another player's
// strike that took `loss` of its `health` (points): what vanilla's hit
// reaction does for its own V's killing hit, under the same conditions
// (HitReactionComponent.CanDieCondition, final.reds (2.51):172859). Never
// an immortal NPC, never for a non-lethal strike, and never one that must
// be defeated first (`defeatFirst`: a boss or a MaxTac unit not defeated
// yet, a fist fight's opponent): the health pool's own limit lays those
// down alive (NPCDeathListener, NPCPuppet.OnPotentialDeath) and what comes
// next is their quest's (spare, kill, the finisher). Else an instant kill,
// or a strike that took all it had.
bool StrikeKills(const proto::NpcStrike &strike, float loss, float health, bool immortal,
                 bool defeatFirst);

// A guest's NpcHit (the older, health-only message) as a strike.
proto::NpcStrike FromHit(const proto::NpcHit &hit);

// Guest: how long a host NPC's melee hit on our V waits before our game runs
// it (block, parry, dodge, armour: the target's side), so it lands when our
// proxy of that NPC is drawn landing it, not before (docs/architecture/
// combat-coverage.md, "NPC melee at a guest"). The proxy is drawn
// `proxyDelayUs` behind the host's clock; the hit was decided on the host
// and took `transitUs` to arrive. Never negative, never more than
// kMaxMeleeHoldUs (a late link must not turn a swing into a delayed curse).
inline constexpr std::uint64_t kMaxMeleeHoldUs = 300'000;
std::uint64_t MeleeHoldUs(std::uint64_t proxyDelayUs, std::uint64_t transitUs);

// A throw's copy is launched only if the throw is this fresh: one held up
// behind a stall or a loading screen would fly long after the real one
// landed (its end, when it comes, finds no copy).
inline constexpr std::uint64_t kThrowStaleUs = 1'000'000;

// A copy of a thrown object against the real one's word (proto::ThrowPath).
// The two fly the same arc from the same launch, so the copy is left alone
// while it is within kThrowPathSlack of where the real one says it is (the
// link's jitter at a throw's speed is well under it). Beyond it the copy
// bounced off something the thrower's game does not have (or the reverse):
// it is put on the real one's path, flying on from there (Relaunch), or laid
// where the real one lies still (Place).
inline constexpr float kThrowPathSlack = 1.5f; // m, in flight
inline constexpr float kThrowRestSlack = 0.4f; // m, lying still
inline constexpr float kThrowRestSpeed = 0.5f; // m/s: below it, it lies still
enum class PathFix : std::uint8_t { None = 0, Place = 1, Relaunch = 2 };
PathFix FollowPath(const proto::Vec3 &copy, const proto::ThrowPath &real);
// A path sample older than this is not applied (a stall): the next one, or
// the throw's end, says where it is.
inline constexpr std::uint64_t kThrowPathStaleUs = 300'000;

// A thrown blade (knife, axe) asked to go: vanilla's pickup on touch, its
// weapon's ThrowRecovery pool refilled, its lifetime out, or a listener an
// earlier throw of the same pooled projectile left on its weapon. Ours, or
// an NPC's, goes as in solo. A copy of another V's blade (`copy`: its
// owner is a puppet, known from its set-up, before any of those can ask)
// goes only at its owner's word (`ownersWord`: ThrowEnd Gone, or the 2 min
// cap): the real one still lies in the owner's world (research
// engine/combat.md §13.246).
constexpr bool BladeGoes(bool copy, bool ownersWord) { return !copy || ownersWord; }

// ---- Guest: a hit another game computed, on our V (Combat.reds CapForwarded) ----

// What our game's own rules may raise a forwarded hit by, as for a V as
// target: the police's multiplier (PreventionSystem.GetDamageToPlayerMultiplier)
// times the attack record's PlayerIncomingDamageMultiplier (1 for a stand-in
// record or none), each never under 1.
float Allowance(float prevention, float recordMultiplier);
// The damage per type our game computed (`values`), capped: each at most
// what the sender computed (`sent`, by the same index; none: 0) times the
// allowance, 1 % over, and never under 1 point (what vanilla's resistances
// and armour leave of each type); a stand-in record's values mean nothing,
// the sender's are the hit. Then, with a one-shot cap (> 0: the most one NPC
// hit may take, for a hit with no weapon), all of them scaled down to it
// when their total is over it. Floats as the script's: in order, `float`.
std::vector<float> CapForwarded(const std::vector<float> &values, const std::vector<float> &sent,
                                bool standIn, float allowance, float oneShotCap);
// The damage a forwarded hit starts our pipeline with (its first script
// step, ConvertDPSToHitDamage): the attacker's side is the sender's, so
// when our engine left it none (`values` totalling 0: an area attack queued
// from a script loses its damage before that step, §13.200) while the
// sender computed some, the sender's values; else ours as they are.
std::vector<float> StartForwarded(const std::vector<float> &values, const std::vector<float> &sent);

// ---- The NPC's owner: another V's fire on a weak spot of our NPC (TandemWeakSpots.Take) ----

// Which of our NPC's weak spots takes it: the one at `index` when it is of
// the hit's record (`matches`: of that record), else the first of that
// record not dead; -1: none.
std::int32_t PickSpot(std::int32_t index, const std::vector<bool> &matches,
                      const std::vector<bool> &dead);

// ---- The NPC's owner: whom one of our NPC's shots is at (NpcAnims.reds' AIWeapon.Fire wrap) ----

// AIWeapon.Fire names its target, or only a point: an AI shooting action
// whose target record is a position (AISubActionShootWithWeapon, final.reds
// 417686: a boss's burst, Placide's Tactician, the Defender droid) fires at
// the point its combat target gave, with no object (vanilla then aims at the
// point itself: no time between hits). Such a shot is at the NPC's combat
// target when it has one and the point lies within kShotAtReach of it (3-D,
// from its feet: a body under 2 m tall, the AI's lead on a running target);
// a point far from it, or no point at all, is at nobody we can name.
inline constexpr float kShotAtReach = 3.f; // m
enum class ShotAim : std::uint8_t { Nobody = 0, Named = 1, CombatTarget = 2 };
// `named`: Fire's own target is set; `combatTarget`: the NPC has one;
// `point`: Fire's position is set (not zero); `distance`: from that point
// to the combat target.
ShotAim AimOf(bool named, bool combatTarget, bool point, float distance);

// ---- Guest: our own hit takes the last of a proxy's health (Combat.reds DealOnProxy) ----

// What the NPC's own game makes of it (NPCPuppet.OnPotentialDeath, final.reds
// 109543): with its defeat mechanic on (its record's DisableDefeatedState
// off), a non-lethal blow (gorilla arms', a bleed tick's
// Attacks.PhysicalDamageOverTime) knocks it out instead of killing it.
// Either is only logged: the proxy stands until its owner's word (NpcGone 1
// or 3), whose game applies the damage to its own health (Npcs.reds
// LastOfHealth). `damage`, `health`: the hit's and the proxy's health
// points (within 0.01 is the last of it).
enum class OwnBlow : std::uint8_t { NotLast = 0, Kill = 1, KnockOut = 2 };
OwnBlow LastBlowOf(float damage, float health, bool nonlethal, bool defeatMechanic);

// ---- Every game: our V in combat with nobody who hunts it (Hunted.reds) ----

// The game's combat state is a switch: "started being tracked as hostile"
// from the first tracker that holds V, "stopped" from the last to let go, by
// the engine's own count (research stealth.md §13.527). While it counts, its
// word is left alone: a hunter this game cannot see hunts all the same (a host's
// NPC in a fist fight, its proxy no hunter here: let out of it after 10 s, with
// a notice, pair-arms 2026-12-27). Only what looks wrong is said in the log.
// Once the count is lost (a death it was not kept through: until a load), who is
// found around our V decides, with the other games' word.
struct Hunt {
  bool held{};      // in combat, for a tracker of this game
  bool others{};    // another game's NPC hunts our V (its owner's word)
  bool found{};     // somebody of this game that hunts it was found
  bool countLost{}; // the engine counts our V's trackers no more
  float quietFor{}; // seconds since it was held with nobody's word nor sight
};
// Keep: as it is. In, Out: the switch. Odd: as it is, a line in the log.
enum class HuntWord : std::uint8_t { Keep = 0, In = 1, Out = 2, Odd = 3 };
inline constexpr float kHuntQuiet = 10.f;
inline constexpr float kHuntQuietLost = 2.f;
HuntWord HuntWordOf(const Hunt &hunt);

// ---- Every game: whether our NPCs see a remote V's puppet (Stealth.reds KeepSeen) ----

// NPC senses see a puppet through its grafted visible object (Body.reds).
// Vanilla switches an NPCPuppet's off when its body is built
// (NPCPuppet.OnPostInitialize, final.reds 106825: a living NPC is seen as an
// agent, its visible object is for its corpse) and its downed-body tasks
// switch it on and off again; a puppet left so read detection 0 to every
// NPC, and melee NPCs only taunted at it (pair-combat-target, 2026-12-02;
// research §13.206). Seen unless its V's camo fully blocks (`stealthFlags`
// bit 2: the Relic's Emergency Cloaking, the one camo vanilla turns V's own
// visible object off for, PlayerPuppet.SetInvisible from
// OnStatusEffectApplied, final.reds 2.50:48553) or its V watches the host's
// moment (Spectate.reds). A plain camo (bit 1) leaves it on, as on V: the
// camo effect's vision blocker and V's Visibility make its detection fade,
// and what was detected stays so a while (Cerberus sees a V that cloaks
// detected: CerberusDetectionOpticalCamo, detection >= 1 and a Cloak tag).
// Switched off for any camo, a puppet's detection fell to 0 at once and
// Cerberus never saw a cloaked guest (boss-cerberus 2026-12-21).
bool PuppetSeen(std::int32_t stealthFlags, bool spectating);

// How high over a remote V's puppet's feet our NPCs' senses look at it: the
// local height of its visible object, in metres. The senses trace an NPC
// body at its visible object's own point (an NPC's sits at its feet), and
// the point higher on the body (vanilla V's at its chest,
// `VisibleObjectSecondaryPositionEvent`) only for a player-controlled
// target, never a puppet (research §13.235). A body that its spawn put on
// the ground a few millimetres under the floor's surface was never seen:
// every trace stopped on the floor just before its feet, 2.7 to 3.0 mm
// down whatever the distance (pair-blade-deflect 2026-12-22: `trace end`
// 0.0077 m short at 4.5 m, 0.0246 m at 14 m, the knife gangers' blows
// none; research §13.444). Lifted as vanilla V's chest point: `chest`
// (`player.stealth.chestVisibilityZOffset`, 1.3), `crouch` crouched
// (`stealthFlags` bit 4; `crouchVisibilityZOffset`, 0.6), vanilla's values
// when TweakDB gives none above 0. Vanilla lifts a downed NPC's the same
// way, by 1 m (`ReactionComponent.SetDownedBodyVisibleComponent`).
inline constexpr float kPuppetSightChest = 1.3f;  // m
inline constexpr float kPuppetSightCrouch = 0.6f; // m
float PuppetSightHeight(std::int32_t stealthFlags, float chest, float crouch);

// ---- Every game: how far our NPC's senses trace every target (Npcs.reds KeepSight) ----

// The senses trace all of a sensor's targets only while its NPC is within
// its tick distance of the local V; farther, only the type-Player visible
// objects (our V), and none while it neither tracks nor detects our V
// (research §13.232). A remote V's puppet is an NPC body to them: the knife
// ganger 9.8 m from the host's V never saw the puppet 4.5 m in front of it
// while its twin 6.4 m off struck (pair-blade-deflect, 2026-12-05). Vanilla
// raises the distance for a camera that must see NPCs
// (`SetTickDistanceOverride(100)`, `SetForcedSensesTracing`). Ours get it
// while alive and hostile to a puppet or within kPuppetSightRange of one:
// our V's distance plus a step, rounded up to the step (set again only when
// that changes). 0: no override (the script sets vanilla's -1).
inline constexpr float kPuppetSightRange = 50.f; // m, an NPC to the nearest puppet
inline constexpr float kPuppetSightStep = 25.f;  // m
// `puppetMetres`: to the nearest remote V's puppet (none: any value over the
// range); `ourVMetres`: to our V.
float PuppetSightTick(bool alive, bool hostileToPuppet, float puppetMetres, float ourVMetres);

// The continuous line of sight the gate on our NPC's shot at a remote V's
// puppet reads (Shots.reds TandemShouldHitAsPlayer; vanilla's
// GetVisibilityCoefficient, the shot aimed to miss while it is 0). The
// engine fills it from two traces (research §13.440): the senses' trace,
// only for a player-controlled target (never a puppet), and the cover
// trace, only while the shooter holds a cover and the target is its
// hostile threat. An NPC firing from the open had none for a puppet, and
// each of its shots was aimed to miss (npcs-shoot-puppet 2026-12-21: npc
// 280 fired 154, seeing the puppet, its combat target). The NPC's own sight
// of the puppet (its senses' IsAgentVisible, a trace: a wall blocks it)
// stands in for the senses' trace, counted as the engine counts it for V:
// from -`minimum` (TBHsMinimumLineOfSightTime) when first seen, `rate`
// (TBHsSensesTraceLoSIncreaseSpeed; 1 when not above 0, as the engine) a
// second while seen. Nothing while it does not see the puppet now (`seen`),
// so no shot lands through a wall; the engine's own value when larger.
// `since`: when it began to see it (PuppetSeenSince, -1 none), `last`: when
// it last did, both sampled each round on the tick; one older than the
// look gap (PuppetLookGap) is no sight. Values in seconds; 0: none.
float PuppetLineOfSight(bool engineRead, float engineValue, bool seen, float since, float last,
                        float now, float cooldown, float minimum, float rate);
// Since when the NPC has seen the puppet, sampled each round (Npcs.reds
// ShareListed, 10 a second): kept while it is seen again within the look
// gap of its last look, else counted afresh from `now` when seen, -1 when
// not. The gap: the engine keeps a lost entry for TBHsVisibilityCooldown
// (`cooldown`), and never less than kPuppetLookGap (a round left out).
inline constexpr float kPuppetLookGap = 0.5f; // s
float PuppetSeenSince(bool seen, float since, float last, float now, float cooldown);
float PuppetLookGap(float cooldown);

// ---- Guest: a proxy's own hit on our V (Combat.reds DealDamages) ----

// A proxy attacks nobody: the NPC's owner hits the puppet and sends the hit
// (PlayerHit). Except a paired grab: the boss's grab pairs it with its
// victim in one workspot, and the owner's game cannot pair it with a puppet
// (nothing of the grab reaches the puppet there: boss-animals,
// boss-sasquatch, 2026-12-01 to 12-05), while our game plays the pair with
// our V and the proxy (our V in a workspot tagged `Grab`, vanilla's own
// mark, TemporaryUnequipDecisions, final.reds 545452). The pair's blows are
// then only ever dealt here: kept, as vanilla deals them to its V.
bool KeepsProxyHit(bool onOurV, bool ourVGrabbed);

// Whether our V is in that proxy's paired grab for one of its hits: our V's
// workspot is tagged `Grab`; or the hit is the grab itself (its attack
// named `NPCGrabAttack`: the effects it puts on our V, the Knockdown, the
// mark `NetwatcherGeneral` the boss reads and `SasquatchGrabAttackEffect`,
// start the pair, and dropped as a proxy's own they left the boss
// grabbing again: boss-animals, 2026-12-05 16:31); or our V still wears an
// effect with gameplay that this proxy's grab put on it (the continuous
// attacks of `SasquatchGrabAttackEffect` are the pair's blows; research
// §13.208).
bool InPairedGrab(bool grabTag, bool grabAttack, bool heldByItsGrab);

// Whether an NPC's attack (its record's game effect `effectName` and tag)
// lands only on its target's own game: its sweep queries the Player
// collision layer alone, which a game's own V is on and a remote V's puppet
// (an NPC body) is not. The grabs and takedowns of
// `base\gameplay\game_effects\melee.es`: `grab` (the Sasquatch archetype's),
// `cerberus_grab_01`, `cerberus_grab_back`, `kurt_takedown_01`,
// `kurt_takedown_02`, `kurt_takedown_far_02`, each a hit reaction and a
// finisher pair (research §13.234). Such an attack of an NPC we run at a
// puppet is handed to that V's game (NpcShotAt, kShotAtMelee), whose proxy
// makes it at its V as vanilla makes it at the player: at once, or once our
// own sweep found the puppet's capsule (OwnersGrab).
bool OnlyTargetsGameLands(std::string_view effectName, std::string_view effectTag);

// Guest: an attack its behaviour tree starts on a proxy (`proxy`), one
// OnlyTargetsGameLands (`grab`), is refused unless its owner handed it to
// us (`handed`: NpcShotAt kShotAtMelee, Shots.reds Grab). A proxy's tree
// still runs with its brain off (research §13.211) and aims at our V: in
// boss-cerberus (2026-12-21 10:02) the partner's proxy grabbed its V 1.9 s
// after the owner's boss picked the partner, before the owner started any
// grab, and the owner never saw it (research §13.427). One owner decides
// a grab (the authority table); its own grab reaches its victim's game as
// boss-grab-owner's does (OwnersGrab).
bool RefusesProxyGrab(bool proxy, bool grab, bool handed);

// A boss's grab at a puppet on its NPC's owner (an attack OnlyTargetsGameLands),
// each tick until it is decided (research §13.413). The owner's own sweep
// decides it when the puppet carries V's hit capsule ("Player Hitbox", the
// one shape the grab's sweep finds): armed for the attack, it hits the
// puppet or misses as at the owner's V, and the owner's finisher plays the
// boss's half against the puppet. A grab that landed there is handed to
// that V's game (NpcShotAt, kShotAtMelee | kShotAtLanded), whose proxy makes
// it at its V for V's half (only a finisher on that game plays it); one that
// missed is dropped, on every game. Without the capsule (or with
// `owner_grab = off`, or after kGrabMissesToFallBack misses in a row: the
// capsule is not found) it is handed at once, as before protocol 56.
enum class GrabStep : std::uint8_t { Send, Hold, Drop };
inline constexpr float kOwnersGrabWindow = 3.0f;
inline constexpr std::int32_t kGrabMissesToFallBack = 3;
GrabStep OwnersGrab(bool ownerDecides, bool landed, float age);
// Whether the owner's sweep decides a boss's grab at this puppet.
bool OwnerDecidesGrab(bool ownerGrabOn, bool puppetHasCapsule, std::int32_t missesInARow);

// The NPC's owner: a hit of an NPC we run on a remote V's puppet, as a
// boss's pair sees it. `grab`: its attack is one OnlyTargetsGameLands (the
// grab's own sweep found the puppet's capsule): queued as landed, never
// sent (that V's game makes the grab: OwnersGrab). `heldByOurPair`: a pair
// of ours holds that puppet with that NPC: one of the pair's blows (the
// ticks of the grab's effect on the puppet, damage over time), sent to that
// V's game as a hit like any other of ours (PlayerHit, computed here),
// damage over time or not: the owner decides the pair's blows, that V's
// game drops its proxy's own (KeepsPairBlow; boss-grab-owner 2026-12-21:
// both blows were kept here and none reached that V).
enum class PairHit : std::uint8_t { None, Grab, Blow };
PairHit OwnersPairHit(bool grab, bool heldByOurPair);

// Guest: a proxy's own hit on our V kept (KeepsProxyHit: in its paired
// grab). Of a grab its owner decided (kShotAtLanded) only the grab itself
// (it starts our V's half): the pair's blows are the owner's, sent as hits.
bool KeepsPairBlow(bool onOurV, bool ourVGrabbed, bool grabAttack, bool ownerDecided);

// Guest: a hit its owner sent from an NPC whose grab it decided (a pair's
// blow, OwnersPairHit; `values` per damage type as our pipeline left them).
// `heldHere`: that pair holds our V (or its grab is about to): applied, but
// never more than our V's `health` points left. A blow's damage is the
// owner's computation against our puppet, and a finisher's last one is
// built to kill anything: Cerberus's CerberusFinalKillAttackDamage came as
// 261538 points (boss-grab-owner 2026-12-21). Our V's end in the pair is
// then its game's death: down, or out where the pair's own effect
// force-kills it (ForceKill, on our V from its proxy's grab; revive::FallOf),
// never an overkill value. `ownersPair`: the owner's NPC is still in the
// pair its grab made with our puppet (its workspot), which does not hold
// our V here (the grab missed it here, or our V left it: LeavesPair): none
// of its blows lands. Anything else as it came.
std::vector<float> PairBlow(const std::vector<float> &values, float health, bool heldHere,
                            bool ownersPair);

// Guest: our V playing its half of a boss's pair (in a workspot, its sync
// animation) is taken out of it (the workspot's own way out) when it is no
// longer up (the pair's last blow, Cerberus's ForceKill: the session's down
// or out takes over, never reached while the pair's workspot held our V,
// boss-cerberus 2026-12-21), when the pair its owner decided is over there
// (the owner's NPC out of its workspot, kPairGrace s on: boss-grab-owner
// 2026-12-21, our V held 16 s past the owner's end), or past kPairMax
// (the owner's own end of a pair, Grabs.reds HeldSeconds).
inline constexpr float kPairGrace = 1.0f;
inline constexpr float kPairMax = 20.0f;
bool LeavesPair(float age, bool up, bool ownerDecided, bool ownerInWorkspot);

// Owner: how our NPC's half of a pair its grab made with a puppet ends, the
// twin of LeavesPair. That V's game is done with it when its V is no longer
// up (the pair's last blow put it out there: vanilla's V dies under
// Cerberus's), when its V left its half after it was in it (kPairGrace s
// on), or when its half never began (kPairJoin s on: the grab missed it
// there). Past kPairMax, it is over too. Each of these takes our NPC out of
// its workspot, the workspot's own way out. Left there, our boss stood in its half
// 28-37 s after the partner's V was out, its senses off, every V's
// detection gone to 0 (boss-cerberus, boss-grab-owner 2026-12-21). Our NPC
// out of its workspot by itself (kPairGrace s on) ends it as it is.
inline constexpr float kPairJoin = 4.0f;
enum class PairEnd : std::int32_t {
  Holds = 0,
  NpcOut = 1,      // our NPC left its workspot: nothing to do
  VictimDown = 2,  // that V is down or out on its game
  VictimLeft = 3,  // that V left its half
  NeverJoined = 4, // that V's half never began
  TooLong = 5,     // past kPairMax
};
PairEnd OwnersPairEnd(float age, bool npcInWorkspot, bool victimUp, bool victimWasInHalf,
                      bool victimInHalf);

// The stages of our damage pipeline (final.reds 175300 ProcessPipeline) a
// proxy's own hit runs past its defence: the block, parry or dodge is our
// game's to decide (PreProcess), told to the owner
// (TandemOutcomes.ReportDefence). A kept one (KeepsProxyHit) runs them all,
// as vanilla's hit on its V. Any other acts on nothing by itself; what the
// owner sends (PlayerHit, NpcEffect) does instead (a tick on our V of what
// that put there is no proxy's hit: TandemOutcomes.TicksOnUs):
// - Damage (DealDamages): never.
// - Effects (PostProcess: the attack's status effects, returned damage):
//   never. A proxy's quick melee put BaseStatusEffect.QuickMeleeStun on
//   our V past its dropped damage (arms-guest, 2026-12-05: a charged blow
//   cut short).
// - Reaction (ProcessHitReaction): on our V only once our V defended it
//   (the block or parry it plays is ours); an undefended one would shake,
//   rumble, let go of a camera or a remote-controlled car
//   (PlayerPuppet.OnHitAnimation) for a hit the owner may not send. On
//   another target (a proxy hit by a proxy) its reaction stays, a look.
enum class ProxyHitStage : std::int32_t { Damage = 0, Reaction = 1, Effects = 2 };
bool RunsProxyHitStage(ProxyHitStage stage, bool onOurV, bool ourVGrabbed, bool defended);

// An NPC's shot that struck a player's car here. Who drives a car owns its
// damage, and each shot hurts it once. The shot's one game: the V's it is
// aimed at (`handedToUs`: NpcShotAt, fired from the proxy), or the NPC's own
// (`npcOwner`) when it was left to nobody (`handedAway`: that game fired it
// for its looks alone). There: dealt to our own car; told to its driver's
// game (VehicleHit) for another's, but not when that game runs the NPC too:
// its own shot, fired for its looks, strikes its own car.
enum class CarShot : std::int32_t { None = 0, Deal = 1, Tell = 2 };
CarShot NpcShotOnCar(std::uint32_t npcOwner, std::uint32_t carOwner, std::uint32_t you,
                     bool handedToUs, bool handedAway);

// ---- Every game: a remote V's status effect worn for real by its puppet (StatusVisuals.reds) ----

// A V's status effects show on its puppet as their look only: a real copy
// would run its gameplay there (damage ticks, stat modifiers) and its hits
// on the puppet would reach that V a second time. But NPCs read some of
// them on their target: a boss's grab marks its victim with
// BaseStatusEffect.NetwatcherGeneral (infinite, VFX only) and grabs again
// while its combat target lacks it (AnimalsBoss_Fists.MeleeGrabSequence's
// Condition.NotStatusEffectTargetNetwatcherGeneral), so at a puppet that
// never wore it the boss grabbed every 1.4 s and did nothing else
// (research §13.208). A record with no gameplay at all, a mark, is worn for
// real, as its V wears it: no stats, stat pools, items or animation
// overrides in its packages, no effector but a visual one
// (`otherEffectors`), no AI data; a record our game lacks never.
bool WornForReal(bool known, std::int32_t stats, std::int32_t statPools, std::int32_t items,
                 std::int32_t otherEffectors, bool aiData);

// ---- Hits between NPCs (docs/architecture/combat.md, "Hits between NPCs") ----

// Who struck a proxy (another game's NPC shown here), as the hit names its
// instigator and source: our V (a turret it controls, a car it drives
// too); an NPC our game runs (its gun, its blade, its grenade or any
// projectile of its, its explosion: the hit's instigator is the NPC); a
// device whose hit was real here (a turret's shot: copies elsewhere draw
// it; a barrel's blast: every game plays its own copy's); a world vehicle
// whose collisions are ours (a car of our world, its driver one of our
// NPCs or nobody: a copy's are its owner's); anyone else (nobody, another
// proxy, a remote V's puppet: their hits are their own game's).
enum class Striker : std::uint8_t {
  Other = 0,
  OurV = 1,
  OurNpc = 2,
  OurDevice = 3,
  OurVehicle = 4
};
// What a hit (or the instigator of an effect) says of who struck, as the
// scripts read it (Combat.reds StrikerOf, ForwardEffect).
struct HitFacts {
  bool instigator{};       // it names one
  bool byOurV{};           // our V (IsPlayer)
  bool byRemoteV{};        // a remote V's puppet
  bool byOurNpc{};         // an NPC our game runs (not a proxy)
  bool vehicleCollision{}; // a vehicle ran into it (its source a vehicle)
  bool vehicleOurs{};      // ...whose collisions are ours (Wheels.reds CollisionOurs)
  bool device{};           // a device's (its source or its instigator)
};
// A vehicle's collision is its driver's V's, else the vehicle's game's
// when ours; a device's hit our V's when our V set it off or controls it,
// a remote V's (theirs), else the device's; then our V, our NPC, others.
Striker StrikerOf(const HitFacts &hit);

// What our game sends the proxy's owner for a hit it measured on that
// proxy (`damage` health points, `instantKill` the Kill flag), whose owner
// applies it to its real NPC (the owner applies damage to its own NPC; the
// attacker's game reports the hit):
//   - our V's: a strike, when it measured damage or killed outright;
//   - our NPC's: the same, as an NPC's strike (kStrikeByNpc), but never on
//     a friend: vanilla drops a hit whose target is friendly to its
//     instigator (DamageSystem's quick exit, final.reds (2.51):177153,
//     GetAttitudeBetween AIA_Friendly, unless the instigator has
//     BaseStatusEffect.DoNotBlockShootingOnFriendlyFire: `friendlyFire`),
//     so two NPCs of one attitude group never hurt each other across games
//     either;
//   - our device's or our vehicle's: the same, a device's strike
//     (kStrikeByDevice) or a vehicle's (kStrikeByVehicle), never on a friend
//     of it (a vehicle's collision may always hurt: vanilla flags it
//     FriendlyFire);
//   - a hit every game plays on its own copy (`everyCopy`: a device's
//     blast or trap, a device's effect ticking, set off where it is, each
//     owner's copy hurting its own NPCs; our V's barrel goes off everywhere
//     from its puppet, Devices.reds TandemDetonate): nothing, ours or a
//     device's;
//   - anyone else's: nothing (one game computes each hit: theirs).
enum class ProxyHitReport : std::uint8_t {
  None = 0,
  OurV = 1,
  OurNpc = 2,
  OurDevice = 3,
  OurVehicle = 4
};
ProxyHitReport ReportOf(Striker striker, bool friendly, bool friendlyFire, float damage,
                        bool instantKill, bool everyCopy);
// A status effect put on a proxy, sent to its owner by who put it (the
// same answers): our V's (NpcEffect, as before), our NPC's, our device's
// (not one every game plays), our vehicle's; anyone else's stays a look.
ProxyHitReport ForwardsEffectOf(Striker striker, bool everyCopy);
// The owner: whether it puts on its NPC a status effect another game's
// striker put on its proxy (`by` its kStrikeBy bits), from its body of that
// striker (`body`; else from nobody). The effect's damage ticks are the
// striker's game's (its strikes); the owner's own deal nothing from a
// proxy, and a device's or a vehicle's copy's are the only ones (that game
// reports none). An NPC's damage over time (`damageOverTime`: the record's
// gameplay tag DoT) with no body of that NPC here is not put on: from
// nobody its ticks would hurt the NPC here too, twice its damage.
bool PutsStrikersEffect(std::uint16_t by, bool body, bool damageOverTime);
// Who struck, as a strike's flags or an effect's `by` name it with its
// `attacker` and `source` (protocol.hpp kStrikeBy): none of the bits, the
// sender's V (no attacker, no source); kStrikeByNpc alone, an NPC of the
// sender's game (`attacker` its id, 0 for one with none, never `npc`
// itself); kStrikeByDevice alone, a device (`source` its entity, no
// attacker); kStrikeByVehicle, a world vehicle (`source` its TrafficId, 0
// for one of no session id, never above 32 bits), with kStrikeByNpc and
// its driver as `attacker` when it has one.
bool StrikerFits(std::uint16_t by, proto::NpcId attacker, std::uint64_t source, proto::NpcId npc);
// The kStrikeBy bits naming a reported striker (ReportOf's or
// ForwardsEffectOf's answer): an NPC's, a device's, a vehicle's (and its
// driver's, `driver`: it has a session id); none for our V's.
std::uint16_t StrikerBy(ProxyHitReport report, bool driver);

// Our NPCs' automatic fire on another game's NPC, merged: one strike per
// attacker and target each kNpcStrikeWindowUs at most (5 a second; a burst
// of rifle fire is 10 to 15 hits a second), the hits of the window summed
// (health, poise) into the last one's shape (its attack, zone, part,
// position), flags joined, the lowest minimum health kept. The first hit of
// a quiet pair goes at once; a lethal or special one (an instant kill, a
// killing blow, a hit left 1 HP, a forced dismemberment) goes at once with
// what waited for its pair; a non-lethal hit and a lethal one never merge.
// A device's or a vehicle's strike merges the same way, per source and
// target (a turret's burst). A V's strike (no kStrikeBy) passes as it is,
// and so does any beyond kNpcStrikePairs pairs held at once. Budget: every pair of a
// gang war (budget_test) under the 256 kbit/s.
inline constexpr std::uint64_t kNpcStrikeWindowUs = 200'000;
inline constexpr std::size_t kNpcStrikePairs = 64;
class NpcStrikeMerger {
public:
  // A strike our NPC made: what to send now, in order (none: held).
  std::vector<proto::NpcStrike> Offer(const proto::NpcStrike &strike, std::uint64_t nowUs);
  // What waited for a window now over, merged, in pair order.
  std::vector<proto::NpcStrike> Due(std::uint64_t nowUs);
  std::size_t Held() const;
  void Clear() { m_pairs.clear(); }

private:
  struct Pair {
    std::uint64_t openUs{};
    bool held{};
    proto::NpcStrike strike;
  };
  // Who struck (its kStrikeBy bits, attacker, source), and its target.
  std::map<std::tuple<std::uint16_t, proto::NpcId, std::uint64_t, proto::NpcId>, Pair> m_pairs;
};
// Two strikes of one attacker on one target as one (`later` its shape).
proto::NpcStrike Merged(const proto::NpcStrike &earlier, const proto::NpcStrike &later);
// A strike that goes at once (InstantKill, KillingBlow, LeaveOneHp, ForceDismember).
bool Special(const proto::NpcStrike &strike);

// The session's rules (proto::Rules).
inline bool FriendlyFire(const proto::Rules &rules) {
  return (rules.flags & proto::kRuleFriendlyFire) != 0;
}

// ---- a V's shot at another V: one pull of the trigger is one hit ----
// (combat.md, "A partner's hit"; the user, 2026-12-27.) The game caps what
// one hit may take from a V at a share of its health, by difficulty; it does
// so per hit, and each pellet of a shotgun is one: a blast at arm's length
// would down a healthy partner. So the pellets of one shot share one cap. An
// enemy's shotgun stays the game's.
class PartnerShots {
public:
  // The attacker's game, as it sends a hit on `victim`: whether it is of the
  // same shot as the last one sent there (kHitSameShot): the same weapon
  // (0: none known) at the same moment of the game's time, which the game
  // itself tells a shot by (`at`, the attack's; 0 or less: unknown).
  bool SameAsLast(proto::PlayerId victim, std::uint64_t weapon, float at);
  // The victim's game, as a hit of `from` arrives (in the order they were
  // sent): the number of its shot, never 0.
  std::uint32_t Arrived(proto::PlayerId from, bool same);
  // What of `damage` lands: the hits of shot `shot` take `cap` together at
  // most (0 or less: no cap). `whole`: an attack whose damage the game sets
  // itself (an explosion's fixed share of V's health) lands whole when it is
  // the shot's first. Shot 0 (no shot): that hit alone.
  float Lands(std::uint32_t shot, float damage, float cap, bool whole);
  // A hit of `from`, of shot `shot`, landed `lands` and leaves an effect of
  // `kind` (Leaves::Burn…) on our V: from here on `from`'s ticks of that kind
  // are that shot's, until none has come for kQuiet. `now`: the game's
  // simulated time, seconds (a tick's own clock: it stops in a pause).
  enum class Leaves : std::uint8_t { None = 0, Burn = 1, Poison = 2, Shock = 3, Bleed = 4 };
  // (The game's effects tick every 0.1 to 2.5 s, 2.51's TweakDB.)
  static constexpr float kQuiet = 3.f;
  void Left(std::uint32_t shot, proto::PlayerId from, Leaves kind, float lands, float now);
  // What of a tick's `damage` lands: the attack that left it, its hits and its
  // ticks take `cap` together at most (one fire blast took 84 % of a healthy
  // partner, 2026-12-27). One nobody is known to have left: that tick alone.
  // (A tick names no attack: one of the same kind and player that starts while
  // a known one runs counts to that one.)
  float Ticks(proto::PlayerId from, Leaves kind, float damage, float cap, float now);
  // Our V went down, or got up: what was left on it is over.
  void Forget();
  void Clear();

private:
  struct Sent {
    std::uint64_t weapon{};
    float at{};
  };
  struct Taken {
    std::uint32_t shot{};
    float damage{};
  };
  std::map<proto::PlayerId, Sent> m_sent;
  std::map<proto::PlayerId, std::uint32_t> m_last;
  struct LeftBy {
    Taken taken;
    float at{}; // its last hit or tick
  };
  std::map<std::pair<proto::PlayerId, Leaves>, LeftBy> m_left;
  std::array<Taken, 32> m_taken{}; // by shot number: the last ones
  std::uint32_t m_shots{};
};

// ---- an enemy a player brought down: who else is paid for it ----
// (progression.md, "XP rules": the user, 2026-12-26: every player who took
// part, not the killer alone.) Each game asks it for its own V when an NPC is
// dead, knocked out or defeated by another player's hand (or by its own V's
// with nobody paid by the game), and pays the level XP and street cred the
// game pays its killer: whole, once per NPC; a bounty's eddies stay the
// killer's. Times are seconds ago, < 0: never.
struct Fallen {
  bool byPlayer{};    // a player brought it down (an NPC's or an accident's end: nothing, as alone)
  bool paid{};        // our V was paid for it already (a defeat, then a kill)
  bool elsewhere{};   // our V is in another world
  float metres{-1.f}; // our V from it (< 0: unknown)
  bool boss{};
  bool fighter{}; // no civilian (kBeside alone asks)
  float share{};  // of its health our V's own hits took, percent
  float hurtAgo{-1.f};
  float effectAgo{-1.f};  // a harmful effect of our V's on it (npcs::EffectIsHit)
  bool sameCar{};         // our V sits in the car of who brought it down
  float foughtAgo{-1.f};  // it had our V for an enemy, detected (NpcEntry::detected)
  float deedAgo{-1.f};    // our V did its part in another enemy (kPartShare, an effect)...
  float deedMetres{-1.f}; // ...that far from this one
  float helpAgo{-1.f};    // our V was reviving somebody, or lay down itself
};
enum class TookPart : std::uint8_t { None = 0, Damage = 1, Effect = 2, Car = 3, Beside = 4 };
inline constexpr float kPartReach = 100.f;   // metres, whatever the part
inline constexpr float kPartShare = 10.f;    // percent of its health...
inline constexpr float kPartBossShare = 5.f; // ...a boss's
inline constexpr float kPartHurtFor = 120.f;
inline constexpr float kPartEffectFor = 60.f;
inline constexpr float kPartBesideReach = 50.f;
// Beside: the same fight, not any near one. It fought our V as well, and our V
// had its hands full there: a part (never a stray bullet) in another enemy
// close to it, or a revive. One that lies down or revives is let go by the
// enemies: longer.
inline constexpr float kPartFoughtFor = 10.f;
inline constexpr float kPartFoughtHelping = 120.f;
inline constexpr float kPartDeedFor = 20.f;
inline constexpr float kPartDeedReach = 30.f;
inline constexpr float kPartHelpFor = 10.f;
// The share of its health that is a part.
float PartShare(bool boss);
TookPart TookPartIn(const Fallen &fallen);
} // namespace tandem::combat
