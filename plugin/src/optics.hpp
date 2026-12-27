#pragma once

// Through a partner's optics, between the net thread and the game thread
// (scripts/tandem/Optics.reds through plugin/src/optics_natives.cpp;
// docs/architecture/remote-views.md, "Through a partner's optics"): our
// view to send (newest only, a cut kept owed until sent), and each other
// player's view as it streams in (scene::CameraTrack per player).

#include "tandem/protocol.hpp"
#include "tandem/scene.hpp"

#include <cstdint>
#include <map>
#include <mutex>
#include <optional>
#include <vector>

namespace tandem::plugin {
class Optics {
public:
  static Optics &Get();

  // Game thread: our view of this frame (its stamp `nowUs`, host clock); a jump from the last one
  // is a cut (optics::EyesJump). The others' views drawn at `momentUs`, the
  // host-clock moment its body or its car is drawn at here
  // (Runtime::DrawnMomentUs; 0: not known, by the stream's own delay): false
  // when none, or its stream stopped; `age` the seconds since its newest view
  // came (negative: none heard).
  void Submit(const scene::CameraView &view, std::uint64_t nowUs);
  bool ViewOf(proto::PlayerId player, std::uint64_t nowUs, std::uint64_t momentUs,
              scene::CameraView &out, float &age);

  // Net thread: ours to send (once), theirs as it comes (true: the first
  // view of a stream, after none for kQuietUs), a player gone, the
  // session's end.
  std::optional<proto::OpticsView> Take();
  bool Push(const proto::OpticsView &view, std::uint64_t nowUs);
  // A stream of another player's views that ended (none for kQuietUs, the
  // player gone, the session over): for one log line each, not one a view.
  struct Ended {
    proto::PlayerId player{};
    std::uint32_t views{};
    float seconds{};
  };
  static constexpr std::uint64_t kQuietUs = 1'000'000;
  std::vector<Ended> Quiet(std::uint64_t nowUs);
  std::optional<Ended> Forget(proto::PlayerId player);
  std::vector<Ended> Clear();

private:
  std::mutex m_lock;
  std::optional<proto::OpticsView> m_out;
  bool m_cutOwed{};
  scene::CameraView m_last;
  std::uint64_t m_lastUs{};
  struct Track {
    scene::CameraTrack track;
    std::uint64_t heardUs{};
    std::uint32_t views{};   // this stream's, 0: none running
    std::uint64_t sinceUs{}; // its first view's
  };
  std::map<proto::PlayerId, Track> m_tracks;
};
} // namespace tandem::plugin
