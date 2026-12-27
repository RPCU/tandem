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
//
// The sky (feature "weather change"; research §13.541): +0x90 the index of
// the state it goes to, +0xA0 its priority (0..7), +0xAC how long the change
// takes, +0xB0 in what (1: game hours, 0: seconds), +0xB8 the state it
// leaves (the same block); +0x8C whether the game's cycle runs; +0x60 the
// environment, which holds how far each state is blended in. Read and put
// with the engine's own functions, as it saves and restores a sky.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "weather.hpp"

#include <RED4ext/Handle.hpp>
#include <RED4ext/ISerializable.hpp>
#include <RED4ext/RTTISystem.hpp>
#include <RED4ext/Scripting/IScriptable.hpp>

#include <windows.h>

#include <algorithm>
#include <cstdint>
#include <format>
#include <string_view>
#include <utility>

namespace tandem::plugin::engine {
namespace {
constexpr auto kFeature = feature::kRainWetness;
constexpr auto kSky = feature::kWeatherChange;

// Address-library hashes (2.51).
constexpr std::uint32_t kIntegrate = 368513926;    // the moisture's and puddles' integration
constexpr std::uint32_t kUpdate = 606740149;       // the weather system's update
constexpr std::uint32_t kGetMoisture = 2502239461; // worldWeatherScriptInterface.GetRainMoisture
constexpr std::uint32_t kGetPuddles = 1647125598;  // worldWeatherScriptInterface.GetRainPuddles

constexpr std::uint32_t kSetByName = 2334794340;   // SetWeather by the state's name (Codeware's)
constexpr std::uint32_t kSetByIndex = 2987664085;  // the same by its index: it refuses nothing
constexpr std::uint32_t kStateAt = 3215794229;     // the state of an index
constexpr std::uint32_t kStateCount = 2214270382;  // how many this game has
constexpr std::uint32_t kGetProgress = 2465669115; // how far a state is blended in (the save's)
constexpr std::uint32_t kSetProgress = 3074629726; // the same, put (the load's)

constexpr std::uint32_t kSystemSize = 0x230;
constexpr std::uint32_t kInterfaceSize = 0x50;
constexpr std::uint32_t kSystem = 0x40; // the interface's weather system
constexpr std::uint32_t kMoisture = 0x100;
constexpr std::uint32_t kPuddles = 0x104;
constexpr std::uint32_t kEnvironment = 0x60;
constexpr std::uint32_t kCycles = 0x8C;
constexpr std::uint32_t kTo = 0x90, kFrom = 0xB8; // the two states' blocks
constexpr std::uint32_t kPriority = 0x10, kBlend = 0x1C, kBlendIn = 0x20;
constexpr std::uint32_t kStateArea = 0xA0, kStateName = 0xC0;
constexpr std::uint32_t kOurPriority = 7; // the engine's highest: Codeware's 100 is cut to it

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

constexpr Code kSkyCode[] = {
    // mov r8d,[rcx+88h] / [rcx+90h]: an area's state, else the one it goes to.
    {kSetByName, 0x31, "448b8188000000eb07448b8190000000", "SetWeather by name"},
    // cmp [rax+0A0h],r15; je; mov rcx,[rax+0C0h]: a state's name, once it has an area.
    {kSetByName, 0x6A, "4c39b8a00000007409488b88c0000000", "SetWeather by name"},
    // mov r15d,[rbp+280h]: the fifth argument, what the blend counts in.
    {kSetByIndex, 0x21, "448bbd80020000", "SetWeather by index"},
    // The block at +0x90 copied whole to +0xB8.
    {kSetByIndex, 0xD0,
     "0f108690000000488bce0f1186b80000000f108ea00000000f118ec8000000f20f1086b0000000"
     "f20f1186d8000000",
     "SetWeather by index"},
    // mov [rsi+90h],ecx; a priority of 7 at most to +0xA0.
    {kSetByIndex, 0x120, "898e90000000b907000000398d880200000f468d88020000898ea0000000",
     "SetWeather by index"},
    // mov rax,[rcx+60h]: the environment; its definition's states at +0x188.
    {kStateAt, 0x15, "488b4160", "a weather state by its index"},
    {kStateAt, 0x70, "418bc048c1e00448038188010000", "a weather state by its index"},
    {kStateCount, 0x06, "488b4160", "the weather states' count"},
    {kStateCount, 0x65, "8b9b94010000", "the weather states' count"},
    // The environment's list of that priority; +0x1C how far an entry is.
    {kGetProgress, 0xA7, "488b4d604c8d4740488bd64803d2488b44d1488b4cd154", "a state's progress"},
    {kGetProgress, 0x109, "f30f10701c", "a state's progress"},
    {kSetProgress, 0x32, "488b4f604803d24c8b4028488b44d1484983c0408b4cd154",
     "a state's progress set"},
    {kSetProgress, 0x5C, "f30f11701c", "a state's progress set"},
};

int Nibble(char c) {
  if (c >= '0' && c <= '9')
    return c - '0';
  if (c >= 'a' && c <= 'f')
    return c - 'a' + 10;
  return -1;
}

// The function behind a jump stub (a lone jmp rel32).
std::uintptr_t Follow(std::uintptr_t entry) { return CodeOf(entry); }

bool CodeMatches(std::string_view feature, const Code &code) {
  const auto base = Follow(FindAddress(feature, code.what, code.hash));
  if (!base)
    return false;
  const auto *at = reinterpret_cast<const std::uint8_t *>(base + code.offset);
  std::size_t i = 0;
  for (const char *p = code.bytes; *p; p += 2, ++i) {
    const int high = Nibble(p[0]), low = p[1] ? Nibble(p[1]) : -1;
    if (high < 0 || low < 0 || at[i] != static_cast<std::uint8_t>(high << 4 | low)) {
      FeatureOff(feature,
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
      ok = CodeMatches(kFeature, code) && ok; // every mismatch named
    if (!ok)
      return false;
    FeatureOn(kFeature);
    log::Info("rain wetness: on (2.51: the weather system +0x{:X} moisture, +0x{:X} puddles)",
              kMoisture, kPuddles);
    return true;
  }();
  return s_on;
}

bool SkyChecked() {
  static const bool s_on = [] {
    bool ok = ClassSizeIs(kSky, "worldRuntimeSystemWeather", kSystemSize);
    ok = ClassSizeIs(kSky, "worldWeatherScriptInterface", kInterfaceSize) && ok;
    ok = PropertyAt(kSky, "worldWeatherState", "name", kStateName) && ok;
    ok = PropertyAt(kSky, "worldWeatherState", "environmentAreaParameters", kStateArea) && ok;
    for (const auto &code : kSkyCode)
      ok = CodeMatches(kSky, code) && ok; // every mismatch named
    if (!ok)
      return false;
    FeatureOn(kSky);
    return true;
  }();
  return s_on;
}

// The weather system behind a script interface, checked by its RTTI class.
std::uint8_t *SystemOf(RED4ext::IScriptable *system, bool checked) {
  if (!system || !checked)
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

using State = RED4ext::Handle<RED4ext::ISerializable>;

template <class T> T At(const std::uint8_t *base, std::uint32_t offset) {
  return *reinterpret_cast<const T *>(base + offset);
}

template <class Fn> Fn Engine(const char *what, std::uint32_t hash) {
  return Find<Fn>(kSky, what, hash);
}

// The system behind the interface, with its environment and states loaded.
std::uint8_t *SkyOf(RED4ext::IScriptable *system) {
  auto *weather = SystemOf(system, SkyChecked());
  return weather && At<void *>(weather, kEnvironment) ? weather : nullptr;
}

std::uint32_t StateCount(std::uint8_t *weather) {
  static const auto count =
      Engine<std::uint32_t (*)(void *)>("the weather states' count", kStateCount);
  return count ? count(weather) : 0;
}

State StateAt(std::uint8_t *weather, std::uint32_t index) {
  static const auto at =
      Engine<void *(*)(void *, State *, std::uint32_t)>("a weather state by its index", kStateAt);
  State state;
  if (at && index < StateCount(weather))
    at(weather, &state, index);
  return state;
}

// A state's name, 0 for one with no area parameters (as SetWeather by name
// reads it: such a state is never set nor blended).
std::uint64_t NameOf(const State &state) {
  const auto *at = reinterpret_cast<const std::uint8_t *>(state.GetPtr());
  return at && At<std::uint64_t>(at, kStateArea) != 0 ? At<std::uint64_t>(at, kStateName) : 0;
}

struct Found {
  std::uint32_t index{};
  State state;
};
bool FindState(std::uint8_t *weather, std::uint64_t name, Found &found) {
  if (name == 0)
    return false;
  const auto count = StateCount(weather);
  for (std::uint32_t i = 0; i < count; ++i) {
    auto state = StateAt(weather, i);
    if (NameOf(state) != name)
      continue;
    found = {.index = i, .state = std::move(state)};
    return true;
  }
  return false;
}
} // namespace

bool CheckWeather() {
  const bool sky = SkyChecked();
  return Checked() && sky;
}

bool ReadSky(RED4ext::IScriptable *system, weather::Sky &sky) {
  auto *weather = SkyOf(system);
  static const auto progress =
      Engine<float (*)(void *, void *, std::uint32_t)>("a state's progress", kGetProgress);
  if (!weather || !progress)
    return false;
  const auto to = StateAt(weather, At<std::uint32_t>(weather, kTo));
  const auto priority = At<std::uint32_t>(weather, kTo + kPriority);
  if (!NameOf(to) || priority > kOurPriority)
    return false;
  sky.to = NameOf(to);
  sky.from = NameOf(StateAt(weather, At<std::uint32_t>(weather, kFrom)));
  sky.blend = weather::BlendSeconds(At<float>(weather, kTo + kBlend),
                                    At<std::uint32_t>(weather, kTo + kBlendIn) == 1);
  sky.progress = std::clamp(progress(weather, to.GetPtr(), priority), 0.f, 1.f);
  return true;
}

bool LaySky(RED4ext::IScriptable *system, const weather::Sky &sky) {
  auto *weather = SkyOf(system);
  static const auto set =
      Engine<void (*)(void *, std::uint32_t, std::uint64_t, float, std::uint32_t, std::uint32_t,
                      bool)>("SetWeather by index", kSetByIndex);
  static const auto put = Engine<void (*)(void *, float, void *, std::uint32_t)>(
      "a state's progress set", kSetProgress);
  Found to, from;
  if (!weather || !set || !put || !FindState(weather, sky.to, to))
    return false;
  // In a change: the state it leaves first, whole, then the one it goes to
  // over the change's time, each put as far as it is. (A state this game has
  // not, to leave: the change's end at once.)
  // Laid anew even where the names agree: ours may count its change in game
  // hours, which a set of our clock moves on or back. The state to leave is
  // left as it is when we laid it and it is all there: no rain starts anew.
  const bool changing = FindState(weather, sky.from, from);
  weather::Sky ours;
  const bool there = ReadSky(system, ours) && ours.to == sky.from && ours.progress > 0.99f &&
                     At<std::uint32_t>(weather, kTo + kPriority) == kOurPriority;
  if (changing && !there)
    set(weather, from.index, 0, 0.f, 0, kOurPriority, true);
  set(weather, to.index, 0, changing ? sky.blend : 0.f, 0, kOurPriority, true);
  if (changing)
    put(weather, 1.f - sky.progress, from.state.GetPtr(), kOurPriority);
  put(weather, changing ? sky.progress : 1.f, to.state.GetPtr(), kOurPriority);
  *(weather + kCycles) = 0;
  return true;
}

bool ReadRainWetness(RED4ext::IScriptable *system, float &moisture, float &puddles) {
  auto *weather = SystemOf(system, Checked());
  if (!weather)
    return false;
  moisture = *reinterpret_cast<const float *>(weather + kMoisture);
  puddles = *reinterpret_cast<const float *>(weather + kPuddles);
  return true;
}

bool SetRainWetness(RED4ext::IScriptable *system, float moisture, float puddles) {
  auto *weather = SystemOf(system, Checked());
  if (!weather)
    return false;
  if (moisture >= 0.f)
    *reinterpret_cast<float *>(weather + kMoisture) = std::min(moisture, 1.f);
  if (puddles >= 0.f)
    *reinterpret_cast<float *>(weather + kPuddles) = std::min(puddles, 1.f);
  return true;
}
} // namespace tandem::plugin::engine
