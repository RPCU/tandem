#include "run_record.hpp"

#include "file_work.hpp"
#include "log.hpp"
#include "runtime.hpp"

#include "tandem/session.hpp"

#include <algorithm>
#include <atomic>
#include <chrono>
#include <fstream>
#include <memory>
#include <mutex>
#include <optional>
#include <system_error>
#include <utility>
#include <vector>

namespace tandem::plugin::runs {
namespace {
constexpr std::uint64_t kFlushUs = 1'000'000;
constexpr std::size_t kFlushBytes = 256u << 10;
constexpr std::uint64_t kMostSession = 64ull << 20; // a session's frames
constexpr std::uint64_t kMostBytes = 1ull << 30;    // the folder's
constexpr std::size_t kMostFiles = 200;

// The file and what went into it: the file thread's only, through the jobs.
struct File {
  std::filesystem::path path;
  std::ofstream out;
  bool failed{};
};

std::atomic_bool g_on{false};
std::mutex g_lock; // what follows; never held across file work
std::optional<tandem::runs::Writer> g_writer;
std::shared_ptr<File> g_file;
std::uint64_t g_flushedUs{}, g_bytes{};

// Hands the lines to the file thread (g_lock held: only a move and a post).
void Flush(std::uint64_t nowUs) {
  g_flushedUs = nowUs;
  if (!g_writer || !g_file || g_writer->Size() == 0)
    return;
  auto text = std::make_shared<const std::string>(g_writer->Take());
  g_bytes += text->size();
  if (g_bytes > kMostSession)
    g_on = false; // long enough: what is there stays good
  // The thread not running (the unload): these lines are lost, no more.
  filework::Post([file = g_file, text] {
    if (file->failed)
      return;
    if (!file->out.is_open())
      file->out.open(file->path, std::ios::binary | std::ios::trunc);
    file->out << *text;
    file->out.flush();
    if (!file->out) {
      file->failed = true;
      log::Warn("run record: cannot write {}", log::Shown(file->path));
    }
  });
}

template <class Line> void Note(const Line &line) {
  if (!On())
    return;
  std::scoped_lock lock(g_lock);
  if (g_writer)
    g_writer->Add(line);
}
} // namespace

bool On() { return g_on.load(std::memory_order_relaxed); }

void Prepare(const std::filesystem::path &folder) {
  namespace fs = std::filesystem;
  std::error_code error;
  fs::create_directories(folder, error);
  // Named by their time: the oldest first.
  std::vector<std::pair<fs::path, std::uint64_t>> files;
  std::uint64_t bytes = 0;
  for (fs::directory_iterator it(folder, error), end; !error && it != end; it.increment(error)) {
    const auto kind = it->path().extension();
    if (kind != ".ttrace" && kind != ".tframes")
      continue;
    std::error_code unread;
    const auto size = it->file_size(unread);
    files.emplace_back(it->path(), unread ? 0 : size);
    bytes += files.back().second;
  }
  std::ranges::sort(files);
  std::size_t left = files.size();
  for (const auto &[path, size] : files) {
    if (left <= kMostFiles && bytes <= kMostBytes)
      break;
    fs::remove(path, error);
    bytes -= size;
    --left;
  }
}

void Begin(const std::filesystem::path &file, const std::string &role) {
  const auto now = net::NowUs();
  const auto wall = std::chrono::duration_cast<std::chrono::milliseconds>(
                        std::chrono::system_clock::now().time_since_epoch())
                        .count();
  std::scoped_lock lock(g_lock);
  g_file = std::make_shared<File>();
  g_file->path = file;
  g_writer.emplace(kNpcPuppetBase);
  g_writer->Begin(static_cast<std::uint64_t>(wall), now, role);
  g_bytes = 0;
  g_flushedUs = now;
  g_on = true;
}

void End(bool keep) {
  g_on = false;
  std::scoped_lock lock(g_lock);
  Flush(net::NowUs());
  // After its last write, on the same thread.
  if (!keep && g_file)
    filework::Post([file = g_file] {
      file->out.close();
      file->failed = true;
      std::error_code error;
      std::filesystem::remove(file->path, error);
      std::filesystem::remove(std::filesystem::path(file->path).replace_extension(".ttrace"),
                              error);
    });
  g_writer.reset();
  g_file.reset();
}

void NoteFrame(const tandem::runs::Frame &frame) {
  if (!On())
    return;
  std::scoped_lock lock(g_lock);
  if (!g_writer)
    return;
  g_writer->Add(frame);
  // (A frame may have begun before Begin read the clock.)
  if (frame.momentUs >= g_flushedUs + kFlushUs || g_writer->Size() >= kFlushBytes)
    Flush(frame.momentUs);
}
void NoteCar(const tandem::runs::Car &car) { Note(car); }
void NoteBody(const tandem::runs::Body &body) { Note(body); }
void NotePlaced(std::uint32_t id, tandem::runs::Holder holder) {
  if (!On())
    return;
  std::scoped_lock lock(g_lock);
  if (g_writer)
    g_writer->Placed(id, holder);
}
} // namespace tandem::plugin::runs
