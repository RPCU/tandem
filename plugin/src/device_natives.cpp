// A device's quickhack, on every copy (docs/architecture/devices.md;
// core tandem/devices.hpp): `TandemDeviceNative` static functions and the
// `TandemDeviceHack` struct, declared on the script side in
// scripts/tandem/DeviceNatives.reds: keep the two in sync
// (tools/check-natives.py reads every pair).
//
// QueueOurHack runs wherever the engine calls the `Notify` wrap (job
// threads while a save loads): it only appends plain values under a lock.
// The rest runs on the game thread; the rules only convert and call core.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "device_hacks.hpp"
#include "log.hpp"
#include "runtime.hpp"

#include "tandem/devices.hpp"
#include "tandem/session.hpp"

#include <RED4ext/Scripting/Natives/Generated/ent/EntityID.hpp>
#include <RedLib.hpp>

#include <cstdint>
#include <mutex>
#include <utility>
#include <vector>

namespace tandem::plugin {
// One hack for the script: ours (player 0, `left` its length) or another
// player's (`left` what is left of it now). Plain fields only: the script
// VM aligns struct locals to 8.
struct TandemDeviceHack {
  std::uint32_t player{};
  Red::EntityID entity;
  Red::CName cls;
  std::int32_t kind{}; // proto::DeviceHackKind
  Red::TweakDBID action;
  Red::TweakDBID program;
  float seconds{};
  float left{};
};
static_assert(alignof(TandemDeviceHack) <= 8, "the script VM aligns struct locals to 8");

namespace {
// Neither queue grows past this (nobody drains it: the main menu's world).
constexpr std::size_t kMaxQueued = 256;

std::mutex g_lock;
std::vector<device_hacks::Heard> g_heard;
std::vector<device_hacks::Ours> g_ours;
std::uint64_t g_dropped{};
} // namespace

namespace device_hacks {
void Push(const Heard &heard) {
  std::lock_guard lock(g_lock);
  if (g_heard.size() < kMaxQueued)
    g_heard.push_back(heard);
  else
    ++g_dropped;
}
} // namespace device_hacks

struct TandemDeviceNative : Red::IScriptable {
  // Any thread (the `Notify` wrap): our V's quickhack on a device, as its
  // state just started it. Only queued.
  static void QueueOurHack(Red::EntityID entity, Red::CName cls, std::int32_t kind,
                           Red::TweakDBID action, Red::TweakDBID program, float seconds) {
    if (kind < 0 || kind > static_cast<std::int32_t>(proto::kDeviceHackLast))
      return;
    std::lock_guard lock(g_lock);
    if (g_ours.size() >= kMaxQueued) {
      ++g_dropped;
      return;
    }
    g_ours.push_back({.entity = entity.hash,
                      .cls = cls.hash,
                      .kind = static_cast<proto::DeviceHackKind>(kind),
                      .action = action.value,
                      .program = program.value,
                      .seconds = seconds});
  }

  // Game thread: what our V hacked since the last call.
  static Red::DynArray<TandemDeviceHack> TakeOurHacks() {
    std::vector<device_hacks::Ours> taken;
    {
      std::lock_guard lock(g_lock);
      taken.swap(g_ours);
    }
    Red::DynArray<TandemDeviceHack> out;
    for (const auto &ours : taken)
      out.EmplaceBack(TandemDeviceHack{.entity = Red::EntityID(ours.entity),
                                       .cls = Red::CName(ours.cls),
                                       .kind = static_cast<std::int32_t>(ours.kind),
                                       .action = Red::TweakDBID(ours.action),
                                       .program = Red::TweakDBID(ours.program),
                                       .seconds = ours.seconds,
                                       .left = ours.seconds});
    return out;
  }

  // Game thread: our V's hack, to the session (Endpoint::SendDeviceHack).
  static void SendHack(Red::EntityID entity, Red::CName cls, std::int32_t kind,
                       Red::TweakDBID action, Red::TweakDBID program, float seconds) {
    if (kind < 0 || kind > static_cast<std::int32_t>(proto::kDeviceHackLast))
      return;
    Runtime::Get().SubmitDevice(proto::DeviceHack{.entity = entity.hash,
                                                  .cls = cls.hash,
                                                  .kind = static_cast<proto::DeviceHackKind>(kind),
                                                  .action = action.value,
                                                  .program = program.value,
                                                  .seconds = seconds});
  }

  // Game thread: the other players' hacks heard since the last call, each
  // with what is left of it now (devices::HackLeft); those over are gone.
  static Red::DynArray<TandemDeviceHack> TakeHacks() {
    std::vector<device_hacks::Heard> taken;
    std::uint64_t dropped = 0;
    {
      std::lock_guard lock(g_lock);
      taken.swap(g_heard);
      dropped = std::exchange(g_dropped, 0);
    }
    if (dropped > 0)
      log::Warn("devices: {} device hack(s) dropped (nobody took them)", dropped);
    Red::DynArray<TandemDeviceHack> out;
    const auto now = net::NowUs();
    for (const auto &heard : taken) {
      const auto waited = now > heard.heardUs ? now - heard.heardUs : 0;
      const auto left =
          devices::HackLeft(heard.hack.seconds, heard.hack.startUs, heard.hostNowUs + waited);
      if (!left)
        continue;
      out.EmplaceBack(TandemDeviceHack{.player = heard.hack.player,
                                       .entity = Red::EntityID(heard.hack.entity),
                                       .cls = Red::CName(heard.hack.cls),
                                       .kind = static_cast<std::int32_t>(heard.hack.kind),
                                       .action = Red::TweakDBID(heard.hack.action),
                                       .program = Red::TweakDBID(heard.hack.program),
                                       .seconds = heard.hack.seconds,
                                       .left = *left});
    }
    return out;
  }

  // The rules (devices::ReplayOf, SeenFlags, ToldFlags, Matches, Marked).
  static std::int32_t ReplayOf(bool loaded, float playingLeft) {
    return static_cast<std::int32_t>(devices::ReplayOf(loaded, playingLeft));
  }
  static bool Turned(bool controlled, bool attitudeChanged, bool questForced, bool questFriendly) {
    return devices::Turned(controlled, attitudeChanged, questForced, questFriendly);
  }
  static std::int32_t SeenFlags(std::int32_t flags, bool known, std::int32_t wanted,
                                float endedAgo) {
    return devices::SeenFlags(static_cast<std::uint16_t>(flags), known,
                              static_cast<std::uint16_t>(wanted), endedAgo);
  }
  static bool Matches(std::int32_t flags, std::int32_t wanted, bool exposedByDefault,
                      bool canPause) {
    return devices::Matches(static_cast<std::uint16_t>(flags), static_cast<std::uint16_t>(wanted),
                            exposedByDefault, canPause);
  }
  static bool ClosesItself(bool automaticDoor, std::int32_t flags, std::int32_t wanted) {
    return devices::ClosesItself(automaticDoor, static_cast<std::uint16_t>(flags),
                                 static_cast<std::uint16_t>(wanted));
  }
  static std::int32_t OwnFlags(bool automaticDoor, std::int32_t flags) {
    return devices::OwnFlags(automaticDoor, static_cast<std::uint16_t>(flags));
  }
  static bool CameraFeeds(bool combat, bool on, bool turned, float sinceFed) {
    return devices::CameraFeeds(combat, on, turned, sinceFed);
  }
  static std::int32_t LiftPause(std::int32_t movement, bool paused) {
    return devices::LiftPause(movement, paused);
  }
  static bool TellsHack(std::int32_t kind, bool started, bool byOurV) {
    return devices::TellsHack(kind, started, byOurV);
  }
  static bool OurHackEnds(float seconds, float until, float now) {
    return devices::OurHackEnds(seconds, until, now);
  }
  static std::int32_t ToldFlags(std::int32_t flags, float endedAgo) {
    return devices::ToldFlags(static_cast<std::uint16_t>(flags), endedAgo);
  }
  static bool Marked(std::int32_t status, std::int32_t flags, bool enemy, bool playing,
                     std::int32_t kind) {
    return devices::Marked(static_cast<std::int8_t>(status), static_cast<std::uint16_t>(flags),
                           enemy, playing, kind);
  }
  static float HackMarkLeast() { return devices::kHackMarkLeastS; }
  static float PrimeSeconds(std::int32_t kind, float left) {
    return devices::PrimeSeconds(kind, left);
  }
  static float HackLeast() { return devices::kHackLeastS; }
  static Red::DynArray<std::int32_t> ListedInvestigators(Red::DynArray<std::int32_t> groups,
                                                         Red::DynArray<float> distances) {
    const auto listed =
        devices::ListedInvestigators(std::vector<std::int32_t>(groups.begin(), groups.end()),
                                     std::vector<float>(distances.begin(), distances.end()));
    Red::DynArray<std::int32_t> out;
    for (const auto i : listed)
      out.EmplaceBack(i);
    return out;
  }
  static bool GlitchIsTheHacks(std::int32_t kind, float playingLeft) {
    return devices::GlitchIsTheHacks(kind, playingLeft);
  }
  static bool LiftRides(std::int32_t movement) { return devices::LiftRides(movement); }
  static std::int32_t LiftFloor(std::int32_t movement, std::int32_t target, std::int32_t active,
                                std::int32_t last) {
    return devices::LiftFloor(movement, target, active, last);
  }

  RTTI_IMPL_TYPEINFO(TandemDeviceNative);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace tandem::plugin

RTTI_DEFINE_CLASS(tandem::plugin::TandemDeviceHack, "TandemDeviceHack", {
  RTTI_PROPERTY(player);
  RTTI_PROPERTY(entity);
  RTTI_PROPERTY(cls);
  RTTI_PROPERTY(kind);
  RTTI_PROPERTY(action);
  RTTI_PROPERTY(program);
  RTTI_PROPERTY(seconds);
  RTTI_PROPERTY(left);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemDeviceNative, "TandemDeviceNative", {
  RTTI_METHOD(QueueOurHack);
  RTTI_METHOD(TakeOurHacks);
  RTTI_METHOD(SendHack);
  RTTI_METHOD(TakeHacks);
  RTTI_METHOD(ReplayOf);
  RTTI_METHOD(Turned);
  RTTI_METHOD(SeenFlags);
  RTTI_METHOD(ToldFlags);
  RTTI_METHOD(Matches);
  RTTI_METHOD(LiftPause);
  RTTI_METHOD(ClosesItself);
  RTTI_METHOD(OwnFlags);
  RTTI_METHOD(CameraFeeds);
  RTTI_METHOD(TellsHack);
  RTTI_METHOD(OurHackEnds);
  RTTI_METHOD(Marked);
  RTTI_METHOD(HackMarkLeast);
  RTTI_METHOD(PrimeSeconds);
  RTTI_METHOD(HackLeast);
  RTTI_METHOD(ListedInvestigators);
  RTTI_METHOD(GlitchIsTheHacks);
  RTTI_METHOD(LiftRides);
  RTTI_METHOD(LiftFloor);
});
