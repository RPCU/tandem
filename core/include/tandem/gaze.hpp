#pragma once

// Our own look through another's eyes (docs/architecture/remote-views.md, "Our
// own look through their eyes"): the host's in a story moment (Spectate.reds)
// or a partner's optics (Optics.reds). The picture stands in their head and
// looks where they look, until the watcher turns it: then where the watcher
// looks, held in the world (in the vehicle they sit in, held to it), and back
// to theirs once let go. Their head and our parked V never turn with it. Pure,
// seconds and events in, a view out: the same at 30 frames a second and at 144.

#include "tandem/protocol.hpp"

#include <cstdint>

namespace tandem::gaze {
// Left alone this long, the look eases back to theirs, in this long.
inline constexpr float kHoldSeconds = 3.f, kBackSeconds = 0.7f;
// The steepest V's own first person looks (fppCameraParamSets.Default, 2.51).
inline constexpr float kMaxPitch = 80.f;
// A leaning head's horizon is level this long after our own look began.
inline constexpr float kLevelSeconds = 0.3f;
// A stick held says so every frame; one silent this long was let go.
inline constexpr float kStickSeconds = 0.1f;
// The next quickhack target is turned to in this long (HUDManager's AimRequest).
inline constexpr float kTowardSeconds = 0.1f;

// The player's own camera settings as the game keeps them (/controls/
// fppcameramouse, fppcamerapad) and its scales (SensitivityConfig.Base.mouse,
// .pad).
struct Settings {
  float mouseX{}, mouseY{}, padX{}, padY{};
  bool mouseInvertX{}, mouseInvertY{}, padInvertX{}, padInvertY{};
  float mouseScale{0.01f}, padScale{10.f};
  // The picture's, degrees (0: not known): through their scope the look slows.
  float fov{};
};
// Degrees left and up for a unit of each: a mouse's count, a second of a stick
// pushed full. As the game's first person camera (research devices.md §13.646).
struct Tune {
  float mouseX{-0.05f}, mouseY{0.05f}, padX{-100.f}, padY{100.f};
};
Tune TuneOf(const Settings &settings);

// May the watcher turn the picture? Not one that is the scene's: a cutscene
// (tier 5), or from tier 3 a camera out of the watched V's head.
bool Allowed(bool inHead, std::int32_t tier);

// What a view looks along (the engine's +Y turned).
proto::Vec3 Ahead(const proto::Quat &q);

struct Frame {
  proto::Quat view{}; // where they look
  bool rides{};       // they sit in the vehicle turned `car`
  proto::Quat car{};
  bool allowed{true};
  // The scanner is up, a quickhack is being chosen: the look stays.
  bool holds{};
  float seconds{}; // since the last frame
};

class Look {
public:
  void Clear();
  void SetTune(const Tune &tune) { m_tune = tune; }
  // One event of a camera axis (`vertical`: CameraMouseY or CameraY).
  void Input(bool vertical, bool mouse, float value);
  // So many degrees left and up.
  void Turn(float yaw, float pitch);
  // Turn to what stands at `to`, seen from `from`.
  void Toward(const proto::Vec3 &from, const proto::Vec3 &to);
  // The picture's orientation this frame.
  proto::Quat Step(const Frame &frame);
  // The picture is the watcher's look now, not theirs (easing back: no more).
  bool Turned() const { return m_mode == Mode::Own; }
  // Theirs again, wholly.
  bool Theirs() const { return m_mode == Mode::Theirs; }
  // Ours off theirs, as last drawn (degrees, left and up).
  float OffYaw() const { return m_offYaw; }
  float OffPitch() const { return m_offPitch; }

private:
  enum class Mode : std::uint8_t { Theirs, Own, Back };

  Mode m_mode{Mode::Theirs};
  Tune m_tune{};
  // Our look in the world's axes, or the vehicle's (`m_rides`), degrees.
  float m_yaw{}, m_pitch{};
  bool m_rides{};
  proto::Quat m_car{};
  float m_lean{}; // how much of their head's lean the picture has
  float m_idle{}, m_back{}, m_backYaw{}, m_backPitch{}, m_backLean{};
  float m_offYaw{}, m_offPitch{};
  // Since the last frame: a mouse's turn (degrees), the sticks and their age.
  float m_mouseYaw{}, m_mousePitch{};
  float m_stickX{}, m_stickY{}, m_stickXAge{1.f}, m_stickYAge{1.f};
  bool m_toward{}; // m_to: a direction in the world
  float m_towardLeft{};
  proto::Vec3 m_to{};
};
} // namespace tandem::gaze
