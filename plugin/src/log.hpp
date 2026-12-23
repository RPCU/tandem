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

#include <RED4ext/Api/v1/Logger.hpp>
#include <RED4ext/Api/v1/PluginHandle.hpp>

#include <atomic>
#include <cstddef>
#include <filesystem>
#include <format>
#include <string>
#include <vector>

namespace tandem::plugin::log {
inline RED4ext::v1::PluginHandle g_handle{};
inline const RED4ext::v1::Logger *g_logger{};

enum class Level : int { Error = 0, Warn = 1, Info = 2, Debug = 3 };
inline std::atomic<int> g_level{static_cast<int>(Level::Info)};
inline void SetLevel(Level level) { g_level.store(static_cast<int>(level)); }
inline bool Enabled(Level level) {
  return static_cast<int>(level) <= g_level.load(std::memory_order_relaxed);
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

// A line to RED4ext's log and to our own file. `kind`: 'E' error, 'W'
// warning, 'I' info, 'D' debug. While the writer runs it is queued and its
// thread writes it (tandem/line_writer.hpp): no thread of ours waits for the
// disk. Before StartWriter and after StopWriter it is written at once.
void Write(char kind, std::string message);
// At load once the logger is known, and at unload before it goes (main.cpp):
// the stop writes every line queued.
void StartWriter();
void StopWriter();
// A crash (main.cpp's exception handler): waits at most `waitMs` for the
// lines queued to be written; how many were not.
std::size_t DrainForCrash(unsigned waitMs);
// The stall report (stall.cpp), never waiting for a lock: the writer's state
// in a line, and the lines it has not taken yet (none when its lock is busy).
std::string WriterState();
bool PeekWaiting(std::vector<std::string> &out);

// An info line whatever the level (asked for: tools/game.sh cmd perf).
template <class... Args> void Always(std::format_string<Args...> format, Args &&...args) {
  if (!g_logger)
    return;
  auto message = std::format(format, std::forward<Args>(args)...);
  if (Observing())
    Observe('I', message);
  Write('I', std::move(message));
}

// Details, at `log = debug` only. Written as info lines: RED4ext's own level
// filter must not hide them.
template <class... Args> void Debug(std::format_string<Args...> format, Args &&...args) {
  const bool logged = g_logger && Enabled(Level::Debug);
  if (!logged && !Observing())
    return;
  auto message = std::format(format, std::forward<Args>(args)...);
  if (Observing())
    Observe('D', message);
  if (logged)
    Write('D', std::move(message));
}

template <class... Args> void Info(std::format_string<Args...> format, Args &&...args) {
  const bool logged = g_logger && Enabled(Level::Info);
  if (!logged && !Observing())
    return;
  auto message = std::format(format, std::forward<Args>(args)...);
  if (Observing())
    Observe('I', message);
  if (logged)
    Write('I', std::move(message));
}

template <class... Args> void Warn(std::format_string<Args...> format, Args &&...args) {
  const bool logged = g_logger && Enabled(Level::Warn);
  if (!logged && !Observing())
    return;
  auto message = std::format(format, std::forward<Args>(args)...);
  if (Observing())
    Observe('W', message);
  if (logged)
    Write('W', std::move(message));
}

template <class... Args> void Error(std::format_string<Args...> format, Args &&...args) {
  if (!g_logger)
    return;
  auto message = std::format(format, std::forward<Args>(args)...);
  if (Observing())
    Observe('E', message);
  Write('E', std::move(message));
}
} // namespace tandem::plugin::log
