#include "tandem/trade.hpp"

#include <algorithm>
#include <cstddef>
#include <optional>
#include <span>
#include <utility>

namespace tandem::trade {
namespace {
constexpr std::size_t kOverKept = 256;
} // namespace

bool Valid(const proto::TradeOffer &offer) {
  if (offer.items.size() > proto::kMaxTradeItems || offer.money > proto::kMaxTradeMoney ||
      offer.asks > proto::kMaxTradeMoney)
    return false;
  for (std::size_t i = 0; i < offer.items.size(); ++i) {
    const auto &item = offer.items[i];
    if (item.item.record == 0 || item.item.quantity == 0 ||
        item.stats.size() > proto::kMaxTradeStats || item.parts.size() > proto::kMaxTradeParts)
      return false;
    // One line per stack: the same item twice would be given twice.
    for (std::size_t j = 0; j < i; ++j)
      if (offer.items[j].item.record == item.item.record &&
          offer.items[j].item.seed == item.item.seed)
        return false;
  }
  return true;
}

bool Empty(const proto::TradeOffer &offer) { return offer.items.empty() && offer.money == 0; }

Settled Settle(const proto::TradeOffer &held, const proto::TradeOffer &give) {
  Settled out;
  out.remove = {.id = give.id, .player = give.player};
  out.restore = {.id = held.id, .player = held.player};
  const auto quantityIn = [](const proto::TradeOffer &offer, const proto::TradeItem &item) {
    std::uint32_t quantity = 0;
    for (const auto &other : offer.items)
      if (other.item.record == item.item.record && other.item.seed == item.item.seed)
        quantity += other.item.quantity;
    return quantity;
  };
  // What `from` has more of than `than`, each stack with its own state.
  const auto beyond = [&](const proto::TradeOffer &from, const proto::TradeOffer &than,
                          proto::TradeOffer &into) {
    for (const auto &item : from.items) {
      const auto have = quantityIn(than, item);
      if (item.item.quantity > have) {
        auto extra = item;
        extra.item.quantity = item.item.quantity - have;
        into.items.push_back(std::move(extra));
      }
    }
  };
  beyond(give, held, out.remove);
  beyond(held, give, out.restore);
  out.remove.money = give.money > held.money ? give.money - held.money : 0;
  out.restore.money = held.money > give.money ? held.money - give.money : 0;
  return out;
}

int Table::Side(const Deal &deal, proto::PlayerId player) {
  return deal.party[0] == player ? 0 : deal.party[1] == player ? 1 : -1;
}

Out Table::Say(const Deal &deal, int toSide, proto::TradeVerb verb, proto::TradeReason reason) {
  return {deal.party[toSide], proto::Trade{.id = deal.id,
                                           .from = deal.party[1 - toSide],
                                           .to = deal.party[toSide],
                                           .verb = verb,
                                           .reason = reason}};
}

Out Table::Over(proto::TradeId id, proto::PlayerId to) {
  return {to, proto::Trade{.id = id,
                           .from = proto::kNoPlayer,
                           .to = to,
                           .verb = proto::TradeVerb::Close,
                           .reason = proto::TradeReason::Over}};
}

bool Table::IsOver(proto::TradeId id) const {
  return std::ranges::find(m_over, id) != m_over.end();
}

void Table::Finish(proto::TradeId id) {
  if (m_deals.erase(id) == 0)
    return;
  m_over.push_back(id);
  if (m_over.size() > kOverKept)
    m_over.pop_front();
}

int Table::Deal::Awaited() const {
  if (state != State::Committed)
    return -1;
  const int other = 1 - lead;
  if (off) // the other holds its side again first
    return !applied[other] && Here(other) && (applied[lead] || Here(lead)) ? other : -1;
  if (!applied[lead])
    return Here(lead) ? lead : -1;
  return !applied[other] && Here(other) ? other : -1;
}

void Table::Tell(const Deal &deal, std::vector<Out> &out) {
  if (const int side = deal.Awaited(); side >= 0)
    out.push_back({deal.party[side], proto::TradeCommit{.id = deal.id,
                                                        .first = deal.offers[0],
                                                        .second = deal.offers[1],
                                                        .hold = deal.off}});
}

void Table::CallOff(Deal &deal, std::vector<Out> &out) {
  const int other = 1 - deal.lead;
  if (deal.off || deal.applied[deal.lead])
    return;
  deal.off = true;
  if (deal.party[other] != proto::kNoPlayer)
    out.push_back(Say(deal, other, proto::TradeVerb::Close, proto::TradeReason::Gone));
}

bool Table::Busy(proto::PlayerId player) const {
  for (const auto &[id, deal] : m_deals) {
    const int side = Side(deal, player);
    if (side < 0)
      continue;
    if (deal.state != State::Committed || deal.Awaited() == side)
      return true;
    // Its side is held until the first one's answer.
    if (side != deal.lead && !deal.off && !deal.applied[side] && deal.Here(side))
      return true;
  }
  return false;
}

// The oldest of those only kept for a return go first.
void Table::CapUnsettled() {
  while (true) {
    std::size_t kept = 0;
    const Deal *oldest = nullptr;
    for (const auto &[id, deal] : m_deals) {
      if (deal.state != State::Committed || deal.Awaited() >= 0)
        continue;
      ++kept;
      if (!oldest || deal.sinceUs < oldest->sinceUs)
        oldest = &deal;
    }
    if (kept <= kUnsettledKept)
      return;
    Finish(oldest->id);
  }
}

std::vector<Out> Table::On(proto::PlayerId from, const proto::Trade &trade, std::uint64_t nowUs,
                           const std::set<proto::PlayerId> &present) {
  using proto::TradeReason;
  using proto::TradeVerb;
  std::vector<Out> out;
  const auto refuse = [&](TradeReason reason) {
    out.push_back({from, proto::Trade{.id = trade.id,
                                      .from = trade.to,
                                      .to = from,
                                      .verb = TradeVerb::Close,
                                      .reason = reason}});
  };
  const auto it = m_deals.find(trade.id);

  if (trade.verb == TradeVerb::Request) {
    // Said again (the same trade), or about one that is over: not a new one.
    if (it != m_deals.end() || IsOver(trade.id))
      return out;
    if (proto::TradeAsker(trade.id) != from || trade.to == from || trade.to == proto::kNoPlayer)
      refuse(TradeReason::Invalid);
    else if (!present.contains(trade.to))
      refuse(TradeReason::Gone);
    else if (Busy(from) || Busy(trade.to))
      refuse(TradeReason::Busy);
    else {
      Deal deal{.id = trade.id, .party = {from, trade.to}, .sinceUs = nowUs};
      deal.offers[0] = {.id = trade.id, .player = from};
      deal.offers[1] = {.id = trade.id, .player = trade.to};
      out.push_back(Say(deal, 1, TradeVerb::Request, TradeReason::None));
      m_deals.emplace(trade.id, std::move(deal));
    }
    return out;
  }

  const int side = it == m_deals.end() ? -1 : Side(it->second, from);
  if (side < 0) {
    // No such trade (any more), or not this player's: whoever still thinks
    // it is at that table is told it is over. A close is answered too: the
    // closer may hold its side out of its inventory until the host's word
    // (the seat's escrow). An Applied needs no answer.
    if (trade.verb != TradeVerb::Applied)
      out.push_back(Over(trade.id, from));
    return out;
  }
  auto &deal = it->second;
  const int other = 1 - side;

  switch (trade.verb) {
  case TradeVerb::Request:
    break;
  case TradeVerb::Accept:
    // Only the one asked accepts; again is nothing new.
    if (deal.state == State::Asked && side == 1) {
      deal.state = State::Open;
      deal.sinceUs = nowUs;
      out.push_back(Say(deal, 0, TradeVerb::Accept, TradeReason::None));
    }
    break;
  case TradeVerb::Close: {
    // After the commit there is no way back: the commit reaches it again.
    // Over: the one that came back is not who made it (no line of it in its
    // V's record): kept for a later return under that name.
    // Short: it was, but its side is not whole any more: nothing more moves,
    // for either, and both are told.
    if (deal.state == State::Committed) {
      if (trade.reason == TradeReason::Short && deal.Awaited() == side) {
        if (deal.party[other] != proto::kNoPlayer)
          out.push_back(Say(deal, other, TradeVerb::Close, TradeReason::Short));
        Finish(trade.id);
      } else if (trade.reason == TradeReason::Over && deal.Awaited() == side &&
                 !deal.name[side].empty()) {
        deal.away[side] = true;
        deal.party[side] = proto::kNoPlayer;
        if (side == deal.lead)
          CallOff(deal, out);
        CapUnsettled();
      }
      break;
    }
    auto reason = trade.reason == TradeReason::None || trade.reason == TradeReason::Over
                      ? TradeReason::Cancelled
                      : trade.reason;
    if (deal.state == State::Asked && side == 1 && reason == TradeReason::Cancelled)
      reason = TradeReason::Declined;
    out.push_back(Say(deal, other, TradeVerb::Close, reason));
    // The closer's word back: no commit will come, what it holds is its own.
    out.push_back(Over(trade.id, from));
    Finish(trade.id);
    break;
  }
  case TradeVerb::Confirm: {
    if (deal.off && side != deal.lead && deal.state == State::Committed) {
      // Its side is held again: the first one's turn, or its own.
      deal.off = false;
      deal.sinceUs = deal.resentUs = nowUs;
      if (!deal.applied[deal.lead] && !deal.Here(deal.lead))
        CallOff(deal, out);
      Tell(deal, out);
      break;
    }
    if (deal.state != State::Open || deal.confirmed[side])
      break;
    if (trade.mine != deal.offers[side].revision || trade.theirs != deal.offers[other].revision) {
      // It agreed to something else than what is on the table here (an
      // offer that crossed its confirmation, or was lost): it is told what
      // the table holds, and the other side's offer again if it missed it.
      if (trade.theirs != deal.offers[other].revision && deal.offers[other].revision != 0)
        out.push_back({from, deal.offers[other]});
      out.push_back({from, proto::Trade{.id = deal.id,
                                        .from = from,
                                        .to = from,
                                        .verb = TradeVerb::Withdraw,
                                        .mine = deal.offers[side].revision,
                                        .theirs = deal.offers[other].revision}});
      break;
    }
    deal.confirmed[side] = true;
    deal.sinceUs = nowUs;
    auto told = Say(deal, other, TradeVerb::Confirm, TradeReason::None);
    std::get<proto::Trade>(told.message).mine = trade.mine;
    std::get<proto::Trade>(told.message).theirs = trade.theirs;
    out.push_back(std::move(told));
    if (!deal.confirmed[other])
      break;
    // Both agree to the same table. A sale's price must be met, and there
    // must be something to trade; and the other party (which agreed
    // earlier) must still hear us: a commit lost on a link that went silent
    // would leave it as before and this one done. Else both are asked again.
    const bool unmet = deal.offers[0].asks > deal.offers[1].money ||
                       deal.offers[1].asks > deal.offers[0].money ||
                       (Empty(deal.offers[0]) && Empty(deal.offers[1]));
    if (unmet || !present.contains(deal.party[other])) {
      for (const int s : {0, 1}) {
        deal.confirmed[s] = false;
        out.push_back(
            {deal.party[s], proto::Trade{.id = deal.id,
                                         .from = deal.party[s],
                                         .to = deal.party[s],
                                         .verb = TradeVerb::Withdraw,
                                         .reason = unmet ? TradeReason::Invalid : TradeReason::Gone,
                                         .mine = deal.offers[s].revision,
                                         .theirs = deal.offers[1 - s].revision}});
      }
      break;
    }
    deal.state = State::Committed;
    deal.sinceUs = deal.resentUs = nowUs;
    ++m_committed;
    deal.lead = LeadOf(deal.offers[0]);
    Tell(deal, out);
    break;
  }
  case TradeVerb::Withdraw:
    if (deal.state != State::Open)
      break; // committed: the commit answers it
    if (deal.confirmed[side]) {
      deal.confirmed[side] = false;
      deal.sinceUs = nowUs;
      out.push_back(Say(deal, other, TradeVerb::Withdraw, TradeReason::None));
    }
    // Its word back, whether it still counted or not: its agreement is off
    // here, no commit can come of it (the seat gives back what it held).
    out.push_back({from, proto::Trade{.id = deal.id,
                                      .from = from,
                                      .to = from,
                                      .verb = TradeVerb::Withdraw,
                                      .mine = deal.offers[side].revision,
                                      .theirs = deal.offers[other].revision}});
    break;
  case TradeVerb::Applied:
    // (The second one's, before the first has answered, is about nothing.)
    if (deal.state == State::Committed && !deal.applied[side] &&
        (side == deal.lead || deal.applied[deal.lead])) {
      deal.applied[side] = true;
      deal.sinceUs = deal.resentUs = nowUs;
      if (deal.applied[other])
        Finish(trade.id);
      else
        Tell(deal, out);
    }
    break;
  }
  return out;
}

std::vector<Out> Table::On(proto::PlayerId from, const proto::TradeOffer &offer,
                           std::uint64_t nowUs) {
  std::vector<Out> out;
  const auto it = m_deals.find(offer.id);
  const int side = it == m_deals.end() ? -1 : Side(it->second, from);
  if (side < 0) {
    out.push_back(Over(offer.id, from));
    return out;
  }
  auto &deal = it->second;
  // Only at an open table; an older or repeated revision changes nothing.
  if (deal.state != State::Open || offer.revision <= deal.offers[side].revision)
    return out;
  if (!Valid(offer)) {
    out.push_back(Say(deal, 0, proto::TradeVerb::Close, proto::TradeReason::Invalid));
    out.push_back(Say(deal, 1, proto::TradeVerb::Close, proto::TradeReason::Invalid));
    Finish(offer.id);
    return out;
  }
  deal.offers[side] = offer;
  deal.offers[side].player = from;
  // The table changed: nobody has agreed to this one yet.
  deal.confirmed[0] = deal.confirmed[1] = false;
  deal.sinceUs = nowUs;
  out.push_back({deal.party[1 - side], deal.offers[side]});
  return out;
}

std::vector<Out> Table::Drop(proto::PlayerId player, proto::TradeReason reason,
                             const std::string &name) {
  std::vector<Out> out;
  std::vector<proto::TradeId> finished;
  for (auto &[id, deal] : m_deals) {
    const int side = Side(deal, player);
    if (side < 0)
      continue;
    if (deal.state == State::Committed) {
      // Decided. The first to apply it gone unanswered, it is off for the
      // other. A player that is gone answers once it is back, if it comes back
      // (Back); with no name to know it by, never.
      if (reason != proto::TradeReason::Gone)
        continue;
      const bool named = !name.empty();
      if (!deal.applied[side] && named) {
        deal.away[side] = true;
        deal.name[side] = name;
      }
      if (side == deal.lead && !deal.applied[side]) {
        CallOff(deal, out);
        if (!named)
          finished.push_back(id);
      } else if (!deal.applied[side] && !named) {
        deal.applied[side] = true; // nobody to tell it to
      }
      if (deal.applied[0] && deal.applied[1])
        finished.push_back(id);
      // (Its id may be another player's soon: the other side's, back.)
      deal.party[side] = proto::kNoPlayer;
      continue;
    }
    out.push_back(Say(deal, 1 - side, proto::TradeVerb::Close, reason));
    if (reason != proto::TradeReason::Gone)
      out.push_back(Say(deal, side, proto::TradeVerb::Close, reason));
    finished.push_back(id);
  }
  for (const auto id : finished)
    Finish(id);
  CapUnsettled();
  return out;
}

std::vector<Out> Table::Back(proto::PlayerId player, const std::string &name, std::uint64_t nowUs) {
  std::vector<Out> out;
  if (name.empty())
    return out;
  for (auto &[id, deal] : m_deals) {
    if (deal.state != State::Committed)
      continue;
    for (const int side : {0, 1}) {
      if (!deal.away[side] || deal.party[side] != proto::kNoPlayer || deal.name[side] != name ||
          deal.party[1 - side] == player)
        continue;
      deal.away[side] = false;
      deal.party[side] = player;
      deal.offers[side].player = player;
      // (Nor another's who had that id: each side finds itself by it.)
      if (deal.offers[1 - side].player == player)
        deal.offers[1 - side].player = proto::kNoPlayer;
      deal.sinceUs = deal.resentUs = nowUs;
      Tell(deal, out); // it, or the other one, whose side is held first
      break;           // (one side of a trade is one player's)
    }
  }
  return out;
}

std::vector<Unsettled>
Table::LeftOver(proto::PlayerId host,
                const std::function<std::string(proto::PlayerId)> &nameOf) const {
  std::vector<std::pair<std::uint64_t, Unsettled>> found;
  for (const auto &[id, deal] : m_deals) {
    if (deal.state != State::Committed || (deal.applied[0] && deal.applied[1]))
      continue;
    Unsettled left{.commit = {.id = id, .first = deal.offers[0], .second = deal.offers[1]}};
    bool known = true;
    for (const int side : {0, 1}) {
      auto &offer = side == 0 ? left.commit.first : left.commit.second;
      const bool hosts = offer.player == host;
      if (!hosts)
        offer.player = proto::kNoPlayer;
      left.applied[side] = deal.applied[side];
      if (deal.applied[side])
        continue;
      if (hosts) {
        known = known && deal.off;
        continue;
      }
      left.name[side] =
          deal.party[side] == proto::kNoPlayer ? deal.name[side] : nameOf(deal.party[side]);
      known = known && !left.name[side].empty();
    }
    if (known)
      found.emplace_back(deal.sinceUs, std::move(left));
  }
  std::ranges::stable_sort(found, {}, &std::pair<std::uint64_t, Unsettled>::first);
  std::vector<Unsettled> list;
  const auto from = found.size() > kUnsettledSaved ? found.size() - kUnsettledSaved : 0;
  for (auto i = from; i < found.size(); ++i)
    list.push_back(std::move(found[i].second));
  return list;
}

void Table::Keep(const std::vector<Unsettled> &list) {
  // (Older than any of this session: their place in the list is their time.)
  std::uint64_t order = 0;
  for (const auto &left : list) {
    const auto id = left.commit.id;
    ++order;
    if (m_deals.contains(id) || IsOver(id) || (left.applied[0] && left.applied[1]))
      continue;
    Deal deal{.id = id, .state = State::Committed, .sinceUs = order, .resentUs = order};
    deal.offers[0] = left.commit.first;
    deal.offers[1] = left.commit.second;
    for (const int side : {0, 1}) {
      deal.confirmed[side] = true;
      deal.applied[side] = left.applied[side];
      deal.name[side] = left.name[side];
      // (The host's V is here; its side, not applied, is in its inventory.)
      if (deal.offers[side].player == m_host)
        deal.party[side] = m_host;
      else
        deal.away[side] = !left.applied[side];
    }
    deal.lead = LeadOf(deal.offers[0]);
    const int other = 1 - deal.lead;
    deal.off = !deal.applied[other] && (deal.party[other] == m_host || !deal.applied[deal.lead]);
    m_deals.emplace(id, std::move(deal));
  }
  CapUnsettled();
}

namespace {
// The first word: what these are, and of which protocol.
constexpr std::uint64_t kUnsettledMark = 0x54524C46ull << 32 | proto::kProtocolVersion;

void PutBytes(std::vector<std::uint64_t> &words, std::span<const std::byte> bytes) {
  words.push_back(bytes.size());
  for (std::size_t i = 0; i < bytes.size(); i += 8) {
    std::uint64_t word = 0;
    for (std::size_t j = 0; j < 8 && i + j < bytes.size(); ++j)
      word |= std::to_integer<std::uint64_t>(bytes[i + j]) << (8 * j);
    words.push_back(word);
  }
}

std::optional<std::vector<std::byte>> TakeBytes(std::span<const std::uint64_t> &words) {
  if (words.empty() || words[0] > (words.size() - 1) * 8)
    return std::nullopt;
  std::vector<std::byte> bytes(static_cast<std::size_t>(words[0]));
  for (std::size_t i = 0; i < bytes.size(); ++i)
    bytes[i] = static_cast<std::byte>(words[1 + i / 8] >> (8 * (i % 8)) & 0xFF);
  words = words.subspan(1 + (bytes.size() + 7) / 8);
  return bytes;
}
} // namespace

std::vector<std::uint64_t> PackedUnsettled(const std::vector<Unsettled> &list,
                                           proto::PlayerId host) {
  std::vector<std::uint64_t> words;
  if (list.empty())
    return words;
  words.push_back(kUnsettledMark);
  for (const auto &left : list) {
    words.push_back(std::uint64_t{left.applied[0]} | std::uint64_t{left.applied[1]} << 1 |
                    std::uint64_t{left.commit.first.player == host} << 2 |
                    std::uint64_t{left.commit.second.player == host} << 3);
    for (const auto &name : left.name)
      PutBytes(words, std::as_bytes(std::span(name)));
    PutBytes(words, proto::Encode(proto::Message(left.commit)));
  }
  return words;
}

std::vector<Unsettled> UnpackedUnsettled(const std::vector<std::uint64_t> &words,
                                         proto::PlayerId host) {
  std::vector<Unsettled> list;
  if (words.empty() || words[0] != kUnsettledMark)
    return list;
  std::span<const std::uint64_t> rest(words);
  rest = rest.subspan(1);
  while (!rest.empty() && list.size() < kUnsettledSaved) {
    const auto flags = rest[0];
    rest = rest.subspan(1);
    Unsettled left;
    for (auto &name : left.name) {
      const auto bytes = TakeBytes(rest);
      if (!bytes)
        return list;
      for (const auto b : *bytes)
        name.push_back(static_cast<char>(b));
    }
    const auto bytes = TakeBytes(rest);
    if (!bytes)
      return list;
    const auto message = proto::Decode(*bytes);
    const auto *commit = message ? std::get_if<proto::TradeCommit>(&*message) : nullptr;
    if (!commit)
      return list;
    left.commit = *commit;
    left.commit.first.player = flags >> 2 & 1 ? host : proto::kNoPlayer;
    left.commit.second.player = flags >> 3 & 1 ? host : proto::kNoPlayer;
    bool whole = Valid(left.commit.first) && Valid(left.commit.second);
    for (const int side : {0, 1}) {
      left.applied[side] = (flags >> side & 1) != 0;
      whole = whole &&
              (left.applied[side] || (flags >> (2 + side) & 1) != 0 || !left.name[side].empty());
    }
    if (whole)
      list.push_back(std::move(left));
  }
  return list;
}

std::vector<Out> Table::Tick(std::uint64_t nowUs) {
  std::vector<Out> out;
  std::vector<proto::TradeId> finished;
  for (auto &[id, deal] : m_deals) {
    const auto age = nowUs - deal.sinceUs;
    if (deal.state == State::Committed) {
      const int side = deal.Awaited();
      if (side < 0)
        continue; // kept for a return
      if (age >= kCommitGiveUpUs) {
        // Told for a minute: its game is not listening. Its Applied still
        // counts, and it is told again if it leaves and comes back.
        deal.away[side] = true;
        if (side == deal.lead)
          CallOff(deal, out);
      } else if (nowUs - deal.resentUs >= kResendUs) {
        deal.resentUs = nowUs;
        Tell(deal, out);
      }
      continue;
    }
    const bool lapsed = deal.state == State::Asked && age >= kRequestLapseUs;
    const bool idle = deal.state == State::Open && age >= kIdleUs;
    if (!lapsed && !idle)
      continue;
    const auto reason = lapsed ? proto::TradeReason::Lapsed : proto::TradeReason::Idle;
    out.push_back(Say(deal, 0, proto::TradeVerb::Close, reason));
    out.push_back(Say(deal, 1, proto::TradeVerb::Close, reason));
    finished.push_back(id);
  }
  for (const auto id : finished)
    Finish(id);
  return out;
}
} // namespace tandem::trade

// ---- a game's seat ----

namespace tandem::trade {
void Seat::Leave() {
  m_state = State::None;
  m_id = 0;
  m_with = proto::kNoPlayer;
  m_mine = m_theirs = {};
  m_weConfirmed = m_theyConfirmed = false;
  m_staleDue = false;
  // (A withdrawal of what we still hold waits for the host's word on it.)
  if (!Holding())
    m_withdrawing = false;
}

void Seat::SetYou(proto::PlayerId you) {
  if (you == m_you)
    return;
  m_you = you;
  Leave();
  // Out of that session: no host's word will come about what we hold. It
  // comes back (reported by the next On or Tick).
  m_withdrawing = false;
  if (Holding())
    m_returnDue = true;
}

void Seat::GiveBack(Heard &heard, proto::TradeId id, bool answered) {
  if (!Holding() || (id != 0 && id != m_held.id))
    return;
  m_returned = std::exchange(m_held, {});
  if (answered)
    m_withdrawing = false;
  heard.events.push_back({Event::Kind::Returned, m_returned.player, proto::TradeReason::None});
}

proto::Trade Seat::NotThere(proto::TradeId id, proto::PlayerId to) const {
  return {.id = id,
          .from = m_you,
          .to = to,
          .verb = proto::TradeVerb::Close,
          .reason = proto::TradeReason::Cancelled};
}

proto::Trade Seat::Say(proto::TradeVerb verb, proto::TradeReason reason) const {
  return {.id = m_id, .from = m_you, .to = m_with, .verb = verb, .reason = reason};
}

std::vector<proto::Message> Seat::Ask(proto::PlayerId to, std::uint64_t nowUs) {
  if (m_state != State::None || m_you == proto::kNoPlayer || to == m_you || to == proto::kNoPlayer)
    return {};
  m_state = State::Asking;
  m_id = proto::MakeTradeId(m_you, ++m_count);
  m_with = to;
  m_sinceUs = nowUs;
  return {Say(proto::TradeVerb::Request)};
}

std::vector<proto::Message> Seat::Answer(bool accept, std::uint64_t nowUs) {
  if (m_state != State::Asked)
    return {};
  if (!accept) {
    const auto no = Say(proto::TradeVerb::Close, proto::TradeReason::Declined);
    Leave();
    return {no};
  }
  m_state = State::Open;
  m_sinceUs = nowUs;
  m_mine = {.id = m_id, .player = m_you};
  m_theirs = {.id = m_id, .player = m_with};
  return {Say(proto::TradeVerb::Accept)};
}

std::vector<proto::Message> Seat::Offer(std::vector<proto::TradeItem> items, std::uint32_t money,
                                        std::uint32_t asks) {
  // Agreed, or our withdrawal not yet answered: our side is held as it is.
  if (m_state != State::Open || Holding() || m_withdrawing)
    return {};
  proto::TradeOffer offer{.id = m_id,
                          .player = m_you,
                          .revision = m_mine.revision + 1,
                          .money = money,
                          .asks = asks,
                          .items = std::move(items)};
  if (!Valid(offer))
    return {};
  m_mine = std::move(offer);
  // A changed table is one nobody agreed to.
  m_weConfirmed = m_theyConfirmed = false;
  return {m_mine};
}

std::vector<proto::Message> Seat::Confirm() {
  // One agreement at a time: what we hold for the last one comes back
  // first (the host's word on it).
  if (m_state != State::Open || m_weConfirmed || Holding() || m_withdrawing)
    return {};
  m_weConfirmed = true;
  // The game takes it out of its inventory now (Held).
  m_held = m_mine;
  m_held.id = m_id;
  m_held.player = m_you;
  auto yes = Say(proto::TradeVerb::Confirm);
  yes.mine = m_mine.revision;
  yes.theirs = m_theirs.revision;
  return {yes};
}

std::vector<proto::Message> Seat::Withdraw() {
  if (m_state != State::Open || !m_weConfirmed)
    return {};
  m_weConfirmed = false;
  // What we hold stays out until the host's word: our withdrawal may cross
  // its commit.
  m_withdrawing = true;
  return {Say(proto::TradeVerb::Withdraw)};
}

Seat::Heard Seat::Unsay() {
  Heard heard;
  if (!m_weConfirmed)
    return heard;
  m_weConfirmed = false;
  GiveBack(heard, m_id);
  heard.events.push_back({Event::Kind::Unsaid, m_with, proto::TradeReason::None});
  return heard;
}

std::vector<proto::Message> Seat::Close(proto::TradeReason reason) {
  if (m_state == State::None)
    return {};
  const auto bye = Say(proto::TradeVerb::Close, reason);
  Leave();
  return {bye};
}

std::vector<proto::Message> Seat::Abandon() {
  auto bye = Close(proto::TradeReason::Away);
  m_held = {};
  m_withdrawing = false;
  m_returnDue = false;
  return bye;
}

Seat::Heard Seat::On(const proto::Message &message, std::uint64_t nowUs) {
  using Kind = Event::Kind;
  Heard heard;
  // Their offer came again just before: this is the host's answer to a
  // confirmation of ours that offer crossed (only that message).
  const bool stale = std::exchange(m_staleDue, false);
  const auto *commit = std::get_if<proto::TradeCommit>(&message);
  // A commit for what we hold came while we were in its session (the
  // endpoint let it through then): it is applied with what we hold, even
  // if our session has ended since. Nothing of it comes back.
  const bool heldFor = commit && Holding() && m_held.id == commit->id;
  if (heldFor)
    m_returnDue = false;
  if (std::exchange(m_returnDue, false))
    GiveBack(heard, 0);
  if (commit) {
    // Decided, whatever we think of the table by now: it is applied. Ours
    // by the player we held it as (our session may have ended since).
    const auto me = heldFor ? m_held.player : m_you;
    const bool first = commit->first.player == me;
    if (!first && commit->second.player != me)
      return heard; // not ours
    m_give = first ? commit->first : commit->second;
    m_take = first ? commit->second : commit->first;
    // What we held for it is what it gives (Settle: nothing left over); a
    // commit we hold nothing for (our world went away between, an old
    // self's) takes its side out of our inventory now.
    const proto::TradeOffer none{};
    auto settled = Settle(heldFor ? m_held : none, m_give);
    m_remove = std::move(settled.remove);
    if (heldFor) {
      m_held = {};
      m_withdrawing = false;
      if (!Empty(settled.restore)) {
        m_returned = std::move(settled.restore);
        heard.events.push_back({Kind::Returned, m_you, proto::TradeReason::None});
      }
    }
    heard.events.push_back({Kind::Commit, m_take.player, proto::TradeReason::None});
    if (commit->id == m_id)
      Leave();
    return heard;
  }
  if (const auto *offer = std::get_if<proto::TradeOffer>(&message)) {
    if (offer->id != m_id || m_state == State::None) {
      heard.send.push_back(NotThere(offer->id, offer->player));
      return heard;
    }
    if (m_state != State::Open || offer->player != m_with || offer->revision <= m_theirs.revision) {
      // The one we have, again: the host tells a confirmation of ours that
      // named an older one what the table holds, then answers it (next).
      if (m_state == State::Open && offer->player == m_with && offer->revision != 0 &&
          offer->revision == m_theirs.revision)
        m_staleDue = true;
      return heard;
    }
    m_theirs = *offer;
    m_weConfirmed = m_theyConfirmed = false;
    // The host passes an offer on only at an open table, both agreements
    // off: ours can no longer be committed. A withdrawal of ours on its way
    // still waits for its answer (no new agreement can cross it).
    GiveBack(heard, offer->id, false);
    heard.events.push_back({Kind::Offer, m_with, proto::TradeReason::None});
    return heard;
  }
  const auto *trade = std::get_if<proto::Trade>(&message);
  if (!trade)
    return heard;
  // The host's word that our agreement is off (a close, the trade over, or
  // its Withdraw to us of ours): what we held for it comes back. Only the
  // host says those to us (a partner's withdrawal names the partner). Not
  // its answer to a confirmation their offer crossed (`stale`): that
  // agreement's hold came back with the offer; what we hold now is for a
  // newer one, which the host counts.
  // (Such an answer says no reason; a reset of both agreements says why.)
  const bool olderAnswer = stale && trade->verb == proto::TradeVerb::Withdraw &&
                           trade->from == m_you && trade->reason == proto::TradeReason::None;
  if (!olderAnswer && (trade->verb == proto::TradeVerb::Close ||
                       (trade->verb == proto::TradeVerb::Withdraw && trade->from == m_you))) {
    if (trade->id == m_id || (Holding() && trade->id == m_held.id))
      m_withdrawing = false;
    GiveBack(heard, trade->id);
  }
  if (trade->verb == proto::TradeVerb::Request) {
    if (trade->id == m_id && m_state != State::None)
      return heard; // said again
    if (m_state != State::None) {
      // At another table: this one is refused, ours goes on.
      heard.send.push_back(proto::Trade{.id = trade->id,
                                        .from = m_you,
                                        .to = trade->from,
                                        .verb = proto::TradeVerb::Close,
                                        .reason = proto::TradeReason::Busy});
      return heard;
    }
    m_state = State::Asked;
    m_id = trade->id;
    m_with = trade->from;
    m_sinceUs = nowUs;
    heard.events.push_back({Kind::Asked, m_with, proto::TradeReason::None});
    return heard;
  }
  if (trade->verb == proto::TradeVerb::Close && trade->reason == proto::TradeReason::Short &&
      (trade->id != m_id || m_state == State::None)) {
    heard.events.push_back({Kind::Short, trade->from, trade->reason});
    return heard;
  }
  if (trade->id != m_id || m_state == State::None) {
    // About a trade we are not in (any more): if the other side still is
    // (our close was lost), it is told, through the host.
    if (trade->verb != proto::TradeVerb::Close && trade->from != m_you &&
        trade->from != proto::kNoPlayer)
      heard.send.push_back(NotThere(trade->id, trade->from));
    return heard;
  }
  switch (trade->verb) {
  case proto::TradeVerb::Accept:
    if (m_state == State::Asking) {
      m_state = State::Open;
      m_sinceUs = nowUs;
      m_mine = {.id = m_id, .player = m_you};
      m_theirs = {.id = m_id, .player = m_with};
      heard.events.push_back({Kind::Opened, m_with, proto::TradeReason::None});
    }
    break;
  case proto::TradeVerb::Close: {
    const auto with = m_with;
    Leave();
    heard.events.push_back({Kind::Closed, with, trade->reason});
    break;
  }
  case proto::TradeVerb::Confirm:
    // Their agreement counts for the table as we have it too.
    if (m_state == State::Open && trade->from == m_with && !m_theyConfirmed &&
        trade->mine == m_theirs.revision && trade->theirs == m_mine.revision) {
      m_theyConfirmed = true;
      heard.events.push_back({Kind::Confirmed, m_with, proto::TradeReason::None});
    }
    break;
  case proto::TradeVerb::Withdraw:
    if (m_state != State::Open)
      break;
    if (trade->from == m_you) {
      // The host's word on our own confirmation: it did not count. If it
      // has another offer of ours than we do, ours is sent again. (One it
      // answers late, an older one than we hold for: the newer stands.)
      if (trade->mine != m_mine.revision) {
        ++m_mine.revision;
        heard.send.push_back(m_mine);
      }
      if (olderAnswer && Holding())
        break;
      m_weConfirmed = false;
      // (Both agreements are off: the price unmet, or our partner silent.)
      if (trade->reason == proto::TradeReason::Invalid || trade->reason == proto::TradeReason::Gone)
        m_theyConfirmed = false;
      heard.events.push_back({Kind::Unconfirmed, m_with, trade->reason});
    } else if (m_theyConfirmed) {
      m_theyConfirmed = false;
      heard.events.push_back({Kind::Withdrawn, m_with, proto::TradeReason::None});
    }
    break;
  case proto::TradeVerb::Request:
  case proto::TradeVerb::Applied:
    break;
  }
  return heard;
}

Seat::Heard Seat::Hold(const proto::TradeCommit &commit) {
  Heard heard;
  const bool first = commit.first.player == m_you;
  if (m_you == proto::kNoPlayer || (!first && commit.second.player != m_you) ||
      (Holding() && m_held.id != commit.id))
    return heard;
  const auto &mine = first ? commit.first : commit.second;
  const auto &theirs = first ? commit.second : commit.first;
  if (!Holding()) {
    m_held = mine;
    heard.events.push_back({Event::Kind::Held, theirs.player, proto::TradeReason::None});
  }
  heard.send.push_back(proto::Trade{.id = commit.id,
                                    .from = m_you,
                                    .to = theirs.player,
                                    .verb = proto::TradeVerb::Confirm,
                                    .mine = mine.revision,
                                    .theirs = theirs.revision});
  return heard;
}

Seat::Heard Seat::Tick(std::uint64_t nowUs) {
  Heard heard;
  if (std::exchange(m_returnDue, false))
    GiveBack(heard, 0);
  // The host closes a request after kRequestLapseUs; this is for its word
  // getting lost.
  if ((m_state == State::Asking || m_state == State::Asked) &&
      nowUs - m_sinceUs >= kRequestLapseUs + 2'000'000) {
    heard.send.push_back(Say(proto::TradeVerb::Close, proto::TradeReason::Lapsed));
    const auto with = m_with;
    Leave();
    heard.events.push_back({Event::Kind::Closed, with, proto::TradeReason::Lapsed});
  }
  return heard;
}
} // namespace tandem::trade
