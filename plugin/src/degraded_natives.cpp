// What the scripts say and ask about what the game runs without:
// `TandemDegraded` static functions and its struct
// (docs/architecture/degradations.md). Declared on the script side in
// scripts/tandem/DegradedNatives.reds: keep the two in sync
// (tools/check-natives.py reads every pair). State, Chosen, Over and
// Fallback only take a lock of their own and write a log line: any thread
// may call them (a hook on a job thread too). The others run on the game
// thread.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "degradations.hpp"
#include "log.hpp"
#include "runtime.hpp"

#include "tandem/degraded.hpp"
#include "tandem/notices.hpp"

#include <RedLib.hpp>

#include <chrono>
#include <mutex>
#include <optional>
#include <string>

namespace tandem::plugin {
// One entry of the registry, or one thing to tell the player. Plain fields
// only: the script VM aligns struct locals to 8.
struct TandemDegradedEntry {
  std::uint32_t player{}; // 0: this game; else the player whose game said it
  Red::CString id;
  Red::CString reason; // ours only (the others say none)
  bool core{};
  bool chosen{};
  bool fallback{};      // taken once (counted), not a state that holds
  bool over{};          // news only: the state ended
  bool many{};          // news only: told with the rest queued, as a count
  std::int32_t count{}; // a fallback's times
};
static_assert(alignof(TandemDegradedEntry) <= 8, "the script VM aligns struct locals to 8");

// The next notice for the HUD's warning line (TandemNoticeLine.Next); `has`
// false: none is due.
struct TandemNoticeNext {
  bool has{};
  std::int32_t kind{};
  float seconds{};
  Red::CString text;
};
static_assert(alignof(TandemNoticeNext) <= 8, "the script VM aligns struct locals to 8");

namespace {
std::uint64_t SteadyUs() {
  return static_cast<std::uint64_t>(std::chrono::duration_cast<std::chrono::microseconds>(
                                        std::chrono::steady_clock::now().time_since_epoch())
                                        .count());
}

// The warning line's turns (tandem/notices.hpp). Its own lock, held over no
// engine call: a notice may be said from any thread.
std::mutex g_lineMutex;
notices::Line g_line;

TandemDegradedEntry ForScripts(const degraded::Entry &entry, proto::PlayerId player, bool over,
                               bool many = false) {
  return {.player = player,
          .id = Red::CString(entry.id.c_str()),
          .reason = Red::CString(entry.reason.c_str()),
          .core = entry.klass == degraded::Class::Core,
          .chosen = entry.chosen,
          .fallback = entry.kind == degraded::Kind::Fallback,
          .over = over,
          .many = many,
          .count = static_cast<std::int32_t>(entry.count)};
}
} // namespace

struct TandemDegraded : Red::IScriptable {
  // A path of the sync is off or lesser for now (a state: it holds until
  // Over): logged as a warning, shown to the player, told to the others.
  // `id`: one of degraded::Catalogue() (core/src/degraded.cpp).
  static void State(Red::CString id, Red::CString reason) {
    Degradations::Get().Start(id.c_str(), reason.c_str());
  }
  // The same by the player's own tandem.ini switch: listed, no failure.
  static void Chosen(Red::CString id, Red::CString reason) {
    Degradations::Get().Start(id.c_str(), reason.c_str(), true);
  }
  static void Over(Red::CString id) { Degradations::Get().End(id.c_str()); }
  // A lesser path was taken once, for one body: counted, with this reason.
  static void Fallback(Red::CString id, Red::CString reason) {
    Degradations::Get().Fallback(id.c_str(), reason.c_str());
  }

  // What this game runs without (states that hold, then fallbacks taken),
  // then what each other player's game said.
  static Red::DynArray<TandemDegradedEntry> Entries() {
    Red::DynArray<TandemDegradedEntry> out;
    for (const auto &entry : Degradations::Get().Local().List())
      out.EmplaceBack(ForScripts(entry, 0, false));
    for (const auto &said : Degradations::Get().Remote())
      for (const auto &entry : said.entries)
        out.EmplaceBack(TandemDegradedEntry{.player = said.player,
                                            .id = Red::CString(entry.id.c_str()),
                                            .core = (entry.flags & proto::kDegradedCore) != 0,
                                            .chosen = (entry.flags & proto::kDegradedChosen) != 0,
                                            .count = 1});
    return out;
  }
  // The core features that are off: no session can be hosted or joined
  // (Runtime::Blocked; CompatProblems has a sentence for each).
  static Red::DynArray<TandemDegradedEntry> CoreOff() {
    Red::DynArray<TandemDegradedEntry> out;
    for (const auto &entry : Degradations::Get().Local().CoreOff())
      out.EmplaceBack(ForScripts(entry, 0, false));
    return out;
  }
  // Every tick of a session: the next notice's worth of what to tell the
  // player (states that started, or ended, first fallbacks of an id, or
  // another player's game: one kind about one game at a time, a few seconds
  // apart).
  static Red::DynArray<TandemDegradedEntry> TakeNews() {
    Red::DynArray<TandemDegradedEntry> out;
    const auto now =
        static_cast<std::uint64_t>(std::chrono::duration_cast<std::chrono::microseconds>(
                                       std::chrono::steady_clock::now().time_since_epoch())
                                       .count());
    for (const auto &news : Degradations::Get().TakeNews(now))
      out.EmplaceBack(ForScripts(news.entry, news.player, news.over, news.many));
    return out;
  }
  // True once after a session tandem.ini or the menu had chosen was dropped
  // because a core feature is off (the player is told why nothing starts).
  static bool TakeRefused() { return Runtime::Get().TakeCoreRefusal(); }
  // `degraded: none`, or the list on one line.
  static Red::CString Summary() {
    return Red::CString(Degradations::Get().Local().Summary().c_str());
  }
  // (tools/game.sh degraded, cmd degraded) every entry, in the log.
  static void LogRegistry() {
    const auto lines = Degradations::Get().Local().Report();
    for (std::size_t i = 0; i + 1 < lines.size(); ++i)
      log::Always("{}", lines[i]);
    for (const auto &said : Degradations::Get().Remote())
      log::Always("degraded: player {}'s game runs without: {}", said.player,
                  degraded::Describe(said));
    log::Always("{}", lines.back());
  }
  // (test reset) The fallbacks counted so far are forgotten; states stay.
  static void ResetFallbacks() { Degradations::Get().ResetFallbacks(); }

  RTTI_IMPL_TYPEINFO(TandemDegraded);
  RTTI_IMPL_ALLOCATOR();
};

// What a batch of news says on screen (tandem/degraded.hpp, its doctests in
// tests/degraded_rules_test.cpp; Degraded.reds): `TandemDegradedRules`. Pure.
struct TandemDegradedRules : Red::IScriptable {
  // 0 Other, 1 OtherBack, 2 Back, 3 Fallback, 4 Chosen, 5 Off.
  static std::int32_t NoticeOf(bool other, bool over, bool fallback, bool chosen) {
    return static_cast<std::int32_t>(degraded::NoticeOf(other, over, fallback, chosen));
  }
  static bool EndsSession(bool core, bool chosen, bool over, bool fallback, bool other) {
    return degraded::EndsSession(core, chosen, over, fallback, other);
  }

  RTTI_IMPL_TYPEINFO(TandemDegradedRules);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace tandem::plugin

namespace tandem::plugin {
// The HUD's warning line shows one message, and one written over another
// takes its place unread: Text.reds asks here before it writes the game's
// message, and each tick for the one whose turn has come (tandem/notices.hpp,
// its doctests in tests/notices_test.cpp; strings.md, "The warning line").
struct TandemNoticeLine : Red::IScriptable {
  // True: write it now. False: it waits its turn (Next), repeats what the
  // line shows, or was dropped behind kMost others (logged).
  static bool Push(Red::CString key, Red::CString text, std::int32_t kind, float seconds,
                   std::int32_t importance) {
    notices::Said said{};
    std::string lost;
    std::size_t waiting = 0;
    {
      std::scoped_lock lock(g_lineMutex);
      said = g_line.Push(SteadyUs(), {.key = key.c_str(),
                                      .text = text.c_str(),
                                      .kind = kind,
                                      .seconds = seconds,
                                      .importance = importance,
                                      .session = Runtime::Get().You()});
      lost = g_line.Lost();
      waiting = g_line.Waiting();
    }
    if (!lost.empty())
      log::Warn("notices: [{}] never shown: {} newer notices wait for the line", lost, waiting);
    if (said == notices::Said::Dropped)
      log::Warn("notices: [{}] never shown: {} notices already wait for the line", key.c_str(),
                waiting);
    else if (said == notices::Said::Waits)
      log::Debug("notices: [{}] waits for the line ({} waiting)", key.c_str(), waiting);
    return said == notices::Said::Now;
  }
  // Every tick (game thread): the notice whose turn has come.
  static TandemNoticeNext Next() {
    std::optional<notices::Notice> next;
    std::size_t stale = 0;
    {
      std::scoped_lock lock(g_lineMutex);
      next = g_line.Next(SteadyUs(), Runtime::Get().You());
      stale = g_line.Stale();
    }
    if (stale != 0)
      log::Info("notices: {} waiting notice(s) dropped as past (waited over {} s, or another "
                "session's)",
                stale, notices::kWaitUs / 1'000'000);
    if (!next)
      return {};
    log::Debug("notices: [{}] on the line after its wait", next->key);
    return {.has = true,
            .kind = next->kind,
            .seconds = next->seconds,
            .text = Red::CString(next->text.c_str())};
  }
  // (test reset) Nothing waits, the line is free.
  static void Clear() {
    std::scoped_lock lock(g_lineMutex);
    g_line.Clear();
  }

  RTTI_IMPL_TYPEINFO(TandemNoticeLine);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace tandem::plugin

RTTI_DEFINE_CLASS(tandem::plugin::TandemNoticeNext, "TandemNoticeNext", {
  RTTI_PROPERTY(has);
  RTTI_PROPERTY(kind);
  RTTI_PROPERTY(seconds);
  RTTI_PROPERTY(text);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemNoticeLine, "TandemNoticeLine", {
  RTTI_METHOD(Push);
  RTTI_METHOD(Next);
  RTTI_METHOD(Clear);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemDegradedRules, "TandemDegradedRules", {
  RTTI_METHOD(NoticeOf);
  RTTI_METHOD(EndsSession);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemDegradedEntry, "TandemDegradedEntry", {
  RTTI_PROPERTY(player);
  RTTI_PROPERTY(id);
  RTTI_PROPERTY(reason);
  RTTI_PROPERTY(core);
  RTTI_PROPERTY(chosen);
  RTTI_PROPERTY(fallback);
  RTTI_PROPERTY(over);
  RTTI_PROPERTY(many);
  RTTI_PROPERTY(count);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemDegraded, "TandemDegraded", {
  RTTI_METHOD(State);
  RTTI_METHOD(Chosen);
  RTTI_METHOD(Over);
  RTTI_METHOD(Fallback);
  RTTI_METHOD(Entries);
  RTTI_METHOD(CoreOff);
  RTTI_METHOD(TakeNews);
  RTTI_METHOD(TakeRefused);
  RTTI_METHOD(Summary);
  RTTI_METHOD(LogRegistry);
  RTTI_METHOD(ResetFallbacks);
});
