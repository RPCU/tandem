// A trade over a crash (core/include/tandem/trade_keeper.hpp): one party's
// game dies, its link drops or its disk fails at any step, and what both
// Vs own is counted at the end. The model plays the same table and seats
// twice: as the game does now, and as it did before the keeper.

#include "tandem/trade.hpp"
#include "tandem/trade_keeper.hpp"
#include "tandem/vrecord_writer.hpp"

#include <doctest/doctest.h>

#include <chrono>
#include <deque>
#include <filesystem>
#include <fstream>
#include <functional>
#include <future>
#include <map>
#include <optional>
#include <random>
#include <set>
#include <string>
#include <utility>
#include <vector>

using namespace tandem;
using proto::TradeReason;
using proto::TradeVerb;
using trade::Keeper;
using trade::Seat;
using Verdict = trade::Keeper::Verdict;

namespace {
// A unique item, as V's bag knows it: its record and its seed. Its running
// number is no part of it: a new one each time the game makes the item, so no
// look-up may ask for it (docs/research/engine/loot.md §13.482).
constexpr std::uint64_t kSeeds = 1000;
constexpr std::uint64_t kSword = 1 * kSeeds + 7, kCoat = 2 * kSeeds + 7; // P's, Q's
constexpr proto::PlayerId kQ = 1;
const std::string kName = "P";

proto::TradeItem Item(std::uint64_t key) {
  return {.item = {.record = key / kSeeds,
                   .seed = static_cast<std::uint32_t>(key % kSeeds),
                   .quantity = 1}};
}
std::uint64_t KeyOf(const proto::TradeItem &item) {
  return item.item.record * kSeeds + item.item.seed;
}
using Bag = std::map<std::uint64_t, int>;
// V's own items given back: under their own seed.
void Back(Bag &bag, const proto::TradeOffer &side) {
  for (const auto &item : side.items)
    ++bag[KeyOf(item)];
}
// Items of the other side: one V has already comes in under the next free
// seed (Trade.reds, NewId), unless `anew` is off.
void Give(Bag &bag, const proto::TradeOffer &side, bool anew) {
  for (const auto &item : side.items) {
    auto key = KeyOf(item);
    while (anew && bag[key] > 0)
      ++key;
    ++bag[key];
  }
}
void Take(Bag &bag, const proto::TradeOffer &side) {
  for (const auto &item : side.items)
    bag[KeyOf(item)] = std::max(0, bag[KeyOf(item)] - 1);
}
bool Covers(Bag bag, const proto::TradeOffer &side) {
  for (const auto &item : side.items)
    if (--bag[KeyOf(item)] < 0)
      return false;
  return true;
}
// V's record keeps one item of a record and seed (vrecord.hpp).
Bag Recorded(Bag bag) {
  for (auto &[key, count] : bag)
    count = std::min(count, 1);
  return bag;
}
int CountOf(const Bag &bag, std::uint64_t what) {
  int count = 0;
  for (const auto &[key, held] : bag)
    count += key / kSeeds == what / kSeeds ? held : 0;
  return count;
}

// What the two own before, and how the script's look-ups go.
struct Goods {
  std::uint64_t p = kSword, q = kCoat; // on the table
  Bag pBag{{kSword, 1}};               // P's whole V
  bool finds = true;                   // at a return, P's own item in its bag
  bool anew = true;                    // Give's
};

// Q at the host's own table (it never dies), P a guest whose V's record is
// all that outlives its game.
struct Model {
  bool keeps; // the keeper, or the game before it
  Goods goods;
  trade::Table table;              // the host's, for its whole session
  Seat q;                          // Q's seat
  Bag qBag{{goods.q, 1}};          // Q's inventory
  std::set<proto::TradeId> qHeard; // Q applies a trade once
  std::uint64_t now{1'000'000};

  // P's game in memory.
  struct Game {
    Seat seat;
    Keeper keeper;
    Bag bag;
    trade::Lines lines;
    std::set<proto::TradeId> heard; // the endpoint's: each commit once
    std::set<proto::TradeId> answered;
    std::vector<proto::TradeCommit> toJudge;
    bool ready{};
  };
  std::optional<Game> p;
  proto::PlayerId pId{2};
  bool linked{}; // the host has P in the session, and P is
  // P's record: what is on the disk, and the write on its way there.
  struct Record {
    Bag bag;
    trade::Lines lines;
  };
  Record disk;
  // Its own save: the V it had before the session, or, once it was home, the
  // one its record gave it; the record is done with then.
  Record save{goods.pBag, {}};
  bool waits{}; // the record is on the disk, its V has not taken it
  Record &Kept() { return waits ? disk : save; }
  struct Write {
    std::uint64_t seq;
    Record text;
  };
  // The disk takes one write at a time (vrecord::Writer): the one in hand
  // goes on to its end, the newest posted meanwhile is next, and the ones it
  // replaced are never made.
  std::optional<Write> writing, next;
  std::uint64_t seq{};
  std::deque<proto::Message> toHost, toP;
  int applied{}, judgedAgain{}, refused{};

  explicit Model(bool keeper, Goods what = {}) : keeps(keeper), goods(std::move(what)) {
    q.SetYou(kQ);
    Start();
  }

  // P's game starts from its record, and joins.
  void Start() {
    if (p || linked)
      return;
    p.emplace();
    p->seat.StartCountAt(static_cast<std::uint32_t>(now));
    p->bag = Kept().bag;
    p->lines = Kept().lines;
    Join();
  }
  // Out of the session P loads its save: the record is given to its V and
  // saved, with the trades it speaks of; the next session begins a new one.
  // `restart`: its game is started anew before that session.
  void AtHome(bool restart) {
    HostNotices();
    if (linked)
      return;
    if (p)
      Reloads();
    writing.reset();
    next.reset();
    save = {Kept().bag, trade::Unpacked(trade::Packed(Kept().lines))};
    waits = false;
    if (restart)
      Dies();
    else if (p)
      p->lines = save.lines;
  }
  void Join() {
    if (!p || linked)
      return;
    linked = true;
    p->seat.SetYou(pId);
    p->heard.clear();
    p->answered.clear();
    if (keeps)
      Out(table.Back(pId, kName, now));
  }
  // What the record says of V now: its bag and what it holds for the table.
  void Post() {
    if (!p)
      return;
    Record text{p->bag, p->lines};
    if (p->seat.Holding())
      Back(text.bag, p->seat.Held());
    text.bag = Recorded(std::move(text.bag));
    (writing ? next : writing) = Write{++seq, text};
    p->keeper.Posted(seq);
  }
  void WriteEnds(bool ok) {
    if (!writing)
      return;
    const auto done = *std::exchange(writing, std::exchange(next, std::nullopt));
    if (ok) {
      disk = done.text;
      waits = true;
    }
    if (!p)
      return;
    const auto step = p->keeper.Written(done.seq, ok, p->seat, p->lines);
    Say(step.send);
    if (step.unsaid)
      Heard(p->seat.Unsay(), false);
  }
  void Dies() {
    p.reset();
    writing.reset();
    next.reset();
    toHost.clear();
    toP.clear();
  }
  // A save loaded inside the session: P's V is the record's on the disk again.
  void Reloads() {
    if (!p)
      return;
    p->toJudge.clear();
    Say(p->seat.Abandon());
    p->keeper.WorldGone();
    p->bag = Kept().bag;
    p->lines = Kept().lines;
    p->ready = false;
  }
  // The link alone: the session ends on P's side, its game goes on.
  void LinkDrops() {
    if (!p || !linked)
      return;
    toHost.clear();
    toP.clear();
    linked = false;
    Out(table.Drop(pId, TradeReason::Gone, keeps ? kName : std::string()));
    p->seat.Close(TradeReason::Cancelled);
    p->seat.SetYou(proto::kNoPlayer);
    Heard(p->seat.Tick(now), false);
  }
  // The host drops a game that died; its place is another's by then.
  void HostNotices() {
    if (p || !linked)
      return;
    Out(table.Drop(pId, TradeReason::Gone, keeps ? kName : std::string()));
    linked = false;
    toP.clear(); // (sent to the connection that died, never to the next one)
    ++pId;
  }

  void Say(const std::vector<proto::Message> &messages) {
    for (const auto &message : messages) {
      if (const auto *t = std::get_if<proto::Trade>(&message); t && t->verb == TradeVerb::Applied)
        p->answered.insert(t->id);
      if (linked)
        toHost.push_back(message);
    }
  }
  void Out(const std::vector<trade::Out> &outs) {
    for (const auto &out : outs) {
      if (out.to != kQ) {
        if (linked && out.to == pId)
          toP.push_back(out.message);
        continue;
      }
      if (const auto *commit = std::get_if<proto::TradeCommit>(&out.message)) {
        if (commit->hold) {
          const auto &mine = commit->first.player == kQ ? commit->first : commit->second;
          if (!q.Holding() && !Covers(qBag, mine)) {
            QSays({Keeper::Refuse(commit->id, true)});
            continue;
          }
          const auto heard = q.Hold(*commit);
          if (!heard.events.empty())
            Take(qBag, q.Held());
          QSays(heard.send);
          continue;
        }
        if (qHeard.insert(commit->id).second) {
          q.On(out.message, now);
          Take(qBag, q.Remove());
          Give(qBag, q.Take(), goods.anew);
        }
        QSays({proto::Trade{.id = commit->id, .verb = TradeVerb::Applied}});
        continue;
      }
      const auto heard = q.On(out.message, now);
      for (const auto &event : heard.events)
        if (event.kind == Seat::Event::Kind::Returned)
          Back(qBag, q.Returned());
      QSays(heard.send);
    }
  }
  void QSays(const std::vector<proto::Message> &messages) {
    for (const auto &message : messages)
      HostHears(kQ, message);
  }
  void HostHears(proto::PlayerId from, const proto::Message &message) {
    if (const auto *t = std::get_if<proto::Trade>(&message))
      Out(table.On(from, *t, now,
                   linked ? std::set<proto::PlayerId>{kQ, pId} : std::set<proto::PlayerId>{kQ}));
    else if (const auto *o = std::get_if<proto::TradeOffer>(&message))
      Out(table.On(from, *o, now));
  }

  void HostTakes() {
    if (toHost.empty())
      return;
    const auto message = toHost.front();
    toHost.pop_front();
    HostHears(pId, message);
  }
  void PTakes() {
    if (toP.empty() || !p)
      return;
    const auto message = toP.front();
    toP.pop_front();
    const auto *commit = std::get_if<proto::TradeCommit>(&message);
    if (!commit) {
      Heard(p->seat.On(message, now), true);
      return;
    }
    const bool fresh = p->heard.insert(commit->id).second;
    if (!keeps || p->answered.contains(commit->id))
      Say(std::vector{Keeper::Answer(commit->id)});
    if (keeps ? p->answered.contains(commit->id) : !fresh)
      return;
    for (const auto &waits : p->toJudge)
      if (waits.id == commit->id)
        return;
    // (What we hold for it is given at once, as the plugin does.)
    if (keeps && !(p->seat.Holding() && p->seat.Held().id == commit->id))
      p->toJudge.push_back(*commit);
    else
      Apply(*commit);
  }
  void Judges() {
    if (!p)
      return;
    // (Out of that session: said again in the next, as the plugin has it.)
    if (!linked)
      p->toJudge.clear();
    for (const auto &commit : std::exchange(p->toJudge, {})) {
      const auto &mine = commit.first.player == pId ? commit.first : commit.second;
      const auto judged = p->keeper.Judge(commit, p->seat, pId, p->ready,
                                          goods.finds && Covers(p->bag, mine), p->lines);
      if (judged.wait)
        p->toJudge.push_back(commit);
      else if (judged.verdict == Verdict::Apply)
        Apply(commit);
      else if (judged.verdict == Verdict::Again) {
        if (judged.unkept)
          continue; // answered by the write that keeps it (Written)
        ++judgedAgain;
        Say(std::vector{Keeper::Answer(commit.id)});
      } else {
        ++refused;
        Say(std::vector{Keeper::Refuse(commit.id, judged.lacks)});
      }
    }
  }
  void Apply(const proto::TradeCommit &commit) {
    const auto heard = p->seat.On(commit, now);
    Heard(heard, true);
    // Its items move at the seat's word alone (event 8, then TradeApplied).
    bool ours = false;
    for (const auto &event : heard.events)
      ours = ours || event.kind == Seat::Event::Kind::Commit;
    REQUIRE(ours);
    Take(p->bag, p->seat.Remove());
    Give(p->bag, p->seat.Take(), goods.anew);
    ++applied;
    if (keeps)
      Say(p->keeper.Applied(commit, p->seat.Give().player, true, p->lines));
    Post();
  }
  void Heard(const Seat::Heard &heard, bool hosts) {
    bool back = false;
    for (const auto &event : heard.events)
      if (event.kind == Seat::Event::Kind::Returned) {
        Back(p->bag, p->seat.Returned());
        if (hosts && keeps)
          p->keeper.TakenBack(p->seat.Returned().id, p->lines);
        back = true;
      }
    Say(heard.send);
    if (back)
      Post();
  }

  void PAgrees() {
    if (!p || !linked || !Covers(p->bag, p->seat.Mine()))
      return;
    auto said = p->seat.Confirm();
    if (said.empty())
      return;
    if (keeps) {
      const auto sent =
          p->keeper.Agree(std::move(said), p->seat.Held(), p->seat.Theirs(), true, p->lines);
      CHECK(sent.empty());
    } else {
      Say(said);
    }
    Take(p->bag, p->seat.Held());
    if (keeps)
      Post();
  }
  void PWithdraws() {
    if (p && linked)
      Say(p->seat.Withdraw());
  }
  void QAgrees() {
    if (!Covers(qBag, q.Mine()))
      return;
    const auto said = q.Confirm();
    if (said.empty())
      return;
    Take(qBag, q.Held());
    QSays(said);
  }
  void Deliver() {
    while (!toHost.empty() || (!toP.empty() && p)) {
      HostTakes();
      PTakes();
      Judges();
    }
  }
  // At the table, both sides on it.
  void Open() {
    p->ready = true;
    Say(p->seat.Ask(kQ, now));
    Deliver();
    QSays(q.Answer(true, now));
    Deliver();
    Say(p->seat.Offer({Item(goods.p)}, 0, 0));
    QSays(q.Offer({Item(goods.q)}, 0, 0));
    Deliver();
    REQUIRE(p->seat.Is() == Seat::State::Open);
    REQUIRE(p->seat.Theirs().items.size() == 1);
  }

  // How many of that record both have, whatever their seeds.
  int Of(std::uint64_t what) {
    auto count = CountOf(qBag, what);
    if (q.Holding())
      for (const auto &item : q.Held().items)
        count += item.item.record == what / kSeeds ? 1 : 0;
    return count + CountOf(p ? p->bag : Kept().bag, what);
  }
  // Everything still on its way arrives, P back if it is `alive`.
  void Settle(bool alive) {
    HostNotices();
    if (alive) {
      Start();
      Join();
    }
    for (int i = 0; i < 6; ++i) {
      if (p)
        p->ready = true;
      now += 1'100'000;
      if (p)
        Heard(p->seat.Tick(now), false);
      Out(table.Tick(now));
      Judges();
      Deliver();
      Post();
      while (writing)
        WriteEnds(true);
      Deliver();
    }
    // Nobody left holding for a word that will not come.
    if (p)
      Say(p->seat.Withdraw());
    QSays(q.Withdraw());
    Deliver();
    QSays(q.Close(TradeReason::Cancelled));
    Deliver();
    Post();
    while (writing)
      WriteEnds(true);
  }
};

struct Result {
  int swords, coats;
  bool swapped;
};

// One seeded order of steps. `returns`: P comes back in the end, its V with
// all it had (it may have been home alone); else it sells the sword at home
// and may be back, or it never comes back.
Result Play(bool keeps, std::uint32_t seed, bool returns, Model *out = nullptr,
            const Goods &goods = {}) {
  Model m(keeps, goods);
  m.Open();
  std::mt19937 random(seed);
  const auto roll = [&](int n) { return static_cast<int>(random() % static_cast<unsigned>(n)); };
  for (int i = 0; i < 40; ++i) {
    m.now += 50'000;
    switch (roll(17)) {
    case 0:
      m.PAgrees();
      break;
    case 1:
      m.QAgrees();
      break;
    case 2:
    case 3:
      m.HostTakes();
      break;
    case 4:
    case 5:
      m.PTakes();
      break;
    case 6:
    case 7:
      m.WriteEnds(true);
      break;
    case 8:
      m.WriteEnds(roll(3) != 0);
      break;
    case 9:
      if (!m.writing)
        m.Post(); // the 5 s write
      break;
    case 10:
      m.Judges();
      break;
    case 11:
      if (roll(4) == 0)
        m.Dies();
      break;
    case 12:
      if (roll(6) == 0)
        m.LinkDrops();
      break;
    case 13:
      m.HostNotices();
      if (roll(2) == 0) {
        m.Start();
        m.Join();
      }
      if (m.p)
        m.p->ready = roll(2) == 0 || m.p->ready;
      break;
    case 15:
      if (roll(4) == 0)
        m.Reloads();
      break;
    case 16:
      if (roll(2) == 0)
        m.AtHome(roll(2) == 0);
      break;
    case 14:
      if (roll(4) == 0)
        m.PWithdraws();
      else if (m.linked)
        m.Out(m.table.Tick(m.now += 1'100'000));
      break;
    }
  }
  bool alive = returns;
  if (!returns) {
    m.Dies();
    m.HostNotices();
    if (roll(2) == 0) {
      // Home alone: the record is given and done with, the sword sold.
      m.AtHome(true);
      if (m.save.bag[kSword] > 0 && roll(2) == 0) {
        --m.save.bag[kSword];
        ++m.qBag[kSword]; // (counted still: a vendor has it)
      }
      alive = roll(2) == 0;
    }
  }
  m.Settle(alive);
  const Result result{m.Of(kSword), m.Of(kCoat), m.applied > 0};
  if (out)
    *out = std::move(m);
  return result;
}
} // namespace

TEST_CASE("trade keeper: any order of crashes, lost links and failed writes, P back: one of each") {
  int before = 0, swaps = 0;
  for (std::uint32_t seed = 1; seed <= 20'000; ++seed) {
    const auto now = Play(true, seed, true);
    CAPTURE(seed);
    REQUIRE(now.swords == 1);
    REQUIRE(now.coats == 1);
    swaps += now.swapped ? 1 : 0;
    const auto then = Play(false, seed, true);
    before += then.swords != 1 || then.coats != 1 ? 1 : 0;
  }
  // The model reaches the hole it closes, and trades do happen.
  CHECK(before > 20);
  CHECK(swaps > 1000);
  MESSAGE("before the keeper: " << before << " of 20000 orders ended with one doubled, one lost");
}

TEST_CASE("trade keeper: items alike on both sides: none merged, none lost, none doubled") {
  // Co-op gives each player its copy: V has the very item it is given (its
  // record and seed), or both sides of the table are the same.
  const Goods hasOne{.pBag = {{kSword, 1}, {kCoat, 1}}};
  const Goods same{.p = kCoat, .q = kCoat, .pBag = {{kCoat, 1}}};
  const auto orders = [](const Goods &goods, int swords, int coats) {
    int wrong = 0, swaps = 0;
    for (std::uint32_t seed = 1; seed <= 10'000; ++seed) {
      const auto got = Play(true, seed, true, nullptr, goods);
      wrong += got.swords == swords && got.coats == coats ? 0 : 1;
      swaps += got.swapped ? 1 : 0;
    }
    CHECK(swaps > 500);
    return wrong;
  };
  CHECK(orders(hasOne, 1, 2) == 0);
  CHECK(orders(same, 0, 2) == 0);
  // The model notices a fault: an item taken in under a seed V has (its
  // record keeps one of the two)...
  auto merged = hasOne;
  merged.anew = false;
  CHECK(orders(merged, 1, 2) > 100);
  // ...and a return that never finds V's own item, by an id made again (until
  // #1274: a weapon or a garment then stayed with both, or with none), is no
  // fault of the count any more: nothing moves, each keeps its own.
  const Goods lost{.finds = false};
  CHECK(orders(lost, 1, 1) == 0);
}

TEST_CASE("trade keeper: P never back, or its side sold at home: what is left is what was before") {
  int before = 0, after = 0;
  for (std::uint32_t seed = 1; seed <= 20'000; ++seed) {
    const auto now = Play(true, seed, false);
    const auto then = Play(false, seed, false);
    CAPTURE(seed);
    // The one way it can go wrong: P applied it and wrote so, its answer was
    // lost with it, and it never came back: it has the coat it was given, Q
    // keeps its own. Neither is without what is its; never more than that.
    const auto whole = [](const Result &result) { return result.swords == 1 && result.coats == 1; };
    REQUIRE((whole(now) || (now.swords == 0 && now.coats == 2)));
    // (Before the keeper: answered, then dead unwritten. P's side twice.)
    REQUIRE((whole(then) || (then.swords == 2 && then.coats == 0) ||
             (then.swords == 0 && then.coats == 2)));
    after += now.coats == 1 ? 0 : 1;
    before += then.coats == 1 ? 0 : 1;
  }
  CHECK(before > 20);
  CHECK(after <= before);
  MESSAGE("P not back: " << before << " of 20000 before the keeper, " << after << " with it");
}

TEST_CASE("trade keeper: Q's side given back, then spent: nothing is taken in part") {
  for (const bool wrote : {false, true}) {
    CAPTURE(wrote);
    Model m(true);
    m.Open();
    m.QAgrees();
    m.PAgrees();
    m.WriteEnds(true);
    while (!m.toHost.empty())
      m.HostTakes(); // committed
    if (wrote) {
      while (!m.toP.empty())
        m.PTakes();
      m.WriteEnds(true); // applied, written, dead before its answer leaves
    }
    m.Dies();
    m.HostNotices();
    CHECK(m.qBag[kCoat] == 1); // at once, P back or not
    CHECK_FALSE(m.q.Holding());
    --m.qBag[kCoat]; // sold
    m.Settle(true);
    CHECK(m.qBag[kCoat] == 0);
    CHECK(m.qBag[kSword] == 0);
    CHECK(m.p->bag[kSword] == (wrote ? 0 : 1));
    CHECK(m.p->bag[kCoat] == (wrote ? 1 : 0));
    CHECK(m.table.Count() == 0);
  }
}

TEST_CASE("trade keeper: P back with a save older than the trade: each keeps its own") {
  Model m(true);
  m.Open();
  m.QAgrees();
  m.PAgrees();
  m.WriteEnds(true);
  while (!m.toHost.empty())
    m.HostTakes();
  m.Dies();
  m.HostNotices();
  m.waits = false; // its record thrown away: the save from before the session
  m.Settle(true);
  CHECK(m.Of(kSword) == 1);
  CHECK(m.Of(kCoat) == 1);
  CHECK(m.p->bag[kSword] == 1);
  CHECK(m.refused >= 1); // (said again before its refusal was heard)
  CHECK_FALSE(m.q.Holding());
}

TEST_CASE("trade keeper: each moment P can die at, once both agree") {
  // What P's V and Q's own after P is back, by the last step done before it
  // died.
  struct Case {
    const char *died;
    int steps;    // of: P's write, P's agreement heard (commit), P's apply, its write, Applied
    bool swapped; // else each as before
  };
  for (const auto &c :
       {Case{"before its agreement is on the disk", 0, false},
        Case{"on the disk, the host has not heard it", 1, false},
        Case{"committed, P has not heard it", 2, true},
        Case{"applied in its game, not on the disk", 3, true},
        Case{"applied and on the disk, not answered", 4, true}, Case{"answered", 5, true}}) {
    CAPTURE(c.died);
    Model m(true);
    m.Open();
    m.QAgrees();
    m.PAgrees();
    if (c.steps >= 1)
      m.WriteEnds(true);
    if (c.steps >= 2)
      while (!m.toHost.empty())
        m.HostTakes();
    if (c.steps >= 3) {
      while (!m.toP.empty())
        m.PTakes();
      m.Judges();
      CHECK(m.applied == 1);
    }
    if (c.steps >= 4)
      m.WriteEnds(true);
    if (c.steps >= 5)
      m.Deliver();
    m.Dies();
    m.Settle(true);
    CHECK(m.Of(kSword) == 1);
    CHECK(m.Of(kCoat) == 1);
    CHECK(m.p->bag[kSword] == (c.swapped ? 0 : 1));
    CHECK(m.p->bag[kCoat] == (c.swapped ? 1 : 0));
    // Said again only where it was not applied and answered.
    CHECK(m.judgedAgain == (c.steps == 4 ? 1 : 0));
    CHECK(m.refused == 0);
    CHECK_FALSE(m.table.Busy(kQ));
    CHECK_FALSE(m.table.Busy(m.pId));
  }
}

TEST_CASE(
    "trade keeper: home for a moment before joining again, the trade is settled all the same") {
  // The save loaded, the record given to its V and saved: the record is done
  // with, and the line that says the trade goes on in the save.
  for (const bool restart : {true, false})
    for (const bool applied : {true, false}) {
      CAPTURE(restart);
      CAPTURE(applied);
      Model m(true);
      m.Open();
      m.QAgrees();
      m.PAgrees();
      m.WriteEnds(true);
      while (!m.toHost.empty())
        m.HostTakes(); // committed
      if (applied) {
        while (!m.toP.empty())
          m.PTakes();
        m.WriteEnds(true); // written, and dead before its answer leaves
      }
      m.Dies();
      m.HostNotices();
      if (!restart) {
        m.linked = true; // (started, not joined)
        m.p.emplace();
        m.p->bag = m.Kept().bag;
        m.p->lines = m.Kept().lines;
        m.linked = false;
      }
      m.AtHome(restart);
      CHECK_FALSE(m.waits);
      CHECK(m.save.bag[kSword] == (applied ? 0 : 1));
      m.Settle(true);
      CHECK(m.p->bag[kSword] == 0);
      CHECK(m.p->bag[kCoat] == 1);
      CHECK(m.Of(kSword) == 1);
      CHECK(m.refused == 0);
      CHECK(m.table.Count() == 0);
    }
}

TEST_CASE("trade keeper: nothing is decided before our V is ready, and one of ours waits as such") {
  const proto::TradeOffer mine{.id = 5, .player = 2, .revision = 1, .items = {Item(kSword)}};
  const proto::TradeOffer theirs{.id = 5, .player = 1, .revision = 1, .items = {Item(kCoat)}};
  const proto::TradeCommit commit{.id = 5, .first = mine, .second = theirs};
  Seat seat;
  Keeper keeper;
  trade::Lines lines;
  auto judged = keeper.Judge(commit, seat, 2, false, false, lines);
  CHECK(judged.wait);
  CHECK(judged.verdict == Verdict::NotOurs); // it may be: for a while
  keeper.Agree({proto::Trade{.id = 5}}, mine, theirs, true, lines);
  judged = keeper.Judge(commit, seat, 2, false, false, lines);
  CHECK(judged.wait);
  CHECK(judged.verdict == Verdict::Apply); // ours, however long that takes
  // Applied in a V that a load undid: not answered from memory.
  keeper.Applied(commit, 2, true, lines);
  keeper.WorldGone();
  CHECK(keeper.Judge(commit, seat, 2, false, false, {}).wait);
  CHECK(keeper.Judge(commit, seat, 2, true, true, lines).verdict == Verdict::Again);
}

TEST_CASE("trade keeper: the lines in a save, read back; what is no line is dropped") {
  const trade::Lines lines{{.applied = true, .id = 0xFFFFFFFF, .mine = 1, .theirs = ~0ull},
                           {.applied = false, .id = 7, .mine = 3, .theirs = 4}};
  CHECK(trade::Unpacked(trade::Packed(lines)) == lines);
  CHECK(trade::Unpacked({}).empty());
  CHECK(trade::Unpacked({7, 3}).empty());
  CHECK(trade::Unpacked({~0ull, 3, 4}).empty());
  CHECK(trade::Unpacked(std::vector<std::uint64_t>(300, 1)).size() == trade::kLinesKept);
}

TEST_CASE("trade keeper: applied but not written, a commit said again is answered by the write") {
  // Its write failed, its link dropped and came back: answered from memory,
  // the host forgot the trade, and P's death then left its record as before
  // it (found by the orders above, seed 5857).
  Model m(true);
  m.Open();
  m.QAgrees();
  m.PAgrees();
  m.WriteEnds(true);
  while (!m.toHost.empty())
    m.HostTakes();
  while (!m.toP.empty())
    m.PTakes();
  CHECK(m.applied == 1);
  m.WriteEnds(false);
  m.LinkDrops();
  m.Join();
  m.Deliver();
  CHECK(m.judgedAgain == 0);
  CHECK(m.table.Count() == 1); // the host has it still
  SUBCASE("P dies") { m.Dies(); }
  SUBCASE("P loads a save") { m.Reloads(); }
  SUBCASE("the next write is made") {
    m.Post();
    m.WriteEnds(true);
    m.Deliver();
    CHECK(m.table.Count() == 0);
  }
  m.Settle(true);
  CHECK(m.p->bag[kSword] == 0);
  CHECK(m.p->bag[kCoat] == 1);
  CHECK(m.Of(kSword) == 1);
  CHECK(m.table.Count() == 0);
}

TEST_CASE("trade keeper: an agreement that cannot be written is taken back, nothing said") {
  Model m(true);
  m.Open();
  m.QAgrees();
  m.PAgrees();
  CHECK(m.p->keeper.Agreeing());
  CHECK(m.p->bag[kSword] == 0);
  m.WriteEnds(false);
  CHECK_FALSE(m.p->keeper.Agreeing());
  CHECK(m.toHost.empty());
  CHECK(m.p->bag[kSword] == 1);
  CHECK(m.p->lines.empty());
  CHECK_FALSE(m.p->seat.WeConfirmed());
  // And may be given again.
  m.PAgrees();
  m.WriteEnds(false); // (the give-back's write, in hand still: not ours)
  CHECK(m.p->keeper.Agreeing());
  m.WriteEnds(true);
  m.Settle(true);
  CHECK(m.Of(kSword) == 1);
  CHECK(m.Of(kCoat) == 1);
}

TEST_CASE("trade keeper: another V, or a namesake, applies nothing; the one it waits for does") {
  Model m(true);
  m.Open();
  m.QAgrees();
  m.PAgrees();
  m.WriteEnds(true);
  m.HostTakes(); // committed
  const auto mine = m.disk;
  m.Dies();
  m.HostNotices();
  // Someone else of that name, with a sword of its own.
  m.disk = {{{kSword, 1}}, {}};
  REQUIRE(m.waits);
  m.Start();
  m.p->ready = true;
  m.Deliver();
  CHECK(m.refused == 1);
  CHECK(m.p->bag[kSword] == 1);
  CHECK(m.p->bag[kCoat] == 0);
  m.Dies();
  m.HostNotices();
  m.disk = mine;
  m.Start();
  m.p->ready = true;
  m.Deliver();
  CHECK(m.p->bag[kSword] == 0);
  CHECK(m.p->bag[kCoat] == 1);
}

TEST_CASE("trade keeper: a line stands for its own table alone; the last eight are kept") {
  const proto::TradeOffer a{.id = 5, .player = 2, .revision = 3, .items = {Item(kSword)}};
  auto b = a;
  b.player = 9;
  b.id = 6;
  CHECK(trade::SideHash(a) == trade::SideHash(b)); // whose and which: not in it
  b.items[0].stats.push_back({.stat = 1, .value = 2.f});
  CHECK(trade::SideHash(a) != trade::SideHash(b));

  Keeper keeper;
  trade::Lines lines;
  for (proto::TradeId id = 1; id <= 10; ++id) {
    auto offer = a;
    offer.id = id;
    keeper.Agree({proto::Trade{.id = id}}, offer, a, true, lines);
  }
  REQUIRE(lines.size() == trade::kLinesKept);
  CHECK(lines.front().id == 3);
  // The same number, another table (another game's): not ours.
  auto other = a;
  other.id = 10;
  other.money = 1;
  Keeper later;
  Seat seat;
  CHECK(later.Judge({.id = 10, .first = other, .second = a}, seat, 2, true, true, lines).verdict ==
        Verdict::NotOurs);
}

TEST_CASE("trade keeper: another word on either side is another table") {
  // What a line is judged by: anything a player saw on the table and agreed
  // to. One left out would give or take what nobody agreed to.
  proto::TradeOffer side{.id = 5, .player = 2, .revision = 3, .money = 10, .asks = 20};
  side.items = {Item(kSword), Item(kCoat)};
  side.items[0].stats = {{.stat = 1, .value = 2.f}};
  side.items[0].parts = {{.slot = 4, .record = 5, .seed = 6}};
  std::set<std::uint64_t> seen{trade::SideHash(side)};
  const auto other = [&](const char *what, const std::function<void(proto::TradeOffer &)> &change) {
    CAPTURE(what);
    auto changed = side;
    change(changed);
    CHECK(seen.insert(trade::SideHash(changed)).second);
  };
  other("revision", [](auto &s) { s.revision = 4; });
  other("eddies", [](auto &s) { s.money = 11; });
  other("price", [](auto &s) { s.asks = 21; });
  other("one item less", [](auto &s) { s.items.pop_back(); });
  other("record", [](auto &s) { s.items[0].item.record = 9; });
  other("seed", [](auto &s) { s.items[0].item.seed = 9; });
  other("quantity", [](auto &s) { s.items[0].item.quantity = 2; });
  other("a stat", [](auto &s) { s.items[0].stats[0].stat = 9; });
  other("its value", [](auto &s) { s.items[0].stats[0].value = 9.f; });
  other("no stat", [](auto &s) { s.items[0].stats.clear(); });
  other("a part's slot", [](auto &s) { s.items[0].parts[0].slot = 9; });
  other("a part", [](auto &s) { s.items[0].parts[0].record = 9; });
  other("a part's seed", [](auto &s) { s.items[0].parts[0].seed = 9; });
  other("no part", [](auto &s) { s.items[0].parts.clear(); });
}

namespace {
// An agreement of ours to trade `id`, held by our seat at a table with 1.
struct Agreed {
  Seat seat;
  Keeper keeper;
  trade::Lines lines;
  std::vector<proto::Message> said;
  proto::TradeOffer mine, theirs;
  explicit Agreed(bool durable) {
    seat.SetYou(2);
    const auto request = seat.Ask(1, 0);
    const auto id = std::get<proto::Trade>(request.at(0)).id;
    seat.On(proto::Trade{.id = id, .from = 1, .to = 2, .verb = TradeVerb::Accept}, 0);
    seat.Offer({Item(kSword)}, 0, 0);
    theirs = {.id = id, .player = 1, .revision = 1, .items = {Item(kCoat)}};
    seat.On(theirs, 0);
    said = keeper.Agree(seat.Confirm(), seat.Held(), seat.Theirs(), durable, lines);
    mine = seat.Held();
    REQUIRE(seat.Holding());
  }
  proto::TradeCommit Commit() const { return {.id = mine.id, .first = theirs, .second = mine}; }
};
} // namespace

TEST_CASE("trade keeper: only a write that holds our word says it, not the one in hand before") {
  Agreed a(true);
  CHECK(a.said.empty());
  CHECK(a.keeper.Awaits() == 0); // not posted yet
  // A write posted before we agreed ends now: it knows nothing of it.
  auto step = a.keeper.Written(4, true, a.seat, a.lines);
  CHECK(step.send.empty());
  a.keeper.Posted(6);
  CHECK(a.keeper.Awaits() == 6);
  a.keeper.Posted(7); // a later one holds it too: the first is enough
  CHECK(a.keeper.Awaits() == 6);
  step = a.keeper.Written(5, true, a.seat, a.lines);
  CHECK(step.send.empty());
  step = a.keeper.Written(5, false, a.seat, a.lines); // nor does its failure
  CHECK_FALSE(step.unsaid);
  CHECK(a.keeper.Agreeing());
  step = a.keeper.Written(6, true, a.seat, a.lines);
  REQUIRE(step.send.size() == 1);
  CHECK(std::get<proto::Trade>(step.send[0]).verb == TradeVerb::Confirm);
  CHECK(a.keeper.Awaits() == 0);

  // Applied: the same for the answer, by which the host forgets the trade.
  REQUIRE(a.keeper.Applied(a.Commit(), 2, true, a.lines).empty());
  CHECK(a.keeper.Written(7, true, a.seat, a.lines).send.empty()); // posted before it
  a.keeper.Posted(9);
  CHECK(a.keeper.Awaits() == 9);
  CHECK(a.keeper.Written(8, true, a.seat, a.lines).send.empty());
  CHECK(a.keeper.Written(9, false, a.seat, a.lines).send.empty()); // failed: the next
  CHECK(a.keeper.Awaits() == 0);
  a.keeper.Posted(10);
  step = a.keeper.Written(10, true, a.seat, a.lines);
  REQUIRE(step.send.size() == 1);
  CHECK(std::get<proto::Trade>(step.send[0]).verb == TradeVerb::Applied);
  CHECK(a.keeper.Written(11, true, a.seat, a.lines).send.empty()); // once
}

// The record is written soon after a gain too, on the same thread: a write in
// hand, ours waiting behind it, and a gain's newer one that takes its place.
TEST_CASE("trade keeper: a gain's write that overtakes ours carries our word, and is its answer") {
  using namespace std::chrono_literals;
  const auto dir = std::filesystem::temp_directory_path() / "tandem-trade-overtaken-test";
  std::filesystem::remove_all(dir);
  std::filesystem::create_directories(dir);
  const auto path = dir / "vrecord-1.txt";
  Agreed a(true);
  vrecord::Writer writer;
  // As the plugin posts: the lines copied now, made text by the thread.
  const auto post = [&](std::shared_future<void> gate = {}) {
    const auto seq = writer.Post(path, [lines = a.lines, gate] {
      if (gate.valid())
        gate.wait();
      std::string text;
      for (const auto word : trade::Packed(lines))
        text += std::to_string(word) + "\n";
      return text;
    });
    a.keeper.Posted(seq);
    return seq;
  };
  const auto read = [&] {
    std::ifstream in(path);
    std::vector<std::uint64_t> words;
    for (std::uint64_t word = 0; in >> word;)
      words.push_back(word);
    return trade::Unpacked(words);
  };
  // Our agreement: written, said.
  REQUIRE(writer.Wait(post(), 5000ms));
  for (const auto &result : writer.TakeResults())
    CHECK(a.keeper.Written(result.seq, result.failed.empty(), a.seat, a.lines).send.size() == 1);

  std::promise<void> open;
  const auto before = post(open.get_future().share()); // the 5 s write, in hand
  REQUIRE(a.keeper.Applied(a.Commit(), 2, true, a.lines).empty());
  const auto ours = post();
  const auto gains = post(); // (the item we took is a gain)
  CHECK(a.keeper.Awaits() == ours);
  open.set_value();
  REQUIRE(writer.Wait(gains, 5000ms));
  int answers = 0;
  std::vector<std::uint64_t> seqs;
  for (const auto &result : writer.TakeResults()) {
    seqs.push_back(result.seq);
    const auto step = a.keeper.Written(result.seq, result.failed.empty(), a.seat, a.lines);
    if (result.seq == before)
      CHECK(step.send.empty()); // it knows nothing of the trade applied
    answers += static_cast<int>(step.send.size());
  }
  CHECK(answers == 1);
  CHECK(seqs.back() == gains);
  // What the answer stands on is on the disk.
  const auto kept = read();
  REQUIRE(kept.size() == 1);
  CHECK(kept[0].applied);
  std::filesystem::remove_all(dir);
}

TEST_CASE("trade keeper: a second trade agreed while the first one's answer waits") {
  Agreed a(true);
  a.keeper.Posted(3);
  a.keeper.Written(3, true, a.seat, a.lines);
  a.seat.On(a.Commit(), 0);
  a.keeper.Applied(a.Commit(), 2, true, a.lines);
  a.keeper.Posted(5);
  // The next agreement, posted later: we wait for the older write first.
  proto::TradeOffer next = a.mine;
  next.id = a.mine.id + 1;
  CHECK(a.keeper.Agree({proto::Trade{.id = next.id}}, next, a.theirs, true, a.lines).empty());
  a.keeper.Posted(8);
  CHECK(a.keeper.Awaits() == 5);
  CHECK(a.keeper.Written(5, true, a.seat, a.lines).send.size() == 1); // the answer alone
  CHECK(a.keeper.Awaits() == 8);
  // Its hold is gone by the time it is written (taken back meanwhile): never
  // said, and nothing to take back either.
  const auto step = a.keeper.Written(8, true, a.seat, a.lines);
  CHECK(step.send.empty());
  CHECK_FALSE(step.unsaid);
  CHECK_FALSE(a.keeper.Agreeing());
}

TEST_CASE("trade keeper: a V with no record says and answers at once, and applies a trade once") {
  Agreed a(false);
  REQUIRE(a.said.size() == 1); // said as our seat said it
  CHECK(std::get<proto::Trade>(a.said[0]).verb == TradeVerb::Confirm);
  CHECK(a.lines.empty());
  CHECK_FALSE(a.keeper.Agreeing());
  const auto commit = a.Commit();
  CHECK(a.keeper.Judge(commit, a.seat, 2, true, false, a.lines).verdict == Verdict::Apply);
  // Its session ended, its hold back: agreed in this run, it stands.
  a.seat.SetYou(proto::kNoPlayer);
  a.seat.Tick(0);
  REQUIRE_FALSE(a.seat.Holding());
  CHECK(a.keeper.Judge(commit, a.seat, 2, true, true, a.lines).verdict == Verdict::Apply);
  // Not all there any more: none of it is taken.
  CHECK(a.keeper.Judge(commit, a.seat, 2, true, false, a.lines).verdict == Verdict::NotOurs);
  CHECK(a.keeper.Judge(commit, a.seat, 2, true, false, a.lines).lacks);
  const auto answer = a.keeper.Applied(commit, 2, false, a.lines);
  REQUIRE(answer.size() == 1);
  CHECK(std::get<proto::Trade>(answer[0]).verb == TradeVerb::Applied);
  CHECK(std::get<proto::Trade>(answer[0]).id == commit.id);
  // Said again (our answer was lost): answered, never applied a second time.
  const auto again = a.keeper.Judge(commit, a.seat, 2, true, true, a.lines);
  CHECK(again.verdict == Verdict::Again);
  CHECK_FALSE(again.unkept);
  // One nobody here agreed to: nothing moves.
  auto foreign = commit;
  foreign.id = commit.id + 1;
  CHECK(a.keeper.Judge(foreign, a.seat, 2, true, true, a.lines).verdict == Verdict::NotOurs);
}

TEST_CASE("trade keeper: an agreement taken back is no agreement; the other lines stay") {
  Agreed a(true);
  const auto commit = a.Commit();
  a.lines.insert(a.lines.begin(), {.applied = true, .id = 77, .mine = 1, .theirs = 2});
  a.lines.push_back({.applied = false, .id = 78, .mine = 1, .theirs = 2});
  a.seat.Close(TradeReason::Cancelled);
  a.seat.SetYou(proto::kNoPlayer);
  a.seat.Tick(0); // (our hold is back)
  // Agreed to in this run and its line still there: its commit gives it.
  CHECK(a.keeper.Judge(commit, a.seat, 2, true, true, a.lines).verdict == Verdict::Apply);
  // The other party gone is no word against it: it may be back.
  a.keeper.TakenBack(commit.id, a.lines, TradeReason::Gone);
  CHECK(a.lines.size() == 3);
  using Hold = Keeper::Hold;
  CHECK(a.keeper.JudgeHold(commit, 2, false, true, false, a.lines) == Hold::Wait);
  CHECK(a.keeper.JudgeHold(commit, 2, true, true, false, a.lines) == Hold::Hold);
  CHECK(a.keeper.JudgeHold(commit, 2, true, false, false, a.lines) == Hold::Lacks);
  a.keeper.TakenBack(commit.id, a.lines);
  REQUIRE(a.lines.size() == 2);
  CHECK(a.keeper.JudgeHold(commit, 2, true, true, false, a.lines) == Hold::NotOurs);
  CHECK(a.keeper.JudgeHold(commit, 2, true, true, true, a.lines) == Hold::Hold); // our own table's
  CHECK(a.lines[0].id == 77);
  CHECK(a.lines[1].id == 78);
  CHECK(a.keeper.Judge(commit, a.seat, 2, true, true, a.lines).verdict == Verdict::NotOurs);
  // An applied one is never taken back.
  a.keeper.TakenBack(77, a.lines);
  CHECK(a.lines.size() == 2);

  Agreed held(true);
  held.lines.clear();
  CHECK(held.keeper.Judge(held.Commit(), held.seat, 2, true, false, held.lines).verdict ==
        Verdict::Apply);
  CHECK_FALSE(held.keeper.Judge(held.Commit(), held.seat, 2, false, false, held.lines).wait);
  // Our world goes (a save loads): what waited for its write is not said by
  // a write of the next V.
  Agreed gone(true);
  gone.keeper.Posted(3);
  gone.keeper.WorldGone();
  CHECK(gone.keeper.Awaits() == 0);
  CHECK_FALSE(gone.keeper.Agreeing());
  CHECK(gone.keeper.Written(3, true, gone.seat, gone.lines).send.empty());
}

TEST_CASE("commits nothing is held for wait in order, each once, a bounded number of them") {
  trade::Waiting waiting;
  CHECK(waiting.Empty());
  CHECK(waiting.Add({.id = 7}, 100));
  CHECK_FALSE(waiting.Add({.id = 7}, 200)); // said again
  for (proto::TradeId id = 100; id < 1100; ++id)
    waiting.Add({.id = id}, 300);
  std::size_t count = 0;
  for (; !waiting.Empty(); waiting.DropFirst(), ++count)
    if (count == 0) {
      CHECK(waiting.First().commit.id == 7);
      CHECK(waiting.First().sinceUs == 100);
    }
  CHECK(count == trade::Waiting::kMost);
  CHECK(waiting.Add({.id = 5000}, 400)); // room again
  waiting.Clear();
  CHECK(waiting.Empty());
}
