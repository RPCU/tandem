// One loot for every player (tandem/loot.hpp; docs/architecture/loot.md,
// "Shared loot"): the host's list of what each thing holds, each game's copy
// of it, and who has what in the end: nothing twice, nothing lost.

#include "tandem/loot.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <array>
#include <deque>
#include <limits>
#include <map>
#include <random>
#include <utility>
#include <vector>

using namespace tandem;
using loot::Book;
using loot::Shelf;
using loot::Stacks;
using How = loot::Shelf::Want::How;

namespace {
constexpr std::uint64_t kTick = 250'000;
constexpr proto::LootKey kBox{proto::LootKind::Placed, 77};

proto::LootStack Stack(std::uint64_t record, std::uint32_t quantity = 1, std::uint32_t seed = 0) {
  return {.item = {record, seed, quantity}, .stats = {}};
}

// Two or three games and the wire between them: ours (1) hosts. Each has its
// own copy of every thing, and a V with a pack.
struct World {
  struct Game {
    Shelf shelf;
    std::map<proto::LootKey, Stacks> copies; // the things this world has
    Stacks pack;
    std::deque<proto::Message> in, out; // from and to the host
    bool near{true};
    std::uint32_t backs{};
  };
  Book book;
  std::map<proto::PlayerId, Game> games;
  std::uint64_t now{1'000'000};
  bool body{}, loose{};
  proto::PlayerId owner{};                // of a body
  std::map<proto::LootKey, Stacks> first; // each list as it was first said

  explicit World(proto::PlayerId players) {
    for (proto::PlayerId id = 1; id <= players; ++id)
      games[id].shelf.Begin(now, id == 1);
  }

  static std::vector<Shelf::Held> HeldBy(const Stacks &stacks) {
    std::vector<Shelf::Held> held;
    for (const auto &stack : stacks)
      held.push_back({.stack = stack, .everyones = stack.item.record >= 1000});
    return held;
  }

  void Look(proto::PlayerId id, const proto::LootKey &what) {
    auto &game = games[id];
    auto &copy = game.copies.at(what);
    const auto wants = game.shelf.See({.what = what,
                                       .own = body ? id == owner : id == 1,
                                       .body = body,
                                       .loose = loose,
                                       .inReach = game.near,
                                       .nowUs = now},
                                      HeldBy(copy));
    for (const auto &want : wants) {
      if (want.how == How::Give)
        loot::Add(copy, want.stack);
      else if (want.how == How::Take)
        CHECK(loot::Remove(copy, want.stack.item.record, want.ourSeed, want.stack.item.quantity) ==
              want.stack.item.quantity);
    }
    game.shelf.Settled(what, HeldBy(copy));
  }

  // A V takes from its own copy, as the game does: at once.
  void Take(proto::PlayerId id, const proto::LootKey &what, std::uint64_t record,
            std::uint32_t seed = 0, std::uint32_t quantity = 1) {
    auto &game = games[id];
    const auto got = loot::Remove(game.copies.at(what), record, seed, quantity);
    if (got > 0)
      loot::Add(game.pack, Stack(record, got, seed));
  }

  void Say(const proto::LootTaken &taken, proto::PlayerId to) {
    for (auto &[id, game] : games)
      if (to == 0 || to == id)
        game.in.push_back(taken);
  }
  void Tell(const proto::LootKey &what, bool everyone) {
    const auto askers = book.TakeAskers(what);
    const auto *stacks = book.Find(what);
    REQUIRE(stacks);
    first.try_emplace(what, *stacks);
    for (auto &[id, game] : games)
      if (everyone || askers.contains(id))
        game.in.push_back(proto::LootList{.what = what, .flags = 0, .stacks = *stacks});
  }
  // The host's endpoint hears one game.
  void HostHears(proto::PlayerId from, const proto::Message &message) {
    if (const auto *list = std::get_if<proto::LootList>(&message)) {
      CHECK(proto::Fits(*list));
      switch (book.Offer(*list, from, from == 1)) {
      case Book::Heard::Ignored:
      case Book::Heard::Waits:
        break;
      case Book::Heard::AskOurGame:
        // Our own game: looks at its copy, or says it has none.
        if (games[1].copies.contains(list->what))
          Look(1, list->what);
        else if (games[1].shelf.OfferFar(list->what))
          Speak(1);
        else if (book.Absent(list->what)) {
          Tell(list->what, false);
          games[1].in.push_back(
              proto::LootList{.what = list->what, .flags = 0, .stacks = *book.Find(list->what)});
        }
        break;
      case Book::Heard::Listed:
        Tell(list->what, false);
        break;
      case Book::Heard::Changed:
        Tell(list->what, true);
        break;
      }
    } else if (const auto *claim = std::get_if<proto::LootTaken>(&message)) {
      auto said = *claim;
      said.taker = from;
      const auto answer = book.Claim(said, from == 1);
      Say(answer, answer.item.quantity > 0 ? 0 : from);
    }
  }
  void Speak(proto::PlayerId id) {
    for (auto &word : games[id].shelf.TakeWords())
      games[id].out.push_back(std::move(word));
  }
  void Hears(proto::PlayerId id) {
    auto &game = games[id];
    const auto message = std::move(game.in.front());
    game.in.pop_front();
    if (const auto *list = std::get_if<proto::LootList>(&message))
      game.shelf.Hear(*list);
    else if (const auto *taken = std::get_if<proto::LootTaken>(&message))
      game.shelf.Hear(*taken, id);
    for (const auto &back : game.shelf.TakeBacks()) {
      const auto gone =
          loot::Remove(game.pack, back.item.record, back.item.seed, back.item.quantity);
      CHECK(gone == back.item.quantity);
      game.backs += gone;
    }
  }
  // Everything said is heard, every copy looked at.
  void Rest(int ticks = 4) {
    for (int i = 0; i < ticks; ++i) {
      now += kTick;
      for (auto &[id, game] : games)
        for (const auto &[what, copy] : game.copies)
          Look(id, what);
      bool more = true;
      while (more) {
        more = false;
        for (auto &[id, game] : games) {
          Speak(id);
          while (!game.out.empty()) {
            const auto message = std::move(game.out.front());
            game.out.pop_front();
            HostHears(id, message);
            more = true;
          }
          while (!game.in.empty()) {
            Hears(id);
            more = true;
          }
        }
      }
    }
  }
  std::uint32_t Packed(std::uint64_t record, std::uint32_t seed = 0) const {
    std::uint32_t all = 0;
    for (const auto &[id, game] : games)
      all += loot::Count(game.pack, record, seed);
    return all;
  }
};

bool Alike(Stacks a, Stacks b) { return loot::Beyond(a, b).empty() && loot::Beyond(b, a).empty(); }
} // namespace

TEST_CASE("loot: every copy of a container holds the host's list") {
  World world(3);
  world.games[1].copies[kBox] = {Stack(1, 30), Stack(2, 1, 5)};
  world.games[2].copies[kBox] = {Stack(1, 12), Stack(3, 1, 9)};
  world.games[3].copies[kBox] = {}; // looted in its own world before
  CHECK_FALSE(world.games[2].shelf.Hides(kBox, world.now));
  world.Look(2, kBox);
  CHECK(world.games[2].shelf.Hides(kBox, world.now)); // asked: not shown yet
  CHECK_FALSE(world.games[2].shelf.Hides(kBox, world.now + Shelf::kHiddenUs));
  world.Rest();
  for (const auto &[id, game] : world.games)
    CHECK(Alike(game.copies.at(kBox), {Stack(1, 30), Stack(2, 1, 5)}));
  CHECK(world.games[2].shelf.SettledAt(kBox));
  CHECK_FALSE(world.games[2].shelf.Hides(kBox, world.now));

  // One takes: gone for everybody.
  world.Take(2, kBox, 2, 5);
  world.Rest(1);
  world.Rest(1);
  for (const auto &[id, game] : world.games)
    CHECK(Alike(game.copies.at(kBox), {Stack(1, 30)}));
  CHECK(world.Packed(2, 5) == 1);
  // Part of a stack (ammunition past what V carries).
  world.Take(3, kBox, 1, 0, 20);
  world.Rest(2);
  for (const auto &[id, game] : world.games)
    CHECK(Alike(game.copies.at(kBox), {Stack(1, 10)}));
}

TEST_CASE("loot: the host's world has none of it: the first asker's list is everyone's") {
  World world(3);
  world.games[2].copies[kBox] = {Stack(1, 3)};
  world.games[3].copies[kBox] = {Stack(4, 1, 2)};
  world.Rest();
  CHECK(Alike(world.games[3].copies.at(kBox), world.games[2].copies.at(kBox)));
  const auto left = world.games[2].copies.at(kBox);
  // Emptied by a guest: empty too once the host comes by, its own copy full.
  for (const auto &stack : left)
    world.Take(2, kBox, stack.item.record, stack.item.seed, stack.item.quantity);
  world.Rest(2);
  world.games[1].copies[kBox] = {Stack(1, 3)};
  world.Rest(2);
  CHECK(world.games[1].copies.at(kBox).empty());
}

TEST_CASE("loot: what a guest emptied far from the host is empty for it in a later session") {
  std::vector<std::uint64_t> saved;
  {
    World world(2);
    world.games[2].copies[kBox] = {Stack(1, 3), Stack(2, 1, 5)};
    world.Rest();
    CHECK_FALSE(world.games[1].shelf.TakeFarChanged()); // nobody took from it
    world.Take(2, kBox, 2, 5);
    world.Rest(2);
    CHECK(world.games[1].shelf.TakeFarChanged());
    saved = world.games[1].shelf.Far();
    REQUIRE(saved.size() == 4); // its id, one stack left
    CHECK(saved[0] == kBox.id);
  }
  // The same host, its world never there: a guest asks, then its own V comes.
  World world(2);
  world.games[1].shelf.SetFar(saved);
  world.games[2].copies[kBox] = {Stack(7)};
  world.Rest();
  CHECK(Alike(world.games[2].copies.at(kBox), {Stack(1, 3)}));
  world.games[1].copies[kBox] = {Stack(1, 3), Stack(2, 1, 5), Stack(9)};
  world.Rest();
  CHECK(Alike(world.games[1].copies.at(kBox), {Stack(1, 3)}));
  CHECK(world.games[1].shelf.TakeFarChanged());
  CHECK(world.games[1].shelf.Far().empty());
  // No list of ours (a save of something else): none.
  Shelf odd;
  odd.Begin(1, true);
  odd.SetFar({5, 900, 1});
  CHECK(odd.Far().empty());
}

TEST_CASE("loot: two take the same within a ping: one has it, the other gives it back") {
  World world(3);
  for (auto &[id, game] : world.games)
    game.copies[kBox] = {Stack(1, 10), Stack(2, 1, 5)};
  world.Rest();
  world.Take(2, kBox, 2, 5);
  world.Take(3, kBox, 2, 5);
  world.Take(2, kBox, 1, 0, 10);
  world.Take(1, kBox, 1, 0, 4);
  world.Rest();
  CHECK(world.Packed(2, 5) == 1);
  CHECK(world.Packed(1) == 10);
  CHECK(world.games[2].backs + world.games[3].backs + world.games[1].backs == 5);
  for (const auto &[id, game] : world.games)
    CHECK(game.copies.at(kBox).empty());
}

TEST_CASE("loot: an iconic is everyone's: who loses the race keeps the one it took") {
  World world(2);
  for (auto &[id, game] : world.games)
    game.copies[kBox] = {Stack(1000, 1, 5)};
  world.Rest();
  world.Take(1, kBox, 1000, 5);
  world.Take(2, kBox, 1000, 5);
  world.Rest();
  CHECK(world.Packed(1000, 5) == 2);
  CHECK(world.games[1].backs + world.games[2].backs == 0);
}

TEST_CASE("loot: taken before the list came: a claim if it was the list's, given back if not") {
  World world(2);
  world.games[1].copies[kBox] = {Stack(1, 2), Stack(2, 1, 5)};
  world.games[2].copies[kBox] = {Stack(1, 3), Stack(9, 1, 1)};
  world.Look(2, kBox); // asked
  world.Take(2, kBox, 1, 0, 3);
  world.Take(2, kBox, 9, 1);
  world.now += kTick;
  world.Look(2, kBox); // seen leaving, its list still on its way
  world.Rest();
  CHECK(loot::Count(world.games[2].pack, 1, 0) == 2);
  CHECK(loot::Count(world.games[2].pack, 9, 1) == 0);
  CHECK(Alike(world.games[2].copies.at(kBox), {Stack(2, 1, 5)}));
  CHECK(Alike(world.games[1].copies.at(kBox), {Stack(2, 1, 5)}));
}

TEST_CASE("loot: a body's list is its owner's; with no word of it, the first asker's") {
  const proto::LootKey body{proto::LootKind::Npc, 65537};
  World world(3);
  world.body = true;
  world.owner = 2;
  world.games[1].copies[body] = {Stack(7, 1, 1)};
  world.games[3].copies[body] = {Stack(8, 1, 1)};
  world.Rest(2);
  CHECK(world.book.Size() == 0); // both wait for the owner
  world.games[2].copies[body] = {Stack(1, 5)};
  world.Rest(2);
  for (const auto &[id, game] : world.games)
    CHECK(Alike(game.copies.at(body), {Stack(1, 5)}));

  const proto::LootKey other{proto::LootKind::Npc, 65538};
  World silent(3);
  silent.body = true;
  silent.owner = 0;
  silent.games[2].copies[other] = {Stack(1, 5)};
  silent.games[3].copies[other] = {Stack(2, 5)};
  silent.Rest(4);
  CHECK(silent.book.Size() == 0);
  silent.now += Shelf::kAgainUs;
  silent.Rest(2);
  CHECK(silent.book.Size() == 1);
  CHECK(Alike(silent.games[2].copies.at(other), silent.games[3].copies.at(other)));
}

TEST_CASE("loot: no answer at all: our own copy, told, and the list still taken when it comes") {
  Shelf shelf;
  shelf.Begin(1, false);
  std::uint64_t now = 1'000'000;
  for (int i = 0; i < 50; ++i, now += kTick)
    shelf.See({.what = kBox, .inReach = true, .nowUs = now}, {{.stack = Stack(1)}});
  CHECK(shelf.StateOf(kBox) == Shelf::State::Alone);
  CHECK(shelf.TakeWords().size() == 3);
  shelf.Hear(proto::LootList{.what = kBox, .flags = 0, .stacks = {}});
  const auto wants =
      shelf.See({.what = kBox, .inReach = true, .nowUs = now}, {{.stack = Stack(1)}});
  REQUIRE(wants.size() == 1);
  CHECK(wants[0].how == How::Take);
}

TEST_CASE("loot: a loose thing keeps its own seed and takes the list's stats") {
  World world(2);
  world.loose = true;
  auto ours = Stack(5, 1, 11);
  ours.stats = {{.stat = 3, .value = 4.f}};
  world.games[1].copies[kBox] = {ours};
  world.games[2].copies[kBox] = {Stack(5, 1, 22)};
  world.Look(2, kBox);
  world.Speak(2);
  world.HostHears(2, world.games[2].out.front());
  world.games[2].out.clear();
  world.Speak(1);
  world.HostHears(1, world.games[1].out.front());
  world.games[1].out.clear();
  REQUIRE(world.games[2].in.size() == 1);
  world.Hears(2);
  const auto wants = world.games[2].shelf.See(
      {.what = kBox, .loose = true, .inReach = true, .nowUs = world.now + kTick},
      World::HeldBy(world.games[2].copies[kBox]));
  REQUIRE(wants.size() == 1);
  CHECK(wants[0].how == How::Stamp);
  CHECK(wants[0].ourSeed == 22);
  CHECK(wants[0].stack.stats == ours.stats);
  // Both pick it up at once: the loser gives back the one it has, by its own seed.
  world.now += 2 * kTick;
  world.Take(1, kBox, 5, 11);
  world.Take(2, kBox, 5, 22);
  world.games[1].in.clear();
  world.games[1].shelf.Hear(proto::LootList{.what = kBox, .flags = 0, .stacks = {ours}});
  world.Rest();
  CHECK(world.Packed(5, 11) + world.Packed(5, 22) == 1);
}

TEST_CASE("loot: what the host's world puts in a container comes into every copy") {
  World world(2);
  for (auto &[id, game] : world.games)
    game.copies[kBox] = {Stack(1)};
  world.Rest();
  loot::Add(world.games[1].copies[kBox], Stack(6, 2));
  loot::Add(world.games[2].copies[kBox], Stack(7, 2)); // a guest's world decides nothing
  world.Rest();
  for (const auto &[id, game] : world.games)
    CHECK(Alike(game.copies.at(kBox), {Stack(1), Stack(6, 2)}));
}

TEST_CASE("loot: an item our game cannot hold stays in the list, and is no take of ours") {
  Shelf shelf;
  shelf.Begin(1, false);
  const Shelf::Look look{.what = kBox, .inReach = true, .nowUs = 1'000'000};
  shelf.See(look, {});
  shelf.TakeWords();
  shelf.Hear(proto::LootList{.what = kBox, .flags = 0, .stacks = {Stack(1), Stack(66)}});
  auto next = look;
  next.nowUs += kTick;
  CHECK(shelf.See(next, {}).size() == 2);
  shelf.Settled(kBox, {{.stack = Stack(1)}}); // 66: a mod's we lack
  next.nowUs += kTick;
  CHECK(shelf.See(next, {{.stack = Stack(1)}}).empty());
  CHECK(shelf.TakeWords().empty());
}

TEST_CASE("loot: streamed out and in, and a guest's own load: what was taken stays gone") {
  World world(2);
  for (auto &[id, game] : world.games)
    game.copies[kBox] = {Stack(1), Stack(2)};
  world.Rest();
  world.games[2].copies.erase(kBox);
  world.Take(1, kBox, 1);
  world.Rest(8);
  // Back, as it left: what another took meanwhile goes, and nothing is ours.
  world.games[2].copies[kBox] = {Stack(1), Stack(2)};
  world.Rest(2);
  CHECK(Alike(world.games[2].copies.at(kBox), {Stack(2)}));
  // Its game loads a save of before all this.
  world.games[2].shelf.NewWorld();
  world.games[2].copies[kBox] = {Stack(1), Stack(2)};
  world.Rest(3);
  CHECK(Alike(world.games[2].copies.at(kBox), {Stack(2)}));
  CHECK(world.games[2].pack.empty());
}

TEST_CASE("loot: the host loads a save: its containers as it has them, less what guests took") {
  const proto::LootKey body{proto::LootKind::Npc, 9};
  World world(2);
  for (auto &[id, game] : world.games)
    game.copies[kBox] = {Stack(1), Stack(2), Stack(3)};
  world.Rest();
  world.Take(1, kBox, 1);
  world.Take(2, kBox, 2);
  world.Rest(2);
  world.book.Offer({.what = body, .flags = proto::kLootOwn, .stacks = {Stack(5)}}, 1, true);
  const proto::LootKey theirs{proto::LootKind::Npc, 10};
  world.book.Offer({.what = theirs, .flags = proto::kLootOwn, .stacks = {Stack(5)}}, 2, false);
  // Its pack is the save's again, and its container full.
  world.book.OurWorldAnew(1);
  CHECK_FALSE(world.book.Find(body));
  CHECK(world.book.Find(theirs));
  world.games[1].shelf.NewWorld();
  world.games[1].pack.clear();
  world.games[1].copies[kBox] = {Stack(1), Stack(2), Stack(3)};
  world.Rest(3);
  for (const auto &[id, game] : world.games)
    CHECK(Alike(game.copies.at(kBox), {Stack(1), Stack(3)}));
  CHECK(world.Packed(2) == 1);
}

TEST_CASE("loot: a claim cut off is made again as the session comes back") {
  World world(2);
  for (auto &[id, game] : world.games)
    game.copies[kBox] = {Stack(1), Stack(2)};
  world.Rest();
  auto &guest = world.games[2];
  world.Take(2, kBox, 1);
  world.now += kTick;
  world.Look(2, kBox);
  CHECK(guest.shelf.TakeWords().size() == 1); // lost with the line
  guest.shelf.End(world.now);
  world.now += 20'000'000;
  guest.shelf.Begin(world.now, false);
  world.Rest(3);
  CHECK(Alike(world.games[1].copies.at(kBox), {Stack(2)}));
  CHECK(Alike(guest.copies.at(kBox), {Stack(2)}));
  CHECK(world.Packed(1) == 1);
}

TEST_CASE("loot: the host's record is bounded: one nobody took from goes first") {
  Book book;
  for (std::uint64_t i = 1; i <= Book::kMaxListed; ++i)
    book.Offer({.what = {proto::LootKind::Placed, i}, .flags = 0, .stacks = {Stack(1)}}, 1, true);
  book.Claim({.what = {proto::LootKind::Placed, 1}, .item = {1, 0, 1}, .refused = 0, .taker = 2},
             false);
  book.Offer({.what = {proto::LootKind::Placed, 99'999}, .flags = 0, .stacks = {}}, 1, true);
  CHECK(book.Size() == Book::kMaxListed);
  CHECK(book.Find({proto::LootKind::Placed, 1}));
  CHECK_FALSE(book.Find({proto::LootKind::Placed, 2}));
  // A claim on one forgotten: its taker keeps what it took.
  const auto answer = book.Claim(
      {.what = {proto::LootKind::Placed, 2}, .item = {1, 0, 1}, .refused = 0, .taker = 2}, false);
  CHECK(answer.item.quantity == 1);
  CHECK(answer.refused == 0);
}

TEST_CASE("loot: three players looting at once, words late: nothing twice, nothing lost") {
  for (std::uint32_t seed = 1; seed <= 60; ++seed) {
    CAPTURE(seed);
    std::mt19937 random(seed);
    const auto roll = [&](std::uint32_t n) { return static_cast<std::uint32_t>(random() % n); };
    World world(3);
    world.body = seed % 3 == 0;
    world.owner = 1 + seed % 3;
    std::vector<proto::LootKey> things;
    for (std::uint64_t i = 1; i <= 4; ++i)
      things.push_back({world.body ? proto::LootKind::Npc : proto::LootKind::Placed, i});
    for (const auto &what : things)
      for (auto &[id, game] : world.games) {
        auto &copy = game.copies[what];
        for (std::uint32_t i = roll(4); i > 0; --i)
          loot::Add(copy, Stack(1 + roll(3), 1 + roll(6)));
        loot::Add(copy, Stack(10 + id, 1, 1 + roll(50)));
      }
    for (int step = 0; step < 400; ++step) {
      world.now += kTick / 4;
      const proto::PlayerId id = 1 + roll(3);
      auto &game = world.games[id];
      switch (roll(4)) {
      case 0: {
        const auto &what = things[roll(4)];
        const auto copy = game.copies.at(what);
        if (!copy.empty()) {
          // (A V takes within a look of its game: 0.25 s.)
          world.Look(id, what);
          const auto &at = game.copies.at(what);
          if (!at.empty()) {
            const auto &stack = at[roll(static_cast<std::uint32_t>(at.size()))];
            world.Take(id, what, stack.item.record, stack.item.seed, 1 + roll(stack.item.quantity));
          }
          world.Look(id, what);
        }
        break;
      }
      case 1:
        for (const auto &what : things)
          world.Look(id, what);
        break;
      case 2:
        world.Speak(id);
        if (!game.out.empty()) {
          const auto message = std::move(game.out.front());
          game.out.pop_front();
          world.HostHears(id, message);
        }
        break;
      default:
        if (!game.in.empty())
          world.Hears(id);
      }
    }
    world.now += Shelf::kAgainUs;
    world.Rest(8);
    Stacks all, had;
    for (const auto &what : things) {
      const auto *list = world.book.Find(what);
      REQUIRE(list);
      for (const auto &stack : world.first.at(what))
        loot::Add(all, stack);
      for (const auto &stack : *list)
        loot::Add(had, stack);
      for (const auto &[id, game] : world.games)
        CHECK(Alike(game.copies.at(what), *list));
    }
    for (const auto &[id, game] : world.games)
      for (const auto &stack : game.pack)
        loot::Add(had, stack);
    CHECK(Alike(all, had));
  }
}

TEST_CASE("loot: what a game looks at, and whose a thing on the ground is") {
  using loot::LookAt;
  using loot::LookNow;
  CHECK(LookAt(3.f, true) == LookNow::Near);
  CHECK(LookAt(10.f, true) == LookNow::Yes);
  CHECK(LookAt(20.f, true) == LookNow::No);
  CHECK(LookAt(20.f, false) == LookNow::Yes); // asked before V reaches it
  CHECK(LookAt(40.f, false) == LookNow::No);
  CHECK(LookAt(std::numeric_limits<float>::quiet_NaN(), true) == LookNow::No);
  // The gun it held, wherever it flew, before the ammunition beside it.
  CHECK(loot::FellFrom(true, false, 9.f, 0.5f) >= 0.f);
  CHECK(loot::FellFrom(true, false, 9.f, 0.5f) < loot::FellFrom(false, true, 0.f, 0.5f));
  CHECK(loot::FellFrom(false, true, 1.f, 0.5f) < loot::FellFrom(false, true, 3.f, 0.5f));
  CHECK(loot::FellFrom(false, true, 5.f, 0.5f) < 0.f);
  CHECK(loot::FellFrom(false, false, 1.f, 0.5f) < 0.f); // somebody's own gun, a knife
  CHECK(loot::FellFrom(true, false, 1.f, 9.f) < 0.f);
}
