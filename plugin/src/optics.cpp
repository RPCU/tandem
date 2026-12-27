#include "optics.hpp"

#include "tandem/optics.hpp"

#include <utility>

namespace tandem::plugin {
Optics &Optics::Get() {
  static Optics optics;
  return optics;
}

void Optics::Submit(const scene::CameraView &view, std::uint64_t nowUs) {
  std::lock_guard _(m_lock);
  const bool first = m_lastUs == 0 || nowUs < m_lastUs || nowUs - m_lastUs > 1'000'000;
  const bool cut = first || optics::EyesJump(m_last.position, view.position,
                                             static_cast<float>(nowUs - m_lastUs) / 1e6f);
  m_last = view;
  m_lastUs = nowUs;
  // The stream's number and order are the endpoint's (SendOpticsView).
  proto::OpticsView out{.camera = scene::PackCamera(1, view, cut)};
  out.camera.timeUs = nowUs;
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

bool Optics::Push(const proto::OpticsView &view, std::uint64_t nowUs) {
  std::lock_guard _(m_lock);
  auto &entry = m_tracks[view.player];
  if (!entry.track.Push(view.camera, nowUs))
    return false;
  entry.heardUs = nowUs;
  if (entry.views++ > 0)
    return false;
  entry.sinceUs = nowUs;
  return true;
}

namespace {
Optics::Ended EndOf(proto::PlayerId player, std::uint32_t views, std::uint64_t sinceUs,
                    std::uint64_t heardUs) {
  return {player, views, heardUs > sinceUs ? static_cast<float>(heardUs - sinceUs) / 1e6f : 0.f};
}
} // namespace

std::vector<Optics::Ended> Optics::Quiet(std::uint64_t nowUs) {
  std::vector<Ended> out;
  std::lock_guard _(m_lock);
  for (auto &[player, entry] : m_tracks)
    if (entry.views > 0 && nowUs >= entry.heardUs && nowUs - entry.heardUs > kQuietUs) {
      out.push_back(EndOf(player, entry.views, entry.sinceUs, entry.heardUs));
      entry.views = 0;
    }
  return out;
}

bool Optics::ViewOf(proto::PlayerId player, std::uint64_t nowUs, std::uint64_t momentUs,
                    scene::CameraView &out, float &age) {
  std::lock_guard _(m_lock);
  const auto it = m_tracks.find(player);
  if (it == m_tracks.end() || it->second.heardUs == 0) {
    age = -1.f;
    return false;
  }
  age = nowUs >= it->second.heardUs ? static_cast<float>(nowUs - it->second.heardUs) / 1e6f : 0.f;
  return momentUs != 0 ? it->second.track.AtMoment(momentUs, out) : it->second.track.At(nowUs, out);
}

std::optional<Optics::Ended> Optics::Forget(proto::PlayerId player) {
  std::lock_guard _(m_lock);
  std::optional<Ended> out;
  if (const auto it = m_tracks.find(player); it != m_tracks.end()) {
    if (it->second.views > 0)
      out = EndOf(player, it->second.views, it->second.sinceUs, it->second.heardUs);
    m_tracks.erase(it);
  }
  return out;
}

std::vector<Optics::Ended> Optics::Clear() {
  std::lock_guard _(m_lock);
  std::vector<Ended> out;
  for (const auto &[player, entry] : m_tracks)
    if (entry.views > 0)
      out.push_back(EndOf(player, entry.views, entry.sinceUs, entry.heardUs));
  m_tracks.clear();
  m_out.reset();
  m_cutOwed = false;
  m_lastUs = 0;
  return out;
}
} // namespace tandem::plugin
