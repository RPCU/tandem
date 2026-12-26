#include "log.hpp"

#include <chrono>
#include <fstream>
#include <mutex>

namespace tandem::plugin::log {
namespace {
std::mutex g_fileMutex;
std::ofstream g_file;

std::mutex g_budgetMutex;
LogBudget g_budget;
} // namespace

bool Within(std::uint64_t kind, std::string_view like) {
  if (Enabled(Level::Debug))
    return true;
  const auto now = std::chrono::duration_cast<std::chrono::microseconds>(
      std::chrono::steady_clock::now().time_since_epoch());
  LogBudget::Answer answer;
  {
    const std::scoped_lock lock(g_budgetMutex);
    answer = g_budget.Take(kind, static_cast<std::uint64_t>(now.count()));
  }
  if (answer.left > 0)
    Always("log: {} line(s) like \"{}\" left out: over {} in {} s", answer.left, like.substr(0, 80),
           LogBudget::kLines, LogBudget::kWindowUs / 1'000'000);
  return answer.write;
}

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

void ToFile(const char *level, const std::string &message) {
  const std::scoped_lock lock(g_fileMutex);
  if (!g_file.is_open())
    return;
  const auto now = std::chrono::floor<std::chrono::milliseconds>(std::chrono::system_clock::now());
  // One line at a time, flushed: the tools follow this file.
  g_file << std::format("[{:%F %T}] [{}] {}\n", now, level, message) << std::flush;
}
} // namespace tandem::plugin::log
