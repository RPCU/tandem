// The engine calls the bench answers (docs/architecture/script-bench.md); any
// other is stubbed by name (bench/stubs.py) and the VM says it was reached.
// Every feature is on unless a test switches it off, and the quest freeze
// holds what it was told, so a test can compare it with the scripts' word.

#include "bench.hpp"

#include "engine/access.hpp"
#include "engine/crowd.hpp"
#include "engine/guards.hpp"
#include "engine/quests.hpp"
#include "engine/vehiclemove.hpp"

#include <RedLib.hpp>

#include <map>
#include <set>
#include <string>

// What the plugin asks the engine for (bench.cpp): the calls answered here
// that change the world are noted too (tools/scripts-solo.py).
extern "C" void bench_noted(const char *symbol);

namespace {
std::set<std::string, std::less<>> &Off() {
  static std::set<std::string, std::less<>> off;
  return off;
}
int g_refusals{}; // DisposeAllowed
bool g_frozen = false;
} // namespace

namespace tandem::plugin::engine {
void FeatureOn(std::string_view feature) {
  if (const auto it = Off().find(feature); it != Off().end())
    Off().erase(it);
}
void FeatureOff(std::string_view feature, std::string_view) { Off().emplace(feature); }
bool FeatureIsOn(std::string_view feature) { return !Off().contains(feature); }
bool FeatureIsOff(std::string_view feature) { return Off().contains(feature); }
std::string FeaturesOff() {
  std::string out;
  for (const auto &feature : Off())
    out += (out.empty() ? "" : ", ") + feature;
  return out;
}
std::string AccessSummary() { return "bench"; }

bool QuestFreezeAvailable() { return FeatureIsOn("quest freeze"); }
bool SetQuestFreeze(bool on) {
  if (!QuestFreezeAvailable())
    return false;
  if (on)
    bench_noted("engine::SetQuestFreeze");
  g_frozen = on;
  return true;
}
int DropQuestFreeze() {
  g_frozen = false;
  return 0;
}
std::uint32_t QuestFreezeHeld() { return 0; }
bool QuestFreezeOverflowed() { return false; }
bool QuestFrozen() { return g_frozen; }
std::string QuestFreezeReport() { return g_frozen ? "on" : "off"; }

// The dispose gate on: a body asked to go goes on the next frame
// (RunDisposals, wheels_natives.cpp, runs as it is: TandemBench.Frame), or
// once its scene has refused it as often as a test says (DisposeAfter).
bool DisposeGateOn() { return true; }
bool DisposeAllowed(void *entity, bool) {
  if (g_refusals <= 0)
    return true;
  static std::map<void *, int> s_refused;
  if (++s_refused[entity] <= g_refusals)
    return false;
  s_refused.erase(entity);
  return true;
}
bool EntityDetached(void *) { return false; }
int MarkIfCrowdAgent(void *) {
  bench_noted("engine::MarkIfCrowdAgent");
  return 0;
}
bool TeleportPending(std::uint64_t) { return false; }
void NoteTeleport(std::uint64_t) { bench_noted("engine::NoteTeleport"); }
int RemoveIfStubbed(void *, bool) {
  bench_noted("engine::RemoveIfStubbed");
  return 0;
}
} // namespace tandem::plugin::engine

namespace bench {
struct TandemBenchEngine : Red::IScriptable {
  static bool Frozen() { return g_frozen; }
  static void Feature(Red::CString name, bool on) {
    if (on)
      tandem::plugin::engine::FeatureOn(name.c_str());
    else
      tandem::plugin::engine::FeatureOff(name.c_str(), "the test's");
  }

  // A body asked to go is there for `frames` more.
  static void DisposeAfter(std::int32_t frames) { g_refusals = frames; }

  RTTI_IMPL_TYPEINFO(TandemBenchEngine);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace bench

RTTI_DEFINE_CLASS(bench::TandemBenchEngine, "TandemBenchEngine", {
  RTTI_METHOD(Frozen);
  RTTI_METHOD(Feature);
  RTTI_METHOD(DisposeAfter);
});
