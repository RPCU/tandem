#pragma once

// RED4ext's logger (red4ext/logs/tandem-*.log), usable from any thread. With
// TANDEM_LOG (tandem/instance.hpp) every line also goes to a file of our own:
// one game among several on a machine is then told apart by its log's name.
//
// Levels (tandem.ini `log`, docs/architecture/netcode.md): `info`, the
// default, is quiet: the session's life (joins, leaves, ends), warnings and
// errors, a minute's summary of the traffic and the frame cost. `debug` adds
// what happens to each puppet, proxy, hit and shot (the in-game scenarios
// read those: tools/game.sh's test roles set it); `warn` only problems.

#include "observing.hpp"
#include "perf.hpp"

#include "tandem/hide_codes.hpp"
#include "tandem/log_budget.hpp"

#include <RED4ext/Api/v1/Logger.hpp>
#include <RED4ext/Api/v1/PluginHandle.hpp>

#include <atomic>
#include <filesystem>
#include <format>
#include <string>
#include <string_view>
#include <utility>

namespace tandem::plugin::log {
inline RED4ext::v1::PluginHandle g_handle{};
inline const RED4ext::v1::Logger *g_logger{};

enum class Level : int { Error = 0, Warn = 1, Info = 2, Debug = 3 };
inline std::atomic<int> g_level{static_cast<int>(Level::Info)};
inline void SetLevel(Level level) { g_level.store(static_cast<int>(level)); }
inline bool Enabled(Level level) {
  return static_cast<int>(level) <= g_level.load(std::memory_order_relaxed);
}

// Players send their logs with bug reports: every line keeps only the first
// two characters of a join code (net::HideJoinCodes). A test game (tandem.ini
// `test`) writes them whole, for the scenarios that read one to join by it.
inline std::atomic<bool> g_codesWhole{false};
inline void SetCodesWhole(bool whole) { g_codesWhole.store(whole); }
inline std::string Written(std::string line) {
  return g_codesWhole.load(std::memory_order_relaxed) ? line : net::HideJoinCodes(std::move(line));
}

// The observer (observer.hpp, observing.hpp) takes every line, debug ones
// too, whatever the level: on, a line below the level is still formatted for it.

// A path for a log line or a file's name as text: its UTF-8 bytes. Never
// path::string(): on Windows it converts to the system's code page and
// throws on a character that page lacks (a game installed under a folder
// named in another alphabet), on whatever thread wrote the line.
inline std::string Shown(const std::filesystem::path &path) {
  const auto text = path.u8string();
  return {text.begin(), text.end()};
}

// The log file of our own (started empty); false when it cannot be written.
bool OpenFile(const std::filesystem::path &path);
void CloseFile();
// A line to it, when there is one.
void ToFile(const char *level, const std::string &message);

// Whether a line of this kind (tandem/log_budget.hpp) is written now; what was
// left out before is said here. A test game (`log = debug`) takes them all.
bool Within(std::uint64_t kind, std::string_view like);

// An info line whatever the level (asked for: tools/game.sh cmd perf).
template <class... Args> void Always(std::format_string<Args...> format, Args &&...args) {
  if (!g_logger)
    return;
  const auto message = Written(std::format(format, std::forward<Args>(args)...));
  const Perf::Scope timed(Work::LogWrite); // (RED4ext's logger and our file)
  g_logger->Info(g_handle, message.c_str());
  ToFile("info", message);
  if (Observing())
    Observe('I', message);
}

// Details, at `log = debug` only. Written as info lines: RED4ext's own level
// filter must not hide them.
template <class... Args> void Debug(std::format_string<Args...> format, Args &&...args) {
  const bool logged = g_logger && Enabled(Level::Debug);
  if (!logged && !Observing())
    return;
  const auto message = Written(std::format(format, std::forward<Args>(args)...));
  if (logged) {
    const Perf::Scope timed(Work::LogWrite); // (RED4ext's logger and our file)
    g_logger->Info(g_handle, message.c_str());
    ToFile("debug", message);
  }
  if (Observing())
    Observe('D', message);
}

// `kind`, `like`: Within's.
template <class... Args>
void InfoOf(std::uint64_t kind, std::string_view like, std::format_string<Args...> format,
            Args &&...args) {
  const bool logged = g_logger && Enabled(Level::Info) && Within(kind, like);
  if (!logged && !Observing())
    return;
  const auto message = Written(std::format(format, std::forward<Args>(args)...));
  if (logged) {
    const Perf::Scope timed(Work::LogWrite); // (RED4ext's logger and our file)
    g_logger->Info(g_handle, message.c_str());
    ToFile("info", message);
  }
  if (Observing())
    Observe('I', message);
}

template <class... Args> void Info(std::format_string<Args...> format, Args &&...args) {
  InfoOf(KindOfFormat(format.get()), format.get(), format, std::forward<Args>(args)...);
}

template <class... Args> void Warn(std::format_string<Args...> format, Args &&...args) {
  const bool logged =
      g_logger && Enabled(Level::Warn) && Within(KindOfFormat(format.get()), format.get());
  if (!logged && !Observing())
    return;
  const auto message = Written(std::format(format, std::forward<Args>(args)...));
  if (logged) {
    const Perf::Scope timed(Work::LogWrite); // (RED4ext's logger and our file)
    g_logger->Warn(g_handle, message.c_str());
    ToFile("warning", message);
  }
  if (Observing())
    Observe('W', message);
}

template <class... Args> void Error(std::format_string<Args...> format, Args &&...args) {
  if (!g_logger)
    return;
  const auto message = Written(std::format(format, std::forward<Args>(args)...));
  const Perf::Scope timed(Work::LogWrite); // (RED4ext's logger and our file)
  g_logger->Error(g_handle, message.c_str());
  ToFile("error", message);
  if (Observing())
    Observe('E', message);
}
} // namespace tandem::plugin::log
