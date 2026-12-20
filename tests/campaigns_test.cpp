// The player's co-op playthroughs: campaigns, the guest's V per host, and
// worlds learnt from the main menu's list of saves.

#include "tandem/campaigns.hpp"

#include <doctest/doctest.h>

#include <chrono>
#include <format>

using namespace tandem;
using campaigns::Save;

namespace {
Save SaveOf(std::int32_t index, std::string playthrough, double seconds, std::uint64_t stamp) {
  return {.index = index,
          .playthrough = std::move(playthrough),
          .seconds = seconds,
          .level = 12,
          .location = "Watson",
          .stamp = stamp};
}
} // namespace

TEST_CASE("campaigns: a world the menu loaded is known at once") {
  campaigns::Book book;
  const campaigns::World world{.playthrough = "pt-host", .seconds = {3600.0}};
  CHECK(campaigns::MarkCampaign(book, world));
  // Marked again: nothing new.
  CHECK_FALSE(campaigns::MarkCampaign(book, world));
  CHECK(campaigns::IsCampaign(book, "pt-host"));
  const std::vector<Save> saves{SaveOf(0, "pt-solo", 100.0, 30), SaveOf(1, "pt-host", 3600.0, 20),
                                SaveOf(2, "pt-host", 1800.0, 10)};
  const auto latest = campaigns::LatestCampaign(book, saves);
  REQUIRE(latest);
  CHECK(latest->index == 1);
  CHECK_FALSE(campaigns::LatestOf(book, "name:judy", saves));
}

TEST_CASE("campaigns: a new game is learnt from a save's playthrough time") {
  campaigns::Book book;
  // Its first minute is no time to match; its first autosave is.
  campaigns::World world{.seconds = {2.0}};
  CHECK_FALSE(campaigns::MarkCampaign(book, world));
  world.seconds.push_back(905.3);
  CHECK(campaigns::MarkCampaign(book, world));
  REQUIRE(book.pending.size() == 1);
  CHECK(book.pending[0].host.empty());
  // A list without it: still pending.
  CHECK_FALSE(campaigns::Learn(book, {SaveOf(0, "pt-solo", 400.0, 5)}));
  // Its autosave, 2 s off: learnt, and no longer pending.
  const std::vector<Save> saves{SaveOf(0, "pt-new", 903.4, 9), SaveOf(1, "pt-solo", 400.0, 5)};
  CHECK(campaigns::Learn(book, saves));
  CHECK(book.pending.empty());
  CHECK(campaigns::IsCampaign(book, "pt-new"));
  CHECK(campaigns::LatestCampaign(book, saves)->index == 0);
}

TEST_CASE("campaigns: a time two playthroughs share is not learnt") {
  campaigns::Book book;
  CHECK(campaigns::MarkCampaign(book, {.seconds = {1200.0}}));
  CHECK_FALSE(campaigns::Learn(book, {SaveOf(0, "a", 1201.0, 2), SaveOf(1, "b", 1199.0, 1)}));
  CHECK(book.pending.size() == 1);
  CHECK(book.campaigns.empty());
}

TEST_CASE("campaigns: the V a guest joined each host with, newest wins") {
  campaigns::Book book;
  const auto judy = campaigns::HostOfName("  Judy ");
  CHECK(judy == "name:judy");
  CHECK(campaigns::HostOfAddress("192.0.2.10", 27450) == "192.0.2.10:27450");
  CHECK(campaigns::JoinedWith(book, {.playthrough = "pt-a", .seconds = {700.0}}, judy));
  // Joined later with another V (a new one, learnt from its time).
  CHECK(campaigns::JoinedWith(book, {.seconds = {2400.0}}, judy));
  std::vector<Save> saves{SaveOf(0, "pt-b", 2400.0, 50), SaveOf(1, "pt-a", 700.0, 40),
                          SaveOf(2, "pt-b", 3000.0, 60)};
  CHECK(campaigns::LatestOf(book, judy, saves)->index == 1);
  CHECK(campaigns::Learn(book, saves));
  // Its newest save, by the game's timestamp.
  CHECK(campaigns::LatestOf(book, judy, saves)->index == 2);
  CHECK(book.guests.size() == 1);
  // An unknown host has none; a host key of two lines is no key.
  CHECK_FALSE(campaigns::LatestOf(book, "name:panam", saves));
  CHECK_FALSE(campaigns::JoinedWith(book, {.playthrough = "pt-a"}, "a\nb"));
}

TEST_CASE("campaigns: unmarked, and capped") {
  campaigns::Book book;
  for (int i = 0; i < 40; ++i)
    campaigns::MarkCampaign(book, {.playthrough = std::format("pt-{}", i)});
  CHECK(book.campaigns.size() == campaigns::kMaxCampaigns);
  CHECK(book.campaigns.front() == "pt-39");
  CHECK(campaigns::Unmark(book, {.playthrough = "pt-39"}));
  CHECK_FALSE(campaigns::IsCampaign(book, "pt-39"));
  for (int i = 0; i < 40; ++i)
    campaigns::MarkCampaign(book, {.seconds = {100.0 + 20.0 * i}});
  CHECK(book.pending.size() == campaigns::kMaxPending);
  CHECK(campaigns::Unmark(book, {.seconds = {880.0}}));
}

TEST_CASE("campaigns: the book survives its file") {
  campaigns::Book book;
  campaigns::MarkCampaign(book, {.playthrough = "pt-host"});
  campaigns::JoinedWith(book, {.playthrough = "pt-guest"}, campaigns::HostOfName("V the host"));
  campaigns::JoinedWith(book, {.seconds = {4000.0}}, "192.0.2.10:27450");
  campaigns::MarkCampaign(book, {.seconds = {65.0}});
  const auto text = campaigns::Format(book);
  CHECK(text == "campaign pt-host\nguest pt-guest name:v the host\npending 65.0\n"
                "pending 4000.0 192.0.2.10:27450\n");
  CHECK(campaigns::Parse(text) == book);
  // Lines it did not write are skipped, the rest kept.
  const auto mixed = campaigns::Parse("junk\ncampaign\ncampaign two words\nguest only\n"
                                      "pending x\npending -3\ncampaign pt-x\r\n");
  CHECK(mixed.campaigns == std::vector<std::string>{"pt-x"});
  CHECK(mixed.guests.empty());
  CHECK(mixed.pending.empty());
}

// The flow around the book (campaigns::Tracker, campaign_natives.cpp's).
namespace {
using Clock = std::chrono::steady_clock;

// The main menu's list read: these saves, in its order.
void ReadList(campaigns::Tracker &tracker, const std::vector<Save> &saves) {
  tracker.SavesReset(static_cast<std::int32_t>(saves.size()), Clock::time_point{});
  for (const auto &save : saves)
    tracker.SaveSeen(save);
  // Every save answered: the read ends.
  const auto end = tracker.ReadEnded(Clock::time_point{});
  REQUIRE(end);
  CHECK(end->how == campaigns::ReadEnd::How::Done);
}
} // namespace

TEST_CASE("campaign flow: a load from a save the menu read is known at once") {
  campaigns::Tracker tracker;
  ReadList(tracker, {SaveOf(0, "pt-solo", 400.0, 30), SaveOf(1, "pt-host", 3600.0, 20)});
  tracker.Loading(1);
  // Its time at the load is the save's, a few seconds later.
  const auto loaded = tracker.WorldLoaded(3612.0, true);
  CHECK(loaded.campaign);
  CHECK_FALSE(loaded.distrusted);
  CHECK(loaded.changed);
  CHECK(tracker.GetWorld().playthrough == "pt-host");
  CHECK(campaigns::IsCampaign(tracker.GetBook(), "pt-host"));
  CHECK(tracker.CampaignSave()->index == 1);
  // Saved: already known, nothing to write.
  CHECK_FALSE(tracker.WorldSaved(3700.0));
  CHECK(tracker.Report() ==
        "campaign: 1 co-op campaign(s), a V for 0 host(s), 0 world(s) to learn; this world: "
        "playthrough pt-host, co-op campaign yes; the menu's saves: 2");
}

TEST_CASE("campaign flow: a load whose time disagrees with the save is not that save") {
  campaigns::Tracker tracker;
  ReadList(tracker, {SaveOf(0, "pt-host", 3600.0, 20)});
  tracker.Loading(0);
  // 30 s off is still that save; more is another world.
  CHECK_FALSE(tracker.WorldLoaded(3630.0, false).distrusted);
  tracker.Loading(0);
  const auto loaded = tracker.WorldLoaded(3631.0, true);
  CHECK(loaded.distrusted);
  CHECK(tracker.GetWorld().playthrough.empty());
  // Known by its time instead, pending.
  CHECK(loaded.changed);
  REQUIRE(tracker.GetBook().pending.size() == 1);
  CHECK(tracker.GetBook().pending[0].seconds == 3631.0);
  // The menu's load counts once: the next world knows none.
  CHECK_FALSE(tracker.WorldLoaded(3600.0, false).distrusted);
  CHECK(tracker.GetWorld().playthrough.empty());
}

TEST_CASE("campaign flow: a new game is learnt from its first save at the next main menu") {
  campaigns::Tracker tracker;
  ReadList(tracker, {SaveOf(0, "pt-solo", 400.0, 30)});
  tracker.Loading(-1);
  const auto loaded = tracker.WorldLoaded(0.5, true);
  CHECK(loaded.campaign);
  // Its first seconds are no time to match.
  CHECK_FALSE(loaded.changed);
  CHECK(tracker.GetBook().pending.empty());
  // Its first autosave is: pending.
  CHECK(tracker.WorldSaved(905.3));
  CHECK(tracker.GetBook().pending.size() == 1);
  // The next main menu reads a list with that save: learnt.
  tracker.SavesReset(2, Clock::time_point{});
  CHECK_FALSE(tracker.SaveSeen(SaveOf(1, "pt-solo", 400.0, 30)));
  CHECK(tracker.SaveSeen(SaveOf(0, "pt-new", 904.0, 40)));
  CHECK(tracker.GetBook().pending.empty());
  CHECK(tracker.CampaignSave()->playthrough == "pt-new");
  // Unmarked by this world, which does not know its playthrough: nothing
  // of its own to forget.
  CHECK_FALSE(tracker.Mark(false));
  CHECK_FALSE(tracker.IsCampaign());
}

TEST_CASE("campaign flow: joining a host notes our V, again after each save") {
  campaigns::Tracker tracker;
  const auto judy = campaigns::HostOfName("Judy");
  ReadList(tracker, {SaveOf(0, "pt-guest", 700.0, 30)});
  tracker.Loading(0);
  CHECK_FALSE(tracker.WorldLoaded(700.0, false).campaign);
  CHECK(tracker.JoinedWith(judy));
  // Welcomed again: nothing new.
  CHECK_FALSE(tracker.JoinedWith(judy));
  CHECK(tracker.LastV(judy)->index == 0);
  CHECK_FALSE(tracker.LastV("name:panam"));
  // A host by its ID, too.
  const auto byId = campaigns::HostOfId("0123456789abcdef0123456789abcdef");
  CHECK(byId == "id:0123456789abcdef0123456789abcdef");
  CHECK(tracker.JoinedWith(byId));
  CHECK(tracker.GetBook().guests.size() == 2);
  // A new world forgets the hosts joined.
  tracker.WorldLoaded(1500.0, false);
  CHECK_FALSE(tracker.WorldSaved(1600.0));
}

TEST_CASE("campaign flow: a new V that joins is learnt from its saves later") {
  campaigns::Tracker tracker;
  const auto host = campaigns::HostOfAddress("192.0.2.10", 27450);
  tracker.Loading(-1);
  tracker.WorldLoaded(10.0, false);
  // Welcomed before any save: nothing to note yet.
  CHECK_FALSE(tracker.JoinedWith(host));
  // Each save later is noted for that host, the world's times capped.
  CHECK(tracker.WorldSaved(1200.0));
  for (int i = 0; i < 40; ++i)
    tracker.WorldSaved(2000.0 + 100.0 * i);
  CHECK(tracker.GetWorld().seconds.size() == campaigns::kMaxWorldTimes);
  ReadList(tracker, {SaveOf(0, "pt-v", 1201.0, 90)});
  CHECK(tracker.LastV(host)->playthrough == "pt-v");
  CHECK(tracker.Report().starts_with("campaign: 0 co-op campaign(s), a V for 1 host(s)"));
}

TEST_CASE("campaign flow: the kept page lasts a moment, and not past a load") {
  campaigns::Tracker tracker;
  const campaigns::Page page{.page = 3, .cursor = 1, .port = 27450, .hostKey = "name:judy"};
  const Clock::time_point t0{std::chrono::seconds(100)};
  tracker.KeepPage(page, t0);
  // 2.51's title screen between the two menus: 45 s until a key.
  CHECK(tracker.TakePage(t0 + std::chrono::seconds(45)) == page);
  // Taken: once.
  CHECK_FALSE(tracker.TakePage(t0 + std::chrono::seconds(45)));
  tracker.KeepPage(page, t0);
  CHECK(tracker.TakePage(t0 + std::chrono::minutes(5)) == page);
  tracker.KeepPage(page, t0);
  CHECK_FALSE(tracker.TakePage(t0 + std::chrono::minutes(5) + std::chrono::milliseconds(1)));
  tracker.KeepPage(page, t0);
  tracker.Loading(0);
  CHECK_FALSE(tracker.TakePage(t0));
}

TEST_CASE("campaign flow: the test flag marks the next world only") {
  campaigns::Tracker tracker;
  tracker.TestNext();
  CHECK(tracker.WorldLoaded(1000.0, false).campaign);
  CHECK(tracker.IsCampaign());
  CHECK(tracker.GetBook().pending.size() == 1);
  CHECK_FALSE(tracker.WorldLoaded(2000.0, false).campaign);
  CHECK_FALSE(tracker.IsCampaign());
  // Marked by hand, then unmarked: its pending time goes.
  CHECK(tracker.Mark(true));
  CHECK(tracker.Mark(false));
  CHECK(tracker.GetBook().pending.size() == 1);
}

TEST_CASE("campaign flow: a read of the saves always ends, and says what it learnt") {
  campaigns::Tracker tracker;
  const Clock::time_point t0{std::chrono::seconds(100)};
  // A world the menu loaded from a save it read is known at once: marked, it
  // is no pending world, and a read that learns nothing still ends in words
  // (coop-continue-campaign waited for a line only a change said, 2026-12-07).
  ReadList(tracker, {SaveOf(0, "pt-host", 3600.0, 20), SaveOf(1, "pt-solo", 400.0, 10)});
  tracker.Loading(0);
  tracker.WorldLoaded(3610.0, false);
  CHECK(tracker.Mark(true));
  CHECK_FALSE(tracker.SavesReset(2, t0));
  tracker.SaveSeen(SaveOf(1, "pt-solo", 400.0, 10));
  CHECK_FALSE(tracker.ReadEnded(t0));
  tracker.SaveSeen(SaveOf(0, "pt-host", 3650.0, 30));
  auto end = tracker.ReadEnded(t0 + std::chrono::seconds(1));
  REQUIRE(end);
  CHECK(*end ==
        campaigns::ReadEnd{.how = campaigns::ReadEnd::How::Done, .asked = 2, .answered = 2});
  CHECK(campaigns::Describe(*end, tracker.GetBook()) ==
        "campaign: learnt from the saves: 1 co-op campaign(s), a V for 0 host(s); 2 of 2 save(s) "
        "read (0 without metadata), 0 world(s) learnt, 0 still to learn");
  // Said once.
  CHECK_FALSE(tracker.ReadEnded(t0 + std::chrono::seconds(2)));

  // A pending world learnt, a save without metadata, one never answered: the
  // read gives up after kReadFor (a fallback for the plugin to register).
  tracker.Loading(-1);
  tracker.WorldLoaded(900.0, true);
  REQUIRE(tracker.GetBook().pending.size() == 1);
  tracker.SavesReset(3, t0);
  tracker.SaveSeen(SaveOf(0, "pt-new", 902.0, 40));
  tracker.SaveInvalid(2);
  tracker.SaveInvalid(2); // (twice: counted once)
  CHECK_FALSE(tracker.ReadEnded(t0 + campaigns::kReadFor - std::chrono::milliseconds(1)));
  end = tracker.ReadEnded(t0 + campaigns::kReadFor);
  REQUIRE(end);
  CHECK(*end == campaigns::ReadEnd{.how = campaigns::ReadEnd::How::GaveUp,
                                   .asked = 3,
                                   .answered = 2,
                                   .invalid = 1,
                                   .learnt = 1,
                                   .missing = {1}});
  CHECK(campaigns::Describe(*end, tracker.GetBook()) ==
        "campaign: gave up reading the saves after 20 s: 2 of 3 save(s) read (1 without "
        "metadata), never answered: 1; 2 co-op campaign(s), a V for 0 host(s), 1 world(s) learnt, "
        "0 still to learn");
  CHECK(tracker.CampaignSave()->playthrough == "pt-new");

  // Read again before it ended, or the menu closed: cut, in words.
  tracker.SavesReset(50, t0);
  tracker.SaveSeen(SaveOf(45, "pt-old", 10.0, 1)); // not asked for: no answer of the read
  end = tracker.SavesReset(1, t0);
  REQUIRE(end);
  CHECK(end->how == campaigns::ReadEnd::How::Cut);
  CHECK(end->asked == campaigns::kSavesRead);
  CHECK(end->answered == 0);
  CHECK(campaigns::Describe(*end, tracker.GetBook())
            .starts_with("campaign: the saves' read cut short by the menu: 0 of 40 save(s) read"));
  end = tracker.ReadCut();
  REQUIRE(end);
  CHECK(end->missing == std::vector<std::int32_t>{0});
  CHECK_FALSE(tracker.ReadCut());
  // An empty list ends at once.
  tracker.SavesReset(0, t0);
  CHECK(tracker.ReadEnded(t0)->how == campaigns::ReadEnd::How::Done);
}
