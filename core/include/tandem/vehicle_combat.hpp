#pragma once

// Vehicle combat (docs/architecture/vehicle-combat.md): the rules every game
// applies the same way, kept out of the engine glue so they are tested
// alone. Damage states and when a copy blows up, the gunner seat of a
// vehicle (first come, first served, freed when someone goes), how a V left
// a vehicle, a car running into an NPC, and two players' cars touching.

#include "tandem/protocol.hpp"

#include <array>
#include <cstdint>
#include <map>
#include <optional>
#include <span>
#include <string_view>
#include <vector>

namespace tandem::vehiclecombat {
// ---- damage ----

// The destruction grid (VehicleGridDestructionEvent.state: 16 cells, each
// 0..1) in bytes of 1/255, and back.
std::array<std::uint8_t, proto::kDamageGrid> PackGrid(std::span<const float> cells);
float GridCell(const std::array<std::uint8_t, proto::kDamageGrid> &grid, std::size_t cell);

// `incoming` is newer than `kept` (the same vehicle's): its revision is
// later, counting round the 32-bit wrap; a player's car's revision 1 is
// always newer (its game started again).
bool Supersedes(const proto::VehicleDamage &kept, const proto::VehicleDamage &incoming);

// ---- the destruction grid ----

// The engine keeps a body's dents as points, two layers (the body, the
// roof) of 15 each (3 across, 5 along: row 0 the back, row 4 the front),
// each 0..1: how far its point is pushed in (`SetDestructionGridPointValues`
// sets one layer's 15; the middle column's three inner points, 4, 7 and 10,
// move nothing). What it reports (`VehicleGridDestructionEvent.state`, the
// grid every game is told: proto::VehicleDamage::grid) is 16 cells, 8 per
// layer: each the area a unit cell lost to its four corner points' moves
// (research vehicles.md §13.330: 2.51's 0x1426D26D0, the same on 2.50).
// Cells are not points: a copy given the cells as its points was dented
// somewhere else than its owner's (a crushed front, cells 6 and 7, pushed
// the copy's left side in), and what it then reported was never its
// owner's word.
inline constexpr std::size_t kGridLayerPoints = 15;
inline constexpr std::size_t kGridPoints = 2 * kGridLayerPoints;
// The cells the engine reports for these points (kGridPoints of them; a
// shorter span's missing points are 0), as it computes them.
std::array<float, proto::kDamageGrid> GridCells(std::span<const float> points);
// Points that give these cells closely (found by descent from an undented
// body, so few and small moves; within 0.05 of each cell over random dents,
// tests/vehicle_combat_test.cpp): what a copy's layers are set to. About
// half a millisecond: once per set, not per frame.
std::array<float, kGridPoints> GridPoints(const std::array<std::uint8_t, proto::kDamageGrid> &grid);
// A grid's stamp: two grids of one stamp are the same (a copy's body is set
// again only when its owner's changed).
std::uint32_t GridStamp(const std::array<std::uint8_t, proto::kDamageGrid> &grid);

// ---- dents ----

// How far the dents the game reports on a body (VehicleGridDestructionEvent
// state, 16 cells of 0..1) are from what a copy set to a known grid reports
// (GridCells of its GridPoints): the largest difference.
float GridApart(const std::array<std::uint8_t, proto::kDamageGrid> &grid,
                std::span<const float> cells);
// What a game does with a dent (or a `part` lost) it saw on a vehicle body
// (traffic.md, "Dents"): ours to say (`ours`: our car, a shared vehicle we
// run); another game's (`shared`: a player's car copy, a street vehicle's
// proxy) dented here more than kDentApart away from its owner's word: put
// back to it kDentWait later (the owner's word on the same contact may come
// first); a part it lost here stays lost (nothing puts one back: said);
// else nothing (a vehicle nobody shares, a dent the owner said).
inline constexpr float kDentApart = 0.02f;
inline constexpr float kDentWait = 1.f;
enum class Dent : std::uint8_t { Ignore = 0, SayGrid = 1, SayPart = 2, PutBack = 3, LostHere = 4 };
Dent DentStep(bool shared, bool ours, bool part, float apart);

// ---- windows ----

// The bit of VehicleDamage.windows a pane of glass is said by, from its
// component's name (a VehicleDestructibleGlass record's Component): the
// six of vehicleQuestWindowDestruction (window_f 0, window_fl 1, window_fr
// 2, window_bl 3, window_br 4, window_b 5), a variant of one (`window_bl_02_01`)
// that one's bit; -1 for any other.
int WindowBit(std::string_view component);

// ---- our car's bodies ----

// Our car has one name in a session (the car of our player), whichever car
// our V drives: what our game says of it (its dents, the parts it lost) is
// one body's. Each body's is kept apart, so a car V takes next is not said
// with the dents and the lost doors of the one V left (the copy of a new car
// stood without the old one's hood on the other games), and a car V comes
// back to is said as it was left.
inline constexpr std::size_t kMaxOwnBodies = 32;
class OwnBodies {
public:
  // Our car is `body` now (an entity id, never 0), `said` what we say of
  // the body it was until now: kept for that one. What we say of `body`:
  // as it was kept, else nothing (whole; only `vehicle` is `said`'s).
  proto::VehicleDamage Swap(std::uint64_t body, const proto::VehicleDamage &said);
  std::uint64_t Body() const { return m_body; }
  // A new session: nothing kept, no body.
  void Clear();

private:
  std::uint64_t m_body{};
  std::map<std::uint64_t, proto::VehicleDamage> m_kept;
};

// When our bodies blew up, on our own clock (net::NowUs), kept across
// sessions. A wreck said again (a new session, where our car is named and
// said anew) keeps its explosion's moment, put on the session's clock by
// its sender (a moment before it, a wreck to the others); one never seen
// blowing up is said as none (0): a wreck, never a fresh blast. Until
// 2026-12-22 a rejoin said our wreck with explodedUs = now.
class Explosions {
public:
  // explodedUs to say, on our clock (0: none, or not seen), of `body` (an
  // entity id; 0: unknown) that is `destroyed` now. `wasIntact`: this
  // session's last word on that vehicle said it whole (no word: false).
  std::uint64_t Note(std::uint64_t body, bool destroyed, bool wasIntact, std::uint64_t nowUs);

private:
  std::map<std::uint64_t, std::uint64_t> m_at; // body: when (0: blown up unseen)
};

// What a copy does on hearing a damage state, given what it had before
// (nothing: it never heard of this vehicle). A destruction heard within
// kFreshExplosionUs of its explosion is played (the game's own blast, fire,
// sound, parts flying); one heard later (a late joiner, a resync, a copy
// spawned after) is a wreck put there, never blown up again.
inline constexpr std::uint64_t kFreshExplosionUs = 3'000'000;
enum class Destruction { None, Explode, Wreck };
Destruction OnArrival(const proto::VehicleDamage &incoming,
                      const std::optional<proto::VehicleDamage> &before, std::uint64_t hostNowUs);

// A hit applied to a damage state by its owner, with the vehicle's maximum
// health in points: health down (a wreck at none, then nothing more), a tyre
// flat, a window broken. The game applies hits with its own pools; this is
// the rule of record (the mock player's vehicles, the tests).
proto::VehicleDamage Apply(proto::VehicleDamage state, const proto::VehicleHit &hit,
                           float maxHealth, std::uint64_t hostNowUs);

// ---- exits ----

// How a V left a vehicle, from the game's exit state that ran (at most one
// is true) and what it left: a collision exit is a bike's knock-off on a
// bike, a crash ejection in a car; any exit while the vehicle is destroyed
// is an explosion's.
struct ExitSeen {
  bool speed{};     // SpeedExitingEvents: jumped out on the move
  bool collision{}; // CollisionExitingEvents
  bool death{};     // DeathExitingEvents
  bool forced{};    // another ImmediateExitWithForceEvents
  bool bike{};
  bool destroyed{}; // the vehicle is a wreck
};
proto::ExitKind Classify(const ExitSeen &seen);

// A vehicle left this fast rolls on with nobody at the wheel: its game keeps
// sending its state until it is slower than kRestSpeed, or kRollUs is over
// (30 s: at 12 s a car still rolling downhill was said at rest, stopped dead
// on the others' games while it rolled on, a51c22's review, 2026-12-24).
inline constexpr float kRollSpeed = 2.f;
inline constexpr float kRestSpeed = 0.5f;
inline constexpr std::uint64_t kRollUs = 30'000'000;
bool Rolls(proto::ExitKind kind, float speed, bool driver);

// ---- running into NPCs ----

// The game's own thresholds (final.reds ProcessVehicleHit, AIGeneralSettings
// defaults): a car this fast relative to the NPC kills it outright, a
// crowd NPC or a civilian already at the lower one; a knock-down from
// kKnockdownSpeed (tandem's, to check in game).
inline constexpr float kKillSpeed = 25.f;
inline constexpr float kCrowdKillSpeed = 20.f;
inline constexpr float kKnockdownSpeed = 4.f;
std::uint8_t RamFlags(float relativeSpeed, bool crowd);
// Whose game decides what a vehicle runs into: its driver's. Ours when our V
// is at its wheel (our car, or a partner's copy our game drives by its
// owner's word, garage.md); with nobody of ours at the wheel, ours only when
// it is no copy and no partner drives it (our car parked or rolling on, a
// vehicle of our world). A copy we do not drive is its driver's game's; our
// own car a partner drives is that partner's.
bool CollisionOurs(bool copy, bool weDrive, bool partnerDrives);

// ---- two players' cars ----

// Each driver's game runs its own car's side of a contact with the other's
// copy, and sends the push its car gave. The other game applies what it did
// not feel itself: a push is held kWindowUs, and our own car's contacts with
// the sender's copy within kWindowUs of it count against it (the copy is
// drawn a little in the past, so our side of the contact may come just before
// or just after theirs, and weaker: the sender's car has slowed on it by
// then). The rest, if kLeast or more, is given kSettleUs after our last
// contact. One push per contact, never more than it was.
class BumpLedger {
public:
  static constexpr std::uint64_t kWindowUs = 400'000;
  static constexpr std::uint64_t kStaleUs = 1'500'000;
  static constexpr float kMaxImpulse = 25.f; // m/s: a push bigger than this is a bug
  static constexpr std::uint64_t kSettleUs = 100'000;
  static constexpr float kLeast = 1.f; // m/s

  struct Push {
    proto::PlayerId from{};
    proto::Vec3 impulse;
    proto::Vec3 position;
  };

  // Our car touched `other`'s car (its copy here) at `atUs` (host clock) and
  // was pushed by `strength` (m/s; not known: as hard as any).
  void Contact(proto::PlayerId other, std::uint64_t atUs, float strength = kMaxImpulse);
  // ... and its own speed changed by `change` then: what it really took. The
  // engine's figure is far off both ways (0.91 of a push of 4.4, and none told
  // where the push told was then given on top: pair-cars-ram, 2026-12-29), so
  // the larger of the two sums counts.
  void Jolted(proto::PlayerId other, std::uint64_t atUs, float change);
  // `bump.player`'s car says it gave ours `bump.impulse` (held until due).
  void Receive(const proto::VehicleBump &bump, std::uint64_t nowUs);
  // The pushes to give our car now: held long enough, not felt here, not
  // too old (behind a loading screen), clamped to kMaxImpulse.
  std::vector<Push> Due(std::uint64_t nowUs);
  void Forget(proto::PlayerId player);
  void Clear();
  std::size_t Held() const { return m_held.size(); }

private:
  struct Touch {
    std::uint64_t atUs{};
    float strength{};
    bool own{}; // by our car's own speed (Jolted)
  };
  void Keep(proto::PlayerId other, const Touch &touch);
  std::map<proto::PlayerId, std::vector<Touch>> m_touches; // the newest 8 each
  std::vector<proto::VehicleBump> m_held;
  // Felt here: our contacts within the window of this bump's, together, and
  // when the last was (0: none).
  Touch Felt(const proto::VehicleBump &bump) const;
};

// ---- the gunner seat ----

// A vehicle owner's side of its gunner seats: the first V to ask has the
// seat, a second is refused (it hears who has it), the one holding it can
// leave, and a V holds at most one seat. Never the vehicle's own driver.
class Turrets {
public:
  // `request.player` asks for, or leaves, a seat of one of our vehicles.
  // Returns the seats whose holder changed (each to say to everyone).
  std::vector<proto::Gunner> Ask(const proto::GunnerRequest &request);
  // `player` is gone: every seat it held is free.
  std::vector<proto::Gunner> Release(proto::PlayerId player);
  // The vehicle's seat is free again (our game could not seat them, the
  // vehicle went); nullopt when nobody held it.
  std::optional<proto::Gunner> Free(proto::VehicleRef vehicle);
  // Another game's word on a seat (the host freed it when the gunner left).
  void Set(const proto::Gunner &gunner);
  const std::map<proto::VehicleRef, proto::Gunner> &Seats() const { return m_seats; }
  void Clear() { m_seats.clear(); }

private:
  proto::Gunner Change(proto::VehicleRef vehicle, proto::PlayerId gunner, std::uint64_t seat);
  std::map<proto::VehicleRef, proto::Gunner> m_seats;
  std::uint32_t m_revision{};
};
// ---- quickhacks from a seat ----

// Our V rides with a partner (vehicle-combat.md, "Quickhacks from the
// passenger's seat"): `seated` in a vehicle, not at its wheel (`driving`),
// that another player drives (`driver`, 0: none) or whose body here is a
// player's copy (`owner`, 0: none; its driver may have got out). A car's
// seat or a bike's. While it does,
// the vehicle it rides is no quickhack target.
bool RidesWithPartner(bool session, bool seated, bool driving, proto::PlayerId driver,
                      proto::PlayerId owner);

// The scanner's target while our V rides with a partner, or looks through its
// optics (remote-views.md), each time the game asks what the look finds. `found`: it finds
// something that is not the vehicle we ride. `panel`: the quickhack panel is open on a target,
// `there`: that target is still here and up, `metres` from our V (from the partner's eyes), `lost`:
// seconds since the look left it. The panel's target stays chosen over a pillar of our own car or a
// gap in the look: the view is never turned, and another target found takes its place at once, as
// on foot.
inline constexpr float kSeatHoldSeconds = 1.5f;
inline constexpr float kSeatHoldMetres = 100.f; // the game's vehicle quickhacks' own range
enum class SeatTarget : std::uint8_t { AsFound = 0, Keep = 1, None = 2 };
SeatTarget SeatTargetOf(bool found, bool panel, bool there, float metres, float lost);
} // namespace tandem::vehiclecombat
