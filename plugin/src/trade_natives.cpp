// What scripts/tandem/Trade.reds calls: `TandemTrade` static functions and
// their structs (docs/architecture/trade.md). Declared on the script side in
// scripts/tandem/TradeNatives.reds: keep the two in sync
// (tools/check-natives.py reads every pair). All of these run on the game
// thread: our seat at the table (tandem/trade.hpp) lives here, the net
// thread only passes messages (trade.hpp).

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "log.hpp"
#include "mods.hpp"
#include "runtime.hpp"
#include "story.hpp"
#include "trade.hpp"

#include "tandem/session.hpp"
#include "tandem/trade.hpp"
#include "tandem/trade_keeper.hpp"

#include <RedLib.hpp>

#include <algorithm>
#include <deque>
#include <optional>
#include <random>
#include <utility>

namespace tandem::plugin {
// One thing that happened at the table (kinds in TradeNatives.reds).
// Plain fields only (the script VM aligns struct locals to 8).
struct TandemTradeEvent {
  std::int32_t kind{};
  std::uint32_t player{};
  std::int32_t reason{};
};
// One stack on a side of the table.
struct TandemTradeItem {
  Red::TweakDBID record;
  std::uint32_t seed{};
  std::int32_t quantity{};
  std::int32_t stats{};
  std::int32_t parts{};
};
struct TandemTradeStat {
  std::int32_t stat{};
  float value{};
};
struct TandemTradePart {
  Red::TweakDBID slot;
  Red::TweakDBID record;
  std::uint32_t seed{};
};
static_assert(alignof(TandemTradeItem) <= 8, "the script VM aligns struct locals to 8");
static_assert(alignof(TandemTradePart) <= 8, "the script VM aligns struct locals to 8");

namespace {
struct Table {
  trade::Seat seat;
  // What the host said and the scripts have not heard yet.
  std::deque<proto::Message> inbound;
  // What our V's record says of our trades, and what waits for its write.
  trade::Keeper keeper;
  // A commit for which we hold nothing: a trade left before it was applied
  // and answered, or none of ours (TradeSettle).
  trade::Waiting settling;
  std::deque<proto::TradeCommit> settled; // ours: applied at the next events
  bool settles{};                         // the last commit was one of those
  std::optional<proto::TradeCommit> last;
  // What our seat did outside TradeTakeEvents (an agreement not written).
  std::deque<trade::Seat::Heard> done;
  // Our offer being written by the scripts (OfferBegin … OfferSend).
  std::vector<proto::TradeItem> items;
  std::uint32_t money{}, asks{};
};

Table &TheTable() {
  static Table table = [] {
    Table fresh;
    // Not the ids of a game this one replaces under its player id
    // (trade::Seat::StartCountAt).
    fresh.seat.StartCountAt(std::random_device{}());
    return fresh;
  }();
  return table;
}

// Our seat, in the session we are in now (none: whatever was open is gone).
trade::Seat &Seat() {
  auto &seat = TheTable().seat;
  seat.SetYou(Runtime::Get().You());
  return seat;
}

// The lines of our V's record while it is in force (a guest in the host's
// world); else none is kept, and a trade is said at once.
bool Durable() {
  auto &story = Story::Get();
  return story.Home().Overlay() && !story.VRecordFile().empty();
}
trade::Lines &Lines() {
  static trade::Lines none;
  if (Durable())
    return Story::Get().VRecord().trades;
  none.clear();
  return none;
}

// Before our V is ready: the lines known of it so far, the record's in hand
// (being given), a record's that waits, the save's.
trade::Lines KnownLines() {
  auto &story = Story::Get();
  auto lines = story.VRecord().trades;
  for (const auto &shelved : story.VShelf())
    lines.insert(lines.end(), shelved.record.trades.begin(), shelved.record.trades.end());
  lines.insert(lines.end(), story.VTradesCarried().begin(), story.VTradesCarried().end());
  return lines;
}

// A commit none of them speaks of waits this long for our V's record.
constexpr std::uint64_t kSettleWaitUs = 60'000'000;

// Which side of a commit is ours: by the player we are, or were as we
// agreed (our session may have ended since).
bool FirstIsOurs(const proto::TradeCommit &commit) {
  const auto &seat = TheTable().seat;
  const auto you =
      seat.Holding() && seat.Held().id == commit.id ? seat.Held().player : Runtime::Get().You();
  return commit.first.player == you;
}

// 0 our side, 1 theirs, 2 what the last commit has us give, 3 take, 4 what
// we hold out of our inventory for the table (the escrow), 5 what was last
// given back to us, 6 what the last commit takes out of our inventory beyond
// what we held (normally nothing), 7 our side of the commit to settle
// (TradeSettling).
const proto::TradeOffer &Side(std::int32_t side) {
  static const proto::TradeOffer none;
  const auto &seat = TheTable().seat;
  switch (side) {
  case 0:
    return seat.Mine();
  case 1:
    return seat.Theirs();
  case 2:
    return seat.Give();
  case 3:
    return seat.Take();
  case 4:
    return seat.Held();
  case 5:
    return seat.Returned();
  case 6:
    return seat.Remove();
  case 7: {
    const auto &settling = TheTable().settling;
    if (settling.Empty())
      return none;
    const auto &commit = settling.First().commit;
    return FirstIsOurs(commit) ? commit.first : commit.second;
  }
  default:
    return none;
  }
}

const proto::TradeItem *ItemOf(std::int32_t side, std::int32_t index) {
  const auto &items = Side(side).items;
  return index >= 0 && static_cast<std::size_t>(index) < items.size() ? &items[index] : nullptr;
}

// TradeSettle, of a trade cut off (Keeper::JudgeHold). By value: it leaves
// the list it waits in.
std::int32_t HoldAgain(Table &table, const proto::TradeCommit commit, proto::PlayerId you,
                       bool ready, bool covers) {
  using Hold = trade::Keeper::Hold;
  const bool hosts = Runtime::Get().ChosenRole() == Config::Role::Host;
  const auto judged = table.keeper.JudgeHold(commit, you, ready, covers, hosts, Lines());
  // (Another table holds our side: once it is done. The host asks again.)
  if (judged == Hold::Wait || (table.seat.Holding() && table.seat.Held().id != commit.id))
    return 0;
  table.settling.DropFirst();
  switch (judged) {
  case Hold::Hold:
    table.done.push_back(table.seat.Hold(commit));
    return 6;
  case Hold::Again:
    TradeLink::Get().Send(trade::Keeper::Answer(commit.id));
    return 2;
  case Hold::Lacks:
  case Hold::NotOurs:
  case Hold::Wait:
    break;
  }
  TradeLink::Get().Send(trade::Keeper::Refuse(commit.id, judged == Hold::Lacks));
  return judged == Hold::Lacks ? 4 : 3;
}

std::int32_t KindOf(trade::Seat::Event::Kind kind) { return static_cast<std::int32_t>(kind) + 1; }
} // namespace

void TradeRecordPosted(std::uint64_t seq) { TheTable().keeper.Posted(seq); }

void TradeRecordWritten(std::uint64_t seq, bool ok) {
  auto &table = TheTable();
  const auto step = table.keeper.Written(seq, ok, table.seat, Lines());
  TradeLink::Get().Send(step.send);
  if (step.unsaid) {
    log::Warn("trade: our agreement could not be kept in our V's record: taken back, not said");
    table.done.push_back(table.seat.Unsay());
  }
}

struct TandemTrade : Red::IScriptable {
  // tandem.ini `trade`.
  static bool TradeEnabled() { return Runtime::Get().config.trade; }

  // ---- our moves ----

  // Ask `player` to trade. False: not now (at a table already, not in a session).
  static bool TradeAsk(std::uint32_t player) {
    const auto said = Seat().Ask(player, net::NowUs());
    TradeLink::Get().Send(said);
    return !said.empty();
  }
  // Answer the request we were asked (accept, or decline).
  static bool TradeAnswer(bool accept) {
    const auto said = Seat().Answer(accept, net::NowUs());
    TradeLink::Get().Send(said);
    return !said.empty();
  }
  // Our side of the table, written whole: Begin, an Item (then its Stats
  // and Parts) for each stack, Send.
  static void TradeOfferBegin(std::int32_t money, std::int32_t asks) {
    auto &table = TheTable();
    table.items.clear();
    table.money =
        static_cast<std::uint32_t>(std::clamp<std::int64_t>(money, 0, proto::kMaxTradeMoney));
    table.asks =
        static_cast<std::uint32_t>(std::clamp<std::int64_t>(asks, 0, proto::kMaxTradeMoney));
  }
  static void TradeOfferItem(Red::TweakDBID record, std::uint32_t seed, std::int32_t quantity) {
    if (quantity > 0)
      TheTable().items.push_back({.item = {.record = record.value,
                                           .seed = seed,
                                           .quantity = static_cast<std::uint32_t>(quantity)}});
  }
  static void TradeOfferStat(std::int32_t stat, float value) {
    auto &items = TheTable().items;
    if (!items.empty() && stat >= 0 && stat <= 0xFFFF &&
        items.back().stats.size() < proto::kMaxTradeStats)
      items.back().stats.push_back({.stat = static_cast<std::uint16_t>(stat), .value = value});
  }
  static void TradeOfferPart(Red::TweakDBID slot, Red::TweakDBID record, std::uint32_t seed) {
    auto &items = TheTable().items;
    if (!items.empty() && items.back().parts.size() < proto::kMaxTradeParts)
      items.back().parts.push_back({.slot = slot.value, .record = record.value, .seed = seed});
  }
  // False: not sent (no open trade, or more than the table holds).
  static bool TradeOfferSend() {
    auto &table = TheTable();
    const auto said = Seat().Offer(std::move(table.items), table.money, table.asks);
    table.items.clear();
    TradeLink::Get().Send(said);
    return !said.empty();
  }
  static bool TradeConfirm() {
    auto &seat = Seat();
    auto said = seat.Confirm();
    if (said.empty())
      return false;
    TradeLink::Get().Send(
        TheTable().keeper.Agree(std::move(said), seat.Held(), seat.Theirs(), Durable(), Lines()));
    return true;
  }
  // Our agreement waits for our V's record to be written: not said yet.
  static bool TradeAgreeing() { return TheTable().keeper.Agreeing(); }
  // That record could not even be posted: the agreement is taken back.
  static void TradeNotWritten() {
    TradeRecordPosted(0);
    TradeRecordWritten(0, false);
  }
  // A commit for which we hold nothing waits (side 7: what it has us give).
  static bool TradeSettling() { return !TheTable().settling.Empty(); }
  // It is judged (trade::Keeper::Judge). `ready`: our V is the one its
  // record says; `covers`: side 7 is all in its inventory. 0 waits on,
  // 1 ours (its events come next), 2 applied before (answered), 3 not ours,
  // 4 ours once, but our side of it is not whole any more, 5 applied, and
  // answered once our V's record says so on the disk, 6 a trade cut off goes
  // on: our side is held for it again (its event 11 comes next; `whole`: side
  // 7 is in our inventory as it was, nothing of it changed since).
  static std::int32_t TradeSettle(bool ready, bool covers, bool whole) {
    auto &table = TheTable();
    if (Runtime::Get().You() == proto::kNoPlayer)
      table.settling.Clear(); // (out of that session: said again in the next)
    if (table.settling.Empty())
      return 0;
    const auto waiting = table.settling.First();
    const auto &commit = waiting.commit;
    const auto you = FirstIsOurs(commit) ? commit.first.player : commit.second.player;
    const bool late = net::NowUs() - waiting.sinceUs >= kSettleWaitUs;
    if (commit.hold && late && !ready) {
      table.settling.DropFirst(); // (asked again)
      return 0;
    }
    if (commit.hold)
      return HoldAgain(table, commit, you, ready, covers && whole);
    const auto judged =
        table.keeper.Judge(commit, table.seat, you, ready, covers, ready ? Lines() : KnownLines());
    using Verdict = trade::Keeper::Verdict;
    // (One that is ours is never refused for our V being slow to be ready.)
    if (judged.wait && (!late || judged.verdict == Verdict::Apply))
      return 0;
    table.settling.DropFirst();
    if (!judged.wait && judged.verdict == Verdict::Apply) {
      table.settled.push_back(commit);
      return 1;
    }
    if (!judged.wait && judged.verdict == Verdict::Again) {
      if (judged.unkept)
        return 5;
      TradeLink::Get().Send(trade::Keeper::Answer(commit.id));
      return 2;
    }
    TradeLink::Get().Send(trade::Keeper::Refuse(commit.id, judged.lacks));
    return judged.lacks ? 4 : 3;
  }
  // The commit of the last event 8 has moved its items: our V's record says
  // so, and is to be written now; the host hears it once it is.
  static void TradeApplied() {
    auto &table = TheTable();
    if (!table.last)
      return;
    const auto commit = *std::exchange(table.last, std::nullopt);
    TradeLink::Get().Send(
        table.keeper.Applied(commit, table.seat.Give().player, Durable(), Lines()));
  }
  // It was one we had left before applying it (nothing was held for it).
  static bool TradeSettled() { return TheTable().settles; }
  static bool TradeWithdraw() {
    const auto said = Seat().Withdraw();
    TradeLink::Get().Send(said);
    return !said.empty();
  }
  // reason: proto::TradeReason (2 cancelled, 4 away, 5 combat, 6 down, 12 off).
  static bool TradeClose(std::int32_t reason) {
    const auto why = reason >= 0 && reason <= static_cast<std::int32_t>(proto::TradeReason::Off)
                         ? static_cast<proto::TradeReason>(reason)
                         : proto::TradeReason::Cancelled;
    const auto said = Seat().Close(why);
    TradeLink::Get().Send(said);
    return !said.empty();
  }

  // Our world goes away (TandemTradeTable.End): an open trade closes and
  // what we held for it stays with the V that held it. True: something was
  // closed or held.
  static bool TradeWorldGone() {
    auto &seat = Seat();
    const bool had = seat.Holding() || seat.Is() != trade::Seat::State::None;
    TheTable().keeper.WorldGone();
    TheTable().settling.Clear();
    TradeLink::Get().Send(seat.Abandon());
    return had;
  }

  // Our session ends, our world staying (TandemTradeTable.End, after the
  // host's words already here are applied): an open trade closes, and the
  // host's word on what we hold can no longer reach us, so it comes back
  // now (side 5), not at the next session's first tick (the table that
  // reads it ends with this session: the V went on without it, saves no
  // longer locked). True: something came back.
  static bool TradeSessionOver() {
    auto &seat = Seat();
    TradeLink::Get().Send(seat.Close(proto::TradeReason::Cancelled));
    seat.SetYou(proto::kNoPlayer);
    const auto heard = seat.Tick(net::NowUs());
    TradeLink::Get().Send(heard.send);
    return std::ranges::any_of(heard.events, [](const trade::Seat::Event &event) {
      return event.kind == trade::Seat::Event::Kind::Returned;
    });
  }

  // ---- what happened ----

  // Since the last call, oldest first. After a commit (kind 8) or a
  // give-back (kind 9) nothing more is returned in the same call: their
  // sides (3 take, 6 remove; 5 given back) are read before the next one can
  // replace them.
  static void LeftOverLoaded(Red::DynArray<std::uint64_t> words) {
    TradeLink::Get().SetLeftOver(std::vector<std::uint64_t>(words.begin(), words.end()));
  }
  static std::uint32_t LeftOverSeq() { return TradeLink::Get().LeftOverSeq(); }
  static Red::DynArray<std::uint64_t> LeftOver() {
    Red::DynArray<std::uint64_t> words;
    for (const auto word : TradeLink::Get().LeftOver())
      words.PushBack(word);
    return words;
  }
  static Red::DynArray<TandemTradeEvent> TradeTakeEvents() {
    Red::DynArray<TandemTradeEvent> out;
    auto &table = TheTable();
    auto &seat = Seat();
    if (table.keeper.Awaits() != 0)
      ReportVRecordWrites();
    for (auto &message : TradeLink::Get().TakeInbound())
      table.inbound.push_back(std::move(message));
    const auto report = [&](const trade::Seat::Heard &heard) {
      TradeLink::Get().Send(heard.send);
      bool commit = false;
      for (const auto &event : heard.events) {
        out.EmplaceBack(TandemTradeEvent{.kind = KindOf(event.kind),
                                         .player = event.with,
                                         .reason = static_cast<std::int32_t>(event.reason)});
        // (A give-back's side 5 is read before another can replace it.)
        commit = commit || event.kind == trade::Seat::Event::Kind::Commit ||
                 event.kind == trade::Seat::Event::Kind::Held ||
                 event.kind == trade::Seat::Event::Kind::Returned;
      }
      return commit;
    };
    // The host's word on our agreement, other than a commit: no line of it.
    // (Given back because the session we agreed in is over is no such word:
    // the host may have committed what never reached us.)
    const auto hears = [&](const proto::Message &message) {
      const bool same = seat.Held().player == Runtime::Get().You();
      const auto heard = seat.On(message, net::NowUs());
      const auto *said = std::get_if<proto::Trade>(&message);
      const auto why = said ? said->reason : proto::TradeReason::None;
      for (const auto &event : heard.events)
        if (same && event.kind == trade::Seat::Event::Kind::Returned)
          table.keeper.TakenBack(seat.Returned().id, Lines(), why);
      return report(heard);
    };
    while (!table.done.empty()) {
      const auto heard = std::move(table.done.front());
      table.done.pop_front();
      if (report(heard))
        return out;
    }
    while (!table.settled.empty()) {
      const auto commit = std::move(table.settled.front());
      table.settled.pop_front();
      table.last = commit;
      table.settles = true;
      if (hears(commit))
        return out;
    }
    while (!table.inbound.empty()) {
      const auto message = std::move(table.inbound.front());
      table.inbound.pop_front();
      if (const auto *commit = std::get_if<proto::TradeCommit>(&message)) {
        if (commit->hold || !seat.Holding() || seat.Held().id != commit->id) {
          // (Said again each second until it is answered.)
          table.settling.Add(*commit, net::NowUs());
          continue;
        }
        table.last = *commit;
        table.settles = false;
      }
      if (hears(message))
        return out;
    }
    report(seat.Tick(net::NowUs()));
    return out;
  }

  // 0 not trading, 1 we asked, 2 we are asked, 3 at the table.
  static std::int32_t TradeState() { return static_cast<std::int32_t>(Seat().Is()); }
  static std::uint32_t TradeWith() { return Seat().With(); }
  static bool TradeWeConfirmed() { return Seat().WeConfirmed(); }
  static bool TradeTheyConfirmed() { return Seat().TheyConfirmed(); }
  // Our side is out of our inventory for the table (side 4), or our
  // withdrawal waits for the host's word: it cannot change now.
  static bool TradeHolding() { return Seat().Holding() || Seat().Withdrawing(); }

  // A side of the table: 0 ours, 1 theirs, 2 what the last commit has us
  // give, 3 what it has us take, 4 held, 5 given back, 6 still to remove.
  static std::int32_t TradeMoney(std::int32_t side) {
    return static_cast<std::int32_t>(Side(side).money);
  }
  static std::int32_t TradeAsks(std::int32_t side) {
    return static_cast<std::int32_t>(Side(side).asks);
  }
  static std::int32_t TradeItemCount(std::int32_t side) {
    return static_cast<std::int32_t>(Side(side).items.size());
  }
  static TandemTradeItem TradeItemAt(std::int32_t side, std::int32_t index) {
    const auto *item = ItemOf(side, index);
    if (!item)
      return {};
    // What the partner offers, if our game lacks it (a mod): none, and
    // Trade.reds refuses the trade, so nothing changes hands.
    const bool theirs = side == 1 || side == 3;
    const auto record = theirs ? ModRecords::Get().Resolve(mods::Kind::Item, item->item.record, {},
                                                           Side(side).player)
                               : item->item.record;
    return {.record = Red::TweakDBID(record),
            .seed = item->item.seed,
            .quantity = static_cast<std::int32_t>(item->item.quantity),
            .stats = static_cast<std::int32_t>(item->stats.size()),
            .parts = static_cast<std::int32_t>(item->parts.size())};
  }
  static TandemTradeStat TradeStatAt(std::int32_t side, std::int32_t index, std::int32_t stat) {
    const auto *item = ItemOf(side, index);
    if (!item || stat < 0 || static_cast<std::size_t>(stat) >= item->stats.size())
      return {};
    return {.stat = item->stats[stat].stat, .value = item->stats[stat].value};
  }
  static TandemTradePart TradePartAt(std::int32_t side, std::int32_t index, std::int32_t part) {
    const auto *item = ItemOf(side, index);
    if (!item || part < 0 || static_cast<std::size_t>(part) >= item->parts.size())
      return {};
    const auto &p = item->parts[part];
    return {.slot = Red::TweakDBID(p.slot), .record = Red::TweakDBID(p.record), .seed = p.seed};
  }

  RTTI_IMPL_TYPEINFO(TandemTrade);
  RTTI_IMPL_ALLOCATOR();
};

// What our side may offer, what a close says (tandem/trade.hpp, its
// doctests in tests/trade_rules_test.cpp; Trade.reds): `TandemTradeRules`.
// Pure: they only convert and call core.
struct TandemTradeRules : Red::IScriptable {
  // A Text.reds key ("" when it can be traded); `type` its gamedataItemType's name.
  static Red::CString WhyNot(bool valid, bool preview, bool money, bool questTag,
                             bool unequipBlocked, bool important, bool iconic, bool iconicTag,
                             Red::CString type, bool hiddenTag, bool sellable, bool equipped,
                             bool broken, bool permanentFood) {
    const trade::ItemFacts item{.valid = valid,
                                .preview = preview,
                                .money = money,
                                .questTag = questTag,
                                .unequipBlocked = unequipBlocked,
                                .important = important,
                                .iconic = iconic,
                                .iconicTag = iconicTag,
                                .type = type.c_str(),
                                .hiddenTag = hiddenTag,
                                .sellable = sellable,
                                .equipped = equipped,
                                .broken = broken,
                                .permanentFood = permanentFood};
    return Red::CString(trade::WhyNot(item));
  }
  // trade::SaveAsk: 0 none owed, 1 asked for, 2 locked, 3 too soon.
  static std::int32_t AsksForSave(bool owed, bool locked, float since, bool failed) {
    return static_cast<std::int32_t>(trade::AsksForSave(owed, locked, since, failed));
  }
  // `reason`: proto::TradeReason (TandemTradeEvent's).
  static Red::CString WhyClosed(std::int32_t reason) {
    if (reason < 0 || reason > static_cast<std::int32_t>(proto::TradeReason::Short))
      reason = 0;
    return Red::CString(trade::WhyClosed(static_cast<proto::TradeReason>(reason)));
  }

  RTTI_IMPL_TYPEINFO(TandemTradeRules);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace tandem::plugin

RTTI_DEFINE_CLASS(tandem::plugin::TandemTradeEvent, "TandemTradeEvent", {
  RTTI_PROPERTY(kind);
  RTTI_PROPERTY(player);
  RTTI_PROPERTY(reason);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemTradeItem, "TandemTradeItem", {
  RTTI_PROPERTY(record);
  RTTI_PROPERTY(seed);
  RTTI_PROPERTY(quantity);
  RTTI_PROPERTY(stats);
  RTTI_PROPERTY(parts);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemTradeStat, "TandemTradeStat", {
  RTTI_PROPERTY(stat);
  RTTI_PROPERTY(value);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemTradePart, "TandemTradePart", {
  RTTI_PROPERTY(slot);
  RTTI_PROPERTY(record);
  RTTI_PROPERTY(seed);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemTradeRules, "TandemTradeRules", {
  RTTI_METHOD(WhyNot);
  RTTI_METHOD(AsksForSave);
  RTTI_METHOD(WhyClosed);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemTrade, "TandemTrade", {
  RTTI_METHOD(LeftOverLoaded);
  RTTI_METHOD(LeftOverSeq);
  RTTI_METHOD(LeftOver);
  RTTI_METHOD(TradeEnabled);
  RTTI_METHOD(TradeAsk);
  RTTI_METHOD(TradeAnswer);
  RTTI_METHOD(TradeOfferBegin);
  RTTI_METHOD(TradeOfferItem);
  RTTI_METHOD(TradeOfferStat);
  RTTI_METHOD(TradeOfferPart);
  RTTI_METHOD(TradeOfferSend);
  RTTI_METHOD(TradeConfirm);
  RTTI_METHOD(TradeAgreeing);
  RTTI_METHOD(TradeNotWritten);
  RTTI_METHOD(TradeSettling);
  RTTI_METHOD(TradeSettle);
  RTTI_METHOD(TradeApplied);
  RTTI_METHOD(TradeSettled);
  RTTI_METHOD(TradeWithdraw);
  RTTI_METHOD(TradeClose);
  RTTI_METHOD(TradeWorldGone);
  RTTI_METHOD(TradeSessionOver);
  RTTI_METHOD(TradeTakeEvents);
  RTTI_METHOD(TradeState);
  RTTI_METHOD(TradeWith);
  RTTI_METHOD(TradeWeConfirmed);
  RTTI_METHOD(TradeTheyConfirmed);
  RTTI_METHOD(TradeHolding);
  RTTI_METHOD(TradeMoney);
  RTTI_METHOD(TradeAsks);
  RTTI_METHOD(TradeItemCount);
  RTTI_METHOD(TradeItemAt);
  RTTI_METHOD(TradeStatAt);
  RTTI_METHOD(TradePartAt);
});
