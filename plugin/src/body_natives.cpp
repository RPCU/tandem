// What a script may ask of a body being built (Body.reds' Entity/Extract;
// not called yet, §13.46): `TandemBody`
// static functions (engine/slots.hpp; docs/research/engine/stealth.md
// §13.46). Declared on the script side in scripts/tandem/BodyNatives.reds:
// keep the two in sync (tools/check-natives.py reads every pair). Called from
// Codeware's Entity/Extract, on the builder's job thread: it touches only the
// component passed, which that builder owns until the entity is attached.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "engine/posestream.hpp"
#include "engine/slots.hpp"

#include "tandem/pillion.hpp"

#include <RED4ext/Scripting/Natives/Generated/ent/IComponent.hpp>
#include <RedLib.hpp>

namespace tandem::plugin {
struct TandemBody : Red::IScriptable {
  // Adds the slot `name`, on `bone` at `offset` from it (no rotation), to a
  // slot component of an entity being built, where GetSlotTransform and the
  // mounting facility find it. "" when done (or it had the slot already),
  // else why not (nothing changed).
  static Red::CString AddSlot(Red::Handle<Red::ent::IComponent> component, Red::CName name,
                              Red::CName bone, Red::Vector4 offset) {
    const engine::BodySlot slot{
        .name = name.hash, .bone = bone.hash, .x = offset.X, .y = offset.Y, .z = offset.Z};
    return Red::CString(engine::AddSlot(component.GetPtr(), slot).c_str());
  }

  // Gives a bike in the world the passenger's seat `name` (its
  // OccupantSlots), like its seat `like` and `offset` from it, in that
  // seat's frame. "" when done (or it has the seat), else why not (nothing
  // changed). TakeSeat: takes it back, nobody in it.
  static Red::CString GiveSeat(Red::Handle<Red::ent::IComponent> component, Red::CName name,
                               Red::CName like, Red::Vector4 offset) {
    return Red::CString(
        engine::GiveSeat(component.GetPtr(), name.hash, like.hash, offset.X, offset.Y, offset.Z)
            .c_str());
  }
  static Red::CString TakeSeat(Red::Handle<Red::ent::IComponent> component, Red::CName name) {
    return Red::CString(engine::TakeSeat(component.GetPtr(), name.hash).c_str());
  }

  // pillion::OfferFor, for the rider's seat of a bike in a session: 0 the
  // game's own answer, 1 the back seat, 2 nothing.
  static std::int32_t PillionOffer(bool bike, bool partnerRides, bool hasBack, bool backFree,
                                   float speed) {
    return static_cast<std::int32_t>(pillion::OfferFor({.inSession = true,
                                                        .bike = bike,
                                                        .driverSeat = true,
                                                        .partnerRides = partnerRides,
                                                        .hasBack = hasBack,
                                                        .backFree = backFree,
                                                        .speed = speed}));
  }
  static bool MayTakeInstead(bool bike, bool driverSeat, bool askedDriverSeat) {
    return pillion::MayTakeInstead(bike, driverSeat, askedDriverSeat);
  }
  // pillion::SeatOffset by the bike's seating template (W 0: no room known).
  static Red::Vector4 PillionOffset(Red::CName family) {
    const char *name = family.ToString();
    const auto at = pillion::SeatOffset(name ? name : "");
    return at ? Red::Vector4(at->x, at->y, at->z, 1.f) : Red::Vector4(0.f, 0.f, 0.f, 0.f);
  }

  // pillion::Holds: whether the body behind a rider holds it.
  static bool PillionHolds(bool sitsBehind, bool gettingOff, float left) {
    return pillion::Holds(sitsBehind, gettingOff, left);
  }
  // Game thread: a player's puppet behind a rider holds it (or, `rider`
  // false, rests its hands), or lets go (engine/posestream.hpp); `seat` W 0: off the bike, at once.
  static void PoseBehindRider(std::uint32_t player, bool holds, bool rider, Red::Vector4 seat) {
    engine::PoseBehindRider(player, holds, rider, seat.W > 0.f, seat.X, seat.Y, seat.Z);
  }

  // The same for our own V.
  static void PoseOwnBehindRider(Red::Handle<Red::ent::Entity> entity, bool holds, bool rider,
                                 Red::Vector4 seat, float look) {
    engine::PoseOwnBehindRider(entity, holds, rider, seat.W > 0.f, seat.X, seat.Y, seat.Z, look);
  }
  // (test) its arms there: 0 hold the rider, 1 the game's clip, 2 not drawn.
  static void PoseOwnBehindArms(std::int32_t mode) { engine::PoseOwnBehindArms(mode); }
  // Our own V's eyes behind a rider, where its head has them (from its own
  // seat: right, forward, up, metres); W: the pose's weight, 0 not held.
  static Red::Vector4 PillionEyes() {
    pillion::Rider rider;
    proto::Vec3 meant;
    const float weight = engine::OwnEyesBehind(rider, meant);
    return Red::Vector4(meant.x, meant.y, meant.z, weight);
  }
  // pillion::EyesFault of the picture taken from `eyes` (as PillionEyes
  // gives them); "" nothing wrong. PillionToRider: how far the rider's body
  // is, `yaw` degrees to the right of straight ahead (pillion::ToRider).
  static Red::CString PillionEyesFault(Red::Vector4 eyes) {
    pillion::Rider rider;
    proto::Vec3 meant;
    if (!(engine::OwnEyesBehind(rider, meant) > 0.f))
      return Red::CString("our V holds nobody");
    return Red::CString(
        std::string(pillion::EyesFault(rider, {eyes.X, eyes.Y, eyes.Z}, meant)).c_str());
  }
  static float PillionToRider(Red::Vector4 eyes, float yaw) {
    pillion::Rider rider;
    proto::Vec3 meant;
    engine::OwnEyesBehind(rider, meant);
    return pillion::ToRider(rider, {eyes.X, eyes.Y, eyes.Z}, yaw * 3.14159265f / 180.f);
  }
  // pillion::FallsWith, Throw: the rider's hard exit takes the one behind.
  static bool PillionFalls(std::int32_t kind, float speed) {
    return kind >= 0 && kind <= static_cast<std::int32_t>(proto::ExitKind::Exploded) &&
           pillion::FallsWith(static_cast<proto::ExitKind>(kind), speed);
  }
  static Red::Vector4 PillionThrow(Red::Vector4 velocity) {
    const auto at = pillion::Throw({velocity.X, velocity.Y, velocity.Z});
    return Red::Vector4(at.x, at.y, at.z, 0.f);
  }

  // Names a slot component that is not attached yet and gives it an id of
  // its own (a Clone of another, to be added to the entity being built).
  // "" when done, else why not (nothing changed).
  static Red::CString RenameSlots(Red::Handle<Red::ent::IComponent> component, Red::CName name,
                                  std::uint64_t id) {
    return Red::CString(engine::Rename(component.GetPtr(), name.hash, id).c_str());
  }

  RTTI_IMPL_TYPEINFO(TandemBody);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace tandem::plugin

RTTI_DEFINE_CLASS(tandem::plugin::TandemBody, "TandemBody", {
  RTTI_METHOD(AddSlot);
  RTTI_METHOD(GiveSeat);
  RTTI_METHOD(TakeSeat);
  RTTI_METHOD(PillionOffer);
  RTTI_METHOD(MayTakeInstead);
  RTTI_METHOD(PillionOffset);
  RTTI_METHOD(PillionHolds);
  RTTI_METHOD(PoseBehindRider);
  RTTI_METHOD(PoseOwnBehindRider);
  RTTI_METHOD(PoseOwnBehindArms);
  RTTI_METHOD(PillionEyes);
  RTTI_METHOD(PillionEyesFault);
  RTTI_METHOD(PillionToRider);
  RTTI_METHOD(PillionFalls);
  RTTI_METHOD(PillionThrow);
  RTTI_METHOD(RenameSlots);
});
