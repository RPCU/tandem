#include "log.hpp"

#include "tandem/line_writer.hpp"

#include <windows.h>

#include <atomic>
#include <chrono>
#include <fstream>
#include <mutex>

namespace tandem::plugin::log {
namespace {
std::mutex g_fileMutex; // our own file, and a line written at once
std::ofstream g_file;

const char *LevelName(char kind) {
  switch (kind) {
  case 'E':
    return "error";
  case 'W':
    return "warning";
  case 'D':
    return "debug";
  default:
    return "info";
  }
}

// One line to RED4ext's logger and our file (not flushed). The writer's
// thread, or a caller while the writer does not run; under g_fileMutex.
void WriteLine(char kind, const char *message) {
  if (g_logger) {
    if (kind == 'E')
      g_logger->Error(g_handle, message);
    else if (kind == 'W')
      g_logger->Warn(g_handle, message);
    else
      g_logger->Info(g_handle, message);
  }
  if (g_file.is_open()) {
    const auto now =
        std::chrono::floor<std::chrono::milliseconds>(std::chrono::system_clock::now());
    g_file << std::format("[{:%F %T}] [{}] {}\n", now, LevelName(kind), message);
  }
}

// A queued line: its kind, then its text.
void Batch(std::span<const std::string> lines, std::uint64_t dropped) {
  const std::scoped_lock lock(g_fileMutex);
  for (const auto &line : lines)
    if (!line.empty())
      WriteLine(line[0], line.c_str() + 1);
  if (dropped)
    WriteLine('W', std::format("log: {} line(s) dropped: the writer fell behind (its queue full)",
                               dropped)
                       .c_str());
  // Once a batch: the tools follow this file.
  if (g_file.is_open())
    g_file.flush();
}

PVOID g_crashHandler = nullptr;

// A fault that may end the process, seen first-chance (before any handler,
// ours, the engine's or the game's crash reporter): the lines queued are
// written first, 100 ms at most, once a second at most (a fault the engine
// handles costs that wait, rarely). Then the search goes on.
LONG CALLBACK OnFault(EXCEPTION_POINTERS *info) {
  const auto code = info && info->ExceptionRecord ? info->ExceptionRecord->ExceptionCode : 0u;
  if (code != EXCEPTION_ACCESS_VIOLATION && code != EXCEPTION_STACK_OVERFLOW &&
      code != EXCEPTION_ILLEGAL_INSTRUCTION && code != EXCEPTION_PRIV_INSTRUCTION &&
      code != EXCEPTION_INT_DIVIDE_BY_ZERO && code != EXCEPTION_NONCONTINUABLE_EXCEPTION)
    return EXCEPTION_CONTINUE_SEARCH;
  static std::atomic<std::uint64_t> last{0};
  const auto now = lines::Writer::NowUs();
  auto before = last.load(std::memory_order_relaxed);
  if (before && now - before < 1'000'000)
    return EXCEPTION_CONTINUE_SEARCH;
  if (!last.compare_exchange_strong(before, now))
    return EXCEPTION_CONTINUE_SEARCH;
  DrainForCrash(100);
  return EXCEPTION_CONTINUE_SEARCH;
}

lines::Writer &TheWriter() {
  // 20000 lines or 8 MiB queued at most: a minute of a busy test game's
  // debug lines; warnings and errors past it up to twice that.
  static lines::Writer writer(Batch);
  return writer;
}
} // namespace

bool OpenFile(const std::filesystem::path &path) {
  const std::scoped_lock lock(g_fileMutex);
  g_file.close();
  g_file.clear();
  std::error_code ignored;
  std::filesystem::create_directories(path.parent_path(), ignored);
  g_file.open(path, std::ios::trunc);
  return g_file.is_open();
}

void CloseFile() {
  const std::scoped_lock lock(g_fileMutex);
  g_file.close();
}

void Write(char kind, std::string message) {
  std::string line;
  line.reserve(message.size() + 1);
  line += kind;
  line += message;
  if (TheWriter().Push(std::move(line), kind == 'E' || kind == 'W') != lines::Pushed::NotRunning)
    return;
  const std::scoped_lock lock(g_fileMutex);
  WriteLine(kind, message.c_str());
  if (g_file.is_open())
    g_file.flush();
}

void StartWriter() {
  TheWriter().Start();
  if (!g_crashHandler)
    g_crashHandler = AddVectoredExceptionHandler(1, OnFault);
}

void StopWriter() {
  if (g_crashHandler)
    RemoveVectoredExceptionHandler(g_crashHandler);
  g_crashHandler = nullptr;
  TheWriter().Stop();
}

std::size_t DrainForCrash(unsigned waitMs) {
  const auto left = TheWriter().Drain(std::chrono::milliseconds(waitMs));
  // Said straight to the file when its lock is free (the writer may be the
  // one stuck): how many may be lost.
  if (left) {
    std::unique_lock lock(g_fileMutex, std::try_to_lock);
    if (lock.owns_lock()) {
      WriteLine(
          'W',
          std::format("log: a fault: {} line(s) not written after {} ms", left, waitMs).c_str());
      if (g_file.is_open())
        g_file.flush();
    }
  }
  return left;
}

std::string WriterState() {
  auto &writer = TheWriter();
  const auto since = writer.WritingSinceUs();
  const auto now = lines::Writer::NowUs();
  return std::format(
      "the log's writer: {} line(s) waiting, {} dropped in all, {}", writer.Waiting(),
      writer.DroppedTotal(),
      since ? std::format("writing a batch for {:.3f} s", static_cast<double>(now - since) / 1e6)
            : std::string("idle"));
}

bool PeekWaiting(std::vector<std::string> &out) {
  if (!TheWriter().TryPeek(out))
    return false;
  for (auto &line : out)
    if (!line.empty())
      line.erase(0, 1);
  return true;
}
} // namespace tandem::plugin::log
