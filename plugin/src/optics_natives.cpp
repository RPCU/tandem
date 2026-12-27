// Through a partner's optics (docs/architecture/remote-views.md, "Through a
// partner's optics"): the rules of tandem/optics.hpp and the views of
// optics.hpp for scripts/tandem/Optics.reds. `TandemOpticsRules` static
// functions, declared on the script side in scripts/tandem/OpticsNatives.reds:
// keep the two in sync (tools/check-natives.py reads every pair). Game
// thread (the script tick); the others' activities are read from
// Activities' copy (its own lock, no engine call).

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "activity.hpp"
#include "optics.hpp"
#include "runtime.hpp"
#include "story.hpp"

#include "tandem/optics.hpp"

#include <RedLib.hpp>

#include <cstdint>

namespace tandem::plugin {
// Another player's view to show now (TandemOptics.View). Plain fields only
// (no Vector4 or Quaternion in a native struct).
struct TandemOpticsView {
  bool on{};
  float x{}, y{}, z{};
  float i{}, j{}, k{}, r{1.f};
  float fov{};
  // Seconds since its newest view came (negative: none heard).
  float age{-1.f};
};
static_assert(alignof(TandemOpticsView) <= 8, "the script VM aligns struct locals to 8");

// Where our camera goes (optics::EyeOf).
struct TandemOpticsEye {
  float x{}, y{}, z{};
  float i{}, j{}, k{}, r{1.f};
};
static_assert(alignof(TandemOpticsEye) <= 8, "the script VM aligns struct locals to 8");

namespace {
optics::Ask AskOf(bool session, bool linked, bool theyElsewhere, bool theyLook, float distance,
                  bool ourDown, bool ourMounted, bool ourScene, bool ourRemote, float silent) {
  return {.session = session,
          .linked = linked,
          .theyElsewhere = theyElsewhere,
          .theyLook = theyLook,
          .distance = distance,
          .ourDown = ourDown,
          .ourMounted = ourMounted,
          .ourScene = ourScene,
          .ourRemote = ourRemote,
          .silent = silent};
}

proto::Vec3 ToVec(const Red::Vector4 &v) { return {v.X, v.Y, v.Z}; }

std::map<proto::PlayerId, proto::Activity> Others() {
  std::uint32_t changes = 0;
  return Activities::Get().Remote(changes);
}
} // namespace

struct TandemOpticsRules : Red::IScriptable {
  // May a look through the partner's optics begin (optics::MayLook), does it
  // go on (KeepLooking): 0 yes, else optics::Why.
  static std::int32_t MayLook(bool session, bool linked, bool theyElsewhere, bool theyLook,
                              float distance, bool ourDown, bool ourMounted, bool ourScene,
                              bool ourRemote, float silent) {
    return static_cast<std::int32_t>(
        optics::MayLook(AskOf(session, linked, theyElsewhere, theyLook, distance, ourDown,
                              ourMounted, ourScene, ourRemote, silent)));
  }
  static std::int32_t KeepLooking(bool session, bool linked, bool theyElsewhere, bool theyLook,
                                  float distance, bool ourDown, bool ourMounted, bool ourScene,
                                  bool ourRemote, float silent) {
    return static_cast<std::int32_t>(
        optics::KeepLooking(AskOf(session, linked, theyElsewhere, theyLook, distance, ourDown,
                                  ourMounted, ourScene, ourRemote, silent)));
  }
  // Its text key (Text.reds).
  static Red::CString KeyOf(std::int32_t why) {
    return Red::CString(optics::KeyOf(static_cast<optics::Why>(why)));
  }

  // The players looking through our optics now (their activities).
  static Red::DynArray<std::uint32_t> Watchers() {
    Red::DynArray<std::uint32_t> out;
    const auto you = Runtime::Get().You();
    if (you == proto::kNoPlayer)
      return out;
    for (const auto player : optics::WatchersOf(Others(), you))
      out.EmplaceBack(player);
    return out;
  }
  // Whose optics another player looks through (0: none).
  static std::uint32_t TargetOf(std::uint32_t player) {
    const auto others = Others();
    const auto it = others.find(player);
    return it == others.end() ? proto::kNoPlayer : optics::TargetOf(it->second);
  }

  // Our view now (the active camera), for those looking through it: false
  // when it is not sent (nobody looks, a private scene, another world).
  static bool Submit(float x, float y, float z, float i, float j, float k, float r, float fov,
                     bool elsewhere) {
    const auto watchers =
        static_cast<std::int32_t>(optics::WatchersOf(Others(), Runtime::Get().You()).size());
    if (!optics::Shares(watchers, Story::Get().Private(), elsewhere))
      return false;
    // (Stamped with its frame, as our V's state and our car's.)
    Optics::Get().Submit({{x, y, z}, {i, j, k, r}, fov}, Runtime::Get().FrameStampUs());
    return true;
  }

  // Another player's view, drawn now (on false: none, or its stream stopped).
  static TandemOpticsView View(std::uint32_t player) {
    TandemOpticsView out;
    scene::CameraView view;
    auto &runtime = Runtime::Get();
    out.on = Optics::Get().ViewOf(player, runtime.HostNowUs(), runtime.DrawnMomentUs(player), view,
                                  out.age);
    if (out.on) {
      out.x = view.position.x;
      out.y = view.position.y;
      out.z = view.position.z;
      out.i = view.orientation.i;
      out.j = view.orientation.j;
      out.k = view.orientation.k;
      out.r = view.orientation.r;
      out.fov = view.fov;
    }
    return out;
  }

  // Our gaze off the partner's (X yaw, Y pitch, degrees) after one input of
  // the camera's axes (optics::Turned).
  static Red::Vector4 Turned(float yaw, float pitch, bool vertical, float value, bool mouse,
                             float zoom) {
    const auto turn = optics::Turned({yaw, pitch}, vertical, value, mouse, zoom);
    return {turn.yaw, turn.pitch, 0.f, 0.f};
  }
  // Where our camera goes: the partner's view turned (optics::EyeOf).
  static TandemOpticsEye EyeOf(float x, float y, float z, float i, float j, float k, float r,
                               float yaw, float pitch) {
    const auto eye = optics::EyeOf({x, y, z}, {i, j, k, r}, {yaw, pitch});
    return {eye.position.x,    eye.position.y,    eye.position.z,   eye.orientation.i,
            eye.orientation.j, eye.orientation.k, eye.orientation.r};
  }
  // What the look-at follows (optics::Follows: 0 nothing, 1 the optics
  // camera's ray, 2 our own V's eyes, 3 neither).
  static std::int32_t Follows(bool found, Red::Vector4 lookAt, Red::Vector4 at,
                              Red::Vector4 forward, Red::Vector4 own, Red::Vector4 ownForward) {
    return static_cast<std::int32_t>(optics::FollowsOf(
        found, ToVec(lookAt), ToVec(at), ToVec(forward), ToVec(own), ToVec(ownForward)));
  }

  RTTI_IMPL_TYPEINFO(TandemOpticsRules);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace tandem::plugin

RTTI_DEFINE_CLASS(tandem::plugin::TandemOpticsView, "TandemOpticsView", {
  RTTI_PROPERTY(on);
  RTTI_PROPERTY(x);
  RTTI_PROPERTY(y);
  RTTI_PROPERTY(z);
  RTTI_PROPERTY(i);
  RTTI_PROPERTY(j);
  RTTI_PROPERTY(k);
  RTTI_PROPERTY(r);
  RTTI_PROPERTY(fov);
  RTTI_PROPERTY(age);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemOpticsEye, "TandemOpticsEye", {
  RTTI_PROPERTY(x);
  RTTI_PROPERTY(y);
  RTTI_PROPERTY(z);
  RTTI_PROPERTY(i);
  RTTI_PROPERTY(j);
  RTTI_PROPERTY(k);
  RTTI_PROPERTY(r);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemOpticsRules, "TandemOpticsRules", {
  RTTI_METHOD(MayLook);
  RTTI_METHOD(KeepLooking);
  RTTI_METHOD(KeyOf);
  RTTI_METHOD(Watchers);
  RTTI_METHOD(TargetOf);
  RTTI_METHOD(Submit);
  RTTI_METHOD(View);
  RTTI_METHOD(Turned);
  RTTI_METHOD(EyeOf);
  RTTI_METHOD(Follows);
});
