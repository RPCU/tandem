#include "tandem/look_variants.hpp"
#include "tandem/strong_count.hpp"

#include <doctest/doctest.h>

#include <atomic>
#include <thread>
#include <vector>

using tandem::variants::Book;

TEST_CASE("a body's variant is kept by its id, and a copy's is asked for") {
  Book book;
  CHECK(book.VariantOf(7) == 0);
  CHECK(book.Wanted(7, 0xF0) == 0);
  book.Built(7, 0xAA);
  CHECK(book.VariantOf(7) == 0xAA);
  // Streamed out and in under the same id, no one knows in which.
  book.Built(7, 0);
  CHECK(book.VariantOf(7) == 0);
  // What is asked is not what is worn, and stands for a body built again.
  book.Want(9, 0xBB);
  CHECK(book.Wanted(9, 0xF0) == 0xBB);
  CHECK(book.VariantOf(9) == 0);
  book.Built(9, 0xBB);
  CHECK(book.Wanted(9, 0xF0) == 0xBB);
  book.Want(9, 0); // its owner's look changed: as the engine likes
  CHECK(book.Wanted(9, 0xF0) == 0);
  CHECK(book.VariantOf(9) == 0xBB);
  // No entity: nothing.
  book.Built(0, 1), book.Want(0, 1);
  CHECK(book.VariantOf(0) == 0);
  CHECK(book.Wanted(0, 0xF0) == 0);
}

TEST_CASE("a builder nobody holds any more is not taken") {
  // A partner's game died here: the job came after its asker had let go, the
  // count was 0 and the memory another's (2026-12-28 00:59).
  std::int32_t gone = 0;
  CHECK_FALSE(tandem::TakeStrong(gone));
  CHECK(gone == 0);
  std::int32_t held = 1;
  CHECK(tandem::TakeStrong(held));
  CHECK(held == 2);
  // Let go of by its last holder while others ask: once 0, never up again.
  for (int round = 0; round < 200; ++round) {
    std::int32_t count = 1;
    std::atomic<int> taken{0};
    std::vector<std::jthread> threads;
    for (int i = 0; i < 4; ++i)
      threads.emplace_back([&] {
        if (tandem::TakeStrong(count)) {
          ++taken;
          std::atomic_ref(count).fetch_sub(1);
        }
      });
    std::atomic_ref(count).fetch_sub(1);
    threads.clear();
    CHECK(count == 0);
    CHECK_FALSE(tandem::TakeStrong(count));
  }
}

TEST_CASE("a night's crowd does not pile up in the book") {
  Book book;
  for (std::uint64_t id = 1; id <= 3 * Book::kMost; ++id)
    book.Built(id, id + 1);
  CHECK(book.Size() == Book::kMost);
  CHECK(book.VariantOf(1) == 0);
  CHECK(book.VariantOf(3 * Book::kMost) == 3 * Book::kMost + 1);
  // One said again is no second one, one taken out leaves its place.
  for (int again = 0; again < 100; ++again)
    book.Built(3 * Book::kMost, 5);
  CHECK(book.Size() == Book::kMost);
  book.Built(3 * Book::kMost, 0);
  book.Built(1, 2);
  CHECK(book.Size() == Book::kMost);
  CHECK(book.VariantOf(2 * Book::kMost + 1) != 0); // the oldest left is still there
}

TEST_CASE("a number given again to another thing is no copy") {
  Book book;
  book.Want(9, 0xBB);
  CHECK(book.Wanted(9, 0xF0) == 0xBB); // the copy, built
  CHECK(book.Wanted(9, 0xF0) == 0xBB); // and again, streamed back in
  CHECK(book.Wanted(9, 0xF1) == 0);    // a bag, a passer-by of ours
  CHECK(book.Wanted(9, 0xF0) == 0);    // and what comes after it
  // A new copy under it.
  book.Want(9, 0xCC);
  CHECK(book.Wanted(9, 0xF1) == 0xCC);
  CHECK(book.Size() == 1);
}
