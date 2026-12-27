#include "tandem/vrecord_writer.hpp"

#include "tandem/vrecord.hpp"

#include <format>
#include <fstream>
#include <sstream>
#include <system_error>
#include <utility>

namespace tandem::vrecord {
namespace {
// Results kept for TakeResults: a poster that never takes them keeps the
// newest.
constexpr std::size_t kMostResults = 64;

std::uint64_t NowUs() {
  return static_cast<std::uint64_t>(std::chrono::duration_cast<std::chrono::microseconds>(
                                        std::chrono::steady_clock::now().time_since_epoch())
                                        .count());
}
} // namespace

FileOps RealFiles() {
  FileOps ops;
  ops.exists = [](const std::filesystem::path &path) {
    std::error_code ec;
    return std::filesystem::exists(path, ec);
  };
  ops.copy = [](const std::filesystem::path &from, const std::filesystem::path &to,
                std::string &error) {
    std::error_code ec;
    if (std::filesystem::copy_file(from, to, std::filesystem::copy_options::overwrite_existing, ec))
      return true;
    error = ec ? ec.message() : std::string("not copied");
    return false;
  };
  ops.write = [](const std::filesystem::path &path, const std::string &text) {
    std::ofstream out(path, std::ios::binary | std::ios::trunc);
    out.write(text.data(), static_cast<std::streamsize>(text.size()));
    out.flush();
    return static_cast<bool>(out);
  };
  ops.rename = [](const std::filesystem::path &from, const std::filesystem::path &to,
                  std::string &error) {
    std::error_code ec;
    std::filesystem::rename(from, to, ec);
    if (!ec)
      return true;
    error = ec.message();
    return false;
  };
  ops.remove = [](const std::filesystem::path &path) {
    std::error_code ec;
    std::filesystem::remove(path, ec);
  };
  return ops;
}

FileOps RecordFiles() {
  auto ops = RealFiles();
  ops.reads = [](const std::filesystem::path &path) {
    std::ifstream in(path, std::ios::binary);
    std::ostringstream text;
    text << in.rdbuf();
    return static_cast<bool>(in) && Read(text.view()).has_value();
  };
  return ops;
}

WriteResult WriteFile(const std::filesystem::path &path, const std::string &text,
                      const FileOps &ops) {
  const auto start = NowUs();
  WriteResult result{.path = path, .bytes = text.size()};
  const auto copy = std::filesystem::path(path).concat(".bak");
  const auto aside = std::filesystem::path(path).concat(".new");
  for (const auto step : kWriteSteps) {
    if (!result.failed.empty())
      break;
    std::string error;
    switch (step) {
    case WriteStep::KeepLastGood:
      // (The first write has nothing to keep. One not kept leaves the file
      // as it stands, still whole: the write goes on, said.)
      if (!ops.exists(path))
        break;
      if (ops.reads && !ops.reads(path))
        result.notKept = "the file does not read any more: the copy before it stays";
      else if (!ops.copy(path, copy, error))
        result.notKept = error.empty() ? std::string("not copied") : error;
      break;
    case WriteStep::WriteAside:
      if (!ops.write(aside, text))
        result.failed = std::format("{}: {} not written", NameOf(step), aside.filename().string());
      break;
    case WriteStep::PutInPlace:
      if (!ops.rename(aside, path, error))
        result.failed = std::format("{}: {}", NameOf(step), error);
      break;
    }
  }
  if (!result.failed.empty())
    ops.remove(aside);
  result.us = NowUs() - start;
  return result;
}

Writer::Writer(FileOps ops) : m_shared(std::make_shared<Shared>()) {
  m_shared->ops = std::move(ops);
  m_thread = std::thread(Run, m_shared);
}

Writer::~Writer() { Stop(); }

std::uint64_t Writer::Post(std::filesystem::path path, std::string text) {
  return Post(std::move(path), [text = std::move(text)] { return text; });
}

std::uint64_t Writer::Post(std::filesystem::path path, std::function<std::string()> make) {
  std::uint64_t seq = 0;
  {
    std::scoped_lock lock(m_shared->lock);
    if (m_shared->stopping)
      return 0;
    seq = ++m_shared->posted;
    m_shared->waiting = Job{.seq = seq, .path = std::move(path), .make = std::move(make)};
  }
  m_shared->changed.notify_all();
  return seq;
}

std::optional<WriteResult> Writer::Wait(std::uint64_t seq, std::chrono::milliseconds limit) {
  std::unique_lock lock(m_shared->lock);
  const bool over = m_shared->changed.wait_for(lock, limit, [&] {
    return m_shared->written >= seq || (m_shared->done && !m_shared->waiting);
  });
  if (!over || m_shared->written < seq || !m_shared->last)
    return std::nullopt;
  return m_shared->last;
}

std::vector<WriteResult> Writer::TakeResults() {
  std::scoped_lock lock(m_shared->lock);
  std::vector<WriteResult> out(std::make_move_iterator(m_shared->results.begin()),
                               std::make_move_iterator(m_shared->results.end()));
  m_shared->results.clear();
  return out;
}

bool Writer::Stop(std::chrono::milliseconds limit) {
  if (!m_thread.joinable())
    return true;
  bool done = false;
  {
    std::unique_lock lock(m_shared->lock);
    m_shared->stopping = true;
    m_shared->changed.notify_all();
    done = m_shared->changed.wait_for(lock, limit, [&] { return m_shared->done; });
  }
  if (done)
    m_thread.join();
  else
    m_thread.detach(); // it holds its own share of the state
  return done;
}

void Writer::Run(const std::shared_ptr<Shared> &shared) {
  std::unique_lock lock(shared->lock);
  while (true) {
    shared->changed.wait(lock, [&] { return shared->waiting || shared->stopping; });
    if (shared->waiting) {
      auto job = std::move(*shared->waiting);
      shared->waiting.reset();
      shared->busy = true;
      lock.unlock();
      auto result = WriteFile(job.path, job.make(), shared->ops);
      result.seq = job.seq;
      lock.lock();
      shared->busy = false;
      shared->written = job.seq;
      shared->last = result;
      shared->results.push_back(std::move(result));
      while (shared->results.size() > kMostResults)
        shared->results.pop_front();
      shared->changed.notify_all();
      continue;
    }
    // Stopping, nothing left to write.
    shared->done = true;
    shared->changed.notify_all();
    return;
  }
}
} // namespace tandem::vrecord
