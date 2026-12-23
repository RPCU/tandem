#pragma once

// Lines written by a thread of their own, in the order they came, the
// queue bounded (docs/architecture/netcode.md, "Frame cost"). The plugin's
// log goes through it: a line written and flushed on the caller's thread
// waits for the disk, and through Wine a file's write can take 100 ms and
// more (the command file and the pilot's state froze the driver's tick
// 116 to 280 ms, 2026-12-23). The writer wakes as soon as a line comes, so
// a reader of the file sees it within a write's time.
//
// What a crash or a stall must not lose: Drain waits a bounded time for
// the lines queued to be written (the plugin's exception handler), and
// TryPeek copies them without ever waiting for the lock (the stall report,
// which shares no lock with anything).

#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstddef>
#include <cstdint>
#include <deque>
#include <functional>
#include <mutex>
#include <span>
#include <string>
#include <thread>
#include <vector>

namespace tandem::lines {
struct Limits {
  std::size_t lines = 20'000;   // queued at most…
  std::size_t bytes = 8u << 20; // …and their text at most
};

// The writer's work, on its thread: `lines` in their order, then `dropped`
// (how many were refused since the last batch: a full queue), then the
// flush. Called one batch at a time, never from two threads at once.
using Sink = std::function<void(std::span<const std::string> lines, std::uint64_t dropped)>;

enum class Pushed { Queued, Dropped, NotRunning };

class Writer {
public:
  explicit Writer(Sink sink, Limits limits = {});
  ~Writer();
  Writer(const Writer &) = delete;
  Writer &operator=(const Writer &) = delete;

  void Start();
  // Every line queued is written, then the thread ends; a line pushed after
  // is NotRunning (its caller writes it itself).
  void Stop();
  bool Running() const;

  // Any thread. `keep` (a warning, an error): queued past the bound, up to
  // twice it. Dropped: counted, and said after the next batch.
  Pushed Push(std::string line, bool keep = false);

  // Any thread: waits at most `wait` for every line queued now to be
  // written; the lines still unwritten (0: all on disk). Its lock is only
  // tried (a fault inside Push must not wait for itself).
  std::size_t Drain(std::chrono::milliseconds wait);
  // Any thread, never waiting: a copy of the lines queued and not taken yet;
  // false when the lock was busy.
  bool TryPeek(std::vector<std::string> &out);

  // For a report, read without the lock.
  std::size_t Waiting() const { return m_waiting.load(std::memory_order_relaxed); }
  std::uint64_t DroppedTotal() const { return m_droppedTotal.load(std::memory_order_relaxed); }
  // Since when (steady clock, us) the sink has been writing a batch; 0: idle.
  std::uint64_t WritingSinceUs() const { return m_writingSince.load(std::memory_order_relaxed); }
  static std::uint64_t NowUs();

private:
  void Run();

  Sink m_sink;
  Limits m_limits;
  mutable std::mutex m_lock; // what follows; never held across the sink
  std::condition_variable m_wake, m_idle;
  std::deque<std::string> m_queue;
  std::size_t m_bytes = 0;
  std::uint64_t m_dropped = 0; // since the last batch
  std::uint64_t m_written = 0; // lines written, in all
  std::uint64_t m_pushed = 0;  // lines queued, in all
  bool m_running = false, m_stop = false;
  std::thread m_thread;
  std::atomic<std::size_t> m_waiting{0};
  std::atomic<std::uint64_t> m_droppedTotal{0};
  std::atomic<std::uint64_t> m_writingSince{0};
};
} // namespace tandem::lines
