// Trade's natives (plugin/src/trade_natives.cpp). Keep the two in sync:
// tools/check-natives.py checks them with Natives.reds.

// One thing that happened at the table. kind: 1 `player` asks us to trade;
// 2 the trade we asked for is open; 3 their side of the table changed;
// 4 they agree to the table as it is; 5 they no longer do; 6 our own
// agreement did not count (reason 9: the asked price is not on the table,
// or the table is empty); 7 over, nothing changed hands (reason:
// proto::TradeReason: 1 declined, 2 cancelled, 3 lapsed, 4 away, 5 combat,
// 6 down, 7 gone, 8 busy, 9 invalid, 10 idle, 11 over, 12 off, 13 short); 8 decided:
// what we held (side 4) is given, take side 3 and remove side 6 (normally
// nothing) now; 9 what we held goes back into our inventory: side 5;
// 10 our agreement could not be kept in our V's record, and was never said;
// 11 a trade cut off goes on with `player`: side 4 leaves our inventory again
// until the host's word; 12 it does not: `player` no longer has its side of it,
// nothing more changes hands.
public native struct TandemTradeEvent {
  native let kind: Int32;
  native let player: Uint32;
  native let reason: Int32;
}

// One stack on a side of the table (stats, parts: how many it carries).
public native struct TandemTradeItem {
  native let record: TweakDBID;
  native let seed: Uint32;
  native let quantity: Int32;
  native let stats: Int32;
  native let parts: Int32;
}

// A stat its game saved on the item (stat: gamedataStatType).
public native struct TandemTradeStat {
  native let stat: Int32;
  native let value: Float;
}

// A part installed in one of its slots.
public native struct TandemTradePart {
  native let slot: TweakDBID;
  native let record: TweakDBID;
  native let seed: Uint32;
}

public native class TandemTrade extends IScriptable {
  // tandem.ini `trade`.
  public static native func TradeEnabled() -> Bool
  // Our moves (false: not now).
  public static native func TradeAsk(player: Uint32) -> Bool
  public static native func TradeAnswer(accept: Bool) -> Bool
  // Our side of the table, written whole: Begin, an Item (then its Stats
  // and Parts) for each stack, Send.
  public static native func TradeOfferBegin(money: Int32, asks: Int32)
  public static native func TradeOfferItem(record: TweakDBID, seed: Uint32, quantity: Int32)
  public static native func TradeOfferStat(stat: Int32, value: Float)
  public static native func TradeOfferPart(slot: TweakDBID, record: TweakDBID, seed: Uint32)
  public static native func TradeOfferSend() -> Bool
  public static native func TradeConfirm() -> Bool
  // Our agreement waits for our V's record to be written: not said yet.
  public static native func TradeAgreeing() -> Bool
  // That record could not be posted: the agreement is taken back (9, 10).
  public static native func TradeNotWritten() -> Void
  // A commit for which we hold nothing waits (side 7: what it has us give):
  // a trade we left before it was applied and answered. Settle judges it:
  // `ready` our V is the one its record says, `covers` side 7 is all in its
  // inventory. 0 waits on, 1 ours (event 8 comes next), 2 applied before,
  // 3 not ours, 4 ours once, but our side is not whole any more, 5 applied,
  // answered once our V's record is written, 6 a trade cut off goes on: our
  // side is held for it again (event 11 comes next; `whole`: nothing of side 7
  // changed since we had it back).
  public static native func TradeSettling() -> Bool
  public static native func TradeSettle(ready: Bool, covers: Bool, whole: Bool) -> Int32
  // The items of the last event 8 have moved: our V's record is to be
  // written now, and the host hears it once it is.
  public static native func TradeApplied() -> Void
  // That commit was one of those settled (nothing was held for it).
  public static native func TradeSettled() -> Bool
  public static native func TradeWithdraw() -> Bool
  public static native func TradeClose(reason: Int32) -> Bool
  // Our world goes away: an open trade closes, what we held for it stays
  // with the V that held it (true: something was closed or held).
  public static native func TradeWorldGone() -> Bool
  // Our session ends, our world staying: an open trade closes, and what we
  // held for it comes back now, side 5 (true: something came back).
  public static native func TradeSessionOver() -> Bool
  // What happened since the last call. Nothing follows a commit (kind 8)
  // or a give-back (kind 9) in the same call: their sides are read first.
  public static native func TradeTakeEvents() -> array<TandemTradeEvent>
  // Host: the trades decided that a guest's game has yet to answer, as our
  // save keeps them (trade.md, "Another evening"): the save's, told at each
  // load; the session's, taken when their number moves.
  public static native func LeftOverLoaded(words: array<Uint64>) -> Void
  public static native func LeftOverSeq() -> Uint32
  public static native func LeftOver() -> array<Uint64>
  // 0 not trading, 1 we asked, 2 we are asked, 3 at the table.
  public static native func TradeState() -> Int32
  public static native func TradeWith() -> Uint32
  public static native func TradeWeConfirmed() -> Bool
  public static native func TradeTheyConfirmed() -> Bool
  // Our side is out of our inventory for the table (side 4), or our
  // withdrawal waits for the host's word: it cannot change now.
  public static native func TradeHolding() -> Bool
  // A side of the table: 0 ours, 1 theirs, 2 what the last commit has us
  // give, 3 what it has us take, 4 what we hold out of our inventory for it
  // (taken as we agree), 5 what was last given back, 6 what the last commit
  // takes out of our inventory beyond what we held (normally nothing), 7 our
  // side of the commit to settle.
  public static native func TradeMoney(side: Int32) -> Int32
  public static native func TradeAsks(side: Int32) -> Int32
  public static native func TradeItemCount(side: Int32) -> Int32
  public static native func TradeItemAt(side: Int32, index: Int32) -> TandemTradeItem
  public static native func TradeStatAt(side: Int32, index: Int32, stat: Int32) -> TandemTradeStat
  public static native func TradePartAt(side: Int32, index: Int32, part: Int32) -> TandemTradePart
}

// What our side may offer, what a close says (core/trade.hpp, its doctests in
// tests/trade_rules_test.cpp; plugin/src/trade_natives.cpp). Pure.
public native class TandemTradeRules extends IScriptable {
  // Why an item cannot be traded: a Text.reds key ("" when it can); `type`
  // its gamedataItemType by name.
  public static native func WhyNot(valid: Bool, preview: Bool, money: Bool, questTag: Bool, unequipBlocked: Bool, important: Bool, iconic: Bool, iconicTag: Bool, type: String, hiddenTag: Bool, sellable: Bool, equipped: Bool, broken: Bool, permanentFood: Bool) -> String
  // Hosting: an autosave of the game's own asked for a trade no save holds
  // yet; `since` the seconds since the last one asked for (negative: none),
  // `failed`: nothing came of it.
  public static native func AsksForSave(owed: Bool, locked: Bool, since: Float, failed: Bool) -> Int32
  // The key of why a trade closed (`reason`: TandemTradeEvent's).
  public static native func WhyClosed(reason: Int32) -> String
}
