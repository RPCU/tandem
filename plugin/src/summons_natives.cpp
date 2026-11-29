// Our summoned car's rules (tandem/summons.hpp; docs/architecture/garage.md):
// `TandemSummonRules` static functions, declared on the script side in
// scripts/tandem/SummonsNatives.reds: keep the two in sync
// (tools/check-natives.py reads every pair). Pure: they only convert and
// call core, any thread may call them.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "tandem/summons.hpp"

#include <RedLib.hpp>

#include <cstdint>

namespace tandem::plugin {
struct TandemSummonRules : Red::IScriptable {
  static float MoveSpeed() { return summons::kMoveSpeed; }
  static float RestSpeed() { return summons::kRestSpeed; }
  // What our car's word is this tick (summons::OursStep), and whether its
  // arrival is still to say after it (ArrivalPending).
  static std::int32_t OursStep(bool saidMoving, bool enRoute, bool arrival, float speed,
                               float still, bool checkDue, float fromSaid) {
    return static_cast<std::int32_t>(
        summons::OursStep(saidMoving, enRoute, arrival, speed, still, checkDue, fromSaid));
  }
  static bool ArrivalPending(bool arrival, std::int32_t step) {
    return summons::ArrivalPending(arrival, static_cast<summons::Step>(step));
  }

  RTTI_IMPL_TYPEINFO(TandemSummonRules);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace tandem::plugin

RTTI_DEFINE_CLASS(tandem::plugin::TandemSummonRules, "TandemSummonRules", {
  RTTI_METHOD(MoveSpeed);
  RTTI_METHOD(RestSpeed);
  RTTI_METHOD(OursStep);
  RTTI_METHOD(ArrivalPending);
});
