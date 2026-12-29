#pragma once

// A trade over a crash (docs/architecture/trade.md, "A party gone"): what a
// guest's V record says of the trades it agreed to, and the game's side of
// them.
//
// The order that makes it hold, each step on the disk before the next:
//   1. we agree: the record says "held" with both sides of the table, and
//      only then does the host hear it (Agree, Written);
//   2. a commit moves our items and turns the line to "applied" in one write
//      of the record, and only then does the host hear Applied (Applied,
//      Written);
//   3. a commit said again (we left before 2 was on the disk; the host's
//      Table::Back) is judged by that line (Judge): applied, nothing moves;
//      held with the same two sides, and our side still ours, it is applied
//      now; anything else, nothing moves.
// Items and line are one text of one file (vrecord::Record), so no kill
// leaves one without the other.
//
// A V with no record in force (the host's, its own world's) has no line: it
// agrees and answers at once, as before.
// Platform-independent, no clock, no file: tests/trade_keeper_test.cpp plays
// it against a counting model.

#include "tandem/trade.hpp"
#include "tandem/trade_line.hpp"

#include <cstdint>
#include <deque>
#include <set>
#include <vector>

namespace tandem::trade {
// One side of a table: its revision, eddies and items with all they carry
// (not whose, nor the trade's number).
std::uint64_t SideHash(const proto::TradeOffer &side);

// Commits of trades for which we hold nothing (we left before they were
// applied), oldest first, until each is judged (Keeper::Judge). The host says
// one again each second until it is answered, so past kMost a new one is left
// for later: a host of ours has one or two, one a changed game sent without
// end each waited a minute.
class Waiting {
public:
  static constexpr std::size_t kMost = 16;
  struct One {
    proto::TradeCommit commit;
    std::uint64_t sinceUs{};
  };
  // Kept, unless it waits already or there are kMost.
  bool Add(const proto::TradeCommit &commit, std::uint64_t nowUs);
  bool Empty() const { return m_list.empty(); }
  const One &First() const { return m_list.front(); }
  void DropFirst() { m_list.pop_front(); }
  void Clear() { m_list.clear(); }

private:
  std::deque<One> m_list;
};

class Keeper {
public:
  // What our seat's Confirm answered (`said`), its table (`held`: what we
  // hold for it; `theirs`). With a record in force (`durable`) the line is
  // noted and nothing is sent: the game writes the record and says the
  // write's number (Posted), then its end (Written). Else: sent now.
  std::vector<proto::Message> Agree(std::vector<proto::Message> said, const proto::TradeOffer &held,
                                    const proto::TradeOffer &theirs, bool durable, Lines &lines);
  // The record with our last word in it is on its way to the disk as write
  // `seq` (0: it could not be posted).
  void Posted(std::uint64_t seq);
  // Our agreement waits for the disk.
  bool Agreeing() const { return !m_said.empty(); }
  // The number of the write we wait for (0: none).
  std::uint64_t Awaits() const;
  struct Step {
    std::vector<proto::Message> send;
    bool unsaid{}; // the agreement could not be kept: Seat::Unsay
  };
  // Write `seq` (ours, or a newer one: it holds all ours did) is over.
  Step Written(std::uint64_t seq, bool ok, const Seat &seat, Lines &lines);

  // A commit, before our seat hears it.
  enum class Verdict : std::uint8_t {
    Apply,  // ours: the seat hears it, its items move, then Applied()
    Again,  // applied and kept already: only answered (Answer)
    NotOurs // no agreement of this V: nothing moves (Refuse)
  };
  // `ready`: our V is the one its record says (in force, its gains given);
  // before that `lines` is what is known of it so far (the save's, the
  // record in hand), and nothing is decided. Apply and wait: ours, however
  // long our V takes to be ready; NotOurs and wait: it may be.
  // `covers`: our whole side is in its inventory now (asked only of a V that
  // agreed in an earlier run). Wait: ask again.
  struct Judged {
    Verdict verdict{};
    bool wait{};
    bool lacks{};  // NotOurs: it was, but our side is not whole any more
    bool unkept{}; // Again: applied, not on the disk yet: answered then, not now
  };
  Judged Judge(const proto::TradeCommit &commit, const Seat &seat, proto::PlayerId you, bool ready,
               bool covers, const Lines &lines) const;
  // Its items have moved: the line turns to applied. Durable: answered once
  // the record is written (Posted, Written). Else what to send now.
  std::vector<proto::Message> Applied(const proto::TradeCommit &commit, proto::PlayerId you,
                                      bool durable, Lines &lines);
  static proto::Message Answer(proto::TradeId id);
  // `lacks`: it was ours, our side is not whole any more: over for both.
  static proto::Message Refuse(proto::TradeId id, bool lacks = false);

  // A trade cut off before the first party answered, which gave us our side
  // back: the host asks whether it can go on (`commit.hold`). `covers`: our
  // whole side is in our V now, unchanged: never a part of it. `hosts`: our
  // own table asks (the host's V has no lines). Hold: Seat::Hold; Again:
  // applied already (Answer); Lacks, NotOurs: Refuse.
  enum class Hold : std::uint8_t { Wait, Hold, Again, Lacks, NotOurs };
  Hold JudgeHold(const proto::TradeCommit &commit, proto::PlayerId you, bool ready, bool covers,
                 bool hosts, const Lines &lines) const;

  // Our V goes with its world (a save loaded inside the session): the one the
  // record on the disk says comes, and with it that record's lines. What
  // waited for a write of the V before is no longer true of this one.
  void WorldGone();

  // The host's word took our agreement off (Seat::Event::Returned while in
  // the session): its line goes. Our session's own end is no such word: the
  // line stays, the host may have committed what we never heard. Nor is
  // `reason` Gone: the other party may be back, with the trade in its record.
  void TakenBack(proto::TradeId id, Lines &lines,
                 proto::TradeReason reason = proto::TradeReason::None);

private:
  std::vector<proto::Message> m_said; // our agreement, not sent yet
  proto::TradeId m_saidId{};
  std::uint64_t m_saidSeq{};
  bool m_saidPosted{};
  // Applied, not answered yet: until a write that holds them is done.
  std::vector<proto::TradeId> m_toAnswer;
  std::uint64_t m_answerSeq{};
  bool m_answerPosted{};
  // This run of the game: agreed to, and applied.
  std::set<proto::TradeId> m_agreed, m_done;
};
} // namespace tandem::trade
