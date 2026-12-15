// Bosses' rules (tandem/bosses.hpp; docs/architecture/bosses.md):
// `TandemBossRules` static functions, declared on the script side in
// scripts/tandem/BossNatives.reds: keep the two in sync
// (tools/check-natives.py reads every pair). Pure: they only convert and
// call core, any thread may call them.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "tandem/bosses.hpp"

#include <RedLib.hpp>

#include <cstdint>
#include <string_view>
#include <vector>

namespace tandem::plugin {
namespace {
// A record's name (hash and length), as the script compares TweakDBIDs.
std::uint64_t Key(const Red::TweakDBID &id) {
  return static_cast<std::uint64_t>(id.name.hash) |
         (static_cast<std::uint64_t>(id.name.length) << 32);
}

std::vector<std::uint64_t> Keys(const Red::DynArray<Red::TweakDBID> &ids) {
  std::vector<std::uint64_t> out;
  out.reserve(ids.size());
  for (const auto &id : ids)
    out.push_back(Key(id));
  return out;
}

template <typename T> std::vector<T> Values(const Red::DynArray<T> &values) {
  return {values.begin(), values.end()};
}
} // namespace

struct TandemBossRules : Red::IScriptable {
  // What a boss is to us (bosses::KindOf): "boss", "chimera", "cerberus",
  // "maxtac", "" none.
  static Red::CString Kind(bool chimera, bool cerberus, bool boss, bool maxtac) {
    return Red::CString(bosses::Name(bosses::KindOf(chimera, cerberus, boss, maxtac)).data());
  }

  // A status effect mirrored on a boss's proxies (bosses::Mirrors); `type`:
  // its gamedataStatusEffectType's name.
  static bool Mirrors(bool beingHacked, bool quickhack, bool daemon, bool interrupts,
                      Red::CString type) {
    return bosses::Mirrors({.beingHacked = beingHacked,
                            .quickhack = quickhack,
                            .daemon = daemon,
                            .interrupts = interrupts,
                            .type = type.c_str()});
  }

  // Owner, each tick (bosses::SayState): 1 say it, 2 it changed.
  static std::int32_t SayState(Red::DynArray<Red::TweakDBID> effects,
                               Red::DynArray<Red::TweakDBID> sentEffects,
                               Red::DynArray<std::int32_t> spots,
                               Red::DynArray<std::int32_t> sentSpots, float now, float sentAt) {
    const auto a = Keys(effects), b = Keys(sentEffects);
    const auto c = Values(spots), d = Values(sentSpots);
    const auto said = bosses::SayState(a, b, c, d, now, sentAt);
    return (said.say ? 1 : 0) | (said.changed ? 2 : 0);
  }

  // A proxy may wear its owner's word now (bosses::WearReady).
  static bool WearReady(float wordHealth, float health, float now, float pendingSince) {
    return bosses::WearReady(wordHealth, health, now, pendingSince);
  }

  // A proxy's weak spot against its owner's (bosses::SpotFor): 0 keep, 1
  // break, 2 lower to the owner's.
  static std::int32_t SpotFor(std::int32_t said, float here, bool dead) {
    return static_cast<std::int32_t>(bosses::SpotFor(said, here, dead));
  }

  // The game's boss bar on our HUD for it (bosses::BarWanted).
  static bool BarWanted(bool fighting, float distance, bool hostile, bool hidden) {
    return bosses::BarWanted(fighting, distance, hostile, hidden);
  }

  // What we queue on our V for its bar (bosses::BarFor): 0 nothing, 1 ask
  // it, 2 end it.
  static std::int32_t BarFor(bool said, bool held, bool alive, bool fighting, float distance,
                             bool hostile, bool hidden) {
    return static_cast<std::int32_t>(
        bosses::BarFor(said, held, alive, fighting, distance, hostile, hidden));
  }

  // Our V was hurt (bosses::Hurt).
  static bool Hurt(float last, float now) { return bosses::Hurt(last, now); }

  // The fighting boss nearest our V (bosses::NearestFighting): its index, -1 none.
  static std::int32_t NearestFighting(Red::DynArray<bool> fighting,
                                      Red::DynArray<float> distances) {
    const std::vector<bool> f(fighting.begin(), fighting.end());
    const auto d = Values(distances);
    return bosses::NearestFighting(f, d);
  }

  // Whom it fought most (bosses::MainTarget): 0 nobody.
  static std::uint32_t MainTarget(Red::DynArray<std::uint32_t> players,
                                  Red::DynArray<float> seconds) {
    const auto p = Values(players);
    const auto s = Values(seconds);
    return bosses::MainTarget(p, s);
  }

  // The V whose fire broke a weak spot is given the fight (bosses::SpotCredit).
  static bool SpotCredit(std::uint32_t by, float now, float at) {
    return bosses::SpotCredit(by, now, at);
  }

  // Both in a workspot this near: a paired animation (bosses::kPairedWithin).
  static float PairedWithin() { return bosses::kPairedWithin; }

  // Its phase from its effects (bosses::PhaseOf).
  static std::int32_t PhaseOf(Red::DynArray<Red::TweakDBID> effects) {
    const auto ids = Keys(effects);
    return bosses::PhaseOf(ids);
  }

  // What the bosses' own AI asks of the player, asked of a remote V.
  static bool InSmasherView(float angleDegrees) { return bosses::InSmasherView(angleDegrees); }
  static bool CerberusDetects(float detection) { return bosses::CerberusDetects(detection); }
  static bool CloakedSeen(bool cloaked, float detection) {
    return bosses::CloakedSeen(cloaked, detection);
  }

  // A proxy plays its owner's AI event (bosses::PlaysAiEvent).
  static bool PlaysAiEvent(bool firstWord, bool pulse) {
    return bosses::PlaysAiEvent(firstWord, pulse);
  }

  RTTI_IMPL_TYPEINFO(TandemBossRules);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace tandem::plugin

RTTI_DEFINE_CLASS(tandem::plugin::TandemBossRules, "TandemBossRules", {
  RTTI_METHOD(Kind);
  RTTI_METHOD(Mirrors);
  RTTI_METHOD(SayState);
  RTTI_METHOD(WearReady);
  RTTI_METHOD(SpotFor);
  RTTI_METHOD(BarWanted);
  RTTI_METHOD(BarFor);
  RTTI_METHOD(Hurt);
  RTTI_METHOD(NearestFighting);
  RTTI_METHOD(MainTarget);
  RTTI_METHOD(SpotCredit);
  RTTI_METHOD(PairedWithin);
  RTTI_METHOD(PhaseOf);
  RTTI_METHOD(InSmasherView);
  RTTI_METHOD(CerberusDetects);
  RTTI_METHOD(CloakedSeen);
  RTTI_METHOD(PlaysAiEvent);
});
