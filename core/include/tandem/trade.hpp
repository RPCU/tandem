#pragma once

// Trade between two players (docs/architecture/trade.md): the host's side.
//
// Inventories are each player's own (the authority table), so a trade is a
// promise both games keep: the host only arbitrates. One player asks, the
// other accepts; each sends its side of the table (TradeOffer, whole, with a
// revision) as it changes; each confirms the pair of revisions it sees; when
// both confirmations name the current pair the host commits (TradeCommit to
// both, with both offers) and each game gives what its offer says and takes
// what the other's says.
//
// What holds, whatever is lost, repeated or late:
//   - nothing changes hands before the commit: any close leaves both
//     inventories as they were;
//   - a commit is decided once, on two offers both parties confirmed
//     unchanged;
//   - it is applied by one party after the other: the guest first (of two,
//     the one who asked), which keeps it in its V's record before it answers;
//     the other, its side still held, only at that answer. The first one gone
//     before it answered, the trade is off and the other's side goes back to
//     it: whoever never comes back leaves nothing half done. If the first one
//     comes back, its record may hold the trade: the other takes its side out
//     again (all of it, or none: Short), and the commit is said again;
//   - the commit is sent again until its party answers Applied, and a game
//     applies a trade id once (Endpoint keeps the ids);
//   - a message about a trade the host no longer has is answered Close
//     (Over), a stale confirmation with the offer it missed, so both games
//     end up on the host's view.
// Platform-independent and without a clock or a socket of its own: the
// endpoint feeds it and sends what it returns; the tests drive it directly.

#include "tandem/protocol.hpp"

#include <cstdint>
#include <deque>
#include <functional>
#include <map>
#include <set>
#include <string>
#include <string_view>
#include <vector>

namespace tandem::trade {
inline constexpr std::uint64_t kRequestLapseUs = 15'000'000; // an unanswered request
inline constexpr std::uint64_t kIdleUs = 300'000'000;        // an open trade nobody touches
inline constexpr std::uint64_t kResendUs = 1'000'000;        // a commit not yet applied
inline constexpr std::uint64_t kCommitGiveUpUs = 60'000'000; // ...and never answered
inline constexpr std::size_t kUnsettledKept = 32;            // ...kept for a return, at most
// A guest whose link said nothing for this long (its pings: 4 of them) is
// not committed to: a commit it might not hear would leave it as before and
// the other side done (trade.md, "A party gone"). The endpoint's `present`.
inline constexpr std::uint64_t kLiveUs = 2'000'000;

// An offer the host passes on: within the limits, every stack with a
// quantity, none listed twice.
bool Valid(const proto::TradeOffer &offer);
// Nothing on the table: no item, no eddies.
bool Empty(const proto::TradeOffer &offer);

// A commit against what our game holds out of its inventory for it (the
// escrow, taken when we agreed): what still has to leave our inventory
// (the commit gives more than we hold) and what goes back into it (we hold
// more than it gives). Both empty when the commit gives exactly what we
// hold, which is what the seat makes sure of; stacks by record and seed.
struct Settled {
  proto::TradeOffer remove;
  proto::TradeOffer restore;
};
Settled Settle(const proto::TradeOffer &held, const proto::TradeOffer &give);

// A committed trade a side has not answered yet, as the host's own save keeps
// it (trade.md, "Another evening"): that side's game ended in that moment,
// and only the host can say the commit again. `applied`: that side is done;
// else `name`: the seat it is said to at its return (Table::Back). A side's
// player is the host's id or none (ids are a session's).
struct Unsettled {
  proto::TradeCommit commit;
  bool applied[2]{};
  std::string name[2];
  friend bool operator==(const Unsettled &, const Unsettled &) = default;
};
inline constexpr std::size_t kUnsettledSaved = 8; // the newest
// As the save's words (TandemStorySystem's persistent field): of this very
// protocol version, or nothing (what a commit holds may have changed).
std::vector<std::uint64_t> PackedUnsettled(const std::vector<Unsettled> &list,
                                           proto::PlayerId host);
std::vector<Unsettled> UnpackedUnsettled(const std::vector<std::uint64_t> &words,
                                         proto::PlayerId host);

// A message for a player (the host's own included).
struct Out {
  proto::PlayerId to{};
  proto::Message message;
};

class Table {
public:
  // `host`: its own V's id, the one whose answer cannot be lost.
  explicit Table(proto::PlayerId host = 1) : m_host(host) {}
  // What a player says (`from`: who the connection says it is). `present`:
  // the players in the session whose link is alive now (kLiveUs): asked to
  // trade, and committed to, only if there.
  std::vector<Out> On(proto::PlayerId from, const proto::Trade &trade, std::uint64_t nowUs,
                      const std::set<proto::PlayerId> &present);
  std::vector<Out> On(proto::PlayerId from, const proto::TradeOffer &offer, std::uint64_t nowUs);
  // A player can no longer trade: it left or vanished (Gone), went down
  // (Down), or its world was rebuilt around it (Away). Its trades close;
  // one already committed is off if the first to apply it goes unanswered
  // (Gone, to the other); else it stands.
  // `name` (Gone: the name it asked for, "" not known): a committed trade
  // whose side of it did not answer Applied is kept for its return (Back).
  std::vector<Out> Drop(proto::PlayerId player, proto::TradeReason reason,
                        const std::string &name = {});
  // A player that left comes back under the name it had, maybe with another
  // id: the commits it never answered, said again. Its game knows by its V's
  // record whether they are its V's to apply (trade_keeper.hpp).
  std::vector<Out> Back(proto::PlayerId player, const std::string &name, std::uint64_t nowUs);
  // The committed trades a side has yet to answer, oldest first, the newest
  // kUnsettledSaved. `nameOf`: the seat of a player that is still here (""
  // when its game would not know its trades again). One whose side `host`
  // holds out of its V now is none (and no save is made meanwhile).
  std::vector<Unsettled> LeftOver(proto::PlayerId host,
                                  const std::function<std::string(proto::PlayerId)> &nameOf) const;
  // Those of a session before this one, from the host's save: kept for that
  // side's return, as if it had left just now. One known here, or over, is not
  // taken again.
  void Keep(const std::vector<Unsettled> &list);
  // Requests that lapsed, trades left open too long, commits to send again.
  std::vector<Out> Tick(std::uint64_t nowUs);

  // In a trade: asked, asking, at the table, or with a commit to apply.
  bool Busy(proto::PlayerId player) const;
  std::size_t Count() const { return m_deals.size(); }
  std::size_t Committed() const { return m_committed; }

private:
  enum class State : std::uint8_t { Asked, Open, Committed };
  struct Deal {
    proto::TradeId id{};
    proto::PlayerId party[2]{}; // [0] asked [1]
    State state{State::Asked};
    std::uint64_t sinceUs{}; // asked, last touched, or committed
    std::uint64_t resentUs{};
    proto::TradeOffer offers[2];
    bool confirmed[2]{};
    bool applied[2]{};
    // Committed: who applies it first (0 or 1), and whether it is off for the
    // other one, whose side is in its own inventory again.
    int lead{};
    bool off{};
    // Committed, a side that will not answer now: left, under this name
    // (its party 0 until Back), or told for kCommitGiveUpUs unanswered.
    bool away[2]{};
    std::string name[2];
    bool Here(int side) const { return party[side] != proto::kNoPlayer && !away[side]; }
    // Whose word is waited for (-1: nobody's, it is only kept).
    int Awaited() const;
  };
  proto::PlayerId m_host;
  std::map<proto::TradeId, Deal> m_deals;
  // Trades that are over: a request that names one again is not a new one.
  std::deque<proto::TradeId> m_over;
  std::size_t m_committed{};

  static int Side(const Deal &deal, proto::PlayerId player);
  int LeadOf(const proto::TradeOffer &first) const { return first.player == m_host ? 1 : 0; }
  // What the one waited for is told (now, or again).
  static void Tell(const Deal &deal, std::vector<Out> &out);
  // The first to apply it is gone or silent: the other has its side back.
  static void CallOff(Deal &deal, std::vector<Out> &out);
  void Finish(proto::TradeId id);
  void CapUnsettled();
  bool IsOver(proto::TradeId id) const;
  static Out Say(const Deal &deal, int toSide, proto::TradeVerb verb, proto::TradeReason reason);
  static Out Over(proto::TradeId id, proto::PlayerId to);
};
} // namespace tandem::trade

namespace tandem::trade {
// One game's seat at the table: what its player does becomes messages for
// the host, what the host says becomes events for the game. The plugin
// keeps one for the scripts, the mock player one for its options, and the
// tests one per player: all three follow the same rules, and a game that
// missed a message ends up on the host's view (a confirmation that did not
// count sends our offer again; a trade the host no longer has closes).
//
// The escrow: when we agree, our side leaves our inventory (Held: the game
// takes it out as Confirm succeeds) and stays out until the host's word on
// that agreement: a commit gives it (nothing more is taken), anything else
// gives it back (Returned): the host had it off (a changed table, a price
// not met, a stale confirmation, our withdrawal acknowledged), the trade
// closed or is over, or our session ended. While we hold, our side cannot
// change and we cannot agree again, so whatever the host commits is what
// we hold: nothing removed between agreeing and the commit can be given.
class Seat {
public:
  enum class State : std::uint8_t {
    None,   // not trading
    Asking, // we asked someone, no answer yet
    Asked,  // someone asked us
    Open,   // at the table
  };
  struct Event {
    enum class Kind : std::uint8_t {
      Asked,       // `with` asks us to trade
      Opened,      // the trade is open (they accepted, or we did)
      Offer,       // their side of the table changed
      Confirmed,   // they agree to the table as it is
      Withdrawn,   // they no longer do
      Unconfirmed, // our own agreement did not count (reason Invalid: the
                   // price is not met, or the table is empty)
      Closed,      // over, nothing changed hands (reason)
      Commit,      // decided: take `Take()` now; what we held is given, and
                   // `Remove()` (normally nothing) leaves our inventory
      Returned,    // what we held goes back into our inventory: `Returned()`
      Unsaid,      // our own agreement never left our game (Unsay)
      Held,        // a trade cut off goes on: `Held()` leaves our inventory
                   // again, until the host's word (Hold)
      Short,       // `with` no longer has its side of a trade cut off, or we:
                   // nothing more changes hands
    };
    Kind kind{};
    proto::PlayerId with{};
    proto::TradeReason reason{};
  };
  struct Heard {
    std::vector<Event> events;
    std::vector<proto::Message> send;
  };

  // Our player id in the session (0: not in one; whatever was open is gone).
  void SetYou(proto::PlayerId you);
  // Where our trade ids start counting. A game back from a crash keeps its
  // player id (a takeover), and its ids counted from 1 again were those of
  // its old game's deals: the host's table ignored them as over, and a
  // partner that had applied one never applied the new commit (pass 6).
  // The plugin starts each process somewhere else (a random start).
  void StartCountAt(std::uint32_t count) { m_count = count; }

  // Our moves. Each returns what to send to the host (nothing: not now).
  std::vector<proto::Message> Ask(proto::PlayerId to, std::uint64_t nowUs);
  std::vector<proto::Message> Answer(bool accept, std::uint64_t nowUs);
  std::vector<proto::Message> Offer(std::vector<proto::TradeItem> items, std::uint32_t money,
                                    std::uint32_t asks);
  std::vector<proto::Message> Confirm();
  std::vector<proto::Message> Withdraw();
  // Our agreement is off before the host heard it (it could not be kept on
  // our disk first: Keeper): what we held comes back, nothing is said.
  Heard Unsay();
  std::vector<proto::Message> Close(proto::TradeReason reason);
  // The host's commit with `hold`, judged ours and all there (Keeper::
  // JudgeHold): our side is held for it again (event Held), said with our
  // Confirm. Nothing while we hold for another table: asked again.
  Heard Hold(const proto::TradeCommit &commit);
  // Our world goes away with our V (a load, the game quitting): what is open
  // closes (Away), and what we held is not given back (it went with the V
  // that held it: a guest's record keeps it). Answers what to send.
  std::vector<proto::Message> Abandon();

  // What the host says (a Trade, a TradeOffer, or a TradeCommit the
  // endpoint let through: it comes once per trade).
  Heard On(const proto::Message &message, std::uint64_t nowUs);
  // A request nobody answered, should the host's word on it be lost.
  Heard Tick(std::uint64_t nowUs);

  State Is() const { return m_state; }
  proto::TradeId Id() const { return m_id; }
  proto::PlayerId With() const { return m_with; }
  const proto::TradeOffer &Mine() const { return m_mine; }
  const proto::TradeOffer &Theirs() const { return m_theirs; }
  bool WeConfirmed() const { return m_weConfirmed; }
  bool TheyConfirmed() const { return m_theyConfirmed; }
  // The last commit heard: what we give and what we take.
  const proto::TradeOffer &Give() const { return m_give; }
  const proto::TradeOffer &Take() const { return m_take; }
  // The escrow: what we hold out of our inventory now (id 0: nothing), the
  // last given back, and what the last commit still takes out of our
  // inventory beyond what we held (Settle: nothing when the seat's rules
  // held, as they do).
  bool Holding() const { return m_held.id != 0; }
  const proto::TradeOffer &Held() const { return m_held; }
  const proto::TradeOffer &Returned() const { return m_returned; }
  const proto::TradeOffer &Remove() const { return m_remove; }
  // Our withdrawal is on its way: the host's word on it comes first.
  bool Withdrawing() const { return m_withdrawing; }

private:
  proto::PlayerId m_you{};
  State m_state{State::None};
  proto::TradeId m_id{};
  proto::PlayerId m_with{};
  std::uint32_t m_count{};
  std::uint64_t m_sinceUs{};
  proto::TradeOffer m_mine, m_theirs, m_give, m_take;
  proto::TradeOffer m_held, m_returned, m_remove;
  bool m_weConfirmed{}, m_theyConfirmed{};
  bool m_withdrawing{};
  // A give-back the next On or Tick reports (our session ended).
  bool m_returnDue{};
  // The host sent us their offer again: its answer to a confirmation of
  // ours that the offer crossed comes next (a Withdraw to us), about an
  // agreement whose hold the offer gave back already, not a newer one.
  bool m_staleDue{};

  void Leave();
  // What we held goes back (event Returned), if we hold anything for `id`
  // (0: whatever we hold). `answered`: the host's word on our agreement
  // (else, their changed offer: a withdrawal of ours still waits for its
  // answer, and no agreement is made before it, which could cross it).
  void GiveBack(Heard &heard, proto::TradeId id, bool answered = true);
  proto::Trade NotThere(proto::TradeId id, proto::PlayerId to) const;
  proto::Trade Say(proto::TradeVerb verb,
                   proto::TradeReason reason = proto::TradeReason::None) const;
};
// ---- What our side may offer, what a close says (Trade.reds asks them
// through TandemTradeRules) ----

// What the game says of an item, read by the script (each one its own
// read; none of them decides alone).
struct ItemFacts {
  bool valid{};          // a valid ItemID
  bool preview{};        // its Preview flag (a screen's stand-in)
  bool money{};          // the eddies' item
  bool questTag{};       // the Quest tag
  bool unequipBlocked{}; // the UnequipBlocked tag
  bool important{};      // TandemLoot.Important (every player's already)
  bool iconic{};         // RPGManager.IsItemIconic
  bool iconicTag{};      // the IconicWeapon tag
  std::string_view type; // its gamedataItemType, by name
  bool hiddenTag{};      // HideInBackpackUI, HideInUI, TppHead, Currency, base_fists, Recipe
  bool sellable{};       // UIInventoryItemsManager.IsSellableStatic
  bool equipped{};       // EquipmentSystem.IsEquipped
  bool broken{};         // RPGManager.IsItemBroken
  bool permanentFood{};  // the PermanentFood tag: eaten the moment it arrives
};
// Why an item cannot be traded, as a Text.reds key ("" when it can): an
// invalid or preview item, the eddies (their own line), a quest item,
// what is every player's already (important, iconic), then what the
// backpack hides or no vendor buys (never a plain stack: crafting
// components, ammunition), what is equipped, broken or eaten on arrival,
// used up (skill books, readables, money shards, keycards) or counted in
// charges (grenades, inhalers, injectors).
const char *WhyNot(const ItemFacts &item);
// The host's own V keeps a trade only in its game's next save: until then a
// crash brings its side back while the other party has it too. So its game
// asks for one of its own autosaves (the user, 2026-12-24): only for a trade
// no save of the game holds yet (`owed`), never past a lock of the game's
// (`locked`: a fight, a scene, a vehicle), at most one every kSaveEveryS
// (`since`: seconds since the last we asked for, negative: none yet), so that
// several trades in a minute share one and none waits longer; after one that
// came to nothing (`failed`), kSaveAgainS.
inline constexpr float kSaveEveryS = 60.f, kSaveAgainS = 300.f;
enum class SaveAsk : std::uint8_t {
  None = 0,    // nothing owed
  Ask = 1,     // asked for now
  Locked = 2,  // the game's lock is waited for
  TooSoon = 3, // kSaveEveryS (kSaveAgainS) is waited for
};
SaveAsk AsksForSave(bool owed, bool locked, float since, bool failed);
// The Text.reds key of why a trade closed (its {1}: the other player).
const char *WhyClosed(proto::TradeReason reason);
} // namespace tandem::trade
