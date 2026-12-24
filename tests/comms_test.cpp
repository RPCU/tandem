// Comms (docs/architecture/comms.md): what the games decide about pings,
// links, tags and waypoints (tandem/comms.hpp), and the same over loopback
// UDP through a host: who hears what, stamped by the host, held to a rate,
// and nothing left behind by a player who vanishes.

#include "slowdown.hpp"
#include "tandem/comms.hpp"
#include "tandem/endpoint.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <functional>
#include <optional>
#include <vector>

using namespace std::chrono_literals;
using namespace tandem;
using proto::MarkKind;
using proto::TargetKind;

namespace {
constexpr std::uint64_t kSecond = 1'000'000;

proto::Mark MarkOf(proto::PlayerId from, std::uint32_t id, MarkKind kind = MarkKind::Spot,
                   proto::TargetRef target = {}, proto::Vec3 at = {}) {
  return {.from = from, .id = id, .kind = kind, .target = target, .position = at};
}

std::size_t Count(const std::vector<comms::Change> &changes, comms::Change::Kind kind) {
  return static_cast<std::size_t>(std::ranges::count_if(
      changes, [&](const comms::Change &change) { return change.kind == kind; }));
}
} // namespace

TEST_CASE("the rate: a burst, then the refill") {
  comms::Limiter limiter(3, 0.5);
  const std::uint64_t t = 10 * kSecond;
  CHECK(limiter.Allow(t));
  CHECK(limiter.Allow(t));
  CHECK(limiter.Allow(t));
  CHECK_FALSE(limiter.Allow(t + 1));
  CHECK_FALSE(limiter.Allow(t + kSecond)); // half a token
  CHECK(limiter.Allow(t + 2 * kSecond));
  CHECK_FALSE(limiter.Allow(t + 2 * kSecond));
  // Never more than the burst, however long it rested.
  CHECK(limiter.Allow(t + 1000 * kSecond));
  CHECK(limiter.Allow(t + 1000 * kSecond));
  CHECK(limiter.Allow(t + 1000 * kSecond));
  CHECK_FALSE(limiter.Allow(t + 1000 * kSecond));
}

TEST_CASE("a mark's life: its kind's own, or what its sender asks within bounds") {
  CHECK(comms::LifeOf(MarkKind::Spot, 0) == 20);
  CHECK(comms::LifeOf(MarkKind::Enemy, 0) == 15);
  CHECK(comms::LifeOf(MarkKind::Danger, 0) == 10);
  CHECK(comms::LifeOf(MarkKind::Loot, 0) == 30);
  CHECK(comms::LifeOf(MarkKind::Spot, 1) == comms::kMinMarkSeconds);
  CHECK(comms::LifeOf(MarkKind::Spot, 200) == comms::kMaxMarkSeconds);
}

TEST_CASE("our pings: press, press again for danger, press later to take it back") {
  comms::Pinger pinger;
  const std::uint64_t t = 50 * kSecond;
  const proto::TargetRef npc{TargetKind::Npc, 42};
  const auto first = pinger.Ping(MarkKind::Enemy, npc, {1, 2, 3}, t);
  REQUIRE(first);
  CHECK(first->id == 1);
  CHECK(first->kind == MarkKind::Enemy);
  CHECK(first->seconds == 15);

  SUBCASE("twice in a row: the same mark, a danger") {
    const auto again = pinger.Ping(MarkKind::Enemy, npc, {1, 2, 4}, t + 500'000);
    REQUIRE(again);
    CHECK(again->id == first->id);
    CHECK(again->kind == MarkKind::Danger);
    // A third press in the window says nothing more.
    CHECK_FALSE(pinger.Ping(MarkKind::Enemy, npc, {1, 2, 4}, t + 900'000));
  }
  SUBCASE("later, on the same thing: withdrawn") {
    const auto gone = pinger.Ping(MarkKind::Enemy, npc, {1, 2, 3}, t + 3 * kSecond);
    REQUIRE(gone);
    CHECK(gone->id == first->id);
    CHECK(gone->kind == MarkKind::None);
    CHECK(pinger.Alive(t + 3 * kSecond).empty());
  }
  SUBCASE("after it expired: a new mark") {
    const auto next = pinger.Ping(MarkKind::Enemy, npc, {1, 2, 3}, t + 16 * kSecond);
    REQUIRE(next);
    CHECK(next->id == 2);
    CHECK(next->kind == MarkKind::Enemy);
  }
  SUBCASE("places: the same within 2 m, another beyond") {
    const auto spot = pinger.Ping(MarkKind::Spot, {}, {100, 0, 0}, t + kSecond);
    REQUIRE(spot);
    const auto near = pinger.Ping(MarkKind::Spot, {}, {101, 0, 0}, t + kSecond + 100'000);
    REQUIRE(near);
    CHECK(near->id == spot->id);
    CHECK(near->kind == MarkKind::Danger);
    const auto far = pinger.Ping(MarkKind::Spot, {}, {110, 0, 0}, t + kSecond + 200'000);
    REQUIRE(far);
    CHECK(far->id != spot->id);
  }
  SUBCASE("mashed: three, then the rate holds; an explicit withdrawal always passes") {
    CHECK(pinger.Ping(MarkKind::Spot, {}, {200, 0, 0}, t));
    CHECK(pinger.Ping(MarkKind::Spot, {}, {300, 0, 0}, t));
    CHECK_FALSE(pinger.Ping(MarkKind::Spot, {}, {400, 0, 0}, t));
    const auto gone = pinger.Withdraw(first->id, t);
    REQUIRE(gone);
    CHECK(gone->kind == MarkKind::None);
    CHECK_FALSE(pinger.Withdraw(first->id, t));
  }
  CHECK_FALSE(pinger.Ping(MarkKind::None, {}, {}, t));
}

TEST_CASE("a receiver's board: shown, replaced, capped, expired, forgotten") {
  comms::Board board;
  const std::uint64_t t = 100 * kSecond;
  auto changes = board.Add(MarkOf(2, 1), t);
  REQUIRE(changes.size() == 1);
  CHECK(changes[0].kind == comms::Change::Kind::Show);
  CHECK(changes[0].mark.seconds == 20);

  SUBCASE("the same mark again: replaced (hide, then show)") {
    changes = board.Add(MarkOf(2, 1, MarkKind::Danger), t + kSecond);
    REQUIRE(changes.size() == 2);
    CHECK(changes[0].kind == comms::Change::Kind::Hide);
    CHECK(changes[1].kind == comms::Change::Kind::Show);
    CHECK(changes[1].mark.kind == MarkKind::Danger);
    CHECK(board.Size() == 1);
  }
  SUBCASE("withdrawn: hidden, nothing shown") {
    changes = board.Add(MarkOf(2, 1, MarkKind::None), t + kSecond);
    REQUIRE(changes.size() == 1);
    CHECK(changes[0].kind == comms::Change::Kind::Hide);
    CHECK(board.Size() == 0);
    // A withdrawal of what is not shown changes nothing.
    CHECK(board.Add(MarkOf(2, 9, MarkKind::None), t).empty());
  }
  SUBCASE("one sender's new mark of the same target replaces its old one") {
    const proto::TargetRef npc{TargetKind::Npc, 5};
    board.Add(MarkOf(2, 2, MarkKind::Enemy, npc), t);
    changes = board.Add(MarkOf(2, 3, MarkKind::Enemy, npc), t + kSecond);
    CHECK(Count(changes, comms::Change::Kind::Hide) == 1);
    // Another sender's of the same target is its own.
    changes = board.Add(MarkOf(3, 1, MarkKind::Enemy, npc), t + kSecond);
    CHECK(Count(changes, comms::Change::Kind::Hide) == 0);
  }
  SUBCASE("three per sender: a fourth hides its oldest, never another's") {
    board.Add(MarkOf(3, 1, MarkKind::Spot, {}, {500, 0, 0}), t);
    board.Add(MarkOf(2, 2, MarkKind::Spot, {}, {10, 0, 0}), t + 1);
    board.Add(MarkOf(2, 3, MarkKind::Spot, {}, {20, 0, 0}), t + 2);
    changes = board.Add(MarkOf(2, 4, MarkKind::Spot, {}, {30, 0, 0}), t + 3);
    REQUIRE(changes.size() == 2);
    CHECK(changes[0].kind == comms::Change::Kind::Hide);
    CHECK(changes[0].mark.from == 2);
    CHECK(changes[0].mark.id == 1);
    CHECK(board.Size() == 4);
  }
  SUBCASE("expiry") {
    CHECK(board.Expire(t + 19 * kSecond).empty());
    changes = board.Expire(t + 20 * kSecond);
    REQUIRE(changes.size() == 1);
    CHECK(changes[0].kind == comms::Change::Kind::Hide);
  }
  SUBCASE("its sender vanishes: its marks go, the others' stay") {
    board.Add(MarkOf(3, 1, MarkKind::Spot, {}, {500, 0, 0}), t);
    changes = board.Forget(2, t);
    REQUIRE(changes.size() == 1);
    CHECK(changes[0].mark.from == 2);
    CHECK(board.Size() == 1);
    CHECK(board.Clear().size() == 1);
    CHECK(board.Size() == 0);
  }
}

TEST_CASE("a ping of what another player's mark shows answers it") {
  using Kind = comms::Change::Kind;
  comms::Board board;
  const std::uint64_t t = 100 * kSecond;
  const proto::TargetRef npc{TargetKind::Npc, 5};
  board.Add(MarkOf(2, 1, MarkKind::Enemy, npc), t); // 15 s
  auto changes = board.Add(MarkOf(3, 7, MarkKind::Enemy, npc), t + 5 * kSecond);
  REQUIRE(changes.size() == 1);
  CHECK(changes[0].kind == Kind::Answer);
  CHECK(changes[0].mark.from == 2);
  CHECK(changes[0].mark.id == 1);
  CHECK(changes[0].by == 3);
  CHECK(board.Size() == 1); // no second mark

  SUBCASE("pressed twice: the answer goes, a danger of its own shows") {
    changes = board.Add(MarkOf(3, 7, MarkKind::Danger, npc), t + 6 * kSecond);
    REQUIRE(changes.size() == 2);
    CHECK(changes[0].kind == Kind::Answer);
    CHECK(changes[0].by == proto::kNoPlayer);
    CHECK(changes[1].kind == Kind::Show);
    CHECK(changes[1].mark.from == 3);
    CHECK(changes[1].mark.kind == MarkKind::Danger);
    CHECK(board.Size() == 2);
  }
  SUBCASE("taken back: nobody answers any more") {
    changes = board.Add(MarkOf(3, 7, MarkKind::None), t + 8 * kSecond);
    REQUIRE(changes.size() == 1);
    CHECK(changes[0].kind == Kind::Answer);
    CHECK(changes[0].by == proto::kNoPlayer);
  }
  SUBCASE("two answer: the last one is named, then the other when it leaves") {
    changes = board.Add(MarkOf(4, 1, MarkKind::Enemy, npc), t + 6 * kSecond);
    REQUIRE(changes.size() == 1);
    CHECK(changes[0].by == 4);
    changes = board.Forget(4, t + 7 * kSecond);
    REQUIRE(changes.size() == 1);
    CHECK(changes[0].kind == Kind::Answer);
    CHECK(changes[0].by == 3);
  }
  SUBCASE("the first mark over: the answer shows for what is left of it, quietly") {
    changes = board.Expire(t + 15 * kSecond);
    REQUIRE(changes.size() == 2);
    CHECK(changes[0].kind == Kind::Hide);
    CHECK(changes[0].mark.from == 2);
    CHECK(changes[1].kind == Kind::Show);
    CHECK(changes[1].mark.from == 3);
    CHECK(changes[1].mark.seconds == 5);
    CHECK(changes[1].quiet);
    // Its sender's next press on it takes it back, as its own game thinks.
    CHECK(Count(board.Add(MarkOf(3, 7, MarkKind::None), t + 16 * kSecond), Kind::Hide) == 1);
    CHECK(board.Size() == 0);
  }
  SUBCASE("the first mark over with nothing left of the answer: nothing shows") {
    CHECK(Count(board.Expire(t + 18 * kSecond), Kind::Show) == 0);
    CHECK(board.Size() == 0);
  }
  SUBCASE("the first mark becomes a danger: its answer stays on it") {
    changes = board.Add(MarkOf(2, 1, MarkKind::Danger, npc), t + 6 * kSecond);
    REQUIRE(changes.size() == 3);
    CHECK(changes[0].kind == Kind::Hide);
    CHECK(changes[1].kind == Kind::Show);
    CHECK(changes[2].kind == Kind::Answer);
    CHECK(changes[2].by == 3);
    CHECK(board.Size() == 1);
  }
  SUBCASE("another thing, another place: marks of their own") {
    changes = board.Add(MarkOf(3, 8, MarkKind::Enemy, {TargetKind::Npc, 6}), t + 6 * kSecond);
    REQUIRE(changes.size() == 1);
    CHECK(changes[0].kind == Kind::Show);
    changes = board.Add(MarkOf(3, 9, MarkKind::Spot, {}, {0, 0, 0}), t + 6 * kSecond);
    REQUIRE(changes.size() == 1);
    CHECK(changes[0].kind == Kind::Show);
  }
  SUBCASE("a team target is answered by a ping, and answers nothing") {
    const proto::TargetRef turret{TargetKind::Entity, 0x7E44E7ull};
    CHECK(board.Add(MarkOf(2, 3, MarkKind::Target, turret), t)[0].kind == Kind::Show);
    CHECK(board.Add(MarkOf(3, 8, MarkKind::Target, turret), t)[0].kind == Kind::Show);
    CHECK(board.Add(MarkOf(4, 2, MarkKind::Device, turret), t)[0].kind == Kind::Answer);
  }
}

TEST_CASE("two pings of one thing that cross: one mark and one answer, the same in every game") {
  using Kind = comms::Change::Kind;
  const std::uint64_t t = 100 * kSecond;
  const proto::TargetRef npc{TargetKind::Npc, 5};
  const auto one = MarkOf(1, 4, MarkKind::Enemy, npc), two = MarkOf(2, 9, MarkKind::Enemy, npc);
  // Player 1's game, player 2's, and a third's, in either order.
  for (const bool oneFirst : {true, false}) {
    comms::Board board;
    board.Add(oneFirst ? one : two, t);
    const auto changes = board.Add(oneFirst ? two : one, t + 150'000);
    CHECK(changes.back().kind == Kind::Answer);
    CHECK(changes.back().mark.from == 1);
    CHECK(changes.back().by == 2);
    CHECK(board.Size() == 1);
    // Player 2 takes theirs back: player 1's stays, alone.
    const auto back = board.Add(MarkOf(2, 9, MarkKind::None), t + 5 * kSecond);
    REQUIRE(back.size() == 1);
    CHECK(back[0].kind == Kind::Answer);
    CHECK(back[0].by == proto::kNoPlayer);
    CHECK(board.Size() == 1);
  }
  // A real answer, a look later: the lower player answers the higher one.
  comms::Board board;
  board.Add(two, t);
  const auto changes = board.Add(one, t + kSecond);
  REQUIRE(changes.size() == 1);
  CHECK(changes[0].kind == Kind::Answer);
  CHECK(changes[0].mark.from == 2);
  CHECK(changes[0].by == 1);
}

TEST_CASE(
    "two games, one without answers: the same marks cross, each press still ends as pressed") {
  // The game without them shows what it hears as before: a mark per ping.
  // What the pinger says does not depend on the board, so a danger, a
  // withdrawal and an expiry reach it unchanged.
  const std::uint64_t t = 100 * kSecond;
  const proto::TargetRef npc{TargetKind::Npc, 5};
  comms::Pinger theirs, ours;
  comms::Board board; // the game with answers
  std::vector<proto::Mark> wire;
  const auto say = [&](comms::Pinger &pinger, proto::PlayerId from, std::uint64_t at) {
    auto mark = pinger.Ping(MarkKind::Enemy, npc, {}, at);
    REQUIRE(mark);
    mark->from = from;
    wire.push_back(*mark);
    return board.Add(*mark, at);
  };
  say(theirs, 2, t);
  CHECK(say(ours, 1, t + 2 * kSecond)[0].kind == comms::Change::Kind::Answer);
  say(ours, 1, t + 3 * kSecond); // within 1.5 s: a danger, on both games
  CHECK(wire.back().kind == MarkKind::Danger);
  CHECK(board.Size() == 2);
  say(ours, 1, t + 6 * kSecond); // later: taken back, on both games
  CHECK(wire.back().kind == MarkKind::None);
  CHECK(wire.back().id == wire[1].id);
  CHECK(board.Size() == 1);
}

TEST_CASE("the team target: one per player, cleared by choosing it again, apart from pings") {
  const std::uint64_t t = 300 * kSecond;
  const proto::TargetRef turret{TargetKind::Entity, 0x7E44E7ull}, npc{TargetKind::Npc, 12};
  comms::Pinger pinger;
  const auto first = pinger.Target(turret, {1, 0, 0}, t);
  REQUIRE(first);
  CHECK(first->kind == MarkKind::Target);
  CHECK(first->seconds == 60);
  // Another target: a new mark (the receivers drop the old on it).
  const auto second = pinger.Target(npc, {5, 0, 0}, t + kSecond);
  REQUIRE(second);
  CHECK(second->id != first->id);
  CHECK(second->target == npc);
  // A ping of the same NPC is a ping: it does not touch the target.
  const auto ping = pinger.Ping(MarkKind::Enemy, npc, {5, 0, 0}, t + 3 * kSecond);
  REQUIRE(ping);
  CHECK(ping->kind == MarkKind::Enemy);
  CHECK(ping->id != second->id);
  // Chosen again on the same target: cleared.
  const auto cleared = pinger.Target(npc, {5, 0, 0}, t + 4 * kSecond);
  REQUIRE(cleared);
  CHECK(cleared->id == second->id);
  CHECK(cleared->kind == MarkKind::None);
  CHECK_FALSE(pinger.ClearTarget(t + 4 * kSecond));
  // It died: taken back; then after 60 s there is nothing to take back.
  const auto third = pinger.Target(turret, {1, 0, 0}, t + 30 * kSecond);
  REQUIRE(third);
  const auto dead = pinger.ClearTarget(t + 31 * kSecond);
  REQUIRE(dead);
  CHECK(dead->id == third->id);
  CHECK(dead->kind == MarkKind::None);
  // Three pings of ours never push our target out.
  const auto fourth = pinger.Target(turret, {1, 0, 0}, t + 200 * kSecond);
  REQUIRE(fourth);
  for (int i = 0; i < 4; ++i)
    pinger.Ping(MarkKind::Spot, {}, {100.f * static_cast<float>(i + 1), 0, 0},
                t + 210 * kSecond + static_cast<std::uint64_t>(i) * 3 * kSecond);
  CHECK(std::ranges::count_if(pinger.Alive(t + 225 * kSecond), [](const proto::Mark &m) {
          return m.kind == MarkKind::Target;
        }) == 1);

  comms::Board board;
  board.Add(MarkOf(2, 1, MarkKind::Target, turret), t);
  board.Add(MarkOf(2, 2, MarkKind::Enemy, turret), t); // a ping of it: both shown
  CHECK(board.Size() == 2);
  // Its next target replaces its last; another player's stays.
  board.Add(MarkOf(3, 1, MarkKind::Target, turret), t);
  auto changes = board.Add(MarkOf(2, 3, MarkKind::Target, npc), t + kSecond);
  REQUIRE(changes.size() == 2);
  CHECK(changes[0].kind == comms::Change::Kind::Hide);
  CHECK(changes[0].mark.id == 1);
  CHECK(changes[1].mark.seconds == 60);
  CHECK(board.Size() == 3);
  // Three pings of player 2 more: its target stays (not in the cap).
  for (std::uint32_t i = 0; i < 3; ++i)
    board.Add(MarkOf(2, 10 + i, MarkKind::Spot, {}, {50.f * static_cast<float>(i + 1), 0, 0}),
              t + 2 * kSecond);
  CHECK(Count(board.Forget(2, t + 3 * kSecond), comms::Change::Kind::Hide) ==
        4); // 3 pings + its target
  // Cleared (withdrawn) and expired (60 s).
  CHECK(Count(board.Add(MarkOf(3, 1, MarkKind::None), t), comms::Change::Kind::Hide) == 1);
  board.Add(MarkOf(3, 2, MarkKind::Target, npc), t);
  CHECK(board.Expire(t + 59 * kSecond).empty());
  CHECK(board.Expire(t + 60 * kSecond).size() == 1);
}

TEST_CASE("links: a consent goes with the player who left (ids are reused)") {
  using proto::LinkMode;
  // link = ask: we asked player 2, who left; the next player 2 is not asked.
  const auto asked = comms::WithConsent({.player = 1, .mode = LinkMode::Listed}, 2, true);
  const auto ask = comms::Forgotten(asked, 2);
  CHECK_FALSE(comms::Consents(&ask, 2));
  // link = auto: we left player 3 out; the next player 3 is let in.
  const auto without3 = comms::WithConsent({.player = 1, .mode = LinkMode::Everyone}, 3, false);
  const auto everyone = comms::Forgotten(without3, 3);
  CHECK(comms::Consents(&everyone, 3));
  CHECK(everyone.players.empty());
  // Nobody else's consent changes.
  const auto both = comms::WithConsent(asked, 4, true);
  const auto kept = comms::Forgotten(both, 2);
  CHECK(comms::Consents(&kept, 4));
  CHECK(comms::Forgotten(kept, 2) == kept);
}

TEST_CASE("links: consent both ways, auto and ask, broken by either side") {
  using proto::LinkMode;
  const proto::Link everyone{.player = 1, .mode = LinkMode::Everyone};
  CHECK(comms::Consents(&everyone, 2));
  CHECK_FALSE(comms::Consents(nullptr, 2));
  const auto without2 = comms::WithConsent(everyone, 2, false);
  CHECK_FALSE(comms::Consents(&without2, 2));
  CHECK(comms::Consents(&without2, 3));
  const auto back = comms::WithConsent(without2, 2, true);
  CHECK(comms::Consents(&back, 2));
  const proto::Link ask{.player = 1, .mode = LinkMode::Listed};
  CHECK_FALSE(comms::Consents(&ask, 2));
  const auto asked = comms::WithConsent(ask, 2, true);
  CHECK(comms::Consents(&asked, 2));
  // link = off never lets anyone in.
  const proto::Link off{.player = 1, .mode = LinkMode::Off};
  const auto refused = comms::WithConsent(off, 2, true);
  CHECK_FALSE(comms::Consents(&refused, 2));

  std::map<proto::PlayerId, proto::Link> all{{1, everyone},
                                             {2, {.player = 2, .mode = LinkMode::Listed}}};
  CHECK_FALSE(comms::Linked(all, 1, 2));
  all[2] = comms::WithConsent(all[2], 1, true);
  CHECK(comms::Linked(all, 1, 2));
  CHECK(comms::Linked(all, 2, 1));
  CHECK_FALSE(comms::Linked(all, 1, 1));
  CHECK_FALSE(comms::Linked(all, 1, 3)); // 3 said nothing

  comms::Links links;
  links.SetYou(1);
  links.SetOwn({.player = 1, .mode = LinkMode::Listed});
  auto changes = links.Join(2);
  CHECK(changes.empty()); // None to None
  CHECK(links.StateOf(2) == comms::LinkState::None);
  // They ask.
  changes = links.Note({.player = 2, .mode = LinkMode::Listed, .players = {1}});
  REQUIRE(changes.size() == 1);
  CHECK(changes[0].after == comms::LinkState::Offered);
  // We accept.
  changes = links.SetOwn(comms::WithConsent(links.Own(), 2, true));
  REQUIRE(changes.size() == 1);
  CHECK(changes[0].before == comms::LinkState::Offered);
  CHECK(changes[0].after == comms::LinkState::Linked);
  CHECK(links.LinkedWith(2));
  // They break it.
  changes = links.Note({.player = 2, .mode = LinkMode::Listed});
  REQUIRE(changes.size() == 1);
  CHECK(changes[0].after == comms::LinkState::Asking);
  // They vanish: nothing left with them.
  changes = links.Forget(2);
  REQUIRE(changes.size() == 1);
  CHECK(changes[0].after == comms::LinkState::None);
  CHECK_FALSE(links.LinkedWith(2));
  // A Note from someone not joined yet counts once they are.
  links.Note({.player = 3, .mode = LinkMode::Everyone});
  changes = links.Join(3);
  REQUIRE(changes.size() == 1);
  CHECK(changes[0].after == comms::LinkState::Offered);
}

TEST_CASE("the tag ledger: one outline per target, held by several, released by the last") {
  using proto::TagReason;
  comms::TagLedger ledger;
  const std::uint64_t t = 10 * kSecond;
  const proto::TargetRef npc{TargetKind::Npc, 7}, door{TargetKind::Entity, 0xD00Dull};
  auto changes =
      ledger.Apply({.from = 2, .reason = TagReason::Scan, .on = true, .targets = {npc, door}}, t);
  REQUIRE(changes.size() == 2);
  CHECK(changes[0].on);
  // Again (a repeat): nothing to draw.
  CHECK(ledger.Apply({.from = 2, .reason = TagReason::Scan, .on = true, .targets = {npc}}, t)
            .empty());
  // Another holder, then the first lets go: still on.
  ledger.Apply({.from = 3, .reason = TagReason::Scan, .on = true, .targets = {npc}}, t);
  CHECK(ledger.Apply({.from = 2, .reason = TagReason::Scan, .on = false, .targets = {npc}}, t)
            .empty());
  changes = ledger.Apply({.from = 3, .reason = TagReason::Scan, .on = false, .targets = {npc}}, t);
  REQUIRE(changes.size() == 1);
  CHECK_FALSE(changes[0].on);
  CHECK(changes[0].target == npc);
  // Off for what was never on: nothing.
  CHECK(ledger.Apply({.from = 4, .reason = TagReason::Scan, .on = false, .targets = {npc}}, t)
            .empty());
  // A player is not outlined.
  CHECK(ledger
            .Apply({.from = 2,
                    .reason = TagReason::Scan,
                    .on = true,
                    .targets = {{TargetKind::Player, 1}}},
                   t)
            .empty());

  SUBCASE("a reveal lasts its seconds, refreshed by a longer one") {
    changes = ledger.Apply(
        {.from = 2, .reason = TagReason::Reveal, .on = true, .seconds = 10, .targets = {npc}}, t);
    REQUIRE(changes.size() == 1);
    CHECK(changes[0].seconds == doctest::Approx(10.f));
    ledger.Apply(
        {.from = 2, .reason = TagReason::Reveal, .on = true, .seconds = 10, .targets = {npc}},
        t + 5 * kSecond);
    CHECK(ledger.Expire(t + 11 * kSecond).empty());
    changes = ledger.Expire(t + 15 * kSecond);
    REQUIRE(changes.size() == 1);
    CHECK(changes[0].reason == TagReason::Reveal);
    // Capped: never more than a minute however long it asks.
    ledger.Apply({.from = 2, .reason = TagReason::Reveal, .on = true, .targets = {npc}}, t);
    CHECK(ledger.Expire(t + 61 * kSecond).size() == 1);
  }
  SUBCASE("its sender vanishes or unlinks: what only it held goes") {
    ledger.Apply({.from = 3, .reason = TagReason::Scan, .on = true, .targets = {door}}, t);
    CHECK(ledger.Forget(2).empty()); // 3 still holds the door
    changes = ledger.Forget(3);
    REQUIRE(changes.size() == 1);
    CHECK(changes[0].target == door);
    CHECK(ledger.Size() == 0);
  }
  SUBCASE("a flood is capped") {
    proto::Tag many{.from = 2, .reason = TagReason::Scan, .on = true};
    for (std::uint64_t i = 0; i < 100; ++i)
      many.targets.push_back({TargetKind::Npc, 1000 + i});
    ledger.Apply(many, t);
    CHECK(ledger.Size() == comms::TagLedger::kMaxHeld);
    CHECK(ledger.Clear().size() == comms::TagLedger::kMaxHeld);
  }
}

TEST_CASE("a waypoint is sent again when it changes kind or moves past a metre") {
  using proto::WaypointKind;
  const proto::Waypoint pin{.kind = WaypointKind::Pin, .position = {0, 0, 0}};
  CHECK_FALSE(comms::Moved(pin, {.kind = WaypointKind::Pin, .position = {0.5f, 0, 0}}));
  CHECK(comms::Moved(pin, {.kind = WaypointKind::Pin, .position = {2, 0, 0}}));
  CHECK(comms::Moved(pin, {.kind = WaypointKind::Point, .position = {0, 0, 0}}));
  CHECK(comms::Moved(pin, {}));
  CHECK_FALSE(comms::Moved({}, {.position = {50, 0, 0}}));
  // The tracked objective is one more kind: the pin placed on it is news.
  const proto::Waypoint objective{.kind = WaypointKind::Objective, .position = {0, 0, 0}};
  CHECK(comms::Moved(objective, pin));
  CHECK_FALSE(comms::Moved(objective, {.kind = WaypointKind::Objective, .position = {0, 0.9f, 0}}));
  CHECK(comms::Moved(objective, {.kind = WaypointKind::Objective, .position = {0, 0, 1.5f}}));
}

namespace {
struct Heard {
  std::vector<proto::Mark> marks;
  std::vector<proto::Tag> tags;
  std::map<proto::PlayerId, proto::Link> links;
  std::map<proto::PlayerId, proto::Waypoint> waypoints;
  std::vector<proto::PlayerId> left;
  std::vector<proto::LinkDecline> declines;
};

void Run(const std::vector<Endpoint *> &endpoints, std::vector<Heard> &heard,
         const std::function<bool()> &done) {
  heard.resize(endpoints.size());
  const auto cap = std::chrono::steady_clock::now() + test::Patience(5s);
  std::optional<std::chrono::steady_clock::time_point> settled;
  while (!settled || std::chrono::steady_clock::now() < *settled) {
    if (!settled && (done() || std::chrono::steady_clock::now() >= cap))
      settled = std::chrono::steady_clock::now() + 150ms;
    for (std::size_t i = 0; i < endpoints.size(); ++i)
      for (const auto &event : endpoints[i]->Update(1ms)) {
        if (const auto *mark = std::get_if<events::MarkFrom>(&event))
          heard[i].marks.push_back(mark->mark);
        else if (const auto *tag = std::get_if<events::TagFrom>(&event))
          heard[i].tags.push_back(tag->tag);
        else if (const auto *link = std::get_if<events::RemoteLink>(&event))
          heard[i].links[link->link.player] = link->link;
        else if (const auto *waypoint = std::get_if<events::RemoteWaypoint>(&event))
          heard[i].waypoints[waypoint->waypoint.player] = waypoint->waypoint;
        else if (const auto *left = std::get_if<events::PlayerLeft>(&event))
          heard[i].left.push_back(left->player);
        else if (const auto *decline = std::get_if<events::LinkDeclined>(&event))
          heard[i].declines.push_back(decline->decline);
      }
  }
}
} // namespace

TEST_CASE("comms in a session: pings to everyone, tags to the linked only, state for late "
          "joiners, nothing left of a player who vanishes") {
  std::string error;
  const Timing quick{.timeout = 1000ms, .takeover = 400ms};
  auto host = Endpoint::Host({"host"}, 0, error, quick);
  REQUIRE_MESSAGE(host, error);
  const auto port = host->LocalPort();
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, quick);
  REQUIRE_MESSAGE(a, error);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error, quick);
  REQUIRE_MESSAGE(b, error);
  std::vector<Heard> heard;
  std::vector<Endpoint *> all{host.get(), a.get(), b.get()};
  Run(all, heard, [&] { return a->IsJoined() && b->IsJoined() && host->Players().size() == 3; });
  REQUIRE(a->You() == 2);
  REQUIRE(b->You() == 3);

  // The host and a link (auto); b asks nobody.
  host->SetLocalLink({.mode = proto::LinkMode::Everyone});
  a->SetLocalLink({.player = 99, .mode = proto::LinkMode::Everyone});
  b->SetLocalLink({.mode = proto::LinkMode::Listed});
  Run(all, heard, [&] {
    return heard[0].links.contains(2) && heard[0].links.contains(3) && heard[1].links.contains(1) &&
           heard[1].links.contains(3) && heard[2].links.contains(1) && heard[2].links.contains(2);
  });
  CHECK(heard[0].links[2].player == 2); // stamped by the host
  CHECK(comms::Linked(host->CommsLinks(), 1, 2));
  CHECK_FALSE(comms::Linked(host->CommsLinks(), 1, 3));

  SUBCASE("a ping reaches every other player, stamped; the host holds a guest to a rate") {
    a->SendMark({.from = 7, .id = 1, .kind = MarkKind::Enemy, .target = {TargetKind::Npc, 70}});
    Run(all, heard, [&] { return !heard[0].marks.empty() && !heard[2].marks.empty(); });
    REQUIRE(heard[0].marks.size() == 1);
    REQUIRE(heard[2].marks.size() == 1);
    CHECK(heard[1].marks.empty()); // never back to its sender
    CHECK(heard[0].marks[0].from == 2);
    CHECK(heard[2].marks[0].from == 2);
    CHECK(heard[2].marks[0].target.id == 70);
    heard[0].marks.clear();
    // A flood (a game that does not hold to its own rate): the host lets
    // its burst through, no more.
    for (std::uint32_t i = 0; i < 20; ++i)
      a->SendMark({.id = 10 + i, .kind = MarkKind::Spot});
    Run(all, heard, [&] { return false; });
    CHECK(heard[0].marks.size() <= static_cast<std::size_t>(comms::kHostMarkBurst) + 1);
    CHECK(heard[0].marks.size() >= 3);
    CHECK(host->CommsDropped() > 0);
  }
  SUBCASE("a team target reaches every other player; its marker vanishing ends it") {
    b->SendMark({.id = 4, .kind = MarkKind::Target, .target = {TargetKind::Entity, 0x7E44E7}});
    Run(all, heard, [&] { return !heard[0].marks.empty() && !heard[1].marks.empty(); });
    REQUIRE(heard[1].marks.size() == 1);
    CHECK(heard[1].marks[0].kind == MarkKind::Target);
    CHECK(heard[1].marks[0].from == 3);
    // Each game's board drops it on the marker's PlayerLeft.
    comms::Board board;
    board.Add(heard[1].marks[0], 1);
    all.pop_back();
    b.reset();
    std::vector<Heard> after;
    Run(all, after, [&] { return !after[1].left.empty(); });
    REQUIRE(after[1].left.size() == 1);
    CHECK(Count(board.Forget(after[1].left[0], 2), comms::Change::Kind::Hide) == 1);
  }
  SUBCASE("a tag reaches the linked players only, in both directions") {
    const proto::Tag tag{
        .reason = proto::TagReason::Scan, .on = true, .targets = {{TargetKind::Entity, 0xABCDEF}}};
    a->SendTag(tag);
    host->SendTag(tag);
    b->SendTag(tag); // linked with nobody
    Run(all, heard, [&] { return !heard[0].tags.empty() && !heard[1].tags.empty(); });
    REQUIRE(heard[0].tags.size() == 1);
    CHECK(heard[0].tags[0].from == 2);
    REQUIRE(heard[1].tags.size() == 1);
    CHECK(heard[1].tags[0].from == 1);
    CHECK(heard[2].tags.empty());
    // b links with a (a consents to everyone): a hears b's tags now.
    b->SetLocalLink({.mode = proto::LinkMode::Listed, .players = {2}});
    Run(all, heard, [&] { return !heard[1].links[3].players.empty(); });
    b->SendTag(tag);
    Run(all, heard, [&] { return heard[1].tags.size() == 2; });
    REQUIRE(heard[1].tags.size() == 2);
    CHECK(heard[1].tags[1].from == 3);
    CHECK(heard[0].tags.size() == 1); // the host and b are not linked
  }
  SUBCASE("waypoints: relayed, deduplicated, handed to a late joiner, gone with their player") {
    a->SetLocalWaypoint({.kind = proto::WaypointKind::Pin, .position = {1, 2, 3}});
    host->SetLocalWaypoint({.kind = proto::WaypointKind::Point, .position = {4, 5, 6}});
    Run(all, heard,
        [&] { return heard[2].waypoints.contains(2) && heard[2].waypoints.contains(1); });
    CHECK(heard[2].waypoints[2].position == proto::Vec3{1, 2, 3});
    CHECK(heard[0].waypoints[2].kind == proto::WaypointKind::Pin);
    CHECK(heard[1].waypoints[1].kind == proto::WaypointKind::Point);

    auto c = Endpoint::Join({"c"}, "127.0.0.1", port, error, quick);
    REQUIRE_MESSAGE(c, error);
    all.push_back(c.get());
    Run(all, heard, [&] {
      return c->IsJoined() && heard[3].waypoints.contains(1) && heard[3].waypoints.contains(2) &&
             heard[3].links.contains(1) && heard[3].links.contains(2);
    });
    CHECK(heard[3].waypoints[2].position == proto::Vec3{1, 2, 3});
    CHECK(heard[3].links[2].mode == proto::LinkMode::Everyone);
    // Marks are of the moment: none for the late joiner.
    CHECK(heard[3].marks.empty());

    // a vanishes (no goodbye): everyone drops its waypoint and link.
    all.erase(all.begin() + 1);
    std::vector<Heard> after;
    a.reset();
    Run(all, after,
        [&] { return !after[0].left.empty() && !after[1].left.empty() && !after[2].left.empty(); });
    CHECK_FALSE(host->Waypoints().contains(2));
    CHECK_FALSE(host->CommsLinks().contains(2));
    CHECK_FALSE(b->Waypoints().contains(2));
    CHECK_FALSE(c->CommsLinks().contains(2));
    CHECK(c->Waypoints().contains(1));
  }
  SUBCASE("a link request not taken: its asker alone hears why, in the decliner's name") {
    // b declines a's request (another took the call), in nobody else's name.
    b->SendLinkDecline({.from = 1, .to = 2, .reason = proto::kLinkDeclineOther});
    // The host declines b's; nobody declines their own.
    host->SendLinkDecline({.to = 3, .reason = proto::kLinkDeclineOther});
    a->SendLinkDecline({.to = 2, .reason = proto::kLinkDeclineOther});
    Run(all, heard, [&] { return !heard[1].declines.empty() && !heard[2].declines.empty(); });
    REQUIRE(heard[1].declines.size() == 1);
    CHECK(heard[1].declines[0].from == 3);
    CHECK(heard[1].declines[0].reason == proto::kLinkDeclineOther);
    REQUIRE(heard[2].declines.size() == 1);
    CHECK(heard[2].declines[0].from == 1);
    CHECK(heard[0].declines.empty());
  }
}
