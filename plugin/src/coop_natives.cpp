// The co-op menu's rules (tandem/coop_menu.hpp; docs/architecture/coop-menu.md):
// `TandemCoopRules` static functions, declared on the script side in
// scripts/tandem/CoopNatives.reds: keep the two in sync
// (tools/check-natives.py reads every pair). Pure: they only convert and
// call core, any thread may call them.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "tandem/coop_menu.hpp"
#include "tandem/scaling.hpp"
#include "tandem/session_rules.hpp"
#include "tandem/wording.hpp"

#include <RedLib.hpp>

#include <atomic>
#include <cmath>
#include <cstdint>
#include <format>

namespace tandem::plugin {
namespace {
// How the last session as a guest ended (sessionrules::End): the one value
// here that is kept, across the load that takes a guest home.
std::atomic<std::int32_t> g_lastEnd{0};
} // namespace

struct TandemCoopRules : Red::IScriptable {
  // Where Back leads (coopmenu::Up).
  static std::int32_t Up(std::int32_t page) {
    return static_cast<std::int32_t>(coopmenu::Up(static_cast<coopmenu::Page>(page)));
  }
  // The page's fixed entries in order (coopmenu::Entries): TandemCoopAction's numbers.
  static Red::DynArray<std::int32_t> Entries(std::int32_t page, bool problems, bool inGame,
                                             bool inSession, bool hosting, bool code, bool campaign,
                                             bool fromMenu, bool hostKey, bool lastV,
                                             std::int32_t saves, bool waiting, bool done) {
    Red::DynArray<std::int32_t> out;
    for (const auto action : coopmenu::Entries({.page = static_cast<coopmenu::Page>(page),
                                                .problems = problems,
                                                .inGame = inGame,
                                                .inSession = inSession,
                                                .hosting = hosting,
                                                .code = code,
                                                .campaign = campaign,
                                                .fromMenu = fromMenu,
                                                .hostKey = hostKey,
                                                .lastV = lastV,
                                                .waiting = waiting,
                                                .done = done,
                                                .saves = saves}))
      out.PushBack(static_cast<std::int32_t>(action));
    return out;
  }
  // The session's status line (coopmenu::StatusLine).
  static std::int32_t StatusLine(std::int32_t role, std::int32_t state) {
    return coopmenu::StatusLine(role, state);
  }

  static std::int32_t RecentRow(std::int32_t presence, std::int32_t reach) {
    return coopmenu::RecentRow(presence, reach);
  }

  static std::int32_t JoinStep(std::int32_t state, float waited) {
    return coopmenu::JoinStep(state, waited);
  }

  static std::int32_t ChoiceStep(std::int32_t index, std::int32_t count, bool up, bool round) {
    return coopmenu::ChoiceStep(index, count, up, round);
  }

  // The settings page's multipliers (tandem/scaling.hpp): 0 enemy health, 1
  // detection (value: per extra player; off: x1.0), 2 enemy damage (value:
  // the multiplier). In percent for this many players.
  static int Percent(std::int32_t which, bool on, float value, std::int32_t players) {
    if (which == 0)
      return scaling::HealthPercent({.on = on, .health = value}, players);
    if (which == 1)
      return static_cast<int>(std::lround(scaling::DetectionFor(players, on, value) * 100.f));
    return static_cast<int>(
        std::lround(scaling::EnemyDamageFor(scaling::WithEnemyDamage({}, value), players) * 100.f));
  }
  // As the page writes it ("x1.6").
  static Red::CString Times(std::int32_t which, bool on, float value, std::int32_t players) {
    return Red::CString(scaling::Times(Percent(which, on, value, players)).c_str());
  }
  // One step up or down: what its key becomes, as tandem.ini writes it;
  // "off": x1.0 of the first two, their switch off.
  static Red::CString TimesStep(std::int32_t which, bool on, float value, bool up, bool round) {
    const auto &steps = which == 0   ? scaling::kHealthSteps
                        : which == 1 ? scaling::kDetectionSteps
                                     : scaling::kDamageSteps;
    const int next = scaling::StepOf(Percent(which, on, value, 2), steps, up, round);
    if (which != 2 && next == 100)
      return Red::CString("off");
    return Red::CString(std::format("{:.2f}", (next - (which == 2 ? 0 : 100)) / 100.f).c_str());
  }

  RTTI_IMPL_TYPEINFO(TandemCoopRules);
  RTTI_IMPL_ALLOCATOR();
};

// The session as our game lives it (tandem/session_rules.hpp, its doctests
// in tests/session_rules_test.cpp; System.reds): `TandemSessionRules`.
struct TandemSessionRules : Red::IScriptable {
  static void NoteEnd(Red::CString reason) {
    g_lastEnd.store(static_cast<std::int32_t>(sessionrules::EndOf(reason.c_str())));
  }
  static std::int32_t LastEnd() { return g_lastEnd.load(); }
  static bool JoinRefused(Red::CString detail) { return sessionrules::JoinRefused(detail.c_str()); }
  // The join's watch (sessionrules::k* bits: 1 host failed, 2 give up, 4
  // retrying said, 8 the reason noted, 16 no answer).
  static std::int32_t WatchJoin(std::int32_t role, std::int32_t state, bool arriving,
                                bool hostFailSaid, Red::CString detail, Red::CString said,
                                float sinceLoad) {
    return static_cast<std::int32_t>(sessionrules::WatchJoin(
        role, state, arriving, hostFailSaid, detail.c_str(), said.c_str(), sinceLoad));
  }
  // 0 nothing, 1 the code, 2 the relay's problem.
  static std::int32_t CodeNotice(std::uint32_t you, bool host, Red::CString code,
                                 Red::CString shownCode, Red::CString relay,
                                 Red::CString shownRelay) {
    return sessionrules::CodeNotice(you, host, code.c_str(), shownCode.c_str(), relay.c_str(),
                                    shownRelay.c_str());
  }
  static bool JoinNews(std::uint32_t you, bool host, float now, float sessionAt) {
    return sessionrules::JoinNews(you, host, now, sessionAt);
  }
  // Our world standing still while we tick: how long (real seconds), and
  // what that says (sessionrules::kStill* bits: 1 say, 2 tell, 4 runs again).
  static float StillFor(float before, float realStep, float worldStep, bool held) {
    return sessionrules::StillFor(before, realStep, worldStep, held);
  }
  static std::int32_t StillNews(float before, float after) {
    return static_cast<std::int32_t>(sessionrules::StillNews(before, after));
  }
  // A sentence the plugin built in English (tandem/wording.hpp): its key in
  // Text.reds ("": not one we know), and the parts its translation shows.
  static Red::CString SaidKey(Red::CString sentence) {
    return Red::CString(wording::Of(sentence.c_str()).key.c_str());
  }
  static Red::CString SaidPart(Red::CString sentence, std::int32_t index) {
    const auto said = wording::Of(sentence.c_str());
    return Red::CString((index == 0 ? said.a : index == 1 ? said.b : std::string()).c_str());
  }

  RTTI_IMPL_TYPEINFO(TandemSessionRules);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace tandem::plugin

RTTI_DEFINE_CLASS(tandem::plugin::TandemCoopRules, "TandemCoopRules", {
  RTTI_METHOD(Up);
  RTTI_METHOD(Entries);
  RTTI_METHOD(StatusLine);
  RTTI_METHOD(RecentRow);
  RTTI_METHOD(JoinStep);
  RTTI_METHOD(ChoiceStep);
  RTTI_METHOD(Times);
  RTTI_METHOD(TimesStep);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemSessionRules, "TandemSessionRules", {
  RTTI_METHOD(JoinRefused);
  RTTI_METHOD(NoteEnd);
  RTTI_METHOD(LastEnd);
  RTTI_METHOD(WatchJoin);
  RTTI_METHOD(CodeNotice);
  RTTI_METHOD(JoinNews);
  RTTI_METHOD(StillFor);
  RTTI_METHOD(StillNews);
  RTTI_METHOD(SaidKey);
  RTTI_METHOD(SaidPart);
});
