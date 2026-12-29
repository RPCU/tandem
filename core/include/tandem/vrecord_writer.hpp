#pragma once

// The V record's writes off the game thread (docs/architecture/progression.md,
// "The design"). A guest in the host's world writes its V's record every 5 s
// (a 233 KB text, 2026-12-23): through Wine the copy, the write and the
// rename ran on the game thread. A thread of the writer's own makes them, in
// the order of kWriteSteps; the game thread posts the text and goes on.
//
// What keeps it safe:
// - the newest text posted always reaches the disk: a text still waiting
//   when a newer one comes is dropped (the newer holds all it held), never
//   the newest;
// - each write's steps keep their order (.bak, .new, the rename): a kill at
//   any moment leaves a record whole, as before;
// - Wait gives a write's result before going on (home, a leave, the exit),
//   within a limit; Stop writes the newest waiting before it returns;
// - every result (a failure too) comes back to the poster (TakeResults).

#include <chrono>
#include <condition_variable>
#include <cstdint>
#include <deque>
#include <filesystem>
#include <functional>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <thread>
#include <vector>

namespace tandem::vrecord {

// The file work a write needs (a test gives its own). Each answers whether
// it was done; `error` says why not.
struct FileOps {
  std::function<bool(const std::filesystem::path &)> exists;
  std::function<bool(const std::filesystem::path &from, const std::filesystem::path &to,
                     std::string &error)>
      copy; // over what is there
  std::function<bool(const std::filesystem::path &, const std::string &text)> write;
  std::function<bool(const std::filesystem::path &from, const std::filesystem::path &to,
                     std::string &error)>
      rename; // over what is there
  std::function<void(const std::filesystem::path &)> remove;
  // Whether the file reads: one that does not is never kept as the last good
  // copy, over one that did. (None given: every file does.)
  std::function<bool(const std::filesystem::path &)> reads;
};
// The disk's (std::filesystem, an ofstream flushed).
FileOps RealFiles();
// The same, for V's records: `reads` is the record's (vrecord::Read).
FileOps RecordFiles();

struct WriteResult {
  std::uint64_t seq = 0; // the post it answers (Writer::Post)
  std::filesystem::path path;
  std::size_t bytes = 0;
  std::string failed;   // "" written; else the step and why (the file keeps its last write)
  std::string notKept;  // the last-good copy not made (written on): why
  std::uint64_t us = 0; // how long the write took
};

// One write, its steps in kWriteSteps' order: the file as it stands to
// `path`.bak (when there is one), the text to `path`.new, renamed over
// `path`. A failed step stops the write and removes the .new.
WriteResult WriteFile(const std::filesystem::path &path, const std::string &text,
                      const FileOps &ops);

class Writer {
public:
  explicit Writer(FileOps ops = RealFiles());
  ~Writer(); // Stop()
  Writer(const Writer &) = delete;
  Writer &operator=(const Writer &) = delete;

  // Any thread: `text` to be written to `path`, after the write in hand; a
  // text posted before and not begun is dropped. The post's number (counts
  // from 1). 0: stopped, nothing posted.
  std::uint64_t Post(std::filesystem::path path, std::string text);
  // The same, its text made by the writer's thread (`make` owns all it reads):
  // a V's record is 3 to 5 ms of text (instance c, 2026-12-27), once every
  // 5 s, and now sooner after a gain.
  std::uint64_t Post(std::filesystem::path path, std::function<std::string()> make);
  // Any thread: the result of post `seq`, or of a newer post that replaced
  // it, once written; nullopt when `limit` ran out first (the write goes on).
  std::optional<WriteResult> Wait(std::uint64_t seq, std::chrono::milliseconds limit);
  // Any thread: the results since the last call, oldest first.
  std::vector<WriteResult> TakeResults();
  // Writes what is waiting, then ends the thread; true when that was done
  // within `limit` (else the thread is left to finish on its own: detached).
  bool Stop(std::chrono::milliseconds limit = std::chrono::seconds(3));

private:
  struct Job {
    std::uint64_t seq = 0;
    std::filesystem::path path;
    std::function<std::string()> make;
  };
  struct Shared {
    FileOps ops;
    std::mutex lock;
    std::condition_variable changed;
    std::optional<Job> waiting;
    bool busy = false;
    bool stopping = false;
    bool done = false;
    std::uint64_t posted = 0;
    std::uint64_t written = 0; // the newest post whose write is over
    std::optional<WriteResult> last;
    std::deque<WriteResult> results;
  };
  static void Run(const std::shared_ptr<Shared> &shared);

  std::shared_ptr<Shared> m_shared;
  std::thread m_thread;
};
} // namespace tandem::vrecord
