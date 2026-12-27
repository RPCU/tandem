// The log's lines of one kind (core/include/tandem/log_budget.hpp).

#include "tandem/log_budget.hpp"

#include <doctest/doctest.h>

using namespace tandem;

TEST_CASE("a flood of one kind of line is cut, said, and hides no other") {
  LogBudget budget;
  std::uint32_t written = 0;
  std::uint64_t now = 5;
  for (int i = 0; i < 50'000; ++i, now += 100) // 5 s of it
    written += budget.Take(1, now).write;
  CHECK(written == LogBudget::kLines);
  CHECK(budget.Take(2, now).write); // another kind
  // Its window over: heard again, with how many were left out.
  const auto next = budget.Take(1, 5 + LogBudget::kWindowUs);
  CHECK(next.write);
  CHECK(next.left == 50'000 - LogBudget::kLines);
  CHECK(budget.Take(1, 6 + LogBudget::kWindowUs).left == 0); // said once
  // What a session says at once goes through whole.
  LogBudget quiet;
  for (int i = 0; i < 300; ++i)
    CHECK(quiet.Take(3, 100 + i).write);
}

TEST_CASE("the kinds counted are bounded: past them they share one") {
  LogBudget budget;
  std::uint32_t written = 0;
  for (std::uint64_t kind = 1; kind <= 100'000; ++kind)
    written += budget.Take(kind, 7).write;
  CHECK(written <= LogBudget::kKinds + LogBudget::kLines);
  CHECK(written >= LogBudget::kKinds);
}

TEST_CASE("a script's line is of a kind by its first words, whoever it is about") {
  CHECK(KindOfText("player 2: on foot") == KindOfText("player 13: on foot"));
  CHECK(KindOfText("player 2: on foot") != KindOfText("player 2: drives a car"));
  CHECK(KindOfText("street: vehicle 16777217 Vehicle.v_a spawning at 1") ==
        KindOfText("street: vehicle 5 Vehicle.v_a spawning at 9"));
  CHECK(KindOfText("") != 0);
}
