// The rain's wetness (weather.hpp; research time.md §13.341, measured on
// 2.51 offline with tools/re, read-only).
//
// worldRuntimeSystemWeather (0x230 bytes): +0x100 the moisture, +0x104 the
// puddles, both 0..1. Its update (hash 606740149, the vtable's slot 37 jumps
// to it) calls the integration (hash 368513926) while its byte +0x84 is
// set, with the frame's time: rain at +0x108 above 0 adds
// rain x speed x |dt| (+0x10C, +0x110), none dries at +0x114, +0x118;
// clamped, stored back at +0x100, +0x104 (its +0x89). The script
// interface's natives GetRainMoisture (2502239461) and GetRainPuddles
// (1647125598) read the system at +0x40, then the values at +0x100 and
// +0x104 blended with a quest's override (+0x120 its weight). The code of
// each is compared with what was measured: any difference turns the
// feature off.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "weather.hpp"

#include <RED4ext/ISerializable.hpp>
#include <RED4ext/RTTISystem.hpp>
#include <RED4ext/Scripting/IScriptable.hpp>

#include <windows.h>

#include <algorithm>
#include <cstdint>
#include <format>

namespace tandem::plugin::engine {
namespace {
constexpr auto kFeature = feature::kRainWetness;

// Address-library hashes (2.51).
constexpr std::uint32_t kIntegrate = 368513926;    // the moisture's and puddles' integration
constexpr std::uint32_t kUpdate = 606740149;       // the weather system's update
constexpr std::uint32_t kGetMoisture = 2502239461; // worldWeatherScriptInterface.GetRainMoisture
constexpr std::uint32_t kGetPuddles = 1647125598;  // worldWeatherScriptInterface.GetRainPuddles

constexpr std::uint32_t kSystemSize = 0x230;
constexpr std::uint32_t kInterfaceSize = 0x50;
constexpr std::uint32_t kSystem = 0x40; // the interface's weather system
constexpr std::uint32_t kMoisture = 0x100;
constexpr std::uint32_t kPuddles = 0x104;

struct Code {
  std::uint32_t hash;
  std::uint32_t offset;
  const char *bytes; // hex, no relative operands
  const char *what;
};

// Measured on 2.51.
constexpr Code kCode[] = {
    // movss xmm2,[rcx+108h]: the rain; movss xmm5,[rcx+100h]: the moisture.
    {kIntegrate, 0x00, "f30f109108010000", "the wetness' integration"},
    {kIntegrate, 0x0E, "f30f10a900010000", "the wetness' integration"},
    // movss [rcx+100h],xmm2; movss [rcx+104h],xmm1: both stored back.
    {kIntegrate, 0x89, "f30f119100010000f30f118904010000", "the wetness' integration"},
    // cmp byte [rdi+84h],0: the update integrates while it is set.
    {kUpdate, 0x9E, "80bf8400000000", "the weather system's update"},
    // mov rax,[rcx+40h]; movss xmm1,[rax+120h]: the system, its override.
    {kGetMoisture, 0x03, "488b4140f30f108820010000", "GetRainMoisture"},
    {kGetPuddles, 0x03, "488b4140f30f108820010000", "GetRainPuddles"},
    // mulss xmm0,[rax+100h] / [rax+104h]: the value itself.
    {kGetMoisture, 0x28, "f30f598000010000", "GetRainMoisture"},
    {kGetPuddles, 0x28, "f30f598004010000", "GetRainPuddles"},
};

int Nibble(char c) {
  if (c >= '0' && c <= '9')
    return c - '0';
  if (c >= 'a' && c <= 'f')
    return c - 'a' + 10;
  return -1;
}

// The function behind a jump stub (a lone jmp rel32).
std::uintptr_t Follow(std::uintptr_t entry) {
  for (int i = 0; i < 4 && entry && *reinterpret_cast<const std::uint8_t *>(entry) == 0xE9; ++i)
    entry += 5 + *reinterpret_cast<const std::int32_t *>(entry + 1);
  return entry;
}

bool CodeMatches(const Code &code) {
  const auto base = Follow(FindAddress(kFeature, code.what, code.hash));
  if (!base)
    return false;
  const auto *at = reinterpret_cast<const std::uint8_t *>(base + code.offset);
  std::size_t i = 0;
  for (const char *p = code.bytes; *p; p += 2, ++i) {
    const int high = Nibble(p[0]), low = p[1] ? Nibble(p[1]) : -1;
    if (high < 0 || low < 0 || at[i] != static_cast<std::uint8_t>(high << 4 | low)) {
      FeatureOff(kFeature,
                 std::format("{} differs from 2.51 at +0x{:X}", code.what, code.offset + i));
      return false;
    }
  }
  return true;
}

bool Checked() {
  static const bool s_on = [] {
    bool ok = ClassSizeIs(kFeature, "worldRuntimeSystemWeather", kSystemSize);
    ok = ClassSizeIs(kFeature, "worldWeatherScriptInterface", kInterfaceSize) && ok;
    for (const auto &code : kCode)
      ok = CodeMatches(code) && ok; // every mismatch named
    if (!ok)
      return false;
    FeatureOn(kFeature);
    log::Info("rain wetness: on (2.51: the weather system +0x{:X} moisture, +0x{:X} puddles)",
              kMoisture, kPuddles);
    return true;
  }();
  return s_on;
}

// The weather system behind a script interface, checked by its RTTI class.
std::uint8_t *SystemOf(RED4ext::IScriptable *system) {
  if (!system || !Checked())
    return nullptr;
  static auto *interfaceClass =
      RED4ext::CRTTISystem::Get()->GetClass("worldWeatherScriptInterface");
  static auto *systemClass = RED4ext::CRTTISystem::Get()->GetClass("worldRuntimeSystemWeather");
  if (!interfaceClass || !systemClass || !system->GetType()->IsA(interfaceClass))
    return nullptr;
  auto *weather = *reinterpret_cast<RED4ext::ISerializable **>(
      reinterpret_cast<std::uint8_t *>(system) + kSystem);
  if (!weather || !InGameImage(*reinterpret_cast<const std::uintptr_t *>(weather)) ||
      weather->GetNativeType() != systemClass)
    return nullptr;
  return reinterpret_cast<std::uint8_t *>(weather);
}
} // namespace

bool CheckWeather() { return Checked(); }

bool ReadRainWetness(RED4ext::IScriptable *system, float &moisture, float &puddles) {
  auto *weather = SystemOf(system);
  if (!weather)
    return false;
  moisture = *reinterpret_cast<const float *>(weather + kMoisture);
  puddles = *reinterpret_cast<const float *>(weather + kPuddles);
  return true;
}

bool SetRainWetness(RED4ext::IScriptable *system, float moisture, float puddles) {
  auto *weather = SystemOf(system);
  if (!weather)
    return false;
  if (moisture >= 0.f)
    *reinterpret_cast<float *>(weather + kMoisture) = std::min(moisture, 1.f);
  if (puddles >= 0.f)
    *reinterpret_cast<float *>(weather + kPuddles) = std::min(puddles, 1.f);
  return true;
}
} // namespace tandem::plugin::engine
