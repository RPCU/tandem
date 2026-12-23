#include "tandem/pillion.hpp"

namespace tandem::pillion {
Offer OfferFor(const Asked &asked) {
  if (!asked.inSession || !asked.bike || !asked.driverSeat || !asked.partnerRides)
    return Offer::Game;
  if (!asked.hasBack || !asked.backFree || !(asked.speed < kBoardSpeed))
    return Offer::None;
  return Offer::Back;
}

bool MayTakeInstead(bool bike, bool driverSeat, bool askedDriverSeat) {
  return !bike || !driverSeat || askedDriverSeat;
}

std::optional<proto::Vec3> SeatOffset(std::string_view seatingTemplate) {
  if (seatingTemplate == "sportbike1_vehicle")
    return proto::Vec3{0.f, -0.40f, 0.08f};
  if (seatingTemplate == "sportbike2_vehicle")
    return proto::Vec3{0.f, -0.40f, 0.05f};
  if (seatingTemplate == "sportbike3_vehicle")
    return proto::Vec3{0.f, -0.40f, 0.05f};
  return std::nullopt;
}
} // namespace tandem::pillion
