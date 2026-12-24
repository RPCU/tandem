#pragma once

// Time bubbles (docs/architecture/time.md, slowed and stopped time).
//
// In single player a Sandevistan, a Kerenzikov, a slow-motion perk or the
// scanner slows the whole world. In a shared world the whole world would
// slow for every player, so instead the NPCs around the V using it are
// slowed, for everyone, by the factor the ability asks for: that V's
// bubble. The host applies it to its real NPCs (per-entity time dilation,
// the one vanilla gives a single NPC); each guest applies the same factors
// to its proxies so they animate at the speed they move. Everything
// outside every bubble, and every V, keeps normal speed.
//
// The rules, in one place so every game agrees:
// - one bubble per V whose ability is on (scale < 1); it holds the NPCs
//   within kRadius of that V;
// - membership is sticky: an NPC that was in a bubble stays in it until
//   the bubble ends, wherever it goes (no NPC speeding up as it crosses an
//   edge); an NPC that comes within reach joins;
// - an NPC in several bubbles takes the strongest one: the smallest factor,
//   never the product;
// - a bubble ends when its V's ability does (or that player leaves): all
//   its NPCs go back together, except those still in another bubble, which
//   take that one's factor;
// - an NPC that is no longer listed (gone, dead) is released;
// - a bubble slows the other Vs inside it too (PlayerFactor): each V's own
//   game slows its V by the strongest bubble around it that is not its
//   own, divided by its own ability's factor. A V with no ability is as
//   slow as the NPCs and sees the bubble's owner move fast; one whose own
//   ability matches or beats the bubble is not slowed and stands in it on
//   an equal footing; a weaker one is slowed by the ratio. Not sticky: a
//   V that walks out is free again, kMargin past the edge;
// - such a V's game slows its whole world with it (SlowFor): the street's
//   cars it runs and its own car have no time of their own, and beside
//   slowed ones they raced past (the user, 2026-12-24: who scans slows
//   everybody in the bubble alike, the partner in the car too);
// - a bubble lasts only while its V's game is heard (BubbleWatch): a game
//   that crashed, hangs, loads or lost its link while its V scanned leaves
//   nobody slowed.

#include "tandem/protocol.hpp"

#include <cstddef>
#include <map>
#include <set>
#include <span>
#include <vector>

namespace tandem::sync {
class TimeBubbles {
public:
  // Metres around the V, on the ground plane: everything its player can
  // see or fight. In single player the whole world slows; here it is every
  // NPC a game shows (the host shares those within 60 m of its V), with
  // room for players some way apart.
  static constexpr float kRadius = 150.f;
  // A V already slowed by a bubble stays in it this much farther out, so
  // one walking along its edge does not flicker between two speeds.
  static constexpr float kMargin = 15.f;
  // The slowest a bubble makes anything: the scanner's own world is at
  // 0.03 (timeSystem.focusModeTimeDilation, 2.51), and the others in it are
  // as slow; never a stop.
  static constexpr float kSlowest = 0.02f;
  // The speed of the others' Vs and worlds in a V's scanner bubble. 0: the
  // scanner's own (the user, 2026-12-24: "like other"). Another value here
  // (0.3, say) is the whole of a change of mind; the people stay as slow as
  // the scanner's world.
  static constexpr float kOthersInScan = 0.f;

  struct Owner {
    proto::PlayerId player{};
    float scale{1.f}; // the world speed its ability asks for (< 1: a bubble)
    proto::Vec3 position;
    bool scan{}; // its scanner's alone (no implant, no perk): kOthersInScan
  };
  struct Npc {
    proto::NpcId npc{};
    proto::Vec3 position;
  };
  // An NPC's new speed: its factor, or 1 when it is out of every bubble.
  struct Change {
    proto::NpcId npc{};
    float factor{1.f};
    friend bool operator==(const Change &, const Change &) = default;
  };

  // The Vs with an ability on now and every NPC there is: the NPCs whose
  // speed changed since the last update.
  std::vector<Change> Update(std::span<const Owner> owners, std::span<const Npc> npcs);
  // Every bubble ends (the session is over): the NPCs to give back.
  std::vector<Change> Clear();

  float FactorOf(proto::NpcId npc) const;
  // How much a V is slowed by the others' bubbles (1: not at all): `own` is
  // the world speed its own ability asks for (1: none), `owners` every V
  // with a bubble now (itself too, ignored), `inside` whether it was slowed
  // at the last ask (the edge's margin).
  // A shot fired on the host reaches the guest `lagUs` later (its stamp
  // against the host clock now). The guest's projectile is run faster for a
  // moment, so it then flies where the host's timeline has it: `factor` x
  // `boost` for `seconds`, then `factor`. No boost for a lag under 5 ms or
  // over 1 s (a stale shot is fired as it comes).
  struct CatchUp {
    float boost{1.f};
    float seconds{};
    friend bool operator==(const CatchUp &, const CatchUp &) = default;
  };
  static CatchUp ShotCatchUp(std::uint64_t firedUs, std::uint64_t nowUs);
  static float PlayerFactor(proto::PlayerId player, float own, const proto::Vec3 &position,
                            std::span<const Owner> owners, bool inside = false);
  // Whose bubble that is (the strongest other one within reach; the nearest
  // of equals), when it slows the V at all (PlayerFactor under 1); else 0.
  // The partner's cue names that player (time.md, "a cue while slowed").
  static proto::PlayerId SlowedBy(proto::PlayerId player, float own, const proto::Vec3 &position,
                                  std::span<const Owner> owners, bool inside = false);
  // Our V, and what its game may slow.
  struct Us {
    proto::PlayerId player{};
    float own{1.f}; // the world speed its own ability asks for (1: none)
    proto::Vec3 position;
    bool inside{};  // slowed at the last ask (the edge's margin)
    bool mounted{}; // in a vehicle
    // Dead, in a remote view (a camera, a turret or a car it acts through),
    // in a scene (its lines and its clock are the story's), or in another
    // world (a braindance): never slowed.
    bool apart{};
    bool worldKept{}; // the host with time_host = bubble: its world never slows
  };
  // How the others' bubbles slow us (1: not): `world`, our game's whole
  // world, our V in it; or `self`, our V alone, when its own ability already
  // slows our world (the ratio, PlayerFactor) or our world is kept. Never
  // both. In a vehicle never our V alone: its car would go on without it.
  struct Slowing {
    float world{1.f}, self{1.f};
    proto::PlayerId by{}; // whose bubble (SlowedBy), 0: none
    friend bool operator==(const Slowing &, const Slowing &) = default;
  };
  static Slowing SlowFor(const Us &us, std::span<const Owner> owners);
  // The world speed a V's abilities ask for as a bubble (and as the `own`
  // of PlayerFactor): `scale` when any of them makes one
  // (proto::kTimeBubbleAbilities: the scanner too), else 1. Every game
  // computes its own V's and the others' through it, so a V's scanner
  // counts as its own ability on the host and on a guest alike.
  static float BubbleScale(std::uint8_t abilities, float scale);
  // A slow motion no reason we know of explains (another mod's: the time
  // system cannot say whose): the world speed to share as a bubble, else
  // 1. `global` is our game's whole factor now, `explained` the smallest
  // factor of the reasons tandem follows that are active (1: none), and
  // `local` whether a dilation that stays local is on (melee hit stop,
  // deflect, a menu's, a ride's skip, our V slowed by another V's bubble):
  // then nothing is added. A speed-up is never a bubble.
  static float UnexplainedSlow(float global, float explained, bool local);
  // The same while the game hides its HUD (a menu, a scene, our V downed,
  // a loading screen's end), when the game slows the world for reasons
  // scripts cannot name (0.05 as a loading screen ends): only a mod's slow
  // motion already shared before (`shared`, the factor we were sending; 1:
  // none) and still at that factor is shared on; any other is local.
  static float CoveredSlow(float unexplained, float shared);
  std::size_t MembersOf(proto::PlayerId owner) const;
  std::size_t Bubbles() const { return m_bubbles.size(); }

private:
  struct Bubble {
    float scale{1.f};
    std::set<proto::NpcId> members;
  };
  std::map<proto::PlayerId, Bubble> m_bubbles;
  std::map<proto::NpcId, float> m_factors; // the NPCs slowed now (factor < 1)
};

// Whose bubbles still hold. An ability's end is said once (TimeEffect); a
// game that crashed, hangs, loads or lost its link says nothing, and a
// partner would stand in slow time until the connection's timeout, or for
// good. So a bubble holds while new states of its V keep coming (5 a second
// at least, from its game's own tick): kQuietSeconds of our running world
// with none, and it is off here until the V is heard again. Counted in our
// ticks' real time, each step capped: a pause menu (nobody ticks, nobody is
// heard) and a hitch of ours end nothing. The same without its sign of life
// (TimeEffect::beat, every 2 s while it is on): kUnsaidSeconds with none, its
// V heard all along, and its end was never told. A scan that goes on is never
// cut short, however long it lasts (the game sets no limit to one).
class BubbleWatch {
public:
  static constexpr float kQuietSeconds = 1.f;
  static constexpr float kUnsaidSeconds = 5.f;
  static constexpr float kMaxStep = 0.25f;
  struct Heard {
    proto::PlayerId player{};
    std::uint64_t newestUs{}; // its V's newest state (its stamp; 0: none yet)
    bool away{};              // its V is dead, downed or in another world: no bubble
    std::uint8_t beat{};      // its newest sign of life (TimeEffect::beat)
  };
  // The players of `owners` whose bubble holds now; `step`: real seconds
  // since the last ask.
  std::vector<proto::PlayerId> Live(float step, std::span<const Heard> owners);
  // Those given up since the last call (each once until heard again): logged.
  std::vector<proto::PlayerId> TakeQuiet();
  // The same, with no sign of life for kUnsaidSeconds.
  std::vector<proto::PlayerId> TakeUnsaid();
  void Clear();

private:
  struct Owner {
    std::uint64_t newestUs{};
    std::uint8_t beat{};
    float quiet{}, unsaid{};
    bool quietSaid{}, unsaidSaid{};
  };
  std::map<proto::PlayerId, Owner> m_owners;
  std::vector<proto::PlayerId> m_quiet, m_unsaid;
};
} // namespace tandem::sync
