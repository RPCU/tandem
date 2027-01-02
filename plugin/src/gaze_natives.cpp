// Our own look through another's eyes (docs/architecture/remote-views.md, "Our
// own look through their eyes"): tandem/gaze.hpp for scripts/tandem/Gaze.reds.
// `TandemGazeRules` static functions, declared on the script side in
// scripts/tandem/GazeNatives.reds: keep the two in sync (tools/check-natives.py
// reads every pair). One look, as one picture is on the screen. `Input` may come
// from any thread, the rest from the script tick.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "tandem/gaze.hpp"

#include <RedLib.hpp>

#include <chrono>
#include <cstdint>
#include <mutex>

namespace tandem::plugin {
// Where the picture is taken from, and how far it is turned off theirs
// (degrees, left and up). Plain fields only.
struct TandemGazeView {
  float x{}, y{}, z{};
  float i{}, j{}, k{}, r{1.f};
  // Our own look holds it (not theirs, nor on its way back).
  bool turned{};
  bool theirs{};
  float yaw{}, pitch{};
};
static_assert(alignof(TandemGazeView) <= 8, "the script VM aligns struct locals to 8");

namespace {
std::mutex g_mutex; // a leaf lock, no engine call under it
gaze::Look g_look;
std::chrono::steady_clock::time_point g_last;
// Where they sit, for the next Step (Ride).
bool g_rides = false;
proto::Quat g_car{};
} // namespace

struct TandemGazeRules : Red::IScriptable {
  // A look through someone's eyes begins, or is over: theirs.
  static void Clear() {
    std::scoped_lock lock(g_mutex);
    g_look.Clear();
    g_rides = false;
    g_last = std::chrono::steady_clock::now();
  }
  // The player's own camera settings (gaze::TuneOf); 0: not read.
  static void Tune(float mouseX, float mouseY, bool mouseInvertX, bool mouseInvertY, float padX,
                   float padY, bool padInvertX, bool padInvertY, float mouseScale, float padScale,
                   float fov) {
    const auto tune = gaze::TuneOf({.mouseX = mouseX,
                                    .mouseY = mouseY,
                                    .padX = padX,
                                    .padY = padY,
                                    .mouseInvertX = mouseInvertX,
                                    .mouseInvertY = mouseInvertY,
                                    .padInvertX = padInvertX,
                                    .padInvertY = padInvertY,
                                    .mouseScale = mouseScale,
                                    .padScale = padScale,
                                    .fov = fov});
    std::scoped_lock lock(g_mutex);
    g_look.SetTune(tune);
  }
  // One event of a camera axis; any thread.
  static void Input(bool vertical, bool mouse, float value) {
    std::scoped_lock lock(g_mutex);
    g_look.Input(vertical, mouse, value);
  }
  // (test) Turned by so many degrees, left and up.
  static void Turn(float yaw, float pitch) {
    std::scoped_lock lock(g_mutex);
    g_look.Turn(yaw, pitch);
  }
  // Turn to `to`, seen from `from` (the next quickhack target).
  static void Toward(Red::Vector4 from, Red::Vector4 to) {
    std::scoped_lock lock(g_mutex);
    g_look.Toward({from.X, from.Y, from.Z}, {to.X, to.Y, to.Z});
  }
  // May the picture be turned (gaze::Allowed)? `tier`: the watched V's.
  static bool Allowed(bool inHead, std::int32_t tier) { return gaze::Allowed(inHead, tier); }
  // Just before Step: the vehicle they sit in, as it is turned here.
  static void Ride(float i, float j, float k, float r) {
    std::scoped_lock lock(g_mutex);
    g_rides = true;
    g_car = {i, j, k, r};
  }
  // Each frame: the picture's place and turn, `ahead` metres in front of their
  // eyes. `holds`: the scanner is up, a quickhack being chosen.
  static TandemGazeView Step(float x, float y, float z, float i, float j, float k, float r,
                             bool allowed, bool holds, float ahead) {
    std::scoped_lock lock(g_mutex);
    const auto now = std::chrono::steady_clock::now();
    const float seconds = std::chrono::duration<float>(now - g_last).count();
    g_last = now;
    const auto q = g_look.Step({.view = {i, j, k, r},
                                .rides = g_rides,
                                .car = g_car,
                                .allowed = allowed,
                                .holds = holds,
                                .seconds = seconds});
    g_rides = false;
    const auto way = gaze::Ahead(q);
    return {.x = x + way.x * ahead,
            .y = y + way.y * ahead,
            .z = z + way.z * ahead,
            .i = q.i,
            .j = q.j,
            .k = q.k,
            .r = q.r,
            .turned = g_look.Turned(),
            .theirs = g_look.Theirs(),
            .yaw = g_look.OffYaw(),
            .pitch = g_look.OffPitch()};
  }

  RTTI_IMPL_TYPEINFO(TandemGazeRules);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace tandem::plugin

RTTI_DEFINE_CLASS(tandem::plugin::TandemGazeView, "TandemGazeView", {
  RTTI_PROPERTY(x);
  RTTI_PROPERTY(y);
  RTTI_PROPERTY(z);
  RTTI_PROPERTY(i);
  RTTI_PROPERTY(j);
  RTTI_PROPERTY(k);
  RTTI_PROPERTY(r);
  RTTI_PROPERTY(turned);
  RTTI_PROPERTY(theirs);
  RTTI_PROPERTY(yaw);
  RTTI_PROPERTY(pitch);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemGazeRules, "TandemGazeRules", {
  RTTI_METHOD(Clear);
  RTTI_METHOD(Tune);
  RTTI_METHOD(Input);
  RTTI_METHOD(Turn);
  RTTI_METHOD(Toward);
  RTTI_METHOD(Allowed);
  RTTI_METHOD(Ride);
  RTTI_METHOD(Step);
});
