// A V's remote view (docs/architecture/remote-views.md): the rules of
// tandem/remote_views.hpp for scripts/tandem/RemoteView.reds and its callers.
// `TandemRemoteRules` static functions, declared on the script side in
// scripts/tandem/RemoteViewNatives.reds: keep the two in sync
// (tools/check-natives.py reads every pair). They only convert and ask core;
// the others' views are read from Activities' copy (its own lock, no engine
// call): any thread may call them (the takeover's hook, Hacks.reds).

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "activity.hpp"

#include "tandem/remote_views.hpp"

#include <RedLib.hpp>

#include <cstdint>

namespace tandem::plugin {
namespace {
remote_views::Point ToPoint(const Red::Vector4 &v) { return {v.X, v.Y, v.Z, v.W}; }
Red::Vector4 ToVector(const remote_views::Point &p) { return {p.x, p.y, p.z, p.w}; }

remote_views::Others Others() {
  std::uint32_t changes = 0;
  return Activities::Get().Remote(changes);
}

bool IsRemote(Red::CName slot) { return slot == Red::CName(remote_views::kRemoteSlot); }
} // namespace

struct TandemRemoteRules : Red::IScriptable {
  // What our V controls (remote_views::SortOf): 1 camera, 2 turret, 4
  // another device the takeover holds (`held`), 3 a car driven remotely, 5 a
  // partner's eyes (`optics`); -1 none.
  static std::int32_t Sort(bool held, bool camera, bool turret, bool car, bool optics) {
    return remote_views::SortOf(held, camera, turret, car, optics);
  }

  // The takeover's own NoCameraControl, our V's remote view (and, through a
  // partner's optics, its NoMovement).
  static bool IsOwnRestriction(bool noCameraControl, bool noMovement, bool on, std::int32_t sort,
                               bool questHeld) {
    return remote_views::IsOwnRestriction(noCameraControl, noMovement, on, sort, questHeld);
  }

  // Our V's time bubble's centre: `view` while it has one, else `body`.
  static Red::Vector4 Centre(bool on, Red::Vector4 view, Red::Vector4 body) {
    return ToVector(remote_views::Centre(on, ToPoint(view), ToPoint(body)));
  }

  // Another player's remote view: its sort (-1: none).
  static std::int32_t SortOf(std::uint32_t player) {
    return remote_views::SortOf(Others(), player);
  }
  // Where it is (W 0: none, or not said).
  static Red::Vector4 ViewOf(std::uint32_t player) {
    return ToVector(remote_views::ViewOf(Others(), player));
  }
  // Its time bubble's centre: its view while it says one, else `body`.
  static Red::Vector4 CentreOf(std::uint32_t player, Red::Vector4 body) {
    return ToVector(remote_views::CentreOf(Others(), player, ToPoint(body)));
  }

  // A seat (`inVehicle`) in a slot that is not the remote drive's.
  static bool Seated(bool inVehicle, Red::CName slot) {
    return remote_views::Seated(inVehicle, IsRemote(slot));
  }
  // A Seat's slot is our own car's driven remotely (kRemoteSlot; System.reds
  // SendSeat writes it as the literal n"tandemRemote", which puts the name in
  // the game's name pool for its log line).
  static bool IsRemoteSlot(Red::CName slot) { return IsRemote(slot); }

  // Who else drives this shared vehicle remotely (0: nobody).
  static std::uint32_t RemoteDriverOf(std::uint32_t traffic) {
    return remote_views::RemoteDriverOf(Others(), traffic);
  }
  // Whose a car is for a takeover (0: ours to take): `you` our player (0: no
  // session), `copyOwner` its copy's owner, `traffic` its shared id.
  static std::uint32_t CarHolder(std::uint32_t you, std::uint32_t copyOwner,
                                 std::uint32_t traffic) {
    return remote_views::TakenBy(you, copyOwner, remote_views::RemoteDriverOf(Others(), traffic));
  }
  // A refused takeover: the refusing player's own car (else it drives it).
  static bool RefusedTheirs(std::uint32_t player, std::uint32_t copyOwner, std::uint32_t carOwner) {
    return remote_views::RefusedTheirs(player, copyOwner, carOwner);
  }
  // The car our V drives remotely is a car of ours.
  static bool OurOwnCar(std::uint32_t copyOwner, std::uint32_t shared, bool playerVehicle,
                        bool taken) {
    return remote_views::OurOwnCar(copyOwner, shared, playerVehicle, taken);
  }

  // Our view sampled against the last: 0 the same, 1 changed (nothing to
  // say), 2 a new view, 3 back in its body.
  static std::int32_t Changed(std::int32_t lastSort, bool sameObject, bool on, std::int32_t sort) {
    return static_cast<std::int32_t>(remote_views::Changed(lastSort, sameObject, on, sort));
  }
  // A held device that is no sensor device, not said for it yet.
  static bool SayUnshared(bool on, std::int32_t sort, bool sensor, bool said) {
    return remote_views::SayUnshared(on, sort, sensor, said);
  }
  // Our remote view as an Activity: 0 as said, 1 said again, 2 a new one.
  static std::int32_t SayView(std::int32_t lastKind, std::int32_t lastEntry, std::int32_t entry,
                              std::uint64_t lastDevice, std::uint64_t device,
                              std::uint32_t lastTraffic, std::uint32_t traffic, float moved) {
    return static_cast<std::int32_t>(remote_views::SayView(lastKind, lastEntry, entry, lastDevice,
                                                           device, lastTraffic, traffic, moved));
  }

  // The factor our V is slowed by in another's bubble (`still`: dead or
  // mounted; `remote`: in a remote view).
  static float SelfFactor(float factor, bool still, bool remote) {
    return remote_views::SelfFactor(factor, still, remote);
  }

  RTTI_IMPL_TYPEINFO(TandemRemoteRules);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace tandem::plugin

RTTI_DEFINE_CLASS(tandem::plugin::TandemRemoteRules, "TandemRemoteRules", {
  RTTI_METHOD(Sort);
  RTTI_METHOD(IsOwnRestriction);
  RTTI_METHOD(Centre);
  RTTI_METHOD(SortOf);
  RTTI_METHOD(ViewOf);
  RTTI_METHOD(CentreOf);
  RTTI_METHOD(Seated);
  RTTI_METHOD(IsRemoteSlot);
  RTTI_METHOD(RemoteDriverOf);
  RTTI_METHOD(CarHolder);
  RTTI_METHOD(RefusedTheirs);
  RTTI_METHOD(OurOwnCar);
  RTTI_METHOD(Changed);
  RTTI_METHOD(SayUnshared);
  RTTI_METHOD(SayView);
  RTTI_METHOD(SelfFactor);
});
