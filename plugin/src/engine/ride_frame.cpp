// The ride's frame: the early move of the car our V rides in, and the camera
// watch (ride_frame.hpp; docs/architecture/vehicles.md, "The ride's frame").
//
// Threads: both updates run as jobs of the frame's job queue, on whichever
// worker takes them, beside the other updates of their group, never beside
// another group's or a bucket's (research re.md §13.229): PreBuckets beside
// `vehicleMoveSystem/Update`, which moves the vehicles the engine drives
// itself with their physics, `TransformAnimator/OnTick`, `QuestsSystem/Tick`
// and others (vehicles.md §13.451); never beside our script tick
// (PostBuckets). The script hands the car over as a weak handle under
// g_lock; the update copies it out, releases the lock, and only then calls
// the engine (no lock of ours is held over the move).

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "../ride_record.hpp"
#include "../run_record.hpp"
#include "../runtime.hpp"
#include "access.hpp"
#include "ride_frame.hpp"
#include "vehiclemove.hpp"

#include "tandem/moves.hpp"
#include "tandem/session.hpp"

#include <RED4ext/Callback.hpp>
#include <RED4ext/JobQueue.hpp>
#include <RED4ext/Scripting/Natives/Generated/Quaternion.hpp>
#include <RED4ext/Scripting/Natives/Generated/Transform.hpp>
#include <RED4ext/Scripting/Natives/Generated/Vector4.hpp>
#include <RED4ext/Scripting/Natives/Generated/game/ICameraSystem.hpp>
#include <RED4ext/Scripting/Natives/Generated/game/IPlayerSystem.hpp>
#include <RED4ext/Scripting/Natives/gameIGameSystem.hpp>
#include <RED4ext/SystemUpdate.hpp>
#include <RedLib.hpp>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdint>
#include <format>
#include <mutex>
#include <string>
#include <utility>

namespace tandem::plugin::engine {
namespace {
// UpdateRegistrar::RegisterUpdate for a group (RED4ext.SDK's
// UpdateRegistrar_RegisterGroupUpdate, its signature): 2.50 0x1420B5370,
// 2.51 0x140E068D0; the engine's own systems call it from their
// OnRegisterUpdates (`[U]/vehicleMoveSystem/Update`: group 3).
constexpr std::uint32_t kRegisterGroupUpdate = 4259268103;
using RegisterGroupFn = void (*)(RED4ext::UpdateRegistrar *, RED4ext::UpdateTickGroup,
                                 RED4ext::CClass *, const char *, RED4ext::GroupUpdateCallback &&,
                                 std::uint32_t);

RegisterGroupFn Registrar() {
  static const RegisterGroupFn fn = Find<RegisterGroupFn>(
      feature::kRideFrame, "the update registrar (RegisterGroupUpdate)", kRegisterGroupUpdate);
  return fn;
}

// Frames counted by our PreBuckets update; the frame a script tick sees is
// the one whose PreBuckets ran last.
std::atomic<std::uint64_t> g_frame{0};
std::atomic<std::uint64_t> g_renderFrames{0};
std::atomic_bool g_registered{false};
// The cadence the camera watch reads per drawn frame: script ticks (the
// watch's car said, once a tick), our car moves by the script's MoveBody
// (TandemWheels.Move on the watched car) and by the early move.
std::atomic<std::uint64_t> g_scriptTicks{0};
std::atomic<std::uint64_t> g_scriptMoves{0};
std::atomic<std::uint64_t> g_earlyMoves{0};
std::atomic<std::uint64_t> g_watchedHash{0};
// The last move of the watched car (world), by whom ('s' the script, 'e'
// the early move), and the PreBuckets frame it was in: the dump's "render
// less target" (a second writer of the transform after the move shows as a
// step of velocity x dt along the car).
std::mutex g_targetLock;
float g_targetX{}, g_targetY{}, g_targetZ{};
char g_targetBy{'-'};
std::uint64_t g_targetFrame{};
// Frames left to dump one line each (`vehicle camera dump`).
std::atomic<std::int32_t> g_dumpLeft{0};

void NoteTarget(float x, float y, float z, char by);

// --- the early move ---------------------------------------------------------

// Whether a game starts with the early move on (vehicles.md "The ride's
// frame"), as measured in game against a vanilla passenger: on, the camera
// in the car 3.98 mm rms against vanilla's 3.49 (off: 15.74), 2026-12-23.
constexpr bool kRideEarly = true;
std::atomic_bool g_early{kRideEarly};
// The engine frame (Runtime::EngineFrame) our PreBuckets ran in; the
// script's tick counts a tick that came in another one (it would then draw
// for another frame's moment, Runtime::FrameUs): the camera watch's line.
std::atomic<std::uint64_t> g_notedEngineFrame{0};
std::atomic<std::uint64_t> g_frameSplits{0};
std::atomic<std::uint64_t> g_notedFrame{0}; // g_frame when PreBuckets noted it
std::mutex g_lock;
struct Ask {
  RED4ext::WeakHandle<RED4ext::ent::Entity> car;
  std::uint64_t carHash{};
  std::uint32_t owner{};
  std::uint64_t frame{}; // g_frame when the script asked
};
Ask g_ask;                    // under g_lock
std::uint64_t g_movedHash{};  // under g_lock: the car moved early, when, and where to
std::uint64_t g_movedFrame{}; // the engine frame (Runtime::EngineFrame) it was moved in
float g_movedX{}, g_movedY{}, g_movedZ{};
// Under g_lock: where the ride's car was last sent (moves::LastSent).
moves::LastSent g_sent;
// Under g_lock: the view the early move drew last (its raw view, not its
// target), and the catch-up after a takeover from MoveBody (moves::CatchUp: MoveBody's move is
// drawn a frame later than ours).
float g_prevX{}, g_prevY{}, g_prevZ{};
float g_prevQ[4]{0.f, 0.f, 0.f, 1.f};
moves::CatchUp g_catchUp;
struct Counts {
  std::uint64_t moved{}, stale{}, gone{}, notReady{}, notHeld{}, noView{}, paused{}, refused{},
      jumped{}, unasked{}, tookOver{}, handedBack{};
};
Counts g_counts; // under g_lock

std::uint64_t HashOf(const RED4ext::ent::Entity *entity) {
  return entity ? entity->entityID.hash : 0;
}

std::atomic<float> g_worldStep{0.f};
// FrameInfo.details (RED4ext's FrameDetailedInfo: the undilated step and
// the time dilation, research time.md §13.452), for the ride record: NaN
// when the frame gives none.
std::atomic<float> g_detailStep{std::nanf("")};
std::atomic<float> g_detailDilation{std::nanf("")};

// --- the engine's step ------------------------------------------------------

// FrameInfo.details->deltaTime, the engine's own undilated step this frame:
// the world's on an undilated frame, held at the engine's 66 ms in a
// freeze, the real time in slow motion (research time.md §13.452). What the
// car copies move by (EngineStep). The feature "engine time" is on from the
// first valid frame (CheckRideFrame only arms the read). A frame absent or
// absurd (not finite, below 0, past a frame the copies start over after,
// VehicleTrack::kResetS) is skipped: its copies move by the render step,
// said (the first, then every 600th). Off, registered, when no frame was
// ever valid in kNeverValidFrames frames of a running world, or none for
// kBadRunFrames frames in a row of it: menus, loading screens and photo
// mode were not measured (rides only, §13.452).
constexpr std::uint32_t kNeverValidFrames = 600;
constexpr std::uint32_t kBadRunFrames = 300;
std::atomic<bool> g_engineOn{false};   // the read armed, until off
std::atomic<bool> g_engineSeen{false}; // a valid frame read: the feature on
// Our PreBuckets update only (one frame at a time).
std::uint64_t g_engineBad{};
std::uint32_t g_engineBadRun{}, g_engineUnseen{};
std::atomic<float> g_engineStep{0.f}; // seconds, this frame's
std::atomic<std::uint64_t> g_engineStepFrame{0};
// Frames whose engine step was the world's (FrameInfo.deltaTime, within 10
// us) and the others (slow motion): said once after 600 frames.
std::uint32_t g_stepSame{}, g_stepOther{};

void ReadEngineStep(const RED4ext::FrameInfo &frame) {
  if (!g_engineOn.load(std::memory_order_relaxed))
    return;
  const auto *details = frame.details;
  const float step = details ? details->deltaTime : std::nanf("");
  if (!std::isfinite(step) || step < 0.f || step > sync::VehicleTrack::kResetS) {
    // (No lock of ours is held, no engine call is made.)
    const auto why = details ? std::format("FrameInfo.details gave a step of {} s", step)
                             : std::string("FrameInfo.details absent");
    ++g_engineBad;
    if (g_engineBad == 1 || g_engineBad % 600 == 0)
      log::Warn("engine time: {} (engine frame {}, {} such frame(s)): that frame's car copies "
                "move by the render step",
                why, Runtime::Get().EngineFrame(), g_engineBad);
    // Counted while the world runs (a menu's or a loading screen's frames
    // stand still).
    if (frame.deltaTime > 0.f) {
      ++g_engineBadRun;
      if (!g_engineSeen.load(std::memory_order_relaxed))
        ++g_engineUnseen;
    }
    const bool never =
        !g_engineSeen.load(std::memory_order_relaxed) && g_engineUnseen >= kNeverValidFrames;
    if ((never || g_engineBadRun >= kBadRunFrames) && g_engineOn.exchange(false))
      FeatureOff(feature::kEngineTime, std::format("{} in {} frames of a running world{}", why,
                                                   never ? g_engineUnseen : g_engineBadRun,
                                                   never ? ", never valid" : " in a row"));
    return;
  }
  g_engineBadRun = 0;
  if (!g_engineSeen.exchange(true)) {
    FeatureOn(feature::kEngineTime);
    log::Info("engine time: on (FrameInfo.details read in our PreBuckets update, {:.2f} ms)",
              step * 1000.0);
  }
  g_engineStep.store(step, std::memory_order_relaxed);
  g_engineStepFrame.store(Runtime::Get().EngineFrame(), std::memory_order_relaxed);
  if (g_stepSame + g_stepOther < 600) {
    (std::abs(step - frame.deltaTime) <= 1e-5f ? g_stepSame : g_stepOther) += 1;
    if (g_stepSame + g_stepOther == 600)
      log::Info("engine time: {} of 600 frames stepped as the world (within 10 us), {} not "
                "(slow motion)",
                g_stepSame, g_stepOther);
  }
}

void OnPreBuckets(RED4ext::FrameInfo &frame, RED4ext::JobQueue &) {
  const auto now = g_frame.fetch_add(1) + 1;
  const float step = frame.deltaTime;
  g_worldStep.store(step, std::memory_order_relaxed);
  if (ride::On()) {
    const auto *details = frame.details;
    g_detailStep.store(details ? details->deltaTime : std::nanf(""), std::memory_order_relaxed);
    g_detailDilation.store(details ? details->timeDilation : std::nanf(""),
                           std::memory_order_relaxed);
  }
  if (runs::On()) {
    const auto &runtime = Runtime::Get();
    const auto *details = frame.details;
    runs::NoteFrame({.number = runtime.EngineFrame(),
                     .momentUs = runtime.FrameUs(),
                     .hostUs = runtime.FrameHostUs(),
                     .engineStepS = details ? details->deltaTime : -1.f,
                     .worldStepS = step,
                     .dilation = details ? details->timeDilation : -1.f});
  }
  // First: the early move below draws with this frame's engine step.
  ReadEngineStep(frame);
  // The engine frame this update ran in, early move or not: the script's
  // tick later in this frame must draw for the same moment (Runtime::FrameUs,
  // read as the engine's frame began).
  g_notedEngineFrame.store(Runtime::Get().EngineFrame(), std::memory_order_relaxed);
  g_notedFrame.store(now, std::memory_order_relaxed);
  if (!g_early.load(std::memory_order_relaxed))
    return;
  // One mover a frame (moves.hpp, "The ride's frame"): this update decides
  // first; MoveBody (RideMovedEarly) moves the car in any frame it did not.
  // A frame declined after one it moved hands the car back: said here,
  // before MoveBody decides (the car stands that frame: MoveBody's move is
  // drawn the next).
  const auto engineFrame = Runtime::Get().EngineFrame();
  // Under g_lock: this update placed `hash` the frame before.
  const auto movedLast = [engineFrame](std::uint64_t hash) {
    return hash && g_movedHash == hash && g_movedFrame + 1 == engineFrame;
  };
  const auto declined = [&](std::uint64_t Counts::*which, std::uint64_t hash, const char *why) {
    std::uint64_t handedBack = 0;
    {
      std::scoped_lock lock(g_lock);
      ++(g_counts.*which);
      if (movedLast(hash))
        handedBack = ++g_counts.handedBack;
    }
    if (handedBack == 0)
      return;
    if (handedBack <= 10)
      log::Info("ride early: engine frame {}: {}: the car handed back to MoveBody", engineFrame,
                why);
    else
      log::Debug("ride early: engine frame {}: {}: the car handed back to MoveBody", engineFrame,
                 why);
  };
  Ask ask;
  {
    std::unique_lock lock(g_lock);
    if (!g_ask.carHash) {
      // Not asked (our V out of the car, the early move switched): a hand-back
      // when it moved the car the frame before.
      const auto hash = g_movedHash;
      const bool back = movedLast(hash);
      lock.unlock();
      if (back)
        declined(&Counts::unasked, hash, "not asked");
      return;
    }
    if (g_ask.frame + 1 != now) {
      // Not asked in the tick just before (a car left, a tick skipped):
      // the script moves it as before.
      const auto hash = g_ask.carHash;
      g_ask = {};
      lock.unlock();
      declined(&Counts::stale, hash, "not asked the tick before");
      return;
    }
    ask = g_ask;
  }
  const auto car = ask.car.Lock();
  auto *entity = car.instance;
  if (!entity || entity->status != RED4ext::EntityStatus::Attached) {
    declined(&Counts::gone, ask.carHash, "gone");
    return;
  }
  if (!VehiclePhysicsReady(entity) || TeleportPending(ask.carHash)) {
    declined(&Counts::notReady, ask.carHash, "physics not ready or a teleport queued");
    return;
  }
  // Released since the script's tick (its physics its own again): not ours
  // to move.
  if (!VehicleHeld(entity)) {
    declined(&Counts::notHeld, ask.carHash, "not held");
    return;
  }
  if (!(step > 0.f)) {
    declined(&Counts::paused, ask.carHash, "paused");
    return;
  }
  const auto view = Runtime::Get().VehicleOf(ask.owner);
  if (!view.valid) {
    declined(&Counts::noView, ask.carHash, "no view");
    return;
  }
  const float viewQ[4]{view.orientation.i, view.orientation.j, view.orientation.k,
                       view.orientation.r};
  // Where to send it: the view, or a share of a frame behind it while it
  // catches up after a takeover (moves::CatchUp).
  float to[3]{view.position.x, view.position.y, view.position.z};
  float toQ[4]{viewQ[0], viewQ[1], viewQ[2], viewQ[3]};
  bool jumped = false;
  float jumpM = -1.f; // how far the view went from where the car was sent (-1: none known)
  bool takeover = false;
  {
    std::scoped_lock lock(g_lock);
    // A jump of the view (a snap of the copy, a driver's hitch, a quest
    // moving the driver's car) is not carried kinematically (a move past
    // 100 m/s puts the car there at rest, V with it through the mount):
    // beyond a snap from where the car was last sent, or nowhere known, the
    // frame is MoveBody's, whose teleport and RideTeleportAllowed rule apply.
    const float dx = to[0] - g_sent.at[0], dy = to[1] - g_sent.at[1], dz = to[2] - g_sent.at[2];
    if (!g_sent.Knows(ask.carHash) || dx * dx + dy * dy + dz * dz > moves::kSnap * moves::kSnap) {
      jumped = true; // (declined below, outside the lock)
      if (g_sent.Knows(ask.carHash))
        jumpM = std::sqrt(dx * dx + dy * dy + dz * dz);
    } else {
      const bool last = g_sent.Continues(ask.carHash);
      const float lag = g_catchUp.Lag(last, step);
      if (lag > 0.f) {
        // From the view it drew last, or at a takeover from
        // MoveBody's last target (where the car is going this frame).
        const float from[3]{last ? g_prevX : g_sent.at[0], last ? g_prevY : g_sent.at[1],
                            last ? g_prevZ : g_sent.at[2]};
        const float *fromQ = last ? g_prevQ : g_sent.q;
        for (int i = 0; i < 3; ++i)
          to[i] = moves::Behind(to[i], from[i], lag);
        // The orientation the same share back (nlerp, the shorter way).
        const float dot =
            viewQ[0] * fromQ[0] + viewQ[1] * fromQ[1] + viewQ[2] * fromQ[2] + viewQ[3] * fromQ[3];
        const float sign = dot < 0.f ? -1.f : 1.f;
        float norm = 0.f;
        for (int i = 0; i < 4; ++i) {
          toQ[i] = moves::Behind(viewQ[i], sign * fromQ[i], lag);
          norm += toQ[i] * toQ[i];
        }
        norm = std::sqrt(norm);
        if (norm > 1e-6f)
          for (auto &q : toQ)
            q /= norm;
      }
      g_prevX = view.position.x;
      g_prevY = view.position.y;
      g_prevZ = view.position.z;
      std::copy(std::begin(viewQ), std::end(viewQ), std::begin(g_prevQ));
      takeover = !last;
    }
  }
  if (jumped) {
    // Rare, each said with its size.
    if (jumpM >= 0.f)
      log::Info("ride early: engine frame {}: the view {:.2f} m from where the car was sent "
                "(past {} m): left to MoveBody",
                engineFrame, jumpM, moves::kSnap);
    declined(&Counts::jumped, ask.carHash, "a jump of the view, or no target known");
    return;
  }
  if (!MoveVehicle(entity, to[0], to[1], to[2], toQ[0], toQ[1], toQ[2], toQ[3],
                   moves::MoveStep(step), view.worldRate)) {
    // Each said while rare; a run of them every 300th (the counts say all).
    static std::atomic<std::uint64_t> refusals{0};
    if (const auto n = refusals.fetch_add(1, std::memory_order_relaxed) + 1;
        n <= 20 || n % 300 == 0)
      log::Info("ride early: engine frame {}: the move refused ({} so far): left to MoveBody",
                engineFrame, n);
    declined(&Counts::refused, ask.carHash, "the move refused");
    return;
  }
  if (ask.carHash == g_watchedHash.load(std::memory_order_relaxed)) {
    g_earlyMoves.fetch_add(1, std::memory_order_relaxed);
    NoteTarget(to[0], to[1], to[2], 'e');
  }
  std::uint64_t takeovers = 0;
  {
    std::scoped_lock lock(g_lock);
    if (takeover)
      takeovers = ++g_counts.tookOver;
    ++g_counts.moved;
    g_movedHash = ask.carHash;
    g_movedFrame = engineFrame;
    g_movedX = to[0];
    g_movedY = to[1];
    g_movedZ = to[2];
    g_sent.Early(ask.carHash, to, toQ);
  }
  if (takeover && takeovers <= 10)
    log::Info("ride early: engine frame {}: the car taken over from MoveBody, a frame behind, "
              "caught up over {:.1f} s",
              engineFrame, moves::kCatchUpS);
}

// --- the camera watch -------------------------------------------------------

std::atomic_bool g_watch{false};
// Under g_lock.
RED4ext::WeakHandle<RED4ext::ent::Entity> g_watchCar;
std::uint64_t g_watchHash{};
std::string g_cameraLine;

struct V3 {
  float x{}, y{}, z{};
};
struct Q {
  float i{}, j{}, k{}, r{1.f};
};
V3 Sub(V3 a, V3 b) { return {a.x - b.x, a.y - b.y, a.z - b.z}; }
float Len(V3 a) { return std::sqrt(a.x * a.x + a.y * a.y + a.z * a.z); }
Q Conj(Q q) { return {-q.i, -q.j, -q.k, q.r}; }
Q Mul(Q a, Q b) {
  return {
      a.r * b.i + a.i * b.r + a.j * b.k - a.k * b.j, a.r * b.j - a.i * b.k + a.j * b.r + a.k * b.i,
      a.r * b.k + a.i * b.j - a.j * b.i + a.k * b.r, a.r * b.r - a.i * b.i - a.j * b.j - a.k * b.k};
}
V3 Rotate(Q q, V3 v) {
  const Q p = Mul(Mul(q, {v.x, v.y, v.z, 0.f}), Conj(q));
  return {p.i, p.j, p.k};
}
float AngleBetween(Q a, Q b) {
  const float dot = std::fabs(a.i * b.i + a.j * b.j + a.k * b.k + a.r * b.r);
  return 2.f * std::acos(std::min(1.f, dot));
}

// One frame of the camera in the car's frame.
struct Pose {
  bool valid{};
  V3 camera;   // the camera's position in the car's frame
  Q cameraRot; // its orientation in the car's frame
  V3 car;      // the car in the world
  Q carRot;    // its orientation
  float fov{};
  // Our V's origin in the car's frame.
  bool player{};
  V3 playerAt;
  // The car's rigid body and runtime data positions less its drawn one, in
  // its frame (vehiclemove.hpp VehicleInnerPositions).
  char bodyForm{'-'}, runtimeForm{'-'};
  V3 bodyOff, runtimeOff;
};

// A position less where the car is drawn, in its frame, along across up.
std::string Inner(char form, V3 off) {
  if (form == '-')
    return "unread";
  return std::format("{:.1f} {:.1f} {:.1f} mm ({})", off.y * 1000.0, off.x * 1000.0, off.z * 1000.0,
                     form == 'f' ? "fixed" : "floats");
}

// x against y over a window: Pearson's r.
struct Corr {
  double n{}, sx{}, sy{}, sxx{}, syy{}, sxy{};
  void Add(double x, double y) {
    n += 1;
    sx += x;
    sy += y;
    sxx += x * x;
    syy += y * y;
    sxy += x * y;
  }
  double R() const {
    if (n < 3)
      return 0.0;
    const double vx = n * sxx - sx * sx, vy = n * syy - sy * sy;
    return vx > 0 && vy > 0 ? (n * sxy - sx * sy) / std::sqrt(vx * vy) : 0.0;
  }
};

// A window of frames: the dashboard's motion on the screen (px, at 1080
// rows, the camera's FOV taken as vertical), the camera's own in the car's
// frame (mm, and its turn in px), the car's step change in the world (mm).
struct Window {
  std::uint64_t frames{}, skipped{};
  double dashSq{}, dashMax{}, turnSq{}, moveSq{}, moveMax{}, carJerkSq{}, carJerkMax{};
  std::uint64_t over05{}, over1{}, over2{}, over4{}, run{}, runMax{};
  double dtSum{}, dtMax{};
  // Our clock when the window began and at its last frame: a window is 10 s
  // of real time, whatever the world's (in slow motion its steps are a fifth
  // of the frame's: riderec-62, 2026-12-23).
  std::uint64_t startUs{}, lastUs{};
  float fov{};
  // The change of the dashboard's motion from one frame to the next (px):
  // a smooth lean in a turn moves it a lot and changes little; a tremble
  // changes it every frame, with its direction flipping (a reversal: the
  // two motions more than 90 degrees apart).
  double shakeSq{}, shakeMax{};
  std::uint64_t shakes{}, flips{};
  // The camera's motion in the car frame to frame along, across and up the
  // car (mm); its place in the car against the car's speed along it and its
  // acceleration along, across and up (a lag grows with speed along the
  // car; a seat's animation follows the acceleration).
  double alongSq{}, alongMax{}, acrossSq{}, acrossMax{}, upSq{}, upMax{};
  Corr alongSpeed, alongAccel, acrossAccel, upAccel;
  // The car's path judged by its speed (its step over the frame's own dt),
  // not by its step, which uneven frames change: the speed's change frame
  // to frame (m/s) and the acceleration it makes (m/s²).
  double speedChangeSq{}, speedChangeMax{}, accelSq{}, accelMax{};
  std::uint64_t speedChanges{};
  // Per drawn frame (every PreRenderUpdate run): script ticks, PreBuckets
  // runs, and moves of the watched car (the script's and the early one's),
  // totals and the frames with none or with two or more.
  std::uint64_t drawn{}, ticks{}, ticks0{}, ticks2{}, pre{}, pre0{}, pre2{}, scriptMoves{},
      earlyMoves{}, moves0{}, moves2{};
};
struct Cadence {
  std::uint64_t ticks{}, pre{}, scriptMoves{}, earlyMoves{};
};
Cadence g_cadence; // the PreRenderUpdate job's own: the counters at its last run
// Touched only by the PreRenderUpdate job (one at a time).
Window g_window;
Pose g_last;
V3 g_lastStep;
bool g_lastStepValid{};
// Last frame's dashboard motion on the screen (px, signed).
double g_lastDashX{}, g_lastDashY{};
bool g_lastDashValid{};
// The car's velocity in its own frame last frame (m/s).
V3 g_lastVel;
bool g_lastVelValid{};
std::uint64_t g_windowStart{};

constexpr double kRows = 1080.0;
constexpr float kDashAhead = 1.f; // metres ahead of the camera

Pose ReadPose(RED4ext::ent::Entity *car) {
  Pose pose;
  auto *cameras = Red::GetGameSystem<RED4ext::game::ICameraSystem>();
  if (!cameras || !car)
    return pose;
  bool known = false;
  RED4ext::Transform camera{};
  if (!Red::CallVirtual(cameras, "GetActiveCameraWorldTransform", known, camera) || !known)
    return pose;
  float fov = 0.f;
  Red::CallVirtual(cameras, "GetActiveCameraFOV", fov);
  RED4ext::Vector4 at{};
  RED4ext::Quaternion turn{};
  if (!Red::CallVirtual(car, "GetWorldPosition", at) ||
      !Red::CallVirtual(car, "GetWorldOrientation", turn))
    return pose;
  const Q carRot{turn.i, turn.j, turn.k, turn.r};
  const V3 carAt{at.X, at.Y, at.Z};
  const V3 camAt{camera.position.X, camera.position.Y, camera.position.Z};
  const Q camRot{camera.orientation.i, camera.orientation.j, camera.orientation.k,
                 camera.orientation.r};
  pose.valid = true;
  pose.camera = Rotate(Conj(carRot), Sub(camAt, carAt));
  pose.cameraRot = Mul(Conj(carRot), camRot);
  pose.car = carAt;
  pose.carRot = carRot;
  pose.fov = fov;
  if (auto *players = Red::GetGameSystem<RED4ext::game::IPlayerSystem>()) {
    RED4ext::Handle<RED4ext::IScriptable> player;
    RED4ext::Vector4 v{};
    if (Red::CallVirtual(players, "GetLocalPlayerMainGameObject", player) && player &&
        Red::CallVirtual(player.instance, "GetWorldPosition", v)) {
      pose.player = true;
      pose.playerAt = Rotate(Conj(carRot), Sub({v.X, v.Y, v.Z}, carAt));
    }
  }
  const float nearAt[3]{carAt.x, carAt.y, carAt.z};
  float body[3]{}, runtime[3]{};
  if (VehicleInnerPositions(car, nearAt, body, runtime, pose.bodyForm, pose.runtimeForm)) {
    if (pose.bodyForm != '-') {
      pose.bodyOff = Rotate(Conj(carRot), Sub({body[0], body[1], body[2]}, carAt));
    }
    if (pose.runtimeForm != '-') {
      pose.runtimeOff = Rotate(Conj(carRot), Sub({runtime[0], runtime[1], runtime[2]}, carAt));
    }
  }
  return pose;
}

void Say(const Window &w, const char *when) {
  if (!w.frames)
    return;
  const auto n = static_cast<double>(w.frames);
  const auto line = std::format(
      "ride camera: {} frames ({} skipped), frame {:.1f} ms mean, world step {:.1f} ms mean, "
      "{:.1f} "
      "max; dashboard {:.2f} px "
      "rms, {:.2f} max, frames over 0.5/1/2/4 px {}/{}/{}/{}, longest run over 1 px {}; camera in "
      "the car {:.2f} mm rms, {:.2f} max, its turn {:.2f} px rms; car step change {:.2f} mm rms, "
      "{:.2f} max; car speed change {:.3f} m/s rms, {:.3f} max, acceleration {:.2f} m/s2 rms, "
      "{:.2f} "
      "max; fov {:.1f}; early move {} ({}); its change frame to frame {:.2f} px rms, {:.2f} "
      "max, reversals {} of {}; camera's motion in the car along {:.2f} mm rms ({:.2f} max), "
      "across "
      "{:.2f} ({:.2f}), up {:.2f} ({:.2f}); its place against the car's speed along r {:.2f}, its "
      "acceleration along r {:.2f}, across r {:.2f}, up r {:.2f}; per drawn frame ({} drawn): "
      "script ticks {} "
      "(frames with none {}, with 2+ {}), PreBuckets runs {} ({}, {}), car moves by the script {} "
      "and early {} (frames with none {}, with 2+ {})",
      w.frames, w.skipped,
      static_cast<double>(w.lastUs - w.startUs) / 1000.0 / std::max(n - 1.0, 1.0),
      w.dtSum / n * 1000.0, w.dtMax * 1000.0, std::sqrt(w.dashSq / n), w.dashMax, w.over05, w.over1,
      w.over2, w.over4, w.runMax, std::sqrt(w.moveSq / n), w.moveMax, std::sqrt(w.turnSq / n),
      std::sqrt(w.carJerkSq / n), w.carJerkMax,
      w.speedChanges ? std::sqrt(w.speedChangeSq / static_cast<double>(w.speedChanges)) : 0.0,
      w.speedChangeMax,
      w.speedChanges ? std::sqrt(w.accelSq / static_cast<double>(w.speedChanges)) : 0.0, w.accelMax,
      w.fov, g_early.load() ? "on" : "off", when,
      w.shakes ? std::sqrt(w.shakeSq / static_cast<double>(w.shakes)) : 0.0, w.shakeMax, w.flips,
      w.shakes, std::sqrt(w.alongSq / n), w.alongMax, std::sqrt(w.acrossSq / n), w.acrossMax,
      std::sqrt(w.upSq / n), w.upMax, w.alongSpeed.R(), w.alongAccel.R(), w.acrossAccel.R(),
      w.upAccel.R(), w.drawn, w.ticks, w.ticks0, w.ticks2, w.pre, w.pre0, w.pre2, w.scriptMoves,
      w.earlyMoves, w.moves0, w.moves2);
  log::Info("{}", line);
  std::scoped_lock lock(g_lock);
  g_cameraLine = line;
}

void OnPreRender(RED4ext::FrameInfo &frame, RED4ext::JobQueue &) {
  g_renderFrames.fetch_add(1, std::memory_order_relaxed);
  if (!g_watch.load(std::memory_order_relaxed)) {
    if (g_window.frames) {
      Say(g_window, "stopped");
      g_window = {};
    }
    g_last = {};
    g_lastStepValid = false;
    g_lastDashValid = false;
    g_lastVelValid = false;
    return;
  }
  {
    // What ran since the last drawn frame.
    const Cadence now{g_scriptTicks.load(), g_frame.load(), g_scriptMoves.load(),
                      g_earlyMoves.load()};
    const auto ticks = now.ticks - g_cadence.ticks;
    const auto pre = now.pre - g_cadence.pre;
    const auto scriptMoves = now.scriptMoves - g_cadence.scriptMoves;
    const auto earlyMoves = now.earlyMoves - g_cadence.earlyMoves;
    g_cadence = now;
    auto &w = g_window;
    ++w.drawn;
    w.ticks += ticks;
    w.ticks0 += ticks == 0;
    w.ticks2 += ticks >= 2;
    w.pre += pre;
    w.pre0 += pre == 0;
    w.pre2 += pre >= 2;
    w.scriptMoves += scriptMoves;
    w.earlyMoves += earlyMoves;
    w.moves0 += scriptMoves + earlyMoves == 0;
    w.moves2 += scriptMoves + earlyMoves >= 2;
  }
  RED4ext::Handle<RED4ext::ent::Entity> car;
  {
    std::scoped_lock lock(g_lock);
    car = g_watchCar.Lock();
  }
  const auto pose = car && car.instance->status == RED4ext::EntityStatus::Attached
                        ? ReadPose(car.instance)
                        : Pose{};
  const auto frameNo = g_renderFrames.load(std::memory_order_relaxed);
  if (!g_windowStart)
    g_windowStart = frameNo;
  if (!pose.valid || !g_last.valid) {
    if (g_last.valid)
      ++g_window.skipped;
    g_last = pose;
    g_lastStepValid = false;
    g_lastDashValid = false;
    g_lastVelValid = false;
    return;
  }
  // The point a metre ahead of last frame's camera, fixed in the car: where
  // this frame's camera sees it (last frame it was at the screen's centre).
  const V3 ahead = Rotate(g_last.cameraRot, {0.f, kDashAhead, 0.f});
  const V3 point{g_last.camera.x + ahead.x, g_last.camera.y + ahead.y, g_last.camera.z + ahead.z};
  const V3 seen = Rotate(Conj(pose.cameraRot), Sub(point, pose.camera));
  const float fov = pose.fov > 1.f && pose.fov < 179.f ? pose.fov : 60.f;
  const double focal = kRows / 2.0 / std::tan(fov * 3.14159265 / 360.0);
  double dash = 0.0, dashX = 0.0, dashY = 0.0;
  const bool ahead1m = seen.y > 0.05f;
  if (ahead1m) {
    dashX = seen.x / seen.y * focal;
    dashY = seen.z / seen.y * focal;
    dash = std::hypot(dashX, dashY);
  }
  if (ride::On()) {
    float forward = std::nanf(""), share = std::nanf("");
    VehicleRuntimeSpeed(car.instance, forward, share);
    auto &runtime = Runtime::Get();
    ride::NoteSeen(runtime.EngineFrame(), net::NowUs(), runtime.FrameUs(), frame.deltaTime,
                   runtime.FrameStepUs(), pose.car.x, pose.car.y, pose.car.z,
                   pose.camera.y * 1000.f, pose.camera.x * 1000.f, pose.camera.z * 1000.f, dash,
                   forward, share);
  }
  const double turn = std::tan(AngleBetween(g_last.cameraRot, pose.cameraRot)) * focal;
  const double move = Len(Sub(pose.camera, g_last.camera)) * 1000.0;
  const V3 step = Sub(pose.car, g_last.car);
  auto &w = g_window;
  if (ahead1m && g_lastDashValid) {
    const double shake = std::hypot(dashX - g_lastDashX, dashY - g_lastDashY);
    ++w.shakes;
    w.shakeSq += shake * shake;
    w.shakeMax = std::max(w.shakeMax, shake);
    w.flips += dashX * g_lastDashX + dashY * g_lastDashY < 0.0;
  }
  g_lastDashX = dashX;
  g_lastDashY = dashY;
  g_lastDashValid = ahead1m;
  ++w.frames;
  w.dashSq += dash * dash;
  w.dashMax = std::max(w.dashMax, dash);
  w.turnSq += turn * turn;
  w.moveSq += move * move;
  w.moveMax = std::max(w.moveMax, move);
  w.over05 += dash > 0.5;
  w.over1 += dash > 1.0;
  w.over2 += dash > 2.0;
  w.over4 += dash > 4.0;
  w.run = dash > 1.0 ? w.run + 1 : 0;
  w.runMax = std::max(w.runMax, w.run);
  if (g_lastStepValid) {
    const double jerk = Len(Sub(step, g_lastStep)) * 1000.0;
    w.carJerkSq += jerk * jerk;
    w.carJerkMax = std::max(w.carJerkMax, jerk);
  }
  // Along (+Y), across (+X), up (+Z) the car.
  const V3 d = Sub(pose.camera, g_last.camera);
  const double along = d.y * 1000.0, across = d.x * 1000.0, up = d.z * 1000.0;
  w.alongSq += along * along;
  w.alongMax = std::max(w.alongMax, std::fabs(along));
  w.acrossSq += across * across;
  w.acrossMax = std::max(w.acrossMax, std::fabs(across));
  w.upSq += up * up;
  w.upMax = std::max(w.upMax, std::fabs(up));
  const float dt = frame.deltaTime > 0.f ? frame.deltaTime : 1.f / 60.f;
  const V3 stepLocal = Rotate(Conj(pose.carRot), step);
  const V3 vel{stepLocal.x / dt, stepLocal.y / dt, stepLocal.z / dt};
  V3 accel;
  if (g_lastVelValid) {
    accel = {(vel.x - g_lastVel.x) / dt, (vel.y - g_lastVel.y) / dt, (vel.z - g_lastVel.z) / dt};
    w.alongSpeed.Add(pose.camera.y, vel.y);
    w.alongAccel.Add(pose.camera.y, accel.y);
    w.acrossAccel.Add(pose.camera.x, accel.x);
    w.upAccel.Add(pose.camera.z, accel.z);
    const double change = Len(Sub(vel, g_lastVel));
    const double a = change / dt;
    ++w.speedChanges;
    w.speedChangeSq += change * change;
    w.speedChangeMax = std::max(w.speedChangeMax, change);
    w.accelSq += a * a;
    w.accelMax = std::max(w.accelMax, a);
  }
  g_lastVel = vel;
  g_lastVelValid = true;
  if (g_dumpLeft.load(std::memory_order_relaxed) > 0) {
    g_dumpLeft.fetch_sub(1, std::memory_order_relaxed);
    float tx{}, ty{}, tz{};
    char by{};
    std::uint64_t at{};
    {
      std::scoped_lock lock(g_targetLock);
      tx = g_targetX;
      ty = g_targetY;
      tz = g_targetZ;
      by = g_targetBy;
      at = g_targetFrame;
    }
    const V3 offTarget = Rotate(Conj(pose.carRot), Sub(pose.car, {tx, ty, tz}));
    log::Info(
        "ride dump: dt {:.2f} ms, PreBuckets {} (target of frame {} by {}); camera in the car "
        "{:.1f} {:.1f} {:.1f} mm (along across up; moved {:.1f} {:.1f} {:.1f}); V {}; car "
        "speed {:.2f} m/s along, accel {:.1f} {:.1f} {:.1f} m/s2; drawn less target {:.1f} "
        "{:.1f} {:.1f} mm; body less drawn {}; runtime less drawn {}; dashboard {:.2f} px",
        frame.deltaTime * 1000.0, g_frame.load(), at, by, pose.camera.y * 1000.0,
        pose.camera.x * 1000.0, pose.camera.z * 1000.0, along, across, up,
        pose.player ? std::format("{:.1f} {:.1f} {:.1f} mm", pose.playerAt.y * 1000.0,
                                  pose.playerAt.x * 1000.0, pose.playerAt.z * 1000.0)
                    : std::string("unread"),
        vel.y, accel.y, accel.x, accel.z, offTarget.y * 1000.0, offTarget.x * 1000.0,
        offTarget.z * 1000.0, Inner(pose.bodyForm, pose.bodyOff),
        Inner(pose.runtimeForm, pose.runtimeOff), dash);
  }
  w.dtSum += frame.deltaTime;
  w.dtMax = std::max<double>(w.dtMax, frame.deltaTime);
  const auto nowUs = net::NowUs();
  if (!w.startUs)
    w.startUs = nowUs;
  w.lastUs = nowUs;
  w.fov = fov;
  g_lastStep = step;
  g_lastStepValid = true;
  g_last = pose;
  if (w.lastUs - w.startUs >= 10'000'000) {
    Say(w, "10 s");
    w = {};
  }
}
} // namespace

// The game system that registers both updates (RedLib registers it in the
// game instance, as Codeware's StaticEntitySystem).
struct TandemRideFrame : Red::IGameSystem {
  // The cars' weak handles let go while the engine's memory is there (a
  // static's destructor at the DLL's unload would drop them after it).
  void OnBeforeWorldDetach(RED4ext::world::RuntimeScene *) override { ForgetRideCars(); }

  void OnRegisterUpdates(Red::UpdateRegistrar *registrar) override {
    // A startup problem (Runtime::Blocked: an unsupported game version):
    // no hook is installed (main.cpp), and neither is this, nor the raw
    // registrar looked up or called (the C++ review of 2026-12-23).
    if (Runtime::Get().Blocked())
      return;
    const auto registerGroup = Registrar();
    if (!registerGroup || !registrar)
      return;
    registerGroup(registrar, RED4ext::UpdateTickGroup::PreBuckets, GetNativeType(),
                  "[U]/TandemRideFrame/EarlyMove", RED4ext::GroupUpdateCallback(&OnPreBuckets), 0);
    registerGroup(registrar, RED4ext::UpdateTickGroup::PreRenderUpdate, GetNativeType(),
                  "[U]/TandemRideFrame/CameraWatch", RED4ext::GroupUpdateCallback(&OnPreRender), 0);
    g_registered = true;
    log::Info("ride frame: updates registered in PreBuckets and PreRenderUpdate");
  }

  RTTI_IMPL_TYPEINFO(TandemRideFrame);
  RTTI_IMPL_ALLOCATOR();
};

float LastWorldStep() { return g_worldStep.load(std::memory_order_relaxed); }

bool EngineStep(float &seconds, std::uint64_t engineFrame) {
  // Armed and our PreBuckets update never ran while the engine's frames
  // went by: the copies move by the render step, registered once.
  if (engineFrame > kNeverValidFrames && g_frame.load(std::memory_order_relaxed) == 0 &&
      g_engineOn.exchange(false))
    FeatureOff(feature::kEngineTime,
               std::format("our PreBuckets update never ran in {} engine frames", engineFrame));
  if (g_engineStepFrame.load(std::memory_order_relaxed) != engineFrame || engineFrame == 0)
    return false;
  seconds = g_engineStep.load(std::memory_order_relaxed);
  return std::isfinite(seconds) && seconds >= 0.f;
}

std::uint8_t WorldRate(std::uint64_t engineFrame) {
  float real = 0.f;
  if (!EngineStep(real, engineFrame) || !(real > 0.f))
    return 0;
  return proto::PackRate(g_worldStep.load(std::memory_order_relaxed) / real);
}

void LastFrameDetails(float &step, float &dilation) {
  step = g_detailStep.load(std::memory_order_relaxed);
  dilation = g_detailDilation.load(std::memory_order_relaxed);
}

void CheckRideFrame() {
  if (Registrar())
    FeatureOn(feature::kRideFrame);
  // The engine's step: read from the frame our PreBuckets update is handed.
  if (!FeatureIsOn(feature::kRideFrame)) {
    FeatureOff(feature::kEngineTime, "read in our PreBuckets update, which is off");
    return;
  }
  // Armed: on at the first valid frame (ReadEngineStep), off when none comes
  // (there, or EngineStep when our update never runs).
  g_engineOn = true;
}

namespace {
// Our updates run (a frame counted since the registration).
bool Running() {
  return FeatureIsOn(feature::kRideFrame) && g_registered.load() && g_frame.load() > 0;
}
} // namespace

bool AskRideEarly(bool on) {
  if (on && !Running()) {
    if (FeatureIsOn(feature::kRideFrame))
      FeatureOff(feature::kRideFrame, "the game never ran our PreBuckets update");
    g_early = false;
    return false;
  }
  // The counts start over; the ask only when switched off. Asked "on" while
  // on, clearing it made the next PreBuckets decline the car (no ask), the
  // script's move drawn a frame late, then the early move's two steps in
  // one: 36.7 m/s on the camera watch, ride 71 at 18 m/s (2026-12-23).
  {
    std::scoped_lock lock(g_lock);
    g_counts = {};
    if (!on)
      g_ask = {};
  }
  const bool was = g_early.exchange(on);
  log::Info("ride frame: early move {}{}", on ? "on" : "off", was == on ? " (already)" : "");
  return true;
}

bool RideEarlyAsked() { return g_early.load(); }

void ForgetRideCars() {
  std::scoped_lock lock(g_lock);
  g_ask = {};
  g_watchCar = RED4ext::WeakHandle<RED4ext::ent::Entity>();
  g_watchHash = 0;
  g_watchedHash = 0;
  g_movedHash = 0;
  g_sent = {};
  g_catchUp = {};
}

void RideEarlyFor(const RED4ext::Handle<RED4ext::ent::Entity> &car, std::uint32_t owner) {
  // On from the start (kRideEarly) and our PreBuckets update never ran: the
  // script moves the car, said once.
  if (car && g_early.load() && !Running()) {
    if (FeatureIsOn(feature::kRideFrame))
      FeatureOff(feature::kRideFrame, "the game never ran our PreBuckets update");
    g_early = false;
  }
  std::scoped_lock lock(g_lock);
  if (!g_early.load() || !car || !owner) {
    g_ask = {};
    return;
  }
  g_ask.car = car;
  g_ask.carHash = HashOf(car.instance);
  g_ask.owner = owner;
  g_ask.frame = g_frame.load();
}

// Keyed on the engine frame, not on our PreBuckets count: an update of
// ours that stops running (torn down, not registered again after a load)
// leaves the count where it was, and every tick would skip the car's move.
bool RideMovedEarly(const RED4ext::ent::Entity *car) {
  const auto hash = HashOf(car);
  const auto frame = Runtime::Get().EngineFrame();
  std::scoped_lock lock(g_lock);
  return hash && frame && g_movedHash == hash && g_movedFrame == frame;
}

float RideEarlyMiss(const RED4ext::ent::Entity *car, float x, float y, float z) {
  const auto hash = HashOf(car);
  const auto frame = Runtime::Get().EngineFrame();
  std::scoped_lock lock(g_lock);
  if (!hash || !frame || g_movedHash != hash || g_movedFrame != frame)
    return -1.f;
  const float dx = x - g_movedX, dy = y - g_movedY, dz = z - g_movedZ;
  return std::sqrt(dx * dx + dy * dy + dz * dz);
}

std::string RideEarlyReport() {
  std::scoped_lock lock(g_lock);
  const auto &c = g_counts;
  return std::format("ride early: {}, {} moved, skipped: {} not asked the tick before, {} gone, "
                     "{} physics not ready, {} not held, {} paused, {} no view, {} refused, {} "
                     "jumped, {} not asked (left to MoveBody); {} taken over from MoveBody, {} "
                     "handed back to it; script ticks in another engine frame than its moment {}",
                     g_early.load() ? "on" : "off", c.moved, c.stale, c.gone, c.notReady, c.notHeld,
                     c.paused, c.noView, c.refused, c.jumped, c.unasked, c.tookOver, c.handedBack,
                     g_frameSplits.load());
}

bool WatchRideCamera(bool on) {
  if (on && !Running()) {
    if (FeatureIsOn(feature::kRideFrame))
      FeatureOff(feature::kRideFrame, "the game never ran our PreBuckets update");
    return false;
  }
  g_watch = on;
  log::Info("ride frame: camera watch {}", on ? "on" : "off");
  return true;
}

void RideCameraCar(const RED4ext::Handle<RED4ext::ent::Entity> &car) {
  g_scriptTicks.fetch_add(1, std::memory_order_relaxed);

  std::scoped_lock lock(g_lock);
  // The tick must be in the engine frame our PreBuckets ran in (moved or
  // not): in another, it draws for another moment than the early move did.
  if (g_notedFrame.load(std::memory_order_relaxed) == g_frame.load() &&
      g_notedEngineFrame.load(std::memory_order_relaxed) != Runtime::Get().EngineFrame())
    g_frameSplits.fetch_add(1, std::memory_order_relaxed);
  const auto hash = HashOf(car.instance);
  g_watchedHash = hash;
  if (hash == g_watchHash)
    return;
  g_watchHash = hash;
  g_watchCar = car;
}

namespace {
void NoteTarget(float x, float y, float z, char by) {
  std::scoped_lock lock(g_targetLock);
  g_targetX = x;
  g_targetY = y;
  g_targetZ = z;
  g_targetBy = by;
  g_targetFrame = g_frame.load();
}
} // namespace

void CountScriptMove(const RED4ext::ent::Entity *car, float x, float y, float z, float i, float j,
                     float k, float r) {
  const auto hash = HashOf(car);
  {
    std::scoped_lock lock(g_lock);
    const float p[3]{x, y, z}, q[4]{i, j, k, r};
    g_sent.Script(hash, g_ask.carHash, p, q);
  }
  if (hash && hash == g_watchedHash.load(std::memory_order_relaxed)) {
    g_scriptMoves.fetch_add(1, std::memory_order_relaxed);
    NoteTarget(x, y, z, 's');
  }
}

bool DumpRideCamera(std::int32_t frames) {
  if (!g_watch.load())
    return false;
  g_dumpLeft = std::clamp(frames, 0, 600);
  return true;
}

std::string RideCameraReport() {
  std::scoped_lock lock(g_lock);
  return g_cameraLine;
}
} // namespace tandem::plugin::engine

RTTI_DEFINE_CLASS(tandem::plugin::engine::TandemRideFrame, "TandemRideFrame", {});
