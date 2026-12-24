// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "file_work.hpp"
#include "log.hpp"
#include "ride_record.hpp"

#include "engine/ride_frame.hpp"

#include "tandem/session.hpp"

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <ctime>
#include <format>
#include <fstream>
#include <memory>
#include <mutex>
#include <string>
#include <system_error>
#include <utility>
#include <vector>

namespace tandem::plugin::ride {
namespace {
// One column set for every kind of row (draw, state, local); a column a
// kind has no value for is empty.
constexpr const char *kHeader =
    "kind,player,engine_frame,clock_us,frame_start_us,world_step_ms,frame_step_ms,host_now_us,"
    "delay_us,"
    "target_delay_us,target_us,render_us,newest_us,newest_age_ms,ahead,branch,offset_m,seq,stamp_"
    "us,x,y,z,vx,vy,"
    "vz,speed,cam_along_mm,cam_across_mm,cam_up_mm,dash_px,fwd_speed_assumed,top_share_assumed,"
    "details_step_ms,details_dilation,qi,qj,qk,qr,body_delay_us";

std::mutex g_lock;
std::atomic_bool g_on{false};
std::uint64_t g_endUs{};         // under g_lock
std::filesystem::path g_file;    // under g_lock
std::vector<std::string> g_rows; // under g_lock
std::string g_last;              // under g_lock

const char *NameOf(sync::VehicleTrack::Branch branch) {
  using B = sync::VehicleTrack::Branch;
  switch (branch) {
  case B::First:
    return "first";
  case B::Cubic:
    return "cubic";
  case B::Chord:
    return "chord";
  case B::Along:
    return "along";
  case B::Held:
    return "held";
  case B::None:
    break;
  }
  return "none";
}

float Speed(const proto::Vec3 &v) { return std::hypot(v.x, v.y, v.z); }

// The engine's own step and dilation in the frame's PreBuckets
// (engine::LastFrameDetails): two columns.
std::string Details() {
  float step = 0.f, dilation = 0.f;
  engine::LastFrameDetails(step, dilation);
  return std::format("{:.3f},{:.4f}", step * 1000.0, dilation);
}

std::string Tail(std::uint32_t seq, std::uint64_t stampUs, const proto::Vec3 &at,
                 const proto::Vec3 &v, const proto::Quat &turn) {
  // (the camera and runtime speed columns stay empty)
  return std::format("{},{},{:.4f},{:.4f},{:.4f},{:.4f},{:.4f},{:.4f},{:.4f},,,,,,,{},{:.5f},"
                     "{:.5f},{:.5f},{:.5f}",
                     seq, stampUs, at.x, at.y, at.z, v.x, v.y, v.z, Speed(v), Details(), turn.i,
                     turn.j, turn.k, turn.r);
}

void Add(std::string row) {
  std::scoped_lock lock(g_lock);
  if (g_on.load(std::memory_order_relaxed) && g_rows.size() < 200'000)
    g_rows.push_back(std::move(row));
}

// The record's rows to its file, once its time is up (outside the lock).
void Finish(std::uint64_t clockUs) {
  std::vector<std::string> rows;
  std::filesystem::path file;
  {
    std::scoped_lock lock(g_lock);
    if (!g_on.load() || clockUs < g_endUs)
      return;
    g_on = false;
    rows = std::exchange(g_rows, {});
    file = g_file;
    g_last = file.string();
  }
  // Written by the file thread (file_work.hpp): up to 200k rows, never on
  // the frame that ends the record, under no lock of ours (it may end in
  // Runtime::VehicleOf or NoteEngineFrame). The thread not running (the
  // unload): written here.
  auto shared = std::make_shared<const std::vector<std::string>>(std::move(rows));
  auto write = [shared, file]() {
    const auto &rows = *shared;
    std::error_code ec;
    std::filesystem::create_directories(file.parent_path(), ec);
    std::ofstream out(file, std::ios::trunc);
    out << kHeader << '\n';
    for (const auto &row : rows)
      out << row << '\n';
    if (!out)
      log::Warn("ride record: cannot write {}", log::Shown(file));
    else
      log::Info("ride record: {} rows to {}", rows.size(), log::Shown(file));
  };
  if (!filework::Post(write))
    write();
}
} // namespace

bool Start(float seconds, const std::filesystem::path &directory) {
  if (!(seconds > 0.f))
    return false;
  const auto now = net::NowUs();
  const auto wall = std::time(nullptr);
  std::tm local{};
  localtime_s(&local, &wall);
  char stamp[16]{};
  std::strftime(stamp, sizeof stamp, "%H%M%S", &local);
  std::filesystem::path file = directory / std::format("ride-{}.csv", stamp);
  {
    std::scoped_lock lock(g_lock);
    if (g_on.load())
      return false;
    g_endUs = now + static_cast<std::uint64_t>(std::min(seconds, 60.f) * 1e6f);
    g_file = file;
    g_rows.clear();
    g_on = true;
  }
  log::Info("ride record: {:.1f} s to {}", std::min(seconds, 60.f), log::Shown(file));
  return true;
}

bool On() { return g_on.load(std::memory_order_relaxed); }

std::string LastFile() {
  std::scoped_lock lock(g_lock);
  return g_last;
}

void NoteDraw(const Draw &d) {
  if (!On())
    return;
  const auto &t = d.trace;
  const double age =
      t.newestUs && t.renderUs > t.newestUs
          ? static_cast<double>(t.renderUs - t.newestUs) / 1000.0
          : -static_cast<double>(t.newestUs - std::min(t.newestUs, t.renderUs)) / 1000.0;
  Add(std::format("draw,{},{},{},{},{:.3f},{:.3f},{},{},{},{},{},{},{:.3f},{},{},{:.4f},{},{}",
                  d.player, d.engineFrame, d.clockUs, d.frameUs, engine::LastWorldStep() * 1000.0,
                  static_cast<double>(d.frameStepUs) / 1000.0, d.hostNowUs, d.delayUs,
                  d.targetDelayUs, d.targetUs, t.renderUs, t.newestUs, age, t.ahead,
                  NameOf(t.branch), t.offsetM,
                  Tail(0, 0, d.view.position, d.view.velocity, d.view.orientation), d.bodyDelayUs));
  Poll(d.clockUs);
}

void NoteState(const proto::VehicleState &state, std::uint64_t clockUs, std::uint64_t hostNowUs) {
  if (!On())
    return;
  const double age = hostNowUs > state.timeUs
                         ? static_cast<double>(hostNowUs - state.timeUs) / 1000.0
                         : -static_cast<double>(state.timeUs - hostNowUs) / 1000.0;
  Add(std::format(
      "state,{},,{},,,,{},,,,,,{:.3f},,,,{}", state.player, clockUs, hostNowUs, age,
      Tail(state.seq, state.timeUs, state.position, state.velocity, state.orientation)));
  Poll(clockUs);
}

void NoteLocal(const proto::VehicleState &state, std::uint64_t engineFrame, std::uint64_t clockUs,
               std::uint64_t frameUs, std::uint64_t frameStepUs) {
  if (!On())
    return;
  Add(std::format(
      "local,{},{},{},{},{:.3f},{:.3f},,,,,,,,,,,{}", state.player, engineFrame, clockUs, frameUs,
      engine::LastWorldStep() * 1000.0, static_cast<double>(frameStepUs) / 1000.0,
      Tail(state.seq, state.timeUs, state.position, state.velocity, state.orientation)));
  Poll(clockUs);
}

void NoteSeen(std::uint64_t engineFrame, std::uint64_t clockUs, std::uint64_t frameUs,
              float worldStepS, std::uint64_t frameStepUs, float x, float y, float z, float along,
              float across, float up, double dashPx, float forward, float share) {
  if (!On())
    return;
  Add(std::format("seen,,{},{},{},{:.3f},{:.3f},,,,,,,,,,,,,{:.4f},{:.4f},{:.4f},,,,,"
                  "{:.2f},{:.2f},{:.2f},{:.3f},{:.3f},{:.4f},{}",
                  engineFrame, clockUs, frameUs, worldStepS * 1000.0,
                  static_cast<double>(frameStepUs) / 1000.0, x, y, z, along, across, up, dashPx,
                  forward, share, Details()));
  Poll(clockUs);
}

void Poll(std::uint64_t clockUs) {
  if (On())
    Finish(clockUs);
}
} // namespace tandem::plugin::ride
