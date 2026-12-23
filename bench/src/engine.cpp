// The engine calls the bench answers (docs/architecture/script-bench.md); any
// other is stubbed by name (bench/stubs.py) and the VM says it was reached.
// Every feature is on unless a test switches it off, and the quest freeze
// holds what it was told, so a test can compare it with the scripts' word.

#include "bench.hpp"

#include "engine/access.hpp"
#include "engine/quests.hpp"

#include <RedLib.hpp>

#include <set>
#include <string>

namespace {
std::set<std::string, std::less<>> &Off() {
  static std::set<std::string, std::less<>> off;
  return off;
}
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
  g_frozen = on;
  return true;
}
int DropQuestFreeze() {
  g_frozen = false;
  return 0;
}
std::uint32_t QuestFreezeHeld() { return 0; }
bool QuestFreezeOverflowed() { return false; }
std::string QuestFreezeReport() { return g_frozen ? "on" : "off"; }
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

  RTTI_IMPL_TYPEINFO(TandemBenchEngine);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace bench

RTTI_DEFINE_CLASS(bench::TandemBenchEngine, "TandemBenchEngine", {
  RTTI_METHOD(Frozen);
  RTTI_METHOD(Feature);
});
