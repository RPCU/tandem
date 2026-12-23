// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "record_watch.hpp"

#include <RED4ext/TweakDB.hpp>

#include <chrono>
#include <cstdint>
#include <format>
#include <mutex>
#include <shared_mutex>
#include <string>

namespace tandem::plugin::engine {
namespace {
struct Watched {
  const char *name;
  RED4ext::TweakDBID id;
};

// The gangers' gun of the crash, and V's own default pistol beside it
// (another gun the same fights read).
const Watched kWatched[] = {
    {"Items.Preset_Pulsar_Neon", RED4ext::TweakDBID("Items.Preset_Pulsar_Neon")},
    {"Items.Preset_Unity_Default", RED4ext::TweakDBID("Items.Preset_Unity_Default")},
};
} // namespace

void WatchRecordCounts(bool test) {
  if (!test)
    return;
  static auto s_next = std::chrono::steady_clock::time_point{};
  const auto now = std::chrono::steady_clock::now();
  if (now < s_next)
    return;
  s_next = now + std::chrono::seconds(1);
  auto *db = RED4ext::TweakDB::Get();
  if (!db)
    return;
  std::string line;
  bool dead = false;
  {
    std::shared_lock<RED4ext::SharedSpinLock> lock(db->mutex01);
    for (const auto &watched : kWatched) {
      const auto *handle = db->recordsByID.Get(watched.id);
      if (!handle || !handle->instance || !handle->refCount) {
        line += std::format(", {}: none", watched.name);
        continue;
      }
      const std::uint32_t strong = handle->refCount->strongRefs;
      const std::uint32_t weak = handle->refCount->weakRefs;
      dead = dead || strong == 0;
      line += std::format(", {}: strong {} weak {}", watched.name, strong, weak);
    }
  }
  // Logged after the records lock is let go.
  if (dead)
    log::Warn("record watch: a record TweakDB holds has no strong reference left (destroyed){}",
              line);
  else
    log::Info("record watch{}", line);
}
} // namespace tandem::plugin::engine
