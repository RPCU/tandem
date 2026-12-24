#include "tandem/twins.hpp"

#include "tandem/regions.hpp"

#include <algorithm>
#include <tuple>

namespace tandem::twins {
std::vector<Pair> Match(std::span<const Body> theirs, std::span<const Body> ours, float reach) {
  std::vector<Pair> pairs;
  std::vector<bool> taken(ours.size()), matched(theirs.size());
  struct Candidate {
    float distance{};
    std::size_t theirs{}, ours{};
  };
  const auto nearestFirst = [](const Candidate &a, const Candidate &b) {
    return std::tie(a.distance, a.theirs, a.ours) < std::tie(b.distance, b.theirs, b.ours);
  };
  // 1. The same placed entity: ours of the entry theirs is a member of
  // (regions::OfEntry), wherever each stands; the nearest pairs first among
  // the members of one entry.
  std::vector<Candidate> named;
  for (std::size_t t = 0; t < theirs.size(); ++t) {
    if (theirs[t].entity == 0)
      continue;
    // Named: its twin is one of that entry, or none (never a neighbour).
    matched[t] = true;
    for (std::size_t o = 0; o < ours.size(); ++o)
      if (regions::SameEntry(theirs[t].entity, ours[o].entity))
        named.push_back({regions::Distance(theirs[t].position, ours[o].position), t, o});
  }
  std::ranges::sort(named, nearestFirst);
  std::vector<bool> paired(theirs.size());
  for (const auto &candidate : named) {
    if (paired[candidate.theirs] || taken[candidate.ours])
      continue;
    paired[candidate.theirs] = true;
    taken[candidate.ours] = true;
    // Ours in a fight is never given up: that proxy has no twin.
    if (!ours[candidate.ours].busy)
      pairs.push_back({.theirs = candidate.theirs, .ours = candidate.ours, .identity = true});
  }
  // 2. The rest by record and place: every pair in reach, nearest first.
  std::vector<Candidate> candidates;
  for (std::size_t t = 0; t < theirs.size(); ++t) {
    if (matched[t])
      continue;
    for (std::size_t o = 0; o < ours.size(); ++o) {
      if (taken[o] || ours[o].busy || ours[o].entity != 0 || ours[o].record != theirs[t].record)
        continue;
      const float distance = regions::Distance(theirs[t].position, ours[o].position);
      if (distance < reach)
        candidates.push_back({distance, t, o});
    }
  }
  std::ranges::sort(candidates, nearestFirst);
  for (const auto &candidate : candidates) {
    if (matched[candidate.theirs] || taken[candidate.ours])
      continue;
    matched[candidate.theirs] = true;
    taken[candidate.ours] = true;
    pairs.push_back({.theirs = candidate.theirs, .ours = candidate.ours});
  }
  std::ranges::sort(pairs, {}, &Pair::theirs);
  return pairs;
}

Stands StandsFor(std::span<const StandIn> theirs, std::span<const Body> ours, std::size_t self,
                 const proto::Vec3 &at, float reach) {
  std::vector<Body> posts;
  for (const auto &one : theirs)
    posts.push_back(one.post);
  for (const auto &pair : Match(posts, ours, reach)) {
    if (pair.ours != self)
      continue;
    const auto &by = theirs[pair.theirs];
    if (!by.here)
      return Stands::Coming;
    return regions::Distance(by.at, at) < reach ? Stands::Beside : Stands::Here;
  }
  return Stands::No;
}
} // namespace tandem::twins
