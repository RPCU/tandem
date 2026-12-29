// Trade between two players (core/include/tandem/trade.hpp): the host's
// table and each game's seat, driven directly with messages lost, repeated
// and players gone at every step; then over real sessions (loopback UDP).
// What must hold: nothing changes hands before the commit, a commit is
// applied once by each side or by neither, and both games end on the host's
// view.

#include "ports.hpp"
#include "referee_expect.hpp"
#include "slowdown.hpp"
#include "tandem/endpoint.hpp"
#include "tandem/trade.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <functional>
#include <map>
#include <set>
#include <vector>

using namespace std::chrono_literals;
using namespace tandem;
using proto::TradeReason;
using proto::TradeVerb;
using trade::Seat;
using Kind = trade::Seat::Event::Kind;

namespace {
proto::TradeItem Item(std::uint64_t record, std::uint32_t quantity = 1, std::uint32_t seed = 0) {
  return {.item = {.record = record, .seed = seed, .quantity = quantity}};
}

// A host's table and the players' seats, wired as the endpoints wire them:
// what a seat sends goes to the table, what the table says goes to the
// seat, a commit is acknowledged and applied once per game (the ledger).
struct Room {
  trade::Table table;
  std::map<proto::PlayerId, Seat> seats;
  std::set<proto::PlayerId> present;
  // In the session, but their link silent (the endpoint's `present` leaves
  // them out: trade::kLiveUs).
  std::set<proto::PlayerId> silent;
  std::uint64_t now{1'000'000};
  std::map<proto::PlayerId, std::vector<Seat::Event>> events;
  std::map<proto::PlayerId, std::set<proto::TradeId>> ledger;
  std::map<proto::PlayerId, int> applied; // commits applied by each game
  // Faults: lose a delivery (to the host: `to` 0), deliver everything twice.
  std::function<bool(proto::PlayerId from, proto::PlayerId to, const proto::Message &)> lose;
  bool twice{};

  explicit Room(std::initializer_list<proto::PlayerId> players) {
    for (const auto player : players) {
      seats[player].SetYou(player);
      present.insert(player);
    }
  }
  Seat &S(proto::PlayerId player) { return seats[player]; }

  void ToHost(proto::PlayerId from, const std::vector<proto::Message> &messages) {
    for (const auto &message : messages)
      for (int n = 0; n < (twice ? 2 : 1); ++n) {
        if (lose && lose(from, 0, message))
          continue;
        if (!present.contains(from))
          continue;
        if (const auto *t = std::get_if<proto::Trade>(&message)) {
          auto live = present;
          for (const auto player : silent)
            live.erase(player);
          ToPlayers(table.On(from, *t, now, live));
        } else if (const auto *o = std::get_if<proto::TradeOffer>(&message))
          ToPlayers(table.On(from, *o, now));
      }
  }
  void ToPlayers(const std::vector<trade::Out> &outs) {
    for (const auto &out : outs)
      for (int n = 0; n < (twice ? 2 : 1); ++n) {
        if (lose && lose(0, out.to, out.message))
          continue;
        if (!present.contains(out.to))
          continue;
        if (const auto *commit = std::get_if<proto::TradeCommit>(&out.message)) {
          if (commit->hold) {
            auto heard = S(out.to).Hold(*commit);
            for (const auto &event : heard.events)
              events[out.to].push_back(event);
            ToHost(out.to, heard.send);
            continue;
          }
          // As the endpoint does: acknowledged every time, applied once.
          const bool fresh = ledger[out.to].insert(commit->id).second;
          if (fresh) {
            Hear(out.to, out.message);
            ++applied[out.to];
          }
          ToHost(out.to, {proto::Trade{.id = commit->id, .verb = TradeVerb::Applied}});
        } else {
          Hear(out.to, out.message);
        }
      }
  }
  void Hear(proto::PlayerId player, const proto::Message &message) {
    auto heard = S(player).On(message, now);
    for (const auto &event : heard.events)
      events[player].push_back(event);
    ToHost(player, heard.send);
  }
  void Pass(std::uint64_t us) {
    now += us;
    ToPlayers(table.Tick(now));
    for (auto &[player, seat] : seats) {
      auto heard = seat.Tick(now);
      for (const auto &event : heard.events)
        events[player].push_back(event);
      ToHost(player, heard.send);
    }
  }
  void Gone(proto::PlayerId player) {
    present.erase(player);
    ToPlayers(table.Drop(player, TradeReason::Gone));
  }

  // Moves, as a game makes them.
  void Ask(proto::PlayerId from, proto::PlayerId to) { ToHost(from, S(from).Ask(to, now)); }
  void Answer(proto::PlayerId who, bool accept) { ToHost(who, S(who).Answer(accept, now)); }
  void Offer(proto::PlayerId who, std::vector<proto::TradeItem> items, std::uint32_t money = 0,
             std::uint32_t asks = 0) {
    ToHost(who, S(who).Offer(std::move(items), money, asks));
  }
  void Confirm(proto::PlayerId who) { ToHost(who, S(who).Confirm()); }
  void Withdraw(proto::PlayerId who) { ToHost(who, S(who).Withdraw()); }
  void Close(proto::PlayerId who, TradeReason reason = TradeReason::Cancelled) {
    ToHost(who, S(who).Close(reason));
  }
  // 1 asks 2, 2 accepts.
  void Open() {
    Ask(1, 2);
    Answer(2, true);
  }

  bool Saw(proto::PlayerId player, Kind kind) const {
    const auto it = events.find(player);
    return it != events.end() && std::ranges::any_of(it->second, [&](const Seat::Event &event) {
             return event.kind == kind;
           });
  }
  TradeReason ClosedWith(proto::PlayerId player) const {
    const auto it = events.find(player);
    if (it != events.end())
      for (const auto &event : it->second)
        if (event.kind == Kind::Closed)
          return event.reason;
    return TradeReason::None;
  }
};

bool IsVerb(const proto::Message &message, TradeVerb verb) {
  const auto *trade = std::get_if<proto::Trade>(&message);
  return trade && trade->verb == verb;
}
} // namespace

TEST_CASE("two players swap: asked, accepted, offered, confirmed, committed once") {
  Room room{1, 2};
  room.Ask(1, 2);
  CHECK(room.S(1).Is() == Seat::State::Asking);
  REQUIRE(room.Saw(2, Kind::Asked));
  CHECK(room.S(2).With() == 1);
  CHECK(room.table.Busy(1));
  CHECK(room.table.Busy(2));
  room.Answer(2, true);
  CHECK(room.Saw(1, Kind::Opened));
  CHECK(room.S(1).Is() == Seat::State::Open);

  room.Offer(1, {Item(0xA, 1, 77)});
  REQUIRE(room.Saw(2, Kind::Offer));
  CHECK(room.S(2).Theirs().items == std::vector{Item(0xA, 1, 77)});
  room.Offer(2, {Item(0xB, 3)}, 500);
  CHECK(room.S(1).Theirs().money == 500);

  room.Confirm(1);
  CHECK(room.Saw(2, Kind::Confirmed));
  CHECK(room.S(2).TheyConfirmed());
  CHECK(room.applied.empty()); // one agreement is not a trade
  room.Confirm(2);
  REQUIRE(room.Saw(1, Kind::Commit));
  REQUIRE(room.Saw(2, Kind::Commit));
  // Each gives what its own offer said and takes the other's.
  CHECK(room.S(1).Give().items == std::vector{Item(0xA, 1, 77)});
  CHECK(room.S(1).Take().items == std::vector{Item(0xB, 3)});
  CHECK(room.S(1).Take().money == 500);
  CHECK(room.S(2).Give().money == 500);
  CHECK(room.S(2).Take().items == std::vector{Item(0xA, 1, 77)});
  CHECK(room.applied[1] == 1);
  CHECK(room.applied[2] == 1);
  // Both said Applied: the table is clear, both seats free.
  CHECK(room.table.Count() == 0);
  CHECK(room.table.Committed() == 1);
  CHECK(room.S(1).Is() == Seat::State::None);
  CHECK_FALSE(room.table.Busy(1));
  // And they can trade again.
  room.Open();
  CHECK(room.S(1).Is() == Seat::State::Open);
}

TEST_CASE("every message delivered twice: one trade, applied once each") {
  Room room{1, 2};
  room.twice = true;
  room.Open();
  room.Offer(1, {Item(0xA)});
  room.Offer(2, {}, 100);
  room.Confirm(1);
  room.Confirm(2);
  CHECK(room.applied[1] == 1);
  CHECK(room.applied[2] == 1);
  CHECK(room.table.Committed() == 1);
  CHECK(room.table.Count() == 0);
  // The request heard twice was one request, and nobody was told it closed.
  CHECK(std::ranges::count_if(room.events[2], [](const Seat::Event &event) {
          return event.kind == Kind::Asked;
        }) == 1);
  CHECK_FALSE(room.Saw(1, Kind::Closed));
  CHECK_FALSE(room.Saw(2, Kind::Closed));
}

TEST_CASE("a change to the table takes both agreements back") {
  Room room{1, 2};
  room.Open();
  room.Offer(1, {Item(0xA)});
  room.Offer(2, {}, 100);
  room.Confirm(1);
  // 2 lowers its price after 1 agreed: 1's agreement was to the old table.
  room.Offer(2, {}, 10);
  CHECK_FALSE(room.S(1).WeConfirmed());
  room.Confirm(2);
  CHECK(room.applied.empty());
  CHECK(room.table.Committed() == 0);
  // 1 agrees to the new table: now it is a trade, at the new price.
  room.Confirm(1);
  CHECK(room.applied[1] == 1);
  CHECK(room.S(1).Take().money == 10);
}

TEST_CASE("an offer that crosses a confirmation never commits a table one side did not see") {
  Room room{1, 2};
  room.Open();
  room.Offer(1, {Item(0xA), Item(0xB)});
  room.Offer(2, {}, 100);
  room.Confirm(1);
  // 2 confirms what it sees (1's offer at revision 1) while 1's new offer
  // (one item less) reaches the host first. (1 takes its agreement back
  // first: an agreed side is held as it is.)
  auto confirm = room.S(2).Confirm();
  room.Withdraw(1);
  room.Offer(1, {Item(0xA)});
  room.ToHost(2, confirm);
  CHECK(room.applied.empty());
  CHECK(room.table.Committed() == 0);
  // 2 was told its agreement did not count, and has 1's new offer.
  CHECK(room.Saw(2, Kind::Unconfirmed));
  CHECK_FALSE(room.S(2).WeConfirmed());
  CHECK(room.S(2).Theirs().items.size() == 1);
  room.Confirm(2);
  room.Confirm(1);
  CHECK(room.applied[2] == 1);
  CHECK(room.S(2).Take().items == std::vector{Item(0xA)});
}

TEST_CASE("a sale: the asked price must be on the table; an empty table is no trade") {
  Room room{1, 2};
  room.Open();
  SUBCASE("the price") {
    room.Offer(1, {Item(0xA)}, 0, 300); // 1 sells for 300
    CHECK(room.S(2).Theirs().asks == 300);
    room.Offer(2, {}, 200);
    room.Confirm(1);
    room.Confirm(2);
    CHECK(room.applied.empty());
    for (const proto::PlayerId player : {1u, 2u}) {
      CHECK(room.Saw(player, Kind::Unconfirmed));
      CHECK_FALSE(room.S(player).WeConfirmed());
      CHECK_FALSE(room.S(player).TheyConfirmed());
    }
    room.Offer(2, {}, 300);
    room.Confirm(2);
    room.Confirm(1);
    CHECK(room.applied[1] == 1);
    CHECK(room.S(1).Take().money == 300);
  }
  SUBCASE("nothing on the table") {
    room.Confirm(1);
    room.Confirm(2);
    CHECK(room.applied.empty());
    CHECK(room.table.Committed() == 0);
    // A gift is a trade: one side empty is fine.
    room.Offer(1, {Item(0xA)});
    room.Confirm(1);
    room.Confirm(2);
    CHECK(room.applied[2] == 1);
  }
}

TEST_CASE("closing before the commit changes nothing; after it the commit stands") {
  Room room{1, 2};
  room.Open();
  room.Offer(1, {Item(0xA)});
  room.Offer(2, {}, 100);
  SUBCASE("one side agreed, the other walks away") {
    room.Confirm(1);
    room.Close(2, TradeReason::Away);
    CHECK(room.ClosedWith(1) == TradeReason::Away);
    CHECK(room.S(1).Is() == Seat::State::None);
    CHECK(room.applied.empty());
    CHECK(room.table.Count() == 0);
    // What was said for it afterwards is about nothing.
    room.ToHost(1, {proto::Trade{.id = proto::MakeTradeId(1, 1), .verb = TradeVerb::Confirm}});
    CHECK(room.applied.empty());
  }
  SUBCASE("a close that arrives after both agreed is too late") {
    room.Confirm(1);
    // 2's game closes on its own side (combat) just as its confirmation
    // went out: the host had both agreements first.
    auto yes = room.S(2).Confirm();
    auto bye = room.S(2).Close(TradeReason::Combat);
    room.ToHost(2, yes);
    room.ToHost(2, bye);
    // Decided: both apply, 2 as well though its table is closed.
    CHECK(room.applied[1] == 1);
    CHECK(room.applied[2] == 1);
    CHECK(room.Saw(2, Kind::Commit));
    CHECK_FALSE(room.Saw(1, Kind::Closed));
    CHECK(room.table.Count() == 0);
  }
  SUBCASE("an agreement can be taken back") {
    room.Confirm(1);
    room.Withdraw(1);
    CHECK(room.Saw(2, Kind::Withdrawn));
    room.Confirm(2);
    CHECK(room.applied.empty());
    room.Confirm(1);
    CHECK(room.applied[1] == 1);
  }
}

TEST_CASE("requests: declined, lapsed, busy, gone, not the asker's to make") {
  Room room{1, 2, 3};
  SUBCASE("declined") {
    room.Ask(1, 2);
    room.Answer(2, false);
    CHECK(room.ClosedWith(1) == TradeReason::Declined);
    CHECK(room.table.Count() == 0);
    CHECK(room.S(2).Is() == Seat::State::None);
  }
  SUBCASE("not answered in 15 s") {
    room.Ask(1, 2);
    room.Pass(trade::kRequestLapseUs - 1'000'000);
    CHECK(room.S(2).Is() == Seat::State::Asked);
    room.Pass(1'000'000);
    CHECK(room.ClosedWith(1) == TradeReason::Lapsed);
    CHECK(room.ClosedWith(2) == TradeReason::Lapsed);
    // An answer after that is to nothing.
    room.ToHost(2, {proto::Trade{.id = proto::MakeTradeId(1, 1), .verb = TradeVerb::Accept}});
    CHECK(room.table.Count() == 0);
  }
  SUBCASE("someone at a table is busy; the table goes on") {
    room.Open();
    room.Ask(3, 1);
    CHECK(room.ClosedWith(3) == TradeReason::Busy);
    CHECK(room.S(3).Is() == Seat::State::None);
    CHECK(room.S(1).Is() == Seat::State::Open);
    CHECK_FALSE(room.Saw(1, Kind::Closed));
    // And the one asking is busy for others too.
    room.Ask(2, 3);
    CHECK(room.S(2).Is() == Seat::State::Open); // a seat holds one trade
  }
  SUBCASE("to someone who is not there, to oneself, with another's id") {
    room.present.erase(3);
    room.Ask(1, 3);
    CHECK(room.ClosedWith(1) == TradeReason::Gone);
    CHECK(room.S(1).Ask(1, room.now).empty());
    const auto forged = room.table.On(
        2, proto::Trade{.id = proto::MakeTradeId(1, 9), .to = 1, .verb = TradeVerb::Request},
        room.now, room.present);
    REQUIRE(forged.size() == 1);
    CHECK(forged[0].to == 2);
    CHECK(std::get<proto::Trade>(forged[0].message).reason == TradeReason::Invalid);
    CHECK(room.table.Count() == 0);
  }
  SUBCASE("an open trade nobody touches is closed in the end") {
    room.Open();
    room.Pass(trade::kIdleUs - 1'000'000);
    CHECK(room.table.Count() == 1);
    room.Pass(2'000'000);
    CHECK(room.ClosedWith(1) == TradeReason::Idle);
    CHECK(room.ClosedWith(2) == TradeReason::Idle);
  }
}

TEST_CASE("an offer the host refuses closes the trade for both") {
  Room room{1, 2};
  room.Open();
  // The seat itself never sends one...
  CHECK(room.S(1).Offer({Item(0xA), Item(0xA)}, 0, 0).empty());
  CHECK(room.S(1).Offer({Item(0xA, 0)}, 0, 0).empty());
  // ...so a game that does is not playing by the rules.
  proto::TradeOffer twice{.id = room.S(1).Id(), .revision = 1, .items = {Item(0xA), Item(0xA)}};
  CHECK_FALSE(trade::Valid(twice));
  room.ToPlayers(room.table.On(1, twice, room.now));
  CHECK(room.ClosedWith(1) == TradeReason::Invalid);
  CHECK(room.ClosedWith(2) == TradeReason::Invalid);
  CHECK(room.table.Count() == 0);

  proto::TradeOffer big{.id = 1, .revision = 1};
  for (std::uint64_t i = 0; i <= proto::kMaxTradeItems; ++i)
    big.items.push_back(Item(100 + i));
  CHECK_FALSE(trade::Valid(big));
  big.items.pop_back();
  CHECK(trade::Valid(big));
  big.money = proto::kMaxTradeMoney + 1;
  CHECK_FALSE(trade::Valid(big));
  // The same record with two seeds is two items.
  CHECK(trade::Valid({.items = {Item(0xA, 1, 1), Item(0xA, 1, 2)}}));
}

TEST_CASE("a message lost at each step: both games end on the host's view") {
  Room room{1, 2};
  // Lose the first delivery that matches, once.
  bool lost = false;
  const auto once =
      [&](std::function<bool(proto::PlayerId, proto::PlayerId, const proto::Message &)> which) {
        room.lose = [&lost, which](proto::PlayerId from, proto::PlayerId to,
                                   const proto::Message &message) {
          if (lost || !which(from, to, message))
            return false;
          lost = true;
          return true;
        };
      };
  SUBCASE("the request, on its way to the host") {
    once([](auto, auto to, const auto &m) { return to == 0 && IsVerb(m, TradeVerb::Request); });
    room.Ask(1, 2);
    CHECK(room.table.Count() == 0);
    room.Pass(trade::kRequestLapseUs + 2'000'000);
    CHECK(room.ClosedWith(1) == TradeReason::Lapsed);
    CHECK(room.S(1).Is() == Seat::State::None);
  }
  SUBCASE("the request, on its way to the one asked") {
    once([](auto, auto to, const auto &m) { return to == 2 && IsVerb(m, TradeVerb::Request); });
    room.Ask(1, 2);
    room.Pass(trade::kRequestLapseUs);
    CHECK(room.ClosedWith(1) == TradeReason::Lapsed);
    CHECK(room.table.Count() == 0);
  }
  SUBCASE("the answer") {
    once([](auto, auto to, const auto &m) { return to == 0 && IsVerb(m, TradeVerb::Accept); });
    room.Ask(1, 2);
    room.Answer(2, true);
    CHECK(room.S(2).Is() == Seat::State::Open); // it thinks so
    room.Pass(trade::kRequestLapseUs);
    CHECK(room.ClosedWith(1) == TradeReason::Lapsed);
    CHECK(room.ClosedWith(2) == TradeReason::Lapsed);
    CHECK(room.S(2).Is() == Seat::State::None);
  }
  SUBCASE("an offer, on its way to the host") {
    room.Open();
    once([](auto from, auto to, const auto &m) {
      return to == 0 && from == 1 && std::holds_alternative<proto::TradeOffer>(m);
    });
    room.Offer(1, {Item(0xA)});
    room.Offer(2, {}, 100);
    room.Confirm(1);
    // It did not count: the host had no offer of 1's. 1's seat sent it again.
    CHECK(room.Saw(1, Kind::Unconfirmed));
    CHECK(room.S(2).Theirs().items.size() == 1);
    CHECK(room.applied.empty());
    room.Confirm(1);
    room.Confirm(2);
    CHECK(room.applied[1] == 1);
    CHECK(room.applied[2] == 1);
    CHECK(room.S(2).Take().items == std::vector{Item(0xA)});
  }
  SUBCASE("an offer, on its way to the other side") {
    room.Open();
    once([](auto, auto to, const auto &m) {
      return to == 2 && std::holds_alternative<proto::TradeOffer>(m);
    });
    room.Offer(1, {Item(0xA)});
    CHECK(room.S(2).Theirs().items.empty());
    room.Offer(2, {}, 100);
    room.Confirm(1);
    // 2 agrees to a table without 1's item: not what the host holds.
    room.Confirm(2);
    CHECK(room.applied.empty());
    CHECK(room.Saw(2, Kind::Unconfirmed));
    CHECK(room.S(2).Theirs().items.size() == 1); // sent again with the notice
    room.Confirm(2);
    CHECK(room.applied[1] == 1);
    CHECK(room.applied[2] == 1);
  }
  SUBCASE("the commit, on its way to one side") {
    room.Open();
    room.Offer(1, {Item(0xA)});
    room.Offer(2, {}, 100);
    once([](auto, auto to, const auto &m) {
      return to == 2 && std::holds_alternative<proto::TradeCommit>(m);
    });
    room.Confirm(1);
    room.Confirm(2);
    CHECK(room.applied[1] == 0); // its turn comes at 2's answer
    CHECK(room.applied[2] == 0);
    CHECK(room.table.Busy(2));
    CHECK(room.table.Busy(1));
    room.Pass(trade::kResendUs);
    CHECK(room.applied[2] == 1);
    CHECK(room.applied[1] == 1);
    CHECK(room.table.Count() == 0);
  }
  SUBCASE("the word that it was applied") {
    room.Open();
    room.Offer(1, {Item(0xA)});
    room.Offer(2, {}, 100);
    once([](auto from, auto to, const auto &m) {
      return to == 0 && from == 1 && IsVerb(m, TradeVerb::Applied);
    });
    room.Confirm(1);
    room.Confirm(2);
    CHECK(room.table.Count() == 1);
    room.Pass(trade::kResendUs);
    // Sent again, answered again, applied once.
    CHECK(room.applied[1] == 1);
    CHECK(room.table.Count() == 0);
  }
  SUBCASE("a close") {
    room.Open();
    room.Offer(1, {Item(0xA)});
    once([](auto, auto to, const auto &m) { return to == 0 && IsVerb(m, TradeVerb::Close); });
    room.Close(1);
    CHECK(room.S(2).Is() == Seat::State::Open); // nobody told it
    // Its next move reaches 1's game, which is no longer there and says so.
    room.Offer(2, {}, 100);
    CHECK(room.ClosedWith(2) == TradeReason::Cancelled);
    CHECK(room.table.Count() == 0);
    CHECK(room.applied.empty());
  }
  SUBCASE("a close, on its way to the other side") {
    room.Open();
    once([](auto, auto to, const auto &m) { return to == 2 && IsVerb(m, TradeVerb::Close); });
    room.Close(1);
    CHECK(room.table.Count() == 0);
    CHECK(room.S(2).Is() == Seat::State::Open);
    // Whatever it says next, the host knows no such trade.
    room.Confirm(2);
    CHECK(room.ClosedWith(2) == TradeReason::Over);
  }
}

TEST_CASE("a player gone at each step: closed for the other, decided or not, until it answered") {
  Room room{1, 2};
  SUBCASE("asked") {
    room.Ask(1, 2);
    room.Gone(1);
    CHECK(room.ClosedWith(2) == TradeReason::Gone);
    CHECK(room.table.Count() == 0);
  }
  SUBCASE("at the table, one side agreed") {
    room.Open();
    room.Offer(1, {Item(0xA)});
    room.Offer(2, {}, 100);
    room.Confirm(1);
    room.Gone(2);
    CHECK(room.ClosedWith(1) == TradeReason::Gone);
    CHECK(room.applied.empty());
    CHECK_FALSE(room.table.Busy(1));
  }
  SUBCASE("decided, and one side never hears it") {
    room.Open();
    room.Offer(1, {Item(0xA)});
    room.Offer(2, {}, 100);
    // 2 goes as the host decides: the commit never reaches it.
    room.lose = [](auto, auto to, const auto &m) {
      return to == 2 && std::holds_alternative<proto::TradeCommit>(m);
    };
    room.Confirm(1);
    room.Confirm(2);
    room.Gone(2);
    // 2 goes first, and never answered: 1 has its side back, nothing taken
    // from it; 2's game, wherever it is, never applied it.
    CHECK(room.applied[1] == 0);
    CHECK(room.applied[2] == 0);
    CHECK(room.ClosedWith(1) == TradeReason::Gone);
    CHECK(room.Saw(1, Kind::Returned));
    CHECK_FALSE(room.S(1).Holding());
    CHECK(room.table.Count() == 0);
  }
  SUBCASE("decided and answered, the one left has not applied yet") {
    room.Open();
    room.Offer(1, {Item(0xA)});
    room.Offer(2, {}, 100);
    room.lose = [](auto, auto to, const auto &m) {
      return to == 1 && std::holds_alternative<proto::TradeCommit>(m);
    };
    room.Confirm(1);
    room.Confirm(2);
    CHECK(room.applied[2] == 1);
    room.Gone(2);
    CHECK(room.table.Count() == 1);
    room.lose = nullptr;
    room.Pass(trade::kResendUs);
    CHECK(room.applied[1] == 1);
    CHECK(room.table.Count() == 0);
  }
  SUBCASE("down, or its world rebuilt: closed for both, the player is still there") {
    room.Open();
    room.ToPlayers(room.table.Drop(2, TradeReason::Down));
    CHECK(room.ClosedWith(1) == TradeReason::Down);
    CHECK(room.ClosedWith(2) == TradeReason::Down);
    CHECK(room.table.Count() == 0);
  }
  SUBCASE("a commit nobody ever answers is told no more, kept while they are here") {
    room.Open();
    room.Offer(1, {Item(0xA)});
    room.lose = [](auto, auto to, const auto &) { return to != 0; };
    room.Confirm(1);
    room.Confirm(2);
    CHECK(room.table.Count() == 1);
    CHECK(room.table.Busy(1));
    room.Pass(trade::kCommitGiveUpUs);
    // Not forgotten: a game that settles is told once more if it leaves and
    // comes back (trade_keeper_test.cpp). Both may trade again meanwhile.
    CHECK(room.table.Count() == 1);
    CHECK_FALSE(room.table.Busy(1));
    CHECK_FALSE(room.table.Busy(2));
    room.lose = nullptr;
    room.Pass(trade::kResendUs);
    CHECK(room.applied[1] == 0); // told no more
    SUBCASE("its answer still counts") {
      const auto id = room.S(1).Id();
      room.ToHost(1, {proto::Trade{.id = id, .verb = TradeVerb::Applied}});
      room.ToHost(2, {proto::Trade{.id = id, .verb = TradeVerb::Applied}});
      CHECK(room.table.Count() == 0);
      CHECK(room.applied[1] == 1); // its side held again, given once
    }
    SUBCASE("gone, neither to be known again: forgotten") {
      room.Gone(1);
      CHECK(room.table.Count() == 1);
      room.Gone(2);
      CHECK(room.table.Count() == 0);
    }
  }
}

namespace {
int Count(const Room &room, proto::PlayerId player, Kind kind) {
  const auto it = room.events.find(player);
  return it == room.events.end()
             ? 0
             : static_cast<int>(std::ranges::count_if(
                   it->second, [&](const Seat::Event &event) { return event.kind == kind; }));
}
} // namespace

TEST_CASE("the escrow: agreeing holds our side, the commit gives exactly what was held") {
  Room room{1, 2};
  room.Open();
  room.Offer(1, {Item(0xA, 2), Item(0xB, 1, 9)}, 50);
  room.Offer(2, {}, 100);
  room.Confirm(1);
  REQUIRE(room.S(1).Holding());
  CHECK(room.S(1).Held().items == std::vector{Item(0xA, 2), Item(0xB, 1, 9)});
  CHECK(room.S(1).Held().money == 50);
  // Held, our side cannot change, nor can we agree again: whatever the host
  // commits is what we hold (the "short" window, closed).
  CHECK(room.S(1).Offer({Item(0xA, 1)}, 0, 0).empty());
  CHECK(room.S(1).Confirm().empty());
  CHECK(room.S(2).Theirs().items.size() == 2);
  room.Confirm(2);
  REQUIRE(room.applied[1] == 1);
  CHECK_FALSE(room.S(1).Holding());
  CHECK_FALSE(room.S(2).Holding());
  // Nothing beyond what was held leaves our inventory, nothing comes back.
  CHECK(trade::Empty(room.S(1).Remove()));
  CHECK(trade::Empty(room.S(2).Remove()));
  CHECK(Count(room, 1, Kind::Returned) == 0);
  CHECK(Count(room, 2, Kind::Returned) == 0);
  CHECK(room.S(2).Take().items == std::vector{Item(0xA, 2), Item(0xB, 1, 9)});
}

TEST_CASE("the escrow comes back on every word that takes our agreement off, once") {
  Room room{1, 2};
  room.Open();
  room.Offer(1, {Item(0xA)});
  room.Offer(2, {}, 100);
  room.Confirm(1);
  REQUIRE(room.S(1).Holding());
  SUBCASE("their side changed") {
    room.Offer(2, {}, 90);
    CHECK_FALSE(room.S(1).Holding());
    CHECK(Count(room, 1, Kind::Returned) == 1);
    CHECK(room.S(1).Returned().items == std::vector{Item(0xA)});
  }
  SUBCASE("we take it back: held until the host's word, which comes") {
    auto withdraw = room.S(1).Withdraw();
    // On its way: still held, our side still frozen, no agreement again.
    CHECK(room.S(1).Holding());
    CHECK(room.S(1).Withdrawing());
    CHECK(room.S(1).Offer({}, 0, 0).empty());
    CHECK(room.S(1).Confirm().empty());
    room.ToHost(1, withdraw);
    CHECK_FALSE(room.S(1).Holding());
    CHECK_FALSE(room.S(1).Withdrawing());
    CHECK(Count(room, 1, Kind::Returned) == 1);
    // Free again: a new side, a new agreement.
    room.Offer(1, {Item(0xC)});
    room.Confirm(1);
    CHECK(room.S(1).Held().items == std::vector{Item(0xC)});
  }
  SUBCASE("our withdrawal crosses the commit: the commit wins, nothing comes back") {
    auto withdraw = room.S(1).Withdraw();
    room.Confirm(2);
    REQUIRE(room.applied[1] == 1);
    room.ToHost(1, withdraw);
    CHECK_FALSE(room.S(1).Holding());
    CHECK(Count(room, 1, Kind::Returned) == 0);
    CHECK(trade::Empty(room.S(1).Remove()));
  }
  SUBCASE("they close") {
    room.Close(2);
    CHECK(Count(room, 1, Kind::Returned) == 1);
    CHECK_FALSE(room.S(1).Holding());
  }
  SUBCASE("we close: held until the host answers, then back") {
    auto bye = room.S(1).Close(TradeReason::Combat);
    CHECK(room.S(1).Holding()); // a commit may still be on its way
    room.ToHost(1, bye);
    CHECK_FALSE(room.S(1).Holding());
    CHECK(Count(room, 1, Kind::Returned) == 1);
  }
  SUBCASE("we close after the host has forgotten the trade: answered all the same") {
    room.Close(2);
    REQUIRE(Count(room, 1, Kind::Returned) == 1);
    room.ToHost(1, {proto::Trade{.id = proto::MakeTradeId(1, 1), .verb = TradeVerb::Close}});
    CHECK(Count(room, 1, Kind::Returned) == 1); // once
  }
  SUBCASE("the price is not met") {
    room.Offer(2, {}, 0); // their change gives 1's side back: free again
    CHECK_FALSE(room.S(1).Holding());
    room.Offer(1, {Item(0xA)}, 0, 500);
    room.Confirm(1);
    room.Confirm(2);
    CHECK(room.applied.empty());
    CHECK_FALSE(room.S(1).Holding());
    CHECK_FALSE(room.S(2).Holding());
  }
  SUBCASE("down, or a world rebuilt") {
    room.ToPlayers(room.table.Drop(2, TradeReason::Down));
    CHECK(Count(room, 1, Kind::Returned) == 1);
  }
  SUBCASE("our session ends: back at the next tick") {
    room.S(1).SetYou(0);
    CHECK(room.S(1).Holding());
    room.Pass(1);
    CHECK_FALSE(room.S(1).Holding());
    CHECK(Count(room, 1, Kind::Returned) == 1);
  }
  SUBCASE("our world goes away with our V: closed, nothing given back") {
    room.ToHost(1, room.S(1).Abandon());
    CHECK_FALSE(room.S(1).Holding());
    CHECK(room.ClosedWith(2) == TradeReason::Away);
    room.Pass(1);
    CHECK(Count(room, 1, Kind::Returned) == 0);
  }
}

TEST_CASE("the escrow: a late answer never gives back what a newer agreement holds") {
  // Pass 5 (2026-12-15): an answer of the host's about an older agreement
  // (our withdrawal's, or a confirmation their offer crossed) gave back what
  // we held for a newer one, which the host counted: its commit then took
  // our side out of the inventory as there was (`trade unheld`), the
  // receiver getting what we had sold since from nothing.
  Room room{1, 2};
  room.Open();
  room.Offer(1, {Item(0xA)});
  room.Offer(2, {}, 100);
  SUBCASE("our withdrawal crosses their new offer") {
    room.Confirm(1);
    auto withdraw = room.S(1).Withdraw();
    room.Offer(2, {}, 90); // the host passes it on: our hold comes back
    REQUIRE(Count(room, 1, Kind::Returned) == 1);
    CHECK_FALSE(room.S(1).Holding());
    // The withdrawal's answer is still to come: no agreement before it.
    CHECK(room.S(1).Withdrawing());
    CHECK(room.S(1).Confirm().empty());
    room.ToHost(1, withdraw);
    CHECK_FALSE(room.S(1).Withdrawing());
    room.Confirm(1);
    REQUIRE(room.S(1).Holding());
    room.Confirm(2);
    REQUIRE(room.applied[1] == 1);
    CHECK(trade::Empty(room.S(1).Remove()));
    CHECK(Count(room, 1, Kind::Returned) == 1);
    CHECK(room.S(2).Take().items == std::vector{Item(0xA)});
  }
  SUBCASE("our confirmation crosses their new offer, and we agree again") {
    auto older = room.S(1).Confirm();
    REQUIRE(room.S(1).Holding());
    // The host has their new offer first, then our older confirmation: it
    // passes the offer on, then answers the confirmation (the offer again,
    // a Withdraw). All on their way to us.
    std::vector<proto::Message> toOne;
    room.lose = [&](auto, auto to, const auto &message) {
      if (to != 1)
        return false;
      toOne.push_back(message);
      return true;
    };
    room.Offer(2, {}, 90);
    room.ToHost(1, older);
    room.lose = nullptr;
    REQUIRE(toOne.size() == 3);
    room.Hear(1, toOne[0]); // their offer: our hold comes back
    REQUIRE(Count(room, 1, Kind::Returned) == 1);
    room.Confirm(1); // to the table as it is now
    REQUIRE(room.S(1).Holding());
    // The answer to the older one: about a hold already given back; the
    // newer agreement stands (the host counts it).
    room.Hear(1, toOne[1]);
    room.Hear(1, toOne[2]);
    CHECK(room.S(1).Holding());
    CHECK(room.S(1).WeConfirmed());
    CHECK(Count(room, 1, Kind::Returned) == 1);
    room.Confirm(2);
    REQUIRE(room.applied[1] == 1);
    CHECK(trade::Empty(room.S(1).Remove()));
    CHECK(room.S(1).Take().money == 90);
  }
  SUBCASE("a commit that came before our session ended is applied with what we held") {
    std::vector<proto::Message> late;
    room.lose = [&](auto, auto to, const auto &message) {
      if (to == 1 && std::holds_alternative<proto::TradeCommit>(message)) {
        late.push_back(message);
        return true;
      }
      return false;
    };
    room.Confirm(1);
    room.Confirm(2);
    REQUIRE(late.size() == 1);
    room.S(1).SetYou(0); // the session ends before our game reads it
    room.Hear(1, late[0]);
    CHECK(room.Saw(1, Kind::Commit));
    CHECK_FALSE(room.S(1).Holding());
    CHECK(trade::Empty(room.S(1).Remove()));
    CHECK(Count(room, 1, Kind::Returned) == 0);
    room.Pass(1);
    CHECK(Count(room, 1, Kind::Returned) == 0);
  }
}

TEST_CASE("a party whose link went silent is not committed to: both agree again") {
  // Its agreement came earlier; a commit on a link that has gone silent
  // would reach it only if the link comes back: if it does not, it gives
  // back what it held at its session's end while the other side is done
  // (pass 5, 2026-12-15: the two generals' window, down to kLiveUs).
  Room room{1, 2};
  room.Open();
  room.Offer(1, {Item(0xA)});
  room.Offer(2, {}, 100);
  room.Confirm(2);
  REQUIRE(room.S(2).Holding());
  std::vector<proto::Message> toTwo;
  room.silent = {2};
  room.lose = [&](auto, auto to, const auto &message) {
    if (to != 2)
      return false;
    toTwo.push_back(message);
    return true;
  };
  room.Confirm(1);
  CHECK(room.applied.empty());
  CHECK(room.table.Committed() == 0);
  CHECK_FALSE(room.S(1).Holding());
  CHECK(Count(room, 1, Kind::Returned) == 1);
  CHECK_FALSE(room.S(1).TheyConfirmed());
  // The link comes back with what the host said meanwhile: 2's agreement
  // is off too, its side back.
  room.silent.clear();
  room.lose = nullptr;
  for (const auto &message : toTwo)
    room.Hear(2, message);
  CHECK_FALSE(room.S(2).Holding());
  CHECK(Count(room, 2, Kind::Returned) == 1);
  room.Confirm(2);
  room.Confirm(1);
  CHECK(room.applied[1] == 1);
  CHECK(room.applied[2] == 1);
  CHECK(trade::Empty(room.S(1).Remove()));
  CHECK(trade::Empty(room.S(2).Remove()));
}

TEST_CASE(
    "the escrow: a commit we hold nothing for, or other than we hold, never doubles an item") {
  // The rules hold exactly what is committed; these are what catches the
  // rest: what leaves our inventory, and what comes back into it.
  Seat seat;
  seat.SetYou(2);
  const proto::TradeOffer mine{.id = 9, .player = 2, .money = 50, .items = {Item(0xA, 2)}};
  const proto::TradeOffer theirs{.id = 9, .player = 1, .items = {Item(0xB)}};
  const auto heard = seat.On(proto::TradeCommit{.id = 9, .first = theirs, .second = mine}, 0);
  REQUIRE(heard.events.size() == 1);
  CHECK(heard.events[0].kind == Kind::Commit);
  CHECK(heard.events[0].with == 1);
  CHECK(seat.Take().items == theirs.items);
  CHECK(seat.Remove().items == mine.items); // all of our side, from the inventory
  CHECK(seat.Remove().money == 50);
  // A commit that names neither of us moves nothing.
  auto foreign = mine;
  foreign.player = 7;
  CHECK(
      seat.On(proto::TradeCommit{.id = 10, .first = theirs, .second = foreign}, 0).events.empty());

  // Held more than is given: the rest comes back, said once.
  Room room{1, 2};
  room.Open();
  room.Offer(1, {Item(0xA, 3)}, 90);
  room.Offer(2, {Item(0xB)});
  room.S(1).Confirm();
  REQUIRE(room.S(1).Holding());
  auto less = room.S(1).Held();
  less.items[0].item.quantity = 1;
  less.money = 40;
  const auto id = less.id;
  room.Hear(1, proto::TradeCommit{.id = id, .first = less, .second = theirs});
  CHECK(trade::Empty(room.S(1).Remove()));
  REQUIRE(room.Saw(1, Kind::Returned));
  CHECK(room.S(1).Returned().items == std::vector{Item(0xA, 2)});
  CHECK(room.S(1).Returned().money == 50);
  CHECK_FALSE(room.S(1).Holding());
}

TEST_CASE("an agreement that never left our game: what we held comes back, once") {
  Room room{1, 2};
  room.Open();
  CHECK(room.S(1).Unsay().events.empty()); // nothing agreed
  room.Offer(1, {Item(0xA)}, 30);
  room.S(1).Confirm(); // (its record could not be written: not sent)
  REQUIRE(room.S(1).Holding());
  const auto heard = room.S(1).Unsay();
  REQUIRE(heard.events.size() == 2);
  CHECK(heard.events[0].kind == Kind::Returned);
  CHECK(heard.events[1].kind == Kind::Unsaid);
  CHECK(heard.send.empty());
  CHECK(room.S(1).Returned().items == std::vector{Item(0xA)});
  CHECK(room.S(1).Returned().money == 30);
  CHECK_FALSE(room.S(1).Holding());
  CHECK_FALSE(room.S(1).WeConfirmed());
  CHECK(room.S(1).Unsay().events.empty());
  // The table is still open: agreed again, it is a trade.
  room.Confirm(1);
  room.Confirm(2);
  CHECK(room.applied[1] == 1);
}

TEST_CASE("our session ends while we hold our side: back at the next word of the next session") {
  Room room{1, 2};
  room.Open();
  room.Offer(1, {Item(0xA)});
  room.S(1).Confirm();
  room.S(1).Withdraw(); // (its answer never comes: that session is over)
  room.S(1).SetYou(0);
  room.S(1).SetYou(5);
  CHECK(room.S(1).Holding());
  const auto heard = room.S(1).On(
      proto::Trade{.id = proto::MakeTradeId(3, 1), .from = 3, .to = 5, .verb = TradeVerb::Request},
      room.now);
  REQUIRE(heard.events.size() == 2);
  CHECK(heard.events[0].kind == Kind::Returned);
  CHECK(heard.events[1].kind == Kind::Asked);
  CHECK(room.S(1).Returned().items == std::vector{Item(0xA)});
  CHECK_FALSE(room.S(1).Holding());
  // And it may agree again: the old withdrawal waits for nobody.
  room.S(1).Answer(true, room.now);
  CHECK_FALSE(room.S(1).Withdrawing());
  CHECK(room.S(1).Offer({Item(0xC)}, 0, 0).size() == 1);
  CHECK(room.S(1).Confirm().size() == 1);
}

TEST_CASE("a trade that is over stays over: its words said again open nothing") {
  Room room{1, 2};
  auto request = room.S(1).Ask(2, room.now);
  room.ToHost(1, request);
  room.Answer(2, true);
  room.Offer(1, {Item(0xA)});
  auto agreed = room.S(1).Confirm();
  room.ToHost(1, agreed);
  room.Confirm(2);
  REQUIRE(room.table.Committed() == 1);
  REQUIRE(room.table.Count() == 0);
  // Late repeats, off a slow link: the request, an agreement, an answer.
  room.ToHost(1, request);
  room.ToHost(1, agreed);
  room.ToHost(2, {proto::Trade{.id = room.S(1).Give().id, .verb = TradeVerb::Applied}});
  CHECK(room.table.Count() == 0);
  CHECK(room.table.Committed() == 1);
  CHECK(room.applied[1] == 1);
  CHECK(room.applied[2] == 1);
  CHECK(Count(room, 2, Kind::Asked) == 1);
  CHECK_FALSE(room.S(1).Holding());
}

// The host's table alone, a word at a time: what its mutants showed nobody
// asked (2026-12-24). A word at the wrong moment, or about something older,
// moves nothing and decides nothing.
struct Alone {
  trade::Table table;
  proto::TradeId id = proto::MakeTradeId(1, 1);
  std::uint64_t now{1'000'000};

  std::vector<trade::Out> Say(proto::PlayerId from, TradeVerb verb, std::uint32_t mine = 0,
                              std::uint32_t theirs = 0) {
    return table.On(from,
                    proto::Trade{.id = id,
                                 .from = from,
                                 .to = static_cast<proto::PlayerId>(3 - from),
                                 .verb = verb,
                                 .mine = mine,
                                 .theirs = theirs},
                    now, {1, 2});
  }
  std::vector<trade::Out> Lay(proto::PlayerId from, std::uint32_t revision, std::uint64_t record,
                              std::uint32_t asks = 0, proto::PlayerId as = 0) {
    return table.On(from,
                    proto::TradeOffer{.id = id,
                                      .player = as ? as : from,
                                      .revision = revision,
                                      .asks = asks,
                                      .items = {Item(record)}},
                    now);
  }
  // Open, 1 with item 10 and 2 with item 20 on it.
  Alone() {
    Say(1, TradeVerb::Request);
    Say(2, TradeVerb::Accept);
    Lay(1, 1, 10);
    Lay(2, 1, 20);
  }
  static std::map<proto::PlayerId, proto::TradeCommit>
  Commits(const std::vector<trade::Out> &outs) {
    std::map<proto::PlayerId, proto::TradeCommit> to;
    for (const auto &out : outs)
      if (const auto *commit = std::get_if<proto::TradeCommit>(&out.message))
        to[out.to] = *commit;
    return to;
  }
  // Who is told the commit again, and that it is this one.
  std::set<proto::PlayerId> ToldAgain(std::uint64_t first, std::uint64_t second) {
    now += trade::kResendUs;
    std::set<proto::PlayerId> who;
    for (const auto &[player, commit] : Commits(table.Tick(now))) {
      who.insert(player);
      REQUIRE(commit.first.items.size() == 1);
      REQUIRE(commit.second.items.size() == 1);
      CHECK(commit.first.player == 1);
      CHECK(commit.first.items[0].item.record == first);
      CHECK(commit.second.player == 2);
      CHECK(commit.second.items[0].item.record == second);
    }
    return who;
  }
};

TEST_CASE("the host's table: a word at the wrong moment moves nothing") {
  using Told = std::set<proto::PlayerId>;
  SUBCASE("after the commit an offer, a withdrawal, an agreement change nothing of it") {
    Alone t;
    t.Say(1, TradeVerb::Confirm, 1, 1);
    REQUIRE(Alone::Commits(t.Say(2, TradeVerb::Confirm, 1, 1)).size() == 1);
    for (const proto::PlayerId who : {1, 2}) {
      CAPTURE(int(who));
      CHECK(t.Lay(who, 9, 99).empty());
      CHECK(t.Say(who, TradeVerb::Withdraw).empty());
      CHECK(t.Say(who, TradeVerb::Confirm, 1, 1).empty());
    }
    CHECK(t.ToldAgain(10, 20) == Told{2});
    // A close of the table for another reason than a leave: decided all the same.
    t.table.Drop(1, TradeReason::Cancelled);
    CHECK(t.ToldAgain(10, 20) == Told{2});
  }
  SUBCASE("each is told the commit again until it has answered, the host's V last") {
    Alone t;
    // (Before there is a commit, an answer to it is nothing.)
    t.Say(2, TradeVerb::Applied);
    t.Say(1, TradeVerb::Confirm, 1, 1);
    t.Say(2, TradeVerb::Confirm, 1, 1);
    CHECK(t.ToldAgain(10, 20) == Told{2});
    // (Nor is the host's before the guest's.)
    CHECK(t.Say(1, TradeVerb::Applied).empty());
    CHECK(t.ToldAgain(10, 20) == Told{2});
    CHECK(Alone::Commits(t.Say(2, TradeVerb::Applied)).contains(1));
    CHECK(t.Say(2, TradeVerb::Applied).empty()); // once
    CHECK(t.ToldAgain(10, 20) == Told{1});
    t.Say(1, TradeVerb::Applied);
    CHECK(t.ToldAgain(10, 20).empty());
    CHECK_FALSE(t.table.Busy(1));
    CHECK_FALSE(t.table.Busy(2));
  }
  SUBCASE("a side that changes takes the other's agreement off, whichever changes") {
    for (const proto::PlayerId changes : {1, 2}) {
      CAPTURE(int(changes));
      const auto agreed = static_cast<proto::PlayerId>(3 - changes);
      Alone t;
      t.Say(agreed, TradeVerb::Confirm, 1, 1);
      t.Lay(changes, 2, 30);
      CHECK(Alone::Commits(t.Say(changes, TradeVerb::Confirm, 2, 1)).empty());
      // It agrees to the table as it is now.
      CHECK(Alone::Commits(t.Say(agreed, TradeVerb::Confirm, 1, 2)).size() == 1);
      CHECK(t.ToldAgain(changes == 1 ? 30 : 10, changes == 2 ? 30 : 20) == Told{2});
    }
  }
  SUBCASE("an older offer, and one in the other's name") {
    Alone t;
    t.Lay(1, 3, 30);
    CHECK(t.Lay(1, 2, 40).empty());
    CHECK(t.Lay(1, 3, 50).empty());
    const auto passed = t.Lay(2, 2, 60, 0, 1);
    REQUIRE(passed.size() == 1);
    CHECK(passed[0].to == 1);
    CHECK(std::get<proto::TradeOffer>(passed[0].message).player == 2);
    t.Say(1, TradeVerb::Confirm, 3, 2);
    CHECK(Alone::Commits(t.Say(2, TradeVerb::Confirm, 2, 3)).size() == 1);
    CHECK(t.ToldAgain(30, 60) == Told{2});
  }
  SUBCASE("agreeing at a table not opened yet agrees to nothing") {
    Alone asked;
    asked.table = {};
    asked.Say(1, TradeVerb::Request);
    CHECK(asked.Say(1, TradeVerb::Confirm).empty());
    CHECK(asked.Lay(1, 1, 10).empty());
    asked.Say(2, TradeVerb::Accept);
    asked.Lay(1, 1, 10);
    CHECK(Alone::Commits(asked.Say(2, TradeVerb::Confirm, 0, 1)).empty());
  }
  SUBCASE("a price not met: both are told what the table holds, each its own side first") {
    Alone t;
    t.Lay(1, 2, 10, 500);
    t.Lay(1, 3, 10, 500);
    t.Say(1, TradeVerb::Confirm, 3, 1);
    const auto outs = t.Say(2, TradeVerb::Confirm, 1, 3);
    CHECK(Alone::Commits(outs).empty());
    std::map<proto::PlayerId, proto::Trade> off;
    for (const auto &out : outs)
      if (const auto *said = std::get_if<proto::Trade>(&out.message);
          said && said->verb == TradeVerb::Withdraw)
        off[out.to] = *said;
    REQUIRE(off.size() == 2);
    CHECK(off[1].mine == 3);
    CHECK(off[1].theirs == 1);
    CHECK(off[2].mine == 1);
    CHECK(off[2].theirs == 3);
  }
  SUBCASE("about a trade the host has not: whoever says it is told it is over") {
    Alone t;
    t.id = proto::MakeTradeId(1, 77);
    const auto over = [](const std::vector<trade::Out> &outs, proto::PlayerId to) {
      REQUIRE(outs.size() == 1);
      CHECK(outs[0].to == to);
      const auto &said = std::get<proto::Trade>(outs[0].message);
      CHECK(said.verb == TradeVerb::Close);
      CHECK(said.reason == TradeReason::Over);
    };
    over(t.Lay(1, 1, 10), 1);
    over(t.Say(2, TradeVerb::Confirm, 1, 1), 2);
    CHECK(t.Say(2, TradeVerb::Applied).empty());
  }
}

TEST_CASE("asked for a trade while at a table: refused, ours goes on as it was") {
  Room room{1, 2, 3};
  room.Open();
  room.Offer(1, {Item(10)});
  room.Offer(2, {Item(20)});
  room.Confirm(1);
  const auto mine = room.S(1).Mine();
  const auto heard = room.S(1).On(
      proto::Trade{.id = proto::MakeTradeId(3, 1), .from = 3, .to = 1, .verb = TradeVerb::Request},
      room.now);
  REQUIRE(heard.send.size() == 1);
  CHECK(std::get<proto::Trade>(heard.send[0]).to == 3);
  CHECK(std::get<proto::Trade>(heard.send[0]).reason == TradeReason::Busy);
  // Nor does saying yes to nobody start our table anew.
  CHECK(room.S(1).Answer(true, room.now).empty());
  CHECK(room.S(1).Is() == Seat::State::Open);
  CHECK(room.S(1).Mine() == mine);
  CHECK(room.S(1).Holding());
  room.Confirm(2);
  CHECK(room.applied[1] == 1);
  CHECK(room.applied[2] == 1);
}

TEST_CASE("a sale by the one who was asked: its price must be met too") {
  Room room{1, 2};
  room.Open();
  room.Offer(2, {Item(0xB)}, 0, 300);
  room.Offer(1, {}, 299);
  room.Confirm(1);
  room.Confirm(2);
  CHECK(room.applied.empty());
  CHECK_FALSE(room.S(1).Holding());
  CHECK_FALSE(room.S(2).Holding());
  room.Offer(1, {}, 300);
  room.Confirm(1);
  room.Confirm(2);
  CHECK(room.applied[1] == 1);
  CHECK(room.S(2).Take().money == 300);
}

TEST_CASE("trades cut by a leave are kept for its return: the newest 32, the oldest forgotten") {
  // Each one takes a game that ends between the host's decision and its own
  // answer. A trade forgotten is settled no more: whoever comes back has its
  // own side still, as if it never came back.
  trade::Table table;
  const std::set<proto::PlayerId> present{1, 2, 3, 4};
  std::uint64_t now = 1'000'000;
  std::uint32_t count = 0;
  // A trade of `from` and `to`, decided; `from` answers, `to` does not.
  const auto decided = [&](proto::PlayerId from, proto::PlayerId to) {
    const auto id = proto::MakeTradeId(from, ++count);
    now += 1'000;
    table.On(from, proto::Trade{.id = id, .to = to, .verb = TradeVerb::Request}, now, present);
    table.On(to, proto::Trade{.id = id, .verb = TradeVerb::Accept}, now, present);
    table.On(from, proto::TradeOffer{.id = id, .revision = 1, .items = {Item(0xA)}}, now);
    table.On(to, proto::TradeOffer{.id = id, .revision = 1, .items = {Item(0xB)}}, now);
    const proto::Trade yes{.id = id, .verb = TradeVerb::Confirm, .mine = 1, .theirs = 1};
    table.On(from, yes, now, present);
    const auto out = table.On(to, yes, now, present);
    REQUIRE(out.size() == 2); // the agreement, and the commit to one of them
    table.On(from, proto::Trade{.id = id, .verb = TradeVerb::Applied}, now, present);
    return id;
  };
  std::vector<proto::TradeId> cut;
  const auto waiting = decided(3, 4); // 4 is here, slow to answer
  for (std::size_t i = 0; i < trade::kUnsettledKept + 5; ++i) {
    cut.push_back(decided(1, 2));
    CHECK(table.Drop(2, TradeReason::Gone, "B").size() == 1); // 1 has its side back
  }
  CHECK(table.Count() == trade::kUnsettledKept + 1);
  CHECK(table.Busy(4)); // one still being told is not among them
  CHECK_FALSE(table.Busy(1));
  // Someone of another name is told of none.
  CHECK(table.Back(5, "C", now).empty());
  // Back, under another id: the host's V holds its side again, then it is told
  // of each one kept, newest or not, itself the giver of its side.
  const auto held = table.Back(6, "B", now);
  std::vector<trade::Out> told;
  for (const auto &out : held) {
    CHECK(out.to == 1);
    const auto &commit = std::get<proto::TradeCommit>(out.message);
    CHECK(commit.hold);
    for (const auto &next :
         table.On(1, proto::Trade{.id = commit.id, .verb = TradeVerb::Confirm}, now, present))
      told.push_back(next);
  }
  REQUIRE(told.size() == trade::kUnsettledKept);
  std::set<proto::TradeId> ids;
  for (const auto &out : told) {
    CHECK(out.to == 6);
    const auto &commit = std::get<proto::TradeCommit>(out.message);
    CHECK(commit.second.player == 6);
    CHECK(commit.second.items == std::vector{Item(0xB)});
    CHECK(commit.first.items == std::vector{Item(0xA)});
    ids.insert(commit.id);
  }
  CHECK(ids == std::set<proto::TradeId>(cut.begin() + 5, cut.end()));
  CHECK_FALSE(ids.contains(waiting));
  // Answered, each is over; told once more it is not.
  for (const auto id : ids) {
    const auto last = table.On(6, proto::Trade{.id = id, .verb = TradeVerb::Applied}, now, present);
    REQUIRE(last.size() == 1);
    CHECK(last[0].to == 1);
    CHECK(table.On(6, proto::Trade{.id = id, .verb = TradeVerb::Applied}, now, present).empty());
    table.On(1, proto::Trade{.id = id, .verb = TradeVerb::Applied}, now, present);
  }
  CHECK(table.Count() == 1);
  CHECK(table.Back(7, "B", now).empty());
}

TEST_CASE("a trade a guest never answered goes through the host's save to another evening") {
  const std::set<proto::PlayerId> present{1, 2, 3};
  std::uint64_t now = 1'000'000;
  const auto nameOf = [](proto::PlayerId player) {
    return player == 2 ? std::string("B") : player == 3 ? std::string("C") : std::string();
  };
  // `from` and `to` agree and it is decided; none has applied it.
  const auto decide = [&](trade::Table &table, proto::PlayerId from, proto::PlayerId to,
                          std::uint32_t count) {
    const auto id = proto::MakeTradeId(from, count);
    now += 1'000;
    table.On(from, proto::Trade{.id = id, .to = to, .verb = TradeVerb::Request}, now, present);
    table.On(to, proto::Trade{.id = id, .verb = TradeVerb::Accept}, now, present);
    table.On(from, proto::TradeOffer{.id = id, .revision = 1, .items = {Item(0xA, 1, 7)}}, now);
    table.On(to, proto::TradeOffer{.id = id, .revision = 1, .money = 50}, now);
    const proto::Trade yes{.id = id, .verb = TradeVerb::Confirm, .mine = 1, .theirs = 1};
    table.On(from, yes, now, present);
    REQUIRE(table.On(to, yes, now, present).size() >= 2);
    return id;
  };
  const auto applied = [&](trade::Table &table, proto::PlayerId player, proto::TradeId id) {
    table.On(player, proto::Trade{.id = id, .verb = TradeVerb::Applied}, now, present);
  };
  trade::Table first;
  CHECK(first.LeftOver(1, nameOf).empty());

  SUBCASE("with the host: said again to that name, once, then forgotten") {
    const auto id = decide(first, 1, 2, 9);
    // Our own side is held for it: no save is made now.
    CHECK(first.LeftOver(1, nameOf).empty());
    // It is gone before it answered: our side is ours again, the trade kept.
    first.Drop(2, TradeReason::Gone, "B");
    const auto here = first.LeftOver(1, nameOf);
    REQUIRE(here.size() == 1);
    const auto words = trade::PackedUnsettled(here, 1);
    REQUIRE(trade::UnpackedUnsettled(words, 1) == here);

    trade::Table next;
    next.Keep(trade::UnpackedUnsettled(words, 1));
    next.Keep(trade::UnpackedUnsettled(words, 1)); // (the save loaded again)
    CHECK(next.Count() == 1);
    CHECK_FALSE(next.Busy(1));
    CHECK(next.Tick(now + 500'000'000).empty());
    CHECK(next.LeftOver(1, nameOf) == here); // kept by the next save too
    CHECK(next.Back(4, "C", now).empty());
    const auto held = next.Back(3, "B", now);
    REQUIRE(held.size() == 1);
    CHECK(held[0].to == 1);
    CHECK(std::get<proto::TradeCommit>(held[0].message).hold);
    const auto told = next.On(1, proto::Trade{.id = id, .verb = TradeVerb::Confirm}, now, present);
    REQUIRE(told.size() == 1);
    CHECK(told[0].to == 3);
    const auto &commit = std::get<proto::TradeCommit>(told[0].message);
    CHECK_FALSE(commit.hold);
    CHECK(commit.id == id);
    CHECK(commit.first.player == 1);
    CHECK(commit.first.items == std::vector{Item(0xA, 1, 7)});
    CHECK(commit.second.player == 3);
    CHECK(commit.second.money == 50);
    applied(next, 3, id);
    CHECK(next.Count() == 1); // ours is given now
    applied(next, 1, id);
    CHECK(next.Count() == 0);
    CHECK(next.LeftOver(1, nameOf).empty());
    // The save of before loaded inside the session: over is over.
    next.Keep(trade::UnpackedUnsettled(words, 1));
    CHECK(next.Count() == 0);
  }
  SUBCASE("between two guests, both gone: each told of its own side, whatever its id") {
    const auto id = decide(first, 2, 3, 9);
    first.Drop(2, TradeReason::Gone, "B");
    first.Drop(3, TradeReason::Gone, "C");
    trade::Table next;
    next.Keep(trade::UnpackedUnsettled(trade::PackedUnsettled(first.LeftOver(1, nameOf), 1), 1));
    REQUIRE(next.Count() == 1);
    // One alone: the other's side was given back to it, nothing goes on.
    CHECK(next.Back(3, "B", now).empty());
    // The other comes under the id the first had.
    const auto c = next.Back(2, "C", now);
    REQUIRE(c.size() == 1);
    CHECK(c[0].to == 2);
    CHECK(std::get<proto::TradeCommit>(c[0].message).hold);
    CHECK(std::get<proto::TradeCommit>(c[0].message).first.player == 3);
    CHECK(std::get<proto::TradeCommit>(c[0].message).second.player == 2);
    const auto b = next.On(2, proto::Trade{.id = id, .verb = TradeVerb::Confirm}, now, present);
    REQUIRE(b.size() == 1);
    CHECK(b[0].to == 3);
    applied(next, 3, id);
    applied(next, 2, id);
    CHECK(next.Count() == 0);
  }
  SUBCASE("a game that would not know it again is not waited for") {
    const auto id = decide(first, 2, 3, 9);
    applied(first, 2, id);
    CHECK(first.LeftOver(1, nameOf).size() == 1);
    CHECK(first.LeftOver(1, [](proto::PlayerId) { return std::string(); }).empty());
  }
  SUBCASE("the newest are kept, the oldest first") {
    for (std::uint32_t i = 1; i <= trade::kUnsettledSaved + 3; ++i) {
      decide(first, 1, 2, i);
      first.Drop(2, TradeReason::Gone, "B");
    }
    const auto left = first.LeftOver(1, nameOf);
    REQUIRE(left.size() == trade::kUnsettledSaved);
    CHECK(left.front().commit.id == proto::MakeTradeId(1, 4));
    CHECK(left.back().commit.id == proto::MakeTradeId(1, trade::kUnsettledSaved + 3));
    trade::Table next;
    next.Keep(left);
    CHECK(next.LeftOver(1, nameOf) == left);
  }
  SUBCASE("a save's words cut, of another version or spoilt give nothing wrong") {
    decide(first, 1, 2, 9);
    first.Drop(2, TradeReason::Gone, "B");
    const auto words = trade::PackedUnsettled(first.LeftOver(1, nameOf), 1);
    for (std::size_t n = 0; n < words.size(); ++n)
      CHECK(trade::UnpackedUnsettled({words.begin(), words.begin() + static_cast<long>(n)}, 1)
                .empty());
    auto other = words;
    other[0] ^= 1;
    CHECK(trade::UnpackedUnsettled(other, 1).empty());
    other = words;
    other[2] = ~0ull; // a name's length
    CHECK(trade::UnpackedUnsettled(other, 1).empty());
  }
}

TEST_CASE("one side after the other: the guest first, the host's V at its answer") {
  Room room{1, 2};
  room.Open();
  room.Offer(1, {Item(0xA)});
  room.Offer(2, {}, 100);
  bool deaf = true; // 2's answers are lost
  room.lose = [&](auto from, auto to, const auto &m) {
    return deaf && from == 2 && to == 0 && IsVerb(m, TradeVerb::Applied);
  };
  room.Confirm(1);
  room.Confirm(2);
  CHECK(room.applied[2] == 1);
  CHECK(room.applied[1] == 0);
  CHECK(room.S(1).Holding());
  CHECK(room.table.Busy(1));
  SUBCASE("asked again each second until it is heard; then once, however often it is said") {
    room.Pass(trade::kResendUs);
    CHECK(room.applied[1] == 0);
    deaf = false;
    room.Pass(trade::kResendUs);
    CHECK(room.applied[1] == 1);
    CHECK(room.applied[2] == 1);
    CHECK_FALSE(room.S(1).Holding());
    CHECK(room.table.Count() == 0);
  }
  SUBCASE("gone unheard, back: the side is held again, then given") {
    room.ToPlayers(room.table.Drop(2, TradeReason::Gone, "B"));
    CHECK_FALSE(room.S(1).Holding());
    CHECK(room.Saw(1, Kind::Returned));
    CHECK_FALSE(room.table.Busy(1));
    deaf = false;
    room.ToPlayers(room.table.Back(2, "B", room.now));
    CHECK(room.Saw(1, Kind::Held));
    CHECK(room.applied[1] == 1);
    CHECK(room.table.Count() == 0);
  }
  SUBCASE("gone unheard, back, the side spent meanwhile: nothing moves, both are told") {
    const auto id = room.S(1).Held().id;
    room.ToPlayers(room.table.Drop(2, TradeReason::Gone, "B"));
    const auto asked = room.table.Back(2, "B", room.now);
    REQUIRE(asked.size() == 1);
    CHECK(asked[0].to == 1);
    room.ToHost(1,
                {proto::Trade{.id = id, .verb = TradeVerb::Close, .reason = TradeReason::Short}});
    CHECK(room.Saw(2, Kind::Short));
    CHECK(room.applied[1] == 0);
    CHECK_FALSE(room.S(1).Holding());
    CHECK(room.table.Count() == 0);
    // Said again by a late answer: over is over.
    deaf = false;
    room.ToHost(2, {proto::Trade{.id = id, .verb = TradeVerb::Applied}});
    CHECK(room.applied[1] == 0);
  }
  SUBCASE("gone again as the side was held again: it comes back again") {
    room.ToPlayers(room.table.Drop(2, TradeReason::Gone, "B"));
    room.ToPlayers(room.table.Back(2, "B", room.now)); // (deaf still)
    CHECK(room.S(1).Holding());
    room.ToPlayers(room.table.Drop(2, TradeReason::Gone, "B"));
    CHECK_FALSE(room.S(1).Holding());
    CHECK(room.applied[1] == 0);
    CHECK(room.table.Count() == 1);
  }
}

TEST_CASE("two guests: the second gone after the first applied is told at its return") {
  Room room{1, 2, 3};
  room.Ask(2, 3);
  room.Answer(3, true);
  room.Offer(2, {Item(0xA)});
  room.Offer(3, {}, 100);
  room.lose = [](auto, auto to, const auto &m) {
    return to == 3 && std::holds_alternative<proto::TradeCommit>(m);
  };
  room.Confirm(2);
  room.Confirm(3);
  CHECK(room.applied[2] == 1);
  room.ToPlayers(room.table.Drop(3, TradeReason::Gone, "C"));
  CHECK_FALSE(room.Saw(2, Kind::Closed)); // it applied: it stands
  room.lose = nullptr;
  room.ToPlayers(room.table.Back(3, "C", room.now));
  CHECK(room.applied[3] == 1);
  CHECK(room.table.Count() == 0);
}

TEST_CASE("settling a commit against what was held") {
  proto::TradeOffer held{.id = 7, .money = 30, .items = {Item(0xA, 2), Item(0xB, 1, 5)}};
  SUBCASE("exactly what was held: nothing to remove, nothing back") {
    const auto settled = trade::Settle(held, held);
    CHECK(trade::Empty(settled.remove));
    CHECK(trade::Empty(settled.restore));
  }
  SUBCASE("a commit that gives more: the rest leaves our inventory") {
    proto::TradeOffer give{
        .id = 7, .money = 50, .items = {Item(0xA, 3), Item(0xB, 1, 5), Item(0xC)}};
    const auto settled = trade::Settle(held, give);
    CHECK(settled.remove.items == std::vector{Item(0xA, 1), Item(0xC)});
    CHECK(settled.remove.money == 20);
    CHECK(trade::Empty(settled.restore));
  }
  SUBCASE("a commit that gives less: the rest comes back, each item whole") {
    held.items[1].stats = {{.stat = 3, .value = 2.f}};
    proto::TradeOffer give{.id = 7, .items = {Item(0xA, 1)}};
    const auto settled = trade::Settle(held, give);
    CHECK(trade::Empty(settled.remove));
    REQUIRE(settled.restore.items.size() == 2);
    CHECK(settled.restore.items[0] == Item(0xA, 1));
    CHECK(settled.restore.items[1].stats.size() == 1);
    CHECK(settled.restore.money == 30);
  }
  SUBCASE("nothing held (an old self's commit): all of it is removed") {
    const auto settled = trade::Settle({}, held);
    CHECK(settled.remove.items == held.items);
    CHECK(settled.remove.money == 30);
  }
}

TEST_CASE("trade messages: encoding, limits, one-shots") {
  using namespace proto;
  const TradeOffer offer{
      .id = MakeTradeId(3, 7),
      .player = 3,
      .revision = 2,
      .money = 1500,
      .asks = 20,
      .items = {{.item = {.record = 0xABCDEF, .seed = 42, .quantity = 1},
                 .stats = {{.stat = 12, .value = 3.f}, {.stat = 900, .value = 1.f}},
                 .parts = {{.slot = 1, .record = 2, .seed = 3}}},
                Item(0x99, 250)}};
  for (const Message message :
       {Message(
            Trade{.id = 9, .from = 1, .to = 2, .verb = TradeVerb::Confirm, .mine = 3, .theirs = 4}),
        Message(offer), Message(TradeCommit{.id = offer.id, .first = offer, .second = {}})}) {
    const auto decoded = Decode(Encode(message));
    REQUIRE(decoded.has_value());
    CHECK(*decoded == message);
    CHECK(IsTrade(message));
    CHECK_FALSE(IsCombat(message));
    CHECK_FALSE(IsStory(message));
    CHECK(ChannelOf(message) == Channel::Event);
    // Each one counts: never sent twice by the fault layer.
    CHECK(consistency::IsOneShot(message));
  }
  CHECK(TradeAsker(MakeTradeId(3, 7)) == 3);
  CHECK(MakeTradeId(3, 7) != MakeTradeId(3, 8));
  CHECK(Message(Trade{}).index() == Message(NpcLevel{}).index() + 1);
  CHECK(Message(VehicleUnlock{}).index() == Message(TradeCommit{}).index() + 1); // then appended
  CHECK(std::string_view(NameOf(TradeCommit{})) == "TradeCommit");
  CHECK(Encode(Trade{}).size() < 32);

  // Out of range: refused at the door.
  CHECK_FALSE(Decode(Encode(Trade{.verb = static_cast<TradeVerb>(6)})).has_value());
  CHECK_FALSE(Decode(Encode(Trade{.reason = static_cast<TradeReason>(14)})).has_value());
  TradeOffer big;
  big.items.resize(kMaxTradeItems + 1);
  CHECK_FALSE(Decode(Encode(big)).has_value());
  big.items.resize(1);
  big.items[0].stats.resize(kMaxTradeStats + 1);
  CHECK_FALSE(Decode(Encode(big)).has_value());
  big.items[0].stats.clear();
  big.items[0].parts.resize(kMaxTradeParts + 1);
  CHECK_FALSE(Decode(Encode(big)).has_value());
  CHECK_FALSE(Decode(Encode(TradeCommit{.first = big})).has_value());
  big.items[0].parts.clear();
  CHECK(Decode(Encode(big)).has_value());
}

// ---- over real sessions ----

namespace {
using test::NextPort;

// A game: an endpoint and its seat, as the plugin and the mock player wire
// them (events::Trade into the seat, what the seat says into SendTrade).
struct Game {
  std::unique_ptr<Endpoint> endpoint;
  Seat seat;
  std::vector<Seat::Event> events;
  int applied{};
  // Agree to whatever is on the table as soon as there is something on it.
  bool eager{};
  // ...and only once our own side is up (a player who means to put
  // something up does not agree before it has).
  bool ownFirst{};

  void Send(const std::vector<proto::Message> &messages) {
    for (const auto &message : messages)
      endpoint->SendTrade(message);
  }
  void Pump() {
    seat.SetYou(endpoint->You());
    for (const auto &event : endpoint->Update(1ms))
      if (const auto *trade = std::get_if<events::Trade>(&event)) {
        auto heard = seat.On(trade->message, net::NowUs());
        Send(heard.send);
        for (const auto &e : heard.events) {
          events.push_back(e);
          applied += e.kind == Kind::Commit;
        }
      }
    // Who we are may have just been said (the Welcome).
    seat.SetYou(endpoint->You());
    auto heard = seat.Tick(net::NowUs());
    Send(heard.send);
    for (const auto &e : heard.events)
      events.push_back(e);
    if (eager && seat.Is() == Seat::State::Open && !seat.WeConfirmed() &&
        (!trade::Empty(seat.Mine()) || !trade::Empty(seat.Theirs())) &&
        (!ownFirst || seat.Mine().revision > 0))
      Send(seat.Confirm());
  }
  bool Saw(Kind kind) const {
    return std::ranges::any_of(events, [&](const Seat::Event &e) { return e.kind == kind; });
  }
  TradeReason ClosedWith() const {
    for (const auto &e : events)
      if (e.kind == Kind::Closed)
        return e.reason;
    return TradeReason::None;
  }
};

bool Until(std::vector<Game *> games, const std::function<bool()> &done,
           std::chrono::milliseconds limit = 4s) {
  const auto deadline = std::chrono::steady_clock::now() + test::Patience(limit);
  while (std::chrono::steady_clock::now() < deadline) {
    for (auto *game : games)
      if (game->endpoint)
        game->Pump();
    if (done())
      return true;
  }
  return false;
}

constexpr Timing kFast{.timeout = 1000ms, .takeover = 400ms};

struct Session {
  Game host, a, b;
  std::vector<Game *> All() { return {&host, &a, &b}; }
  Session() {
    const auto port = NextPort();
    std::string error;
    host.endpoint = Endpoint::Host({"host"}, port, error, kFast);
    a.endpoint = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
    b.endpoint = Endpoint::Join({"b"}, "127.0.0.1", port, error, kFast);
    REQUIRE((host.endpoint && a.endpoint && b.endpoint));
    REQUIRE(Until(All(), [&] {
      return a.endpoint->Players().size() == 3 && b.endpoint->Players().size() == 3;
    }));
  }
};
} // namespace

TEST_CASE("two guests trade through the host; then a guest sells to the host") {
  Session s;
  s.a.Send(s.a.seat.Ask(s.b.endpoint->You(), net::NowUs()));
  REQUIRE(Until(s.All(), [&] { return s.b.Saw(Kind::Asked); }));
  // The host's own game hears nothing of a trade that is not its.
  CHECK(s.host.events.empty());
  CHECK(s.host.endpoint->Trades().Busy(s.a.endpoint->You()));
  s.b.Send(s.b.seat.Answer(true, net::NowUs()));
  REQUIRE(Until(s.All(), [&] { return s.a.Saw(Kind::Opened); }));
  s.a.Send(s.a.seat.Offer({Item(0xA, 1, 5)}, 0, 0));
  s.b.Send(s.b.seat.Offer({Item(0xB, 2)}, 250, 0));
  REQUIRE(Until(
      s.All(), [&] { return s.a.seat.Theirs().revision == 1 && s.b.seat.Theirs().revision == 1; }));
  s.a.Send(s.a.seat.Confirm());
  s.b.Send(s.b.seat.Confirm());
  REQUIRE(Until(s.All(), [&] { return s.a.applied == 1 && s.b.applied == 1; }));
  CHECK(s.a.seat.Take().money == 250);
  CHECK(s.a.seat.Take().items == std::vector{Item(0xB, 2)});
  CHECK(s.b.seat.Take().items == std::vector{Item(0xA, 1, 5)});
  // The offers carry who made them, as the host saw the connections.
  CHECK(s.a.seat.Take().player == s.b.endpoint->You());
  REQUIRE(Until(s.All(), [&] { return s.host.endpoint->Trades().Count() == 0; }));
  CHECK(s.host.applied == 0);

  // a sells to the host's own V: the host's game is a party like any other.
  s.a.Send(s.a.seat.Ask(s.host.endpoint->You(), net::NowUs()));
  REQUIRE(Until(s.All(), [&] { return s.host.Saw(Kind::Asked); }));
  s.host.Send(s.host.seat.Answer(true, net::NowUs()));
  REQUIRE(Until(s.All(), [&] { return s.a.seat.Is() == Seat::State::Open; }));
  s.a.Send(s.a.seat.Offer({Item(0xC)}, 0, 400));
  REQUIRE(Until(s.All(), [&] { return s.host.seat.Theirs().asks == 400; }));
  s.host.Send(s.host.seat.Offer({}, 400, 0));
  s.host.eager = s.a.eager = true;
  REQUIRE(Until(s.All(), [&] { return s.a.applied == 2 && s.host.applied == 1; }));
  CHECK(s.host.seat.Take().items == std::vector{Item(0xC)});
  CHECK(s.a.seat.Take().money == 400);
  REQUIRE(Until(s.All(), [&] { return s.host.endpoint->Trades().Count() == 0; }));
  // Nothing was applied twice while the commits were being acknowledged.
  Until(s.All(), [] { return false; }, 1500ms);
  CHECK(s.a.applied == 2);
  CHECK(s.b.applied == 1);
  CHECK(s.host.applied == 1);
}

TEST_CASE("a guest does not speak for the host's table; a commit is the host's to send") {
  Session s;
  CHECK_FALSE(s.a.endpoint->SendTrade(proto::TradeCommit{.id = 1}));
  CHECK_FALSE(s.host.endpoint->SendTrade(proto::TradeCommit{.id = 1}));
  CHECK_FALSE(s.a.endpoint->SendTrade(proto::NpcLevel{}));
  // Whoever a message claims to be from, the connection says who it is (a
  // trade numbered as another's: the host's referee calls it).
  test::ExpectReferee({"authority.not-yours"});
  s.a.endpoint->SendTrade(proto::Trade{.id = proto::MakeTradeId(s.b.endpoint->You(), 1),
                                       .from = s.b.endpoint->You(),
                                       .to = s.host.endpoint->You(),
                                       .verb = TradeVerb::Request});
  Until(s.All(), [] { return false; }, 300ms);
  CHECK(s.host.events.empty());
  CHECK(s.host.endpoint->Trades().Count() == 0);
}

TEST_CASE("a party that vanishes: closed for the other before the commit, applied after it") {
  Session s;
  s.a.Send(s.a.seat.Ask(s.b.endpoint->You(), net::NowUs()));
  REQUIRE(Until(s.All(), [&] { return s.b.Saw(Kind::Asked); }));
  SUBCASE("asked, the asker vanishes") {
    s.a.endpoint.reset(); // no goodbye
    REQUIRE(Until(s.All(), [&] { return s.b.Saw(Kind::Closed); }));
    CHECK(s.b.ClosedWith() == TradeReason::Gone);
    CHECK(s.b.seat.Is() == Seat::State::None);
    CHECK(s.host.endpoint->Trades().Count() == 0);
  }
  SUBCASE("at the table, one agreed, the other vanishes") {
    s.b.Send(s.b.seat.Answer(true, net::NowUs()));
    REQUIRE(Until(s.All(), [&] { return s.a.seat.Is() == Seat::State::Open; }));
    s.a.Send(s.a.seat.Offer({Item(0xA)}, 0, 0));
    s.a.Send(s.a.seat.Confirm());
    REQUIRE(Until(s.All(), [&] { return s.b.seat.TheyConfirmed(); }));
    s.b.endpoint.reset();
    REQUIRE(Until(s.All(), [&] { return s.a.Saw(Kind::Closed); }));
    CHECK(s.a.ClosedWith() == TradeReason::Gone);
    CHECK(s.a.applied == 0);
  }
  SUBCASE("decided, then one vanishes: the other keeps its trade, once") {
    s.b.Send(s.b.seat.Answer(true, net::NowUs()));
    REQUIRE(Until(s.All(), [&] { return s.a.seat.Is() == Seat::State::Open; }));
    s.a.Send(s.a.seat.Offer({Item(0xA)}, 0, 0));
    REQUIRE(Until(s.All(), [&] { return s.b.seat.Theirs().revision == 1; }));
    s.a.Send(s.a.seat.Confirm());
    s.b.Send(s.b.seat.Confirm());
    REQUIRE(Until(s.All(), [&] { return s.a.applied == 1; }));
    s.b.endpoint.reset();
    REQUIRE(Until(s.All(), [&] { return s.host.endpoint->Players().size() == 2; }));
    Until(s.All(), [] { return false; }, 1500ms);
    CHECK(s.a.applied == 1);
    CHECK_FALSE(s.a.Saw(Kind::Closed));
    CHECK(s.host.endpoint->Trades().Count() == 0);
  }
  SUBCASE("decided, a game that settles gone before it answered: said again at its return") {
    // b as the plugin plays it: it answers a commit itself (settlesTrades).
    const auto port = NextPort();
    std::string error;
    Session t;
    t.host.endpoint = Endpoint::Host({"host"}, port, error, kFast);
    t.a.endpoint = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
    const Identity settles{.name = "b", .settlesTrades = true};
    t.b.endpoint = Endpoint::Join(settles, "127.0.0.1", port, error, kFast);
    REQUIRE((t.host.endpoint && t.a.endpoint && t.b.endpoint));
    REQUIRE(Until(t.All(), [&] {
      return t.a.endpoint->Players().size() == 3 && t.b.endpoint->Players().size() == 3;
    }));
    t.a.Send(t.a.seat.Ask(t.b.endpoint->You(), net::NowUs()));
    REQUIRE(Until(t.All(), [&] { return t.b.Saw(Kind::Asked); }));
    t.b.Send(t.b.seat.Answer(true, net::NowUs()));
    REQUIRE(Until(t.All(), [&] { return t.a.seat.Is() == Seat::State::Open; }));
    t.a.Send(t.a.seat.Offer({Item(0xA)}, 0, 0));
    REQUIRE(Until(t.All(), [&] { return t.b.seat.Theirs().revision == 1; }));
    t.a.Send(t.a.seat.Confirm());
    t.b.Send(t.b.seat.Confirm());
    REQUIRE(Until(t.All(), [&] { return t.a.applied == 1 && t.b.applied >= 1; }));
    // Said again each second, each copy to a game that answers itself: it may
    // have loaded a save since (its keeper knows). Never answered here.
    const int heard = t.b.applied;
    REQUIRE(Until(t.All(), [&] { return t.b.applied > heard; }));
    CHECK(t.host.endpoint->Trades().Count() == 1);
    // Gone past its place: another game's id by now.
    t.b.endpoint.reset();
    REQUIRE(Until(t.All(), [&] { return t.host.endpoint->Players().size() == 2; }));
    CHECK(t.host.endpoint->Trades().Count() == 1);
    CHECK_FALSE(t.host.endpoint->Trades().Busy(t.a.endpoint->You()));
    // A game of an older release under that name is told nothing.
    Game old;
    old.endpoint = Endpoint::Join({"b"}, "127.0.0.1", port, error, kFast);
    REQUIRE(Until({&t.host, &t.a, &old}, [&] { return old.endpoint->IsJoined(); }));
    Until({&t.host, &t.a, &old}, [] { return false; }, 300ms);
    CHECK(old.applied == 0);
    old.endpoint.reset();
    REQUIRE(Until(t.All(), [&] { return t.host.endpoint->Players().size() == 2; }));
    Game back;
    back.endpoint = Endpoint::Join(settles, "127.0.0.1", port, error, kFast);
    REQUIRE(Until({&t.host, &t.a, &back}, [&] { return back.applied >= 1; }));
    CHECK(back.seat.Take().items == std::vector{Item(0xA)});
    CHECK(t.host.endpoint->Trades().Busy(back.endpoint->You()));
    back.endpoint->SendTrade(proto::Trade{.id = back.seat.Give().id, .verb = TradeVerb::Applied});
    REQUIRE(Until({&t.host, &t.a, &back}, [&] { return t.host.endpoint->Trades().Count() == 0; }));
    CHECK(t.a.applied == 1);
  }
  SUBCASE("decided, a game that settles gone for the evening: said again in the next session") {
    const auto port = NextPort();
    std::string error;
    const Identity settles{.name = "b", .settlesTrades = true};
    Game host, b;
    host.endpoint = Endpoint::Host({"host"}, port, error, kFast);
    b.endpoint = Endpoint::Join(settles, "127.0.0.1", port, error, kFast);
    REQUIRE((host.endpoint && b.endpoint));
    REQUIRE(Until({&host, &b}, [&] { return b.endpoint->Players().size() == 2; }));
    CHECK(host.endpoint->TradesLeftOver().empty());
    host.Send(host.seat.Ask(b.endpoint->You(), net::NowUs()));
    REQUIRE(Until({&host, &b}, [&] { return b.Saw(Kind::Asked); }));
    b.Send(b.seat.Answer(true, net::NowUs()));
    REQUIRE(Until({&host, &b}, [&] { return host.seat.Is() == Seat::State::Open; }));
    host.Send(host.seat.Offer({Item(0xA)}, 0, 0));
    REQUIRE(Until({&host, &b}, [&] { return b.seat.Theirs().revision == 1; }));
    host.Send(host.seat.Confirm());
    b.Send(b.seat.Confirm());
    REQUIRE(Until({&host, &b}, [&] { return b.applied >= 1; }));
    b.endpoint.reset();
    REQUIRE(Until({&host}, [&] { return host.endpoint->Players().size() == 1; }));
    CHECK(host.applied == 0); // it never answered: the host's side is its own again
    CHECK(host.ClosedWith() == TradeReason::Gone);
    const auto words = host.endpoint->TradesLeftOver();
    REQUIRE_FALSE(words.empty());
    host.endpoint.reset();

    const auto again = NextPort();
    Game evening, back;
    evening.endpoint = Endpoint::Host({"host"}, again, error, kFast);
    REQUIRE(evening.endpoint);
    evening.endpoint->KeepTrades(words);
    CHECK(evening.endpoint->TradesLeftOver() == words);
    back.endpoint = Endpoint::Join(settles, "127.0.0.1", again, error, kFast);
    REQUIRE(Until({&evening, &back}, [&] { return back.applied >= 1; }));
    CHECK(back.seat.Take().items == std::vector{Item(0xA)});
    back.endpoint->SendTrade(proto::Trade{.id = back.seat.Give().id, .verb = TradeVerb::Applied});
    REQUIRE(Until({&evening, &back}, [&] { return evening.endpoint->Trades().Count() == 0; }));
    CHECK(evening.endpoint->TradesLeftOver().empty());
    CHECK(evening.applied == 1); // the host's side goes now, once
  }
  SUBCASE("the host vanishes mid-trade: the guests' session is over, nothing applied") {
    s.b.Send(s.b.seat.Answer(true, net::NowUs()));
    REQUIRE(Until(s.All(), [&] { return s.a.seat.Is() == Seat::State::Open; }));
    s.a.Send(s.a.seat.Offer({Item(0xA)}, 0, 0));
    s.host.endpoint.reset();
    bool ended = false;
    const auto deadline = std::chrono::steady_clock::now() + test::Patience(4s);
    while (!ended && std::chrono::steady_clock::now() < deadline)
      for (const auto &event : s.a.endpoint->Update(1ms))
        ended = ended || std::holds_alternative<events::Ended>(event);
    CHECK(ended);
    CHECK(s.a.applied == 0);
    // The game clears its seat with the session (SetYou(0)).
    s.a.seat.SetYou(proto::kNoPlayer);
    CHECK(s.a.seat.Is() == Seat::State::None);
  }
}

TEST_CASE("a party that goes down, or whose world is rebuilt, closes the trade for both") {
  Session s;
  s.a.Send(s.a.seat.Ask(s.b.endpoint->You(), net::NowUs()));
  REQUIRE(Until(s.All(), [&] { return s.b.Saw(Kind::Asked); }));
  s.b.Send(s.b.seat.Answer(true, net::NowUs()));
  REQUIRE(Until(s.All(), [&] { return s.a.seat.Is() == Seat::State::Open; }));
  SUBCASE("down") {
    s.b.endpoint->SetLocalVitals({.life = proto::Life::Down});
    REQUIRE(Until(s.All(), [&] { return s.a.Saw(Kind::Closed) && s.b.Saw(Kind::Closed); }));
    CHECK(s.a.ClosedWith() == TradeReason::Down);
    CHECK(s.b.ClosedWith() == TradeReason::Down);
  }
  SUBCASE("a fast travel") {
    s.a.endpoint->BumpEpoch(proto::kEpochFastTravel);
    REQUIRE(Until(s.All(), [&] { return s.a.Saw(Kind::Closed) && s.b.Saw(Kind::Closed); }));
    CHECK(s.b.ClosedWith() == TradeReason::Away);
  }
  CHECK(s.host.endpoint->Trades().Count() == 0);
  CHECK(s.a.applied == 0);
  CHECK(s.b.applied == 0);
}

TEST_CASE("under loss in both directions a trade is applied by both sides, once, or by neither") {
  for (const std::uint32_t seed : {3u, 29u}) {
    CAPTURE(seed);
    Session s;
    // A quarter of everything never leaves, reliable messages too (as a
    // bug would lose them).
    s.host.endpoint->SetFaults({.drop = 0.25, .dup = 0.25, .seed = seed});
    s.a.endpoint->SetFaults({.drop = 0.25, .seed = seed + 1});
    s.b.endpoint->SetFaults({.drop = 0.25, .seed = seed + 2});
    s.a.eager = s.b.eager = true;
    // Each means to put a side up: agreeing before it has (its own offer
    // lost or not yet sent, the other's arrived) is a valid trade of nothing
    // for 50 eddies, not the one this test checks.
    s.a.ownFirst = s.b.ownFirst = true;
    // Players who keep trying: ask when free, accept when asked, put their
    // side up when at the table.
    const auto play = [&] {
      const auto now = net::NowUs();
      if (s.a.seat.Is() == Seat::State::None && s.a.applied == 0)
        s.a.Send(s.a.seat.Ask(s.b.endpoint->You(), now));
      if (s.b.seat.Is() == Seat::State::Asked)
        s.b.Send(s.b.seat.Answer(true, now));
      if (s.a.seat.Is() == Seat::State::Open && s.a.seat.Mine().revision == 0)
        s.a.Send(s.a.seat.Offer({Item(0xA, 1, seed)}, 0, 50));
      if (s.b.seat.Is() == Seat::State::Open && s.b.seat.Mine().revision == 0)
        s.b.Send(s.b.seat.Offer({}, 50, 0));
      return false;
    };
    Until(s.All(), play, 3s);
    // Never one side without the other for good, never twice.
    CHECK(s.a.applied <= 1);
    CHECK(s.b.applied <= 1);
    // The link is whole again: whatever was decided gets through, and what
    // was not is traded now.
    for (auto *game : s.All())
      game->endpoint->SetFaults({});
    const bool settled = Until(
        s.All(),
        [&] {
          play();
          return s.a.applied == 1 && s.b.applied == 1 && s.host.endpoint->Trades().Count() == 0;
        },
        25s);
    CHECK(settled);
    Until(s.All(), [] { return false; }, 1200ms);
    CHECK(s.a.applied == 1);
    CHECK(s.b.applied == 1);
    CHECK(s.host.endpoint->Trades().Committed() == 1);
    CHECK(s.b.seat.Take().items == std::vector{Item(0xA, 1, seed)});
    CHECK(s.a.seat.Take().money == 50);
  }
}

TEST_CASE("a seat's trade ids start where it is told: a game back under its old id asks anew") {
  // Pass 6: a game back from a crash keeps its player id, and its ids
  // counted from 1 again were its old game's (ignored by the table as over).
  trade::Seat seat;
  seat.SetYou(2);
  seat.StartCountAt(41);
  const auto said = seat.Ask(3, 0);
  REQUIRE(said.size() == 1);
  const auto *request = std::get_if<proto::Trade>(&said.front());
  REQUIRE(request);
  CHECK(request->id == proto::MakeTradeId(2, 42));
  CHECK(seat.Id() == proto::MakeTradeId(2, 42));
}
