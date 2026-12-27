#include "tandem/loose_parts.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <vector>

using namespace tandem;

TEST_CASE("loose parts: never more than the engine has room for, and none left out") {
  CHECK(loose::kStretch < loose::kEngineRoom);
  CHECK(loose::Stretches({}) == std::vector<std::size_t>{0});
  CHECK(loose::Stretches(std::vector<bool>(300, false)) == std::vector<std::size_t>{300});
  CHECK(loose::Stretches(std::vector<bool>(160, true)) == std::vector<std::size_t>{160});
  CHECK(loose::Stretches(std::vector<bool>(161, true)) == std::vector<std::size_t>{160, 161});
  CHECK(loose::Stretches(std::vector<bool>(45, true), 20) == std::vector<std::size_t>{20, 40, 45});
  CHECK(loose::Stretches(std::vector<bool>(2, true), 0) == std::vector<std::size_t>{1, 2});
  // The body that crashed: 219 at least, some of its parts on others.
  std::vector<bool> body;
  for (int i = 0; i < 400; ++i)
    body.push_back(i % 9 != 0);
  std::size_t from = 0;
  for (const auto end : loose::Stretches(body)) {
    CHECK(end > from);
    CHECK(std::count(body.begin() + static_cast<std::ptrdiff_t>(from),
                     body.begin() + static_cast<std::ptrdiff_t>(end), true) <= 160);
    from = end;
  }
  CHECK(from == body.size());
}
