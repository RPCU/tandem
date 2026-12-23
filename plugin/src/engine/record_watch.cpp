// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "record_watch.hpp"
#include "tandem/records.hpp"

#include <RED4ext/TweakDB.hpp>

#include <algorithm>
#include <chrono>
#include <cstddef>
#include <cstdint>
#include <format>
#include <mutex>
#include <shared_mutex>
#include <string>
#include <vector>

namespace tandem::plugin::engine {
namespace {
constexpr std::size_t kMost = 8;

// The gangers' gun of the crash, and V's own default pistol beside it
// (another gun the same fights read); the scripts add others.
std::vector<std::uint64_t> &Watched() {
  static std::vector<std::uint64_t> s_watched{
      RED4ext::TweakDBID("Items.Preset_Pulsar_Neon").value,
      RED4ext::TweakDBID("Items.Preset_Unity_Default").value,
  };
  return s_watched;
}

std::string NameOf(std::uint64_t id) {
  const auto name = records::NameOf(id);
  return name.empty() ? records::HashOf(id) : std::string(name);
}
} // namespace

int WatchRecord(std::uint64_t id) {
  auto &watched = Watched();
  if (id == 0 || std::find(watched.begin(), watched.end(), id) != watched.end())
    return 0;
  if (watched.size() >= kMost)
    return -1;
  watched.push_back(id);
  log::Info("record watch: {} watched too ({} records)", NameOf(id), watched.size());
  return 1;
}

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
  struct Count {
    std::uint64_t id;
    bool found;
    std::uint32_t strong, weak;
  };
  std::vector<Count> counts;
  {
    std::shared_lock<RED4ext::SharedSpinLock> lock(db->mutex01);
    for (const auto id : Watched()) {
      const auto *handle = db->recordsByID.Get(RED4ext::TweakDBID(id));
      if (!handle || !handle->instance || !handle->refCount) {
        counts.push_back({id, false, 0, 0});
        continue;
      }
      counts.push_back({id, true, handle->refCount->strongRefs, handle->refCount->weakRefs});
    }
  }
  // Named and logged after the records lock is let go.
  std::string line;
  bool dead = false;
  for (const auto &count : counts) {
    if (!count.found) {
      line += std::format(", {}: none", NameOf(count.id));
      continue;
    }
    dead = dead || count.strong == 0;
    line += std::format(", {}: strong {} weak {}", NameOf(count.id), count.strong, count.weak);
  }
  if (dead)
    log::Warn("record watch: a record TweakDB holds has no strong reference left (destroyed){}",
              line);
  else
    log::Info("record watch{}", line);
}
} // namespace tandem::plugin::engine
