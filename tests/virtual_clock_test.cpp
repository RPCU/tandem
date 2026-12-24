// The simulated clock the other tests run on (tandem/sim/virtual_clock.hpp).

#include "tandem/sim/virtual_clock.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <thread>

namespace {
using namespace std::chrono_literals;
using Clock = std::chrono::steady_clock;
} // namespace

TEST_CASE("simulated time: stands while a thread computes, whoever joins whom beside it") {
  if (tandem::sim::TimeIsReal())
    return;
  // One that only waits: it moves the clock as soon as nobody else counts.
  std::atomic<bool> stop{};
  std::thread steps([&] {
    while (!stop)
      std::this_thread::sleep_for(2ms);
  });
  Clock::duration joined{}, late{};
  for (int i = 0; i < 300; ++i) {
    Clock::time_point ended;
    std::thread other([&] {
      std::this_thread::sleep_for(20ms);
      ended = Clock::now();
    });
    other.join(); // it ends during the join
    joined = std::max(joined, Clock::now() - ended);
    std::thread before([] {});
    std::this_thread::sleep_for(20ms);
    const auto from = Clock::now();
    before.join(); // it ended before the join
    late = std::max(late, Clock::now() - from);
  }
  stop = true;
  steps.join();
  CHECK(joined < 1ms);
  CHECK(late < 1ms);
}

TEST_CASE("simulated time: a wait lasts what it says, and the shorter ones pass first") {
  if (tandem::sim::TimeIsReal())
    return;
  const auto start = Clock::now();
  std::atomic<int> turns{};
  std::thread shorter([&] {
    for (int i = 0; i < 10; ++i, ++turns)
      std::this_thread::sleep_for(1s);
  });
  std::this_thread::sleep_for(9500ms);
  CHECK(turns == 9);
  shorter.join();
  const auto took = Clock::now() - start;
  CHECK(took >= 10s);
  CHECK(took < 10s + 1ms);
}
