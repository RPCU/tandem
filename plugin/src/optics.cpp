#include "optics.hpp"

#include <utility>

namespace tandem::plugin {
Optics &Optics::Get() {
  static Optics optics;
  return optics;
}

void Optics::Submit(const scene::CameraView &view, std::uint64_t nowUs) {
  std::lock_guard _(m_lock);
  const bool first = m_lastUs == 0 || nowUs < m_lastUs || nowUs - m_lastUs > 1'000'000;
  const bool cut = first || scene::IsCut(m_last, view, static_cast<float>(nowUs - m_lastUs) / 1e6f);
  m_last = view;
  m_lastUs = nowUs;
  // The stream's number and order are the endpoint's (SendOpticsView).
  proto::OpticsView out{.camera = scene::PackCamera(1, view, cut)};
  m_cutOwed = m_cutOwed || cut;
  m_out = out;
}

std::optional<proto::OpticsView> Optics::Take() {
  std::lock_guard _(m_lock);
  auto out = std::exchange(m_out, std::nullopt);
  if (out && std::exchange(m_cutOwed, false))
    out->camera.flags |= proto::kCameraCut;
  return out;
}

void Optics::Push(const proto::OpticsView &view, std::uint64_t nowUs) {
  std::lock_guard _(m_lock);
  auto &entry = m_tracks[view.player];
  if (entry.track.Push(view.camera))
    entry.heardUs = nowUs;
}

bool Optics::ViewOf(proto::PlayerId player, std::uint64_t nowUs, scene::CameraView &out,
                    float &age) {
  std::lock_guard _(m_lock);
  const auto it = m_tracks.find(player);
  if (it == m_tracks.end() || it->second.heardUs == 0) {
    age = -1.f;
    return false;
  }
  age = nowUs >= it->second.heardUs ? static_cast<float>(nowUs - it->second.heardUs) / 1e6f : 0.f;
  return it->second.track.At(nowUs, out);
}

void Optics::Forget(proto::PlayerId player) {
  std::lock_guard _(m_lock);
  m_tracks.erase(player);
}

void Optics::Clear() {
  std::lock_guard _(m_lock);
  m_tracks.clear();
  m_out.reset();
  m_cutOwed = false;
  m_lastUs = 0;
}
} // namespace tandem::plugin
