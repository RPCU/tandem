// What our side of a trade may offer and what a close says (Trade.reds asks
// them through TandemTradeRules; core/include/tandem/trade.hpp).

#include "tandem/trade.hpp"

#include <doctest/doctest.h>

TEST_CASE("trade: the host's game is asked for an autosave once a trade is in none, sparingly") {
  using tandem::trade::AsksForSave;
  using tandem::trade::kSaveEveryS;
  using tandem::trade::SaveAsk;
  CHECK(AsksForSave(true, false, -1.f, false) == SaveAsk::Ask);   // the first
  CHECK(AsksForSave(false, false, -1.f, false) == SaveAsk::None); // a save holds it, or no trade
  CHECK(AsksForSave(false, true, 0.f, false) == SaveAsk::None);
  CHECK(AsksForSave(true, true, -1.f, false) ==
        SaveAsk::Locked); // a fight, a scene, a vehicle: waits
  CHECK(AsksForSave(true, true, 0.f, false) == SaveAsk::Locked);
  CHECK(AsksForSave(true, false, 0.f, false) == SaveAsk::TooSoon);
  CHECK(AsksForSave(true, false, kSaveEveryS - 1.f, false) == SaveAsk::TooSoon);
  CHECK(AsksForSave(true, false, kSaveEveryS, false) == SaveAsk::Ask);
  // a trade never waits longer than a minute for a save the game lets us make
  CHECK(kSaveEveryS <= 60.f);
  // one that came to nothing: not again at once
  using tandem::trade::kSaveAgainS;
  CHECK(AsksForSave(true, false, kSaveEveryS, true) == SaveAsk::TooSoon);
  CHECK(AsksForSave(true, false, kSaveAgainS - 1.f, true) == SaveAsk::TooSoon);
  CHECK(AsksForSave(true, false, kSaveAgainS, true) == SaveAsk::Ask);
  CHECK(AsksForSave(true, true, kSaveAgainS, true) == SaveAsk::Locked);
  CHECK(AsksForSave(false, false, kSaveAgainS, true) == SaveAsk::None);
}

#include <string_view>

using namespace tandem;

TEST_CASE("trade rules: why an item cannot be traded, in Trade.reds' order") {
  trade::ItemFacts item;
  item.valid = true;
  item.sellable = true;
  item.type = "Clo_Head";
  CHECK(std::string_view(trade::WhyNot(item)).empty());
  auto with = [&](auto set) {
    auto copy = item;
    set(copy);
    return std::string_view(trade::WhyNot(copy));
  };
  CHECK(with([](auto &i) { i.valid = false; }) == "Trade-Not-Item");
  CHECK(with([](auto &i) { i.preview = true; }) == "Trade-Not-Item");
  CHECK(with([](auto &i) { i.money = true; }) == "Trade-Not-Eddies");
  CHECK(with([](auto &i) { i.questTag = true; }) == "Trade-Not-Quest");
  CHECK(with([](auto &i) { i.unequipBlocked = true; }) == "Trade-Not-Quest");
  CHECK(with([](auto &i) { i.important = true; }) == "Trade-Not-Iconic");
  CHECK(with([](auto &i) { i.iconic = true; }) == "Trade-Not-Iconic");
  CHECK(with([](auto &i) { i.iconicTag = true; }) == "Trade-Not-Iconic");
  CHECK(with([](auto &i) { i.hiddenTag = true; }) == "Trade-Not-Hidden");
  CHECK(with([](auto &i) { i.sellable = false; }) == "Trade-Not-Unsellable");
  CHECK(with([](auto &i) { i.equipped = true; }) == "Trade-Not-Equipped");
  CHECK(with([](auto &i) { i.broken = true; }) == "Trade-Not-Single");
  CHECK(with([](auto &i) { i.permanentFood = true; }) == "Trade-Not-Single");
  for (const auto *type : {"Con_Skillbook", "Gen_Readable", "Gen_MoneyShard", "Gen_Keycard"})
    CHECK(with([&](auto &i) { i.type = type; }) == "Trade-Not-UsedUp");
  for (const auto *type : {"Gad_Grenade", "Con_Inhaler", "Con_Injector"})
    CHECK(with([&](auto &i) { i.type = type; }) == "Trade-Not-Charges");
  // Plain stacks: whatever the backpack or a vendor says of them.
  for (const auto *type : {"Gen_CraftingMaterial", "Con_Ammo"}) {
    CHECK(with([&](auto &i) {
            i.type = type;
            i.hiddenTag = true;
            i.sellable = false;
          }).empty());
    CHECK(with([&](auto &i) {
            i.type = type;
            i.equipped = true;
          }) == "Trade-Not-Equipped");
  }
  // The first reason wins: a quest item that is also equipped.
  CHECK(with([](auto &i) {
          i.questTag = true;
          i.equipped = true;
        }) == "Trade-Not-Quest");
}

TEST_CASE("trade rules: why a trade closed, as the notice says it") {
  using R = proto::TradeReason;
  CHECK(std::string_view(trade::WhyClosed(R::Declined)) == "Trade-Declined");
  CHECK(std::string_view(trade::WhyClosed(R::Lapsed)) == "Trade-NoAnswer");
  CHECK(std::string_view(trade::WhyClosed(R::Away)) == "Trade-TooFar");
  CHECK(std::string_view(trade::WhyClosed(R::Combat)) == "Trade-Combat");
  CHECK(std::string_view(trade::WhyClosed(R::Down)) == "Trade-Down");
  CHECK(std::string_view(trade::WhyClosed(R::Gone)) == "Trade-Left");
  CHECK(std::string_view(trade::WhyClosed(R::Busy)) == "Trade-Busy");
  CHECK(std::string_view(trade::WhyClosed(R::Off)) == "Trade-Refuses");
  for (const auto reason : {R::None, R::Cancelled, R::Invalid, R::Idle, R::Over})
    CHECK(std::string_view(trade::WhyClosed(reason)) == "Trade-Cancelled");
}
