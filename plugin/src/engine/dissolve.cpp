// The game's drawn fade of an entity (dissolve.hpp; research story.md
// §13.23). Layout of enteventsSetDissolveVisibility on 2.51 (RTTI, its
// makers 0x142784330, 0x1427AEA7A and 0x1427538B0 read): redEvent's 0x40,
// then +0x40 visible, +0x41 the source (3), +0x42 the kind; 0x48 bytes.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "dissolve.hpp"

#include <RED4ext/RTTISystem.hpp>
#include <RED4ext/Scripting/IScriptable.hpp>

#include <cstdint>
#include <cstring>

namespace tandem::plugin::engine {
namespace {
constexpr auto kFeature = feature::kDissolve;
constexpr const char *kClass = "enteventsSetDissolveVisibility";
constexpr std::uint32_t kSize = 0x48;
constexpr std::uint32_t kVisible = 0x40;
constexpr std::uint32_t kSource = 0x41;
constexpr std::uint32_t kKind = 0x42;
constexpr std::uint8_t kSourceValue = 3;

RED4ext::CClass *Checked() {
  static RED4ext::CClass *s_class = []() -> RED4ext::CClass * {
    auto *rtti = RED4ext::CRTTISystem::Get();
    auto *cls = rtti ? rtti->GetClass(kClass) : nullptr;
    auto *event = rtti ? rtti->GetClass("redEvent") : nullptr;
    if (!ClassSizeIs(kFeature, kClass, kSize) || !cls)
      return nullptr;
    if (!event || event->size != kVisible || !cls->IsA(event)) {
      FeatureOff(kFeature, "enteventsSetDissolveVisibility is not a redEvent of 0x40 bytes");
      return nullptr;
    }
    FeatureOn(kFeature);
    log::Info("dissolve: on (2.51: {} 0x{:X} bytes, +0x{:X} visible, +0x{:X} source, +0x{:X} kind)",
              kClass, kSize, kVisible, kSource, kKind);
    return cls;
  }();
  return s_class;
}
} // namespace

bool CheckDissolve() { return Checked() != nullptr; }

Red::Handle<Red::IScriptable> DissolveEvent(bool visible) {
  auto *cls = Checked();
  if (!cls)
    return {};
  auto *instance = static_cast<Red::IScriptable *>(cls->CreateInstance(true));
  if (!instance)
    return {};
  auto *bytes = reinterpret_cast<std::uint8_t *>(instance);
  bytes[kVisible] = visible ? 1 : 0;
  bytes[kSource] = kSourceValue;
  bytes[kKind] = visible ? 1 : 0;
  return Red::Handle<Red::IScriptable>(instance);
}
} // namespace tandem::plugin::engine
