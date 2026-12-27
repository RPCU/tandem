// What our side of a trade may offer and what a close says
// (core/include/tandem/trade.hpp; Trade.reds asks them through
// TandemTradeRules).

#include "tandem/trade.hpp"

#include <string_view>

namespace tandem::trade {
const char *WhyNot(const ItemFacts &item) {
  const std::string_view type = item.type;
  if (!item.valid || item.preview)
    return "Trade-Not-Item";
  if (item.money)
    return "Trade-Not-Eddies";
  if (item.questTag || item.unequipBlocked)
    return "Trade-Not-Quest";
  if (item.important || item.iconic || item.iconicTag)
    return "Trade-Not-Iconic";
  // Crafting components and ammunition are plain stacks: always fine,
  // whatever a vendor or the backpack would say of them.
  const bool plain = type == "Gen_CraftingMaterial" || type == "Con_Ammo";
  if (!plain && item.hiddenTag)
    return "Trade-Not-Hidden";
  if (!plain && !item.sellable)
    return "Trade-Not-Unsellable";
  if (item.equipped)
    return "Trade-Not-Equipped";
  if (item.broken || item.permanentFood)
    return "Trade-Not-Single";
  if (type == "Con_Skillbook" || type == "Gen_Readable" || type == "Gen_MoneyShard" ||
      type == "Gen_Keycard")
    return "Trade-Not-UsedUp";
  if (type == "Gad_Grenade" || type == "Con_Inhaler" || type == "Con_Injector")
    return "Trade-Not-Charges";
  return "";
}

SaveAsk AsksForSave(bool owed, bool locked, float since, bool failed) {
  if (!owed)
    return SaveAsk::None;
  if (locked)
    return SaveAsk::Locked;
  const float wait = failed ? kSaveAgainS : kSaveEveryS;
  return since < 0.f || since >= wait ? SaveAsk::Ask : SaveAsk::TooSoon;
}

const char *WhyClosed(proto::TradeReason reason) {
  switch (reason) {
  case proto::TradeReason::Declined:
    return "Trade-Declined";
  case proto::TradeReason::Lapsed:
    return "Trade-NoAnswer";
  case proto::TradeReason::Away:
    return "Trade-TooFar";
  case proto::TradeReason::Combat:
    return "Trade-Combat";
  case proto::TradeReason::Down:
    return "Trade-Down";
  case proto::TradeReason::Gone:
    return "Trade-Left";
  case proto::TradeReason::Busy:
    return "Trade-Busy";
  case proto::TradeReason::Off:
    return "Trade-Refuses";
  case proto::TradeReason::Short:
    return "Trade-TheyShort";
  default:
    return "Trade-Cancelled";
  }
}
} // namespace tandem::trade
