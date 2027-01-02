// The lifts of our world and who rides them (docs/architecture/devices.md,
// "Riding a lift"; lift_riders.hpp, core tandem/lifts.hpp):
// `TandemLiftNative` static functions, declared on the script side in
// scripts/tandem/LiftNatives.reds: keep the two in sync
// (tools/check-natives.py reads every pair).

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "lift_riders.hpp"

#include "tandem/lifts.hpp"

#include <RED4ext/Scripting/Natives/Generated/Vector4.hpp>
#include <RED4ext/Scripting/Natives/Generated/ent/EntityID.hpp>
#include <RedLib.hpp>

#include <cstdint>

namespace tandem::plugin {
struct TandemLiftNative : Red::IScriptable {
  static Red::DynArray<std::uint32_t> Seen(Red::EntityID lift, float x, float y, float z,
                                           std::int32_t movement) {
    Red::DynArray<std::uint32_t> out;
    for (const auto rider : LiftRiders::Get().Seen(
             lift.hash, {.at = {x, y, z}, .movement = static_cast<lifts::Movement>(movement)}))
      out.PushBack(rider);
    return out;
  }
  static bool Carries(Red::EntityID lift) { return LiftRiders::Get().Carries(lift.hash); }
  static void Forget(Red::EntityID lift) { LiftRiders::Get().Forget(lift.hash); }
  static void Clear() { LiftRiders::Get().Clear(); }
  static bool Rides(std::uint32_t puppet) { return LiftRiders::Get().Rides(puppet); }
  static bool Aboard(Red::EntityID lift) { return LiftRiders::Get().Aboard(lift.hash); }
  static bool Waits(Red::EntityID lift, float waited) {
    return LiftRiders::Get().Waits(lift.hash, waited);
  }
  static std::uint32_t TakeAwaited() { return LiftRiders::Get().TakeAwaited(); }
  static bool Inside(Red::Vector4 cabin, Red::Vector4 at) {
    return lifts::Inside({.at = {cabin.X, cabin.Y, cabin.Z}}, {at.X, at.Y, at.Z});
  }
  static bool Jumped(std::int32_t movement, std::int32_t last, std::int32_t floor) {
    return lifts::Jumped(movement, last, floor);
  }
  static bool OnItsWay(std::int32_t movement) { return lifts::OnItsWay(movement); }

  RTTI_IMPL_TYPEINFO(TandemLiftNative);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace tandem::plugin

RTTI_DEFINE_CLASS(tandem::plugin::TandemLiftNative, "TandemLiftNative", {
  RTTI_METHOD(Seen);
  RTTI_METHOD(Carries);
  RTTI_METHOD(Forget);
  RTTI_METHOD(Clear);
  RTTI_METHOD(Rides);
  RTTI_METHOD(Aboard);
  RTTI_METHOD(Waits);
  RTTI_METHOD(TakeAwaited);
  RTTI_METHOD(Inside);
  RTTI_METHOD(Jumped);
  RTTI_METHOD(OnItsWay);
});
