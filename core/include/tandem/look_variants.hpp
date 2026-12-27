#pragma once
// The variants of a look the bodies of this game were built in, and those the
// copies are to be built in (the plugin's engine/variants.hpp): two small books
// by entity, each bounded, so that a night's crowd costs what a street does.
#include <cstddef>
#include <cstdint>
#include <deque>
#include <unordered_map>

namespace tandem::variants {
class Book {
public:
  // The bodies kept, the oldest forgotten first: some streets' worth.
  static constexpr std::size_t kMost = 4096;

  // A body was built in `variant` (0: not known): what an earlier one of
  // that id wore is no more. What is wanted of it stands.
  void Built(std::uint64_t entity, std::uint64_t variant);
  std::uint64_t VariantOf(std::uint64_t entity) const;
  void Want(std::uint64_t entity, std::uint64_t variant);
  // As a body of `look` is built under that number. The game gives a number
  // again to another thing (a copy gone, the world left): one of another look
  // than the first built under it is not the copy, and what was asked is no
  // more.
  std::uint64_t Wanted(std::uint64_t entity, std::uint64_t look);
  std::size_t Size() const { return m_built.names.size() + m_wanted.names.size(); }

private:
  struct Names {
    std::unordered_map<std::uint64_t, std::uint64_t> names;
    std::deque<std::uint64_t> order;
    void Set(std::uint64_t entity, std::uint64_t variant);
    std::uint64_t Of(std::uint64_t entity) const;
  };
  Names m_built, m_wanted, m_looks; // (the look of each wanted one, once built)
};
} // namespace tandem::variants
