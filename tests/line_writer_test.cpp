// Lines written by a thread of their own (tandem/line_writer.hpp): the
// plugin's log. Order, the bound, the drop notice, a reader's wait, and
// nothing lost at the stop or a crash's drain.

#include "tandem/line_writer.hpp"

#include <doctest/doctest.h>

#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdint>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

using namespace std::chrono_literals;
using namespace tandem;

namespace {
// What the sink was handed, and a gate that holds it (a disk that waits).
struct Disk {
  std::mutex lock;
  std::condition_variable changed;
  std::vector<std::string> lines;
  std::vector<std::uint64_t> notices; // each batch's dropped count, when not 0
  int batches = 0;
  bool held = false;

  lines::Sink Sink() {
    return [this](std::span<const std::string> batch, std::uint64_t dropped) {
      std::unique_lock guard(lock);
      changed.wait(guard, [&] { return !held; });
      lines.insert(lines.end(), batch.begin(), batch.end());
      if (dropped)
        notices.push_back(dropped);
      ++batches;
      changed.notify_all();
    };
  }
  void Hold(bool on) {
    {
      std::scoped_lock guard(lock);
      held = on;
    }
    changed.notify_all();
  }
  // Waits until `count` lines were written (false after `wait`).
  bool Until(std::size_t count, std::chrono::milliseconds wait) {
    std::unique_lock guard(lock);
    return changed.wait_for(guard, wait, [&] { return lines.size() >= count; });
  }
  std::size_t Size() {
    std::scoped_lock guard(lock);
    return lines.size();
  }
};
} // namespace

TEST_CASE("lines from many threads: all written, each thread's in its order") {
  Disk disk;
  lines::Writer writer(disk.Sink());
  writer.Start();
  constexpr int kThreads = 4, kLines = 2000;
  std::vector<std::thread> threads;
  for (int t = 0; t < kThreads; ++t)
    threads.emplace_back([&, t] {
      for (int i = 0; i < kLines; ++i)
        CHECK(writer.Push(std::to_string(t) + ":" + std::to_string(i)) == lines::Pushed::Queued);
    });
  for (auto &thread : threads)
    thread.join();
  writer.Stop();
  REQUIRE(disk.lines.size() == static_cast<std::size_t>(kThreads * kLines));
  std::vector<int> next(kThreads, 0);
  for (const auto &line : disk.lines) {
    const auto colon = line.find(':');
    const int t = std::stoi(line.substr(0, colon)), i = std::stoi(line.substr(colon + 1));
    CHECK(i == next[t]);
    next[t] = i + 1;
  }
  CHECK(disk.notices.empty());
  CHECK(writer.DroppedTotal() == 0);
}

TEST_CASE("a line is written at once: a reader of the file waits a write's time") {
  Disk disk;
  lines::Writer writer(disk.Sink());
  writer.Start();
  for (int i = 0; i < 20; ++i) {
    const auto before = std::chrono::steady_clock::now();
    writer.Push("line " + std::to_string(i));
    REQUIRE(disk.Until(static_cast<std::size_t>(i + 1), 1s));
    // (tens of ms at most for a scenario's helpers; far less here)
    CHECK(std::chrono::steady_clock::now() - before < 50ms);
  }
  writer.Stop();
}

TEST_CASE("the bound: the newest lines past it dropped and said, warnings kept up to twice it") {
  Disk disk;
  lines::Writer writer(disk.Sink(), {.lines = 10, .bytes = 1 << 20});
  writer.Start();
  disk.Hold(true);
  // The first is taken at once and held in the sink: the queue is empty.
  writer.Push("first");
  for (int i = 0; i < 200 && writer.Waiting() != 0; ++i)
    std::this_thread::sleep_for(1ms);
  for (int i = 0; i < 10; ++i)
    CHECK(writer.Push("kept " + std::to_string(i)) == lines::Pushed::Queued);
  CHECK(writer.Push("dropped 0") == lines::Pushed::Dropped);
  CHECK(writer.Push("dropped 1") == lines::Pushed::Dropped);
  for (int i = 0; i < 10; ++i)
    CHECK(writer.Push("warning " + std::to_string(i), true) == lines::Pushed::Queued);
  CHECK(writer.Push("warning past twice", true) == lines::Pushed::Dropped);
  CHECK(writer.Waiting() == 20);
  CHECK(writer.DroppedTotal() == 3);
  disk.Hold(false);
  writer.Stop();
  REQUIRE(disk.lines.size() == 21);
  CHECK(disk.lines.front() == "first");
  CHECK(disk.lines[1] == "kept 0");
  CHECK(disk.lines[10] == "kept 9");
  CHECK(disk.lines[11] == "warning 0");
  CHECK(disk.lines.back() == "warning 9");
  REQUIRE(disk.notices.size() == 1);
  CHECK(disk.notices[0] == 3);
}

TEST_CASE("the bound in bytes") {
  Disk disk;
  lines::Writer writer(disk.Sink(), {.lines = 1000, .bytes = 100});
  writer.Start();
  disk.Hold(true);
  writer.Push("first");
  for (int i = 0; i < 200 && writer.Waiting() != 0; ++i)
    std::this_thread::sleep_for(1ms);
  CHECK(writer.Push(std::string(60, 'a')) == lines::Pushed::Queued);
  CHECK(writer.Push(std::string(60, 'b')) == lines::Pushed::Dropped);
  CHECK(writer.Push(std::string(40, 'c')) == lines::Pushed::Queued);
  disk.Hold(false);
  writer.Stop();
  CHECK(disk.lines.size() == 3);
  CHECK(disk.notices == std::vector<std::uint64_t>{1});
}

TEST_CASE("the stop writes every line queued; after it, the caller writes its own") {
  Disk disk;
  lines::Writer writer(disk.Sink());
  writer.Start();
  disk.Hold(true);
  for (int i = 0; i < 500; ++i)
    writer.Push("line " + std::to_string(i));
  std::thread release([&] {
    std::this_thread::sleep_for(20ms);
    disk.Hold(false);
  });
  writer.Stop();
  release.join();
  CHECK(disk.lines.size() == 500);
  CHECK(disk.lines.back() == "line 499");
  CHECK_FALSE(writer.Running());
  CHECK(writer.Push("after") == lines::Pushed::NotRunning);
  // Started again (a plugin loaded again): it queues again.
  writer.Start();
  CHECK(writer.Push("again") == lines::Pushed::Queued);
  writer.Stop();
  CHECK(disk.lines.back() == "again");
}

TEST_CASE("a crash's drain: every line on disk, or how many were not after its wait") {
  Disk disk;
  lines::Writer writer(disk.Sink());
  writer.Start();
  for (int i = 0; i < 100; ++i)
    writer.Push("line " + std::to_string(i));
  CHECK(writer.Drain(1s) == 0);
  CHECK(disk.Size() == 100);

  // A disk that does not answer: the drain gives up and says how many.
  disk.Hold(true);
  writer.Push("held in the sink");
  for (int i = 0; i < 200 && writer.Waiting() != 0; ++i)
    std::this_thread::sleep_for(1ms);
  writer.Push("waiting 0");
  writer.Push("waiting 1");
  const auto before = std::chrono::steady_clock::now();
  CHECK(writer.Drain(30ms) == 3);
  CHECK(std::chrono::steady_clock::now() - before < 1s);
  // The stall report's copy, without waiting for anyone.
  std::vector<std::string> waiting;
  REQUIRE(writer.TryPeek(waiting));
  CHECK(waiting == std::vector<std::string>{"waiting 0", "waiting 1"});
  CHECK(writer.WritingSinceUs() != 0);
  disk.Hold(false);
  writer.Stop();
  CHECK(disk.Size() == 103);
  CHECK(writer.WritingSinceUs() == 0);
}
