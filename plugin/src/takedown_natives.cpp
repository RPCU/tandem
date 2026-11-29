// Takedowns' rules (tandem/takedowns.hpp; docs/architecture/combat.md):
// `TandemTakedownRules` static functions, declared on the script side in
// scripts/tandem/TakedownNatives.reds: keep the two in sync
// (tools/check-natives.py reads every pair). Pure: they only convert and
// call core, any thread may call them.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "tandem/takedowns.hpp"

#include <RedLib.hpp>

#include <cstdint>

namespace tandem::plugin {
struct TandemTakedownRules : Red::IScriptable {
  static Red::CString KindName(std::int32_t kind) {
    return Red::CString(takedowns::KindName(kind).c_str());
  }
  static std::int32_t GuestHold(std::int32_t kind) { return takedowns::GuestHold(kind); }
  static std::int32_t HostHold(std::int32_t kind) { return takedowns::HostHold(kind); }
  static float HostHoldFor(std::int32_t kind) { return takedowns::HostHoldFor(kind); }
  static std::int32_t Early(bool body, bool puppet, bool heldByOther, std::int32_t kind, bool dead,
                            bool defeated, bool unconscious) {
    return takedowns::Early(body, puppet, heldByOther, kind, dead, defeated, unconscious);
  }
  static bool NeedsReach(std::int32_t kind) { return takedowns::NeedsReach(kind); }
  static float Reach() { return takedowns::kReach; }
  static std::int32_t Late(std::int32_t kind, bool finisherHolds, bool dead, bool defeated,
                           bool unconscious, bool held, bool heldByThem) {
    return takedowns::Late(kind, finisherHolds, dead, defeated, unconscious, held, heldByThem);
  }
  static bool NeedsScene(std::int32_t kind) { return takedowns::NeedsScene(kind); }

  RTTI_IMPL_TYPEINFO(TandemTakedownRules);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace tandem::plugin

RTTI_DEFINE_CLASS(tandem::plugin::TandemTakedownRules, "TandemTakedownRules", {
  RTTI_METHOD(KindName);
  RTTI_METHOD(GuestHold);
  RTTI_METHOD(HostHold);
  RTTI_METHOD(HostHoldFor);
  RTTI_METHOD(Early);
  RTTI_METHOD(NeedsReach);
  RTTI_METHOD(Reach);
  RTTI_METHOD(Late);
  RTTI_METHOD(NeedsScene);
});
