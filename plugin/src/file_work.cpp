#include "file_work.hpp"

#include "log.hpp"

#include <chrono>
#include <condition_variable>
#include <deque>
#include <fstream>
#include <functional>
#include <mutex>
#include <system_error>
#include <thread>
#include <utility>

namespace tandem::plugin::filework {
namespace {
// How often the command file is looked for: a scenario's command waits 10 ms
// on average (it was every frame on the game thread, a stat each).
constexpr auto kPoll = std::chrono::milliseconds(20);
// Commands taken and not yet run (one a tick): more is a writer gone wrong.
constexpr std::size_t kMostCommands = 64;

enum class Op { None, Write, Clear };

// Set before the thread starts, read only after.
std::filesystem::path g_commandFile, g_stateFile;

std::mutex g_lock; // what follows; never held across file work
std::condition_variable g_wake;
bool g_stop = false;
Op g_op = Op::None; // the newest pilot state asked for
std::string g_line;
std::deque<std::string> g_commands;
std::deque<std::function<void()>> g_jobs;
bool g_running = false; // the thread runs (Start .. Stop)
std::thread g_thread;

// The first line of the command file, which is then removed; "" when there
// is none, or it is there and not written yet (a writer that does not
// rename one into place: left for the next poll).
std::string ReadCommand() {
  std::error_code error;
  if (g_commandFile.empty() || !std::filesystem::exists(g_commandFile, error))
    return {};
  if (std::filesystem::file_size(g_commandFile, error) == 0 && !error)
    return {};
  std::string line;
  {
    std::ifstream file(g_commandFile);
    std::getline(file, line);
  }
  std::filesystem::remove(g_commandFile, error);
  while (!line.empty() && (line.back() == '\r' || line.back() == ' '))
    line.pop_back();
  return line;
}

bool WriteState(const std::string &line) {
  auto temporary = g_stateFile;
  temporary += ".tmp";
  {
    std::ofstream file(temporary, std::ios::binary | std::ios::trunc);
    if (!file)
      return false;
    file << line << '\n';
    if (!file)
      return false;
  }
  std::error_code error;
  std::filesystem::rename(temporary, g_stateFile, error);
  return !error;
}

void Run() {
  bool failing = false; // the pilot state's writes: said when this changes
  bool full = false;    // the command queue: said once each time it fills
  std::unique_lock lock(g_lock);
  while (!g_stop) {
    g_wake.wait_for(lock, kPoll, [] { return g_stop || g_op != Op::None || !g_jobs.empty(); });
    if (g_stop)
      break;
    while (!g_jobs.empty()) {
      auto job = std::move(g_jobs.front());
      g_jobs.pop_front();
      lock.unlock();
      job();
      lock.lock();
    }
    const auto op = std::exchange(g_op, Op::None);
    const auto line = std::move(g_line);
    g_line.clear();
    lock.unlock();
    if (op == Op::Write) {
      const bool ok = WriteState(line);
      if (ok == failing) {
        failing = !ok;
        if (failing)
          log::Warn("pilot: cannot write {}", log::Shown(g_stateFile));
        else
          log::Info("pilot: {} written again", log::Shown(g_stateFile));
      }
    } else if (op == Op::Clear) {
      std::error_code error;
      std::filesystem::remove(g_stateFile, error);
    }
    auto command = ReadCommand();
    lock.lock();
    if (!command.empty()) {
      if (g_commands.size() < kMostCommands) {
        g_commands.push_back(std::move(command));
        full = false;
      } else if (!full) {
        full = true;
        lock.unlock();
        log::Warn("command: {} waiting, dropped: {}", kMostCommands, command);
        lock.lock();
      }
    }
  }
}
} // namespace

void Start(const std::filesystem::path &commandFile, const std::filesystem::path &pilotStateFile) {
  if (g_thread.joinable())
    return;
  g_commandFile = commandFile;
  g_stateFile = pilotStateFile;
  {
    std::scoped_lock lock(g_lock);
    g_stop = false;
    g_running = true;
  }
  g_thread = std::thread(Run);
}

void Stop() {
  {
    std::scoped_lock lock(g_lock);
    g_stop = true;
    g_running = false;
  }
  g_wake.notify_all();
  if (g_thread.joinable())
    g_thread.join();
  // What was posted and not run yet: run here, at the unload.
  std::deque<std::function<void()>> left;
  {
    std::scoped_lock lock(g_lock);
    left.swap(g_jobs);
  }
  for (auto &job : left)
    job();
}

bool Post(std::function<void()> job) {
  {
    std::scoped_lock lock(g_lock);
    if (!g_running)
      return false;
    g_jobs.push_back(std::move(job));
  }
  g_wake.notify_one();
  return true;
}

std::string TakeCommand() {
  std::scoped_lock lock(g_lock);
  if (g_commands.empty())
    return {};
  auto command = std::move(g_commands.front());
  g_commands.pop_front();
  return command;
}

bool WritePilotState(std::string line) {
  if (g_stateFile.empty())
    return false;
  {
    std::scoped_lock lock(g_lock);
    g_op = Op::Write;
    g_line = std::move(line);
  }
  g_wake.notify_one();
  return true;
}

void ClearPilotState() {
  if (g_stateFile.empty())
    return;
  {
    std::scoped_lock lock(g_lock);
    g_op = Op::Clear;
    g_line.clear();
  }
  g_wake.notify_one();
}
} // namespace tandem::plugin::filework
