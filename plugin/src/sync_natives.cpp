// What scripts/tandem/Consistency.reds can call: `TandemSync` static
// functions and their structs (docs/architecture/consistency.md, Consistency). Declared
// on the script side in scripts/tandem/SyncNatives.reds: keep the two in
// sync (tools/check-natives.py reads every pair). All of these run on the
// game thread.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "mods.hpp"
#include "regions.hpp"
#include "runtime.hpp"

#include "tandem/interpolation.hpp"
#include "tandem/regions.hpp"

#include <RedLib.hpp>

#include <atomic>

namespace tandem::plugin {
// One NPC the host shares, where it is now (its track) or was announced.
// Plain fields only (the script VM aligns struct locals to 8).
struct TandemSyncNpc {
  std::uint32_t npc{};
  Red::TweakDBID record;
  Red::CName appearance;
  float x{}, y{}, z{};
  float yaw{};
  std::uint64_t variant{};
};
static_assert(alignof(TandemSyncNpc) <= 8, "the script VM aligns struct locals to 8");

// One player in the session.
struct TandemSyncPlayer {
  std::uint32_t player{};
  Red::CString name;
  std::int32_t body{};
};

struct TandemSync : Red::IScriptable {
  // Guest: every NPC the host shares as our session's record has it: the
  // proxies our game must show, no more, no less.
  static Red::DynArray<TandemSyncNpc> SharedNpcs() {
    auto &runtime = Runtime::Get();
    Red::DynArray<TandemSyncNpc> out;
    for (const auto &spawn : runtime.SharedNpcs()) {
      // As TakeNpcEvents: a character our game lacks, a vanilla one.
      const auto record = ModRecords::Get().Resolve(mods::Kind::Npc, spawn.record, spawn.hint,
                                                    regions::Announcer(spawn.npc));
      TandemSyncNpc npc{.npc = spawn.npc,
                        .record = Red::TweakDBID(record),
                        .appearance = Red::CName(record == spawn.record ? spawn.appearance : 0),
                        .x = spawn.position.x,
                        .y = spawn.position.y,
                        .z = spawn.position.z,
                        .yaw = spawn.yaw,
                        .variant = record == spawn.record ? spawn.variant : 0};
      // Where the host's states put it now, if they have.
      if (const auto view = runtime.ViewOf(kNpcPuppetBase + spawn.npc); view.valid) {
        npc.x = view.position.x;
        npc.y = view.position.y;
        npc.z = view.position.z;
        npc.yaw = view.yaw;
      }
      out.EmplaceBack(npc);
    }
    return out;
  }
  static bool IsNpcShared(std::uint32_t npc) { return Runtime::Get().IsNpcShared(npc); }
  static std::int32_t SharedNpcCount() {
    return static_cast<std::int32_t>(Runtime::Get().SharedNpcs().size());
  }

  // The players in the session (us too).
  static Red::DynArray<TandemSyncPlayer> Players() {
    Red::DynArray<TandemSyncPlayer> out;
    for (const auto &info : Runtime::Get().RosterPlayers())
      out.EmplaceBack(TandemSyncPlayer{.player = info.id,
                                       .name = Red::CString(info.name.c_str()),
                                       .body = static_cast<std::int32_t>(info.body)});
    return out;
  }
  static bool InSession(std::uint32_t player) { return Runtime::Get().InRoster(player); }

  // Our world was rebuilt around our V (proto::kEpoch*: 1 a loading screen,
  // 2 fast travel, 3 a time skip, 4 back from a standstill: photo mode).
  static void WorldRebuilt(std::int32_t reason) {
    ++RebuildCount();
    // A fast travel (said before its teleport): our V on its way from here,
    // not from the first sample that shows the jump. A side character's
    // conversation met in that gap began on a guest where the host's world
    // leads (a join's arrival, pair-listen-vendor, 2026-12-21).
    // Its spot, when the move knows it, follows (TandemAway.Arriving).
    if (reason == proto::kEpochFastTravel) {
      auto &tracker = Runtime::Get().Away();
      tracker.Arriving(net::NowUs());
      Regions::Get().SetOurPlace(tracker.OnItsWay(), tracker.Here());
    }
    if (reason >= proto::kEpochLoading && reason <= proto::kEpochFrozen)
      Runtime::Get().RequestEpoch(static_cast<std::uint8_t>(reason));
  }
  // How many times our world was rebuilt since the game started, in a
  // session or not: the NPCs' checks (Npcs.reds Check) take a change for a
  // world streamed again (a respawn's 10 s loading screen moved EngineTime
  // by under the 3 s gap they look for: respawn-point, 2026-11-22).
  static std::int32_t Rebuilds() { return RebuildCount().load(); }
  static std::atomic<std::int32_t> &RebuildCount() {
    static std::atomic<std::int32_t> count{0};
    return count;
  }

  RTTI_IMPL_TYPEINFO(TandemSync);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace tandem::plugin

RTTI_DEFINE_CLASS(tandem::plugin::TandemSyncNpc, "TandemSyncNpc", {
  RTTI_PROPERTY(npc);
  RTTI_PROPERTY(record);
  RTTI_PROPERTY(appearance);
  RTTI_PROPERTY(x);
  RTTI_PROPERTY(y);
  RTTI_PROPERTY(z);
  RTTI_PROPERTY(yaw);
  RTTI_PROPERTY(variant);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemSyncPlayer, "TandemSyncPlayer", {
  RTTI_PROPERTY(player);
  RTTI_PROPERTY(name);
  RTTI_PROPERTY(body);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemSync, "TandemSync", {
  RTTI_METHOD(SharedNpcs);
  RTTI_METHOD(IsNpcShared);
  RTTI_METHOD(SharedNpcCount);
  RTTI_METHOD(Players);
  RTTI_METHOD(InSession);
  RTTI_METHOD(WorldRebuilt);
  RTTI_METHOD(Rebuilds);
});
