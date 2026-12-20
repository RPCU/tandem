#include "tandem/remote_views.hpp"

namespace tandem::remote_views {
namespace {
constexpr auto kRemote = proto::ActivityKind::Remote;
constexpr std::int32_t kRemoteKind = static_cast<std::int32_t>(kRemote);

const proto::Activity *RemoteOf(const Others &others, proto::PlayerId player) {
  const auto it = others.find(player);
  return it != others.end() && it->second.kind == kRemote ? &it->second : nullptr;
}
} // namespace

std::int32_t SortOf(bool held, bool camera, bool turret, bool car, bool optics) {
  using enum proto::RemoteSort;
  if (held)
    return static_cast<std::int32_t>(camera ? Camera : (turret ? Turret : Device));
  if (car)
    return static_cast<std::int32_t>(Vehicle);
  return optics ? static_cast<std::int32_t>(Optics) : kNone;
}

bool IsOwnRestriction(bool noCameraControl, bool noMovement, bool on, std::int32_t sort,
                      bool quest) {
  if (!on || quest || sort == static_cast<std::int32_t>(proto::RemoteSort::Vehicle))
    return false;
  return noCameraControl ||
         (noMovement && sort == static_cast<std::int32_t>(proto::RemoteSort::Optics));
}

Point Centre(bool on, Point view, Point body) { return on ? view : body; }

std::int32_t SortOf(const Others &others, proto::PlayerId player) {
  const auto *state = RemoteOf(others, player);
  return state ? static_cast<std::int32_t>(state->entry) : kNone;
}

Point ViewOf(const Others &others, proto::PlayerId player) {
  const auto *state = RemoteOf(others, player);
  const auto view = state ? activity::ViewOf(*state) : std::nullopt;
  return view ? Point{view->x, view->y, view->z, 1.0f} : Point{};
}

Point CentreOf(const Others &others, proto::PlayerId player, Point body) {
  const auto view = ViewOf(others, player);
  return view.w != 0.0f ? view : body;
}

bool Seated(bool inVehicle, bool remoteSlot) { return inVehicle && !remoteSlot; }

proto::PlayerId RemoteDriverOf(const Others &others, std::uint32_t traffic) {
  if (traffic == 0)
    return 0;
  for (const auto &[id, state] : others)
    if (activity::RemoteCar(state) == traffic)
      return state.player;
  return 0;
}

proto::PlayerId TakenBy(proto::PlayerId you, proto::PlayerId copyOwner,
                        proto::PlayerId remoteDriver) {
  if (you == 0)
    return 0;
  return copyOwner != 0 ? copyOwner : remoteDriver;
}

bool RefusedTheirs(proto::PlayerId player, proto::PlayerId copyOwner, proto::PlayerId carOwner) {
  return copyOwner == player && carOwner == 0;
}

bool OurOwnCar(proto::PlayerId copyOwner, std::uint32_t shared, bool playerVehicle, bool taken) {
  return copyOwner == 0 && shared == 0 && (playerVehicle || taken);
}

Change Changed(std::int32_t lastSort, bool sameObject, bool on, std::int32_t sort) {
  if (sort == lastSort && sameObject)
    return Change::Same;
  if (on)
    return Change::Viewing;
  return lastSort >= 0 ? Change::Back : Change::Store;
}

bool SayUnshared(bool on, std::int32_t sort, bool sensor, bool said) {
  return on && sort == static_cast<std::int32_t>(proto::RemoteSort::Device) && !said && !sensor;
}

Say SayView(std::int32_t lastKind, std::int32_t lastEntry, std::int32_t entry,
            std::uint64_t lastDevice, std::uint64_t device, std::uint32_t lastTraffic,
            std::uint32_t traffic, float moved) {
  if (lastKind == kRemoteKind && entry == lastEntry && device == lastDevice &&
      traffic == lastTraffic && moved < kResendMetres)
    return Say::Hold;
  return lastKind != kRemoteKind || device != lastDevice ? Say::New : Say::Again;
}

float SelfFactor(float factor, bool still, bool remote) {
  if (still)
    factor = 1.0f;
  if (factor < 0.999f && remote)
    factor = 1.0f;
  return factor;
}
} // namespace tandem::remote_views
