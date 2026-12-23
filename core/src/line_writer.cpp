#include "tandem/line_writer.hpp"

#include <iterator>
#include <utility>

namespace tandem::lines {
Writer::Writer(Sink sink, Limits limits) : m_sink(std::move(sink)), m_limits(limits) {}

Writer::~Writer() { Stop(); }

std::uint64_t Writer::NowUs() {
  return static_cast<std::uint64_t>(std::chrono::duration_cast<std::chrono::microseconds>(
                                        std::chrono::steady_clock::now().time_since_epoch())
                                        .count());
}

void Writer::Start() {
  std::scoped_lock lock(m_lock);
  if (m_running)
    return;
  m_running = true;
  m_stop = false;
  m_thread = std::thread([this] { Run(); });
}

void Writer::Stop() {
  {
    std::scoped_lock lock(m_lock);
    if (!m_thread.joinable())
      return;
    m_stop = true;
  }
  m_wake.notify_all();
  m_thread.join();
  std::scoped_lock lock(m_lock);
  m_stop = false;
}

bool Writer::Running() const {
  std::scoped_lock lock(m_lock);
  return m_running;
}

Pushed Writer::Push(std::string line, bool keep) {
  std::unique_lock lock(m_lock);
  if (!m_running)
    return Pushed::NotRunning;
  const auto size = line.size();
  const bool full = m_queue.size() >= m_limits.lines || m_bytes + size > m_limits.bytes;
  const bool room = m_queue.size() < 2 * m_limits.lines && m_bytes + size <= 2 * m_limits.bytes;
  if (full && !(keep && room)) {
    ++m_dropped;
    m_droppedTotal.fetch_add(1, std::memory_order_relaxed);
    return Pushed::Dropped;
  }
  const bool wasEmpty = m_queue.empty();
  m_bytes += size;
  m_queue.push_back(std::move(line));
  ++m_pushed;
  m_waiting.store(m_queue.size(), std::memory_order_relaxed);
  lock.unlock();
  if (wasEmpty)
    m_wake.notify_one();
  return Pushed::Queued;
}

std::size_t Writer::Drain(std::chrono::milliseconds wait) {
  // The lock tried, never waited for: a fault on a thread that holds it
  // (inside Push) must not wait for itself.
  const auto deadline = std::chrono::steady_clock::now() + wait;
  std::unique_lock lock(m_lock, std::defer_lock);
  while (!lock.try_lock()) {
    if (std::chrono::steady_clock::now() >= deadline)
      return m_waiting.load(std::memory_order_relaxed);
    std::this_thread::sleep_for(std::chrono::milliseconds(1));
  }
  if (!m_running)
    return m_queue.size();
  const auto target = m_pushed;
  m_idle.wait_until(lock, deadline, [&] { return m_written >= target || !m_running; });
  return m_written >= target ? 0 : static_cast<std::size_t>(target - m_written);
}

bool Writer::TryPeek(std::vector<std::string> &out) {
  std::unique_lock lock(m_lock, std::try_to_lock);
  if (!lock.owns_lock())
    return false;
  out.assign(m_queue.begin(), m_queue.end());
  return true;
}

void Writer::Run() {
  std::vector<std::string> batch;
  std::unique_lock lock(m_lock);
  for (;;) {
    m_wake.wait(lock, [&] { return m_stop || !m_queue.empty() || m_dropped > 0; });
    if (m_queue.empty() && m_dropped == 0 && m_stop)
      break;
    batch.assign(std::make_move_iterator(m_queue.begin()), std::make_move_iterator(m_queue.end()));
    m_queue.clear();
    m_bytes = 0;
    m_waiting.store(0, std::memory_order_relaxed);
    const auto dropped = std::exchange(m_dropped, 0);
    m_writingSince.store(NowUs() | 1, std::memory_order_relaxed);
    lock.unlock();
    m_sink(batch, dropped);
    m_writingSince.store(0, std::memory_order_relaxed);
    lock.lock();
    m_written += batch.size();
    batch.clear();
    m_idle.notify_all();
  }
  m_running = false;
  m_idle.notify_all();
}
} // namespace tandem::lines
