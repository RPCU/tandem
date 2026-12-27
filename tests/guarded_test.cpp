// A value copied by threads while others replace it
// (core/include/tandem/guarded.hpp).

#include "tandem/guarded.hpp"

#include <doctest/doctest.h>

#include <atomic>
#include <memory>
#include <thread>
#include <vector>

using namespace tandem;

namespace {
struct Counted {
  static inline std::atomic<int> s_alive{0};
  int value{7};
  Counted() { ++s_alive; }
  ~Counted() {
    value = 0;
    --s_alive;
  }
};

// Its old value goes after the lock: a destructor that asks again (as an
// engine call might) would wait for ever otherwise.
struct Asks {
  Guarded<std::shared_ptr<Asks>> *from{};
  ~Asks() {
    if (from)
      (void)from->Copy();
  }
};
} // namespace

TEST_CASE("copied while replaced: each object is whole in the copy and goes once") {
  {
    Guarded<std::shared_ptr<Counted>> kept;
    std::atomic<int> broken{0};
    std::vector<std::thread> threads;
    for (int t = 0; t < 2; ++t)
      threads.emplace_back([&] {
        for (int i = 0; i < 20'000; ++i)
          if (const auto mine = kept.Copy(); mine && mine->value != 7)
            ++broken;
      });
    for (int t = 0; t < 2; ++t)
      threads.emplace_back([&] {
        for (int i = 0; i < 20'000; ++i)
          (void)kept.Exchange(i % 2 ? nullptr : std::make_shared<Counted>());
      });
    for (auto &thread : threads)
      thread.join();
    CHECK(broken == 0);
    CHECK(Counted::s_alive <= 1); // what is kept, at the most
  }
  CHECK(Counted::s_alive == 0);
}

TEST_CASE("the old value is let go outside the lock, by one caller") {
  Guarded<std::shared_ptr<Asks>> kept;
  auto first = std::make_shared<Asks>();
  first->from = &kept;
  CHECK(kept.Exchange(std::move(first)) == nullptr);
  CHECK(kept.Exchange(nullptr) != nullptr);
  CHECK(kept.Exchange(nullptr) == nullptr); // a second detach has nothing
  CHECK(kept.Copy() == nullptr);
}
