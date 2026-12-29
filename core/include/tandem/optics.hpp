#pragma once

// Through a partner's optics (docs/architecture/remote-views.md, "Through a
// partner's optics"; engine facts: research/engine/devices.md §13.414): a
// linked V looks through another player's eyes, a remote view of its own
// (its Activity: ActivityKind::Remote, RemoteSort::Optics, `device` that
// player), and scans and quickhacks what it sees there with its own deck.
// The watched player's game streams its view (proto::OpticsView) to its
// watchers alone. The rules of scripts/tandem/Optics.reds, as functions of
// what the games say: the scripts read the game into these values, ask
// (plugin/src/optics_natives.cpp, `TandemOpticsRules`) and act on the
// answer; the endpoint asks WatchersOf and Looks. Floats are the script's
// `Float`. Pure: any thread may call them.

#include "tandem/protocol.hpp"

#include <cstdint>
#include <map>
#include <string>
#include <vector>

namespace tandem::optics {
// How far the partner's V may stand from ours (m): a view farther than a
// remote view counts for (regions::kViewReach) links no NPCs there, and our
// game streams no world that far. One looking lets go past kLeaveReach.
inline constexpr float kReach = 200.f;
inline constexpr float kLeaveReach = 220.f;
// The view streams at 30 a second at most (the endpoint paces it).
inline constexpr std::uint64_t kViewEveryUs = 33'000;
// No view for this long (a private scene, a loading screen, a game gone
// quiet): the look ends.
inline constexpr float kSilentSeconds = 3.f;
// The camera sits this far ahead of the partner's eyes along the view: its
// puppet's head and hit shapes behind it, never the look-at's first hit.
inline constexpr float kEyeAhead = 0.3f;
// How far the watcher may turn its gaze off the partner's (degrees), and the
// steepest a view may look up or down.
inline constexpr float kMaxTurnYaw = 70.f, kMaxTurnPitch = 45.f, kMaxPitch = 85.f;
// Degrees per unit of a mouse axis and of a pad's stick, the camera
// takeover's own (TakeOverControlSystem.OnAction, §13.414), divided by the
// zoom.
inline constexpr float kMouseDegrees = 0.1f, kPadDegrees = 3.5f;

// Why a look may not begin, or ends.
enum class Why : std::int32_t {
  Yes = 0,
  NoSession = 1, // no session, or the partner is no player of it here
  NotLinked = 2, // our link with it does not hold (both consent)
  Elsewhere = 3, // it is in another world (a braindance, cyberspace, Johnny)
  Far = 4,       // its V beyond kReach of ours (kLeaveReach to let go)
  Busy = 5,      // our V: down or dead, in a vehicle, in a scene or a story moment, or in a
                 // remote view of its own (a camera, a turret, a car)
  Chained = 6,   // it looks through another player's optics itself
  Silent = 7,    // its view stopped coming for kSilentSeconds
};

// What the script reads of both Vs.
struct Ask {
  bool session{};       // in a session, the partner a player of it with a puppet here
  bool linked{};        // our link with it holds
  bool theyElsewhere{}; // the partner is in another world
  bool theyLook{};      // the partner looks through someone's optics itself
  float distance{};     // its V from ours (m; negative: not known, as Far)
  bool ourDown{};       // our V is down or dead
  bool ourMounted{};    // our V is in a vehicle
  bool ourScene{};      // our V is in a scene, a story moment, or watches one
  bool ourRemote{};     // our V is in a remote view of its own
  float silent{};       // seconds since its view last came, or since the look began
};
// May a look through the partner's optics begin?
Why MayLook(const Ask &ask);
// Each tick while looking: does it go on? (The same, but a little farther,
// and the view must keep coming.)
Why KeepLooking(const Ask &ask);
// The text key (scripts/tandem/Text.reds) that says why, for the player.
const char *KeyOf(Why why);

// An Activity that looks through `target`'s optics.
bool Looks(const proto::Activity &activity, proto::PlayerId target);
// The player whose optics it looks through (kNoPlayer: none).
proto::PlayerId TargetOf(const proto::Activity &activity);
// The players looking through `player`'s optics, in player order.
std::vector<proto::PlayerId>
WatchersOf(const std::map<proto::PlayerId, proto::Activity> &activities, proto::PlayerId player);

// Our game streams its view while someone looks through it (`watchers`),
// never from a private scene nor from another world.
bool Shares(std::int32_t watchers, bool privateScene, bool elsewhere);

// Our eyes jumped from one frame's view to the next, `seconds` later (a
// teleport, a car's camera from the seat to behind the car): the watcher's
// picture jumps too. Not a scene's rule (scene::IsCut: a camera on a dolly):
// eyes ride in cars and turn as fast as a mouse, and a view told as a cut is
// not blended, so the picture stood still between two views.
bool EyesJump(const proto::Vec3 &from, const proto::Vec3 &to, float seconds);

// How long the watcher's picture goes on without a new view, as the partner's
// body does (sync::Track::kExtrapolateUs).
inline constexpr std::uint64_t kCarryUs = 250'000;

// How smooth a look was, counted as it runs and told in one line as the
// stream ends: the views that came, those lost and those that came after a
// later one, the longest wait between two; the frames drawn, those drawn past
// the newest view (carried on) and those past kCarryUs too (the picture held),
// and the largest jolt: how far a frame was from where the one before was
// going (m; a jump of the eyes is none).
class LookStats {
public:
  static constexpr std::uint64_t kLongGapUs = 100'000;
  // A view, `kept` when it is newer than all before.
  void Heard(std::uint32_t seq, std::uint64_t nowUs, bool kept);
  // A frame drawn at the stream's `momentUs`, its newest view at `newestUs`.
  void Drawn(std::uint64_t momentUs, std::uint64_t newestUs, const proto::Vec3 &at);
  std::uint32_t Views() const { return m_views; }
  std::uint32_t Lost() const;
  std::uint32_t Late() const { return m_late; }
  std::uint32_t LongGaps() const { return m_longGaps; }
  std::uint64_t LongestGapUs() const { return m_longestGapUs; }
  std::uint32_t Frames() const { return m_frames; }
  std::uint32_t Carried() const { return m_carried; }
  std::uint32_t Held() const { return m_held; }
  float Jolt() const { return m_jolt; }
  // Seconds from the first view to the last.
  float Seconds() const;
  // "412 over 20.1 s (20.5 a second), 9 lost, 2 late, ..."
  std::string Text() const;

private:
  std::uint32_t m_views{}, m_late{}, m_longGaps{}, m_frames{}, m_carried{}, m_held{};
  std::uint32_t m_firstSeq{}, m_lastSeq{};
  std::uint64_t m_firstUs{}, m_lastUs{}, m_longestGapUs{}, m_longestPastUs{};
  std::uint64_t m_drawnUs{};
  proto::Vec3 m_at{}, m_velocity{}; // of the frame before, m/s
  int m_known{};                    // frames in a row (2: its velocity is known)
  float m_jolt{};
};

// The watcher's gaze off the partner's (degrees; left and up positive).
struct Turn {
  float yaw{}, pitch{};
  friend bool operator==(const Turn &, const Turn &) = default;
};
// One input of the camera's axes: horizontal (CameraMouseX, CameraX) or
// vertical (`vertical`: CameraMouseY, CameraY), a mouse's or a pad's,
// scaled as the takeover scales it (by the zoom, never below 1), clamped.
Turn Turned(Turn turn, bool vertical, float value, bool mouse, float zoom);

// Where our camera goes: the partner's view (its place and orientation)
// turned by `turn` without roll (its own yaw and pitch, plus the turn, the
// pitch held within kMaxPitch), kEyeAhead ahead along that gaze.
struct Eye {
  proto::Vec3 position;
  proto::Quat orientation;
};
Eye EyeOf(const proto::Vec3 &position, const proto::Quat &view, Turn turn);
// A view's pitch (radians, up positive) as EyeOf reads it.
float PitchOf(const proto::Quat &q);

// What the look-at follows while looking (where the targeting system's
// look-at lies against the two rays: the optics camera's, `at` along
// `forward`, and our own V's eyes, `own` along `ownForward`).
enum class Follows : std::int32_t {
  Nothing = 0, // no look-at (nothing within reach)
  Optics = 1,  // within 1.5 m of the optics camera's ray, nearer it than our own
  Own = 2,     // our own V's eyes': quickhacks would not reach what the optics show
  Neither = 3,
};
Follows FollowsOf(bool found, const proto::Vec3 &lookAt, const proto::Vec3 &at,
                  const proto::Vec3 &forward, const proto::Vec3 &own,
                  const proto::Vec3 &ownForward);
} // namespace tandem::optics
