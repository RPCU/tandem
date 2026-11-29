// The co-op menu's rules (tandem/coop_menu.hpp; docs/architecture/coop-menu.md):
// `TandemCoopRules` static functions, declared on the script side in
// scripts/tandem/CoopNatives.reds: keep the two in sync
// (tools/check-natives.py reads every pair). Pure: they only convert and
// call core, any thread may call them.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "tandem/coop_menu.hpp"

#include <RedLib.hpp>

#include <cstdint>

namespace tandem::plugin {
struct TandemCoopRules : Red::IScriptable {
  // A page's name (coopmenu::PageName), and the page of a name.
  static Red::CString PageName(std::int32_t page) {
    return Red::CString(coopmenu::PageName(static_cast<coopmenu::Page>(page)).data());
  }
  static std::int32_t PageOf(Red::CString name) {
    return static_cast<std::int32_t>(coopmenu::PageOf(name.c_str()));
  }
  // Where Back leads (coopmenu::Up).
  static std::int32_t Up(std::int32_t page) {
    return static_cast<std::int32_t>(coopmenu::Up(static_cast<coopmenu::Page>(page)));
  }
  // The page's fixed entries in order (coopmenu::Entries): TandemCoopAction's numbers.
  static Red::DynArray<std::int32_t> Entries(std::int32_t page, bool problems, bool inGame,
                                             bool inSession, bool hosting, bool code, bool campaign,
                                             bool fromMenu, bool hostKey, bool lastV,
                                             std::int32_t saves) {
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
                                                .saves = saves}))
      out.PushBack(static_cast<std::int32_t>(action));
    return out;
  }
  // The session's status line (coopmenu::StatusLine).
  static std::int32_t StatusLine(std::int32_t role, std::int32_t state) {
    return coopmenu::StatusLine(role, state);
  }

  RTTI_IMPL_TYPEINFO(TandemCoopRules);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace tandem::plugin

RTTI_DEFINE_CLASS(tandem::plugin::TandemCoopRules, "TandemCoopRules", {
  RTTI_METHOD(PageName);
  RTTI_METHOD(PageOf);
  RTTI_METHOD(Up);
  RTTI_METHOD(Entries);
  RTTI_METHOD(StatusLine);
});
