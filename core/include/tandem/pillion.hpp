#pragma once

// Riding on the back of a partner's bike (docs/architecture/vehicles.md, "On
// the back of a bike"): who is offered the seat behind the rider, where that
// seat is on each kind of bike, and when its passenger comes off. The
// scripts read the world into these values and do what they answer
// (`TandemPillion`, plugin/src/body_natives.cpp, BodyNatives.reds).

#include "tandem/protocol.hpp"

#include <cstdint>
#include <optional>
#include <string_view>

namespace tandem::pillion {
// What a V asking for the driver's seat of a vehicle gets: the game's own
// answer (alone, a car, an empty bike, an NPC's bike); the seat behind the
// partner who sits on it; nothing (never the partner thrown off its bike).
enum class Offer : std::uint8_t { Game = 0, Back = 1, None = 2 };
struct Asked {
  bool inSession{};
  bool bike{};
  bool driverSeat{};   // the seat asked for is the rider's
  bool partnerRides{}; // a partner's puppet holds that seat
  bool hasBack{};      // the bike has our seat (built with it)
  bool backFree{};     // nobody sits in it nor is on the way to it
  float speed{};       // m/s
};
inline constexpr float kBoardSpeed = 1.f; // m/s, as puppets::kSeatMoveStill
Offer OfferFor(const Asked &asked);

// The seat a passenger's puppet takes when it is not where its player says
// (its own bike here has no back seat: a mismatch, the switch off): never the
// rider's, which would hand it the bike.
bool MayTakeInstead(bool bike, bool driverSeat, bool askedDriverSeat);

// The back seat from the rider's, in the frame of the rider's seat slot:
// metres to the right, forward and up. By the bike's seating template
// (VehicleDataPackage.seatingTemplateOverride: its three families). None:
// a bike we do not know has no room we know of.
std::optional<proto::Vec3> SeatOffset(std::string_view seatingTemplate);
} // namespace tandem::pillion
